class_name RacingLineFx
extends Node3D
## Racing-line assist after the F1 games' dynamic line (port of game/racingLineFx.ts, its look too: flat chevrons; the
## user, 2026-12-07, "the same aesthetics that the website game uses"), coloured from what *your* car needs now. Ahead
## of the car the colour comes from the deceleration needed to get from the current speed down to the line's target
## speed there (lime: keep going, yellow: lift / light braking, orange to red: brake now); further away it shows the
## line's own plan. "corners" shows only braking zones and corners; "full" the whole lap.

## The strip's width (m), as the website's: a chevron spans most of a car's track.
const WIDTH := 1.7
const LIFT := 0.03
## Drawn points per racing-line point (those are ~5 m apart: a hairpin's ribbon was a polygon of 15-20 degree facets).
const SUB := 2

var _corners: MeshInstance3D
var _full: MeshInstance3D
var _mat := ShaderMaterial.new()
var _cum: PackedFloat32Array
var _length: float

## specs: the car's (tuned) specs; ground: a GroundQuery; air_density: the session's.
func _init(track: Dictionary, specs: Dictionary, ground: GroundQuery, air_density: float = AiDriver.RHO) -> void:
	name = "racing-line"
	var line := AiDriver.racing_line_for(track)
	# the line as drawn: smooth (display_line); its colours from its own shape, so the noise the bots' line carries
	# no longer paints a corner on a straight
	var shown := display_line(track, line)
	var lx: PackedFloat32Array = shown.x
	var lz: PackedFloat32Array = shown.z
	# a realistic target, not the absolute limit: what a good driver brakes for
	var limits := AiDriver.car_limits(specs, 0.94, air_density)
	var v := AiDriver.speed_profile(shown, limits, 1.0, true)
	var n := v.size()
	var ds: PackedFloat32Array = shown.ds
	var curv: PackedFloat32Array = shown.curvature
	var kind := PackedFloat32Array()
	kind.resize(n)
	for i in n:
		var j := (i + 1) % n
		var acc := (v[j] * v[j] - v[i] * v[i]) / (2.0 * ds[i])
		if acc < -2.5:
			kind[i] = 2.0
		elif acc < 1.5 and absf(curv[i]) > 1.0 / 350.0:
			kind[i] = 1.0
	# a soft blend between the colours instead of hard steps
	var smooth := PackedFloat32Array()
	smooth.resize(n)
	for i in n:
		var s := 0.0
		for k in range(-2, 3):
			s += kind[(i + k + n) % n]
		smooth[i] = maxf(kind[i], s / 5.0)
	_cum = PackedFloat32Array()
	_cum.resize(n)
	for i in range(1, n):
		_cum[i] = _cum[i - 1] + ds[i - 1]
	_length = _cum[n - 1] + ds[n - 1]
	# SUB points per line point along a Catmull-Rom curve through them; the seam wraps with one extra point (s
	# continues past the lap length)
	var m := n * SUB + 1
	var px := PackedFloat32Array()
	var pz := PackedFloat32Array()
	var cy := PackedFloat32Array()
	px.resize(m)
	pz.resize(m)
	cy.resize(m)
	for k in m:
		var i := (k / SUB) % n
		var f := float(k % SUB) / SUB
		var a := (i - 1 + n) % n
		var b := (i + 1) % n
		var c := (i + 2) % n
		px[k] = _catmull(lx[a], lx[i], lx[b], lx[c], f)
		pz[k] = _catmull(lz[a], lz[i], lz[b], lz[c], f)
		cy[k] = lerpf(float(track.centerline[i * 3 + 1]), float(track.centerline[b * 3 + 1]), f)
	# two vertices per point, each on the ground under it (the road's camber and crown across the strip)
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	pos.resize(m * 2)
	uv.resize(m * 2)
	uv2.resize(m * 2)
	for k in m:
		var i := (k / SUB) % n
		var f := float(k % SUB) / SUB
		var b := (i + 1) % n
		var k0 := k - 1 if k > 0 else m - 2
		var k1 := k + 1 if k < m - 1 else 1
		var tx := px[k1] - px[k0]
		var tz := pz[k1] - pz[k0]
		var l := maxf(1e-6, sqrt(tx * tx + tz * tz))
		var sx := (tz / l) * (WIDTH / 2.0)
		var sz := (-tx / l) * (WIDTH / 2.0)
		pos[k * 2] = Vector3(px[k] + sx, _ground_y(ground, px[k] + sx, pz[k] + sz, cy[k]) + LIFT, pz[k] + sz)
		pos[k * 2 + 1] = Vector3(px[k] - sx, _ground_y(ground, px[k] - sx, pz[k] - sz, cy[k]) + LIFT, pz[k] - sz)
		var s := _length if k == m - 1 else _cum[i] + ds[i] * f
		uv[k * 2] = Vector2(0.0, s)
		uv[k * 2 + 1] = Vector2(1.0, s)
		var w := Vector2(lerpf(v[i], v[b], f), lerpf(smooth[i], smooth[b], f))
		uv2[k * 2] = w
		uv2[k * 2 + 1] = w
	_mat.shader = load("res://shaders/racing_line.gdshader")
	_mat.set_shader_parameter("line_length", _length)
	_mat.set_shader_parameter("width", WIDTH)
	# the car's mechanical braking (m/s²); aero adds more at speed, so the colours stay on the safe side
	_mat.set_shader_parameter("brake", limits.muBrake * 9.81)
	_mat.render_priority = 2
	_corners = _mesh(pos, uv, uv2, kind, n, true)
	_full = _mesh(pos, uv, uv2, kind, n, false)
	add_child(_corners)
	add_child(_full)

static func _catmull(p0: float, p1: float, p2: float, p3: float, f: float) -> float:
	return 0.5 * (2.0 * p1 + (p2 - p0) * f + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f * f + (3.0 * p1 - p0 - 3.0 * p2 + p3) * f * f * f)

## The road's height at (x, z): a ray from just above the road (from higher up it could land on a bridge over the
## track); a hit far from the centreline's height cy is a wall or a kerb's top beside the line: cy then.
static func _ground_y(ground: GroundQuery, x: float, z: float, cy: float) -> float:
	var hit := ground.cast(Vector3(x, cy + 2.5, z), Vector3.DOWN, 6.0)
	return hit.pos.y if not hit.is_empty() and absf(hit.pos.y - cy) < MAX_DROP else cy

## The line as drawn, with its distances and curvature (AiDriver.shape): the optimiser's line kept off the drivable
## edges as the bots' is, except where the band narrows for less than NARROW_PTS points, its kinks eased and its noise
## smoothed away (the bots keep their line). The user, 2026-12-22: "weird curves in a straight line", on every circuit.
## Three causes, measured on the 12 layouts (tests/raceline_smooth_test.gd, pictures: tools/godot/raceline_display_plot.py):
## - the optimiser's line moves a few centimetres from one 5 m point to the next: 1-2 degrees of turn, left then right
##   (47-162 zigzags a lap), which down the road from the chase camera is a wobbling ribbon, and its curvature painted
##   corner colours on the straights;
## - the drivable band (lo / hi, measured from the collision) narrows for 1-3 points where a post or a sign stands by
##   the road: the margin pushed the bots' line ~0.5 m sideways there for 15 m (Monza's main straight at 4,420 m);
## - a centreline point a few metres out of place (the Nürburgring GP's 664, Zandvoort's 819, Imola's 279) bent the line
##   by 35-78 degrees in one point (ease_kinks).
static func display_line(track: Dictionary, line: Dictionary) -> Dictionary:
	var lx: PackedFloat32Array
	var lz: PackedFloat32Array
	if line.has("opt"):
		var cl: Array = track.centerline
		var n := cl.size() / 3
		var lo := _open_band(line.lo, 1.0)
		var hi := _open_band(line.hi, -1.0)
		var opt: PackedFloat32Array = line.opt
		lx = PackedFloat32Array()
		lz = PackedFloat32Array()
		lx.resize(n)
		lz.resize(n)
		for i in n:
			var a := ((i - 1 + n) % n) * 3
			var b := ((i + 1) % n) * 3
			var tx: float = cl[b] - cl[a]
			var tz: float = cl[b + 2] - cl[a + 2]
			var l := maxf(Vector2(tx, tz).length(), 1e-6)
			# the bots' margin (AiDriver.line_from_file); the optimum itself is always on the band
			var m := minf(AiDriver.LINE_MARGIN, maxf(0.0, (hi[i] - lo[i]) * 0.25))
			var o := clampf(opt[i], lo[i] + m, hi[i] - m)
			lx[i] = float(cl[i * 3]) + tz / l * o
			lz[i] = float(cl[i * 3 + 2]) - tx / l * o
	else:
		lx = (line.x as PackedFloat32Array).duplicate()
		lz = (line.z as PackedFloat32Array).duplicate()
	ease_kinks(lx, lz)
	var px := lx.duplicate()
	var pz := lz.duplicate()
	smooth_loop(lx, lz, SMOOTH)
	if line.has("opt"):
		_keep_on_band(track, line.lo, line.hi, px, pz, lx, lz)
	return AiDriver.shape(lx, lz, line.offset)

## Where smoothing cut a sharp corner off the drivable band (lo / hi: where the car's centre may go; Suzuka's chicane,
## 0.7 m past its inside edge), the points off it are held on its edge (BAND_W times the weight) and the line is
## smoothed again from the unsmoothed points p (at most BAND_PASSES times). The band is wrong round a centreline point
## out of place: those points are left as they are.
const BAND_W := 60.0
const BAND_PASSES := 3

static func _keep_on_band(track: Dictionary, lo: PackedFloat32Array, hi: PackedFloat32Array, px: PackedFloat32Array, pz: PackedFloat32Array, lx: PackedFloat32Array, lz: PackedFloat32Array) -> void:
	var cl: Array = track.centerline
	var n := px.size()
	var w := PackedFloat32Array()
	w.resize(n)
	w.fill(1.0)
	var tx := px.duplicate()
	var tz := pz.duplicate()
	var lim := deg_to_rad(MAX_TURN_DEG)
	for pass_i in BAND_PASSES:
		var moved := false
		for i in n:
			var a := ((i - 1 + n) % n) * 3
			var b := ((i + 1) % n) * 3
			var c := i * 3
			var d1 := Vector2(float(cl[c]) - float(cl[a]), float(cl[c + 2]) - float(cl[a + 2]))
			var d2 := Vector2(float(cl[b]) - float(cl[c]), float(cl[b + 2]) - float(cl[c + 2]))
			if absf(d1.angle_to(d2)) > lim:
				continue
			var t := (d1 + d2).normalized()
			var nrm := Vector2(t.y, -t.x)
			var off := (Vector2(lx[i], lz[i]) - Vector2(float(cl[c]), float(cl[c + 2]))).dot(nrm)
			var want := clampf(off, lo[i], hi[i])
			if absf(want - off) > 0.01:
				tx[i] = lx[i] + nrm.x * (want - off)
				tz[i] = lz[i] + nrm.y * (want - off)
				w[i] = BAND_W
				moved = true
		if not moved:
			return
		for i in n:
			lx[i] = tx[i]
			lz[i] = tz[i]
		smooth_loop(lx, lz, SMOOTH, w)

## Narrowings of the band shorter than this many points (5 m apart) are not kept off for the drawn line.
const NARROW_PTS := 8

## One edge of the band (lo: inward 1, the band's right edge; hi: inward -1) with its narrowings shorter than
## NARROW_PTS removed: a morphological opening (the outermost value round each point, then the innermost of those).
static func _open_band(edge: PackedFloat32Array, inward: float) -> PackedFloat32Array:
	var n := edge.size()
	var r := NARROW_PTS / 2
	var outer := PackedFloat32Array()
	var out := PackedFloat32Array()
	outer.resize(n)
	out.resize(n)
	for i in n:
		var v := edge[i] * inward
		for k in range(-r, r + 1):
			v = minf(v, edge[(i + k + n) % n] * inward)
		outer[i] = v
	for i in n:
		var v := outer[i]
		for k in range(-r, r + 1):
			v = maxf(v, outer[(i + k + n) % n])
		out[i] = v * inward
	return out

## How smooth the drawn line is: the weight of its curvature's changes against its distance from the bots' line (a
## Whittaker smoother of third differences, per point). Corners of constant radius keep their shape; a wiggle of 2-4
## points (10-20 m) is cut 30-500 times, one of 100 m by 1 %. 8: the drawn line stays within ~0.4 m of the bots' (99 %
## of points) and its turning on the straights is a sixth of the bots' line's.
const SMOOTH := 8.0
## Points copied past each end of the lap for the smoother (the loop is solved as an open chain): its reach at SMOOTH
## is under 20 points; at 40 the seam is the same as anywhere else to 1e-5 m.
const SMOOTH_PAD := 40

## Smooths the closed line (x, z) in place: minimises Σ w |q - p|² + lam |third difference of q|² over the loop (w: a
## weight per point, empty for all 1), a banded linear system solved by Cholesky (half-bandwidth 3) on the lap with
## SMOOTH_PAD points copied past its ends.
static func smooth_loop(x: PackedFloat32Array, z: PackedFloat32Array, lam: float, w: PackedFloat32Array = PackedFloat32Array()) -> void:
	var n := x.size()
	if n < 8:
		return
	var pad := mini(SMOOTH_PAD, n)
	var m := n + 2 * pad
	var weighted := w.size() == n
	# A = W + lam DᵀD, D the open chain's third differences; band storage: a[i * 4 + d] = A[i][i - d]
	var a := PackedFloat64Array()
	a.resize(m * 4)
	for i in m:
		a[i * 4] = w[(i - pad + n) % n] if weighted else 1.0
	var c := PackedFloat64Array([-1.0, 3.0, -3.0, 1.0])
	for r in m - 3:
		for p in 4:
			for q in p + 1:
				a[(r + p) * 4 + p - q] += lam * c[p] * c[q]
	# Cholesky A = L Lᵀ in place (L in the same band)
	for i in m:
		for d in range(mini(i, 3), -1, -1):
			var j := i - d
			var s := a[i * 4 + d]
			for k in range(1, 4 - d):
				if j - k < 0:
					break
				s -= a[i * 4 + d + k] * a[j * 4 + k]
			a[i * 4 + d] = sqrt(s) if d == 0 else s / a[j * 4]
	var y := PackedFloat64Array()
	y.resize(m)
	for arr: PackedFloat32Array in [x, z]:
		# L y = b (b: the lap with its ends copied on), then Lᵀ q = y, kept in y
		for i in m:
			var src := (i - pad + n) % n
			var s := float(arr[src]) * (w[src] if weighted else 1.0)
			for d in range(1, mini(i, 3) + 1):
				s -= a[i * 4 + d] * y[i - d]
			y[i] = s / a[i * 4]
		for i in range(m - 1, -1, -1):
			var s := y[i]
			for d in range(1, mini(m - 1 - i, 3) + 1):
				s -= a[(i + d) * 4 + d] * y[i + d]
			y[i] = s / a[i * 4]
		for i in n:
			arr[i] = y[i + pad]

## The drawn line's sharpest turn from one point to the next (degrees; ~5 m apart: a tight hairpin is ~20). Racing
## lines have kinks of 54-83 degrees (the Nürburgring GP's 70 at its point 664, Shanghai's 83: single centreline points
## a few metres out of place): the ribbon drew them as the user's "weird corners or super 90 degrees corners". Points past it and their neighbours are eased towards
## their neighbours' middle until none are left (at most EASE_PASSES).
const MAX_TURN_DEG := 22.0
const EASE_PASSES := 60
## Metres a ground hit may sit from the centreline's height.
const MAX_DROP := 1.5

static func ease_kinks(lx: PackedFloat32Array, lz: PackedFloat32Array) -> void:
	var n := lx.size()
	var lim := deg_to_rad(MAX_TURN_DEG)
	for pass_i in EASE_PASSES:
		var bad: Array[int] = []
		for i in n:
			var a := (i - 1 + n) % n
			var b := (i + 1) % n
			var d1 := Vector2(lx[i] - lx[a], lz[i] - lz[a])
			var d2 := Vector2(lx[b] - lx[i], lz[b] - lz[i])
			if d1.length_squared() > 1e-8 and d2.length_squared() > 1e-8 and absf(d1.angle_to(d2)) > lim:
				bad.append(i)
		if bad.is_empty():
			return
		for i in bad:
			for k in range(-2, 3):
				var j := (i + k + n) % n
				var a2 := (j - 1 + n) % n
				var b2 := (j + 1) % n
				lx[j] = lerpf(lx[j], (lx[a2] + lx[b2]) * 0.5, 0.5)
				lz[j] = lerpf(lz[j], (lz[a2] + lz[b2]) * 0.5, 0.5)

func _mesh(pos: PackedVector3Array, uv: PackedVector2Array, uv2: PackedVector2Array, kind: PackedFloat32Array, n: int, only_corners: bool) -> MeshInstance3D:
	var idx := PackedInt32Array()
	for k in n * SUB:
		var i := k / SUB
		var j := k + 1
		# corners mode: braking zones and corners, plus a short green lead-in so the brake point is readable
		if only_corners and kind[i] == 0.0 and kind[(i + 1) % n] == 0.0 and kind[(i + 2) % n] == 0.0 and kind[(i + 3) % n] == 0.0 and kind[(i + 4) % n] == 0.0:
			continue
		idx.append_array([k * 2, j * 2, k * 2 + 1, k * 2 + 1, j * 2, j * 2 + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	if idx.size() >= 3:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.custom_aabb = AABB(Vector3(-20000, -2000, -20000), Vector3(40000, 4000, 40000))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = 2
	return mi

func set_mode(mode: String) -> void:
	_corners.visible = mode == "corners"
	_full.visible = mode == "full"

## Every frame: the car's centreline index and speed (m/s), for the dynamic colours.
func update_line(index: int, speed_ms: float) -> void:
	if not visible:
		return
	_mat.set_shader_parameter("car_s", _cum[clampi(index, 0, _cum.size() - 1)])
	_mat.set_shader_parameter("speed", speed_ms)
