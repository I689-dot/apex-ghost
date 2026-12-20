extends Node
## Two cars put back on the track on the same spot (both stuck at the same gate), with the contact rule on: they must
## drive away and be solid again, not stay locked inside each other for the rest of the race.
##   tools/godot/offscreen.sh --path godot --disable-vsync res://tests/runner.tscn -- res://tests/overlap_test.gd

var msgs: Array = []
var failures := 0

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	Settings.data.quality = "low"
	LocalRoom.create()
	var conn := Connection.new().setup(LocalRoom.LOCAL_CODE, "Max")
	add_child(conn)
	conn.message.connect(func(m: Variant) -> void: msgs.append(m))
	await conn.connect_to_room()
	conn.send_json({"t": "selectCar", "carId": "bmw_m4_gt3_vecarz"})
	for i in 3:
		conn.send_json({"t": "addBot"})
	conn.send_json({"t": "setSession", "minutes": 5})
	conn.send_json({"t": "setRules", "rules": {"contact": true}})
	conn.send_json({"t": "ready", "ready": true})
	await get_tree().create_timer(0.3).timeout
	conn.send_json({"t": "setConditions", "trackId": "spa", "weather": "clear", "time": "midday", "changes": "off"})
	conn.send_json({"t": "start"})
	await get_tree().create_timer(0.3).timeout
	conn.send_json({"t": "briefed"})
	var audio := GameAudio.new()
	add_child(audio)
	var is_setup := func(m: Variant) -> bool: return m is Dictionary and m.t == "raceSetup"
	while not msgs.any(is_setup):
		await get_tree().process_frame
	var setup: Dictionary = msgs.filter(is_setup)[0]
	var welcome: Dictionary = msgs.filter(func(m: Variant) -> bool: return m is Dictionary and m.t == "welcome")[0]
	var room: Dictionary = msgs.filter(func(m: Variant) -> bool: return m is Dictionary and m.t == "room").back().room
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
	var bots: Array = session.remotes.values().filter(func(r: Variant) -> bool: return r.bot != null)
	var a: Vehicle = bots[0].bot.vehicle
	var b: Vehicle = bots[1].bot.vehicle
	var moving := await _until(func() -> bool: return a.telemetry.speed > 20.0 and b.telemetry.speed > 20.0, 60.0)
	check(moving, "two bots are on their way")
	# both put back at the first one's last piece of road, as AiDriver does with a stuck car
	var cl: Array = session.track_data.centerline
	var i := AiDriver.index_at(session.track_data, 1200.0)
	var yaw := atan2(cl[(i + 1) * 3] - cl[i * 3], cl[(i + 1) * 3 + 2] - cl[i * 3 + 2])
	for v: Vehicle in [a, b]:
		v.place(cl[i * 3], cl[i * 3 + 1] + 0.3, cl[i * 3 + 2], yaw)
	await _drive_off(a, b, "put back on the same spot at once")
	# the second one while the first is only just moving off: it was pushed up onto its roof, where its wheels had no
	# road, and held it down (a race, 2026-12-19: two cars out of twelve stood at Spa's 1,058 m to the end)
	for after: float in [0.3, 0.7, 1.1]:
		a.place(cl[i * 3], cl[i * 3 + 1] + 0.3, cl[i * 3 + 2], yaw)
		await get_tree().create_timer(after).timeout
		b.place(cl[i * 3], cl[i * 3 + 1] + 0.3, cl[i * 3 + 2], yaw)
		await _drive_off(a, b, "put back %.1f s after the other" % after)
	# a bot stopped 10 m behind a car that stands on its line, with a corner coming (where it does not overtake): it goes
	# round. (Stopped where it drives, the car put down in front of it: moved itself, a bot loses its place on the lap)
	var ai: AiDriver = bots[0].bot.ai
	check(await _until(func() -> bool: return a.telemetry.speed > 20.0 and not ai.can_pass() and not ai.in_pit_lane, 60.0), "a bot comes to a corner")
	var line := AiDriver.racing_line_for(session.track_data)
	var h := AiDriver.index_at(session.track_data, ai._last_s)
	a.place(line.x[h], cl[h * 3 + 1] + 0.3, line.z[h], atan2(line.x[h + 2] - line.x[h], line.z[h + 2] - line.z[h]))
	var j := AiDriver.index_at(session.track_data, ai._last_s + 10.0)
	session.vehicle.place(line.x[j], cl[j * 3 + 1] + 0.3, line.z[j], atan2(line.x[j + 2] - line.x[j], line.z[j + 2] - line.z[j]))
	var parked: Vector3 = session.vehicle.global_position
	var t1 := Time.get_ticks_msec()
	var to_it := (parked - a.global_position).normalized()
	var past := await _until(func() -> bool: return (a.global_position - parked).dot(to_it) > 8.0, 12.0)
	check(past, "a car standing on the line: the bot behind it goes round (%.1f s)" % ((Time.get_ticks_msec() - t1) / 1000.0))
	check(session.vehicle.global_position.distance_to(parked) < 0.5, "without pushing it away (%.2f m)" % session.vehicle.global_position.distance_to(parked))
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)

func _drive_off(a: Vehicle, b: Vehicle, what: String) -> void:
	var t0 := Time.get_ticks_msec()
	# (square to the road: along a climb the car ahead is higher without being on anything)
	var high := [0.0]
	var apart := await _until(func() -> bool:
		high[0] = maxf(high[0], absf((a.global_position - b.global_position).dot(a.global_transform.basis.y)) if a.global_position.distance_to(b.global_position) < 3.0 else 0.0)
		return a.global_position.distance_to(b.global_position) > 8.0 and a.telemetry.speed > 15.0 and b.telemetry.speed > 15.0, 20.0)
	check(apart, "%s: both drive away (%.1f s, %.0f and %.0f km/h)" % [what, (Time.get_ticks_msec() - t0) / 1000.0, a.telemetry.speed * 3.6, b.telemetry.speed * 3.6])
	check(high[0] < 0.4, "%s: neither on top of the other (%.2f m)" % [what, high[0]])
	check(await _until(func() -> bool: return a.contact_on() and b.contact_on(), 10.0), "%s: both are solid again" % what)

func _until(cond: Callable, secs: float) -> bool:
	var end := Time.get_ticks_msec() + secs * 1000.0
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().physics_frame
	return false
