import { COMPOUNDS, WEAR_PER_J, wearGrip, wearRate, type Compound } from './tyres';
import type RAPIER from '@dimforge/rapier3d-compat';
import type { CarEntry, CarSpecs, Surface } from '@apex/shared';
import type { Assists } from '../settings';
import { Drivetrain, RPM_TO_RADS } from './drivetrain';
import type { Controls } from './input';
import { SLICK, TireModel } from './tire';
import { KeyboardDriver, type MotionState } from './keyboardDriver';
import type { DamageState } from './damage';

type R = typeof RAPIER;

export interface SurfaceProps {
  grip: number;
  /** Rolling resistance coefficient. */
  rolling: number;
  /** Extra speed-proportional drag per wheel (N per m/s per kN load) for deep surfaces. */
  drag: number;
  /** Visual/camera vibration amount. */
  bumpy: number;
}

export const SURFACE_PROPS: Record<Surface, SurfaceProps> = {
  asphalt: { grip: 1, rolling: 0.013, drag: 0, bumpy: 0 },
  curb: { grip: 0.9, rolling: 0.02, drag: 0, bumpy: 1 },
  grass: { grip: 0.55, rolling: 0.06, drag: 1.2, bumpy: 0.35 },
  gravel: { grip: 0.5, rolling: 0.15, drag: 6, bumpy: 0.8 },
  sand: { grip: 0.42, rolling: 0.22, drag: 9, bumpy: 0.6 },
  wall: { grip: 0.4, rolling: 0.05, drag: 0, bumpy: 0.2 },
};

export interface GroundHit {
  dist: number;
  px: number;
  py: number;
  pz: number;
  nx: number;
  ny: number;
  nz: number;
  surface: Surface;
}

export interface GroundQuery {
  /** Cast a ray; returns null when nothing is hit within maxDist. Must exclude the car itself. */
  cast(ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, maxDist: number, out: GroundHit): GroundHit | null;
}

const KEYS = ['FL', 'FR', 'RL', 'RR'] as const;
export type WheelKey = (typeof KEYS)[number];
const G = 9.81;
/** Rapier interaction groups: (membership << 16) | filter. Track = bit 0, cars = bit 1, the track's walls = bit 2
 * (a bot in the pit lane ignores those: AiDriver.pitPath). */
export const TRACK_GROUPS = (0x0001 << 16) | 0xffff;
export const WALL_GROUPS = (0x0004 << 16) | 0xffff;
export const CAR_GROUPS = (0x0002 << 16) | 0x0005;
/** Wheel rays only see the track. */
export const RAY_GROUPS = (0xffff << 16) | 0x0005;
/** Stand-ins for cars simulated elsewhere (the contact rule; bit 3): they touch only the cars simulated here, never
 * each other (their owners settle that) or the track. */
export const PROXY_GROUPS = (0x0008 << 16) | 0x0002;

/**
 * What one step of car-to-car contact may do to a car. Box against box, a contact on an edge (a car diving under
 * braking, one riding up a rear wheel) points the push up or down: cars were launched into the air or pressed
 * through the road. Real cars mostly shove each other sideways and spin: the vertical part and the roll and pitch
 * it adds are capped, the yaw and the sideways shove are kept (DECISIONS.md, "Contact between cars").
 */
export const CAR_CONTACT = {
  /** Vertical speed a contact may add in one step (m/s). */
  maxDvy: 0.6,
  /** Roll / pitch rate a contact may add in one step (rad/s). */
  maxDwTilt: 0.5,
  /** Horizontal speed change in one step (m/s): a 30 m/s closing speed shared by two cars is 15. */
  maxDv: 16,
};
/** Standard air (15 °C, sea level): the reference for drag, downforce and engine power. */
export const RHO = 1.225;

/**
 * Tyre temperature, a single lumped value per tyre (as a driver's display shows it).
 * Heat comes from sliding (force × slip speed), from the carcass flexing under load (force × speed: what warms
 * the front tyres in the corners, not only the driven rears) and rolling; the airflow cools it, and the track
 * surface heats it on a sunny day or chills it on a cold one. Slicks have a working window: within a few degrees
 * of the optimum there is no loss; a cold slick (out of the garage, after a safety car) slides clearly more, an
 * overheated one loses grip again and wears faster. Constants tuned with tools/sim/ailap.ts (DECISIONS.md,
 * "Tyre and air temperature").
 */
export const TYRE_TEMP = {
  optimumC: 85,
  /** No loss within ± this many °C of the optimum. */
  windowC: 6,
  /** Grip lost when this far (°C) below / above the window, and how far that is. */
  coldPenalty: 0.12,
  coldSpanC: 30,
  hotPenalty: 0.1,
  hotSpanC: 25,
  heatCapacity: 6000, // J/K
  coolBase: 13, // W/K
  coolPerMs: 1.2, // W/K per m/s
  rolling: 0.0075, // × Fz × speed
  /** Carcass flex: × (|Fx| + |Fy|) × speed. */
  flex: 0.006,
  /** Conduction with the track surface while in contact (W/K). */
  road: 50,
  /** Front cornering heat (×): GT3 fronts run −3.5…−4° of camber and scrub as they steer, which heats them more
   * than the same slip at the rear. */
  frontScrub: 1.7,
  /** Extra cooling on a fully wet track (×). */
  wetCool: 1.5,
  /** Above its window a tyre takes in less heat: the tread rubber's loss factor falls once it is well past the
   * temperature it was compounded for (less of each flex becomes heat), and a tread hotter than the track passes
   * more of its sliding heat into the asphalt. Heat in × 1 / (1 + °C past the window / this). Without it a tyre that
   * overheated lost grip, slid more and ran away (rears at 140–200 °C on the Nordschleife); with it an abused tyre
   * levels off around 110–120 °C, as a real slick does. */
  hotFadeC: 30,
};

/**
 * Chassis details of a real racing car the simple model lacked (DECISIONS.md, "Physics realism pass"):
 *  - digressive dampers: a race damper's force rises steeply up to a knee (~0.08 m/s shaft speed: body roll and
 *    pitch, which it holds tight) and gently after it (kerbs and bumps, which it lets the wheel ride over);
 *  - the tyre's relaxation length (how far it rolls before its side force builds) grows with load, ~0.3 m at
 *    the static load of a slick (Pacejka, "Tire and Vehicle Dynamics" ch. 7), shorter when lightly loaded;
 *  - aero platform: a nose diving under braking moves the balance forward (splitter nearer the ground, diffuser
 *    and wing rising), a squatting car moves it back; in yaw (a slide) the car loses downforce, the rear wing first;
 *  - camber in roll: double wishbones recover only part of the body's roll, so the outer tyre leans out of its
 *    best camber as the car rolls, and loses a little grip: stiffer bars and springs keep it working.
 */
export const CHASSIS = {
  damperKnee: 0.08,
  /** Damping below / above the knee, × the linear coefficient. */
  damperLow: 1.45,
  damperHigh: 0.55,
  relaxM: 0.3,
  relaxMin: 0.12,
  relaxMax: 0.55,
  /** Aero balance shift per mm of pitch (front lower than rear, relative to static), capped. */
  balancePerMm: 0.0022,
  balanceMax: 0.06,
  /** Downforce left in yaw: 1 − yawLoss · β² (β the body slip, rad), at least yawMin; drag × 1 + yawDrag · β². */
  yawLoss: 10,
  yawMin: 0.55,
  yawDrag: 3,
  /** Rear share of the yaw loss (the wing stalls first): balance moves forward by this × the loss. */
  yawRear: 0.35,
  /** Camber the wishbones do not recover (× body roll), and the grip lost per degree² off the best camber. */
  camberRoll: 0.4,
  camberGrip: 0.005,
  /** Body roll (°) at which the outer tyre sits at its best camber (the static camber is set for it). */
  camberRollRef: 1.2,
  /** Downforce × 1 + heavePerMm · (mm the car sits lower than static, both axles), within ±heaveMax: pressed down
   * by its own downforce or a compression it gains a little, lifted over a crest it loses some. */
  heavePerMm: 0.0015,
  heaveMax: 0.05,
  /**
   * Limited-slip differential (a GT3's plated ramp diff): a preload that always locks a little, then locking that
   * grows with the torque through it, less on the overrun (coast ramp) than on power: off the throttle the inside
   * wheel can turn freer, so the car rotates into a corner; on the throttle it locks and drives out. Nm, ×.
   */
  diffPreload: 110,
  diffCoast: 0.55,
  /**
   * Rear-axle ABS: a racing ABS (Bosch M5 in every GT3) does not brake the rears at the tyre's peak slip as it does
   * the fronts: it holds them lower, and lower still as the car turns, so the rear keeps the side grip that holds the
   * car straight on the brakes (the stability half of its tuning). Target slip × kappaPeak, and the share removed at
   * the tyre's peak slip angle.
   */
  absRear: 0.7,
  absRearTurn: 0.45,
  /**
   * Unsprung mass and the tyre's own spring (the vertical model of the sims: rFactor's, iRacing's): each corner's
   * wheel, upright and brake (~45 kg on a GT3) is a mass between the suspension spring above and the tyre below, a
   * stiff spring (~300 kN/m for a racing slick) with a little damping. The tyre's load is what that spring carries,
   * so over a kerb or a bump the load rises and falls with the wheel (wheel hop, a tyre skipping on a sausage kerb)
   * instead of the body taking the step straight through its damper. Integrated in WHEEL_SUB steps a physics step.
   */
  unsprungKg: 45,
  tyreRateN: 300_000,
  tyreDampNs: 450,
  /**
   * Anti-dive and anti-squat: the wishbones' side-view geometry carries part of the braking and driving force into
   * the body without going through the springs, so the car pitches less (a GT3's aero platform depends on it).
   * The share of the longitudinal force applied at the centre of mass height instead of the roll-centre height:
   * front on the brakes (anti-dive), rear on the brakes (anti-lift), rear on the power (anti-squat).
   */
  antiDive: 0.3,
  antiLift: 0.15,
  antiSquat: 0.4,
  /** GT3 rear slicks are wider than the fronts (e.g. 325/705 against 300/680 R18): more rubber on the road, more grip
   * per newton of load at the rear (×). It is what makes the cars stable at the limit, as the real ones are. */
  rearGrip: 1.05,
};

/**
 * Track evolution: rubber laid on the racing line raises grip through a session (a dry, green track gains a few
 * per cent: here 2 % over the first 20 minutes); rain washes it away. Same clock on every client (session.ts).
 */
export function trackRubber(sessionMs: number, wetness: number): number {
  return 1 + 0.02 * Math.min(1, Math.max(0, sessionMs) / 1_200_000) * (1 - Math.min(1, wetness * 2));
}

/** Engine power in air of this density, against standard air: a naturally aspirated engine loses it all; a turbo
 * (GT3 boost limits are ratios of the ambient pressure, SRO BoP) or a hybrid about half. */
export function engineAirScale(s: CarSpecs, rho: number): number {
  const r = rho / RHO;
  return s.aspiration === 'na' ? r : Math.sqrt(r);
}

/**
 * Brake discs (GT3 steel discs, ~8 kg front): braking power heats them, airflow cools them.
 * Their friction is best between ~250 and ~700 °C: cold brakes bite a little less, and above ~700 °C they
 * fade (down to −30 %). Tuned so a hard stop from 250 km/h adds ~150–200 °C and a straight cools them again.
 */
export const BRAKE_TEMP = {
  heatCapacity: 3000, // J/K per disc
  coolBase: 8, // W/K
  coolPerMs: 0.95, // W/K per m/s
  coldC: 200,
  fadeC: 700,
  fadeCarbonC: 1000,
};

export function brakeTempFactor(t: number, carbon = false): number {
  // carbon-ceramic discs (Ferrari Challenge, the AMG ONE) work far hotter than GT3 steel before they fade
  const fade = carbon ? BRAKE_TEMP.fadeCarbonC : BRAKE_TEMP.fadeC;
  if (t < BRAKE_TEMP.coldC) return 0.86 + 0.14 * (t / BRAKE_TEMP.coldC);
  if (t <= fade) return 1;
  return Math.max(0.7, 1 - (t - fade) / 600);
}

/**
 * Tyre pressure. Set cold in the garage; the air inside heats with the tyre (gas law), so the hot pressure is
 * what the driver gets: P_hot = (P_cold + 1 atm) · T_hot / T_set − 1 atm (absolute temperatures). Pirelli's GT3
 * tyres are built for 2.00 bar (29 psi) hot, with at least 1.40 bar cold (SRO technical bulletins). Off target:
 *  - under-inflated: the carcass flexes more (more heat, a softer, slower-responding tyre);
 *  - over-inflated: a smaller contact patch (less grip) and a stiffer, peakier tyre that heats less.
 * Measured in tools/sim/setup.ts (DECISIONS.md, "Car setup depth").
 */
export const TYRE_PRESSURE = {
  targetPsi: 29,
  atmPsi: 14.7,
  /** Grip lost (share) at gripSpanPsi off the target (quadratic), at most maxLoss. */
  gripLoss: 0.05,
  gripSpanPsi: 3,
  maxLoss: 0.1,
  /** Flex heat × (target / p)^flexExp; cornering stiffness × (p / target)^stiffExp. */
  flexExp: 1.5,
  stiffExp: 0.35,
  /** Cold pressure range a crew would set (psi): 1.40 bar minimum (Pirelli) … 2.1 bar. */
  minColdPsi: 20.3,
  maxColdPsi: 30.5,
};

/** Cold pressure (psi) that reaches the hot target at the compound's working temperature. */
export function idealColdPsi(optimumC: number, setC: number): number {
  const P = TYRE_PRESSURE;
  return Math.round(((P.targetPsi + P.atmPsi) * ((setC + 273.15) / (optimumC + 273.15)) - P.atmPsi) * 10) / 10;
}

export function pressureGrip(psi: number): number {
  const P = TYRE_PRESSURE;
  const d = (psi - P.targetPsi) / P.gripSpanPsi;
  return 1 - Math.min(P.maxLoss, P.gripLoss * d * d);
}

/**
 * Fuel (the host's fuel rule): what the engine burns is the work it does over its efficiency (a modern GT3 engine
 * ~31 %, petrol 32 MJ/l), plus idling. Calibrated on a Nürburgring GP lap (~3 l, tools/sim/setup.ts): a 120 l
 * tank lasts ~35 laps, as real GT3 stints last about an hour. The fuel's weight comes off as it burns.
 */
export const FUEL = {
  kgPerL: 0.745,
  jPerL: 32e6,
  efficiency: 0.31,
  idleLps: 0.0006,
  tankL: 120,
  /** The cars' listed race weight includes this much fuel. */
  refL: 50,
  /** What a lap burns before one has been measured: litres per km of lap (3.3 l on the 5.2 km GP). */
  perKm: 0.64,
};

/** Garage setup applied to the physics (the rest of the setup changes the specs: carSetup.ts). */
export interface VehicleSetup {
  /** Cold pressures (psi), front / rear; null: the crew sets them for the hot target. */
  pressure: [number, number] | null;
  /** Ride height change from the car's baseline (m, − = lower), front / rear. */
  ride: [number, number];
  /** Damper multipliers (bump, rebound), front / rear. */
  bump: [number, number];
  rebound: [number, number];
}

export const NEUTRAL_SETUP: VehicleSetup = { pressure: null, ride: [0, 0], bump: [1, 1], rebound: [1, 1] };

export function tyreTempGrip(t: number, optimumC = TYRE_TEMP.optimumC): number {
  const d = t - optimumC;
  const T = TYRE_TEMP;
  if (Math.abs(d) <= T.windowC) return 1;
  if (d < 0) {
    const x = (-d - T.windowC) / T.coldSpanC;
    return 1 - T.coldPenalty * Math.min(1, x * x);
  }
  const x = (d - T.windowC) / T.hotSpanC;
  return 1 - T.hotPenalty * Math.min(1, x * x);
}

export class Wheel {
  readonly front: boolean;
  readonly left: boolean;
  /** Hardpoint in car-local space (top of suspension travel). */
  readonly hx: number;
  readonly hy: number;
  readonly hz: number;
  readonly radius: number;
  /** Spring length at full extension and the travel to the bump stop (ride height changes both). */
  restLen: number;
  travel: number;
  readonly restLen0: number;
  readonly travel0: number;
  readonly k: number;
  cBump: number;
  cRebound: number;
  readonly cBump0: number;
  readonly cRebound0: number;
  readonly inertia: number;
  readonly fz0: number;
  driven = false;

  compression = 0;
  prevCompression = 0;
  contact = false;
  surface: Surface = 'asphalt';
  /** World-space contact point & normal. */
  cpx = 0;
  cpy = 0;
  cpz = 0;
  nx = 0;
  ny = 1;
  nz = 0;
  omega = 0;
  angle = 0;
  /**
   * A flat spot from a lock-up (0 … 1): the tread scrubbed in one place while the wheel slid. It thumps once a
   * revolution (more with speed), costs a little grip and wears that tyre faster; only new tyres take it away (ACC
   * models them; F1: "most bad flat spots are terminal for the tyre").
   */
  flatSpot = 0;
  steer = 0;
  fz = 0;
  slipRatio = 0;
  slipAngle = 0;
  alphaRelax = 0;
  fx = 0;
  fy = 0;
  driveTorque = 0;
  brakeTorque = 0;
  /** Wheel centre offset below the hardpoint (m), for visuals. */
  springLen = 0;
  /** Tyre temperature (°C): see TYRE_TEMP. */
  temp = 35;
  /** Tread worn away, 0 (new) … 1 (down to the cords). */
  wear = 0;
  /** Brake disc temperature (°C): see BRAKE_TEMP. */
  brakeTemp = 60;
  /** ABS: the share of the pedal's torque this wheel's valve lets through (1 = all). */
  abs = 1;
  /** Cold pressure (psi) and the tyre temperature it was set at; the hot pressure now (TYRE_PRESSURE). */
  coldPsi = 22.5;
  setC = 32;
  pressure = 22.5;
  /** Unsprung mass state: the wheel centre's distance below the hardpoint (m), its velocity along the body's up
   * axis (m/s, world), the ground's distance below the hardpoint this step (m), the suspension's force on the body (N),
   * the spring's static compression (m), and this step's hardpoint (world). */
  hub = 0;
  vw = 0;
  groundD = Infinity;
  fs = 0;
  staticComp = 0;
  hpx = 0;
  hpy = 0;
  hpz = 0;

  constructor(
    readonly key: WheelKey,
    geom: { position: [number, number, number]; radius: number },
    s: CarSpecs,
    staticLoad: number,
  ) {
    this.front = key[0] === 'F';
    this.left = key[1] === 'L';
    this.radius = geom.radius;
    this.travel = s.suspTravelM;
    this.k = this.front ? s.springRateFront : s.springRateRear;
    const quarterMass = staticLoad / G;
    const crit = 2 * Math.sqrt(this.k * quarterMass);
    this.cBump = this.cBump0 = crit * 0.32;
    this.cRebound = this.cRebound0 = crit * 0.55;
    this.fz0 = staticLoad;
    // the spring carries the corner's load (the body holds the whole car's weight); the tyre is squashed a little
    const staticComp = staticLoad / this.k;
    const tyreDefl = staticLoad / CHASSIS.tyreRateN;
    this.staticComp = staticComp;
    this.restLen = this.restLen0 = this.travel * 0.55 + staticComp;
    this.travel0 = this.travel;
    // hardpoint so that at static compression the body stands as high over the road as the model has it (the
    // wheel sits the tyre's static deflection lower: the loaded radius)
    this.hx = geom.position[0];
    this.hy = geom.position[1] + (this.restLen - staticComp) - tyreDefl;
    this.hz = geom.position[2];
    this.inertia = 1.1 + 2.2 * this.radius * this.radius; // tyre + rim ≈ 1.35 kg·m²
    this.springLen = this.restLen - staticComp;
    this.hub = this.springLen;
  }
}

export interface VehicleTelemetry {
  speed: number;
  forwardSpeed: number;
  rpm: number;
  gear: number;
  slipBody: number;
  absActive: boolean;
  tcActive: boolean;
  airborne: number;
  surfaceRumble: number;
  longAccel: number;
  latAccel: number;
}

const tmpF = new Float64Array(2);
/** Unsprung-mass sub-steps per physics step (CHASSIS.unsprungKg: the wheel on its tyre rings at ~13 Hz). */
const WHEEL_SUB = 4;
/** Scratch velocity for holding a stopped car (no allocation in the physics step). */
const HOLD = { x: 0, y: 0, z: 0 };
/** Where the tyre's footprint is sampled along the car (m from the wheel centre): the enveloping in step(). */
const ENVELOPE_X = [-0.18, -0.09, 0.09, 0.18];

export class Vehicle {
  readonly body: RAPIER.RigidBody;
  readonly collider: RAPIER.Collider;
  private readonly vhScratch = new Float64Array(4);
  readonly wheels: Wheel[];
  readonly drivetrain: Drivetrain;
  readonly tire = new TireModel(SLICK);
  readonly specs: CarSpecs;
  readonly mass: number;
  readonly comY: number;
  readonly comZ: number;
  readonly wheelbase: number;
  readonly trackWidth: number;
  readonly maxSteer: number;
  private readonly baseInertia: { x: number; y: number; z: number };
  steerAngle = 0;
  /** Keyboard filters (rate limiters, slip-based steering limit, self-steer, ramped pedals). */
  readonly kbd = new KeyboardDriver();
  /** Effective pedal values after filtering (for brake lights and HUD). */
  readonly pedals = { throttle: 0, brake: 0 };
  private motion: MotionState = { vx: 0, vy: 0, r: 0, a: 1.3, b: 1.3, wheelbase: 2.6, maxLockRad: 0.4, alphaPeak: 0.115 };
  /** Grip of the fitted compound for the current water on the track (set from the weather). */
  weatherGrip = 1;
  /** Rubber on the track (trackRubber, set by the session). */
  rubber = 1;
  /** Fitted tyre compound. */
  compound: Compound = COMPOUNDS.medium;
  /** Track water 0..1 (for tyre wear). */
  wetness = 0;
  /** Aerodynamic wake of a car ahead: drag and downforce multipliers (1 = clean air). */
  readonly wake = { drag: 1, downforce: 1, strength: 0 };
  /** Pit lane speed limiter (m/s), null when off. */
  speedLimitMs: number | null = null;
  /** Fuel on board (l), or null without the fuel rule. */
  fuelL: number | null = null;
  /** Fuel burnt so far (l), for the average per lap. */
  fuelUsedL = 0;
  private massTimer = 0;
  /** Garage setup (pressures, ride height, dampers). */
  setup: VehicleSetup = NEUTRAL_SETUP;
  /** Air temperature (°C), for the tyres and brakes. */
  ambientC = 20;
  /**
   * Engine coolant and oil (°C), for the dash (LMU's and ACC's water / oil readouts). A racing engine's water sits at
   * ~80-95 °C (the thermostat holds it up, the radiator's airflow keeps it down): hotter under load and standing still
   * (no air through the radiator: a car idling in the pits creeps towards 100 °C), a little hotter on a hot day; the
   * oil follows the water ~10 °C above it and more slowly (it has more mass and its own cooler). Cars leave the pits
   * warmed up.
   */
  waterC = 78;
  oilC = 86;
  /** Track surface temperature (°C): tyres in contact take heat from it or give heat to it. */
  trackC = 25;
  /** Air density (kg/m³): drag, downforce and engine power follow it (setAir). */
  airDensity = RHO;
  assists: Assists;
  frozen = false;
  /** Stopped with nothing pressed: held where it stands (step()). */
  private held = false;
  readonly telemetry: VehicleTelemetry = {
    speed: 0,
    forwardSpeed: 0,
    rpm: 0,
    gear: 1,
    slipBody: 0,
    absActive: false,
    tcActive: false,
    airborne: 0,
    surfaceRumble: 0,
    longAccel: 0,
    latAccel: 0,
  };
  private hit: GroundHit = { dist: 0, px: 0, py: 0, pz: 0, nx: 0, ny: 1, nz: 0, surface: 'asphalt' };
  /** The tyre footprint's extra samples (the main hit keeps the contact point and surface). */
  private hit2: GroundHit = { dist: 0, px: 0, py: 0, pz: 0, nx: 0, ny: 1, nz: 0, surface: 'asphalt' };
  private reverseTimer = 0;
  private tcCut = 0;
  private prevVel = { x: 0, y: 0, z: 0 };
  // cached basis (world) of the chassis
  private fx = 0;
  private fy = 0;
  private fz = 1;
  private ux = 0;
  private uy = 1;
  private uz = 0;
  private lx = 1;
  private ly = 0;
  private lz = 0;

  constructor(
    R: R,
    private readonly world: RAPIER.World,
    readonly car: CarEntry,
    private readonly ground: GroundQuery,
    assists: Assists,
    private readonly damage: DamageState,
  ) {
    const s = car.specs;
    this.specs = s;
    this.assists = assists;
    this.mass = s.massKg;
    this.wheelbase = car.wheelbase;
    this.trackWidth = (car.trackFront + car.trackRear) / 2;
    this.maxSteer = (s.maxSteerDeg * Math.PI) / 180;
    // centre of mass: weight distribution between the axles, at the given height
    const zf = car.wheels.FL.position[2];
    const zr = car.wheels.RL.position[2];
    this.comZ = zr + (zf - zr) * s.weightFront;
    this.comY = s.comHeightM;
    this.drivetrain = new Drivetrain(s);

    const desc = R.RigidBodyDesc.dynamic().setCanSleep(false).setLinearDamping(0.0).setAngularDamping(0.05);
    // No continuous collision detection: against the track trimeshes Rapier's CCD clamped the car's motion
    // to a predicted "impact" with the road at speed (the car covered ~half the distance its velocity said),
    // and cost ~30× a normal step. At 120 Hz a car moves at most ~0.7 m per step, far less than its own size,
    // so it cannot tunnel through a wall.
    this.body = world.createRigidBody(desc);
    const L = car.dims.length;
    const W = car.dims.width;
    const H = Math.min(car.dims.height, 1.3);
    // The body only needs to hit walls and barriers (the wheels carry the car), so it starts 30 cm up:
    // a low box scraped the road over crests and kerbs ("crashing with nothing").
    // (A rounded cuboid would be nicer, but it produced NaNs against trimesh walls in Rapier 0.14.)
    const bottom = 0.3;
    const hx = W * 0.44;
    const hy = Math.max(0.22, (H * 0.8 - bottom) / 2);
    const hz = L * 0.46;
    const cdesc = R.ColliderDesc.cuboid(hx, hy, hz)
      .setTranslation(0, bottom + hy, (zf + zr) / 2)
      .setDensity(0)
      .setFriction(0.35)
      .setRestitution(0.05)
      // ghost cars: a car collides with the track only, never with another car
      .setCollisionGroups(CAR_GROUPS)
      .setActiveEvents(R.ActiveEvents.CONTACT_FORCE_EVENTS)
      .setContactForceEventThreshold(this.mass * 4);
    this.collider = world.createCollider(cdesc, this.body);
    const m = this.mass;
    const ix = (m / 12) * (H * H + L * L) * 0.75;
    const iy = (m / 12) * (W * W + L * L) * 0.8;
    const iz = (m / 12) * (W * W + H * H) * 0.7;
    this.baseInertia = { x: ix, y: iy, z: iz };
    // the body keeps the whole car's mass: its wheels move with it along the road (a body of only the sprung mass
    // accelerated, braked and cornered ~12 % harder), and their mass only adds inertia to their own up-and-down
    // motion (CHASSIS.unsprungKg), carried by the springs and tyres with the rest of the car's weight
    this.body.setAdditionalMassProperties(m, { x: 0, y: this.comY, z: this.comZ }, { x: ix, y: iy, z: iz }, { x: 0, y: 0, z: 0, w: 1 }, true);

    const frontLoad = (m * G * s.weightFront) / 2;
    const rearLoad = (m * G * (1 - s.weightFront)) / 2;
    // symmetric axles for the physics (source models are a few millimetres lopsided, which would pull)
    const sym = (a: 'FL' | 'RL', b: 'FR' | 'RR', left: boolean) => {
      const wa = car.wheels[a];
      const wb = car.wheels[b];
      const x = (Math.abs(wa.position[0]) + Math.abs(wb.position[0])) / 2;
      return {
        position: [left ? x : -x, (wa.position[1] + wb.position[1]) / 2, (wa.position[2] + wb.position[2]) / 2] as [number, number, number],
        radius: (wa.radius + wb.radius) / 2,
      };
    };
    const geom = { FL: sym('FL', 'FR', true), FR: sym('FL', 'FR', false), RL: sym('RL', 'RR', true), RR: sym('RL', 'RR', false) };
    this.wheels = KEYS.map((k) => new Wheel(k, geom[k], s, k[0] === 'F' ? frontLoad : rearLoad));
    for (const w of this.wheels) {
      w.driven = s.drivetrain === 'AWD' || (s.drivetrain === 'RWD' ? !w.front : w.front);
    }
  }

  /** Place the car (chassis origin at ground level) with a heading. */
  /** The air of the session (temperatures() in the shared weather code). */
  setAir(airC: number, trackC: number, density: number): void {
    this.ambientC = airC;
    this.trackC = trackC;
    this.airDensity = density;
    this.drivetrain.airScale = engineAirScale(this.specs, density);
  }

  /** Tyres straight out of the garage: a little above air temperature. */
  setTyreTemps(c: number): void {
    for (const w of this.wheels) w.temp = c;
  }

  /** A new set of tyres (pit stop): new tread, garage temperature, pressures set now. */
  fitTyres(compound: Compound, tempC: number): void {
    this.compound = compound;
    for (const w of this.wheels) {
      w.wear = 0;
      w.flatSpot = 0;
      w.temp = tempC;
      w.setC = tempC;
      const set = this.setup.pressure;
      w.coldPsi = set ? set[w.front ? 0 : 1] : idealColdPsi(compound.optimumC, tempC);
      w.pressure = w.coldPsi;
    }
  }

  /** One new tyre (the pit crew fits them one at a time): the compound for the car, this wheel's tread and heat. */
  fitWheel(i: number, compound: Compound, tempC: number): void {
    this.compound = compound;
    const w = this.wheels[i];
    w.wear = 0;
    w.temp = tempC;
    w.setC = tempC;
    const set = this.setup.pressure;
    w.coldPsi = set ? set[w.front ? 0 : 1] : idealColdPsi(compound.optimumC, tempC);
    w.pressure = w.coldPsi;
  }

  /** The garage setup: ride height (spring length and travel to the bump stop) and dampers. Before place(). */
  applySetup(setup: VehicleSetup): void {
    this.setup = setup;
    for (const w of this.wheels) {
      const a = w.front ? 0 : 1;
      w.restLen = w.restLen0 + setup.ride[a];
      w.travel = Math.max(0.02, w.travel0 + setup.ride[a]);
      w.cBump = w.cBump0 * setup.bump[a];
      w.cRebound = w.cRebound0 * setup.rebound[a];
    }
  }

  /** Fuel load (the fuel rule): the car's mass follows it. */
  setFuel(litres: number | null): void {
    this.fuelL = litres === null ? null : Math.max(0, Math.min(FUEL.tankL, litres));
    this.updateMass();
  }

  private updateMass(): void {
    const m = this.mass + (this.fuelL === null ? 0 : (this.fuelL - FUEL.refL) * FUEL.kgPerL);
    const k = m / this.mass;
    const i = this.baseInertia;
    this.body.setAdditionalMassProperties(m, { x: 0, y: this.comY, z: this.comZ }, { x: i.x * k, y: i.y * k, z: i.z * k }, { x: 0, y: 0, z: 0, w: 1 }, true);
  }

  private contactOn = false;
  private wallsOn = true;

  /** Cars collide with each other (the contact rule) or pass through (ghosts). */
  setContact(on: boolean): void {
    this.contactOn = on;
    this.applyGroups();
  }

  /** The body against the circuit's walls and barriers (not its ground); off for a bot in the pit lane
   * (AiDriver.pitPath). */
  setWalls(on: boolean): void {
    this.wallsOn = on;
    this.applyGroups();
  }

  private applyGroups(): void {
    const filter = 0x0001 | (this.wallsOn ? 0x0004 : 0) | (this.contactOn ? 0x0002 | 0x0008 : 0);
    this.collider.setCollisionGroups((0x0002 << 16) | filter);
  }

  /** Average grip factor left from wear (for the AI's speed profile). */
  /**
   * Grip left in the tyres from wear and temperature, of the weaker axle (for the AI's speed profile: wets
   * overheating on a drying track, or a worn rear, would otherwise send the bots in too fast and spin them).
   */
  get tyreGripAvg(): number {
    let f = 0;
    let r = 0;
    for (const w of this.wheels) {
      const g = wearGrip(w.wear) * tyreTempGrip(w.temp, this.compound.optimumC);
      if (w.front) f += g;
      else r += g;
    }
    return Math.min(f, r) / 2;
  }

  /* ------------------------------------------------- contact safety --- */

  private pre = { vx: 0, vy: 0, vz: 0, wx: 0, wy: 0, wz: 0 };

  /** Before the solver step: the velocity the contact limits compare against. */
  beforeSolve(): void {
    const v = this.body.linvel();
    const w = this.body.angvel();
    const p = this.pre;
    p.vx = v.x;
    p.vy = v.y;
    p.vz = v.z;
    p.wx = w.x;
    p.wy = w.y;
    p.wz = w.z;
  }

  /** After a solver step in which this car touched another: cap what the contact did (CAR_CONTACT). */
  limitCarContact(): void {
    const C = CAR_CONTACT;
    const p = this.pre;
    const v = this.body.linvel();
    const w = this.body.angvel();
    const clamp = (x: number, m: number) => (x > m ? m : x < -m ? -m : x);
    let dx = v.x - p.vx;
    let dz = v.z - p.vz;
    const dh = Math.hypot(dx, dz);
    if (dh > C.maxDv) {
      dx *= C.maxDv / dh;
      dz *= C.maxDv / dh;
    }
    this.body.setLinvel({ x: p.vx + dx, y: p.vy + clamp(v.y - p.vy, C.maxDvy), z: p.vz + dz }, true);
    // the angular change split along the car's axes: yaw (up) kept, roll (forward) and pitch (left) capped
    this.basis(this.body.rotation());
    const ax = w.x - p.wx;
    const ay = w.y - p.wy;
    const az = w.z - p.wz;
    const up = ax * this.ux + ay * this.uy + az * this.uz;
    const roll = clamp(ax * this.fx + ay * this.fy + az * this.fz, C.maxDwTilt);
    const pitch = clamp(ax * this.lx + ay * this.ly + az * this.lz, C.maxDwTilt);
    this.body.setAngvel(
      {
        x: p.wx + up * this.ux + roll * this.fx + pitch * this.lx,
        y: p.wy + up * this.uy + roll * this.fy + pitch * this.ly,
        z: p.wz + up * this.uz + roll * this.fz + pitch * this.lz,
      },
      true,
    );
  }

  /**
   * A car pushed under the road (by another car, or the solver) has nothing under its wheels and falls forever: the
   * road found within 2 m above its origin (which sits on the ground) puts it back on top, upright, keeping its
   * heading and horizontal speed. Bridges are far higher than 2 m over the road under them. Returns true if moved.
   */
  rescueBelowGround(): boolean {
    const p = this.body.translation();
    const h = this.ground.cast(p.x, p.y + 2, p.z, 0, -1, 0, 2.2, this.hit);
    if (!h || h.surface === 'wall' || h.py < p.y + 0.3 || h.ny < 0.6) return false;
    const q = this.body.rotation();
    const yaw = Math.atan2(2 * (q.x * q.z + q.y * q.w), 1 - 2 * (q.x * q.x + q.y * q.y));
    const v = this.body.linvel();
    this.body.setTranslation({ x: p.x, y: h.py + 0.05, z: p.z }, true);
    this.body.setRotation({ x: 0, y: Math.sin(yaw / 2), z: 0, w: Math.cos(yaw / 2) }, true);
    this.body.setLinvel({ x: v.x, y: 0, z: v.z }, true);
    this.body.setAngvel({ x: 0, y: this.body.angvel().y, z: 0 }, true);
    for (const w of this.wheels) {
      w.compression = w.prevCompression = w.staticComp;
      w.hub = w.restLen - w.staticComp;
      w.vw = 0;
    }
    return true;
  }

  place(x: number, y: number, z: number, yaw: number): void {
    const h = yaw / 2;
    this.held = true;
    // On the ground under (x, z) when it can be found (grid slots, resets): dropped from a few centimetres the
    // car landed and bounced on its springs in front of everyone during the countdown.
    const gh = this.ground.cast(x, y + 1.2, z, 0, -1, 0, 3, this.hit);
    const gy = gh ? gh.py + 0.005 : y + 0.05;
    this.body.setTranslation({ x, y: gy, z }, true);
    this.body.setRotation({ x: 0, y: Math.sin(h), z: 0, w: Math.cos(h) }, true);
    this.body.setLinvel({ x: 0, y: 0, z: 0 }, true);
    this.body.setAngvel({ x: 0, y: 0, z: 0 }, true);
    for (const w of this.wheels) {
      w.omega = 0;
      w.compression = w.prevCompression = w.staticComp;
      w.hub = w.restLen - w.staticComp;
      w.vw = 0;
      w.alphaRelax = 0;
    }
    this.kbd.reset();
    this.drivetrain.setGear(1);
    this.drivetrain.rpm = this.specs.idleRpm;
    this.steerAngle = 0;
  }

  get reverse(): boolean {
    return this.drivetrain.gear < 0;
  }

  private basis(q: { x: number; y: number; z: number; w: number }): void {
    const { x, y, z, w } = q;
    // columns of the rotation matrix: local X (left), Y (up), Z (forward)
    this.lx = 1 - 2 * (y * y + z * z);
    this.ly = 2 * (x * y + z * w);
    this.lz = 2 * (x * z - y * w);
    this.ux = 2 * (x * y - z * w);
    this.uy = 1 - 2 * (x * x + z * z);
    this.uz = 2 * (y * z + x * w);
    this.fx = 2 * (x * z + y * w);
    this.fy = 2 * (y * z - x * w);
    this.fz = 1 - 2 * (x * x + y * y);
  }

  /** One fixed physics step (before world.step). */
  private lastGood = { x: 0, y: 0, z: 0, qx: 0, qy: 0, qz: 0, qw: 1 };

  step(dt: number, c: Controls): void {
    const body = this.body;
    body.resetForces(true);
    body.resetTorques(true);
    // safety net: a solver blow-up must never lose the car
    const tp = body.translation();
    if (!Number.isFinite(tp.x) || !Number.isFinite(tp.y) || !Number.isFinite(tp.z)) {
      const g = this.lastGood;
      body.setTranslation({ x: g.x, y: g.y + 0.3, z: g.z }, true);
      body.setRotation({ x: g.qx, y: g.qy, z: g.qz, w: g.qw }, true);
      body.setLinvel({ x: 0, y: 0, z: 0 }, true);
      body.setAngvel({ x: 0, y: 0, z: 0 }, true);
      for (const w of this.wheels) w.omega = 0;
    } else {
      const rq = body.rotation();
      const g = this.lastGood;
      g.x = tp.x;
      g.y = tp.y;
      g.z = tp.z;
      g.qx = rq.x;
      g.qy = rq.y;
      g.qz = rq.z;
      g.qw = rq.w;
    }
    const q = body.rotation();
    this.basis(q);
    const p = body.translation();
    const v = body.linvel();
    const av = body.angvel();
    const com = body.worldCom();
    const s = this.specs;
    const dmg = this.damage;

    const vF = v.x * this.fx + v.y * this.fy + v.z * this.fz;
    const vL = v.x * this.lx + v.y * this.ly + v.z * this.lz;
    const speed = Math.hypot(v.x, v.y, v.z);
    const tel = this.telemetry;
    tel.speed = speed;
    tel.forwardSpeed = vF;
    tel.slipBody = Math.abs(vF) > 3 ? Math.atan2(vL, Math.abs(vF)) : 0;
    tel.longAccel = ((v.x - this.prevVel.x) * this.fx + (v.y - this.prevVel.y) * this.fy + (v.z - this.prevVel.z) * this.fz) / dt;
    tel.latAccel = ((v.x - this.prevVel.x) * this.lx + (v.y - this.prevVel.y) * this.ly + (v.z - this.prevVel.z) * this.lz) / dt;
    this.prevVel.x = v.x;
    this.prevVel.y = v.y;
    this.prevVel.z = v.z;

    if (this.frozen) {
      body.setLinvel({ x: v.x * 0.8, y: v.y, z: v.z * 0.8 }, true);
    }

    /* ---------------------------------------------------- gear logic --- */
    const dt2 = this.drivetrain;
    // keyboard: filters run here, every physics step (frame-rate independent, uses the car's motion)
    let throttleIn = c.throttle;
    let brakeIn = c.brake;
    let hbTorque = c.handbrake * 700;
    if (c.digital) {
      const m = this.motion;
      m.vx = vF;
      m.vy = vL;
      m.r = av.x * this.ux + av.y * this.uy + av.z * this.uz;
      m.a = this.car.wheels.FL.position[2] - this.comZ;
      m.b = this.comZ - this.car.wheels.RL.position[2];
      m.wheelbase = this.wheelbase;
      m.maxLockRad = this.maxSteer;
      m.alphaPeak = this.peakSlip(true);
      this.kbd.step(dt, c, m);
      throttleIn = this.kbd.throttle;
      brakeIn = this.kbd.brake;
      hbTorque = this.kbd.handbrakeTorque(speed);
    }
    // pit lane speed limiter: no throttle above the limit, and the brakes bring an over-speed car down to it
    if (this.speedLimitMs !== null && vF > this.speedLimitMs) {
      throttleIn = 0;
      brakeIn = Math.max(brakeIn, Math.min(0.7, (vF - this.speedLimitMs) * 0.25));
    }
    this.pedals.throttle = throttleIn;
    this.pedals.brake = brakeIn;
    let throttle = this.frozen ? 0 : throttleIn;
    const brake = brakeIn;
    if (!dt2.manual || dt2.gear <= 0) {
      // reverse engagement: hold brake while (almost) stopped
      if (dt2.gear >= 1 && Math.abs(vF) < 0.8 && c.brake > 0.9 && c.throttle < 0.05) {
        this.reverseTimer += dt;
        if (this.reverseTimer > 0.35) dt2.setGear(-1);
      } else if (dt2.gear === -1 && Math.abs(vF) < 0.8 && c.brake > 0.9) {
        // in reverse the smoother swaps keys: "brake" here means the forward key → back to first
        this.reverseTimer += dt;
        if (this.reverseTimer > 0.2) dt2.setGear(1);
      } else this.reverseTimer = 0;
    }

    /* ---------------------------------------------------- assists ----- */
    // traction control: trim throttle when driven wheels spin
    tel.tcActive = false;
    if (this.assists.tc > 0 && throttle > 0) {
      const thr = this.assists.tc === 2 ? 0.07 : 0.13;
      let worst = 0;
      for (const w of this.wheels) if (w.driven && w.contact) worst = Math.max(worst, Math.abs(w.slipRatio));
      const target = Math.min(0.85, Math.max(0, (worst - thr) / 0.12));
      this.tcCut += (target - this.tcCut) * Math.min(1, dt * 25);
      if (this.tcCut > 0.05) tel.tcActive = true;
      throttle *= 1 - this.tcCut;
    } else this.tcCut = 0;
    // stability control: limit oversteer by cutting throttle and braking the outer front wheel
    let escBrake = 0;
    let escWheel = -1;
    if (this.assists.stability && Math.abs(vF) > 8) {
      const beta = tel.slipBody;
      if (Math.abs(beta) > 0.09) {
        throttle *= 0.4;
        escBrake = Math.min(2500, (Math.abs(beta) - 0.09) * 20000);
        escWheel = beta > 0 ? 1 : 0; // sliding left (rear out to the right) → brake front-right
      }
    }

    /* ---------------------------------------------------- steering ---- */
    // keyboard: angle from the slip-limited filter; analog (bots): fraction of the mechanical lock
    let steer = c.digital ? this.kbd.steerAngle : Math.max(-1, Math.min(1, c.steer)) * this.maxSteer;
    if (this.assists.steering && Math.abs(vF) > 6) {
      // optional extra counter-steer proportional to the body slip angle
      steer += Math.max(-0.15, Math.min(0.15, -tel.slipBody * 0.8));
    }
    const pull = dmg.alignment; // radians, damage-induced pull (0 without damage)
    this.steerAngle = Math.max(-this.maxSteer, Math.min(this.maxSteer, steer)) + pull;
    const ack = 0.12 * Math.sign(this.steerAngle);
    this.wheels[0].steer = this.steerAngle * (1 + ack); // FL (inner when turning left)
    this.wheels[1].steer = this.steerAngle * (1 - ack); // FR
    this.wheels[2].steer = 0;
    this.wheels[3].steer = 0;

    /* ---------------------------------------------------- suspension -- */
    const g = this.ground;
    const hit = this.hit;
    let contacts = 0;
    let rumble = 0;
    for (const w of this.wheels) {
      const hpx = p.x + w.hx * this.lx + w.hy * this.ux + w.hz * this.fx;
      const hpy = p.y + w.hx * this.ly + w.hy * this.uy + w.hz * this.fy;
      const hpz = p.z + w.hx * this.lz + w.hy * this.uz + w.hz * this.fz;
      const maxD = w.restLen + w.radius + dmg.rideDrop(w.key) + 0.05;
      const h = g.cast(hpx, hpy, hpz, -this.ux, -this.uy, -this.uz, maxD, hit);
      w.prevCompression = w.compression;
      w.hpx = hpx;
      w.hpy = hpy;
      w.hpz = hpz;
      // a damaged corner hangs lower: its wheel's full extension with it
      let gd = h ? h.dist : Infinity;
      if (h) {
        // the tyre wraps over what is under it (a rigid ring of its radius, as the tyre models' enveloping): the road
        // a little ahead and behind lifts the wheel by its height less the ring's drop there, so a kerb's sharp edge
        // is met as a rounded rise over ~20 cm instead of a step in one point (that kicked the wheel off the road)
        const R = w.radius;
        for (const x of ENVELOPE_X) {
          const ox = hpx + this.fx * x;
          const oy = hpy + this.fy * x;
          const oz = hpz + this.fz * x;
          const e = g.cast(ox, oy, oz, -this.ux, -this.uy, -this.uz, maxD, this.hit2);
          if (e && e.surface !== 'wall') gd = Math.min(gd, e.dist + (R - Math.sqrt(R * R - x * x)));
        }
      }
      w.groundD = h ? gd - dmg.rideDrop(w.key) : Infinity;
      if (h) {
        w.cpx = h.px;
        w.cpy = h.py;
        w.cpz = h.pz;
        w.nx = h.nx;
        w.ny = h.ny;
        w.nz = h.nz;
        w.surface = h.surface;
        rumble = Math.max(rumble, SURFACE_PROPS[h.surface].bumpy);
      }
    }
    // a flat-spotted tyre shakes the car (the cockpit's vibration, the pad's rumble) at speed
    let flat = 0;
    for (const w of this.wheels) flat = Math.max(flat, w.flatSpot);
    tel.surfaceRumble = Math.max(rumble, flat * 0.6 * Math.min(1, speed / 30));

    // spring + damper + anti-roll between the body and each wheel; the tyre's spring between the wheel and the road
    // (CHASSIS.unsprungKg). The hardpoints' speed along the body's up axis is held through the step.
    const arbF = s.antiRollFront;
    const arbR = s.antiRollRear;
    const C = CHASSIS;
    const vh = this.vhScratch;
    for (let i = 0; i < 4; i++) {
      const w = this.wheels[i];
      const rx = w.hpx - com.x;
      const ry = w.hpy - com.y;
      const rz = w.hpz - com.z;
      vh[i] = (v.x + av.y * rz - av.z * ry) * this.ux + (v.y + av.z * rx - av.x * rz) * this.uy + (v.z + av.x * ry - av.y * rx) * this.uz;
      w.fs = 0;
      w.fz = 0;
    }
    // (a car stepped at half rate: twice the substeps, as short)
    const subs = dt > 0.0125 ? WHEEL_SUB * 2 : WHEEL_SUB;
    const hs = dt / subs;
    for (let sub = 0; sub < subs; sub++) {
      const tau = sub * hs;
      for (let i = 0; i < 4; i++) {
        const w = this.wheels[i];
        const other = this.wheels[i ^ 1];
        const comp = w.restLen - w.hub;
        const rate = w.vw - vh[i]; // + = compressing
        // digressive damper: steep to the knee, gentle beyond it
        const ar = Math.abs(rate);
        const dv = ar <= C.damperKnee ? ar * C.damperLow : C.damperKnee * C.damperLow + (ar - C.damperKnee) * C.damperHigh;
        let fs = w.k * comp + (rate > 0 ? w.cBump : w.cRebound) * Math.sign(rate) * dv * dmg.damperScale(w.key);
        fs += (w.front ? arbF : arbR) * (comp - (other.restLen - other.hub));
        if (comp > w.travel) fs += 350000 * (comp - w.travel); // bump stop
        // the tyre: squashed by how far the wheel's bottom reaches past the road (the road held where it was)
        const gd = w.groundD + vh[i] * tau;
        const defl = w.hub + w.radius - gd;
        let fa = defl > 0 ? Math.max(0, C.tyreRateN * defl - C.tyreDampNs * w.vw) : 0;
        // a flat spot: a short push each revolution, where the flat part meets the road
        if (fa > 0 && w.flatSpot > 0.01) fa += w.flatSpot * 2600 * Math.min(1, speed / 25) * Math.max(0, Math.cos(w.angle)) ** 16;
        w.vw += ((fa - fs) / C.unsprungKg) * hs;
        w.hub += (vh[i] - w.vw) * hs;
        // full extension: the wheel hangs from the body
        if (w.hub > w.restLen) {
          w.hub = w.restLen;
          if (w.vw < vh[i]) w.vw = vh[i];
        }
        w.fs += fs / subs;
        w.fz += fa / subs;
      }
    }
    contacts = 0;
    for (const w of this.wheels) {
      w.compression = Math.max(0, w.restLen - w.hub);
      w.springLen = w.hub;
      w.contact = w.fz > 1 && w.groundD < Infinity;
      if (w.contact) {
        contacts++;
        // the load across the road's surface (the tyre's spring acts along the suspension's axis)
        const nu = w.nx * this.ux + w.ny * this.uy + w.nz * this.uz;
        w.fz /= Math.max(0.5, nu);
      } else w.fz = 0;
    }
    tel.airborne = contacts === 0 ? tel.airborne + dt : 0;

    /* ---------------------------------------------------- drivetrain -- */
    let drivenOmega = 0;
    let nDriven = 0;
    for (const w of this.wheels)
      if (w.driven) {
        drivenOmega += w.omega;
        nDriven++;
      }
    drivenOmega /= Math.max(1, nDriven);
    dt2.starved = this.fuelL !== null && this.fuelL <= 0;
    const axleTorque = dt2.update(dt, throttle, drivenOmega, speed);
    if (this.fuelL !== null && !this.frozen) {
      const power = Math.max(0, dt2.engineTorque) * dt2.rpm * RPM_TO_RADS;
      const used = (power / (FUEL.efficiency * FUEL.jPerL) + FUEL.idleLps) * dt;
      this.fuelL = Math.max(0, this.fuelL - used);
      this.fuelUsedL += used;
      // the car gets lighter as it burns (a full tank is ~90 kg): updated once a second
      if ((this.massTimer -= dt) <= 0) {
        this.massTimer = 1;
        this.updateMass();
      }
    }
    tel.rpm = dt2.rpm;
    tel.gear = dt2.gear;
    if (!this.frozen) {
      const load = Math.min(1.2, (Math.max(0, dt2.engineTorque) * dt2.rpm * RPM_TO_RADS) / Math.max(1, s.powerKw * 1000));
      const airflow = Math.min(1, speed / 45);
      const waterTarget = 80 + 12 * load + 14 * (1 - airflow) + 0.45 * (this.ambientC - 20);
      const oilTarget = waterTarget + 6 + 10 * load;
      this.waterC += (waterTarget - this.waterC) * Math.min(1, dt / 30);
      this.oilC += (oilTarget - this.oilC) * Math.min(1, dt / 70);
    }
    const front = s.drivetrain === 'AWD' ? s.frontTorqueSplit : s.drivetrain === 'FWD' ? 1 : 0;
    this.splitAxle(0, 1, axleTorque * front);
    this.splitAxle(2, 3, axleTorque * (1 - front));

    /* ---------------------------------------------------- brakes ------ */
    tel.absActive = false;
    const brakeTotal = s.brakeTorqueNm * brake;
    for (let i = 0; i < 4; i++) {
      const w = this.wheels[i];
      let bt = ((brakeTotal * (w.front ? s.brakeBiasFront : 1 - s.brakeBiasFront)) / 2) * brakeTempFactor(w.brakeTemp, s.carbonBrakes);
      // ABS: each wheel's valve holds its slip near the tyre's peak. It used to drop to a quarter of the torque
      // whenever slip passed 13 %, so the wheels cycled through the peak and braked ~1.6 g where the tyres held 2+.
      // Released fast in proportion to the overshoot, reapplied more slowly (a modern Bosch M5 does both in ms).
      if (this.assists.abs && bt > 0 && w.contact && Math.abs(vF) > 3) {
        const turn = Math.min(1, Math.abs(w.slipAngle) / this.tire.p.alphaPeak);
        const target = this.tire.p.kappaPeak * (w.front ? 0.95 : CHASSIS.absRear * (1 - CHASSIS.absRearTurn * turn));
        const over = (-w.slipRatio - target) / target;
        if (over > 0) w.abs = Math.max(0.1, w.abs - dt * (12 + 80 * over));
        else w.abs = Math.min(1, w.abs + dt * (4 - 6 * over));
        if (w.abs < 0.98) tel.absActive = true;
        bt *= w.abs;
      } else w.abs = 1;
      if (!w.front) bt += hbTorque;
      if (i === escWheel) bt += escBrake;
      w.brakeTorque = bt;
      // disc temperature: friction power in, airflow out
      const heat = Math.abs(bt * w.omega) * (w.front ? 1 : 0.85);
      const cool = (BRAKE_TEMP.coolBase + BRAKE_TEMP.coolPerMs * speed) * (w.brakeTemp - this.ambientC);
      w.brakeTemp += ((heat - cool) / BRAKE_TEMP.heatCapacity) * dt;
    }

    /* ---------------------------------------------------- tyres ------- */
    const SUB = 4;
    const h = dt / SUB;
    const muBase = s.tyreGrip * this.weatherGrip * this.rubber;
    // body roll per axle (°, + = rolled onto the left wheels), from the spring compressions
    const rollF = (Math.atan2(this.wheels[0].compression - this.wheels[1].compression, this.car.trackFront || 1.6) * 180) / Math.PI;
    const rollR = (Math.atan2(this.wheels[2].compression - this.wheels[3].compression, this.car.trackRear || 1.6) * 180) / Math.PI;
    for (const w of this.wheels) {
      // contact frame
      const sinS = Math.sin(w.steer);
      const cosS = Math.cos(w.steer);
      let wfx = this.fx * cosS + this.lx * sinS;
      let wfy = this.fy * cosS + this.ly * sinS;
      let wfz = this.fz * cosS + this.lz * sinS;
      const nx = w.contact ? w.nx : this.ux;
      const ny = w.contact ? w.ny : this.uy;
      const nz = w.contact ? w.nz : this.uz;
      const dn = wfx * nx + wfy * ny + wfz * nz;
      wfx -= nx * dn;
      wfy -= ny * dn;
      wfz -= nz * dn;
      const fl = Math.hypot(wfx, wfy, wfz) || 1;
      wfx /= fl;
      wfy /= fl;
      wfz /= fl;
      // lateral = n × forward (points to the car's left)
      const wlx = ny * wfz - nz * wfy;
      const wly = nz * wfx - nx * wfz;
      const wlz = nx * wfy - ny * wfx;

      if (!w.contact) {
        // in the air the spring and damper still push on the body, at the hardpoint
        if (w.fs !== 0) body.addForceAtPoint({ x: this.ux * w.fs, y: this.uy * w.fs, z: this.uz * w.fs }, { x: w.hpx, y: w.hpy, z: w.hpz }, true);
        // free wheel: driven torque spins it, brakes stop it
        w.omega += (w.driveTorque / w.inertia) * dt;
        const bd = (w.brakeTorque / w.inertia) * dt;
        w.omega = Math.abs(w.omega) <= bd ? 0 : w.omega - Math.sign(w.omega) * bd;
        w.omega *= 0.998;
        w.fx = w.fy = 0;
        w.angle += w.omega * dt;
        continue;
      }
      // velocity of the contact patch
      const rx = w.cpx - com.x;
      const ry = w.cpy - com.y;
      const rz = w.cpz - com.z;
      const cvx = v.x + av.y * rz - av.z * ry;
      const cvy = v.y + av.z * rx - av.x * rz;
      const cvz = v.z + av.x * ry - av.y * rx;
      const vx = cvx * wfx + cvy * wfy + cvz * wfz;
      const vy = cvx * wlx + cvy * wly + cvz * wlz;
      const surf = SURFACE_PROPS[w.surface];
      // hot pressure from the cold setting (gas law), and what it does to the contact patch and the carcass
      const TP = TYRE_PRESSURE;
      w.pressure = (w.coldPsi + TP.atmPsi) * ((w.temp + 273.15) / (w.setC + 273.15)) - TP.atmPsi;
      const pr = Math.max(0.5, w.pressure / TP.targetPsi);
      const stiff = pr ** TP.stiffExp;
      const flexK = Math.min(1.8, pr ** -TP.flexExp);
      // camber in roll: the wheel leans with the body by what the wishbones don't recover; the loaded (outer) wheel
      // is at its best camber at camberRollRef of roll, the static camber being set for that (CHASSIS)
      const bodyRoll = w.front ? rollF : rollR;
      const lean = CHASSIS.camberRoll * (w.left ? bodyRoll : -bodyRoll);
      const off = lean - CHASSIS.camberRoll * CHASSIS.camberRollRef;
      const camberGrip = 1 - Math.min(0.08, CHASSIS.camberGrip * off * off);
      const mu =
        muBase *
        surf.grip *
        dmg.gripScale(w.key) *
        tyreTempGrip(w.temp, this.compound.optimumC) *
        wearGrip(w.wear) *
        pressureGrip(w.pressure) *
        camberGrip *
        (w.front ? 1 : CHASSIS.rearGrip) *
        (1 - 0.06 * w.flatSpot);
      const fz = w.fz;
      const R = w.radius;
      const den = Math.max(Math.abs(vx), 2.5);
      // lateral slip through the tyre's relaxation length, longer under load (stable at parking speeds)
      const alpha = Math.atan2(-vy, Math.max(Math.abs(vx), 2.5));
      const relax = Math.max(CHASSIS.relaxMin, Math.min(CHASSIS.relaxMax, CHASSIS.relaxM * Math.sqrt(Math.max(0, fz) / w.fz0)));
      w.alphaRelax += (alpha - w.alphaRelax) * Math.min(1, ((Math.abs(vx) + 2) * dt) / relax);
      w.slipAngle = w.alphaRelax;
      // initial slope of the longitudinal curve (N per unit slip ratio)
      const kx = (mu * fz * this.tire.bx * this.tire.cx) / this.tire.p.kappaPeak;
      let fxSum = 0;
      let fySum = 0;
      for (let sub = 0; sub < SUB; sub++) {
        // implicit linear step for wheel spin, then evaluate the non-linear tyre at the new slip
        const tq = w.driveTorque;
        let om = (w.omega + (h / w.inertia) * (tq + (kx * R * vx) / den)) / (1 + (h * kx * R * R) / (w.inertia * den));
        let kappa = (om * R - vx) / den;
        if (Math.abs(kappa) > this.tire.p.kappaPeak * 0.7) {
          // saturated: explicit step with the actual (flat) force
          this.tire.force(kappa, w.slipAngle * stiff, fz, w.fz0, mu, tmpF);
          om = w.omega + ((tq - tmpF[0] * R) / w.inertia) * h;
          kappa = (om * R - vx) / den;
        }
        // brakes: friction torque that can stop but never reverse the wheel
        const bd = (w.brakeTorque / w.inertia) * h;
        if (Math.abs(om) <= bd) om = 0;
        else om -= Math.sign(om) * bd;
        w.omega = om;
        kappa = (om * R - vx) / den;
        this.tire.force(kappa, w.slipAngle * stiff, fz, w.fz0, mu, tmpF);
        fxSum += tmpF[0];
        fySum += tmpF[1];
        w.slipRatio = kappa;
      }
      let fxT = fxSum / SUB;
      const fyT = fySum / SUB;
      // rolling resistance & deep-surface drag
      const roll = Math.min(1, Math.abs(vx) / 0.5);
      fxT -= Math.sign(vx) * roll * fz * (surf.rolling + (surf.drag * Math.abs(vx)) / 1000);
      w.fx = fxT;
      w.fy = fyT;
      w.angle += w.omega * dt;
      // tyre temperature
      const slipPower = Math.abs((fxSum / SUB) * (w.omega * R - vx)) + Math.abs(fyT * vy) * (w.front ? TYRE_TEMP.frontScrub : 1);
      const past = Math.max(0, w.temp - this.compound.optimumC - TYRE_TEMP.windowC);
      const heat =
        (slipPower + (TYRE_TEMP.rolling * fz + TYRE_TEMP.flex * flexK * (Math.abs(fxT) + Math.abs(fyT))) * Math.abs(vx)) / (1 + past / TYRE_TEMP.hotFadeC);
      // water on the track carries heat away (why slicks never reach their window in the rain, and why wets on
      // a wet track stay near their 65 °C instead of cooking: bots' rear wets ran away past 200 °C and spun)
      // tyres sized for the car (tyreHeatScale): more rubber to heat and more surface to cool
      const size = s.tyreHeatScale ?? 1;
      const cool =
        ((TYRE_TEMP.coolBase + TYRE_TEMP.coolPerMs * Math.abs(vx)) * (1 + TYRE_TEMP.wetCool * this.wetness) * (w.temp - this.ambientC) +
          (w.contact ? TYRE_TEMP.road : 0) * (w.temp - this.trackC)) *
        size;
      w.temp += ((heat - cool) / (TYRE_TEMP.heatCapacity * this.compound.heatCap * size)) * dt;
      // tread wear from sliding energy, faster when overheated
      const over = Math.max(0, w.temp - this.compound.optimumC - 15) / 30;
      w.wear = Math.min(1, w.wear + slipPower * dt * WEAR_PER_J * wearRate(this.compound, this.wetness) * (1 + over) * dmg.wearScale(w.key) * (1 + w.flatSpot));
      // locked under braking at speed: the tread scrubs flat where it touches (a second at 150 km/h: a clear thump)
      if (w.contact && brakeIn > 0.25 && Math.abs(vF) > 12 && w.slipRatio < -0.75)
        w.flatSpot = Math.min(1, w.flatSpot + dt * 0.11 * Math.min(2, Math.abs(vF) / 40));
      // the forces on the body: the tyre's grip and the part of the road's push across the suspension's axis (the
      // links carry it), at the contact patch raised towards a roll centre; the suspension's own force along its
      // axis; a share of the longitudinal force at the centre of mass's height (anti-dive / anti-lift / anti-squat)
      const nu = nx * this.ux + ny * this.uy + nz * this.uz;
      const anti = fxT < 0 ? (w.front ? CHASSIS.antiDive : CHASSIS.antiLift) : w.front ? 0 : CHASSIS.antiSquat;
      const fxLink = fxT * (1 - anti);
      const fwx = wfx * fxLink + wlx * fyT + (nx - nu * this.ux) * fz + this.ux * w.fs;
      const fwy = wfy * fxLink + wly * fyT + (ny - nu * this.uy) * fz + this.uy * w.fs;
      const fwz = wfz * fxLink + wlz * fyT + (nz - nu * this.uz) * fz + this.uz * w.fs;
      const lift = 0.12;
      body.addForceAtPoint({ x: fwx, y: fwy, z: fwz }, { x: w.cpx + this.ux * lift, y: w.cpy + this.uy * lift, z: w.cpz + this.uz * lift }, true);
      if (anti > 0 && fxT !== 0) {
        const fa = fxT * anti;
        const hgt = this.comY;
        body.addForceAtPoint({ x: wfx * fa, y: wfy * fa, z: wfz * fa }, { x: w.cpx + this.ux * hgt, y: w.cpy + this.uy * hgt, z: w.cpz + this.uz * hgt }, true);
      }
    }

    /* ---------------------------------------------------- aero -------- */
    // slipstream: the wake of a car ahead lowers drag (and some downforce): set by the session each frame
    // in yaw the car loses downforce (the rear wing first) and gains drag (CHASSIS)
    const beta = Math.abs(vF) > 8 ? Math.atan2(Math.abs(vL), Math.abs(vF)) : 0;
    const yawKeep = Math.max(CHASSIS.yawMin, 1 - CHASSIS.yawLoss * beta * beta);
    const dragArea = s.dragArea * dmg.dragScale() * this.wake.drag * (1 + CHASSIS.yawDrag * beta * beta);
    const fd = 0.5 * this.airDensity * dragArea * speed;
    body.addForce({ x: -fd * v.x, y: -fd * v.y, z: -fd * v.z }, true);
    const W0 = this.wheels;
    const heaveMm = ((W0[0].compression + W0[1].compression - 2 * W0[0].staticComp + W0[2].compression + W0[3].compression - 2 * W0[2].staticComp) / 4) * 1000;
    const heave = Math.max(1 - CHASSIS.heaveMax, Math.min(1 + CHASSIS.heaveMax, 1 + CHASSIS.heavePerMm * heaveMm));
    const df = 0.5 * this.airDensity * s.downforceArea * this.wake.downforce * vF * vF * yawKeep * heave;
    // pitch: the nose down (front springs more compressed than static, the rear less) moves the balance forward
    const W = this.wheels;
    const pitchMm = (((W[0].compression + W[1].compression) / 2 - W[0].staticComp - ((W[2].compression + W[3].compression) / 2 - W[2].staticComp)) * 1000) | 0;
    const shift = Math.max(-CHASSIS.balanceMax, Math.min(CHASSIS.balanceMax, pitchMm * CHASSIS.balancePerMm)) + CHASSIS.yawRear * (1 - yawKeep);
    // damage: the front and the rear lose their own downforce (a broken splitter understeers, a broken wing oversteers)
    const dfF0 = df * Math.max(0.2, Math.min(0.7, s.aeroBalanceFront + shift));
    const dfF = dfF0 * dmg.downforceFront();
    const dfR = (df - dfF0) * dmg.downforceRear();
    const zf = this.car.wheels.FL.position[2];
    const zr = this.car.wheels.RL.position[2];
    body.addForceAtPoint(
      { x: -this.ux * dfF, y: -this.uy * dfF, z: -this.uz * dfF },
      { x: p.x + this.fx * zf, y: p.y + this.fy * zf, z: p.z + this.fz * zf },
      true,
    );
    body.addForceAtPoint(
      { x: -this.ux * dfR, y: -this.uy * dfR, z: -this.uz * dfR },
      { x: p.x + this.fx * zr, y: p.y + this.fy * zr, z: p.z + this.fz * zr },
      true,
    );

    // held when stopped with nothing pressed: only the motion along the car's up axis is kept (the springs). Taking
    // 10 % of the speed away each step let gravity win on any slope: tools/sim/standstill.ts measured a parked car
    // creeping 5-48 cm in 8 s at 19 of 20 places at Spa, and rolling 19 m down the steepest. Latched: once held (or
    // just placed) it stays held until the throttle or a real speed lets it go (set down at Raidillon, 17 %, a car
    // gathered 0.25 m/s before its wheels had all touched, was never held and rolled away at 24 km/h)
    if (throttleIn >= 0.02 || speed > 1.5) this.held = false;
    else if (speed < 0.25 && contacts >= 3) this.held = true;
    if (this.held && contacts >= 2) {
      const along = v.x * this.ux + v.y * this.uy + v.z * this.uz;
      HOLD.x = this.ux * along;
      HOLD.y = this.uy * along;
      HOLD.z = this.uz * along;
      body.setLinvel(HOLD, true);
    }
  }

  /** Limited-slip differential: open split plus a speed-difference locking torque. */
  private splitAxle(a: number, b: number, torque: number): void {
    const wa = this.wheels[a];
    const wb = this.wheels[b];
    if (torque === 0 && !wa.driven) {
      wa.driveTorque = wb.driveTorque = 0;
      return;
    }
    // preload, then the ramp: the power ramp on drive, the coast ramp (less) on the overrun (CHASSIS)
    const lock = this.specs.diffLock * (torque >= 0 ? 1 : CHASSIS.diffCoast);
    const d = wa.omega - wb.omega;
    const limit = CHASSIS.diffPreload + lock * Math.abs(torque) * 0.5;
    const bias = Math.max(-limit, Math.min(limit, d * 90));
    wa.driveTorque = torque / 2 - bias;
    wb.driveTorque = torque / 2 + bias;
  }

  shift(dir: 1 | -1): void {
    this.drivetrain.requestShift(dir);
  }

  /** An axle's peak slip angle now (rad): later under load (TireModel.force), from its wheels' loads. */
  peakSlip(front: boolean): number {
    const a = front ? 0 : 2;
    const w0 = this.wheels[a];
    const w1 = this.wheels[a + 1];
    const r = Math.min(2.5, Math.max(0.3, (w0.fz + w1.fz) / Math.max(1, w0.fz0 + w1.fz0)));
    return this.tire.p.alphaPeak * Math.pow(r, 0.25);
  }

  get rpmRatio(): number {
    return this.drivetrain.rpm / this.specs.redlineRpm;
  }

  /** Angular speed (rad/s) at the wheels in the current gear at a given rpm (debug/UI). */
  wheelOmegaAt(rpm: number): number {
    const r = this.drivetrain.ratio();
    return r === 0 ? 0 : (rpm * RPM_TO_RADS) / r;
  }

  dispose(): void {
    this.world.removeRigidBody(this.body);
  }
}
