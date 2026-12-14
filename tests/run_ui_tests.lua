-- Comprehensive headless Neovim UI test suite for vimwave.
-- Run via: nvim --headless --clean -u NONE --cmd "set rtp+=." -l tests/run_ui_tests.lua

local root = vim.fn.getcwd()
local vimwave = require("vimwave")
local ui = require("vimwave.ui")
local rtl = require("vimwave.rtl")
local rpc = require("vimwave.rpc")

local passed = 0
local function check(cond, msg)
  if not cond then
    rpc.stop()
    error("ASSERTION FAILED: " .. msg, 2)
  end
  passed = passed + 1
end

local function is_valid_utf8(s)
  -- Validate every byte sequence is legal UTF-8 (no sliced multibyte <e2> garbage)
  local i, len = 1, #s
  while i <= len do
    local b = s:byte(i)
    if b < 0x80 then
      i = i + 1
    elseif b >= 0xC2 and b <= 0xDF then
      local b2 = s:byte(i + 1)
      if not b2 or b2 < 0x80 or b2 > 0xBF then return false end
      i = i + 2
    elseif b >= 0xE0 and b <= 0xEF then
      local b2, b3 = s:byte(i + 1), s:byte(i + 2)
      if not b2 or not b3 then return false end
      if b == 0xE0 and (b2 < 0xA0 or b2 > 0xBF) then return false end
      if b == 0xED and (b2 < 0x80 or b2 > 0x9F) then return false end
      if b ~= 0xE0 and b ~= 0xED and (b2 < 0x80 or b2 > 0xBF) then return false end
      if b3 < 0x80 or b3 > 0xBF then return false end
      i = i + 3
    elseif b >= 0xF0 and b <= 0xF4 then
      local b2, b3, b4 = s:byte(i + 1), s:byte(i + 2), s:byte(i + 3)
      if not b2 or not b3 or not b4 then return false end
      if b2 < 0x80 or b2 > 0xBF or b3 < 0x80 or b3 > 0xBF or b4 < 0x80 or b4 > 0xBF then return false end
      i = i + 4
    else
      return false
    end
  end
  return true
end

local function get_lines()
  local s = ui.get_session()
  check(s ~= nil and vim.api.nvim_buf_is_valid(s.buf), "session buffer must be valid")
  return vim.api.nvim_buf_get_lines(s.buf, 0, -1, false)
end

-- Helper to verify divider '│' sits at the exact same display column on every signal row
local function assert_tracks_aligned(lines, start_row)
  local expected_col = nil
  for i = start_row, #lines do
    local line = lines[i]
    check(is_valid_utf8(line), "line " .. i .. " must be valid UTF-8: " .. line)
    local byte_pos = line:find("│", 1, true)
    check(byte_pos ~= nil, "track row " .. i .. " missing │ separator: " .. line)
    local prefix = line:sub(1, byte_pos - 1)
    local disp_col = vim.fn.strdisplaywidth(prefix)
    if expected_col == nil then
      expected_col = disp_col
    else
      check(
        disp_col == expected_col,
        string.format("row %d divider misaligned (got col %d, expected %d): %s", i, disp_col, expected_col, line)
      )
    end
  end
end

-- ============================================================================
-- 1. edge_cases.vcd: UTF-8, column alignment, Real box, glitch, wide128, 4-state
-- ============================================================================
-- Sections 1-7 use sync rendering for immediate line assertions; Section 8 exercises async_render = true.
vimwave.setup({ label_width = 20, val_width = 14, async_render = false })
check(ui.open(root .. "/fixtures/edge_cases/edge_cases.vcd"), "open edge_cases.vcd")

local lines = get_lines()
check(#lines == 3 + 7, "edge_cases should render 3 header lines + 7 tracks, got " .. #lines)
assert_tracks_aligned(lines, 4)

-- Verify Real signal `pll_freq` renders actual values in bus-box format (not flat 1-bit wire)
local pll_line = nil
local glitch_line = nil
local wide_line = nil
local gl_line = nil
for i = 4, #lines do
  if lines[i]:find("pll_freq", 1, true) then pll_line = lines[i] end
  if lines[i]:find("glitch_sig", 1, true) then glitch_line = lines[i] end
  if lines[i]:find("wide128", 1, true) then wide_line = lines[i] end
  if lines[i]:find("\\gl_net.cell[0]", 1, true) then gl_line = lines[i] end
end
check(pll_line ~= nil and pll_line:find("100", 1, true) and pll_line:find("125.5", 1, true),
  "pll_freq (Real) must display numeric values in wave box: " .. tostring(pll_line))
-- At 43 wave_cols > 30ns span, 3-edge glitch at t=11,12,13 resolves individual edges (╱▔╲╱)
check(glitch_line ~= nil and glitch_line:find("╱▔╲╱", 1, true),
  "glitch_sig zoomed-in must resolve individual transitions ╱▔╲╱: " .. tostring(glitch_line))
check(wide_line ~= nil and wide_line:find("0xDEADBEEF", 1, true),
  "wide128 must render 128-bit hex without truncation: " .. tostring(wide_line))
check(gl_line ~= nil and gl_line:find("┄", 1, true),
  "escaped GL net \\gl_net.cell[0] must preserve index & render Z as ┄: " .. tostring(gl_line))

-- Check bus8 at T=20 renders mixed-Z 0xAZ
ui.goto_time(20)
local lines_t20 = get_lines()
local bus8_t20 = nil
for i = 4, #lines_t20 do
  if lines_t20[i]:find("bus8", 1, true) then bus8_t20 = lines_t20[i] end
end
check(bus8_t20 ~= nil and bus8_t20:find("0xAZ", 1, true),
  "bus8 at T=20 must show 4-state-safe 0xAZ: " .. tostring(bus8_t20))

-- ============================================================================
-- 2. Marker + Clock toggle ON / OFF + delta_t=0 (vim.NIL boundary safety!)
-- ============================================================================
ui.goto_time(0)
ui.select_signal("clk")
ui.jump_edge("next", "rising")
check(ui.get_session().cursor_t == 5, "first rising clk edge must be T=5")

-- Marker at T=5, cursor still at T=5 -> delta_t=0 (freq_str == nil from JSON null)
ui.toggle_marker()
local hdr_zero = get_lines()[1]
check(hdr_zero:find("M=5 Δt=0", 1, true) ~= nil, "delta_t=0 header must render cleanly: " .. hdr_zero)
check(hdr_zero:find("vim.NIL", 1, true) == nil, "must never leak vim.NIL into header: " .. hdr_zero)

-- Move to next rising clk edge -> T=15 -> delta_t=10ns, 100MHz, 1 clk
ui.jump_edge("next", "rising")
check(ui.get_session().cursor_t == 15, "second rising clk edge must be T=15")
local hdr_clk_on = get_lines()[1]
check(hdr_clk_on:find("[1 clk]", 1, true) ~= nil, "pinned clock must show [1 clk]: " .. hdr_clk_on)
check(hdr_clk_on:find("10.00 ns", 1, true) ~= nil, "delta_t must show 10.00 ns: " .. hdr_clk_on)

ui.zoom_marker()
check(ui.get_session().t_start == 4 and ui.get_session().t_end == 16, "zm must include both edges")
ui.zoom_full()

-- Unpin clock -> clock_cycles == nil from JSON null -> MUST OMIT `[N clk]`, NOT print `[0 clk]`!
ui.toggle_clock()
check(ui.get_session().clock_id == nil, "clock must be unpinned")
local hdr_clk_off = get_lines()[1]
check(hdr_clk_off:find("clk]", 1, true) == nil, "unpinned clock must omit [N clk] (not [0 clk]!): " .. hdr_clk_off)

-- ============================================================================
-- 3. Zoom, pan, step, reorder (J/K), remove down to 0 tracks, window reuse
-- ============================================================================
ui.zoom(0.5)
ui.pan(1)
ui.step(-1)
ui.zoom_full()
local s = ui.get_session()
check(s.t_start == 0 and s.t_end == 30, "zoom_full must restore [0..30]")

-- Reorder track 1 down to 2 and back
local first_id = s.watched[1]
ui.select_signal(1)
ui.move_signal(1)
check(ui.get_session().watched[2] == first_id, "move_signal(1) must swap track 1 -> 2")
ui.move_signal(-1)
check(ui.get_session().watched[1] == first_id, "move_signal(-1) must swap track 2 -> 1")

-- Remove ALL signals -> empty state renders cleanly without crashing
while #ui.get_session().watched > 0 do
  ui.remove_signal()
end
local empty_lines = get_lines()
check(empty_lines[4]:find("no signals watched", 1, true) ~= nil, "empty watched list must show hint")

-- ============================================================================
-- 4. Window reuse + Verilator FST + Surfer .map on ACTUAL 2-bit `state` signal
-- ============================================================================
local win_count_before = #vim.api.nvim_list_wins()
check(ui.open(root .. "/fixtures/uart_tx/uart_tx.fst"), "open uart_tx.fst")
check(#vim.api.nvim_list_wins() == win_count_before, "re-opening waveform must reuse existing vimwave split")

check(ui.load_mappings(root .. "/fixtures/uart_tx/uart_state.map"), "load uart_state.map")
check(ui.watch_signal("state"), "add internal 2-bit state signal to watched list")
check(ui.set_format("state", "UART_STATE"), "apply UART_STATE mapping to 2-bit state signal")

-- Verify state transitions decode to real Surfer .map labels (ST_IDLE, ST_START, ST_DATA, ST_STOP)
ui.goto_time(0)
local uart_lines = get_lines()
assert_tracks_aligned(uart_lines, 4)
local state_line = nil
local clk_line = nil
for i = 4, #uart_lines do
  if uart_lines[i]:find("state[1:0]", 1, true) then
    state_line = uart_lines[i]
  end
  if uart_lines[i]:match("@[^│]*clk") then
    clk_line = uart_lines[i]
  end
end
check(clk_line ~= nil and clk_line:find("▒", 1, true) ~= nil,
  "zoomed-out 192-step clk must render ▒ LOD density indicator: " .. tostring(clk_line))
check(state_line ~= nil, "uart_tx state[1:0] track must exist")
check(state_line:find("ST_IDLE", 1, true) ~= nil, "state[1:0] must decode 00 -> ST_IDLE: " .. state_line)
check(state_line:find("ST_DATA", 1, true) ~= nil, "state[1:0] must decode 10 -> ST_DATA: " .. state_line)

-- ============================================================================
-- 5. RTL-edit reload remapping: inserting a new wire shifts all integer IDs;
--    `ui.reload()` MUST preserve watched signals, radices, and pinned clock by full_name!
-- ============================================================================
local tmp_vcd = vim.fn.tempname() .. ".vcd"
local function write_file(p, text)
  local f = assert(io.open(p, "w"))
  f:write(text)
  f:close()
end

write_file(tmp_vcd, table.concat({
  "$timescale 1ns $end",
  "$scope module dut $end",
  "$var wire 1 ! clk $end",
  "$var reg 8 \" data [7:0] $end",
  "$upscope $end",
  "$enddefinitions $end",
  "#0", "0!", "b00001010 \"",
  "#5", "1!", "b00101010 \"",
  "#10", "0!",
}, "\n"))

check(ui.open(tmp_vcd), "open synthetic reload VCD v1")
check(ui.set_format("dut.data", "udec"), "set dut.data radix to udec")
local s1 = ui.get_session()
local old_data_id = s1.by_name["dut.data"].id
check(s1.by_id[s1.clock_id].full_name == "dut.clk", "clk auto-pinned before reload")

-- Rewrite VCD with a NEW wire inserted BEFORE `data` (shifting `dut.data` id from 2 -> 3!)
write_file(tmp_vcd, table.concat({
  "$timescale 1ns $end",
  "$scope module dut $end",
  "$var wire 1 ! clk $end",
  "$var wire 1 # inserted_wire $end",
  "$var reg 8 \" data [7:0] $end",
  "$upscope $end",
  "$enddefinitions $end",
  "#0", "0!", "0#", "b00001010 \"",
  "#5", "1!", "1#", "b00101010 \"",
  "#10", "0!", "0#",
}, "\n"))

check(ui.reload(), "reload VCD v2 after RTL wire insertion")
local s2 = ui.get_session()
local new_data_id = s2.by_name["dut.data"].id
check(new_data_id ~= old_data_id, "dut.data id must have shifted after insertion")
check(s2.formats[new_data_id] == "udec", "dut.data udec format must survive ID shift on reload")
check(s2.by_id[s2.clock_id].full_name == "dut.clk", "pinned clock must survive reload")

-- Verify rendered value of dut.data at T=5 is decimal 42 (0b00101010)
ui.goto_time(5)
local reload_lines = get_lines()
local data_line = nil
for i = 4, #reload_lines do
  if reload_lines[i]:find("data[7:0]", 1, true) then data_line = reload_lines[i] end
end
check(data_line ~= nil and data_line:find("42", 1, true) ~= nil,
  "dut.data must still decode as udec 42 after reload: " .. tostring(data_line))

-- ============================================================================
-- 6. Error recovery: opening nonexistent file must preserve active session
-- ============================================================================
check(not ui.open("/nonexistent/does_not_exist.fst"), "opening missing file must return false")
check(ui.get_session() ~= nil and ui.get_session().by_name["dut.data"] ~= nil,
  "failed open must preserve active UI session")

-- ============================================================================
-- 7. M2a: Live RTL <-> Waveform Source Linking, Scope Inference, Extmarks,
--    Bidirectional Navigation, Multi-Instance Switching & Observability
-- ============================================================================
vimwave.setup({
  label_width = 20,
  val_width = 14,
  async_render = false,
  rtl = {
    live_extmarks = true,
    debounce_ms = 0, -- immediate mode for deterministic extmark assertions
    max_signals_per_line = 4,
    annotate_mode = "viewport",
    highlight_changes = true,
  },
})

-- Helper: collect extmarks in `vimwave_rtl` namespace as map [1-based lnum] -> { text, chunks }
local function get_rtl_extmarks(buf)
  local ns = rtl.get_stats().namespace
  local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
  local by_line = {}
  for _, m in ipairs(marks) do
    local lnum = m[2] + 1
    local details = m[4] or {}
    local vt = details.virt_text or {}
    local parts = {}
    for _, chunk in ipairs(vt) do
      table.insert(parts, chunk[1])
    end
    by_line[lnum] = { text = table.concat(parts), chunks = vt }
  end
  return by_line, #marks
end

-- Close Section 6 session and open fixtures/uart_tx/uart_tx.sv in a clean editor window
vim.o.lines = 60
vim.o.columns = 120
ui.close()
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/fixtures/uart_tx/uart_tx.sv"))
local sv_buf = vim.api.nvim_get_current_buf()
local sv_win = vim.api.nvim_get_current_win()
local sv_orig_lines = vim.api.nvim_buf_line_count(sv_buf)
check(rtl.is_rtl_buffer(sv_buf), "uart_tx.sv must be recognized as an RTL buffer")

-- 7a. Cross-simulator auto scope inference: Verilator FST -> TOP.uart_tx
check(ui.open(root .. "/fixtures/uart_tx/uart_tx.fst"), "open uart_tx.fst alongside uart_tx.sv")
local fst_scope, fst_how = rtl.resolve_scope(sv_buf)
check(fst_scope == "TOP.uart_tx" and fst_how == "inferred",
  string.format("Verilator FST must auto-infer TOP.uart_tx (got %s via %s)", tostring(fst_scope), tostring(fst_how)))

-- 7b. Cross-simulator auto scope inference: Icarus VCD -> tb_uart_tx.dut (leaf != module name!)
check(ui.open(root .. "/fixtures/uart_tx/uart_tx_iverilog.vcd"), "open uart_tx_iverilog.vcd alongside uart_tx.sv")
local iv_scope, iv_how = rtl.resolve_scope(sv_buf)
check(iv_scope == "tb_uart_tx.dut" and iv_how == "inferred",
  string.format("Icarus VCD must auto-infer tb_uart_tx.dut (got %s via %s)", tostring(iv_scope), tostring(iv_how)))

-- 7c. Switch back to Verilator FST, apply Surfer .map, scrub to ST_DATA transition, inspect extmarks
check(ui.open(root .. "/fixtures/uart_tx/uart_tx.fst"), "re-open uart_tx.fst")
check(ui.load_mappings(root .. "/fixtures/uart_tx/uart_state.map"), "load uart_state.map for RTL extmarks")
check(ui.set_format("TOP.uart_tx.state", "UART_STATE"), "set UART_STATE translator on TOP.uart_tx.state")

-- Find the exact timestamp where `state` transitions to ST_DATA ("10")
local state_id = ui.get_session().by_name["TOP.uart_tx.state"].id
local t_st_data = nil
local probe_t = 0
for _ = 1, 20 do
  local _, eres = rpc.request_sync("wave/edge", {
    signal_id = state_id,
    time = probe_t,
    direction = "next",
    kind = "any",
  })
  if not eres or not eres.found then break end
  probe_t = eres.time
  if eres.value == "10" then
    t_st_data = probe_t
    break
  end
end
check(t_st_data ~= nil, "must find exact timestamp where state transitions to ST_DATA (10)")

rtl.reset_stats()
ui.goto_time(t_st_data)
local marks_top, total_top = get_rtl_extmarks(sv_buf)
check(total_top > 0, "uart_tx.sv must have live vimwave_rtl extmarks after goto_time")
-- Comments (lines 1-3) must have ZERO extmarks
check(marks_top[1] == nil and marks_top[2] == nil and marks_top[3] == nil,
  "comment lines 1-3 must have zero RTL extmarks")

-- Single batched RPC per refresh
local st_after = rtl.get_stats()
check(st_after.rpc_calls == 1, "single goto_time must issue exactly 1 batched wave/value_at RPC, got " .. st_after.rpc_calls)

-- Scroll sv_win viewport to line 21 (`state_t state;`) and refresh
vim.api.nvim_win_call(sv_win, function()
  vim.api.nvim_win_set_cursor(sv_win, { 21, 0 })
  vim.cmd("normal! zz")
end)
rtl.annotate()
local marks_by_line = get_rtl_extmarks(sv_buf)

-- Line 21 (`state_t state;`) must display translated `state=ST_DATA` with ValueKind & Changed highlights
local m21 = marks_by_line[21]
check(m21 ~= nil and m21.text:find("state=ST_DATA", 1, true) ~= nil,
  "line 21 must show translated state=ST_DATA, got: " .. tostring(m21 and m21.text))
local saw_changed_hl = false
local saw_valuekind_hl = false
for _, ch in ipairs(m21.chunks) do
  if ch[1] == "state=" and ch[2] == "VimwaveRtlChanged" then saw_changed_hl = true end
  if ch[1] == "ST_DATA" and ch[2]:match("^Vimwave") then saw_valuekind_hl = true end
end
check(saw_changed_hl, "state= must carry VimwaveRtlChanged at its exact transition timestamp")
check(saw_valuekind_hl, "ST_DATA must carry a Vimwave* ValueKind highlight group")

-- Scroll to line 53 (`clk_cnt <= clk_cnt + 16'd1;`) and line 84 (`endmodule`) to verify literal & keyword hygiene
vim.api.nvim_win_call(sv_win, function()
  vim.api.nvim_win_set_cursor(sv_win, { 53, 0 })
  vim.cmd("normal! zz")
end)
rtl.annotate()
local marks_mid = get_rtl_extmarks(sv_buf)
check(marks_mid[53] ~= nil and marks_mid[53].text:find("clk_cnt=", 1, true) ~= nil,
  "line 53 must annotate clk_cnt=, got: " .. tostring(marks_mid[53] and marks_mid[53].text))
check(marks_mid[53].text:find("d1=", 1, true) == nil,
  "numeric literal 16'd1 must not produce bogus d1= extmark: " .. marks_mid[53].text)

vim.api.nvim_win_call(sv_win, function()
  vim.api.nvim_win_set_cursor(sv_win, { 84, 0 })
  vim.cmd("normal! zb")
end)
rtl.annotate()
local marks_bot = get_rtl_extmarks(sv_buf)
check(marks_bot[84] == nil, "endmodule line 84 must have zero RTL extmarks")

-- Never mutate the .sv buffer text
check(not vim.bo[sv_buf].modified and vim.api.nvim_buf_line_count(sv_buf) == sv_orig_lines,
  "RTL extmarks must never modify the .sv buffer")

-- 7d. RTL -> Waveform: watch_under_cursor() on shift_reg (line 24) & clk_cnt (line 22)
vim.api.nvim_set_current_win(sv_win)
vim.api.nvim_win_set_cursor(sv_win, { 24, 18 }) -- on `shift_reg`
local watched_sr, werr1 = vimwave.watch_under_cursor()
check(watched_sr == "TOP.uart_tx.shift_reg" and werr1 == nil,
  "watch_under_cursor on shift_reg must add TOP.uart_tx.shift_reg, got: " .. tostring(watched_sr))
vim.api.nvim_win_set_cursor(sv_win, { 22, 18 }) -- on `clk_cnt`
local watched_cc, werr2 = vimwave.watch_under_cursor()
check(watched_cc == "TOP.uart_tx.clk_cnt" and werr2 == nil,
  "watch_under_cursor on clk_cnt must add TOP.uart_tx.clk_cnt, got: " .. tostring(watched_cc))

-- 7e. RTL -> Waveform: inspect_under_cursor() floating hover card on `state` (line 21)
vim.api.nvim_win_set_cursor(sv_win, { 21, 18 }) -- on `state`
local card, ierr = vimwave.inspect_under_cursor()
check(card ~= nil and ierr == nil, "inspect_under_cursor must succeed: " .. tostring(ierr))
check(card.signal.full_name == "TOP.uart_tx.state", "inspect card signal mismatch")
check(card.sample.display == "ST_DATA", "inspect card must show translated ST_DATA")
check(card.sample.udec == "2" and card.sample.sdec == "-2",
  string.format("inspect card radices mismatch: udec=%s sdec=%s", tostring(card.sample.udec), tostring(card.sample.sdec)))
check(card.prev_edge and card.prev_edge.found and card.next_edge and card.next_edge.found,
  "inspect card must report both prev and next edge timestamps")
if card.win and vim.api.nvim_win_is_valid(card.win) then
  vim.api.nvim_win_close(card.win, true)
end

-- 7f. Waveform -> RTL: `gd` (goto_definition) jumps to declaration line without closing waveform split
local wave_win = ui.get_session().win
vim.api.nvim_set_current_win(wave_win)
check(ui.select_signal("TOP.uart_tx.shift_reg"), "select shift_reg in waveform split")
local jumped, jerr = vimwave.goto_definition()
check(jumped ~= nil and jerr == nil, "goto_definition must succeed: " .. tostring(jerr))
check(jumped.buf == sv_buf and jumped.line == 24,
  string.format("goto_definition for shift_reg must land on line 24 (got buf=%s line=%s)", tostring(jumped.buf), tostring(jumped.line)))
check(vim.api.nvim_win_is_valid(wave_win), "goto_definition must NOT close the waveform split")

-- 7g. Multi-instance synthetic VCD (top.u0.cnt vs top.u1.cnt) + :VimwaveScope top.u1 switching
local multi_vcd = vim.fn.tempname() .. "_multi.vcd"
local multi_sv = vim.fn.tempname() .. "_counter.sv"
write_file(multi_vcd, table.concat({
  "$timescale 1ns $end",
  "$scope module top $end",
  "$scope module u0 $end",
  "$var reg 8 ! cnt [7:0] $end",
  "$upscope $end",
  "$scope module u1 $end",
  "$var reg 8 \" cnt [7:0] $end",
  "$upscope $end",
  "$upscope $end",
  "$enddefinitions $end",
  "#0", "b00000000 !", "b00000000 \"",
  "#5", "b00010001 !", "b10101010 \"",
  "#10", "b00100010 !", "b10111011 \"",
}, "\n"))
write_file(multi_sv, table.concat({
  "module counter (",
  "    output logic [7:0] cnt",
  ");",
  "endmodule",
}, "\n"))

vim.api.nvim_set_current_win(sv_win)
vim.cmd("edit " .. vim.fn.fnameescape(multi_sv))
local cnt_buf = vim.api.nvim_get_current_buf()
check(ui.open(multi_vcd), "open multi-instance VCD")
ui.goto_time(5)

local def_scope = rtl.resolve_scope(cnt_buf)
check(def_scope == "top.u0", "deterministic tie-break must pick top.u0 first, got: " .. tostring(def_scope))
local m_u0 = get_rtl_extmarks(cnt_buf)
check(m_u0[2] and m_u0[2].text:find("cnt=0x11", 1, true) ~= nil,
  "top.u0 must render cnt=0x11 at T=5, got: " .. tostring(m_u0[2] and m_u0[2].text))

-- Switch via :Wave scope top.u1 -> extmarks immediately update to u1's value (0xAA)
vim.api.nvim_set_current_win(sv_win)
vim.cmd("Wave scope top.u1")
check(vim.b[cnt_buf].vimwave_scope == "top.u1", ":Wave scope must set vim.b[buf].vimwave_scope")
local m_u1 = get_rtl_extmarks(cnt_buf)
check(m_u1[2] and m_u1[2].text:find("cnt=0xAA", 1, true) ~= nil,
  "after :VimwaveScope top.u1, extmark must update to cnt=0xAA, got: " .. tostring(m_u1[2] and m_u1[2].text))

-- 7h. Debouncing & observability measurement under rapid scrubbing
vimwave.setup({
  label_width = 20,
  val_width = 14,
  async_render = false,
  rtl = {
    live_extmarks = true,
    debounce_ms = 25,
  },
})
rtl.reset_stats()
for _ = 1, 8 do
  ui.step(1)
end
vim.wait(120, function()
  return rtl.get_stats().refresh_count >= 1
end, 5)
local deb_stats = rtl.get_stats()
check(deb_stats.coalesced_skips >= 5,
  "rapid 8x scrubbing must coalesce timer skips (got " .. deb_stats.coalesced_skips .. ")")
check(deb_stats.rpc_calls <= 2,
  "debounced 8x scrubbing must coalesce into <=2 RPCs (got " .. deb_stats.rpc_calls .. ")")
check(deb_stats.parse_cache_hits >= 1,
  "repeated scrubs must hit parse cache (got " .. deb_stats.parse_cache_hits .. ")")
print(string.format(
  "[rtl perf] avg_refresh=%.3fms last_refresh=%.3fms rpc_calls=%d coalesced_skips=%d parse_cache_hits=%d",
  deb_stats.avg_refresh_ms, deb_stats.last_refresh_ms, deb_stats.rpc_calls,
  deb_stats.coalesced_skips, deb_stats.parse_cache_hits
))

-- 7i. Toggle off & :VimwaveClose leave ZERO stale extmarks
check(vimwave.toggle_annotations() == false, "toggle_annotations() must disable annotations")
local _, cnt_off = get_rtl_extmarks(cnt_buf)
check(cnt_off == 0, "toggling annotations off must leave 0 extmarks, got " .. cnt_off)

check(vimwave.toggle_annotations() == true, "toggle_annotations() must re-enable annotations")
local _, cnt_on = get_rtl_extmarks(cnt_buf)
check(cnt_on > 0, "re-enabling annotations must restore extmarks")

ui.close()
local _, cnt_closed = get_rtl_extmarks(cnt_buf)
local _, sv_closed = get_rtl_extmarks(sv_buf)
check(cnt_closed == 0 and sv_closed == 0,
  string.format(":VimwaveClose must leave 0 stale extmarks (cnt=%d, sv=%d)", cnt_closed, sv_closed))

-- ============================================================================
-- 8. M2b: Async pipelined render_gen, Lazy Large-Hierarchy Mode, Scope Tree &
--    Daemon Fuzzy Signal Picker, and Lazy-Mode RTL Linking + Reload
-- ============================================================================
local picker = require("vimwave.picker")

-- 8a. Async non-blocking refresh + monotonic render_gen stale-reply discarding
vimwave.setup({
  label_width = 20,
  val_width = 14,
  async_render = true,
  eager_hierarchy_limit = 500, -- force lazy mode on >500-signal chips
  default_watched_count = 4,
  rtl = { live_extmarks = true, debounce_ms = 0 },
})
check(ui.open(root .. "/fixtures/uart_tx/uart_tx.fst"), "async open uart_tx.fst")
check(ui.flush(2000), "initial async render must complete")
local s_async = ui.get_session()
s_async.stale_renders_dropped = 0
for _ = 1, 12 do
  ui.step(1)
end
check(ui.flush(2000), "pipelined async burst must flush cleanly")
check(s_async.completed_gen == s_async.render_gen, "completed_gen must match final render_gen")
check(s_async.stale_renders_dropped >= 1,
  "rapid async burst must discard stale intermediate replies (dropped=" .. tostring(s_async.stale_renders_dropped) .. ")")
local async_hdr = get_lines()[1]
check(async_hdr:find("T=" .. tostring(s_async.cursor_t), 1, true) ~= nil,
  "final async header must match exact final cursor_t: " .. async_hdr)

-- 8b. Synthesize a 3,000-signal (3 clusters x 10 lanes x 100 nets) VCD > eager_hierarchy_limit (500)
local big_vcd = vim.fn.tempname() .. "_soc3k.vcd"
local big_sv = vim.fn.tempname() .. "_lane05.sv"
do
  local parts = { "$timescale 1ns $end", "$scope module soc $end" }
  local code_num = 0
  local function mk_id()
    local n = code_num
    code_num = code_num + 1
    local chars = {}
    while true do
      table.insert(chars, string.char(33 + (n % 94)))
      n = math.floor(n / 94)
      if n == 0 then break end
      n = n - 1
    end
    return table.concat(chars)
  end
  local p_id_l05 = nil
  for c = 0, 2 do
    table.insert(parts, "$scope module cluster_" .. c .. " $end")
    for l = 0, 9 do
      table.insert(parts, string.format("$scope module lane_%02d $end", l))
      local pid = mk_id()
      if c == 1 and l == 5 then p_id_l05 = pid end
      table.insert(parts, "$var wire 64 " .. pid .. " price [63:0] $end")
      table.insert(parts, "$var wire 32 " .. mk_id() .. " qty [31:0] $end")
      table.insert(parts, "$var wire 1 " .. mk_id() .. " valid $end")
      for k = 0, 96 do
        table.insert(parts, string.format("$var wire 8 %s net_%02d [7:0] $end", mk_id(), k))
      end
      table.insert(parts, "$upscope $end")
    end
    table.insert(parts, "$upscope $end")
  end
  table.insert(parts, "$upscope $end")
  table.insert(parts, "$enddefinitions $end")
  table.insert(parts, "#0")
  table.insert(parts, "b00000000 " .. p_id_l05)
  table.insert(parts, "#10")
  table.insert(parts, "b00101010 " .. p_id_l05)
  write_file(big_vcd, table.concat(parts, "\n"))
end
write_file(big_sv, table.concat({
  "module lane_05 (",
  "    input logic [63:0] price,",
  "    input logic [31:0] qty,",
  "    input logic        valid",
  ");",
  "endmodule",
}, "\n"))

vim.api.nvim_set_current_win(sv_win)
vim.cmd("edit " .. vim.fn.fnameescape(big_sv))
local big_sv_buf = vim.api.nvim_get_current_buf()

check(ui.open(big_vcd), "lazy-open 3,000-signal SoC VCD")
check(ui.flush(2000), "lazy-open initial async render must finish")
local s_big = ui.get_session()
check(s_big.meta.num_signals == 3000, "3,000 signals reported in meta")
check(s_big.hierarchy_loaded == false, "hierarchy_loaded must be false when num_signals > eager_hierarchy_limit")
local loaded_in_lua = #vim.tbl_keys(s_big.by_id)
check(loaded_in_lua < 400,
  "lazy mode must NOT pull all 3,000 signals into Lua by_id (got " .. loaded_in_lua .. ")")

-- 8c. Scope Tree Picker + Daemon Fuzzy Search Picker
check(picker.open({ mode = "tree" }), "open Scope Tree picker on 3,000-signal chip")
local pst = picker.get_state()
check(pst ~= nil and #pst.rows >= 4, "auto-expanded soc container must show cluster_0..2 children")
check(pst.rows[1].kind == "scope" and pst.rows[1].scope == "soc", "row 1 must be pure container scope `soc`")
-- Expand cluster_1 (row 3 -> line 5)
vim.api.nvim_win_set_cursor(pst.win, { 5, 0 })
check(picker.expand_or_select(), "expand soc.cluster_1")
check(pst.expanded["soc.cluster_1"] == true, "soc.cluster_1 must be expanded")

-- Run fuzzy search directly inside picker (`cluster_2 lane_07 price` -> exact 1/1 match)
local hits = picker.run_search("cluster_2 lane_07 price", { sync = true })
check(hits ~= nil and #hits == 1 and hits[1].signal.full_name == "soc.cluster_2.lane_07.price",
  "daemon fuzzy search must pinpoint soc.cluster_2.lane_07.price")
vim.api.nvim_win_set_cursor(pst.win, { 3, 0 })
check(picker.toggle_watch_current(), "Space toggle-watch must add signal without closing picker")
check(picker.get_state() ~= nil, "Space toggle-watch must keep picker open")
ui.flush(2000)
local watched_l07 = false
for _, wid in ipairs(s_big.watched) do
  if s_big.by_id[wid] and s_big.by_id[wid].full_name == "soc.cluster_2.lane_07.price" then
    watched_l07 = true
  end
end
check(watched_l07, "soc.cluster_2.lane_07.price must now be in session.watched")
picker.close()

-- 8d. Lazy-Mode RTL linking + Lazy-Mode Reload preserving watched signals & radices
vim.b[big_sv_buf].vimwave_scope = "soc.cluster_1.lane_05"
ui.goto_time(10)
ui.flush(2000)
rtl.flush(2000)
local big_marks = get_rtl_extmarks(big_sv_buf)
check(big_marks[2] and big_marks[2].text:find("price=0x000000000000002A", 1, true) ~= nil,
  "lazy-mode RTL extmark on lane_05 must show full 64-bit price=0x000000000000002A at T=10: " .. tostring(big_marks[2] and big_marks[2].text))

check(ui.set_format("soc.cluster_2.lane_07.price", "udec"), "set udec format in lazy mode")
ui.flush(2000)
check(ui.reload(), "lazy-mode ui.reload() must succeed without pulling 3,000 signals")
ui.flush(2000)
local s_reloaded = ui.get_session()
check(s_reloaded.hierarchy_loaded == false, "reloaded 3,000-signal chip must stay lazy")
local reloaded_id = s_reloaded.by_name["soc.cluster_2.lane_07.price"] and s_reloaded.by_name["soc.cluster_2.lane_07.price"].id
check(reloaded_id ~= nil and s_reloaded.formats[reloaded_id] == "udec",
  "lazy reload must preserve watched signal and udec format by full_name")

-- 8e. Real Verilator 5 quant-FPGA dual-lane risk gate fixture (auto-loaded .surfer/mappings,
--     sibling-instance track label disambiguation, multi-instance RTL scope switching)
vimwave.setup({
  label_width = 28,
  val_width = 16,
  async_render = false,
  default_watched_count = 0,
  rtl = { live_extmarks = true, debounce_ms = 0 },
})
vim.api.nvim_set_current_win(sv_win)
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/fixtures/order_gate/risk_lane.sv"))
local gate_sv_buf = vim.api.nvim_get_current_buf()
check(ui.open(root .. "/fixtures/order_gate/order_gate.fst"), "open Verilator order_gate.fst")
local s_gate = ui.get_session()
check(s_gate.meta.timescale == "1ns", "order_gate.fst timescale must be 1ns, got " .. tostring(s_gate.meta.timescale))
local has_reject_map = vim.tbl_contains(s_gate.meta.translators or {}, "REJECT_CODE")
local has_state_map = vim.tbl_contains(s_gate.meta.translators or {}, "LANE_STATE")
check(has_reject_map and has_state_map, "order_gate .surfer/mappings must auto-load REJECT_CODE & LANE_STATE")

check(ui.watch_signal("TOP.order_gate_top.u_bid_lane.cur_pos"), "watch bid cur_pos")
check(ui.watch_signal("TOP.order_gate_top.u_ask_lane.cur_pos"), "watch ask cur_pos")
check(ui.set_format("TOP.order_gate_top.u_bid_lane.cur_pos", "udec"), "bid cur_pos udec")
check(ui.set_format("TOP.order_gate_top.u_ask_lane.cur_pos", "udec"), "ask cur_pos udec")
ui.goto_time(75)
local gate_lines = get_lines()
assert_tracks_aligned(gate_lines, 4)
local saw_bid_lbl, saw_ask_lbl = false, false
for i = 4, #gate_lines do
  if gate_lines[i]:find("u_bid_lane.cur_pos", 1, true) then saw_bid_lbl = true end
  if gate_lines[i]:find("u_ask_lane.cur_pos", 1, true) then saw_ask_lbl = true end
end
check(saw_bid_lbl and saw_ask_lbl, "sibling instances must auto-disambiguate labels (u_bid_lane.cur_pos vs u_ask_lane.cur_pos)")

vim.api.nvim_win_call(sv_win, function()
  vim.api.nvim_win_set_cursor(sv_win, { 19, 0 })
  vim.cmd("normal! zz")
end)

check(vimwave.set_scope("TOP.order_gate_top.u_bid_lane", gate_sv_buf), "bind bid lane scope")
local m_bid = get_rtl_extmarks(gate_sv_buf)
check(m_bid[19] and m_bid[19].text:find("s_ready=1", 1, true) ~= nil,
  "bid lane must not be stalled at T=75: " .. tostring(m_bid[19] and m_bid[19].text))

check(vimwave.set_scope("TOP.order_gate_top.u_ask_lane", gate_sv_buf), "bind ask lane scope")
local m_ask = get_rtl_extmarks(gate_sv_buf)
check(m_ask[19] and m_ask[19].text:find("s_ready=0", 1, true) ~= nil,
  "ask lane must show backpressure s_ready=0 at T=75: " .. tostring(m_ask[19] and m_ask[19].text))

-- 8f. Width-aware `r` cycling, `fmt=` header readout, quant `q8.8` / `be_hex`,
--     native cursor-row sync, and two-pane live prompt buffer filtering
check(ui.watch_signal("TOP.order_gate_top.u_bid_lane.m_reject_code"), "watch 3-bit m_reject_code")
ui.select_signal("TOP.order_gate_top.u_bid_lane.cur_pos")
-- Cycling `r` on 16-bit cur_pos must NEVER land on 2-bit LANE_STATE or 3-bit REJECT_CODE
for _ = 1, 8 do
  ui.cycle_radix()
  local hdr_cur = get_lines()[1]
  check(hdr_cur:find("fmt=LANE_STATE", 1, true) == nil, "16-bit cur_pos must never cycle to 2-bit LANE_STATE: " .. hdr_cur)
  check(hdr_cur:find("fmt=REJECT_CODE", 1, true) == nil, "16-bit cur_pos must never cycle to 3-bit REJECT_CODE: " .. hdr_cur)
end
-- Apply quant fixed-point q8.8 directly via pick_format(explicit) and verify header badge
check(ui.pick_format("q8.8"), "apply q8.8 fixed-point format")
check(get_lines()[1]:find("fmt=q8.8", 1, true) ~= nil, "header must show fmt=q8.8: " .. get_lines()[1])

-- Cycling `r` on 3-bit m_reject_code MUST reach REJECT_CODE (and never 2-bit LANE_STATE)
ui.select_signal("TOP.order_gate_top.u_bid_lane.m_reject_code")
local reached_reject = false
for _ = 1, 6 do
  ui.cycle_radix()
  local h = get_lines()[1]
  check(h:find("fmt=LANE_STATE", 1, true) == nil, "3-bit m_reject_code must never cycle to 2-bit LANE_STATE: " .. h)
  if h:find("fmt=REJECT_CODE", 1, true) then
    reached_reject = true
  end
end
check(reached_reject, "3-bit m_reject_code must reach REJECT_CODE via width-filtered `r`")

-- Verify two-pane live prompt buffer reflects typed text and filters results cleanly
check(picker.open({ mode = "search", query = "", sync = true, no_insert = true }), "open two-pane live search picker")
local pst2 = picker.get_state()
check(pst2 ~= nil and vim.api.nvim_buf_is_valid(pst2.prompt_buf) and vim.api.nvim_win_is_valid(pst2.prompt_win),
  "two-pane picker must create visible prompt float above results")
picker.run_search("bid rjct", { sync = true })
local ptext = vim.api.nvim_buf_get_lines(pst2.prompt_buf, 0, 1, false)[1]
check(ptext == "bid rjct", "prompt buffer must mirror active query, got " .. tostring(ptext))
check(#pst2.rows >= 1 and pst2.rows[1].signal.full_name:find("reject_code", 1, true) ~= nil,
  "live fuzzy search must show matching reject_code results immediately")
picker.close()

-- 11. Unified :Wave command + wave/find + workspace save/load + .gtkw import
vim.cmd("Wave goto 0")
check(ui.get_session().cursor_t == 0, ":Wave goto 0 must move cursor to 0")
vim.cmd("Wave find u_bid_lane.s_valid == 1 && u_bid_lane.s_ready == 1")
local t_match1 = ui.get_session().cursor_t
check(t_match1 > 0, ":Wave find handshake must advance cursor_t > 0, got " .. tostring(t_match1))
check(ui.find(nil, "next"), "ui.find(nil, 'next') must repeat last expression")
local t_match2 = ui.get_session().cursor_t
check(t_match2 > t_match1, "repeat find next must advance past t_match1")
check(ui.find(nil, "prev"), "ui.find(nil, 'prev') must jump back")
check(ui.get_session().cursor_t == t_match1, "repeat find prev must land back on t_match1")

-- Save & load workspace (.vimwave.json)
local ws_path = vim.fn.tempname() .. ".vimwave.json"
vim.cmd("Wave save " .. ws_path)
check(vim.fn.filereadable(ws_path) == 1, ":Wave save must write workspace file")
ui.goto_time(0)
vim.cmd("Wave load " .. ws_path)
check(ui.get_session().cursor_t == t_match1, ":Wave load must restore saved cursor_t")

-- Import GTKWave .gtkw savefile (signals + @24 udec radix flag)
local gtkw_path = vim.fn.tempname() .. ".gtkw"
vim.fn.writefile({
  "[*] GTKWave Analyzer v3.3.118",
  "[dumpfile] \"order_gate.fst\"",
  "@28",
  "TOP.order_gate_top.u_bid_lane.clk",
  "@24",
  "TOP.order_gate_top.u_bid_lane.cur_pos[15:0]",
  "-",
  "@22",
  "TOP.order_gate_top.u_bid_lane.m_reject_code[2:0]",
}, gtkw_path)
vim.cmd("Wave gtkw " .. gtkw_path)
local s_gtkw = ui.get_session()
check(#s_gtkw.watched == 3, ":Wave gtkw must import 3 signals, got " .. tostring(#s_gtkw.watched))
local cur_pos_id = s_gtkw.watched[2]
check(s_gtkw.formats[cur_pos_id] == "udec", ":Wave gtkw @24 must map cur_pos to udec format")
local rej_id = s_gtkw.watched[3]
check(s_gtkw.formats[rej_id] == "hex", ":Wave gtkw @22 must map m_reject_code to hex format")

-- Waveform-buffer inspect card (`i`) and yank (`y`)
ui.select_signal(2)
local icard = ui.inspect_selected()
check(icard ~= nil and icard.signal.id == cur_pos_id, "inspect_selected must open card for selected track")
check(icard.lines[1]:find("cur_pos", 1, true) ~= nil, "inspect card header must contain signal name")
local yanked = ui.yank_selected()
check(type(yanked) == "string" and #yanked > 0 and vim.fn.getreg('"') == yanked, "yank_selected must populate register")

check(ui.open(root .. "/fixtures/uart_tx/uart_tx.fst"), "open UART for decode")
vim.cmd("Wave decode uart TOP.tx_out 125000000000")
vim.cmd("normal ]t")
local decoded = get_lines()
check(ui.get_session().cursor_t == 15 and decoded[4]:find("UART  4A", 1, true), "decode row must show first byte")
check(decoded[2]:find("faults", 1, true) and get_lines()[1]:find("T=15", 1, true), "decode header must show counts")
check(ui.get_session().header_lines == 4 and get_lines()[3]:find("^%s+──"), "decode row must shift signal rows")
ui.save_workspace(ws_path)
vim.cmd("Wave decode off")
check(ui.load_workspace(ws_path) and ui.get_session().decoder[1] == "uart", "workspace restores decoder")
-- Same byte sequence in two independent simulations with different tick counts.
local ref_path = vim.fn.tempname() .. " uart.vcd"
vim.fn.writefile(vim.fn.readfile(root .. "/fixtures/uart_tx/uart_tx_iverilog.vcd"), ref_path)
local compare = "Wave compare " .. vim.fn.fnameescape(ref_path) .. " uart tb_uart_tx.tx_out 125000000"
vim.cmd(compare)
check(get_lines()[3]:find("MATCH", 1, true) and ui.get_session().comparison.matched == 2, "match across timescales")
vim.cmd(compare .. " --from 2:1 --count 1")
local diff = get_lines()
check(diff[3]:find("VALUE DIFF", 1, true) and diff[4]:find("[53]", 1, true) and diff[5]:find("[4A]", 1, true), "compare both values")
check(ui.get_session().cursor_t == 15 and ui.get_session().header_lines == 7, "jump to first difference")
vim.cmd("normal ]t")
check(ui.get_session().cursor_t == 105, "transaction navigation survives comparison")
vim.cmd("normal ]d")
check(ui.get_session().cursor_t == 15, "refocus observed divergence")
check(ui.reload() and ui.get_session().comparison == nil, "invalidate stale result on reload")
vim.cmd("Wave compare")
check(get_lines()[3]:find("VALUE DIFF", 1, true), "rerun comparison")
vim.cmd("Wave compare off")
check(ui.get_session().header_lines == 4 and ui.get_session().decoder[1] == "uart", "clear comparison only")
os.remove(ref_path)
pcall(vim.cmd, "Wave decode i2c TOP.tx_out TOP.tx_out")
check(ui.get_session().decoder == nil, "rejected decoder must clear")

os.remove(ws_path)
os.remove(gtkw_path)
os.remove(big_vcd)
os.remove(big_sv)
os.remove(multi_vcd)
os.remove(multi_sv)
os.remove(tmp_vcd)
ui.close()
rpc.stop()
print(string.format("PASS: all %d headless Neovim UI assertions passed", passed))
