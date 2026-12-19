class_name Drivetrain
extends RefCounted
## Engine, clutch and sequential gearbox. Gear 0 = neutral, -1 = reverse.
## The crankshaft and flywheel are a mass of their own (as Project Chrono's ChEngineShafts): with the clutch closed they
## turn with the driven wheels and weigh on them through the gear (first gear: ~6 kg m2 a wheel, the wheel itself 1.4),
## so a wheel spins up or locks far more slowly in a low gear than in a high one. Getting away and after a gear change
## the clutch slips: it passes what it can hold until the engine and the gearbox turn together.

const RPM_TO_RADS := (2.0 * PI) / 60.0
## Crankshaft, flywheel and clutch (kg m2), a racing engine's.
const INERTIA := 0.09
## What the clutch holds, x the engine's best torque.
const CLUTCH := 1.5
## The getaway: the clutch lets the engine settle on its launch revs in about this time (s).
const LAUNCH_TAU := 0.08
## Share of the torque that gets to the wheels (13 % lost in the gearbox, differential and driveshafts: the cars reach their published top speeds).
const EFFICIENCY := 0.87
## A turbo engine's torque without boost, and how fast the boost comes and goes (1/s; the anti-lag keeps the turbine
## spinning, so a quarter of a second, not the second of a road car).
const TURBO := {"off": 0.7, "up": 6.0, "down": 3.0}

var s: Dictionary
var rpm: float
var gear := 1
## Remaining shift time (s); drive is interrupted while > 0.
var shift_timer := 0.0
var _pending_gear := -999
var manual := false
var limiter_cut := false
## Power multiplier from engine damage (0.6..1).
var power_scale := 1.0
## The engine map's share of full power (CarSetup: the leaner maps save fuel).
var map_scale := 1.0
## Power multiplier from the air the engine breathes.
var air_scale := 1.0
## Out of fuel: the engine gets none.
var starved := false
var engine_torque := 0.0
var _auto_cooldown := 0.0
## The clutch closed, engine and wheels turning together.
var locked := false
## What the engine weighs at the driven axle(s) this step (kg m2, 0 while the clutch slips).
var reflected := 0.0
var _boost := 0.0
var _turbo := false
var _clutch_nm := 0.0
## The driven wheels' speed at the last step (rad/s).
var _wheel_omega := 0.0

func _init(specs: Dictionary) -> void:
	s = specs
	rpm = float(s.idleRpm)
	_turbo = s.get("aspiration", "na") == "turbo"
	for pt: Array in s.torqueCurve:
		_clutch_nm = maxf(_clutch_nm, float(pt[1]) * CLUTCH)

func torque_at(r: float) -> float:
	var c: Array = s.torqueCurve
	if r <= c[0][0]:
		return c[0][1]
	for i in range(1, c.size()):
		if r <= c[i][0]:
			var t: float = (r - c[i - 1][0]) / (c[i][0] - c[i - 1][0])
			return c[i - 1][1] + (c[i][1] - c[i - 1][1]) * t
	return c[c.size() - 1][1]

func ratio(g: int = 999) -> float:
	if g == 999:
		g = gear
	if g == 0:
		return 0.0
	if g < 0:
		return -float(s.reverseRatio) * float(s.finalDrive)
	return float(s.gears[g - 1]) * float(s.finalDrive)

func request_shift(dir: int) -> void:
	var cur := gear if _pending_gear == -999 else _pending_gear
	var target := cur + dir
	if target > s.gears.size() or target < -1:
		return
	# a racing gearbox refuses a gear that would turn the engine past its limiter (the clutch then held the rear wheels
	# back with all it had: 32 degrees of slide for three taps at 176 km/h)
	if dir < 0 and target > 0 and absf(_wheel_omega * ratio(target)) / RPM_TO_RADS > float(s.limiterRpm):
		return
	if shift_timer > 0.0 and _pending_gear != -999:
		_pending_gear = target
		return
	_pending_gear = target
	shift_timer = float(s.shiftTimeMs) / 1000.0

## Immediate gear set (reverse engagement when stopped).
func set_gear(g: int) -> void:
	gear = g
	_pending_gear = -999
	shift_timer = 0.0

## Advance the engine. wheel_omega is the mean angular speed of the driven wheels (rad/s).
## Returns the torque delivered to the driven axle(s) (Nm, after gearing).
func update(dt: float, throttle: float, wheel_omega: float, speed_ms: float) -> float:
	_wheel_omega = wheel_omega
	if shift_timer > 0.0:
		shift_timer -= dt
		if shift_timer <= 0.0 and _pending_gear != -999:
			gear = _pending_gear
			_pending_gear = -999
	if not manual:
		_auto_shift(dt, throttle, speed_ms)

	var rt := ratio()
	var idle := float(s.idleRpm)
	var redline := float(s.redlineRpm)
	var limiter := float(s.limiterRpm)
	# (wheels turning against the gear turn the engine nowhere: the clutch slips, as getting away)
	var wheel_rpm := maxf(0.0, wheel_omega * rt) / RPM_TO_RADS
	var launch_rpm := idle + throttle * (redline * 0.45 - idle)

	# the engine's own torque at its revs
	if rpm >= limiter - 30.0:
		limiter_cut = true
	elif rpm < limiter - 250.0:
		limiter_cut = false
	var thr := 0.0 if (limiter_cut or starved) else throttle
	var full := torque_at(rpm) * power_scale * map_scale * air_scale
	var drag := (0.06 + 0.12 * (rpm / redline)) * full
	var pull := thr * full
	if _turbo:
		_boost += (throttle - _boost) * minf(1.0, dt * (TURBO.up if throttle > _boost else TURBO.down))
		pull *= TURBO.off + (1.0 - TURBO.off) * _boost
	var tq := pull - (1.0 - thr) * drag
	engine_torque = tq
	reflected = 0.0
	# rpm a Nm gives the free engine in this step
	var rpm_per_nm := dt / (INERTIA * RPM_TO_RADS)

	if rt == 0.0:
		locked = false
		rpm += (maxf(idle + throttle * (limiter - idle), idle * 0.9) - rpm) * (1.0 - exp(-dt * 12.0))
		rpm = minf(rpm, limiter)
		return 0.0
	if shift_timer > 0.0:
		# between two gears: the electronics blip or cut the engine towards the next gear's revs, as fast as it can
		locked = false
		engine_torque = 0.0
		var next := absf(wheel_omega * ratio(_pending_gear if _pending_gear != -999 else gear)) / RPM_TO_RADS
		rpm = clampf(next, rpm - 2.0 * drag * rpm_per_nm, rpm + full * rpm_per_nm)
		rpm = clampf(rpm, idle * 0.9, limiter)
		return 0.0
	if wheel_rpm < launch_rpm:
		# getting away (or too slow for the gear): the clutch slips, the engine held at its launch revs
		locked = false
		if throttle < 0.02:
			rpm += (idle - rpm) * (1.0 - exp(-dt * 12.0))
			return 0.0
		var tc := clampf(tq + (rpm - launch_rpm) * RPM_TO_RADS * INERTIA / LAUNCH_TAU, 0.0, _clutch_nm)
		rpm = clampf(rpm + (tq - tc) * rpm_per_nm, idle * 0.9, limiter)
		return tc * rt * EFFICIENCY
	if not locked:
		# just engaged: the clutch passes what it holds until the two turn together
		var sync := tq + (rpm - wheel_rpm) / rpm_per_nm
		if absf(sync) > _clutch_nm:
			sync = signf(sync) * _clutch_nm
			rpm = clampf(rpm + (tq - sync) * rpm_per_nm, idle * 0.9, limiter)
		else:
			locked = true
			rpm = minf(wheel_rpm, limiter)
		return sync * rt * EFFICIENCY
	rpm = minf(wheel_rpm, limiter)
	reflected = INERTIA * rt * rt
	return tq * rt * EFFICIENCY

func _auto_shift(dt: float, throttle: float, speed_ms: float) -> void:
	_auto_cooldown -= dt
	if gear <= 0 or shift_timer > 0.0 or _auto_cooldown > 0.0:
		return
	var up := float(s.redlineRpm) * (0.9 + 0.06 * throttle)
	if rpm > up and gear < s.gears.size() and speed_ms > 2.0:
		request_shift(1)
		_auto_cooldown = 0.35
		return
	if gear > 1:
		var lower: float = rpm * (float(s.gears[gear - 2]) / float(s.gears[gear - 1]))
		var down: float = float(s.redlineRpm) * (0.72 if throttle > 0.5 else 0.62)
		if lower < down:
			request_shift(-1)
			_auto_cooldown = 0.4
