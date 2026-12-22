# The new phone menus (2026-12-20)

The user approved a web prototype ("it is amazing") and asked for the Godot phone menus to become it, with one addition:
**a smooth, quick answer when a button is clicked** ("you dont get any feedback that you just clicked ... it just changes
the page"). The prototype: `~/Desktop/GRIDCORSA-MENU-NUEVO/` (`fuente/ui.js`, `style.css`, `data.js`: every screen's layout,
in rem; `prototipo/` runs it). Match it: layout, sizes in rem, wording, pictures. What the game has and the prototype does
not (more tabs, rules, states) is kept, in the same look.

## The foundation (done; read these first)

- `scripts/app/mobile_kit.gd` (`MobileKit`): the measure (1 rem = 1/39 of the height), Saira, colours, `Tap` (anything
  that can be pressed; it squashes, flashes and ticks by itself), `btn`, `go_button`, `square`, `tag`, `tabs`, `rail`,
  `card`, `card_face`, `strip`, `list`, `bar`, `pips`, `stars`, `top_bar`, `modal`, `enter` (a part comes in), `count`, `fly`.
  Pictures: `assets_static/ui/menu/*.webp`; icons: `assets_static/ui/icons/m/*.svg`.
- `scripts/app/mobile_stage.gd` (`MobileStage`): the one studio behind every screen: `show_car(app, view, word)`,
  `show_flat(app, word)`, `show_photo(app, file, shades)`, `look(view)`, `word`, `lights`, `dim`, `sweep`, `scan`, `play(shots)`.
- `scripts/app/mobile_home.gd` `build`: the model of a screen. `App.set_ui` fades the page left under the new one.
- Each car has its own paint: `Garage.livery_of(id)`, `Garage.drive(id)` (never write `Settings.data.lastCar` yourself).

## Rules

- `CLAUDE.md` applies in full. The logic stays: prices, rewards, ads placeholders, career rules, `Progression.together`,
  track downloads, the class prompt, the sign-in gates. Public functions keep their names and arguments (App, the race and
  the tests call them); dead code is deleted, with proof.
- A screen: `var p := MobileKit.page(app)`, set `app.screen` (the same `m_...` id) and `app.back_to`, show the stage, put the
  parts with `pin` / `inset`, wrap them in `enter`, then `app.set_ui(p)`. A screen that redraws itself (a tab, a choice)
  redraws only its changed parts, without `enter` again, and never reloads the car.
- What spends credits is a `btn(..., "buy", ...)` (it goes through `UIW.spend`). Every other press rests prices
  (`btn`, `square`, `card`, `tabs` do).
- Every text through `I18n.t`; no brand names; sentence case, not capitals. Text never smaller than 1.15 rem. Nothing over
  other text, nothing off the screen, at 1616x720 (a Pixel), 1280x720 (16:9) and 1024x768.
- Claiming credits or coins: `MobileKit.fly` to the wallet instead of a popup, where the popup only says the amount.
- Keep the pad and keyboard working: focusable controls, `UIW.default_focus` on the main action.
- Modals: `MobileKit.modal` (a test presses Esc, Enter twice, the back button on them).

## Checks

- `tools/godot/gd.sh tests/compile_all.gd < /dev/null` says `0 failed`.
- Pictures: add your screens to `tests/mobile_menu_shots.gd` and look at them yourself, all three sizes, next to the
  prototype. From your copy's root: `bash ~/gridcorsa-wt/tools/shots.sh <name1,name2>` (a Pixel;
  `SCALE=1 RES=1280x720` or `SCALE=1 RES=1024x768` for the others), then `~/gridcorsa-wt/tools/sheet.sh <folder> <columns> <names>` puts them
  side by side. Off-screen, one run at a time for the whole PC: a call waits its turn, so ask for several screens in one.
- The headless tests that touch your screens (`bash ~/gridcorsa-wt/tools/tests.sh <name1> <name2>` from your
  copy's root): modal_test, shop_test,
  mobile_kit_test, mobile_paint_test, progression_test, audit_test, purchase_test, phone_settings_test. A test changes only
  where it looked for the old layout, never what it demands.

## Who did what (three copies in `~/gridcorsa-wt/`, one branch each; all merged 2026-12-21)

- **garage**: `MobileCars` (the garage, the upgrades as a full screen, the reveal), `MobilePaint`, `MobileControls`.
- **race**: `MobileModes` (the four modes, career, quick, events, online), `CareerMap` (goes), `MobileRaceSetup`, the phone's
  loading screen in `App.start_loading`, `MobileResults`, and `MobileHome`'s `race_rewards`, `rival_card`, `cup_complete`, `_rate`.
- **shop**: `MobileStore`, `MobilePass`, `MobileDaily`, `MobileProfile`, `MobileNews`, friends, `MobileAds`' looks, the sign-in
  screen, and `MobileHome`'s `free_bonus`.
- `mobile_kit.gd`, `mobile_stage.gd`, `mobile_ui.gd` and `MobileHome.build` are shared: a small addition or a fix is its own
  commit, and it is reported. `MobileUI`'s old widgets are deleted after the merge, when nobody uses them.

## State (2026-12-22)

Every phone screen is in the new look, with the user's pictures (`fotos_menu2.py`, DECISIONS.md): settings
(`MobileSettings`), the pause menu, the credits, an online room and its briefing included. Not in it: the race's HUD and
its layout editor. The online room on a phone (a room on the server, joined, hosted on the phone, a friend's invitation,
watching) is `MobileLobby` and its briefing `MobileBriefing`; the race settings are one list for both looks
(`RoomSettings`), the big action `LobbyScreen.main_state`. Their pictures: `room_*` and `briefing` in
`tests/mobile_menu_shots.gd` (a room on the device's RoomCore with made-up drivers); their test:
`tests/mobile_lobby_test.gd`. The deeper setup and the saved setups stay the computer's briefing pages.
Phone tools (build from a clean copy, install keeping the saves, frame rate, pictures): `~/gridcorsa-wt/tools`.
