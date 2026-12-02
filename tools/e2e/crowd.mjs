#!/usr/bin/env node
/**
 * Several players reach the website at the same moment (the case that used to fail with three or more): each in
 * its own browser context (own storage, own account), all opening the page together, signing in, joining one room
 * and loading the same race. Every step is timed per player and the bytes each one downloaded are counted, so a
 * stall (a page that never shows the menu, a join that times out, a load past the server's 45 s) shows up as a
 * number, not a feeling.
 *
 *   node tools/e2e/crowd.mjs [--url http://127.0.0.1:4173/play/] [--server http://127.0.0.1:8799] [--players 4]
 *     [--track nurburgring_gp_2022] [--throttle-mbps 0]
 *
 * Needs a local game server (`wrangler dev` in apps/server, `--var OPEN_ONLINE:1` not required: each player
 * registers an account there) and the website built against it (VITE_SERVER_URL) and served statically.
 * Never point --server at the live server: it registers throwaway accounts.
 * --throttle-mbps limits each player's download (Chrome DevTools network emulation), like a home connection.
 */
import { chromium } from 'playwright';
import { mkdirSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.join(here, 'out');
mkdirSync(out, { recursive: true });
const args = process.argv.slice(2);
const opt = (k, d) => (args.includes(`--${k}`) ? args[args.indexOf(`--${k}`) + 1] : d);
const URL = opt('url', 'http://127.0.0.1:4173/play/');
const SERVER = opt('server', 'http://127.0.0.1:8799');
const N = Number(opt('players', '4'));
const TRACK = opt('track', '');
const MBPS = Number(opt('throttle-mbps', '0'));
if (/workers\.dev|gridcorsa/.test(SERVER)) throw new Error('crowd.mjs registers accounts: use a local server');

const t0 = Date.now();
const secs = () => ((Date.now() - t0) / 1000).toFixed(1);
const browser = await chromium.launch({
  executablePath: process.env.CHROME || undefined,
  args: ['--use-angle=gl', '--enable-gpu', '--ignore-gpu-blocklist', '--autoplay-policy=no-user-gesture-required'],
});

const run = Date.now().toString(36).slice(-4);
const players = await Promise.all(
  Array.from({ length: N }, async (_, i) => {
    const nick = `Crowd${run}${i}`;
    const res = await fetch(`${SERVER}/api/account/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ nick, password: `crowd-${run}-${i}-pass` }),
    });
    if (!res.ok) throw new Error(`register ${nick}: ${res.status} ${await res.text()}`);
    const acc = await res.json();
    const ctx = await browser.newContext({ viewport: { width: 800, height: 450 } });
    const page = await ctx.newPage();
    const p = { i, nick, page, bytes: 0, errors: [], times: {} };
    page.on('pageerror', (e) => p.errors.push(String(e)));
    page.on('console', (m) => m.type() === 'error' && p.errors.push(m.text()));
    page.on('response', async (r) => {
      const len = Number(r.headers()['content-length'] ?? 0);
      if (len) p.bytes += len;
    });
    if (MBPS > 0) {
      const cdp = await ctx.newCDPSession(page);
      await cdp.send('Network.emulateNetworkConditions', {
        offline: false,
        latency: 30,
        downloadThroughput: (MBPS * 1e6) / 8,
        uploadThroughput: (Math.max(1, MBPS / 4) * 1e6) / 8,
      });
    }
    await page.addInitScript(
      ({ nick, acc }) => {
        localStorage.setItem('apexghost.noAudio', '1');
        localStorage.setItem('apexghost.account', JSON.stringify(acc));
        localStorage.setItem('apexghost.settings.v1', JSON.stringify({ nickname: nick, quality: 'low', qualityAuto: false, language: 'en', camera: 'chase' }));
        window.sessionStorage.setItem('apexghost.intro', '1');
      },
      { nick, acc },
    );
    return p;
  }),
);
console.log(`▶ ${N} players → ${URL}${MBPS ? ` (${MBPS} Mbit/s each)` : ''}`);

const step = async (name, fn, timeout) =>
  Promise.all(
    players.map(async (p) => {
      const s = Date.now();
      try {
        await Promise.race([fn(p), new Promise((_, rej) => setTimeout(() => rej(new Error('timeout')), timeout))]);
        p.times[name] = (Date.now() - s) / 1000;
      } catch (e) {
        p.times[name] = `FAIL (${String(e.message ?? e)
          .split('\n')[0]
          .slice(0, 80)})`;
        p.failed = true;
      }
    }),
  ).then(() =>
    console.log(
      `  ${secs()} s  ${name}: ${players.map((p) => `${p.nick.slice(-1)} ${typeof p.times[name] === 'number' ? p.times[name].toFixed(1) + ' s' : p.times[name]}`).join(' · ')}`,
    ),
  );

// 1. everyone opens the website at the same moment
await step('menu shown', (p) => p.page.goto(URL).then(() => p.page.waitForSelector('.menu', { timeout: 120_000 })), 125_000);
// 2. the first creates a room, the others join it together
const host = players[0];
await step(
  'host in lobby',
  async (p) => {
    if (p !== host) return;
    await p.page.click('button:has-text("Create room")');
    await p.page.click('.garage-modal .gr-cta', { timeout: 8000 }).catch(() => {});
    await p.page.waitForSelector('.lb-steps', { timeout: 30_000 });
  },
  40_000,
);
const code = await host.page.evaluate(() => window.__app?.conn?.code);
console.log(`  room ${code}`);
if (TRACK) await host.page.evaluate((id) => window.__app.conn.sendJson({ t: 'setConditions', trackId: id }), TRACK);
await step(
  'guests in lobby',
  async (p) => {
    if (p === host) return;
    // the menu's "Join friends" tile opens the online tab with the code field
    await p.page.click('.mm-tile:has-text("Join friends")', { timeout: 5000 }).catch(() => {});
    await p.page.fill('.mm-join input.code-input', code);
    await p.page.click('.mm-join button:has-text("Join")');
    await p.page.click('.garage-modal .gr-cta', { timeout: 8000 }).catch(() => {});
    await p.page.waitForSelector('.lb-steps', { timeout: 30_000 });
  },
  40_000,
);
const inRoom = await host.page.evaluate(() => window.__app?.room?.players.length ?? -1);
console.log(`  the host's room lists ${inRoom} players`);
// 3. a car each, ready, start, briefing done
await step(
  'ready',
  async (p) => {
    await p.page.evaluate((i) => {
      const a = window.__app;
      const cars = a.cars.cars.filter((c) => c.role !== 'safety');
      if (!a.room.players.find((x) => x.id === a.me)?.carId) a.conn.sendJson({ t: 'selectCar', carId: cars[i % cars.length].id });
    }, p.i);
    await p.page.waitForTimeout(600);
    await p.page.evaluate(() => window.__app.conn.sendJson({ t: 'ready', ready: true }));
  },
  10_000,
);
await host.page.waitForTimeout(1000);
await host.page.evaluate(() => window.__app.conn.sendJson({ t: 'start' }));
await step('briefing', (p) => p.page.click('button:has-text("Ready to go")', { timeout: 30_000 }), 35_000);
// 4. the race loads for everyone (the server waits 45 s at most for the slowest)
await step('race loaded', (p) => p.page.waitForSelector('.race-ui', { timeout: 240_000 }), 245_000);
await host.page.waitForTimeout(3000);
await Promise.all(players.map((p) => p.page.screenshot({ path: path.join(out, `crowd-${p.i}.png`) }).catch(() => {})));
const phase = await host.page.evaluate(() => window.__app?.room?.phase);
console.log(`  room phase now: ${phase}`);
for (const p of players) {
  console.log(
    `  ${p.nick}: ${(p.bytes / 1e6).toFixed(1)} MB downloaded${p.errors.length ? `, ${p.errors.length} errors: ${p.errors.slice(0, 3).join(' | ').slice(0, 300)}` : ''}`,
  );
}
await browser.close();
const failed = players.filter((p) => p.failed);
console.log(failed.length ? `✘ ${failed.length} of ${N} players failed` : `✔ all ${N} players in the race`);
process.exit(failed.length ? 1 : 0);
