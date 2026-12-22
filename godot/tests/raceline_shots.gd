extends Node
## Pictures of the racing-line assist from the chase camera (rendered; off-screen: tools/godot/offscreen.sh): a
## qualifying session alone on TRACK, the AI driving your car, the line on the whole lap ("full"), a picture each time
## the car passes one of AT (metres into the lap). The physics is deterministic, so two runs (before / after a change)
## picture the same places.
##   tools/godot/offscreen.sh --path godot --disable-vsync --resolution 1280x720 res://tests/runner.tscn -- res://tests/raceline_shots.gd
## TRACK (monza), AT ("400,1200,2000"), SHOT_DIR, TAG (file name prefix), MODE (full | corners), QUALITY (high).

func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var msgs: Array = []
	Settings.data.quality = _env("QUALITY", "high")
	Settings.data.camera = "chase"
	Settings.data.racingLine = _env("MODE", "full")
	LocalRoom.create()
	var conn := Connection.new().setup(LocalRoom.LOCAL_CODE, "Max")
	add_child(conn)
	conn.message.connect(func(m: Variant) -> void: msgs.append(m))
	await conn.connect_to_room()
	conn.send_json({"t": "selectCar", "carId": _env("CAR_ID", "bmw_m4_gt3_vecarz")})
	conn.send_json({"t": "setSession", "minutes": 10})
	conn.send_json({"t": "setRaceLaps", "laps": 0})
	conn.send_json({"t": "ready", "ready": true})
	await get_tree().create_timer(0.3).timeout
	var track_id := _env("TRACK", "monza")
	conn.send_json({"t": "setConditions", "trackId": track_id, "weather": "clear", "time": "midday", "changes": "off"})
	conn.send_json({"t": "start"})
	await get_tree().create_timer(0.3).timeout
	conn.send_json({"t": "briefed"})
	var setup: Variant = null
	while setup == null:
		await get_tree().create_timer(0.25).timeout
		for m: Variant in msgs:
			if m is Dictionary and m.t == "raceSetup":
				setup = m
	var welcome: Dictionary = msgs.filter(func(m: Variant) -> bool: return m is Dictionary and m.t == "welcome")[0]
	var rooms := msgs.filter(func(m: Variant) -> bool: return m is Dictionary and m.t == "room")
	var room: Dictionary = rooms.back().room if not rooms.is_empty() else welcome.room
	var audio := GameAudio.new()
	add_child(audio)
	var session := RaceSession.new(setup.race, room, welcome.you, CarsDb.file(), conn, {
		"audio": func() -> GameAudio: return audio,
		"on_countdown_text": func(_t: Variant, _sub: Variant = "") -> void: pass,
		"on_fatal": func(m: Variant) -> void: print("FATAL: ", m),
	})
	add_child(session)
	await session.load_session(func(_l: Variant, _t: Variant, _lbl: Variant) -> void: pass)
	session.start()
	if session.cinematic != null:
		session.cinematic.skip()
	session.autodrive = AiDriver.new(session.track_data, session.vehicle, 0.95, 0.0)
	var marks: Array = []
	for s: String in _env("AT", "400,1200,2000").split(","):
		marks.append(float(s))
	var dir := _env("SHOT_DIR", "/tmp")
	var tag := _env("TAG", "line")
	var length := float(session.track_data.length)
	var t0 := Time.get_ticks_msec()
	var k := 0
	while k < marks.size() and Time.get_ticks_msec() - t0 < 600000:
		await get_tree().process_frame
		var tr: Variant = session.local_tracker.players.get(session.me) if session.local_tracker != null else null
		if tr == null or tr.passed < 0:
			continue
		var lap_m := fposmod(float(tr.race_dist), length)
		if float(tr.race_dist) > 0.0 and lap_m >= float(marks[k]) and lap_m < float(marks[k]) + 60.0:
			await RenderingServer.frame_post_draw
			var path := "%s/%s_%s_%04d.png" % [dir, tag, track_id, int(marks[k])]
			get_viewport().get_texture().get_image().save_png(path)
			print("shot ", path, " at ", int(lap_m), " m")
			k += 1
	print("done: %d of %d pictures" % [k, marks.size()])
	get_tree().quit()
