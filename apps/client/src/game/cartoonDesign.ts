/**
 * The surroundings of a designed circuit (cartoonPlan.ts; styleOf().designed): everything from the road's edge to
 * just past the barriers, as strips that run along the lap. Traced cell by cell from the real map's grid they came
 * out as blobs, dotted fragments and broken walls; here the measurements only say how wide each thing is, and the
 * widths are cleaned (short bits dropped) and eased over ~70 m, so every edge is a smooth line beside the road.
 *
 * Out from the road on each side: asphalt run-off, gravel, grass, the barrier (continuous but for the pit lane's
 * mouths), and a bank down to the ground behind it. The heights follow the real ground, eased along the lap.
 */
import { GROUND, gridHeight, gridType, type CartoonData } from './cartoonData';
import type { LapModel } from './cartoonLap';
import { MeshBuilder, PALETTE, cleanRuns, loopAverage, mix3, noise2, shade } from './cartoonMesh';
import type { RoadIndex } from './cartoonRoads';

export const DESIGN = {
  /** How far out the real surfaces are read (m). */
  SCAN_M: 34,
  /** Run-offs shorter than this many points (2.5 m each) or narrower than this (m) are dropped. */
  MIN_RUN: 18,
  MIN_W_M: 2.5,
  /** On a straight (no corner tighter than this (m) within ± this many points): asphalt beside it at most (m); the
   *  real map's service roads there read as a belly beside the start straight. */
  STRAIGHT_R_M: 450,
  STRAIGHT_PTS: 36,
  STRAIGHT_W_M: 3,
  /** Widths: median over ± points, then averaged over ± points, twice. */
  MEDIAN: 14,
  EASE: 14,
  /** The barrier: past the run-off (m); from the road with no run-off (m); at most from the road (m). */
  WALL_PAST_M: 2.5,
  WALL_PLAIN_M: 7,
  WALL_MAX_M: 38,
  /** Grass behind the barrier (m), then the bank: its width and drop (m). */
  BEHIND_M: 2.5,
  BANK_W_M: 5,
  BANK_DROP_M: 2.5,
  /** The ground beside the road rises or falls from its edge at most this much per metre. */
  SLOPE: 0.1,
  /** Closer to another road than this past its own edge (m): no barrier (the pit lane's mouths). */
  MOUTH_M: 1.6,
} as const;

/** Heights beside the road are kept every this many metres. */
const H_STEP_M = 3;
const H_COLS = 18;

interface Side {
  /** Outer edges of the asphalt run-off and the gravel, the barrier (NaN: none), the grass (m from the centreline). */
  asphalt: Float64Array;
  gravel: Float64Array;
  wall: Float64Array;
  grass: Float64Array;
  /** Another road is close on this side: no bank behind the grass. */
  tight: Uint8Array;
  /** Height over the road's edge at every H_STEP_M out from it (n × H_COLS). */
  dh: Float32Array;
}

export class Design {
  private readonly sides: [Side, Side];

  constructor(
    private readonly lap: LapModel,
    roads: RoadIndex,
    data: CartoonData,
  ) {
    this.sides = [this.plan(roads, data, 1), this.plan(roads, data, -1)];
  }

  /** The barriers' lines, left and right (m from the centreline; NaN: none). */
  get walls(): [Float64Array, Float64Array] {
    return [this.sides[0].wall, this.sides[1].wall];
  }

  private of(side: number): Side {
    return this.sides[side > 0 ? 0 : 1];
  }

  /** The surface's height at `o` m from the centreline on `side` of point i. */
  heightAt(i: number, side: number, o: number): number {
    const { lap } = this;
    const e = lap.edge(i, side);
    if (o <= e) return lap.heightAt(i, side, o);
    const f = Math.min(H_COLS - 1.001, (o - e) / H_STEP_M);
    const c = Math.floor(f);
    const dh = this.of(side).dh;
    return lap.heightAt(i, side, e) + dh[i * H_COLS + c] * (1 - (f - c)) + dh[i * H_COLS + c + 1] * (f - c);
  }

  /** Inside the barriers (`margin` m past them) at lap point i, `lateral` m left of the centreline? */
  within(i: number, lateral: number, margin: number): boolean {
    const s = this.of(lateral);
    const w = Number.isNaN(s.wall[i]) ? s.grass[i] : s.wall[i];
    return Math.abs(lateral) < w + margin;
  }

  private plan(roads: RoadIndex, data: CartoonData, side: number): Side {
    const D = DESIGN;
    const { lap } = this;
    const { n, X, Z, NX, NZ, K } = lap;
    const at = (i: number, o: number): [number, number] => [X[i] + NX[i] * side * o, Z[i] + NZ[i] * side * o];

    // how far out there is room: half way to another part of the lap, up to the pit lane, short of the corner's centre
    const room = new Float64Array(n);
    const tight = new Uint8Array(n);
    for (let i = 0; i < n; i++) {
      const e = lap.edge(i, side);
      const meet = roads.meetAt(i, side, e + 0.5, e + D.WALL_MAX_M * 2) - e;
      const pit = roads.pitAt(i, side, e, e + D.WALL_MAX_M + 8) - e;
      tight[i] = pit < D.WALL_MAX_M + 8 || meet < D.WALL_MAX_M * 2 ? 1 : 0;
      let k = 0;
      for (let j = -8; j <= 8; j++) k = Math.max(k, K[(i + j + n) % n] * side);
      room[i] = Math.max(0, Math.min(D.WALL_MAX_M + 4, pit < Infinity ? pit - 0.3 : meet / 2, k > 1e-4 ? 0.8 / k - e : Infinity));
    }
    const space = loopAverage(slidingMin(room, 10), 10).map((v, i) => Math.min(v, room[i]));

    // the real run-off beside the road: asphalt first, then gravel or sand, up to the first 3 m of grass
    const rawA = new Float64Array(n);
    const rawG = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      const e = lap.edge(i, side);
      let a = 0;
      let g = 0;
      let grass = 0;
      for (let d = 1; d <= D.SCAN_M && grass < 3; d++) {
        const t = gridType(data.fine, ...at(i, e + d));
        if (t === GROUND.asphalt || t === GROUND.curb) {
          if (g === 0) a = d;
          else g = d;
          grass = 0;
        } else if (t === GROUND.gravel || t === GROUND.sand) {
          g = d;
          grass = 0;
        } else grass++;
      }
      let straight = true;
      for (let j = -D.STRAIGHT_PTS; j <= D.STRAIGHT_PTS && straight; j += 2) straight = lap.radius((i + j + n) % n) > D.STRAIGHT_R_M;
      if (straight) a = Math.min(a, D.STRAIGHT_W_M);
      rawA[i] = a;
      rawG[i] = g > a ? g - a : 0;
    }
    const tidy = (raw: Float64Array): Float64Array => {
      const med = loopMedian(raw, D.MEDIAN);
      const on = cleanRuns(
        new Uint8Array(n).map((_, i) => (med[i] >= D.MIN_W_M ? 1 : 0)),
        D.MIN_RUN,
      );
      return loopAverage(
        loopAverage(
          med.map((v, i) => (on[i] ? v : 0)),
          D.EASE,
        ),
        D.EASE,
      );
    };
    const wA = tidy(rawA);
    const wG = tidy(rawG);

    // the barrier: the real one where there is one, else past the run-off; eased, and clear of the run-off
    const real = lap.walls?.[side > 0 ? 0 : 1];
    const want = new Float64Array(n).map((_, i) => {
      const e = lap.edge(i, side);
      const runoff = wA[i] + wG[i];
      const plain = runoff > 1 ? runoff + D.WALL_PAST_M : D.WALL_PLAIN_M;
      const w = real && !Number.isNaN(real[i]) ? real[i] - e : plain;
      return Math.min(D.WALL_MAX_M, Math.max(w, plain - 2));
    });
    const eased = loopAverage(loopAverage(loopMedian(want, D.MEDIAN), D.EASE), D.EASE);

    const out: Side = {
      asphalt: new Float64Array(n),
      gravel: new Float64Array(n),
      wall: new Float64Array(n),
      grass: new Float64Array(n),
      tight,
      dh: new Float32Array(n * H_COLS),
    };
    for (let i = 0; i < n; i++) {
      const e = lap.edge(i, side);
      const s = space[i];
      const wall = Math.min(Math.max(eased[i], wA[i] + wG[i] + 1), s - 0.6);
      const inside = Math.max(0, Math.min(s, wall - 0.5));
      out.asphalt[i] = e + Math.min(wA[i], inside);
      out.gravel[i] = e + Math.min(wA[i] + wG[i], inside);
      out.wall[i] = s < D.MOUTH_M ? NaN : e + wall;
      out.grass[i] = e + Math.min(s, wall + D.BEHIND_M);
    }

    // heights: the real ground's over the road's edge, no steeper than SLOPE, eased along the lap
    for (let c = 1; c < H_COLS; c++) {
      const d = c * H_STEP_M;
      const h = new Float64Array(n);
      for (let i = 0; i < n; i++) {
        const e = lap.edge(i, side);
        const [x, z] = at(i, e + d);
        const f = gridHeight(data.fine, x, z);
        const y = Number.isNaN(f) ? gridHeight(data.coarse, x, z) : f;
        h[i] = Number.isNaN(y) ? 0 : Math.max(-D.SLOPE * d, Math.min(D.SLOPE * d, y - lap.heightAt(i, side, e)));
      }
      const s = loopAverage(loopAverage(h, 6), 6);
      for (let i = 0; i < n; i++) out.dh[i * H_COLS + c] = s[i];
    }
    return out;
  }

  /** The strips: asphalt run-off, gravel, and the grass with its bank (drawn and collided as they are). */
  build(seed: number): { asphalt: MeshBuilder; gravel: MeshBuilder; grass: MeshBuilder } {
    const D = DESIGN;
    const asphalt = new MeshBuilder();
    const gravel = new MeshBuilder();
    const grass = new MeshBuilder();
    const { lap } = this;
    for (const side of [1, -1]) {
      const s = this.of(side);
      const edge = (i: number) => lap.edge(i, side);
      const tone = (i: number, o: number) => noise2((lap.X[i] + o) / 14, (lap.Z[i] - o) / 14, seed + 91);
      this.strip(
        asphalt,
        side,
        (i) => edge(i) - 0.05,
        (i) => s.asphalt[i],
        0.3,
        -0.012,
        (i, o) => shade(PALETTE.apron, 0.96 + 0.07 * tone(i, o)),
      );
      this.strip(
        gravel,
        side,
        (i) => s.asphalt[i] - 0.05,
        (i) => s.gravel[i],
        0.3,
        -0.02,
        (i, o) => mix3(PALETTE.gravel, PALETTE.gravelDark, tone(i, o) * 0.6),
      );
      this.strip(
        grass,
        side,
        (i) => s.gravel[i] - 0.05,
        (i) => s.grass[i],
        0.1,
        -0.03,
        (i, o) => shade(PALETTE.verge, 0.97 + 0.06 * tone(i, o)),
      );
      this.bank(grass, side, D.BANK_W_M, D.BANK_DROP_M);
    }
    return { asphalt, gravel, grass };
  }

  /** One strip between two offsets, wherever it is at least `min` wide, in columns of 3 m at most. */
  private strip(
    m: MeshBuilder,
    side: number,
    inner: (i: number) => number,
    outer: (i: number) => number,
    min: number,
    lift: number,
    colour: (i: number, o: number) => readonly number[],
  ): void {
    const { n, X, Z, NX, NZ } = this.lap;
    const COLS = 8;
    const on = (i: number) => outer(i) - inner(i) >= min;
    const first = new Int32Array(n).fill(-1);
    const row = (i: number) => {
      if (first[i] >= 0) return first[i];
      first[i] = m.count;
      const a = inner(i);
      const b = Math.max(a, outer(i));
      for (let c = 0; c <= COLS; c++) {
        const o = a + ((b - a) * c) / COLS;
        m.v(X[i] + NX[i] * side * o, this.heightAt(i, side, o) + lift, Z[i] + NZ[i] * side * o, colour(i, o));
      }
      return first[i];
    };
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      if (!on(i) && !on(j)) continue;
      const a = row(i);
      const b = row(j);
      for (let c = 0; c < COLS; c++)
        if (side > 0) m.quad(a + c, b + c, b + c + 1, a + c + 1);
        else m.quad(a + c, a + c + 1, b + c + 1, b + c);
    }
  }

  /** The bank from the grass behind the barrier down into the ground (not towards another road). */
  private bank(m: MeshBuilder, side: number, width: number, drop: number): void {
    const { n, X, Z, NX, NZ } = this.lap;
    const s = this.of(side);
    const p = (i: number, o: number, y: number) => [X[i] + NX[i] * side * o, y, Z[i] + NZ[i] * side * o];
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      if (s.tight[i] || s.tight[j]) continue;
      const yi = this.heightAt(i, side, s.grass[i]) - 0.03;
      const yj = this.heightAt(j, side, s.grass[j]) - 0.03;
      m.face([p(i, s.grass[i], yi), p(j, s.grass[j], yj), p(j, s.grass[j] + width, yj - drop), p(i, s.grass[i] + width, yi - drop)], PALETTE.verge, side < 0);
    }
  }
}

/** Running minimum over ± r points of a closed loop. */
function slidingMin(a: Float64Array, r: number): Float64Array {
  const n = a.length;
  return a.map((_, i) => {
    let m = Infinity;
    for (let j = -r; j <= r; j++) m = Math.min(m, a[(i + j + n) % n]);
    return m;
  });
}

/** Running median over ± r points of a closed loop. */
export function loopMedian(a: Float64Array, r: number): Float64Array {
  const n = a.length;
  const w = new Float64Array(2 * r + 1);
  return a.map((_, i) => {
    for (let j = -r; j <= r; j++) w[j + r] = a[(i + j + n) % n];
    return w.sort()[r];
  });
}
