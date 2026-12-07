class_name HudDial
extends Control
## The driver's dial (port of the web game's ui/dial.ts, 2026-11-13): a ring of revs round a dark face with the gear
## big in the middle and the speed under it, the headlights, assist and engine lamps beside the gear, the throttle
## (green, up the left) and the brake (red, up the right) as arcs inside the ring, and across its foot the fuel and the
## tread left as bars (the web's since its Le Mans Ultimate pass; here from 2026-12-08). The face is see-through, as the
## web's: the road shows through it. The ring turns amber, then blue towards the limiter (the shift lights of a real
## wheel). Redraws only when a shown value changes.

const SIZE := 210.0
## The ring covers 270 degrees from the bottom left, over the top, to the bottom right.
const SWEEP := 0.75
const RING_R := 92.0 * SIZE / 200.0
const RING_W := 8.0 * SIZE / 200.0
const WHITE := Color(1, 1, 1)
const AMBER := Color("ffb020")
const BLUE := Color("2f9bff")
const LAMP_OFF := Color(1, 1, 1, 0.28)
## The pedal arcs: radius and width (the web's 80 and 6.5 of 200), and the share of the ring's sweep they cover.
const INNER_R := 80.0 * SIZE / 200.0
const INNER_W := 6.5 * SIZE / 200.0
const INNER_SWEEP := 0.35
const THROTTLE_COLOUR := Color("30d158")
const BRAKE_COLOUR := Color("ff3b5c")
## The bars hang below the dial (the web's margin of 44 px under it), starting 10 px over its foot, 4 % in from each
## side; a row is 24 px high, 4 px apart.
const FOOT := 44.0
const BAR_ROW_H := 24.0
const BAR_TAG_W := 64.0
const FUEL_COLOUR := Color("e3405a")
const TREAD_COLOUR := Color("2f7de1")
## The tread bar pulses under this much tread left, as the web's.
const TREAD_LOW := 0.25

var speed := 0.0
var unit := "KM/H"
var gear := 0
var manual := false
var rpm := 0.0
var redline := 7000.0
var limiter := 7500.0
var abs_on := false
var tc_on := false
var headlights := false
var engine := 0.0
## Fuel: {frac, litres, laps}, or {} without the fuel rule.
var fuel := {}
var fuel_low := false
## Pedals (0..1) and the tread left on the most worn tyre (0..1).
var throttle := 0.0
var brake := 0.0
var tyre_life := 1.0
## The revs ring (the HUD setting "rev lights").
var show_ring := true
var _key := ""
var _blink := 0.0

func _init() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE + FOOT)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func update_dial(s: Dictionary) -> void:
	speed = s.speed
	unit = s.unit
	gear = s.gear
	manual = s.manual
	rpm = s.rpm
	redline = s.redline
	limiter = s.limiter
	abs_on = s.abs
	tc_on = s.tc
	headlights = s.headlights
	engine = s.engine
	fuel = s.fuel
	fuel_low = s.fuelLow
	throttle = s.get("throttle", 0.0)
	brake = s.get("brake", 0.0)
	tyre_life = s.get("tyreLife", 1.0)
	var pct := roundf(clampf(rpm / maxf(1.0, limiter), 0.0, 1.0) * 200.0) / 2.0
	var key := "%d|%s|%d|%s|%.1f|%s%s%s%d|%s|%s|%s|%d|%d|%d" % [roundi(absf(speed)), unit, gear, manual, pct, headlights, tc_on, abs_on, roundi(engine * 10.0), str(fuel.get("litres", -1.0)).left(5), fuel_low, show_ring,
		roundi(throttle * 50.0), roundi(brake * 50.0), roundi(tyre_life * 1000.0)]
	if key != _key:
		_key = key
		queue_redraw()

func _process(dt: float) -> void:
	# the low-fuel and worn-tyre bars pulse
	if (fuel_low and not fuel.is_empty()) or tyre_life < TREAD_LOW:
		_blink += dt
		queue_redraw()

## The part of the ring between two percentages of its arc.
func _arc(from_pct: float, to_pct: float, col: Color, width: float = RING_W) -> void:
	if to_pct <= from_pct:
		return
	var c := Vector2(SIZE, SIZE) * 0.5
	# 0 % at the bottom left (135 degrees round from the right, clockwise on screen), 100 % at the bottom right
	var a0 := deg_to_rad(135.0) + TAU * SWEEP * from_pct / 100.0
	var a1 := deg_to_rad(135.0) + TAU * SWEEP * to_pct / 100.0
	draw_arc(c, RING_R, a0, a1, maxi(4, int((to_pct - from_pct) * 0.9)), col, width, true)

func _text(s: String, centre: Vector2, size_px: int, weight: int, col: Color) -> void:
	var f := UIKit.font(true, weight)
	var sz := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px)
	draw_string(f, Vector2(centre.x - sz.x / 2.0, centre.y + f.get_ascent(size_px) * 0.5 - f.get_descent(size_px) * 0.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, col)

func _draw() -> void:
	var c := Vector2(SIZE, SIZE) * 0.5
	# the face: see-through, lighter towards the top (the web's radial from 50 % / 35 %, to 74 %)
	var face_r := SIZE * 0.5 - 19.0
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var hi := c + Vector2(0, -face_r * 0.3)
	var inner := Color(24 / 255.0, 28 / 255.0, 36 / 255.0, 0.42)
	var outer := Color(6 / 255.0, 8 / 255.0, 12 / 255.0, 0.5)
	var n := 64
	for i in n:
		var a := TAU * i / n
		var p := c + Vector2(cos(a), sin(a)) * face_r
		pts.append(p)
		# (the CSS gradient ends at 74 % of the farthest corner of the face's box: 1.21 radii from the highlight)
		var t := clampf(p.distance_to(hi) / (face_r * 1.21), 0.0, 1.0)
		cols.append(inner.lerp(outer, t))
	# a fan round the highlight: the polygon's colours blend from the edge points, the highlight's in the middle
	for i in n:
		var tri := PackedVector2Array([hi, pts[i], pts[(i + 1) % n]])
		var tc := PackedColorArray([inner, cols[i], cols[(i + 1) % n]])
		draw_polygon(tri, tc)
	draw_arc(c, face_r, 0.0, TAU, 64, Color(1, 1, 1, 0.07), 1.0, true)
	# the ring: its track, the shift zones, then the revs (white to the zone, amber in it, blue at the cut)
	if show_ring:
		var lim := maxf(1.0, limiter)
		var red := minf(100.0, redline / lim * 100.0)
		var a := red * 0.86
		var b := red * 0.97
		var pct := clampf(rpm / lim * 100.0, 0.0, 100.0)
		_arc(0.0, 100.0, Color(1, 1, 1, 0.13))
		_arc(a, b, Color(1, 176 / 255.0, 32 / 255.0, 0.5))
		_arc(b, 100.0, Color(47 / 255.0, 155 / 255.0, 1.0, 0.55))
		_arc(0.0, minf(pct, a), WHITE)
		_arc(a, maxf(a, minf(pct, b)), AMBER)
		if pct > b:
			_arc(b, pct, Color(BLUE, 0.35), RING_W * 2.2)
			_arc(b, pct, BLUE)
	# the pedals inside the ring: the throttle up the left from the bottom, the brake up the right
	_pedal(1.0, Color(1, 1, 1, 0.1), false, false)
	_pedal(1.0, Color(1, 1, 1, 0.1), true, false)
	_pedal(throttle, THROTTLE_COLOUR, false, true)
	_pedal(brake, BRAKE_COLOUR, true, true)
	# the gear, the speed and its unit (the column sits a little above the middle)
	var gs := "R" if gear < 0 else ("N" if gear == 0 else str(gear))
	_text(gs, c + Vector2(0, -22), 74, 800, Color(1, 1, 1, 0.55) if gear == 0 else WHITE)
	if manual:
		_text("M", c + Vector2(30, -38), 12, 700, UIKit.MUTED)
	_text(str(roundi(absf(speed))), c + Vector2(0, 26), 34, 700, WHITE)
	_text(unit, c + Vector2(0, 50), 12, 500, UIKit.MUTED)
	# the lamps left of the gear: headlights, TC, ABS, engine
	var lx := SIZE * 0.25
	var y := SIZE * 0.3
	_headlight_icon(Vector2(lx, y), Color("4db2ff") if headlights else LAMP_OFF)
	_boxed("TC", Vector2(lx, y + 27.0), Color("ffd60a") if tc_on else LAMP_OFF)
	_boxed("ABS", Vector2(lx, y + 48.0), Color("ffd60a") if abs_on else LAMP_OFF)
	_engine_icon(Vector2(lx, y + 72.0), Color("ff453a") if engine > 0.7 else (AMBER if engine > 0.25 else LAMP_OFF))
	# the bars across the foot: the fuel (with the fuel rule), then the tread left
	var by := SIZE - 10.0
	if not fuel.is_empty():
		_bar(by, float(fuel.frac), FUEL_COLOUR, "", I18n.t("{l} L ({laps} laps)", {"l": "%.1f" % float(fuel.litres), "laps": "%.1f" % float(fuel.laps)}), fuel_low)
		by += BAR_ROW_H + 4.0
	_bar(by, tyre_life, TREAD_COLOUR, "TYR", I18n.t("{n}% tread", {"n": "%.1f" % (tyre_life * 100.0)}), tyre_life < TREAD_LOW)

## One of the bars under the dial: its tag filled to the share left (the fuel's pump or the TYR tag on it), the value
## at the right; pulsing red when low.
func _bar(y: float, frac: float, col: Color, tag: String, value: String, low: bool) -> void:
	var r := Rect2(SIZE * 0.04, y, SIZE * 0.92, BAR_ROW_H)
	draw_style_box(UIKit.box(Color(6 / 255.0, 9 / 255.0, 16 / 255.0, 0.4), Color(1, 1, 1, 0.07), 1, 3), r)
	if low:
		var k := 0.5 + 0.5 * sin(_blink * PI / 0.8)
		draw_rect(r.grow(1.0), Color(1, 69 / 255.0, 58 / 255.0, k), false, 2.0)
	var t := Rect2(r.position + Vector2(3, 3), Vector2(BAR_TAG_W, BAR_ROW_H - 6.0))
	draw_rect(t, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(t.position, Vector2(t.size.x * clampf(frac, 0.0, 1.0), t.size.y)), col)
	if tag != "":
		_text(tag, t.get_center(), 12, 700, WHITE)
	else:
		_pump_icon(t.get_center(), WHITE)
	var f := UIKit.font(true, 700)
	var w := f.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var at := Vector2(r.end.x - 8.0 - w, r.get_center().y + f.get_ascent(14) * 0.5 - f.get_descent(14) * 0.5)
	draw_string(f, at + Vector2(0, 1), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0, 0, 0, 0.55))
	draw_string(f, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, WHITE)

## A pedal's arc inside the ring: INNER_SWEEP of the ring's sweep from the bottom up its side, filled to f.
func _pedal(f: float, col: Color, right: bool, glow: bool) -> void:
	f = clampf(f, 0.0, 1.0)
	if f <= 0.005:
		return
	var c := Vector2(SIZE, SIZE) * 0.5
	var span := TAU * SWEEP * INNER_SWEEP * f
	# the left from the bottom left (135 degrees) clockwise, the right from the bottom right (45 degrees) back
	var a0 := deg_to_rad(135.0) if not right else deg_to_rad(45.0)
	var a1 := a0 + span if not right else a0 - span
	var seg := maxi(4, int(f * 24.0))
	if glow:
		draw_arc(c, INNER_R, a0, a1, seg, Color(col, 0.3), INNER_W + 4.0, true)
	draw_arc(c, INNER_R, a0, a1, seg, col, INNER_W, true)

## The fuel pump (the web's 24-unit icon, 14 px).
func _pump_icon(centre: Vector2, col: Color) -> void:
	var k := 14.0 / 24.0
	var o := centre - Vector2(12, 12) * k
	var w := 2.0 * k
	var body := PackedVector2Array([Vector2(5, 20), Vector2(5, 4), Vector2(7, 3), Vector2(13, 3), Vector2(15, 4), Vector2(15, 20)])
	for i in body.size():
		body[i] = o + body[i] * k
	draw_polyline(body, col, w, true)
	draw_line(o + Vector2(4, 20) * k, o + Vector2(16, 20) * k, col, w, true)
	draw_rect(Rect2(o + Vector2(7, 7) * k, Vector2(6, 4) * k), col, false, w)
	var hose := PackedVector2Array([Vector2(15, 9), Vector2(17, 9), Vector2(19, 11), Vector2(19, 16), Vector2(20.5, 17.5), Vector2(22, 16), Vector2(22, 8), Vector2(19, 5)])
	for i in hose.size():
		hose[i] = o + hose[i] * k
	draw_polyline(hose, col, w, true)

func _boxed(s: String, centre: Vector2, col: Color) -> void:
	var f := UIKit.font(true, 800)
	var sz := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9)
	var r := Rect2(centre - Vector2(sz.x / 2.0 + 3.0, 8.0), Vector2(sz.x + 6.0, 16.0))
	draw_rect(r, col, false, 1.0)
	_text(s, centre, 9, 800, col)

func _headlight_icon(centre: Vector2, col: Color) -> void:
	# a lamp's dome and three beams (the web dial's icon, 22 px)
	var o := centre - Vector2(11, 11)
	var dome := PackedVector2Array()
	for i in 13:
		var a := -PI * 0.5 + PI * i / 12.0
		dome.append(o + Vector2(11.0 - cos(a) * 8.0, 12.0 + sin(a) * 7.0))
	dome.append(dome[0])
	draw_polyline(dome, col, 1.6, true)
	for k: int in [-1, 0, 1]:
		draw_line(o + Vector2(15.5, 12.0 + k * 5.0), o + Vector2(21.0, 12.0 + k * 6.5), col, 1.6, true)

func _engine_icon(centre: Vector2, col: Color) -> void:
	var o := centre - Vector2(11, 11)
	var p := PackedVector2Array([Vector2(3, 10), Vector2(6, 10), Vector2(7, 8), Vector2(10, 8), Vector2(10, 6), Vector2(14, 6), Vector2(14, 8), Vector2(16, 8), Vector2(18, 10), Vector2(21, 10), Vector2(21, 16), Vector2(18, 16), Vector2(16, 18), Vector2(9, 18), Vector2(7, 16), Vector2(3, 16), Vector2(3, 10)])
	for i in p.size():
		p[i] = o + p[i]
	draw_polyline(p, col, 1.6, true)
