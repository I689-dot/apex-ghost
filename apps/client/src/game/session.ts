import * as THREE from 'three';
import RAPIER from '@dimforge/rapier3d-compat';
import {
  PENALTY,
  WEATHER_LABEL,
  FLAG_BRAKE,
  FLAG_HANDBRAKE,
  FLAG_HEADLIGHTS,
  FLAG_OFF_TRACK,
  FLAG_HIT,
  FLAG_RESET,
  FLAG_REVERSE,
  FLAG_SMOKE,
  INTERP_DELAY_MS,
  MAX_BUMP_IMPULSE,
  PHYSICS_HZ,
  RACE_CONTROL,
  RESET_FREEZE_MS,
  STATE_HZ,
  STATES_PER_PACKET,
  CLIENT_HEADER,
  STATE_BYTES,
  RaceTracker,
  decodeRelay,
  encodeBotStates,
  greenState,
  pitWindowLaps,
  PIT_WINDOW,
  safetyCarAt,
  safetyCarPath,
  wrapDelta,
  encodeClientStates,
  makeCarState,
  nearestCenterlineIndex,
  progressAt,
  planWeather,
  temperatures,
  weatherAt,
  DEFAULT_BOT_LEVEL,
  type CarEntry,
  type Temperatures,
  type CarState,
  type CarsFile,
  type PenaltyReason,
  type RaceControlState,
  type RaceEvent,
  type RaceSetup,
  type RoomSnapshot,
  type ServerMsg,
  type Standing,
  type TrackData,
  type WeatherState,
  type SafetyCarPath,
} from '@apex/shared';
import type { Connection } from '../net/connection';
import { RemoteCarBuffer } from '../net/remote';
import { DamageState } from '../physics/damage';
import { InputSmoother, Keyboard, WHEEL } from '../physics/input';
import { FUEL, PROXY_GROUPS, Vehicle, trackRubber } from '../physics/vehicle';
import { CAMERA_MODES, saveSettings, settings } from '../settings';
import { Hud } from '../ui/hud';
import { loadCarModel, loadTrackFile, type Progress } from './assets';
import { buildCartoonTrack } from './cartoonTrack';
import { CARTOON_TRACKS } from '../config';
import { AiDriver, BOT_ASSISTS, botPersona, hashSeed } from './ai';
import { Cinematic, type Entrant } from './cinematic';
import { TvCameras } from './tvCameras';
import type { GameAudio } from '../audio/audio';
import { SessionAudio, type OtherCar } from '../audio/sessionAudio';
import { LapDelta } from './lapDelta';
import { LapTrace } from './lapTrace';
import { account, uploadTrace } from '../net/account';
import { isLocalCode } from '../net/localRoom';
import { BestLapGhost, wakeStrength } from './ghost';
import { applySetup, vehicleSetup } from './carSetup';
import { PitLaneMonitor, type WallProbe } from './pitLane';
import { defaultPlan, serviceTime, type ServicePlan } from './pitService';
import { PitCrews, loadCrewModels, stopPose, stopTimeline, type CrewWork, type StopEvent } from './pitCrew';
import { PitMenu } from '../ui/pitMenu';
import { TimingScreen } from '../ui/timingScreen';
import { COMPOUNDS, compoundForWeather, compoundGrip } from '../physics/tyres';
import { RacingLineFx } from './racingLineFx';
import { trafficView, type TrafficCar } from './ai';
import { RearMirror } from './mirror';
import { GrassMask } from './grassMask';
import { TrackLimits, beyondLimitsNow } from './trackLimits';
import { CAR_LOD, CarVisual, cockpitGlass } from './carVisual';
import { renderTopLines, renderTopView } from './topView';
import { CockpitCamera } from './cockpit';
import { Environment, WindshieldFx } from './environment';
import { CrashFx } from './crashFx';
// the team radio is off for now (voices removed; tools/asset-pipeline/radio_voice.py renders them again):
// import { TeamRadio } from '../audio/radio';
import type { TeamRadio } from '../audio/radio';
import { DashDisplays } from './dashDisplay';
import { steeringLockDeg } from '../physics/steeringLock';
import type { RelativeRow } from '../ui/overlays';
import type { MapCar } from '../ui/circuitMap';
import type { Graphics } from './graphics';
import { Track } from './track';
import { Forest, type CardTree } from './forest';
import { RoadWear } from './roadWear';
import { buildCrowd } from './crowd';
import { WIND } from './vegetation';
import { prepareRacingLine } from './racingLinePrep';
import { GrassShells } from './grassShells';
import { GRASS_CARS, GrassBlades, type GrassFrame } from './grassBlades';
import { PerfOverlay } from './perf';
import { TrackEditor } from './trackEditor';
import { IS_DEV } from '../config';
import { t } from '../i18n';
import { rumble } from '../input/gamepad';

const FIXED_DT = 1 / PHYSICS_HZ;
/**
 * Rejoining after a reset, as the sims keep a car out of the way while it is not racing (iRacing's ghost driving,
 * the F1 games' ghosted rejoin): a car that reset to the track passes through every other car for at least minMs,
 * then until no car is within clearM of it (at most maxMs). Every client applies it to the cars it sees reset, so a
 * car arriving from behind drives through the one standing at the checkpoint, and two cars that reset at the same
 * place do not collide. Resets are also spread across the road and along it, onto a free spot.
 */
const REJOIN = { minMs: 3000, maxMs: 15000, clearM: 9 };
const STEPS_PER_SAMPLE = PHYSICS_HZ / STATE_HZ;
const MAX_FRAME_DT = 0.1;
/** AI cars leave the grid one at a time, this far apart (qualifying: no rolling start). 2.5 s kept the last of 11
 * bots waiting 27 s, which looked like bots that would not start. */
const BOT_RELEASE_MS = 1000;
/**
 * Contact rule: a car simulated elsewhere is a stand-in here with its real mass, driven every step to where the
 * prediction puts it (velocity towards that pose, PROXY_TAU_S). It used to be an immovable (kinematic) box: a hit
 * gave our car all of the closing speed and the other car none, and nobody else felt it. Now the solver shares a hit
 * by the masses, what the stand-in took is measured and sent to its owner (a 'bump'), who applies it unless its own
 * simulation saw the contact too (BUMP_DEDUPE_MS). DECISIONS.md, "Contact between cars".
 */
const PROXY_TAU_S = 0.06;
/** Farther than this from its pose (a reset, a lost packet burst) the stand-in jumps there, passing through cars
 * until it is clear of them: moved by the solver it would have been flung into whatever stood between. */
const PROXY_SNAP_M = 3;
/** Pull towards the pose at most this fast (m/s) on top of the car's own velocity. */
const PROXY_PULL_MS = 12;
/** A bump is sent once the impulse it carries reaches this (N·s: ~0.25 m/s on a GT3), at most every BUMP_SEND_MS. */
const BUMP_MIN = 300;
const BUMP_SEND_MS = 60;
/** A bump from a car this car was seen touching here this recently is the same contact: not applied twice. */
const BUMP_DEDUPE_MS = 500;
/** Every this many physics steps, cars under the road are put back on it (Vehicle.rescueBelowGround). */
const RESCUE_STEPS = 12;
const FCY_MS = RACE_CONTROL.fcyKmh / 3.6;
/** Maps whose pit lane gets our own surface (pitLane.buildSurface): Zandvoort's model draws it near-white. */
const PIT_SURFACE_MAPS = new Set(['zandvoort']);
/** What race control's penalties are for (the drive-through announcements). */
const PENALTY_TEXT: Record<PenaltyReason, string> = {
  'track-limits': 'track limits',
  reset: 'reset',
  shortcut: 'shortcut',
  'overtake-sc': 'overtaking under the safety car',
  'overtake-fcy': 'overtaking under the full-course yellow',
  'overtake-yellow': 'overtaking under yellow flags',
  'passed-sc': 'overtaking the safety car',
  'blue-flags': 'ignoring blue flags',
  'missed-stop': 'no mandatory stop',
  unserved: 'drive-through not served',
};

interface Remote {
  id: string;
  slot: number;
  entry: CarEntry;
  visual: CarVisual;
  buffer: RemoteCarBuffer;
  damage: DamageState;
  lastDamageVersion: number;
  /** Last known velocity (for engine pitch and Doppler). */
  vel: THREE.Vector3;
  /** Set on the host for bots: simulated here and streamed to everyone else. */
  bot?: LocalBot;
  /** Contact rule: its stand-in body (see PROXY_TAU_S), its collider, the velocity set before the last solver step. */
  body: RAPIER.RigidBody | null;
  collider: RAPIER.Collider | null;
  setV: THREE.Vector3;
  /** The stand-in jumped and passes through cars until clear of them. */
  ghosted: boolean;
  /** When it was last seen resetting to the track (performance.now(), 0: never): a rejoining car is a ghost. */
  rejoinAt: number;
  /** Impulse it took from a car simulated here, not yet sent (N·s, world; yaw N·m·s), from whom, last sent. */
  bump: THREE.Vector3;
  bumpYaw: number;
  bumpFrom: string;
  bumpSent: number;
}

interface LocalBot {
  vehicle: Vehicle;
  ai: AiDriver;
  prevPos: THREE.Vector3;
  currPos: THREE.Vector3;
  prevRot: THREE.Quaternion;
  currRot: THREE.Quaternion;
  pending: CarState[];
  pendingCount: number;
  seq: number;
  resetFlagSamples: number;
  /** When it last reset itself to the track (performance.now(), 0: never). */
  rejoinAt: number;
  limits: TrackLimits;
  hint: number;
  /** Seconds left before a pass manoeuvre is given up (traffic cleared). */
  /** Its own pit-lane monitor (enter / exit for the lap logic), the lap it makes its mandatory stop on, and the
   * service in progress (ends at, performance.now() ms; 0 = none) with its timeline (pitCrew.stopTimeline). */
  pit: PitLaneMonitor | null;
  stopLap: number;
  serviceEnd: number;
  servicePlan: ServicePlan | null;
  serviceStart: number;
  serviceEvents: StopEvent[] | null;
  fired: number;
  lift: number;
  /** Left the pit lane at (performance.now() ms): the standings take a moment to show the stop served. */
  exitAt: number;
  /** Told the server it is in the pit lane. */
  pitSent: boolean;
  /** Towed to its box after a crash: the crew starts once the tow is over (performance.now() ms; 0 = no tow). */
  towUntil: number;
  /** The damage version last sent to the others, and when. */
  damageSent: number;
  damageSentAt: number;
}

export interface SessionCallbacks {
  onCountdownText(text: string, sub: string): void;
  onPauseToggle(open: boolean): void;
  onResults(msg: Extract<ServerMsg, { t: 'results' }>): void;
  onFatal(message: string): void;
  /** The app's audio (null until the first user gesture, or when unavailable). */
  audio(): GameAudio | null;
}

let rapierReady: Promise<void> | null = null;
function initRapier(): Promise<void> {
  rapierReady ??= RAPIER.init();
  return rapierReady;
}

const _v1 = new THREE.Vector3();
const _v2 = new THREE.Vector3();
const _v3 = new THREE.Vector3();
const _q1 = new THREE.Quaternion();
const _camPos = new THREE.Vector3();
const _carVel = new THREE.Vector3();
const _lis = new THREE.Vector3();
const _right = new THREE.Vector3();

/** One race: loads everything for it, runs physics/render/network until the results arrive. */
export class RaceSession {
  readonly scene = new THREE.Scene();
  private world!: RAPIER.World;
  private events!: RAPIER.EventQueue;
  private track!: Track;
  private trackData!: TrackData;
  private env!: Environment;
  private shells: GrassShells | null = null;
  private blades: GrassBlades | null = null;
  private windshield = new WindshieldFx();
  /** Sparks and debris from crashes (mine and the cars simulated here). */
  private crashFx = new CrashFx();
  /** Live data on the cockpit's own screens (dash and wheel). */
  private dash: DashDisplays | null = null;
  private vehicle!: Vehicle;
  private myVisual!: CarVisual;
  private cockpit!: CockpitCamera;
  private remotes = new Map<number, Remote>();
  private kb: Keyboard;
  private smoother = new InputSmoother();
  private damage = new DamageState();
  private hud = new Hud();
  private perf: PerfOverlay | null = null;
  private editor: TrackEditor | null = null;
  private localTracker: RaceTracker | null = null;
  private names = new Map<string, string>();
  /** Drivers' car numbers (their profiles). */
  private numbers = new Map<string, number>();

  private carNumber(id: string): number | null {
    return this.numbers.get(id) ?? null;
  }
  private standings: Standing[] = [];
  private finishDeadline: number | null = null;

  private running = false;
  private disposed = false;
  private raf = 0;
  private lastFrame = 0;
  private acc = 0;
  private stepCount = 0;
  private startAt: number | null = null;
  private seq = 0;
  private sendBuf = new ArrayBuffer(CLIENT_HEADER + STATE_BYTES * 4);
  private pending: CarState[] = [makeCarState(), makeCarState()];
  private pendingCount = 0;
  private relayScratch: CarState[] = [makeCarState(), makeCarState(), makeCarState(), makeCarState()];
  private resetFlagSamples = 0;
  /** When I last reset to the track (performance.now(), 0: never): until clear I drive as a ghost (REJOIN). */
  private myRejoinAt = 0;
  /** The session for the solo career (career.ts): distance, laps, clean ones, bests, incident points. */
  private career = { km: 0, laps: 0, cleanLaps: 0, pbs: 0, incidents: 0, lapIncidents: 0 };

  /** An incident (iRacing's points: off track 1, a wall 2, contact or a reset 4). */
  private incident(points: number): void {
    this.career.incidents += points;
    this.career.lapIncidents += points;
  }

  /** What this session gave the career (read before the session is disposed). */
  careerStats(): { km: number; laps: number; cleanLaps: number; corners: number; incidents: number; personalBests: number } {
    const c = this.career;
    return { km: c.km, laps: c.laps, cleanLaps: c.cleanLaps, corners: c.laps * (this.trackData.turns ?? 12), incidents: c.incidents, personalBests: c.pbs };
  }
  private freezeUntil = 0;
  private lastResetAt = -1e9;
  private wrongWayTime = 0;
  private stuckTime = 0;
  private weather!: WeatherState;
  private weatherTimer = 0;
  private headlightsOn = false;
  private lastDamageSent = 0;
  private damageVersionSent = 0;
  private paused = false;

  // my race progress (from server events)
  private myLaps = 0;
  private lapTimes: number[] = [];
  private bestLap: number | null = null;
  private bestSectors: number[] = [];
  private sectorDelta: number | null = null;
  private sectorDeltaUntil = 0;
  private finishedMs: number | null = null;
  /** All four wheels beyond the limits (held): reported to the lap logic, which adds a time penalty. */
  private limits = new TrackLimits();
  private lapDelta: LapDelta | null = null;
  /** This lap's telemetry, and the last finished valid lap's (sent with a personal best set online). */
  private lapTrace: LapTrace | null = null;
  private lastTrace: string | null = null;
  private liveDelta: number | null = null;
  private trackerEvents: RaceEvent[] = [];
  private racingLine: RacingLineFx | null = null;
  /** Virtual rear-view mirror at the top of the screen (Settings → Camera). */
  private mirror: RearMirror | null = null;
  /** Air and track temperature and air density now (temperatures() in the shared weather code). */
  air: Temperatures = { airC: 20, trackC: 25, airDensity: 1.2 };
  private roadWear: RoadWear | null = null;
  private cinematic: Cinematic | null = null;
  private snd: SessionAudio | null = null;
  /** The race engineer and the spotter (audio/radio.ts). */
  private radio: TeamRadio | null = null;
  /** What the radio has already said about (so each change is called once). */
  private rs = {
    flag: '',
    pitDue: false,
    fuelLow: false,
    fuelCrit: false,
    tyresCold: false,
    rain: false,
    mins: new Set<number>(),
    spotL: false,
    spotR: false,
    aheadPit: '',
    behindPit: '',
    leader: '',
    lastPos: 0,
    startPos: 0,
    gapAhead: null as number | null,
    gapBehind: null as number | null,
    checked: false,
  };
  /** The spotter's view (updateRelative) and the nearest cars on the road, for the radio. */
  private spot = { left: false, right: false, aheadS: null as number | null, behindS: null as number | null };
  private pit: PitLaneMonitor | null = null;
  private pitMenu: PitMenu | null = null;
  /** Stopped in the pit box (menu open or service running): the car is held. */
  private pitHold = false;
  private service: { plan: ServicePlan; start: number; end: number; events: StopEvent[]; fired: number } | null = null;
  /** The crews at the boxes (one per entrant), which crew is whose, and what each is doing this frame. */
  private crews: PitCrews | null = null;
  private crewOf = new Map<string, number>();
  private crewCentre: THREE.Vector3[] = [];
  private crewWork: (CrewWork | null)[] = [];
  private crewPool: CrewWork[] = [];
  /** My car up on the air jacks (m), drawn above its physics pose. */
  private jackLift = 0;
  private flagged = false;
  private timing = new TimingScreen();
  private ghost = new BestLapGhost();
  private ghostVisual: CarVisual | null = null;
  private ghostLoading = false;
  private wakeCars: { pos: THREE.Vector3; vel: THREE.Vector3 }[] = [];
  private otherCars: OtherCar[] = [];
  private message = '';
  private messageUntil = 0;
  /** Race control's flags and course state (from the server). */
  private rc: RaceControlState = greenState(0);
  private greenUntil = 0;
  private scPath: SafetyCarPath | null = null;
  /** Where the safety car waits (the end of the pit lane, on the ground), found once. */
  private scPark: { x: number; y: number; z: number; yaw: number } | null = null;
  /** The safety car: its model, collision box (contact rule) and where it is now. */
  private sc: {
    visual: CarVisual;
    body: RAPIER.RigidBody | null;
    s: number;
    speed: number;
    /** World velocity on track (its body moves with it every physics step). */
    vel: THREE.Vector3;
    visible: boolean;
    /** Its body collides (on track, and placed where no car was). */
    solid: boolean;
  } | null = null;
  /** The bots this host simulates, by their body's collider (their hits on walls damage them). */
  private botByCollider = new Map<number, Remote>();
  /** Colliders of other cars (contact rule), for damage. */
  private carColliders = new Set<number>();
  /** Contact rule: when two cars were last seen touching in this world ("victim|other" → performance.now()). */
  private lastContact = new Map<string, number>();
  /** Contact rule: when each car simulated here was last touched by another (performance.now()), for FLAG_HIT. */
  private hitAt = new Map<string, number>();
  /** Fuel burnt per lap: an estimate until a lap has been measured. */
  private fuelPerLap = 0;
  private fuelAtLap: number | null = null;
  private readonly contact: boolean;

  // interpolation of my car between physics steps
  private prevPos = new THREE.Vector3();
  private currPos = new THREE.Vector3();
  private prevRot = new THREE.Quaternion();
  private currRot = new THREE.Quaternion();
  private offs: (() => void)[] = [];
  private loc = { s: 0, dot: 1, index: 0, lateral: 0 };
  /** Materials that get the reflection environment (cars always, track on High/Ultra). */
  private envMats: THREE.MeshStandardMaterial[] = [];

  constructor(
    private readonly gfx: Graphics,
    private readonly conn: Connection,
    public race: RaceSetup,
    private room: RoomSnapshot,
    readonly me: string,
    private readonly cars: CarsFile,
    private readonly cb: SessionCallbacks,
    /** Watching: no car of our own (a parked, hidden stand-in), a chase camera on any racer. */
    readonly spectator = false,
  ) {
    this.kb = new Keyboard(settings.bindings);
    // dev only: force the visual weather from a fixed seed (localStorage 'apexghost.devWeatherSeed') for A/B tests
    if (IS_DEV) {
      try {
        const forced = localStorage.getItem('apexghost.devWeatherSeed');
        if (forced) this.race = { ...race, weather: planWeather(Number(forced)) };
      } catch {
        /* ignore */
      }
    }
    for (const p of room.players) {
      this.names.set(p.id, p.nick);
      this.hud.setDriver(p.id, p.country ?? null, p.num ?? null);
      if (p.num) this.numbers.set(p.id, p.num);
    }
    this.contact = !!this.race.rules?.contact && !spectator;
  }

  /* ------------------------------------------------------------ loading --- */

  async load(progress: Progress): Promise<void> {
    progress(0, 1, t('Starting physics'));
    CAR_LOD.scale = this.gfx.quality.carLodScale;
    await initRapier();
    this.trackData = await loadTrackFile(this.race.trackId);
    // the racing line is optimised in a worker meanwhile (seconds on a phone)
    const linePrep = prepareRacingLine(this.trackData);
    const entries = new Map(this.cars.cars.map((c) => [c.id, c]));
    const racers = this.race.grid.map((id) => ({ id, player: this.room.players.find((p) => p.id === id) }));
    const myCarId = this.spectator
      ? (racers.map((r) => r.player?.carId).find((c) => c && entries.has(c)) ?? this.cars.cars[0]?.id)
      : this.room.players.find((p) => p.id === this.me)?.carId;
    const myEntry = myCarId ? entries.get(myCarId) : undefined;
    if (!myEntry) throw new Error(t('Your car is not available.'));

    // byte budget for the progress bar
    const remoteEntries = racers
      .filter((r) => r.id !== this.me && r.player?.carId && entries.has(r.player.carId))
      .map((r) => ({ id: r.id, entry: entries.get(r.player?.carId as string) as CarEntry }));
    // the cartoon circuits are built here, nothing to download (cartoonPlan.ts)
    const trackBytes = CARTOON_TRACKS ? 0 : 22_000_000;
    const total = trackBytes + myEntry.bytes + remoteEntries.reduce((s, r) => s + r.entry.bytes * REMOTE_LIGHT_SHARE, 0);
    let loaded = 0;
    // downloads after the first step (the forest) keep that step's name on screen
    let stepLabel = t('Loading track and cars');
    const onBytes = (n: number) => {
      loaded += n;
      progress(Math.min(loaded, total), total, stepLabel);
    };

    // with the detailed cockpit model, also the normal LOD0: it is what the outside cameras show (half the triangles)
    const withCockpit = this.gfx.quality.cockpitDetail && !!myEntry.cockpit;
    const td = this.trackData;
    const [trackRes, myModel, myOutside, ...remoteModels] = await Promise.all([
      // the cartoon build is main-thread work (0.3-1.5 s): it starts once the car downloads are on their way
      CARTOON_TRACKS ? new Promise<ReturnType<typeof buildCartoonTrack>>((ok) => setTimeout(() => ok(buildCartoonTrack(td)), 0)) : Track.load(td, onBytes),
      loadCarModel(myEntry, onBytes, 1, this.gfx.quality.cockpitDetail),
      withCockpit ? loadCarModel(myEntry, onBytes, 1, false) : Promise.resolve(null),
      // other cars: their lightest level now (~0.5 MB each instead of ~2.3), the others after loading
      // (streamRemoteDetail): with 7 AI cars in the lobby the light levels alone were 16 MB of a race's download
      ...remoteEntries.map((r) => loadCarModel(r.entry, onBytes, 3, false, 2)),
    ]);
    // the rest runs on the main thread in long steps (seconds on a phone): name each one and let the loading screen
    // repaint before it, so the player sees it moving on
    const step = async (label: string) => {
      stepLabel = label;
      progress(total, total, label);
      await nextPaint();
    };
    await step(t('Building the world'));
    this.track = trackRes.track;
    this.track.crispKerbs(this.gfx.renderer);
    this.scene.add(this.track.root);
    await step(t('Planting the forest'));
    // the scattered forest, and the map's own trackside trees (flat cards) replanted as the same 3D trees (the
    // cartoon circuits plant their own low-poly trees)
    const forest = CARTOON_TRACKS
      ? null
      : await Forest.load(this.trackData.forest, offTheRoad(this.trackData, this.track.extractCardTrees()), this.gfx.renderer, onBytes, this.gfx.quality);
    if (forest) this.track.setForest(forest);

    await step(t('Building the circuit physics'));
    this.world = new RAPIER.World({ x: 0, y: -9.81, z: 0 });
    this.world.timestep = FIXED_DT;
    this.events = new RAPIER.EventQueue(true);
    this.track.buildColliders(RAPIER, this.world, trackRes.collision, this.trackData);
    // ray casts only see colliders once the query structure is built: placing the cars on the ground needs it
    this.world.updateSceneQueries();
    this.track.buildSmoothSurfaces(this.world, this.trackData);
    // blades on the verges near the racing line, kept off the ground under grandstands and buildings; spectators on
    // the stands (the realistic maps only: the cartoon circuits are flat-coloured and bring their own crowd)
    if (!CARTOON_TRACKS) {
      const grassMask = GrassMask.build(this.track.chunks, this.trackData, this.track.groundMaterials);
      grassMask.publish();
      this.shells = GrassShells.build(this.track.root, this.track.lawnMaterials, this.trackData, grassMask);
      if (this.shells) this.scene.add(this.shells.root);
      const q = this.gfx.quality;
      if (q.grassBladeRadius > 0) {
        this.blades = GrassBlades.build(
          this.trackData,
          this.track.groundQuery(this.world),
          { blades: q.grassBlades, perM2: q.grassDensity, band: q.grassBand },
          grassMask,
        );
        if (this.blades) this.scene.add(this.blades.mesh);
      }
      const crowd = buildCrowd(this.track.root, this.trackData, this.gfx.quality.crowd);
      if (crowd) this.scene.add(crowd);
    }

    // weather & environment
    await step(t('Setting up sky and weather'));
    this.weather = weatherAt(this.race.weather, 0);
    this.env = new Environment(this.scene, this.race.weather, this.gfx.quality, this.gfx.renderer);
    this.track.applyQuality(this.gfx.quality);

    // my car
    await step(t('Placing the cars on the grid'));
    const slot = this.race.slots[this.me] ?? 0;
    const grid = this.trackData.grid[slot] ?? this.trackData.grid[0];
    // the setup chosen in the lobby (wing, brake balance) changes the car's specs for the physics
    const tuned = applySetup(myEntry, settings.carSetup);
    this.vehicle = new Vehicle(RAPIER, this.world, tuned, this.track.groundQuery(this.world), { ...settings.assists }, this.damage);
    // pressures, ride height on the springs, dampers
    this.vehicle.applySetup(vehicleSetup(settings.carSetup));
    if (this.contact) this.vehicle.setContact(true);
    this.track.excludeBody = this.vehicle.body;
    this.vehicle.drivetrain.manual = settings.manualGearbox;
    this.vehicle.place(grid.p[0], grid.p[1], grid.p[2], grid.yaw);
    this.vehicle.frozen = true;
    // no tyre warmers: the tyres leave the pits a little above air temperature
    this.air = temperatures(this.race.weather, this.weather, this.trackData.map);
    this.vehicle.setAir(this.air.airC, this.air.trackC, this.air.airDensity);
    this.vehicle.fitTyres(COMPOUNDS[settings.carSetup.tyre] ?? COMPOUNDS[compoundForWeather(this.weather.wetness)], this.vehicle.ambientC + 12);
    this.fuelPerLap = (this.trackData.length / 1000) * FUEL.perKm;
    if (this.race.rules?.fuel) this.vehicle.setFuel(settings.carSetup.fuelL);
    this.myVisual = new CarVisual(myEntry, myModel, true, myOutside?.lods[0]);
    WHEEL.carLockDeg = steeringLockDeg(myEntry.id);
    if (!this.spectator) this.dash = new DashDisplays(this.myVisual.object);
    if (this.gfx.quality.ownHeadlightSpots) this.myVisual.addHeadlights(this.gfx.quality.ownHeadlightShadows);
    else this.myVisual.simplifyForCockpit();
    this.scene.add(this.myVisual.object);
    this.scene.add(this.crashFx.object);
    if (this.spectator) {
      this.myVisual.object.visible = false;
      this.specTarget = this.race.grid[0] ?? '';
      this.hud.el.classList.add('spectating');
      window.addEventListener('keydown', this.onSpectatorKey);
    }
    this.cockpit = new CockpitCamera(myEntry, this.myVisual.object, settings.fov);
    this.cockpit.autoSeat(this.myVisual.object);
    if (!this.spectator) {
      this.mirror = new RearMirror(this.myVisual.object, myEntry.dims);
      this.mirror.every = this.gfx.quality.mirrorEvery;
    }
    this.cockpit.camera.add(this.windshield.mesh, this.windshield.crack);
    this.snapshotPose();
    this.prevPos.copy(this.currPos);
    this.prevRot.copy(this.currRot);
    this.applyPose(1);

    // remote cars
    remoteEntries.forEach((r, i) => {
      const model = remoteModels[i];
      const visual = new CarVisual(r.entry, model, false);
      const rslot = this.race.slots[r.id];
      const g = this.trackData.grid[rslot] ?? this.trackData.grid[0];
      visual.object.position.set(g.p[0], g.p[1], g.p[2]);
      visual.object.rotation.set(0, g.yaw, 0);
      this.scene.add(visual.object);
      this.remotes.set(rslot, {
        id: r.id,
        slot: rslot,
        entry: r.entry,
        visual,
        buffer: new RemoteCarBuffer(),
        damage: new DamageState(),
        lastDamageVersion: 0,
        vel: new THREE.Vector3(),
        body: null,
        collider: null,
        setV: new THREE.Vector3(),
        ghosted: false,
        rejoinAt: 0,
        bump: new THREE.Vector3(),
        bumpYaw: 0,
        bumpFrom: '',
        bumpSent: 0,
      });
    });
    await step(t('Bringing out the other drivers'));
    await linePrep;
    this.createLocalBots(entries);
    // contact rule: a collision box for every car not simulated here (the bots I simulate are real vehicles)
    if (this.contact)
      for (const r of this.remotes.values())
        if (!r.bot) {
          r.body = this.world.createRigidBody(
            RAPIER.RigidBodyDesc.dynamic()
              .setGravityScale(0)
              .setCanSleep(false)
              .lockRotations()
              .setAdditionalMass(r.entry.specs.massKg)
              .setTranslation(r.visual.object.position.x, r.visual.object.position.y, r.visual.object.position.z),
          );
          r.collider = this.carBox(r.entry, r.body);
        }
    if (this.race.rules?.raceControl && this.race.kind === 'race') {
      this.scPath = safetyCarPath(this.trackData);
      void this.loadSafetyCar();
    }
    // ray casts only see colliders after the query structure is built (normally by the first step)
    this.world.updateSceneQueries();
    await step(t('Drawing the racing line'));
    this.racingLine = new RacingLineFx(this.trackData, tuned.specs, this.track.groundQuery(this.world), this.air.airDensity);
    this.roadWear = new RoadWear(this.trackData, tuned.specs, this.track.groundQuery(this.world), this.air.airDensity);
    this.scene.add(this.roadWear.object);
    this.racingLine.setMode(this.spectator ? 'off' : settings.racingLine);
    this.scene.add(this.racingLine.object);
    if (this.trackData.pitLane) {
      this.pit = new PitLaneMonitor(this.trackData);
      this.pit.measureBoxes(this.wallProbe);
      // painted on the *visible* road: the collision under painted layers is flattened a few cm lower, so markings
      // placed on it disappeared under the asphalt
      // ray casts against the whole road (hundreds of thousands of triangles, no spatial index) took seconds on a
      // phone: copy once only the road triangles within ~40 m of the pit lane into one small mesh
      const near = new Set<number>();
      const CELL = 8;
      const key = (x: number, z: number) => Math.floor(x / CELL) * 65536 + Math.floor(z / CELL);
      for (const p of this.trackData.pitLane.points)
        for (let dx = -5; dx <= 5; dx++) for (let dz = -5; dz <= 5; dz++) near.add(key(p[0] + dx * CELL, p[2] + dz * CELL));
      const pitBox = new THREE.Box3();
      for (const p of this.trackData.pitLane.points) pitBox.expandByPoint(new THREE.Vector3(p[0], p[1], p[2]));
      pitBox.expandByScalar(45);
      const tris: number[] = [];
      const v = [new THREE.Vector3(), new THREE.Vector3(), new THREE.Vector3()];
      const box = new THREE.Box3();
      this.track.root.updateMatrixWorld(true);
      this.track.root.traverse((o) => {
        const m = o as THREE.Mesh;
        const mat = m.isMesh ? ([m.material].flat()[0] as THREE.Material) : null;
        if (!mat || !/^(asph|pits|conc_|pavement|tiles|lines|box_decal)/i.test(mat.name)) return;
        m.geometry.computeBoundingBox();
        if (
          !box
            .copy(m.geometry.boundingBox as THREE.Box3)
            .applyMatrix4(m.matrixWorld)
            .intersectsBox(pitBox)
        )
          return;
        const pos = m.geometry.getAttribute('position');
        const idx = m.geometry.getIndex();
        const e = m.matrixWorld.elements;
        const count = idx ? idx.count : pos.count;
        for (let i = 0; i < count; i += 3) {
          // the first corner decides (cheap); only nearby triangles are transformed in full
          const a0 = idx ? idx.getX(i) : i;
          const x = pos.getX(a0);
          const y = pos.getY(a0);
          const z = pos.getZ(a0);
          if (!near.has(key(e[0] * x + e[4] * y + e[8] * z + e[12], e[2] * x + e[6] * y + e[10] * z + e[14]))) continue;
          for (let k = 0; k < 3; k++) v[k].fromBufferAttribute(pos, idx ? idx.getX(i + k) : i + k).applyMatrix4(m.matrixWorld);
          for (const p of v) tris.push(p.x, p.y, p.z);
        }
      });
      // a 2 m grid of those triangles: a height lookup is a point-in-triangle test on a handful of them
      const G = 2;
      const gkey = (x: number, z: number) => Math.floor(x / G) * 65536 + Math.floor(z / G);
      const grid = new Map<number, number[]>();
      for (let t = 0; t < tris.length; t += 9) {
        const x0 = Math.min(tris[t], tris[t + 3], tris[t + 6]);
        const x1 = Math.max(tris[t], tris[t + 3], tris[t + 6]);
        const z0 = Math.min(tris[t + 2], tris[t + 5], tris[t + 8]);
        const z1 = Math.max(tris[t + 2], tris[t + 5], tris[t + 8]);
        for (let gx = Math.floor(x0 / G); gx <= Math.floor(x1 / G); gx++)
          for (let gz = Math.floor(z0 / G); gz <= Math.floor(z1 / G); gz++) {
            const k = gx * 65536 + gz;
            const l = grid.get(k);
            if (l) l.push(t);
            else grid.set(k, [t]);
          }
      }
      const roadHeight = (x: number, z: number, top: number): number | null => {
        let best: number | null = null;
        for (const t of grid.get(gkey(x, z)) ?? []) {
          const [ax, ay, az, bx, by, bz, cx, cy, cz] = tris.slice(t, t + 9);
          const d = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz);
          if (Math.abs(d) < 1e-9) continue;
          const u = ((bz - cz) * (x - cx) + (cx - bx) * (z - cz)) / d;
          const w = ((cz - az) * (x - cx) + (ax - cx) * (z - cz)) / d;
          if (u < -1e-4 || w < -1e-4 || u + w > 1 + 1e-4) continue;
          const y = u * ay + w * by + (1 - u - w) * cy;
          // the highest surface below the probe (a bridge over the pit lane would be above it)
          if (y <= top && y >= top - 6 && (best === null || y > best)) best = y;
        }
        return best;
      };
      const gq = this.track.groundQuery(this.world);
      const hit = { dist: 0, px: 0, py: 0, pz: 0, nx: 0, ny: 1, nz: 0, surface: 'asphalt' as const };
      const paintGround = (x: number, z: number, y: number) => {
        const h = roadHeight(x, z, y + 2.5);
        if (h !== null) return h;
        return gq.cast(x, y + 2.5, z, 0, -1, 0, 6, hit) ? hit.py : y;
      };
      if (!CARTOON_TRACKS && PIT_SURFACE_MAPS.has(this.trackData.map ?? '')) this.scene.add(this.pit.buildSurface(paintGround, this.wallProbe));
      this.scene.add(this.pit.buildMarkings(paintGround, this.spectator ? null : { slot: this.race.slots[this.me] ?? 0, name: this.names.get(this.me) ?? '' }));
      // a crew in front of every entrant's garage, in the car's colour
      const lane = this.trackData.pitLane;
      const boxes = this.pit.boxes();
      const crewBoxes: { centre: THREE.Vector3; along: THREE.Vector3; away: THREE.Vector3; colour: string }[] = [];
      for (const id of this.race.grid) {
        const pl = this.room.players.find((x) => x.id === id);
        const e = pl?.carId ? entries.get(pl.carId) : undefined;
        if (!e || !boxes.length) continue;
        const [a, b] = boxes[this.pit.boxOf(this.race.slots[id] ?? 0)];
        const i = Math.round((a + b) / 2);
        const pts = lane.points;
        const [ax, az] = this.pit.awayAt(i);
        const sh = this.pit.shiftAt(i);
        const q0 = pts[Math.max(0, i - 1)];
        const q1 = pts[Math.min(pts.length - 1, i + 1)];
        const x = pts[i][0] + ax * sh;
        const z = pts[i][2] + az * sh;
        this.crewOf.set(id, crewBoxes.length);
        const centre = new THREE.Vector3(x, paintGround(x, z, pts[i][1]), z);
        this.crewCentre.push(centre);
        this.crewPool.push({ car: null, u: 0, events: null });
        crewBoxes.push({ centre, along: new THREE.Vector3(q1[0] - q0[0], 0, q1[2] - q0[2]).normalize(), away: new THREE.Vector3(ax, 0, az), colour: e.color });
      }
      if (crewBoxes.length) {
        const crews = (this.crews = new PitCrews(crewBoxes));
        this.scene.add(crews.object);
        // the user's mechanic, trolley and engineers, when they have loaded (simple figures until then)
        void loadCrewModels().then((m) => !this.disposed && crews.setModels(m));
      }
    }

    this.localTracker = this.makeTracker(0);

    await step(t('Preparing the TV intro'));
    this.buildCinematic(entries);
    this.hud.setTrack(this.trackData);
    if (!this.spectator) {
      this.hud.setCar(myEntry, renderTopView(this.gfx.renderer, this.myVisual.object));
      this.hud.setDamageCar(myEntry, renderTopLines(this.gfx.renderer, this.myVisual.object));
    }
    this.hud.raceLaps = this.race.kind === 'race' ? this.raceLaps : 0;
    this.hud.gridOrder = [...this.race.grid];
    this.hud.colors.set(this.me, myEntry.color);
    for (const r of this.remotes.values()) this.hud.colors.set(r.id, r.entry.color);
    this.hud.timedRace = this.race.kind === 'race' && !!this.race.raceMs;
    this.hud.el.append(this.timing.el);
    this.gfx.setScene(this.scene, this.spectator ? this.cockpit.camera : this.driveCamera());
    this.gfx.resize();
    this.env.update(0, this.weather, this.cockpit.camera, this.currPos, _carVel.set(0, 0, 0), this.gfx.renderer);
    this.env.updateEnvMap(this.gfx.renderer, this.weather.hour, true);
    this.collectEnvMaterials();
    this.applyWeather();

    await step(t('Compiling shaders'));
    await this.warmUp();
    if (IS_DEV || settings.showPerf) this.perf = new PerfOverlay();
    if (IS_DEV) this.editor = new TrackEditor(this.scene, this.trackData, trackRes.collision);

    this.offs.push(
      this.conn.on((m) => this.onMessage(m)),
      this.conn.onBinary((b) => this.onBinary(b)),
    );
    document.addEventListener('visibilitychange', this.onVisibility);
  }

  private buildCinematic(entries: Map<string, CarEntry>): void {
    const entrants: Entrant[] = [];
    for (const id of this.race.grid) {
      const p = this.room.players.find((x) => x.id === id);
      const e = p?.carId ? entries.get(p.carId) : undefined;
      if (!p || !e) continue;
      entrants.push({ slot: this.race.slots[id] ?? 0, nick: p.nick, carName: e.name, color: e.color, me: id === this.me, bot: !!p.bot });
    }
    const w0 = this.weather;
    const hh = Math.floor(w0.hour);
    const mm = Math.floor((w0.hour - hh) * 60);
    this.cinematic = new Cinematic(this.trackData, entrants, {
      trackName: this.trackData.name,
      facts: [
        `${(this.trackData.length / 1000).toFixed(3)} km`,
        ...(this.trackData.turns ? [t('{n} turns', { n: this.trackData.turns })] : []),
        `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}`,
        t(WEATHER_LABEL[this.race.weather.kind]),
        w0.wetness > 0.3 ? t('Wet track') : w0.wetness > 0.05 ? t('Damp track') : t('Dry track'),
        t('{n} drivers', { n: entrants.length }),
      ],
      format:
        this.race.kind === 'race'
          ? this.race.raceMs
            ? t('Race · {min} minutes + 1 lap · grid from qualifying', { min: Math.round(this.race.raceMs / 60000) })
            : t('Race · {n} laps · grid from qualifying', { n: this.race.laps })
          : this.race.kind === 'practice'
            ? t('{min}-minute free practice · learn the track, try your setup', { min: Math.round(this.race.sessionMs / 60000) })
            : t('{min}-minute qualifying · best valid lap wins · pit lane open', { min: Math.round(this.race.sessionMs / 60000) }),
    });
  }

  get cinematicElement(): HTMLElement | null {
    return this.cinematic?.el ?? null;
  }

  private onKeySkip = (e: KeyboardEvent): void => {
    if ((e.code === 'Enter' || e.code === 'Space' || e.code === 'Escape') && this.cinematic?.active) {
      e.preventDefault();
      e.stopImmediatePropagation();
      this.cinematic.skip();
    }
  };

  /** The host simulates every bot: a Vehicle + AiDriver in this physics world (bots never collide with cars). */
  private createLocalBots(entries: Map<string, CarEntry>): void {
    if (!this.room.players.find((p) => p.id === this.me)?.host) return;
    for (const r of this.remotes.values()) {
      const p = this.room.players.find((x) => x.id === r.id);
      if (!p?.bot || !p.carId) continue;
      const entry = entries.get(p.carId);
      if (!entry) continue;
      const g = this.trackData.grid[r.slot] ?? this.trackData.grid[0];
      const vehicle = new Vehicle(RAPIER, this.world, entry, this.track.groundQuery(this.world), { ...BOT_ASSISTS }, r.damage);
      vehicle.place(g.p[0], g.p[1], g.p[2], g.yaw);
      vehicle.frozen = true;
      vehicle.setAir(this.air.airC, this.air.trackC, this.air.airDensity);
      vehicle.fitTyres(COMPOUNDS[compoundForWeather(this.weather.wetness)], vehicle.ambientC + 12);
      if (this.contact) {
        vehicle.setContact(true);
        this.carColliders.add(vehicle.collider.handle);
      }
      // fuel for the race and a little more (they refuel at a stop if a tank is not enough), 40 l for qualifying
      const perLap = (this.trackData.length / 1000) * FUEL.perKm;
      if (this.race.rules?.fuel) vehicle.setFuel(this.race.kind === 'race' ? Math.min(FUEL.tankL, this.raceLaps * perLap * 1.05 + 2) : 40);
      const pit = this.trackData.pitLane ? new PitLaneMonitor(this.trackData) : null;
      const win = pitWindowLaps(this.raceLaps);
      // each bot is its own driver (botPersona, seeded by its id: the same driver every session): its line, braking,
      // throttle, racecraft, consistency and wet skill. The host's bot level (race rules) sets the pace, each bot
      // somewhere in a 5 % spread under it (95.5–101 %): the field strings out, some are clearly slower than others
      const seed = hashSeed(r.id);
      const persona = botPersona(seed);
      const skill = ((this.race.rules?.botLevel ?? DEFAULT_BOT_LEVEL) / 100) * (0.955 + 0.055 * persona.pace);
      const lane = (((r.slot * 7) % 5) - 2) * 0.45;
      const t = vehicle.body.translation();
      const q = vehicle.body.rotation();
      const pos = new THREE.Vector3(t.x, t.y, t.z);
      const rot = new THREE.Quaternion(q.x, q.y, q.z, q.w);
      r.bot = {
        vehicle,
        ai: new AiDriver(this.trackData, vehicle, skill, lane, persona, seed),
        prevPos: pos.clone(),
        currPos: pos,
        prevRot: rot.clone(),
        currRot: rot,
        pending: [makeCarState(), makeCarState()],
        pendingCount: 0,
        seq: 0,
        resetFlagSamples: 0,
        rejoinAt: 0,
        limits: new TrackLimits(),
        hint: -1,
        pit,
        // spread over the window so they don't all stop on the same lap
        stopLap: win.open + (r.slot % (win.close - win.open + 1)),
        serviceEnd: 0,
        servicePlan: null,
        serviceStart: 0,
        serviceEvents: null,
        fired: 0,
        lift: 0,
        exitAt: 0,
        pitSent: false,
        towUntil: 0,
        damageSent: 0,
        damageSentAt: 0,
      };
      this.botByCollider.set(vehicle.collider.handle, r);
      if (pit) {
        pit.measureBoxes(this.wallProbe);
        const [a, b] = pit.boxes()[pit.boxOf(r.slot)];
        r.bot.ai.pitBox = Math.round((a + b) / 2);
        r.bot.ai.pitBoxShift = pit.shiftAt(r.bot.ai.pitBox);
      }
    }
  }

  /** Distance to the circuit's walls (collision), horizontally from 0.8 m above (x, y, z): where the garages are. */
  private wallRay: RAPIER.Ray | null = null;
  private wallProbe: WallProbe = (x, y, z, dx, dz, max) => {
    const ray = (this.wallRay ??= new RAPIER.Ray({ x: 0, y: 0, z: 0 }, { x: 1, y: 0, z: 0 }));
    ray.origin = { x, y: y + 0.8, z };
    ray.dir = { x: dx, y: 0, z: dz };
    const h = this.world.castRay(ray, max, true, undefined, (0xffff << 16) | 0x0004);
    return h ? h.timeOfImpact : null;
  };

  /** The collision box of a car simulated elsewhere (the same box as a Vehicle's), on `body`. */
  private carBox(entry: CarEntry, body: RAPIER.RigidBody): RAPIER.Collider {
    const H = Math.min(entry.dims.height, 1.3);
    const hy = Math.max(0.22, (H * 0.8 - 0.3) / 2);
    const zMid = (entry.wheels.FL.position[2] + entry.wheels.RL.position[2]) / 2;
    const c = this.world.createCollider(
      RAPIER.ColliderDesc.cuboid(entry.dims.width * 0.44, hy, entry.dims.length * 0.46)
        .setTranslation(0, 0.3 + hy, zMid)
        .setDensity(0)
        .setFriction(0.35)
        .setRestitution(0.05)
        .setCollisionGroups(PROXY_GROUPS),
      body,
    );
    this.carColliders.add(c.handle);
    return c;
  }

  /** The safety car's model (race control, race only): loaded after the session, shown when it is deployed. */
  private async loadSafetyCar(): Promise<void> {
    const entry = this.cars.cars.find((c) => c.role === 'safety');
    if (!entry) return;
    try {
      const model = await loadCarModel(entry, () => {}, 3, false, 1);
      if (this.disposed) return;
      const visual = new CarVisual(entry, model, false);
      visual.object.visible = false;
      this.scene.add(visual.object);
      this.uploadTextures(visual.object);
      await this.gfx.renderer.compileAsync(visual.object, this.cockpit.camera, this.scene);
      const body = this.contact ? this.world.createRigidBody(RAPIER.RigidBodyDesc.kinematicPositionBased()) : null;
      if (body) this.carBox(entry, body);
      body?.setEnabled(false); // solid only on track (moveKinematics)
      this.sc = { visual, body, s: 0, speed: 0, vel: new THREE.Vector3(), visible: false, solid: false };
    } catch (e) {
      console.warn('[assets] safety car not loaded', e);
    }
  }

  /** Compile every shader and upload every texture now, so nothing hitches during the race. */
  private async warmUp(): Promise<void> {
    const r = this.gfx.renderer;
    const restore: { o: THREE.Object3D; v: boolean; f: boolean }[] = [];
    this.track.showAll();
    this.scene.traverse((o) => {
      restore.push({ o, v: o.visible, f: o.frustumCulled });
      o.visible = true;
      o.frustumCulled = false;
      if (o instanceof THREE.LOD) for (const l of o.levels) l.object.visible = true;
    });
    this.windshield.mesh.visible = true;
    this.windshield.crack.visible = true;
    for (const rm of this.remotes.values()) rm.visual.updateSmoke(0.5, 1, this.scene);
    this.myVisual.updateSmoke(0.5, 1, this.scene);
    this.uploadTextures(this.scene);
    await r.compileAsync(this.scene, this.cockpit.camera);
    this.gfx.render();
    for (const { o, v, f } of restore) {
      o.visible = v;
      o.frustumCulled = f;
    }
    this.myVisual.updateSmoke(0, 0, this.scene);
    for (const rm of this.remotes.values()) rm.visual.updateSmoke(0, 0, this.scene);
    this.windshield.mesh.visible = false;
    this.windshield.crack.visible = false;
  }

  /** Upload every texture under `root` now (not on first sight during the race). */
  private uploadTextures(root: THREE.Object3D): void {
    const r = this.gfx.renderer;
    const textures = new Set<THREE.Texture>();
    root.traverse((o) => {
      const m = (o as THREE.Mesh).material;
      if (!m) return;
      for (const mat of Array.isArray(m) ? m : [m]) {
        for (const v of Object.values(mat)) if (v instanceof THREE.Texture) textures.add(v);
      }
    });
    // anisotropic filtering keeps grazing surfaces (road ahead, hood from the cockpit) on sharp mips;
    // without it small atlas islands bleed their padding colour
    const aniso = Math.min(this.gfx.quality.anisotropy, r.capabilities.getMaxAnisotropy());
    for (const t of textures) {
      if (t.anisotropy !== aniso) {
        t.anisotropy = aniso;
        t.needsUpdate = true;
      }
      r.initTexture(t);
    }
  }

  /**
   * Other cars' more detailed models after loading, while the intro and the countdown play: first every car's
   * middle level (LOD1, from 30 m), then, when the quality wants it, the full-detail one (LOD0, close up); one car
   * at a time, the nearest on the grid first. Loading them up front kept everyone waiting (several players on home
   * connections went past the server's 45 s); a car whose model fails just stays on its lighter level.
   */
  private async streamRemoteDetail(): Promise<void> {
    const mySlot = this.race.slots[this.me] ?? 0;
    const order = [...this.remotes.values()].sort((a, b) => Math.abs(a.slot - mySlot) - Math.abs(b.slot - mySlot));
    for (const level of this.gfx.quality.remoteDetail ? [1, 0] : [1])
      for (const r of order) {
        if (!this.running) return;
        try {
          const model = await loadCarModel(r.entry, () => {}, level + 1, false, level);
          if (!this.running) return;
          await r.visual.addDetailLevel(
            model.lods[0],
            async (obj) => {
              this.uploadTextures(obj);
              await this.gfx.renderer.compileAsync(obj, this.cockpit.camera, this.scene);
            },
            level,
          );
        } catch (e) {
          console.warn(`[assets] level ${level} of ${r.entry.id} not loaded`, e);
        }
      }
  }

  /* ------------------------------------------------------------ control --- */

  start(): void {
    this.conn.sendJson({ t: 'loaded', raceId: this.race.raceId });
    this.running = true;
    this.lastFrame = performance.now();
    if (this.cinematic) {
      this.gfx.setCamera(this.cinematic.camera);
      this.hud.el.style.visibility = 'hidden';
      window.addEventListener('keydown', this.onKeySkip, true);
    }
    this.raf = requestAnimationFrame(this.frame);
    void this.streamRemoteDetail();
  }

  setStartAt(t: number): void {
    this.startAt = t;
    if (this.localTracker) this.localTracker = this.makeTracker(t);
  }

  updateRoom(room: RoomSnapshot): void {
    this.room = room;
    for (const p of room.players) {
      this.names.set(p.id, p.nick);
      this.hud.setDriver(p.id, p.country ?? null, p.num ?? null);
      if (p.num) this.numbers.set(p.id, p.num);
    }
    // hide cars of players who left the room
    for (const r of this.remotes.values()) if (!room.players.some((p) => p.id === r.id)) r.visual.object.visible = false;
  }

  /** Local mirror of the server's gate logic: my car, plus the bots when I simulate them. */
  private makeTracker(startMs: number): RaceTracker {
    const tr = new RaceTracker(
      this.trackData,
      startMs,
      this.race.kind === 'race'
        ? this.race.raceMs
          ? { raceMs: this.race.raceMs, pitWindow: !!this.race.rules?.pitWindow }
          : { raceLaps: this.race.laps, pitWindow: !!this.race.rules?.pitWindow }
        : { sessionMs: this.race.sessionMs },
    );
    tr.addPlayer(this.me);
    for (const r of this.remotes.values()) if (r.bot) tr.addPlayer(r.id);
    return tr;
  }

  togglePause(open?: boolean): void {
    this.paused = open ?? !this.paused;
    this.cb.onPauseToggle(this.paused);
  }

  applySettings(): void {
    this.kb.setBindings(settings.bindings);
    this.vehicle.assists = { ...settings.assists };
    this.vehicle.drivetrain.manual = settings.manualGearbox;
    this.cockpit.setFov(settings.fov);
    this.cockpit.applySeat();
    this.racingLine?.setMode(this.spectator ? 'off' : settings.racingLine);
    this.gfx.applyQuality();
    if (this.mirror) this.mirror.every = this.gfx.quality.mirrorEvery;
    this.env.setQuality(this.gfx.quality);
    this.track.applyQuality(this.gfx.quality);
    if (!this.gfx.quality.envOnTrack) for (const m of this.track.materials()) m.envMap = null;
    this.collectEnvMaterials();
    this.applyEnv();
    if (settings.showPerf && !this.perf) this.perf = new PerfOverlay();
    if (!settings.showPerf && this.perf && !IS_DEV) {
      this.perf.dispose();
      this.perf = null;
    }
  }

  get hudElement(): HTMLElement {
    return this.hud.el;
  }

  /** Reset to the last checkpoint (pause menu or R). */
  requestReset(): void {
    const now = this.conn.serverNow();
    if (this.pit?.inLane) {
      this.flash(t('In the pit lane: stop in the service box or drive to the pit exit'));
      return;
    }
    if (!this.startAt || now < this.startAt) return;
    if (now - this.lastResetAt < 4000) {
      this.flash(t('Reset available again in a moment'));
      return;
    }
    const tr = this.localTracker?.players.get(this.me);
    const gates = this.trackData.gates;
    const n = gates.length;
    let x: number;
    let y: number;
    let z: number;
    let yaw: number;
    if (tr && tr.passed >= 0) {
      const g = gates[(tr.nextGate - 1 + n) % n];
      // just past the gate, in a lane of its own (by grid slot: two cars resetting together land apart), on the first
      // spot no other car is near: along the road, then the other lanes
      const slot = this.race.slots[this.me] ?? 0;
      const lanes = [((slot % 3) - 1) * 2.6, ...[-2.6, 0, 2.6].filter((l) => l !== ((slot % 3) - 1) * 2.6)];
      const pt = { x: 0, y: 0, z: 0, yaw: 0 };
      let best: { x: number; y: number; z: number; yaw: number } | null = null;
      search: for (const along of [2, 16, 30]) {
        this.track.pointAt(g.s + along, pt);
        const ci = nearestCenterlineIndex(this.trackData, pt.x, pt.y, pt.z, -1, 40);
        const wl = Math.max(0, (this.trackData.widthL[ci] ?? 5) - 1.6);
        const wr = Math.max(0, (this.trackData.widthR[ci] ?? 5) - 1.6);
        for (const lane of lanes) {
          const off = Math.max(-wr, Math.min(wl, lane));
          // the left of the road: forward (sin yaw, cos yaw) turned a quarter left
          const cand = { x: pt.x + Math.cos(pt.yaw) * off, y: pt.y, z: pt.z - Math.sin(pt.yaw) * off, yaw: pt.yaw };
          best ??= cand;
          if (this.clearOfAll(this.me, cand.x, cand.z, REJOIN.clearM)) {
            best = cand;
            break search;
          }
        }
      }
      ({ x, y, z, yaw } = best ?? { ...pt });
    } else {
      const slot = this.race.slots[this.me] ?? 0;
      const gs = this.trackData.grid[slot];
      [x, y, z] = gs.p;
      yaw = gs.yaw;
    }
    this.vehicle.place(x, y + 0.3, z, yaw);
    this.smoother.reset();
    this.snapshotPose();
    this.prevPos.copy(this.currPos);
    this.prevRot.copy(this.currRot);
    this.lastResetAt = now;
    this.freezeUntil = now + RESET_FREEZE_MS;
    this.vehicle.frozen = true;
    this.resetFlagSamples = 2; // make sure at least one packet carries the reset flag
    // a ghost until clear of the others (REJOIN): nobody arriving from behind runs into the car standing here
    this.myRejoinAt = performance.now();
    this.incident(4);
    this.track.resetHint();
    this.limits.reset();
    // the time penalty (if any) is announced by the lap logic's penalty event
    if (this.contact) this.flash(t('Rejoining as a ghost until the road around you is clear'), 3500);
    else if (this.myLaps === 0) this.flash(t('Reset to the track'));
  }

  private flash(msg: string, ms = 2500): void {
    this.message = msg;
    this.messageUntil = performance.now() + ms;
  }

  /* ----------------------------------------------------------- networking --- */

  private onMessage(m: ServerMsg): void {
    switch (m.t) {
      case 'countdown':
        if (m.raceId === this.race.raceId) this.setStartAt(m.startAt);
        break;
      case 'standings':
        if (m.raceId !== this.race.raceId) break;
        this.standings = m.list;
        this.finishDeadline = m.finishDeadline;
        this.hud.setBoard(m.list, this.me, this.names);
        this.updateTiming();
        break;
      case 'lap':
        if (m.playerId === this.me) {
          this.myLaps = m.lap;
          // fuel a lap burns, measured (a lap with a stop in it doesn't count: refuelled)
          const fuel = this.vehicle.fuelL;
          if (fuel !== null) {
            if (this.fuelAtLap !== null && this.fuelAtLap > fuel) this.fuelPerLap = this.fuelAtLap - fuel;
            this.fuelAtLap = fuel;
          }
          if (m.outLap) {
            this.career.lapIncidents = 0;
            this.flash(t('Out lap {time} (not timed) · timed lap starts now · Tab: timing', { time: fmtLap(m.lapMs) }), 4000);
            break;
          }
          this.lapTimes.push(m.lapMs);
          this.career.laps++;
          if (this.career.lapIncidents === 0 && m.valid) this.career.cleanLaps++;
          this.career.lapIncidents = 0;
          if (m.best && m.valid) this.career.pbs++;
          if (m.best) {
            this.bestLap = m.lapMs;
            this.bestSectors = m.sectors.slice();
          }
          // a personal best online: its telemetry to the website (the server keeps it for a lap it recorded)
          if (m.best && m.valid && this.lastTrace && account() && !isLocalCode(this.conn.code) && !this.spectator) {
            void uploadTrace({ track: this.race.trackId, lapMs: m.lapMs, bin: this.lapTrace?.bin ?? 5, data: this.lastTrace });
            this.lastTrace = null;
          }
          const sessionBest = this.standings.every((s) => s.id === this.me || s.bestLapMs === null || s.bestLapMs > m.lapMs);
          const tag = !m.valid ? t('  ·  INVALID') : m.best ? (sessionBest ? t('  ·  FASTEST LAP') : t('  ·  personal best')) : '';
          const pen = m.penaltyMs > 0 ? t('  ·  incl. +{s} s penalties', { s: (m.penaltyMs / 1000).toFixed(1) }) : '';
          this.flash(t('Lap {n}: {time}', { n: m.lap - 1, time: fmtLap(m.lapMs) }) + tag + pen, 3500);
          if (m.valid) this.snd?.chime(m.best ? (sessionBest ? 'session-best' : 'best') : 'lap');
          if (m.valid && m.best) this.radio?.say(sessionBest ? 'fastest_lap' : 'personal_best', 1, { key: 'lap-best', cooldown: 30 });
          this.radioLap();
        }
        break;
      case 'penalty': {
        // track limits, resets and shortcuts are announced at once by the local mirror of the lap logic
        // (updateLapDelta); race control's penalties come from the server only
        if (m.reason === 'track-limits' || m.reason === 'reset' || m.reason === 'shortcut') break;
        const what = t(PENALTY_TEXT[m.reason]);
        const mine = m.playerId === this.me;
        const name = this.names.get(m.playerId) ?? t('A driver');
        if (m.driveThrough)
          this.flash(
            mine ? t('DRIVE-THROUGH: {what} · serve it within 3 laps', { what }) : t('{name}: drive-through, {what}', { name, what }),
            mine ? 6000 : 3000,
          );
        else
          this.flash(
            mine ? t('+{s} s: {what}', { s: (m.ms / 1000).toFixed(0), what }) : t('{name}: +{s} s, {what}', { name, s: (m.ms / 1000).toFixed(0), what }),
            4000,
          );
        if (mine) {
          this.snd?.chime('invalid');
          this.radio?.say(m.driveThrough ? 'penalty_dt' : 'penalty_time', 2, { key: 'penalty', cooldown: 8 });
        }
        break;
      }
      case 'served':
        if (m.playerId === this.me) this.flash(m.what === 'stop' ? t('Mandatory stop done') : t('Drive-through served'), 3000);
        break;
      case 'raceControl':
        if (m.raceId === this.race.raceId) this.onRaceControl(m.state);
        break;
      case 'flag':
        if (m.raceId !== this.race.raceId) break;
        this.flagged = true;
        this.flash(this.pit?.inLane ? t('CHEQUERED FLAG: session over') : t('CHEQUERED FLAG: finish your lap, it still counts'), 5000);
        this.snd?.chime('lap');
        break;
      case 'sector':
        if (m.playerId === this.me && this.bestSectors.length > m.sector) {
          let mine = 0;
          let ref = 0;
          for (let i = 0; i <= m.sector; i++) ref += this.bestSectors[i];
          // current lap sector sum = time since lap start
          mine = this.conn.serverNow() - this.lapStartMs();
          this.sectorDelta = mine - ref;
          this.sectorDeltaUntil = performance.now() + 4000;
        }
        break;
      case 'finished':
        if (m.playerId === this.me) {
          this.finishedMs = m.totalMs;
          const pos = this.standings.findIndex((s) => s.id === this.me) + 1;
          this.flash(`${this.race.kind === 'race' ? t('FINISHED') : t('SESSION COMPLETE')}${pos ? ` · P${pos}` : ''}`, 8000);
          if (this.race.kind === 'race')
            this.radio?.say(pos === 1 ? 'win' : pos > 0 && pos <= 3 ? 'podium' : pos > 0 && pos <= 10 ? 'points' : 'finish', 3, { ttl: 15 });
          else this.radio?.say(pos === 1 ? 'pole' : 'session_end', 2, { ttl: 15 });
        } else {
          this.flash(t('{name} has completed the session', { name: this.names.get(m.playerId) ?? t('A driver') }), 3000);
        }
        break;
      case 'damage': {
        for (const r of this.remotes.values()) {
          if (r.id !== m.playerId) continue;
          const before = Float32Array.from(r.damage.zones);
          r.damage.setAll(m.zones);
          // visual dents where a zone increased
          for (let z = 0; z < 4; z++) {
            const inc = r.damage.zones[z] - before[z];
            if (inc > 0.02) r.visual.dent(zonePoint(z, r.entry, _v1), zoneDir(z, _v2), inc * 2);
          }
        }
        break;
      }
      case 'results':
        if (m.raceId === this.race.raceId) this.cb.onResults(m);
        break;
      case 'bump':
        this.onBump(m);
        break;
      case 'room':
        this.updateRoom(m.room);
        break;
      case 'error':
        if (m.fatal) this.cb.onFatal(m.message);
        break;
      default:
        break;
    }
  }

  /** Race control changed something: announce the new course state. */
  private onRaceControl(state: RaceControlState): void {
    const before = this.rc.course;
    this.rc = state;
    if (state.course === before) return;
    const text =
      state.course === 'fcy'
        ? t('FULL COURSE YELLOW · {kmh} km/h in 10 s · no overtaking', { kmh: RACE_CONTROL.fcyKmh })
        : state.course === 'sc'
          ? t('SAFETY CAR · no overtaking, close up behind it')
          : state.course === 'sc-in'
            ? t('SAFETY CAR IN THIS LAP · no overtaking until the line')
            : t('GREEN FLAG · racing resumes');
    this.flash(text, 5000);
    if (state.course === 'green') this.greenUntil = performance.now() + 4000;
    this.snd?.chime(state.course === 'green' ? 'lap' : 'invalid');
  }

  private onBinary(buf: ArrayBuffer): void {
    const dec = decodeRelay(buf, this.relayScratch, this.conn.serverNow());
    if (!dec) return;
    const r = this.remotes.get(dec.slot);
    if (!r) return;
    for (let i = 0; i < dec.count; i++) {
      if (this.relayScratch[i].flags & FLAG_RESET && performance.now() - r.rejoinAt > 1500) r.rejoinAt = performance.now();
      r.buffer.push(this.relayScratch[i], (dec.seq * STATES_PER_PACKET + i) & 0xffff);
    }
  }

  private onVisibility = (): void => {
    if (document.visibilityState === 'visible') {
      this.conn.resync();
      this.lastFrame = performance.now();
      this.acc = 0;
      for (const r of this.remotes.values()) r.buffer.reset();
    }
  };

  /** Start of my current lap (server clock), from the local mirror of the lap logic. */
  private lapStartMs(): number {
    return this.localTracker?.players.get(this.me)?.lapStartMs ?? this.startAt ?? 0;
  }

  /* --------------------------------------------------------------- frame --- */

  private frame = (now: number): void => {
    if (!this.running) return;
    this.raf = requestAnimationFrame(this.frame);
    let dt = (now - this.lastFrame) / 1000;
    this.lastFrame = now;
    this.perf?.begin();
    this.gfx.trackFrame(dt * 1000, now);
    if (dt > MAX_FRAME_DT) dt = MAX_FRAME_DT; // tab hiccup: never spiral
    const serverNow = this.conn.serverNow();
    const raceT = this.startAt !== null ? serverNow - this.startAt : -Infinity;

    this.handleKeys(serverNow);

    // countdown & start lights
    if (this.startAt === null || raceT < 0) {
      this.vehicle.frozen = true;
      const left = this.startAt === null ? null : -raceT;
      this.updateCountdown(left);
    } else if (!this.spectator && serverNow >= this.freezeUntil && this.vehicle.frozen && raceT >= 0 && !this.pitHold) {
      this.vehicle.frozen = false;
      this.updateCountdown(-1);
      if (this.myLaps === 0 && raceT < 2000)
        this.flash(
          this.race.kind === 'race'
            ? this.race.raceMs
              ? t('Race: {min} minutes from a standing start; the leader takes the flag on the first lap after the time is up.', {
                  min: Math.round(this.race.raceMs / 60000),
                })
              : t('Race: {n} laps from a standing start. Go at the green light; penalties are added to your race time.', { n: this.race.laps })
            : this.race.kind === 'practice'
              ? t('Free practice: {min} minutes to learn the track and try your setup. Nothing is decided here.', {
                  min: Math.round(this.race.sessionMs / 60000),
                })
              : t('Qualifying: {min} minutes to set your best lap (clock at the top). Out lap first: warm the tyres, timing starts at the line.', {
                  min: Math.round(this.race.sessionMs / 60000),
                }),
          7000,
        );
    } else if (raceT < 1500) this.updateCountdown(-1);
    else this.clearCountdown();
    if (this.spectator) this.vehicle.frozen = true;

    // weather (deterministic from seed + race clock)
    this.weatherTimer -= dt;
    if (this.weatherTimer <= 0) {
      this.weatherTimer = 0.25;
      this.weather = weatherAt(this.race.weather, Math.max(0, raceT / 1000));
      this.applyWeather();
    }

    // contact rule: the other cars where they are now, so the collision boxes match what you see
    if (this.contact) for (const r of this.remotes.values()) this.updateRemote(r, serverNow, dt);
    this.updateSafetyCar(serverNow, dt);

    // fixed-step physics
    this.acc += dt;
    const controls = this.smoother.update(dt, this.kb, this.vehicle.telemetry.forwardSpeed, this.vehicle.reverse);
    if (this.paused) {
      controls.throttle = 0;
      controls.steer = 0;
    }
    const tPhys = performance.now();
    while (this.acc >= FIXED_DT) {
      this.acc -= FIXED_DT;
      this.prevPos.copy(this.currPos);
      this.prevRot.copy(this.currRot);
      this.vehicle.step(FIXED_DT, controls);
      this.stepBots(raceT, serverNow);
      if (this.contact) this.moveKinematics();
      this.world.step(this.events);
      if (this.contact) this.afterContacts();
      if (this.stepCount % RESCUE_STEPS === 0) this.rescueCars();
      this.drainContacts();
      this.snapshotPose();
      this.snapshotBots();
      this.stepCount++;
      // stamp each sample with the time of its own physics step, not the frame time
      if (this.stepCount % STEPS_PER_SAMPLE === 0) {
        const t = serverNow - this.acc * 1000;
        if (!this.spectator) this.sampleState(t);
        this.sampleBots(t);
      }
    }
    const alpha = this.acc / FIXED_DT;
    this.applyPose(alpha);
    if (this.jackLift > 0) {
      this.myVisual.object.position.y += this.jackLift;
      this.myVisual.object.updateMatrixWorld();
    }
    if (this.contact) this.sendBumps();
    const tPhysEnd = performance.now();

    // visuals of my car
    const v = this.vehicle;
    const susp = SUSP;
    // relative to the model's own ride height (restLen0): a lowered car sits lower over its wheels
    for (let i = 0; i < 4; i++) susp[i] = v.wheels[i].contact ? -(v.wheels[i].springLen - (v.wheels[i].restLen0 - v.wheels[i].fz0 / v.wheels[i].k)) : -0.05;
    this.myVisual.setPose(v.steerAngle, v.wheels[0].angle, v.wheels[2].angle, susp);
    const braking = v.pedals.brake > 0.1 && !v.reverse;
    this.myVisual.setLights(braking, this.headlightsOn, this.env.night);
    this.myVisual.updateSmoke(dt, this.damage.zones[4], this.scene);

    // camera
    const lin = v.body.linvel();
    _carVel.set(lin.x, lin.y, lin.z);
    const yawRate = v.body.angvel().y;
    this.cockpit.update(
      dt,
      v.telemetry,
      v.steerAngle,
      { left: this.kb.held('lookLeft'), right: this.kb.held('lookRight'), back: this.kb.held('lookBack') },
      yawRate,
    );
    this.cockpit.worldPosition(_camPos);
    const outside = !this.spectator && settings.camera !== 'cockpit';
    this.cockpit.hidden = outside;
    if (outside) {
      this.updateChaseCam(dt, this.kb.held('lookBack'));
      _camPos.copy(this.chaseCam.position);
    }
    // pre-race cinematic owns the camera until shortly before the start lights
    let viewCam: THREE.Camera = outside ? this.chaseCam : this.cockpit.camera;
    // a pit stop: the TV camera on the crew, as broadcast stops are shown (settings: or stay in the car)
    if (this.service && settings.pitCamera === 'tv' && !this.spectator) {
      this.updatePitCam(dt);
      viewCam = this.pitCam;
      _camPos.copy(this.pitCam.position);
      this.cockpit.hidden = true;
      if (!this.pitCamOn) {
        this.pitCamOn = true;
        this.gfx.setCamera(this.pitCam);
      }
    } else if (this.pitCamOn) {
      this.pitCamOn = false;
      this.gfx.setCamera(this.driveCamera());
    }
    const cine = this.cinematic;
    if (cine) {
      if (cine.update(dt, this.startAt === null ? null : this.startAt - serverNow)) {
        viewCam = cine.camera;
        _camPos.copy(cine.camera.position);
        this.env.fogScale = 0.45;
        this.env.hideRain = cine.aerial;
      } else {
        this.cinematic = null;
        this.env.fogScale = 1;
        this.env.hideRain = false;
        this.gfx.setCamera(this.spectator ? this.specCam : this.driveCamera());
        this.hud.el.style.visibility = '';
        window.removeEventListener('keydown', this.onKeySkip, true);
      }
    }
    // the trackside TV cameras: watching, after the flag, or asked for (T)
    if (!this.cinematic && !this.pitCamOn && this.tvWanted()) {
      const tv = this.tvTarget();
      const cams = tv ? this.tvCameras() : null;
      if (tv && cams && cams.update(dt, tv.pos, tv.vel, tv.s)) {
        viewCam = cams.camera;
        _camPos.copy(cams.camera.position);
        this.cockpit.hidden = true;
        if (!this.tvOn) {
          this.tvOn = true;
          this.gfx.setCamera(cams.camera);
        }
      }
    } else if (this.tvOn) {
      this.tvOn = false;
      this.specCamInit = false;
      this.gfx.setCamera(this.spectator ? this.specCam : this.driveCamera());
    }
    if (this.spectator && !this.cinematic && !this.tvOn) {
      this.updateSpectatorCam(dt);
      viewCam = this.specCam;
      _camPos.copy(this.specCam.position);
    }
    cockpitGlass.value = viewCam === this.cockpit.camera ? 1 : 0;
    this.myVisual.setInside(viewCam === this.cockpit.camera);

    // the racing line is the driver's aid, not part of the broadcast picture
    if (this.racingLine) this.racingLine.object.visible = !this.tvOn;
    if (!this.spectator) this.racingLine?.update(this.loc.index, Math.max(0, this.vehicle.telemetry.forwardSpeed));

    // remote ghosts (with the contact rule they were placed before the physics)
    if (!this.contact) for (const r of this.remotes.values()) this.updateRemote(r, serverNow, dt);
    else for (const r of this.remotes.values()) if (r.bot) this.updateRemote(r, serverNow, dt);

    // environment
    const tEnv = performance.now();
    this.env.update(dt, this.weather, viewCam, this.currPos, _carVel, this.gfx.renderer);
    this.crashFx.update(dt);
    // trees and grass sway: a breeze, stronger under cloud and in rain
    WIND.time.value += dt;
    WIND.strength.value = 0.7 + this.weather.clouds * 0.6 + this.weather.rain * 0.9;
    // aerial shots see the whole circuit: distance culling (meant for the cockpit) would leave holes
    if (this.cinematic?.aerial) {
      this.track.showAll();
      this.track.forest?.update(_camPos, this.gfx.quality);
    } else this.track.updateVisibility(_camPos, this.gfx.quality);
    if (!this.spectator)
      this.windshield.update(
        dt,
        this.weather.rain,
        v.telemetry.speed,
        window.innerWidth / window.innerHeight,
        1 - this.env.night * 0.8,
        this.cockpit.lookingForward && !outside && !this.pitCamOn && !this.tvOn,
      );
    this.shells?.update(_camPos, this.gfx.quality, !!this.cinematic?.aerial);
    if (this.blades) {
      this.blades.update(_camPos, this.cinematic?.aerial ? 0 : this.gfx.quality.grassBladeRadius);
      this.updateGrass(viewCam);
    }
    this.windshield.setCrack(this.spectator ? 0 : this.damage.zones[0], this.cockpit.lookingForward && !outside && !this.pitCamOn && !this.tvOn);
    this.updateAudio(dt, viewCam);
    this.updateWake();
    this.updateGhost(serverNow);

    this.updateRaceUi(serverNow, raceT, dt);
    this.updatePit(serverNow);
    this.updateLimiters(serverNow);
    this.updateBotPits(serverNow);
    this.updateCrews(dt);
    this.editor?.update(this.kb);
    this.kb.endFrame();
    const tRender = performance.now();
    this.gfx.setMotionAnchor(this.spectator || this.cinematic || this.tvOn ? null : this.myVisual.object.position);
    this.gfx.render();
    const mirror = this.mirror;
    if (mirror) {
      mirror.visible = settings.mirror && !this.cinematic && !this.tvOn && !this.gfx.contextLost && this.cockpit.lookingForward && !this.kb.held('lookBack');
      document.body.classList.toggle('mirror-on', mirror.visible);
      mirror.render(this.gfx.renderer, this.scene);
    }
    const tEnd = performance.now();
    if (IS_DEV) {
      const w = window as unknown as { __timings?: Record<string, number>; __apex?: unknown };
      w.__timings = { physics: tPhysEnd - tPhys, env: tRender - tEnv, other: tEnv - tPhysEnd, render: tEnd - tRender };
      w.__apex = { session: this, gfx: this.gfx, scene: this.scene, THREE, AiDriver };
    }
    this.perf?.end(this.gfx.renderer, this.conn, this.remotes.values());
  };

  /**
   * Contact rule, every physics step: the other cars' stand-ins towards where they are at that step's time (their
   * velocity plus a pull onto the pose: PROXY_TAU_S), the safety car's box onto its path. Velocities, not
   * positions: the solver then shares a hit by the masses.
   */
  /** The pit lane, its boxes and the front of the garages: within this distance (m) of the lane's line. */
  private static readonly PIT_AREA_M = 16;
  private pitSegs: number[][] | null = null;
  private myContactOn = true;

  /** (x, z) is in the pit area: there cars are ghosts to each other, whatever the room's contact rule says. */
  private inPitArea(x: number, z: number): boolean {
    if (!this.pitSegs) {
      const pts = this.trackData.pitLane?.points ?? [];
      this.pitSegs = [];
      for (let i = 0; i + 1 < pts.length; i++) this.pitSegs.push([pts[i][0], pts[i][2], pts[i + 1][0], pts[i + 1][2]]);
    }
    const r2 = RaceSession.PIT_AREA_M * RaceSession.PIT_AREA_M;
    for (const [ax, az, bx, bz] of this.pitSegs) {
      const dx = bx - ax;
      const dz = bz - az;
      const len2 = dx * dx + dz * dz || 1;
      const t = Math.max(0, Math.min(1, ((x - ax) * dx + (z - az) * dz) / len2));
      const ex = ax + dx * t - x;
      const ez = az + dz * t - z;
      if (ex * ex + ez * ez < r2) return true;
    }
    return false;
  }

  private moveKinematics(): void {
    const ahead = -this.acc; // this step's time relative to the frame (s)
    // contact off in the pit area for every car with a body of its own (mine, the bots'); other players' proxies below
    const mp = this.vehicle.body.translation();
    const ghostMe = this.rejoining(this.me, this.myRejoinAt, mp.x, mp.z);
    if (!ghostMe && this.myRejoinAt && performance.now() - this.myRejoinAt > REJOIN.minMs) this.myRejoinAt = 0;
    const solidMe = !this.inPitArea(mp.x, mp.z) && !ghostMe;
    if (solidMe !== this.myContactOn) {
      this.myContactOn = solidMe;
      this.vehicle.setContact(solidMe);
    }
    for (const r of this.remotes.values()) {
      const b = r.bot;
      if (!b) continue;
      const bp = b.vehicle.body.translation();
      const ghost = this.rejoining(r.id, b.rejoinAt, bp.x, bp.z);
      if (!ghost && b.rejoinAt && performance.now() - b.rejoinAt > REJOIN.minMs) b.rejoinAt = 0;
      b.vehicle.setContact(!this.inPitArea(bp.x, bp.z) && !ghost);
    }
    const move = (body: RAPIER.RigidBody, o: THREE.Object3D, vel: THREE.Vector3) => {
      body.setNextKinematicTranslation({ x: o.position.x + vel.x * ahead, y: o.position.y + vel.y * ahead, z: o.position.z + vel.z * ahead });
      body.setNextKinematicRotation(o.quaternion);
    };
    for (const r of this.remotes.values()) {
      const body = r.body;
      const c = r.collider;
      if (!body || !c) continue;
      const o = r.visual.object;
      const tx = o.position.x + r.vel.x * ahead;
      const ty = o.position.y + r.vel.y * ahead;
      const tz = o.position.z + r.vel.z * ahead;
      const p = body.translation();
      const ex = tx - p.x;
      const ey = ty - p.y;
      const ez = tz - p.z;
      // a car in the pit area is a ghost (the same rule as mine), so it never stands solid in the lane or a box
      const rejoin = this.rejoining(r.id, r.rejoinAt, o.position.x, o.position.z);
      if (!rejoin && r.rejoinAt && performance.now() - r.rejoinAt > REJOIN.minMs) r.rejoinAt = 0;
      const hidden = !o.visible || !r.buffer.hasData || this.inPitArea(o.position.x, o.position.z) || rejoin;
      if (hidden || ex * ex + ey * ey + ez * ez > PROXY_SNAP_M * PROXY_SNAP_M) {
        body.setTranslation({ x: tx, y: ty, z: tz }, true);
        if (!r.ghosted) c.setEnabled(false);
        r.ghosted = true;
        r.setV.copy(r.vel);
      } else {
        if (r.ghosted && this.clearOfMine(tx, tz, 5.5)) {
          c.setEnabled(true);
          r.ghosted = false;
        }
        const k = 1 / PROXY_TAU_S;
        const cl = (x: number) => (x > PROXY_PULL_MS ? PROXY_PULL_MS : x < -PROXY_PULL_MS ? -PROXY_PULL_MS : x);
        r.setV.set(r.vel.x + cl(ex * k), r.vel.y + cl(ey * k), r.vel.z + cl(ez * k));
      }
      body.setLinvel(r.setV, true);
      body.setRotation(o.quaternion, true);
    }
    this.vehicle.beforeSolve();
    for (const r of this.remotes.values()) r.bot?.vehicle.beforeSolve();
    const sc = this.sc;
    if (sc?.body) {
      // Solid only on track. It never travels to or from there as a body: a kinematic body moved in one step
      // carries that step's speed into whatever it touches (it came up from 500 m under the map and went back down
      // when it came in, throwing cars into the air or through the ground, and stood solid on the pit-lane line).
      if (!sc.visible) {
        if (sc.solid) sc.body.setEnabled(false);
        sc.solid = false;
      } else if (!sc.solid) {
        // placed where it joins, and solid once no car is inside its box there
        const p = sc.visual.object.position;
        const clear = this.carsClearOf(p.x, p.z, 6.5);
        if (clear) {
          sc.body.setTranslation({ x: p.x, y: p.y, z: p.z }, false);
          sc.body.setRotation(sc.visual.object.quaternion, false);
          sc.body.setEnabled(true);
          sc.solid = true;
        }
      } else move(sc.body, sc.visual.object, sc.vel);
    }
  }

  /** The cars simulated here (mine, the bots I run): id and vehicle. */
  private *simulated(): Generator<[string, Vehicle]> {
    if (!this.spectator) yield [this.me, this.vehicle];
    for (const r of this.remotes.values()) if (r.bot) yield [r.id, r.bot.vehicle];
  }

  /** Every car's position on this screen (mine, the bots, the others as drawn), with its id. */
  private *allCars(): Generator<[string, number, number]> {
    if (!this.spectator) {
      const p = this.vehicle.body.translation();
      yield [this.me, p.x, p.z];
    }
    for (const r of this.remotes.values()) {
      if (r.bot) {
        const p = r.bot.vehicle.body.translation();
        yield [r.id, p.x, p.z];
      } else if (r.buffer.hasData && r.visual.object.visible) yield [r.id, r.visual.object.position.x, r.visual.object.position.z];
    }
  }

  /** No other car than `self` within d (m) of (x, z). */
  private clearOfAll(self: string, x: number, z: number, d: number): boolean {
    for (const [id, cx, cz] of this.allCars()) if (id !== self && (cx - x) ** 2 + (cz - z) ** 2 < d * d) return false;
    return true;
  }

  /** A car that reset at `at` (performance.now()) still rejoining as a ghost (REJOIN). */
  private rejoining(self: string, at: number, x: number, z: number): boolean {
    if (!at) return false;
    const age = performance.now() - at;
    if (age < REJOIN.minMs) return true;
    if (age > REJOIN.maxMs) return false;
    return !this.clearOfAll(self, x, z, REJOIN.clearM);
  }

  /** No car simulated here within r (m) of (x, z). */
  private clearOfMine(x: number, z: number, r: number): boolean {
    for (const [, v] of this.simulated()) {
      const p = v.body.translation();
      if ((p.x - x) ** 2 + (p.z - z) ** 2 < r * r) return false;
    }
    return true;
  }

  /** Does this collider touch another car's (contact points, not only overlapping bounds)? */
  private touchingCar(c: RAPIER.Collider): RAPIER.Collider | null {
    let hit: RAPIER.Collider | null = null;
    this.world.contactPairsWith(c, (o) => {
      if (hit || !this.carColliders.has(o.handle)) return;
      this.world.contactPair(c, o, (m) => {
        if (m.numContacts() > 0) hit = o;
      });
    });
    return hit;
  }

  /**
   * Contact rule, after each solver step: what a hit did to the cars simulated here is capped (CAR_CONTACT), and
   * what the stand-ins took from them is added to the bump for their owners.
   */
  private afterContacts(): void {
    const now = performance.now();
    for (const [id, v] of this.simulated())
      if (this.touchingCar(v.collider)) {
        v.limitCarContact();
        this.hitAt.set(id, now);
      }
    for (const r of this.remotes.values()) {
      const body = r.body;
      const c = r.collider;
      if (!body || !c || r.ghosted) continue;
      const v = body.linvel();
      const dx = v.x - r.setV.x;
      const dz = v.z - r.setV.z;
      if (dx * dx + dz * dz < 0.0025) continue;
      for (const [id, veh] of this.simulated()) {
        let px = 0;
        let pz = 0;
        let n = 0;
        this.world.contactPair(c, veh.collider, (m) => {
          for (let i = 0; i < m.numSolverContacts(); i++) {
            const q = m.solverContactPoint(i);
            px += q.x;
            pz += q.z;
            n++;
          }
        });
        if (!n) continue;
        const m = r.entry.specs.massKg;
        const p = body.translation();
        const jx = m * dx;
        const jz = m * dz;
        r.bump.x += jx;
        r.bump.z += jz;
        // yaw from where it was hit: (contact − centre) × J
        r.bumpYaw += (pz / n - p.z) * jx - (px / n - p.x) * jz;
        r.bumpFrom = id;
        this.lastContact.set(`${id}|${r.id}`, now);
        break;
      }
    }
  }

  /** Contact rule: the impulses the other cars took here, to whoever simulates them (at most every BUMP_SEND_MS). */
  private sendBumps(): void {
    const now = performance.now();
    for (const r of this.remotes.values()) {
      if (!r.body || now - r.bumpSent < BUMP_SEND_MS) continue;
      const j = Math.hypot(r.bump.x, r.bump.z);
      if (j < BUMP_MIN) {
        // a graze too light to send is dropped once it is old
        if (now - r.bumpSent > 400) {
          r.bump.set(0, 0, 0);
          r.bumpYaw = 0;
        }
        continue;
      }
      const k = Math.min(1, MAX_BUMP_IMPULSE / j);
      const cl = (x: number) => Math.round(Math.max(-MAX_BUMP_IMPULSE, Math.min(MAX_BUMP_IMPULSE, x * k)));
      this.conn.sendJson({
        t: 'bump',
        to: r.id,
        ix: cl(r.bump.x),
        iy: 0,
        iz: cl(r.bump.z),
        ty: cl(r.bumpYaw),
        ...(r.bumpFrom !== this.me ? { from: r.bumpFrom } : {}),
      });
      r.bump.set(0, 0, 0);
      r.bumpYaw = 0;
      r.bumpSent = now;
    }
  }

  /** Another car's owner saw it hit one of the cars simulated here, and this world did not: the hit, applied now. */
  private onBump(m: Extract<ServerMsg, { t: 'bump' }>): void {
    if (!this.contact) return;
    const v = m.to === this.me ? (this.spectator ? null : this.vehicle) : (this.remoteById(m.to)?.bot?.vehicle ?? null);
    if (!v) return;
    if (performance.now() - (this.lastContact.get(`${m.to}|${m.from}`) ?? -1e9) < BUMP_DEDUPE_MS) return;
    v.body.applyImpulse({ x: m.ix, y: 0, z: m.iz }, true);
    v.body.applyTorqueImpulse({ x: 0, y: m.ty, z: 0 }, true);
    this.hitAt.set(m.to, performance.now());
    if (v === this.vehicle) {
      const j = Math.hypot(m.ix, m.iz);
      if (j > 1) this.impactDamage(j * 0.6, m.ix / j, 0, m.iz / j, true);
    }
  }

  /** Cars sunk under the road are put back on it (mine and the bots I run). */
  private rescueCars(): void {
    for (const [id, v] of this.simulated()) {
      if (!v.rescueBelowGround()) continue;
      if (id === this.me) {
        this.snapshotPose();
        this.prevPos.copy(this.currPos);
        this.prevRot.copy(this.currRot);
      } else {
        const b = this.remoteById(id)?.bot;
        if (b) {
          const t = v.body.translation();
          b.currPos.set(t.x, t.y, t.z);
          b.prevPos.copy(b.currPos);
        }
      }
    }
  }

  /** No car (mine, the bots, the others' boxes) within r (m) of (x, z). */
  private carsClearOf(x: number, z: number, r: number): boolean {
    const near = (px: number, pz: number) => (px - x) ** 2 + (pz - z) ** 2 < r * r;
    if (!this.spectator && near(this.currPos.x, this.currPos.z)) return false;
    for (const o of this.remotes.values()) {
      const p = o.bot ? o.bot.vehicle.body.translation() : o.visual.object.position;
      if (near(p.x, p.z)) return false;
    }
    return true;
  }

  /** The safety car: drawn where race control's deterministic path puts it (every client agrees). */
  private updateSafetyCar(serverNow: number, dt: number): void {
    const sc = this.sc;
    if (!sc || !this.scPath) return;
    const d = this.rc.sc;
    const on = !!d && serverNow >= d.t0 && (d.inAt === null || serverNow < d.inAt);
    sc.visible = on;
    sc.visual.object.visible = true;
    if (!on || !d) {
      // waiting at the end of the pit lane, as at a real race, lights off
      const lane = this.trackData.pitLane;
      if (!lane) {
        sc.visual.object.visible = false;
        return;
      }
      if (!this.scPark) {
        const i = Math.max(1, lane.points.length - 14);
        const p = lane.points[i];
        const q = lane.points[i + 1];
        // beside the lane line, not on it (the cars leaving the pits drive along it): towards the garages, clear of
        // the wall there, else the other way
        const [ax, az] = this.pit ? this.pit.awayAt(i) : [0, 0];
        const room = (sx: number) => this.wallProbe(p[0], p[1], p[2], ax * sx, az * sx, 12) ?? 12;
        const side = room(1) >= 5.5 ? 1 : room(-1) >= 5.5 ? -1 : room(1) >= room(-1) ? 1 : -1;
        const off = Math.max(0, Math.min(4.2, room(side) - 1.3));
        const x = p[0] + ax * side * off;
        const z = p[2] + az * side * off;
        const hit = { dist: 0, px: 0, py: 0, pz: 0, nx: 0, ny: 1, nz: 0, surface: 'asphalt' as const };
        const y = this.track.groundQuery(this.world).cast(x, p[1] + 2, z, 0, -1, 0, 5, hit) ? hit.py : p[1];
        this.scPark = { x, y, z, yaw: Math.atan2(q[0] - p[0], q[2] - p[2]) };
      }
      const o = sc.visual.object;
      o.position.set(this.scPark.x, this.scPark.y, this.scPark.z);
      o.rotation.set(0, this.scPark.yaw, 0);
      o.updateMatrixWorld();
      sc.vel.set(0, 0, 0);
      sc.visual.setLights(false, false, this.env.night);
      return;
    }
    const s = safetyCarAt(this.scPath, d.t0, d.s0, serverNow);
    const moved = wrapDelta(sc.s, s, this.trackData.length);
    sc.speed = dt > 0 && moved >= 0 && moved < 100 ? moved / dt : sc.speed;
    sc.s = s;
    const pt = SC_PT;
    this.track.pointAt(s, pt);
    const o = sc.visual.object;
    o.position.set(pt.x, pt.y, pt.z);
    o.rotation.set(0, pt.yaw, 0);
    o.updateMatrixWorld();
    sc.vel.set(Math.sin(pt.yaw) * sc.speed, 0, Math.cos(pt.yaw) * sc.speed);
    // the light bar flashes (it carries the brake and head light materials of the model)
    sc.visual.setLights(Math.floor(serverNow / 400) % 2 === 0, true, this.env.night);
  }

  /** Speed limiters: the pit lane's, and the full-course yellow's after its 10 s warning (my car and my bots). */
  private updateLimiters(serverNow: number): void {
    const fcy = this.rc.course === 'fcy' && this.rc.limitAt !== null && serverNow >= this.rc.limitAt;
    const lane = this.pit?.limitMs ?? null;
    // the limit ends at the pit-out line (an exit road may run on beyond it)
    const out = this.trackData.pitLane?.outIndex ?? Infinity;
    this.vehicle.speedLimitMs = this.pit?.inLane && this.pit.index <= out ? lane : fcy ? FCY_MS : null;
    for (const r of this.remotes.values()) {
      const b = r.bot;
      if (b) b.vehicle.speedLimitMs = b.ai.inPitLane && b.ai.laneIndex <= out ? lane : fcy ? FCY_MS : null;
    }
  }

  /** A yellow flag waved at lap distance s. */
  private inYellow(s: number): boolean {
    const L = this.trackData.length;
    return this.rc.yellows.some(([from, to]) => wrapDelta(from, s, L) >= 0 && wrapDelta(s, to, L) >= 0);
  }

  /**
   * The race's laps: set, or for a timed race what fits in its time at a GT3's pace here (fuel, the bots' plans);
   * the lap logic itself ends a timed race by the clock.
   */
  private get raceLaps(): number {
    const ms = this.race.raceMs ?? 0;
    if (ms <= 0) return this.race.laps;
    const lapMs = (this.trackData.length / 43) * 1000;
    return Math.max(1, Math.ceil(ms / lapMs) + 1);
  }

  /** A timed race's pit window (server ms, when the pit entry must be crossed), or null. */
  private get pitWindowMs(): { open: number; close: number } | null {
    const ms = this.race.raceMs ?? 0;
    if (!ms || this.startAt === null || !this.race.rules?.pitWindow) return null;
    return { open: this.startAt + ms * PIT_WINDOW.timedOpenShare, close: this.startAt + ms * PIT_WINDOW.timedCloseShare };
  }

  /** Pit-window rule: is the mandatory stop (driver change) due now, done, or outside the window? */
  private driverChangeState(): 'due' | 'done' | 'closed' | null {
    if (!this.race.rules?.pitWindow || this.race.kind !== 'race') return null;
    if (this.standings.find((s) => s.id === this.me)?.stopDone) return 'done';
    const wt = this.pitWindowMs;
    if (wt) {
      // by the clock, from the pit entry: the stop has started when the car is in the lane
      const t = this.pit?.inLane ? (this.localTracker?.players.get(this.me)?.pitInMs ?? 0) : this.conn.serverNow();
      return t >= wt.open && t < wt.close ? 'due' : 'closed';
    }
    const w = pitWindowLaps(this.race.laps);
    const lap = this.myLaps + 1;
    return lap >= w.open && lap <= w.close ? 'due' : 'closed';
  }

  /**
   * The bots' pit stops (the host simulates them): the mandatory stop on their lap of the window, a stop for
   * fuel when the tank won't reach the flag, a drive-through when race control gave one. They drive the pit lane
   * (AiDriver), stand while the crew works (serviceTime, as for a player), and their lap logic sees pit in / out.
   */
  private updateBotPits(serverNow: number): void {
    if (!this.startAt || serverNow < this.startAt) return;
    const now = performance.now();
    const rules = this.race.rules;
    const win = pitWindowLaps(this.raceLaps);
    const wt = this.pitWindowMs;
    for (const r of this.remotes.values()) {
      const b = r.bot;
      const tr = this.localTracker?.players.get(r.id);
      if (!b || !b.pit || !tr) continue;
      const v = b.vehicle;
      const pos = v.body.translation();
      const lat = b.hint >= 0 ? lateralAt(this.trackData, b.hint, pos.x, pos.z) : 0;
      const off = b.hint >= 0 ? Math.abs(lat) - (lat >= 0 ? this.trackData.widthL[b.hint] : this.trackData.widthR[b.hint]) : 0;
      // in and out by the AI's own pit state (the monitor's 'exit' also fires when a bot is put back onto the lane's
      // line, which then read as a second pass through the pits)
      b.pit.update(pos.x, pos.z, off, v.telemetry.speed);
      if (!b.pitSent && b.ai.inPitLane && b.pit.inLane) {
        b.pitSent = true;
        this.conn.sendJson({ t: 'pit', in: true, id: r.id });
        this.localTracker?.pitIn(r.id, serverNow);
      } else if (b.pitSent && !b.ai.inPitLane) {
        b.pitSent = false;
        this.conn.sendJson({ t: 'pit', in: false, id: r.id });
        this.localTracker?.pitOut(r.id, this.trackData.pitLane?.exitS ?? 0, serverNow);
        b.exitAt = now;
      }
      // its damage to the others (dents and smoke on their screens; race control's view of it), at most once a second
      if (r.damage.version !== b.damageSent && now - b.damageSentAt > 1000) {
        b.damageSent = r.damage.version;
        b.damageSentAt = now;
        this.conn.sendJson({ t: 'damage', id: r.id, zones: Array.from(r.damage.zones, (z) => Math.round(z * 100) / 100) });
      }
      if (tr.finishedMs !== null || tr.dnf) continue;
      const isRace = this.race.kind === 'race';
      const lap = tr.laps + 1;
      const st = this.standings.find((s) => s.id === r.id);
      const lapsLeft = this.raceLaps - tr.laps;
      const perLap = (this.trackData.length / 1000) * FUEL.perKm;
      // the mandatory stop: on its lap of the window, or (a timed race) at its moment in the window's 10 minutes
      const inWindow = wt
        ? serverNow >= wt.open + ((r.slot % 5) / 6) * (wt.close - wt.open) && serverNow < wt.close - 8000
        : lap >= b.stopLap && lap <= win.close;
      const mustStop = isRace && !!rules?.pitWindow && !st?.stopDone && inWindow;
      const needFuel = isRace && v.fuelL !== null && v.fuelL < perLap * 1.3 && v.fuelL < lapsLeft * perLap;
      // damage worth a stop (in any session): a puncture, a bent corner, a broken wing or splitter, a damaged engine
      const z = r.damage.zones;
      const needRepair = r.damage.punctured.some(Boolean) || z[5] > 0.25 || Math.max(z[0], z[1]) > 0.3 || Math.max(z[2], z[3]) > 0.45 || z[4] > 0.35;
      if (!b.ai.pitRequest && !b.ai.inPitLane && now - b.exitAt > 5000) {
        if (mustStop || needFuel || needRepair) b.ai.pitRequest = 'stop';
        else if (isRace && (st?.driveThroughs ?? 0) > 0) b.ai.pitRequest = 'through';
      }
      // in the box: the crew's work, timed like a player's stop (after a tow, once the car is there)
      if (b.ai.atBox && b.serviceEnd === 0 && now >= b.towUntil) {
        b.towUntil = 0;
        const wear = v.wheels.reduce((a, w) => a + w.wear, 0) / 4;
        const plan = defaultPlan(
          r.damage.zones,
          wear,
          v.compound.id,
          this.weather.wetness,
          !isRace || v.fuelL === null ? 0 : Math.ceil(Math.min(FUEL.tankL - v.fuelL, Math.max(0, (lapsLeft + 1) * perLap - v.fuelL))),
          isRace && !!rules?.pitWindow && !st?.stopDone && (wt ? tr.pitInMs >= wt.open && tr.pitInMs < wt.close : lap >= win.open && lap <= win.close),
        );
        // a puncture: new tyres whatever their wear
        if (r.damage.punctured.some(Boolean) && !plan.tyres) plan.tyres = v.compound.id;
        b.servicePlan = plan;
        b.serviceEnd = now + Math.max(1, serviceTime(plan, r.damage.zones).total) * 1000;
        b.serviceStart = now;
        b.serviceEvents = stopTimeline(plan, r.damage.zones);
        b.fired = 0;
      } else if (b.serviceEnd > 0 && now < b.serviceEnd && b.serviceEvents && b.servicePlan) {
        // the crew at work: each moment as it comes (heard when close), the wheels and the jacks
        const u = (now - b.serviceStart) / 1000;
        const near = r.visual.object.position.distanceTo(_camPos) < 35;
        while (b.fired < b.serviceEvents.length && b.serviceEvents[b.fired].at <= u) this.stopEvent(b.serviceEvents[b.fired++], v, b.servicePlan, near);
        stopPose(b.serviceEvents, u, STOP_POSE);
        r.visual.wheelOut.set(STOP_POSE.wheelOut);
        b.lift = STOP_POSE.lift;
      } else if (b.serviceEnd > 0 && now >= b.serviceEnd) {
        const plan = b.servicePlan;
        if (plan?.tyres) {
          v.fitTyres(COMPOUNDS[plan.tyres], v.ambientC + 12);
          r.damage.tyresChanged();
          v.weatherGrip = compoundGrip(v.compound, this.weather.wetness, this.weather.rain);
        }
        if (plan && plan.fuelL > 0 && v.fuelL !== null) v.setFuel(v.fuelL + plan.fuelL);
        // the repairs (dents are visual: gone with any bodywork repair)
        if (plan?.body) r.visual.resetDamage();
        if (plan && r.damage.repair({ body: plan.body, suspension: plan.suspension, engine: plan.engine })) v.drivetrain.powerScale = r.damage.powerScale;
        b.serviceEnd = 0;
        b.servicePlan = null;
        b.serviceEvents = null;
        b.lift = 0;
        r.visual.wheelOut.fill(0);
        b.ai.pitServed();
      }
    }
  }

  /**
   * A bot that put itself back on the track wrecked (a puncture, a broken corner, heavy damage): towed to its box
   * instead, as iRacing does, where its crew repairs it. The tow takes the time to cover the rest of the way to the
   * pits at 108 km/h (never quicker than driving there), at least 30 s, before the crew starts.
   */
  private towBot(r: Remote, serverNow: number): boolean {
    const b = r.bot;
    const lane = this.trackData.pitLane;
    if (!b || !lane || !b.pit || b.ai.inPitLane || !this.startAt || serverNow < this.startAt) return false;
    const tr = this.localTracker?.players.get(r.id);
    if (!tr || tr.finishedMs !== null || tr.dnf) return false;
    const z = r.damage.zones;
    const wrecked = r.damage.punctured.some(Boolean) || z[5] > 0.45 || Math.max(...z) > 0.6;
    if (!wrecked) return false;
    const p = b.vehicle.body.translation();
    const s = progressAt(this.trackData, nearestCenterlineIndex(this.trackData, p.x, p.y, p.z, b.hint, 60), p.x, p.z);
    const L = this.trackData.length;
    const toEntry = (((lane.entryS - s) % L) + L) % L;
    if (!b.ai.towToBox()) return false;
    b.towUntil = performance.now() + Math.max(30, (toEntry + (b.ai.pitBox * lane.length) / Math.max(1, lane.points.length - 1)) / 30) * 1000;
    b.pitSent = true;
    this.conn.sendJson({ t: 'pit', in: true, id: r.id, tow: true });
    this.localTracker?.tow(r.id, serverNow);
    this.flash(t('{name} is towed to the pits', { name: this.names.get(r.id) ?? t('A driver') }), 3000);
    return true;
  }

  /** Race control's flag for me (the light panel on the HUD) and the fuel readout. */
  private raceControlHud(serverNow: number): {
    flag: string;
    flagText: string;
    fuelText: string;
    fuelLow: boolean;
    fuel: { frac: number; litres: number; laps: number } | null;
  } {
    const rc = this.rc;
    const me = this.standings.find((s) => s.id === this.me);
    let flag = '';
    let flagText = '';
    if (rc.course === 'sc' || (rc.course === 'sc-in' && (rc.sc?.inAt ?? 0) > serverNow)) {
      flag = 'sc';
      flagText = rc.course === 'sc-in' ? t('SAFETY CAR IN THIS LAP') : t('SAFETY CAR · NO OVERTAKING');
    } else if (rc.course === 'sc-in') {
      flag = 'sc';
      flagText = t('RESTART AT THE LINE · NO OVERTAKING');
    } else if (rc.course === 'fcy') {
      flag = 'fcy';
      const left = (rc.limitAt ?? 0) - serverNow;
      flagText =
        left > 0 ? t('FCY · {kmh} KM/H IN {s}', { kmh: RACE_CONTROL.fcyKmh, s: Math.ceil(left / 1000) }) : t('FCY · {kmh} KM/H', { kmh: RACE_CONTROL.fcyKmh });
    } else if (rc.blue.includes(this.me)) {
      flag = 'blue';
      flagText = t('BLUE FLAG · LET THE LEADERS BY');
    } else if (this.inYellow(this.loc.s)) {
      flag = 'yellow';
      flagText = t('YELLOW FLAG · NO OVERTAKING');
    } else if (this.damage.punctured.some(Boolean) && !this.pitHold) {
      // the mechanical flag (black with an orange disc): a puncture must be repaired in the pits
      flag = 'meatball';
      flagText = t('PUNCTURE · BOX THIS LAP');
    } else if (me && me.driveThroughs > 0) {
      flag = 'dt';
      flagText = t('DRIVE-THROUGH × {n} · THROUGH THE PIT LANE', { n: me.driveThroughs });
    } else if (performance.now() < this.greenUntil) {
      flag = 'green';
      flagText = t('GREEN FLAG');
    } else if (this.driverChangeState() === 'due') {
      flagText = t('PIT WINDOW OPEN · MANDATORY STOP');
    }
    const fuel = this.vehicle.fuelL;
    const laps = fuel === null ? 0 : fuel / Math.max(0.1, this.fuelPerLap);
    return {
      flag,
      flagText,
      fuelText: fuel === null ? '' : t('FUEL {l} L · {laps} LAPS', { l: fuel.toFixed(1), laps: laps.toFixed(1) }),
      fuelLow: fuel !== null && laps < 2,
      fuel: fuel === null ? null : { frac: fuel / FUEL.tankL, litres: fuel, laps },
    };
  }

  private updateTiming(): void {
    if (!this.timing.visible) return;
    this.timing.update(this.standings, this.me, (id) => {
      const p = this.room.players.find((x) => x.id === id);
      const car = this.cars.cars.find((c) => c.id === p?.carId);
      return { nick: this.names.get(id) ?? '?', car: car?.name ?? '', colour: car?.color ?? '#888', bot: !!p?.bot };
    });
  }

  private handleKeys(serverNow: number): void {
    const kb = this.kb;
    const showTiming = kb.held('timing');
    if (showTiming !== this.timing.visible) {
      this.timing.visible = showTiming;
      if (showTiming) this.updateTiming();
    }
    if (kb.tapped('pause')) this.togglePause();
    if (this.paused) return;
    if (kb.tapped('shiftUp')) this.vehicle.shift(1);
    if (kb.tapped('shiftDown')) this.vehicle.shift(-1);
    if (kb.tapped('camera') && !this.spectator) {
      if (this.tvView) this.toggleTv();
      else this.cycleCamera();
    }
    if (kb.tapped('tvCamera') && !this.spectator) this.toggleTv();
    // if (kb.tapped('hushRadio') && this.radio) {
    // this.radio.hush();
    // this.flash(t('Radio silenced for 30 s'), 1500);
    // }
    if (kb.tapped('toggleGearbox')) {
      settings.manualGearbox = !settings.manualGearbox;
      this.vehicle.drivetrain.manual = settings.manualGearbox;
      this.flash(settings.manualGearbox ? t('Manual gearbox') : t('Automatic gearbox'), 1500);
    }
    if (kb.tapped('resetCar')) this.requestReset();
    if (this.freezeUntil > 0 && serverNow >= this.freezeUntil && this.startAt !== null && serverNow >= this.startAt && !this.pitHold) {
      this.vehicle.frozen = false;
      this.freezeUntil = 0;
    }
  }

  private countdownShown = '';
  private updateCountdown(msLeft: number | null): void {
    let text = '';
    let sub = '';
    if (msLeft === null) {
      // during the cinematic a quiet line is enough
      text = this.cinematic ? '' : t('Waiting for drivers');
      sub = t('Everyone is loading the race…');
      this.track.setStartLights(false, false);
    } else if (msLeft > 3000) {
      text = '';
      sub = '';
      this.track.setStartLights(false, false);
    } else if (msLeft > 0) {
      text = String(Math.ceil(msLeft / 1000));
      this.track.setStartLights(true, false);
    } else {
      text = 'GO';
      this.track.setStartLights(false, true);
    }
    const key = `${text}|${sub}`;
    if (key !== this.countdownShown) {
      this.countdownShown = key;
      this.cb.onCountdownText(text, sub);
      if (text === '3' || text === '2' || text === '1') this.snd?.beep(false);
      else if (text === 'GO') this.snd?.beep(true);
    }
  }

  private collectEnvMaterials(): void {
    const set = new Set<THREE.MeshStandardMaterial>();
    const add = (root: THREE.Object3D) =>
      root.traverse((o) => {
        const m = (o as THREE.Mesh).material;
        if (!m) return;
        for (const x of Array.isArray(m) ? m : [m])
          if ((x as THREE.MeshStandardMaterial).isMeshStandardMaterial && !x.userData.noEnv) set.add(x as THREE.MeshStandardMaterial);
      });
    add(this.myVisual.object);
    for (const r of this.remotes.values()) add(r.visual.object);
    if (this.gfx.quality.envOnTrack) for (const m of this.track.materials()) set.add(m);
    this.envMats = [...set];
    for (const m of this.envMats) m.userData.envBase ??= m.envMapIntensity * ((m.userData.envBoost as number | undefined) ?? 1);
  }

  /** Assign the current reflection environment (texture swap only: same shader program). */
  private applyEnv(): void {
    const tex = this.env.envMap;
    const k = this.env.envIntensity;
    for (const m of this.envMats) {
      m.envMap = tex;
      m.envMapIntensity = (m.userData.envBase as number) * k;
    }
  }

  private clearCountdown(): void {
    if (this.countdownShown === '|') return;
    this.countdownShown = '|';
    this.cb.onCountdownText('', '');
  }

  private applyWeather(): void {
    const w = this.weather;
    // grip of the fitted compound for the water on the track (slicks aquaplane, wets bite)
    this.vehicle.weatherGrip = compoundGrip(this.vehicle.compound, w.wetness, w.rain);
    // rubber builds on the racing line through the session (the same clock everywhere)
    const rubber = trackRubber(this.startAt !== null ? this.conn.serverNow() - this.startAt : 0, w.wetness);
    this.vehicle.rubber = rubber;
    this.vehicle.wetness = w.wetness;
    // air and track temperature, air density: the tyres, brakes, aero and engines (shared, so all clients agree)
    const air = (this.air = temperatures(this.race.weather, w, this.trackData.map));
    this.vehicle.setAir(air.airC, air.trackC, air.airDensity);
    for (const r of this.remotes.values()) {
      if (!r.bot) continue;
      const bv = r.bot.vehicle;
      bv.weatherGrip = compoundGrip(bv.compound, w.wetness, w.rain);
      bv.rubber = rubber;
      bv.wetness = w.wetness;
      bv.setAir(air.airC, air.trackC, air.airDensity);
    }
    this.track.setNight(this.env.night);
    this.headlightsOn = this.env.night > 0.3 || w.fog > 0.45 || w.rain > 0.4 || (this.env.sunElevation < 0.08 && w.clouds > 0.6);
    this.vehicle.drivetrain.powerScale = this.damage.powerScale;
    this.env.updateEnvMap(this.gfx.renderer, w.hour);
    this.applyEnv();
    this.track.applyWetness(w.wetness, this.env.envIntensity);
    this.roadWear?.setWetness(w.wetness);
  }

  /**
   * AI cars, simulated on the host. As in a real qualifying session they leave one at a time (BOT_RELEASE_MS
   * apart, in grid order) instead of all launching side by side onto the same line, and they keep their distance
   * behind a car directly ahead (cars pass through each other here, so without this they drove through it).
   */
  private stepBots(raceT: number, serverNow: number): void {
    const bots = [...this.remotes.values()].filter((r) => r.bot).sort((a, b) => a.slot - b.slot);
    bots.forEach((r, order) => {
      const b = r.bot;
      if (!b) return;
      // qualifying: one at a time; the race: everyone at the green light
      const started = raceT >= (this.race.kind === 'race' ? 0 : order * BOT_RELEASE_MS);
      b.vehicle.frozen = !started || b.serviceEnd > 0;
      const tr = this.localTracker?.players.get(r.id);
      const gates = this.trackData.gates;
      const cp = tr && tr.passed >= 0 ? gates[(tr.nextGate - 1 + gates.length) % gates.length].s : undefined;
      const c = b.ai.update(FIXED_DT, started, b.vehicle.weatherGrip * b.vehicle.tyreGripAvg, cp, started ? this.followCap(r) : Infinity);
      // the bot put itself back on the track: tell the others (the reset flag) and rejoin as a ghost
      if (b.ai.resetRequested) {
        b.ai.resetRequested = false;
        b.resetFlagSamples = 2;
        b.rejoinAt = performance.now();
        // too badly damaged to go on: towed to its box instead
        if (!b.ai.inPitLane) this.towBot(r, serverNow);
      }
      b.vehicle.step(FIXED_DT, c);
    });
  }

  /**
   * Traffic for a bot: a slower car ahead in its lane (a car still in its grid box, a player taking it easy, a car
   * that spun) makes it pull out and pass, keeping to that side until the car is behind it; it only lifts when it
   * is about to run into one before it has moved over. Returns the speed cap (cars are ghosts: before this the
   * bots queued 12 m behind a car parked on the grid, then reset themselves, or drove through it).
   */
  private followCap(r: Remote): number {
    const b = r.bot;
    if (!b) return Infinity;
    const v = b.vehicle;
    const p = v.body.translation();
    const q = v.body.rotation();
    const fwd = (qx: number, qy: number, qz: number, qw: number): [number, number] => [2 * (qx * qz + qy * qw), 1 - 2 * (qx * qx + qy * qy)];
    const [fx, fz] = fwd(q.x, q.y, q.z, q.w);
    const others: TrafficCar[] = [];
    for (const o of this.remotes.values()) {
      if (o === r) continue;
      const op = o.bot ? o.bot.vehicle.body.translation() : o.visual.object.position;
      const oq = o.bot ? o.bot.vehicle.body.rotation() : o.visual.object.quaternion;
      const [ofx, ofz] = fwd(oq.x, oq.y, oq.z, oq.w);
      others.push({ x: op.x, y: op.y, z: op.z, speed: o.vel.length(), fx: ofx, fz: ofz });
    }
    if (!this.spectator) {
      const me = this.vehicle.body.translation();
      const mq = this.vehicle.body.rotation();
      const [mfx, mfz] = fwd(mq.x, mq.y, mq.z, mq.w);
      others.push({ x: me.x, y: me.y, z: me.z, speed: this.vehicle.telemetry.speed, fx: mfx, fz: mfz });
    }
    const view = trafficView({ x: p.x, y: p.y, z: p.z, fx, fz, speed: v.telemetry.speed }, b.ai.passTarget !== 0, others);
    let cap = view.cap;
    // the safety car: queue behind it, seen from far enough to stop behind it (the 40 m of a car ahead were too
    // short from 250 km/h to its 150, and the bots ran into it)
    const sc = this.sc;
    if (sc?.visible) {
      // the gap along the track (straight-line "ahead" picks up the other side of a hairpin)
      const prog = this.localTracker?.players.get(r.id)?.progressS;
      const gap = prog !== undefined ? wrapDelta(prog, sc.s, this.trackData.length) : -1;
      if (gap > 0 && gap < 220) cap = Math.min(cap, Math.sqrt(sc.speed ** 2 + 2 * 7 * Math.max(0, gap - 18)));
    }
    // no overtaking under a caution (FCY, safety car, a yellow flag here): follow instead
    const caution = this.rc.course !== 'green' || this.inYellow(this.localTracker?.players.get(r.id)?.progressS ?? -1e9);
    b.ai.applyTraffic(view, caution, FIXED_DT);
    return cap;
  }

  private snapshotBots(): void {
    for (const r of this.remotes.values()) {
      const b = r.bot;
      if (!b) continue;
      const t = b.vehicle.body.translation();
      const q = b.vehicle.body.rotation();
      b.prevPos.copy(b.currPos);
      b.prevRot.copy(b.currRot);
      b.currPos.set(t.x, t.y, t.z);
      b.currRot.set(q.x, q.y, q.z, q.w);
    }
  }

  private sampleBots(serverNow: number): void {
    for (const r of this.remotes.values()) {
      const b = r.bot;
      if (!b) continue;
      const s = b.pending[b.pendingCount];
      let f = fillState(s, b.vehicle, serverNow, this.headlightsOn);
      if (b.resetFlagSamples > 0) {
        f |= FLAG_RESET;
        b.resetFlagSamples--;
      }
      // track limits, judged here like a player's (the server only sees the flag)
      b.hint = nearestCenterlineIndex(this.trackData, s.px, s.py, s.pz, b.hint, 30);
      const lat = lateralAt(this.trackData, b.hint, s.px, s.pz);
      const wasOff = b.limits.offTrack;
      if (b.limits.update(1 / STATE_HZ, beyondLimitsNow(b.vehicle, this.trackData, b.hint, lat))) f |= FLAG_OFF_TRACK;
      if (import.meta.env.DEV && b.limits.offTrack && !wasOff) {
        const edge = lat >= 0 ? this.trackData.widthL[b.hint] : this.trackData.widthR[b.hint];
        const surf = b.vehicle.wheels.map((w) => (w.contact ? w.surface : '-')).join(',');
        console.debug(
          `[limits] ${this.names.get(r.id)} at ${this.trackData.cumS[b.hint].toFixed(0)} m (index ${b.hint}) lateral ${lat.toFixed(1)} edge ${edge.toFixed(1)} wheels ${surf}`,
        );
      }
      if (this.recentlyHit(r.id)) f |= FLAG_HIT;
      s.flags = f;
      this.localTracker?.ingest(r.id, s.t, s.px, s.py, s.pz, (f & FLAG_RESET) !== 0, undefined, (f & FLAG_OFF_TRACK) !== 0, (f & FLAG_HIT) !== 0);
      if (++b.pendingCount >= STATES_PER_PACKET) {
        const len = encodeBotStates(this.sendBuf, r.slot, b.seq++, b.pending, b.pendingCount);
        this.conn.sendBinary(this.sendBuf, len);
        b.pendingCount = 0;
      }
    }
  }

  /** Touched by another car in the last second (FLAG_HIT: the tracker waives what follows a hit). */
  private recentlyHit(id: string): boolean {
    return performance.now() - (this.hitAt.get(id) ?? -1e9) < 1000;
  }

  /** Store the body pose after a physics step (for render interpolation). */
  private snapshotPose(): void {
    const t = this.vehicle.body.translation();
    const r = this.vehicle.body.rotation();
    this.currPos.set(t.x, t.y, t.z);
    this.currRot.set(r.x, r.y, r.z, r.w);
  }

  private applyPose(alpha: number): void {
    const o = this.myVisual.object;
    o.position.lerpVectors(this.prevPos, this.currPos, alpha);
    o.quaternion.slerpQuaternions(this.prevRot, this.currRot, alpha);
    o.updateMatrixWorld();
  }

  /** Contact force events → damage on my car. */
  private drainContacts(): void {
    const myHandle = this.vehicle.collider.handle;
    this.events.drainContactForceEvents((e) => {
      // a bot of mine against a wall: its damage, as for my car (it then pits for repairs: updateBotPits)
      const bot = this.botByCollider.get(e.collider1()) ?? this.botByCollider.get(e.collider2());
      if (bot?.bot) {
        const own = bot.bot.vehicle.collider.handle;
        const other = e.collider1() === own ? e.collider2() : e.collider1();
        if (this.track.surfaceOf(other) === 'wall') {
          const dir = e.maxForceDirection();
          const sign = e.collider1() === own ? -1 : 1;
          this.botImpact(bot, e.totalForceMagnitude() * FIXED_DT, dir.x * sign, dir.y * sign, dir.z * sign);
        }
      }
      if (e.collider1() !== myHandle && e.collider2() !== myHandle) return;
      // only walls and barriers damage the car; touching the road or grass never does
      const other = e.collider1() === myHandle ? e.collider2() : e.collider1();
      // (with the contact rule, other cars too: a box that can't give way hits harder than a car that would, so less)
      const car = this.carColliders.has(other);
      if (!car && this.track.surfaceOf(other) !== 'wall') return;
      const impulse = e.totalForceMagnitude() * FIXED_DT * (car ? 0.6 : 1);
      // rubbing a wall: the scrape, for as long as the contact lasts
      if (!car && this.vehicle.telemetry.speed > 2) this.snd?.scrape(impulse / (this.vehicle.mass * 7));
      const dir = e.maxForceDirection();
      // force on us points away from the obstacle: the hit came from the opposite side
      const sign = e.collider1() === myHandle ? -1 : 1;
      this.impactDamage(impulse, dir.x * sign, dir.y * sign, dir.z * sign, car);
    });
  }

  /** A hit on a bot of mine: damage (the same model as mine), dents, less power with a damaged engine. */
  private botImpact(r: Remote, impulse: number, fx: number, fy: number, fz: number): void {
    const b = r.bot;
    if (!b) return;
    const q = b.vehicle.body.rotation();
    _q1.set(q.x, q.y, q.z, q.w).invert();
    _v1.set(fx, fy, fz).applyQuaternion(_q1);
    const res = r.damage.impact(impulse, -_v1.x, -_v1.z, b.vehicle.mass);
    if (!res) return;
    b.vehicle.drivetrain.powerScale = r.damage.powerScale;
    if (res.zone < 4) r.visual.dent(zonePoint(res.zone, r.entry, _v1), zoneDir(res.zone, _v2), res.amount * 2);
  }

  /** A hit on my car: `impulse` (N·s) pushing it along (fx, fy, fz) (world, unit). Damage, dents, sound, rumble. */
  private impactDamage(impulse: number, fx: number, fy: number, fz: number, car = false): void {
    _v1.set(fx, fy, fz);
    _q1.copy(this.currRot).invert();
    _v1.applyQuaternion(_q1);
    const flats = this.damage.punctured.filter(Boolean).length;
    const res = this.damage.impact(impulse, -_v1.x, -_v1.z, this.vehicle.mass);
    if (res) {
      this.incident(car ? 4 : 2);
      if (this.damage.punctured.filter(Boolean).length > flats) {
        this.flash(t('Puncture! Bring it back to the pits'), 3500);
        this.snd?.impact(1);
        this.radio?.say('puncture', 3, { key: 'damage', cooldown: 6 });
      } else {
        const sev = Math.min(1, impulse / (this.vehicle.mass * 7));
        const z = this.damage.zones;
        const line =
          sev > 0.85
            ? 'big_crash'
            : z[4] > 0.25 && res.zone <= 1
              ? 'damage_engine'
              : Math.max(...this.damage.corners) > 0.15
                ? 'damage_susp'
                : res.zone === 0 && z[0] > 0.15
                  ? 'damage_front'
                  : res.zone === 1 && z[1] > 0.15
                    ? 'damage_rear'
                    : null;
        if (line) this.radio?.say(line, 2, { key: 'damage', cooldown: 20, ttl: 5 });
      }
      this.snd?.impact(Math.min(1, impulse / (this.vehicle.mass * 7)));
      rumble(impulse / (this.vehicle.mass * 5));
      const local = _v2.set(-_v1.x, 0, -_v1.z).normalize();
      const p = boxPoint(local, this.vehicle.car, _v1);
      this.myVisual.dent(p, local.clone().negate(), res.amount * 2);
      // sparks and debris where it hit, and the driver's head thrown away from the hit
      const severity = Math.min(1, impulse / (this.vehicle.mass * 7));
      const world = p.clone().applyQuaternion(this.currRot).add(this.currPos);
      const wh = this.vehicle.wheels;
      const groundY = wh.reduce((a, w) => a + w.cpy, 0) / wh.length;
      this.crashFx.hit(world, severity, _carVel, _v3.set(fx, 0, fz), groundY, new THREE.Color(this.myVisual.entry.color));
      this.cockpit.jolt(-local.x * severity * 0.9, severity * 0.25, -local.z * severity * 0.9);
      this.vehicle.drivetrain.powerScale = this.damage.powerScale;
    }
  }

  private sampleState(serverNow: number): void {
    const v = this.vehicle;
    const s = this.pending[this.pendingCount];
    let f = fillState(s, v, serverNow, this.headlightsOn);
    if (this.damage.zones[4] > 0.55) f |= FLAG_SMOKE;
    if (this.resetFlagSamples > 0) {
      f |= FLAG_RESET;
      this.resetFlagSamples--;
    }
    // track limits: all four wheels off, or well past the edge line
    _v1.set(0, 0, 1).applyQuaternion(this.currRot);
    this.track.locate(s.px, s.py, s.pz, _v1.x, _v1.z, this.loc);
    if (this.limits.update(1 / STATE_HZ, beyondLimitsNow(v, this.trackData, this.loc.index, this.loc.lateral))) f |= FLAG_OFF_TRACK;
    if (this.recentlyHit(this.me)) f |= FLAG_HIT;
    s.flags = f;
    // mirror the server's gate logic locally (resets, the live delta and instant track-limit warnings)
    const ev = this.trackerEvents;
    ev.length = 0;
    this.localTracker?.ingest(this.me, s.t, s.px, s.py, s.pz, (f & FLAG_RESET) !== 0, ev, (f & FLAG_OFF_TRACK) !== 0, (f & FLAG_HIT) !== 0);
    this.updateLapDelta(s.t, ev);
    this.pendingCount++;
    if (this.pendingCount >= STATES_PER_PACKET) {
      const len = encodeClientStates(this.sendBuf, this.seq++, this.pending, this.pendingCount);
      this.conn.sendBinary(this.sendBuf, len);
      this.pendingCount = 0;
    }
    // low-frequency visual damage sync
    if (this.damage.version !== this.damageVersionSent && serverNow - this.lastDamageSent > 1000) {
      this.damageVersionSent = this.damage.version;
      this.lastDamageSent = serverNow;
      this.conn.sendJson({ t: 'damage', zones: Array.from(this.damage.zones, (z) => Math.round(z * 100) / 100) });
    }
  }

  /** Live delta to my best valid lap, driven by the local mirror of the lap logic (no network delay). */
  private updateLapDelta(nowMs: number, ev: RaceEvent[]): void {
    const tr = this.localTracker?.players.get(this.me);
    if (!tr) return;
    this.lapDelta ??= new LapDelta(this.trackData.length);
    this.lapTrace ??= new LapTrace(this.trackData.length);
    const d = this.lapDelta;
    const trace = this.lapTrace;
    for (const e of ev) {
      if (e.type === 'lap') {
        this.lastTrace = e.valid && !e.outLap ? trace.encode() : null;
        trace.start();
        if (e.valid && e.best) d.commitBest();
        this.ghost.lapEnded(e.valid && e.best);
        if (e.valid && e.best) this.ensureGhostVisual();
        d.start();
      } else if (e.type === 'penalty' && e.playerId === this.me && e.ms === 0) {
        // the lap deleted (practice / qualifying), a warning, or off without gaining anything
        const gained = e.gainMs ? t(' (gained {s} s)', { s: (e.gainMs / 1000).toFixed(1) }) : '';
        this.flash(
          e.contact
            ? t('Hit by another car: no penalty')
            : e.invalidated
              ? e.reason === 'reset'
                ? t('Reset: lap time deleted')
                : e.gainMs || e.reason === 'shortcut'
                  ? t('Corner cut: lap time deleted') + gained
                  : t('Track limits: lap time deleted')
              : e.blackWhite
                ? t('Black and white flag: track limits, last warning')
                : e.warning
                  ? t('Track limits: warning {n} of {max}', { n: e.warning, max: PENALTY.limitsWarnings })
                  : t('Off track: lost time, no strike'),
          e.invalidated || e.blackWhite ? 3200 : 2200,
        );
        if (e.warning || e.invalidated) this.snd?.chime('invalid');
        if (!e.contact && (e.warning || e.invalidated || e.blackWhite)) this.incident(1);
        if (e.invalidated) this.radio?.say('lap_deleted', 2, { key: 'limits', cooldown: 15 });
        else if (e.warning || e.blackWhite) this.radio?.say('limits_warning', 1, { key: 'limits', cooldown: 15 });
      } else if (e.type === 'penalty' && e.playerId === this.me) {
        const s = (e.ms / 1000).toFixed(0);
        this.flash(
          e.gainMs !== undefined
            ? t('Left the track and gained an advantage: +{s} s', { s }) + t(' (gained {g} s)', { g: (e.gainMs / 1000).toFixed(1) })
            : e.reason === 'track-limits'
              ? t('Track limits: +{s} s', { s })
              : e.reason === 'reset'
                ? t('Reset: +{s} s penalty', { s })
                : t('Shortcut: +{s} s penalty', { s }),
          3200,
        );
        this.snd?.chime('invalid');
        this.radio?.say('penalty_time', 2, { key: 'penalty', cooldown: 8 });
      }
    }
    if (tr.passed < 0 || tr.laps === 0) {
      this.liveDelta = null;
      return;
    }
    const lapDist = tr.raceDist - tr.laps * this.trackData.length;
    const lapMs = nowMs - tr.lapStartMs;
    if (!tr.outLap && !tr.inPit) {
      this.ghost.record(lapMs, this.currPos, this.currRot);
      const v = this.vehicle;
      trace.record(
        lapDist,
        lapMs,
        this.currPos.x,
        this.currPos.z,
        v.telemetry.speed,
        v.pedals.throttle,
        v.pedals.brake,
        v.steerAngle / v.maxSteer,
        v.telemetry.gear,
      );
    } else this.ghost.abortLap();
    d.record(lapDist, lapMs);
    this.liveDelta = d.delta(lapDist, lapMs);
  }

  private updateRemote(r: Remote, serverNow: number, dt: number): void {
    if (r.bot) {
      this.updateLocalBot(r, r.bot, dt);
      return;
    }
    // driving: where the car is now (both drivers of a fight see the same order); watching: smooth, in the past
    const s = r.buffer.sample(serverNow, dt, this.spectator ? INTERP_DELAY_MS : 0);
    if (!s) return;
    const o = r.visual.object;
    o.position.set(s.px, s.py, s.pz);
    r.vel.set(s.vx, s.vy, s.vz);
    o.quaternion.set(s.qx, s.qy, s.qz, s.qw);
    for (let i = 0; i < 4; i++) SUSP[i] = s.susp[i] - 0.02;
    r.visual.setPose(s.steer, s.rotF, s.rotR, SUSP);
    r.visual.setLights((s.flags & FLAG_BRAKE) !== 0, (s.flags & FLAG_HEADLIGHTS) !== 0, this.env.night);
    r.visual.updateSmoke(dt, (s.flags & FLAG_SMOKE) !== 0 ? Math.max(0.6, r.damage.zones[4]) : 0, this.scene);
    // ghost: fade out when very close to the camera so it never blocks the cockpit view
    const d = o.position.distanceTo(_camPos);
    const fade = this.cinematic || this.contact || (this.spectator && r.id === this.specTarget) ? 1 : THREE.MathUtils.clamp((d - 2.5) / 6, 0.15, 1);
    r.visual.setOpacity(s.staleMs > 5000 ? 0.35 : r.rejoinAt && this.contact ? 0.45 : fade);
    o.updateMatrixWorld();
  }

  private updateLocalBot(r: Remote, b: LocalBot, dt: number): void {
    const v = b.vehicle;
    const o = r.visual.object;
    const alpha = this.acc / FIXED_DT;
    o.position.lerpVectors(b.prevPos, b.currPos, alpha);
    const lv = v.body.linvel();
    r.vel.set(lv.x, lv.y, lv.z);
    o.quaternion.slerpQuaternions(b.prevRot, b.currRot, alpha);
    o.position.y += b.lift;
    for (let i = 0; i < 4; i++) SUSP[i] = Math.max(0, Math.min(0.25, v.wheels[i].compression)) - 0.02;
    r.visual.setPose(v.steerAngle, v.wheels[0].angle, v.wheels[2].angle, SUSP);
    r.visual.setLights(v.pedals.brake > 0.1 && !v.reverse, this.headlightsOn, this.env.night);
    r.visual.updateSmoke(dt, 0, this.scene);
    const d = o.position.distanceTo(_camPos);
    r.visual.setOpacity(b.rejoinAt && this.contact ? 0.45 : this.cinematic || this.contact ? 1 : THREE.MathUtils.clamp((d - 2.5) / 6, 0.15, 1));
    o.updateMatrixWorld();
  }

  /** Session clock: time left until the chequered flag (the flag falls at start + session length). */
  private sessionText(serverNow: number): string {
    if (this.race.kind === 'race') {
      if (this.finishedMs !== null) return t('FINISHED');
      const flag = this.standings.some((x) => x.finishedMs !== null);
      if (flag) return t('CHEQUERED FLAG · LAST LAP');
      // a timed race: the clock, then the leader's last lap
      const ms = this.race.raceMs ?? 0;
      if (ms > 0) {
        const left = (this.startAt ?? 0) + ms - Math.max(serverNow, this.startAt ?? serverNow);
        return this.startAt !== null && left <= 0 ? t('TIME UP · LEADER ON THE LAST LAP') : t('TIME LEFT {clock}', { clock: fmtClock(left) });
      }
      return t('LAP {n}/{max}', { n: Math.min(this.myLaps + 1, this.race.laps), max: this.race.laps });
    }
    if (this.finishedMs !== null) return t('SESSION COMPLETE');
    if (this.startAt === null) return t('TIME LEFT {clock}', { clock: fmtClock(this.race.sessionMs) });
    const left = this.startAt + this.race.sessionMs - Math.max(serverNow, this.startAt);
    return this.flagged || left <= 0 ? t('CHEQUERED FLAG · LAST LAP') : t('TIME LEFT {clock}', { clock: fmtClock(left) });
  }

  /**
   * The radio's ear on the session, every frame: a call when something changes (flags, the pit window, fuel, tyres,
   * rain, the clock, rivals pitting, a new leader) and the spotter's "car left / right / three wide / clear".
   */
  private radioFrame(serverNow: number, flag: string, flagText: string, fuelLow: boolean): void {
    const r = this.radio;
    if (!r || this.spectator || this.startAt === null) return;
    const rs = this.rs;
    const v = this.vehicle;
    const racing = serverNow >= this.startAt && this.finishedMs === null;
    if (!rs.checked && this.startAt - serverNow < 12000) {
      rs.checked = true;
      r.say('radio_check', 1, { ttl: 10 });
    }
    if (!racing) return;
    if (flag !== rs.flag) {
      const prev = rs.flag;
      rs.flag = flag;
      const line =
        flag === 'sc'
          ? flagText === t('SAFETY CAR IN THIS LAP')
            ? 'sc_in'
            : 'sc'
          : flag === 'fcy'
            ? 'fcy'
            : flag === 'yellow'
              ? 'yellow'
              : flag === 'blue'
                ? 'blue'
                : flag === 'green' && (prev === 'sc' || prev === 'fcy')
                  ? 'green'
                  : flag === 'meatball'
                    ? 'box_this_lap'
                    : null;
      if (line) r.say(line, line === 'yellow' || line === 'blue' ? 2 : 3, { key: `flag-${line}`, cooldown: line === 'yellow' ? 25 : 12, ttl: 4 });
    }
    const due = this.driverChangeState() === 'due';
    if (due && !rs.pitDue) r.say('pit_window_open', 2, { ttl: 10 });
    rs.pitDue = due;
    if (fuelLow && !rs.fuelLow) r.say('fuel_low', 2, { ttl: 10 });
    rs.fuelLow = fuelLow;
    const crit = v.fuelL !== null && this.fuelPerLap > 0 && v.fuelL < this.fuelPerLap * 0.9;
    if (crit && !rs.fuelCrit) r.say('fuel_critical', 3, { ttl: 10 });
    rs.fuelCrit = crit;
    // tyres: cold a minute in, overheating any time
    const temps = v.wheels.map((w) => w.temp);
    const avg = temps.reduce((a, b) => a + b, 0) / 4;
    if (!rs.tyresCold && serverNow - this.startAt > 60000 && avg < 55 && v.telemetry.speed > 25) {
      rs.tyresCold = true;
      r.say('tyres_cold', 1, { ttl: 8 });
    }
    if (Math.max(...temps) > 115) r.say('tyres_hot', 1, { cooldown: 120, ttl: 8 });
    if (v.wheels.some((w) => w.wear > 0.7)) r.say('tyres_worn', 1, { cooldown: 300, ttl: 10 });
    // rain
    const wet = this.weather.rain > 0.2;
    if (wet && !rs.rain) r.say('rain_now', 2, { cooldown: 120, ttl: 10 });
    if (!wet && rs.rain && this.weather.rain < 0.03) r.say('drying', 1, { cooldown: 120, ttl: 10 });
    rs.rain = wet ? true : this.weather.rain < 0.03 ? false : rs.rain;
    const ch = this.race.weather.change;
    if (ch && (ch.to === 'light_rain' || ch.to === 'heavy_rain') && !wet) {
      const inS = (this.startAt + ch.atSec * 1000 - serverNow) / 1000;
      if (inS > 60 && inS < 240) r.say('rain_coming', 1, { cooldown: 600, ttl: 10 });
    }
    // the clock: 20, 10 and 5 minutes left in a timed session
    const total = this.race.kind === 'race' ? (this.race.raceMs ?? 0) : this.race.sessionMs;
    if (total > 0) {
      const left = this.startAt + total - serverNow;
      for (const m of [20, 10, 5])
        if (left < m * 60000 && left > m * 60000 - 20000 && total > m * 60000 && !rs.mins.has(m)) {
          rs.mins.add(m);
          r.say(`min${m}`, 1, { ttl: 15 });
        }
    }
    // rivals: the cars either side in the classification pitting, a new leader (from lap 3)
    if (this.race.kind === 'race') {
      const i = this.standings.findIndex((x) => x.id === this.me);
      const ahead = i > 0 ? this.standings[i - 1] : null;
      const behind = i >= 0 ? this.standings[i + 1] : null;
      if (ahead?.inPit && rs.aheadPit !== ahead.id) r.say('car_ahead_pits', 1, { ttl: 6 });
      rs.aheadPit = ahead?.inPit ? ahead.id : '';
      if (behind?.inPit && rs.behindPit !== behind.id) r.say('car_behind_pits', 1, { ttl: 6 });
      rs.behindPit = behind?.inPit ? behind.id : '';
      const lead = this.standings[0]?.id ?? '';
      if (rs.leader && lead && lead !== rs.leader && lead !== this.me && this.myLaps >= 3) r.say('new_leader', 1, { ttl: 6 });
      rs.leader = lead;
    }
    // the spotter: someone alongside (racing speed only, not in the pit lane)
    const L = this.spot.left && v.telemetry.speed > 12 && !this.pit?.inLane;
    const R = this.spot.right && v.telemetry.speed > 12 && !this.pit?.inLane;
    if (L && R && !(rs.spotL && rs.spotR)) r.say('three_wide', 3, { key: 'spot', cooldown: 2, ttl: 1 });
    else if (L && !rs.spotL && !R) r.say('car_left', 3, { key: 'spot', cooldown: 2, ttl: 1 });
    else if (R && !rs.spotR && !L) r.say('car_right', 3, { key: 'spot', cooldown: 2, ttl: 1 });
    else if (!L && !R && (rs.spotL || rs.spotR)) r.say('clear', 3, { key: 'spot-clear', cooldown: 3, ttl: 1 });
    rs.spotL = L;
    rs.spotR = R;
  }

  /** At the line, in a race: the start, the position, the gap to the nearest car and its trend, the last lap. */
  private radioLap(): void {
    const r = this.radio;
    if (!r || this.race.kind !== 'race') return;
    const rs = this.rs;
    const pos = this.standings.findIndex((x) => x.id === this.me) + 1;
    if (!rs.startPos) rs.startPos = this.race.grid.indexOf(this.me) + 1;
    if (this.myLaps === 2 && pos > 0 && rs.startPos && pos < rs.startPos) r.say('good_start', 1, { ttl: 8 });
    if (pos > 0 && pos <= 24 && (pos !== rs.lastPos || this.myLaps % 3 === 0)) r.say(`pos_${pos}`, 1, { key: 'pos', cooldown: 20, ttl: 8 });
    rs.lastPos = pos;
    // the nearest car on the road within 10 s, and whether the gap is coming down
    const a = this.spot.aheadS;
    const b = this.spot.behindS;
    if (a !== null && a < 10 && (b === null || a <= b)) {
      if (rs.gapAhead !== null && rs.gapAhead - a > 0.3) r.say('catching', 1, { key: 'trend', cooldown: 40, ttl: 8 });
      r.say(`ahead_${Math.max(1, Math.min(20, Math.round(a * 2)))}`, 1, { key: 'gap', cooldown: 25, ttl: 8 });
    } else if (b !== null && b < 10) {
      if (rs.gapBehind !== null && rs.gapBehind - b > 0.3) r.say('losing', 1, { key: 'trend', cooldown: 40, ttl: 8 });
      r.say(`behind_${Math.max(1, Math.min(20, Math.round(b * 2)))}`, 1, { key: 'gap', cooldown: 25, ttl: 8 });
    }
    rs.gapAhead = a;
    rs.gapBehind = b;
    if (!this.race.raceMs && this.race.laps > 1 && this.myLaps === this.race.laps) r.say('last_lap', 2, { ttl: 10 });
  }

  /** Pit lane: limiter, pit-in/out for the lap logic, the service box. */
  private updatePit(serverNow: number): void {
    const pit = this.pit;
    if (!pit || this.startAt === null || serverNow < this.startAt) return;
    const v = this.vehicle;
    const edge = this.loc.lateral >= 0 ? this.trackData.widthL[this.loc.index] : this.trackData.widthR[this.loc.index];
    const ev = pit.update(this.currPos.x, this.currPos.z, Math.abs(this.loc.lateral) - (edge ?? 6), v.telemetry.speed);
    if (ev === 'enter') {
      this.radio?.say('pit_limiter', 2, { cooldown: 30, ttl: 3 });
      this.conn.sendJson({ t: 'pit', in: true });
      this.localTracker?.pitIn(this.me, serverNow);
      this.flash(t('Pit lane · limiter {n} km/h · stop in the yellow box for service', { n: pit.lane.speedLimitKmh }), 4000);
    } else if (ev === 'exit') {
      this.conn.sendJson({ t: 'pit', in: false });
      this.localTracker?.pitOut(this.me, this.trackData.pitLane?.exitS ?? 0, serverNow);
      this.closePitMenu();
      this.flash(this.flagged ? t('Session over') : t('Out lap: bring the tyres up to temperature'), 3000);
    } else if (ev === 'box' && !this.pitHold && this.finishedMs === null) {
      this.openPitMenu();
    }
    // service running
    const sv = this.service;
    if (sv && this.pitMenu) {
      const now = performance.now();
      const secs = (now - sv.start) / 1000;
      while (sv.fired < sv.events.length && sv.events[sv.fired].at <= secs) this.stopEvent(sv.events[sv.fired++], this.vehicle, sv.plan, true);
      stopPose(sv.events, secs, STOP_POSE);
      this.myVisual.wheelOut.set(STOP_POSE.wheelOut);
      this.jackLift = STOP_POSE.lift;
      const u = (now - sv.start) / (sv.end - sv.start);
      this.pitMenu.setProgress(u, Math.max(0, (sv.end - now) / 1000), secs);
      if (u >= 1) this.finishService(sv.plan);
    }
    this.pitMenu?.setClock(this.sessionText(serverNow));
  }

  private openPitMenu(): void {
    const v = this.vehicle;
    this.pitHold = true;
    v.frozen = true;
    const wear = v.wheels.map((w) => w.wear);
    const avgWear = wear.reduce((a, b) => a + b, 0) / 4;
    // the race: fuel to the finish (and a lap more); the mandatory stop when the window is open
    const lapsLeft = this.race.kind === 'race' ? Math.max(0, this.raceLaps - this.myLaps) : null;
    const fuelNeed = lapsLeft !== null ? (lapsLeft + 1) * this.fuelPerLap : null;
    const fuelAdd = v.fuelL !== null && fuelNeed !== null ? Math.ceil(Math.min(FUEL.tankL - v.fuelL, Math.max(0, fuelNeed - v.fuelL))) : 0;
    const driver = this.driverChangeState();
    this.pitMenu = new PitMenu(
      {
        current: v.compound.id,
        wear,
        temps: v.wheels.map((w) => w.temp),
        zones: this.damage.zones,
        wetness: this.weather.wetness,
        plan: (() => {
          const plan = defaultPlan(this.damage.zones, avgWear, v.compound.id, this.weather.wetness, fuelAdd, driver === 'due');
          // a puncture: new tyres whatever their wear
          if (this.damage.punctured.some(Boolean) && !plan.tyres) plan.tyres = v.compound.id;
          return plan;
        })(),
        fuel: v.fuelL === null ? null : { litres: v.fuelL, tank: FUEL.tankL, perLap: this.fuelPerLap, need: fuelNeed },
        driverChange: driver,
      },
      (plan, seconds) => {
        const now = performance.now();
        this.service = { plan, start: now, end: now + seconds * 1000, events: stopTimeline(plan, this.damage.zones), fired: 0 };
      },
      () => this.releaseFromBox(),
    );
    this.hud.el.append(this.pitMenu.el);
  }

  private finishService(plan: ServicePlan): void {
    const v = this.vehicle;
    if (plan.tyres) {
      v.fitTyres(COMPOUNDS[plan.tyres], v.ambientC + 12);
      this.damage.tyresChanged();
      v.weatherGrip = compoundGrip(v.compound, this.weather.wetness, this.weather.rain);
    }
    // dents are visual: reset them with any bodywork repair, even if the damage value had already reached zero
    if (plan.body) this.myVisual.resetDamage();
    if (plan.fuelL > 0 && v.fuelL !== null) v.setFuel(v.fuelL + plan.fuelL);
    if (this.damage.repair({ body: plan.body, suspension: plan.suspension, engine: plan.engine })) {
      v.drivetrain.powerScale = this.damage.powerScale;
      this.conn.sendJson({ t: 'damage', zones: Array.from(this.damage.zones, (z) => Math.round(z * 100) / 100) });
      this.damageVersionSent = this.damage.version;
    }
    this.flash(t('Service complete · GO!'), 2500);
    this.releaseFromBox();
  }

  private releaseFromBox(): void {
    if (this.service) {
      this.radio?.say('pit_go', 3, { ttl: 3 });
      this.rs.tyresCold = false;
    }
    this.service = null;
    this.jackLift = 0;
    this.myVisual.wheelOut.fill(0);
    this.closePitMenu();
    this.pitHold = false;
    if (this.startAt !== null && this.conn.serverNow() >= this.freezeUntil) this.vehicle.frozen = false;
  }

  private closePitMenu(): void {
    this.pitMenu?.dispose();
    this.pitMenu = null;
  }

  /**
   * A moment of a pit stop: its sound (left wheels on the left), and a new tyre as it goes on, so the tyre gauges
   * change wheel by wheel with the crew.
   */
  private stopEvent(e: StopEvent, v: Vehicle, plan: ServicePlan, audible: boolean): void {
    if (e.kind === 'wheelOn' && plan.tyres) {
      v.fitWheel(e.wheel, COMPOUNDS[plan.tyres], v.ambientC + 12);
      v.weatherGrip = compoundGrip(v.compound, this.weather.wetness, this.weather.rain);
    }
    if (!audible || e.kind === 'wheelOff' || e.kind === 'wheelOn') return;
    const pan = e.kind === 'gunOff' || e.kind === 'gunOn' ? (e.wheel % 2 === 0 ? -0.7 : 0.7) : 0;
    this.snd?.pitEvent(e.kind, pan);
  }

  /**
   * The crews: mine works to my stop's timeline; a bot's (when I run it) to its own; anyone else's car standing in
   * its box gets its crew round it; the rest wait in front of their garages.
   */
  private updateCrews(dt: number): void {
    const crews = this.crews;
    if (!crews) return;
    const work = this.crewWork;
    work.length = this.crewPool.length;
    work.fill(null);
    const set = (id: string, obj: THREE.Object3D, entry: CarEntry, u: number, events: StopEvent[] | null) => {
      const i = this.crewOf.get(id);
      if (i === undefined) return;
      const w = this.crewPool[i];
      w.car = { pos: obj.position, quat: obj.quaternion, entry };
      w.u = u;
      w.events = events;
      work[i] = w;
    };
    const now = performance.now();
    if (this.pitHold && !this.spectator)
      set(this.me, this.myVisual.object, this.vehicle.car, this.service ? (now - this.service.start) / 1000 : 0, this.service?.events ?? null);
    for (const r of this.remotes.values()) {
      const b = r.bot;
      if (b) {
        if (b.serviceEnd > 0 || b.ai.atBox) set(r.id, r.visual.object, r.entry, (now - b.serviceStart) / 1000, b.serviceEvents);
        continue;
      }
      const i = this.crewOf.get(r.id);
      if (i !== undefined && r.vel.lengthSq() < 0.4 && r.visual.object.position.distanceToSquared(this.crewCentre[i]) < 20)
        set(r.id, r.visual.object, r.entry, 0, null);
    }
    crews.update(dt, _camPos, work);
  }

  /** Slipstream for my car and the bots I simulate, from every car's position and velocity. */
  private updateWake(): void {
    const cars = this.wakeCars;
    cars.length = 0;
    for (const r of this.remotes.values()) if (r.visual.object.visible) cars.push({ pos: r.visual.object.position, vel: r.vel });
    cars.push({ pos: this.currPos, vel: _carVel });
    const apply = (v: Vehicle, pos: THREE.Vector3, vel: THREE.Vector3) => {
      const s = wakeStrength(
        pos,
        vel,
        cars.filter((c) => c.pos !== pos),
      );
      v.wake.strength += (s - v.wake.strength) * 0.2;
      // research: the follower loses drag in the wake and, right behind, some downforce (dirty air)
      v.wake.drag = 1 - 0.25 * v.wake.strength;
      v.wake.downforce = 1 - 0.15 * v.wake.strength;
    };
    apply(this.vehicle, this.currPos, _carVel);
    for (const r of this.remotes.values()) if (r.bot) apply(r.bot.vehicle, r.visual.object.position, r.vel);
  }

  /**
   * The blades' wind (the trees' breeze, WIND, in m/s; its direction from the session's seed, slowly veering), the
   * sun through them, and the cars nearest the camera pushing them aside.
   */
  private updateGrass(viewCam: THREE.Camera): void {
    const f = GRASS_FRAME;
    const t = WIND.time.value;
    const speed = 2.2 * WIND.strength.value;
    const dir = (this.race.seed % 628) / 100 + 0.35 * Math.sin(t / 47);
    f.time = t;
    f.windX = Math.cos(dir) * speed;
    f.windZ = Math.sin(dir) * speed;
    f.wet = this.weather.wetness;
    f.sunDir = this.env.sunDir;
    f.sunLight.copy(this.env.sun.color).multiplyScalar(this.env.sun.intensity * 0.3);
    f.camera = viewCam;
    // the cars nearest the camera (mine first): a fast car blows the grass flat, a slow one parts it
    const cars = f.cars;
    cars.length = 0;
    const add = (p: THREE.Vector3, v: THREE.Vector3) => {
      const d = p.distanceToSquared(_camPos);
      if (d > 90 * 90) return;
      const push = Math.min(1, 0.35 + Math.hypot(v.x, v.z) / 40);
      if (cars.length < GRASS_CARS) {
        const c = GRASS_CAR_POOL[cars.length];
        c.x = p.x;
        c.z = p.z;
        c.push = push;
        c.d = d;
        cars.push(c);
        return;
      }
      let far = 0;
      for (let i = 1; i < cars.length; i++) if (cars[i].d > cars[far].d) far = i;
      if (cars[far].d > d) {
        const o = cars[far];
        o.x = p.x;
        o.z = p.z;
        o.push = push;
        o.d = d;
      }
    };
    if (!this.spectator) add(this.currPos, _carVel);
    for (const r of this.remotes.values()) if (r.visual.object.visible) add(r.visual.object.position, r.vel);
    this.blades?.frame(f);
  }

  /** Load the ghost car's model the first time there is a best lap to show (not part of the loading screen). */
  private ensureGhostVisual(): void {
    if (this.ghostVisual || this.ghostLoading || !settings.ghost) return;
    this.ghostLoading = true;
    const entry = this.vehicle.car;
    void loadCarModel(this.cars.cars.find((c) => c.id === entry.id) ?? entry, () => {}, 3).then((model) => {
      const v = new CarVisual(entry, model, false);
      v.setOpacity(0.3);
      v.object.visible = false;
      this.scene.add(v.object);
      this.ghostVisual = v;
    });
  }

  private updateGhost(serverNow: number): void {
    const gv = this.ghostVisual;
    if (!gv) return;
    const tr = this.localTracker?.players.get(this.me);
    const on = settings.ghost && !!tr && !tr.outLap && !tr.inPit && this.finishedMs === null;
    if (!on || !tr || !this.ghost.pose(serverNow - tr.lapStartMs, gv.object.position, gv.object.quaternion)) {
      gv.object.visible = false;
      return;
    }
    gv.object.visible = true;
    // fade out when it overlaps your car, like the other ghosts
    gv.setOpacity(THREE.MathUtils.clamp((gv.object.position.distanceTo(_camPos) - 2.5) / 8, 0.05, 0.3));
    gv.object.updateMatrixWorld();
  }

  /** Engines, chassis noises and ambience, heard from the active camera (cockpit or cinematic). */
  private updateAudio(dt: number, viewCam: THREE.Camera): void {
    if (!this.snd) {
      if (IS_DEV && safeFlag('apexghost.noAudio')) return; // A/B performance tests
      const a = this.cb.audio();
      if (!a?.settled) return;
      this.snd = new SessionAudio(a, this.vehicle.car, this.trackData);
      // team radio off for now (see the import): this.radio stays null and every call to it does nothing
      // if (!this.spectator) this.radio = new TeamRadio(a, getLang() === 'es' ? 'es' : 'en');
    }
    this.radio?.update();
    viewCam.getWorldPosition(_lis);
    viewCam.getWorldQuaternion(_q1);
    _right.set(1, 0, 0).applyQuaternion(_q1);
    const others = this.otherCars;
    others.length = 0;
    for (const r of this.remotes.values()) {
      if (!r.visual.object.visible || (!r.bot && !r.buffer.hasData)) continue;
      const b = r.bot?.vehicle;
      others.push({
        key: r.id,
        entry: r.entry,
        pos: r.visual.object.position,
        vel: r.vel,
        rpm: b?.telemetry.rpm,
        load: b?.pedals.throttle,
        gearRatio: b ? Math.abs(b.drivetrain.ratio()) : undefined,
      });
    }
    this.snd.update(dt, {
      listener: _lis,
      right: _right,
      inCockpit: !this.cinematic && !this.spectator && !this.tvOn,
      myPos: this.currPos,
      myVel: _carVel,
      vehicle: this.vehicle,
      others,
      rain: this.weather.rain,
      day: 1 - this.env.night,
    });
  }

  /* -------------------------------------------------------- TV cameras --- */

  private tv: TvCameras | null = null;
  /** The TV view asked for while driving (T); watching starts on it (C switches to the chase camera). */
  private tvView = false;
  private specTv = true;
  private tvOn = false;
  private tvHint = -1;
  private readonly tvPos = new THREE.Vector3();
  private sightRay: RAPIER.Ray | null = null;

  private tvWanted(): boolean {
    if (this.spectator) return this.specTv;
    // after the chequered flag the broadcast takes over, as F1 / GT games show your in-lap
    return this.tvView || (this.finishedMs !== null && this.race.kind === 'race');
  }

  private toggleTv(): void {
    this.tvView = !this.tvView;
    this.tv?.reset();
    this.flash(t(this.tvView ? 'TV cameras' : { cockpit: 'Cockpit camera', chase: 'Chase camera', far: 'Far chase camera' }[settings.camera]), 1200);
  }

  /** Placed the first time they are wanted: a sightline check per tower against the circuit's collision. */
  private tvCameras(): TvCameras {
    if (this.tv) return this.tv;
    const ray = (this.sightRay ??= new RAPIER.Ray({ x: 0, y: 0, z: 0 }, { x: 1, y: 0, z: 0 }));
    const cast = (ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, max: number) => {
      ray.origin = { x: ox, y: oy, z: oz };
      ray.dir = { x: dx, y: dy, z: dz };
      const h = this.world.castRay(ray, max, true, RAPIER.QueryFilterFlags.EXCLUDE_DYNAMIC);
      return h ? h.timeOfImpact : null;
    };
    this.tv = new TvCameras(
      this.trackData,
      (ax, ay, az, bx, by, bz) => {
        const dx = bx - ax;
        const dy = by - ay;
        const dz = bz - az;
        const d = Math.hypot(dx, dy, dz) || 1;
        // the last metres are the road itself (a hit there is the target, not an obstacle); trees are not in the
        // collision world, the forest answers for them
        const hit = cast(ax, ay, az, dx / d, dy / d, dz / d, Math.max(0, d - 3));
        if (hit !== null) return hit;
        return this.track.forest?.blocks(ax, ay, az, bx, by, bz) ? d / 2 : null;
      },
      (x, z, fromY) => {
        const hit = cast(x, fromY, z, 0, -1, 0, 600);
        return hit === null ? null : fromY - hit;
      },
    );
    return this.tv;
  }

  /** The car the TV cameras follow: watching, the watched car; driving, yours. */
  private tvTarget(): { pos: THREE.Vector3; vel: THREE.Vector3; s: number } | null {
    if (!this.spectator) return { pos: this.currPos, vel: _carVel, s: this.loc.s };
    const r = this.remoteById(this.specTarget) ?? [...this.remotes.values()][0];
    if (!r) return null;
    const p = this.tvPos.copy(r.visual.object.position);
    this.tvHint = nearestCenterlineIndex(this.trackData, p.x, p.y, p.z, this.tvHint, 40);
    return { pos: p, vel: r.vel, s: progressAt(this.trackData, this.tvHint, p.x, p.z) };
  }

  /* ---------------------------------------------------------- spectator --- */

  private specTarget = '';

  private remoteById(id: string): Remote | undefined {
    for (const r of this.remotes.values()) if (r.id === id) return r;
    return undefined;
  }
  private readonly specCam = new THREE.PerspectiveCamera(62, 1, 0.1, 6000);

  /* ------------------------------------------------- outside driving camera --- */
  private readonly chaseCam = new THREE.PerspectiveCamera(60, 1, 0.1, 9000);
  private chaseYaw = 0;
  private chaseY = 0;
  private chaseInit = false;

  /** The camera you drive with: the seat or a chase camera (V / L3 / D-pad → / CAM cycle them). */
  private readonly pitCam = new THREE.PerspectiveCamera(38, 1, 0.1, 9000);
  private pitCamOn = false;
  private pitCamT = 0;

  /**
   * The pit stop's TV shot: low from the front three-quarter on the fast-lane side, the garage behind the car, a
   * slow drift around it while the crew works, as broadcasts frame a stop.
   */
  private updatePitCam(dt: number): void {
    const cam = this.pitCam;
    this.pitCamT += dt;
    if (!this.service || performance.now() - this.service.start < 50) this.pitCamT = 0;
    _v1.set(0, 0, 1).applyQuaternion(this.currRot);
    const fx = _v1.x;
    const fz = _v1.z;
    // the fast lane is away from the garage
    const away = this.pit && this.pit.index >= 0 ? this.pit.awayAt(this.pit.index) : [fz, -fx];
    const sideSign = away[0] * fz - away[1] * fx > 0 ? -1 : 1;
    const a = 0.62 - this.pitCamT * 0.025;
    const fwd = Math.cos(a) * 6.2;
    const side = Math.sin(a) * 6.2 * sideSign;
    cam.position.set(this.currPos.x + fx * fwd + fz * side, this.currPos.y + 1.15, this.currPos.z + fz * fwd - fx * side);
    cam.lookAt(this.currPos.x - fx * 0.4, this.currPos.y + 0.45, this.currPos.z - fz * 0.4);
    const aspect = window.innerWidth / Math.max(1, window.innerHeight);
    if (cam.aspect !== aspect) {
      cam.aspect = aspect;
      cam.updateProjectionMatrix();
    }
  }

  private driveCamera(): THREE.PerspectiveCamera {
    return settings.camera === 'cockpit' ? this.cockpit.camera : this.chaseCam;
  }

  private cycleCamera(): void {
    const i = CAMERA_MODES.indexOf(settings.camera);
    settings.camera = CAMERA_MODES[(i + 1) % CAMERA_MODES.length];
    saveSettings(settings);
    this.chaseInit = false;
    if (!this.cinematic) this.gfx.setCamera(this.driveCamera());
    this.flash(t({ cockpit: 'Cockpit camera', chase: 'Chase camera', far: 'Far chase camera' }[settings.camera]), 1200);
  }

  /**
   * Chase camera, as in GT / ACC: it trails the car's heading with a short lag (you see the car rotate into a
   * corner or step out in a slide), leans a little towards the direction of travel when sliding, pulls back and
   * widens slightly with speed, and smooths the height so kerbs and bumps don't shake the picture.
   * Look back puts it ahead of the car, looking back.
   */
  private updateChaseCam(dt: number, back: boolean): void {
    const o = this.myVisual.object;
    _v1.set(0, 0, 1).applyQuaternion(o.quaternion);
    const heading = Math.atan2(_v1.x, _v1.z);
    const speed = Math.hypot(_carVel.x, _carVel.z);
    let target = heading;
    if (speed > 8) {
      // in a slide, look partly along the path the car is really taking
      const travel = Math.atan2(_carVel.x, _carVel.z);
      const slip = Math.atan2(Math.sin(travel - heading), Math.cos(travel - heading));
      target = heading + THREE.MathUtils.clamp(slip, -0.6, 0.6) * 0.35;
    }
    const far = settings.camera === 'far';
    const cam = this.chaseCam;
    if (!this.chaseInit) {
      this.chaseYaw = target;
      this.chaseY = o.position.y;
      this.chaseInit = true;
    }
    const dYaw = Math.atan2(Math.sin(target - this.chaseYaw), Math.cos(target - this.chaseYaw));
    // the player's lag (Settings → Camera): more lag, a looser follow
    this.chaseYaw += dYaw * (1 - Math.exp((-dt * (far ? 4.5 : 6)) / Math.max(0.3, settings.chase.lag)));
    this.chaseY += (o.position.y - this.chaseY) * (1 - Math.exp(-dt * 7));
    const kmh = speed * 3.6;
    const fast = Math.min(1, kmh / 250);
    // framed as in GT7 / F1 25: the car in the lower third, the road and the next corner above it
    const dist = ((far ? 8.6 : 5.9) + fast * (far ? 1.1 : 0.8)) * settings.chase.distance;
    const height = (far ? 2.9 : 2.0) * settings.chase.height;
    const yaw = back ? this.chaseYaw + Math.PI : this.chaseYaw;
    const fx = Math.sin(yaw);
    const fz = Math.cos(yaw);
    // a touch of sideways sway with the cornering g (the camera lags the car into the corner)
    const side = THREE.MathUtils.clamp(dYaw * 2.2, -0.45, 0.45) * (back ? 0 : 1);
    this.chaseSide += (side - this.chaseSide) * (1 - Math.exp(-dt * 3));
    cam.position.set(o.position.x - fx * dist - fz * this.chaseSide, this.chaseY + height, o.position.z - fz * dist + fx * this.chaseSide);
    const ahead = far ? 9 : 10;
    cam.lookAt(o.position.x + fx * ahead, this.chaseY + (far ? 0.75 : 0.95), o.position.z + fz * ahead);
    const fov = (far ? 54 : 58) + fast * 7;
    if (Math.abs(cam.fov - fov) > 0.05 || cam.aspect !== window.innerWidth / window.innerHeight) {
      cam.fov = fov;
      cam.aspect = window.innerWidth / window.innerHeight;
      cam.updateProjectionMatrix();
    }
  }
  private chaseSide = 0;
  private specCamInit = false;

  /** ←/→ change car; 1–9 the car in that position. */
  private onSpectatorKey = (e: KeyboardEvent): void => {
    const have = new Set([...this.remotes.values()].map((r) => r.id));
    const ids = (this.standings.length ? this.standings.map((s) => s.id) : this.race.grid).filter((id) => have.has(id));
    if (!ids.length) return;
    let i = ids.indexOf(this.specTarget);
    if (e.code === 'KeyC' || e.code === 'KeyT') {
      this.specTv = !this.specTv;
      this.tv?.reset();
      this.flash(t(this.specTv ? 'TV cameras' : 'Chase camera'), 1200);
      return;
    }
    if (e.key === 'ArrowRight') i = (i + 1) % ids.length;
    else if (e.key === 'ArrowLeft') i = (i - 1 + ids.length) % ids.length;
    else if (/^[1-9]$/.test(e.key)) i = Math.min(ids.length - 1, Number(e.key) - 1);
    else return;
    this.specTarget = ids[i];
    this.specCamInit = false;
    this.tv?.reset();
  };

  /** Chase camera behind the watched car, smoothed. */
  private updateSpectatorCam(dt: number): void {
    const r = this.remoteById(this.specTarget) ?? [...this.remotes.values()][0];
    if (!r) return;
    const o = r.visual.object;
    _v1.set(0, 0, 1).applyQuaternion(o.quaternion);
    _v1.y = 0;
    _v1.normalize();
    _v2.copy(o.position).addScaledVector(_v1, -7.5);
    _v2.y += 2.6;
    const cam = this.specCam;
    cam.aspect = window.innerWidth / window.innerHeight;
    cam.updateProjectionMatrix();
    if (!this.specCamInit) {
      cam.position.copy(_v2);
      this.specCamInit = true;
    } else cam.position.lerp(_v2, 1 - Math.exp(-dt * 5));
    cam.lookAt(o.position.x + _v1.x * 4, o.position.y + 1, o.position.z + _v1.z * 4);
  }

  /** The HUD while watching: the session clock, the board around the watched car, its name and the minimap. */
  private updateSpectatorUi(serverNow: number, dt: number): void {
    const r = this.remoteById(this.specTarget);
    const st = this.standings.find((s) => s.id === this.specTarget);
    const name = this.names.get(this.specTarget) ?? '';
    if (this.standings.length) this.hud.setBoard(this.standings, this.specTarget, this.names);
    const nowMs = performance.now();
    if (nowMs > this.messageUntil) this.message = '';
    this.hud.update({
      speedMs: r ? r.vel.length() : 0,
      rpm: 0,
      redline: 1,
      limiter: 1,
      gear: 0,
      manual: false,
      lapLabel: st ? String(st.laps + 1) : '',
      lapPenaltyMs: st?.lapPenaltyMs ?? 0,
      liveDelta: null,
      position: st?.position ?? 0,
      total: this.race.grid.length,
      currentLapMs: 0,
      bestLapMs: st?.bestLapMs ?? null,
      lastLapMs: st?.lastLapMs ?? null,
      sectorDelta: null,
      damage: 0,
      wrongWay: false,
      abs: false,
      tc: false,
      message: this.message,
      sessionText: this.sessionText(serverNow),
      pitText: t('WATCHING · {name} · ←/→ change car', { name }),
      throttle: 0,
      brake: 0,
      steer: 0,
      compound: 'medium',
      tyreWear: [0, 0, 0, 0],
      brakeTemps: [0, 0, 0, 0],
      waterC: 0,
      oilC: 0,
      slipstream: 0,
      resetHint: false,
      tyreTemps: [0, 0, 0, 0],
      damageZones: [0, 0, 0, 0, 0, 0],
      flag: this.rc.course === 'sc' || this.rc.course === 'sc-in' ? 'sc' : this.rc.course === 'fcy' ? 'fcy' : '',
      flagText:
        this.rc.course === 'sc' || this.rc.course === 'sc-in'
          ? t('SAFETY CAR · NO OVERTAKING')
          : this.rc.course === 'fcy'
            ? t('FCY · {kmh} KM/H', { kmh: RACE_CONTROL.fcyKmh })
            : '',
      fuelText: '',
      fuelLow: false,
      fuel: null,
      headlights: this.headlightsOn,
    });
    this.mapTimer -= dt;
    if (this.mapTimer <= 0 && r) {
      this.mapTimer = 0.1;
      const dots = MAP_DOTS;
      dots.length = 0;
      for (const o of this.remotes.values()) {
        if (o === r || !o.visual.object.visible || (!o.bot && !o.buffer.hasData)) continue;
        dots.push({ x: o.visual.object.position.x, z: o.visual.object.position.z, me: false, color: o.entry.color });
      }
      _v1.set(0, 0, 1).applyQuaternion(r.visual.object.quaternion);
      this.hud.drawMap(dots, r.visual.object.position.x, r.visual.object.position.z, _v1.x, _v1.z);
    }
  }

  private updateRaceUi(serverNow: number, raceT: number, dt: number): void {
    if (this.spectator) {
      this.updateSpectatorUi(serverNow, dt);
      return;
    }
    const v = this.vehicle;
    const tel = v.telemetry;
    const p = this.currPos;
    // forward direction of the car on the ground plane
    _v1.set(0, 0, 1).applyQuaternion(this.currRot);
    this.track.locate(p.x, p.y, p.z, _v1.x, _v1.z, this.loc);
    const movingWrong = this.loc.dot < -0.45 && Math.abs(tel.forwardSpeed) > 4 && !v.reverse;
    this.wrongWayTime = movingWrong ? this.wrongWayTime + dt : 0;
    // stuck / upside-down hint
    _v2.set(0, 1, 0).applyQuaternion(this.currRot);
    const stuck = (tel.speed < 1 && raceT > 2000 && !v.frozen) || _v2.y < 0.3 || tel.airborne > 2;
    this.stuckTime = stuck ? this.stuckTime + dt : 0;

    const me = this.standings.find((s) => s.id === this.me);
    const position = me?.position ?? (this.race.slots[this.me] ?? 0) + 1;
    const nowMs = performance.now();
    if (nowMs > this.messageUntil) this.message = '';
    if (nowMs > this.sectorDeltaUntil) this.sectorDelta = null;
    const curLap = raceT < 0 ? 0 : this.finishedMs !== null ? 0 : serverNow - this.lapStartMs();
    const rcHud = this.raceControlHud(serverNow);
    this.radioFrame(serverNow, rcHud.flag, rcHud.flagText, rcHud.fuelLow);
    this.hud.update({
      speedMs: tel.speed,
      rpm: tel.rpm,
      redline: this.vehicle.specs.redlineRpm,
      limiter: this.vehicle.specs.limiterRpm,
      gear: tel.gear,
      manual: v.drivetrain.manual,
      lapLabel: this.finishedMs !== null ? t('FIN') : this.localTracker?.players.get(this.me)?.outLap !== false ? t('OUT') : String(this.myLaps + 1),
      lapPenaltyMs: this.myLaps > 0 && this.finishedMs === null ? (this.localTracker?.players.get(this.me)?.lapPenaltyMs ?? 0) : 0,
      lapInvalid: this.finishedMs === null && !!this.localTracker?.players.get(this.me)?.lapInvalid,
      liveDelta:
        this.myLaps > 0 && this.finishedMs === null && this.liveDelta !== null
          ? this.liveDelta + (this.localTracker?.players.get(this.me)?.lapPenaltyMs ?? 0)
          : null,
      position,
      total: this.race.grid.length,
      currentLapMs: curLap,
      bestLapMs: this.bestLap,
      lastLapMs: this.lapTimes.length ? this.lapTimes[this.lapTimes.length - 1] : null,
      sectorDelta: this.sectorDelta,
      damage: this.damage.total,
      wrongWay: this.wrongWayTime > 1.2,
      abs: tel.absActive,
      tc: tel.tcActive,
      message: this.message,
      sessionText: this.sessionText(serverNow),
      pitText: this.pitHold ? t('PIT BOX') : this.pit?.inLane ? t('PIT LANE · LIMITER {n}', { n: this.pit.lane.speedLimitKmh }) : '',
      compound: this.vehicle.compound.id,
      tyreWear: v.wheels.map((w) => w.wear),
      brakeTemps: v.wheels.map((w) => w.brakeTemp),
      waterC: v.waterC,
      oilC: v.oilC,
      slipstream: v.wake.strength,
      resetHint: this.stuckTime > 3,
      tyreTemps: v.wheels.map((w) => w.temp),
      damageZones: this.damage.zones,
      ...rcHud,
      headlights: this.headlightsOn,
      throttle: v.pedals.throttle,
      brake: v.pedals.brake,
      steer: v.steerAngle / v.maxSteer,
    });
    this.hud.updateDamage(this.damage, this.kb.held('damage'));
    if (raceT >= 0 && this.finishedMs === null) this.career.km += (tel.speed * dt) / 1000;
    this.dash?.update(dt, {
      gear: tel.gear,
      kmh: tel.speed * 3.6,
      rpm: tel.rpm,
      redline: this.vehicle.specs.redlineRpm,
      limiter: this.vehicle.specs.limiterRpm,
      lapMs: curLap,
      lastMs: this.lapTimes.length ? this.lapTimes[this.lapTimes.length - 1] : null,
      bestMs: this.bestLap,
      deltaMs: this.myLaps > 0 && this.finishedMs === null ? this.liveDelta : null,
      position,
      total: this.race.grid.length,
      tc: v.assists.tc,
      abs: v.assists.abs,
      bias: v.specs.brakeBiasFront,
      fuelL: v.fuelL,
      psi: v.wheels.map((w) => w.pressure),
      temps: v.wheels.map((w) => w.temp),
      pitLimiter: !!this.pit?.inLane,
    });
    // minimap at ~10 Hz
    this.mapTimer -= dt;
    if (this.mapTimer <= 0) {
      this.mapTimer = 0.1;
      const dots = MAP_DOTS;
      dots.length = 0;
      for (const r of this.remotes.values()) {
        if (!r.visual.object.visible || (!r.bot && !r.buffer.hasData)) continue;
        dots.push({ x: r.visual.object.position.x, z: r.visual.object.position.z, me: false, color: r.entry.color });
      }
      if (this.sc?.visible) dots.push({ x: this.sc.visual.object.position.x, z: this.sc.visual.object.position.z, me: false, color: '#ffb000' });
      _v1.set(0, 0, 1).applyQuaternion(this.currRot);
      this.hud.drawMap(dots, p.x, p.z, _v1.x, _v1.z);
      this.updateRelative(p, _v1.x, _v1.z);
    }
  }
  private mapTimer = 0;
  /** Lap-line search hints per car for the relative box (nearestCenterlineIndex). */
  private relHints = new Map<string, number>();

  /**
   * The relative box (the cars nearest on the road, as iRacing's F3) and the spotter (a car alongside, within a car's
   * length and 1–4.5 m to a side). The time to a car is the road distance over your lap's average speed (your best
   * lap, else your last, else ~150 km/h): iRacing estimates it the same way, from a reference lap.
   */
  private updateRelative(p: THREE.Vector3, fx: number, fz: number): void {
    const td = this.trackData;
    const L = td.length;
    const lapS = (id: string, x: number, y: number, z: number) => {
      const i = nearestCenterlineIndex(td, x, y, z, this.relHints.get(id) ?? -1, 40);
      this.relHints.set(id, i);
      return td.cumS[i];
    };
    const myS = lapS(this.me, p.x, p.y, p.z);
    const ref = this.bestLap ?? (this.lapTimes.length ? this.lapTimes[this.lapTimes.length - 1] : null);
    const vRef = ref ? L / (ref / 1000) : 42;
    const st = (id: string) => this.standings.find((x) => x.id === id);
    const mine = st(this.me);
    const rows: RelativeRow[] = [];
    let left = false;
    let right = false;
    for (const r of this.remotes.values()) {
      if (!r.visual.object.visible || (!r.bot && !r.buffer.hasData)) continue;
      const q = r.visual.object.position;
      // alongside: in your car's frame (forward fx, fz; left (fz, -fx))
      const dx = q.x - p.x;
      const dz = q.z - p.z;
      const along = dx * fx + dz * fz;
      const lat = dx * fz - dz * fx;
      if (Math.abs(along) < 4.8 && Math.abs(lat) > 1.0 && Math.abs(lat) < 4.5 && Math.abs(q.y - p.y) < 3) {
        if (lat > 0) left = true;
        else right = true;
      }
      let d = lapS(r.id, q.x, q.y, q.z) - myS;
      if (d > L / 2) d -= L;
      if (d < -L / 2) d += L;
      const o = st(r.id);
      // a lap or more apart in the race (from the classification's distances)
      const lapsApart = this.race.kind === 'race' && o && mine ? Math.round((o.raceDist - mine.raceDist - d) / L) : 0;
      rows.push({
        id: r.id,
        name: this.names.get(r.id) ?? '?',
        color: r.entry.color,
        position: o?.position ?? 0,
        gapS: d / vRef,
        lap: lapsApart > 0 ? 'ahead' : lapsApart < 0 ? 'behind' : 'same',
        inPit: !!o?.inPit,
        me: false,
      });
    }
    // three ahead and three behind on the road, nearest first, you in the middle
    const ahead = rows
      .filter((r) => r.gapS >= 0)
      .sort((a, b) => a.gapS - b.gapS)
      .slice(0, 3)
      .reverse();
    const behind = rows
      .filter((r) => r.gapS < 0)
      .sort((a, b) => b.gapS - a.gapS)
      .slice(0, 3);
    const meRow: RelativeRow = {
      id: this.me,
      name: this.names.get(this.me) ?? '',
      color: this.myVisual.entry.color,
      position: mine?.position ?? 0,
      gapS: 0,
      lap: 'same',
      inPit: !!this.pit?.inLane,
      me: true,
    };
    this.hud.setRelative([...ahead, meRow, ...behind], left, right);
    // the circuit map: every car, numbered (its car number, else its position), you on yellow
    const mapCars: MapCar[] = rows.map((r) => {
      const q = [...this.remotes.values()].find((x) => x.id === r.id)?.visual.object.position;
      return { x: q?.x ?? 0, z: q?.z ?? 0, label: String(this.carNumber(r.id) ?? (r.position || '')), me: false, lap: r.lap, inPit: r.inPit };
    });
    mapCars.push({ x: p.x, z: p.z, label: String(this.carNumber(this.me) ?? (mine?.position || '')), me: true, lap: 'same', inPit: !!this.pit?.inLane });
    this.hud.setMapCars(mapCars);
    this.spot.left = left;
    this.spot.right = right;
    const sameAhead = rows.filter((r) => r.gapS >= 0 && r.lap === 'same' && !r.inPit).sort((a, b) => a.gapS - b.gapS)[0];
    const sameBehind = rows.filter((r) => r.gapS < 0 && r.lap === 'same' && !r.inPit).sort((a, b) => b.gapS - a.gapS)[0];
    this.spot.aheadS = sameAhead ? sameAhead.gapS : null;
    this.spot.behindS = sameBehind ? -sameBehind.gapS : null;
  }

  /* ------------------------------------------------------------ teardown --- */

  dispose(): void {
    this.running = false;
    this.disposed = true;
    cancelAnimationFrame(this.raf);
    // no last race frame left behind the menu and the results
    this.gfx.idle();
    this.crashFx.dispose();
    this.dash?.dispose();
    for (const off of this.offs) off();
    document.removeEventListener('visibilitychange', this.onVisibility);
    window.removeEventListener('keydown', this.onKeySkip, true);
    window.removeEventListener('keydown', this.onSpectatorKey);
    this.snd?.dispose();
    this.closePitMenu();
    this.mirror?.dispose();
    document.body.classList.remove('mirror-on');
    this.kb.dispose();
    this.perf?.dispose();
    this.editor?.dispose();
    this.hud.el.remove();
    this.scene.traverse((o) => {
      const m = o as THREE.Mesh;
      if (m.isMesh && m.geometry && !m.geometry.userData.shared) m.geometry.dispose();
    });
    this.crews?.dispose();
    this.blades?.dispose();
    this.world?.free();
    this.events?.free();
  }
}

/** Share of a car's download in its lightest level (LOD2, what other cars load up front; measured over the 21 cars: 0.081). */
const REMOTE_LIGHT_SHARE = 0.081;

const SUSP = new Float32Array(4);
const STOP_POSE = { wheelOut: new Float32Array(4), lift: 0 };
const GRASS_CAR_POOL = Array.from({ length: GRASS_CARS }, () => ({ x: 0, z: 0, push: 0, d: 0 }));
const GRASS_FRAME: GrassFrame = {
  time: 0,
  windX: 0,
  windZ: 0,
  wet: 0,
  sunDir: new THREE.Vector3(),
  sunLight: new THREE.Color(),
  camera: new THREE.PerspectiveCamera(),
  cars: [],
};
const SC_PT = { x: 0, y: 0, z: 0, yaw: 0 };

function safeFlag(key: string): boolean {
  try {
    return localStorage.getItem(key) === '1';
  } catch {
    return false;
  }
}

/** Signed distance from the centreline at index i (+ = left). */
function lateralAt(t: TrackData, i: number, x: number, z: number): number {
  const cl = t.centerline;
  const j = (i + 1) % (cl.length / 3);
  const tx = cl[j * 3] - cl[i * 3];
  const tz = cl[j * 3 + 2] - cl[i * 3 + 2];
  const l = Math.hypot(tx, tz) || 1;
  return ((x - cl[i * 3]) * tz - (z - cl[i * 3 + 2]) * tx) / l;
}

function fmtClock(ms: number): string {
  const t = Math.max(0, Math.ceil(ms / 1000));
  return `${Math.floor(t / 60)}:${String(t % 60).padStart(2, '0')}`;
}

function fmtLap(ms: number): string {
  const m = Math.floor(ms / 60000);
  const s = (ms - m * 60000) / 1000;
  return `${m}:${s.toFixed(3).padStart(6, '0')}`;
}

/** Copy a vehicle's state into a network sample. Returns the flags (without reset/smoke). */
function fillState(s: CarState, v: Vehicle, serverNow: number, headlights: boolean): number {
  const t = v.body.translation();
  const r = v.body.rotation();
  const lv = v.body.linvel();
  const av = v.body.angvel();
  s.t = Math.round(serverNow);
  s.px = t.x;
  s.py = t.y;
  s.pz = t.z;
  s.qx = r.x;
  s.qy = r.y;
  s.qz = r.z;
  s.qw = r.w;
  s.vx = lv.x;
  s.vy = lv.y;
  s.vz = lv.z;
  s.wx = av.x;
  s.wy = av.y;
  s.wz = av.z;
  s.steer = v.steerAngle;
  s.rotF = v.wheels[0].angle;
  s.rotR = v.wheels[2].angle;
  // a lowered car's wheels sit higher in the arches (ride height setup), as the others should see them
  for (let i = 0; i < 4; i++) s.susp[i] = Math.max(0, Math.min(0.25, v.wheels[i].compression - v.setup.ride[i < 2 ? 0 : 1]));
  let f = 0;
  if (v.pedals.brake > 0.1 && !v.reverse) f |= FLAG_BRAKE;
  if (headlights) f |= FLAG_HEADLIGHTS;
  if (v.reverse) f |= FLAG_REVERSE;
  if (v.kbd.handbrake > 0.5) f |= FLAG_HANDBRAKE;
  return f;
}
const MAP_DOTS: { x: number; z: number; me: boolean; color: string }[] = [];

/** Point on the car's bounding box in direction `dir` (car-local, horizontal). */
function boxPoint(dir: THREE.Vector3, car: CarEntry, out: THREE.Vector3): THREE.Vector3 {
  const hx = car.dims.width / 2;
  const hz = car.dims.length / 2;
  const kx = Math.abs(dir.x) > 1e-6 ? hx / Math.abs(dir.x) : Infinity;
  const kz = Math.abs(dir.z) > 1e-6 ? hz / Math.abs(dir.z) : Infinity;
  const k = Math.min(kx, kz) * 0.95;
  return out.set(dir.x * k, 0.55, dir.z * k);
}

function zonePoint(zone: number, car: CarEntry, out: THREE.Vector3): THREE.Vector3 {
  const hz = car.dims.length / 2;
  const hx = car.dims.width / 2;
  if (zone === 0) return out.set(0, 0.55, hz * 0.95);
  if (zone === 1) return out.set(0, 0.6, -hz * 0.95);
  if (zone === 2) return out.set(hx * 0.95, 0.6, 0);
  return out.set(-hx * 0.95, 0.6, 0);
}

function zoneDir(zone: number, out: THREE.Vector3): THREE.Vector3 {
  if (zone === 0) return out.set(0, 0, -1);
  if (zone === 1) return out.set(0, 0, 1);
  if (zone === 2) return out.set(-1, 0, 0);
  return out.set(1, 0, 0);
}

/** Resolves after the browser has painted a frame (a progress label set before it is on screen). */
function nextPaint(): Promise<void> {
  return new Promise((r) => requestAnimationFrame(() => setTimeout(r, 0)));
}

/**
 * Trees from the model's cards that would stand on the road or the pit lane (a mis-read card, a model's stray
 * strip): dropped. A grid of the lap line's points (10 m cells) keeps it quick for thousands of trees.
 */
function offTheRoad(td: TrackData, trees: CardTree[]): CardTree[] {
  const cl = td.centerline;
  const n = cl.length / 3;
  const grid = new Map<string, number[]>();
  const add = (x: number, z: number, r: number) => {
    const k = `${Math.floor(x / 10)},${Math.floor(z / 10)}`;
    const a = grid.get(k);
    if (a) a.push(x, z, r);
    else grid.set(k, [x, z, r]);
  };
  for (let i = 0; i < n; i++) add(cl[i * 3], cl[i * 3 + 2], Math.max(td.widthL[i], td.widthR[i]) + 3);
  for (const p of td.pitLane?.points ?? []) add(p[0], p[2], 7);
  return trees.filter((t) => {
    const cx = Math.floor(t.x / 10);
    const cz = Math.floor(t.z / 10);
    for (let dx = -2; dx <= 2; dx++)
      for (let dz = -2; dz <= 2; dz++) {
        const a = grid.get(`${cx + dx},${cz + dz}`);
        if (!a) continue;
        for (let k = 0; k < a.length; k += 3) if ((a[k] - t.x) ** 2 + (a[k + 1] - t.z) ** 2 < a[k + 2] * a[k + 2]) return false;
      }
    return true;
  });
}
