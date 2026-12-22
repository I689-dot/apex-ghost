extends Node
## One modal of a kind at a time (the audit, A-APP-11), in a real App with real input events: two presses before the
## first modal has taken the focus (a pad's A or Enter twice in one frame: 33 ms in a phone's menus), a button held with
## the mouse while Enter opens the same modal, a tap through a modal; and what must still stack does (a dialog over the
## settings, an ad over the dialog that asked for it). Needs no server (the menu works without one).
##   tools/godot/gd.sh tests/modal_test.gd        APEX_MOBILE_UI=1 ...: the phone's menus

var failures := 0
var app: App

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int = 3) -> void:
	for i in n:
		await get_tree().process_frame

func _modals() -> Array:
	return app.overlay_layer.get_children().filter(func(c: Node) -> bool: return c.has_meta("modal") and not c.is_queued_for_deletion())

func _clear() -> void:
	for c: Node in _modals():
		c.queue_free()
	await _frames()

func _mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = at
	e.global_position = at
	e.pressed = down
	get_viewport().push_input(e, true)

func _tap(at: Vector2) -> void:
	_mouse(at, true)
	_mouse(at, false)

func _press(k: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		get_viewport().push_input(e, true)

func _button(root: Node, ok: Callable) -> Button:
	for b: Node in root.find_children("*", "Button", true, false):
		if ok.call(b) and (b as Button).is_visible_in_tree():
			return b
	return null

## Its own text, or its label's (the phone menus' buttons: MobileKit.Tap).
func _words(b: Button) -> String:
	var l := b.find_children("*", "Label", true, false)
	return b.text if b.text != "" or l.is_empty() else (l[0] as Label).text

func _gear() -> Button:
	return _button(app.ui, func(b: Button) -> bool: return b.text == "⚙" or b.tooltip_text == I18n.t("Settings"))

func _focus_in_top() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f != null and app.top_modal() != null and app.top_modal().is_ancestor_of(f)

func _run() -> void:
	Settings.data.introCinematic = false
	SettingsPanel._tab = "graphics"
	app = load("res://scripts/app/app.gd").new()
	add_child(app)
	await _frames(6)
	app.show_menu()
	await _frames(6)
	var gear := _gear()
	_ok(gear != null, "the menu (%s) has its settings button" % ("phone" if app.mobile_layout() else "PC"))
	var at := gear.get_global_rect().get_center()

	_tap(at)
	_tap(at)
	_ok(_modals().size() == 1, "two taps in one frame: one Settings (%d)" % _modals().size())
	await _clear()
	_gear().grab_focus()
	_press(KEY_ENTER)
	_press(KEY_ENTER)
	_ok(_modals().size() == 1, "Enter twice in one frame: one Settings (%d)" % _modals().size())
	await _frames()
	_ok(_focus_in_top(), "and the focus is in it")
	await _clear()
	_gear().grab_focus()
	_mouse(at, true)
	_press(KEY_ENTER)
	_mouse(at, false)
	_ok(_modals().size() == 1, "the button held with the mouse, Enter, the mouse let go: one Settings (%d)" % _modals().size())
	await _frames()
	_ok(_focus_in_top(), "and the focus is in it")
	await _clear()
	var f := get_viewport().gui_get_focus_owner()
	_ok(f != null and app.ui.is_ancestor_of(f), "closed, the focus is back on the menu")

	# the dialogs (UIW.modal): the same one twice, then two different ones, one over the other
	SocialUI.records_modal(app)
	SocialUI.records_modal(app)
	_ok(_modals().size() == 1, "the records opened twice: one (%d)" % _modals().size())
	await _frames()
	_ok(_modals().size() == 1 and _focus_in_top(), "still one a moment later, with the focus")
	await _clear()
	app.open_settings()
	await _frames()
	SocialUI.records_modal(app)
	await _frames()
	_ok(_modals().size() == 2 and _focus_in_top(), "a dialog over the settings: both stay, the focus in the dialog")
	_press(KEY_ESCAPE)
	await _frames()
	_ok(_modals().size() == 1 and _modals()[0].get_meta("modal_key") == "settings", "Esc closes the dialog, the settings stay")
	_press(KEY_ESCAPE)
	await _frames()
	_ok(_modals().is_empty(), "and Esc again the settings")

	# the HUD editor from the settings (Enter twice on Edit layout)
	SettingsPanel._tab = "interface"
	app.open_settings()
	await _frames()
	_button(app.overlay_layer, func(b: Button) -> bool: return _words(b).to_upper() == I18n.t("Edit layout").to_upper()).grab_focus()
	_press(KEY_ENTER)
	await _frames()
	_press(KEY_ENTER)
	await _frames()
	var editors := _modals().filter(func(m: Node) -> bool: return m is HudEditor).size()
	_ok(editors == 1, "Enter on Edit layout, and again: one HUD editor (%d)" % editors)
	await _clear()

	# a rewarded ad asked for twice in one frame pays once
	var paid: Array = []
	var m := UIW.modal(app.overlay_layer, 400)
	var body: VBoxContainer = m.body
	UIW.modal_head(body, "Double it", func() -> void: (m.root as Node).queue_free())
	var watch := UIKit.button("Watch ad", func() -> void: MobileAds.rewarded(app, "x", func(ok: bool) -> void: paid.append(ok)))
	body.add_child(watch)
	await _frames()
	watch.grab_focus()
	_press(KEY_ENTER)
	_press(KEY_ENTER)
	_ok(_modals().size() == 2, "an ad over the dialog that asked for it, once (%d modals)" % _modals().size())
	await get_tree().create_timer(MobileAds.REWARDED_S + 0.6).timeout
	for i in 2:
		var claim := _button(app.overlay_layer, func(b: Button) -> bool: return _words(b).to_upper() == I18n.t("Claim reward").to_upper())
		if claim != null:
			claim.pressed.emit()
		await _frames()
	_ok(paid == [true], "and it pays once (%s)" % [paid])
	await _clear()

	# a new car's reveal closes on back as on Continue: what comes after it runs
	var after: Array = []
	MobileCars.reveal(app, str(CarsDb.selectable()[0].id), func() -> void: after.append(1))
	await _frames()
	_press(KEY_ESCAPE)
	await _frames()
	_ok(_modals().is_empty() and after == [1], "Esc closes a new car's reveal and goes on (%s)" % [after])

	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
