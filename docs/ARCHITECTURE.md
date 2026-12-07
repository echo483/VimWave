# vimwave — System Architecture & Engineering Spec

## 1. Grounded Ecosystem Audit (ASIC & Quant FPGA Workflows)

`vimwave` is anchored to the real tools FPGA and ASIC engineers run daily:

| Layer | Open-Source ASIC (Tiny Tapeout / IHP 130nm) | Quant FPGA / Senior RTL Shops | How `vimwave` Integrates |
| --- | --- | --- | --- |
| **HDL / Generators** | Verilog / SystemVerilog, Hardcaml (OCaml) | SystemVerilog, Hardcaml, SpinalHDL/Chisel | Source-agnostic at the waveform layer; Treesitter/LSP hooks for `.sv`/`.v` in M2 |
| **Simulators** | **Icarus Verilog** (`.vcd`/`.fst`), **Verilator** (`.fst`), **cocotb + pytest** | **Verilator** (C++ harnesses, `.fst`), VCS/Xcelium (`.vcd`/`.fst`) | First-class FST + VCD + GHW via Rust `wellen`; name-stable reload (`R`) + fs_event auto-reload in M2 |
| **Gate-Level Sim (GL)** | Post-synthesis IHP 130nm (`sg13g2_*`) / Sky130 standard cells via LibreLane | Post-synth / post-P&R netlists with escaped nets & clock trees | Preserves escaped Verilog IDs (`\gl_net.cell[0]`), 4-state `X`/`Z` propagation, settled delta cycles |
| **Translators & Decoders** | Surfer `.surfer/mappings/*.map` | Custom bus/FSM/opcode decoders | Ports Surfer's `ValueKind` taxonomy & `.map` file syntax verbatim + arbitrary-width radices |
| **Waveform GUIs** | **Surfer**, **GTKWave** | Verdi, Surfer, GTKWave | Native Neovim split for the 5–15 signal inner loop + planned **Surfer WCP** TCP handoff in M3 |

### Positioning: Wireshark vs. `tshark`

`vimwave` does **not** try to clone Surfer's 200-signal GUI or analog plots inside a terminal. It owns the tight inner loop:
1. **Zero context-switch edit → sim → inspect loop** — works natively over raw SSH + tmux with no X11/Wayland/browser forwarding.
2. **Vim motions over time:** `w`/`b` edge jumps (`any`/`rising`/`falling`), `0`/`$`/`g` timestamp jumps, `m` markers with live `Δt`, frequency, and reference-clock cycles.
3. **Live RTL ↔ Waveform linking (M2):** Cursor at cycle `T` renders live signal values inline on your editable `.sv`/`.v` buffer via Neovim extmarks; `<leader>wa` adds the wire under cursor to the waveform split.
4. **Handoff, not lock-in (M3):** One command pushes your watched signals, viewport, and cursor `T` to **Surfer** over WCP when you need a full GUI.

---

## 2. Digital Design Principles & Waveform Edge-Case Matrix

Every invariant below is covered by automated Rust (`cargo test --release`) and headless Neovim (`tests/run_ui_tests.lua`) tests:

| Edge Case | Why It Happens in Real Designs | `vimwave` Behavior |
| --- | --- | --- |
| **4-state & 9-state logic (`X`, `Z`, `U`, `W`, `-`)** | Unreset FFs, SRAM power-up, tristate/bidir `uio` pins | Never coerces `X`/`Z` to `0`. Preserves per-nibble 4-state hex (`1010zzzz` → `0xAZ`) and semantic `ValueKind` highlights. |
| **Escaped GL identifiers & bit-slices** | Post-synthesis netlists emit `\gl_net.cell[0]`, `\second_counter[7]` | Reattaches single-bit `var.index()` from `wellen` so sibling bits never collide under a stripped base name. |
| **Wide buses (>64 bits)** | 128/256/512-bit AXI/PCIe/order-book data paths | Arbitrary-width nibble/decimal/ASCII/mapping decoders (zero `u64`/`u128` truncation). Tested at 128-bit & 256-bit. |
| **Multi-transition glitches in coarse zoom** | Zoomed-out clock or combinational glitch toggles 2+ times per column | Server-side LOD reports exact `transitions` per column; renderer draws `▒` (`VimwaveGlitch`) instead of dropping pulses. |
| **Non-bitvector signals (`real`, `string`, `event`)** | Analog/PLL frequency nets (`real`), cocotb transaction tags (`string`) | `TrackWindow.var_type` routes `Real`/`String` tracks to value-box rendering instead of 1-bit wire glyphs. |
| **Delta-cycle settlement** | Multiple VCD/FST writes at the same timestamp (`#0: x -> 0`) | Reads the final settled delta entry per timestamp in `value_at`, `query_window`, and `edge`. |
| **Overflow & DoS/OOM safety** | Long femtosecond sims (`>2^53` ticks), corrupt/truncated dumps mid-sim | Exact `u128` integer column math, `MAX_WINDOW_WIDTH = 4096`, `MAX_SIGNALS_PER_QUERY = 512`, 16 MiB line cap, `catch_unwind` isolation preserving prior open waveform on failed open/reload. |
| **RTL wire insertion across reloads** | Adding/removing wires shifts all sequential signal IDs | `ui.reload()` snapshots and remaps watched signals, formats, and pinned clock by stable `full_name`. |

---

## 3. System Architecture

```text
┌──────────────────────────────────────────────────────────┐
│                Neovim 0.10+ (Zero Lua Deps)              │
│  ┌──────────────────────┐   ┌─────────────────────────┐  │
│  │  RTL Buffer (.sv/.v) │   │  Waveform Split Buffer  │  │
│  │  (M2 extmarks @ T)   │◄──┤  Unicode + coalesced hl │  │
│  └──────────┬───────────┘   └────────────┬────────────┘  │
│             └──────────────┬─────────────┘               │
│                 lua/vimwave/{config,rpc}.lua             │
│         (NDJSON JSON-RPC 2.0 over stdio, vim.NIL-clean)  │
└────────────────────────────┼─────────────────────────────┘
                             │ stdin / stdout
┌────────────────────────────▼─────────────────────────────┐
│                 vimwave-daemon (Rust)                    │
│  ┌──────────────────────┐   ┌─────────────────────────┐  │
│  │  JSON-RPC 2.0 Router │──►│  WaveformEngine (wellen)│  │
│  │  - 16 MiB line cap   │   │  - Lazy signal loading  │  │
│  │  - catch_unwind      │   │  - Exact u128 LOD sweep │  │
│  └──────────────────────┘   │  - O(log N) edge search │  │
│                             │  - O(1) clock counting  │  │
│                             │  - Surfer .map registry │  │
│                             └─────────────────────────┘  │
└──────────────────────────────────────────────────────────┘
```

### JSON-RPC 2.0 Protocol (v0.1, NDJSON over stdio)

| Method | Params | Returns |
| --- | --- | --- |
| `ping` | `{}` | `{ status, version }` |
| `wave/open` | `{ path }` | `{ path, timescale, time_min, time_max, num_steps, num_signals, translators }` |
| `wave/reload` | `{}` | Same as `wave/open` (preserves prior state on error) |
| `wave/hierarchy` | `{ scope? }` | `{ signals: [{ id, full_name, name, width, var_type }] }` |
| `wave/scopes` | `{}` | `{ scopes: [{ scope, leaf, signal_count }] }` |
| `wave/query_window` | `{ signal_ids, t_start, t_end, width, formats }` | `{ t_start, t_end, width, tracks: [{ id, name, full_name, width, var_type, format, cells }] }` |
| `wave/value_at` | `{ signal_ids, time, formats, include_changed?, include_radices? }` | `{ time, values: [{ id, name, width, bin, hex, display, kind, changed?, udec?, sdec? }] }` |
| `wave/edge` | `{ signal_id, time, direction, kind }` | `{ found, time, value }` |
| `wave/measure` | `{ t_a, t_b, clock_id? }` | `{ t_a, t_b, delta_t, delta_str, freq_str?, clock_cycles? }` |
| `wave/translators` | `{}` | `{ translators: [...] }` |
| `wave/load_mappings` | `{ path }` | `{ loaded: [...], translators: [...] }` |

---

## 4. Validation Suite (`make test`)

1. **Verilator C++ FST & Icarus VCD Parity (`fixtures/uart_tx/`):** Synthesizable 8N1 SystemVerilog UART TX simulated in both Verilator 5 (`uart_tx.fst`) and Icarus Verilog (`uart_tx_iverilog.vcd`) with identical `tx_out` edge counts + `uart_state.map` FSM translator.
2. **Torture VCD (`fixtures/edge_cases/edge_cases.vcd`):** 4-state `X`/`Z`, mixed-Z `0xAZ`, 128-bit bus, escaped GL `\gl_net.cell[0]`, `real` signal, 3-edge glitch.
3. **Synthetic Scale & Safety Suite (`cargo test --release`):** 100,000-cycle / 200,000-timestep order-book pipeline stress test, delta-cycle settlement test, `u64::MAX` / OOM / corrupt-file recovery tests, 256-bit & 4-state `.map` parsing.
4. **Stdio RPC Robustness (`tests/test_daemon_rpc.py`):** 11 live subprocess protocol edge cases.
5. **Headless Neovim UI Suite (`tests/run_ui_tests.lua`):** End-to-end assertions across rendering, alignment, UTF-8 validity, `vim.NIL` safety, Surfer `.map` decoding, RTL-edit reload remapping, empty-state handling, and window reuse.

---

## 5. Phased Roadmap

- **M0 (Done):** Rust workspace + `vimwave-daemon` (`wellen 0.25.7`) + NDJSON JSON-RPC 2.0 + Verilator FST & edge-case VCD fixtures.
- **M1 (Done — hardened baseline):**
  - Full Neovim UI (`config`, `rpc`, `render`, `ui`, `init`, `plugin`), Surfer `ValueKind` + `.map` translators, exact `u128` monotonic LOD sweeps, O(1) clock counting, settled delta-cycle semantics, name-stable reloads, full Rust + RPC + headless Neovim test suite.
- **M2a (Done — Live RTL ↔ Waveform Source Linking):**
  - Zero-toolchain scope & identifier resolution (`lua/vimwave/rtl.lua`: explicit `b:vimwave_scope`, automatic leaf+overlap inference across Verilator & Icarus hierarchies, optional Treesitter/LSP upgrade hooks).
  - Debounced, single-RPC batched `vimwave_rtl` extmarks honoring Surfer `.map` translators, `ValueKind` highlights, and cycle-change highlights (`VimwaveRtlChanged`).
  - Bidirectional commands & keymaps: `:VimwaveWatch` (`<leader>wa`), `:VimwaveInspect` (`<leader>wi`), `:VimwaveScope` (`<leader>ws`), `:VimwaveAnnotate*`, plus waveform-split `gd` (goto declaration) and `s` (toggle RTL extmarks).
- **M2b (Next — Hierarchy Browser, Search & Workspace Persistence):**
  - **Hierarchy scope browser** (tree / fuzzy scope navigation for 5,000+ net designs) + **value / X / expression search** (`/` in time).
  - **`.vimwave.json` workspace persistence**, `fs_event` auto-reload after sim runs, named markers (`ma`/`'a`), and clock-cycle grid shading.
- **M3 (Protocol Decoders, Sim Runner & Surfer WCP Bridge):**
  - Protocol decoder tracks (UART, SPI, I2C, AXI-Stream valid/ready).
  - **Surfer WCP TCP bridge** (`:VimwaveSurfer`) for instant GUI handoff (`add_items`, `set_cursor`, `set_viewport_range`, `reload`).
  - Integrated Verilator/cocotb runner → Neovim quickfix + automatic waveform reload.
