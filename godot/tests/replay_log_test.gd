extends SceneTree
## The replays' log (ReplayLog): a session's replay saved and read back exactly, the list newest first, the star that
## keeps one, delete, the limits (the last KEEP_LAST not kept, MAX_BYTES), a file that is not ours, and the size and
## the main thread's time for a 12-car race's whole recording (Replay.MAX_SECONDS).
##   tools/godot/gd.sh tests/replay_log_test.gd

var failures := 0

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

## A recording of `cars` cars over `seconds`, driven round a 5 km lap with hills, steering, spinning wheels and brakes
## (floats as varied as a race's: the size measured is a real one's).
static func drive(cars: int, seconds: float) -> Replay:
	var r := Replay.new()
	var ids: Array = []
	for c in cars:
		ids.append("car%d" % c)
	r.clear(ids)
	var poses := PackedFloat32Array()
	poses.resize(cars * Replay.STRIDE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var n := int(seconds * Replay.HZ)
	for i in n:
		var t := i / Replay.HZ
		for c in cars:
			var s := t * (52.0 + c * 0.4) + 31.0 * sin(t * 0.21 + c) - c * 18.0
			var a := s / 800.0
			var pos := Vector3(800.0 * cos(a) + 40.0 * sin(a * 7.0), 3.0 * sin(s / 90.0) + rng.randf() * 0.002, 800.0 * sin(a) + 25.0 * cos(a * 5.0))
			var yaw := a + PI * 0.5 + 0.3 * cos(a * 7.0)
			var q := Quaternion.from_euler(Vector3(0.01 * sin(s / 13.0), yaw, 0.02 * sin(s / 7.0)))
			Replay.put(poses, c, pos, q, 0.2 * sin(s / 40.0), fmod(s / 0.34, TAU) - PI, fmod(s / 0.35, TAU) - PI, sin(s / 300.0) > 0.7)
		r.add(1000.0 + t * 1000.0, poses)
	return r

static func info(n: int) -> Dictionary:
	return {"trackId": "zandvoort", "carId": "gt3_a", "kind": "race", "position": n, "field": 12, "bestLapMs": 100000 + n, "rivals": ["Ann", "Bo"]}

static func head() -> Dictionary:
	return {"race": {"trackId": "zandvoort", "kind": "race", "grid": ["car0", "car1"]}, "room": {"players": []}, "me": "car0", "raceMs0": 5000.0}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ReplayLog.DIR)
	for e: Dictionary in ReplayLog.entries():
		ReplayLog.remove(str(e.id))
	check(ReplayLog.entries().is_empty(), "the log starts empty")
	check(ReplayLog.save(drive(2, 1.0), head(), info(1)) == "", "under 2 s is not saved")

	# the whole recording of a 12-car race (a 10-lap race keeps its last MAX_SECONDS): its size, and what the end of the
	# race waits for (the packing on the main thread; the compression and the write are a worker's)
	var big := drive(12, Replay.MAX_SECONDS)
	var t0 := Time.get_ticks_usec()
	var id := ReplayLog.save(big, head(), info(3))
	var main_ms := (Time.get_ticks_usec() - t0) / 1000.0
	ReplayLog.flush()
	var bytes := int(ReplayLog.entry(id).get("bytes", 0))
	var raw := big.size() * (1 + 12 * Replay.STRIDE) * 4
	print("12 cars, %d s: %d samples, %.2f MB raw, %.2f MB saved; main thread %.1f ms" % [int(Replay.MAX_SECONDS), big.size(), raw / 1048576.0, bytes / 1048576.0, main_ms])
	check(id != "" and bytes > 0 and bytes < raw, "saved compressed (%d of %d bytes)" % [bytes, raw])
	check(main_ms < 150.0, "the end of the race waits %.1f ms" % main_ms)
	var t1 := Time.get_ticks_usec()
	var back := ReplayLog.load_replay(id)
	print("read back in %.1f ms" % ((Time.get_ticks_usec() - t1) / 1000.0))
	var rp: Replay = back.get("replay")
	check(rp != null and rp.size() == big.size() and rp.ids == big.ids, "read back: %d samples, the same cars" % (rp.size() if rp != null else 0))
	var same := rp != null
	if same:
		for i in [0, 1, 777, big.size() - 1]:
			same = same and rp.frames[i] == big.frames[i]
	check(same, "every float as recorded")
	check(rp != null and rp.pose(12345.0, 7).pos.is_equal_approx(big.pose(12345.0, 7).pos), "the same pose at any time")
	check(back.get("me") == "car0" and float(back.get("raceMs0", 0)) == 5000.0 and str(back.race.trackId) == "zandvoort", "the head: who, when, the race")

	# the list: newest first, its facts
	var id2 := ReplayLog.save(drive(3, 10.0), head(), info(5))
	ReplayLog.flush()
	var list := ReplayLog.entries()
	check(list.size() == 2 and list[0].id == id2 and list[1].id == id, "newest first")
	check(int(list[0].position) == 5 and int(list[0].field) == 12 and list[0].rivals == ["Ann", "Bo"] and int(list[0].ms) > 9000, "the facts of a session")

	# the star, delete
	ReplayLog.set_kept(id, true)
	check(bool(ReplayLog.entry(id).kept), "kept")
	ReplayLog.remove(id2)
	check(ReplayLog.entry(id2).is_empty() and not FileAccess.file_exists(ReplayLog._path(id2)), "deleted with its file")

	# the limit: only the last KEEP_LAST not kept stay; the kept one too
	var ids: Array = []
	for i in ReplayLog.KEEP_LAST + 3:
		ids.append(ReplayLog.save(drive(2, 3.0), head(), info(i)))
	ReplayLog.flush()
	list = ReplayLog.entries()
	var kept := list.filter(func(e: Dictionary) -> bool: return bool(e.kept))
	check(list.size() == ReplayLog.KEEP_LAST + 1 and kept.size() == 1 and kept[0].id == id, "%d kept by the limit, the starred one beside them" % list.size())
	check(ReplayLog.entry(ids[0]).is_empty() and not FileAccess.file_exists(ReplayLog._path(ids[0])), "the oldest went, with its file")
	var files := Array(DirAccess.get_files_at(ReplayLog.DIR)).filter(func(f: String) -> bool: return f.ends_with(".rpl"))
	check(files.size() == list.size(), "no file left behind (%d files)" % files.size())
	ReplayLog.set_kept(id, false)
	check(ReplayLog.entries().size() == ReplayLog.KEEP_LAST and ReplayLog.entry(id).is_empty(), "unstarred, the oldest goes too")

	# a list entry without its file (killed before the write), a file not ours
	var l2 := ReplayLog._list()
	l2.push_front({"id": "nofile", "at": 0})
	ReplayLog._write(l2)
	check(ReplayLog.entry("nofile").is_empty(), "an entry without its file is not listed")
	var f := FileAccess.open(ReplayLog._path("junk"), FileAccess.WRITE)
	f.store_string("not a replay at all, but long enough")
	f.close()
	check(ReplayLog.load_replay("junk").is_empty() and ReplayLog.load_replay("missing").is_empty(), "a foreign or missing file reads as nothing")

	for e: Dictionary in ReplayLog.entries():
		ReplayLog.remove(str(e.id))
	print("failures: %d" % failures)
	quit(1 if failures > 0 else 0)
