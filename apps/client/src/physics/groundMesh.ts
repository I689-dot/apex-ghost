/**
 * The circuit's ground for the wheels' rays: a grid over the collision triangles, so a ray that points (nearly)
 * straight down tests the handful under it. Every car casts 12 rays a step, 120 steps a second; through Rapier's
 * general scene query (a call into WebAssembly, a tree over every collider, the hit's objects made anew each time)
 * they were 92 % of a car's physics, and physics was most of a slow PC's frame. Same triangles, same nearest hit.
 * No allocation in cast().
 */
import type { Surface } from '@apex/shared';

/** The grid's cell (m): a wheel's ray stays inside one or two. */
const CELL_M = 4;
/** Rays flatter than this (the direction's vertical part) are for the general query: a car on its side. */
export const STEEP_MIN = 0.7;

export interface GroundPart {
  surface: Surface;
  positions: Float32Array;
  indices: Uint32Array;
}

/** A hit: the distance along the ray and the triangle's unit normal, facing the ray's origin. */
export interface MeshHit {
  t: number;
  nx: number;
  ny: number;
  nz: number;
  surface: Surface;
}

export class GroundMesh {
  private readonly pos: Float32Array;
  private readonly idx: Uint32Array;
  /** The first triangle of each part, and one past the last. */
  private readonly from: Uint32Array;
  private readonly surfaces: Surface[];
  private readonly x0: number;
  private readonly z0: number;
  private readonly nx: number;
  private readonly nz: number;
  /** Cell c's triangles: list[start[c]] … list[start[c + 1] - 1]. */
  private readonly start: Uint32Array;
  private readonly list: Uint32Array;

  constructor(parts: GroundPart[]) {
    const verts = parts.reduce((s, p) => s + p.positions.length, 0);
    const count = parts.reduce((s, p) => s + p.indices.length, 0);
    const pos = (this.pos = new Float32Array(verts));
    const idx = (this.idx = new Uint32Array(count));
    this.from = new Uint32Array(parts.length + 1);
    this.surfaces = parts.map((p) => p.surface);
    let v = 0;
    let t = 0;
    parts.forEach((p, k) => {
      pos.set(p.positions, v);
      for (let i = 0; i < p.indices.length; i++) idx[t + i] = p.indices[i] * 3 + v; // straight to the coordinates
      this.from[k] = t / 3;
      v += p.positions.length;
      t += p.indices.length;
    });
    this.from[parts.length] = count / 3;

    let x0 = Infinity;
    let z0 = Infinity;
    let x1 = -Infinity;
    let z1 = -Infinity;
    for (let i = 0; i < verts; i += 3) {
      x0 = Math.min(x0, pos[i]);
      x1 = Math.max(x1, pos[i]);
      z0 = Math.min(z0, pos[i + 2]);
      z1 = Math.max(z1, pos[i + 2]);
    }
    this.x0 = x0;
    this.z0 = z0;
    const nx = (this.nx = count ? Math.floor((x1 - x0) / CELL_M) + 1 : 0);
    const nz = (this.nz = count ? Math.floor((z1 - z0) / CELL_M) + 1 : 0);
    // two passes over the triangles' boxes: how many per cell, then the lists, back to back
    const start = (this.start = new Uint32Array(nx * nz + 1));
    const each = (f: (cell: number, tri: number) => void) => {
      for (let i = 0; i < count; i += 3) {
        const a = idx[i];
        const b = idx[i + 1];
        const c = idx[i + 2];
        const cx0 = Math.floor((Math.min(pos[a], pos[b], pos[c]) - x0) / CELL_M);
        const cx1 = Math.floor((Math.max(pos[a], pos[b], pos[c]) - x0) / CELL_M);
        const cz0 = Math.floor((Math.min(pos[a + 2], pos[b + 2], pos[c + 2]) - z0) / CELL_M);
        const cz1 = Math.floor((Math.max(pos[a + 2], pos[b + 2], pos[c + 2]) - z0) / CELL_M);
        for (let z = cz0; z <= cz1; z++) for (let x = cx0; x <= cx1; x++) f(z * nx + x, i);
      }
    };
    each((c) => start[c + 1]++);
    for (let c = 0; c < nx * nz; c++) start[c + 1] += start[c];
    const at = start.slice();
    const list = (this.list = new Uint32Array(start[nx * nz]));
    each((c, i) => (list[at[c]++] = i));
  }

  /** The nearest triangle along the ray within `max` (the direction a unit vector, steeper than STEEP_MIN). */
  cast(ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, max: number, out: MeshHit): boolean {
    const { pos, idx, start, list, nx, x0, z0 } = this;
    const ex = ox + dx * max;
    const ez = oz + dz * max;
    const cx0 = Math.max(0, Math.floor((Math.min(ox, ex) - x0) / CELL_M));
    const cx1 = Math.min(nx - 1, Math.floor((Math.max(ox, ex) - x0) / CELL_M));
    const cz0 = Math.max(0, Math.floor((Math.min(oz, ez) - z0) / CELL_M));
    const cz1 = Math.min(this.nz - 1, Math.floor((Math.max(oz, ez) - z0) / CELL_M));
    let best = max;
    let tri = -1;
    for (let cz = cz0; cz <= cz1; cz++)
      for (let cx = cx0; cx <= cx1; cx++) {
        const cell = cz * nx + cx;
        for (let k = start[cell], end = start[cell + 1]; k < end; k++) {
          const i = list[k];
          const a = idx[i];
          const b = idx[i + 1];
          const c = idx[i + 2];
          // Möller–Trumbore, both sides; a hair of tolerance so no ray slips between two triangles
          const ax = pos[a];
          const ay = pos[a + 1];
          const az = pos[a + 2];
          const e1x = pos[b] - ax;
          const e1y = pos[b + 1] - ay;
          const e1z = pos[b + 2] - az;
          const e2x = pos[c] - ax;
          const e2y = pos[c + 1] - ay;
          const e2z = pos[c + 2] - az;
          const px = dy * e2z - dz * e2y;
          const py = dz * e2x - dx * e2z;
          const pz = dx * e2y - dy * e2x;
          const det = e1x * px + e1y * py + e1z * pz;
          if (det > -1e-10 && det < 1e-10) continue;
          const inv = 1 / det;
          const sx = ox - ax;
          const sy = oy - ay;
          const sz = oz - az;
          const u = (sx * px + sy * py + sz * pz) * inv;
          if (u < -1e-5 || u > 1.00001) continue;
          const qx = sy * e1z - sz * e1y;
          const qy = sz * e1x - sx * e1z;
          const qz = sx * e1y - sy * e1x;
          const w = (dx * qx + dy * qy + dz * qz) * inv;
          if (w < -1e-5 || u + w > 1.00001) continue;
          const t = (e2x * qx + e2y * qy + e2z * qz) * inv;
          if (t >= 0 && t < best) {
            best = t;
            tri = i;
          }
        }
      }
    if (tri < 0) return false;
    const a = idx[tri];
    const b = idx[tri + 1];
    const c = idx[tri + 2];
    const e1x = pos[b] - pos[a];
    const e1y = pos[b + 1] - pos[a + 1];
    const e1z = pos[b + 2] - pos[a + 2];
    const e2x = pos[c] - pos[a];
    const e2y = pos[c + 1] - pos[a + 1];
    const e2z = pos[c + 2] - pos[a + 2];
    let n0 = e1y * e2z - e1z * e2y;
    let n1 = e1z * e2x - e1x * e2z;
    let n2 = e1x * e2y - e1y * e2x;
    const l = (n0 * dx + n1 * dy + n2 * dz > 0 ? -1 : 1) / Math.sqrt(n0 * n0 + n1 * n1 + n2 * n2);
    n0 *= l;
    n1 *= l;
    n2 *= l;
    out.t = best;
    out.nx = n0;
    out.ny = n1;
    out.nz = n2;
    let part = 0;
    while (this.from[part + 1] <= tri / 3) part++;
    out.surface = this.surfaces[part];
    return true;
  }
}
