class_name GarageScene
extends SubViewportContainer
## The phone home's garage (the user, 2026-11-24: "a garage scene for the main menu ... not a photo with the car
## turning"; the references' loft garages: a dark glossy floor, white walls, tall bright windows, sun through a slatted
## roof in stripes): your car standing in it at three quarters, turned by dragging across the empty floor, the camera
## breathing a little. A room of boxes and planes in its own world; the car is CarStudio's near model, painted.
## On the phones (Compatibility) it draws at RENDER_SCALE_PHONE with less MSAA and no screen-space effects.

## The room (m): floor half-sizes, wall height, the slatted roof's spacing and slat width.
const HALF_W := 11.0
const HALF_D := 8.0
const HEIGHT := 6.0
const SLAT_STEP := 0.7
const SLAT_W := 0.28
## The phones' 3D resolution (of the screen's) and the drag's turn (rad per pixel).
const RENDER_SCALE_PHONE := 0.7
const DRAG_TURN := 0.008
## The camera's slow sway (rad) and its period (s).
const SWAY := 0.035
const SWAY_S := 14.0

var vp: SubViewport
var visual: CarVisual
var entry: Dictionary
var _livery: Dictionary
var _pivot := Node3D.new()
var _cam := Camera3D.new()
var _probe := ReflectionProbe.new()
var _yaw := 0.0
var _t := 0.0
var _phone := false

func _init(car: Dictionary, livery: Dictionary) -> void:
	entry = car
	_livery = livery
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_phone = str(ProjectSettings.get_setting("rendering/renderer/rendering_method")) != "forward_plus" or OS.has_feature("mobile")
	vp = SubViewport.new()
	vp.name = "garage"
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X if _phone else Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	if _phone:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = RENDER_SCALE_PHONE
	add_child(vp)
	_build_room()
	vp.add_child(_pivot)
	_cam.fov = 36.0
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.current = true
	vp.add_child(_cam)
	_show.call_deferred()

## The car once its model has loaded in the background (the garage appears at once, the car a moment later).
func _show() -> void:
	await CarStudio.load_model_async(entry, true)
	if not is_instance_valid(vp):
		return
	visual = CarStudio._car(entry, _livery)
	if visual != null:
		_pivot.add_child(visual)
		CarPaint.apply(visual, _livery)
		# the probe again with the car in it (the floor and the windows' glass reflect it)
		_probe.update_mode = ReflectionProbe.UPDATE_ONCE

func set_livery(livery: Dictionary) -> void:
	_livery = livery
	if visual != null:
		CarPaint.apply(visual, livery)

func _process(dt: float) -> void:
	_t += dt
	_pivot.rotation.y = _yaw
	var length: float = float(entry.get("dims", {}).get("length", 4.6))
	# three quarters from the front left, at a person's eye height, the car a little right of centre (the home's
	# left column covers the left)
	var a := deg_to_rad(40.0) + SWAY * sin(_t * TAU / SWAY_S)
	var d := length * 1.75
	_cam.position = Vector3(sin(a) * d, 1.35, cos(a) * d)
	_cam.look_at(Vector3(0, 0.45, 0), Vector3.UP)
	_cam.h_offset = -length * 0.08

func _gui_input(e: InputEvent) -> void:
	# a drag across the floor turns the car (a touch arrives as the mouse: the project emulates it)
	var m := e as InputEventMouseMotion
	if m != null and (m.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_yaw += m.relative.x * DRAG_TURN
		accept_event()

# --------------------------------------------------------------- room ---

func _build_room() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.025)
	# a bright sky for the ambient and the paint's reflections where the probe has nothing nearer
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.95, 0.97, 1.0)
	sky_mat.sky_horizon_color = Color(0.7, 0.72, 0.75)
	sky_mat.ground_horizon_color = Color(0.25, 0.25, 0.27)
	sky_mat.ground_bottom_color = Color(0.06, 0.06, 0.07)
	sky_mat.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# (the phones' renderer draws the shade under the slats near black at 0.35; 0.6 still harsh on the Pixel)
	env.ambient_light_energy = 0.9 if _phone else 0.35
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	# (1.0 blew the windows and the white wall out, the floor stripes harsh)
	env.tonemap_exposure = 0.85
	if not _phone:
		# the floor mirrors the car; the corners and the car's underside darken
		env.ssr_enabled = true
		env.ssr_max_steps = 48
		env.ssao_enabled = true
		env.ssao_intensity = 1.2
		env.glow_enabled = true
		env.glow_intensity = 0.25
		env.glow_hdr_threshold = 1.4
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	# the sun through the slatted roof: stripes of light and shade across the floor and the car
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 28, 0)
	sun.light_energy = 1.7
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	# a phone (seen on the Pixel, 2026-12-02): the slats' stripes black and white over every wall and the car near black;
	# their shade lighter there
	if _phone:
		sun.shadow_opacity = 0.55
	sun.shadow_blur = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 30.0
	vp.add_child(sun)
	# soft boxes over the car: highlights along its roof and bonnet
	for x: float in [-1.6, 1.6]:
		var spot := SpotLight3D.new()
		spot.position = Vector3(x, 4.8, 0.5)
		spot.rotation_degrees = Vector3(-90, 0, 0)
		spot.spot_range = 9.0
		spot.spot_angle = 50.0
		spot.light_energy = 3.0
		spot.light_color = Color(0.95, 0.97, 1.0)
		vp.add_child(spot)

	var floor_m := _mat(Color(0.13, 0.135, 0.145), 0.12)
	floor_m.metallic_specular = 0.7
	_plane(Vector2(HALF_W * 2.0, HALF_D * 2.0), floor_m, Vector3.ZERO, Vector3.ZERO)
	# a slightly lighter painted bay under the car
	var bay := _mat(Color(0.2, 0.205, 0.215), 0.18)
	bay.metallic_specular = 0.6
	_plane(Vector2(6.4, 9.0), bay, Vector3(0, 0.003, 0), Vector3.ZERO)
	var line := _mat(Color(0.85, 0.85, 0.82), 0.5)
	for x: float in [-3.2, 3.2]:
		_box(Vector3(0.08, 0.004, 9.0), line, Vector3(x, 0.004, 0))

	var wall := _mat(Color(0.7, 0.71, 0.72), 0.85)
	var seam := _mat(Color(0.55, 0.56, 0.58), 0.8)
	# the back wall: tall windows, bright outside
	_box(Vector3(HALF_W * 2.0, HEIGHT, 0.2), wall, Vector3(0, HEIGHT * 0.5, -HALF_D))
	# outside: sky, a bright haze at the horizon, a line of trees (plain white panes read as blocks, not windows)
	var outside := Gradient.new()
	outside.offsets = PackedFloat32Array([0.0, 0.55, 0.72, 0.78, 1.0])
	outside.colors = PackedColorArray([Color(0.5, 0.66, 0.92), Color(0.86, 0.9, 0.95), Color(0.8, 0.84, 0.8), Color(0.22, 0.32, 0.18), Color(0.16, 0.22, 0.12)])
	var view := GradientTexture2D.new()
	view.gradient = outside
	view.fill_from = Vector2(0, 0)
	view.fill_to = Vector2(0, 1)
	view.width = 4
	view.height = 128
	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_texture = view
	glass.albedo_color = Color(1.15, 1.15, 1.15)
	var frame := _mat(Color(0.08, 0.085, 0.09), 0.4)
	for i in range(1, 4):
		var cx := -6.6 + i * 4.4
		_box(Vector3(3.6, 4.2, 0.05), glass, Vector3(cx, 2.6, -HALF_D + 0.12))
		for fx: float in [-1.85, 0.0, 1.85]:
			_box(Vector3(0.12, 4.4, 0.12), frame, Vector3(cx + fx, 2.6, -HALF_D + 0.16))
		for fy: float in [0.45, 2.6, 4.75]:
			_box(Vector3(3.8, 0.12, 0.12), frame, Vector3(cx, fy, -HALF_D + 0.16))
	# the side walls: white panels and their seams
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.2, HEIGHT, HALF_D * 2.0), wall, Vector3(side * HALF_W, HEIGHT * 0.5, 0))
		var z := -HALF_D + 2.0
		while z < HALF_D:
			_box(Vector3(0.04, HEIGHT, 0.04), seam, Vector3(side * (HALF_W - 0.12), HEIGHT * 0.5, z))
			z += 2.0
	# the front wall behind the camera (the paint and the floor reflect it)
	_box(Vector3(HALF_W * 2.0, HEIGHT, 0.2), wall, Vector3(0, HEIGHT * 0.5, HALF_D))
	# the slatted roof and the bright sky above it
	var slat := _mat(Color(0.9, 0.9, 0.9), 0.7)
	var x := -HALF_W
	while x <= HALF_W:
		_box(Vector3(SLAT_W, 0.5, HALF_D * 2.0), slat, Vector3(x, HEIGHT, 0))
		x += SLAT_STEP
	var skylight := StandardMaterial3D.new()
	skylight.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skylight.albedo_color = Color(1.6, 1.65, 1.75)
	_plane(Vector2(HALF_W * 2.0, HALF_D * 2.0), skylight, Vector3(0, HEIGHT + 0.8, 0), Vector3(180, 0, 0))
	_props()

	# the room's reflection, for the paint and the floor (box-projected: the windows appear where they are)
	_probe.size = Vector3(HALF_W * 2.0, HEIGHT + 1.0, HALF_D * 2.0)
	_probe.position = Vector3(0, 1.0, 0)
	_probe.origin_offset = Vector3(0, -0.5, 0)
	_probe.box_projection = true
	_probe.interior = true
	_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	vp.add_child(_probe)

## Tyres stacked in the corner, a red tool chest, the game's name on the wall.
func _props() -> void:
	var rubber := _mat(Color(0.03, 0.03, 0.035), 0.75)
	for stack: Vector3 in [Vector3(-8.6, 0, -6.6), Vector3(-7.7, 0, -6.9)]:
		for i in 4:
			var t := TorusMesh.new()
			t.inner_radius = 0.2
			t.outer_radius = 0.34
			var mi := MeshInstance3D.new()
			mi.mesh = t
			mi.material_override = rubber
			mi.scale = Vector3(1, 1.6, 1)
			mi.position = stack + Vector3(0, 0.12 + i * 0.25, 0)
			vp.add_child(mi)
	var red := _mat(Color(0.62, 0.05, 0.06), 0.35)
	red.metallic = 0.4
	_box(Vector3(1.8, 1.0, 0.6), red, Vector3(7.6, 0.5, -7.4))
	var handle := _mat(Color(0.75, 0.76, 0.78), 0.25)
	handle.metallic = 1.0
	for i in 4:
		_box(Vector3(1.7, 0.015, 0.02), _mat(Color(0.2, 0.02, 0.02), 0.5), Vector3(7.6, 0.2 + i * 0.22, -7.09))
		_box(Vector3(0.5, 0.03, 0.04), handle, Vector3(7.6, 0.3 + i * 0.22, -7.07))
	# the game's name painted on the back wall where a window would be (GRID near black on the white wall, CORSA red)
	var x := -8.2
	for part: Array in [["GRID", Color(0.08, 0.085, 0.09)], ["CORSA", Color(0.86, 0.08, 0.12)]]:
		var t := TextMesh.new()
		t.text = part[0]
		t.font = load("res://assets_static/fonts/BarlowCondensed-ExtraBoldItalic.ttf")
		t.font_size = 120
		t.pixel_size = 0.008
		t.depth = 0.03
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var mi := MeshInstance3D.new()
		mi.mesh = t
		mi.material_override = _mat(part[1], 0.5)
		mi.position = Vector3(x, 3.0, -HALF_D + 0.12)
		vp.add_child(mi)
		x += t.get_aabb().size.x + 0.05

static func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _box(s: Vector3, m: Material, pos: Vector3) -> void:
	var b := BoxMesh.new()
	b.size = s
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.material_override = m
	mi.position = pos
	vp.add_child(mi)

func _plane(s: Vector2, m: Material, pos: Vector3, rot_deg: Vector3) -> void:
	var p := PlaneMesh.new()
	p.size = s
	var mi := MeshInstance3D.new()
	mi.mesh = p
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot_deg
	vp.add_child(mi)
