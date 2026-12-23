class_name MobileKit
extends RefCounted
## The phone menus' building blocks (the user, 2026-12-20: the new menu, after the prototype they approved): the
## measure, the fonts (Saira, its width and weight by variation), the colours, and every button, tag, card and bar the
## mobile screens are made of. A screen is laid out in rem (39 to the screen's height, at least 76 to its width), so it
## looks the same on every phone, and whatever can be pressed is a Tap: it answers the finger at once (it squashes,
## flashes, ticks), before the page it opens is there.
##
## Conventions: yellow is the screen's main action, green spends or buys, white is a plain action, a red dot waits.

const INK := Color("111216")
const PANEL := Color(0.067, 0.071, 0.086, 0.86)
const PANEL2 := Color("1d1f25")
## A dark button: lighter than the panels and windows it stands on.
const DARK := Color("2b2e37")
const SOFT := Color("b9bec8")
const GO := Color("ffd21f")
const BUY := Color("2fd66b")
const HOT := Color("ff3b30")
const OFF := Color("34373f")
const BLUEPRINT := Color("5ab0ff")
const RARITY := {"common": Color("4fbf5a"), "rare": Color("3b8df0"), "epic": Color("a45af0"), "legendary": Color("f0a21b")}
## The screens' side margin and the top of what is under the top bar (rem).
const PAD := 2.4
const TOP := 6.5

## One rem in the menu's units (measure()).
static var rem := 12.25
## The screen in rem.
static var screen := Vector2(88.0, 39.0)

static var _fonts := {}
static var _wake_until := 0
static var _tick_at := 0
## Where the last button pressed is: what it won flies from there (earn).
static var press_at := Vector2.ZERO

# ---------------------------------------------------------------- measure ---

## The rem for this window, taken before each screen is built. From the window and the menus' own scale
## (App._apply_ui_scale sets it a frame later when a race ends), not from the viewport's size of the moment. `enlarged`
## false: the race's own scale (its loading screen: menus are enlarged on a touch screen, a race is not).
static func measure(app: App, enlarged: bool = true) -> void:
	var win := Vector2(DisplayServer.window_get_size())
	var size := app.get_viewport().get_visible_rect().size
	if win.x > 1.0 and win.y > 1.0 and DisplayServer.get_name() != "headless":
		# (a PC's canvas follows its interface size, 1600 x 900 by default: Graphics.UI_CANVAS; a phone's is the project's)
		var canvas := Vector2(app.get_window().content_scale_size)
		if canvas.x < 1.0 or canvas.y < 1.0:
			canvas = Vector2(1280, 720)
		size = win / (minf(win.x / canvas.x, win.y / canvas.y) * UIKit.ui_scale())
		if not enlarged:
			size *= UIKit.ui_scale()
	measure_view(size)

## The rem for a canvas of this size (a race's own, where nothing is enlarged: the phone's pit menu).
static func measure_view(size: Vector2) -> void:
	rem = minf(size.y / 39.0, size.x / 76.0)
	screen = size / rem

static func r(n: float) -> float:
	return n * rem

static func v(x: float, y: float) -> Vector2:
	return Vector2(x, y) * rem

# ------------------------------------------------------------------ type ---

## Saira at a weight (100-900), upright or italic, at a width (50-125 %).
static func font(weight: int = 600, italic: bool = false, width: int = 100) -> Font:
	var key := "%d%s%d" % [weight, "i" if italic else "", width]
	if not _fonts.has(key):
		var f := FontVariation.new()
		f.base_font = load("res://assets_static/fonts/Saira%s.ttf" % ("-Italic" if italic else "")) as Font
		var ts := TextServerManager.get_primary_interface()
		f.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): width}
		_fonts[key] = f
	return _fonts[key]

static func text(t: String, size: float = 1.4, c: Color = Color.WHITE, weight: int = 600) -> Label:
	return _label(t, size, c, font(weight))

## A title: the heavy wide italic.
static func title(t: String, size: float = 2.2, c: Color = Color.WHITE, weight: int = 900) -> Label:
	var l := _label(t, size, c, font(weight, true, 118))
	l.add_theme_constant_override("line_spacing", roundi(-r(size * 0.28)))
	return l

## The size (rem) a title takes to be at most `width` wide, `size` when it fits.
static func fit(t: String, size: float, width: float) -> float:
	return minf(size, width / maxf(0.01, font(900, true, 118).get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0))

static func _label(t: String, size: float, c: Color, f: Font) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", roundi(r(size)))
	l.add_theme_color_override("font_color", c)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## The label wraps at this width (rem), or fills its container's (0).
static func wrap(l: Label, width: float = 0.0) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# (Saira's lines stand 1.57 apart: the prototype's 1.3)
	if not l.has_theme_constant_override("line_spacing"):
		l.add_theme_constant_override("line_spacing", -roundi(l.get_theme_font_size("font_size") * 0.25))
	if width > 0.0:
		l.custom_minimum_size.x = r(width)
	return l

## The label is cut with "…" instead of asking for its whole width.
static func trim(l: Label) -> Label:
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

## Black or white, whichever reads on `bg`.
static func on(bg: Color) -> Color:
	return INK if bg.get_luminance() > 0.45 else Color.WHITE

# ----------------------------------------------------------------- boxes ---

static func box(c: Color, radius: float = 0.8, pad: Vector2 = Vector2.ZERO, border: float = 0.0, edge: Color = Color.WHITE) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(roundi(r(radius)))
	s.set_border_width_all(roundi(r(border)))
	s.border_color = edge
	s.content_margin_left = r(pad.x)
	s.content_margin_right = r(pad.x)
	s.content_margin_top = r(pad.y)
	s.content_margin_bottom = r(pad.y)
	return s

static func panel(child: Control = null, pad: Vector2 = Vector2(1.4, 1.2), c: Color = PANEL, radius: float = 1.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(c, radius, pad))
	if child != null:
		p.add_child(child)
	return p

static func hbox(gap: float = 0.8) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", roundi(r(gap)))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

static func vbox(gap: float = 0.8) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", roundi(r(gap)))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

static func row(children: Array, gap: float = 0.8) -> HBoxContainer:
	return _fill(hbox(gap), children) as HBoxContainer

static func col(children: Array, gap: float = 0.8) -> VBoxContainer:
	return _fill(vbox(gap), children) as VBoxContainer

static func _fill(b: BoxContainer, children: Array) -> BoxContainer:
	for c: Control in children:
		if c is Label or c is TextureRect or c is MobileUI.Icon:
			c.size_flags_vertical = Control.SIZE_SHRINK_CENTER if b is HBoxContainer else c.size_flags_vertical
		b.add_child(c)
	return b

## Empty room that takes what is left.
static func gap() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func pad(child: Control, left: float, top: float, right: float, bottom: float) -> MarginContainer:
	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for e: Array in [["left", left], ["top", top], ["right", right], ["bottom", bottom]]:
		m.add_theme_constant_override("margin_" + str(e[0]), roundi(r(e[1])))
	m.add_child(child)
	return m

## Fixes a control's size (rem; 0: its own).
static func sized(c: Control, w: float, h: float = 0.0) -> Control:
	c.custom_minimum_size = v(w, h)
	return c

## Puts a control on a page at a distance (rem) from a corner or an edge: "tl", "tr", "bl", "br"; it takes the size it
## needs, growing away from that corner.
static func pin(page: Control, c: Control, corner: String, x: float, y: float) -> Control:
	var right := corner.ends_with("r")
	var bottom := corner.begins_with("b")
	c.anchor_left = 1.0 if right else 0.0
	c.anchor_right = c.anchor_left
	c.anchor_top = 1.0 if bottom else 0.0
	c.anchor_bottom = c.anchor_top
	c.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	c.offset_left = r(-x if right else x)
	c.offset_right = c.offset_left
	c.offset_top = r(-y if bottom else y)
	c.offset_bottom = c.offset_top
	page.add_child(c)
	return c

## Puts a control on a page filling it but for these margins (rem).
static func inset(page: Control, c: Control, left: float, top: float, right: float, bottom: float) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = r(left)
	c.offset_top = r(top)
	c.offset_right = -r(right)
	c.offset_bottom = -r(bottom)
	page.add_child(c)
	return c

# ---------------------------------------------------------------- pictures ---

## An icon of the phone menus (Phosphor, fill): icons/m. A reward's picture ("coin", "credit", "blueprint"...) as well.
const PICTURES := ["coin", "credit", "blueprint", "chest"]

static func icon(kind: String, size: float = 1.8, c: Color = Color.WHITE) -> TextureRect:
	var path := "res://assets_static/ui/icons/m/%s.svg" % kind
	var picture := PICTURES.has(kind) or not ResourceLoader.exists(path)
	if picture:
		path = "res://assets_static/ui/rewards/%s.png" % kind
	var t := _tex(load(path) as Texture2D if ResourceLoader.exists(path) else null, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	t.custom_minimum_size = v(size, size)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not picture:
		t.self_modulate = c
	return t

## A picture of assets_static/ui/menu, whole.
static func picture(file: String, w: float = 0.0, h: float = 0.0) -> TextureRect:
	var t := _tex(load_menu(file), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	t.custom_minimum_size = v(w, h)
	return t

static func flag(cc: String, h: float = 1.4) -> TextureRect:
	var path := "res://assets_static/flags/%s.png" % cc.to_lower()
	var t := _tex(load(path) as Texture2D if cc != "" and ResourceLoader.exists(path) else null, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	t.custom_minimum_size = v(h * 1.5 if t.texture != null else 0.0, h)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return t

static func load_menu(file: String) -> Texture2D:
	var path := "res://assets_static/ui/menu/%s.webp" % file
	return load(path) as Texture2D if ResourceLoader.exists(path) else null

## A circuit's picture, for any layout id.
static func circuit(id: String) -> String:
	return "c_" + id

## Where the car is in a circuit's picture (a share of its width): kept in view when it is cropped upright.
const FOCUS := {"nurburgring_gp_2022": 0.555, "spa": 0.585, "zandvoort": 0.515, "silverstone": 0.53,
	"shanghai": 0.47, "barcelona": 0.5, "valle_serena": 0.5, "monza": 0.455, "imola": 0.47, "suzuka": 0.53, "albert_park": 0.515, "interlagos": 0.525}

static func _tex(t: Texture2D, stretch: TextureRect.StretchMode) -> TextureRect:
	var i := TextureRect.new()
	i.texture = t
	i.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	i.stretch_mode = stretch
	i.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return i

## A photo covering its parent, cropped round a point of it (shares of its width and height).
class Cover:
	extends Control
	var tex: Texture2D
	var focus := Vector2(0.5, 0.5)
	## the share of the height the picture takes, from the top (the rest stays the card's colour)
	var part := 1.0

	func _init(t: Texture2D, f: Vector2 = Vector2(0.5, 0.5), share: float = 1.0) -> void:
		tex = t
		focus = f
		part = share
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		if tex == null or size.x <= 0.0 or size.y <= 0.0:
			return
		var to := Vector2(size.x, size.y * part)
		var ts := tex.get_size()
		var cut := to / maxf(to.x / ts.x, to.y / ts.y)
		draw_texture_rect_region(tex, Rect2(Vector2.ZERO, to), Rect2((ts * focus - cut * 0.5).clamp(Vector2.ZERO, ts - cut), cut))

static var _shades := {}

## A dark gradient over a photo: [offset, alpha] stops from the bottom up ("up") or from the left ("right").
static func shade(stops: Array, dir: String = "up", c: Color = INK) -> TextureRect:
	var key := "%s%s%s" % [stops, dir, c]
	if not _shades.has(key):
		var g := Gradient.new()
		g.offsets = PackedFloat32Array(stops.map(func(s: Array) -> float: return s[0]))
		g.colors = PackedColorArray(stops.map(func(s: Array) -> Color: return Color(c, s[1])))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.width = 4 if dir == "up" else 128
		t.height = 128 if dir == "up" else 4
		t.fill_from = Vector2(0, 1) if dir == "up" else Vector2.ZERO
		t.fill_to = Vector2.ZERO if dir == "up" else Vector2(1, 0)
		_shades[key] = t
	var i := _tex(_shades[key], TextureRect.STRETCH_SCALE)
	UIKit.full(i)
	return i

## A light behind something: `inner` at a point of the box (shares of it; a card's middle), `outer` from `reach` on.
static func glow(inner: Color, outer: Color, at: Vector2 = Vector2(0.5, 0.42), reach: float = 0.56) -> TextureRect:
	var key := "glow%s%s%s%s" % [inner, outer, at, reach]
	if not _shades.has(key):
		var g := Gradient.new()
		g.set_color(0, inner)
		g.set_color(1, outer)
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = at
		t.fill_to = at + Vector2(0.0, reach)
		_shades[key] = t
	var i := _tex(_shades[key], TextureRect.STRETCH_SCALE)
	UIKit.full(i)
	return i

# ------------------------------------------------------------------- press ---

## Whatever can be pressed. It answers on the way down: it squashes and flashes, a light tick under the finger; let go,
## it springs back. The page it opens may take a frame or two, the answer never does (the user, 2026-12-20: "you dont
## get any feedback that you just clicked").
class Tap:
	extends Button
	## what is in it
	var body := MarginContainer.new()
	## the size it has at least (its content can ask for more)
	var base := Vector2.ZERO

	func _init(look: StyleBox, content: Control = null, min_size: Vector2 = Vector2.ZERO) -> void:
		focus_mode = Control.FOCUS_ALL
		base = min_size
		for st: String in ["normal", "hover", "pressed", "hover_pressed"]:
			add_theme_stylebox_override(st, look)
		add_theme_stylebox_override("focus", MobileKit.ring(look))
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UIKit.full(body)
		add_child(body)
		if content != null:
			body.add_child(content)
		if look is StyleBoxFlat:
			for e: String in ["left", "top", "right", "bottom"]:
				body.add_theme_constant_override("margin_" + e, roundi((look as StyleBoxFlat).get("content_margin_" + e)))
		body.minimum_size_changed.connect(_fit)
		_fit()
		MobileKit.feel(self, look)

	func _fit() -> void:
		custom_minimum_size = base.max(body.get_combined_minimum_size())

	## Its look changed after it was made (a tab lit, a card chosen).
	func look(s: StyleBox) -> void:
		for st: String in ["normal", "hover", "pressed", "hover_pressed"]:
			add_theme_stylebox_override(st, s)

	func off(value: bool) -> Tap:
		disabled = value
		return self

## Gives any button the answer to a press (Tap has it; App gives it to every other button of the phone's menus).
static func feel(b: BaseButton, look: StyleBox = null) -> void:
	if b.has_meta("feel"):
		return
	b.set_meta("feel", true)
	b.button_down.connect(_press_down.bind(b, look))
	b.button_up.connect(_press_up.bind(b))

const PRESS_SCALE := 0.94
const PRESS_S := 0.06
const SPRING_S := 0.28

static func _press_down(b: BaseButton, look: StyleBox) -> void:
	wake()
	tick()
	press_at = b.get_global_rect().get_center()
	b.offset_transform_enabled = true
	b.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
	# a wide button squashes by the same few pixels as a small one
	var k := maxf(PRESS_SCALE, 1.0 - r(0.9) / maxf(1.0, maxf(b.size.x, b.size.y)))
	_press_tween(b).tween_property(b, "offset_transform_scale", Vector2(k, k), PRESS_S).set_ease(Tween.EASE_OUT)
	var f := Panel.new()
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := look.duplicate() as StyleBoxFlat if look is StyleBoxFlat else box(Color.WHITE, 0.6)
	# a light flash on a dark button, a dark one on a white, yellow or green one
	var bright := look is StyleBoxFlat and s.bg_color.a > 0.5 and s.bg_color.get_luminance() > 0.5
	s.bg_color = Color(0, 0, 0, 0.2) if bright else Color(1, 1, 1, 0.42)
	s.set_border_width_all(0)
	f.add_theme_stylebox_override("panel", s)
	UIKit.full(f)
	b.add_child(f, false, Node.INTERNAL_MODE_BACK)
	f.create_tween().tween_property(f, "modulate:a", 0.0, 0.32).set_ease(Tween.EASE_IN).finished.connect(f.queue_free)

static func _press_up(b: BaseButton) -> void:
	wake()
	_press_tween(b).tween_property(b, "offset_transform_scale", Vector2.ONE, SPRING_S).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

static func _press_tween(b: BaseButton) -> Tween:
	if b.has_meta("press_tween"):
		(b.get_meta("press_tween") as Tween).kill()
	var t := b.create_tween()
	b.set_meta("press_tween", t)
	return t

## The tick under the finger (the player's Haptics setting).
static func tick(ms: int = 10) -> void:
	if OS.has_feature("mobile") and TouchPrefs.get_pref("haptics") and Time.get_ticks_msec() - _tick_at > 40:
		_tick_at = Time.get_ticks_msec()
		Input.vibrate_handheld(ms)

## The focus ring the pad and the keyboard see, in the button's own shape.
static func ring(look: StyleBox) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	if look is StyleBoxFlat:
		var l := look as StyleBoxFlat
		s.set_corner_radius_all(l.corner_radius_top_left)
		s.skew = l.skew
	s.bg_color = Color(1, 1, 1, 0.0)
	s.border_color = Color.WHITE
	s.set_border_width_all(roundi(r(0.25)))
	s.set_expand_margin_all(r(0.35))
	return s

# ---------------------------------------------------------------- motion ---

## Something moves on the menu: it is drawn at the display's rate for a while (App._apply_frame_cap; at rest a phone's
## menus draw at 30 to save the battery).
static func wake(ms: int = 1200) -> void:
	_wake_until = maxi(_wake_until, Time.get_ticks_msec() + ms)

static func lively() -> bool:
	return Time.get_ticks_msec() < _wake_until

## A part of a page comes in: from the left, the right, below ("l", "r", "b") or growing ("in").
static func enter(c: Control, from: String, delay: float = 0.0) -> Control:
	var by := r(4.0)
	c.offset_transform_enabled = true
	c.offset_transform_visual_only = true
	c.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
	c.modulate.a = 0.0
	if from == "in":
		c.offset_transform_scale = Vector2(0.92, 0.92)
	else:
		c.offset_transform_position = {"l": Vector2(-by, 0), "r": Vector2(by, 0), "b": Vector2(0, by)}[from]
	var go := func() -> void:
		wake()
		var t := c.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.tween_property(c, "modulate:a", 1.0, 0.2).set_delay(delay)
		t.tween_property(c, "offset_transform_position", Vector2.ZERO, 0.36).set_delay(delay)
		t.tween_property(c, "offset_transform_scale", Vector2.ONE, 0.36).set_delay(delay)
	if c.is_inside_tree():
		go.call()
	else:
		c.tree_entered.connect(go, CONNECT_ONE_SHOT)
	return c

## A part of a page drawn again in its place (the panel of another car, another tab's choices): the new one slides in
## under the finger, quicker than a page; the keys' and the pad's focus stays on the same control, or goes to the first
## one of the new part.
static func swap(host: Control, c: Control, slide: bool = true) -> void:
	var f := host.get_viewport().gui_get_focus_owner() if host.is_inside_tree() else null
	var hidden := f != null and not f.has_focus(true)
	var path := PackedInt32Array()
	var focused := f != null and host.is_ancestor_of(f)
	if focused:
		var n: Node = f
		while n.get_parent() != host:
			path.insert(0, n.get_index())
			n = n.get_parent()
	for o: Control in host.get_children():
		o.visible = false
		o.queue_free()
	host.add_child(c)
	if focused:
		var to: Node = c
		for i in path:
			to = to.get_child(i) if to != null and i < to.get_child_count() else null
		if to is Control and (to as Control).focus_mode != Control.FOCUS_NONE and not (to is BaseButton and (to as BaseButton).disabled):
			(to as Control).grab_focus(hidden)
		else:
			UIW.focus_first(c)
	if not slide or not c.is_inside_tree():
		return
	wake()
	c.modulate.a = 0.0
	c.offset_transform_enabled = true
	c.offset_transform_visual_only = true
	c.offset_transform_position = Vector2(r(1.6), 0.0)
	var t := c.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(c, "modulate:a", 1.0, 0.14)
	t.tween_property(c, "offset_transform_position", Vector2.ZERO, 0.22)

## The page being left: it stays a moment under the new one, fading back, its buttons dead.
static func leave(page: Control, holder: Control) -> void:
	page.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	page.reparent(holder, false)
	page.offset_transform_enabled = true
	page.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
	wake()
	var t := page.create_tween().set_parallel().set_ease(Tween.EASE_OUT)
	t.tween_property(page, "modulate:a", 0.0, 0.16)
	t.tween_property(page, "offset_transform_scale", Vector2(0.97, 0.97), 0.16)
	t.finished.connect(page.queue_free)

## A number that counts up to its value.
static func count(l: Label, from: int, to: int, s: float = 0.7) -> void:
	wake(int(s * 1000.0) + 200)
	l.create_tween().tween_method(func(n: float) -> void: l.text = StoreScreen.fmt(roundi(n)), float(from), float(to), s).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## The top bar's credits count from what they were to what they are (something was bought without leaving the page).
static func recount(app: App, from: int) -> void:
	for w: Node in app.get_tree().get_nodes_in_group("wallet_credit"):
		if not w.is_queued_for_deletion() and app.ui.is_ancestor_of(w):
			count(w.find_children("*", "Label", true, false)[0] as Label, from, Progression.credits())

## What was just won flies from where it was claimed to the wallet (top_bar's credits or coins).
static func fly(app: App, kind: String, from: Vector2, n: int = 12) -> void:
	var to := v(screen.x - 22.0, 3.0)
	for w: Node in app.get_tree().get_nodes_in_group("wallet_" + kind):
		if (w as Control).is_visible_in_tree():
			to = (w as Control).get_global_rect().get_center()
	wake(1800)
	for i in n:
		var c := icon(kind, 3.0)
		c.size = v(3.0, 3.0)
		c.position = from - c.size * 0.5
		c.pivot_offset = c.size * 0.5
		c.scale = Vector2.ZERO
		app.overlay_layer.add_child(c)
		var out := from - c.size * 0.5 + Vector2(randf_range(-1.0, 1.0) * r(8.0), -r(randf_range(1.5, 7.0)))
		var t := c.create_tween()
		t.tween_interval(i * 0.03)
		t.tween_property(c, "position", out, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.parallel().tween_property(c, "scale", Vector2(1.1, 1.1), 0.2)
		t.tween_property(c, "position", to - c.size * 0.5, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		t.parallel().tween_property(c, "scale", Vector2(0.5, 0.5), 0.42)
		t.finished.connect(c.queue_free)

## Something won that has no wallet (pass XP, blueprints, a chest, a paint): its icon and words pop up where it was
## claimed, rise and fade (1.3 s, over the page: nothing waits for it). `delay`: one after the other.
static func pop(app: App, kind: String, from: Vector2, words: String, delay: float = 0.0) -> void:
	var chip := panel(row([icon(kind, 2.4, GO), text(words, 1.4, Color.WHITE, 800)], 0.6), Vector2(1.0, 0.5), Color(INK, 0.92), 0.8)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.modulate.a = 0.0
	app.overlay_layer.add_child(chip)
	chip.reset_size()
	chip.pivot_offset = chip.size * 0.5
	# on the screen whatever the place pressed (a button at the edge)
	var at := Vector2(clampf(from.x - chip.size.x * 0.5, r(0.5), screen.x * rem - chip.size.x - r(0.5)), clampf(from.y - chip.size.y - r(1.0), r(4.0), screen.y * rem - chip.size.y))
	chip.position = at
	chip.scale = Vector2(0.6, 0.6)
	wake(int((delay + 1.4) * 1000.0))
	var t := chip.create_tween()
	t.tween_interval(delay)
	t.tween_property(chip, "modulate:a", 1.0, 0.12)
	t.parallel().tween_property(chip, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_interval(0.5)
	t.tween_property(chip, "position:y", at.y - r(4.0), 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	t.parallel().tween_property(chip, "modulate:a", 0.0, 0.55)
	t.finished.connect(chip.queue_free)

# --------------------------------------------------------------- buttons ---

## A plain button: "white", "dark", "go" (yellow), "buy" (green). A green one spends: a double tap's second press does
## not (UIW.spend); the others rest the prices of what they open (UIW.rest_spending).
static func btn(t: String, kind: String, cb: Callable, opts: Dictionary = {}) -> Tap:
	var bg: Color = {"white": Color.WHITE, "dark": DARK, "go": GO, "buy": BUY}[kind]
	var fg := Color.WHITE if kind == "dark" else INK
	var parts: Array = []
	if opts.has("icon"):
		parts.append(icon(opts.icon, 1.9, fg))
	if t != "":
		parts.append(text(t, float(opts.get("size", 1.6)), fg, 800))
	if opts.has("price"):
		parts.append(icon(str(opts.get("currency", "credit")), 2.2, fg))
		parts.append(text(str(opts.price), float(opts.get("size", 1.6)), fg, 800))
	var h := row(parts, 0.7)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var b := Tap.new(box(bg, 0.7, Vector2(1.5, 0.0)), h, v(float(opts.get("w", 0.0)), float(opts.get("h", 4.4))))
	b.add_theme_stylebox_override("disabled", box(OFF, 0.7))
	# (its own height beside something taller, not stretched to it)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = str(opts.get("tip", ""))
	if kind == "buy":
		b.pressed.connect(UIW.spend(cb))
	elif cb.is_valid():
		b.pressed.connect(cb)
		b.pressed.connect(UIW.rest_spending)
	return b

## The screen's main action: yellow, slanted, its words in the title face.
static func go_button(t: String, cb: Callable, w: float = 24.0, h: float = 6.0, size: float = 3.0) -> Tap:
	var s := box(GO, 0.8)
	s.skew = Vector2(0.2, 0.0)
	var l := title(t, size, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var b := Tap.new(s, l, v(w, h))
	var d := box(Color("8f939c"), 0.8)
	d.skew = s.skew
	b.add_theme_stylebox_override("disabled", d)
	b.pressed.connect(cb)
	b.pressed.connect(UIW.rest_spending)
	return UIW.default_focus(b) as Tap

## A square icon button, with a red dot when something waits.
static func square(kind: String, tip: String, cb: Callable, dot: bool = false, c: Color = PANEL, fg: Color = Color.WHITE) -> Tap:
	var i := icon(kind, 2.0, fg)
	i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var b := Tap.new(box(c, 0.7), i, v(4.2, 3.9))
	b.tooltip_text = tip
	b.pressed.connect(cb)
	b.pressed.connect(UIW.rest_spending)
	if dot:
		red_dot(b)
	return b

static func red_dot(b: Control, x: float = 0.0, y: float = 0.0) -> void:
	var d := Panel.new()
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d.add_theme_stylebox_override("panel", box(HOT, 0.6, Vector2.ZERO, 0.2, INK))
	d.size = v(1.2, 1.2)
	d.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	d.offset_left = r(-0.9 - x)
	d.offset_right = r(0.3 - x)
	d.offset_top = r(-0.3 + y)
	d.offset_bottom = r(0.9 + y)
	b.add_child(d)

## A label on a coloured tab.
static func tag(t: String, bg: Color = INK, fg: Color = Color.WHITE, icon_kind: String = "") -> PanelContainer:
	var parts: Array = []
	if icon_kind != "":
		parts.append(icon(icon_kind, 1.4, fg))
	parts.append(text(t, 1.25, fg, 800))
	var p := panel(row(parts, 0.45), Vector2(0.8, 0.2), bg, 0.5)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p

static func rarity_tag(id: String) -> PanelContainer:
	var k := Garage.rarity(id)
	return tag(I18n.t(Garage.RARITY_NAME[k]), RARITY[k])

## A car's rating, its career parts included.
static func rating(id: String) -> int:
	var c := CarsDb.by_id(id)
	return 0 if c.is_empty() else int(Garage.stats(c).pr) + Garage.upgrade_pr(id)

## A progress bar; its fill grows to its place.
static func bar(share: float, c: Color = Color.WHITE, h: float = 0.5) -> Control:
	var back := Panel.new()
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.custom_minimum_size = v(0.0, h)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.add_theme_stylebox_override("panel", box(Color(1, 1, 1, 0.18), h * 0.5))
	var f := Panel.new()
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	f.add_theme_stylebox_override("panel", box(c, h * 0.5))
	f.anchor_bottom = 1.0
	back.add_child(f)
	var to := clampf(share, 0.0, 1.0)
	back.tree_entered.connect(func() -> void:
		f.create_tween().tween_property(f, "anchor_right", to, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT), CONNECT_ONE_SHOT)
	return back

## Slanted pips: `n` lit of `of`, the others in `rest`.
static func pips(n: int, of: int, w: float = 0.0, h: float = 0.7, lit: Color = GO, rest: Color = Color(1, 1, 1, 0.2)) -> HBoxContainer:
	var b := hbox(0.4)
	for i in of:
		var p := Panel.new()
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.custom_minimum_size = v(w, h)
		if w <= 0.0:
			p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var s := box(lit if i < n else rest, 0.2)
		s.skew = Vector2(0.25, 0.0)
		p.add_theme_stylebox_override("panel", s)
		b.add_child(p)
	return b

static func stars(n: int, size: float = 1.6, of: int = 3) -> HBoxContainer:
	var b := hbox(0.2)
	for i in of:
		b.add_child(icon("star", size, GO if i < n else Color("5c616c")))
	return b

## A row of choices, the chosen one white. items: [key, words] or [key, words, icon].
static func tabs(items: Array, current: Variant, pick: Callable, size: float = 1.3) -> PanelContainer:
	var h := hbox(0.3)
	for it: Array in items:
		var lit: bool = it[0] == current
		var fg := INK if lit else SOFT
		var parts: Array = []
		if it.size() > 2 and str(it[2]) != "":
			parts.append(icon(it[2], 1.6, fg))
		if str(it[1]) != "":
			parts.append(text(it[1], size, fg, 700))
		var rr := row(parts, 0.6)
		rr.alignment = BoxContainer.ALIGNMENT_CENTER
		var b := Tap.new(box(Color.WHITE if lit else Color(1, 1, 1, 0), 0.6, Vector2(1.15, 0.0)), rr, v(0.0, 3.7))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: Variant = it[0]
		b.pressed.connect(func() -> void: pick.call(key))
		b.pressed.connect(UIW.rest_spending)
		h.add_child(b)
	return panel(h, Vector2(0.4, 0.4), PANEL, 0.9)

## A column of sections, the chosen one white. items: [key, words, icon, (value or "dot")].
static func rail(items: Array, current: Variant, pick: Callable, w: float = 15.0, h: float = 4.3) -> PanelContainer:
	var c := vbox(0.3)
	for it: Array in items:
		var lit: bool = it[0] == current
		var fg := INK if lit else SOFT
		var parts: Array = [icon(it[2], 1.9, fg), trim(text(it[1], 1.4, fg, 700))]
		if it.size() > 3 and str(it[3]) != "" and str(it[3]) != "dot":
			parts.append(text(str(it[3]), 1.35, fg, 700))
		var b := Tap.new(box(Color.WHITE if lit else Color(1, 1, 1, 0), 0.7, Vector2(1.1, 0.0)), row(parts, 1.0), v(w, h))
		if it.size() > 3 and str(it[3]) == "dot":
			red_dot(b, 0.9, 1.0)
		var key: Variant = it[0]
		b.pressed.connect(func() -> void: pick.call(key))
		b.pressed.connect(UIW.rest_spending)
		c.add_child(b)
	return panel(c, Vector2(0.5, 0.5), PANEL, 1.0)

## A card that can be pressed: rounded, its picture cropped to it, a shade, the content over it. opts: photo (a file of
## ui/menu), focus (Vector2), part (the share of the height the photo takes), shade (stops, see shade()), dir,
## shade_color, color, glow ([a colour lit behind its middle, the one at its edges]), edge (a lit border's colour), pad (Vector2), radius.
static func card(content: Control, cb: Callable, opts: Dictionary = {}) -> Tap:
	var radius := float(opts.get("radius", 1.2))
	var b := Tap.new(box(Color(1, 1, 1, 0), radius), null, v(float(opts.get("w", 0.0)), float(opts.get("h", 0.0))))
	var inner := card_face(content, opts)
	UIKit.full(inner)
	b.body.add_child(inner)
	if cb.is_valid():
		b.pressed.connect(cb)
		b.pressed.connect(UIW.rest_spending)
	else:
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

## A card's face on its own (nothing to press; opts as card()).
static func card_face(content: Control, opts: Dictionary = {}) -> Control:
	var radius := float(opts.get("radius", 1.2))
	var root := MarginContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.custom_minimum_size = v(float(opts.get("w", 0.0)), float(opts.get("h", 0.0)))
	var clip := Panel.new()
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_theme_stylebox_override("panel", box(opts.get("color", PANEL2), radius))
	if opts.has("glow"):
		clip.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
		clip.add_child(glow(opts.glow[0], opts.glow[1]))
	if opts.has("photo"):
		clip.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
		clip.add_child(Cover.new(load_menu(opts.photo), opts.get("focus", Vector2(0.5, 0.5)), float(opts.get("part", 1.0))))
		clip.add_child(shade(opts.get("shade", [[0.0, 0.95], [0.2, 0.86], [0.55, 0.0]]), str(opts.get("dir", "up")), opts.get("shade_color", INK)))
	root.add_child(clip)
	if opts.has("edge"):
		var e := Panel.new()
		e.mouse_filter = Control.MOUSE_FILTER_IGNORE
		e.add_theme_stylebox_override("panel", box(Color(1, 1, 1, 0), radius, Vector2.ZERO, 0.3, opts.edge))
		root.add_child(e)
	var p: Vector2 = opts.get("pad", Vector2(1.3, 1.2))
	if content != null:
		root.add_child(pad(content, p.x, p.y, p.x, p.y))
	return root

## A strip that scrolls sideways under a finger.
static func strip(children: Array, gap_: float = 0.9) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	s.follow_focus = true
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var h := hbox(gap_)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c: Control in children:
		h.add_child(c)
	s.add_child(h)
	return s

## A list that scrolls up and down.
static func list(children: Array, gap_: float = 0.6) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	s.follow_focus = true
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var c := vbox(gap_)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for ch: Control in children:
		c.add_child(ch)
	s.add_child(c)
	return s

## Brings a child of a strip to its middle, once laid out.
static func centre_on(s: ScrollContainer, c: Control) -> void:
	# (by their ids: the strip may be drawn again, and gone, before the frame ends)
	var strip_id := s.get_instance_id()
	var child_id := c.get_instance_id()
	var go := func() -> void: _centre(strip_id, child_id)
	s.tree_entered.connect(func() -> void: s.get_tree().process_frame.connect(go, CONNECT_ONE_SHOT), CONNECT_ONE_SHOT)

static func _centre(strip_id: int, child_id: int) -> void:
	var s := instance_from_id(strip_id) as ScrollContainer
	var c := instance_from_id(child_id) as Control
	if s != null and c != null:
		s.scroll_horizontal = roundi(c.position.x + c.size.x * 0.5 - s.size.x * 0.5)

## A line to type in. A phone's keyboard takes half the screen: while it is up, what the line is on moves up until the
## line shows above it.
class Edit:
	extends LineEdit
	const GLIDE := 12.0
	## how far the page or the window is moved up, kept on it: two lines of a form share it
	const META := "typing_up"
	var _root: Control = null

	func _init(hint: String, most: int, size: float = 1.6) -> void:
		placeholder_text = hint
		max_length = most
		custom_minimum_size = MobileKit.v(0.0, 4.4)
		add_theme_font_override("font", MobileKit.font(700))
		add_theme_font_size_override("font_size", roundi(MobileKit.r(size)))
		add_theme_color_override("font_color", Color.WHITE)
		add_theme_color_override("font_placeholder_color", Color(1, 1, 1, 0.45))
		add_theme_stylebox_override("normal", MobileKit.box(Color(1, 1, 1, 0.1), 0.7, Vector2(1.2, 0.0)))
		add_theme_stylebox_override("focus", MobileKit.box(Color(1, 1, 1, 0.0), 0.7, Vector2(1.2, 0.0), 0.2, MobileKit.GO))
		set_process(false)
		focus_entered.connect(set_process.bind(true))

	func _ready() -> void:
		_root = self
		while _root.get_parent() is Control:
			_root = _root.get_parent() as Control

	func _exit_tree() -> void:
		if has_focus():
			_move(0.0)

	func _process(dt: float) -> void:
		var at := float(_root.get_meta(META, 0.0))
		var to := 0.0
		var keys := DisplayServer.virtual_keyboard_get_height() if has_focus() and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0
		if keys > 0:
			var view := get_viewport_rect().size.y
			var free := view * (1.0 - keys / maxf(1.0, DisplayServer.window_get_size().y))
			to = maxf(0.0, get_global_rect().end.y + at + MobileKit.r(1.2) - free)
		elif not has_focus() and get_viewport().gui_get_focus_owner() is Edit:
			set_process(false)
			return
		_move(to if absf(to - at) < 0.5 else lerpf(at, to, 1.0 - exp(-dt * GLIDE)))
		if at != to:
			MobileKit.wake(200)
		elif not has_focus():
			set_process(false)

	func _move(up: float) -> void:
		_root.set_meta(META, up)
		_root.offset_top = -up
		_root.offset_bottom = -up

# ------------------------------------------------------------------ pages ---

## An empty page over the studio: a finger on its bare parts reaches the car behind it.
static func page(app: App) -> Control:
	measure(app)
	var p := Control.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(p)
	return p

## A part of a page that is drawn again by itself (refill): a tab's contents, a list.
static func slot(p: Control) -> Control:
	var s := Control.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(s)
	p.add_child(s)
	return s

## Draws a slot again: `fill` pins its new contents on it. The pad's focus stays at the same place in it.
static func refill(s: Control, fill: Callable) -> void:
	var old := s.get_children()
	var path: Array[int] = []
	var ring_hidden := true
	var f := s.get_viewport().gui_get_focus_owner() if s.is_inside_tree() else null
	if f != null and s.is_ancestor_of(f):
		ring_hidden = not f.has_focus(true)
		var n: Node = f
		while n != s:
			path.push_front(n.get_index())
			n = n.get_parent()
	for c: Control in old:
		c.hide()
		c.queue_free()
	fill.call(s)
	if path.is_empty():
		return
	path[0] += old.size()
	var to: Node = s
	for i in path:
		to = to.get_child(mini(i, to.get_child_count() - 1)) if to.get_child_count() > 0 else to
	if to is Control and (to as Control).focus_mode != Control.FOCUS_NONE:
		(to as Control).grab_focus(ring_hidden)
	else:
		UIW.focus_first(s)

## The wallet: credits and coins; a tap opens the store there (credits: the offers that hold them).
static func wallet(app: App) -> HBoxContainer:
	var h := hbox(0.8)
	for k: Array in [["credit", Progression.credits(), "deals"], ["coin", StoreScreen.coins(), "coins"]]:
		var mark := icon("plus", 1.3, INK)
		mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var plus := panel(mark, Vector2.ZERO, BUY, 0.45)
		plus.custom_minimum_size = v(2.1, 2.1)
		plus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var b := Tap.new(box(PANEL, 0.7, Vector2(0.8, 0.0)), row([icon(k[0], 2.3), text(StoreScreen.fmt(k[1]), 1.5, Color.WHITE, 700), plus], 0.7), v(0.0, 3.9))
		b.add_to_group("wallet_" + str(k[0]))
		b.tooltip_text = I18n.t("Credits") if k[0] == "credit" else I18n.t("Coins")
		var cat: String = k[2]
		b.pressed.connect(func() -> void: MobileHome.open_store(app, cat))
		h.add_child(b)
	return h

static func _balance(kind: String) -> int:
	return Progression.credits() if kind == "credit" else StoreScreen.coins()

static func _wallet_labels(app: App, kind: String) -> Array:
	return app.get_tree().get_nodes_in_group("wallet_" + kind).map(func(w: Node) -> Label: return w.find_children("*", "Label", true, false)[0])

## The wallets on screen show the balance of now (an answer of the server's, something spent).
static func wallet_now(app: App) -> void:
	for kind: String in ["credit", "coin"]:
		for l: Label in _wallet_labels(app, kind):
			l.text = StoreScreen.fmt(_balance(kind))

## Credits ("credit") or coins ("coin") just won: they fly from where they were claimed (press_at) and the wallet counts up from
## what it held before, once they are there.
static func earn(app: App, kind: String, from: Vector2, before: int) -> void:
	fly(app, kind, from)
	for l: Label in _wallet_labels(app, kind):
		l.text = StoreScreen.fmt(before)
		l.create_tween().tween_interval(0.6).finished.connect(func() -> void: count(l, before, _balance(kind)))

## The top of a page: back with its name, then `right` (the wallet when not given), then home.
static func top_bar(app: App, p: Control, name: String, back: Callable, right: Array = [], home: bool = true) -> void:
	var arrow := panel(icon("caret-left", 2.0, INK), Vector2(1.1, 0.95), Color.WHITE, 0.7)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var b := Tap.new(box(PANEL, 0.7), pad(row([arrow, title(name, 2.0, Color.WHITE, 800)], 1.0), 0.0, 0.0, 1.5, 0.0), v(0.0, 3.9))
	b.tooltip_text = I18n.t("Back")
	b.pressed.connect(back)
	pin(p, enter(b, "l"), "tl", PAD, 1.2)
	var h := hbox(0.8)
	for c: Control in (right if not right.is_empty() else [wallet(app)]):
		h.add_child(c)
	if home:
		h.add_child(square("house", I18n.t("Home"), func() -> void: app.show_menu()))
	pin(p, h, "tr", PAD, 1.2)

## A window over the page in the menu's look. Returns {root, body, close}: add to body (rem layout). Esc, the pad's B
## and the phone's back button close it (App.go_back); `key` keeps one of a kind.
static func modal(app: App, head: String, on_close: Callable = Callable(), w: float = 46.0, key: String = "") -> Dictionary:
	measure(app)
	var root := Control.new()
	UIKit.full(root)
	root.theme = UIKit.theme
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.035, 0.043, 0.78)
	UIKit.full(dim)
	root.add_child(dim)
	dim.modulate.a = 0.0
	dim.tree_entered.connect(func() -> void: dim.create_tween().tween_property(dim, "modulate:a", 1.0, 0.15), CONNECT_ONE_SHOT)
	var mid := CenterContainer.new()
	UIKit.full(mid)
	root.add_child(mid)
	var body := vbox(1.1)
	var close := func() -> void:
		root.queue_free()
		if on_close.is_valid():
			on_close.call()
	if head != "":
		var x := square("x", I18n.t("Close"), close, false, Color(1, 1, 1, 0.1))
		body.add_child(row([trim(title(head, 2.4)), x]))
	var box_ := panel(body, Vector2(2.0, 1.8), Color("1a1c21"), 1.4)
	box_.custom_minimum_size.x = r(minf(w, screen.x - 4.0))
	mid.add_child(enter(box_, "in"))
	root.set_meta("close", close)
	UIW.open_modal(app.overlay_layer, root, key if key != "" else head)
	return {"root": root, "body": body, "close": close}
