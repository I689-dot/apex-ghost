import { FINISH_TIMEOUT_MS, MAX_PLAUSIBLE_SPEED_MS, RACE_LAPS } from './constants';
import { crossesGate, nearestCenterlineIndex, progressAt, wrapDelta, type TrackRaceData } from './track';

export type RaceEvent =
  | {
      type: 'lap';
      playerId: string;
      lap: number;
      /** Lap time including penalties (what counts). */
      lapMs: number;
      /** Time penalties added to this lap. */
      penaltyMs: number;
      sectors: number[];
      best: boolean;
      /** Timed and plausible: false only for the out lap and impossibly fast laps. */
      valid: boolean;
      outLap: boolean;
    }
  | {
      type: 'penalty';
      playerId: string;
      reason: PenaltyReason;
      /** Time added (0 for a warning or an excursion without advantage). */
      ms: number;
      lapPenaltyMs: number;
      /** Track-limits warning number (1…PENALTY.limitsWarnings), when this excursion was only a warning. */
      warning?: number;
      /** Off but slower: no advantage gained, no penalty. */
      noAdvantage?: boolean;
      /** Race control: a drive-through to serve (ms is 0 until it is converted into time). */
      driveThrough?: boolean;
      /** Waived: the car had just been hit by another one (pushed off, spun, reset or rejoined after it). */
      contact?: boolean;
      /** Practice / qualifying: the lap in progress no longer counts (deleted, as in real sessions). */
      invalidated?: boolean;
      /** Race: the black and white flag (the last warning before track-limit penalties). */
      blackWhite?: boolean;
      /** Left the track and gained an advantage (a cut): the time gained, ms. */
      gainMs?: number;
    }
  | { type: 'sector'; playerId: string; sector: number; ms: number }
  | { type: 'finish'; playerId: string; totalMs: number }
  /** A drive-through served, or the mandatory stop (with the driver change) made inside the pit window. */
  | { type: 'served'; playerId: string; what: 'drive-through' | 'stop' }
  | { type: 'flag' }
  | { type: 'rejected'; playerId: string; reason: string };

export type PenaltyReason =
  | 'track-limits'
  | 'reset'
  | 'shortcut'
  /** Race control (raceControl.ts): overtaking under the safety car, a full-course yellow or a yellow flag. */
  | 'overtake-sc'
  | 'overtake-fcy'
  | 'overtake-yellow'
  /** Overtook the safety car itself. */
  | 'passed-sc'
  /** Held up the cars lapping it for too long under blue flags. */
  | 'blue-flags'
  /** No mandatory stop in the pit window (race with the pit-window rule). */
  | 'missed-stop'
  /** A drive-through not served within PENALTY.serveLaps laps (or given too late to serve): converted into time. */
  | 'unserved';

/**
 * Track limits and cutting, after the real rules (FIA International Sporting Code App. L ch. IV art. 2, F1 and SRO
 * GT World Challenge race-control practice):
 *  - the white line is the edge of the track; a car has left it when all four wheels are beyond the line (kerbs
 *    outside it are not track), held for a moment (TrackLimits, client);
 *  - practice and qualifying: the lap is deleted (it stays on the timing screen, invalid: no best lap, no record);
 *  - the race: the first limitsWarnings excursions are warnings, the last of them with the black and white flag; each
 *    one after that is limitsPenaltyMs. An excursion that only lost time (a spin, a slide into the gravel) is no
 *    strike;
 *  - leaving the track and gaining an advantage (a cut): judged by the track it skipped, not by the speed it lost (a
 *    cut across the grass is slower through the grass and still saves seconds): the distance along the track covered
 *    against the distance driven, and the time gained against covering that stretch at the entry speed. The race:
 *    cutMs, or cutBigMs above cutBigGainMs; the lap no longer counts as a fastest lap either;
 *  - forced off (hit by another car shortly before): nothing;
 *  - reset to the track: the lap deleted (practice / qualifying), resetMs (the race);
 *  - checkpoints skipped (a cut too far from the track for the excursion check: the car went round a whole part of
 *    the lap): as a cut, cutMs in the race, cutBigMs when it skipped more than shortcutBigM of track.
 */
export const PENALTY = {
  limitsWarnings: 3,
  limitsPenaltyMs: 5000,
  /** Lost more than this share of the speed while off, and skipped nothing: an accident, not a strike. */
  accidentSlowdown: 0.5,
  /** A cut: the track covered while off, less this share (the racing line is shorter than the centreline in a
   * corner), exceeds the distance driven by more than cutSavedM, or the time gained exceeds cutGainMs. */
  lineAllowance: 0.1,
  cutSavedM: 6,
  cutGainMs: 400,
  cutMs: 5000,
  cutBigMs: 10_000,
  cutBigGainMs: 2000,
  resetMs: 5000,
  /** Checkpoints skipped over more than this much track (m): the big cut penalty. */
  shortcutBigM: 60,
  /** A checkpoint up to this far ahead (m of track) is accepted, the ones in between count as skipped; a bigger
   * jump is not a shortcut but a teleport/cheat and gets no credit at all. */
  maxSkipM: 300,
  /** Drive-throughs must be served within this many laps (SRO and FIA practice: three); later or in the last laps
   * of the race they become time: the drive-through's cost (driveThroughCostMs), plus this when left unserved. */
  serveLaps: 3,
  unservedExtraMs: 10_000,
  /** No stop in the pit window: more than any stop costs (the real rule disqualifies). */
  missedStopMs: 90_000,
  /** A pit-lane pass that stops longer than this is a stop, not a drive-through. */
  driveThroughMaxStopMs: 1500,
  /** Hit by another car this recently (ms): leaving the track, resetting or rejoining past a checkpoint is not
   * penalised (the car was pushed off, it gained nothing). */
  contactGraceMs: 12_000,
};

/**
 * The mandatory stop of the pit-window rule, after GT World Challenge Sprint: one stop with a driver change, in a
 * window around mid-race (there 25–35 min of a 60 min race). Here by laps: the stop must start on a lap from `open`
 * to `close` (the lap in progress, 1-based), never on the last lap. `minStopMs`: how long the car has to stand in
 * its box (the driver change; the crew changes tyres meanwhile).
 */
export const PIT_WINDOW = {
  openShare: 0.4,
  closeShare: 0.6,
  /** A timed race: the car must cross the pit entry from 25:00 to 34:59 of a 60 min race (SRO GTWC 2026 Sporting
   * Regulations, art. 418.1), the same shares of any length. */
  timedOpenShare: 25 / 60,
  timedCloseShare: 35 / 60,
  minStopMs: 20_000,
  /** Position samples are 50 ms apart and the car rolls into its box: a 20 s driver change measures a little short. */
  toleranceMs: 1500,
};

export function pitWindowLaps(laps: number): { open: number; close: number } {
  const open = Math.max(1, Math.floor(laps * PIT_WINDOW.openShare));
  return { open, close: Math.max(open, Math.min(laps - 1, Math.ceil(laps * PIT_WINDOW.closeShare))) };
}

/**
 * After the winner of a lap-count race finishes, the others finish the lap they are on: they get 1.3 of the winner's
 * average lap, and FINISH_TIMEOUT_MS at least (a flat minute cut off a car one pit stop behind at the Nürburgring).
 */
export function finishGraceMs(winnerMs: number, laps: number): number {
  return Math.max(FINISH_TIMEOUT_MS, laps > 0 ? (winnerMs / laps) * 1.3 : 0);
}

/** Time a drive-through costs (ms): the pit lane at the limiter instead of the track at racing speed, plus slowing
 * down and accelerating again. Nürburgring GP (770 m lane, 60 km/h): ~33 s. */
export function driveThroughCostMs(track: TrackRaceData): number {
  const lane = track.pitLaneM ?? 0;
  if (lane <= 0) return 30_000;
  const s = lane / (60 / 3.6) - lane / 50 + 2;
  return Math.round(Math.min(45, Math.max(15, s))) * 1000;
}

/**
 * How long a driver's own tow to the pits takes in the race (ms): the rest of the way to the pit entry and half the
 * lane at 108 km/h, at least 30 s (never quicker than driving there; as the bots' tow).
 */
export function towCostMs(track: TrackRaceData, s: number): number {
  const toEntry = wrapDelta(s, track.pitEntryS ?? 0, track.length);
  const ahead = toEntry < 0 ? toEntry + track.length : toEntry;
  return Math.round(Math.max(30, (ahead + (track.pitLaneM ?? 0) / 2) / 30)) * 1000;
}

export interface PlayerRaceState {
  id: string;
  /** Laps completed, the out lap included. */
  laps: number;
  /** Time penalties collected on the lap in progress (ms). */
  lapPenaltyMs: number;
  /** Start of the current track-limits excursion (server ms), or null when on track. */
  offSince: number | null;
  /** Last time an off-track sample was seen. */
  offLast: number;
  /** Speed when the excursion began, and the lowest during it (m/s). */
  offSpeed0: number;
  offMinSpeed: number;
  /** Race distance when the excursion began, and the distance driven since (m): the cut check. */
  offDist0: number;
  offPath: number;
  /** Checkpoints were skipped during this excursion (penalised there already). */
  offSkipped: boolean;
  /** The excursion began on the previous lap (it was charged to that lap at the line). */
  offCarried: boolean;
  /** The lap in progress no longer counts (track limits, a cut or a reset in practice / qualifying; a cut in the
   * race: no fastest lap). */
  lapInvalid: boolean;
  /** Track-limits warnings used this session. */
  limitWarnings: number;
  /** Last time the car was reported hit by another car (FLAG_HIT samples), server ms. */
  hitAt: number;
  /** Has got going (over 15 m/s) since the start or its last pit stop: only then can it be "stopped on track". */
  rolling: boolean;
  /** Speed from the last two samples (m/s). */
  speed: number;
  /** The speed smoothed over about half a second (m/s): what the excursion checks compare (one sample is noisy). */
  speedSmooth: number;
  /** The lap in progress is an out lap (from the grid or from the pits): never timed. */
  outLap: boolean;
  /** In the garage (pit stop). */
  inPit: boolean;
  pitStops: number;
  /** Lap in progress (1-based) when the car entered the pit lane, when (server ms), and how long it has stood
   * still in it (ms). */
  pitLap: number;
  pitInMs: number;
  stoppedMs: number;
  /** A driver's own tow in the race: leaving the lane before this costs the rest of the wait (ms; 0: no tow). */
  towReadyMs: number;
  /** Pit-window rule: the mandatory stop is done. */
  stopDone: boolean;
  /** Drive-throughs to serve, with the lap count when each was given. */
  driveThroughs: { reason: PenaltyReason; lap: number }[];
  /** In the pit lane to serve one. */
  servingDt: boolean;
  validLaps: number;
  nextGate: number;
  /** Non-zero gates passed in the current lap (-1 before the first line crossing). */
  passed: number;
  lapStartMs: number;
  sectorStartMs: number;
  sectors: number[];
  lastLapMs: number | null;
  bestLapMs: number | null;
  bestSectors: number[];
  finishedMs: number | null;
  dnf: boolean;
  penaltyMs: number;
  resets: number;
  suspicious: number;
  /** Last accepted sample. */
  hasPos: boolean;
  lx: number;
  ly: number;
  lz: number;
  lt: number;
  clIndex: number;
  progressS: number;
  raceDist: number;
}

export interface Standing {
  id: string;
  position: number;
  laps: number;
  raceDist: number;
  lastLapMs: number | null;
  /** Best valid timed lap: this decides the classification. */
  bestLapMs: number | null;
  finishedMs: number | null;
  dnf: boolean;
  penaltyMs: number;
  /** Gap of the best lap to the session's best lap. */
  gapMs: number | null;
  validLaps: number;
  /** Penalties on the lap in progress (ms). */
  lapPenaltyMs: number;
  inPit: boolean;
  /** On an out lap (from the grid or the pits): not timed. */
  outLap: boolean;
  /** Sector times of the best lap (ms). */
  bestSectors: number[];
  /** Drive-throughs still to serve. */
  driveThroughs: number;
  /** Pit-window rule: the mandatory stop is done. */
  stopDone: boolean;
}

/**
 * Server-authoritative session logic (qualifying format, as in GT3 championships):
 *  - lap 1 from the grid is an untimed out lap, so grid position never matters;
 *  - a timed session: drive as many laps as you like until the chequered flag (`sessionMs`), then finish the lap
 *    you are on; the best *valid* lap decides the order. (A lap-count mode, `laps`, remains for tests.)
 *  - pit stops: the car goes to the garage, the next lap is an out lap; the session clock keeps running;
 *  - laps always count: track limits, resets and shortcuts add time penalties (PENALTY) instead;
 *  - checkpoints (gates every ~35 m) are crossed in order; one up to PENALTY.maxSkipM ahead is accepted and the
 *    skipped ones are a shortcut, so a missed checkpoint never freezes the lap.
 * Consumes position samples (server-clock time), detects gate crossings in order, times laps and sectors.
 * Clients never report laps; they can only send positions (and the off-track flag).
 */
export class RaceTracker {
  readonly players = new Map<string, PlayerRaceState>();
  /** Lap-count mode: timed laps after the out lap (0 = timed session). */
  readonly laps: number;
  /** Timed session: when the chequered flag falls (server clock), or null in lap-count mode. */
  readonly flagAt: number | null;
  firstFinishMs: number | null = null;
  flagShown = false;
  /** Race (after qualifying): no out lap, finish after `laps`, everyone finishes on the lap the leader does. */
  readonly isRace: boolean = false;
  /** Race with the pit-window rule: its laps, or null. */
  readonly pitWindow: { open: number; close: number } | null = null;
  /** A timed race (GT3 style): when its time is up (server ms; the leader's next crossing gets the flag), and its
   * pit window in time (when the pit entry must be crossed), or null. */
  readonly raceEndAt: number | null = null;
  readonly pitWindowMs: { open: number; close: number } | null = null;
  readonly driveThroughMs: number;

  constructor(
    readonly track: TrackRaceData,
    readonly startMs: number,
    mode: number | { sessionMs: number } | { raceLaps: number; pitWindow?: boolean } | { raceMs: number; pitWindow?: boolean } = RACE_LAPS,
  ) {
    this.driveThroughMs = driveThroughCostMs(track);
    if (typeof mode === 'number') {
      this.laps = mode;
      this.flagAt = null;
    } else if ('raceMs' in mode) {
      // a timed race (as GT World Challenge's are): the leader is shown the flag when crossing the line after the
      // time is up, everyone else finishes the lap they are on (SRO 2026 art. 4.3, 42.1); laps decide, then order
      this.laps = 0;
      this.flagAt = null;
      this.isRace = true;
      this.raceEndAt = startMs + mode.raceMs;
      if (mode.pitWindow && mode.raceMs >= 6 * 60_000)
        this.pitWindowMs = { open: startMs + mode.raceMs * PIT_WINDOW.timedOpenShare, close: startMs + mode.raceMs * PIT_WINDOW.timedCloseShare };
    } else if ('raceLaps' in mode) {
      // the race: standing start, every lap timed from the green light, finish after raceLaps
      this.laps = mode.raceLaps;
      this.flagAt = null;
      this.isRace = true;
      if (mode.pitWindow && mode.raceLaps >= 2) this.pitWindow = pitWindowLaps(mode.raceLaps);
    } else {
      this.laps = 0;
      this.flagAt = startMs + mode.sessionMs;
    }
  }

  /**
   * The car enters the pit lane: the lap in progress is lost, gates are ignored inside the lane (it runs
   * beside the circuit) and the lap after the pit exit is an out lap.
   */
  pitIn(id: string, t: number, out: RaceEvent[] = []): RaceEvent[] {
    const p = this.players.get(id);
    if (!p || p.dnf || p.finishedMs !== null || p.inPit) return out;
    // only where the lane leaves the track (pit in / out anywhere else would be free laps: each pass of the lane
    // completes a race lap)
    if (!this.near(p, this.track.pitEntryS, -60, 450)) return out;
    return this.enterPit(p, t, out);
  }

  /**
   * A tow to the pits (iRacing's, after a wreck): the car is put in its box from wherever it was, as a pit in. Its
   * lap ends at the pit exit as for any stop; whoever tows holds it in the box for the time the tow takes (at least
   * the time to drive there), so it gains nothing. `own`: a driver towing their own car: in the race the tracker
   * holds them to that time itself (towCostMs; leaving earlier adds the rest as a penalty).
   */
  tow(id: string, t: number, out: RaceEvent[] = [], own = false): RaceEvent[] {
    const p = this.players.get(id);
    if (!p || p.dnf || p.finishedMs !== null || p.inPit) return out;
    // it is somewhere else now: found again by a full search (not near where it was)
    p.hasPos = false;
    this.enterPit(p, t, out);
    if (own && this.isRace) p.towReadyMs = t + towCostMs(this.track, p.progressS);
    return out;
  }

  private enterPit(p: PlayerRaceState, t: number, out: RaceEvent[]): RaceEvent[] {
    p.inPit = true;
    p.rolling = false;
    p.pitStops++;
    p.pitLap = p.laps + 1;
    p.pitInMs = t;
    p.stoppedMs = 0;
    p.towReadyMs = 0;
    p.servingDt = this.isRace && p.driveThroughs.length > 0;
    if (!this.isRace) {
      // qualifying: the lap in progress is lost, the next one is an out lap
      p.outLap = true;
      p.lapPenaltyMs = 0;
      p.lapInvalid = false;
    }
    p.offSince = null;
    p.sectors = [];
    // after the flag, coming into the pits ends the session
    if (this.flagAt !== null && t >= this.flagAt) this.finish(p, t, out);
    return out;
  }

  /** The car leaves the pit lane at lap distance `exitS`: the out lap continues from the next gate. */
  pitOut(id: string, exitS: number, t?: number, out: RaceEvent[] = []): void {
    const p = this.players.get(id);
    if (!p || !p.inPit) return;
    // (2 s of grace for the messages' way)
    if (t !== undefined && p.towReadyMs - t > 2000) this.addPenalty(p, 'reset', p.towReadyMs - t, out);
    p.towReadyMs = 0;
    if (!this.near(p, exitS, -450, 60)) {
      // left the lane before its end (back onto the track): no lap through the pits, the gates go on from here
      p.inPit = false;
      p.servingDt = false;
      return;
    }
    const gates = this.track.gates;
    let gi = gates.findIndex((g, i) => i > 0 && g.s > exitS + 5);
    if (gi < 0) gi = 0;
    p.inPit = false;
    p.nextGate = gi;
    p.passed = gi === 0 ? gates.length - 1 : gi - 1;
    p.hasPos = false;
    // straight through the lane serves a drive-through; a stop in the window (long enough to change drivers) is
    // the mandatory stop (both judged from the car's own positions: it has to stand still in its box)
    if (p.servingDt && p.stoppedMs < PENALTY.driveThroughMaxStopMs) {
      p.driveThroughs.shift();
      out.push({ type: 'served', playerId: p.id, what: 'drive-through' });
    }
    p.servingDt = false;
    const w = this.pitWindow;
    const wt = this.pitWindowMs;
    const inWindow = w ? p.pitLap >= w.open && p.pitLap <= w.close : wt ? p.pitInMs >= wt.open && p.pitInMs < wt.close : false;
    if (inWindow && !p.stopDone && p.stoppedMs >= PIT_WINDOW.minStopMs - PIT_WINDOW.toleranceMs) {
      p.stopDone = true;
      out.push({ type: 'served', playerId: p.id, what: 'stop' });
    }
    // the race: the pit lane runs past the line, so the lap of the stop ends here
    if (this.isRace && t !== undefined && p.finishedMs === null) {
      const lapMs = t - p.lapStartMs;
      p.laps++;
      p.lastLapMs = lapMs + p.lapPenaltyMs;
      out.push({
        type: 'lap',
        playerId: p.id,
        lap: p.laps,
        lapMs: p.lastLapMs,
        penaltyMs: p.lapPenaltyMs,
        sectors: [],
        best: false,
        // a lap cut before the pits stays invalid (it paid the clean-lap rewards: the audit, A-SESS-7)
        valid: !p.lapInvalid,
        outLap: false,
      });
      p.lapStartMs = t;
      p.sectorStartMs = t;
      p.sectors = [];
      p.lapPenaltyMs = 0;
      p.lapInvalid = false;
      if (this.raceDone(p, t)) this.finish(p, t, out);
    }
  }

  /**
   * A race car crossing the line at t has finished: its laps are done (a lap race), or the time is up and it leads
   * (a timed race), or the winner has finished already (the rest finish the lap they are on).
   */
  private raceDone(p: PlayerRaceState, t: number): boolean {
    if (this.firstFinishMs !== null && t >= this.firstFinishMs) return true;
    if (this.raceEndAt === null) return p.laps >= this.laps;
    if (t < this.raceEndAt) return false;
    // the leader: nobody still running has covered more of the race
    for (const o of this.players.values()) if (o !== p && !o.dnf && o.finishedMs === null && o.raceDist > p.raceDist + 1) return false;
    return true;
  }

  /** The car's last known lap distance is from `before` to `after` metres around s (true without s or a position). */
  private near(p: PlayerRaceState, s: number | null | undefined, before: number, after: number): boolean {
    if (s === null || s === undefined || !p.hasPos) return true;
    const d = wrapDelta(s, p.progressS, this.track.length);
    return d >= before && d <= after;
  }

  private finish(p: PlayerRaceState, t: number, out: RaceEvent[]): void {
    if (p.finishedMs !== null) return;
    p.finishedMs = t - this.startMs;
    if (this.isRace) {
      // drive-throughs that could not be served any more become their cost in time; no mandatory stop: a big one
      for (const d of p.driveThroughs) this.addPenalty(p, d.reason, this.driveThroughMs, out);
      p.driveThroughs = [];
      if (this.pitWindow && !p.stopDone) this.addPenalty(p, 'missed-stop', PENALTY.missedStopMs, out);
    }
    if (this.firstFinishMs === null) this.firstFinishMs = t;
    out.push({ type: 'finish', playerId: p.id, totalMs: p.finishedMs });
  }

  /**
   * Call regularly with the server time: shows the chequered flag once, and finishes the session for cars
   * that are in the garage when it falls.
   */
  checkFlag(t: number, out: RaceEvent[] = []): RaceEvent[] {
    if (this.flagAt === null || t < this.flagAt) return out;
    if (!this.flagShown) {
      this.flagShown = true;
      out.push({ type: 'flag' });
    }
    for (const p of this.players.values()) if (p.inPit && !p.dnf) this.finish(p, t, out);
    return out;
  }

  addPlayer(id: string): PlayerRaceState {
    const g = this.track.firstGate;
    const p: PlayerRaceState = {
      id,
      laps: 0,
      lapPenaltyMs: 0,
      offSince: null,
      offLast: 0,
      offSpeed0: 0,
      offMinSpeed: 0,
      offDist0: 0,
      offPath: 0,
      offSkipped: false,
      offCarried: false,
      lapInvalid: false,
      limitWarnings: 0,
      hitAt: -1e12,
      rolling: false,
      speed: 0,
      speedSmooth: 0,
      outLap: true,
      inPit: false,
      pitStops: 0,
      pitLap: 0,
      pitInMs: 0,
      stoppedMs: 0,
      towReadyMs: 0,
      stopDone: false,
      driveThroughs: [],
      servingDt: false,
      validLaps: 0,
      nextGate: g,
      passed: g === 0 ? -1 : g - 1,
      lapStartMs: this.startMs,
      sectorStartMs: this.startMs,
      sectors: [],
      lastLapMs: null,
      bestLapMs: null,
      bestSectors: [],
      finishedMs: null,
      dnf: false,
      penaltyMs: 0,
      resets: 0,
      suspicious: 0,
      hasPos: false,
      lx: 0,
      ly: 0,
      lz: 0,
      lt: 0,
      clIndex: -1,
      progressS: 0,
      raceDist: -1e6,
    };
    if (this.isRace) p.outLap = false;
    this.players.set(id, p);
    return p;
  }

  markDnf(id: string): void {
    const p = this.players.get(id);
    if (p && p.finishedMs === null) p.dnf = true;
  }

  /**
   * Feed one position sample. `reset` = the client teleported back to its last checkpoint;
   * `offTrack` = all four wheels beyond the track limits in this sample.
   * Returns events (laps, sectors, finish). Allocation only happens when an event fires.
   */
  ingest(id: string, t: number, x: number, y: number, z: number, reset: boolean, out: RaceEvent[] = [], offTrack = false, hit = false): RaceEvent[] {
    const p = this.players.get(id);
    if (!p || p.dnf || p.finishedMs !== null) return out;
    if (t < this.startMs - 10_000) return out;
    if (hit) p.hitAt = Math.max(p.hitAt, t);
    if (p.hasPos && t > p.lt) {
      p.speed = Math.hypot(x - p.lx, z - p.lz) / ((t - p.lt) / 1000);
      if (!reset && p.speed < 120) p.speedSmooth += (p.speed - p.speedSmooth) * Math.min(1, (t - p.lt) / 500);
      if (p.inPit && p.speed < 1) p.stoppedMs += t - p.lt;
      // a teleport (reset) is no proof of moving
      if (!p.inPit && !reset && t >= this.startMs && p.speed > 15 && p.speed < 120) p.rolling = true;
    }
    if (t >= this.startMs && !p.inPit) {
      if (offTrack && !reset) {
        if (p.offSince === null) {
          p.offSince = t;
          p.offSpeed0 = p.speedSmooth;
          p.offMinSpeed = p.speedSmooth;
          p.offDist0 = p.raceDist;
          p.offPath = 0;
          p.offSkipped = false;
          p.offCarried = false;
        } else if (p.hasPos) p.offPath += Math.hypot(x - p.lx, z - p.lz);
        p.offLast = t;
        p.offMinSpeed = Math.min(p.offMinSpeed, p.speedSmooth);
      } else if (p.offSince !== null) {
        // a reset ends the excursion without judging it (the reset itself is judged)
        if (reset) p.offSince = null;
        else this.closeExcursion(p, out);
      }
    }
    const tr = this.track;
    const n = tr.gates.length;

    if (!p.hasPos || p.inPit) {
      // in the pit lane only the position is tracked (it runs beside the circuit: no gate credit)
      this.place(p, t, x, y, z, !p.hasPos);
      return out;
    }
    const dt = (t - p.lt) / 1000;
    if (dt <= 0) return out; // out-of-order or duplicate
    const dx = x - p.lx;
    const dy = y - p.ly;
    const dz = z - p.lz;
    const dist = Math.sqrt(dx * dx + dy * dy + dz * dz);

    if (reset) {
      // Resets may only bring the car back to (near) the last gate it legitimately passed.
      const last = tr.gates[(p.nextGate - 1 + n) % n];
      const ex = x - last.p[0];
      const ez = z - last.p[2];
      if (p.passed >= 0 && ex * ex + ez * ez > 40 * 40 && dist > 5) {
        p.suspicious++;
        out.push({ type: 'rejected', playerId: id, reason: 'reset-far-from-checkpoint' });
      }
      p.resets++;
      p.offSince = null;
      if (t >= this.startMs && !p.outLap) {
        if (this.wasHit(p, t)) out.push({ type: 'penalty', playerId: id, reason: 'reset', ms: 0, lapPenaltyMs: p.lapPenaltyMs, contact: true });
        else if (!this.isRace) this.invalidate(p, 'reset', out);
        else this.addPenalty(p, 'reset', PENALTY.resetMs, out);
      }
      this.place(p, t, x, y, z, true);
      return out;
    }

    if (dist / Math.max(dt, 0.02) > MAX_PLAUSIBLE_SPEED_MS && dist > 8) {
      // Teleport / speed hack: accept the new position but give no gate credit for the jump.
      p.suspicious++;
      out.push({ type: 'rejected', playerId: id, reason: 'implausible-speed' });
      this.place(p, t, x, y, z, true);
      return out;
    }

    // Cross as many gates as the segment covers (packet loss can skip several samples).
    let sNew: number | undefined;
    let ax = p.lx;
    let ay = p.ly;
    let az = p.lz;
    let at = p.lt;
    for (let guard = 0; guard < n; guard++) {
      let gi = p.nextGate;
      let f = crossesGate(tr.gates[gi], ax, ay, az, x, y, z);
      if (f < 0) {
        // a checkpoint further on (a cut, or a missed sample): accept it if the car really is there along the
        // track (in a hairpin a later gate can lie right beside it), the ones in between were skipped
        sNew ??= progressAt(tr, nearestCenterlineIndex(tr, x, y, z, p.clIndex), x, z);
        for (let k = 1; k < n && f < 0; k++) {
          const cand = (p.nextGate + k) % n;
          const ahead = wrapDelta(tr.gates[p.nextGate].s, tr.gates[cand].s, tr.length);
          if (ahead > PENALTY.maxSkipM || ahead < 0) break;
          const off = wrapDelta(tr.gates[cand].s, sNew, tr.length);
          if (off < -15 || off > 60) continue;
          const fc = crossesGate(tr.gates[cand], ax, ay, az, x, y, z);
          if (fc >= 0) {
            gi = cand;
            f = fc;
          }
        }
        if (f < 0) break;
      }
      const g = tr.gates[gi];
      const tc = at + (t - at) * f;
      if (gi !== p.nextGate) {
        const skipped = wrapDelta(tr.gates[p.nextGate].s, g.s, tr.length);
        const counts = !p.outLap && p.passed >= 0;
        for (let k = p.nextGate; k !== gi; k = (k + 1) % n) this.onGate(p, k, tc, out);
        if (p.offSince !== null) p.offSkipped = true;
        if (counts && this.wasHit(p, tc)) out.push({ type: 'penalty', playerId: p.id, reason: 'shortcut', ms: 0, lapPenaltyMs: p.lapPenaltyMs, contact: true });
        else if (counts && !this.isRace) this.invalidate(p, 'shortcut', out);
        else if (counts) {
          p.lapInvalid = true;
          this.addPenalty(p, 'shortcut', skipped > PENALTY.shortcutBigM ? PENALTY.cutBigMs : PENALTY.cutMs, out);
        }
      }
      this.onGate(p, gi, tc, out);
      if (p.finishedMs !== null) break;
      // continue from the crossing point
      ax = ax + (x - ax) * f;
      ay = ay + (y - ay) * f;
      az = az + (z - az) * f;
      at = tc;
      // nudge past the plane to avoid re-crossing the same gate
      ax += g.d[0] * 1e-3;
      az += g.d[2] * 1e-3;
    }
    this.place(p, t, x, y, z, false);
    return out;
  }

  private onGate(p: PlayerRaceState, gi: number, tc: number, out: RaceEvent[]): void {
    const tr = this.track;
    const n = tr.gates.length;
    if (gi === 0) {
      if (p.passed === n - 1) {
        // lap complete
        const lapMs = tc - p.lapStartMs;
        const s3 = tc - p.sectorStartMs;
        p.sectors.push(s3);
        out.push({ type: 'sector', playerId: p.id, sector: 2, ms: s3 });
        if (lapMs < tr.minLapMs) {
          p.suspicious++;
          out.push({ type: 'rejected', playerId: p.id, reason: 'lap-too-fast' });
        }
        const outLap = p.outLap;
        // a lap that ends off the track is deleted (practice / qualifying); the excursion is judged once, when the car
        // is back on the track (counting it here too gave two strikes for one excursion), and only a cut costs the
        // new lap as well
        if (p.offSince !== null) {
          if (!this.isRace) this.invalidate(p, 'track-limits', out);
          p.offCarried = true;
        }
        const penaltyMs = outLap ? 0 : p.lapPenaltyMs;
        const timed = lapMs + penaltyMs;
        const valid = !outLap && lapMs >= tr.minLapMs && !p.lapInvalid;
        const best = valid && (p.bestLapMs === null || timed < p.bestLapMs);
        if (best) {
          p.bestLapMs = timed;
          p.bestSectors = p.sectors.slice();
        }
        if (valid) p.validLaps++;
        p.lastLapMs = outLap ? lapMs : timed;
        p.laps++;
        out.push({ type: 'lap', playerId: p.id, lap: p.laps, lapMs: timed, penaltyMs, sectors: p.sectors.slice(), best, valid, outLap });
        p.lapStartMs = tc;
        p.sectorStartMs = tc;
        p.sectors = [];
        p.passed = 0;
        p.lapPenaltyMs = 0;
        p.lapInvalid = false;
        p.outLap = false;
        // drive-throughs not served in time become time (with a surcharge)
        while (p.driveThroughs.length && p.laps - p.driveThroughs[0].lap >= PENALTY.serveLaps) {
          p.driveThroughs.shift();
          this.addPenalty(p, 'unserved', this.driveThroughMs + PENALTY.unservedExtraMs, out);
        }
        // the race: the chequered flag is shown to the leader after `laps`; everyone else finishes the lap they are on
        const lapsDone = this.isRace ? this.raceDone(p, tc) : this.laps > 0 && p.laps >= this.laps + 1;
        const flagged = this.flagAt !== null && tc >= this.flagAt;
        if (lapsDone || flagged) this.finish(p, tc, out);
      } else {
        // first crossing after the grid or the pit exit: the out lap ends here and the timed lap starts
        p.passed = 0;
        if (p.outLap && p.laps > 0) {
          p.outLap = false;
          p.lapPenaltyMs = 0;
          p.lapInvalid = false;
          p.offSince = null;
          p.lapStartMs = tc;
          p.sectorStartMs = tc;
          p.sectors = [];
          if (this.flagAt !== null && tc >= this.flagAt) this.finish(p, tc, out);
        }
      }
    } else {
      p.passed++;
      const si = gi === tr.sectorGates[0] ? 0 : gi === tr.sectorGates[1] ? 1 : -1;
      if (si >= 0 && p.passed >= 0) {
        const ms = tc - p.sectorStartMs;
        p.sectors[si] = ms;
        p.sectorStartMs = tc;
        out.push({ type: 'sector', playerId: p.id, sector: si, ms });
      }
    }
    p.nextGate = (gi + 1) % n;
  }

  /** Hit by another car within PENALTY.contactGraceMs of t. */
  private wasHit(p: PlayerRaceState, t: number): boolean {
    return t - p.hitAt < PENALTY.contactGraceMs;
  }

  private addPenalty(p: PlayerRaceState, reason: PenaltyReason, ms: number, out: RaceEvent[], extra: { gainMs?: number } = {}): void {
    if (p.outLap || ms <= 0) return;
    p.lapPenaltyMs += ms;
    p.penaltyMs += ms;
    out.push({ type: 'penalty', playerId: p.id, reason, ms, lapPenaltyMs: p.lapPenaltyMs, ...extra });
  }

  /**
   * Race control's drive-through (the race only). Given with fewer than PENALTY.serveLaps laps to go it could not
   * be served: it becomes its cost in time at once, as series do in the closing laps.
   */
  addDriveThrough(id: string, reason: PenaltyReason, out: RaceEvent[] = []): RaceEvent[] {
    const p = this.players.get(id);
    if (!this.isRace || !p || p.dnf || p.finishedMs !== null) return out;
    // too late to serve it: a lap race's last laps, or a timed race's last minutes (at this car's pace)
    const lapsLeft = this.raceEndAt !== null ? (this.raceEndAt - p.lt) / Math.max(60_000, p.lastLapMs ?? 120_000) : this.laps - p.laps;
    if (lapsLeft <= PENALTY.serveLaps) {
      this.addPenalty(p, reason, this.driveThroughMs, out);
      return out;
    }
    p.driveThroughs.push({ reason, lap: p.laps });
    out.push({ type: 'penalty', playerId: p.id, reason, ms: 0, lapPenaltyMs: p.lapPenaltyMs, driveThrough: true });
    return out;
  }

  /**
   * End of a track-limits excursion. No advantage (the car lost more than a fifth of its speed): nothing. The
   * first ones of the session: a warning. Then 0.5 s + 1 s per second beyond the limits, at most 3 s.
   */
  private closeExcursion(p: PlayerRaceState, out: RaceEvent[]): void {
    if (p.offSince === null) return;
    const since = p.offSince;
    const dur = Math.max(0.05, (p.offLast - since) / 1000);
    p.offSince = null;
    if (p.outLap) return;
    const base = { type: 'penalty' as const, playerId: p.id, reason: 'track-limits' as const, ms: 0, lapPenaltyMs: p.lapPenaltyMs };
    // forced off: hit shortly before leaving the track, or while off
    if (p.hitAt >= since - PENALTY.contactGraceMs && p.hitAt <= p.offLast) {
      out.push({ ...base, contact: true });
      return;
    }
    // the skipped checkpoints were judged as a shortcut already
    if (p.offSkipped) return;
    // what the excursion gained: the track it covered against what it drove, and the time against covering that
    // stretch on the track at the speed it left the track at (a corner is slower than that: on the safe side)
    const covered = Math.max(0, p.raceDist - p.offDist0) * (1 - PENALTY.lineAllowance);
    const savedM = covered - p.offPath;
    // time gained: the metres it did not drive, at the speed it drove off the track, or the stretch covered faster than
    // at its entry speed (whichever says more)
    const vOff = p.offPath / dur;
    const gainMs = Math.max(savedM > 0 && vOff > 1 ? (savedM / vOff) * 1000 : 0, p.offSpeed0 > 5 ? (covered / p.offSpeed0 - dur) * 1000 : 0);
    const cut = savedM > PENALTY.cutSavedM || gainMs > PENALTY.cutGainMs;
    if (!this.isRace) {
      // practice / qualifying: the lap is deleted, whatever was gained (one that began on the previous lap, deleted
      // at the line, costs this one only if it was a cut)
      if (!p.offCarried || cut) this.invalidate(p, 'track-limits', out, cut ? Math.max(0, Math.round(gainMs)) : undefined);
      return;
    }
    if (cut) {
      const g = Math.max(0, Math.round(gainMs));
      p.lapInvalid = true;
      this.addPenalty(p, 'track-limits', g > PENALTY.cutBigGainMs ? PENALTY.cutBigMs : PENALTY.cutMs, out, { gainMs: g });
      return;
    }
    // only lost time (a spin, the gravel): no strike
    if (p.offSpeed0 > 5 && p.offMinSpeed < p.offSpeed0 * (1 - PENALTY.accidentSlowdown)) {
      out.push({ ...base, noAdvantage: true });
      return;
    }
    if (p.limitWarnings < PENALTY.limitsWarnings) {
      p.limitWarnings++;
      out.push({ ...base, warning: p.limitWarnings, ...(p.limitWarnings === PENALTY.limitsWarnings ? { blackWhite: true } : {}) });
      return;
    }
    this.addPenalty(p, 'track-limits', PENALTY.limitsPenaltyMs, out);
  }

  /** Practice / qualifying: the lap in progress no longer counts (announced once per lap). */
  private invalidate(p: PlayerRaceState, reason: PenaltyReason, out: RaceEvent[], gainMs?: number): void {
    if (p.outLap || p.passed < 0) return;
    const first = !p.lapInvalid;
    p.lapInvalid = true;
    if (first) out.push({ type: 'penalty', playerId: p.id, reason, ms: 0, lapPenaltyMs: p.lapPenaltyMs, invalidated: true, ...(gainMs ? { gainMs } : {}) });
  }

  private place(p: PlayerRaceState, t: number, x: number, y: number, z: number, fullSearch: boolean): void {
    const tr = this.track;
    p.hasPos = true;
    p.lx = x;
    p.ly = y;
    p.lz = z;
    p.lt = t;
    p.clIndex = nearestCenterlineIndex(tr, x, y, z, fullSearch ? -1 : p.clIndex);
    p.progressS = progressAt(tr, p.clIndex, x, z);
    p.raceDist = this.raceDistance(p);
  }

  /** Total distance covered: laps * length + distance into the current lap, gate-anchored. */
  raceDistance(p: PlayerRaceState): number {
    const tr = this.track;
    const L = tr.length;
    const n = tr.gates.length;
    if (p.passed < 0) {
      // still behind the start line on the grid
      const d = wrapDelta(0, p.progressS, L);
      return Math.min(0, d);
    }
    const lastGi = (p.nextGate - 1 + n) % n;
    const lastS = lastGi === 0 ? 0 : tr.gates[lastGi].s;
    const nextS = p.nextGate === 0 ? L : tr.gates[p.nextGate].s;
    let into = wrapDelta(lastS, p.progressS, L);
    // slightly behind the last gate (e.g. the back of the grid) still orders correctly
    if (into < -80) into = -80;
    if (into > nextS - lastS + 20) into = nextS - lastS + 20;
    return p.laps * L + lastS + into;
  }

  /**
   * Official order, as in qualifying: by best valid lap. Drivers without a time follow; in a timed session in
   * join order (they have no position yet, so they don't shuffle around as they pass each other on the out
   * lap), in a fixed-lap race by distance covered. Equal times:
   * whoever set it first stays ahead (stable sort on join order).
   */
  standings(): Standing[] {
    const list = [...this.players.values()];
    if (this.isRace) {
      // the race: finishers by race time + penalties, then the rest by distance covered; retirements last
      list.sort((a, b) => {
        if (a.dnf !== b.dnf) return a.dnf ? 1 : -1;
        const af = a.finishedMs !== null;
        const bf = b.finishedMs !== null;
        if (af && bf) return b.laps - a.laps || (a.finishedMs as number) + a.penaltyMs - ((b.finishedMs as number) + b.penaltyMs);
        if (af !== bf) return af ? -1 : 1;
        return b.raceDist - a.raceDist;
      });
    } else
      list.sort((a, b) => {
        const at = a.bestLapMs !== null;
        const bt = b.bestLapMs !== null;
        if (at && bt) return (a.bestLapMs as number) - (b.bestLapMs as number);
        if (at !== bt) return at ? -1 : 1;
        if (a.dnf !== b.dnf) return a.dnf ? 1 : -1;
        // fixed-lap test mode: by distance covered; timed session: untimed drivers keep join order
        return this.flagAt === null ? b.raceDist - a.raceDist : 0;
      });
    const leader = list[0];
    return list.map((p, i) => ({
      id: p.id,
      position: i + 1,
      laps: p.laps,
      raceDist: p.raceDist,
      lastLapMs: p.lastLapMs,
      bestLapMs: p.bestLapMs,
      finishedMs: p.finishedMs,
      dnf: p.dnf,
      penaltyMs: p.penaltyMs,
      gapMs: this.isRace ? this.raceGap(leader, p) : leader && leader.bestLapMs !== null && p.bestLapMs !== null ? p.bestLapMs - leader.bestLapMs : null,
      validLaps: p.validLaps,
      lapPenaltyMs: p.lapPenaltyMs,
      inPit: p.inPit,
      outLap: p.outLap,
      bestSectors: p.bestSectors.slice(),
      driveThroughs: p.driveThroughs.length,
      stopDone: p.stopDone,
    }));
  }

  /**
   * Race gap to the leader (ms): finish time + penalties for finishers; on track, the distance behind at the
   * leader's average speed, plus the penalty difference.
   */
  private raceGap(leader: PlayerRaceState | undefined, p: PlayerRaceState): number | null {
    if (!leader || p === leader || p.dnf) return p === leader ? 0 : null;
    if (leader.finishedMs !== null && p.finishedMs !== null) return p.finishedMs + p.penaltyMs - (leader.finishedMs + leader.penaltyMs);
    const elapsed = Math.max(1, (leader.lt - this.startMs) / 1000);
    const speed = Math.max(10, leader.raceDist / elapsed);
    return Math.max(0, ((leader.raceDist - p.raceDist) / speed) * 1000) + p.penaltyMs - leader.penaltyMs;
  }

  allDone(): boolean {
    for (const p of this.players.values()) if (!p.dnf && p.finishedMs === null) return false;
    return true;
  }
}
