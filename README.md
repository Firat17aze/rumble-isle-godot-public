# Rumble Isle: native client (code samples)

Selected source from the native version of [Rumble Isle](https://apps.apple.com/app/id6829776397), a 40-player
top-down battle royale for iPhone and iPad, built with Godot 4.7.

The match rules are TypeScript, shared with the game server. The native client runs them in Apple's JavaScriptCore
through a C++ GDExtension, and Godot draws everything the player sees: the island, characters, HUD and effects.

## What is here

| Path | What |
| --- | --- |
| `native/` | The GDExtension in C++ and Objective-C++: the JavaScript runtime, sound, haptics, text, device state |
| `game/scripts/match/` | Camera, projectiles, loot, storm and the match view |
| `game/scripts/actors/` | Characters, weapons and their overlays |
| `game/scripts/hud/` | Match HUD, minimap, damage numbers |
| `game/scripts/render/` | Scene mirroring, shader and pipeline warm-up, graphics quality |
| `game/scripts/sim/` | The worker thread that steps the match, and its timing tools |
| `game/scripts/world/` | The island |
| `game/shaders/` | Hand-written Godot shaders |
| `tools/` | Profiling and shader-pack tools |

## What is not here

The match rules, server, accounts, store, artwork and sound live in a private repository, so this code is for reading
and does not build into a playable game.

© Rumble Isle. All rights reserved. No licence to reuse this code is granted.
