import { GameAudio } from './audio/audio';
import { cssUrl, heroUrl, uiAsset } from './ui/images';
import { COMPOUNDS, type CompoundId } from './physics/tyres';
import { SETUP, WING, recommendSetup } from './game/carSetup';
import { FUEL, TYRE_PRESSURE, idealColdPsi } from './physics/vehicle';
import {
  SESSION_MINUTES,
  RACE_LAP_CHOICES,
  RACE_MINUTE_CHOICES,
  PRACTICE_MINUTE_CHOICES,
  PIT_WINDOW,
  pitWindowLaps,
  BOT_LEVELS,
  CHAT_MAX,
  BOT_LEVEL_MAX,
  BOT_LEVEL_MIN,
  DEFAULT_BOT_LEVEL,
  botLevelName,
  type RuleSwitch,
  TIME_LABEL,
  WEATHER_KINDS,
  planWeather,
  temperatures,
  type ClientMsg,
  GAME_NAME,
  MAX_PLAYERS,
  WEATHER_LABEL,
  formatHour,
  normalizeRoomCode,
  sanitizeNickname,
  weatherAt,
  type CarsFile,
  type RaceSetup,
  type RoomSnapshot,
  type RoomSummary,
  type ServerMsg,
} from '@apex/shared';
import { Connection, RoomError, createRoom, listPublicRooms } from './net/connection';
import { LOCAL_CODE, createLocalRoom, isHostedCode, isLocalCode } from './net/localRoom';
import { hostRace, isP2pCode, stopHosting } from './net/p2p';
import { LICENCE_COLOUR, LICENCE_NAME, addSession, levelOf, loadCareer, type CareerGain } from './career';
import { careerBlock } from './ui/careerBlock';
import { addHistory, addRecentPlayers, loadHistory } from './history';
import { garageModal, garagePicker } from './ui/garage';
// coins (kept for later, off in the game for now): import { buyCar, carPrice, claimDaily, initGarage, ownsCar } from './career';
import { loadChampionship, newChampionship, saveChampionship, scoreRace, standings, type Championship } from './championship';
import { Graphics } from './game/graphics';
import { Showroom } from './game/preview';
import { RaceSession } from './game/session';
import { initLoaders, loadCarsFile, loadTrackIndex, type TrackIndexEntry } from './game/assets';
import { saveSettings, settings } from './settings';
import { clear, fmtTime, h, toast } from './ui/dom';
import { settingsPanel } from './ui/settingsPanel';
import { getLang, t } from './i18n';
import { IS_APP } from './mobile/platform';
import { mobileAppLink } from './mobile/installScreen';
import * as acc from './net/account';
import { flagImg, friendsPanel, recordsPage, signInModal } from './ui/social';
import { profilePage, recentPlayersPanel } from './ui/profile';
import { avatarEl } from './ui/avatar';
import { cinematicReel, trackReel } from './ui/reel';
import { ICONS } from './ui/icons';
import { trackOutline } from './ui/trackMap';

type Screen = 'menu' | 'lobby' | 'briefing' | 'watch' | 'loading' | 'race' | 'results';
type LobbyStep = 'circuit' | 'conditions' | 'session' | 'rules' | 'car';

/** Maps with their own menu photos (photo_<shot>_<map>.webp, tools/e2e/photos.mjs) and their countries. */
const MAP_PHOTOS = new Set(['zandvoort', 'spa']);
/** (the oval is no real place: no country shown) */
const MAP_COUNTRY: Record<string, string> = { zandvoort: 'NL', spa: 'BE', nurburgring: 'DE', nordschleife: 'DE' };
/** A circuit and its layouts: the Nordschleife's 24 h layout is the Nürburgring's, as its GP and short ones. */
const CIRCUIT_NAME: Record<string, string> = { nurburgring: 'Nürburgring', zandvoort: 'Circuit Zandvoort', spa: 'Circuit de Spa-Francorchamps' };
function circuitOf(tr: { id: string; map?: string }): string {
  return tr.map === 'nordschleife' ? 'nurburgring' : (tr.map ?? tr.id);
}
function circuitsOf<T extends { id: string; map?: string; default?: boolean }>(tracks: T[]): [string, T[]][] {
  const by = new Map<string, T[]>();
  for (const tr of tracks) by.set(circuitOf(tr), [...(by.get(circuitOf(tr)) ?? []), tr]);
  // each circuit's main layout first (the default, else the first listed)
  return [...by.entries()].map(([k, ls]) => [k, [...ls].sort((a, b) => Number(!!b.default) - Number(!!a.default))]);
}

export class App {
  /** The weekend so far, driver by driver (iRacing's Results & Stats): practice, qualifying, grid and race. */
  private weekend = new Map<
    string,
    { nick: string; num: number | null; country: string | null; practice?: number; qualify?: number; qualifyMs?: number | null; grid?: number; race?: string }
  >();
  private profileLoaded = false;
  private ui: HTMLElement;
  private gfx: Graphics;
  private showroom: Showroom;
  private cars: CarsFile | null = null;
  private conn: Connection | null = null;
  private room: RoomSnapshot | null = null;
  private me = '';
  private session: RaceSession | null = null;
  private pendingRace: RaceSetup | null = null;
  private pendingStartAt: number | null = null;
  private screenNow: Screen = 'menu';
  private get screen(): Screen {
    return this.screenNow;
  }
  /** Every screen change tells signed-in friends where I am (presence). */
  private set screen(s: Screen) {
    this.screenNow = s;
    this.sendPresence();
  }
  private lobbyEl: HTMLElement | null = null;
  private overlay: HTMLElement | null = null;
  private countdownEl: HTMLElement | null = null;
  private offs: (() => void)[] = [];

  constructor(root: HTMLElement) {
    this.ui = h('div.ui');
    root.append(this.ui);
    this.gfx = new Graphics(root);
    initLoaders(this.gfx.renderer);
    this.showroom = new Showroom(this.gfx);
    this.gfx.onContextLost = () => this.showContextLost();
    this.gfx.onContextRestored = () => {
      document.querySelector('.context-lost')?.remove();
      toast(t('Graphics restored'));
    };
    loadCarsFile()
      .then((c) => {
        this.cars = c;
        // coins (off for now): the garage, the first time: the most affordable cars (career.ts)
        // initGarage(c.cars.filter((x) => x.role !== 'safety'));
        if (this.screen === 'lobby') this.renderLobby();
      })
      .catch((e: Error) => this.fatal(e.message));
    window.addEventListener('beforeunload', () => this.conn?.close());
    // the menus' scale for the screen (styles.css: --menu-fit): a laptop shows the desktop layout, smaller
    const fit = () => {
      const k = Math.max(0.7, Math.min(1, Math.min(window.innerWidth / 1500, window.innerHeight / 860)));
      document.documentElement.style.setProperty('--menu-fit', k.toFixed(3));
    };
    fit();
    window.addEventListener('resize', fit);
    void loadTrackIndex().then((t) => {
      this.trackIndex = t;
      if (this.screen === 'lobby') this.renderLobby();
    });
    // browsers only allow audio after a user gesture: create it on the first click / key press
    const unlock = () => {
      if (!this.audio) {
        try {
          this.audio = new GameAudio(settings.audio);
        } catch (e) {
          console.warn('[audio] unavailable', e);
        }
      }
      this.audio?.resume();
    };
    window.addEventListener('pointerdown', unlock, true);
    window.addEventListener('keydown', unlock, true);
  }

  private audio: GameAudio | null = null;
  private backdropEl: HTMLElement | null = null;
  /** The intro reel behind the waiting screens (a race in progress you join next, watching between sessions). */
  private waitReel: { key: string; dispose: () => void } | null = null;

  private setWaitReel(trackId: string | null): void {
    const key = trackId ?? '';
    if (this.waitReel?.key === key) return;
    this.waitReel?.dispose();
    this.waitReel = null;
    if (!trackId) return;
    const entry = this.trackIndex.find((tr) => tr.id === trackId);
    const r = cinematicReel(trackReel(entry?.map, t(entry?.name ?? ''), null, t('NEXT RACE')), { loop: true, bars: false, shotMs: 5200 });
    r.el.classList.add('lobby-reel');
    document.getElementById('app')?.prepend(r.el);
    this.waitReel = { key, dispose: r.dispose };
  }

  /**
   * Full-screen photo behind the menus (in-engine shots of the circuit, tools/e2e/photos.mjs); null in races.
   * Other maps than the Nürburgring have their own set (photo_<name>_<map>.webp), picked by the session's track.
   */
  private setBackdrop(name: 'hero' | 'grid' | 'straight' | 'aerial' | 'pole' | null, trackId?: string): void {
    this.showroom.stop();
    if (!this.backdropEl) {
      this.backdropEl = h('div.backdrop');
      document.getElementById('app')?.prepend(this.backdropEl);
    }
    this.backdropEl.classList.toggle('show', !!name);
    // loading: the circuit photo drifts slowly (a CSS animation, alive even while the game builds the world)
    this.backdropEl.classList.toggle('kenburns', !!name && this.screen === 'loading');
    const map = this.trackIndex.find((tr) => tr.id === trackId)?.map;
    const img = `url(${uiAsset(`photo_${name}${map && map !== 'nurburgring' ? `_${map}` : ''}.webp`)})`;
    if (name && this.backdropEl.style.backgroundImage !== img) this.backdropEl.style.backgroundImage = img;
  }

  private sendPresence(): void {
    const s = this.screenNow;
    const code = this.conn && !isLocalCode(this.conn.code) ? this.conn.code : null;
    const race = this.session?.race ?? this.pendingRace;
    if (s === 'menu') acc.setPresence({ state: 'menu', room: null, trackId: null, session: null });
    else if (s === 'lobby' || s === 'briefing') acc.setPresence({ state: 'lobby', room: code, trackId: this.room?.conditions.trackId ?? null, session: null });
    else
      acc.setPresence({
        state: this.spectating || s === 'watch' ? 'watching' : 'racing',
        room: code,
        trackId: race?.trackId ?? null,
        session: race?.kind ?? null,
      });
  }

  /* ----------------------------------------------------------------- menu --- */

  showMenu(error = ''): void {
    this.screen = 'menu';
    // whatever the race left on top (the pause menu after "Leave race" stayed over the menu, which then took no clicks)
    this.setPause(false);
    this.setCountdown('', '');
    this.teardownConnection();
    this.setWaitReel(null);
    this.setBackdrop('hero');
    // signed in: your nickname is the account's
    const signedIn = acc.account();
    const nick = h('input.mm-nick', {
      type: 'text',
      maxlength: 16,
      placeholder: t('Your nickname'),
      value: signedIn?.user.nick ?? settings.nickname,
      autocomplete: 'off',
      spellcheck: 'false',
      disabled: !!signedIn,
    });
    const code = h('input.code-input', { type: 'text', maxlength: 7, placeholder: t('ROOM CODE'), autocomplete: 'off', spellcheck: 'false' });
    const err = h('div.form-error', { text: error });
    const busy = (b: boolean) => document.querySelector('.mm')?.classList.toggle('busy', b);
    // choose the car before the session (Assetto Corsa EVO and Le Mans Ultimate: car, then the race): the garage
    // opens on the car you had, one click to go on with it; false when backed out
    const pickCar = async (cta: string): Promise<boolean> => {
      const list = (this.cars?.cars ?? []).filter((c) => c.role !== 'safety');
      if (!list.length) return true;
      const id = await garageModal(list, settings.garageCar && list.some((c) => c.id === settings.garageCar) ? settings.garageCar : null, cta);
      if (!id) return false;
      settings.garageCar = id;
      saveSettings(settings);
      return true;
    };
    const readNick = (): string | null => {
      const r = sanitizeNickname(nick.value);
      if (!r.ok) {
        err.textContent = r.error;
        nick.focus();
        return null;
      }
      settings.nickname = r.nick;
      saveSettings(settings);
      return r.nick;
    };
    const create = async () => {
      const n = readNick();
      if (!n) return;
      if (!(await pickCar(t('Create room')))) return;
      busy(true);
      err.textContent = '';
      try {
        const c = await createRoom();
        await this.join(c, n);
      } catch (e) {
        err.textContent = t((e as Error).message);
      } finally {
        busy(false);
      }
    };
    const host = async () => {
      const n = readNick();
      if (!n) return;
      if (!(await pickCar(t('Host on this device')))) return;
      busy(true);
      err.textContent = '';
      try {
        await this.join(await hostRace(), n);
      } catch (e) {
        err.textContent = t((e as Error).message);
      } finally {
        busy(false);
      }
    };
    const hostPanel = () =>
      h(
        'div.mm-panel.mm-host',
        {},
        h('h3', { text: t('Race on the same Wi-Fi') }),
        h('p.muted', {
          text: t('Host the race on this device (a phone works): your friends join with its code and connect straight to you. No account needed.'),
        }),
        h('button.primary.mm-wide', { text: t('Host on this device'), onclick: () => void host() }),
      );
    const solo = async () => {
      const n = readNick();
      if (!n) return;
      if (!(await pickCar(t('Race with this car')))) return;
      busy(true);
      err.textContent = '';
      try {
        await this.join(await createLocalRoom(), n);
      } catch (e) {
        err.textContent = t((e as Error).message);
      } finally {
        busy(false);
      }
    };
    const joinIt = async () => {
      const n = readNick();
      if (!n) return;
      const c = normalizeRoomCode(code.value);
      if (!c) {
        err.textContent = t('Enter the 5-character room code.');
        code.focus();
        return;
      }
      if (!(await pickCar(t('Join the room')))) return;
      busy(true);
      err.textContent = '';
      try {
        // a race hosted on a device: straight to it (no account needed, as on a LAN)
        const p2p = await isP2pCode(c);
        if (!p2p && !online) {
          err.textContent = t('Online needs an account');
          return;
        }
        await this.join(c, n);
      } catch (e) {
        err.textContent = t((e as Error).message);
      } finally {
        busy(false);
      }
    };
    const watchIt = async (codeIn?: string) => {
      const n = readNick();
      if (!n) return;
      const c = normalizeRoomCode(codeIn ?? code.value);
      if (!c) {
        err.textContent = t('Enter the 5-character room code.');
        code.focus();
        return;
      }
      busy(true);
      err.textContent = '';
      try {
        await this.join(c, n, true);
      } catch (e) {
        err.textContent = t((e as Error).message);
      } finally {
        busy(false);
      }
    };
    const joinCode = async (c: string) => {
      code.value = c;
      await joinIt();
    };
    // quick match (the consoles' "quick race"): the fullest public lobby with a free place, else a new public room
    // that others find in the list
    const quick = async () => {
      const n = readNick();
      if (!n) return;
      if (!(await pickCar(t('Find a race')))) return;
      busy(true);
      err.textContent = '';
      try {
        const rooms = await listPublicRooms().catch(() => [] as RoomSummary[]);
        const open = rooms.filter((r) => r.phase === 'lobby' && r.drivers < r.maxPlayers).sort((a, b) => b.humans - a.humans || b.drivers - a.drivers);
        if (open.length) {
          toast(t("Joining {host}'s room", { host: open[0].host }));
          await this.join(open[0].code, n);
        } else {
          await this.join(await createRoom(), n);
          this.conn?.sendJson({ t: 'setPublic', isPublic: true });
          toast(t('No open lobby right now: your room is public, others can join it.'), 5000);
        }
      } catch (e) {
        err.textContent = t((e as Error).message);
      } finally {
        busy(false);
      }
    };
    code.addEventListener('input', () => (code.value = code.value.toUpperCase()));
    // an invite link (?join=CODE from a lobby's "Invite link"): the code filled in on the online tab
    const invited = normalizeRoomCode(new URLSearchParams(location.search).get('join') ?? '');
    if (invited) {
      history.replaceState(null, '', location.pathname);
      code.value = invited;
      this.menuTab = 'online';
      setTimeout(() => toast(t('Invited to room {code}: press Join.', { code: invited }), 6000), 400);
    }
    code.addEventListener('keydown', (e) => e.key === 'Enter' && void joinIt());
    // online play is for signed-in drivers (the server refuses the others: no account, no server use); the local
    // dev server has no accounts, so dev builds may play online without one
    // (and when the server keeps no accounts at all, it lets everyone in: so does the menu, once it knows)
    const online = !!signedIn || import.meta.env.DEV || acc.accountsEnabled() === false;
    if (!online && acc.accountsEnabled() === null)
      void acc.probeAccounts().then((on) => {
        if (!on && this.screen === 'menu') this.showMenu(error);
      });
    // the driver profile from the server, once a visit (signed in on another device, or before profiles existed)
    if (signedIn && !this.profileLoaded) {
      this.profileLoaded = true;
      void acc.refreshProfile().then(() => this.screen === 'menu' && this.showMenu(error));
    }
    const signIn = () => document.body.append(signInModal(() => this.showMenu()));
    const locked = (text: string) => h('div.mm-lock', {}, h('span.mm-lock-icon', { html: ICONS.lock }), h('span', { text }));
    /** A big mode tile, as in the F1 / GT menus: a photo, a title, one line, and what it does. */
    const tile = (cls: string, photo: string, kicker: string, title: string, sub: string, onclick: (() => void) | null, extra?: HTMLElement | null) =>
      h(
        `button.mm-tile.${cls}`,
        { onclick: onclick ?? (() => signIn()), style: `--photo: ${cssUrl(photo)}`, 'aria-disabled': onclick ? null : 'true' },
        h('span.mm-tile-chips', {}, h('span.mm-tile-kicker', { text: kicker }), h('span.mm-tile-class', { text: 'GT3' })),
        h('span.mm-tile-title', { text: title }),
        h('span.mm-tile-sub', { text: sub }),
        h('span.mm-tile-go', { html: `${onclick ? t('Start') : t('Locked')} ${ICONS.right}` }),
        extra ?? null,
      );
    let tab: 'play' | 'garage' | 'profile' | 'online' | 'friends' | 'records' = this.menuTab;
    const body = h('div.mm-body');
    const tabs = h('nav.mm-tabs');
    const renderTab = () => {
      this.menuTab = tab;
      for (const b of tabs.querySelectorAll('button')) b.classList.toggle('on', b.getAttribute('data-tab') === tab);
      document.querySelector('.mm')?.setAttribute('data-tab', tab);
      if (tab === 'garage') {
        const list = (this.cars?.cars ?? []).filter((c) => c.role !== 'safety');
        body.replaceChildren(
          list.length
            ? garagePicker(list, {
                current: settings.garageCar,
                kicker: t('Garage'),
                title: t('Your car'),
                cta: t('Select car'),
                state: this.garageState,
                onPick: (id) => {
                  settings.garageCar = id;
                  saveSettings(settings);
                  toast(t('{car} is your car: it is picked for you in every lobby.', { car: list.find((c) => c.id === id)?.name ?? id }), 3500);
                  renderTab();
                },
              })
            : h('p.muted', { text: t('Loading…') }),
        );
        return;
      }
      if (tab === 'records') {
        body.replaceChildren(recordsPage(this.trackIndex, this.cars?.cars ?? [], this.trackIndex.find((x) => x.default)?.id ?? ''));
        return;
      }
      if (tab === 'profile') {
        body.replaceChildren(
          profilePage({
            cars: this.cars?.cars ?? [],
            tracks: this.trackIndex,
            onChanged: () => this.showMenu(),
            signIn,
            openGarage: () => {
              tab = 'garage';
              renderTab();
            },
          }),
        );
        return;
      }
      if (tab === 'play')
        body.replaceChildren(
          h(
            'div.mm-tiles',
            {},
            // each tile a different car and circuit (tools/e2e/photos.mjs: Spa, the Nürburgring, Zandvoort)
            tile(
              'solo',
              'photo_hero_spa.webp',
              t('OFFLINE'),
              t('Play solo (offline)'),
              t('Race the AI on any circuit. No account, no server.'),
              () => void solo(),
            ),
            tile(
              'quick',
              'photo_grid_spa.webp',
              t('ONLINE'),
              t('Quick match'),
              t('Straight into an open public lobby, or open one for others.'),
              online ? () => void quick() : null,
              online ? null : locked(t('Sign in to play online')),
            ),
            tile(
              'online',
              'photo_hero.webp',
              t('ONLINE'),
              t('Create room'),
              t('Your own lobby: invite friends with the room code, add AI cars.'),
              online ? () => void create() : null,
              online ? null : locked(t('Sign in to play online')),
            ),
            tile(
              'champ',
              'photo_aerial_spa.webp',
              t('OFFLINE'),
              loadChampionship()
                ? t('Championship · round {n}/{m}', { n: (loadChampionship()?.done ?? 0) + 1, m: loadChampionship()?.rounds.length ?? 0 })
                : t('Championship'),
              t('A season against the AI on every circuit, points as in F1.'),
              () => this.championshipMenu(readNick),
            ),
            tile(
              'join',
              'photo_hero_zandvoort.webp',
              t('ONLINE'),
              t('Join friends'),
              t('A room code from a friend, or a live public session.'),
              online
                ? () => {
                    tab = 'online';
                    renderTab();
                  }
                : null,
              online ? null : locked(t('Sign in to play online')),
            ),
          ),
          this.homeStrip(
            () => {
              tab = 'garage';
              renderTab();
            },
            () => {
              tab = 'profile';
              renderTab();
            },
          ),
          err,
        );
      else if (tab === 'online')
        body.replaceChildren(
          online
            ? h(
                'div.mm-online',
                {},
                h(
                  'div.mm-panel.mm-join',
                  {},
                  h('h3', { text: t('Join with a code') }),
                  h(
                    'div.join-row',
                    {},
                    code,
                    h('button.primary', { text: t('Join'), onclick: () => void joinIt() }),
                    h('button.ghost', { text: t('Watch'), title: t('Spectate this room'), onclick: () => void watchIt() }),
                  ),
                  h('button.mm-wide', { text: t('Create room'), onclick: () => void create() }),
                  err,
                ),
                hostPanel(),
                this.roomList(joinCode, watchIt),
              )
            : h(
                'div.mm-panel.mm-gate',
                {},
                h('h3', { text: t('Online needs an account') }),
                h('p.muted', { text: t('Sign in to create rooms, join friends and watch live sessions. Solo races work without one.') }),
                h('button.primary', { text: t('Sign in / create account'), onclick: signIn }),
                hostPanel(),
                h('h3', { text: t('Join a race hosted on a device') }),
                h('div.join-row', {}, code, h('button.primary', { text: t('Join'), onclick: () => void joinIt() })),
                err,
              ),
        );
      else
        body.replaceChildren(
          signedIn
            ? h(
                'div.mm-friends',
                {},
                friendsPanel(
                  () => this.trackIndex,
                  (c) => void joinCode(c),
                  (c) => void watchIt(c),
                ),
                recentPlayersPanel(this.trackIndex),
              )
            : h(
                'div.mm-panel.mm-gate',
                {},
                h('h3', { text: t('Friends') }),
                h('p.muted', { text: t('Sign in to add friends, see where they are and join their lobbies.') }),
                h('button.primary', { text: t('Sign in / create account'), onclick: signIn }),
              ),
        );
    };
    const tabBtn = (id: typeof tab, label: string) =>
      h('button', {
        'data-tab': id,
        text: label,
        onclick: () => {
          tab = id;
          renderTab();
        },
      });
    tabs.append(
      tabBtn('play', t('Play')),
      tabBtn('garage', t('Garage')),
      tabBtn('online', t('Online')),
      tabBtn('friends', t('Friends')),
      tabBtn('profile', t('Profile')),
      tabBtn('records', t('Records')),
    );
    // the driver: account chip (signed in) or the nickname for offline play and a sign-in button
    // the solo career on the driver chip: licence and Safety Rating, level (iRacing's licence badge, the games' level)
    // coins (off for now): the daily bonus, once a day (the games' login reward), and the coins on the chip
    // const daily = claimDaily();
    // if (daily) setTimeout(() => toast(t('Daily bonus: +{n} coins', { n: daily.toLocaleString() }), 4500), 600);
    const career = loadCareer();
    // const coinsBadge = h('span.mm-coins', { title: t('Coins'), html: `${ICONS.coin}<b>${career.coins.toLocaleString()}</b>` });
    const careerBadge = h(
      'span.mm-career',
      { title: `${t(LICENCE_NAME[career.licence])} · ${t('Safety Rating')} ${career.sr.toFixed(2)}` },
      h('b.lic', { text: `${career.licence} ${career.sr.toFixed(2)}`, style: `background:${LICENCE_COLOUR[career.licence]}` }),
      h('small', { text: t('Lv {n}', { n: levelOf(career.xp).level }) }),
    );
    const profile = signedIn
      ? h(
          'div.mm-profile',
          {},
          h(
            'button.mm-avatar.has-av',
            {
              title: t('Driver profile'),
              'aria-label': t('Driver profile'),
              onclick: () => {
                tab = 'profile';
                renderTab();
              },
            },
            avatarEl(
              {
                avatar: signedIn.user.avatar ?? settings.profile.avatar,
                colour: signedIn.user.colour ?? settings.profile.colour,
                photo: settings.profile.photo,
              },
              40,
            ),
          ),
          careerBadge,
          // coinsBadge,
          h(
            'div.mm-who',
            {},
            h('b.mm-name', {}, flagImg(signedIn.user.country, 18), signedIn.user.abbr ? `${signedIn.user.nick} · ${signedIn.user.abbr}` : signedIn.user.nick),
            h('button.mm-status.on.linkish', {
              text: t('Edit driver profile'),
              onclick: () => {
                tab = 'profile';
                renderTab();
              },
            }),
          ),
          h('button.mm-profile-btn.ghost', {
            text: t('Sign out'),
            onclick: async () => {
              await acc.logout().catch(() => {});
              this.showMenu();
            },
          }),
        )
      : h(
          'div.mm-profile',
          {},
          h(
            'button.mm-avatar.off.has-av',
            {
              title: t('Driver profile'),
              'aria-label': t('Driver profile'),
              onclick: () => {
                tab = 'profile';
                renderTab();
              },
            },
            avatarEl({ avatar: settings.profile.avatar, colour: settings.profile.colour, photo: settings.profile.photo }, 40),
          ),
          careerBadge,
          // coinsBadge,
          h('label.mm-who', { title: t('Your nickname for solo races') }, nick, h('span.mm-status', { text: t('Offline · solo only') })),
          h('button.mm-profile-btn.primary', { text: t('Sign in'), onclick: signIn }),
        );
    this.setUi(
      h(
        'div.menu.mm',
        {},
        h(
          'header.mm-top',
          {},
          h('div.logo', {}, h('span', { text: 'GRID' }), h('b', { text: 'CORSA' })),
          tabs,
          profile,
          h('button.mm-gear', { type: 'button', html: ICONS.gear, title: t('Settings'), 'aria-label': t('Settings'), onclick: () => this.openSettings() }),
        ),
        h('div.mm-hero', {}, h('span.mm-kicker', { text: t('GT3 · Nürburgring · Spa · Zandvoort') }), h('h1', { text: t('Ready to race') })),
        body,
        h(
          'footer.mm-foot',
          {},
          h(
            'span.mm-keys',
            {},
            h('kbd', { text: 'W/S' }),
            h('span', { text: t('Throttle / brake') }),
            h('kbd', { text: 'A/D' }),
            h('span', { text: t('Steer') }),
            h('kbd', { text: 'V' }),
            h('span', { text: t('Camera') }),
            h('kbd', { text: 'Esc' }),
            h('span', { text: t('Menu') }),
          ),
          IS_APP ? null : mobileAppLink(),
        ),
      ),
    );
    renderTab();
    if (!nick.value) nick.focus();
  }

  /**
   * Under the mode tiles, as the F1 and Gran Turismo home screens: your car (to change in the garage), your last
   * session and where your career stands.
   */
  private homeStrip(openGarage: () => void, openProfile: () => void): HTMLElement {
    const cars = this.cars?.cars ?? [];
    const car = cars.find((c) => c.id === settings.garageCar && c.role !== 'safety') ?? null;
    const last = loadHistory()[0] ?? null;
    const career = loadCareer();
    const lv = levelOf(career.xp);
    const trackName = (id: string) => t(this.trackIndex.find((x) => x.id === id)?.name ?? id);
    const kind = (k: string) => (k === 'race' ? t('Race') : k === 'qualifying' ? t('Qualifying') : t('Practice'));
    return h(
      'div.mm-strip',
      {},
      h(
        'button.mm-card.mm-car',
        { type: 'button', onclick: openGarage },
        car ? h('img', { src: heroUrl(car), alt: '', draggable: 'false', onerror: (e: Event) => ((e.target as HTMLImageElement).src = car.thumbnail) }) : null,
        h(
          'span.mm-card-text',
          {},
          h('small', { text: t('Your car') }),
          h('b', { text: car ? car.name : t('Choose your car') }),
          h('em', { text: car ? t('Change in the garage') : t('Open the garage') }),
        ),
      ),
      h(
        'button.mm-card',
        { type: 'button', onclick: openProfile },
        h(
          'span.mm-card-text',
          {},
          h('small', { text: t('Last session') }),
          last
            ? h('b', { text: `${last.position > 0 ? `P${last.position}` : last.kind === 'race' ? 'DNF' : '—'} · ${trackName(last.trackId)}` })
            : h('b', { text: t('No sessions yet') }),
          h('em', { text: last ? `${kind(last.kind)}${last.bestLapMs ? ` · ${t('best')} ${fmtTime(last.bestLapMs)}` : ''}` : t('Your results show here') }),
        ),
      ),
      h(
        'button.mm-card',
        { type: 'button', onclick: openProfile },
        h(
          'span.mm-card-text',
          {},
          h('small', { text: t('Driver') }),
          h('b', { text: `${t('Level {n}', { n: lv.level })} · ${career.licence} ${career.sr.toFixed(2)}` }),
          h('span.mm-xp', {}, h('i', { style: `width:${((lv.into / lv.need) * 100).toFixed(1)}%` })),
          h('em', { text: t('{w} wins · {p} podiums · {r} starts', { w: career.wins, p: career.podiums, r: career.races }) }),
        ),
      ),
    );
  }

  /** The main menu's open tab (kept when the menu is drawn again). */
  private menuTab: 'play' | 'garage' | 'profile' | 'online' | 'friends' | 'records' = 'play';
  /** The garage's car, brand filter and search, kept across redraws (menu and lobby). */
  private garageState = { shown: null as string | null, brand: '', query: '' };

  /** Watching (spectator connection): no car, no lobby controls. */
  private spectating = false;

  private async join(code: string, nick: string, spectate = false): Promise<void> {
    this.spectating = spectate;
    const conn = new Connection(code, nick, spectate);
    this.conn = conn;
    this.offs.push(conn.on((m) => this.onMessage(m)));
    this.offs.push(
      conn.onState((s) => {
        document.body.classList.toggle('reconnecting', s === 'reconnecting');
      }),
    );
    try {
      await conn.connect();
    } catch (e) {
      this.teardownConnection();
      if (e instanceof RoomError) {
        const msg: Record<string, string> = {
          room_not_found: t('Room not found. Check the code with your friend.'),
          room_full: t('Room is full ({n} players).', { n: MAX_PLAYERS }),
          nick_taken: t('That nickname is already used in this room. Pick another one.'),
        };
        throw new Error(msg[e.code] ?? t(e.message));
      }
      throw e;
    }
  }

  private teardownConnection(): void {
    if (this.conn && isHostedCode(this.conn.code)) stopHosting();
    for (const off of this.offs) off();
    this.offs = [];
    this.conn?.close();
    this.conn = null;
    this.room = null;
    this.filled = false;
    this.aloneSince = 0;
    clearTimeout(this.fillTimer);
    this.session?.dispose();
    this.session = null;
    this.chatBox = null;
  }

  /**
   * The room's chat (the lobby's sidebar, as the online racers' lobbies have it): made once a connection and moved
   * into each new drawing of the lobby, so a line being typed survives the lobby redrawing as players come and go.
   */
  private chatBox: { el: HTMLElement; list: HTMLElement; input: HTMLInputElement } | null = null;
  private chat(): HTMLElement {
    if (this.chatBox) return this.chatBox.el;
    const list = h('div.chat-list', { 'aria-live': 'polite' }, h('p.chat-hint', { text: t('Say hello to the room.') }));
    const input = h('input.chat-input', {
      type: 'text',
      maxlength: CHAT_MAX,
      placeholder: t('Message the room'),
      spellcheck: 'true',
      'aria-label': t('Message the room'),
    });
    const send = () => {
      const text = input.value.trim();
      if (!text) return;
      this.conn?.sendJson({ t: 'chat', text });
      input.value = '';
    };
    // typing must not reach the game's keys (the lobby has none, but Esc / Enter elsewhere)
    input.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter') send();
    });
    const el = h(
      'section.lobby-chat',
      {},
      h('h3', { html: `${ICONS.chat} ${t('Chat')}` }),
      list,
      h('div.chat-row', {}, input, h('button.chat-send', { type: 'button', html: ICONS.send, title: t('Send'), 'aria-label': t('Send'), onclick: send })),
    );
    this.chatBox = { el, list, input };
    return el;
  }

  private onChat(m: Extract<ServerMsg, { t: 'chat' }>): void {
    const box = this.chatBox;
    const mine = m.from === this.me;
    if (box) {
      box.list.querySelector('.chat-hint')?.remove();
      const time = new Date(m.at).toLocaleTimeString(getLang(), { hour: '2-digit', minute: '2-digit' });
      box.list.append(h(`p.chat-line${mine ? '.me' : ''}`, {}, h('b', { text: m.nick }), h('span', { text: m.text }), h('small', { text: time })));
      while (box.list.childElementCount > 80) box.list.firstElementChild?.remove();
      box.list.scrollTop = box.list.scrollHeight;
    }
    // not looking at the lobby (in a race, the results): the line as a toast
    if (!mine && this.screen !== 'lobby') toast(`${m.nick}: ${m.text}`, 5000);
  }

  /* ------------------------------------------------------------- messages --- */

  private onMessage(m: ServerMsg): void {
    switch (m.t) {
      case 'welcome':
        this.me = m.you;
        this.room = m.room;
        if (m.race && m.room.phase !== 'lobby') {
          // reconnect into a running race
          if (!this.session || this.session.race.raceId !== m.race.raceId) void this.startLoading(m.race, m.startAt);
        } else if (this.screen !== 'results') this.showLobby();
        if (this.spectating) toast(t('Watching this room: the next session will show here.'), 4000);
        if (m.room.players.find((p) => p.id === m.you)?.waiting) toast(t('A race is in progress. You will join the next one.'), 5000);
        break;
      case 'room':
        this.room = m.room;
        this.autoFill();
        this.autoCar();
        if (m.room.phase === 'briefing' && (this.screen === 'lobby' || this.screen === 'briefing')) this.renderBriefing();
        else if (this.screen === 'briefing') this.showLobby();
        else if (this.screen === 'lobby') this.renderLobby();
        else if (this.screen === 'watch') this.renderWatch();
        this.session?.updateRoom(m.room);
        break;
      case 'chat':
        this.onChat(m);
        break;
      case 'carLock':
        if (!m.ok && m.carId) {
          const owner = this.room?.players.find((p) => p.id === m.owner)?.nick;
          toast(owner ? t('{owner} already has that car.', { owner }) : t('That car is not available.'));
        }
        break;
      case 'raceSetup':
        void this.startLoading(m.race, null);
        break;
      case 'countdown':
        if (this.session) this.session.setStartAt(m.startAt);
        else this.pendingStartAt = m.startAt;
        break;
      case 'error':
        if (m.fatal) {
          this.showMenu(t(m.message));
        } else toast(t(m.message));
        break;
      default:
        break;
    }
  }

  /* ---------------------------------------------------------------- lobby --- */

  /** When the waiting online lobby began (you its host, alone in it), and whether the bots were already added. */
  private aloneSince = 0;
  private filled = false;
  private fillTimer = 0;

  /**
   * Nobody joined an online room within 15 s: the host gets AI drivers (real-sounding names, server room.ts), as
   * online games fill a lobby that is taking too long, up to 7 of them or the free cars. A player joining later still
   * can (a bot gives its place up only if the host removes it).
   */
  /** The garage car, picked for you on arriving in a lobby (once a room: changing it there is yours to do). */
  private autoCarFor = '';
  private autoCar(): void {
    const r = this.room;
    const mine = r?.players.find((p) => p.id === this.me);
    const car = settings.garageCar;
    if (!r || !mine || mine.carId || this.spectating || !car || this.autoCarFor === r.code) return;
    if (r.phase !== 'lobby' && !mine.waiting) return;
    if (!(this.cars?.cars ?? []).some((c) => c.id === car && c.role !== 'safety')) return;
    this.autoCarFor = r.code;
    this.conn?.sendJson({ t: 'selectCar', carId: car });
  }

  private autoFill(): void {
    const r = this.room;
    const online = !!this.conn && !isLocalCode(r?.code ?? this.conn.code);
    const host = r?.players.find((p) => p.id === this.me)?.host;
    const humans = r?.players.filter((p) => !p.bot).length ?? 0;
    const bots = r?.players.filter((p) => p.bot).length ?? 0;
    if (!r || !online || !host || r.phase !== 'lobby' || humans > 1 || bots > 0 || this.spectating) {
      if (!r || r.phase !== 'lobby' || humans > 1) this.aloneSince = 0;
      clearTimeout(this.fillTimer);
      return;
    }
    if (this.filled) return;
    if (!this.aloneSince) this.aloneSince = performance.now();
    clearTimeout(this.fillTimer);
    const wait = Math.max(0, 15000 - (performance.now() - this.aloneSince));
    this.fillTimer = window.setTimeout(() => {
      const now = this.room;
      if (!now || now.phase !== 'lobby' || now.players.filter((p) => !p.bot).length > 1 || now.players.some((p) => p.bot)) return;
      this.filled = true;
      for (let i = 0; i < 7; i++) this.conn?.sendJson({ t: 'addBot' });
      toast(t('Nobody joined in 15 s: AI drivers added. Players can still join.'), 5000);
    }, wait);
  }

  private showLobby(): void {
    // back in the lobby: the next session starts a new weekend
    if (this.screen === 'results') this.weekend.clear();
    if (this.spectating) {
      this.session?.dispose();
      this.session = null;
      this.renderWatch();
      return;
    }
    this.screen = 'lobby';
    this.session?.dispose();
    this.session = null;
    this.setBackdrop('straight', this.room?.conditions.trackId);
    this.lobbyEl = null;
    if (this.room?.phase === 'briefing') this.renderBriefing();
    else this.renderLobby();
  }

  private myInfo() {
    return this.room?.players.find((p) => p.id === this.me);
  }

  private trackIndex: TrackIndexEntry[] = [];
  private tyreSentFor = '';

  /** Session setup (host), forecast, and the player's car setup (tyres, wing, brake bias). */
  private prepPanel(room: RoomSnapshot, isHost: boolean, withCar = false): HTMLElement {
    const c = room.conditions;
    const edit = isHost && room.phase === 'lobby';
    const send = (patch: Record<string, unknown>) => this.conn?.sendJson({ t: 'setConditions', ...patch } as ClientMsg);
    const sel = <T extends string | number>(value: T, options: [T, string][], on: (v: string) => void) =>
      edit
        ? h(
            'select',
            { onchange: (e: Event) => on((e.target as HTMLSelectElement).value) },
            ...options.map(([v, l]) => h('option', { value: v, text: l, selected: v === value })),
          )
        : h('b', { text: options.find(([v]) => v === value)?.[1] ?? String(value) });
    const tracks = this.trackIndex.length ? this.trackIndex : [{ id: c.trackId, name: t('Nürburgring GP'), length: 5148 } as TrackIndexEntry];
    const row = (label: string, ctrl: HTMLElement) => h('div.prep-row', {}, h('span', { text: label }), ctrl);
    const plan = planWeather(c.seed, c);
    const w0 = weatherAt(plan, 0);
    const temp0 = temperatures(plan, w0, this.trackIndex.find((tr) => tr.id === c.trackId)?.map);
    const state = w0.wetness > 0.3 ? 'wet' : w0.wetness > 0.05 ? 'damp' : 'dry';
    const change = plan.change
      ? t('{weather} from about minute {min}', { weather: t(WEATHER_LABEL[plan.change.to]), min: Math.max(1, Math.round(plan.change.atSec / 60)) })
      : t('Stable conditions');
    const rec = recommendSetup(plan);
    const cs = settings.carSetup;
    const saveSetup = () => {
      saveSettings(settings);
      if (this.screen === 'briefing') this.renderBriefing();
      else this.renderLobby();
    };
    const tyreBtns = h(
      'div.prep-tyres',
      {},
      ...(['soft', 'medium', 'hard', 'wet'] as const).map((id) => {
        const comp = COMPOUNDS[id];
        return h(
          `button.prep-tyre${cs.tyre === id ? '.on' : ''}`,
          {
            title: t('{name}: grip {dry} % dry / {wet} % wet, wear ×{wear}', {
              name: t(comp.name),
              dry: Math.round(comp.grip * 100),
              wet: Math.round(comp.wetGrip * 100),
              wear: comp.wear,
            }),
            onclick: () => {
              cs.tyre = id;
              this.conn?.sendJson({ t: 'setTyre', tyre: id });
              saveSetup();
            },
          },
          h('img', { src: uiAsset(`tyre_${id}.webp`), alt: comp.letter, draggable: 'false' }),
          h('span', { text: t(comp.name) }),
        );
      }),
    );
    const wingSel = h(
      'select',
      {
        onchange: (e: Event) => {
          cs.wing = (e.target as HTMLSelectElement).value as typeof cs.wing;
          saveSetup();
        },
      },
      ...(['low', 'medium', 'high'] as const).map((k) => h('option', { value: k, text: t(WING[k].label), selected: cs.wing === k })),
    );
    const biasOut = h('output', { text: t('{pct} % front', { pct: Math.round(cs.brakeBias * 100) }) });
    const bias = h('input', {
      type: 'range',
      min: 0.54,
      max: 0.66,
      step: 0.01,
      value: cs.brakeBias,
      oninput: (e: Event) => {
        cs.brakeBias = Number((e.target as HTMLInputElement).value);
        biasOut.textContent = t('{pct} % front', { pct: Math.round(cs.brakeBias * 100) });
        saveSettings(settings);
      },
    });
    return h(
      'div.prep',
      {},
      h('h3', { text: edit ? t('Session · you are the host') : t('Session') }),
      row(
        t('Track'),
        sel(
          c.trackId,
          tracks.map((tr) => [tr.id, `${t(tr.name)} · ${(tr.length / 1000).toFixed(2)} km`] as [string, string]),
          (v) => send({ trackId: v }),
        ),
      ),
      row(
        t('Weather'),
        withCar
          ? h('b', { text: t(WEATHER_LABEL[plan.kind]) })
          : sel(c.weather, [['random', t('Random')], ...WEATHER_KINDS.map((k) => [k, t(WEATHER_LABEL[k])] as [string, string])] as [string, string][], (v) =>
              send({ weather: v }),
            ),
      ),
      row(
        t('Time of day'),
        withCar
          ? h('b', { text: formatHour(plan.startHour) })
          : sel(c.time, Object.entries(TIME_LABEL).map(([k, v]) => [k, t(v)]) as [string, string][], (v) => send({ time: v })),
      ),
      row(
        t('Weather changes'),
        withCar
          ? h('b', { text: change })
          : sel(
              c.changes,
              [
                ['random', t('Possible')],
                ['off', t('Stable')],
                ['on', t('Changing')],
              ],
              (v) => send({ changes: v }),
            ),
      ),
      row(
        t('Length'),
        sel(
          room.sessionMinutes,
          SESSION_MINUTES.map((m) => [m, t('{m} min qualifying', { m })] as [number, string]),
          (v) => this.conn?.sendJson({ t: 'setSession', minutes: Number(v) }),
        ),
      ),
      row(
        t('Practice'),
        sel(
          room.practiceMinutes ?? 0,
          PRACTICE_MINUTE_CHOICES.map((m) => [m, m === 0 ? t('No free practice') : t('{m} min free practice first', { m })] as [number, string]),
          (v) => this.conn?.sendJson({ t: 'setPractice', minutes: Number(v) }),
        ),
      ),
      row(
        t('Room'),
        edit
          ? h(
              'label.switch-row',
              {},
              h('input', {
                type: 'checkbox',
                checked: room.isPublic,
                onchange: (e: Event) => this.conn?.sendJson({ t: 'setPublic', isPublic: (e.target as HTMLInputElement).checked }),
              }),
              h('span', { text: t('Public: listed, anyone can join or watch') }),
            )
          : h('b', { text: room.isPublic ? t('Public') : t('Private (code only)') }),
      ),
      row(
        t('Race'),
        // by laps, or by time as GT World Challenge races are (the leader's lap after the time is up is the last)
        sel(
          (room.raceMinutes ?? 0) > 0 ? `T${room.raceMinutes}` : `L${room.raceLaps}`,
          [
            ...RACE_LAP_CHOICES.map((n) => [`L${n}`, n === 0 ? t('Qualifying only') : t('Race: {n} laps', { n })] as [string, string]),
            ...RACE_MINUTE_CHOICES.filter((m) => m > 0).map((m) => [`T${m}`, t('Race: {m} min + 1 lap', { m })] as [string, string]),
          ],
          (v) => {
            const n = Number(v.slice(1));
            if (v[0] === 'T') this.conn?.sendJson({ t: 'setRaceMinutes', minutes: n });
            else {
              this.conn?.sendJson({ t: 'setRaceMinutes', minutes: 0 });
              this.conn?.sendJson({ t: 'setRaceLaps', laps: n });
            }
          },
        ),
      ),
      row(t('Rules'), this.rulesPanel(room, edit)),
      h(
        'div.forecast',
        {},
        h('b', {
          text: t('Forecast: {weather} · {hour} · {state}', {
            weather: t(WEATHER_LABEL[plan.kind]),
            hour: formatHour(plan.startHour),
            state: t(`${state} track`),
          }),
        }),
        h('span', { text: change }),
        h('span', { text: t('Air {air} °C · track {track} °C at the start', { air: Math.round(temp0.airC), track: Math.round(temp0.trackC) }) }),
        edit ? h('button.ghost.small', { text: t('New forecast'), onclick: () => send({ reroll: true }) }) : null,
      ),
      withCar
        ? null
        : h('p.prep-note', {
            text: t('Tyres, rear wing and brakes are chosen in the briefing, once the host starts: everyone sees the final conditions first.'),
          }),
      withCar ? h('h3', { text: t('Your car') }) : null,
      withCar ? row(t('Tyres'), tyreBtns) : null,
      withCar ? tyreGuide() : null,
      withCar ? row(t('Rear wing'), wingSel) : null,
      withCar ? row(t('Brake balance'), h('div.range', {}, bias, biasOut)) : null,
      withCar && room.rules?.fuel ? this.fuelRow(room, tracks.find((tr) => tr.id === c.trackId)?.length ?? 5000) : null,
      withCar ? this.advancedSetup(temp0.airC) : null,
      !withCar
        ? null
        : h(
            'div.engineer',
            {},
            h('span', { text: t('Engineer: {note}.', { note: rec.note }) }),
            h('button.ghost.small', {
              text: t('Use {tyre} + {wing} wing', { tyre: t(COMPOUNDS[rec.tyre].name), wing: t(WING[rec.wing].label).split(' (')[0].toLowerCase() }),
              onclick: () => {
                cs.tyre = rec.tyre;
                cs.wing = rec.wing;
                this.conn?.sendJson({ t: 'setTyre', tyre: rec.tyre });
                saveSetup();
              },
            }),
          ),
    );
  }

  /** The lobby's current step (per room: a guest starts on the car, the host on the circuit). */
  private lobbyStep: { room: string; step: LobbyStep } | null = null;

  /**
   * The session set up one step at a time, as in ACC / GT7 / F1 lobbies: circuit (cards with each layout's outline,
   * a large preview), conditions, session, rules, car. The host edits; everyone else sees the choices. Each step's
   * tab carries a summary of its choice.
   */
  private lobbySetup(room: RoomSnapshot, isHost: boolean, carPane: HTMLElement, carName: string | null): HTMLElement[] {
    const c = room.conditions;
    const edit = isHost && room.phase === 'lobby';
    if (this.lobbyStep?.room !== room.code) this.lobbyStep = { room: room.code, step: isHost ? 'circuit' : 'car' };
    const step = this.lobbyStep.step;
    const go = (s: LobbyStep) => {
      if (this.lobbyStep) this.lobbyStep.step = s;
      this.renderLobby();
    };
    const send = (patch: Record<string, unknown>) => this.conn?.sendJson({ t: 'setConditions', ...patch } as ClientMsg);
    const tracks = this.trackIndex.length ? this.trackIndex : [{ id: c.trackId, name: 'Nürburgring GP', length: 5148, turns: 15 } as TrackIndexEntry];
    const track = tracks.find((tr) => tr.id === c.trackId) ?? tracks[0];
    const plan = planWeather(c.seed, c);
    const w0 = weatherAt(plan, 0);
    const temp0 = temperatures(plan, w0, track?.map);
    const rules = room.rules ?? { contact: false, pitWindow: false, fuel: false, raceControl: false };
    const raceKey = (room.raceMinutes ?? 0) > 0 ? `T${room.raceMinutes}` : `L${room.raceLaps}`;
    const raceLabel = (k: string) => {
      const n = Number(k.slice(1));
      return k[0] === 'T' ? t('Race: {m} min + 1 lap', { m: n }) : n === 0 ? t('Qualifying only') : t('Race: {n} laps', { n });
    };
    const rerender = () => {
      if (this.screen === 'lobby') this.renderLobby();
    };

    /** Choice chips (the host picks; everyone else sees the choice lit). */
    const chips = <T extends string | number>(value: T, options: [T, string][], on: (v: T) => void) =>
      h(
        `div.lb-chips${edit ? '' : '.ro'}`,
        { role: 'radiogroup' },
        ...options.map(([v, label]) =>
          h(`button.lb-chip${v === value ? '.on' : ''}`, {
            type: 'button',
            role: 'radio',
            'aria-checked': String(v === value),
            text: label,
            disabled: !edit && v !== value,
            onclick: () => edit && v !== value && on(v),
          }),
        ),
      );
    /** A switch with a title and what it does. */
    const toggle = (on: boolean, title: string, help: string, set: ((v: boolean) => void) | null) =>
      h(
        `button.lb-toggle${on ? '.on' : ''}`,
        { type: 'button', role: 'switch', 'aria-checked': String(on), disabled: !set, onclick: () => set?.(!on) },
        h('span.lb-toggle-text', {}, h('b', { text: title }), h('small', { text: help })),
        h('span.lb-switch', {}, h('i')),
      );
    const field = (label: string, ctrl: HTMLElement) => h('div.lb-field', {}, h('h4', { text: label }), ctrl);

    // --- the steps
    const ruleItems: [RuleSwitch, string, string][] = [
      ['contact', t('Car contact'), t('Cars collide and take damage (off: ghost cars that pass through each other)')],
      ['pitWindow', t('Mandatory pit stop'), t('Race: one stop with a driver change inside the pit window, as in GT World Challenge Sprint')],
      ['fuel', t('Fuel and refuelling'), t('Engines burn fuel, you choose your fuel load, stops can refuel (endurance)')],
      ['raceControl', t('Race control'), t('Yellow flags, full-course yellow, the safety car, blue flags and drive-through penalties')],
    ];
    const rulesOn = ruleItems.filter(([k]) => rules[k]).length;
    const steps: [LobbyStep, string, string][] = [
      ['circuit', t('Circuit'), t(track?.name ?? '')],
      ['conditions', t('Conditions'), `${t(WEATHER_LABEL[plan.kind])} · ${formatHour(plan.startHour)}`],
      ['session', t('Session'), raceLabel(raceKey)],
      [
        'rules',
        t('Rules'),
        `${t('Bots')} ${t(botLevelName(rules.botLevel ?? DEFAULT_BOT_LEVEL))} · ${rulesOn ? t('{n} of {max} on', { n: rulesOn, max: ruleItems.length }) : t('Ghost cars')}`,
      ],
      ['car', t('Car'), carName ?? t('Pick a car')],
    ];
    const at = steps.findIndex(([k]) => k === step);

    let pane: HTMLElement;
    if (step === 'circuit') {
      const preview = trackOutline(track.id, rerender);
      const sfx = track.map && track.map !== 'nurburgring' ? `_${track.map}` : '';
      pane = h(
        'div.lb-circuit',
        {},
        h(
          'div.trk-preview',
          { style: `--photo: ${cssUrl(track.map && MAP_PHOTOS.has(track.map) ? `photo_aerial${sfx}.webp` : 'photo_grid.webp')}` },
          h('div.trk-preview-map', { html: preview ?? '' }),
          h(
            'div.trk-preview-info',
            {},
            h('span.lb-kicker', { text: edit ? t('Selected circuit') : t('The host chose') }),
            h('h2', { text: t(track.name) }),
            h(
              'div.trk-facts',
              {},
              h('span', {}, h('b', { text: `${(track.length / 1000).toFixed(2)} km` }), h('small', { text: t('Lap length') })),
              track.turns ? h('span', {}, h('b', { text: String(track.turns) }), h('small', { text: t('Turns') })) : null,
              MAP_COUNTRY[track.map ?? 'nurburgring']
                ? h('span', {}, h('b', { text: MAP_COUNTRY[track.map ?? 'nurburgring'] }), h('small', { text: t('Country') }))
                : null,
            ),
            // the circuit's layouts (the Nürburgring: GP, GP short, the 24 h Gesamtstrecke)
            (() => {
              const layouts = tracks.filter((tr) => circuitOf(tr) === circuitOf(track));
              return layouts.length > 1
                ? h(
                    'div.trk-layouts',
                    {},
                    h('span.lb-kicker', { text: t('Layout') }),
                    chips(
                      track.id,
                      layouts.map(
                        (tr) => [tr.id, `${t(tr.name).replace(/^Nürburgring\s*/, '') || t(tr.name)} · ${(tr.length / 1000).toFixed(2)} km`] as [string, string],
                      ),
                      (v) => send({ trackId: v }),
                    ),
                  )
                : null;
            })(),
          ),
        ),
        h(
          'div.trk-list',
          {},
          // one card a circuit; its layouts are chosen in the preview
          ...circuitsOf(tracks).map(([key, layouts]) => {
            const on = circuitOf(track) === key;
            const shown = on ? track : layouts[0];
            return h(
              `button.trk-card${on ? '.on' : ''}`,
              {
                type: 'button',
                'data-id': shown.id,
                disabled: !edit && !on,
                onclick: () => edit && !on && send({ trackId: layouts[0].id }),
              },
              h('span.trk-card-map', { html: trackOutline(shown.id, rerender) ?? '' }),
              h('span.trk-card-name', { text: t(CIRCUIT_NAME[key] ?? shown.name) }),
              h('span.trk-card-sub', {
                text:
                  layouts.length > 1
                    ? t('{n} layouts', { n: layouts.length })
                    : `${(shown.length / 1000).toFixed(2)} km${shown.turns ? ` · ${t('{n} turns', { n: shown.turns })}` : ''}`,
              }),
            );
          }),
        ),
      );
    } else if (step === 'conditions') {
      const change = plan.change
        ? t('{weather} from about minute {min}', { weather: t(WEATHER_LABEL[plan.change.to]), min: Math.max(1, Math.round(plan.change.atSec / 60)) })
        : t('Stable conditions');
      const state = w0.wetness > 0.3 ? 'wet' : w0.wetness > 0.05 ? 'damp' : 'dry';
      pane = h(
        'div.lb-grid',
        {},
        h(
          'div.lb-col',
          {},
          field(
            t('Weather'),
            chips(c.weather, [['random', t('Random')], ...WEATHER_KINDS.map((k) => [k, t(WEATHER_LABEL[k])] as [string, string])] as [string, string][], (v) =>
              send({ weather: v }),
            ),
          ),
          field(
            t('Time of day'),
            chips(c.time, Object.entries(TIME_LABEL).map(([k, v]) => [k, t(v)]) as [string, string][], (v) => send({ time: v })),
          ),
          field(
            t('Weather changes'),
            chips(
              c.changes,
              [
                ['random', t('Possible')],
                ['off', t('Stable')],
                ['on', t('Changing')],
              ],
              (v) => send({ changes: v }),
            ),
          ),
        ),
        h(
          'div.lb-forecast',
          {},
          h('span.lb-kicker', { text: t('Forecast') }),
          h('h3', { text: `${t(WEATHER_LABEL[plan.kind])} · ${formatHour(plan.startHour)}` }),
          h('p', { text: t(`${state} track`) }),
          h('p', { text: change }),
          h(
            'div.trk-facts',
            {},
            h('span', {}, h('b', { text: `${Math.round(temp0.airC)} °C` }), h('small', { text: t('Air') })),
            h('span', {}, h('b', { text: `${Math.round(temp0.trackC)} °C` }), h('small', { text: t('Track') })),
          ),
          edit ? h('button.ghost.small', { text: t('New forecast'), onclick: () => send({ reroll: true }) }) : null,
        ),
      );
    } else if (step === 'session') {
      // formats as the sims offer them (ACC: quick race, sprint and endurance weekends, hotlap)
      const FORMATS: [string, string, number, number, number, number][] = [
        ['quick', t('Quick race'), 0, 10, 5, 0],
        ['sprint', t('Sprint weekend'), 20, 15, 0, 30],
        ['endurance', t('Endurance'), 30, 20, 0, 60],
        ['hotlap', t('Hotlap'), 0, 30, 0, 0],
      ];
      const fmtNow =
        FORMATS.find(
          ([, , p, q, l, m]) =>
            (room.practiceMinutes ?? 0) === p && room.sessionMinutes === q && (m ? room.raceMinutes === m : !room.raceMinutes && room.raceLaps === l),
        )?.[0] ?? '';
      pane = h(
        'div.lb-col',
        {},
        field(
          t('Format'),
          chips(
            fmtNow,
            FORMATS.map(([k, label]) => [k, label] as [string, string]),
            (v) => {
              const f = FORMATS.find(([k]) => k === v);
              if (!f) return;
              const [, , p, q, l, m] = f;
              this.conn?.sendJson({ t: 'setPractice', minutes: p });
              this.conn?.sendJson({ t: 'setSession', minutes: q });
              this.conn?.sendJson({ t: 'setRaceMinutes', minutes: m });
              if (!m) this.conn?.sendJson({ t: 'setRaceLaps', laps: l });
            },
          ),
        ),
        field(
          t('Free practice'),
          chips(
            room.practiceMinutes ?? 0,
            PRACTICE_MINUTE_CHOICES.map((m) => [m, m === 0 ? t('No practice') : t('{m} min', { m })] as [number, string]),
            (v) => this.conn?.sendJson({ t: 'setPractice', minutes: Number(v) }),
          ),
        ),
        field(
          t('Qualifying'),
          chips(
            room.sessionMinutes,
            SESSION_MINUTES.map((m) => [m, t('{m} min', { m })] as [number, string]),
            (v) => this.conn?.sendJson({ t: 'setSession', minutes: Number(v) }),
          ),
        ),
        field(
          t('Race'),
          chips(
            raceKey,
            [...RACE_LAP_CHOICES.map((n) => `L${n}`), ...RACE_MINUTE_CHOICES.filter((m) => m > 0).map((m) => `T${m}`)].map(
              (k) => [k, raceLabel(k)] as [string, string],
            ),
            (v) => {
              const n = Number(v.slice(1));
              if (v[0] === 'T') this.conn?.sendJson({ t: 'setRaceMinutes', minutes: n });
              else {
                this.conn?.sendJson({ t: 'setRaceMinutes', minutes: 0 });
                this.conn?.sendJson({ t: 'setRaceLaps', laps: n });
              }
            },
          ),
        ),
        isLocalCode(room.code)
          ? null
          : field(
              t('Room'),
              toggle(
                room.isPublic,
                t('Public room'),
                t('Public: listed, anyone can join or watch'),
                edit ? (v) => this.conn?.sendJson({ t: 'setPublic', isPublic: v }) : null,
              ),
            ),
      );
    } else if (step === 'rules') {
      pane = h(
        'div.lb-rules',
        {},
        this.botLevelPicker(room, edit),
        h(
          'div.lb-toggles',
          {},
          ...ruleItems.map(([k, label, help]) => toggle(rules[k], label, help, edit ? (v) => this.conn?.sendJson({ t: 'setRules', rules: { [k]: v } }) : null)),
        ),
      );
    } else pane = carPane;

    const nav = h(
      'nav.lb-steps',
      {},
      ...steps.map(([k, label, sum], i) =>
        h(
          `button.lb-step${k === step ? '.on' : ''}${i < at ? '.done' : ''}`,
          { type: 'button', onclick: () => go(k) },
          h('span.lb-step-n', { text: String(i + 1).padStart(2, '0') }),
          h('span.lb-step-text', {}, h('b', { text: label }), h('small', { text: sum })),
        ),
      ),
    );
    const prev = steps[at - 1];
    const next = steps[at + 1];
    const foot = h(
      'div.lb-foot',
      {},
      prev ? h('button.ghost', { type: 'button', html: `${ICONS.left} ${t(prev[1])}`, onclick: () => go(prev[0]) }) : h('span'),
      next ? h('button.primary.lb-next', { type: 'button', html: `${t(next[1])} ${ICONS.right}`, onclick: () => go(next[0]) }) : h('span'),
    );
    return [nav, h(`div.lb-pane.lb-pane-${step}`, {}, pane), foot];
  }

  /**
   * Bot level, as the sims set their AI (Le Mans Ultimate's strength bands, ACC's AI strength): a named band to tap,
   * and a fine slider in per cent of the pace the car can do.
   */
  private botLevelPicker(room: RoomSnapshot, edit: boolean): HTMLElement {
    const lv = room.rules?.botLevel ?? DEFAULT_BOT_LEVEL;
    const set = (v: number) => this.conn?.sendJson({ t: 'setRules', rules: { botLevel: Math.round(Math.max(BOT_LEVEL_MIN, Math.min(BOT_LEVEL_MAX, v))) } });
    const value = h('b.bl-value', { text: `${lv}%` });
    const name = h('span.bl-name', { text: t(botLevelName(lv)) });
    const slider = h('input.bl-slider', {
      type: 'range',
      min: BOT_LEVEL_MIN,
      max: BOT_LEVEL_MAX,
      step: 1,
      value: lv,
      disabled: !edit,
      'aria-label': t('Bot level'),
      oninput: (e: Event) => {
        const v = Number((e.target as HTMLInputElement).value);
        value.textContent = `${v}%`;
        name.textContent = t(botLevelName(v));
      },
      onchange: (e: Event) => set(Number((e.target as HTMLInputElement).value)),
    });
    return h(
      'div.bot-level',
      {},
      h(
        'div.bl-head',
        {},
        h('div', {}, h('h4', { text: t('Bot level') }), h('small.muted', { text: t('How fast the AI drivers are: a share of what the car can do') })),
        h('div.bl-readout', {}, name, value),
      ),
      h(
        'div.bl-bands',
        {},
        ...BOT_LEVELS.map((b) =>
          h(
            `button.bl-band${botLevelName(lv) === b.name ? '.on' : ''}`,
            { type: 'button', disabled: !edit, onclick: () => set(b.pct) },
            h('b', { text: t(b.name) }),
            h('small', { text: `${b.pct}%` }),
          ),
        ),
      ),
      slider,
    );
  }

  /** The host's rules (switches for the host in the lobby, a summary for everyone else). */
  private rulesPanel(room: RoomSnapshot, edit: boolean): HTMLElement {
    const rules = room.rules ?? { contact: false, pitWindow: false, fuel: false, raceControl: false };
    const items: [RuleSwitch, string, string][] = [
      ['contact', t('Car contact'), t('Cars collide and take damage (off: ghost cars that pass through each other)')],
      ['pitWindow', t('Mandatory pit stop'), t('Race: one stop with a driver change inside the pit window, as in GT World Challenge Sprint')],
      ['fuel', t('Fuel and refuelling'), t('Engines burn fuel, you choose your fuel load, stops can refuel (endurance)')],
      ['raceControl', t('Race control'), t('Yellow flags, full-course yellow, the safety car, blue flags and drive-through penalties')],
    ];
    if (!edit) {
      const on = items.filter(([k]) => rules[k]).map(([, label]) => label);
      const lv = rules.botLevel ?? DEFAULT_BOT_LEVEL;
      return h('b', { text: `${t('Bots')}: ${t(botLevelName(lv))} ${lv}% · ${on.length ? on.join(' · ') : t('Ghost cars, no fuel, no race control')}` });
    }
    return h(
      'div.rules',
      {},
      ...items.map(([k, label, help]) =>
        h(
          'label.switch-row',
          { title: help },
          h('input', {
            type: 'checkbox',
            checked: rules[k],
            onchange: (e: Event) => this.conn?.sendJson({ t: 'setRules', rules: { [k]: (e.target as HTMLInputElement).checked } }),
          }),
          h('span', { text: label }),
          h('small.muted', { text: help }),
        ),
      ),
    );
  }

  /** Fuel load for the start (fuel rule): litres, the laps they last, and what the race needs. */
  private fuelRow(room: RoomSnapshot, trackM: number): HTMLElement {
    const cs = settings.carSetup;
    const perLap = (trackM / 1000) * FUEL.perKm;
    // a timed race: the laps that fit in its time at a GT3's pace (~43 m/s average), plus the one after the flag
    const timed = (room.raceMinutes ?? 0) > 0;
    const laps = timed ? Math.ceil((room.raceMinutes * 60) / (trackM / 43)) + 1 : room.raceLaps;
    const need = laps > 0 ? Math.min(FUEL.tankL, Math.ceil((laps + 1) * perLap)) : null;
    const out = h('output');
    const show = () =>
      (out.textContent = t('{l} l · ~{laps} laps · {kg} kg', {
        l: cs.fuelL,
        laps: (cs.fuelL / perLap).toFixed(1),
        kg: Math.round(cs.fuelL * FUEL.kgPerL),
      }));
    show();
    const slider = h('input', {
      type: 'range',
      min: 10,
      max: FUEL.tankL,
      step: 1,
      value: cs.fuelL,
      oninput: (e: Event) => {
        cs.fuelL = Number((e.target as HTMLInputElement).value);
        show();
        saveSettings(settings);
      },
    });
    const w = laps > 1 && room.rules?.pitWindow && !timed ? pitWindowLaps(laps) : null;
    const wt =
      timed && room.rules?.pitWindow
        ? t('Mandatory stop: into the pit lane between {a} and {b} min.', {
            a: Math.round(room.raceMinutes * PIT_WINDOW.timedOpenShare),
            b: Math.round(room.raceMinutes * PIT_WINDOW.timedCloseShare),
          })
        : '';
    return h(
      'div.prep-fuel',
      {},
      h('div.prep-row', {}, h('span', { text: t('Fuel') }), h('div.range', {}, slider, out)),
      h('p.prep-note', {
        text:
          (need !== null
            ? t('The race needs ~{need} l ({per} l a lap). Less is lighter and faster, but you will have to refuel.', { need, per: perLap.toFixed(1) })
            : t('About {per} l a lap. Less fuel is lighter and faster.', { per: perLap.toFixed(1) })) +
          (w ? ` ${t('Mandatory stop on laps {a}–{b}.', { a: w.open, b: w.close })}` : '') +
          (wt ? ` ${wt}` : ''),
      }),
      need !== null
        ? h('button.ghost.small', {
            text: t('Fuel for the whole race ({l} l)', { l: need }),
            onclick: () => {
              cs.fuelL = need;
              slider.value = String(need);
              show();
              saveSettings(settings);
            },
          })
        : null,
    );
  }

  private advOpen = false;

  /** The deeper setup: tyre pressures, ride height, anti-roll bars and dampers (front / rear). */
  private advancedSetup(airC: number): HTMLElement {
    const cs = settings.carSetup;
    const opt = COMPOUNDS[cs.tyre].optimumC;
    const setC = airC + 12;
    const ideal = idealColdPsi(opt, setC);
    const P = TYRE_PRESSURE;
    const hot = (cold: number) => (cold + P.atmPsi) * ((opt + 273.15) / (setC + 273.15)) - P.atmPsi;
    const slider = (value: number, min: number, max: number, step: number, fmt: (v: number) => string, on: (v: number) => void) => {
      const out = h('output', { text: fmt(value) });
      const inp = h('input', {
        type: 'range',
        min,
        max,
        step,
        value,
        oninput: (e: Event) => {
          const v = Number((e.target as HTMLInputElement).value);
          on(v);
          out.textContent = fmt(v);
          saveSettings(settings);
        },
      });
      return h('div.range', {}, inp, out);
    };
    const pair = (label: string, make: (axle: 0 | 1) => HTMLElement) =>
      h(
        'div.setup-pair',
        {},
        h('span', { text: label }),
        h('div', {}, h('small', { text: t('Front') }), make(0)),
        h('div', {}, h('small', { text: t('Rear') }), make(1)),
      );
    const clicks = (key: 'arb' | 'bump' | 'rebound', soft: string, stiff: string) => (axle: 0 | 1) =>
      slider(
        cs[key][axle],
        1,
        SETUP.clicks,
        1,
        (v) => `${v}${v === SETUP.baseline ? ` (${t('baseline')})` : v < SETUP.baseline ? ` · ${soft}` : ` · ${stiff}`}`,
        (v) => (cs[key][axle] = v),
      );
    const auto = cs.pressure === null;
    const rerender = () => this.renderBriefing();
    const body = h(
      'div.setup-adv',
      {},
      h(
        'label.switch-row',
        {},
        h('input', {
          type: 'checkbox',
          checked: auto,
          onchange: (e: Event) => {
            cs.pressure = (e.target as HTMLInputElement).checked ? null : [ideal, ideal];
            saveSettings(settings);
            rerender();
          },
        }),
        h('span', { text: t('Crew sets the tyre pressures ({p} psi cold → {hot} psi hot)', { p: ideal.toFixed(1), hot: P.targetPsi }) }),
      ),
      auto
        ? null
        : pair(t('Tyre pressure (cold)'), (axle) =>
            slider(
              (cs.pressure ?? [ideal, ideal])[axle],
              P.minColdPsi,
              P.maxColdPsi,
              0.1,
              (v) => t('{p} psi → ~{hot} hot', { p: v.toFixed(1), hot: hot(v).toFixed(1) }),
              (v) => {
                cs.pressure ??= [ideal, ideal];
                cs.pressure[axle] = v;
              },
            ),
          ),
      pair(t('Ride height'), (axle) =>
        slider(
          cs.ride[axle],
          -SETUP.rideMm,
          SETUP.rideMm,
          1,
          (v) => (v === 0 ? t('baseline') : `${v > 0 ? '+' : ''}${v} mm`),
          (v) => (cs.ride[axle] = v),
        ),
      ),
      pair(t('Anti-roll bar'), clicks('arb', t('soft'), t('stiff'))),
      pair(t('Dampers: bump'), clicks('bump', t('soft'), t('stiff'))),
      pair(t('Dampers: rebound'), clicks('rebound', t('soft'), t('stiff'))),
      h('p.prep-note', {
        text: t(
          'Hot target {p} psi: too low runs hot and soft, too high loses grip. Lower = more downforce but it bottoms over kerbs; rear higher than front moves grip to the front. A stiffer anti-roll bar takes grip from its axle (stiff front = understeer). Stiffer dampers react faster but skip over bumps.',
          { p: P.targetPsi },
        ),
      }),
      h('button.ghost.small', {
        text: t('Reset to baseline'),
        onclick: () => {
          Object.assign(cs, { pressure: null, ride: [0, 0], arb: [4, 4], bump: [4, 4], rebound: [4, 4] });
          saveSettings(settings);
          rerender();
        },
      }),
    );
    const d = h(
      'details.setup-details',
      { open: this.advOpen },
      h('summary', { text: t('Advanced setup: pressures, ride height, anti-roll bars, dampers') }),
      body,
    );
    d.addEventListener('toggle', () => (this.advOpen = (d as HTMLDetailsElement).open));
    return d;
  }

  private renderLobby(): void {
    const room = this.room;
    if (!room || !this.conn) return;
    if (this.screen === 'lobby') this.setBackdrop('straight', room.conditions.trackId); // follows the host's track choice
    const mine = this.myInfo();
    // waiting for the race in progress to end: the circuit's reel plays behind the lobby
    this.setWaitReel(this.screen === 'lobby' && mine?.waiting ? room.conditions.trackId : null);
    // the safety car is race control's, nobody's to drive
    const cars = (this.cars?.cars ?? []).filter((c) => c.role !== 'safety');
    const isHost = !!mine?.host;
    // the room shows everyone's starting tyres: tell it ours (saved from last time)
    if (mine && (room.phase === 'lobby' || room.phase === 'briefing') && mine.tyre !== settings.carSetup.tyre && this.tyreSentFor !== room.code) {
      this.tyreSentFor = room.code;
      this.conn.sendJson({ t: 'setTyre', tyre: settings.carSetup.tyre });
    }
    const connected = room.players.filter((p) => p.connected);
    const allReady = connected.length > 0 && connected.every((p) => p.carId && p.ready);

    const copy = () => {
      void navigator.clipboard?.writeText(room.code).then(
        () => toast(t('Room code copied')),
        () => toast(room.code),
      );
    };
    const players = h(
      'ul.players',
      {},
      ...room.players.map((p) =>
        h(
          `li${p.id === this.me ? '.me' : ''}${p.connected ? '' : '.offline'}`,
          {},
          h('span.nick', { text: p.nick }),
          p.host ? h('span.badge', { text: t('HOST') }) : null,
          p.bot ? h('span.badge.bot', { text: t('BOT') }) : null,
          h('img.tyre-badge', {
            src: uiAsset(`tyre_${p.tyre ?? 'medium'}.webp`),
            title: t('{name} tyres', { name: t(COMPOUNDS[p.tyre ?? 'medium'].name) }),
            alt: '',
          }),
          h('span.car', { text: p.carId ? (cars.find((c) => c.id === p.carId)?.name ?? p.carId) : p.waiting ? t('next race') : t('choosing…') }),
          h(`span.ready${p.ready ? '.on' : ''}`, { text: p.connected ? (p.ready ? t('READY') : '') : t('OFFLINE') }),
          p.bot && isHost && room.phase === 'lobby'
            ? h('button.remove-bot', { html: ICONS.close, title: t('Remove this bot'), onclick: () => this.conn?.sendJson({ t: 'removeBot', id: p.id }) })
            : null,
        ),
      ),
    );
    // the garage, in the lobby's car step: any car (several drivers may race the same one), its numbers against
    // the field, the others on each car named on it
    const others: Record<string, string[]> = {};
    for (const p of room.players) if (p.carId && p.id !== this.me) (others[p.carId] ??= []).push(p.nick);
    const carPicker = garagePicker(cars, {
      current: mine?.carId ?? null,
      kicker: t('Car'),
      title: mine?.carId ? t('Your car') : t('Pick a car'),
      cta: t('Select car'),
      others,
      state: this.garageState,
      disabled: room.phase !== 'lobby' && !mine?.waiting,
      onPick: (id) => {
        settings.garageCar = id;
        saveSettings(settings);
        this.conn?.sendJson({ t: 'selectCar', carId: id });
      },
    });
    const readyBtn = h(`button${mine?.ready ? '.on' : ''}`, {
      text: t('Ready'),
      disabled: !mine?.carId || room.phase !== 'lobby' || mine.waiting,
      onclick: () => this.conn?.sendJson({ t: 'ready', ready: !mine?.ready }),
    });
    const startBtn = isHost
      ? h('button.primary', {
          text: t('Start race'),
          disabled: !allReady || room.phase !== 'lobby',
          title: allReady ? '' : t('Everyone needs a car and must be ready'),
          onclick: () => this.conn?.sendJson({ t: 'start' }),
        })
      : h('div.muted.wait', { text: allReady ? t('Waiting for the host to start') : t('Waiting for everyone to be ready') });
    const banner = room.phase !== 'lobby' ? h('div.banner', { text: t('A race is in progress. You will join the next one.') }) : null;

    const el = h(
      'div.lobby',
      {},
      h(
        'aside.lobby-side',
        {},
        isHostedCode(room.code)
          ? h('div.room-code', {}, h('label', { text: t('HOSTED ON THIS DEVICE') }), h('div.code', { text: room.code }))
          : isLocalCode(room.code)
            ? h('div.room-code', {}, h('label', { text: t('Solo · offline') }))
            : h(
                'div.room-code',
                {},
                h('label', { text: t('ROOM CODE') }),
                h('div.code', { text: room.code }),
                h('button.ghost', { text: t('Copy'), onclick: copy }),
                h('button.ghost.invite', {
                  html: `${ICONS.link} ${t('Invite link')}`,
                  title: t('A link that opens the game with this room code filled in'),
                  onclick: () => {
                    const url = `${location.origin}${location.pathname}?join=${room.code}`;
                    void navigator.clipboard?.writeText(url).then(
                      () => toast(t('Invite link copied: send it to your friends')),
                      () => toast(url, 8000),
                    );
                  },
                }),
              ),
        h('h3', { text: t('Drivers {n}/{max}', { n: room.players.length, max: MAX_PLAYERS }) }),
        players,
        isHost && room.phase === 'lobby'
          ? h('button.ghost.add-bot', {
              text: t('+ Add bot'),
              disabled: room.players.length >= MAX_PLAYERS,
              title: t('An AI driver simulated on your computer (they race as ghosts too)'),
              onclick: () => this.conn?.sendJson({ t: 'addBot' }),
            })
          : null,
        this.conn && room.code !== LOCAL_CODE ? this.chat() : null,
        h('div.lobby-actions', {}, readyBtn, startBtn),
        h(
          'div.lobby-foot',
          {},
          h('button.ghost', { text: t('Settings'), onclick: () => this.openSettings() }),
          h('button.ghost', { text: t('Leave'), onclick: () => this.leave() }),
        ),
      ),
      h(
        'main.lobby-main.lb',
        {},
        banner,
        ...this.lobbySetup(room, isHost, h('div.lb-car', {}, carPicker), mine?.carId ? (cars.find((c) => c.id === mine.carId)?.name ?? null) : null),
      ),
    );
    // keep scroll position of the car list across re-renders
    const oldGrid = this.lobbyEl?.querySelector('.gr-list');
    const scroll = oldGrid ? oldGrid.scrollTop : 0;
    const typing = document.activeElement === this.chatBox?.input;
    this.setUi(el);
    this.lobbyEl = el;
    if (typing) this.chatBox?.input.focus();
    if (this.chatBox) this.chatBox.list.scrollTop = this.chatBox.list.scrollHeight;
    const ng = el.querySelector('.gr-list');
    if (ng && oldGrid) requestAnimationFrame(() => (ng.scrollTop = scroll));
  }

  private roomsTimer = 0;

  /** Public rooms, refreshed every 15 s while the menu is open (one small request each time). */
  private roomList(join: (code: string) => Promise<void>, watch: (code: string) => Promise<void>): HTMLElement {
    const list = h('div.room-list', {}, h('p.muted', { text: t('Looking for public sessions…') }));
    const phaseText = (r: RoomSummary) =>
      r.phase === 'lobby'
        ? t('In the lobby')
        : r.phase === 'briefing'
          ? t('Briefing')
          : r.kind === 'race'
            ? r.raceLaps > 0
              ? t('Race · {n} laps', { n: r.raceLaps })
              : t('Race · timed')
            : r.kind === 'practice'
              ? t('Free practice')
              : t('Qualifying · {m} min', { m: r.sessionMinutes });
    const refresh = async () => {
      const rooms = await listPublicRooms();
      if (this.screen !== 'menu') return;
      list.replaceChildren(
        ...(rooms.length
          ? rooms.map((r) =>
              h(
                'div.room-row',
                {},
                h('b', { text: t(this.trackIndex.find((x) => x.id === r.trackId)?.name ?? r.trackId) }),
                h('span', { text: phaseText(r) }),
                h('span.muted', { text: `${t('Host')}: ${r.host} · ${t('Drivers {n}/{max}', { n: r.drivers, max: r.maxPlayers })}` }),
                r.phase === 'lobby' && r.drivers < r.maxPlayers ? h('button.small', { text: t('Join'), onclick: () => void join(r.code) }) : null,
                h('button.ghost.small', { text: t('Watch'), onclick: () => void watch(r.code) }),
              ),
            )
          : [h('p.muted', { text: t('No public sessions right now. Create a room and make it public, or play solo.') })]),
      );
    };
    clearInterval(this.roomsTimer);
    void refresh();
    this.roomsTimer = window.setInterval(() => (this.screen === 'menu' ? void refresh() : clearInterval(this.roomsTimer)), 15_000);
    return h('div.menu-card.rooms', {}, h('h3', { text: t('Live sessions') }), list);
  }

  /** Waiting screen while watching a room between sessions. */
  private renderWatch(): void {
    const room = this.room;
    if (!room) return;
    this.screen = 'watch';
    this.setBackdrop('aerial', room.conditions.trackId);
    this.setWaitReel(room.conditions.trackId);
    const cars = this.cars?.cars ?? [];
    const track = this.trackIndex.find((x) => x.id === room.conditions.trackId);
    const phase: Record<string, string> = {
      lobby: t('In the lobby'),
      briefing: t('Briefing'),
      loading: t('Loading'),
      countdown: t('Starting'),
      racing: t('Session running'),
      results: t('Results'),
    };
    this.setUi(
      h(
        'div.lobby.watch',
        {},
        h(
          'aside.lobby-side',
          {},
          h('div.brief-head', {}, h('span.muted', { text: t('WATCHING') }), h('b', { text: room.code })),
          h('h2', { text: t(track?.name ?? 'Nürburgring GP') }),
          h('p.muted', { text: `${phase[room.phase] ?? room.phase} · ${t('Spectators: {n}', { n: room.spectators })}` }),
          h('p.muted', { text: t('The next qualifying or race starts here automatically. ←/→ change the car you follow.') }),
          h('h3', { text: t('Drivers') }),
          h(
            'ul.players',
            {},
            ...room.players.map((p) =>
              h(
                'li',
                {},
                h('span.nick', { text: p.nick }),
                p.bot ? h('span.badge.bot', { text: t('BOT') }) : null,
                h('span.car', { text: cars.find((c) => c.id === p.carId)?.name ?? '' }),
              ),
            ),
          ),
          h('button.ghost', { text: t('Leave'), onclick: () => this.showMenu() }),
        ),
      ),
    );
  }

  private briefTimer = 0;

  /**
   * Briefing (after the host starts): the final track, weather forecast, time and length for everyone, then each
   * driver sets up their car for them. The session loads when all are done or the timer runs out.
   */
  private renderBriefing(): void {
    const room = this.room;
    if (!room || !this.conn) return;
    this.screen = 'briefing';
    this.setWaitReel(null);
    const mine = this.myInfo();
    const cars = this.cars?.cars ?? [];
    if (mine && mine.tyre !== settings.carSetup.tyre) this.conn.sendJson({ t: 'setTyre', tyre: settings.carSetup.tyre });
    const track = this.trackIndex.find((x) => x.id === room.conditions.trackId);
    this.setBackdrop('aerial', room.conditions.trackId);
    const clock = h('b.brief-clock');
    const tickClock = () => {
      const left = Math.max(0, (room.briefingUntil ?? 0) - (this.conn?.serverNow() ?? 0));
      clock.textContent = `${Math.ceil(left / 1000)} s`;
    };
    tickClock();
    clearInterval(this.briefTimer);
    this.briefTimer = window.setInterval(() => {
      if (this.screen !== 'briefing') clearInterval(this.briefTimer);
      else tickClock();
    }, 250);
    const drivers = h(
      'ul.players',
      {},
      ...room.players
        .filter((p) => p.carId && (p.connected || p.bot) && !p.waiting)
        .map((p) =>
          h(
            `li${p.id === this.me ? '.me' : ''}`,
            {},
            h('span.nick', { text: p.nick }),
            p.bot ? h('span.badge.bot', { text: t('BOT') }) : null,
            h('img.tyre-badge', { src: uiAsset(`tyre_${p.tyre ?? 'medium'}.webp`), alt: '' }),
            h('span.car', { text: cars.find((c) => c.id === p.carId)?.name ?? '' }),
            h(`span.ready${p.briefed ? '.on' : ''}`, { text: p.briefed ? t('READY') : '…' }),
          ),
        ),
    );
    const done = !!mine?.briefed;
    const el = h(
      'div.lobby.briefing',
      {},
      h(
        'aside.lobby-side',
        {},
        h('div.brief-head', {}, h('span.muted', { text: t('BRIEFING') }), clock),
        h('h2', { text: t(track?.name ?? 'Nürburgring GP') }),
        h('p.muted', { text: t('The conditions are final. Set up your car for them; the session loads when everyone is ready.') }),
        h('h3', { text: t('Drivers') }),
        drivers,
        h(`button.primary${done ? '.on' : ''}`, { disabled: done, onclick: () => this.conn?.sendJson({ t: 'briefed' }) }, done ? t('Ready') : t('Ready to go')),
      ),
      h('main.lobby-main', {}, h('div.lobby-top', {}, this.prepPanel(room, false, true))),
    );
    this.setUi(el);
    this.lobbyEl = null;
  }

  private leave(): void {
    this.conn?.leave();
    this.showMenu();
  }

  /* -------------------------------------------------------------- loading --- */

  private async startLoading(race: RaceSetup, startAt: number | null): Promise<void> {
    if (!this.conn || !this.room || !this.cars) return;
    if (this.screen === 'loading' && this.pendingRace?.raceId === race.raceId) return;
    this.screen = 'loading';
    this.pendingRace = race;
    this.pendingStartAt = startAt;
    this.setWaitReel(null);
    this.setBackdrop('aerial', race.trackId);
    this.session?.dispose();
    const w0 = weatherAt(race.weather, 0);
    const temp0 = temperatures(race.weather, w0, this.trackIndex.find((tr) => tr.id === race.trackId)?.map);
    const slot = (race.slots[this.me] ?? 0) + 1;
    const bar = h('div.bar-fill');
    const label = h('div.load-label', { text: t('Preparing…') });
    // the loading steps (session.load names them), lit one by one
    const steps = [
      t('Loading track and cars'),
      t('Building the world'),
      t('Building the circuit physics'),
      t('Setting up sky and weather'),
      t('Placing the cars on the grid'),
      t('Bringing out the other drivers'),
      t('Drawing the racing line'),
      t('Preparing the TV intro'),
      t('Compiling shaders'),
    ];
    const ticks = steps.map(() => h('i'));
    let stepAt = 0;
    const setStep = (lbl: string) => {
      const k = steps.indexOf(lbl);
      if (k >= 0) stepAt = k;
      ticks.forEach((el, i) => (el.className = i < stepAt ? 'done' : i === stepAt ? 'on' : ''));
    };
    setStep(steps[0]);
    const tips = [
      t('Tip: the first lap from the grid is an out lap. Warm up your tyres.'),
      t('Tip: brake in a straight line, then turn in.'),
      t('Tip: cold tyres slide. Blue on the tyre gauge means not ready yet.'),
      t('Tip: all four wheels off the track and the lap does not count.'),
      t('Tip: follow another car closely to use its slipstream.'),
      t('Tip: Settings → Quality changes how the world looks.'),
    ].map((s) => {
      const x = s.replace(/^[^:]{2,12}:\s*/, '');
      return x.charAt(0).toUpperCase() + x.slice(1);
    });
    let tipAt = Math.floor(Math.random() * tips.length);
    const tipText = h('span', { text: tips[tipAt] });
    const tip = h('div.load-tip.in', {}, h('span.ld-tip-kicker', { text: t('Tip') }), tipText);
    const tipTimer = setInterval(() => {
      tipAt = (tipAt + 1) % tips.length;
      tipText.textContent = tips[tipAt];
      // restart the fade-in
      tip.classList.remove('in');
      void tip.offsetWidth;
      tip.classList.add('in');
    }, 4500);
    const weatherTxt = race.weather.change
      ? t('{weather} → {later} later', { weather: t(WEATHER_LABEL[race.weather.kind]), later: t(WEATHER_LABEL[race.weather.change.to]) })
      : t(WEATHER_LABEL[race.weather.kind]);
    // the loading screen, as the F1 games lay theirs out: the circuit full screen (the photo reel, no captions), a
    // "Loading" pill in the top left, the brand top right, and at the bottom left a tip over the circuit's name in
    // big letters and the layout | session under it, the circuit's outline bottom right, a hairline of progress
    const trackEntry = this.trackIndex.find((tr) => tr.id === race.trackId);
    const full = trackEntry ? (CIRCUIT_NAME[circuitOf(trackEntry)] ?? t(trackEntry.name)) : 'Nürburgring';
    // the place in big letters ("Circuit de Spa-Francorchamps" → SPA-FRANCORCHAMPS), the layout under it
    const circuit = full.replace(/^Circuit (de |of )?/i, '');
    const layoutName = trackEntry ? t(trackEntry.name) : '';
    const layout = !layoutName || layoutName === full ? t('Grand Prix') : layoutName.replace(/^Nürburgring\s*/, '') || layoutName;
    const sessionTxt =
      race.kind === 'race'
        ? race.raceMs
          ? t('Race · {min} min', { min: Math.round(race.raceMs / 60000) })
          : t('Race · {n} laps', { n: race.laps })
        : race.kind === 'practice'
          ? t('Free practice · {min} min', { min: Math.round(race.sessionMs / 60000) })
          : t('Qualifying · {min} min', { min: Math.round(race.sessionMs / 60000) });
    const outline = trackOutline(race.trackId, () => {
      const svg = trackOutline(race.trackId, () => {});
      if (svg) mapEl.innerHTML = svg;
    });
    const mapEl = h('div.ld-map', { html: outline ?? '' });
    const loadingEl = h(
      'div.loading.ld',
      {},
      h('div.ld-shade'),
      h(
        'div.ld-top',
        {},
        h('div.ld-pill', {}, h('span.ld-spin'), h('b', { text: t('Loading') }), label),
        h(
          'div.ld-brand',
          {},
          h('div.logo.small', {}, h('span', { text: 'GRID' }), h('b', { text: 'CORSA' })),
          h('span.ld-slashes', {}, h('i'), h('i'), h('i')),
        ),
      ),
      h(
        'div.ld-bottom',
        {},
        tip,
        h('i.ld-rule'),
        h('h1.ld-title', { text: circuit }),
        h('div.ld-sub', {}, h('b', { text: layout }), h('span', { text: sessionTxt })),
        h(
          'div.ld-facts',
          {},
          fact(t('Grid'), t('P{slot} of {n}', { slot, n: race.grid.length })),
          fact(t('Weather'), weatherTxt),
          fact(t('Time'), formatHour(w0.hour)),
          fact(t('Track'), w0.wetness > 0.3 ? t('Wet') : w0.wetness > 0.05 ? t('Damp') : t('Dry')),
          fact(t('Air / track'), `${Math.round(temp0.airC)} / ${Math.round(temp0.trackC)} °C`),
        ),
      ),
      mapEl,
      h('div.ld-bar', {}, bar),
    );
    // the TV intro plays while the world loads: the circuit, your car, the grid (no captions: the screen says it)
    const myCar = this.cars.cars.find((c) => c.id === this.room?.players.find((p) => p.id === this.me)?.carId);
    const reel = cinematicReel(
      trackReel(trackEntry?.map, '', myCar ? { url: heroUrl(myCar), name: myCar.name } : null, '').map((s) => ({ ...s, kicker: undefined, title: undefined })),
      { loop: true, shotMs: 4600 },
    );
    loadingEl.prepend(reel.el);
    loadingEl.classList.add('with-reel');
    this.setUi(loadingEl);
    const session = new RaceSession(
      this.gfx,
      this.conn,
      race,
      this.room,
      this.me,
      this.cars,
      {
        onCountdownText: (text, sub) => this.setCountdown(text, sub),
        onPauseToggle: (open) => this.setPause(open),
        onResults: (m) => this.showResults(m),
        onFatal: (msg) => this.showMenu(msg),
        audio: () => this.audio,
      },
      this.spectating,
    );
    this.session = session;
    try {
      await session.load((l, t, lbl) => {
        bar.style.transform = `scaleX(${t ? l / t : 0})`;
        label.textContent = l < t ? `${lbl} · ${Math.round((l / Math.max(1, t)) * 100)} %` : lbl;
        setStep(lbl);
      });
    } catch (e) {
      clearInterval(tipTimer);
      reel.dispose();
      console.error(e);
      session.dispose();
      this.session = null;
      this.fatal(t('Could not load the race: {msg}', { msg: (e as Error).message }));
      return;
    }
    clearInterval(tipTimer);
    if (this.session !== session) return; // superseded
    if (this.pendingStartAt !== null) session.setStartAt(this.pendingStartAt);
    this.screen = 'race';
    this.setBackdrop(null);
    this.countdownEl = h(
      'div.countdown',
      {},
      h('div.cd-big'),
      h('div.cd-sub'),
      h('div.cd-info', { text: `P${slot} · ${weatherTxt} · ${formatHour(w0.hour)}` }),
    );
    this.setUi(h('div.race-ui', {}, session.cinematicElement, session.hudElement, this.countdownEl));
    // the loading screen stays on top as a curtain until the first frames are on screen (the first ones upload the
    // last textures: an empty grey sky before), then fades out
    label.textContent = t('Ready');
    setStep('');
    ticks.forEach((el) => (el.className = 'done'));
    loadingEl.classList.add('curtain');
    this.ui.append(loadingEl);
    session.start();
    let frames = 0;
    const lift = () => {
      if (++frames < 4) return void requestAnimationFrame(lift);
      loadingEl.classList.add('out');
      setTimeout(() => {
        reel.dispose();
        loadingEl.remove();
      }, 700);
    };
    requestAnimationFrame(lift);
  }

  private setCountdown(text: string, sub: string): void {
    if (!this.countdownEl) return;
    const [big, s, info] = Array.from(this.countdownEl.children) as HTMLElement[];
    big.textContent = text === 'GO' ? t(text) : text;
    big.className = `cd-big ${text === 'GO' ? 'go' : ''}`;
    s.textContent = sub;
    info.style.display = text && text !== 'GO' ? 'block' : sub ? 'block' : 'none';
    this.countdownEl.classList.toggle('show', !!text || !!sub);
  }

  /* ---------------------------------------------------------------- pause --- */

  private setPause(open: boolean): void {
    this.overlay?.remove();
    this.overlay = null;
    if (!open) return;
    const close = () => this.session?.togglePause(false);
    const wait = this.session?.towWaitMs() ?? 0;
    this.overlay = h(
      'div.modal.pause',
      {},
      h(
        'div.modal-card.pause-card',
        {},
        h('h2', { text: t('Paused') }),
        h('p.muted', { text: t('The race keeps running.') }),
        h('button.primary', { text: t('Resume'), onclick: close }),
        h('button', {
          text: t('Reset to track (+5 s penalty)'),
          onclick: () => {
            close();
            this.session?.requestReset();
          },
        }),
        this.session?.canGoToPits
          ? h('button', {
              text: wait > 0 ? t('Back to the pits (tow: {s} s)', { s: Math.round(wait / 1000) }) : t('Back to the pits'),
              onclick: () => {
                close();
                this.session?.requestPits();
              },
            })
          : null,
        h('button', { text: t('Settings'), onclick: () => this.openSettings() }),
        h('button.danger', { text: t('Leave race'), onclick: () => this.leave() }),
      ),
    );
    document.body.append(this.overlay);
  }

  private openSettings(): void {
    const lang = getLang();
    const panel = settingsPanel(
      () => panel.remove(),
      () => {
        if (getLang() !== lang) {
          // new language: redraw the screen behind and the panel itself (race texts follow on their own)
          panel.remove();
          if (this.screen === 'menu') this.showMenu();
          else if (this.screen === 'lobby') this.renderLobby();
          this.openSettings();
          return;
        }
        this.session?.applySettings();
        if (!this.session) this.gfx.applyQuality();
        this.audio?.setLevels(settings.audio);
      },
    );
    document.body.append(panel);
  }

  /* -------------------------------------------------------------- results --- */

  private resultsTimer = 0;

  private showResults(m: Extract<ServerMsg, { t: 'results' }>): void {
    this.setPause(false);
    // the solo career (offline sessions): what this one gave, read before the session goes
    let gain: CareerGain | null = null;
    const stats = this.session?.careerStats();
    if (stats && this.conn && isLocalCode(this.conn.code) && !this.spectating) {
      const mine = m.rows.find((r) => r.id === this.me);
      const ok = mine && (m.kind === 'race' ? !mine.dnf && mine.totalMs !== null : mine.bestLapMs !== null);
      gain = addSession({
        kind: m.kind === 'race' ? 'race' : m.kind === 'practice' ? 'practice' : 'qualifying',
        ...stats,
        position: ok && mine ? mine.position : 0,
        field: m.rows.length,
        start: (this.session?.race.grid.indexOf(this.me) ?? -1) + 1,
        difficulty: (this.session?.race.rules?.botLevel ?? DEFAULT_BOT_LEVEL) / 93,
      });
    }
    // the profile's history (every session, solo or online) and the people raced against (to add them as friends)
    if (!this.spectating) {
      const mine = m.rows.find((r) => r.id === this.me);
      const trackId = this.session?.race.trackId ?? this.pendingRace?.trackId ?? '';
      if (mine && trackId) {
        addHistory({
          at: Date.now(),
          kind: m.kind === 'race' ? 'race' : m.kind === 'practice' ? 'practice' : 'qualifying',
          trackId,
          carId: mine.carId,
          position: m.kind === 'race' && (mine.dnf || mine.totalMs === null) ? 0 : mine.position,
          field: m.rows.length,
          bestLapMs: mine.bestLapMs,
          online: !!this.conn && !isLocalCode(this.conn.code),
        });
        const humans = (this.room?.players ?? []).filter((p) => !p.bot && p.id !== this.me);
        if (humans.length)
          addRecentPlayers(
            humans.map((p) => ({ nick: p.nick, country: p.country ?? null })),
            trackId,
          );
      }
    }
    this.session?.dispose();
    this.session = null;
    this.screen = 'results';
    this.setBackdrop('pole', this.pendingRace?.trackId);
    const cars = this.cars?.cars ?? [];
    const race = m.kind === 'race';
    const total = (r: (typeof m.rows)[number]) => (r.totalMs === null ? null : r.totalMs + r.penaltyMs);
    const classified = (r: (typeof m.rows)[number]) => (race ? !r.dnf && r.totalMs !== null : r.bestLapMs !== null);
    const sec = (ms: number) => `+${(ms / 1000).toFixed(3)}`;
    const rows = m.rows.map((r) =>
      h(
        `tr${r.id === this.me ? '.me' : ''}`,
        {},
        h('td.pos', { text: classified(r) ? String(r.position) : '—' }),
        h('td', { text: r.nick }),
        h('td.muted', { text: cars.find((c) => c.id === r.carId)?.name ?? '' }),
        race
          ? h('td.mono', { text: r.dnf || total(r) === null ? t('DNF') : fmtTime(total(r) as number) })
          : h(`td.mono${m.fastestLap?.id === r.id ? '.fastest' : ''}`, { text: r.bestLapMs === null ? t('no time') : fmtTime(r.bestLapMs) }),
        h('td.mono.muted', { text: !classified(r) || !r.gapMs ? '' : sec(r.gapMs) }),
        race ? h(`td.mono${m.fastestLap?.id === r.id ? '.fastest' : ''}`, { text: r.bestLapMs === null ? '' : fmtTime(r.bestLapMs) }) : null,
        h('td.muted', { text: `${r.validLaps}${r.dnf && !race ? ` · ${t('DNF')}` : ''}` }),
        h('td.mono.muted', { text: r.penaltyMs > 0 ? `+${(r.penaltyMs / 1000).toFixed(1)} s` : '' }),
      ),
    );
    const heads = race
      ? [t('Pos'), t('Driver'), t('Car'), t('Race time'), t('Gap'), t('Best lap'), t('Laps'), t('Penalties')]
      : [t('Pos'), t('Driver'), t('Car'), t('Best lap'), t('Gap'), t('Timed laps'), t('Penalties')];
    // the weekend's record (Results & Stats): each session's positions, the grid from qualifying
    for (const r of m.rows) {
      const p = this.room?.players.find((x) => x.id === r.id);
      const w = this.weekend.get(r.id) ?? { nick: r.nick, num: p?.num ?? null, country: p?.country ?? null };
      const pos = classified(r) ? r.position : undefined;
      if (m.kind === 'practice') w.practice = pos;
      else if (m.kind === 'race') {
        w.grid ??= w.qualify;
        w.race = r.dnf ? t('DNF') : pos ? String(pos) : '–';
      } else {
        w.qualify = pos;
        w.qualifyMs = r.bestLapMs;
      }
      this.weekend.set(r.id, w);
    }
    const weekendStats = this.weekendTable(race ? 'race' : m.kind === 'practice' ? 'practice' : 'qualify');
    // after qualifying: the race loads by itself, gridded in this order
    const next = m.raceAt !== null ? h('p.race-next') : null;
    // a championship round (offline, on the round's circuit): scored, the table, the next round
    let champBlock: HTMLElement | null = null;
    let champNext: HTMLElement | null = null;
    const champ = loadChampionship();
    const champTrack = this.room?.conditions.trackId;
    const myNick = this.room?.players.find((p) => p.id === this.me)?.nick ?? settings.nickname;
    if (
      race &&
      champ &&
      this.conn &&
      isLocalCode(this.conn.code) &&
      champTrack &&
      (champ.rounds[champ.done] === champTrack || champ.lastScored === `${this.conn.code}-${m.raceId}`)
    ) {
      const fastest = m.fastestLap ? (m.rows.find((r) => r.id === m.fastestLap?.id)?.nick ?? null) : null;
      scoreRace(
        champ,
        `${this.conn.code}-${m.raceId}`,
        m.rows.map((r) => ({ nick: r.nick, carId: r.carId, classified: classified(r) })),
        fastest,
      );
      const over = champ.done >= champ.rounds.length;
      saveChampionship(over ? null : champ);
      const table = standings(champ);
      champBlock = h(
        'div.champ-results',
        {},
        h('h3', {
          text: over ? t('Championship final standings') : t('Championship after round {n} of {m}', { n: champ.done, m: champ.rounds.length }),
        }),
        h(
          'ol.champ-table',
          {},
          ...table
            .slice(0, 12)
            .map((d, i) =>
              h(
                `li${d.nick === myNick ? '.me' : ''}`,
                {},
                h('span', { text: `${i + 1}. ${d.nick}` }),
                h('small', { text: d.results.map((p) => (p ? `P${p}` : '–')).join(' ') }),
                h('b', { text: String(d.points) }),
              ),
            ),
        ),
        over ? h('p.champ-winner', { text: t('{nick} is the champion!', { nick: table[0]?.nick ?? '' }) }) : null,
      );
      const nextTrack = champ.rounds[champ.done];
      if (!over && nextTrack)
        champNext = h('button.primary', {
          text: t('Next round: {track}', { track: t(this.trackIndex.find((x) => x.id === nextTrack)?.name ?? nextTrack) }),
          onclick: () => {
            this.conn?.leave();
            this.teardownConnection();
            void this.startChampionshipRound(champ, myNick);
          },
        });
    }
    clearInterval(this.resultsTimer);
    if (next && m.raceAt !== null) {
      const at = m.raceAt;
      const tick = () => {
        const left = Math.max(0, Math.ceil((at - (this.conn?.serverNow() ?? 0)) / 1000));
        next.textContent =
          m.kind === 'practice' ? t('Qualifying starts in {s} s', { s: left }) : t('The race starts in {s} s · grid in qualifying order', { s: left });
      };
      tick();
      this.resultsTimer = window.setInterval(() => (this.screen === 'results' ? tick() : clearInterval(this.resultsTimer)), 250);
    }
    this.setUi(
      h(
        'div.results',
        {},
        h(
          'div.results-card',
          {},
          h('h2', { text: race ? t('Race results') : m.kind === 'practice' ? t('Free practice results') : t('Qualifying results') }),
          h(
            'div.podium',
            {},
            ...m.rows
              .filter(classified)
              .slice(0, 3)
              .map((r, i) => {
                const car = cars.find((c) => c.id === r.carId);
                return h(
                  `div.podium-step.p${i + 1}`,
                  {},
                  car
                    ? h('img', { src: heroUrl(car), alt: '', draggable: 'false', onerror: (e: Event) => ((e.target as HTMLImageElement).src = car.thumbnail) })
                    : null,
                  h('b', { text: `P${i + 1}` }),
                  h('span', { text: r.nick }),
                  h('em', { text: race ? (i === 0 ? fmtTime(total(r) as number) : sec(r.gapMs ?? 0)) : fmtTime(r.bestLapMs) }),
                );
              }),
          ),
          h('p.muted', {
            text: race
              ? t('Race time includes penalties: track limits after 3 warnings (0.5–3 s), reset (5 s), shortcut (5 s and more).')
              : t('Ranked by best lap. Penalties are added to the lap: track limits after 3 warnings (0.5–3 s), reset (5 s), shortcut (5 s and more).'),
          }),
          h('table', {}, h('thead', {}, h('tr', {}, ...heads.map((x) => h('th', { text: x })))), h('tbody', {}, ...rows)),
          m.fastestLap
            ? h('p.fastest-note', {
                text: t('Fastest lap: {nick} · {time}', { nick: m.rows.find((r) => r.id === m.fastestLap?.id)?.nick ?? '', time: fmtTime(m.fastestLap.ms) }),
              })
            : null,
          gain ? this.careerBlock(gain) : null,
          weekendStats,
          champBlock,
          next ?? champNext ?? h('button.primary', { text: t('Back to lobby'), onclick: () => this.showLobby() }),
        ),
      ),
    );
  }

  /** What a session gave the career (ui/careerBlock.ts). */
  private careerBlock(g: CareerGain): HTMLElement {
    return careerBlock(g);
  }

  /**
   * Results & Stats (iRacing's): the weekend in one table, driver by driver, sorted by the session just run: the car
   * number, the driver with the flag and country, practice and qualifying places (with the lap), the grid, the race.
   */
  private weekendTable(by: 'practice' | 'qualify' | 'race'): HTMLElement | null {
    const rows = [...this.weekend.entries()];
    const sessions = [
      rows.some(([, w]) => w.practice !== undefined),
      rows.some(([, w]) => w.qualify !== undefined),
      rows.some(([, w]) => w.race !== undefined),
    ];
    if (sessions.filter(Boolean).length < 2) return null;
    const key = (w: (typeof rows)[number][1]) => (by === 'race' ? Number(w.race) || 999 : by === 'qualify' ? (w.qualify ?? 999) : (w.practice ?? 999));
    rows.sort((a, b) => key(a[1]) - key(b[1]));
    return h(
      'div.weekend-stats',
      {},
      h('h3', { text: t('Results & stats') }),
      h(
        'table',
        {},
        h('thead', {}, h('tr', {}, ...[t('#'), t('Driver'), t('Practice'), t('Qualify'), t('G'), t('Race')].map((x) => h('th', { text: x })))),
        h(
          'tbody',
          {},
          ...rows.map(([id, w]) =>
            h(
              `tr${id === this.me ? '.me' : ''}`,
              {},
              h('td.mono', { text: w.num ? `#${w.num}` : '' }),
              h('td', {}, flagImg(w.country, 16), w.nick, w.country ? h('small.cc', { text: ` ${w.country}` }) : null),
              h('td.mono', { text: w.practice ? `P${w.practice}` : '---' }),
              h('td.mono', {}, w.qualify ? `P${w.qualify}` : '---', w.qualifyMs ? h('small', { text: `  ${fmtTime(w.qualifyMs)}` }) : null),
              h('td.mono', { text: w.grid ? String(w.grid) : '' }),
              h('td.mono', { text: w.race ?? '' }),
            ),
          ),
        ),
      ),
    );
  }

  /** The championship: carry on, start a new one (rounds, race length, how many AI drivers), or abandon it. */
  private championshipMenu(readNick: () => string | null): void {
    const cur = loadChampionship();
    const close = () => modal.remove();
    const tracks = this.trackIndex;
    // one round a circuit, on its main layout (a layout is not another circuit)
    const picks = new Set(circuitsOf(tracks).map(([, ls]) => ls[0].id));
    let laps = 5;
    let bots = 9;
    const list = h(
      'div.champ-tracks',
      {},
      ...circuitsOf(tracks).map(([key, ls]) => {
        const tr = ls[0];
        const cb = h('input', { type: 'checkbox', checked: picks.has(tr.id) });
        cb.addEventListener('change', () => (cb.checked ? picks.add(tr.id) : picks.delete(tr.id)));
        return h(
          'label.champ-track',
          {},
          cb,
          h('span', { text: t(CIRCUIT_NAME[key] ?? tr.name) }),
          h('small', { text: `${(tr.length / 1000).toFixed(2)} km` }),
        );
      }),
    );
    const chipRow = (vals: number[], get: () => number, set: (v: number) => void, label: (v: number) => string) => {
      const row = h('div.lb-chips.champ-chips');
      const draw = () =>
        row.replaceChildren(
          ...vals.map((v) =>
            h(`button.lb-chip${get() === v ? '.on' : ''}`, {
              type: 'button',
              text: label(v),
              onclick: () => {
                set(v);
                draw();
              },
            }),
          ),
        );
      draw();
      return row;
    };
    const start = async () => {
      const nick = readNick();
      if (!nick || !picks.size) return;
      const c = newChampionship(
        circuitsOf(tracks)
          .map(([, ls]) => ls[0].id)
          .filter((id) => picks.has(id)),
        laps,
        10,
        bots,
      );
      saveChampionship(c);
      close();
      await this.startChampionshipRound(c, nick);
    };
    const table = cur
      ? h(
          'ol.champ-table',
          {},
          ...standings(cur)
            .slice(0, 10)
            .map((d) => h('li', {}, h('span', { text: d.nick }), h('b', { text: `${d.points}` }))),
        )
      : null;
    const card = h(
      'div.auth-card.champ-card',
      {},
      h(
        'header.auth-head',
        {},
        h('div', {}, h('span.auth-kicker', { text: t('OFFLINE') }), h('h2', { text: t('Championship') })),
        h('button.auth-close', { type: 'button', html: ICONS.close, title: t('Close'), onclick: close }),
      ),
      cur
        ? h(
            'div',
            {},
            h('p.auth-lead', {
              text: t('Round {n} of {m}: {track}.', {
                n: cur.done + 1,
                m: cur.rounds.length,
                track: t(tracks.find((x) => x.id === cur.rounds[cur.done])?.name ?? ''),
              }),
            }),
            table,
            h('button.primary.auth-submit', {
              type: 'button',
              text: t('Continue'),
              onclick: async () => {
                const nick = readNick();
                if (!nick) return;
                close();
                await this.startChampionshipRound(cur, nick);
              },
            }),
            h('button.ghost', {
              type: 'button',
              text: t('Abandon and start a new one'),
              onclick: () => {
                saveChampionship(null);
                close();
                this.championshipMenu(readNick);
              },
            }),
          )
        : h(
            'div',
            {},
            h('p.auth-lead', {
              text: t(
                'Qualifying and a race on each circuit, against the same AI drivers. Points for the top ten: 25, 18, 15, 12, 10, 8, 6, 4, 2, 1, and one for the fastest lap.',
              ),
            }),
            h('span.champ-label', { text: t('Rounds') }),
            list,
            h('span.champ-label', { text: t('Race length') }),
            chipRow(
              [3, 5, 10, 15],
              () => laps,
              (v) => (laps = v),
              (v) => t('{n} laps', { n: v }),
            ),
            h('span.champ-label', { text: t('AI drivers') }),
            chipRow(
              [5, 9, 11],
              () => bots,
              (v) => (bots = v),
              (v) => String(v),
            ),
            h('button.primary.auth-submit', { type: 'button', text: t('Start the championship'), onclick: () => void start() }),
          ),
    );
    const modal: HTMLElement = h('div.modal.auth-modal', { onclick: (e: Event) => e.target === modal && close() }, card);
    document.body.append(modal);
  }

  /** A championship round: an offline room on the round's circuit, qualifying and the race set, the AI drivers in. */
  private async startChampionshipRound(c: Championship, nick: string): Promise<void> {
    const trackId = c.rounds[c.done];
    if (!trackId) return;
    // the car for this round first, as for every session
    const list = (this.cars?.cars ?? []).filter((x) => x.role !== 'safety');
    if (list.length) {
      const id = await garageModal(
        list,
        settings.garageCar && list.some((x) => x.id === settings.garageCar) ? settings.garageCar : null,
        t('Race with this car'),
      );
      if (!id) return;
      settings.garageCar = id;
      saveSettings(settings);
    }
    await this.join(await createLocalRoom(), nick);
    const send = (m: Parameters<Connection['sendJson']>[0]) => this.conn?.sendJson(m);
    send({ t: 'setConditions', trackId });
    send({ t: 'setPractice', minutes: 0 });
    send({ t: 'setSession', minutes: c.qualiMinutes });
    send({ t: 'setRaceMinutes', minutes: 0 });
    send({ t: 'setRaceLaps', laps: c.raceLaps });
    for (let i = 0; i < c.bots; i++) send({ t: 'addBot' });
  }

  /* ---------------------------------------------------------------- misc --- */

  private setUi(el: HTMLElement): void {
    clear(this.ui);
    this.ui.append(el);
  }

  private showContextLost(): void {
    if (document.querySelector('.context-lost')) return;
    const el = h(
      'div.modal.context-lost',
      {},
      h(
        'div.modal-card',
        {},
        h('h2', { text: t('Graphics reset') }),
        h('p', { text: t('The graphics driver reset the WebGL context. Trying to recover…') }),
        h('button', { text: t('Reload page'), onclick: () => location.reload() }),
      ),
    );
    document.body.append(el);
  }

  private fatal(msg: string): void {
    this.setUi(
      h(
        'div.fatal',
        {},
        h('h2', { text: t('Something went wrong') }),
        h('p', { text: msg }),
        h('button.primary', { text: t('Back to menu'), onclick: () => this.showMenu() }),
      ),
    );
  }

  get name(): string {
    return GAME_NAME;
  }
}

function fact(k: string, v: string): HTMLElement {
  return h('div.fact', {}, h('label', { text: k }), h('span', { text: v }));
}

/** What each compound is for, from the same numbers the physics uses (lobby, before choosing). */
function tyreGuide(): HTMLElement {
  const NOTE: Record<CompoundId, string> = {
    soft: 'Fastest over one lap and warms up quickly, but wears about twice as fast as the Medium.',
    medium: 'The all-rounder: good grip that lasts a long run.',
    hard: 'Lasts the longest, but has the least grip and needs more time to warm up.',
    wet: 'For a wet track: the grooves clear the water. On a drying track it overheats and wears fast.',
  };
  const ids: CompoundId[] = ['soft', 'medium', 'hard', 'wet'];
  const maxLife = Math.max(...ids.map((i) => 1 / COMPOUNDS[i].wear));
  const maxWarm = Math.max(...ids.map((i) => 1 / COMPOUNDS[i].heatCap));
  const bar = (label: string, v: number) =>
    h('div.tg-bar', {}, h('span', { text: label }), h('i', {}, h('b', { style: `width:${Math.round(Math.max(0.06, Math.min(1, v)) * 100)}%` })));
  return h(
    'details.tyre-guide',
    { open: true },
    h('summary', { text: t('Which tyre?') }),
    h(
      'div.tg-grid',
      {},
      ...ids.map((id) => {
        const c = COMPOUNDS[id];
        return h(
          'div.tg-card',
          { style: `--tc:${c.colour}` },
          h('img', { src: uiAsset(`tyre_${id}.webp`), alt: '' }),
          h('b', { text: t(c.name) }),
          bar(t('Dry grip'), (c.grip - 0.8) / 0.25),
          bar(t('Wet grip'), c.wetGrip / 0.8),
          bar(t('Life'), 1 / c.wear / maxLife),
          bar(t('Warm-up'), 1 / c.heatCap / maxWarm),
          h('p', { text: t(NOTE[id]) }),
        );
      }),
    ),
    h('p.tg-foot', {
      text: t('Rain or a drying track can change the best choice during the session: you can change tyres in the pit box (pit lane next to the start).'),
    }),
  );
}
