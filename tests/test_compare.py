"""Cross-timebase transaction comparisons over the actual daemon transport."""
import json
import subprocess
import tempfile
from pathlib import Path

from test_decode import BIN, ROOT, call, capture, decode, send_and_recv


def spi(frames):
    data = [5] * 41  # active-low CS, trigger delay, mode 3
    for frame in frames:
        data.append(1)
        for byte in frame:
            for bit in f"{byte:08b}":
                d = int(bit) << 1
                data.extend([d, d, d | 1, d | 1])
        data.extend([5] * 5)
    return data


def i2c(address, nack):
    data = [3, 1, 0]
    for bit in f"{address:07b}0{nack}":
        d = int(bit) << 1
        data.extend([d, d | 1, d])
    return data + [0, 1, 3]


def check(proc, tmp):
    obs, ref = tmp / "test.sr", tmp / "ref trace.sr"
    args = dict(path=str(Path(ROOT) / "fixtures/compare/burst.vcd"),
                expected="spi burst.sck burst.mosi burst.cs_n 3".split(),
                observed="spi C D CS 3".split())
    burst = [0xA2] + [0] * 12
    capture(proc, obs, spi([burst]))
    result = call(proc, "compare", **args)
    assert (result["matched"], result["status"]) == (13, "match"), result
    assert result["observed"]["scale"] != result["expected"]["scale"]
    changed = burst.copy()
    changed[6] = 0x53
    capture(proc, obs, spi([changed]))
    result = call(proc, "compare", **args)
    assert (result["status"], result["matched"]) == ("value", 6), result
    assert result["observed"]["event"]["label"] == "53"
    assert result["expected"]["event"]["label"] == "00"
    assert call(proc, "compare", **args, count=6)["status"] == "match"
    capture(proc, obs, spi([burst[:5], burst[5:]]))
    assert call(proc, "compare", **args)["status"] == "CS boundary"
    capture(proc, obs, spi([[1], burst]))
    assert call(proc, "compare", **args, **{"from": [1, 2]})["status"] == "match"
    for opts in [dict(path="missing.vcd"), dict(count=0), {"from": [0, 1]},
                 dict(expected=["i2c", "X", "Y"]), dict(expected=["spi", "bad", "D", "CS"])]:
        req = dict(jsonrpc="2.0", id=1, method="wave/compare", params=args | opts)
        assert "error" in send_and_recv(proc, json.dumps(req))
    assert decode(proc, "spi C D CS 3")["total"] == 14  # active file still intact

    args = dict(path=str(ref), observed="i2c C D".split())
    capture(proc, ref, i2c(0x48, 0))
    for addr, nack, label in [(0x49, 0, "49W ACK"), (0x48, 1, "48W NACK")]:
        capture(proc, obs, i2c(addr, nack))
        result = call(proc, "compare", **args)
        assert result["matched"] == 1 and result["observed"]["event"]["label"] == label

    args["observed"] = ["uart", "C", "100000"]
    byte = [1]*10 + [0]*90 + [1]*10
    capture(proc, ref, byte)
    for data, status in [(byte*2, "extra observed"), ([1]*10, "missing observed")]:
        capture(proc, obs, data)
        assert call(proc, "compare", **args)["status"] == status
    for data, status in [([1]*10, "empty"), (byte[:-10], "decode fault")]:
        capture(proc, ref, data)
        capture(proc, obs, data)
        assert call(proc, "compare", **args)["status"] == status


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp, subprocess.Popen(
        [BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
    ) as daemon:
        check(daemon, Path(tmp))
        print("PASS: cross-timebase comparison, framing, explicit alignment and recovery")
