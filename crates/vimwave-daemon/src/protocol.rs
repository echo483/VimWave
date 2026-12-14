use std::collections::HashMap;

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::translator::ValueKind;

#[derive(Debug, Deserialize)]
pub struct RpcRequest {
    pub jsonrpc: String,
    pub id: Option<Value>,
    pub method: String,
    #[serde(default)]
    pub params: Value,
}

#[derive(Debug, Serialize)]
pub struct RpcResponse {
    pub jsonrpc: &'static str,
    pub id: Value,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub result: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<RpcError>,
}

#[derive(Debug, Serialize)]
pub struct RpcError {
    pub code: i32,
    pub message: String,
}

impl RpcResponse {
    pub fn ok(id: Value, result: Value) -> Self {
        Self {
            jsonrpc: "2.0",
            id,
            result: Some(result),
            error: None,
        }
    }

    pub fn err(id: Value, code: i32, message: impl Into<String>) -> Self {
        Self {
            jsonrpc: "2.0",
            id,
            result: None,
            error: Some(RpcError {
                code,
                message: message.into(),
            }),
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct OpenParams {
    pub path: String,
}

#[derive(Debug, Serialize)]
pub struct OpenResult {
    pub path: String,
    pub timescale: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub sample_rate_hz: Option<u64>,
    pub time_min: u64,
    pub time_max: u64,
    pub num_steps: usize,
    pub num_signals: usize,
    pub translators: Vec<String>,
}

#[derive(Debug, Serialize, Clone)]
pub struct SignalInfo {
    pub id: u32,
    pub full_name: String,
    pub name: String,
    pub width: u32,
    pub var_type: String,
}

#[derive(Debug, Default, Deserialize)]
pub struct HierarchyParams {
    #[serde(default)]
    pub scope: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct HierarchyResult {
    pub signals: Vec<SignalInfo>,
}

#[derive(Debug, Default, Deserialize)]
pub struct ScopesParams {
    /// Optional parent scope filter:
    /// - `None`: returns all scopes (populated only unless `include_empty = true`).
    /// - `Some("")`: returns root-level scopes (including container scopes).
    /// - `Some("top.u_foo")`: returns immediate child scopes of `"top.u_foo"`.
    #[serde(default)]
    pub parent: Option<String>,
    #[serde(default)]
    pub include_empty: bool,
}

#[derive(Debug, Serialize, Clone)]
pub struct ScopeInfo {
    pub scope: String,
    pub parent: String,
    pub leaf: String,
    pub signal_count: usize,
    pub child_scope_count: usize,
    pub total_signals: usize,
}

#[derive(Debug, Serialize)]
pub struct ScopesResult {
    pub scopes: Vec<ScopeInfo>,
}

#[derive(Debug, Default, Deserialize)]
pub struct SearchSignalsParams {
    #[serde(default)]
    pub query: String,
    #[serde(default)]
    pub scope_prefix: Option<String>,
    #[serde(default)]
    pub limit: Option<usize>,
}

#[derive(Debug, Serialize)]
pub struct SearchSignalsResult {
    pub total_matches: usize,
    pub truncated: bool,
    pub signals: Vec<SignalInfo>,
}

#[derive(Debug, Deserialize)]
pub struct QueryWindowParams {
    pub signal_ids: Vec<u32>,
    pub t_start: u64,
    pub t_end: u64,
    pub width: usize,
    /// Optional per-signal format/translator name (keyed by stringified signal id).
    #[serde(default)]
    pub formats: HashMap<String, String>,
}

#[derive(Debug, Serialize)]
pub struct WindowCell {
    pub start_val: String,
    pub end_val: String,
    pub display: String,
    pub kind: ValueKind,
    pub transitions: u32,
}

#[derive(Debug, Serialize)]
pub struct TrackWindow {
    pub id: u32,
    pub name: String,
    pub full_name: String,
    pub width: u32,
    pub var_type: String,
    pub format: String,
    pub cells: Vec<WindowCell>,
}

#[derive(Debug, Serialize)]
pub struct QueryWindowResult {
    pub t_start: u64,
    pub t_end: u64,
    pub width: usize,
    pub tracks: Vec<TrackWindow>,
}

#[derive(Debug, Deserialize)]
pub struct ValueAtParams {
    pub signal_ids: Vec<u32>,
    pub time: u64,
    #[serde(default)]
    pub formats: HashMap<String, String>,
    #[serde(default)]
    pub include_changed: bool,
    #[serde(default)]
    pub include_radices: bool,
}

#[derive(Debug, Serialize)]
pub struct SignalSample {
    pub id: u32,
    pub name: String,
    pub width: u32,
    pub bin: String,
    pub hex: String,
    pub display: String,
    pub kind: ValueKind,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub changed: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub udec: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub sdec: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct ValueAtResult {
    pub time: u64,
    pub values: Vec<SignalSample>,
}

#[derive(Debug, Deserialize)]
pub struct EdgeParams {
    pub signal_id: u32,
    pub time: u64,
    pub direction: String, // "next" | "prev"
    #[serde(default = "default_edge_kind")]
    pub kind: String, // "any" | "rising" | "falling"
}

fn default_edge_kind() -> String {
    "any".to_string()
}

#[derive(Debug, Serialize)]
pub struct EdgeResult {
    pub found: bool,
    pub time: Option<u64>,
    pub value: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct MeasureParams {
    pub t_a: u64,
    pub t_b: u64,
    #[serde(default)]
    pub clock_id: Option<u32>,
}

#[derive(Debug, Serialize)]
pub struct MeasureResult {
    pub t_a: u64,
    pub t_b: u64,
    pub delta_t: u64,
    pub delta_str: String,
    pub freq_str: Option<String>,
    pub clock_cycles: Option<u64>,
}

#[derive(Debug, Default, Deserialize)]
pub struct TranslatorsParams {
    /// Optional signal bit-width to filter compatible translators (e.g. `Bits = N` `.map` files).
    #[serde(default)]
    pub width: Option<u32>,
}

#[derive(Debug, Deserialize)]
pub struct LoadMappingsParams {
    pub path: String,
}

#[derive(Debug, Serialize)]
pub struct LoadMappingsResult {
    pub loaded: Vec<String>,
    pub translators: Vec<String>,
}

#[derive(Debug, Deserialize)]
pub struct FindParams {
    pub expr: String,
    pub time: u64,
    #[serde(default = "default_find_dir")]
    pub direction: String, // "next" | "prev"
    #[serde(default)]
    pub preferred_ids: Vec<u32>,
    #[serde(default)]
    pub formats: HashMap<String, String>,
}

fn default_find_dir() -> String {
    "next".to_string()
}

#[derive(Debug, Serialize)]
pub struct FindResult {
    pub found: bool,
    pub time: Option<u64>,
    pub expr: String,
    pub resolved: Vec<String>,
}
