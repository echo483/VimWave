local config = require("vimwave.config")
local rpc = require("vimwave.rpc")
local ui = require("vimwave.ui")

local M = {}

function M.setup(opts)
  config.setup(opts)
  if config.options.daemon_bin then
    rpc.ensure_started({ daemon_bin = config.options.daemon_bin })
  end
end

M.open = ui.open
M.close = ui.close
M.reload = ui.reload
M.goto_time = ui.goto_time
M.load_mappings = ui.load_mappings
M.watch_signal = ui.watch_signal
M.set_format = ui.set_format
M.get_session = ui.get_session

return M
