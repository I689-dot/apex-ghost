extends Node
## The pre-race cinematic's cars (CinematicCars): an offline race with a bot in every other car of cars.json, and the
## grid pass stopped on each car in turn. Each car filmed close must be drawn on its full model (lod0), as your own car
## is; after the cinematic the stand-ins go and the cars are drawn as in the race again, their lod0 models freed.
## Rendered (a session does not load headless):
##   tools/godot/offscreen.sh --path godot --disable-vsync --resolution 1280x720 res://tests/runner.tscn -- res://tests/cinematic_cars_test.gd
## TRACK (the default layout), QUALITY (medium), SHOT_DIR=<dir>: a picture of each car's close-up (<n>_<car id>.png).
## Prints a "CAR" line per car (its stand-in drawn, the triangles in the frame, the frame's GPU time), the grid pass's
## slowest frame and most graphics memory, the memory before and after the cinematic's end, and PASS / FAIL.

var msgs: Array = []

func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d

func _ready() -> void:
	_run.call_deferred()

func _find(t: String) -> Array:
	return msgs.filter(func(m: Variant) -> bool: return m is Dictionary and m.t == t)

func _run() -> void:
	Settings.data.quality = _env("QUALITY", "medium")
	Settings.data.graphics = {}
	LocalRoom.create()
	var conn := Connection.new().setup(LocalRoom.LOCAL_CODE, "Max")
	add_child(conn)
	conn.message.connect(func(m: Variant) -> void: msgs.append(m))
	await conn.connect_to_room()
	var cars := CarsDb.selectable()
	conn.send_json({"t": "selectCar", "carId": cars[0].id})
	# a bot in each of the other cars (the room gives each bot a car nobody has, while there is one)
	for i in mini(cars.size() - 1, Const.MAX_PLAYERS - 1):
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
	await get_tree().create_timer(0.5).timeout
	if _find("raceSetup").is_empty():
		print("FAIL no raceSetup")
		get_tree().quit(1)
		return
	var welcome: Dictionary = _find("welcome")[0]
	var room: Dictionary = _find("room").back().room if not _find("room").is_empty() else welcome.room
	var audio := GameAudio.new()
	add_child(audio)
	var session := RaceSession.new(_find("raceSetup").back().race, room, welcome.you, CarsDb.file(), conn, {
		"audio": func() -> GameAudio: return audio,
		"on_countdown_text": func(_t: Variant, _sub: Variant = "") -> void: pass,
		"on_fatal": func(m: Variant) -> void: print("FATAL: ", m),
	})
	add_child(session)
	await session.load_session(func(_l: float, _t: float, _lbl: String) -> void: pass)
	session.start()
	for i in 20:
		await get_tree().process_frame
	var cine: Cinematic = session.cinematic
	if cine == null:
		print("FAIL no cinematic")
		get_tree().quit(1)
		return
	# (dynamic: the same test takes the pictures of the code before CinematicCars)
	var cc: Variant = session.get("cine_cars")
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var shot_dir := OS.get_environment("SHOT_DIR")
	var ok := true
	var n := cine.order.size()
	# the slowest frame of the grid pass (a stand-in built in it), the most graphics memory in use
	var worst_ms := 0.0
	var peak_vid := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	var grid_ms := minf(Cinematic.MAX_GRID_MS, maxf(Cinematic.MIN_GRID_MS, n * Cinematic.PER_CAR_MS))
	for i in n:
		var e: Dictionary = cine.order[i]
		# the grid pass at the middle of car i's turn (Cinematic._grid_pass: u = (i + 0.5) / n)
		var ms := Cinematic.HANDOVER_MS + (1.0 - (i + 0.5) / n) * grid_ms
		var r: Variant = null
		var id := str(session.my_visual.entry.id)
		for rr: SessionBase.Remote in session.remotes.values():
			if rr.slot == e.slot:
				r = rr
				id = str(rr.entry.id)
		# held on the car until its stand-in is drawn (a phone reads them in a thread as the pass goes on), 6 frames at least
		for k in 240:
			session.start_at = conn.server_now() + ms
			var t0 := Time.get_ticks_usec()
			await get_tree().process_frame
			worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - t0) / 1000.0)
			peak_vid = maxf(peak_vid, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
			var ready := r == null or cc == null
			if not ready:
				var sv0: CarVisual = (cc as CinematicCars).stand_in(r)
				ready = sv0 != null and sv0.visible
			if k >= 5 and ready:
				break
		var drawn := "own car"
		if r == null:
			id = str(session.my_visual.entry.id)
		elif cc != null:
			var sv: CarVisual = (cc as CinematicCars).stand_in(r)
			var full: bool = sv != null and sv.visible and not (r as SessionBase.Remote).visual.visible
			drawn = "lod0 stand-in" if full else "race levels"
			if not full:
				ok = false
		else:
			drawn = "race levels"
		var tris := RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		print("CAR %2d slot %2d %-34s %-14s %5.2f M triangles in the frame, gpu %5.2f ms" % [i, e.slot, id, drawn, tris / 1e6, RenderingServer.viewport_get_measured_render_time_gpu(vp)])
		if shot_dir != "":
			get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [shot_dir, i, id])
	print("grid pass: slowest frame %.1f ms, graphics memory at most %.0f MB" % [worst_ms, peak_vid / 1e6])
	var mem0 := Performance.get_monitor(Performance.MEMORY_STATIC)
	var vid0 := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	# the cinematic ends (as the countdown reaches the hand-over): the stand-ins go
	var t0 := Time.get_ticks_usec()
	cine.skip()
	await get_tree().process_frame
	var end_ms := (Time.get_ticks_usec() - t0) / 1000.0
	for i in 30:
		await get_tree().process_frame
	var mem1 := Performance.get_monitor(Performance.MEMORY_STATIC)
	var vid1 := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	print("memory during the cinematic %.0f MB (video %.0f MB), after it %.0f MB (video %.0f MB); the frame it ended %.1f ms" % [mem0 / 1e6, vid0 / 1e6, mem1 / 1e6, vid1 / 1e6, end_ms])
	if cc != null:
		if session.get("cine_cars") != null:
			print("FAIL the stand-ins outlived the cinematic")
			ok = false
		for rr: SessionBase.Remote in session.remotes.values():
			if not rr.departed and not rr.visual.visible:
				print("FAIL car %s hidden after the cinematic" % rr.entry.id)
				ok = false
	print("PASS" if ok else "FAIL")
	session.dispose()
	get_tree().quit(0 if ok else 1)
