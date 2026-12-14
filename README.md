# vimwave

A Neovim waveform viewer for sigrok logic captures and VCD, FST, and GHW simulation dumps, backed by a Rust daemon on [`wellen`](https://github.com/ekiwi/wellen).

It is built for the tight edit → simulate → inspect loop inside a terminal (including over SSH/tmux), where switching to GTKWave or Surfer to check 5–15 signals is unnecessary overhead. It does not try to replace a full GUI viewer for 200-signal exploration or analog plots.

## What it does

- **Split waveform view inside Neovim:** Unicode 1-bit and bus tracks with 4/9-state logic (`X`, `Z`, `U`, `W`, `-`), arbitrary-width buses, glitch/multi-transition column indicators, escaped gate-level names, and `real`/`string`/`event` signals.
- **Navigation and search in time:** Edge jumps (`w`/`b`/`W`/`B`/`e`/`E`), timestamp jumps (`0`/`$`/`g`), measurement marker with `Δt`/frequency/clock-cycle count (`m`, `c`), and multi-signal condition search (`?`, `n`/`N`, e.g. `valid == 1 && ready == 1`, `reject_code == ERR_COLLAR`, `has_x(data)`).
- **Live RTL buffer annotations:** Scrubbing time `T` updates inline extmarks on open `.sv`/`.v` buffers (`<leader>wa` watch under cursor, `<leader>wi` hover card, `<leader>ws` switch instance scope, `gd` jump to declaration).
- **Translators and formats:** `hex`, `bin`, `udec`, `sdec`, `be_hex`, `ascii`, exact fixed-point (`q<I>.<F>`, `uq<I>.<F>`), and Surfer `.surfer/mappings/*.map` files.
- **Workflow persistence:** Saves/loads per-dump workspaces (`.vimwave.json`), imports GTKWave `.gtkw` signal lists and radix flags, and auto-reloads on file changes while remapping watched signals by full hierarchical name.

## Requirements

- Neovim 0.10+ (zero external Lua dependencies)
- Rust toolchain (`cargo`)
- Optional, for regenerating test fixtures: Verilator 5+, Icarus Verilog

## Install

Build the daemon:

```bash
cargo build --release
```

Add the plugin (e.g. `lazy.nvim`):

```lua
{
  "echo483/VimWave",
  build = "cargo build --release",
  config = function()
    require("vimwave").setup({
      split_cmd = "botright 16split",
      auto_reload = true,
      auto_load_workspace = true,
      default_watched_count = 12,
    })
  end,
}
```

Try it on the included Verilator fixture:

```bash
make fixtures build
nvim --cmd "set rtp+=." fixtures/order_gate/risk_lane.sv \
  -c "Wave open fixtures/order_gate/order_gate.fst"
```

## Inspect a logic capture

Open a sigrok or PulseView digital session directly with `:Wave open capture.sr`.
No conversion, Python, or sigrok installation is needed for viewing. To try it without hardware:

```sh
sigrok-cli -d demo --config samplerate=1M --channels D0,D3 --samples 1024 -o demo.sr
nvim --cmd "set rtp+=." -c "Wave open demo.sr"
```

For SPI, select SCK with `j`/`k` and press `c` to count rising edges. Select active-low CS, then press `e` (fall), `m` (mark), `W` (rise), `zm` (fit interval). Read Δt and the clock count in the header. `zf` restores the full capture. The same marker zoom works on RTL dumps.

- `T` and `g` use zero-based sample indices. The ruler shows the start time and relative offsets. Physical time is computed from the sample rate, not a rounded nanosecond period.
- `V` is the level at the cursor. `edges` counts both polarities across the visible window, excluding its left endpoint. `▒` means multiple transitions in one column, not necessarily a glitch.
- Scope: one device, sigrok v2 numbered logic chunks, up to 64 digital probes, 1 GiB uncompressed logic and 32 million level updates including initial states. Analog data and protocol annotations are not imported. For other analyzers, export VCD.

## Decode SPI, I2C and UART

Add a transaction row above the waveform tracks:

```vim
:Wave decode spi D0 D1 D3 D2 3
:Wave decode i2c scl sda
:Wave decode uart TOP.tx_out 115200
:Wave decode off
```

`]t`/`[t` jump between decoded events. `]x`/`[x` jump between faults (`!n/8`, `!stop`, `!SCL`, `!cut`). Tab completion lists one-bit signals. Overview columns show `xN` when several bytes start together. Unknown bits remain `??` instead of being guessed. The decoder runs on settled signal changes and is cached in the daemon. A workspace save preserves its arguments.

This is for bus-level checks while editing RTL or reviewing a capture. It is not a full protocol analyzer: SPI is 8-bit MSB-first with active-low CS, UART is 8N1 LSB-first without parity, and I2C reports addresses, data, ACK/NACK and START/STOP. Use sigrok's decoder stack for long protocol chains.

SPI pin order: `CLK MOSI CS [MISO] [mode]`, with mode 0 by default. `A2/02` means MOSI `A2`, MISO `02`. An observed CS assertion establishes byte phase. UART uses the file timescale or sample rate. One decoder is active at a time (500,000 events maximum). Faults describe the sampled trace, not necessarily the physical bus.

## Compare measured traffic with simulation

Open the **observed** trace and decode it normally. `:Wave compare` reads a separate **expected** trace without replacing the active waveform. Run `make fixtures build` first to generate the included one-burst SystemVerilog reference. Example for a mode-3 IMU read (D0 clock, D1 MOSI, D3 active-low select):

```vim
:Wave open capture.sr
:Wave decode spi D0 D1 D3 3
:Wave compare fixtures/compare/burst.vcd spi sck mosi cs_n 3 --count 13
```

The reference sends `A2` then twelve `00` bytes. This checks MOSI and CS grouping, **not** changing sensor replies. To check both directions, specify MISO on both sides. To generate multiple bursts, run e.g. `vvp fixtures/compare/burst.vvp +frames=201 +vcd=fixtures/compare/dma.vcd` and compare to that file without `--count`. The frame count is a test input, not a rate measurement.

- Syntax: `:Wave compare <path> [reference decoder and pins] [--from E:O] [--count N]`. Omit the decoder to reuse the active mapping. Use the same protocol and data-line count. File paths accept escaped spaces.
- By default compare from event 1 to EOF on **both** sides. `--from 1:14` starts the reference at event 1 and the observed stream at 14. `--count 13` requires exactly 13 comparisons and ignores later events. There is no automatic skipping or resynchronization. Pick corresponding anchors yourself if the trigger missed initial traffic.
- Comparison uses event order, not time equality. SPI checks byte values and CS grouping, I²C includes START/restart/STOP, address, direction and ACK/NACK, UART checks 8N1 bytes. Each I²C control token counts as an event. Missing or extra tails, decoder faults, and empty streams cannot pass. Only decoded traffic is covered; idle time, ignored preambles, unsampled glitches and setup/hold are outside this check.
- On a difference, the view focuses the observed event (EOF if missing). Brackets mark the failing pair; adjacent labels give context. Each side shows its own tick range and scale. `]d` returns to that evidence or the last verified event on success. `]t` and `[t` still navigate the observed trace.
- The result is a snapshot. Run `:Wave compare` again to reread the reference; `:Wave compare off` clears just the comparison. Reloading the active file clears the verdict. Changing decoder or workspace also clears the reference mapping.

### Run the programmable pin example

From the repo root, `make test-sequencer` runs [the SystemVerilog example](fixtures/sequencer/README.md) through Icarus, generic Yosys synthesis and Icarus again, then checks both dumps in headless Neovim. Requires `uvx` to fetch YoWASP, or use `make test-sequencer YOSYS=yosys`. This is zero-delay functional simulation, not timing signoff.

```vim
:Wave open fixtures/sequencer/gates.vcd
:Wave decode spi tb.spi_sclk tb.spi_mosi tb.spi_cs_n 0
```

Press `]t` to inspect `9A` and again for `51`. For a real four-probe mode-3 capture with the mapping above, compare both byte streams against libsigrokdecode using `python3 -B tests/compare_spi.py capture.sr` (requires `sigrok-cli`).

## Commands

Everything lives under `:Wave <subcommand>` with tab completion. Passing a waveform path directly (`:Wave sim.fst`) is shorthand for `:Wave open`.

| Command | Action |
| --- | --- |
| `:Wave open <file>` | Open a `.sr`, `.vcd`, `.fst`, or `.ghw` file |
| `:Wave close` | Close the waveform split |
| `:Wave reload` | Reload from disk (remaps watched signals by full name) |
| `:Wave goto <time>` | Jump cursor to timestamp |
| `:Wave compare <file> [decoder…]` | Locate the first transaction difference against a reference |
| `:Wave decode <protocol> <signals>` | Decode SPI, I2C, or UART transactions |
| `:Wave find <expr>` | Find next timestamp matching condition (`a==1 && b!=0`, `has_x(s)`, `has_z(s)`) |
| `:Wave format [fmt]` | Set or pick format for selected signal (`hex`, `udec`, `sdec`, `be_hex`, `q16.16`, `.map`) |
| `:Wave pick` | Open hierarchical scope tree picker |
| `:Wave search [query]` | Open daemon-side fuzzy signal search |
| `:Wave map <path>` | Load a Surfer `.map` file or directory |
| `:Wave watch` | Add RTL signal under cursor to waveform split |
| `:Wave inspect` | Show floating value/radix card for signal under cursor |
| `:Wave scope [scope]` | Bind or switch instance scope for current RTL buffer |
| `:Wave annotate [on\|off\|toggle\|clear]` | Control live RTL inline extmarks |
| `:Wave save [path]` | Save watched signals, formats, clock, and viewport (`.vimwave.json`) |
| `:Wave load [path]` | Load saved workspace |
| `:Wave gtkw <file.gtkw>` | Import signals and radices from a GTKWave `.gtkw` savefile |

## Keybindings (waveform buffer)

| Key | Action |
| --- | --- |
| `h` / `l` | Step cursor left / right |
| `H` / `L` | Pan viewport left / right |
| `+` / `=` / `-` / `zf` | Zoom in / out / fit full range |
| `]t` / `[t`, `]x` / `[x` | Next/previous decoded event or decode fault |
| `zm` | Fit marker and cursor with context on both sides |
| `0` / `$` / `g` | Jump to start / end / timestamp |
| `w` / `b` | Next / previous edge (selected signal) |
| `W` / `B` / `e` / `E` | Next / prev rising, next / prev falling edge |
| `?` / `n` / `N` | Condition search in time / next / previous match |
| `j` / `k` / `J` / `K` | Select / reorder signal |
| `m` / `c` | Toggle measurement marker / pin reference clock |
| `r` / `f` | Cycle compatible format / format picker |
| `a` / `/` / `d` | Scope tree / fuzzy signal search / remove signal |
| `i` / `y` | Full-width multi-radix inspect card / yank value at `T` |
| `gd` / `s` | Jump to RTL declaration / toggle RTL extmarks |
| `R` / `q` | Reload / close |

All keymaps can be overridden or disabled (`false`) in `setup({ keymaps = ... })`.

## Architecture

```text
Neovim (Lua) ── NDJSON JSON-RPC 2.0 over stdio ──> vimwave-daemon (Rust, wellen)
```

The daemon streams packed sigrok samples into a sparse wellen index on open. Both paths load individual signals on demand. The engine buckets transitions server-side into display columns, and uses binary search over `wellen`'s `time_indices()` for edge jumps, clock counting, and k-way event-merge condition search. See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for protocol details and invariants.

## Benchmarks

Reproducible via `make bench` (release build, Linux x86_64, medians across repeated steady-state calls):

| Workload | Operation | Median Latency |
| --- | --- | --- |
| 100k-cycle / 200k-step VCD | `wave/open` | 4.95 ms |
| 100k-cycle / 200k-step VCD | `wave/query_window` (4 tracks × 120 cols) | 0.352 ms |
| 100k-cycle / 200k-step VCD | `wave/measure` (100k rising edges) | 1.27 ms |
| 100k-cycle / 200k-step VCD | `wave/edge` (midpoint rising edge) | 0.2 µs |
| 100k-cycle / 200k-step VCD | `wave/find` (`clk==1 && valid==1`) | 1.5 µs |
| 50k-signal / 506-scope SoC | `wave/open` (header + index) | 43.92 ms |
| 50k-signal / 506-scope SoC | `wave/scopes` (child list) | 0.010 ms |
| 50k-signal / 506-scope SoC | `wave/search_signals` (top-25 fuzzy) | 5.04 ms |

For your own sigrok recordings, run `python3 -B tests/bench_capture.py capture.sr` after `make build`. It measures 11 warm round trips per operation including stdio and Python JSON overhead, excluding Neovim redraw. On a 24 MS/s, four-probe SPI capture (24 million samples, 44,492 indexed timestamps), median open was 31.90 ms and a 120-column query took 0.696 ms on the development host. Dense inputs cost more; this is not a worst-case bound.

## Tests

```bash
make test
```

Runs the Rust suite, the stdio JSON-RPC and protocol harnesses, and headless Neovim UI tests. The protocol tests include SPI modes 0–3 with data intentionally wrong on the non-sampling edge, partial bytes, repeated I2C START, UART stop-bit faults, and UART parity between Verilator FST and Icarus VCD fixtures.

## License

MIT — see [`LICENSE`](LICENSE).
