/**
 * The lap of a cartoon circuit (cartoonPlan.ts): the layout's centreline resampled as a smooth curve, with its
 * asphalt edges, painted lines, camber, kerbs and walls. From the real map's measurements when the layout has them
 * (cartoonData.ts), from the layout's widths and corners alone when it has not.
 *
 * Every offset is smoothed with limited rates: the layout's widths jump where a run-off or a junction opens, and a
 * line or a kerb that followed them point by point zig-zagged ("lightning bolt" kerbs, a white line with notches).
 */
import type { TrackData } from '@apex/shared';
import type { CartoonData } from './cartoonData';
import { cleanRuns, loopAverage, rateLimited } from './cartoonMesh';

export const LAP = {
  /** Points per centreline point (the centreline is every 5 m: a smooth curve every 2.5 m). */
  UP: 2,
  /** Asphalt beyond the painted line (m): at most, and at least where the real map has grass close to it. The
   *  racing lines reach 0.6 m past the line at Spa, the outer wheels another metre. */
  EDGE_EXTRA_M: 1.6,
  EDGE_MIN_M: 1.0,
  /** How fast an edge may widen or narrow (m per point, 2.5 m): ~1 m over 20 m. */
  EDGE_RATE_M: 0.12,
  /** A painted line: spikes shorter than this many points either side are ignored (a junction's mouth), and it
   *  moves at most this much per point. */
  LINE_MEDIAN: 4,
  LINE_RATE_M: 0.05,
  /** Synthetic kerbs: corners tighter than this (m) get them, this wide from the line (m). */
  KERB_RADIUS_M: 260,
  KERB_W_M: 1.5,
  /** Measured kerbs: kept from (m inside the line) to at most (m wide). */
  KERB_INSIDE_M: 0.8,
  KERB_MAX_W_M: 3,
  /** Camber and banking (edge height over offset) at most: Zandvoort's banked corners are 18-19° (~0.33). */
  SLOPE_MAX: 0.36,
  /** A measured wall closer to the asphalt edge than this (m) is not one (a kerb's back, a fence post); one further
   *  than WALL_MAX_GAP_M is not the circuit's (a fence round a field); shorter than WALL_MIN_RUN points it is a
   *  fragment (seen from above, stray white dashes on the grass), gaps up to WALL_BRIDGE points between two ends
   *  that line up are closed. */
  WALL_MIN_GAP_M: 0.8,
  WALL_MAX_GAP_M: 30,
  WALL_MIN_RUN: 8,
  WALL_BRIDGE: 4,
} as const;

export interface KerbSide {
  on: Uint8Array;
  from: Float64Array;
  to: Float64Array;
}

export class LapModel {
  readonly n: number;
  readonly X: Float64Array;
  readonly Y: Float64Array;
  readonly Z: Float64Array;
  /** Lap distance (m). */
  readonly S: Float64Array;
  /** Unit tangent and the left normal (shared/track.ts gateSide: (tz, -tx)). */
  readonly TX: Float64Array;
  readonly TZ: Float64Array;
  readonly NX: Float64Array;
  readonly NZ: Float64Array;
  /** Signed curvature (1/m, + = turning left), over ±15 m. */
  readonly K: Float64Array;
  /** Asphalt edges and painted lines, left / right (m from the centreline). */
  readonly eL: Float64Array;
  readonly eR: Float64Array;
  readonly lL: Float64Array;
  readonly lR: Float64Array;
  /** Cross slope (m per m, + = the road rises outwards) on each side. */
  readonly slopeL: Float64Array;
  readonly slopeR: Float64Array;
  /** Kerbs on each side; null: none measured (the plan puts them in the corners). */
  readonly kerbs: [KerbSide, KerbSide] | null;
  /** Wall front faces measured on each side (m from the centreline; NaN none); null: none measured. */
  readonly walls: [Float64Array, Float64Array] | null;

  constructor(
    readonly td: TrackData,
    data: CartoonData | null,
  ) {
    const UP = LAP.UP;
    const cl = td.centerline;
    const n0 = cl.length / 3;
    const n = (this.n = n0 * UP);
    const L = td.length;
    const cumS = td.cumS ?? [];
    this.X = new Float64Array(n);
    this.Y = new Float64Array(n);
    this.Z = new Float64Array(n);
    this.S = new Float64Array(n);
    // heights (the real road's when measured) smoothed over ~10 m (1 4 6 4 1, twice): the short GP's junction
    // climbs 0.5 m in one point
    let y0 = data ? Float64Array.from(data.lapY) : new Float64Array(n0).map((_, i) => cl[i * 3 + 1]);
    for (let pass = 0; pass < 2; pass++) {
      const y1 = new Float64Array(n0);
      for (let i = 0; i < n0; i++) {
        const at = (d: number) => y0[(i + d + n0) % n0];
        y1[i] = (at(-2) + 4 * at(-1) + 6 * at(0) + 4 * at(1) + at(2)) / 16;
      }
      y0 = y1;
    }
    // Catmull-Rom through the points: straight 5 m pieces put a slope kink at every point (up to 3 % at Spa, a jolt
    // of 2 m/s at 250 km/h on every crest)
    const cr = (p0: number, p1: number, p2: number, p3: number, t: number) =>
      0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t);
    /** A per-point array of the layout, linear between its points. */
    const up = (a: ArrayLike<number>) => {
      const out = new Float64Array(n);
      for (let i = 0; i < n0; i++) for (let u = 0; u < UP; u++) out[i * UP + u] = a[i] + (a[(i + 1) % n0] - a[i]) * (u / UP);
      return out;
    };
    for (let i = 0; i < n0; i++) {
      const a = (i - 1 + n0) % n0;
      const b = (i + 1) % n0;
      const c = (i + 2) % n0;
      const seg = b === 0 ? L - (cumS[i] ?? 0) : (cumS[b] ?? 0) - (cumS[i] ?? 0);
      for (let u = 0; u < UP; u++) {
        const t = u / UP;
        const k = i * UP + u;
        this.X[k] = cr(cl[a * 3], cl[i * 3], cl[b * 3], cl[c * 3], t);
        this.Y[k] = cr(y0[a], y0[i], y0[b], y0[c], t);
        this.Z[k] = cr(cl[a * 3 + 2], cl[i * 3 + 2], cl[b * 3 + 2], cl[c * 3 + 2], t);
        this.S[k] = (cumS[i] ?? (i / n0) * L) + seg * t;
      }
    }
    const { X, Z } = this;
    this.TX = new Float64Array(n);
    this.TZ = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      const a = (i - 1 + n) % n;
      const b = (i + 1) % n;
      const l = Math.hypot(X[b] - X[a], Z[b] - Z[a]) || 1;
      this.TX[i] = (X[b] - X[a]) / l;
      this.TZ[i] = (Z[b] - Z[a]) / l;
    }
    this.NX = this.TZ;
    this.NZ = this.TX.map((v) => -v);
    const curvature = (span: number) => {
      const k = new Float64Array(n);
      for (let i = 0; i < n; i++) {
        const a = (i - span + n) % n;
        const b = (i + span) % n;
        const ds = Math.max(0.5, Math.hypot(X[b] - X[a], Z[b] - Z[a]));
        k[i] = ((this.TX[b] - this.TX[a]) * this.NX[i] + (this.TZ[b] - this.TZ[a]) * this.NZ[i]) / ds;
      }
      return k;
    };
    this.K = loopAverage(curvature(2 * UP), 3 * UP);
    const localK = curvature(1);

    // the painted lines: spikes ignored (a median), then limited in how fast they move, then eased
    const line = (raw: Float64Array) =>
      loopAverage(rateLimited(rateLimited(median(raw, LAP.LINE_MEDIAN * UP), LAP.LINE_RATE_M, true), LAP.LINE_RATE_M, false), UP);
    const limL = line(up(td.limitL ?? td.widthL));
    const limR = line(up(td.limitR ?? td.widthR));
    // the asphalt edges from the lines (the real asphalt where measured, within EDGE_MIN..EDGE_EXTRA past the line)
    const asphL = data ? up(data.asphL) : null;
    const asphR = data ? up(data.asphR) : null;
    const edgeRaw = (lim: Float64Array, asph: Float64Array | null) =>
      lim.map((l, i) => (asph ? Math.max(l + LAP.EDGE_MIN_M, Math.min(asph[i], l + LAP.EDGE_EXTRA_M)) : l + LAP.EDGE_EXTRA_M));
    const eL = rateLimited(edgeRaw(limL, asphL), LAP.EDGE_RATE_M, true);
    const eR = rateLimited(edgeRaw(limR, asphR), LAP.EDGE_RATE_M, true);
    // the inside edge short of the corner's centre (an offset past it folds the road over itself), by the sharpest
    // local curvature (a junction can turn 120° in two points)
    for (let i = 0; i < n; i++) {
      let kl = 0;
      let kr = 0;
      for (let j = -2 * UP; j <= 2 * UP; j++) {
        const k = (localK[(i + j + n) % n] + this.K[i]) / 2;
        kl = Math.max(kl, k, this.K[i]);
        kr = Math.max(kr, -k, -this.K[i]);
      }
      if (kl > 1e-4) eL[i] = Math.min(eL[i], 0.8 / kl);
      if (kr > 1e-4) eR[i] = Math.min(eR[i], 0.8 / kr);
    }
    this.eL = loopAverage(rateLimited(eL, LAP.EDGE_RATE_M, false), 1);
    this.eR = loopAverage(rateLimited(eR, LAP.EDGE_RATE_M, false), 1);
    this.lL = limL.map((l, i) => Math.min(l, this.eL[i] - 0.15));
    this.lR = limR.map((l, i) => Math.min(l, this.eR[i] - 0.15));

    // camber and banking: the measured edge height over the line's offset, a single odd measurement ignored (one at
    // Zandvoort's last corner put a 7 cm ridge across the road and spun the fastest bot)
    const slope = (cam: Float64Array | null, lim: Float64Array) =>
      cam
        ? loopAverage(
            median(
              cam.map((c, i) => Math.max(-LAP.SLOPE_MAX, Math.min(LAP.SLOPE_MAX, c / Math.max(1, lim[i])))),
              3 * UP,
            ),
            3 * UP,
          )
        : new Float64Array(n);
    this.slopeL = slope(data ? up(data.camL) : null, limL);
    this.slopeR = slope(data ? up(data.camR) : null, limR);

    this.kerbs = data ? [this.measuredKerb(up(data.kerbL), up(data.kerbLTo), this.lL), this.measuredKerb(up(data.kerbR), up(data.kerbRTo), this.lR)] : null;
    this.walls = data ? [this.measuredWall(up(data.wallL), this.eL), this.measuredWall(up(data.wallR), this.eR)] : null;
  }

  /** Measured kerbs: runs of at least 7.5 m, their inner and outer offsets eased along each run. */
  private measuredKerb(from: Float64Array, to: Float64Array, line: Float64Array): KerbSide {
    const n = this.n;
    const raw = new Uint8Array(n).map((_, i) => (to[i] - from[i] >= 0.5 && from[i] > 0 ? 1 : 0));
    const on = cleanRuns(raw, 3 * LAP.UP, 1);
    const f = new Float64Array(n);
    const t = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      if (!on[i]) continue;
      let sf = 0;
      let st = 0;
      let c = 0;
      for (let j = -3; j <= 3; j++) {
        const k = (i + j + n) % n;
        if (!raw[k]) continue;
        sf += from[k];
        st += to[k];
        c++;
      }
      const inner = c ? sf / c : line[i];
      const outer = c ? st / c : line[i] + LAP.KERB_W_M;
      f[i] = Math.max(inner, line[i] - LAP.KERB_INSIDE_M);
      t[i] = Math.min(Math.max(outer, f[i] + 0.9), f[i] + LAP.KERB_MAX_W_M);
    }
    return { on, from: loopAverage(f, 1).map((v, i) => (on[i] ? v : 0)), to: loopAverage(t, 1).map((v, i) => (on[i] ? v : 0)) };
  }

  /** Measured walls: clear of the asphalt and near it, short gaps closed, runs of at least 20 m, eased; NaN where none. */
  private measuredWall(raw: Float64Array, edge: Float64Array): Float64Array {
    const n = this.n;
    const w = Float64Array.from(raw);
    const ok = new Uint8Array(n).map((_, i) => (w[i] > edge[i] + LAP.WALL_MIN_GAP_M && w[i] < edge[i] + LAP.WALL_MAX_GAP_M ? 1 : 0));
    for (let i = 0; i < n; i++) {
      if (!ok[i] || ok[(i + 1) % n]) continue;
      let gap = 1;
      while (gap <= LAP.WALL_BRIDGE && !ok[(i + gap + 1) % n]) gap++;
      const j = (i + gap + 1) % n;
      if (gap > LAP.WALL_BRIDGE || !ok[j] || Math.abs(w[j] - w[i]) > 1.5) continue;
      for (let k = 1; k <= gap; k++) {
        const m = (i + k) % n;
        w[m] = w[i] + ((w[j] - w[i]) * k) / (gap + 1);
        ok[m] = 1;
      }
    }
    const on = cleanRuns(ok, LAP.WALL_MIN_RUN);
    // the distance is noisy point to point (a fence post, a gap in the wall): the median of the run around each
    // point, then eased (a wall that wobbled read as a scribble from above, and broke into dashes where it jumped)
    const mid = new Float64Array(n).fill(NaN);
    const win: number[] = [];
    for (let i = 0; i < n; i++) {
      if (!on[i]) continue;
      win.length = 0;
      for (let j = -4; j <= 4; j++) if (on[(i + j + n) % n]) win.push(w[(i + j + n) % n]);
      win.sort((p, q) => p - q);
      mid[i] = win[win.length >> 1];
    }
    const out = new Float64Array(n).fill(NaN);
    for (let i = 0; i < n; i++) {
      if (!on[i]) continue;
      let s = 0;
      let c = 0;
      for (let j = -3; j <= 3; j++) {
        const k = (i + j + n) % n;
        if (!on[k]) continue;
        s += mid[k];
        c++;
      }
      out[i] = Math.max(s / c, edge[i] + LAP.WALL_MIN_GAP_M);
    }
    return out;
  }

  edge(i: number, side: number): number {
    return side > 0 ? this.eL[i] : this.eR[i];
  }

  limit(i: number, side: number): number {
    return side > 0 ? this.lL[i] : this.lR[i];
  }

  /** The road surface's height at offset `o` (m) on `side` of point i: its cross slope runs to 2 m past the edge. */
  heightAt(i: number, side: number, o: number): number {
    const s = side > 0 ? this.slopeL[i] : this.slopeR[i];
    return this.Y[i] + s * Math.min(Math.max(0, o), this.edge(i, side) + 2);
  }

  /** Corner radius (m) at point i. */
  radius(i: number): number {
    return 1 / Math.max(1e-5, Math.abs(this.K[i]));
  }

  /** Distance along the lap between two lap distances (m), the short way round. */
  loopDistance(a: number, b: number): number {
    const L = this.td.length;
    const d = Math.abs(a - b) % L;
    return Math.min(d, L - d);
  }
}

/** Median over ±r points of a closed loop. */
function median(a: Float64Array, r: number): Float64Array {
  const n = a.length;
  const out = new Float64Array(n);
  const win = new Float64Array(2 * r + 1);
  for (let i = 0; i < n; i++) {
    for (let j = -r; j <= r; j++) win[j + r] = a[(i + j + n) % n];
    win.sort();
    out[i] = win[r];
  }
  return out;
}
