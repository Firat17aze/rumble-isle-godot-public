/**
 * Vibration (live platform/haptics.ts HapticsController): which moments are felt and how strongly. The phone's
 * own engine is Godot's side (NativeHaptics); each frame's strongest pulse goes over in its header (app.ts).
 */
import type { SimEvent } from "../../upstream/src/simulation/events";

/** 0 nothing, 1 light, 2 medium, 3 heavy. */
type Pulse = 1 | 2 | 3;
const LIGHT: Pulse = 1;
const MEDIUM: Pulse = 2;
const HEAVY: Pulse = 3;
const MIN_INTERVAL_MS = 70;

let lastPulseAt = 0;
let waiting = 0;

function pulse(style: Pulse, force = false): void {
  const now = Date.now();
  if (!force && now - lastPulseAt < MIN_INTERVAL_MS) return;
  lastPulseAt = now;
  waiting = Math.max(waiting, style);
}

/** A light tick: the fresh magazine seating, a mark placed, a goal of the lesson met. */
export const hapticTap = (): void => pulse(LIGHT, true);

export function hapticEvents(events: readonly SimEvent[], playerId: string): void {
  for (const event of events) {
    if (event.type === "actorDamaged" && event.actorId === playerId && event.sourceActorId !== null) pulse(event.amount >= 25 ? HEAVY : MEDIUM);
    else if (event.type === "actorEliminated" && event.killerId === playerId) pulse(HEAVY);
    else if (event.type === "weaponFired" && event.actorId === playerId) pulse(LIGHT);
    else if (event.type === "meleeStrike" && event.actorId === playerId && event.hit) pulse(event.strike === "kick" ? HEAVY : MEDIUM);
    else if (event.type === "actorTouchdown" && event.actorId === playerId) pulse(MEDIUM);
    else if (event.type === "actorDowned" && event.actorId === playerId) pulse(HEAVY, true);
    else if (event.type === "matchEnded") pulse(HEAVY, true);
  }
}

/** This frame's pulse; `seen`: Godot uses this frame (one of no steps is not read). */
export function hapticTake(seen: boolean): number {
  const now = waiting;
  if (seen) waiting = 0;
  return now;
}
