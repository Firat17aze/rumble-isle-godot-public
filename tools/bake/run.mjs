// Runs a bake page headless: starts the bake dev server, opens the page in Chromium, waits for
// "[bake] done". Usage: node tools/bake/run.mjs [page.html] [query]
import { createServer } from "vite";
import { chromium } from "playwright-core";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));
const page = process.argv[2] ?? "index.html";
const query = process.argv[3] ?? "";
const server = await createServer({ configFile: path.join(here, "vite.config.ts") });
await server.listen();
const browser = await chromium.launch({ args: ["--use-angle=metal", "--enable-unsafe-swiftshader"] });
const tab = await browser.newPage();
let finished = false;
const done = new Promise((resolve) => {
  tab.on("console", (msg) => {
    const text = msg.text();
    if (text.startsWith("[bake]") || msg.type() === "error") console.log(text);
    if (text.startsWith("[bake] done") || text.startsWith("[bake] failed")) {
      finished = !text.startsWith("[bake] failed");
      resolve();
    }
  });
  tab.on("pageerror", (error) => {
    console.log("page error", error.message);
    resolve();
  });
});
await tab.goto(`http://localhost:5199/${page}${query ? `?${query}` : ""}`);
await done;
await browser.close();
await server.close();
process.exit(finished ? 0 : 1);
