-- Independent pin contract in picoseconds. Do not derive expectations from the program.
vim.cmd("runtime plugin/vimwave.lua")
local ui = require("vimwave.ui")
require("vimwave").setup({ auto_reload = false, auto_load_workspace = false })
local cases = {
  { "spi tb.spi_sclk tb.spi_mosi tb.spi_cs_n 0", {
    { "9A", 13750000, 20750000 }, { "51", 21750000, 28750000 },
  } },
  { "i2c tb.i2c_scl tb.i2c_sda", {
    { "S", 30750000, 30750000 }, { "48W ACK", 35750000, 115750000 },
    { "2E ACK", 125750000, 205750000 }, { "P", 218250000, 218250000 },
  } },
  { "uart tb.uart_tx 1000000", {
    { "4B", 223250000, 232750000 }, { "0A", 233250000, 242750000 },
  } },
}
for _, stage in ipairs({ "rtl", "gates" }) do
  assert(ui.open("fixtures/sequencer/" .. stage .. ".vcd"))
  local s = ui.get_session()
  for _, case in ipairs(cases) do
    ui.zoom_full()
    ui.goto_time(0)
    vim.cmd("Wave decode " .. case[1])
    assert(ui.flush() and s.decoded and s.decoded.errors == 0)
    assert(s.decoded.total == #case[2])
    for _, expected in ipairs(case[2]) do
      vim.cmd("normal ]t")
      assert(ui.flush())
      local e = assert(s.decoded.current)
      assert(e.label == expected[1] and e.start == expected[2] and e["end"] == expected[3], vim.inspect(e))
      local row = vim.api.nvim_buf_get_lines(s.buf, 3, 4, false)[1]
      assert(row:find(e.label, 1, true), row)
    end
    if stage == "gates" then
      vim.cmd("Wave compare fixtures/sequencer/rtl.vcd")
      assert(ui.flush() and s.comparison.status == "match" and s.comparison.matched == #case[2])
      vim.cmd("Wave compare off")
    end
    print("PASS " .. stage .. " " .. case[1])
  end
end
ui.close()
require("vimwave.rpc").stop()
