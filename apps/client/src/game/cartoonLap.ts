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
  /** The dark road's edge past the painted line (m): the real asphalt's where measured, kept within
   *  EDGE_MIN..EDGE_EXTRA (on the real maps the asphalt ends at the line: drawn 1-1.6 m past it, the road came out
   *  wider than the real one and out of line with its run-offs). The asphalt goes on past it (RUNOFF_*). */
  EDGE_EXTRA_M: 0.6,
  EDGE_MIN_M: 0.1,
  /** Without measurements: the edge this far past the line (m). */
  EDGE_SYNTH_M: 0.5,
  /** The asphalt past the line (m, at least / at most, the real asphalt between), drawn as a light run-off band
   *  beyond the dark road. The shipped racing lines reach 0.6 m past the line, the outer wheels
   *  another metre: with the asphalt stopping at the edge above, the fastest bot ran onto the grass at the short
   *  GP's turn 13 and into the sand (ailap, 2026-12-04: a reset at 2520 m). */
  RUNOFF_MIN_M: 1.0,
  RUNOFF_MAX_M: 1.6,
  /** How fast an edge may widen or narrow (m per point, 2.5 m): ~1 m over 20 m. */
  EDGE_RATE_M: 0.12,
  /** A painted line: spikes shorter than this many points either side are ignored (a junction's mouth), and it
   *  moves at most this much per point. */
  LINE_MEDIAN: 4,
  LINE_RATE_M: 0.05,
  /** A measured line as drawn: averaged over ± this many points. */
  LINE_EASE: 6,
  /** A measured painted line further than this past the real asphalt (m) is an opening, not a line. */
  LINE_OVER_ASPHALT_M: 0.5,
  /** Synthetic kerbs: corners tighter than this (m) get them, this wide from the line (m). */
  KERB_RADIUS_M: 260,
  KERB_W_M: 1.5,
  /** Kerbs run along the painted line: from just inside it (m) out to their measured width, at least / at most
   *  (measured offsets of their own drifted off the line: kerbs that did not follow it). */
  KERB_UNDER_LINE_M: 0.15,
  KERB_MIN_W_M: 0.9,
  KERB_MAX_W_M: 2.5,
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
  /** Asphalt edges, the dark road's edges and painted lines, left / right (m from the centreline). */
  readonly eL: Float64Array;
  readonly eR: Float64Array;
  readonly dL: Float64Array;
  readonly dR: Float64Array;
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
    designed = false,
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
    if (designed) {
      // a fair line: the traced centreline's small kinks eased out over ±10 m (smoothed twice over, 2S - S²: the
      // corners keep their place to a few centimetres, where a plain average cut La Source by a metre)
      for (const a of [X, Z]) {
        const s = loopAverage(a, 4);
        const ss = loopAverage(s, 4);
        for (let i = 0; i < n; i++) a[i] = 2 * s[i] - ss[i];
      }
    }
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

    // the painted lines. Measured: where the layout's line lies past the real asphalt it is an opening (a junction,
    // a run-off), and the line runs on straight across it from the line either side, lightly eased (smoothing with
    // limited rates let it flare out over the grass at every opening). Not measured: spikes ignored (a median),
    // limited in how fast they move, eased.
    const asphL = data ? up(data.asphL) : null;
    const asphR = data ? up(data.asphR) : null;
    const line = (raw: Float64Array, asph: Float64Array | null) => {
      if (!asph) return loopAverage(rateLimited(rateLimited(median(raw, LAP.LINE_MEDIAN * UP), LAP.LINE_RATE_M, true), LAP.LINE_RATE_M, false), UP);
      return loopAverage(
        median(
          bridged(raw, (i) => raw[i] <= asph[i] + LAP.LINE_OVER_ASPHALT_M),
          UP,
        ),
        UP,
      );
    };
    const limL = line(up(td.limitL ?? td.widthL), asphL);
    const limR = line(up(td.limitR ?? td.widthR), asphR);
    // what is drawn (the painted line, the kerbs on it, the dark road's edge) follows the measured line averaged over
    // ±15 m: it jogged 0.8 m in 5 m where Spa's pit exit merges. (Rate-limited as the unmeasured lines, a widening let
    // the line down 2 cm a metre: 2-3 m outside the real one for 200 m after La Source, under the pit lane.) The
    // asphalt and the camber keep the line as measured (the camber is the edge's height over its offset: smoothed,
    // Zandvoort's banking came out steeper and a parked car slid 6 m down it).
    const drawn = (lim: Float64Array, asph: Float64Array | null) =>
      designed ? loopAverage(loopAverage(median(lim, 12), 12), 12) : asph ? loopAverage(lim, LAP.LINE_EASE) : lim;
    const drawL = drawn(limL, asphL);
    const drawR = drawn(limR, asphR);
    // the dark road's edges from the lines (the real asphalt where measured, within EDGE_MIN..EDGE_EXTRA past the line)
    const edgeRaw = (lim: Float64Array, asph: Float64Array | null) =>
      lim.map((l, i) => (asph ? Math.max(l + LAP.EDGE_MIN_M, Math.min(asph[i], l + LAP.EDGE_EXTRA_M)) : l + LAP.EDGE_SYNTH_M));
    const eL = rateLimited(edgeRaw(drawL, asphL), LAP.EDGE_RATE_M, true);
    const eR = rateLimited(edgeRaw(drawR, asphR), LAP.EDGE_RATE_M, true);
    // the inside edge short of the corner's centre (an offset past it folds the road over itself), by the sharpest
    // local curvature (a junction can turn 120° in two points); the asphalt's too
    const capL = new Float64Array(n).fill(Infinity);
    const capR = new Float64Array(n).fill(Infinity);
    for (let i = 0; i < n; i++) {
      let kl = 0;
      let kr = 0;
      for (let j = -2 * UP; j <= 2 * UP; j++) {
        const k = (localK[(i + j + n) % n] + this.K[i]) / 2;
        kl = Math.max(kl, k, this.K[i]);
        kr = Math.max(kr, -k, -this.K[i]);
      }
      if (kl > 1e-4) eL[i] = Math.min(eL[i], (capL[i] = 0.8 / kl));
      if (kr > 1e-4) eR[i] = Math.min(eR[i], (capR[i] = 0.8 / kr));
    }
    this.dL = loopAverage(rateLimited(eL, LAP.EDGE_RATE_M, false), 1);
    this.dR = loopAverage(rateLimited(eR, LAP.EDGE_RATE_M, false), 1);
    this.lL = drawL.map((l, i) => Math.min(l, this.dL[i] - 0.15));
    this.lR = drawR.map((l, i) => Math.min(l, this.dR[i] - 0.15));
    // the asphalt: as the dark road, within RUNOFF_MIN..RUNOFF_MAX past the line, never inside the dark road
    const outer = (lim: Float64Array, asph: Float64Array | null, cap: Float64Array, e: Float64Array) => {
      const raw = lim.map((l, i) => Math.min(cap[i], asph ? Math.max(l + LAP.RUNOFF_MIN_M, Math.min(asph[i], l + LAP.RUNOFF_MAX_M)) : l + LAP.RUNOFF_MAX_M));
      return loopAverage(rateLimited(rateLimited(raw, LAP.EDGE_RATE_M, true), LAP.EDGE_RATE_M, false), 1).map((v, i) => Math.max(e[i], v));
    };
    // (a designed circuit: the same widths past its own even line)
    this.eL = outer(designed ? drawL : limL, designed ? null : asphL, capL, this.dL);
    this.eR = outer(designed ? drawR : limR, designed ? null : asphR, capR, this.dR);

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

  /** Measured kerbs: runs of at least 7.5 m along the painted line, their measured reach past it eased along each run. */
  private measuredKerb(from: Float64Array, to: Float64Array, line: Float64Array): KerbSide {
    const n = this.n;
    const raw = new Uint8Array(n).map((_, i) => (to[i] - from[i] >= 0.5 && from[i] > 0 ? 1 : 0));
    const on = cleanRuns(raw, 3 * LAP.UP, 1);
    const f = new Float64Array(n);
    const t = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      if (!on[i]) continue;
      // how far it reaches past the line, over the run around this point
      let reach = 0;
      let c = 0;
      for (let j = -3; j <= 3; j++) {
        const k = (i + j + n) % n;
        if (!raw[k]) continue;
        reach += to[k] - line[k];
        c++;
      }
      f[i] = line[i] - LAP.KERB_UNDER_LINE_M;
      t[i] = line[i] + Math.min(LAP.KERB_MAX_W_M, Math.max(LAP.KERB_MIN_W_M, c ? reach / c : LAP.KERB_W_M));
    }
    // the outer edge eased (the inner one is the line's own)
    const tt = loopAverage(t, 2);
    return { on, from: f.map((v, i) => (on[i] ? v : 0)), to: tt.map((v, i) => (on[i] ? Math.max(v, f[i] + LAP.KERB_MIN_W_M) : 0)) };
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

  /** The dark road's edge on `side` of point i (m): the light run-off band runs on from it to edge(). */
  darkEdge(i: number, side: number): number {
    return side > 0 ? this.dL[i] : this.dR[i];
  }

  limit(i: number, side: number): number {
    return side > 0 ? this.lL[i] : this.lR[i];
  }

  /** The road surface's height at offset `o` (m) on `side` of point i: its cross slope runs to 2 m past the edge. */
  heightAt(i: number, side: number, o: number): number {
    const s = side > 0 ? this.slopeL[i] : this.slopeR[i];
    return this.Y[i] + s * Math.min(Math.max(0, o), this.edge(i, side) + 2);
  }

  /**
   * The road surface's height at (x, z) near point i: its cross-section there and the next one towards (x, z),
   * blended by how far along it lies (the road's own quads). The cross-section at i alone was up to 20 cm off on
   * Spa's 17 % grades, and the run-off patches capped under it came up through the road in light grey blobs.
   */
  surfaceAt(i: number, x: number, z: number): number {
    const n = this.n;
    const dx = x - this.X[i];
    const dz = z - this.Z[i];
    const along = dx * this.TX[i] + dz * this.TZ[i];
    const lateral = dx * this.NX[i] + dz * this.NZ[i];
    const side = lateral >= 0 ? 1 : -1;
    const j = (i + (along >= 0 ? 1 : n - 1)) % n;
    const seg = Math.hypot(this.X[j] - this.X[i], this.Z[j] - this.Z[i]);
    const f = seg > 1e-6 ? Math.min(1, Math.abs(along) / seg) : 0;
    const oj = Math.abs((x - this.X[j]) * this.NX[j] + (z - this.Z[j]) * this.NZ[j]);
    return this.heightAt(i, side, Math.abs(lateral)) * (1 - f) + this.heightAt(j, side, oj) * f;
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

/** A loop's values with those not `ok` replaced by a straight run between the ok ones either side. */
function bridged(a: Float64Array, ok: (i: number) => boolean): Float64Array {
  const n = a.length;
  const out = Float64Array.from(a);
  const first = Array.from({ length: n }, (_, i) => i).find(ok);
  if (first === undefined) return out;
  for (let k = 0; k < n;) {
    const i = (first + k) % n;
    let gap = 1;
    while (gap < n && !ok((i + gap) % n)) gap++;
    const j = (i + gap) % n;
    for (let g = 1; g < gap; g++) out[(i + g) % n] = a[i] + ((a[j] - a[i]) * g) / gap;
    k += gap;
  }
  return out;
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
