/**
 * Building blocks of the cartoon circuits (cartoonPlan.ts): a mesh builder over plain arrays (the plan has no
 * three.js, so the Node tools build exactly what the browser builds), the palette after the user's reference model,
 * colour helpers and deterministic noise.
 */

/** A mesh as flat arrays: positions (xyz), optional colours (rgb 0..1, sRGB), triangle indices. */
export interface PlanMesh {
  positions: Float32Array;
  colors: Float32Array | null;
  indices: Uint32Array;
}

export type RGB = readonly [number, number, number];

/** Vertices, colours and triangles, grown as a circuit is planned (load time only). */
export class MeshBuilder {
  private pos: number[] = [];
  private col: number[] = [];
  private idx: number[] = [];

  constructor(readonly coloured = true) {}

  /** A vertex; its index. */
  v(x: number, y: number, z: number, c?: readonly number[]): number {
    this.pos.push(x, y, z);
    if (this.coloured) this.col.push(c ? c[0] : 1, c ? c[1] : 1, c ? c[2] : 1);
    return this.pos.length / 3 - 1;
  }

  tri(a: number, b: number, c: number): void {
    this.idx.push(a, b, c);
  }

  /** Quad a-b-c-d, counter-clockwise seen from the side it faces. */
  quad(a: number, b: number, c: number, d: number): void {
    this.idx.push(a, b, c, a, c, d);
  }

  /** A quad of four new vertices of one colour (flat-shaded pieces); `flip` reverses which side it faces. */
  face(p: readonly (readonly number[])[], c: readonly number[], flip = false): void {
    const [a, b, d, e] = p.map((q) => this.v(q[0], q[1], q[2], c));
    if (flip) this.quad(a, e, d, b);
    else this.quad(a, b, d, e);
  }

  /**
   * Eases the outline of the mesh (the vertices on edges only one triangle uses) towards its neighbours along it, in
   * x and z: a shape traced on a grid loses its staircase.
   */
  relaxOutline(iterations: number, factor: number): void {
    const count = new Map<number, number>();
    const key = (a: number, b: number) => (a < b ? a * 4194304 + b : b * 4194304 + a);
    for (let t = 0; t < this.idx.length; t += 3)
      for (let e = 0; e < 3; e++) {
        const k = key(this.idx[t + e], this.idx[t + ((e + 1) % 3)]);
        count.set(k, (count.get(k) ?? 0) + 1);
      }
    const nb = new Map<number, number[]>();
    for (const [k, c] of count) {
      if (c !== 1) continue;
      const a = Math.floor(k / 4194304);
      const b = k % 4194304;
      (nb.get(a) ?? nb.set(a, []).get(a))?.push(b);
      (nb.get(b) ?? nb.set(b, []).get(b))?.push(a);
    }
    const p = this.pos;
    for (let it = 0; it < iterations; it++) {
      const next = new Map<number, [number, number]>();
      for (const [v, ns] of nb) {
        if (ns.length !== 2) continue;
        const mx = (p[ns[0] * 3] + p[ns[1] * 3]) / 2;
        const mz = (p[ns[0] * 3 + 2] + p[ns[1] * 3 + 2]) / 2;
        next.set(v, [p[v * 3] + (mx - p[v * 3]) * factor, p[v * 3 + 2] + (mz - p[v * 3 + 2]) * factor]);
      }
      for (const [v, [x, z]] of next) {
        p[v * 3] = x;
        p[v * 3 + 2] = z;
      }
    }
  }

  /** Vertices so far (the next one's index). */
  get count(): number {
    return this.pos.length / 3;
  }

  get empty(): boolean {
    return this.idx.length === 0;
  }

  mesh(): PlanMesh {
    return { positions: Float32Array.from(this.pos), colors: this.coloured ? Float32Array.from(this.col) : null, indices: Uint32Array.from(this.idx) };
  }
}

/* ------------------------------------------------------------------------------------------------ colours --- */

export const hex = (h: number): RGB => [((h >> 16) & 255) / 255, ((h >> 8) & 255) / 255, (h & 255) / 255];
export const mix3 = (a: readonly number[], b: readonly number[], t: number): RGB => [
  a[0] + (b[0] - a[0]) * t,
  a[1] + (b[1] - a[1]) * t,
  a[2] + (b[2] - a[2]) * t,
];
export const shade = (c: readonly number[], f: number): RGB => [c[0] * f, c[1] * f, c[2] * f];

/** The cartoon look, picked from the user's reference model (sRGB). */
export const PALETTE = {
  asphalt: hex(0x3a3d43),
  asphaltLight: hex(0x44474e),
  /** Other roads, run-offs and paddocks: a touch lighter than the lap. */
  apron: hex(0x4d5058),
  pit: hex(0x463f55),
  line: hex(0xf1f1ee),
  chequer: hex(0x202226),
  kerbRed: hex(0xd8392d),
  kerbWhite: hex(0xf3f3f0),
  grassDark: hex(0x4c8228),
  grassLight: hex(0x67a338),
  verge: hex(0x5f9b34),
  far: hex(0x497c27),
  gravel: hex(0xa3906a),
  gravelDark: hex(0x8e7c5a),
  sand: hex(0xd9c48f),
  barrier: hex(0xdfe3e8),
  barrierDark: hex(0x9aa3ad),
  /** Mid grey: from above a light top read as a painted line on the grass. */
  barrierTop: hex(0x8f98a3),
  rockTop: hex(0x6e747d),
  rockBottom: hex(0x343a42),
  wall: hex(0xf2f1ec),
  roof: hex(0xc9673a),
  window: hex(0x2f5f86),
  standRoof: hex(0xa8c7dc),
  doors: [hex(0xe0b52c), hex(0x2f6fb6), hex(0xd8392d), hex(0x3e9b5a), hex(0x8a4fb8), hex(0xf08a2c)],
  /** Buildings: walls and roofs, picked per building. */
  walls: [hex(0xf2f1ec), hex(0xe9e1cf), hex(0xd8dde3), hex(0xcfe0ea), hex(0xf0dccb)],
  roofs: [hex(0xc9673a), hex(0x8f99a6), hex(0xa8c7dc), hex(0x5d6b7a), hex(0xb5523b)],
} as const;

/* -------------------------------------------------------------------------------------------------- numbers --- */

export const smoothstep = (a: number, b: number, x: number): number => {
  const t = Math.min(1, Math.max(0, (x - a) / (b - a)));
  return t * t * (3 - 2 * t);
};

/** Deterministic hash noise (0..1) of integer coordinates. */
export function hash2(x: number, z: number, seed: number): number {
  let h = (Math.imul(x | 0, 374761393) + Math.imul(z | 0, 668265263) + Math.imul(seed, 1442695041)) | 0;
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}

/** Smooth value noise (0..1) over hash2. */
export function noise2(x: number, z: number, seed: number): number {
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

/* ------------------------------------------------------------------------------------- arrays along a loop --- */

/** Moving average over ±r points of a closed loop. */
export function loopAverage(a: Float64Array, r: number): Float64Array {
  const n = a.length;
  const out = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    let s = 0;
    for (let j = -r; j <= r; j++) s += a[(i + j + n) % n];
    out[i] = s / (2 * r + 1);
  }
  return out;
}

/**
 * A loop's offsets limited to change by at most `rate` per point, `up`: never below the input (the lowest envelope
 * that keeps every value, widening gradually before a step), else never above it (narrowing gradually). A painted
 * line or a kerb that followed the layout's offsets point by point jumped wherever the width did (a run-off, a
 * junction: lightning-bolt kerbs).
 */
export function rateLimited(a: Float64Array, rate: number, up: boolean): Float64Array {
  const n = a.length;
  const out = Float64Array.from(a);
  for (let pass = 0; pass < 2; pass++) {
    for (let k = 0; k < 2 * n; k++) {
      const i = k % n;
      const p = out[(i - 1 + n) % n];
      out[i] = up ? Math.max(out[i], p - rate) : Math.min(out[i], p + rate);
    }
    for (let k = 2 * n; k > 0; k--) {
      const i = k % n;
      const p = out[(i + 1) % n];
      out[i] = up ? Math.max(out[i], p - rate) : Math.min(out[i], p + rate);
    }
  }
  return out;
}

/** Runs of set flags shorter than `min` points cleared, then each run widened by `grow` points (a closed loop). */
export function cleanRuns(flags: Uint8Array, min: number, grow = 0): Uint8Array {
  const n = flags.length;
  const out = new Uint8Array(n);
  for (let i = 0; i < n; i++) {
    if (!flags[i] || flags[(i - 1 + n) % n]) continue;
    let len = 0;
    while (len < n && flags[(i + len) % n]) len++;
    if (len < min) continue;
    for (let j = -grow; j < len + grow; j++) out[(i + j + n) % n] = 1;
  }
  // a loop set all round has no start
  if (flags.every((f) => f === 1)) out.fill(1);
  return out;
}
