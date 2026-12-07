--- Zero-dependency floating Scope Tree & Fuzzy Signal Picker.
--- Scales to 50,000+ net FPGA/ASIC hierarchies without loading flat signal tables into Lua:
---   - Tree mode   (`a` / :VimwavePicker) : O(1) lazy scope expansion via `wave/scopes { parent }`
---                                          + O(K) direct signals via `wave/hierarchy { scope }`
---   - Search mode (`/` / :VimwaveSearch) : daemon-side zero-alloc bounded top-K `wave/search_signals`
---                                          with monotonic `search_gen` stale-reply discarding

local config = require("vimwave.config")
local rpc = require("vimwave.rpc")

local M = {}

local picker = nil

local function get_ui()
  return require("vimwave.ui")
end

local function watched_set(session)
  local set = {}
  for _, id in ipairs((session and session.watched) or {}) do
    set[id] = true
  end
  return set
end

local function close_picker()
  if not picker then
    return
  end
  if picker.win and vim.api.nvim_win_is_valid(picker.win) then
    pcall(vim.api.nvim_win_close, picker.win, true)
  end
  picker = nil
end

M.close = close_picker

--- Fetches immediate child scopes of `parent` ("" for root) with per-session caching.
local function fetch_child_scopes(session, parent)
  session.tree_children = session.tree_children or {}
  if session.tree_children[parent] then
    return session.tree_children[parent]
  end
  local err, res = rpc.request_sync("wave/scopes", { parent = parent })
  if err or not res or not res.scopes then
    return {}
  end
  session.tree_children[parent] = res.scopes
  return res.scopes
end

--- Fetches direct local signals of `scope` (O(K) on daemon) with per-session caching.
local function fetch_scope_signals(session, scope)
  session.tree_signals = session.tree_signals or {}
  if session.tree_signals[scope] then
    return session.tree_signals[scope]
  end
  local err, res = rpc.request_sync("wave/hierarchy", { scope = scope })
  if err or not res or not res.signals then
    return {}
  end
  get_ui().register_signals(res.signals)
  session.tree_signals[scope] = res.signals
  return res.signals
end

--- Flattens expanded tree nodes into display rows:
---   { kind = "scope", depth, scope, info }
---   { kind = "signal", depth, scope, signal }
local function build_tree_rows(session, expanded)
  local rows = {}
  local function walk(parent, depth)
    local children = fetch_child_scopes(session, parent)
    for _, sc in ipairs(children) do
      table.insert(rows, {
        kind = "scope",
        depth = depth,
        scope = sc.scope,
        parent = parent,
        info = sc,
      })
      if expanded[sc.scope] then
        walk(sc.scope, depth + 1)
        if (sc.signal_count or 0) > 0 then
          local sigs = fetch_scope_signals(session, sc.scope)
          for _, sig in ipairs(sigs) do
            table.insert(rows, {
              kind = "signal",
              depth = depth + 1,
              scope = sc.scope,
              signal = sig,
            })
          end
        end
      end
    end
  end
  walk("", 0)
  return rows
end

local function render_picker()
  if not picker or not vim.api.nvim_buf_is_valid(picker.buf) then
    return
  end
  local session = get_ui().get_session()
  if not session then
    close_picker()
    return
  end

  local wset = watched_set(session)
  local lines = {}
  local header_lines = 2

  if picker.mode == "tree" then
    picker.rows = build_tree_rows(session, picker.expanded)
    table.insert(lines, string.format(
      " Scope Tree │ %d total signals │ l/<CR>:expand/add  h:collapse  <Space>:toggle  /:search  q:close",
      session.meta.num_signals or 0
    ))
    table.insert(lines, string.rep("─", math.max(20, picker.width)))
    for _, row in ipairs(picker.rows) do
      local indent = string.rep("  ", row.depth)
      if row.kind == "scope" then
        local icon = picker.expanded[row.scope] and "▾ " or "▸ "
        local sc = row.info
        local meta = {}
        if (sc.child_scope_count or 0) > 0 then
          table.insert(meta, string.format("%d scopes", sc.child_scope_count))
        end
        if (sc.signal_count or 0) > 0 then
          table.insert(meta, string.format("%d local", sc.signal_count))
        end
        if (sc.total_signals or 0) ~= (sc.signal_count or 0) then
          table.insert(meta, string.format("%d total", sc.total_signals))
        end
        table.insert(lines, string.format("%s%s%s  (%s)", indent, icon, sc.leaf, table.concat(meta, ", ")))
      else
        local sig = row.signal
        local mark = wset[sig.id] and "[✓]" or "[ ]"
        table.insert(lines, string.format("%s%s %s [%db] (%s)", indent, mark, sig.name, sig.width, sig.var_type))
      end
    end
  else
    local scope_tag = (picker.scope_prefix and picker.scope_prefix ~= "")
      and ("scope:" .. picker.scope_prefix)
      or "all scopes"
    local trunc = picker.search_truncated and "+" or ""
    table.insert(lines, string.format(
      " Search [%s]: \"%s\" │ %d/%d%s │ /:query  s:scope  t:tree  <Space>:toggle  <CR>:add  q:close",
      scope_tag,
      picker.query or "",
      #picker.rows,
      picker.search_total or 0,
      trunc
    ))
    table.insert(lines, string.rep("─", math.max(20, picker.width)))
    if #picker.rows == 0 then
      table.insert(lines, "  (no matching signals — press `/` to refine query)")
    else
      for _, row in ipairs(picker.rows) do
        local sig = row.signal
        local mark = wset[sig.id] and "[✓]" or "[ ]"
        table.insert(lines, string.format(" %s %s [%db] (%s)", mark, sig.full_name, sig.width, sig.var_type))
      end
    end
  end

  vim.bo[picker.buf].modifiable = true
  vim.api.nvim_buf_set_lines(picker.buf, 0, -1, false, lines)
  vim.bo[picker.buf].modifiable = false

  if picker.win and vim.api.nvim_win_is_valid(picker.win) then
    local max_lnum = math.max(header_lines + 1, #lines)
    local cur = vim.api.nvim_win_get_cursor(picker.win)[1]
    local target = math.max(header_lines + 1, math.min(cur, max_lnum))
    pcall(vim.api.nvim_win_set_cursor, picker.win, { target, 0 })
  end
end

local function current_row()
  if not picker or not picker.win or not vim.api.nvim_win_is_valid(picker.win) then
    return nil, nil
  end
  local lnum = vim.api.nvim_win_get_cursor(picker.win)[1]
  local idx = lnum - 2
  if idx < 1 or idx > #picker.rows then
    return nil, nil
  end
  return picker.rows[idx], idx
end

--- Runs a daemon-side `wave/search_signals` query with monotonic `search_gen` guard.
function M.run_search(query, opts)
  if not picker then
    return nil
  end
  local session = get_ui().get_session()
  if not session then
    return nil
  end
  picker.mode = "search"
  picker.query = query or ""
  if opts and opts.scope_prefix ~= nil then
    picker.scope_prefix = opts.scope_prefix
  end

  local limit = (config.options.picker and config.options.picker.limit) or 100
  local params = {
    query = picker.query,
    limit = limit,
  }
  if picker.scope_prefix and picker.scope_prefix ~= "" then
    params.scope_prefix = picker.scope_prefix
  end

  picker.search_gen = (picker.search_gen or 0) + 1
  local gen = picker.search_gen

  local function apply_result(err, res)
    if not picker or picker.search_gen ~= gen then
      return
    end
    if err or not res then
      vim.notify("[vimwave] search failed: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    local sigs = res.signals or {}
    get_ui().register_signals(sigs)
    local rows = {}
    for _, sig in ipairs(sigs) do
      table.insert(rows, { kind = "signal", signal = sig })
    end
    picker.rows = rows
    picker.search_total = res.total_matches or #sigs
    picker.search_truncated = res.truncated == true
    render_picker()
  end

  if (opts and opts.sync) or (config.options.async_render == false) then
    local err, res = rpc.request_sync("wave/search_signals", params)
    apply_result(err, res)
    return picker.rows
  end

  rpc.request("wave/search_signals", params, apply_result)
  return nil
end

local function toggle_watch_signal(sig, keep_open)
  local ui = get_ui()
  local session = ui.get_session()
  if not session or not sig then
    return
  end
  local removed = false
  for i, wid in ipairs(session.watched) do
    if wid == sig.id then
      if keep_open then
        table.remove(session.watched, i)
        if session.clock_id == sig.id then
          session.clock_id = nil
        end
        session.selected_idx = math.max(1, math.min(session.selected_idx, math.max(1, #session.watched)))
        ui.refresh()
        removed = true
      else
        session.selected_idx = i
        ui.refresh()
        close_picker()
        return
      end
      break
    end
  end
  if not removed then
    ui.watch_signal(sig)
  end
  if keep_open then
    render_picker()
  else
    close_picker()
  end
end

function M.expand_or_select()
  local row = current_row()
  if not row then
    return false
  end
  if row.kind == "scope" then
    picker.expanded[row.scope] = not picker.expanded[row.scope]
    render_picker()
    return true
  elseif row.kind == "signal" then
    toggle_watch_signal(row.signal, false)
    return true
  end
  return false
end

function M.collapse_or_parent()
  if not picker or picker.mode ~= "tree" then
    return false
  end
  local row = current_row()
  if not row then
    return false
  end
  if row.kind == "scope" and picker.expanded[row.scope] then
    picker.expanded[row.scope] = nil
    render_picker()
    return true
  end
  local target_parent = (row.kind == "signal") and row.scope or row.parent
  if target_parent and target_parent ~= "" then
    for idx, r in ipairs(picker.rows) do
      if r.kind == "scope" and r.scope == target_parent then
        pcall(vim.api.nvim_win_set_cursor, picker.win, { idx + 2, 0 })
        return true
      end
    end
  end
  return false
end

function M.toggle_watch_current()
  local row = current_row()
  if not row then
    return false
  end
  if row.kind == "signal" then
    toggle_watch_signal(row.signal, true)
    return true
  elseif row.kind == "scope" then
    picker.expanded[row.scope] = not picker.expanded[row.scope]
    render_picker()
    return true
  end
  return false
end

local function prompt_search()
  if not picker then
    return
  end
  local default_q = picker.query or ""
  vim.ui.input({ prompt = "vimwave search signals: ", default = default_q }, function(input)
    if input ~= nil and picker then
      M.run_search(input)
    end
  end)
end

local function set_picker_keymaps(buf)
  local map = function(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  map("<CR>", M.expand_or_select, "Expand scope or watch signal")
  map("l", function()
    local row = current_row()
    if row and row.kind == "scope" and not picker.expanded[row.scope] then
      picker.expanded[row.scope] = true
      render_picker()
    elseif row and row.kind == "signal" then
      toggle_watch_signal(row.signal, false)
    end
  end, "Expand scope or add signal")
  map("h", M.collapse_or_parent, "Collapse scope or jump to parent")
  map("<Space>", M.toggle_watch_current, "Toggle watch signal without closing")
  map("/", prompt_search, "Search signals via daemon fuzzy matcher")
  map("t", function()
    if picker then
      picker.mode = "tree"
      render_picker()
    end
  end, "Switch to Scope Tree view")
  map("s", function()
    if not picker then
      return
    end
    if picker.scope_prefix and picker.scope_prefix ~= "" then
      picker.scope_prefix = nil
    else
      local row = current_row()
      if row and row.scope and row.scope ~= "" then
        picker.scope_prefix = row.scope
      end
    end
    if picker.mode == "search" then
      M.run_search(picker.query or "")
    else
      render_picker()
    end
  end, "Toggle scope prefix filter")
  map("q", close_picker, "Close picker")
  map("<Esc>", close_picker, "Close picker")
end

--- Opens the floating Scope Tree / Fuzzy Signal Picker.
--- `opts`: { mode = "tree" | "search", query = string?, scope_prefix = string?, sync = bool? }
function M.open(opts)
  opts = opts or {}
  local session = get_ui().get_session()
  if not session then
    vim.notify("[vimwave] no active waveform session", vim.log.levels.WARN)
    return false
  end

  close_picker()

  local pcfg = config.options.picker or {}
  local width = math.max(56, math.min(vim.o.columns - 6, math.floor(vim.o.columns * (pcfg.width_ratio or 0.72))))
  local height = math.max(12, math.min(vim.o.lines - 6, math.floor(vim.o.lines * (pcfg.height_ratio or 0.65))))
  local row = math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(1, math.floor((vim.o.columns - width) / 2))

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "vimwave_picker"

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " vimwave signal picker ",
    title_pos = "center",
  })
  vim.wo[win].cursorline = true
  vim.wo[win].wrap = false

  -- Auto-expand root scope when there is a single top-level root (e.g. TOP / tb / soc)
  local expanded = {}
  local roots = fetch_child_scopes(session, "")
  if #roots == 1 then
    expanded[roots[1].scope] = true
  end

  picker = {
    buf = buf,
    win = win,
    width = width,
    height = height,
    mode = opts.mode or "tree",
    expanded = expanded,
    rows = {},
    query = opts.query or "",
    scope_prefix = opts.scope_prefix,
    search_gen = 0,
    search_total = 0,
    search_truncated = false,
  }

  set_picker_keymaps(buf)

  if picker.mode == "search" then
    M.run_search(picker.query, { sync = opts.sync })
    if not opts.query and not opts.no_prompt then
      vim.schedule(prompt_search)
    end
  else
    render_picker()
  end
  return true
end

function M.get_state()
  return picker
end

return M
