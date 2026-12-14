"""Protocol checks with real RTL dumps and deliberately malformed wire traffic."""
import json
import subprocess
import tempfile
import zipfile
from pathlib import Path

from test_daemon_rpc import BIN, ROOT, send_and_recv


def call(proc, method, **params):
    req = dict(jsonrpc="2.0", id=1, method="wave/" + method, params=params)
    return send_and_recv(proc, json.dumps(req))["result"]


def decode(proc, args, start=0, end=200, width=1024):
    return call(proc, "decode", args=args.split(), time=start,
                t_start=start, t_end=end, width=width)


def capture(proc, path, data):
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("version", "2")
        z.writestr("metadata", "[device 1]\ncapturefile=logic-1\nsamplerate=1 MHz\n"
                   "total probes=3\nunitsize=1\nprobe1=C\nprobe2=D\nprobe3=CS\n")
        z.writestr("logic-1-1", bytes(data))
    call(proc, "open", path=str(path))


def check(proc, path):
    for dump, pin, baud in [("uart_tx.fst", "TOP.tx_out", 125000000000),
                            ("uart_tx_iverilog.vcd", "tb_uart_tx.tx_out", 125000000)]:
        call(proc, "open", path=str(Path(ROOT) / "fixtures/uart_tx" / dump))
        result = decode(proc, f"uart {pin} {baud}", width=4096, end=192 if dump.endswith("fst") else 192000)
        assert [e["label"] for e in result["events"]] == ["4A", "53"], result

    for mode in range(4):
        idle = mode >> 1
        data = [4 | idle, idle]
        for bit in "10100101101":
            level = int(bit) << 1
            # Deliberately invert the data on the non-sampling edge.
            for phase in range(2):
                clock = idle ^ (1 - phase)
                data.extend([(level if phase == mode % 2 else level ^ 2) | (1-clock),
                             (level if phase == mode % 2 else level ^ 2) | clock])
        capture(proc, path, data + [4 | idle])
        args = f"spi C D CS {mode}"
        result = decode(proc, args)
        assert [e["label"] for e in result["events"]] == ["A5", "!3/8"], result
        dense = decode(proc, args, width=1)
        assert dense["events"][0]["error"] and dense["next_error"]["label"] == "!3/8"
        assert decode(proc, args, 10, 12)["current"]["label"] == "A5"

    data = [3, 1, 0]
    for bits in ["101000000", None, "101000010", "001110011"]:
        if bits is None:
            data.extend([2, 3, 1, 0])  # repeated START
            continue
        for bit in bits:
            d = int(bit) << 1
            data.extend([d, d, d | 1, d])
    capture(proc, path, data + [0, 1, 3])
    result = decode(proc, "i2c C D")
    assert [e["label"] for e in result["events"]] == ["S", "50W ACK", "Sr", "50R ACK", "39 NACK", "P"], result
    assert result["errors"] == 0  # final read NACK is normal

    capture(proc, path, [1]*10 + [0]*100 + [1]*20 + [0]*12)
    result = decode(proc, "uart C 100000")
    assert [e["label"] for e in result["events"]] == ["00 !stop", "!cut"], result


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp, subprocess.Popen(
        [BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
    ) as daemon:
        check(daemon, Path(tmp) / "bus.sr")
        print("PASS: SPI modes, partial bytes, repeated START, UART framing and RTL parity")
