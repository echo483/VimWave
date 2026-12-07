-- Comprehensive headless Neovim UI test suite for vimwave.
-- Run via: nvim --headless --clean -u NONE --cmd "set rtp+=." -l tests/run_ui_tests.lua

local root = vim.fn.getcwd()
local vimwave = require("vimwave")
local ui = require("vimwave.ui")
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

os.remove(tmp_vcd)
ui.close()
rpc.stop()
print(string.format("PASS: all %d headless Neovim UI assertions passed", passed))
