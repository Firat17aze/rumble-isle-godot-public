#!/bin/zsh
# Every shader the game makes while it runs, built ahead of time for the phone (game/scripts/render/shader_bank.gd).
#   tools/shader-bank.sh collect   headless runs through matches, effects, dances, shop and Inventory: shaders the bank
#                                  lacks land in user://shader-bank-new/ (and "[shader-bank] new" in the logs)
#   tools/shader-bank.sh build     takes them into game/shaders/runtime/ and rewrites game/shaders/warmup.tscn
# The iOS export (tools/export-ios.sh) bakes every material of warmup.tscn. A phone that still meets a new shader logs
# "[shader-bank] new <md5>" in user://perf.log: collect that case too. Then build, godot --headless --path game --import, and collect
# once more: a shader's own pairs are written down only when it is a file.
ROOT=${0:A:h:h}; cd $ROOT
NEW="$HOME/Library/Application Support/Godot/app_userdata/Rumble Isle (Godot)/shader-bank-new"
case $1 in
collect)
  O=build/shader-bank; mkdir -p $O; PROF="$HOME/Library/Application Support/Godot/app_userdata/Rumble Isle (Godot)"
  one() { local name=$1 prof=$2 secs=$3; shift 3
    cp build/dev/profiles/profile.$prof.json "$PROF/profile.json" 2>/dev/null
    perl -e "alarm $secs; exec @ARGV" godot --headless --audio-driver Dummy --path game "$@" ${=MORE---record-pipelines --mute} > $O/$name.log 2>&1
    echo "$name: $(grep -c 'shader-bank\] new' $O/$name.log) new"; }
  effects=war-banner,raven-flock,air-strike,artillery-barrage,orbital-strike,mech-stomp,meteor-fall,katana-draw,petrify,spirit-lantern,card-trick,wanted-poster,smoke-violet,smoke-lime,bubbles,confetti,ghost,firework,coins,lightning,voxels,heart-bloom,petal-breeze,tropical-twister,ice-shatter,lava-eruption,tiny-black-hole,sunbird-rebirth,dragons-roar,shark-bait,saucer-snatch,snap-trap,final-stroke,sea-foam,waterspout
  # (The order is the order a phone prepares them in: what a new player meets first comes first.)
  one lesson new 120 --fixed-fps 60 -- --lesson --lesson-auto --lesson-rounds=1
  one match rich 150 --fixed-fps 60 -- --no-landing --no-lobby --matches=1 --match-seconds=90 --autofire
  for biome in desert snow town; do one weather-$biome rich 120 --fixed-fps 60 -- --no-landing --no-lobby --matches=1 --match-seconds=40 --climate-at=5 --drop-biome=$biome --autofire; done
  one night rich 120 --fixed-fps 60 -- --no-landing --no-lobby --matches=1 --match-seconds=30 --skip=190 --sky-at=196 --autofire
  one elim rich 400 --fixed-fps 60 -- --elim-tour=$PWD/$O/elim,10,10,$effects --no-lobby --no-landing --no-drop --god
  one inventory effects 300 -- --inventory-tour --tour-effects --inventory-tours=1
  one shop rich 300 -- --shop-tour --shop-sheet-tour=1 --shop-bundle-tour=1 --shop-reveal-tour=1
  for d in charleston robot flex islandBounce; do one dance-$d rich 25 -- --no-whats-new --lobby-dance=$d; done
  # The Battle Pass with every kind of chest and reward, on this Mac's test server (tools/phone-server.sh): without one the pass only says
  # "Connect to the internet".
  sh tools/phone-server.sh > /dev/null && one pass rich 80 -- --no-whats-new --no-shop-warm --server=$(sh tools/phone-server.sh url) --open=season --pass-claim-tour=1
  echo "new shaders waiting: $(ls "$NEW" 2>/dev/null | wc -l)";;
build)
  mkdir -p game/shaders/runtime
  [ -d "$NEW" ] && for f in "$NEW"/*.gdshader(N); do mv "$f" game/shaders/runtime/; done
  echo "runtime bank: $(ls game/shaders/runtime/*.gdshader | wc -l) shaders"
  python3 tools/shader_bank_scene.py
  # What a run with --record-pipelines met (game/scripts/render/pipeline_bank.gd), after what is known already.
  python3 - "${NEW:h}/pipelines-new.txt" game/shaders/pipelines.json <<'P'
import json, os, sys
new, out = sys.argv[1:]
known = json.load(open(out)) if os.path.exists(out) else []
met = json.load(open(new)) if os.path.exists(new) else []
all_, seen = [], set()
for one in known + met:
    key = [one[0], int(one[1]), int(one[2]), int(one[3]) if len(one) > 3 else 0]
    if key[3] == 1 and "#define FX_STAGE" in open("game/" + one[0][6:]).read(): key[3] = 3   # (Kind.EFFECT)
    key = tuple(key)
    if key in seen or not os.path.exists("game/" + one[0][6:]): continue
    seen.add(key); all_.append(key)
# Every 2D shader (kind 2), also those no run above shows (results, ranked); the results' sky with the first ones.
import glob
flat = [f for f in sorted(glob.glob("game/shaders/*.gdshader")) if "shader_type canvas_item" in open(f).read()]
for f in sorted(flat, key=lambda f: "results" not in f):
    key = ("res://" + f[5:], 0, 0, 2)
    if key not in seen: seen.add(key); all_.append(key)
open(out, "w").write("[\n" + ",\n".join(json.dumps(list(o)) for o in all_) + "\n]\n")
print(f"pipelines.json: {len(known)} -> {len(all_)} pairs")
P
;;
*) echo "tools/shader-bank.sh collect|build"; exit 1;;
esac
