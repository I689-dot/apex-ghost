class_name MobileControls
extends RefCounted
## Choose your controls, the first time the phone layout opens: the three ways the phone steers (TouchPrefs "steer":
## arrow buttons, a slider, tilting the phone) as pictures, the tilt card with a live bar of how the phone leans and an
## Invert switch, so the direction is right before the first race (the user, 2026-11-23: tilt steering went the wrong
## way). Saved as TouchPrefs "chosen"; Settings › Controls changes it later.

static func needed() -> bool:
	return UIKit.touch() and not bool(TouchPrefs.get_pref("chosen"))

## then: after CONTINUE; skip: a second way out ("Skip the first race"), or an empty Callable for none.
static func show(app: App, then: Callable, skip: Callable = Callable()) -> void:
	app.screen = "m_controls"
	var p := MobileKit.page(app)
	var ink := MobileStage.ink_on_wall(MobileStage.show_flat(app, "").livery)
	MobileKit.pin(p, MobileKit.enter(MobileKit.col([MobileKit.title(I18n.t("Choose your controls"), 3.0, ink),
		MobileKit.text(I18n.t("You can change this later in Settings › Controls."), 1.4, Color(ink, 0.85))], 0.2), "l"), "tl", MobileKit.PAD, 1.4)
	var cards := MarginContainer.new()
	cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MobileKit.inset(p, MobileKit.enter(cards, "in", 0.04), MobileKit.PAD, 9.0, MobileKit.PAD, 9.2)
	var _self := {}
	_self.render = func() -> void:
		MobileKit.swap(cards, _cards(_self.render), false)
	_self.render.call()
	var go := MobileKit.go_button(I18n.t("Continue"), func() -> void:
		TouchPrefs.set_pref("chosen", true)
		then.call())
	var out: Array = [go]
	if skip.is_valid():
		var sk := MobileKit.btn(I18n.t("Skip the first race"), "dark", func() -> void:
			TouchPrefs.set_pref("chosen", true)
			skip.call(), {"h": 5.0})
		sk.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		out.push_front(sk)
	MobileKit.pin(p, MobileKit.enter(MobileKit.row(out, 2.0), "b", 0.06), "br", MobileKit.PAD + 0.6, 1.8)
	app.set_ui(p)

static func _cards(rerender: Callable) -> Control:
	var row := MobileKit.hbox(1.0)
	var cur := str(TouchPrefs.get_pref("steer"))
	for m: Array in [["buttons", I18n.t("Arrow buttons"), I18n.t("Tap left and right")], ["slider", I18n.t("Slider"), I18n.t("Drag a thumb across")],
			["tilt", I18n.t("Tilt"), I18n.t("Lean the phone like a wheel")]]:
		var mode: String = m[0]
		var on := cur == mode
		var c := MobileKit.vbox(0.2)
		var pic := Picture.new()
		pic.mode = mode
		pic.on = on
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pic.custom_minimum_size = MobileKit.v(0.0, 5.0)
		c.add_child(pic)
		if on and mode == "tilt":
			var lean := Lean.new()
			lean.mouse_filter = Control.MOUSE_FILTER_IGNORE
			c.add_child(MobileKit.sized(lean, 0.0, 2.2))
			var inverted := bool(TouchPrefs.get_pref("tiltInvert"))
			var inv := MobileKit.btn(I18n.t("Invert: on") if inverted else I18n.t("Invert: off"), "white" if inverted else "dark", func() -> void:
				TouchPrefs.set_pref("tiltInvert", not bool(TouchPrefs.get_pref("tiltInvert")))
				rerender.call(), {"h": 3.4, "size": 1.3})
			inv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var hint := MobileKit.wrap(MobileKit.text(I18n.t("Lean the phone left: the dot should go left."), 1.2, MobileKit.SOFT))
			hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.add_child(MobileKit.pad(MobileKit.row([hint, inv], 0.8), 0.0, 0.2, 0.0, 0.4))
		var head := MobileKit.hbox(0.8)
		head.add_child(MobileKit.trim(MobileKit.title(m[1], 2.2, Color.WHITE, 800)))
		if on:
			head.add_child(MobileKit.icon("check", 2.2, MobileKit.GO))
		c.add_child(head)
		# (the tilt card chosen says how to check it instead)
		if not (on and mode == "tilt"):
			c.add_child(MobileKit.text(m[2], 1.35, MobileKit.SOFT))
		var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 1.2, Vector2(1.6, 1.3), 0.3, MobileKit.GO if on else Color(1, 1, 1, 0)), c)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = 1.0
		b.pressed.connect(func() -> void:
			if str(TouchPrefs.get_pref("steer")) != mode:
				TouchPrefs.set_pref("steer", mode)
				rerender.call())
		row.add_child(b)
	return row

## A control type's picture: two arrow pads, a slider with its thumb, or a phone leaning.
class Picture:
	extends Control
	var mode := ""
	var on := false

	func _draw() -> void:
		var c := MobileKit.GO if on else Color.WHITE
		# (smaller on a low card, the tilt card with its bar, or on a narrow one)
		var r := minf(MobileKit.rem * 1.5, minf(size.y / 9.0, size.x / 18.0))
		var mid := size * 0.5
		match mode:
			"buttons":
				for side: float in [-1.0, 1.0]:
					var x := mid.x + side * 4.3 * r
					draw_style_box(MobileKit.box(Color(c, 0.16), 0.8, Vector2.ZERO, 0.2, c), Rect2(Vector2(x - 3.6 * r, mid.y - 3.0 * r), Vector2(7.2, 6.0) * r))
					draw_colored_polygon(PackedVector2Array([Vector2(x - side * 1.0 * r, mid.y - 1.6 * r), Vector2(x + side * 1.4 * r, mid.y), Vector2(x - side * 1.0 * r, mid.y + 1.6 * r)]), c)
			"slider":
				draw_style_box(MobileKit.box(Color(c, 0.3), 0.5), Rect2(mid - Vector2(8.5, 0.5) * r, Vector2(17.0, 1.0) * r))
				draw_circle(mid + Vector2(2.6 * r, 0.0), 2.1 * r, c, true, -1.0, true)
			"tilt":
				draw_set_transform(mid, -0.28)
				draw_style_box(MobileKit.box(Color(c, 0.16), 1.0, Vector2.ZERO, 0.25, c), Rect2(Vector2(-6.6, -3.2) * r, Vector2(13.2, 6.4) * r))
				draw_arc(Vector2.ZERO, 1.9 * r, 0.0, TAU, 48, c, 0.3 * r, true)
				draw_line(Vector2(-1.8, 0.0) * r, Vector2(1.8, 0.0) * r, c, 0.3 * r, true)

## How the phone leans now, as the race's tilt steering will read it (the same sign and invert as TouchControls).
class Lean:
	extends Control
	var _v := 0.0

	func _process(_dt: float) -> void:
		var g := Input.get_accelerometer()
		if g == Vector3.ZERO:
			return
		var flipped := DisplayServer.screen_get_orientation() == DisplayServer.SCREEN_REVERSE_LANDSCAPE
		var lean := rad_to_deg(atan2(g.x if not flipped else -g.x, Vector2(g.y, g.z).length()))
		var v := clampf(lean / float(TouchPrefs.get_pref("tiltRange")), -1.0, 1.0) * (-1.0 if TouchPrefs.get_pref("tiltInvert") else 1.0)
		if absf(v - _v) > 0.01:
			_v = v
			MobileKit.wake(400)
			queue_redraw()

	func _draw() -> void:
		var r := MobileKit.rem
		draw_style_box(MobileKit.box(Color(1, 1, 1, 0.2), 0.3), Rect2(0.0, size.y * 0.5 - 0.3 * r, size.x, 0.6 * r))
		draw_line(Vector2(size.x * 0.5, size.y * 0.5 - 0.8 * r), Vector2(size.x * 0.5, size.y * 0.5 + 0.8 * r), Color(1, 1, 1, 0.5), 0.15 * r)
		# + steers left (TouchControls): the dot left of the middle
		draw_circle(Vector2(size.x * 0.5 - _v * (size.x * 0.5 - 0.9 * r), size.y * 0.5), 0.9 * r, MobileKit.GO, true, -1.0, true)
