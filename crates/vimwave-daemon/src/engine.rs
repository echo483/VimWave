pub mod decode;

use std::collections::HashMap;
use std::panic::{self, AssertUnwindSafe};
use std::path::{Path, PathBuf};

use wellen::{
    Hierarchy, LoadOptions, ScopeRef, Signal, SignalRef, SignalSource, SignalValueRef,
    TimeTableIdx, Timescale, TimescaleUnit, viewers,
};

use crate::find::{BoundClause, build_format_map, find_time, parse_expr, resolve_signal};
use crate::protocol::{
    EdgeParams, EdgeResult, FindParams, FindResult, HierarchyResult, LoadMappingsResult,
    MeasureParams, MeasureResult, OpenResult, QueryWindowParams, QueryWindowResult, ScopeInfo,
    ScopesParams, ScopesResult, SearchSignalsParams, SearchSignalsResult, SignalInfo, SignalSample,
    TrackWindow, ValueAtParams, ValueAtResult, WindowCell,
};
use crate::search::{DEFAULT_SEARCH_LIMIT, search_signals};
use crate::translator::{MappingTranslator, TranslatorRegistry, format_hex};

/// Resource safety caps to prevent OOM on malformed/hostile RPC inputs.
const MAX_WINDOW_WIDTH: usize = 4096;
const MAX_SIGNALS_PER_QUERY: usize = 512;

// Both sources expose the same lazy wellen storage. No intermediate VCD.
struct Waveform {
    hierarchy: Hierarchy,
    source: SignalSource,
    times: Vec<u64>,
    cache: HashMap<SignalRef, Signal>,
    decoded: Option<decode::Index>,
    rate: Option<u64>,
}

impl Waveform {
    fn read(path: &str, opts: &LoadOptions) -> Result<Self, String> {
        let (hierarchy, source, times, rate) = if Path::new(path)
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("sr"))
        {
            let (h, src, times, rate) =
                crate::sigrok::read(path).map_err(|e| format!("sigrok: {e}"))?;
            (h, src, times, Some(rate))
        } else {
            let h = viewers::read_header_from_file(path, opts).map_err(|e| e.to_string())?;
            let body = viewers::read_body(h.body, &h.hierarchy, None).map_err(|e| e.to_string())?;
            (h.hierarchy, body.source, body.time_table, None)
        };
        Ok(Self {
            hierarchy,
            source,
            times,
            rate,
            cache: HashMap::new(),
            decoded: None,
        })
    }

    fn get_signal(&self, id: SignalRef) -> Option<&Signal> {
        self.cache.get(&id)
    }
}

pub struct WaveformEngine {
    path: Option<PathBuf>,
    waveform: Option<Waveform>,
    timescale: Option<Timescale>,
    signals: Vec<SignalInfo>,
    scopes: Vec<ScopeInfo>,
    scope_children: HashMap<String, Vec<usize>>,
    scope_to_signals: HashMap<String, Vec<usize>>,
    id_to_ref: HashMap<u32, SignalRef>,
    id_to_info: HashMap<u32, SignalInfo>,
    translators: TranslatorRegistry,
}

impl WaveformEngine {
    pub fn new() -> Self {
        let mut translators = TranslatorRegistry::new();
        translators.load_dir(Path::new(".surfer/mappings"));
        translators.load_dir(Path::new(".vimwave/mappings"));
        Self {
            path: None,
            waveform: None,
            timescale: None,
            signals: Vec::new(),
            scopes: Vec::new(),
            scope_children: HashMap::new(),
            scope_to_signals: HashMap::new(),
            id_to_ref: HashMap::new(),
            id_to_info: HashMap::new(),
            translators,
        }
    }

    pub fn translators(&self, width: Option<u32>) -> Vec<String> {
        match width {
            Some(w) => self.translators.names_for_width(w),
            None => self.translators.list_names(),
        }
    }

    pub fn load_mappings(&mut self, path_str: &str) -> Result<LoadMappingsResult, String> {
        let p = Path::new(path_str);
        let loaded = if p.is_dir() {
            self.translators.load_dir(p)
        } else if p.is_file() {
            let map = MappingTranslator::load_file(p)?;
            let name = map.name.clone();
            self.translators.register_mapping(map);
            vec![name]
        } else {
            return Err(format!("mapping path not found: '{path_str}'"));
        };
        Ok(LoadMappingsResult {
            loaded,
            translators: self.translators.list_names(),
        })
    }

    /// Opens a waveform file safely. Pre-checks readability so `wellen` never panics on
    /// missing files, and isolates parser panics on truncated/mid-write dumps so any
    /// previously open waveform remains intact.
    pub fn open(&mut self, path: &str) -> Result<OpenResult, String> {
        let meta_fs = std::fs::metadata(path)
            .map_err(|e| format!("failed to open waveform '{path}': {e}"))?;
        if !meta_fs.is_file() {
            return Err(format!("waveform path is not a regular file: '{path}'"));
        }
        std::fs::File::open(path)
            .map_err(|e| format!("failed to open waveform '{path}': {e}"))?;

        let opts = LoadOptions {
            multi_thread: true,
            remove_scopes_with_empty_name: false,
        };
        let wf = match panic::catch_unwind(AssertUnwindSafe(|| {
            Waveform::read(path, &opts)
        })) {
            Ok(Ok(w)) => w,
            Ok(Err(e)) => return Err(format!("failed to open waveform '{path}': {e}")),
            Err(_) => {
                return Err(format!(
                    "parser panicked while reading '{path}' (file may be truncated or mid-write)"
                ));
            }
        };

        if let Some(parent) = Path::new(path).parent() {
            self.translators.load_dir(&parent.join(".surfer/mappings"));
            self.translators.load_dir(&parent.join(".vimwave/mappings"));
        }

        let sample_rate_hz = wf.rate;
        let ts_opt = wf.hierarchy.timescale();
        let timescale = sample_rate_hz
            .map(|hz| format!("samples @ {hz} Hz"))
            .or_else(|| ts_opt.map(format_timescale))
            .unwrap_or_else(|| "unknown".to_string());

        let tt = wf.times.as_slice();
        let time_min = tt.first().copied().unwrap_or(0);
        let time_max = tt.last().copied().unwrap_or(0);
        let num_steps = tt.len();

        let mut signals = Vec::new();
        let mut scopes = Vec::new();
        let mut scope_children = HashMap::new();
        let mut scope_to_signals = HashMap::new();
        let mut id_to_ref = HashMap::new();
        let mut id_to_info = HashMap::new();

        collect_hierarchy(
            &wf.hierarchy,
            &mut signals,
            &mut scopes,
            &mut scope_children,
            &mut scope_to_signals,
            &mut id_to_ref,
            &mut id_to_info,
        );

        let num_signals = signals.len();
        self.path = Some(PathBuf::from(path));
        self.waveform = Some(wf);
        self.timescale = ts_opt;
        self.signals = signals;
        self.scopes = scopes;
        self.scope_children = scope_children;
        self.scope_to_signals = scope_to_signals;
        self.id_to_ref = id_to_ref;
        self.id_to_info = id_to_info;

        Ok(OpenResult {
            path: path.to_string(),
            timescale,
            sample_rate_hz,
            time_min,
            time_max,
            num_steps,
            num_signals,
            translators: self.translators.list_names(),
        })
    }

    pub fn reload(&mut self) -> Result<OpenResult, String> {
        let path = self
            .path
            .as_ref()
            .ok_or_else(|| "no waveform currently open".to_string())?
            .to_string_lossy()
            .into_owned();
        self.open(&path)
    }

    pub fn hierarchy(&self, scope_filter: Option<&str>) -> Result<HierarchyResult, String> {
        if self.waveform.is_none() {
            return Err("no waveform open".to_string());
        }
        let signals = match scope_filter {
            None => self.signals.clone(),
            Some(scope) => self
                .scope_to_signals
                .get(scope)
                .map(|idxs| idxs.iter().map(|&i| self.signals[i].clone()).collect())
                .unwrap_or_default(),
        };
        Ok(HierarchyResult { signals })
    }

    pub fn scopes(&self, params: ScopesParams) -> Result<ScopesResult, String> {
        if self.waveform.is_none() {
            return Err("no waveform open".to_string());
        }
        let scopes = match params.parent {
            Some(parent) => self
                .scope_children
                .get(&parent)
                .map(|idxs| {
                    idxs.iter()
                        .map(|&i| self.scopes[i].clone())
                        .filter(|s| params.include_empty || s.total_signals > 0)
                        .collect()
                })
                .unwrap_or_default(),
            None => self
                .scopes
                .iter()
                .filter(|s| params.include_empty || s.signal_count > 0)
                .cloned()
                .collect(),
        };
        Ok(ScopesResult { scopes })
    }

    pub fn search_signals(&self, params: SearchSignalsParams) -> Result<SearchSignalsResult, String> {
        if self.waveform.is_none() {
            return Err("no waveform open".to_string());
        }
        let limit = params.limit.unwrap_or(DEFAULT_SEARCH_LIMIT);
        let outcome = search_signals(
            &self.signals,
            &params.query,
            params.scope_prefix.as_deref(),
            limit,
        )?;
        Ok(SearchSignalsResult {
            total_matches: outcome.total_matches,
            truncated: outcome.truncated,
            signals: outcome.signals,
        })
    }

    fn ensure_loaded(&mut self, signal_ids: &[u32]) -> Result<(), String> {
        if signal_ids.len() > MAX_SIGNALS_PER_QUERY {
            return Err(format!(
                "too many signals in single query ({} > {MAX_SIGNALS_PER_QUERY})",
                signal_ids.len()
            ));
        }
        let wf = self
            .waveform
            .as_mut()
            .ok_or_else(|| "no waveform open".to_string())?;

        let mut to_load = Vec::new();
        for id in signal_ids {
            let sref = *self
                .id_to_ref
                .get(id)
                .ok_or_else(|| format!("unknown signal id {id}"))?;
            if !wf.cache.contains_key(&sref) {
                to_load.push(sref);
            }
        }

        if !to_load.is_empty() {
            for sig in wf.source.load_signals(&to_load, &wf.hierarchy, false) {
                wf.cache.insert(sig.signal_ref(), sig);
            }
        }
        Ok(())
    }

    /// O(width * log N) server-side LOD window query with exact u128 column math.
    /// Zero float precision loss on multi-billion-tick femtosecond dumps, zero u64 overflow.
    pub fn query_window(&mut self, params: QueryWindowParams) -> Result<QueryWindowResult, String> {
        if params.width > MAX_WINDOW_WIDTH {
            return Err(format!(
                "window width {} exceeds maximum ({MAX_WINDOW_WIDTH})",
                params.width
            ));
        }
        let width = params.width.max(1);
        let t_start = params.t_start;
        let t_end = params.t_end.max(t_start);

        self.ensure_loaded(&params.signal_ids)?;

        let wf = self
            .waveform
            .as_ref()
            .ok_or_else(|| "no waveform open".to_string())?;
        let tt = wf.times.as_slice();

        let mut tracks = Vec::with_capacity(params.signal_ids.len());
        let span = u128::from(t_end.saturating_sub(t_start));
        let w128 = width as u128;

        // Each column covers (left, right]. Adjacent columns share one boundary.
        let bounds: Vec<_> = (0..=width)
            .map(|col| time_to_idx(tt, t_start + (col as u128 * span / w128) as u64))
            .collect();

        for id in params.signal_ids {
            let sref = *self
                .id_to_ref
                .get(&id)
                .ok_or_else(|| format!("unknown signal id {id}"))?;
            let info = self
                .id_to_info
                .get(&id)
                .ok_or_else(|| format!("missing signal info for id {id}"))?;
            let sig = wf
                .get_signal(sref)
                .ok_or_else(|| format!("signal id {id} not loaded"))?;
            let fmt = params
                .formats
                .get(&id.to_string())
                .map(String::as_str)
                .unwrap_or("hex");

            let time_indices = sig.time_indices();
            let data = sig.data();
            let mut cells = Vec::with_capacity(width);
            let mut lo = time_indices.partition_point(|&ti| ti <= bounds[0]);
            let mut value = if lo == 0 {
                "x".to_string()
            } else {
                fmt_val(&data.get_value_at(lo - 1))
            };
            let mut translated = self.translators.translate(fmt, &value, info.width);
            for &right in &bounds[1..] {
                // Idle probes and slow buses keep their previous translation.
                let start_val = value.clone();
                let mut transitions = 0;
                if time_indices.get(lo).is_some_and(|&ti| ti <= right) {
                    let count = time_indices[lo..].partition_point(|&ti| ti <= right);
                    lo += count;
                    transitions = count.min(u32::MAX as usize) as u32;
                    value = fmt_val(&data.get_value_at(lo - 1));
                    translated = self.translators.translate(fmt, &value, info.width);
                }
                cells.push(WindowCell {
                    start_val,
                    end_val: value.clone(),
                    display: translated.text.clone(),
                    kind: translated.kind,
                    transitions,
                });
            }

            tracks.push(TrackWindow {
                id,
                name: info.name.clone(),
                full_name: info.full_name.clone(),
                width: info.width,
                var_type: info.var_type.clone(),
                format: fmt.to_string(),
                cells,
            });
        }

        Ok(QueryWindowResult {
            t_start,
            t_end,
            width,
            tracks,
        })
    }

    pub fn value_at(&mut self, params: ValueAtParams) -> Result<ValueAtResult, String> {
        self.ensure_loaded(&params.signal_ids)?;

        let wf = self
            .waveform
            .as_ref()
            .ok_or_else(|| "no waveform open".to_string())?;
        let tt = wf.times.as_slice();
        let idx = time_to_idx(tt, params.time);

        let mut values = Vec::with_capacity(params.signal_ids.len());
        for id in params.signal_ids {
            let sref = *self
                .id_to_ref
                .get(&id)
                .ok_or_else(|| format!("unknown signal id {id}"))?;
            let info = self
                .id_to_info
                .get(&id)
                .ok_or_else(|| format!("missing signal info for id {id}"))?;
            let sig = wf
                .get_signal(sref)
                .ok_or_else(|| format!("signal id {id} not loaded"))?;
            let (bin, changed) = if params.include_changed {
                let (v, c) = sample_with_change(sig, tt, idx, params.time);
                (v, Some(c))
            } else {
                (sample_signal(sig, idx), None)
            };
            let hex = format_hex(&bin);
            let fmt = params
                .formats
                .get(&id.to_string())
                .map(String::as_str)
                .unwrap_or("hex");
            let translated = self.translators.translate(fmt, &bin, info.width);
            let (udec, sdec) = if params.include_radices {
                (
                    Some(self.translators.translate("udec", &bin, info.width).text),
                    Some(self.translators.translate("sdec", &bin, info.width).text),
                )
            } else {
                (None, None)
            };
            values.push(SignalSample {
                id,
                name: info.name.clone(),
                width: info.width,
                bin,
                hex,
                display: translated.text,
                kind: translated.kind,
                changed,
                udec,
                sdec,
            });
        }

        Ok(ValueAtResult {
            time: params.time,
            values,
        })
    }

    /// O(log N) edge search using binary search over `Signal::time_indices()`.
    pub fn edge(&mut self, params: EdgeParams) -> Result<EdgeResult, String> {
        if !matches!(params.kind.as_str(), "any" | "rising" | "falling") {
            return Err(format!(
                "invalid edge kind '{}' (expected 'any', 'rising', or 'falling')",
                params.kind
            ));
        }

        self.ensure_loaded(&[params.signal_id])?;

        let wf = self
            .waveform
            .as_ref()
            .ok_or_else(|| "no waveform open".to_string())?;
        let tt = wf.times.as_slice();
        let sref = *self
            .id_to_ref
            .get(&params.signal_id)
            .ok_or_else(|| format!("unknown signal id {}", params.signal_id))?;
        let sig = wf
            .get_signal(sref)
            .ok_or_else(|| format!("signal id {} not loaded", params.signal_id))?;

        let indices = sig.time_indices();
        if indices.is_empty() {
            return Ok(EdgeResult {
                found: false,
                time: None,
                value: None,
            });
        }
        let data = sig.data();

        match params.direction.as_str() {
            "next" => {
                let mut pos = indices.partition_point(|&ti| {
                    tt.get(ti as usize).copied().unwrap_or(0) <= params.time
                });
                while pos < indices.len() {
                    let ti = indices[pos];
                    // Advance to final settled delta-cycle entry for this timestamp
                    let mut end_pos = pos;
                    while end_pos + 1 < indices.len() && indices[end_pos + 1] == ti {
                        end_pos += 1;
                    }
                    let t = tt.get(ti as usize).copied().unwrap_or(0);
                    let cur = fmt_val(&data.get_value_at(end_pos));
                    let prev = if pos > 0 {
                        Some(fmt_val(&data.get_value_at(pos - 1)))
                    } else {
                        None
                    };
                    if matches_edge(prev.as_deref(), &cur, &params.kind) {
                        return Ok(EdgeResult {
                            found: true,
                            time: Some(t),
                            value: Some(cur),
                        });
                    }
                    pos = end_pos + 1;
                }
            }
            "prev" => {
                let mut pos = indices.partition_point(|&ti| {
                    tt.get(ti as usize).copied().unwrap_or(0) < params.time
                });
                while pos > 0 {
                    let end_pos = pos - 1;
                    let ti = indices[end_pos];
                    // Walk back to first delta-cycle entry for this timestamp
                    let mut start_pos = end_pos;
                    while start_pos > 0 && indices[start_pos - 1] == ti {
                        start_pos -= 1;
                    }
                    let t = tt.get(ti as usize).copied().unwrap_or(0);
                    let cur = fmt_val(&data.get_value_at(end_pos));
                    let prev = if start_pos > 0 {
                        Some(fmt_val(&data.get_value_at(start_pos - 1)))
                    } else {
                        None
                    };
                    if matches_edge(prev.as_deref(), &cur, &params.kind) {
                        return Ok(EdgeResult {
                            found: true,
                            time: Some(t),
                            value: Some(cur),
                        });
                    }
                    pos = start_pos;
                }
            }
            other => {
                return Err(format!(
                    "invalid direction '{other}' (expected 'next' or 'prev')"
                ));
            }
        }

        Ok(EdgeResult {
            found: false,
            time: None,
            value: None,
        })
    }

    /// Computes exact Δt, human-formatted time & frequency, and optional reference clock cycle count.
    /// Uses zero-allocation `BitVecRef::get_bit(0)` inspection so 100k+ clock cycles count in <1ms.
    pub fn measure(&mut self, params: MeasureParams) -> Result<MeasureResult, String> {
        let t_lo = params.t_a.min(params.t_b);
        let t_hi = params.t_a.max(params.t_b);
        let delta_t = t_hi - t_lo;

        let rate = self.waveform.as_ref().and_then(|wf| wf.rate);
        let (delta_str, freq_str) = format_delta(delta_t, self.timescale, rate);

        let clock_cycles = if let Some(clk_id) = params.clock_id {
            self.ensure_loaded(&[clk_id])?;
            let wf = self
                .waveform
                .as_ref()
                .ok_or_else(|| "no waveform open".to_string())?;
            let tt = wf.times.as_slice();
            let sref = *self
                .id_to_ref
                .get(&clk_id)
                .ok_or_else(|| format!("unknown clock signal id {clk_id}"))?;
            let sig = wf
                .get_signal(sref)
                .ok_or_else(|| format!("clock signal id {clk_id} not loaded"))?;

            let indices = sig.time_indices();
            let lo = indices.partition_point(|&ti| {
                tt.get(ti as usize).copied().unwrap_or(0) <= t_lo
            });
            let hi = indices.partition_point(|&ti| {
                tt.get(ti as usize).copied().unwrap_or(0) <= t_hi
            });

            let data = sig.data();
            let mut rising = 0u64;
            let mut prev_one = if lo > 0 {
                is_bit_one(&data.get_value_at(lo - 1))
            } else {
                false
            };
            for pos in lo..hi {
                let cur_one = is_bit_one(&data.get_value_at(pos));
                if cur_one && !prev_one {
                    rising += 1;
                }
                prev_one = cur_one;
            }
            Some(rising)
        } else {
            None
        };

        Ok(MeasureResult {
            t_a: params.t_a,
            t_b: params.t_b,
            delta_t,
            delta_str,
            freq_str,
            clock_cycles,
        })
    }

    pub fn find(&mut self, params: FindParams) -> Result<FindResult, String> {
        if self.waveform.is_none() {
            return Err("no waveform open".to_string());
        }
        let parsed = parse_expr(&params.expr)?;

        let mut ids: Vec<u32> = Vec::with_capacity(parsed.len());
        let mut resolved: Vec<String> = Vec::with_capacity(parsed.len());
        for clause in &parsed {
            let info = resolve_signal(&clause.signal_query, &self.signals, &params.preferred_ids)?;
            ids.push(info.id);
            resolved.push(info.full_name.clone());
        }

        self.ensure_loaded(&ids)?;
        let wf = self.waveform.as_ref().unwrap();
        let tt = wf.times.as_slice();

        let mut bound: Vec<BoundClause<'_>> = Vec::with_capacity(parsed.len());
        for (i, clause) in parsed.iter().enumerate() {
            let id = ids[i];
            let sref = self.id_to_ref[&id];
            let info = &self.id_to_info[&id];
            let sig = wf
                .get_signal(sref)
                .ok_or_else(|| format!("signal id {id} not loaded"))?;
            bound.push(BoundClause {
                info,
                sig,
                pred: &clause.pred,
                format: build_format_map(&params.formats, id),
            });
        }

        let found_time = find_time(
            &bound,
            tt,
            params.time,
            &params.direction,
            &self.translators,
        )?;
        Ok(FindResult {
            found: found_time.is_some(),
            time: found_time,
            expr: params.expr,
            resolved,
        })
    }
}

/// O(1), zero-allocation scalar 1-bit high check for high-frequency clock cycle counting.
#[inline]
fn is_bit_one(val: &SignalValueRef<'_>) -> bool {
    match val {
        SignalValueRef::BitVec(bv) => bv.width() == 1 && bv.get_bit(0).as_ascii() == '1',
        _ => false,
    }
}

fn format_timescale(ts: Timescale) -> String {
    let unit = match ts.unit {
        TimescaleUnit::ZeptoSeconds => "zs",
        TimescaleUnit::AttoSeconds => "as",
        TimescaleUnit::FemtoSeconds => "fs",
        TimescaleUnit::PicoSeconds => "ps",
        TimescaleUnit::NanoSeconds => "ns",
        TimescaleUnit::MicroSeconds => "us",
        TimescaleUnit::MilliSeconds => "ms",
        TimescaleUnit::Seconds => "s",
        TimescaleUnit::Unknown => "ticks",
    };
    format!("{}{unit}", ts.factor)
}

fn tick_secs(ts: Timescale) -> Option<f64> {
    let base = match ts.unit {
        TimescaleUnit::ZeptoSeconds => 1e-21,
        TimescaleUnit::AttoSeconds => 1e-18,
        TimescaleUnit::FemtoSeconds => 1e-15,
        TimescaleUnit::PicoSeconds => 1e-12,
        TimescaleUnit::NanoSeconds => 1e-9,
        TimescaleUnit::MicroSeconds => 1e-6,
        TimescaleUnit::MilliSeconds => 1e-3,
        TimescaleUnit::Seconds => 1.0,
        TimescaleUnit::Unknown => return None,
    };
    Some(base * (ts.factor as f64))
}

fn format_delta(
    delta_t: u64,
    ts: Option<Timescale>,
    rate: Option<u64>,
) -> (String, Option<String>) {
    let secs = if let Some(hz) = rate {
        delta_t as f64 / hz as f64
    } else if let Some(period) = ts.and_then(tick_secs) {
        delta_t as f64 * period
    } else {
        return (format!("{delta_t} ticks"), None);
    };
    let delta_str = if delta_t == 0 {
        "0".to_string()
    } else if secs < 1e-12 {
        format!("{:.2} fs", secs * 1e15)
    } else if secs < 1e-9 {
        format!("{:.2} ps", secs * 1e12)
    } else if secs < 1e-6 {
        format!("{:.2} ns", secs * 1e9)
    } else if secs < 1e-3 {
        format!("{:.2} us", secs * 1e6)
    } else if secs < 1.0 {
        format!("{:.2} ms", secs * 1e3)
    } else {
        format!("{secs:.3} s")
    };

    let freq_str = if secs > 0.0 && secs.is_finite() {
        let hz = 1.0 / secs;
        let s = if hz >= 1e9 {
            format!("{:.2} GHz", hz / 1e9)
        } else if hz >= 1e6 {
            format!("{:.2} MHz", hz / 1e6)
        } else if hz >= 1e3 {
            format!("{:.2} kHz", hz / 1e3)
        } else {
            format!("{hz:.2} Hz")
        };
        Some(s)
    } else {
        None
    };

    (delta_str, freq_str)
}

fn collect_hierarchy(
    hier: &Hierarchy,
    signals: &mut Vec<SignalInfo>,
    scopes: &mut Vec<ScopeInfo>,
    scope_children: &mut HashMap<String, Vec<usize>>,
    scope_to_signals: &mut HashMap<String, Vec<usize>>,
    id_to_ref: &mut HashMap<u32, SignalRef>,
    id_to_info: &mut HashMap<u32, SignalInfo>,
) {
    let mut next_id = 1u32;
    let mut scope_path_to_idx: HashMap<String, usize> = HashMap::new();
    for scope_ref in hier.scopes() {
        walk_scope(
            hier,
            scope_ref,
            "",
            &mut next_id,
            signals,
            scopes,
            scope_children,
            &mut scope_path_to_idx,
            scope_to_signals,
            id_to_ref,
            id_to_info,
        );
    }
}

#[allow(clippy::too_many_arguments)]
fn walk_scope(
    hier: &Hierarchy,
    scope_ref: ScopeRef,
    prefix: &str,
    next_id: &mut u32,
    signals: &mut Vec<SignalInfo>,
    scopes: &mut Vec<ScopeInfo>,
    scope_children: &mut HashMap<String, Vec<usize>>,
    scope_path_to_idx: &mut HashMap<String, usize>,
    scope_to_signals: &mut HashMap<String, Vec<usize>>,
    id_to_ref: &mut HashMap<u32, SignalRef>,
    id_to_info: &mut HashMap<u32, SignalInfo>,
) -> usize {
    let scope = &hier[scope_ref];
    let scope_name = scope.name(hier);
    let full_prefix = if prefix.is_empty() {
        scope_name.to_string()
    } else if scope_name.is_empty() {
        prefix.to_string()
    } else {
        format!("{prefix}.{scope_name}")
    };

    // Register (or merge) this scope node BEFORE recursing so `scopes` preserves pre-order
    // traversal and pure container scopes (0 local signals, >0 child scopes) exist in the tree.
    let scope_idx = if !full_prefix.is_empty() {
        if let Some(&existing) = scope_path_to_idx.get(&full_prefix) {
            Some(existing)
        } else {
            let idx = scopes.len();
            let leaf = full_prefix
                .rsplit('.')
                .next()
                .unwrap_or(&full_prefix)
                .to_string();
            let parent = prefix.to_string();
            scopes.push(ScopeInfo {
                scope: full_prefix.clone(),
                parent: parent.clone(),
                leaf,
                signal_count: 0,
                child_scope_count: 0,
                total_signals: 0,
            });
            scope_path_to_idx.insert(full_prefix.clone(), idx);
            scope_children.entry(parent).or_default().push(idx);
            Some(idx)
        }
    } else {
        None
    };

    let mut local_indices = Vec::new();
    for var_ref in scope.vars(hier) {
        let var = &hier[var_ref];
        let base_name = var.name(hier);
        let width = var.length(hier).unwrap_or(1);
        let name = match var.index() {
            Some(idx) if idx.msb() == idx.lsb() => format!("{base_name}[{}]", idx.lsb()),
            _ => base_name.to_string(),
        };
        let full_name = if full_prefix.is_empty() {
            name.clone()
        } else {
            format!("{full_prefix}.{name}")
        };
        let var_type = format!("{:?}", var.var_type());
        let id = *next_id;
        *next_id = next_id.saturating_add(1);

        let info = SignalInfo {
            id,
            full_name,
            name,
            width,
            var_type,
        };
        id_to_ref.insert(id, var.signal_ref());
        id_to_info.insert(id, info.clone());
        let sig_idx = signals.len();
        signals.push(info);
        local_indices.push(sig_idx);
    }

    let local_count = local_indices.len();
    if !local_indices.is_empty() {
        scope_to_signals
            .entry(full_prefix.clone())
            .or_default()
            .extend(local_indices);
    }

    let mut child_total = 0usize;
    for child in scope.scopes(hier) {
        child_total += walk_scope(
            hier,
            child,
            &full_prefix,
            next_id,
            signals,
            scopes,
            scope_children,
            scope_path_to_idx,
            scope_to_signals,
            id_to_ref,
            id_to_info,
        );
    }

    let subtree_total = local_count + child_total;
    if let Some(idx) = scope_idx {
        let child_count = scope_children.get(&full_prefix).map_or(0, Vec::len);
        scopes[idx].signal_count += local_count;
        scopes[idx].child_scope_count = child_count;
        scopes[idx].total_signals += subtree_total;
    }
    subtree_total
}

fn time_to_idx(tt: &[u64], time: u64) -> TimeTableIdx {
    if tt.is_empty() {
        return 0;
    }
    match tt.binary_search(&time) {
        Ok(i) => i as TimeTableIdx,
        Err(0) => 0,
        Err(i) => (i - 1) as TimeTableIdx,
    }
}

/// Returns the settled (final delta-cycle) value of `sig` at or before `idx`.
fn sample_signal(sig: &wellen::Signal, idx: TimeTableIdx) -> String {
    match sig.get_offset(idx) {
        Some(offset) => {
            let last_elem = offset.elements.saturating_sub(1);
            fmt_val(&sig.get_value_at(&offset, last_elem))
        }
        None => "x".to_string(),
    }
}

/// Returns `(settled_value, changed_at_exact_time)` using a single binary search over `time_indices`.
fn sample_with_change(
    sig: &wellen::Signal,
    tt: &[u64],
    idx: TimeTableIdx,
    time: u64,
) -> (String, bool) {
    let indices = sig.time_indices();
    let hi = indices.partition_point(|&ti| ti <= idx);
    if hi == 0 {
        return ("x".to_string(), false);
    }
    let data = sig.data();
    let cur = fmt_val(&data.get_value_at(hi - 1));
    let exact_time_match = tt.get(idx as usize).copied() == Some(time);
    if !exact_time_match || indices[hi - 1] != idx {
        return (cur, false);
    }
    // Walk back across any delta-cycle entries at the exact same timestamp `idx`.
    let mut lo = hi - 1;
    while lo > 0 && indices[lo - 1] == idx {
        lo -= 1;
    }
    let changed = if lo > 0 {
        let prev = fmt_val(&data.get_value_at(lo - 1));
        cur != prev
    } else {
        // First recorded transition: treat t > tt[0] leaving implicit all-'x' as changed,
        // while initial t == tt[0] dumpvars initialization is not a cycle-to-cycle change.
        idx > 0 && !cur.bytes().all(|b| b == b'x' || b == b'X')
    };
    (cur, changed)
}

fn fmt_val(val: &SignalValueRef<'_>) -> String {
    val.to_string()
}

fn matches_edge(prev: Option<&str>, cur: &str, kind: &str) -> bool {
    match kind {
        "any" => prev.map(|p| p != cur).unwrap_or(true),
        "rising" => cur == "1" && prev.map(|p| p != "1").unwrap_or(true),
        "falling" => cur == "0" && prev.map(|p| p != "0").unwrap_or(true),
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::translator::ValueKind;
    use std::io::Write;
    use std::time::Instant;

    #[test]
    fn uart_fst_edges() {
        let fst_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/uart_tx/uart_tx.fst"
        );
        if !std::path::Path::new(fst_path).exists() {
            return;
        }

        let mut engine = WaveformEngine::new();
        let meta = engine.open(fst_path).expect("open uart_tx.fst");
        assert!(meta.time_max > 0);
        assert!(meta.num_signals >= 5);

        let hier = engine.hierarchy(None).expect("hierarchy");
        let tx_out = hier
            .signals
            .iter()
            .find(|s| s.name == "tx_out")
            .expect("tx_out signal present");

        let falling = engine
            .edge(EdgeParams {
                signal_id: tx_out.id,
                time: 0,
                direction: "next".into(),
                kind: "falling".into(),
            })
            .expect("find start bit falling edge");
        assert!(falling.found);
        assert_eq!(falling.value.as_deref(), Some("0"));

        let win = engine
            .query_window(QueryWindowParams {
                signal_ids: vec![tx_out.id],
                t_start: meta.time_min,
                t_end: meta.time_max,
                width: 40,
                formats: HashMap::new(),
            })
            .expect("query window");
        assert_eq!(win.tracks.len(), 1);
        assert_eq!(win.tracks[0].cells.len(), 40);
    }

    #[test]
    fn verilator_iverilog_parity() {
        let fst_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/uart_tx/uart_tx.fst"
        );
        let vcd_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/uart_tx/uart_tx_iverilog.vcd"
        );
        if !Path::new(fst_path).exists() || !Path::new(vcd_path).exists() {
            return;
        }

        let count_tx_edges = |path: &str| -> usize {
            let mut eng = WaveformEngine::new();
            eng.open(path).expect("open");
            let hier = eng.hierarchy(None).expect("hier");
            let tx_id = hier
                .signals
                .iter()
                .find(|s| s.name == "tx_out")
                .expect("tx_out")
                .id;
            let mut t = 0u64;
            let mut count = 0usize;
            loop {
                let res = eng
                    .edge(EdgeParams {
                        signal_id: tx_id,
                        time: t,
                        direction: "next".into(),
                        kind: "any".into(),
                    })
                    .expect("edge");
                if !res.found {
                    break;
                }
                count += 1;
                t = res.time.unwrap();
            }
            count
        };

        let fst_edges = count_tx_edges(fst_path);
        let vcd_edges = count_tx_edges(vcd_path);
        assert!(fst_edges >= 10, "expected UART waveform activity");
        assert_eq!(
            fst_edges, vcd_edges,
            "Verilator FST and Icarus VCD must have identical tx_out edge counts"
        );
    }

    #[test]
    fn map_and_clock_measure() {
        let fst_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/uart_tx/uart_tx.fst"
        );
        let map_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/uart_tx/uart_state.map"
        );
        if !Path::new(fst_path).exists() {
            return;
        }

        let mut engine = WaveformEngine::new();
        let meta = engine.open(fst_path).expect("open");
        let loaded = engine.load_mappings(map_path).expect("load uart_state.map");
        assert!(loaded.loaded.contains(&"UART_STATE".to_string()));

        let hier = engine.hierarchy(None).expect("hier");
        let clk_id = hier.signals.iter().find(|s| s.name == "clk").unwrap().id;
        let state_id = hier.signals.iter().find(|s| s.name == "state").unwrap().id;

        let mut formats = HashMap::new();
        formats.insert(state_id.to_string(), "UART_STATE".to_string());

        let v0 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![state_id],
                time: 0,
                formats,
                include_changed: false,
                include_radices: false,
            })
            .expect("value_at");
        assert_eq!(v0.values[0].display, "ST_IDLE");

        let meas = engine
            .measure(MeasureParams {
                t_a: 0,
                t_b: meta.time_max,
                clock_id: Some(clk_id),
            })
            .expect("measure");
        assert_eq!(meas.delta_t, meta.time_max);
        assert!(
            meas.clock_cycles.unwrap_or(0) >= 90,
            "expected ~96 clock cycles in 192 half-cycle sim, got {:?}",
            meas.clock_cycles
        );
    }

    #[test]
    fn vcd_edge_cases() {
        let vcd_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/edge_cases/edge_cases.vcd"
        );
        let mut engine = WaveformEngine::new();
        let meta = engine.open(vcd_path).expect("open edge_cases.vcd");
        assert_eq!(meta.time_max, 30);

        let hier = engine.hierarchy(None).expect("hierarchy");
        let by_name = |n: &str| {
            hier.signals
                .iter()
                .find(|s| s.name == n)
                .unwrap_or_else(|| panic!("missing signal {n}"))
                .id
        };

        let bus8 = by_name("bus8");
        let wide128 = by_name("wide128");
        let gl_net = by_name(r"\gl_net.cell[0]");
        let pll_freq = by_name("pll_freq");
        let glitch = by_name("glitch_sig");

        let v0 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![bus8, gl_net, pll_freq],
                time: 0,
                formats: HashMap::new(),
                include_changed: false,
                include_radices: false,
            })
            .expect("value_at 0");
        assert_eq!(v0.values[0].bin, "xxxxxxxx");
        assert_eq!(v0.values[0].kind, ValueKind::Undef);
        assert_eq!(v0.values[1].bin, "z");
        assert_eq!(v0.values[1].kind, ValueKind::HighImp);
        assert_eq!(v0.values[2].bin, "100");

        let v15 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![bus8, wide128, pll_freq],
                time: 15,
                formats: HashMap::new(),
                include_changed: false,
                include_radices: false,
            })
            .expect("value_at 15");
        assert_eq!(v15.values[0].hex, "0xA5");
        assert_eq!(v15.values[1].hex, "0xDEADBEEF00000001CAFEBABE01234567");
        assert_eq!(v15.values[2].bin, "125.5");

        let v20 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![bus8],
                time: 20,
                formats: HashMap::new(),
                include_changed: false,
                include_radices: false,
            })
            .expect("value_at 20");
        assert_eq!(v20.values[0].bin, "1010zzzz");
        assert_eq!(v20.values[0].hex, "0xAZ");
        assert_eq!(v20.values[0].kind, ValueKind::HighImp);

        let win = engine
            .query_window(QueryWindowParams {
                signal_ids: vec![glitch, pll_freq],
                t_start: 0,
                t_end: 30,
                width: 6,
                formats: HashMap::new(),
            })
            .expect("query glitch + real window");
        assert!(win.tracks[0].cells[2].transitions >= 3);
        assert_eq!(win.tracks[1].var_type, "Real");

        let meas = engine
            .measure(MeasureParams {
                t_a: 5,
                t_b: 10,
                clock_id: None,
            })
            .expect("measure 5ns");
        assert_eq!(meas.delta_t, 5);
        assert_eq!(meas.delta_str, "5.00 ns");
        assert_eq!(meas.freq_str.as_deref(), Some("200.00 MHz"));
    }

    #[test]
    fn overflow_and_corrupt_recovery() {
        let vcd_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/edge_cases/edge_cases.vcd"
        );
        let mut engine = WaveformEngine::new();
        engine.open(vcd_path).expect("open valid vcd");

        // Oversized width rejected cleanly (no OOM)
        assert!(
            engine
                .query_window(QueryWindowParams {
                    signal_ids: vec![1],
                    t_start: 0,
                    t_end: 30,
                    width: MAX_WINDOW_WIDTH + 1,
                    formats: HashMap::new(),
                })
                .is_err()
        );

        // u64::MAX boundary window does not overflow or panic
        let boundary = engine
            .query_window(QueryWindowParams {
                signal_ids: vec![1],
                t_start: u64::MAX - 10,
                t_end: u64::MAX,
                width: 8,
                formats: HashMap::new(),
            })
            .expect("u64::MAX boundary safe");
        assert_eq!(boundary.tracks[0].cells.len(), 8);

        // Zero-span single-timestamp window safe
        let zero_span = engine
            .query_window(QueryWindowParams {
                signal_ids: vec![1],
                t_start: 0,
                t_end: 0,
                width: 0,
                formats: HashMap::new(),
            })
            .expect("zero-span safe");
        assert_eq!(zero_span.tracks[0].cells.len(), 1);

        // Invalid edge kind rejected
        assert!(
            engine
                .edge(EdgeParams {
                    signal_id: 1,
                    time: 0,
                    direction: "next".into(),
                    kind: "typo_rise".into(),
                })
                .is_err()
        );

        // Unknown signal id returns Err, never panics
        assert!(
            engine
                .value_at(ValueAtParams {
                    signal_ids: vec![99_999],
                    time: 0,
                    formats: HashMap::new(),
                    include_changed: false,
                    include_radices: false,
                })
                .is_err()
        );

        // Opening a corrupt/missing file returns Err and preserves previously open waveform
        assert!(engine.open("/nonexistent/corrupt.fst").is_err());
        let still_ok = engine.hierarchy(None).expect("previous session preserved");
        assert_eq!(still_ok.signals.len(), 7);
    }

    #[test]
    fn stress_100k_cycles() {
        // Generate a synthetic 100,000-cycle (200,000-timestep) VCD in scratch dir
        // simulating a quant FPGA order-book pipeline: fast clock, valid strobe, 64-bit seq, 128-bit payload.
        let tmp_dir = std::env::temp_dir();
        let stress_path = tmp_dir.join("vimwave_stress_100k.vcd");
        {
            let f = std::fs::File::create(&stress_path).expect("create stress vcd");
            let mut w = std::io::BufWriter::with_capacity(256 * 1024, f);
            writeln!(
                w,
                "$timescale 1ns $end\n\
                 $scope module orderbook_pipe $end\n\
                 $var wire 1 ! clk $end\n\
                 $var wire 1 \" valid $end\n\
                 $var reg 64 # seq [63:0] $end\n\
                 $var reg 128 $ payload [127:0] $end\n\
                 $upscope $end\n\
                 $enddefinitions $end\n\
                 #0\n\
                 $dumpvars\n\
                 0!\n0\"\nb0 #\nb0 $\n\
                 $end"
            )
            .unwrap();
            let cycles: u64 = 100_000;
            for c in 0..cycles {
                let t_rise = c * 2 + 1;
                let t_fall = c * 2 + 2;
                writeln!(w, "#{t_rise}\n1!").unwrap();
                if c % 10 == 0 {
                    writeln!(w, "1\"\nb{c:b} #").unwrap();
                } else if c % 10 == 1 {
                    writeln!(w, "0\"").unwrap();
                }
                if c % 1000 == 0 {
                    let hi = c.wrapping_mul(0x9E37_79B9_7F4A_7C15);
                    writeln!(w, "b{hi:064b}{c:064b} $").unwrap();
                }
                writeln!(w, "#{t_fall}\n0!").unwrap();
            }
            w.flush().unwrap();
        }

        let mut engine = WaveformEngine::new();
        let t0 = Instant::now();
        let meta = engine
            .open(stress_path.to_str().unwrap())
            .expect("open 100k-cycle stress VCD");
        let open_ms = t0.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(meta.time_max, 200_000);

        let hier = engine.hierarchy(None).unwrap();
        let clk_id = hier.signals.iter().find(|s| s.name == "clk").unwrap().id;
        let all_ids: Vec<u32> = hier.signals.iter().map(|s| s.id).collect();

        // Warm lazy load + measure steady-state LOD redraw
        let _ = engine
            .query_window(QueryWindowParams {
                signal_ids: all_ids.clone(),
                t_start: 0,
                t_end: meta.time_max,
                width: 120,
                formats: HashMap::new(),
            })
            .unwrap();

        let t1 = Instant::now();
        let win = engine
            .query_window(QueryWindowParams {
                signal_ids: all_ids.clone(),
                t_start: 0,
                t_end: meta.time_max,
                width: 120,
                formats: HashMap::new(),
            })
            .unwrap();
        let redraw_ms = t1.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(win.tracks.len(), 4);
        assert_eq!(win.tracks[0].cells.len(), 120);
        // Every coarse column on a 100k-cycle clock must report high transition density
        assert!(win.tracks[0].cells[60].transitions > 1000);

        // Zero-alloc clock cycle measurement over all 100,000 cycles
        let t2 = Instant::now();
        let meas = engine
            .measure(MeasureParams {
                t_a: 0,
                t_b: meta.time_max,
                clock_id: Some(clk_id),
            })
            .unwrap();
        let measure_ms = t2.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(meas.clock_cycles, Some(100_000));
        assert_eq!(meas.delta_str, "200.00 us");

        // Edge jump from midpoint
        let t3 = Instant::now();
        let edge = engine
            .edge(EdgeParams {
                signal_id: clk_id,
                time: 100_000,
                direction: "next".into(),
                kind: "rising".into(),
            })
            .unwrap();
        let edge_ms = t3.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(edge.time, Some(100_001));

        eprintln!(
            "[stress 100k cycles] open={open_ms:.2}ms redraw(4x120)={redraw_ms:.3}ms measure(100k clk)={measure_ms:.3}ms edge={edge_ms:.3}ms"
        );

        let _ = std::fs::remove_file(&stress_path);
    }

    #[test]
    fn settled_delta_cycles() {
        let tmp_dir = std::env::temp_dir();
        let delta_path = tmp_dir.join("vimwave_delta_cycles.vcd");
        // Signal `sig` has multiple assignments at the exact same timestamp (#0: x -> 0; #10: x -> 1)
        std::fs::write(
            &delta_path,
            "$timescale 1ns $end\n\
             $scope module top $end\n\
             $var wire 1 ! sig $end\n\
             $upscope $end\n\
             $enddefinitions $end\n\
             #0\nx!\n0!\n\
             #10\nx!\n1!\n\
             #20\n0!\n",
        )
        .expect("write delta vcd");

        let mut engine = WaveformEngine::new();
        engine
            .open(delta_path.to_str().unwrap())
            .expect("open delta vcd");

        // value_at(0) must return settled '0', NOT unsettled first delta 'x'
        let v0 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![1],
                time: 0,
                formats: HashMap::new(),
                include_changed: false,
                include_radices: false,
            })
            .unwrap();
        assert_eq!(v0.values[0].bin, "0");

        // value_at(10) must return settled '1'
        let v10 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![1],
                time: 10,
                formats: HashMap::new(),
                include_changed: false,
                include_radices: false,
            })
            .unwrap();
        assert_eq!(v10.values[0].bin, "1");

        // edge(next rising from t=0) must land cleanly on t=10 with settled value '1'
        let e = engine
            .edge(EdgeParams {
                signal_id: 1,
                time: 0,
                direction: "next".into(),
                kind: "rising".into(),
            })
            .unwrap();
        assert!(e.found);
        assert_eq!(e.time, Some(10));
        assert_eq!(e.value.as_deref(), Some("1"));

        // include_changed respects settled delta cycles and exact timestamps:
        // t=0 is initial dump -> changed=false; t=5 has no transition -> changed=false;
        // t=10 settles 0 -> 1 -> changed=true; t=20 transitions 1 -> 0 -> changed=true.
        let c0 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![1],
                time: 0,
                formats: HashMap::new(),
                include_changed: true,
                include_radices: false,
            })
            .unwrap();
        assert_eq!(c0.values[0].changed, Some(false));

        let c5 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![1],
                time: 5,
                formats: HashMap::new(),
                include_changed: true,
                include_radices: false,
            })
            .unwrap();
        assert_eq!(c5.values[0].bin, "0");
        assert_eq!(c5.values[0].changed, Some(false));

        let c10 = engine
            .value_at(ValueAtParams {
                signal_ids: vec![1],
                time: 10,
                formats: HashMap::new(),
                include_changed: true,
                include_radices: false,
            })
            .unwrap();
        assert_eq!(c10.values[0].bin, "1");
        assert_eq!(c10.values[0].changed, Some(true));

        let _ = std::fs::remove_file(&delta_path);
    }

    #[test]
    fn scopes_and_radices() {
        let fst_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/uart_tx/uart_tx.fst"
        );
        let vcd_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/uart_tx/uart_tx_iverilog.vcd"
        );
        if !Path::new(fst_path).exists() || !Path::new(vcd_path).exists() {
            return;
        }

        let mut engine = WaveformEngine::new();
        engine.open(fst_path).expect("open uart_tx.fst");
        let scopes = engine.scopes(ScopesParams::default()).expect("scopes");
        assert!(
            scopes.scopes.iter().any(|s| s.scope == "TOP.uart_tx" && s.leaf == "uart_tx" && s.signal_count >= 5),
            "expected TOP.uart_tx scope, got {:?}",
            scopes.scopes
        );
        let root_scopes = engine
            .scopes(ScopesParams {
                parent: Some(String::new()),
                include_empty: false,
            })
            .expect("root scopes");
        assert_eq!(root_scopes.scopes.len(), 1);
        assert_eq!(root_scopes.scopes[0].scope, "TOP");
        assert_eq!(root_scopes.scopes[0].child_scope_count, 1);

        let scoped = engine
            .hierarchy(Some("TOP.uart_tx"))
            .expect("scoped hierarchy");
        assert!(scoped.signals.iter().all(|s| s.full_name.starts_with("TOP.uart_tx.")));
        assert!(scoped.signals.iter().any(|s| s.name == "state"));

        // Verify include_radices populates udec & sdec without affecting default callers
        let state_sig = scoped.signals.iter().find(|s| s.name == "state").unwrap();
        let rad = engine
            .value_at(ValueAtParams {
                signal_ids: vec![state_sig.id],
                time: 0,
                formats: HashMap::new(),
                include_changed: true,
                include_radices: true,
            })
            .expect("value_at with radices");
        assert_eq!(rad.values[0].udec.as_deref(), Some("0"));
        assert_eq!(rad.values[0].sdec.as_deref(), Some("0"));
        assert!(rad.values[0].changed.is_some());

        // Icarus VCD has tb_uart_tx.dut scope
        engine.open(vcd_path).expect("open uart_tx_iverilog.vcd");
        let iv_scopes = engine.scopes(ScopesParams::default()).expect("iv scopes");
        assert!(
            iv_scopes.scopes.iter().any(|s| s.scope == "tb_uart_tx.dut" && s.leaf == "dut"),
            "expected tb_uart_tx.dut scope, got {:?}",
            iv_scopes.scopes
        );
    }

    #[test]
    fn stress_50k_signals() {
        use std::io::{BufWriter, Write};
        use std::time::Instant;

        // Synthesize a realistic 3-level 50,000-signal SoC hierarchy:
        //   soc (0 local vars — pure container!)
        //     └─ cluster_0..4 (5 clusters, 0 local vars each)
        //          └─ lane_000..099 (100 lanes per cluster = 500 leaf scopes)
        //               └─ 100 signals per lane (incl. price, qty, valid, reject_code, sig_00..95)
        let vcd_path = std::env::temp_dir().join("vimwave_50k_soc_hierarchy.vcd");
        {
            let f = std::fs::File::create(&vcd_path).expect("create 50k vcd");
            let mut w = BufWriter::with_capacity(1 << 20, f);
            writeln!(w, "$timescale 1ns $end").unwrap();
            writeln!(w, "$scope module soc $end").unwrap();
            let mut code_num = 0usize;
            let mut mk_id = || -> String {
                let mut n = code_num;
                code_num += 1;
                let mut s = Vec::with_capacity(4);
                loop {
                    s.push((b'!' + (n % 94) as u8) as char);
                    n /= 94;
                    if n == 0 {
                        break;
                    }
                    n -= 1;
                }
                s.into_iter().collect()
            };

            let mut first_id = String::new();
            for c in 0..5 {
                writeln!(w, "$scope module cluster_{c} $end").unwrap();
                for l in 0..100 {
                    writeln!(w, "$scope module lane_{l:03} $end").unwrap();
                    let id_p = mk_id();
                    if first_id.is_empty() {
                        first_id = id_p.clone();
                    }
                    writeln!(w, "$var wire 64 {id_p} price [63:0] $end").unwrap();
                    writeln!(w, "$var wire 32 {} qty [31:0] $end", mk_id()).unwrap();
                    writeln!(w, "$var wire 1 {} valid $end", mk_id()).unwrap();
                    writeln!(w, "$var wire 4 {} reject_code [3:0] $end", mk_id()).unwrap();
                    for k in 0..96 {
                        writeln!(w, "$var wire 8 {} net_{k:02} [7:0] $end", mk_id()).unwrap();
                    }
                    writeln!(w, "$upscope $end").unwrap();
                }
                writeln!(w, "$upscope $end").unwrap();
            }
            writeln!(w, "$upscope $end").unwrap();
            writeln!(w, "$enddefinitions $end").unwrap();
            writeln!(w, "#0\nb0 {first_id}\n#10\nb1010 {first_id}").unwrap();
            w.flush().unwrap();
        }

        let mut engine = WaveformEngine::new();
        let t0 = Instant::now();
        let meta = engine.open(vcd_path.to_str().unwrap()).expect("open 50k vcd");
        let open_ms = t0.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(meta.num_signals, 50_000);

        // 1. Pure container root scope `soc` (signal_count=0, child_scope_count=5, total_signals=50_000)
        let t_root = Instant::now();
        let roots = engine
            .scopes(ScopesParams {
                parent: Some(String::new()),
                include_empty: false,
            })
            .unwrap();
        let root_ms = t_root.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(roots.scopes.len(), 1);
        assert_eq!(roots.scopes[0].scope, "soc");
        assert_eq!(roots.scopes[0].signal_count, 0);
        assert_eq!(roots.scopes[0].child_scope_count, 5);
        assert_eq!(roots.scopes[0].total_signals, 50_000);

        // 2. Tree expansion O(1): soc.cluster_2 -> 100 lanes
        let lanes = engine
            .scopes(ScopesParams {
                parent: Some("soc.cluster_2".to_string()),
                include_empty: false,
            })
            .unwrap();
        assert_eq!(lanes.scopes.len(), 100);
        assert_eq!(lanes.scopes[42].scope, "soc.cluster_2.lane_042");
        assert_eq!(lanes.scopes[42].signal_count, 100);

        // 3. O(K) scoped hierarchy fetch
        let t_hier = Instant::now();
        let lane_sigs = engine.hierarchy(Some("soc.cluster_2.lane_042")).unwrap();
        let hier_ms = t_hier.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(lane_sigs.signals.len(), 100);

        // 4. Bounded top-K search across all 50,000 signals ("price" matches 500, capped at 25)
        let t_srch = Instant::now();
        let res = engine
            .search_signals(SearchSignalsParams {
                query: "price".to_string(),
                scope_prefix: None,
                limit: Some(25),
            })
            .unwrap();
        let srch_ms = t_srch.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(res.total_matches, 500);
        assert!(res.truncated);
        assert_eq!(res.signals.len(), 25);
        assert!(res.signals.iter().all(|s| s.name == "price"));

        // 5. Multi-token fuzzy search ("cluster_2 lane_042 rjct")
        let fuzzy = engine
            .search_signals(SearchSignalsParams {
                query: "cluster_2 lane_042 rjct".to_string(),
                scope_prefix: None,
                limit: Some(10),
            })
            .unwrap();
        assert_eq!(fuzzy.total_matches, 1);
        assert_eq!(fuzzy.signals[0].full_name, "soc.cluster_2.lane_042.reject_code");

        // 6. Sibling-prefix isolation: `soc.cluster_2` must NEVER leak `soc.cluster_20` or sibling clusters
        let scoped_srch = engine
            .search_signals(SearchSignalsParams {
                query: "vld".to_string(),
                scope_prefix: Some("soc.cluster_2".to_string()),
                limit: Some(10),
            })
            .unwrap();
        assert_eq!(scoped_srch.total_matches, 100);
        assert!(scoped_srch.truncated);
        assert!(scoped_srch
            .signals
            .iter()
            .all(|s| s.full_name.starts_with("soc.cluster_2.") && s.name == "valid"));

        // 7. Adversarial search bounds
        assert!(engine
            .search_signals(SearchSignalsParams {
                query: "price".to_string(),
                scope_prefix: None,
                limit: Some(0),
            })
            .is_err());
        assert!(engine
            .search_signals(SearchSignalsParams {
                query: "price".to_string(),
                scope_prefix: None,
                limit: Some(501),
            })
            .is_err());

        println!(
            "[stress 50k signals / 506 scopes] open={open_ms:.2}ms root_scopes={root_ms:.3}ms scoped_hier(100)={hier_ms:.3}ms search(50k->25)={srch_ms:.3}ms"
        );
        assert!(srch_ms < 250.0, "50k fuzzy search too slow: {srch_ms:.2}ms");
        let _ = std::fs::remove_file(&vcd_path);
    }

    #[test]
    fn find_conditions_and_x_z() {
        let fst_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/order_gate/order_gate.fst"
        );
        if std::path::Path::new(fst_path).exists() {
            let mut engine = WaveformEngine::new();
            engine.open(fst_path).expect("open order_gate.fst");

            // Handshake conjunction (valid && ready) forward then backward
            let f1 = engine
                .find(FindParams {
                    expr: "u_bid_lane.s_valid == 1 && u_bid_lane.s_ready == 1".into(),
                    time: 0,
                    direction: "next".into(),
                    preferred_ids: vec![],
                    formats: HashMap::new(),
                })
                .expect("find handshake");
            assert!(f1.found);
            let t1 = f1.time.unwrap();

            let f2 = engine
                .find(FindParams {
                    expr: "u_bid_lane.s_valid == 1 && u_bid_lane.s_ready == 1".into(),
                    time: t1,
                    direction: "next".into(),
                    preferred_ids: vec![],
                    formats: HashMap::new(),
                })
                .expect("find next handshake");
            assert!(f2.found);
            assert!(f2.time.unwrap() > t1);

            let back = engine
                .find(FindParams {
                    expr: "u_bid_lane.s_valid == 1 && u_bid_lane.s_ready == 1".into(),
                    time: f2.time.unwrap(),
                    direction: "prev".into(),
                    preferred_ids: vec![],
                    formats: HashMap::new(),
                })
                .expect("find prev handshake");
            assert!(back.found);
            assert_eq!(back.time.unwrap(), t1);

            // Translator label match via auto-loaded .surfer/mappings/*.map
            let rej = engine
                .find(FindParams {
                    expr: "u_bid_lane.m_reject_code == ERR_COLLAR".into(),
                    time: 0,
                    direction: "next".into(),
                    preferred_ids: vec![],
                    formats: HashMap::new(),
                })
                .expect("find ERR_COLLAR");
            assert!(rej.found, "should find ERR_COLLAR reject via .map");
        }

        // has_x / has_z on edge_cases.vcd
        let vcd_path = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../fixtures/edge_cases/edge_cases.vcd"
        );
        if std::path::Path::new(vcd_path).exists() {
            let mut engine = WaveformEngine::new();
            engine.open(vcd_path).expect("open edge_cases.vcd");
            let hz = engine
                .find(FindParams {
                    expr: "has_z(bus8)".into(),
                    time: 0,
                    direction: "next".into(),
                    preferred_ids: vec![],
                    formats: HashMap::new(),
                })
                .expect("find has_z");
            assert!(hz.found);
        }
    }
}
