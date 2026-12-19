extends SceneTree
## Physics cases that were wrong once (headless): a punctured corner hangs low, a car that rubs a wall up a climb stays on
## its wheels, the gearbox refuses a gear that would over-rev the engine, wheels turning against the gear are no drive, a
## car put down starts without the last place's road, the brakes hold a frozen car.
##   godot --headless --path godot --fixed-fps 120 -s tests/physics_cases_test.gd      (HZ=60 with --fixed-fps 60)

var HZ := int(OS.get_environment("HZ")) if OS.get_environment("HZ") != "" else 120
var failures := 0
var world: Node3D
var v: Vehicle

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	failures += 0 if cond else 1

func _initialize() -> void:
	Engine.physics_ticks_per_second = HZ
	_run.call_deferred()

func _body(faces: PackedVector3Array, surface: String) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = VehicleConsts.LAYER_WALL if surface == "wall" else VehicleConsts.LAYER_TRACK
	b.collision_mask = 0
	b.set_meta("surface", surface)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	world.add_child(b)

## A road along +Z whose height is y(z), a wall beside it at x = wall_x (0: none).
func _road(y: Callable, from: float, to: float, wall_x: float) -> void:
	var road := PackedVector3Array()
	var wall := PackedVector3Array()
	var z := from
	while z < to:
		var z2 := z + 2.0
		var a: float = y.call(z)
		var b: float = y.call(z2)
		road.append_array([Vector3(-8, a, z), Vector3(8, a, z), Vector3(8, b, z2), Vector3(-8, a, z), Vector3(8, b, z2), Vector3(-8, b, z2)])
		if wall_x != 0.0:
			wall.append_array([Vector3(wall_x, a - 1.0, z), Vector3(wall_x, a + 2.0, z), Vector3(wall_x, b + 2.0, z2), Vector3(wall_x, a - 1.0, z), Vector3(wall_x, b + 2.0, z2), Vector3(wall_x, b - 1.0, z2)])
		z = z2
	_body(road, "asphalt")
	if wall_x != 0.0:
		_body(wall, "wall")

func _car(y: Callable = func(_z: float) -> float: return 0.0, wall_x: float = 0.0) -> void:
	if world != null:
		world.queue_free()
		await physics_frame
	world = Node3D.new()
	root.add_child(world)
	_road(y, -40.0, 600.0, wall_x)
	v = Vehicle.new()
	v.setup_car(CarsDb.by_id("2024_porsche_992_gt3_r"), GroundQuery.new(root.world_3d), {"tc": 0, "abs": true, "stability": false, "steering": false}, DamageState.new())
	world.add_child(v)
	await physics_frame
	v.place(0, 0, 0, 0)
	v.set_air(20.0, 32.0, 1.225)
	v.fit_tyres(Tyres.COMPOUNDS.medium, 85.0)

func _steps(secs: float) -> void:
	for i in int(HZ * secs):
		await physics_frame

func _roll(ms: float, dir: float = 1.0) -> void:
	v.linear_velocity = v.global_transform.basis.z * ms * dir
	v._pre_vel = v.linear_velocity
	for w in v.wheels:
		w.omega = ms * dir / w.radius

## How far the front left hardpoint sits from where it sat on four good tyres (mm, up).
func _run() -> void:
	# a puncture
	await _car()
	await _steps(1.0)
	var before := (v.global_transform * Vector3(v.wheels[0].hx, v.wheels[0].hy, v.wheels[0].hz)).y
	var load0 := v.wheels[0].fz
	v.damage.punctured[0] = true
	await _steps(1.5)
	var after := (v.global_transform * Vector3(v.wheels[0].hx, v.wheels[0].hy, v.wheels[0].hz)).y
	check(after < before - 0.01, "a flat front left tyre: the corner hangs lower (%.0f mm, its load %.0f -> %.0f N)" % [(after - before) * 1000.0, load0, v.wheels[0].fz])
	# rubbing a wall up a climb of 300 m radius at 60 m/s: the body must stay off the road
	var climb := func(z: float) -> float: return 0.0 if z < 30.0 else 300.0 - sqrt(maxf(0.0, 300.0 * 300.0 - minf(z - 30.0, 150.0) * minf(z - 30.0, 150.0)))
	var low := []
	for wall: float in [0.0, 1.35]:
		await _car(climb, wall)
		_roll(60.0)
		v.controls.throttle = 0.5
		v.controls.steer = 0.015 if wall > 0.0 else 0.0
		var deepest := 1.0
		for i in int(HZ * 2.4):
			await physics_frame
			var p := v.global_position
			if p.z > 30.0 and p.z < 170.0:
				deepest = minf(deepest, p.y - float(climb.call(p.z)))
		low.append(deepest)
	check(low[1] > low[0] - 0.06, "up a climb at 60 m/s against a wall: the car rides as high as without it (%.2f m, without %.2f)" % [low[1], low[0]])
	# a gear far too low for the speed
	await _car()
	_roll(49.0)
	v.drivetrain.manual = true
	v.drivetrain.set_gear(4)
	await _steps(0.1)
	for i in 3:
		v.shift(-1)
	var slide := 0.0
	v.controls.steer = 0.06
	for i in HZ:
		await physics_frame
		slide = maxf(slide, absf(rad_to_deg(v.telemetry.slipBody)))
	check(slide < 6.0, "three downshifts at once from 4th at 176 km/h: the gearbox keeps the engine under its limiter (gear %d, slide %.1f deg)" % [v.drivetrain.gear, slide])
	# rolling backwards in first, off the throttle
	await _car()
	_roll(12.0, -1.0)
	v.drivetrain.manual = true
	v.drivetrain.set_gear(1)
	v.drivetrain.rpm = 2000.0
	await _steps(0.5)
	check(v.telemetry.speed < 12.1, "rolling backwards in first gear: not pushed faster (12.0 -> %.1f m/s)" % v.telemetry.speed)
	# put down after a hard landing
	await _car()
	await _steps(0.5)
	v.global_position.y = 1.5
	v.linear_velocity = Vector3(0, -9.0, 0)
	var squashed := false
	for i in HZ:
		await physics_frame
		if v.wheels[0].fz > v.wheels[0].fz0 * 3.0:
			squashed = true
			break
	v.place(0, 0, 100.0, 0)
	var most := 0.0
	for i in HZ / 4:
		await physics_frame
		most = maxf(most, v.wheels[0].fz / v.wheels[0].fz0)
	check(squashed and most < 2.0, "put down while its springs were squashed: it settles (tyre load up to %.1f x static)" % most)
	# frozen on a slope, the driver on the throttle
	await _car(func(z: float) -> float: return z * 0.0875)
	await _steps(1.0)
	v.frozen = true
	v.controls.throttle = 1.0
	var at := v.global_position
	await _steps(5.0)
	check(v.global_position.distance_to(at) < 0.05, "frozen on 5 degrees with the throttle down: it stays (%.2f m in 5 s)" % v.global_position.distance_to(at))
	quit(1 if failures > 0 else 0)
