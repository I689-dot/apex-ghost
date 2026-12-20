# A new circuit from scratch (Godot app)

The user, 2026-12-07: "create a completely new map from scratch, using the assets of other maps if you need them, you
have a free pass". Godot app only. Several sessions: this file carries the plan and the state (Status at the end).

## What it is

An original circuit (no real circuit's layout, no other game's), built by a generator in this repository, so it can be
rebuilt and changed: `tools/asset-pipeline/new_circuit/`. Working name **Valle Serena** (`id: valle_serena`), a
fictional valley circuit: ~4.6 km, 14 turns, clockwise, ~35 m of elevation change, one long straight, a fast
sweeper section, a technical uphill sector, a downhill braking zone into a hairpin, a pit lane on the main straight.

Built from generated geometry plus what the other circuits' builds already have as separate assets (trees and the
forest packer, the lawn and ground detail textures, the crowd, the mechanic rig). Real circuits' scenery chunks are
merged meshes (one surface per material per 200 m cell): their props are not cut out of them.

## What the app needs (from the code, 2026-12-07)

- `godot/data/tracks.json` entry: id, name, length, turns, file (`assets/tracks/<id>.json`), map.
- `godot/data/tracks/<id>.json` (TrackData): version, id, name, length, centerline (x, y, z every ~5 m), cumS, widthL,
  widthR, limitL, limitR, gates ({s, p, d, hw}), sectorGates, firstGate, minLapMs, grid ({p, yaw}, 20 boxes),
  startLine, finishLine, bounds, lights, pitLane ({points, length, entryS, exitS, boxFrom, boxTo, speedLimitKmh}),
  chunks ({file, node, center, radius, kind}), files, collision ({file, surfaces}), optional forest.
- `godot/assets/maps/<id>/`: map_track.glb, map_scenery.glb, map_trees.glb (optional), map_terrain.glb, map_fill.glb;
  root nodes `chunk_<kind>_<i>_<j>`; collision.apxc (gzip: "APXC", u32 version, u32 count, then per mesh u32 surface
  index, u32 vertex count, u32 index count, float32 xyz, int32 indices; TrackCollision.read_file).
- Material names drive the looks (TrackScene, GrassShells, Crowd): road `asph*`, kerbs `curb*`, lines `lines*`, grass
  `grass*`, gravel `gravel*`, sand `sand*`, terrain `terrain_fill*`, barriers `grail*` / `tyrewall*` / `walls_new*`,
  stands `openstand*` (the crowd sits on their stepped faces), lights `lights_emissive*`, pit paving `pits*`.
- `godot/data/racelines/<id>.json` (tools/sim/raceline.ts) and the grass mask (tests/bake_masks.gd) for the polish;
  menu photos (tools/godot/menu-photos.sh) for the cards.
- Offline play (quick race, career, practice) reads data/tracks.json (LocalRoom): no server change. Online rooms need
  the server's tracks-race.json (a deploy: only with the user's OK).
- `godot/assets` and `godot/data` are git-ignored: the generator is what is committed; its output goes to the draft
  release with the rest (an upload: ask first).

## Its colours (2026-12-20)

None to choose: light, grade and every surface come from `WorldColours` (docs/PHOTOREALISM.md). Name the materials by its
conventions (`WorldColours.new_circuit`) and no look file is needed; a model with other names gets a look whose "target"
says which material is which surface. Every paved surface belongs in "road_re", every material measured near white or
black in a surface. Then `tests/colour_profile_test.gd`, and driving pictures beside another circuit's.

## Steps

1. **The layout**: control points of a closed spline (x, z, height), designed on paper: corner list with radius,
   entry and exit speeds checked with AiDriver's quasi-static profile (tools/sim or a Godot test); a top-view PNG.
   Output: centreline every 5 m with heights and widths (12 m, wider at the start and at hairpins), banking 0-3 %.
2. **Track data**: from the centreline: cumS, limits, gates every ~35 m, sectors, grid (20 boxes, 8 m apart,
   staggered), start/finish, pit lane (parallel to the main straight, entry before the last corner, exit after T1),
   bounds, minLapMs (from the bots' lap), the tracks.json entry.
3. **Geometry** (Blender 4.2, ~/.local/opt/blender-4.2.3-linux-x64, as tools/asset-pipeline/spa_godot): road ribbon
   with camber and UVs along s, painted lines, kerbs (flat and sausage) at the apexes and exits, grass verges, gravel
   traps at the fast corners' outsides, asphalt run-off where the grass would be too short, terrain (heightfield from the
   layout's heights blended into hills), barriers (armco and tyre walls, concrete by the pit straight), the pit lane,
   garages and pit wall, two or three grandstands (`openstand`), a control tower, marshal posts, bridges/signage.
   Chunked by 200 m cells; exported as the five GLBs. Collision from the same objects (apxc writer in Python).
4. **Life**: the forest (scattered trees on the hills, packed by tools/godot/pack-forest.mjs), the crowd on the stands,
   start lights, menu photos, racing line, grass mask.
5. **Checks**: tracktest and ailap on it (laps, resets, off-track count), the session test, a rendered look on the PC
   (APEX_SCREEN=1) and on the phone (fps with PerfProbe), the user's driving.

## Status

- 2026-12-07: plan written (this file).
- 2026-12-07: step 1, the layout (tools/asset-pipeline/new_circuit/layout.py): a filleted polygon of 13 corners,
  4,238 m, clockwise; tightest radius 18 m (the T7 hairpin), grades to 3.1 %, heights 6-35 m, the closest two parts of
  the lap 96 m apart. Two tries before it (straights and arcs closed by solving: a plain loop; a smooth curve through
  points: one long sweep). Pit lane fields: boxFrom / boxTo are pit-point indices; the boxes find the garages' wall by
  a probe across the lane (PitLaneMonitor.measure_boxes), so the garages need a collision wall.
- 2026-12-07: step 2, the data (tools/asset-pipeline/new_circuit/data.py): godot/data/tracks/valle_serena.json (121
  gates, sectors at gates 40 / 80, a 20-box grid, a 718 m pit lane on the main straight's right with 20 boxes), the
  tracks.json entry (layout index 8), a first collision (road, verges, pit lane, the garages' wall). The bots lap it:
  ailap at 60 Hz 1:48.0 (skill 0.97), 1 reset, off 5 times on corner exits (T1, T2, T5-T6) with the built line; the
  quasi-steady lap 1:27.7. Next: the racing line file (tools/sim/raceline.ts with TRACK_FILE / TRACK_ROOT /
  RACELINE_OUT), then step 3.
  To rebuild: `python3 tools/asset-pipeline/new_circuit/layout.py <dir>` then `data.py <dir>/layout.json`.
- 2026-12-07: the bots' laps clean at both rates after three fixes: the banking's sign (the corners were off-camber),
  a 3 m asphalt apron past each edge (beyond the limit line; without it the bots at 60 Hz spun at T6 and T13), T6
  opened to 75 m; the racing line from tools/sim/raceline.ts (1:15.7 quasi-steady). ailap skill 0.97: 60 Hz 1:30.124,
  120 Hz 1:29.784, no resets, never off. minLapMs 58,500. build.sh runs layout, data and the racing line.
- 2026-12-07: step 3, first version: geom.py (every part as a mesh with its material and collision surface: road,
  aprons, edge lines, start line and grid boxes, kerbs from the curvature, grass verges, gravel traps on the slow
  corners' outsides, armco with posts, the pit lane, pit wall, garages with their door texture, three grandstands as
  sloped faces (the crowd's rule), the terrain's hills, card trees the forest turns into its models);
  blender_build.py (Blender 4.2: 200 m chunks per kind, map_track / terrain / scenery / trees.glb, chunks.json);
  data.py now takes the collision from geom.py and the chunks from chunks.json. The bots on the full collision:
  ailap 60 Hz 1:30.156, 120 Hz 1:29.852, no resets, never off. Seen in the app (APEX_AUTO=solo TRACK=valle_serena):
  the intro's aerial card, the road, kerbs, aprons, barriers, forest, garages. check.sh PASS with it installed.
  To rebuild: build.sh <dir>, then the Blender line in blender_build.py's header, then data.py again, then
  godot --headless --import.
  Next: the crowd on the stands (check), start lights gantry, pit building detail and a control tower, signage,
  marshal posts, menu photos (tools/godot/menu-photos.sh), the grass mask (tests/bake_masks.gd), the phone's fps on it,
  the release upload (ask first).
- 2026-12-07: the user's notes after trying it ("the road mixes different tones", "the grass changes colour as you go
  by", "set correctly the fences", "more details ... use Sketchfab"). Found and fixed:
  - the road's tones: RoadWear (the rubber / repair decal, 2.5 cm over the road, a multiply pass that halves what it
    covers on a circuit without a look of its own) lost the depth test in the distance because my road had two
    vertices across and the decal five: the banking's twist made them differ by centimetres. The road is now built
    as the decal (five columns, the same diagonal), its colour set for the halving; an own fine-grain asphalt texture
    (the detail photo's metre-wide blotches read as patches); u / v in metres / 4 (it was stretched 2:1).
  - the grass: the whole terrain was "terrain_fill" = mown lawn for GroundDetail (mowing stripes that change with the
    viewing direction, the grass shells' ring) to the horizon. Now top2_valle_meadow (ground, no stripes, no shells)
    with the verges' own lawn photo and tint at the same 5.5 m scale; the mown look stays on the verges.
  - the terrain sat 0.25 m under the road (1.2 m now; it never showed through, measured, but there is margin).
  - barriers: the armco was a shiny strip mirroring the sky (a white band): now a dull galvanised W-beam rail at
    0.45-0.78 m with its groove, posts every 4 m; catch fences (alpha-masked wire, 3.6 m) behind the slow corners'
    gravel and in front of the stands.
  ailap after them: 60 Hz 1:31.002, 120 Hz 1:30.846, no resets, never off.
  Next: details (Sketchfab, per the user: memory has the token's path; CC licences, credits in godot/assets_credits.md),
  the stands' crowd, start gantry, menu photos, the phone's look and fps.
- 2026-12-07: props from Sketchfab (CC-BY, credited in godot/assets_credits.md; sources in RESOURCES/SKETCHFAB, the
  user's token at ~/.config/apex-ghost/sketchfab_token): the start gantry (26 m) over the finish line, seven ad towers
  (9 m; main straight, T1, the hairpin, T12), nine floodlights (11 m; behind the garages, along the straight). Their
  real brands' ads (Pepsi, Sprite...) replaced by ads.py's boards (GRIDCORSA, VALLE SERENA, LATE APEX, GRIP+) with
  planar UVs set on the ad faces. blender_build.py places them (geom.props) into the scenery chunks. Checked in the
  app: the towers along the straight. Downloaded but not used yet: the barrier / cone pack (26 MB of textures), the
  bleachers (orientation unclear).
- 2026-12-07: on the phone (Medium): 43-57 fps with the AI driving. The grass shells' darker ring (no lawn_edge on a
  circuit without a look) fixed in the shader for such circuits; the aprons and pit lane set to the road's shade
  under its wear (they were a light band); the gravel at 1.5 m a tile. ailap 60 Hz 1:31.002 clean.
- 2026-12-07: tyre walls (generated six-sided stacks of three, their front a collision wall; parts named
  collision_only are not drawn) before the armco on the slow corners' outsides; race control (Sketchfab, CC-BY, 18 m)
  behind the garages; the garages' glazed upper floor and roof lip. The crowd now sits on the stands (seen in the grid
  photo). Menu photos shot (TRACKS=valle_serena tools/godot/menu-photos.sh: photo_*_valle_serena.webp, git-ignored).
  ailap 60 / 120 Hz 1:31.002 / 1:30.846 clean.
- 2026-12-07: braking markers (300 / 200 / 100 m before T1, T7, T12, outside the turn; boards drawn by ads.py),
  marshal posts every ~500 m (orange cabin, roof, flag pole), a footbridge over the back straight (concrete towers that
  are walls, a deck 7.5 m up, ad panels both faces reading the right way, a railing). Seen in the app (the 200 board
  before T12, the bridge in the mirror). ailap 60 / 120 Hz unchanged, clean.
  Ideas left: corner number signs, a spectator bank with tents, flags on the poles, pit lane markings (box lines, the
  speed-limit line), the start lights on the gantry (TrackScene's red_lights / green_lights materials).
- 2026-12-07: the user again: "the road still have different tones", "washed colors". Cause: no look profile (every
  other circuit has one): the default environment and the generator's colours. ValleSerenaLook (SpaLook profile:
  agx, Spa's sun and haze, one scanned asphalt at ROAD_ALBEDO for road / aprons / pit lane, one lawn for verges and
  meadow, the scanned gravel, far_dir its own folder). Found with top-down shots and pixel rows (not a race): a
  half-road darker band at Medium / High was the pit building's shadow (gone at Low quality), not a fault. The chunk
  grid is shifted 100 m off the axes (a cell edge ran down the main straight's centreline). Saved as a rule in the
  session memory (circuit-look-rules).
- 2026-12-07: corner number boards (ads.py), pit lane markings (solid lines where it leaves and rejoins, limiter lines),
  green flags on the marshal poles, white marquee tents behind the T1 and hairpin stands, a spectator bank outside T5
  (openstand_bank, 27 degrees: the crowd's slope rule). RoadWear.set_strength and the profiles' "wear_strength"
  (Valle Serena 0.6: the rubbered line read as a second tone through the corners from above). check.sh PASS; ailap
  60 / 120 Hz unchanged, clean.
- 2026-12-08: done for this pass (the user: "do everything at once"): seen from the chase camera round the lap
  (stands with crowds, banners, forest, the pit buildings, an even road). Left for later: online rooms (the server's
  tracks-race.json: a deploy, ask first), the release upload of its files (ask first).
