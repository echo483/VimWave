-- A comparison is a snapshot. It never replaces the active capture or its decoder.
local M = {}

function M.parse(words, decoder)
  if not words[1] then return nil, "compare <reference> [decoder] [--from E:O] [--count N]" end
  local path = words[1]:gsub("^~/", vim.fn.expand("~") .. "/")
  local params = { path = vim.fn.fnamemodify(path, ":p"), observed = decoder }
  local i = 2
  while i <= #words do
    local key, value = words[i], words[i + 1] or ""
    if key == "--from" then
      local a, b = value:match("^([1-9]%d*):([1-9]%d*)$")
      if not a or params.from then return nil, "--from expects expected:observed (one-based)" end
      params.from = { tonumber(a), tonumber(b) }
      i = i + 2
    elseif key == "--count" then
      if not value:match("^[1-9]%d*$") or params.count then return nil, "--count expects a positive event count" end
      params.count = tonumber(value)
      i = i + 2
    elseif key:sub(1, 2) == "--" then
      return nil, "unknown comparison option " .. key
    else
      params.expected = params.expected or {}
      table.insert(params.expected, key)
      i = i + 1
    end
  end
  return params
end

local function evidence(side, e)
  local value = e.event
  if not value then return string.format(" %-8s EOF (%d events)", side, e.total) end
  local cs = (e.cs_start and " CS↓" or "") .. (e.cs_end and " CS↑" or "")
  local label = (e.before or "·") .. " [" .. value.label .. "] " .. (e.after or "·")
  return string.format(" %-8s #%d  %s%s  @ %d..%d (%s)", side, e.ordinal, label, cs,
    value.start, value["end"], e.scale)
end

function M.rows(result)
  local ok = result.status == "match"
  local status = result.status == "value" and "VALUE DIFF" or result.status:upper()
  local title = string.format(" %s │ %d matched │ %s │ ]d:focus │ %s", status,
    result.matched, result.scope, vim.fn.fnamemodify(result.path, ":t"))
  local rows = { title }
  if not ok then
    table.insert(rows, evidence("Expected", result.expected))
    table.insert(rows, evidence("Observed", result.observed))
  end
  return rows, ok and "VimwaveNormal" or "VimwaveError"
end

return M
