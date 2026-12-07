--- Batched, non-blocking RTL inline extmark engine with monotonic generation guards.

local config = require("vimwave.config")
local rpc = require("vimwave.rpc")
local render = require("vimwave.render")
local S = require("vimwave.rtl.state")
local parse = require("vimwave.rtl.parse")

local M = {}

--- Clears RTL extmarks on a specific buffer or all loaded buffers.
function M.clear(buf)
  if buf then
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_clear_namespace(buf, S.ns_rtl, 0, -1)
    end
    return
  end
  S.stop_timer()
  S.state.annotate_gen = S.state.annotate_gen + 1
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_is_loaded(b) then
      vim.api.nvim_buf_clear_namespace(b, S.ns_rtl, 0, -1)
    end
  end
end

--- Attaches optional buffer-local RTL keymaps (<leader>wa, <leader>wi, <leader>ws) once per RTL buffer.
function M.attach_buffer_keymaps(buf)
  local opts = S.rtl_opts()
  if opts.attach_keymaps == false then
    return
  end
  if S.state.attached_keymaps[buf] or not S.is_rtl_buffer(buf) then
    return
  end
  S.state.attached_keymaps[buf] = true
  local actions = require("vimwave.rtl.actions")
  local km = opts.keymaps or {}
  local map = function(action, fn, desc)
    local lhs = km[action]
    if lhs and lhs ~= false then
      vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, desc = desc })
    end
  end
  map("watch", function() actions.watch_under_cursor() end, "vimwave: watch signal under cursor")
  map("inspect", function() actions.inspect_under_cursor() end, "vimwave: inspect signal under cursor")
  map("scope", function() actions.set_scope() end, "vimwave: select waveform scope")
end

--- Computes the visible line range [top, bot] for a window (safe for non-current windows).
local function get_window_line_range(win, buf)
  local line_count = vim.api.nvim_buf_line_count(buf)
  if line_count == 0 then
    return 1, 0
  end
  local top, bot = 1, line_count
  local ok = pcall(vim.api.nvim_win_call, win, function()
    top = vim.fn.line("w0")
    bot = vim.fn.line("w$")
  end)
  if not ok or top < 1 or bot < top then
    return 1, line_count
  end
  local win_h = vim.api.nvim_win_get_height(win)
  if (bot - top + 1) < win_h then
    bot = math.min(line_count, top + win_h - 1)
  end
  return math.max(1, top), math.min(line_count, bot)
end

local function apply_extmarks(plan, values, opts, t0, cursor_t, query_count)
  local val_by_id = {}
  for _, v in ipairs(values) do
    val_by_id[v.id] = v
  end

  local hl_changes = (opts.highlight_changes ~= false)
  local virt_pos = opts.virt_text_pos or "eol"
  local prefix = opts.prefix or "  // "
  local extmark_count = 0

  for _, entry in ipairs(plan) do
    if vim.api.nvim_buf_is_valid(entry.buf) then
      vim.api.nvim_buf_clear_namespace(entry.buf, S.ns_rtl, 0, -1)
      for _, line_plan in ipairs(entry.lines) do
        local chunks = { { prefix, "VimwaveRtlPrefix" } }
        for i, sig in ipairs(line_plan.sigs) do
          local sample = val_by_id[sig.id]
          if sample then
            if i > 1 then
              table.insert(chunks, { " ", "VimwaveRtlPrefix" })
            end
            local is_changed = hl_changes and (sample.changed == true)
            local name_hl = is_changed and "VimwaveRtlChanged" or "VimwaveRtlName"
            local val_hl = S.KIND_HL[sample.kind] or "VimwaveNormal"
            table.insert(chunks, { sig.name .. "=", name_hl })
            table.insert(chunks, { tostring(sample.display or ""), val_hl })
          end
        end
        if #chunks > 1 then
          pcall(vim.api.nvim_buf_set_extmark, entry.buf, S.ns_rtl, line_plan.lnum - 1, 0, {
            virt_text = chunks,
            virt_text_pos = virt_pos,
            hl_mode = "combine",
          })
          extmark_count = extmark_count + 1
        end
      end
    end
  end

  local elapsed = S.hrtime_ms() - t0
  local st = S.state.stats
  st.refresh_count = st.refresh_count + 1
  st.last_refresh_ms = elapsed
  st.total_refresh_ms = st.total_refresh_ms + elapsed
  st.last_signal_count = query_count
  st.last_extmark_count = extmark_count
  st.last_time = cursor_t
  return extmark_count
end

--- Refreshes RTL inline extmarks across visible RTL windows in ONE batched `wave/value_at` RPC.
--- Uses non-blocking async RPC with a monotonic generation guard unless `opts.sync == true`
--- or `config.options.async_render == false`.
function M.refresh_now(session, req_opts)
  session = session or S.get_session()
  if not session or not S.is_enabled() then
    M.clear()
    return 0
  end

  local t0 = S.hrtime_ms()
  render.setup_highlights()

  local opts = S.rtl_opts()
  local max_per_line = opts.max_signals_per_line or 4
  local mode = opts.annotate_mode or "viewport"
  local hl_changes = (opts.highlight_changes ~= false)

  -- Collect visible RTL buffers and merged visible line ranges
  local buf_ranges = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      if S.is_rtl_buffer(buf) then
        M.attach_buffer_keymaps(buf)
        local top, bot = get_window_line_range(win, buf)
        local cur = buf_ranges[buf]
        if not cur then
          buf_ranges[buf] = { top = top, bot = bot }
        else
          cur.top = math.min(cur.top, top)
          cur.bot = math.max(cur.bot, bot)
        end
      end
    end
  end

  local plan = {}
  local query_ids = {}
  local query_seen = {}

  for buf, range in pairs(buf_ranges) do
    local scope_path = parse.resolve_scope(buf, session)
    local scope_entry = scope_path and parse.ensure_scope_signals(session, scope_path) or nil
    if scope_entry and scope_entry.signals then
      local parsed = parse.parse_buffer(buf)
      local buf_lines = {}
      for lnum = range.top, range.bot do
        local cand_list = (mode == "declarations") and parsed.decl_lines[lnum] or parsed.line_idents[lnum]
        if cand_list and #cand_list > 0 then
          local line_sigs = {}
          for _, ident in ipairs(cand_list) do
            local sig = scope_entry.signals[ident]
            if sig then
              table.insert(line_sigs, sig)
              if not query_seen[sig.id] and #query_ids < 512 then
                query_seen[sig.id] = true
                table.insert(query_ids, sig.id)
              end
              if #line_sigs >= max_per_line then
                break
              end
            end
          end
          if #line_sigs > 0 then
            table.insert(buf_lines, { lnum = lnum, sigs = line_sigs })
          end
        end
      end
      table.insert(plan, { buf = buf, lines = buf_lines })
    else
      vim.api.nvim_buf_clear_namespace(buf, S.ns_rtl, 0, -1)
    end
  end

  if #query_ids == 0 then
    for _, entry in ipairs(plan) do
      if vim.api.nvim_buf_is_valid(entry.buf) then
        vim.api.nvim_buf_clear_namespace(entry.buf, S.ns_rtl, 0, -1)
      end
    end
    return 0
  end

  local formats = vim.empty_dict()
  for _, id in ipairs(query_ids) do
    local fmt = session.formats and session.formats[id]
    if fmt then
      formats[tostring(id)] = fmt
    end
  end

  S.state.annotate_gen = S.state.annotate_gen + 1
  local gen = S.state.annotate_gen
  local cursor_t = session.cursor_t
  local payload = {
    signal_ids = query_ids,
    time = cursor_t,
    formats = formats,
    include_changed = hl_changes,
  }

  S.state.stats.rpc_calls = S.state.stats.rpc_calls + 1
  local use_sync = (req_opts and req_opts.sync) or (config.options.async_render == false)

  if use_sync then
    local err, res = rpc.request_sync("wave/value_at", payload)
    if err or not res or not res.values then
      return 0
    end
    S.state.completed_annotate_gen = gen
    return apply_extmarks(plan, res.values, opts, t0, cursor_t, #query_ids)
  end

  rpc.request("wave/value_at", payload, function(err, res)
    -- Discard stale reply if a newer refresh was scheduled or session closed.
    if S.state.annotate_gen ~= gen or not S.is_enabled() or S.get_session() ~= session then
      S.state.stats.stale_drops = S.state.stats.stale_drops + 1
      return
    end
    S.state.completed_annotate_gen = gen
    if err or not res or not res.values then
      return
    end
    apply_extmarks(plan, res.values, opts, t0, cursor_t, #query_ids)
  end)
  return 0
end

--- Waits for any in-flight async annotation RPC to land (useful for tests/scripts).
function M.flush(timeout_ms)
  vim.wait(timeout_ms or config.options.rpc_timeout_ms or 2000, function()
    return S.state.completed_annotate_gen >= S.state.annotate_gen and not S.state.timer_pending
  end, 2)
end

--- Schedules a debounced RTL annotation refresh (or immediate when debounce_ms <= 0).
function M.schedule_refresh(opts)
  if not S.is_enabled() then
    return
  end
  local session = S.get_session()
  if not session then
    return
  end

  local debounce_ms = S.rtl_opts().debounce_ms
  if debounce_ms == nil then
    debounce_ms = 30
  end
  if (opts and opts.immediate) or debounce_ms <= 0 then
    S.stop_timer()
    M.refresh_now(session, { sync = (opts and opts.sync) or (config.options.async_render == false) })
    return
  end

  local uv = vim.uv or vim.loop
  if not uv or not uv.new_timer then
    M.refresh_now(session)
    return
  end

  if S.state.timer_pending then
    S.state.stats.coalesced_skips = S.state.stats.coalesced_skips + 1
  end
  if not S.state.timer then
    S.state.timer = uv.new_timer()
  else
    pcall(S.state.timer.stop, S.state.timer)
  end
  S.state.timer_pending = true
  S.state.timer:start(debounce_ms, 0, vim.schedule_wrap(function()
    S.state.timer_pending = false
    local cur = S.get_session()
    if cur and S.is_enabled() then
      M.refresh_now(cur)
    end
  end))
end

function M.on_session_open(session)
  S.state.session_gen = S.state.session_gen + 1
  S.state.scope_cache = {}
  if session then
    session.scope_index = nil
    parse.build_scope_index(session)
  end

  local group = vim.api.nvim_create_augroup(S.augroup_name, { clear = true })
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local b = vim.api.nvim_win_get_buf(win)
      if S.is_rtl_buffer(b) then
        M.attach_buffer_keymaps(b)
      end
    end
  end
  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, {
    group = group,
    callback = function(ev)
      if S.get_session() and S.is_rtl_buffer(ev.buf) then
        M.attach_buffer_keymaps(ev.buf)
        if S.is_enabled() then
          M.schedule_refresh()
        end
      end
    end,
  })
  vim.api.nvim_create_autocmd("WinScrolled", {
    group = group,
    callback = function(ev)
      if S.get_session() and S.is_enabled() and S.is_rtl_buffer(ev.buf) then
        M.schedule_refresh()
      end
    end,
  })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    callback = function(ev)
      if S.get_session() and S.is_enabled() and S.is_rtl_buffer(ev.buf) then
        M.schedule_refresh()
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev)
      S.state.parse_cache[ev.buf] = nil
      S.state.scope_cache[ev.buf] = nil
      S.state.attached_keymaps[ev.buf] = nil
    end,
  })
end

function M.on_session_refresh(session)
  if session and S.is_enabled() then
    M.schedule_refresh()
  end
end

function M.on_session_close()
  S.stop_timer()
  M.clear()
  pcall(vim.api.nvim_del_augroup_by_name, S.augroup_name)
  if S.state.inspect_win and vim.api.nvim_win_is_valid(S.state.inspect_win) then
    pcall(vim.api.nvim_win_close, S.state.inspect_win, true)
  end
  S.state.inspect_win = nil
  S.state.inspect_buf = nil
end

function M.annotate()
  local session = S.get_session()
  if not session then
    vim.notify("[vimwave] no active waveform session", vim.log.levels.WARN)
    return 0
  end
  S.state.enabled = true
  return M.refresh_now(session, { sync = true })
end

function M.toggle_annotations()
  local next_state = not S.is_enabled()
  S.state.enabled = next_state
  if next_state then
    local session = S.get_session()
    if session then
      M.refresh_now(session, { sync = true })
    end
  else
    M.clear()
  end
  return next_state
end

return M
