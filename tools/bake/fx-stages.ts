/**
 * Live's effect stages as pictures, to lay beside the port's (game/tests/fx_stage_probe.gd):
 *   node tools/bake/run.mjs fx-stages.html "kind=card&ids=dragons-roar,lightning"  -> build/ref/fx-stages/
 * Each effect alone on the shop card's stage (536x327) or the Inventory's (572x560), stepped 1/60 s to
 * fixed times, over the same flat colour.
 */
import * as THREE from "three";
import { EliminationEffects } from "../../upstream/src/rendering/systems/eliminationFx";
import { loadFxCreatureModels } from "../../upstream/src/rendering/systems/fxCreatures";
import { loadCharacterModels } from "../../upstream/src/rendering/characters/characterAssets";
import { equippedEliminationEffect, ELIMINATION_EFFECTS } from "../../upstream/src/data/eliminationEffects";
import { getCharacterDesign } from "../../upstream/src/data/characters";
import "../../upstream/src/rendering/shopTurntables";
import "../../upstream/src/rendering/characters/characterStage";
import { save } from "./meshPack";

const query = new URLSearchParams(location.search);
const kind = query.get("kind") ?? "card";
const character = query.get("character") ?? "rex";
const TIMES = (query.get("times") ?? "0.35,0.9,1.6").split(",").map(Number);
const all = Object.keys(ELIMINATION_EFFECTS).filter((id) => equippedEliminationEffect(id));
const ids = query.get("ids") ? query.get("ids")!.split(",") : all;
const [W, H] = kind === "card" ? [536, 327] : [572, 560];

async function main(): Promise<void> {
  await Promise.all([loadFxCreatureModels(), loadCharacterModels([character as never])]);
  const { __cards: cards, __stages: stages } = globalThis as any;
  const renderer = new THREE.WebGLRenderer({ alpha: true, antialias: true, preserveDrawingBuffer: true });
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = kind === "card" ? 1.08 : 1.12;
  renderer.setPixelRatio(1);
  renderer.setSize(W, H, false);
  renderer.setClearColor(0x000000, 0);
  for (const id of ids) {
    const effect = equippedEliminationEffect(id)!;
    const scene = new THREE.Scene();
    const effects = new EliminationEffects(...((kind === "card" ? [0.5] : []) as [number?]));
    scene.add(effects.group);
    const camera = new THREE.PerspectiveCamera(kind === "card" ? 42 : 26, W / H, 0.1, 100);
    const trim = getCharacterDesign(character).trim;
    if (kind === "card") {
      cards.lit(scene);
      effects.setLowCamera(true);
      cards.placeEffect(camera, effect);
      effects.play(effect, 0, 0, trim, character as never, cards.CARD_VICTIM_FACING, cards.CARD_APPROACH[effect.look] ?? 0);
    } else {
      scene.add(new THREE.HemisphereLight(0xffffff, 0x6b5aa8, 1.55));
      for (const [color, strength, x, y, z] of [[0xfff4e6, 2.3, 5, 7, 4], [0xbfd8ff, 0.7, 3, 2, -5], [0xa6e4ff, 2.2, -6, 4, -1]]) {
        const light = new THREE.DirectionalLight(color, strength);
        light.position.set(x, y, z);
        scene.add(light);
      }
      const look = stages.EFFECT_PREVIEW_VIEW[effect.look];
      const yaw = look.yaw ?? 0.3;
      const zoom = 1.35 * look.zoom;
      camera.position.set(Math.cos(yaw) * 9.2 * zoom, look.focusY + 0.9 * zoom, Math.sin(yaw) * 9.2 * zoom);
      camera.lookAt(0, look.focusY + 0.05, 0);
      effects.setLowCamera(true, stages.stageCameraTurn(yaw));
      effects.play(effect, 0, 0, trim, character as never, -yaw + 0.25, effect.look === "air-strike" ? yaw - 0.42 : 0);
    }
    let steps = 0;
    for (const [k, t] of TIMES.entries()) {
      for (; steps < Math.round(t * 60); steps += 1) effects.update(1 / 60);
      renderer.render(scene, camera);
      const out = document.createElement("canvas");
      out.width = W;
      out.height = H;
      const context = out.getContext("2d")!;
      context.fillStyle = query.get("bg") ?? "#2c87e8";
      context.fillRect(0, 0, W, H);
      context.drawImage(renderer.domElement, 0, 0);
      await save(`ref/fx-stages/${kind}-${id}-${k}.png`, await new Promise<Blob>((done) => out.toBlob((b) => done(b!), "image/png")));
    }
    console.log(`[bake] ${id}`);
  }
  console.log("[bake] done");
}
main().catch((e) => console.log("[bake] failed", e));
