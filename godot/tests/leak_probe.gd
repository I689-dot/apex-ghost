extends Node
## Leak probe (the audit, docs/prompts/godot-audit.md A-SESS): N short offline races in a row, each set up as
## session_test does (local room, two bots, the full RaceSession), a few seconds of AI driving, then torn down as the
## app does (App.teardown_connection: dispose, close the connection, free both), and the engine's object counts
## printed after each. Counts that grow race after race are a leak (the phone runs long sessions).
##   APEX_SCREEN=1 QUALITY=low godot --path godot --disable-vsync res://tests/runner.tscn -- res://tests/leak_probe.gd [races=4] [seconds=4]
## (rendered: a session does not load headless, it waits on drawn frames)

const COUNTERS := [
	["objects", Performance.OBJECT_COUNT], ["nodes", Performance.OBJECT_NODE_COUNT],
	["orphans", Performance.OBJECT_ORPHAN_NODE_COUNT], ["resources", Performance.OBJECT_RESOURCE_COUNT],
]

func _ready() -> void:
	_run.call_deferred()

func _counts(label: String) -> Array:
	var vals: Array = []
	var parts: Array = []
	for c: Array in COUNTERS:
		var v := int(Performance.get_monitor(c[1]))
		vals.append(v)
		parts.append("%s %d" % [c[0], v])
	var mem := int(Performance.get_monitor(Performance.MEMORY_STATIC)) / (1024 * 1024)
	print("%-10s %s  static %d MB" % [label, "  ".join(parts), mem])
	vals.append(mem)
	return vals

func _settle() -> void:
	for i in 10:
		await get_tree().process_frame

func _one_race(seconds: float) -> void:
	var msgs: Array = []
	LocalRoom.create()
	var conn := Connection.new().setup(LocalRoom.LOCAL_CODE, "Max")
	add_child(conn)
	conn.message.connect(func(m: Variant) -> void: msgs.append(m))
	await conn.connect_to_room()
	conn.send_json({"t": "selectCar", "carId": CarsDb.selectable()[0].id})
	conn.send_json({"t": "addBot"})
	conn.send_json({"t": "addBot"})
	conn.send_json({"t": "ready", "ready": true})
	await get_tree().create_timer(0.3).timeout
	conn.send_json({"t": "setConditions", "weather": "clear", "time": "midday", "changes": "off"})
	conn.send_json({"t": "start"})
	await get_tree().create_timer(0.3).timeout
	conn.send_json({"t": "briefed"})
	await get_tree().create_timer(0.5).timeout
	var setup: Variant = null
	var welcome: Variant = null
	var room: Variant = null
	for m: Variant in msgs:
		if m is Dictionary:
			if m.t == "raceSetup":
				setup = m
			elif m.t == "welcome" and welcome == null:
				welcome = m
			elif m.t == "room":
				room = m.room
	if setup == null or welcome == null:
		print("FAIL no raceSetup")
		get_tree().quit(1)
		return
	var audio := GameAudio.new()
	add_child(audio)
	var session := RaceSession.new(setup.race, room if room != null else welcome.room, welcome.you, CarsDb.file(), conn, {
		"audio": func() -> GameAudio: return audio,
		"on_countdown_text": func(_t: Variant, _sub: Variant = "") -> void: pass,
		"on_fatal": func(m: Variant) -> void: print("FATAL: ", m),
	})
	add_child(session)
	await session.load_session(func(_l: Variant, _t: Variant, _lbl: Variant) -> void: pass)
	# the HUD and the intro's card in a layer, as App.show_race puts them (the app frees the layer's children)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(session.hud)
	UIKit.full(session.hud)
	if session.cinematic != null:
		layer.add_child(session.cinematic.el)
	session.start()
	if session.cinematic != null:
		session.cinematic.skip()
	session.autodrive = AiDriver.new(session.track_data, session.vehicle, 0.95, 0.0)
	await get_tree().create_timer(seconds).timeout
	# torn down as App.teardown_connection does
	conn.close_connection()
	conn.queue_free()
	session.dispose()
	session.queue_free()
	audio.queue_free()
	layer.queue_free()
	await _settle()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var races := int(args[1]) if args.size() > 1 else 4
	var seconds := float(args[2]) if args.size() > 2 else 4.0
	if OS.get_environment("QUALITY") != "":
		Settings.data.quality = OS.get_environment("QUALITY")
	await _settle()
	var start := _counts("before")
	var rows: Array = []
	for i in races:
		await _one_race(seconds)
		rows.append(_counts("race %d" % (i + 1)))
	# growth from the second race to the last (the first one loads what every race shares: the car, the circuit)
	if rows.size() >= 3:
		var first: Array = rows[1]
		var last: Array = rows.back()
		var per: Array = []
		for k in COUNTERS.size():
			per.append("%s %+.1f" % [COUNTERS[k][0], float(last[k] - first[k]) / float(rows.size() - 2)])
		print("growth per race after the second: ", ", ".join(per), ", static %+.1f MB" % (float(last[4] - first[4]) / float(rows.size() - 2)))
	print("start: ", start)
	# ORPHANS=1: the nodes left out of the tree and never freed, by class and name (a debug build's list)
	if OS.get_environment("ORPHANS") != "":
		Node.print_orphan_nodes()
		# the roots, with what tells them apart: a label's text, the script, the children
		for id: int in Node.get_orphan_node_ids():
			var n := instance_from_id(id) as Node
			if n == null or n.get_parent() != null:
				continue
			var texts: Array = []
			for l: Node in n.find_children("*", "Label", true, false):
				texts.append((l as Label).text)
			var sc: Variant = n.get_script()
			print("ORPHAN ROOT %s script=%s children=%d texts=%s" % [n.get_class(), (sc as Script).resource_path if sc != null else "", n.get_child_count(), str(texts.slice(0, 6))])
	get_tree().quit()
