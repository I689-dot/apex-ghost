extends Node
## What a race creates or loads at its first use, timed: one offline race (the full RaceSession: a grid of bots, race
## control, contact, pit window) with everything that can first happen during it made to happen, one thing at a time,
## and for each the frame it fell in and the worst of the frames after it against the median before it. A thing that
## should have been prepared while loading shows as a long frame (docs/audit/findings.md, A-PERF).
##   tools/godot/offscreen.sh --path godot --disable-vsync --resolution 1280x720 res://tests/runner.tscn -- res://tests/hitch_probe.gd
## (rendered: a session does not load headless). TRACK (nurburgring's default), BOTS (9), QUALITY (medium), SETTLE=<s>
## driven before the first event (8). "HITCH <event> call <ms> frame <ms> worst <ms> median <ms>" lines; the worst of
## several runs' best is the figure to compare, the computer is shared.

var msgs: Array = []
var session: RaceSession
var _times := PackedFloat32Array()
var _last := 0

func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d

func _ready() -> void:
	_run.call_deferred()

func _process(_dt: float) -> void:
	var now := Time.get_ticks_usec()
	if _last > 0:
		_times.append((now - _last) / 1000.0)
	_last = now

func _find(t: String) -> Array:
	return msgs.filter(func(m: Variant) -> bool: return m is Dictionary and m.t == t)

## Runs one event and reports the frames it took: frames waited before it for the median, and after it for the worst.
func _event(what: String, act: Callable, after_s: float = 0.5) -> void:
	await get_tree().create_timer(0.4).timeout
	_times.clear()
	for i in 40:
		await get_tree().process_frame
	var before := _times.duplicate()
	before.sort()
	_times.clear()
	var t0 := Time.get_ticks_usec()
	act.call()
	var call_ms := (Time.get_ticks_usec() - t0) / 1000.0
	await get_tree().process_frame
	await get_tree().process_frame
	var first := 0.0
	for t in _times:
		first = maxf(first, t)
	await get_tree().create_timer(after_s).timeout
	var worst := 0.0
	for t in _times:
		worst = maxf(worst, t)
	print("HITCH %-24s call %7.2f  frame %7.2f  worst %7.2f  median %6.2f" % [what, call_ms, first, worst, before[before.size() / 2]])

func _run() -> void:
	Settings.data.quality = _env("QUALITY", "medium")
	LocalRoom.create()
	var conn := Connection.new().setup(LocalRoom.LOCAL_CODE, "Max")
	add_child(conn)
	conn.message.connect(func(m: Variant) -> void: msgs.append(m))
	await conn.connect_to_room()
	conn.send_json({"t": "selectCar", "carId": _env("CAR_ID", "bmw_m4_gt3_vecarz")})
	for i in int(_env("BOTS", "9")):
		conn.send_json({"t": "addBot"})
	conn.send_json({"t": "ready", "ready": true})
	await get_tree().create_timer(0.3).timeout
	var cond := {"t": "setConditions", "weather": "clear", "time": "midday", "changes": "off"}
	if OS.get_environment("TRACK") != "":
		cond.trackId = OS.get_environment("TRACK")
	conn.send_json(cond)
	conn.send_json({"t": "start"})
	await get_tree().create_timer(0.3).timeout
	conn.send_json({"t": "briefed"})
	while _find("raceSetup").is_empty():
		await get_tree().process_frame
	# the room's qualifying made a race with every rule: what this device shows of one, whatever the room thinks
	var race: Dictionary = _find("raceSetup").back().race.duplicate(true)
	race.kind = "race"
	race.laps = 5
	race.raceMs = 0
	race.rules = race.rules.duplicate()
	race.rules.merge({"contact": true, "pitWindow": true, "raceControl": true}, true)
	# rain in its plan from the start, as the server draws it, brought on below
	race.weather.change = {"to": "heavy_rain", "atSec": 1e6, "durationSec": 2.0}
	var welcome: Dictionary = _find("welcome")[0]
	var room: Dictionary = _find("room").back().room if not _find("room").is_empty() else welcome.room
	var audio := GameAudio.new()
	add_child(audio)
	session = RaceSession.new(race, room, welcome.you, CarsDb.file(), conn, {
		"audio": func() -> GameAudio: return audio,
		"on_countdown_text": func(_t: Variant, _sub: Variant = "") -> void: pass,
		"on_fatal": func(m: Variant) -> void: print("FATAL: ", m),
	})
	add_child(session)
	var t0 := Time.get_ticks_msec()
	await session.load_session(func(_l: Variant, _t: Variant, _lbl: Variant) -> void: pass)
	print("loaded in %d ms, static memory %.1f MB, %d audio bytes banked" % [Time.get_ticks_msec() - t0, OS.get_static_memory_usage() / 1e6, _banked()])
	# the HUD and the intro's card in a layer, as App.show_race puts them
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(session.hud)
	UIKit.full(session.hud)
	if session.cinematic != null:
		layer.add_child(session.cinematic.el)
	session.start()
	if session.cinematic != null:
		session.cinematic.skip()
	var s := session
	s.autodrive = AiDriver.new(s.track_data, s.vehicle, 0.95, 0.0)
	# the grid and the first seconds: the start's own worst frames
	_times.clear()
	while s.start_at == null or s.conn.server_now() < s.start_at:
		await get_tree().process_frame
	_worst("grid to green")
	await get_tree().create_timer(float(_env("SETTLE", "8"))).timeout
	_worst("first seconds")
	# from here one physics step a frame: a full grid's steps at 120 Hz cost the frame more than most of what is looked
	# for, and a long frame brings more of them in the next (time runs slow, which changes nothing that is timed)
	Engine.max_physics_steps_per_frame = 1
	await _event("nothing", func() -> void: pass)
	var fwd := s.vehicle.global_transform.basis.z
	await _event("light hit", func() -> void: s.impact_damage(s.vehicle.mass * 2.0, -s.vehicle.global_transform.basis.z))
	await _event("crash", func() -> void: s.impact_damage(s.vehicle.mass * 16.0, -s.vehicle.global_transform.basis.z))
	await _event("crash, rear", func() -> void: s.impact_damage(s.vehicle.mass * 16.0, s.vehicle.global_transform.basis.z))
	var other: SessionBase.Remote = s.remotes.values()[0]
	await _event("another car's parts off", func() -> void: s.tear_parts(other.visual, PackedFloat32Array([0.9, 0.9, 0.0, 0.0, 0.0]), PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0]), other.vel, fwd))
	await _event("tyre smoke", func() -> void:
		for i in 10:
			s.tyre_smoke.puff(s.vehicle.global_position + fwd * 3.0, Vector3.ZERO, 1.0, TyreSmoke.SMOKE_C))
	await _event("engine smoke", func() -> void: s.damage.zones[4] = 0.9)
	s.damage.zones[4] = 0.0
	await _event("skid marks", func() -> void:
		var p := s.vehicle.global_position + fwd * 6.0
		s.skid_marks.lay(p, p + fwd * 0.6, Vector3.UP, 1.0))
	await _event("yellow flag", func() -> void: s._on_race_control(_course("green", {"yellows": [[0.0, float(s.track_data.length) * 0.45]]})))
	await _event("full course yellow", func() -> void: s._on_race_control(_course("fcy", {"limitAt": s.conn.server_now() + 5000.0})))
	await _event("safety car", func() -> void: s._on_race_control(_course("sc", {"sc": {"t0": s.conn.server_now(), "s0": fposmod(float(s.loc.s) + 60.0, s.track_data.length), "inAt": null}})), 1.0)
	await _event("green flag", func() -> void: s._on_race_control(_course("green", {})))
	await _event("timing screen", func() -> void:
		s.timing.set_shown(true)
		s.update_timing())
	s.timing.set_shown(false)
	await _event("timing screen again", func() -> void:
		s.timing.set_shown(true)
		s.update_timing())
	s.timing.set_shown(false)
	await _event("chat line", func() -> void: s._on_message({"t": "chat", "nick": "Max", "text": "hello", "from": s.me}))
	for mode: String in ["chase", "far", "cockpit"]:
		await _event("camera: " + mode, func() -> void: s.cycle_camera())
	await _event("TV cameras", func() -> void: s.toggle_tv())
	print("TV towers: ", hash(s.tv._stations))
	await _event("back from TV", func() -> void: s.toggle_tv())
	await _event("replay", func() -> void: s.open_replay())
	await _event("replay, TV camera", func() -> void: s.replay_change_camera())
	await _event("replay closed", func() -> void: s.close_replay())
	await _event("best lap's ghost", func() -> void: s.ensure_ghost_visual(), 3.0)
	await _event("pit menu", func() -> void: s.open_pit_menu())
	await _event("pit stop", func() -> void: s.pit_menu.start(), 3.0)
	await _event("repaired, released", func() -> void: s.finish_service({"tyres": "wet", "fuelL": 0.0, "body": true, "suspension": true, "engine": true, "driverChange": false}))
	await _event("pit menu again", func() -> void: s.open_pit_menu())
	s.release_from_box()
	# a downpour inside two seconds: the road is wet enough for spray after about four
	await _event("rain", func() -> void:
		var t := maxf(0.0, (s.conn.server_now() - float(s.start_at)) / 1000.0)
		s.race.weather.change.atSec = t, 12.0)
	print("wet %.2f, %d cars spraying" % [s.weather.wetness, s.sprays.size()])
	await _event("puddle", func() -> void: s.sprays[s.my_visual].splash(1.0))
	await _event("thunder", func() -> void: audio.burst("lowpass", 160.0, 0.5, 3.5, 0.5))
	await _event("finish", func() -> void: s._on_message({"t": "finished", "playerId": s.me, "totalMs": 100000.0}), 1.5)
	print("static memory %.1f MB, %d audio bytes banked" % [OS.get_static_memory_usage() / 1e6, _banked()])
	session.dispose()
	get_tree().quit()

func _worst(what: String) -> void:
	var t := _times.duplicate()
	t.sort()
	print("HITCH %-24s call %7.2f  frame %7.2f  worst %7.2f  median %6.2f" % [what, 0.0, t[maxi(0, t.size() - 2)], t[-1], t[t.size() / 2]])
	_times.clear()

func _course(course: String, over: Dictionary) -> Dictionary:
	var st := RaceControl.green_state(int(session.conn.server_now()))
	st.course = course
	st.merge(over, true)
	return st

func _banked() -> int:
	var n := 0
	for b: Dictionary in EngineBank._cache.values():
		for l: Dictionary in b.get("loops", []):
			n += (l.on as AudioStreamWAV).data.size() + (l.off as AudioStreamWAV).data.size()
	return n
