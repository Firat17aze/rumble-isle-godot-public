#!/bin/sh
# Writes game/baked/looks/ (tools/sim/weapon_skins_bake.ts): every weapon skin's gun, exported ahead of time,
# so no screen builds one in JS (game/scripts/render/baked_looks.gd). Run after any change to the guns or skins
# (.jobs/check.sh and tools/export-ios.sh run it).
set -e
cd "$(dirname "$0")/.."
node tools/sim/build.mjs tools/sim/weapon_skins_bake.ts build/weapon_skins_bake.js > build/weapon_skins_bake.txt 2>&1 || { cat build/weapon_skins_bake.txt; exit 1; }
rm -rf build/looks.new
node build/weapon_skins_bake.js build/looks.new
rm -rf game/baked/looks
mv build/looks.new game/baked/looks
# The colour LUTs (NeutralTonemap: ~0.2 s of GDScript each, every time a screen opened).
perl -e 'alarm 300; exec @ARGV' godot --headless --path game --script res://tests/bake_luts.gd > build/bake_luts.txt 2>&1
grep -q "LUTS BAKED" build/bake_luts.txt || { cat build/bake_luts.txt; exit 1; }
