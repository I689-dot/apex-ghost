class_name MobileUI
extends RefCounted
## What is left of the first phone menus' building blocks (2026-11; the menus are MobileKit's since 2026-12-20): whether
## the phone layout is on, the loading screen's tips, the reward window, the reward and symbol icons, and two colours
## the race's own phone layers use (RaceObjective, SocialUI).

const GOLD := Color("f5c542")
const PURPLE := Color("7b3fe4")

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
