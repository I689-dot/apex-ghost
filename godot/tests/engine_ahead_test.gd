extends Node
## No engine recording is read on the main thread during a race: the banks of a whole grid are read in a thread while
## the race loads (EngineBank.start / finish, RaceSession.load_session). Checks that every car's engine can then be
## made without a file being read, that the thread's banks are the ones the main thread reads, their size together, that
## a second race reads nothing, and the time of an engine's first use against reading its bank there.
##   tools/godot/gd.sh tests/engine_ahead_test.gd

const SIZE_MAX := 6.0e6  # bytes of every bank together: they are kept from race to race

var _failed := 0

func _ready() -> void:
	var a := GameAudio.new()
	add_child(a)
	while not a.settled:
		await get_tree().process_frame
	var grid: Array = CarsDb.selectable().map(func(c: Dictionary) -> Dictionary: return CarsDb.by_id(c.id))

	# ---- what an engine's first use cost: its bank read there and then (best of three, the computer is shared)
	var read_ms := {}
	var here := {}
	for e: Dictionary in grid:
		var bank: String = EngineProfiles.for_car(e).bank
		for k in 3:
			var t0 := Time.get_ticks_usec()
			here[bank] = EngineBank._read(bank)
			read_ms[bank] = minf(read_ms.get(bank, INF), (Time.get_ticks_usec() - t0) / 1000.0)
	print("reading a bank on the main thread: %s ms" % ", ".join(read_ms.keys().map(func(b: String) -> String: return "%s %.1f" % [b, read_ms[b]])))
	_check(EngineBank._cache.is_empty(), "nothing is held before a race")

	# ---- the grid's banks, in the thread
	var t1 := Time.get_ticks_usec()
	var task := EngineBank.start(grid)
	var start_ms := (Time.get_ticks_usec() - t1) / 1000.0
	await EngineBank.finish(task)
	print("%d banks for %d cars in %.0f ms in the thread, %.2f ms to start it" % [task.banks.size(), grid.size(), (Time.get_ticks_usec() - t1) / 1000.0, start_ms])
	_check(task.banks.size() == read_ms.size(), "one reading a bank, however many cars share it")
	var same := true
	var bytes := 0
	for bank: String in here:
		var b: Dictionary = EngineBank._cache.get(bank, {})
		same = same and b.get("norm") == here[bank].norm and b.loops.size() == here[bank].loops.size()
		for i in here[bank].loops.size():
			for take: String in ["on", "off"]:
				var s: AudioStreamWAV = b.loops[i][take]
				bytes += s.data.size()
				same = same and s.data == here[bank].loops[i][take].data and s.loop_end == here[bank].loops[i][take].loop_end
	_check(same, "the thread's banks are the main thread's, byte for byte")
	_check(bytes < SIZE_MAX, "every bank together: %.2f MB" % (bytes / 1e6))

	# ---- during the race: every car of the grid comes into earshot, and nothing is read
	var keys := EngineBank._cache.keys()
	var worst := 0.0
	for e: Dictionary in grid:
		var best := INF
		for k in 3:
			var t0 := Time.get_ticks_usec()
			var bank := EngineBank.load_bank(EngineProfiles.for_car(e).bank)
			best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0)
			_check_quiet(not bank.is_empty(), "%s has its engine" % e.id)
		worst = maxf(worst, best)
		a.create_engine(EngineProfiles.for_car(e))
		await get_tree().process_frame
	_check(EngineBank._cache.keys() == keys, "%d engines made, no bank read for them" % grid.size())
	_check(worst < 1.0, "a bank at its first use: %.3f ms" % worst)

	# ---- the next race, and one with the banks partly there
	var again := EngineBank.start(grid)
	_check(again.banks.is_empty(), "the next race reads none again")
	await EngineBank.finish(again)
	EngineBank._cache.erase(keys[0])
	var one := EngineBank.start(grid)
	_check(one.banks.keys() == [keys[0]], "a race reads only the banks that are not there")
	await EngineBank.finish(one)
	_check(not EngineBank.load_bank(keys[0]).is_empty(), "and has them after")
	print("engine_ahead: %s" % ("PASS" if _failed == 0 else "%d FAILED" % _failed))
	get_tree().quit(1 if _failed > 0 else 0)

func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_check_quiet(ok, "")

func _check_quiet(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		if what != "":
			print("  FAIL ", what)
