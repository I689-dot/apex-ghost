extends SceneTree
## ai_learn.gd without a window: the same rule (each 25 m stretch keeps the plan's grip that gave its best time; off the
## road or sliding takes grip away), on the AI lap test's set-up (ailap.gd: the car and the driver alone, the game's own
## physics at a fixed step, as fast as the machine runs it), so every circuit can learn at once. The tyres are new on
## each lap: in the session's learner they wore out (a learning car slides), and its last laps taught worn tyres' grip.
## Writes data/ai_learned/<layout>.json (OUT=<path>: there instead). Keep it only if ailap.gd is better with it.
## SKILL=0.97: a bot of that skill (it drives another line: what 1.0 learned threw it off at two corners of Shanghai).
##   TRACK=suzuka LAPS=12 godot --headless --path godot --fixed-fps 120 -s tests/ai_learn_headless.gd

const HZ := 120
const BIN := 25.0
const STEP := 0.04
const DOWN := 0.955
## Stretches counted after each one (its exit): 3 x 25 m.
const EXIT := 3

func _initialize() -> void:
	Engine.physics_ticks_per_second = HZ
	_run.call_deferred()

func _run() -> void:
	var track_id := OS.get_environment("TRACK")
	var laps := int(OS.get_environment("LAPS")) if OS.get_environment("LAPS") != "" else 12
	var found := TrackData.list_layouts().filter(func(l: Dictionary) -> bool: return l.id == track_id)
	if found.is_empty():
		print("no layout ", track_id)
		quit(1)
		return
	var track := TrackData.load_layout(found[0])
	var car: Dictionary = CarsDb.selectable()[0]
	var holder := Node3D.new()
	root.add_child(holder)
	TrackCollision.build(holder, track)
	var gq := GroundQuery.new(root.world_3d)
	await physics_frame
	gq.patches = RoadPatches.build(track, gq.height_below)
	var v := Vehicle.new()
	v.auto_step = false
	v.setup_car(car, gq, AiDriver.BOT_ASSISTS.duplicate(), DamageState.new())
	holder.add_child(v)
	await physics_frame
	var g: Dictionary = track.grid[0]
	v.place(g.p[0], g.p[1], g.p[2], g.yaw)
	v.set_air(20.0, 32.0, 1.225)
	v.wetness = 0.0
	_new_tyres(v)
	var tr := RaceTracker.new(track, 0.0, 1)
	tr.add_player("ai")
	var ai := AiDriver.new(track, v, float(OS.get_environment("SKILL")) if OS.get_environment("SKILL") != "" else 1.0, 0.0)
	ai.human = false
	var L: float = track.length
	var nb := ceili(L / BIN)
	var mult := PackedFloat32Array()
	mult.resize(nb)
	mult.fill(1.0)
	ai.set_learned(_per_point(track, mult))
	var line := AiDriver.racing_line_for(track)
	var best_cost := PackedFloat32Array()
	best_cost.resize(nb)
	best_cost.fill(INF)
	var best_mult := mult.duplicate()
	var step := PackedFloat32Array()
	step.resize(nb)
	step.fill(STEP)
	var bin_t := PackedFloat32Array()
	var worst_err := PackedFloat32Array()
	var worst_slip := PackedFloat32Array()
	var bad := PackedByteArray()
	for a: Variant in [bin_t, worst_err, worst_slip, bad]:
		a.resize(nb)
	var dt := 1.0 / HZ
	var t := 0.0
	var hint := -1
	var prev_s := -1.0
	var lap_start := -1.0
	var lap_times: Array = []
	var reset_seen := false
	var cl: Array = track.centerline
	var n := cl.size() / 3
	while lap_times.size() < laps and t < 60.0 * 60.0 * 3.0:
		var pr: RaceTracker.PlayerRaceState = tr.players["ai"]
		var cp := -1.0
		if pr.passed >= 0:
			var gates: Array = track.gates
			cp = gates[posmod(pr.next_gate - 1 + gates.size(), gates.size())].s
		ai.update(dt, true, v.weather_grip * v.tyre_grip_avg(), cp)
		var asked := ai.reset_requested
		if asked:
			ai.reset_requested = false
			var q := v.global_position
			tr.ingest("ai", t * 1000.0 + 1.0, q.x, q.y, q.z, true)
			# put back after a crash: less grip on the way into it at once, not at the lap's end (it never got there: the
			# same crash again and again, ten minutes at Shanghai, for good on the Nordschleife)
			# (and looked for on the whole lap: within 60 points of the crash it was not found again)
			hint = -1
			var kr := clampi(int(prev_s / BIN), 0, nb - 1)
			for back in 8:
				var kc := posmod(kr + 1 - back, nb)
				mult[kc] = maxf(0.75, mult[kc] * 0.95)
				best_mult[kc] = mult[kc]
				best_cost[kc] = INF
			ai.set_learned(_per_point(track, mult))
		v.step(dt, ai.controls)
		await physics_frame
		t += dt
		var p := v.global_position
		hint = TrackMath.nearest_centerline_index(track, p.x, p.y, p.z, hint, 60)
		if int(t * HZ) % (HZ / 20) == 0:
			tr.ingest("ai", t * 1000.0, p.x, p.y, p.z, false)
		var s: float = track.cumS[hint]
		var b := clampi(int(s / BIN), 0, nb - 1)
		var nxt := (hint + 1) % n
		var tx: float = cl[nxt * 3] - cl[hint * 3]
		var tz: float = cl[nxt * 3 + 2] - cl[hint * 3 + 2]
		var tl := maxf(1e-6, sqrt(tx * tx + tz * tz))
		worst_err[b] = maxf(worst_err[b], absf(((p.x - line.x[hint]) * tz - (p.z - line.z[hint]) * tx) / tl))
		var off := 0
		for w in v.wheels:
			if w.contact:
				worst_slip[b] = maxf(worst_slip[b], absf(w.slip_angle) / v.tire.p.alpha_peak)
				if w.surface == "grass" or w.surface == "gravel" or w.surface == "sand":
					off += 1
		bin_t[b] += dt
		if off >= 2 or (asked and not reset_seen):
			bad[b] = 1
		reset_seen = asked
		if prev_s > L - 150.0 and s < 150.0:
			if lap_start >= 0.0:
				lap_times.append(t - lap_start)
				var ups := 0
				var downs := 0
				for k in nb:
					var cost := 0.0
					for e in EXIT + 1:
						cost += bin_t[(k + e) % nb]
					if bad[k] == 1 or worst_err[k] > 2.2 or worst_slip[k] > 1.5:
						# off the road or sliding: less grip here and in the braking zone before, the best forgotten
						for back in 3:
							var kb := posmod(k - back, nb)
							mult[kb] = maxf(0.8, mult[kb] * (DOWN if back == 0 else 0.975))
							best_mult[kb] = mult[kb]
							best_cost[kb] = INF
						downs += 1
					elif cost < best_cost[k] - 0.004:
						# faster: keep it, and go further the same way
						best_cost[k] = cost
						best_mult[k] = mult[k]
						mult[k] = clampf(mult[k] * (1.0 + step[k]), 0.8, 1.35)
						ups += 1
					else:
						# no better: back to the best, a smaller step the other way
						step[k] = -step[k] * 0.5 if absf(step[k]) > 0.004 else STEP
						mult[k] = clampf(best_mult[k] * (1.0 + step[k]), 0.8, 1.35)
				ai.set_learned(_per_point(track, mult))
				var sum := 0.0
				for x in best_mult:
					sum += x
				print("%s lap %d: %.3f s  (%d stretches improved, %d off or sliding; best plan mean grip x%.3f)" % [track_id, lap_times.size(), lap_times.back(), ups, downs, sum / nb])
			lap_start = t
			_new_tyres(v)
			bin_t.fill(0.0)
			worst_err.fill(0.0)
			worst_slip.fill(0.0)
			bad.fill(0)
		prev_s = s
	var path := OS.get_environment("OUT") if OS.get_environment("OUT") != "" else ProjectSettings.globalize_path("res://data/ai_learned/%s.json" % track_id)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"layout": track_id, "binM": BIN, "car": car.id, "lapTimes": lap_times.map(func(x: float) -> float: return snappedf(x, 0.001)),
		"mult": Array(best_mult).map(func(x: float) -> float: return snappedf(x, 0.001))}))
	f.close()
	print("LEARNED ", track_id, " -> ", path)
	quit()

static func _new_tyres(v: Vehicle) -> void:
	v.fit_tyres(Tyres.COMPOUNDS.medium, 32.0)
	v.weather_grip = Tyres.compound_grip(v.compound, 0.0, 0.0)

static func _per_point(track: Dictionary, mult: PackedFloat32Array) -> PackedFloat32Array:
	var cum: Array = track.cumS
	var out := PackedFloat32Array()
	out.resize(cum.size())
	for i in cum.size():
		out[i] = mult[clampi(int(cum[i] / BIN), 0, mult.size() - 1)]
	return out
