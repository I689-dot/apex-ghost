extends SceneTree
## The racing-line assist is drawn smooth and true to the road on every layout (the user, 2026-12-22: "the racing lines
## are not smooth, some of them have weird curves in a straight line or just shouldn't be there, it happens on every
## single map"). Per layout, the old drawn line (the bots' line, kinks eased) against RacingLineFx.display_line:
##   - turning on the straights (RMS degrees per point, where the road is straight: its centreline, smoothed as the
##     drawn line is, bends wider than STRAIGHT_M);
##   - zigzags: one point turning left, the next right (both over 0.5 degrees);
##   - corner colour on the straights: points there whose curvature paints the corner colour (1 / 350 m);
##   - how far the drawn line is from the bots' (99th percentile, m), and points off the drivable band by more than
##     0.6 m (a few points round a centreline point out of place are left out: there the band itself is wrong).
## OUT=<dir> writes each layout's centreline, band and both lines as JSON (tools/godot/raceline_display_plot.py draws
## them). Headless.
##   tools/godot/gd.sh tests/raceline_smooth_test.gd

## A road bending wider than this is straight (m of radius).
const STRAIGHT_M := 1000.0

var failures := 0

func check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("ok   ", name, " ", detail)
	else:
		failures += 1
		print("FAIL ", name, " ", detail)

static func turns(x: PackedFloat32Array, z: PackedFloat32Array) -> PackedFloat32Array:
	var n := x.size()
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var a := (i - 1 + n) % n
		var b := (i + 1) % n
		out[i] = rad_to_deg(Vector2(x[i] - x[a], z[i] - z[a]).angle_to(Vector2(x[b] - x[i], z[b] - z[i])))
	return out

## [RMS turn on the straights, zigzags, mean change of turn from one point to the next, corner blips]
static func shape_stats(x: PackedFloat32Array, z: PackedFloat32Array, curv: PackedFloat32Array, straight: PackedByteArray) -> Array:
	var t := turns(x, z)
	var n := t.size()
	var sq := 0.0
	var cnt := 0
	var zig := 0
	var jitter := 0.0
	for i in n:
		var a := (i - 1 + n) % n
		jitter += absf(t[i] - t[a])
		if t[i] * t[a] < 0.0 and absf(t[i]) > 0.5 and absf(t[a]) > 0.5:
			zig += 1
		if straight[i] == 1:
			sq += t[i] * t[i]
			cnt += 1
	# corner blips: the corner colour's curvature (1 / 350 m) held for one or two points only (5-10 m of yellow)
	var blips := 0
	var run := 0
	for k in n + 1:
		if k < n and absf(curv[k]) > 1.0 / 350.0:
			run += 1
		else:
			if run > 0 and run <= 2:
				blips += 1
			run = 0
	return [sqrt(sq / maxi(1, cnt)), zig, jitter / n, blips]

func _init() -> void:
	var out_dir := OS.get_environment("OUT")
	var layouts := TrackData.list_layouts()
	for li in layouts.size():
		var track := TrackData.load_layout(layouts[li])
		var line := AiDriver.racing_line_for(track)
		var cl: Array = track.centerline
		var n := cl.size() / 3
		# the old drawn line: the bots' line with its kinks eased, its curvature the bots'
		var ox: PackedFloat32Array = (line.x as PackedFloat32Array).duplicate()
		var oz: PackedFloat32Array = (line.z as PackedFloat32Array).duplicate()
		RacingLineFx.ease_kinks(ox, oz)
		var t0 := Time.get_ticks_usec()
		var shown := RacingLineFx.display_line(track, line)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		var sx: PackedFloat32Array = shown.x
		var sz: PackedFloat32Array = shown.z
		# where the road is straight, and where its centreline has a point out of place
		var cx := PackedFloat32Array()
		var cz := PackedFloat32Array()
		cx.resize(n)
		cz.resize(n)
		for i in n:
			cx[i] = cl[i * 3]
			cz[i] = cl[i * 3 + 2]
		var ct := turns(cx, cz)
		# the road's own curvature: its centreline, kinks eased and smoothed as the drawn line is
		var rx := cx.duplicate()
		var rz := cz.duplicate()
		RacingLineFx.ease_kinks(rx, rz)
		RacingLineFx.smooth_loop(rx, rz, RacingLineFx.SMOOTH)
		var road: PackedFloat32Array = AiDriver.shape(rx, rz, rx).curvature
		var straight := PackedByteArray()
		var kink := PackedByteArray()
		straight.resize(n)
		kink.resize(n)
		for i in n:
			straight[i] = 1 if absf(road[i]) < 1.0 / STRAIGHT_M else 0
			if absf(ct[i]) > 25.0:
				for k in range(-3, 4):
					kink[(i + k + n) % n] = 1
		var before := shape_stats(ox, oz, line.curvature, straight)
		var after := shape_stats(sx, sz, shown.curvature, straight)
		# distance from the bots' line, and the drivable band
		var dev := PackedFloat32Array()
		dev.resize(n)
		var worst_out := 0.0
		var worst_at := -1
		for i in n:
			dev[i] = Vector2(sx[i] - float(line.x[i]), sz[i] - float(line.z[i])).length()
			if not line.has("lo") or kink[i] == 1:
				continue
			var a := (i - 1 + n) % n
			var b := (i + 1) % n
			var tng := Vector2(cx[b] - cx[a], cz[b] - cz[a]).normalized()
			var off := Vector2(sx[i] - cx[i], sz[i] - cz[i]).dot(Vector2(tng.y, -tng.x))
			var beyond := maxf(float(line.lo[i]) - off, off - float(line.hi[i]))
			if beyond > worst_out:
				worst_out = beyond
				worst_at = i
		var sorted_dev := dev.duplicate()
		sorted_dev.sort()
		var p99 := sorted_dev[int(n * 0.99)]
		print("%2d %-26s turn change %.2f -> %.2f deg a point  zigzags %3d -> %d  corner blips %3d -> %d  turning on the straights (%2d%%) %.2f -> %.2f deg  from the bots' line p99 %.2f m  off the band %.2f m (point %d)" % [li, layouts[li].id, before[2], after[2], before[1], after[1], before[3], after[3], roundi(100.0 * straight.count(1) / n), before[0], after[0], p99, worst_out, worst_at])
		print("   built in %.0f ms" % ms)
		var tag: String = layouts[li].id
		check(tag + ": the turn changes smoothly from point to point", after[2] < 0.4 and after[2] < before[2] / 3.0)
		check(tag + ": no more than 6 zigzags", after[1] <= 6)
		check(tag + ": corner blips: at most 3, or a sixth of the old line's", after[3] <= maxi(3, int(before[3]) / 6))
		check(tag + ": within 0.9 m of the bots' line (99 %)", p99 < 0.9)
		check(tag + ": on the drivable band", worst_out < 0.75)
		if out_dir != "":
			var lo_a: Variant = Array(line.lo) if line.has("lo") else null
			var hi_a: Variant = Array(line.hi) if line.has("hi") else null
			var f := FileAccess.open("%s/%s.json" % [out_dir, tag], FileAccess.WRITE)
			f.store_string(JSON.stringify({"id": tag, "cx": Array(cx), "cz": Array(cz), "lo": lo_a, "hi": hi_a, "bx": Array(ox), "bz": Array(oz), "sx": Array(sx), "sz": Array(sz), "cum": Array(track.cumS)}))
			f.close()
	print("PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures > 0 else 0)
