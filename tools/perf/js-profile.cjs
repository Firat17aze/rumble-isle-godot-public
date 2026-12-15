// Which JavaScript functions are behind a slow call: replays a run written by the game (--js-record=FILE:
// game/scripts/sim/js_record.gd) in Node's interpreter (no JIT, as on a phone) with the sampling profiler on.
//   node --no-opt --no-maglev --no-sparkplug tools/perf/js-profile.cjs FILE [--slow=20] [--call=viewFrame] [--depth=9] [--sim=OTHER_BUNDLE]
// Prints the call tree of every call slower than --slow ms (--call: only those of that name), and, for all the calls
// of each function together, the functions the time goes to (--steady=NAME: the tree of all its calls under --slow).
const fs = require("fs"), vm = require("vm"), path = require("path");
const opt = Object.fromEntries(process.argv.slice(3).map((a) => a.replace(/^--/, "").split("=")));
const SLOW = Number(opt.slow ?? 20), DEPTH = Number(opt.depth ?? 9), LEAST = Number(opt.least ?? 4);
const session = new (require("inspector").Session)();
session.connect();
const post = (method, params) => {
  let out;
  session.post(method, params ?? {}, (e, r) => { if (e) throw new Error(JSON.stringify(e)); out = r; });
  return out;
};
const buf = fs.readFileSync(process.argv[2]);
let at = 0;
const take = () => { const n = buf.readUInt32LE(at); at += 4 + n; return buf.subarray(at - n, at); };
const ran = [];
function run(kind, name, text, bytes) {
  if (kind === 0) return vm.runInThisContext(name === "sim.js" ? fs.readFileSync((opt.sim ?? path.join(__dirname, "../../game/sim/sim.js")), "utf8") : text, { filename: name });
  const f = globalThis[name];
  if (typeof f !== "function") return undefined;
  const copy = bytes && new Uint8Array(bytes).buffer;
  return kind === 1 ? f(text) : kind === 2 ? f(text, copy) : f(new Float64Array(copy));
}
post("Profiler.enable");
post("Profiler.setSamplingInterval", { interval: 250 });
post("Profiler.start");
const origin = process.hrtime.bigint();
const us = () => Number((process.hrtime.bigint() - origin) / 1000n);
while (at < buf.length) {
  const kind = buf[at++];
  const name = take().toString(), text = take().toString(), bytes = kind >= 2 ? take() : null;
  const t0 = us();
  try { run(kind, name, text, bytes); } catch (e) { console.log(`${name} threw: ${e.message}`); }
  ran.push({ name, t0, t1: us() });
}
const { profile } = post("Profiler.stop");
const byId = new Map(profile.nodes.map((n) => [n.id, n]));
for (const n of profile.nodes) for (const c of n.children ?? []) byId.get(c).parent = n;
// Sample times on our clock: the profile starts as we did, give or take the start call.
const samples = [];
let t = 0;
profile.samples.forEach((id, i) => { t += profile.timeDeltas[i]; samples.push([t, id]); });
const shift = samples.length ? samples[samples.length - 1][0] - ran[ran.length - 1].t1 : 0;
const label = (n) => `${n.callFrame.functionName || "(anon)"}:${n.callFrame.lineNumber + 1}`;
function tree() { return { ms: 0, kids: new Map() }; }
function add(root, id, ms) {
  const chain = [];
  for (let n = byId.get(id); n; n = n.parent) if (n.callFrame.url === "sim.js" || n.callFrame.functionName === "(garbage collector)") chain.push(label(n));
  let node = root;
  node.ms += ms;
  for (const name of chain.reverse()) {
    if (!node.kids.has(name)) node.kids.set(name, tree());
    node = node.kids.get(name);
    node.ms += ms;
  }
}
function show(node, name, depth, scale) {
  if (node.ms / scale < LEAST || depth > DEPTH) return;
  console.log(`${"  ".repeat(depth)}${(node.ms / scale).toFixed(scale > 1 ? 2 : 0)} ${name}`);
  for (const [k, v] of [...node.kids].sort((a, b) => b[1].ms - a[1].ms)) show(v, k, depth + 1, scale);
}
let s = 0;
const steady = tree();
let steadyCalls = 0;
for (const call of ran) {
  const ms = (call.t1 - call.t0) / 1000;
  const root = tree();
  let last = call.t0;
  while (s < samples.length && samples[s][0] - shift < call.t0) s += 1;
  while (s < samples.length && samples[s][0] - shift <= call.t1) { add(root, samples[s][1], (samples[s][0] - shift - last) / 1000); last = samples[s][0] - shift; s += 1; }
  if (ms >= SLOW && (!opt.call || opt.call === call.name)) {
    console.log(`\n### ${call.name} ${ms.toFixed(0)} ms at ${(call.t0 / 1e6).toFixed(2)} s`);
    show(root, "", 0, 1);
  }
  if (opt.steady === call.name && ms < SLOW) {
    steadyCalls += 1;
    const merge = (a, b) => { a.ms += b.ms; for (const [k, v] of b.kids) { if (!a.kids.has(k)) a.kids.set(k, tree()); merge(a.kids.get(k), v); } };
    merge(steady, root);
  }
}
// --self=NAME (or "all"): the functions the calls under --slow spend their own time in.
if (opt.self) {
  const own = {}, names = new Set(opt.self === "all" ? ran.map((c) => c.name) : [opt.self]);
  let i = 0, n = 0;
  for (const call of ran) {
    while (i < samples.length && samples[i][0] - shift < call.t0) i += 1;
    const counts = names.has(call.name) && (call.t1 - call.t0) / 1000 < SLOW;
    if (counts) n += 1;
    let last = call.t0;
    while (i < samples.length && samples[i][0] - shift <= call.t1) {
      if (counts) { const k = label(byId.get(samples[i][1])); own[k] = (own[k] ?? 0) + (samples[i][0] - shift - last) / 1000; }
      last = samples[i][0] - shift;
      i += 1;
    }
  }
  console.log(`\n### own time, ${opt.self}, ms for each of ${opt.self === "all" ? ran.filter((c) => c.name === "viewFrame").length : n} ${opt.self === "all" ? "frames" : "calls"}`);
  const per = opt.self === "all" ? ran.filter((c) => c.name === "viewFrame").length : n;
  for (const [k, ms] of Object.entries(own).sort((a, b) => b[1] - a[1]).slice(0, 45)) console.log(`${(ms / per).toFixed(3).padStart(8)}  ${k}`);
}
if (steadyCalls) { console.log(`\n### ${opt.steady}: ${steadyCalls} calls under ${SLOW} ms, ms a call`); show(steady, "", 0, steadyCalls); }
const totals = {};
for (const c of ran) { const e = (totals[c.name] ??= { n: 0, ms: 0, worst: 0 }); e.n += 1; e.ms += (c.t1 - c.t0) / 1000; e.worst = Math.max(e.worst, (c.t1 - c.t0) / 1000); }
console.log("\ncalls      total ms    each   worst  function");
for (const [name, e] of Object.entries(totals).sort((a, b) => b[1].ms - a[1].ms).slice(0, Number(opt.top ?? 25))) console.log(`${String(e.n).padStart(6)} ${e.ms.toFixed(0).padStart(10)} ${(e.ms / e.n).toFixed(2).padStart(8)} ${e.worst.toFixed(0).padStart(7)}  ${name}`);
