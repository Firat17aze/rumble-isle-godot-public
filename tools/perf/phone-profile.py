#!/usr/bin/env python3
"""What the phone's CPU did, from an Instruments recording (xcrun xctrace record --template "Time Profiler"):
   xcrun xctrace export --input X.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]' --output X.xml
   tools/perf/phone-profile.py X.xml                 ms of each thread, second by second
   tools/perf/phone-profile.py X.xml FROM TO [THREAD] [DEPTH]   the heaviest call paths between two seconds (from the recording's start)"""
import sys, collections
import xml.etree.ElementTree as ET
ids = {}
def get(e):
    if e is None: return None
    r = e.get("ref")
    return ids[r] if r else e
rows = []
for _, e in ET.iterparse(sys.argv[1]):
    if e.get("id"): ids[e.get("id")] = e
    if e.tag != "row": continue
    t = int(get(e.find("sample-time")).text) / 1e9
    th = get(e.find("thread")).get("fmt")
    name = th.split(" (")[0]; tid = th.split("(")[1].split(")")[0] if "(0x" in th else ""
    w = int(get(e.find("weight")).text) / 1e6
    bt = get(e.find("tagged-backtrace"))
    frames = []
    if bt is not None:
        b = get(bt.find("backtrace"))
        if b is not None:
            for f in b.findall("frame"):
                f = get(f); bi = get(f.find("binary"))
                frames.append((f.get("name"), bi.get("name") if bi is not None else "?"))
    proc = get(e.find("process")).get("fmt").split(" (")[0][:18]
    rows.append((t, proc + "/" + name[:34] + " " + tid, w, frames))
t0 = rows[0][0]
if len(sys.argv) < 4:
    per = collections.defaultdict(lambda: collections.Counter())
    tot = collections.Counter()
    for t, th, w, _ in rows: per[int(t - t0)][th] += w; tot[th] += w
    top = [k for k, _ in tot.most_common(12)]
    for i, k in enumerate(top): print(f"{chr(65+i)} = {k}  {tot[k]:.0f} ms")
    print("sec " + " ".join(f"{chr(65+i):>5}" for i in range(len(top))))
    for s in sorted(per): print(f"{s:3d} " + " ".join(f"{per[s][k]:5.0f}" for k in top))
else:
    a, b = float(sys.argv[2]), float(sys.argv[3]); want = sys.argv[4] if len(sys.argv) > 4 else "Main"; depth = int(sys.argv[5]) if len(sys.argv) > 5 else 14
    incl, leaf, total = collections.Counter(), collections.Counter(), 0
    for t, th, w, fr in rows:
        if a <= t - t0 < b and want in th and fr:
            total += w
            for n in {f"{n[:110]}  [{bi}]" for n, bi in fr}: incl[n] += w
            leaf[f"{fr[0][0][:110]}  [{fr[0][1]}]"] += w
    print(f"{want} {a}-{b} s: {total:.0f} ms on the CPU")
    print("-- with everything under them"); [print(f"{v:7.0f}  {k}") for k, v in incl.most_common(depth * 3)]
    print("-- themselves"); [print(f"{v:7.0f}  {k}") for k, v in leaf.most_common(depth)]
