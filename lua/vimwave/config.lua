local M = {}

M.defaults = {
  -- Path to vimwave-daemon binary. Nil auto-discovers release -> debug -> PATH.
  daemon_bin = nil,
  -- RPC synchronous call timeout in milliseconds.
  rpc_timeout_ms = 5000,
  -- Window command used to open the waveform view (e.g. "botright 16split", "tabnew", "vsplit").
  split_cmd = "botright 16split",
  -- Column widths for signal name and current-value readout.
  label_width = 20,
  val_width = 14,
  -- Max signals auto-added when opening a waveform (0 = start empty for huge SoC dumps).
  default_watched_count = 12,
  -- Lua patterns used to auto-pin a reference clock on open ({} disables auto-detection).
  clock_patterns = {
    "^clk$",
    "^clock$",
    "^i_clk$",
    "^aclk$",
    "^ap_clk$",
    "^sys_clk$",
  },
  -- Extra directories or .map files (Surfer-compatible) to load automatically.
  mapping_dirs = {},
  -- Buffer-local normal-mode keymaps (set any action to `false` to disable).
  keymaps = {
    next_signal = "j",
    prev_signal = "k",
    move_signal_down = "J",
    move_signal_up = "K",
    step_left = "h",
    step_right = "l",
    pan_left = "H",
    pan_right = "L",
    zoom_in = "+",
    zoom_in_alt = "=",
    zoom_out = "-",
    zoom_full = "zf",
    jump_start = "0",
    jump_end = "$",
    jump_time = "g",
    next_edge = "w",
    prev_edge = "b",
    next_rising = "W",
    prev_rising = "B",
    next_falling = "e",
    prev_falling = "E",
    toggle_marker = "m",
    toggle_clock = "c",
    cycle_radix = "r",
    add_signal = "a",
    remove_signal = "d",
    reload = "R",
    close = "q",
  },
}

M.options = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  return M.options
end

return M
