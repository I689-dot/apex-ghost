# Job: five more circuits from the user's models (2026-12-08)

The user, 2026-12-08: "i added you more circuits to the resources folder for the godot game, please add them the same
way you have done until now". The way until now is Silverstone, Barcelona and Shanghai (DECISIONS.md "Godot:
Silverstone", "Godot: Barcelona-Catalunya and Shanghai"): the most realistic look, every piece the game has for a
circuit. This file carries the job's state between sessions; read it with `git log`.

## The models (RESOURCES/CIRCUIT-MODELS, Assetto Corsa conversions as before)

| id | zip | source glb | real lap |
|---|---|---|---|
| monza | autodromo-nazionale-monza-circuit-2020-layout.zip | source/untitled.glb | 5,793 m |
| imola | imola-circuit-2024-layout.zip | source/rj_imola_2024.glb | 4,909 m |
| suzuka | suzuka-circuit-2001-layout.zip | source/suzukibananini.glb | 5,807 m (a figure of eight: the crossover bridge) |
| albert_park | albert-park-circuit-melbourne-2018-layout.zip | source/melbourne.glb | 5,303 m (2018 layout) |
| interlagos | failed-import-interlagos-circuit-2023-layout.zip | source/interlagos.glb | 4,309 m (anticlockwise; the zip's name says a failed import: check it is whole) |

Extracted to `~/apex-ghost-sources/<id>/src` (outside the repo: never commit RESOURCES or extracted sources). The
commands Barcelona and Shanghai were built with: `~/apex-ghost-sources/pipeline_commands_barcelona_shanghai.txt`.

## Rules (CLAUDE.md, memories)

- The models are private to this game: never published anywhere; release zips leave them out (packs, as Silverstone,
  Barcelona, Shanghai). Nothing from ACC's files.
- Brand-free: every sponsor and F1 mark painted over (tools/godot/debrand-maps.json); the circuits' own names stay.
- Each circuit gets a look profile first (memory `circuit-look-rules`: washed colours = no profile; every paved surface
  in road_re and one target; lawn_re; far_dir its own folder), checked with top-down shots, not a race.
- Rendered runs on the LG monitor (APEX_SCREEN=1). check.sh PASS before each push; the server's track list needs a
  deploy (ask the user).

## Steps per circuit (as Barcelona / Shanghai)

1. Survey: the glb's materials (names, triangle counts, textures); a top-down plot of the road materials
   (tools/asset-pipeline/_xz.mjs, recreated if gone); OpenStreetMap's raceway ways for the geofit (Overpass).
2. Config `tools/asset-pipeline/circuit/<id>.json`: prep (rename to asph_/lines_/curb_/grass_/sand_/top2_/trees_/
   wall_/grail_/fence_..., hide the sky), analysis (road, traceRoad, curbs, markings: finish line, race direction,
   grid), godot (toGameFrame from the analysis, surfaceRules, renderRe), turns.
3. `blender -b --factory-startup -P tools/asset-pipeline/circuit/prep.py -- <cfg> <src glb> <W>/<id>.usdc <W>/<id>_prep.glb`
4. `~/.local/opt/usdenv/bin/python tools/asset-pipeline/track_analysis.py <W>/<id>.usdc <W>/out <cfg>`
5. Collision: `node tools/asset-pipeline/spa_godot/collision.mjs --config <cfg> --glb <W>/<id>_prep.glb --out godot/assets/maps/<id>/collision.apxc`
6. Render chunks: `blender ... -P tools/asset-pipeline/spa_godot/build_render.py -- <W>/<id>_prep.glb <W>/src/textures godot/assets/maps/<id> <cfg>`
7. Track file, index entry, server entry: `node tools/asset-pipeline/circuit/track.mjs <id> <W>/out`
8. Far terrain: Copernicus DEM + ESA WorldCover tiles into <W>/far/dl, then
   `python3 -I tools/asset-pipeline/spa_godot/build_far.py <W>/far godot/assets/maps/<id> godot/data/tracks/<id>.json`
9. Look profile `godot/scripts/game/<id>_look.gd` (registered in SpaLook.use), crowd on the stands, debrand entries.
10. Bots' line: `TRACK_FILE=godot/data/tracks/<id>.json TRACK_ROOT=godot RACELINE_OUT=godot/data/racelines tsx tools/sim/raceline.ts`;
    ailap at 120 and 60 Hz (no resets, no excursions); baselines recorded.
11. Lobby (LobbyScreen MAP_COUNTRY, CIRCUIT_NAME, LOCATION, OPENED), Weather.CLIMATE, career achievement / circuits
    list, packs (build-track-pack.py, export_presets exclude), grass masks, menu photos (menu-photos.sh), DECISIONS.

## Lessons so far (apply to the next ones)

- finishAt.dir is the race direction (not the line's).
- A wall material that also paves the ground (Monza's concrete run-off): prep splitFlat with glbOnly (pavement in the
  game's collision and render; walls for the trace, which they bound).
- A paint / atlas material with no road under it (Monza's chicane run-off) needs collision: not in the overlay rule.
- Old or alternative layouts in the model (Monza's oval links, Imola's Variante Bassa detour): traceExclude polygons,
  boundaryClear where their painted lines cross the lap (new in track_analysis.py), traceRoad without the old asphalt.
- The pit lane: OpenStreetMap's Pit Lane way through the geofit, with the garages' span as "box".
- Scale: 1 when the geofit says the model is 1:1 (officialLengthM = the trace's raw length); the real lap when the model
  is off (Monza 0.8 % small). Once collision / render are built, pin it (officialLengthM = s * raw).
- The chain after a prep: ~/apex-ghost-sources/rebuild_after_prep.sh <id> <layout index>; the trace against OSM:
  ~/apex-ghost-sources/trace_vs_osm.py <W> <skip regex>.
- Bots: AI laps at 120 / 60 Hz, then tests/ai_learn.gd (rendered, LAPS=10) where they run off.
- **toGameFrame.t = the analysis's offset × its scale** (the analysis maps game = (model + offset) * scale). With
  t = offset, Monza (scale 1.0076) had its render and collision 3 m aside and 1.3 m above the track file: the grid on
  the grass, cars falling at the start, the chicane's lap line off the road. Scale-1 circuits are not affected.
- A paint atlas that is an overlay on the grid but the only surface in the chicanes' run-off: prep splitUnsupported
  (glbOnly) moves its faces with no ground under them to their own material with collision; the rest stays overlay
  (as one collision surface with the road, the stacked-layer snapping left holes).
- Huge terrain triangles (Imola's 12 km satellite plate) overflowed the kerb tools' ground grids: kerb_level.mjs and
  kerb_conform.mjs now skip triangles over 512 m (Monza's collision byte-identical after the change).

- A material named like another family's prefix inherits its rules: Suzuka's asph_sz_grid matched the decals'
  ^asph_sz_g (overlay, no collision): the cars fell through the start straight. Decal patterns end in a digit (g\d).
- A figure of eight (Suzuka): the bridge deck's painted edge lines cross the road under it and pushed the trace off its
  leg; boundaryClear over the crossover. Links of other layouts (the East Course's) need traceExclude from the fork
  itself: a leftover stub leads the trace into a dead end, from which it walks straight on.
- Sharp turns the trace's inertia runs off (Suzuka's 2001 chicane): track_analysis traceSteer (opt-in) turns it back
  onto the road.
- Road edge lines painted into the asphalt texture (Suzuka's road01): prep synthLines, with skipNear so no line is drawn
  across the track where the strip meets the grid's or another road strip.
- A model without textures for its satellite plates (Imola's top_A..D: empty 256 px placeholders): draw them as lawn
  (lawn_re), or they come out a brown-grey smear.
- ai_learn: laps after the tyres wear (a learning car slides a lot) teach the wrong grip; 4-5 laps; keep the file only if
  ailap is better with it (Imola: 4 offs to 0, same lap; Monza: a reset at the first chicane to none, 2 s faster).

- **Check the route, not only the laps**: ~/apex-ghost-sources/survey-tools/route_check.py measures the lap against
  OpenStreetMap. Monza's lap ran over the second chicane's run-off (22 m off) with clean AI laps; excluded now.
- **Heights**: track_analysis.py's circ_smooth read a global the loops overwrote: every centreline it made had its
  heights 30 m along the lap (Suzuka up to 3 m off the road; Barcelona, Shanghai and Silverstone shipped with it).
- **Hills**: build_far.py took the DEM's longitude spacing as 1.5", true only from 50 to 60 degrees north: the circuits
  south of that got another place's hills (Barcelona and Shanghai too). "elevation of game y 0" must match the DEM there.
- recentrePasses (25): the lap's line back to the middle of tight chicanes; look at line_stats.py before and after (it
  made Imola's worse: not used there).
- Paint that is the only surface (Interlagos's grid) : prep "underlay"; painted faces half over a gap: splitUnsupported
  "anyPoint". Scan the line for holes before trusting an AI lap.
- Learning: tests/ai_learn_headless.gd (no window, new tyres each lap, every circuit at once, 12 laps in ~4 min) in place
  of ai_learn.gd; compare with ailap.gd LEARNED=<file> / LEARNED=none.
- Building: ~/apex-ghost-sources/queue.sh (prep to render, two at a time: 2-3 GB each) then build_shared.sh <ids> (what
  shares files, once). Stop a build parent first: killing the Blender alone lets the script go on to its next step.
- Layouts by name, never by index, in scripts (an index moved when a circuit was rebuilt; track.mjs keeps it now).

## Status (2026-12-19): all five built

| id | layout | bots (ailap 120 / 60, skill 0.97, no resets) |
|---|---|---|
| monza | 9 | 1:55.0 / 1:54.9 |
| imola | 10 | 1:50.3 / 1:50.5 |
| suzuka | 11 | 2:11.7 / 2:13.2 |
| albert_park | 12 | 2:03.4 / 2:03.6 |
| interlagos | 13 | 1:37.9 / 1:38.0 |

Look, brands, learned grip, grass masks, menu photos, lobby, climate, achievements, packs' wiring and baselines done.

Left, each needing the user's OK: the server deploy (tracks-race.json: the new circuits, and Barcelona, Shanghai and
Silverstone with corrected heights); the packs built and uploaded; the draft release's godot/data and assets.
