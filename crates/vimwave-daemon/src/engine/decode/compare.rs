//! Strict first divergence. One reference load per explicit comparison, no work on redraw.
use super::{Event, WaveformEngine, pin_count};
use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    path: String,
    observed: Vec<String>,
    expected: Option<Vec<String>>,
    // One-based event ordinals, reference first. Never infer offsets from matching data.
    from: Option<[usize; 2]>,
    count: Option<usize>,
}

#[derive(Serialize)]
pub struct Report {
    status: &'static str,
    matched: usize,
    expected: Evidence,
    observed: Evidence,
}

#[derive(Serialize)]
struct Evidence {
    ordinal: usize,
    total: usize,
    event: Option<Event>,
    before: Option<String>,
    after: Option<String>,
    scale: String,
    cs_start: bool,
    cs_end: bool,
}

fn evidence(events: &[Event], pos: usize, scale: String) -> Evidence {
    let event = events.get(pos);
    Evidence {
        ordinal: pos + 1,
        total: events.len(),
        event: event.cloned(),
        scale,
        before: pos
            .checked_sub(1)
            .and_then(|i| events.get(i))
            .map(|e| e.label.clone()),
        after: events.get(pos + 1).map(|e| e.label.clone()),
        cs_start: event.is_some_and(|e| e.cs_start),
        cs_end: event.is_some_and(|e| e.cs_end),
    }
}

fn first(
    expected: &[Event],
    observed: &[Event],
    limit: Option<usize>,
    spi: bool,
) -> (&'static str, usize) {
    let n = limit.unwrap_or_else(|| expected.len().max(observed.len()));
    if n == 0 {
        return ("empty", 0);
    }
    for i in 0..n {
        let (a, b) = match (expected.get(i), observed.get(i)) {
            (None, None) => return ("both short", i),
            (None, _) => return ("extra observed", i),
            (_, None) => return ("missing observed", i),
            (Some(a), Some(b)) => (a, b),
        };
        if a.error || b.error {
            return ("decode fault", i);
        }
        if a.label != b.label {
            return ("value", i);
        }
        if spi {
            if (a.cs_start, a.cs_end) != (b.cs_start, b.cs_end) {
                return ("CS boundary", i);
            }
            if !a.cs_end && (i + 1 == expected.len() || i + 1 == observed.len()) {
                return ("unclosed CS", i);
            }
        }
    }
    ("match", n)
}

impl WaveformEngine {
    pub fn compare(&mut self, r: Request) -> Result<Report, String> {
        let args = r.expected.as_ref().unwrap_or(&r.observed);
        let pins = pin_count(args)?;
        if pins != pin_count(&r.observed)? || args[0] != r.observed[0] {
            return Err("use the same protocol and number of data lines on both sides".into());
        }
        let [a, b] = r.from.unwrap_or([1, 1]);
        if a == 0 || b == 0 || r.count == Some(0) {
            return Err("event numbers and count must be positive".into());
        }
        let mut reference = WaveformEngine::new();
        let meta = reference.open(&r.path)?;
        let expected = &reference
            .index(args)
            .map_err(|e| format!("reference: {e}"))?
            .events;
        let scale = self
            .waveform
            .as_ref()
            .and_then(|wf| wf.rate)
            .map(|hz| format!("samples @ {hz} Hz"))
            .or_else(|| self.timescale.map(super::super::format_timescale))
            .unwrap_or_else(|| "ticks".into());
        let observed = &self.index(&r.observed)?.events;
        if a > expected.len().max(1) || b > observed.len().max(1) {
            return Err(format!(
                "anchor outside decoded streams ({} expected, {} observed)",
                expected.len(),
                observed.len()
            ));
        }
        let (status, matched) = first(
            &expected[a - 1..],
            &observed[b - 1..],
            r.count,
            args[0] == "spi",
        );
        // On success show the last checked pair, never an unchecked byte beyond --count.
        let offset = if status == "match" {
            matched - 1
        } else {
            matched
        };
        Ok(Report {
            status,
            matched,
            expected: evidence(expected, a - 1 + offset, meta.timescale),
            observed: evidence(observed, b - 1 + offset, scale),
        })
    }
}
