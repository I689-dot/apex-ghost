# Phone polish pass (2026-11-24)

The user's list after playing the mobile free-to-play pass on the Pixel 10a (their words in quotes). Godot app only.
Answers: "delete unreal colors" = the washed-out look of the cars (same as item 19); "online mode?" = skip.
Billing and ads stay the very last step (docs/prompts/mobile-f2p-pass.md).

Status: todo / done <commit>.

## Bugs first
- [x] 1 (aa37382: a frame from inside the car at the start; also the titles' car showed its real sponsors) "At the intro, there is a screen that bugs" (find it on the phone).
- [x] 2 (4d17137; to check on the phone) "When clicking the chat it bugs or freezes the game and doesn't allow you to click other things or even drive".
- [x] 3 (cfca0cb, 6879333: shared materials; tyres taking the rim colour; tests/paint_wheels_test.gd) "When changing the rims colour you also change the car interior and other random stuff; same with the calipers".
- [x] 4 (dbf5080) Silverstone: "the people is over the roofs".
- [x] 5 (8b384da) Minimap "too small and the yellow dot showing your position is behind the map".
- [x] 6 (f32cc3d, 25729ae) "Problems of text over other, on the cars section for example" (every phone screen).
- [x] 7 (8b384da) "Delete the tilt bar on the screen".
- [x] 8 (3b0d8be: the run-off paving and asphalt) "The road borders have 2 tone colours".
- [x] 9 (1b5c8aa) Assist line: "weird corners or super 90 degrees corners ... tracing issues".
- [x] 10 (9b4bf5c) "The error messages are trash": every error the player can see, rewritten plainly with what to do.
- [x] 11 (958f14e: phones drew the far models) Menu cars "from before the 3D model cars ... look awful": the menu's car pictures and previews.

## Driving and feel
- [x] 12 (8223ea1: touch lock by speed, vibration on slides; to feel on the phone) Steering limited so full tilt / full steer does not just spin; "the user should feel the force back"
  (speed-sensitive lock, self-centring, vibration on slip).
- [x] 13 (3233f40; not yet seen in a race) After the finish, the TV camera: "move the car automatically" (the AI drives the cool-down lap).
- [x] 14 (8820e32) Tyre smoke "lasts so little and looks artificial ... little bubbles": a continuous plume, longer life.
- [x] 15 (e044373) Skid marks on the road when drifting or locking.
- [x] 16 (d6ba945: the wet road; puddles and spray as before) Rain: water on the road, spray behind cars through it; better particles.
- [x] 17 (f86a31f) Crashes: a bumper or part torn off shows no inside ("not modeled"): close or back-face the opening.
- [x] 18 (the phone map: ribbon, corner numbers, cars as arrows) Map detail ("details and triangles"): the user, 2026-12-01: the HUD minimap (not the 3D circuits).

## Look
- [x] 19 (310e06e) Cars not washed out: metallic, high-quality paint for the player and the bots.
- [x] 20 (this commit series: menu-photos.sh, ec35131 road) Menu pictures re-shot on the PC at High/Ultra in ideal light ("incredible lighting and reflections").
- [x] 21 (this commit: Phosphor symbols, rendered reward pictures) "Avoid CSS-created things": drawn shapes replaced by pictures where a picture exists (ask for logos if needed).
- [x] 22 (this commit; to see on the phone: its frame rate) A garage for the main menu: the car in a garage scene, not a photo with the car turning (references).
- [x] 23 (the commit before item 26; icon column and tower to see on the phone) Phone HUD improvements.

## Menus and modes
- [x] 24 (feded7a) Paint page "more interactive, like the references" (the bottom category bar: mobile-f2p-pass items 9, 10, 21).
- [x] 25 (feded7a, 839a019: no flat rims) Car colour modifications improved.
- [x] 26 (UPGRADE on the home, the cup page and the results; a dot on Cars) Car improvements for the career (exists: Garage parts; make them visible and worth it).
- [x] 27 (c817126 classes, d7444b7 rewards, bc43aba rivals, the map commit) Career experience overall: the user, 2026-12-01, all four: a career map path (reference 90), rival
  introductions (reference 80), each cup's rewards preview and a completed-cup celebration, car classes per cup.
  Plan (one commit each):
  1. Car classes: each cup takes certain rarities (Rookie: Common; D: Common, Rare; C: Rare; B: Rare, Epic;
     A: Epic, Legendary; Pro Endurance: any). The cup page and card show them; START with a car outside the class asks
     for one of yours that fits, or a one-race trial of one (an ad, as the Cars screen's), or the Cars screen.
  2. Rewards: each cup shows what it gives (trophy credits, a completion prize in credits when every race has a
     trophy, blueprints when every race has three); a celebration when a cup is completed or fully starred.
  3. Rivals: before the rival race a card (name, flag, a line of trash talk, their car); after beating them a
     victory card (the next cup open).
  4. Career map: the cups as stops along a route over a dimmed aerial photo, the current one highlighted, the ones
     ahead locked with what opens them.
- [x] 28 (c0d4d8e server, not deployed; 06f5b9c app) "Delete the live sessions thing" and "allow users to send invitations to races to other friends".

## Performance
- [ ] 29 (brief written: docs/prompts/phone-performance.md; measuring needs the phone) Battery and phone performance: a proper brief first (docs/prompts/phone-performance.md), measured on the
  Pixel 10a (fps, CPU/GPU time, battery drain per 10 minutes), then the changes.

Order: 1-11, then 12-17, 19, 24-25, 28, then 20-23, 26-27, 18, 29.
