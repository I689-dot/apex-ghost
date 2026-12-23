# Decisions

Every non-obvious choice made while building **APEX GHOST**, with the reason. Newest information wins: if something here disagrees with the code, the code is right and this file should be fixed.

## Name and style

- **Name:** APEX GHOST. It is about the apex, and every opponent is a ghost car.
- **Look:** dark charcoal UI, one signal-red accent (`#ff2d3d`) plus yellow for the room code and gear, and condensed italic display type (Barlow Condensed, loaded from Google Fonts). It reads like motorsport timing graphics and stays out of the way in the cockpit.

## Assets

### Which map

The `3D MODELS/MAP` folder holds **three** versions of the Nürburgring, not two:

| Version | Triangles | Textures | Notes |
|---|---|---|---|
| `Nürburgring_Circuit` | 13.9k | none | One untextured STL-style shell. Not usable. |
| `Nürburgring_GP_2016_layout` | 310k | 44 (512–1024 px) | Generic material names (`Object6921Mtl`), so there is no reliable way to tell road from grass from wall. |
| `Nürburgring_GP_2022_layout` | 1.83M | 103 (mostly 256 px tiling) | **Chosen.** Semantic materials (`asph_new`, `curb_b`, `sand`, `gravel_ext`, `grass`, `tyrewall`, `grail_tess`…), painted lines with the real grid boxes, the Mercedes-Arena layout, start lights, pit building and trackside detail. |

The 2022 version's triangle count is mostly trees (878k triangles). The pipeline keeps every tree within 140 m of the racing line and 45% of trees out to 420 m. That leaves 171k tree triangles. Tiling textures are small, so the whole map is 18 MB on disk.

**Scale.** The USD files use Sketchfab wrapper transforms with a 0.5143 root scale. The pipeline ignores that and derives the scale itself: it traces the centreline and scales it to the official 5,148 m GP lap. The result, 1.99 m per source unit, puts the painted grid boxes exactly 8.0 m apart, which matches the FIA standard and confirms it.

### Start/finish line and grid

The map has no empties or named grid markers; the Sketchfab export dropped them. The grid is painted geometry instead. The pipeline:

- finds the transverse bars (~2 m) in the `lines_003` mesh;
- takes the 12 nearest the start line, pole first;
- places each car's origin (mid-wheelbase) 2.7 m behind its bar, facing the race direction.

The chequered line (the `lines_003` component with ~300 vertices) is **gate 0**, the start/finish line used for lap timing. The grid sits between that line and the start-light gantry, as at the real track. Lap 1 from the grid is an untimed out lap (see "Session format"), so the grid position never decides the result.

### Checkpoints and centreline

Generated, because the map has none.

- **Centreline:** edge-following on a rasterised road mask (0.25 units per pixel). The painted white edge lines, curbs and every wall/barrier mesh act as boundaries, so wide asphalt run-off areas don't pull the line off the racing surface and it can't cut an apex through a tyre wall. It is smoothed and resampled every 5 m.
  - The trace starts on the middle of the grid, not at the chequered strip: that strip only covers the pit-wall side of the straight, and starting there sent the line down the narrow corridor next to the pit wall for the first 300 m (bots hit the pit wall at the start, resets and the minimap were off).
  - It closes when it crosses the start again and traces 1,200 more steps; the converged second pass replaces the first steps.
  - **Re-centring:** the smoothing straightened the Veedol chicane and some hairpins, putting the line on the grass (bots and the track-limit check went wrong there), and widths from the trace bled from one side to the other. Every 5 m point is now re-centred on the asphalt, lightly re-smoothed, and its widths are measured directly along its normal. The lap is 5,202 m along this line.
  - **Walls:** where a barrier is the track edge (the pit-entry wall at the apex of the last corner, the pit wall along the straight), the usable width stops 1.2 m short of it. Structures that "wall" both sides at once (gantries, bridges) are ignored.
- **Gates:** 149, one every 35 m, each as wide as the road plus 14 m of run-off. Dense gates mean a reset puts you back close to where you left the track.
- **Sectors:** 3, split at gates 50 and 99.
- `debug_track.png` and `debug_grid.png` in `tools/asset-pipeline/out/map` show the result. The in-game editor (F2, dev builds only) overlays the centreline, gates, grid and surface types, lets you nudge them, and exports `track.json`.

### Surfaces and collision

Surfaces come from material names:

| Surface | Materials |
|---|---|
| asphalt | asph*, travert runoff, green/red painted concrete, pit lane |
| curb | curb* |
| grass | grass*, astroturf, grasscrete |
| gravel | gravel* |
| sand | sand* |
| wall | tyre walls, guard rails (`grail_tess`, `galvanized`), concrete walls, fences |

Painted lines and decals are left out: they sit on top of the asphalt, so wheel rays hit the road beneath.

The 18 km background terrain is **render-only**. Its coarse triangles would poke through the road if they were collidable, and barriers keep cars on the modelled surfaces anyway.

Collision is a separate, simplified set of meshes:

- walls go from 382k to 125k triangles; grass and sand are lightly simplified; road and curbs are kept at full detail because the wheels ride on them;
- each surface becomes its own Rapier trimesh collider;
- total 307k triangles, gzipped by the pipeline to 3.2 MB.

The file is called `collision.apxc`, not `.gz`, because some hosts and Vite add `Content-Encoding` for `.gz` files. The client sniffs the gzip magic bytes and inflates only when needed.

### Cars

- **19 unique cars after de-duplication.** `2020_McLaren_720S_GT3(1)` is byte-identical to `2020_McLaren_720S_GT3`, so it is skipped.
- **18 cars are playable.** `Ferrari_296_GT3__www.vecarz` is **excluded**: the source is an exploded display model, with its wheels detached and lying beside the car and the front bodywork missing. It can't be fixed by conversion. It is listed in `cars.config.json` (`"exclude"`) and can be re-enabled if a better source appears.
- **Conventions.** Every car is converted to the same frame: metres, +Y up, +Z forward, +X towards the driver's left, with the origin at mid-wheelbase on the ground.
- **Scale.** Each car is scaled to its real length (`cars.config.json → pipeline.realLengthM`). The source files disagree by up to ×100, and real lengths are reliable. Tyre-diameter scaling is only the fallback.
- **Front and back** are worked out from three cues: corner labels in the USD hierarchy (`WHEEL_LF`, `Tire_RR`, `DISC_LR`…), front/rear part names, and the rear wing being the highest point. Every car's thumbnail was checked visually.

### Wheel separation

The pipeline separates the wheels in this order:

1. **By name.** Parts named like tyres (`tyre`, `tire`, but not `rim`, `disc` or `hub`) are clustered per corner.
2. **By geometry.** Failing that, it looks for ring-shaped parts low in each corner (similar width and height, thin across).
3. **Mirroring.** A missing wheel is copied from the other side of the axle.

Everything inside each wheel's cylinder moves into `wheel_XX_spin`: tyre, rim and disc. Calipers go into a static `wheel_XX_caliper`. The hub node `wheel_XX` sits at the wheel centre, steers about +Y and spins about +X.

**Fallback:** if a wheel can't be cut cleanly, a generic tyre and rim sized to the car replace it. The baked tyre faces inside that wheel's cylinder are deleted from the body.

**Cars that needed the fallback: `lamborghini_huracan_gt3_evo` (rear wheels only).** This model has no textures and no part names.

The physics uses **symmetric** axles (averaged left/right): the source models are a few millimetres lopsided, and that made one car pull by 0.8°.

### Cockpit camera

- **With a steering wheel** (found by name and kept in the cabin, 13 of 18 cars): the initial eye is 0.5 m behind the wheel along its axis and 0.06 m above. The wheel's PCA normal is used as the column axis when it's plausible; otherwise a 22° column tilt is assumed. The wheel is a separate node and turns with steering (×11 ratio).
- **Otherwise, the driver's seat** (`seat`, `sparco`, `recaro`, `bucket`; 1 car): eyes 0.8 m above the cushion, a little ahead of the seat back.
- **Last resort:** a roof heuristic (4 cars).
- **Ray-cast refinement** (all cars). Candidate eye positions around the initial guess are scored with ray casts against the cabin, with glass excluded:
  - inside closed geometry: rejected;
  - open view through the windshield: rewarded;
  - dashboard visible just below and roof just above: rewarded;
  - distance from the guess: penalised;
  - with a steering wheel, the eye must stay 0.3–0.75 m behind it.
- **Per-car nudge:** `cars.config.json → pipeline.cockpitOffset`. Used once, for the BMW M3 Touring, whose interior shares one atlas material with its windows.
- **Opaque glass.** Some sources ship opaque windows. Window materials, and objects named like windows, become 22% alpha blended glass. A "glass" material covering more than 15% of a car's faces is a catch-all atlas and stays opaque.
- A cockpit-view render from the computed eye (`out/cars/<id>_cockpit.png`) verifies every car.
- **No interior** (none of the 18 cars after conversion; the code path exists): a minimal dashboard and steering wheel are generated in front of the camera.

### Optimisation budgets

| | LOD0 (your car, close remote cars) | LOD1 (≥30 m) | LOD2 (≥130 m) |
|---|---|---|---|
| Triangles | ~100k (see note) | ~70k (the cabin in outline) | ~18k (no cabin) |
| Textures | ≤1024 px colour, ≤512 px data | ≤512 px | ≤256 px |

- **LOD1 and LOD2, second version (October 2026).** The first ones (28k / 7k, simplification error up to 4–6 %) rounded the bodywork off, and other cars switched to them from 18 m: the cars a few lengths ahead in a race looked like toys. They are now rebuilt from each car's most detailed published model (`cockpit.glb`), for all 27 cars including those whose sources are not in the repo: `node tools/asset-pipeline/optimize.mjs --only relod [--car id]`. LOD1 keeps the cabin's large parts (seats, cage, dash: an empty cabin looked hollow through the glass) at a 1.2 % error; the switch distances are 30 m and 130 m (× the preset's carLodScale).

- **LOD0 deviation.** 11 cars are at ~100k triangles, 5 at 101–130k, and 2 at ~175k (Mercedes-AMG ONE and BMW M3 Touring, whose sources are unindexed triangle soups). LOD0 is simplified with UV seams locked. Pushing those cars to 100k means tearing seams, which visibly smears cockpit textures, and LOD0 is only drawn for your own car and remote cars within 32 m.
- **Caps.** The brief allows up to 2048 px for car textures. 1024 px was chosen so the full game fits Vercel Hobby's 100 MB static upload limit (assets total ≈ 87 MB). Simplification error is capped per LOD (0.8% / 2.5% / 6% of the car's size), so panels never shred; a LOD may go slightly over its triangle budget instead.
- **Textures** are KTX2/Basis Universal: ETC1S for colour, UASTC+RDO for normal maps. Where the basisu encoder crashes on an image (it does for one Aston Martin texture at some quality levels), the pipeline retries other levels and finally falls back to **WebP** for that texture. Thumbnails and UI images are WebP too.
- **No second, WebP-only copy of every model:** it would double the deployment past 100 MB. Every target browser (desktop Chrome, Edge, Firefox with WebGL 2) runs the Basis transcoder in WebAssembly.
- **Meshes** use Meshopt compression (`EXT_meshopt_compression`, high level).
- **Lights.** Light materials are split by position into `LIGHT_HEAD_*` and `LIGHT_TAIL_*` copies, so the game can drive brake, tail and headlights per car.

### Pipeline tools

- **Blender 4.2 LTS** (headless) and Python `usd-core`. Blender is a portable tarball in `~/.local/opt`, because there was no sudo. The `BLENDER` env var overrides the path.
- **KTX-Software 4.4.2** (`toktx`) and **gltf-transform 4** with meshoptimizer.
- **One command:** `pnpm assets`.

### Car specs

`tools/asset-pipeline/cars.config.json` is the hand-editable source. It uses engine profiles (mid-engine V8 turbo, V10 NA, front V8, rear flat-six, front I6 turbo, V6 turbo), then per-car overrides. The values follow real GT3 numbers under Balance of Performance (≈370–395 kW, 1,235–1,310 kg).

Balance:

- **Mercedes-AMG ONE** (hypercar): power capped at 560 kW and AWD, but road tyres and much less aero, so it doesn't dominate.
- **Ferrari 296 Challenge** (Cup car): more power, less grip and aero.
- **BMW M3 Touring 24h:** heavier and taller, less downforce.

**Realism pass** (details and sources: `docs/REALISM_RESEARCH.md`):

- **Grip:** slick grip μ 1.95, so a GT3 corners at ≈1.7 g at 120 km/h and ≈2.0 g at 200 km/h and brakes 200→0 in ≈75 m.
- **Aero:**
  - GT3 downforce raised by 35%, to ClA ≈ 2.3 m², about 450 kg at 200 km/h.
  - Drag area calibrated per car with `tools/sim/calibrate.ts` so the simulated top speed equals the spec. It now sits around 1.0–1.1 m², a realistic value for big-wing race cars; before, the cars reached 306 km/h.
  - The gearing-limited Ferrari Challenge keeps a hand-set drag area of 0.9.
- **Lap times:** the theoretical lap on our track is ≈2:07, against a real GT3 pole of ≈1:54. The difference is mostly the conservative measured track width; see the research notes.

## Architecture

- **Monorepo:** pnpm workspaces, strict TypeScript everywhere. `packages/shared` holds the protocol, room/race logic types, weather, track helpers and validation. It is imported by the client, the server and the tests.
- **Client:**
  - Vite + Three.js r171 (WebGL 2) + Rapier 3D 0.14 (WASM, `-compat` build: no extra .wasm request).
  - UI is plain TypeScript + CSS (a 20-line `h()` helper): no framework cost in the race loop.
- **Physics:** fixed 120 Hz with render interpolation, on the **main thread**. The car model costs ~0.2 ms per step; Rapier's work is 4 ray casts plus one box against static trimeshes. A worker would add a frame of input latency and transfer complexity for no measurable gain. It can be moved later; physics doesn't touch the DOM.
- **No allocations per frame** in the hot loops: all vectors are preallocated. The remaining exception is Rapier's JS getters, which return small objects.

## Driving model

**Suspension.** Four raycast wheels with:

- spring, bump and rebound dampers (32% / 55% of critical);
- anti-roll bars;
- bump stops;
- ride height derived so that each model sits at its modelled height under static load.

**Tyres.** A normalised Pacejka-style Magic Formula with a combined-slip friction ellipse and load sensitivity. Slick parameters:

| Parameter | Value |
|---|---|
| Peak slip ratio | 0.10 |
| Peak slip angle | 6.6° |
| Sliding grip, longitudinal | 82% of peak |
| Sliding grip, lateral | 80% of peak |

The flatter post-peak curve makes slides progressive and catchable on a keyboard. **Wheel spin** is integrated implicitly in 4 substeps (480 Hz). Explicit integration of a stiff tyre is unstable at low speed.

**Weight transfer emerges** from where forces act: tyre forces are applied at the contact patch, raised 12 cm towards a roll centre to avoid roll-over.

**Engine and gearbox:**

- torque curve, launch clutch, rev limiter (fuel cut), engine braking that grows with rpm;
- sequential gearbox with a per-car shift time, automatic by default, manual with keys (M toggles);
- reverse engages by holding brake when stopped.

**Differential.** Limited-slip: an open split plus a locking torque proportional to the wheel speed difference, capped by `diffLock`. AWD uses a fixed front/rear split.

**Assists** (your car only; defaults: ABS on, TC low, others off):

- **ABS** releases a wheel past −13% slip.
- **TC** trims throttle past 7% or 13% wheel slip.
- **Stability control** cuts throttle and brakes the outer front wheel past ~5° body slip.
- **Steering assist** adds counter-steer.

**Keyboard smoothing.** Throttle and brake ramp in and out. Steering eases in (slower at speed) and returns to centre faster. Lock shrinks with speed, to about 30% at 200 km/h.

**Surfaces:**

| Surface | Grip (vs asphalt) | Rolling resistance | Extra drag |
|---|---|---|---|
| curb | 0.90 | | |
| grass | 0.55 | | |
| gravel | 0.50 | high | speed-dependent |
| sand | 0.42 | high | speed-dependent |

**Wet grip:** up to −27% when fully wet, −32% in heavy rain with standing water. Wetness lags rain: it soaks in over ~40 s and dries over ~4 min.

**Checked headlessly** with `tools/sim/simtest.ts`, which runs the real client vehicle code in Node:

| | Porsche 992 GT3 R |
|---|---|
| 0–100 km/h | 3.7 s |
| 0–200 km/h | 9.8 s |
| Top speed | 306 km/h (gearing-limited) |
| 200→0 braking | 88 m |
| Cornering | 1.44 g at 120 km/h, 1.67 g at 200 km/h |
| Straight-line pull | none |

Drifts can be started (lift-off, handbrake or power), held and recovered. How easily depends on the car: the rear-engined Porsche is hard to slide, the front-engined BMW slides easily.

### Keyboard controls

Rewritten from a research pass over developer sources (Assetto Corsa's Advanced Gamepad Assist, BeamNG, Live for Speed, rFactor 2, UE4/Unity defaults). Details, values and sources: `docs/KEYBOARD_CONTROLS_RESEARCH.md`. Code: `apps/client/src/physics/keyboardDriver.ts`.

- Keys only set targets. All smoothing runs inside the 120 Hz physics step, never per render frame.
- Steering has three rates: out 4/s, return 5.5/s, reverse (opposite key) 8/s, then a 40 ms low-pass and a 1.5 gamma so taps make small corrections.
- **Full key = front tyres at 95% of their peak slip angle**, not full mechanical lock. The limit follows the car's motion, opens up when counter-steering so slides can be caught, and fades to full lock below ~20 km/h for hairpins and parking.
- A small self-steer (caster emulation, capped at 8°) is blended out while you steer.
- Throttle and brake ramp in over 0.2 s and release twice as fast.
- **Handbrake** ramps in (2.5/s), is capped at 700 N·m per rear wheel (below locking) and fades to 25% above 100 km/h, so it rotates the car instead of spinning it off the road.
- **The pull to the left** came from damage: the steering pull side defaulted to left even without damage, and the low car box scraped the road over crests and counted as impacts. Pull now needs real damage, only wall/barrier contacts damage the car, and the chassis box starts 30 cm above the ground.

## Damage

- **Source and zones.** Only environment hits cause damage (Rapier contact-force events). Six zones: front, rear, left, right, engine, suspension. The impulse is turned into kinetic-energy-equivalent kJ; light scrapes below 1.5 kJ do nothing.
- **Mechanical effects are capped** so every race is finishable:

| Effect | Cap |
|---|---|
| Power | −30% |
| Grip on the damaged side | −12% |
| Steering pull | 1.6° |
| Drag | +22% |
| Downforce | −30% |
| Ride height sag | 2.5 cm |

- **Visuals:**
  - vertex dents on LOD0 bodywork around the impact (geometry is cloned per car on first hit);
  - a cracked windshield overlay in the cockpit;
  - engine smoke above 55% engine damage.
- **Sync:** zone values are sent to the others at most once per second. Damage resets each race, because a new session is created.

## Session format (qualifying: best lap wins)

(Superseded in part by "Timed qualifying sessions and pit stops" below: sessions are now timed, not a lap count.)

With different grid slots, "first past the flag" was decided at the start. Like GT3 qualifying, a session is now:

- **Out lap:** lap 1 from the grid is untimed, and so is the lap after every pit stop. It warms the tyres, and the grid position no longer matters.
- **Timed laps:** `RACE_LAPS` (3) timed laps; the **best valid lap** decides the order. Equal times keep join order, and drivers without a time follow by distance.
- **Invalid laps:** a lap stops counting when
  - every wheel touching the ground is on grass, gravel or sand;
  - the car's centre is more than half a car plus a kerb's width (1 m) beyond the edge (catches asphalt run-off); held for 0.25 s;
  - the car is reset (no time penalty any more, because the reset costs the lap).
- **Anti-cheat:** the server owns the classification. Clients add an off-track flag (`FLAG_OFF_TRACK`) to their position samples, and the host does the same for bots. Like the reset flag, a modified client could withhold it; laps still need every gate in order and a plausible time.
- **End:** the session ends when everyone has finished, or 60 s after the first driver finishes.
- **HUD:** OUT / lap n of N, an INVALID tag on the lap timer, and a live delta to your best valid lap, interpolated every 5 m from a local mirror of the lap logic, so there's no network delay. The timing board shows the best lap of P1 (purple) and the others' gaps. The results show best lap, gap and valid laps.
- **Protocol:** version 4. New `invalid` message; `lap` has `valid` and `outLap` fields.

## Timed qualifying sessions and pit stops

"Best time, not first to the end": a session is now a **timed qualifying**, like GT3 qualifying:
- The host picks the length in the lobby (5, 10, 15, 20 or 30 minutes; default 10).
- Everyone laps as often as they like. The best valid lap decides the order; laps and finishing order don't matter.
- When the clock reaches zero the **chequered flag** falls: the lap in progress may be finished and still counts, then the driver's session is over. A car in the pit lane at the flag is done.
- The session ends when everyone is done, or 4 minutes after the flag (`FLAG_GRACE_MS`).
- The lap-count mode remains for tests and tools only.

**Pit lane** (traced from the map, `track.json` → `pitLane`):
- **Route:** it leaves the circuit on the inside of the last corner (4,773 m, the pit-entry wall), runs along the start/finish straight behind the pit wall, 20 m from the track and 8.4 m wide, and rejoins before Turn 1 (540 m). It is 800 m long.
- **Finding it:** a sideways scan from the start/finish straight finds the asphalt strip of pit-lane width beyond the pit wall (the narrow strip in front of the wall is run-off). It is then traced forwards and backwards until it merges with the circuit. The service zone is the 140 m alongside the line where the garages are, painted with a yellow box outline and a "PIT SERVICE" board.
- **Limiter:** entering engages the automatic 60 km/h limiter (throttle cut above the limit, brakes for an over-speed entry).
- **Lap logic:** the lap in progress is lost, gates are ignored inside the lane (it runs beside the circuit), and at the exit the lap logic resumes at the next gate. The lap after the pit exit is an out lap. The server learns pit in/out from the client (`pit` messages); this gives no advantage, because it always costs a lap.
- **Resets** are disabled in the pit lane.

**Pit service** (`game/pitService.ts`, `ui/pitMenu.ts`): stop in the box to open the menu. The session clock keeps running.

| Service | Time |
|---|---|
| New tyres (any compound) | 14 s |
| Bodywork & aero | 4 s + 26 s × worst body damage |
| Suspension | 6 s + 34 s × damage |
| Engine | 8 s + 52 s × damage |

- The tyre crew works while the mechanics repair, so the stop lasts the longer of the two, plus 2 s on and off the jacks.
- Defaults: repair what's damaged, and fit fresh tyres when worn or the wrong kind for the weather.
- New tyres are cold, because there are no tyre warmers.
- Sounds: air jacks and wheel guns.
- Repairs reset the damage zones, the body dents and the windscreen crack.

**Tyre compounds and wear** (`physics/tyres.ts`): GT3 championships race one Pirelli dry compound plus a wet. Soft / Medium / Hard are a game choice, as in ACC and the F1 games, so that a stop is a strategy:

| Compound | Dry grip | Wet grip | Wear | Window | Warm-up |
|---|---|---|---|---|---|
| Soft | 1.035 | 0.52 | ×1.9 | 85 °C | fastest |
| Medium | 1.0 | 0.52 | ×1.0 | 90 °C | normal |
| Hard | 0.965 | 0.50 | ×0.55 | 97 °C | slowest |
| Wet | 0.86 | 0.80 | ×0.7 in rain, much more on a dry track | 65 °C | quick |

- **Wet grip** blends with track wetness. Slicks also lose up to 8% more in standing water (aquaplaning). This replaces the old one-size wet-grip factor.
- **Wear** comes from sliding energy and is faster when overheated. Grip falls by up to 16% on a worn-out tyre. A Medium uses about 4–5% tread per lap at a smooth pace (`tools/sim/ailap.ts` prints it).
- **Bots** start on mediums, or wets on a wet track, and don't pit.
- **HUD:** the tyre instrument shows the compound badge (Pirelli colours) and a dark bar for tread worn. A top-centre session clock turns chequered at the flag. A yellow banner shows PIT LANE · LIMITER 60 or PIT BOX. The timing board tags drivers in the pits, and the minimap draws the pit lane and the service zone.

## Session setup: layouts, conditions, car setup

**Layouts.** The map files contain the asphalt of a link road that skips the Müllenbachschleife (the northern loop). `track_analysis.py` builds a second layout from it:
- it traces the link from its middle until it merges with the circuit at both ends;
- it splices the link into the GP centreline (same start/finish, grid and pit lane);
- it resamples every 5 m and recomputes gates, sectors and the pit entry and exit positions.

| Layout | Length | Gates |
|---|---|---|
| GP | 5.20 km | 149 |
| Short (no Müllenbachschleife) | 4.15 km | 118 |

The real "Sprintstrecke" (3.63 km) also skips other sections, so the short layout is labelled honestly. `optimize.mjs` writes one JSON per layout plus `tracks.json` (the index) and `tracks-race.json` (per-layout server validation). `--only tracks` and `--only collision` rebuild them without re-optimizing meshes.

**Other map files.** `3D MODELS/MAP` also holds `Nürburgring_GP_2016_layout` and `Nürburgring_Circuit`.
- The 2016 file has generic material names (`Object6121Mtl…`), so road, kerb, grass and wall can't be told apart automatically; it would need a hand-made material map.
- The other file is a single untextured outline mesh of the whole Nürburgring (13 × 14 km).

**Conditions** (host, lobby):
- **Options:** weather (random or any kind), time of day (dawn 06:30 … night 22:30), changes (possible / stable / changing), session length.
- **New forecast:** rerolls the seed.
- **Determinism:** `planWeather(seed, options)` makes the forecast exact. Every client shows it in the lobby, and the session runs exactly that. "Random" everywhere reproduces the old behaviour.

**Car setup** (each player, lobby; saved in settings):
- **Starting tyres:** S/M/H/W, shown to everyone as a tyre badge.
- **Rear wing:**

  | Setting | Downforce | Drag |
  |---|---|---|
  | Low | −18% | −10% |
  | Medium | baseline | baseline |
  | High | +18% | +10% |
- **Brake balance:** 54–66% front.
- **Engineer suggestion:** a recommendation from the forecast (wets in the wet, softs in cool air, mediums otherwise), applied with one click.
- **Bots:** wets on a wet forecast, mediums otherwise.

## Zandvoort

A second map: **Circuit Zandvoort, 2023 layout** (`3D MODELS/MAP/Circuit_Zandvoort_2023_layout/scene.usdc`, the same Sketchfab USD export format as the Nürburgring). The host picks it in the lobby like a layout; the client loads its own chunks and collision, the server validates its laps.

**The source.** 141 meshes, 1.06 M triangles, 100 materials, 138 small textures (mostly 128 px tiles, a 2048 px satellite photo). It is an Assetto Corsa conversion (Sylracing and "Circuit Park Zandvoort" boards in the textures) and every material has a generic name (`Dado_LW_041_<n>`, `Merged_materials`), so nothing can be matched by name as on the Nürburgring.

**Materials identified by hand.** A contact sheet of every texture, top-down plots of every material's triangles, and per-material statistics (area, share of flat triangles, height above the nearest road) told them apart. The map config (`tools/asset-pipeline/maps/zandvoort.json`) renames them to the prefixes the pipeline and the client already key on, so Blender chunking, simplification, cut-out foliage, wet asphalt, macro variation and the surface rules work unchanged:

| Renamed to | Source | Surface |
|---|---|---|
| `asph_zv61` (racing surface), `asph_zv42` (new asphalt: banked corners, Tarzan apron, pit exit), `asph_zv96` (run-off, pit lane, paddock), `asph_zv60` (rubbered strips) | 61, 42, 96, 60 | asphalt |
| `lines_zv75` (edge lines), `lines_zv59` (grid brackets, pit hatching), `lines_zv58` (start/finish), `lines_zv92`, `lines_zv21` ("PITLANE"), `lines_zv7` | | asphalt |
| `conc_`, `pavement_`, `tiles_`, `grille_` | 26, 22, 28, 6, 34, 23 | asphalt |
| `curb_zv44`, `curb_zv48`, `curb_zv25` | red/white textures | curb |
| `grass_zv97`, `86`, `24`, `71`, `74`, `55`, `81`, `51`, `31`, `66` (grass, dune grass, edge blends) | | grass |
| `gravel_zv43` | | gravel |
| `top2_zv73` (satellite terrain) | | grass (ground) |
| `trees_new_zv87` | billboards | render only |
| `wall_zv49` (untextured concrete barriers), `wall_zv50/20/9/41/33/8`, `tyrewall_zv18/19`, `galvanized_zv93` (rails and posts), `fence_zv68/89/64/54/63` | | wall |
| `struct_zv84` (garages), `struct_zv65`, `struct_zv16`, `struct_zvmerged` (buildings, bridges) | | wall |

Everything else (grandstands, signs, lamp posts, cables) is render-only scenery.

**Scale and direction.** The trace measured 12,223 source units for the lap, scaled to the official 4,259 m: **0.348 m per unit**. The painted grid brackets then sit 8.1 m apart, the FIA spacing, which confirms it (the Nürburgring check was the same). The circuit runs clockwise: up the main straight, Tarzan is a right-hander, Hugenholtz a left-hander, as in reality. The lap line is 4,299 m (+0.9 %, as the Nürburgring's is +1 %).

**Track analysis** (`track_analysis.py <usd> <out> maps/zandvoort.json`; the Nürburgring run without a config gives byte-identical output):
- Distances tuned in Nürburgring units scale with `unit` (5: Zandvoort's model is ~5× finer).
- **Centreline:** traced on the racing-surface materials only (`traceRoad`). On the whole asphalt it turned into service roads at two junctions and skipped the western loop. Where the racing surface has a short gap (the start of the Arie Luyendyk banking) the trace follows the whole road for those steps, and one hand-placed boundary segment closes the run-off lane it otherwise slid into. Widths come from the whole asphalt between the painted edge lines, walls and kerbs, as before.
- **Walls above the road** (bridges, roofs, the gantry over the line) no longer cut the road in plan: a wall triangle counts as a track edge only if its foot is within 1.5 units of the road surface around it.
- **Width spikes:** where a service road or run-off joins, the measured width jumped by up to 6 m for a few metres, and the racing line swung into it (bots ran wide at ~1,450 m). Each side is capped at its ±40 m running median + 1 m.
- **Start/finish and grid:** one painted line (`lines_zv58`, the copy in the pit lane is ignored), the grid behind it. The brackets are unwelded pieces (bar and legs), grouped by distance. The 12 slots follow the pole bracket every 8.1 m in alternating columns; one bracket merges with the pit-entry hatching and is placed on its column at the expected distance. Pole is on the right, 20 m behind the line; cars face along the straight. The first gate is the line itself.
- **Gates and sectors:** 123 gates (35 m), sectors split at gates 41 and 82 (1,430 m and 2,865 m).
- **Start lights:** the model has none. The gantry over the line is a bridge without lamps, and the only traffic-light objects are marshal posts and the pit-exit light. The countdown uses the HUD lights only, as before.
- **Pit lane:** the automatic trace (a sideways scan from the line) found the right corridor but wandered into the paddock in both directions, so the lane is given as (lap distance, lateral offset) pairs on the lap line in the map config, measured from the road rasters and checked against the collision surfaces with `node tools/sim/pitlat.mjs <from> <to> --track zandvoort`. The entry leaves the right edge of the main straight 100 m before the line (the hatched blend line), the lane runs between the pit wall and the garages 15 m right of the lap line, and the exit lane continues past the end of the pit wall and along the inside of Tarzan, separated by a line, merging at Gerlach. Entry at 4,199 m, exit at 612 m, 682 m long. The service box is 140–240 m, in front of the garages.

**Render chunks and collision** (`blender/convert_map.py` with the same config renames the materials on import):
- 750 k track, 297 k scenery, 1.4 k tree and 2.8 k terrain triangles; the heavy barriers are simplified to 465 k for the track chunks.
- Collision: walls 768 k → 338 k, 479 k triangles in all, 4.8 MB gzipped.
- `fill_holes.mjs` filled 11.9 k cells of 2 m (4.8 ha) with the main grass texture (`fillGrass` in the map config; otherwise the first grass material would be used, here an edge blend). `pnpm tsx tools/sim/holes.ts --track zandvoort`: no holes on the track, its run-off or the pit lane.
- Assets: 18.4 MB in `public/assets/maps/zandvoort/`, plus 0.6 MB of menu photos.

**Banking (tried, not kept).** Hugenholtz and Arie Luyendyk are banked about 11° and 14° in the model (19° and 18° in reality); the physics feels it through the collision mesh. A bank-aware speed profile for the bots (bank measured from the road surface at every lap-line point) made the quasi-steady lap 6 s faster, but bots trusting it ran wide on flying laps (resets at 1,464 m and 3,632 m). Counted only from 7° and at 70 % it was safe but gained 0.3 s, so it was dropped: the bots' profile stays flat-corner, as on the Nürburgring.

**Per-map pipeline.** `tools/asset-pipeline/maps/<id>.json` holds the source model, output folder (`out/map`, `out/map_zandvoort`), asset folder (`public/assets/track`, `public/assets/maps/zandvoort`), layouts with their turn count, and the map-specific steps (the Nürburgring's pit-entry fix, the fill grass). `optimize.mjs --map <id>` writes that map's layouts and merges them into `tracks.json` and `tracks-race.json`, keeping the other maps' entries. Every Nürburgring file and URL stays where it was.

**Client.** Nothing in the race code was Nürburgring-specific beyond the "15 turns" fact in the TV intro (now `turns` from the track index: 15 and 14) and the menu tagline. The menus' photo backdrops follow the session's map (`photo_<shot>_zandvoort.webp`, made with `node tools/e2e/photos.mjs --track zandvoort --map zandvoort`). Spanish: "Circuito de Zandvoort", "{n} curvas".

**Checks:**
- `pnpm tsx tools/sim/ailap.ts <car> --track zandvoort --laps 3`, Porsche 911 GT3 R (992): standing lap 1:58.8, flying laps 1:53.1 / 1:53.2 at skill 0.97 (1:56.8 at 0.88), no resets, no track-limit violations, top speed 243 km/h. Quasi-steady-state lap 1:48.7. A real GT3 pole is 1:33–1:35; the gap (+20 %) is about the same as on the Nürburgring (bots 2:12 against 1:54), from the conservative widths and the bots' safety margins. McLaren 720S LMGT3 Evo (1:52.3 flying) and Mercedes-AMG ONE: clean over 3 laps.
- The Ferrari 296 Challenge at the top skill (0.97) loses the car on lap 3 with overheated brakes and worn rear tyres. It does the same at the Nürburgring, so it isn't the track.
- `ailap.ts` now gives the bot the grip left in its tyres, as the game does (it passed a fixed 1 before), and can run several laps.
- `node tools/e2e/smoke.mjs --track zandvoort --gpu --bots 3 --pit`: passed. Lobby with Zandvoort, cinematic, grid pass, start, driving with 3 bots, pit lane limiter and service box, 58 fps average on the iGPU (Low; the Nürburgring run: 70). The Nürburgring smoke test passes unchanged.
- `node tools/e2e/tour.mjs --track zandvoort --aerial`: driver's-eye and aerial frames every 300 m; no holes, missing textures or scale problems were found.
- `apps/server/test/tracks.test.ts`: every layout in the index has validation data, and a lap along its lap line is counted by the server's tracker.

**Known limits.**
- The sun is still computed for the Nürburg's latitude, and the map's north isn't known; Zandvoort is 2° further north, which doesn't visibly change the sky.
- The pit lane isn't traced automatically on this map; if the model changes, re-measure the pairs with `pitlat.mjs`.

## Timing screen

Hold **Tab** for the full timing screen: position, driver, car, best lap, gap, last lap, best sectors (purple = fastest of the session), laps, and status (out lap / in pits / invalid / on a timed lap / finished).
- **Board labels:** the small board says OUT LAP / PIT / ON LAP instead of "NO TIME".
- **Out lap message:** after the out lap, a message gives its (untimed) time.
- **Refresh:** the server sends standings immediately after every lap.

## Map collision fixes ("missing texture" and falling below the map)

1. **The collision builder read small files wrongly.** It read Node's shared buffer pool instead of just the file's bytes (`readFileSync(...).buffer`), so the small gravel mesh got garbage vertices at ~10²⁸ m.
2. **The terrain had no collision at all.** Material `top2` matched no surface rule, so leaving the grass dropped the car through the world. Also without collision:
   - drainage grates (`grille`);
   - painted lines;
   - roadside posts, marshal boxes, garages and the timing tower.

   The rules now cover them.
3. **The lap line's height was wrong** by more than 1.5 m in 313 places. Where roads overlap in plan (under a bridge), the raster heights picked the wrong layer. Resets and respawns use that height, so the car could be placed under the road. Heights now come from the road collision surface, following the continuous one.

`tools/sim/holes.ts` casts rays across the track every 5 m. The full-width hole at 1,421 m and the 1 m edge strips are gone; 41 hairline single-point misses remain at triangle cracks.

## Cinematic and terrain

- **Culling:** the aerial shots showed holes because the scenery is culled by distance from the camera. It is now fully shown during the flyover.
- **Terrain texture:** the 2048 px terrain image was being shrunk to 512 px (a smudge from the air); it is now kept at 2048 (+0.7 MB).

## Cockpit detail

The cockpit used LOD0, simplified to ~100k triangles with textures capped at 1024 px. That removed 50–85% of the source geometry (switches, dials, steering-wheel buttons).
- **Cockpit model:** every car now has `cockpit.glb`, loaded only for your own car on Medium and above: up to 400k triangles with a 0.0005 error cap (108k–424k, 1.9–8.3 MB) and textures up to 2048 px.
- **Other cars and Low quality:** the light LODs.

## Menus with real images

The menus looked generic: a 3D showroom with a pink floor and glowing ring, rounded glowing cards. They now follow Gran Turismo's restraint (the cars first, no glows) and broadcast graphics (flat, square, high contrast), using real images instead of CSS drawings. Licensed internet photos weren't an option, so the images are made from the game's own assets:
- **Track photos:** in-engine shots of the circuit with the cars (`tools/e2e/photos.mjs`, Ultra quality, graded) as menu backdrops. Menu: the grid; lobby: the straight; loading: the aerial; results: the pole car.
- **Car renders:** a Blender Cycles studio render of every car (`tools/asset-pipeline/ui_renders.mjs` + `blender/render_ui.py`) for the lobby preview and the results podium. They swap instantly on hover; no 3D model loads in the lobby.
- **Tyre renders:** the real Porsche wheel with Pirelli lettering, rendered with a coloured sidewall band per compound, for the lobby and the pit box (the old CSS circles are gone).

## Slipstream, brake temperature, best-lap ghost, ambient occlusion

- **Slipstream and dirty air:** a car within 45 m ahead and about 2–3 m of your line cuts your drag by up to 25%, and, close behind, your downforce by up to 15%. Following cars lose both drag and downforce in a wake (Cranfield University; F1 CFD discussions). No GT3-specific figures were found, so the numbers are estimates. Applies to you and the bots, with a SLIPSTREAM indicator.
- **Brake discs:**
  - Temperature per disc: braking power heats it, airflow cools it.
  - Friction is best between 200 and 700 °C. Below 200 °C up to −14%; above 700 °C the brakes fade, down to −30%.
  - Calibrated with the lap simulator: front discs average ≈375 °C with a 578 °C peak on a lap from cold.
  - Shown as a dot on each wheel of the HUD instrument.
- **Best-lap ghost:** your best valid lap, recorded at 20 Hz and replayed by lap time as a translucent car, time-trial style (Settings → Best-lap ghost). Its model loads only once there is a best lap.
- **Ambient occlusion:** N8AO on High and Ultra, at half resolution with SMAA (its docs advise SMAA because hardware MSAA doesn't apply). It adds soft contact shadows in the cockpit, under the cars and along the barriers.

## Tyre temperature

One lumped temperature per tyre (`TYRE_TEMP` in `vehicle.ts`):

- **Heat:** sliding power (force × slip speed) plus rolling deformation.
- **Cooling:** airflow, proportional to speed.
- **Grip:** best around 90 °C. Up to −7% when cold (~35 °C off the grid) or very hot.
- **Calibration:** with the sim, so a pace lap ends the out lap at ≈70 °C front / 86 °C rear and settles at ≈80/100 °C.
- **Air temperature:** follows the time of day, cloud and rain.
- **HUD:** four small indicators: blue cold, green in the window, red overheating.

## Track limits, second version (fairer)

- **Report:** "too strict, sometimes not fair and not close to reality, specially on curves".
- **Causes:**
  - the limit came from the traced road widths, which in places stopped at an inner painted line, e.g. 2.3 m beside the pit-exit line at 500 m while the asphalt runs to 7 m;
  - the test used the car's centre with fixed allowances;
  - every excursion cost time.
- **Now:**
  - The limit is the **painted white edge line**, measured from the map's line meshes for every point and side (`tools/asset-pipeline/track_limits.mjs`): 99% painted at the Nürburgring, 96% at Zandvoort. It falls back to the paved edge + 0.5 m, with a ±40 m running median, and is never inside the old width.
  - A car is off only when **all four wheels** (their contact points) are more than 0.5 m beyond the line, i.e. kerbs can be used, for 0.4 s.
  - **No advantage, no penalty:** if the car loses more than 20% of its speed while off (grass, gravel), nothing is charged.
  - **Warnings first:** as in real races, the first 3 excursions of a session are warnings; after that 0.5 s + 1 s per second off, at most 3 s. Resets (5 s) and shortcuts (skipped checkpoints) are unchanged.
- AI laps on both circuits: no flags.

## Repairs, pit box

- **Dark cockpit:** dents recomputed the body's normals, which loses the authored hard edges and darkened the cabin; a repair restored the positions but recomputed the normals again. The original normals are now saved and restored exactly, and any bodywork repair resets the dents. Measured cockpit brightness: 60.1, dented 56.1, repaired 60.0.
- **Box markings:** they took their height from the collision, which the paint flattening had lowered a few cm, so they sank under the visible road. They are now placed on the visible road meshes.
- **Box detection:** the stop zone is the whole painted box plus 2 points of grace at each end, anywhere across the lane. After the menu is closed, moving even slowly (over 1.2 m/s) re-arms it.

## Solo offline

- "Play solo (offline)" runs the server's own room logic (`RoomCore`) in the browser (`apps/client/src/net/localRoom.ts`), behind a WebSocket look-alike: same protocol, rules, AI, briefing and race, with no network and no Cloudflare requests. Verified: 0 requests to the online server in a full session (`smoke.mjs --solo`).

## Race weekend (qualifying, then the race)

- The host picks the race in the lobby: qualifying only, or a race of 3, 5, 10 or 15 laps (default 5).
- After the qualifying results (20 s on screen with a countdown), the race loads automatically, gridded in qualifying order: pole in front, no-time drivers at the back.
- **Race rules** (`RaceTracker` race mode):
  - standing start, laps counted from the green light;
  - when the leader completes the distance, everyone finishes the lap they are on;
  - classification by laps, then finish time + penalties, then distance;
  - gaps on track estimated from the distance behind at the leader's average speed;
  - a pit stop during the race counts the lap (the pit lane passes the line).
- **HUD:** lap counter instead of the session clock; the board shows positions and gaps (+n LAP when lapped). AI cars all launch together; race results show race time, gap, best lap, laps and penalties.
- Cars still pass through each other, as in qualifying.

## Public rooms, live session list, spectators

- The host chooses public (listed; anyone can join or watch without the code) or private (code only, the default).
- Rooms report their summary to a small directory Durable Object only when something listed changes; the menu reads `GET /api/rooms` every 15 s while it is open.
- **Spectators:** they connect with `spectate: true`, take no car or slot (up to 30 per room), receive every broadcast and the car states, and survive hibernation. In the game they get a chase camera on any racer (←/→, 1–9), the board around that car, the clock and the minimap. Between sessions they see a waiting screen and the next session starts for them automatically. Any room can be watched with its code (Watch button).
- `node tools/e2e/spectate.mjs` checks it end to end.

## Time penalties instead of deleted laps

- **Request:** "don't erase or not count a lap time; if someone resets, penalise him by adding more time, and if he gets off the road too", with real-world sizes.
- **Real rules:** GT3 qualifying (SRO stewards' decisions) cancels a lap beyond track limits; F1 treats the white line as the limit (all four wheels over it) and in races gives warnings, then 5 s and 10 s penalties; the F1 games size corner-cutting penalties by the advantage (about 3 s for a small cut, 10 s for straight-lining a chicane).
- **Rule here:** every lap counts (except the untimed out lap and laps physically too fast to be real) and penalties are added to it (`PENALTY` in `packages/shared/src/race.ts`):
  - track limits (all four wheels beyond the line, held 0.25 s): 1 s + 1.5 s per second off, at most 5 s per excursion;
  - reset to the track: 5 s, on top of the time lost going back to the last checkpoint;
  - shortcut (checkpoints skipped): 5 s + 0.05 s per metre of track skipped.
- **Checkpoints:** gates every ~35 m used to be strictly in order, and a single missed gate (a cut, a rejected sample) froze the lap for the rest of the session: one reason times "did not update". Now a gate up to 300 m ahead is accepted when the car really is there along the track (a hairpin can put a later gate beside it); the gates in between count as a shortcut. A bigger jump is a teleport and gets no credit, as before.
- Shown in the HUD ("PEN +2.3 s" by the lap timer, included in the live delta), on the board and the timing screen (status and a Penalties column), in the lap message and the results. Protocol version 6.

## Briefing before the session

- **Request:** tyres, wing and the rest should be chosen after the weather, the track and the settings are revealed; otherwise only the host knows them.
- When the host starts, the room enters a `briefing` phase (30 s, `BRIEFING_MS`): the conditions are locked and shown resolved (the weather and time actually drawn, not "Random"), and each driver chooses tyres, rear wing and brake balance with the engineer's suggestion and the tyre guide. The session loads when every connected driver presses "Ready to go" or the timer runs out. The lobby only shows the session settings, with a note that the car is set up in the briefing.

## Interface language

- English or Spanish (Settings → "Language / Idioma"; first run follows the browser). `src/i18n.ts`: `t()` looks the English text up in the Spanish table and falls back to English, so a missing entry never breaks anything; `{name}` placeholders.
- Data labels (weather, tyre compounds, time of day, controls, engineer notes, wing settings) stay English in the data and are translated where they are shown, so switching applies at once: the menu and lobby are redrawn, race messages follow on their own.
- The strings were found with the TypeScript compiler (every string literal in the UI and game code), wrapped automatically where they had a dictionary entry, and the rest converted by hand. Code that compared display text (the HUD checked `startsWith('CHEQUERED')`) now compares the translated text.
- `node tools/e2e/spanish.mjs` plays in Spanish and lists any text without a Spanish entry.

## Ground holes in the map

- **Report:** "some things are not textured, and if you stay on them you fall below the map". The white areas were not untextured objects but holes: the 2022-layout source model has no ground where the old track was cut out, so the sky showed through, and there was no collision (`tools/sim/holes.ts`: 4627–4653 m and 4678–4848 m of the lap, 4–9 m left of the centreline). The satellite terrain also had a channel cut along the (unmodelled) Nordschleife, the "empty places" of the aerial cinematic.
- **Fix** (`tools/asset-pipeline/fill_holes.mjs`, run by the optimizer's collision step):
  - every drivable collision surface is rasterised onto a 2 m lattice up to 450 m from the centreline and the pit lane (cell centres and edge midpoints too, which catches cracks narrower than a cell); uncovered nodes are holes, their heights relaxed in from the ground around them;
  - each cell with a hole becomes a grass quad 12 cm below any surface it overlaps (never on top of road), in the collision and in `map_fill.glb` (the track's own grass texture): 23 ha;
  - the terrain's own holes are filled on a 20 m lattice with heights and satellite-photo coordinates relaxed in from the surrounding terrain, so the patch continues the photo seamlessly.
- Hole scan: from about 40 stretches to one sub-millimetre seam.

## Pit lane trace

- The traced pit entry wandered into the paddock (up to 89 m from the lane), so the minimap and the pit-lane markings were wrong there. The real lane was measured from the collision surfaces (`node tools/sim/pitlat.mjs`: surface types across the track with the trace overlaid): it leaves the track at ~4975 m, runs behind the pit wall 10–16 m left of the centreline, crosses the apron and reaches the garages. The optimizer rebuilds that part (`fixPitEntry`) and moves the service box in front of the garages (5190 m … 60 m, across the start line).

## Start and AI traffic

- At the green light every AI car launched side by side onto the same racing line; cars pass through each other here, so they visibly drove into each other ("the cars start bumping"). As in a real qualifying session, AI cars now leave the grid one at a time, 2.5 s apart in grid order, and keep about 12 m behind a car directly ahead in their lane (revised since: see "Start bumping, flat ground and AI traffic"). The grid itself was checked (`pnpm tsx tools/sim/gridsettle.ts`): slots are 11.4 m apart and cars settle within a few centimetres without bouncing.

## Timing board and session clock

- Checked in a 6-minute session with AI cars (`spanish.mjs`): the board shows each lap within seconds. Laps the AI lost to track limits were all in heavy rain; in the dry, `ailap.ts` and the browser run showed none.
- Drivers without a time show "–" instead of a position, in a stable order (they used to swap places as they passed each other on the out lap); the board also refreshes on status changes (out lap, invalid lap, pits).
- The clock reads "TIME LEFT 9:53", and at the green light a message explains the format: 10 minutes to set your best lap, out lap first.

## Tyre guide

- The lobby shows what each compound is for, with bars for dry grip, wet grip, life and warm-up computed from the same numbers the physics uses, and a note that tyres can be changed in the pit box.

## Map look

- Grass, terrain, sand and gravel get world-space macro variation (two octaves of smooth noise, tens of metres across, plus a dry/lush hue drift); asphalt and concrete a weaker version. It breaks the visible repetition of the small texture tiles, at the cost of a few shader instructions.

## Speed-sensitive keyboard steering

- **Report:** "the steering is way too brutal, turns are so pronounced at high speed", worse on some cars.
- **Measured** (`pnpm tsx tools/sim/steerresp.ts`, every car on a flat pad, keyboard tap of 0.35 s and a held key): at 250 km/h a tap reached the full grip limit, about 35°/s of yaw and 2.4 g, the same as holding the key. The Ferrari 296, Huracán GT3 Evo and AMG ONE also stepped the rear out by 8–10° of body slip on a held key. Steering lock and tyres are the same on every car; the spread comes from chassis balance.
- **Fix:** speed sensitivity, as in Assetto Corsa / ACC's "steering speed" and "speed sensitivity" options. Between 70 and 240 km/h the wheel turns slower (out rate 4.0 → 1.35 /s, return 5.5 → 3.2 /s), small inputs are finer (response curve exponent 1.5 → 2.1) and the slip target drops from 95% to 82% of the tyre's peak.
- **Result** at 250 km/h: a tap is now 10°/s and 0.7 g (a lane-change nudge). Holding the key still reaches about 2.4 g, so cornering speed is unchanged, and body slip drops to 3.5–6°. Low-speed steering (120 km/h) is almost unchanged.

## Racing-line assist

An option from F1 and Gran Turismo (Settings → Driving → Racing line: Off / Braking zones (default) / Full lap):
- **Line:** the bots' racing line, drawn on the road surface (heights from ground ray casts).
- **Colours:** red = brake, yellow = lift / mid-corner, green = throttle, from a speed profile for your car at 94% of its limit.

## Pre-race cinematic

TV-style intro, like the F1 and GT games (`apps/client/src/game/cinematic.ts`). It runs while drivers load and during the countdown, which is now 16 s (`COUNTDOWN_MS`):

1. **Aerial flyover** of the circuit:
   - a title card with length, turns, time, weather, track state, number of drivers and the session format;
   - the track map drawing itself (SVG) and the entry list.
   - For these shots the fog is thinned and the camera-centred rain is hidden.
2. **Grid pass:** a camera dolly down the middle of the grid from the back to pole, with a lower-third card for each car: position, name, YOU / AI, car.
3. **Cockpit:** the cut to your cockpit 4.2 s before the green light; the start lights take over.

It is timed against the server's start time, so it ends at the same moment for everyone. Enter, Space or Esc skips it, for you only. Ghost-car fading is off while it plays, so the cars on the grid look solid.

## Sound

Engines are real recordings; the rest is synthesized.
- **Why recordings now:** the player judged the synthesized engines "nowhere close to the real ones". Research turned up a licence-clean source: the free **Sonniss GDC Game Audio Bundles** (royalty-free, commercial use allowed, no attribution required). They contain onboard recordings by **Pole Position Production**, the studio that records engines for racing games, of engines close to the GT3 cars'. Free CC0 sources (Freesound, OpenGameArt) only had phone clips or generic loops.
- **Mixer:** one `AudioContext`, created on the first click or key press because browsers require a gesture. Buses for engines, effects and ambience go through a compressor, and each has a volume in Settings → Sound.

**Recorded engines** (`tools/asset-pipeline/engine_bank.py` → `public/assets/audio/engine_<bank>.bin/.json`, played by `SampleEngine` in `src/audio/engine-worklet.js`):
- Loop-based engine audio as in Forza, ACC or rFactor (Audiokinetic's "loop-based car engine design" articles describe it): constant-rpm loops every 350–425 rpm, separately for on-load (rpm rising under power) and off-load (overrun).
- The builder tracks the dominant engine order through the whole take (harmonic sum, then a Viterbi path so it never jumps an octave) and classifies load from the rpm slope. It time-warps the best moment so the rpm is exactly constant, cuts a whole number of engine cycles and crossfades end into start. Seams measured below one normal sample step, and every loop is strongly periodic at the expected order (autocorrelation 0.7–0.95).
- Playback is pitch-synchronous granular synthesis (TD-PSOLA). Each grain is two firing periods of a loop, re-fired at the target firing rate, so pitch follows rpm but the exhaust resonances stay put. That matters because the free takes only reach about 4,000 rpm (street drives), while the GT3 engines rev to 7,500–9,500. Plain speed-up would sound like a chipmunk. Bins are crossfaded per grain by error diffusion; on/off-load is an equal-power blend by throttle, with overrun at 55% level. A gear change's ignition cut drops to the overrun loop.
- **Banks** (cars with another cylinder count use the bank at the same firing frequency):

  | bank | recording (Pole Position Production, Sonniss GDC) | used by | range |
  |---|---|---|---|
  | `flat6` | Porsche 997 Cup 2012, onboard engine | Porsche 911 GT3 R ×2 | 1,000–4,000 |
  | `v10` | Audi R8 2017 (5.2 V10, the GT3 cars' engine), onboard engine | Lamborghini Huracán ×3, Audi R8 LMS | 1,000–3,900 |
  | `i6` | BMW M4 2014 (S55), onboard engine | BMW M4 GT3, M4 Touring | 1,000–4,400 |
  | `v8tt` | McLaren 570S (3.8 V8 biturbo), onboard exhaust | McLaren ×4 | 1,000–3,900 |
  | `v8f` | Ferrari 488 (3.9 V8 biturbo), onboard exhaust, steady rpm | Ferrari 296, AMG ONE | 1,000–3,800 |
  | `viper` | Dodge Viper GTS V10 race engine 2014, onboard exhaust, full rpm ramps | Mercedes-AMG GT3 ×3, Aston Martin Vantage | 1,200–6,000 |

  The AMG takes in the bundles (C63, AMG GT R) barely leave idle (under 1,800 rpm), so the AMG-engined cars use the Viper, the closest match to a big, thunderous naturally aspirated V8 and the only full-range take. A 996 GT3 Nürburgring lap (Pursuit Sound) was tried for the Porsches, but its engine orders were too ambiguous to pitch reliably, so it is not used.
- Each bank is normalised to the same full-throttle RMS on load. Per-car balance is `sampleGain`, matched to the old engine loudness (0.08–0.10 RMS on the rev sweep). The procedural engine stays underneath at 30% (`synthMix`) for the layout's firing pattern and the overrun pops, and it carries the sound alone until the bank has loaded or if loading fails.
- Size: 4.7 MB for six banks (int16 PCM, 48 kHz).
- `pnpm tsx tools/sim/engineaudio.ts` renders every car's rev sweep, recording plus procedural layer, to `tools/sim/out/<car>.wav` (`--synth` renders the old procedural-only sound to compare). Pitch tracking of the renders follows the rpm: for example the V10 measured 640 Hz at about 7,800 rpm, against 650 Hz expected.

**Procedural engine layer** (`src/audio/engine-worklet.js`, profiles in `src/audio/engineProfiles.ts`):
- An AudioWorklet runs a crank-angle clock. Each cylinder fires at its real angle into its exhaust bank's resonators.
- Firing frequency and harmonics come out of the model, plus half-orders when a bank fires twice in a row:
  - cross-plane V8 (Mercedes-AMG) burbles;
  - flat-plane V8 (McLaren) screams;
  - V10 (Audi/Lamborghini) howls;
  - flat-six (Porsche) rasps;
  - inline-six (BMW) is smooth;
  - 120° V6 (Ferrari 296, the F1-derived AMG ONE with a hybrid whine).
- Load sets pulse strength and brightness. Off-throttle at high rpm, the exhaust crackles. Gear changes cut the ignition for 55 ms.
- On top: turbo whistle and blow-off, and the straight-cut gearbox whine (loudest off-throttle).
- `pnpm tsx tools/sim/engineaudio.ts` renders a rev sweep of every engine to WAV and checks levels. Engines are normalised to within ±6% RMS. A Goertzel check confirmed the firing frequency dominates, and the cross-plane V8 has about 5× more crank-order energy than the flat-plane.
- A bug found that way: the crank advanced 720° per revolution, so every engine fired at twice the right frequency.

**Other cars:**
- The 4 nearest cars within earshot get positioned voices: distance attenuation, stereo pan relative to the active camera, and Doppler.
- Bots on the host use their real rpm and throttle. Remote players only send their pose, so their gear is estimated from speed and the car's gearing, and throttle from acceleration.

**Your car:**
- tyre squeal from slip beyond the tyre's peak;
- road roar;
- kerb rumble chopped at the stripe rate;
- gravel crunch and grass swish;
- wind rising with speed;
- rain on the car;
- impacts (thump plus crunch, scaled by the hit);
- shift clicks.

**Ambience:**
- wind in the trees;
- the crowd near the grandstands (start/finish straight and Mercedes Arena) with slow swells;
- birds by day when your engine is quiet;
- thunder in heavy rain.

**UI sounds:** start beeps (3-2-1 and GO), lap chimes (valid lap, personal best, fastest lap of the session) and an invalid-lap buzz.

**Insecure contexts:** AudioWorklet only exists on https or localhost. Opening the dev server through a LAN address (as Vite's "Network" URL does) left the game silent; that was the "sound is not working" report. Without the worklet the engines now run the same DSP in a ScriptProcessor on the main thread (2 other cars instead of 4), and every other sound no longer depends on the worklet. `GameAudio.level()` meters the output; the smoke test checks it is audible, over localhost and over the LAN URL.

**Performance:** audio parameters update at 30 Hz, and the worklet's filter coefficient is computed per 128-sample block. With 3 bots, frame rate with and without audio was within run-to-run noise (65 and 57 fps).

## HUD car status

The unlabeled coloured squares under the speed were replaced with a vector instrument (`src/ui/carStatus.ts`), bottom left:
- a top-down car whose four tyres are coloured by temperature (blue cold, light blue warming, green 75–105 °C, red hot), with the temperature in °C beside each;
- body zones (front, rear, left, right, engine) tinted yellow, orange or red by damage;
- ABS and traction-control lamps with their dashboard symbols, glowing amber while they work.

The windscreen rain was flat grey discs over the whole view. Now the drops are small lenses:
- mostly clear, with a bright lower crescent (refracted sky), a darker rim and a highlight;
- pushed up and stretched by the airflow, with faint streaks;
- only on the windscreen area.

## Multiplayer and hosting

**Server:** Cloudflare Workers plus one Durable Object per room, using the WebSocket Hibernation API, all on the free plan. Limits verified on 2026-10-16:

| Limit | Value |
|---|---|
| Durable Object requests | 100,000 per day |
| Duration | 13,000 GB-s per day |
| Incoming WebSocket messages | 20 count as 1 request |
| Outgoing messages | free |
| Hibernated idle time | free |
| Storage | SQLite-backed objects only, which the free plan requires (`new_sqlite_classes`) |

**Budget per race.** State is sampled at **20 Hz** and **two samples go in each packet (10 messages/s)**. That halves the billable request count without lowering the sample rate the interpolation uses.

**Update 2026-11-17: one sample a packet (20 messages/s).** Drivers see the other cars in the present (dead reckoning), and with a packet every 100 ms the prediction ran 150-250 ms ahead at 250 km/h: the cars jumped on each correction ("they teleport"). Now a packet every 50 ms, the clock estimate eased instead of stepped (a few ms step moved every predicted car a metre), the acceleration measured over 150 ms, the prediction kept up for 1.2 s with its turn and braking fading (it used to hold after 0.5 s and then jump), and the snap distance scaled with speed (0.6 s of it; 12 m was a fifth of a second at 250 km/h). `tools/sim/netsmooth.ts`: a 0.7 s hitch from the other driver at 250 km/h jumped 9.2 m in one frame before, 0.06 m after; the mean error 0.33 → 0.17 m. Cost: twice the incoming messages, so about 30 full 12-player races a day on the free plan instead of 60.

- Messages: 12 players × ~10/s for a ~4–6 minute race ≈ 33–43k incoming messages.
- Races per day: **measured ≈1,645 requests per full 12-player race, so ≈60 races a day** on the free plan (`pnpm loadtest`). A friend group plays far fewer.
- Duration: well under 1% of the daily allowance.

The load test prints these numbers from a real run.

**Transport abstraction.** All room logic is in `apps/server/src/room.ts` (`RoomCore`), which knows nothing about Cloudflare. It talks to a `Conn` interface and a `RoomEnv` (clock, random, timers, persistence). The Durable Object adapter is ~150 lines. Another host (Fly.io, Deno Deploy, a Node `ws` server) would only need a new adapter.

**Rooms:**

- 5-character codes from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`. That excludes 0/O, 1/I and L, as the brief asks.
- The Worker allocates a code by asking the Durable Object with that name to initialise; it retries on collision.

**Joining:**

- If a race is running, newcomers join the room **waiting** and race next time. They see a clear notice, not an error. This combines the brief's "race in progress" message with "late joiners wait in the lobby".
- Nicknames are 2–16 characters after trimming and whitespace collapsing. Control, zero-width and bidi characters and `<>&"'` are removed. Uniqueness is case-insensitive.

**Car locks.** The Durable Object processes one message at a time, and `selectCar` is fully synchronous (check → release old → take new → broadcast), so two simultaneous requests can never both succeed. This is covered by a 50-trial test with 12 players sending shuffled, randomly delayed requests.

**Host and reconnects.**

- Host passes to the longest-connected remaining player when the host *leaves*: they clicked Leave, or their 30 s reconnect grace expired.
- A dropped connection keeps its slot, car lock and race progress for 30 s. The session token is in `sessionStorage`, per room.

**Race start.**

- The server picks the seed. Weather, time of day and the grid order (shuffled) all derive from it.
- Clients load, then send `loaded`. The countdown starts when everyone has loaded, or after 45 s regardless.
- `startAt` is in **server time**. Clients sync clocks NTP-style: 8 pings in a burst, then every 3 s; the offset is the median of the lowest-RTT half of the last 16 samples.

**Server-authoritative laps.** Clients never report checkpoints; they only send positions. The server:

- runs the shared `RaceTracker` on every sample and detects ordered gate crossings by segment/plane tests;
- requires all 73 other gates before the line counts as a lap;
- gives no credit for jumps above 115 m/s (teleports), and flags laps faster than `length / 75 m/s`;
- accepts resets only near the last passed checkpoint, and adds a 3 s penalty per reset.

Positions are laps plus distance along the centreline. Standings go out at 2 Hz.

**Finishing.** When the first car finishes, everyone else has 60 s; then they are DNF. Results go to everyone and the room returns to the lobby for a rematch with the same code.

**Binary state packet.** 37 bytes per sample:

| Field | Encoding | Bytes |
|---|---|---|
| Time | u32 ms | 4 |
| Position | int24 mm × 3 | 9 |
| Rotation | smallest-three quaternion, 2+3×10 bits | 4 |
| Velocity | int16 cm/s × 3 | 6 |
| Angular velocity | int16 mrad/s × 3 | 6 |
| Steer | int8 | 1 |
| Front and rear wheel angles | 2 × u8 | 2 |
| Suspension | 4 × u8 | 4 |
| Flags (brake, headlights, reverse, reset, handbrake, smoke) | u8 | 1 |

The server checks the length and type, then relays the packet with a 1-byte grid slot prefix.

**Remote cars:**

- **Interpolation:** 150 ms behind server time, Hermite position from the sent velocities, quaternion slerp, up to 250 ms of extrapolation.
- **Corrections** are absorbed by an error offset that decays with a 120 ms time constant, so nothing visibly pops. Errors over 12 m snap.
- **Ghost fading** uses `alphaHash` (dithered transparency, compiled up front). Cars fade below ~8 m from your eyes and never block the windshield.

**Background tabs.** The WebSocket stays open: keepalive is answered by the Durable Object's auto-response, which costs no duration. On return the client re-syncs its clock and clears remote buffers. The physics loop pauses with `requestAnimationFrame` and doesn't spiral (max 100 ms catch-up).

**Hibernation caveat.** Lobby state is persisted to Durable Object storage and survives hibernation. Race state lives in memory: during a race the object receives ~120 messages a second and never hibernates.

### Bots

The original brief said no bots; they were added later at the user's request.

- The host adds them in the lobby ("+ Add bot", ✕ to remove). The server gives each bot a random free car through the same atomic car lock, and a name (AI Nova, …). Bots are always ready and count towards the 12 drivers.
- **The host's browser simulates every bot**: a full `Vehicle` with the GT3 assists (ABS, high TC, stability) driven by `AiDriver` (`apps/client/src/game/ai.ts`). It streams their states at 20 Hz as `BIN_BOT_STATE` packets; the server accepts them only from the host, validates them with the same lap tracker and relays them like any player. The other clients can't tell a bot from a human.
- `AiDriver`:
  - **Line:** pure-pursuit steering along a **racing line**, a minimum-curvature path inside the track edges minus 2 m, found by coarse-to-fine smoothing, plus its own small lane offset.
  - **Speed:** a profile that includes downforce (v²κ = μ(g + k·v²)), with a braking pass that shares grip with cornering.
  - **Steering limit:** the same slip-angle limit as the keyboard driver; without it the AI spun at 90 km/h.
  - **Variety:** each bot gets its own skill and lane, derived from its grid slot.
  - **Recovery:** if it's stuck or far off track, it resets to its last passed gate like a player, which invalidates its lap. Bots are judged for track limits like players.
- If the host leaves mid-race, the bots are DNF. Host rights pass only to humans, and the room expires when no human is left.
- `pnpm tsx tools/sim/ailap.ts <car>` drives one lap per skill level on the real track and prints the theoretical lap too. All 18 cars finish lap 1 (standing start included) in 2:11–2:27 with no resets and no track-limit violations.

## Weather and time of day

`planWeather(seed)` picks the conditions:

- **Weather:** clear 28%, cloudy 22%, overcast 14%, light rain 15%, heavy rain 10%, fog 11%.
- **Start time:** uniformly from 06:15 to 21:30 (dawn to early night: never pitch black, after players couldn't see the track).
- **Date:** between May and September, which sets the sun path at Nürburg (50.33°N, CEST).
- **Mid-race change** (35% of races), e.g. clouds → rain or fog lifting.

`weatherAt(plan, t)` is a pure function, so every client computes identical conditions locally from the seed and race time; no weather messages are needed. Game time runs **6×** faster, so a 6-minute race moves the sun by 36 minutes.

**Visuals:**

- Preetham physical sky with sun position, stars, moon, and a procedural cloud dome whose cover follows the weather.
- Exponential fog from visibility.
- GPU rain streaks wrapped around the camera (no per-frame CPU work), stretched by the car's speed.
- Windshield droplets in the cockpit.
- Wet asphalt: darker, smoother, stronger reflections.
- A time-of-day reflection environment from the sky, regenerated only when the in-game hour moves by 45 minutes or more (normally never during a race), to avoid hitches.

**Night:**

- Your car has two real spotlights (shadows on High and Ultra).
- Remote cars get a cheap additive light pool on the road plus emissive head and tail lamps.
- Track lamps (emissive materials) brighten.
- Headlights switch on automatically at night, in fog, in heavy rain, and in dark overcast dusk.

## Graphics and performance

- **Presets** (Low/Medium/High/Ultra) control sun shadows (who casts and receives, map size and range), real headlight spot lights, reflections on the track, PBR or Lambert scenery, bloom, MSAA target, tree, scenery and detail draw distances, rain particle count and anisotropic filtering.
- **First launch:** the preset is guessed from the GPU name (`WEBGL_debug_renderer_info`). GTX 1650 and RX 570 get Medium; Iris Xe and AMD APUs get Low.
- **Resolution:** a scale slider, plus optional dynamic resolution (0.6–1.0, changes at most every 3 s, with hysteresis) to stay above ~45 fps.
- **Shadows:** one sun shadow map that follows the car and is snapped to texels. Cascades cost more draw calls than they give back on mid-range GPUs.
- **Culling:** the map is split into 320 m chunks, which three.js frustum-culls per mesh. Tree and scenery chunks are also distance-culled per preset.
- **Shader and texture warm-up** happens during loading: everything is made visible, every texture uploaded (`initTexture`), every program compiled (`compileAsync`), and one frame rendered, including shadow programs. Nothing compiles during the race.
- **Post-processing:** Low and Medium render straight to the natively multisampled canvas, with ACES tone mapping in the material shaders. High and Ultra add half-resolution bloom on a 4× MSAA half-float target.

### Cockpit glass and cabin fixes

- The Aston Martin's windscreen texture has the sun strip printed on it. From the seat it showed as a huge, fully lit, mirrored "MARTIN". Real ones read as a dark tinted band with faint reversed lettering, so your own car's glass is darkened while the camera is in the cockpit (`cockpitGlass` uniform). Face winding can't tell inside from outside, because several source models are mirrored; the camera position can. The chase view and other cars are unchanged.
- The BMW M4 Touring's cabin shell is an untextured light-grey material named `glassin`. It washed the cockpit view out white, so untextured opaque "glass" materials get a dark trim colour.
- The McLaren 650S's mirrored "BLANCPAIN" is printed on its roof-padding texture in the source model and is left as is.

### What the GPU profiling showed (`tools/e2e/profile.mjs`)

Measured in the real game on this machine's Radeon Vega (Ryzen 5000 iGPU, Iris-Xe class) at 1080p, through ANGLE/OpenGL, with the car parked on the grid looking down the pit straight. A synthetic three.js scene of similar size (680k triangles, 250 draws, shadowed sun light and an environment map) runs at 28 fps on the same GPU, which calibrates what it can do.

| Finding | Effect | Fix |
|---|---|---|
| Your car's two headlight **spot lights** are evaluated by every lit pixel, even at zero intensity | ~70% of the frame | Real spot lights only on High/Ultra; Low/Medium use a projected light pool on the road (as remote cars do) |
| **Environment map** on every material | ~2× | Reflections only on car materials; track surfaces get them on High/Ultra |
| Cockpit **glass** shaded as PBR layers covering the whole screen | ~20% | On Low/Medium it becomes a plain tint and the interior skips reflections |
| **Sun shadow sampling** on every surface | ~40% | Medium: only cars cast, only track and cars receive, 60 m range. Low: off |
| Every map material exported **double-sided** | ~15% | Opaque surfaces single-sided |
| Full PBR on scenery | small here, larger on weak GPUs | Lambert shading for everything but the road on Low/Medium |

Result on the iGPU at 1080p:

| Preset | Resolution | fps |
|---|---|---|
| Medium | 100% | 5 → ~16 (up to 41 in lighter views) |
| Low | 100% | ~25 |
| Low | 85% | ~35 |
| Low | 70% (what dynamic resolution settles on) | **~46** |

Those numbers were taken while Blender and texture encoders were also running. The final check (`node tools/e2e/smoke.mjs --gpu`, 8 s of driving at 1080p native on the same iGPU, machine otherwise idle):

| Preset | Average fps | 1% low |
|---|---|---|
| Low | **90** | 32 |
| Medium | **77** | 17 |
| High | 24 | — |

High is meant for discrete GPUs. A GTX 1650 or RX 570 is roughly 3–4× this iGPU, so Medium there should stay well above the 40–50 fps target. That is an extrapolation, not a measurement.

- **Auto-detection:** integrated GPUs (Intel Iris Xe/UHD, AMD Radeon/Vega APUs) start on Low; GTX/RX-class cards on Medium.
- **Long frames** on the iGPU are the renderer waiting for GPU command-buffer space. A Chrome trace shows it (`CommandBufferHelper::WaitForAvailableEntries`). Garbage collection maxes out at 13 ms, and no shader compiles during the race.

### Physics cost and CCD

Rapier's continuous collision detection (CCD) is **off**, for two reasons:
- **Speed lost:** against the track trimeshes it clamped every step's motion to a predicted "impact" with the road surface. At 200+ km/h the car covered only about half the distance its velocity said, a large hidden loss of speed that bot laps exposed (3:02 with CCD, 2:12 without, same car and line).
- **Cost:** it made each step about 30× more expensive (0.7 ms vs 0.02 ms per car).

At 120 Hz a car moves at most about 0.7 m per step, far less than its own size, so it can't tunnel through a wall. With 5 bots, physics costs 1.7 ms per frame instead of 24 ms.

## Testing and tooling

| Command | What it does |
|---|---|
| `pnpm test` | Vitest, 34 tests (see list below) |
| `pnpm tsx tools/sim/calibrate.ts [--write]` | Calibrates each car's drag area to its spec top speed |
| `pnpm loadtest` | 12 headless clients race a full 3-lap race against the real server: contested car lock, unique locks, synced countdown, server-validated laps, results; prints the free-tier request estimate |
| `pnpm tsx tools/sim/simtest.ts <car>` | Vehicle-dynamics numbers |
| `pnpm tsx tools/sim/ailap.ts <car>` | One AI lap on the real track per skill level; fails if a bot can't finish or needs more than two resets |
| `pnpm tsx tools/sim/setup.ts <car> [--only skidpad\|laps]` | Car setup variants: steady-state grip and balance on 60 m and 120 m circles, AI laps with tyre temperatures, hot pressures and fuel per lap |
| `pnpm tsx tools/sim/pitstop.ts [car] [--through] [--slot N] [--track id]` | A bot's pit stop on the real track: entry, box, crew, exit; fails if it doesn't get out |
| `node tools/e2e/rules.mjs [--bots 5]` | A solo weekend with every host rule on: your car on the AI, an incident for race control (yellow, FCY, safety car), pit stops, fuel, overlaps |
| `node tools/e2e/smoke.mjs [--gpu] [--bots N]` | Browser smoke test: Playwright Chromium (software WebGL, or the real GPU), from menu to race, optionally with bots; screenshots, fps and frame timings |

The unit tests cover:

- protocol round-trip and validation;
- quaternion compression;
- room codes and nicknames;
- clock-sync math;
- weather determinism;
- lap validation, shortcuts, teleports and reset rules;
- the qualifying format (out lap, best valid lap order, track-limit and reset invalidation);
- standings order;
- the car-lock race condition;
- host transfer, reconnection and late joiners;
- bots: host-only add/remove, free-car lock, and bot state packets accepted only from the host;
- the host's rules (`rules.test.ts`, `room.test.ts`): the pit window, mandatory stops judged from standing time, drive-throughs served or turned into time, race control's yellow → FCY → green and safety car escalation, overtaking under caution, the safety car's deterministic path, host-only rules and bot pit messages.

More tools: `pnpm tsx tools/sim/flatness.ts` (every ground layer under the road: bumps, steps and stacked surfaces per stretch; `--profile s0,s1,lat`, `--xprofile s,l0,l1`), `node tools/e2e/botrace.mjs [--bots 7] [--minutes 3] [--weather heavy_rain]` (bots in a real browser session: laps, resets, spins, offs, launch, overlapping cars), `node tools/e2e/cockpitlab.mjs [--cars 0,3]` (each car's cockpit from several eye positions), `node tools/e2e/lapviews.mjs` (the lap at driver height and from the air, with a z-fighting measure).

## Start bumping, flat ground and AI traffic (2026-10-18)

### "At the start the cars are bumping" / "the terrain is not flat"

- **Cause 1, the ground:** the painted lines and the grid-box bars are separate meshes laid 1–7 cm above the asphalt, and since the collision fix they are collidable (as asphalt, because the asphalt has gaps under some of them). On the start/finish straight every grid-box bar was a **6.7 cm ledge**, one every 16 m in each lane: a car leaving its box hit the bar 1.4 m ahead of its front wheels at once (a 39 m/s², 4 g heave spike in `ailap.ts`), and every car hopped every 16 m down the straight. Edge lines were 1.2 cm steps, and long painted slivers crossing crests floated up to 7 cm over the road (a bot's front wheels left the ground in the Veedol chicane at 85 km/h).
- **Fix** (`tools/asset-pipeline/flatten_layers.mjs`, called by the optimizer's collision step before simplification and the hole fill): a vertex of a ground surface that lies 3 mm–15 cm above another triangle of the *same* surface (with that lower surface continuing 2 cm around it in at least 6 of 8 directions, so the top of a real raised edge stays) is snapped down onto it; triangles that still float over one at 5 of 7 sample points are dropped. Kerbs over asphalt and road over the hole fill keep their real steps. 15,334 asphalt, 8,078 grass and 1,668 sand vertices snapped; 1,452 / 7,885 / 337 triangles dropped. The render meshes are unchanged (the raised paint is what keeps it from z-fighting).
- **Cause 2, the spawn:** cars were placed 5 cm above the grid point and dropped onto their springs during the countdown. `Vehicle.place()` now casts down and puts the car on the ground under it (grid, resets, bot resets); the session builds the ray-cast structure before placing.
- **Cause 3, the bots:** at the green light each AI car steered at full lock straight for the racing line, across the grid, through the cars still waiting in their boxes. Bots now hold the line they stand on and merge onto their racing line over 260 m (also after a reset).
- **Measured** (`tools/sim/flatness.ts` on the road surface; `ailap.ts` ride numbers, Porsche 992):

  | | before | after |
  |---|---|---|
  | Start/finish straight (5,000 → 260 m): steps over 1 cm, largest bump | ~650 steps, 6.2 cm | 0, 0.3 cm |
  | Whole lap: steps over 1 cm / stacked layers / median bump | 3,580 / 1.2 % / 0.9 cm | 2,219 / 0.5 % / 0.6 cm |
  | 50 m stretches with a bump over 3 cm | 22 of 105 | 9 of 105 |
  | Launch from the grid: largest heave in the first 6 s | 39 m/s² | 2.8 m/s² |
  | Lap: heave rms / max, wheel lift-offs | 1.84 / 58 m/s², 14 | 1.47 / 10 m/s², 2 |
  | Grid settle (`gridsettle.ts`): max vertical speed | 0.10–0.60 m/s | 0.12–0.18 m/s |

- **Left:** a 10 cm twist seam between two road pieces at 3,353 m (the cross-slope changes at a mesh border; near the crown, where the line crosses it, it is under 2 cm), the kerbs of the Mercedes Arena and the Veedol chicane (real raised kerbs), and the hole-fill edges beside the road at 4,600–4,900 m. The grass collision simplification (`SIMPLIFY_ERR`) was left alone: none of the remaining bumps over 3 cm is on simplified grass.

### AI traffic, the wet and spins

Found with `ailap.ts` (now `--laps`, `--wet`, `--slot`, spins and wall contacts) and in real browser sessions (`botrace.mjs`: 7–9 bots for 3–5 minutes, your car parked in its box):
- **Wet:** rear wet tyres ran away past 200 °C and bots spun 14–43 times a lap at wetness 0.5. Water on the track now cools the tyres (`TYRE_TEMP.wetCool`: up to 2.5× on a fully wet track, so wets sit near their 65 °C window and slicks stay cold in the rain, as in reality). The AI's grip estimate includes tyre temperature (`Vehicle.tyreGripAvg`, the weaker axle), and it keeps more in hand on a slippery track (0.8 grip → 7 % more margin).
- **Driving:** it eases to a balancing throttle instead of snapping it shut mid-corner (lift-off oversteer), squeezes the throttle on (0 → full in 0.25 s), backs off as the rear axle's slip angle passes 60 % of the tyre's peak, counter-steers once the rear lets go, trail-brakes (less brake with more lock, off the brake while sliding), and takes corners slower in another car's dirty air. A wrong-way bot resets after 3 s.
- **Lanes:** each bot's own lane offset (now ±0.9 m, was ±1.8 m) only applies on straights and moves back onto the racing line before a corner. A Ferrari 296 driving 1.8 m off the line through corners overheated its rear tyres and spun 34 times in 3 laps with the old AI.
- **Traffic:** a slow or parked car ahead (your car still in its box, a car that spun) made bots queue 12 m behind it and then reset. Now they pull out 3.6 m and pass when there is no corner within 150 m, keep that side while alongside, and otherwise follow about 10 m back (a car 0–3 m ahead used to be ignored, so bodies overlapped).
- **Results:** `ailap.ts`, 18 cars × dry / damp (0.6) / wet × skill 0.88 and 0.97 × 2 laps: no spins, resets, wall contacts or track-limit violations; flying laps 2:11.8 (McLaren 720S) to 2:24 (AMG ONE) at 0.97 in the dry, 2:26–2:40 fully wet. With lanes (grid slots 2 and 5), skill 0.97, dry and wet, 3 laps: 71 of 72 runs clean. Browser, heavy rain, 7 bots, 4 min: 10 spins, 4 offs and 1 reset before; 0 / 0 / 0 after. Dry, 9 bots, 5 min: no spins, offs or resets; overlapping car bodies 0–30 samples of ~1,100.
- **Pace** is unchanged (2:12–2:13 for the Porsche at 0.97 on a flying lap); the out lap is ~1 s slower because the bots now respect cold tyres. Robustness came first: the 2:07 quasi-steady limit and the ~1:54 real pole remain open.
- **Left:** at a forced skill of 0.97 the Ferrari 296 Challenge (more power, less grip) still overheats its rear tyres by the third lap and spins in some lanes. Bots still don't pit.

### Cockpit eye per car

- **Checked** every car from several eye positions (`cockpitlab.mjs`: one solo race per car, views side by side, wheel position and headroom printed) against what GT3 onboard (helmet) footage shows: the top of the wheel rim and the display in the lower third, the dash across, the windscreen clear, the roof or cage bar at the top edge, the A-pillar to the left.
- **Found:** the automatic raise (`autoSeat`, up to 14 cm so the road shows over the dash) had lifted the Audi and BMW M4 GT3 eyes 12 cm, the Audi's to 9 cm under the roof (the cage filled the view); the McLaren 650S eye sat 6 cm under the roof and ahead of its wheel; several eyes were 8 cm inboard of the wheel (Porsche, AMG, Ferrari, 720S); the Aston, 650S and BMW Touring eyes were too far forward to see a wheel. The Huracán EVO2 Iron Lynx and McLaren 720S LMGT3 were flagged "no interior", so a generated dash wheel was drawn over their real one. The Aston Martin's interior has no wheel rim (the column ends in a bare hub).
- **Fix:** `cars.config.json → pipeline.cockpitEye` per car (applied by `optimize.mjs`, and to `cars.json`; marked `tuned`, so there is no automatic raise), mostly 0.35–0.45 m behind and 0.25–0.30 m above the wheel centre and in line with it; cars with a low cage bar sit a little lower to keep it at the top edge. `pipeline.hasInterior` corrects the two cars above; `pipeline.steering` gives the Aston a generated GT3 wheel (rim, grips, display) that turns with the steering. The field of view stays 72° vertical (the Settings default); the seat height and position settings still offset the eye. This supersedes `pipeline.cockpitOffset` (still read by the Blender step).
- **Left:** the McLaren 720S's mirrored "BLANCPAIN" sun strip is part of its roof texture; the BMW M3 Touring's interior is one dark atlas.

### Render audit

`lapviews.mjs` (the lap every 100 m at driver height and every 400 m from the air, plus two renders 2 mm apart to catch z-fighting): no holes or z-fighting (at most 0.4 % of pixels change between the two renders, distant shimmer). Fixed: one grass material exported fully metallic (a dark mirror on High/Ultra), and the main racing asphalt (`asph_003`) at roughness 0.80 against 0.90 for the rest, which drew a wet-looking glare lobe down every straight towards the sun on a dry track. Not changed: darker new-asphalt patches (source model), sparse trees from the air (distance culling by preset).

Frame rate (`smoke.mjs --gpu --bots 5`, 1080p, this machine's iGPU, shared with another session): Medium 37.6 / 35.8 fps before, 36.0 / 33.3 after; High 13.5 / 13.1 before, 13.3 / 13.0 after: within run-to-run noise.

## Mobile app (2026-10-20)

The request: a real installable app for phones, while the website stays desktop-only, with an install button for phone visitors.

### Shape: Capacitor around the same game

- **One code base.** `apps/mobile` is a Capacitor 8 project (`app.apexghost.racing`, "APEX GHOST") that wraps the `apps/client` build. Everything app-specific in the client lives in `apps/client/src/mobile/*` and is switched on by `IS_APP` (`mobile/platform.ts`): the `app` Vite mode (`.env.app`: `VITE_APP=1`), the Capacitor bridge, or `?app=1` in dev (for Playwright).
- **Website:** unchanged on desktop except a small "Get the mobile app" button in the menu footer (a dialog with a QR code of the APK link and a download button). On a phone the website still refuses to run the game: the "Desktop only" page now has a big **Install the app** button (the APK) and a line about iOS.
- **Why Capacitor, not a PWA or a native rewrite:** the game is WebGL 2 + WASM (Rapier) + AudioWorklet, which the Android System WebView runs as Chrome does; a native port would be a second game. A PWA can't be "installed from a button" reliably on all Android browsers and still lives in the browser's chrome. Capacitor gives an APK with full-screen immersive mode, a locked landscape orientation, keep-screen-on and the back button.

### Assets: loaded from the website, cached on the phone

The `public/assets` folder is ~200 MB (cars 156 MB, maps 44 MB, sounds 5 MB). Bundling it would make a ~210 MB APK that can't be served from the Vercel site (the deploy is already near the limits) and that has to be re-downloaded for every code change.

Decision: the APK holds only the code, the Basis transcoder and the menu photos (~6 MB of web files; **9.2 MB APK**). Cars, maps, layouts and engine banks come from `https://apex-ghost-liard.vercel.app/assets/…` (`VITE_ASSET_BASE`; Vercel already answers with `Access-Control-Allow-Origin: *`). A player downloads only the car and map they use (~25-40 MB for a first race).

`mobile/assetCache.ts` keeps every downloaded file in Cache Storage: versioned files (`?v=` in the asset JSONs, i.e. models, collision, textures) are cache-first and old versions of the same file are pruned; the unversioned JSONs and engine banks are network-first with the cached copy as fallback. Result: after one race on a car and map, **solo offline** works without any network (the room logic already runs in the page, `net/localRoom.ts`). Trade-offs:

- the first race on a map needs a connection (and mobile data);
- the app reads the *live* website's car list and tracks. If the asset format changes, deploy the website first, then rebuild the APK (the same order as today for the server protocol);
- Google Fonts are not bundled: offline, the UI falls back to system fonts.

### Server

Unchanged. The Worker already sends `Access-Control-Allow-Origin: *` on the HTTP API, and WebSocket upgrades don't check `Origin`, so the app's origin (`https://localhost`, Capacitor's `androidScheme: https`) works as is. The app build points at `https://apex-ghost-server.ilmas.workers.dev`.

### Touch controls (`mobile/touchControls.ts`)

- **Hooked into the existing input path, not into the session.** Steering, throttle and brake write `touchInput` in `physics/input.ts`; `InputSmoother` merges it with the keys (max of pedals, keys win for steering), with the same throttle/brake swap when reversing. The buttons press the bound keys with synthetic `KeyboardEvent`s (gear up/down, manual/auto, look back, reset, pause, timing screen, handbrake, and Enter to skip the intro), so `session.ts` and `app.ts` needed no changes for driving. The overlay shows itself when a `.race-ui` is on screen (polled every 200 ms) and hides the driving controls in the intro, the pit box menu and spectator mode (which gets ◀ ▶ to change the watched car).
- **Safety at speed.** Touch values stay on the *keyboard* path (`Controls.digital = true`) but may be fractional: `KeyboardDriver.step` already treats its targets as numbers, so tilt and slide steering get the keyboard's rate limits, the speed-sensitive response (slower wheel and gamma 1.5 → 2.1 above 70 km/h) and, above all, the slip-based limit (±1 = ~82-95 % of the front tyres' peak slip, not full lock). The bots' analog path (`digital = false`, fraction of the mechanical lock) was not used: at 250 km/h a full tilt would be full lock, i.e. a spin.
- **Steering modes** (Settings → Touch controls, replacing the key bindings in the app): *Arrow buttons* (one pad, the left and right halves; a thumb can slide across; same targets as A/D), *Slide* (analog: drag from where the thumb lands, a third of the pad is full lock), *Tilt the phone* (accelerometer). Tilt uses `devicemotion` gravity rotated into screen axes with `screen.orientation.angle`, then the lean of the screen's horizontal axis, `atan2(sx, hypot(sy, z))`, which stays stable whether the phone is upright or tipped back; a light low-pass, a 1.5° dead zone, and full lock at 28° (adjustable 12-50°, plus an invert switch). In tilt mode the brake moves under the left thumb.
- **Layout:** pedals bottom-right (brake left of the tall throttle), steering bottom-left, gears (manual only) and handbrake above the pedals, a top bar with pause, timing (hold), look back (hold), reset and AUTO/MAN, arranged around the session clock. Button size and opacity are settings; short vibrations on taps (`VIBRATE` permission).
- **HUD:** only CSS under `html.mobile-app` (`mobile/mobile.css`): smaller corners, the track map moved up on the right, the car status and the timing tower stacked on the left above the steering pad, safe-area insets everywhere (`viewport-fit=cover`, the activity draws under the notch). Menus, lobby and dialogs get a denser type scale and scroll in a 360-412 px tall landscape screen. The desktop stylesheet is untouched.
- **Back button** (`@capacitor/app`): closes an open dialog, pauses a race, leaves a lobby or the results, and exits from the main menu.

### Phone graphics

The app replaces the *Low* preset in place (`mobile/appShell.ts`) and starts on it on first launch: render scale 0.9 of a 1.25 pixel-ratio cap (≈ 1050×470 on a 915×412 phone), car-only sun shadows on a 1024 map within 35 m, no AO, no bloom, no scenery PBR, the standard car model in the cockpit (`cockpitDetail: false`, not the high-detail interior: ~3-6 MB less to download and much less GPU memory), shorter tree/scenery/detail distances, 2× anisotropy, a 64 px reflection map, fewer rain drops, dynamic resolution on, TC high. *Medium* is retuned for flagship phones. Textures stay KTX2/Basis, which phones transcode to ASTC or ETC2, so they stay compressed in GPU memory.

### Distribution

- **APK on the website:** `apps/client/public/downloads/apex-ghost.apk`, served at `https://apex-ghost-liard.vercel.app/downloads/apex-ghost.apk` with the APK MIME type, `Content-Disposition: attachment` and no long-term caching (`vercel.json`). A GitHub release was not used: the repository is private, so its download links need a GitHub login. The APK is committed (9 MB) so a deploy from any checkout carries it.
- **Signing:** a 4096-bit RSA key in `~/.android-keys/apex-ghost-release.jks`, its passwords in `~/.android-keys/apex-ghost-release.properties` (both mode 600, outside the repository, never committed). `android/app/build.gradle` reads the properties file (or `APEX_KEYSTORE_PROPS`). **Back it up**: an update signed with another key can't be installed over the old app. `versionCode` is the UTC build hour (`yymmddHH`) so every build installs over the previous one.
- **minSdk 24 (Android 7)**, target/compile SDK 36. Requires OpenGL ES 3 (WebGL 2) and an up-to-date Android System WebView.
- **iOS:** `apps/mobile/ios` is generated (Swift Package Manager, icons and splash) but can't be built on this Linux machine: it needs a Mac with Xcode and an Apple developer account (and TestFlight or the App Store to distribute; sideloading isn't practical). The website says so.
- **Icon and splash:** generated from the favicon's red "A" chevron with a translucent ghost copy behind it, and the in-engine photo of the grid with the word mark (`apps/mobile/scripts/make-icons.mjs`).

### Not done / limits

- Not tested on a real phone. Tested in Playwright on a Pixel 7 landscape profile with touch events (`tools/e2e/mobile.mjs`), the built app bundle against the live website's assets, and the APK in an Android 14 emulator (software rendering).
- No gamepad support yet (the Gamepad API would work in the WebView).
- Pre-existing, not from this change: in a solo race the local room logs one "Malformed message." toast right after the countdown, on desktop as well (seen at 7c488cc).

## Nürburgring realism pass (2026-10-23)

Details, numbers and the remaining gaps are in `docs/TRACK_REALISM.md`.

- **Procedural forest instead of more source trees.** The source's trees are 878k triangles of a few hand-placed species, and they stop a few hundred metres from the track. The forest is placed from the satellite photo (dark and green is forest), so stands, clearings and field edges sit where they really are. Near trees are instanced 3D meshes; far ones are impostor cards baked at load from the same meshes, so the two always match. Total cost is 4–8 draw calls.
- **Road wear is one decal, not new textures.** A multiply-blend strip over the road follows the AI racing line and speed profile, so rubber and skid marks sit where cars really drive and brake. It costs 1 call and is tone-mapping neutral.
- **Nordschleife traced from the GP terrain.** The GP model's satellite terrain has a channel cut where the Nordschleife runs, so the shape is exact and needs no download. Heights come from the channel banks, with a grade clamp. Crests and Karussell banking are set by lap fraction in `maps/nordschleife.json`. OpenStreetMap + EU-DEM remains as `"source": "osm"`.
- **Base maps.** A map can extend another (`"baseMap"`). Its layouts reuse the base chunks, replace some (conformed terrain, trimmed hole fill, cut junction walls), and its collision includes the base's. The 24h layout is built this way rather than as a separate copy of the GP.
- **Generic signage.** Real sponsor logos and advertising in the GP source textures are redrawn as invented boards (`signage.mjs`, rules in the map JSON) at build time. The circuit's corner names stay; logos next to them go.
- **Hole-fill photo as KTX2.** It was a 2048² JPEG, which decodes to ~22 MB of GPU memory on every Nürburgring layout. Its geometry stays unquantised, because 14-bit steps over a 2 km mesh poke through the road.
- **Far barriers culled** (guard rails, tyre walls, pit wall beyond 0.9–3.5 km by preset). They are sub-pixel there, and on the 24h layout the whole GP is in view from the end of the Nordschleife.

## Known limitations

- Frame rate was measured only on this machine's integrated Radeon: 90 fps on Low and 77 fps on Medium at native 1080p. Medium's 1% lows (~17 fps) show occasional GPU stalls in heavy views on an iGPU, which is why integrated GPUs default to Low. The figures for GTX 1650 and RX 570 are extrapolated. Please check with the perf overlay (Settings → Performance overlay) on your machines; dynamic resolution keeps fps up if a GPU is slower than expected.
- The pit lane isn't part of the race route: the gates are as wide as the track plus run-off. Driving through the pits misses a gate, so you have to rejoin the track behind it. There are no pit stops anyway.
- `lamborghini_huracan_gt3_evo` has no textures in its source, so it is white, and its rear wheels are the generic fallback.
- Some source cars have no separate steering-wheel mesh: 8 of 18 keep a static modelled wheel in the interior.
- A start after 21:00 is a dusk/night race. Lighting was raised so the track stays readable, and headlights and track lamps help.
- Bots run on the host's computer, so a slow host makes for slower bot updates for everyone (about 0.1 ms of CPU per bot per physics step).
- The pit lanes are traced roughly: a bot can still catch a kerb or ledge at the Nürburgring's and Zandvoort's entries and is then moved a few metres along the lane after 2.5 s (`tools/sim/pitstop.ts` shows where).
- `tools/sim/ailap.ts --track nurburgring_short` does not complete a lap (27 resets, the same before the 2026-10-24 changes); not looked into yet.

## Game controller support (website)

- Gamepad API, "standard" mapping (Xbox, PlayStation, Switch Pro, most USB pads). It plugs into the existing
  input path like the touch controls: analog values in `padInput`, buttons as synthetic key presses of the bound
  keys, so rebinding the keys also moves the pad's buttons to the new keys.
- Layout: RT/LT throttle/brake, left stick steer, A handbrake (and skip intro), RB/B shift up, LB/X shift down,
  Y/R3 look back, right stick look left/right, D-pad ↑ reset / ↓ gearbox, View timing, Menu pause. While
  spectating, LB/RB or ←/→ change car.
- Menus are driven with the pad too: D-pad / stick moves the focus spatially, A presses, B = Esc, ←/→ change a
  dropdown or slider.
- Steering uses a separate analog profile in the physics-step filter (fast rate limit, slip-based limit, no double
  curve, near-direct triggers). Research and numbers: docs/CONTROLLER_STEERING_RESEARCH.md. Tunable in
  Settings → Controller (curve, steering speed, speed sensitivity, dead zone, brake curve, vibration).
- Controllers the browser reports without the standard layout (e.g. Switch Pro clones on Linux: 14 buttons in kernel
  order, D-pad on a hat, digital ZL/ZR) go through input/padMap.ts: the player's own layout from Settings →
  Controller → "Set up buttons…" (learned per pad, buttons or axes, triggers resting at −1 included) wins, then the
  browser's standard layout, then a built-in Switch Pro-on-Linux layout, then raw indices. The live view in the same
  section shows what the browser reads. The pad in use is the plausible one (sticks + ≥ 6 buttons) touched last, so
  a keyboard's "joystick" interface (listed by browsers on Linux) never steals the input.

## Outside driving cameras

- "Change camera" (V, rebindable; pad L3 or D-pad →; CAM in the app) cycles cockpit → chase → far chase; the choice
  is saved. The chase camera trails the car's heading with a short lag (5.4 m / 1.85 m up; far 8.2 m / 2.7 m), leans
  35 % towards the direction of travel in a slide, pulls back up to 0.7–1 m and widens the FOV by 7° towards
  250 km/h, smooths its height against kerbs, and looks back from ahead of the car while Look back is held.
  The windscreen rain/crack overlay and the drawn dash (cars without an interior) are cockpit-only.

## Zandvoort ground: bouncing and "crashes for no reason" (2026-10-23)

- **Report:** "the cars bounce, the surface on many points is not flat and cars crash with no reason".
- **Measured** (`tools/sim/ailap.ts --track zandvoort`, Porsche 992): heave 81–91 m/s² (8–9 g) at 884–957 m, 351–504 wheel lift-offs a lap (the Nürburgring: 2). A render-vs-collision scan found the collision 0.2–0.75 m under the visible road in 1,736 samples, almost all in the two banked corners (Hugenholtz 800–1,000 m, Arie Luyendyk 3,700–4,100 m), and 4–15 cm under it in 46k more. No invisible walls: the walls inside the track limits (Tarzan, pit entry and exit) are the drawn pit-lane barriers.
- **Cause:** Zandvoort's road is stacked. The run-off and road base (`asph_zv96`) runs under everything; the racing surface (`zv61`), rubbered strips (`zv60`), edge lines and kerbs sit 1.5–3 cm above it (render offsets against z-fighting), and the banked new asphalt (`zv42`) crosses the racing surface ~1 cm apart. The raw collision has one mesh per surface, so `flatten_layers.mjs` had to guess which layer was paint. It snapped the racing surface down only where the base ran on under it (steps up to 15 cm), and where two layers crossed each one "floated over" the other and both were dropped: 1.5 m holes in the banking that a wheel fell into, and a car pitching into the edge of the road looks like a crash.
- **Fix:**
  - `flatten_layers.mjs` drops a triangle only where kept ground stays under all of it, one at a time, so it can never open a hole. It also takes an optional per-triangle overlay flag: only overlays move.
  - `tools/asset-pipeline/road_collision.mjs` rebuilds the asphalt and kerb collision from the render chunks, where the materials are known (`maps/zandvoort.json → roadCollisionFromRender`). Pieces of one material overlapping a few cm (seams, kerbs laid over themselves) become one surface first; then the overlays (`lines`, `asph_zv60`, `asph_zv61`) are laid onto the road under them; real road layers (the banking over the old road) stay exactly as drawn. Grass, gravel, walls and the hole fill are unchanged. `optimize.mjs` does the same when the map is rebuilt; standalone it repairs the shipped `collision.apxc` and bumps its `?v=`.
  - Only the lines as overlays (the racing surface kept 3 cm proud of the base) was tried too: no holes and the wheels exactly on the drawn road, but 1.5–3 cm lips at every layer edge (26 m/s² leaving the grid). Laying the racing surface's skin onto the base gives the smoother ride; the wheels then sit 2–4 cm under the drawn racing surface, as they already did before (0.4 % of road samples more than 8 cm).
- **Result:**

  | | before | after |
  |---|---|---|
  | Collision > 15 cm under the visible road | 1,736 samples | 10 |
  | Heave max, Porsche (skill 0.88 / 0.97) | 81 / 91 m/s² | 26 / 29 m/s² |
  | Heave rms | 3.3 / 3.5 m/s² | 2.5 / 2.6 m/s² |
  | Wheel lift-offs a lap | 351 / 504 | 115 / 109 |
  | Launch from the grid, max heave | 7.5 m/s² | 4.3 m/s² |

  Porsche, Ferrari 296 Challenge and McLaren 720S LMGT3 Evo, 3 laps each, and the Porsche in the wet (0.8): no resets, wall contacts or track-limit violations. The Ferrari at skill 0.97 still spins on lap 3 with overheated rear tyres, as before on both circuits. Grid settle: every slot within 0.02 m, no bounce. `holes.ts`: the same five single-point hairline cracks as before.
- **Left:** a 7–10 cm kink in the source mesh at the entry to Arie Luyendyk (3,764 m, also in the old collision) still gives a 3–5 g jolt there at ~80 km/h, and the crest at 1,284 m about 2.7 g at 184 km/h. Fixing those means reshaping the track model, not the collision.

## Loading a full grid (2026-10-23)

- **Report:** with 9 people in the same race, loading takes a long time and often never finishes or crashes. The game should take any number of players; in practice fewer than 10 at once.
- **Measured** (`solo` with 8 bots, i.e. the same 9 cars every player loads; Medium, 25 Mbit/s and a 4× slower CPU in Chromium): a player downloads **74 MB** before the start: the map 27 MB, their own cockpit model 8 MB, and the other 8 cars 37 MB, of which **25 MB is the other cars' LOD0**, the cockpit-grade model drawn only within 18 m. 30 s to the start (the server starts the countdown without anyone not loaded after 45 s, so 10 Mbit/s is already too slow). With 3 cars: 44 MB, 21 s.
- **Why it failed instead of just being slow:**
  - no download was retried: one dropped connection or server hiccup in any of the ~30 files rejected the whole load ("Could not load the race"), and the more cars, the more files;
  - every loader cached its promise before it finished and never forgot a failure, so after one, every later session in that tab (the race after qualifying, a rematch) failed at once until the page was reloaded. The track list even cached its failure as an empty list, so a layout could silently fall back to the GP.
- **Fix:**
  - downloads are retried 3 times (0.6 s, 1.8 s, 4 s apart) on network errors and 5xx/408/429; a 404 still fails at once. The progress bar winds back. JSON files (car list, track list, layouts) go through the same path. Failed loads are forgotten, so the next attempt really tries again; without the track list a chosen layout is an error, never another circuit.
  - other cars load their two light levels only (LOD1 + LOD2, ~30 % of a car); their LOD0 streams in after the player has reported loaded, during the intro and countdown, nearest grid slots first, with textures uploaded and shaders compiled before it is shown (`CarVisual.addDetailLevel`). A car whose LOD0 fails stays on LOD1. Low quality and the phone app never load other cars' LOD0 (`QualityConfig.remoteDetail`), which also saves GPU memory.
- **Result** (9 cars):

  | | before | after |
  |---|---|---|
  | Downloaded before the start (Medium) | 74 MB | 48 MB |
  | Time to the start (Medium, 25 Mbit/s, 4× CPU) | 29.6 s | 21.1 s |
  | Low: download / JS heap / textures | 74 MB / 324 MB / 729 | 46 MB / 234 MB / 580 |
  | Other cars with LOD0 25 s after the start (Medium) | 8 of 8 | 8 of 8 |
  | Three car files reset mid-download | load fails | loads (retried) |

- **Left:** the map (27 MB) and your own cockpit model are still loaded up front. Parsed car models stay cached for the tab's life (fast race after qualifying), so a long evening with many different cars grows memory. The 45 s load timeout is unchanged.

## Car realism, temperature and tyres (2026-10-23)

- **Report:** "some cars heat their tyres way too quickly or don't steer well, others are really nice; make everything as real as possible", including air temperature, tyre temperature and performance.
- **Finding** (details, real data and sources: `docs/REALISM_RESEARCH.md` §6): partly true. The Ferrari 296 Challenge, the AMG ONE and the BMW M3 Touring had been handicapped with invented values (low tyre grip, little downforce, capped power, extra weight) and steered 13–24 % worse; the Ferrari cooked its rear tyres. Every car ran its fronts ~19 °C colder than its rears. The other GT3s were within ~5 % of each other.
- **Cars** (`tools/asset-pipeline/cars.config.json`, applied with `node tools/asset-pipeline/car_specs.mjs`, drag from `calibrate.ts --write`):
  - weights from SRO's 2024 BoP sheet + an 80 kg driver + 30 kg fuel; torque curves set to BoP-typical power, and the shown power is the curve's peak (`powerKw` used to be a number the physics never read); turbo or naturally aspirated per engine; rev limits from the BoP boost tables;
  - GT3 downforce ×1.35 (≈ 3.0–3.3 m²) **[estimate]**, above the Ferrari 296 Challenge's published 2.9 m²;
  - Ferrari 296 Challenge: its real 515 kW / 740 Nm, 7-speed dual-clutch, 2.9 m², carbon brakes; its tyre grip (1.68) is calibrated so it laps ~2 % slower than the GT3s, as Ferrari says the 296 GT3 is faster;
  - AMG ONE: the real 782 kW hybrid, four-wheel drive, 1,695 kg + driver, road tyres (grip estimate 1.72), carbon brakes; it is now about as fast as the quickest GT3 at the GP;
  - BMW M3 Touring: the M4 GT3 EVO's package (as BMW built it), slightly higher centre of gravity;
  - the lobby shows engine, gearbox and team or livery (`info` in cars.json); weight is labelled as with the driver.
- **Temperature** (`temperatures()`, shared, so every client agrees and the lobby shows it): air from each circuit's monthly climate, time of day, cloud, rain and a seeded day anomaly; track = air + up to ~20 °C of sun on dry asphalt; air density from altitude and temperature. It feeds drag, downforce, engine power (`engineAirScale`: NA fully, turbo/hybrid by √), tyres and brakes, and the bots' and the racing line's speed profiles. The forecast and the loading screen show air / track °C.
- **Tyres** (`TYRE_TEMP` in `vehicle.ts`): carcass-flex heat (force × speed), extra front cornering heat for camber and scrub (×1.7), conduction with the track (50 W/K); a working window of ±6 °C with no loss, then up to −12 % when far too cold and −10 % when far too hot (was −7 % either way); the compound optima moved 5 °C down (Medium 85 °C; ACC's DHF reference is 80–90 °C). Swept with `ailap.ts` (`TYRE_TEMP_JSON`, `CAR_SPECS_JSON`, `--air`, `--track-temp`, `--rho`, `HEATLOG=1`).
- **Brakes:** carbon-ceramic discs fade from 1,000 °C instead of 700 °C (`carbonBrakes`).
- **Result:** GT3 tyres 79–90 °C front / 81–89 °C rear on flying laps, peaks ≤ 100 °C; ±12 °C between a cold and a hot day; a cold day costs 2.7 s on the out lap. Every car and both circuits, dry and wet, in real air: no spins, resets or track-limit violations.
- **Left:** GT3 downforce, the ONE's tyre grip and aero, and the M3 Touring's weight are estimates; the game's laps are still ~15 % slower than real poles (track widths and bot margins, see §5 of the research notes).

## Map look: haze, grass, gravel, crowd, pit boxes (2026-10-23)

- **Milky High/Ultra:** the bloom threshold (0.92) is in linear HDR, where a clear sky is 1.5–3, so the whole sky bloomed into a veil (brightness 205 against 164 on Medium, half the contrast). Not the ambient occlusion. Threshold 4: only the sun, headlights and floodlights glow.
- **Grass:** 3D tufts beside the track (`game/grassTufts.ts`): the ground is sampled with the wheels' ray casts on a 1 m grid 0.6–9 m past the edge, ~5 short tufts per m² (fewer on the 24 km layout, at most 600k), drawn within 26/38/50 m (Medium/High/Ultra; 18 m on phone Medium; off on Low) from one instanced mesh refilled every 3 m. Both windings, front faces only: with double-sided cards half of them went dark. The ground tile's blade detail is stronger too.
- **Gravel and sand:** a pebble detail tile (0.3 m and 1.25 m) instead of the paving one.
- **Crowd** (`game/crowd.ts`): ~24,000 spectators on the Nürburgring's stands and spectator banks (sloped faces of the seating materials that face the track, 68 % of the seats), one instanced draw call; half on Low, 30–60 % on phones. Zandvoort's model has no grandstand material to find, so it has none yet.
- **Pit boxes:** the service zone covered only the first 75 m of a 300 m garage row (Zandvoort: partly past its garages). It now spans the whole row (Nürburgring lap 5–300 m, Zandvoort 75–230 m, measured from the garage meshes), with a box painted in front of every garage (12.5 m), the driver's own box in yellow with their name above it (grid slots spread along the row), and service in any box.

## Race rules, car setup depth and new cars (2026-10-24)

- **Asked for:** the cars in `CARS-MODELS/`; a host option for car contact; GT World Challenge's mandatory pit stop with a driver change and endurance refuelling (host's choice); race control with safety car, full-course yellow, flags (blue for lapped cars) and drive-throughs (host's choice); tyre pressures, ride height, anti-roll bars and dampers.
- **New cars** (8 downloads, GLB and OBJ: `run.mjs` reads `CARS-MODELS/extracted/<id>/`, `convert_car.py` imports glTF/OBJ as well as USD): Lexus RC F GT3, Chevrolet Corvette Z06 GT3.R (AWA #13), Ferrari 296 GT3 (Verstappen.com Racing), Ford Mustang GT3, Lamborghini Temerario GT3, BMW M4 GT3 EVO (2026) ×2 liveries, and the Aston Martin Vantage safety car (`role: 'safety'`: not in the car list, never locked). 25 cars to drive. Specs and drag as for the others (`calibrate.ts --write`). Downloads whose livery was a loose file (Corvette) or with no material library (the safety car's OBJ) get `pipeline.materials` overrides: a material-name regex → texture or colour, metallic, roughness. `optimize.mjs` keeps the shipped cars whose sources aren't on this machine, so new cars can be added alone.
- **Rules** (`RaceRules` in the room snapshot and the race setup, host only, in the lobby; protocol 7). All off is the old game.
  - **Contact:** each client simulates its own car; the others are kinematic boxes (`kinematicCar`) moved every physics step to where that car is *now* (sampled without the 150 ms interpolation delay and extrapolated within the step), so the box is where you see the car. The host's bots are real vehicles that collide with everything. Car-to-car hits damage like walls at 0.6× (a box that can't give way hits harder than a car would). Cars are drawn solid, not faded.
  - **Mandatory stop** (GT World Challenge Sprint: one stop with a driver change in a window from 25 to 35 min of 60): by laps, the stop must start on a lap from 40 % to 60 % of the race (`pitWindowLaps`: 3 laps → 1–2, 5 → 2–3, 10 → 4–6, 15 → 6–9), never on the last lap, and the car must stand 20 s in its box (the driver change; the crew changes tyres meanwhile). The server judges it from the car's own positions (time below 1 m/s in the lane). No stop: +90 s (the real rule disqualifies).
  - **Fuel:** the engine burns its work over 31 % efficiency (petrol 32 MJ/l) plus idling: **3.3 l a lap** at the Nürburgring GP (`tools/sim/setup.ts`), so a 120 l tank lasts ~36 laps, about the hour a real GT3 stint lasts. The car's mass follows the fuel (0.745 kg/l, the listed race weight includes 50 l). Each driver picks a fuel load in the briefing (with the laps it gives and what the race needs); empty = no drive. Refuelling at 2.7 l/s (a full tank in the 44 s SRO's endurance races require), before any other work (no tyres while fuel flows); the driver change happens meanwhile.
  - **Race control** (`raceControl.ts`, server-side over the positions it already validates): a car standing on the track → yellow flag from 250 m before it; still there after 12 s → **full-course yellow**: 80 km/h after a 10 s warning (SRO's procedure; applied by the car's limiter, as the pit limiter is), no overtaking from the announcement; **safety car** when it lasts 40 s, when two cars are stopped or one is badly damaged (≥ 60 % on a zone). The safety car is deterministic: deployed 250 m ahead of the leader at a time `t0`, it drives a speed profile round the centreline (150 km/h top, 8 m/s² in corners), so every client draws it at the same place from `t0` alone (`safetyCarAt`). It goes in (into the pit lane entry) when the track has been clear for 5 s and it has been out 75 s; green when the leader crosses the line. Overtaking under yellow, FCY or the safety car (a car slower than 12 m/s may be passed), or passing the safety car: a drive-through unless the place is given back within 8 s; rejoining from the pit exit is not an overtake. Blue flag for a car with one a lap up within 80 m behind it; 25 s of it: a drive-through. Drive-throughs are served by driving through the pit lane without stopping, within 3 laps; later they become time (the lane's cost, ~33 s at the Nürburgring, +10 s), and in the last 3 laps they are time at once. Qualifying shows the yellow flags only.
  - **Bots** follow the rules: they queue behind the safety car, don't pass under a caution, slow for the FCY, make their mandatory stop on a lap spread over the window, refuel when the tank won't reach the flag, serve their drive-throughs; they drive the pit lane's traced centre line (`AiDriver.pitPath`), stop at their own box and wait for the crew (`serviceTime`, as for a player). The host reports their pit in / out (`pit` with an `id`). Getting them in took `tools/sim/pitstop.ts`: following the trace at the 60 km/h limit they clipped the end of the Nürburgring's pit wall (the trace jumps 6 m sideways in 2 m where the lane leaves the track) and ran on the track side of it until it stopped them; and standing on full brake in the box engaged reverse, so they backed out. Now: 30 km/h into the entry, the car's body ignores the circuit's walls while in the lane (walls are their own collision group; the ground still holds it), 60 % brake in the box, and a bot held up for 2.5 s in the lane is put back on the lane's line a few metres on.
- **Found on the way:** a race pit stop never completed the lap it crossed the line on (the server and the local mirror called `pitOut` without the time), so a stop cost a lap in the standings. Fixed. And a session that ended on the last car's packet or pit message (not on a timer tick) never scheduled what came next: the race after qualifying waited for whatever alarm was already set, up to the 4 min flag grace, instead of loading 20 s after the results. `endRace` schedules the next tick now (test in `room.test.ts`). With pit stops in the race, the flat minute the others got after the winner finished (`FINISH_TIMEOUT_MS`) cut off every car that had stopped: a Nürburgring lap takes over two minutes. They now get 1.3 of the winner's average lap, a minute at least (`finishGraceMs`). And a stop of exactly the driver change's 20 s measured a little short from the 50 ms position samples (the car rolls into its box), so the server allows 1.5 s. Last, since every pass through the pit lane completes a race lap (the lane runs past the line), pit in / out messages could be spammed for free laps (a bot put back onto its lane's line did it by accident: it "finished" a 3-lap race in under 4 minutes). The server now takes a pit entry only near the lane's entry and a lap through the pits only when the car comes out at its exit; bots report in / out from their AI's pit state.
- **Car setup depth** (briefing → "Advanced setup", per axle; `carSetup.ts`, `VehicleSetup` in `vehicle.ts`):
  - **Tyre pressures:** set cold; the hot pressure follows the gas law with the tyre's temperature. Target 29 psi hot (Pirelli's GT3 2.00 bar; at least 1.40 bar cold). Off target: −5 % grip at ±3 psi (quadratic, at most −10 %); under-inflated tyres flex more (heat × (29/p)^1.5) and respond more slowly (cornering stiffness × (p/29)^0.35). By default the crew sets the cold pressure that reaches 29 psi at the compound's working temperature in today's air (22.5 psi at 20 °C).
  - **Ride height** ±10 mm: −10 mm = +3.5 % downforce, a lower centre of mass, 10 mm less travel before the bump stop; rear higher than front moves the aero balance forward (3 % per 10 mm).
  - **Anti-roll bars** 7 clicks (×0.55 … ×1.6), **dampers** bump and rebound 7 clicks (±30 %).
- **Measured** (`tools/sim/setup.ts`, Porsche 992, medium tyres):

  | Setup | 60 m circle | 120 m circle | Nürburgring lap (AI 0.97) | Tyres F/R | Hot psi F/R |
  |---|---|---|---|---|---|
  | baseline (crew pressures) | 1.67 g, understeer +1.20° | 1.61 g, +0.74° | 2:14.57 | 77/87 °C | 28.0/29.2 |
  | −3 psi | 1.69 g | 1.61 g | 2:15.07 | 83/92 °C | 25.2/26.2 |
  | +3 psi | 1.63 g | 1.55 g | 2:15.79 | 80/92 °C | 31.9/33.4 |
  | ride −10 mm | 1.69 g | 1.61 g | 2:14.41 | 77/87 °C | |
  | ride +10 mm | 1.64 g | 1.59 g | 2:14.72 | 77/87 °C | |
  | ARB front 7 / rear 1 | 1.64 g, +1.58° | 1.59 g, +0.73° | 2:14.57 | 78/87 °C | |
  | ARB front 1 / rear 7 | 1.73 g, +1.37° | 1.59 g, +0.35° | 2:14.62 | 77/88 °C | |

  The pressure model is neutral at the crew's pressures: the AI's lap is 2:14.195 against 2:14.185 before it, tyres within 1 °C. Dampers change nothing on a steady circle and little on the AI's lap (± 0.06 s); they matter over kerbs and bumps.
- **In the browser** (`tools/e2e/rules.mjs`: solo, all four rules, 5 bots, a 3-lap race, your car on the AI and parked from 50 s to 120 s): yellow flag → FCY at 64 s → safety car at 104 s (still stopped after 40 s) → "in this lap" at 179 s → green at the line at 368 s; under the FCY's limit the fastest car did 80 km/h; all six made their mandatory stop (yours through the pit menu: 3 l of fuel and the driver change); all classified, winner 8:21; three bots got drive-throughs late in the race, turned into +33 s; car bodies overlapped in 17 of 2,289 samples (bumping in the queue).

## Leaving a race, cockpit cameras, pit boxes, Zandvoort's pit lane, the safety car (2026-10-25)

- **Report:** "when clicking leave game it bugs". **Cause:** "Leave race" in the pause menu went back to the menu but left the pause menu on top of it, so the menu took no clicks. **Fix:** the menu clears whatever the race left (pause menu, countdown). Checked in the browser: leave, then a new solo race starts.
- **Report:** "the default camera should be the cockpit, check all the cockpit cameras". The default already is the cockpit (`DEFAULT_SETTINGS.camera`). Every car's view was photographed from the seat: the new cars' eyes, placed by the converter's search, were up to 69 cm behind or 8 cm beside the steering wheel (the Ferrari 296 GT3 looked into a body panel, the Lexus into the seat). The hand-tuned cars sit 0.23–0.30 m above and 0.36–0.46 m behind the wheel's centre, in line with it; the seven new cars now use that (0.25 m up, 0.42 m back: `pipeline.cockpitEye`, which `car_specs.mjs` now applies without converting the model again). The BMW M3 Touring's eye moved 9 cm back and 3 cm up (it sat on top of the wheel). The Corvette download's interior was untextured light grey: its roll cage, trim and mechanical parts get colours (`pipeline.materials`).
- **Report:** "the boxes are way too bad, some are in the middle of the road". **Cause:** the boxes were drawn on the traced lane line, which runs nearer the pit wall than the garages (Nürburgring: 6 m from the wall, 11 m from the garages; Zandvoort: 8 m and 5 m), so they sat in the fast lane. **Fix:** each box is measured once against the walls across the lane (the garage fronts: `PitLaneMonitor.measureBoxes`, ray casts on the walls' collision group) and drawn in front of its garage, 0.8 m off it; the box test (pit menu) and the bots' stopping point follow; thin front and back lines instead of 2.5 m blocks; a line between the fast lane and the working lane. Bots stop within ~1 m of the box centre (`tools/sim/pitstop.ts`).
- **Report:** "improve the pit lane on Zandvoort". Its lane was drawn in a near-white flat tint of the asphalt material the racing surface shares (so it could not be recoloured). It gets its own surface (`PitLaneMonitor.buildSurface`): grey asphalt with a fine grain from the pit wall to the garages (both edges measured), 3 cm over the model's road (over its painted lane lines, which our markings replace; at 1.5 cm broken bits of them showed through).
- **Report:** "I don't see the safety car". It only came out when an incident lasted (race control on, in a race): in most races it never appeared. It now waits at the end of the pit lane in every race with race control, as at a real race, and drives out from there; on the minimap it is an orange dot while it leads the field.
- **Report:** "the bots don't start moving after some seconds" at the start of qualifying. They left one at a time 2.5 s apart (the last of 11 waited 27 s); now 1 s apart.

## The 24h Nordschleife rebuilt from OpenStreetMap (2026-10-25)

- **Report:** "the 3D model of the 25 km Nürburgring is not correctly traced, it has so many issues, like the map below the terrain". The old layout traced the channel the GP map's terrain leaves for the Nordschleife; that channel is approximate (up to tens of metres off the real road), and the road and terrain disagreed along it.
- **Trace:** OpenStreetMap raceways (`"source": "osm"`), aligned to the GP lap line by ICP (median 2.9 m), heights from EU-DEM 25 m (opentopodata, cached). OSM maps the Nordschleife as ~50 one-way ways named after corners, so the builder chains them head to tail in the racing direction (named way first at forks; sprint circuit, pit lanes, rallycross and other link roads excluded). The chain starts on the real 24h link road off the GP after the NGK chicane ("Anbindung zur Nordschleife", `osmStart`) and ends on the one back onto the start straight ("Anbindung zum GP Kurs", `osmEnd`); both join the T13 straight mid-way, so a way can be entered or left at an inner node. *Why:* starting at the end of the T13 straight (first attempt) made the connector run round the Coca-Cola curve and double back: a 55° kink in 5 m. The OSM route relation "Nürburgring" (106840) confirmed the link roads. Lap: 25.88 km (GP 0–4838 m + Nordschleife 20.81 km + GP 4962–5202 m); the real 24h lap is 25.378 km because it bypasses the Mercedes Arena ("Variante 24h-Rennen"), which ours keeps.
- **Terrain under and over the road:**
  - corridor ground belongs to the stretch it was built for (`owned`): where two stretches pass close at different heights, one stretch's corridor made a roof 20–24 m over the other;
  - after conforming the GP terrain, a last pass casts rays across the road and pulls any terrain face above it 0.3 m under it (0.7 m pokes at Pflanzgarten);
  - gaps enclosed by the GP terrain (its old channel, where the old and new lines differ: sky showing through, 184 ha) get a 12 m grid patch with heights and photo UVs from the terrain around, then refined and conformed like the rest. The GP's ground counts as cover only where optimize keeps it, and the patch stays 0.3 m under the GP's paved ground;
  - optimize simplified the grass collision by a share of the mesh's size (0.00004 × 7 km = 0.28 m on this map, nearly the 0.3 m the ground lies under the road): grass crossed the asphalt by up to 10 cm (wheels on grass, spins at 13.8 and 14.1 km). Now capped at 8 cm (`SIMPLIFY_MAX_M`); the collision file grew from 6.7 to 7.6 MB gzipped.
- **Junctions:**
  - heights where the road meets the GP come from the GP's asphalt there, not its lap line (off by ~1 m in places);
  - near the GP the road follows the GP's ground as optimize keeps it (`GP_KEPT`, the same rule as `newRoadTest`): its asphalt and kerbs, and its other ground except where it is nearer the new road than the GP lap. That other ground is mostly the GP's own fill across the old channel, up to 5 m above the real terrain; following it lifted the road 3.4 m at Hatzenbogen and set it down in a 0.3 m shelf that threw cars at 185 km/h;
  - the road follows that ground up and down (a normalised local average of the difference, faded over ~50 m where it ends), instead of a lower bound applied four times in a loop, which piled up and left the last metres before the return 1.8 m above the GP's asphalt;
  - the walk follows the ground under the middle of the road (the highest point across had it climb a bank: +1.8 m); new-road quads are dropped over the GP's asphalt only when their centre and edge midpoints are on it too (a gap in the road at the exit); the junction raster has exact triangle edges (a bank's big triangles lifted the road's edge 0.6 m).
- **Beside the road near the GP:** the builder leaves out its own lines, kerbs, verges and armco where the GP's are; that was measured to the GP's lap line (120 m), and Hatzenbogen, 50–90 m from the GP's back straight, was left bare between terrain banks. Now measured to the GP's paved ground (`gpPavedClearM`, 30 m: 237 m of the path, at the two link roads). The GP's own trees lined its old channel and stood 2.5 m from the new road there (photo-textured walls in the driver's view): optimize removes whole trees (connected pieces) within 14 m of the new road (`treeClearM`) from copies of the 4 touched tree chunks (1,068 trees, `map_trees_0.glb`, 0.5 MB).
- **Terrain showing through the verges:** optimize wrote every map mesh with 14-bit positions; quantisation is per mesh, and the Nordschleife's conformed terrain is one 7 km mesh: 0.43 m steps, more than the 0.3 m it lies under the road, so it came up through the verges and edge lines in places (the collision, written separately, was fine). Meshes whose 14-bit step would exceed 10 cm now get 16-bit positions (0.11 m): `map_terrain.glb` 4.9 → 5.8 MB; the road and scenery chunks (~1 km each) are unchanged.
- **Forest:** OSM woods (`natural=wood`, `landuse=forest`, 397 rings, 27.9 km²) count as forest even where the photo is missing; trees keep 10 m from the track (`forestTrackGapM`). 580k trees.
- **Checks:** a collision scan every 2 m across the road finds no ground above the asphalt and no step on the Nordschleife itself beyond kerb edges (~10 cm); nothing is missing within 25 m of the road except a few single samples. Bot lap (Porsche 992 GT3 R, skill 0.95): old layout 9:56, 1 reset, 51 wall contacts; first OSM build 12:06, 7 resets, 859 wall contacts; now 10:49–11:42 with 1–4 resets (runs differ a lot). The quasi-steady lap on the racing line went from 7:56 to 9:25: the old trace cut the corners (5,437° of turning against 6,774°).
- **Not done:** the rear tyres overheat (140–200 °C) and wear to 90–100 % in one bot lap here, on the old layout too: the tyre model on a 25 km lap, not the map. The GP's own lap line is ~1 m off its asphalt before the exit (it is the GP layout's data).
- `unpack_glb.mjs` (new): a published GLB back into a plain one Blender can import (meshopt decoded, dequantised, KTX2/WebP to PNG), for rebuilding the Nordschleife without the GP map's intermediates.

## Switching tabs, tyre temperatures, the safety car (2026-10-26)

- **Report:** "when you switch tabs in the middle of the game you stop seeing other players moving after switching back". **Cause:** coming back to the tab re-runs the clock sync (`Connection.resync`), which cleared its samples; with none, `serverNow()` read the pong-based offset as if it were the welcome's `Date`-based one and added `Date.now() − performance.now()`: the clock ran ~55 years ahead until the first pong (one round trip). The state packets decoded in that window got their 32-bit stamps re-expanded around that time, and the remote buffer then refused every later packet as older than its newest (`push`): the other cars (and the host's bots) froze for good. **Fix:** the offset is always kept relative to `performance.now()` (the last estimate stays in use until new pongs), and a remote buffer whose newest stamp is more than 3 s off the stream starts over instead of refusing it. `tools/e2e/tabswitch.mjs` (a host with AI cars, a visitor whose tab is hidden and shown four times, pongs delayed 150 ms like a real connection; locally a pong takes ~1 ms and the window was too short to hit) froze both AI cars before (0 m in 3 s) and they drive on after (81 and 107 m). `apps/client/test/remote.test.ts` covers the buffer.
- **Report:** "some cars heat their tyres way more than others; not as realistic as it should be". **Research:** Pirelli does not publish its GT3 slick's numbers; the sims licensed for it (ACC) work them in about 70–100 °C (core), best around 80–90 °C, at ~26.5–27.5 psi hot; front-engined cars run warmer fronts, mid-engined warmer rears; GT3 tyres warm up within a lap or two without blankets. **Survey** (`tools/sim/tyreheat.ts`: every car, 3 bot laps of the GP): the 23 GT3 cars ran their flying laps at 79–90 °C, peaks 90–99 °C, with the right front/rear pattern by engine position; outliers were the Mercedes-AMG ONE (108/104 °C, 113 °C peak, twice the wear: 1,775 kg and 783 kW on GT3 tyres) and the Ferrari 296 Challenge (rears 98 °C, 515 kW to the rear wheels); on the Nordschleife a GT3 car's rears reached 140–200 °C after slides.
  - **Overheating levels off:** above its window a tyre now takes in less heat (`TYRE_TEMP.hotFadeC`): the tread rubber's loss factor falls past the temperature it was compounded for, and a tread hotter than the track passes more of its sliding heat into it. Inside the window nothing changes (the GT3 survey is the same within 1 °C); an abused tyre settles around 110–120 °C instead of running away (overheated → less grip → more sliding → hotter).
  - **Tyres built for the car:** `specs.tyreHeatScale` (heat capacity and cooling ×, absent 1), calibrated by `tyreheat.ts --write` for the cars whose hotter axle ran past 92 °C: Mercedes-AMG ONE 1.26 (now 90/89 °C, peak 94), Ferrari 296 Challenge 1.09 (77/91 °C). The tyre widths measured from the models were too noisy to size the tyres by (0.09–0.65 m).
  - **The HUD's colours follow the compound's window** (Medium: blue below 65 °C, green 77–103 °C, red above; wets around 60 °C): fixed numbers showed wets at their best as cold and Hards green while still short of theirs.
- **Report:** "the safety car is going backwards". Its model was converted back to front (no wing, the roof light bar and equal tyres misled the converter's front guess; the wheels are symmetric, so nothing in cars.json showed it): it drove nose last. `pipeline.flipFront` and a fresh conversion.
- **Report:** "the safety car is crashing into other cars, making them fly or getting below the map". With car contact on it has a kinematic body, and that body teleported: up from 500 m under the map when it came out, back down when it went in, onto the track 250 m ahead of the leader whatever stood there; a kinematic body moved in one step carries that step's speed into whatever it touches. On track it was moved with zero velocity once per frame (a whole frame's distance in one of the two 120 Hz steps), and parked at the pit exit it stood solid on the pit-lane line in the way of the cars leaving. **Fix:** solid only on track, placed (not moved) where it joins once no car is within 6.5 m, switched off when it comes in; moved with its real velocity every step; parked 4.2 m beside the lane line (towards the garages, clear of the wall there). The bots now see it from 220 m along the track and brake to queue 18 m behind it (they saw it at 40 m like any car, too late from 250 km/h to its 150). `tools/e2e/safetycar.mjs` checks the heading against its motion, every car's height over the road while it is out, and the parking spot.

## Online positions, contact, physics, pit crews, accounts, the GT3 weekend, Ultra (2026-10-29)

- **Report:** "while one is watching another competitor in front of him, the other also sees the other in front of him, instead of behind". **Cause:** other cars were drawn 150 ms (`INTERP_DELAY_MS`) plus the network's delay in the past: ~10 m behind their real place at 250 km/h, so in a close fight each driver saw the other where it had been. **Fix:** a driver sees the others in the present (`RemoteCarBuffer.sample(…, 0)`): dead reckoning from the newest sample along a curved path (the yaw rate turns the velocity) with the measured acceleration, at most 500 ms ahead, corrections hidden over 0.18 s; spectators keep the smooth past view. **Measured** (`tools/e2e/twoplayers.mjs`, two browsers, the AI driving, 50 ms added each way): each view of the other car was 4.4 m behind it on average (`--old`); now 0.1–0.4 m (p95 < 0.8 m), and 0.3 m with 100 ms each way. Unit tests: a 100 m corner at 200 km/h is followed within 10 cm where a straight line is off by > 0.5 m.
- **Report:** "when you crash against other cars you sometimes get below the map, or fly way too high; crashing another player doesn't affect him, just you". **Causes:** another player's car was an immovable (kinematic) box here, 150 ms in the past: a hit gave all the closing speed to our car and none to it; box edges pushed up or down; nothing reached the other player. **Fix** (`PROXY_*`, `CAR_CONTACT`, `bump` in the protocol, v8):
  - the others are dynamic stand-ins with their real mass, driven every step towards their (present) pose, so the solver shares a hit by the masses;
  - what a stand-in took is sent to whoever simulates that car (`{t:'bump'}`, relayed by the server to the player, or to the host for a bot; checked, capped at 42,000 N·s, ≤ 30/s), who applies it unless its own simulation saw the contact within 500 ms;
  - a car-to-car contact may add at most 0.6 m/s of vertical speed and 0.5 rad/s of roll or pitch per step (yaw and the sideways shove are kept); a car found under the road (road within 2 m above its origin) is put back on top.
  - **Measured** (`twoplayers.mjs --crash`): the car behind at 120 km/h runs into one at 82: it goes to 126 km/h, the hitter drops to 80 (momentum shared); both stay within 3 cm of the road.
- **Report:** "check the boxes, the ones at the beginning get behind the wall". **Cause:** a box's distance to its garage was the median of five rays; through open garage doors rays go deep into the building, which put the first nine Nürburgring boxes 7–15 m across, inside the garages (the front was 4.4 m away), and Zandvoort's last. **Fix:** rays every 0.5 m along the box at two heights, the nearest tenth of the hits, capped at the median of the box and its neighbours + 1.5 m (`measureBoxes`). `tools/sim/pitboxes.ts` lists every box: none crosses a wall now.
- **Pit crews and the stop** (`pitCrew.ts`): a crew per entrant at its garage (the user's rigged mechanic within 60 m, posed by code from the same joints as simple instanced figures used further away; a tool trolley and two engineers per garage). A stop is one timeline (`stopTimeline`, the durations of `serviceTime`): fuel first (SRO), jacks up, two wheel men a side (front then rear), each wheel's gun off, wheel off, new wheel on, gun on; jacks down. The wheel guns, jacks and fuel coupling sound at those moments, panned to their side, and each new tyre is fitted when it goes on (the HUD changes wheel by wheel): before, the guns ran on a timer of their own and the four tyres changed at the end. `tools/e2e/pitcrew.mjs`: 4 tyres fitted 7 s apart, 8 gun sounds with them.
- **Physics realism pass** (`CHASSIS` in vehicle.ts; Milliken & Milliken, *Race Car Vehicle Dynamics*; Pacejka, *Tire and Vehicle Dynamics* ch. 7):
  - brakes: every car's brake torque ×1.55 (they could brake 1.6–1.7 g where the tyres held 2.3 g at 200 km/h: brake-limited, not grip-limited as a GT3 is), and ABS as a continuous valve per wheel holding the slip near the tyre's peak (it dropped to 25 % whenever slip passed 13 % and cycled through the peak): 200→0 km/h 92.3 → 86.1 m;
  - digressive dampers (×1.45 below a 0.08 m/s knee, ×0.55 above): the body held, kerbs ridden;
  - the tyre's relaxation length grows with load (0.3 m at static load, 0.12–0.55 m);
  - aero platform: the balance moves with pitch (0.22 %/mm, ±6 %), downforce falls in yaw (1 − 10 β², the rear first) and drag rises; downforce follows ride height (±5 %);
  - camber in roll: the wishbones recover 60 % of the body's roll, the outer tyre loses grip off its best camber (0.5 %/°²);
  - the differential has a 110 Nm preload and a coast ramp at 55 % of the power ramp (it rotates on lift-off and locks on power);
  - track evolution: rubber raises grip 2 % over a session's first 20 minutes (rain washes it off), the same on every client.
  - **Measured** (Porsche 992 GT3 R): cornering 1.60 g at 120 km/h, 1.73 g at 200; bot laps unchanged within 0.1 s (GP 2:17.0 / 2:21.2, Zandvoort with the Rennsport 1:58.6), no spins or resets; `steerresp`, `gridsettle` unchanged.
- **Timed GT3 weekend** (SRO GT World Challenge Europe 2026 Sporting Regulations): races can run by time (10–60 min): the leader is shown the flag when crossing the line at the end of the lap during which the time ends, the others finish the lap they are on (art. 4.3, 42.1), classified by laps then order (44.1); the mandatory stop's window is by time, the pit entry from 25:00 to 34:59 of 60 minutes, the same shares of any length (418.1). An optional free practice opens the weekend (practice → qualifying → race, each after the last's results). Protocol v8: `setRaceMinutes`, `setPractice`, `RaceSetup.raceMs`, `kind: 'practice'`. Tests: shared (the flag and the window by time), server (the whole weekend on a fake clock).
- **Accounts, friends, records** (asked for with no verification: a nickname and a password): a Durable Object of their own with its built-in SQLite database (`AccountsDO`, `apps/server/src/accounts.ts`), called by the Worker over RPC. It needs nothing outside Cloudflare, it runs on the free plan, and unlike a free Supabase project it never pauses when idle. It replaced Supabase Postgres in October 2026: the project had no tables, and the keys given (REST anon / service role) cannot create them. Passwords are PBKDF2-SHA256 hashes (WebCrypto, random salt, 10,000 iterations to fit the free plan's CPU per request). Friends: requests, accept, remove; presence (menu, a lobby with its code to join, racing or watching) by heartbeats every 45 s, kept by the DirectoryDO in memory and storage (memory alone was lost when the object was evicted between two friends' requests), gone 90 s after the last. Records: laps and results are written by the game server from its own lap logic (clients never report times): best lap per driver and layout (everyone / friends, any car / one, dry / wet) and a career (sessions, wins, podiums, poles, laps, best laps). `tools/e2e/accounts.mjs --lap`: two browsers sign up, become friends, one joins the other's lobby from the friends list, both laps reach the records.
- **Grass:** real blades (`grassBlades.ts`, High/Ultra) over the shells' mown carpet (`grassShells.ts`): clumps of curved, tapering blades of geometry, mown short by the track and longer further out, normals bent to the sky, light through them from behind, gusts and flutter, flattened by cars passing; each blade takes the colour of the lawn photo where it grows, so blades and ground share their patches (after Ghost of Tsushima's procedural grass, GDC 2021).
- **Ultra** ("should not care about performance"): 1.25× supersampling, an 8192 shadow map (where the GPU allows 16384 textures), 512 px reflections, cars' detail levels at 2.5× the distance, Medium AO, a light filmic grade on High/Ultra (contrast 1.07, saturation 1.05, vignette). Measured on the dev machine's Vega 8: Ultra was 90 ms a frame; 1.5× supersampling with full-resolution High AO was 439 ms (unplayable on any GPU); the chosen mix ~110–160 ms here.
- **Report:** "some white lines in the map are below the road; not only the lines but grass sometimes and the ads on the barriers". **Measured** (`tools/e2e/decalheight.mjs`): of the GP's paint 5 % lies under the asphalt and 39 % within 1 cm of it; kerbs 32 % under, 92 % within 1 cm; Zandvoort's paint 28 % under, the lowest twentieth 4 cm under. **Fix** (`DECAL_LAYERS`, render only, the physics untouched): paint drawn 3.5 cm and kerbs 4.5 cm higher in the vertex shader and pulled forwards in depth; adverts pulled off their barriers; grass and terrain pushed back under the asphalt. `tools/e2e/zfight.mjs` renders every view twice with different near planes (only the depth's quantisation changes) and counts the pixels that differ: ≤ 0.08 % on Zandvoort, mostly foliage against the sky.
- **Car status:** your own car from above (its model, rendered at load: `topView.ts`), drawn as a see-through outline like the old one; the tyres, brakes and damage zones where that car has them, the engine zone where its engine is.
- **Settings:** tabs (General, Graphics, Camera, Driving, Sound, Controls/Touch, Controller), two columns of rows, a note on what each preset does.
- **The user's models** (`MODELS/`): the rigged mechanic, the engineer and the trolley through `blender/convert_crew.py` (upright, metres, textures ≤ 512 px: 0.67 / 0.15 / 0.46 MB); the Porsche 911 GT3 R Rennsport as car 27 (456 kW, 1,240 kg kerb, ClA 3.6; 0–100 3.5 s, 299 km/h). `run.mjs` now takes `.usdc` downloads.
- **Menu photo:** a low front three-quarter of the Rennsport on the grid (`photo_hero.webp`, `tools/e2e/photos.mjs --car`), shot on Ultra; the photo script's own grade is now light (the game grades its frame).

## October 2026 pass: picture quality, cameras, menus, rules

- **Ultra is about picture quality only** (the owner's rule): 2× supersampling with TAA on top, full-resolution AO, the longest view distances, the densest grass and forest. Dynamic resolution never applies on Ultra. Every graphics group (shadows, AO, textures, view distance, trees, grass, clouds, spectators, effects), the anti-aliasing (MSAA, SMAA, TAA) and supersampling can be set one by one over the preset (`settings.graphics`, `qualityConfig()`).
- **TAA** (`game/taa.ts`): Halton jitter, reprojection from depth (no velocity buffer: the world is static), your own car reprojected with its own motion, Catmull-Rom history, YCoCg variance clipping, then a light sharpen.
- **Surface detail**: CC0 photo-scanned maps from ambientCG (Asphalt031, Concrete034; `assets/textures/LICENSE.txt`), layered in world space over the map's 256 px tiles (asphalt: albedo, relief and roughness; walls, stands and buildings: triplanar grain and weathering).
- **Grass vs structures**: the grass is placed on the collision ground and the grandstands have no collision, so blades grew through them. `game/grassMask.ts` rasterises the footprint of the scenery and keeps blades and shells out of it. The lawn and terrain under a structure are drawn 1.5 m further back, so a stand sunk into a hillside shows its steps.
- **Cockpit camera**: the game eye sits 20 cm ahead of and up to 2 cm above the driver's eye, and the default FOV is 58° (72° made the dash fill half the screen). The road comes first; only the top of the wheel shows.
- **Rear-view mirror**: a second camera behind the car, drawn mirrored at the top of the screen after post-processing.
- **Racing line**: F1-style chevrons, coloured from the deceleration your current speed needs to reach the line's target speed ahead (green, amber, red), and from the line's own plan further out.
- **Online needs an account**: the Worker refuses room creation and connections without a valid account token (`OPEN_ONLINE=1` in the local server's `.dev.vars` lets anyone in). Offline play needs no server.
- **Race rules**: a car only counts as stopped on track once it has got going (the grid start raised yellows and FCYs). A car hit by another (`FLAG_HIT`) is not penalised for leaving the track, resetting or rejoining within 12 s.
- **Short Nürburgring layout**: the spliced link crossed a sand trap and a grass strip, and the map closes that road with a barrier. The centreline was re-routed along the road (`tools/asset-pipeline/retrace_layout.mjs`), and walls across a layout's own lap line are cut from its collision (`game/wallCut.ts`). Bots now lap it (1:50.6).
- **Pit lane**: wheels ride a smoothed surface there (`game/roadPatches.ts`). Do not use that for the 0.7–1 m steps at the 24h junctions: a plane below the real road lets the body hit the mesh and launches the car. Those junctions need a fix in the collision mesh.

## Track limits and cuts, third version (the real rules)

Players found they could cut corners across the grass with "Off track: no advantage, no penalty": an excursion counted as harmless when the car lost a fifth of its speed, and grass always slows a car, however much track it skips. Cuts were only caught when they skipped a checkpoint (35 m apart, 14 m wider than the road).

Now (`packages/shared/src/race.ts`, after FIA ISC App. L ch. IV art. 2 and F1 / SRO GT World Challenge race-control practice):

- **Leaving the track:** all four wheels beyond the white line, held 0.4 s (`trackLimits.ts`). A wheel in the air judges nothing (riding a kerb on two wheels is not off).
- **Practice and qualifying:** the lap is deleted (shown INVALID; no best lap, no record), whatever was gained, as in real sessions. A reset or a checkpoint cut deletes it too. No time is added.
- **The race:** three warnings (the third with the black and white flag), then 5 s each. An excursion that only lost time (the smoothed speed halved: a spin, the gravel) is no strike.
- **A cut (leaving the track and gaining an advantage):** judged by what the car skipped, not the speed it lost: the track covered during the excursion (less 10 % for the racing line) against the distance driven, and the time gained. The race: 5 s, 10 s above 2 s gained (or a checkpoint cut over more than 60 m of track); the lap is no fastest lap either.
- **An excursion across the line:** judged once, when the car is back on the track (it gave two strikes before); in qualifying the lap that ended off the track is deleted, the next only if it was a cut.
- **Forced off** (hit by another car within 12 s): nothing.
- **Checked** with `tools/sim/cutcheck.ts`: every straight-line cut through the grass that skips 10 m or more on the Nürburgring GP (27), its short layout (21) and Zandvoort (27) is penalised in the race and deletes the lap in qualifying; running wide on the outside is a warning; a clean lap draws nothing. `ailap.ts` now feeds the bots' track limits to the lap logic: clean bot laps draw nothing.

## The November pass: Spa, race overlays, damage, radio, wheels, hosting on a phone (2026-11-01)

References used for each item (researched, not from memory): iRacing's support articles (black boxes and relative colours, spotter and crew chief messages), the iRacing 992 GT3 R manual (dash pages), Coach Dave Academy's ACC steering locks, the RACSPA circuit plan and the SRO GT4 Spa briefing, the SRO 2025 GT3 BoP sheet, ACC's modes and damage notes, and the sim-racing FOV calculators.

- **Pit lane bounce.** The smoothed pit-lane surface (roadPatches.ts) took its height from the nearest 1 m station, so a sloping lane rode as 1-2 cm steps every metre, and one cross slope tilted the flat box area. It is now a height grid every 0.5 m across, kerb ridges taken out by a median across, bumps by a median and an average along, interpolated both ways. Nürburgring GP pit stop (tools/sim/pitstop.ts, now with the game's surface and a ride report): rms heave 8.2 → 2.4 m/s², lift-offs 36 → 7. The GP pit entry crossed the start of the wall between lane and circuit (bots climbed it): moved 45 m earlier through the real gap (tools/asset-pipeline/pit_entry.mjs, also run standalone on the shipped layouts). `pit_clear.mjs` keeps a lane 2.3 m off walls (applied to Zandvoort, where it fixed a stuck bot). Bots aim for the lane 50 m before it (from 150 m they cut the NGK chicane).
- **Spa-Francorchamps 2022** (`maps/spa.json`): road stacked as at Zandvoort (asph_grv the base; grooves and paint overlays; asph_new a real layer: as an overlay it made a 12-18 cm step at 3250 m). Traced forward on the closed groove1 band (the whole road ran off at La Source and Les Combes); 0.669 m/unit, 7041 m. No painted grid: synthesized (`gridSynth`) 115 m beyond the line, pole right (SRO: start line 123 m beyond the control line). Pit lane given as source-unit points (`pitLane.raw`, snapped onto the asphalt): in at T19 (SRO), behind the pit wall, round the inside of La Source, behind the barrier to the bottom of the hill (1238 m; the briefing's 994 m is pit-in to pit-out), 50 km/h. Checks: bot laps 2:46 (no resets, spins, contacts), 30/30 corner cuts penalised, pit stop clean, no holes. Left: a 17-21 cm seam on the left half of the road at 3251 m (model); `smoothRoad` patches there made things worse (their ends), so none.
- **Race overlays** (ui/overlays.ts): relative box in iRacing's colours (gold you, white same lap, red a lap ahead, blue a lap behind, grey pits), delta bar, pedal and wheel inputs, spotter edges, a condensed tower (top three + around you, colour chips, places gained, numbers and flags).
- **Damage** (physics/damage.ts, ui/damagePanel.ts, game/crashFx.ts): per-corner suspension, front/rear downforce split (splitter understeer, wing oversteer), punctures with the black-orange flag, faster wear on a bent corner; a damage report after hits (F to hold) with the repair time; sparks, debris, a head jolt.
- **Flat spots** (vehicle.ts): locking at speed scrubs a flat that thumps each revolution, shakes the camera, costs up to 6 % grip; new tyres clear it.
- **Pit stops**: a TV camera on the crew (or stay in the car) and the jobs ticking off with a countdown instead of a bar.
- **Cockpit screens** (game/dashDisplay.ts): the DISPLAY / DISPLAY_SAS meshes get a live canvas, re-projected UVs (their own pointed at glyph atlases); AC digit overlays hidden. Works in the Porsche 992/Rennsport, Ferrari 296, Corvette, Huracán EVO2, Temerario, McLaren 650S; not in the BMWs (no separate display material).
- **Team radio** (audio/radio.ts, tools/asset-pipeline/radio_voice.py): 121 lines in English and Spanish (Piper TTS, rendered offline, 1.6 MB), through a 300-3400 Hz radio chain with squelch clicks; iRacing's message set (gaps, positions, bests, pit calls, flags, time left, damage, results) and spotter calls; H silences it for 30 s.
- **Wheels** (input/gamepad.ts, physics/steeringLock.ts): wheels recognised, 1:1 with soft lock to the car's real lock (900° base default), linear pedals; the cockpit wheel turns as far as the real one.
- **Driver profile** (accounts): country, number, three-letter code, helmet colour; flags and numbers on the timing screens.
- **Solo**: format presets (quick race, sprint, endurance, hotlap) and a championship (F1 points, kept in the browser).
- **Hosting on a device** (net/p2p.ts, server signal.ts): the host's browser runs the room; guests connect over WebRTC data channels, signalled once through the worker (needs the server deployed with migration v4). Two-browser test: lobby and race state over the channel.
- **Settings**: FOV calculator (vertical, as iRacing/ACC), head movement and camera shake, overlay toggles, radio volume, pit camera, wheel options.
- **Unfair cars (not changed)**: Zandvoort quasi-steady laps (tools/sim/ailap.ts): the 911 GT3 R Rennsport (not a GT3: 469 kW, 1335 kg) 4.1 s faster than the median GT3; the AMG ONE (783 kW hypercar) 1.5 s slower here but 277 km/h top; the Ferrari 296 Challenge 3.5 s slower; the AMG GT3s ~1.2 s slower (1465 kg); the Corvette 0.9 s faster. Real BoP keeps GT3s within 1280-1345 kg.

## Career, TV cameras, old paint, faster bots, real surface sounds, kerbs (2026-11-01)

- **Solo career** (`career.ts`), after Forza/Gran Turismo levels and iRacing's licence: XP for distance, clean laps, personal bests, finishing position, places gained, wins, podiums and poles; 500 XP for level 1, +250 per level. Licence R → D → C → B → A → Pro with a Safety Rating from corners per incident point (off track 1x, wall 2x, contact or reset 4x; iRacing's x-points), starting at 2.50; Rookie promoted at 3.00 (iRacing's fast track), others at 4.00, a promotion costs 1.00; below 1.00 a class down. Offline sessions only, kept in the browser. Shown on the results screen (XP line by line, level bar, licence and SR change) and as a badge on the menu's driver chip.
- **TV cameras** (`game/tvCameras.ts`): fixed trackside towers, one per corner on its outside (F1 uses ~25 cameras a lap, "one camera per corner", motorsportbroadcasting.com, Zandvoort 2021) and every ~380 m along straights; each covers a stretch of the lap, iRacing-style (its TV cameras each switch on within a distance range of the car), and cuts to the next as the car moves on. The camera pans to follow the car and zooms (long lens) to keep it about a third of the frame. Each tower's sightline is checked against the circuit's collision and the forest's trees, with fallbacks further back, higher, or on the inside. Used while spectating (C switches to the chase camera), with T while driving, and automatically after the chequered flag. 28 towers at Spa, 19 at Zandvoort.
- **Old paint under the road, the "lines the cars follow"**: Spa and Zandvoort keep an older layout's long painted lines on the base asphalt, covered by the newer racing surface (Spa: two lines down the middle of the Kemmel straight; Zandvoort: the old edges inside the 2020 banking). The game lifts paint 3.5 cm so the real lines don't flicker, which brought these up through the surface; the analysis also read them as track edges, pinching the measured width (Spa 1.9 m for 136 m) and with it the AI's line. `buried_paint.mjs` deletes long-line paint that lies more than 1.2 cm under the racing surface (the map's traceRoad layer) with that surface around it, in ~1 m pieces, from the render and the track-limit lines; `track_analysis.py` leaves the same paint out of the track edges. Per map: `buriedPaintInside` (Spa 0.25 m: its groove is narrower than the road) and `buriedPaintWholeLine` (Spa only: Zandvoort's see-through groove covers its real edge lines too). Short marks (grid boxes, pit-exit dashes) are kept: the groove is alpha-blended and they show through by design. Spa and Zandvoort re-analysed and rebuilt; the Nürburgring has none. Left: a 50 m pinch (3.3 m) under a bridge on the Nürburgring GP (its beams read as walls; adding `boundaryMaxAboveRoad` to the GP's built-in defaults moved its centreline by up to 37 m, so it was not changed).
- **Faster bots**: the bots planned with 0.80 of the tyres' grip cornering and 0.86 braking (`AI_GRIP` in ai.ts); now 0.92 / 0.98. Porsche 992 GT3 R flying laps (tools/sim/ailap.ts, skill 0.97): GP 2:12-2:13 → 2:10.2, Zandvoort 1:53.1 → 1:48.4 (McLaren 720S 1:47.6), Spa 2:40.3; no resets, spins, wall contacts or track-limit violations, wet (0.6) clean too. 0.98 / 1.04 gained nothing more and wore the tyres much harder. Still ~13 % off real poles (the conservative widths).
- **Surface and contact sounds from recordings** (`tools/asset-pipeline/surface_sounds.py`, Freesound, credits in audio/CREDITS.md): tyres on gravel, a rumble strip for the kerbs (played faster with speed), grass, tyre squeal, a metal scrape for rubbing a wall (kept up by the contact events), crashes in three weights with falling debris. Loops are crossfaded WAVs (MP3's padding clicks at a loop point); the procedural layer stays underneath, quieter. Engines: Freesound has no onboard GT3 recordings (only trackside mixes of whole fields), so the Pole Position Production banks stay; one per car would need their paid libraries.
- **Kerbs**: the maps' kerb textures are 32×128 to 256 px stretched over metres. At load each kerb texture's two paints are read back from the GPU (two-means by hue: the dirt only darkens), and the shader redraws the boundary between them as a sharp, anti-aliased edge at any distance, keeping the dirt as brightness; painted-concrete grain in colour, roughness and lighting; satin roughness 0.6 instead of 0.9. Three-colour atlases (Spa's) keep their texture and get the grain.
- **Walls double-sided**: the source maps flip some wall triangles (Zandvoort's concrete at Tarzan lost every other one to back-face culling).
- **Team radio voices** are off (code commented out, kept for later), as asked.

## Kerbs that bounce, the car that crept, pedals, settings, damage diagram, names (2026-11-01, later)

- **Bouncing on kerbs** (Spa, Les Combes between T5 and T7): the source kerb there rose 11 cm above the road edge across 0.8 m (a ramp), and another sat 5 cm under the road with a vertical edge. `kerb_conform.mjs` (in optimize's collision step) keeps every kerb vertex within 4 cm above and 1.5 cm under the top road surface beside it (the same level only: a road on a bridge or under one is not the reference), and lowers the grass and gravel behind a lowered kerb with it over 1.5 m so there is no step where it ends. Collision only; the render keeps its kerbs. Spa, Zandvoort and the GP rebuilt (`--only collision`); bot laps unchanged, no resets, spins, contacts or violations. Left: Spa's 17-21 cm road seam at 3251 m (model).
- **Grass gaps at Spa**: the banks' own side grass (`grass_spa_side*`) has dried-out textures that read as bare patches; they wear the lawn too now (only `grass_spa` itself keeps its texture).
- **The car moved on its own**: standing still with no throttle, the launch clutch stayed engaged and passed the engine braking to the wheels, which drove the car backwards (0.32 m in 10 s in 1st gear, tools/sim/simtest.ts "rest in 1st gear"); rolling back, the same. Now the clutch opens with no throttle while it slips (a GT3's auto clutch / anti-stall), and engine braking only resists the wheels turning the engine. 0.000 m.
- **Full force on the pedals**: some pads' triggers are only on or off (the Switch Pro's ZL / ZR). Such a trigger is detected (never seen between 3 % and 97 %) and rises over a ramp while held (Settings → Controller, 0.6 s), falling three times as fast. Keyboard ramps are settings too (0.2 s by default: longer, a tap is part throttle).
- **Settings, after F1, ACC and iRacing**: controller pedals (dead zone, saturation and curve per pedal, steering saturation, pedals on the triggers or the right stick, the on/off trigger ramp), keyboard (throttle / brake ramp, steering speed), HUD (size, opacity, timing tower, lap and position, tyres and damage, shift lights, messages, track map), brightness, chase camera (distance, height, lag), look to apex, AI difficulty (× the bots' pace), sound (opponents, tyres and surfaces, chimes). F1's calibration (dead zone and saturation per axis), ACC's gammas and speed sensitivity, iRacing's separate black boxes.
- **Old speedometer** hidden while the inputs widget (which shows gear and speed) is on; it comes back if that widget is turned off.
- **Wipers** removed from the windscreen rain (the code kept, unused).
- **Damage report as iRacing's**: each car's own model drawn as lines from above at load (`renderTopLines`: rendered twice top-down, surface directions and heights, lines where either jumps), every part in its damage colour (nose, tail, sides, engine bay, each corner at its real wheel), LF/RF/LR/RR boxes for suspension and punctures, the figures and the repair time beside it.
- **Menu showed the last race frame**: the 3D canvas kept its last frame behind the menu, the results and the lobby. A finished session clears and hides it (`Graphics.idle`).
- **AI drivers' names**: invented, realistic names from a GT3 grid's nationalities (GT World Challenge Europe), with their flag and a car number; no real driver's name. Server code (online rooms need the server deployed for them).
- **Online lobbies**: alone in your online room for 15 s, the host gets up to 7 AI drivers; players can still join.
- **Coins** (GT7 prize money with its 50 % clean race bonus, Forza's credits for starting further back, a daily bonus; cars priced by power to weight, the cheapest three owned to start): written in career.ts, but **off in the game for now** as asked; the call sites in app.ts are commented out.
- **Tyres-and-damage instrument** in the same style as the damage report: the car's line drawing (shared `ui/carLines.ts`) in place of its picture and the coloured blocks, the parts in their damage colours, the tyres outlined in their temperature colour, a dark panel with a green edge.
- **Kerb strike test** (`tools/sim/kerbrun.ts`): a car driven along or across a stretch at a set speed and line, reporting roll, pitch, vertical speed, heave and whether it went over (`--collision` to compare a collision file). At Les Combes (2400-2680 m), 60-130 km/h on and across every kerb, Porsche / McLaren 720S / BMW: at most ~14° of roll on the kerbs, with the new collision and the old; the big jolts (15-50 g, roll 30-55°) only when the test driver left the road into the raised gravel trap (0.8-1 m above the road edge, 13-15 m out).

## Clean-up (2026-11-02)

- **Images**: every image the game ships is referenced (the Spa and Zandvoort menu photos by name pattern, `photo_<shot>_<map>.webp`; every file in the car folders by cars.json; the app icons and splash screens by Android/iOS). The 718 test screenshots (711 MB) in `tools/e2e/out` were deleted; `tools/asset-pipeline/out` keeps its images (textures unpacked from the source models: the pipeline's inputs).
- **One copy of each helper**: lap distance → centreline point (`indexAtDistance`, `pointAtDistance` in shared/track.ts; `Track.pointAt` and the TV cameras use it), the damage colour scale (`damageColour` in ui/carLines.ts; the damage report and the tyres instrument), the collision file reader for the sim tools (`readCollisionFile`, `collisionParts` in tools/sim/trackfile.mjs; ailap and kerbrun).
- **app.ts** smaller: the results screen's career block is its own module (`ui/careerBlock.ts`).
- **Checks**: `pnpm check` runs lint, the three typechecks and the tests; lint and Prettier skip the tools' scratch output (`tools/e2e/out`, `tools/sim/out`) and the user's reference folders.

## Godot: Spa test slice, Forward+ on the PC (2026-11-11)

- **Forward+ on the PC, Mobile on phones** (`rendering_method` / `rendering_method.mobile`): the Ultra preset asks for TAA, which only Forward+ has; on Mobile, PC Ultra had no anti-aliasing at all. Spa at Ultra, 2560 x 1440: 80 fps average, 50 at the 1 % low (RX 7600 XT).
- **Multiply passes made equal on both renderers**: Mobile writes a multiply-blended pass (ground detail, road wear) at half value, so each one halves what it covers (Zandvoort's road: 35/255 on Mobile, 158 on Forward+). Every circuit was tuned on Mobile, so Forward+ halves those passes too (`mul_gain`) and each circuit looks as it did. Whether the other circuits' roads should be lighter (as the web game draws them) is a separate question.
- **Spa's forest planted** (`tools/asset-pipeline/spa_godot/build_forest.py`): the source has bare ground behind its trackside tree cards; 236,493 spruce and beech on the open ground within 1.6 km, from scanned models with a light second model past 60 m that also casts the shadows (the full models' leaf cards in the 8192 px shadow map cost half the frame rate).
- **Replays** place the replayed cars in world space: my car's model, a child of the live car, jittered as the car rolled on under the physics.
- **Spa's lawns draw as the 3D grass does** (`SpaLook.LAWN_RE`, `lawn_edge`): same photo and world-space tiling, the grass's tint and average shading, no specular; the grass settles on that shading as it fades out. Before, the lawn past the grass's range (16 m on phones, 60 m on Ultra) was a lighter, washed-out band. The other circuits' lawns are unchanged (`lawn_edge` 0).

## Godot: Spa's surroundings (2026-11-11)

- **Real terrain for the horizon** (Copernicus GLO-30 + ESA WorldCover, `build_far.py`), not a painted backdrop: the hills are in the right places from every corner of the lap, and the data is open. The game frame was fitted to OpenStreetMap's raceway (1.9 m mean residual).
- **Spa's painted run-off is not lawn**: `GroundDetail.paint_re` (set per circuit, "" elsewhere) keeps a material's own texture and keeps 3D grass off it; the other circuits are unchanged.
- **Props are placed from the video**: off-track objects by the angle of their pixel column and the distance from their known size, rather than by guessed lap offsets (which swing about in hairpins).
- **Spectator sprites from scanned people** (CC-BY) turning to face the camera: the old crowd cards faced the track and showed edge-on from a chase camera. The Nürburgring keeps its crowd (`Crowd.build` unchanged in behaviour).
- `godot/assets_credits.md` lists every outside asset and dataset.
- **Ultra renders at the window's resolution** (`superSample` 2 -> 1): with TAA on the PC (Forward+), twice the window in each direction (3840 x 2160 on a 1080p screen) added little sharpness for a third of the frame rate. Supersampling stays a separate setting on the Graphics page. (`godot/data/` is git-ignored: the change ships with the data, not in git.)
- **Spa's forest blends its level changes** (dithered cross-fades from each tree's distance, worked out per frame; `Forest.fades`, Spa only): the hard switches, picked every 20 m, left trees bare or missing ahead of the car. Frame-rate figures are now measured at the pixel count claimed (`RENDER_SCALE` in session_test: this PC's screens are 1080p).
- **Spectators stand behind the outermost barrier** (`build_places.py`), the user's rule.
- **Scanned materials on the props** (ambientCG, Poly Haven) and **detail layers on the source's 256 px hard surfaces** (world-space grain multiplied onto their own textures, High / Ultra).

## Godot: menu redesign (2026-11-11)

The user asked for a completely new, more modern and more intuitive menu, taking inspiration from 29 screenshots of Le Mans Ultimate's menus (kept outside the repo). Their shared language, now the Godot menus': a slim top bar on every screen (the mark, ‹ back with the section's name, centred capital tabs with a white underline, the driver chip and the gear), sub-tabs under it where a section has pages; the circuit photo behind everything, tinted navy on the left and crimson on the right, the livery's crimson slash in the top-left corner and a hatched white corner at the bottom right; Barlow Condensed capitals for titles, tabs, buttons and big numbers; translucent navy panels; settings as hairline rows (label left, `‹ value ›` stepper, pill switch or slider right, the row lit while pointed at or focused) under big dim section headings; outlined white buttons with one solid white main action per screen at the bottom right.
- **Menu**: Play shows the four modes as tall photo cards (tags, title, facts at the bottom; Create room and Join friends show LOCKED until signed in); Online and Friends are tabs of the same screen; the driver chip (licence, SR, name, rank and level) opens the career.
- **Lobby** becomes the race weekend: Overview (the circuit as a headline with its flag, place and facts, the three sessions as cards with the forecast, the room's facts as a strip, the car on the right), Circuit (the big drawing, the layout list, a strip of circuits), Car (the car big with its engine and team, the numbers, a strip of cars by class), Event (Session / Conditions / Rules as rows; the forecast beside the conditions), Drivers (the entry list). START RACE / READY stays at the bottom right on every tab; the page names (`hub`, `circuit`, `car`, `session`, `conditions`, `rules`, `drivers`) and the phone's back button are unchanged.
- **Briefing**: Setup (tyres as cards with the engineer's call, wing and brake balance as rows, fuel, which tyre), Advanced (pressures, ride height, bars, dampers as front / rear rows), Saved setups; the countdown as a white session chip.
- **Settings** fill the screen: four top tabs (Graphics, Gameplay, Audio, Controls) with their pages as sub-tabs, every option kept; the help for the row under the pointer or the pad shows in a column on the right (inline on a phone); the controller pages list the detected devices. Drop-downs became steppers (a pad steps them with left / right).
- **Career** as the references' profile: Profile (the name, rank ring and XP, the licence / Safety Rating / Driver Rating tiles, stat tiles), Achievements, Ranks. **Results**: the circuit and the session chip, the podium as cards with the cars, the standings over hairline rows, the next step in the bottom bar. The modals (championship, sign-in, records, profile, nickname, pause) share one look and scroll when taller than the screen.
- **Pad and keyboard**: every menu control is focusable now (they were `FOCUS_NONE`, so the D-pad could not reach the menus); each screen focuses its main control (hidden until the first pad or key press: `gui/common/show_focus_state_on_pointer_event`), a re-render of the same page keeps the focus (the lobby redraws on every room update), Esc / B steps back (closes the top modal, a lobby page to the overview, the career to the menu); while driving no button keeps the focus.
- **The theme reaches the menus now**: a Window's theme does not reach controls under a CanvasLayer, so the old menus drew the engine's default buttons, sliders and scroll bars; the menu layer's root, the modals and the settings carry `UIKit.theme`. The HUD layers keep their look.
- Shared pieces live in `UIW` (top bar, tabs, section, row, stepper, switch, card, tag, stat, hatch, weather symbols) and `MenuDecor` (the backdrop); no new fonts or images. `tests/menu_test.gd` builds every screen in both languages and checks the stepper, the switch, the default focus and the back steps; `APEX_AUTO=ui` screenshots every menu screen.

## Godot: Spa as a download (2026-11-12)

- **Spa comes as a Godot resource pack per platform** (PC 253 MB, phone 217 MB), downloaded once, checked (SHA-256) and mounted over `res://` (`Packs`, `scripts/game/track_packs.gd`); the base builds leave it out. Resource packs rather than a custom format: the track loads from the same paths as a bundled one, with no code path of its own.
- **Packs carry only the track's entries** (`tools/godot/build-track-pack.py`): an exported pack also holds every script, `project.binary` and the caches, and mounted over the app those would replace its own.
- **Resume with HTTP Range into a `.part` file** across dropped connections and app restarts; no file replaces anything until its hash matches.
- **The phone pack has the 2K road set, the PC pack the 4K one** (`SpaLook._road_file` takes whichever is there).
- The base URL is the project setting `apex/packs_url` (empty until R2 is set up with the user).

## Godot: the new car line-up (2026-11-12)

- **Nine new cars on the old ids** (`tools/godot/build-cars.py`): each keeps the replaced car's specs, engine sound and bot setup; only the models change. The other 16 cars are gone from the app; an id the server still lists draws as the closest remaining car (`CarsDb.FALLBACK`, e.g. a Huracán as the R8).
- **Liveries from the zips**: the Audi, Porsche and NASA AMG ship theirs as separate textures the models never referenced (applied in `car_prep.py`, flipped where stored DirectX-style); the placeholder "00" door boards are dropped where the livery has its own number.
- **Full detail near, as the user asked**: cockpit and your own car from outside are the source models unsimplified (302k-2.56M triangles), other cars near you ~400k, far ~80k; Godot's own generated mesh LODs are off for the car files (they turned curves into facets).
- **Same-material pieces merged** per named part (`join`, keepNamed): about half the draw calls (a full grid at Ultra 1440p: 47 -> 52 fps average).
- **Cockpit eyes count as tuned**: the auto-lift ray-tested whole meshes, and these models keep the windscreen in the body mesh, so it always lifted the eye 14 cm into the roof.
- **The safety car is the Vantage GT3** (its model fields, its own id and role), green paint by brightness over the Vantage livery and an amber roof light bar that flashes while deployed (`SafetyCarLook`).
- `tools/godot/sync-assets.sh` refuses to run unless FORCE_SYNC=1: its mirror would delete the Godot-only Spa and car files.

## Godot: a full grid's CPU cost (2026-11-16)

A full grid at Spa (Ultra, 1440p) ran at 41.3 fps average with a 15.3 fps 1 % low: CPU-bound, about 9 ms of every frame in the cars' physics and the bots' driving, and more physics steps fall into each frame as the frame rate drops.

- **Bots decide at 60 Hz** (`RaceSession.AI_HZ`; half the grid one physics step, half the next); their controls hold between decisions and their cars' physics still runs at 120 Hz. A Spa bot lap is the same either way (`tests/ailap.gd` with `AI_DIV`: 2:39.064 against 2:38.999).
- **The bots' track lookups**: the sharpest curve in the next 120 m is a per-point table built once per track (`AiDriver.curvature_ahead`), not 13 searches each decision; the nearest-point search looks ±8 points around the last one, not ±30 (a car moves under 2 m between decisions, the points are 5 m apart). The lap comes out the same to the millisecond.
- **Tyre forces**: what depends only on a wheel's load and slip angle (two powers, two tangents, the load factor) is worked out once a step (`TireModel.prepare` / `force_k`) instead of in each of the 4-8 force evaluations of the sub-steps; the same arithmetic, the same lap.
- **The profiler records nothing unless in use** (`APEX_PROF` or the performance overlay): its calls sit in every car's physics step.
- **Bots follow and pass again**: `follow_cap` assigned the speed cap and the car to pass from inside a lambda, which GDScript captures by value, so no bot ever backed off or pulled out for a car ahead (only the safety-car cap worked). It is a plain loop now.
- Result then: 60.1 fps average, 31.4 fps 1 % low (process 18.7 ms, physics 6.3 ms a frame). **Both that and the 41.3 fps start were measured without the nearby cars**: since the Godot port, other cars took their LOD ranges from the model file, and they start at lod1, so none was drawn within 30 m x the preset's scale (120 m on Ultra), and lod1 went on to 520 m (fixed in `CarVisual`). With the cars drawn: **40.3 fps average, 15.7 fps 1 % low**, process time 24.8 ms against 14 ms of GPU: still CPU-bound. The slowest frames are on the climb from Raidillon up the Kemmel straight with the grid in view.

## Godot: realistic rear lamps (2026-11-16)

The user asked for realistic rear lights on every car. They were a whole material lit one flat red (lamp housings, indicators and lenses alike), and on four cars missing or wrong: the merge of identical materials had put the BMW M4's tail lamps into its glass and the AMG Evo's into its headlights, the Vantage's lamps are painted in its glass texture and the Ferrari's are an anonymous Sketchfab material, so neither had brake lights at all.

- **A glow map per lamp material** (`tools/godot/tail-lights.mjs`, run by `build-cars.py` after the LODs): drawn from the material's own colour map, lit where it is red, saturated and not dark, so only the LED strips and lenses glow; indicators, reversing lights and housings sharing the atlas stay dark, and materials named as tail lamps that are not red (an amber indicator glass, a grey plastic) do not glow. A material that already had a glow mask keeps its shapes, in red.
- **The Vantage and the Ferrari** name their lamp materials (`CarVisual.TAIL_LAMPS`, `--also`): the Vantage's glass, the Ferrari's red strip. The Vantage's glow maps are added to its installed models (they come from the web game's pipeline, which is not touched).
- **Light materials stay apart in the merge** (`car-lods.mjs`: tagged by role before `dedup`).
- **Levels**: off by day, tail lamps 2.2 with the headlights or at dusk, braking adds 4 (the same LEDs driven harder). Higher levels turned pink-white in the AgX tone mapping by day. Braking passes the bloom threshold, so it spreads a soft halo at night. A smoked cover over the lamps lets more of them through (the BMW M4 Evo's hid them), and glass that glows itself counts half.

## Godot: the full grid's slowest frames (2026-11-16)

With the nearby cars drawn, Spa at 1440p Ultra with a full grid ran at 40.3 fps average, 15.7 at the 1 % low. `tests/session_test.gd` now breaks down the slowest 1 % of frames (process, physics, render, GPU, physics steps) with a timeline of where the car was (`TIMELINE`), and `APEX_PROF_SPIKES=<ms>` prints the sections of each slow frame.

- **The HUD's tyre panel redrew the car's line drawing (about 10 ms) at every degree of tyre temperature** (`CarStatus`): it only shows the damage, so it is redrawn when that changes. A long frame put 3-5 physics steps into the next, which was long too: most of the slow frames started there, and it cost about 8 ms a frame on average.
- **Spa's near forest on the climb from Raidillon up Kemmel** was the slowest scenery (GPU 24.4 ms, 36 fps there with no other cars). The near models' range went from 0.6 to 0.49 of the preset's (108 m on Ultra), and the near trees cast shadows to 30 m, not 45 (`SpaLook.FOREST_NEAR_SCALE`, `FOREST_SHADOW`): 20.1 ms. Measured there: the full models' range (30 m) kept, as a shorter one showed a seam; shadow map size, AO, scenery and soft shadows cost nothing measurable.
- Result, two runs: **65.6 and 66.6 fps average, 43.2 and 43.8 at the 1 % low**, worst frame 24 ms. The slowest frames are now on the GPU (about 20 ms, Kemmel).

**The full grid is 10 cars** (measured afterwards with `tests/race_test.gd`): a room gives each car to one driver, and the line-up now has 10 cars, so the "11 bots" asked for in these measurements were 9 bots and the player. The old line-up of 25 cars allowed the room's 12.

## Godot: the rebuild's final checks and the APK (2026-11-16)

- **Checks**: `compile_all` (130 scripts), `settings_test`, `setup_codes_test`, `prngtest`, `lapdelta_test`, `replay_test`, `menu_test` (51), `chat_test`, `time_trial_test`, `roomtest`, `pack_test` (13), `simtest`, `features_test` (29, rendered), `ailap` (Spa 2:39.0, Zandvoort 1:47.1, no resets): no failures. `conntest` and `p2ptest` reach the live server and were not run.
- **A full offline race weekend at Spa** (`tests/race_test.gd`, new): one minute of qualifying, then 2 laps with the full grid of 10, every car driven by the AI. All 10 classified in order, all finished both laps, the field within 16 s at the flag; about 106 fps average at Medium in a 1280 x 720 window.
- **The APK** (`build/apex-ghost-godot.apk`, arm64, release): 1.58 GB, almost all of it the cars at full detail (the user: the size is fine). Signed with a new key (the old one is lost, as agreed: a phone with the old app must uninstall it first), kept outside the repo in `~/.config/apex-ghost/` and passed to Godot through `GODOT_ANDROID_KEYSTORE_RELEASE_*`. Spa is not in it: it comes as the download once the packs are hosted (until then a phone can fetch it from `tools/godot/pack-server.py` on the same network, `APEX_PACKS_URL`).
- The phone's frame rate with the full-detail cars is not measured yet: if it falls short, lighter phone models for the cars (lod1 with 2K textures for your car, lod2 for the others) are the first step.

**Bots share cars to fill the grid** (user's choice): once every car is taken, a bot gets one of the cars the fewest drivers have (`RoomCore._add_bot`), so a room fills its 12 places again; players still each hold their own car. Checked with `tests/race_test.gd`: a 12-car weekend at Spa, all 12 classified in order (two BMW M4 Evos and two Audis).

## Godot: the freeze on a crash, and the grey shape on the grid (2026-11-16)

- **Report: "when crashing a car, the screen freezes for a few seconds".** Cause: each hit dented the body on the CPU, copying the body's geometry and moving every vertex in GDScript, then recomputing its normals: 0.5-2.3 s a hit with the full-detail cars (`tests/dent_bench.gd`), several hits in a crash. Fix: `CarVisual.dent` keeps the impacts (up to 8, a hit near an earlier one deepens it) for the paint shader to apply on the GPU: 0.1 ms. Until the paint shader is in, the body does not deform (sparks, debris, smoke, the damage panel and the handling effects are as before).
- **Report: "a huge gray thing in the middle of the road that cars trespass", at Spa's start.** Cause: without car contact, another car near the camera faded to 15 % and no further, and other cars fade by stochastic transparency (alpha hash): a car right behind yours on the grid, between it and the chase camera, became a speckled grey shell over the road. Fix: such a car goes completely within 4 m of the camera and is whole from 8.5 m (`RaceSession.near_fade`). Cars already pass through each other without the contact rule (off by default).

## Godot: the web game's new HUD (2026-11-16)

The user asked for the HUD of the deployed website (web commit 78f0aeb, 2026-11-13) in the game:
- **The driver's dial** (`HudDial`, after `ui/dial.ts`) in the bottom right: a ring of revs round a dark face (white, amber in the shift zone, blue at the cut, the zones marked), the gear big with the speed under it, the headlight / TC / ABS / engine lamps beside the gear, the fuel as a bar below (litres and laps, pulsing when low). It replaces the shift lights, the rev bar, the speed and the fuel label; the HUD setting "rev lights" switches the ring.
- **The inputs widget** beside the dial, without the gear and the speed (they are on the dial): 400 px wide.
- **The relative list** bottom left over the tyres; **the map** under the lap times, 200 px wide.
- **The HUD scales to the window** on a computer: full size from 1600 x 900 up, smaller below (to 0.58), times the player's HUD size. A phone keeps its layout (the corners are the touch controls), with the dial in the bottom centre.
- `tests/session_test.gd` `SHOW_HUD=1` draws the HUD as the app does.

## Godot: audit (2026-12)

`docs/prompts/godot-audit.md`, ledger in `docs/audit/findings.md` (every finding with its evidence and state). Measured
outcomes of the fixes made (2026-12-08, 28 commits from c307458; check.sh PASS throughout, every physics / AI / timing
number unchanged):
- **Saves are atomic** (`JsonFile`: `.tmp`, `.bak`, rename): a save cut off mid-write read as `{}` (a new career, the
  settings, the championship, the device key gone); now its previous contents.
- **A race leaked 40 nodes, ~265 objects and ~3.5 MB** (the leak probe, 6 races): the replay's proxy and camera, the
  HUD's one-platform widgets; now 0 orphans a race (computer and phone layout). What still grows is the car model
  cache taking each grid's new cars (no bound: to measure on the phone).
- **Money:** claimed pass tiers were claimable again after each restart (JSON floats against `Array.has(int)`); a race
  alone paid a win and the prize money.
- **Championship:** from round 2 nothing was scored (every round's key was `SOLO1-2`); any offline race on the next
  round's circuit counted as the round. Each round has its own id now.
- **Network:** a failed join waited for ever (a signal lambda typed `int` for a String code); requests had no timeout
  (now 20 s); a 401 on resume forgot the device key (kept now).
- **Physics:** one non-finite step (a solver blow-up) left the wheels' state NaN for the session; the safety net now
  also checks velocity and orientation and puts the state right.
- **Release:** the dev tours (`APEX_AUTO`, `AUTODRIVE`: AI-driven races for rewards) ran in release builds; debug only.
- Left for the user (server deploys, the phone, behaviour choices): lap times from client stamps (43 s window), bumps
  at any distance, the pit lap reported valid (server parity), remote car smoothing, the slipstream's frame-rate
  dependence, the clock ping's rate (quota), tests running on the developer's own saves, attribution in the release.

## Godot: the HUD as the website's, again (2026-12-08)

The user: "change the HUD for the same one the website has or looks like". The website's race HUD (a screenshot of the
desktop game, `pnpm dev`) had moved on since the port of 2026-11-16 (its Le Mans Ultimate pass); the website has no
phone HUD (it shows "desktop only" on a phone), so the phone keeps its own layout.
- **The bottom-right cluster together**, as the web's: the inputs, the tyre panel, the dial, bottoms aligned.
- **The tyre panel** (`TyreWidget`, after `ui/tyreWidget.ts`) replaces the status instrument (`CarStatus`, removed):
  the four tyres from above in their temperature's colour with the tread used inside and the °C beside, the brakes as
  arrows in their heat's colour, the wings and the frame in their damage's colour, the water and oil temperatures
  under it. The HUD setting "Tyres and damage" switches it.
- **Water and oil** (°C): the web's formula (load and airflow, 30 s and 70 s time constants), computed by the session's
  HUD feed each frame for your car: only shown, so not in `Vehicle.step` (the physics and its numbers are unchanged).
- **The dial**: the face see-through (the web's 0.42-0.5 alpha), the throttle and brake as arcs inside the ring (up the
  left and the right, 35 % of the sweep), and the fuel and the tread left as bars across its foot (tread pulses under
  25 %).
- **The inputs widget** at 200 x 56 (the web's canvas drawn at half size), not 400 x 112.
- **The relative** alone at the bottom left (the HUD editor's "tyres" block keeps its key for saved layouts).

## Godot: no brands, and your own paint (2026-11-16)

The user asked to delete every brand from the game, cars and maps, and to make the cars customisable from the car menu (colours and the like). Their answers: invented car names, the circuits keep their place names, everything visible on the cars goes (badges, tyres, cockpit too), and the paint choices are body colour, second colour and design, race number, rims and calipers.

- **Names**: the cars go by invented names and makers (`CarsDb.BRAND_FREE`: Hartwell Vanguard GT3, Kessler RS10 GT3, Vogt R6 GT3 / Evo, Corsari V6 GT3, Ardent V8 GT3, Halden Sabre GT3, Steinmark S8 GT3 Evo / Evo II, Wrenfeld F6 GT3 R), and their facts name no engine maker or team. The ids stay (setups, records, the server's lists).
- **The paint** (`CarPaint`, `shaders/car_paint.gdshader`): the livery material of every car becomes the driver's paint: a colour, a finish (gloss, metallic, matte, pearl), a design in a second colour (stripes, two-tone, fade, side stripe, hoop) and the race number on both doors and the bonnet. Designs and numbers are placed in the car's own space, so they fit every model whatever its UV layout. The crash dents move the body's vertices in the same shader. Decals, banners, stickers, logos and number plates are not drawn; rims and calipers take the driver's colours without their textures; tyres are plain rubber.
- **Paint tab** in the race weekend (between Car and Event): your car turning (`CarStudio.Preview`), the choices beside it; each change shows at once, is kept in the settings (`livery`) and goes to the room (`setLivery`: rooms this app hosts show each driver's paint; bots and drivers without one get a fixed scheme from their id and number).
- **The menus' car pictures** are rendered in the game from the brand-free cars (`CarStudio.picture`, in your paint) instead of the shipped thumbnails and photos, which the exports now leave out.
- **The safety car** is the same paint in race-control green with a white side stripe.
- Tests no longer write the player's settings (a menu test had saved a livery and a last car into them).

## Godot: pit lane, garages, peripherals, triple screens (2026-11-16)

From the user's list (DECISIONS: the rest follows):
- **No car contact in the pit lane**: with the contact rule on, a car in the pit lane passes through the others and they through it (`RaceSession.pit_lane_contact`; an online driver's stand-in body by the standings' in-pit flag). Out of the lane it is solid again only once no car is within 5.5 m.
- **No driving into the garages**: an unseen wall just behind the measured garage fronts along the boxes (`_build_garage_wall`, `PitLaneMonitor.garage_front`), on its own collision layer that every car meets: a bot in the pit lane has its other walls off to get through the narrow entry and exit, and drove into the buildings.
- **No people in the boxes**: the pit crews are off (`SHOW_PIT_CREWS`); the stops' timing and service are the same.
- **Wheels, pedals, shifters, handbrakes** (`DeviceBindings`, `DeviceSetup` in Settings → Controller): every driving function bound to any axis or button of any connected device, several devices at once (a wheel base, separate pedals, an H-pattern shifter, a handbrake), each axis calibrated by moving it (its rest and far end; the wheel turned left first so either direction of axis works) and kept by device name. Bound devices drive the car as a wheel does (direct steering with the soft lock, linear pedals); an H-pattern position selects its gear (the gearbox manual while one is bound); paddles and buttons press the game's actions. Checked with simulated devices (`tests/devices_test.gd`, 14 checks). Force feedback needs a native plugin Godot does not have: not done.
- **Triple screens** (`SideScreens`, Display → Side screens / Side screen angle): while racing, a native full-screen window on the monitor left and / or right of the game's, drawing the same world from the camera in use turned by the centre view's width (views meet edge to edge) or the player's angle. Checked on this PC's two monitors.
- `tests/race_test.gd` `RULES` sets the room's rules (a mandatory stop, car contact) and checks the garage wall.
- **Parts fly off in crashes** (the user: "bumpers flying off"): the models' bodies are one piece, so `tools/godot/car-parts.mjs` (run by build-cars.py) cuts the parts out of the body by where they sit, the same way for every car: the front bumper and splitter, the rear bumper and diffuser (the outer half of each overhang, below 62 % of the height), the rear wing (above 82 %, behind the rear axle; heights from the 0.5th-99.5th percentile, an antenna does not set the top). In the game a bumper comes off when its zone of damage passes 0.45 or one hit adds 0.25, the wing at 0.7 (`RaceSession.tear_parts`, other drivers' cars from their damage updates too): it is hidden on every level of the car and flies as a piece of debris with its mesh and a box round it (the car's velocity, the hit's push, a tumble), lands on the track, stays 25 s (24 pieces at most); a bodywork repair puts the parts back. Shown with `tests/session_test.gd` `CRASH=<s>`.
- **English only** (the user): the Spanish translation (`I18nExtra`, `data/i18n_es.json`, left out of the exports), its export from the web game (`tools/godot/export-i18n.mjs`) and the language setting are gone; `I18n.t` only fills in placeholders, kept as the one place every text goes through.
- **Deeper setup** (the user: "improve the advanced settings, deeper into physics"): the briefing's Advanced page adds springs (7 clicks, front / rear), alignment (static camber and toe per axle), the differential (preload in Nm, locking on and off power), brake pressure and brake ducts, final drive (±3 steps of 2 %) and the engine map (race / lean / save fuel). Each is in the physics: springs scale the wheels' rates; camber moves the camber-grip curve against the tyre's design alignment; toe turns each wheel in or out; preload and coast locking replace the differential's fixed values; ducts cool the brakes (and a little the tyres); brake pressure scales the brakes' torque; the final drive scales the gearing; the maps trade power for fuel. Setup codes and saved setups carry them (validated, clamped). At their neutral values the physics is as before (`tests/ailap.gd`: the same Spa lap with and without them, 2:39.021; it moved 22 ms from 2:38.999 with the garage layer added to every car's collision mask earlier the same day).

## Godot: cars' look, headlamps, badges, and the store preview (2026-11-17)

- The paint shader shades a car as a baked occlusion map would (darker towards the ground and on downward faces), has
  metallic flakes up close, and draws the wing, splitter, sills and diffuser in carbon (or the body or second colour:
  the Paint page's Aero). A contact-shadow decal sits under every car; your car carries a reflection probe on High and
  Ultra (cars on render layers 3 and 4 so neither shades or reflects itself); the presets' "ao" now switches on SSAO
  (it never did); SSR on Ultra. Measured: Spa, Ultra, 1080p, 83 fps with the probe, 82 without.
- The Vantage was the one car still on the web game's simplified models (135k / 70k / 18k triangles against its
  378k): misshapen, panels collapsed and open. Now as the others. The menus drew every car from its far model; now from
  the near one.
- Headlamps are set up by what each part is (glass, reflector, lamp) instead of every LIGHT_HEAD_ material glowing
  flat white; the Vantage's headlamps have their own material (tools/godot/head-lamps.mjs) so they light.
- Modelled badges (Audi rings, Mercedes stars, Porsche crest, Ferrari horse) are removed by
  tools/godot/debrand-mesh.mjs; godot/tests/headlights_sheet.gd MODE=badges shows every nose and tail to check.
- The store is a preview only (the user: "dont make it work, just show me how it would be"): Store tab with coin packs
  (500 / 1,100 / 2,400 / 6,500 / 14,000 for €4.99-99.99), what coins buy shown on your car, the welcome pack (€2.99),
  first-purchase double coins, a weekly deal, promotional codes, invites. The checkout shows the payment step with the
  pay button off; the balance is a session-only number. Making it real needs Stripe on the PC, Google Play Billing in
  the Android app (Play requires it for digital goods), and the server holding balances, codes and referrals.

## Godot: CorsaGhost, sign-in first, no brands on the circuits (2026-11-17)

- The game is CorsaGhost: logo, icon (tools/godot/icon.svg), window and Android app name, package id
  app.corsaghost.racing (a new install on phones), APK build/corsaghost.apk. On a PC the saved data moves once from the
  old "Apex Ghost" folder. The server's addresses keep the old name (changing them is a redeploy).
- The game opens on a sign-in screen (the user: signed in before the menu); the menu has no sign-in. "Play offline"
  (solo only) appears only when the server cannot be reached; a server without accounts goes straight to the menu.
- Circuits: the boards that read APEX GHOST read CORSAGHOST (tools/godot/rename-signage.mjs); Spa's built props carry
  invented names (build_prop_textures.py: Audi Sport, Fanatec, TotalEnergies, Laune, Classic 21 gone); the Spa and
  Zandvoort models' own sponsor textures are painted over with invented names (tools/godot/debrand-maps.mjs and .json:
  Coca-Cola, TOTAL, Uniroyal, DHL, ALD, Classic 21, Silverstone, Assetto Corsa, alpinestars; MyLAPS, ADVAN, Kumho,
  Hörmann, McGregor, Formido...). Circuits' own names and signs stay. The menu photos are shot again in this game
  (brand-free cars and boards).

## Physics pass, 2026-11-17: unsprung mass, tyre enveloping, anti-geometry, load-dependent peak slip

What the sims model and the web car did not (researched: Jolt's VehicleConstraint / WheeledVehicleController, the
Godot driving projects AdvancedVehicle and VitaVehicle, kerb-impact and tyre-model papers):

- **Unsprung mass and the tyre's spring** (`CHASSIS.unsprungKg` 45 kg a corner, `tyreRateN` 300 kN/m, `tyreDampNs`):
  each wheel is a mass between the suspension spring and the tyre, integrated in 4 sub-steps a physics step. The
  tyre's load is what its spring carries, so over bumps and kerbs it rises and falls with the wheel (wheel hop). The
  body keeps the whole car's mass (a body of only the sprung mass accelerated, braked and cornered ~12 % harder); the
  wheels' mass only adds inertia to their vertical motion. The road's push across the suspension axis goes through the
  links (straight to the body), the spring's along it.
- **Tyre enveloping:** the road is sampled under the tyre at ±9 and ±18 cm and the wheel rolls over it as a ring of
  its radius, so a kerb's edge is a rounded rise, not a step in one point.
- **Anti-dive 30 %, anti-lift 15 %, anti-squat 40 %:** that share of the longitudinal force goes into the body at the
  centre of mass's height. `tools/sim/platform.ts`: nose dive from 200 km/h 1.17 → 0.80°, squat 0.32 → 0.19°.
- **Peak slip later under load** (the Godot port's tyre, racing tyre data): peak slip angle × (Fz/Fz0)^0.25, slip ratio
  × ^0.1; a more progressive slide (85 / 84 % past the peak). The AI and the keyboard filter use the axle's current
  peak (`Vehicle.peakSlip`).

Results: braking and cornering grip unchanged (200→0 km/h 85 m); trail-braking slide ~2.5° (was ~4–5°); Spa AI lap:
no spins or resets, ride heave rms 1.33 → 1.17 m/s², worst jolt 14 → 8 m/s², ~1 s slower (the AI's speed plan still
assumes the old peak; retune AI_GRIP if needed).

## Godot + server: coins, codes, invites, ranking, room regions (2026-11-18)

- The server keeps each account's coins (with a ledger), Driver Rating and race count (apps/server/src/economy.ts
  for the rules, accounts.ts for the storage). Coins come from finished online races (25, +50 podium, +100 win,
  +50 the first of the day: only the game server reports results, a client cannot award itself coins), promotional
  codes (once per account; WELCOME500, CORSAGHOST, SPA2026 to start with) and invites (300 to the new driver, 500 to
  the one who invited them after their third race; a code within the first week). The Driver Rating moves only in
  races with at least two signed-in drivers (not alone against AI cars).
- The game shows the server's balance, history, codes and invite when signed in; buying coins and spending them stay
  a preview (everything on the Paint page stays free until the store opens). Career › Ranking lists drivers by
  Driver Rating (everyone or friends). Sign-up takes an optional invite code.
- Settings › Account › Online › Room server: a host can put a new room in a region (Cloudflare location hints) for
  friends far away; by default it runs near the host.
- APIs: GET /api/wallet, /api/invite, /api/ranking; POST /api/redeem, /api/invite/apply, /api/account/password;
  POST /api/rooms takes {region}. Not deployed until the user says so.

## Godot: the name is GridCorsa (2026-11-18)

- The user chose GridCorsa, the web game's and website's name since 2026-11-17, over CorsaGhost: the Godot app's logo
  (GRID white, CORSA crimson, as the website), icon (a slanted G over its grey ghost, tools/godot/icon.svg), window
  and app name, package id app.gridcorsa.racing (a new install again on phones), APK build/gridcorsa.apk; the saved
  data moves once from the CorsaGhost (or Apex Ghost) folder. The boards that carried the game's name read GRIDCORSA
  (debrand-maps.json, rename-signage.mjs, Spa's props); the promotional code CORSAGHOST is GRIDCORSA (not deployed, so
  never used); the menus' photos are shot again (tools/godot/menu-photos.sh).

## Godot: the Nürburgring GP with Spa's look (2026-11-18)

- SpaLook takes a profile per circuit (SpaLook.use / _p): Spa's is empty (its constants, unchanged: the same 35 / 5 / 13
  materials), the Nürburgring GP's is NurburgringLook.PROFILE (the web game's model, assets/track). It reuses what was
  built for Spa: the clear-afternoon grade (AgX), the scanned road (Poly Haven asphalt_track 4K) at Spa's measured
  albedo over every layer (the GP's layers were 0.07-0.23: bands of grey), the kerbs' paint repaint, the green paint,
  the lawn photo (a deeper tint: the GP's lawns are open to the sky), concrete / metal / paint grain on High and Ultra,
  the catch-fence wire, the scanned spruces and beech (trees_spa.glb, rebuilt by build_trees.py), the scanned
  spectators on the GP's stands, and far hills from Copernicus heights and ESA WorldCover (build_far.py made general:
  any circuit's track file and tiles; the GP fitted onto OpenStreetMap by tools/asset-pipeline/far/geofit.py, 5.2 m
  mean). No reference video: Spa's measured values stand in (same climate, same paint).
- Ultra 1080p with 8 AI cars: 53.7 -> 47.2 fps. On a phone without the Spa pack the shared textures and trees are
  absent and the GP keeps its old surfaces and trees (each step checks its files).

## Godot: the bots on the lap-time optimiser's racing lines (2026-11-18)

- The user asked the bots to take the corners as real drivers do, for the best lap at each circuit. Sources:
  - the racing-line basics: Wikipedia "Racing line", Trophi.ai, simracingcockpit.gg and Purpl (outside-inside-outside,
    the late apex before a straight, sacrificing the corner that leads onto a short one);
  - the physics of the minimum-time line: Linköping MSc thesis 08/EX/4074;
  - the corner-by-corner guides: Track Titan and Coach Dave Academy for the Nürburgring GP and the 24h layout.
- What those guides do by hand, the lap-time optimiser in tools/sim/raceline.ts already does: it moves the line point by
  point until the simulated lap stops improving, and gives late apexes where a straight follows. ai.gd now reads its
  file (data/racelines/<layout>.json: opt, alt, lo, hi in cm) before building a min-curvature line of its own.
  - The line is kept 0.6 m inside the file's limits (LINE_MARGIN, at most a quarter of the width). On the bare optimum
    the bots touched the grass every lap and were reset.
  - Bots below skill 0.85 drive the cautious line (alt), blended towards the optimum up to skill 1.0.
- New lines: Nürburgring GP (the optimiser's estimate 1:53.4 against 2:07.0 on the old line) and the 24h layout.
  Zandvoort with its line: 1:46.86, no resets. A run of the real-time learning (ai_learn.gd) on the new line made it
  no faster (1:47.02) and was not kept. A learned file is kept only when a bot lap with it beats one without.

## Godot: Silverstone (2026-11-19)

- The user added RESOURCES/CIRCUIT-MODELS/silverstone-circuit-2024-layout.zip (the 2024 GP layout, an Assetto Corsa
  export like the Spa source) and asked for it in the game with the most realistic look.
- The build, in order:
  - tools/asset-pipeline/silverstone/prep.py (Blender) names the materials (asph_ss_*, curb_ss, ...), splits the run-off
    from the racing surface and turns the edge lines painted in the road atlas into 12 cm strips (lines_ss). The strips
    give the track limits and stay visible once the scanned asphalt covers the atlas.
  - The track analysis, collision and render chunks run as for Spa: config.json is kept out of maps/, so the web game
    does not build the circuit.
  - track.mjs writes godot/data/tracks/silverstone.json (5906 m, 169 gates, 12 grid slots, the pit lane from
    OpenStreetMap; the track limits 94 % on painted lines).
- The look is SilverstoneLook.PROFILE, Spa's treatment:
  - the scanned asphalt at Spa's albedo, the source's rubber decals blended, and the kerbs' paint repaint;
  - the lawn, grain on concrete, metal and paint, and the catch fence;
  - the scanned spectators on the gstands1 stands;
  - an English summer sky: a little more haze and cloud than Spa's;
  - targets for the source's white multi-layer base textures (the gravel borders, the concrete), which glared white;
  - far terrain from Copernicus and WorldCover. Silverstone is west of Greenwich, so build_far.py names W tiles. The
    land around is 41 % crops, 39 % grass and 16 % trees, and the geofit is 9.4 m mean on OpenStreetMap's GP ways.
- Brands painted over (tools/godot/debrand-maps.json): eBay and Adrian Flux boards, Hilton Garden Inn on the hotel
  (GRIDCORSA HOTEL), the model author's flags, the BRDC crests, the BRSCC and Mercedes marks on the ambulance, the
  IBUZ vans and a sponsor's lion and lettering painted on the run-off. The circuit's own names stay (Silverstone,
  Brooklands, Stowe).
- The bots' line is from raceline.ts, which now reads a Godot track (TRACK_FILE and TRACK_ROOT, with RACELINE_OUT for
  the output). The optimiser's estimate is 1:50.7 (2:13.6 on min curvature). A bot lap is 2:10.7 with no resets, 9 %
  off the line's quasi-steady 1:59.6, as at Zandvoort.
- Ultra at 1080p with 6 AI cars: 72.6 fps (GPU 6.5 ms).
- It is a downloadable pack, as Spa is (200 MB: build-track-pack.py `silverstone`, out of the app's export). Its
  scanned textures, trees and crowd come with Spa's pack; without that pack, the model's own surfaces are used.
- Lobby: the GB flag, Silverstone, United Kingdom, 1948. Climate: 150 m. Menu photos shot with
  `TRACKS=silverstone tools/godot/menu-photos.sh`.

## Godot: the road colours at Zandvoort and the Nürburgring, Zandvoort with Spa's look (2026-11-19)

- The user reported important colour problems on the road at Zandvoort and the Nürburgring, and asked for an ultra
  realistic Zandvoort.
- Zandvoort before the fix:
  - Its racing surface texture (asph_zv42, 128 x 64 px) averages 0.055 linear, and the other asphalt (asph_zv96: the
    run-off, the pit apron and the racing line in places) 0.24. On screen that was a near-black road with blurred bands,
    in a grey apron.
  - It had no look of its own, so its sky and scene were overexposed.
- ZandvoortLook.PROFILE gives it Spa's treatment:
  - the road: both asphalts on the scanned asphalt at Spa's albedo (one value: asph_zv96 is road too), the rubber band
    at half strength, the skid marks blended;
  - the trackside: the kerb repaint, the lawn (grass_zv97), and grain on concrete and metal;
  - the dunes (sand, marram grass, the aerial-photo scrub) keep their own textures and grow no mown 3D grass;
  - a coastal haze;
  - 1,850 scanned spectators on the single seats of the stands. Crowd.seats_on_stands has a single-seat mode for these:
    profile seat_m, one person per seat pan.
- The Nürburgring before the fix:
  - its wide run-off aprons (travert, which the model textures as grass-paver blocks) kept their pale, flat texture
    beside the dark road;
  - its artificial turf was repainted to Spa's green paint and came out a pale mint.
  - Both are fixed: the aprons are on the scanned asphalt at the run-off's shade, and the turf is a turf green.
- The gravel traps of all four circuits are a scanned gravel (Poly Haven gravel_floor, CC0) in world space
  (SpaLook._scan_surface, profile "scans"). Zandvoort's 128 px gravel was a blurred, tiled orange.
- Far terrain for Zandvoort:
  - Copernicus and WorldCover, with the geofit 2.5 m mean on OpenStreetMap's Zandvoort ways;
  - the far shader now draws water and bare sand from a second cover texture (far_cover2.png, which build_far.py
    writes). The North Sea is 47 % of the ring: a dark grey-green with swell and chop that reflects the sky.
- Eye adaptation: its light measurement is clamped to sensitivity 120-200 (was 60-220).
  - With the wider range, Zandvoort's open views (dark lawn, dunes, much road in frame) lifted the road from 115 to
    200-230 on some stretches. Now the lap's road reads 120-169 (p10-p90), against 115 with adaptation off.
  - Spa, the Nürburgring and Zandvoort without adaptation read 117 / 75 / 114 on the same test (the chase camera at
    midday). The adaptation evens them out, and now pumps less.
- Ultra at 1080p with 4 AI cars: Zandvoort 80.7 fps, the Nürburgring 77.5. New menu photos for both.

## Godot: the Nordschleife with the GP's look, the rubber decal neutral, one exposure for every circuit (2026-11-19)

- The 24h layout (map "nordschleife") had no look at all, the GP stretch included. NordschleifeLook.profile() is the
  Nürburgring's profile with the Nordschleife model's few generated materials added:
  - the asphalt on the scanned road, the lawn, the kerb repaint, metal grain on the barriers;
  - Spa's forest limits;
  - its far terrain about the whole lap (build_far.py FAR_MODEL_DIRS=godot/assets/track, so the GP's model is counted;
    the model's terrain already covers 144 km2 and meets the real heights within 0.4 m).
  - Ultra 1080p with no AI: 87-116 fps.
- The generic rubber decal (RoadWear, drawn where a circuit has no rubber of its own: the Nürburgring GP, the
  Nordschleife) halves whatever it covers on purpose, as every multiply pass does (mul_gain). Without its own look, a
  circuit was tuned with that halving; the looked circuits' road colours are fitted without the decal. So the decal
  halved the GP's whole road: 75 / 255 on screen against 123 without it. On a looked circuit it is now neutral except
  for the rubber (unit_gain 2).
- Eye adaptation scale 0.3 (0.4). On average it brightened every circuit's fitted exposure by about a third. The
  road's median on the midday chase-camera lap is now Spa 141 (its value fitted to the video: 140), the Nürburgring
  134, Zandvoort 133, Silverstone 130.
- Silverstone: the light concrete row of the road atlas (the run-off's pale strips) is darkened by 0.55 with its grain
  kept (debrand-maps "mul"). The colour fit had lifted it to near white.

## Godot + server: the online licence and Safety Rating (2026-11-19)

- The backlog's licences, online: the offline career's licence (Rookie, D, C, B, A, Pro) and Safety Rating (start 2.50,
  ~100 corners an incident point is neutral, promoted at 3.00 from Rookie and 4.00 above, a promotion costs 1.00,
  below 1.00 a class down) now also exist per account, moved by online race and qualifying sessions
  (apps/server/src/economy.ts licenceAfter).
- The game server judges the incidents, not the driver's game:
  - off the track 1 point: one per track-limits excursion or shortcut the lap tracker sees, none when a hit forced
    the car off;
  - a reset 4;
  - contact 4 for each car, only while the contact rule is on, only when the server has the two cars within 10 m (a
    client cannot hand anyone incidents from afar), at most once in 2 s (a scrape is one incident).
  - Wall hits are in the car's physics on the driver's own machine, so the server cannot see them and they do not
    count online.
- The corners are the laps times the circuit's turns (else one every 400 m).
- Shown: the menu's driver chip (the online licence when signed in), Career › Profile (an Online licence row: licence,
  Safety Rating, the last session's change) and the Ranking (a licence column).
- The wallet API returns licence, sr and srLast. Tests: apps/server economy and room tests (the rules; a contact
  believed only side by side, once in its window), godot/tests/economy_test.gd against a local server.
- Not deployed until the user says so.
- Silverstone online (found while adding the licences): the room server times online laps on its own copy of each
  layout (packages/shared/src/generated/tracks-race.json, written by the web game's optimize.mjs). Silverstone, the
  app's only, was missing, so an online session there was timed on the default circuit's gates.
  tools/asset-pipeline/silverstone/track.mjs now writes its entry too (the gates, sectors and pit distances, 18 turns).
  The server's tracks test lists the app-only layouts and times a lap on each.
- Career: "Flat through Maggotts" (win at Silverstone); "Globetrotter" now asks for Silverstone too (once earned it
  stays).

## Godot: the bots learn Silverstone and Zandvoort on the new lines (2026-11-19)

- Found in a full Silverstone weekend (tests/race_test.gd, 12 cars, every one classified, 41 fps on High): the bots
  collected 5-55 s of track-limits penalties. tests/ailap.gd now counts a bot's excursions as a race judges them
  (TrackLimits; OFFLIST=1 where). At the race skills (0.88-0.97):
  - Silverstone: off 7 times a race at 0.9, at Becketts-Chapel, with 2 resets;
  - Zandvoort: off 6 times, at Scheivlak;
  - Nürburgring and Spa: none at 0.9 (some at 1.0).
  The line itself keeps 0.6 m inside the white lines; a wider margin stopped the excursions but cost 4 s a lap (0.9 m).
- tests/ai_learn.gd (real time, 6 laps) taught both circuits on the optimised lines. The learned grip (data/ai_learned)
  takes the speed off only where the car slid or went off:
  - Silverstone: 0.9 2:14.4 / 7 off / 2 resets -> 2:09.4 / 0 off; 1.0 2:10.5 / 2 off -> 2:10.4 / 0 off.
  - Zandvoort: 0.9 1:46.8 / 6 off -> 1:45.6 / 0 off; 0.95 1:46.6 / 6 -> 1:46.1 / 0; 1.0 1:46.9 / 3 -> 1:47.1 / 0.
- This morning's judgement (keep a learned file only if it is faster) is corrected: a learned file is judged on the lap
  and the excursions together, since in a race each excursion past the warnings costs 5 s.

## Godot: Barcelona-Catalunya and Shanghai (2026-11-20)

- The user added RESOURCES/CIRCUIT-MODELS/barcelona-catalunya-grand-prix-2023-layout.zip and
  shanghai-international-circuit-2018-layout.zip (Assetto Corsa conversions like Spa and Silverstone) and asked for
  both with the most realistic look.
- The Silverstone pipeline made general, in tools/asset-pipeline/circuit/:
  - prep.py (Blender, driven by <id>.json "prep": renames, faces to hide, an optional atlas split, optional
    synthesised edge lines);
  - the track analysis, collision, render and far terrain as for Silverstone;
  - track.mjs (the track file, the index entry and the game server's entry).
- Both models are in true metres (fitted onto OpenStreetMap at 1:1): Barcelona 6.3 m mean, Shanghai 3.8 m. The
  centrelines are 4,643 m (the real lap 4,657 m) and 5,390 m (5,451 m).
- Barcelona keeps the old chicane (the layout before 2023) beside the new final sweep, and OpenStreetMap still has it.
  The trace turned into it, and a first exclusion cut the real road, sending the trace across the grass into the pit
  lane (the bots then stuck at 4,019 m with 20 resets). track_analysis.py now takes "traceExclude" polygons, taken out
  of the masks the trace and widths read (not the collision). Barcelona's polygon is built from the lap's own
  centreline: the arc's inner edge + 3 m.
- Looks (BarcelonaLook, ShanghaiLook: SpaLook profiles):
  - Barcelona: a dry, clear Catalan afternoon. The run-off paints come out green, red, yellow and pink (the export
    had left them all a flat grey), and there is a drier lawn and the stone pines.
  - Shanghai: a humid, hazy Yangtze-delta afternoon. Its compressed model (256 px textures) is carried by the scanned
    road and gravel and the grain layers; the paddock and pit asphalt (near black: a specular mask read as colour)
    are brought to a pale grey.
  - Both: scanned road and gravel, kerb repaint, lawn, grain, catch fence, scanned spectators on the stands (40,000
    and 39,000 at full density), and far terrain from Copernicus and WorldCover.
- Brands painted over (debrand-maps.json):
  - Barcelona: AWS, #SpanishGP, Motorola, Repsol, DHL, Michelin, Total, Visit Portugal, Pirelli, Rolex, Ricoh, la
    Caixa, Monster Energy, Fanatec, SimRacingHUD, SRHF1, the F1 logos and an ice-cream brand.
  - Shanghai: Emirates, Heineken, Petronas, Pirelli, Allianz, Rolex, DHL, the F1 1000 artwork with real drivers'
    faces, and screens showing F1 broadcasts.
  - The circuits' own names and crests stay.
- Bots: lines from raceline.ts (estimates 1:33.8 and 1:55.4). Barcelona at skill 0.9-0.95 laps in 1:44.0-1:44.5
  with no resets or excursions; Shanghai 2:06.4-2:07.6. Downloadable packs as Silverstone.
- Ultra 1080p with 4 AI cars: Barcelona 89.8 fps, Shanghai 76.5. Lobby flags, places and years, climate,
  achievements, menu photos and grass masks.
- Also: the Nürburgring short layout's learned grip (1.0: 1:49.0 / 8 excursions -> 1:46.8 / 2; 0.9: 1:44.7 / 2 ->
  1:44.3 / 1). The GP's run made it slower with an excursion, so it was not kept.

## Godot: Monza, Imola, Suzuka, Albert Park and Interlagos (2026-12)

- The user added five more models to RESOURCES/CIRCUIT-MODELS ("add them the same way you have done until now"): Monza
  2020, Imola 2024, Suzuka 2001, Albert Park 2018, Interlagos 2023 (its zip says "failed import"; the model is whole).
  Built as Barcelona and Shanghai, brand-free, private models in downloadable packs.
- Fitted onto OpenStreetMap, the laps lie on the real tracks: mean distance Imola 1.4 m, Suzuka 2.2 m (but the chicane and
  130R, rebuilt in 2003), Interlagos 3.4 m, Monza 5.2 m, Albert Park 1.3 m where it runs on public streets. All at 1:1
  except Monza (0.8 % small). Clean AI laps do not prove the route: Monza's lap first ran over the second chicane's
  run-off, 22 m off, with clean laps.
- Bots (skill 0.97, 120 / 60 Hz, no resets on any): Monza 1:55.0 / 1:54.9, Imola 1:50.3 / 1:50.5, Suzuka 2:11.7 / 2:13.2,
  Albert Park 2:03.4 / 2:03.6, Interlagos 1:37.9 / 1:38.0; 0-3 excursions. Their learned grip comes from
  tests/ai_learn_headless.gd: ai_learn.gd's rule at a fixed step, without a window, new tyres each lap (worn ones taught the
  wrong grip), several circuits at once.
- Colours. The user: "we have the same problem as before in multiple occasions: the colors". Each cause was in how the
  source's materials were read, not in the light:
  - a piece of road outside the look's road_re (added to close holes, or a photo of painted asphalt kept whole) is a
    patch of another tone. Now every road surface takes the one scanned asphalt, and the paint of such photos alone is
    laid over it (circuit/textures.py keyPaint, prep.py underlay);
  - Assetto Corsa textures that are black where see-through (its shader coloured them) came out black: textures.py fill;
  - a see-through layer drawn solid (Albert Park's tyre marks) is a dark, striped road;
  - gravel targets near 0.33 read as white in the sun: 0.25; firs in Lombardy and Melbourne: no_conifers.
- Two faults of the pipeline, in shipped circuits too:
  - track_analysis.py rotated every centreline's heights 30 m along the lap (a smoothing read a global the loops
    overwrote): up to 3 m off the road at Suzuka, 1.9 m at Barcelona, 2.3 m at Shanghai, 1.2 m at Silverstone, where a
    reset car was put back under the road on slopes. Those three corrected: within 0.15 m, AI laps within 0.07 s.
  - build_far.py took the elevation model's longitude spacing as 1.5", true only from 50 to 60 degrees north: the hills
    round Barcelona and Shanghai, and at first all five new circuits, were another place's. Read from the file now.
- Rendered tests run off-screen and silent (tools/godot/offscreen.sh; the user: no window, no sound).

## Godot: the mobile layout, after the user's references (2026-11-20)

- The user put 28 screenshots of a free-to-play mobile racing game in RESOURCES/UI-MOBILE-REFERENCE and asked for a
  phone UI like it, with ads for revenue (not set up) and a career inspired by it. Its layout and features were
  taken; its name, branding and art were not.
- Display › Menu layout: Automatic (the phone layout on a touch screen), Phone or PC. APEX_MOBILE_UI=1 forces it.
  The PC menu (MenuScreen) is unchanged.
- MobileHome, the garage:
  - your car turning in the middle, with arrows to change it;
  - the left column: the season pass (tier, XP, rewards to claim, time left), the week's featured event (double
    credits) and a special offer;
  - top right: contracts, friends, settings, credits and coins;
  - right: the free bonus (a rewarded ad), the daily-wins chests, the championship and the daily wins (x/6);
  - the bottom bar: Shop, Cars, Paint, Contracts and RACE.
- MobileModes (RACE):
  - the categories down the left (Career, Events, Online racing, Quick race) and photo cards on the right;
  - Career: six class cups (Rookie, D, C, B, A, Pro; 3-5 races each on the six circuits, rising AI level). A cup opens
    at a number of trophies. A race gives 3 trophies for a win, 2 for a podium and 1 for a top-six finish; the best
    counts, and new trophies pay credits.
  - Events: the featured race, the championship, Time trial.
  - Online: create room, join, host on this device, friends.
- MobilePass: 30 tiers over a 42-day season, free rewards above and premium below. The premium track is a store
  preview (the checkout preview, no payment), so its rewards stay locked.
- Progression (user://progression.json): trophies, pass XP and claims, three daily contracts (the same for everyone
  that day), daily wins and chests, the free bonus every 4 hours, and the interstitial's cadence.
  - Every offline session gives pass XP and advances the contracts.
  - Credits are the career's (CareerData coins). Store coins are only ever added to the offline preview balance; when
    signed in, only the server awards them.
- Ads (MobileAds), placeholders only: no network, nothing fetched.
  - Rewarded: the free bonus, and double credits after a race; the reward only when the stand-in has run to its end.
  - Interstitial: every 3 offline races, after the rewards, never after a doubled race, never during one.
  - A real network (AdMob through an Android plugin, with consent) replaces MobileAds._show().
- After an offline race the Total rewards panel lists the trophies, credits, pass XP, contracts advanced and any chest,
  with the double-credits offer. After a 3-trophy win, once a week at most, a rate-us prompt.
- A cup race is a solo room with a 2-minute qualifying (the room's minimum is 1) and the race; its AI level is
  restored afterwards, also when the race is left before it was run.
- Tests: tests/progression_test.gd (22 checks, dry: nothing saved), tests/mobile_shots.gd (every screen at 20:9).
- Also: Shanghai's learned grip (skill 0.95: 2:07.6 with 2 excursions -> 2:07.3 with none; 0.9: 2:06.4 -> 2:08.1, no
  excursions either way). Kept: an excursion costs more in a race.

## Godot: car paint, first pass against the plastic look; full-resolution cars (2026-11-21)

- The user said the cars' colour looked like plastic, the same from every side, and asked for more detail or a
  full-resolution setting.
- Found: only your own car had live reflections (its probe, High and Ultra). Every other car, and yours below High,
  reflected the sky alone.
  - A mirror test (base roughness 0.06, probe and SSR on or off, Medium and Ultra) showed no sky on the bonnet in any
    case: at a panel's 4 % reflectance the sky is invisible against sunlit paint. That is what makes it read as
    plastic.
- Changes:
  - Reflection probes along the lap (RaceSession._add_track_probes): every ~170 m (40 a lap at most), 230 x 60 m,
    captured once with the circuit, forest and stands, given to the cars only, captured again as the sun moves.
  - The paint's reflectance raised from 4 % to about 6.4 % (SPECULAR 0.8), as racing games do so the surroundings
    read on the bodywork.
  - A metallic flop: metallic and pearl paints darken at grazing angles.
  - The fake occlusion no longer darkens the colour itself.
  - Finishes as a soft base under the sharp clear coat.
  - A purity boost against AgX's desaturation was tried and dropped: it looked toy-like.
- Graphics › Other cars › Full-resolution cars: every car with its LOD0 (the unsimplified source model, 300k-2.5M
  triangles) at every distance. LOD0 already was the source model, for your car and for others within 30 m x the
  preset's scale.
- Paint, second step: the lacquer's depth. At a grazing angle a panel's colour is deeper and richer (the light crosses
  more of the tinted coat: the classic layered car-paint model), so every curved panel's shade turns with the view;
  0.8 on every lacquered finish. AgX's own white and contrast can now be set by a circuit look (agx_white,
  agx_contrast). The looks' "white" is the other tonemappers' and AgX ignores it; the looks were fitted with AgX's
  defaults (16.29, 1.25), and a contrast of 1.45 was tried and left (it changes the whole picture).
- The phone (a Pixel 10a over USB, the user's): the sign-in card was taller than a landscape phone, and its Sign in
  button was off the screen. It now scrolls (centred while it fits) and is more compact on touch.
- The APK was 2.147 GB, 117 KB under the format's 2 GiB limit: every car's cockpit.glb was a byte-for-byte copy of its
  lod0.glb, and four cars' lod1.glb too, each imported and packed twice. build-cars.py keeps such a level once (the
  entry points at lod0.glb). `python3 -I tools/godot/build-cars.py --dedupe` does it for cars already installed:
  godot/assets/cars went from 1.8 GB to 1.1 GB, and the game no longer loads the same model twice.

## 2026-11-20: Google Play Games or a guest, no accounts to make

- The user: "users should have the option of login with google play games or playing as guests, not real accounts".
- The sign-in screen:
  - **Continue with Google Play Games** (Android, with the plugin).
  - **Play as guest**: a driver name, which is optional. The server picks DriverNNNN when none is given and adds a
    number to a name that is taken.
  - Once this device has a driver: **Continue as <name>**.
  - Nobody creates a nickname-and-password account any more. The first ones still sign in from a small link.
- Guests are server accounts, so they can still race online, earn coins and appear in records.
  - The server gives the device a random key (`user://device.json`). The game signs back in with it on its own,
    including after a lost token.
  - Signing out keeps the key: the sign-in screen offers Continue as … instead.
  - Deleting the driver uses the key, so no password is asked.
- Google Play Games:
  - The game gets a server auth code from the plugin. The Worker exchanges it with Google and asks the Play Games API
    for the player id, so a player id is never taken from the game.
  - A guest who links Play Games keeps what it raced.
  - Setup steps for the owner: docs/play-games-sign-in.md (Play Console project, OAuth clients, the Worker's secret,
    the plugin with the Gradle build).
  - The plugin is not installed yet. It cannot work without those ids, and it needs the Gradle build, which changes
    how the APK is made.
- Settings › Account:
  - How you sign in.
  - Link Google Play Games.
  - Driver name › Change (new: `account/nick`).
  - The password row only for the first accounts.
- Server: `account/guest`, `account/resume`, `account/nick` and `account/play-games`, plus the users columns `kind`
  and `pgs_id`. A Play Games account is deleted with `confirm: true`.
- The black first start on the phone, found:
  - The intro loaded its car on the main thread before the first frame. On the Pixel 10a, the Porsche's full model
    (one of the intro's two cars) never finished loading that way: 0 % CPU, flat memory, for minutes. It happened
    every time the Porsche was picked, about half of all starts.
  - The same model loads in 70 ms on the PC, and in a thread on the phone in about 4 s.
- The fix: the intro now reads its car in a thread with frames going on, and is left out if the car is not loaded
  after 8 s. Its car is also no longer kept in memory after the intro.
- After that, the start came up 4 times out of 4 with the Porsche and 3 times out of 3 with both cars.
- One native crash in the Mali driver (vkAllocateDescriptorSets) right after the first guest sign-in opened the
  garage. The phone was short of memory at the time: about 530 MB free, swap full, Android killing other apps. It did
  not come back in the starts after.

## Code-quality pass (2026-11)

- The brief: `docs/prompts/code-quality-pass.md`; the log, with the evidence for each deletion: `docs/code-quality/progress.md`.
  Godot app only, from 5f19051; same behaviour throughout, each real bug fixed in its own `Fix:` commit with a measurement.
- **Removed** (each after the searches CLAUDE.md lists): the pit crews, the radio that never attached, the look, paint
  and line dev knobs (SPA_LOOK, SPA_TINT, LOOK_ROLES, SPA_DEBUG, MUL_GAIN, FOREST_NO_FADE, CAR_DEPTH, LINE_MARGIN,
  SIDE_SCREENS), and about 60 smaller unused members.
- **Typed:** every declaration in `godot/scripts`; `untyped_declaration` is now an error there (`godot/tests` exempt).
- **Merged** (three copies, or two that had drifted into a bug): the lap-time formatter (UIKit.fmt_lap), the player's
  car (CarStudio.my_car), the save files (JsonFile, 8 copies), the server requests (JsonHttp, 4), the looks' kerb grain
  and shared values, Spa's image and scan code, the progress bars (UIW.bar, 9), the back button and Esc
  (App.go_back), and the pit service shared by the bots and the player.
- **Split:** race_session.gd (3,301 lines) into a chain of ten layers (SessionBase ... RaceSession, the largest 1,063);
  the briefing (BriefingScreen), the dev tours (DevTours), and the widget classes (scripts/ui/widgets).
- **Fixed on the way** (11 commits): the phone's Settings applying at once; the forest cards' bake size on High and Ultra;
  each circuit's own sky on the PC; the Nordschleife's kerb grain; the phone's Paint button; the safety car's missing
  model level; the phone's Join reaching a race hosted on a device; bots seeded from their id instead of their
  instance id (which made the same race play out differently after any unrelated change); three tools/tests fixes.
- **Before / after:** scripts 152 -> 169 (the splits), lines 35,232 -> 34,124, GDScript warnings 2,433 -> 676. Every
  deterministic output (simtest for every car, tracktest, roomtest, replay, ailap on 8 layouts at 120 and 60 Hz)
  identical to the start but ailap after the bot-seed fix, which changes the bots' variation on purpose (re-recorded).
  Before that fix ailap's baseline was re-recorded twice for the instance-id effect alone, each time after proving
  the laps identical with the bots' randomness fixed (the baseline commit in a worktree; HEAD against the change).
  Frame rates: not re-measured at the end (the PC's windows stalled 1 s every 1.1 s on 2026-11-22, the code from
  before the pass too); to be compared back to back, old code against new.
- **Guardrails:** `CLAUDE.md` (scope, checks, rules, Godot traps, the session's layers, patterns not to copy);
  `tools/godot/check.sh` (compile_all, every headless test, compared with `docs/code-quality/baseline/`);
  compile_all counts errors and warnings in runs that reload every script.

## Website: cartoon circuits, built in the page; several players loading at once (2026-12-02)

- **The problem.** With three or more players a race "failed or did not load". The realtime server is not it: 6
  clients joining the same room at the same moment (tools/loadtest, local `wrangler dev`) all joined, raced and
  finished. Every player downloaded 55-62 MB to start a race (the map 26-32 MB, the forest 3.5 MB, ~2.3 MB per
  other car, 16 MB with the lobby's 7 AI cars), and the room starts the countdown after `LOAD_TIMEOUT_MS` (45 s)
  whoever is still loading. Measured with tools/e2e/crowd.mjs (4 browsers at once, each throttled): 36.6 s at
  10 Mbit/s on the GP, **80-93 s at 5 Mbit/s on Spa**, so on home connections players started late or dropped out.
- **The circuits.** The website's circuits are cartoon ones, built in the browser from each layout's JSON
  (`game/cartoonPlan.ts` plans, `game/cartoonTrack.ts` draws; `config.ts` CARTOON_TRACKS): nothing is downloaded
  for the circuit beyond its 70-380 KB layout. The look follows the user's reference model
  (RESOURCES/WEBSITE-ONLY, not shipped, not used: its textures carry a real brand): flat greens with mowing stripes,
  dark asphalt, white edge lines, red and white kerbs, tan gravel, grey and white concrete barriers, black and yellow
  tyre walls, a white pit building with a terracotta roof and coloured garage doors, stands with light blue roofs
  and a crowd, low-poly trees, the circuit on a floating island with rock cliffs, snowy peaks, balloons. Boards say
  GRIDCORSA (no real brands). Building takes 0.45-1.3 s (2.6 s for the 25.9 km layout).
- **Physics on it.** The collision is the plan's own (asphalt, curb, gravel, grass, wall), so the cars and bots drive
  exactly what is drawn; `tools/sim/cartoon.ts` writes it as .apxc for `ailap --collision`. What the bots needed:
  asphalt 1.6 m past the painted line (the racing lines use it), a flush 2.5 m verge before the slope down, an
  asphalt apron before the gravel, the road as a smooth curve every 2.5 m with heights smoothed over ~10 m (straight
  5 m pieces put up to a 3 % slope kink at each point: the fastest bot ran wide at Spa), the inside edge limited by
  the local curvature and no barrier, gravel, verge or kerb over another road (the short GP's junction, the pit
  lanes). Final, Porsche 992, skill 0.88 / 0.97, real map in brackets: GP 2:21.9 / 2:18.2, short 1:45.3 / 1:44.8
  (the real one has resets), Spa 2:29.8 / 2:29.8 (2:28.7 / 2:28.1), Zandvoort 1:51.8 / 1:52.3 (1:51.7 / 1:51.4),
  24h at 0.9 10:16.9; every one 0 resets, 0 spins, 0 wall contacts.
- **Other cars** arrive with their lightest level (LOD2, 8 % of a car's download) and get LOD1, then LOD0 when the
  quality wants it, during the intro and the countdown, nearest first (`streamRemoteDetail`).
- **The build** leaves out assets/track and assets/maps (vite.config.ts): the site is 275 MB instead of 366 MB.
  The dev server keeps them: `?realmaps` shows the realistic maps there. The menu photos were re-shot on the
  cartoon circuits (tools/e2e/photos.mjs).
- **Result** (crowd.mjs, 4 players at 5 Mbit/s each, Spa): the race loaded in 12-16 s, 18-22 MB per player with the
  menu, against 80-93 s and 58-62 MB.

## Website: the cartoon circuits take the real maps' shape; the realistic path removed (2026-12-03)

- **Why.** The first cartoon circuits had the real lap but not the real map around it: no other roads, junction
  plazas, paddocks or asphalt run-offs, invented gravel and walls, no buildings, a ground that stepped between roads
  (a car bounced off the steps or fell off the edge of the ground grid), kerbs and lines that followed the layout's
  widths point by point (zig-zags at every run-off and junction).
- **The shape.** `tools/asset-pipeline/cartoon_extract.ts` probes each realistic map's collision with rays and reads
  its scenery models, and writes `assets/cartoon/<layout>.json` (`game/cartoonData.ts`; 0.3-0.55 MB, 2 MB for the
  25.9 km layout): per centreline point the real asphalt width, camber (paved samples only, capped at 0.36: the
  verge's drop read as 22 % on the Nordschleife), kerbs and walls; around the roads the surface (asphalt, kerb,
  gravel, sand, grass) and height on a 2.5 m grid to 45 m and heights on an 8 m grid to 150 m (the far terrain model
  where the collision ends); the buildings as boxes (scenery triangles on a 2 m grid, the cells 2.5 m over the
  ground grouped, a box along each group's main axis; over a road: an overhead structure). The realistic files stay
  in the repository for this tool and are not on the website. A layout without the file still gets a circuit.
- **The planner** (`cartoonPlan.ts` and its parts: `cartoonLap.ts`, `cartoonRoads.ts`, `cartoonGround.ts`,
  `cartoonMesh.ts`): the lap with the real camber; lines, edges, kerbs and walls smoothed with limited rates (a median
  first: one odd camber measurement put a 7 cm ridge across Zandvoort's last corner and spun the fastest bot);
  walls only within 30 m of the asphalt, gaps to 10 m closed, runs under 20 m dropped (fragments read as stray white
  dashes from above); the real other surfaces as patches with smooth outlines (marching squares, the outline eased
  8 times); one continuous ground from the measured heights, under every road and rising at most 8 cm per metre from
  its edge (real sand 25 cm over the smoothed road at the short GP's junction, a run-off over the lap at Zandvoort's
  pit entry); the island has collision too; mown stripes five grid cells wide (narrower ones aliased into a
  checkerboard); mountains at least 350 m from any road.
- **Standstill.** A stopped car with nothing pressed was slowed by 10 % a step, so it crept on every slope, on the
  real maps too (`tools/sim/standstill.ts`: up to 48 cm in 8 s on the cartoon Spa, 19 m on the real one). It is held
  now (only the motion along its up axis kept), latched until the throttle or 1.5 m/s: set down at Raidillon a car
  gathered speed before its wheels touched and was never held. Worst now 4 cm in 8 s, Raidillon included.
- **Bots** (Porsche 992, skill 0.88 / 0.97, cartoon with the real shape; real map in brackets): GP 2:20.8 / 2:16.9,
  short 1:47.2 / 1:45.6 (real: resets), Spa 2:28.7 / 2:26.9 (2:28.7 / 2:28.1), Zandvoort 1:51.4 / 1:48.9
  (1:51.7 / 1:51.4), all 0 resets and 0 spins; the 24h at 0.9 10:22.1, 1 reset (the real map: 1 reset, 3 spins).
- **Removed** (the website draws only cartoon circuits): the realistic map loader (`Track.load`), its material
  processing, the forest, grass shells and blades, grass mask, crowd, vegetation module, Zandvoort's pit surface,
  the collision-file loader, `?realmaps`, and the quality settings only they read (Grass, Spectators, forest and
  detail distances; old saved settings stay readable); `tools/e2e/graphicsshots.mjs` (it shot the forest and grass).
  Six never-used exports, unused members and two duplicated helpers went too (`fmtLap` → `ui/dom.ts fmtTime`; the
  controller's and touch controls' key presses → `input/actionKeys.ts`). `tools/e2e/tour.mjs --top <m>` shoots the
  circuit straight down, segment by segment (how the line and colour issues were found).

## Website: Spa after the cartoon reference, the oval's props, the oval as a circuit (2026-12-04)

- **Why.** The user's review of the cartoon circuits: wrongly traced track, odd lines, kerbs off the lines, too little
  detail; then Spa first, looking like the cartoon Spa they pointed to (Sketchfab "Cartoon Race Track Spa", visual
  reference only: not bought, nothing taken from it), with the oval model's props, and the oval in the game.
- **Lines, kerbs, road.** The painted line runs straight across openings (where the layout's line lies past the real
  asphalt: a junction, a run-off), the kerbs run along it (from 15 cm inside, 0.9-2.5 m wide), the dark road ends
  0.1-0.6 m past the line, and the asphalt goes on as a light grey band to 1.0-1.6 m past it, as before: the shipped
  racing lines use it (with the asphalt stopping at the dark edge the fastest bot ran onto the grass at the short GP's
  2400 m and reset).
- **Patches.** The run-offs, paddocks and gravel traps are contoured from their cells' mask blurred ([1 2 1] twice)
  at one half, the crossings interpolated: the old midpoint outline eased afterwards folded its triangles into a
  sawtooth from above. The ground grid's 5 m triangles stood through the 2.5 m patches on hollows in green teeth:
  its vertices are lowered just enough under each patch (`Ground.sinkUnder`). The ground's far darkening applies
  only where nothing was measured.
- **Look** (every circuit; Spa's own: red and yellow kerbs, `styleOf`): mown stripes parallel to the roads (a shader
  on the grass by each vertex's distance from the asphalt edge, soft-edged, faded out 55-85 m off); light grey
  run-offs and other roads; a grey pit lane (it was purple); tall four-tier firs; a chain-link catch fence on the
  barriers (the oval's fence texture, blended so it fades to a haze far off) on posts every 4 m.
- **The oval's props** (`assets/cartoon/kit.glb`, 0.39 MB, + `fence.webp` 56 KB; from RESOURCES/WEBSITE-ONLY,
  exported with Blender in metres, webp textures, meshopt; no branded parts: no podium, tents, banners or balloon
  logo): its grandstands replace the box stands (16 m each, side by side along a stand), its 3/2/1 boards stand 150,
  100 and 50 m before every corner tighter than 140 m that ends a 300 m straight, on the outside. Loaded with the
  shape (`loadCartoonKit`); without it the circuit is built as before. Its positions are quantised (16-bit, the
  node's scale restoring metres): converted to floats before being moved, or a 13 m stand clamped to 1 m.
- **The oval** (`tools/asset-pipeline/oval/`: `dump.py` reads the FBX in Blender, `build.mjs` makes the layout):
  "Oval Speedway", 1431 m, raced anticlockwise from the painted grid (12 of its 40 boxes) through the line at x 8.6;
  the lap is the oval's own tarmac (its middle on rays from the centre, smoothed, every 5 m; widths scanned across),
  the pit lane the purple lane under the main straight (60 km/h), the infield road course a run-off. Its collision
  (`assets/maps/oval/`) is a build input for `cartoon_extract.ts` and git-ignored (the purchased model's geometry;
  the repository is public). Its shape file measures the ground 150 m from the roads (`fine.reach`), the whole
  infield; the other layouts keep 45 m. In the server's `tracks-race.json` (an online room needs it: the live server
  has it after its next deploy). No country in the lobby for it.
- **Bots** (0.88 / 0.97): Spa 2:28.6 / 2:26.9, GP 2:20.8 / 2:16.8, short 1:45.6 / 1:43.8 (before: 6 wall contacts),
  Zandvoort 1:51.4 / 1:48.7, all 0 resets and 0 wall contacts; the oval 0:35.5 / 0:34.0, clean (`minLapMs` 21.5 s);
  the 24h as before: the bot leaves the road at 16.85 km and is reset there (1-2 times). Parked cars: at most 3 cm in
  8 s on every layout; on the oval's banking a car set down by the tool slides up to 9 cm before all four wheels
  touch, then holds.
- **Tools.** `tour.mjs` culls the scenery by its own camera (the session culled by the parked car's every frame: far
  shots had no trees or fences).

## Website: Spa's road, lines and walls after the user's chase-camera review (2026-12-05)

- **Why.** The user's screenshots: light grey smudges on the road, the right-hand line after La Source vanishing and
  bending away, fences and walls missing, plain buildings. Found with `tour.mjs --eye 2.6 --back 7` (the chase
  camera's view) every 200 m round Spa.
- **Smudges.** The run-off patches lie under the road and are capped 5 cm below it, from the nearest lap point's
  cross-section: on Spa's 17 % grades the road between two points is up to 20 cm off that, and the patches came up
  through it (invisible while they were road-coloured). `LapModel.surfaceAt` blends the two cross-sections either
  side, as the road's own quads; the ground's cap uses it too.
- **Lines.** The pit lane, flat at its own height, covered the lap's edge and line where it merges: its vertices on
  the lap's asphalt now lie under the lap. A measured line is drawn averaged over ±15 m (it jogged 0.8 m in 5 m); a
  rate limit (as the unmeasured lines) held the line 2-3 m outside the real one for 200 m after La Source's
  widening. The camber and the asphalt's extent keep the measured line: computed from the smoothed one, Zandvoort's
  banking came out steeper and a parked car slid 6 m down it.
- **Walls.** Where the real map has no wall within 30 m (6 km of Spa's lap), the synthetic barrier stands past the
  measured run-off (3 m beyond its asphalt, gravel or sand, up to the first 4 m of grass), within 42 m of the asphalt,
  over gaps of 20 m or more, with the catch fence on it.
- **Buildings.** A dark plinth, storeys of 3.5 m with a window band each, a pitched roof with gables on the smaller
  ones (under 18 m wide, 14 m high), a parapet on large flat roofs; the collision is the same box.
- **Bots** (0.88 / 0.97): see the commit; the 24h's 16.85 km incident is as before, the bot now scraping the new
  barrier there before its reset instead of dropping down the slope.

## Website: Spa's surroundings designed instead of traced; back to the pits (2026-12-19)

- **Why.** The user, after three rounds of fixes: "badly recreated, do it from scratch if needed". Seen from above the
  cause was one thing: run-offs, gravel, other roads and walls were traced cell by cell from the real map's 2.5 m grid,
  so they came out as blobs, dotted fragments, walls across the gravel and walls in pieces, and a 100 m building stood
  on Raidillon's run-off.
- **Designed strips** (`game/cartoonDesign.ts`, `styleOf().designed`, Spa only for now): the measurements only say how
  wide each thing is. Per side: asphalt run-off, gravel, grass, a continuous barrier, a bank behind it; widths by a
  median and two averages (~70 m), runs under 45 m or 2.5 m wide dropped, at most 3 m of asphalt beside a straight;
  half way to another road at most; the real ground's height, at most 10 % from the road's edge. The ground grid lies
  under them; no traced patches. The centreline's small kinks are eased (2S - S²), the line's widths over ~60 m.
  Buildings and trees only behind the barriers; one paddock apron behind the garages.
- **Pit lane** (`tools/asset-pipeline/pit_fair.mjs`, the layout file's points): 21.8 m from the start straight all
  along (it wandered 18-22 m) and 14 m on the exit road, which had run over the lap's asphalt for 100 m. Six columns
  across, under the lap where they overlap.
- **Measured:** bots 2:28.4 / 2:26.4, 0 resets, 0 contacts; the ride's worst jolt 24 -> 9 m/s²; parked cars <= 3 cm.
- **Back to the pits** (pause menu; `RaceSession.requestPits`): the car stands in its own box with the service menu
  open. At once in practice and qualifying (the next lap an out lap); in the race after the time of driving there at
  108 km/h, at least 30 s (`towCostMs`, the bots' tow): the server keeps the time itself, leaving earlier adds the
  rest as a penalty. Needs the server deployed: an older one ignores the tow. `tools/e2e/pits.mjs` tries it in the game.

## Website: fast on weak PCs (2026-12-19)

- **Why.** The user: any PC, old or bad, at 40+ fps. Measured first (`tools/e2e/bench.mjs`: a real session on Spa with
  7 bots, 1366x768, Chrome's CPU throttling, GPU timer queries): with the CPU 6 x slower, Low ran at 4-5 fps. The GPU
  took 1-3 ms of it. The processor was the limit: physics ~200 ms a frame, 1,250 draw calls ~140 ms.
- **The wheels' rays** (`physics/groundMesh.ts`): 12 a car a step, 92 % of a car's physics through Rapier's scene
  query. A 4 m grid over the same triangles: 10-13 x faster a ray, the same hits (`tools/sim/groundcheck.ts`), bot laps
  within 0.02 s on the five clean circuits. A car on its side still asks Rapier.
- **Rivals** (`game/carBake.ts`): the lightest model was 57-65 draws. Baked: one mesh per moving part, colours in the
  vertices, only the livery textured; ~8 draws. The middle level too on Medium, and your own car from outside on Low and
  Very low. Low and Very low stream no more detailed rivals.
- **The circuit**: ground layers cut into 360 m tiles (all 370k triangles were drawn in every view), thin layers only
  near; static things' matrices worked out once; pit paint 61 draws -> 5.
- **Shader look-ups**: the mirror's linear target gave every material a second program, see-through double-sided
  materials were drawn and looked up twice. The mirror now asks for the canvas' own output; `forceSinglePass`.
- **Crews**: animated mechanics (309 draws, 400k triangles on the grid) only on High and Ultra, only in the picture.
- **Very low** (new preset): plain shading on cars and road (your car's PBR was half a small GPU's frame), no
  multisampling, no rubber layer, no crews. Chosen for software renderers, old Intel / GeForce / Radeon HD chips and
  two-thread processors. No blurred panels on Low and Very low.
- **Tuning** (`Graphics.trackFrame`): it now tells a slow processor from a slow GPU. GPU: the resolution, to 50 %.
  Processor: draw distance, the mirror, and the bots stepped every other step (`ailap --half`: within 1.1 s a lap on
  the short circuits, but one crash at Zandvoort at 0.88, so only then). Still too slow: the next session starts a
  preset lower.
- **Result** (CPU / 6, 7 bots, race): Low 4 -> 46-55 fps, Very low ~54; Medium at CPU / 4: 7 -> 66. At CPU / 10 Low
  manages 18: the bots' physics on the host's PC is the limit there (other players' cars cost a fraction of a bot).
  Tried with no GPU at all (everything drawn by the processor): far below 40.
- **Measuring**: other heavy jobs on the PC halve the numbers; compare versions back to back on a quiet machine.

## Godot: the car's physics after Project Chrono (2026-12-19)

The user asked for the whole of Project Chrono to be read and its best parts brought into the game. Read:
`chrono_vehicle`'s tyres (TMeasy, Pac02, Fiala), wheel and suspension templates, driveline and `ChEngineShafts`. Taken
as ideas and formulas, rewritten in GDScript (BSD-3: `godot/assets_static/physics/LICENSE-chrono.txt`). Every step was
measured with a new rig, `godot/tests/handling_test.gd` (skidpads, step steer, lift, trail braking, pitch, kerbs,
slopes, launch, downshift; `HZ=60` for a phone), the old car's numbers first.

- **A wheel between two springs.** 45 kg a corner on the suspension's spring above and the tyre's 300 kN/m below. The
  wheel's speed is solved implicitly, two sub-steps a step: the same numbers as at 1920 Hz. What the road does between
  two steps comes in over the next one, so 60 and 120 Hz meet a kerb alike.
- **The tyre's shape over a kerb**: four more rays, at 9 and 18 cm (`ENVELOPE_X`), as a ring of the tyre's radius. The
  player's car only (`Vehicle.envelope`): the bots keep off such kerbs and their rays are a phone's frame.
- **Wheel spin, brake and road solved together.** The old step braked the wheel after the road had turned it: at 35 %
  pedal a front tyre gave the road 4,700 N at 60 Hz and 3,100 N at 120, where its brake makes 3,900; and about 15 % of
  the engine's torque never reached the road. The driveline loss is now a real one (13 %, was 8): the cars are within
  2.5 % of their published top speeds.
- **The wishbones carry load** (`rollFront`, `rollRear`, `antiDive`, `antiLift`, `antiSquat`). The old car lifted the
  tyres' forces 12 cm to tame its roll, and the web game's anti-dive works the same way: both take the moment off the
  body without putting it on the tyres, so about 30 % of the weight transfer was missing and the car pushed on under
  braking. The links' push now goes to the body and, the other way, to the wheel.
- **Tyres by size** (`gripFront`, `gripRear`): the rears are wider than the fronts. It gives back the cornering grip the
  full weight transfer costs.
- **Standing still.** Below 3 m/s the tread holds the road like a spring with a damper, up to its grip (TMeasy's and
  Pac02's standstill), and the brakes hold a car stopped with nothing pressed. It rolled 68 m down 17 % in 8 s.
- **The engine is a shaft** (0.09 kg m2) behind a clutch that holds 1.5 x its torque: through first gear it weighs four
  times the wheels, so wheelspin and lock-ups build slower in low gears; the revs are matched during a change and the
  clutch takes up the rest; turbo engines need a quarter of a second for their last 30 %.
- **ABS** works in the tyre's sub-steps, and holds the rears lower, lower still in a turn (as the web game).
- **The tread's surface** heats and cools in about a second: a slide costs up to 7 % until it ends, cornering at the
  peak nothing. The first try counted cornering too: the fronts ran 60 C over and the bots ran wide everywhere.
- **The side force acts behind the footprint's middle** until the peak (pneumatic trail), and **another car's wake**
  takes more from the front than from the rear.
- **Holes in the road** (`tests/ground_gaps.gd`): the painted edge line has no collision round nearly all of Interlagos
  and in places at Zandvoort, Imola and Barcelona. A wheel fell into a 25-50 cm gap and the car tripped over. A wheel
  over a hole now feels for the road 35 cm to either side (`GroundQuery._span`): a tyre is 30 cm wide.
- **The junction onto the Nordschleife** (`tests/road_steps.gd`): a 40 cm ramp two metres long, across the road at
  4,845 m, launched every car, the old ones too. Its `smoothRoad` stretch, lost since the web game, is back
  (`maps/nordschleife.json`). The short layout's link has
  its own fit (below).
- **The bots learned again** (`tests/ai_learn_headless.gd`, now with `SKILL`, and less grip straight after a crash: it
  never reached the lap's end to learn from it). Where two runs each crashed somewhere, the lower grip of the two per
  stretch is clean. 28 laps (14 layouts, 120 and 60 Hz): no resets, the Nordschleife 2-4 before; 38 of 39 clean over
  three skills and seven cars.
- **Results** (old -> new, 992): jolt over a 5 cm kerb at 160 km/h 15 -> 7 m/s2, the tyre's load there 9.1 -> 4.7 x
  static; on 17 % 68 m in 8 s -> 0; 0-200 11.0 -> 10.3 s; 200-0 68.9 -> 65.9 m; 1.91 -> 1.90 g at 120 km/h; trail
  braking's turn-in +22 / +12 % at 120 / 60 Hz -> +57 / +56 (a car slowing that much at the same cornering force turns
  43 % faster: the old one pushed on); on the keys, lifting off at 180 with full lock slid 19 deg, now 4.5. Bot laps
  1-5 s faster (Spa 2:29.2 -> 2:26.8). The ten cars' spread at Spa as before (4.5 s), at Barcelona half.
- **Rain** (`WET=` in `ailap.gd`): nine wet laps on eight circuits, none off the road, 1-10 s faster than the old car's
  (Barcelona 1.2 s slower). **Setups** (`SETUP=` in the rig): the softest, stiffest, lowest and highest are stable at
  60 Hz; the loosest spins when the throttle is lifted on full lock at 180 km/h, the tightest slides 2 deg there.
- **Cost**: 206 us a bot's step (191 before); the kerb rays add 84 us to the player's car only.
- Lap records set before this day were driven on the slower car.
- **Left out, on purpose:** finite-element and soft-soil tyres and a flexing chassis (Chrono runs them slower than real
  time; a GT3 tub's twist is far under what its springs do), bump steer (designed out of a racing car), force feedback
  (Godot has no wheel interface). Rigs of Rods is GPL: no code from it.

## Godot: walls that do not tip a car, cars put back that are not solid (2026-12-19)

Found while the new physics was checked in full races; both were there before it.

- **Walls** (`WALL_CONTACT`, `Vehicle.limit_wall_contact`; `tests/wall_test.gd`): a barrier's edge under a corner of the
  body pushed it up a little every step, and at 150 km/h one hit in 30 ended on the roof. While it touches a wall a car
  gains no upward speed and at most 1 rad/s of roll or pitch; the wall still turns and slows it. 1,256 runs at the walls
  of six circuits: 44 rollovers -> 11, those left where there is no wall and the model ends.
- **A car put back on the track** (`Vehicle.place`; `tests/overlap_test.gd`): a stuck bot goes back to the last gate, also
  when another car stands there. The solver pushed it up onto the other's roof: no road under its wheels, the car below
  held down, both there to the end of the race (two or three of twelve, in some races). It is now not solid until clear
  of the others, the pit lane's rule. That rule itself was half a rule: a car that is not solid kept its collision layer,
  so the solid ones still hit it; it leaves the layer too.

## Godot: open audit items closed after the physics pass (2026-12-19)

- **The tyre in a spin** (A-PHYS-2, `tests/tyre_test.gd`): a hot tyre's stiffness took the slip angle past 90 degrees,
  where the tangent flips: in 390 of 10,860 cases the side force pushed the car along its slide. The angle is capped at
  87 degrees; normal driving is the same to the last digit.
- **The slipstream** (A-AI-2, `tests/wake_test.gd`) is worked out in the physics step (75 ms to build up at any rate), from
  every car, not once per drawn frame from the cars the camera saw: a race goes the same on a phone, a PC and with
  another camera. An online guest's car reads the same list as the host's.
- **Incidents** (A-SESS-5, `tests/incident_test.gd`): hits within 3 s are one incident, at the highest (iRacing's rule).
  One touch of a wall had counted 4.4 on average, up to 16: Safety Ratings earned before are lower than they should be.
- **Other drivers' cars** (A-NET-5, `tests/netsmooth_test.gd`): the website's smoothing of 2026-11-17. A 0.7 s hitch at
  250 km/h: the biggest jump in a frame 7.04 -> 0.10 m, the worst error 7.10 -> 1.76 m.
- **A review of the new physics** by a second pair of eyes found six cases (`tests/physics_cases_test.gd`): a punctured
  corner stood 45 mm high instead of low (the web game's sign); the wall rule took the car's own springs' push too, and a
  car rubbing a wall up a climb sank onto the road; three downshifts at once at 176 km/h braked the rear wheels with the
  whole clutch (31 degrees of slide): the gearbox now refuses a gear past the limiter, as a real GT3's; and three small
  ones. Normal driving is the same to the last digit.
- **Sounds** (A-PERF-4): every sound a race can ask for is rendered in a thread when the app starts (129 sounds, 5.6 MB,
  1.2 s); exhaust pops play the nearest of 24 pitches x 4 lengths (at most 2.5 % off, under what the ear tells), each
  bird call is still drawn afresh, by a worker. A frame with a pop 2.4 -> 0.1 ms, the first thunder 110 -> 0.03.
- **Controllers** (A-PERF-6): the connected devices are kept (`JoyDevices`) and read again only when one comes or goes;
  a pad's reading fills the same object. 217 -> 71 us a frame for three devices, nothing allocated.
- **Credits** (A-REL-2): Settings > Account > About. `assets_credits.md` is what people edit; `tests/build_credits.gd`
  makes the JSON the game reads from it, without the private models' rows, and a test compares the two.
- **Modals** open through `UIW.open_modal`: Enter twice in one frame (33 ms in a phone's menus) opened two, two ads paid.
- **Races hosted on a device** (A-NET-9): a link that has not opened after 20 s is dropped on both sides, and the guest is
  told what it was waiting for. The game no longer hangs on closing after hosting one.
- **A car standing on the line** (`SessionBots.follow_cap`, `tests/overlap_test.gd`): a bot stopped 10 m behind it, where
  its speed cap is nothing, and stayed to the end of the race. After a second it goes round at 4 m/s, on the side with
  road on it: 2.7 s.
- **The short Nürburgring's link** (`smoothRoad` with a third number, the most the wheels may be from the road;
  `tests/line_bumps.gd`): its coarse triangles have a crest and a hollow. Fitted as the smoothest surface within 12 cm of
  the road, blending into it at the ends; the bots' line goes round its two junctions (`tools/sim/raceline_refit.py`):
  1:44.5 with 4 excursions -> 1:40.7 with none. `road_steps.gd`'s 75 cm there was its own artefact: it measures across a
  centreline that turns 83 degrees at one point.
- **A purchase is whole or not at all** (A-ECON-4): credits and what they buy are in two files. The progression keeps the
  running total of all it paid and charged, saved with the car or the claim, the career how much of it is in its
  balance: the difference is what a kill left undone, added at the next start, and cannot be added twice. `UIW.spend`:
  no second purchase within half a second of the first.
- **Made while the race loads** (`tests/hitch_probe.gd`): the grid's engine recordings (5-7 ms a car), every car's spray when
  rain is coming (18 ms), the TV towers (53), the best lap's ghost (80), the safety car's lamps (17-20).

## Godot: the phone's new menus, after the user's approved prototype (2026-12-20)

The user called the phone's menus awful, approved a web prototype of new ones ("it is amazing") and asked for them in the
game, with an answer to every press ("you dont get any feedback that you just clicked"). The brief, with the screens and
the checks: `docs/prompts/new-mobile-menu.md`. The PC's menus are unchanged.

- **One studio behind every screen** (`MobileStage`): the car is loaded once and stays from page to page; the camera
  moves between views. Before, each page made its own preview and loaded the car again. The wall takes the paint's colour,
  so the menu is the player's own car. It is closed while a race loads or runs.
- **The floor's reflection is a second, upside-down car**, not a reflection probe or a second viewport: the phone's
  renderer (Compatibility) has no screen-space reflections. It doubles the car's triangles. On the Pixel 10a the
  home still draws at 60 fps while the car is turned (worst frame 16.9 ms), the car at 80 % of the screen's pixels.
- **The car is drawn smooth** (2026-12-22, the user: every car on the menus "not smooth"): its full model (lod0:
  half the cars showed lod1, whose simplified panels wrinkled the reflections), at the screen's full resolution, MSAA 4x
  and FXAA, the reflected room four times finer with softer boxes. Still 60 fps turning on the Pixel 10a. A new car
  needs nothing: the studio takes any car's lod0 (CarStudio.FULL).
- **Every phone page is in the new look** (2026-12-22): Settings and the account's windows, the race's pause menu, the
  credits, an online room and its briefing (MobileSettings, MobileLobby, MobileBriefing): the computer's pages are
  untouched (their node trees and pictures compared before and after), the settings and the room's choices come from
  the same lists (RoomSettings). New on a phone only: the room's chat window, on the room's existing chat message. Not
  in the new look: the race's HUD and its layout editor, the briefing's advanced setup (a computer's).
- **The car is drawn at the screen's pixels**, not at the menus' canvas (1075x478 on the Pixel): a SubViewportContainer
  that stretches takes the canvas's size, and the car was a blur of 860x383. Only the real phone showed it.
- **A press answers in the same frame** (`MobileKit.Tap`, `MobileKit.feel` for every other button): it squashes, flashes
  and ticks (haptics), then the page changes with the old one fading under the new. `offset_transform_*` moves a
  control without its container laying everything out again. The page that leaves takes no more presses.
- **30 fps at rest, 60 while touched or moving**: the user's 30 for the battery (2026-12-02) stays for a menu that stands
  still; at 30 the new animations read as steps.
- **Sizes in rem**, 1/39 of the height: one layout for 1616x720, 1280x720 and 1024x768.
- **Each car keeps its own paint** (changes behaviour): `Garage.livery_of`, `Garage.drive`. Before, one paint went from car
  to car, and the menu's colour with it. An old save's paint belongs to the car that was being driven.
- **RACE on the home starts the next career race** (changes behaviour): it opened the mode list before.
- **The pictures are the user's** (78 more on 2026-12-21, made from a list of prompts: online, events, cup trophies,
  store, pass, parts, controls, results, licences, ranks, medals, helmets, news). `GRIDCORSA-MENU-NUEVO/fuente/
  fotos_menu2.py` makes them from RESOURCES/PICTURES: the makers' crests filled in (only clear ones: the user had a
  wing shield and a bonnet oval put back), objects cut out of their studio grey with the floor's shadow taken off. A
  picture is never fixed in code: the script is run again.
- **The results stand your car before a photo** (`MobileStage.show_car`'s backdrop): a win, a podium or the rest, the
  studio's floor kept as a pool round the car in the photo's ground colour.
- **A list let go keeps the menus at 60 fps while it slides** (`TouchScroll.flinging`): a touch keeps them lively 1.2 s,
  a slide lasts about 1.5 s; on the Pixel 10a the store's and the pass's strips lost 4 frames a swipe at 33 ms, now 1.
- **Memory on the Pixel 10a**: the menus alone 1.0 GB (graphics 0.49) at start, 1.68 GB (1.05) once the garage, paint,
  upgrades, store and rewards have been opened, the same after opening them all again (a cache, not a leak: the
  garage's cars). After a race and back, 2.36 GB.

## Godot: one colour profile, the wet track, the clouds (2026-12-20)

- The user asked to study a list of open-source Godot rendering projects from their source and make the game as
  photoreal as possible, with the same colours on every circuit. What each project taught, what went in and what did not
  (planar reflections, SDFGI, RealisticEnvironments' sky on Godot 4.8): docs/PHOTOREALISM.md.
- Colours: WorldColours is the only place a light or a surface colour is set. A look maps its materials to surface
  names; colour_profile_test fails a look that brings its own. Measured at Spa's midday: the asphalt 136 / 130 / 115 ->
  118 / 120 / 116 (the sun white-balanced), the exposure a stop lower (an 18 % grey card a middle grey).
- The wet track: road_surface.gdshader (water in the pores, a film, pools, rings), puddle_ssr.gdshader (their own
  reflections), SSR on High while wet. GPU at Spa, 1080p, two runs each: dry Ultra 17.4 -> 17.65 ms (noise), heavy
  rain Ultra 17.8 -> 19.65 ms, heavy rain High 13.45 -> 14.75 ms (with reflections it had not). Rain only, so kept.
- Rain streaks: a drop's light spread over its streak (at 280 km/h the streaks were 1.4 m of full white).
- Pictures (before / after, 13 circuits, rain, evening, overcast) and the speed runs: ~/apex-ghost-sources/photoreal.

## Godot: Return to pits, the replays' log, the rewards' animations (2026-12-22)

- **Return to pits** replaces Replay in the race's pause menu (phone and PC). The web game's rules, ported (RaceTracker.tow,
  the server's `{"t": "pit", "in": true, "tow": true}`): the car in its own box, the service open. Practice and
  qualifying at once (the lap lost, an out lap next, as at any pit in); the race holds you there for the time driving
  there takes (pit entry and half the lane at 108 km/h, at least 30 s; the button says how long), and leaving earlier
  adds the rest as a reset penalty. Not a reset: no incident points. tests/pits_tow_test.gd.
- **Replays** are saved at every finished session you drove (ReplayLog, user://replays): the recording as it is (its
  last 6 minutes; the recording itself unchanged), exact floats, zstd. A 12-car race's 6 minutes: 3.98 MB raw, 3.24
  MB saved, 6.8 ms on the main thread at the results (packing), the compression and the write on a worker thread.
  Kept: the newest 25 not starred and at most 80 MB of them; starred ones stay. Quantising the floats would save about
  two thirds but costs a GDScript loop over ~1 M values each way; not done.
- **Watching** loads the saved circuit and cars as a session where nothing races (RaceSession.viewing: no bots, no
  intro, no ghost, silent, the weather at the replay's race clock) and opens the existing replay viewer. Phone: the
  driver page's Replays tab (All / Races / Kept; Watch, star, delete) and a star and play beside the results' Full
  results; PC: Career > Replays and the results' Watch replay. tests/replay_log_test.gd, tests/replay_watch_test.gd.
- **Rewards**: what has no wallet (pass XP, blueprints, a paint) pops up where it was claimed (MobileKit.pop, 1.3 s,
  nothing waits); the free pack's and a cup prize's credits fly to the wallet like the others.

## Godot: the best-lap ghost smooth on a phone, the racing line drawn smooth (2026-12-22)

- The ghost "goes by teleporting" on a phone (the user). Cause: its samples (20 Hz, one every 3 physics steps at a
  phone's 60 Hz) were stamped with the clock of the frame that ran the step, up to a frame late; at 30 fps two samples
  of one frame shared a stamp, so the ghost stood still, then jumped 2-3 m. A kept lap's stamps are now put back on the
  simulated clock (evenly spaced, the ends where least late: BestLapGhost.regularise), the pose between samples is a
  cubic in time, and the lap is drawn from the line (the first sample extrapolated back). Nothing is allocated per
  frame (BestLapGhost.at fills pose_pos / pose_rot). tests/ghost_smooth_test.gd (a phone's recording replayed): the
  speed's frame-to-frame jerk at 30 / 60 / 120 fps 36 / 38 / 31 % -> 0.02 / 0.01 / 0.00 %, the largest step 3.9 / 5.7 /
  7.1 -> 1.00 x the frames round it.
- The racing-line assist "not smooth, weird curves in a straight line or just shouldn't be there, on every single map"
  (the user). The drawn line was the bots' line. Three causes (tests/raceline_smooth_test.gd, every layout):
  - the optimiser's line moves a few centimetres from one 5 m point to the next: its turn changed by 1.0-2.0 degrees
    a point, left then right 47-162 times a lap; from the chase camera, a wobbling ribbon, and its curvature painted
    5-32 one- or two-point corner-colour blips on the straights;
  - the drivable band (lo / hi, from the collision) narrows for 1-3 points where a post stands by the road, and the
    bots' 0.6 m margin pushed their line ~0.5 m sideways there for 15 m (Monza's main straight, 4,420 m);
  - single centreline points a few metres out of place (the Nürburgring GP's 664, Zandvoort's 819, Imola's 279) bend
    the line by 35-78 degrees (ease_kinks, kept).
- The drawn line is now its own (RacingLineFx.display_line; the bots keep theirs, unchanged): the optimum with the
  bots' margin, band narrowings under 8 points ignored, kinks eased, then a Whittaker smoother of third differences
  (SMOOTH 8: arcs keep their shape, 10-20 m wiggles go) and points that smoothing took off the band held on it. Its
  colours come from its own curvature; 2.5 m between drawn points (Catmull-Rom), both edges of the strip on the ground.
  Measured: turn change 1.0-2.0 -> 0.12-0.25 degrees a point, zigzags 47-162 -> 0-3, blips 5-32 -> 0-3, 99 % of points
  within 0.33-0.63 m of the bots' line, at most 0.19 m off the band; 7-30 ms a layout to build on this PC.
- Its colours: the bots' curvature has one-point spikes (Zandvoort 1,517 m: 1/75 m on a 1/200 m bend), each a
  phantom braking zone (target 139 instead of 226 km/h there). The drawn line's red zones a lap, BMW M4 GT3:
  19-45 -> 12-25 (Monza 19 -> 12 for 11 turns, Suzuka 45 -> 25). The bots still plan on the spiky curvature: smoothing
  it for them might gain lap time, to be measured with ailap.
- Pictures: OUT=<dir> tests/raceline_smooth_test.gd, then tools/godot/raceline_display_plot.py <dir>; from the chase
  camera, tests/raceline_shots.gd (off-screen).

## Godot: the grass's edge on phones, no views from above, the cinematic's cars on their full model (2026-12-22)

- **The line in the grass ahead of the car** (the user: "you see a line in the middle of the screen changing the colour
  of the grass a few cm ahead"): the lawn's 3D shells (16 m round the camera on Medium, 24 m on High) came out far
  darker and greener than the flat lawn beyond them on the Compatibility renderer (phones). Monza, Medium, chase camera,
  off-screen: the shells 36 / 88 / 11 against the flat lawn's 89 / 122 / 51, an edge at their end that moved with the
  car; on Forward+ 70 / 96 / 40 against 84 / 112 / 50, a gradient with no edge.
  - Cause: the Compatibility renderer shades in sRGB. Its colour textures and source_color uniforms are not made linear
    and its output is not encoded (a quad drawn unshaded with ALBEDO 0.25 wrote 64 / 255 there, 137 on Forward+; a
    StandardMaterial3D's albedo colour of 0.537 wrote 137 on both). The shells' tint and shading, worked out in linear
    light, were applied as they were; the flat lawn under them takes its colour as an encoded albedo colour
    (SpaLook._lawn), so the two only met on Forward+.
  - Fix: shaders/colour_space.gdshaderinc: colour_factor() applies a linear factor as its sRGB encoding on the
    Compatibility renderer, colour_texel() makes a texel linear there; both are the identity on Forward+ (the PC draws
    the same as before). grass_shells and grass_blades use them.
  - tests/grass_edge_test.gd (rendered, run it on both renderers): the shells' edge against the flat lawn. Phone
    renderer before: 56 / 108 / 38 against 102 / 137 / 70 (46 % off, FAIL); after: 100 / 137 / 67 (4 %); Forward+ 5 %.
  - Cost on the phone renderer (off-screen, Monza, Medium, the AI driving, two runs each): GPU 2.90 / 2.84 ms a frame
    before, 2.60 / 2.50 after: within the noise. Pictures (chase and cockpit, Monza, Valle Serena, Spa, Medium and
    High): ~/gridcorsa-wt/tools/out/race/grass.
  - Other shaders that multiply by linear constants (ground overlay, road, car paint) on a phone
    were not changed: none of them hands over to another material at a distance, so none draws an edge.


- **No views of a circuit from above** (the user: "delete the cinematic of watching the map from the top when loading a
  map, never show the top of a map"). The race intro opened on a high orbit looking steeply down at the whole circuit
  (Cinematic._flyover, from a height of 0.62 x the circuit's size), with the scenery shown all at once for it. Now its
  opening is two low shots on the track at the back of the grid, where the grid pass starts: from 12 m behind the last
  car at 2.6 m, pushing in, then 5 m behind it at 0.8 m, sliding across; then the grid pass as before. The aerial case is gone from the session (the fog
  thinned to 0.45, the rain hidden, every chunk shown, the grass hidden while it ran). The computer's loading reel
  opens on the car on the grid (photo_hero) instead of the aerial photo, the briefing's and loading page's backdrop is
  photo_hero, and the menu's championship card shows the straight. The trackside TV cameras (towers 4-24 m up, aimed at
  the car) and the replay's cameras stay: they film a car, not the map. The photo_aerial pictures are no longer shown
  (menu-photos.sh still makes them).
- **The cinematic's cars on their full model** (the user: "at the end you go car by car showing all the cars, some of
  the cars look better than others, with more triangles than others and others are weird"). Your own car is drawn on
  lod0; the others on lod1 (lod0 itself for the Vantage, Audi, Ferrari and Red Bull AMG, a 400k simplification for the
  others: the M4's 2.56 M triangles cut to 400k) and on a phone lod2 (80k) past 12 m, with a merged lod2 casting the
  shadow. CinematicCars: each other car gets a stand-in on lod0, painted as in the race, drawn in its place within 20 m
  of the cinematic's camera; when the cinematic ends they go and their models are freed. A computer builds them all
  while the race loads. A phone holds four at a time (the car filmed, the one behind it, two ahead), the first read
  while the race loads, the next in a thread as the grid pass goes on (from the back, where the opening shots are now),
  passed ones let go: all ten at once took 523 MB more graphics memory (off-screen, the phone's renderer, 1,398 ->
  1,921 MB), the window 333 MB at its peak, 45 MB left once it ended (the same on the computer). The grid pass's
  slowest frame on the phone renderer 97.6 ms (the end's frame, the switch to the cockpit, was 167.6 ms before and is
  174.5 ms). tests/cinematic_cars_test.gd (rendered): a bot in every car, the grid pass stopped on each; every car is on
  its stand-in, and after the cinematic the cars are drawn again. Pictures of each car's close-up, before / after,
  phone renderer and computer: ~/gridcorsa-wt/tools/out/race/cine (sheet_phone.jpg, sheet_pc.jpg).
- Seen on the way, not changed: on the phone renderer (off-screen) a stretch of Spa's road at the start line is drawn
  black, with or without the grass shells and the bots (~/gridcorsa-wt/tools/out/race/spa_black).
