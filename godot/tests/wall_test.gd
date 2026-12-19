extends SceneTree
## Cars driven into the walls (headless): from the middle of the road every so many metres, to both sides, at 80 and
## 150 km/h, 8 and 25 degrees off the road's direction. How many end on their side or roof, and how many end over the
## wall with nothing under them.
##   godot --headless --path godot --fixed-fps 120 -s tests/wall_test.gd -- <layoutIndex> <fromM> <toM> <everyM>   (LIST=1: where)

const DT := 1.0 / 120.0

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	_run.call_deferred()

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var track := TrackData.load_layout(TrackData.list_layouts()[int(a[0])])
	var holder := Node3D.new()
	root.add_child(holder)
	TrackCollision.build(holder, track)
	await physics_frame
	await physics_frame
	var gq := GroundQuery.new(root.world_3d)
	var cl: Array = track.centerline
	var out := {"stays": 0, "flips": 0, "gone": 0}
	var met := 0
	var bad: Array = []
	var from := float(a[1])
	while from < float(a[2]):
		var i := 0
		while track.cumS[i] < from:
			i += 1
		var tx: float = cl[(i + 1) * 3] - cl[i * 3]
		var tz: float = cl[(i + 1) * 3 + 2] - cl[i * 3 + 2]
		for side: float in [1.0, -1.0]:
			for kmh: float in [80.0, 150.0]:
				for ang: float in [8.0, 25.0]:
					var v := Vehicle.new()
					v.setup_car(CarsDb.by_id("2024_porsche_992_gt3_r"), gq, {"tc": 1, "abs": true, "stability": false, "steering": false}, DamageState.new())
					v.controls.throttle = 0.4
					root.add_child(v)
					await physics_frame
					v.place(cl[i * 3], cl[i * 3 + 1], cl[i * 3 + 2], atan2(tx, tz) + deg_to_rad(ang) * side)
					v.fit_tyres(Tyres.COMPOUNDS.medium, 80.0)
					v.linear_velocity = v.global_transform.basis.z * kmh / 3.6
					v._pre_vel = v.linear_velocity
					for w in v.wheels:
						w.omega = kmh / 3.6 / w.radius
					var tilt := 1.0
					var touched := false
					for k in 360:
						await physics_frame
						tilt = minf(tilt, v.global_transform.basis.y.y)
						for b in v.get_colliding_bodies():
							touched = touched or (b.collision_layer & VehicleConsts.LAYER_WALL) != 0
					var gone: bool = gq.cast(v.global_position + Vector3(0, 1.5, 0), Vector3.DOWN, 12.0).is_empty()
					var r := "gone" if gone else ("flips" if tilt < 0.5 else "stays")
					out[r] += 1
					met += 1 if touched else 0
					if r != "stays":
						bad.append("%s from %.0f m, %s, %.0f km/h, %.0f deg%s" % [r, from, "left" if side > 0.0 else "right", kmh, ang, "" if touched else " (no wall met)"])
					v.queue_free()
		from += float(a[3])
	print("%s: %s of %d runs, %d met a wall" % [track.name, out, out.stays + out.flips + out.gone, met])
	if OS.get_environment("LIST") != "":
		for b: String in bad:
			print("   ", b)
	quit()
