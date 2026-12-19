/**
 * Transport-agnostic room logic. The Durable Object (do.ts) and the unit tests both
 * drive this class. Everything here is synchronous, so each incoming message is
 * processed atomically: two simultaneous car requests can never both succeed.
 */
import {
  COUNTDOWN_MS,
  LOAD_TIMEOUT_MS,
  BRIEFING_MS,
  DEFAULT_RACE_LAPS,
  QUALI_TO_RACE_MS,
  MAX_SPECTATORS,
  MAX_CLOCK_SKEW_MS,
  MAX_PLAYERS,
  PROTOCOL_VERSION,
  DEFAULT_SESSION_MINUTES,
  FLAG_GRACE_MS,
  RECONNECT_GRACE_MS,
  FLAG_OFF_TRACK,
  FLAG_HIT,
  FLAG_RESET,
  DEFAULT_RULES,
  RaceControl,
  RaceTracker,
  finishGraceMs,
  decodeClientStates,
  decodeBotStates,
  botToRelay,
  BIN_BOT_STATE,
  makeCarState,
  makeRelayPacket,
  mulberry32,
  nicknameKey,
  parseClientMsg,
  planWeather,
  weatherAt,
  sanitizeNickname,
  shuffle,
  type CarState,
  type ClientMsg,
  type Conditions,
  type TyreChoice,
  type ErrorCode,
  type PlayerInfo,
  type RaceResultRow,
  type RaceSetup,
  type RoomSnapshot,
  type ServerMsg,
  type Phase,
  type TrackRaceData,
  type RaceEvent,
  type RoomSummary,
  type RaceRules,
  type Livery,
} from '@apex/shared';

export interface Conn {
  readonly id: string;
  send(data: string | ArrayBuffer): void;
  close(code: number, reason: string): void;
}

export interface RoomEnv {
  now(): number;
  random(): number;
  /** Ask to be ticked at (or soon after) this time. */
  schedule(at: number): void;
  /** Persist lobby-level state (survives hibernation). */
  persist(state: PersistedRoom): void;
  /** Public room list: called with the room's summary when it changes (null: not listed any more). */
  report?(summary: RoomSummary | null): void;
  /** Default layout. */
  track: TrackRaceData;
  /** All layouts by id (the default included); missing → only the default. */
  tracks?: Record<string, TrackRaceData>;
  carIds: ReadonlySet<string> | null;
  /** Signed-in drivers' laps and results, for their records (the Worker writes them to the accounts database). */
  record?(e: RecordEvent): void;
}

/** What the room records for a signed-in driver: a valid timed lap, or where they finished a session. */
export type RecordEvent =
  | { kind: 'lap'; token: string; trackId: string; carId: string; lapMs: number; sectors: number[]; session: string; wet: boolean }
  | {
      kind: 'result';
      token: string;
      trackId: string;
      carId: string;
      session: string;
      position: number;
      entrants: number;
      bestLapMs: number | null;
      totalMs: number | null;
      /** The session's incident points as the server saw them (economy.ts INCIDENT_POINTS) and the corners driven. */
      incidents: number;
      corners: number;
    };

export interface PersistedPlayer {
  id: string;
  nick: string;
  session: string;
  carId: string | null;
  ready: boolean;
  joinedAt: number;
  waiting: boolean;
  /** AI driver, simulated by the host's browser. */
  bot: boolean;
  /** Starting tyres (display; the physics runs on each client). */
  tyre?: TyreChoice;
  /** Signed in: the account token (records). */
  account?: string;
  /** Driver profile (cosmetic, as the nickname): country and car number. */
  country?: string;
  num?: number;
  /** The driver's paint (setLivery: the Godot app). */
  livery?: Livery;
}

export interface PersistedRoom {
  code: string;
  created: boolean;
  hostId: string | null;
  raceId: number;
  players: PersistedPlayer[];
  sessionMinutes?: number;
  raceLaps?: number;
  raceMinutes?: number;
  practiceMinutes?: number;
  isPublic?: boolean;
  conditions?: Conditions;
  rules?: RaceRules;
}

interface Player extends PersistedPlayer {
  conn: Conn | null;
  /** Done with the pre-session briefing. */
  briefed?: boolean;
  disconnectedAt: number | null;
  slot: number;
  lastDamageAt: number;
  lastPacketAt: number;
  /** Bumps relayed in the current 1 s window (contact rule), and when that window started. */
  bumps?: number;
  bumpWindow?: number;
  /** Chat: when the last line was relayed (a line every 700 ms at most). */
  lastChatAt?: number;
}

const ID_CHARS = 'abcdefghijkmnpqrstuvwxyz23456789';
/**
 * AI drivers: realistic names from the nationalities of a GT3 grid (GT World Challenge Europe: Germany, Britain,
 * Belgium, the Netherlands, France, Italy, Spain, Austria, Switzerland, Denmark, Poland, the US, Australia, Brazil,
 * Japan), invented (no real driver's name), each with the flag of its country.
 */
const BOT_DRIVERS: [string, string][] = [
  ['Lukas Brenner', 'DE'],
  ['Jonas Hartmann', 'DE'],
  ['Felix Kramer', 'DE'],
  ['Oliver Whitmore', 'GB'],
  ['Callum Fletcher', 'GB'],
  ['Harry Ashdown', 'GB'],
  ['Maxime Delvaux', 'BE'],
  ['Thomas Peeters', 'BE'],
  ['Sem van Doorn', 'NL'],
  ['Ruben Visser', 'NL'],
  ['Hugo Marchand', 'FR'],
  ['Théo Lefèvre', 'FR'],
  ['Matteo Ferraresi', 'IT'],
  ['Luca Bellandi', 'IT'],
  ['Pablo Echeverría', 'ES'],
  ['Álvaro Montes', 'ES'],
  ['Niklas Eder', 'AT'],
  ['Simon Aebischer', 'CH'],
  ['Mads Kjeldsen', 'DK'],
  ['Kacper Wiśniak', 'PL'],
  ['Tyler Brooks', 'US'],
  ['Jack Morrison', 'AU'],
  ['Rafael Moreira', 'BR'],
  ['Kenta Morishita', 'JP'],
];

import { CONTACT_NEAR_M, CONTACT_WINDOW_MS, INCIDENT_POINTS } from './economy';
/** A bump is relayed only between cars this close (m) by their last states: two cars touching, with ~0.2 s of
 * state lag between them at racing speed (~12 m apart in the worst case, with margin). */
const BUMP_NEAR_M = 15;

export class RoomCore {
  code = '';
  created = false;
  phase: Phase = 'lobby';
  hostId: string | null = null;
  raceId = 0;
  readonly players = new Map<string, Player>();
  /** carId → playerId: the single source of truth for car ownership. */
  readonly carLocks = new Map<string, string>();
  private readonly connPlayer = new Map<string, string>();
  race: RaceSetup | null = null;
  /** This session's incident points per driver (the online Safety Rating), and when each last had a contact counted. */
  private incidents = new Map<string, number>();
  private contactAt = new Map<string, number>();
  /** Briefing phase end (server time). */
  briefingUntil = 0;
  tracker: RaceTracker | null = null;
  startAt: number | null = null;
  private loaded = new Set<string>();
  private loadDeadline: number | null = null;
  finishDeadline: number | null = null;
  sessionMinutes = DEFAULT_SESSION_MINUTES;
  /** Race after qualifying (0 = qualifying only, unless timed). */
  raceLaps = DEFAULT_RACE_LAPS;
  /** A timed race instead (minutes; 0 = by laps), and free practice before qualifying (minutes; 0 = none). */
  raceMinutes = 0;
  practiceMinutes = 0;
  /** After the results on screen: the session that loads at raceAt. */
  private nextSession: 'qualifying' | 'race' = 'race';
  /** Listed in the public room list. */
  isPublic = false;
  /** The host's rules (contact, pit window, fuel, race control). */
  rules: RaceRules = { ...DEFAULT_RULES };
  /** Race control for the session running (rules.raceControl), or null. */
  rc: RaceControl | null = null;
  private rcSent = -1;
  private lastRcAt = 0;
  /** Spectators: conn id → connection (they get every broadcast and the car states, have no car). */
  readonly spectators = new Map<string, Conn>();
  private lastReport = '';
  /** After qualifying: when the race loads, and its grid (qualifying order). */
  raceAt: number | null = null;
  private raceGrid: string[] = [];
  conditions: Conditions = { trackId: '', weather: 'random', time: 'random', changes: 'random', seed: 1 };
  private lastStandingsAt = 0;
  private readonly scratch: CarState[] = [makeCarState(), makeCarState(), makeCarState(), makeCarState()];
  private readonly events: RaceEvent[] = [];

  constructor(private readonly env: RoomEnv) {}

  /* ------------------------------------------------------------ lifecycle --- */

  init(code: string): boolean {
    if (this.created) return false;
    this.code = code;
    this.conditions = { ...this.conditions, trackId: this.env.track.id, seed: this.newSeed() };
    this.created = true;
    this.persist();
    return true;
  }

  restore(s: PersistedRoom): void {
    this.code = s.code;
    this.created = s.created;
    this.hostId = s.hostId;
    this.raceId = s.raceId;
    this.sessionMinutes = s.sessionMinutes ?? DEFAULT_SESSION_MINUTES;
    this.raceMinutes = s.raceMinutes ?? 0;
    this.practiceMinutes = s.practiceMinutes ?? 0;
    this.raceLaps = s.raceLaps ?? DEFAULT_RACE_LAPS;
    this.isPublic = !!s.isPublic;
    this.rules = { ...DEFAULT_RULES, ...(s.rules ?? {}) };
    this.conditions = s.conditions ?? { trackId: this.env.track.id, weather: 'random', time: 'random', changes: 'random', seed: this.newSeed() };
    for (const p of s.players) {
      this.players.set(p.id, { ...p, bot: !!p.bot, conn: null, disconnectedAt: p.bot ? null : this.env.now(), slot: -1, lastDamageAt: 0, lastPacketAt: 0 });
      if (p.carId) this.carLocks.set(p.carId, p.id);
    }
    this.scheduleNext();
  }

  /** Re-attach a socket that survived hibernation. */
  reattach(conn: Conn, playerId: string): void {
    const p = this.players.get(playerId);
    if (!p) return;
    p.conn = conn;
    p.disconnectedAt = null;
    this.connPlayer.set(conn.id, playerId);
  }

  private persist(): void {
    this.env.persist({
      code: this.code,
      created: this.created,
      hostId: this.hostId,
      raceId: this.raceId,
      sessionMinutes: this.sessionMinutes,
      raceLaps: this.raceLaps,
      raceMinutes: this.raceMinutes,
      practiceMinutes: this.practiceMinutes,
      isPublic: this.isPublic,
      conditions: this.conditions,
      rules: this.rules,
      players: [...this.players.values()].map(({ id, nick, session, carId, ready, joinedAt, waiting, bot, tyre, account, livery }) => ({
        id,
        nick,
        session,
        carId,
        ready,
        joinedAt,
        waiting,
        bot,
        tyre,
        ...(account ? { account } : {}),
        ...(livery ? { livery } : {}),
      })),
    });
  }

  /* -------------------------------------------------------------- helpers --- */

  private rid(len: number): string {
    let s = '';
    for (let i = 0; i < len; i++) s += ID_CHARS[Math.floor(this.env.random() * ID_CHARS.length)];
    return s;
  }

  snapshot(): RoomSnapshot {
    const players: PlayerInfo[] = [...this.players.values()]
      .sort((a, b) => a.joinedAt - b.joinedAt)
      .map((p) => ({
        id: p.id,
        nick: p.nick,
        carId: p.carId,
        ready: p.ready,
        host: p.id === this.hostId,
        connected: p.conn !== null || p.bot,
        waiting: p.waiting,
        bot: p.bot,
        tyre: p.tyre ?? 'medium',
        briefed: !!p.briefed,
        country: p.country ?? null,
        num: p.num ?? null,
        ...(p.livery ? { livery: p.livery } : {}),
      }));
    return {
      code: this.code,
      phase: this.phase,
      players,
      carLocks: Object.fromEntries(this.carLocks),
      raceId: this.raceId,
      sessionMinutes: this.sessionMinutes,
      raceLaps: this.raceLaps,
      raceMinutes: this.raceMinutes,
      practiceMinutes: this.practiceMinutes,
      isPublic: this.isPublic,
      spectators: this.spectators.size,
      conditions: this.conditions,
      briefingUntil: this.phase === 'briefing' ? this.briefingUntil : null,
      rules: this.rules,
    };
  }

  private tracks(): Record<string, TrackRaceData> {
    return this.env.tracks ?? { [this.env.track.id]: this.env.track };
  }

  private send(p: Player | undefined, msg: ServerMsg): void {
    if (p?.conn) p.conn.send(JSON.stringify(msg));
  }

  private broadcast(msg: ServerMsg, except?: string): void {
    const s = JSON.stringify(msg);
    for (const p of this.players.values()) if (p.conn && p.id !== except) p.conn.send(s);
    for (const c of this.spectators.values()) c.send(s);
  }

  private broadcastRoom(): void {
    this.broadcast({ t: 'room', room: this.snapshot() });
    this.report();
  }

  /** Public room list entry (only when something listed changed: few directory requests). */
  private report(): void {
    if (!this.env.report) return;
    const humans = [...this.players.values()].filter((p) => !p.bot);
    const host = this.hostId ? this.players.get(this.hostId) : undefined;
    const summary: RoomSummary | null =
      this.created && this.isPublic && humans.length > 0
        ? {
            code: this.code,
            host: host?.nick ?? '',
            trackId: this.conditions.trackId,
            phase: this.phase,
            kind: this.race && this.phase !== 'lobby' ? this.race.kind : null,
            drivers: this.players.size,
            humans: humans.length,
            spectators: this.spectators.size,
            maxPlayers: MAX_PLAYERS,
            sessionMinutes: this.sessionMinutes,
            raceLaps: this.raceLaps,
            updatedAt: 0,
          }
        : null;
    const key = JSON.stringify(summary);
    if (key === this.lastReport) return;
    this.lastReport = key;
    this.env.report(summary ? { ...summary, updatedAt: this.env.now() } : null);
  }

  private error(conn: Conn, code: ErrorCode, message: string, fatal: boolean): void {
    conn.send(JSON.stringify({ t: 'error', code, message, fatal } satisfies ServerMsg));
    if (fatal) conn.close(4000, code);
  }

  private racers(): Player[] {
    if (!this.race) return [];
    return this.race.grid.map((id) => this.players.get(id)).filter((p): p is Player => !!p);
  }

  /* ------------------------------------------------------------- messages --- */

  onMessage(conn: Conn, data: string | ArrayBuffer): void {
    if (typeof data !== 'string') {
      this.onBinary(conn, data);
      return;
    }
    const msg = parseClientMsg(data);
    if (!msg) {
      this.error(conn, 'bad_message', 'Malformed message.', false);
      return;
    }
    if (msg.t === 'ping') {
      conn.send(JSON.stringify({ t: 'pong', c: msg.c, s: this.env.now() } satisfies ServerMsg));
      return;
    }
    if (msg.t === 'hello') {
      this.onHello(conn, msg);
      return;
    }
    const pid = this.connPlayer.get(conn.id);
    const p = pid ? this.players.get(pid) : undefined;
    if (!p) {
      // spectators only ping (clock sync); anything else is ignored
      if (this.spectators.has(conn.id)) return;
      this.error(conn, 'bad_message', 'Say hello first.', true);
      return;
    }
    this.handle(p, msg);
  }

  private onHello(conn: Conn, msg: Extract<ClientMsg, { t: 'hello' }>): void {
    const now = this.env.now();
    if (!this.created) return this.error(conn, 'room_not_found', 'Room not found. Check the code.', true);
    if (msg.v !== PROTOCOL_VERSION) return this.error(conn, 'version_mismatch', 'Game version mismatch. Reload the page.', true);
    if (msg.spectate) return this.addSpectator(conn);

    // reconnect with a session token
    if (msg.session) {
      const existing = [...this.players.values()].find((p) => p.session === msg.session);
      if (existing) {
        if (existing.conn && existing.conn.id !== conn.id) {
          this.connPlayer.delete(existing.conn.id);
          existing.conn.close(4001, 'replaced');
        }
        existing.conn = conn;
        existing.disconnectedAt = null;
        if (msg.account) existing.account = msg.account;
        if (msg.country) existing.country = msg.country;
        if (msg.num) existing.num = msg.num;
        this.connPlayer.set(conn.id, existing.id);
        this.sendWelcome(existing);
        this.broadcastRoom();
        return;
      }
    }

    const nick = sanitizeNickname(msg.nick);
    if (!nick.ok) return this.error(conn, 'nick_invalid', nick.error, true);
    if (this.players.size >= MAX_PLAYERS) return this.error(conn, 'room_full', `Room is full (${MAX_PLAYERS} players).`, true);
    const key = nicknameKey(nick.nick);
    for (const o of this.players.values()) {
      if (nicknameKey(o.nick) === key) return this.error(conn, 'nick_taken', 'That nickname is already taken in this room.', true);
    }

    const p: Player = {
      id: this.rid(10),
      nick: nick.nick,
      session: this.rid(24),
      carId: null,
      ready: false,
      joinedAt: now,
      waiting: this.phase !== 'lobby',
      bot: false,
      conn,
      disconnectedAt: null,
      slot: -1,
      lastDamageAt: 0,
      lastPacketAt: 0,
      ...(msg.account ? { account: msg.account } : {}),
      ...(msg.country ? { country: msg.country } : {}),
      ...(msg.num ? { num: msg.num } : {}),
    };
    this.players.set(p.id, p);
    this.connPlayer.set(conn.id, p.id);
    if (!this.hostId || !this.players.has(this.hostId)) this.hostId = p.id;
    this.persist();
    this.sendWelcome(p);
    this.broadcastRoom();
  }

  /** A spectator: no car, no slot; sees the room, the session and every car. */
  addSpectator(conn: Conn): void {
    if (!this.spectators.has(conn.id) && this.spectators.size >= MAX_SPECTATORS)
      return this.error(conn, 'too_many_spectators', 'Too many spectators in this room.', true);
    this.spectators.set(conn.id, conn);
    const live = this.race !== null && (this.phase === 'loading' || this.phase === 'countdown' || this.phase === 'racing');
    conn.send(
      JSON.stringify({
        t: 'welcome',
        you: `spectator:${conn.id}`,
        session: '',
        room: this.snapshot(),
        serverTime: this.env.now(),
        race: live ? this.race : null,
        startAt: live ? this.startAt : null,
        spectator: true,
      } satisfies ServerMsg),
    );
    this.broadcastRoom();
  }

  private sendWelcome(p: Player): void {
    const inRace = this.race !== null && this.race.grid.includes(p.id) && this.phase !== 'lobby';
    this.send(p, {
      t: 'welcome',
      you: p.id,
      session: p.session,
      room: this.snapshot(),
      serverTime: this.env.now(),
      race: inRace ? this.race : null,
      startAt: inRace ? this.startAt : null,
    });
    if (inRace && this.rc && this.race) this.send(p, { t: 'raceControl', raceId: this.race.raceId, state: this.rc.state });
  }

  private handle(p: Player, msg: ClientMsg): void {
    switch (msg.t) {
      case 'selectCar':
        return this.selectCar(p, msg.carId);
      case 'ready':
        if (this.phase !== 'lobby') return;
        if (msg.ready && !p.carId) return;
        p.ready = msg.ready;
        this.persist();
        return this.broadcastRoom();
      case 'start':
        return this.start(p);
      case 'briefed':
        if (this.phase !== 'briefing') return;
        p.briefed = true;
        this.broadcastRoom();
        this.maybeLaunch();
        return;
      case 'loaded':
        if (this.race && msg.raceId === this.race.raceId) {
          this.loaded.add(p.id);
          this.maybeBeginCountdown();
        }
        return;
      case 'damage': {
        // a bot's damage is reported by the host, who simulates it
        const who = msg.id !== undefined ? (p.id === this.hostId ? this.players.get(msg.id) : undefined) : p;
        if (!who || (msg.id !== undefined && !who.bot)) return;
        const now = this.env.now();
        if (now - who.lastDamageAt < 400) return;
        who.lastDamageAt = now;
        this.rc?.setDamage(who.id, Math.max(...msg.zones));
        return this.broadcast({ t: 'damage', playerId: who.id, zones: msg.zones }, p.id);
      }
      case 'leave':
        this.removePlayer(p.id);
        p.conn?.close(1000, 'left');
        return;
      case 'addBot':
        return this.addBot(p);
      case 'setConditions': {
        if (p.id !== this.hostId || this.phase !== 'lobby') return;
        const c = { ...this.conditions };
        if (msg.trackId !== undefined && this.tracks()[msg.trackId]) c.trackId = msg.trackId;
        if (msg.weather !== undefined) c.weather = msg.weather;
        if (msg.time !== undefined) c.time = msg.time;
        if (msg.changes !== undefined) c.changes = msg.changes;
        if (msg.reroll) c.seed = this.newSeed();
        this.conditions = c;
        this.updateBotTyres();
        this.persist();
        this.broadcastRoom();
        return;
      }
      case 'setLivery':
        // the paint, for the others' view of the car (the Godot app sends it from the lobby; F3.1 of 2026-11, the
        // audit's A-NET-7: it was refused as a bad message)
        // (not persisted on its own: cosmetic, it is saved with the room's next change; a storage write per paint
        // change would cost the quota)
        if (JSON.stringify(p.livery) === JSON.stringify(msg.livery)) return;
        p.livery = msg.livery;
        this.broadcastRoom();
        return;
      case 'setTyre':
        if (this.phase !== 'lobby' && this.phase !== 'briefing' && !p.waiting) return;
        p.tyre = msg.tyre;
        this.persist();
        this.broadcastRoom();
        return;
      case 'setRules':
        if (p.id !== this.hostId || this.phase !== 'lobby') return;
        this.rules = { ...this.rules, ...msg.rules };
        this.persist();
        this.broadcastRoom();
        return;
      case 'chat': {
        // to everyone in the room (drivers and spectators), a line every 700 ms at most per driver
        const now = this.env.now();
        if (now - (p.lastChatAt ?? 0) < 700) return;
        p.lastChatAt = now;
        this.broadcast({ t: 'chat', from: p.id, nick: p.nick, text: msg.text, at: now });
        return;
      }
      case 'setPublic':
        if (p.id !== this.hostId) return;
        this.isPublic = msg.isPublic;
        this.persist();
        this.broadcastRoom();
        return;
      case 'setRaceLaps':
        if (p.id !== this.hostId || this.phase !== 'lobby') return;
        this.raceLaps = msg.laps;
        // laps or minutes: choosing one clears the other
        if (msg.laps > 0) this.raceMinutes = 0;
        this.persist();
        this.broadcastRoom();
        return;
      case 'setRaceMinutes':
        if (p.id !== this.hostId || this.phase !== 'lobby') return;
        this.raceMinutes = msg.minutes;
        if (msg.minutes > 0) this.raceLaps = 0;
        this.persist();
        this.broadcastRoom();
        return;
      case 'setPractice':
        if (p.id !== this.hostId || this.phase !== 'lobby') return;
        this.practiceMinutes = msg.minutes;
        this.persist();
        this.broadcastRoom();
        return;
      case 'setSession':
        if (p.id !== this.hostId || this.phase !== 'lobby') return;
        this.sessionMinutes = msg.minutes;
        this.persist();
        this.broadcastRoom();
        return;
      case 'pit': {
        // a bot's stop is reported by the host, who simulates it
        const who = msg.id !== undefined ? (p.id === this.hostId ? this.players.get(msg.id) : undefined) : p;
        if (!who || (msg.id !== undefined && !who.bot)) return;
        if (!this.tracker || !this.race || this.race.slots[who.id] === undefined) return;
        if (this.phase !== 'racing' && this.phase !== 'countdown') return;
        const ev = this.events;
        ev.length = 0;
        const now = this.env.now();
        // a tow: a wrecked bot put in its box (the host holds it there for the tow's time), or a driver's own car (the
        // tracker holds them to it); not before the green light
        if (msg.in && msg.tow) {
          if (now < this.tracker.startMs) return;
          this.tracker.tow(who.id, now, ev, msg.id === undefined);
        } else if (msg.in) this.tracker.pitIn(who.id, now, ev);
        else this.tracker.pitOut(who.id, this.tracker.track.pitExitS ?? 0, now, ev);
        this.broadcast({ t: 'pit', playerId: who.id, in: msg.in });
        this.handleRaceEvents(ev, who, now);
        if (this.tracker?.allDone()) this.endRace();
        return;
      }
      case 'bump': {
        // contact rule: the hit, for whoever simulates the car that was hit (a bot: the host)
        if (!this.race?.rules.contact || (this.phase !== 'racing' && this.phase !== 'countdown')) return;
        const from = msg.from !== undefined ? (p.id === this.hostId ? this.players.get(msg.from) : undefined) : p;
        const to = this.players.get(msg.to);
        if (!from || !to || (msg.from !== undefined && !from.bot) || from.id === to.id) return;
        if (this.race.slots[from.id] === undefined || this.race.slots[to.id] === undefined) return;
        const now = this.env.now();
        if (now - (p.bumpWindow ?? 0) >= 1000) {
          p.bumpWindow = now;
          p.bumps = 0;
        }
        if ((p.bumps = (p.bumps ?? 0) + 1) > 30) return;
        // not between cars known to be apart (their last states, as countContact reads them): a modified client could
        // throw any car on the track with 30 bumps a second (the audit, A-NET-4). (A car that has sent no state yet,
        // on the grid, is not known to be apart.)
        const pa = this.tracker?.players.get(from.id);
        const pb = this.tracker?.players.get(to.id);
        if (pa?.hasPos && pb?.hasPos && Math.hypot(pa.lx - pb.lx, pa.lz - pb.lz) > BUMP_NEAR_M) return;
        this.countContact(from.id, to.id, now);
        const dest = to.bot ? this.players.get(this.hostId ?? '') : to;
        if (!dest || dest.id === p.id) return;
        return this.send(dest, { t: 'bump', from: from.id, to: to.id, ix: msg.ix, iy: msg.iy, iz: msg.iz, ty: msg.ty });
      }
      case 'removeBot': {
        const b = this.players.get(msg.id);
        if (p.id === this.hostId && this.phase === 'lobby' && b?.bot) this.removePlayer(b.id);
        return;
      }
      default:
        return;
    }
  }

  private addIncident(id: string, points: number): void {
    this.incidents.set(id, (this.incidents.get(id) ?? 0) + points);
  }

  /** A contact the clients reported, if the server has the two cars together: 4 points each, once in CONTACT_WINDOW_MS. */
  private countContact(a: string, b: string, now: number): void {
    const pa = this.tracker?.players.get(a);
    const pb = this.tracker?.players.get(b);
    if (!pa?.hasPos || !pb?.hasPos || Math.hypot(pa.lx - pb.lx, pa.lz - pb.lz) > CONTACT_NEAR_M) return;
    for (const id of [a, b])
      if (now - (this.contactAt.get(id) ?? -1e12) >= CONTACT_WINDOW_MS) {
        this.contactAt.set(id, now);
        this.addIncident(id, INCIDENT_POINTS.contact);
      }
  }

  private newSeed(): number {
    return Math.floor(this.env.random() * 0xffffffff) >>> 0;
  }

  /** Bots pick their tyres from the forecast: wets on a wet track, mediums otherwise. */
  private updateBotTyres(): void {
    const plan = planWeather(this.conditions.seed, this.conditions);
    const tyre: TyreChoice = plan.initialWetness > 0.35 ? 'wet' : 'medium';
    for (const b of this.players.values()) if (b.bot) b.tyre = tyre;
  }

  /** Host adds an AI driver with a random car (one not on the grid yet when there is one). */
  private addBot(host: Player): void {
    if (host.id !== this.hostId || this.phase !== 'lobby') return;
    if (this.players.size >= MAX_PLAYERS) {
      this.send(host, { t: 'error', code: 'room_full', message: `Room is full (${MAX_PLAYERS} players).`, fatal: false });
      return;
    }
    // any car (two drivers may race the same model, as on a real grid): one nobody has yet when there is one
    const all = [...(this.env.carIds ?? [])];
    const unused = all.filter((c) => ![...this.players.values()].some((x) => x.carId === c));
    const pool = unused.length ? unused : all;
    if (pool.length === 0) {
      this.send(host, { t: 'error', code: 'car_taken', message: 'No car for a bot.', fatal: false });
      return;
    }
    // the car first (as it always was drawn), then the name and number
    const carId = pool[Math.floor(this.env.random() * pool.length)];
    const used = new Set([...this.players.values()].map((x) => x.nick));
    const free_ = BOT_DRIVERS.filter(([n]) => !used.has(n));
    const [nick, country] = free_.length ? free_[Math.floor(this.env.random() * free_.length)] : [`AI ${this.rid(3).toUpperCase()}`, undefined];
    const usedNums = new Set([...this.players.values()].map((x) => x.num));
    let num = 2 + Math.floor(this.env.random() * 97);
    while (usedNums.has(num)) num = (num % 98) + 2;
    const bot: Player = {
      id: `bot${this.rid(7)}`,
      nick,
      session: '',
      carId,
      ready: true,
      joinedAt: this.env.now(),
      waiting: false,
      bot: true,
      country,
      num,
      tyre: planWeather(this.conditions.seed, this.conditions).initialWetness > 0.35 ? 'wet' : 'medium',
      conn: null,
      disconnectedAt: null,
      slot: -1,
      lastDamageAt: 0,
      lastPacketAt: 0,
    };
    this.players.set(bot.id, bot);
    this.carLocks.set(carId, bot.id);
    this.persist();
    this.broadcastRoom();
  }

  /** A driver's car: any car in the list, shared or not. */
  selectCar(p: Player, carId: string | null): void {
    if (this.phase !== 'lobby' && !p.waiting) {
      this.send(p, { t: 'carLock', ok: false, carId, owner: null });
      return;
    }
    if (carId !== null && this.env.carIds && !this.env.carIds.has(carId)) {
      this.send(p, { t: 'carLock', ok: false, carId, owner: null });
      return;
    }
    // no exclusive cars: several drivers may pick the same model (carLocks only remembers who chose it last)
    if (p.carId && this.carLocks.get(p.carId) === p.id) this.carLocks.delete(p.carId);
    p.carId = carId;
    if (carId) this.carLocks.set(carId, p.id);
    else p.ready = false;
    this.persist();
    this.send(p, { t: 'carLock', ok: true, carId, owner: p.id });
    this.broadcastRoom();
  }

  private start(p: Player): void {
    if (p.id !== this.hostId || this.phase !== 'lobby') {
      this.send(p, { t: 'error', code: 'not_host', message: 'Only the host can start the race.', fatal: false });
      return;
    }
    const entrants = [...this.players.values()].filter((x) => x.conn !== null || x.bot);
    if (entrants.length === 0 || entrants.some((x) => !x.carId || !x.ready)) {
      this.send(p, { t: 'error', code: 'not_ready', message: 'Everyone needs a car and must be ready.', fatal: false });
      return;
    }
    // Briefing: the conditions are final now, everyone sees them and sets up their car (tyres, wing, brakes).
    // The session loads when all drivers are done or after BRIEFING_MS.
    this.phase = 'briefing';
    this.briefingUntil = this.env.now() + BRIEFING_MS;
    for (const x of this.players.values()) x.briefed = x.bot;
    this.updateBotTyres();
    this.persist();
    this.broadcastRoom();
    this.scheduleNext();
  }

  /** After the qualifying results: the race, gridded in qualifying order. */
  private launchRace(): void {
    this.raceAt = null;
    const entrants = [...this.players.values()].filter((x) => (x.conn !== null || x.bot) && x.carId);
    if (entrants.length === 0) {
      this.phase = 'lobby';
      this.broadcastRoom();
      return;
    }
    // after free practice: qualifying (a new random grid: its out lap makes the grid not matter); after it the race
    if (this.nextSession === 'qualifying') this.launch(entrants, undefined, 'qualifying');
    else this.launch(entrants, this.raceGrid);
  }

  /** End of the briefing: everyone connected is done (or the time is up). */
  private maybeLaunch(force = false): void {
    if (this.phase !== 'briefing') return;
    const humans = [...this.players.values()].filter((x) => !x.bot && x.conn !== null && x.carId);
    if (!force && humans.some((x) => !x.briefed)) return;
    const entrants = [...this.players.values()].filter((x) => (x.conn !== null || x.bot) && x.carId);
    if (entrants.length === 0) {
      this.phase = 'lobby';
      this.broadcastRoom();
      return;
    }
    // a weekend opens with free practice when the host set one
    this.launch(entrants, undefined, this.practiceMinutes > 0 ? 'practice' : 'qualifying');
  }

  /** Load a session: practice / qualifying (random grid: it does not matter, the out lap is untimed) or the race (grid = `raceGrid`). */
  private launch(entrants: Player[], raceGrid?: string[], timed: 'practice' | 'qualifying' = 'qualifying'): void {
    const now = this.env.now();
    this.raceId++;
    const seed = Math.floor(this.env.random() * 0xffffffff) >>> 0;
    const rand = mulberry32(seed);
    const ids = entrants.map((x) => x.id);
    const grid = raceGrid ? [...raceGrid.filter((id) => ids.includes(id)), ...ids.filter((id) => !raceGrid.includes(id))] : shuffle(ids, rand);
    const slots: Record<string, number> = {};
    grid.forEach((id, i) => {
      slots[id] = i;
      const pl = this.players.get(id);
      if (pl) pl.slot = i;
    });
    for (const x of this.players.values()) x.waiting = !grid.includes(x.id);
    const cond = this.conditions;
    this.race = {
      raceId: this.raceId,
      seed: cond.seed,
      weather: planWeather(cond.seed, cond),
      grid,
      slots,
      sessionMs: raceGrid ? 0 : (timed === 'practice' ? this.practiceMinutes : this.sessionMinutes) * 60_000,
      trackId: this.tracks()[cond.trackId] ? cond.trackId : this.env.track.id,
      kind: raceGrid ? 'race' : timed,
      laps: this.raceLaps,
      ...(raceGrid && this.raceMinutes > 0 ? { raceMs: this.raceMinutes * 60_000 } : {}),
      rules: { ...this.rules },
    };
    this.phase = 'loading';
    this.loaded = new Set();
    this.loadDeadline = now + LOAD_TIMEOUT_MS;
    this.startAt = null;
    this.tracker = null;
    this.finishDeadline = null;
    this.persist();
    this.broadcast({ t: 'raceSetup', race: this.race });
    this.broadcastRoom();
    this.scheduleNext();
  }

  private maybeBeginCountdown(force = false): void {
    if (this.phase !== 'loading' || !this.race) return;
    const waitingFor = this.racers().filter((r) => r.conn !== null && !this.loaded.has(r.id));
    if (!force && waitingFor.length > 0) return;
    const now = this.env.now();
    this.startAt = now + COUNTDOWN_MS;
    this.tracker = new RaceTracker(
      this.tracks()[this.race.trackId] ?? this.env.track,
      this.startAt,
      this.race.kind === 'race'
        ? this.race.raceMs
          ? { raceMs: this.race.raceMs, pitWindow: this.race.rules.pitWindow }
          : { raceLaps: this.race.laps, pitWindow: this.race.rules.pitWindow }
        : { sessionMs: this.race.sessionMs },
    );
    for (const id of this.race.grid) this.tracker.addPlayer(id);
    this.incidents.clear();
    this.contactAt.clear();
    // race control: flags in qualifying, the full procedures (FCY, safety car, penalties) in the race
    this.rc = this.race.rules.raceControl ? new RaceControl(this.tracker, true) : null;
    this.rcSent = -1;
    this.phase = 'countdown';
    this.broadcast({ t: 'countdown', raceId: this.race.raceId, startAt: this.startAt });
    this.broadcastRoom();
    this.scheduleNext();
  }

  /* --------------------------------------------------------------- binary --- */

  private onBinary(conn: Conn, buf: ArrayBuffer): void {
    const pid = this.connPlayer.get(conn.id);
    const sender = pid ? this.players.get(pid) : undefined;
    if (!sender || !this.race || !this.tracker || (this.phase !== 'countdown' && this.phase !== 'racing')) return;
    const now = this.env.now();
    let p: Player | undefined = sender;
    let relay: ArrayBuffer;
    let count: number;
    if (buf.byteLength > 0 && new Uint8Array(buf)[0] === BIN_BOT_STATE) {
      // only the host simulates bots
      if (sender.id !== this.hostId) return;
      const dec = decodeBotStates(buf, this.scratch, now);
      if (!dec) return;
      p = [...this.players.values()].find((x) => x.bot && x.slot === dec.slot);
      if (!p) return;
      count = dec.count;
      relay = botToRelay(buf);
    } else {
      if (sender.slot < 0 || this.race.slots[sender.id] === undefined) return;
      const dec = decodeClientStates(buf, this.scratch, now);
      if (!dec) return;
      count = dec.count;
      relay = makeRelayPacket(buf, sender.slot);
    }
    const dec = { count };
    p.lastPacketAt = now;
    if (this.phase === 'countdown' && now >= (this.startAt ?? Infinity)) this.phase = 'racing';
    // race validation (server clock)
    const ev = this.events;
    ev.length = 0;
    for (let i = 0; i < dec.count; i++) {
      const s = this.scratch[i];
      // future timestamps are forged; old ones are accepted for backfill after a reconnect
      if (s.t > now + MAX_CLOCK_SKEW_MS || s.t < now - RECONNECT_GRACE_MS - 10_000) continue;
      this.tracker.ingest(p.id, s.t, s.px, s.py, s.pz, (s.flags & FLAG_RESET) !== 0, ev, (s.flags & FLAG_OFF_TRACK) !== 0, (s.flags & FLAG_HIT) !== 0);
    }
    if (this.rc && now - this.lastRcAt >= 200) {
      this.lastRcAt = now;
      this.rc.update(now, ev);
      if (this.rc.version !== this.rcSent) {
        this.rcSent = this.rc.version;
        this.broadcast({ t: 'raceControl', raceId: this.race.raceId, state: this.rc.state });
      }
    }
    this.handleRaceEvents(ev, p, now);
    // relay to everybody else in the race (bot states go to everyone but the simulating host)
    for (const o of this.players.values()) if (o.conn && o.id !== p.id && o.id !== sender.id && !o.waiting) o.conn.send(relay);
    for (const c of this.spectators.values()) c.send(relay);

    if (now - this.lastStandingsAt >= 500) {
      this.lastStandingsAt = now;
      this.broadcast({ t: 'standings', raceId: this.race.raceId, list: this.tracker.standings(), finishDeadline: this.finishDeadline });
    }
    if (this.tracker.allDone()) this.endRace();
  }

  /** Broadcast what the lap logic decided (laps, sectors, penalties, finishes, the flag). */
  private handleRaceEvents(ev: RaceEvent[], sender: Player, now: number): void {
    for (const e of ev) {
      // race control's events can be about any car, not just the one whose packet was processed
      const p = this.players.get(e.type === 'flag' ? sender.id : e.playerId) ?? sender;
      if (e.type === 'lap' || e.type === 'penalty') this.lastStandingsAt = 0; // the timing screen updates at once
      // the Safety Rating's off-track points (one an excursion or deleted lap; forced off by a hit: the contact counts)
      if (e.type === 'penalty' && (e.reason === 'track-limits' || e.reason === 'shortcut') && !e.contact)
        this.addIncident(e.playerId, INCIDENT_POINTS.offTrack);
      // a signed-in driver's valid timed lap: their records (practice and qualifying laps too, the race's as well)
      if (e.type === 'lap' && e.valid && !e.outLap && p.account && p.carId && this.race && this.env.record) {
        const wet = weatherAt(this.race.weather, Math.max(0, (now - (this.startAt ?? now)) / 1000)).wetness > 0.3;
        this.env.record({
          kind: 'lap',
          token: p.account,
          trackId: this.race.trackId,
          carId: p.carId,
          lapMs: e.lapMs,
          sectors: e.sectors,
          session: this.race.kind,
          wet,
        });
      }
      if (e.type === 'lap')
        this.broadcast({
          t: 'lap',
          playerId: e.playerId,
          lap: e.lap,
          lapMs: e.lapMs,
          penaltyMs: e.penaltyMs,
          sectors: e.sectors,
          best: e.best,
          valid: e.valid,
          outLap: e.outLap,
        });
      else if (e.type === 'penalty' && e.reason !== 'track-limits' && e.reason !== 'reset' && e.reason !== 'shortcut')
        // race control's decisions are public (timing screens show them)
        this.broadcast({
          t: 'penalty',
          playerId: e.playerId,
          reason: e.reason,
          ms: e.ms,
          lapPenaltyMs: e.lapPenaltyMs,
          driveThrough: e.driveThrough,
        });
      else if (e.type === 'penalty' && !p.bot)
        this.send(p, {
          t: 'penalty',
          playerId: e.playerId,
          reason: e.reason,
          ms: e.ms,
          lapPenaltyMs: e.lapPenaltyMs,
          warning: e.warning,
          noAdvantage: e.noAdvantage,
        });
      else if (e.type === 'sector' && !p.bot) this.send(p, { t: 'sector', playerId: e.playerId, sector: e.sector, ms: e.ms });
      else if (e.type === 'served') {
        this.lastStandingsAt = 0;
        this.broadcast({ t: 'served', playerId: e.playerId, what: e.what });
      } else if (e.type === 'finish') {
        this.broadcast({ t: 'finished', playerId: e.playerId, totalMs: e.totalMs });
        // lap-count sessions only: the others finish the lap they are on, with a minute's margin at least (a lap
        // takes over two minutes at the Nürburgring: a car one pit stop behind was cut off by a flat minute)
        if (this.finishDeadline === null && this.tracker?.flagAt === null) {
          this.finishDeadline = now + finishGraceMs(e.totalMs, this.tracker.players.get(e.playerId)?.laps ?? 0);
          this.scheduleNext();
        }
      } else if (e.type === 'flag' && this.race) {
        this.broadcast({ t: 'flag', raceId: this.race.raceId });
        // chequered flag: everyone may finish the lap they are on
        this.finishDeadline = (this.tracker?.flagAt ?? now) + FLAG_GRACE_MS;
        this.scheduleNext();
      }
    }
  }

  /* --------------------------------------------------------- end of race --- */

  endRace(): void {
    if (!this.race || !this.tracker) return;
    for (const p of this.tracker.players.values()) if (p.finishedMs === null) this.tracker.markDnf(p.id);
    const st = this.tracker.standings();
    let fastest: { id: string; ms: number } | null = null;
    const rows: RaceResultRow[] = st.map((s) => {
      const pl = this.players.get(s.id);
      if (s.bestLapMs !== null && (!fastest || s.bestLapMs < fastest.ms)) fastest = { id: s.id, ms: s.bestLapMs };
      return {
        id: s.id,
        nick: pl?.nick ?? 'left',
        carId: pl?.carId ?? null,
        position: s.position,
        totalMs: s.finishedMs,
        bestLapMs: s.bestLapMs,
        gapMs: s.gapMs,
        validLaps: s.validLaps,
        dnf: s.dnf,
        penaltyMs: s.penaltyMs,
      };
    });
    // signed-in drivers' results (a driver who set no time in a timed session has no result)
    const tr = this.tracker.track;
    // (the full track data has its turn count; else a corner every 400 m)
    const turns = (tr as { turns?: number | null }).turns ?? Math.max(4, Math.round(tr.length / 400));
    if (this.env.record)
      for (const s of st) {
        const pl = this.players.get(s.id);
        if (!pl?.account || !pl.carId || (s.bestLapMs === null && s.finishedMs === null)) continue;
        this.env.record({
          kind: 'result',
          token: pl.account,
          trackId: this.race.trackId,
          carId: pl.carId,
          session: this.race.kind,
          position: s.position,
          entrants: st.length,
          bestLapMs: s.bestLapMs,
          totalMs: s.finishedMs,
          incidents: (this.incidents.get(s.id) ?? 0) + INCIDENT_POINTS.reset * (this.tracker.players.get(s.id)?.resets ?? 0),
          corners: s.laps * turns,
        });
      }
    // after qualifying, the race: grid in qualifying order (drivers without a time at the back)
    // the weekend goes on: after free practice qualifying, after qualifying the race (by laps or by time)
    const raceNext = this.race.kind === 'qualifying' && (this.raceLaps > 0 || this.raceMinutes > 0) && st.some((x) => !x.dnf || x.bestLapMs !== null);
    const qualiNext = this.race.kind === 'practice';
    this.nextSession = qualiNext ? 'qualifying' : 'race';
    this.raceAt = raceNext || qualiNext ? this.env.now() + QUALI_TO_RACE_MS : null;
    this.raceGrid = raceNext ? st.map((x) => x.id) : [];
    this.broadcast({ t: 'results', raceId: this.race.raceId, kind: this.race.kind, rows, fastestLap: fastest, raceAt: this.raceAt });
    // back to the lobby for a rematch with the same code (or, after qualifying, to the race)
    this.phase = raceNext || qualiNext ? 'results' : 'lobby';
    this.race = null;
    this.tracker = null;
    this.rc = null;
    this.startAt = null;
    this.finishDeadline = null;
    this.loadDeadline = null;
    for (const p of this.players.values()) {
      p.ready = false;
      p.waiting = false;
      p.slot = -1;
    }
    this.persist();
    this.broadcastRoom();
    // the race after qualifying loads at raceAt: without this, a session that ended on the last car's packet
    // (not on a tick) waited for whatever was scheduled before, up to the 4 min flag grace
    this.scheduleNext();
  }

  /* ---------------------------------------------------------- disconnects --- */

  onClose(conn: Conn): void {
    if (this.spectators.delete(conn.id)) {
      this.broadcastRoom();
      return;
    }
    const pid = this.connPlayer.get(conn.id);
    this.connPlayer.delete(conn.id);
    const p = pid ? this.players.get(pid) : undefined;
    if (!p || p.conn?.id !== conn.id) return;
    p.conn = null;
    p.disconnectedAt = this.env.now();
    this.scheduleNext();
    this.broadcastRoom();
    if (this.phase === 'loading') this.maybeBeginCountdown();
    if (this.phase === 'briefing') this.maybeLaunch();
  }

  removePlayer(id: string): void {
    const p = this.players.get(id);
    if (!p) return;
    if (p.conn) this.connPlayer.delete(p.conn.id);
    this.players.delete(id);
    if (p.carId && this.carLocks.get(p.carId) === id) this.carLocks.delete(p.carId);
    if (this.tracker) this.tracker.markDnf(id);
    if (this.hostId === id) {
      // bots were simulated by the old host: they cannot continue this race
      if (this.tracker) for (const b of this.players.values()) if (b.bot) this.tracker.markDnf(b.id);
      const next = [...this.players.values()]
        .filter((x) => !x.bot)
        .sort((a, b) => {
          if ((a.conn !== null) !== (b.conn !== null)) return a.conn ? -1 : 1;
          return a.joinedAt - b.joinedAt;
        })[0];
      this.hostId = next?.id ?? null;
    }
    if (![...this.players.values()].some((x) => !x.bot)) {
      // no humans left: the room code expires (bots go with it)
      this.players.clear();
      this.created = false;
      this.phase = 'lobby';
      this.race = null;
      this.tracker = null;
      this.carLocks.clear();
    }
    this.persist();
    this.broadcastRoom();
    if (this.tracker && this.tracker.allDone()) this.endRace();
    if (this.phase === 'loading') this.maybeBeginCountdown();
    if (this.phase === 'briefing') this.maybeLaunch();
  }

  /** Process deadlines. Returns the next time we need a tick, or null. */
  tick(): number | null {
    const now = this.env.now();
    for (const p of [...this.players.values()]) {
      if (p.disconnectedAt !== null && now - p.disconnectedAt >= RECONNECT_GRACE_MS) this.removePlayer(p.id);
    }
    if (this.phase === 'briefing' && now >= this.briefingUntil) this.maybeLaunch(true);
    if (this.phase === 'results' && this.raceAt !== null && now >= this.raceAt) this.launchRace();
    if (this.phase === 'loading' && this.loadDeadline !== null && now >= this.loadDeadline) this.maybeBeginCountdown(true);
    if (this.phase === 'countdown' && this.startAt !== null && now >= this.startAt) this.phase = 'racing';
    if (this.tracker && this.race && (this.phase === 'racing' || this.phase === 'countdown')) {
      const ev = this.events;
      ev.length = 0;
      this.tracker.checkFlag(now, ev);
      const host = this.hostId ? this.players.get(this.hostId) : undefined;
      if (ev.length && host) this.handleRaceEvents(ev, host, now);
      if (this.tracker.allDone()) this.endRace();
    }
    if (this.finishDeadline !== null && now >= this.finishDeadline) this.endRace();
    return this.scheduleNext();
  }

  private scheduleNext(): number | null {
    const times: number[] = [];
    for (const p of this.players.values()) if (p.disconnectedAt !== null) times.push(p.disconnectedAt + RECONNECT_GRACE_MS);
    if (this.phase === 'briefing') times.push(this.briefingUntil);
    if (this.phase === 'results' && this.raceAt !== null) times.push(this.raceAt);
    if (this.phase === 'loading' && this.loadDeadline !== null) times.push(this.loadDeadline);
    if (this.phase === 'countdown' && this.startAt !== null) times.push(this.startAt);
    if (this.finishDeadline !== null) times.push(this.finishDeadline);
    if (this.tracker?.flagAt != null && !this.tracker.flagShown) times.push(this.tracker.flagAt);
    if (times.length === 0) return null;
    const at = Math.min(...times);
    this.env.schedule(at);
    return at;
  }
}
