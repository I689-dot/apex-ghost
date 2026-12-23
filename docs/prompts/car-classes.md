# Job: 30 cars in real classes, and a new career (GridCorsa, Godot app)

The user, 2026-12-22: research at least ten realistic Android racers (GT Rivals and others), improve the career and the
whole progression, and grow from 10 GT3 cars to 30 (at least 25) of other real race types, as realistic as possible,
keeping the circuits. The research is `reports/Mobile racing career and car classes.md` (notes in
`research_notes/Mobile racing career and car classes/`).

## The user's decisions (settled: don't ask again)

- **Never two classes in one race**: no GT4 against GT3; every grid, bots included, is one class.
- **Road-car races too** (people like them: iRacing's MX-5 Cup and Production Car Challenge rank 3rd and 4th).
- **Every car high quality with a proper cockpit**, checked from the driver's seat before it goes in; a model that
  fights back is replaced by a better Sketchfab version.
- Sketchfab models that look ripped from ACC may be used (the user kept the Huracán Trofeo and the six existing GT3s
  that carry ACC's material names). Never extract anything from an ACC install.
- The game stays brand-free: invented names (CarsDb.BRAND_FREE), makers' and sponsors' marks hidden or painted out.

## The line-up (30)

| Discipline | Class (CarsDb.CLASSES) | Cars (ids) |
|---|---|---|
| Road | Hot Hatch `road_hatch` | hatch_civic_fl5, hatch_gr_yaris, hatch_rs3 |
| Road | Sports Coupé `road_sports` | road_cayman_gt4, sports_gr86, sports_m2 |
| Road | Muscle `road_muscle` | muscle_gt500, muscle_c8 |
| Road | Supercar `road_super` | super_gt3_rs, super_gtd |
| GT | GT4 `gt4` | gt4_m4_evo, gt4_a110, gt4_r8 |
| GT | Trofeo Cup `trofeo` | trofeo_huracan_evo2 (one-make) |
| GT | GT3 `gt3` | the ten existing cars |
| Prototype | Hypercar `hypercar` | lmdh_963, lmdh_v_series_r |
| Single-seater | Formula C / B / A | fc_ft60 / fb_f2 / fa_fw48, fa_rb20 |

Built by `tools/godot/build-class-cars.py` from `tools/godot/class-cars.json` (Sketchfab downloads in
`~/apex-ghost-sources/downloads/cars2/<uid>/model.glb`, credits.json there; `CARS_JSON=<copy>` builds into a staging
copy while tests read the real one; `--entries` refreshes physics, names, sounds and eyes without rebuilding).

## How a car is checked

1. Cockpit: `PAINT=1 CAR_ID=<id> VIEWS="dx,dy,dz,yaw,pitch;..." tools/godot/offscreen.sh --path godot
   --resolution 960x540 res://tests/runner.tscn -- res://tests/cockpit_view.gd` (offsets from the eye; the chosen eye
   goes into class-cars.json "eye").
2. Brands: `MODE=badges tools/godot/offscreen.sh ... -- res://tests/headlights_sheet.gd` (nose and tail of every car);
   material roles in class-cars.json "materials" (paint, hide, keep, tyre...), texture regions in debrand.json, modelled
   badges in debrand-mesh.json (a piece finder that lists small centred pieces at the nose and tail helps).
3. Physics: `tests/handling_test.gd -- <id>` (skidpad g, braking) and `tests/ailap.gd -- 9 1.0 <id>` (Monza; at 60 Hz
   too). Targets, Monza against the 992 GT3 R's 1:54.07: hypercar 90.5 %, F2 88.9 %, Trofeo 101.1 %, GT4 ~110 %,
   road coupé ~115-120 %; skidpad at 60 km/h: GT3 1.69 g, GT4 ~1.45 g, road car on road tyres ~1.0-1.2 g.

## State (2026-12-23)

Done, on cars/classes: the 20 cars built, driven by bots without resets (Monza), brand-free outside and from the seat,
their steering wheels turning (tools/godot/cut-wheel.mjs), eyes where the race's camera sits, class filters in the
garage (by kind of racing) and the pickers, a guest limited to the host's class, the current cups GT3 only.
Tools: `cockpit-sheet.sh <out.jpg>` (all cockpits; STEER=4 turns the wheels), `badge-trace.py` (what a spot of the
badge sheet is: material, piece, texture), `cut-wheels.sh`.

Left, cars:
- super_gt3_rs: dark patches on the bonnet of lod1 (panels modelled in the same place; lod0's doubles are removed).
- lmdh_963's flat yellow seat pads; suspension parts that turn with the Trofeo's wheels.
- New-car pictures for the phone menus' big stage; prices by class; the server's car list (ask before any deploy).

Left, career (the report's plan, section "The recommended plan for GridCorsa"): four disciplines of single-class
championships at the circuits where each class really races, licence letter for the tier and a level per discipline
for the Grand Slam / Masters / Legends finale, the six current cups moved into the GT discipline (save migration,
old keys readable), loaner cars on contracts, race weekends growing with the tier, economy changes. The UI session
asked: leave nurburgring_24h and nurburgring_short out of the career (they are being removed), and tell it (SendMessage
"UI") before changing progression.gd, career.gd, mobile_career.gd, mobile_modes.gd or mobile_race_setup.gd.
