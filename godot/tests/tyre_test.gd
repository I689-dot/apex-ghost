extends SceneTree
## The tyre's force in every direction (headless): at any slip angle (a spin goes through all of them), slip ratio, load
## and pressure it opposes the slide, stays within the grip there is, and its longitudinal slope is finite.

func _initialize() -> void:
	var tyre := TireModel.new()
	var wrong := 0
	var over := 0
	var odd := 0
	var n := 0
	var first := ""
	for psi: float in [24.0, 29.0, 33.0, 38.0]:
		var stiff := pow(psi / VehicleConsts.TYRE_PRESSURE.targetPsi, VehicleConsts.TYRE_PRESSURE.stiffExp)
		for load_k: float in [0.3, 1.0, 3.0]:
			for deg in range(-90, 91):
				tyre.prepare(deg_to_rad(deg) * stiff, 4000.0 * load_k, 4000.0, 1.9)
				for kappa: float in [-1.0, -0.1, 0.0, 0.1, 1.0]:
					var f := tyre.force_k(kappa)
					n += 1
					var fx := f.x * kappa
					if not (is_finite(fx) and is_finite(f.y)) or f.x < 0.0:
						odd += 1
					if f.y * deg < 0.0:
						wrong += 1
						if first == "":
							first = "%.0f psi, %d deg: %.0f N" % [psi, deg, f.y]
					if Vector2(fx, f.y).length() > 1.9 * 1.1 * 4000.0 * load_k:
						over += 1
	print("ok   the side force opposes the slide" if wrong == 0 else "FAIL the side force pushes with the slide in %d of %d cases (first: %s)" % [wrong, n, first])
	print("ok   no force beyond the grip" if over == 0 else "FAIL %d forces beyond the grip" % over)
	print("ok   every force finite, the slope never negative" if odd == 0 else "FAIL %d odd forces" % odd)
	quit(1 if wrong + over + odd > 0 else 0)
