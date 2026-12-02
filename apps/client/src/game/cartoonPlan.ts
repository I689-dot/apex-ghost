/**
 * The website's cartoon circuits, planned from a layout's own data: its centreline (with heights), half widths,
 * painted limits, pit lane, grid and start line. Nothing is downloaded for the circuit itself: a layout's JSON is
 * 70-380 KB where the realistic maps were 19-32 MB each (+ 3.5 MB of forest), and those downloads were what kept a
 * race loading past the server's 45 s with three or four players on home connections (tools/e2e/crowd.mjs: 80-93 s
 * at 5 Mbit/s on Spa). The look follows the cartoon oval the user gave as a reference (RESOURCES/WEBSITE-ONLY, not
 * shipped): flat greens with mowing stripes, dark asphalt with white edge lines, red and white kerbs, tan gravel,
 * striped concrete barriers, black and yellow tyre walls, a white pit building with a terracotta roof, light blue
 * grandstand roofs, low-poly trees, the circuit on a floating island with rock cliffs, mountains and balloons.
 *
 * This module only computes: ribbons and grids as typed arrays, the collision meshes the physics uses and where the
 * props go. cartoonTrack.ts turns it into three.js meshes; tools/sim/cartoon.ts writes the collision for the bots'
 * lap check (ailap --collision), so the AI is checked on exactly what the browser builds. Deterministic: the same
 * layout gives the same circuit on every machine (online, everyone races the same walls).
 */
import type { Surface, TrackData } from '@apex/shared';

/* ------------------------------------------------------------------------------------------------ tunables --- */

export const CARTOON = {
  /** Asphalt beyond the painted line (m): the cars use it (the racing lines reach 0.6 m past the line at Spa, the
   *  outer wheels another metre: with 0.9 m they dropped onto the grass at 3.4 and 4.8 km and the bots spun). */
  EDGE_EXTRA_M: 1.6,
  /** Points of the cartoon road per centreline point (the centreline is every 5 m: a smooth curve every 2.5 m). */
  UP: 2,
  /** Asphalt run-off before the gravel on the outside of the tight corners (m from the edge). */
  APRON_M: 3,
  /** Kerb width from the painted line outwards (m), stripe length (m), corners tighter than this get kerbs (m). */
  KERB_W_M: 1.5,
  KERB_STRIPE_M: 1.8,
  KERB_RADIUS_M: 260,
  /** Kerb height at its outer edge (m): a ramp from the road, the wheels feel it, no step to trip on. */
  KERB_H_M: 0.035,
  /** The grass shoulder from the asphalt edge: a verge almost flush with the road (m wide, m lower at its outer
   *  edge), then a slope down to the ground (m wide, m lower at its foot). */
  VERGE_W_M: 2.5,
  VERGE_DROP_M: 0.07,
  SHOULDER_W_M: 3.5,
  SHOULDER_DROP_M: 0.5,
  /** The ground next to the roads, under their level (m). */
  TERRAIN_DROP_M: 0.25,
  /** Run-off from the asphalt edge to the barrier (m): straights, inside of corners, outside of tight corners. */
  RUNOFF_M: 7,
  RUNOFF_INSIDE_M: 5,
  RUNOFF_CORNER_M: 21,
  /** No barrier where another road is closer than this from the edge (m): a junction or the pit entry. */
  MIN_GAP_M: 2.6,
  /** Concrete barrier: height over the road (m), thickness (m), colour block length (m). */
  BARRIER_H_M: 1.05,
  BARRIER_T_M: 0.45,
  /** Pit lane half width (m), its garage side in the service zone (m), the garages' depth and height (m). */
  PIT_HALF_M: 3.6,
  PIT_BOX_M: 8.5,
  GARAGE_DEPTH_M: 15,
  GARAGE_H_M: 7.5,
  /** Ground grid around the roads: how far (m), cell size (m; a long layout gets coarser cells). */
  BAND_M: 120,
  CELL_M: 5,
  CELL_LONG_M: 8,
  /** The island's coarse ground: cell size (m) and how far it reaches past the roads (m, ± its noise). */
  ISLAND_CELL_M: 32,
  ISLAND_M: 330,
  /** Trees: no closer to an asphalt edge (m), at most this many, candidates every (m) near the roads / far. */
  TREE_CLEAR_M: 24,
  TREE_MAX: 13_000,
  TREE_STEP_M: 7,
  TREE_STEP_FAR_M: 15,
} as const;

/* ---------------------------------------------------------------------------------------------- the plan --- */

/** A mesh as flat arrays: positions (xyz), optional colours (rgb 0..1), triangle indices. */
export interface PlanMesh {
  positions: Float32Array;
  colors: Float32Array | null;
  indices: Uint32Array;
}

export interface PlanCollision {
  surface: Surface;
  positions: Float32Array;
  indices: Uint32Array;
}

export type LayerName = 'road' | 'pit' | 'kerb' | 'lines' | 'gravel' | 'shoulder' | 'terrain' | 'ground' | 'cliff' | 'barrier' | 'garage' | 'garageWall';

/** A grandstand: base centre, facing yaw (towards the track), length along it (m), rows. */
export interface StandPlan {
  x: number;
  y: number;
  z: number;
  /** Unit vector along the stand and the one towards the track. */
  ax: number;
  az: number;
  tx: number;
  tz: number;
  length: number;
}

export interface CartoonPlan {
  layers: Record<LayerName, PlanMesh>;
  collision: PlanCollision[];
  /** Trees: x, y, z, height (m), kind (0 pine, 1 round, 2 poplar), shade (0..1) per tree. */
  trees: Float32Array;
  /** Tyre stacks in front of the barriers at tight corners: x, y, z per stack. */
  tyres: Float32Array;
  /** Chevron boards behind tight corners and boards along the straights: x, y, z, yaw (facing the road), kind. */
  boards: Float32Array;
  /** Lamp posts along the pit straight: x, y, z, yaw. */
  lamps: Float32Array;
  stands: StandPlan[];
  /** The start gantry: the two post feet and the beam height (m). */
  gantry: { ax: number; ay: number; az: number; bx: number; by: number; bz: number; h: number } | null;
  /** Far props: mountains (x, y, z, radius, height) and balloons (x, y, z, size, colour seed). */
  mountains: Float32Array;
  balloons: Float32Array;
  /** The island's extent (for the camera's far plane and fog). */
  bounds: { minX: number; maxX: number; minZ: number; maxZ: number; minY: number; maxY: number };
  /** Ground height at (x, z) where the ground grid is (NaN outside it). */
  groundAt: (x: number, z: number) => number;
}

/* ---------------------------------------------------------------------------------------------- helpers --- */

class Buf {
  pos: number[] = [];
  col: number[] = [];
  idx: number[] = [];
  constructor(readonly coloured = true) {}
  v(x: number, y: number, z: number, c?: readonly number[]): number {
    this.pos.push(x, y, z);
    if (this.coloured) this.col.push(c ? c[0] : 1, c ? c[1] : 1, c ? c[2] : 1);
    return this.pos.length / 3 - 1;
  }
  tri(a: number, b: number, c: number): void {
    this.idx.push(a, b, c);
  }
  /** Quad a-b-c-d (counter-clockwise seen from the side it faces). */
  quad(a: number, b: number, c: number, d: number): void {
    this.idx.push(a, b, c, a, c, d);
  }
  mesh(): PlanMesh {
    return { positions: Float32Array.from(this.pos), colors: this.coloured ? Float32Array.from(this.col) : null, indices: Uint32Array.from(this.idx) };
  }
}

const hex = (h: number): [number, number, number] => [((h >> 16) & 255) / 255, ((h >> 8) & 255) / 255, (h & 255) / 255];
const mix3 = (a: readonly number[], b: readonly number[], t: number): [number, number, number] => [
  a[0] + (b[0] - a[0]) * t,
  a[1] + (b[1] - a[1]) * t,
  a[2] + (b[2] - a[2]) * t,
];
const shade = (c: readonly number[], f: number): [number, number, number] => [c[0] * f, c[1] * f, c[2] * f];
const smooth = (a: number, b: number, x: number): number => {
  const t = Math.min(1, Math.max(0, (x - a) / (b - a)));
  return t * t * (3 - 2 * t);
};

/** Deterministic hash noise (0..1), and smooth value noise over it. */
function hash2(x: number, z: number, seed: number): number {
  let h = (Math.imul(x | 0, 374761393) + Math.imul(z | 0, 668265263) + Math.imul(seed, 1442695041)) | 0;
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}
function noise2(x: number, z: number, seed: number): number {
  const x0 = Math.floor(x);
  const z0 = Math.floor(z);
  const fx = x - x0;
  const fz = z - z0;
  const u = fx * fx * (3 - 2 * fx);
  const w = fz * fz * (3 - 2 * fz);
  const a = hash2(x0, z0, seed);
  const b = hash2(x0 + 1, z0, seed);
  const c = hash2(x0, z0 + 1, seed);
  const d = hash2(x0 + 1, z0 + 1, seed);
  return a + (b - a) * u + (c - a) * w + (a - b - c + d) * u * w;
}
/** A seeded generator (mulberry32) for placements. */
function rng(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
function seedOf(id: string): number {
  let h = 2166136261;
  for (let i = 0; i < id.length; i++) h = Math.imul(h ^ id.charCodeAt(i), 16777619);
  return h >>> 0;
}

/* ------------------------------------------------------------------------------------------------ palette --- */

export const PALETTE = {
  asphalt: hex(0x3a3d43),
  asphaltLight: hex(0x44474e),
  pit: hex(0x463f55),
  line: hex(0xf1f1ee),
  kerbRed: hex(0xd8392d),
  kerbWhite: hex(0xf3f3f0),
  grass: hex(0x5a9431),
  grassDark: hex(0x4c8228),
  grassLight: hex(0x67a338),
  verge: hex(0x5f9b34),
  far: hex(0x497c27),
  gravel: hex(0xa3906a),
  gravelDark: hex(0x8e7c5a),
  barrier: hex(0xdfe3e8),
  barrierDark: hex(0x9aa3ad),
  barrierTop: hex(0xc4cad1),
  rockTop: hex(0x6e747d),
  rockBottom: hex(0x343a42),
  wall: hex(0xf2f1ec),
  roof: hex(0xc9673a),
  window: hex(0x2f5f86),
  doors: [hex(0xe0b52c), hex(0x2f6fb6), hex(0xd8392d), hex(0x3e9b5a), hex(0x8a4fb8), hex(0xf08a2c)],
} as const;

/* ------------------------------------------------------------------------------------------------ anchors --- */

/**
 * Points along every road (the lap every 2.5 m, the pit lane): position, unit tangent, slope, half width, lap
 * distance (-1 on the pit lane). A grid of buckets finds the ones near a point.
 */
class Anchors {
  x: number[] = [];
  y: number[] = [];
  z: number[] = [];
  tx: number[] = [];
  tz: number[] = [];
  slope: number[] = [];
  h: number[] = [];
  s: number[] = [];
  private cells = new Map<number, number[]>();
  static readonly CELL = 32;

  add(x: number, y: number, z: number, tx: number, tz: number, slope: number, h: number, s: number): void {
    const i = this.x.length;
    this.x.push(x);
    this.y.push(y);
    this.z.push(z);
    this.tx.push(tx);
    this.tz.push(tz);
    this.slope.push(slope);
    this.h.push(h);
    this.s.push(s);
    const k = Anchors.key(Math.floor(x / Anchors.CELL), Math.floor(z / Anchors.CELL));
    const c = this.cells.get(k);
    if (c) c.push(i);
    else this.cells.set(k, [i]);
  }

  static key(cx: number, cz: number): number {
    return (cx + 32768) * 65536 + (cz + 32768);
  }

  /** Calls f for every anchor in the 3 × 3 buckets around (x, z). */
  near(x: number, z: number, f: (i: number) => boolean | void): void {
    const cx = Math.floor(x / Anchors.CELL);
    const cz = Math.floor(z / Anchors.CELL);
    for (let dx = -1; dx <= 1; dx++)
      for (let dz = -1; dz <= 1; dz++) {
        const c = this.cells.get(Anchors.key(cx + dx, cz + dz));
        if (c) for (const i of c) if (f(i) === true) return;
      }
  }

  get length(): number {
    return this.x.length;
  }
}

/* ------------------------------------------------------------------------------------------------- planner --- */

export function planCartoon(td: TrackData): CartoonPlan {
  const C = CARTOON;
  const seed = seedOf(td.id);
  const cl = td.centerline;
  const n0 = cl.length / 3;
  const L = td.length;
  const cumS = td.cumS ?? [];
  // the lap resampled as a smooth curve, UP points per centreline point (2.5 m): straight 5 m pieces put a kink in
  // the road at every point, up to 3 % of slope at Spa, a jolt of 2 m/s at 250 km/h on every crest (the fastest bot
  // ran wide at Les Combes and Bruxelles); heights lightly smoothed first (a few centimetres)
  const UP = CARTOON.UP;
  const n = n0 * UP;
  const S = new Float64Array(n);
  const sAt = (i: number) => S[i];
  const loopD = (a: number, b: number) => {
    const d = Math.abs(a - b) % L;
    return Math.min(d, L - d);
  };
  const long = L > 12_000;

  /* ---------------------------------------------------------------- the lap: tangents, curvature, edges --- */
  const X = new Float64Array(n);
  const Y = new Float64Array(n);
  const Z = new Float64Array(n);
  const WL = new Float64Array(n);
  const WR = new Float64Array(n);
  const LLim = new Float64Array(n);
  const RLim = new Float64Array(n);
  {
    // heights smoothed over ~10 m (1 4 6 4 1, twice): the short GP's junction climbs 0.5 m in one point
    let y0 = new Float64Array(n0).map((_, i) => cl[i * 3 + 1]);
    for (let pass = 0; pass < 2; pass++) {
      const y1 = new Float64Array(n0);
      for (let i = 0; i < n0; i++) {
        const at = (d: number) => y0[(i + d + n0) % n0];
        y1[i] = (at(-2) + 4 * at(-1) + 6 * at(0) + 4 * at(1) + at(2)) / 16;
      }
      y0 = y1;
    }
    const limL0 = td.limitL ?? td.widthL;
    const limR0 = td.limitR ?? td.widthR;
    const cr = (p0: number, p1: number, p2: number, p3: number, t: number) =>
      0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t);
    for (let i = 0; i < n0; i++) {
      const a = (i - 1 + n0) % n0;
      const b = (i + 1) % n0;
      const c = (i + 2) % n0;
      const seg = b === 0 ? L - (cumS[i] ?? 0) : (cumS[b] ?? 0) - (cumS[i] ?? 0);
      for (let u = 0; u < UP; u++) {
        const t = u / UP;
        const k = i * UP + u;
        X[k] = cr(cl[a * 3], cl[i * 3], cl[b * 3], cl[c * 3], t);
        Y[k] = cr(y0[a], y0[i], y0[b], y0[c], t);
        Z[k] = cr(cl[a * 3 + 2], cl[i * 3 + 2], cl[b * 3 + 2], cl[c * 3 + 2], t);
        WL[k] = td.widthL[i] + (td.widthL[b] - td.widthL[i]) * t;
        WR[k] = td.widthR[i] + (td.widthR[b] - td.widthR[i]) * t;
        LLim[k] = limL0[i] + (limL0[b] - limL0[i]) * t;
        RLim[k] = limR0[i] + (limR0[b] - limR0[i]) * t;
        S[k] = (cumS[i] ?? (i / n0) * L) + seg * t;
      }
    }
  }
  const TX = new Float64Array(n);
  const TZ = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    const a = (i - 1 + n) % n;
    const b = (i + 1) % n;
    const dx = X[b] - X[a];
    const dz = Z[b] - Z[a];
    const l = Math.hypot(dx, dz) || 1;
    TX[i] = dx / l;
    TZ[i] = dz / l;
  }
  // left normal (shared/track.ts gateSide): (tz, -tx)
  const NX = TZ;
  const NZ = new Float64Array(n).map((_, i) => -TX[i]);
  // signed curvature (1/m, + = turning left), smoothed over ±15 m
  const rawK = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    const a = (i - 2 * UP + n) % n;
    const b = (i + 2 * UP) % n;
    const ds = Math.max(1, Math.hypot(X[b] - X[a], Z[b] - Z[a]));
    rawK[i] = ((TX[b] - TX[a]) * NX[i] + (TZ[b] - TZ[a]) * NZ[i]) / (ds / 2) / 2;
  }
  const K = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    let s = 0;
    for (let j = -3 * UP; j <= 3 * UP; j++) s += rawK[(i + j + n) % n];
    K[i] = s / (6 * UP + 1);
  }
  const limL = LLim;
  const limR = RLim;
  const EL = new Float64Array(n);
  const ER = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    EL[i] = Math.max(WL[i], limL[i]) + C.EDGE_EXTRA_M;
    ER[i] = Math.max(WR[i], limR[i]) + C.EDGE_EXTRA_M;
  }
  // a little smoothing, then the inside edge kept short of the corner's centre (an offset past it folds over)
  const smoothArr = (a: Float64Array, r: number) => {
    const out = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      let s = 0;
      for (let j = -r; j <= r; j++) s += a[(i + j + n) % n];
      out[i] = s / (2 * r + 1);
    }
    return out;
  };
  const eL = smoothArr(EL, UP);
  const eR = smoothArr(ER, UP);
  // the inside edge's limit from the sharpest local curvature (a junction can turn 120° in two points: the 30 m
  // average missed it and the road folded over itself at two heights)
  const localK = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    const a = (i - 1 + n) % n;
    const b = (i + 1) % n;
    const ds = Math.max(0.5, Math.hypot(X[b] - X[a], Z[b] - Z[a]));
    localK[i] = ((TX[b] - TX[a]) * NX[i] + (TZ[b] - TZ[a]) * NZ[i]) / ds;
  }
  for (let i = 0; i < n; i++) {
    let kl = 0;
    let kr = 0;
    for (let j = -2 * UP; j <= 2 * UP; j++) {
      const k = (localK[(i + j + n) % n] + K[i]) / 2;
      kl = Math.max(kl, k, K[i]);
      kr = Math.max(kr, -k, -K[i]);
    }
    if (kl > 1e-4) eL[i] = Math.min(eL[i], 0.8 / kl);
    if (kr > 1e-4) eR[i] = Math.min(eR[i], 0.8 / kr);
  }
  const lL = new Float64Array(n).map((_, i) => Math.min(limL[i], eL[i] - 0.15));
  const lR = new Float64Array(n).map((_, i) => Math.min(limR[i], eR[i] - 0.15));
  const edge = (i: number, side: number) => (side > 0 ? eL[i] : eR[i]);
  const limit = (i: number, side: number) => (side > 0 ? lL[i] : lR[i]);

  /* --------------------------------------------------------------------------------- the pit lane's points --- */
  const pl = td.pitLane;
  const pn = pl ? pl.points.length : 0;
  const PX = new Float64Array(pn);
  const PY = new Float64Array(pn);
  const PZ = new Float64Array(pn);
  const PTX = new Float64Array(pn);
  const PTZ = new Float64Array(pn);
  for (let k = 0; k < pn && pl; k++) [PX[k], PY[k], PZ[k]] = pl.points[k];
  for (let k = 0; k < pn; k++) {
    const a = Math.max(0, k - 1);
    const b = Math.min(pn - 1, k + 1);
    const l = Math.hypot(PX[b] - PX[a], PZ[b] - PZ[a]) || 1;
    PTX[k] = (PX[b] - PX[a]) / l;
    PTZ[k] = (PZ[b] - PZ[a]) / l;
  }

  /* -------------------------------------------------------------------------------------------- anchors --- */
  const an = new Anchors();
  const trackAnchors = n;
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    const ds = Math.max(0.5, Math.hypot(X[j] - X[i], Z[j] - Z[i]));
    an.add(X[i], Y[i], Z[i], TX[i], TZ[i], (Y[j] - Y[i]) / ds, Math.max(eL[i], eR[i]), sAt(i));
  }
  // the lane's own height where it runs on the circuit's asphalt (entry, exit): a hair under the road, so the
  // wheels on the circuit never ride a lane that sits a few centimetres above it
  const PH = new Float64Array(pn);
  const nearestTrack = (x: number, z: number): { i: number; d: number } => {
    let best = Infinity;
    let bi = -1;
    an.near(x, z, (a) => {
      if (a >= trackAnchors) return;
      const d = (an.x[a] - x) ** 2 + (an.z[a] - z) ** 2;
      if (d < best) {
        best = d;
        bi = a;
      }
    });
    if (bi < 0)
      for (let i = 0; i < n; i++) {
        const d = (X[i] - x) ** 2 + (Z[i] - z) ** 2;
        if (d < best) {
          best = d;
          bi = i;
        }
      }
    return { i: bi, d: Math.sqrt(best) };
  };
  const pitAway = new Float64Array(pn);
  const pitTrackDist = new Float64Array(pn);
  for (let k = 0; k < pn; k++) {
    const { i, d } = nearestTrack(PX[k], PZ[k]);
    pitTrackDist[k] = d;
    // and where it comes close to the track (the entry, the exit) it ramps to the track's height: Zandvoort's exit
    // runs a metre lower than the track a few metres from its edge, under the track's widened asphalt
    const gap = d - Math.max(eL[i], eR[i]) - C.PIT_HALF_M;
    PH[k] = PY[k] + (Y[i] - 0.015 - PY[k]) * (1 - smooth(0, 12, gap));
    // which side of the lane is away from the circuit: +1 its left
    const nx = PTZ[k];
    const nz = -PTX[k];
    pitAway[k] = (PX[k] - X[i]) * nx + (PZ[k] - Z[i]) * nz >= 0 ? 1 : -1;
  }
  // one side for the whole lane (its majority in the service zone): a lane never swaps sides
  if (pl && pn) {
    let sum = 0;
    for (let k = Math.max(0, pl.boxFrom); k <= Math.min(pn - 1, pl.boxTo); k++) sum += pitAway[k];
    pitAway.fill(sum >= 0 ? 1 : -1);
  }
  const boxFrom = pl ? pl.boxFrom : 0;
  const boxTo = pl ? pl.boxTo : -1;
  /** The lane's half widths at point k: towards the circuit, and on the garages' side (wider at the boxes). */
  const pitIn = () => C.PIT_HALF_M;
  const pitOut = (k: number) => {
    if (!pl) return C.PIT_HALF_M;
    const ramp = 8;
    const t = k < boxFrom ? smooth(boxFrom - ramp, boxFrom, k) : k > boxTo ? 1 - smooth(boxTo, boxTo + ramp, k) : 1;
    return C.PIT_HALF_M + (C.PIT_BOX_M - C.PIT_HALF_M) * t;
  };
  for (let k = 0; k < pn; k++) {
    const b = Math.min(pn - 1, k + 1);
    const ds = Math.max(0.5, Math.hypot(PX[b] - PX[k], PZ[b] - PZ[k]));
    an.add(PX[k], PH[k], PZ[k], PTX[k], PTZ[k], (PH[b] - PH[k]) / ds, Math.max(pitIn(), pitOut(k)) - 0.5, -1);
  }

  /**
   * How far from the centreline (m, along the normal on `side`) the lap at point i meets another road (another
   * part of the lap, the pit lane): Infinity when nothing within `max`.
   */
  const meetAt = (i: number, side: number, from: number, max: number): number => {
    const nx = NX[i] * side;
    const nz = NZ[i] * side;
    const s0 = sAt(i);
    for (let r = from; r <= max; r += 1) {
      const qx = X[i] + nx * r;
      const qz = Z[i] + nz * r;
      let hit = false;
      an.near(qx, qz, (a) => {
        if (an.s[a] >= 0 && loopD(an.s[a], s0) < Math.max(30, 2 * r)) return;
        const lim = an.h[a] + 1.5;
        if ((an.x[a] - qx) ** 2 + (an.z[a] - qz) ** 2 < lim * lim) {
          hit = true;
          return true;
        }
      });
      if (hit) return r;
    }
    return Infinity;
  };

  /** Is (x, z) on a road's asphalt (or within a metre of it)? Each lap point's own left and right edges. */
  const onRoad = (x: number, z: number, lap = false): boolean => {
    let hit = false;
    an.near(x, z, (a) => {
      const dx = x - an.x[a];
      const dz = z - an.z[a];
      if (a >= trackAnchors) {
        if (lap) return;
        const lim = an.h[a] + 1;
        if (dx * dx + dz * dz < lim * lim) hit = true;
      } else {
        const along = dx * an.tx[a] + dz * an.tz[a];
        const lateral = dx * an.tz[a] - dz * an.tx[a];
        if (Math.abs(along) <= 1.6 && lateral < eL[a] + 1 && lateral > -eR[a] - 1) hit = true;
      }
      return hit;
    });
    return hit;
  };
  const onTrack = (x: number, z: number) => onRoad(x, z, true);
  /** Is (x, z) on the pit lane? */
  const onPit = (x: number, z: number): boolean => {
    let hit = false;
    an.near(x, z, (a) => {
      if (a < trackAnchors) return;
      const lim = an.h[a] + 0.5;
      if ((x - an.x[a]) ** 2 + (z - an.z[a]) ** 2 < lim * lim) hit = true;
      return hit;
    });
    return hit;
  };

  /* ------------------------------------------------------------------------------- kerbs, run-off, barriers --- */
  const R = (i: number) => 1 / Math.max(1e-5, Math.abs(K[i]));
  const kerb = [new Uint8Array(n), new Uint8Array(n)]; // [left, right]
  const corner = new Uint8Array(n);
  for (let i = 0; i < n; i++) corner[i] = R(i) < C.KERB_RADIUS_M ? 1 : 0;
  for (let i = 0; i < n; i++)
    if (corner[i])
      for (let j = -2 * UP; j <= 2 * UP; j++) {
        kerb[0][(i + j + n) % n] = 1;
        kerb[1][(i + j + n) % n] = 1;
      }
  // runs of kerb shorter than 20 m are noise in the centreline
  for (const k of kerb)
    for (let i = 0; i < n; i++) {
      if (!k[i] || k[(i - 1 + n) % n]) continue;
      let len = 0;
      while (len < n && k[(i + len) % n]) len++;
      if (len < 4 * UP) for (let j = 0; j < len; j++) k[(i + j) % n] = 0;
    }

  const runoff = [new Float64Array(n), new Float64Array(n)];
  for (let i = 0; i < n; i++)
    for (const side of [1, -1]) {
      const outside = K[i] * side < 0;
      const r = R(i);
      const want = !outside ? (r < 400 ? C.RUNOFF_INSIDE_M : C.RUNOFF_M) : r < 70 ? C.RUNOFF_CORNER_M : r < 140 ? 17 : r < 260 ? 12 : C.RUNOFF_M;
      runoff[side > 0 ? 0 : 1][i] = want;
    }
  // the corner's run-off reaches before and after it (a running max), then eased in and out
  for (let s = 0; s < 2; s++) {
    const a = runoff[s];
    const m = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      let v = 0;
      for (let j = -6 * UP; j <= 6 * UP; j++) v = Math.max(v, a[(i + j + n) % n]);
      m[i] = v;
    }
    const sm = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      let v = 0;
      for (let j = -4 * UP; j <= 4 * UP; j++) v += m[(i + j + n) % n];
      sm[i] = v / (8 * UP + 1);
    }
    runoff[s] = sm;
  }
  // the barrier: at the run-off, or half way to another road that is closer; none where that road is too close
  const barrier = [new Float64Array(n).fill(NaN), new Float64Array(n).fill(NaN)];
  for (let s = 0; s < 2; s++) {
    const side = s === 0 ? 1 : -1;
    const raw = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      const e = edge(i, side);
      const want = runoff[s][i];
      const meet = meetAt(i, side, e + 0.5, e + want * 2 + 4);
      const gap = meet - e;
      raw[i] = !Number.isFinite(meet) ? e + want : gap < C.MIN_GAP_M ? NaN : e + Math.min(want, gap / 2);
    }
    for (let i = 0; i < n; i++) {
      if (Number.isNaN(raw[i])) continue;
      let v = 0;
      let c = 0;
      for (let j = -2 * UP; j <= 2 * UP; j++) {
        const r = raw[(i + j + n) % n];
        if (!Number.isNaN(r)) {
          v += r;
          c++;
        }
      }
      barrier[s][i] = Math.min(raw[i], v / c);
    }
    // never on a road: at a sharp junction the road leaving it passes where the barrier of the road before it would
    // stand (the short GP's link, the fastest bot stopped against it); a barrier point on any asphalt is dropped
    for (let i = 0; i < n; i++) {
      const b = barrier[s][i];
      if (Number.isNaN(b)) continue;
      const j = (i + 1) % n;
      const bj = Number.isNaN(barrier[s][j]) ? b : barrier[s][j];
      const x = X[i] + NX[i] * side * b;
      const z = Z[i] + NZ[i] * side * b;
      const xm = (x + X[j] + NX[j] * side * bj) / 2;
      const zm = (z + Z[j] + NZ[j] * side * bj) / 2;
      if (onRoad(x, z) || onRoad(xm, zm)) barrier[s][i] = NaN;
    }
  }

  /* --------------------------------------------------------------------------------------- the ground grid --- */
  let minX = Infinity;
  let maxX = -Infinity;
  let minZ = Infinity;
  let maxZ = -Infinity;
  let minY = Infinity;
  let maxY = -Infinity;
  for (let a = 0; a < an.length; a++) {
    minX = Math.min(minX, an.x[a]);
    maxX = Math.max(maxX, an.x[a]);
    minZ = Math.min(minZ, an.z[a]);
    maxZ = Math.max(maxZ, an.z[a]);
    minY = Math.min(minY, an.y[a]);
    maxY = Math.max(maxY, an.y[a]);
  }

  // the island's coarse height field: the roads' heights held, the rest relaxed between them (a smooth landscape)
  const IC = C.ISLAND_CELL_M;
  const ix0 = minX - C.BAND_M - C.ISLAND_M * 1.3;
  const iz0 = minZ - C.BAND_M - C.ISLAND_M * 1.3;
  const inx = Math.ceil((maxX + C.BAND_M + C.ISLAND_M * 1.3 - ix0) / IC) + 1;
  const inz = Math.ceil((maxZ + C.BAND_M + C.ISLAND_M * 1.3 - iz0) / IC) + 1;
  const field = new Float64Array(inx * inz);
  const fixedSum = new Float64Array(inx * inz);
  const fixedN = new Float64Array(inx * inz);
  for (let a = 0; a < an.length; a++) {
    const gx = Math.round((an.x[a] - ix0) / IC);
    const gz = Math.round((an.z[a] - iz0) / IC);
    fixedSum[gz * inx + gx] += an.y[a];
    fixedN[gz * inx + gx]++;
  }
  let meanY = 0;
  for (let a = 0; a < an.length; a++) meanY += an.y[a];
  meanY /= Math.max(1, an.length);
  for (let v = 0; v < field.length; v++) field[v] = fixedN[v] ? fixedSum[v] / fixedN[v] : meanY;
  // gentle rolling hills in the far ground, so the relaxed field is not a flat sheet
  const hill = (x: number, z: number) => (noise2(x / 420, z / 420, seed + 7) - 0.5) * 26 + (noise2(x / 150, z / 150, seed + 8) - 0.5) * 7;
  for (let it = 0; it < 260; it++)
    for (let gz = 1; gz < inz - 1; gz++)
      for (let gx = 1; gx < inx - 1; gx++) {
        const v = gz * inx + gx;
        if (fixedN[v]) continue;
        const avg = (field[v - 1] + field[v + 1] + field[v - inx] + field[v + inx]) / 4;
        field[v] += 1.85 * (avg - field[v]);
      }
  const fieldAt = (x: number, z: number): number => {
    const fx = Math.min(inx - 1.001, Math.max(0, (x - ix0) / IC));
    const fz = Math.min(inz - 1.001, Math.max(0, (z - iz0) / IC));
    const gx = Math.floor(fx);
    const gz = Math.floor(fz);
    const u = fx - gx;
    const w = fz - gz;
    const v = gz * inx + gx;
    return field[v] * (1 - u) * (1 - w) + field[v + 1] * u * (1 - w) + field[v + inx] * (1 - u) * w + field[v + inx + 1] * u * w;
  };

  // the fine grid near the roads: distance to the nearest road point and which one
  const cell = long ? C.CELL_LONG_M : C.CELL_M;
  const band = C.BAND_M;
  const gx0 = Math.floor((minX - band) / cell) * cell;
  const gz0 = Math.floor((minZ - band) / cell) * cell;
  const gnx = Math.ceil((maxX + band - gx0) / cell) + 1;
  const gnz = Math.ceil((maxZ + band - gz0) / cell) + 1;
  const d2 = new Float32Array(gnx * gnz).fill(band * band);
  const nearA = new Int32Array(gnx * gnz).fill(-1);
  const rCells = Math.ceil(band / cell);
  // every second anchor is enough to stamp the distance (2.5 m apart); the exact one is refined below
  for (let a = 0; a < an.length; a++) {
    const cx = Math.round((an.x[a] - gx0) / cell);
    const cz = Math.round((an.z[a] - gz0) / cell);
    for (let dz = -rCells; dz <= rCells; dz++) {
      const z = cz + dz;
      if (z < 0 || z >= gnz) continue;
      const wz = gz0 + z * cell - an.z[a];
      for (let dx = -rCells; dx <= rCells; dx++) {
        const x = cx + dx;
        if (x < 0 || x >= gnx) continue;
        const wx = gx0 + x * cell - an.x[a];
        const dd = wx * wx + wz * wz;
        const v = z * gnx + x;
        if (dd < d2[v]) {
          d2[v] = dd;
          nearA[v] = a;
        }
      }
    }
  }
  /** Ground height near a road: the road's own height (along its slope), a little under it. */
  const nearHeight = (a: number, x: number, z: number): number => {
    const along = Math.max(-3, Math.min(3, (x - an.x[a]) * an.tx[a] + (z - an.z[a]) * an.tz[a]));
    return an.y[a] + an.slope[a] * along;
  };
  const gh = new Float32Array(gnx * gnz).fill(NaN);
  const gEdge = new Float32Array(gnx * gnz); // distance from the nearest asphalt edge
  for (let v = 0; v < gh.length; v++) {
    const a = nearA[v];
    if (a < 0) continue;
    const x = gx0 + (v % gnx) * cell;
    const z = gz0 + Math.floor(v / gnx) * cell;
    const d = Math.sqrt(d2[v]);
    const fromEdge = d - an.h[a];
    gEdge[v] = fromEdge;
    const near = nearHeight(a, x, z);
    const far = fieldAt(x, z) + hill(x, z) * smooth(40, band - 15, fromEdge);
    const w = smooth(10, 70, fromEdge);
    const fall = 1.3 * smooth(band - 30, band - 2, d);
    gh[v] = near + (far - near) * w - C.TERRAIN_DROP_M - fall;
  }
  const groundAt = (x: number, z: number): number => {
    const fx = (x - gx0) / cell;
    const fz = (z - gz0) / cell;
    const cx = Math.floor(fx);
    const cz = Math.floor(fz);
    if (cx < 0 || cz < 0 || cx >= gnx - 1 || cz >= gnz - 1) return NaN;
    const u = fx - cx;
    const w = fz - cz;
    const v = cz * gnx + cx;
    const a = gh[v];
    const b = gh[v + 1];
    const c = gh[v + gnx];
    const d = gh[v + gnx + 1];
    // the same triangles as the mesh (diagonal from the cell's (0,0) to (1,1))
    return u >= w ? a + (b - a) * u + (d - b) * w : a + (d - c) * u + (c - a) * w;
  };
  const islandGround = (x: number, z: number) => fieldAt(x, z) + hill(x, z) - C.TERRAIN_DROP_M - 1.45;
  /** The ground anywhere on the island: the fine grid near the roads, the coarse field beyond. */
  const groundAny = (x: number, z: number) => {
    const g = groundAt(x, z);
    return Number.isNaN(g) ? islandGround(x, z) : g;
  };

  /* ------------------------------------------------------------------------------------------------ layers --- */
  const road = new Buf();
  const roadC = new Buf(false);
  const pit = new Buf();
  const kerbB = new Buf();
  const kerbC = new Buf(false);
  const lines = new Buf();
  const gravel = new Buf();
  const gravelC = new Buf(false);
  const shoulder = new Buf();
  const grassC = new Buf(false);
  const barrierB = new Buf();
  const wallC = new Buf(false);

  // the lap's asphalt: a strip from the right edge to the left one, flat across at the centreline's height
  {
    const first = road.pos.length / 3;
    for (let i = 0; i < n; i++) {
      const tint = 0.97 + 0.06 * noise2(sAt(i) / 40, 0, seed);
      const cR = shade(PALETTE.asphalt, tint);
      const cM = shade(PALETTE.asphaltLight, tint);
      road.v(X[i] - NX[i] * eR[i], Y[i], Z[i] - NZ[i] * eR[i], cR);
      road.v(X[i], Y[i], Z[i], cM);
      road.v(X[i] + NX[i] * eL[i], Y[i], Z[i] + NZ[i] * eL[i], cR);
      roadC.v(X[i] - NX[i] * eR[i], Y[i], Z[i] - NZ[i] * eR[i]);
      roadC.v(X[i] + NX[i] * eL[i], Y[i], Z[i] + NZ[i] * eL[i]);
    }
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      const a = first + i * 3;
      const b = first + j * 3;
      // seen from above, counter-clockwise: right edge → centre → … (y up)
      road.quad(a, b, b + 1, a + 1);
      road.quad(a + 1, b + 1, b + 2, a + 2);
      roadC.quad(i * 2, j * 2, j * 2 + 1, i * 2 + 1);
    }
  }

  /** A strip along the lap on one side between two offsets, heights relative to the road at its two edges. */
  const sideStrip = (
    b: Buf,
    c: Buf | null,
    side: number,
    on: (i: number) => boolean,
    inner: (i: number) => number,
    outer: (i: number) => number,
    hIn: (i: number) => number,
    hOut: (i: number) => number,
    colour: (i: number, part: number) => readonly number[],
    parts = 1,
  ) => {
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      if (!on(i) || !on(j)) continue;
      for (let p = 0; p < parts; p++) {
        const f0 = p / parts;
        const f1 = (p + 1) / parts;
        const at = (f: number, off: (k: number) => number, hh: (k: number) => number) => {
          const o = off(i) + (off(j) - off(i)) * f;
          const nx = (NX[i] + (NX[j] - NX[i]) * f) * side;
          const nz = (NZ[i] + (NZ[j] - NZ[i]) * f) * side;
          return [X[i] + (X[j] - X[i]) * f + nx * o, Y[i] + (Y[j] - Y[i]) * f + hh(i) + (hh(j) - hh(i)) * f, Z[i] + (Z[j] - Z[i]) * f + nz * o];
        };
        const col = colour(i, p);
        const pa = at(f0, inner, hIn);
        const pb = at(f1, inner, hIn);
        const pc = at(f1, outer, hOut);
        const pd = at(f0, outer, hOut);
        const ia = b.v(pa[0], pa[1], pa[2], col);
        const ib = b.v(pb[0], pb[1], pb[2], col);
        const ic = b.v(pc[0], pc[1], pc[2], col);
        const id = b.v(pd[0], pd[1], pd[2], col);
        // facing up on either side (the left side's order is mirrored)
        if (side > 0) b.quad(ia, ib, ic, id);
        else b.quad(ia, id, ic, ib);
        if (c) {
          const ca = c.v(pa[0], pa[1], pa[2]);
          const cb = c.v(pb[0], pb[1], pb[2]);
          const cc = c.v(pc[0], pc[1], pc[2]);
          const cd = c.v(pd[0], pd[1], pd[2]);
          if (side > 0) c.quad(ca, cb, cc, cd);
          else c.quad(ca, cd, cc, cb);
        }
      }
    }
  };

  for (const side of [1, -1]) {
    const s = side > 0 ? 0 : 1;
    // the grass shoulder: a verge almost flush with the asphalt, then a slope down to the ground
    const vergeCol = (i: number) => shade(PALETTE.verge, 0.97 + 0.06 * noise2(sAt(i) / 30, side, seed + 3));
    // not over another road (the pit lane beside the track, lower or higher: a shoulder over it was a ceiling the
    // wheels would find first)
    const at = (i: number, o: number) => onRoad(X[i] + NX[i] * side * (edge(i, side) + o), Z[i] + NZ[i] * side * (edge(i, side) + o));
    const vergeOk = new Uint8Array(n).map((_, i) => (at(i, C.VERGE_W_M / 2) || at(i, C.VERGE_W_M) ? 0 : 1));
    const slopeOk = new Uint8Array(n).map((_, i) => (vergeOk[i] && !at(i, C.VERGE_W_M + C.SHOULDER_W_M / 2) && !at(i, C.VERGE_W_M + C.SHOULDER_W_M) ? 1 : 0));
    sideStrip(
      shoulder,
      grassC,
      side,
      (i) => vergeOk[i] === 1,
      (i) => edge(i, side) - 0.05,
      (i) => edge(i, side) + C.VERGE_W_M,
      () => -0.01,
      () => -C.VERGE_DROP_M,
      vergeCol,
    );
    sideStrip(
      shoulder,
      grassC,
      side,
      (i) => slopeOk[i] === 1,
      (i) => edge(i, side) + C.VERGE_W_M - 0.02,
      (i) => edge(i, side) + C.VERGE_W_M + C.SHOULDER_W_M,
      () => -C.VERGE_DROP_M,
      () => -C.SHOULDER_DROP_M,
      vergeCol,
    );
    // kerbs: from the painted line out, a low ramp, red and white stripes
    const stripes = Math.max(1, Math.round(5 / UP / C.KERB_STRIPE_M));
    let stripe = 0;
    sideStrip(
      kerbB,
      kerbC,
      side,
      // (none over the pit lane where it joins: a kerb there stood up to a metre above the lane at Zandvoort's exit)
      (i) => kerb[s][i] === 1 && !onPit(X[i] + NX[i] * side * (limit(i, side) + C.KERB_W_M), Z[i] + NZ[i] * side * (limit(i, side) + C.KERB_W_M)),
      (i) => limit(i, side),
      (i) => limit(i, side) + C.KERB_W_M,
      () => 0.006,
      () => C.KERB_H_M,
      () => (stripe++ % 2 === 0 ? PALETTE.kerbRed : PALETTE.kerbWhite),
      stripes,
    );
    // outside the tight corners: an asphalt apron, then gravel to the barrier (gravel right after the kerb caught a
    // wheel of the fastest bot at Spa's Les Combes and put it in the gravel trap, 13 s lost)
    // (and never over another road: Spa's pit lane runs lower than the track at La Source, and the run-off of the
    // track lay on top of it)
    const clear = new Uint8Array(n);
    for (let i = 0; i < n; i++) {
      const b = barrier[s][i];
      if (Number.isNaN(b)) continue;
      const e = edge(i, side);
      clear[i] = [e + 1.5, (e + b) / 2, b - 0.5].some((o) => onRoad(X[i] + NX[i] * side * o, Z[i] + NZ[i] * side * o)) ? 0 : 1;
    }
    const gravelOn = (i: number) => {
      const b = barrier[s][i];
      return !Number.isNaN(b) && clear[i] === 1 && K[i] * side < 0 && runoff[s][i] >= 11.5 && b - edge(i, side) > C.APRON_M + 3;
    };
    sideStrip(
      road,
      roadC,
      side,
      gravelOn,
      (i) => edge(i, side) - 0.05,
      (i) => edge(i, side) + C.APRON_M,
      () => 0,
      () => -0.004,
      (i) => shade(PALETTE.asphaltLight, 0.97 + 0.06 * noise2(sAt(i) / 40, 0, seed)),
    );
    sideStrip(
      gravel,
      gravelC,
      side,
      gravelOn,
      (i) => edge(i, side) + C.APRON_M - 0.05,
      (i) => barrier[s][i] - 0.4,
      () => -0.005,
      () => -0.12,
      (i, p) => mix3(PALETTE.gravel, PALETTE.gravelDark, noise2(sAt(i) / 12 + p, side * 3, seed + 5) * 0.6),
    );
    // the painted edge line
    sideStrip(
      lines,
      null,
      side,
      () => true,
      (i) => limit(i, side) - 0.24,
      (i) => limit(i, side),
      () => 0.004,
      () => 0.004,
      () => PALETTE.line,
    );
  }

  // barriers: a low concrete wall, grey and white blocks, with its face in the collision
  const tyres: number[] = [];
  const boards: number[] = [];
  for (const side of [1, -1]) {
    const s = side > 0 ? 0 : 1;
    let block = 0;
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      const bi = barrier[s][i];
      const bj = barrier[s][j];
      if (Number.isNaN(bi) || Number.isNaN(bj)) continue;
      const ax = X[i] + NX[i] * side * bi;
      const az = Z[i] + NZ[i] * side * bi;
      const bx = X[j] + NX[j] * side * bj;
      const bz = Z[j] + NZ[j] * side * bj;
      const ga = groundAny(ax, az);
      const gb = groundAny(bx, bz);
      const topA = Math.max(Y[i], ga) + C.BARRIER_H_M;
      const topB = Math.max(Y[j], gb) + C.BARRIER_H_M;
      const botA = Math.min(Y[i] - 0.6, ga - 0.3);
      const botB = Math.min(Y[j] - 0.6, gb - 0.3);
      const t = C.BARRIER_T_M / 2;
      const onx = NX[i] * side;
      const onz = NZ[i] * side;
      const col = Math.floor(block++ / UP) % 2 === 0 ? PALETTE.barrier : PALETTE.barrierDark;
      // front face (towards the road), top, back face
      const f = [barrierB.v(ax - onx * t, botA, az - onz * t, col), barrierB.v(bx - onx * t, botB, bz - onz * t, col)];
      const ft = [barrierB.v(bx - onx * t, topB, bz - onz * t, col), barrierB.v(ax - onx * t, topA, az - onz * t, col)];
      if (side > 0) barrierB.quad(f[0], f[1], ft[0], ft[1]);
      else barrierB.quad(f[0], ft[1], ft[0], f[1]);
      const top = [
        barrierB.v(ax - onx * t, topA, az - onz * t, PALETTE.barrierTop),
        barrierB.v(bx - onx * t, topB, bz - onz * t, PALETTE.barrierTop),
        barrierB.v(bx + onx * t, topB, bz + onz * t, PALETTE.barrierTop),
        barrierB.v(ax + onx * t, topA, az + onz * t, PALETTE.barrierTop),
      ];
      if (side > 0) barrierB.quad(top[0], top[1], top[2], top[3]);
      else barrierB.quad(top[0], top[3], top[2], top[1]);
      const back = [
        barrierB.v(ax + onx * t, botA, az + onz * t, col),
        barrierB.v(bx + onx * t, botB, bz + onz * t, col),
        barrierB.v(bx + onx * t, topB, bz + onz * t, col),
        barrierB.v(ax + onx * t, topA, az + onz * t, col),
      ];
      if (side > 0) barrierB.quad(back[0], back[3], back[2], back[1]);
      else barrierB.quad(back[0], back[1], back[2], back[3]);
      const w = [wallC.v(ax, botA, az), wallC.v(bx, botB, bz), wallC.v(bx, topB, bz), wallC.v(ax, topA, az)];
      wallC.quad(w[0], w[1], w[2], w[3]);
      // tyre stacks in front of the wall on the outside of the tight corners
      if (K[i] * side < 0 && R(i) < 110) {
        const seg = Math.hypot(bx - ax, bz - az);
        const m = Math.max(1, Math.round(seg / 0.85));
        for (let k = 0; k < m; k++) {
          const f2 = (k + 0.5) / m;
          const x = ax + (bx - ax) * f2 - onx * (t + 0.45);
          const z = az + (bz - az) * f2 - onz * (t + 0.45);
          tyres.push(x, Math.max(groundAny(x, z), Y[i] - 0.3), z);
        }
      }
      // chevrons behind the tightest corners, boards along the straights (every ~60 m)
      if (i % (12 * UP) === 0) {
        const yaw = Math.atan2(-onx, -onz);
        if (K[i] * side < 0 && R(i) < 80) boards.push(ax + onx * 1.5, Math.max(ga, Y[i]), az + onz * 1.5, yaw, 0);
        else if (R(i) > 600 && hash2(i, side, seed) < 0.55)
          boards.push(ax + onx * 1.2, Math.max(ga, Y[i]), az + onz * 1.2, yaw, 1 + Math.floor(hash2(i, 7, seed) * 4));
      }
    }
  }

  /* ----------------------------------------------------------------------------------------- the pit lane --- */
  const garage = new Buf();
  const garageWall = new Buf();
  const lamps: number[] = [];
  let pitBox: { minX: number; maxX: number; minZ: number; maxZ: number } | null = null;
  if (pl && pn > 1) {
    const at = (k: number, off: number) => {
      const nx = PTZ[k] * pitAway[k];
      const nz = -PTX[k] * pitAway[k];
      return [PX[k] + nx * off, PZ[k] + nz * off];
    };
    const first = pit.pos.length / 3;
    const firstC = roadC.pos.length / 3;
    for (let k = 0; k < pn; k++) {
      const tint = 0.97 + 0.05 * noise2(k / 15, 9, seed);
      const [ax, az] = at(k, -pitIn());
      const [bx, bz] = at(k, pitOut(k));
      pit.v(ax, PH[k], az, shade(PALETTE.pit, tint));
      pit.v(bx, PH[k], bz, shade(PALETTE.pit, tint));
      roadC.v(ax, PH[k] - 0.004, az);
      roadC.v(bx, PH[k] - 0.004, bz);
    }
    for (let k = 0; k < pn - 1; k++) {
      const a = first + k * 2;
      const b = a + 2;
      const ca = firstC + k * 2;
      // up-facing whichever side the garages are on
      if (pitAway[k] > 0) {
        pit.quad(a, b, b + 1, a + 1);
        roadC.quad(ca, ca + 2, ca + 3, ca + 1);
      } else {
        pit.quad(a, a + 1, b + 1, b);
        roadC.quad(ca, ca + 1, ca + 3, ca + 2);
      }
    }
    // shoulders on both sides of the lane where it is off the circuit
    for (let k = 0; k < pn - 1; k++) {
      if (pitTrackDist[k] < C.PIT_HALF_M + 2) continue;
      for (const sgn of [-1, 1]) {
        const o0 = sgn < 0 ? -pitIn() : pitOut(k);
        const o1 = sgn < 0 ? -pitIn() : pitOut(k + 1);
        const [ax, az] = at(k, o0);
        const [bx, bz] = at(k + 1, o1);
        const [cx, cz] = at(k + 1, o1 + sgn * C.SHOULDER_W_M);
        const [dx, dz] = at(k, o0 + sgn * C.SHOULDER_W_M);
        // not over the circuit's asphalt (where the lane runs higher than the track it was a ceiling over it)
        if (onTrack(cx, cz) || onTrack(dx, dz) || onTrack((ax + cx) / 2, (az + cz) / 2)) continue;
        const col = PALETTE.verge;
        const v = [
          shoulder.v(ax, PH[k] - 0.01, az, col),
          shoulder.v(bx, PH[k + 1] - 0.01, bz, col),
          shoulder.v(cx, PH[k + 1] - C.SHOULDER_DROP_M, cz, col),
          shoulder.v(dx, PH[k] - C.SHOULDER_DROP_M, dz, col),
        ];
        const g = [
          grassC.v(ax, PH[k] - 0.01, az),
          grassC.v(bx, PH[k + 1] - 0.01, bz),
          grassC.v(cx, PH[k + 1] - C.SHOULDER_DROP_M, cz),
          grassC.v(dx, PH[k] - C.SHOULDER_DROP_M, dz),
        ];
        // a strip on the lane's left (as seen driving it) runs inner → next inner → next outer
        const onLeft = sgn * pitAway[k] > 0;
        if (onLeft) {
          shoulder.quad(v[0], v[1], v[2], v[3]);
          grassC.quad(g[0], g[1], g[2], g[3]);
        } else {
          shoulder.quad(v[0], v[3], v[2], v[1]);
          grassC.quad(g[0], g[3], g[2], g[1]);
        }
      }
    }
    // the lane's line on the circuit side
    for (let k = 0; k < pn - 1; k++) {
      if (pitTrackDist[k] < 2) continue;
      const [ax, az] = at(k, -pitIn() + 0.15);
      const [bx, bz] = at(k + 1, -pitIn() + 0.15);
      const [cx, cz] = at(k + 1, -pitIn() + 0.45);
      const [dx, dz] = at(k, -pitIn() + 0.45);
      const v = [
        lines.v(ax, PH[k] + 0.004, az, PALETTE.line),
        lines.v(bx, PH[k + 1] + 0.004, bz, PALETTE.line),
        lines.v(cx, PH[k + 1] + 0.004, cz, PALETTE.line),
        lines.v(dx, PH[k] + 0.004, dz, PALETTE.line),
      ];
      if (pitAway[k] < 0) lines.quad(v[0], v[3], v[2], v[1]);
      else lines.quad(v[0], v[1], v[2], v[3]);
    }
    // the pit building along the service zone: white walls, coloured garage doors, a terracotta roof; its front is a
    // wall for the physics (the pit boxes are measured against it: PitLaneMonitor.measureBoxes)
    const g0 = Math.max(0, boxFrom - 2);
    const g1 = Math.min(pn - 1, boxTo + 2);
    let door = 0;
    pitBox = { minX: Infinity, maxX: -Infinity, minZ: Infinity, maxZ: -Infinity };
    for (let k = g0; k < g1; k++) {
      const front = C.PIT_BOX_M + 0.3;
      const back = front + C.GARAGE_DEPTH_M;
      const [fax, faz] = at(k, front);
      const [fbx, fbz] = at(k + 1, front);
      const [bax, baz] = at(k, back);
      const [bbx, bbz] = at(k + 1, back);
      for (const [x, z] of [
        [fax, faz],
        [bax, baz],
      ]) {
        pitBox.minX = Math.min(pitBox.minX, x);
        pitBox.maxX = Math.max(pitBox.maxX, x);
        pitBox.minZ = Math.min(pitBox.minZ, z);
        pitBox.maxZ = Math.max(pitBox.maxZ, z);
      }
      const y0 = Math.min(PH[k], PH[k + 1]) - 0.5;
      const yf = Math.max(PH[k], PH[k + 1]);
      const top = yf + C.GARAGE_H_M;
      const flip = pitAway[k] < 0;
      const q = (b: Buf, a: number, bb: number, c: number, d: number) => (flip ? b.quad(a, d, c, bb) : b.quad(a, bb, c, d));
      // front: doors (coloured) to 4.6 m, a window band, white wall
      const doorCol = PALETTE.doors[Math.floor(door / 4) % PALETTE.doors.length];
      door++;
      const band = (h0: number, h1: number, col: readonly number[]) =>
        q(garage, garage.v(fax, h0, faz, col), garage.v(fbx, h0, fbz, col), garage.v(fbx, h1, fbz, col), garage.v(fax, h1, faz, col));
      band(y0, yf + 0.25, PALETTE.wall);
      band(yf + 0.25, yf + 4.6, (k - g0) % 4 === 3 ? PALETTE.wall : doorCol);
      band(yf + 4.6, yf + 5.3, PALETTE.wall);
      band(yf + 5.3, yf + 6.5, PALETTE.window);
      band(yf + 6.5, top, PALETTE.wall);
      // back wall and roof (sloping back, overhanging the front)
      q(
        garage,
        garage.v(bbx, y0, bbz, PALETTE.wall),
        garage.v(bax, y0, baz, PALETTE.wall),
        garage.v(bax, top - 0.8, baz, PALETTE.wall),
        garage.v(bbx, top - 0.8, bbz, PALETTE.wall),
      );
      const [ox0, oz0] = at(k, front - 1.2);
      const [ox1, oz1] = at(k + 1, front - 1.2);
      q(
        garage,
        garage.v(ox0, top + 0.2, oz0, PALETTE.roof),
        garage.v(ox1, top + 0.2, oz1, PALETTE.roof),
        garage.v(bbx, top - 0.8, bbz, PALETTE.roof),
        garage.v(bax, top - 0.8, baz, PALETTE.roof),
      );
      // collision: the front face only
      const w = [garageWall.v(fax, y0, faz), garageWall.v(fbx, y0, fbz), garageWall.v(fbx, top, fbz), garageWall.v(fax, top, faz)];
      garageWall.quad(w[0], w[1], w[2], w[3]);
      const cw = [wallC.v(fax, y0, faz), wallC.v(fbx, y0, fbz), wallC.v(fbx, top, fbz), wallC.v(fax, top, faz)];
      wallC.quad(cw[0], cw[1], cw[2], cw[3]);
      // lamp posts on the circuit side of the lane, every ~40 m
      if ((k - g0) % 16 === 0) {
        const [lx, lz] = at(k, -pitIn() - 1.4);
        lamps.push(lx, PH[k], lz, Math.atan2(PTX[k], PTZ[k]));
      }
    }
    // the building's two ends
    for (const k of [g0, g1]) {
      const front = C.PIT_BOX_M + 0.3;
      const [fx, fz] = at(k, front);
      const [bx, bz] = at(k, front + C.GARAGE_DEPTH_M);
      const y0 = PH[k] - 0.5;
      const top = PH[k] + C.GARAGE_H_M;
      const a = garage.v(fx, y0, fz, PALETTE.wall);
      const b = garage.v(bx, y0, bz, PALETTE.wall);
      const c = garage.v(bx, top - 0.8, bz, PALETTE.wall);
      const d = garage.v(fx, top, fz, PALETTE.wall);
      garage.quad(a, b, c, d);
      garage.quad(a, d, c, b);
    }
    pitBox.minX -= 4;
    pitBox.minZ -= 4;
    pitBox.maxX += 4;
    pitBox.maxZ += 4;
  }

  /* ------------------------------------------------------------------- start line, finish line, grid marks --- */
  const across = (p: readonly number[], d: readonly number[], from: number, to: number, w0: number, w1: number, col: readonly number[], y: number) => {
    // a painted rectangle across the road: from..to along d, w0..w1 across (left positive)
    const sx = d[2];
    const sz = -d[0];
    const pts = [
      [p[0] + d[0] * from + sx * w0, p[2] + d[2] * from + sz * w0],
      [p[0] + d[0] * to + sx * w0, p[2] + d[2] * to + sz * w0],
      [p[0] + d[0] * to + sx * w1, p[2] + d[2] * to + sz * w1],
      [p[0] + d[0] * from + sx * w1, p[2] + d[2] * from + sz * w1],
    ];
    const v = pts.map(([x, z]) => lines.v(x, y, z, col));
    lines.quad(v[0], v[1], v[2], v[3]);
  };
  const roadY = (x: number, z: number) => {
    const { i } = nearestTrack(x, z);
    return Y[i];
  };
  const fin = (td as TrackData & { finishLine?: { p: number[]; d: number[]; hw: number } }).finishLine ?? td.startLine;
  if (fin) {
    const { i } = nearestTrack(fin.p[0], fin.p[2]);
    const y = Y[i] + 0.005;
    const sq = 0.9;
    for (let w = -eR[i]; w < eL[i] - 0.01; w += sq)
      for (let r = 0; r < 2; r++) {
        const black = (Math.round((w + 100) / sq) + r) % 2 === 0;
        across(fin.p, fin.d, -sq + r * sq, r * sq, w, Math.min(eL[i], w + sq), black ? hex(0x202226) : PALETTE.line, y);
      }
  }
  if (td.startLine && fin !== td.startLine) {
    const { i } = nearestTrack(td.startLine.p[0], td.startLine.p[2]);
    across(td.startLine.p, td.startLine.d, -0.25, 0.25, -eR[i], eL[i], PALETTE.line, Y[i] + 0.005);
  }
  for (const g of td.grid) {
    const fx = Math.sin(g.yaw);
    const fz = Math.cos(g.yaw);
    across([g.p[0], 0, g.p[2]], [fx, 0, fz], 2.4, 2.7, -1.4, 1.4, PALETTE.line, roadY(g.p[0], g.p[2]) + 0.006);
  }
  let gantry: CartoonPlan['gantry'] = null;
  if (td.startLine) {
    const p = td.startLine.p;
    const { i } = nearestTrack(p[0], p[2]);
    const sx = td.startLine.d[2];
    const sz = -td.startLine.d[0];
    const wl = eL[i] + 2.2;
    const wr = eR[i] + 2.2;
    const ax = p[0] + sx * wl;
    const az = p[2] + sz * wl;
    const bx = p[0] - sx * wr;
    const bz = p[2] - sz * wr;
    gantry = { ax, ay: groundAny(ax, az), az, bx, by: groundAny(bx, bz), bz, h: Y[i] + 7.2 };
  }

  /* ------------------------------------------------------------------------------------------ grandstands --- */
  const stands: StandPlan[] = [];
  const keepOut: { minX: number; maxX: number; minZ: number; maxZ: number }[] = [];
  if (pitBox) keepOut.push(pitBox);
  {
    const startS = td.startLine ? sAt(nearestTrack(td.startLine.p[0], td.startLine.p[2]).i) : 0;
    const cand: { i: number; side: number; score: number }[] = [];
    for (let i = 0; i < n; i += 4 * UP)
      for (const side of [1, -1]) {
        const s = side > 0 ? 0 : 1;
        const b = barrier[s][i];
        if (Number.isNaN(b) || R(i) < 120) continue;
        const ds = loopD(sAt(i), startS);
        const outside = K[(i + 10 * UP) % n] * side < 0 || K[(i - 10 * UP + n) % n] * side < 0;
        const score = (ds < 260 ? 3 : 0) + (outside ? 1.5 : 0) + hash2(i, side, seed + 11);
        cand.push({ i, side, score });
      }
    cand.sort((a, b) => b.score - a.score);
    const maxStands = Math.min(7, Math.max(3, Math.round(L / 900)));
    for (const c of cand) {
      if (stands.length >= maxStands) break;
      const s = c.side > 0 ? 0 : 1;
      const b = barrier[s][c.i];
      const off = b + 3;
      const nx = NX[c.i] * c.side;
      const nz = NZ[c.i] * c.side;
      const length = 48;
      const depth = 13;
      const cx = X[c.i] + nx * (off + depth / 2);
      const cz = Z[c.i] + nz * (off + depth / 2);
      // its four corners stay clear of every road (and the pits), and far from the others
      const corners = [
        [-length / 2, 0],
        [length / 2, 0],
        [-length / 2, depth],
        [length / 2, depth],
      ].map(([u, w]) => [X[c.i] + TX[c.i] * u + nx * (off + w), Z[c.i] + TZ[c.i] * u + nz * (off + w)]);
      let clear = true;
      for (const [x, z] of corners)
        an.near(x, z, (a) => {
          const lim = an.h[a] + 4;
          if ((an.x[a] - x) ** 2 + (an.z[a] - z) ** 2 < lim * lim) {
            clear = false;
            return true;
          }
        });
      if (!clear) continue;
      if (keepOut.some((k) => cx > k.minX - 30 && cx < k.maxX + 30 && cz > k.minZ - 30 && cz < k.maxZ + 30)) continue;
      if (stands.some((o) => Math.hypot(o.x - cx, o.z - cz) < 140)) continue;
      if (Number.isNaN(groundAt(cx, cz))) continue;
      const y = Math.min(...corners.map(([x, z]) => groundAny(x, z)));
      stands.push({ x: cx, y, z: cz, ax: TX[c.i], az: TZ[c.i], tx: -nx, tz: -nz, length });
      const xs = corners.map((p) => p[0]);
      const zs = corners.map((p) => p[1]);
      keepOut.push({ minX: Math.min(...xs) - 4, maxX: Math.max(...xs) + 4, minZ: Math.min(...zs) - 4, maxZ: Math.max(...zs) + 4 });
    }
  }

  /* ------------------------------------------------------------------------------------- terrain meshes --- */
  const terrain = new Buf();
  {
    const vid = new Int32Array(gnx * gnz).fill(-1);
    const dir = (noise2(seed % 97, 3, seed) - 0.5) * Math.PI;
    const ux = Math.cos(dir);
    const uz = Math.sin(dir);
    for (let v = 0; v < gh.length; v++) {
      if (Number.isNaN(gh[v])) continue;
      const x = gx0 + (v % gnx) * cell;
      const z = gz0 + Math.floor(v / gnx) * cell;
      const e = gEdge[v];
      const tone = 0.94 + 0.12 * noise2(x / 55, z / 55, seed + 1);
      // mown stripes in the open ground, an even verge green next to the roads, darker far out
      const stripe = Math.floor((x * ux + z * uz) / 11) % 2 === 0 ? PALETTE.grassLight : PALETTE.grassDark;
      let c = e < 12 ? PALETTE.verge : mix3(PALETTE.verge, stripe, smooth(12, 22, e));
      c = mix3(c, PALETTE.far, smooth(70, band, e + an.h[nearA[v]]));
      vid[v] = terrain.v(x, gh[v], z, shade(c, tone));
    }
    for (let cz = 0; cz < gnz - 1; cz++)
      for (let cx = 0; cx < gnx - 1; cx++) {
        const v = cz * gnx + cx;
        const a = vid[v];
        const b = vid[v + 1];
        const c = vid[v + gnx];
        const d = vid[v + gnx + 1];
        if (a < 0 || b < 0 || c < 0 || d < 0) continue;
        // diagonal a-d (groundAt uses the same split); up-facing
        terrain.tri(a, d, b);
        terrain.tri(a, c, d);
      }
  }
  const terrainMesh = terrain.mesh();

  // the island beyond the grid: a coarse ground (render only), and its cliffs
  const ground = new Buf();
  const cliff = new Buf();
  const active = new Uint8Array(inx * inz);
  {
    // inside the island: near a road (± noise), or enclosed by it (a flood from the border marks what is outside)
    const near = new Float32Array(inx * inz).fill(Infinity);
    const reach = Math.ceil((C.ISLAND_M * 1.3) / IC);
    for (let a = 0; a < an.length; a += 4) {
      const cx = Math.round((an.x[a] - ix0) / IC);
      const cz = Math.round((an.z[a] - iz0) / IC);
      for (let dz = -reach; dz <= reach; dz++)
        for (let dx = -reach; dx <= reach; dx++) {
          const x = cx + dx;
          const z = cz + dz;
          if (x < 0 || z < 0 || x >= inx || z >= inz) continue;
          const d = Math.hypot(ix0 + x * IC - an.x[a], iz0 + z * IC - an.z[a]);
          const v = z * inx + x;
          if (d < near[v]) near[v] = d;
        }
    }
    for (let v = 0; v < active.length; v++) {
      const x = ix0 + (v % inx) * IC;
      const z = iz0 + Math.floor(v / inx) * IC;
      active[v] = near[v] < C.ISLAND_M * (0.7 + 0.6 * noise2(x / 380, z / 380, seed + 21)) ? 1 : 0;
    }
    const outside = new Uint8Array(inx * inz);
    const stack: number[] = [];
    for (let x = 0; x < inx; x++) stack.push(x, (inz - 1) * inx + x);
    for (let z = 0; z < inz; z++) stack.push(z * inx, z * inx + inx - 1);
    while (stack.length) {
      const v = stack.pop() as number;
      if (outside[v] || active[v]) continue;
      outside[v] = 1;
      const x = v % inx;
      const z = Math.floor(v / inx);
      if (x > 0) stack.push(v - 1);
      if (x < inx - 1) stack.push(v + 1);
      if (z > 0) stack.push(v - inx);
      if (z < inz - 1) stack.push(v + inx);
    }
    for (let v = 0; v < active.length; v++) if (!outside[v]) active[v] = 1;
    // the outermost row stays outside (the cliffs need an edge)
    for (let x = 0; x < inx; x++) active[x] = active[(inz - 1) * inx + x] = 0;
    for (let z = 0; z < inz; z++) active[z * inx] = active[z * inx + inx - 1] = 0;

    // vertices jittered a little: an organic coastline instead of a staircase
    const jx = (x: number, z: number) => (hash2(x, z, seed + 31) - 0.5) * IC * 0.5;
    const jz = (x: number, z: number) => (hash2(x, z, seed + 32) - 0.5) * IC * 0.5;
    const vx = (x: number, z: number) => ix0 + x * IC + jx(x, z);
    const vz = (x: number, z: number) => iz0 + z * IC + jz(x, z);
    const vid = new Int32Array((inx + 1) * (inz + 1)).fill(-1);
    const vtx = (x: number, z: number) => {
      const k = z * (inx + 1) + x;
      if (vid[k] < 0) {
        const px = vx(x, z);
        const pz = vz(x, z);
        const tone = 0.92 + 0.14 * noise2(px / 70, pz / 70, seed + 41);
        // under the detailed ground it stays well below it (its hills reached over the roads: the start straight
        // at the Nürburgring disappeared under a slab of grass)
        const fine = groundAt(px, pz);
        const y = Number.isNaN(fine) ? islandGround(px, pz) : Math.min(islandGround(px, pz), fine - 1.5);
        vid[k] = ground.v(px, y, pz, shade(PALETTE.far, tone));
      }
      return vid[k];
    };
    // cells are corner-indexed: cell (x, z) spans vertices x..x+1, z..z+1 and is in when its centre's sample is
    for (let z = 0; z < inz - 1; z++)
      for (let x = 0; x < inx - 1; x++) {
        if (!active[z * inx + x]) continue;
        // a cell the detailed ground covers entirely is not drawn
        if (![vx(x, z), vx(x + 1, z), vx(x, z + 1), vx(x + 1, z + 1)].some((px, j) => Number.isNaN(groundAt(px, vz(x + (j & 1), z + (j >> 1)))))) continue;
        const a = vtx(x, z);
        const b = vtx(x + 1, z);
        const c = vtx(x, z + 1);
        const d = vtx(x + 1, z + 1);
        ground.tri(a, d, b);
        ground.tri(a, c, d);
      }
    const bottom = minY - 90;
    const cliffEdge = (x0: number, z0: number, x1: number, z1: number) => {
      const ax = vx(x0, z0);
      const az = vz(x0, z0);
      const bx = vx(x1, z1);
      const bz = vz(x1, z1);
      const ay = islandGround(ax, az);
      const by = islandGround(bx, bz);
      const drop = (x: number, z: number) => bottom - 40 * hash2(x, z, seed + 51);
      // two bands, the lower pulled in (an island's underside), rock grey to dark
      const midA = (ay + drop(x0, z0)) / 2;
      const midB = (by + drop(x1, z1)) / 2;
      const inset = 0.08;
      const cx = (minX + maxX) / 2;
      const cz = (minZ + maxZ) / 2;
      const lerpIn = (x: number, z: number, f: number) => [x + (cx - x) * f, z + (cz - z) * f];
      const [max2, maz2] = lerpIn(ax, az, inset);
      const [mbx2, mbz2] = lerpIn(bx, bz, inset);
      const [dax, daz] = lerpIn(ax, az, inset * 2.2);
      const [dbx, dbz] = lerpIn(bx, bz, inset * 2.2);
      const t0 = cliff.v(ax, ay, az, PALETTE.rockTop);
      const t1 = cliff.v(bx, by, bz, PALETTE.rockTop);
      const m1 = cliff.v(mbx2, midB, mbz2, mix3(PALETTE.rockTop, PALETTE.rockBottom, 0.5));
      const m0 = cliff.v(max2, midA, maz2, mix3(PALETTE.rockTop, PALETTE.rockBottom, 0.5));
      const b1 = cliff.v(dbx, drop(x1, z1), dbz, PALETTE.rockBottom);
      const b0 = cliff.v(dax, drop(x0, z0), daz, PALETTE.rockBottom);
      cliff.quad(t0, t1, m1, m0);
      cliff.quad(m0, m1, b1, b0);
    };
    for (let z = 0; z < inz - 1; z++)
      for (let x = 0; x < inx - 1; x++) {
        if (!active[z * inx + x]) continue;
        // an edge of an inside cell next to an outside one, walked so the face looks outwards
        if (!active[z * inx + x - 1]) cliffEdge(x, z + 1, x, z);
        if (!active[z * inx + x + 1]) cliffEdge(x + 1, z, x + 1, z + 1);
        if (!active[(z - 1) * inx + x]) cliffEdge(x, z, x + 1, z);
        if (!active[(z + 1) * inx + x]) cliffEdge(x + 1, z + 1, x, z + 1);
      }
  }
  const insideIsland = (x: number, z: number, margin: number) => {
    const gx = Math.floor((x - ix0) / IC);
    const gz = Math.floor((z - iz0) / IC);
    for (let dz = -margin; dz <= margin; dz++)
      for (let dx = -margin; dx <= margin; dx++) {
        const v = (gz + dz) * inx + gx + dx;
        if (gx + dx < 0 || gz + dz < 0 || gx + dx >= inx || gz + dz >= inz || !active[v]) return false;
      }
    return true;
  };

  /* --------------------------------------------------------------------------------------------- trees --- */
  const trees: number[] = [];
  {
    const r = rng(seed + 61);
    const blocked = (x: number, z: number) => keepOut.some((k) => x > k.minX && x < k.maxX && z > k.minZ && z < k.maxZ);
    const add = (x: number, z: number, y: number, far: boolean) => {
      const forest = noise2(x / 160, z / 160, seed + 71);
      const p = far ? 0.15 + forest * 0.55 : 0.12 + forest * 0.62;
      if (r() > p) return;
      const kind = forest > 0.62 ? 0 : r() < 0.18 ? 2 : r() < 0.55 ? 1 : 0;
      const h = (kind === 2 ? 11 : kind === 0 ? 9 : 7) * (0.75 + r() * 0.6);
      trees.push(x, y, z, h, kind, r());
    };
    const step = C.TREE_STEP_M;
    for (let z = gz0; z < gz0 + gnz * cell; z += step)
      for (let x = gx0; x < gx0 + gnx * cell; x += step) {
        const px = x + (r() - 0.5) * step * 0.9;
        const pz = z + (r() - 0.5) * step * 0.9;
        const fx = Math.round((px - gx0) / cell);
        const fz = Math.round((pz - gz0) / cell);
        const v = fz * gnx + fx;
        if (fx < 0 || fz < 0 || fx >= gnx || fz >= gnz || nearA[v] < 0 || gEdge[v] < C.TREE_CLEAR_M) continue;
        const y = groundAt(px, pz);
        if (Number.isNaN(y) || blocked(px, pz)) continue;
        add(px, pz, y, false);
      }
    const fstep = C.TREE_STEP_FAR_M;
    for (let z = iz0; z < iz0 + inz * IC; z += fstep)
      for (let x = ix0; x < ix0 + inx * IC; x += fstep) {
        const px = x + (r() - 0.5) * fstep * 0.9;
        const pz = z + (r() - 0.5) * fstep * 0.9;
        if (!Number.isNaN(groundAt(px, pz)) || !insideIsland(px, pz, 1) || blocked(px, pz)) continue;
        add(px, pz, islandGround(px, pz), true);
      }
    // too many on a long layout: keep a fair share everywhere
    if (trees.length / 6 > C.TREE_MAX) {
      const keep: number[] = [];
      const f = C.TREE_MAX / (trees.length / 6);
      for (let t = 0; t < trees.length; t += 6) if (hash2(t, 3, seed) < f) keep.push(...trees.slice(t, t + 6));
      trees.length = 0;
      trees.push(...keep);
    }
  }

  /* --------------------------------------------------------------------------- mountains and balloons --- */
  const mountains: number[] = [];
  const balloons: number[] = [];
  {
    const r = rng(seed + 81);
    const cx = (minX + maxX) / 2;
    const cz = (minZ + maxZ) / 2;
    const rad = Math.max(maxX - minX, maxZ - minZ) / 2;
    // a few peaks on the island's rim, out of the way of the roads
    for (let k = 0; k < 40 && mountains.length < 7 * 5; k++) {
      const a = r() * Math.PI * 2;
      const d = rad + C.BAND_M + 60 + r() * C.ISLAND_M * 0.6;
      const x = cx + Math.cos(a) * d;
      const z = cz + Math.sin(a) * d;
      if (!insideIsland(x, z, 2)) continue;
      let clear = true;
      an.near(x, z, () => {
        clear = false;
        return true;
      });
      if (!clear || !Number.isNaN(groundAt(x, z))) continue;
      const h = 90 + r() * 150;
      mountains.push(x, islandGround(x, z) - 4, z, h * (0.7 + r() * 0.4), h);
    }
    for (let k = 0; k < 9; k++) {
      const a = r() * Math.PI * 2;
      const d = r() * (rad + 200);
      balloons.push(cx + Math.cos(a) * d, maxY + 70 + r() * 110, cz + Math.sin(a) * d, 6 + r() * 4, Math.floor(r() * 1000));
    }
  }

  const collision: PlanCollision[] = [];
  const pushC = (surface: Surface, m: PlanMesh) => {
    if (m.indices.length) collision.push({ surface, positions: m.positions, indices: m.indices });
  };
  pushC('asphalt', roadC.mesh());
  pushC('curb', kerbC.mesh());
  pushC('gravel', gravelC.mesh());
  pushC('grass', grassC.mesh());
  pushC('grass', { positions: terrainMesh.positions, colors: null, indices: terrainMesh.indices });
  pushC('wall', wallC.mesh());

  return {
    layers: {
      road: road.mesh(),
      pit: pit.mesh(),
      kerb: kerbB.mesh(),
      lines: lines.mesh(),
      gravel: gravel.mesh(),
      shoulder: shoulder.mesh(),
      terrain: terrainMesh,
      ground: ground.mesh(),
      cliff: cliff.mesh(),
      barrier: barrierB.mesh(),
      garage: garage.mesh(),
      garageWall: garageWall.mesh(),
    },
    collision,
    trees: Float32Array.from(trees),
    tyres: Float32Array.from(tyres),
    boards: Float32Array.from(boards),
    lamps: Float32Array.from(lamps),
    stands,
    gantry,
    mountains: Float32Array.from(mountains),
    balloons: Float32Array.from(balloons),
    bounds: { minX: ix0, maxX: ix0 + inx * IC, minZ: iz0, maxZ: iz0 + inz * IC, minY: minY - 130, maxY: maxY + 260 },
    groundAt: groundAny,
  };
}
