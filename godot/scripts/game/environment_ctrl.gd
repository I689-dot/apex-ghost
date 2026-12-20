class_name GameEnvironment
extends Node3D
## Sky, sun/moon light, fog, clouds, stars and rain, driven by the deterministic weather state (port of the
## Environment class of game/environment.ts). The sky (shaders/sky.gdshader) and every colour derived from it
## (sunlight, sky ambient, fog) come from one atmosphere model, so the light on the track always matches the sky.

const NIGHT_C := Color(0.012, 0.016, 0.03)
const OVERCAST_C := Color(0.62, 0.66, 0.7)
const LUT_SIZE := Vector2i(128, 64)
## The sun's height the camera's white balance is set for (radians): a European summer noon.
const NOON_SUN := deg_to_rad(55.0)
## Where the sun's shadow cascades end, as shares of its reach: four cascades (a 4096 map and up), and the one split of
## two. Short first cascades: the car's shadow sharp (Ultra's reach 600 m: 24, 72, 210 m; High's 360 m: 22 m).
const SHADOW_SPLITS_4 := Vector3(0.04, 0.12, 0.35)
const SHADOW_SPLIT_2 := 0.06
## The sun's shadows' reach on a phone (m): the car and the cars round it, the near scenery; and its first cascade's
## length (m): the car's own shadow, as long as Medium and Low had it (0.06 of 180 m) before the reach was capped.
const PHONE_SHADOW_REACH_M := 120.0
const PHONE_FIRST_CASCADE_M := 11.0

## Tests and look comparisons: the sun's {elevation, azimuth} (radians) instead of the clock's (empty: off).
static var sun_override := {}
## The world's light (WorldColours.LIGHT, the same on every circuit): multipliers on haze, fog, sun, ambient, exposure,
## the sky's brightness (sky), the tonemapper and its white, cloud cover, the camera's white balance (balance), the grade.
## Empty: none of it.
var look := {}
var plan: Dictionary
var quality: Dictionary
var world_env := WorldEnvironment.new()
var env := Environment.new()
var sky_mat := ShaderMaterial.new()
var _noise3d: NoiseTexture3D = null
## High draws reflections on the road only while it is wet enough to show them (this much water, 0..1).
const MIRROR_FROM := 0.25
var _wet_mirror := false
var _wet := 0.0
var sun := DirectionalLight3D.new()
var lut_viewport := SubViewport.new()
var lut_mat := ShaderMaterial.new()
var _rain: MeshInstance3D
var _rain_mat := ShaderMaterial.new()
## < 1 thins the fog (the aerial shots of the pre-race cinematic would be a white-out in fog).
var fog_scale := 1.0
## The camera-centred rain streaks look like blobs from an aerial camera: hidden during the flyover.
var hide_rain := false
## 0 day .. 1 full night.
var night := 0.0
var sun_elevation := 0.0
var sun_dir := Vector3(0, 1, 0)
## How strong the sun's flare is now (0..1): LensFlare.
var flare_strength := 0.0
var _sky_acc := 100.0
var _time := 0.0
var _last_sun := Vector3(0, -2, 0)
var _last_haze := -1.0
var _col_sun := Vector3(0, -2, 0)
var _col_haze := -1.0
var _sun_t := Color.WHITE
## The colour of a noon sun through the same air (its brightest channel 1): what the camera takes for white.
var _noon := Color.WHITE
var _zenith := Color.BLACK
var _horizon_sun := Color.BLACK
var _horizon_away := Color.BLACK

func _init(weather_plan: Dictionary, q: Dictionary) -> void:
	plan = weather_plan
	quality = q
	name = "environment"
	# sky: the LUT viewport renders the atmosphere only when the sun or haze moves
	lut_viewport.size = LUT_SIZE
	lut_viewport.use_hdr_2d = true
	lut_viewport.transparent_bg = false
	lut_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	lut_mat.shader = load("res://shaders/sky_lut.gdshader")
	var rect := ColorRect.new()
	rect.size = Vector2(LUT_SIZE)
	rect.material = lut_mat
	lut_viewport.add_child(rect)
	add_child(lut_viewport)
	_apply_sky(q)
	_apply_post(q)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	# the radiance map (ambient light and reflections) is redone every frame, from a cheap cubemap-pass of the sky shader
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.35
	world_env.environment = env
	add_child(world_env)
	# the sun
	sun.shadow_bias = 0.02
	sun.shadow_normal_bias = 1.0
	sun.light_angular_distance = 0.5
	add_child(sun)
	_build_rain()
	_apply_shadows(q)
	_apply_post(q)

func _build_rain() -> void:
	var drops: int = int(quality.rainParticles)
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for i in drops:
		var p := Vector3(rng.randf() * 50.0 - 25.0, rng.randf() * 30.0, rng.randf() * 50.0 - 25.0)
		for k in 2:
			verts.append(p)
			cols.append(Color(float(k), 0, 0, 1))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	mesh.custom_aabb = AABB(Vector3(-100000, -100000, -100000), Vector3(200000, 200000, 200000))
	_rain_mat.shader = load("res://shaders/rain.gdshader")
	_rain = MeshInstance3D.new()
	_rain.mesh = mesh
	_rain.material_override = _rain_mat
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.visible = false
	add_child(_rain)

## Sunlight colour, zenith and horizon colours from the atmosphere model (cheap enough per change, not per frame).
func _refresh_colours(haze: float) -> void:
	var s := sun_dir
	if s.distance_squared_to(_col_sun) < 1e-6 and absf(haze - _col_haze) < 0.01:
		return
	_col_sun = s
	_col_haze = haze
	_sun_t = Atmosphere.sun_transmittance(s, haze)
	_noon = Atmosphere.sun_transmittance(Vector3(0.0, sin(NOON_SUN), cos(NOON_SUN)), haze)
	var noon_max := maxf(_noon.r, 1e-4)
	_noon = Color(_noon.r / noon_max, _noon.g / noon_max, _noon.b / noon_max)
	_zenith = Atmosphere.sky_radiance(Vector3(0, 1, 0), s, haze)
	var az := atan2(s.z, s.x) if Vector2(s.x, s.z).length() > 1e-4 else 0.0
	_horizon_sun = Atmosphere.sky_radiance(Vector3(cos(az), 0.035, sin(az)).normalized(), s, haze)
	_horizon_away = Atmosphere.sky_radiance(Vector3(-cos(az), 0.035, -sin(az)).normalized(), s, haze)

static func _smoothstep(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## Update for the given weather state (a Weather.weather_at result). Cheap; called every frame.
func update(dt: float, w: Dictionary, camera: Camera3D, focus: Vector3, car_vel: Vector3) -> void:
	_time += dt
	var se := Weather.sun_position(plan.dayOfYear, w.hour) if sun_override.is_empty() else sun_override
	var elevation: float = se.elevation
	var azimuth: float = se.azimuth
	sun_elevation = elevation
	# world: +Z north-ish; azimuth measured from north towards east (+X)
	var sun_v := Vector3(sin(azimuth) * cos(elevation), sin(elevation), -cos(azimuth) * cos(elevation))
	sun_dir = sun_v
	var day := _smoothstep(-0.1, 0.12, elevation)
	night = 1.0 - _smoothstep(-0.2, 0.02, elevation)
	var overcast: float = w.clouds
	# the sun's glare and flare (LensFlare): full on a clear day, gone under cloud, in fog and rain, at night
	flare_strength = day * pow(clampf(1.0 - overcast, 0.0, 1.0), 1.5) * clampf(1.0 - float(w.fog) * 2.5, 0.0, 1.0) * clampf(1.0 - float(w.rain) * 1.5, 0.0, 1.0)
	# crisp blue on clear days, milky in haze and fog
	var haze: float = 0.55 * float(look.get("haze", 1.0)) + overcast * 0.9 + w.fog * 4.0
	_update_lut(sun_v, haze)
	_refresh_colours(haze)

	# sun or moon light
	var direct: float = (1.0 - overcast * 0.8) * (1.0 - w.fog * 0.6)
	var st := _sun_t
	var light_dir: Vector3
	if elevation > -0.02:
		light_dir = -sun_v
		# hue from the atmosphere (white-yellow at noon, orange near the horizon); brightness falls with the air mass
		# ... seen through a camera balanced for daylight: the air takes the blue out of a noon sun too, and with that left
		# in, every surface was tinted (2026-12-20, Spa at midday: neutral asphalt came out 136 / 130 / 115)
		var b: float = look.get("balance", 0.0)
		var c := Color(st.r / lerpf(1.0, _noon.r, b), st.g / lerpf(1.0, _noon.g, b), st.b / lerpf(1.0, _noon.b, b))
		var c_max := maxf(maxf(c.r, c.g), maxf(c.b, 1e-4))
		c = Color(c.r / c_max, c.g / c_max, c.b / c_max).lerp(Color.WHITE, overcast * 0.6)
		sun.light_color = c
		var air_mass := clampf(sqrt((0.2126 * st.r + 0.7152 * st.g + 0.0722 * st.b) / 0.86), 0.35, 1.05)
		# three's physical lights: irradiance 3.6 -> radiance albedo * 3.6 / pi; Godot's energy 1 is albedo * 1
		sun.light_energy = (3.6 * day * direct * air_mass + 0.0001) / PI * float(look.get("sun", 1.0))
	else:
		# moonlight from the opposite side of the sky
		var m := Vector3(-sun_v.x, maxf(0.35, -sun_v.y), -sun_v.z).normalized()
		light_dir = -m
		sun.light_color = Color(0.55, 0.65, 1.0)
		sun.light_energy = 0.45 * (1.0 - overcast * 0.6) / PI * 1.6 # bright moonlight so the track stays readable
	# snap the shadow origin to texels to avoid shimmering
	sun.global_transform = Transform3D(Basis.looking_at(light_dir, Vector3.UP), focus)

	# ambient comes from the sky itself (Environment.ambient_light_source = SKY); its strength follows the day
	# a clear day: the sun several times the sky's fill (deep, blue-ish shadows); under cloud the light is the sky's
	env.ambient_light_energy = (0.34 + 1.0 * day * (0.64 + overcast * 0.66)) * 0.62 * float(look.get("ambient", 1.0))
	# the sky's light is blue, but what fills a shadow is also the light the ground and the stands bounce back
	# (warm grey): part of the ambient is that neutral colour, so shadows are cool, not cyan
	env.ambient_light_sky_contribution = lerpf(0.7, 0.25, night)
	# at night the sky is nearly black, so the fill was nearly nothing: shadows, trees and barriers went pitch black (the
	# user, 2026-11-18). A cool moonlit fill of its own instead, at least so strong
	env.ambient_light_color = (Color(0.77, 0.75, 0.745) * (0.35 + 0.65 * day)).lerp(Color(0.32, 0.40, 0.62), night)
	env.ambient_light_energy = maxf(env.ambient_light_energy, 0.42 * night * float(look.get("ambient", 1.0)))

	# fog: the horizon colours of the sky in the same direction (towards / away from the sun), grey under cloud
	var heavy_fog := _smoothstep(0.0, 1.0, 1.0 - w.visibility / 900.0)
	var grey := Color(OVERCAST_C.r, OVERCAST_C.g, OVERCAST_C.b) * (0.25 + 1.25 * day)
	grey.a = 1.0
	var grey_mix := minf(1.0, overcast * 0.85 + w.fog * 0.8)
	var fog_away := _horizon_away.lerp(grey, grey_mix).lerp(NIGHT_C, night * 0.9)
	var fog_sun := _horizon_sun.lerp(grey, grey_mix).lerp(NIGHT_C, night * 0.9)
	env.fog_light_color = fog_away
	env.fog_sun_scatter = clampf((fog_sun.get_luminance() - fog_away.get_luminance()) / maxf(0.05, fog_away.get_luminance() + 0.5), 0.0, 1.0)
	# FogExp2 (density 1.95 / visibility) is nearly gone at the visibility distance: an exponential fog with the same reach
	env.fog_density = 3.8 / maxf(120.0, float(w.visibility)) * fog_scale * 0.5 * float(look.get("fog", 1.0))
	env.fog_height_density = 0.0

	# sky: clouds lit by the sun's transmitted colour and the sky's ambient
	var sun_illum := _smoothstep(-0.04, 0.06, elevation)
	var disc: Color = Color(st.r, st.g, st.b) * (60.0 * sun_illum * (1.0 - overcast * 0.95) * (1.0 - w.fog))
	var cloud_sun := Color(st.r, st.g, st.b) * (2.6 * sun_illum * (1.0 - overcast * 0.55))
	var cloud_amb := (_zenith * 0.9 + _horizon_away * 0.55).lerp(grey * 0.95, overcast * 0.7) + Color(0.006, 0.008, 0.014) * night
	RenderingServer.global_shader_parameter_set("sky_time", _time + (int(plan.seed) % 1000) * 7.0)
	_sky_acc += dt
	var push_sky := _sky_acc > 1.5
	if push_sky:
		_sky_acc = 0.0
	if push_sky:
		sky_mat.set_shader_parameter("uSun", sun_v)
	if push_sky:
		sky_mat.set_shader_parameter("uSunDisc", Vector3(disc.r, disc.g, disc.b))
	if push_sky:
		sky_mat.set_shader_parameter("uCloudSun", Vector3(cloud_sun.r, cloud_sun.g, cloud_sun.b))
	if push_sky:
		sky_mat.set_shader_parameter("uCloudAmb", Vector3(cloud_amb.r, cloud_amb.g, cloud_amb.b))
	if push_sky:
		sky_mat.set_shader_parameter("uCover", minf(0.97, float(look.get("cover", 0.12)) + overcast * 0.85 + w.fog * 0.2))
	if push_sky:
		sky_mat.set_shader_parameter("uCirrus", (1.0 - overcast) * 0.8 * float(look.get("cirrus", 1.0)))
	if push_sky:
		sky_mat.set_shader_parameter("uFogMix", heavy_fog)
	if push_sky:
		sky_mat.set_shader_parameter("uFogColor", Vector3(fog_away.r, fog_away.g, fog_away.b))
	if push_sky:
		sky_mat.set_shader_parameter("uNight", night)

	_wet = w.wetness
	if _wet_mirror and env.ssr_enabled != (_wet > MIRROR_FROM):
		env.ssr_enabled = _wet > MIRROR_FROM
	# rain
	_rain.visible = w.rain > 0.01 and not hide_rain
	_rain_mat.set_shader_parameter("uTime", _time)
	_rain_mat.set_shader_parameter("uCam", camera.global_position)
	_rain_mat.set_shader_parameter("uVel", car_vel)
	_rain_mat.set_shader_parameter("uIntensity", w.rain)
	var rc := Color(0.7, 0.74, 0.8) * (0.15 + 0.85 * day)
	_rain_mat.set_shader_parameter("uColor", Vector3(rc.r, rc.g, rc.b))

	env.tonemap_exposure = (1.0 + night * 1.1 + overcast * 0.12) * float(Settings.data.brightness) * float(look.get("exposure", 1.0))
	env.background_energy_multiplier = float(look.get("sky", 1.0))

## Applies a circuit's look (see `look`): the tonemapper and its white now, the rest every frame in update().
func set_look(l: Dictionary) -> void:
	look = l
	match String(l.get("tonemap", "")):
		"agx":
			env.tonemap_mode = Environment.TONE_MAPPER_AGX
		"filmic":
			env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		"aces":
			env.tonemap_mode = Environment.TONE_MAPPER_ACES
	if l.has("white"):
		env.tonemap_white = float(l.white)
	# (AgX has its own white and a contrast, Godot 4.5 up: "white" above is the other tonemappers'; AgX's default white
	# 16.29 and contrast 1.25 are what the looks were fitted with)
	if l.has("agx_contrast"):
		env.tonemap_agx_contrast = float(l.agx_contrast)
	if l.has("agx_white"):
		env.tonemap_agx_white = float(l.agx_white)
	_apply_post(quality)

func _update_lut(sun_v: Vector3, haze: float, force: bool = false) -> void:
	if not force and absf(sun_v.y - _last_sun.y) < 0.0015 and absf(haze - _last_haze) < 0.02:
		return
	_last_sun = sun_v
	_last_haze = haze
	lut_mat.set_shader_parameter("uSun", sun_v)
	lut_mat.set_shader_parameter("uHaze", haze)
	lut_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

## The eye's adaptation (Display › Eye adaptation): the exposure follows what the camera sees, slowly, as an eye or a TV
## camera does (out of the forest into the sun, into the dark under the trees, the pit building's shade, the night).
## Kept within a narrow range round the exposure the game sets (time of day, the circuit's look), so the picture is
## never pumped: from 0.6x in bright sun to 1.4x in the dark (2.2x before 2026-11-19: in Zandvoort's open views, dark
## lawn and dunes, it lifted the road from 115 to 200 / 255 on some stretches, a washed-out grey; the night has its own
## exposure, tonemap_exposure). Scale 0.3 (0.4 before): on average it brightened every circuit's fitted exposure by
## about a third (the road's median at midday 145-170 / 255 against 114-123 without it).
var camera_attrs := CameraAttributesPractical.new()

func _apply_eye() -> void:
	var on: bool = bool(Settings.data.display.get("eyeAdaptation", true)) and not OS.has_feature("mobile")
	camera_attrs.auto_exposure_enabled = on
	camera_attrs.auto_exposure_speed = 0.55
	camera_attrs.auto_exposure_scale = 0.3
	camera_attrs.auto_exposure_min_sensitivity = 120.0
	camera_attrs.auto_exposure_max_sensitivity = 200.0
	world_env.camera_attributes = camera_attrs

func _apply_post(q: Dictionary) -> void:
	_apply_eye()
	# bloom (only the sun, headlights and floodlights pass the threshold) and the filmic grade of High / Ultra
	# not on the Compatibility renderer (phones): with glow on, its multiply-blended passes (road wear, ground detail)
	# blacken what they cover (measured 2026-11-23, Nürburgring GP, Medium plus bloom: the road 29 / 255 against 135)
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	env.glow_enabled = bool(q.bloom) and not compat
	env.glow_hdr_threshold = 4.0
	env.glow_intensity = 0.32
	env.glow_bloom = 0.0
	# the player's contrast and saturation (Display page) over the grade, also without it
	var d: Dictionary = Settings.data.display
	var user_grade := not is_equal_approx(float(d.contrast), 1.0) or not is_equal_approx(float(d.saturation), 1.0)
	var lk := not look.is_empty() and (look.has("contrast") or look.has("saturation"))
	# always on the Compatibility renderer (phones), neutral without the grade: without a post pass it tonemaps every
	# material's output in its shader, a multiply pass's too, so the road wear (neutral but for the rubber) darkened the
	# road on Low / Medium and not on High (measured 2026-11-23, Nürburgring GP: 133 / 255 on Medium, 168 without the
	# pass, 164 on High with or without it)
	env.adjustment_enabled = bool(q.grade) or user_grade or lk or compat
	env.adjustment_contrast = (float(look.get("contrast", 1.06)) if bool(q.grade) or lk else 1.0) * float(d.contrast)
	env.adjustment_saturation = float(look.get("saturation", 1.0)) * float(d.saturation)
	# ambient occlusion (the "ao" setting; it was carried in the presets but never switched on): soft shade where
	# surfaces meet, under the cars and in the barriers' and kerbs' corners. Forward+ only (a phone's renderer has none)
	env.ssao_enabled = bool(q.get("ao", false))
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.15
	env.ssao_ao_channel_affect = 0.4
	var aoq := {"Low": RenderingServer.ENV_SSAO_QUALITY_LOW, "Medium": RenderingServer.ENV_SSAO_QUALITY_MEDIUM, "High": RenderingServer.ENV_SSAO_QUALITY_HIGH}
	RenderingServer.environment_set_ssao_quality(aoq.get(String(q.get("aoQuality", "Medium")), RenderingServer.ENV_SSAO_QUALITY_MEDIUM), not bool(q.get("aoFullRes", false)), 0.5, 2, 50.0, 300.0)
	# screen-space reflections: always on Ultra, on High while the road is wet (_wet_mirror), at half size there
	_wet_mirror = not bool(q.get("ssr", false)) and bool(q.grade) and not compat
	env.ssr_enabled = bool(q.get("ssr", false)) or (_wet_mirror and _wet > MIRROR_FROM)
	RenderingServer.environment_set_ssr_half_size(_wet_mirror)
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3

## The sky's shader for the quality: ray-marched cumulus (sky_volumetric.gdshader) on the PC from the preset's highest
## cloud detail (High, Ultra), the flat cloud layer (sky.gdshader) otherwise and on phones (the Compatibility renderer:
## no half-resolution sky pass, and a phone's GPU). The other parameters are the same names in both.
func _apply_sky(q: Dictionary) -> void:
	var volumetric := int(q.cloudDetail) >= 2 and RenderingServer.get_current_rendering_method() == "forward_plus"
	var path := "res://shaders/sky_volumetric.gdshader" if volumetric else "res://shaders/sky.gdshader"
	if sky_mat.shader == null or sky_mat.shader.resource_path != path:
		sky_mat.shader = load(path)
		sky_mat.set_shader_parameter("tLut", lut_viewport.get_texture())
		sky_mat.set_shader_parameter("tNoise", load("res://assets_static/sky/cloud_noise.png"))
	if volumetric:
		if _noise3d == null:
			_noise3d = _cloud_noise_3d()
		sky_mat.set_shader_parameter("tNoise3D", _noise3d)
		# Ultra: more samples along the ray (finer billows, fewer gaps)
		sky_mat.set_shader_parameter("STEPS", 56 if int(q.shadowMapSize) >= 8192 else 40)
		sky_mat.set_shader_parameter("temporal", 1.0 if String(q.get("antialias", "")) == "taa" else 0.0)
	sky_mat.set_shader_parameter("CLOUD_DETAIL", int(q.cloudDetail))

## The volumetric clouds' billows: inverted cellular noise (round lumps) in fractal octaves, tiling, 64 texels a side.
## Made once (NoiseTexture3D builds it in a thread; until then the clouds are smooth).
func _cloud_noise_3d() -> NoiseTexture3D:
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_CELLULAR
	fn.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = 3
	fn.frequency = 0.06
	fn.seed = 11
	var t := NoiseTexture3D.new()
	t.width = 64
	t.height = 64
	t.depth = 64
	t.seamless = true
	t.invert = true
	t.normalize = true
	t.noise = fn
	return t

## The sun's shadow from the quality: on or off, its reach, its map and cascades, its edge filter.
func _apply_shadows(q: Dictionary) -> void:
	sun.shadow_enabled = sun_shadows(q)
	sun.directional_shadow_max_distance = maxf(60.0, float(q.shadowRange) * 3.0)
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	# phones: the shadows' reach capped (every caster in it is drawn again in each cascade; on the Pixel 10a the
	# renderer's CPU, not its GPU, held the race at 26 fps on High: 2,600 draw calls a frame, 2026-12-02)
	if compat:
		sun.directional_shadow_max_distance = minf(sun.directional_shadow_max_distance, PHONE_SHADOW_REACH_M)
	var atlas := clampi(int(q.shadowMapSize), 1024, 8192)
	# phones: at least 2048 (Low's 1024 drew the car's shadow in steps several centimetres wide on the Pixel 10a; the
	# shorter first cascade alone did not change it there)
	if compat:
		atlas = maxi(atlas, 2048)
	RenderingServer.directional_shadow_atlas_set_size(atlas, true)
	# the cascades: two are enough on a phone. The first, where the car and its own shadow are, is kept short so its
	# texels are small: at Godot's default split (a tenth of the reach) the car's shadow came out in stair-steps on High
	# and on phones (the user, 2026-11-23: "look rectangular with many corners instead of smooth")
	# (four only off the phones: two halve the shadow pass's draw calls there, where they are the frame's cost)
	if int(q.shadowMapSize) >= 4096 and not compat:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_split_1 = SHADOW_SPLITS_4.x
		sun.directional_shadow_split_2 = SHADOW_SPLITS_4.y
		sun.directional_shadow_split_3 = SHADOW_SPLITS_4.z
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_split_1 = SHADOW_SPLIT_2 if not compat else PHONE_FIRST_CASCADE_M / sun.directional_shadow_max_distance
	# no seam where one cascade hands over to the next. Not on the Compatibility renderer: on the Pixel 10a the car's own
	# shadow vanished with it (the first cascade's shadows gone, the far ones kept)
	sun.directional_shadow_blend_splits = not compat
	# the edges: the preset's soft shadows (High, Ultra) filter with the most samples (Spa at 1080p, High: 153 -> 128 fps
	# with the short cascade, 148 with the medium filter, which left a visible grain); the others a light filter, not hard
	# texels. The Compatibility renderer (phones) takes the light filter too: with the 1024 map of 2026-11-23 it smeared
	# the car's shadow away on the Pixel 10a and the lightest one was kept, but that drew every diagonal edge in
	# stair-steps (the user, 2026-12-05: "instead of a diagonal line you see stair-stepped lines"); at 2048-4096 with the
	# 11 m first cascade the light filter keeps the car's shadow and smooths the steps (the cockpit's pillar on the dash)
	var filter := RenderingServer.SHADOW_QUALITY_SOFT_HIGH if bool(q.softShadows) else RenderingServer.SHADOW_QUALITY_SOFT_LOW
	if compat:
		filter = RenderingServer.SHADOW_QUALITY_SOFT_LOW
	RenderingServer.directional_soft_shadow_filter_set_quality(filter)

## Whether the sun casts shadows. Always on the Compatibility renderer (phones): there a sun without shadows lights the
## scene about a fifth less than one with them (measured 2026-11-23, Nürburgring GP on Low: the road 125 / 255 against
## 165 with the sun's shadow on, a building 121 against 148; Forward+ shows no such step), so Low would be darker than
## Medium. Low keeps its small shadow map and short range there.
static func sun_shadows(q: Dictionary) -> bool:
	return bool(q.shadows) or RenderingServer.get_current_rendering_method() == "gl_compatibility"

func set_quality(q: Dictionary) -> void:
	quality = q
	_apply_shadows(q)
	_apply_sky(q)
	_apply_post(q)
