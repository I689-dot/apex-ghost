extends Node
## The colour profile to look at, in seconds instead of a race: every surface of WorldColours as a slab with its name, the
## scanned road, a grey and a chrome ball, under the game's sky and light. Rendered:
## SHOT_DIR=<dir> [QUALITY=ultra CASES="clear:midday:-2:0 heavy_rain:midday:-8:0"] tools/godot/offscreen.sh --path godot
##   res://tests/runner.tscn -- res://tests/colour_chart.gd
## CASES: weather:time:camera pitch:camera yaw (degrees), a picture each (chart_0.png, chart_1.png ...), in one run.

const CASES := "clear:midday:-2:0 heavy_rain:midday:-8:0 clear:midday:16:40 clear:evening:4:0"

func _ready() -> void:
	_run.call_deferred()

func _env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d

func _slab(at: Vector3, size: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = m
	mi.mesh = b
	mi.position = at
	add_child(mi)

func _run() -> void:
	Settings.data.quality = _env("QUALITY", "ultra")
	Settings.data.graphics = {}
	Forest.ensure_globals()
	var q := Settings.quality_config()
	var g := Graphics.new()
	add_child(g)
	SpaLook.use({"id": "chart", "map": "chart"})
	var road := StandardMaterial3D.new()
	SpaLook._road_surface(road)
	var want := WorldColours.surface("road")
	var mean := SpaLook.ROAD_TEX_MEAN
	road.albedo_color = Color(SpaLook._enc(want.r / mean.r), SpaLook._enc(want.g / mean.g), SpaLook._enc(want.b / mean.b))
	var road_mat: Material = SpaLook._road_shader(road) if SpaLook.forward_plus() else road
	_slab(Vector3(0, -0.5, 0), Vector3(400, 1, 400), road_mat)
	var k := 0
	var all := WorldColours.SURFACES.duplicate()
	all["LAWN"] = WorldColours.LAWN
	all["grey 18 %"] = Color(0.18, 0.18, 0.18)
	for nm: String in all:
		var m := StandardMaterial3D.new()
		m.albedo_color = (all[nm] as Color).linear_to_srgb()
		m.roughness = 0.9
		var at := Vector3((k % 8 - 3.5) * 2.4, 0.6, -10.0 - (k / 8) * 3.5)
		_slab(at + Vector3(0, (k / 8) * 1.1, 0), Vector3(2.2, 1.2, 0.3), m)
		var l := Label3D.new()
		l.text = nm
		l.font_size = 40
		l.position = at + Vector3(0, (k / 8) * 1.1 + 0.42, 0.2)
		add_child(l)
		k += 1
	for b: Array in [[-3.0, 0.18, 0.0, 1.0], [3.0, 0.9, 1.0, 0.05]]:
		var ball := MeshInstance3D.new()
		var s := SphereMesh.new()
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(b[1], b[1], b[1]).linear_to_srgb()
		m.metallic = b[2]
		m.roughness = b[3]
		s.radius = 0.7
		s.height = 1.4
		s.material = m
		ball.mesh = s
		ball.position = Vector3(b[0], 0.7, -5.5)
		add_child(ball)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 2.2, 0)
	cam.fov = 60
	cam.far = 20000.0
	add_child(cam)
	cam.make_current()
	var n := 0
	for c: String in _env("CASES", CASES).split(" ", false):
		var f := c.split(":")
		var plan := Weather.plan_weather(7, {"weather": f[0], "time": f[1], "changes": "off"})
		var w := Weather.weather_at(plan, 0.0)
		var env := GameEnvironment.new(plan, q)
		env.set_look(SpaLook.env_look())
		add_child(env)
		RenderingServer.global_shader_parameter_set("track_wet", w.wetness)
		RenderingServer.global_shader_parameter_set("track_rain", w.rain)
		cam.rotation_degrees = Vector3(float(f[2]), float(f[3]), 0)
		# (the sky's parameters are pushed every 1.5 s; TAA and the eye settle)
		for i in 110:
			env.update(1.0 / 60.0, w, cam, Vector3.ZERO, Vector3.ZERO)
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/chart_%d.png" % [_env("SHOT_DIR", "user://"), n])
		n += 1
		env.queue_free()
		await get_tree().process_frame
	print("saved ", n)
	get_tree().quit()
