local config = require("vimwave.config")
local rpc = require("vimwave.rpc")
local render = require("vimwave.render")

local M = {}

local ns_rtl = vim.api.nvim_create_namespace("vimwave_rtl")
local augroup_name = "VimwaveRtlLink"

local KIND_HL = {
  normal = "VimwaveNormal",
  undef = "VimwaveUndef",
  high_imp = "VimwaveHighImp",
  dont_care = "VimwaveDontCare",
  weak = "VimwaveWeak",
  error = "VimwaveError",
  event = "VimwaveEvent",
}

local SV_KEYWORDS = {
  ["accept_on"] = true, ["alias"] = true, ["always"] = true, ["always_comb"] = true,
  ["always_ff"] = true, ["always_latch"] = true, ["and"] = true, ["assert"] = true,
  ["assign"] = true, ["assume"] = true, ["automatic"] = true, ["before"] = true,
  ["begin"] = true, ["bind"] = true, ["bins"] = true, ["binsof"] = true,
  ["bit"] = true, ["break"] = true, ["buf"] = true, ["bufif0"] = true,
  ["bufif1"] = true, ["byte"] = true, ["case"] = true, ["casex"] = true,
  ["casez"] = true, ["cell"] = true, ["chandle"] = true, ["checker"] = true,
  ["class"] = true, ["clocking"] = true, ["cmos"] = true, ["config"] = true,
  ["const"] = true, ["constraint"] = true, ["context"] = true, ["continue"] = true,
  ["cover"] = true, ["covergroup"] = true, ["coverpoint"] = true, ["cross"] = true,
  ["deassign"] = true, ["default"] = true, ["defparam"] = true, ["design"] = true,
  ["disable"] = true, ["dist"] = true, ["do"] = true, ["edge"] = true,
  ["else"] = true, ["end"] = true, ["endcase"] = true, ["endchecker"] = true,
  ["endclass"] = true, ["endclocking"] = true, ["endconfig"] = true, ["endfunction"] = true,
  ["endgenerate"] = true, ["endgroup"] = true, ["endinterface"] = true, ["endmodule"] = true,
  ["endpackage"] = true, ["endprimitive"] = true, ["endprogram"] = true, ["endproperty"] = true,
  ["endspecify"] = true, ["endsequence"] = true, ["endtable"] = true, ["endtask"] = true,
  ["enum"] = true, ["event"] = true, ["eventually"] = true, ["expect"] = true,
  ["export"] = true, ["extends"] = true, ["extern"] = true, ["final"] = true,
  ["first_match"] = true, ["for"] = true, ["force"] = true, ["foreach"] = true,
  ["forever"] = true, ["fork"] = true, ["forkjoin"] = true, ["function"] = true,
  ["generate"] = true, ["genvar"] = true, ["global"] = true, ["highz0"] = true,
  ["highz1"] = true, ["if"] = true, ["iff"] = true, ["ifnone"] = true,
  ["ignore_bins"] = true, ["illegal_bins"] = true, ["implements"] = true, ["implies"] = true,
  ["import"] = true, ["in"] = true, ["incdir"] = true, ["include"] = true,
  ["initial"] = true, ["inout"] = true, ["input"] = true, ["inside"] = true,
  ["instance"] = true, ["int"] = true, ["integer"] = true, ["interconnect"] = true,
  ["interface"] = true, ["intersect"] = true, ["join"] = true, ["join_any"] = true,
  ["join_none"] = true, ["large"] = true, ["let"] = true, ["liblist"] = true,
  ["library"] = true, ["local"] = true, ["localparam"] = true, ["logic"] = true,
  ["longint"] = true, ["macromodule"] = true, ["matches"] = true, ["medium"] = true,
  ["modport"] = true, ["module"] = true, ["nand"] = true, ["negedge"] = true,
  ["nettype"] = true, ["new"] = true, ["nexttime"] = true, ["nmos"] = true,
  ["nor"] = true, ["noshowcancelled"] = true, ["not"] = true, ["notif0"] = true,
  ["notif1"] = true, ["null"] = true, ["or"] = true, ["output"] = true,
  ["package"] = true, ["packed"] = true, ["parameter"] = true, ["pmos"] = true,
  ["posedge"] = true, ["primitive"] = true, ["priority"] = true, ["program"] = true,
  ["property"] = true, ["protected"] = true, ["pull0"] = true, ["pull1"] = true,
  ["pulldown"] = true, ["pullup"] = true, ["pulsestyle_ondetect"] = true, ["pulsestyle_onevent"] = true,
  ["pure"] = true, ["rand"] = true, ["randc"] = true, ["randcase"] = true,
  ["randsequence"] = true, ["rcmos"] = true, ["real"] = true, ["realtime"] = true,
  ["ref"] = true, ["reg"] = true, ["reject_on"] = true, ["release"] = true,
  ["repeat"] = true, ["restrict"] = true, ["return"] = true, ["rnmos"] = true,
  ["rpmos"] = true, ["rtran"] = true, ["rtranif0"] = true, ["rtranif1"] = true,
  ["s_always"] = true, ["s_eventually"] = true, ["s_nexttime"] = true, ["s_until"] = true,
  ["s_until_with"] = true, ["scalared"] = true, ["sequence"] = true, ["shortint"] = true,
  ["shortreal"] = true, ["showcancelled"] = true, ["signed"] = true, ["small"] = true,
  ["soft"] = true, ["solve"] = true, ["specify"] = true, ["specparam"] = true,
  ["static"] = true, ["string"] = true, ["strong"] = true, ["strong0"] = true,
  ["strong1"] = true, ["struct"] = true, ["super"] = true, ["supply0"] = true,
  ["supply1"] = true, ["sync_accept_on"] = true, ["sync_reject_on"] = true, ["table"] = true,
  ["tagged"] = true, ["task"] = true, ["this"] = true, ["throughout"] = true,
  ["time"] = true, ["timeprecision"] = true, ["timeunit"] = true, ["tran"] = true,
  ["tranif0"] = true, ["tranif1"] = true, ["tri"] = true, ["tri0"] = true,
  ["tri1"] = true, ["triand"] = true, ["trior"] = true, ["trireg"] = true,
  ["type"] = true, ["typedef"] = true, ["union"] = true, ["unique"] = true,
  ["unique0"] = true, ["unsigned"] = true, ["until"] = true, ["until_with"] = true,
  ["untyped"] = true, ["use"] = true, ["uwire"] = true, ["var"] = true,
  ["vectored"] = true, ["virtual"] = true, ["void"] = true, ["wait"] = true,
  ["wait_order"] = true, ["wand"] = true, ["weak"] = true, ["weak0"] = true,
  ["weak1"] = true, ["while"] = true, ["wildcard"] = true, ["wire"] = true,
  ["with"] = true, ["within"] = true, ["wor"] = true, ["xnor"] = true, ["xor"] = true,
}

local DECL_LEAD_KEYWORDS = {
  input = true,
  output = true,
  inout = true,
  wire = true,
  reg = true,
  logic = true,
  bit = true,
  byte = true,
  shortint = true,
  int = true,
  longint = true,
  integer = true,
  real = true,
  realtime = true,
  tri = true,
  tri0 = true,
  tri1 = true,
  wand = true,
  wor = true,
  var = true,
  uwire = true,
}

local TYPE_MODIFIERS = {
  input = true, output = true, inout = true, wire = true, reg = true,
  logic = true, bit = true, byte = true, shortint = true, int = true,
  longint = true, integer = true, real = true, realtime = true,
  signed = true, unsigned = true, packed = true, var = true, const = true,
  tri = true, tri0 = true, tri1 = true, wand = true, wor = true, uwire = true,
}

local state = {
  enabled = nil, -- nil => follow config.options.rtl.live_extmarks
  timer = nil,
  timer_pending = false,
  parse_cache = {}, -- [buf] = { tick, parsed }
  scope_cache = {}, -- [buf] = { gen, tick, scope, score }
  attached_keymaps = {}, -- [buf] = true
  inspect_win = nil,
  inspect_buf = nil,
  session_gen = 0,
  stats = {
    refresh_count = 0,
    rpc_calls = 0,
    coalesced_skips = 0,
    parse_cache_hits = 0,
    parse_cache_misses = 0,
    last_refresh_ms = 0,
    total_refresh_ms = 0,
    last_signal_count = 0,
    last_extmark_count = 0,
    last_time = nil,
  },
}

local function rtl_opts()
  return config.options.rtl or {}
end

local function is_enabled()
  if state.enabled ~= nil then
    return state.enabled
  end
  local opts = rtl_opts()
  if opts.live_extmarks == nil then
    return true
  end
  return opts.live_extmarks
end

local function get_session()
  return require("vimwave.ui").get_session()
end

local function hrtime_ms()
  local uv = vim.uv or vim.loop
  if uv and uv.hrtime then
    return uv.hrtime() / 1e6
  end
  return 0
end

local function stop_timer()
  if state.timer then
    pcall(state.timer.stop, state.timer)
    pcall(state.timer.close, state.timer)
    state.timer = nil
  end
  state.timer_pending = false
end

--- Returns true if `buf` is a loaded Verilog/SystemVerilog source buffer.
function M.is_rtl_buffer(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
    return false
  end
  if vim.bo[buf].buftype ~= "" then
    return false
  end
  local ft = vim.bo[buf].filetype or ""
  local allowed_fts = rtl_opts().filetypes or { "systemverilog", "verilog", "verilog_systemverilog" }
  for _, aft in ipairs(allowed_fts) do
    if ft == aft then
      return true
    end
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name and name ~= "" then
    local ext = name:match("%.([A-Za-z0-9]+)$")
    if ext then
      local low = ext:lower()
      if low == "sv" or low == "v" or low == "svh" or low == "vh" then
        return true
      end
    end
  end
  return false
end

--- Builds a per-scope signal index from `session.by_id` (cached on session).
function M.build_scope_index(session)
  if not session then
    return nil
  end
  if session.scope_index then
    return session.scope_index
  end
  local scopes = {}
  local by_scope = {}
  -- Sort by signal id for deterministic scope ordering matching daemon traversal
  local ids = {}
  for id in pairs(session.by_id or {}) do
    table.insert(ids, id)
  end
  table.sort(ids)

  for _, id in ipairs(ids) do
    local sig = session.by_id[id]
    local scope_path = ""
    local suffix = "." .. sig.name
    if #sig.full_name > #suffix and sig.full_name:sub(-#suffix) == suffix then
      scope_path = sig.full_name:sub(1, #sig.full_name - #suffix)
    end
    local entry = by_scope[scope_path]
    if not entry then
      local leaf = scope_path:match("([^%.]+)$") or scope_path
      entry = {
        scope = scope_path,
        leaf = leaf,
        signals = {},
        count = 0,
      }
      by_scope[scope_path] = entry
      table.insert(scopes, scope_path)
    end
    if not entry.signals[sig.name] then
      entry.signals[sig.name] = sig
      entry.count = entry.count + 1
    end
  end

  session.scope_index = {
    scopes = scopes,
    by_scope = by_scope,
  }
  return session.scope_index
end

local function is_ident_start(b)
  return (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 95
end

local function is_ident_char(b)
  return is_ident_start(b) or (b >= 48 and b <= 57) or b == 36
end

local function is_digit(b)
  return b >= 48 and b <= 57
end

local function is_based_lit_char(b)
  return (b >= 48 and b <= 57)
    or (b >= 65 and b <= 70)
    or (b >= 97 and b <= 102)
    or b == 95
    or b == 120 or b == 88 -- x/X
    or b == 122 or b == 90 -- z/Z
    or b == 63 -- ?
end

--- Tokenizes a single line of Verilog/SystemVerilog while tracking multi-line block comments.
--- Strips // comments, /* ... */ comments, string literals, preprocessor directives, and numeric literals.
local function lex_line(line, in_block_comment)
  local tokens = {} -- list of { kind = "ident"|"sym", text = string, col = 1-based byte }
  local i = 1
  local len = #line

  -- Skip leading whitespace when checking preprocessor directive lines (`define, `timescale, etc.)
  if not in_block_comment then
    local first_non_ws = line:find("%S")
    if first_non_ws and line:byte(first_non_ws) == 96 then -- '`'
      return tokens, false
    end
  end

  while i <= len do
    local b = line:byte(i)
    local b2 = (i < len) and line:byte(i + 1) or nil

    if in_block_comment then
      if b == 42 and b2 == 47 then -- */
        in_block_comment = false
        i = i + 2
      else
        i = i + 1
      end
    elseif b == 47 and b2 == 47 then -- //
      break
    elseif b == 47 and b2 == 42 then -- /*
      in_block_comment = true
      i = i + 2
    elseif b == 34 then -- string literal "..."
      i = i + 1
      while i <= len do
        local sb = line:byte(i)
        if sb == 92 then -- backslash escape
          i = i + 2
        elseif sb == 34 then
          i = i + 1
          break
        else
          i = i + 1
        end
      end
    elseif b == 96 then -- `MACRO invocation
      i = i + 1
      while i <= len and is_ident_char(line:byte(i)) do
        i = i + 1
      end
    elseif b == 36 then -- $system_task (e.g. $display, $finish)
      i = i + 1
      while i <= len and is_ident_char(line:byte(i)) do
        i = i + 1
      end
    elseif is_digit(b) then
      -- Numeric literal or sized Verilog literal (e.g. 16'd1, 8'hFF, 16'(...))
      while i <= len and (is_digit(line:byte(i)) or line:byte(i) == 95) do
        i = i + 1
      end
      if i <= len and line:byte(i) == 39 then -- '\''
        i = i + 1
        if i <= len and (line:byte(i) == 115 or line:byte(i) == 83) then -- s/S
          i = i + 1
        end
        if i <= len then
          local base = line:byte(i)
          if base == 98 or base == 66 or base == 111 or base == 79
            or base == 100 or base == 68 or base == 104 or base == 72 then
            i = i + 1
            while i <= len and (is_based_lit_char(line:byte(i)) or line:byte(i) == 32) do
              if line:byte(i) == 32 then
                -- allow single space between base and digits only if followed by digit
                if i < len and is_based_lit_char(line:byte(i + 1)) then
                  i = i + 1
                else
                  break
                end
              else
                i = i + 1
              end
            end
          end
        end
      elseif i <= len and line:byte(i) == 46 then -- float literal
        i = i + 1
        while i <= len and (is_digit(line:byte(i)) or line:byte(i) == 95) do
          i = i + 1
        end
        if i <= len and (line:byte(i) == 101 or line:byte(i) == 69) then
          i = i + 1
          if i <= len and (line:byte(i) == 43 or line:byte(i) == 45) then
            i = i + 1
          end
          while i <= len and is_digit(line:byte(i)) do
            i = i + 1
          end
        end
      end
    elseif b == 39 then -- unsized literal: '0, '1, 'x, 'z, 'hFF, 'd4
      i = i + 1
      if i <= len and (line:byte(i) == 115 or line:byte(i) == 83) then
        i = i + 1
      end
      if i <= len then
        local nb = line:byte(i)
        if nb == 48 or nb == 49 or nb == 120 or nb == 88 or nb == 122 or nb == 90 then
          i = i + 1
        elseif nb == 98 or nb == 66 or nb == 111 or nb == 79
          or nb == 100 or nb == 68 or nb == 104 or nb == 72 then
          i = i + 1
          while i <= len and is_based_lit_char(line:byte(i)) do
            i = i + 1
          end
        end
      end
    elseif is_ident_start(b) then
      local start_i = i
      i = i + 1
      while i <= len and is_ident_char(line:byte(i)) do
        i = i + 1
      end
      table.insert(tokens, { kind = "ident", text = line:sub(start_i, i - 1), col = start_i })
    elseif b == 91 or b == 93 or b == 40 or b == 41 or b == 44 or b == 59 or b == 61 or b == 123 or b == 125 then
      -- [ ] ( ) , ; = { }
      table.insert(tokens, { kind = "sym", text = string.char(b), col = i })
      i = i + 1
    else
      i = i + 1
    end
  end

  return tokens, in_block_comment
end

--- Optional Treesitter upgrade: extracts module name & declarations if a verilog/sv parser is installed.
local function try_treesitter_augment(buf, parsed)
  if not vim.treesitter or not vim.treesitter.get_parser then
    return false
  end
  local ok, parser = pcall(vim.treesitter.get_parser, buf)
  if not ok or not parser then
    return false
  end
  local lang = parser:lang()
  if lang ~= "verilog" and lang ~= "systemverilog" then
    return false
  end
  local tok, trees = pcall(parser.parse, parser)
  if not tok or not trees or not trees[1] then
    return false
  end
  local root = trees[1]:root()
  if not root then
    return false
  end
  parsed.parser_used = "treesitter+lua_lexer"
  return true
end

--- Parses an RTL buffer into modules, declarations, and per-line signal identifier lists.
--- Results are cached by `changedtick` so repeated cursor scrubs do zero re-parsing.
function M.parse_buffer(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local cached = state.parse_cache[buf]
  if cached and cached.tick == tick then
    state.stats.parse_cache_hits = state.stats.parse_cache_hits + 1
    return cached.parsed
  end
  state.stats.parse_cache_misses = state.stats.parse_cache_misses + 1

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local modules = {}
  local declarations = {} -- [ident] = 1-based line number
  local decl_lines = {} -- [lnum] = { ident, ... }
  local line_idents = {} -- [lnum] = { ident, ... }
  local all_idents = {} -- [ident] = true
  local user_types = {} -- [type_name] = true

  local in_block_comment = false
  local in_typedef = false
  local brace_depth = 0
  local current_mod = nil

  for lnum, line in ipairs(lines) do
    local toks
    toks, in_block_comment = lex_line(line, in_block_comment)

    local idents_this_line = {}
    local seen_line = {}
    local first_ident = nil

    for idx, tok in ipairs(toks) do
      if tok.kind == "sym" then
        if tok.text == "{" then
          brace_depth = brace_depth + 1
        elseif tok.text == "}" then
          brace_depth = math.max(0, brace_depth - 1)
          if in_typedef and brace_depth == 0 then
            local nxt = toks[idx + 1]
            if nxt and nxt.kind == "ident" and not SV_KEYWORDS[nxt.text] then
              user_types[nxt.text] = true
            end
          end
        elseif tok.text == ";" and in_typedef and brace_depth == 0 then
          in_typedef = false
        end
      elseif tok.kind == "ident" then
        local text = tok.text
        if not first_ident then
          first_ident = text
        end

        if text == "module" or text == "macromodule" then
          local nxt = toks[idx + 1]
          if nxt and nxt.kind == "ident" and not SV_KEYWORDS[nxt.text] then
            current_mod = { name = nxt.text, start_line = lnum, end_line = #lines }
            table.insert(modules, current_mod)
          end
        elseif text == "endmodule" then
          if current_mod then
            current_mod.end_line = lnum
            current_mod = nil
          end
        elseif text == "typedef" then
          in_typedef = true
        elseif not SV_KEYWORDS[text] then
          all_idents[text] = true
          if not seen_line[text] then
            seen_line[text] = true
            table.insert(idents_this_line, text)
          end
        end
      end
    end

    line_idents[lnum] = idents_this_line

    -- Declaration extraction: port lines, wire/reg/logic declarations, or user-defined typedef vars
    if first_ident and (DECL_LEAD_KEYWORDS[first_ident] or user_types[first_ident]) and not in_typedef then
      local bracket_depth = 0
      local after_assign = false
      local candidates = {}
      local start_idx = user_types[first_ident] and 2 or 1
      for idx = start_idx, #toks do
        local tok = toks[idx]
        if tok.kind == "sym" then
          if tok.text == "[" then
            bracket_depth = bracket_depth + 1
          elseif tok.text == "]" then
            bracket_depth = math.max(0, bracket_depth - 1)
          elseif tok.text == "=" then
            after_assign = true
          elseif tok.text == "," or tok.text == ";" or tok.text == ")" then
            after_assign = false
          end
        elseif tok.kind == "ident" and bracket_depth == 0 and not after_assign then
          if not TYPE_MODIFIERS[tok.text] and not SV_KEYWORDS[tok.text] and not user_types[tok.text] then
            table.insert(candidates, tok.text)
          end
        end
      end
      if #candidates > 0 then
        decl_lines[lnum] = candidates
        for _, cname in ipairs(candidates) do
          if not declarations[cname] then
            declarations[cname] = lnum
          end
        end
      end
    end
  end

  local parsed = {
    modules = modules,
    module_name = modules[1] and modules[1].name or nil,
    declarations = declarations,
    decl_lines = decl_lines,
    line_idents = line_idents,
    all_idents = all_idents,
    parser_used = "lua_lexer",
  }

  try_treesitter_augment(buf, parsed)

  state.parse_cache[buf] = { tick = tick, parsed = parsed }
  return parsed
end

--- Resolves the active waveform scope for `buf` using layered resolution:
--- 1. Explicit `vim.b[buf].vimwave_scope` (always wins)
--- 2. Automatic scoring against active waveform hierarchy (module leaf match + identifier overlap)
function M.resolve_scope(buf, session)
  session = session or get_session()
  if not session or not buf or not vim.api.nvim_buf_is_valid(buf) then
    return nil, "no_session"
  end

  local sidx = M.build_scope_index(session)
  if not sidx or #sidx.scopes == 0 then
    return nil, "empty_hierarchy"
  end

  -- Layer 1: explicit per-buffer binding
  local explicit = vim.b[buf].vimwave_scope
  if type(explicit) == "string" and explicit ~= "" then
    if sidx.by_scope[explicit] then
      return explicit, "explicit"
    end
    return explicit, "explicit_unmatched"
  end

  -- Layer 2: cached automatic inference
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local cached = state.scope_cache[buf]
  if cached and cached.gen == state.session_gen and cached.tick == tick then
    return cached.scope, "inferred"
  end

  local parsed = M.parse_buffer(buf)
  local mod_name = parsed.module_name
  local best_scope = nil
  local best_score = -1

  for _, scope_path in ipairs(sidx.scopes) do
    local entry = sidx.by_scope[scope_path]
    local overlap = 0
    local decl_overlap = 0
    for sig_name in pairs(entry.signals) do
      if parsed.all_idents[sig_name] then
        overlap = overlap + 1
        if parsed.declarations[sig_name] then
          decl_overlap = decl_overlap + 1
        end
      end
    end

    if overlap > 0 then
      local leaf_bonus = (mod_name ~= nil and entry.leaf == mod_name) and 1000 or 0
      local ratio_score = math.floor((overlap / math.max(1, entry.count)) * 100)
      local score = leaf_bonus + (overlap * 10) + (decl_overlap * 5) + ratio_score
      if score > best_score then
        best_score = score
        best_scope = scope_path
      end
    end
  end

  state.scope_cache[buf] = {
    gen = state.session_gen,
    tick = tick,
    scope = best_scope,
    score = best_score,
  }
  return best_scope, best_scope and "inferred" or "none"
end

--- Optional LSP hook: returns true if a Verilog/SV LSP client is attached to `buf`.
function M.has_hdl_lsp(buf)
  if not vim.lsp or not vim.lsp.get_clients then
    return false
  end
  local clients = vim.lsp.get_clients({ bufnr = buf })
  for _, c in ipairs(clients) do
    local n = (c.name or ""):lower()
    if n:find("slang", 1, true) or n:find("verible", 1, true) or n:find("svls", 1, true) or n:find("verilog", 1, true) then
      return true
    end
  end
  return false
end

--- Clears RTL extmarks on a specific buffer or all loaded buffers.
function M.clear(buf)
  if buf then
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_clear_namespace(buf, ns_rtl, 0, -1)
    end
    return
  end
  stop_timer()
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_is_loaded(b) then
      vim.api.nvim_buf_clear_namespace(b, ns_rtl, 0, -1)
    end
  end
end

--- Attaches optional buffer-local RTL keymaps (<leader>wa, <leader>wi, <leader>ws) once per RTL buffer.
function M.attach_buffer_keymaps(buf)
  local opts = rtl_opts()
  if opts.attach_keymaps == false then
    return
  end
  if state.attached_keymaps[buf] or not M.is_rtl_buffer(buf) then
    return
  end
  state.attached_keymaps[buf] = true
  local km = opts.keymaps or {}
  local map = function(action, fn, desc)
    local lhs = km[action]
    if lhs and lhs ~= false then
      vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, desc = desc })
    end
  end
  map("watch", function() M.watch_under_cursor() end, "vimwave: watch signal under cursor")
  map("inspect", function() M.inspect_under_cursor() end, "vimwave: inspect signal under cursor")
  map("scope", function() M.set_scope() end, "vimwave: select waveform scope")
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

--- Synchronously refreshes RTL inline extmarks across all visible RTL windows in ONE batched RPC.
function M.refresh_now(session)
  session = session or get_session()
  if not session then
    M.clear()
    return 0
  end
  if not is_enabled() then
    M.clear()
    return 0
  end

  local t0 = hrtime_ms()
  render.setup_highlights()

  local opts = rtl_opts()
  local max_per_line = opts.max_signals_per_line or 4
  local mode = opts.annotate_mode or "viewport"
  local hl_changes = (opts.highlight_changes ~= false)
  local virt_pos = opts.virt_text_pos or "eol"
  local prefix = opts.prefix or "  // "

  local sidx = M.build_scope_index(session)
  if not sidx then
    return 0
  end

  -- Collect visible RTL buffers and their merged visible line ranges
  local buf_ranges = {} -- [buf] = { top = min_top, bot = max_bot }
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      if M.is_rtl_buffer(buf) then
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

  -- Build per-buffer line -> signal list and deduplicated union of signal IDs (max 512)
  local plan = {} -- list of { buf, lines = { { lnum, sigs = { SignalInfo, ... } }, ... } }
  local query_ids = {}
  local query_seen = {}

  for buf, range in pairs(buf_ranges) do
    local scope_path = M.resolve_scope(buf, session)
    local scope_entry = scope_path and sidx.by_scope[scope_path] or nil
    if scope_entry then
      local parsed = M.parse_buffer(buf)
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
      vim.api.nvim_buf_clear_namespace(buf, ns_rtl, 0, -1)
    end
  end

  if #query_ids == 0 then
    for _, entry in ipairs(plan) do
      if vim.api.nvim_buf_is_valid(entry.buf) then
        vim.api.nvim_buf_clear_namespace(entry.buf, ns_rtl, 0, -1)
      end
    end
    return 0
  end

  -- Single batched wave/value_at RPC honoring active translators/formats
  local formats = vim.empty_dict()
  for _, id in ipairs(query_ids) do
    local fmt = session.formats and session.formats[id]
    if fmt then
      formats[tostring(id)] = fmt
    end
  end

  state.stats.rpc_calls = state.stats.rpc_calls + 1
  local err, res = rpc.request_sync("wave/value_at", {
    signal_ids = query_ids,
    time = session.cursor_t,
    formats = formats,
    include_changed = hl_changes,
  })
  if err or not res or not res.values then
    return 0
  end

  local val_by_id = {}
  for _, v in ipairs(res.values) do
    val_by_id[v.id] = v
  end

  local extmark_count = 0
  for _, entry in ipairs(plan) do
    if vim.api.nvim_buf_is_valid(entry.buf) then
      vim.api.nvim_buf_clear_namespace(entry.buf, ns_rtl, 0, -1)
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
            local val_hl = KIND_HL[sample.kind] or "VimwaveNormal"
            table.insert(chunks, { sig.name .. "=", name_hl })
            table.insert(chunks, { tostring(sample.display or ""), val_hl })
          end
        end
        if #chunks > 1 then
          pcall(vim.api.nvim_buf_set_extmark, entry.buf, ns_rtl, line_plan.lnum - 1, 0, {
            virt_text = chunks,
            virt_text_pos = virt_pos,
            hl_mode = "combine",
          })
          extmark_count = extmark_count + 1
        end
      end
    end
  end

  local elapsed = hrtime_ms() - t0
  state.stats.refresh_count = state.stats.refresh_count + 1
  state.stats.last_refresh_ms = elapsed
  state.stats.total_refresh_ms = state.stats.total_refresh_ms + elapsed
  state.stats.last_signal_count = #query_ids
  state.stats.last_extmark_count = extmark_count
  state.stats.last_time = session.cursor_t
  return extmark_count
end

--- Schedules a debounced RTL annotation refresh (or immediate when debounce_ms <= 0).
function M.schedule_refresh(opts)
  if not is_enabled() then
    return
  end
  local session = get_session()
  if not session then
    return
  end

  local debounce_ms = rtl_opts().debounce_ms
  if debounce_ms == nil then
    debounce_ms = 30
  end
  if (opts and opts.immediate) or debounce_ms <= 0 then
    stop_timer()
    M.refresh_now(session)
    return
  end

  local uv = vim.uv or vim.loop
  if not uv or not uv.new_timer then
    M.refresh_now(session)
    return
  end

  if state.timer_pending then
    state.stats.coalesced_skips = state.stats.coalesced_skips + 1
  end
  if not state.timer then
    state.timer = uv.new_timer()
  else
    pcall(state.timer.stop, state.timer)
  end
  state.timer_pending = true
  state.timer:start(debounce_ms, 0, vim.schedule_wrap(function()
    state.timer_pending = false
    local cur = get_session()
    if cur and is_enabled() then
      M.refresh_now(cur)
    end
  end))
end

--- Called by ui.lua when a waveform is opened or reloaded (invalidates scope caches & registers autocmds).
function M.on_session_open(session)
  state.session_gen = state.session_gen + 1
  state.scope_cache = {}
  if session then
    session.scope_index = nil
    M.build_scope_index(session)
  end

  local group = vim.api.nvim_create_augroup(augroup_name, { clear = true })
  vim.api.nvim_create_autocmd({ "WinScrolled", "BufEnter", "BufWinEnter" }, {
    group = group,
    callback = function(ev)
      if get_session() and is_enabled() and M.is_rtl_buffer(ev.buf) then
        M.schedule_refresh()
      end
    end,
  })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    callback = function(ev)
      if get_session() and is_enabled() and M.is_rtl_buffer(ev.buf) then
        M.schedule_refresh()
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev)
      state.parse_cache[ev.buf] = nil
      state.scope_cache[ev.buf] = nil
      state.attached_keymaps[ev.buf] = nil
    end,
  })
end

--- Called by ui.lua on every waveform cursor/format refresh.
function M.on_session_refresh(session)
  if not session then
    return
  end
  if is_enabled() then
    M.schedule_refresh()
  end
end

--- Called by ui.lua on :VimwaveClose.
function M.on_session_close()
  stop_timer()
  M.clear()
  pcall(vim.api.nvim_del_augroup_by_name, augroup_name)
  if state.inspect_win and vim.api.nvim_win_is_valid(state.inspect_win) then
    pcall(vim.api.nvim_win_close, state.inspect_win, true)
  end
  state.inspect_win = nil
  state.inspect_buf = nil
end

--- Manual on-demand annotation refresh (:VimwaveAnnotate).
function M.annotate()
  local session = get_session()
  if not session then
    vim.notify("[vimwave] no active waveform session", vim.log.levels.WARN)
    return 0
  end
  state.enabled = true
  return M.refresh_now(session)
end

--- Toggle live RTL extmark annotations on/off (:VimwaveAnnotateToggle / `s` in waveform split).
function M.toggle_annotations()
  local next_state = not is_enabled()
  state.enabled = next_state
  if next_state then
    local session = get_session()
    if session then
      M.refresh_now(session)
    end
  else
    M.clear()
  end
  return next_state
end

--- Returns whether live RTL annotations are currently enabled.
function M.is_annotations_enabled()
  return is_enabled()
end

--- Resolves the signal under the cursor in `buf` (defaults to current buffer).
function M.resolve_signal_under_cursor(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local session = get_session()
  if not session then
    return nil, "no active waveform session"
  end
  local ident = vim.fn.expand("<cword>")
  if not ident or ident == "" then
    return nil, "no identifier under cursor"
  end
  local scope_path = M.resolve_scope(buf, session)
  if not scope_path then
    return nil, "could not resolve waveform scope for buffer (use :VimwaveScope)"
  end
  local sidx = M.build_scope_index(session)
  local entry = sidx and sidx.by_scope[scope_path]
  if not entry then
    return nil, "scope '" .. scope_path .. "' not found in active waveform"
  end
  local sig = entry.signals[ident]
  if not sig then
    return nil, string.format("signal '%s' not found in scope '%s'", ident, scope_path)
  end
  return sig, nil
end

--- RTL -> Waveform: adds the signal under cursor to the waveform split (or focuses it if already watched).
function M.watch_under_cursor(buf)
  local sig, err = M.resolve_signal_under_cursor(buf)
  if not sig then
    vim.notify("[vimwave] " .. err, vim.log.levels.WARN)
    return nil, err
  end
  local ui = require("vimwave.ui")
  local ok = ui.watch_signal(sig.full_name)
  if not ok then
    return nil, "failed to watch " .. sig.full_name
  end
  return sig.full_name, nil
end

--- RTL -> Waveform: opens a floating hover card inspecting the signal under cursor at waveform cursor T.
function M.inspect_under_cursor(buf)
  local sig, err = M.resolve_signal_under_cursor(buf)
  if not sig then
    vim.notify("[vimwave] " .. err, vim.log.levels.WARN)
    return nil, err
  end
  local session = get_session()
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
    string.format("Hex: %s  │  Bin: %s", sample.hex, sample.bin),
    string.format("Udec: %s  │  Sdec: %s", tostring(sample.udec or "-"), tostring(sample.sdec or "-")),
    string.format("Edges: prev=%s  │  next=%s", prev_str, next_str),
  }

  -- Close previous inspect float if open
  if state.inspect_win and vim.api.nvim_win_is_valid(state.inspect_win) then
    pcall(vim.api.nvim_win_close, state.inspect_win, true)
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
    state.inspect_win = fwin
    state.inspect_buf = fbuf
    vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "BufLeave" }, {
      buffer = buf or vim.api.nvim_get_current_buf(),
      once = true,
      callback = function()
        if state.inspect_win and vim.api.nvim_win_is_valid(state.inspect_win) then
          pcall(vim.api.nvim_win_close, state.inspect_win, true)
        end
        state.inspect_win = nil
        state.inspect_buf = nil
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

--- Bind or switch the waveform scope for `buf` (:VimwaveScope [scope]).
--- When `scope_arg` is omitted/empty, opens interactive `vim.ui.select` over `wave/scopes`.
function M.set_scope(scope_arg, buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local session = get_session()
  if not session then
    vim.notify("[vimwave] no active waveform session", vim.log.levels.WARN)
    return false
  end

  local function apply(chosen)
    if not chosen or chosen == "" then
      return false
    end
    local sidx = M.build_scope_index(session)
    if sidx and not sidx.by_scope[chosen] then
      vim.notify("[vimwave] scope '" .. chosen .. "' not found in active waveform", vim.log.levels.WARN)
      return false
    end
    vim.b[buf].vimwave_scope = chosen
    state.scope_cache[buf] = nil
    if is_enabled() then
      M.refresh_now(session)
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
  local session = get_session()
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

  -- Search loaded RTL buffers (prefer one currently visible in a non-vimwave window & matching scope)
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
    if M.is_rtl_buffer(b) then
      local parsed = M.parse_buffer(b)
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
        local resolved = M.resolve_scope(b, session)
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

  -- Focus existing non-vimwave window or open a split above/beside without closing waveform split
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

  -- Position cursor directly on the signal identifier on its declaration line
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

--- Returns lightweight observability & performance metrics for the RTL linking subsystem.
function M.get_stats()
  local s = state.stats
  local avg = (s.refresh_count > 0) and (s.total_refresh_ms / s.refresh_count) or 0
  return {
    enabled = is_enabled(),
    refresh_count = s.refresh_count,
    rpc_calls = s.rpc_calls,
    coalesced_skips = s.coalesced_skips,
    parse_cache_hits = s.parse_cache_hits,
    parse_cache_misses = s.parse_cache_misses,
    last_refresh_ms = s.last_refresh_ms,
    avg_refresh_ms = avg,
    last_signal_count = s.last_signal_count,
    last_extmark_count = s.last_extmark_count,
    last_time = s.last_time,
    namespace = ns_rtl,
  }
end

--- Resets observability counters (useful for targeted latency benchmarks and tests).
function M.reset_stats()
  state.stats = {
    refresh_count = 0,
    rpc_calls = 0,
    coalesced_skips = 0,
    parse_cache_hits = 0,
    parse_cache_misses = 0,
    last_refresh_ms = 0,
    total_refresh_ms = 0,
    last_signal_count = 0,
    last_extmark_count = 0,
    last_time = nil,
  }
end

return M
