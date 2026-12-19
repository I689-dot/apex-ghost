class_name Wheel
extends RefCounted
## One wheel of the vehicle model (port of class Wheel in physics/vehicle.ts).

var key: String
var front: bool
var left: bool
## Hardpoint in car-local space (top of suspension travel).
var hx: float
var hy: float
var hz: float
var radius: float
## Spring length at full extension and the travel to the bump stop (ride height changes both).
var rest_len: float
var travel: float
var rest_len0: float
var travel0: float
var k: float
## The spring rate before the setup's springs (apply_setup scales it).
var k0: float
var c_bump: float
var c_rebound: float
var c_bump0: float
var c_rebound0: float
var inertia: float
var fz0: float
var driven := false

var compression := 0.0
## The wheel between the suspension's spring and the tyre's (VehicleConsts.UNSPRUNG_KG): its centre's distance below the
## hardpoint (m) and its speed along the suspension (m/s, up); what the suspension pushes the body with (N).
var hub := 0.0
var vw := 0.0
var fs := 0.0
## What the wishbones carry past the spring this step (N, up on the body, down on the wheel: VehicleConsts.CHASSIS).
var jack := 0.0
## This step's anti-roll bar (N/m), damping left after damage (x) and the thump of a flat spot (N).
var arb := 0.0
var damp := 1.0
var thump := 0.0
## The hardpoint (world) and its speed along the suspension; the road's distance below it, the lowest the tyre's round
## shape allows (INF: none).
var hp := Vector3.ZERO
var vh := 0.0
var ground_d := INF
var last_d := INF
var last_vh := 0.0
## The road's own rise or fall under the wheel since the last step (m).
var rise := 0.0
## The ground ray's hit (GroundQuery.cast_wheel).
var hit := false
var hit_dist := 0.0
var hit_pos := Vector3.ZERO
var hit_n := Vector3.UP
var hit_surface := "asphalt"
var contact := false
var surface := "asphalt"
## World-space contact point and normal.
var cp := Vector3.ZERO
var n := Vector3.UP
var omega := 0.0
var angle := 0.0
## A flat spot from a lock-up (0..1).
var flat_spot := 0.0
var steer := 0.0
var fz := 0.0
var slip_ratio := 0.0
var slip_angle := 0.0
var alpha_relax := 0.0
var fx := 0.0
var fy := 0.0
var drive_torque := 0.0
var brake_torque := 0.0
## Wheel centre offset below the hardpoint (m), for visuals.
var spring_len := 0.0
## How far the standing tread is stretched along and across the wheel (m, VehicleConsts.BRISTLE).
var bristle_x := 0.0
var bristle_y := 0.0
## The tread surface's temperature over the tyre's (C, VehicleConsts.TREAD).
var tread := 0.0
## Tyre temperature (C).
var temp := 35.0
## Tread worn away, 0 (new) .. 1 (down to the cords).
var wear := 0.0
## Brake disc temperature (C).
var brake_temp := 60.0
## ABS: the share of the pedal's torque this wheel's valve lets through (1 = all).
var abs_factor := 1.0
## The slip the ABS holds this wheel at (0: the ABS is not at work), and the pedal's torque before its valve (Nm).
var abs_target := 0.0
var pedal_torque := 0.0
## Water under the tyre now (0..1, WetFx puddles): grip lost to aquaplaning and drag through it.
var water := 0.0
var cold_psi := 22.5
var set_c := 32.0
var pressure := 22.5

func _init(wheel_key: String, geom_pos: Vector3, geom_radius: float, s: Dictionary, static_load: float) -> void:
	key = wheel_key
	front = key[0] == "F"
	left = key[1] == "L"
	radius = geom_radius
	travel = float(s.suspTravelM)
	k = float(s.springRateFront) if front else float(s.springRateRear)
	k0 = k
	var quarter_mass := static_load / VehicleConsts.G
	var crit := 2.0 * sqrt(k * quarter_mass)
	c_bump = crit * 0.32
	c_bump0 = c_bump
	c_rebound = crit * 0.55
	c_rebound0 = c_rebound
	fz0 = static_load
	var static_comp := static_load / k
	rest_len = travel * 0.55 + static_comp
	rest_len0 = rest_len
	travel0 = travel
	hx = geom_pos.x
	# the tyre is squashed a little under the car (its loaded radius): the body stands as high as the model has it
	hy = geom_pos.y + (rest_len - static_comp) - static_load / VehicleConsts.TYRE_RATE_N
	hz = geom_pos.z
	inertia = 1.1 + 2.2 * radius * radius
	spring_len = rest_len - static_comp
	hub = spring_len

## The car put down here: the wheel at its static height, nothing moving.
func settle() -> void:
	compression = fz0 / k
	hub = rest_len - compression
	spring_len = hub
	vw = 0.0
	# (both: the next step takes ground_d over as last_d)
	last_d = INF
	ground_d = INF
	fx = 0.0
	fy = 0.0
	bristle_x = 0.0
	bristle_y = 0.0
