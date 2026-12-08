# Job: a full audit of the Godot app (bugs, risks, weak code, scale), then the fixes you pick

Paste this whole file to Claude Code in the GridCorsa repo, in a fresh session. The job runs across several sessions;
`docs/audit/findings.md` (which you create) carries the state between them. To resume, paste this file again and say
"resume": read `findings.md` and `git log` since its starting commit, and carry on from the first unfinished step.

---

You are auditing GridCorsa, a multiplayer GT3 sim racer, for the **Godot app only** (`godot/`, GDScript, Godot 4.7.2,
Jolt physics at 120 Hz on PC / 60 Hz on phones, Forward+ on PC, the Compatibility renderer on Android; a Pixel 10a is
the reference phone). About 39,400 lines in 185 scripts:

| Folder | Scripts | Lines | What |
|---|---|---|---|
| `scripts/game` | 80 | 16,200 | the race session's layers, circuits' looks, cars' visuals, AI, career, progression, settings |
| `scripts/app` | 31 | 10,100 | the app shell (`App`), PC screens and the phone UI (`mobile_*`), store, lobby, briefing |
| `scripts/ui` | 27 | 5,500 | HUD, touch controls, pit menu, widgets (`UIKit`, `UIW`) |
| `scripts/shared` | 15 | 3,000 | ports of the web game's shared code: room core, race tracker, protocol, validation |
| `scripts/physics` | 14 | 1,700 | the vehicle model, tyres, drivetrain, input |
| `scripts/net` | 7 | 1,300 | account, connection, P2P (WebRTC), JSON HTTP, remote car buffer |
| `scripts/audio`, `scripts/input` | 11 | 1,600 | engine sound, ambience, gamepads, bindings |

Plus ~50 test scripts in `godot/tests`, 13 shaders, one scene (`scenes/main.tscn`), three autoloads (`Settings`,
`Account`, `Packs`), the WebRTC addon, and the export preset (`export_presets.cfg`). The game server it talks to is
`apps/server` (Cloudflare Workers: `accounts.ts`, `economy.ts`, `room.ts`, `signal.ts`, `index.ts`).

A behaviour-preserving cleanup already ran in 2026-11 (`docs/prompts/code-quality-pass.md`, log in
`docs/code-quality/progress.md`). Since then about 60 commits added the phone UI, the F2P economy, PerfProbe, dev
settings and many performance changes. **This job is different from that one:** its first purpose is to *find what is
wrong or fragile* (bugs, data loss, money and security holes, crashes, leaks, performance traps, code that won't scale)
and only then to fix what I pick, each fix measured.

## Read first

1. `CLAUDE.md` (scope, checks, rules, Godot traps, the session's layer chain, old patterns not to copy). It overrides
   anything here that disagrees.
2. Your memory index (MEMORY.md and what it links), especially `godot-only-scope`, `godot-test-setup`,
   `godot-render-tests-open-windows`, `game-on-lg-monitor`, `release-upload-policy`, `apk-install-signature`,
   `mobile-f2p-pass`, `phone-polish-pass`, `backlog-2026-11-16` (coins are real money) and
   `code-quality-fps-pending`.
3. `godot/README.md`, `godot/MIGRATION.md`, `docs/code-quality/progress.md` (its findings F1-F6 and its "Later" list:
   check which are still true, don't rediscover them as new), `docs/prompts/phone-performance.md`.
4. `DECISIONS.md` for each area you audit (headings: grep `^#`). It records **deliberate choices with their
   measurements**. A thing it explains is not a bug just because you would have done it differently; it can still
   be a finding if the reason no longer holds or the measurement shows harm. "If it disagrees with the code, the code
   is right."

## What counts as a finding

A finding is a concrete problem with a **failure scenario**: given this input or state, this happens, and it is wrong
or costly. "This could be cleaner" without a cost is not a finding. Taste is not a finding.

Each finding gets:

- **ID** (`A-<area>-<n>`, e.g. `A-NET-3`), a one-line title, the area, file:line (several if it spans files).
- **Severity:**
  - **S1** crash, freeze, lost or corrupted save, wrong money or a way to get paid items free, a security or privacy
    hole, a release build that ships a debug/test path, a desync that breaks an online race;
  - **S2** wrong behaviour a player sees (timing, positions, penalties, rewards, a stuck screen, a setting that doesn't
    apply, a feature that breaks after the app was paused or the network dropped);
  - **S3** performance or scalability: a per-frame cost, a leak that grows over a session, an O(n²) that bites with a
    full grid, a change that today touches many files and will keep doing so;
  - **S4** code health: dead code, same-concept duplication, misleading names or comments, missing types, rule breaks
    from CLAUDE.md.
- **Confidence:** *reproduced* (a test or a run shows it), *read* (the code path is clear and you traced every caller),
  or *suspected* (needs a run you couldn't do, e.g. on the phone). Only *reproduced* and *read* findings go in the top
  list.
- **Evidence:** the code path, the searches you ran, the test output. For "unused", the full search list from
  CLAUDE.md ("Dead code needs proof").
- **Impact** (who hits it, how often), **fix** (the smallest correct change), **risk of the fix** (hot path? netcode?
  save format? determinism? rendered-only?), **cost** (rough lines/hours), and the **test** that will prove the fix.

Also keep two lists, so no session redoes the work:

- **Checked, not a bug**: suspicious things you verified are fine, with the one-line reason (e.g. "`held` at app.gd
  keeps the threaded load referenced: the CLAUDE.md trap").
- **Decisions to revisit**: deliberate choices (in DECISIONS.md or a memory) whose cost you measured; these are my
  call, not fixes.

## Rules

- **The audit phase changes no code.** Phases 0-3 only read, run and add new tests (in their own commits). No fix,
  however small, until check-in 1. A fix found early is written down and waits.
- **Tests are the reference.** Never edit, weaken, skip or delete a test to make it pass. If a test is wrong, say so.
  Adding tests is encouraged: a reproduced bug should come with the test that shows it (failing now, passing after
  the fix), committed with the fix.
- **Never guess about code you haven't opened.** Read the file and its callers before calling something a bug.
  GDScript is dynamic: search string calls, scenes, tests, tools, env hooks and the server's messages (CLAUDE.md's
  list) before saying a thing is unused or unreachable.
- **Subagents find leads, you confirm them.** A subagent's "bug" or "unused" goes in the ledger only after you open
  the code yourself. A reviewer told to find problems always finds some: drop anything without a failure scenario.
- **Know the traps before reporting them as bugs**: the self-calling lambda in a dictionary, the threaded load kept
  referenced, the root that takes no child at boot (`JsonHttp.request(..., self)`), typed loop variables over lists
  that may hold freed nodes (kept `Variant` on purpose), never seeding from `get_instance_id()` (CLAUDE.md "Godot
  traps"). Code that works around these is correct.
- **Scope.** Godot app only. `apps/client` and `packages/shared` are the old web game: read them only to compare a
  port, never edit. `apps/server` is read-only for this job: a protocol or authority problem goes in the ledger as a
  server finding, fixed only if I say so. No edits to `RESOURCES/`, `godot/assets`, `godot/data` or the private car and
  circuit models. The working tree has unrelated uncommitted changes (`DECISIONS.md`, `apps/client/...`,
  `tools/e2e/tour.mjs`): leave them alone and never stage them.
- **Nothing outward without asking, one OK per action:** no push, deploy, upload, release, APK install, or request to
  the live server's accounts or economy. Use a local server for account/economy probes
  (`APEX_SERVER=http://127.0.0.1:8799`, `wrangler dev` in `apps/server`, as `docs/code-quality/baseline.sh` does).
- **A rendered run opens a window**: say so before starting one, wait for my OK, and use `APEX_SCREEN=1` (the LG).
  On the phone: ask first; check the signing key before installing, then `adb install -r --no-incremental` (an
  install with another key, or incremental mode, wiped the saves on 2026-11-22).
- **Secrets**: if you find a secret, key or password in the repo, the APK or a log, don't print it in the ledger or a
  reply: give its location and kind only, and tell me at once.

## Phase 0: baseline (no edits)

1. `git status` and `git log -1`: write the starting commit and the unrelated dirty files in `findings.md`.
2. Run `tools/godot/check.sh` (20-30 min; start it in the background and do phase 1 meanwhile). It must print PASS;
   if it doesn't, the failures are the audit's first findings (check whether the baseline or the code moved, and
   which commit moved it: `git log` on the files involved).
3. Note the compile warning count from `compile_all` and every test that is not in `check.sh` (the rendered ones,
   `p2ptest`, the benches and probes): which still run, which are stale.
4. Size snapshot: lines and files per folder, the 15 longest files and the 15 longest functions (a small script in the
   scratchpad; keep its output in `findings.md`).

## Phase 1: automated sweeps (cheap, broad)

Run each sweep, then **triage every hit by reading the code** (most hits are fine: record those under "Checked, not a
bug" only when they looked suspicious). Today's counts are given so you can tell if something grew.

| Sweep | Look for | Today |
|---|---|---|
| `await` | an `await` whose owner (screen, modal, node) can be freed or closed before it resumes; code after it touching `self`, children or `app` state without a validity check; two awaits racing on the same state (a double tap starting two requests) | 197 |
| `.connect(` vs `disconnect` | lambdas connected to long-lived objects (autoloads, `Settings`, `Account`, the tree's timers) that capture a node later freed; connections made on every rebuild of a screen (stacking handlers) | 178 / 8 |
| `create_timer`, `Timer.new`, `create_tween` | a timer or tween callback that runs after its scene or race is gone | 34 / 13 |
| `static var` | mutable state shared by every instance and surviving from one race, screen or test to the next (stale caches, lists of freed nodes, flags never reset) | 130 |
| `is_instance_valid`, `queue_free`, `.free()` | double frees, use after `queue_free` in the same frame, lists that keep freed nodes, `free()` on a node still in the tree | 49 / 115 / 3 |
| `call_deferred`, string calls (`call("`, `callv`, `has_method`, `Callable(x, "`) | calls to names that no longer exist (a rename left one behind: fails silently) | 40 / 109 |
| `randf`, `randi`, `RandomNumberGenerator`, `Time.get_ticks`, `Time.get_unix` | anything in physics, AI, race control, the tracker or replay that reads the global RNG or the wall clock: it breaks determinism, replays and the 60/120 Hz parity | 63 / 68 |
| `OS.get_environment` | every env hook: does any of them do something in a release build on a phone? (They are dev hooks.) | 24 |
| `OS.is_debug_build`, `dev*` settings | each debug-only path (`devInfinite`, `devAutodrive`, PerfProbe, DevTours, `APEX_AUTO`) is unreachable in a release export | 2 |
| `print`, `push_error`, `push_warning` | prints on hot paths or in release that log private data (tokens, codes, account ids); errors swallowed with a bare `return` where the player is left on a stuck screen | 37 / 7 |
| `FileAccess`, `JsonFile`, `user://` | non-atomic writes, a corrupt file read as `{}` (a silent reset), missing-key reads, JSON numbers read back as float where an int is meant (the "LAP 1/3.0" class of bug, fixed in 35194bf: look for the rest) | 49 |
| `HTTPRequest`, `JsonHttp.request` | no timeout (`HTTPRequest.timeout` is 0, i.e. none, unless set: an await that never returns on a dead network), no retry/backoff where one is needed, a retry that repeats a non-idempotent action (an award, a purchase, a redeem) | 14 |
| `get_node`, `$`, `find_child`, `get_children()` in `_process`/`_physics_process` | lookups and allocations in hot loops | |
| `TODO`, `FIXME`, `HACK`, commented-out code | leftovers | 2 |
| `I18n.t` | player-facing strings that bypass it (literal strings into `Label.text`, `Button.text`, toasts) | |
| `_[a-z]` across files | another class's private members used from outside (the old pattern CLAUDE.md names) | |

Also run `compile_all` and read every warning (they should be 0 or justified with `@warning_ignore` and a reason).

## Phase 2: area by area (read and trace)

Audit one area at a time. For each area: list its files, read them, trace the paths below, write the findings. Use
read-only subagents (general-purpose, told "read and report findings with file:line and a failure scenario; do not
edit") for the larger areas in parallel, at most three at once, each with this file's rules pasted in; then verify
their leads yourself. The leads below are starting points from a first look, **not confirmed findings**: confirm or
clear each one.

### A-SESS: the race session (correctness first)

Files: `game/session_*.gd`, `game/race_session.gd`, `shared/race_tracker.gd`, `shared/race_control.gd`,
`game/pit_lane.gd`, `game/pit_service.gd`, `game/track_limits.gd`, `game/replay.gd`, `game/lap_delta.gd`,
`game/ghost.gd`, `game/championship.gd`, `game/career.gd`, `app/results_screen.gd`, `app/mobile_results.gd`.

- Timing and classification edge cases: a one-car race, every car a bot, a car that retires, disconnects or is
  removed mid-lap, a tie on the line, the leader finishing while others are in the pits, a lap invalidated on the last
  lap, a penalty given after the flag, the safety car or a red flag at the start or the finish, a session paused and
  resumed, a race restarted from the pause menu, the timer crossing midnight.
- Track limits, cuts, contact incidents and Safety Rating: can a single event be counted twice (two layers, or two
  frames)? Does the rating change for a race abandoned or lost to a disconnect?
- Pits: entering on the last lap, a stop requested then cancelled, fuel/tyres/damage service with rules off,
  drive-through served when the race ends.
- Results and rewards: rewards paid exactly once per race (quitting from results, a crash on the results screen, the
  app killed between the race and the save, opening results twice). `ResultsScreen.build` scores the championship as
  it builds (CLAUDE.md "old patterns"): can a rebuild score it twice?
- Frame order in `_process` / `_physics_process` is load-bearing: don't propose reordering without a measurement.
- Teardown: after a race and back to the menu, nothing of the race keeps running (timers, audio players, threads,
  signals on autoloads, static lists). **Leak probe:** add a headless or rendered test that runs N short sessions in a
  row (start, a few seconds of AI driving, quit) and prints `Performance.OBJECT_COUNT`, `OBJECT_NODE_COUNT`,
  `OBJECT_ORPHAN_NODE_COUNT`, `OBJECT_RESOURCE_COUNT` and static memory after each. Counts that grow per race are an S1/S3
  finding (the phone runs long sessions).

### A-PHYS / A-AI: vehicle, tyres, AI, determinism

Files: `physics/*`, `game/ai.gd`, `game/session_bots.gd`, `game/racing_line_prep.gd`, `shared/prng.gd`.

- Determinism: same input, same output, at 120 Hz and at 60 Hz; no global RNG, no wall clock, no iteration over a
  Dictionary whose order depends on insertion from network events, no `get_instance_id()` seeding.
- Numerical safety: divisions by speed, slip or load near zero; `NaN`/`INF` propagation (a car "fallen through the
  map" was fixed recently: check what feeds it); clamps on inputs from pads, tilt and touch.
- Hot paths: per-step allocations (CLAUDE.md "Hot paths don't allocate"). The previous pass listed some (`simulated()`
  building arrays, `step_bots` sorting, `Settings.quality_config()` stringifying JSON every frame, audio/HUD feeds
  building dictionaries): say which are gone and which remain, with a measured cost (`APEX_PROF=1`).
- Long functions (`Vehicle.step`, `AiDriver.update`): findings only with a concrete risk; adding to them needs a
  measurement.

### A-NET: online, P2P, protocol

Files: `net/*`, `shared/protocol.gd`, `shared/room_core.gd`, `shared/room_conn.gd`, `shared/room_env.gd`,
`shared/validation.gd`, `shared/clock.gd`, `game/session_base.gd` (Remote), and read-only: `apps/server/src/room.ts`,
`signal.ts`, `index.ts`.

- **Protocol parity**: every message type and field the client sends or reads against the server's. List mismatches
  (the previous pass found `setLivery` and `damage`: still open?). A message the client sends that the server drops is
  a finding.
- **Hostile or broken input**: every handler of a server or peer message with a missing key, a wrong type, a huge
  array, a string where a number is expected, an unknown car or track id. Does the client crash, freeze or desync?
  Add a headless fuzz test feeding malformed messages to the handlers (no network needed).
- **Device-hosted races** (`p2p.gd`, `local_room.gd`, `room_core.gd` running on a phone): the host is the authority.
  What can a modified guest send that the host accepts (lap times, positions, finishing, kicking others)? What can a
  modified host do to guests (only what a server could: note it)? Do the online rewards and Safety Rating trust a
  device host?
- Disconnects and reconnects at each stage (lobby, briefing, grid, race, results), the host leaving, the app
  backgrounded on Android, Wi-Fi to mobile data switch. Does every path end on a screen the player can leave?
- `remote_car_buffer.gd`: interpolation and extrapolation at packet loss, reordering, a long gap, clock jumps.
- HTTP: `JsonHttp` sets no `timeout`; a request on a network that accepts and never answers leaves its `await`
  hanging. Check every caller (sign-in at boot, the store, redeem, friends, ranking, packs).

### A-ECON: money, rewards, store, career (S1 territory: coins are real money)

Files: `game/progression.gd`, `game/career.gd`, `game/shop.gd`, `game/garage.gd`, `app/store_screen.gd`,
`app/mobile_store.gd`, `app/mobile_pass.gd`, `app/mobile_daily.gd`, `app/mobile_ads.gd`, `net/account.gd`, read-only
`apps/server/src/economy.ts`, `accounts.ts`.

- Where each balance lives and who is the authority: credits (the career's, local), coins (the server's when signed
  in, `StoreScreen.preview_coins` offline), blueprints, owned items, the pass. Anything bought with real money must be
  decided by the server. List every path where the client decides it.
- `CareerData._start()` gives a new career `"coins": 100000`: a testing value left in, or a choice? (`git log -S` it.)
- Double awards: a reward request repeated (retry, double tap, resend after a timeout); a daily claimed twice across
  a clock change or time zone; an invite or code redeemed twice; rewards granted both locally and by the server.
- Offline edits: what does a player get by editing `user://career.json` or `progression.json` on a rooted phone, and
  does any of it flow into online rewards, the ranking or the server's balances?
- `devInfinite` / `devAutodrive` gated by `OS.is_debug_build()`: confirm a release export (`--export-release`) can't
  reach them, and that a saved `devInfinite: true` from a debug build does nothing in a release one.
- Billing and ads are placeholders today: list what must change in the code before real payments (receipt check on the
  server, idempotent grants, restore purchases) as **decisions to revisit**, not as bugs.

### A-SAVE: saves, settings, packs

Files: `game/json_file.gd`, `game/settings.gd`, `game/career.gd`, `game/progression.gd`, `game/championship.gd`,
`ui/touch_prefs.gd`, `net/account.gd`, `game/track_packs.gd`, `input/device_bindings.gd`.

- `JsonFile.write` stores in place: a crash, low storage or the OS killing the app mid-write leaves a truncated file,
  and `JsonFile.read` returns `{}` for it: the career or the settings silently reset. Confirm with a test (write a
  truncated file, load), propose write-to-temp-then-rename with a kept backup.
- Schema: every saved key is read with a default; old keys still read (CLAUDE.md: keep old keys readable); numbers from
  JSON come back as float (`int()` where an int is meant); a save written by a newer version opened by an older one.
- `retain_data_on_uninstall=false` in the export: a reinstall loses offline progress. Is that what players expect from
  a game with a server account? (Decision to revisit.)
- Track packs: the SHA-256 check, a partial download resumed, a pack id or file name from `packs.json` used to build a
  path (path traversal: `../`), a full disk, a pack built for another version, mounting a corrupt `.pck`.
- `user://account.json` and `device.json` hold the session token: what's in them, who can read them, is anything
  logged.

### A-APP: app shell, screens, Android lifecycle

Files: `app/app.gd`, `app/dev_tours.gd`, `app/android_display.gd`, `app/menu_screen.gd`, `app/lobby_screen.gd`,
`app/briefing_screen.gd`, `app/mobile_*.gd`, `app/settings_*.gd`, `app/social_ui.gd`, `ui/*`.

- Navigation: back (`NOTIFICATION_WM_GO_BACK_REQUEST`, `App.go_back`, `App.top_modal`) from every screen and modal;
  a modal opened twice; a screen closed while its request is still out (see the `await` sweep); the sign-in-first flow
  (memory `sign-in-before-menu`) with the server down, slow, or answering an error.
- Android lifecycle (`NOTIFICATION_APPLICATION_PAUSED` / `FOCUS_OUT` in `app.gd`): pausing mid-race, mid-download,
  mid-purchase, during an online race; resuming after an hour (stale token, stale room); the screen rotated or the
  display mode changed; a phone call.
- State: static mutable UI state (`MenuScreen._tab`, `LobbyScreen._page`, `BriefingScreen._brief_tab`) and others
  found by the `static var` sweep: what goes wrong when it survives?
- PC vs phone screens (`store_screen` / `mobile_store`, `results_screen` / `mobile_results`, `settings_panel` /
  `settings_pages`...): same concept that already drifted into a bug (a rule or a reward that differs), or genuinely
  different screens? Only the first is a finding.
- Text: every player-facing string through `I18n.t`; long names, long translations and large UI scale overflowing
  (rendered check, later and only with OK).

### A-PERF: performance and memory (PC and phone)

- Every `_process` / `_physics_process` in the project: does it run when its node is hidden or idle (set_process
  off)? Per-frame `Array`/`Dictionary`/`String` building, `get_node`, signal emits, string formats.
- Loading: synchronous `load()` of big resources on the main thread during a race or a menu transition (hitches);
  threaded loads kept referenced; `preload` of large resources in scripts loaded at boot (start-up time, memory).
- Memory: textures and meshes kept after a race or a circuit change (the leak probe above), caches with no bound.
- Shaders on the Compatibility renderer: features that silently fall back or cost far more on the phone.
- Measure only with the tools the project has (`APEX_PROF=1`, `APEX_PROF_SPIKES`, PerfProbe, `session_test` with
  `TIMELINE=1`); phone measurements wait for me (`docs/prompts/phone-performance.md` owns that work: link to it, don't
  redo it).

### A-SCALE: does it scale (content, players, code)

Answer each with the files a change touches today and what would cut that number, without inventing layers:

- Adding a circuit (the `*_look.gd` per circuit, `track_data`, tracks JSON, packs, AI lines, learned grip, tests).
- Adding a car (cars JSON, `CarVisual.TAIL_LAMPS`, `DashDisplay.OVERLAYS`, engine profiles, the build tools).
- Adding a setting (settings dict, quality presets, PC page, phone page, migration).
- A full grid and more: costs that grow as n² with cars (contact, positions, mirrors, audio), the network messages per
  second per car, bots on the main thread (DECISIONS: worker threads were tried and dropped; don't re-propose without
  a new reason).
- The god objects: `race_session.gd` (1,200), `lobby_screen.gd` (1,070), `room_core.gd` (1,020), `app.gd` (960),
  `car_visual.gd` (860), `vehicle.gd` (840). Only where a real change keeps colliding: say which.
- The session layer chain: a field or call in the wrong layer, a layer that only forwards.
- A second language: English only today (backlog memory), but all strings through `I18n.t`: how ready is it?

### A-REL: build, export, release

Files: `export_presets.cfg`, `project.godot`, `addons/webrtc_native`, `tools/godot/*` (build scripts), the README's
Android section.

- `version/code=1` with `version/name="1.2.0"`: Play needs a higher code for every upload. How is it bumped?
- The APK is about 1.6 GB and `gradle_build/use_gradle_build=false`: Play's base size limit and AAB/asset packs.
  What would distribution on Play need? (Decision to revisit, with the facts.)
- Permissions requested vs used; the keystore only from the environment (never in the repo or the preset: check the
  preset and git history for passwords, without printing them).
- What a release build contains that it shouldn't: tests, dev tours, debug settings, the private models in a public
  zip (`release-upload-policy`), `print` noise.
- Warnings in `project.godot` (`untyped_declaration=2`, `return_value_discarded=1`): any others worth switching on?

### A-TEST: tests and tools

- Areas with no test at all (from the areas above): list them, ranked by the risk of what they guard.
- Tests that pass without checking anything, tests not run by `check.sh` that no longer work, flaky ones (run the
  suspect ones three times), tests that would pass with the feature deleted.
- The baseline: does `compare.sh` compare what matters (numbers) and ignore noise (timestamps)?
- Never edit a test to pass. Propose new ones; write the ones that reproduce findings.

### A-HEALTH: code health since the 2026-11 pass

Dead code (with CLAUDE.md's proof), same-concept duplication (three copies, or two already drifted), stale comments
that describe removed code, misleading names, missing types, header comments missing on new files, British spelling,
magic numbers without units, the old patterns CLAUDE.md lists, especially in the files added or grown since that pass
(`git diff --stat f55c9e6 -- godot/scripts`; f55c9e6 is where that pass ended).

## Phase 3: report and check-in 1

Write `docs/audit/findings.md`:

1. **Summary**: the starting commit, check.sh result, warning count, sizes; a table of findings by area and severity.
2. **Top findings**: every S1, then S2s, ranked by impact × likelihood, each in the format above.
3. **All findings by area.**
4. **Fix plan**: batches, each one kind of change in one area, ordered S1 first, then by value ÷ risk. For each: the
   findings it closes, the test that proves it, whether it changes behaviour (it usually does: a fix is a change), and
   whether it needs a rendered run, the phone or the server.
5. **Decisions to revisit** (my call), **Checked, not a bug**, **Needs the phone / the server / a rendered run**.

Commit the ledger and any new tests (tests that reproduce a bug may fail now: mark them so `check.sh` isn't broken,
e.g. keep them out of `baseline.sh` until the fix lands, and say so).

**Check-in 1: stop.** Show me: the numbers, the S1 list, the top 10 S2/S3, the fix plan, the decisions list, and what
you couldn't check. Don't edit code until I pick.

## Phase 4: fixes (only what I picked)

For each batch:

1. Reread the code and its callers (they may have moved since the audit).
2. Write or finish the test that shows the problem (failing first).
3. Make the smallest correct change. Nothing outside the batch: new things go in the ledger.
4. Verify: `compile_all` (`0 failed`, warnings not up), the new test, `tools/godot/check.sh`. A fix that should not
   move physics, AI or timing keeps the baseline numbers to the last digit; if it does move them on purpose, say which
   and why, and re-record the baseline in the same commit with the reason.
5. Commit on `main`, one fix per commit, in the CLAUDE.md style: `Fix: <what>; measured: <before -> after>; changes
   behaviour (<how>)` (or `Performance:`, `Cleanup:`, `Duplication:`, `Split:`), the finding ID in the body, ending
   with the session's `Co-Authored-By` line. No push.
6. Update the finding in the ledger: fixed in `<commit>`, how it was checked.

If a fix fails verification and the cause isn't clear after two attempts, revert it, write what you learnt, and move
on. Rendered checks are gathered and run together, after asking.

**Check-in 2** after the S1 batches, **check-in 3** at the end: findings fixed / left, numbers before and after
(warnings, sizes, fps where measured, leak probe counts), anything that changed behaviour, and what still needs the
phone or the server. Add a short DECISIONS.md section, "Audit (2026-12)", with the measured outcomes, and update
CLAUDE.md only with rules a future session can't learn from the code (e.g. "saves are written atomically through
JsonFile", "every JsonHttp call has a timeout"), keeping it under 150 lines.

## Working

- `docs/audit/findings.md` is the source of truth: update it after each area and each batch, so a fresh session or
  one after compaction carries on from it and `git log`.
- Make independent calls in parallel (sweeps, file reads, headless tests); run `check.sh` in the background.
- Temporary scripts and outputs go in the scratchpad; delete what you made only for yourself.
- Reports are plain and short: what you did, the evidence, the numbers, what's left. Say plainly when a test failed
  (with its output), when you skipped something, or when you couldn't verify. Nothing is "done" before it passed the
  checks.
