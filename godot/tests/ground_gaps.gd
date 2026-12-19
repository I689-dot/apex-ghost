extends SceneTree
## Holes in a circuit's ground (headless): every 2 m of the lap, rays every 12.5 cm across the road and 4 m past its
## edges. A hole is a place with no ground under it, with ground within 0.9 m on both sides: a wheel drops into it and
## the car trips over (Interlagos 2026-12-19: the painted edge line had no collision for hundreds of metres).
##   godot --headless --path godot -s tests/ground_gaps.gd -- <layoutIndex> [LIST=1: each stretch]

const STEP := 0.125
const PAST := 4.0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var track := TrackData.load_layout(TrackData.list_layouts()[int(OS.get_cmdline_user_args()[0])])
	var h := Node3D.new()
	root.add_child(h)
	TrackCollision.build(h, track)
	await physics_frame
	await physics_frame
	var space := root.world_3d.direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = VehicleConsts.RAY_MASK
	var cl: Array = track.centerline
	var n := cl.size() / 3
	var last_s := -10.0
	var tested := 0
	var holes := 0
	var rows := 0
	var bad_rows := 0
	var stretches: Array = []
	for i in n:
		var s: float = track.cumS[i]
		if s - last_s < 2.0:
			continue
		last_s = s
		rows += 1
		var j := (i + 1) % n
		var tx: float = cl[j * 3] - cl[i * 3]
		var tz: float = cl[j * 3 + 2] - cl[i * 3 + 2]
		var tl := maxf(1e-6, sqrt(tx * tx + tz * tz))
		tx /= tl
		tz /= tl
		var lo: float = -track.widthR[i] - PAST
		var cnt := int((track.widthL[i] + track.widthR[i] + PAST * 2.0) / STEP)
		var hit := PackedByteArray()
		hit.resize(cnt)
		for k in cnt:
			var lat := lo + k * STEP
			q.from = Vector3(cl[i * 3] + tz * lat, cl[i * 3 + 1] + 2.5, cl[i * 3 + 2] - tx * lat)
			q.to = q.from + Vector3(0, -6.0, 0)
			hit[k] = 0 if space.intersect_ray(q).is_empty() else 1
		tested += cnt
		var row_holes := 0
		var at := 0.0
		var k0 := 0
		while k0 < cnt:
			if hit[k0] == 1:
				k0 += 1
				continue
			var e := k0
			while e < cnt and hit[e] == 0:
				e += 1
			if k0 > 0 and e < cnt and e - k0 <= 7:
				row_holes += e - k0
				at = lo + k0 * STEP
			k0 = e
		holes += row_holes
		if row_holes > 0:
			bad_rows += 1
			if not stretches.is_empty() and s - stretches.back()[1] < 12.0:
				stretches.back()[1] = s
			else:
				stretches.append([s, s, at])
	print("%-40s %d of %d places across the lap have a hole (%d rays of %d), %d stretches" % [track.name, bad_rows, rows, holes, tested, stretches.size()])
	if OS.get_environment("LIST") != "":
		for st: Array in stretches:
			print("   %.0f-%.0f m, %.1f m left of the centreline" % st)
	quit()
