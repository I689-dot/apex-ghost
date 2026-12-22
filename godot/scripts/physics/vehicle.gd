class_name Vehicle
extends RigidBody3D
## The car: a Jolt rigid body with a custom raycast-wheel model (port of physics/vehicle.ts).
## Each corner is a wheel on two springs (the suspension's above it, the tyre's below), so the tyre's load, the body's
## ride and the wheel's hop over kerbs are three different things; the tyre slips by the magic formula at speed and holds
## by its bristles at a standstill (after Project Chrono's vehicle models, BSD-3: assets_static/physics/LICENSE-chrono.txt).
## Local axes are the web game's: +X left, +Y up, +Z forward. Everything is computed in _physics_process, once per
## fixed step, before the physics server steps; forces are applied with apply_force (cleared by the server each step).

const C = preload("res://scripts/physics/vehicle_consts.gd")

## Ground rays: ground.cast(origin, dir, max_dist) -> {} or {dist, pos, normal, surface}. Must ignore the car itself.
var ground: GroundQuery
var car: Dictionary
var specs: Dictionary
var damage: DamageState
var assists := {"tc": 0, "abs": true, "stability": false, "steering": false}

var mass_kg: float
var com_y: float
var com_z: float
var wheelbase: float
var track_width: float
var max_steer: float
var wheels: Array[Wheel] = []
var drivetrain: Drivetrain
var tire := TireModel.new()
var kbd := KeyboardDriver.new()
var _base_inertia: Vector3
var steer_angle := 0.0
## Effective pedal values after filtering (brake lights and HUD).
var pedals := {"throttle": 0.0, "brake": 0.0}
var _motion := {"vx": 0.0, "vy": 0.0, "r": 0.0, "a": 1.3, "b": 1.3, "wheelbase": 2.6, "maxLockRad": 0.4, "alphaPeak": 0.115}
## Grip of the fitted compound for the current water on the track.
var weather_grip := 1.0
## Rubber on the track (VehicleConsts.track_rubber).
var rubber := 1.0
var compound: Dictionary = Tyres.COMPOUNDS.medium
## Track water 0..1 (tyre wear).
var wetness := 0.0
## The track's puddles (WetFx), or null: each wheel asks how much water is under it.
var puddles: WetFx = null
## Aerodynamic wake of a car ahead.
var wake := {"drag": 1.0, "downforce": 1.0, "strength": 0.0}
## Pit lane speed limiter (m/s), or -1 when off.
var speed_limit_ms := -1.0
## Fuel on board (l), or -1 without the fuel rule.
var fuel_l := -1.0
var fuel_used_l := 0.0
var _mass_timer := 0.0
var setup: Dictionary = C.neutral_setup()
var ambient_c := 20.0
var track_c := 25.0
var air_density: float = C.RHO
var frozen := false
var telemetry := {
	"speed": 0.0, "forwardSpeed": 0.0, "rpm": 0.0, "gear": 1, "slipBody": 0.0, "absActive": false, "tcActive": false,
	"airborne": 0.0, "surfaceRumble": 0.0, "longAccel": 0.0, "latAccel": 0.0,
}
## Hard hits since the last consume_impacts(): [{impulse: Vector3, point: Vector3 (global), other: Node}].
const MAX_IMPACTS := 32
var impacts: Array = []
## Set by the session: the driver's controls for the next step, and whether this car steps itself.
var controls := Controls.new()
var auto_step := true

var _reverse_timer := 0.0
var _tc_cut := 0.0
var _prev_vel := Vector3.ZERO
var _contact_on := false
var _walls_on := true
var _pre_vel := Vector3.ZERO
var _pre_ang := Vector3.ZERO
var _last_good := Transform3D.IDENTITY
## Faster than this (m/s) is a solver blow-up, not driving (the tracker rejects 115 m/s as implausible).
const BLOWUP_MS := 200.0
var _shape: CollisionShape3D
var _material := PhysicsMaterial.new()
## The setup's alignment, differential, ducts and engine map (apply_setup): static camber (deg, front / rear), toe
## (rad; front negative = out, rear positive = in), the differential's preload (Nm) and coast lock, the brake ducts'
## cooling, the map's fuel use.
var _camber: Array = [-3.0, -2.5]
var _toe: Array = [0.0, 0.0]
var _diff_preload := 110.0
var _diff_coast := 0.55
var _ducts := 1.0
var _map_fuel := 1.0

## Build the car from its cars.json entry. Call before adding to the tree.
func setup_car(car_entry: Dictionary, ground_query: GroundQuery, assist_set: Dictionary, damage_state: DamageState) -> void:
	car = car_entry
	specs = car.specs
	ground = ground_query
	assists = assist_set
	damage = damage_state
	mass_kg = float(specs.massKg)
	wheelbase = float(car.wheelbase)
	track_width = (float(car.trackFront) + float(car.trackRear)) / 2.0
	max_steer = deg_to_rad(float(specs.maxSteerDeg))
	var zf: float = car.wheels.FL.position[2]
	var zr: float = car.wheels.RL.position[2]
	com_z = zr + (zf - zr) * float(specs.weightFront)
	com_y = float(specs.comHeightM)
	drivetrain = Drivetrain.new(specs)
	# the road classes run road tyres (the class cars, tools/godot/class-cars.json); every other car a slick
	tire = TireModel.new(TireModel.ROAD if str(specs.get("tyreType", "slick")) == "road" else TireModel.SLICK)
	compound = _own_compound(compound)

	can_sleep = false
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.05
	gravity_scale = 1.0
	# no continuous collision detection: at 120 Hz a car moves under 0.7 m per step, far less than its own size
	continuous_cd = false
	contact_monitor = true
	max_contacts_reported = 8

	var L: float = car.dims.length
	var W: float = car.dims.width
	var H: float = minf(car.dims.height, 1.3)
	# the body only needs to hit walls and barriers (the wheels carry the car), so it starts 30 cm up
	var bottom := 0.3
	var hx := W * 0.44
	var hy := maxf(0.22, (H * 0.8 - bottom) / 2.0)
	var hz := L * 0.46
	_material.friction = 0.35
	_material.bounce = 0.05
	physics_material_override = _material
	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(hx * 2.0, hy * 2.0, hz * 2.0)
	_shape.shape = box
	_shape.position = Vector3(0.0, bottom + hy, (zf + zr) / 2.0)
	add_child(_shape)
	collision_layer = C.LAYER_CAR
	collision_mask = C.LAYER_TRACK | C.LAYER_WALL

	var m := mass_kg
	_base_inertia = Vector3((m / 12.0) * (H * H + L * L) * 0.75, (m / 12.0) * (W * W + L * L) * 0.8, (m / 12.0) * (W * W + H * H) * 0.7)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, com_y, com_z)
	mass = m
	inertia = _base_inertia

	var front_load := m * C.G * float(specs.weightFront) / 2.0
	var rear_load := m * C.G * (1.0 - float(specs.weightFront)) / 2.0
	# symmetric axles for the physics (source models are a few millimetres lopsided, which would pull)
	var geom := {}
	for pair: Array in [["FL", "FR"], ["RL", "RR"]]:
		var wa: Dictionary = car.wheels[pair[0]]
		var wb: Dictionary = car.wheels[pair[1]]
		var x: float = (absf(wa.position[0]) + absf(wb.position[0])) / 2.0
		var y: float = (wa.position[1] + wb.position[1]) / 2.0
		var z: float = (wa.position[2] + wb.position[2]) / 2.0
		var r: float = (wa.radius + wb.radius) / 2.0
		geom[pair[0]] = [Vector3(x, y, z), r]
		geom[pair[1]] = [Vector3(-x, y, z), r]
	for k: String in ["FL", "FR", "RL", "RR"]:
		var g: Array = geom[k]
		wheels.append(Wheel.new(k, g[0], g[1], specs, front_load if k[0] == "F" else rear_load))
	for w in wheels:
		w.driven = specs.drivetrain == "AWD" or (not w.front if specs.drivetrain == "RWD" else w.front)

## The air of the session (temperatures() in the shared weather code).
func set_air(air_c: float, track_temp_c: float, density: float) -> void:
	ambient_c = air_c
	track_c = track_temp_c
	air_density = density
	drivetrain.air_scale = C.engine_air_scale(specs, density)

## The compound a car runs when it is fitted `comp`: a road car keeps its road tyres (Tyres.ROAD), whatever a menu or a bot
## asked for.
func _own_compound(comp: Dictionary) -> Dictionary:
	return Tyres.ROAD if str(specs.get("tyreType", "slick")) == "road" else comp

## A new set of tyres (pit stop): new tread, garage temperature, pressures set now.
func fit_tyres(comp_in: Dictionary, temp_c: float) -> void:
	var comp := _own_compound(comp_in)
	compound = comp
	for w in wheels:
		w.wear = 0.0
		w.flat_spot = 0.0
		w.temp = temp_c
		w.set_c = temp_c
		var s: Variant = setup.pressure
		w.cold_psi = s[0 if w.front else 1] if s != null else C.ideal_cold_psi(comp.optimumC, temp_c)
		w.pressure = w.cold_psi

## One new tyre (the pit crew fits them one at a time).
func fit_wheel(i: int, comp_in: Dictionary, temp_c: float) -> void:
	var comp := _own_compound(comp_in)
	compound = comp
	var w := wheels[i]
	w.wear = 0.0
	w.temp = temp_c
	w.set_c = temp_c
	var s: Variant = setup.pressure
	w.cold_psi = s[0 if w.front else 1] if s != null else C.ideal_cold_psi(comp.optimumC, temp_c)
	w.pressure = w.cold_psi

## The garage setup: ride height and dampers. Before place().
func apply_setup(new_setup: Dictionary) -> void:
	setup = new_setup
	for w in wheels:
		var a := 0 if w.front else 1
		w.rest_len = w.rest_len0 + setup.ride[a]
		w.travel = maxf(0.02, w.travel0 + setup.ride[a])
		w.c_bump = w.c_bump0 * setup.bump[a]
		w.c_rebound = w.c_rebound0 * setup.rebound[a]
		w.k = w.k0 * float(setup.get("springs", [1.0, 1.0])[a])
	var n := C.neutral_setup()
	_camber = setup.get("camber", n.camber)
	var toe: Array = setup.get("toe", n.toe)
	_toe = [deg_to_rad(float(toe[0])), deg_to_rad(float(toe[1]))]
	_diff_preload = float(setup.get("diffPreload", n.diffPreload))
	_diff_coast = float(setup.get("diffCoast", n.diffCoast))
	_ducts = float(setup.get("ducts", n.ducts))
	drivetrain.map_scale = float(setup.get("mapPower", 1.0))
	_map_fuel = float(setup.get("mapFuel", 1.0))

## Fuel load (the fuel rule): the car's mass follows it. Pass -1 for no fuel rule.
func set_fuel(litres: float) -> void:
	fuel_l = -1.0 if litres < 0.0 else clampf(litres, 0.0, C.FUEL.tankL)
	_update_mass()

func _update_mass() -> void:
	var m := mass_kg + (0.0 if fuel_l < 0.0 else (fuel_l - C.FUEL.refL) * C.FUEL.kgPerL)
	mass = m
	inertia = _base_inertia * (m / mass_kg)

## Cars collide with each other (the contact rule) or pass through (ghosts).
func contact_on() -> bool:
	return _contact_on

func set_contact(on: bool) -> void:
	_contact_on = on
	_apply_groups()

## The body against the circuit's walls and barriers (off for a bot in the pit lane).
func set_walls(on: bool) -> void:
	_walls_on = on
	_apply_groups()

func _apply_groups() -> void:
	var m := C.LAYER_TRACK | C.LAYER_GARAGE
	if _walls_on:
		m |= C.LAYER_WALL
	if _contact_on:
		m |= C.LAYER_CAR | C.LAYER_PROXY
	# (off its own layer too: a body meets another when either looks for the other, so the solid cars still hit a car
	# that was not)
	collision_layer = C.LAYER_CAR if _contact_on else 0
	collision_mask = m

## Grip left in the tyres from wear and temperature, of the weaker axle (for the AI's speed profile).
func tyre_grip_avg() -> float:
	var f := 0.0
	var r := 0.0
	for w in wheels:
		var g := Tyres.wear_grip(w.wear) * C.tyre_temp_grip(w.temp, compound.optimumC)
		if w.front:
			f += g
		else:
			r += g
	return minf(f, r) / 2.0

func is_reverse() -> bool:
	return drivetrain.gear < 0

func shift(dir: int) -> void:
	drivetrain.request_shift(dir)

func world_com() -> Vector3:
	return global_transform * center_of_mass

## Teleport through the physics server (valid at any time, also with the body in the tree).
func _teleport(t: Transform3D, lin: Vector3, ang: Vector3) -> void:
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, lin)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, ang)
	global_transform = t
	linear_velocity = lin
	angular_velocity = ang

## Place the car (chassis origin at ground level) with a heading.
func place(x: float, y: float, z: float, yaw: float) -> void:
	# on the ground under (x, z) when it can be found: dropped from a few centimetres the car bounced on its springs
	var gh: Dictionary = ground.cast(Vector3(x, y + 1.2, z), Vector3.DOWN, 3.0)
	var gy: float = gh.pos.y + 0.005 if not gh.is_empty() else y + 0.05
	_teleport(Transform3D(Basis(Vector3.UP, yaw), Vector3(x, gy, z)), Vector3.ZERO, Vector3.ZERO)
	# another car may stand here (the last gate, where every stuck car is put back): not solid until it is clear of it
	# (SessionContact.pit_lane_contact). Two bots solid inside each other could not move, were put back on the same spot
	# every 4 s, and never finished the race
	if _contact_on:
		set_contact(false)
	for w in wheels:
		w.omega = 0.0
		w.settle()
		w.alpha_relax = 0.0
	# (held from the start: set down on a steep slope it gathered speed before its wheels were all on the road)
	_held = true
	kbd.reset()
	drivetrain.set_gear(1)
	drivetrain.rpm = float(specs.idleRpm)
	steer_angle = 0.0
	_pre_vel = Vector3.ZERO
	_pre_ang = Vector3.ZERO
	_prev_vel = Vector3.ZERO

## A car pushed under the road has nothing under its wheels and falls forever: the road within 2 m above its origin
## puts it back on top, upright, keeping heading and horizontal speed. Returns true if moved.
func rescue_below_ground() -> bool:
	var p := global_position
	var h: Dictionary = ground.cast(p + Vector3(0, 2, 0), Vector3.DOWN, 2.2)
	if h.is_empty() or h.surface == "wall" or h.pos.y < p.y + 0.3 or h.normal.y < 0.6:
		return false
	var fwd := global_transform.basis.z
	var yaw := atan2(fwd.x, fwd.z)
	var v := linear_velocity
	_teleport(Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, h.pos.y + 0.05, p.z)), Vector3(v.x, 0, v.z), Vector3(0, angular_velocity.y, 0))
	for w in wheels:
		w.settle()
	return true

## After a solver step in which this car touched another: cap what the contact did (CAR_CONTACT).
func limit_car_contact() -> void:
	var cc := C.CAR_CONTACT
	var v := linear_velocity
	var w := angular_velocity
	var d := Vector3(v.x - _pre_vel.x, 0.0, v.z - _pre_vel.z)
	var dh := d.length()
	if dh > cc.maxDv:
		d *= cc.maxDv / dh
	linear_velocity = Vector3(_pre_vel.x + d.x, _pre_vel.y + clampf(v.y - _pre_vel.y, -cc.maxDvy, cc.maxDvy), _pre_vel.z + d.z)
	# the angular change split along the car's axes: yaw (up) kept, roll (forward) and pitch (left) capped
	var b := global_transform.basis
	var dw := w - _pre_ang
	var up := dw.dot(b.y)
	var roll := clampf(dw.dot(b.z), -cc.maxDwTilt, cc.maxDwTilt)
	var pitch := clampf(dw.dot(b.x), -cc.maxDwTilt, cc.maxDwTilt)
	angular_velocity = _pre_ang + up * b.y + roll * b.z + pitch * b.x

## The same after a step in which it touched a wall (WALL_CONTACT).
func limit_wall_contact(dt: float) -> void:
	var wc := C.WALL_CONTACT
	var v := linear_velocity
	# (what its own springs gave it last step is not the wall's doing: without that share a car rubbing a wall up a
	# climb sank onto the road: 60 m/s up a 300 m radius needs 12 m/s2)
	var own := maxf(0.0, (_a_force.y / mass - C.G) * dt)
	v.y = minf(v.y, maxf(_pre_vel.y, 0.0) + own + wc.maxDvy)
	linear_velocity = v
	var b := global_transform.basis
	var w := angular_velocity
	var roll0 := _pre_ang.dot(b.z)
	var pitch0 := _pre_ang.dot(b.x)
	var roll := clampf(clampf(w.dot(b.z), roll0 - wc.maxDwTilt, roll0 + wc.maxDwTilt), -wc.maxTilt, wc.maxTilt)
	var pitch := clampf(clampf(w.dot(b.x), pitch0 - wc.maxDwTilt, pitch0 + wc.maxDwTilt), -wc.maxTilt, wc.maxTilt)
	angular_velocity = b.y * w.dot(b.y) + b.z * roll + b.x * pitch

func consume_impacts() -> Array:
	var out := impacts
	impacts = []
	return out

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	# contact forces for the damage model: Rapier's threshold, a force of 4 x the car's mass
	var dt := state.step
	for i in state.get_contact_count():
		var imp := state.get_contact_impulse(i)
		# (at most MAX_IMPACTS kept: only the player's car is drained, each frame; a bot's list grew for the whole
		# session, 120 entries a second against a barrier: the audit, A-PERF-5)
		if imp.length() / dt > mass_kg * 4.0 and impacts.size() < MAX_IMPACTS:
			impacts.append({"impulse": imp, "point": state.get_contact_collider_position(i), "other": state.get_contact_collider_object(i)})

func _touching_car() -> bool:
	return (_touched_layers() & (C.LAYER_CAR | C.LAYER_PROXY)) != 0

## The layers of what this car touched in the last solver step (one look at the list serves every question).
func _touched_layers() -> int:
	var layers := 0
	for b in get_colliding_bodies():
		if b is CollisionObject3D:
			layers |= C.LAYER_CAR if b is Vehicle else (b as CollisionObject3D).collision_layer
	return layers

func _physics_process(dt: float) -> void:
	Prof.b("vehicle")
	_phys_inner(dt)
	Prof.e("vehicle")

func _phys_inner(dt: float) -> void:
	if not auto_step or ground == null:
		return
	var touched := _touched_layers()
	if (touched & (C.LAYER_CAR | C.LAYER_PROXY)) != 0:
		limit_car_contact()
	if (touched & (C.LAYER_WALL | C.LAYER_GARAGE)) != 0:
		limit_wall_contact(dt)
	step(dt, controls)
	_pre_vel = linear_velocity
	_pre_ang = angular_velocity

# ------------------------------------------------------------ the step ---
# One step in three parts, so the race can compute its cars side by side (SessionBots.step_bot_physics, a phone's
# frame): gather (the main thread: the body's state from the physics server and the wheels' ground rays), compute (any
# thread: only this car's own values, no engine call, no profiler), apply (the main thread: forces, velocity and mass
# changes, in the order the single step made them). step() runs the three in a row; the numbers are the same either way.

## The state gather took for compute, the forces and changes compute left for apply (preallocated: no allocation a step).
var _g_tf := Transform3D.IDENTITY
var _g_v := Vector3.ZERO
var _g_av := Vector3.ZERO
var _g_com := Vector3.ZERO
var _a_force := Vector3.ZERO
var _a_torque := Vector3.ZERO
var _a_frozen := false
## The brakes holding the stopped car (VehicleConsts.HOLD).
var _held := false
## Feel the road at VehicleConsts.ENVELOPE_X too (four more rays a wheel). Off for the AI's cars: they keep off the
## kerbs that need it, and twenty cars' rays are a phone's frame.
var envelope := true
var _a_mass := false
## compute running off the main thread (no profiler marks)
var _threaded := false

## One fixed physics step (before the physics server steps).
func step(dt: float, c: Controls) -> void:
	Prof.start()
	if not step_gather():
		return
	step_compute(dt, c)
	step_apply()

## The main thread's first part: the body's state, the wheels' ground rays. False when the safety net moved the car
## (no compute or apply this step).
func step_gather() -> bool:
	# safety net: a solver blow-up must never lose the car. A non-finite or absurd velocity or orientation counts as
	# one too, and what it left non-finite in the wheels is put right: the position alone was checked, and one bad
	# step left the tyres' and brakes' temperatures, the wear and the wheel speeds NaN for the rest of the session (the
	# car stuck at 2 m/s: the audit, A-PHYS-1)
	var gt := global_transform
	var lv := linear_velocity
	if not (gt.origin.is_finite() and gt.basis.is_finite() and lv.is_finite() and angular_velocity.is_finite() and lv.length_squared() < BLOWUP_MS * BLOWUP_MS):
		var g := _last_good
		_teleport(Transform3D(g.basis, g.origin + Vector3(0, 0.3, 0)), Vector3.ZERO, Vector3.ZERO)
		for w in wheels:
			w.omega = 0.0
			w.settle()
			w.tread = 0.0
			if not is_finite(w.temp):
				w.temp = track_c
			if not is_finite(w.brake_temp):
				w.brake_temp = ambient_c
			if not is_finite(w.wear):
				w.wear = 0.0
			if not (is_finite(w.alpha_relax) and is_finite(w.slip_ratio) and is_finite(w.slip_angle)):
				w.alpha_relax = 0.0
				w.slip_ratio = 0.0
				w.slip_angle = 0.0
		if not is_finite(drivetrain.rpm):
			drivetrain.rpm = float(specs.idleRpm)
		if not is_finite(_tc_cut):
			_tc_cut = 0.0
		return false
	_last_good = gt
	_g_tf = gt
	_g_v = linear_velocity
	_g_av = angular_velocity
	_g_com = world_com()
	var l := gt.basis.x
	var u := gt.basis.y
	var f := gt.basis.z
	var p := gt.origin
	var dmg := damage
	for i in 4:
		var w := wheels[i]
		var drop := dmg.ride_drop(i)
		var reach := w.rest_len + w.radius + drop + 0.05
		w.hp = p + l * w.hx + u * w.hy + f * w.hz
		ground.cast_wheel(w, w.hp, -u, reach, l)
		w.last_d = w.ground_d
		w.ground_d = INF
		if w.hit:
			var d := w.hit_dist
			if envelope:
				var r := w.radius
				for x in C.ENVELOPE_X:
					d = minf(d, ground.road_dist(w.hp + f * x, -u, reach) + r - sqrt(r * r - x * x))
			# (a damaged corner hangs lower: to its wheel the road is that much further down. The other way round, as the
			# web game has it, a flat tyre stood 45 mm high and carried the car)
			w.ground_d = d + drop
	return true

## The last part, on the main thread: what compute left, in the single step's order.
func step_apply() -> void:
	var v := _g_v
	if _a_frozen:
		linear_velocity = Vector3(v.x * 0.8, v.y, v.z * 0.8)
	if _a_mass:
		_update_mass()
	apply_central_force(_a_force)
	apply_torque(_a_torque)

## The middle part, on any thread: the car's model from gather's state, its forces left for apply.
func step_compute(dt: float, c: Controls) -> void:
	_a_frozen = false
	_a_mass = false
	var gt := _g_tf
	var bs := gt.basis
	var l := bs.x
	var u := bs.y
	var f := bs.z
	var p := gt.origin
	var v := _g_v
	var av := _g_av
	var com := _g_com
	var s := specs
	var dmg := damage

	var v_f := v.dot(f)
	var v_l := v.dot(l)
	var speed := v.length()
	var tel := telemetry
	tel.speed = speed
	tel.forwardSpeed = v_f
	tel.slipBody = atan2(v_l, absf(v_f)) if absf(v_f) > 3.0 else 0.0
	var dv := v - _prev_vel
	tel.longAccel = dv.dot(f) / dt
	tel.latAccel = dv.dot(l) / dt
	_prev_vel = v

	if frozen:
		_a_frozen = true

	if not _threaded:
		Prof.mark("v.pre")
	# ---------------------------------------------------- gear logic
	var dt2 := drivetrain
	var throttle_in := c.throttle
	var brake_in := c.brake
	var hb_torque := c.handbrake * 700.0
	if c.digital:
		var m := _motion
		m.vx = v_f
		m.vy = v_l
		m.r = av.dot(u)
		m.a = float(car.wheels.FL.position[2]) - com_z
		m.b = com_z - float(car.wheels.RL.position[2])
		m.wheelbase = wheelbase
		m.maxLockRad = max_steer
		m.alphaPeak = peak_slip(true)
		kbd.step(dt, c, m)
		throttle_in = kbd.throttle
		brake_in = kbd.brake
		hb_torque = kbd.handbrake_torque(speed)
	# pit lane speed limiter
	if speed_limit_ms >= 0.0 and v_f > speed_limit_ms:
		throttle_in = 0.0
		brake_in = maxf(brake_in, minf(0.7, (v_f - speed_limit_ms) * 0.25))
	pedals.throttle = throttle_in
	pedals.brake = brake_in
	var throttle := 0.0 if frozen else throttle_in
	var brake := brake_in
	if not dt2.manual or dt2.gear <= 0:
		# reverse engagement: hold brake while (almost) stopped
		if dt2.gear >= 1 and absf(v_f) < 0.8 and c.brake > 0.9 and c.throttle < 0.05:
			_reverse_timer += dt
			if _reverse_timer > 0.35:
				dt2.set_gear(-1)
		elif dt2.gear == -1 and absf(v_f) < 0.8 and c.brake > 0.9:
			_reverse_timer += dt
			if _reverse_timer > 0.2:
				dt2.set_gear(1)
		else:
			_reverse_timer = 0.0

	# ---------------------------------------------------- assists
	tel.tcActive = false
	if assists.tc > 0 and throttle > 0.0:
		var thr := 0.07 if assists.tc == 2 else 0.13
		var worst := 0.0
		for w in wheels:
			if w.driven and w.contact:
				worst = maxf(worst, absf(w.slip_ratio))
		var target := minf(0.85, maxf(0.0, (worst - thr) / 0.12))
		_tc_cut += (target - _tc_cut) * minf(1.0, dt * 25.0)
		if _tc_cut > 0.05:
			tel.tcActive = true
		throttle *= 1.0 - _tc_cut
	else:
		_tc_cut = 0.0
	var esc_brake := 0.0
	var esc_wheel := -1
	if assists.stability and absf(v_f) > 8.0:
		var beta0: float = tel.slipBody
		if absf(beta0) > 0.09:
			throttle *= 0.4
			esc_brake = minf(2500.0, (absf(beta0) - 0.09) * 20000.0)
			esc_wheel = 1 if beta0 > 0.0 else 0

	# ---------------------------------------------------- steering
	var steer: float = kbd.steer_angle if c.digital else clampf(c.steer, -1.0, 1.0) * max_steer
	if assists.steering and absf(v_f) > 6.0:
		steer += clampf(-float(tel.slipBody) * 0.8, -0.15, 0.15)
	var pull := dmg.alignment()
	steer_angle = clampf(steer, -max_steer, max_steer) + pull
	var ack := 0.12 * signf(steer_angle)
	wheels[0].steer = steer_angle * (1.0 + ack)
	wheels[1].steer = steer_angle * (1.0 - ack)
	wheels[2].steer = 0.0
	wheels[3].steer = 0.0
	# toe: each wheel turned a little in or out (left wheels one way, right the other)
	for w in wheels:
		var t: float = _toe[0 if w.front else 1]
		w.steer += -t if w.left else t

	if not _threaded:
		Prof.mark("v.gear_assist_steer")
	# ---------------------------------------------------- suspension
	var CH := C.CHASSIS
	var rumble := 0.0
	var flat := 0.0
	for w in wheels:
		w.vh = (v + av.cross(w.hp - com)).dot(u)
		w.fs = 0.0
		w.fz = 0.0
		w.water = 0.0
		flat = maxf(flat, w.flat_spot)
		if w.hit:
			w.cp = w.hit_pos
			w.n = w.hit_n
			w.surface = w.hit_surface
			rumble = maxf(rumble, C.SURFACE_PROPS[w.surface].bumpy)
			if puddles != null and w.surface != "grass":
				w.water = puddles.depth_at(w.cp.x, w.cp.z)
	tel.surfaceRumble = maxf(rumble, flat * 0.6 * minf(1.0, speed / 30.0))

	# spring, damper and anti-roll bar between the body and the wheel, the tyre's spring between the wheel and the road.
	# Each wheel's speed is solved at the end of its short step (backward Euler: stable at any of the setup's dampers);
	# the hardpoints' speed is held through the step
	var subs := C.WHEEL_SUBS
	var hs := dt / subs
	var m_h := C.UNSPRUNG_KG / hs
	var arb_f: float = s.antiRollFront
	var arb_r: float = s.antiRollRear
	var knee: float = CH.damperKnee
	var d_low: float = CH.damperLow
	var d_high: float = CH.damperHigh
	for i in 4:
		# what the road did under the wheel since the last step comes in over this one, not all at once
		var w := wheels[i]
		w.rise = 0.0
		w.arb = arb_f if w.front else arb_r
		w.damp = dmg.damper_scale(i)
		w.thump = 0.0
		if w.flat_spot > 0.01:
			w.thump = w.flat_spot * 2600.0 * minf(1.0, speed / 25.0) * pow(maxf(0.0, cos(w.angle)), 16.0)
		if w.ground_d != INF and w.last_d != INF:
			w.rise = w.ground_d - (w.last_d + w.last_vh * dt)
		w.last_vh = w.vh
		# the wishbones, from the tyre's forces of the last step: what the body's lean and dive do not see still lands on
		# the tyres, so the load moves across and along the car by all of the centre of mass's height
		var side: float = w.fy * (CH.rollFront if w.front else CH.rollRear) / absf(w.hx)
		var along: float = w.fx / wheelbase * com_y
		if w.fx < 0.0:
			along *= -CH.antiDive if w.front else CH.antiLift
		else:
			along *= 0.0 if w.front else CH.antiSquat
		w.jack = clampf((-side if w.left else side) + along, -0.6 * w.fz0, 1.5 * w.fz0) if w.hit and w.ground_d != INF else 0.0
	var rate_n := C.TYRE_RATE_N
	var kh := rate_n * hs + C.TYRE_DAMP_NS
	for sub in subs:
		var left := 1.0 - float(sub + 1) / subs
		var tau := (sub + 1) * hs
		for i in 4:
			var w := wheels[i]
			var other := wheels[i ^ 1]
			var arb := w.arb
			var comp := w.rest_len - w.hub
			var rate := w.vw - w.vh
			var ar := absf(rate)
			# a digressive damper: steep to the knee (roll and pitch), gentle beyond it (kerbs)
			var cd: float = (w.c_bump if rate > 0.0 else w.c_rebound) * w.damp
			cd *= d_low if ar <= knee else (knee * d_low + (ar - knee) * d_high) / ar
			var ks := w.k + arb
			var f0 := w.k * comp + arb * (comp - (other.rest_len - other.hub))
			if comp > w.travel:
				ks += C.BUMP_STOP_N
				f0 += C.BUMP_STOP_N * (comp - w.travel)
			var a := ks * hs + cd
			var num := m_h * w.vw - f0 - w.jack + a * w.vh
			var den_w := m_h + a
			var fa := 0.0
			var vw := num / den_w
			if w.ground_d != INF:
				# squashed by how far the wheel's bottom reaches past the road
				var defl := w.hub + w.radius - (w.ground_d + w.vh * tau - w.rise * left)
				var v2 := (num + rate_n * (defl + w.vh * hs) + w.thump) / (den_w + kh)
				fa = rate_n * (defl + w.vh * hs) + w.thump - kh * v2
				if fa > 0.0:
					vw = v2
				else:
					fa = 0.0
			w.vw = vw
			w.fs += (f0 + a * (vw - w.vh)) / subs
			w.fz += fa / subs
			w.hub += (w.vh - vw) * hs
			# full extension: the wheel hangs from the body
			if w.hub > w.rest_len:
				w.hub = w.rest_len
				w.vw = maxf(w.vw, w.vh)
	var contacts := 0
	for w in wheels:
		w.compression = maxf(0.0, w.rest_len - w.hub)
		w.spring_len = w.hub
		w.contact = w.hit and w.fz > 1.0
		if w.contact:
			contacts += 1
			# the load across the road's surface (the tyre's spring acts along the suspension)
			w.fz /= maxf(0.5, w.n.dot(u))
		else:
			w.fz = 0.0
	tel.airborne = tel.airborne + dt if contacts == 0 else 0.0

	if not _threaded:
		Prof.mark("v.suspension")
	# ---------------------------------------------------- drivetrain
	var driven_omega := 0.0
	var n_driven := 0
	for w in wheels:
		if w.driven:
			driven_omega += w.omega
			n_driven += 1
	driven_omega /= maxf(1.0, n_driven)
	dt2.starved = fuel_l >= 0.0 and fuel_l <= 0.0
	var axle_torque := dt2.update(dt, throttle, driven_omega, speed)
	if fuel_l >= 0.0 and not frozen:
		var power := maxf(0.0, dt2.engine_torque) * dt2.rpm * Drivetrain.RPM_TO_RADS
		var used: float = (power / (C.FUEL.efficiency * C.FUEL.jPerL) + C.FUEL.idleLps) * dt * _map_fuel
		fuel_l = maxf(0.0, fuel_l - used)
		fuel_used_l += used
		_mass_timer -= dt
		if _mass_timer <= 0.0:
			_mass_timer = 1.0
			_a_mass = true
	# the engine turning with the driven wheels
	var engine_i := dt2.reflected / maxf(1.0, n_driven)
	tel.rpm = dt2.rpm
	tel.gear = dt2.gear
	var front_split: float = float(s.frontTorqueSplit) if s.drivetrain == "AWD" else (1.0 if s.drivetrain == "FWD" else 0.0)
	_split_axle(0, 1, axle_torque * front_split)
	_split_axle(2, 3, axle_torque * (1.0 - front_split))

	if not _threaded:
		Prof.mark("v.drivetrain")
	# ---------------------------------------------------- brakes
	tel.absActive = false
	var brake_total: float = float(s.brakeTorqueNm) * brake
	var BT := C.BRAKE_TEMP
	if (throttle_in >= 0.02 and not frozen) or speed > C.HOLD.above:
		_held = false
	elif speed < C.HOLD.below and contacts >= 3:
		_held = true
	for i in 4:
		var w := wheels[i]
		var bt: float = (brake_total * (s.brakeBiasFront if w.front else 1.0 - s.brakeBiasFront)) / 2.0 * C.brake_temp_factor(w.brake_temp, s.get("carbonBrakes", false))
		# the ABS valve works in the tyre's sub-steps (below): moved once a step, a phone's 60 Hz braked into a corner
		# unlike a PC's 120 Hz
		w.pedal_torque = 0.0
		w.abs_target = 0.0
		if assists.abs and bt > 0.0 and w.contact and absf(v_f) > 3.0 and not _held:
			w.abs_target = tire.p.kappa_peak * 0.95
			if not w.front:
				w.abs_target = tire.p.kappa_peak * CH.absRear * (1.0 - CH.absRearTurn * minf(1.0, absf(w.slip_angle) / tire.p.alpha_peak))
			w.pedal_torque = bt
			bt *= w.abs_factor
		else:
			w.abs_factor = 1.0
		if not w.front:
			bt += hb_torque
		if i == esc_wheel:
			bt += esc_brake
		w.brake_torque = maxf(bt, C.HOLD.torque) if _held else bt
		var heat := absf(bt * w.omega) * (1.0 if w.front else 0.85)
		var cool: float = (BT.coolBase + BT.coolPerMs * speed) * (w.brake_temp - ambient_c) * _ducts
		w.brake_temp += ((heat - cool) / BT.heatCapacity) * dt

	if not _threaded:
		Prof.mark("v.brakes")
	# ---------------------------------------------------- tyres
	var SUB := 2
	var h_sub := dt / SUB
	var mu_base: float = float(s.tyreGrip) * weather_grip * rubber
	var roll_f := rad_to_deg(atan2(wheels[0].compression - wheels[1].compression, float(car.trackFront) if car.trackFront else 1.6))
	var roll_r := rad_to_deg(atan2(wheels[2].compression - wheels[3].compression, float(car.trackRear) if car.trackRear else 1.6))
	var TP := C.TYRE_PRESSURE
	var TT := C.TYRE_TEMP
	# the tables' values and the car's, read once a step rather than once a wheel (the same numbers: a table lookup is
	# a hashed string, ~40 a wheel cost 10-15 % of this section)
	var tp_atm: float = TP.atmPsi
	var tp_target: float = TP.targetPsi
	var tp_stiff_exp: float = TP.stiffExp
	var tp_flex_exp: float = TP.flexExp
	var camber_roll: float = CH.camberRoll
	var camber_roll_ref: float = CH.camberRollRef
	var camber_grip_k: float = CH.camberGrip
	var relax_min: float = CH.relaxMin
	var relax_max: float = CH.relaxMax
	var relax_m: float = CH.relaxM
	var BR := C.BRISTLE
	var grip_front: float = CH.gripFront
	var grip_rear: float = CH.gripRear
	var opt_c: float = compound.optimumC
	var wet_tyre: bool = compound.get("id", "") == "wet"
	var heat_cap: float = compound.heatCap
	var heat_size: float = s.tyreHeatScale if s.has("tyreHeatScale") and s.tyreHeatScale != null else 1.0
	var tt_scrub: float = TT.frontScrub
	var tt_window: float = TT.windowC
	var tt_fade: float = TT.hotFadeC
	var tt_rolling: float = TT.rolling
	var tt_flex: float = TT.flex
	var tt_cool_base: float = TT.coolBase
	var tt_cool_per_ms: float = TT.coolPerMs
	var tt_wet_cool: float = TT.wetCool
	var tt_road: float = TT.road
	var tt_heat_capacity: float = TT.heatCapacity
	var tread_free: float = C.TREAD.free
	var tread_per_c: float = C.TREAD.perC
	var tread_max: float = C.TREAD.max
	var force := Vector3.ZERO
	var torque := Vector3.ZERO
	for wi in 4:
		var w := wheels[wi]
		var inertia := w.inertia + (engine_i if w.driven else 0.0)
		var sin_s := sin(w.steer)
		var cos_s := cos(w.steer)
		var wf := f * cos_s + l * sin_s
		var nrm := w.n if w.contact else u
		wf -= nrm * wf.dot(nrm)
		var fl := wf.length()
		wf /= fl if fl != 0.0 else 1.0
		# lateral = n x forward (points to the car's left)
		var wl := nrm.cross(wf)

		if not w.contact:
			# in the air the spring still pushes on the body, at the hardpoint
			var hung := u * (w.fs + w.jack)
			force += hung
			torque += (w.hp - com).cross(hung)
			w.bristle_x = 0.0
			w.bristle_y = 0.0
			# free wheel: driven torque spins it, brakes stop it
			w.omega += (w.drive_torque / inertia) * dt
			var bd0 := (w.brake_torque / inertia) * dt
			w.omega = 0.0 if absf(w.omega) <= bd0 else w.omega - signf(w.omega) * bd0
			w.omega *= 0.998
			w.fx = 0.0
			w.fy = 0.0
			w.angle += w.omega * dt
			continue
		# velocity of the contact patch
		var r_vec := w.cp - com
		var cv := v + av.cross(r_vec)
		var vx := cv.dot(wf)
		var vy := cv.dot(wl)
		var surf: Dictionary = C.SURFACE_PROPS[w.surface]
		# hot pressure from the cold setting (gas law)
		w.pressure = (w.cold_psi + tp_atm) * ((w.temp + 273.15) / (w.set_c + 273.15)) - tp_atm
		var pr := maxf(0.5, w.pressure / tp_target)
		var stiff := pow(pr, tp_stiff_exp)
		var flex_k := minf(1.8, pow(pr, -tp_flex_exp))
		# camber in roll
		var body_roll := roll_f if w.front else roll_r
		var lean: float = camber_roll * (body_roll if w.left else -body_roll)
		# the static camber against the alignment the tyre was designed round (-3.0 front, -2.5 rear): more negative
		# keeps the loaded outer tyre flatter in a corner, too much stands it on its inner shoulder
		var off: float = lean - camber_roll * camber_roll_ref + (float(_camber[0 if w.front else 1]) - (-3.0 if w.front else -2.5))
		var camber_grip: float = 1.0 - minf(0.08, camber_grip_k * off * off)
		var mu: float = (mu_base * (grip_front if w.front else grip_rear) * surf.grip * dmg.grip_scale(wi) * C.tyre_temp_grip(w.temp, opt_c)
			* Tyres.wear_grip(w.wear) * C.pressure_grip(w.pressure) * camber_grip * (1.0 - 0.06 * w.flat_spot)
			* WetFx.aquaplane_grip(w.water, absf(vx), wet_tyre)
			* (1.0 - clampf((w.tread - tread_free) * tread_per_c, 0.0, tread_max)))
		var fz := w.fz
		var R := w.radius
		var den := maxf(absf(vx), 2.5)
		# lateral slip through the tyre's relaxation length, longer under load
		var alpha := atan2(-vy, maxf(absf(vx), 2.5))
		var relax: float = maxf(relax_min, minf(relax_max, relax_m * sqrt(maxf(0.0, fz) / w.fz0)))
		w.alpha_relax += (alpha - w.alpha_relax) * minf(1.0, ((absf(vx) + 2.0) * dt) / relax)
		w.slip_angle = w.alpha_relax
		var abs_on := w.abs_target > 0.0
		var fx_sum := 0.0
		var fy_sum := 0.0
		tire.prepare(w.slip_angle * stiff, fz, w.fz0, mu)
		var grip_k := tire.force_k(w.slip_ratio).x
		var a_sub := h_sub / inertia
		for sub in SUB:
			# the ABS valve: let go fast in proportion to the slip past its target, closed again more slowly
			if abs_on:
				var over := (-w.slip_ratio - w.abs_target) / w.abs_target
				var was := w.abs_factor
				if over > 0.0:
					w.abs_factor = maxf(0.1, was - h_sub * (12.0 + 80.0 * over))
				else:
					w.abs_factor = minf(1.0, was + h_sub * (4.0 - 6.0 * over))
				w.brake_torque += w.pedal_torque * (w.abs_factor - was)
			# the wheel's speed at the end of the sub-step, the drive, the brake and the road's force at that speed together
			# (backward Euler): braked after the road had turned it, a wheel gave the road more than its brake's torque
			# at 60 Hz and less at 120
			var gain := grip_k * R / den
			var om := w.omega + a_sub * (w.drive_torque + gain * vx)
			var bd := a_sub * w.brake_torque
			if absf(om) <= bd:
				om = 0.0
			else:
				om = (om - signf(om) * bd) / (1.0 + a_sub * gain * R)
			w.omega = om
			var kappa := (om * R - vx) / den
			var f2 := tire.force_k(kappa)
			grip_k = f2.x
			fx_sum += grip_k * kappa
			fy_sum += f2.y
			w.slip_ratio = kappa
		if abs_on and w.abs_factor < 0.98:
			tel.absActive = true
		var fx_t := fx_sum / SUB
		var fy_t := fy_sum / SUB
		# standing or creeping: the tread's bristles in place of the slip
		var creep := maxf(absf(vx), absf(vy))
		if creep < BR.none:
			var hold := clampf((BR.none - creep) / (BR.none - BR.full), 0.0, 1.0)
			hold = hold * hold * (3.0 - 2.0 * hold)
			var load_k := fz / w.fz0
			var kb: float = BR.k * load_k
			var cb: float = BR.c * load_k
			# (a rolling tyre lays down new tread: what it was stretched goes with the old)
			w.bristle_y = (w.bristle_y + vy * dt) / (1.0 + absf(w.omega) * R * dt / BR.relaxM)
			var by := -(kb * w.bristle_y + cb * vy)
			var bx := fx_t
			if w.omega == 0.0 and w.brake_torque > 0.0:
				w.bristle_x += vx * dt
				var most := w.brake_torque / R
				bx = clampf(-(kb * w.bristle_x + cb * vx), -most, most)
			else:
				w.bristle_x = 0.0
			var grip_n := mu * fz
			var asked := sqrt(bx * bx + by * by)
			if asked > grip_n:
				# past its grip the tread slides on, stretched as far as it goes
				bx *= grip_n / asked
				by *= grip_n / asked
				w.bristle_x = clampf(w.bristle_x, -grip_n / kb, grip_n / kb)
				w.bristle_y = clampf(w.bristle_y, -grip_n / kb, grip_n / kb)
			fx_t = lerpf(fx_t, bx, hold)
			fy_t = lerpf(fy_t, by, hold)
		else:
			w.bristle_x = 0.0
			w.bristle_y = 0.0
		# rolling resistance and deep-surface drag
		var roll := minf(1.0, absf(vx) / 0.5)
		fx_t -= signf(vx) * roll * fz * (surf.rolling + (surf.drag * absf(vx)) / 1000.0 + w.water * 0.035 * minf(1.0, absf(vx) / 20.0))
		w.fx = fx_t
		w.fy = fy_t
		w.angle += w.omega * dt
		# tyre temperature
		var slip_power: float = absf((fx_sum / SUB) * (w.omega * R - vx)) + absf(fy_t * vy) * (tt_scrub if w.front else 1.0)
		var past := maxf(0.0, w.temp - opt_c - tt_window)
		var heat: float = (slip_power + (tt_rolling * fz + tt_flex * flex_k * (absf(fx_t) + absf(fy_t))) * absf(vx)) / (1.0 + past / tt_fade)
		var size := heat_size
		var cool: float = ((tt_cool_base + tt_cool_per_ms * absf(vx)) * (1.0 + tt_wet_cool * wetness) * (1.0 + 0.15 * (_ducts - 1.0)) * (w.temp - ambient_c)
			+ (tt_road if w.contact else 0.0) * (w.temp - track_c)) * size
		w.temp += ((heat - cool) / (tt_heat_capacity * heat_cap * size)) * dt
		# the tread's surface over it: hot within a second of sliding, gone as fast
		var rubbed := absf((fx_sum / SUB) * (w.omega * R - vx)) + absf(fy_t * vy)
		w.tread += (rubbed / C.TREAD.heat - w.tread / C.TREAD.tau) * dt
		# tread wear from sliding energy, faster when overheated
		var over_t := maxf(0.0, w.temp - opt_c - 15.0) / 30.0
		w.wear = minf(1.0, w.wear + slip_power * dt * Tyres.WEAR_PER_J * Tyres.wear_rate(compound, wetness) * (1.0 + over_t) * dmg.wear_scale(wi) * (1.0 + w.flat_spot))
		# locked under braking at speed: the tread scrubs flat where it touches
		if w.contact and brake_in > 0.25 and absf(v_f) > 12.0 and w.slip_ratio < -0.75:
			w.flat_spot = minf(1.0, w.flat_spot + dt * 0.11 * minf(2.0, absf(v_f) / 40.0))
		# on the body: the tyre's grip and the part of the road's push across the suspension (the links carry it), the
		# spring's and the wishbones' push along it. The side force acts behind the middle of the footprint (the trail)
		var on_body := wf * fx_t + wl * fy_t + (nrm - u * nrm.dot(u)) * fz + u * (w.fs + w.jack)
		var trail := C.TRAIL_M * sqrt(fz / w.fz0) * maxf(0.0, 1.0 - absf(w.slip_angle) / tire.p.alpha_peak)
		force += on_body
		torque += r_vec.cross(on_body) - (wf * trail).cross(wl * fy_t)

	if not _threaded:
		Prof.mark("v.tyres")
	# ---------------------------------------------------- aero
	var beta := atan2(absf(v_l), absf(v_f)) if absf(v_f) > 8.0 else 0.0
	var yaw_keep: float = maxf(CH.yawMin, 1.0 - CH.yawLoss * beta * beta)
	var drag_area: float = float(s.dragArea) * dmg.drag_scale() * wake.drag * (1.0 + CH.yawDrag * beta * beta)
	var fd := 0.5 * air_density * drag_area * speed
	force -= fd * v
	var W0 := wheels
	var heave_mm: float = ((W0[0].compression + W0[1].compression - (2.0 * W0[0].fz0) / W0[0].k + W0[2].compression + W0[3].compression - (2.0 * W0[2].fz0) / W0[2].k) / 4.0) * 1000.0
	var heave := clampf(1.0 + CH.heavePerMm * heave_mm, 1.0 - CH.heaveMax, 1.0 + CH.heaveMax)
	var df: float = 0.5 * air_density * float(s.downforceArea) * wake.downforce * v_f * v_f * yaw_keep * heave
	var pitch_mm := ((((W0[0].compression + W0[1].compression) / 2.0 - W0[0].fz0 / W0[0].k - ((W0[2].compression + W0[3].compression) / 2.0 - W0[2].fz0 / W0[2].k)) * 1000.0))
	var shift_bal: float = clampf(pitch_mm * CH.balancePerMm, -CH.balanceMax, CH.balanceMax) + CH.yawRear * (1.0 - yaw_keep) - CH.wakeFront * (1.0 - wake.downforce)
	var df_f0: float = df * maxf(0.2, minf(0.7, float(s.aeroBalanceFront) + shift_bal))
	var df_f: float = df_f0 * dmg.downforce_front()
	var df_r: float = (df - df_f0) * dmg.downforce_rear()
	var zf: float = car.wheels.FL.position[2]
	var zr: float = car.wheels.RL.position[2]
	force -= u * (df_f + df_r)
	torque -= (p + f * zf - com).cross(u * df_f) + (p + f * zr - com).cross(u * df_r)
	_a_force = force
	_a_torque = torque

## An axle's peak slip angle now (rad): a loaded tyre's comes later (TireModel.prepare). The AI and the keyboard steer to it.
func peak_slip(front: bool) -> float:
	var a := 0 if front else 2
	return tire.p.alpha_peak * TireModel.later_peak((wheels[a].fz + wheels[a + 1].fz) / (wheels[a].fz0 + wheels[a + 1].fz0))

## Limited-slip differential: open split plus a speed-difference locking torque.
func _split_axle(a: int, b: int, torque: float) -> void:
	var wa := wheels[a]
	var wb := wheels[b]
	if torque == 0.0 and not wa.driven:
		wa.drive_torque = 0.0
		wb.drive_torque = 0.0
		return
	var lock: float = float(specs.diffLock) * (1.0 if torque >= 0.0 else _diff_coast)
	var d := wa.omega - wb.omega
	var limit: float = _diff_preload + lock * absf(torque) * 0.5
	var bias := clampf(d * 90.0, -limit, limit)
	wa.drive_torque = torque / 2.0 - bias
	wb.drive_torque = torque / 2.0 + bias
