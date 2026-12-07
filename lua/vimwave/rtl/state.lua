local config = require("vimwave.config")

local M = {}

M.ns_rtl = vim.api.nvim_create_namespace("vimwave_rtl")
M.augroup_name = "VimwaveRtlLink"

M.KIND_HL = {
  normal = "VimwaveNormal",
  undef = "VimwaveUndef",
  high_imp = "VimwaveHighImp",
  dont_care = "VimwaveDontCare",
  weak = "VimwaveWeak",
  error = "VimwaveError",
  event = "VimwaveEvent",
}

M.state = {
  enabled = nil, -- nil => follow config.options.rtl.live_extmarks
  timer = nil,
  timer_pending = false,
  annotate_gen = 0,
  completed_annotate_gen = 0,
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
    stale_drops = 0,
    parse_cache_hits = 0,
    parse_cache_misses = 0,
    last_refresh_ms = 0,
    total_refresh_ms = 0,
    last_signal_count = 0,
    last_extmark_count = 0,
    last_time = nil,
  },
}

function M.rtl_opts()
  return config.options.rtl or {}
end

function M.is_enabled()
  if M.state.enabled ~= nil then
    return M.state.enabled
  end
  local opts = M.rtl_opts()
  if opts.live_extmarks == nil then
    return true
  end
  return opts.live_extmarks
end

function M.get_session()
  return require("vimwave.ui").get_session()
end

function M.hrtime_ms()
  local uv = vim.uv or vim.loop
  if uv and uv.hrtime then
    return uv.hrtime() / 1e6
  end
  return 0
end

function M.stop_timer()
  if M.state.timer then
    pcall(M.state.timer.stop, M.state.timer)
    pcall(M.state.timer.close, M.state.timer)
    M.state.timer = nil
  end
  M.state.timer_pending = false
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
  local allowed_fts = M.rtl_opts().filetypes or { "systemverilog", "verilog", "verilog_systemverilog" }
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

function M.get_stats()
  local s = M.state.stats
  local avg = (s.refresh_count > 0) and (s.total_refresh_ms / s.refresh_count) or 0
  return {
    enabled = M.is_enabled(),
    refresh_count = s.refresh_count,
    rpc_calls = s.rpc_calls,
    coalesced_skips = s.coalesced_skips,
    stale_drops = s.stale_drops,
    parse_cache_hits = s.parse_cache_hits,
    parse_cache_misses = s.parse_cache_misses,
    last_refresh_ms = s.last_refresh_ms,
    avg_refresh_ms = avg,
    last_signal_count = s.last_signal_count,
    last_extmark_count = s.last_extmark_count,
    last_time = s.last_time,
    namespace = M.ns_rtl,
  }
end

function M.reset_stats()
  M.state.stats = {
    refresh_count = 0,
    rpc_calls = 0,
    coalesced_skips = 0,
    stale_drops = 0,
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
