# Phone performance and battery (polish item 29)

The user, 2026-11-24: "improve battery and overall phone performance (proper prompt)". Godot app only, the Pixel 10a
(Compatibility renderer). First measure, then change one thing at a time, each measured against the same numbers.
A change must not alter physics, AI or timing (check.sh's numbers match); a change of look is named in its commit.

## What is measured

On the Pixel, each scenario 10 minutes, the screen at the same brightness, the phone at room temperature first:

| Scenario | Where |
|---|---|
| A. Home idle | the garage home (GarageScene), nothing touched |
| B. Menus | moving through Game modes, Cars, Store, Daily |
| C. Race, medium | Nürburgring GP, 10 cars, the phone's default quality |
| D. Race, high | the same at High |
| E. Race, rain | Spa, 10 cars, wet (spray, puddles) |

For each: frame rate (median and the 1 % worst frames), the CPU and GPU time a frame, the battery used (% and mAh) in
10 minutes, and the phone's temperature at the end (does it throttle by minute 8?).

## How

- Frame times: the app's own counter (Settings `showPerf`, or a log line once a second with
  `Performance.TIME_FPS`, `TIME_PROCESS` and the viewport's measured render time, as `tests/session_test.gd` reads it).
- Battery: unplugged (USB charging hides the drain): adb over Wi-Fi (`adb tcpip 5555`, then `adb connect`), then
  `adb shell dumpsys batterystats --reset` before and `adb shell dumpsys batterystats` after (the app's estimated mAh),
  plus `dumpsys battery` (level, temperature) at both ends. Keep the first install's saves: `adb install -r
  --no-incremental` after the key check (memory: apk-install-signature), the track packs in place.
- CPU: `adb shell top -b -n 1 -p <pid>` every 30 s. Thermal: `adb shell dumpsys thermalservice` (status 0-6).

## Measured (Pixel 10a, plugged in: frame rate and CPU only; the battery numbers need the unplugged runs)

2026-12-02, SurfaceFlinger's timestats (the app's layer) and `top`:

| Scenario | fps | CPU (of one core) | Thermal |
|---|---|---|---|
| A. Home idle, after the 30 fps cap | 30.2 | 53 % | 0 |
| C/E. Quick race, Nürburgring GP, 10 cars, High, rain (first lap) | 27.2 | 147 % | 0 |

The race on High in the rain is below 30: candidates 4 and 6 first among the race's changes.

2026-12-02, later (PerfProbe on the phone, one race; the overlay's breakdown):

- The race frame: about 32-37 ms. Vsync at 60 Hz holds it to 30 fps or below (frames over 33 ms show at 20).
- Rendering: 2,150-2,600 draw calls and 12-14 ms of the renderer's CPU before; 1,600-1,700 and 8.5-9 ms after the
  shadow stand-ins, two cascades and the 300 m car limit (8e2780c, 698e2e1).
- Game code: physics and the session's frame about 16-20 ms (the vehicle model 7-12 ms: two 60 Hz steps in most
  frames below 60 fps; the session's process 4.5-6.6 ms).
- 120 Hz: the vote reaches Android (the log says so) but the phone's Smooth Display is off (peak_refresh_rate 60):
  every app stays at 60 Hz. With it on, frames under 25 ms would show at 40 fps.
- Consecutive runs heat the phone: every timing rose 25-60 % by the third race; compare within one race (PerfProbe).

## Candidate changes, by expected gain (each measured before it is kept)

1. **Menus at 30 fps on a phone** (done 2026-12-02, to measure). Nothing capped them (Settings `maxFps` is 0): the garage's 3D draws at the
   display's full rate (up to 120 Hz) all the time the home is open. Cap at 30 outside a race; the race keeps its rate.
2. **The garage draws only when something moves.** The car stands still; the camera's sway and a drag are the only
   motion. Draw its viewport on change (a drag, the sway at a few frames a second, the car loading), else keep the last
   picture; or stop the sway on a phone.
3. **Low-processor mode in the 2D menus** (Store, Daily, Cars without the 3D preview): Godot redraws only when the UI
   changes.
4. **The race on a phone: a 60 fps cap** (unless the player picks otherwise) and a resolution that follows the frame
   time (down to 70 % when frames run long, back up when there is room) instead of a fixed scale.
5. **Thermal steps:** when the phone reports moderate heat (thermal status 2+), lower the race's resolution and the
   grass and crowd before the phone throttles on its own.
6. **The costly parts of a race, measured one at a time** with session_test's TEST_SET on the PC's Compatibility
   renderer, then on the phone: shadows' cascades, grass, crowd, tyre smoke, the mirror, reflection probes, the AI's
   update rate for cars far away.

## The race's automatic step-down (2026-12-06)

The user: "build the automatic step-down". A phone's race (SessionWorld._quality_step) waits 6 s, then averages the
frame rate over 4 s: under 29 fps the grass and trees go to Medium, still under 27 the scenery's distances too. This
race only (Settings.step_down, never saved; the next race starts at the player's choice). The crowd is left out (built
at load, Medium's is High's) and so are the effects (off on the phone's renderer either way).

Pixel 10a, Nürburgring GP, 10 cars, High, qualifying from the pits: 23.8 fps in the first window (step 1), 26.4 in the
next (step 2), then 30.4 (SurfaceFlinger, 40 s; vsync's 30 the most below 60), thermal status 0.

## Where a race frame goes now (2026-12-06, Pixel 10a, Nürburgring qualifying, 10 cars, High)

- **The CPU's main thread holds it.** `top -H`: Godot's main thread (GLThread) at 94 % of a core, the other cores
  nearly idle. 75 % resolution and MSAA off each left the frame rate where it was (25-26 fps, within the runs' noise):
  the GPU is not the limit.
- The main thread's frame, 35-48 ms: the cars' physics 6-11 ms (two 60 Hz steps a frame), the session's physics 2-6,
  its frame 4-6, the renderer's CPU 9-16 (1,500-2,600 draw calls), the rest the engine's own (Jolt, the scene tree).
- Consecutive runs heat the phone (thermal 0 -> 1 by the fourth): compare within a run or after a pause.

Tried:
- **Godot's separate render thread** (`rendering/driver/threads/thread_model` 2 on Android): the app crashes at start
  (SIGSEGV in libgodot_android, the Compatibility renderer). Dropped.
- **Far bots stepped at 30 Hz**: ailap at 30 Hz laps 3-6 % slower than at 60 (2:11.6 against 2:06.1 at the
  Nürburgring) and two of four layouts did not finish: the racing would change. Dropped.
- **The car's step without string lookups** (fbbf306): 9 % faster on the PC (tests/vehicle_bench.gd, old and new in
  turn); on the phone the cars' physics read 5.9-6.4 ms a frame afterwards, against 8.2-10.8 in the morning's run
  (other car and AI level, a cooler phone: not a clean comparison). The bots' step builds no arrays (df59128).
- After both, the qualifying run held 29.1 fps at High without a step-down (23.7-27.2 in the earlier runs).

### The race itself, with the AI driving (2026-12-06/07; the hidden setting devAutodrive)

The parked runs above measured qualifying from the pits, the bots frozen there: the real race is heavier. With the AI
at the wheel (perfProbe on: High, no step-down), Nürburgring GP, 10 cars:

| | race fps | cars' physics | session frame | session physics | grass + track block | HUD |
|---|---|---|---|---|---|---|
| before (cockpit view, thermal 1) | 17.7-20 | 12-13 ms | ~9 ms | ~8 ms | 2.9-4.6 ms | 1.8-2.4 ms |
| after f2842b6, efd9871 (chase view, thermal 0) | 25-30 | 6.1 ms | 4.9 ms | 3.9 ms | 1.0 ms | 0.9 ms |

The grass tested every cell of the circuit every few metres (f2842b6) and the race tower rebuilt ~60 Controls at each
HUD update (efd9871). Shorter frames also broke the spiral: below 30 fps a 60 Hz physics needs three steps a frame,
each making the next frame longer; now two. (The camera and the phone's heat differed between the runs: the CPU
columns are the fair comparison.) Next in the list: the state samples (1.4-1.7 ms a frame: 10 cars at 20 Hz).

The larger lever left: the car model (and the AI) in native code (a GDExtension), where the GDScript step costs
~0.3 ms a car on the phone. A port that keeps every number (check.sh) is a project of its own: the user's call.

## Tried and dropped: the bots' physics side by side (2026-12-02)

The user chose "parallel car physics" for the race's CPU. Vehicle.step was split into gather (main thread: state,
ground rays), compute (the model, only the car's own values) and apply (main thread: forces, velocity, mass): 1d9af64,
kept (check.sh's numbers to the last digit). The bots' compute ran on WorkerThreadPool (Vehicle.step_side_by_side), and
a test stepping eight AI cars 1,200 steps both ways matched to the last bit. On the Pixel 10a it was slower: the bots'
step 7 ms one after another, 19.6 ms on every core (16.8 fps), 34.5 ms on three threads (12 fps). GDScript's shared
Variants (the constant tables, the cars' specs, strings) are reference-counted across threads and the cores fight over
them; the phone's small cores take some of the work. Reverted; the split stays for a native (C++) model one day.

## The user's decisions (2026-12-02)

- Menus at 30 fps: yes (done: App.MENU_FPS, a phone outside a race and its loading).
- Battery saving automatic only: no setting for the player; 4 and 5 act by themselves.

## Done when

Every scenario measured before and after, the numbers in this file, each kept change in its own commit with its
measurement; check.sh PASS.
