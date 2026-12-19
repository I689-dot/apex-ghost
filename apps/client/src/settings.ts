import type { PadLayout } from './input/padMap';
import { defaultLang, type Lang } from './i18n';
export type QualityPreset = 'verylow' | 'low' | 'medium' | 'high' | 'ultra';

export const CONTROL_ACTIONS = [
  'throttle',
  'brake',
  'steerLeft',
  'steerRight',
  'handbrake',
  'shiftUp',
  'shiftDown',
  'resetCar',
  'toggleGearbox',
  'lookLeft',
  'lookRight',
  'lookBack',
  'timing',
  'pause',
  'camera',
  'damage',
  'tvCamera',
  // 'hushRadio', (team radio off for now)
] as const;
export type CameraMode = 'cockpit' | 'chase' | 'far';
export const CAMERA_MODES: CameraMode[] = ['cockpit', 'chase', 'far'];

export type ControlAction = (typeof CONTROL_ACTIONS)[number];
export type KeyBindings = Record<ControlAction, string[]>;

export const ACTION_LABEL: Record<ControlAction, string> = {
  throttle: 'Throttle',
  brake: 'Brake / reverse',
  steerLeft: 'Steer left',
  steerRight: 'Steer right',
  handbrake: 'Handbrake',
  shiftUp: 'Shift up',
  shiftDown: 'Shift down',
  resetCar: 'Reset to track',
  toggleGearbox: 'Manual / automatic',
  lookLeft: 'Look left',
  lookRight: 'Look right',
  lookBack: 'Look back',
  timing: 'Timing screen (hold)',
  pause: 'Pause menu',
  camera: 'Change camera',
  damage: 'Damage report (hold)',
  tvCamera: 'TV cameras',
  // hushRadio: 'Silence the radio (30 s)',
};

export const DEFAULT_BINDINGS: KeyBindings = {
  throttle: ['KeyW', 'ArrowUp'],
  brake: ['KeyS', 'ArrowDown'],
  steerLeft: ['KeyA', 'ArrowLeft'],
  steerRight: ['KeyD', 'ArrowRight'],
  handbrake: ['Space'],
  shiftUp: ['ShiftLeft', 'KeyE'],
  shiftDown: ['ControlLeft', 'KeyQ'],
  resetCar: ['KeyR'],
  toggleGearbox: ['KeyM'],
  lookLeft: ['KeyZ'],
  lookRight: ['KeyC'],
  lookBack: ['KeyX'],
  timing: ['Tab'],
  pause: ['Escape'],
  camera: ['KeyV'],
  damage: ['KeyF'],
  tvCamera: ['KeyT'],
  // hushRadio: ['KeyH'],
};

export interface Assists {
  abs: boolean;
  /** 0 off, 1 low, 2 high */
  tc: 0 | 1 | 2;
  stability: boolean;
  steering: boolean;
}

/** Before the session, as in GT3 practice: tyres, rear wing, brake balance, and the deeper setup (carSetup.ts). */
export interface CarSetup {
  tyre: 'soft' | 'medium' | 'hard' | 'wet';
  /** Wing angle: low = top speed, high = cornering grip (and drag). */
  wing: 'low' | 'medium' | 'high';
  /** Front share of brake force, 0.54 … 0.66. */
  brakeBias: number;
  /** Cold tyre pressures (psi), front / rear; null: the crew sets them for the hot target. */
  pressure: [number, number] | null;
  /** Ride height from the car's baseline (mm, − = lower), front / rear. */
  ride: [number, number];
  /** Anti-roll bars, dampers (bump, rebound): clicks 1 (soft) … 7 (stiff), 4 = baseline; front / rear. */
  arb: [number, number];
  bump: [number, number];
  rebound: [number, number];
  /** Fuel load at the start (l), with the host's fuel rule. */
  fuelL: number;
}

export interface Settings {
  nickname: string;
  /** Interface language (first run: the browser's). */
  language: Lang;
  quality: QualityPreset;
  qualityAuto: boolean;
  /** Individual graphics settings on top of the preset (unset: the preset's). */
  graphics: GraphicsOverrides;
  resolutionScale: number;
  dynamicResolution: boolean;
  /** Phone app: display refresh rate asked for (60, or the screen's 90 / 120 / 144 Hz). */
  refreshRate: number;
  fov: number;
  /** The head thrown by the G-forces (0 off … 1 full) and the camera shaking on kerbs and bumps (ACC's options). */
  headMovement: number;
  cameraShake: number;
  /** Cockpit camera adjustment (m): + raises the eye / moves it forward. */
  seatHeight: number;
  seatForward: number;
  assists: Assists;
  manualGearbox: boolean;
  /** Driving view: from the seat, or chase cameras behind the car. */
  camera: CameraMode;
  /** During a pit stop: a TV camera on the crew (as F1's broadcast stops), or stay in the car (as iRacing). */
  pitCamera: 'tv' | 'car';
  /** Virtual rear-view mirror at the top of the screen. */
  mirror: boolean;
  units: 'kmh' | 'mph';
  /** Race overlays (after iRacing / ACC): the relative box, pedal and steering inputs, the side spotter, the delta bar. */
  overlays: { relative: boolean; inputs: boolean; spotter: boolean; deltaBar: boolean; trackMap: boolean };
  /** Racing-line assist: off, braking zones and corners only, or the whole lap. */
  racingLine: 'off' | 'corners' | 'full';
  showPerf: boolean;
  /** Replay your best valid lap as a translucent ghost car. */
  ghost: boolean;
  /** Car setup chosen in the lobby. */
  carSetup: CarSetup;
  /** Mixer levels 0..1 (opponents: the other cars' engines; tyres: tyres, kerbs, gravel, grass, scrapes); chimes on/off. */
  audio: { master: number; engine: number; effects: number; ambience: number; radio: number; opponents: number; tyres: number; chimes: boolean };
  /** Keyboard (AC / ACC keyboard options): seconds from nothing to full throttle and brake (a tap gives part of it), steering speed. */
  keyboard: { throttleRamp: number; brakeRamp: number; steerSpeed: number };
  /** The HUD (F1's on-track display options): size, opacity, and which parts show. */
  hud: { scale: number; opacity: number; timing: boolean; lapInfo: boolean; tyres: boolean; revLights: boolean; messages: boolean; map: boolean };
  /** Chase cameras: distance and height (× the default), how much they lag the car's turning (× the default). */
  chase: { distance: number; height: number; lag: number };
  /** Cockpit view turns into the corners with the steering (0 off, 1 the default, 2 twice as much), as rFactor / ACC "look to apex". */
  lookToApex: number;
  /** Picture brightness (× the exposure). */
  brightness: number;
  /** The AI drivers' pace (× their skill), on the races you host or play solo. */
  ai: { difficulty: number };
  /** Your car, chosen in the garage before a session (it is picked for you in every lobby; null: not chosen yet). */
  garageCar: string | null;
  /** The driver profile kept in this browser for solo and LAN races (a signed-in account keeps its own on the server). */
  profile: {
    num: number | null;
    abbr: string;
    country: string;
    colour: string;
    /** Helmet design and second colour (ui/avatar.ts), a photo of your own instead (data URL, this browser only). */
    avatar: string;
    photo: string | null;
    /** The profile card's background: a circuit photo, or none. */
    banner: 'spa' | 'zandvoort' | 'nurburgring' | 'none';
  };
  bindings: KeyBindings;
  /**
   * Game controller: stick dead zone (0…0.25), steering curve exponent (1 = linear, higher = finer near centre),
   * steering speed (× the rate limit), speed sensitivity (0 = same speed at any speed … 1 = much calmer at speed),
   * brake curve exponent, rumble.
   */
  /**
   * Steering wheel (a controller the browser reports as a wheel, or set by hand): its base's rotation lock to lock (the
   * same as set in the wheel's own software, 900° as the sims recommend); the car's real lock is then used from it
   * (soft lock), steering is 1:1 with no filters, the pedals linear with the brake's own curve.
   */
  wheel: { mode: 'auto' | 'wheel' | 'pad'; rotationDeg: number; brakeCurve: number };
  pad: {
    deadzone: number;
    steerCurve: number;
    steerSpeed: number;
    speedSens: number;
    brakeCurve: number;
    /** Pedals (F1's controller calibration): dead zone and saturation (the travel where it reaches 100 %) per trigger, throttle curve. */
    throttleDeadzone: number;
    throttleSaturation: number;
    throttleCurve: number;
    brakeDeadzone: number;
    brakeSaturation: number;
    /** Stick travel where full lock is reached. */
    steerSaturation: number;
    /** Pedals on the triggers, or on the right stick (up throttle, down brake). */
    pedals: 'triggers' | 'rightStick';
    /** Triggers that are only on or off (Switch Pro ZL/ZR): seconds to reach full while held. */
    digitalRamp: number;
    vibration: boolean;
    /** Button layouts set up by the player, per controller (input/padMap.ts). */
    layouts: Record<string, PadLayout>;
  };
}

const KEY = 'apexghost.settings.v1';

export const DEFAULT_SETTINGS: Settings = {
  nickname: '',
  language: defaultLang(),
  quality: 'medium',
  qualityAuto: true,
  graphics: {},
  resolutionScale: 1,
  dynamicResolution: true,
  refreshRate: 60,
  fov: 58,
  seatHeight: 0,
  seatForward: 0,
  assists: { abs: true, tc: 1, stability: false, steering: false },
  manualGearbox: false,
  camera: 'cockpit',
  pitCamera: 'tv',
  mirror: true,
  units: 'kmh',
  racingLine: 'corners',
  showPerf: false,
  headMovement: 1,
  cameraShake: 1,
  overlays: { relative: true, inputs: true, spotter: true, deltaBar: true, trackMap: true },
  audio: { master: 0.8, engine: 0.9, effects: 0.8, ambience: 0.6, radio: 0.9, opponents: 0.9, tyres: 0.9, chimes: true },
  keyboard: { throttleRamp: 0.2, brakeRamp: 0.2, steerSpeed: 1 },
  hud: { scale: 1, opacity: 1, timing: true, lapInfo: true, tyres: true, revLights: true, messages: true, map: true },
  chase: { distance: 1, height: 1, lag: 1 },
  lookToApex: 1,
  brightness: 1,
  ai: { difficulty: 1 },
  garageCar: null,
  profile: { num: null, abbr: '', country: '', colour: '#e10600', avatar: 'h1:#ffffff', photo: null, banner: 'spa' },
  carSetup: {
    tyre: 'medium',
    wing: 'medium',
    brakeBias: 0.6,
    pressure: null,
    ride: [0, 0],
    arb: [4, 4],
    bump: [4, 4],
    rebound: [4, 4],
    fuelL: 60,
  },
  ghost: true,
  bindings: DEFAULT_BINDINGS,
  wheel: { mode: 'auto', rotationDeg: 900, brakeCurve: 1 },
  pad: {
    deadzone: 0.06,
    steerCurve: 1.7,
    steerSpeed: 1,
    speedSens: 0.5,
    brakeCurve: 1.4,
    throttleDeadzone: 0.04,
    throttleSaturation: 0.96,
    throttleCurve: 1.1,
    brakeDeadzone: 0.04,
    brakeSaturation: 0.96,
    steerSaturation: 0.97,
    pedals: 'triggers',
    digitalRamp: 0.6,
    vibration: true,
    layouts: {},
  },
};

function safeGet(key: string): string | null {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function safeSet(key: string, value: string): void {
  try {
    localStorage.setItem(key, value);
  } catch {
    /* storage unavailable (private mode): settings just won't persist */
  }
}

export function loadSettings(): Settings {
  const raw = safeGet(KEY);
  if (!raw) return structuredClone(DEFAULT_SETTINGS);
  try {
    const s = JSON.parse(raw) as Partial<Settings>;
    const merged: Settings = { ...structuredClone(DEFAULT_SETTINGS), ...s };
    merged.assists = { ...DEFAULT_SETTINGS.assists, ...(s.assists ?? {}) };
    merged.bindings = { ...DEFAULT_BINDINGS, ...(s.bindings ?? {}) };
    merged.audio = { ...DEFAULT_SETTINGS.audio, ...(s.audio ?? {}) };
    merged.pad = { ...DEFAULT_SETTINGS.pad, ...(s.pad ?? {}) };
    merged.wheel = { ...DEFAULT_SETTINGS.wheel, ...(s.wheel ?? {}) };
    merged.carSetup = { ...DEFAULT_SETTINGS.carSetup, ...(s.carSetup ?? {}) };
    merged.profile = { ...DEFAULT_SETTINGS.profile, ...(s.profile ?? {}) };
    merged.graphics = { ...(s.graphics ?? {}) };
    merged.overlays = { ...DEFAULT_SETTINGS.overlays, ...(s.overlays ?? {}) };
    merged.keyboard = { ...DEFAULT_SETTINGS.keyboard, ...(s.keyboard ?? {}) };
    merged.hud = { ...DEFAULT_SETTINGS.hud, ...(s.hud ?? {}) };
    merged.chase = { ...DEFAULT_SETTINGS.chase, ...(s.chase ?? {}) };
    merged.ai = { ...DEFAULT_SETTINGS.ai, ...(s.ai ?? {}) };
    // the old default (72°, a very wide view: the dash filled half the screen) moves to the new one
    if (s.fov === 72) merged.fov = DEFAULT_SETTINGS.fov;
    return merged;
  } catch {
    return structuredClone(DEFAULT_SETTINGS);
  }
}

export function saveSettings(s: Settings): void {
  safeSet(KEY, JSON.stringify(s));
}

export const settings: Settings = loadSettings();

export function sessionKey(code: string): string {
  return `apexghost.session.${code}`;
}

export function getSession(code: string): string | null {
  try {
    return sessionStorage.getItem(sessionKey(code));
  } catch {
    return null;
  }
}

export function setSession(code: string, token: string | null): void {
  try {
    if (token) sessionStorage.setItem(sessionKey(code), token);
    else sessionStorage.removeItem(sessionKey(code));
  } catch {
    /* ignore */
  }
}

export interface QualityConfig {
  shadowMapSize: number;
  shadows: boolean;
  /** Rendered at this many times the display's resolution, then scaled down (supersampling: Ultra). */
  superSample: number;
  /** Ambient occlusion quality (N8AO's modes) and whether it runs at full resolution. */
  aoQuality: 'Low' | 'Medium' | 'High' | 'Ultra';
  aoFullRes: boolean;
  /** Distances at which cars switch to lighter models, × the base ones (18 m, 80 m). */
  carLodScale: number;
  /** A gentle filmic grade over the frame (contrast, saturation, vignette). */
  grade: boolean;
  shadowRange: number;
  pixelRatioCap: number;
  bloom: boolean;
  /**
   * 'native': the canvas' own MSAA (no post-processing); 'msaa': a multisampled post-processing target; 'smaa':
   * SMAA on the final image; 'taa': temporal anti-aliasing (game/taa.ts), the smoothest on distant detail.
   */
  antialias: AntiAlias;
  /** Reflection environment on track surfaces too (cars always get it). */
  envOnTrack: boolean;
  /** Buildings and trackside objects cast sun shadows (cars always do). */
  sceneryShadows: boolean;
  /** Full PBR shading on scenery; otherwise cheaper Lambert shading for everything but the road. */
  pbrScenery: boolean;
  treeDistance: number;
  sceneryDistance: number;
  rainParticles: number;
  /** Real spot lights for your own headlights (costly on integrated GPUs: every lit pixel evaluates them). */
  ownHeadlightSpots: boolean;
  /** Your car uses its high-detail cockpit model (full interior detail, sharper textures). */
  cockpitDetail: boolean;
  /** Other cars get their full-detail model up close, streamed in after loading (a third of a session's download). */
  remoteDetail: boolean;
  /** Sky clouds: 0 flat (one noise sample), 1 lit cumulus + cirrus, 2 cumulus with deeper self-shadowing. */
  cloudDetail: 0 | 1 | 2;
  /** Screen-space ambient occlusion (N8AO): soft contact shadows in the cockpit and around cars. */
  ao: boolean;
  ownHeadlightShadows: boolean;
  /** Trees cast sun shadows (alpha-tested foliage in the shadow pass is expensive). */
  treeShadows: boolean;
  softShadows: boolean;
  anisotropy: number;
  envMapSize: number;
  /** The rear-view mirror is redrawn every n-th frame, and sees this far (m). */
  mirrorEvery: number;
  mirrorFar: number;
  /** × the cartoon circuits' draw distances (cartoonTrack.ts RANGE). */
  propScale: number;
  /** Pit crews: 0 none, 1 simple figures, 2 the animated mechanics up close. */
  crews: 0 | 1 | 2;
  /** The page without blurred glass behind its panels (backdrop-filter: the browser redraws it every frame). */
  lite: boolean;
  /** Plain shading (Lambert) on the cars and the road, and no worn-in rubber on it: half of a small GPU's frame. */
  plain: boolean;
}

export const QUALITY: Record<QualityPreset, QualityConfig> = {
  // Very low: for PCs with ten-year-old or no real graphics; no multisampling (Graphics asks for it when the page
  // opens), the nearest scenery only
  verylow: {
    shadowMapSize: 1024,
    shadows: false,
    superSample: 1,
    aoQuality: 'Low',
    aoFullRes: false,
    carLodScale: 1,
    grade: false,
    shadowRange: 60,
    pixelRatioCap: 1,
    bloom: false,
    antialias: 'native',
    envOnTrack: false,
    sceneryShadows: false,
    pbrScenery: false,
    treeDistance: 120,
    sceneryDistance: 250,
    rainParticles: 1200,
    ao: false,
    cockpitDetail: false,
    remoteDetail: false,
    cloudDetail: 0,
    ownHeadlightSpots: false,
    ownHeadlightShadows: false,
    treeShadows: false,
    softShadows: false,
    anisotropy: 1,
    envMapSize: 64,
    mirrorEvery: 4,
    mirrorFar: 150,
    propScale: 0.35,
    crews: 0,
    lite: true,
    plain: true,
  },
  low: {
    shadowMapSize: 1024,
    shadows: false,
    superSample: 1,
    aoQuality: 'Low',
    aoFullRes: false,
    carLodScale: 1,
    grade: false,
    shadowRange: 60,
    pixelRatioCap: 1,
    bloom: false,
    antialias: 'native',
    envOnTrack: false,
    sceneryShadows: false,
    pbrScenery: false,
    treeDistance: 180,
    sceneryDistance: 380,
    rainParticles: 3000,
    ao: false,
    cockpitDetail: false,
    remoteDetail: false,
    cloudDetail: 0,
    ownHeadlightSpots: false,
    ownHeadlightShadows: false,
    treeShadows: false,
    softShadows: false,
    anisotropy: 1,
    envMapSize: 64,
    mirrorEvery: 3,
    mirrorFar: 260,
    propScale: 0.6,
    crews: 1,
    lite: true,
    plain: false,
  },
  medium: {
    shadowMapSize: 2048,
    shadows: true,
    superSample: 1,
    aoQuality: 'Low',
    aoFullRes: false,
    carLodScale: 1,
    grade: false,
    shadowRange: 60,
    pixelRatioCap: 1,
    bloom: false,
    antialias: 'native',
    envOnTrack: false,
    sceneryShadows: false,
    pbrScenery: false,
    treeDistance: 380,
    sceneryDistance: 800,
    rainParticles: 6000,
    ao: false,
    cockpitDetail: true,
    remoteDetail: false,
    cloudDetail: 1,
    ownHeadlightSpots: false,
    ownHeadlightShadows: false,
    treeShadows: false,
    softShadows: false,
    anisotropy: 4,
    envMapSize: 128,
    mirrorEvery: 2,
    mirrorFar: 450,
    propScale: 1,
    crews: 1,
    lite: false,
    plain: false,
  },
  high: {
    shadowMapSize: 2048,
    shadows: true,
    superSample: 1,
    aoQuality: 'Medium',
    aoFullRes: false,
    carLodScale: 1.4,
    grade: true,
    shadowRange: 120,
    pixelRatioCap: 1.5,
    bloom: true,
    antialias: 'msaa',
    envOnTrack: true,
    sceneryShadows: true,
    pbrScenery: true,
    treeDistance: 700,
    sceneryDistance: 1500,
    rainParticles: 10000,
    ao: true,
    cockpitDetail: true,
    remoteDetail: true,
    cloudDetail: 2,
    ownHeadlightSpots: true,
    ownHeadlightShadows: true,
    treeShadows: true,
    softShadows: true,
    anisotropy: 8,
    envMapSize: 256,
    mirrorEvery: 1,
    mirrorFar: 600,
    propScale: 1.4,
    crews: 2,
    lite: false,
    plain: false,
  },
  // Ultra: picture quality only, whatever it costs (the user's rule): 2× supersampling with TAA on top (the
  // smoothest distant edges and textures), full-resolution AO, the longest view and the most trees
  ultra: {
    shadowMapSize: 8192,
    shadows: true,
    superSample: 2,
    aoQuality: 'High',
    aoFullRes: true,
    carLodScale: 4,
    grade: true,
    shadowRange: 200,
    pixelRatioCap: 2,
    bloom: true,
    antialias: 'taa',
    envOnTrack: true,
    sceneryShadows: true,
    pbrScenery: true,
    treeDistance: 2000,
    sceneryDistance: 4500,
    rainParticles: 18000,
    ao: true,
    cockpitDetail: true,
    remoteDetail: true,
    cloudDetail: 2,
    ownHeadlightSpots: true,
    ownHeadlightShadows: true,
    treeShadows: true,
    softShadows: true,
    anisotropy: 16,
    envMapSize: 1024,
    mirrorEvery: 1,
    mirrorFar: 600,
    propScale: 4,
    crews: 2,
    lite: false,
    plain: false,
  },
};

export type AntiAlias = 'native' | 'msaa' | 'smaa' | 'taa';

/**
 * Settings → Graphics, one by one: each group takes its values from the preset named (Low … Ultra), or the main
 * preset's when unset. Anti-aliasing and supersampling are set directly.
 */
export const GRAPHICS_GROUPS = {
  shadows: ['shadowMapSize', 'shadows', 'shadowRange', 'softShadows', 'sceneryShadows', 'treeShadows', 'ownHeadlightShadows'],
  ao: ['ao', 'aoQuality', 'aoFullRes'],
  textures: ['anisotropy', 'envMapSize', 'pbrScenery', 'envOnTrack'],
  viewDistance: ['sceneryDistance', 'carLodScale'],
  trees: ['treeDistance'],
  clouds: ['cloudDetail'],
  effects: ['bloom', 'grade', 'rainParticles'],
} as const satisfies Record<string, readonly (keyof QualityConfig)[]>;
export type GraphicsGroup = keyof typeof GRAPHICS_GROUPS;

export type GraphicsOverrides = Partial<Record<GraphicsGroup, QualityPreset>> & {
  antialias?: AntiAlias;
  /** Render resolution × the display's (1 = native, 2 = 4× the pixels, scaled down). */
  superSample?: number;
};

let cached: { key: string; q: QualityConfig } | null = null;

/**
 * The graphics in effect: the preset with the individual settings over it. The same object while nothing changes
 * (parts of the game rebuild when it is a different one).
 */
export function qualityConfig(): QualityConfig {
  const key = `${settings.quality}|${JSON.stringify(settings.graphics)}`;
  if (cached?.key === key) return cached.q;
  const q: QualityConfig = { ...QUALITY[settings.quality] };
  const o = settings.graphics;
  for (const g of Object.keys(GRAPHICS_GROUPS) as GraphicsGroup[]) {
    const from = o[g];
    if (!from || !QUALITY[from]) continue;
    for (const k of GRAPHICS_GROUPS[g]) (q as unknown as Record<string, unknown>)[k] = QUALITY[from][k];
  }
  if (o.antialias) q.antialias = o.antialias;
  if (o.superSample) q.superSample = o.superSample;
  cached = { key, q };
  return q;
}

/** First-launch guess from the GPU renderer string. */
export function detectQuality(gl: WebGL2RenderingContext | null): QualityPreset {
  if (!gl) return 'verylow';
  const ext = gl.getExtension('WEBGL_debug_renderer_info');
  const r = (ext ? String(gl.getParameter(ext.UNMASKED_RENDERER_WEBGL)) : String(gl.getParameter(gl.RENDERER))).toLowerCase();
  if (/swiftshader|llvmpipe|software|basic render/.test(r)) return 'verylow';
  // old or tiny GPUs: Intel's before UHD and Iris Xe, GeForce up to the 700s' small ones, Radeon HD, early phone chips;
  // or two processor threads, which cannot feed any GPU
  if (
    /hd graphics|\bgma\b|g4[15]\b|geforce (8|9)\d{3}|geforce (gt|g|210)\b|geforce \d{3}m|radeon hd|mali-[4t]|adreno \(tm\) [345]/.test(r) ||
    (navigator.hardwareConcurrency ?? 4) <= 2
  )
    return 'verylow';
  if (/rtx\s*(30[6-9]|40|50)|rx\s*(6[7-9]|7[7-9]|9)\d\d|apple m[2-4] (pro|max)/.test(r)) return 'ultra';
  if (/rtx|gtx\s*1(07|08)|rx\s*(5[67]|6[0-6])\d\d|radeon pro|apple m[1-4]/.test(r)) return 'high';
  // integrated GPUs (Intel Iris Xe/UHD, AMD Vega/Radeon Graphics APUs) start on Low; dynamic resolution helps further
  if (/intel|uhd|iris|hd graphics|mali|adreno|radeon(\(tm\))? graphics|vega\s*\d|renoir|cezanne|rembrandt|phoenix/.test(r)) return 'low';
  if (/gtx|rx\s*(4|5)\d\d|arc|radeon/.test(r)) return 'medium';
  return 'medium';
}
