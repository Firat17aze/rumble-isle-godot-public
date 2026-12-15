// Two builds of the game's bundle, the same run: replays a recording (--js-record=FILE: js_record.gd) through both, call
// by call, with the same random numbers and clock, and compares what comes out. For changes that must not change the game.
//   node tools/perf/bundle-diff.cjs RECORDING OLD_SIM_JS [NEW_SIM_JS = game/sim/sim.js]
// Numbers may differ by 1e-5 of their size (--loose=N: by N); texts must match. The scene mirror may send only what
// changed (tools/sim/mirror.ts): what Godot would hold after each frame is compared, not the frames themselves.
const fs = require("fs"), vm = require("vm"), path = require("path");
const files = process.argv.slice(2).filter((a) => !a.startsWith("--"));
const opt = Object.fromEntries(process.argv.slice(2).filter((a) => a.startsWith("--")).map((a) => a.slice(2).split("=")));
const LOOSE = Number(opt.loose ?? 1e-5);
const bundles = [files[1], files[2] ?? path.join(__dirname, "../../game/sim/sim.js")]
  // three's object ids take random numbers: from a count here, so building fewer objects doesn't shift the game's own.
  .map((f) => fs.readFileSync(f, "utf8").replace("function generateUUID() {", "function generateUUID() {\n return `id-${(globalThis.__ids = (globalThis.__ids ?? 0) + 1)}`;"));
const setup = `
  let seed = 12345, now = 1.7e12;
  Math.random = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  Date.now = () => now; globalThis.__tick = (ms) => { now += ms; };
  globalThis.__run = (kind, name, text, bytes) => {
    const copy = bytes && Uint8Array.from(bytes).buffer;
    const f = globalThis[name];
    if (typeof f !== "function") return undefined;
    return kind === 1 ? f(text) : kind === 2 ? f(text, copy) : f(new Float64Array(copy));
  };`;
const worlds = bundles.map(() => { const c = vm.createContext({ console }); vm.runInContext(setup, c); return c; });
const buf = fs.readFileSync(files[0]);
let at = 0;
const take = () => { const n = buf.readUInt32LE(at); at += 4 + n; return buf.subarray(at - n, at); };
const HEADER = 26, FOLD = 42, STRIDE = 20;
/** What Godot's SceneMirror would hold (scene_mirror.gd apply). */
class Held {
  constructor() { this.nodes = new Map(); }
  apply(d) {
    let k = 1;
    for (let n = 0; n < d[0]; n += 1) {
      const id = d[k], h = Array.from(d.subarray(k + 1, k + HEADER)), bits = h[19], count = h[17], verts = h[18];
      k += HEADER;
      const node = this.nodes.get(id) ?? { vertices: null, plan: null };
      this.nodes.set(id, node);
      node.visible = h[0];
      if (h[0]) { node.look = h.slice(1, 17); node.range = h.slice(20, 24); }
      node.fold = h[24];
      if (count >= 0) { node.count = count; node.instances = Array.from(d.subarray(k, k + count * STRIDE)); k += count * STRIDE; }
      if (verts > 0) { const size = verts * (3 + (bits & 1 ? 3 : 0) + (bits & 2 ? 2 : 0)); node.vertices = d.slice(k, k + size); k += size; }
      if (bits & 4) { node.plan = d.slice(k, k + FOLD); k += FOLD; }
    }
    if (k !== d.length) throw new Error(`mirror frame: read ${k} of ${d.length}`);
  }
}
const held = new Map();
const near = (a, b) => a === b || Math.abs(a - b) <= LOOSE * Math.max(1, Math.abs(a), Math.abs(b)) || (Number.isNaN(a) && Number.isNaN(b));
const sameList = (a, b) => (a == null || b == null ? a == b : a.length === b.length && a.every((v, i) => near(v, b[i])));
let calls = 0, frames = 0, bad = 0, sent = [0, 0];
const complain = (text) => { bad += 1; if (bad <= 12) console.log(`call ${calls}: ${text}`); };
while (at < buf.length) {
  const kind = buf[at++], name = take().toString(), text = take().toString(), bytes = kind >= 2 ? take() : null;
  calls += 1;
  const out = worlds.map((w, i) => {
    if (kind === 0) { vm.runInContext(name === "sim.js" ? bundles[i] : text, w, { filename: name }); return undefined; }
    if (name === "viewFrame") w.__tick(1000 / 60);
    return w.__run(kind, name, text, bytes);
  });
  if (kind === 0) continue;
  if (name === "viewMirror" || name.endsWith("FxFrame") || name === "lobbyLifeFrame") {
    const both = [0, 1].map((i) => {
      const data = name === "viewMirror" ? worlds[i].viewMirrorOut ?? out[i] : out[i];
      const key = `${i}:${name}`;
      if (!held.has(key)) held.set(key, new Held());
      if (data && data.length > 1) { sent[i] += data.length; held.get(key).apply(data); }
      return held.get(key);
    });
    frames += 1;
    for (const [id, a] of both[0].nodes) {
      const b = both[1].nodes.get(id);
      if (!b) { if (a.visible) complain(`${name}: node ${id} missing`); continue; }
      if (a.visible !== b.visible) { complain(`${name}: node ${id} visible ${a.visible} / ${b.visible}`); continue; }
      if (a.visible) {
        if (!sameList(a.look, b.look)) complain(`${name}: node ${id} look\n  ${a.look.map((v) => +v.toFixed(4))}\n  ${b.look.map((v) => +v.toFixed(4))}`);
        if (!sameList(a.range, b.range)) complain(`${name}: node ${id} range ${a.range} / ${b.range}`);
        if (a.count !== b.count || !sameList(a.instances, b.instances)) complain(`${name}: node ${id} instances ${a.count} / ${b.count}`);
        if (a.fold !== b.fold) complain(`${name}: node ${id} fold ${a.fold} / ${b.fold}`);
      }
      if (!sameList(a.vertices && Array.from(a.vertices), b.vertices && Array.from(b.vertices))) complain(`${name}: node ${id} vertices`);
      if (!sameList(a.plan && Array.from(a.plan), b.plan && Array.from(b.plan))) complain(`${name}: node ${id} fold plan`);
    }
    continue;
  }
  if (typeof out[0] === "string" || typeof out[1] === "string") { if (out[0] !== out[1]) complain(`${name}: text differs (${String(out[0]).slice(0, 90)} / ${String(out[1]).slice(0, 90)})`); }
  else if (out[0]?.length !== undefined) {
    // matchStep's header carries how long the step took (H_STEP_MS).
    const skip = name.startsWith("matchStep") ? 18 : -1;
    const i = Array.prototype.findIndex.call(out[0], (v, k) => k !== skip && !near(v, out[1][k]));
    if (out[0].length !== out[1].length || i >= 0) complain(`${name}: ${out[0].length} / ${out[1].length} numbers, first differing at ${i}: ${out[0][i]} / ${out[1][i]}`);
  }
}
console.log(`${calls} calls, ${frames} mirror frames; floats sent ${(sent[0] / frames).toFixed(0)} -> ${(sent[1] / frames).toFixed(0)} a frame`);
console.log(bad ? `BUNDLES DIFFER (${bad})` : "BUNDLES AGREE");
process.exit(bad ? 1 : 0);
