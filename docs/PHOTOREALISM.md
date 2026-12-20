# Photorealism: what the open-source Godot projects do, and what the game takes from them

The user, 2026-12-20: study a list of open-source Godot projects from their source, take their best practices into the
game, and give every circuit the same colours. This is what was read (the rendering code; not their menus or gameplay),
what went in, and what did not and why. No code was copied: the shaders here are written for this game, after the ideas.

## The colour profile (start here for a new circuit)

`godot/scripts/game/world_colours.gd` (`WorldColours`) holds the light, the grade and every kind of surface's colour for
the whole game. A circuit's look only says which of its materials is which surface.

- **A new circuit** needs no look file when its materials are named by the conventions in `WorldColours.new_circuit`:
  `asph*` / `pits*`, `runoff*`, `curb*`, `lines*`, `grass*`, `gravel*`, `sand*`, `soil*`, `top2*` / `terrain*`,
  `conc*` / `pavement*` / `wall*`, `tyrewall*`, `water*`, `fence*`, `tree*` / `pine*`, `openstand*`.
- With other names, write a look: `"target": [["^my_gravel", "gravel"], ...]`, surfaces by name, never a colour.
- Change a colour once in `SURFACES` (or the light in `LIGHT`) and every circuit follows.
- See it in seconds: `tests/colour_chart.gd` (every surface, a grey and a chrome ball, dry, wet and evening).
- `tests/colour_profile_test.gd` fails when a look brings its own light, lawn or colour, or names an unknown surface.

## What went in

| Practice | Learnt from | In the game |
|---|---|---|
| Expose for middle grey; one physical light for every scene | Physical Light and Camera Units demo, Bistro's lighting scenarios, RealisticEnvironments' exposure meter (18 % grey) | `LIGHT.exposure`: 18 % grey in the sun is a middle grey. It was about a stop over |
| White balance: the sun's warm colour is what the camera calls white | Physical units demo (colour temperature), Bistro (a temperature per time of day) | `LIGHT.balance`, `GameEnvironment._noon`: neutral asphalt is grey at noon and still warm at sunset |
| A little saturation after the filmic curve | Bistro (1.17) | `LIGHT.saturation` 1.12: AgX takes the purity out of reds |
| Wet surface: darker by porosity, smoother, normals drowned by the film | Godot_rain_shader (Lexpartizan), after Lagarde | `road_surface.gdshader` |
| Water gathers by a noise and the surface's own height | Rain Puddles V3 (the height mask) | the same shader: film between the stones, then shallow pools |
| Raindrop rings | Rain puddles with ripples and SSR | `water.gdshaderinc` `w_ripple`, only within 35 m |
| Screen-space reflection in the surface's own shader | Rain puddles with SSR, GDWaterKart (lengthening steps, edge fade) | `water.gdshaderinc` `w_reflect`, for puddles: the engine's own leaves transparent surfaces out |
| Fresnel from water's real 2 % | Realistic Water, GDWaterKart | `puddle_ssr.gdshader` |
| Particles that fade where they meet geometry | Six-Way shader (depth fade) | the spray (it cut a straight line on the road) |
| Cloud shape from height profile and eroding noise, coverage that does not repeat in columns | RealisticEnvironments (weather map with a warp) | `sky_volumetric.gdshader` `cloud3d` |
| One place for the scene's light, others read it | RealisticEnvironments (small contracts between systems), Bistro (`LightingScenarios.tres`) | `WorldColours`, the `track_wet` / `track_rain` globals |

## What did not go in, and why

- **Planar reflections** (PlanarReflector-CPP, Smart Planar Reflector): they draw the whole scene a second time from under
  the mirror, and need one flat plane. A lap has up to 100 m of height, and the picture already costs most of the frame.
- **SDFGI** (Bistro, the forest benchmark): made for a scene one walks through. Its cells are laid again as the camera
  moves, and at 250 km/h they are always behind; the light of an open circuit is the sun and the sky.
- **RealisticEnvironments' sky**: needs Godot 4.8 (the game is on 4.7.2). Its exposure meter takes the place of the
  game's eye adaptation, which is fitted already. The FFT ocean: there is no sea near enough.
- **Puddle System, 2D SDF shadows**: for 2D games. Nothing to take for a 3D scene but the rings' timing.
- **Digital Humans**: skin and eyes from 30 cm. The crowd is seen from 20 m and the drivers wear helmets.
- **Six-way lighting**: needs its own baked smoke sheets; the game's puffs are lit through a rounded normal already.

## How their code is written, and the rule here

- RealisticEnvironments: one addon per job, talking through small contracts; every constant with its unit and source;
  GPU resources freed in `NOTIFICATION_PREDELETE`; a missing RenderingDevice handled, not assumed. The model to follow.
- Bistro: lighting as data (a resource per scenario), quality as data.
- Less good: the planar reflector's per-frame `update_viewport` sets everything again each frame; several shaders expose
  every number as a uniform. Here a value that never changes is a `const`, and a per-frame push only follows a change.

## Licences

Read and learnt from: MIT (Godot demos, Godot_rain_shader, both planar reflectors, GDWaterKart, Realistic Water, Rain
Puddles V3, RealisticEnvironments, Digital Humans, the forest benchmark, 2D shadows), CC0 (Rain puddles with ripples),
CC BY 4.0 (Bistro's assets, Six-Way), none stated (Puddle System). No file, texture or code of theirs is in the game.
