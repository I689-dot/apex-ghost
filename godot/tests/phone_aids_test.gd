extends Node
## A phone's ABS put back on once (Settings.phone_aids_once, 2026-12-23): a save from a touch screen with ABS off gets
## it on and the key set; switched off again it stays off at the next start; a computer's save is left alone; a save
## from before the key reads it as false. The aids row's ABS chip asks for a second tap before switching it off.
##   tools/godot/gd.sh tests/phone_aids_test.gd

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	# a save from before the key: merged over the defaults, the key is false
	var old := Settings.merge_deep(Settings.default_settings(), {"assists": {"abs": false, "tc": 2, "stability": false, "steering": false}})
	_ok(old.phoneAbsOnce == false and old.assists.abs == false, "an old save reads phoneAbsOnce false, its ABS off")
	var pc := old.duplicate(true)
	_ok(not Settings.phone_aids_once(pc, false) and pc.assists.abs == false, "a computer's save keeps ABS off")
	_ok(Settings.phone_aids_once(old, true) and old.assists.abs == true and old.phoneAbsOnce == true, "a phone's save gets ABS back on, once")
	_ok(int(old.assists.tc) == 2, "the other aids are left as they were")
	old.assists.abs = false
	_ok(not Settings.phone_aids_once(old, true) and old.assists.abs == false, "switched off again it stays off")
	var fresh := Settings.default_settings()
	_ok(Settings.phone_aids_once(fresh, true) and fresh.assists.abs == true, "a new phone install: ABS on (the default), the key set")
	# the chip: one tap arms, the second switches ABS off; one tap switches it on
	var tc := TouchControls.new()
	add_child(tc)
	tc.set_active(true)
	var abs_rect := Rect2()
	var tune_rect := Rect2()
	for w: TouchControls.Widget in tc.widgets:
		if w.name == "abs":
			abs_rect = w.rect
		elif w.name == "tune":
			tune_rect = w.rect
	var presses: Array[String] = []
	tc.key_action.connect(func(a: String, down: bool) -> void:
		if down:
			presses.append(a))
	var keep: bool = Settings.data.assists.abs
	Settings.data.assists.abs = true
	_tap(tc, tune_rect.get_center())
	_tap(tc, abs_rect.get_center())
	_ok(not presses.has("absToggle"), "the first tap on ABS only asks (no toggle)")
	_tap(tc, abs_rect.get_center())
	_ok(presses.count("absToggle") == 1, "the second tap switches it")
	presses.clear()
	Settings.data.assists.abs = false
	_tap(tc, abs_rect.get_center())
	_ok(presses.count("absToggle") == 1, "with ABS off one tap switches it on")
	Settings.data.assists.abs = keep
	tc.set_active(false)
	print("failures: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)

func _tap(tc: TouchControls, at: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 3
	e.position = at
	e.pressed = true
	tc._input(e)
	e = e.duplicate()
	e.pressed = false
	tc._input(e)
