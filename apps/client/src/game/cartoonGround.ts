/**
 * The ground of a cartoon circuit (cartoonPlan.ts): the terrain near the roads (a grid, with collision), the island
 * beyond it (coarser, with collision too: a car that left the grid fell through the world) and its rock cliffs, and
 * the real map's other surfaces: its other roads, run-offs, paddocks, gravel traps and sand, as patches with smooth
 * outlines (marching squares over the measured grid).
 *
 * Heights: the real map's where measured (cartoonData.ts), a landscape relaxed between the roads where not; always
 * one continuous surface (the old terrain took each point's height from its nearest road, so between two roads at
 * different heights it stepped: the "weird flat levels" a car bounced off), and always under the roads near them.
 */
import type { TrackData } from '@apex/shared';
import { GROUND, gridHeight, gridType, type CartoonData, type GroundGrid } from './cartoonData';
import { MeshBuilder, PALETTE, hash2, mix3, noise2, shade, smoothstep, type PlanMesh } from './cartoonMesh';
import type { RoadIndex } from './cartoonRoads';

export const GROUND_PLAN = {
  /** The ground near the roads: under their level (m), how far it reaches (m), cell size (m; a long layout coarser). */
  DROP_M: 0.25,
  BAND_M: 120,
  CELL_M: 5,
  CELL_LONG_M: 8,
  /** Under the measured surface (m): the patches and verges lie on it. */
  UNDER_REAL_M: 0.08,
  /** Patches sit this far under a road where they meet it (m: the road is the top surface) and rise from its edge at
   *  most this much per metre (no step up off a road: real sand a quarter of a metre over the smoothed road at the
   *  short GP's junction, a run-off over the lap at Zandvoort's pit entry, both threw the fastest bot off). */
  UNDER_ROAD_M: 0.03,
  RISE_PER_M: 0.08,
  /** The island: cell size (m), how far it reaches past the roads (m, ± noise), its cliffs' depth (m). */
  ISLAND_CELL_M: 32,
  ISLAND_M: 330,
  CLIFF_M: 90,
} as const;

export type PatchKind = 'asphalt' | 'gravel' | 'sand';

export class Ground {
  /** The detailed grid: heights at its vertices (NaN outside), distance of each from a road's edge. */
  private readonly gx0: number;
  private readonly gz0: number;
  private readonly gnx: number;
  private readonly gnz: number;
  private readonly cell: number;
  private readonly gh: Float32Array;
  private readonly gEdge: Float32Array;
  /** The island's relaxed field (vertex grid) and which cells are land. */
  private readonly ix0: number;
  private readonly iz0: number;
  private readonly inx: number;
  private readonly inz: number;
  private readonly field: Float64Array;
  /** Which island cells are land (set with the island's meshes). */
  private land = new Uint8Array(0);

  readonly terrain: PlanMesh;
  readonly island: PlanMesh;
  readonly cliffs: PlanMesh;
  readonly patches: Record<PatchKind, PlanMesh>;
  readonly bounds: { minX: number; maxX: number; minZ: number; maxZ: number; minY: number; maxY: number };

  constructor(
    td: TrackData,
    private readonly roads: RoadIndex,
    private readonly data: CartoonData | null,
    private readonly seed: number,
  ) {
    const G = GROUND_PLAN;
    const b = roads.bounds;

    /* --------------------------------------------- the island's field: the roads' (and measured) heights held */
    const IC = G.ISLAND_CELL_M;
    const margin = G.BAND_M + G.ISLAND_M * 1.3;
    this.ix0 = b.minX - margin;
    this.iz0 = b.minZ - margin;
    this.inx = Math.ceil((b.maxX + margin - this.ix0) / IC) + 1;
    this.inz = Math.ceil((b.maxZ + margin - this.iz0) / IC) + 1;
    const { inx, inz, ix0, iz0 } = this;
    const field = (this.field = new Float64Array(inx * inz));
    const sum = new Float64Array(inx * inz);
    const cnt = new Float64Array(inx * inz);
    let mean = 0;
    let meanN = 0;
    const hold = (x: number, z: number, y: number) => {
      const v = Math.round((z - iz0) / IC) * inx + Math.round((x - ix0) / IC);
      sum[v] += y;
      cnt[v]++;
      mean += y;
      meanN++;
    };
    roads.forEachPoint((x, y, z) => hold(x, z, y));
    if (data) {
      const g = data.coarse;
      g.cells.forEach((v, k) => {
        if (!Number.isNaN(g.h[k])) hold(g.x0 + ((v % g.nx) + 0.5) * g.cell, g.z0 + (Math.floor(v / g.nx) + 0.5) * g.cell, g.h[k]);
      });
    }
    mean /= Math.max(1, meanN);
    for (let v = 0; v < field.length; v++) field[v] = cnt[v] ? sum[v] / cnt[v] : mean;
    for (let it = 0; it < 260; it++)
      for (let z = 1; z < inz - 1; z++)
        for (let x = 1; x < inx - 1; x++) {
          const v = z * inx + x;
          if (cnt[v]) continue;
          field[v] += 1.85 * ((field[v - 1] + field[v + 1] + field[v - inx] + field[v + inx]) / 4 - field[v]);
        }

    /* ---------------------------------------------------------------- the detailed grid near the roads */
    const long = td.length > 12_000;
    const cell = (this.cell = long ? G.CELL_LONG_M : G.CELL_M);
    const band = G.BAND_M;
    this.gx0 = Math.floor((b.minX - band) / cell) * cell;
    this.gz0 = Math.floor((b.minZ - band) / cell) * cell;
    this.gnx = Math.ceil((b.maxX + band - this.gx0) / cell) + 1;
    this.gnz = Math.ceil((b.maxZ + band - this.gz0) / cell) + 1;
    const { gx0, gz0, gnx, gnz } = this;
    const d2 = new Float32Array(gnx * gnz).fill(band * band);
    const halfW = new Float32Array(gnx * gnz);
    const r = Math.ceil(band / cell);
    roads.forEachPoint((px, _y, pz, h) => {
      const cx = Math.round((px - gx0) / cell);
      const cz = Math.round((pz - gz0) / cell);
      for (let dz = -r; dz <= r; dz++) {
        const z = cz + dz;
        if (z < 0 || z >= gnz) continue;
        const wz = gz0 + z * cell - pz;
        for (let dx = -r; dx <= r; dx++) {
          const x = cx + dx;
          if (x < 0 || x >= gnx) continue;
          const wx = gx0 + x * cell - px;
          const dd = wx * wx + wz * wz;
          const v = z * gnx + x;
          if (dd < d2[v]) {
            d2[v] = dd;
            halfW[v] = h;
          }
        }
      }
    });
    this.gh = new Float32Array(gnx * gnz).fill(NaN);
    this.gEdge = new Float32Array(gnx * gnz).fill(Infinity);
    for (let v = 0; v < this.gh.length; v++) {
      if (d2[v] >= band * band) continue;
      const x = gx0 + (v % gnx) * cell;
      const z = gz0 + Math.floor(v / gnx) * cell;
      this.gEdge[v] = Math.sqrt(d2[v]) - halfW[v];
      this.gh[v] = this.heightFor(x, z);
    }

    this.terrain = this.terrainMesh();
    const { island, cliffs } = this.islandMeshes();
    this.island = island;
    this.cliffs = cliffs;
    this.patches = { asphalt: this.patchMesh('asphalt'), gravel: this.patchMesh('gravel'), sand: this.patchMesh('sand') };
    this.bounds = { minX: ix0, maxX: ix0 + inx * IC, minZ: iz0, maxZ: iz0 + inz * IC, minY: b.minY - G.CLIFF_M - 40, maxY: b.maxY + 260 };
  }

  /* -------------------------------------------------------------------------------------------- heights --- */

  /** The island's landscape: the relaxed field and gentle hills (the hills fade out near the roads). */
  private landscape(x: number, z: number, hills = 1): number {
    const IC = GROUND_PLAN.ISLAND_CELL_M;
    const fx = Math.min(this.inx - 1.001, Math.max(0, (x - this.ix0) / IC));
    const fz = Math.min(this.inz - 1.001, Math.max(0, (z - this.iz0) / IC));
    const gx = Math.floor(fx);
    const gz = Math.floor(fz);
    const u = fx - gx;
    const w = fz - gz;
    const v = gz * this.inx + gx;
    const f = this.field;
    const base = f[v] * (1 - u) * (1 - w) + f[v + 1] * u * (1 - w) + f[v + this.inx] * (1 - u) * w + f[v + this.inx + 1] * u * w;
    const hill = (noise2(x / 420, z / 420, this.seed + 7) - 0.5) * 26 + (noise2(x / 150, z / 150, this.seed + 8) - 0.5) * 7;
    return base + hill * hills;
  }

  /** The measured ground height, NaN where the real map had none. */
  private measured(x: number, z: number): number {
    if (!this.data) return NaN;
    const f = gridHeight(this.data.fine, x, z);
    return Number.isNaN(f) ? gridHeight(this.data.coarse, x, z) : f;
  }

  /** The ground's height at a grid vertex: measured or landscape, then kept under any road near it. */
  private heightFor(x: number, z: number): number {
    const G = GROUND_PLAN;
    const road = this.roads.surfaceNear(x, z);
    const real = this.measured(x, z);
    let y: number;
    if (!Number.isNaN(real)) y = real - G.UNDER_REAL_M;
    else {
      // the road's level near it, the landscape (and its hills) further out
      const near = Number.isNaN(road.y) ? this.landscape(x, z, 0) : road.y;
      const far = this.landscape(x, z, smoothstep(40, G.BAND_M - 15, road.fromEdge));
      y = near + (far - near) * smoothstep(10, 70, road.fromEdge) - G.DROP_M;
    }
    // under every road near it (the lap and the lane each), rising gently away from their edges
    return Math.min(y, this.roads.capNear(x, z, G.DROP_M, 0.1));
  }

  /** The detailed grid's height at (x, z): the same triangles as its mesh; NaN outside it. */
  private gridAt(x: number, z: number): number {
    const fx = (x - this.gx0) / this.cell;
    const fz = (z - this.gz0) / this.cell;
    const cx = Math.floor(fx);
    const cz = Math.floor(fz);
    if (cx < 0 || cz < 0 || cx >= this.gnx - 1 || cz >= this.gnz - 1) return NaN;
    const u = fx - cx;
    const w = fz - cz;
    const v = cz * this.gnx + cx;
    const a = this.gh[v];
    const b = this.gh[v + 1];
    const c = this.gh[v + this.gnx];
    const d = this.gh[v + this.gnx + 1];
    return u >= w ? a + (b - a) * u + (d - b) * w : a + (d - c) * u + (c - a) * w;
  }

  /** The island's ground beyond the detailed grid. */
  private islandAt(x: number, z: number): number {
    const real = this.measured(x, z);
    return Number.isNaN(real) ? this.landscape(x, z) - GROUND_PLAN.DROP_M : real - GROUND_PLAN.UNDER_REAL_M;
  }

  /** The ground's height anywhere on the island. */
  heightAt(x: number, z: number): number {
    const g = this.gridAt(x, z);
    return Number.isNaN(g) ? this.islandAt(x, z) : g;
  }

  /** Is (x, z) on the detailed grid near the roads? */
  near(x: number, z: number): boolean {
    return !Number.isNaN(this.gridAt(x, z));
  }

  /** Distance from the nearest road's edge at the detailed grid's nearest vertex (Infinity off the grid). */
  fromRoad(x: number, z: number): number {
    const cx = Math.round((x - this.gx0) / this.cell);
    const cz = Math.round((z - this.gz0) / this.cell);
    if (cx < 0 || cz < 0 || cx >= this.gnx || cz >= this.gnz) return Infinity;
    return this.gEdge[cz * this.gnx + cx];
  }

  /** The measured surface at (x, z) (GROUND codes; grass where nothing was measured). */
  surface(x: number, z: number): number {
    if (!this.data) return GROUND.grass;
    const t = gridType(this.data.fine, x, z);
    return t === GROUND.none ? GROUND.grass : t;
  }

  /** On the island, `margin` cells from its edge? */
  onIsland(x: number, z: number, margin: number): boolean {
    const IC = GROUND_PLAN.ISLAND_CELL_M;
    const gx = Math.floor((x - this.ix0) / IC);
    const gz = Math.floor((z - this.iz0) / IC);
    for (let dz = -margin; dz <= margin; dz++)
      for (let dx = -margin; dx <= margin; dx++) {
        const x2 = gx + dx;
        const z2 = gz + dz;
        if (x2 < 0 || z2 < 0 || x2 >= this.inx || z2 >= this.inz || !this.land[z2 * this.inx + x2]) return false;
      }
    return true;
  }

  /* --------------------------------------------------------------------------------------------- meshes --- */

  /** The detailed grid: mown stripes in the open, an even verge green by the roads, darker far out. */
  private terrainMesh(): PlanMesh {
    const m = new MeshBuilder();
    const { gnx, gnz, gx0, gz0, cell, gh, gEdge, seed } = this;
    const vid = new Int32Array(gnx * gnz).fill(-1);
    const dir = (noise2(seed % 97, 3, seed) - 0.5) * Math.PI;
    const ux = Math.cos(dir);
    const uz = Math.sin(dir);
    for (let v = 0; v < gh.length; v++) {
      if (Number.isNaN(gh[v])) continue;
      const x = gx0 + (v % gnx) * cell;
      const z = gz0 + Math.floor(v / gnx) * cell;
      const e = gEdge[v];
      // mown stripes five cells wide, soft: narrower ones aliased on the grid into a diagonal checkerboard
      const band = (x * ux + z * uz) / (cell * 5);
      const stripe = mix3(PALETTE.grassDark, PALETTE.grassLight, 0.25 + 0.5 * smoothstep(0.25, 0.75, Math.abs((band % 2) + (band < 0 ? 2 : 0) - 1)));
      let c = e < 12 ? PALETTE.verge : mix3(PALETTE.verge, stripe, smoothstep(12, 22, e));
      c = mix3(c, PALETTE.far, smoothstep(70, GROUND_PLAN.BAND_M, e));
      vid[v] = m.v(x, gh[v], z, shade(c, 0.94 + 0.12 * noise2(x / 55, z / 55, seed + 1)));
    }
    for (let cz = 0; cz < gnz - 1; cz++)
      for (let cx = 0; cx < gnx - 1; cx++) {
        const v = cz * gnx + cx;
        const a = vid[v];
        const b = vid[v + 1];
        const c = vid[v + gnx];
        const d = vid[v + gnx + 1];
        if (a < 0 || b < 0 || c < 0 || d < 0) continue;
        // diagonal a-d, as gridAt; facing up
        m.tri(a, d, b);
        m.tri(a, c, d);
      }
    return m.mesh();
  }

  /** The island beyond the grid (its land: near a road ± noise, or enclosed by them) and its cliffs. */
  private islandMeshes(): { island: PlanMesh; cliffs: PlanMesh } {
    const G = GROUND_PLAN;
    const IC = G.ISLAND_CELL_M;
    const { inx, inz, ix0, iz0, seed } = this;
    const near = new Float32Array(inx * inz).fill(Infinity);
    const reach = Math.ceil((G.ISLAND_M * 1.3) / IC);
    let k = 0;
    this.roads.forEachPoint((px, _y, pz) => {
      if (k++ % 8) return;
      const cx = Math.round((px - ix0) / IC);
      const cz = Math.round((pz - iz0) / IC);
      for (let dz = -reach; dz <= reach; dz++)
        for (let dx = -reach; dx <= reach; dx++) {
          const x = cx + dx;
          const z = cz + dz;
          if (x < 0 || z < 0 || x >= inx || z >= inz) continue;
          const d = Math.hypot(ix0 + x * IC - px, iz0 + z * IC - pz);
          const v = z * inx + x;
          if (d < near[v]) near[v] = d;
        }
    });
    const land = new Uint8Array(inx * inz);
    for (let v = 0; v < land.length; v++) {
      const x = ix0 + (v % inx) * IC;
      const z = iz0 + Math.floor(v / inx) * IC;
      land[v] = near[v] < G.ISLAND_M * (0.7 + 0.6 * noise2(x / 380, z / 380, seed + 21)) ? 1 : 0;
    }
    // what a flood from the border does not reach is enclosed: land too
    const outside = new Uint8Array(inx * inz);
    const stack: number[] = [];
    for (let x = 0; x < inx; x++) stack.push(x, (inz - 1) * inx + x);
    for (let z = 0; z < inz; z++) stack.push(z * inx, z * inx + inx - 1);
    while (stack.length) {
      const v = stack.pop() as number;
      if (outside[v] || land[v]) continue;
      outside[v] = 1;
      const x = v % inx;
      if (x > 0) stack.push(v - 1);
      if (x < inx - 1) stack.push(v + 1);
      if (v >= inx) stack.push(v - inx);
      if (v < (inz - 1) * inx) stack.push(v + inx);
    }
    for (let v = 0; v < land.length; v++) if (!outside[v]) land[v] = 1;
    for (let x = 0; x < inx; x++) land[x] = land[(inz - 1) * inx + x] = 0;
    for (let z = 0; z < inz; z++) land[z * inx] = land[z * inx + inx - 1] = 0;
    this.land = land;

    // vertices jittered a little: an organic coastline, not a staircase
    const vx = (x: number, z: number) => ix0 + x * IC + (hash2(x, z, seed + 31) - 0.5) * IC * 0.5;
    const vz = (x: number, z: number) => iz0 + z * IC + (hash2(x, z, seed + 32) - 0.5) * IC * 0.5;
    const ground = new MeshBuilder();
    const vid = new Int32Array((inx + 1) * (inz + 1)).fill(-1);
    const vtx = (x: number, z: number) => {
      const k2 = z * (inx + 1) + x;
      if (vid[k2] < 0) {
        const px = vx(x, z);
        const pz = vz(x, z);
        // under the detailed grid it stays well below it (only its outer edge shows)
        const g = this.gridAt(px, pz);
        const y = Number.isNaN(g) ? this.islandAt(px, pz) : Math.min(this.islandAt(px, pz), g - 1.5);
        vid[k2] = ground.v(px, y, pz, shade(PALETTE.far, 0.92 + 0.14 * noise2(px / 70, pz / 70, seed + 41)));
      }
      return vid[k2];
    };
    const covered = (x: number, z: number) =>
      [0, 1, 2, 3].every((j) => !Number.isNaN(this.gridAt(vx(x + (j & 1), z + (j >> 1)), vz(x + (j & 1), z + (j >> 1)))));
    for (let z = 0; z < inz - 1; z++)
      for (let x = 0; x < inx - 1; x++) {
        if (!land[z * inx + x] || covered(x, z)) continue;
        const a = vtx(x, z);
        const b = vtx(x + 1, z);
        const c = vtx(x, z + 1);
        const d = vtx(x + 1, z + 1);
        ground.tri(a, d, b);
        ground.tri(a, c, d);
      }
    // cliffs: two bands under each coast edge, the lower pulled in (an island's underside), rock grey to dark
    const cliffs = new MeshBuilder();
    const bottom = this.roads.bounds.minY - G.CLIFF_M;
    const cx = (this.roads.bounds.minX + this.roads.bounds.maxX) / 2;
    const cz = (this.roads.bounds.minZ + this.roads.bounds.maxZ) / 2;
    const inward = (x: number, z: number, f: number) => [x + (cx - x) * f, z + (cz - z) * f];
    const mid = mix3(PALETTE.rockTop, PALETTE.rockBottom, 0.5);
    const edge = (x0: number, z0: number, x1: number, z1: number) => {
      const ax = vx(x0, z0);
      const az = vz(x0, z0);
      const bx = vx(x1, z1);
      const bz = vz(x1, z1);
      const ay = this.islandAt(ax, az);
      const by = this.islandAt(bx, bz);
      const da = bottom - 40 * hash2(x0, z0, seed + 51);
      const db = bottom - 40 * hash2(x1, z1, seed + 51);
      const [ma, mz] = inward(ax, az, 0.08);
      const [mb, mbz] = inward(bx, bz, 0.08);
      const [la, lz] = inward(ax, az, 0.18);
      const [lb, lbz] = inward(bx, bz, 0.18);
      const t0 = cliffs.v(ax, ay, az, PALETTE.rockTop);
      const t1 = cliffs.v(bx, by, bz, PALETTE.rockTop);
      const m1 = cliffs.v(mb, (by + db) / 2, mbz, mid);
      const m0 = cliffs.v(ma, (ay + da) / 2, mz, mid);
      const b1 = cliffs.v(lb, db, lbz, PALETTE.rockBottom);
      const b0 = cliffs.v(la, da, lz, PALETTE.rockBottom);
      cliffs.quad(t0, t1, m1, m0);
      cliffs.quad(m0, m1, b1, b0);
    };
    for (let z = 0; z < inz - 1; z++)
      for (let x = 0; x < inx - 1; x++) {
        if (!land[z * inx + x]) continue;
        // a land cell's edge next to the sea, walked so its face looks outwards
        if (!land[z * inx + x - 1]) edge(x, z + 1, x, z);
        if (!land[z * inx + x + 1]) edge(x + 1, z, x + 1, z + 1);
        if (!land[(z - 1) * inx + x]) edge(x, z, x + 1, z);
        if (!land[(z + 1) * inx + x]) edge(x + 1, z + 1, x, z + 1);
      }
    return { island: ground.mesh(), cliffs: cliffs.mesh() };
  }

  /**
   * The measured cells of one kind as one surface with smooth outlines (marching squares between cell centres,
   * vertices shared), at their measured heights; where they meet the lap or the lane, a hair under its road.
   */
  private patchMesh(kind: PatchKind): PlanMesh {
    const m = new MeshBuilder();
    if (!this.data) return m.mesh();
    const g: GroundGrid = this.data.fine;
    const types = g.type as Uint8Array;
    const want = (t: number) => (kind === 'asphalt' ? t === GROUND.asphalt || t === GROUND.curb : kind === 'gravel' ? t === GROUND.gravel : t === GROUND.sand);
    const slotAt = (i: number, j: number) => (i < 0 || j < 0 || i >= g.nx || j >= g.nz ? -1 : g.slot[j * g.nx + i]);
    const inside = (i: number, j: number) => {
      const s = slotAt(i, j);
      return s >= 0 && want(types[s]) && !Number.isNaN(g.h[s]);
    };
    const colour = (x: number, z: number): readonly number[] => {
      const t = noise2(x / 9, z / 9, this.seed + (kind === 'asphalt' ? 91 : 93));
      if (kind === 'asphalt') return shade(PALETTE.apron, 0.95 + 0.08 * t);
      if (kind === 'gravel') return mix3(PALETTE.gravel, PALETTE.gravelDark, t * 0.6);
      return shade(PALETTE.sand, 0.96 + 0.06 * t);
    };
    const heightAt = (x: number, z: number, y: number) => Math.min(y, this.roads.capNear(x, z, GROUND_PLAN.UNDER_ROAD_M, GROUND_PLAN.RISE_PER_M));
    const corner = new Map<number, number>();
    const edgeV = new Map<number, number>();
    const cx = (i: number) => g.x0 + (i + 0.5) * g.cell;
    const cz = (j: number) => g.z0 + (j + 0.5) * g.cell;
    const hOf = (i: number, j: number) => g.h[slotAt(i, j)];
    const cornerV = (i: number, j: number) => {
      const key = j * g.nx + i;
      let id = corner.get(key);
      if (id === undefined) {
        const x = cx(i);
        const z = cz(j);
        id = m.v(x, heightAt(x, z, hOf(i, j)), z, colour(x, z));
        corner.set(key, id);
      }
      return id;
    };
    /** The point half way between an inside cell (i, j) and its neighbour (i2, j2). */
    const midV = (i: number, j: number, i2: number, j2: number) => {
      const key = (Math.min(j, j2) * g.nx + Math.min(i, i2)) * 2 + (j === j2 ? 0 : 1);
      let id = edgeV.get(key);
      if (id === undefined) {
        const x = (cx(i) + cx(i2)) / 2;
        const z = (cz(j) + cz(j2)) / 2;
        const s2 = slotAt(i2, j2);
        const y2 = s2 >= 0 && !Number.isNaN(g.h[s2]) ? g.h[s2] : hOf(i, j);
        id = m.v(x, heightAt(x, z, (hOf(i, j) + y2) / 2), z, colour(x, z));
        edgeV.set(key, id);
      }
      return id;
    };
    // the ring runs A → B → C → D (x then z): reversed, its triangles face up
    const fan = (ids: number[]) => {
      for (let t = 1; t < ids.length - 1; t++) m.tri(ids[0], ids[t + 1], ids[t]);
    };
    for (let j = -1; j < g.nz; j++)
      for (let i = -1; i < g.nx; i++) {
        // the square between cell centres (i, j), (i+1, j), (i+1, j+1), (i, j+1): A B C D
        const a = inside(i, j);
        const b = inside(i + 1, j);
        const c = inside(i + 1, j + 1);
        const d = inside(i, j + 1);
        const code = (a ? 1 : 0) | (b ? 2 : 0) | (c ? 4 : 0) | (d ? 8 : 0);
        if (code === 0) continue;
        const A = () => cornerV(i, j);
        const B = () => cornerV(i + 1, j);
        const Cc = () => cornerV(i + 1, j + 1);
        const D = () => cornerV(i, j + 1);
        const AB = () => (a ? midV(i, j, i + 1, j) : midV(i + 1, j, i, j));
        const BC = () => (b ? midV(i + 1, j, i + 1, j + 1) : midV(i + 1, j + 1, i + 1, j));
        const CD = () => (c ? midV(i + 1, j + 1, i, j + 1) : midV(i, j + 1, i + 1, j + 1));
        const DA = () => (d ? midV(i, j + 1, i, j) : midV(i, j, i, j + 1));
        if (code === 5) {
          fan([A(), AB(), DA()]);
          fan([Cc(), CD(), BC()]);
          continue;
        }
        if (code === 10) {
          fan([B(), BC(), AB()]);
          fan([D(), DA(), CD()]);
          continue;
        }
        // walk the square A → B → C → D: inside corners, and the crossing on each edge that changes
        const ring: number[] = [];
        if (a) ring.push(A());
        if (a !== b) ring.push(AB());
        if (b) ring.push(B());
        if (b !== c) ring.push(BC());
        if (c) ring.push(Cc());
        if (c !== d) ring.push(CD());
        if (d) ring.push(D());
        if (d !== a) ring.push(DA());
        fan(ring);
      }
    // the grid's staircase eased out of the outlines (8 passes: 4 left a sawtooth on long diagonal edges)
    m.relaxOutline(8, 0.5);
    return m.mesh();
  }
}
