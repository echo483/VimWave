local config = require("vimwave.config")
local rpc = require("vimwave.rpc")
local ui = require("vimwave.ui")
local rtl = require("vimwave.rtl")
local picker = require("vimwave.picker")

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
M.flush = ui.flush
M.goto_time = ui.goto_time
M.find = ui.find
M.save_workspace = ui.save_workspace
M.load_workspace = ui.load_workspace
M.import_gtkw = ui.import_gtkw
M.load_mappings = ui.load_mappings
M.watch_signal = ui.watch_signal
M.select_signal = ui.select_signal
M.set_format = ui.set_format
M.get_session = ui.get_session

-- M2a: Live RTL <-> Waveform source linking API
M.watch_under_cursor = rtl.watch_under_cursor
M.inspect_under_cursor = rtl.inspect_under_cursor
M.set_scope = rtl.set_scope
M.resolve_scope = rtl.resolve_scope
M.annotate = rtl.annotate
M.toggle_annotations = rtl.toggle_annotations
M.clear_annotations = rtl.clear
M.goto_definition = rtl.goto_definition
M.get_rtl_stats = rtl.get_stats

-- M2b: Scalable Scope Tree & Fuzzy Signal Picker API
M.open_picker = picker.open
M.close_picker = picker.close
M.search_signals = function(query, opts)
  local o = vim.tbl_extend("force", opts or {}, { mode = "search", query = query })
  return picker.open(o)
end

return M
