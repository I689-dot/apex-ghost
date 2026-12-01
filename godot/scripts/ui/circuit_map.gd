class_name CircuitMap
extends Control
## The circuit map as iRacing draws it (port of ui/circuitMap.ts): the whole layout (north-up, not turning with you), a
## dark track with white edges, the start/finish line, the corners numbered, every car a numbered dot, yours on yellow.
## On a phone (set_phone; the user, 2026-12-01: "improve the map details and triangles": drawn at a third of its size
## the lines were a few pixels and the dots one white blob at the start) a wider ribbon, larger corner numbers, and each
## car an arrow pointing where it is going, yours larger and gold, no numbers.
## The track is built once; the cars are redrawn ~10 times a second. cars: [{x, z, fx, fz, label, me, lap, inPit}].

const W := 520.0
const H := 400.0

var _cars: Array = []
## The cars' dots and numbers, larger on a phone (its map is drawn small: Hud's touch layout).
var dot_scale := 1.0
var _k := 1.0
var _ox := 0.0
var _oz := 0.0
var _edge := Line2D.new()
var _road := Line2D.new()
var _corner_labels: Array = [] # [label position, its number, the corner on the track]
var _start: Array = [] # [Vector2, Vector2]
var _phone := false
## The phone's widths (units before the map's scale: it is drawn at about a third) and corner numbers' size.
const PHONE_EDGE_W := 26.0
const PHONE_ROAD_W := 17.0
const PHONE_CORNER_FS := 30
## A phone's car arrow: its half length for another car and for yours (units).
const ARROW := 14.0
const ARROW_ME := 20.0
## the arrow's outline (scratch: no allocation per draw)
var _tri := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _tri_o := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])

func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for l: Line2D in [_edge, _road]:
		# under what _draw draws (the cars, the corners, the line): a child draws after its parent, and the track's
		# lines covered the dots, yours too (the user, 2026-11-24: "the yellow dot showing your position is behind the
		# map")
		l.show_behind_parent = true
		l.joint_mode = Line2D.LINE_JOINT_ROUND
		l.begin_cap_mode = Line2D.LINE_CAP_ROUND
		l.end_cap_mode = Line2D.LINE_CAP_ROUND
		l.antialiased = true
		add_child(l)
	_edge.default_color = Color(1, 1, 1, 0.95)
	_edge.width = 15.0
	_road.default_color = Color("121418")
	_road.width = 10.0

## The corners of a circuit, numbered along the lap: stretches of the lap line turning tighter than ~260 m radius,
## split where the turn changes hand (chicanes are two), one number each at its tightest point. With the circuit's
## official count, the gentlest extra ones are left out. Returns [{x, z, out: [x, z], s}].
static func find_corners(td: Dictionary, expected: Variant = null) -> Array:
	var cl: Array = td.centerline
	var n := cl.size() / 3
	var heading := PackedFloat64Array()
	heading.resize(n)
	for i in n:
		var j := (i + 1) % n
		heading[i] = atan2(cl[j * 3] - cl[i * 3], cl[j * 3 + 2] - cl[i * 3 + 2])
	var step: float = td.length / n
	var win := maxi(1, roundi(15.0 / step))
	var kappa := PackedFloat64Array()
	kappa.resize(n)
	for i in n:
		var d := heading[(i + win) % n] - heading[(i - win + n) % n]
		while d > PI:
			d -= 2.0 * PI
		while d < -PI:
			d += 2.0 * PI
		kappa[i] = d / (2.0 * win * step)
	var thresh := 1.0 / 260.0
	var regions: Array = []
	var cur: Variant = null
	var gap_max := roundi(25.0 / step)
	var gap := 0
	for i in n:
		var k := kappa[i]
		var sign_k := signf(k)
		if absf(k) > thresh:
			if cur != null and sign_k == cur.sign:
				cur.to = i
				gap = 0
			else:
				cur = {"from": i, "to": i, "sign": sign_k, "peak": i, "turn": 0.0}
				regions.append(cur)
				gap = 0
			if absf(k) > absf(kappa[cur.peak]):
				cur.peak = i
			cur.turn += absf(k) * step
		elif cur != null:
			gap += 1
			if gap > gap_max:
				cur = null
	var corners: Array = regions.filter(func(r: Dictionary) -> bool: return (r.to - r.from) * step > 12.0 and r.turn > 0.25)
	if expected != null and corners.size() > int(expected):
		var sorted := corners.duplicate()
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.turn > b.turn)
		var keep := sorted.slice(0, int(expected))
		corners = corners.filter(func(c: Dictionary) -> bool: return keep.has(c))
	var out: Array = []
	for c: Dictionary in corners:
		var i2: int = c.peak
		var j2 := (i2 + 1) % n
		var tx: float = cl[j2 * 3] - cl[i2 * 3]
		var tz: float = cl[j2 * 3 + 2] - cl[i2 * 3 + 2]
		var tl := Vector2(tx, tz).length()
		if tl == 0.0:
			tl = 1.0
		# outside of the corner: away from its centre
		var sd := -1.0 if c.sign > 0.0 else 1.0
		out.append({"x": cl[i2 * 3], "z": cl[i2 * 3 + 2], "out": [(tz / tl) * sd, (-tx / tl) * sd], "s": td.cumS[i2]})
	return out

func set_track(td: Dictionary, turns: Variant = null) -> void:
	var pad := 30.0
	var cl: Array = td.centerline
	var x0 := INF
	var x1 := -INF
	var z0 := INF
	var z1 := -INF
	for i in range(0, cl.size(), 3):
		x0 = minf(x0, cl[i])
		x1 = maxf(x1, cl[i])
		z0 = minf(z0, cl[i + 2])
		z1 = maxf(z1, cl[i + 2])
	_k = minf((W - pad * 2.0) / maxf(x1 - x0, 1.0), (H - pad * 2.0) / maxf(z1 - z0, 1.0))
	_ox = (W - (x1 - x0) * _k) / 2.0 - x0 * _k
	_oz = (H - (z1 - z0) * _k) / 2.0 - z0 * _k
	var pts := PackedVector2Array()
	for i in range(0, cl.size(), 3):
		pts.append(_px(cl[i], cl[i + 2]))
	pts.append(pts[0])
	_edge.points = pts
	_road.points = pts
	# the start/finish line, across the track
	var s := _px(cl[0], cl[2])
	var nx := _px(cl[3], cl[5])
	var a := atan2(nx.y - s.y, nx.x - s.x) + PI / 2.0
	_start = [s - Vector2(cos(a), sin(a)) * 13.0, s + Vector2(cos(a), sin(a)) * 13.0]
	_corner_labels.clear()
	var corners := find_corners(td, turns)
	for i in corners.size():
		var c: Dictionary = corners[i]
		var p := _px(c.x, c.z)
		_corner_labels.append([p + Vector2(c.out[0], c.out[1]) * 22.0, str(i + 1), p])
	_cars = []
	queue_redraw()

## The phone's style (see the header); the corner numbers move out with the wider ribbon.
func set_phone(on: bool) -> void:
	if on == _phone:
		return
	_phone = on
	_edge.width = PHONE_EDGE_W if on else 15.0
	_road.width = PHONE_ROAD_W if on else 10.0
	queue_redraw()

func _px(x: float, z: float) -> Vector2:
	return Vector2(_ox + x * _k, _oz + z * _k)

func draw_cars(cars: Array) -> void:
	_cars = cars
	queue_redraw()

func _draw() -> void:
	draw_line(_start[0] if not _start.is_empty() else Vector2.ZERO, _start[1] if not _start.is_empty() else Vector2.ZERO, Color.WHITE, 4.0)
	var f := UIKit.font(true, 700)
	var cfs := PHONE_CORNER_FS if _phone else 19
	# (the numbers further out from a phone's wider ribbon)
	var push := 1.45 if _phone else 1.0
	for c: Array in _corner_labels:
		var pos: Vector2 = c[0]
		if _phone:
			var at: Vector2 = c[2]
			pos = at + (pos - at) * push
		var sz := f.get_string_size(c[1], HORIZONTAL_ALIGNMENT_CENTER, -1, cfs)
		# a dark outline, then the number
		for o: Vector2 in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
			draw_string(f, pos + o + Vector2(-sz.x / 2.0, sz.y * 0.3), c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, cfs, Color(0, 0, 0, 0.75))
		draw_string(f, pos + Vector2(-sz.x / 2.0, sz.y * 0.3), c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, cfs, Color.WHITE)
	# you last, on top
	var sorted := _cars.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.me) < int(b.me))
	for c: Dictionary in sorted:
		var p := _px(c.x, c.z)
		var fill := Color("ffd60a") if c.me else (Color("8b9099") if c.inPit else (Color("ff5a52") if c.lap == "ahead" else (Color("4aa3ff") if c.lap == "behind" else Color("f2f2f2"))))
		var d := Vector2(float(c.get("fx", 0.0)), float(c.get("fz", 0.0)))
		if _phone and d.length_squared() > 1e-6:
			_arrow(p, d.normalized(), ARROW_ME if c.me else ARROW, fill)
			continue
		var r := (15.0 if c.me else 11.0) * dot_scale
		draw_circle(p, r + 2.0 * dot_scale, Color("111111"))
		draw_circle(p, r, fill)
		var fs := int((17 if c.me else 13) * dot_scale)
		var sz := f.get_string_size(c.label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string(f, p + Vector2(-sz.x / 2.0, sz.y * 0.3), c.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("111111"))

## A car on a phone's map: an arrow (a notched triangle) from p along d, h its half length, a dark outline round it.
func _arrow(p: Vector2, d: Vector2, h: float, fill: Color) -> void:
	var n := Vector2(-d.y, d.x)
	_tri[0] = p + d * h
	_tri[1] = p - d * h * 0.75 + n * h * 0.8
	_tri[2] = p - d * h * 0.3
	_tri[3] = p - d * h * 0.75 - n * h * 0.8
	var o := h * 0.28
	_tri_o[0] = _tri[0] + d * o
	_tri_o[1] = _tri[1] + (n - d) * o
	_tri_o[2] = _tri[2] - d * o
	_tri_o[3] = _tri[3] - (n + d) * o
	draw_colored_polygon(_tri_o, Color(0.05, 0.05, 0.06, 0.95))
	draw_colored_polygon(_tri, fill)
