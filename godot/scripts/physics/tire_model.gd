class_name TireModel
extends RefCounted
## Simplified Pacejka "Magic Formula" with combined slip (port of physics/tire.ts).
## Both slips are normalised by their peak values so sigma = |(sx, sy)| is 1 at peak grip in any direction.

class TireParams:
	var kappa_peak: float
	var alpha_peak: float
	var slide_x: float
	var slide_y: float
	var load_sens: float
	func _init(kp: float, ap: float, sx: float, sy: float, ls: float) -> void:
		kappa_peak = kp; alpha_peak = ap; slide_x = sx; slide_y = sy; load_sens = ls

## The largest slip angle the curve is asked for (rad, ~87 degrees).
const ALPHA_MAX := PI / 2.0 - 0.05

## A GT3 slick: the force past the peak falls ~15 % (the slide is progressive, as the sims' newer tyre models), not 20 %.
static var SLICK := TireParams.new(0.1, 0.115, 0.85, 0.84, 0.12)
## A road car's tyre (a track-day road tyre, the road classes': specs.tyreType "road"): a softer carcass and tread
## blocks peak later than a slick (about 8 degrees of slip angle against 6.6, 13 % slip ratio against 10 %) and slide
## more gently past the peak; less grip comes from its specs' tyreGrip (~1.25 against a slick's ~1.9).
static var ROAD := TireParams.new(0.13, 0.14, 0.88, 0.87, 0.14)

var p: TireParams
var cx: float
var bx: float
var cy: float
var by: float

static func _c_for_slide(slide: float) -> float:
	return (PI - asin(slide)) / (PI / 2.0)

static func _b_for_c(c: float) -> float:
	return tan(PI / (2.0 * c))

func _init(params: TireParams = SLICK) -> void:
	p = params
	cx = _c_for_slide(p.slide_x)
	bx = _b_for_c(cx)
	cy = _c_for_slide(p.slide_y)
	by = _b_for_c(cy)

# The combined force for many slip ratios at one slip angle and load (Vehicle's tyre sub-steps): prepare() once per
# wheel and step, then force_k(kappa). What depends only on the angle and the load is worked out once.
var _fz := 0.0
var _kx_den := 1.0
var _sy := 0.0
var _mu_fz := 0.0

func prepare(alpha: float, fz: float, fz0: float, mu: float) -> void:
	_fz = fz
	if fz <= 0.0:
		return
	# a loaded tyre's carcass deflects more before it slides: its peak slip comes later (cornering stiffness grows
	# less than the load), a light one peaks earlier
	var r := clampf(fz / fz0, 0.3, 2.5)
	_kx_den = p.kappa_peak * pow(r, 0.1)
	# (a hot tyre's stiffness took the angle past 90 degrees in a spin: the tangent flips there, and the force pushed the
	# car along its slide: the audit, A-PHYS-2)
	_sy = tan(clampf(alpha, -ALPHA_MAX, ALPHA_MAX)) / tan(p.alpha_peak * pow(r, 0.25))
	var load := maxf(0.65, 1.0 - p.load_sens * (fz / fz0 - 1.0))
	_mu_fz = mu * load * fz

## How much later a tyre under this share of its static load peaks (slip angle).
static func later_peak(load_ratio: float) -> float:
	return pow(clampf(load_ratio, 0.3, 2.5), 0.25)

## The force as Vector2(longitudinal force per unit of slip ratio, lateral force): the first is what the wheel's spin is
## solved with (Vehicle), and stays finite where the slip is nothing.
func force_k(kappa: float) -> Vector2:
	if _fz <= 0.0:
		return Vector2.ZERO
	var sx := kappa / _kx_den
	var sy := _sy
	var sigma := sqrt(sx * sx + sy * sy)
	if sigma < 1e-6:
		return Vector2(_mu_fz * bx * cx / _kx_den, 0.0)
	var wx := absf(sx) / (absf(sx) + absf(sy))
	var b := bx * wx + by * (1.0 - wx)
	var c := cx * wx + cy * (1.0 - wx)
	var f := _mu_fz * sin(c * atan(b * sigma)) / sigma
	return Vector2(f / _kx_den, f * sy)
