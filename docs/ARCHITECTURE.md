# vimwave — System Architecture & Engineering Spec

## Transaction comparison

`wave/compare` compares a transient reference file (expected) with the current waveform (observed). Each uses its own pin names, timebase and decoder. Reuse the active index; never replace the active file, export complete event arrays, compare rendered cells, or silently drop bad bytes. Default alignment is the first decoded event on both sides. Explicit one-based offsets and a positive count select a region. Walk in order until a difference, fault or EOF. Check SPI select grouping, I2C control/address/direction/ACK and UART framing. Timestamps locate evidence, not acceptance thresholds. Return a bounded snapshot; discard it on decoder or active dump changes. Test unequal rates, trigger offsets, complete/empty/truncated streams, identical faults, wrong pin maps, re-framing and zoom independence.

## Protocol overlay contract

`wave/decode` takes `args` (the tokenized `:Wave decode` arguments), `t_start`, `t_end`, `width`, and `time`. One per-waveform index holds byte intervals in ticks. Changing arguments replaces it; successful open/reload invalidates it. Decode the original settled events, never display buckets. Preserve unknowns and incomplete frames. Window results include overlapping events, previous/next starts and the byte under the cursor. Coalesce dense spans before crossing stdio. Keep signal rows stable. Verify against known wire bytes, sigrok, and simulated RTL vs synthesized pins, not a second rendering of the same decoder.

## Digital acquisitions

The Rust importer streams sigrok v2 logic chunks in numeric order. A sample index is a tick, not a rounded period in ns. Keep the initial state, changes on enabled channels, and last sample in wellen; return `sample_rate_hz` on open/reload. The editor uses indices for all RPCs and physical time for readouts. RTL and acquisitions share the same signal cache, LOD, search, and measurements. Validate against raw ZIP samples, including idle tails, cross-chunk pulses and non-integral ns periods, then exercise marker zoom in headless Neovim.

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
| `wave/hierarchy` | `{ scope? }` | `{ signals: [{ id, full_name, name, width, var_type }] }` (O(K) via pre-indexed scope map) |
| `wave/scopes` | `{ parent?, include_empty? }` | `{ scopes: [{ scope, parent, leaf, signal_count, child_scope_count, total_signals }] }` (O(1) tree drill-down) |
| `wave/search_signals` | `{ query, scope_prefix?, limit? }` | `{ total_matches, truncated, signals }` (zero-alloc byte scan + bounded min-heap `O(N log K)`) |
| `wave/query_window` | `{ signal_ids, t_start, t_end, width, formats }` | `{ t_start, t_end, width, tracks: [{ id, name, full_name, width, var_type, format, cells }] }` |
| `wave/value_at` | `{ signal_ids, time, formats, include_changed?, include_radices? }` | `{ time, values: [{ id, name, width, bin, hex, display, kind, changed?, udec?, sdec? }] }` |
| `wave/edge` | `{ signal_id, time, direction, kind }` | `{ found, time, value }` |
| `wave/find` | `{ expr, time, direction, preferred_ids?, formats? }` | `{ found, time, expr, resolved }` (k-way event-merge over `time_indices()`) |
| `wave/measure` | `{ t_a, t_b, clock_id? }` | `{ t_a, t_b, delta_t, delta_str, freq_str?, clock_cycles? }` |
| `wave/translators` | `{ width? }` | `{ translators: [...] }` (width-filtered when `width` provided) |
| `wave/load_mappings` | `{ path }` | `{ loaded: [...], translators: [...] }` |

---

## 4. Module Layout (Keep It Modular & Maintainable)

| Module | Responsibility |
| --- | --- |
| `crates/vimwave-daemon/src/main.rs` | Bounded 16 MiB NDJSON framing, `catch_unwind` isolation, RPC router |
| `crates/vimwave-daemon/src/protocol.rs` | Typed JSON-RPC 2.0 request/response structs |
| `crates/vimwave-daemon/src/engine.rs` | `WaveformEngine` (`wellen`), scope/signal indices, exact `u128` LOD, settled delta cycles, O(1) clock counts |
| `crates/vimwave-daemon/src/search.rs` | Zero-alloc ASCII-folded segment-aware fuzzy scorer + bounded min-heap top-K selection |
| `crates/vimwave-daemon/src/find.rs` | Condition expression parser (`==`, `!=`, `has_x`, `has_z`, `&&`) + k-way event-merge over `time_indices()` |
| `crates/vimwave-daemon/src/bench.rs` | Reproducible `--bench` latency suite (`make bench`) |
| `crates/vimwave-daemon/src/translator.rs` | Surfer `ValueKind`, `.map` parser, arbitrary-width radices, exact `q<I>.<F>`/`uq<I>.<F>` fixed-point, `be_hex` |
| `lua/vimwave/{config,rpc,render,ui,picker,workspace,init}.lua` | User config, non-blocking JSON-RPC, renderer, pipelined async `render_gen` UI, two-pane picker, `.vimwave.json`/`.gtkw` workspace persistence & `fs_event` auto-reload |
| `lua/vimwave/rtl/{state,parse,annotate,actions}.lua` | Modular RTL linking: pure-Lua SV lexer + lazy scope resolver, async extmarks, `:Wave watch`/`:Wave inspect`/`:Wave scope`/`gd` |

---

## 5. Validation Suite (`make test`)

1. **Verilator FST & Icarus VCD Parity (`fixtures/uart_tx/`):** 8N1 UART TX cross-simulator parity + `uart_state.map`.
2. **Dual-Lane Quant Risk Gate (`fixtures/order_gate/`):** Verilator 5 `1ns` FST with `u_bid_lane` / `u_ask_lane`, AXI-Stream backpressure, collar/position/halt rejects, and auto-loaded `.surfer/mappings/{lane_state,reject_code}.map`.
3. **Torture VCD (`fixtures/edge_cases/edge_cases.vcd`):** 4-state `X`/`Z`, mixed-Z `0xAZ`, 128-bit bus, escaped GL `\gl_net.cell[0]`, `real`, 3-edge glitch.
4. **Rust Scale & Safety Suite (`15` tests):** 100k-cycle pipeline stress, 50k-signal / 506-scope SoC search stress, settled delta cycles, `u64::MAX`/OOM/corrupt-file recovery, exact fixed-point & `be_hex`.
5. **Stdio RPC Robustness (`19` checks)** + **Headless Neovim UI (`237` assertions)**.

---

## 6. Phased Roadmap

- **M0 (Done):** Rust workspace + `vimwave-daemon` (`wellen 0.25.7`) + NDJSON JSON-RPC 2.0 + fixtures.
- **M1 (Done):** Core Neovim UI, Surfer `ValueKind` + `.map` translators, exact `u128` monotonic LOD sweeps, O(1) clock counting, settled delta cycles, name-stable reloads.
- **M2a (Done — Live RTL ↔ Waveform Source Linking):** Modular `rtl/{state,parse,annotate,actions}.lua`, zero-dep SV lexer + lazy-safe scope inference, debounced async extmarks, `:VimwaveWatch`/`:VimwaveInspect`/`:VimwaveScope`/`gd`.
- **M2b Part 1 (Done — Scale, Syncing & Quant Translators):**
  - O(1) Scope Tree `wave/scopes`, zero-alloc bounded-heap `wave/search_signals` (`5.2 ms` on 50k nets), lazy >2,000-net mode, two-pane live-as-you-type picker (`a` / `/`).
  - Pipelined async `ui.refresh()` + monotonic `render_gen`, `vim.schedule` libuv re-entrancy fix, native cursor/mouse sync, sibling label disambiguation.
  - Width-aware `r`/`f` format cycling, exact arbitrary-width `q<I>.<F>`/`uq<I>.<F>` fixed-point, `be_hex` network byte order, and Verilator dual-lane `order_gate` fixture.
- **M2b Part 2 (Next — D2D Debugging & Memory Discipline):**
  - **`wave/find` (`find.rs`):** Condition & handshake search in time (`valid==1 && ready==1`, `has_x`, `has_z`, `eq`/`neq` with `.map` labels) via k-way event-merge over `time_indices()`.
  - **Clock-cycle grid shading:** Subtle alternating background tint (`VimwaveClkAlt`) on pinned clock periods when zoomed in.
  - **Workspace persistence (`.vimwave.json`) + debounced `fs_event` auto-reload** + named markers (`m[a-z]` / `'[a-z]`).
  - **Daemon memory & load optimization (tomorrow's walkthrough):** `load_signals_multi_threaded` + bounded LRU `unload_signals` cache.
- **M3 (Ecosystem & Remote Scale):**
  - **Remote sim-farm mode (`vimwave-daemon --listen` + `vim.uv.new_tcp()`):** Stream 30 KB LOD frames over SSH tunnel from 50 GB FSTs on headless Linux servers.
  - **Surfer WCP TCP bridge (`:VimwaveSurfer`):** Push watched signals, viewport, and cursor `T` straight into Surfer when a bug outgrows a terminal split.
  - **Protocol decoder tracks** (UART, SPI, I2C, AXI-Stream) + integrated Verilator/cocotb quickfix loop.
