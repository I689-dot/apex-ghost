#!/usr/bin/env node
/**
 * Cuts a steering wheel that is part of the dash's mesh out of a car's body, so it turns (tools/godot/class-cars.json
 * "wheel"): every separate piece lying wholly inside a short cylinder round the wheel's hub goes to a "steering_rim"
 * node at the hub, as the converter makes for a car whose wheel it finds by name (CarVisual turns it). Whole pieces
 * only: the stalks and the column, which reach out of the cylinder, stay. Runs again without change (pieces a wider
 * cylinder adds join the wheel). WHY=1 lists the bigger pieces round the hub that stay, and how far they reach.
 *
 *   node tools/godot/cut-wheel.mjs '{"centre":[x,y,z],"axis":[x,y,z],"r":0.2,"depth":[-0.092,0.09]}' <file.glb> ...
 * axis: from the hub to the driver; r: the cylinder's radius (m); depth: its ends along the axis (- = towards the dash).
 */
import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { prune } from '@gltf-transform/functions';
import path from 'node:path';

const cfg = JSON.parse(process.argv[2]);
const [cx, cy, cz] = cfg.centre;
const len = Math.hypot(...cfg.axis);
const n = cfg.axis.map((v) => v / len);
const R = cfg.r ?? 0.2;
const [d0, d1] = cfg.depth ?? [-0.092, 0.09];
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);

for (const file of process.argv.slice(3)) {
  const doc = await io.read(file);
  const root = doc.getRoot();
  const name = path.basename(file);
  const body = root.listNodes().find((x) => x.getName() === 'body' && x.getMesh());
  const m = body.getWorldMatrix();
  const had = root.listNodes().find((x) => x.getName() === 'steering_wheel_mesh');
  const mesh = had ? had.getMesh() : doc.createMesh('steering_wheel_mesh');
  const buffer = root.listBuffers()[0];
  let moved = 0;
  for (const prim of [...body.getMesh().listPrimitives()]) {
    const pos = prim.getAttribute('POSITION');
    const ind = prim.getIndices();
    if (!ind) continue;
    const count = pos.getCount();
    // the corners that share a place are one (split normals and UV seams part them in the file)
    const at = new Map();
    const id = new Int32Array(count);
    const inside = new Uint8Array(count);
    const dep = new Float32Array(count);
    const rad = new Float32Array(count);
    const p = [];
    for (let i = 0; i < count; i++) {
      pos.getElement(i, p);
      const x = m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12] - cx;
      const y = m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13] - cy;
      const z = m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14] - cz;
      const k = `${Math.round(x * 1e4)},${Math.round(y * 1e4)},${Math.round(z * 1e4)}`;
      if (!at.has(k)) at.set(k, i);
      id[i] = at.get(k);
      const d = x * n[0] + y * n[1] + z * n[2];
      dep[i] = d;
      rad[i] = Math.sqrt(Math.max(0, x * x + y * y + z * z - d * d));
      inside[i] = d > d0 && d < d1 && x * x + y * y + z * z - d * d < R * R ? 1 : 0;
    }
    const up = Int32Array.from({ length: count }, (_, i) => i);
    const find = (a) => {
      while (up[a] !== a) a = up[a] = up[up[a]];
      return a;
    };
    const idx = ind.getArray();
    for (let t = 0; t < idx.length; t += 3) {
      const a = find(id[idx[t]]);
      up[find(id[idx[t + 1]])] = a;
      up[find(id[idx[t + 2]])] = find(a);
    }
    const out = new Uint8Array(count);
    for (let t = 0; t < idx.length; t++) if (!inside[idx[t]]) out[find(id[idx[t]])] = 1;
    if (process.env.WHY) {
      const box = new Map();
      for (const i of idx) {
        const r = find(id[i]);
        const e = box.get(r) ?? box.set(r, [0, 0, 0, 9, -9]).get(r);
        e[0]++;
        e[1] += inside[i];
        e[2] = Math.max(e[2], rad[i]);
        e[3] = Math.min(e[3], dep[i]);
        e[4] = Math.max(e[4], dep[i]);
      }
      for (const [r, e] of box) if (out[r] && e[0] > 600 && e[1] / e[0] > 0.6) console.log(`[wheel] stays: ${prim.getMaterial().getName().slice(-30)} ${e[0] / 3} triangles, reach ${e[2].toFixed(3)}, depth ${e[3].toFixed(3)} to ${e[4].toFixed(3)}`);
    }
    const stay = [];
    const go = [];
    for (let t = 0; t < idx.length; t += 3) (out[find(id[idx[t]])] ? stay : go).push(idx[t], idx[t + 1], idx[t + 2]);
    if (!go.length) continue;
    moved += go.length / 3;
    // the wheel's own copy of the corners it uses, from the hub
    const map = new Map();
    const from = [];
    const gi = go.map((i) => {
      if (!map.has(i)) {
        map.set(i, from.length);
        from.push(i);
      }
      return map.get(i);
    });
    const q = doc.createPrimitive().setMaterial(prim.getMaterial()).setIndices(doc.createAccessor().setType('SCALAR').setArray(new Uint32Array(gi)).setBuffer(buffer));
    for (const s of prim.listSemantics()) {
      const src = prim.getAttribute(s);
      const size = src.getElementSize();
      const plain = s === 'POSITION' || s === 'NORMAL' || s === 'TANGENT';
      const arr = plain ? new Float32Array(from.length * size) : new (src.getArray().constructor)(from.length * size);
      const dst = doc.createAccessor().setType(src.getType()).setNormalized(plain ? false : src.getNormalized()).setArray(arr).setBuffer(buffer);
      from.forEach((i, k) => {
        const e = src.getElement(i, []);
        if (plain) {
          const [x, y, z] = e;
          const w = s === 'POSITION' ? 1 : 0;
          e[0] = m[0] * x + m[4] * y + m[8] * z + w * (m[12] - cx);
          e[1] = m[1] * x + m[5] * y + m[9] * z + w * (m[13] - cy);
          e[2] = m[2] * x + m[6] * y + m[10] * z + w * (m[14] - cz);
        }
        dst.setElement(k, e);
      });
      q.setAttribute(s, dst);
    }
    mesh.addPrimitive(q);
    if (stay.length) prim.setIndices(doc.createAccessor().setType('SCALAR').setArray(new Uint32Array(stay)).setBuffer(buffer));
    else prim.dispose();
  }
  if (moved) {
    if (!had) {
      const rim = doc.createNode('steering_rim').setTranslation(cfg.centre).addChild(doc.createNode('steering_wheel_mesh').setMesh(mesh));
      root.listNodes().find((x) => x.getName() === 'car').addChild(rim);
    }
    await doc.transform(prune({ keepAttributes: true }));
    await io.write(file, doc);
  }
  console.log(`[wheel] ${name}: ${moved} triangles turn with the wheel`);
}
