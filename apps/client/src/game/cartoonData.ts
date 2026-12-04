/**
 * What a cartoon circuit keeps of its realistic map (assets/cartoon/<layout>.json, written offline by
 * tools/asset-pipeline/cartoon_extract.ts from the map's collision and scenery): the shape, not the look. The lap's
 * real asphalt widths, camber, kerbs and walls per centreline point; the ground around it (which surface, at which
 * height: the other roads, run-offs, gravel traps, the landform); the buildings and structures as boxes. A few
 * hundred kilobytes instead of the map's 19-32 MB, and the cartoon circuit takes the real one's shape
 * (cartoonPlan.ts). A layout without the file still gets a circuit, planned from its centreline alone.
 *
 * The ground grids store values only for their cells near the roads; which cells those are is computed here, the
 * same way in the tool and in the browser, so the file needs no mask.
 */
import type { TrackData } from '@apex/shared';

/** File version; a file of another version is ignored (the circuit is planned without it). */
export const CARTOON_DATA_VERSION = 1;

/** The two ground grids: cell size (m) and how far from a road a cell is kept (m). */
export const GROUND_GRID = { fine: { cell: 2.5, reach: 45 }, coarse: { cell: 8, reach: 150 } } as const;

/** Surface codes of the fine grid. */
export const GROUND = { none: 0, grass: 1, asphalt: 2, curb: 3, gravel: 4, sand: 5 } as const;

/** No height measured at this cell (the real map has nothing there). */
export const NO_HEIGHT = 0xffff;

/** A box of the real map's buildings and structures. */
export interface CartoonBox {
  x: number;
  z: number;
  /** Rotation about the vertical (rad): `len` runs along (sin yaw, cos yaw). */
  yaw: number;
  len: number;
  wid: number;
  /** Bottom and top heights (m). An overhead structure (a bridge, a gantry) has its bottom above the ground. */
  y0: number;
  y1: number;
  overhead: boolean;
}

/** The file as stored: per-point arrays in cm, grids as base64. */
export interface CartoonDataFile {
  v: number;
  id: string;
  /** Centreline points the per-point arrays follow (the layout's own count). */
  n: number;
  lap: {
    /** Real road height at the centreline (cm). */
    y: number[];
    /** Asphalt (and kerb) reaching out from the centreline, left / right (cm). */
    asphL: number[];
    asphR: number[];
    /** Edge height minus centre height at the painted line, left / right (cm): camber, banking. */
    camL: number[];
    camR: number[];
    /** Kerb from / to (cm from the centreline; 0, 0 = none), left / right. */
    kerbL: number[][];
    kerbR: number[][];
    /** Wall distance from the centreline (cm; 0 = none within reach), left / right. */
    wallL: number[];
    wallR: number[];
  };
  /** Fine grid: GROUND codes (base64 bytes) and heights (base64 little-endian uint16, cm above `base`); how far from
   *  the roads it reaches (m), when not GROUND_GRID's (the oval's whole infield, its road course in it). */
  fine: { base: number; type: string; h: string; reach?: number };
  /** Coarse grid: heights only. */
  coarse: { base: number; h: string };
  /** Boxes: x, z, yaw, len, wid, y0, y1, overhead (0/1), each rounded to 0.1 m (yaw to 0.01). */
  boxes: number[][];
}

/** The file decoded: metres, typed arrays. */
export interface CartoonData {
  n: number;
  lapY: Float64Array;
  asphL: Float64Array;
  asphR: Float64Array;
  camL: Float64Array;
  camR: Float64Array;
  kerbL: Float64Array;
  kerbLTo: Float64Array;
  kerbR: Float64Array;
  kerbRTo: Float64Array;
  wallL: Float64Array;
  wallR: Float64Array;
  fine: GroundGrid;
  coarse: GroundGrid;
  boxes: CartoonBox[];
}

/** A ground grid's cells near the roads, in row-major order, and what was measured there. */
export interface GroundGrid {
  x0: number;
  z0: number;
  cell: number;
  nx: number;
  nz: number;
  /** Index of each kept cell's value in `type` / `h`, or -1 for a cell not kept (nx × nz). */
  slot: Int32Array;
  /** Cells kept, in order. */
  cells: Int32Array;
  type: Uint8Array | null;
  /** Heights (m), NaN where nothing was measured. */
  h: Float32Array;
}

/**
 * The grid of cells within `reach` of the layout's roads (every centreline point and the pit lane's), its cell
 * centres at x0 + (i + 0.5) cell. Deterministic: the tool and the browser get the same cells from the same layout.
 */
export function groundGrid(td: TrackData, cell: number, reach: number): Omit<GroundGrid, 'type' | 'h'> {
  const pts: number[] = [];
  const cl = td.centerline;
  for (let i = 0; i < cl.length; i += 3) pts.push(cl[i], cl[i + 2]);
  for (const p of td.pitLane?.points ?? []) pts.push(p[0], p[2]);
  let minX = Infinity;
  let maxX = -Infinity;
  let minZ = Infinity;
  let maxZ = -Infinity;
  for (let i = 0; i < pts.length; i += 2) {
    minX = Math.min(minX, pts[i]);
    maxX = Math.max(maxX, pts[i]);
    minZ = Math.min(minZ, pts[i + 1]);
    maxZ = Math.max(maxZ, pts[i + 1]);
  }
  const x0 = Math.floor((minX - reach) / cell) * cell;
  const z0 = Math.floor((minZ - reach) / cell) * cell;
  const nx = Math.ceil((maxX + reach - x0) / cell) + 1;
  const nz = Math.ceil((maxZ + reach - z0) / cell) + 1;
  const keep = new Uint8Array(nx * nz);
  const r = Math.ceil(reach / cell) + 1;
  const reach2 = reach * reach;
  for (let i = 0; i < pts.length; i += 2) {
    const cx = Math.floor((pts[i] - x0) / cell);
    const cz = Math.floor((pts[i + 1] - z0) / cell);
    for (let dz = -r; dz <= r; dz++) {
      const z = cz + dz;
      if (z < 0 || z >= nz) continue;
      const wz = z0 + (z + 0.5) * cell - pts[i + 1];
      for (let dx = -r; dx <= r; dx++) {
        const x = cx + dx;
        if (x < 0 || x >= nx) continue;
        const wx = x0 + (x + 0.5) * cell - pts[i];
        if (wx * wx + wz * wz <= reach2) keep[z * nx + x] = 1;
      }
    }
  }
  const slot = new Int32Array(nx * nz).fill(-1);
  const cells: number[] = [];
  for (let v = 0; v < keep.length; v++)
    if (keep[v]) {
      slot[v] = cells.length;
      cells.push(v);
    }
  return { x0, z0, cell, nx, nz, slot, cells: Int32Array.from(cells) };
}

/* ------------------------------------------------------------------------------------------------ encoding --- */

export function toBase64(bytes: Uint8Array): string {
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

export function fromBase64(s: string): Uint8Array {
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

/** Heights (m) as uint16 cm above `base` (NaN → NO_HEIGHT), base64. */
export function encodeHeights(h: ArrayLike<number>, base: number): string {
  const u = new Uint16Array(h.length);
  for (let i = 0; i < h.length; i++) u[i] = Number.isNaN(h[i]) ? NO_HEIGHT : Math.max(0, Math.min(NO_HEIGHT - 1, Math.round((h[i] - base) * 100)));
  return toBase64(new Uint8Array(u.buffer));
}

function decodeHeights(s: string, base: number, count: number): Float32Array {
  const b = fromBase64(s);
  const dv = new DataView(b.buffer, b.byteOffset, b.byteLength);
  const out = new Float32Array(count).fill(NaN);
  for (let i = 0; i < count && i * 2 + 1 < b.length; i++) {
    const v = dv.getUint16(i * 2, true);
    if (v !== NO_HEIGHT) out[i] = base + v / 100;
  }
  return out;
}

/** The file for this layout decoded, or null when it is for another version of the layout. */
export function decodeCartoonData(td: TrackData, f: CartoonDataFile): CartoonData | null {
  const n = td.centerline.length / 3;
  if (!f || f.v !== CARTOON_DATA_VERSION || f.n !== n || f.lap.y.length !== n) return null;
  const m = (a: number[]) => Float64Array.from(a, (v) => v / 100);
  const fineGrid = groundGrid(td, GROUND_GRID.fine.cell, f.fine.reach ?? GROUND_GRID.fine.reach);
  const coarseGrid = groundGrid(td, GROUND_GRID.coarse.cell, GROUND_GRID.coarse.reach);
  const fineType = fromBase64(f.fine.type);
  if (fineType.length !== fineGrid.cells.length) return null;
  return {
    n,
    lapY: m(f.lap.y),
    asphL: m(f.lap.asphL),
    asphR: m(f.lap.asphR),
    camL: m(f.lap.camL),
    camR: m(f.lap.camR),
    kerbL: Float64Array.from(f.lap.kerbL, (k) => k[0] / 100),
    kerbLTo: Float64Array.from(f.lap.kerbL, (k) => k[1] / 100),
    kerbR: Float64Array.from(f.lap.kerbR, (k) => k[0] / 100),
    kerbRTo: Float64Array.from(f.lap.kerbR, (k) => k[1] / 100),
    wallL: m(f.lap.wallL),
    wallR: m(f.lap.wallR),
    fine: { ...fineGrid, type: fineType, h: decodeHeights(f.fine.h, f.fine.base, fineGrid.cells.length) },
    coarse: { ...coarseGrid, type: null, h: decodeHeights(f.coarse.h, f.coarse.base, coarseGrid.cells.length) },
    boxes: f.boxes.map(([x, z, yaw, len, wid, y0, y1, o]) => ({ x, z, yaw, len, wid, y0, y1, overhead: o === 1 })),
  };
}

/** A grid's height at (x, z): bilinear between the four cell centres around it, NaN where one is missing. */
export function gridHeight(g: GroundGrid, x: number, z: number): number {
  const fx = (x - g.x0) / g.cell - 0.5;
  const fz = (z - g.z0) / g.cell - 0.5;
  const cx = Math.floor(fx);
  const cz = Math.floor(fz);
  if (cx < 0 || cz < 0 || cx >= g.nx - 1 || cz >= g.nz - 1) return NaN;
  const u = fx - cx;
  const w = fz - cz;
  const at = (dx: number, dz: number) => {
    const s = g.slot[(cz + dz) * g.nx + cx + dx];
    return s < 0 ? NaN : g.h[s];
  };
  const a = at(0, 0);
  const b = at(1, 0);
  const c = at(0, 1);
  const d = at(1, 1);
  return a * (1 - u) * (1 - w) + b * u * (1 - w) + c * (1 - u) * w + d * u * w;
}

/** A fine-grid cell's surface code at (x, z) (GROUND.none outside the grid). */
export function gridType(g: GroundGrid, x: number, z: number): number {
  if (!g.type) return GROUND.none;
  const cx = Math.floor((x - g.x0) / g.cell);
  const cz = Math.floor((z - g.z0) / g.cell);
  if (cx < 0 || cz < 0 || cx >= g.nx || cz >= g.nz) return GROUND.none;
  const s = g.slot[cz * g.nx + cx];
  return s < 0 ? GROUND.none : g.type[s];
}
