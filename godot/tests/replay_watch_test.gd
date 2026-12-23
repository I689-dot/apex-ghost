extends Node
## The pause menu's Return to pits and the replays' log in the game (2026-12-22), rendered: a solo qualifying through
## the app (the AI driving your car), the pause menu without Replay and with Return to pits, which puts the car in its
## box with the service open; the session's end saves its replay (App.last_replay, ReplayLog), the results' Watch
## replay opens it in the viewer (nothing racing, the bar, the cars where the recording has them, time running) and
## closing it comes back. Off-screen and silent:
##   tools/godot/offscreen.sh --path godot --disable-vsync res://tests/runner.tscn -- res://tests/replay_watch_test.gd

var failures := 0
var app: App

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _until(so: Callable, s: float = 60.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not so.call() and Time.get_ticks_msec() - t0 < s * 1000.0:
		await get_tree().process_frame
	return so.call()

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _buttons(root: Node) -> Array:
	return root.find_children("*", "Button", true, false) if root != null else []

func _words(b: Button) -> String:
	var t := b.text
	for l: Label in b.find_children("*", "Label", true, false):
		t += l.text
	return t

func _button(root: Node, words: String) -> Button:
	# (a computer's buttons show their words in capitals)
	for b: Button in _buttons(root):
		if _words(b).to_lower().begins_with(words.to_lower()):
			return b
	return null

func _run() -> void:
	Settings.data.quality = "low"
	Settings.data.graphics = {}
	Settings.data.introCinematic = false
	for e: Dictionary in ReplayLog.entries():
		ReplayLog.remove(str(e.id))
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await _wait(1.0)
	var err := await app.join(LocalRoom.create(), "Max")
	check(err == "", "joined the solo room")
	app.send({"t": "setRaceLaps", "laps": 0})
	app.send({"t": "selectCar", "carId": CarsDb.selectable()[0].id})
	app.send({"t": "addBot"})
	app.send({"t": "ready", "ready": true})
	await _wait(0.5)
	app.send({"t": "start"})
	await _wait(1.0)
	app.send({"t": "briefed"})
	check(await _until(func() -> bool: return app.screen == "race" and app.session != null and app.session.start_at != null, 90.0), "the session loaded")
	var s := app.session
	s.autodrive = AiDriver.new(s.track_data, s.vehicle, 0.95, 0.0)
	s.autodrive.human = false
	if s.cinematic != null:
		s.cinematic.skip()
	await _until(func() -> bool: return s.conn.server_now() > s.start_at + 6000.0, 30.0)

	# ---- the pause menu: Return to pits, no Replay
	s.toggle_pause(true)
	await get_tree().process_frame
	var words := _buttons(app.pause_ui).map(_words)
	check(_button(app.pause_ui, "Return to pits") != null, "the pause menu has Return to pits (%s)" % ", ".join(PackedStringArray(words)))
	check(_button(app.pause_ui, "Replay") == null, "and no Replay")
	check(s.tow_wait_ms() == 0, "qualifying: no tow to wait for")
	var pits := _button(app.pause_ui, "Return to pits")
	if pits == null:
		print("failures: %d" % (failures + 1))
		get_tree().quit(1)
		return
	pits.pressed.emit()
	await _wait(0.5)
	var bx: Array = s.pit.boxes()[s.pit.box_of(int(s.race.slots.get(s.me, 0)))]
	var k := roundi((bx[0] + bx[1]) / 2.0)
	var pts: Array = s.track_data.pitLane.points
	var d := Vector2(s.vehicle.global_position.x - pts[k][0], s.vehicle.global_position.z - pts[k][2]).length()
	check(app.pause_ui == null and s.pit_hold and s.vehicle.frozen, "the pause menu closed, the car held")
	check(d < 6.0, "the car stands in its box (%.1f m from its middle)" % d)
	check(s.pit_menu != null, "the service menu is open")
	var mine: RaceTracker.PlayerRaceState = s.local_tracker.players.get(s.me)
	check(mine != null and mine.in_pit and mine.out_lap, "the lap logic has it in the pits, an out lap next")
	check(not s.can_go_to_pits(), "not offered again while in the box")
	s.release_from_box()
	await _wait(4.0)

	# ---- the session ends: its replay is saved
	var frames := s.replay.size()
	LocalRoom.room.end_race()
	check(await _until(func() -> bool: return app.screen == "results", 20.0), "the results")
	check(app.last_replay != "" and ReplayLog.listed(app.last_replay), "the session's replay is in the log")
	ReplayLog.flush()
	var e := ReplayLog.entry(app.last_replay)
	check(not e.is_empty() and e.kind == "qualifying" and (e.rivals as Array).size() == 1 and int(e.bytes) > 0, "its facts: %s" % str(e))
	var back := {"done": false}
	var watch := _button(app.ui, "Watch replay")
	check(watch != null, "the results offer Watch replay")

	# ---- watch it
	app.watch_replay(app.last_replay, func() -> void: back.done = true)
	check(await _until(func() -> bool: return app.screen == "replay" and app.session != null and app.session.replay_open, 90.0), "the viewer opened")
	var v := app.session
	check(v != null and v.viewing and v.cinematic == null and v.replay.size() == frames, "a saved replay, nothing racing (%d samples, %d recorded)" % [v.replay.size() if v != null else 0, frames])
	check(app.replay_ui != null and app.conn == null, "the replay's bar; the room left")
	check(v != null and v.remotes.size() == v.replay.ids.size() - 1, "the session's cars (%d)" % (v.remotes.size() + 1 if v != null else 0))
	var t0 := v.replay_t
	await _wait(1.5)
	check(v.replay_t - t0 > 800.0, "it plays (%.0f ms in 1.5 s)" % (v.replay_t - t0))
	var p := v.replay.pose(v.replay_t, 0)
	check(not p.is_empty() and v.my_visual.global_position.distance_to(p.pos) < 3.0, "your car where the recording has it")
	var close := _button(app.replay_ui, "Close")
	check(close != null, "the bar's Close")
	if close != null:
		close.pressed.emit()
	check(await _until(func() -> bool: return back.done, 5.0), "closing comes back where it was opened")
	await get_tree().process_frame
	check(app.session == null and app.screen != "replay" and app.replay_ui == null, "the viewer is gone")

	for x: Dictionary in ReplayLog.entries():
		ReplayLog.remove(str(x.id))
	print("failures: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)
