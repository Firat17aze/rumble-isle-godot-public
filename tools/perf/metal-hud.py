#!/usr/bin/env python3
"""Metal's own log of a phone run (tools/phone-run.sh, HUD=1): GPU ms a frame, second by second.
   tools/perf/metal-hud.py build/phone/NAME.metal.txt [SECONDS_PER_LINE]"""
import re, sys
from datetime import datetime
span = float(sys.argv[2]) if len(sys.argv) > 2 else 2.0
rows, start = [], None
for line in open(sys.argv[1], errors="ignore"):
    m = re.match(r"(\S+ \S+) \S+ metal-HUD: (.*)", line)
    if not m: continue
    t = datetime.strptime(m[1], "%Y-%m-%d %H:%M:%S.%f").timestamp()
    v = [float(x) for x in m[2].split(",") if x]
    pairs = list(zip(v[3::2], v[4::2]))
    at = t - sum(p[0] for p in pairs) / 1000.0
    start = at if start is None else start
    for gap, gpu in pairs:
        at += gap / 1000.0
        rows.append((at - start, gap, gpu, v[1], v[2]))
k = 0.0
while rows and k < rows[-1][0]:
    part = [r for r in rows if k <= r[0] < k + span]
    if part:
        g = sorted(r[2] for r in part)
        print(f"{k:6.1f} s  {len(part):4d} frames  GPU mean {sum(g)/len(g):5.1f}  p95 {g[int(len(g)*.95)]:5.1f}  worst {g[-1]:5.1f} ms   gap worst {max(r[1] for r in part):6.0f} ms   metal {part[-1][3]:.0f} MB, app {part[-1][4]:.0f} MB")
    k += span
