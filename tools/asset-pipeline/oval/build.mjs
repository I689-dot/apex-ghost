#!/usr/bin/env node
/**
 * The oval: a layout for the website from the user's cartoon oval model (RESOURCES/WEBSITE-ONLY/CIRCUITS/
 * cartoon-race-track-oval.zip; its objects dumped by dump.py). The lap is the outer oval, raced anticlockwise (seen
 * from above) from the painted grid, through the start line at x 8.6; the infield road course stays as run-off
 * asphalt. Writes:
 *
 *  - assets/tracks/oval.json: centreline (5 m), widths and limits (the oval's tarmac, scanned across), gates, sectors,
 *    the grid (the painted boxes), start line, pit lane (the purple lane under the main straight);
 *  - assets/maps/oval/collision.apxc: the model's surfaces (asphalt, kerbs, grass, gravel, sand, walls). A build input
 *    only (cartoon_extract.ts reads it; the website's build drops assets/maps), and git-ignored: it is the purchased
 *    model's geometry, and the repository is public;
 *  - the layout's entries in assets/tracks.json and the game server's packages/shared/src/generated/tracks-race.json.
 *
 * Then `pnpm tsx tools/asset-pipeline/cartoon_extract.ts --track oval` writes its cartoon shape (banking, kerbs,
 * walls, run-offs), and tools/sim/ailap.ts checks the bots on it.
 *
 *   blender -b --factory-startup -P tools/asset-pipeline/oval/dump.py -- <CartoonRaceTrackOval.fbx> <dump.json>
 *   node tools/asset-pipeline/oval/build.mjs <dump.json>
 */
import { mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '../../..');
const PUB = path.join(root, 'apps/client/public');
const ID = 'oval';
const NAME = 'Oval Speedway';
const TURNS = 4;
const tag = '[oval]';

/** The lap's raster (m), the centreline's spacing (m), the gates' spacing and margin past the asphalt (m). */
const CELL_M = 0.25;
const STEP_M = 5;
const GATE_SPACING_M = 35;
const RUNOFF_MARGIN_M = 14;
/** The painted start line (x, m) and the lane's speed limit (km/h). */
const START_X = 8.6;
const PIT_LIMIT_KMH = 60;
/** Fastest plausible lap (ms): about 0.65 of the bots' (ailap: 0:33.5 for the GT3 at 0.97). */
const MIN_LAP_MS = 21_500;

const SURFACES = ['asphalt', 'curb', 'grass', 'gravel', 'sand', 'wall'];
/** Object name → collision surface (the model's names; anything else has none: trees, signs, cones, the footbridge). */
const RULES = [
  [/^(1TARMAC|1PITLANE|1CONCRETE|line_seg|start_line|start_pos_set)/, 'asphalt'],
  [/^kerbs/, 'curb'],
  [/^(0GRASS|1GRASS)/, 'grass'],
  [/^(1GRAVEL|Object)/, 'gravel'],
  [/^sand_outside/, 'sand'],
  [/^(barriers|prop_barrier_pole|wall_|fence|pitwall|garages|garage_|grandstands|paddock|tyre_block|tyres_block)/, 'wall'],
];

const dump = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const r3 = (v) => Math.round(v * 1000) / 1000;

/* ------------------------------------------------------------------------------------------------- collision --- */

const parts = [];
for (const [name, o] of Object.entries(dump)) {
  const rule = RULES.find(([re]) => re.test(name));
  if (!rule || !o.tri.length) continue;
  parts.push({ surface: SURFACES.indexOf(rule[1]), tri: o.tri });
}
const bytes = 12 + parts.reduce((s, p) => s + 12 + p.tri.length * 4 + (p.tri.length / 3) * 4, 0);
const buf = Buffer.alloc(bytes);
buf.write('APXC', 0, 'ascii');
buf.writeUInt32LE(1, 4);
buf.writeUInt32LE(parts.length, 8);
let o = 12;
const lo = [Infinity, Infinity, Infinity];
const hi = [-Infinity, -Infinity, -Infinity];
for (const p of parts) {
  const nv = p.tri.length / 3;
  buf.writeUInt32LE(p.surface, o);
  buf.writeUInt32LE(nv, o + 4);
  buf.writeUInt32LE(nv, o + 8);
  o += 12;
  for (let i = 0; i < p.tri.length; i++) {
    buf.writeFloatLE(p.tri[i], o);
    o += 4;
    lo[i % 3] = Math.min(lo[i % 3], p.tri[i]);
    hi[i % 3] = Math.max(hi[i % 3], p.tri[i]);
  }
  for (let i = 0; i < nv; i++, o += 4) buf.writeUInt32LE(i, o);
}
const mapDir = path.join(PUB, 'assets/maps', ID);
mkdirSync(mapDir, { recursive: true });
writeFileSync(path.join(mapDir, 'collision.apxc'), buf);
console.log(`${tag} collision: ${parts.length} parts, ${(bytes / 1e6).toFixed(1)} MB`);

/* ----------------------------------------------------------------------------------------------- rasters --- */

/** A top-down raster of some objects' triangles: inside, and the top height there. */
function raster(names) {
  const tris = names.flatMap((n) => dump[n]?.tri ?? []);
  let x0 = Infinity;
  let z0 = Infinity;
  let x1 = -Infinity;
  let z1 = -Infinity;
  for (let i = 0; i < tris.length; i += 3) {
    x0 = Math.min(x0, tris[i]);
    x1 = Math.max(x1, tris[i]);
    z0 = Math.min(z0, tris[i + 2]);
    z1 = Math.max(z1, tris[i + 2]);
  }
  x0 -= 2;
  z0 -= 2;
  const nx = Math.ceil((x1 + 2 - x0) / CELL_M);
  const nz = Math.ceil((z1 + 2 - z0) / CELL_M);
  const h = new Float32Array(nx * nz).fill(NaN);
  for (let t = 0; t < tris.length; t += 9) {
    const ax = tris[t],
      ay = tris[t + 1],
      az = tris[t + 2];
    const bx = tris[t + 3],
      by = tris[t + 4],
      bz = tris[t + 5];
    const cx = tris[t + 6],
      cy = tris[t + 7],
      cz = tris[t + 8];
    const den = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz);
    if (Math.abs(den) < 1e-9) continue;
    const i0 = Math.max(0, Math.floor((Math.min(ax, bx, cx) - x0) / CELL_M));
    const i1 = Math.min(nx - 1, Math.ceil((Math.max(ax, bx, cx) - x0) / CELL_M));
    const j0 = Math.max(0, Math.floor((Math.min(az, bz, cz) - z0) / CELL_M));
    const j1 = Math.min(nz - 1, Math.ceil((Math.max(az, bz, cz) - z0) / CELL_M));
    for (let j = j0; j <= j1; j++)
      for (let i = i0; i <= i1; i++) {
        const px = x0 + (i + 0.5) * CELL_M;
        const pz = z0 + (j + 0.5) * CELL_M;
        const u = ((bz - cz) * (px - cx) + (cx - bx) * (pz - cz)) / den;
        const v = ((cz - az) * (px - cx) + (ax - cx) * (pz - cz)) / den;
        const w = 1 - u - v;
        if (u < -1e-6 || v < -1e-6 || w < -1e-6) continue;
        const y = u * ay + v * by + w * cy;
        const k = j * nx + i;
        if (!(h[k] >= y)) h[k] = y;
      }
  }
  const at = (x, z) => {
    const i = Math.floor((x - x0) / CELL_M);
    const j = Math.floor((z - z0) / CELL_M);
    return i < 0 || j < 0 || i >= nx || j >= nz ? NaN : h[j * nx + i];
  };
  return { at, inside: (x, z) => !Number.isNaN(at(x, z)) };
}

/* --------------------------------------------------------------------------------------------------- lap --- */

const oval = raster(['1TARMAC_oval']);
// the oval is star-shaped about its middle: the tarmac's run on each ray out of it, and that run's middle
const C = [0, -160.5];
const rough = [];
const RAYS = 2880;
for (let k = 0; k < RAYS; k++) {
  const a = (k / RAYS) * Math.PI * 2;
  const dx = Math.cos(a);
  const dz = Math.sin(a);
  let best = null;
  let start = -1;
  for (let r = 0; r <= 340; r += CELL_M / 2) {
    const on = oval.inside(C[0] + dx * r, C[1] + dz * r);
    if (on && start < 0) start = r;
    if (!on && start >= 0) {
      if (!best || r - start > best[1] - best[0]) best = [start, r];
      start = -1;
    }
  }
  if (best) rough.push([C[0] + (dx * (best[0] + best[1])) / 2, C[1] + (dz * (best[0] + best[1])) / 2]);
}
// smoothed along the loop (the ray's crossing is slanted on the straights: its middle wobbles a little)
const smooth = rough.map((_, i) => {
  let sx = 0;
  let sz = 0;
  const R = 12;
  for (let k = -R; k <= R; k++) {
    const p = rough[(i + k + rough.length) % rough.length];
    sx += p[0];
    sz += p[1];
  }
  return [sx / (2 * R + 1), sz / (2 * R + 1)];
});
// race direction: +x along the main straight (the bottom one, z near -28): anticlockwise seen from above
let loop = smooth;
{
  let bi = 0;
  for (let i = 0; i < loop.length; i++) if (Math.hypot(loop[i][0], loop[i][1] + 28) < Math.hypot(loop[bi][0], loop[bi][1] + 28)) bi = i;
  const nx = loop[(bi + 1) % loop.length][0] - loop[bi][0];
  if (nx < 0) loop = loop.slice().reverse();
}
// start at the painted line: the crossing of x = START_X on the main straight
let s0 = 0;
for (let i = 0; i < loop.length; i++) {
  const a = loop[i];
  const b = loop[(i + 1) % loop.length];
  if (a[1] > -80 && a[0] <= START_X && b[0] > START_X) s0 = i + 1;
}
loop = loop.slice(s0).concat(loop.slice(0, s0));
loop.unshift([START_X, loop[0][1] + ((loop[loop.length - 1][1] - loop[0][1]) * (loop[0][0] - START_X)) / (loop[0][0] - loop[loop.length - 1][0])]);
// resampled every STEP_M
const segLen = loop.map((p, i) => Math.hypot(loop[(i + 1) % loop.length][0] - p[0], loop[(i + 1) % loop.length][1] - p[1]));
const total = segLen.reduce((a, b) => a + b, 0);
const n = Math.round(total / STEP_M);
const pts = [];
{
  let i = 0;
  let acc = 0;
  for (let k = 0; k < n; k++) {
    const want = (k / n) * total;
    while (acc + segLen[i] < want) acc += segLen[i++];
    const f = (want - acc) / segLen[i];
    const a = loop[i];
    const b = loop[(i + 1) % loop.length];
    pts.push([a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f]);
  }
}
const dir = pts.map((p, i) => {
  const a = pts[(i - 1 + n) % n];
  const b = pts[(i + 1) % n];
  const l = Math.hypot(b[0] - a[0], b[1] - a[1]);
  return [(b[0] - a[0]) / l, (b[1] - a[1]) / l];
});
/** How far the tarmac reaches from point i along a side vector. */
const reach = (i, sx, sz) => {
  let r = 0;
  while (r < 30 && oval.inside(pts[i][0] + sx * (r + 0.1), pts[i][1] + sz * (r + 0.1))) r += 0.1;
  return r;
};
const median = (a, R) =>
  a.map((_, i) => {
    const w = [];
    for (let k = -R; k <= R; k++) w.push(a[(i + k + a.length) % a.length]);
    return w.sort((x, y) => x - y)[R];
  });
// the left side (gateSide in packages/shared: [d.z, 0, -d.x]); the junctions with the infield roads are other
// objects, so the oval's own tarmac has a clean edge; the median takes out a stray cell
const widthL = median(
  pts.map((_, i) => reach(i, dir[i][1], -dir[i][0])),
  4,
).map(r3);
const widthR = median(
  pts.map((_, i) => reach(i, -dir[i][1], dir[i][0])),
  4,
).map(r3);
const ys = pts.map((p) => oval.at(p[0], p[1]));
for (let i = 0; i < n; i++) if (Number.isNaN(ys[i])) ys[i] = ys[(i - 1 + n) % n] ?? 0;
const centerline = pts.flatMap((p, i) => [r3(p[0]), r3(ys[i]), r3(p[1])]);
const cumS = [0];
for (let i = 1; i < n; i++) cumS.push(cumS[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], ys[i] - ys[i - 1], pts[i][1] - pts[i - 1][1]));
const length = cumS[n - 1] + Math.hypot(pts[0][0] - pts[n - 1][0], ys[0] - ys[n - 1], pts[0][1] - pts[n - 1][1]);
// the edge lines are painted at the tarmac's edge
const limitL = widthL.map((w) => r3(w + 0.3));
const limitR = widthR.map((w) => r3(w + 0.3));

/* ------------------------------------------------------------------------------------------- gates, grid --- */

const pointAt = (s) => {
  let i = 0;
  while (i < n - 1 && cumS[i + 1] <= s) i++;
  const j = (i + 1) % n;
  const seg = (j === 0 ? length : cumS[j]) - cumS[i];
  const f = seg > 0 ? (s - cumS[i]) / seg : 0;
  return { i, p: [pts[i][0] + (pts[j][0] - pts[i][0]) * f, ys[i] + (ys[j] - ys[i]) * f, pts[i][1] + (pts[j][1] - pts[i][1]) * f], d: dir[i] };
};
const gates = [];
for (let s = 0; s < length - GATE_SPACING_M / 2; s += GATE_SPACING_M) {
  const g = pointAt(s);
  gates.push({ s, p: g.p.map(r3), d: [r3(g.d[0]), 0, r3(g.d[1])], hw: r3(Math.max(widthL[g.i], widthR[g.i]) + RUNOFF_MARGIN_M) });
}
const sectorGates = [Math.round(gates.length / 3), Math.round((2 * gates.length) / 3)];

// the painted grid boxes: the start_pos triangles grouped into boxes, the front one first
const marks = [];
const st = dump.start_pos_set_01?.tri ?? [];
for (let t = 0; t < st.length; t += 9) {
  const cx = (st[t] + st[t + 3] + st[t + 6]) / 3;
  const cz = (st[t + 2] + st[t + 5] + st[t + 8]) / 3;
  let m = marks.find((q) => Math.hypot(q.x / q.k - cx, q.z / q.k - cz) < 2);
  if (!m) marks.push((m = { x: 0, z: 0, k: 0 }));
  m.x += cx;
  m.z += cz;
  m.k++;
}
const boxes = marks.map((m) => [m.x / m.k, m.z / m.k]).sort((a, b) => b[0] - a[0]);
const grid = boxes.slice(0, 12).map(([x, z]) => {
  let bi = 0;
  for (let i = 0; i < n; i++) if (Math.hypot(pts[i][0] - x, pts[i][1] - z) < Math.hypot(pts[bi][0] - x, pts[bi][1] - z)) bi = i;
  return { p: [r3(x), r3(oval.at(x, z) || ys[bi]), r3(z)], yaw: r3(Math.atan2(dir[bi][0], dir[bi][1])) };
});
console.log(`${tag} grid: ${boxes.length} painted boxes, ${grid.length} slots, pole at x ${grid[0]?.p[0]}`);
const d0 = [r3(dir[0][0]), 0, r3(dir[0][1])];

/* ----------------------------------------------------------------------------------------------- pit lane --- */

const pitR = raster(['1PITLANE']);
const pitTris = dump['1PITLANE'].tri;
const pitX = [Infinity, -Infinity];
for (let i = 0; i < pitTris.length; i += 3) {
  pitX[0] = Math.min(pitX[0], pitTris[i]);
  pitX[1] = Math.max(pitX[1], pitTris[i]);
}
const lane = [];
for (let x = pitX[0] + 1.5; x <= pitX[1] - 1.5; x += 2.5) {
  let zmin = Infinity;
  let zmax = -Infinity;
  for (let z = -60; z <= 20; z += CELL_M) if (pitR.inside(x, z)) [zmin, zmax] = [Math.min(zmin, z), Math.max(zmax, z)];
  if (zmin <= zmax) lane.push([r3(x), r3(pitR.at(x, (zmin + zmax) / 2) || 0), r3((zmin + zmax) / 2)]);
}
const nearestS = (x, z) => {
  let bi = 0;
  for (let i = 0; i < n; i++) if (Math.hypot(pts[i][0] - x, pts[i][1] - z) < Math.hypot(pts[bi][0] - x, pts[bi][1] - z)) bi = i;
  return cumS[bi];
};
let laneLen = 0;
for (let i = 1; i < lane.length; i++) laneLen += Math.hypot(lane[i][0] - lane[i - 1][0], lane[i][2] - lane[i - 1][2]);
// the garages (garages002) stand behind the lane from x -70 to 58
const boxFrom = lane.findIndex((p) => p[0] >= -70);
const boxTo = lane.findLastIndex((p) => p[0] <= 58);
const pitLane = {
  points: lane,
  length: r3(laneLen),
  entryS: r3(nearestS(lane[0][0], lane[0][2])),
  exitS: r3(nearestS(lane[lane.length - 1][0], lane[lane.length - 1][2])),
  boxFrom,
  boxTo,
  speedLimitKmh: PIT_LIMIT_KMH,
};

/* ------------------------------------------------------------------------------------------------- write --- */

const ver = (f) => `?v=${Math.round(statSync(f).mtimeMs).toString(36)}`;
const track = {
  version: 1,
  id: ID,
  name: NAME,
  length: r3(length),
  centerline,
  cumS: cumS.map(r3),
  widthL,
  widthR,
  gates,
  sectorGates,
  firstGate: 0,
  minLapMs: MIN_LAP_MS,
  grid,
  startLine: { p: pointAt(0).p.map(r3), d: d0, hw: 8 },
  finishLine: { p: pointAt(0).p.map(r3), d: d0, hw: r3(Math.max(widthL[0], widthR[0])) },
  bounds: { min: lo.map((v) => r3(v - 50)), max: hi.map((v) => r3(v + 50)) },
  lights: [],
  pitLane,
  limitL,
  limitR,
  chunks: [],
  files: {},
  collision: { file: `assets/maps/${ID}/collision.apxc${ver(path.join(mapDir, 'collision.apxc'))}`, surfaces: SURFACES },
};
const trackFile = path.join(PUB, `assets/tracks/${ID}.json`);
writeFileSync(trackFile, JSON.stringify(track));
console.log(
  `${tag} ${path.relative(root, trackFile)}: ${length.toFixed(1)} m, ${n} points, ${gates.length} gates, pit lane ${laneLen.toFixed(0)} m (${pitLane.entryS} → ${pitLane.exitS})`,
);

const idxFile = path.join(PUB, 'assets/tracks.json');
const idx = JSON.parse(readFileSync(idxFile, 'utf8'));
const entry = { id: ID, name: NAME, length: r3(length), turns: TURNS, file: `assets/tracks/${ID}.json${ver(trackFile)}`, default: false, map: ID };
idx.tracks = idx.tracks.filter((t) => t.id !== ID).concat([entry]);
writeFileSync(idxFile, JSON.stringify(idx));

const raceFile = path.join(root, 'packages/shared/src/generated/tracks-race.json');
const race = JSON.parse(readFileSync(raceFile, 'utf8'));
race[ID] = {
  id: ID,
  name: NAME,
  length: track.length,
  centerline,
  cumS: track.cumS,
  gates,
  sectorGates,
  firstGate: 0,
  minLapMs: MIN_LAP_MS,
  pitExitS: pitLane.exitS,
  pitEntryS: pitLane.entryS,
  pitLaneM: pitLane.length,
};
writeFileSync(raceFile, JSON.stringify(race));
console.log(`${tag} added to assets/tracks.json and the server's tracks-race.json`);
