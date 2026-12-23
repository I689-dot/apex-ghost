class_name InputSmoother
extends RefCounted
## Reads the keys, touch and controller into digital targets (port of InputSmoother in physics/input.ts). All smoothing
## happens inside the physics step (KeyboardDriver), never per render frame.

var out := Controls.new()

func _init() -> void:
	out.digital = true

## reverse: the keys swap meaning when reversing (S drives backwards, W brakes).
## Touch steering's share of full lock left at TOUCH_HS_V and above (the slip-based limit of KeyboardDriver still
## applies under it): a full tilt or a thumb at the end of the slider at speed spun the car (the user, 2026-11-24: "the
## steering wheel should be limited to avoid drifting with full tilt and steer"). Touch only: keys, pads and wheels
## unchanged (and the deterministic tests, which drive by keys or the AI).
const TOUCH_HS_KEEP := 0.55
const TOUCH_HS_V0 := 60.0 / 3.6
const TOUCH_HS_V := 200.0 / 3.6
## A touch brake eases off with the steering lock, as a driver trail-brakes (the AI brakes so too): up to this share
## less at full lock (the user, 2026-12-05: braking and steering on a phone "you drift and is impossible to drive").
## It follows the front wheels' steering (steer_now: KeyboardDriver.u_filt of the last step), not the thumb: by the
## thumb, every tap of an arrow button dropped the brake from full to 55 % at once and back on release, the car
## pitching with each (braking from 200 km/h tapping the arrow, 0.3 s on, 0.2 s off: the brake moved 4.60 in all and
## took 86 m to 60 km/h; by the wheels and the square below 2.93 and 71 m, tests/touch_drive_test.gd, 2026-12-22).
const TOUCH_TRAIL := 0.45

## steer_now: the front wheels' share of the steering limit after the last step (the touch brake's trail ease).
func update(_dt: float, kb: KeyboardInput, speed_ms: float, reverse: bool, steer_now: float = 0.0) -> Controls:
	var s: Dictionary = Settings.data
	# the player's keyboard ramps: a short tap is part throttle or brake
	KeyboardDriver.KB.thrUp = 1.0 / maxf(0.05, float(s.keyboard.throttleRamp))
	KeyboardDriver.KB.brkUp = 1.0 / maxf(0.05, float(s.keyboard.brakeRamp))
	KeyboardDriver.KB.rateScale = s.keyboard.steerSpeed
	var up := kb.held("throttle")
	var down := kb.held("brake")
	out.throttle = 1.0 if (down if reverse else up) else 0.0
	out.brake = 1.0 if (up if reverse else down) else 0.0
	out.handbrake = 1.0 if kb.held("handbrake") else 0.0
	var left := kb.held("steerLeft")
	var right := kb.held("steerRight")
	out.steer = 0.0 if left == right else (1.0 if left else -1.0)
	for src: Dictionary in [InputState.touch, InputState.pad, InputState.rig]:
		if not src.active:
			continue
		var thr := clampf(src.throttle, 0.0, 1.0)
		var brk := clampf(src.brake, 0.0, 1.0)
		if src == InputState.touch:
			# (by the square: little lock costs little brake, as the tyre's friction circle has it)
			var lock := clampf(absf(steer_now), 0.0, 1.0)
			brk *= 1.0 - TOUCH_TRAIL * lock * lock
		out.throttle = maxf(out.throttle, brk if reverse else thr)
		out.brake = maxf(out.brake, thr if reverse else brk)
		out.handbrake = maxf(out.handbrake, clampf(src.handbrake, 0.0, 1.0))
		# a wheel: its angle (a fraction of half its rotation) scaled to the car's lock (soft lock), 1:1
		var st: float = src.steer
		if (src == InputState.pad and InputState.pad.wheel) or src == InputState.rig:
			st = src.steer * float(s.wheel.rotationDeg) / InputState.wheel.carLockDeg
		elif src == InputState.touch:
			var k := clampf((absf(speed_ms) - TOUCH_HS_V0) / (TOUCH_HS_V - TOUCH_HS_V0), 0.0, 1.0)
			st *= lerpf(1.0, TOUCH_HS_KEEP, k)
		if out.steer == 0.0:
			out.steer = clampf(st, -1.0, 1.0)
	# a wheel drives the steering directly, as a real one: no keyboard or pad filters
	var wheel_on: bool = (InputState.pad.active and InputState.pad.wheel) or InputState.rig.active
	out.digital = not (wheel_on and not left and not right)
	# a key held for steering wins; otherwise a connected controller makes the filters proportional
	out.analog = (InputState.pad.active or InputState.rig.active) and not left and not right and not (InputState.touch.active and InputState.touch.steer != 0.0)
	return out

func reset() -> void:
	out.throttle = 0.0
	out.brake = 0.0
	out.steer = 0.0
	out.handbrake = 0.0
