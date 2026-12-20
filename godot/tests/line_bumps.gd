extends SceneTree
## Bumps along the bots' line (headless): road_steps.gd measures across the centreline, and where that turns a corner in
## one point its places jump metres along a slope and read as bumps (75 cm on the Nürburgring's short link, where the
## road has 11). Here the ground is read every metre of the line itself, a smooth path, and SIDES m beside it, as it is
## (the visible road) and with the smoothed stretches (what the wheels feel): the height off the line between 3 m before
## and after. And over the whole width of the smoothed stretches: how far the wheels are from the road one sees, and the
## largest step the smoothing makes within 25 cm.
##   godot --headless --path godot -s tests/line_bumps.gd -- <layoutIndex>

const BUMP := 0.08
const SIDES: Array[float] = [-1.6, -0.8, 0.0, 0.8, 1.6]
const ACROSS_M := 10.0
const ROAD: Array[String] = ["asphalt", "curb"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var track := TrackData.load_layout(TrackData.list_layouts()[int(OS.get_cmdline_user_args()[0])])
	var holder := Node3D.new()
	root.add_child(holder)
	TrackCollision.build(holder, track)
	await physics_frame
	await physics_frame
	var raw := GroundQuery.new(root.world_3d)
	var gq := GroundQuery.new(root.world_3d)
	var t0 := Time.get_ticks_msec()
	gq.patches = RoadPatches.build(track, gq.height_below)
	var took := Time.get_ticks_msec() - t0
	var line := AiDriver.racing_line_for(track)
	var cl: Array = track.centerline
	var n := cl.size() / 3
	# the line as a smooth path (Catmull-Rom), a place every metre: [x, y near the road, z, lap metre]
	var path: Array[Vector4] = []
	for i in n:
		var q: Array[Vector2] = []
		for k in range(-1, 3):
			q.append(Vector2(line.x[posmod(i + k, n)], line.z[posmod(i + k, n)]))
		# (by the points' distances: on the inside of a corner some are 3 m apart, the next 9)
		var t1 := maxf(0.01, q[1].distance_to(q[2]))
		var steps := maxi(1, roundi(t1))
		var seg: float = (track.length if i == n - 1 else track.cumS[i + 1]) - track.cumS[i]
		for k in steps:
			var f := float(k) / steps
			var at := q[1].cubic_interpolate_in_time(q[2], q[0], q[3], f, t1, -q[0].distance_to(q[1]), t1 + q[2].distance_to(q[3]))
			path.append(Vector4(at.x, lerpf(cl[i * 3 + 1], cl[(i + 1) % n * 3 + 1], f), at.y, float(track.cumS[i]) + f * seg))
	var found: Array[Dictionary] = []
	for side in SIDES:
		var h := {raw: PackedFloat32Array(), gq: PackedFloat32Array()}
		for i in path.size():
			var o := _beside(path, i, side)
			for ground: GroundQuery in h:
				var r := ground.cast(o, Vector3.DOWN, 5.0)
				h[ground].append(r.pos.y if not r.is_empty() and r.surface in ROAD else NAN)
		for i in range(3, path.size() - 3):
			var b := {}
			for ground: GroundQuery in h:
				b[ground] = absf(h[ground][i] - (h[ground][i - 3] + h[ground][i + 3]) * 0.5)
			if b[raw] > BUMP or b[gq] > BUMP:
				found.append({"s": path[i].w, "raw": b[raw], "felt": b[gq]})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.s < b.s)
	var groups: Array[Dictionary] = []
	for f: Dictionary in found:
		if not groups.is_empty() and f.s - groups.back().to < 15.0:
			groups.back().to = f.s
			groups.back().raw = maxf(groups.back().raw, f.raw)
			groups.back().felt = maxf(groups.back().felt, f.felt)
		else:
			groups.append({"from": f.s, "to": f.s, "raw": f.raw, "felt": f.felt})
	print("%s: %d places with a bump over %d cm on the bots' line (smoothing built in %d ms)" % [track.name, groups.size(), BUMP * 100, took])
	for g in groups:
		print("   %.0f-%.0f m: %.1f cm in the road, %.1f cm felt" % [g.from, g.to, g.raw * 100.0, g.felt * 100.0])
	for pair: Array in track.get("smoothRoad", []):
		var most := 0.0
		var most_at := Vector2.ZERO
		var step := 0.0
		var step_at := Vector2.ZERO
		for i in path.size():
			if path[i].w < pair[0] - 25.0 or path[i].w > pair[1] + 25.0:
				continue
			var before := NAN
			var lat := -ACROSS_M
			while lat <= ACROSS_M:
				var o := _beside(path, i, lat)
				var a := raw.cast(o, Vector3.DOWN, 5.0)
				var b := gq.cast(o, Vector3.DOWN, 5.0)
				var off := NAN
				if not a.is_empty() and a.surface in ROAD:
					off = b.pos.y - a.pos.y
					if absf(off) > most:
						most = absf(off)
						most_at = Vector2(path[i].w, lat)
					if not is_nan(before) and absf(off - before) > step:
						step = absf(off - before)
						step_at = Vector2(path[i].w, lat)
				before = off
				lat += 0.25
		print("   smoothed %.0f-%.0f m: the wheels at most %.1f cm from the road (%.0f m, %.1f m beside the line), steps of at most %.1f cm (%.0f m, %.1f m)" % [pair[0], pair[1], most * 100.0, most_at.x, most_at.y, step * 100.0, step_at.x, step_at.y])
	quit()

## The place `side` m left of the path's point i, 2 m over the road.
static func _beside(path: Array[Vector4], i: int, side: float) -> Vector3:
	var a := path[posmod(i - 1, path.size())]
	var b := path[(i + 1) % path.size()]
	var t := Vector2(b.x - a.x, b.z - a.z).normalized()
	return Vector3(path[i].x + t.y * side, path[i].y + 2.0, path[i].z - t.x * side)
