extends SceneTree
## Dev bench for the phone's race CPU (docs/prompts/phone-performance.md): one AI car on a real circuit at 60 Hz, the
## time of its physics step by section (Prof), of the AI's update, and of a wheel's ground ray (GroundQuery.cast)
## against the bare engine ray. Times only: compare a change before and after on the same machine.
## tools/godot/gd.sh tests/vehicle_bench.gd -- [layoutIndex] [steps]

const HZ := 60
const DT := 1.0 / HZ

func _initialize() -> void:
	Engine.physics_ticks_per_second = HZ
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var layout: Dictionary = TrackData.list_layouts()[int(args[0]) if args.size() > 0 else 0]
	var steps := int(args[1]) if args.size() > 1 else 3000
	var track := TrackData.load_layout(layout)
	var car := CarsDb.by_id("2024_porsche_992_gt3_r")
	var holder := Node3D.new()
	root.add_child(holder)
	TrackCollision.build(holder, track)
	var gq := GroundQuery.new(root.world_3d)
	await physics_frame
	gq.patches = RoadPatches.build(track, gq.height_below)
	var v := Vehicle.new()
	v.auto_step = false
	v.setup_car(car, gq, AiDriver.BOT_ASSISTS.duplicate(), DamageState.new())
	holder.add_child(v)
	await physics_frame
	var g: Dictionary = track.grid[0]
	v.place(g.p[0], g.p[1], g.p[2], g.yaw)
	v.set_air(20.0, 32.0, 1.225)
	v.fit_tyres(Tyres.COMPOUNDS.medium, 32.0)
	v.wetness = 0.0
	v.weather_grip = Tyres.compound_grip(v.compound, 0.0, 0.0)
	var ai := AiDriver.new(track, v, 0.97, 0.0)
	Prof.active = true
	var step_us := 0
	var ai_us := 0
	var spots := PackedVector3Array()
	for i in steps:
		var t0 := Time.get_ticks_usec()
		ai.update(DT, true, v.weather_grip * v.tyre_grip_avg(), -1.0)
		var t1 := Time.get_ticks_usec()
		v.step(DT, ai.controls)
		step_us += Time.get_ticks_usec() - t1
		ai_us += t1 - t0
		if i % 10 == 0:
			spots.append(v.global_position + Vector3(0, 0.5, 0))
		await physics_frame
	print("%s, %d steps at %d Hz: %.0f km/h at the end" % [track.name, steps, HZ, v.telemetry.speed * 3.6])
	print("vehicle step %6.1f us   ai update %6.1f us" % [step_us / float(steps), ai_us / float(steps)])
	var secs: Array = []
	for k: String in Prof._acc:
		secs.append([k, Prof._acc[k] / float(steps)])
	secs.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	print("  " + " | ".join(secs.map(func(s: Array) -> String: return "%s %.1f" % [s[0], s[1]])))
	Prof.active = false
	# the ground ray alone, at the places the car drove over
	var n := 0
	var t2 := Time.get_ticks_usec()
	for r in 4:
		for p in spots:
			gq.cast(p, Vector3.DOWN, 1.0)
			n += 1
	var cast_us := (Time.get_ticks_usec() - t2) / float(n)
	var space := root.world_3d.direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = VehicleConsts.RAY_MASK
	var t3 := Time.get_ticks_usec()
	for r in 4:
		for p in spots:
			q.from = p
			q.to = p + Vector3.DOWN
			space.intersect_ray(q)
	var raw_us := (Time.get_ticks_usec() - t3) / float(n)
	print("ground ray: GroundQuery.cast %.2f us, the engine's intersect_ray %.2f us (%d rays)" % [cast_us, raw_us, n])
	quit()
