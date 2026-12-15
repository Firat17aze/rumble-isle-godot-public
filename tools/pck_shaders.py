#!/usr/bin/env python3
"""After an iOS export: the baked world shaders inside the .pck, checked and tidied (tools/export-ios.sh runs it).
- Every spatial shader of the bank must be there, or the phone compiles the missing ones from source (seconds of freeze
  after each install or update).
- The baker marks them for an A14 (Apple7) and newer and the engine refuses them on an A13 (iPhone 11, SE 2), though they
  are the same for it (metal_device_profile.cpp: Apple6 to Apple9 are one case): marked A13 here.
- The full-precision twins (54 MB) are left out: every iPhone draws with the half-precision ones
  (scene_shader_forward_mobile.cpp use_fp16). Anything missing would be compiled on the phone, never be wrong."""
import collections, hashlib, os, re, struct, subprocess, sys
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game")
path = sys.argv[1]
d = open(path, "rb").read()
assert d[:4] == b"GDPC" and struct.unpack_from("<I", d, 4)[0] == 4, "an unknown .pck format"
flags, base, dir_at = struct.unpack_from("<IQQ", d, 20)
assert flags == 2, f".pck flags {flags}"
at, files = dir_at, []
count = struct.unpack_from("<I", d, at)[0]; at += 4
for _ in range(count):
    n = struct.unpack_from("<I", d, at)[0]; name = d[at + 4:at + 4 + n]; at += 4 + n
    off, size = struct.unpack_from("<QQ", d, at); md5 = d[at + 16:at + 32]; own = struct.unpack_from("<I", d, at + 32)[0]; at += 36
    files.append([name, base + off, size, md5, own])
def half_precision(data):
    """Does its Metal source use half numbers?"""
    i = data.find(b"\x28\xb5\x2f\xfd", data.find(b"\x28\xb5\x2f\xfd") + 4)   # (the first is the vertex stage)
    j = data.find(b"\x28\xb5\x2f\xfd", i + 4)
    zstd = next(p for p in ("/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "zstd") if p == "zstd" or os.path.exists(p))
    return b"half3 diffuse_light" in subprocess.run([zstd, "-dc"], input=data[i:j], capture_output=True).stdout
ids = collections.defaultdict(list)
for f in files:
    m = re.search(rb"shader_cache/SceneForwardMobileShaderRD/(\w+)/", f[0])
    if m: ids[m[1].decode()].append(f)
want = open(os.path.join(root, "shaders", "warmup.tscn")).read().count('type="MeshInstance3D"')
for k, v in ids.items(): print(f"baked world shaders {k[:8]}: {len(v)} (bank {want})")
# (Some of the bank share one text; the engine adds its own few.)
if len(ids) != 2: sys.exit(f"baked under {len(ids)} IDs instead of 2 (half and full precision): stale shaders in game/.godot/exported")
if min(len(v) for v in ids.values()) < want * 0.8: sys.exit("too few baked: delete game/.godot/exported and export again")
half = [k for k, v in ids.items() if half_precision(d[v[0][1]:v[0][1] + v[0][2]])]
if len(half) != 1: sys.exit(f"which of the two IDs is the half-precision one? {half}")
drop = {f[0] for k, v in ids.items() if k != half[0] for f in v}
a14, a13 = struct.pack("<IIII", 1, 1007, 160000, 30000), struct.pack("<IIII", 1, 1006, 160000, 30000)
out, listed, marked = bytearray(d[:base]), [], 0
for name, off, size, md5, own in files:
    if name in drop: continue
    data = d[off:off + size]
    if b"shader_cache/" in name and a14 in data:
        marked += data.count(a14); data = data.replace(a14, a13); md5 = hashlib.md5(data).digest()
    while (len(out) - base) % 16: out.append(0)
    listed.append((name, len(out) - base, size, md5, own)); out += data
while len(out) % 16: out.append(0)
struct.pack_into("<Q", out, 32, len(out))
out += struct.pack("<I", len(listed))
for name, off, size, md5, own in listed: out += struct.pack("<I", len(name)) + name + struct.pack("<QQ", off, size) + md5 + struct.pack("<I", own)
if marked < want: sys.exit(f"only {marked} shaders marked for the A13: has the baker's format changed?")
open(path, "wb").write(out)
print(f"{path}: {len(d) / 1e6:.0f} -> {len(out) / 1e6:.0f} MB, {marked} shader variants open to an A13")
