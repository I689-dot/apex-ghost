/**
 * Where the roads of a cartoon circuit are (cartoonPlan.ts): the pit lane laid out from the layout's points, and an
 * index of points along the lap and the lane that answers "is this on a road?", "which road point is nearest?",
 * "how high is the road surface here?" and "how far out does the lap meet another road?". The plan keeps barriers,
 * gravel, verges, kerbs, buildings and trees off the roads with it.
 */
import type { TrackData } from '@apex/shared';
import type { LapModel } from './cartoonLap';
import { smoothstep } from './cartoonMesh';

export const PIT = {
  /** Half width of the lane (m), its garage side in the service zone (m), the ramp to it (points). */
  HALF_M: 3.6,
  BOX_M: 8.5,
  RAMP_POINTS: 8,
  /** Over the last metres before it meets the track (m between their edges) the lane ramps to the track's height. */
  MERGE_M: 12,
} as const;

/** The pit lane: its points (every 2.5 m), heights, which side the garages are on, widths. */
export class PitModel {
  readonly n: number;
  readonly X: Float64Array;
  readonly Y: Float64Array;
  readonly Z: Float64Array;
  readonly TX: Float64Array;
  readonly TZ: Float64Array;
  /** Distance from each point to the nearest lap point (m). */
  readonly trackDist: Float64Array;
  /** +1: the garages are on the lane's left. */
  readonly away: number;
  readonly boxFrom: number;
  readonly boxTo: number;

  constructor(td: TrackData, lap: LapModel, nearestLap: (x: number, z: number) => { i: number; d: number }) {
    const pl = td.pitLane;
    const n = (this.n = pl ? pl.points.length : 0);
    this.X = new Float64Array(n);
    this.Y = new Float64Array(n);
    this.Z = new Float64Array(n);
    this.TX = new Float64Array(n);
    this.TZ = new Float64Array(n);
    this.trackDist = new Float64Array(n);
    this.boxFrom = pl ? pl.boxFrom : 0;
    this.boxTo = pl ? pl.boxTo : -1;
    for (let k = 0; k < n && pl; k++) [this.X[k], this.Y[k], this.Z[k]] = pl.points[k];
    for (let k = 0; k < n; k++) {
      const a = Math.max(0, k - 1);
      const b = Math.min(n - 1, k + 1);
      const l = Math.hypot(this.X[b] - this.X[a], this.Z[b] - this.Z[a]) || 1;
      this.TX[k] = (this.X[b] - this.X[a]) / l;
      this.TZ[k] = (this.Z[b] - this.Z[a]) / l;
    }
    let side = 0;
    for (let k = 0; k < n; k++) {
      const { i, d } = nearestLap(this.X[k], this.Z[k]);
      this.trackDist[k] = d;
      // where it comes close to the track (the entry, the exit) it ramps to the track's height, a hair under it:
      // Zandvoort's exit runs a metre lower than the track a few metres from its edge
      const gap = d - Math.max(lap.eL[i], lap.eR[i]) - PIT.HALF_M;
      this.Y[k] += (lap.Y[i] - 0.015 - this.Y[k]) * (1 - smoothstep(0, PIT.MERGE_M, gap));
      if (k >= this.boxFrom && k <= this.boxTo) side += (this.X[k] - lap.X[i]) * this.TZ[k] - (this.Z[k] - lap.Z[i]) * this.TX[k] >= 0 ? 1 : -1;
    }
    // one side for the whole lane (its majority in the service zone): a lane never swaps sides
    this.away = side >= 0 ? 1 : -1;
  }

  /** Half width towards the circuit. */
  inner(): number {
    return PIT.HALF_M;
  }

  /** Half width on the garages' side: the boxes' width in the service zone, ramping to it. */
  outer(k: number): number {
    const r = PIT.RAMP_POINTS;
    const t = k < this.boxFrom ? smoothstep(this.boxFrom - r, this.boxFrom, k) : k > this.boxTo ? 1 - smoothstep(this.boxTo, this.boxTo + r, k) : 1;
    return PIT.HALF_M + (PIT.BOX_M - PIT.HALF_M) * t;
  }

  /** The point at offset `off` from lane point k (positive: towards the garages). */
  at(k: number, off: number): [number, number] {
    return [this.X[k] + this.TZ[k] * this.away * off, this.Z[k] - this.TX[k] * this.away * off];
  }
}

/** Points along every road in buckets: the lap's (one per lap point) then the pit lane's. */
export class RoadIndex {
  private x: number[] = [];
  private z: number[] = [];
  private y: number[] = [];
  private h: number[] = [];
  private cells = new Map<number, number[]>();
  private readonly lapCount: number;
  private pit: PitModel | null = null;
  static readonly CELL = 32;
  bounds = { minX: Infinity, maxX: -Infinity, minZ: Infinity, maxZ: -Infinity, minY: Infinity, maxY: -Infinity };

  constructor(readonly lap: LapModel) {
    for (let i = 0; i < lap.n; i++) this.add(lap.X[i], lap.Y[i], lap.Z[i], Math.max(lap.eL[i], lap.eR[i]));
    this.lapCount = lap.n;
  }

  /** The pit lane's points join the index. */
  addPit(pit: PitModel): void {
    this.pit = pit;
    for (let k = 0; k < pit.n; k++) this.add(pit.X[k], pit.Y[k], pit.Z[k], Math.max(pit.inner(), pit.outer(k)) - 0.5);
  }

  private add(x: number, y: number, z: number, h: number): void {
    const i = this.x.length;
    this.x.push(x);
    this.y.push(y);
    this.z.push(z);
    this.h.push(h);
    const k = RoadIndex.key(Math.floor(x / RoadIndex.CELL), Math.floor(z / RoadIndex.CELL));
    const c = this.cells.get(k);
    if (c) c.push(i);
    else this.cells.set(k, [i]);
    const b = this.bounds;
    b.minX = Math.min(b.minX, x);
    b.maxX = Math.max(b.maxX, x);
    b.minZ = Math.min(b.minZ, z);
    b.maxZ = Math.max(b.maxZ, z);
    b.minY = Math.min(b.minY, y);
    b.maxY = Math.max(b.maxY, y);
  }

  private static key(cx: number, cz: number): number {
    return (cx + 32768) * 65536 + (cz + 32768);
  }

  /** Calls f for every road point in the 3 × 3 buckets around (x, z), until it returns true. */
  private near(x: number, z: number, f: (i: number) => boolean | void): void {
    const cx = Math.floor(x / RoadIndex.CELL);
    const cz = Math.floor(z / RoadIndex.CELL);
    for (let dx = -1; dx <= 1; dx++)
      for (let dz = -1; dz <= 1; dz++) {
        const c = this.cells.get(RoadIndex.key(cx + dx, cz + dz));
        if (c) for (const i of c) if (f(i) === true) return;
      }
  }

  /** The nearest lap point and its distance (m). */
  nearestLap(x: number, z: number): { i: number; d: number } {
    let best = Infinity;
    let bi = -1;
    this.near(x, z, (a) => {
      if (a >= this.lapCount) return;
      const d = (this.x[a] - x) ** 2 + (this.z[a] - z) ** 2;
      if (d < best) {
        best = d;
        bi = a;
      }
    });
    if (bi < 0)
      for (let a = 0; a < this.lapCount; a++) {
        const d = (this.x[a] - x) ** 2 + (this.z[a] - z) ** 2;
        if (d < best) {
          best = d;
          bi = a;
        }
      }
    return { i: bi, d: Math.sqrt(best) };
  }

  /** On a road's asphalt (within `margin` m of it)? Each lap point's own left and right edges; the lane's width. */
  onRoad(x: number, z: number, margin = 1, lapOnly = false): boolean {
    const lap = this.lap;
    let hit = false;
    this.near(x, z, (a) => {
      const dx = x - this.x[a];
      const dz = z - this.z[a];
      if (a >= this.lapCount) {
        if (lapOnly) return;
        const lim = this.h[a] + margin;
        hit = dx * dx + dz * dz < lim * lim;
      } else {
        const along = dx * lap.TX[a] + dz * lap.TZ[a];
        const lateral = dx * lap.NX[a] + dz * lap.NZ[a];
        hit = Math.abs(along) <= 1.6 && lateral < lap.eL[a] + margin && lateral > -lap.eR[a] - margin;
      }
      return hit;
    });
    return hit;
  }

  /** On the pit lane (within half a metre)? */
  onPit(x: number, z: number): boolean {
    let hit = false;
    this.near(x, z, (a) => {
      if (a < this.lapCount) return;
      const lim = this.h[a] + 0.5;
      hit = (x - this.x[a]) ** 2 + (z - this.z[a]) ** 2 < lim * lim;
      return hit;
    });
    return hit;
  }

  /**
   * The road surface under or beside (x, z): its height (the lap's cross-section, or the lane's) and how far the
   * point is from that road's asphalt edge (m, negative on it). NaN height where no road is within 3 buckets.
   */
  surfaceNear(x: number, z: number): { y: number; fromEdge: number } {
    const lap = this.lap;
    let best = Infinity;
    let bi = -1;
    this.near(x, z, (a) => {
      const d = (this.x[a] - x) ** 2 + (this.z[a] - z) ** 2 - this.h[a] * this.h[a] * 0.25;
      if (d < best) {
        best = d;
        bi = a;
      }
    });
    if (bi < 0) return { y: NaN, fromEdge: Infinity };
    const dx = x - this.x[bi];
    const dz = z - this.z[bi];
    if (bi >= this.lapCount) return { y: this.y[bi], fromEdge: Math.hypot(dx, dz) - this.h[bi] };
    const lateral = dx * lap.NX[bi] + dz * lap.NZ[bi];
    const side = lateral >= 0 ? 1 : -1;
    const o = Math.abs(lateral);
    return { y: lap.surfaceAt(bi, x, z), fromEdge: o - lap.edge(bi, side) };
  }

  /** The lap's surface at its point nearest (x, z): the cross-section's height there, and how far (x, z) is from the
   *  asphalt edge (m, negative on it). */
  lapSurface(x: number, z: number): { y: number; fromEdge: number } {
    const lap = this.lap;
    const { i } = this.nearestLap(x, z);
    const lateral = (x - lap.X[i]) * lap.NX[i] + (z - lap.Z[i]) * lap.NZ[i];
    const side = lateral >= 0 ? 1 : -1;
    const o = Math.abs(lateral);
    return { y: lap.surfaceAt(i, x, z), fromEdge: o - lap.edge(i, side) };
  }

  /** The pit lane's surface nearest (x, z) within its buckets (NaN height where none): height, distance from its edge. */
  pitSurface(x: number, z: number): { y: number; fromEdge: number } {
    let best = Infinity;
    let bi = -1;
    this.near(x, z, (a) => {
      if (a < this.lapCount) return;
      const d = (this.x[a] - x) ** 2 + (this.z[a] - z) ** 2;
      if (d < best) {
        best = d;
        bi = a;
      }
    });
    return bi < 0 ? { y: NaN, fromEdge: Infinity } : { y: this.y[bi], fromEdge: Math.sqrt(best) - this.h[bi] };
  }

  /**
   * The highest a surface beside the roads may be at (x, z) so that no road has a step up at its edge: `under` each
   * road on it and for `flat` m past its edge, then rising at most `rise` per metre (Infinity: no road near).
   */
  capNear(x: number, z: number, under: number, rise: number, flat = 0): number {
    let cap = Infinity;
    for (const r of [this.lapSurface(x, z), this.pitSurface(x, z)])
      if (!Number.isNaN(r.y)) cap = Math.min(cap, r.y - under + rise * Math.max(0, r.fromEdge - flat));
    return cap;
  }

  /**
   * How far from the centreline (m, along the normal on `side`) lap point i meets another road (another part of
   * the lap, the pit lane): Infinity when nothing within `max`.
   */
  meetAt(i: number, side: number, from: number, max: number): number {
    const lap = this.lap;
    const nx = lap.NX[i] * side;
    const nz = lap.NZ[i] * side;
    const s0 = lap.S[i];
    for (let r = from; r <= max; r += 1) {
      const qx = lap.X[i] + nx * r;
      const qz = lap.Z[i] + nz * r;
      let hit = false;
      this.near(qx, qz, (a) => {
        if (a < this.lapCount && lap.loopDistance(lap.S[a], s0) < Math.max(30, 2 * r)) return;
        const lim = this.h[a] + 1.5;
        hit = (this.x[a] - qx) ** 2 + (this.z[a] - qz) ** 2 < lim * lim;
        return hit;
      });
      if (hit) return r;
    }
    return Infinity;
  }

  /** How far from the centreline (m, along the normal on `side`) lap point i meets the pit lane's asphalt. */
  pitAt(i: number, side: number, from: number, max: number): number {
    if (!this.pit) return Infinity;
    const lap = this.lap;
    for (let r = from; r <= max; r += 0.5) {
      const x = lap.X[i] + lap.NX[i] * side * r;
      const z = lap.Z[i] + lap.NZ[i] * side * r;
      const p = this.pitSurface(x, z);
      if (p.fromEdge < 0.6) return r;
    }
    return Infinity;
  }

  /** Is any road point within `r` m of (x, z) (its width not counted)? Any distance: every bucket it reaches. */
  anyWithin(x: number, z: number, r: number): boolean {
    const k = Math.ceil(r / RoadIndex.CELL);
    const cx = Math.floor(x / RoadIndex.CELL);
    const cz = Math.floor(z / RoadIndex.CELL);
    for (let dx = -k; dx <= k; dx++)
      for (let dz = -k; dz <= k; dz++)
        for (const a of this.cells.get(RoadIndex.key(cx + dx, cz + dz)) ?? []) if ((this.x[a] - x) ** 2 + (this.z[a] - z) ** 2 < r * r) return true;
    return false;
  }

  /** Every road point: x, y, z, half width (the ground grid stamps its distances from them). */
  forEachPoint(f: (x: number, y: number, z: number, h: number, lap: boolean) => void): void {
    for (let a = 0; a < this.x.length; a++) f(this.x[a], this.y[a], this.z[a], this.h[a], a < this.lapCount);
  }

  get pitLane(): PitModel | null {
    return this.pit;
  }
}
