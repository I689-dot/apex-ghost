extends Node
## Where the lawn's grass shells end, they must be the flat lawn's colour on both renderers: a lawn (as SpaLook._lawn
## makes it) seen from above, its right half under the real shells near the end of their radius (only the lowest layer
## left), the two halves' mean colours compared. On a phone (the Compatibility renderer, which shades in sRGB) the
## shells came out at 0.42 of the flat lawn's red and 0.63 of its green until 2026-12-22: a dark disc round the car,
## its edge moving with it.
## Rendered, on each renderer:
##   tools/godot/offscreen.sh --path godot --resolution 800x400 res://tests/runner.tscn -- res://tests/grass_edge_test.gd
##   MESA_LOADER_DRIVER_OVERRIDE=zink LIBGL_KOPPER_DRI2=1 tools/godot/offscreen.sh --path godot --rendering-method gl_compatibility \
##     --resolution 800x400 res://tests/runner.tscn -- res://tests/grass_edge_test.gd
## SHOT=<file.png> saves the picture. Prints the two colours and PASS / FAIL.

## How far the shells' edge may be from the flat lawn's colour, a share of each channel.
const TOLERANCE := 0.1
## The camera's height over the lawn (m) and the shells' radius: at 6 m the fade (grass_shells.gdshader) is about 0.25,
## the lowest of 6 layers drawn alone, at the colour it settles on.
const CAM_H := 6.0
const RADIUS := 7.2

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	Forest.ensure_globals()
	RenderingServer.global_shader_parameter_set("lawn_tint", WorldColours.lawn_tint())
	RenderingServer.global_shader_parameter_set("lawn_edge", SpaLook.LAWN_EDGE)
	var cam := Camera3D.new()
	cam.position = Vector3(0, CAM_H, 0)
	cam.rotation = Vector3(-PI / 2.0, 0, 0)
	cam.fov = 30.0
	add_child(cam)
	cam.current = true
	# the sun with its shadow, as on a phone (EnvironmentCtrl.sun_shadows)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-1.0, 0.4, 0)
	sun.shadow_enabled = true
	sun.light_energy = 2.0
	add_child(sun)
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color(0.5, 0.5, 0.5)
	add_child(we)
	var lawn := StandardMaterial3D.new()
	lawn.resource_name = "grass_test"
	SpaLook._lawn(lawn)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	ground.material_override = lawn
	add_child(ground)
	# the shells over the right half (x > 0), as GrassShells builds a cell: the lawn's triangles, one instance a layer
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass_shells.gdshader")
	mat.set_shader_parameter("lawn", load("res://assets/textures/lawn_spa.jpg"))
	mat.set_shader_parameter("blades", load("res://assets_static/ground/blades.png"))
	mat.set_shader_parameter("shell_radius", RADIUS)
	mat.set_shader_parameter("shell_count", 6.0)
	mat.render_priority = 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, -20), Vector3(20, 0, -20), Vector3(0, 0, 20), Vector3(20, 0, -20), Vector3(20, 0, 20), Vector3(0, 0, 20)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = 6
	for i in 6:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.custom_aabb = AABB(Vector3(0, -0.2, -20), Vector3(20, 0.5, 40))
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	for k in 10:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	if OS.get_environment("SHOT") != "":
		img.save_png(OS.get_environment("SHOT"))
	# the two halves near the middle (the same distance from the camera, the same light)
	var means: Array[Color] = []
	var w := img.get_width()
	var h := img.get_height()
	for side in 2:
		var acc := Color(0, 0, 0, 0)
		var n := 0
		for y in range(int(h * 0.3), int(h * 0.7), 2):
			for x in range(int(w * (0.3 + 0.25 * side)), int(w * (0.45 + 0.25 * side)), 2):
				acc += img.get_pixel(x, y)
				n += 1
		means.append(acc / n)
	var flat := means[0]
	var shells := means[1]
	var worst := 0.0
	for c in 3:
		worst = maxf(worst, absf(shells[c] / maxf(flat[c], 1e-4) - 1.0))
	print("%s: flat lawn %d / %d / %d, shells' edge %d / %d / %d, worst channel off by %.0f %%" % [RenderingServer.get_current_rendering_method(),
		roundi(flat.r * 255.0), roundi(flat.g * 255.0), roundi(flat.b * 255.0), roundi(shells.r * 255.0), roundi(shells.g * 255.0), roundi(shells.b * 255.0), worst * 100.0])
	var ok := worst <= TOLERANCE
	print("PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
