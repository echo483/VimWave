--- Bidirectional RTL <-> Waveform user actions:
--- `:VimwaveWatch`, `:VimwaveInspect`, `:VimwaveScope`, and waveform `gd` (`goto_definition`).

local rpc = require("vimwave.rpc")
local S = require("vimwave.rtl.state")
local parse = require("vimwave.rtl.parse")
local annotate = require("vimwave.rtl.annotate")

local M = {}

--- Resolves the signal under the cursor in `buf` (defaults to current buffer).
function M.resolve_signal_under_cursor(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local session = S.get_session()
  if not session then
    return nil, "no active waveform session"
  end
  local ident = vim.fn.expand("<cword>")
  if not ident or ident == "" then
    return nil, "no identifier under cursor"
  end
  local scope_path = parse.resolve_scope(buf, session)
  if not scope_path then
    return nil, "could not resolve waveform scope for buffer (use :VimwaveScope)"
  end
  local entry = parse.ensure_scope_signals(session, scope_path)
  if not entry or not entry.signals then
    return nil, "scope '" .. scope_path .. "' not found in active waveform"
  end
  local sig = entry.signals[ident]
  if not sig then
    return nil, string.format("signal '%s' not found in scope '%s'", ident, scope_path)
  end
  return sig, nil
end

--- RTL -> Waveform: adds the signal under cursor to the waveform split (or focuses it).
function M.watch_under_cursor(buf)
  local sig, err = M.resolve_signal_under_cursor(buf)
  if not sig then
    vim.notify("[vimwave] " .. err, vim.log.levels.WARN)
    return nil, err
  end
  local ui = require("vimwave.ui")
  local ok = ui.watch_signal(sig)
  if not ok then
    return nil, "failed to watch " .. sig.full_name
  end
  return sig.full_name, nil
end

--- Opens a floating multi-radix inspection card for any resolved signal `sig` at T.
function M.inspect_signal(sig, anchor_buf)
  local session = S.get_session()
  if not session or not sig then
    return nil, "no active waveform session or signal"
  end
  local fmt = (session.formats and session.formats[sig.id]) or "hex"
  local formats = vim.empty_dict()
  formats[tostring(sig.id)] = fmt

  local verr, vres = rpc.request_sync("wave/value_at", {
    signal_ids = { sig.id },
    time = session.cursor_t,
    formats = formats,
    include_changed = true,
    include_radices = true,
  })
  if verr or not vres or not vres.values or not vres.values[1] then
    local msg = verr or "failed to sample signal"
    vim.notify("[vimwave] " .. msg, vim.log.levels.ERROR)
    return nil, msg
  end
  local sample = vres.values[1]

  local _, prev_edge = rpc.request_sync("wave/edge", {
    signal_id = sig.id,
    time = session.cursor_t,
    direction = "prev",
    kind = "any",
  })
  local _, next_edge = rpc.request_sync("wave/edge", {
    signal_id = sig.id,
    time = session.cursor_t,
    direction = "next",
    kind = "any",
  })

  local prev_str = (prev_edge and prev_edge.found and prev_edge.time ~= nil) and tostring(prev_edge.time) or "none"
  local next_str = (next_edge and next_edge.found and next_edge.time ~= nil) and tostring(next_edge.time) or "none"
  local chg_tag = sample.changed and " [CHANGED]" or ""

  local card_lines = {
    string.format("%s [%db] (%s)", sig.full_name, sig.width, sig.var_type),
    string.format("T = %d (%s)%s", session.cursor_t, session.meta.timescale, chg_tag),
    string.format("Value (%s): %s  [%s]", fmt, sample.display, sample.kind),
  }
  if #tostring(sample.bin or "") > 24 then
    table.insert(card_lines, string.format("Hex: %s", sample.hex))
    table.insert(card_lines, string.format("Bin: %s", sample.bin))
  else
    table.insert(card_lines, string.format("Hex: %s  │  Bin: %s", sample.hex, sample.bin))
  end
  table.insert(card_lines, string.format("Udec: %s  │  Sdec: %s", tostring(sample.udec or "-"), tostring(sample.sdec or "-")))
  table.insert(card_lines, string.format("Edges: prev=%s  │  next=%s", prev_str, next_str))

  if S.state.inspect_win and vim.api.nvim_win_is_valid(S.state.inspect_win) then
    pcall(vim.api.nvim_win_close, S.state.inspect_win, true)
  end

  local fbuf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(fbuf, 0, -1, false, card_lines)
  vim.bo[fbuf].modifiable = false
  vim.bo[fbuf].bufhidden = "wipe"

  local width = 20
  for _, l in ipairs(card_lines) do
    width = math.max(width, vim.fn.strdisplaywidth(l))
  end
  width = math.min(width + 2, math.max(30, vim.o.columns - 4))

  local ok_win, fwin = pcall(vim.api.nvim_open_win, fbuf, false, {
    relative = "cursor",
    row = 1,
    col = 0,
    width = width,
    height = #card_lines,
    style = "minimal",
    border = "rounded",
    focusable = false,
  })
  if ok_win then
    vim.wo[fwin].wrap = true
    S.state.inspect_win = fwin
    S.state.inspect_buf = fbuf
    vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "BufLeave" }, {
      buffer = anchor_buf or vim.api.nvim_get_current_buf(),
      once = true,
      callback = function()
        if S.state.inspect_win and vim.api.nvim_win_is_valid(S.state.inspect_win) then
          pcall(vim.api.nvim_win_close, S.state.inspect_win, true)
        end
        S.state.inspect_win = nil
        S.state.inspect_buf = nil
      end,
    })
  end

  return {
    signal = sig,
    sample = sample,
    format = fmt,
    prev_edge = prev_edge,
    next_edge = next_edge,
    lines = card_lines,
    win = ok_win and fwin or nil,
    buf = fbuf,
  }, nil
end

--- RTL -> Waveform: opens a floating hover card inspecting the signal under cursor at T.
function M.inspect_under_cursor(buf)
  local sig, err = M.resolve_signal_under_cursor(buf)
  if not sig then
    vim.notify("[vimwave] " .. err, vim.log.levels.WARN)
    return nil, err
  end
  return M.inspect_signal(sig, buf)
end

--- Bind or switch the waveform scope for `buf` (:VimwaveScope [scope]).
function M.set_scope(scope_arg, buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local session = S.get_session()
  if not session then
    vim.notify("[vimwave] no active waveform session", vim.log.levels.WARN)
    return false
  end

  local function apply(chosen)
    if not chosen or chosen == "" then
      return false
    end
    local sidx = parse.build_scope_index(session)
    if sidx and not sidx.by_scope[chosen] then
      vim.notify("[vimwave] scope '" .. chosen .. "' not found in active waveform", vim.log.levels.WARN)
      return false
    end
    vim.b[buf].vimwave_scope = chosen
    S.state.scope_cache[buf] = nil
    if S.is_enabled() then
      annotate.refresh_now(session, { sync = true })
    end
    return true
  end

  if scope_arg and scope_arg ~= "" then
    return apply(scope_arg)
  end

  local err, res = rpc.request_sync("wave/scopes", {})
  local scopes = (not err and res and res.scopes) or {}
  if #scopes == 0 then
    vim.notify("[vimwave] no scopes available in waveform", vim.log.levels.WARN)
    return false
  end

  vim.ui.select(scopes, {
    prompt = "vimwave: select RTL scope",
    format_item = function(item)
      return string.format("%s (%d signals)", item.scope, item.signal_count)
    end,
  }, function(choice)
    if choice then
      apply(choice.scope)
    end
  end)
  return true
end

--- Waveform -> RTL (`gd`): jumps to the declaration of the currently selected signal
--- in the linked RTL buffer without closing the waveform split.
function M.goto_definition()
  local session = S.get_session()
  if not session or #session.watched == 0 then
    return nil, "no signal selected"
  end
  local sig_id = session.watched[session.selected_idx]
  local sig = sig_id and session.by_id[sig_id]
  if not sig then
    return nil, "selected signal not found"
  end

  local sig_scope = ""
  local suffix = "." .. sig.name
  if #sig.full_name > #suffix and sig.full_name:sub(-#suffix) == suffix then
    sig_scope = sig.full_name:sub(1, #sig.full_name - #suffix)
  end

  local best_buf, best_win, best_line, best_rank = nil, nil, nil, -1
  local win_for_buf = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if w ~= session.win and vim.api.nvim_win_is_valid(w) then
      local b = vim.api.nvim_win_get_buf(w)
      if not win_for_buf[b] then
        win_for_buf[b] = w
      end
    end
  end

  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if S.is_rtl_buffer(b) then
      local parsed = parse.parse_buffer(b)
      local decl_line = parsed.declarations[sig.name]
      local fallback_line = nil
      if not decl_line and parsed.all_idents[sig.name] then
        for lnum, idents in ipairs(parsed.line_idents) do
          for _, id in ipairs(idents) do
            if id == sig.name then
              fallback_line = lnum
              break
            end
          end
          if fallback_line then
            break
          end
        end
      end
      local target_line = decl_line or fallback_line
      if target_line then
        local resolved = parse.resolve_scope(b, session)
        local rank = 0
        if resolved == sig_scope then
          rank = rank + 100
        end
        if decl_line then
          rank = rank + 20
        end
        if win_for_buf[b] then
          rank = rank + 10
        end
        if rank > best_rank then
          best_rank = rank
          best_buf = b
          best_win = win_for_buf[b]
          best_line = target_line
        end
      end
    end
  end

  if not best_buf then
    local msg = string.format("no open RTL buffer defines '%s' (%s)", sig.name, sig.full_name)
    vim.notify("[vimwave] " .. msg, vim.log.levels.INFO)
    return nil, msg
  end

  local target_win = best_win
  if not target_win then
    for _, w in ipairs(vim.api.nvim_list_wins()) do
      if w ~= session.win and vim.api.nvim_win_is_valid(w) then
        target_win = w
        break
      end
    end
  end
  if target_win then
    vim.api.nvim_set_current_win(target_win)
    if vim.api.nvim_win_get_buf(target_win) ~= best_buf then
      vim.api.nvim_win_set_buf(target_win, best_buf)
    end
  else
    vim.cmd("aboveleft split")
    target_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(target_win, best_buf)
  end

  local line_text = vim.api.nvim_buf_get_lines(best_buf, best_line - 1, best_line, false)[1] or ""
  local col_start = line_text:find("%f[%w_]" .. vim.pesc(sig.name) .. "%f[^%w_]")
  local col0 = col_start and (col_start - 1) or 0
  vim.api.nvim_win_set_cursor(target_win, { best_line, col0 })

  return {
    buf = best_buf,
    win = target_win,
    line = best_line,
    col = col0,
    signal = sig.full_name,
  }, nil
end

return M
