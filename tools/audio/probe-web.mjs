// Renders tools/sim/audioProbe.ts in Chrome (the live AudioManager on real Web Audio, offline), the
// sound files served by the live copy's Vite (build/live). Writes raw float32 stereo.
// Usage: node tools/audio/probe-web.mjs <out.f32>
import { rolldown } from "rolldown";
import { chromium } from "playwright-core";
import { spawn } from "node:child_process";
import fs from "node:fs";

const out = process.argv[2];
const stubs = {
  name: "vite-stubs",
  resolveId(id) {
    if (/\?(url|raw|worker)$/.test(id) || /\.css$/.test(id)) return { id: `\0stub:${id}`, moduleSideEffects: false };
    return null;
  },
  load(id) {
    if (id.startsWith("\0stub:")) return `export default ${JSON.stringify(id.slice(6))};`;
    return null;
  }
};
const build = await rolldown({ input: "tools/audio/probe-web.ts", platform: "browser", plugins: [stubs], logLevel: "warn", transform: { define: { "import.meta.env.BASE_URL": JSON.stringify("/") } } });
const { output } = await build.generate({ format: "iife" });
await build.close();
const bundle = output[0].code;

const PORT = 5311;
const server = spawn("npx", ["vite", "--configLoader", "runner", "--port", String(PORT), "--strictPort", "--host", "127.0.0.1"], { cwd: "build/live", stdio: ["ignore", "pipe", "pipe"] });
await new Promise((resolve, reject) => {
  const timer = setTimeout(() => reject(new Error("vite did not start")), 60000);
  server.stdout.on("data", (d) => {
    if (String(d).includes("Local")) {
      clearTimeout(timer);
      resolve();
    }
  });
});
const browser = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
try {
  const page = await browser.newPage();
  page.on("pageerror", (e) => console.log("pageerror", e.message));
  page.on("console", (m) => console.log("console", m.text()));
  await page.route(`http://127.0.0.1:${PORT}/probe.html`, (route) => route.fulfill({ status: 200, contentType: "text/html", body: "<!doctype html><title>probe</title>" }));
  await page.goto(`http://127.0.0.1:${PORT}/probe.html`);
  await page.addScriptTag({ content: bundle });
  const result = await page.evaluate(() => window.runProbe());
  const left = new Float32Array(Buffer.from(result.left, "base64").buffer.slice(0));
  const right = new Float32Array(Buffer.from(result.right, "base64").buffer.slice(0));
  const inter = new Float32Array(left.length * 2);
  for (let i = 0; i < left.length; i++) {
    inter[2 * i] = left[i];
    inter[2 * i + 1] = right[i];
  }
  fs.writeFileSync(out, Buffer.from(inter.buffer));
  console.log(`[probe-web] wrote ${out}, ${left.length} frames`);
} finally {
  await browser.close();
  server.kill();
}
