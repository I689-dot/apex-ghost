class_name MobileControls
extends RefCounted
## Choose your controls, the first time the phone layout opens: the three ways the phone steers (TouchPrefs "steer":
## arrow buttons, a slider, tilting the phone) as photos of hands on a phone, over a dark cockpit, the tilt card with a
## live bar of how the phone leans and an Invert switch, so the direction is right before the first race (the user,
## 2026-11-23: tilt steering went the wrong way). Saved as TouchPrefs "chosen"; Settings › Controls changes it later.

## The cockpit behind the page: darker at the top left, where the title is, and along the bottom, under the buttons.
const SHADES := [[[[0.0, 0.85], [0.3, 0.45], [0.62, 0.15], [1.0, 0.55]], "up"], [[[0.0, 0.5], [0.5, 0.15], [1.0, 0.0]], "right"]]
## Each way to steer: its photo (ui/menu), where the phone is in it (kept in view when the card is low).
const PHOTO := {"buttons": ["controls_arrows", Vector2(0.5, 0.38)], "slider": ["controls_slider", Vector2(0.5, 0.42)], "tilt": ["controls_tilt", Vector2(0.52, 0.47)]}

static func needed() -> bool:
	return UIKit.touch() and not bool(TouchPrefs.get_pref("chosen"))

## then: after CONTINUE; skip: a second way out ("Skip the first race"), or an empty Callable for none.
static func show(app: App, then: Callable, skip: Callable = Callable()) -> void:
	app.screen = "m_controls"
	var p := MobileKit.page(app)
	MobileStage.show_photo(app, "controls_bg", SHADES, Vector2(0.5, 0.5))
	MobileKit.pin(p, MobileKit.enter(MobileKit.col([MobileKit.title(I18n.t("Choose your controls"), 3.0),
		MobileKit.text(I18n.t("You can change this later in Settings › Controls."), 1.4, Color(1, 1, 1, 0.85))], 0.2), "l"), "tl", MobileKit.PAD, 1.4)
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
		# (a light shade at its foot, where the card's name follows; the ones not chosen a little dimmer)
		var pic := MobileKit.card_face(null, {"photo": PHOTO[mode][0], "focus": PHOTO[mode][1], "shade": [[0.0, 0.45], [0.3, 0.0]], "radius": 0.8, "h": 5.0})
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if not on:
			pic.modulate = Color(0.78, 0.78, 0.8)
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
