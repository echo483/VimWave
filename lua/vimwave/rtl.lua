--- Public facade for Live RTL <-> Waveform Source Linking.
--- Organized into focused submodules under `lua/vimwave/rtl/`:
---   - `state.lua`    : shared state, highlight table, buffer detection, observability stats
---   - `parse.lua`    : zero-dep SV lexer/parser & lazy-safe scope resolution
---   - `annotate.lua` : batched async extmark renderer with monotonic generation guard
---   - `actions.lua`  : :VimwaveWatch, :VimwaveInspect, :VimwaveScope, gd

local S = require("vimwave.rtl.state")
local parse = require("vimwave.rtl.parse")
local annotate = require("vimwave.rtl.annotate")
local actions = require("vimwave.rtl.actions")

return {
  is_rtl_buffer = S.is_rtl_buffer,
  is_annotations_enabled = S.is_enabled,
  get_stats = S.get_stats,
  reset_stats = S.reset_stats,

  parse_buffer = parse.parse_buffer,
  build_scope_index = parse.build_scope_index,
  ensure_scope_signals = parse.ensure_scope_signals,
  resolve_scope = parse.resolve_scope,

  clear = annotate.clear,
  attach_buffer_keymaps = annotate.attach_buffer_keymaps,
  refresh_now = annotate.refresh_now,
  flush = annotate.flush,
  schedule_refresh = annotate.schedule_refresh,
  on_session_open = annotate.on_session_open,
  on_session_refresh = annotate.on_session_refresh,
  on_session_close = annotate.on_session_close,
  annotate = annotate.annotate,
  toggle_annotations = annotate.toggle_annotations,

  resolve_signal_under_cursor = actions.resolve_signal_under_cursor,
  watch_under_cursor = actions.watch_under_cursor,
  inspect_signal = actions.inspect_signal,
  inspect_under_cursor = actions.inspect_under_cursor,
  set_scope = actions.set_scope,
  goto_definition = actions.goto_definition,
}
