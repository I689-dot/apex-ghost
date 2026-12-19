extends SceneTree
## Bumps in a circuit's road that launch a car (headless): the ground along the lap, every metre, at five places across
## the road (the pit lane's and the listed stretches' smoothing on, as the wheels feel it). A bump is the road's height
## more than BUMP m off the line between the road 3 m before and 3 m after.
##   godot --headless --path godot -s tests/road_steps.gd -- <layoutIndex>

const BUMP := 0.1
const ACROSS := [-0.7, -0.35, 0.0, 0.35, 0.7]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var track := TrackData.load_layout(TrackData.list_layouts()[int(OS.get_cmdline_user_args()[0])])
	var holder := Node3D.new()
	root.add_child(holder)
	TrackCollision.build(holder, track)
	await physics_frame
	await physics_frame
	var gq := GroundQuery.new(root.world_3d)
	gq.patches = RoadPatches.build(track, gq.height_below)
	var cl: Array = track.centerline
	var n := cl.size() / 3
	var found: Array = []
	for a: float in ACROSS:
		var h := PackedFloat32Array()
		var at := PackedFloat32Array()
		for i in n:
			var j := (i + 1) % n
			var dx: float = cl[j * 3] - cl[i * 3]
			var dz: float = cl[j * 3 + 2] - cl[i * 3 + 2]
			var l := sqrt(dx * dx + dz * dz)
			if l < 0.01:
				continue
			var w: float = track.widthL[i] if a > 0.0 else track.widthR[i]
			var d := fmod(1.0 - fmod(float(track.cumS[i]), 1.0), 1.0)
			while d < l:
				var f := d / l
				var y: float = cl[i * 3 + 1] + (cl[j * 3 + 1] - cl[i * 3 + 1]) * f
				var r := gq.cast(Vector3(cl[i * 3] + dx * f + dz / l * a * w, y + 1.5, cl[i * 3 + 2] + dz * f - dx / l * a * w), Vector3.DOWN, 4.0)
				h.append(r.pos.y if not r.is_empty() else NAN)
				at.append(track.cumS[i] + d)
				d += 1.0
		for k in range(3, h.size() - 3):
			var off := absf(h[k] - (h[k - 3] + h[k + 3]) * 0.5)
			if off > BUMP:
				found.append([at[k], off, a])
	found.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	var groups: Array = []
	for b: Array in found:
		if not groups.is_empty() and b[0] - groups.back()[1] < 15.0:
			groups.back()[1] = b[0]
			groups.back()[2] = maxf(groups.back()[2], b[1])
			groups.back()[3][b[2]] = true
		else:
			groups.append([b[0], b[0], b[1], {b[2]: true}])
	print("%s: %d places with a bump over %d cm" % [track.name, groups.size(), BUMP * 100])
	for g: Array in groups:
		print("   %.0f-%.0f m: %.0f cm, across at %s" % [g[0], g[1], g[2] * 100.0, g[3].keys()])
	quit()
