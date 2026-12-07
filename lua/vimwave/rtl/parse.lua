--- Pure-Lua SystemVerilog lexical parser and lazy-safe waveform scope resolver.
--- Zero hard dependencies (no Treesitter or LSP required).

local rpc = require("vimwave.rpc")
local S = require("vimwave.rtl.state")

local M = {}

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
  input = true, output = true, inout = true, wire = true, reg = true,
  logic = true, bit = true, byte = true, shortint = true, int = true,
  longint = true, integer = true, real = true, realtime = true,
  tri = true, tri0 = true, tri1 = true, wand = true, wor = true,
  var = true, uwire = true,
}

local TYPE_MODIFIERS = {
  input = true, output = true, inout = true, wire = true, reg = true,
  logic = true, bit = true, byte = true, shortint = true, int = true,
  longint = true, integer = true, real = true, realtime = true,
  signed = true, unsigned = true, packed = true, var = true, const = true,
  tri = true, tri0 = true, tri1 = true, wand = true, wor = true, uwire = true,
}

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
    or b == 120 or b == 88
    or b == 122 or b == 90
    or b == 63
end

--- Tokenizes one SV line while tracking multi-line `/* ... */` comments.
--- Strips comments, strings, preprocessor directives, `$tasks`, and numeric literals.
local function lex_line(line, in_block_comment)
  local tokens = {}
  local i = 1
  local len = #line

  if not in_block_comment then
    local first_non_ws = line:find("%S")
    if first_non_ws and line:byte(first_non_ws) == 96 then -- '`' directive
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
    elseif b == 34 then -- "..."
      i = i + 1
      while i <= len do
        local sb = line:byte(i)
        if sb == 92 then
          i = i + 2
        elseif sb == 34 then
          i = i + 1
          break
        else
          i = i + 1
        end
      end
    elseif b == 96 or b == 36 then -- `MACRO or $system_task
      i = i + 1
      while i <= len and is_ident_char(line:byte(i)) do
        i = i + 1
      end
    elseif is_digit(b) then
      while i <= len and (is_digit(line:byte(i)) or line:byte(i) == 95) do
        i = i + 1
      end
      if i <= len and line:byte(i) == 39 then -- sized literal: 16'd1, 8'hFF
        i = i + 1
        if i <= len and (line:byte(i) == 115 or line:byte(i) == 83) then
          i = i + 1
        end
        if i <= len then
          local base = line:byte(i)
          if base == 98 or base == 66 or base == 111 or base == 79
            or base == 100 or base == 68 or base == 104 or base == 72 then
            i = i + 1
            while i <= len and (is_based_lit_char(line:byte(i)) or line:byte(i) == 32) do
              if line:byte(i) == 32 then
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
    elseif b == 39 then -- unsized literal: '0, '1, 'x, 'z, 'hFF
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
      table.insert(tokens, { kind = "sym", text = string.char(b), col = i })
      i = i + 1
    else
      i = i + 1
    end
  end

  return tokens, in_block_comment
end

--- Parses an RTL buffer into modules, declarations, and per-line identifier lists.
--- Cached per `changedtick` so repeated cursor scrubs do zero re-parsing.
function M.parse_buffer(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local cached = S.state.parse_cache[buf]
  if cached and cached.tick == tick then
    S.state.stats.parse_cache_hits = S.state.stats.parse_cache_hits + 1
    return cached.parsed
  end
  S.state.stats.parse_cache_misses = S.state.stats.parse_cache_misses + 1

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local modules = {}
  local declarations = {}
  local decl_lines = {}
  local line_idents = {}
  local all_idents = {}
  local user_types = {}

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

  S.state.parse_cache[buf] = { tick = tick, parsed = parsed }
  return parsed
end

--- Builds/returns the scope index for `session`.
--- - Eager mode (`session.hierarchy_loaded == true`): builds directly from `session.by_id` (0 RPC).
--- - Lazy mode (`session.hierarchy_loaded == false`): queries compact `wave/scopes` only (never flat 50k signals).
function M.build_scope_index(session)
  if not session then
    return nil
  end
  if session.scope_index then
    return session.scope_index
  end

  local scopes = {}
  local by_scope = {}

  if session.hierarchy_loaded ~= false then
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
          loaded = true,
        }
        by_scope[scope_path] = entry
        table.insert(scopes, scope_path)
      end
      if not entry.signals[sig.name] then
        entry.signals[sig.name] = sig
        entry.count = entry.count + 1
      end
    end
  else
    -- Lazy mode: only pull compact scope metadata (~100-500 rows even on 50k-signal chips).
    local err, res = rpc.request_sync("wave/scopes", {})
    if not err and res and res.scopes then
      for _, sc in ipairs(res.scopes) do
        local entry = {
          scope = sc.scope,
          leaf = sc.leaf,
          signals = nil, -- fetched on demand via O(K) wave/hierarchy { scope }
          count = sc.signal_count or 0,
          loaded = false,
        }
        by_scope[sc.scope] = entry
        table.insert(scopes, sc.scope)
      end
    end
  end

  session.scope_index = {
    scopes = scopes,
    by_scope = by_scope,
  }
  return session.scope_index
end

--- Ensures signals for one specific `scope_path` are loaded into `session.scope_index`
--- and registered in `session.by_id`/`by_name` (O(K) daemon lookup, cached per session).
function M.ensure_scope_signals(session, scope_path)
  local sidx = M.build_scope_index(session)
  if not sidx then
    return nil
  end
  local entry = sidx.by_scope[scope_path]
  if not entry then
    return nil
  end
  if entry.loaded and entry.signals then
    return entry
  end

  local err, res = rpc.request_sync("wave/hierarchy", { scope = scope_path })
  if err or not res or not res.signals then
    return nil
  end
  local ui = require("vimwave.ui")
  ui.register_signals(res.signals)

  local sig_map = {}
  local count = 0
  for _, sig in ipairs(res.signals) do
    if not sig_map[sig.name] then
      sig_map[sig.name] = sig
      count = count + 1
    end
  end
  entry.signals = sig_map
  entry.count = count
  entry.loaded = true
  return entry
end

local function score_scope_entry(entry, parsed, mod_name)
  if not entry or not entry.signals then
    return -1
  end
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
  if overlap == 0 then
    return -1
  end
  local leaf_bonus = (mod_name ~= nil and entry.leaf == mod_name) and 1000 or 0
  local ratio_score = math.floor((overlap / math.max(1, entry.count)) * 100)
  return leaf_bonus + (overlap * 10) + (decl_overlap * 5) + ratio_score
end

--- Resolves the active waveform scope for `buf`:
--- 1. Explicit `vim.b[buf].vimwave_scope` (always wins)
--- 2. Cached automatic inference (leaf match + identifier overlap; lazy-safe on huge chips)
function M.resolve_scope(buf, session)
  session = session or S.get_session()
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
  local cached = S.state.scope_cache[buf]
  if cached and cached.gen == S.state.session_gen and cached.tick == tick then
    return cached.scope, "inferred"
  end

  local parsed = M.parse_buffer(buf)
  local mod_name = parsed.module_name
  local best_scope = nil
  local best_score = -1

  if session.hierarchy_loaded ~= false then
    for _, scope_path in ipairs(sidx.scopes) do
      local score = score_scope_entry(sidx.by_scope[scope_path], parsed, mod_name)
      if score > best_score then
        best_score = score
        best_scope = scope_path
      end
    end
  else
    -- Lazy-safe inference on huge (>2,000-signal) hierarchies:
    -- 1) Probe exact module-leaf matches first (O(1) candidates in Verilator/named scopes).
    local candidates = {}
    if mod_name then
      for _, scope_path in ipairs(sidx.scopes) do
        if sidx.by_scope[scope_path].leaf == mod_name then
          table.insert(candidates, scope_path)
        end
      end
    end
    -- 2) If no leaf matched (e.g. `dut` instance name), probe up to 32 smallest populated scopes.
    if #candidates == 0 then
      local limit = math.min(32, #sidx.scopes)
      for i = 1, limit do
        table.insert(candidates, sidx.scopes[i])
      end
    end
    for _, scope_path in ipairs(candidates) do
      local entry = M.ensure_scope_signals(session, scope_path)
      local score = score_scope_entry(entry, parsed, mod_name)
      if score > best_score then
        best_score = score
        best_scope = scope_path
      end
    end
  end

  S.state.scope_cache[buf] = {
    gen = S.state.session_gen,
    tick = tick,
    scope = best_scope,
    score = best_score,
  }
  return best_scope, best_scope and "inferred" or "none"
end

return M
