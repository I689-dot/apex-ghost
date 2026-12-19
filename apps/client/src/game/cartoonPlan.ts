/**
 * The website's cartoon circuits, planned from a layout and, when it has one, the shape of its realistic map
 * (assets/cartoon/<layout>.json: the real asphalt, camber, kerbs, walls, other roads, run-offs, gravel, ground heights
 * and buildings; cartoonData.ts). Nothing of the map itself is downloaded: 0.3-0.55 MB a circuit where the maps were
 * 19-32 MB, which is what kept a race loading past the server's 45 s with several players on home connections
 * (tools/e2e/crowd.mjs: 80-93 s at 5 Mbit/s on Spa). The look follows the user's reference model (RESOURCES/
 * WEBSITE-ONLY, not shipped): flat greens with mowing stripes, dark asphalt, white lines, red and white kerbs, tan
 * gravel, striped concrete barriers, tyre walls, a white pit building with a terracotta roof, stands with light blue
 * roofs, low-poly trees, the circuit on a floating island with rock cliffs, mountains and balloons.
 *
 * Plain arrays only, no three.js (cartoonTrack.ts draws it): tools/sim/cartoon.ts writes the same collision for the
 * bots' lap check, so the AI is checked on exactly what the browser builds. Deterministic: the same layout gives the
 * same circuit on every machine (online, everyone races the same walls). The parts: cartoonLap.ts (the lap),
 * cartoonRoads.ts (the pit lane, where the roads are), cartoonGround.ts (terrain, island, patches), cartoonMesh.ts.
 */
import { hashSeed, mulberry32, type Surface, type TrackData } from '@apex/shared';
import { GROUND, type CartoonBox, type CartoonData } from './cartoonData';
import { Design } from './cartoonDesign';
import { Ground } from './cartoonGround';
import { LAP, LapModel } from './cartoonLap';
import { MeshBuilder, PALETTE, cleanRuns, hash2, mix3, noise2, shade, styleOf, type CircuitStyle, type PlanMesh } from './cartoonMesh';
import { PIT, PitModel, RoadIndex } from './cartoonRoads';

/* ------------------------------------------------------------------------------------------------ tunables --- */

export const CARTOON = {
  /** Kerb stripes (m) and the synthetic kerb's height at its outer edge (m): a ramp the wheels feel, no step. */
  KERB_STRIPE_M: 1.8,
  KERB_H_M: 0.035,
  /** The grass beside the asphalt: a verge almost flush with it (m wide, m lower at its outer edge), then a slope
   *  down to the ground (m wide, m lower at its foot). */
  VERGE_W_M: 2.5,
  VERGE_DROP_M: 0.07,
  SHOULDER_W_M: 3.5,
  SHOULDER_DROP_M: 0.5,
  /** Synthetic run-off (no measured walls): to the barrier on straights, inside and outside of corners (m), and no
   *  barrier where another road is closer than MIN_GAP_M (a junction, the pit entry). */
  RUNOFF_M: 7,
  RUNOFF_INSIDE_M: 5,
  RUNOFF_CORNER_M: 21,
  MIN_GAP_M: 2.6,
  /** Where a measured layout has no wall within LAP.WALL_MAX_GAP_M: the synthetic barrier, at least this far past the
   *  measured run-off, gravel or sand (m), at most this far from the asphalt (m), over gaps of at least this many
   *  points (Spa's walls stand further out at Kemmel and the Bus Stop: 6 km of it had none). */
  FILL_PAST_PATCH_M: 3,
  FILL_MAX_M: 42,
  FILL_MIN_RUN: 8,
  /** Asphalt before the synthetic gravel on the outside of tight corners (m). */
  APRON_M: 3,
  /** Concrete barrier: height over the road (m), thickness (m). */
  BARRIER_H_M: 1.05,
  BARRIER_T_M: 0.45,
  /** The garages: depth and height (m). */
  GARAGE_DEPTH_M: 15,
  GARAGE_H_M: 7.5,
  /** Trees: no closer to an asphalt edge (m), at most this many, candidates every (m) near the roads / far. */
  TREE_CLEAR_M: 24,
  TREE_MAX: 13_000,
  TREE_STEP_M: 7,
  TREE_STEP_FAR_M: 15,
  /** A structure over a road must clear it by this much (m), or it is left out. */
  OVERHEAD_CLEAR_M: 4.5,
  /** Braking boards (3, 2, 1) this far before a corner (m), on its outside, beside the asphalt edge (m): before a
   *  corner tighter than BRAKE_RADIUS_M (m) that ends a straight at least BRAKE_STRAIGHT_M long. */
  BRAKE_BOARDS_M: [150, 100, 50],
  BRAKE_BOARD_OFF_M: 3,
  BRAKE_RADIUS_M: 140,
  BRAKE_STRAIGHT_M: 300,
} as const;

/* ---------------------------------------------------------------------------------------------- the plan --- */

export interface PlanCollision {
  surface: Surface;
  positions: Float32Array;
  indices: Uint32Array;
}

export type LayerName =
  | 'road'
  | 'pit'
  | 'kerb'
  | 'lines'
  | 'gravel'
  | 'shoulder'
  | 'verge'
  | 'terrain'
  | 'island'
  | 'cliff'
  | 'barrier'
  | 'garage'
  | 'buildings'
  | 'patchAsphalt'
  | 'patchGravel'
  | 'patchSand';

/** A grandstand: base centre, the unit vectors along it and towards the track, its length (m). */
export interface StandPlan {
  x: number;
  y: number;
  z: number;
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
  /** Chevrons behind tight corners and boards along the straights: x, y, z, yaw (facing the road), kind. */
  boards: Float32Array;
  /** Lamp posts along the pit lane: x, y, z, yaw. */
  lamps: Float32Array;
  /** The catch fence over the barriers: per barrier piece, its top's two ends (ax, ay, az, bx, by, bz). */
  fences: Float32Array;
  /** Braking boards: x, y, z, yaw (facing the cars coming), number (3, 2, 1). */
  brakeBoards: Float32Array;
  stands: StandPlan[];
  /** The start gantry: the two post feet and the beam height (m). */
  gantry: { ax: number; ay: number; az: number; bx: number; by: number; bz: number; h: number } | null;
  /** Far props: mountains (x, y, z, radius, height) and balloons (x, y, z, size, colour seed). */
  mountains: Float32Array;
  balloons: Float32Array;
  /** The island's extent. */
  bounds: { minX: number; maxX: number; minZ: number; maxZ: number; minY: number; maxY: number };
  /** The ground's height anywhere on the island. */
  groundAt: (x: number, z: number) => number;
  /** How far (x, z) is from the nearest road's asphalt edge (m; large far from any road): the mown stripes. */
  edgeAt: (x: number, z: number) => number;
}

interface Rect {
  minX: number;
  maxX: number;
  minZ: number;
  maxZ: number;
}

/** The cartoon circuit of a layout; `data`: its realistic map's shape, when it has one. */
export function planCartoon(td: TrackData, data: CartoonData | null = null): CartoonPlan {
  const seed = hashSeed(td.id);
  const style = styleOf(td.id);
  const lap = new LapModel(td, data, !!style.designed && !!data);
  const roads = new RoadIndex(lap);
  const pit = new PitModel(td, lap, (x, z) => roads.nearestLap(x, z));
  if (pit.n > 1) roads.addPit(pit);
  // a designed circuit: everything up to the barriers laid as strips along the lap, the ground under them
  const design = style.designed && data ? new Design(lap, roads, data) : null;
  const strips = design?.build(seed) ?? null;
  if (strips && pit.n > 1) buildPaddock(pit, roads, strips.asphalt);
  const laid = strips && { asphalt: strips.asphalt.mesh(), gravel: strips.gravel.mesh(), grass: strips.grass.mesh() };
  const ground = new Ground(td, roads, data, seed, laid && Object.values(laid));
  const b = new Builders();
  const keepOut: Rect[] = [];

  const barrier = design
    ? design.walls.map((w, s) => offRoads(lap, roads, s === 0 ? 1 : -1, w))
    : [barrierLine(lap, roads, ground, 1), barrierLine(lap, roads, ground, -1)];
  buildRoad(lap, b);
  for (const side of [1, -1]) buildSides(lap, roads, ground, barrier[side > 0 ? 0 : 1], side, b, !data, seed, style, !!design);
  const { tyres, boards, fences } = buildBarriers(lap, ground, barrier, b, seed, design);
  const brakeBoards = placeBrakeBoards(lap, roads, ground, barrier);
  const pitParts = pit.n > 1 ? buildPit(pit, roads, b, keepOut) : { lamps: [] };
  const gantry = buildMarks(td, lap, roads, ground, b);
  if (data) {
    // (behind the barriers only)
    const clear = design ? data.boxes.filter((x) => x.overhead || !boxOnCircuit(x, roads, lap, design)) : data.boxes;
    buildBuildings(clear, roads, b, keepOut);
  }
  const stands = placeStands(td, lap, roads, ground, barrier, keepOut, seed);
  const inside = (x: number, z: number) => {
    if (!design) return false;
    const { i } = roads.nearestLap(x, z);
    return design.within(i, (x - lap.X[i]) * lap.NX[i] + (z - lap.Z[i]) * lap.NZ[i], 5);
  };
  const trees = plantTrees(ground, keepOut, seed, inside);
  const { mountains, balloons } = farProps(roads, ground, seed);

  const collision: PlanCollision[] = [];
  const push = (surface: Surface, m: PlanMesh) => {
    if (m.indices.length) collision.push({ surface, positions: m.positions, indices: m.indices });
  };
  push('asphalt', b.roadC.mesh());
  push('asphalt', laid?.asphalt ?? ground.patches.asphalt);
  push('curb', b.kerbC.mesh());
  push('gravel', b.gravelC.mesh());
  push('gravel', laid?.gravel ?? ground.patches.gravel);
  push('sand', ground.patches.sand);
  push('grass', b.grassC.mesh());
  if (laid) push('grass', laid.grass);
  push('grass', ground.terrain);
  push('grass', ground.island);
  push('wall', b.wallC.mesh());

  return {
    layers: {
      road: b.road.mesh(),
      pit: b.pit.mesh(),
      kerb: b.kerb.mesh(),
      lines: b.lines.mesh(),
      gravel: b.gravel.mesh(),
      shoulder: b.shoulder.mesh(),
      verge: laid?.grass ?? new MeshBuilder().mesh(),
      terrain: ground.terrain,
      island: ground.island,
      cliff: ground.cliffs,
      barrier: b.barrier.mesh(),
      garage: b.garage.mesh(),
      buildings: b.buildings.mesh(),
      patchAsphalt: laid?.asphalt ?? ground.patches.asphalt,
      patchGravel: laid?.gravel ?? ground.patches.gravel,
      patchSand: ground.patches.sand,
    },
    collision,
    trees: Float32Array.from(trees),
    tyres: Float32Array.from(tyres),
    boards: Float32Array.from(boards),
    lamps: Float32Array.from(pitParts.lamps),
    fences: Float32Array.from(fences),
    brakeBoards: Float32Array.from(brakeBoards),
    stands,
    gantry,
    mountains: Float32Array.from(mountains),
    balloons: Float32Array.from(balloons),
    bounds: ground.bounds,
    groundAt: (x, z) => ground.heightAt(x, z),
    edgeAt: (x, z) => Math.min(1e4, roads.surfaceNear(x, z).fromEdge),
  };
}

/** The meshes being built: what is drawn, and the collision of each surface. */
class Builders {
  road = new MeshBuilder();
  roadC = new MeshBuilder(false);
  pit = new MeshBuilder();
  kerb = new MeshBuilder();
  kerbC = new MeshBuilder(false);
  lines = new MeshBuilder();
  gravel = new MeshBuilder();
  gravelC = new MeshBuilder(false);
  shoulder = new MeshBuilder();
  grassC = new MeshBuilder(false);
  barrier = new MeshBuilder();
  wallC = new MeshBuilder(false);
  garage = new MeshBuilder();
  buildings = new MeshBuilder();
}

/* ----------------------------------------------------------------------------------------------- the lap --- */

/** The lap's asphalt: right edge, centre, left edge, each edge on its cross slope (camber, banking); drawn dark to
 *  the road's edge and light grey on past it (the run-off band the cars may use: LAP.RUNOFF_*), one surface. */
function buildRoad(lap: LapModel, b: Builders): void {
  const { n, X, Z, NX, NZ, eL, eR, dL, dR } = lap;
  const first = b.road.count;
  const firstC = b.roadC.count;
  for (let i = 0; i < n; i++) {
    const tint = 0.97 + 0.06 * noise2(lap.S[i] / 40, 0, 0);
    const edgeC = shade(PALETTE.asphalt, tint);
    const midC = shade(PALETTE.asphaltLight, tint);
    const bandC = shade(PALETTE.runoff, tint);
    const yR = lap.heightAt(i, -1, eR[i]);
    const yL = lap.heightAt(i, 1, eL[i]);
    // drawn: band, dark edge, centre, dark edge, band (the band's two vertices at a dark edge keep its colour sharp)
    const at = (o: number, side: number, c: readonly number[]) => b.road.v(X[i] + NX[i] * side * o, lap.heightAt(i, side, o), Z[i] + NZ[i] * side * o, c);
    at(eR[i], -1, bandC);
    at(dR[i], -1, bandC);
    at(dR[i], -1, edgeC);
    b.road.v(X[i], lap.Y[i], Z[i], midC);
    at(dL[i], 1, edgeC);
    at(dL[i], 1, bandC);
    at(eL[i], 1, bandC);
    b.roadC.v(X[i] - NX[i] * eR[i], yR, Z[i] - NZ[i] * eR[i]);
    b.roadC.v(X[i], lap.Y[i], Z[i]);
    b.roadC.v(X[i] + NX[i] * eL[i], yL, Z[i] + NZ[i] * eL[i]);
  }
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    // seen from above, counter-clockwise: right edge → centre → left edge
    const a = first + i * 7;
    const c = first + j * 7;
    for (const k of [0, 2, 3, 5]) b.road.quad(a + k, c + k, c + k + 1, a + k + 1);
    const ac = firstC + i * 3;
    const cc = firstC + j * 3;
    b.roadC.quad(ac, cc, cc + 1, ac + 1);
    b.roadC.quad(ac + 1, cc + 1, cc + 2, ac + 2);
  }
}

/**
 * A strip along the lap on one side between two offsets, at the road surface's height there (its cross slope)
 * plus `hIn` / `hOut`, drawn and (with `c`) in the collision; `parts` pieces per point (kerb stripes).
 */
function sideStrip(
  lap: LapModel,
  m: MeshBuilder,
  c: MeshBuilder | null,
  side: number,
  on: (i: number) => boolean,
  inner: (i: number) => number,
  outer: (i: number) => number,
  hIn: number,
  hOut: number,
  colour: (i: number, part: number) => readonly number[],
  parts = 1,
): void {
  const { n, X, Z, NX, NZ } = lap;
  const at = (i: number, j: number, f: number, o0: number, o1: number, hh: number) => {
    const o = o0 + (o1 - o0) * f;
    const nx = (NX[i] + (NX[j] - NX[i]) * f) * side;
    const nz = (NZ[i] + (NZ[j] - NZ[i]) * f) * side;
    const y = lap.heightAt(i, side, o0) + (lap.heightAt(j, side, o1) - lap.heightAt(i, side, o0)) * f + hh;
    return [X[i] + (X[j] - X[i]) * f + nx * o, y, Z[i] + (Z[j] - Z[i]) * f + nz * o];
  };
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    if (!on(i) || !on(j)) continue;
    for (let p = 0; p < parts; p++) {
      const f0 = p / parts;
      const f1 = (p + 1) / parts;
      const quad = [
        at(i, j, f0, inner(i), inner(j), hIn),
        at(i, j, f1, inner(i), inner(j), hIn),
        at(i, j, f1, outer(i), outer(j), hOut),
        at(i, j, f0, outer(i), outer(j), hOut),
      ];
      // facing up on either side (the right side's order is mirrored)
      m.face(quad, colour(i, p), side < 0);
      if (c) c.face(quad, [1, 1, 1], side < 0);
    }
  }
}

/** One side of the lap: verge and slope, kerbs, (synthetic) apron and gravel, the painted line. */
function buildSides(
  lap: LapModel,
  roads: RoadIndex,
  ground: Ground,
  barrier: Float64Array,
  side: number,
  b: Builders,
  synthetic: boolean,
  seed: number,
  style: CircuitStyle,
  designed: boolean,
): void {
  const C = CARTOON;
  const { n, X, Z, NX, NZ } = lap;
  const s = side > 0 ? 0 : 1;
  const point = (i: number, o: number): [number, number] => [X[i] + NX[i] * side * o, Z[i] + NZ[i] * side * o];
  const edge = (i: number) => lap.edge(i, side);
  /** Grass there (not another road, not a measured surface of another kind)? */
  const grassAt = (i: number, o: number) => {
    const [x, z] = point(i, edge(i) + o);
    return !roads.onRoad(x, z) && ground.surface(x, z) === GROUND.grass;
  };
  // (a designed circuit's verges are its strips')
  const verge = new Uint8Array(n).map((_, i) => (!designed && grassAt(i, C.VERGE_W_M / 2) && grassAt(i, C.VERGE_W_M) ? 1 : 0));
  const slope = new Uint8Array(n).map((_, i) => (verge[i] && grassAt(i, C.VERGE_W_M + C.SHOULDER_W_M / 2) && grassAt(i, C.VERGE_W_M + C.SHOULDER_W_M) ? 1 : 0));
  const vergeCol = (i: number) => shade(PALETTE.verge, 0.97 + 0.06 * noise2(lap.S[i] / 30, side, seed + 3));
  sideStrip(
    lap,
    b.shoulder,
    b.grassC,
    side,
    (i) => verge[i] === 1,
    (i) => edge(i) - 0.05,
    (i) => edge(i) + C.VERGE_W_M,
    -0.01,
    -C.VERGE_DROP_M,
    vergeCol,
  );
  sideStrip(
    lap,
    b.shoulder,
    b.grassC,
    side,
    (i) => slope[i] === 1,
    (i) => edge(i) + C.VERGE_W_M - 0.02,
    (i) => edge(i) + C.VERGE_W_M + C.SHOULDER_W_M,
    -C.VERGE_DROP_M,
    -C.SHOULDER_DROP_M,
    vergeCol,
  );

  // kerbs: measured, or in the corners from the line out; none over the pit lane where it joins (a kerb there
  // stood up to a metre above the lane at Zandvoort's exit)
  const measured = lap.kerbs?.[s] ?? null;
  const corner = new Uint8Array(n).map((_, i) => (lap.radius(i) < LAP.KERB_RADIUS_M ? 1 : 0));
  const synth = measured ? null : cleanRuns(corner, 4 * LAP.UP, 2 * LAP.UP);
  const kFrom = (i: number) => (measured ? measured.from[i] : lap.limit(i, side) - LAP.KERB_UNDER_LINE_M);
  const kTo = (i: number) => (measured ? measured.to[i] : lap.limit(i, side) + LAP.KERB_W_M);
  const kOn = (i: number) => {
    if (!(measured ? measured.on[i] : (synth as Uint8Array)[i])) return false;
    const [x, z] = point(i, kTo(i));
    return !roads.onPit(x, z);
  };
  let stripe = 0;
  sideStrip(
    lap,
    b.kerb,
    b.kerbC,
    side,
    kOn,
    kFrom,
    kTo,
    0.006,
    C.KERB_H_M,
    () => style.kerb[stripe++ % 2],
    Math.max(1, Math.round(5 / LAP.UP / C.KERB_STRIPE_M)),
  );

  // synthetic run-off on the outside of tight corners: an asphalt apron, then gravel to the barrier (gravel right
  // after the kerb caught a wheel of the fastest bot at Les Combes); never over another road
  if (synthetic) {
    const gravelOn = (i: number) => {
      const w = barrier[i];
      if (Number.isNaN(w) || lap.K[i] * side >= 0 || lap.radius(i) > 260 || w - edge(i) <= C.APRON_M + 3) return false;
      return ![edge(i) + 1.5, (edge(i) + w) / 2, w - 0.5].some((o) => roads.onRoad(...point(i, o)));
    };
    const apronCol = (i: number) => shade(PALETTE.asphaltLight, 0.97 + 0.06 * noise2(lap.S[i] / 40, 0, seed));
    sideStrip(
      lap,
      b.road,
      b.roadC,
      side,
      gravelOn,
      (i) => edge(i) - 0.05,
      (i) => edge(i) + C.APRON_M,
      0,
      -0.004,
      apronCol,
    );
    sideStrip(
      lap,
      b.gravel,
      b.gravelC,
      side,
      gravelOn,
      (i) => edge(i) + C.APRON_M - 0.05,
      (i) => barrier[i] - 0.4,
      -0.005,
      -0.12,
      (i, p) => mix3(PALETTE.gravel, PALETTE.gravelDark, noise2(lap.S[i] / 12 + p, side * 3, seed + 5) * 0.6),
    );
  }

  // the painted line
  sideStrip(
    lap,
    b.lines,
    null,
    side,
    () => true,
    (i) => lap.limit(i, side) - 0.24,
    (i) => lap.limit(i, side),
    0.004,
    0.004,
    () => PALETTE.line,
  );
}

/**
 * Where a side's barrier stands (m from the centreline, the wall's middle; NaN: none): the measured wall; where none
 * was measured (or the layout has no measurements), the synthetic run-off's (or half way to another road that is
 * closer, none where it is too close), past any measured run-off. Never on a road: at a sharp junction the road
 * leaving it passes where the barrier of the road before it would stand.
 */
function barrierLine(lap: LapModel, roads: RoadIndex, ground: Ground, side: number): Float64Array {
  const C = CARTOON;
  const { n } = lap;
  const s = side > 0 ? 0 : 1;
  let line: Float64Array;
  const measured = lap.walls?.[s] ?? null;
  {
    const want = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      const r = lap.radius(i);
      const outside = lap.K[i] * side < 0;
      want[i] = !outside ? (r < 400 ? C.RUNOFF_INSIDE_M : C.RUNOFF_M) : r < 70 ? C.RUNOFF_CORNER_M : r < 140 ? 17 : r < 260 ? 12 : C.RUNOFF_M;
    }
    // the corner's run-off reaches before and after it (a running max), then eased
    const reach = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      let v = 0;
      for (let j = -6 * LAP.UP; j <= 6 * LAP.UP; j++) v = Math.max(v, want[(i + j + n) % n]);
      reach[i] = v;
    }
    const raw = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      let v = 0;
      for (let j = -4 * LAP.UP; j <= 4 * LAP.UP; j++) v += reach[(i + j + n) % n];
      const runoff = v / (8 * LAP.UP + 1);
      const e = lap.edge(i, side);
      const meet = roads.meetAt(i, side, e + 0.5, e + runoff * 2 + 4);
      const gap = meet - e;
      raw[i] = !Number.isFinite(meet) ? e + runoff : gap < C.MIN_GAP_M ? NaN : e + Math.min(runoff, gap / 2);
    }
    line = new Float64Array(n);
    for (let i = 0; i < n; i++) {
      if (Number.isNaN(raw[i])) {
        line[i] = NaN;
        continue;
      }
      let v = 0;
      let c = 0;
      for (let j = -2 * LAP.UP; j <= 2 * LAP.UP; j++) {
        const r = raw[(i + j + n) % n];
        if (!Number.isNaN(r)) {
          v += r;
          c++;
        }
      }
      line[i] = Math.min(raw[i], v / c);
    }
  }
  if (measured)
    line = withMeasured(
      lap,
      ground,
      side,
      measured.map((w) => w + C.BARRIER_T_M / 2),
      line,
    );
  return offRoads(lap, roads, side, line);
}

/** The line without the points (and the pieces after them) that stand on a road. */
function offRoads(lap: LapModel, roads: RoadIndex, side: number, line: Float64Array): Float64Array {
  const { n, X, Z, NX, NZ } = lap;
  for (let i = 0; i < n; i++) {
    const w = line[i];
    if (Number.isNaN(w)) continue;
    const j = (i + 1) % n;
    const wj = Number.isNaN(line[j]) ? w : line[j];
    const x = X[i] + NX[i] * side * w;
    const z = Z[i] + NZ[i] * side * w;
    if (roads.onRoad(x, z) || roads.onRoad((x + X[j] + NX[j] * side * wj) / 2, (z + Z[j] + NZ[j] * side * wj) / 2)) line[i] = NaN;
  }
  return line;
}

/** The barriers: grey and white concrete blocks with their face in the collision; tyre stacks; boards. */
function buildBarriers(
  lap: LapModel,
  ground: Ground,
  barrier: Float64Array[],
  b: Builders,
  seed: number,
  design: Design | null,
): { tyres: number[]; boards: number[]; fences: number[] } {
  const C = CARTOON;
  const { n, X, Y, Z, NX, NZ } = lap;
  const tyres: number[] = [];
  const boards: number[] = [];
  const fences: number[] = [];
  const t = C.BARRIER_T_M / 2;
  for (const side of [1, -1]) {
    const line = barrier[side > 0 ? 0 : 1];
    let block = 0;
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      const wi = line[i];
      const wj = line[j];
      // (a measured wall that jumps between two points is two walls: no diagonal piece between them)
      if (Number.isNaN(wi) || Number.isNaN(wj) || Math.abs(wi - wj) > 1.5) continue;
      const onx = NX[i] * side;
      const onz = NZ[i] * side;
      const ax = X[i] + NX[i] * side * wi;
      const az = Z[i] + NZ[i] * side * wi;
      const bx = X[j] + NX[j] * side * wj;
      const bz = Z[j] + NZ[j] * side * wj;
      const ra = design ? design.heightAt(i, side, wi) : lap.heightAt(i, side, wi);
      const rb = design ? design.heightAt(j, side, wj) : lap.heightAt(j, side, wj);
      const ga = design ? ra : ground.heightAt(ax, az);
      const gb = design ? rb : ground.heightAt(bx, bz);
      const topA = Math.max(ra, ga) + C.BARRIER_H_M;
      const topB = Math.max(rb, gb) + C.BARRIER_H_M;
      const botA = Math.min(ra - 0.6, ga - 0.3);
      const botB = Math.min(rb - 0.6, gb - 0.3);
      const col = Math.floor(block++ / LAP.UP) % 2 === 0 ? PALETTE.barrier : PALETTE.barrierDark;
      const P = (x: number, y: number, z: number, o: number) => [x + onx * o, y, z + onz * o];
      // front (towards the road), top, back; up-facing and outward-facing whichever side
      b.barrier.face([P(ax, botA, az, -t), P(bx, botB, bz, -t), P(bx, topB, bz, -t), P(ax, topA, az, -t)], col, side < 0);
      b.barrier.face([P(ax, topA, az, -t), P(bx, topB, bz, -t), P(bx, topB, bz, t), P(ax, topA, az, t)], PALETTE.barrierTop, side < 0);
      b.barrier.face([P(ax, botA, az, t), P(bx, botB, bz, t), P(bx, topB, bz, t), P(ax, topA, az, t)], col, side > 0);
      b.wallC.face([P(ax, botA, az, 0), P(bx, botB, bz, 0), P(bx, topB, bz, 0), P(ax, topA, az, 0)], [1, 1, 1]);
      fences.push(ax, topA, az, bx, topB, bz);
      // tyre stacks in front of the wall on the outside of tight corners
      if (lap.K[i] * side < 0 && lap.radius(i) < 110) {
        const m = Math.max(1, Math.round(Math.hypot(bx - ax, bz - az) / 0.85));
        for (let k = 0; k < m; k++) {
          const f = (k + 0.5) / m;
          const x = ax + (bx - ax) * f - onx * (t + 0.45);
          const z = az + (bz - az) * f - onz * (t + 0.45);
          tyres.push(x, design ? design.heightAt(i, side, wi - t - 0.45) : Math.max(ground.heightAt(x, z), Y[i] - 0.3), z);
        }
      }
      // chevrons behind the tightest corners, boards along the straights (every ~60 m)
      if (i % (12 * LAP.UP) === 0) {
        const yaw = Math.atan2(-onx, -onz);
        if (lap.K[i] * side < 0 && lap.radius(i) < 80) boards.push(ax + onx * 1.5, Math.max(ga, ra), az + onz * 1.5, yaw, 0);
        else if (lap.radius(i) > 600 && hash2(i, side, seed) < 0.55)
          boards.push(ax + onx * 1.2, Math.max(ga, ra), az + onz * 1.2, yaw, 1 + Math.floor(hash2(i, 7, seed) * 4));
      }
    }
  }
  return { tyres, boards, fences };
}

/**
 * The 3, 2, 1 boards before the corners that end a straight, on the corner's outside (where the cars line up for
 * it), a few metres off the asphalt: never on another road, never past the barrier.
 */
function placeBrakeBoards(lap: LapModel, roads: RoadIndex, ground: Ground, barrier: Float64Array[]): number[] {
  const C = CARTOON;
  const { n, S, X, Z, NX, NZ, TX, TZ } = lap;
  const out: number[] = [];
  // the points are evenly spaced (cartoonLap.ts resamples the lap)
  const step = S[n - 1] / (n - 1);
  const straight = Math.round(C.BRAKE_STRAIGHT_M / step);
  // a corner's entry: tight here, and no tight point over the straight before it
  let sinceTight = 0;
  // start the count from the lap's end, so a corner just after the line sees the straight before it
  for (let i = n - 1; i >= 0 && lap.radius(i) >= C.BRAKE_RADIUS_M; i--) sinceTight++;
  for (let i = 0; i < n; i++) {
    if (lap.radius(i) >= C.BRAKE_RADIUS_M) {
      sinceTight++;
      continue;
    }
    const entry = sinceTight >= straight;
    sinceTight = 0;
    if (!entry) continue;
    const side = lap.K[i] > 0 ? -1 : 1;
    const wall = barrier[side > 0 ? 0 : 1];
    for (let k = 0; k < C.BRAKE_BOARDS_M.length; k++) {
      const j = (i - Math.round(C.BRAKE_BOARDS_M[k] / step) + n) % n;
      let o = lap.edge(j, side) + C.BRAKE_BOARD_OFF_M;
      if (!Number.isNaN(wall[j])) o = Math.min(o, wall[j] - 1);
      if (o < lap.edge(j, side) + 1) continue;
      const x = X[j] + NX[j] * side * o;
      const z = Z[j] + NZ[j] * side * o;
      if (roads.onRoad(x, z, 0.5)) continue;
      // facing the cars coming: its front looks back down the lap
      out.push(x, Math.max(ground.heightAt(x, z), lap.heightAt(j, side, o) - 0.1), z, Math.atan2(-TX[j], -TZ[j]), 3 - k);
    }
  }
  return out;
}

/**
 * The measured wall, and in its gaps of FILL_MIN_RUN points or more the synthetic one, moved out past the measured
 * run-off (its end eased along the gap), within FILL_MAX_M of the asphalt.
 */
function withMeasured(lap: LapModel, ground: Ground, side: number, wall: Float64Array, synth: Float64Array): Float64Array {
  const C = CARTOON;
  const { n, X, Z, NX, NZ } = lap;
  const out = Float64Array.from(wall);
  // where the measured run-off beside the lap ends (m from the centreline): its asphalt, gravel or sand up to the
  // first 4 m of grass (past that, another road or a car park is not this corner's run-off)
  const past = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    const e = lap.edge(i, side);
    let last = e;
    for (let o = e + 1; o <= e + C.FILL_MAX_M && o - last <= 4; o += 1) {
      const t = ground.surface(X[i] + NX[i] * side * o, Z[i] + NZ[i] * side * o);
      if (t === GROUND.asphalt || t === GROUND.curb || t === GROUND.gravel || t === GROUND.sand) last = o;
    }
    past[i] = last + C.FILL_PAST_PATCH_M;
  }
  const want = new Float64Array(n).map((_, i) => {
    if (Number.isNaN(synth[i])) return NaN;
    const w = Math.max(synth[i], past[i]);
    return w > lap.edge(i, side) + C.FILL_MAX_M ? NaN : w;
  });
  // eased over ±4 points (the run-off's end moves cell by cell)
  const eased = want.map((w, i) => {
    if (Number.isNaN(w)) return NaN;
    let m = w;
    for (let j = -4; j <= 4; j++) {
      const v = want[(i + j + n) % n];
      if (!Number.isNaN(v)) m = Math.max(m, v);
    }
    return m;
  });
  const gap = new Uint8Array(n).map((_, i) => (Number.isNaN(wall[i]) && !Number.isNaN(eased[i]) ? 1 : 0));
  const fill = cleanRuns(gap, C.FILL_MIN_RUN);
  for (let i = 0; i < n; i++) if (fill[i]) out[i] = eased[i];
  return out;
}

/* ---------------------------------------------------------------------------------------------- pit lane --- */

/** The pit lane, its shoulders and line, the garages (their front a wall: the boxes are measured against it). */
function buildPit(pit: PitModel, roads: RoadIndex, b: Builders, keepOut: Rect[]): { lamps: number[] } {
  const C = CARTOON;
  const { n, Y, away } = pit;
  const lamps: number[] = [];
  const first = b.pit.count;
  const firstC = b.roadC.count;
  // where the lane lies on the lap's asphalt (its entry and exit) it runs under the lap, rising again past the edge:
  // drawn flat at its own height it covered the lap's edge and its painted line (after La Source the line vanished in
  // stretches), and with only two points across it came up through the road in a wedge at the Bus Stop
  const COLS = 6;
  for (let k = 0; k < n; k++) {
    const tint = 0.97 + 0.05 * noise2(k / 15, 9, 0);
    for (let c = 0; c <= COLS; c++) {
      const [x, z] = pit.at(k, -pit.inner() + ((pit.inner() + pit.outer(k)) * c) / COLS);
      const r = roads.lapSurface(x, z);
      const y = r.fromEdge < 6 ? Math.min(Y[k], r.y - 0.04 + 0.1 * Math.max(0, r.fromEdge - 0.5)) : Y[k];
      b.pit.v(x, y, z, shade(PALETTE.pit, tint));
      b.roadC.v(x, y - 0.004, z);
    }
  }
  for (let k = 0; k < n - 1; k++)
    for (const [m, f] of [
      [b.pit, first],
      [b.roadC, firstC],
    ] as const)
      for (let c = 0; c < COLS; c++) {
        const a = f + k * (COLS + 1) + c;
        const d = a + COLS + 1;
        // up-facing whichever side the garages are on
        if (away > 0) m.quad(a, d, d + 1, a + 1);
        else m.quad(a, a + 1, d + 1, d);
      }
  // shoulders where the lane is off the circuit, never over the circuit's asphalt (a ceiling over it where the lane
  // runs higher)
  for (let k = 0; k < n - 1; k++) {
    if (pit.trackDist[k] < PIT.HALF_M + 2) continue;
    for (const sgn of [-1, 1]) {
      const o0 = sgn < 0 ? -pit.inner() : pit.outer(k);
      const o1 = sgn < 0 ? -pit.inner() : pit.outer(k + 1);
      const p0 = pit.at(k, o0);
      const p1 = pit.at(k + 1, o1);
      const p2 = pit.at(k + 1, o1 + sgn * C.SHOULDER_W_M);
      const p3 = pit.at(k, o0 + sgn * C.SHOULDER_W_M);
      if (roads.onRoad(...p2, 1, true) || roads.onRoad(...p3, 1, true) || roads.onRoad((p0[0] + p2[0]) / 2, (p0[1] + p2[1]) / 2, 1, true)) continue;
      const quad = [
        [p0[0], Y[k] - 0.01, p0[1]],
        [p1[0], Y[k + 1] - 0.01, p1[1]],
        [p2[0], Y[k + 1] - C.SHOULDER_DROP_M, p2[1]],
        [p3[0], Y[k] - C.SHOULDER_DROP_M, p3[1]],
      ];
      // a strip on the lane's left (as driven) runs inner → next inner → next outer
      const flip = sgn * away < 0;
      b.shoulder.face(quad, PALETTE.verge, flip);
      b.grassC.face(quad, [1, 1, 1], flip);
    }
  }
  // the line on the circuit side, never on the circuit's asphalt (where the lane merges it crossed the track)
  for (let k = 0; k < n - 1; k++) {
    const q = [pit.at(k, -pit.inner() + 0.15), pit.at(k + 1, -pit.inner() + 0.15), pit.at(k + 1, -pit.inner() + 0.45), pit.at(k, -pit.inner() + 0.45)];
    if (q.some(([x, z]) => roads.onRoad(x, z, 0.3, true))) continue;
    const ys = [Y[k], Y[k + 1], Y[k + 1], Y[k]];
    b.lines.face(
      q.map(([x, z], i) => [x, ys[i] + 0.004, z]),
      PALETTE.line,
      away < 0,
    );
  }
  // the garages along the service zone: white walls, coloured doors, a window band, a terracotta roof
  const g0 = Math.max(0, pit.boxFrom - 2);
  const g1 = Math.min(n - 1, pit.boxTo + 2);
  const rect: Rect = { minX: Infinity, maxX: -Infinity, minZ: Infinity, maxZ: -Infinity };
  const front = PIT.BOX_M + 0.3;
  const back = front + C.GARAGE_DEPTH_M;
  const flip = away < 0;
  for (let k = g0; k < g1; k++) {
    const [fax, faz] = pit.at(k, front);
    const [fbx, fbz] = pit.at(k + 1, front);
    const [bax, baz] = pit.at(k, back);
    const [bbx, bbz] = pit.at(k + 1, back);
    for (const [x, z] of [
      [fax, faz],
      [bax, baz],
    ]) {
      rect.minX = Math.min(rect.minX, x);
      rect.maxX = Math.max(rect.maxX, x);
      rect.minZ = Math.min(rect.minZ, z);
      rect.maxZ = Math.max(rect.maxZ, z);
    }
    const y0 = Math.min(Y[k], Y[k + 1]) - 0.5;
    const yf = Math.max(Y[k], Y[k + 1]);
    const top = yf + C.GARAGE_H_M;
    const doorCol = PALETTE.doors[Math.floor((k - g0) / 4) % PALETTE.doors.length];
    const band = (h0: number, h1: number, col: readonly number[]) =>
      b.garage.face(
        [
          [fax, h0, faz],
          [fbx, h0, fbz],
          [fbx, h1, fbz],
          [fax, h1, faz],
        ],
        col,
        flip,
      );
    band(y0, yf + 0.25, PALETTE.wall);
    band(yf + 0.25, yf + 4.6, (k - g0) % 4 === 3 ? PALETTE.wall : doorCol);
    band(yf + 4.6, yf + 5.3, PALETTE.wall);
    band(yf + 5.3, yf + 6.5, PALETTE.window);
    band(yf + 6.5, top, PALETTE.wall);
    b.garage.face(
      [
        [bbx, y0, bbz],
        [bax, y0, baz],
        [bax, top - 0.8, baz],
        [bbx, top - 0.8, bbz],
      ],
      PALETTE.wall,
      flip,
    );
    const [ox0, oz0] = pit.at(k, front - 1.2);
    const [ox1, oz1] = pit.at(k + 1, front - 1.2);
    b.garage.face(
      [
        [ox0, top + 0.2, oz0],
        [ox1, top + 0.2, oz1],
        [bbx, top - 0.8, bbz],
        [bax, top - 0.8, baz],
      ],
      PALETTE.roof,
      flip,
    );
    b.wallC.face(
      [
        [fax, y0, faz],
        [fbx, y0, fbz],
        [fbx, top, fbz],
        [fax, top, faz],
      ],
      [1, 1, 1],
    );
    if ((k - g0) % 16 === 0) {
      const [lx, lz] = pit.at(k, -pit.inner() - 1.4);
      lamps.push(lx, Y[k], lz, Math.atan2(pit.TX[k], pit.TZ[k]));
    }
  }
  for (const k of [g0, g1]) {
    const [fx, fz] = pit.at(k, front);
    const [bx, bz] = pit.at(k, back);
    const end = [
      [fx, Y[k] - 0.5, fz],
      [bx, Y[k] - 0.5, bz],
      [bx, Y[k] + C.GARAGE_H_M - 0.8, bz],
      [fx, Y[k] + C.GARAGE_H_M, fz],
    ];
    b.garage.face(end, PALETTE.wall);
    b.garage.face(end, PALETTE.wall, true);
  }
  if (g1 > g0) keepOut.push({ minX: rect.minX - 4, maxX: rect.maxX + 4, minZ: rect.minZ - 4, maxZ: rect.maxZ + 4 });
  return { lamps };
}

/** A designed circuit's paddock: one clean apron of asphalt behind the garages, the length of the service zone. */
function buildPaddock(pit: PitModel, roads: RoadIndex, m: MeshBuilder): void {
  const PADDOCK_M = 30;
  const COLS = 12;
  const from = PIT.BOX_M;
  const first = m.count;
  const k0 = Math.max(0, pit.boxFrom - 4);
  const k1 = Math.min(pit.n - 1, pit.boxTo + 4);
  for (let k = k0; k <= k1; k++) {
    // short of any other road behind the garages (after La Source the pit exit closes in on them)
    let depth = CARTOON.GARAGE_DEPTH_M + PADDOCK_M;
    for (let o = from + 2; o < from + depth; o += 1) if (roads.onRoad(...pit.at(k, o), 9)) depth = o - from;
    for (let c = 0; c <= COLS; c++) {
      const [x, z] = pit.at(k, from + (depth * c) / COLS);
      m.v(x, Math.min(pit.Y[k] - 0.02, roads.capNear(x, z, 0.05, 0.1)), z, PALETTE.apron);
    }
  }
  for (let k = 0; k < k1 - k0; k++)
    for (let c = 0; c < COLS; c++) {
      const a = first + k * (COLS + 1) + c;
      const b = a + COLS + 1;
      if (pit.away > 0) m.quad(a, b, b + 1, a + 1);
      else m.quad(a, a + 1, b + 1, b);
    }
}

/** Does a building stand on the circuit (inside the barriers)? */
function boxOnCircuit(box: CartoonBox, roads: RoadIndex, lap: LapModel, design: Design): boolean {
  const ax = Math.sin(box.yaw);
  const az = Math.cos(box.yaw);
  for (let u = -1; u <= 1; u += 0.25)
    for (const w of [-1, 0, 1]) {
      const x = box.x + ax * u * box.len * 0.5 - az * w * box.wid * 0.5;
      const z = box.z + az * u * box.len * 0.5 + ax * w * box.wid * 0.5;
      const { i } = roads.nearestLap(x, z);
      if (roads.onRoad(x, z, 5) || design.within(i, (x - lap.X[i]) * lap.NX[i] + (z - lap.Z[i]) * lap.NZ[i], 3)) return true;
    }
  return false;
}

/* --------------------------------------------------------------------------- lines, grid, gantry, stands --- */

/** The chequered finish line, the start line, the grid marks and the start gantry. */
function buildMarks(td: TrackData, lap: LapModel, roads: RoadIndex, ground: Ground, b: Builders): CartoonPlan['gantry'] {
  /** A painted rectangle across the road at p: from..to along d, w0..w1 across (left positive). */
  const across = (p: readonly number[], d: readonly number[], from: number, to: number, w0: number, w1: number, col: readonly number[], lift: number) => {
    const sx = d[2];
    const sz = -d[0];
    const corner = (u: number, w: number) => {
      const x = p[0] + d[0] * u + sx * w;
      const z = p[2] + d[2] * u + sz * w;
      return [x, roads.lapSurface(x, z).y + lift, z];
    };
    b.lines.face([corner(from, w0), corner(to, w0), corner(to, w1), corner(from, w1)], col);
  };
  const fin = (td as TrackData & { finishLine?: { p: number[]; d: number[] } }).finishLine ?? td.startLine;
  if (fin) {
    const { i } = roads.nearestLap(fin.p[0], fin.p[2]);
    const sq = 0.9;
    for (let w = -lap.eR[i]; w < lap.eL[i] - 0.01; w += sq)
      for (let r = 0; r < 2; r++) {
        const dark = (Math.round((w + 100) / sq) + r) % 2 === 0;
        across(fin.p, fin.d, -sq + r * sq, r * sq, w, Math.min(lap.eL[i], w + sq), dark ? PALETTE.chequer : PALETTE.line, 0.005);
      }
  }
  if (td.startLine && fin !== td.startLine) {
    const { i } = roads.nearestLap(td.startLine.p[0], td.startLine.p[2]);
    across(td.startLine.p, td.startLine.d, -0.25, 0.25, -lap.eR[i], lap.eL[i], PALETTE.line, 0.005);
  }
  for (const g of td.grid) across([g.p[0], 0, g.p[2]], [Math.sin(g.yaw), 0, Math.cos(g.yaw)], 2.4, 2.7, -1.4, 1.4, PALETTE.line, 0.006);
  if (!td.startLine) return null;
  const p = td.startLine.p;
  const { i } = roads.nearestLap(p[0], p[2]);
  const sx = td.startLine.d[2];
  const sz = -td.startLine.d[0];
  const ax = p[0] + sx * (lap.eL[i] + 2.2);
  const az = p[2] + sz * (lap.eL[i] + 2.2);
  const bx = p[0] - sx * (lap.eR[i] + 2.2);
  const bz = p[2] - sz * (lap.eR[i] + 2.2);
  return { ax, ay: ground.heightAt(ax, az), az, bx, by: ground.heightAt(bx, bz), bz, h: lap.Y[i] + 7.2 };
}

/** Grandstands by the start and outside a few corners, clear of every road, building and of each other. */
function placeStands(td: TrackData, lap: LapModel, roads: RoadIndex, ground: Ground, barrier: Float64Array[], keepOut: Rect[], seed: number): StandPlan[] {
  const { n, X, Z, TX, TZ, NX, NZ, S, K } = lap;
  const stands: StandPlan[] = [];
  const startS = td.startLine ? S[roads.nearestLap(td.startLine.p[0], td.startLine.p[2]).i] : 0;
  const cand: { i: number; side: number; score: number }[] = [];
  for (let i = 0; i < n; i += 4 * LAP.UP)
    for (const side of [1, -1]) {
      if (Number.isNaN(barrier[side > 0 ? 0 : 1][i]) || lap.radius(i) < 120) continue;
      const outside = K[(i + 10 * LAP.UP) % n] * side < 0 || K[(i - 10 * LAP.UP + n) % n] * side < 0;
      cand.push({ i, side, score: (lap.loopDistance(S[i], startS) < 260 ? 3 : 0) + (outside ? 1.5 : 0) + hash2(i, side, seed + 11) });
    }
  cand.sort((a, c) => c.score - a.score);
  const max = Math.min(7, Math.max(3, Math.round(td.length / 900)));
  const length = 48;
  const depth = 13;
  for (const c of cand) {
    if (stands.length >= max) break;
    const off = barrier[c.side > 0 ? 0 : 1][c.i] + 3;
    const nx = NX[c.i] * c.side;
    const nz = NZ[c.i] * c.side;
    const cx = X[c.i] + nx * (off + depth / 2);
    const cz = Z[c.i] + nz * (off + depth / 2);
    const corners = [
      [-length / 2, 0],
      [length / 2, 0],
      [-length / 2, depth],
      [length / 2, depth],
    ].map(([u, w]) => [X[c.i] + TX[c.i] * u + nx * (off + w), Z[c.i] + TZ[c.i] * u + nz * (off + w)]);
    if (corners.some(([x, z]) => roads.onRoad(x, z, 4) || ground.surface(x, z) !== GROUND.grass)) continue;
    if (keepOut.some((k) => cx > k.minX - 30 && cx < k.maxX + 30 && cz > k.minZ - 30 && cz < k.maxZ + 30)) continue;
    if (stands.some((o) => Math.hypot(o.x - cx, o.z - cz) < 140) || !ground.near(cx, cz)) continue;
    stands.push({ x: cx, y: Math.min(...corners.map(([x, z]) => ground.heightAt(x, z))), z: cz, ax: TX[c.i], az: TZ[c.i], tx: -nx, tz: -nz, length });
    const xs = corners.map((q) => q[0]);
    const zs = corners.map((q) => q[1]);
    keepOut.push({ minX: Math.min(...xs) - 4, maxX: Math.max(...xs) + 4, minZ: Math.min(...zs) - 4, maxZ: Math.max(...zs) + 4 });
  }
  return stands;
}

/* --------------------------------------------------------------------------------------------- buildings --- */

/**
 * The real map's buildings and structures as cartoon blocks: pastel walls, a window band on the tall ones, a
 * coloured roof; standing ones are walls for the physics. Left out: ones on a road or in the garages' place, and
 * structures over a road that do not clear it.
 */
function buildBuildings(boxes: CartoonBox[], roads: RoadIndex, b: Builders, keepOut: Rect[]): void {
  for (const box of boxes) {
    const ax = Math.sin(box.yaw);
    const az = Math.cos(box.yaw);
    const corner = (u: number, w: number): [number, number] => [
      box.x + ax * u * box.len * 0.5 - az * w * box.wid * 0.5,
      box.z + az * u * box.len * 0.5 + ax * w * box.wid * 0.5,
    ];
    const pts = [corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1)];
    const probes = [...pts, corner(0, 0), corner(-1, 0), corner(1, 0), corner(0, -1), corner(0, 1)];
    if (box.overhead) {
      // clear of the highest road under it
      const under = Math.max(...[roads.lapSurface(box.x, box.z), roads.pitSurface(box.x, box.z)].map((r) => (r.fromEdge < 2 ? r.y : -Infinity)));
      if (!Number.isFinite(under) || box.y0 < under + CARTOON.OVERHEAD_CLEAR_M) continue;
    } else if (probes.some(([x, z]) => roads.onRoad(x, z, 0.5))) continue;
    if (keepOut.some((k) => probes.some(([x, z]) => x > k.minX && x < k.maxX && z > k.minZ && z < k.maxZ))) continue;
    const h = hash2(Math.round(box.x), Math.round(box.z), 77);
    const wall = box.overhead ? PALETTE.barrierDark : PALETTE.walls[Math.floor(h * PALETTE.walls.length)];
    const roof = box.overhead ? PALETTE.barrierTop : PALETTE.roofs[Math.floor(((h * 7) % 1) * PALETTE.roofs.length)];
    const height = box.y1 - box.y0;
    // a pitched roof on the smaller ones (its ridge along the length), a flat one with a parapet on the large
    const pitched = !box.overhead && box.wid <= 18 && height < 14;
    const ridgeH = pitched ? Math.min(5, box.wid * 0.32) : 0;
    for (let e = 0; e < 4; e++) {
      const [x0, z0] = pts[e];
      const [x1, z1] = pts[(e + 1) % 4];
      // outward-facing (the corners' order runs the other way round)
      const face = (y0: number, y1: number, col: readonly number[]) =>
        b.buildings.face(
          [
            [x0, y0, z0],
            [x1, y0, z1],
            [x1, y1, z1],
            [x0, y1, z0],
          ],
          col,
          true,
        );
      if (box.overhead) face(box.y0, box.y1, wall);
      else {
        // a dark plinth, then storeys of 3.5 m, each a wall with a window band (none on short walls)
        const plinth = Math.min(0.6, height * 0.1);
        face(box.y0, box.y0 + plinth, shade(wall, 0.6));
        const long = Math.hypot(x1 - x0, z1 - z0) > 3.5;
        let y = box.y0 + plinth;
        while (y < box.y1 - 0.01) {
          const top = Math.min(box.y1, y + 3.5);
          if (long && top - y > 2.4) {
            face(y, y + 1.1, wall);
            face(y + 1.1, y + 2.3, PALETTE.window);
            face(y + 2.3, top, wall);
          } else face(y, top, wall);
          y = top;
        }
      }
      if (!box.overhead)
        b.wallC.face(
          [
            [x0, box.y0, z0],
            [x1, box.y0, z1],
            [x1, box.y1, z1],
            [x0, box.y1, z0],
          ],
          [1, 1, 1],
        );
    }
    if (pitched) {
      // the ridge along the length, gables at the ends, eaves 0.5 m out
      const eave = 0.5;
      const out = (u: number, w: number): [number, number] => [
        box.x + ax * u * (box.len * 0.5 + eave) - az * w * (box.wid * 0.5 + eave),
        box.z + az * u * (box.len * 0.5 + eave) + ax * w * (box.wid * 0.5 + eave),
      ];
      const ridge = (u: number): [number, number] => [box.x + ax * u * (box.len * 0.5 + eave), box.z + az * u * (box.len * 0.5 + eave)];
      const yE = box.y1 - 0.25;
      const yR = box.y1 + ridgeH;
      const [a0, a1, a2, a3] = [out(-1, -1), out(1, -1), out(1, 1), out(-1, 1)];
      const [r0, r1] = [ridge(-1), ridge(1)];
      // the two slopes (each seen from above), double-sided by drawing both windings
      for (const [p, q] of [
        [a0, a1],
        [a2, a3],
      ] as const) {
        const rp = p === a0 ? r0 : r1;
        const rq = q === a1 ? r1 : r0;
        const quad = [
          [p[0], yE, p[1]],
          [q[0], yE, q[1]],
          [rq[0], yR, rq[1]],
          [rp[0], yR, rp[1]],
        ];
        b.buildings.face(quad, roof, false);
        b.buildings.face(quad, roof, true);
      }
      // gables: the wall's triangle under each end of the ridge
      for (const u of [-1, 1]) {
        const [g0, g1] = [corner(u, -1), corner(u, 1)];
        const r = [box.x + ax * u * box.len * 0.5, box.z + az * u * box.len * 0.5];
        const v0 = b.buildings.v(g0[0], box.y1, g0[1], wall);
        const v1 = b.buildings.v(g1[0], box.y1, g1[1], wall);
        const v2 = b.buildings.v(r[0], yR - 0.2, r[1], wall);
        b.buildings.tri(v0, v1, v2);
        b.buildings.tri(v0, v2, v1);
      }
    } else {
      b.buildings.face(
        pts.map(([x, z]) => [x, box.y1, z]),
        roof,
        true,
      );
      if (!box.overhead && box.len > 8 && box.wid > 8)
        // a parapet round the flat roof
        for (let e = 0; e < 4; e++) {
          const [x0, z0] = pts[e];
          const [x1, z1] = pts[(e + 1) % 4];
          b.buildings.face(
            [
              [x0, box.y1, z0],
              [x1, box.y1, z1],
              [x1, box.y1 + 0.6, z1],
              [x0, box.y1 + 0.6, z0],
            ],
            shade(wall, 0.85),
            true,
          );
          b.buildings.face(
            [
              [x0, box.y1, z0],
              [x1, box.y1, z1],
              [x1, box.y1 + 0.6, z1],
              [x0, box.y1 + 0.6, z0],
            ],
            shade(wall, 0.75),
            false,
          );
        }
    }
    if (box.overhead)
      b.buildings.face(
        pts.map(([x, z]) => [x, box.y0, z]),
        wall,
      );
    const xs = pts.map((p) => p[0]);
    const zs = pts.map((p) => p[1]);
    keepOut.push({ minX: Math.min(...xs) - 3, maxX: Math.max(...xs) + 3, minZ: Math.min(...zs) - 3, maxZ: Math.max(...zs) + 3 });
  }
}

/* ------------------------------------------------------------------------------------------ trees, far props --- */

/** Trees in clusters on the grass, clear of the roads, the buildings and the stands; sparser far out. */
function plantTrees(ground: Ground, keepOut: Rect[], seed: number, inside: (x: number, z: number) => boolean): number[] {
  const C = CARTOON;
  const r = mulberry32(seed + 61);
  const trees: number[] = [];
  const blocked = (x: number, z: number) => keepOut.some((k) => x > k.minX && x < k.maxX && z > k.minZ && z < k.maxZ);
  const add = (x: number, z: number, far: boolean) => {
    const forest = noise2(x / 160, z / 160, seed + 71);
    if (r() > (far ? 0.15 + forest * 0.55 : 0.12 + forest * 0.62)) return;
    const kind = forest > 0.62 ? 0 : r() < 0.18 ? 2 : r() < 0.55 ? 1 : 0;
    trees.push(x, ground.heightAt(x, z), z, (kind === 2 ? 11 : kind === 0 ? 9 : 7) * (0.75 + r() * 0.6), kind, r());
  };
  const b = ground.bounds;
  for (const far of [false, true]) {
    const step = far ? C.TREE_STEP_FAR_M : C.TREE_STEP_M;
    for (let z = b.minZ; z < b.maxZ; z += step)
      for (let x = b.minX; x < b.maxX; x += step) {
        const px = x + (r() - 0.5) * step * 0.9;
        const pz = z + (r() - 0.5) * step * 0.9;
        if (ground.near(px, pz) === far || blocked(px, pz)) continue;
        if (far ? !ground.onIsland(px, pz, 1) : ground.fromRoad(px, pz) < C.TREE_CLEAR_M || ground.surface(px, pz) !== GROUND.grass || inside(px, pz)) continue;
        add(px, pz, far);
      }
  }
  // too many on a long layout: a fair share everywhere
  if (trees.length / 6 <= C.TREE_MAX) return trees;
  const keep: number[] = [];
  const f = C.TREE_MAX / (trees.length / 6);
  for (let t = 0; t < trees.length; t += 6) if (hash2(t, 3, seed) < f) keep.push(...trees.slice(t, t + 6));
  return keep;
}

/** A few peaks on the island's rim, out of the way of the roads, and balloons over it. */
function farProps(roads: RoadIndex, ground: Ground, seed: number): { mountains: number[]; balloons: number[] } {
  const r = mulberry32(seed + 81);
  const b = roads.bounds;
  const cx = (b.minX + b.maxX) / 2;
  const cz = (b.minZ + b.maxZ) / 2;
  const rad = Math.max(b.maxX - b.minX, b.maxZ - b.minZ) / 2;
  const mountains: number[] = [];
  for (let k = 0; k < 40 && mountains.length < 7 * 5; k++) {
    const a = r() * Math.PI * 2;
    const d = rad + 180 + r() * 200;
    const x = cx + Math.cos(a) * d;
    const z = cz + Math.sin(a) * d;
    // well away from every road (a peak a hundred metres from Spa's Kemmel straight filled the view)
    if (!ground.onIsland(x, z, 2) || roads.anyWithin(x, z, 350) || ground.near(x, z)) continue;
    const h = 90 + r() * 150;
    mountains.push(x, ground.heightAt(x, z) - 4, z, h * (0.7 + r() * 0.4), h);
  }
  const balloons: number[] = [];
  for (let k = 0; k < 9; k++) {
    const a = r() * Math.PI * 2;
    const d = r() * (rad + 200);
    balloons.push(cx + Math.cos(a) * d, b.maxY + 70 + r() * 110, cz + Math.sin(a) * d, 6 + r() * 4, Math.floor(r() * 1000));
  }
  return { mountains, balloons };
}
