extends Node
## No sound is synthesised on the main thread during a race (the audit, A-PERF-4): the pops of the exhaust and every
## one-shot are rendered ahead in a thread, a bird's call by a worker. Checks that nothing joins the cache while
## everything plays, its size, that a pop rounded to the nearest prepared one sounds the same, that the sounds are the
## ones the main thread would render, and the time of a frame with a pop and with a bird against rendering them there.
##   tools/godot/gd.sh tests/synth_ahead_test.gd

const POPS := 1500
const BIRDS := 40
const SIZE_MAX := 8.0e6  # bytes of every prepared sound together
const BAND_DB := 0.35    # the most a third-octave band of a pop may change by the rounding (the ear needs about 1)

var _failed := 0

func _ready() -> void:
	var t0 := Time.get_ticks_usec()
	var a := GameAudio.new()
	add_child(a)
	_check(not a.settled, "a race's sound waits for the sounds being prepared")
	while not a.settled:
		await get_tree().process_frame
	print("prepared in %.0f ms, in its thread" % ((Time.get_ticks_usec() - t0) / 1000.0))

	var bytes := 0
	for s: AudioStreamWAV in a._cache.values():
		bytes += s.data.size()
	var keys := a._cache.keys()
	var pop_keys := keys.filter(func(k: String) -> bool: return k.begins_with("burst_bandpass") and k.contains("_1.40_"))
	print("%d sounds, %.2f MB, of them %d pops" % [keys.size(), bytes / 1e6, pop_keys.size()])
	_check(bytes < SIZE_MAX, "the prepared sounds take under %.0f MB" % (SIZE_MAX / 1e6))
	_check(pop_keys.size() == GameAudio.POP_PITCHES * 4, "every pitch and length has its own pop")

	# ---- the bursts with fixed values written in the code are all in GameAudio.BURSTS (impact's are a fallback)
	var call_re := RegEx.create_from_string("burst\\(\"(\\w+)\", ([\\d.]+), ([\\d.]+), ([\\d.]+),")
	var found := 0
	for file in DirAccess.get_files_at("res://scripts/audio"):
		if not file.ends_with(".gd"):
			continue
		for m in call_re.search_all(FileAccess.get_file_as_string("res://scripts/audio/" + file)):
			var key := GameAudio._burst_key(m.get_string(1), float(m.get_string(2)), float(m.get_string(3)), float(m.get_string(4)))
			found += 1
			if key != "burst_bandpass_3800_1.50_0.35":
				_check(a._cache.has(key), "%s plays %s, which is prepared" % [file, key])
	_check(found >= 5, "the calls were found (%d)" % found)

	# ---- everything plays: the cache gains nothing, so nothing was rendered
	for kind: String in ["invalid", "session-best", "best", "lap"]:
		a.chime(kind)
	for on: bool in [true, false]:
		a.countdown_beep(on)
		a.air_jack(on)
	a.clunk()
	a.wheel_gun()
	for severity: float in [0.2, 0.5, 0.9]:
		a.impact(severity)
	var car_sounds := CarSounds.new(a)
	var amb := Ambience.new(a)
	var voices: Array[EngineVoice] = []
	for c: Dictionary in CarsDb.selectable():
		voices.append(a.create_engine(EngineProfiles.for_car(CarsDb.by_id(c.id))))
	var pops: Array[float] = []
	var v := voices[0]
	for i in POPS:
		# on the overrun at 7,000 rpm, with the next pop due
		v._raw_rpm = 7000.0
		v._overrun = 1.0
		v._load = 0.0
		v._next_pop = 0.0
		t0 = Time.get_ticks_usec()
		v._process(0.0)
		pops.append((Time.get_ticks_usec() - t0) / 1000.0)
		if i % 50 == 0:
			await get_tree().process_frame
	v._load = 1.0
	v.shift()
	_check(a._cache.keys() == keys, "%d pops, %d engines, the one-shots and the loops rendered nothing" % [POPS, voices.size()])

	# ---- the birds: each call is the worker's, new, and only one is held
	var birds: Array[float] = []
	var calls := {}
	while birds.size() < BIRDS:
		amb._next_bird = 0.0
		var chirp := amb._chirp
		t0 = Time.get_ticks_usec()
		amb.update(0.0, 1.0, 0.0, 1.0)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if amb._chirp != chirp:
			birds.append(ms)
			calls[chirp.notes[0].data] = true
			_check_quiet(chirp.notes.size() == chirp.at.size() and chirp.notes.size() >= 2, "a call with all its notes")
		await get_tree().process_frame
	_check(calls.size() == BIRDS, "%d birds, %d different calls" % [BIRDS, calls.size()])
	_check(a._cache.keys() == keys, "the birds leave nothing in the cache")

	# ---- the same sounds as rendered here, and what that costs
	var here: Array[float] = []
	var same := true
	for key: String in pop_keys:
		var part := key.split("_")
		t0 = Time.get_ticks_usec()
		var s := a._render_burst("bandpass", float(part[2]), GameAudio.POP_Q, float(part[4]))
		here.append((Time.get_ticks_usec() - t0) / 1000.0)
		same = same and s.data == (a._cache[key] as AudioStreamWAV).data
	_check(same, "the thread's pops are the main thread's, byte for byte")
	var here_birds: Array[float] = []
	for i in 20:
		var c := Ambience.Chirp.new()
		t0 = Time.get_ticks_usec()
		c.render()
		here_birds.append((Time.get_ticks_usec() - t0) / 1000.0)
	_times("a pop: rendered on the main thread", here)
	_times("a frame with a pop", pops)
	_times("a bird: rendered on the main thread", here_birds)
	_times("a frame with a bird", birds)
	# medians (sorted by _times): the computer is shared, a single worst frame says nothing
	_check(pops[POPS / 2] < here[here.size() / 2] * 0.25, "a frame with a pop costs under a quarter of rendering one")
	_check(birds[BIRDS / 2] < here_birds[10] * 0.25, "a frame with a bird costs under a quarter of rendering one")

	# ---- the rounding: the worst pitch is half-way between two prepared ones
	var worst := 0.0
	var ratio := pow(GameAudio.POP_HZ.y / GameAudio.POP_HZ.x, 1.0 / (GameAudio.POP_PITCHES - 1))
	for k in GameAudio.POP_PITCHES - 1:
		var drawn := GameAudio.POP_HZ.x * pow(ratio, k + 0.499)
		var asked := _bands(drawn)
		var played := _bands(GameAudio._pop_hz(drawn))
		for b in asked.size():
			worst = maxf(worst, absf(asked[b] - played[b]))
	print("the rounding changes a third-octave band by %.2f dB at most" % worst)
	_check(worst < BAND_DB, "a rounded pop has the spectrum of the one asked for")
	_check(GameAudio._pop_hz(1.0) == GameAudio.POP_HZ.x and GameAudio._pop_hz(9000.0) == GameAudio.POP_HZ.y, "a pitch out of range plays the nearest")

	car_sounds.dispose()
	amb.dispose()
	# freed while its thread is at work: waits for it and goes
	var b := GameAudio.new()
	add_child(b)
	b.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not is_instance_valid(b), "closing while the sounds are being prepared")
	print("synth_ahead: %s" % ("PASS" if _failed == 0 else "%d FAILED" % _failed))
	get_tree().quit(1 if _failed > 0 else 0)

## The pop's filter at this pitch, in dB, at third octaves from 100 Hz to 10 kHz: the spectrum of its impulse response.
func _bands(hz: float) -> PackedFloat32Array:
	var impulse := PackedFloat32Array()
	impulse.resize(1024)
	impulse[0] = 1.0
	var h := GameAudio.biquad("bandpass", hz, GameAudio.POP_Q, impulse)
	var out := PackedFloat32Array()
	for b in 21:
		var w := TAU * 100.0 * pow(2.0, b / 3.0) / GameAudio.RATE
		var re := 0.0
		var im := 0.0
		for i in h.size():
			re += h[i] * cos(w * i)
			im += h[i] * sin(w * i)
		out.append(10.0 * log(re * re + im * im) / log(10.0))
	return out

func _times(what: String, t: Array[float]) -> void:
	t.sort()
	print("%s: best %.3f, median %.3f, worst %.3f ms" % [what, t[0], t[t.size() / 2], t[-1]])

func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_check_quiet(ok, "")

func _check_quiet(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		if what != "":
			print("  FAIL ", what)
