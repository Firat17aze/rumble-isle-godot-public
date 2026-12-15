#!/bin/sh
# Gate: the match logic run inside Godot (JavaScriptCore via JsRuntime) must give the same digests
# as Node (V8, what the server runs).
set -e
cd "$(dirname "$0")/.."
node tools/sim/build.mjs tools/sim/golden.ts game/tests/golden.js
node game/tests/golden.js --print > build/golden-node.txt
godot --headless --path game --script res://tests/golden_check.gd 2>&1 | sed -n '/DIGESTS-BEGIN/,/DIGESTS-END/p' | sed '1d;$d' > build/golden-godot.txt
echo "node:";  cat build/golden-node.txt
echo "godot:"; cat build/golden-godot.txt
if [ -s build/golden-godot.txt ] && cmp -s build/golden-node.txt build/golden-godot.txt; then echo "GOLDEN OK"; else echo "GOLDEN MISMATCH"; exit 1; fi
# The shipped bundle also runs the character animation between steps: it must not move the sim.
node tools/sim/build.mjs tools/sim/golden_anim.ts build/golden_anim.js
/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc build/golden_anim.js tools/sim/golden_anim_run.js | grep -v bones > build/golden-anim.txt
if cmp -s build/golden-node.txt build/golden-anim.txt; then echo "GOLDEN+ANIM OK"; else echo "GOLDEN+ANIM MISMATCH"; cat build/golden-anim.txt; exit 1; fi
