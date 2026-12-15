# Rumble Isle

Rumble Isle is a 40-player battle royale for iPhone and iPad. You drop onto an island, find a weapon and try to
outlast everyone else while the storm closes in. It's out now on the
[App Store](https://apps.apple.com/app/id6829776397).

The current release runs in a web view. This repository has the source of the native client that will replace it, built
with Godot 4.7 and a C++ extension. It's still in development, and a few parts stay private (see the end).

## How it works

The rules of a match are written in TypeScript, and the game server runs the same code. Rather than rewrite them for
Godot and keep two versions in step, we kept the original. On the phone it runs in JavaScriptCore, the JavaScript engine
built into iOS, through a small extension (`native/src/js_runtime.cpp`). Godot takes care of the drawing and the input.

## Where to start reading

**Keeping the game smooth when the rules are slow.** iOS doesn't let an app compile JavaScript to machine code, so a busy
late-game step can take 20 to 50 ms, longer than a whole frame. The rules run on their own thread and the picture stays
one frame behind, so a slow step doesn't freeze the screen. See `game/scripts/sim/sim_worker.gd`.

**No hitch the first time something appears.** Godot prepares a shader the first time it meets a new kind of mesh, and on
a freshly installed game that costs 20 to 100 ms each time. Early builds paused on the first parachute and on every new
effect. `game/scripts/render/pipeline_bank.gd` now does that work while the player is in a menu or on a loading screen.

**Emoji without the memory bill.** When the game's own fonts don't have a character, Godot's fallback loads the entire
system font: 180 MB of memory for a single emoji. `native/src/native_text.cpp` asks iOS to draw just that character into
a small image instead.

**Adapting to the phone.** On Auto, the game lowers its resolution first when frames run long, and only then cuts
shadows and particles. The rules, and the timings behind them, are in `game/scripts/render/graphics_quality.gd`.

**The same match on every engine.** The server runs the rules in Node, the phone in JavaScriptCore. `tools/check-golden.sh`
plays the same scripted matches in both and compares a fingerprint of the results, so a difference fails the check.

**Bringing the web game's look across.** The original world is built in three.js. `tools/bake/` opens that code in a
headless browser and saves the finished islands for Godot, and `tools/sim/glslToGodot.ts` turns the effects' WebGL shaders
into Godot ones.

## Layout

- `native/` is the C++ and Objective-C++ extension: the JavaScript runtime, sound, text, haptics and other iOS features
- `game/scripts/app.gd` starts the game and moves between its screens
- `game/scripts/match/`, `hud/`, `actors/` and `world/` draw a match: camera, HUD, minimap, weapons and the island
- `game/scripts/ui/` has every menu: lobby, inventory, shop, battle pass, ranked, friends, results, settings
- `game/scripts/render/` and `game/shaders/` are the rendering code and the hand-written shaders
- `game/tests/` has the checks and small test scenes
- `tools/sim/` is the TypeScript that runs beside the rules: character animation, effects, sound, three.js export
- `tools/bake/`, `tools/audio/` and `tools/perf/` prepare assets, compare sound with the original and profile frames

## Where it stands

It plays the whole game on the iPhone: the lobby, matches on both islands at every team size, the shop, battle pass,
ranked, friends and settings, with the same rules as the released game. It runs noticeably smoother than the web
version: shaders are baked for the phone ahead of time, and characters, guns and islands stay loaded between matches.
The next step is shipping it as an update of the App Store app, so players keep their accounts and progress.

## What's not here

The match rules, the server, sign-in and purchase code, the update system, artwork and sounds are in a private
repository, so this code won't build into a playable game. Some files refer to ones that aren't here. It's published for
reading only.

Parts adapted from other projects are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

© Rumble Isle. All rights reserved.
