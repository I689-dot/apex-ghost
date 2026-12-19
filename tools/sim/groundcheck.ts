/**
 * The wheels' ground lookup (apps/client/src/physics/groundMesh.ts) against Rapier's ray casts, on a circuit's
 * collision: the same random steep rays near the lap through both; reports the differences and the time per ray.
 *
 *   pnpm tsx tools/sim/groundcheck.ts --track spa [--collision tools/sim/out/cartoon_spa.apxc] [--rays 200000]
 *
 * Fails (exit 1) when more than 1 ray in 10,000 differs (a hit against a miss, or by over 5 mm: kilometres from the origin Rapier's own 32-bit sums are a few mm off).
 */
import RAPIER from '@dimforge/rapier3d-compat';
import type { Surface, TrackData } from '../../packages/shared/src/index.ts';
import { GroundMesh, type GroundPart, type MeshHit } from '../../apps/client/src/physics/groundMesh.ts';
import { collisionParts, loadTrack, readCollisionFile, trackArg } from './trackfile.mjs';

const args = process.argv.slice(2);
const opt = (k: string, d: string) => (args.includes(`--${k}`) ? args[args.indexOf(`--${k}`) + 1] : d);
await RAPIER.init();
const loaded = loadTrack(trackArg(args));
const track = loaded.track as TrackData;
const world = new RAPIER.World({ x: 0, y: 0, z: 0 });
const parts: GroundPart[] = [];
for (const p of collisionParts(opt('collision', '') ? readCollisionFile(opt('collision', '')) : loaded.collision)) {
  world.createCollider(RAPIER.ColliderDesc.trimesh(p.pos, p.idx));
  parts.push({ surface: track.collision.surfaces[p.surface] as Surface, positions: p.pos, indices: p.idx });
}
world.updateSceneQueries();
let t0 = performance.now();
const mesh = new GroundMesh(parts);
const built = performance.now() - t0;

const N = Number(opt('rays', '200000'));
const rays = new Float64Array(N * 6);
let seed = 7;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const cl = track.centerline;
for (let i = 0; i < N; i++) {
  const k = Math.floor((rnd() * cl.length) / 3) * 3;
  const dx = (rnd() - 0.5) * 0.8;
  const dz = (rnd() - 0.5) * 0.8;
  const l = Math.hypot(dx, 1, dz);
  rays.set([cl[k] + (rnd() - 0.5) * 60, cl[k + 1] + rnd() * 3, cl[k + 2] + (rnd() - 0.5) * 60, dx / l, -1 / l, dz / l], i * 6);
}
const MAX = 4;
const a = new Float64Array(N);
const b = new Float64Array(N);
const ray = new RAPIER.Ray({ x: 0, y: 0, z: 0 }, { x: 0, y: -1, z: 0 });
const na = new Float32Array(N * 3);
const nb = new Float32Array(N * 3);
t0 = performance.now();
for (let i = 0; i < N; i++) {
  [ray.origin.x, ray.origin.y, ray.origin.z, ray.dir.x, ray.dir.y, ray.dir.z] = rays.subarray(i * 6, i * 6 + 6);
  const h = world.castRayAndGetNormal(ray, MAX, true);
  a[i] = h ? h.timeOfImpact : -1;
  if (h) na.set([h.normal.x, h.normal.y, h.normal.z], i * 3);
}
const tA = performance.now() - t0;
const out: MeshHit = { t: 0, nx: 0, ny: 0, nz: 0, surface: 'asphalt' };
t0 = performance.now();
for (let i = 0; i < N; i++) {
  const o = i * 6;
  const hit = mesh.cast(rays[o], rays[o + 1], rays[o + 2], rays[o + 3], rays[o + 4], rays[o + 5], MAX, out);
  b[i] = hit ? out.t : -1;
  if (hit) {
    nb[i * 3] = out.nx;
    nb[i * 3 + 1] = out.ny;
    nb[i * 3 + 2] = out.nz;
  }
}
const tB = performance.now() - t0;
let bad = 0;
let hits = 0;
let normals = 0;
/** What differs: only the grid hits, only Rapier does, the grid's hit is nearer, or Rapier's. */
const kinds = [0, 0, 0, 0];
for (let i = 0; i < N; i++) {
  if (a[i] >= 0) hits++;
  if (a[i] < 0 !== b[i] < 0 || Math.abs(a[i] - b[i]) > 0.005) {
    bad++;
    kinds[a[i] < 0 ? 0 : b[i] < 0 ? 1 : b[i] < a[i] ? 2 : 3]++;
  } else if (a[i] >= 0 && Math.abs(na[i * 3] * nb[i * 3] + na[i * 3 + 1] * nb[i * 3 + 1] + na[i * 3 + 2] * nb[i * 3 + 2]) < 0.999) normals++;
}
console.log(
  `${track.id}: ${N} rays (${hits} hits), ${bad} differ (only grid ${kinds[0]}, only Rapier ${kinds[1]}, grid nearer ${kinds[2]}, Rapier nearer ${kinds[3]}), ${normals} normals differ; Rapier ${((tA / N) * 1000).toFixed(2)} µs a ray, grid ${((tB / N) * 1000).toFixed(2)} µs (×${(tA / tB).toFixed(0)}); built in ${built.toFixed(0)} ms`,
);
process.exit(bad > N / 10_000 ? 1 : 0);
