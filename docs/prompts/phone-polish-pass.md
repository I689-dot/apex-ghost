# Phone polish pass (2026-11-24)

The user's list after playing the mobile free-to-play pass on the Pixel 10a (their words in quotes). Godot app only.
Answers: "delete unreal colors" = the washed-out look of the cars (same as item 19); "online mode?" = skip.
Billing and ads stay the very last step (docs/prompts/mobile-f2p-pass.md).

Status: todo / done <commit>.

## Bugs first
- [ ] 1 "At the intro, there is a screen that bugs" (find it on the phone).
- [ ] 2 "When clicking the chat it bugs or freezes the game and doesn't allow you to click other things or even drive".
- [ ] 3 "When changing the rims colour you also change the car interior and other random stuff; same with the calipers".
- [ ] 4 Silverstone: "the people is over the roofs".
- [ ] 5 Minimap "too small and the yellow dot showing your position is behind the map".
- [ ] 6 "Problems of text over other, on the cars section for example" (every phone screen).
- [ ] 7 "Delete the tilt bar on the screen".
- [ ] 8 "The road borders have 2 tone colours".
- [ ] 9 Assist line: "weird corners or super 90 degrees corners ... tracing issues".
- [ ] 10 "The error messages are trash": every error the player can see, rewritten plainly with what to do.
- [ ] 11 Menu cars "from before the 3D model cars ... look awful": the menu's car pictures and previews.

## Driving and feel
- [ ] 12 Steering limited so full tilt / full steer does not just spin; "the user should feel the force back"
  (speed-sensitive lock, self-centring, vibration on slip).
- [ ] 13 After the finish, the TV camera: "move the car automatically" (the AI drives the cool-down lap).
- [ ] 14 Tyre smoke "lasts so little and looks artificial ... little bubbles": a continuous plume, longer life.
- [ ] 15 Skid marks on the road when drifting or locking.
- [ ] 16 Rain: water on the road, spray behind cars through it; better particles.
- [ ] 17 Crashes: a bumper or part torn off shows no inside ("not modeled"): close or back-face the opening.
- [ ] 18 Map detail ("details and triangles").

## Look
- [ ] 19 Cars not washed out: metallic, high-quality paint for the player and the bots.
- [ ] 20 Menu pictures re-shot on the PC at High/Ultra in ideal light ("incredible lighting and reflections").
- [ ] 21 "Avoid CSS-created things": drawn shapes replaced by pictures where a picture exists (ask for logos if needed).
- [ ] 22 A garage for the main menu: the car in a garage scene, not a photo with the car turning (references).
- [ ] 23 Phone HUD improvements.

## Menus and modes
- [ ] 24 Paint page "more interactive, like the references" (the bottom category bar: mobile-f2p-pass items 9, 10, 21).
- [ ] 25 Car colour modifications improved.
- [ ] 26 Car improvements for the career (exists: Garage parts; make them visible and worth it).
- [ ] 27 Career experience overall.
- [ ] 28 "Delete the live sessions thing" and "allow users to send invitations to races to other friends".

## Performance
- [ ] 29 Battery and phone performance: a proper brief first (docs/prompts/phone-performance.md), measured on the
  Pixel 10a (fps, CPU/GPU time, battery drain per 10 minutes), then the changes.

Order: 1-11, then 12-17, 19, 24-25, 28, then 20-23, 26-27, 18, 29.
