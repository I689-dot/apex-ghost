class_name TyreWidget
extends Control
## The tyre panel beside the dial, as the web game's (ui/tyreWidget.ts, Le Mans Ultimate's): the car's four tyres from
## above, each in the colour of its temperature against the compound's window (blue cold, green in the window, red hot)
## with the tread used as a darker band inside it and its temperature beside it; each brake an arrow inside its tyre in
## the colour of the disc's heat; the front and rear wings and the frame in the colour of their damage; and under them
## the engine's water and oil temperatures. Replaced the larger status instrument at the bottom left (2026-12-08, the
## user: "change the HUD for the same one the website has"). Redraws only when a shown value changes.

const TYRE_COLOURS := {"cold": Color("3a86ff"), "warm": Color("5ec8ff"), "ok": Color("30d158"), "hot": Color("ff453a")}
## The web panel: 132 px wide, padding 8 / 10 / 10, the drawing 100 x 104 units across the inner width.
const W := 132.0
const PAD_X := 10.0
const PAD_TOP := 8.0
const PAD_BOTTOM := 10.0
const UNIT := (W - 2.0 * PAD_X) / 100.0
const SVG_H := 104.0 * UNIT
const ROW_H := 22.0
const GAP := 4.0
## Water and oil readouts turn red above these (°C), as the web's.
const WATER_HOT_C := 102.0
const OIL_HOT_C := 118.0
## FL, FR, RL, RR: each tyre's top-left corner (units, 16 x 28), and where its temperature is written.
const TYRE_POS: Array[Vector2] = [Vector2(22, 16), Vector2(62, 16), Vector2(22, 62), Vector2(62, 62)]
const TEMP_X: Array[float] = [18.0, 82.0, 18.0, 82.0]
const SHADOW := Color(0, 0, 0, 0.55)
## A brake disc's colour by its heat band: cold, working, hot, fading (< 150, < 650, < 850 °C, over).
const BRAKE_COLOURS: Array[Color] = [Color("cfe3ff"), Color(1, 1, 1), Color("ffd60a"), Color("ff453a")]
## The oil can's outline (the web icon's 24 units).
const OIL_CAN: Array[Vector2] = [Vector2(3, 11), Vector2(7, 11), Vector2(9, 9), Vector2(16, 9), Vector2(21, 12), Vector2(15, 17),
	Vector2(7, 17), Vector2(6, 15), Vector2(3, 15), Vector2(3, 11)]

var _compound := "medium"
var _temps := PackedInt32Array([0, 0, 0, 0])
## Tread used, in 50ths (the web's step).
var _wear := PackedInt32Array([0, 0, 0, 0])
## The brake discs' heat bands (0 cold, 1 working, 2 hot, 3 fading).
var _brakes := PackedInt32Array([0, 0, 0, 0])
## Front, rear, frame (the sides and the engine), in tenths.
var _parts := PackedInt32Array([0, 0, 0])
## Water and oil, in tenths of a degree (0: not known).
var _water := 0
var _oil := 0

func _init() -> void:
	custom_minimum_size = Vector2(W, PAD_TOP + SVG_H + 2.0 * (GAP + ROW_H) + PAD_BOTTOM)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Around the compound's own window (not fixed numbers: wets at their best showed blue).
static func tyre_colour(t: float, optimum_c: float) -> Color:
	if t < optimum_c - 20.0:
		return TYRE_COLOURS.cold
	if t < optimum_c - 8.0:
		return TYRE_COLOURS.warm
	if t <= optimum_c + 18.0:
		return TYRE_COLOURS.ok
	return TYRE_COLOURS.hot

## A part's damage (tenths) as the dash shows it: white when whole, then yellow, orange, red.
static func part_colour(tenths: int, frame: bool) -> Color:
	if tenths < 1:
		return Color(1, 1, 1, 0.55 if frame else 0.8)
	if tenths < 3:
		return Color("ffd60a")
	if tenths < 6:
		return Color("ff9f0a")
	return Color("ff453a")

## Every frame: tyre °C, tread used (0..1), brake °C (FL FR RL RR), the compound, the damage zones (front, rear, left,
## right, engine...), water and oil °C. Compares quantised values in place (no key string a frame).
func update_tyres(temps: Array, wear: Array, brakes: Array, compound: String, zones: Array, water_c: float, oil_c: float) -> void:
	var changed := compound != _compound
	_compound = compound
	for i in 4:
		var t := roundi(float(temps[i]))
		var w := roundi(clampf(float(wear[i]), 0.0, 1.0) * 50.0)
		var b: float = brakes[i]
		var bk := 0 if b < 150.0 else (1 if b < 650.0 else (2 if b < 850.0 else 3))
		if t != _temps[i] or w != _wear[i] or bk != _brakes[i]:
			changed = true
			_temps[i] = t
			_wear[i] = w
			_brakes[i] = bk
	var n := zones.size()
	var front := roundi(float(zones[0]) * 10.0) if n > 0 else 0
	var rear := roundi(float(zones[1]) * 10.0) if n > 1 else 0
	var frame := 0
	for i in range(2, mini(n, 5)):
		frame = maxi(frame, roundi(float(zones[i]) * 10.0))
	if front != _parts[0] or rear != _parts[1] or frame != _parts[2]:
		changed = true
		_parts[0] = front
		_parts[1] = rear
		_parts[2] = frame
	var wt := roundi(water_c * 10.0) if water_c > 0.0 else 0
	var ot := roundi(oil_c * 10.0) if oil_c > 0.0 else 0
	if wt != _water or ot != _oil:
		changed = true
		_water = wt
		_oil = ot
	if changed:
		queue_redraw()

## A point of the drawing (units) on the panel.
func _u(x: float, y: float) -> Vector2:
	return Vector2(PAD_X + x * UNIT, PAD_TOP + y * UNIT)

func _draw() -> void:
	draw_style_box(UIKit.box(Color(6 / 255.0, 9 / 255.0, 16 / 255.0, 0.38), Color(1, 1, 1, 0.08), 1, 8), Rect2(Vector2.ZERO, size))
	# the frame: two axles and two rails
	var fc := part_colour(_parts[2], true)
	var fw := 1.6 * UNIT
	draw_line(_u(38, 30), _u(62, 30), fc, fw)
	draw_line(_u(38, 76), _u(62, 76), fc, fw)
	draw_line(_u(44, 30), _u(44, 76), fc, fw)
	draw_line(_u(56, 30), _u(56, 76), fc, fw)
	# the front wing an arc over the front tyres (M24 12 Q50 1 76 12), the rear wing a bar behind
	var wing := PackedVector2Array()
	for i in 13:
		var t := i / 12.0
		var p := Vector2(24, 12).lerp(Vector2(50, 1), t).lerp(Vector2(50, 1).lerp(Vector2(76, 12), t), t)
		wing.append(_u(p.x, p.y))
	draw_polyline(wing, part_colour(_parts[0], false), 3.2 * UNIT, true)
	draw_line(_u(34, 96), _u(66, 96), part_colour(_parts[1], false), 3.2 * UNIT, true)
	var opt: float = Tyres.COMPOUNDS[_compound].optimumC
	var f := UIKit.font(true, 700)
	var fs := int(round(9.0 * UNIT))
	for i in 4:
		var o: Vector2 = TYRE_POS[i]
		var r := Rect2(_u(o.x, o.y), Vector2(16, 28) * UNIT)
		draw_style_box(UIKit.box(tyre_colour(_temps[i], opt), Color(0, 0, 0, 0.35), 1, 2), r)
		# the tread used: a darker band from the top
		var h := 26.0 * _wear[i] / 50.0
		if h > 0.0:
			draw_rect(Rect2(_u(o.x + 1.0, o.y + 1.0), Vector2(14.0, h) * UNIT), Color(0, 0, 0, 0.35))
		# the brake: an arrow pointing towards the car (> on the left, < on the right)
		var cx := o.x + 8.0
		var cy := o.y + 14.0
		var s := 1.0 if i % 2 == 0 else -1.0
		draw_polyline(PackedVector2Array([_u(cx - 3.0 * s, cy - 4.0), _u(cx + 3.0 * s, cy), _u(cx - 3.0 * s, cy + 4.0)]), BRAKE_COLOURS[_brakes[i]], 1.8 * UNIT, true)
		# its temperature outside it
		var txt := "%d°" % _temps[i]
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := _u(TEMP_X[i], o.y + 17.0)
		if i % 2 == 0:
			at.x -= tw
		draw_string(f, at + Vector2(0, 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, SHADOW)
		draw_string(f, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	# water and oil
	var y := PAD_TOP + SVG_H + GAP
	_row(Vector2(PAD_X, y), _water, WATER_HOT_C, true)
	_row(Vector2(PAD_X, y + ROW_H + GAP), _oil, OIL_HOT_C, false)

func _row(at: Vector2, tenths: int, hot_c: float, water: bool) -> void:
	var ic := Color(1, 1, 1, 0.85)
	if water:
		_water_icon(at, ic)
	else:
		_oil_icon(at, ic)
	var txt := "--" if tenths <= 0 else "%.1f°C" % (tenths / 10.0)
	var col := Color("ff453a") if tenths > 0 and tenths / 10.0 > hot_c else Color.WHITE
	var f := UIKit.font(true, 700)
	var base := at + Vector2(30, ROW_H * 0.5 + f.get_ascent(16) * 0.5 - f.get_descent(16) * 0.5)
	draw_string(f, base + Vector2(0, 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, SHADOW)
	draw_string(f, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)

## The web's 24-unit icons drawn 20 px in a 22 px box.
func _ic(at: Vector2, x: float, y: float) -> Vector2:
	return at + Vector2(1, 1) + Vector2(x, y) * (20.0 / 24.0)

func _water_icon(at: Vector2, c: Color) -> void:
	var w := 1.7 * 20.0 / 24.0
	# a thermometer in the coolant: the stem, its marks, the bulb, a wave under it
	draw_line(_ic(at, 12, 3), _ic(at, 12, 13), c, w, true)
	draw_line(_ic(at, 12, 3), _ic(at, 16, 3), c, w, true)
	draw_line(_ic(at, 12, 7), _ic(at, 15, 7), c, w, true)
	draw_line(_ic(at, 12, 11), _ic(at, 16, 11), c, w, true)
	draw_arc(_ic(at, 12, 16), 2.4 * 20.0 / 24.0, 0.0, TAU, 16, c, w, true)
	var wave := PackedVector2Array()
	for i in 19:
		var x := 4.0 + 16.0 * i / 18.0
		wave.append(_ic(at, x, 20.0 - 0.75 * sin((x - 4.0) / 4.8 * PI)))
	draw_polyline(wave, c, w, true)

func _oil_icon(at: Vector2, c: Color) -> void:
	var w := 1.7 * 20.0 / 24.0
	# the oil can and its drop
	var can := PackedVector2Array()
	for p: Vector2 in OIL_CAN:
		can.append(_ic(at, p.x, p.y))
	draw_polyline(can, c, w, true)
	var drop := PackedVector2Array()
	for i in 13:
		var a := PI * i / 12.0
		drop.append(_ic(at, 19.4 + cos(a) * 1.6, 15.0 + sin(a) * 2.0))
	drop.append(_ic(at, 19.4, 12.0))
	drop.append(drop[0])
	draw_polyline(drop, c, w, true)
