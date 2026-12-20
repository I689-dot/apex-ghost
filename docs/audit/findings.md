# Godot app audit: findings

The job is `docs/prompts/godot-audit.md`. This file carries its state between sessions: read it with `git log` since
the starting commit.

## State

- **Phase:** first round of fixes (2026-12-08): A-SESS, A-NET, A-ECON, A-SAVE audited (three read-only readers, each lead
  checked by reading the code); A-APP, A-PHYS, A-AI, A-PERF in a second round, A-TEST, A-REL, A-HEALTH, A-SCALE in a third, the same day.
  Phases 0-3 done; fixes made where low-risk and testable. Next: the OPEN items below (most need the server, the
  phone, a behaviour decision or a re-recorded baseline). The user's standing order of 2026-12-08 ("stop asking me and just do
  everything you have to do at once", memory `no-questions-autonomy`) replaces the brief's check-in stops for the
  choice of fixes: S1 / S2 fixes with a test are made after the report, one commit each; deploys, uploads, the
  server and the phone still wait for the user.
- **Starting commit:** `c307458` (2026-12-08, HUD as the website's).
- **Unrelated dirty files, never staged:** `DECISIONS.md` (22 lines of the web session's), `apps/client/src/game/
  cartoonLap.ts`, `cartoonPlan.ts`, `cartoonRoads.ts`, `tools/e2e/tour.mjs`.

## Phase 0: baseline

- `tools/godot/check.sh` at `c307458`: every number identical to the baseline except `hud_layout_test`'s "was"
  position of the dial block, moved on purpose by that commit and re-recorded in it. PASS after that.
- `compile_all`: 191 scripts, 0 failed, **738 warnings** in 125 scripts (533 "return value discarded", 59 integer
  divisions, 39 incompatible ternaries, ~60 shadowings, the rest small kinds).
- Sizes (`godot/scripts`):

| Folder | Scripts | Lines |
|---|---|---|
| game | 81 | 16,409 |
| app | 31 | 10,111 |
| ui | 32 | 5,611 |
| shared | 15 | 3,048 |
| physics | 14 | 1,745 |
| net | 7 | 1,299 |
| audio | 7 | 1,078 |
| input | 4 | 488 |
| total | 191 | 39,789 |

  Longest files: race_session 1,205; lobby_screen 1,073; room_core 1,020; app 962; car_visual 863; vehicle 842;
  hud 748; settings_panel 685; ui_widgets 664; race_tracker 658; mobile_home 658; ai 657; progression 643;
  store_screen 624; forest 621.
  Longest functions: Vehicle.step_compute 393; RaceSession.load_session 241; ResultsScreen.build 221;
  RaceSession._process_inner 195; RoomCore._handle 181; AiDriver.update 167; SocialUi.sign_in_screen 150;
  MenuScreen.build 149; MobileCars._build 146; Hud._build 145; MobileHome.build 145; SettingsPanel.build 143;
  LobbyScreen._car_page 140; RoadPatches._add 133; RaceTracker.ingest 130.
- 54 test scripts, 46 files in `shaders/`.

## Phase 1: sweeps (counts at c307458; the brief's in brackets)

| Sweep | Count | Result |
|---|---|---|
| `await` | 197 (197) | per area (A-SESS, A-NET, A-ECON readers) |
| `.connect(` / `disconnect` | 178 / 8 (178 / 8) | per area |
| `create_timer` / `Timer.new` / `create_tween` | 28 / 6 / 13 (34 / 13) | per area |
| `static var` | 130 (130) | per area |
| `is_instance_valid` / `queue_free` / `.free()` | 49 / 115 / 3 | per area |
| string calls (`call("`, `has_method`, `Callable(x, "`...) | 109 | every name resolves: all are lambdas called with a string argument (setup rows, dash rows, audio buses, DevTours shots) or Java calls on Android (`android_display.gd`). None broken. |
| RNG / wall clock | 63 / 68 | deterministic code is clean: the AI's only RNG is its own, seeded from the bot's id (`ai.gd:385-392`); physics, tracker, race control and replay read no clock. The contact rule's wall-clock times (`session_contact.gd:201-289`) time network events, which are not deterministic anyway (contact is off by default and not in the baseline). |
| `OS.get_environment` | 24 (24) | see A-REL-1 |
| `is_debug_build` | 2 (2) | `devInfinite` (`progression.gd:597`) and `devAutodrive` (`race_session.gd:254`) gated. DevTours is not: A-REL-1 |
| `print` / `push_*` | 29 / 7 | nothing private logged (no token, code or id); the packs' byte trace only with `APEX_PACKS_TRACE` |
| `TODO` / `FIXME` / `HACK` | 0 | |
| literal player-facing strings | 0 found | every `.text =`, `label(`, `button(`, `toast(` with a literal goes through `I18n.t` |
| per-frame functions | 26 `_process` / `_physics_process` | allocations: A-PERF-1; the rest are debug overlays (PerfOverlay's text, the pad setup page) or the replay bar's time label (replay only) |

## Summary of findings

| Area | S1 | S2 | S3 | S4 | Fixed |
|---|---|---|---|---|---|
| A-SESS (session, results, championship) | 1 | 7 | 1 | | 6 |
| A-NET (online, P2P, HTTP) | 3 | 4 | 2 | | 2 |
| A-ECON / A-SAVE (money, saves) | 3 | 2 | | 1 | 4 |
| A-REL / A-PERF | 1 | 1 | 7 | 2 | 4 |
| A-APP | | 8 | 1 | 2 | 9 |
| A-PHYS / A-AI | | 4 | | 1 | 2 |
| A-TEST / A-HEALTH / A-SCALE | | 1 | 4 | 4 | 1 |

Each finding below: severity, confidence, where, the failure scenario, the fix, and its state. "Fixed" ones were
measured on the old code (a scratch worktree at `c307458`, the same scenario) and are checked by
`tests/audit_test.gd` (in check.sh) where a headless test can reach them.

## Top findings (S1, then S2 by impact)

### A-SAVE-1 · Saves were written in place: a cut-off write reset the career, settings, championship and device key · S1 · reproduced · FIXED

- `game/json_file.gd`: `write` truncated the file then wrote it; `read` returned `{}` for a file that did not parse.
  Every save goes through it (career, progression, settings, championship, touch prefs, packs' state, account,
  device key). A kill, power loss or full disk mid-write: a new career (100,000 credits), the garage's starter cars,
  default settings, the championship gone, the guest's device key gone (its server account and coins unreachable).
- Measured on the old code: a cut-off file read back as `{}`. Now: written to `.tmp`, the old file kept as `.bak`,
  renamed into place; a file that does not parse is read from `.bak`, a missing one from a whole `.tmp`; `remove`
  takes the backup with it (a deleted championship must not return). audit_test: 5 checks.

### A-ECON-1 · Season-pass tiers could be claimed again after every restart · S1 (credits) · reproduced · FIXED

- `game/progression.gd` `pass_claimable / pass_claimed`: `Array.has(tier)` on tiers read back from JSON as floats is
  false in Godot 4, so every claimed tier was claimable again on the next launch (tier 30: ~115,000 credits a
  restart). Measured on the old code: claimed false, claimable true. Now compared as ints.

### A-SESS-1 · From round 2 on, a championship race was never scored · S1 (lost results) · reproduced · FIXED

- `app/results_screen.gd:187-193`, `game/championship.gd score_race`: the key was `<room code>-<race id>`; every round
  is a new offline room (`championship_ui.gd start_round`), so every round's key was `SOLO1-2` and round 2 returned
  early: no points, "Next round" offered round 2 for ever. Measured on the old code: `done` 1 after two rounds.
  Now each round gets an id (`Championship.begin_round`, saved), the key is `race_key(c, raceId)`.

### A-SESS-2 · Any offline race on the next round's circuit counted as the championship round · S2 · read · FIXED

- Same condition: only "a local room" and "the round's circuit". A quick race at that circuit scored the round.
  Now scored only when the app started that round (`App.champ_round == champ.roundId`; `App.join` clears it).

### A-NET-1 · A join that failed by timeout never returned: stuck on PREPARING · S1 · reproduced · FIXED

- `net/connection.gd:90`: the failure listener took `c: int` while `connect_failed` carries a String code; Godot
  dropped every call ("Cannot convert argument 1 from String to int") and `_wait_welcome` looped for ever. Server
  unreachable, its quota exhausted, a device host whose WebRTC link never opens: PREPARING with no way out on PC, a
  blank screen on the phone. Measured on the old code: the error and no result after 30 frames. Now `c: String`.

### A-NET-2 · No HTTP request had a timeout · S2 · read · FIXED

- `net/json_http.gd`: `HTTPRequest.timeout` left at 0 (none). A half-open connection (Wi-Fi to mobile data, a dead
  spot) left the boot sign-in, room creation, a code check, a device-hosted race's reconnect hanging. Now 20 s
  (`JsonHttp.TIMEOUT_S`), reported as no answer, which every caller already handles.

### A-SAVE-2 · A 401 on resume deleted the device key for good · S1 (an account with coins lost) · read · FIXED

- `net/account.gd resume`: any 401 (the server answers it for an id or key it does not know: another server, a
  restore, a mistake, `APEX_SERVER` pointed at a local server with the live data) cleared `device.json`. Now kept:
  the sign-in screen follows, the next start tries again. A server status for a deleted account (410) would let the
  client forget it: server change, not made.

### A-REL-1 · The dev tours ran in a release build (APEX_AUTO, AUTODRIVE) · S1 (brief's definition) · read · FIXED

- `app/app.gd:85-97, 271, 958`: `APEX_AUTO` skipped the sign-in and started `DevTours`; with `AUTODRIVE` the AI drove
  whole races for their rewards. `devAutodrive` was kept to debug builds, these were not (PC only: an Android app's
  environment can't be set). Now `App.dev_tour()` reads it in debug builds only.

### A-SESS-3 · The replay bar outlived its session · S2 · read · FIXED

- `app/app.gd set_replay` was the only place that freed it; `show_results`, `_drop_session`, `teardown_connection`
  did not. A replay open when the results came: the bar over the results' buttons, its buttons calling a freed
  session. Now closed in `_drop_session` and `teardown_connection`.

### A-SESS-4 · A replay brought back a departed driver's car · S2 · read · FIXED

- `game/session_replay.gd`: the replay shows every recorded car and `close_replay` restored only the transform. Now
  each car's `[transform, visible]` is saved and restored.

### A-SESS-6 · Time penalties added no incident (a race with cuts kept the clean-race bonus) · S2 · read · FIXED

- `game/session_hud_feed.gd`: the `ms > 0` penalty branch flashed and chimed only; a warning before it counted one.
  Now a time penalty counts 1 (a reset excepted: `_place_back` counts it). Also: a reset in practice / qualifying
  counted 4 + 1 (its deleted lap); now 4.

### A-SESS-8 · A race alone paid a win, a podium and the prize money · S2 (credits) · read · FIXED

- `game/career.gd add_session`: "Win" XP, "Prize money" (8,500 × difficulty³ with a field of 1) and the wins /
  podiums counters had no `field > 1` check, while the pole and the achievements had one. Now the same check.

### A-SAVE-3 · The championship showed "round 2.0" and "43.0" points after a reload · S2 · reproduced · FIXED

- JSON numbers back as floats into `str()` / `I18n.t` (championship_ui, results_screen, menu_screen, mobile_modes).
  Now `Championship.with_ints` on load.

### A-NET-3 · Lap and finish times come from timestamps the client chooses (43 s window) · S1 (security) · read · OPEN (server)

- `shared/room_core.gd:783` and `apps/server/src/room.ts:925` accept a sample stamped up to `RECONNECT_GRACE_MS +
  10 s` in the past; `race_tracker.gd:403` times laps from the stamps. A modified client slides its stamps back
  during a lap: up to ~39 s off it, within `minLapMs`. Recorded online (laps, results, coins, rating). Fix: per player,
  track arrival time minus stamp; let it grow only in a reconnect's backlog; flag laps whose stamp time and arrival
  time differ by more than 1-2 s. Server and room_core together; roomtest and a reconnect test. Needs the user.

### A-NET-4 · A `bump` is passed on and applied at any distance · S1 (griefing) · read · FIXED (250b2bb, 4fefa29; server deployed 2026-12-08)

- `room_core.gd:502-524`, `room.ts:650-666` check the rule, the phase and a rate only; `session_contact.gd _on_bump`
  applies it. With contact on, a modified client can throw any car. Now the server and RoomCore drop a bump when both
  cars' last states are more than 15 m apart (new vitest). Left: a client that sends no car states at all is not
  known to be apart (kept so: a car on the grid has none yet, and the existing relay test sends none).

### A-SESS-7 · A race lap ending in the pit lane is reported valid · S2 · read · FIXED (11ac0ef; server deployed)

- `shared/race_tracker.gd:193` `"valid": true` even with `lap_invalid`; the server's `packages/shared/src/race.ts:409`
  has the same line, and the port must match it. Clean-lap XP / credits for a cut lap ending in the pits. Fix both
  together (a server deploy), then re-record the tracker baselines.

### A-SESS-5 · An incident per contact point and per step · S2 · measured (4.4 a wall hit, up to 16) · FIXED (2026-12-19, `SessionBase.HitChain`)

- `vehicle.gd:330-333` one impact per contact point per step; `session_contact.gd:293-316` an incident for each that
  damages: one wall hit can count 2-8 incidents. Needs a run to measure; then a window (the highest of a quick chain,
  as iRacing).

### A-NET-5 · Remote cars still use the smoothing that made them jump, fixed only in the web game · S2 · measured · FIXED (2026-12-19, `tests/netsmooth_test.gd`)

- `remote_car_buffer.gd:13` prediction held after 0.5 s (web: 1.2 s with fades), fixed snap distance, stepped clock
  offset (`connection.gd:195`). DECISIONS.md:693 measured 9.2 m one-frame jumps before the web's fix. A port with a
  netsmooth-style measurement.

### A-NET-6 · No clock re-sync after the Android app comes back · S2 · suspected (phone) · FIXED, to confirm on the phone

- `app.gd:955-961` mutes and pauses only; `get_ticks_msec` stops in deep sleep. Now `Connection.resync()` on resume
  drops the clock samples and starts a fresh ping burst (the remote buffers reset themselves on a stamp jump > 3 s).

### A-NET-7 · setLivery online gives a "Malformed message" toast (F3.1 of 2026-11) · S2 · read · FIXED (250b2bb; deployed)

- `lobby_screen.gd:69, 751` send it; the server's protocol has no case for it. Fix: the server accepts it (a deploy),
  or the client sends it only to local / device-hosted rooms.

### A-ECON-2 · A pass tier's 50 coins are lost when signed in · S2 · read · OPEN

- `progression.gd:620-623` grants coins only offline (the preview balance); signed in nothing is given but the tier
  is marked claimed and the screen says "50 coins". Needs a server grant or the tier shown as not yet available.

### A-SESS-10 · Every race leaked 40 nodes, ~265 objects and ~3.5 MB · S1 (memory over a long session) · reproduced · FIXED

- The leak probe (`tests/leak_probe.gd`, rendered: a session does not load headless; races torn down as
  `App.teardown_connection` does) on c307458, 6 races of 4 s at Low: orphan nodes 0 -> 40 -> 80 ... 240 (+40 a race),
  objects +265, resources +147, static memory +3.5 MB a race.
- The orphans (`Node.get_orphan_node_ids()`, each root named by its labels): the replay's proxy and camera
  (`session_replay.gd`: in the tree only while a replay is open, removed after it, never freed) and the HUD's
  one-platform widgets (on a computer the phone's speed and lap-time pill, on a phone the dial, the tyre panel, the
  inputs, the relative...: never in the tree, so not freed with the HUD).
- Fix: `SessionReplay.free_replay_nodes` from `RaceSession.dispose`; `Hud` frees its own and its overlays' members
  that have no parent when it is deleted. After: orphans 0 every race, computer and phone layout (`APEX_TOUCH=1`).
- What still grows is the car model cache filling with each race's new cars (see A-PERF-3): races 2 -> 3 with no new
  car: +25 objects, +2 resources, +0 MB.

### A-PERF-2 · Every race on a phone added a touch-settings listener that was never removed · S3 · read · FIXED

- `ui/touch_prefs.gd on_change` appended `TouchControls._layout` each race; nothing removed it: the list grew a race at
  a time and each settings change called the freed controls. Now listeners whose object is gone are dropped.

### A-PERF-3 · The car model cache has no bound · S3 · suspected (phone memory) · OPEN

- `game/assets.gd _models` keeps every car model loaded (all LODs) for the app's life; each race's grid adds the cars
  not seen before (models 3 -> 5 in the probe's second race). With full-detail cars (the user's choice, memory
  `car-detail-decision`) a phone that has raced against every car holds every car. Measure on the phone (memory after
  N races with different grids) before deciding a bound (keep the player's car and the last grid's).

### A-APP · the app shell (second round, 2026-12-08)

- **A-APP-1 · S2 · read · FIXED (c0b7720).** In a race, Pause -> Settings -> Esc / B / back closed the pause behind
  Settings and the race went on under it (a pad-only player could not close it); a lobby modal stayed over the race
  on a computer. Now the race closes the app's top modal first (`cb.close_modal`), and modals are freed when a race
  loads on every layout.
- **A-APP-2 · S2 · read · FIXED (f71f6cf).** Back on the phone's results ran the page before the race's back action
  (rewards and cards skipped, the room's connection left open); `App.join` then added a second Connection kept for
  the app's life. Now `back_to = next`, and `join` tears an open connection down first.
- **A-APP-3 · S2 · read · FIXED (08964d9).** An online room left within 15 s had its auto-fill timer add 7 AI cars to
  the next room (a solo lobby). The timer is tied to its room.
- **A-APP-4 · S2 · read · FIXED (7f73dd0).** The store's wallet and invite code (statics, 20 s) outlived a change of
  account: the old account's coins and invite code were shown and shared. Tied to the account now.
- **A-APP-5 · S2 · read · FIXED.** Signing out was forgotten on restart (in memory only): now kept with the device key
  (d3135f6). The boot resume showed a blank screen while it waited: now "Signing in…" (`MenuScreen.busy`), and a
  resume answered after the screen moved on does nothing.
- **A-APP-6 · S2 · read · FIXED (d3135f6).** Signing out from a race's settings left the pause menu over the sign-in
  screen and the display kept on.
- **A-APP-7 · S3 · suspected (phone) · FIXED, to confirm on the Pixel (01a8410).** The 120 Hz race display was not
  asked again after a resume (Android makes a new surface).
- **A-APP-8 · S2 · read · FIXED (a90aeed).** In a local room every paint change (each step of the colour picker's drag) sends
  `setLivery`, and the room's answer rebuilds the whole lobby page: a new preview viewport, the car reset to angle 0,
  the picker's popup closed. Send it once when leaving the Paint page.
- **A-APP-9 · S2 · read · FIXED (a8430fa).** Doubling a race's credits with the ad skipped the rival-beaten and
  cup-complete cards.
- **A-APP-10 · S4 · reproduced · FIXED (7bc2cd6).** The menu's rerender ran after the menu was replaced (a store
  answer arriving late): a script error in menu_buttons_test.
- **A-APP-11 · S4 · reproduced · FIXED (2026-12-19: `UIW.open_modal`, `tests/modal_test.gd`).** The two awaits now check their controls. OPEN: no double-tap guard on
  modals. `social_ui.gd:263-268, 448-452` use controls after an await without a validity
  check (a script error when the modal is closed meanwhile); modals have no double-tap guard (two Settings stack).

### A-PHYS / A-AI / A-PERF (second round, 2026-12-08)

- **A-PHYS-1 · S2 · reproduced · FIXED.** One non-finite step (a velocity of NaN or 1e30: a solver blow-up) left the
  tyres' and brakes' temperatures, the wear, the wheel speeds and the AI's steering NaN for the session; the car sat
  at ~2 m/s and could send NaN states. The safety net now also checks the velocity (finite, under 200 m/s), the
  angular velocity and the orientation, and puts right what is non-finite; the AI resets a NaN steer. Measured with
  the injected fault (headless, Spa, AI car): before, NaN and stuck 7 s later; after, the car is put back and drives
  on (34.6 m/s 6 s later, every value finite).
- **A-PERF-5 · S3 · reproduced · FIXED.** A bot's hard-contact list was never drained (only the player's is): 120
  entries a second against a barrier, kept to the end. Capped at 32 (the player's is drained every frame).
- **A-AI-1 · S2 · read · FIXED.** A departed driver's car (hidden, never removed) stayed traffic for the bots: they
  braked for it and stopped 10 m behind empty road, reset, and stopped again for the rest of the race. Remotes
  carry `departed`; the bots' traffic skips them.
- **A-AI-2 · S2 (determinism) · read · FIXED (2026-12-19: in the physics step, `tests/wake_test.gd`).** The slipstream is smoothed per render frame
  (`race_session.gd update_wake`: 31 ms at 144 fps, 150 ms at 30), counts only cars visible to the camera, and the
  bots' traffic reads remote velocities written per frame: an offline race with bots plays out differently with the
  frame rate and the camera (phone vs PC). Fix: the wake in the physics step at a fixed dt; changes behaviour.
- **A-PERF-4 · S3 · reproduced · FIXED (2026-12-19: every race sound rendered ahead in a thread, `tests/synth_ahead_test.gd`).** Engine pops and bird chirps are synthesised on the main thread: a pop's cache
  miss 2.2 ms (worst 4.3), ~6,000 possible keys, never cleared (4.2 MB for 200 pops, ~125 MB at saturation); a chirp
  5.9 ms (8.6 worst), every 1-4 s in daylight on the grid and in TV views. Fix: quantise and pre-render.
- **A-PERF-6 · S3 · measured · FIXED (2026-12-19: 184 -> 53 us, nothing allocated, `tests/input_read_test.gd`).** Wheel / pedal / pad polling allocates every frame (device lists, pad names,
  17 dictionaries in `PadMap.read`): 178 us a frame with 3 devices and 27 bindings.
- **A-PERF-7 · S3 · suspected · FIXED (bb9edae).** `CarVisual.set_lights` rewrites every lamp material every frame for every car
  (~60-120 material updates a frame with 12 cars); the safety car's overrides too. Return when nothing changed.
- **A-PERF-8 · S3 · measured · tried, no gain.** `GroundQuery.cast` builds a second dictionary per wheel ray (6.1 us
  against ~3.7 for the bare ray). Returning the engine's dictionary with our keys added measured 6.0-6.1 us against
  6.1-6.7 before (vehicle_bench, twice each): within noise, reverted. The cost is elsewhere (the meta lookup, the
  patches); a typed out-parameter filled in place would be the next try.
- **A-PHYS-2 · S2 · reproduced · FIXED (2026-12-19, `tests/tyre_test.gd`: 390 of 10,860 cases pushed with the slide, now none).** `slip_angle * stiff` passes pi/2 above ~82-87 degrees of slip when
  the hot pressure is over 29 psi; past it the tangent flips and the lateral force pushes the wrong way in a fast
  spin. Clamp to +-(pi/2 - 0.05), then the baselines. (The web game has the same line.)
- **S4:** `vehicle.gd:362` names `SessionBots.step_bot_physics` (gone), `_threaded` is never set. FIXED (2026-12-20): rain starting
  mid-race created every car's spray material in one frame (`session_world.gd:59-65`): a possible phone hitch.

### A-TEST / A-REL / A-HEALTH / A-SCALE (third round, 2026-12-08)

- **A-TEST-1 · S2 · reproduced · FIXED (02fef24).** Tests use the developer's own `user://` (the same folder as the
  PC app's saves): signin_test and guest_test delete or overwrite the real `device.json` / `account.json` and put
  them back only at the end (a test killed in between loses the device key, the only way back into a guest
  account); the tests that build the App (menu, mobile_paint, phone_paint, phone_settings...) send the real token to
  the live server when no `APEX_SERVER` is set. **This happened during the audit**: a reader ran mobile_paint_test
  and others, which sent read-only `wallet` / `invite` requests with the PC's token to the live server. Afterwards
  `device.json` is in place (id, key, nick; no `signedOut`), `account.json` is absent (the next start resumes with
  the key). Fix: give tests their own user folder (`XDG_DATA_HOME=$(mktemp -d)` in gd.sh and baseline.sh; menu_test's
  account line re-recorded on purpose).
- **A-TEST-2 · S3 · reproduced · OPEN (the user's call).** phone_paint_test fails ("the livery editor is on
  screen"): it tests `MobileHome.paint` (`mobile_home.gd:450-457`), which nothing else calls since feded7a sent the
  phone's Paint to `MobilePaint` (proof: scripts, tests, tools, project.godot, scenes searched). The test is stale;
  the test and the function would go together.
- **A-TEST-3 · S3 · read · FIXED.** Valle Serena (layout 8) is not in check.sh: `baseline.sh` loops `tracktest` and
  `ailap` over 0..7. Loop over the layout count, record the three baselines on purpose.
- **A-TEST-4 · S3 · read · OPEN.** compare.sh's `DROP` pattern `[0-9]+ ?ms` drops whole lines with results:
  tracktest's collision body count, roomtest's timed lap (only the test's 400 ms tolerance is left). Replace the
  number instead of dropping the line (re-record the baseline on purpose).
- **A-TEST-5 · S4 · read · FIXED** (compare.sh leaves the line out; the test is unchanged). conntest compares `live server public rooms: 0` exactly: it fails when anyone has
  a public room open and passes when the server is unreachable.
- **A-TEST-6 · S3 · FIXED in part.** The six passing tests are in check.sh now, with two new ones:
  `car_entries_test` (A-SCALE-2) and `career_pay_test` (Career.add_session: the win, the prize, the clean bonus).
  OPEN: Garage / Shop, RemoteCarBuffer, pits and race control headless. Passing headless tests not in check.sh: cup_prize, error_text, mobile_paint,
  phone_settings, touch_scroll (`APEX_TOUCH=1`), paint_wheels. No test at all, by risk: Garage / Shop (spending),
  `Career.add_session` (A-SESS-8 was there), `RemoteCarBuffer`, pits and race control (rendered race_test only),
  `TouchPrefs`. Dev tools in tests/ that check nothing: corners_print, inspect_*, raceline_plot, vehicle_bench,
  hud_demo, shot_track, drive_demo, menu_shots.
- **A-REL-2 · S2 before any public release · read · FIXED (2026-12-19: Settings > Account > About, `tests/credits_test.gd`).** Left for a public release: the car and circuit models have no licence for it, the pit crew and older tree models no source on record. No attribution ships: the export excludes `*.md`
  (`assets_credits.md`: 15 CC-BY 4.0 assets, the DEM), the WebRTC libraries' and Godot's licence notices are shown
  nowhere. A Credits page reading an included file plus `Engine.get_license_text()`.
- **A-ECON-3 · S3 · reproduced · FIXED (2026-12-19, `tests/shop_test.gd`).** Enter twice in one frame on Upgrade bought two
  stages (24,000 for an 8,000 one); a car bought during its trial was swapped back after the race.
- **A-ECON-4 · S3 · reproduced · FIXED in part (2026-12-19/20, `tests/purchase_test.gd`, `tests/shop_test.gd`).** The app
  killed in the middle of a purchase or a reward: 11 of 13 kinds lost the credits or paid twice, now whole or not at
  all; two taps 0.2 s apart on Upgrade bought two stages, now one. OPEN (an economy decision): with every car owned a
  blueprint reward gives nothing: 30 % of the free packs are empty after the ad, and steps of the login calendar.
- **A-REL-3 · S4 · read · OPEN (needs the phone: the Play Games plugin may want it).** `permissions/access_network_state=true` with nothing using it.
- **A-REL-4 · S4 · OPEN.** 533 of the 737 warnings are "return value discarded" (`return_value_discarded=1`), which
  hides the kinds that point at bugs (39 incompatible ternaries, 59 integer divisions); compare.sh ignores the count.
- **A-HEALTH-1 · S4 · read · FIXED.** `app.gd:883` `intro_cars`: 4 of 6 ids are the web game's, not in cars.json; the
  intro only ever shows two cars.
- **A-SCALE-1 · S3 · read · FIXED (27af299).** Valle Serena showed Germany's flag and "Nürburg, Germany" (no entry in
  LobbyScreen's tables). Also `weather.gd:139` silently uses the Nürburgring's climate for it (deliberate enough: the
  look profile says the same climate).
- **A-SCALE-2 · S4 (risk) · read · FIXED (tests/car_entries_test.gd in check.sh).** A new car not in `CarsDb.BRAND_FREE` keeps its real brand name, and
  `Garage.rarity` defaults silently; compare.sh only checks cars that have a simtest baseline. A headless check that
  every selectable car has both entries.

**What a change touches today (A-SCALE):**
- A circuit: `data/tracks.json` entry, `data/tracks/<id>.json`, `assets/maps/<id>/`, `data/racelines`,
  `data/ai_learned`, `<id>_look.gd` and a branch in `SpaLook.use`, LobbyScreen's four tables, `Weather.CLIMATE`,
  optionally the cups (progression), `Career.all_circuits`, `PIT_SURFACE_MAPS`, packs and export presets,
  baseline.sh's loops. Moving country / location / year / climate into the tracks.json entry would cut four files.
- A car: `cars.json`, `assets/cars/<id>/`, `CarsDb.BRAND_FREE`, `Garage.CARS`, the steering lock table, car_paint's
  material tables, car_visual's glass list, interior_look, dash_display, a simtest baseline.
- A setting: settings.gd's defaults, a row on the PC page and the phone page, the preset exclusions, quality.json for
  a quality setting, TouchPrefs for a phone-only one.
- Where changes collide: race_session.gd (24 commits since f55c9e6) and app.gd (22): the top layer and the shell take
  the phone, performance and feature work. room_core, lobby_screen, car_visual change rarely: no split is justified.

### Server deploy, 2026-12-08 (the user: "yes deploy the server fixes")

- Deployed version `b0d67cfb-fe1a-48f9-9108-454184c1e294` of apex-ghost-server (the previous deploy was 2026-12-04;
  no server-side commit between them but these): setLivery accepted (A-NET-7), bumps between cars apart dropped
  (A-NET-4), a pit-lane lap keeps its validity (A-SESS-7), Valle Serena raceable online (a622165).
- Checked: vitest 91 passed (two new tests), typecheck of server and shared; the live server answers (conntest's
  room list); the same code on a local `wrangler dev` with an isolated user folder: a guest's room takes the paint
  (no error) and Valle Serena.
- Not deployed, on purpose: A-NET-3 (lap times from client stamps). A check on the stamp's lag would also drop a
  legitimate phone's samples after it sleeps (A-NET-6: the clock is behind until it re-syncs), losing its laps; it
  needs A-NET-6 fixed and a measurement of real lags first.

## More findings

- **A-SESS-9 · S3 · suspected.** The frame loop builds dictionaries and arrays per car per frame:
  `race_session.gd:1148-1164 update_wake`, `1173-1182 update_audio`, `susp := [..]` at 885 / 1111 / 1129,
  `session_hud_feed.gd` five `wheels.map()` at 30 Hz. Measure with `APEX_PROF=1` before changing.
- **A-PERF-1 · S3 · read · FIXED.** `App._apply_ui_scale` built `overlay_layer.get_children()` every frame on a
  phone; now by index.
- **A-NET-8 · S3 · read · OPEN.** The clock ping every 3 s for ever (`connection.gd:305`), the cause of the server's
  exhausted quota in 2026-11. 15-30 s once synced would cut a lobby's messages ~6×. An APK change; the user chose
  "not now" then.
- **A-NET-9 · S3/S4 · reproduced · FIXED (2026-12-19, `tests/p2p_link_test.gd`; chat for guests of a device-hosted race still missing).** Device-hosted races: a guest whose WebRTC link never opens stays polled for ever
  (`p2p.gd:114-116`); `P2pSocket` continues after its awaits with `_pc` possibly null (`p2p.gd:210`); guests of a
  device-hosted race have no chat (`race_session.gd:220`, `app.gd:691`).
- **A-SAVE-4 · S4 today · read · FIXED in part.** A pack whose file is not a plain name is dropped from the manifest
  (`TrackPacks._safe_manifest`). Still OPEN before hosting: https only, a signed manifest, a full disk's loop. A pack's file name from the manifest is used in a path unchecked
  (`track_packs.gd:116, 246, 260`), and its hash comes from the same manifest. Downloads are off
  (`apex/packs_url=""`); before they go on: reject `/`, `\`, `..`, require https, sign the manifest. A full disk
  loops as "damaged download".
- **Protocol parity (A-NET).** `damage.id` (a bot's damage) never sent; `pit.tow`, `setRules.botLevel` never sent;
  `addBot.nick` dropped by the server; chat's `rc` not on the server. None visible today but setLivery (A-NET-7).

## Checked, not a bug

- The Linux export preset includes `tests/*`: it is named "Linux (test build)" on purpose; the Android preset
  excludes `tests/*`.
- No keystore path, user or password in `export_presets.cfg` or its history: they come from the environment.
- `PerfOverlay` rebuilding its text and a lambda per frame (`app.gd:576-579`, `perf.gd:57`): only while the debug
  overlay is on.

- Results paid twice: `show_results` runs once per session (`_drop_session` disconnects `_on_message`); a rebuilt
  ResultsScreen is guarded by `lastScored`.
- A penalty after the flag, the leader finishing while others pit, bots serviced twice, a tie on the line, a pit
  exit before the line (every track's `exitS` is after it): handled (race_tracker / race_control).
- Teardown: `dispose` disconnects the connection's signals, frees the HUD, the pit menu and the session audio, clears
  the quality step-down; nothing connects to the autoloads from the session files.
- Server code redemption is a transaction with a per-user use check (409 on a repeat); ad and claim callbacks check
  and mark their state before paying.
- Online coins and the Driver Rating don't trust a device host (no `env.record`, no account in P2P hello).
- Binary car-state packets: exact lengths and slots checked; a peer's JSON capped at 2,048 characters and typed.
- No token or device key printed or sent to peers.
- `devInfinite` / `devAutodrive`: debug builds only; a saved `devInfinite: true` does nothing in a release build.

## Decisions to revisit (the user's call)

- **Before real payments:** everything sold for money must be granted and remembered by the server (Play Billing's
  purchase token checked there): the starter pack, the deals, VIP, remove-ads, the premium pass, coin packs. Today
  credits, blueprints, cars, upgrades, `passPremium` and the shop's `bought` live in local JSON an edited file can
  change (nothing paid is granted yet: Pay is disabled).
- **Server coins against AI cars:** `coinsForResult` needs 2 entrants, and bots count (`room.ts:1061`): one signed-in
  driver with easy bots earns coins every race; the physics run on the player's machine. Finish-only coins or none
  without two people, and a daily cap.
- **A career starts with 100,000 credits:** ported from the web's career (b7902ca), when cars cost ~450,000; the
  phone garage's cars cost 60-320k (1a332fd) and the start was not revisited: a car on day one.
- **The device clock** decides the dailies, the login calendar, the gift and the free bonus: moving it forward and
  back claims them again. Fine for credits; server time for anything of real value.
- **Quitting a race dodges its Safety Rating loss** (nothing is scored without results).
- **`retain_data_on_uninstall=false`:** a reinstall loses offline progress.
- **APK version code is 1** (`export_presets.cfg`): Play needs it raised for every upload; the APK is ~1.6 GB
  without Gradle builds (Play's base size limit: AAB and asset packs).

## Needs the phone / the server / a rendered run

- Server: A-NET-3, A-NET-4 (server side), A-SESS-7, A-NET-7, A-ECON-2, a 410 for a deleted account (A-SAVE-2).
- Phone: A-NET-6 (resume after deep sleep), A-NET-8's effect on the quota.
- Rendered: A-SESS-5's incident count. The leak probe is rendered (`tests/leak_probe.gd`).
- Phone: A-PERF-3 (memory after many races with different grids).
