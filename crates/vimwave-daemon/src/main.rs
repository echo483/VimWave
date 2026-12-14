mod bench;
mod engine;
mod find;
mod protocol;
mod search;
mod sigrok;
mod translator;

use std::io::{self, BufRead, Write};
use std::panic::{self, AssertUnwindSafe};

use serde_json::{Value, json};

use crate::engine::WaveformEngine;
use crate::protocol::{
    EdgeParams, FindParams, HierarchyParams, LoadMappingsParams, MeasureParams, OpenParams,
    QueryWindowParams, RpcRequest, RpcResponse, ScopesParams, SearchSignalsParams,
    TranslatorsParams, ValueAtParams,
};

/// Upper bound on a single NDJSON request line (16 MiB) to guard against OOM on malformed streams.
const MAX_RPC_LINE_BYTES: usize = 16 * 1024 * 1024;

fn main() {
    if std::env::args().any(|a| a == "--bench") {
        bench::run();
        return;
    }

    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut reader = stdin.lock();
    let mut out = io::BufWriter::new(stdout.lock());
    let mut engine = WaveformEngine::new();
    let mut buf = Vec::with_capacity(4096);

    loop {
        buf.clear();
        let n = match read_bounded_line(&mut reader, &mut buf, MAX_RPC_LINE_BYTES) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::InvalidData => {
                let resp = RpcResponse::err(Value::Null, -32600, e.to_string());
                let _ = write_response(&mut out, &resp);
                continue;
            }
            Err(e) => {
                eprintln!("vimwave-daemon stdin error: {e}");
                break;
            }
        };

        let Ok(line) = std::str::from_utf8(&buf[..n]) else {
            let resp = RpcResponse::err(Value::Null, -32700, "parse error: invalid UTF-8");
            let _ = write_response(&mut out, &resp);
            continue;
        };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        let req: RpcRequest = match serde_json::from_str(trimmed) {
            Ok(r) => r,
            Err(e) => {
                let resp = RpcResponse::err(Value::Null, -32700, format!("parse error: {e}"));
                let _ = write_response(&mut out, &resp);
                continue;
            }
        };

        let id = req.id.unwrap_or(Value::Null);
        if req.jsonrpc != "2.0" {
            let resp = RpcResponse::err(id, -32600, "invalid request: jsonrpc must be '2.0'");
            let _ = write_response(&mut out, &resp);
            continue;
        }

        let id_fallback = id.clone();
        let resp = match panic::catch_unwind(AssertUnwindSafe(|| {
            handle_request(&mut engine, id, &req.method, req.params)
        })) {
            Ok(r) => r,
            Err(_) => RpcResponse::err(
                id_fallback,
                -32603,
                "internal daemon panic caught (session preserved)",
            ),
        };

        if let Err(e) = write_response(&mut out, &resp) {
            eprintln!("vimwave-daemon stdout error: {e}");
            break;
        }
    }
}

fn read_bounded_line(
    reader: &mut impl BufRead,
    out: &mut Vec<u8>,
    max_bytes: usize,
) -> io::Result<usize> {
    let mut total = 0usize;
    let mut overflowed = false;
    loop {
        let avail = reader.fill_buf()?;
        if avail.is_empty() {
            break;
        }
        let nl_pos = avail.iter().position(|&b| b == b'\n');
        let take = nl_pos.map(|i| i + 1).unwrap_or(avail.len());

        if !overflowed {
            if total.saturating_add(take) <= max_bytes {
                out.extend_from_slice(&avail[..take]);
                total += take;
            } else {
                overflowed = true;
                out.clear();
            }
        }
        reader.consume(take);
        if nl_pos.is_some() {
            break;
        }
    }
    if overflowed {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("RPC line exceeded limit of {max_bytes} bytes"),
        ));
    }
    Ok(total)
}

fn write_response(out: &mut impl Write, resp: &RpcResponse) -> io::Result<()> {
    serde_json::to_writer(&mut *out, resp)?;
    out.write_all(b"\n")?;
    out.flush()
}

fn handle_request(
    engine: &mut WaveformEngine,
    id: Value,
    method: &str,
    params: Value,
) -> RpcResponse {
    let res: Result<Value, String> = match method {
        "ping" => Ok(json!({ "status": "ok", "version": env!("CARGO_PKG_VERSION") })),
        "wave/open" => serde_json::from_value::<OpenParams>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.open(&p.path))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/reload" => engine
            .reload()
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/hierarchy" => {
            let parsed = if params.is_null() {
                Ok(HierarchyParams::default())
            } else {
                serde_json::from_value::<HierarchyParams>(params)
                    .map_err(|e| format!("invalid params: {e}"))
            };
            parsed
                .and_then(|p| engine.hierarchy(p.scope.as_deref()))
                .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string()))
        }
        "wave/scopes" => {
            let parsed = if params.is_null() {
                Ok(ScopesParams::default())
            } else {
                serde_json::from_value::<ScopesParams>(params)
                    .map_err(|e| format!("invalid params: {e}"))
            };
            parsed
                .and_then(|p| engine.scopes(p))
                .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string()))
        }
        "wave/search_signals" => {
            let parsed = if params.is_null() {
                Ok(SearchSignalsParams::default())
            } else {
                serde_json::from_value::<SearchSignalsParams>(params)
                    .map_err(|e| format!("invalid params: {e}"))
            };
            parsed
                .and_then(|p| engine.search_signals(p))
                .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string()))
        }
        "wave/compare" => serde_json::from_value::<engine::decode::compare::Request>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.compare(p))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/decode" => serde_json::from_value::<engine::decode::Request>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.decode(p))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/query_window" => serde_json::from_value::<QueryWindowParams>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.query_window(p))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/value_at" => serde_json::from_value::<ValueAtParams>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.value_at(p))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/edge" => serde_json::from_value::<EdgeParams>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.edge(p))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/measure" => serde_json::from_value::<MeasureParams>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.measure(p))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/find" => serde_json::from_value::<FindParams>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.find(p))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/load_mappings" => serde_json::from_value::<LoadMappingsParams>(params)
            .map_err(|e| format!("invalid params: {e}"))
            .and_then(|p| engine.load_mappings(&p.path))
            .and_then(|r| serde_json::to_value(r).map_err(|e| e.to_string())),
        "wave/translators" => {
            let parsed = if params.is_null() {
                Ok(TranslatorsParams::default())
            } else {
                serde_json::from_value::<TranslatorsParams>(params)
                    .map_err(|e| format!("invalid params: {e}"))
            };
            parsed.map(|p| json!({ "translators": engine.translators(p.width) }))
        }
        _ => return RpcResponse::err(id, -32601, format!("unknown method '{method}'")),
    };

    match res {
        Ok(val) => RpcResponse::ok(id, val),
        Err(msg) => RpcResponse::err(id, -32000, msg),
    }
}
