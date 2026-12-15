/** tools/sim/roundedBox.ts against three's own, bit for bit (node build/roundedBox.check.js; .jobs/check.sh). */
// (A path, not "three/addons/...": that name is ours in the bundle.)
import { RoundedBoxGeometry as Three } from "../../node_modules/three/examples/jsm/geometries/RoundedBoxGeometry.js";
import { RoundedBoxGeometry as Ours } from "./roundedBox";

let boxes = 0;
for (const segments of [0, 1, 2, 3]) {
  for (let i = 0; i < 40; i += 1) {
    const size = [0.03 + ((i * 37) % 50) / 17, 0.02 + ((i * 13) % 29) / 19, 0.05 + ((i * 7) % 31) / 11] as const;
    const radius = 0.005 + (i % 9) * 0.03;
    const a = new Three(...size, segments, radius);
    const b = new Ours(...size, segments, radius);
    const same = (x: ArrayLike<number> | undefined, y: ArrayLike<number> | undefined): boolean =>
      x === y || (!!x && !!y && x.length === y.length && Array.prototype.every.call(x, (v: number, k: number) => Object.is(v, y[k])));
    for (const name of ["position", "normal", "uv"])
      if (!same(a.attributes[name].array, b.attributes[name].array)) throw new Error(`rounded box ${size} ${segments} ${radius}: ${name} differs`);
    if (!same(a.index?.array, b.index?.array)) throw new Error("rounded box: index differs");
    if (JSON.stringify([a.type, a.parameters, a.groups]) !== JSON.stringify([b.type, b.parameters, b.groups])) throw new Error(`rounded box ${size} ${segments}: ${JSON.stringify([a.groups, b.groups])}`);
    boxes += 1;
  }
}
console.log(`ROUNDED BOX OK (${boxes})`);
