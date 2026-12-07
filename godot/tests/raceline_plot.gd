extends SceneTree
## Dev check of the racing-line assist's shape (RacingLineFx), every layout: where the drawn line folds back on itself
## (a segment pointing against the road's direction: an offset larger than the corner's radius on its inside), turns
## sharply from one point to the next, or leaves the drivable width (lo / hi). Prints each layout's counts and the worst
## places (centreline index, lap metre); with OUT=<dir>, a top view of each layout as PNG: the drivable band grey, the
## line green, its bad points red.
## tools/godot/gd.sh tests/raceline_plot.gd [-- <layoutIndex>]

const PX := 1400
const TURN_DEG := 30.0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var layouts := TrackData.list_layouts()
	var out_dir := OS.get_environment("OUT")
	for li in layouts.size():
		if args.size() > 0 and int(args[0]) != li:
			continue
		var track := TrackData.load_layout(layouts[li])
		var line := AiDriver.racing_line_for(track)
		var cl: Array = track.centerline
		var n := cl.size() / 3
		var lx: PackedFloat32Array = (line.x as PackedFloat32Array).duplicate()
		var lz: PackedFloat32Array = (line.z as PackedFloat32Array).duplicate()
		RacingLineFx.ease_kinks(lx, lz)
		var cum: PackedFloat32Array = track.cumS if track.has("cumS") else PackedFloat32Array()
		var back := 0
		var sharp := 0
		var outside := 0
		var bad := PackedByteArray()
		bad.resize(n)
		var worst: Array = []
		for i in n:
			var a := (i - 1 + n) % n
			var b := (i + 1) % n
			var tx: float = cl[b * 3] - cl[a * 3]
			var tz: float = cl[b * 3 + 2] - cl[a * 3 + 2]
			var tl := maxf(1e-6, Vector2(tx, tz).length())
			var t := Vector2(tx, tz) / tl
			var seg := Vector2(lx[b] - lx[i], lz[b] - lz[i])
			var prev := Vector2(lx[i] - lx[a], lz[i] - lz[a])
			var why := ""
			if seg.length() > 1e-4 and seg.normalized().dot(t) < 0.2:
				back += 1
				why = "folds back (%.2f)" % seg.normalized().dot(t)
			elif seg.length_squared() > 1e-8 and prev.length_squared() > 1e-8 and absf(rad_to_deg(prev.angle_to(seg))) > TURN_DEG:
				sharp += 1
				why = "turns %.0f deg" % absf(rad_to_deg(prev.angle_to(seg)))
			if line.has("lo"):
				# the drawn point's offset from the centreline, against the drivable band
				var nrm := Vector2(tz / tl, -tx / tl)
				var off := (Vector2(lx[i], lz[i]) - Vector2(cl[i * 3], cl[i * 3 + 2])).dot(nrm)
				if off < float(line.lo[i]) - 0.3 or off > float(line.hi[i]) + 0.3:
					outside += 1
					if why == "":
						why = "outside the road (%.1f m; band %.1f..%.1f)" % [off, line.lo[i], line.hi[i]]
			if why != "":
				bad[i] = 1
				worst.append([i, why])
		print("%2d %-28s points %5d  folds back %3d  sharp turns %3d  outside %3d%s" % [li, track.name, n, back, sharp, outside, "" if line.has("lo") else "  (no line file: built)"])
		for w: Array in worst.slice(0, 12):
			print("     point %5d: %s" % [w[0], w[1]])
		if out_dir != "":
			_plot(track, line, lx, lz, bad, "%s/line_%02d.png" % [out_dir, li])
	quit()

## A top view: the drivable band (lo..hi round the centreline) grey, the drawn line green, its bad points red.
func _plot(track: Dictionary, line: Dictionary, lx: PackedFloat32Array, lz: PackedFloat32Array, bad: PackedByteArray, path: String) -> void:
	var cl: Array = track.centerline
	var n := cl.size() / 3
	var lo_v := Vector2(INF, INF)
	var hi_v := Vector2(-INF, -INF)
	for i in n:
		lo_v = lo_v.min(Vector2(cl[i * 3], cl[i * 3 + 2]))
		hi_v = hi_v.max(Vector2(cl[i * 3], cl[i * 3 + 2]))
	var span := maxf(hi_v.x - lo_v.x, hi_v.y - lo_v.y) + 40.0
	var sc := (PX - 20) / span
	var img := Image.create(PX, PX, false, Image.FORMAT_RGB8)
	img.fill(Color(0.08, 0.1, 0.12))
	var to_px := func(x: float, z: float) -> Vector2i:
		return Vector2i(int((x - lo_v.x + 20.0) * sc), int((z - lo_v.y + 20.0) * sc))
	for i in n:
		var a := (i - 1 + n) % n
		var b := (i + 1) % n
		var tx: float = cl[b * 3] - cl[a * 3]
		var tz: float = cl[b * 3 + 2] - cl[a * 3 + 2]
		var tl := maxf(1e-6, Vector2(tx, tz).length())
		var nrm := Vector2(tz / tl, -tx / tl)
		var c := Vector2(cl[i * 3], cl[i * 3 + 2])
		var w0: float = float(line.lo[i]) if line.has("lo") else -6.0
		var w1: float = float(line.hi[i]) if line.has("hi") else 6.0
		var o := w0
		while o <= w1:
			var p := c + nrm * o
			var q: Vector2i = to_px.call(p.x, p.y)
			if q.x >= 0 and q.y >= 0 and q.x < PX and q.y < PX:
				img.set_pixelv(q, Color(0.32, 0.34, 0.36))
			o += 0.5 / sc
	for i in n:
		var b := (i + 1) % n
		var p0: Vector2i = to_px.call(lx[i], lz[i])
		var p1: Vector2i = to_px.call(lx[b], lz[b])
		var col := Color(1, 0.15, 0.1) if bad[i] == 1 else Color(0.3, 1, 0.3)
		var steps := maxi(1, maxi(absi(p1.x - p0.x), absi(p1.y - p0.y)))
		for s in steps + 1:
			var q := Vector2i(Vector2(p0).lerp(Vector2(p1), float(s) / steps).round())
			if q.x >= 0 and q.y >= 0 and q.x < PX and q.y < PX:
				img.set_pixelv(q, col)
				if bad[i] == 1:
					for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var r := q + d
						if r.x >= 0 and r.y >= 0 and r.x < PX and r.y < PX:
							img.set_pixelv(r, col)
	img.save_png(path)
