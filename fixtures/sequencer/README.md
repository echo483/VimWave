# sequencer: programmable pin sequencer fixture

A small synthesizable SystemVerilog core (`pinseq.sv`) that replays timed pin
words from a 128 x 16 program RAM. It has no SPI, I2C or UART logic: the
testbench compiles each transfer into pin words, loads them, and runs them.
One program produces SPI, then I2C, then UART traffic on six pins.

This is a verification fixture for VimWave's protocol decoders, not a
general-purpose IP block.

## Run

```sh
make            # rtl.vcd, gates.v, gates.vcd, then compare the two VCDs
make YOSYS=yosys            # use a yosys on PATH instead of uvx/yowasp
make clean
```

Needs `iverilog`/`vvp` (tested with Icarus 12.0), `python3`, and Yosys
(default `uvx --from yowasp-yosys yowasp-yosys`, tested with 0.71).

| Step | Command | Output |
|---|---|---|
| RTL sim | `iverilog -g2012 -Wall -o rtl.vvp tb_pinseq.sv pinseq.sv; vvp -n rtl.vvp +vcd=rtl.vcd` | `rtl.vcd`, `PASS rtl.vcd` |
| Synthesis | `read_verilog -sv pinseq.sv; synth -top pinseq; opt_clean -purge; write_verilog -noattr gates.v` | `gates.v`, generic `$_DFF*`/`$_MUX_`/logic cells (about 5.4k cells; 2048 flops are the RAM) |
| Gate sim | `iverilog -g2012 -o gates.vvp tb_pinseq.sv gates.v; vvp -n gates.vvp +vcd=gates.vcd` | `gates.vcd`, `PASS gates.vcd` |
| Compare | `python3 vcdcmp.py rtl.vcd gates.vcd` | `OK: timescale 1ps, 12 signals, ...` |

The testbench is listed first so its `` `timescale 1ns/1ps `` also applies to
`gates.v`. Both VCDs have `$timescale 1ps` and the same 12 signals under scope
`tb`. `vcdcmp.py` checks that the timescale, names and widths match, and that
every signal has the same settled value at every timestamp. It ignores the
order of delta cycles inside a timestep, which differs between RTL and gates.
Generated files are ignored by git.

## Signals (`tb` scope, both VCDs)

| Signal | Width | Meaning |
|---|---|---|
| `tb.clk` | 1 | 10 MHz sequencer clock (100 ns) |
| `tb.rst_n` | 1 | active-low reset |
| `tb.start` | 1 | one-cycle run pulse |
| `tb.busy` | 1 | high while the program runs |
| `tb.pc` | 7 | current program word index |
| `tb.pins` | 6 | `{uart_tx, i2c_sda, i2c_scl, spi_mosi, spi_sclk, spi_cs_n}` |
| `tb.spi_cs_n` | 1 | `pins[0]`, idle 1 |
| `tb.spi_sclk` | 1 | `pins[1]`, idle 0 |
| `tb.spi_mosi` | 1 | `pins[2]`, idle 0 |
| `tb.i2c_scl` | 1 | `pins[3]`, idle 1 |
| `tb.i2c_sda` | 1 | `pins[4]`, idle 1 |
| `tb.uart_tx` | 1 | `pins[5]`, idle 1 |

Idle `pins` = `6'b111001`.

## Expected traffic

| Protocol | Format | Rate | Bytes on the wire | Window (RTL & gates) |
|---|---|---|---|---|
| SPI | mode 0 (CPOL 0, CPHA 0), 8-bit, MSB first, one CS_n-low frame, MOSI only | SCLK 1 MHz | `9A 51` | CS_n low 12.75 µs to 29.75 µs |
| I2C | 7-bit address write, one data byte, ACK after every byte | SCL 100 kHz | `90 2E` (address `0x48`, W; data `0x2E`) | START 30.75 µs, STOP 218.25 µs |
| UART | 8N1, LSB first, idle high | 1,000,000 baud (10 clocks per bit) | `4B 0A` (`"K\n"`) | first start bit 223.25 µs, line idle from 242.25 µs |

The simulation ends at 244.75 µs. The program is 115 words.

The sequencer only drives pins, so the I2C ACK bits are driven low by the
program. This is an ideal push-pull bus with no slave and no open-drain
modelling. SDA changes only while SCL is low, except at START and STOP.

## Program word

```
[15] last   [14:9] pins   [8:0] hold   -> drive pins for hold+1 clocks
```

The testbench's `emit`, `spi_byte`, `i2c_byte` and `uart_byte` tasks are the
compiler. Separate monitors in the testbench decode the pins and compare the
results with the expected bytes. The SPI monitor samples on SCLK rise and
checks that SCLK is low at both CS edges. The I2C monitor detects START/STOP,
counts 9 bits per byte and requires each ACK to be 0. The UART monitor
samples mid-bit and checks the stop bit. Any failure ends the run with
`$fatal`.

## Exercise

Add a second SPI frame in **mode 3** (CPOL 1, CPHA 1) without touching
`pinseq.sv`. Write a `spi_byte_m3` task in which SCLK idles high and MOSI
changes on the falling edge, then emit it after the mode 0 frame. The current
SPI monitor checks that SCLK is low at CS edges, so it should flag the new
frame. Update the monitor, then confirm that `make` still passes on gates.
The extra frame takes the program past 128 words, so `emit` stops with
`$fatal`. Raise `AW` and the testbench's address width to fit it.
The point: the protocol lives entirely in the program, not in the hardware.
