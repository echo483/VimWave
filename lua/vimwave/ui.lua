local config = require("vimwave.config")
local rpc = require("vimwave.rpc")
local render = require("vimwave.render")
local rtl = require("vimwave.rtl")
local picker = require("vimwave.picker")
local workspace = require("vimwave.workspace")

local M = {}

local session = nil
local fs_watcher = nil
local reload_timer = nil

local function stop_watcher()
  if reload_timer then
    reload_timer:stop()
    reload_timer:close()
    reload_timer = nil
  end
  if fs_watcher then
    fs_watcher:stop()
    fs_watcher:close()
    fs_watcher = nil
  end
end

local function start_watcher(abs_path)
  stop_watcher()
  if config.options.auto_reload == false then
    return
  end
  local dir = vim.fn.fnamemodify(abs_path, ":h")
  local base = vim.fn.fnamemodify(abs_path, ":t")
  local uv = vim.uv or vim.loop
  if not uv or not uv.new_fs_event then
    return
  end
  local w = uv.new_fs_event()
  if not w then
    return
  end
  fs_watcher = w
  w:start(dir, {}, function(err, fname)
    if err or not session then
      return
    end
    if fname and fname ~= base then
      return
    end
    if not reload_timer then
      reload_timer = uv.new_timer()
    end
    reload_timer:stop()
    reload_timer:start(config.options.auto_reload_debounce_ms or 150, 0, vim.schedule_wrap(function()
      if session and session.meta and session.meta.path == abs_path then
        M.reload()
      end
    end))
  end)
end

local function clamp(x, lo, hi)
  if hi < lo then
    return lo
  end
  return math.max(lo, math.min(hi, x))
end

local function widths(cur)
  local label, value = config.options.label_width or 20, config.options.val_width or 14
  if cur.meta.sample_rate_hz then
    -- Digital probes are scalar. Give the space back to the time axis.
    local widest = 6
    for _, id in ipairs(cur.watched) do
      local sig = cur.by_id[id]
      if sig then widest = math.max(widest, 2 + vim.fn.strdisplaywidth(sig.name)) end
    end
    return math.min(label, widest), math.min(value, 10)
  end
  return label, value
end

local function compute_wave_cols(win, label_w, val_w)
  local w = vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_width(win) or 100
  return math.max(16, w - (label_w + 1 + val_w + 2))
end

local function build_name_maps(signals)
  local by_id = {}
  local by_name = {}
  for _, s in ipairs(signals or {}) do
    by_id[s.id] = s
    by_name[s.full_name] = s
  end
  return by_id, by_name
end

--- Merges lazily fetched `SignalInfo` rows into the active session's lookup tables.
function M.register_signals(signals)
  if not session or not signals then
    return
  end
  for _, s in ipairs(signals) do
    session.by_id[s.id] = s
    session.by_name[s.full_name] = s
  end
end

local function matches_clock_name(name)
  local pats = config.options.clock_patterns or {}
  local lower = name:lower()
  for _, pat in ipairs(pats) do
    if lower:match(pat) then
      return true
    end
  end
  return false
end

local function parent_scope_of(full_name)
  local dot = full_name:match("^.*()%.")
  if not dot then
    return ""
  end
  return full_name:sub(1, dot - 1)
end

local function resolve_signal_id(sig_or_name)
  if not session then
    return nil
  end
  if type(sig_or_name) == "table" and sig_or_name.id then
    M.register_signals({ sig_or_name })
    return sig_or_name.id
  end
  if type(sig_or_name) == "number" then
    return session.by_id[sig_or_name] and sig_or_name or nil
  end
  if type(sig_or_name) == "string" then
    if session.by_name[sig_or_name] then
      return session.by_name[sig_or_name].id
    end
    for _, id in ipairs(session.watched) do
      local info = session.by_id[id]
      if info and info.name == sig_or_name then
        return id
      end
    end
    for id, info in pairs(session.by_id) do
      if info.name == sig_or_name then
        return id
      end
    end
    -- Lazy-hierarchy fallback: ask daemon directly without loading 50k signals into Lua.
    if session.hierarchy_loaded == false then
      local err, res = rpc.request_sync("wave/search_signals", { query = sig_or_name, limit = 16 })
      if not err and res and res.signals then
        M.register_signals(res.signals)
        for _, sig in ipairs(res.signals) do
          if sig.full_name == sig_or_name then
            return sig.id
          end
        end
        for _, sig in ipairs(res.signals) do
          if sig.name == sig_or_name then
            return sig.id
          end
        end
      end
    end
  end
  return nil
end

--- Refreshes the waveform buffer using pipelined async RPCs with a monotonic `render_gen`
--- guard (discards stale replies if a newer keypress superseded this frame).
--- Pass `{ sync = true }` (or configure `async_render = false`) for synchronous rendering.
function M.refresh(opts)
  if not session or not vim.api.nvim_buf_is_valid(session.buf) then
    return
  end

  local cur = session
  cur.render_gen = (cur.render_gen or 0) + 1
  local gen = cur.render_gen

  local label_w, val_w = widths(session)
  local wave_cols = compute_wave_cols(cur.win, label_w, val_w)
  cur.last_wave_cols = wave_cols

  local formats = vim.empty_dict()
  for id, fmt in pairs(cur.formats) do
    formats[tostring(id)] = fmt
  end

  local watched = vim.list_extend({}, cur.watched)
  local t_start, t_end, cursor_t = cur.t_start, cur.t_end, cur.cursor_t
  local marker_t, clock_id, selected_idx = cur.marker_t, cur.clock_id, cur.selected_idx

  local pending = 0
  local tracks = {}
  local cursor_values = nil
  local decoded, decode_err
  local meas = nil
  local failed_err = nil

  local function commit()
    if session ~= cur or cur.render_gen ~= gen then
      cur.stale_renders_dropped = (cur.stale_renders_dropped or 0) + 1
      return
    end
    if failed_err then
      cur.completed_gen = gen
      vim.notify("[vimwave] " .. failed_err, vim.log.levels.ERROR)
      return
    end
    if not vim.api.nvim_buf_is_valid(cur.buf) then
      cur.completed_gen = gen
      return
    end
    if decode_err then
      cur.comparison, cur.compare_params = nil, nil
      cur.decoder = nil
      vim.notify("[vimwave] " .. decode_err, vim.log.levels.ERROR)
    end
    cur.decoded = decoded
    local layout = render.draw(cur.buf, {
      decoded = decoded,
      decoder = cur.decoder,
      comparison = cur.comparison,
      meta = cur.meta,
      t_start = t_start,
      t_end = t_end,
      cursor_t = cursor_t,
      marker_t = marker_t,
      measure = meas,
      clock_id = clock_id,
      selected_idx = selected_idx,
      tracks = tracks,
      cursor_values = cursor_values,
      label_width = label_w,
      val_width = val_w,
      wave_cols = wave_cols,
    })
    cur.header_lines = layout.header_lines
    -- Sync Neovim's window cursor row to the selected track so native motions (G, gg, mouse, arrows) stay aligned.
    if vim.api.nvim_win_is_valid(cur.win) and #tracks > 0 then
      local target_row = cur.header_lines + clamp(selected_idx, 1, #tracks)
      cur.syncing_cursor = true
      pcall(vim.api.nvim_win_set_cursor, cur.win, { target_row, 0 })
      cur.syncing_cursor = false
    end
    cur.completed_gen = gen
    rtl.on_session_refresh(cur)
  end

  local function step_done()
    pending = pending - 1
    if pending == 0 then
      commit()
    end
  end

  -- Pipeline all needed RPCs simultaneously (1 RTT instead of 3 sequential blocking calls).
  if #watched > 0 then
    pending = pending + 2
  end
  if marker_t ~= nil then
    pending = pending + 1
  end

  if cur.decoder then pending = pending + 1 end

  if pending == 0 then
    commit()
    return
  end

  if cur.decoder then
    rpc.request("wave/decode", {
      args = cur.decoder, t_start = t_start, t_end = t_end, width = wave_cols, time = cursor_t,
    }, function(err, res)
      decode_err, decoded = err, res
      step_done()
    end)
  end

  if #watched > 0 then
    rpc.request("wave/query_window", {
      signal_ids = watched,
      t_start = t_start,
      t_end = t_end,
      width = wave_cols,
      formats = formats,
    }, function(err, res)
      if err then
        failed_err = err
      elseif res then
        tracks = res.tracks or {}
      end
      step_done()
    end)

    rpc.request("wave/value_at", {
      signal_ids = watched,
      time = cursor_t,
      formats = formats,
    }, function(_, res)
      cursor_values = res and res.values or nil
      step_done()
    end)
  end

  if marker_t ~= nil then
    rpc.request("wave/measure", {
      t_a = marker_t,
      t_b = cursor_t,
      clock_id = clock_id,
    }, function(_, res)
      meas = res
      step_done()
    end)
  end

  local use_sync = (opts and opts.sync) or (config.options.async_render == false)
  if use_sync then
    M.flush()
  end
end

--- Waits cleanly for any in-flight async waveform render (and optional RTL annotations) to settle.
function M.flush(timeout_ms)
  if not session then
    return true
  end
  local cur = session
  local target = cur.render_gen or 0
  local ok = vim.wait(timeout_ms or config.options.rpc_timeout_ms or 5000, function()
    return session ~= cur or (cur.completed_gen or 0) >= target
  end, 2)
  return ok
end

function M.decode(args)
  if not session then return vim.notify("[vimwave] open a waveform first") end
  if args == "" then
    return vim.notify("[vimwave] decode spi CLK MOSI CS [MISO] [MODE] | i2c SCL SDA | uart RX BAUD | off")
  end
  session.comparison, session.compare_params = nil, nil
  session.decoder = args ~= "off" and vim.split(args, "%s+") or nil
  session.decoded = nil
  M.refresh()
end

function M.focus_difference()
  local cur = session
  if not cur or not cur.comparison then return vim.notify("[vimwave] run :Wave compare first") end
  local e = cur.comparison.observed.event
  if not e then return M.goto_time(cur.meta.time_max) end
  local length = math.max(1, e["end"] - e.start)
  if length > 1 then
    cur.t_start = math.max(cur.meta.time_min, e.start - length)
    cur.t_end = math.min(cur.meta.time_max, e["end"] + length)
  end
  M.goto_time(e.start)
end

function M.compare(words)
  local cur = session
  if not cur then return vim.notify("[vimwave] open the observed waveform first") end
  if words[1] == "off" then
    cur.comparison, cur.compare_params = nil, nil
    return M.refresh()
  end
  if not cur.decoder then return vim.notify("[vimwave] run :Wave decode on the observed waveform first") end
  local params, err = cur.compare_params, nil
  if #words > 0 or not params then
    params, err = require("vimwave.compare").parse(words, cur.decoder)
  end
  if err then return vim.notify("[vimwave] " .. err, vim.log.levels.WARN) end
  -- Ignore late results after reload, decoder replacement, or another comparison.
  local meta, decoder = cur.meta, cur.decoder
  cur.comparison, cur.compare_params = nil, params
  M.refresh()
  local generation = (cur.compare_gen or 0) + 1
  cur.compare_gen = generation
  local failure, result = rpc.request_sync("wave/compare", params)
  if cur ~= session or cur.meta ~= meta or cur.decoder ~= decoder or cur.compare_gen ~= generation
    or cur.compare_params ~= params then return end
  if failure then return vim.notify("[vimwave] " .. failure, vim.log.levels.WARN) end
  local from = params.from or { 1, 1 }
  result.path = params.path
  result.scope = string.format("%d:%d %s", from[1], from[2], params.count and ("limit " .. params.count) or "to EOF")
  cur.comparison = result
  if result.status == "match" or result.status == "empty" then M.refresh() else M.focus_difference() end
  return result
end

function M.transaction(direction)
  local cur = session
  if not cur or not M.flush() or session ~= cur or not cur.decoded then return end
  local e = cur.decoded[direction]
  if not e then return vim.notify("[vimwave] no matching transaction") end
  -- Fit a few bytes from a dense overview. Keep the user's zoom at bit scale.
  local duration = math.max(1, e["end"] - e.start)
  local span = cur.t_end - cur.t_start
  if span > 6 * duration and duration > 1 then
    cur.t_start = math.max(cur.meta.time_min, e.start - duration)
    cur.t_end = math.min(cur.meta.time_max, cur.t_start + 6 * duration)
  end
  M.goto_time(e.start)
end

function M.goto_time(t)
  if not session then
    return
  end
  session.cursor_t = clamp(math.floor(t), session.meta.time_min, session.meta.time_max)
  local span = math.max(1, session.t_end - session.t_start)
  if session.cursor_t < session.t_start or session.cursor_t > session.t_end then
    local half = math.floor(span / 2)
    local max_start = math.max(session.meta.time_min, session.meta.time_max - span)
    session.t_start = clamp(session.cursor_t - half, session.meta.time_min, max_start)
    session.t_end = clamp(session.t_start + span, session.t_start, session.meta.time_max)
  end
  M.refresh()
end

function M.watch_signal(sig_or_name)
  if not session then
    return false
  end
  local id = resolve_signal_id(sig_or_name)
  if not id then
    return false
  end
  for i, wid in ipairs(session.watched) do
    if wid == id then
      session.selected_idx = i
      M.refresh()
      return true
    end
  end
  table.insert(session.watched, id)
  session.selected_idx = #session.watched
  M.refresh()
  return true
end

function M.set_format(sig_id_or_name, fmt)
  if not session then
    return false
  end
  local id = resolve_signal_id(sig_id_or_name)
  if not id then
    return false
  end
  session.formats[id] = fmt
  M.refresh()
  return true
end

function M.select_signal(idx_or_name)
  if not session or #session.watched == 0 then
    return false
  end
  if type(idx_or_name) == "number" then
    session.selected_idx = clamp(idx_or_name, 1, #session.watched)
    M.refresh()
    return true
  end
  local id = resolve_signal_id(idx_or_name)
  if not id then
    return false
  end
  for i, wid in ipairs(session.watched) do
    if wid == id then
      session.selected_idx = i
      M.refresh()
      return true
    end
  end
  return false
end

local function step_cursor(dir)
  if not session then
    return
  end
  local label_w, val_w = widths(session)
  local span = math.max(1, session.t_end - session.t_start)
  local wave_cols = compute_wave_cols(session.win, label_w, val_w)
  local step = math.max(1, math.floor(span / wave_cols))
  session.cursor_t = clamp(session.cursor_t + dir * step, session.meta.time_min, session.meta.time_max)
  if session.cursor_t < session.t_start then
    session.t_start = session.cursor_t
    session.t_end = clamp(session.t_start + span, session.t_start, session.meta.time_max)
  elseif session.cursor_t > session.t_end then
    session.t_end = session.cursor_t
    session.t_start = clamp(session.t_end - span, session.meta.time_min, session.t_end)
  end
  M.refresh()
end

local function pan(dir)
  if not session then
    return
  end
  local span = math.max(1, session.t_end - session.t_start)
  local delta = math.max(1, math.floor(span / 4))
  local max_start = math.max(session.meta.time_min, session.meta.time_max - span)
  local new_start = clamp(session.t_start + dir * delta, session.meta.time_min, max_start)
  session.t_start = new_start
  session.t_end = clamp(new_start + span, new_start, session.meta.time_max)
  session.cursor_t = clamp(session.cursor_t, session.t_start, session.t_end)
  M.refresh()
end

local function zoom(factor)
  if not session then
    return
  end
  local total = math.max(0, session.meta.time_max - session.meta.time_min)
  if total == 0 then
    return
  end
  local span = math.max(1, session.t_end - session.t_start)
  local min_span = math.min(2, total)
  local new_span = clamp(math.floor(span * factor), min_span, total)
  local half = math.floor(new_span / 2)
  local max_start = math.max(session.meta.time_min, session.meta.time_max - new_span)
  local new_start = clamp(session.cursor_t - half, session.meta.time_min, max_start)
  session.t_start = new_start
  session.t_end = clamp(new_start + new_span, new_start, session.meta.time_max)
  M.refresh()
end

function M.step(dir)
  step_cursor(dir)
end

function M.pan(dir)
  pan(dir)
end

function M.zoom(factor)
  zoom(factor)
end

function M.zoom_marker()
  if not session then return end
  local a, b = session.marker_t, session.cursor_t
  if not a or a == b then
    vim.notify("[vimwave] mark one edge with m, then move to another edge")
    return
  end
  -- Include both boundary transitions, even for a one-sample pulse.
  local pad = math.max(1, math.floor(math.abs(b - a) / 16))
  session.t_start = math.max(session.meta.time_min, math.min(a, b) - pad)
  session.t_end = math.min(session.meta.time_max, math.max(a, b) + pad)
  M.refresh()
end

function M.zoom_full()
  if not session then
    return
  end
  session.t_start = session.meta.time_min
  session.t_end = session.meta.time_max
  M.refresh()
end

function M.jump_edge(direction, kind)
  if not session or #session.watched == 0 then
    return false
  end
  local sig_id = session.watched[session.selected_idx]
  if not sig_id then
    return false
  end
  local err, res = rpc.request_sync("wave/edge", {
    signal_id = sig_id,
    time = session.cursor_t,
    direction = direction,
    kind = kind or "any",
  })
  if err or not res or not res.found then
    vim.notify("[vimwave] no " .. (kind or "any") .. " edge " .. direction, vim.log.levels.INFO)
    return false
  end
  M.goto_time(res.time)
  return true
end

function M.find(expr, direction)
  if not session then
    vim.notify("[vimwave] no waveform open", vim.log.levels.WARN)
    return false
  end
  local q = expr or session.last_find_expr
  if not q or q == "" then
    vim.ui.input({ prompt = "vimwave find (e.g. valid==1 && ready==1): " }, function(input)
      if input and input ~= "" then
        M.find(input, direction or "next")
      end
    end)
    return false
  end
  session.last_find_expr = q
  local dir = direction or "next"
  local fmts = vim.empty_dict()
  for id, fmt in pairs(session.formats) do
    fmts[tostring(id)] = fmt
  end
  local err, res = rpc.request_sync("wave/find", {
    expr = q,
    time = session.cursor_t,
    direction = dir,
    preferred_ids = session.watched,
    formats = fmts,
  })
  if err then
    vim.notify("[vimwave] find error: " .. err, vim.log.levels.ERROR)
    return false
  end
  if not res or not res.found then
    vim.notify("[vimwave] no match " .. dir .. " for: " .. q, vim.log.levels.INFO)
    return false
  end
  M.goto_time(res.time)
  return true
end

function M.toggle_marker()
  if not session then
    return
  end
  if session.marker_t == session.cursor_t then
    session.marker_t = nil
  else
    session.marker_t = session.cursor_t
  end
  M.refresh()
end

function M.toggle_clock()
  if not session or #session.watched == 0 then
    return
  end
  local sig_id = session.watched[session.selected_idx]
  if session.clock_id == sig_id then
    session.clock_id = nil
  else
    session.clock_id = sig_id
  end
  M.refresh()
end

function M.cycle_radix()
  if not session or #session.watched == 0 then
    return
  end
  local sig_id = session.watched[session.selected_idx]
  local sig = session.by_id[sig_id]
  local width = sig and sig.width or nil
  local _, tr = rpc.request_sync("wave/translators", width and { width = width } or {})
  local list = (tr and tr.translators) or { "hex", "udec", "sdec", "bin" }
  local default_fmt = (width and width <= 1) and "bin" or "hex"
  local cur = session.formats[sig_id] or default_fmt
  local next_fmt = list[1]
  for i, name in ipairs(list) do
    if name == cur then
      next_fmt = list[(i % #list) + 1]
      break
    end
  end
  session.formats[sig_id] = next_fmt
  M.refresh()
end

--- Opens a clean 1-key format/translator chooser for the selected track (width-filtered
--- translators + quant fixed-point presets `q16.16`, `uq16.16`, `q8.8`, or custom `q<I>.<F>`).
function M.pick_format(explicit_fmt)
  if not session or #session.watched == 0 then
    return false
  end
  local sig_id = session.watched[session.selected_idx]
  local sig = session.by_id[sig_id]
  if explicit_fmt and explicit_fmt ~= "" then
    session.formats[sig_id] = explicit_fmt
    M.refresh()
    return true
  end

  local width = sig and sig.width or nil
  local _, tr = rpc.request_sync("wave/translators", width and { width = width } or {})
  local choices = vim.list_extend({}, (tr and tr.translators) or { "hex", "udec", "sdec", "bin" })
  if not width or width >= 8 then
    table.insert(choices, "q16.16")
    table.insert(choices, "uq16.16")
    table.insert(choices, "q8.8")
    table.insert(choices, "custom q<I>.<F>...")
  end

  local label = sig and sig.name or ("#" .. tostring(sig_id))
  vim.ui.select(choices, {
    prompt = string.format("vimwave format for %s [%db]:", label, width or 0),
  }, function(choice)
    if not choice or not session then
      return
    end
    if choice == "custom q<I>.<F>..." then
      vim.ui.input({ prompt = "Fixed-point spec (e.g. q16.16, uq24.8, q12.4): " }, function(input)
        if input and input ~= "" and session then
          session.formats[sig_id] = vim.trim(input)
          M.refresh()
        end
      end)
    else
      session.formats[sig_id] = choice
      M.refresh()
    end
  end)
  return true
end

function M.move_signal(delta)
  if not session or #session.watched < 2 then
    return
  end
  local idx = session.selected_idx
  local target = clamp(idx + delta, 1, #session.watched)
  if target == idx then
    return
  end
  session.watched[idx], session.watched[target] = session.watched[target], session.watched[idx]
  session.selected_idx = target
  M.refresh()
end

function M.add_signal()
  if not session then
    return
  end
  picker.open({ mode = "tree" })
end

function M.search_signal(query)
  if not session then
    return
  end
  picker.open({ mode = "search", query = query })
end

function M.inspect_selected()
  if not session or #session.watched == 0 then
    return nil
  end
  local sig_id = session.watched[session.selected_idx]
  local sig = sig_id and session.by_id[sig_id] or nil
  if not sig then
    return nil
  end
  return rtl.inspect_signal(sig, session.buf)
end

function M.yank_selected()
  if not session or #session.watched == 0 then
    return nil
  end
  local sig_id = session.watched[session.selected_idx]
  if not sig_id then
    return nil
  end
  local fmt = session.formats[sig_id] or "hex"
  local fmts = vim.empty_dict()
  fmts[tostring(sig_id)] = fmt
  local err, res = rpc.request_sync("wave/value_at", {
    signal_ids = { sig_id },
    time = session.cursor_t,
    formats = fmts,
  })
  if err or not res or not res.values or not res.values[1] then
    return nil
  end
  local val = tostring(res.values[1].display or "")
  vim.fn.setreg('"', val)
  pcall(vim.fn.setreg, "+", val)
  vim.notify("[vimwave] yanked " .. val, vim.log.levels.INFO)
  return val
end

function M.remove_signal()
  if not session or #session.watched == 0 then
    return
  end
  local removed_id = table.remove(session.watched, session.selected_idx)
  if session.clock_id == removed_id then
    session.clock_id = nil
  end
  session.selected_idx = clamp(session.selected_idx, 1, math.max(1, #session.watched))
  M.refresh()
end

--- Reloads waveform from disk while remapping watched signals, radices, and pinned clock
--- by stable `full_name` (survives adding/removing wires in RTL, even in lazy mode).
function M.reload()
  if not session then
    return false
  end
  local old_watched_names = {}
  local old_formats_by_name = {}
  for _, id in ipairs(session.watched) do
    local info = session.by_id[id]
    if info then
      table.insert(old_watched_names, info.full_name)
      if session.formats[id] then
        old_formats_by_name[info.full_name] = session.formats[id]
      end
    end
  end
  local old_clock_name = session.clock_id and session.by_id[session.clock_id] and session.by_id[session.clock_id].full_name or nil

  local err, meta = rpc.request_sync("wave/reload", {})
  if err then
    vim.notify("[vimwave] reload failed: " .. err, vim.log.levels.ERROR)
    return false
  end

  local eager_limit = config.options.eager_hierarchy_limit or 2000
  local hierarchy_loaded = (meta.num_signals or 0) <= eager_limit
  local by_id, by_name = {}, {}

  if hierarchy_loaded then
    local herr, hier = rpc.request_sync("wave/hierarchy", {})
    if herr or not hier then
      vim.notify("[vimwave] reload hierarchy failed: " .. (herr or "unknown"), vim.log.levels.ERROR)
      return false
    end
    by_id, by_name = build_name_maps(hier.signals)
  else
    -- Lazy reload: only re-fetch scopes containing previously watched signals or pinned clock.
    local scopes_needed = {}
    for _, full_name in ipairs(old_watched_names) do
      scopes_needed[parent_scope_of(full_name)] = true
    end
    if old_clock_name then
      scopes_needed[parent_scope_of(old_clock_name)] = true
    end
    for sc in pairs(scopes_needed) do
      local herr, hier = rpc.request_sync("wave/hierarchy", { scope = sc })
      if not herr and hier and hier.signals then
        for _, sig in ipairs(hier.signals) do
          by_id[sig.id] = sig
          by_name[sig.full_name] = sig
        end
      end
    end
  end

  local new_watched = {}
  local new_formats = {}
  for _, full_name in ipairs(old_watched_names) do
    local sig = by_name[full_name]
    if sig then
      table.insert(new_watched, sig.id)
      if old_formats_by_name[full_name] then
        new_formats[sig.id] = old_formats_by_name[full_name]
      end
    end
  end
  local new_clock_id = old_clock_name and by_name[old_clock_name] and by_name[old_clock_name].id or nil

  session.comparison = nil
  session.meta = meta
  session.hierarchy_loaded = hierarchy_loaded
  session.tree_children = nil
  session.tree_signals = nil
  session.by_id = by_id
  session.by_name = by_name
  session.watched = new_watched
  session.formats = new_formats
  session.clock_id = new_clock_id
  session.selected_idx = clamp(session.selected_idx, 1, math.max(1, #new_watched))
  session.t_start = clamp(session.t_start, meta.time_min, meta.time_max)
  session.t_end = clamp(session.t_end, session.t_start, meta.time_max)
  session.cursor_t = clamp(session.cursor_t, meta.time_min, meta.time_max)
  if session.marker_t ~= nil then
    session.marker_t = clamp(session.marker_t, meta.time_min, meta.time_max)
  end
  rtl.on_session_open(session)
  M.refresh()
  return true
end

function M.load_mappings(path)
  local abs = vim.fn.fnamemodify(path, ":p")
  local err, res = rpc.request_sync("wave/load_mappings", { path = abs })
  if err then
    vim.notify("[vimwave] " .. err, vim.log.levels.ERROR)
    return false
  end
  vim.notify("[vimwave] loaded mappings: " .. table.concat(res.loaded or {}, ", "), vim.log.levels.INFO)
  if session then
    M.refresh()
  end
  return true
end

local function set_keymaps(buf)
  local km = config.options.keymaps or {}
  local map = function(action, fn, desc)
    local lhs = km[action]
    if lhs and lhs ~= false then
      vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, nowait = true, desc = desc })
    end
  end
  map("next_signal", function()
    if session and #session.watched > 0 then
      session.selected_idx = clamp(session.selected_idx + 1, 1, #session.watched)
      M.refresh()
    end
  end, "Select next signal")
  map("prev_signal", function()
    if session and #session.watched > 0 then
      session.selected_idx = clamp(session.selected_idx - 1, 1, #session.watched)
      M.refresh()
    end
  end, "Select prev signal")
  map("move_signal_down", function() M.move_signal(1) end, "Move signal down")
  map("move_signal_up", function() M.move_signal(-1) end, "Move signal up")
  map("step_left", function() step_cursor(-1) end, "Step cursor left")
  map("step_right", function() step_cursor(1) end, "Step cursor right")
  map("pan_left", function() pan(-1) end, "Pan window left")
  map("pan_right", function() pan(1) end, "Pan window right")
  map("zoom_in", function() zoom(0.5) end, "Zoom in")
  map("zoom_in_alt", function() zoom(0.5) end, "Zoom in")
  map("zoom_out", function() zoom(2.0) end, "Zoom out")
  map("zoom_full", M.zoom_full, "Zoom full")
  map("zoom_marker", M.zoom_marker, "Fit marker to cursor")
  map("jump_start", function()
    if session then M.goto_time(session.meta.time_min) end
  end, "Jump to waveform start")
  map("jump_end", function()
    if session then M.goto_time(session.meta.time_max) end
  end, "Jump to waveform end")
  map("jump_time", function()
    if not session then return end
    vim.ui.input({ prompt = "vimwave goto time (" .. session.meta.timescale .. "): " }, function(input)
      local t = tonumber(input)
      if t then M.goto_time(t) end
    end)
  end, "Jump to timestamp")
  map("focus_difference", M.focus_difference, "Focus comparison evidence")
  map("next_transaction", function() M.transaction("next") end, "Next transaction")
  map("prev_transaction", function() M.transaction("prev") end, "Previous transaction")
  map("next_fault", function() M.transaction("next_error") end, "Next decode fault")
  map("prev_fault", function() M.transaction("prev_error") end, "Previous decode fault")
  map("next_edge", function() M.jump_edge("next", "any") end, "Next edge")
  map("prev_edge", function() M.jump_edge("prev", "any") end, "Prev edge")
  map("next_rising", function() M.jump_edge("next", "rising") end, "Next rising edge")
  map("prev_rising", function() M.jump_edge("prev", "rising") end, "Prev rising edge")
  map("next_falling", function() M.jump_edge("next", "falling") end, "Next falling edge")
  map("prev_falling", function() M.jump_edge("prev", "falling") end, "Prev falling edge")
  map("toggle_marker", M.toggle_marker, "Toggle measurement marker")
  map("toggle_clock", M.toggle_clock, "Pin/unpin reference clock")
  map("cycle_radix", M.cycle_radix, "Cycle width-compatible signal format")
  map("pick_format", function() M.pick_format() end, "Pick signal format / fixed-point / mapping")
  map("add_signal", M.add_signal, "Open Scope Tree signal picker")
  map("search_signal", function() M.search_signal() end, "Live fuzzy search signals")
  map("find_condition", function() M.find(nil, "next") end, "Find condition in time")
  map("find_next", function() M.find(session and session.last_find_expr, "next") end, "Next condition match")
  map("find_prev", function() M.find(session and session.last_find_expr, "prev") end, "Prev condition match")
  map("remove_signal", M.remove_signal, "Remove signal")
  map("inspect_signal", M.inspect_selected, "Inspect selected signal (full-width hover card)")
  map("yank_value", M.yank_selected, "Yank full decoded value at T")
  map("goto_definition", function() rtl.goto_definition() end, "Jump to RTL signal declaration")
  map("toggle_rtl", function() rtl.toggle_annotations() end, "Toggle live RTL annotations")
  map("reload", M.reload, "Reload waveform from disk")
  map("close", M.close, "Close vimwave")

  -- Intuitive arrow-key navigation + mouse click inside the waveform split
  vim.keymap.set("n", "<Down>", function()
    if session and #session.watched > 0 then
      session.selected_idx = clamp(session.selected_idx + 1, 1, #session.watched)
      M.refresh()
    end
  end, { buffer = buf, silent = true, nowait = true, desc = "Select next signal" })
  vim.keymap.set("n", "<Up>", function()
    if session and #session.watched > 0 then
      session.selected_idx = clamp(session.selected_idx - 1, 1, #session.watched)
      M.refresh()
    end
  end, { buffer = buf, silent = true, nowait = true, desc = "Select prev signal" })
  vim.keymap.set("n", "<Left>", function() step_cursor(-1) end, { buffer = buf, silent = true, nowait = true, desc = "Step cursor left" })
  vim.keymap.set("n", "<Right>", function() step_cursor(1) end, { buffer = buf, silent = true, nowait = true, desc = "Step cursor right" })
  vim.keymap.set("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if not session or pos.winid ~= session.win then
      return
    end
    local changed = false
    local header = session.header_lines or 3
    if pos.line > header and pos.line <= (header + #session.watched) then
      session.selected_idx = pos.line - header
      changed = true
    end
    local label_w, val_w = widths(session)
    local wave_start = label_w + 1 + val_w + 2 -- 1-indexed screen col after `│`
    local wave_cols = session.last_wave_cols or compute_wave_cols(session.win, label_w, val_w)
    if pos.wincol >= wave_start and wave_cols > 0 then
      local rel = clamp(pos.wincol - wave_start, 0, wave_cols - 1)
      local span = math.max(0, session.t_end - session.t_start)
      session.cursor_t = clamp(
        session.t_start + math.floor((rel * span) / math.max(1, wave_cols - 1)),
        session.meta.time_min,
        session.meta.time_max
      )
      changed = true
    end
    if changed then
      M.refresh()
    end
  end, { buffer = buf, silent = true, nowait = true, desc = "Click signal row or waveform timestamp" })
end

function M.open(path)
  path = path:gsub("^~/", vim.fn.expand("~") .. "/")
  local abs = vim.fn.fnamemodify(path, ":p")
  local err, meta = rpc.request_sync("wave/open", { path = abs })
  if err then
    vim.notify("[vimwave] " .. err, vim.log.levels.ERROR)
    return false
  end

  local max_watch = config.options.default_watched_count
  if max_watch == nil then
    max_watch = 12
  end
  local eager_limit = config.options.eager_hierarchy_limit or 2000
  local hierarchy_loaded = (meta.num_signals or 0) <= eager_limit

  local initial_signals = {}
  if hierarchy_loaded then
    local herr, hier = rpc.request_sync("wave/hierarchy", {})
    if herr or not hier then
      vim.notify("[vimwave] " .. (herr or "failed to read hierarchy"), vim.log.levels.ERROR)
      return false
    end
    initial_signals = hier.signals or {}
  elseif max_watch > 0 then
    -- Lazy open (> eager_hierarchy_limit): fetch only the first `max_watch` signals (~1 KB).
    local serr, sres = rpc.request_sync("wave/search_signals", { query = "", limit = max_watch })
    if not serr and sres and sres.signals then
      initial_signals = sres.signals
    end
  end

  local by_id, by_name = build_name_maps(initial_signals)
  local watched = {}
  local clock_id = nil
  for i, sig in ipairs(initial_signals) do
    if i <= max_watch then
      table.insert(watched, sig.id)
      if not clock_id and matches_clock_name(sig.name) then
        clock_id = sig.id
      end
    end
  end

  -- Reuse existing vimwave window if still valid and showing vimwave buffer
  local win, buf
  if session
    and vim.api.nvim_win_is_valid(session.win)
    and vim.api.nvim_buf_is_valid(session.buf)
    and vim.api.nvim_win_get_buf(session.win) == session.buf
  then
    win = session.win
    buf = session.buf
    vim.api.nvim_set_current_win(win)
  else
    vim.cmd(config.options.split_cmd or "botright 16split")
    win = vim.api.nvim_get_current_win()
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_win_set_buf(win, buf)
    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].swapfile = false
    vim.bo[buf].filetype = "vimwave"
    vim.wo[win].wrap = false
    vim.wo[win].cursorline = true
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = "no"
    set_keymaps(buf)

    vim.api.nvim_create_autocmd("CursorMoved", {
      buffer = buf,
      callback = function()
        if not session or session.syncing_cursor or #session.watched == 0 then
          return
        end
        if vim.api.nvim_get_current_win() ~= session.win then
          return
        end
        local lnum = vim.api.nvim_win_get_cursor(session.win)[1]
        local header = session.header_lines or 3
        if lnum > header and lnum <= (header + #session.watched) then
          local idx = lnum - header
          if idx ~= session.selected_idx then
            session.selected_idx = idx
            M.refresh()
          end
        end
      end,
    })

    vim.api.nvim_create_autocmd("WinResized", {
      group = vim.api.nvim_create_augroup("VimwaveResize", { clear = true }),
      callback = function()
        if not session or not vim.api.nvim_win_is_valid(session.win) then
          return
        end
        local lw, vw = widths(session)
        local new_cols = compute_wave_cols(session.win, lw, vw)
        if new_cols ~= session.last_wave_cols then
          M.refresh()
        end
      end,
    })
  end

  session = {
    buf = buf,
    win = win,
    meta = meta,
    hierarchy_loaded = hierarchy_loaded,
    by_id = by_id,
    by_name = by_name,
    watched = watched,
    formats = {},
    selected_idx = 1,
    t_start = meta.time_min,
    t_end = meta.time_max,
    cursor_t = meta.time_min,
    marker_t = nil,
    clock_id = clock_id,
    last_wave_cols = nil,
    render_gen = 0,
    completed_gen = 0,
    stale_renders_dropped = 0,
  }

  rtl.on_session_open(session)
  start_watcher(abs)
  if config.options.auto_load_workspace ~= false then
    workspace.load(session, nil, M, true)
  end
  M.refresh()
  return true
end

function M.save_workspace(path)
  return workspace.save(session, path)
end

function M.load_workspace(path)
  return workspace.load(session, path, M, false)
end

function M.import_gtkw(path)
  return workspace.import_gtkw(session, path, M)
end

function M.close()
  stop_watcher()
  picker.close()
  rtl.on_session_close()
  if session and vim.api.nvim_win_is_valid(session.win) then
    vim.api.nvim_win_close(session.win, true)
  end
  session = nil
end

function M.get_session()
  return session
end

return M
