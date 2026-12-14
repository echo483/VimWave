#!/usr/bin/env python3
"""Compare two VCDs: same timescale, same scopes/names/widths, and the same
settled value of every signal at every timestamp. Delta-cycle order inside a
timestep may differ between RTL and gate-level sims, so it is ignored."""
import sys


def load(path):
    ts, scope, names, vals, now = [], [], {}, {}, 0
    toks = open(path).read().split()
    i = 0
    while i < len(toks):
        t = toks[i]
        if t == "$timescale":
            j = toks.index("$end", i)
            ts, i = toks[i + 1:j], j
        elif t in ("$date", "$version", "$comment"):
            i = toks.index("$end", i)
        elif t == "$scope":
            scope.append(toks[i + 2]); i += 3
        elif t == "$upscope":
            scope.pop(); i += 1
        elif t == "$var":  # $var type width id name [range] $end
            j = toks.index("$end", i)
            names[toks[i + 3]] = (".".join(scope + [toks[i + 4]]), toks[i + 2])
            i = j
        elif t.startswith("#"):
            now = int(t[1:])
        elif t[0] in "bBrR":
            vals[(now, toks[i + 1])] = t[1:]; i += 1
        elif t[0] in "01xXzZ" and len(t) > 1:
            vals[(now, t[1:])] = t[0]
        i += 1
    named = {(tm, names[c][0]): v for (tm, c), v in vals.items()}
    return " ".join(ts), sorted(names.values()), named


a, b = load(sys.argv[1]), load(sys.argv[2])
ok = True
for what, x, y in (("timescale", a[0], b[0]), ("signals", a[1], b[1])):
    if x != y:
        print(f"{what} differ:\n  {x}\n  {y}"); ok = False
diff = sorted(set(a[2].items()) ^ set(b[2].items()))
for d in diff[:10]:
    print("value differs:", d)
ok = ok and not diff
print(f"{'OK' if ok else 'MISMATCH'}: timescale {a[0]}, {len(a[1])} signals, "
      f"{len(a[2])} settled changes")
sys.exit(0 if ok else 1)
