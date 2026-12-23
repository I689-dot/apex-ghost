extends Node
## The pre-race intro on a touch screen: no race control is drawn or pressed over it, a tap anywhere asks to skip it, and
## the controls are back after it (headless).
var failures := 0
var skips := 0

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += int(not ok)

func _tap(tc: TouchControls, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = at
	e.pressed = down
	tc._input(e)

func _ready() -> void:
	var tc := TouchControls.new()
	tc.skip_intro.connect(func() -> void: skips += 1)
	add_child(tc)
	tc.set_active(true)
	await get_tree().process_frame
	var brake: TouchControls.Widget = tc._w("brake")
	check(brake != null and tc._is_shown(brake), "the brake pedal shows while driving")
	var at := brake.rect.position + brake.rect.size * Vector2(0.5, 0.8)
	tc.set_cine(true)
	check(tc.widgets.all(func(w: TouchControls.Widget) -> bool: return not tc._is_shown(w)), "no control shows during the intro")
	_tap(tc, at, true)
	_tap(tc, at, false)
	check(skips == 1 and InputState.touch.brake == 0.0, "a tap during the intro skips it once and presses no pedal")
	tc.set_cine(false)
	check(tc._is_shown(brake), "the pedal is back after the intro")
	_tap(tc, at, true)
	check(skips == 1 and InputState.touch.brake > 0.0, "a tap on it brakes, and skips nothing")
	_tap(tc, at, false)
	tc.set_active(false)
	print("failures: %d" % failures)
	get_tree().quit(failures)
