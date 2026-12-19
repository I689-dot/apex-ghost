extends SceneTree
## The car's handling in numbers, on a flat pad, a kerb and slopes (headless, deterministic): what a physics change did.
## Skidpads (the grip and the balance at three speeds), a step of steering (how fast and how cleanly it answers),
## lifting off and braking in a corner, pitch and roll, a kerb at speed (the tyres' load, the body's jolt), standing on
## slopes, a launch, and gear changes.
##   godot --headless --path godot --fixed-fps 120 -s tests/handling_test.gd -- [carId]      (HZ=60: a phone's step)
## SETUP='{"springs": [1.27, 1.27], "ride": [-0.03, -0.03], "arb": [1.6, 1.6]}': with a garage setup, as
## CarSetup.vehicle_setup gives it to the car (VehicleConsts.neutral_setup's fields; arb: x the anti-roll bars).

var HZ := int(OS.get_environment("HZ")) if OS.get_environment("HZ") != "" else 120
var DT := 1.0 / HZ
var car: Dictionary
var v: Vehicle
var world: Node3D
var setup: Variant = null

func _initialize() -> void:
	Engine.physics_ticks_per_second = HZ
	_run.call_deferred()

func _box(size: Vector3, at: Vector3, tilt: float = 0.0, surface: String = "asphalt") -> void:
	var b := StaticBody3D.new()
	b.collision_layer = VehicleConsts.LAYER_TRACK
	b.collision_mask = 0
	b.set_meta("surface", surface)
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	cs.shape = s
	b.add_child(cs)
	world.add_child(b)
	b.transform = Transform3D(Basis(Vector3.RIGHT, tilt), at)

func _fresh(tilt: float = 0.0) -> void:
	if world != null:
		world.queue_free()
		await physics_frame
	world = Node3D.new()
	root.add_child(world)
	_box(Vector3(40000, 2, 40000), Basis(Vector3.RIGHT, tilt) * Vector3(0, -1, 0), tilt)
	v = Vehicle.new()
	v.auto_step = false
	v.setup_car(car, GroundQuery.new(root.world_3d), {"tc": 0, "abs": true, "stability": false, "steering": false}, DamageState.new())
	if setup != null:
		v.apply_setup(setup)
	world.add_child(v)
	await physics_frame
	v.place(0, 0, 0, 0)
	v.set_air(20.0, 32.0, 1.225)
	v.fit_tyres(Tyres.COMPOUNDS.medium, 32.0)
	for w in v.wheels:
		w.temp = 85.0

func _go(throttle: float, brake: float, steer: float) -> void:
	var c := Controls.new()
	c.throttle = throttle
	c.brake = brake
	c.steer = steer
	v.step(DT, c)
	await physics_frame

## Throttle that holds a speed (m/s).
func _hold(target: float) -> float:
	return clampf((target - v.telemetry.forwardSpeed) * 0.6 + 0.12, 0.0, 1.0)

func _yaw_rate() -> float:
	return v.angular_velocity.dot(v.global_transform.basis.y)

func _pitch_deg() -> float:
	return -rad_to_deg(asin(clampf(v.global_transform.basis.z.y, -1.0, 1.0)))

func _roll_deg() -> float:
	return rad_to_deg(asin(clampf(v.global_transform.basis.x.y, -1.0, 1.0)))

func _to_speed(ms: float) -> void:
	var n := 0
	while v.telemetry.forwardSpeed < ms and n < HZ * 60:
		await _go(1.0, 0.0, 0.0)
		n += 1
	for w in v.wheels:
		w.temp = 85.0
	for i in HZ / 2:
		await _go(_hold(ms), 0.0, 0.0)

func _run() -> void:
	var id := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "2024_porsche_992_gt3_r"
	car = CarsDb.by_id(id)
	if OS.get_environment("SETUP") != "":
		setup = VehicleConsts.neutral_setup()
		setup.merge(JSON.parse_string(OS.get_environment("SETUP")), true)
		car = car.duplicate(true)
		var arb: Array = setup.get("arb", [1.0, 1.0])
		car.specs.antiRollFront *= arb[0]
		car.specs.antiRollRear *= arb[1]
	print("%s (%d kg, %s), %d Hz" % [car.name, car.specs.massKg, car.specs.drivetrain, HZ])
	# the skidpads: the lock wound on slowly at a held speed
	for kmh: int in [60, 120, 200]:
		await _fresh()
		await _to_speed(kmh / 3.6)
		var best := 0.0
		var at_steer := 0.0
		var at_beta := 0.0
		var lin_steer := 0.0
		var lin_g := 0.0
		var st := 0.0
		var smooth := 0.0
		var spun := false
		var roll := 0.0
		while st < 1.0:
			st += DT / 14.0
			await _go(_hold(kmh / 3.6), 0.0, st)
			smooth = lerpf(smooth, _yaw_rate() * v.telemetry.forwardSpeed / 9.81, DT * 4.0)
			if lin_g == 0.0 and smooth > 0.5:
				lin_g = smooth
				lin_steer = rad_to_deg(v.steer_angle)
			if smooth > best:
				best = smooth
				at_steer = rad_to_deg(v.steer_angle)
				at_beta = rad_to_deg(v.telemetry.slipBody)
				roll = _roll_deg()
			if absf(v.telemetry.slipBody) > 0.5:
				spun = true
				break
			if v.telemetry.forwardSpeed < kmh / 3.6 * 0.7:
				break
		var ack := rad_to_deg(v.wheelbase * lin_g * 9.81 / pow(kmh / 3.6, 2.0))
		print("skidpad %3d km/h   peak %.2f g at %.1f deg of lock, body slip %.1f deg, roll %.2f deg | understeer %.2f deg/g at half a g%s" % [kmh, best, at_steer, at_beta, absf(roll), (lin_steer - ack) / maxf(0.1, lin_g), "  SPUN past the limit" if spun else ""])
	# a step of steering at 130 km/h
	await _fresh()
	await _to_speed(130 / 3.6)
	var trace: Array = []
	for i in int(HZ * 2.0):
		await _go(_hold(130 / 3.6), 0.0, 0.11)
		trace.append(_yaw_rate())
	var last: float = 0.0
	for i in HZ / 2:
		last += trace[trace.size() - 1 - i]
	last /= HZ / 2
	var t90 := 0.0
	for i in trace.size():
		if trace[i] >= 0.9 * last:
			t90 = (i + 1) * DT
			break
	print("step steer 130     yaw rate 90 %% in %.0f ms, overshoot %.0f %%, settles at %.2f rad/s" % [t90 * 1000.0, (trace.max() / last - 1.0) * 100.0, last])
	# off the throttle, then on the brakes, in a corner at ~0.85 of the grip
	for how: String in ["lift", "trail brake"]:
		await _fresh()
		await _to_speed(150 / 3.6)
		var lock := 0.0
		for i in HZ * 3:
			lock = minf(lock + DT * 0.12, 0.2)
			await _go(_hold(150 / 3.6), 0.0, lock)
		var y0 := _yaw_rate()
		var ymax := 0.0
		var bmax := 0.0
		for i in int(HZ * 1.5):
			await _go(0.0, 0.35 if how == "trail brake" else 0.0, lock)
			ymax = maxf(ymax, _yaw_rate())
			bmax = maxf(bmax, absf(rad_to_deg(v.telemetry.slipBody)))
		print("%-11s 150    yaw rate %.3f -> %.3f rad/s (%+.0f %%), body slip up to %.1f deg" % [how, y0, ymax, (ymax / y0 - 1.0) * 100.0, bmax])
	# pitch: full throttle from 60, full brakes from 200
	await _fresh()
	for i in HZ:
		await _go(0.0, 0.0, 0.0)
	var p0 := _pitch_deg()
	await _to_speed(60 / 3.6)
	var squat := 0.0
	for i in HZ:
		await _go(1.0, 0.0, 0.0)
		squat = minf(squat, _pitch_deg() - p0)
	await _to_speed(200 / 3.6)
	var p1 := _pitch_deg()
	var dive := 0.0
	var z0 := v.global_position.z
	var n := 0
	while v.telemetry.speed > 0.5 and n < HZ * 12:
		await _go(0.0, 1.0, 0.0)
		dive = maxf(dive, _pitch_deg() - p1)
		n += 1
	print("pitch              squat %.2f deg, dive %.2f deg | 200 -> 0 in %.1f m, %.2f s" % [-squat, dive, v.global_position.z - z0, n * DT])
	# a 5 cm kerb, 1.5 m long, under the left wheels at 160 km/h, then a sharp 3 cm edge under all four
	for what: Array in [["kerb", Vector3(1.6, 0.1, 1.5), 0.9], ["edge", Vector3(8.0, 0.06, 3.0), 0.0]]:
		await _fresh()
		await _to_speed(160 / 3.6)
		_box(what[1], v.global_position + Vector3(what[2], 0.0 - v.global_position.y, 12.0), 0.0, "curb")
		var up_prev := v.linear_velocity.y
		var jolt := 0.0
		var hi := 0.0
		var off := 0.0
		var sq := 0.0
		var yaw := 0.0
		for i in int(HZ * 1.2):
			await _go(_hold(160 / 3.6), 0.0, 0.0)
			var a := (v.linear_velocity.y - up_prev) / DT
			up_prev = v.linear_velocity.y
			jolt = maxf(jolt, absf(a))
			sq += a * a
			yaw = maxf(yaw, absf(_yaw_rate()))
			for w in v.wheels:
				hi = maxf(hi, w.fz / w.fz0)
				if w.fz < 1.0:
					off += DT * 0.25
		print("%s 160           body jolt %.0f m/s2 (rms %.1f), tyre load up to %.1f x static, a tyre in the air %.0f ms, yaw kick %.3f rad/s" % [what[0], jolt, sqrt(sq / (HZ * 1.2)), hi, off * 1000.0, yaw])
	# left standing on slopes, nothing pressed
	for pct: int in [0, 8, 17]:
		await _fresh(-atan(pct / 100.0))
		for i in HZ * 2:
			await _go(0.0, 0.0, 0.0)
		var at := v.global_position
		for i in HZ * 8:
			await _go(0.0, 0.0, 0.0)
		print("standing on %2d %%   %.3f m in 8 s, %.4f m/s at the end" % [pct, v.global_position.distance_to(at), v.linear_velocity.length()])
	# a launch, and the jolts of its gear changes
	await _fresh()
	for i in HZ:
		await _go(0.0, 0.0, 0.0)
	var t := 0.0
	var t100 := 0.0
	var t200 := 0.0
	var spin := 0.0
	var revs := 0.0
	while v.telemetry.forwardSpeed < 200 / 3.6 and t < 40.0:
		await _go(1.0, 0.0, 0.0)
		t += DT
		spin = maxf(spin, maxf(v.wheels[2].slip_ratio, v.wheels[3].slip_ratio))
		revs = maxf(revs, v.drivetrain.rpm)
		if t100 == 0.0 and v.telemetry.forwardSpeed >= 100 / 3.6:
			t100 = t
	t200 = t
	print("launch             0-100 %.2f s, 0-200 %.2f s, driven wheels slip up to %.0f %% (no traction control)" % [t100, t200, spin * 100.0])
	# a downshift two gears too early, off the throttle: what the rear wheels do
	await _fresh()
	await _to_speed(170 / 3.6)
	v.drivetrain.manual = true
	var slip := 0.0
	var dec := 0.0
	v.shift(-1)
	for i in HZ:
		await _go(0.0, 0.0, 0.0)
		slip = minf(slip, minf(v.wheels[2].slip_ratio, v.wheels[3].slip_ratio))
		dec = minf(dec, v.telemetry.longAccel)
	print("downshift 170      rear slip to %.1f %%, slows at up to %.2f g" % [slip * 100.0, -dec / 9.81])
	# on the keys (the steering filter, the game's own traction control): full lock held for three seconds with the
	# throttle, the brake, or neither
	for how: String in ["throttle", "nothing", "brake"]:
		for kmh: int in [80, 180]:
			await _fresh()
			v.assists.tc = 1
			await _to_speed(kmh / 3.6)
			var slid := 0.0
			var hard := 0.0
			for i in HZ * 3:
				var c := Controls.new()
				c.digital = true
				c.steer = 1.0
				c.throttle = 1.0 if how == "throttle" else 0.0
				c.brake = 1.0 if how == "brake" else 0.0
				v.step(DT, c)
				await physics_frame
				slid = maxf(slid, absf(rad_to_deg(v.telemetry.slipBody)))
				hard = maxf(hard, absf(v.telemetry.latAccel) / 9.81 if i > HZ / 4 else 0.0)
			print("keys, lock + %-8s from %3d km/h: body slip up to %.1f deg, %.2f g, ends at %.0f km/h%s" % [how, kmh, slid, hard, v.telemetry.speed * 3.6, "  SPUN" if slid > 45.0 else ""])
	quit()
