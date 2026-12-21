class_name MobileUI
extends RefCounted
## Building blocks of the mobile layout (MobileHome, MobileModes, MobilePass), after the free-to-play racing games in
## RESOURCES/UI-MOBILE-REFERENCE: dark glass cards with a title strip, photo cards with a timer badge, slanted crimson
## actions, the currencies as pills, vector icons drawn in code (no icon font: Barlow has no pictograms).

const GLASS := Color(0.02, 0.03, 0.06, 0.78)
const STRIP := Color(0, 0, 0, 0.72)
const GOLD := Color("f5c542")
const PURPLE := Color("7b3fe4")
const TEAL := Color("1fb6a6")
## The genre's conventions (docs/prompts/mobile-f2p-pass.md, F): green pays or buys, yellow is the screen's main action.
const BUY := Color("2fb84a")
const MAIN := Color("f2c21b")

## The phone layout is in use (Display › Menu layout; APEX_MOBILE_UI=1 forces it): App.mobile_layout, and the race
## session's phone-only layers (RaceObjective).
static func layout_on() -> bool:
	if OS.get_environment("APEX_MOBILE_UI") != "":
		return true
	var l := str(Settings.data.display.get("menuLayout", "auto"))
	return l == "mobile" or (l == "auto" and UIKit.touch())

## Tips on the phone's loading screen (docs/prompts/mobile-f2p-pass.md 41; references 035, 082): how to play and
## what the game gives, one at a time.
const TIPS := [
	"Brake in a straight line, then turn: a locked wheel does not steer.",
	"Clean laps, overtakes and a slipstream held pay credits in offline races.",
	"Daily goals give blueprints for the car you are collecting.",
	"Performance parts count in the career only: online races stay equal.",
	"Beat a cup's rival in its last race to open the next cup at once.",
	"Come back every day: the login calendar's seventh day is the big one.",
	"Tilt the wrong way? Settings › Controls has an Invert switch.",
	"Watch an ad after a race to double its credits.",
	"Try a locked car for one race from the Cars screen.",
	"Change the steering, the buttons' size and their opacity in Settings › Controls.",
]

## A circuit's menu photo: kind hero / pole / grid / aerial / straight, by the layout's map.
static func photo(map: String, kind: String = "hero") -> String:
	var sfx := "" if map == "" or map == "nurburgring" or map == "nordschleife" else "_" + map
	var p := "res://assets/ui/photo_%s%s.webp" % [kind, sfx]
	return p if ResourceLoader.exists(p) else "res://assets/ui/photo_%s.webp" % kind

static func map_of(app: App, track_id: String) -> String:
	return str(app.track_entry(track_id).get("map", ""))

## A card button: an optional photo, a black title strip on top with its text, the body under it.
static func card(title: String, photo_path: String = "", tint: float = 0.95) -> Button:
	var b := UIW.card_button(false, 6)
	if photo_path != "":
		b.get_node("clip").add_child(UIW.photo_fill(photo_path, tint, 0.55))
	var col := UIW.vbox(0)
	UIKit.full(col)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if title != "":
		var strip := PanelContainer.new()
		strip.add_theme_stylebox_override("panel", UIKit.box(STRIP, Color(0, 0, 0, 0), 0, 0, Vector2(10, 4)))
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# (a long circuit name ends in "…" at the card's edge: it ran on over the next card, the user's "text over
		# other", 2026-11-24)
		var tl := UIKit.label(title.to_upper(), 15, UIKit.TEXT, true, 600)
		tl.clip_text = true
		tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tl.custom_minimum_size = Vector2(1, 0)
		strip.add_child(tl)
		col.add_child(strip)
	var body := MarginContainer.new()
	body.name = "body"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for s: String in ["left", "right"]:
		body.add_theme_constant_override("margin_" + s, 10)
	for s: String in ["top", "bottom"]:
		body.add_theme_constant_override("margin_" + s, 6)
	col.add_child(body)
	b.get_node("content").add_child(col)
	return b

static func card_body(b: Button) -> MarginContainer:
	return b.get_node("content").get_child(0).get_node("body")

## A small black pill (a timer, a count) at a corner of a card.
static func badge(text: String, c: Color = Color(0, 0, 0, 0.8), fg: Color = UIKit.TEXT, icon_kind: String = "") -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIKit.box(c, Color(0, 0, 0, 0), 0, 4, Vector2(8, 2)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := UIW.hbox(5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if icon_kind != "":
		row.add_child(Icon.make(icon_kind, 16, fg))
	row.add_child(UIKit.label(text, 15, fg, true, 600))
	p.add_child(row)
	return p

## The slanted crimson action (the references' RACE).
static func race_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.text = text.to_upper()
	b.add_theme_font_override("font", UIKit.font(true, 800, true))
	b.add_theme_font_size_override("font_size", 34)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	var n := _slant(UIKit.CRIMSON)
	var h := _slant(UIKit.CRIMSON.lightened(0.15))
	var p := _slant(UIKit.CRIMSON.darkened(0.2))
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", UIKit.focus_ring(4))
	b.custom_minimum_size = Vector2(240, 64)
	b.pressed.connect(cb)
	return b

static func _slant(c: Color) -> StyleBoxFlat:
	var s := UIKit.box(c, Color(1, 1, 1, 0.25), 1, 4, Vector2(28, 8))
	s.skew = Vector2(0.28, 0)
	s.shadow_color = Color(c, 0.45)
	s.shadow_size = 10
	return s

## A green buy button: the label on the left, the price (with its currency icon, if any) on the right.
static func buy_button(text: String, price: String, icon_kind: String, cb: Callable) -> Button:
	var b := _flat_button(text, price, icon_kind, BUY, Color.WHITE, cb)
	# (it opens an ad, a car's page, the parts' window: a double tap must not buy what is drawn under it there)
	b.pressed.connect(UIW.rest_spending)
	return b

## The same button where the press itself takes the credits: not a double tap's second press (UIW.spend).
static func spend_button(text: String, price: String, icon_kind: String, cb: Callable) -> Button:
	return _flat_button(text, price, icon_kind, BUY, Color.WHITE, UIW.spend(cb))

## The screen's main action, yellow (SELECT, CONTINUE, CLAIM).
static func main_button(text: String, cb: Callable) -> Button:
	var b := _flat_button(text, "", "", MAIN, UIKit.INK, cb)
	b.pressed.connect(UIW.rest_spending)  # (as buy_button: some open a window with prices)
	return b

static func _flat_button(text: String, price: String, icon_kind: String, c: Color, fg: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(220, 58)
	for st: String in ["normal", "hover", "pressed", "disabled"]:
		var col := c
		match st:
			"hover": col = c.lightened(0.12)
			"pressed": col = c.darkened(0.15)
			"disabled": col = Color(0.3, 0.32, 0.36)
		var sb := UIKit.box(col, Color(1, 1, 1, 0.25), 1, 4, Vector2(16, 6))
		sb.skew = Vector2(0.18, 0)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", UIKit.focus_ring(4))
	var row := UIW.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(row)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var t := UIKit.label(text.to_upper(), 22, fg, true, 800)
	t.add_theme_font_override("font", UIKit.font(true, 800, true))
	if price != "":
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(UIW.margins(t, 18, 0, 0, 0) if price != "" else t)
	if price != "":
		if icon_kind != "":
			row.add_child(Icon.make(icon_kind, 22, fg))
		row.add_child(UIW.margins(UIKit.label(price, 22, fg, true, 800), 0, 0, 18, 0))
	b.add_child(row)
	b.pressed.connect(cb)
	return b

## A car's rarity as the references' coloured tag, with its stars (upgrade level, 0..3).
static func rarity_tag(id: String, stars: int = -1) -> Control:
	var row := UIW.hbox(6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r := Garage.rarity(id)
	if stars >= 0:
		for i in 3:
			row.add_child(Icon.make("star", 16, GOLD if i < stars else Color(1, 1, 1, 0.25)))
	row.add_child(badge(I18n.t(Garage.RARITY_NAME[r]).to_upper(), Garage.RARITY_COLOUR[r], Color.WHITE))
	return row

## A currency pill: the icon, the amount, a + that opens the store.
static func currency(kind: String, amount: int, on_plus: Callable) -> Control:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	for st: String in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, UIKit.box(Color(0, 0, 0, 0.55 if st == "normal" else 0.75), Color(1, 1, 1, 0.18), 1, 16, Vector2(10, 3)))
	var row := UIW.hbox(6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(Icon.make(kind, 22, GOLD if kind == "coin" else Color("dfe7f2")))
	row.add_child(UIKit.label(StoreScreen.fmt(amount), 19, UIKit.TEXT, true, 700))
	row.add_child(UIKit.label("+", 22, UIKit.TEXT, true, 700))
	var cc := CenterContainer.new()
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(cc)
	cc.add_child(row)
	b.add_child(cc)
	b.custom_minimum_size = Vector2(row.get_combined_minimum_size().x + 26, 40)
	b.pressed.connect(on_plus)
	return b

## A round icon button with a red dot when something waits there.
static func icon_button(kind: String, tip: String, cb: Callable, dot: bool = false) -> Control:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(42, 42)
	for st: String in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, UIKit.box(Color(0, 0, 0, 0.4 if st == "normal" else 0.7), Color(1, 1, 1, 0.12), 1, 21))
	var ic := Icon.make(kind, 24, UIKit.TEXT)
	UIKit.full(ic)
	b.add_child(ic)
	if dot:
		var d := Icon.make("dot", 12, UIKit.BAD)
		d.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		d.position = Vector2(-12, 0)
		b.add_child(d)
	b.pressed.connect(cb)
	return b

## A progress bar as the references' thin gold line.
static func bar(frac: float, c: Color = GOLD, h: int = 6) -> Control:
	var back := Panel.new()
	back.custom_minimum_size = Vector2(0, h)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_theme_stylebox_override("panel", UIKit.box(Color(1, 1, 1, 0.14), Color(0, 0, 0, 0), 0, h / 2))
	var fill := Panel.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_theme_stylebox_override("panel", UIKit.box(c, Color(0, 0, 0, 0), 0, h / 2))
	fill.anchor_bottom = 1.0
	fill.anchor_right = clampf(frac, 0.0, 1.0)
	back.add_child(fill)
	return back

## The green behind something done (a rival beaten).
const GOOD_BG := Color(0.12, 0.55, 0.3, 0.95)

## A row of stars earned of a race (0..3): the career's objectives.
static func stars(n: int, of: int = 3, size: int = 18) -> HBoxContainer:
	var row := UIW.hbox(2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in of:
		row.add_child(Icon.make("star", size, GOLD if i < n else Color(1, 1, 1, 0.22)))
	return row

## A row of trophies earned of a race (0..3).
static func trophies(n: int, of: int = 3, size: int = 18) -> HBoxContainer:
	var row := UIW.hbox(2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in of:
		row.add_child(Icon.make("trophy", size, GOLD if i < n else Color(1, 1, 1, 0.22)))
	return row

## What was just won, in a window: a tile each, one after the other. lines: the words, or [icon or picture
## (MobileKit.icon), words]; `picture` over them (a chest: it shakes, then the tiles come out of it); `then` once closed.
static func reward_popup(app: App, title: String, lines: Array, picture: String = "", then: Callable = Callable()) -> void:
	var m := MobileKit.modal(app, title, then, 24.0 + 11.0 * mini(3, lines.size()) if lines.size() > 1 else 34.0, "reward")
	var b: VBoxContainer = m.body
	var wait := 0.1
	if picture != "":
		# a chest is the flight case (ui/menu): shut while it shakes, open as it pops
		var chest := picture == "chest"
		var pic := MobileKit.picture("chest_closed", 11.0, 9.4) if chest else MobileKit.icon(picture, 9.0)
		pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.add_child(pic)
		wait = 0.55
		pic.offset_transform_enabled = true
		pic.offset_transform_pivot_ratio = Vector2(0.5, 0.8)
		MobileKit.wake(2000)
		var t := pic.create_tween()
		for i in 6:
			t.tween_property(pic, "offset_transform_rotation", 0.09 * (1 if i % 2 == 0 else -1), 0.06)
		t.tween_property(pic, "offset_transform_rotation", 0.0, 0.05)
		if chest:
			t.tween_callback(func() -> void: pic.texture = MobileKit.load_menu("chest_open"))
		t.tween_property(pic, "offset_transform_scale", Vector2(1.18, 1.18), 0.1).set_ease(Tween.EASE_OUT)
		t.tween_property(pic, "offset_transform_scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var row := MobileKit.hbox(0.8)
	for i in lines.size():
		var kind := str(lines[i][0]) if lines[i] is Array else "gift"
		var words := str(lines[i][1]) if lines[i] is Array else str(lines[i])
		var ic := MobileKit.icon(kind, 4.4, MobileKit.GO)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var l := MobileKit.wrap(MobileKit.text(words, 1.5, Color.WHITE, 700))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var tile := MobileKit.panel(MobileKit.col([ic, l], 0.6), Vector2(1.0, 1.2), Color(1, 1, 1, 0.08), 1.0)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(MobileKit.enter(tile, "in", wait + i * 0.1))
	b.add_child(row)
	b.add_child(UIW.default_focus(MobileKit.btn(I18n.t("Collect"), "go", m.close)))
	UIW.focus_first.call_deferred(b)

## The phone's icons (the user, 2026-11-24: "avoid CSS-created things": they were circles and lines drawn in code):
## the symbols are Phosphor's (MIT; assets_static/ui/icons, white, tinted with the icon's colour), the rewards are
## rendered pictures (assets_static/ui/rewards: tests/reward_icons.gd), in full colour when the icon's colour is opaque
## and grey and faded when it is not (a goal not reached, a reward claimed). Only the notification dot is drawn.
class Icon:
	extends Control
	const PICTURES := ["coin", "credit", "chest", "gift", "trophy", "blueprint"]
	## below this opacity a picture is shown greyed out
	const DIM_ALPHA := 0.9
	static var _grey: ShaderMaterial

	## (changed on screen, e.g. the race objective's tick: its texture is loaded again then)
	var kind := "":
		set(v):
			kind = v
			if is_node_ready():
				_load()
	var colour := Color.WHITE
	## the drawn size; centred in whatever rect the icon is given
	var px := 24.0
	var _tex: Texture2D

	static func make(k: String, size: int, c: Color) -> Icon:
		var i := Icon.new()
		i.kind = k
		i.colour = c
		i.px = size
		i.custom_minimum_size = Vector2(size, size)
		i.size = Vector2(size, size)
		i.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return i

	func _init() -> void:
		# the pictures are 256-384 px, drawn at 18-56: their mipmaps keep them smooth
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	# the texture loaded before the first draw: one loaded inside _draw() was drawn as a plain white square (measured
	# 2026-11-30: every icon whose texture was not already loaded elsewhere)
	func _ready() -> void:
		_load()

	func _load() -> void:
		_tex = null if kind == "dot" else _texture(kind)
		queue_redraw()

	## A rendered picture (the rewards, the rivals' helmets "helmet_<cup>"), not a tinted symbol.
	static func is_picture(k: String) -> bool:
		return PICTURES.has(k) or k.begins_with("helmet_")

	static func _texture(k: String) -> Texture2D:
		var path := ("res://assets_static/ui/rewards/%s.png" if is_picture(k) else "res://assets_static/ui/icons/%s.svg") % k
		return load(path) as Texture2D if ResourceLoader.exists(path) else null

	func _draw() -> void:
		var s := minf(px, minf(size.x, size.y))
		var r := Rect2((size - Vector2(s, s)) * 0.5, Vector2(s, s))
		if kind == "dot":
			draw_circle(r.get_center(), s * 0.5, colour)
			return
		var tex := _tex
		if tex == null:
			return
		if not is_picture(kind):
			draw_texture_rect(tex, r, false, colour)
			return
		var dim := colour.a < DIM_ALPHA
		material = _grey_material() if dim else null
		draw_texture_rect(tex, r, false, Color(1, 1, 1, clampf(colour.a * 2.0, 0.3, 0.7)) if dim else Color.WHITE)

	static func _grey_material() -> ShaderMaterial:
		if _grey == null:
			var sh := Shader.new()
			sh.code = "shader_type canvas_item;\n// COLOR arrives as the texture times the modulate\nvoid fragment() {\n\tvec4 c = COLOR;\n\tCOLOR = vec4(vec3(dot(c.rgb, vec3(0.3, 0.59, 0.11))), c.a);\n}\n"
			_grey = ShaderMaterial.new()
			_grey.shader = sh
		return _grey
