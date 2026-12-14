#!/usr/bin/env python3
"""End-to-end stdio JSON-RPC 2.0 robustness test suite for vimwave-daemon."""

import json
import os
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(ROOT, "target", "release", "vimwave-daemon")
EDGE_VCD = os.path.join(ROOT, "fixtures", "edge_cases", "edge_cases.vcd")


def send_and_recv(proc, raw_line: str) -> dict:
    proc.stdin.write(raw_line + "\n")
    proc.stdin.flush()
    out = proc.stdout.readline()
    assert out, "daemon closed stdout unexpectedly"
    return json.loads(out)


def check_sigrok(proc):
    def call(method, **params):
        req = dict(jsonrpc="2.0", id=22, method="wave/" + method, params=params)
        return send_and_recv(proc, json.dumps(req))

    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "logic.sr")
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("version", "2")
            z.writestr("metadata", "[device 1]\ncapturefile=logic-1\nsamplerate=24 MHz\n"
                       "total probes=16\nunitsize=2\nprobe1=SCK\nprobe10=CS\n")
            # Reverse directory order; one-sample pulse across a chunk boundary.
            for i in range(12, 0, -1):
                word = (512 if i == 10 else 0) | (i & 1) * 2
                z.writestr(f"logic-1-{i}", word.to_bytes(2, "little"))
        meta = call("open", path=path)["result"]
        assert (meta["sample_rate_hz"], meta["time_max"], meta["num_steps"]) == (24000000, 11, 4)
        signals = call("hierarchy")["result"]["signals"]
        assert [s["name"] for s in signals] == ["SCK", "CS"]
        cs = signals[1]["id"]
        assert call("edge", signal_id=cs, time=0, direction="next")["result"]["time"] == 9
        window = call("query_window", signal_ids=[cs], t_start=0, t_end=11, width=1)
        assert window["result"]["tracks"][0]["cells"][0]["transitions"] == 2
        assert call("measure", t_a=9, t_b=10)["result"]["delta_str"] == "41.67 ns"
        with zipfile.ZipFile(path, "a") as z:
            z.writestr("logic-1-14", bytes(2))
        assert "missing" in call("reload")["error"]["message"]
        assert call("value_at", signal_ids=[cs], time=9)["result"]["values"][0]["bin"] == "1"


def main():
    assert os.path.exists(BIN), f"missing release binary: {BIN}"
    proc = subprocess.Popen(
        [BIN],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )
    try:
        # 1. Ping
        r = send_and_recv(proc, json.dumps({"jsonrpc": "2.0", "id": 1, "method": "ping", "params": {}}))
        assert r["result"]["status"] == "ok", r

        # 2. Malformed JSON -> -32700 parse error, daemon stays alive
        r = send_and_recv(proc, "{not valid json")
        assert r["error"]["code"] == -32700, r

        # 3. Wrong jsonrpc version -> -32600
        r = send_and_recv(proc, json.dumps({"jsonrpc": "1.0", "id": 2, "method": "ping", "params": {}}))
        assert r["error"]["code"] == -32600, r

        # 4. Unknown method -> -32601
        r = send_and_recv(proc, json.dumps({"jsonrpc": "2.0", "id": 3, "method": "wave/nope", "params": {}}))
        assert r["error"]["code"] == -32601, r

        # 5. Open real fixture
        r = send_and_recv(
            proc,
            json.dumps({"jsonrpc": "2.0", "id": 4, "method": "wave/open", "params": {"path": EDGE_VCD}}),
        )
        assert r["result"]["num_signals"] == 7, r
        assert r["result"]["time_max"] == 30, r

        # 6. Oversized window width rejected cleanly (no OOM)
        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 5,
                    "method": "wave/query_window",
                    "params": {"signal_ids": [1], "t_start": 0, "t_end": 30, "width": 99999999, "formats": {}},
                }
            ),
        )
        assert "error" in r and "exceeds maximum" in r["error"]["message"], r

        # 7. Invalid edge kind rejected cleanly
        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 6,
                    "method": "wave/edge",
                    "params": {"signal_id": 1, "time": 0, "direction": "next", "kind": "typo"},
                }
            ),
        )
        assert "error" in r and "invalid edge kind" in r["error"]["message"], r

        # 8. Unknown signal ID rejected cleanly
        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 7,
                    "method": "wave/value_at",
                    "params": {"signal_ids": [99999], "time": 0, "formats": {}},
                }
            ),
        )
        assert "error" in r and "unknown signal id" in r["error"]["message"], r

        # 9. Failed open preserves previous session
        r = send_and_recv(
            proc,
            json.dumps({"jsonrpc": "2.0", "id": 8, "method": "wave/open", "params": {"path": "/nonexistent/x.fst"}}),
        )
        assert "error" in r, r

        r = send_and_recv(proc, json.dumps({"jsonrpc": "2.0", "id": 9, "method": "wave/hierarchy", "params": {}}))
        assert len(r["result"]["signals"]) == 7, r

        # 10. Measure with null clock_id + delta_t=0 returns null freq_str & null clock_cycles cleanly
        r = send_and_recv(
            proc,
            json.dumps({"jsonrpc": "2.0", "id": 10, "method": "wave/measure", "params": {"t_a": 10, "t_b": 10}}),
        )
        assert r["result"]["delta_t"] == 0, r
        assert r["result"]["freq_str"] is None, r
        assert r["result"]["clock_cycles"] is None, r

        # 11. wave/scopes + scoped wave/hierarchy + include_changed/include_radices
        r = send_and_recv(proc, json.dumps({"jsonrpc": "2.0", "id": 11, "method": "wave/scopes", "params": {}}))
        assert len(r["result"]["scopes"]) >= 1, r
        first_scope = r["result"]["scopes"][0]["scope"]

        r = send_and_recv(
            proc,
            json.dumps({"jsonrpc": "2.0", "id": 12, "method": "wave/hierarchy", "params": {"scope": first_scope}}),
        )
        assert len(r["result"]["signals"]) == 7, r

        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 13,
                    "method": "wave/value_at",
                    "params": {
                        "signal_ids": [1],
                        "time": 5,
                        "formats": {},
                        "include_changed": True,
                        "include_radices": True,
                    },
                }
            ),
        )
        v = r["result"]["values"][0]
        assert v["changed"] is True, v
        assert "udec" in v and "sdec" in v, v

        # 12. Tree wave/scopes (parent="") + wave/search_signals (fuzzy, GL escaped, adversarial limit)
        r = send_and_recv(
            proc,
            json.dumps({"jsonrpc": "2.0", "id": 14, "method": "wave/scopes", "params": {"parent": ""}}),
        )
        assert len(r["result"]["scopes"]) == 1 and r["result"]["scopes"][0]["total_signals"] == 7, r

        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 15,
                    "method": "wave/search_signals",
                    "params": {"query": "cell[0]", "limit": 10},
                }
            ),
        )
        assert r["result"]["total_matches"] == 1 and r["result"]["truncated"] is False, r
        assert "gl_net.cell[0]" in r["result"]["signals"][0]["full_name"], r

        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 16,
                    "method": "wave/search_signals",
                    "params": {"query": "clk", "limit": 9999},
                }
            ),
        )
        assert "error" in r and "out of bounds" in r["error"]["message"], r

        # 13. Width-filtered wave/translators + quant fixed-point q16.16 & be_hex via wave/value_at
        r = send_and_recv(
            proc,
            json.dumps({"jsonrpc": "2.0", "id": 17, "method": "wave/translators", "params": {"width": 1}}),
        )
        assert r["result"]["translators"] == ["bin"], r

        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 18,
                    "method": "wave/value_at",
                    "params": {"signal_ids": [4], "time": 10, "formats": {"4": "be_hex"}},
                }
            ),
        )
        assert r["result"]["values"][0]["display"].startswith("0x"), r

        # 14. Condition search wave/find (valid + error handling)
        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 19,
                    "method": "wave/find",
                    "params": {"expr": "has_z(bus8)", "time": 0, "direction": "next"},
                }
            ),
        )
        assert r["result"]["found"] is True and r["result"]["time"] > 0, r

        r = send_and_recv(
            proc,
            json.dumps(
                {
                    "jsonrpc": "2.0",
                    "id": 20,
                    "method": "wave/find",
                    "params": {"expr": "bad_syntax", "time": 0, "direction": "next"},
                }
            ),
        )
        assert "error" in r, r

        # 15. Final liveness ping
        r = send_and_recv(proc, json.dumps({"jsonrpc": "2.0", "id": 21, "method": "ping", "params": {}}))
        assert r["result"]["status"] == "ok", r

        check_sigrok(proc)
        print("PASS: stdio JSON-RPC robustness and sigrok import")
    finally:
        proc.stdin.close()
        proc.wait(timeout=5)
        stderr_out = proc.stderr.read().strip()
        if stderr_out:
            print(f"WARN stderr: {stderr_out}", file=sys.stderr)


if __name__ == "__main__":
    main()
