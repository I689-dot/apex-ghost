/**
 * Another car's lightest level made cheap to draw. The models come as 57-65 pieces (a material each: trims, bolts,
 * brake discs, belts…) and every piece is a draw call, the costliest thing for a weak PC's processor: seven rivals
 * were 400 of them, twice with the mirror. Here the pieces become one mesh per moving part (the body, each wheel and
 * what stays still at it), their colours written into the vertices (the material's, times its texture read at each
 * vertex); only the livery and the lights keep their own material. About 8 draws a car, the same triangles.
 */
import * as THREE from 'three';
import type { CarEntry } from '@apex/shared';

/** Textures are read back this small (px): enough for trims and wheels, whose detail is gone at this level. */
const READ_PX = 96;
/** A textured body material this large a share of the body's area keeps its texture (the livery; at most two). */
const LIVERY_SHARE = 0.14;
const GLASS_RE = /glass|window|windscreen|windshield|visor|lexan/i;
const GLASS_RGB = [0.012, 0.015, 0.02] as const;

type Std = THREE.MeshStandardMaterial;

const readScene = new THREE.Scene();
const readCam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
const readMat = new THREE.ShaderMaterial({
  uniforms: { t: { value: null } },
  vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
  // (square root: 8 bits are too few for the dark colours in linear light)
  fragmentShader: 'uniform sampler2D t; varying vec2 vUv; void main() { gl_FragColor = vec4(sqrt(texture2D(t, vUv).rgb), 1.0); }',
  depthTest: false,
});
const readQuad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), readMat);
readQuad.frustumCulled = false;
readScene.add(readQuad);

/** A texture's pixels, small (compressed ones are only readable through the GPU). */
function readTexture(r: THREE.WebGLRenderer, map: THREE.Texture, target: THREE.WebGLRenderTarget): Uint8Array {
  const prev = r.getRenderTarget();
  readMat.uniforms.t.value = map;
  r.setRenderTarget(target);
  r.render(readScene, readCam);
  const px = new Uint8Array(READ_PX * READ_PX * 4);
  r.readRenderTargetPixels(target, 0, 0, READ_PX, READ_PX, px);
  r.setRenderTarget(prev);
  return px;
}

interface Soup {
  pos: number[];
  nrm: number[];
  /** Colours (baked) or texture coordinates (kept materials). */
  extra: number[];
}

/** The level's scene rebuilt from baked parts, its named nodes (body, wheel_XX, their spinning parts) as they were. */
export function bakeCar(src: THREE.Group, entry: CarEntry, renderer: THREE.WebGLRenderer): THREE.Group {
  src.updateMatrixWorld(true);
  const look = entry.look;
  const target = new THREE.WebGLRenderTarget(READ_PX, READ_PX, { depthBuffer: false });
  const pixels = new Map<THREE.Texture, Uint8Array>();
  const baked = new THREE.MeshStandardMaterial({ name: 'baked', vertexColors: true, roughness: 0.6, metalness: 0.1 });
  // the lamps, all of one kind together (CarVisual lights them by their name)
  const lamps = { head: baked.clone(), tail: baked.clone() };
  lamps.head.name = 'LIGHT_HEAD_baked';
  lamps.tail.name = 'LIGHT_TAIL_baked';

  // the moving part a mesh belongs to: the body, a wheel's hub, or what spins on it
  const unitOf = (o: THREE.Object3D): THREE.Object3D => {
    let unit = o;
    for (let p: THREE.Object3D | null = o; p && p !== src; p = p.parent) {
      if (p.parent && /^wheel_(FL|FR|RL|RR)$/.test(p.parent.name) && p.name.includes('spin')) return p;
      if (/^(body|wheel_(FL|FR|RL|RR))$/.test(p.name)) return p;
      unit = p;
    }
    return unit;
  };
  const meshes: { mesh: THREE.Mesh; mat: Std; unit: THREE.Object3D }[] = [];
  src.traverse((o) => {
    const m = o as THREE.Mesh;
    if (m.isMesh && !Array.isArray(m.material)) meshes.push({ mesh: m, mat: m.material as Std, unit: unitOf(m) });
  });

  // the livery: the body's textured paint with the largest areas
  const area = new Map<Std, number>();
  let whole = 0;
  const [a, b, c] = [new THREE.Vector3(), new THREE.Vector3(), new THREE.Vector3()];
  for (const { mesh, mat, unit } of meshes) {
    if (unit.name.startsWith('wheel') || unit.name.includes('spin')) continue;
    const p = mesh.geometry.getAttribute('position');
    const ix = mesh.geometry.getIndex();
    let s = 0;
    for (let i = 0; i + 2 < (ix?.count ?? p.count); i += 3) {
      a.fromBufferAttribute(p, ix ? ix.getX(i) : i).applyMatrix4(mesh.matrixWorld);
      b.fromBufferAttribute(p, ix ? ix.getX(i + 1) : i + 1).applyMatrix4(mesh.matrixWorld);
      c.fromBufferAttribute(p, ix ? ix.getX(i + 2) : i + 2).applyMatrix4(mesh.matrixWorld);
      s += b.sub(a).cross(c.sub(a)).length() / 2;
    }
    whole += s;
    if (mat.map && !mat.transparent) area.set(mat, (area.get(mat) ?? 0) + s);
  }
  const keep = new Set(
    [...area]
      .sort((x, y) => y[1] - x[1])
      .slice(0, 2)
      .filter(([, s], i) => i === 0 || s > whole * LIVERY_SHARE)
      .map(([m]) => m),
  );

  const soups = new Map<THREE.Object3D, Map<Std, Soup>>();
  const inv = new THREE.Matrix4();
  const toUnit = new THREE.Matrix4();
  const nm = new THREE.Matrix3();
  const uv = new THREE.Vector2();
  const tint = new THREE.Color();
  for (const { mesh, mat, unit } of meshes) {
    const glass = GLASS_RE.test(mat.name) || !!look?.glass?.includes(mat.name);
    const own = keep.has(mat) && !/^wheel|spin/.test(unit.name);
    const lamp = mat.name.startsWith('LIGHT_HEAD') ? lamps.head : mat.name.startsWith('LIGHT_TAIL') ? lamps.tail : null;
    // see-through decals over the paint: without their transparency they would be solid plates
    if (mat.transparent && !glass && !own && !lamp) continue;
    const key = own ? mat : (lamp ?? baked);
    let of = soups.get(unit);
    if (!of) soups.set(unit, (of = new Map()));
    let s = of.get(key);
    if (!s) of.set(key, (s = { pos: [], nrm: [], extra: [] }));
    toUnit.multiplyMatrices(inv.copy(unit.matrixWorld).invert(), mesh.matrixWorld);
    nm.getNormalMatrix(toUnit);
    const g = mesh.geometry;
    const p = g.getAttribute('position');
    const n = g.getAttribute('normal') as THREE.BufferAttribute | undefined;
    const t = g.getAttribute('uv') as THREE.BufferAttribute | undefined;
    const ix = g.getIndex();
    const mirrored = toUnit.determinant() < 0;
    tint.copy(mat.color ?? tint.set(0xffffff)).multiplyScalar(look?.tint?.[mat.name] ?? 1);
    const plain = look?.plain?.[mat.name];
    if (plain) tint.set(plain);
    const map = plain || own || !t ? null : mat.map;
    let px: Uint8Array | undefined;
    if (map) {
      px = pixels.get(map);
      if (!px) pixels.set(map, (px = readTexture(renderer, map, target)));
      map.updateMatrix();
    }
    const count = ix?.count ?? p.count;
    for (let i = 0; i < count; i++) {
      // a mirrored part's triangles turn the other way
      const j = mirrored ? i - (i % 3) + (2 - (i % 3)) : i;
      const k = ix ? ix.getX(j) : j;
      a.fromBufferAttribute(p, k).applyMatrix4(toUnit);
      s.pos.push(a.x, a.y, a.z);
      if (n) b.fromBufferAttribute(n, k).applyMatrix3(nm).normalize();
      else b.set(0, 1, 0);
      s.nrm.push(b.x, b.y, b.z);
      if (own) s.extra.push(t ? t.getX(k) : 0, t ? t.getY(k) : 0);
      else if (glass && !lamp) s.extra.push(...GLASS_RGB);
      else if (map && px && t) {
        uv.set(t.getX(k), t.getY(k)).applyMatrix3(map.matrix);
        const u = Math.floor((uv.x - Math.floor(uv.x)) * READ_PX) % READ_PX;
        const v = Math.floor((uv.y - Math.floor(uv.y)) * READ_PX) % READ_PX;
        const o = (v * READ_PX + u) * 4;
        s.extra.push((px[o] / 255) ** 2 * tint.r, (px[o + 1] / 255) ** 2 * tint.g, (px[o + 2] / 255) ** 2 * tint.b);
      } else s.extra.push(tint.r, tint.g, tint.b);
    }
  }
  target.dispose();

  const root = new THREE.Group();
  root.name = src.name;
  const copies = new Map<THREE.Object3D, THREE.Object3D>([[src, root]]);
  const copyOf = (o: THREE.Object3D): THREE.Object3D => {
    let x = copies.get(o);
    if (x) return x;
    x = new THREE.Group();
    x.name = o.name;
    x.position.copy(o.position);
    x.quaternion.copy(o.quaternion);
    x.scale.copy(o.scale);
    copies.set(o, x);
    copyOf(o.parent ?? src).add(x);
    return x;
  };
  for (const [unit, mats] of soups)
    for (const [mat, s] of mats) {
      const g = new THREE.BufferGeometry();
      g.setAttribute('position', new THREE.Float32BufferAttribute(s.pos, 3));
      g.setAttribute('normal', new THREE.Float32BufferAttribute(s.nrm, 3));
      if (mat.vertexColors && !keep.has(mat)) g.setAttribute('color', new THREE.Float32BufferAttribute(s.extra, 3));
      else g.setAttribute('uv', new THREE.Float32BufferAttribute(s.extra, 2));
      const m = new THREE.Mesh(g, mat);
      m.name = `${unit.name}_${mat.name}`;
      copyOf(unit).add(m);
    }
  return root;
}
