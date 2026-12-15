/**
 * Live's own results pictures, to lay beside the port's (results_hero.gd):
 *   node tools/bake/run.mjs stand.html "who=vex:major:rest,marlow:captain-3:out"  -> build/ref/stand/<id>-<rank>.png
 */
import { RANKS } from "../../upstream/src/data/rankInsignia";
import { setLocalBoardRank } from "../../upstream/src/rendering/characters/localRank";
import { loadCharacterModels } from "../../upstream/src/rendering/characters/characterAssets";
import { loadResultsPictures } from "../../upstream/src/ui/characterStageLoader";
import { save } from "./meshPack";

async function main(): Promise<void> {
  const who = (new URLSearchParams(location.search).get("who") ?? "rex:recruit:out").split(",").map((w) => w.split(":"));
  await loadCharacterModels(who.map(([id]) => id) as never);
  for (const [id, rank, mood] of who) {
    setLocalBoardRank(RANKS.find((r) => r.id === rank));
    const pictures = await loadResultsPictures(id as never, null, 1024, 1.16, (mood ?? "out") as never);
    if (!pictures) throw new Error(`${id}: no picture`);
    await save(`ref/stand/${id}-${rank}-${mood ?? "out"}.png`, await (await fetch(pictures.hero)).blob());
    console.log(`[bake] ${id} ${rank}`);
  }
  console.log("[bake] done");
}
main().catch((error: unknown) => console.log(`[bake] failed ${error instanceof Error ? `${error.message}\n${error.stack}` : String(error)}`));
