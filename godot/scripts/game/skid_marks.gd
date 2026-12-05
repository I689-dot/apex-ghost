class_name SkidMarks
extends MultiMeshInstance3D
## Rubber laid on the road where a tyre slides (the user, 2026-11-24: "if the car drifts and all that show marks on the
## road"): each wheel of my car and the bots near the camera that slides on asphalt or a kerb drops a dark strip
## segment every SEG_M metres; the oldest give way to new ones (a ring of MAX_SEGS flat quads in one multimesh: a new
## segment writes its own transform and colour, nothing allocated per frame), and they fade out over their last
## seconds.

## Metres between a strip's points, its width (m), how long a mark lasts (s), how many segments at most.
const SEG_M := 0.6
const WIDTH := 0.26
const LIFE_S := 45.0
const FADE_S := 10.0
const MAX_SEGS := 1600
## A wheel marks the road when it slides well past its tyre's grip peak (the user, 2026-12-05: "you always leave a mark
## on the road when braking, that is not realistic, just on some cases"): a tyre braking or cornering at its peak, as
## ABS holds it, grips and leaves next to nothing; a locked wheel, wheelspin or a car sliding sideways lays rubber.
## Measured as the combined slip over the peak (slip ratio over kappa_peak, slip angle over alpha_peak, 1 at the peak):
## marks from SLIP_START, darkest at SLIP_FULL, and only above MIN_SPEED (m/s) of sliding across the road.
const SLIP_START := 1.8
const SLIP_FULL := 4.0
const MIN_SPEED := 3.0
const LIFT := 0.018
const DARK := 0.55

var _born := PackedFloat32Array()
var _alpha := PackedFloat32Array()
var _next := 0
## Per wheel (vehicle instance id << 3 | wheel index): its last point.
var _last := {}
var _t := 0.0
var _fade_t := 0.0

func _init() -> void:
	name = "skid_marks"
	_born.resize(MAX_SEGS)
	_born.fill(-1e9)
	_alpha.resize(MAX_SEGS)
	var quad := PlaneMesh.new()
	quad.size = Vector2(1, 1)
	# a strip darker in the middle, soft at its edges (a tyre's tread lays more rubber in its middle); segments end to end
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;\nvoid fragment() {\n\tfloat across = 1.0 - abs(UV.x * 2.0 - 1.0);\n\tALBEDO = COLOR.rgb;\n\tALPHA = COLOR.a * smoothstep(0.0, 0.55, across);\n}\n"
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = 1
	quad.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = MAX_SEGS
	# all hidden until laid (a zero scale)
	for i in MAX_SEGS:
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-20000, -2000, -20000), Vector3(40000, 4000, 40000))

## A car's sliding wheels this frame (call for each car near the camera).
func mark(v: Vehicle) -> void:
	var den := maxf(float(v.telemetry.speed), 2.5)
	var kp := maxf(1e-3, v.tire.p.kappa_peak)
	var ap := tan(maxf(1e-3, v.tire.p.alpha_peak))
	var vid := v.get_instance_id() << 3
	for wi in v.wheels.size():
		var w: Wheel = v.wheels[wi]
		var key := vid | wi
		var ok := w.contact and (w.surface == "asphalt" or w.surface == "curb")
		var ta := tan(clampf(w.slip_angle, -1.3, 1.3))
		# past the peak, and sliding fast enough across the road to scrub rubber off
		var over := sqrt(pow(w.slip_ratio / kp, 2.0) + pow(ta / ap, 2.0)) if ok else 0.0
		var slide := den * sqrt(w.slip_ratio * w.slip_ratio + ta * ta) if ok else 0.0
		if over < SLIP_START or slide < MIN_SPEED:
			_last.erase(key)
			continue
		var p := w.cp + w.n * LIFT
		if not _last.has(key):
			_last[key] = p
			continue
		var a: Vector3 = _last[key]
		if a.distance_squared_to(p) < SEG_M * SEG_M:
			continue
		lay(a, p, w.n, clampf((over - SLIP_START) / (SLIP_FULL - SLIP_START), 0.25, 1.0))
		_last[key] = p

## One segment of mark from a to b on a surface of normal n, as dark as k (0..1); tests lay them directly.
func lay(a: Vector3, b: Vector3, n: Vector3, k: float) -> void:
	var along := b - a
	var len := along.length()
	if len < 1e-3 or len > 4.0:
		return
	var z := along / len
	var x := z.cross(n).normalized()
	var y := x.cross(z)
	var i := _next
	_next = (_next + 1) % MAX_SEGS
	multimesh.set_instance_transform(i, Transform3D(Basis(x * WIDTH, y, z * len), (a + b) * 0.5))
	_alpha[i] = DARK * k
	multimesh.set_instance_color(i, Color(0.02, 0.02, 0.022, _alpha[i]))
	_born[i] = _t

## Ages the marks: once a second the ones in their last FADE_S seconds fade.
func update_marks(dt: float) -> void:
	_t += dt
	_fade_t += dt
	if _fade_t < 1.0:
		return
	_fade_t = 0.0
	for i in MAX_SEGS:
		var age := _t - _born[i]
		if age > LIFE_S - FADE_S and age < LIFE_S + 1.5:
			var f := clampf((LIFE_S - age) / FADE_S, 0.0, 1.0)
			multimesh.set_instance_color(i, Color(0.02, 0.02, 0.022, _alpha[i] * f))
