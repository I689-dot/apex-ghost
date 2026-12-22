extends Node
## The calipers' colour stays on the wheels and a rim colour shows nowhere (the cars keep their own wheels, 2026-11-25) (the user, 2026-11-24: "when changing the rims color you also change
## the car interior and some other random stuff ... with the calipers it happens the same"): every car is painted with
## purple rims and teal calipers; no surface outside the wheels may take either colour, and a second car of the same
## model painted with other wheels keeps its own.
##   tools/godot/gd.sh tests/paint_wheels_test.gd

var failures := 0

func _ready() -> void:
	_run.call_deferred()

func _albedo(m: Material) -> Color:
	if m is StandardMaterial3D:
		return (m as StandardMaterial3D).albedo_color
	return Color(-1, -1, -1)

## Surfaces outside the wheel nodes (hub, spin, caliper) whose colour is exactly c.
func _outside_with(v: CarVisual, c: Color) -> Array:
	var out: Array = []
	for n: Node in CarVisual._walk(v):
		if not (n is MeshInstance3D) or (n as MeshInstance3D).mesh == null:
			continue
		var mi := n as MeshInstance3D
		var path := str(v.get_path_to(mi)).to_lower()
		if path.contains("spin") or path.contains("caliper") or path.contains("hub") or path.contains("wheel"):
			continue
		for s in mi.mesh.get_surface_count():
			var a := _albedo(mi.get_active_material(s))
			if a.is_equal_approx(Color(c, a.a)):
				out.append("%s#%d" % [mi.name, s])
	return out

## Problems with the wheels' spin nodes: an outermost surface (the tyre) that is not dark, a wheel with no rim colour.
func _wheels(v: CarVisual, rim: Color) -> Array:
	var out: Array = []
	var spins := {}
	for n: Node in CarVisual._walk(v):
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and str(n.name).to_lower().contains("spin"):
			var key := str(n.get_parent().get_path()) + "/" + str(n.name).get_slice("_spin", 0)
			if not spins.has(key):
				spins[key] = []
			spins[key].append(n)
	for key: String in spins:
		var outer := 0.0
		var outer_col := Color.BLACK
		var has_rim := false
		for mi: MeshInstance3D in spins[key]:
			for s in mi.mesh.get_surface_count():
				var r := 0.0
				for p: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					r = maxf(r, p.y * p.y + p.z * p.z)
				var a := _albedo(mi.get_active_material(s))
				if a.is_equal_approx(Color(rim, a.a)):
					has_rim = true
				if r > outer + 1e-6:
					outer = r
					outer_col = a
		if outer_col.get_luminance() > 0.2:
			out.append("%s tyre %s" % [key.get_file(), outer_col.to_html(false)])
		# (since 2026-11-25 the rims keep the car's own wheels: a rim colour must show nowhere, the user's "delete those
		# ugly wheels fully flat with no design, leave the default ones")
		if has_rim:
			out.append("%s painted with the rim colour" % key.get_file())
	return out

func _run() -> void:
	# (colours no part of a car has by itself: pure red was the tail lamps)
	var red := "#7a3e91"
	var green := "#3a9e6b"
	for c: Dictionary in CarsDb.selectable():
		var model := CarStudio._car(c, {}, CarStudio.NEAR)
		if model == null:
			print("skip ", c.id, " (no model)")
			continue
		add_child(model)
		var other := CarStudio._car(c, {}, CarStudio.NEAR)
		add_child(other)
		var lv := {"base": "#202020", "accent": "#f2f2f2", "rims": red, "calipers": green}
		CarPaint.apply(model, lv)
		CarPaint.apply(other, {"base": "#202020", "accent": "#f2f2f2", "rims": "#1c1c1e", "calipers": "#ffd60a"})
		var leaked: Array = _outside_with(model, Color(red)) + _outside_with(model, Color(green))
		var shared: Array = _outside_with(other, Color(red)) + _outside_with(other, Color(green))
		# the second car's wheels: none of the first car's colours anywhere
		for n: Node in CarVisual._walk(other):
			if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
				for s in (n as MeshInstance3D).mesh.get_surface_count():
					var a := _albedo((n as MeshInstance3D).get_active_material(s))
					if a.is_equal_approx(Color(Color(red), a.a)) or a.is_equal_approx(Color(Color(green), a.a)):
						shared.append("%s#%d" % [n.name, s])
		# each wheel: its outermost surface dark rubber (the tyre took the rims' colour on some cars), and the rim colour
		# nowhere on it (the cars keep their own wheels)
		var wheels := _wheels(model, Color(red))
		var ok := leaked.is_empty() and shared.is_empty() and wheels.is_empty()
		print(("ok   " if ok else "FAIL ") + "%s: outside the wheels %s, on the other car %s, wheels %s" % [c.id, leaked, shared, wheels])
		if not ok:
			failures += 1
		model.queue_free()
		other.queue_free()
		await get_tree().process_frame
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
