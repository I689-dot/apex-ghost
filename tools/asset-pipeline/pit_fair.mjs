#!/usr/bin/env node
/**
 * Spa's pit lane laid evenly beside the lap (the website's layout file). Traced from the map it wandered between 18
 * and 22 m from the start straight, and its exit road ran over the lap's own asphalt for 100 m after La Source (9.5 m
 * from the centreline, the asphalt's edge 7.5 m, the lane's half width 3.6 m). Each stretch below gets one distance
 * from the centreline, blended into the traced lane at its ends; the points are then eased and put every 2.5 m again.
 *
 *   node tools/asset-pipeline/pit_fair.mjs        then: pnpm tsx tools/asset-pipeline/cartoon_extract.ts --track spa
 */
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const PUB = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../apps/client/public/assets');
const file = path.join(PUB, 'tracks/spa.json');
const td = JSON.parse(readFileSync(file, 'utf8'));
const pl = td.pitLane;
/** Stretches: first and last traced point, the distance from the centreline (m). */
const STRETCHES = [
  { from: 84, to: 222, d: 21.8 },
  { from: 262, to: 462, d: 14 },
];
const BLEND = 14;
const STEP_M = 2.5;

const cl = td.centerline;
const n = cl.length / 3;
/** The nearest point of the centreline's segments, and the unit vector from it to (x, z). */
const foot = (x, z) => {
  let best = Infinity;
  let r = null;
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    const [ax, az] = [cl[i * 3], cl[i * 3 + 2]];
    const [dx, dz] = [cl[j * 3] - ax, cl[j * 3 + 2] - az];
    const t = Math.max(0, Math.min(1, ((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz)));
    const [fx, fz] = [ax + dx * t, az + dz * t];
    const d = Math.hypot(x - fx, z - fz);
    if (d < best) [best, r] = [d, { x: fx, z: fz, nx: (x - fx) / d, nz: (z - fz) / d }];
  }
  return r;
};
let pts = pl.points.map((p) => [...p]);
const box = [pts[pl.boxFrom], pts[pl.boxTo], pts[pl.outIndex ?? pts.length - 1]];
pts = pts.map((p, k) => {
  let [x, z] = [p[0], p[2]];
  for (const s of STRETCHES) {
    const w = Math.min(1, Math.max(0, Math.min(k - s.from, s.to - k) / BLEND + 1));
    if (w <= 0) continue;
    const f = foot(p[0], p[2]);
    const e = w * w * (3 - 2 * w);
    x += (f.x + f.nx * s.d - x) * e;
    z += (f.z + f.nz * s.d - z) * e;
  }
  return [x, p[1], z];
});
for (let pass = 0; pass < 8; pass++)
  pts = pts.map((p, k) => (k === 0 || k === pts.length - 1 ? p : [0, 1, 2].map((c) => (pts[k - 1][c] + 2 * p[c] + pts[k + 1][c]) / 4)));
const cum = [0];
for (let k = 1; k < pts.length; k++) cum.push(cum[k - 1] + Math.hypot(pts[k][0] - pts[k - 1][0], pts[k][2] - pts[k - 1][2]));
const L = cum[cum.length - 1];
const m = Math.round(L / STEP_M);
const out = [];
for (let k = 0, i = 0; k <= m; k++) {
  const s = (k / m) * L;
  while (i < pts.length - 2 && cum[i + 1] < s) i++;
  const f = (s - cum[i]) / (cum[i + 1] - cum[i] || 1);
  out.push([0, 1, 2].map((c) => Math.round((pts[i][c] + (pts[i + 1][c] - pts[i][c]) * f) * 1000) / 1000));
}
const near = (p) => out.reduce((b, q, k) => (Math.hypot(q[0] - p[0], q[2] - p[2]) < Math.hypot(out[b][0] - p[0], out[b][2] - p[2]) ? k : b), 0);
[pl.boxFrom, pl.boxTo] = [near(box[0]), near(box[1])];
if (pl.outIndex !== undefined) pl.outIndex = near(box[2]);
pl.points = out;
pl.length = Math.round(L * 10) / 10;
writeFileSync(file, JSON.stringify(td));
const idx = path.join(PUB, 'tracks.json');
const list = JSON.parse(readFileSync(idx, 'utf8'));
list.tracks.find((t) => t.id === 'spa').file = `assets/tracks/spa.json?v=${Date.now().toString(36)}`;
writeFileSync(idx, JSON.stringify(list));
console.log(`spa pit lane: ${out.length} points, ${pl.length} m, boxes ${pl.boxFrom}-${pl.boxTo}, out ${pl.outIndex}`);
