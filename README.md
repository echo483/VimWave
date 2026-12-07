# vimwave

**Native Neovim waveform viewer and RTL debugging frontend for FPGA & ASIC workflows.**

`vimwave` puts the tight **edit → simulate → inspect** loop *inside* Neovim — including over SSH/tmux on headless build servers — backed by a Rust daemon built on [`wellen`](https://github.com/ekiwi/wellen) (the same waveform engine powering [Surfer](https://surfer-project.org/)).

- **Vim motions over time:** `w`/`b` jump to next/previous signal edges, `W`/`B`/`e`/`E` jump to rising/falling edges, `0`/`$`/`g` navigate timestamps, `m` drops a measurement marker with live `Δt`, frequency, and reference-clock cycle counts.
- **Live RTL ↔ Waveform linking:** Scrubbing time `T` paints live signal values inline onto your editable `.sv`/`.v` buffers via debounced extmarks (`<leader>wa` watch under cursor, `<leader>wi` hover card, `<leader>ws` switch instance scope, `gd` jump back to RTL declaration).
- **Scales to 50k+ net chips:** Lazy large-hierarchy mode, O(1) Scope Tree browser (`a`), and live-as-you-type zero-allocation fuzzy signal search (`/`).
- **Hardware & Quant FPGA format fidelity:** 4/9-state logic (`X`/`Z`/`U`/`W`/`-`), arbitrary-width buses, escaped gate-level identifiers (`\gl_net.cell[0]`), `real`/`string`/`event` signals, settled delta-cycle semantics, exact `q<I>.<F>`/`uq<I>.<F>` fixed-point, `be_hex` network byte order, and Surfer `.surfer/mappings/*.map` translators (`ValueKind` highlights).
- **Fast, non-blocking, zero-dependency Lua frontend:** Pipelined async rendering with monotonic `render_gen` stale-reply discarding, exact `u128` column math, O(1) clock-cycle counting, bounded RPC framing, and panic-isolated reloads.

## Benchmarks (release build)

| Workload | Operation | Measured Latency |
| --- | --- | --- |
| **100k-cycle / 200k-step VCD** | `wave/open` (header + time table) | ~4.2 ms |
| **100k-cycle / 200k-step VCD** | `wave/query_window` (4 tracks × 120 cols LOD) | ~0.33 ms |
| **100k-cycle / 200k-step VCD** | `wave/measure` (100,000 rising clock cycles) | ~1.3 ms |
| **100k-cycle / 200k-step VCD** | `wave/edge` (midpoint rising-edge jump) | ~1–2 µs |
| **50k-signal / 506-scope SoC** | `wave/scopes { parent }` (O(1) tree drill-down) | ~1 µs |
| **50k-signal / 506-scope SoC** | `wave/search_signals` (zero-alloc top-25 fuzzy) | ~5.2 ms |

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

Or try the Verilator dual-lane pre-trade risk gate fixture directly from a checkout:

```bash
make fixtures build
nvim --cmd "set rtp+=." fixtures/order_gate/risk_lane.sv \
  -c "VimwaveOpen fixtures/order_gate/order_gate.fst"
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
| `j` / `k` / `<Down>` / `<Up>` | Select next / previous signal (synced with cursor & mouse click) |
| `J` / `K` | Reorder selected signal down / up |
| `m` | Toggle measurement marker (`Δt`, frequency, clock cycles) |
| `c` | Pin / unpin selected signal as reference clock |
| `r` / `f` | Cycle width-compatible format / open format picker (`q16.16`, `be_hex`, `.map`) |
| `a` / `/` / `d` | Scope Tree picker / live fuzzy search / remove selected signal |
| `gd` / `s` | Jump to RTL declaration / toggle live RTL extmarks |
| `R` | Reload waveform from disk (remaps by full name) |
| `q` | Close waveform split |

In linked `.sv`/`.v` buffers: `<leader>wa` watches the wire under cursor, `<leader>wi` opens a hover inspect card, and `<leader>ws` switches the active instance scope. Every keymap is overridable or disableable (`keymaps = { ... = false }`) via `setup()`.

## Commands

- `:VimwaveOpen <file.vcd|.fst|.ghw>` / `:VimwaveClose` / `:VimwaveReload`
- `:VimwaveGoto <timestamp>` / `:VimwaveFormat [hex|udec|sdec|be_hex|q16.16|...]`
- `:VimwavePicker` / `:VimwaveSearch [query]` / `:VimwaveLoadMap <file.map | dir>`
- `:VimwaveWatch` / `:VimwaveInspect` / `:VimwaveScope [scope]`
- `:VimwaveAnnotate` / `:VimwaveAnnotateToggle` / `:VimwaveAnnotateClear`

## Testing

```bash
make test
```

Runs:
1. **Rust unit + safety + scale stress suite (`15` tests):** Verilator FST vs Icarus VCD parity, edge-case torture VCD, settled delta cycles, `u64::MAX`/OOM/corrupt-file recovery, 256-bit & 4-state `.map` + exact `q<I>.<F>` & `be_hex` translators, 100k-cycle pipeline stress, and 50k-signal / 506-scope SoC search stress.
2. **Stdio JSON-RPC 2.0 robustness suite (`19` checks):** malformed JSON, protocol errors, oversized widths/limits, session preservation, scoped hierarchy, width-filtered translators.
3. **Headless Neovim UI suite (`237` assertions):** UTF-8 & alignment, `Real`/glitch/`0xAZ`/`vim.NIL`, Surfer `.map`, RTL wire-insertion reload remapping, live RTL extmarks (Verilator + Icarus + dual-lane `order_gate.fst`), async `render_gen` stale-reply discarding, 3,000-signal lazy hierarchy mode, and two-pane live fuzzy picker.

## License

MIT — see [`LICENSE`](LICENSE).
