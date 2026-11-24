extends Node
## The rims' and calipers' colours stay on the wheels (the user, 2026-11-24: "when changing the rims color you also change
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

func _run() -> void:
	# (colours no part of a car has by itself: pure red was the tail lamps)
	var red := "#7a3e91"
	var green := "#3a9e6b"
	for c: Dictionary in CarsDb.selectable():
		var model := CarStudio._car(c, {}, true)
		if model == null:
			print("skip ", c.id, " (no model)")
			continue
		add_child(model)
		var other := CarStudio._car(c, {}, true)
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
		var ok := leaked.is_empty() and shared.is_empty()
		print(("ok   " if ok else "FAIL ") + "%s: outside the wheels %s, on the other car %s" % [c.id, leaked, shared])
		if not ok:
			failures += 1
		model.queue_free()
		other.queue_free()
		await get_tree().process_frame
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
