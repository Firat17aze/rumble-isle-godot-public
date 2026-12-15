#!/usr/bin/env python3
"""Writes game/shaders/warmup.tscn: one material for every shader file under game/shaders (the hand-written ones and
the runtime bank, render/shader_bank.gd). The iOS export's shader baker only builds shaders that saved scenes use, so
this scene is what gets all of them built ahead of time for the phone's GPU (tools/shader-bank.sh build)."""
import os, re, sys

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game")
spatial, canvas, skipped = [], [], []
for d, _, files in sorted(os.walk(os.path.join(root, "shaders"))):
    for f in sorted(files):
        if not f.endswith(".gdshader"):
            continue
        path = os.path.join(d, f)
        res = "res://" + os.path.relpath(path, root).replace(os.sep, "/")
        m = re.search(r"^\s*shader_type\s+(\w+)\s*;", open(path).read(), re.M)
        kind = m.group(1) if m else ""
        if kind == "spatial":
            spatial.append(res)
        elif kind == "canvas_item":
            canvas.append(res)
        else:
            skipped.append(f"{res} ({kind or 'no type'})")

shaders = spatial + canvas
out = [f"[gd_scene load_steps={2 * len(shaders) + 2} format=3]", ""]
for i, res in enumerate(shaders):
    out.append(f'[ext_resource type="Shader" path="{res}" id="s{i}"]')
out.append("")
out += ['[sub_resource type="QuadMesh" id="quad"]', ""]
for i, _ in enumerate(shaders):
    out += [f'[sub_resource type="ShaderMaterial" id="m{i}"]', f'shader = ExtResource("s{i}")', ""]
out += ['[node name="ShaderWarmup" type="Node3D"]', ""]
for i, res in enumerate(spatial):
    out += [f'[node name="s{i}" type="MeshInstance3D" parent="."]', 'mesh = SubResource("quad")', f'material_override = SubResource("m{i}")', ""]
out += ['[node name="Canvas" type="CanvasLayer" parent="."]', ""]
for j, res in enumerate(canvas):
    i = len(spatial) + j
    out += [f'[node name="c{i}" type="ColorRect" parent="Canvas"]', 'offset_right = 2.0', 'offset_bottom = 2.0', f'material = SubResource("m{i}")', ""]
open(os.path.join(root, "shaders", "warmup.tscn"), "w").write("\n".join(out))
print(f"warmup.tscn: {len(spatial)} spatial, {len(canvas)} canvas_item shaders")
for s in skipped:
    print("  not in the scene:", s)
