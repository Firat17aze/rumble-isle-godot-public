/**
 * Living faces (live rendering/characters/characterFace.ts FaceLayer, rigFace.ts, matchFaces.ts): the live game's own
 * director decides every frame what the lids, eyes, brows and mouth do; here its numbers are packed behind the
 * character's pose, and Godot's character shader (game/shaders/standard_common.gdshaderinc, FACE) moves the painted
 * face by them. The head's own turn goes into the pose.
 */
import * as THREE from "three";
import { CHARACTER_FACES } from "../../upstream/src/data/characterFaces";
import type { CharacterId } from "../../upstream/src/data/characters";
import type { DanceId } from "../../upstream/src/data/emotes";
import { DANCES, dancePlays } from "../../upstream/src/rendering/characters/characterDances";
import type { CharacterRig } from "../../upstream/src/rendering/characters/characterRig";
import { applyHeadOffset, cameraYawOf, FaceDirector, MOMENT_PRIORITY, poseFaceState } from "../../upstream/src/rendering/characters/faceDirector";
import { DANCE_FACES } from "../../upstream/src/rendering/characters/faceTracks";
import { updateWornProps } from "../../upstream/src/rendering/characters/wornProps";
import type { FaceId } from "../../upstream/src/rendering/characters/faceMoods";
import type { SimEvent } from "../../upstream/src/simulation/events";

/** Numbers of one face behind its pose: lids 4, look 4 (eyes x y, brows), move 3 (tilt, smile, smirk). */
export const FACE_FLOATS = 11;
interface Dance {
  id: DanceId;
  start: number;
  loop?: boolean;
}

/** Characters whose skin below the eyes is mask or paint (characterFace.ts FLAT_LIDS). */
const FLAT_LIDS: ReadonlySet<string> = new Set(["kage", "hawk", "ivy", "raven", "grit"]);

/** Where the character's face is painted and its colours, for the shader (FaceLayer's uniforms; colours linear). JSON, "" without one. */
export function characterFace(id: string): string {
  const face = CHARACTER_FACES[id as CharacterId];
  if (!face) return "";
  const [ew, eh] = face.eyeSize;
  const colour = (hex: number): number[] => new THREE.Color(hex).toArray() as number[];
  return JSON.stringify({
    fc_eye: [face.eyeGap, face.eyesY, ew * 0.62, eh * 0.56],
    fc_brow: [face.eyesY + eh / 2 + 0.06, 0.13, 0.07, 0],
    fc_mouth: [face.mouthY - 0.02, 0.15, 0.08, 0],
    fc_hide: [face.hideEye ?? 0, face.hideBrows ? 1 : 0, face.hideMouth ? 1 : 0, FLAT_LIDS.has(id) ? 1 : 0],
    fc_lid_skin: colour(face.lidSkin ?? face.skin),
    fc_lash: new THREE.Color("#251814").toArray()
  });
}

/** One face: its director and the dance it follows. */
export class Face {
  readonly director: FaceDirector;
  private trackedId: DanceId | null = null;
  private trackedStart = -1;

  constructor(readonly characterId: string, seed: number) {
    this.director = new FaceDirector(null, characterId as CharacterId, seed);
  }

  track(dance: Dance | null): void {
    if (dance) {
      if (this.trackedId === dance.id && this.trackedStart === dance.start) return;
      const def = DANCES[dance.id];
      this.director.setTrack(DANCE_FACES[dance.id], dance.start, def.bpm, def.beats, dancePlays(def), dance.loop === true);
      this.trackedId = dance.id;
      this.trackedStart = dance.start;
    } else if (this.trackedId !== null) {
      this.director.setTrack(null);
      this.trackedId = null;
    }
  }

  /** RigFace.update: on a stage, after the body is posed. `camera`: where it is, beside the character's root. */
  pose(rig: CharacterRig, time: number, dance: Dance | null, camera: THREE.Vector3): void {
    this.track(dance);
    this.director.setCameraYaw(cameraYawOf(rig.root, camera));
    this.director.update(time);
    applyHeadOffset(rig.head, this.director.head);
    if (rig.wornProps?.some((prop) => prop.asset.bone === "head")) updateWornProps(rig, { time, weaponWeight: 1, dance });
  }

  /** showStillFace: one face, held (the results' picture). */
  still(face: FaceId): void {
    poseFaceState(this.director.state, face);
  }

  write(out: Float32Array, at: number): number {
    const s = this.director.state;
    out[at++] = s.lidL;
    out[at++] = s.lidR;
    out[at++] = s.botL;
    out[at++] = s.botR;
    out[at++] = s.gazeX;
    out[at++] = s.gazeY;
    out[at++] = s.browL;
    out[at++] = s.browR;
    out[at++] = s.tilt;
    out[at++] = s.smile;
    out[at++] = s.smirk;
    return at;
  }
}

// --- In a match (matchFaces.ts): the player's own face, and anyone dancing close enough to see. ---

const DANCER_FACE_RANGE = 16;
const MAX_FACES = 5;
const faces = new Map<string, Face>();
const moments = { kill: false, hit: false, shoot: false };

export function matchFacesReset(): void {
  faces.clear();
  moments.kill = moments.hit = moments.shoot = false;
}

export function matchFaceEvents(events: readonly SimEvent[], playerId: string): void {
  for (const event of events) {
    if (event.type === "actorEliminated" && event.killerId === playerId && event.actorId !== playerId) moments.kill = true;
    else if (event.type === "actorDamaged" && event.actorId === playerId && event.amount > 0) moments.hit = true;
    else if (event.type === "weaponFired" && event.actorId === playerId) moments.shoot = true;
  }
}

/** The actor's face this frame, or null for a plain one. `away`: how far from the viewer. */
export function matchFace(actorId: string, characterId: string, isViewer: boolean, away: number, dance: Dance | null, time: number): Face | null {
  let face = faces.get(actorId);
  if (!face || face.characterId !== characterId) {
    if (!face && !isViewer && (!dance || away >= DANCER_FACE_RANGE || faces.size >= MAX_FACES)) return null;
    if (!CHARACTER_FACES[characterId as CharacterId]) return null;
    face = new Face(characterId, actorId.length * 31 + 7);
    // Nothing idles on its own in a match: the face rests, blinks, and reacts.
    face.director.setAmbient(false);
    faces.set(actorId, face);
  }
  face.track(dance);
  if (isViewer) {
    // Strongest last: a wince on a hit beats a grin beats the determined look.
    if (moments.shoot) face.director.moment("determined", 0.9, time, MOMENT_PRIORITY.shoot);
    if (moments.kill) face.director.moment("grin", 1.5, time, MOMENT_PRIORITY.elimination);
    if (moments.hit) face.director.moment("wince", 0.45, time, MOMENT_PRIORITY.hit);
    moments.shoot = moments.kill = moments.hit = false;
  }
  face.director.update(time);
  return face;
}

export function matchFaceGone(actorId: string): void {
  faces.delete(actorId);
}
