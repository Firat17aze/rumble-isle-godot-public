/**
 * Times the live game's character animation (buildCharacter + animateRig, three.js core only) per
 * character per frame, for the "run the existing animation code in JavaScriptCore" decision.
 */
import { CHARACTER_DESIGNS as ROSTER } from "../../upstream/src/data/characters";
import { buildCharacter } from "../../upstream/src/rendering/characters/characterRig";
import { animateRig } from "../../upstream/src/rendering/characters/characterAnimation";

declare const print: ((line: string) => void) | undefined;
declare const preciseTime: (() => number) | undefined;
const out = (line: string): void => (typeof print === "function" ? print(line) : console.info(line));
const now = (): number => (typeof preciseTime === "function" ? preciseTime() * 1000 : performance.now());

const rigs = ROSTER.slice(0, 8).map((design, i) => buildCharacter(design, { seed: i }));
const frames = 600;
const t0 = now();
for (let f = 0; f < frames; f += 1) {
  const time = f / 60;
  for (const rig of rigs) {
    animateRig(rig, { time, speed: f % 240 < 160 ? 4.2 : 0, moveX: Math.cos(time), moveZ: Math.sin(time), weaponWeight: 1, holdWeapon: true, weaponClass: "assault", aim: f % 120 < 60 ? 1 : 0 });
  }
}
const ms = now() - t0;
out(`animateRig: ${(ms / (frames * rigs.length)).toFixed(3)} ms per character per frame (${rigs.length} rigs, ${frames} frames)`);
