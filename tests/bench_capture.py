"""Warm stdio RPC latency, including JSON encode/decode, not editor redraw."""
import json
import subprocess
import sys
from statistics import median
from time import perf_counter_ns

from test_daemon_rpc import BIN, send_and_recv


def bench(path):
    with subprocess.Popen([BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as proc:
        def measure(method, **params):
            times = []
            for i in range(12):
                start = perf_counter_ns()
                req = dict(jsonrpc="2.0", id=i, method="wave/" + method, params=params)
                result = send_and_recv(proc, json.dumps(req))["result"]
                times.append((perf_counter_ns() - start) / 1e6)
            return result, median(times[1:])

        meta, opened = measure("open", path=path)
        hierarchy, _ = measure("hierarchy")
        ids = [s["id"] for s in hierarchy["signals"][:4]]
        end = meta["time_max"]
        _, window = measure("query_window", signal_ids=ids, t_start=0, t_end=end, width=120)
        print(f"{path}: {end + 1:,} samples, {meta['num_steps']:,} timestamps; "
              f"open {opened:.2f} ms, {len(ids)} x 120 window {window:.3f} ms")
        proc.stdin.close()


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: python3 tests/bench_capture.py capture.sr [...]")
    for capture in sys.argv[1:]:
        bench(capture)
