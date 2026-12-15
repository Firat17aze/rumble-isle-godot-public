/**
 * Times the game's real match logic, one 60 Hz step at a time, for the engine-speed go/no-go:
 * the Godot app runs this code in the iPhone's JavaScriptCore, which has no JIT in an App Store app.
 * Prints mean / p95 / p99 / max milliseconds per step for each mode.
 */
import { DMath } from "../../upstream/src/simulation/detMath";
import { createGameState, updateGame, type GameInput, type GameState } from "../../upstream/src/simulation/state";
import { createZombieState } from "../../upstream/src/simulation/zombies";
import { createSoccerState } from "../../upstream/src/simulation/soccer";

declare const print: ((line: string) => void) | undefined;
declare const preciseTime: (() => number) | undefined;
const out = (line: string): void => (typeof print === "function" ? print(line) : console.info(line));
const now = (): number =>
  typeof preciseTime === "function" ? preciseTime() * 1000 : (globalThis as unknown as { performance: { now(): number } }).performance.now();

function run(label: string, state: GameState, seconds: number): void {
  state.actors[0].health = 1e7;
  state.actors[0].maxHealth = 1e7;
  const times: number[] = [];
  for (let tick = 0; tick < seconds * 60 && state.phase === "playing"; tick += 1) {
    const input: GameInput = {
      move: { x: DMath.cos(tick / 40), z: DMath.sin(tick / 55) },
      aim: { x: DMath.cos(tick / 25), z: DMath.sin(tick / 25) },
      shooting: tick % 90 < 45,
      reload: tick % 600 === 300
    };
    const t0 = now();
    updateGame(state, input, 1 / 60);
    times.push(now() - t0);
  }
  const sorted = [...times].sort((a, b) => a - b);
  const pick = (q: number): string => sorted[Math.min(sorted.length - 1, Math.floor(q * sorted.length))].toFixed(3);
  const mean = times.reduce((s, t) => s + t, 0) / times.length;
  const alive = state.actors.filter((a) => a.health > 0).length;
  const slow = times.map((t, i) => [t, i]).sort((a, b) => b[0] - a[0]).slice(0, 6).map(([t, i]) => `${i}:${t.toFixed(1)}`).join(" ");
  out(`${label}: slowest steps ${slow}`);
  out(`${label}: steps ${times.length} mean ${mean.toFixed(3)} p95 ${pick(0.95)} p99 ${pick(0.99)} max ${pick(1)} ms (alive ${alive})`);
}

run("royale40", createGameState(1, { maxPlayers: 40 }), 240);
run("atoll40", createGameState(9, { maxPlayers: 40, island: "atoll" }), 120);
run("soccer", createSoccerState(5, {}), 90);
run("zombies", createZombieState(7, {}), 180);
