import * as THREE from 'three';
import { GLTFLoader, type GLTF } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { KTX2Loader } from 'three/examples/jsm/loaders/KTX2Loader.js';
import { MeshoptDecoder } from 'three/examples/jsm/libs/meshopt_decoder.module.js';
import type { CarEntry, CarsFile, Surface, TrackData } from '@apex/shared';
import { ASSET_BASE } from '../config';
import { assetFetch } from '../mobile/assetCache';
import { decodeCartoonData, type CartoonData, type CartoonDataFile } from './cartoonData';
import { bakeCar } from './carBake';
import type { CartoonKit } from './cartoonTrack';

export type Progress = (loaded: number, total: number, label: string) => void;

let loader: GLTFLoader | null = null;
let gl: THREE.WebGLRenderer | null = null;
let ktx2: KTX2Loader | null = null;

export function initLoaders(renderer: THREE.WebGLRenderer): GLTFLoader {
  if (loader) return loader;
  gl = renderer;
  ktx2 = new KTX2Loader().setTranscoderPath(`${import.meta.env.BASE_URL}libs/basis/`).detectSupport(renderer);
  loader = new GLTFLoader().setKTX2Loader(ktx2).setMeshoptDecoder(MeshoptDecoder);
  return loader;
}

export function url(p: string): string {
  return `${ASSET_BASE}${p}`;
}

/** Attempts per file, and the wait before each retry (ms). */
const FETCH_TRIES = 4;
const RETRY_WAIT = [600, 1800, 4000];

/**
 * fetch with byte progress (used for the loading bar). A session downloads 50–75 MB in dozens of files (more
 * cars, more files), so a dropped connection or a server hiccup on one of them is retried instead of failing
 * the whole load; a missing file (4xx) fails at once.
 */
export async function fetchWithProgress(path: string, onBytes: (n: number) => void): Promise<ArrayBuffer> {
  for (let attempt = 1; ; attempt++) {
    let size = 0;
    try {
      const res = await assetFetch(url(path));
      if (!res.ok || !res.body) {
        const err = new Error(`Failed to load ${path} (${res.status})`);
        if (res.status >= 400 && res.status < 500 && res.status !== 408 && res.status !== 429) (err as { fatal?: boolean }).fatal = true;
        throw err;
      }
      const reader = res.body.getReader();
      const chunks: Uint8Array[] = [];
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        chunks.push(value);
        size += value.byteLength;
        onBytes(value.byteLength);
      }
      const out = new Uint8Array(size);
      let o = 0;
      for (const c of chunks) {
        out.set(c, o);
        o += c.byteLength;
      }
      return out.buffer;
    } catch (e) {
      onBytes(-size); // the progress bar counts this file again on the next attempt
      if ((e as { fatal?: boolean }).fatal || attempt >= FETCH_TRIES) throw e;
      console.warn(`[assets] ${path}: ${(e as Error).message}, retrying (${attempt}/${FETCH_TRIES - 1})`);
      await new Promise((r) => setTimeout(r, RETRY_WAIT[attempt - 1] ?? 4000));
    }
  }
}

/** A JSON asset, retried like the rest. */
async function fetchJson<T>(path: string, failMessage: string): Promise<T> {
  try {
    return JSON.parse(new TextDecoder().decode(await fetchWithProgress(path, () => {}))) as T;
  } catch (e) {
    console.warn(`[assets] ${path}:`, e);
    throw new Error(failMessage);
  }
}

/** Remember a load, but forget it when it fails, so the next session tries again instead of failing at once. */
function cached<K, V>(map: Map<K, Promise<V>>, key: K, make: () => Promise<V>): Promise<V> {
  let p = map.get(key);
  if (!p) {
    p = make();
    map.set(key, p);
    p.catch(() => map.get(key) === p && map.delete(key));
  }
  return p;
}

export async function parseGltf(buf: ArrayBuffer): Promise<GLTF> {
  if (!loader) throw new Error('loaders not initialised');
  return loader.parseAsync(buf, '');
}

const carsCache = new Map<string, Promise<CarsFile>>();
export function loadCarsFile(): Promise<CarsFile> {
  return cached(carsCache, 'cars', () =>
    fetchJson<CarsFile>('assets/cars.json', 'Could not load the car list (assets/cars.json). Did you run `pnpm assets`?').then((f) => {
      // thumbnails are page-relative paths: point them at the asset host when it is elsewhere (mobile app)
      if (ASSET_BASE !== import.meta.env.BASE_URL) for (const c of f.cars) if (c.thumbnail && !/^[a-z]+:/i.test(c.thumbnail)) c.thumbnail = url(c.thumbnail);
      return f;
    }),
  );
}

export interface TrackIndexEntry {
  id: string;
  name: string;
  length: number;
  turns: number | null;
  file: string;
  default: boolean;
  /** Map the layout belongs to (maps/<id>.json); absent = the Nürburgring. */
  map?: string;
}

const indexCache = new Map<string, Promise<TrackIndexEntry[]>>();
/** The layouts the host can choose (assets/tracks.json); empty while it can't be loaded (asked again next time). */
export function loadTrackIndex(): Promise<TrackIndexEntry[]> {
  return cached(indexCache, 'index', () =>
    fetchJson<{ tracks: TrackIndexEntry[] }>('assets/tracks.json', 'Could not load the track list.').then((j) => j.tracks),
  ).catch(() => []);
}

const trackFiles = new Map<string, Promise<TrackData>>();
/** A layout by id (the default GP when the id is unknown). */
export async function loadTrackFile(trackId?: string): Promise<TrackData> {
  const index = await loadTrackIndex();
  // without the list a chosen layout can't be found: never fall back to another circuit than the session's
  if (trackId && !index.length) throw new Error('Could not load the track list.');
  const entry = index.find((t) => t.id === trackId) ?? index.find((t) => t.default);
  const file = entry?.file ?? 'assets/track.json';
  return cached(trackFiles, file, () =>
    fetchJson<TrackData>(file, `Could not load the track (${file}).`).then((d) => ({
      ...d,
      turns: d.turns ?? entry?.turns ?? null,
      map: entry?.map ?? 'nurburgring',
    })),
  );
}

const shapes = new Map<string, Promise<CartoonData | null>>();
/**
 * A layout's cartoon shape (assets/cartoon/<id>.json, cartoonData.ts), or null when it has none (the circuit is
 * then planned from the layout alone) or the file is for another version of the layout.
 */
export function loadCartoonData(track: TrackData, onBytes: (n: number) => void = () => {}): Promise<CartoonData | null> {
  return cached(shapes, track.id, () =>
    fetchWithProgress(`assets/cartoon/${track.id}.json`, onBytes).then(
      (buf) => decodeCartoonData(track, JSON.parse(new TextDecoder().decode(buf)) as CartoonDataFile),
      () => null,
    ),
  );
}

/**
 * A float copy of a quantised geometry (KHR_mesh_quantization: 16-bit normalised positions, the node's scale
 * restoring the size): moved to metres in place, the normalised integers clamped at ±1 m and a 13 m stand shrank to
 * a 1 m blob.
 */
function unquantised(g: THREE.BufferGeometry): THREE.BufferGeometry {
  const out = new THREE.BufferGeometry();
  for (const [name, a] of Object.entries(g.attributes)) {
    const f = new Float32Array(a.count * a.itemSize);
    for (let i = 0; i < a.count; i++) for (let c = 0; c < a.itemSize; c++) f[i * a.itemSize + c] = a.getComponent(i, c);
    out.setAttribute(name, new THREE.BufferAttribute(f, a.itemSize));
  }
  if (g.index) out.setIndex(g.index.clone());
  return out;
}

let kitLoad: Promise<CartoonKit | null> | null = null;
/**
 * The cartoon circuits' props (assets/cartoon/kit.glb: grandstands, braking boards...; 0.4 MB) and the fences'
 * chain-link (fence.webp), once per visit; null if they can't be had (the circuit is then built without them).
 */
export function loadCartoonKit(onBytes: (n: number) => void = () => {}): Promise<CartoonKit | null> {
  kitLoad ??= Promise.all([
    fetchWithProgress('assets/cartoon/kit.glb', onBytes).then(parseGltf),
    fetchWithProgress('assets/cartoon/fence.webp', onBytes).then((buf) => createImageBitmap(new Blob([buf], { type: 'image/webp' }))),
  ]).then(
    ([gltf, bitmap]) => {
      const props: CartoonKit['props'] = new Map();
      // the kit's materials as the rest of the cartoon circuit's: plain Lambert over its texture (the exported PBR
      // ones came out metallic, black without an environment to reflect)
      const lambert = new Map<THREE.Material, THREE.Material>();
      const flat = (m: THREE.Material) => {
        let l = lambert.get(m);
        if (!l) {
          const std = m as THREE.MeshStandardMaterial;
          l = new THREE.MeshLambertMaterial({ name: `${m.name}_kit`, map: std.map ?? null, color: std.color ?? 0xffffff, side: THREE.DoubleSide });
          lambert.set(m, l);
        }
        return l;
      };
      gltf.scene.updateMatrixWorld(true);
      gltf.scene.traverse((o) => {
        const m = o as THREE.Mesh;
        if (!m.isMesh) return;
        // (the loader drops the dot of a name such as paddock.001)
        const name = m.name.replace(/[.]?0\d\d$/, '');
        props.set(name, { geometry: unquantised(m.geometry).applyMatrix4(m.matrixWorld), material: flat(m.material as THREE.Material) });
      });
      const fence = new THREE.Texture(bitmap);
      fence.wrapS = fence.wrapT = THREE.RepeatWrapping;
      fence.colorSpace = THREE.SRGBColorSpace;
      fence.anisotropy = 4;
      fence.needsUpdate = true;
      return { props, fence };
    },
    (e: unknown) => {
      console.warn('cartoon kit not loaded', e);
      kitLoad = null;
      return null;
    },
  );
  return kitLoad;
}

/* ------------------------------------------------------------- cars --- */

export interface CarModel {
  entry: CarEntry;
  lods: THREE.Group[];
  /** LOD index of lods[0] (1: the light levels only, LOD0 added later). */
  firstLevel: number;
}

const carModels = new Map<string, Promise<CarModel>>();

/**
 * Loads LODs `firstLevel` … `lodsWanted - 1` of a car once; instances are cloned from these.
 * `bakeFrom`: levels from this one on are baked into a few draws (carBake.ts): rivals' lightest always, their middle one
 * on the weaker presets. `cockpit`: your own car with its high-detail interior model in place of LOD0 (when the car has one).
 */
export function loadCarModel(
  entry: CarEntry,
  onBytes: (n: number) => void = () => {},
  lodsWanted = 3,
  cockpit = false,
  firstLevel = 0,
  bakeFrom = 2,
): Promise<CarModel> {
  const files = cockpit && entry.cockpit ? [entry.cockpit, ...entry.lods.slice(1)] : entry.lods;
  const first = Math.min(firstLevel, files.length - 1);
  const key = `${entry.id}:${first}-${lodsWanted}:${cockpit && !!entry.cockpit}:${bakeFrom}`;
  return cached(carModels, key, async () => {
    const lods: THREE.Group[] = [];
    for (const f of files.slice(first, lodsWanted)) {
      const g = await parseGltf(await fetchWithProgress(f, onBytes));
      lods.push(gl && first + lods.length >= bakeFrom ? bakeCar(g.scene, entry, gl) : g.scene);
    }
    return { entry, lods, firstLevel: first };
  });
}

/* -------------------------------------------------------- collision --- */

export interface CollisionMesh {
  surface: Surface;
  positions: Float32Array;
  indices: Uint32Array;
}
