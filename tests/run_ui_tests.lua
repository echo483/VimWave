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
vimwave.setup({ label_width = 20, val_width = 14 })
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
  if uart_lines[i]:find("@clk", 1, true) then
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

-- Switch via :VimwaveScope top.u1 -> extmarks immediately update to u1's value (0xAA)
vim.api.nvim_set_current_win(sv_win)
vim.cmd("VimwaveScope top.u1")
check(vim.b[cnt_buf].vimwave_scope == "top.u1", ":VimwaveScope must set vim.b[buf].vimwave_scope")
local m_u1 = get_rtl_extmarks(cnt_buf)
check(m_u1[2] and m_u1[2].text:find("cnt=0xAA", 1, true) ~= nil,
  "after :VimwaveScope top.u1, extmark must update to cnt=0xAA, got: " .. tostring(m_u1[2] and m_u1[2].text))

-- 7h. Debouncing & observability measurement under rapid scrubbing
vimwave.setup({
  label_width = 20,
  val_width = 14,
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

os.remove(multi_vcd)
os.remove(multi_sv)
os.remove(tmp_vcd)
ui.close()
rpc.stop()
print(string.format("PASS: all %d headless Neovim UI assertions passed", passed))
