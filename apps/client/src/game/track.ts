/**
 * A loaded circuit (the website's cartoon circuits: cartoonTrack.ts builds one): its scene in chunks (each culled by
 * distance on its own), its collision as Rapier trimeshes with a surface per collider, the ground query the wheels
 * ray-cast with, the wet look of its roads, its lamps and start lights, and the layout's centreline helpers.
 */
import * as THREE from 'three';
import type RAPIER from '@dimforge/rapier3d-compat';
import { nearestCenterlineIndex, pointAtDistance, progressAt, type Surface, type TrackData } from '@apex/shared';
import type { CollisionMesh } from './assets';
import { GroundMesh, STEEP_MIN, type GroundPart, type MeshHit } from '../physics/groundMesh';
import { RAY_GROUPS, TRACK_GROUPS, WALL_GROUPS, type GroundHit, type GroundQuery } from '../physics/vehicle';
import type { QualityConfig } from '../settings';
import { cutWallsAcrossLine } from './wallCut';
import { RoadPatches } from './roadPatches';

type R = typeof RAPIER;

export interface Chunk {
  object: THREE.Object3D;
  /** 'track' and 'terrain' are never culled; 'trees' and 'scenery' beyond their distance. */
  kind: 'track' | 'paint' | 'terrain' | 'trees' | 'scenery';
  center: THREE.Vector3;
  radius: number;
  /** At least this draw distance (m) whatever the quality (the cartoon circuits' cheap trees and props). */
  range?: number;
}

/** A circuit: render scene, collision, and centreline helpers. */
export class Track {
  readonly root = new THREE.Group();
  chunks: Chunk[] = [];
  readonly roadMaterials: { mat: THREE.MeshStandardMaterial; color: THREE.Color; roughness: number }[] = [];
  readonly lightMaterials: THREE.MeshStandardMaterial[] = [];
  readonly startLights: { red: THREE.MeshStandardMaterial[]; green: THREE.MeshStandardMaterial[] } = { red: [], green: [] };
  private colliderSurface = new Map<number, Surface>();
  private ray: RAPIER.Ray | null = null;
  /** The same triangles as the colliders', for the wheels' rays (groundMesh.ts). */
  private ground: GroundMesh | null = null;
  /** The local car body, excluded from wheel ray casts. */
  excludeBody: RAPIER.RigidBody | undefined;

  constructor(readonly data: TrackData) {
    this.root.name = 'track';
  }

  /** Build Rapier trimesh colliders; one per surface sub-mesh. */
  buildColliders(R: R, world: RAPIER.World, meshes: CollisionMesh[], layout?: TrackData): void {
    const parts: GroundPart[] = [];
    for (const m of meshes) {
      // walls across this layout's own lap line (a road the map closes for another layout) are not there
      const idx = layout && m.surface === 'wall' ? cutWallsAcrossLine(m.positions, m.indices, layout) : m.indices;
      const desc = R.ColliderDesc.trimesh(m.positions, idx)
        .setCollisionGroups(m.surface === 'wall' ? WALL_GROUPS : TRACK_GROUPS)
        .setFriction(m.surface === 'wall' ? 0.25 : 0.8)
        .setRestitution(m.surface === 'wall' ? 0.15 : 0.0);
      const col = world.createCollider(desc);
      this.colliderSurface.set(col.handle, m.surface);
      parts.push({ surface: m.surface, positions: m.positions, indices: idx });
    }
    this.ground = new GroundMesh(parts);
    this.ray = new R.Ray({ x: 0, y: 0, z: 0 }, { x: 0, y: -1, z: 0 });
  }

  surfaceOf(handle: number): Surface | undefined {
    return this.colliderSurface.get(handle);
  }

  /** Smoothed driving surfaces over the pit lane and the layout's rough stretches (roadPatches.ts). */
  private patches: RoadPatches | null = null;

  buildSmoothSurfaces(world: RAPIER.World, td: TrackData): void {
    const ray = this.ray;
    if (!ray) return;
    const h: MeshHit = { t: 0, nx: 0, ny: 1, nz: 0, surface: 'asphalt' };
    this.patches = RoadPatches.build(td, (x, yTop, z, maxD) => {
      if (this.ground) return this.ground.cast(x, yTop, z, 0, -1, 0, maxD, h) && h.surface !== 'wall' ? yTop - h.t : null;
      ray.origin.x = x;
      ray.origin.y = yTop;
      ray.origin.z = z;
      ray.dir.x = 0;
      ray.dir.y = -1;
      ray.dir.z = 0;
      const hit = world.castRay(ray, maxD, true, undefined, RAY_GROUPS);
      if (!hit || this.colliderSurface.get(hit.collider.handle) === 'wall') return null;
      return yTop - hit.timeOfImpact;
    });
  }

  /** Ground query for the wheels (excludes `excludeBody`, the local car). */
  groundQuery(world: RAPIER.World): GroundQuery {
    const h: MeshHit = { t: 0, nx: 0, ny: 1, nz: 0, surface: 'asphalt' };
    return {
      cast: (ox, oy, oz, dx, dy, dz, maxDist, out: GroundHit) => {
        if (this.ground && dy < -STEEP_MIN) {
          if (!this.ground.cast(ox, oy, oz, dx, dy, dz, maxDist, h)) return null;
          out.dist = h.t;
          out.px = ox + dx * h.t;
          out.py = oy + dy * h.t;
          out.pz = oz + dz * h.t;
          out.nx = h.nx;
          out.ny = h.ny;
          out.nz = h.nz;
          out.surface = h.surface;
          if (h.surface !== 'wall') this.patches?.apply(ox, oy, oz, dx, dy, dz, maxDist, out);
          return out;
        }
        // a car on its side or roof: the general query
        const ray = this.ray;
        if (!ray) return null;
        ray.origin.x = ox;
        ray.origin.y = oy;
        ray.origin.z = oz;
        ray.dir.x = dx;
        ray.dir.y = dy;
        ray.dir.z = dz;
        const hit = world.castRayAndGetNormal(ray, maxDist, true, undefined, RAY_GROUPS);
        if (!hit) return null;
        const toi = hit.timeOfImpact;
        out.dist = toi;
        out.px = ox + dx * toi;
        out.py = oy + dy * toi;
        out.pz = oz + dz * toi;
        let nx = hit.normal.x;
        let ny = hit.normal.y;
        let nz = hit.normal.z;
        if (nx * dx + ny * dy + nz * dz > 0) {
          nx = -nx;
          ny = -ny;
          nz = -nz;
        }
        out.nx = nx;
        out.ny = ny;
        out.nz = nz;
        out.surface = this.colliderSurface.get(hit.collider.handle) ?? 'asphalt';
        if (out.surface !== 'wall') this.patches?.apply(ox, oy, oz, dx, dy, dz, maxDist, out);
        return out;
      },
    };
  }

  /**
   * Shadows by kind: trees and scenery cast them when the quality wants it (alpha-free, but many); the roads and
   * ground receive them, scenery too on the PBR presets.
   */
  applyQuality(q: QualityConfig): void {
    for (const c of this.chunks) {
      const cast = c.kind === 'trees' ? q.treeShadows : c.kind === 'scenery' ? q.sceneryShadows : false;
      const receive = c.kind === 'track' || c.kind === 'paint' || (q.pbrScenery && c.kind === 'scenery');
      c.object.traverse((o) => {
        const mesh = o as THREE.Mesh;
        if (!mesh.isMesh) return;
        mesh.castShadow = cast;
        mesh.receiveShadow = receive;
      });
    }
  }

  /** All standard materials of the track (for reflection environment assignment). */
  materials(): THREE.MeshStandardMaterial[] {
    const set = new Set<THREE.MeshStandardMaterial>();
    this.root.traverse((o) => {
      const m = (o as THREE.Mesh).material;
      if (!m) return;
      for (const x of Array.isArray(m) ? m : [m]) if ((x as THREE.MeshStandardMaterial).isMeshStandardMaterial) set.add(x as THREE.MeshStandardMaterial);
    });
    return [...set];
  }

  /** Distance culling of the chunks (frustum culling is done by three.js per mesh). */
  updateVisibility(camPos: THREE.Vector3, q: QualityConfig, scale = q.propScale): void {
    for (const c of this.chunks) {
      if (c.kind === 'track' || c.kind === 'terrain') continue;
      const max = c.range ? c.range * scale : c.kind === 'trees' ? q.treeDistance : q.sceneryDistance;
      c.object.visible = c.center.distanceTo(camPos) - c.radius < max;
    }
  }

  /** Make every chunk visible (shader/texture warm-up, aerial shots). */
  showAll(): void {
    for (const c of this.chunks) c.object.visible = true;
  }

  /** Darker, glossier asphalt as the track gets wet. */
  applyWetness(w: number, envIntensity = 1): void {
    for (const r of this.roadMaterials) {
      r.mat.color.copy(r.color).multiplyScalar(1 - 0.38 * w);
      r.mat.roughness = r.roughness * (1 - 0.62 * w);
      r.mat.envMapIntensity = (1 + 1.4 * w) * envIntensity;
    }
  }

  setNight(nightFactor: number): void {
    for (const m of this.lightMaterials) m.emissiveIntensity = 0.3 + 4 * nightFactor;
  }

  /** Start lights: the red lamps lit, or the green. */
  setStartLights(red: boolean, green: boolean): void {
    for (const m of this.startLights.red) m.emissiveIntensity = red ? 6 : 0.05;
    for (const m of this.startLights.green) m.emissiveIntensity = green ? 6 : 0.05;
  }

  /* --------------------------------------------------- centreline --- */

  private hint = -1;

  /** Progress along the lap (m), heading alignment (dot of car fwd and track dir), lateral offset. */
  locate(x: number, y: number, z: number, fx: number, fz: number, out: { s: number; dot: number; index: number; lateral: number }): void {
    const d = this.data;
    const i = nearestCenterlineIndex(d, x, y, z, this.hint, 30);
    this.hint = i;
    out.index = i;
    out.s = progressAt(d, i, x, z);
    const cl = d.centerline;
    const n = cl.length / 3;
    const j = (i + 1) % n;
    let tx = cl[j * 3] - cl[i * 3];
    let tz = cl[j * 3 + 2] - cl[i * 3 + 2];
    const tl = Math.hypot(tx, tz) || 1;
    tx /= tl;
    tz /= tl;
    const fl = Math.hypot(fx, fz) || 1;
    out.dot = (fx * tx + fz * tz) / fl;
    out.lateral = (x - cl[i * 3]) * tz - (z - cl[i * 3 + 2]) * tx;
  }

  resetHint(): void {
    this.hint = -1;
  }

  /** Position and heading on the centreline at distance s. */
  pointAt(s: number, out: { x: number; y: number; z: number; yaw: number }): void {
    pointAtDistance(this.data, s, out);
  }
}
