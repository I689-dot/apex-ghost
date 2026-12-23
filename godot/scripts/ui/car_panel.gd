class_name CarPanel
extends Control
## The phone's car panel (the user, 2026-12-22: "include the button for checking the car damage and also the tyres
## temperature and all that"): opened by the tyre button of the race HUD's icon column (TouchControls), closed by it or
## a tap on the panel. The car from above in the colours of its damage (the damage report's drawing) with a card at
## each corner: the tyre's temperature, pressure, tread left and its brake disc's heat, each coloured as the sims' and
## GT7's dashboards colour them (blue cold, green in the window, yellow and red hot or worn); beside it the fuel, the
## brake bias, TC, ABS, the compound, the engine's water and oil, and what the damage costs. Every value is the car's
## own (Vehicle, DamageState): nothing the race does not compute.
## In the phone menus' look (MobileKit: Saira, the panels' ink), laid out in units of the panel's height so it reads
## the same on any screen; drawn, not built of nodes, read 5 times a second into packed values and redrawn only when
## a shown value changes (nothing allocated in between).

signal closed

## Reads a second (the tyres' heat moves by tenths of a degree a frame).
const READ_HZ := 5.0
## The panel's shape in its own units (its height is UNITS_H of them).
const UNITS_W := 42.0
const UNITS_H := 21.0
## Pressure in its window within this of the hot target (psi): green; more over: yellow, then red; under: blue.
const PSI_OK := 1.0
const PSI_HIGH := 2.5
## Tread left above these shares: green, then yellow; below: red.
const TREAD_OK := 0.6
const TREAD_LOW := 0.3
## A disc hotter than its fade point by this much (C) is red (yellow from the fade point).
const BRAKE_RED_OVER := 150.0
const BLUE := Color("3a86ff")
const GREEN := Color("30d158")
const YELLOW := Color("ffd60a")
const RED := Color("ff453a")
const NAMES: Array[String] = ["FL", "FR", "RL", "RR"]

var vehicle: Vehicle = null
var damage: DamageState = null
## The damage report's line drawing of the car (DamagePanel.art: drawn once a damage change, shared).
var art: CarLineArt = null
## {frac, litres, laps} with the fuel rule, else empty (the HUD's state).
var fuel := {}
## The engine's water and oil (C, the HUD's state; 0 until known).
var water_c := 0.0
var oil_c := 0.0

var _acc := 0.0
## Quantised as shown: tyre C, psi in tenths, tread left in %, brake C (FL FR RL RR).
var _temp := PackedInt32Array([0, 0, 0, 0])
var _psi := PackedInt32Array([0, 0, 0, 0])
var _tread := PackedInt32Array([0, 0, 0, 0])
var _brake := PackedInt32Array([0, 0, 0, 0])
## Fuel in tenths of a litre and of a lap, bias in tenths of a %, TC level, ABS, water and oil in degrees.
var _setup := PackedInt32Array([0, 0, 0, 0, 0, 0, 0])
var _damage_version := -1
var _rows: Array = []
var _repair := 0.0

## The panel's and the cards' backgrounds (corners set to the size when drawn).
var _bg := StyleBoxFlat.new()
var _card_bg := StyleBoxFlat.new()

func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg.bg_color = Color(MobileKit.PANEL, 0.9)
	_card_bg.bg_color = Color(0, 0, 0, 0.35)

## Opened (read at once) or closed.
func set_open(on: bool) -> void:
	if on == visible:
		return
	visible = on
	if on:
		_acc = 1.0
		_read()
		queue_redraw()
	else:
		closed.emit()

## A finger on the panel closes it. Read in _input (TouchControls reads its touches there too, on the layer above, and
## lets the ones on no control of its own through): on a phone the GUI never saw the tap (the Pixel, 2026-12-23).
func _input(e: InputEvent) -> void:
	if not visible or not (e is InputEventScreenTouch) or not (e as InputEventScreenTouch).pressed:
		return
	if get_global_rect().has_point((e as InputEventScreenTouch).position):
		get_viewport().set_input_as_handled()
		set_open(false)

## The mouse (a touch layout on a computer).
func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
		accept_event()
		set_open(false)

func _process(dt: float) -> void:
	if not visible:
		return
	_acc += dt
	if _acc >= 1.0 / READ_HZ:
		_acc = 0.0
		if _read():
			queue_redraw()

## The car's values into the packed ones. True when a shown one changed.
func _read() -> bool:
	if vehicle == null:
		return false
	var changed := false
	for i in 4:
		var w := vehicle.wheels[i]
		var t := roundi(w.temp)
		var p := roundi(w.pressure * 10.0)
		var tr := roundi((1.0 - clampf(w.wear, 0.0, 1.0)) * 100.0)
		var b := roundi(w.brake_temp)
		if t != _temp[i] or p != _psi[i] or tr != _tread[i] or b != _brake[i]:
			changed = true
			_temp[i] = t
			_psi[i] = p
			_tread[i] = tr
			_brake[i] = b
	changed = _put(0, roundi(float(fuel.litres) * 10.0) if not fuel.is_empty() else -1) or changed
	changed = _put(1, roundi(float(fuel.laps) * 10.0) if not fuel.is_empty() else 0) or changed
	changed = _put(2, roundi(float(vehicle.specs.brakeBiasFront) * 1000.0)) or changed
	changed = _put(3, int(vehicle.assists.tc)) or changed
	changed = _put(4, 1 if vehicle.assists.abs else 0) or changed
	changed = _put(5, roundi(water_c)) or changed
	changed = _put(6, roundi(oil_c)) or changed
	if damage != null and damage.version != _damage_version:
		_damage_version = damage.version
		_rows = DamagePanel.report_rows(damage)
		_repair = DamagePanel.repair_s(damage)
		changed = true
	return changed

func _put(j: int, value: int) -> bool:
	if _setup[j] == value:
		return false
	_setup[j] = value
	return true

# ------------------------------------------------------------- colours ---

static func temp_colour(t: float, optimum_c: float) -> Color:
	return TyreWidget.tyre_colour(t, optimum_c)

static func psi_colour(psi: float) -> Color:
	var d: float = psi - float(VehicleConsts.TYRE_PRESSURE.targetPsi)
	if d < -PSI_OK:
		return BLUE
	if d <= PSI_OK:
		return GREEN
	return YELLOW if d <= PSI_HIGH else RED

static func tread_colour(left: float) -> Color:
	if left > TREAD_OK:
		return GREEN
	return YELLOW if left > TREAD_LOW else RED

static func brake_colour(c: float, carbon: bool) -> Color:
	var BT := VehicleConsts.BRAKE_TEMP
	var fade: float = BT.fadeCarbonC if carbon else BT.fadeC
	if c < float(BT.coldC):
		return BLUE
	if c < fade:
		return GREEN
	return YELLOW if c < fade + BRAKE_RED_OVER else RED

# ---------------------------------------------------------------- draw ---

func _draw() -> void:
	var u := size.y / UNITS_H
	var f_num := MobileKit.font(800, true, 100)
	var f_txt := MobileKit.font(600)
	var f_head := MobileKit.font(900, true, 112)
	_bg.set_corner_radius_all(roundi(1.0 * u))
	_card_bg.set_corner_radius_all(roundi(0.6 * u))
	draw_style_box(_bg, Rect2(Vector2.ZERO, size))
	draw_string(f_head, Vector2(1.4 * u, 2.4 * u), I18n.t("CAR"), HORIZONTAL_ALIGNMENT_LEFT, -1, int(1.7 * u), Color.WHITE)
	draw_string(f_txt, Vector2(5.6 * u, 2.35 * u), I18n.t("Tyres, brakes and damage · tap to close"), HORIZONTAL_ALIGNMENT_LEFT, -1, int(1.0 * u), MobileKit.SOFT)
	if vehicle == null:
		return
	var opt: float = vehicle.compound.optimumC
	var carbon: bool = vehicle.specs.get("carbonBrakes", false)
	# the car in the middle, a tyre card at each corner
	var top := 3.4 * u
	var card := Vector2(9.6 * u, 8.0 * u)
	var gap := 0.7 * u
	var car_w := 6.4 * u
	var x0 := 1.2 * u
	var car_x := x0 + card.x + gap
	var x1 := car_x + car_w + gap
	if art != null and art.texture != null:
		var ar := float(art.lines.height) / float(art.lines.width)
		var h := minf(card.y * 2.0 + gap, car_w * ar)
		var w := h / ar
		draw_texture_rect(art.texture, Rect2(car_x + (car_w - w) / 2.0, top + (card.y * 2.0 + gap - h) / 2.0, w, h), false)
	for i in 4:
		var at := Vector2(x0 if i % 2 == 0 else x1, top + (0.0 if i < 2 else card.y + gap))
		_card(Rect2(at, card), i, opt, carbon, u, f_num, f_txt)
	# the column on the right: fuel, setup, engine, damage
	var cx := x1 + card.x + 1.2 * u
	var cw := size.x - cx - 1.2 * u
	var y := top + 0.9 * u
	var lh := 1.75 * u
	if _setup[0] >= 0:
		_line(cx, y, cw, I18n.t("Fuel"), "%.1f L · %.1f laps" % [_setup[0] / 10.0, _setup[1] / 10.0], Color.WHITE, u, f_txt)
		y += lh
	_line(cx, y, cw, I18n.t("Brake bias"), "%.1f %% F" % (_setup[2] / 10.0), Color.WHITE, u, f_txt)
	y += lh
	_line(cx, y, cw, I18n.t("Traction control"), I18n.t("Off") if _setup[3] == 0 else str(_setup[3]), Color.WHITE if _setup[3] > 0 else MobileKit.SOFT, u, f_txt)
	y += lh
	_line(cx, y, cw, I18n.t("ABS"), I18n.t("On") if _setup[4] == 1 else I18n.t("Off"), Color.WHITE if _setup[4] == 1 else YELLOW, u, f_txt)
	y += lh
	_line(cx, y, cw, I18n.t("Tyres"), I18n.t(str(vehicle.compound.name)), Color(str(vehicle.compound.colour)), u, f_txt)
	y += lh
	if _setup[5] > 0:
		_line(cx, y, cw, I18n.t("Water · oil"), "%d° · %d°" % [_setup[5], _setup[6]], RED if _setup[5] > TyreWidget.WATER_HOT_C or _setup[6] > TyreWidget.OIL_HOT_C else Color.WHITE, u, f_txt)
		y += lh
	y += 0.5 * u
	draw_line(Vector2(cx, y - 1.1 * u), Vector2(cx + cw, y - 1.1 * u), Color(1, 1, 1, 0.15), maxf(1.0, 0.08 * u))
	if _rows.is_empty():
		_line(cx, y, cw, I18n.t("Damage"), I18n.t("None"), GREEN, u, f_txt)
	else:
		for r: Array in _rows:
			if y > size.y - 2.6 * u:
				break
			_line(cx, y, cw, r[0], r[1], CarLineArt.damage_colour(r[2]), u, f_txt)
			y += lh
		if _repair > 0.5:
			draw_string(f_txt, Vector2(cx, size.y - 1.1 * u), I18n.t("Repairs in the pits: {s} s", {"s": "%.0f" % _repair}), HORIZONTAL_ALIGNMENT_LEFT, cw, int(1.0 * u), MobileKit.GO)

## A row of the column: its name on the left, its value on the right.
func _line(x: float, y: float, w: float, label: String, value: String, c: Color, u: float, f: Font) -> void:
	var fs := int(1.1 * u)
	draw_string(f, Vector2(x, y), label, HORIZONTAL_ALIGNMENT_LEFT, w, fs, MobileKit.SOFT)
	draw_string(MobileKit.font(700), Vector2(x, y), value, HORIZONTAL_ALIGNMENT_RIGHT, w, fs, c)

## A tyre's card: its name, the temperature big in its colour, then the pressure, the tread left (a bar) and the brake.
func _card(r: Rect2, i: int, opt: float, carbon: bool, u: float, f_num: Font, f_txt: Font) -> void:
	var tc := temp_colour(_temp[i], opt)
	draw_style_box(_card_bg, r)
	draw_rect(Rect2(r.position, Vector2(0.35 * u, r.size.y)), tc)
	var x := r.position.x + 0.9 * u
	var w := r.size.x - 1.6 * u
	draw_string(f_txt, Vector2(x, r.position.y + 1.4 * u), NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, w, int(1.0 * u), MobileKit.SOFT)
	draw_string(f_num, Vector2(x, r.position.y + 3.6 * u), "%d°" % _temp[i], HORIZONTAL_ALIGNMENT_RIGHT, w, int(2.6 * u), tc)
	var fs := int(1.05 * u)
	var y := r.position.y + 5.0 * u
	draw_string(f_txt, Vector2(x, y), I18n.t("psi"), HORIZONTAL_ALIGNMENT_LEFT, w, fs, MobileKit.SOFT)
	draw_string(MobileKit.font(700), Vector2(x, y), "%.1f" % (_psi[i] / 10.0), HORIZONTAL_ALIGNMENT_RIGHT, w, fs, psi_colour(_psi[i] / 10.0))
	y += 1.35 * u
	var trc := tread_colour(_tread[i] / 100.0)
	draw_string(f_txt, Vector2(x, y), I18n.t("tread"), HORIZONTAL_ALIGNMENT_LEFT, w, fs, MobileKit.SOFT)
	draw_string(MobileKit.font(700), Vector2(x, y), "%d %%" % _tread[i], HORIZONTAL_ALIGNMENT_RIGHT, w, fs, trc)
	var bar := Rect2(x + 3.2 * u, y - 0.65 * u, w - 6.4 * u, 0.4 * u)
	draw_rect(bar, Color(1, 1, 1, 0.15))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _tread[i] / 100.0, bar.size.y)), trc)
	y += 1.35 * u
	draw_string(f_txt, Vector2(x, y), I18n.t("brake"), HORIZONTAL_ALIGNMENT_LEFT, w, fs, MobileKit.SOFT)
	draw_string(MobileKit.font(700), Vector2(x, y), "%d°" % _brake[i], HORIZONTAL_ALIGNMENT_RIGHT, w, fs, brake_colour(_brake[i], carbon))
