// Dev server for the bake pages: they run the live game's own three.js builders (upstream/src) in a
// browser and POST the results here, which writes them under game/baked/.
import { defineConfig, type Plugin } from "vite";
import { mkdirSync, writeFileSync } from "node:fs";
import path from "node:path";

const OUT = path.resolve(__dirname, "../../game/baked");

function saver(): Plugin {
  return {
    name: "bake-saver",
    configureServer(server) {
      server.middlewares.use("/__save", (req, res) => {
        const name = new URL(req.url ?? "", "http://x").searchParams.get("name") ?? "";
        if (!/^[\w./-]+$/.test(name) || name.includes("..")) {
          res.statusCode = 400;
          res.end("bad name");
          return;
        }
        const chunks: Buffer[] = [];
        req.on("data", (c: Buffer) => chunks.push(c));
        req.on("end", () => {
          // ("ui/…": pictures Godot imports, kept with the game's other ones.)
          // ("ref/…": live's own pictures to compare with, outside the game.)
          const file = name.startsWith("ui/") ? path.join(OUT, "..", name) : name.startsWith("ref/") ? path.join(OUT, "../../build", name) : path.join(OUT, name);
          mkdirSync(path.dirname(file), { recursive: true });
          writeFileSync(file, Buffer.concat(chunks));
          res.end("ok");
        });
      });
    }
  };
}

/** The shop cards' and the stage's private rules, for fx-stages.ts. */
function exposeStages(): Plugin {
  return {
    name: "expose-stages",
    transform(code, id) {
      if (/rendering\/shopTurntables\.ts/.test(id)) return `${code}\nglobalThis.__cards = { placeEffect, lit, CARD_VICTIM_FACING, CARD_APPROACH };\n`;
      if (/rendering\/characters\/characterStage\.ts/.test(id)) return `${code}\nglobalThis.__stages = { EFFECT_PREVIEW_VIEW, stageCameraTurn };\n`;
      return null;
    }
  };
}

/** The effects' private models and painted textures, for fx.ts. */
function exposeFx(): Plugin {
  return {
    name: "expose-fx",
    transform(code, id) {
      if (/rendering\/systems\/fxCreatures\.ts/.test(id)) return `${code}\nglobalThis.__fxModels = models;\n`;
      if (/rendering\/systems\/fxPremiumEffects\.ts/.test(id))
        return `${code}\nglobalThis.__fxPaint = { paperTexture, radialGlowTexture, artillerySmokeTexture, artilleryFlashTexture, artilleryScorchTexture };\n`;
      return null;
    }
  };
}

export default defineConfig({
  root: __dirname,
  // The live game's assets (character models, textures), served like the game serves them.
  publicDir: path.resolve(__dirname, "../../upstream/public"),
  plugins: [saver(), exposeFx(), exposeStages()],
  server: { port: 5199, strictPort: true, fs: { allow: [path.resolve(__dirname, "../..")] } },
  logLevel: "warn"
});
