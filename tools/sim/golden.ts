/**
 * Same scripted matches as the live game's tests/unit/fixtures/crossEngineMatches.ts, exposed as
 * globalThis.crossEngineDigests() so Godot (through JsRuntime) and Node can print and compare them.
 */
import { DMath } from "../../upstream/src/simulation/detMath";
import { createGameState, updateGame, type GameInput, type GameState } from "../../upstream/src/simulation/state";
import { createSoccerState } from "../../upstream/src/simulation/soccer";
import { createZombieState } from "../../upstream/src/simulation/zombies";

function digest(text: string): string {
  let a = 0x811c9dc5;
  let b = 0x01000193;
  for (let index = 0; index < text.length; index += 1) {
    const code = text.charCodeAt(index);
    a = Math.imul(a ^ code, 16777619);
    b = Math.imul(b ^ code, 2246822519);
  }
  return (a >>> 0).toString(16).padStart(8, "0") + (b >>> 0).toString(16).padStart(8, "0");
}

/** Called after every step (the shipped bundle runs the character animation between steps). */
export type Between = (state: GameState, tick: number) => void;

function play(label: string, state: GameState, seconds: number, between?: Between): string {
  state.actors[0].health = 1e7;
  state.actors[0].maxHealth = 1e7;
  for (let tick = 0; tick < seconds * 60 && state.phase === "playing"; tick += 1) {
    const input: GameInput = {
      move: { x: DMath.cos(tick / 40), z: DMath.sin(tick / 55) },
      aim: { x: DMath.cos(tick / 25), z: DMath.sin(tick / 25) },
      shooting: tick % 90 < 45,
      reload: tick % 600 === 300
    };
    updateGame(state, input, 1 / 60);
    between?.(state, tick);
  }
  return `${label} ${digest(JSON.stringify(state))}`;
}

function dropState(): GameState {
  const player = createGameState(3, { maxPlayers: 40 }).actors[0].id;
  return createGameState(3, { aimSensitivity: 1, maxPlayers: 40, drop: { targets: { [player]: { x: 12, z: -30 } } } });
}

export const crossEngineDigests = (between?: Between): string =>
  [
    play("royale", createGameState(1, { maxPlayers: 40 }), 75, between),
    // The solo royale as the app starts it (gameController.createRoyaleState): with the drop.
    play("drop", dropState(), 75, between),
    play("atoll", createGameState(9, { maxPlayers: 40, island: "atoll" }), 60, between),
    play("soccer", createSoccerState(5, {}), 60, between),
    play("zombies", createZombieState(7, {}), 90, between)
  ].join("\n");
(globalThis as Record<string, unknown>).crossEngineDigests = (): string => crossEngineDigests();

declare const process: { argv: string[] } | undefined;
if (typeof process !== "undefined" && process.argv.includes("--print")) {
  console.info(crossEngineDigests());
}
