extends Node
## The phone's reward pictures (assets_static/ui/rewards/<kind>.png: coin, credit, chest, gift, trophy, blueprint, and
## each career rival's helmet in their colours, helmet_<cup>.png from Progression.RIVALS),
## rendered here as small 3D studio shots on a transparent background (the user, 2026-11-24: "avoid CSS-created
## things": they were circles and rectangles drawn in code). Each is built from meshes and CSG, lit by a key light, a
## rim light and a sky for the metal's reflections, drawn at twice the size with MSAA and scaled down.
##   tools/godot/reward-icons.sh     (opens a small window for a few seconds; runs in tests/runner.tscn for the app's
##   classes)

## The saved size (px) and the size drawn before scaling down.
const OUT_PX := 384
const DRAW_PX := 768
const DIR := "res://assets_static/ui/rewards/"

var _vp: SubViewport

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(DRAW_PX, DRAW_PX)
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_8X
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var kinds: Array = ["coin", "credit", "chest", "gift", "trophy", "blueprint"]
	for cup: String in Progression.RIVALS:
		kinds.append("helmet_" + cup)
	for kind: String in kinds:
		var scene := _studio()
		var cam_dist: float = _helmet(scene, Progression.RIVALS[kind.trim_prefix("helmet_")]) if kind.begins_with("helmet_") else call("_" + kind, scene)
		var cam := Camera3D.new()
		cam.fov = 28.0
		scene.add_child(cam)
		_vp.add_child(scene)
		cam.look_at_from_position(Vector3(0, 0.55, 1).normalized() * cam_dist, Vector3.ZERO)
		cam.current = true
		for i in 6:
			await RenderingServer.frame_post_draw
		var img := _fit(_vp.get_texture().get_image())
		img.save_png(ProjectSettings.globalize_path(DIR + kind + ".png"))
		print("rewards/%s.png" % kind)
		scene.queue_free()
		await get_tree().process_frame
	get_tree().quit(0)

## The object trimmed to what it covers, centred in a square with MARGIN round it, at OUT_PX: each fills its icon's
## box (with the studio's empty space round them they read small beside the symbols).
const MARGIN := 0.04

static func _fit(img: Image) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	var used := img.get_used_rect()
	var side := int(maxf(used.size.x, used.size.y) * (1.0 + 2.0 * MARGIN))
	var sq := Image.create(side, side, false, Image.FORMAT_RGBA8)
	sq.fill(Color(0, 0, 0, 0))
	sq.blit_rect(img, used, Vector2i((side - used.size.x) / 2, (side - used.size.y) / 2))
	sq.resize(OUT_PX, OUT_PX, Image.INTERPOLATE_LANCZOS)
	return sq

# --------------------------------------------------------------- studio ---

## Lights and a sky (reflected by the metal; the background stays transparent).
func _studio() -> Node3D:
	var s := Node3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.85, 0.9, 1.0)
	sm.sky_horizon_color = Color(1.0, 0.95, 0.85)
	sm.ground_horizon_color = Color(0.35, 0.3, 0.28)
	sm.ground_bottom_color = Color(0.08, 0.07, 0.07)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.5
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	s.add_child(we)
	var key := DirectionalLight3D.new()
	key.light_energy = 2.2
	key.rotation_degrees = Vector3(-50, -35, 0)
	key.shadow_enabled = true
	s.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_energy = 1.2
	rim.light_color = Color(1.0, 0.92, 0.8)
	rim.rotation_degrees = Vector3(-20, 150, 0)
	s.add_child(rim)
	return s

static func _mat(c: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m

static func _mesh(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	parent.add_child(mi)
	return mi

static func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b

static func _cyl(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 96
	return c

static func _torus(inner: float, outer: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 96
	t.ring_segments = 24
	return t

const GOLD := Color(1.0, 0.74, 0.3)
const GOLD_DEEP := Color(0.86, 0.56, 0.16)

# --------------------------------------------------------------- items ---

## A coin standing a little turned: a polished rim, a brushed field and its raised letters.
func _coin_of(s: Node3D, text: String, c: Color, deep: Color) -> float:
	var g := Node3D.new()
	g.rotation_degrees = Vector3(0, -28, 0)
	s.add_child(g)
	var polished := _mat(c, 1.0, 0.18)
	var brushed := _mat(deep, 0.9, 0.38)
	# the letters: some diffuse colour so they read in the key light, not only as a reflection of the dark ground
	var letters := _mat(c.lightened(0.1), 0.7, 0.26)
	letters.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(g, _cyl(1.0, 0.18), polished, Vector3.ZERO, Vector3(90, 0, 0))
	_mesh(g, _cyl(0.82, 0.19), brushed, Vector3.ZERO, Vector3(90, 0, 0))
	for z: float in [0.095, -0.095]:
		_mesh(g, _torus(0.82, 0.98), polished, Vector3(0, 0, z), Vector3(90, 0, 0), Vector3(1, 0.35, 1))
	var t := TextMesh.new()
	t.text = text
	t.font = load("res://assets_static/fonts/BarlowCondensed-ExtraBold.ttf")
	t.font_size = 96
	t.pixel_size = 0.011 if text.length() == 1 else 0.0085
	t.depth = 0.05
	t.curve_step = 0.25
	_mesh(g, t, letters, Vector3(0, -0.02, 0.12))
	return 4.9

func _coin(s: Node3D) -> float:
	return _coin_of(s, "G", GOLD, GOLD_DEEP)

func _credit(s: Node3D) -> float:
	return _coin_of(s, "CR", Color(0.82, 0.86, 0.92), Color(0.55, 0.6, 0.68))

## A wooden chest with gold bands and lock plate, its lid rounded.
func _chest(s: Node3D) -> float:
	var g := Node3D.new()
	g.rotation_degrees = Vector3(0, -30, 0)
	g.position = Vector3(0, -0.2, 0)
	s.add_child(g)
	var wood := _mat(Color.WHITE, 0.0, 0.72)
	wood.albedo_texture = ImageTexture.create_from_image(_planks())
	wood.uv1_triplanar = true
	wood.uv1_scale = Vector3(0.9, 0.9, 0.9)
	var gold := _mat(GOLD, 1.0, 0.25)
	_mesh(g, _box(1.6, 0.9, 1.0), wood, Vector3.ZERO)
	_mesh(g, _cyl(0.5, 1.6), wood, Vector3(0, 0.45, 0), Vector3(0, 0, 90))
	for x: float in [-0.55, 0.55]:
		_mesh(g, _box(0.14, 0.92, 1.03), gold, Vector3(x, 0, 0))
		_mesh(g, _cyl(0.52, 0.14), gold, Vector3(x, 0.45, 0), Vector3(0, 0, 90))
	_mesh(g, _box(1.62, 0.1, 1.03), gold, Vector3(0, 0.42, 0))
	_mesh(g, _box(0.3, 0.38, 0.06), gold, Vector3(0, 0.36, 0.52))
	_mesh(g, _box(0.07, 0.14, 0.02), _mat(Color(0.08, 0.06, 0.04), 0.3, 0.6), Vector3(0, 0.32, 0.555))
	return 5.6

## A red box under a gold ribbon and bow.
func _gift(s: Node3D) -> float:
	var g := Node3D.new()
	g.rotation_degrees = Vector3(0, -32, 0)
	g.position = Vector3(0, -0.3, 0)
	s.add_child(g)
	var red := _mat(Color(0.78, 0.07, 0.12), 0.0, 0.32)
	red.clearcoat_enabled = true
	var gold := _mat(GOLD, 0.9, 0.3)
	_mesh(g, _box(1.2, 0.95, 1.2), red, Vector3.ZERO)
	_mesh(g, _box(1.3, 0.26, 1.3), red, Vector3(0, 0.56, 0))
	_mesh(g, _box(0.2, 1.24, 1.32), gold, Vector3(0, 0.15, 0))
	_mesh(g, _box(1.32, 1.24, 0.2), gold, Vector3(0, 0.15, 0))
	for side: float in [-1.0, 1.0]:
		var loop := _mesh(g, _torus(0.13, 0.24), gold, Vector3(side * 0.21, 0.86, 0), Vector3(90, 0, side * -35), Vector3(1, 1, 1))
		loop.rotation_degrees = Vector3(0, 90 + side * 20, 90)
	_mesh(g, _cyl(0.09, 0.12), gold, Vector3(0, 0.74, 0))
	return 5.4

## A gold cup on a dark plinth (spun from its outline), two handles.
func _trophy(s: Node3D) -> float:
	var g := Node3D.new()
	g.position = Vector3(0, -0.65, 0)
	g.rotation_degrees = Vector3(0, -18, 0)
	s.add_child(g)
	var gold := _mat(GOLD, 1.0, 0.2)
	var cup := CSGPolygon3D.new()
	cup.mode = CSGPolygon3D.MODE_SPIN
	cup.spin_degrees = 360.0
	cup.spin_sides = 72
	cup.smooth_faces = true
	cup.polygon = PackedVector2Array([Vector2(0, 0), Vector2(0.5, 0), Vector2(0.5, 0.1), Vector2(0.2, 0.16), Vector2(0.09, 0.3), Vector2(0.08, 0.55), Vector2(0.2, 0.66), Vector2(0.5, 0.82), Vector2(0.62, 1.32), Vector2(0.56, 1.32), Vector2(0.45, 0.88), Vector2(0, 0.8)])
	cup.material = gold
	g.add_child(cup)
	for side: float in [-1.0, 1.0]:
		_mesh(g, _torus(0.15, 0.22), gold, Vector3(side * 0.62, 1.04, 0), Vector3(90, 0, 0), Vector3(0.8, 1, 1.25))
	_mesh(g, _box(0.85, 0.22, 0.85), _mat(Color(0.1, 0.1, 0.11), 0.2, 0.35), Vector3(0, -0.11, 0))
	_mesh(g, _box(0.5, 0.08, 0.02), gold, Vector3(0, -0.11, 0.43))
	return 6.0

## Two sheets of blueprint (a grid and a car's outline in white on blue), the top one curling at its end.
func _blueprint(s: Node3D) -> float:
	var g := Node3D.new()
	g.rotation_degrees = Vector3(18, -20, -8)
	s.add_child(g)
	var tex := ImageTexture.create_from_image(_blueprint_image())
	var paper := _mat(Color.WHITE, 0.0, 0.75)
	paper.albedo_texture = tex
	paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var under := _mat(Color(0.08, 0.26, 0.6), 0.0, 0.8)
	_mesh(g, _box(1.6, 0.02, 1.15), under, Vector3(0.12, -0.04, -0.1), Vector3(0, 12, 0))
	_mesh(g, _box(1.6, 0.02, 1.15), under, Vector3.ZERO)
	# the drawing on a plane over the top sheet (a box spreads one texture over its six faces)
	var face := PlaneMesh.new()
	face.size = Vector2(1.6, 1.15)
	_mesh(g, face, paper, Vector3(0, 0.0105, 0))
	_mesh(g, _cyl(0.09, 1.15), under, Vector3(0.84, 0.08, 0), Vector3(90, 0, 0))
	return 5.0

## Wood planks for the chest: brown boards with darker gaps and a little grain.
static func _planks() -> Image:
	var n := 256
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in n:
		var board := y / 32
		var base := Color(0.36, 0.18, 0.07).lightened(0.06 * (board % 3))
		for x in n:
			var grain := 0.05 * sin(x * 0.09 + board * 1.7 + sin(x * 0.021) * 3.0)
			var c := base.lightened(grain) if grain > 0.0 else base.darkened(-grain)
			if y % 32 < 2:
				c = Color(0.12, 0.06, 0.02)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return img

static func _blueprint_image() -> Image:
	var w := 640
	var h := 460
	var img := Image.create(w, h, true, Image.FORMAT_RGBA8)
	img.fill(Color(0.1, 0.34, 0.72))
	var line := Color(0.55, 0.72, 0.95)
	for x in range(0, w, 32):
		img.fill_rect(Rect2i(x, 0, 2, h), line)
	for y in range(0, h, 32):
		img.fill_rect(Rect2i(0, y, w, 2), line)
	img.fill_rect(Rect2i(14, 14, w - 28, 4), Color.WHITE)
	img.fill_rect(Rect2i(14, h - 18, w - 28, 4), Color.WHITE)
	# the car's outline (Phosphor's light car-profile, white)
	var svg := FileAccess.get_file_as_string("res://assets_static/ui/rewards/blueprint_car.svg")
	var car := Image.new()
	car.load_svg_from_string(svg, 1.7)
	car.convert(Image.FORMAT_RGBA8)
	img.blend_rect(car, Rect2i(Vector2i.ZERO, car.get_size()), Vector2i((w - car.get_width()) / 2, (h - car.get_height()) / 2))
	img.generate_mipmaps()
	return img

## A rival's racing helmet, three quarters from the front: the shell in their colour with a stripe of the other, a dark
## iridium visor, the chin and neck in black, a small spoiler.
func _helmet(s: Node3D, look: Dictionary) -> float:
	var g := Node3D.new()
	g.rotation_degrees = Vector3(0, 35, 0)
	s.add_child(g)
	var shell := _mat(Color(str(look.colour)), 0.0, 0.22)
	shell.clearcoat_enabled = true
	var accent := _mat(Color(str(look.accent)), 0.0, 0.25)
	var visor := _mat(Color(0.05, 0.06, 0.1), 0.9, 0.08)
	var black := _mat(Color(0.03, 0.03, 0.035), 0.1, 0.5)
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 96
	sph.rings = 48
	_mesh(g, sph, shell, Vector3.ZERO, Vector3.ZERO, Vector3(0.92, 0.98, 1.08))
	# the stripe over the top, front to back (a ring turned upright, widened across the head)
	_mesh(g, _torus(0.97, 1.03), accent, Vector3.ZERO, Vector3(0, 0, 90), Vector3(1.0, 4.0, 1.09))
	# the visor: a flattened sphere set forward, a wide dark band across the face
	_mesh(g, sph, visor, Vector3(0, 0.06, 0.27), Vector3(-6, 0, 0), Vector3(0.9, 0.44, 0.95))
	# the chin bar and the neck opening
	_mesh(g, sph, shell, Vector3(0, -0.5, 0.42), Vector3.ZERO, Vector3(0.7, 0.32, 0.62))
	_mesh(g, _cyl(0.7, 0.3), black, Vector3(0, -0.88, -0.05), Vector3(-10, 0, 0))
	# the spoiler on the crown at the back, lying along the shell
	_mesh(g, _box(0.7, 0.06, 0.26), accent, Vector3(0, 0.66, -0.7), Vector3(-42, 0, 0))
	return 6.2
