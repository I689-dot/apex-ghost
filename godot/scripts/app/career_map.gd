class_name CareerMap
extends Control
## The career as a route (the user, 2026-12-01: "career map path"; reference 090: the cups as stops along a road over a
## map): a dimmed aerial photo, a curved route through one stop a cup, gold as far as your progress, grey ahead. Each
## stop: the cup's licence seal, its name, stars, car classes, the rival; a lock and what opens it when shut; NEXT on
## the cup to race. Wider than a phone's screen: it scrolls sideways (MobileModes' career).

## Its width (units) and each stop's size.
const W := 1700.0
const STOP := Vector2(230, 250)
## The stops' heights along the route (fractions of the map's height): up and down like a road over hills.
const STOP_Y := [0.62, 0.36, 0.64, 0.34, 0.6, 0.36]

var _app: App
var _photo := TextureRect.new()
var _casing := Line2D.new()
var _route := Line2D.new()
var _done := Line2D.new()
var _stops: Array[Control] = []
var _next := -1
## The furthest cup open (the gold part of the route reaches it).
var _reach := 0

func _init(app: App) -> void:
	_app = app
	custom_minimum_size = Vector2(W, 0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true
	_photo.texture = load(MobileUI.photo(MobileUI.map_of(app, "spa"), "aerial")) if ResourceLoader.exists(MobileUI.photo(MobileUI.map_of(app, "spa"), "aerial")) else null
	_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	# dark: the stops' names and badges over it (0.42 read busy behind them)
	_photo.modulate = Color(0.28, 0.3, 0.35)
	_photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(_photo)
	add_child(_photo)
	for l: Line2D in [_casing, _route, _done]:
		l.joint_mode = Line2D.LINE_JOINT_ROUND
		l.begin_cap_mode = Line2D.LINE_CAP_ROUND
		l.end_cap_mode = Line2D.LINE_CAP_ROUND
		l.antialiased = true
		add_child(l)
	_casing.width = 30.0
	_casing.default_color = Color(0.02, 0.02, 0.03, 0.85)
	_route.width = 16.0
	_route.default_color = Color(1, 1, 1, 0.22)
	_done.width = 16.0
	_done.default_color = MobileUI.GOLD
	# the cup to race: the first open one whose rival is still unbeaten, else the last open
	for i in Progression.CUPS.size():
		if Progression.cup_open(str(Progression.CUPS[i][0])):
			_reach = i
	for i in Progression.CUPS.size():
		var id: String = Progression.CUPS[i][0]
		if Progression.cup_open(id):
			_next = i
			if not Progression.boss_beaten(id):
				break
	for i in Progression.CUPS.size():
		var s := _stop(i)
		_stops.append(s)
		add_child(s)
	resized.connect(_place)

## Each stop at its place along the route, the route through them (a smooth curve), gold up to the furthest cup open.
func _place() -> void:
	var n := Progression.CUPS.size()
	var pts: Array[Vector2] = []
	for i in n:
		pts.append(Vector2(lerpf(STOP.x * 0.62, size.x - STOP.x * 0.62, float(i) / float(n - 1)), size.y * float(STOP_Y[i])))
	var curve := Curve2D.new()
	for i in n:
		var t := Vector2((pts[mini(i + 1, n - 1)].x - pts[maxi(i - 1, 0)].x) * 0.25, 0.0)
		curve.add_point(pts[i], -t, t)
	var line := curve.tessellate(5, 3.0)
	_casing.points = line
	_route.points = line
	# the gold part: as far along as the furthest cup open
	var upto := curve.get_closest_offset(pts[_reach])
	var gold := PackedVector2Array()
	var run := 0.0
	for k in line.size():
		if k > 0:
			run += line[k].distance_to(line[k - 1])
		if run > upto:
			break
		gold.append(line[k])
	_done.points = gold
	for i in n:
		_stops[i].position = pts[i] - Vector2(STOP.x * 0.5, 52.0)

## A cup's stop: its seal on the route, the name and its details under it; a tap opens the cup (or says what opens it).
func _stop(i: int) -> Control:
	var c: Array = Progression.CUPS[i]
	var id: String = c[0]
	var open := Progression.cup_open(id)
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = STOP
	b.size = STOP
	for st: String in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var col := UIW.vbox(6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_BEGIN
	col.size = STOP
	var seal_row := CenterContainer.new()
	seal_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lic: String = c[1]
	var lc := Color(CareerData.LICENCE_COLOUR[lic])
	var seal := PanelContainer.new()
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring := MobileUI.GOLD if i == _next else (Color.WHITE if open else Color(1, 1, 1, 0.3))
	seal.add_theme_stylebox_override("panel", UIKit.box(Color(lc, 0.95 if open else 0.4), ring, 5 if i == _next else 3, 52, Vector2(30, 6)))
	seal.add_child(UIKit.label(lic, 60, Color.WHITE if open else Color(1, 1, 1, 0.5), true, 800))
	seal_row.add_child(seal)
	col.add_child(seal_row)
	var title := UIKit.label(I18n.t(c[2]).to_upper(), 20, UIKit.TEXT if open else UIKit.SOFT, true, 800)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("outline_size", 8)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	col.add_child(title)
	var tags := UIW.hbox(6)
	tags.alignment = BoxContainer.ALIGNMENT_CENTER
	tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if open:
		tags.add_child(MobileUI.badge("%d/%d" % [Progression.cup_trophies(id), 3 * (c[3] as Array).size()], Color(0, 0, 0, 0.8), MobileUI.GOLD, "star"))
	else:
		tags.add_child(MobileUI.badge(I18n.t("Unlock: {n}", {"n": int(c[4])}), Color(UIKit.BAD, 0.9), Color.WHITE, "lock"))
	col.add_child(tags)
	var cls := MobileModes.class_tags(id)
	(cls as BoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(cls)
	if i == _next:
		var nx := CenterContainer.new()
		nx.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nx.add_child(MobileUI.badge(I18n.t("Next").to_upper(), MobileUI.GOLD, UIKit.INK))
		col.add_child(nx)
	b.add_child(col)
	if open:
		b.pressed.connect(func() -> void: MobileModes.show_cup(_app, id))
	else:
		b.pressed.connect(func() -> void: _app.toast(I18n.t("Earn {n} stars in the career, or beat the rival of the cup before, to open this cup.", {"n": int(c[4])})))
	return b
