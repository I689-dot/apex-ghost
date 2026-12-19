/**
 * The website's cartoon circuits as three.js meshes (the plan, the collision and the reasons: cartoonPlan.ts).
 * Everything is built here from the layout, in about half a second (1.5 s for the 25.9 km layout), instead of
 * downloading 19-32 MB of map: flat-coloured, low-poly, a handful of draw calls per kind of thing. Ground, roads and
 * barriers are vertex-coloured meshes; trees, tyre stacks and boards are instanced in tiles (culled by distance with
 * their own ranges, which are long: they are cheap); the stands and the pit building are merged meshes. The start
 * lights and the lamps use the track's light materials, the road the wet look (Track.applyWetness).
 */
import * as THREE from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { mulberry32, type TrackData } from '@apex/shared';
import type { CollisionMesh } from './assets';
import { Track } from './track';
import type { CartoonData } from './cartoonData';
import { PALETTE, shade, type PlanMesh } from './cartoonMesh';
import { planCartoon, type CartoonPlan } from './cartoonPlan';

/** Draw distances (m) of the cartoon props, whatever the quality (they cost little), and their tile size (m). */
const RANGE = { trees: 1100, tyres: 420, boards: 650, stands: 1800, garage: 1800, fence: 700 } as const;
const TILE_M = 450;
/** Mown stripes: each band's width (m), how much lighter / darker (fraction), gone between these distances (m). */
const STRIPE_M = 3.5;
const STRIPE_CONTRAST = 0.16;
const STRIPE_FADE_M = [55, 85] as const;
/** The catch fence over the barriers: its height (m), the chain-link texture's tile (m), a post every (m). */
const FENCE_H_M = 2.6;
const FENCE_TILE_M = 1.3;
const FENCE_POST_M = 4;
/** The kit's braking boards are 0.7 m: scaled to read from a car at speed. */
const BRAKE_BOARD_SCALE = 2.4;
/** The kit's large grandstand: its length (m) along x; it faces +z. */
const KIT_STAND_M = 16.1;

/** The oval reference model's props (tools: assets/cartoon/kit.glb, built from RESOURCES/WEBSITE-ONLY; no branded
 *  parts), by name, each one geometry in metres standing on y = 0, and the chain-link texture of its fences. */
export interface CartoonKit {
  props: Map<string, { geometry: THREE.BufferGeometry; material: THREE.Material }>;
  fence: THREE.Texture;
}

/* ---------------------------------------------------------------------------------------------- helpers --- */

/** The palette is written in sRGB (as picked from the reference); vertex colours are linear in three.js. */
const linear = (v: number) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);

function geometryOf(m: PlanMesh): THREE.BufferGeometry {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(m.positions, 3));
  if (m.colors) g.setAttribute('color', new THREE.BufferAttribute(m.colors.map(linear), 3));
  g.setIndex(new THREE.BufferAttribute(m.indices, 1));
  g.computeVertexNormals();
  g.computeBoundingSphere();
  return g;
}

/** Painted layers lie a few centimetres apart: a depth offset keeps the top one in front at any distance. */
function layered<M extends THREE.Material>(m: M, units: number): M {
  m.polygonOffset = true;
  m.polygonOffsetFactor = -1;
  m.polygonOffsetUnits = -units;
  return m;
}

const lambert = (name: string, o: THREE.MeshLambertMaterialParameters = {}) => new THREE.MeshLambertMaterial({ name, vertexColors: true, ...o });

/** A three.js geometry given one colour per vertex (for the merged props and the instanced models). */
function painted(g: THREE.BufferGeometry, col: readonly number[] | ((y: number, i: number) => readonly number[])): THREE.BufferGeometry {
  const ng = g.index ? g.toNonIndexed() : g;
  const pos = ng.getAttribute('position');
  const c = new Float32Array(pos.count * 3);
  for (let i = 0; i < pos.count; i++) {
    const v = typeof col === 'function' ? col(pos.getY(i), i) : col;
    c[i * 3] = linear(v[0]);
    c[i * 3 + 1] = linear(v[1]);
    c[i * 3 + 2] = linear(v[2]);
  }
  ng.setAttribute('color', new THREE.BufferAttribute(c, 3));
  ng.deleteAttribute('uv');
  ng.deleteAttribute('normal');
  return ng;
}

/** Oriented boxes merged into one vertex-coloured geometry (stands, the gantry, lamps). */
class Boxes {
  private parts: THREE.BufferGeometry[] = [];
  private static unit = new THREE.BoxGeometry(1, 1, 1).toNonIndexed();
  private m = new THREE.Matrix4();
  private q = new THREE.Quaternion();
  private up = new THREE.Vector3(0, 1, 0);

  /** A box centred on (x, z) with its base at y: `len` along the yaw, `w` across, `h` high. */
  box(x: number, y: number, z: number, yaw: number, len: number, w: number, h: number, col: readonly number[]): void {
    const g = Boxes.unit.clone();
    this.q.setFromAxisAngle(this.up, yaw);
    this.m.compose(new THREE.Vector3(x, y + h / 2, z), this.q, new THREE.Vector3(w, h, len));
    g.applyMatrix4(this.m);
    this.parts.push(painted(g, col));
  }

  /** A box between two points on the ground (a beam, a roof edge): thickness `w`, height `h`, base at `y`. */
  between(ax: number, az: number, bx: number, bz: number, y: number, w: number, h: number, col: readonly number[]): void {
    const len = Math.hypot(bx - ax, bz - az);
    this.box((ax + bx) / 2, y, (az + bz) / 2, Math.atan2(bx - ax, bz - az), len, w, h, col);
  }

  add(g: THREE.BufferGeometry): void {
    this.parts.push(g);
  }

  build(material: THREE.Material): THREE.Mesh | null {
    if (!this.parts.length) return null;
    const g = mergeGeometries(this.parts);
    for (const p of this.parts) p.dispose();
    this.parts = [];
    g.computeVertexNormals();
    g.computeBoundingSphere();
    return new THREE.Mesh(g, material);
  }
}

/** Instances grouped in square tiles (one InstancedMesh per tile), so each tile is culled on its own. */
function tiled(
  geometry: THREE.BufferGeometry,
  material: THREE.Material,
  count: number,
  place: (i: number, m: THREE.Matrix4, c: THREE.Color) => [number, number],
): { mesh: THREE.InstancedMesh; center: THREE.Vector3; radius: number }[] {
  const m = new THREE.Matrix4();
  const c = new THREE.Color();
  const tiles = new Map<number, { mats: THREE.Matrix4[]; cols: THREE.Color[] }>();
  for (let i = 0; i < count; i++) {
    const [x, z] = place(i, m, c);
    const k = (Math.floor(x / TILE_M) + 1000) * 4096 + Math.floor(z / TILE_M) + 1000;
    let t = tiles.get(k);
    if (!t) tiles.set(k, (t = { mats: [], cols: [] }));
    t.mats.push(m.clone());
    t.cols.push(c.clone());
  }
  const out: { mesh: THREE.InstancedMesh; center: THREE.Vector3; radius: number }[] = [];
  const p = new THREE.Vector3();
  for (const t of tiles.values()) {
    const mesh = new THREE.InstancedMesh(geometry, material, t.mats.length);
    const box = new THREE.Box3();
    t.mats.forEach((mat, i) => {
      mesh.setMatrixAt(i, mat);
      mesh.setColorAt(i, t.cols[i]);
      box.expandByPoint(p.setFromMatrixPosition(mat));
    });
    mesh.instanceMatrix.needsUpdate = true;
    if (mesh.instanceColor) mesh.instanceColor.needsUpdate = true;
    mesh.computeBoundingSphere();
    const center = box.getCenter(new THREE.Vector3());
    out.push({ mesh, center, radius: box.getSize(p).length() / 2 + 20 });
  }
  return out;
}

/** The ground's tiles (m): only those in the picture are drawn (the whole circuit was, 370k triangles a view). */
const GROUND_TILE_M = 360;
/** Layers too thin to see from far, and how far they are drawn (m, × the quality's propScale). */
const THIN: Record<string, number> = { kerb: 1300, lines: 900, barrier: 1500, shoulder: 1100, gravel: 1500, patch_gravel: 1800, patch_sand: 1800 };

/** A geometry cut into square tiles by its triangles' first corners, its normals kept (no seams). */
function cutTiles(g: THREE.BufferGeometry, size: number): THREE.BufferGeometry[] {
  const pos = g.getAttribute('position');
  const idx = g.getIndex() as THREE.BufferAttribute;
  const tiles = new Map<number, number[]>();
  for (let i = 0; i < idx.count; i += 3) {
    const a = idx.getX(i);
    const k = (Math.floor(pos.getX(a) / size) + 1000) * 4096 + Math.floor(pos.getZ(a) / size) + 1000;
    let t = tiles.get(k);
    if (!t) tiles.set(k, (t = []));
    t.push(a, idx.getX(i + 1), idx.getX(i + 2));
  }
  const to = new Int32Array(pos.count).fill(-1);
  return [...tiles.values()].map((t) => {
    const used: number[] = [];
    const ix = t.map((v) => {
      if (to[v] < 0) to[v] = used.push(v) - 1;
      return to[v];
    });
    const out = new THREE.BufferGeometry();
    for (const [name, a] of Object.entries(g.attributes)) {
      const n = a.itemSize;
      const from = a.array;
      const arr = new Float32Array(used.length * n);
      used.forEach((v, i) => {
        for (let c = 0; c < n; c++) arr[i * n + c] = from[v * n + c];
      });
      out.setAttribute(name, new THREE.BufferAttribute(arr, n));
    }
    out.setIndex(used.length < 65536 ? new THREE.Uint16BufferAttribute(ix, 1) : new THREE.Uint32BufferAttribute(ix, 1));
    out.computeBoundingSphere();
    for (const v of used) to[v] = -1;
    return out;
  });
}

/** Mown stripes along the roads, by the vertex's distance from the asphalt edge (attribute edgeDist): soft-edged
 *  bands (a stripe narrower than a pixel blends into the mean colour instead of shimmering), faded out far off. */
function mown<M extends THREE.MeshLambertMaterial>(m: M): M {
  m.onBeforeCompile = (sh) => {
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', '#include <common>\nattribute float edgeDist;\nvarying float vEdgeDist;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvEdgeDist = edgeDist;');
    sh.fragmentShader = sh.fragmentShader.replace('#include <common>', '#include <common>\nvarying float vEdgeDist;').replace(
      '#include <color_fragment>',
      `#include <color_fragment>
      float mowU = vEdgeDist / ${(STRIPE_M * 2).toFixed(1)};
      float mowAa = fwidth(mowU) * 2.0 + 0.002;
      float mowBand = smoothstep(0.5 - mowAa, 0.5 + mowAa, abs(fract(mowU) - 0.5) * 2.0);
      float mowFade = 1.0 - smoothstep(${STRIPE_FADE_M[0].toFixed(1)}, ${STRIPE_FADE_M[1].toFixed(1)}, vEdgeDist);
      diffuseColor.rgb *= 1.0 + (mowBand - 0.5) * ${STRIPE_CONTRAST.toFixed(2)} * mowFade;`,
    );
  };
  return m;
}

/** A board's picture: chevrons for the corners, the game's own name on the others (no real brands). */
function boardTexture(kind: number): THREE.Texture {
  const cv = document.createElement('canvas');
  cv.width = 256;
  cv.height = 64;
  const g = cv.getContext('2d') as CanvasRenderingContext2D;
  if (kind === 0) {
    g.fillStyle = '#f2c230';
    g.fillRect(0, 0, 256, 64);
    g.fillStyle = '#1d1f22';
    for (let i = 0; i < 4; i++) {
      const x = 28 + i * 58;
      g.beginPath();
      g.moveTo(x, 8);
      g.lineTo(x + 26, 32);
      g.lineTo(x, 56);
      g.lineTo(x + 16, 56);
      g.lineTo(x + 42, 32);
      g.lineTo(x + 16, 8);
      g.fill();
    }
  } else {
    const bg = ['#2f6fb6', '#d8392d', '#1d1f22', '#3e9b5a'][(kind - 1) % 4];
    const fg = kind === 3 ? '#f2c230' : '#ffffff';
    g.fillStyle = bg;
    g.fillRect(0, 0, 256, 64);
    g.fillStyle = fg;
    g.font = 'bold 40px sans-serif';
    g.textAlign = 'center';
    g.textBaseline = 'middle';
    g.fillText(kind === 2 ? 'RACE' : 'GRIDCORSA', 128, 34);
  }
  const t = new THREE.CanvasTexture(cv);
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 4;
  return t;
}

/* ------------------------------------------------------------------------------------------------ models --- */

/** The three tree kinds, 1 m tall, base at the origin: a four-tier fir, a round tree, a narrow poplar. */
function treeModels(): THREE.BufferGeometry[] {
  const trunk = [0.42, 0.29, 0.2]; // bark brown
  // a tall fir in four tiers, dark green, as the cartoon Spa's forest
  const fir = [0.13, 0.36, 0.22];
  const pine = mergeGeometries([
    painted(new THREE.CylinderGeometry(0.03, 0.05, 0.2, 4).translate(0, 0.1, 0), trunk),
    ...[0, 1, 2, 3].map((k) =>
      painted(
        new THREE.ConeGeometry(0.3 - k * 0.06, 0.34, 7).translate(0, 0.3 + k * 0.19, 0),
        fir.map((v) => v * (1 + k * 0.07)),
      ),
    ),
  ]);
  const round = mergeGeometries([
    painted(new THREE.CylinderGeometry(0.05, 0.07, 0.45, 4).translate(0, 0.22, 0), trunk),
    painted(new THREE.IcosahedronGeometry(0.36, 0).translate(0, 0.66, 0), [0.36, 0.6, 0.22]),
  ]);
  const poplar = mergeGeometries([
    painted(new THREE.CylinderGeometry(0.035, 0.05, 0.16, 4).translate(0, 0.08, 0), trunk),
    painted(new THREE.ConeGeometry(0.15, 0.9, 6).translate(0, 0.55, 0), [0.22, 0.45, 0.2]),
  ]);
  for (const g of [pine, round, poplar]) g.computeVertexNormals();
  return [pine, round, poplar];
}

/** A stack of three tyres: black with a yellow band at the top. */
function tyreModel(): THREE.BufferGeometry {
  const g = mergeGeometries([
    painted(new THREE.CylinderGeometry(0.33, 0.33, 0.6, 7, 1).translate(0, 0.3, 0), [0.1, 0.1, 0.11]),
    painted(new THREE.CylinderGeometry(0.335, 0.335, 0.18, 7, 1, true).translate(0, 0.69, 0), [0.95, 0.78, 0.17]),
  ]);
  g.computeVertexNormals();
  return g;
}

/* ------------------------------------------------------------------------------------------------- build --- */

/** The cartoon circuit for a layout (with its realistic map's shape when it has one): the track and its collision. */
export function buildCartoonTrack(
  data: TrackData,
  shape: CartoonData | null,
  kit: CartoonKit | null = null,
  plain = false,
): { track: Track; collision: CollisionMesh[] } {
  const plan = planCartoon(data, shape);
  const t = new Track(data);
  t.root.name = 'track_cartoon';
  const L = plan.layers;

  // ground, roads and paint: one group, never culled, receiving shadows
  // (wetness changes their colour and roughness: a plain road only darkens)
  const paved = (o: THREE.MeshStandardMaterialParameters): THREE.MeshStandardMaterial =>
    plain
      ? (Object.assign(new THREE.MeshLambertMaterial({ name: o.name, vertexColors: true }), {
          roughness: o.roughness,
        }) as unknown as THREE.MeshStandardMaterial)
      : new THREE.MeshStandardMaterial(o);
  const roadMat = layered(paved({ name: 'asph_cartoon', vertexColors: true, roughness: 0.9, metalness: 0 }), 4);
  const pitMat = layered(paved({ name: 'pits_cartoon', vertexColors: true, roughness: 0.9, metalness: 0 }), 3);
  const apronMat = layered(paved({ name: 'asph_apron_cartoon', vertexColors: true, roughness: 0.92, metalness: 0 }), 2);
  for (const m of [roadMat, pitMat, apronMat]) t.roadMaterials.push({ mat: m, color: m.color.clone(), roughness: m.roughness });
  const ground = new THREE.Group();
  ground.name = 'cartoon_ground';
  const layer = (m: PlanMesh, mat: THREE.Material, name: string, mowed = false) => {
    if (!m.indices.length) return;
    const g = geometryOf(m);
    if (mowed) {
      const p = m.positions;
      const e = new Float32Array(p.length / 3);
      for (let i = 0; i < e.length; i++) e[i] = Math.min(500, plan.edgeAt(p[i * 3], p[i * 3 + 2]));
      g.setAttribute('edgeDist', new THREE.BufferAttribute(e, 1));
    }
    const range = THIN[name];
    for (const tile of cutTiles(g, GROUND_TILE_M)) {
      const mesh = new THREE.Mesh(tile, mat);
      mesh.name = name;
      ground.add(mesh);
      const bs = tile.boundingSphere as THREE.Sphere;
      t.chunks.push({ object: mesh, kind: range ? 'paint' : 'track', center: bs.center.clone(), radius: bs.radius, range });
    }
  };
  layer(L.terrain, mown(lambert('grass_cartoon')), 'terrain', true);
  const vergeMat = layered(mown(lambert('grass_verge_cartoon')), 1);
  layer(L.shoulder, vergeMat, 'shoulder', true);
  layer(L.verge, vergeMat, 'verge', true);
  const gravelMat = layered(lambert('gravel_cartoon'), 2);
  layer(L.gravel, gravelMat, 'gravel');
  // the real map's other roads, run-offs, paddocks, gravel traps and sand
  layer(L.patchAsphalt, apronMat, 'patch_asphalt');
  layer(L.patchGravel, gravelMat, 'patch_gravel');
  layer(L.patchSand, layered(lambert('sand_cartoon'), 2), 'patch_sand');
  layer(L.pit, pitMat, 'pit');
  layer(L.road, roadMat, 'road');
  layer(L.kerb, layered(lambert('curb_cartoon'), 6), 'kerb');
  layer(L.lines, layered(lambert('lines_cartoon'), 8), 'lines');
  layer(L.barrier, lambert('wall_cartoon', { flatShading: true }), 'barrier');
  t.root.add(ground);

  // the island beyond: far ground, cliffs, mountains, balloons (no shadows)
  const far = new THREE.Group();
  far.name = 'cartoon_island';
  const farLayer = (m: PlanMesh, mat: THREE.Material) => {
    if (m.indices.length) far.add(new THREE.Mesh(geometryOf(m), mat));
  };
  farLayer(L.island, lambert('grass_far_cartoon'));
  farLayer(L.cliff, lambert('rock_cartoon', { flatShading: true }));
  addMountains(far, plan);
  addBalloons(far, plan);
  t.root.add(far);
  t.chunks.push({ object: far, kind: 'terrain', center: new THREE.Vector3(), radius: 1e5 });

  const props = lambert('props_cartoon', { flatShading: true, side: THREE.DoubleSide });

  // the pit building
  if (L.garage.indices.length) {
    const g = new THREE.Mesh(geometryOf(L.garage), props);
    g.name = 'pit_building';
    g.geometry.computeBoundingSphere();
    const bs = g.geometry.boundingSphere as THREE.Sphere;
    t.root.add(g);
    t.chunks.push({ object: g, kind: 'scenery', center: bs.center.clone(), radius: bs.radius, range: RANGE.garage });
  }

  // the real map's buildings and structures
  if (L.buildings.indices.length) {
    const g = new THREE.Mesh(geometryOf(L.buildings), props);
    g.name = 'buildings';
    const bs = g.geometry.boundingSphere as THREE.Sphere;
    t.root.add(g);
    t.chunks.push({ object: g, kind: 'scenery', center: bs.center.clone(), radius: bs.radius, range: RANGE.garage });
  }

  // grandstands: the kit's (seats under a curved roof), side by side along the stand's length; without it, stepped
  // rows of boxes with spectators, a back wall and a light blue roof
  const kitStand = kit?.props.get('stand_large');
  if (kitStand) {
    const mats: THREE.Matrix4[] = [];
    for (const s of plan.stands) {
      const count = Math.max(1, Math.round(s.length / KIT_STAND_M));
      // its front (+z) towards the track
      const yaw = Math.atan2(s.tx, s.tz);
      for (let k = 0; k < count; k++) {
        const u = (k - (count - 1) / 2) * KIT_STAND_M;
        const m = new THREE.Matrix4().makeRotationY(yaw);
        m.setPosition(s.x + s.ax * u, s.y, s.z + s.az * u);
        mats.push(m);
      }
    }
    addKit(t, kitStand, mats, RANGE.stands, 'stand');
  }
  for (const s of kitStand ? [] : plan.stands) {
    const b = new Boxes();
    const yaw = Math.atan2(s.ax, s.az);
    const rows = 6;
    const depth = 13;
    const seat = [PALETTE.doors[1], PALETTE.wall, PALETTE.doors[2], PALETTE.doors[0]][Math.floor(Math.abs(s.x * 7 + s.z * 3)) % 4];
    const r = mulberry32(Math.floor(Math.abs(s.x * 13 + s.z * 17)));
    for (let k = 0; k < rows; k++) {
      // row k: from the front (towards the track) back, each a step higher
      const w = depth / 2 - (k + 0.5) * (depth / rows);
      const x = s.x + s.tx * w;
      const z = s.z + s.tz * w;
      const h = 0.6 + k * 0.85;
      b.box(x, s.y, z, yaw, s.length, depth / rows, h, k % 2 ? seat : shade(seat, 0.85));
      // spectators: little coloured blocks on the step
      for (let u = -s.length / 2 + 0.6; u < s.length / 2 - 0.6; u += 0.75) {
        if (r() < 0.35) continue;
        const px = x + s.ax * u - s.tx * 0.3;
        const pz = z + s.az * u - s.tz * 0.3;
        b.box(px, s.y + h, pz, yaw, 0.42, 0.36, 0.55 + r() * 0.2, CROWD[Math.floor(r() * CROWD.length)]);
      }
    }
    const backW = -depth / 2 - 0.3;
    const top = 0.6 + rows * 0.85;
    b.box(s.x + s.tx * backW, s.y, s.z + s.tz * backW, yaw, s.length + 0.6, 0.6, top + 3.4, PALETTE.wall);
    for (const u of [-s.length / 2, -s.length / 6, s.length / 6, s.length / 2])
      b.box(s.x + s.tx * backW + s.ax * u, s.y, s.z + s.tz * backW + s.az * u, yaw, 0.4, 0.4, top + 4.6, PALETTE.barrierDark);
    const roofW = 1.5;
    b.box(s.x + s.tx * roofW, s.y + top + 4.4, s.z + s.tz * roofW, yaw, s.length + 2, depth + 3.5, 0.35, PALETTE.standRoof);
    const mesh = b.build(props);
    if (!mesh) continue;
    mesh.name = 'stand';
    t.root.add(mesh);
    t.chunks.push({ object: mesh, kind: 'scenery', center: new THREE.Vector3(s.x, s.y, s.z), radius: s.length, range: RANGE.stands });
  }

  // the chain-link catch fence on the barriers, on posts
  if (kit) addFence(t, plan, kit.fence);

  // braking boards: 3, 2, 1 before the corners at the end of the straights
  const bb = plan.brakeBoards;
  for (let num = 1; num <= 3; num++) {
    const prop = kit?.props.get(`board_${num}`);
    if (!prop) continue;
    const mats: THREE.Matrix4[] = [];
    for (let k = 0; k < bb.length / 5; k++) {
      if (bb[k * 5 + 4] !== num) continue;
      const m = new THREE.Matrix4().compose(
        new THREE.Vector3(bb[k * 5], bb[k * 5 + 1], bb[k * 5 + 2]),
        // (the kit's A-frame shows its number towards -x)
        new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), bb[k * 5 + 3] - Math.PI / 2),
        new THREE.Vector3(BRAKE_BOARD_SCALE, BRAKE_BOARD_SCALE, BRAKE_BOARD_SCALE),
      );
      mats.push(m);
    }
    addKit(t, prop, mats, RANGE.boards, `brake_board_${num}`);
  }

  // trees, tyre stacks, boards: instanced in tiles
  const treeMat = lambert('trees_cartoon', { flatShading: true });
  const models = treeModels();
  const tr = plan.trees;
  const perKind = [0, 1, 2].map((kind) => {
    const ids: number[] = [];
    for (let i = 0; i < tr.length / 6; i++) if (tr[i * 6 + 4] === kind) ids.push(i);
    return ids;
  });
  const q = new THREE.Quaternion();
  const up = new THREE.Vector3(0, 1, 0);
  const pos = new THREE.Vector3();
  const scl = new THREE.Vector3();
  perKind.forEach((ids, kind) => {
    for (const tile of tiled(models[kind], treeMat, ids.length, (k, m, c) => {
      const i = ids[k] * 6;
      const h = tr[i + 3];
      const sh = tr[i + 5];
      q.setFromAxisAngle(up, sh * Math.PI * 2);
      m.compose(pos.set(tr[i], tr[i + 1] - 0.15, tr[i + 2]), q, scl.set(h * (0.9 + sh * 0.25), h, h * (0.9 + sh * 0.25)));
      // a little hue and brightness per tree: a forest of several greens
      c.setRGB(0.85 + sh * 0.3, 0.9 + ((sh * 7) % 1) * 0.2, 0.8 + ((sh * 13) % 1) * 0.25);
      return [tr[i], tr[i + 2]];
    })) {
      tile.mesh.name = 'trees';
      t.root.add(tile.mesh);
      t.chunks.push({ object: tile.mesh, kind: 'trees', center: tile.center, radius: tile.radius, range: RANGE.trees });
    }
  });

  const ty = plan.tyres;
  const tyreMat = lambert('tyrewall_cartoon', { flatShading: true });
  for (const tile of tiled(tyreModel(), tyreMat, ty.length / 3, (k, m, c) => {
    q.setFromAxisAngle(up, k * 0.7);
    m.compose(pos.set(ty[k * 3], ty[k * 3 + 1], ty[k * 3 + 2]), q, scl.set(1, 1, 1));
    c.setRGB(1, 1, 1);
    return [ty[k * 3], ty[k * 3 + 2]];
  })) {
    t.root.add(tile.mesh);
    t.chunks.push({ object: tile.mesh, kind: 'scenery', center: tile.center, radius: tile.radius, range: RANGE.tyres });
  }

  const bd = plan.boards;
  for (let kind = 0; kind < 5; kind++) {
    const ids: number[] = [];
    for (let i = 0; i < bd.length / 5; i++) if (bd[i * 5 + 4] === kind) ids.push(i);
    if (!ids.length) continue;
    const w = kind === 0 ? 3.2 : 5.5;
    const panel = new THREE.PlaneGeometry(w, w / 4).translate(0, 1.15 + w / 8, 0);
    const mat = new THREE.MeshLambertMaterial({ name: 'board_cartoon', map: boardTexture(kind), side: THREE.DoubleSide });
    for (const tile of tiled(panel, mat, ids.length, (k, m, c) => {
      const i = ids[k] * 5;
      q.setFromAxisAngle(up, bd[i + 3]);
      m.compose(pos.set(bd[i], bd[i + 1], bd[i + 2]), q, scl.set(1, 1, 1));
      c.setRGB(1, 1, 1);
      return [bd[i], bd[i + 2]];
    })) {
      t.root.add(tile.mesh);
      t.chunks.push({ object: tile.mesh, kind: 'scenery', center: tile.center, radius: tile.radius, range: RANGE.boards });
    }
  }

  // the start gantry with its lights, and the lamp posts of the pit straight (not culled: they are few)
  const fixed = new Boxes();
  const g = plan.gantry;
  if (g) {
    const grey: readonly number[] = PALETTE.barrierDark;
    fixed.box(g.ax, g.ay, g.az, 0, 0.6, 0.6, g.h - g.ay + 0.8, grey);
    fixed.box(g.bx, g.by, g.bz, 0, 0.6, 0.6, g.h - g.by + 0.8, grey);
    fixed.between(g.ax, g.az, g.bx, g.bz, g.h, 0.7, 0.9, [0.2, 0.21, 0.24]);
    // five light pods in the middle, facing the grid (both ways: the cars see them on either side of the line)
    const red = new THREE.MeshStandardMaterial({ name: 'red_lights_cartoon', color: 0x3a0806, emissive: 0xff2010, emissiveIntensity: 0.05 });
    const green = new THREE.MeshStandardMaterial({ name: 'green_lights_cartoon', color: 0x06300a, emissive: 0x20ff40, emissiveIntensity: 0.05 });
    t.startLights.red.push(red);
    t.startLights.green.push(green);
    const mx = (g.ax + g.bx) / 2;
    const mz = (g.az + g.bz) / 2;
    const ux = (g.bx - g.ax) / Math.hypot(g.bx - g.ax, g.bz - g.az);
    const uz = (g.bz - g.az) / Math.hypot(g.bx - g.ax, g.bz - g.az);
    const yaw = Math.atan2(ux, uz);
    const lights = new THREE.Group();
    const pod = new THREE.BoxGeometry(0.62, 0.62, 0.9);
    for (let k = -2; k <= 2; k++) {
      const x = mx + ux * k * 0.85;
      const z = mz + uz * k * 0.85;
      fixed.box(x, g.h - 1.6, z, yaw, 0.7, 0.7, 1.6, [0.12, 0.12, 0.14]);
      const r = new THREE.Mesh(pod, red);
      r.position.set(x, g.h - 0.45, z);
      r.rotation.y = yaw;
      const gr = new THREE.Mesh(pod, green);
      gr.position.set(x, g.h - 1.2, z);
      gr.rotation.y = yaw;
      lights.add(r, gr);
    }
    lights.name = 'start_lights';
    t.root.add(lights);
  }
  const lamp = new THREE.MeshStandardMaterial({ name: 'lights_emissive_cartoon', color: 0xffffff, emissive: 0xfff2c0, emissiveIntensity: 0.3 });
  t.lightMaterials.push(lamp);
  const lp = plan.lamps;
  const heads = new THREE.Group();
  for (let k = 0; k < lp.length / 4; k++) {
    const [x, y, z, yaw] = [lp[k * 4], lp[k * 4 + 1], lp[k * 4 + 2], lp[k * 4 + 3]];
    fixed.box(x, y - 0.3, z, yaw, 0.25, 0.25, 10.3, [0.55, 0.6, 0.66]);
    const head = new THREE.Mesh(new THREE.BoxGeometry(0.5, 0.25, 1.4), lamp);
    head.position.set(x, y + 10, z);
    head.rotation.y = yaw;
    heads.add(head);
  }
  t.root.add(heads);
  const fixedMesh = fixed.build(props);
  if (fixedMesh) {
    fixedMesh.name = 'gantry_lamps';
    fixedMesh.castShadow = true;
    t.root.add(fixedMesh);
  }

  t.root.updateMatrixWorld(true);
  // nothing in it ever moves: not worked out again every frame
  t.root.updateMatrixWorld = () => {};
  const collision: CollisionMesh[] = plan.collision.map((c) => ({ surface: c.surface, positions: c.positions, indices: c.indices }));
  return { track: t, collision };
}

/* ------------------------------------------------------------------------------------------------ extras --- */

/** One of the kit's props at these places (instanced in tiles, culled beyond `range`). */
function addKit(t: Track, prop: { geometry: THREE.BufferGeometry; material: THREE.Material }, mats: THREE.Matrix4[], range: number, name: string): void {
  const p = new THREE.Vector3();
  for (const tile of tiled(prop.geometry, prop.material, mats.length, (i, m, c) => {
    m.copy(mats[i]);
    c.setRGB(1, 1, 1);
    p.setFromMatrixPosition(m);
    return [p.x, p.z];
  })) {
    tile.mesh.name = name;
    t.root.add(tile.mesh);
    t.chunks.push({ object: tile.mesh, kind: 'scenery', center: tile.center, radius: tile.radius + 10, range });
  }
}

/**
 * The catch fence: chain-link (the oval model's texture, see-through, blended so it fades to a light haze far off
 * instead of flickering) from the barrier's top up FENCE_H_M, with a grey post every FENCE_POST_M. In tiles, as
 * the props: 7 km of fence on two sides is drawn only near the camera.
 */
function addFence(t: Track, plan: CartoonPlan, tex: THREE.Texture): void {
  const f = plan.fences;
  const segs = f.length / 6;
  if (!segs) return;
  const mat = new THREE.MeshLambertMaterial({
    name: 'fence_cartoon',
    forceSinglePass: true,
    map: tex,
    transparent: true,
    depthWrite: false,
    side: THREE.DoubleSide,
    alphaTest: 0.02,
  });
  // the pieces by tile, each tile one mesh
  const tiles = new Map<number, { pos: number[]; uv: number[]; idx: number[] }>();
  let u = 0;
  let postGap = 0;
  const posts: number[] = [];
  for (let k = 0; k < segs; k++) {
    const [ax, ay, az, bx, by, bz] = [f[k * 6], f[k * 6 + 1], f[k * 6 + 2], f[k * 6 + 3], f[k * 6 + 4], f[k * 6 + 5]];
    const len = Math.hypot(bx - ax, bz - az);
    const key = (Math.floor(ax / TILE_M) + 1000) * 4096 + Math.floor(az / TILE_M) + 1000;
    let tl = tiles.get(key);
    if (!tl) tiles.set(key, (tl = { pos: [], uv: [], idx: [] }));
    const v0 = tl.pos.length / 3;
    tl.pos.push(ax, ay, az, bx, by, bz, bx, by + FENCE_H_M, bz, ax, ay + FENCE_H_M, az);
    const u1 = u + len / FENCE_TILE_M;
    const vt = FENCE_H_M / FENCE_TILE_M;
    tl.uv.push(u, 0, u1, 0, u1, vt, u, vt);
    tl.idx.push(v0, v0 + 1, v0 + 2, v0, v0 + 2, v0 + 3);
    u = u1 % 64;
    postGap += len;
    if (postGap >= FENCE_POST_M) {
      postGap = 0;
      posts.push(bx, by, bz);
    }
  }
  for (const tl of tiles.values()) {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(tl.pos, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(tl.uv, 2));
    g.setIndex(tl.idx);
    g.computeVertexNormals();
    g.computeBoundingSphere();
    const mesh = new THREE.Mesh(g, mat);
    mesh.name = 'fence';
    mesh.renderOrder = 2;
    const bs = g.boundingSphere as THREE.Sphere;
    t.root.add(mesh);
    t.chunks.push({ object: mesh, kind: 'scenery', center: bs.center.clone(), radius: bs.radius, range: RANGE.fence });
  }
  const post = painted(new THREE.BoxGeometry(0.09, FENCE_H_M + 0.1, 0.09).translate(0, (FENCE_H_M + 0.1) / 2, 0), [0.55, 0.6, 0.66]);
  post.computeVertexNormals();
  const postMat = lambert('fence_posts_cartoon', { flatShading: true });
  for (const tile of tiled(post, postMat, posts.length / 3, (i, m, c) => {
    m.makeTranslation(posts[i * 3], posts[i * 3 + 1], posts[i * 3 + 2]);
    c.setRGB(1, 1, 1);
    return [posts[i * 3], posts[i * 3 + 2]];
  })) {
    tile.mesh.name = 'fence_posts';
    t.root.add(tile.mesh);
    t.chunks.push({ object: tile.mesh, kind: 'scenery', center: tile.center, radius: tile.radius, range: RANGE.fence });
  }
}

const CROWD: readonly (readonly number[])[] = [
  [0.85, 0.2, 0.18],
  [0.2, 0.42, 0.78],
  [0.95, 0.8, 0.2],
  [0.95, 0.95, 0.95],
  [0.25, 0.6, 0.32],
  [0.95, 0.5, 0.15],
  [0.55, 0.3, 0.7],
];

/** Low-poly peaks: grey rock with a snow cap. */
function addMountains(parent: THREE.Object3D, plan: CartoonPlan): void {
  const mt = plan.mountains;
  if (!mt.length) return;
  const parts: THREE.BufferGeometry[] = [];
  for (let k = 0; k < mt.length / 5; k++) {
    const [x, y, z, r, h] = [mt[k * 5], mt[k * 5 + 1], mt[k * 5 + 2], mt[k * 5 + 3], mt[k * 5 + 4]];
    const cone = new THREE.ConeGeometry(r, h, 7, 4).translate(0, h / 2, 0);
    // a craggy outline: each ring of vertices pushed in and out a little
    const p = cone.getAttribute('position');
    for (let i = 0; i < p.count; i++) {
      const f = 0.85 + 0.3 * Math.abs(Math.sin(i * 12.9898 + k * 78.233));
      if (p.getY(i) < h * 0.98) p.setXYZ(i, p.getX(i) * f, p.getY(i), p.getZ(i) * f);
    }
    parts.push(
      painted(cone.translate(x, y, z), (py) => {
        const t = (py - y) / h;
        return t > 0.66 ? [0.95, 0.96, 0.98] : t > 0.5 ? [0.72, 0.75, 0.8] : [0.42 + t * 0.2, 0.45 + t * 0.2, 0.5 + t * 0.2];
      }),
    );
  }
  const g = mergeGeometries(parts);
  g.computeVertexNormals();
  const m = new THREE.Mesh(g, lambert('rock_peaks_cartoon', { flatShading: true }));
  m.name = 'mountains';
  parent.add(m);
}

/** Hot-air balloons in striped colours, floating over the island. */
function addBalloons(parent: THREE.Object3D, plan: CartoonPlan): void {
  const bl = plan.balloons;
  if (!bl.length) return;
  const colours = [PALETTE.kerbRed, PALETTE.doors[0], PALETTE.doors[1], PALETTE.doors[3], PALETTE.doors[4], PALETTE.doors[5], PALETTE.wall];
  const parts: THREE.BufferGeometry[] = [];
  for (let k = 0; k < bl.length / 5; k++) {
    const [x, y, z, s, seed] = [bl[k * 5], bl[k * 5 + 1], bl[k * 5 + 2], bl[k * 5 + 3], bl[k * 5 + 4]];
    const a = colours[seed % colours.length];
    const b = colours[(seed >> 3) % colours.length];
    const env = new THREE.SphereGeometry(1, 10, 7).scale(s, s * 1.2, s).translate(x, y, z);
    // vertical stripes: every other segment in the second colour (6 vertices per triangle pair, 10 segments a ring)
    parts.push(painted(env, (_y, i) => (Math.floor(i / 6) % 2 ? a : b)));
    parts.push(painted(new THREE.ConeGeometry(s * 0.45, s * 0.7, 8).rotateX(Math.PI).translate(x, y - s * 1.35, z), a));
    parts.push(painted(new THREE.BoxGeometry(s * 0.3, s * 0.25, s * 0.3).translate(x, y - s * 1.95, z), [0.45, 0.3, 0.18]));
  }
  const g = mergeGeometries(parts);
  g.computeVertexNormals();
  const m = new THREE.Mesh(g, lambert('balloons_cartoon', { flatShading: true }));
  m.name = 'balloons';
  parent.add(m);
}
