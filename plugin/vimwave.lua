if vim.g.loaded_vimwave then
  return
end
vim.g.loaded_vimwave = true

local SUBCOMMANDS = {
  "open",
  "close",
  "reload",
  "goto",
  "find",
  "decode",
  "compare",
  "format",
  "pick",
  "search",
  "map",
  "watch",
  "inspect",
  "scope",
  "annotate",
  "save",
  "load",
  "gtkw",
}

local FILE_SUBS = {
  open = true,
  map = true,
  save = true,
  load = true,
  gtkw = true,
}

local function dispatch(args, words)
  local vw = require("vimwave")
  local raw = vim.trim(args or "")
  if raw == "" then
    vim.notify(
      "[vimwave] usage: :Wave <open|close|reload|goto|find|decode|compare|format|pick|search|map|watch|inspect|scope|annotate|save|load|gtkw> [args]",
      vim.log.levels.INFO
    )
    return
  end

  local sub, rest = raw:match("^(%S+)%s*(.*)$")
  rest = vim.trim(rest or "")

  if sub == "open" then
    if rest == "" then
      vim.notify("[vimwave] usage: :Wave open <file.vcd|.fst|.ghw|.sr>", vim.log.levels.ERROR)
      return
    end
    vw.open(rest)
  elseif sub == "close" then
    vw.close()
  elseif sub == "reload" then
    vw.reload()
  elseif sub == "goto" then
    local t = tonumber(rest)
    if not t then
      vim.notify("[vimwave] invalid timestamp: " .. rest, vim.log.levels.ERROR)
      return
    end
    vw.goto_time(t)
  elseif sub == "compare" then
    require("vimwave.ui").compare(vim.list_slice(words, 2))
  elseif sub == "decode" then
    require("vimwave.ui").decode(rest)
  elseif sub == "find" then
    vw.find(rest ~= "" and rest or nil, "next")
  elseif sub == "format" then
    require("vimwave.ui").pick_format(rest ~= "" and rest or nil)
  elseif sub == "pick" then
    vw.open_picker({ mode = "tree" })
  elseif sub == "search" then
    vw.search_signals(rest ~= "" and rest or nil)
  elseif sub == "map" then
    if rest == "" then
      vim.notify("[vimwave] usage: :Wave map <file.map|dir>", vim.log.levels.ERROR)
      return
    end
    vw.load_mappings(rest)
  elseif sub == "watch" then
    vw.watch_under_cursor()
  elseif sub == "inspect" then
    vw.inspect_under_cursor()
  elseif sub == "scope" then
    vw.set_scope(rest ~= "" and rest or nil)
  elseif sub == "annotate" then
    if rest == "" or rest == "on" then
      vw.annotate()
    elseif rest == "toggle" then
      vw.toggle_annotations()
    elseif rest == "off" or rest == "clear" then
      vw.clear_annotations()
    else
      vim.notify("[vimwave] usage: :Wave annotate [on|off|toggle|clear]", vim.log.levels.ERROR)
    end
  elseif sub == "save" then
    vw.save_workspace(rest ~= "" and rest or nil)
  elseif sub == "load" then
    vw.load_workspace(rest ~= "" and rest or nil)
  elseif sub == "gtkw" then
    if rest == "" then
      vim.notify("[vimwave] usage: :Wave gtkw <file.gtkw>", vim.log.levels.ERROR)
      return
    end
    vw.import_gtkw(rest)
  elseif vim.fn.filereadable(vim.fn.expand(raw)) == 1 or raw:match("%.fst$") or raw:match("%.vcd$") or raw:match("%.ghw$") or raw:match("%.sr$") then
    -- Shorthand: `:Wave path/to/sim.fst`
    vw.open(raw)
  else
    vim.notify("[vimwave] unknown subcommand: " .. sub, vim.log.levels.ERROR)
  end
end

local function complete(arg_lead, cmd_line)
  local parts = vim.split(cmd_line, "%s+", { trimempty = true })
  local ends_space = cmd_line:sub(-1):match("%s") ~= nil
  local n = #parts

  -- Completing the subcommand itself
  if n == 1 or (n == 2 and not ends_space) then
    local out = {}
    for _, s in ipairs(SUBCOMMANDS) do
      if arg_lead == "" or vim.startswith(s, arg_lead) then
        table.insert(out, s)
      end
    end
    return out
  end

  local sub = parts[2]
  if sub == "compare" then
    if n == 2 or (n == 3 and not ends_space) then
      return vim.fn.getcompletion(arg_lead, "file")
    end
    return vim.tbl_filter(function(item) return vim.startswith(item, arg_lead) end,
      { "spi", "i2c", "uart", "--from", "--count" })
  elseif sub == "decode" then
    local opts = { "spi", "i2c", "uart", "off" }
    if n > 3 or (n == 3 and ends_space) then
      opts = {}
      local session = require("vimwave.ui").get_session()
      for _, sig in pairs(session and session.by_id or {}) do
        if sig.width == 1 then table.insert(opts, sig.full_name) end
      end
      table.sort(opts)
    end
    return vim.tbl_filter(function(o) return o:find(arg_lead, 1, true) ~= nil end, opts)
  elseif FILE_SUBS[sub] then
    return vim.fn.getcompletion(arg_lead, "file")
  elseif sub == "annotate" then
    local opts = { "on", "off", "toggle", "clear" }
    return vim.tbl_filter(function(o) return arg_lead == "" or vim.startswith(o, arg_lead) end, opts)
  elseif sub == "scope" then
    local session = require("vimwave.ui").get_session()
    if not session then
      return {}
    end
    local sidx = require("vimwave.rtl").build_scope_index(session)
    local out = {}
    for _, sc in ipairs((sidx and sidx.scopes) or {}) do
      if arg_lead == "" or sc:find(arg_lead, 1, true) then
        table.insert(out, sc)
      end
    end
    return out
  elseif sub == "format" then
    local fmts = { "hex", "bin", "udec", "sdec", "be_hex", "ascii", "q16.16", "q8.8", "uq16.16" }
    return vim.tbl_filter(function(f) return arg_lead == "" or vim.startswith(f, arg_lead) end, fmts)
  end
  return {}
end

vim.api.nvim_create_user_command("Wave", function(opts)
  dispatch(opts.args, opts.fargs)
end, {
  nargs = "*",
  complete = complete,
  desc = "vimwave: waveform viewer & RTL debugger (:Wave open|find|save|load|gtkw|...)",
})
