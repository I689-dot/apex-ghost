class_name MobileStage
extends Control
## The studio behind every screen of the phone's menus (the user, 2026-12-20: the approved prototype): your car on a
## pale floor that mirrors it, before a wall in the colour of its paint with a word across it in giant letters. One
## node, kept from screen to screen in the app's background layer (App.bg): the camera glides from one view to the next
## and the car is loaded once. A page without the car keeps the wall and its word (flat()), or shows a photo (photo()).
##
## The car is its full model (CarStudio.FULL) in a viewport with a clear background, drawn over the wall. Gone while a race is
## loaded or driven (App.start_loading calls close()): nothing of it stays in memory then.

## Where the camera stands for each screen: azimuth, elevation (rad), distance (m), what it looks at, and where that is
## on the screen (shares of its size from the middle: right and down positive).
const VIEWS := {
	"home": [0.62, 0.085, 9.3, Vector3(0, 0.56, 0), Vector2(0.0, 0.005)],
	"garage": [0.98, 0.1, 10.6, Vector3(0, 0.56, 0), Vector2(-0.07, -0.07)],
	"base": [0.86, 0.15, 10.2, Vector3(0, 0.56, 0), Vector2(0.0, -0.13)],
	"finish": [0.5, 0.2, 6.4, Vector3(0, 0.65, 1.0), Vector2(0.0, -0.13)],
	"design": [0.72, 0.48, 11.0, Vector3(0, 0.5, 0), Vector2(0.0, -0.13)],
	"accent": [1.1, 0.28, 11.0, Vector3(0, 0.5, 0), Vector2(0.0, -0.13)],
	"number": [1.45, 0.12, 6.8, Vector3(0, 0.6, 0.4), Vector2(0.0, -0.13)],
	"aero": [2.5, 0.2, 8.0, Vector3(0, 0.75, -0.9), Vector2(0.0, -0.13)],
	"calipers": [1.3, 0.03, 4.8, Vector3(0.6, 0.42, 1.1), Vector2(-0.1, -0.1)],
	"engine": [0.18, 0.3, 6.6, Vector3(0, 0.6, 0.8), Vector2(-0.03, 0.02)],
	"turbo": [0.75, 0.1, 6.2, Vector3(0.2, 0.5, 0.8), Vector2(-0.03, 0.02)],
	"gearbox": [2.55, 0.14, 6.8, Vector3(0, 0.5, -0.8), Vector2(-0.03, 0.02)],
	"weight": [1.57, 0.06, 11.5, Vector3(0, 0.5, 0), Vector2(-0.03, 0.02)],
	"tyres": [1.32, 0.03, 4.8, Vector3(0.6, 0.42, 1.2), Vector2(-0.03, 0.02)],
	"scan": [0.95, 0.1, 9.6, Vector3(0, 0.55, 0), Vector2(-0.14, 0.0)],
	"results": [0.36, 0.05, 9.4, Vector3(0, 0.62, 0), Vector2(0.005, 0.07)],
	"reveal": [0.5, 0.07, 10.4, Vector3(0, 0.56, 0), Vector2(0.0, 0.02)],
}
const FOV := 28.0
## The phones' 3D resolution (of the screen's real pixels, not of the menus' canvas: on a Pixel 10a that is 1075x478,
## and the car drawn at it was a blur of 860x383 on a 2424x1080 screen).
const RENDER_SCALE_PHONE := 1.0
## A backdrop's file is kept under this mark (show_photo's photo of the same file is another thing: it has no car).
const BACKDROP := "back:"
## The share of the backdrop's photo, from its middle and its foot, whose colour the floor takes (where the car stands).
const GROUND := Rect2(0.3, 0.78, 0.4, 0.2)
## How fast the camera, the light and the floor's tint settle (1/s).
const GLIDE := 5.2
## A finger across the whole screen turns the car this far (rad).
const DRAG_TURN := 5.0
## Two fingers on the garage's car bring the camera closer (the user, 2026-12-23): the share of the view's distance at the
## closest (4.8 m from the car's middle, as near as the closest of the VIEWS: never inside it); the farthest is the view
## itself. ZOOM_WHEEL: a notch of a mouse's wheel (the layout tried on a computer).
const ZOOM_NEAR := 0.45
const ZOOM_WHEEL := 0.9

## A car's model is in the studio (set_car loads it in the background).
signal shown

## The view the camera was last sent to (VIEWS).
var view := "home"
var entry: Dictionary = {}
var livery: Dictionary = {}

var _app: App
var _wall := ColorRect.new()
var _wall_mat := ShaderMaterial.new()
var _word := Label.new()
var _photo: Control = null
var _photo_file := ""
var _photo_shade: Control = null
# the ground's colour of the backdrop's photo (its floor is drawn in it); clear: no backdrop
var _ground := Color(0, 0, 0, 0)
var _dark := ColorRect.new()
var _box := TextureRect.new()
var _vp := SubViewport.new()
var _cam := Camera3D.new()
var _env := Environment.new()
var _key := DirectionalLight3D.new()
var _rim := DirectionalLight3D.new()
var _floor_mat := ShaderMaterial.new()
var _pivot := Node3D.new()
var _mirror := Node3D.new()
var _car: CarVisual = null
var _copy: CarVisual = null
var _wash: ShaderMaterial = null
var _load := 0
var _loading := false
# one tween at a time each: the car's fade, the wash along it, the word on the wall
var _fade: Tween = null
var _wash_run: Tween = null
var _word_run: Tween = null
var _word_to := ""
var _word_room := 1.0
var _phone := false

# the camera's place now and where it goes: [azimuth, elevation, distance, target, shift]
var _cur: Array = (VIEWS.home as Array).duplicate()
var _to: Array = (VIEWS.home as Array).duplicate()
var _turn := 0.0
var _tilt := 0.0
var _spin := 0.0
var _held := false
var _zoom := 1.0
# the fingers on the car (index -> place): two of them zoom
var _fingers: Dictionary[int, Vector2] = {}
var _sway := 0.0
var _swaying := false
var _light := 1.0
var _light_to := 1.0
var _glow := 0.0
var _floor := Color.WHITE
var _floor_to := Color.WHITE
var _shots: Array = []
var _shot: Dictionary = {}
var _shot_done := Callable()

# ------------------------------------------------------------------ use ---

## The app's studio, made when it is first asked for.
static func of(app: App) -> MobileStage:
	var s := app.bg.get_node_or_null("stage") as MobileStage
	if s == null or s.is_queued_for_deletion():
		s = MobileStage.new(app)
		app.bg.add_child(s)
	s.visible = true
	return s

## Out of sight for a page with its own background (the PC's pages shown on a phone).
static func hide_for(app: App) -> void:
	var s := app.bg.get_node_or_null("stage") as MobileStage
	if s != null:
		s.visible = false

## Gone: a race loads (its memory is wanted there).
static func close(app: App) -> void:
	var s := app.bg.get_node_or_null("stage")
	if s != null:
		s.name = "stage_old"
		s.queue_free()

## Your car seen from a screen's view (`at`); `word` across the wall (the car's own when empty). `back`: a photo of
## ui/menu behind the car in place of the wall (_backdrop), `shades` over it as show_photo's.
static func show_car(app: App, at: String, word: String = "", car: Dictionary = {}, back: String = "", shades: Array = []) -> MobileStage:
	var s := of(app)
	var c := car if not car.is_empty() else CarStudio.my_car()
	if c.is_empty():
		s.flat(word)
		return s
	# (the same backdrop asked for again, the page built again: it stays, without a blink)
	if back == "" or s._photo_file != BACKDROP + back:
		s._unphoto()
	s.set_car(c, CarStudio.livery_of(str(c.id)))
	s.lights(1.0)
	s.dim(0.0)
	s._box.visible = true
	s.look(at)
	s.word(word if word != "" else word_of(c))
	if back != "":
		s._backdrop(back, shades)
	return s

## A page without the car: the wall in its colour and the page's word.
static func show_flat(app: App, word: String) -> MobileStage:
	var s := of(app)
	if s.livery.is_empty():
		s.livery = CarStudio.my_livery()
		s._paint_wall()
	s.flat(word)
	return s

## A page over a photo of ui/menu; `shades`: [stops, direction] pairs (MobileKit.shade). `wide` (rem): the photo that
## wide at the top right, `colour` round it, instead of filling the screen.
static func show_photo(app: App, file: String, shades: Array, focus: Vector2 = Vector2(0.5, 0.55), colour: Color = MobileKit.INK, wide: float = 0.0) -> MobileStage:
	var s := of(app)
	# the same photo asked for again (a page redrawn by the room's news): it stays, without a blink
	if s._photo != null and s._photo_file == file:
		return s
	s.flat("")
	s._photo_file = file
	if wide > 0.0:
		var back := ColorRect.new()
		back.color = colour
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UIKit.full(back)
		var tex := MobileKit.load_menu(file)
		MobileKit.pin(back, MobileKit.picture(file, wide, wide * tex.get_height() / tex.get_width()), "tr", 0.0, 0.0)
		s._photo = back
	else:
		s._photo = MobileKit.Cover.new(MobileKit.load_menu(file), focus)
	s.add_child(s._photo)
	s._photo_shade = Control.new()
	s._photo_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(s._photo_shade)
	for g: Array in shades:
		s._photo_shade.add_child(MobileKit.shade(g[0], g[1], colour))
	s.add_child(s._photo_shade)
	s._photo.modulate.a = 0.0
	s._photo.create_tween().tween_property(s._photo, "modulate:a", 1.0, 0.25)
	return s

## The word on the wall for a car: its model, without the class.
static func word_of(car: Dictionary) -> String:
	var n := str(car.get("name", "")).trim_prefix(str(car.get("manufacturer", ""))).strip_edges()
	for cut: String in [" GT3 Evo II", " GT3 Evo", " GT3 R", " GT3"]:
		n = n.trim_suffix(cut)
	return (n if n.length() > 3 else str(car.get("manufacturer", n))).to_upper()

# ----------------------------------------------------------------- build ---

func _init(app: App) -> void:
	_app = app
	name = "stage"
	UIKit.full(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_phone = RenderingServer.get_current_rendering_method() == "gl_compatibility"
	_wall_mat.shader = _shader("shader_type canvas_item;\nuniform vec4 wall : source_color;\nuniform vec4 glow : source_color;\nvoid fragment() { float d = length((UV - vec2(0.56, 0.38)) / vec2(0.75, 0.95)); COLOR = mix(glow, wall, smoothstep(0.0, 0.72, d)); }\n")
	_wall.material = _wall_mat
	_wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(_wall)
	add_child(_wall)
	_word.add_theme_font_override("font", MobileKit.font(900, true, 125))
	_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_word.offset_transform_enabled = true
	add_child(_word)
	_dark.color = Color("08090b")
	_dark.modulate.a = 0.0
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(_dark)
	add_child(_dark)
	_box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(_box)
	add_child(_box)
	_vp.name = "studio"
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	# (and the shading's own sparkle on the glossy paint, which MSAA does not reach)
	_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_box.add_child(_vp)
	_box.texture = _vp.get_texture()
	_build_studio()
	resized.connect(_fit_word)
	resized.connect(_fit_studio)

## The studio's picture follows the screen's pixels (the canvas it is laid out in is much coarser on a phone).
func _fit_studio() -> void:
	if not is_inside_tree():
		return
	var px := size * get_viewport().get_final_transform().get_scale() * (RENDER_SCALE_PHONE if _phone else 1.0)
	_vp.size = Vector2i(maxi(2, roundi(px.x)), maxi(2, roundi(px.y)))

static func _shader(code: String) -> Shader:
	var s := Shader.new()
	s.code = code
	return s

func _build_studio() -> void:
	_env.background_mode = Environment.BG_CLEAR_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = _softboxes()
	var sky := Sky.new()
	sky.sky_material = pano
	# (the paint mirrors it: at 256 a face its boxes' edges showed as steps on a phone's screen)
	sky.radiance_size = Sky.RADIANCE_SIZE_512
	_env.sky = sky
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 1.0
	var we := WorldEnvironment.new()
	we.environment = _env
	_vp.add_child(we)
	_key.look_at_from_position(Vector3(2.5, 7.0, 3.0), Vector3.ZERO)
	_rim.look_at_from_position(Vector3(-5.0, 2.5, -5.0), Vector3.ZERO)
	_vp.add_child(_key)
	_vp.add_child(_rim)
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.projection = Camera3D.PROJECTION_FRUSTUM
	_cam.near = 0.1
	_cam.far = 60.0
	_cam.current = true
	_vp.add_child(_cam)
	_vp.add_child(_pivot)
	_mirror.scale = Vector3(1, -1, 1)
	_vp.add_child(_mirror)
	# the floor: a pale tint that lets the mirrored car through near it, the car's shadow, a round edge against the wall;
	# over a backdrop (veil 0) only a pool round the car in the photo's ground colour, its shadow and some of its reflection
	var m := PlaneMesh.new()
	m.size = Vector2(44, 44)
	_floor_mat.shader = _shader("shader_type spatial;\nrender_mode unshaded, cull_back, depth_draw_never, shadows_disabled;\nuniform vec3 tint : source_color = vec3(1.0);\nuniform float light = 1.0;\nuniform vec2 car = vec2(1.0, 2.35);\nuniform float veil = 1.0;\nvarying vec2 p;\nvoid vertex() { p = VERTEX.xz; }\nvoid fragment() {\n\tfloat d = length(p);\n\tfloat see = mix(0.8, 1.0, smoothstep(1.5, 6.0, d));\n\tvec2 q = max(abs(p) - car, vec2(0.0));\n\tfloat under = 1.0 - smoothstep(0.0, 0.9, length(q * vec2(1.0, 0.9)));\n\tvec3 c = tint * mix(1.0, 0.94, smoothstep(5.0, 20.0, d)) * light;\n\tALBEDO = mix(c, vec3(0.01), under * 0.86);\n\tfloat near = (1.0 - smoothstep(1.6, 6.5, d)) * 0.62;\n\tALPHA = max(mix(near, see, veil), under) * (1.0 - smoothstep(21.7, 22.0, d));\n}\n")
	var f := MeshInstance3D.new()
	f.mesh = m
	f.material_override = _floor_mat
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vp.add_child(f)

## What the bodywork reflects: two long soft boxes overhead, a strip all round at the height of the glass, a dark room
## (an equirectangular picture, its light values above 1).
static func _softboxes() -> ImageTexture:
	var w := 256
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBH)
	for y in h:
		var el := PI * (0.5 - (y + 0.5) / h)
		for x in w:
			var az := TAU * (x + 0.5) / w
			var d := Vector3(cos(el) * sin(az), sin(el), -cos(el) * cos(az))
			var l := 0.075 if d.y > -0.05 else 0.16
			if d.y > 0.05:
				# the ceiling 5 m up: the boxes run along the car
				var c := d * (5.0 / d.y)
				var e := clampf((0.85 - absf(absf(c.x) - 2.1)) * 1.6, 0.0, 1.0) * clampf((7.0 - absf(c.z)) * 0.6, 0.0, 1.0)
				l += 7.5 * e
			var band := clampf((0.12 - absf(el - 0.27)) * 6.0, 0.0, 1.0)
			l += 3.4 * band
			img.set_pixel(x, y, Color(l, l, l * 1.02))
	# drawn small (a loop in GDScript), then enlarged smoothly: mirrored by the paint, its pixels showed as blocks
	img.resize(w * 4, h * 4, Image.INTERPOLATE_CUBIC)
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------------- car ---

## The car in the studio in this paint; a new one fades in once its model has loaded.
func set_car(car: Dictionary, paint: Dictionary) -> void:
	var same: bool = not entry.is_empty() and entry.id == car.id
	if same and JSON.stringify(paint) == JSON.stringify(livery):
		return
	livery = paint.duplicate()
	_paint_wall()
	if same:
		_repaint()
		return
	entry = car
	_load += 1
	var mine := _load
	_loading = true
	MobileKit.wake(2500)
	_fade_car(0.0, 0.14)
	await CarStudio.load_model_async(car, CarStudio.FULL)
	if mine != _load or not is_inside_tree():
		return
	for old: CarVisual in [_car, _copy]:
		if old != null:
			old.queue_free()
	_car = CarStudio._car(car, livery, CarStudio.FULL)
	_copy = CarStudio._car(car, livery, CarStudio.FULL)
	_loading = false
	if _car == null or _copy == null:
		shown.emit()
		return
	_pivot.add_child(_car)
	_mirror.add_child(_copy)
	_wash = null
	_repaint()
	_car.set_lights(false, true, 0.0)
	_copy.set_lights(false, true, 0.0)
	var d: Dictionary = car.get("dims", {})
	_floor_mat.set_shader_parameter("car", Vector2(float(d.get("width", 2.0)) * 0.5 - 0.25, float(d.get("length", 4.6)) * 0.5 - 0.75))
	_cur[0] = float(_cur[0]) + 0.5
	_cur[2] = float(_cur[2]) + 0.8
	MobileKit.wake(2500)
	_fade_car(1.0, 0.2)
	shown.emit()

func _fade_car(to: float, s: float) -> void:
	if _fade != null:
		_fade.kill()
	_fade = _box.create_tween()
	_fade.tween_property(_box, "modulate:a", to, s)

## Calls back once the car asked for is there: now, when it already is.
func when_shown(cb: Callable) -> void:
	if _loading:
		shown.connect(cb, CONNECT_ONE_SHOT)
	else:
		cb.call()

## New paint on the same car, a light running along it.
func set_livery(paint: Dictionary) -> void:
	livery = paint.duplicate()
	_paint_wall()
	_repaint()
	sweep()

func _repaint() -> void:
	for v: CarVisual in [_car, _copy]:
		if v != null and v.is_inside_tree():
			CarPaint.apply(v, livery)

## A light that runs along the car from the nose (a new coat of paint).
func sweep(c: Color = Color.WHITE) -> void:
	_run_wash(0.0, c, 0.6)

## The light behind the car in a colour and this strong in a dark room (a new car's rarity); as it was by default.
func glow(c: Color = Color.WHITE, strength: float = 0.0) -> void:
	_rim.light_color = c
	_glow = strength

## A lit grid that runs along the car (a part being fitted).
func scan(s: float = 1.2) -> void:
	_run_wash(1.0, MobileKit.GO, s)

func _run_wash(grid: float, c: Color, s: float) -> void:
	# (nothing is drawn without a renderer, and the headless one cannot give an overlay its parameters: an engine error
	# for each of the car's meshes in every headless test that buys an upgrade)
	if _car == null or DisplayServer.get_name() == "headless":
		return
	MobileKit.wake(int(s * 1000.0) + 400)
	if _wash == null:
		_wash = ShaderMaterial.new()
		_wash.shader = _shader("shader_type spatial;\nrender_mode unshaded, blend_add, depth_draw_never, shadows_disabled;\nuniform float at = 9.0;\nuniform float grid = 0.0;\nuniform vec3 tint : source_color = vec3(1.0);\nvarying vec3 w;\nvoid vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }\nvoid fragment() {\n\tfloat d = w.z - at;\n\tfloat edge = smoothstep(0.42, 0.0, abs(d)) * mix(0.55, 1.0, grid);\n\tvec2 q = abs(fract(vec2(w.z, w.y + w.x * 0.5) * 4.0) - 0.5);\n\tfloat lines = smoothstep(0.45, 0.49, max(q.x, q.y)) * smoothstep(0.0, 0.05, d) * smoothstep(2.4, 0.0, d);\n\tALBEDO = tint * (edge + lines * grid * 1.4);\n}\n")
	_wash.set_shader_parameter("grid", grid)
	_wash.set_shader_parameter("tint", c)
	var half := float(entry.get("dims", {}).get("length", 4.6)) * 0.5 + 0.5
	var meshes: Array = _car.find_children("*", "MeshInstance3D", true, false)
	for m: MeshInstance3D in meshes:
		m.material_overlay = _wash
	if _wash_run != null:
		_wash_run.kill()
	var t := create_tween()
	_wash_run = t
	# (its own hold on it: another car's clears _wash while the light still runs)
	var wash := _wash
	t.tween_method(func(z: float) -> void: wash.set_shader_parameter("at", z), half, -half - 2.6 * grid, s)
	t.finished.connect(func() -> void:
		for m: Variant in meshes:
			if is_instance_valid(m):
				(m as MeshInstance3D).material_overlay = null)

# ------------------------------------------------------------------- wall ---

## The wall's colours from the paint: its own hue, deep; a grey or black car takes its second colour's.
static func wall_colours(paint: Dictionary) -> Array:
	var b := Color(str(paint.get("base", "#c8102e")))
	var a := Color(str(paint.get("accent", "#f2f2f2")))
	var hsl := _hsl(b)
	var acc := _hsl(a)
	var h := hsl.x
	var s := hsl.y
	var l := 0.31
	if s < 0.18:
		if acc.y > 0.3:
			h = acc.x
			s = acc.y * 0.85
			l = 0.5 if h > 0.05 and h < 0.2 else 0.36
		else:
			h = 0.6
			s = 0.1
			l = 0.66 if hsl.z < 0.3 else 0.3
	else:
		s = minf(0.9, s * 0.95)
		l = 0.5 if h > 0.05 and h < 0.2 else (0.26 if h >= 0.2 and h < 0.5 else 0.31)
	var glow := _from_hsl(h, s, minf(0.8, l * 1.42))
	return [_from_hsl(h, s, l * (0.93 if l > 0.45 else 0.8)), glow, _from_hsl(h, minf(s, 0.35), 0.93), MobileKit.INK if glow.get_luminance() > 0.5 else Color.WHITE]

static func _hsl(c: Color) -> Vector3:
	var hi := maxf(c.r, maxf(c.g, c.b))
	var lo := minf(c.r, minf(c.g, c.b))
	var l := (hi + lo) * 0.5
	var d := hi - lo
	return Vector3(c.h, 0.0 if d < 1e-5 else d / (1.0 - absf(2.0 * l - 1.0)), l)

static func _from_hsl(h: float, s: float, l: float) -> Color:
	var val := l + s * minf(l, 1.0 - l)
	return Color.from_hsv(h, 0.0 if val <= 0.0 else 2.0 * (1.0 - l / val), val)

## Black or white: what reads on the wall of this paint (text put straight on it).
static func ink_on_wall(paint: Dictionary) -> Color:
	return wall_colours(paint)[3]

func _paint_wall() -> void:
	var c := wall_colours(livery)
	for k: Array in [["wall", c[0]], ["glow", c[1]]]:
		var from: Variant = _wall_mat.get_shader_parameter(k[0])
		if from == null:
			_wall_mat.set_shader_parameter(k[0], k[1])
		else:
			create_tween().tween_method(func(x: Color) -> void: _wall_mat.set_shader_parameter(k[0], x), from as Color, k[1] as Color, 0.35)
	_floor_to = c[2] if _ground.a == 0.0 else _ground
	_word.add_theme_color_override("font_color", Color(c[3] if _ground.a == 0.0 else Color.WHITE, 0.2))

## The word across the wall, as wide as the screen or as this share of it from the left (the rest is behind a panel).
func word(t: String, room: float = 1.0) -> void:
	if t == _word_to:
		return
	_word_to = t
	_word_room = room
	if _word_run != null:
		_word_run.kill()
	var tw := create_tween()
	_word_run = tw
	tw.tween_property(_word, "modulate:a", 0.0, 0.1 if _word.text != "" else 0.0)
	tw.tween_callback(func() -> void:
		_word.text = t
		_fit_word()
		_word.offset_transform_position = Vector2(MobileKit.r(6.0), 0))
	tw.tween_property(_word, "modulate:a", 1.0, 0.3)
	tw.parallel().tween_property(_word, "offset_transform_position", Vector2.ZERO, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _fit_word() -> void:
	if _word.text == "" or size.x <= 0.0:
		return
	var f := MobileKit.font(900, true, 125)
	var w := f.get_string_size(_word.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x
	var wide := size.x * _word_room
	var px := minf(MobileKit.r(23.0), wide * 0.98 / maxf(1.0, w) * 100.0)
	_word.add_theme_font_size_override("font_size", roundi(px))
	_word.size = Vector2(wide, px * 1.2)
	_word.position = Vector2(0, MobileKit.r(3.6) - px * 0.2)

## What is on the wall, and whether the car is in front of it.
func written() -> String:
	return _word_to

func car_shown() -> bool:
	return visible and _box.visible

## The page without its car.
func flat(t: String) -> void:
	_unphoto()
	_box.visible = false
	_swaying = false
	dim(0.0)
	word(t)

func _unphoto() -> void:
	for c: Control in [_photo, _photo_shade]:
		if c != null and is_instance_valid(c):
			c.queue_free()
	_photo = null
	_photo_shade = null
	_photo_file = ""
	if _ground.a > 0.0:
		_ground = Color(0, 0, 0, 0)
		_floor_mat.set_shader_parameter("veil", 1.0)
		_paint_wall()

## The mean colour of a photo's GROUND (a pixel in four each way: some thousands).
static func ground_of(tex: Texture2D) -> Color:
	var img := tex.get_image()
	var at := Rect2i(Vector2i(Vector2(img.get_size()) * GROUND.position), Vector2i(Vector2(img.get_size()) * GROUND.size))
	var sum := Color(0, 0, 0, 0)
	var n := 0
	for y in range(at.position.y, at.end.y, 4):
		for x in range(at.position.x, at.end.x, 4):
			sum += img.get_pixel(x, y)
			n += 1
	var c := sum / float(maxi(1, n))
	c.a = 1.0
	return c

## A photo of ui/menu behind the car in place of the wall (the results: a podium, a defeat), under the word; `shades`
## over it ([stops, direction] pairs, MobileKit.shade). The floor is then a pool round the car in the photo's ground
## colour: the car still stands on something, its shadow and a little of its reflection on the photo's ground.
func _backdrop(file: String, shades: Array) -> void:
	if _photo_file == BACKDROP + file:
		return
	var tex := MobileKit.load_menu(file)
	if tex == null:
		return
	_photo_file = BACKDROP + file
	_photo = MobileKit.Cover.new(tex, Vector2(0.5, 0.5))
	_photo_shade = Control.new()
	_photo_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(_photo_shade)
	for g: Array in shades:
		_photo_shade.add_child(MobileKit.shade(g[0], g[1]))
	# (over the wall, under the word, the dark and the car)
	add_child(_photo)
	move_child(_photo, _wall.get_index() + 1)
	add_child(_photo_shade)
	move_child(_photo_shade, _photo.get_index() + 1)
	_photo.modulate.a = 0.0
	_photo.create_tween().tween_property(_photo, "modulate:a", 1.0, 0.25)
	_ground = ground_of(tex)
	_floor_to = _ground
	_floor_mat.set_shader_parameter("veil", 0.0)
	_paint_wall()

## The room darkened (0..1), behind the car.
func dim(a: float, s: float = 0.35) -> void:
	if not is_equal_approx(_dark.modulate.a, a):
		_dark.create_tween().tween_property(_dark, "modulate:a", a, s)

## The studio's lights: 1 full, 0 out; `floor_c` another floor than the paint's.
func lights(to: float, floor_c: Color = Color(0, 0, 0, 0)) -> void:
	_light_to = to
	_floor_to = _ground if _ground.a > 0.0 else (floor_c if floor_c.a > 0.0 else wall_colours(livery)[2] as Color)
	MobileKit.wake()

# ---------------------------------------------------------------- camera ---

## The camera goes to a screen's view (VIEWS).
func look(to: String) -> void:
	view = to
	_shot = {}
	_shots = []
	_to = (VIEWS.get(to, VIEWS.home) as Array).duplicate()
	# the home's left column keeps its width on a squarer screen: the car stands to its right
	if to == "home":
		_to[4] = (_to[4] as Vector2) + Vector2(clampf((2.05 * MobileKit.screen.y / maxf(1.0, MobileKit.screen.x) - 1.0) * 0.38, 0.0, 0.06), 0.0)
	_swaying = to == "home" or to == "garage" or to == "results" or to == "reveal"
	# the turn the finger gave it unwinds the short way
	_cur[0] = float(_to[0]) + wrapf(float(_cur[0]) - float(_to[0]), -PI, PI)
	_turn = 0.0
	_tilt = 0.0
	_zoom = 1.0
	_fingers.clear()
	MobileKit.wake(1500)

## Camera moves one after the other: {from, to: a view's array, s: seconds, light: [from, to], on: Callable, out: bool
## (slowing to its end)}; `done` at the end.
func play(shots: Array, done: Callable) -> void:
	_shots = shots.duplicate()
	_shot_done = done
	_next_shot()

## Ends the moves where they are (a tap skips them); `done` is not called.
func stop() -> void:
	_shot = {}
	_shots = []

func playing() -> bool:
	return not _shot.is_empty()

func _next_shot() -> void:
	if _shots.is_empty():
		_shot = {}
		if _shot_done.is_valid():
			_shot_done.call()
		return
	_shot = (_shots.pop_front() as Dictionary).duplicate()
	_shot.t = 0.0
	if _shot.has("on"):
		(_shot.on as Callable).call()

func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	dt = minf(dt, 0.05)
	if not _box.visible:
		return
	if not _shot.is_empty():
		MobileKit.wake()
		_shot.t = float(_shot.t) + dt
		var p := minf(1.0, float(_shot.t) / float(_shot.s))
		var e := 1.0 - pow(1.0 - p, 3.0) if _shot.get("out", false) else p
		for i in 5:
			_cur[i] = lerp(_shot.from[i], _shot.to[i], e)
		if _shot.has("light"):
			_light = lerpf(_shot.light[0], _shot.light[1], e)
			_light_to = _light
		if p >= 1.0:
			_next_shot()
	else:
		var k := 1.0 - exp(-dt * GLIDE)
		if not _held:
			_turn += _spin * dt
			_spin *= exp(-dt * 4.0)
		_sway += dt
		var az := float(_to[0]) + _turn + (sin(_sway * 0.13) * 0.22 if _swaying else 0.0)
		_cur[0] = lerpf(_cur[0], az, k)
		_cur[1] = lerpf(_cur[1], float(_to[1]) + _tilt, k)
		_cur[2] = lerpf(_cur[2], float(_to[2]) * _zoom, k)
		_cur[3] = (_cur[3] as Vector3).lerp(_to[3], k)
		_cur[4] = (_cur[4] as Vector2).lerp(_to[4], k)
		_light = lerpf(_light, _light_to, 1.0 - exp(-dt * 7.0))
	_floor = _floor.lerp(_floor_to, 1.0 - exp(-dt * GLIDE))
	_floor_mat.set_shader_parameter("tint", _floor)
	# (a backdrop's ground is in the photo's own light)
	_floor_mat.set_shader_parameter("light", 1.0 if _ground.a > 0.0 else clampf(0.25 + _light * 0.75, 0.0, 1.0))
	_env.ambient_light_energy = 1.0 * _light
	_env.background_energy_multiplier = 1.0 * _light
	_key.light_energy = 1.1 * _light
	_rim.light_energy = maxf(_glow, 0.9 * minf(1.0, _light * 1.6 + 0.04))
	_place_camera()

func _place_camera() -> void:
	var el := maxf(0.015, _cur[1])
	var aspect := size.x / maxf(1.0, size.y)
	# a squarer screen stands further back
	var d := float(_cur[2]) * maxf(1.0, 2.05 / aspect)
	var t: Vector3 = _cur[3]
	var az: float = _cur[0]
	_cam.position = Vector3(t.x + sin(az) * cos(el) * d, maxf(0.12, t.y + sin(el) * d), t.z + cos(az) * cos(el) * d)
	_cam.look_at(t, Vector3.UP)
	var h := 2.0 * _cam.near * tan(deg_to_rad(FOV) * 0.5)
	var shift: Vector2 = _cur[4]
	_cam.set_frustum(h, Vector2(-shift.x * h * aspect, shift.y * h), _cam.near, _cam.far)

## The garage's zoom, within its limits.
func _zoom_by(f: float) -> void:
	_zoom = clampf(_zoom * f, ZOOM_NEAR, 1.0)
	MobileKit.wake(2500)

## Two fingers on the garage's car: apart, closer; together, back.
func _pinch(e: InputEvent) -> void:
	var touch := e as InputEventScreenTouch
	if touch != null:
		if touch.pressed:
			_fingers[touch.index] = touch.position
		else:
			_fingers.erase(touch.index)
		return
	var drag := e as InputEventScreenDrag
	if drag == null or not _fingers.has(drag.index):
		return
	if _fingers.size() == 2:
		var other := _fingers[_fingers.keys().filter(func(i: int) -> bool: return i != drag.index)[0]]
		_zoom_by(maxf(1.0, _fingers[drag.index].distance_to(other)) / maxf(1.0, drag.position.distance_to(other)))
	_fingers[drag.index] = drag.position

func _gui_input(e: InputEvent) -> void:
	if not _box.visible or not _shot.is_empty():
		return
	if view == "garage":
		_pinch(e)
		var wheel := e as InputEventMouseButton
		if wheel != null and wheel.pressed and (wheel.button_index == MOUSE_BUTTON_WHEEL_UP or wheel.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_zoom_by(ZOOM_WHEEL if wheel.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_WHEEL)
			accept_event()
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_held = (e as InputEventMouseButton).pressed
		if _held:
			_spin = 0.0
	var m := e as InputEventMouseMotion
	# (the first finger is a mouse too: it does not turn the car while two of them zoom)
	if m != null and (m.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and _fingers.size() < 2:
		MobileKit.wake(2500)
		var by := -m.relative.x / maxf(1.0, size.x) * DRAG_TURN
		_turn += by
		_spin = clampf(by / maxf(0.008, get_process_delta_time()), -4.0, 4.0)
		_tilt = clampf(_tilt + m.relative.y / maxf(1.0, size.y) * 0.6, -0.06, 0.12)
		accept_event()
