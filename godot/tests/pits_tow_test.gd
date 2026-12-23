extends SceneTree
## Return to pits (the pause menu, 2026-12-22): the tow the session asks for ({"t": "pit", "in": true, "tow": true}, as
## the server's protocol has it) and its rules in the lap logic (RaceTracker.tow, a port of packages/shared race.ts):
## in practice and qualifying the car is in its box at once and the next lap is an out lap; in the race it is held
## there for the time driving there takes (at least 30 s), and leaving earlier adds the rest as a penalty.
##   tools/godot/gd.sh tests/pits_tow_test.gd

var failures := 0
## The room's clock (a member: a lambda would keep a local's first value).
var now := 1000000.0

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _initialize() -> void:
	var layout := TrackData.load_layout(TrackData.list_layouts()[0])
	var pl: Dictionary = layout.pitLane
	var track := {"id": layout.id, "length": layout.length, "centerline": layout.centerline, "cumS": layout.cumS, "gates": layout.gates,
		"sectorGates": layout.sectorGates, "firstGate": layout.firstGate, "minLapMs": layout.minLapMs, "pitExitS": pl.exitS, "pitEntryS": pl.entryS, "pitLaneM": pl.length}
	var L: float = track.length

	# the protocol keeps the tow (and refuses a tow that is not a yes or no)
	check(Protocol.parse_client_msg(JSON.stringify({"t": "pit", "in": true, "tow": true})) == {"t": "pit", "in": true, "tow": true}, "a tow passes the protocol")
	check(Protocol.parse_client_msg(JSON.stringify({"t": "pit", "in": true})) == {"t": "pit", "in": true}, "a pit in stays as it was")
	check(Protocol.parse_client_msg(JSON.stringify({"t": "pit", "in": true, "tow": 1})).is_empty(), "a tow that is not a bool is refused")

	# how long the tow takes: the way to the pit entry and half the lane at 30 m/s, at least 30 s
	var entry: float = track.pitEntryS
	var just_before := RaceTracker.tow_cost_ms(track, fposmod(entry - 100.0, L))
	var just_after := RaceTracker.tow_cost_ms(track, fposmod(entry + 100.0, L))
	check(just_before == 30000, "close to the entry: the 30 s floor (%d ms)" % just_before)
	check(just_after == roundi(maxf(30.0, (L - 100.0 + float(track.pitLaneM) / 2.0) / 30.0)) * 1000, "just past it: the whole lap round (%d ms)" % just_after)

	# the race: held for the tow's time; leaving the lane earlier is a penalty for the rest
	var race := RaceTracker.new(track, 0.0, {"raceLaps": 5})
	race.add_player("me")
	race.add_player("bot")
	var p: RaceTracker.PlayerRaceState = race.players.me
	p.progress_s = fposmod(entry + 100.0, L)
	race.tow("me", 60000.0, [], true)
	check(p.in_pit and p.pit_stops == 1 and not p.has_pos, "towed: in the pits, found again by a full search")
	check(absf(p.tow_ready_ms - (60000.0 + just_after)) < 1.0, "held to %d ms from now" % roundi(p.tow_ready_ms - 60000.0))
	var out: Array = []
	race.pit_out("me", float(track.pitExitS), 70000.0, out)
	var pen := out.filter(func(e: Dictionary) -> bool: return e.type == "penalty")
	check(pen.size() == 1 and pen[0].reason == "reset" and int(pen[0].ms) == roundi(60000.0 + just_after - 70000.0), "out 10 s after the tow: the rest as a penalty (%s)" % str(pen))
	# a tow waited out costs nothing more
	var q: RaceTracker.PlayerRaceState = race.players.bot
	race.tow("bot", 1000.0, [], true)
	out = []
	race.pit_out("bot", float(track.pitExitS), q.tow_ready_ms + 1500.0, out)
	check(out.filter(func(e: Dictionary) -> bool: return e.type == "penalty").is_empty(), "out after the tow's time: no penalty")
	# a bot's tow (not its own) is held by whoever simulates it: no time kept here
	var race2 := RaceTracker.new(track, 0.0, {"raceLaps": 5})
	race2.add_player("b")
	race2.tow("b", 5000.0, [], false)
	check(race2.players.b.in_pit and race2.players.b.tow_ready_ms == 0.0, "a tow not your own keeps no time")
	race2.tow("b", 6000.0, [], true)
	check(race2.players.b.pit_stops == 1, "a second tow while in the pits is ignored")

	# qualifying: at once, the lap lost, the next an out lap, no time kept
	var quali := RaceTracker.new(track, 0.0, {"sessionMs": 600000})
	var m: RaceTracker.PlayerRaceState = quali.add_player("me")
	m.out_lap = false
	m.lap_penalty_ms = 5000
	quali.tow("me", 90000.0, [], true)
	check(m.in_pit and m.out_lap and m.lap_penalty_ms == 0 and m.tow_ready_ms == 0.0, "qualifying: in the box, an out lap next, no wait")

	# the room: a tow message before the green light is ignored, after it the driver is in the pits
	var env := RoomEnv.new()
	env.now = func() -> float: return now
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	env.random = func() -> float: return rng.randf()
	env.schedule = func(_at: float) -> void: pass
	env.persist = func(_s: Variant) -> void: pass
	env.track = track
	env.tracks = {track.id: track}
	env.car_ids = CarsDb.selectable().map(func(c: Dictionary) -> String: return c.id)
	var room := RoomCore.new(env)
	room.init_room("ABCDE")
	var inbox: Array = []
	var conn := RoomConn.new("c1", func(d: Variant) -> void:
		if typeof(d) == TYPE_STRING:
			inbox.append(JSON.parse_string(d)))
	room.on_message(conn, JSON.stringify({"t": "hello", "v": Const.PROTOCOL_VERSION, "nick": "Max", "session": null}))
	room.on_message(conn, JSON.stringify({"t": "selectCar", "carId": env.car_ids[0]}))
	room.on_message(conn, JSON.stringify({"t": "ready", "ready": true}))
	room.on_message(conn, JSON.stringify({"t": "start"}))
	room.on_message(conn, JSON.stringify({"t": "briefed"}))
	var me_id := ""
	var race_id: Variant = null
	for m2: Variant in inbox:
		if m2 is Dictionary and m2.t == "welcome":
			me_id = m2.you
		if m2 is Dictionary and m2.t == "raceSetup":
			race_id = m2.race.raceId
	room.on_message(conn, JSON.stringify({"t": "loaded", "raceId": race_id}))
	if room.tracker != null:
		room.on_message(conn, JSON.stringify({"t": "pit", "in": true, "tow": true}))
		check(not room.tracker.players[me_id].in_pit, "no tow before the green light")
	now = float(room.start_at) + 100.0
	room.tick()
	check(room.tracker != null and me_id != "", "a room's session started")
	if room.tracker != null:
		room.on_message(conn, JSON.stringify({"t": "pit", "in": true, "tow": true}))
		check(room.tracker.players[me_id].in_pit, "the room puts a towed driver in the pits")
	print("failures: %d" % failures)
	quit(1 if failures > 0 else 0)
