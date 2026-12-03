/**
 * The website's cartoon circuits (apps/client/src/game/cartoonPlan.ts) planned in Node, with their shape files: for every layout (or
 * --track <id>) how long the plan takes, its triangles and props, and its collision written as an .apxc file in
 * tools/sim/out, so the bots can be checked on exactly what the browser builds:
 *
 *   pnpm tsx tools/sim/cartoon.ts [--track zandvoort]
 *   pnpm tsx tools/sim/ailap.ts --track zandvoort --collision tools/sim/out/cartoon_zandvoort.apxc
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import type { TrackData } from '../../packages/shared/src/index.ts';
import { planCartoon } from '../../apps/client/src/game/cartoonPlan.ts';
import { decodeCartoonData, type CartoonDataFile } from '../../apps/client/src/game/cartoonData.ts';
import { loadTrack, trackArg } from './trackfile.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.join(here, 'out');
mkdirSync(out, { recursive: true });
const pub = path.resolve(here, '../../apps/client/public/assets');
const only = trackArg(process.argv);
const ids = only ? [only] : (JSON.parse(readFileSync(path.join(pub, 'tracks.json'), 'utf8')).tracks as { id: string }[]).map((t) => t.id);

for (const id of ids) {
  const { track } = loadTrack(id) as { track: TrackData };
  // its shape file (tools/asset-pipeline/cartoon_extract.ts), as the browser loads it
  const shapeFile = path.join(pub, 'cartoon', `${id}.json`);
  const shape = existsSync(shapeFile) ? decodeCartoonData(track, JSON.parse(readFileSync(shapeFile, 'utf8')) as CartoonDataFile) : null;
  const t0 = performance.now();
  const plan = planCartoon(track, shape);
  const ms = performance.now() - t0;
  const tris = Object.entries(plan.layers)
    .map(([k, m]) => `${k} ${(m.indices.length / 3 / 1000).toFixed(1)}k`)
    .join(', ');
  const surfaces = track.collision.surfaces;
  const parts = plan.collision.map((c) => {
    let si = surfaces.indexOf(c.surface);
    if (si < 0) si = surfaces.indexOf(c.surface === 'curb' ? 'asphalt' : 'grass');
    return { si, c };
  });
  const bytes = 12 + parts.reduce((s, p) => s + 12 + p.c.positions.byteLength + p.c.indices.byteLength, 0);
  const buf = Buffer.alloc(bytes);
  buf.write('APXC', 0, 'ascii');
  buf.writeUInt32LE(1, 4);
  buf.writeUInt32LE(parts.length, 8);
  let o = 12;
  for (const { si, c } of parts) {
    buf.writeUInt32LE(si, o);
    buf.writeUInt32LE(c.positions.length / 3, o + 4);
    buf.writeUInt32LE(c.indices.length, o + 8);
    o += 12;
    Buffer.from(c.positions.buffer, c.positions.byteOffset, c.positions.byteLength).copy(buf, o);
    o += c.positions.byteLength;
    Buffer.from(c.indices.buffer, c.indices.byteOffset, c.indices.byteLength).copy(buf, o);
    o += c.indices.byteLength;
  }
  const file = path.join(out, `cartoon_${id}.apxc`);
  writeFileSync(file, buf);
  const colTris = plan.collision.map((c) => `${c.surface} ${(c.indices.length / 3 / 1000).toFixed(1)}k`).join(', ');
  console.log(`${id}: planned in ${ms.toFixed(0)} ms (${shape ? "with its map's shape" : 'from the layout alone'})`);
  console.log(`  render: ${tris}`);
  console.log(`  collision: ${colTris} → ${path.relative(process.cwd(), file)}`);
  console.log(
    `  props: ${plan.trees.length / 6} trees, ${plan.tyres.length / 3} tyre stacks, ${plan.boards.length / 5} boards, ${plan.lamps.length / 4} lamps, ${plan.stands.length} stands, ${plan.mountains.length / 5} mountains, ${plan.balloons.length / 5} balloons, gantry ${plan.gantry ? 'yes' : 'no'}`,
  );
}
