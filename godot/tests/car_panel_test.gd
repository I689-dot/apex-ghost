extends Node
## The phone's car panel opened and closed as a phone sends its touches (InputEventScreenTouch through the engine's
## input, the HUD and the touch controls on their layers as App puts them): the tyre button opens it and closes it, a
## finger on the panel closes it (on the Pixel it did not, 2026-12-23: the GUI never saw the tap), a finger on the
## driving controls drives and leaves it open.
##   tools/godot/offscreen.sh --path godot --resolution 1616x720 res://tests/runner.tscn -- res://tests/car_panel_test.gd
## (rendered off-screen: a headless run has no display to take the engine's input events)

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _touch(index: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _tap(at: Vector2) -> void:
	_touch(0, at, true)
	await get_tree().process_frame
	_touch(0, at, false)
	await get_tree().process_frame

func _run() -> void:
	OS.set_environment("APEX_TOUCH", "1")
	# (a computer's display reports no touch screen, so TouchControls also reads the mouse, and the engine would turn each
	# touch into a click as well: two presses of every button. A phone's controls ignore the mouse)
	Input.emulate_mouse_from_touch = false
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 5
	add_child(hud_layer)
	var hud := Hud.new()
	hud_layer.add_child(hud)
	UIKit.full(hud)
	var touch_layer := CanvasLayer.new()
	touch_layer.layer = 6
	add_child(touch_layer)
	var touch := TouchControls.new()
	touch_layer.add_child(touch)
	touch.car_panel.connect(hud.toggle_car_panel)
	touch.set_active(true)
	for i in 3:
		await get_tree().process_frame
	var button := Rect2()
	var brake := Rect2()
	for w: TouchControls.Widget in touch.widgets:
		if w.name == "car":
			button = w.rect
		elif w.name == "brake":
			brake = w.rect
	await _tap(button.get_center())
	_ok(hud.car_panel.visible, "the tyre button opens the panel")
	await get_tree().process_frame
	var r := hud.car_panel.get_global_rect()
	_ok(r.size.x > 100.0 and r.size.x <= hud.size.x * 0.5, "it takes half the screen's width or less (%d of %d)" % [r.size.x, hud.size.x])
	_touch(1, brake.get_center(), true)
	await get_tree().process_frame
	_ok(InputState.touch.brake > 0.0 and hud.car_panel.visible, "a finger on the brake brakes and leaves it open")
	_touch(1, brake.get_center(), false)
	await get_tree().process_frame
	await _tap(r.get_center())
	_ok(not hud.car_panel.visible, "a finger on the panel closes it")
	await _tap(button.get_center())
	_ok(hud.car_panel.visible, "the button opens it again")
	await _tap(button.get_center())
	_ok(not hud.car_panel.visible, "and closes it")
	hud.open_car_panel(true)
	hud.set_spectating(true)
	_ok(not hud.car_panel.visible, "spectating closes it")
	touch.set_active(false)
	OS.set_environment("APEX_TOUCH", "")
	print("failures: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)
