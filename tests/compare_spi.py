"""Differential check of full SPI bytes on NavPod's four-probe, mode-3 captures."""
import subprocess
import sys
from pathlib import Path

from test_decode import BIN, call, decode


def compare(proc, path):
    call(proc, "open", path=path)
    args = "spi D0 D1 D3 D2 3"
    result = decode(proc, args)
    labels = []
    faults = []
    event = result["next"]
    while event:
        # One column per sample avoids aggregation. Skip idle gaps with next.
        start = event["start"]
        end = start + 4095
        result = call(proc, "decode", args=args.split(), time=end,
                      t_start=start, t_end=end, width=4096)
        for e in result["events"]:
            if e["start"] >= start:
                (faults if e["error"] else labels).append(e["label"])
        event = result["next"]
    assert labels and len(labels) + len(faults) == result["total"]
    for index, pin in enumerate(("mosi", "miso")):
        output = subprocess.check_output([
            "sigrok-cli", "-i", path, "-P", "spi:clk=D0:mosi=D1:miso=D2:cs=D3:cpol=1:cpha=1",
            "-A", "spi=" + pin + "-data"], text=True)
        ref = [line.split()[-1].upper() for line in output.splitlines() if line.strip()]
        got = [label.split("/")[index] for label in labels]
        assert len(got) == len(ref), (path, pin, len(got), len(ref))
        for i, (a, b) in enumerate(zip(got, ref)):
            assert a == b, (path, pin, i, a, b)
    print(f"{Path(path).name}: {len(labels)} full byte pairs match, {len(faults)} partials excluded")


if __name__ == "__main__":
    if not sys.argv[1:]:
        sys.exit("usage: python3 -B tests/compare_spi.py capture.sr [...]")
    with subprocess.Popen([BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as daemon:
        for file in sys.argv[1:]:
            compare(daemon, file)