use std::collections::HashMap;

use wellen::{Signal, TimeTableIdx};

use crate::protocol::SignalInfo;
use crate::translator::{TranslatorRegistry, parse_map_bits, pattern_matches};

const MAX_CLAUSES: usize = 16;

#[derive(Debug, Clone)]
pub enum Predicate {
    Eq(MatchValue),
    Neq(MatchValue),
    HasX,
    HasZ,
}

#[derive(Debug, Clone)]
pub enum MatchValue {
    /// Bitstring pattern (normalized lowercase, supports x/z/?).
    Bits(String),
    /// Symbolic label matched via a loaded `.map` translator.
    Label(String),
}

#[derive(Debug, Clone)]
pub struct Clause {
    pub signal_query: String,
    pub pred: Predicate,
}

/// Parses a condition expression like:
///   `valid == 1 && ready == 1`
///   `u_bid_lane.state == ST_REJECT && has_x(data)`
///   `tx_out != 1`
pub fn parse_expr(expr: &str) -> Result<Vec<Clause>, String> {
    let trimmed = expr.trim();
    if trimmed.is_empty() {
        return Err("empty find expression".to_string());
    }

    let mut clauses = Vec::new();
    for part in trimmed.split("&&") {
        let p = part.trim();
        if p.is_empty() {
            return Err(format!("empty clause in expression '{expr}'"));
        }
        if clauses.len() >= MAX_CLAUSES {
            return Err(format!("too many clauses (max {MAX_CLAUSES})"));
        }
        clauses.push(parse_clause(p)?);
    }
    Ok(clauses)
}

fn parse_clause(s: &str) -> Result<Clause, String> {
    if let Some(inner) = strip_call(s, "has_x") {
        return Ok(Clause {
            signal_query: inner.to_string(),
            pred: Predicate::HasX,
        });
    }
    if let Some(inner) = strip_call(s, "has_z") {
        return Ok(Clause {
            signal_query: inner.to_string(),
            pred: Predicate::HasZ,
        });
    }

    if let Some((lhs, rhs)) = s.split_once("!=") {
        let sig = lhs.trim();
        let val = rhs.trim();
        if sig.is_empty() || val.is_empty() {
            return Err(format!("malformed clause '{s}'"));
        }
        return Ok(Clause {
            signal_query: sig.to_string(),
            pred: Predicate::Neq(parse_match_value(val)),
        });
    }
    if let Some((lhs, rhs)) = s.split_once("==") {
        let sig = lhs.trim();
        let val = rhs.trim();
        if sig.is_empty() || val.is_empty() {
            return Err(format!("malformed clause '{s}'"));
        }
        return Ok(Clause {
            signal_query: sig.to_string(),
            pred: Predicate::Eq(parse_match_value(val)),
        });
    }
    if let Some((lhs, rhs)) = s.split_once('=') {
        let sig = lhs.trim();
        let val = rhs.trim();
        if sig.is_empty() || val.is_empty() {
            return Err(format!("malformed clause '{s}'"));
        }
        return Ok(Clause {
            signal_query: sig.to_string(),
            pred: Predicate::Eq(parse_match_value(val)),
        });
    }

    Err(format!(
        "invalid clause '{s}' (expected 'sig == val', 'sig != val', 'has_x(sig)', or 'has_z(sig)')"
    ))
}

fn strip_call<'a>(s: &'a str, fn_name: &str) -> Option<&'a str> {
    let rest = s.strip_prefix(fn_name)?.trim_start();
    let inner = rest.strip_prefix('(')?.strip_suffix(')')?.trim();
    if inner.is_empty() { None } else { Some(inner) }
}

fn parse_match_value(raw: &str) -> MatchValue {
    let unquoted = raw
        .strip_prefix('"')
        .and_then(|s| s.strip_suffix('"'))
        .or_else(|| raw.strip_prefix('\'').and_then(|s| s.strip_suffix('\'')))
        .unwrap_or(raw);
    if let Ok(bits) = parse_map_bits(unquoted) {
        MatchValue::Bits(bits)
    } else {
        MatchValue::Label(unquoted.to_string())
    }
}

/// Resolves a signal query against the waveform hierarchy.
/// Priority:
/// 1. Exact `full_name`
/// 2. Suffix `.query` or exact leaf `name` among `preferred_ids` (watched signals)
/// 3. Unique suffix `.query` or leaf `name` across the hierarchy (falls back to first match)
pub fn resolve_signal<'a>(
    query: &str,
    signals: &'a [SignalInfo],
    preferred_ids: &[u32],
) -> Result<&'a SignalInfo, String> {
    if let Some(exact) = signals.iter().find(|s| s.full_name == query) {
        return Ok(exact);
    }

    let suffix = format!(".{query}");
    let matches_q = |s: &SignalInfo| s.name == query || s.full_name.ends_with(&suffix);

    if !preferred_ids.is_empty() {
        for &pid in preferred_ids {
            if let Some(s) = signals.iter().find(|s| s.id == pid && matches_q(s)) {
                return Ok(s);
            }
        }
    }

    if let Some(s) = signals.iter().find(|s| matches_q(s)) {
        return Ok(s);
    }

    Err(format!("signal not found: '{query}'"))
}

pub struct BoundClause<'a> {
    pub info: &'a SignalInfo,
    pub sig: &'a Signal,
    pub pred: &'a Predicate,
    pub format: Option<String>,
}

/// Evaluates a predicate against a raw bitstring value (and optional translator label).
fn eval_pred(
    clause: &BoundClause<'_>,
    raw: &str,
    translators: &TranslatorRegistry,
) -> bool {
    match clause.pred {
        Predicate::HasX => raw.bytes().any(|b| matches!(b, b'x' | b'X' | b'u' | b'U')),
        Predicate::HasZ => raw.bytes().any(|b| matches!(b, b'z' | b'Z')),
        Predicate::Eq(mv) => matches_val(clause, raw, mv, translators),
        Predicate::Neq(mv) => !matches_val(clause, raw, mv, translators),
    }
}

fn matches_val(
    clause: &BoundClause<'_>,
    raw: &str,
    mv: &MatchValue,
    translators: &TranslatorRegistry,
) -> bool {
    match mv {
        MatchValue::Bits(pat) => pattern_matches(pat, raw),
        MatchValue::Label(label) => {
            if let Some(fmt) = &clause.format {
                let tr = translators.translate(fmt, raw, clause.info.width);
                if tr.text.eq_ignore_ascii_case(label) {
                    return true;
                }
            }
            // Also check any width-compatible custom .map translator
            for name in translators.names_for_width(clause.info.width) {
                if matches!(
                    name.as_str(),
                    "hex" | "bin" | "udec" | "sdec" | "be_hex" | "ascii"
                ) {
                    continue;
                }
                let tr = translators.translate(&name, raw, clause.info.width);
                if tr.text.eq_ignore_ascii_case(label) {
                    return true;
                }
            }
            raw.eq_ignore_ascii_case(label)
        }
    }
}

/// Finds the next or previous timestamp where all `clauses` hold simultaneously,
/// using a k-way event-merge over `wellen::Signal::time_indices()`.
pub fn find_time(
    clauses: &[BoundClause<'_>],
    tt: &[u64],
    from_time: u64,
    direction: &str,
    translators: &TranslatorRegistry,
) -> Result<Option<u64>, String> {
    if clauses.is_empty() || tt.is_empty() {
        return Ok(None);
    }

    match direction {
        "next" => Ok(find_next(clauses, tt, from_time, translators)),
        "prev" => Ok(find_prev(clauses, tt, from_time, translators)),
        other => Err(format!("invalid direction '{other}' (expected 'next' or 'prev')")),
    }
}

fn find_next(
    clauses: &[BoundClause<'_>],
    tt: &[u64],
    from_time: u64,
    translators: &TranslatorRegistry,
) -> Option<u64> {
    let start_idx = tt.partition_point(|&t| t <= from_time) as TimeTableIdx;
    if (start_idx as usize) >= tt.len() {
        return None;
    }

    let k = clauses.len();
    let mut cursors: Vec<usize> = Vec::with_capacity(k);
    let mut vals: Vec<String> = Vec::with_capacity(k);

    for c in clauses {
        let indices = c.sig.time_indices();
        let pos = indices.partition_point(|&ti| ti < start_idx);
        let init_val = if pos > 0 {
            c.sig.data().get_value_at(pos - 1).to_string()
        } else {
            "x".to_string()
        };
        cursors.push(pos);
        vals.push(init_val);
    }

    loop {
        let mut min_ti: Option<TimeTableIdx> = None;
        for (i, c) in clauses.iter().enumerate() {
            let indices = c.sig.time_indices();
            if cursors[i] < indices.len() {
                let ti = indices[cursors[i]];
                min_ti = Some(min_ti.map_or(ti, |m| m.min(ti)));
            }
        }
        let next_ti = min_ti?;

        // Advance all signals with transitions at `next_ti` to their final settled delta entry.
        for (i, c) in clauses.iter().enumerate() {
            let indices = c.sig.time_indices();
            if cursors[i] < indices.len() && indices[cursors[i]] == next_ti {
                let mut end = cursors[i];
                while end + 1 < indices.len() && indices[end + 1] == next_ti {
                    end += 1;
                }
                vals[i] = c.sig.data().get_value_at(end).to_string();
                cursors[i] = end + 1;
            }
        }

        if clauses
            .iter()
            .enumerate()
            .all(|(i, c)| eval_pred(c, &vals[i], translators))
        {
            return tt.get(next_ti as usize).copied();
        }
    }
}

fn find_prev(
    clauses: &[BoundClause<'_>],
    tt: &[u64],
    from_time: u64,
    translators: &TranslatorRegistry,
) -> Option<u64> {
    let limit_idx = tt.partition_point(|&t| t < from_time);
    if limit_idx == 0 {
        return None;
    }
    let max_idx = (limit_idx - 1) as TimeTableIdx;

    let k = clauses.len();
    // For each signal, `cursors[i]` is the count of entries with `ti <= max_idx`.
    let mut cursors: Vec<usize> = Vec::with_capacity(k);
    for c in clauses {
        let indices = c.sig.time_indices();
        cursors.push(indices.partition_point(|&ti| ti <= max_idx));
    }

    loop {
        let mut max_ti: Option<TimeTableIdx> = None;
        for (i, c) in clauses.iter().enumerate() {
            if cursors[i] > 0 {
                let ti = c.sig.time_indices()[cursors[i] - 1];
                max_ti = Some(max_ti.map_or(ti, |m| m.max(ti)));
            }
        }
        let cur_ti = max_ti?;

        // Evaluate settled values of all k signals at `cur_ti`.
        let mut all_ok = true;
        for (i, c) in clauses.iter().enumerate() {
            let val = if cursors[i] > 0 {
                c.sig.data().get_value_at(cursors[i] - 1).to_string()
            } else {
                "x".to_string()
            };
            if !eval_pred(c, &val, translators) {
                all_ok = false;
                break;
            }
        }
        if all_ok {
            return tt.get(cur_ti as usize).copied();
        }

        // Step backward past all delta-cycle entries at `cur_ti`.
        for (i, c) in clauses.iter().enumerate() {
            let indices = c.sig.time_indices();
            while cursors[i] > 0 && indices[cursors[i] - 1] == cur_ti {
                cursors[i] -= 1;
            }
        }
    }
}

pub fn build_format_map(formats: &HashMap<String, String>, id: u32) -> Option<String> {
    formats.get(&id.to_string()).cloned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_clauses_ok() {
        let c = parse_expr("valid == 1 && ready != 0 && has_x(data) && has_z(bus)").unwrap();
        assert_eq!(c.len(), 4);
        assert_eq!(c[0].signal_query, "valid");
        assert!(matches!(c[0].pred, Predicate::Eq(MatchValue::Bits(_))));
        assert!(matches!(c[1].pred, Predicate::Neq(MatchValue::Bits(_))));
        assert!(matches!(c[2].pred, Predicate::HasX));
        assert!(matches!(c[3].pred, Predicate::HasZ));
    }

    #[test]
    fn parse_rejects_bad_expr() {
        assert!(parse_expr("").is_err());
        assert!(parse_expr("valid").is_err());
        assert!(parse_expr("has_x()").is_err());
    }
}
