/**
 * The lobby beach's gulls, flown by the live code (beachLife.ts createBeachLife) and mirrored for
 * Godot (SceneMirror). The swash is drawn by Godot's own port of its shader (baked with the beach),
 * so it is taken out of the mirrored group; its clock still runs here, harmlessly.
 *
 *   lobbyLifeDescriptors()  the gulls' meshes, once ("" after)
 *   lobbyLifeFrame(time)    SceneMirror.frame after update(time)
 *   lobbyLifeReset(title)   drops them (leaving the lobby); "1": the next ones are the sign-in beach's
 */
import { createBeachLife, LOBBY_LIFE_LAYOUT, TITLE_LIFE_LAYOUT, type BeachLife } from "../../upstream/src/rendering/characters/beachLife";
import { SceneMirror } from "./mirror";

let life: BeachLife | null = null;
let title = false;
let mirror: SceneMirror | null = null;

function ensure(): void {
  if (life) return;
  life = createBeachLife(title ? TITLE_LIFE_LAYOUT : LOBBY_LIFE_LAYOUT);
  const swash = life.root.getObjectByName("beach-swash");
  if (swash) life.root.remove(swash);
  mirror = new SceneMirror(life.root);
}

export function lobbyLifeDescriptors(): string {
  ensure();
  return mirror!.descriptors();
}

export function lobbyLifeFrame(time: number): Float32Array {
  ensure();
  life!.update(time);
  return mirror!.frame();
}

export function lobbyLifeReset(forTitle = false): void {
  title = forTitle;
  life = null;
  mirror = null;
}
