#!/usr/bin/env node
/**
 * Frame cost on a weak PC, in a real session: a room with bots, measured on the grid (every car in view) and then in
 * the race's opening seconds (throttle held). The CPU is slowed by --cpu (Chrome's own throttling: 1 = this PC), the
 * display's limit is off, and the GPU's time comes from timer queries where the browser has them. Per phase: fps,
 * the frame's CPU time (median and 95 %), its parts, GPU ms, draw calls, triangles; and what is drawn the most.
 *
 *   [CHROME=/path/to/chrome] node tools/e2e/bench.mjs [--track spa] [--bots 7] [--cpu 6] [--quality low] [--soft]
 *       [--size 1366x768] [--url http://127.0.0.1:5173] [--weather clear] [--profile] [--shot name] [--secs 8] [--auto]
 *       (--soft: no GPU at all, every pixel drawn by the CPU; --profile: the busiest functions; --auto: the game's own tuning on, as players have it)
 */
import { chromium } from 'playwright';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const args = process.argv.slice(2);
const opt = (k, d) => (args.includes(`--${k}`) ? args[args.indexOf(`--${k}`) + 1] : d);
const CPU = Number(opt('cpu', '6'));
const SECS = Number(opt('secs', '8'));
const [W, H] = opt('size', '1366x768').split('x').map(Number);
const out = path.join(path.dirname(fileURLToPath(import.meta.url)), 'out');
const gl = args.includes('--soft')
  ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist']
  : ['--use-angle=gl', '--enable-gpu', '--ignore-gpu-blocklist'];
const browser = await chromium.launch({
  executablePath: process.env.CHROME || undefined,
  args: [...gl, '--disable-gpu-vsync', '--disable-frame-rate-limit', '--enable-privileged-webgl-extension', '--enable-webgl-developer-extensions'],
});
const page = await browser.newPage({ viewport: { width: W, height: H } });
const errors = [];
page.on('pageerror', (e) => errors.push(String(e)));
await page.addInitScript(
  ([q, auto]) => {
    localStorage.setItem('apexghost.noAudio', '1');
    localStorage.setItem('apexghost.settings.v1', JSON.stringify({ nickname: 'Bench', quality: q, qualityAuto: false, dynamicResolution: auto }));
    // every frame callback timed, and the GPU work it submits
    const raf = window.requestAnimationFrame.bind(window);
    const B = (window.__bench = { on: false, cpu: [], at: [], gpu: [], parts: {}, draws: [], tris: [], steps: [], pending: [] });
    window.requestAnimationFrame = (f) =>
      raf((t) => {
        const gfx = window.__apex?.gfx;
        if (!B.on || !gfx) return f(t);
        const gl = gfx.renderer.getContext();
        B.ext ??= gl.getExtension('EXT_disjoint_timer_query_webgl2') ?? 0;
        const query = B.ext ? gl.createQuery() : null;
        if (query) gl.beginQuery(B.ext.TIME_ELAPSED_EXT, query);
        const t0 = performance.now();
        f(t);
        B.cpu.push(performance.now() - t0);
        B.at.push(t0);
        if (query) {
          gl.endQuery(B.ext.TIME_ELAPSED_EXT);
          B.pending.push(query);
          while (B.pending.length && gl.getQueryParameter(B.pending[0], gl.QUERY_RESULT_AVAILABLE))
            B.gpu.push(gl.getQueryParameter(B.pending.shift(), gl.QUERY_RESULT) / 1e6);
        }
        for (const [k, v] of Object.entries(window.__timings ?? {})) (B.parts[k] ??= []).push(v);
        B.draws.push(gfx.renderer.info.render.calls);
        B.tris.push(gfx.renderer.info.render.triangles);
        B.steps.push(window.__apex.session.stepCount);
      });
  },
  [opt('quality', 'low'), args.includes('--auto')],
);
await page.goto(opt('url', 'http://127.0.0.1:5173'));
await page.waitForSelector('.menu', { timeout: 60_000 });
await page.click('button:has-text("Create room")');
await page.click('.garage-modal .gr-cta', { timeout: 8000 }).catch(() => {});
await page.waitForSelector('.lb-steps', { timeout: 30_000 });
await page.waitForTimeout(1200);
const send = (m) => page.evaluate((x) => window.__app.conn.sendJson(x), m);
await send({ t: 'setConditions', trackId: opt('track', 'spa') });
await send({ t: 'setConditions', weather: opt('weather', 'clear') });
await send({ t: 'setConditions', time: 'afternoon' });
await page.click('.lb-step >> nth=4');
await page.dblclick('.gr-row >> nth=0');
for (let i = 0; i < Number(opt('bots', '7')); i++) {
  await page.click('button.add-bot');
  await page.waitForTimeout(200);
}
await page.click('.lobby-actions button:has-text("Ready")');
await page.waitForTimeout(400);
const t0 = Date.now();
await page.click('button:has-text("Start race")');
await page.click('button:has-text("Ready to go")', { timeout: 20_000 }).catch(() => {});
await page.waitForSelector('.race-ui', { timeout: 240_000 });
const loadS = (Date.now() - t0) / 1000;
await page.waitForFunction(() => window.__apex?.session?.startAt, null, { timeout: 120_000 });
await page.keyboard.press('Enter'); // skip the cinematic
await page.waitForTimeout(1500);
const cdp = await page.context().newCDPSession(page);
await cdp.send('Emulation.setCPUThrottlingRate', { rate: CPU });

const stat = (a, q) => (a.length ? [...a].sort((x, y) => x - y)[Math.min(a.length - 1, Math.floor(a.length * q))] : NaN);
const f1 = (v) => (Number.isNaN(v) ? '-' : v.toFixed(1));
async function phase(name, secs) {
  await page.evaluate(() => Object.assign(window.__bench, { on: true, cpu: [], at: [], gpu: [], parts: {}, draws: [], tris: [], steps: [] }));
  await page.waitForTimeout(secs * 1000);
  const b = await page.evaluate(() => {
    const { cpu, at, gpu, parts, draws, tris, steps } = window.__bench;
    window.__bench.on = false;
    return { cpu, at, gpu, parts, draws, tris, steps };
  });
  const gaps = b.at.slice(1).map((t, i) => t - b.at[i]);
  const g = await page.evaluate(() => ({ strain: window.__apex.gfx.strain, res: window.__apex.gfx.dynamicScale }));
  console.log(
    `${name}${g.strain ? ` (tuned down ${g.strain}/3)` : ''}${g.res < 1 ? ` (resolution ${Math.round(g.res * 100)} %)` : ''}: ${((b.at.length - 1) / ((b.at[b.at.length - 1] - b.at[0]) / 1000)).toFixed(0)} fps (1 % low ${(1000 / stat(gaps, 0.99)).toFixed(0)}), frame CPU ${f1(stat(b.cpu, 0.5))} ms (95 %: ${f1(stat(b.cpu, 0.95))}), GPU ${f1(stat(b.gpu, 0.5))} ms, ` +
      `${stat(b.draws, 0.5)} draws, ${(stat(b.tris, 0.5) / 1000).toFixed(0)}k triangles; ` +
      Object.entries(b.parts)
        .map(([k, v]) => `${k} ${f1(stat(v, 0.5))}`)
        .join(', ') +
      `; ${f1(b.parts.physics.reduce((x, y) => x + y, 0) / Math.max(1, b.steps[b.steps.length - 1] - b.steps[0]))} ms a physics step`,
  );
}
const census = () =>
  page.evaluate(() => {
    const { scene, gfx, THREE } = window.__apex;
    const cam = gfx.camera;
    const fr = new THREE.Frustum().setFromProjectionMatrix(new THREE.Matrix4().multiplyMatrices(cam.projectionMatrix, cam.matrixWorldInverse));
    const by = {};
    const walk = (o, key) => {
      if (!o.visible) return;
      const own = o.name && /^(car_|track|cartoon|trees|fence|stand|pit|crew|sky|buildings|brake)/i.test(o.name) ? o.name : null;
      const k = own ? (own.startsWith('car_') ? (o === window.__apex.session.myVisual?.object ? 'my car' : 'other cars') : own) : key;
      if ((o.isMesh || o.isPoints || o.isLine) && o.layers.test(cam.layers) && (!o.frustumCulled || fr.intersectsObject(o))) {
        const g = o.geometry;
        const n = ((g.index ? g.index.count : (g.attributes.position?.count ?? 0)) / 3) * (o.isInstancedMesh ? o.count : 1);
        const e = (by[k] ??= { draws: 0, tris: 0 });
        e.draws += Array.isArray(o.material) ? o.material.length : 1;
        e.tris += n;
      }
      for (const c of o.children) walk(c, k);
    };
    walk(scene, 'rest');
    return Object.entries(by).sort((a, b) => b[1].draws - a[1].draws);
  });

console.log(
  `${opt('track', 'spa')}, ${opt('bots', '7')} bots, ${W}x${H}, ${opt('quality', 'low')}, CPU ÷${CPU}${args.includes('--soft') ? ', no GPU' : ''}; loaded in ${loadS.toFixed(0)} s`,
);
await phase('grid', 5);
for (const [k, v] of (await census()).slice(0, 14)) console.log(`   ${k}: ${v.draws} draws, ${(v.tris / 1000).toFixed(1)}k`);
if (opt('shot', '')) await page.screenshot({ path: path.join(out, `bench-${opt('shot', '')}.png`), timeout: 120_000 });
await page.waitForFunction(() => window.__apex.session.conn.serverNow() > window.__apex.session.startAt + 500, null, { timeout: 60_000 });
await page.keyboard.down('ArrowUp');
if (args.includes('--profile')) {
  await cdp.send('Profiler.enable');
  await cdp.send('Profiler.start');
}
await phase('race', SECS);
if (args.includes('--profile')) {
  const { profile } = await cdp.send('Profiler.stop');
  const self = new Map();
  const dt = profile.timeDeltas;
  const byId = new Map(profile.nodes.map((n) => [n.id, n]));
  let total = 0;
  profile.samples.forEach((id, i) => {
    const n = byId.get(id).callFrame;
    if (n.functionName === '(idle)') return;
    const k = `${n.functionName || '(anonymous)'} ${n.url.split('/').pop().split('?')[0]}:${n.lineNumber + 1}`;
    self.set(k, (self.get(k) ?? 0) + dt[i]);
    total += dt[i];
  });
  const top = (m, n) => [...m].sort((a, b) => b[1] - a[1]).slice(0, n);
  for (const [k, v] of top(self, 22)) console.log(`   ${((v / total) * 100).toFixed(1)} %  ${k}`);
  // with everything they call, each function once per sample
  const parent = new Map();
  for (const n of profile.nodes) for (const c of n.children ?? []) parent.set(c, n.id);
  const incl = new Map();
  profile.samples.forEach((id, i) => {
    const seen = new Set();
    for (let n = id; n !== undefined; n = parent.get(n)) {
      const c = byId.get(n).callFrame;
      const k = `${c.functionName} ${c.url.split('/').pop().split('?')[0]}:${c.lineNumber + 1}`;
      if (c.functionName && !seen.has(k)) incl.set(k, (incl.get(k) ?? 0) + dt[i]);
      seen.add(k);
    }
  });
  console.log('   with what they call:');
  for (const [k, v] of top(incl, 60)) console.log(`   ${((v / total) * 100).toFixed(1)} %  ${k}`);
}
if (opt('shot', '')) await page.screenshot({ path: path.join(out, `bench-${opt('shot', '')}-race.png`), timeout: 120_000 });
if (errors.length) console.log('errors', errors.slice(0, 5));
await browser.close();
