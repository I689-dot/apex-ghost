class_name MobilePaint
extends RefCounted
## The phone's paint shop (the user, 2026-12-20: the approved prototype's): the car stands in the studio, the camera goes
## to what each tab paints (colour, finish, design, second colour, number, aero parts, calipers; the cars keep their own
## wheels), its choices run along the bottom and each is on the car at once. Every car has its own paint (Garage.paint).
## A few finishes and designs are won in the career (PRIZES); a locked one can still be tried on the car, and worn for
## the day by watching an ad.

## The colours offered: reds, oranges, yellows, greens, blues, purples, pinks, whites, greys, blacks.
const COLOURS := [
	"#e3122b", "#8c0f1f", "#ff5a1f", "#ff8a00", "#ffc400", "#d6f032", "#2f9e44", "#00694a", "#00a188", "#00a5e5",
	"#1557e0", "#0c2a6b", "#5b34d6", "#a2309a", "#ff5fa2", "#f2f2ef", "#c9ccd2", "#7c828c", "#3a3d44", "#14161b",
]
const NUMBER_COLOURS := ["#ffffff", "#111214", "#ffd60a", "#e3122b", "#1557e0", "#00843d"]
const FINISHES := [["gloss", "Gloss"], ["metallic", "Metallic"], ["matte", "Matte"], ["pearl", "Pearl"]]
const DESIGNS := [["plain", "Plain"], ["stripes", "Twin stripes"], ["twotone", "Two-tone"], ["fade", "Fade"], ["side", "Side stripe"],
	["hoop", "Hoop"], ["center", "Centre stripe"], ["chevron", "Chevron"], ["pinstripe", "Pinstripes"], ["split", "Split nose"]]
const AERO := [["carbon", "Bare carbon"], ["body", "Body colour"], ["accent", "Second colour"]]
## Choices won in the career: [livery key, value, what it takes, test (Callable-free: a kind and an amount)].
const PRIZES := {
	"finish:pearl": ["stars", 9, "Earn 9 career stars"],
	"design:chevron": ["boss", "rookie_cup", "Beat Nico Varga (Rookie Cup)"],
	"design:split": ["stars", 18, "Earn 18 career stars"],
	"design:pinstripe": ["wins", 3, "Win 3 races"],
}
## The tabs: [livery key and the camera's view of it (MobileStage.VIEWS), name, icon].
const CATS := [["base", "Colour", "palette"], ["finish", "Finish", "sparkle"], ["design", "Design", "swatches"], ["accent", "Second colour", "drop"],
	["number", "Number", "hash"], ["aero", "Aero parts", "wind"], ["calipers", "Calipers", "tire"]]

## The paint of this car (the one you drive when not said); `back` the page it goes back to (the home when not said).
static func show(app: App, id: String = "", back: Callable = Callable()) -> void:
	app.screen = "m_paint"
	app.back_to = back if back.is_valid() else func() -> void: app.show_menu()
	app.set_ui(Booth.new(app, id if not CarsDb.by_id(id).is_empty() else str(CarStudio.my_car().get("id", ""))))

## Whether a prize is yours: won in the career, or worn today after an ad.
static func unlocked(prize: String) -> bool:
	var p: Array = PRIZES.get(prize, [])
	if p.is_empty():
		return true
	var today: Dictionary = Progression.data().get("paintAds", {})
	if str(today.get(prize, "")) == Progression.today():
		return true
	match p[0]:
		"stars":
			return Progression.total_trophies() >= int(p[1])
		"boss":
			return Progression.boss_beaten(str(p[1]))
		"wins":
			return int(CareerData.load_career().wins) >= int(p[1])
	return false

static func _wear_for_today(prize: String) -> void:
	var d := Progression.data()
	if not d.has("paintAds"):
		d.paintAds = {}
	d.paintAds[prize] = Progression.today()
	Progression.save()

static func _same(a: Variant, b: Variant) -> bool:
	return Color(str(a)).to_html(false) == Color(str(b)).to_html(false)

class Booth:
	extends Control
	var app: App
	var id := ""
	## what is on the car: its own paint and whatever is tried on
	var worn := {}
	var cat := "base"
	## the locked choice tried on ("design:split"), or ""
	var tried := ""
	var _tabs := MarginContainer.new()
	var _choices := MarginContainer.new()
	var _lock := MarginContainer.new()
	var _number: Label = null
	# the choices on show: [livery key, value, Choice]
	var _shown: Array = []

	func _init(app_: App, car_id: String) -> void:
		app = app_
		id = car_id
		worn = Garage.livery_of(id).duplicate()
		MobileKit.measure(app)
		UIKit.full(self)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for h: Control in [_tabs, _choices, _lock]:
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		MobileKit.pin(self, MobileKit.enter(_tabs, "b", 0.03), "bl", MobileKit.PAD, 9.6)
		_choices.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		_choices.offset_right = -MobileKit.r(18.8)
		_choices.offset_top = MobileKit.r(-8.8)
		_choices.offset_bottom = MobileKit.r(-1.4)
		add_child(MobileKit.enter(_choices, "b", 0.06))
		MobileKit.pin(self, MobileKit.enter(MobileKit.go_button(I18n.t("Done"), _done, 14.0, 5.2, 2.4), "b", 0.06), "br", MobileKit.PAD + 0.6, 1.9)
		MobileKit.pin(self, MobileKit.enter(MobileKit.btn(I18n.t("Surprise me"), "dark", _surprise, {"icon": "arrows-clockwise", "size": 1.5, "h": 4.2}), "r", 0.03), "tr", MobileKit.PAD, MobileKit.TOP)
		MobileKit.pin(self, _lock, "tr", MobileKit.PAD, MobileKit.TOP + 5.0)
		MobileKit.top_bar(app, self, I18n.t("Paint"), app.back_to)
		MobileStage.show_car(app, cat, "", CarsDb.by_id(id))
		_fill(false)

	## The chosen tab's choices.
	func _fill(slide: bool = true) -> void:
		MobileKit.swap(_tabs, MobileKit.tabs(MobilePaint.CATS.map(func(c: Array) -> Array: return [c[0], I18n.t(c[1]), c[2]]), cat, _pick_cat), false)
		_shown.clear()
		_number = null
		var row: Array = [MobileKit.sized(Control.new(), MobileKit.PAD - 0.7)]
		match cat:
			"base", "accent", "calipers":
				row.append_array(_colours(cat, MobilePaint.COLOURS))
			"finish":
				row.append_array(_cards("finish", MobilePaint.FINISHES, func(v: String) -> Control: return Ball.new(v, Color(str(worn.base)), Color(str(worn.accent)))))
			"design":
				row.append_array(_cards("design", MobilePaint.DESIGNS, func(v: String) -> Control: return Plan.new(v, Color(str(worn.base)), Color(str(worn.accent)))))
			"aero":
				row.append_array(_cards("aero", MobilePaint.AERO, func(v: String) -> Control: return _dot(_aero_colour(v))))
			"number":
				row.append(_stepper())
				row.append_array(_cards("showNumber", [[true, "On"], [false, "Off"]]))
				row.append_array(_colours("numberColor", MobilePaint.NUMBER_COLOURS))
		row.append(MobileKit.sized(Control.new(), 0.4))
		_light()
		var s := MobileKit.strip(row, 0.7)
		for c: Array in _shown:
			if (c[2] as Choice).on:
				MobileKit.centre_on(s, c[2])
				break
		MobileKit.swap(_choices, s, slide)
		_show_lock(slide)

	func _pick_cat(key: String) -> void:
		if key == cat:
			return
		cat = key
		MobileStage.of(app).look(key)
		_fill()

	func _aero_colour(v: String) -> Color:
		return {"carbon": Color("2a2c31"), "body": Color(str(worn.base)), "accent": Color(str(worn.accent))}[v]

	# the choices

	## The colours for a part; the car's own first when it is none of them.
	func _colours(key: String, from: Array) -> Array:
		var list := from.duplicate()
		var mine := str(Garage.livery_of(id).get(key, from[0]))
		if not list.any(func(h: String) -> bool: return MobilePaint._same(h, mine)):
			list.push_front(mine)
		return list.map(func(h: String) -> Control: return _choice(key, h, Swatch.new(Color(h))))

	## Cards of words: [value, words]; `picture` draws a value's icon; a locked one says what wins it.
	func _cards(key: String, from: Array, picture: Callable = Callable()) -> Array:
		return from.map(func(f: Array) -> Control:
			var words := MobileKit.vbox(0.0)
			words.alignment = BoxContainer.ALIGNMENT_CENTER
			words.add_child(MobileKit.text(I18n.t(f[1]), 1.4, Color.WHITE, 700))
			var prize := "%s:%s" % [key, f[0]]
			if not MobilePaint.unlocked(prize):
				words.add_child(MobileKit.row([MobileKit.icon("lock-simple", 1.2, MobileKit.GO), MobileKit.text(I18n.t(MobilePaint.PRIZES[prize][2]), 1.15, MobileKit.SOFT)], 0.4))
			var parts: Array = [words]
			if picture.is_valid():
				parts.push_front(picture.call(f[0]))
			return _choice(key, f[0], Words.new(MobileKit.row(parts, 1.0))))

	func _choice(key: String, value: Variant, c: Choice) -> Choice:
		_shown.append([key, value, c])
		c.pressed.connect(_pick.bind(key, value))
		c.pressed.connect(UIW.rest_spending)
		return c

	func _dot(c: Color) -> Control:
		var p := Panel.new()
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_theme_stylebox_override("panel", MobileKit.box(c, 1.5, Vector2.ZERO, 0.12, Color(1, 1, 1, 0.35)))
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		return MobileKit.sized(p, 3.0, 3.0)

	func _stepper() -> Control:
		_number = MobileKit.title(str(int(worn.get("number", 7))), 2.8)
		_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		MobileKit.sized(_number, 6.0)
		var parts: Array = [_step(-1), _number, _step(1)]
		var p := MobileKit.panel(MobileKit.row(parts, 0.0), Vector2(0.4, 0.4), MobileKit.PANEL, 0.8)
		p.size_flags_vertical = Control.SIZE_SHRINK_END
		return MobileKit.sized(p, 0.0, 6.4)

	func _step(by: int) -> Control:
		var i := MobileKit.icon("caret-left" if by < 0 else "caret-right", 1.9)
		i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var b := MobileKit.Tap.new(MobileKit.box(Color(1, 1, 1, 0.08), 0.6), i, MobileKit.v(4.6, 5.6))
		b.tooltip_text = I18n.t("Lower") if by < 0 else I18n.t("Higher")
		b.pressed.connect(func() -> void:
			# 1 to 99, round
			_pick("number", posmod(int(worn.get("number", 7)) - 1 + by, 99) + 1))
		return b

	func _light() -> void:
		for c: Array in _shown:
			var now: Variant = worn.get(c[0])
			(c[2] as Choice).light(MobilePaint._same(now, c[1]) if c[2] is Swatch else str(now) == str(c[1]))
		if _number != null:
			_number.text = str(int(worn.get("number", 7)))

	# picking

	## A choice: on the car at once; kept if it is yours, else only tried on.
	func _pick(value_key: String, value: Variant) -> void:
		worn[value_key] = value
		var prize := "%s:%s" % [value_key, value]
		if not MobilePaint.unlocked(prize):
			tried = prize
		else:
			if tried.begins_with(value_key + ":"):
				tried = ""
			Garage.paint(id, {value_key: value})
		var stage := MobileStage.of(app)
		if value_key == "number":
			stage.set_car(CarsDb.by_id(id), worn)
		else:
			stage.set_livery(worn)
		_light()
		_show_lock()

	## A paint at random, of what is yours: two colours that tell apart, a design, a finish, a number that reads.
	func _surprise() -> void:
		var base: String = MobilePaint.COLOURS.pick_random()
		var apart := MobilePaint.COLOURS.filter(func(h: String) -> bool: return absf(Color(h).get_luminance() - Color(base).get_luminance()) >= 0.25)
		var mine := func(key: String, from: Array) -> String:
			return str(from.filter(func(f: Array) -> bool: return MobilePaint.unlocked("%s:%s" % [key, f[0]])).pick_random()[0])
		var change := {"base": base, "accent": apart.pick_random(), "design": mine.call("design", MobilePaint.DESIGNS), "finish": mine.call("finish", MobilePaint.FINISHES),
			"numberColor": "#111214" if Color(base).get_luminance() > 0.45 else "#ffffff"}
		tried = ""
		worn.merge(change, true)
		Garage.paint(id, change)
		MobileStage.of(app).set_livery(worn)
		_fill(false)

	## A locked choice of this tab tried on: what wins it, or an ad to wear it today.
	func _show_lock(slide: bool = true) -> void:
		if not tried.begins_with(cat + ":"):
			MobileKit.swap(_lock, Control.new(), false)
			return
		var prize := tried
		var parts := prize.split(":")
		var c := MobileKit.col([MobileKit.row([MobileKit.icon("lock-simple", 1.8, MobileKit.GO), MobileKit.text(I18n.t("Locked"), 1.6, Color.WHITE, 800)], 0.7),
			MobileKit.wrap(MobileKit.text(I18n.t("{how} to keep it. It is on the car to try.", {"how": I18n.t(MobilePaint.PRIZES[prize][2])}), 1.3, MobileKit.SOFT), 18.6),
			MobileKit.btn(I18n.t("Wear it today"), "white", func() -> void:
				MobileAds.rewarded(app, I18n.t("Wear it today"), func(ok: bool) -> void:
					if ok:
						MobilePaint._wear_for_today(prize)
						if is_inside_tree():
							_pick(parts[0], parts[1])
							_fill(false)), {"icon": "video", "h": 4.0, "size": 1.4, "tip": I18n.t("Watch ad")})], 0.8)
		MobileKit.swap(_lock, MobileKit.panel(c, Vector2(1.3, 1.1)), slide)

	## (every choice of yours is saved as it is made; a locked one only tried on stays here)
	func _done() -> void:
		app.toast(I18n.t("Paint saved") if tried == "" else I18n.t("Paint saved, without the locked one"))
		app.back_to.call()

# ----------------------------------------------------------------- choices ---

## One of a tab's choices; light() shows the chosen one.
class Choice:
	extends MobileKit.Tap
	var on := false

	func light(value: bool) -> void:
		on = value

## A colour: the chosen one stands up, ringed in white and, inside it, dark (it reads on a white one too).
class Swatch:
	extends Choice
	var _ring := Panel.new()
	var _inner := Panel.new()
	var _edge: Color

	func _init(c: Color) -> void:
		super(MobileKit.box(c, 0.8), null, MobileKit.v(5.2, 6.4))
		tooltip_text = "#" + c.to_html(false)
		_edge = Color(MobileKit.INK, 0.2) if c.get_luminance() > 0.6 else Color(1, 1, 1, 0.25)
		for p: Panel in [_ring, _inner]:
			p.mouse_filter = Control.MOUSE_FILTER_IGNORE
			UIKit.full(p)
			add_child(p)
		_inner.add_theme_stylebox_override("panel", MobileKit.box(Color(1, 1, 1, 0), 0.55, Vector2.ZERO, 0.25, MobileKit.INK))
		for side: String in ["left", "top", "right", "bottom"]:
			_inner.set("offset_" + side, MobileKit.r(0.28 if side == "left" or side == "top" else -0.28))
		light(false)

	func light(value: bool) -> void:
		super(value)
		_inner.visible = value
		_ring.add_theme_stylebox_override("panel", MobileKit.box(Color(1, 1, 1, 0), 0.8, Vector2.ZERO, 0.32 if value else 0.12, Color.WHITE if value else _edge))
		size_flags_vertical = Control.SIZE_SHRINK_BEGIN if value else Control.SIZE_SHRINK_END

## A card with words, and a picture of it: the chosen one ringed.
class Words:
	extends Choice
	var _ring := Panel.new()

	func _init(content: Control) -> void:
		super(MobileKit.box(MobileKit.PANEL, 0.8, Vector2(1.4, 0.0)), content, MobileKit.v(8.0, 6.4))
		size_flags_vertical = Control.SIZE_SHRINK_END
		_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ring.add_theme_stylebox_override("panel", MobileKit.box(Color(1, 1, 1, 0), 0.8, Vector2.ZERO, 0.3))
		UIKit.full(_ring)
		add_child(_ring)

	func light(value: bool) -> void:
		super(value)
		_ring.visible = value

## A ball in a finish of the car's colour.
class Ball:
	extends ColorRect
	static var _shader: Shader = null

	func _init(finish: String, base: Color, accent: Color) -> void:
		if _shader == null:
			_shader = Shader.new()
			_shader.code = "shader_type canvas_item;\nuniform vec4 lit : source_color;\nuniform vec4 base : source_color;\nuniform vec4 rim : source_color;\nvoid fragment() {\n\tfloat r = length(UV - vec2(0.5)) * 2.0;\n\tfloat d = length(UV - vec2(0.35, 0.28));\n\tvec4 c = mix(lit, base, smoothstep(0.0, 0.34, d));\n\tc = mix(c, rim, smoothstep(0.34, 0.95, d));\n\tCOLOR = vec4(c.rgb, 1.0 - smoothstep(1.0 - fwidth(r) * 1.5, 1.0, r));\n}\n"
		var look: Array = {"gloss": [Color.WHITE, base.darkened(0.35)], "metallic": [base.lightened(0.8), base.darkened(0.9)],
			"matte": [base.lightened(0.08), base.darkened(0.45)], "pearl": [Color.WHITE, accent]}[finish]
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("lit", look[0])
		m.set_shader_parameter("base", base)
		m.set_shader_parameter("rim", look[1])
		material = m
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = MobileKit.v(4.0, 4.0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

## The car from above in a design, its nose up. Laid out on 34 x 72, as the prototype's drawing.
class Plan:
	extends Control
	const SHAPES := {
		"stripes": [[10, 0, 14, 72], [20, 0, 24, 72]], "twotone": [[0, 0, 9, 72], [25, 0, 34, 72]], "fade": [[0, 42, 34, 72]],
		"side": [[4, 0, 7, 72], [27, 0, 30, 72]], "hoop": [[0, 41, 34, 50]], "center": [[12, 0, 22, 72]],
		"pinstripe": [[7, 0, 8.4, 72], [10, 0, 11.4, 72], [22.6, 0, 24, 72], [25.6, 0, 27, 72]], "split": [[0, 0, 34, 30]],
	}
	var design := ""
	var base := Color.WHITE
	var accent := Color.WHITE
	static var _body := PackedVector2Array()

	func _init(d: String, b: Color, a: Color) -> void:
		design = d
		base = b
		accent = a
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = MobileKit.v(2.5, 5.2)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if _body.is_empty():
			for c: Array in [[Vector2(5, 16), Vector2(5, 8), Vector2(9, 2), Vector2(17, 2)], [Vector2(17, 2), Vector2(25, 2), Vector2(29, 8), Vector2(29, 16)]]:
				for i in 8:
					_body.append((c[0] as Vector2).bezier_interpolate(c[1], c[2], c[3], i / 8.0))
			_body.append_array(PackedVector2Array([Vector2(29, 16), Vector2(30, 40), Vector2(28, 62), Vector2(24, 70), Vector2(10, 70), Vector2(6, 62), Vector2(4, 40)]))

	func _draw() -> void:
		var k := size.y / 72.0
		draw_set_transform(Vector2((size.x - 34.0 * k) * 0.5, 0.0), 0.0, Vector2(k, k))
		draw_colored_polygon(_body, base)
		var parts: Array = SHAPES.get(design, []).map(func(q: Array) -> PackedVector2Array:
			return PackedVector2Array([Vector2(q[0], q[1]), Vector2(q[2], q[1]), Vector2(q[2], q[3]), Vector2(q[0], q[3])]))
		if design == "chevron":
			parts = [PackedVector2Array([Vector2(0, 28), Vector2(17, 12), Vector2(34, 28), Vector2(34, 37), Vector2(17, 21), Vector2(0, 37)])]
		for p: PackedVector2Array in parts:
			for cut: PackedVector2Array in Geometry2D.intersect_polygons(_body, p):
				draw_colored_polygon(cut, accent)
		# the glass
		for g: Array in [[Vector2(8, 24), Vector2(26, 24), Vector2(24, 32), Vector2(10, 32)], [Vector2(10, 52), Vector2(24, 52), Vector2(25, 57), Vector2(9, 57)]]:
			draw_colored_polygon(PackedVector2Array(g), MobileKit.INK)
		var edge := _body.duplicate()
		edge.append(_body[0])
		draw_polyline(edge, Color(1, 1, 1, 0.35), 1.0, true)
