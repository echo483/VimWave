//! Zero-allocation tokenized prefix + subsequence fuzzy signal search.
//!
//! Designed for 50k–500k signal FPGA/ASIC hierarchies:
//! - Scans candidate signals with ASCII-folded byte comparisons (zero heap allocations per signal).
//! - Uses a bounded min-heap of size `K = limit` (`O(N log K)` time, `O(K)` auxiliary space)
//!   instead of materializing and sorting all matches.
//! - Deterministic tie-breaking: higher score first, then shorter path, then lower signal `id`.

use std::cmp::{Ordering, Reverse};
use std::collections::BinaryHeap;

use crate::protocol::SignalInfo;

pub const DEFAULT_SEARCH_LIMIT: usize = 100;
pub const MAX_SEARCH_LIMIT: usize = 500;
pub const MAX_SEARCH_QUERY_BYTES: usize = 256;
const MAX_SEARCH_TOKENS: usize = 16;

#[derive(Debug)]
pub struct SearchOutcome {
    pub signals: Vec<SignalInfo>,
    pub total_matches: usize,
    pub truncated: bool,
}

#[derive(Debug, Clone, Copy, Eq, PartialEq)]
struct Candidate {
    score: i64,
    id: u32,
    idx: usize,
}

/// Higher `score` is better; on equal `score`, smaller `id` (earlier traversal order) is better.
impl Ord for Candidate {
    fn cmp(&self, other: &Self) -> Ordering {
        self.score
            .cmp(&other.score)
            .then_with(|| other.id.cmp(&self.id))
    }
}

impl PartialOrd for Candidate {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

/// Returns true iff `full_name` lies strictly inside `scope_prefix` (or its nested sub-scopes).
/// Guards against sibling-prefix collisions (e.g. `top.u0` must NOT match `top.u00.sig`).
#[inline]
pub fn in_scope_subtree(full_name: &str, scope_prefix: &str) -> bool {
    if scope_prefix.is_empty() {
        return true;
    }
    let fb = full_name.as_bytes();
    let pb = scope_prefix.as_bytes();
    fb.len() > pb.len() && fb[pb.len()] == b'.' && &fb[..pb.len()] == pb
}

/// Searches `signals` with AND-tokenized prefix/substring/subsequence fuzzy matching.
pub fn search_signals(
    signals: &[SignalInfo],
    query: &str,
    scope_prefix: Option<&str>,
    limit: usize,
) -> Result<SearchOutcome, String> {
    if limit == 0 || limit > MAX_SEARCH_LIMIT {
        return Err(format!(
            "search limit {limit} out of bounds (must be 1..={MAX_SEARCH_LIMIT})"
        ));
    }
    if query.len() > MAX_SEARCH_QUERY_BYTES {
        return Err(format!(
            "search query length {} exceeds maximum {MAX_SEARCH_QUERY_BYTES}",
            query.len()
        ));
    }

    let prefix = scope_prefix.unwrap_or("").trim_end_matches('.');
    let raw_tokens: Vec<&str> = query.split_whitespace().collect();
    if raw_tokens.len() > MAX_SEARCH_TOKENS {
        return Err(format!(
            "search query has {} tokens (maximum {MAX_SEARCH_TOKENS})",
            raw_tokens.len()
        ));
    }

    // Fast path: empty query lists signals inside `scope_prefix` in canonical traversal order.
    if raw_tokens.is_empty() {
        let mut total_matches = 0usize;
        let mut out = Vec::with_capacity(limit.min(signals.len()));
        for sig in signals {
            if !in_scope_subtree(&sig.full_name, prefix) {
                continue;
            }
            total_matches += 1;
            if out.len() < limit {
                out.push(sig.clone());
            }
        }
        let truncated = total_matches > out.len();
        return Ok(SearchOutcome {
            signals: out,
            total_matches,
            truncated,
        });
    }

    // Pre-fold query tokens to lowercase ASCII bytes once (<= 16 tiny slices).
    let tokens: Vec<Vec<u8>> = raw_tokens
        .iter()
        .map(|t| t.bytes().map(|b| b.to_ascii_lowercase()).collect())
        .collect();

    // Bounded min-heap: `heap.peek()` holds the worst of the top `limit` candidates.
    let mut heap: BinaryHeap<Reverse<Candidate>> = BinaryHeap::with_capacity(limit + 1);
    let mut total_matches = 0usize;

    for (idx, sig) in signals.iter().enumerate() {
        if !in_scope_subtree(&sig.full_name, prefix) {
            continue;
        }
        let Some(score) = score_signal(sig.name.as_bytes(), sig.full_name.as_bytes(), &tokens)
        else {
            continue;
        };
        total_matches += 1;
        let cand = Candidate {
            score,
            id: sig.id,
            idx,
        };
        if heap.len() < limit {
            heap.push(Reverse(cand));
        } else if let Some(&Reverse(worst)) = heap.peek()
            && cand > worst
        {
            heap.pop();
            heap.push(Reverse(cand));
        }
    }

    let mut winners: Vec<Candidate> = heap.into_iter().map(|Reverse(c)| c).collect();
    winners.sort_by(|a, b| b.cmp(a));
    let out: Vec<SignalInfo> = winners
        .into_iter()
        .map(|c| signals[c.idx].clone())
        .collect();
    let truncated = total_matches > out.len();

    Ok(SearchOutcome {
        signals: out,
        total_matches,
        truncated,
    })
}

/// Scores a single signal against all lowercase query tokens with zero heap allocations.
/// Returns `None` if any token fails to match.
#[inline]
fn score_signal(leaf: &[u8], full: &[u8], tokens: &[Vec<u8>]) -> Option<i64> {
    let mut total: i64 = 0;
    for tok in tokens {
        let tok_score = score_token(leaf, full, tok)?;
        total += tok_score;
    }
    // Prefer shorter full paths on equal match tier (capped so brevity never overrides tier).
    total -= (full.len().min(200)) as i64;
    Some(total)
}

#[inline]
fn is_boundary(prev: u8) -> bool {
    matches!(prev, b'.' | b'_' | b'/' | b'[' | b'\\' | b'-')
}

/// Tiers (higher is better):
///   1000 : exact leaf name match (`state` == `state`)
///    700 : leaf prefix match (`clk` -> `clk_cnt`)
///    520 : leaf word-boundary substring (`cnt` -> `clk_cnt`)
///    400 : leaf contiguous substring (`ift` -> `shift_reg`)
///    320 : full-path boundary substring (`u_bid` -> `top.u_bid.price`)
///    240 : full-path contiguous substring
///   40.. : ordered subsequence fuzzy match (leaf boosted over full path)
fn score_token(leaf: &[u8], full: &[u8], tok: &[u8]) -> Option<i64> {
    if tok.is_empty() {
        return Some(0);
    }

    // 1. Exact leaf match
    if leaf.len() == tok.len() && eq_ignore_ascii(leaf, tok) {
        return Some(1000);
    }
    // 2. Leaf prefix match
    if leaf.len() >= tok.len() && eq_ignore_ascii(&leaf[..tok.len()], tok) {
        return Some(700 - (leaf.len() - tok.len()).min(100) as i64);
    }
    // 3/4. Leaf contiguous substring (with boundary bonus)
    if let Some((pos, boundary)) = find_substring_ignore_ascii(leaf, tok) {
        let base = if boundary { 520 } else { 400 };
        return Some(base - (pos.min(60)) as i64);
    }
    // 5/6. Full-path contiguous substring (lets users filter by scope name like `u_bid price`)
    if let Some((pos, boundary)) = find_substring_ignore_ascii(full, tok) {
        let base = if boundary { 320 } else { 240 };
        return Some(base - (pos.min(80)) as i64);
    }
    // 7. Ordered subsequence fuzzy match within a single hierarchy segment
    //    (prevents cross-segment digit theft like "cluster_2" matching "cluster_0.lane_042").
    if let Some(sub) = subsequence_score(leaf, tok) {
        return Some(160 + sub);
    }
    let mut best_seg: Option<i64> = None;
    for seg in full.split(|&b| b == b'.') {
        if let Some(sub) = subsequence_score(seg, tok) {
            best_seg = Some(best_seg.map_or(sub, |prev| prev.max(sub)));
        }
    }
    if let Some(sub) = best_seg {
        return Some(40 + sub);
    }
    None
}

#[inline]
fn eq_ignore_ascii(a: &[u8], b_lower: &[u8]) -> bool {
    a.iter()
        .zip(b_lower.iter())
        .all(|(&x, &y)| x.to_ascii_lowercase() == y)
}

/// Finds the earliest contiguous match of `needle_lower` in `hay`, preferring a word-boundary hit.
fn find_substring_ignore_ascii(hay: &[u8], needle_lower: &[u8]) -> Option<(usize, bool)> {
    let n = needle_lower.len();
    if n == 0 || n > hay.len() {
        return None;
    }
    let first = needle_lower[0];
    let mut first_non_boundary: Option<usize> = None;

    for i in 0..=(hay.len() - n) {
        if hay[i].to_ascii_lowercase() == first && eq_ignore_ascii(&hay[i..i + n], needle_lower) {
            let at_boundary = i == 0 || is_boundary(hay[i - 1]);
            if at_boundary {
                return Some((i, true));
            }
            if first_non_boundary.is_none() {
                first_non_boundary = Some(i);
            }
        }
    }
    first_non_boundary.map(|pos| (pos, false))
}

/// Ordered subsequence match (`"vld"` -> `"valid"`, `"shreg"` -> `"shift_reg"`).
/// Rewards consecutive runs and word-boundary matches; penalizes wide gaps.
fn subsequence_score(hay: &[u8], needle_lower: &[u8]) -> Option<i64> {
    if needle_lower.len() > hay.len() {
        return None;
    }
    let mut ni = 0usize;
    let mut score: i64 = 0;
    let mut prev_match: Option<usize> = None;

    for (hi, &hb) in hay.iter().enumerate() {
        if hb.to_ascii_lowercase() == needle_lower[ni] {
            if hi == 0 || is_boundary(hay[hi - 1]) {
                score += 12;
            }
            if let Some(pm) = prev_match {
                if hi == pm + 1 {
                    score += 10; // consecutive char bonus
                } else {
                    score -= ((hi - pm - 1).min(8)) as i64;
                }
            }
            prev_match = Some(hi);
            ni += 1;
            if ni == needle_lower.len() {
                return Some(score.max(0));
            }
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mk_sig(id: u32, full_name: &str) -> SignalInfo {
        let name = full_name
            .rsplit('.')
            .next()
            .unwrap_or(full_name)
            .to_string();
        SignalInfo {
            id,
            full_name: full_name.to_string(),
            name,
            width: 8,
            var_type: "Logic".to_string(),
        }
    }

    #[test]
    fn ranks_exact_prefix_boundary_and_fuzzy_tokens_deterministically() {
        let sigs = vec![
            mk_sig(1, "top.u_bid.order_valid_q"),
            mk_sig(2, "top.u_bid.valid"),
            mk_sig(3, "top.u_bid.valid_out"),
            mk_sig(4, "top.u_ask.valid"),
            mk_sig(5, "top.u_bid.v_latched_d"),
            mk_sig(6, "top.u_bid0.valid"),
        ];

        // Exact leaf beats leaf prefix, which beats boundary substring
        let res = search_signals(&sigs, "valid", Some("top.u_bid"), 10).unwrap();
        let names: Vec<&str> = res.signals.iter().map(|s| s.full_name.as_str()).collect();
        assert_eq!(
            names,
            vec![
                "top.u_bid.valid",
                "top.u_bid.valid_out",
                "top.u_bid.order_valid_q",
            ],
            "top.u_bid0 must NOT match scope_prefix top.u_bid"
        );

        // Multi-token AND across scope + fuzzy subsequence ("ask vld")
        let ask = search_signals(&sigs, "ask vld", None, 10).unwrap();
        assert_eq!(ask.total_matches, 1);
        assert_eq!(ask.signals[0].full_name, "top.u_ask.valid");

        // Cross-segment digit theft guard: "lane_2" must NOT steal '2' from `buf_2` in `lane_0`
        let lanes = vec![
            mk_sig(1, "top.lane_0.tx_buf_2"),
            mk_sig(2, "top.lane_2.tx_buf_0"),
        ];
        let l2 = search_signals(&lanes, "lane_2 buf", None, 10).unwrap();
        assert_eq!(l2.total_matches, 1);
        assert_eq!(l2.signals[0].full_name, "top.lane_2.tx_buf_0");
    }

    #[test]
    fn handles_escaped_gl_identifiers_and_enforces_bounds() {
        let sigs = vec![
            mk_sig(1, r"tb.\gl_net.cell[0]"),
            mk_sig(2, r"tb.\gl_net.cell[1]"),
        ];
        // Note: `in_scope_subtree` uses `full_name` prefix; escaped names still match by query.
        let r = search_signals(&sigs, "cell[0]", None, 10).unwrap();
        assert_eq!(r.signals.len(), 1);
        assert_eq!(r.signals[0].id, 1);

        // Adversarial bounds checks
        assert!(search_signals(&sigs, "a", None, 0).is_err());
        assert!(search_signals(&sigs, "a", None, MAX_SEARCH_LIMIT + 1).is_err());
        let huge_query = "a".repeat(MAX_SEARCH_QUERY_BYTES + 1);
        assert!(search_signals(&sigs, &huge_query, None, 10).is_err());
        let too_many_tokens = vec!["x"; MAX_SEARCH_TOKENS + 1].join(" ");
        assert!(search_signals(&sigs, &too_many_tokens, None, 10).is_err());
    }
}
