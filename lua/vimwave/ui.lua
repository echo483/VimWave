local config = require("vimwave.config")
local rpc = require("vimwave.rpc")
local render = require("vimwave.render")
local rtl = require("vimwave.rtl")

local M = {}

local session = nil

local function clamp(x, lo, hi)
  if hi < lo then
    return lo
  end
  return math.max(lo, math.min(hi, x))
end

local function compute_wave_cols(win, label_w, val_w)
  local w = vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_width(win) or 100
  return math.max(16, w - (label_w + 1 + val_w + 2))
end

local function build_name_maps(signals)
  local by_id = {}
  local by_name = {}
  for _, s in ipairs(signals) do
    by_id[s.id] = s
    by_name[s.full_name] = s
  end
  return by_id, by_name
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

local function resolve_signal_id(sig_id_or_name)
  if not session then
    return nil
  end
  if type(sig_id_or_name) == "number" then
    return session.by_id[sig_id_or_name] and sig_id_or_name or nil
  end
  if type(sig_id_or_name) == "string" then
    if session.by_name[sig_id_or_name] then
      return session.by_name[sig_id_or_name].id
    end
    for _, id in ipairs(session.watched) do
      local info = session.by_id[id]
      if info and info.name == sig_id_or_name then
        return id
      end
    end
    for id, info in pairs(session.by_id) do
      if info.name == sig_id_or_name then
        return id
      end
    end
  end
  return nil
end

function M.refresh()
  if not session or not vim.api.nvim_buf_is_valid(session.buf) then
    return
  end
  local label_w = config.options.label_width or 20
  local val_w = config.options.val_width or 14
  local wave_cols = compute_wave_cols(session.win, label_w, val_w)
  session.last_wave_cols = wave_cols

  local formats = vim.empty_dict()
  for id, fmt in pairs(session.formats) do
    formats[tostring(id)] = fmt
  end

  local tracks = {}
  local cursor_values = nil
  if #session.watched > 0 then
    local err, win_res = rpc.request_sync("wave/query_window", {
      signal_ids = session.watched,
      t_start = session.t_start,
      t_end = session.t_end,
      width = wave_cols,
      formats = formats,
    })
    if err then
      vim.notify("[vimwave] " .. err, vim.log.levels.ERROR)
      return
    end
    tracks = win_res.tracks

    local _, val_res = rpc.request_sync("wave/value_at", {
      signal_ids = session.watched,
      time = session.cursor_t,
      formats = formats,
    })
    cursor_values = val_res and val_res.values or nil
  end

  local meas = nil
  if session.marker_t ~= nil then
    local _, mres = rpc.request_sync("wave/measure", {
      t_a = session.marker_t,
      t_b = session.cursor_t,
      clock_id = session.clock_id,
    })
    meas = mres
  end

  render.draw(session.buf, {
    meta = session.meta,
    t_start = session.t_start,
    t_end = session.t_end,
    cursor_t = session.cursor_t,
    marker_t = session.marker_t,
    measure = meas,
    clock_id = session.clock_id,
    selected_idx = session.selected_idx,
    tracks = tracks,
    cursor_values = cursor_values,
    label_width = label_w,
    val_width = val_w,
    wave_cols = wave_cols,
  })

  rtl.on_session_refresh(session)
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

function M.watch_signal(sig_id_or_name)
  if not session then
    return false
  end
  local id = resolve_signal_id(sig_id_or_name)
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
  local label_w = config.options.label_width or 20
  local val_w = config.options.val_width or 14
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
  local _, tr = rpc.request_sync("wave/translators", {})
  local list = (tr and tr.translators) or { "hex", "bin", "udec", "sdec", "ascii" }
  local cur = session.formats[sig_id] or "hex"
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
  local err, hier = rpc.request_sync("wave/hierarchy", {})
  if err or not hier then
    vim.notify("[vimwave] " .. (err or "failed to fetch hierarchy"), vim.log.levels.ERROR)
    return
  end
  session.by_id, session.by_name = build_name_maps(hier.signals)
  vim.ui.select(hier.signals, {
    prompt = "vimwave: add signal",
    format_item = function(item)
      return string.format("%s [%db] (%s)", item.full_name, item.width, item.var_type)
    end,
  }, function(choice)
    if choice then
      table.insert(session.watched, choice.id)
      session.selected_idx = #session.watched
      M.refresh()
    end
  end)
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
--- by stable `full_name` (survives adding/removing wires in RTL).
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
  local herr, hier = rpc.request_sync("wave/hierarchy", {})
  if herr or not hier then
    vim.notify("[vimwave] reload hierarchy failed: " .. (herr or "unknown"), vim.log.levels.ERROR)
    return false
  end

  local by_id, by_name = build_name_maps(hier.signals)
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

  session.meta = meta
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
  map("next_edge", function() M.jump_edge("next", "any") end, "Next edge")
  map("prev_edge", function() M.jump_edge("prev", "any") end, "Prev edge")
  map("next_rising", function() M.jump_edge("next", "rising") end, "Next rising edge")
  map("prev_rising", function() M.jump_edge("prev", "rising") end, "Prev rising edge")
  map("next_falling", function() M.jump_edge("next", "falling") end, "Next falling edge")
  map("prev_falling", function() M.jump_edge("prev", "falling") end, "Prev falling edge")
  map("toggle_marker", M.toggle_marker, "Toggle measurement marker")
  map("toggle_clock", M.toggle_clock, "Pin/unpin reference clock")
  map("cycle_radix", M.cycle_radix, "Cycle signal radix/translator")
  map("add_signal", M.add_signal, "Add signal")
  map("remove_signal", M.remove_signal, "Remove signal")
  map("goto_definition", function() rtl.goto_definition() end, "Jump to RTL signal declaration")
  map("toggle_rtl", function() rtl.toggle_annotations() end, "Toggle live RTL annotations")
  map("reload", M.reload, "Reload waveform from disk")
  map("close", M.close, "Close vimwave")
end

function M.open(path)
  local abs = vim.fn.fnamemodify(path, ":p")
  local err, meta = rpc.request_sync("wave/open", { path = abs })
  if err then
    vim.notify("[vimwave] " .. err, vim.log.levels.ERROR)
    return false
  end

  local herr, hier = rpc.request_sync("wave/hierarchy", {})
  if herr or not hier then
    vim.notify("[vimwave] " .. (herr or "failed to read hierarchy"), vim.log.levels.ERROR)
    return false
  end

  local by_id, by_name = build_name_maps(hier.signals)
  local max_watch = config.options.default_watched_count
  if max_watch == nil then
    max_watch = 12
  end
  local watched = {}
  local clock_id = nil
  for i, sig in ipairs(hier.signals) do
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
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = "no"
    set_keymaps(buf)

    vim.api.nvim_create_autocmd("WinResized", {
      group = vim.api.nvim_create_augroup("VimwaveResize", { clear = true }),
      callback = function()
        if not session or not vim.api.nvim_win_is_valid(session.win) then
          return
        end
        local lw = config.options.label_width or 20
        local vw = config.options.val_width or 14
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
  }

  rtl.on_session_open(session)
  M.refresh()
  return true
end

function M.close()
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
