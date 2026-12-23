extends Node
## A phone's driving in numbers (headless, deterministic): fingers on the on-screen pedals and steering (TouchControls,
## touch events at points of the widgets) through the whole input path (InputState.touch, InputSmoother, the car's
## filters, the phone's assists) on a flat pad. What the user meant by "when clicking braking and steering at the same
## time the car drifts and is impossible to control" and "he just do full brakes" (2026-12-22), measured:
##  - straight stops from 100 km/h with the finger low, in the middle and high on the brake pedal (the pedal's value,
##    the distance, the slip of the most locked tyre), and a short tap at 150 km/h;
##  - the brake and the steering pressed together at 100 and 160 km/h, turning in then braking, braking then turning
##    in: the largest yaw rate and body slip angle, whether the car spins, the speed it ends at;
##  - the steering alone (the grip used, so an assist does not cost the corner).
##   tools/godot/gd.sh tests/touch_drive_test.gd [-- carId]        (HZ=60: the phone's physics rate)

var TRACE := OS.get_environment("TRACE") != ""
var COLD := OS.get_environment("COLD") != ""
var GRIP := float(OS.get_environment("GRIP")) if OS.get_environment("GRIP") != "" else 1.0
var HZ := int(OS.get_environment("HZ")) if OS.get_environment("HZ") != "" else 120
var DT := 1.0 / HZ
## Past this body slip angle the car is spinning, not sliding (deg).
const SPIN_DEG := 25.0
## The slides and lock-ups are read above this speed (m/s, 40 km/h).
const MEASURE_MS := 40.0 / 3.6

var car: Dictionary
## The aids of the runs (empty: the defaults) and a grip factor (the wet), set by a section of the test.
var aids_set := {}
var grip_set := 1.0
## The player's own phone (read from the device, 2026-12-22): ABS off, TC 2 (the race adds stability on a touch screen).
const USER_AIDS := {"abs": false, "tc": 2, "stability": false, "steering": false}
## Wet: the grip the medium tyres keep on a wet road (about Tyres' wetGrip with some water).
const WET_GRIP := 0.6
var v: Vehicle
var world: Node3D
var tc: TouchControls
var kb := KeyboardInput.new({})
var smoother := InputSmoother.new()
var failures := 0
## The worst of every brake-and-steer run (deg), and whether any spun.
var worst_slip := 0.0
var spins := 0
## The straight stops: [pedal, distance, the most locked tyre's slip].
var stops: Array = []
var tap_peak := 0.0
var tap_lock := 0.0

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	Engine.physics_ticks_per_second = HZ
	_run.call_deferred()

# ------------------------------------------------------------------ the pad ---

func _fresh() -> void:
	if world != null:
		world.queue_free()
		await get_tree().physics_frame
	world = Node3D.new()
	add_child(world)
	var b := StaticBody3D.new()
	b.collision_layer = VehicleConsts.LAYER_TRACK
	b.collision_mask = 0
	b.set_meta("surface", "asphalt")
	var cs := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = Vector3(40000, 2, 40000)
	cs.shape = s
	b.add_child(cs)
	world.add_child(b)
	b.position = Vector3(0, -1, 0)
	v = Vehicle.new()
	v.auto_step = false
	# the phone's assists: the player's (the defaults) as a race on a touch screen gives them to the car
	var aids := RaceSession.touch_assists((aids_set if not aids_set.is_empty() else Settings.default_settings().assists).duplicate(), true)
	if OS.get_environment("NOABS") != "":
		aids.abs = false
	v.setup_car(car, GroundQuery.new(get_viewport().world_3d), aids, DamageState.new())
	world.add_child(v)
	await get_tree().physics_frame
	v.place(0, 0, 0, 0)
	v.set_air(20.0, 32.0, 1.225)
	v.fit_tyres(Tyres.COMPOUNDS.medium, 32.0)
	for w in v.wheels:
		w.temp = 40.0 if COLD else 85.0
	v.weather_grip = GRIP * grip_set
	smoother.reset()

## Up to speed straight on, the controls given directly (not the touch path).
func _to_speed(ms: float) -> void:
	var c := Controls.new()
	var n := 0
	while v.telemetry.forwardSpeed < ms and n < HZ * 60:
		c.throttle = 1.0
		v.step(DT, c)
		await get_tree().physics_frame
		n += 1
	for i in HZ / 2:
		c.throttle = clampf((ms - v.telemetry.forwardSpeed) * 0.6 + 0.12, 0.0, 1.0)
		v.step(DT, c)
		await get_tree().physics_frame

## One step through the phone's input path.
func _touch_step() -> void:
	var c := smoother.update(DT, kb, v.telemetry.forwardSpeed, v.is_reverse(), v.kbd.u_filt)
	v.step(DT, c)
	await get_tree().physics_frame

func _yaw_rate() -> float:
	return v.angular_velocity.dot(v.global_transform.basis.y)

# --------------------------------------------------------------- the fingers ---

func _rect(wname: String) -> Rect2:
	for w: TouchControls.Widget in tc.widgets:
		if w.name == wname:
			return w.rect
	return Rect2()

## A point of a widget: x and y as shares of its width and height (0, 0 the top left).
func _at(wname: String, x: float, y: float) -> Vector2:
	var r := _rect(wname)
	return r.position + r.size * Vector2(x, y)

func _down(index: int, pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = true
	tc._input(e)

func _drag(index: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	tc._input(e)

func _up(index: int, pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = false
	tc._input(e)

## The steering thumb (finger 1): full left in the arrow-button mode, or a drag of `amount` of full lock on the slider.
func _steer_down(amount: float) -> void:
	if str(TouchPrefs.get_pref("steer")) == "slider":
		var p := _at("steer", 0.5, 0.5)
		_down(1, p)
		_drag(1, p - Vector2(_rect("steer").size.x * 0.32 * amount, 0.0))
	else:
		_down(1, _at("steer", 0.25, 0.5))

# ------------------------------------------------------------------ the runs ---

## Brake with the finger `height` up the pedal (0 its bottom edge, 1 its top) from kmh straight on.
func _stop(kmh: float, height: float) -> void:
	await _fresh()
	await _to_speed(kmh / 3.6)
	var z0 := v.global_position.z
	_down(0, _at("brake", 0.5, 1.0 - height))
	var pedal: float = InputState.touch.brake
	var n := 0
	var lock := 0.0
	while v.telemetry.speed > 0.5 and n < HZ * 15:
		await _touch_step()
		if v.telemetry.speed > MEASURE_MS:
			for w in v.wheels:
				lock = minf(lock, w.slip_ratio)
		n += 1
	_up(0, _at("brake", 0.5, 1.0 - height))
	print("stop %3d km/h, finger %3d %% up the pedal: pedal %.2f, %.1f m, %.2f s, most locked tyre above 40 km/h %.0f %% slip" % [kmh, roundi(height * 100.0), pedal, v.global_position.z - z0, n * DT, lock * 100.0])
	stops.append([pedal, v.global_position.z - z0, lock])

## A tap (ms long) high on the brake at kmh: the most the brake reached, the speed lost, a flat spot.
func _tap(kmh: float, ms: float) -> void:
	await _fresh()
	await _to_speed(kmh / 3.6)
	var v0: float = v.telemetry.speed
	_down(0, _at("brake", 0.5, 0.1))
	var peak := 0.0
	var lock := 0.0
	for i in int(HZ * 1.0):
		if i == int(ms / 1000.0 * HZ):
			_up(0, _at("brake", 0.5, 0.1))
		await _touch_step()
		peak = maxf(peak, v.pedals.brake)
		for w in v.wheels:
			lock = minf(lock, w.slip_ratio)
	tap_peak = peak
	tap_lock = lock
	print("tap  %3d km/h, %3d ms high on the brake: brake up to %.2f, %.1f km/h lost, most locked tyre %.0f %% slip" % [kmh, roundi(ms), peak, (v0 - v.telemetry.speed) * 3.6, lock * 100.0])

## The brake (finger high on the pedal) and the steering, pressed in the order `how`, from kmh.
##  together: both at once; turn first: the steering 0.6 s before the brake; brake first: the brake 0.6 s before the
##  steering (trail-braking into a corner).
func _brake_steer(how: String, kmh: float, steer: float) -> void:
	await _fresh()
	await _to_speed(kmh / 3.6)
	var bmax := 0.0
	var ymax := 0.0
	var gmax := 0.0
	var heading0 := v.global_transform.basis.z
	var lead := int(HZ * 0.6)
	var brake_at := lead if how == "turn first" or how == "gas, turn" else 0
	var steer_at := lead if how == "brake first" else 0
	var n := 0
	# on the gas and turning, then off it and on the brake (the thumb slides from one pedal to the other)
	if how == "gas, turn":
		_down(2, _at("throttle", 0.5, 0.5))
	var spun := false
	var v_prev := v.linear_velocity
	while n < HZ * 4 and v.telemetry.speed > 3.0:
		if n == brake_at:
			if how == "gas, turn":
				_up(2, Vector2.ZERO)
			_down(0, _at("brake", 0.5, 0.1))
		if n == steer_at:
			_steer_down(steer)
		# off the brake in the corner, still turning; then on the gas
		if how == "brake off" and n == lead:
			_up(0, Vector2.ZERO)
		if how == "brake off" and n == 2 * lead:
			_down(2, _at("throttle", 0.5, 0.5))
		await _touch_step()
		n += 1
		# (at walking pace full lock turns the car round its rear axle: a large slip angle that is not a slide)
		if v.telemetry.speed > MEASURE_MS:
			bmax = maxf(bmax, absf(rad_to_deg(v.telemetry.slipBody)))
			ymax = maxf(ymax, absf(_yaw_rate()))
		var a := (v.linear_velocity - v_prev) / DT
		v_prev = v.linear_velocity
		gmax = maxf(gmax, Vector2(a.x, a.z).length() / 9.81)
		if TRACE and n % (HZ / 10) == 0:
			print("   %.1f s %3.0f km/h gear %d slip %5.1f deg yaw %5.2f brake %.2f steer %5.1f deg thr %.2f esc? %s abs %s" % [n * DT, v.telemetry.speed * 3.6, v.telemetry.gear, rad_to_deg(v.telemetry.slipBody), _yaw_rate(), v.pedals.brake, rad_to_deg(v.steer_angle), v.pedals.throttle, absf(v.telemetry.slipBody) > 0.09, v.telemetry.absActive])
		if bmax > SPIN_DEG:
			spun = true
			break
	var turned := rad_to_deg(heading0.signed_angle_to(v.global_transform.basis.z, Vector3.UP))
	_up(0, Vector2.ZERO)
	_up(1, Vector2.ZERO)
	_up(2, Vector2.ZERO)
	worst_slip = maxf(worst_slip, bmax)
	if spun:
		spins += 1
	var mode := str(TouchPrefs.get_pref("steer"))
	print("%-7s %-11s %3d km/h, steer %.1f: above 40 km/h yaw rate up to %.2f rad/s, body slip up to %4.1f deg, %.2f g, turned %3.0f deg, ends at %3.0f km/h%s" % [mode, how, kmh, steer, ymax, bmax, gmax, turned, v.telemetry.speed * 3.6, "  SPUN" if spun else ""])

## Braking hard from kmh while the steering thumb taps the arrow (0.3 s on, 0.2 s off), as a phone player steers
## with buttons: how much the brake swings with each tap (the sum of its moves), how far the yaw rate swings, the
## distance down to 60 km/h.
func _pulsed(kmh: float) -> void:
	await _fresh()
	await _to_speed(kmh / 3.6)
	var z0 := v.global_position
	_down(0, _at("brake", 0.5, 0.1))
	var travel := 0.0
	var last := 0.0
	var ylo := INF
	var yhi := -INF
	var bmax := 0.0
	var n := 0
	var dist := 0.0
	while v.telemetry.speed > 60.0 / 3.6 and n < HZ * 6:
		var phase := fmod(n * DT, 0.5)
		if phase < DT * 0.5:
			_steer_down(1.0)
		elif absf(phase - 0.3) < DT * 0.5:
			_up(1, Vector2.ZERO)
		await _touch_step()
		n += 1
		travel += absf(v.pedals.brake - last)
		last = v.pedals.brake
		if n > HZ / 2:
			ylo = minf(ylo, _yaw_rate())
			yhi = maxf(yhi, _yaw_rate())
		bmax = maxf(bmax, absf(rad_to_deg(v.telemetry.slipBody)))
	dist = (v.global_position - z0).length()
	_up(0, Vector2.ZERO)
	_up(1, Vector2.ZERO)
	check(travel < limits.travel, "tapping the steering arrow while braking does not pump the brake (it moved %.2f in all, under %.1f; 4.60 by the thumb before 2026-12-22)" % [travel, limits.travel])
	print("%-7s tapping the steering, braking from %3d km/h: brake moved %.2f in all, yaw rate %.2f .. %.2f rad/s, body slip up to %.1f deg, %.0f m to 60 km/h in %.2f s" % [str(TouchPrefs.get_pref("steer")), kmh, travel, ylo, yhi, bmax, dist, n * DT])

## The brake (thumb `height` up the pedal) and full lock pressed together from kmh, measured above 40 km/h: how long a
## front wheel is locked (slip under -50 %), the largest body slip, how much the car turns per 100 m travelled (the
## path's curvature: a locked front axle goes straight on), the distance to 40 km/h. Returns [lock s, deg per 100 m].
func _lock_run(label: String, kmh: float, height: float) -> Array:
	await _fresh()
	await _to_speed(kmh / 3.6)
	var h0 := v.global_transform.basis.z
	var p0 := v.global_position
	var locked := 0.0
	var bmax := 0.0
	var dist := 0.0
	var turned := 0.0
	var last_h := h0
	var last_p := p0
	var pedal := 0.0
	_down(0, _at("brake", 0.5, 1.0 - height))
	_steer_down(1.0)
	var n := 0
	while v.telemetry.speed > MEASURE_MS and n < HZ * 8:
		await _touch_step()
		n += 1
		pedal = maxf(pedal, v.pedals.brake)
		if v.wheels[0].slip_ratio < -0.5 or v.wheels[1].slip_ratio < -0.5:
			locked += DT
		bmax = maxf(bmax, absf(rad_to_deg(v.telemetry.slipBody)))
		var hz := v.global_transform.basis.z
		turned += absf(last_h.signed_angle_to(hz, Vector3.UP))
		dist += (v.global_position - last_p).length()
		last_h = hz
		last_p = v.global_position
	_up(0, Vector2.ZERO)
	_up(1, Vector2.ZERO)
	var per100 := rad_to_deg(turned) / maxf(1.0, dist) * 100.0
	print("%-34s %3d km/h: brake up to %.2f, a front wheel locked %.2f s, body slip up to %4.1f deg, turns %4.1f deg per 100 m, %3.0f m to 40 km/h" % [label, kmh, pedal, locked, bmax, per100, dist])
	return [locked, per100]

## The steering alone at kmh (throttle released after 0.2 s of holding it): the grip it reaches.
func _steer_only(kmh: float, steer: float) -> void:
	await _fresh()
	await _to_speed(kmh / 3.6)
	var gmax := 0.0
	var bmax := 0.0
	_steer_down(steer)
	for i in int(HZ * 1.5):
		await _touch_step()
		gmax = maxf(gmax, absf(_yaw_rate() * v.telemetry.forwardSpeed) / 9.81)
		bmax = maxf(bmax, absf(rad_to_deg(v.telemetry.slipBody)))
	_up(1, Vector2.ZERO)
	print("%-7s steer only  %3d km/h, steer %.1f: %.2f g, body slip up to %.1f deg, ends at %3.0f km/h" % [str(TouchPrefs.get_pref("steer")), kmh, steer, gmax, bmax, v.telemetry.speed * 3.6])

## The player's own aids (ABS off, TC 2), the arrow buttons: the brake full at a touch, then the analog brake with the
## thumb in the middle of the pedal, against the phone's defaults (ABS on), dry and wet, braking with full lock.
func _abs_off() -> void:
	TouchPrefs.set_pref("steer", "buttons")
	var style0 := str(TouchPrefs.get_pref("brake"))
	for wet: bool in [false, true]:
		grip_set = WET_GRIP if wet else 1.0
		for kmh: float in [100.0, 160.0, 220.0]:
			aids_set = {}
			TouchPrefs.set_pref("brake", "full")
			var ref: Array = await _lock_run("%s ABS on (the default), full" % ("wet" if wet else "dry"), kmh, 0.9)
			aids_set = USER_AIDS
			var full: Array = await _lock_run("%s ABS off, TC 2, full at a touch" % ("wet" if wet else "dry"), kmh, 0.9)
			TouchPrefs.set_pref("brake", "analog")
			var mid: Array = await _lock_run("%s ABS off, TC 2, thumb mid-pedal" % ("wet" if wet else "dry"), kmh, 0.5)
			abs_off_runs.append([wet, kmh, ref, full, mid])
	aids_set = {}
	grip_set = 1.0
	TouchPrefs.set_pref("brake", style0)
	var worst_ratio := INF
	for r: Array in abs_off_runs:
		check(r[2][0] == 0.0, "%s %d km/h: with ABS (the phone's default) no front wheel locks braking with full lock" % ["wet" if r[0] else "dry", r[1]])
		worst_ratio = minf(worst_ratio, r[3][1] / maxf(0.1, r[2][1]))
	# (what ABS off costs a touch player: why an old phone save gets ABS back once, Settings.phone_aids_once)
	print("ABS off, full at a touch: the car turns at worst %.0f %% as much as with ABS" % (worst_ratio * 100.0))

var abs_off_runs: Array = []

## The limits of the checks by kind of car, from what each measured (2026-12-23, 60 Hz), no spin for any:
##  - a GT3 (slicks, aero): the brake moved 2.93 tapping the arrow, 3.3 deg of body slip at worst;
##  - a road car on road tyres (Tenra 86R): its slower steering eases the brake later (3.95), and it slides: 8.9 deg
##    with full lock and no pedal at 120 km/h, 11.7 back on the throttle at full lock after braking;
##  - a formula car (Corsa FB-24): 2.39; 9.6 deg back on the throttle at full lock after braking.
const LIMITS := {"gt": {"travel": 3.0, "slip": 6.0}, "road": {"travel": 4.2, "slip": 13.0}, "formula": {"travel": 3.0, "slip": 11.0}}
var limits: Dictionary = LIMITS.gt

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	car = CarsDb.by_id(args[1] if args.size() > 1 else "2024_porsche_992_gt3_r")
	limits = LIMITS.road if str(car.specs.get("tyreType", "slick")) == "road" else (LIMITS.formula if str(car.get("carClass", "")).begins_with("formula") else LIMITS.gt)
	print("%s (%d kg, %s), %d Hz, the phone's assists %s" % [car.name, car.specs.massKg, car.specs.drivetrain, HZ, RaceSession.touch_assists(Settings.default_settings().assists.duplicate(), true)])
	TouchPrefs.set_pref("steer", "buttons")
	# BRAKE=full: the brake full at a touch (the setting's other choice, and the phone before 2026-12-22)
	var style := OS.get_environment("BRAKE") if OS.get_environment("BRAKE") != "" else str(TouchPrefs.DEFAULTS.brake)
	TouchPrefs.set_pref("brake", style)
	print("brake pedal: %s" % style)
	tc = TouchControls.new()
	add_child(tc)
	tc.set_active(true)
	# ONLY=absoff: the ABS-off section alone
	if OS.get_environment("ONLY") == "absoff":
		await _abs_off()
		print("failures: %d" % failures)
		get_tree().quit(1 if failures > 0 else 0)
		return
	print("brake pedal %s, throttle %s, steering %s" % [_rect("brake"), _rect("throttle"), _rect("steer")])
	# (the analog brake's 30, 60 and 100 %)
	for h: float in [0.05, 0.35, 0.9]:
		await _stop(100.0, h)
	await _tap(150.0, 100.0)
	if style == "analog":
		check(absf(stops[0][0] - 0.3) < 0.01 and absf(stops[1][0] - 0.6) < 0.01 and stops[2][0] == 1.0, "the brake's pressure follows the thumb's height (%.2f, %.2f, %.2f)" % [stops[0][0], stops[1][0], stops[2][0]])
		check(stops[0][1] > stops[1][1] and stops[1][1] > stops[2][1], "a lighter brake stops longer (%.1f, %.1f, %.1f m)" % [stops[0][1], stops[1][1], stops[2][1]])
	for st: Array in stops:
		check(st[2] > -0.2, "the ABS holds every tyre short of a lock-up above 40 km/h (%.0f %%)" % (st[2] * 100.0))
	check(tap_peak < 0.75 and tap_lock > -0.1, "a 100 ms tap is part of the brake, no lock-up (%.2f, %.0f %%)" % [tap_peak, tap_lock * 100.0])
	for mode: String in ["buttons", "slider"]:
		TouchPrefs.set_pref("steer", mode)
		# (the slider at full travel is the arrow button's full lock: the same numbers)
		var amounts: Array = [1.0] if mode == "buttons" else [0.5]
		for amt: float in amounts:
			await _steer_only(120.0, amt)
			if mode == "buttons":
				await _pulsed(200.0)
			for kmh: float in [100.0, 160.0, 220.0]:
				for how: String in ["together", "turn first", "brake first", "gas, turn", "brake off"]:
					await _brake_steer(how, kmh, amt)
	print("worst body slip braking and steering %.1f deg, %d spins" % [worst_slip, spins])
	check(spins == 0 and worst_slip < limits.slip, "braking and steering together never spins the car, under %.0f deg of body slip above 40 km/h (%.1f)" % [limits.slip, worst_slip])
	await _abs_off()
	tc.set_active(false)
	print("failures: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)
