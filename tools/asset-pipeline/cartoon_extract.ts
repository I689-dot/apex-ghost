/**
 * The shape of a realistic map, for its cartoon circuit on the website (apps/client/src/game/cartoonData.ts):
 * probes the map's collision with rays (the lap's asphalt, camber, kerbs and walls at every centreline point; the
 * surface and height of the ground around the roads) and reads its scenery models (buildings and structures, as
 * boxes). Writes apps/client/public/assets/cartoon/<layout>.json. Needs the realistic map files (in the repository,
 * left out of the website build).
 *
 *   pnpm tsx tools/asset-pipeline/cartoon_extract.ts [--track spa]        (default: every layout)
 */
import RAPIER from '@dimforge/rapier3d-compat';
import { NodeIO, type Node } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { MeshoptDecoder } from 'meshoptimizer';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import type { Surface, TrackData } from '../../packages/shared/src/index.ts';
import {
  CARTOON_DATA_VERSION,
  GROUND,
  GROUND_GRID,
  encodeHeights,
  groundGrid,
  toBase64,
  type CartoonDataFile,
} from '../../apps/client/src/game/cartoonData.ts';
import { PUB, assetPath, collisionParts, loadTrack, trackArg } from '../sim/trackfile.mjs';

/** How far the lap is probed sideways (m), in steps of (m); walls are looked for up to (m). */
const SCAN_M = 40;
const SCAN_STEP_M = 0.25;
const WALL_REACH_M = 60;
/** Buildings: grid cell (m), least height over the ground (m), least footprint (cells) and width (m). */
const BOX_CELL_M = 2;
const BOX_MIN_H_M = 2.5;
const BOX_MIN_CELLS = 5;
const BOX_MIN_W_M = 2.5;
/** The fine grid's reach (m) where a layout needs more than GROUND_GRID's: the oval's infield road course lies up to
 *  140 m inside its lap. */
const FINE_REACH_M: Record<string, number> = { oval: 150 };

const CODE: Record<Surface, number> = {
  asphalt: GROUND.asphalt,
  curb: GROUND.curb,
  grass: GROUND.grass,
  gravel: GROUND.gravel,
  sand: GROUND.sand,
  wall: GROUND.none,
};

await RAPIER.init();
await MeshoptDecoder.ready;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({ 'meshopt.decoder': MeshoptDecoder });

const only = trackArg(process.argv);
const ids = only ? [only] : (JSON.parse(readFileSync(path.join(PUB, 'assets/tracks.json'), 'utf8')).tracks as { id: string }[]).map((t) => t.id);
const outDir = path.join(PUB, 'assets/cartoon');
mkdirSync(outDir, { recursive: true });

for (const id of ids) {
  const t0 = performance.now();
  const { track, collision } = loadTrack(id) as { track: TrackData; collision: Buffer };
  const ground = new RAPIER.World({ x: 0, y: 0, z: 0 });
  const walls = new RAPIER.World({ x: 0, y: 0, z: 0 });
  const surfOf = new Map<number, Surface>();
  const files = [collision, ...(track.collision.extra ?? []).map((f) => readFileSync(assetPath(f)))];
  for (const buf of files)
    for (const part of collisionParts(buf)) {
      const surface = track.collision.surfaces[part.surface];
      // (handles count from 0 in each world: only the ground's are looked up)
      if (surface === 'wall') walls.createCollider(RAPIER.ColliderDesc.trimesh(part.pos, part.idx));
      else surfOf.set(ground.createCollider(RAPIER.ColliderDesc.trimesh(part.pos, part.idx)).handle, surface);
    }
  ground.updateSceneQueries();
  walls.updateSceneQueries();
  // the far terrain (render only in the realistic map) for the coarse grid where the collision ends
  const terrain = new RAPIER.World({ x: 0, y: 0, z: 0 });
  const terrainFiles = [...new Set(track.chunks.filter((c) => c.kind === 'terrain').map((c) => c.file))];
  for (const f of terrainFiles) for (const m of await meshes(f, null)) terrain.createCollider(RAPIER.ColliderDesc.trimesh(m.pos, m.idx));
  terrain.updateSceneQueries();

  const ray = new RAPIER.Ray({ x: 0, y: 0, z: 0 }, { x: 0, y: -1, z: 0 });
  /** The top surface under (x, z) from above `y`: [height, surface] or null. */
  const down = (world: RAPIER.World, x: number, y: number, z: number, reach: number): [number, Surface] | null => {
    ray.origin = { x, y, z };
    ray.dir = { x: 0, y: -1, z: 0 };
    const h = world.castRay(ray, reach, true);
    return h ? [y - h.timeOfImpact, world === ground ? (surfOf.get(h.collider.handle) ?? 'grass') : 'grass'] : null;
  };

  /* ------------------------------------------------------------------------------------------ the lap --- */
  const cl = track.centerline;
  const n = cl.length / 3;
  const lap = { y: [] as number[], asphL: [] as number[], asphR: [] as number[], camL: [] as number[], camR: [] as number[] };
  const kerbL: number[][] = [];
  const kerbR: number[][] = [];
  const wallL: number[] = [];
  const wallR: number[] = [];
  const cm = (v: number) => Math.round(v * 100);
  for (let i = 0; i < n; i++) {
    const a = (i - 1 + n) % n;
    const b = (i + 1) % n;
    const tl = Math.hypot(cl[b * 3] - cl[a * 3], cl[b * 3 + 2] - cl[a * 3 + 2]) || 1;
    const tx = (cl[b * 3] - cl[a * 3]) / tl;
    const tz = (cl[b * 3 + 2] - cl[a * 3 + 2]) / tl;
    const [x, y, z] = [cl[i * 3], cl[i * 3 + 1], cl[i * 3 + 2]];
    const centre = down(ground, x, y + 4, z, 12);
    const yc = centre ? centre[0] : y;
    lap.y.push(cm(yc));
    for (const side of [1, -1]) {
      const nx = tz * side;
      const nz = -tx * side;
      const limit = side > 0 ? (track.limitL ?? track.widthL)[i] : (track.limitR ?? track.widthR)[i];
      // asphalt (kerbs included) from the middle out, until two samples in a row are something else
      let extent = 0;
      let miss = 0;
      let kFrom = 0;
      let kTo = 0;
      let edgeH = yc;
      for (let o = SCAN_STEP_M; o <= SCAN_M; o += SCAN_STEP_M) {
        const hit = down(ground, x + nx * o, yc + 3, z + nz * o, 8);
        const paved = hit && (hit[1] === 'asphalt' || hit[1] === 'curb');
        if (hit && hit[1] === 'curb' && o > limit - 2 && o < limit + 4) {
          if (!kFrom) kFrom = o;
          kTo = o;
        }
        // the road's own edge height: paved samples only (on narrow stretches the line lies past the asphalt, and
        // the verge's drop read as a 22 % camber on the Nordschleife)
        if (paved && o <= limit) edgeH = (hit as [number, Surface])[0];
        if (paved) {
          extent = o;
          miss = 0;
        } else if (++miss >= 2) break;
      }
      ray.origin = { x, y: yc + 0.6, z };
      ray.dir = { x: nx, y: 0, z: nz };
      const w = walls.castRay(ray, WALL_REACH_M, true);
      (side > 0 ? lap.asphL : lap.asphR).push(cm(extent));
      (side > 0 ? lap.camL : lap.camR).push(cm(edgeH - yc));
      (side > 0 ? kerbL : kerbR).push(kTo - kFrom >= 0.5 ? [cm(kFrom), cm(kTo + SCAN_STEP_M)] : [0, 0]);
      (side > 0 ? wallL : wallR).push(w ? cm(w.timeOfImpact) : 0);
    }
  }

  /* ----------------------------------------------------------------------------------- the ground grids --- */
  const yNear = nearestHeight(track);
  const fineReach = FINE_REACH_M[id];
  const fineG = groundGrid(track, GROUND_GRID.fine.cell, fineReach ?? GROUND_GRID.fine.reach);
  const fineType = new Uint8Array(fineG.cells.length);
  const fineH = new Float64Array(fineG.cells.length).fill(NaN);
  fineG.cells.forEach((v, k) => {
    const x = fineG.x0 + ((v % fineG.nx) + 0.5) * fineG.cell;
    const z = fineG.z0 + (Math.floor(v / fineG.nx) + 0.5) * fineG.cell;
    const hit = down(ground, x, yNear(x, z) + 40, z, 140);
    if (hit) {
      fineH[k] = hit[0];
      fineType[k] = CODE[hit[1]];
    }
  });
  const coarseG = groundGrid(track, GROUND_GRID.coarse.cell, GROUND_GRID.coarse.reach);
  const coarseH = new Float64Array(coarseG.cells.length).fill(NaN);
  coarseG.cells.forEach((v, k) => {
    const x = coarseG.x0 + ((v % coarseG.nx) + 0.5) * coarseG.cell;
    const z = coarseG.z0 + (Math.floor(v / coarseG.nx) + 0.5) * coarseG.cell;
    const top = yNear(x, z) + 120;
    const hit = down(ground, x, top, z, 400) ?? down(terrain, x, top, z, 400);
    if (hit) coarseH[k] = hit[0];
  });
  const lowest = (h: Float64Array) => {
    let m = Infinity;
    for (const v of h) if (v < m) m = v;
    return Math.floor((Number.isFinite(m) ? m : 0) - 1);
  };
  const fineBase = lowest(fineH);
  const coarseBase = lowest(coarseH);

  /* --------------------------------------------------------------------------------------- buildings --- */
  const boxes = await buildingBoxes(track, coarseG, (x, z) => down(ground, x, yNear(x, z) + 60, z, 200));

  const file: CartoonDataFile = {
    v: CARTOON_DATA_VERSION,
    id: track.id,
    n,
    lap: { ...lap, kerbL, kerbR, wallL, wallR },
    fine: { base: fineBase, type: toBase64(fineType), h: encodeHeights(fineH, fineBase), ...(fineReach ? { reach: fineReach } : {}) },
    coarse: { base: coarseBase, h: encodeHeights(coarseH, coarseBase) },
    boxes,
  };
  const out = path.join(outDir, `${track.id}.json`);
  const json = JSON.stringify(file);
  writeFileSync(out, json);
  const types = [0, 0, 0, 0, 0, 0];
  for (const c of fineType) types[c]++;
  console.log(
    `${track.id}: ${(json.length / 1024).toFixed(0)} KB in ${((performance.now() - t0) / 1000).toFixed(1)} s; fine ${fineG.cells.length} cells (asphalt ${types[2]}, kerb ${types[3]}, gravel ${types[4]}, sand ${types[5]}, grass ${types[1]}, none ${types[0]}), coarse ${coarseG.cells.length}, ${boxes.length} boxes`,
  );
}

/* --------------------------------------------------------------------------------------------- helpers --- */

/** Height of the nearest centreline point (a ray's starting height). */
function nearestHeight(td: TrackData): (x: number, z: number) => number {
  const cl = td.centerline;
  const pts: number[] = [];
  for (let i = 0; i < cl.length; i += 3) pts.push(cl[i], cl[i + 1], cl[i + 2]);
  for (const p of td.pitLane?.points ?? []) pts.push(p[0], p[1], p[2]);
  const CELL = 50;
  const cells = new Map<string, number[]>();
  for (let i = 0; i < pts.length; i += 3) {
    const k = `${Math.floor(pts[i] / CELL)},${Math.floor(pts[i + 2] / CELL)}`;
    (cells.get(k) ?? cells.set(k, []).get(k))?.push(i);
  }
  return (x, z) => {
    let best = Infinity;
    let y = 0;
    for (let r = 1; r <= 8 && best === Infinity; r *= 2)
      for (let dx = -r; dx <= r; dx++)
        for (let dz = -r; dz <= r; dz++)
          for (const i of cells.get(`${Math.floor(x / CELL) + dx},${Math.floor(z / CELL) + dz}`) ?? []) {
            const d = (pts[i] - x) ** 2 + (pts[i + 2] - z) ** 2;
            if (d < best) {
              best = d;
              y = pts[i + 1];
            }
          }
    return y;
  };
}

/** A GLB's triangles in world space; `nodes`: only those under these chunk nodes (null: all). */
async function meshes(file: string, nodes: Set<string> | null): Promise<{ pos: Float32Array; idx: Uint32Array }[]> {
  const doc = await io.read(assetPath(file));
  const out: { pos: Float32Array; idx: Uint32Array }[] = [];
  const v = [0, 0, 0];
  const under = (node: Node): boolean => {
    if (!nodes) return true;
    for (let p: Node | null = node; p; p = p.getParentNode()) if (nodes.has(p.getName())) return true;
    return false;
  };
  for (const node of doc.getRoot().listNodes()) {
    const mesh = node.getMesh();
    if (!mesh || !under(node)) continue;
    const m = node.getWorldMatrix();
    for (const prim of mesh.listPrimitives()) {
      const acc = prim.getAttribute('POSITION');
      if (!acc) continue;
      const pos = new Float32Array(acc.getCount() * 3);
      for (let i = 0; i < acc.getCount(); i++) {
        acc.getElement(i, v);
        pos[i * 3] = m[0] * v[0] + m[4] * v[1] + m[8] * v[2] + m[12];
        pos[i * 3 + 1] = m[1] * v[0] + m[5] * v[1] + m[9] * v[2] + m[13];
        pos[i * 3 + 2] = m[2] * v[0] + m[6] * v[1] + m[10] * v[2] + m[14];
      }
      const ia = prim.getIndices();
      const idx = ia ? Uint32Array.from(ia.getArray() as ArrayLike<number>) : Uint32Array.from({ length: acc.getCount() }, (_, i) => i);
      out.push({ pos, idx });
    }
  }
  return out;
}

/**
 * The map's buildings and structures as boxes: its scenery (and track) models' triangles laid on a 2 m grid (the
 * top of each cell), the cells standing BOX_MIN_H_M over the ground grouped, each group a box along its main axis
 * (split while it fills its box badly: an L of stands). Over the lap or the pit lane a group is a structure across
 * the road (a bridge, a gantry): an overhead box, from the underside up.
 */
async function buildingBoxes(
  td: TrackData,
  area: { x0: number; z0: number; nx: number; nz: number; cell: number },
  ground: (x: number, z: number) => [number, Surface] | null,
): Promise<number[][]> {
  const c = BOX_CELL_M;
  const x0 = area.x0;
  const z0 = area.z0;
  const nx = Math.ceil((area.nx * area.cell) / c);
  const nz = Math.ceil((area.nz * area.cell) / c);
  const top = new Float32Array(nx * nz).fill(-Infinity);
  const under = new Float32Array(nx * nz).fill(Infinity);
  const byFile = new Map<string, Set<string>>();
  for (const ch of td.chunks)
    if (ch.kind === 'scenery' || ch.kind === 'track') (byFile.get(ch.file) ?? byFile.set(ch.file, new Set()).get(ch.file))?.add(ch.node);
  for (const [file, nodes] of byFile)
    for (const { pos, idx } of await meshes(file, nodes))
      for (let t = 0; t < idx.length; t += 3) {
        const a = idx[t] * 3;
        const b = idx[t + 1] * 3;
        const d = idx[t + 2] * 3;
        const ax = pos[a];
        const az = pos[a + 2];
        const bx = pos[b];
        const bz = pos[b + 2];
        const dx = pos[d];
        const dz = pos[d + 2];
        const den = (bz - dz) * (ax - dx) + (dx - bx) * (az - dz);
        if (Math.abs(den) < 1e-6) continue;
        const i0 = Math.max(0, Math.floor((Math.min(ax, bx, dx) - x0) / c));
        const i1 = Math.min(nx - 1, Math.floor((Math.max(ax, bx, dx) - x0) / c));
        const j0 = Math.max(0, Math.floor((Math.min(az, bz, dz) - z0) / c));
        const j1 = Math.min(nz - 1, Math.floor((Math.max(az, bz, dz) - z0) / c));
        for (let j = j0; j <= j1; j++)
          for (let i = i0; i <= i1; i++) {
            const px = x0 + (i + 0.5) * c;
            const pz = z0 + (j + 0.5) * c;
            const l1 = ((bz - dz) * (px - dx) + (dx - bx) * (pz - dz)) / den;
            const l2 = ((dz - az) * (px - dx) + (ax - dx) * (pz - dz)) / den;
            const l3 = 1 - l1 - l2;
            if (l1 < 0 || l2 < 0 || l3 < 0) continue;
            const y = l1 * pos[a + 1] + l2 * pos[b + 1] + l3 * pos[d + 1];
            const v = j * nx + i;
            if (y > top[v]) top[v] = y;
            if (y < under[v]) under[v] = y;
          }
      }
  // which cells stand tall, and which of those are over a road (overhead)
  const gy = new Float32Array(nx * nz).fill(NaN);
  const tall = new Uint8Array(nx * nz);
  const roads = roadCells(td, x0, z0, c, nx, nz);
  for (let v = 0; v < top.length; v++) {
    if (top[v] === -Infinity) continue;
    const g = ground(x0 + ((v % nx) + 0.5) * c, z0 + (Math.floor(v / nx) + 0.5) * c);
    if (!g) continue;
    gy[v] = g[0];
    if (top[v] - g[0] >= BOX_MIN_H_M) tall[v] = roads[v] ? 2 : 1;
  }
  const boxes: number[][] = [];
  const seen = new Uint8Array(nx * nz);
  for (let v = 0; v < tall.length; v++) {
    if (!tall[v] || seen[v]) continue;
    const kind = tall[v];
    const group: number[] = [];
    const stack = [v];
    seen[v] = 1;
    while (stack.length) {
      const u = stack.pop() as number;
      group.push(u);
      const ux = u % nx;
      const uz = Math.floor(u / nx);
      for (let dz = -1; dz <= 1; dz++)
        for (let dx = -1; dx <= 1; dx++) {
          const x = ux + dx;
          const z = uz + dz;
          if (x < 0 || z < 0 || x >= nx || z >= nz) continue;
          const w = z * nx + x;
          if (!seen[w] && tall[w] === kind) {
            seen[w] = 1;
            stack.push(w);
          }
        }
    }
    for (const part of splitGroup(group, nx, c)) {
      if (part.length < (kind === 2 ? 2 : BOX_MIN_CELLS)) continue;
      const b = boxOf(part, nx, c, x0, z0);
      if (kind === 1 && b.wid < BOX_MIN_W_M) continue;
      const tops = part.map((u) => top[u]).sort((p, q) => p - q);
      const grounds = part.map((u) => gy[u]).sort((p, q) => p - q);
      const unders = part.map((u) => under[u]).sort((p, q) => p - q);
      const y1 = tops[Math.floor(tops.length * 0.85)];
      const y0 = kind === 2 ? unders[Math.floor(unders.length * 0.1)] : grounds[0] - 0.3;
      if (kind === 2 && y0 - grounds[Math.floor(grounds.length / 2)] < 4) continue; // not clear of the road: not a bridge
      const r1 = (x: number) => Math.round(x * 10) / 10;
      boxes.push([r1(b.x), r1(b.z), Math.round(b.yaw * 100) / 100, r1(b.len), r1(b.wid), r1(y0), r1(Math.max(y1, y0 + 1)), kind === 2 ? 1 : 0]);
    }
  }
  return boxes;
}

/** Cells on the lap's asphalt or the pit lane (a structure there spans the road). */
function roadCells(td: TrackData, x0: number, z0: number, c: number, nx: number, nz: number): Uint8Array {
  const out = new Uint8Array(nx * nz);
  const mark = (x: number, z: number, r: number) => {
    const k = Math.ceil(r / c);
    const cx = Math.floor((x - x0) / c);
    const cz = Math.floor((z - z0) / c);
    for (let dz = -k; dz <= k; dz++)
      for (let dx = -k; dx <= k; dx++) {
        const i = cx + dx;
        const j = cz + dz;
        if (i < 0 || j < 0 || i >= nx || j >= nz) continue;
        if ((x0 + (i + 0.5) * c - x) ** 2 + (z0 + (j + 0.5) * c - z) ** 2 <= r * r) out[j * nx + i] = 1;
      }
  };
  const cl = td.centerline;
  for (let i = 0; i < cl.length / 3; i++) mark(cl[i * 3], cl[i * 3 + 2], Math.max(td.widthL[i], td.widthR[i]));
  for (const p of td.pitLane?.points ?? []) mark(p[0], p[2], 4);
  return out;
}

/** A group's box along its main axis (the cells' principal direction). */
function boxOf(cells: number[], nx: number, c: number, x0: number, z0: number): { x: number; z: number; yaw: number; len: number; wid: number } {
  let mx = 0;
  let mz = 0;
  for (const u of cells) {
    mx += x0 + ((u % nx) + 0.5) * c;
    mz += z0 + (Math.floor(u / nx) + 0.5) * c;
  }
  mx /= cells.length;
  mz /= cells.length;
  let sxx = 0;
  let szz = 0;
  let sxz = 0;
  for (const u of cells) {
    const dx = x0 + ((u % nx) + 0.5) * c - mx;
    const dz = z0 + (Math.floor(u / nx) + 0.5) * c - mz;
    sxx += dx * dx;
    szz += dz * dz;
    sxz += dx * dz;
  }
  const ang = 0.5 * Math.atan2(2 * sxz, sxx - szz); // main axis angle from +x
  const ax = Math.cos(ang);
  const az = Math.sin(ang);
  let a0 = Infinity;
  let a1 = -Infinity;
  let b0 = Infinity;
  let b1 = -Infinity;
  for (const u of cells) {
    const dx = x0 + ((u % nx) + 0.5) * c - mx;
    const dz = z0 + (Math.floor(u / nx) + 0.5) * c - mz;
    const p = dx * ax + dz * az;
    const q = -dx * az + dz * ax;
    a0 = Math.min(a0, p);
    a1 = Math.max(a1, p);
    b0 = Math.min(b0, q);
    b1 = Math.max(b1, q);
  }
  const pm = (a0 + a1) / 2;
  const qm = (b0 + b1) / 2;
  return { x: mx + ax * pm - az * qm, z: mz + az * pm + ax * qm, yaw: Math.atan2(ax, az), len: a1 - a0 + c, wid: b1 - b0 + c };
}

/** Split a group across its main axis while it fills its box badly (an L or a U of buildings). */
function splitGroup(cells: number[], nx: number, c: number): number[][] {
  if (cells.length < 24) return [cells];
  const b = boxOf(cells, nx, c, 0, 0);
  if (cells.length / ((b.len * b.wid) / (c * c)) > 0.6) return [cells];
  const ax = Math.sin(b.yaw);
  const az = Math.cos(b.yaw);
  const proj = cells.map((u) => ((u % nx) + 0.5) * c * ax + (Math.floor(u / nx) + 0.5) * c * az);
  const mid = [...proj].sort((p, q) => p - q)[Math.floor(proj.length / 2)];
  const a = cells.filter((_, i) => proj[i] < mid);
  const d = cells.filter((_, i) => proj[i] >= mid);
  if (!a.length || !d.length) return [cells];
  return [...splitGroup(a, nx, c), ...splitGroup(d, nx, c)];
}
