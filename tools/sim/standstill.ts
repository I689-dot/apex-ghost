/**
 * A parked car must stay put: the car is set down at rest at --spots places around the lap (on the centreline,
 * facing along it, slopes included), nothing pressed, for --secs seconds; reports how far it moved and its top speed.
 * The real map's collision, or a cartoon circuit's (tools/sim/cartoon.ts writes it):
 *
 *   pnpm tsx tools/sim/standstill.ts [--track spa] [--collision tools/sim/out/cartoon_spa.apxc] [--spots 40] [--secs 8]
 *
 * Fails (exit 1) when a car creeps more than 5 cm.
 */
import RAPIER from '@dimforge/rapier3d-compat';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pointAtDistance, type CarsFile, type Surface, type TrackData } from '../../packages/shared/src/index.ts';
import { Vehicle, type GroundHit, type GroundQuery } from '../../apps/client/src/physics/vehicle.ts';
import { DamageState } from '../../apps/client/src/physics/damage.ts';
import { BOT_ASSISTS } from '../../apps/client/src/game/ai.ts';
import { collisionParts, loadTrack, readCollisionFile, trackArg } from './trackfile.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const cars = JSON.parse(readFileSync(path.resolve(here, '../../apps/client/public/assets/cars.json'), 'utf8')) as CarsFile;
const args = process.argv.slice(2);
const opt = (k: string, d: string) => (args.includes(`--${k}`) ? args[args.indexOf(`--${k}`) + 1] : d);
const SPOTS = Number(opt('spots', '40'));
const SECS = Number(opt('secs', '8'));
const MAX_CREEP_M = 0.05;
const DT = 1 / 120;

await RAPIER.init();
const loaded = loadTrack(trackArg(args));
const track = loaded.track as TrackData;
const collision = opt('collision', '');
const entry = cars.cars.find((c) => c.id === '2024_porsche_992_gt3_r') ?? cars.cars[0];

const world = new RAPIER.World({ x: 0, y: -9.81, z: 0 });
world.timestep = DT;
const surf = new Map<number, Surface>();
for (const part of collisionParts(collision ? readCollisionFile(collision) : loaded.collision))
  surf.set(world.createCollider(RAPIER.ColliderDesc.trimesh(part.pos, part.idx)).handle, track.collision.surfaces[part.surface]);
world.updateSceneQueries();
const ray = new RAPIER.Ray({ x: 0, y: 0, z: 0 }, { x: 0, y: -1, z: 0 });
const excl: { body?: RAPIER.RigidBody } = {};
const ground: GroundQuery = {
  cast(ox, oy, oz, dx, dy, dz, maxDist, out: GroundHit) {
    ray.origin = { x: ox, y: oy, z: oz };
    ray.dir = { x: dx, y: dy, z: dz };
    const hit = world.castRayAndGetNormal(ray, maxDist, true, undefined, undefined, undefined, excl.body);
    if (!hit) return null;
    out.dist = hit.timeOfImpact;
    out.px = ox + dx * hit.timeOfImpact;
    out.py = oy + dy * hit.timeOfImpact;
    out.pz = oz + dz * hit.timeOfImpact;
    let { x, y, z } = hit.normal;
    if (x * dx + y * dy + z * dz > 0) [x, y, z] = [-x, -y, -z];
    out.nx = x;
    out.ny = y;
    out.nz = z;
    out.surface = surf.get(hit.collider.handle) ?? 'asphalt';
    return out;
  },
};
const v = new Vehicle(RAPIER, world, entry, ground, { ...BOT_ASSISTS }, new DamageState());
excl.body = v.body;
const idle = { throttle: 0, brake: 0, steer: 0, handbrake: 0, digital: true };
const at = { x: 0, y: 0, z: 0, yaw: 0 };
let worst = 0;
let worstAt = 0;
let fails = 0;
for (let k = 0; k < SPOTS; k++) {
  const s = (k / SPOTS) * track.length;
  pointAtDistance(track, s, at);
  v.place(at.x, at.y, at.z, at.yaw);
  // settle on the springs first (the drop from placing), then measure
  for (let i = 0; i < 120; i++) {
    v.step(DT, idle);
    world.step();
  }
  const p0 = v.body.translation();
  let top = 0;
  for (let i = 0; i < SECS / DT; i++) {
    v.step(DT, idle);
    world.step();
    const lv = v.body.linvel();
    top = Math.max(top, Math.hypot(lv.x, lv.z));
  }
  const p1 = v.body.translation();
  const moved = Math.hypot(p1.x - p0.x, p1.z - p0.z);
  if (moved > worst) {
    worst = moved;
    worstAt = s;
  }
  if (moved > MAX_CREEP_M) {
    fails++;
    console.log(`  ${s.toFixed(0)} m: moved ${(moved * 100).toFixed(1)} cm in ${SECS} s, top ${(top * 3.6).toFixed(2)} km/h`);
  }
}
console.log(
  `${track.id}${collision ? ' (cartoon)' : ''}: ${SPOTS} spots, worst ${(worst * 100).toFixed(1)} cm at ${worstAt.toFixed(0)} m, ${fails} over ${MAX_CREEP_M * 100} cm`,
);
process.exit(fails ? 1 : 0);
