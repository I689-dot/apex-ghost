# Asset credits (Godot app)

Outside assets and data used by the Godot app's own content (the Spa rebuild: `docs/prompts/spa-and-cars-rebuild.md`).
The source files stay outside the repo; the built files are under the git-ignored `godot/assets/`. This is a private
game: some licences below (CC-BY-NC, Fab Standard) allow that use only.

**The game's Credits page (Settings › Account › About) is made from this file.** After editing it, run
`tools/godot/gd.sh tests/build_credits.gd`, which writes `assets_static/credits.json` (this file is not in the export;
`tests/credits_test.gd` fails when the two differ). What reaches the player: the Notices, every table with the columns
What / Source / Author / Licence (but "Used for"), and the licences' addresses. A row whose licence says "user's own"
and any other table or text stays here. A licence's file in backticks in the Licence column is shown in full in the
game: it must be in the include filters of `export_presets.cfg` (the test checks).

## Notices

- The models, textures, sounds and data credited here were adapted for the game: converted, simplified, recoloured, cut or combined.
- The organisations in charge of the Copernicus programme by law or by delegation do not incur any liability for any use of the Copernicus WorldDEM-30.

## Software

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Godot Engine | [Godot Engine](https://godotengine.org) | Juan Linietsky, Ariel Manzur and the Godot Engine contributors | MIT | the engine (its licence and its components' are shown from `Engine.get_license_text()` and `get_copyright_info()`) |
| WebRTC extension for Godot | [webrtc-native](https://github.com/godotengine/webrtc-native) | Godot Engine contributors | MIT (`addons/webrtc_native/LICENSE.webrtc-native`) | races hosted on a device (`addons/webrtc_native`, 1.2.2) |
| WebRTC data channels | [libdatachannel](https://github.com/paullouisageneau/libdatachannel) | Paul-Louis Ageneau and contributors | MPL 2.0 (`addons/webrtc_native/LICENSE.libdatachannel`) | inside the WebRTC extension |
| Connections between players (ICE) | [libjuice](https://github.com/paullouisageneau/libjuice) | Paul-Louis Ageneau and contributors | MPL 2.0 (`addons/webrtc_native/LICENSE.libjuice`) | inside the WebRTC extension |
| SCTP transport | [usrsctp](https://github.com/sctplab/usrsctp) | Randall Stewart, Michael Tuexen and contributors | BSD-3 (`addons/webrtc_native/LICENSE.usrsctp`) | inside the WebRTC extension |
| SRTP transport | [libSRTP](https://github.com/cisco/libsrtp) | Cisco Systems, Inc. | BSD-3 (`addons/webrtc_native/LICENSE.libsrtp`) | inside the WebRTC extension |
| Encryption | [Mbed TLS](https://github.com/Mbed-TLS/mbedtls) | The Mbed TLS Contributors | Apache 2.0 (`addons/webrtc_native/LICENSE.mbedtls`) | inside the WebRTC extension |
| Logging | [plog](https://github.com/SergiusTheBest/plog) | Sergey Podobry | MIT (`addons/webrtc_native/LICENSE.plog`) | inside the WebRTC extension |

## Physics

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Ideas and formulas of the vehicle models (the tread's bristles at a standstill, the pneumatic trail, the engine as a shaft behind a clutch); rewritten in GDScript, no file copied | [Project Chrono](https://github.com/projectchrono/chrono) (`chrono_vehicle`: ChTMeasyTire, ChPac02Tire, ChEngineShafts) | Project Chrono Development Team | BSD-3 (`assets_static/physics/LICENSE-chrono.txt`) | the car (`scripts/physics`) |

## Effects

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Smoke puff flipbook "Cloud02" (8 x 8 frames, TGA sheet saved as PNG) | [Unity Labs: free VFX image sequences and flipbooks](https://unity.com/blog/engine-platform/free-vfx-image-sequences-flipbooks) | Unity Technologies | CC0 | tyre smoke and dust (`assets_static/fx/smoke_puff_8x8.png`, `TyreSmoke`) |
| Asphalt031, Concrete034 (surface grain) | [ambientCG](https://ambientcg.com) | ambientCG (Lennart Demes) | CC0 | fine grain on roads and walls (`assets/textures`) |

## Interface

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Barlow and Barlow Condensed (fonts) | [Barlow](https://github.com/jpt/barlow) | Jeremy Tribby and the Barlow Project Authors | OFL 1.1 (`assets_static/fonts/OFL-Barlow.txt`) | every text of the game, the ad boards' lettering (`assets_static/fonts`) |
| Saira (the phone menus' font) | [Saira](https://github.com/Omnibus-Type/Saira) | The Saira Project Authors (Omnibus-Type) | OFL 1.1 (`assets_static/fonts/OFL-Saira.txt`) | the phone menus (`MobileKit`) (`assets_static/fonts`) |
| Interface icons (77, the "fill" and "bold" weights, made white; the light car profile on the blueprint) | [Phosphor Icons 2.1.1](https://phosphoricons.com) (npm `@phosphor-icons/core`) | Phosphor Icons | MIT (`assets_static/ui/icons/LICENSE-phosphor.txt`) | the phone's icons (`assets_static/ui/icons`, `MobileUI.Icon`) |
| Country flags | [Flagpedia](https://flagpedia.net) | Flagpedia | Public domain | the driver profile (`assets_static/flags`, `tools/godot/fetch-flags.mjs`) |

## Sound

Which recording is which sound, one by one: `assets/audio/CREDITS.md` (the 14 Freesound pages were checked on
2026-12-19: every one is CC0).

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Engine recordings | [Sonniss GDC Game Audio Bundles](https://gdc.sonniss.com) | Pole Position Production | Royalty-free (Sonniss GDC bundle) | the engines (`assets/audio/engine_*.bin`) |
| Surface and contact recordings | [Freesound](https://freesound.org) | TRP, bsumusictech, felix.blume, johnnydekk, Pól, magnuswaker, Logicogonist, squareal, orlandorizo, videofueralle, cookies+policy | CC0 | tyres on each surface, kerbs, crashes (`assets/audio/surface`) |

## Land and maps (every circuit)

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Copernicus GLO-30 DEM (elevation, 30 m) | [Copernicus / AWS open data](https://registry.opendata.aws/copernicus-dem/) | produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved | Copernicus DEM licence | the hills around the circuits (`build_far.py`; Spa: tiles N50 E005, N50 E006) |
| ESA WorldCover 10 m 2021 v200 (land cover) | [ESA WorldCover](https://esa-worldcover.org) | © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium | CC-BY 4.0 | the hills' land cover (Spa: tiles N48E003, N48E006) |
| Circuit outlines (highway=raceway) | [OpenStreetMap](https://www.openstreetmap.org/copyright) | © OpenStreetMap contributors | ODbL 1.0 | placing the circuits on the map (`geofit.json`), the Nordschleife's line (`build_nordschleife.py`) |
| EU-DEM v1.1 (elevation, 25 m) | [Copernicus Land Monitoring Service](https://land.copernicus.eu) | © European Union, Copernicus Land Monitoring Service, European Environment Agency (EEA) | Copernicus data policy | the Nordschleife's heights (`build_nordschleife.py`, through opentopodata.org) |

## Spa-Francorchamps

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Circuit model "circuit de spa francorchamps 2022 layout" | supplied by the user (`RESOURCES/CIRCUIT-MODELS`) | | user's own | the circuit (`tools/asset-pipeline/spa_godot`) |
| asphalt_track (diffuse, normal, ARM, 4K) | [Poly Haven](https://polyhaven.com/a/asphalt_track) | Poly Haven | CC0 | the road surface (`SpaLook.ROAD_TEX`) |
| gravel_floor (diffuse, normal, 2K / 4K) | [Poly Haven](https://polyhaven.com/a/gravel_floor) | Poly Haven | CC0 | the gravel traps (`SpaLook._scan_surface`) |
| Realistic HD Norway spruce (13/43) | [Sketchfab](https://sketchfab.com/3d-models/realistic-hd-norway-spruce-1343-8bbf8b718c58458dbc8d78d6c6694be6) | PlantCatalog | CC-BY 4.0 | forest, spruce_0 (`build_trees.py`) |
| Realistic HD Norway spruce (28/43) | [Sketchfab](https://sketchfab.com/3d-models/realistic-hd-norway-spruce-2843-03dfd6ca5d624753bbf2ef9f78371db3) | PlantCatalog | CC-BY 4.0 | forest, spruce_1 |
| Realistic HD Norway spruce (10/43) | [Sketchfab](https://sketchfab.com/3d-models/realistic-hd-norway-spruce-1043-dcc2eae5908d44e39eecc1e90bc54f0c) | PlantCatalog | CC-BY 4.0 | forest, spruce_2 |
| Beech tree | [Sketchfab](https://sketchfab.com/3d-models/beech-tree-0983d8933531491f9be71c669e8a907b) | evolveduk | CC-BY 4.0 | earlier broadleaf, replaced by the oak |
| Realistic HD Northern red oak (37/138) | [Sketchfab](https://sketchfab.com/3d-models/realistic-hd-northern-red-oak-37138-b7ed18f291c3445a8b805da379e3de4f) | PlantCatalog | CC-BY 4.0 | forest, the broadleaf (maple slot) |
| Dennis Posed 004 | [Sketchfab](https://sketchfab.com/3d-models/dennis-posed-004-male-standing-business-model-e211ffd52a96416e89c0cc415a388d61) | Renderpeople | CC-BY 4.0 | spectator sprites (`render_people.py`) |
| Mei Posed 001 | [Sketchfab](https://sketchfab.com/3d-models/mei-posed-001-female-walking-business-model-07f308b81bc045c8917104a72ce2ffe4) | Renderpeople | CC-BY 4.0 | spectator sprites |
| Sophia Animated 003 | [Sketchfab](https://sketchfab.com/3d-models/sophia-animated-003-animated-3d-woman-dc448c3be0e74f96a55fb475a13433cf) | Renderpeople | CC-BY 4.0 | spectator sprites |
| Angry Mob of Protesters posed | [Sketchfab](https://sketchfab.com/3d-models/angry-mob-of-protesters-posed-and-animated-dca0708b0944428386c83b875d7e5547) | Jungle Jim | CC-BY 4.0 | spectator sprites (seven of its people, no signs) |
| PaintedMetal001, Plastic007, Plastic011, Fabric032, Metal032, Rubber004, Wicker005, CorrugatedSteel005 | [ambientCG](https://ambientcg.com) | ambientCG (Lennart Demes) | CC0 | the props' materials (`build_props.py`), metal grain on the model's steel |
| concrete_wall_008, painted_concrete | [Poly Haven](https://polyhaven.com/textures) | Dario Barresi, Charlotte Baglioni, Dimitrios Savva | CC0 | grain on the model's walls and buildings (`build_detail_textures.py`) |

Modelled for the app (no outside source): the props in `tools/asset-pipeline/spa_godot/build_props.py` (bollards,
feather flags, TV cranes, the balloon, podium boards, the footbridge, tents) and their printed art
(`build_prop_textures.py`, Noto Sans Bold, SIL OFL).

## Cars

The nine car models were supplied by the user (`RESOURCES/CAR-MODELS`, downloaded by them; the zips carry no licence
file). They are for this private game only and are not published anywhere else. Built by `tools/godot/build-cars.py`.

| id | Source zip | Note |
|---|---|---|
| `2020_audi_r8_lms_evo` | `2020-audi-r8-lms-evo.zip` | livery from the zip |
| `2020_mclaren_720s_gt3` | `2020-mclaren-720s-gt3.zip` | |
| `2024_porsche_992_gt3_r` | `2024-porsche-992-gt3-r.zip` | livery from the zip |
| `bmw_m4_gt3_evo_2026` | `2026-bmw-m4-gt3-evo.zip` | |
| `bmw_m4_gt3_vecarz` | `bmw-m4-gt3.zip` (vecarz.com) | |
| `ferrari_296_gt3_verstappen` | `ferrari-296-gt3-wwwvecarzcom.zip` (vecarz.com) | |
| `ford_mustang_gt3` | `ford-mustang-gt3-2024.zip` (vecarz.com) | |
| `mercedes_amg_gt3_evo` | `mercedes-amg-gt3-evo-2020-wwwvecarzcom.zip` (vecarz.com) | |
| `mercedes_amg_gt3_red_bull_racing` | `mercedes-amg-gt3-wwwvecarzcom.zip` (vecarz.com) | livery from the zip |

The Aston Martin Vantage GT3 (`vantage_gt3_evo_heart_of_racing`) and the safety car built from it are the app's
earlier model. Since 2026-11-17 its exterior and near models are its full model (the cockpit file, 378k triangles) as
for the other cars, and its far model is built from that by tools/godot/car-lods.mjs (80k); before, they were the web
game's simplified ones (135k, 70k, 18k), and the car looked misshapen, panels collapsed and open. Its headlamps, in its "Glass" material with the windows and tail lamps, were moved to a lamp material of their own
(`node tools/godot/head-lamps.mjs Glass 0.35,0.45,1.6,0.95,0.85,2.4 cockpit.glb lod0.glb lod1.glb`) so they light.

Modelled makers' badges (the Audi's rings, the Mercedes stars, the Porsche crest, the Ferrari horse) are taken off by
tools/godot/debrand-mesh.mjs with tools/godot/debrand-mesh.json (build-cars.py runs it after the parts are cut).

### The classes beyond GT3

Downloaded from Sketchfab (2026-12-22) by `tools/godot/build-class-cars.py` from `tools/godot/class-cars.json`: each
car shown under an invented name, its makers' and suppliers' marks hidden or painted out (CarPaint, debrand.json).

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Porsche 963 Hypercar | [Sketchfab](https://sketchfab.com/models/9a47eed3da184201b6279a663129f9f5) | kilianhoffmann13 | CC-BY 4.0 | `lmdh_963` (Wrenfeld 96H) |
| cadillac v seriesr 2023 | [Sketchfab](https://sketchfab.com/models/22ebef7c361b4082959de91bf17b2566) | heynic | CC-BY 4.0 | `lmdh_v_series_r` (Bellcourt VR-H) |
| 2025 BMW M4 GT4 Evo | [Sketchfab](https://sketchfab.com/models/a2d8c9f47a2f4e2aa462755e2f8c1222) | BMW'S Lost Proxy | CC-BY 4.0 | `gt4_m4_evo` (Vogt R6 GT4) |
| 2022 / Lamborghini Huracan Super Trofeo EVO2 | [Sketchfab](https://sketchfab.com/models/9b9305754f644509ac7d8913fc5707a3) | kevin (ケビン) | CC-BY 4.0 | `trofeo_huracan_evo2` (Kessler Trofeo V10) |
| Porsche 718 Cayman GT4 2020 | [Sketchfab](https://sketchfab.com/models/0b210ff1ee3e4f75acf3fd31e6b1b298) | heynic | CC-BY 4.0 | `road_cayman_gt4` (Wrenfeld F6 Clubsport) |
| Honda_Civic_Type_R_FL5_Custom | [Sketchfab](https://sketchfab.com/models/2881ec9c483c439db1c5cb92b890d91d) | Bobby the TCF and FSP and TCS and SML fan | CC-BY 4.0 | `hatch_civic_fl5` (Kaito Type-RS) |
| Toyota GR Yaris (2020–2024) – Detailed 3D Model | [Sketchfab](https://sketchfab.com/models/42b33c55714145e5a5f6b49cec1c76d0) | SeatedSofa12345 | CC-BY 4.0 | `hatch_gr_yaris` (Tenra GR-4) |
| 2022 Toyota GR86 | [Sketchfab](https://sketchfab.com/models/ffa77c13d09f4e58b69c2964b3941d79) | Maroi Mister Let Me Think Official 3D Studio | CC-BY 4.0 | `sports_gr86` (Tenra 86R) |
| BMW M2 g87 [Free] | [Sketchfab](https://sketchfab.com/models/125412579b244790b27b2a7839527c6e) | Black Snow | CC-BY 4.0 | `sports_m2` (Vogt C2 Competition) |
| Ford Mustang Shelby GT500 2025 (detail interior) | [Sketchfab](https://sketchfab.com/models/5f243c45766c47bd9a01e44be1cca88b) | Siddharth K | CC-BY 4.0 | `muscle_gt500` (Ardent Stallion 500) |
| 2019 Chevrolet Corvette C8 Stingray | [Sketchfab](https://sketchfab.com/models/790c40ccff6843eab0b7b4bd18421ff8) | Hari Prasath R | CC-BY 4.0 | `muscle_c8` (Brigham Vector V8) |
| 2024 Manthey Racing Porsche 911 GT3 RS (REVAMP) | [Sketchfab](https://sketchfab.com/models/09ccead93fb34944bde812d4b4684eff) | HYPR:IMPS 3D | CC-BY 4.0 | `super_gt3_rs` (Wrenfeld F6 RS) |
| 2025 Ford Mustang GTD | [Sketchfab](https://sketchfab.com/models/9e3ac32b67594e078da516e38205f979) | HYPR:IMPS 3D | CC-BY 4.0 | `super_gtd` (Ardent GTX) |
| A110 GT4 | [Sketchfab](https://sketchfab.com/models/7dc988bfd038404c849566364a79b03c) | heynic | CC-BY 4.0 | `gt4_a110` (Valcourt A1 GT4) |
| 2021 Audi R8 LMS GT4 (Type 4S) | [Sketchfab](https://sketchfab.com/models/72e3857e50e04bb0b4d4e443495917f9) | DisneyCars | CC-BY 4.0 | `gt4_r8` (Kessler RS10 GT4) |
| 2020 Tatuus FT-60 | [Sketchfab](https://sketchfab.com/models/41c932d44ed94b1cb19100580e440aba) | Dave Love SketchFab | CC-BY 4.0 | `fc_ft60` (Corsa FR-60) |
| F2 2024 | [Sketchfab](https://sketchfab.com/models/fbbdb04afa7a437281e2e4055d6b64cd) | asdasfwefsfwsef | CC-BY 4.0 | `fb_f2` (Corsa FB-24) |
| 2026 Williams FW48 | [Sketchfab](https://sketchfab.com/models/4efa51e6d64a4192a83418f1b715c671) | Dave Love SketchFab | CC-BY 4.0 | `fa_fw48` (Hartwell FA-26) |
| 2024 Redbull RB20 | [Sketchfab](https://sketchfab.com/models/4315ff70ec694ef0b7ebfb84145ef48c) | Dave Love SketchFab | CC-BY 4.0 | `fa_rb20` (Halden FA-24) |
| Audi Rs3 Sportback Kyalami Green | [Sketchfab](https://sketchfab.com/models/55428085ae0c46d5b69742eecaa3001a) | ankitcomxrr | CC-BY 4.0 | `hatch_rs3` (Kessler R5 Sportback) |

## Valle Serena (the generated circuit: `tools/asset-pipeline/new_circuit`)

Sources in `RESOURCES/SKETCHFAB/<uid>/` (git-ignored). Their real brands' ads are replaced by the game's own boards
(`ads.py`), as the game is brand-free.

| What | Source | Author | Licence | Used for |
|---|---|---|---|---|
| Starting Line | [Sketchfab](https://sketchfab.com/3d-models/starting-line-ecb35b3e5b424f9dbf54174e6c5907de) | Yanez-Designs | CC-BY 4.0 | the start gantry over the finish line |
| Low-poly Billboard Pack | [Sketchfab](https://sketchfab.com/3d-models/low-poly-billboard-pack-f5da73b8050a4e7d9fce53b6171ccbc7) | staticcc | CC-BY 4.0 | the ad towers |
| Low Poly Reflector | [Sketchfab](https://sketchfab.com/3d-models/low-poly-reflector-920292e13f6445db8c66cd62cdf13755) | AstorMilanese | CC-BY 4.0 | the floodlights |
| Control Tower Low Poly | [Sketchfab](https://sketchfab.com/3d-models/control-tower-low-poly-a9c07d507e504adc85cf5c5dbdbcf597) | chricraft4100 | CC-BY 4.0 | race control behind the garages |

## Licence addresses

| Licence | Address |
|---|---|
| CC-BY 4.0 | https://creativecommons.org/licenses/by/4.0/ |
| CC0 | https://creativecommons.org/publicdomain/zero/1.0/ |
| ODbL 1.0 | https://opendatacommons.org/licenses/odbl/1-0/ |
| Copernicus DEM licence | https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM |
| Copernicus data policy | https://land.copernicus.eu/en/data-policy |
