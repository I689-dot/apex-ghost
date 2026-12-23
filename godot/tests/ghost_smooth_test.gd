extends SceneTree
## The best-lap ghost moves smoothly at any frame rate (the user, 2026-12-22: "the best-lap ghost isn't smooth on the
## phone, it goes by teleporting"). A lap is recorded as a phone makes it: 60 Hz physics, a sample every 3 steps,
## stamped with the clock of the frame that ran the step (frames of 33 ms ± 40 %, a 150 ms hitch every 4 s, the
## engine's 8-step limit); then it is replayed at 30, 60 and 120 fps. Per frame: the ghost's step over the frame's
## time (its speed), against the mean of the frames round it (jerk, RMS %), and the largest step against the expected
## one (a jump). Headless, deterministic (seeded).
##   tools/godot/gd.sh tests/ghost_smooth_test.gd

const PHYS_HZ := 60
const R := 140.0
const REC_FRAME_S := 1.0 / 30.0
const LAP_S := 40.0

var failures := 0

func check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("ok   ", name, " ", detail)
	else:
		failures += 1
		print("FAIL ", name, " ", detail)

## The car's place at simulated time t (s): round a circle, its speed swinging between 30 and 60 m/s.
static func car_at(t: float) -> Vector3:
	var s := 45.0 * t - 15.0 * 3.0 * cos(t / 3.0)
	return Vector3(R * cos(s / R), 0.0, R * sin(s / R))

static func car_rot(t: float) -> Quaternion:
	var s := 45.0 * t - 15.0 * 3.0 * cos(t / 3.0)
	return Quaternion(Vector3.UP, -s / R)

## Records one lap as the session does on a phone (frames of jittery length run the physics steps due).
static func record_lap(g: BestLapGhost, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var step := 1.0 / PHYS_HZ
	var per_sample := PHYS_HZ / Const.STATE_HZ # (3: whole steps)
	var wall := 0.0
	var acc := 0.0
	var sim := 0.0
	var steps := 0
	var next_hitch := 4.0
	while sim < LAP_S:
		var dt := REC_FRAME_S * rng.randf_range(0.6, 1.4)
		if wall > next_hitch:
			dt = 0.15
			next_hitch += 4.0
		wall += dt
		acc += dt
		var n := 0
		while acc >= step and n < 8:
			acc -= step
			n += 1
			sim += step
			steps += 1
			if steps % per_sample == 0:
				g.record(roundf(wall * 1000.0), car_at(sim), car_rot(sim))
		if n == 8:
			acc = 0.0 # the engine drops what it could not step: the simulation falls behind the clock
	g.lap_ended(true)

## Replays the lap at fps; returns [jerk RMS %, largest step against the expected one].
static func replay(g: BestLapGhost, fps: float, seed_v: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var speeds := PackedFloat32Array()
	var t := 200.0
	var last := Vector3.INF
	while t < (LAP_S - 1.0) * 1000.0:
		var d := 1000.0 / fps * rng.randf_range(0.9, 1.1)
		t += d
		if not g.at(t):
			last = Vector3.INF
			continue
		if last != Vector3.INF:
			speeds.append(g.pose_pos.distance_to(last) / (d / 1000.0))
		last = g.pose_pos
	var sq := 0.0
	var worst := 0.0
	var k := 4
	for i in range(k, speeds.size() - k):
		var mean := 0.0
		for j in range(-k, k + 1):
			mean += speeds[i + j]
		mean /= 2 * k + 1
		var e := speeds[i] / mean - 1.0
		sq += e * e
		worst = maxf(worst, speeds[i] / mean)
	return [100.0 * sqrt(sq / maxi(1, speeds.size() - 2 * k)), worst]

func _init() -> void:
	var g := BestLapGhost.new()
	record_lap(g, 7)
	for fps: float in [30.0, 60.0, 120.0]:
		var r := replay(g, fps, 11)
		var detail := "jerk %.2f %%, largest step %.2f x the frames round it" % [r[0], r[1]]
		check("smooth at %d fps" % int(fps), r[0] < 2.0 and r[1] < 1.15, detail)
	check("no ghost before the lap's lead-in", not g.at(-500.0))
	check("no ghost after the lap's end", not g.at(LAP_S * 1000.0 + 500.0))
	check("a ghost from the line on", g.at(0.0))
	# regularise: stamps late by up to a frame, two samples of one frame sharing one, come back evenly spaced
	var b := PackedFloat32Array([0.0, 0, 0, 0, 0, 0, 0, 1, 80.0, 0, 0, 0, 0, 0, 0, 1, 80.0, 0, 0, 0, 0, 0, 0, 1, 150.0, 0, 0, 0, 0, 0, 0, 1])
	BestLapGhost.regularise(b, 4)
	check("stamps evenly spaced", b[0] == 0.0 and b[8] == 50.0 and b[16] == 100.0 and b[24] == 150.0, "%s" % [[b[0], b[8], b[16], b[24]]])
	print("PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)
