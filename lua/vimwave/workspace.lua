local rpc = require("vimwave.rpc")

local M = {}

function M.default_path(wave_path)
  return wave_path .. ".vimwave.json"
end

local function resolve_by_full_name(session, full_name, ui)
  local existing = session.by_name[full_name]
  if existing then
    return existing
  end
  -- In lazy mode (> eager_hierarchy_limit), look up exact signal via daemon search.
  local leaf = full_name:match("([^.]+)$") or full_name
  local err, res = rpc.request_sync("wave/search_signals", { query = leaf, limit = 50 })
  if err or not res or not res.signals then
    return nil
  end
  for _, sig in ipairs(res.signals) do
    if sig.full_name == full_name then
      ui.register_signals({ sig })
      return sig
    end
  end
  -- Fallback: suffix match (handles GTKWave stripping top scope or differing root)
  local suffix = "." .. full_name
  for _, sig in ipairs(res.signals) do
    if sig.full_name:sub(-#suffix) == suffix then
      ui.register_signals({ sig })
      return sig
    end
  end
  return nil
end

function M.save(session, path)
  if not session then
    vim.notify("[vimwave] no waveform open", vim.log.levels.WARN)
    return false
  end
  local out_path = (path and path ~= "") and vim.fn.fnamemodify(path, ":p") or M.default_path(session.meta.path)
  local signals = {}
  for _, id in ipairs(session.watched) do
    local info = session.by_id[id]
    if info then
      table.insert(signals, {
        name = info.full_name,
        format = session.formats[id],
      })
    end
  end
  local clk_info = session.clock_id and session.by_id[session.clock_id] or nil
  local payload = {
    version = 1,
    decoder = session.decoder,
    waveform = session.meta.path,
    signals = signals,
    clock = clk_info and clk_info.full_name or nil,
    t_start = session.t_start,
    t_end = session.t_end,
    cursor_t = session.cursor_t,
    marker_t = session.marker_t,
  }
  local ok, encoded = pcall(vim.json.encode, payload)
  if not ok then
    vim.notify("[vimwave] failed to encode workspace: " .. tostring(encoded), vim.log.levels.ERROR)
    return false
  end
  local wrote = vim.fn.writefile({ encoded }, out_path)
  if wrote ~= 0 then
    vim.notify("[vimwave] failed to write workspace: " .. out_path, vim.log.levels.ERROR)
    return false
  end
  vim.notify("[vimwave] saved workspace: " .. out_path, vim.log.levels.INFO)
  return true
end

function M.load(session, path, ui, silent)
  if not session then
    if not silent then
      vim.notify("[vimwave] no waveform open", vim.log.levels.WARN)
    end
    return false
  end
  local in_path = (path and path ~= "") and vim.fn.fnamemodify(path, ":p") or M.default_path(session.meta.path)
  if vim.fn.filereadable(in_path) ~= 1 then
    if not silent then
      vim.notify("[vimwave] workspace not found: " .. in_path, vim.log.levels.WARN)
    end
    return false
  end
  local lines = vim.fn.readfile(in_path)
  local ok, data = pcall(vim.json.decode, table.concat(lines, "\n"))
  if not ok or type(data) ~= "table" then
    if not silent then
      vim.notify("[vimwave] invalid workspace JSON: " .. in_path, vim.log.levels.ERROR)
    end
    return false
  end

  local watched = {}
  local formats = {}
  local seen = {}
  for _, entry in ipairs(data.signals or {}) do
    local name = type(entry) == "table" and entry.name or entry
    if type(name) == "string" then
      local sig = resolve_by_full_name(session, name, ui)
      if sig and not seen[sig.id] then
        seen[sig.id] = true
        table.insert(watched, sig.id)
        if type(entry) == "table" and type(entry.format) == "string" then
          formats[sig.id] = entry.format
        end
      end
    end
  end

  if #watched > 0 then
    session.watched = watched
    session.formats = formats
    session.selected_idx = 1
  end

  session.comparison, session.compare_params = nil, nil
  session.decoder = nil
  if type(data.decoder) == "table" and vim.islist(data.decoder) and type(data.decoder[1]) == "string" then
    session.decoder = data.decoder
  end
  if type(data.clock) == "string" then
    local clk = resolve_by_full_name(session, data.clock, ui)
    session.clock_id = clk and clk.id or nil
  end

  local tmin = session.meta.time_min
  local tmax = session.meta.time_max
  if type(data.t_start) == "number" and type(data.t_end) == "number" and data.t_end > data.t_start then
    session.t_start = math.max(tmin, math.min(tmax, data.t_start))
    session.t_end = math.max(session.t_start, math.min(tmax, data.t_end))
  end
  if type(data.cursor_t) == "number" then
    session.cursor_t = math.max(tmin, math.min(tmax, data.cursor_t))
  end
  if type(data.marker_t) == "number" then
    session.marker_t = math.max(tmin, math.min(tmax, data.marker_t))
  else
    session.marker_t = nil
  end

  ui.refresh()
  if not silent then
    vim.notify(string.format("[vimwave] loaded workspace (%d signals)", #watched), vim.log.levels.INFO)
  end
  return true
end

local function gtkw_flags_to_format(flag_hex)
  local n = tonumber(flag_hex, 16)
  if not n then
    return nil
  end
  -- GTKWave analyzer.h TR_* bitflags:
  -- 0x02=HEX, 0x04=DEC, 0x08=BIN, 0x20=RJUSTIFY, 0x400=SIGNED, 0x800=ASCII
  local has = function(mask) return bit.band(n, mask) ~= 0 end
  if has(0x800) then
    return "ascii"
  elseif has(0x400) then
    return "sdec"
  elseif has(0x08) then
    return "bin"
  elseif has(0x04) then
    return "udec"
  elseif has(0x02) then
    return "hex"
  end
  return nil
end

--- Imports watched signals and radices from a GTKWave `.gtkw` savefile.
function M.import_gtkw(session, gtkw_path, ui)
  if not session then
    vim.notify("[vimwave] no waveform open", vim.log.levels.WARN)
    return false
  end
  local abs = vim.fn.fnamemodify(gtkw_path, ":p")
  if vim.fn.filereadable(abs) ~= 1 then
    vim.notify("[vimwave] .gtkw file not found: " .. abs, vim.log.levels.ERROR)
    return false
  end

  local watched = {}
  local formats = {}
  local seen = {}
  local cur_fmt = nil
  local skipped = 0

  for _, raw in ipairs(vim.fn.readfile(abs)) do
    local line = vim.trim(raw)
    if line == "" or line:sub(1, 1) == "[" or line:sub(1, 1) == "-" or line:sub(1, 1) == "+" or line:sub(1, 2) == "#{" then
      -- metadata, comments, dividers, or virtual expressions
    elseif line:sub(1, 1) == "@" then
      cur_fmt = gtkw_flags_to_format(line:sub(2))
    else
      -- Strip optional leading alias/flags and trailing vector range `[31:0]`
      local candidate = line:gsub("%[%d+:%d+%]$", "")
      local sig = resolve_by_full_name(session, line, ui) or resolve_by_full_name(session, candidate, ui)
      if sig then
        if not seen[sig.id] then
          seen[sig.id] = true
          table.insert(watched, sig.id)
          if cur_fmt and sig.width > 1 then
            formats[sig.id] = cur_fmt
          end
        end
      else
        skipped = skipped + 1
      end
    end
  end

  if #watched == 0 then
    vim.notify("[vimwave] no matching signals found in " .. abs, vim.log.levels.WARN)
    return false
  end

  session.watched = watched
  session.formats = formats
  session.selected_idx = 1
  ui.refresh()
  vim.notify(
    string.format("[vimwave] imported %d signals from %s (%d skipped)", #watched, vim.fn.fnamemodify(abs, ":t"), skipped),
    vim.log.levels.INFO
  )
  return true
end

return M
