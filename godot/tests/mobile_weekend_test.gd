extends Node
## A career race on the phone from the home's RACE to the home again, in the real App with nobody at the wheel (the AI
## drives your car; one lap): the race setup, the loading screen while it really loads, qualifying and its results, the
## race by itself after them, the results and what they paid, Next, home. Rendered (tools/godot/offscreen.sh), about
## six minutes; pictures in SHOTS. Prints how long each of the loading's steps took (MobileLoading.STEPS) and the
## slowest frames of the loading screen's own part. The progression is made up, in memory.
##   APEX_TOUCH=1 APEX_UI_SCALE=1.5 APEX_MOBILE_UI=1 SHOTS=<dir> tools/godot/offscreen.sh --path godot
##       --rendering-method gl_compatibility --resolution 1616x720 res://tests/runner.tscn -- res://tests/mobile_weekend_test.gd

const VANGUARD := "vantage_gt3_evo_heart_of_racing"
var failures := 0
var app: App

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	OS.set_environment("APEX_MOBILE_UI", "1")
	_run.call_deferred()

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	var dir := OS.get_environment("SHOTS")
	if dir != "" and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("%s/weekend_%s.png" % [dir, n])

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _until(so: Callable, most_s: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not so.call():
		if Time.get_ticks_msec() - t0 > most_s * 1000.0:
			return false
		await get_tree().process_frame
	return true

func _press(words: String) -> bool:
	var found: Button = null
	for b: Node in app.ui.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree() and not b.is_queued_for_deletion() and b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == words):
			if found == null or found.is_ancestor_of(b):
				found = b
	if found != null:
		found.pressed.emit()
	return found != null

## The loading screen, watched until the race is there: its line never goes back; a picture in the middle.
func _load(name: String) -> void:
	_ok(await _until(func() -> bool: return app.screen == "loading", 30.0), "%s: the loading screen is up" % name)
	var page: MobileLoading = null
	for c in app.ui.get_children():
		if c is MobileLoading:
			page = c
	_ok(page != null, "%s: the phone's own" % name)
	var at := {}
	var last := 0.0
	var back := false
	var t0 := Time.get_ticks_msec()
	var shot := false
	while app.screen == "loading":
		await get_tree().process_frame
		if not is_instance_valid(page) or page.is_queued_for_deletion():
			break
		if not at.has(page._step):
			at[page._step] = Time.get_ticks_msec() - t0
		back = back or page._shown < last
		last = page._shown
		if not shot and page._step >= 5 and last > 0.4:
			shot = true
			await _shot(name + "_loading")
	var took: Array = []
	var keys := at.keys()
	for i in keys.size():
		took.append("%s: %d ms" % [keys[i], (at[keys[i + 1]] if i + 1 < keys.size() else Time.get_ticks_msec() - t0) - at[keys[i]]])
	print("%s steps: %s" % [name, ", ".join(took)])
	_ok(app.screen == "race" and not back and last > 0.6, "%s: loaded in %.1f s, the line only forwards, to %.2f" % [name, (Time.get_ticks_msec() - t0) / 1000.0, last])

func _drive() -> void:
	app.session.autodrive = AiDriver.new(app.session.track_data, app.session.vehicle, 0.95, 0.0)
	app.session.autodrive.human = false

func _run() -> void:
	Settings.data.introCinematic = false
	TouchPrefs.set_pref("chosen", true)
	Progression.dry = true
	Progression.reset_cache()
	var d := Progression.data()
	d.cups = {"rookie_cup": [3, 0, 0]}
	d.garage = {"owned": [VANGUARD], "bp": {}, "revealed": [VANGUARD], "goal": "", "upg": {}}
	d.login = {"streak": 2, "last": Progression.today()}
	d.rated = true
	Settings.data.lastCar = VANGUARD
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await _wait(2.0)
	_ok(app.screen == "menu" and _press("Race"), "home: RACE")
	_ok(await _until(func() -> bool: return app.screen == "lobby" and MobileRaceSetup._bots(app.room).size() == 7, 30.0), "the Rookie Cup's second race is set up")
	# (one lap for the test; the page shows it)
	app.send({"t": "setRaceLaps", "laps": 1})
	await _wait(0.6)
	await _shot("setup")
	_ok(_press("Race"), "its RACE")
	await _load("qualifying")
	_drive()
	_ok(await _until(func() -> bool: return app.screen == "m_results", 400.0), "qualifying done: its results")
	await _wait(3.0)
	await _shot("qualifying_results")
	await _load("race")
	_drive()
	await _wait(20.0)
	await _shot("race")
	_ok(await _until(func() -> bool: return app.screen == "m_results", 600.0), "the race done: its results")
	var sum := 0
	await _wait(3.5)
	await _shot("results")
	for l: Label in app.ui.find_children("*", "Label", true, false):
		if l.text == StoreScreen.fmt(int(d.get("dryCredits", 0)) ):
			sum = int(d.dryCredits)
	print("     credits paid by the race (beside the career's prize): %d, shown alone: %s; cups %s" % [int(d.get("dryCredits", 0)), sum > 0, d.cups])
	_ok((d.event as Dictionary).is_empty(), "the race is scored, no event left")
	_ok(_press("Next"), "Next")
	await _wait(1.0)
	while app.top_modal() != null:
		await _shot("after")
		app.go_back()
		await _wait(0.6)
	await _wait(0.4)
	await _shot("flying")
	await _wait(2.5)
	await _shot("home")
	_ok(app.screen == "menu" and app.conn == null and app.session == null, "home, the room left")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
