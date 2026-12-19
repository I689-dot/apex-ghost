#!/usr/bin/env node
/**
 * "Back to the pits" from the pause menu: drives a little on a circuit, uses it, and checks the car stands in its own
 * box with the service menu open, then that it can drive off again.
 *
 *   [CHROME=/path/to/chrome] node tools/e2e/pits.mjs [--track spa] [--url http://127.0.0.1:5173]
 */
import { chromium } from 'playwright';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const args = process.argv.slice(2);
const opt = (k, d) => (args.includes(`--${k}`) ? args[args.indexOf(`--${k}`) + 1] : d);
const out = path.join(path.dirname(fileURLToPath(import.meta.url)), 'out');
const browser = await chromium.launch({ executablePath: process.env.CHROME || undefined, args: ['--use-angle=gl', '--enable-gpu', '--ignore-gpu-blocklist'] });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
const errors = [];
page.on('pageerror', (e) => errors.push(String(e)));
await page.addInitScript(() => localStorage.setItem('apexghost.settings.v1', JSON.stringify({ nickname: 'Pits', quality: 'low', qualityAuto: false })));
await page.goto(opt('url', 'http://127.0.0.1:5173'));
await page.waitForSelector('.menu', { timeout: 30_000 });
await page.click('button:has-text("Create room")');
await page.click('.garage-modal .gr-cta', { timeout: 8000 }).catch(() => {});
await page.waitForSelector('.lb-steps', { timeout: 30_000 });
await page.waitForTimeout(1500);
await page.evaluate((id) => window.__app.conn.sendJson({ t: 'setConditions', trackId: id }), opt('track', 'spa'));
await page.waitForTimeout(400);
// the car, then ready and start (as tour.mjs)
await page.click('.lb-step >> nth=4');
await page.dblclick('.gr-row >> nth=0');
await page.waitForTimeout(600);
await page.click('.lobby-actions button:has-text("Ready")');
await page.waitForTimeout(400);
await page.click('button:has-text("Start race")');
await page.click('button:has-text("Ready to go")', { timeout: 20_000 }).catch(() => {});
await page.waitForSelector('.race-ui', { timeout: 240_000 });
await page.waitForFunction(() => window.__apex?.session?.canGoToPits, null, { timeout: 120_000 });
const state = () =>
  page.evaluate(() => {
    const s = window.__apex.session;
    const p = s.vehicle.body.translation();
    const [a, b] = s.pit.boxes()[s.pit.boxOf(s.race.slots[s.me] ?? 0)];
    const q = s.pit.lane.points[Math.round((a + b) / 2)];
    return {
      kind: s.race.kind,
      // what the server says, not only this page
      server: s.standings?.find((x) => x.id === s.me)?.inPit,
      inLane: s.pit.inLane,
      hold: s.pitHold,
      menu: !!s.pitMenu,
      kmh: s.vehicle.telemetry.speed * 3.6,
      toBox: Math.hypot(p.x - q[0], p.z - q[2]),
      y: p.y - q[1],
    };
  });
await page.keyboard.down('ArrowUp');
await page.waitForTimeout(5000);
await page.keyboard.up('ArrowUp');
const before = await state();
await page.evaluate(() => window.__apex.session.togglePause(true));
await page.screenshot({ path: path.join(out, 'pits-pause.png') });
await page.click('button:has-text("Back to the pits")');
await page.waitForFunction(() => window.__apex.session.pitMenu, null, { timeout: 15_000 });
await page.waitForTimeout(1500);
const box = await state();
await page.screenshot({ path: path.join(out, 'pits-box.png') });
await page.click('button:has-text("Leave the box")');
await page.keyboard.down('ArrowUp');
await page.waitForTimeout(4000);
await page.keyboard.up('ArrowUp');
const after = await state();
console.log(JSON.stringify({ before, box, after, errors }, null, 1));
const ok = before.toBox > 60 && box.inLane && box.server && box.menu && box.toBox < 12 && !after.hold && after.kmh > 15 && !errors.length;
console.log(ok ? 'PASS' : 'FAIL');
await browser.close();
process.exit(ok ? 0 : 1);
