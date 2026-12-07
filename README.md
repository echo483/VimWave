# vimwave

**Native Neovim waveform viewer and RTL debugging frontend for FPGA & ASIC workflows.**

`vimwave` puts the tight **edit → simulate → inspect** loop *inside* Neovim — including over SSH/tmux on headless build servers — backed by a Rust daemon built on [`wellen`](https://github.com/ekiwi/wellen) (the same waveform engine powering [Surfer](https://surfer-project.org/)).

- **Vim motions over time:** `w`/`b` jump to next/previous signal edges, `W`/`B`/`e`/`E` jump to rising/falling edges, `0`/`$`/`g` navigate timestamps, `m` drops a measurement marker with live `Δt`, frequency, and reference-clock cycle counts.
- **Hardware-grade format fidelity:** 4/9-state logic (`X`/`Z`/`U`/`W`/`-`), arbitrary-width buses (no `u64` truncation), escaped gate-level identifiers (`\gl_net.cell[0]`), `real`/`string`/`event` signals, settled delta-cycle semantics, and glitch-aware zoomed-out rendering (`▒`).
- **Surfer-compatible translators:** Ports Surfer's `ValueKind` taxonomy and `.surfer/mappings/*.map` translator syntax verbatim — existing mapping files work without modification.
- **Fast, safe, zero-dependency Lua frontend:** Lazy per-signal loading, monotonic binary-searched LOD queries with exact `u128` column math, O(1) zero-allocation clock-cycle counting, bounded RPC framing, and panic-isolated reloads.

## Benchmarks (100,000-cycle / 200,000-timestep synthetic order-book VCD, release build)

| Operation | Measured Latency |
| --- | --- |
| `wave/open` (header + time table) | ~4.2 ms |
| `wave/query_window` (4 tracks × 120 cols LOD) | ~0.33 ms |
| `wave/measure` (100,000 rising clock cycles) | ~1.27 ms |
| `wave/edge` (midpoint rising-edge jump) | ~1 µs |

## Requirements

- **Neovim 0.10+** (tested on 0.12)
- **Rust toolchain** (`cargo`) to build `vimwave-daemon`
- *Optional (for regenerating fixtures):* Verilator 5+, Icarus Verilog (`iverilog`/`vvp`)

## Installation

Build the Rust daemon once:

```bash
cargo build --release
```

Then add `vimwave` to your Neovim plugin manager (zero external Lua dependencies):

```lua
-- lazy.nvim
{
  "echo483/VimWave",
  build = "cargo build --release",
  config = function()
    require("vimwave").setup({
      -- All options are optional; defaults shown:
      split_cmd = "botright 16split", -- or "tabnew", "vsplit", etc.
      label_width = 20,
      val_width = 14,
      default_watched_count = 12,     -- set 0 for huge SoC dumps
      clock_patterns = { "^clk$", "^clock$", "^i_clk$", "^aclk$", "^ap_clk$", "^sys_clk$" },
      mapping_dirs = {},
      rpc_timeout_ms = 5000,
    })
  end,
}
```

Or try it directly from a checkout:

```bash
make fixtures build
nvim --cmd "set rtp+=." -c "VimwaveOpen fixtures/uart_tx/uart_tx.fst"
```

## Architecture

```text
Neovim (Lua, zero deps) ── NDJSON JSON-RPC 2.0 over stdio ──> vimwave-daemon (Rust, wellen)
```

The daemon parses VCD / FST / GHW lazily, buckets transitions server-side into display columns (LOD), and answers exact `value_at(T)`, edge jumps, and `Δt`/clock-cycle measurements. On `R` (reload), watched signals, radices, and pinned clocks remap by full hierarchical signal name so adding/removing wires in RTL never corrupts your view.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the full system spec, edge-case matrix, RPC protocol, and M2/M3 roadmap.

## Keybindings

| Key | Action |
| --- | --- |
| `h` / `l` | Step cursor left / right |
| `H` / `L` | Pan window left / right |
| `+` / `=` / `-` / `zf` | Zoom in / out / fit full range |
| `0` / `$` / `g` | Jump to start / end / exact timestamp |
| `w` / `b` | Next / previous edge (selected signal) |
| `W` / `B` / `e` / `E` | Next / prev rising, next / prev falling edge |
| `j` / `k` | Select next / previous signal |
| `J` / `K` | Reorder selected signal down / up |
| `m` | Toggle measurement marker (`Δt`, frequency, clock cycles) |
| `c` | Pin / unpin selected signal as reference clock |
| `r` | Cycle radix / Surfer mapping translator |
| `a` / `d` | Add signal / remove selected signal |
| `R` | Reload waveform from disk (remaps by full name) |
| `q` | Close waveform split |

Every keymap is overridable or disableable (`keymaps = { ... = false }`) via `setup()`.

## Commands

- `:VimwaveOpen <file.vcd|.fst|.ghw>`
- `:VimwaveClose`
- `:VimwaveReload`
- `:VimwaveGoto <timestamp>`
- `:VimwaveLoadMap <file.map | dir>`

## Testing

```bash
make test
```

Runs:
1. **Rust unit + safety + 100k-cycle stress suite** (`cargo test --release`): Verilator FST vs Icarus VCD cross-simulator parity, 4-state/128-bit/GL-identifier/Real/glitch edge cases, settled delta cycles, `u64::MAX` & OOM boundary checks, 256-bit & 4-state `.map` parsing, and 100k-cycle perf verification.
2. **Stdio JSON-RPC 2.0 robustness suite** (`tests/test_daemon_rpc.py`): malformed JSON, wrong protocol version, oversized widths, invalid params, session preservation on failed open.
3. **Headless Neovim UI suite** (`tests/run_ui_tests.lua`): UTF-8 validity & divider alignment across all tracks, `Real` value-box rendering, glitch `▒`, 4-state `0xAZ`, `vim.NIL` boundary safety, Surfer `.map` decoding on 2-bit `state`, RTL-edit wire-insertion reload remapping, empty-state safety, and window reuse.

## License

MIT — see [`LICENSE`](LICENSE).
