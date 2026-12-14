local M = {}

M.defaults = {
  -- Path to vimwave-daemon binary. Nil auto-discovers release -> debug -> PATH.
  daemon_bin = nil,
  -- RPC synchronous call timeout in milliseconds.
  rpc_timeout_ms = 5000,
  -- Non-blocking pipelined async waveform & RTL rendering (discards stale replies via monotonic gen).
  async_render = true,
  -- Above this signal count, open() stays lazy (never pulls full flat hierarchy into Lua).
  eager_hierarchy_limit = 2000,
  -- Auto-reload the waveform when the dump file changes on disk.
  auto_reload = true,
  -- Debounce interval (ms) for file-change auto-reload.
  auto_reload_debounce_ms = 150,
  -- Auto-load `<waveform>.vimwave.json` on open if present.
  auto_load_workspace = true,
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
    zoom_marker = "zm",
    jump_start = "0",
    jump_end = "$",
    jump_time = "g",
    focus_difference = "]d",
    next_transaction = "]t",
    prev_transaction = "[t",
    next_fault = "]x",
    prev_fault = "[x",
    next_edge = "w",
    prev_edge = "b",
    next_rising = "W",
    prev_rising = "B",
    next_falling = "e",
    prev_falling = "E",
    toggle_marker = "m",
    toggle_clock = "c",
    cycle_radix = "r",
    pick_format = "f",
    add_signal = "a",
    search_signal = "/",
    find_condition = "?",
    find_next = "n",
    find_prev = "N",
    remove_signal = "d",
    inspect_signal = "i",
    yank_value = "y",
    goto_definition = "gd",
    toggle_rtl = "s",
    reload = "R",
    close = "q",
  },
  -- Live RTL <-> Waveform source linking options (zero hard dependencies).
  rtl = {
    -- Enable live inline extmark annotations on linked .sv/.v buffers.
    live_extmarks = true,
    -- Debounce interval (ms) for scrubbing/scroll updates (0 = immediate).
    debounce_ms = 30,
    -- Max signal annotations appended per source line.
    max_signals_per_line = 4,
    -- "viewport" (visible lines referencing scope signals) | "declarations" (declaration lines only)
    annotate_mode = "viewport",
    -- Highlight signals that transitioned at the current waveform timestamp T.
    highlight_changes = true,
    -- Extmark virtual text position: "eol" | "right_align"
    virt_text_pos = "eol",
    -- Prefix rendered before inline RTL annotations.
    prefix = "  // ",
    -- Filetypes treated as RTL source buffers (also matches .sv/.v/.svh/.vh extensions).
    filetypes = { "systemverilog", "verilog", "verilog_systemverilog" },
    -- Auto-attach buffer-local RTL keymaps on linked RTL buffers (set false to disable all).
    attach_keymaps = true,
    -- Buffer-local normal-mode keymaps on RTL buffers (set any action to `false` to disable).
    keymaps = {
      watch = "<leader>wa",
      inspect = "<leader>wi",
      scope = "<leader>ws",
    },
  },
  -- Floating Scope Tree & Daemon-Side Fuzzy Signal Picker options.
  picker = {
    limit = 100,
    debounce_ms = 15,
    width_ratio = 0.72,
    height_ratio = 0.65,
  },
}

M.options = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  return M.options
end

return M
