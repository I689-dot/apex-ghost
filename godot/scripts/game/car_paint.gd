class_name CarPaint
extends RefCounted
## The cars' paint and their brand-free look (the user, 2026-11-16: no brands anywhere, cars customisable):
## - the livery material becomes shaders/car_paint.gdshader in the driver's colours, design, finish and race number;
## - decals, banners, stickers, logos and number plates are not drawn;
## - rims and calipers take the driver's colours, without their textures (and their makers' marks);
## - tyres are plain rubber (no sidewall lettering).
## A livery: {base, accent, finish, design, aero, number, showNumber, numberColor, rims, calipers} (Settings' "livery";
## "rims" is no longer drawn: the cars keep their own wheels, 2026-11-25).

const SHADER := preload("res://shaders/car_paint.gdshader")
const DESIGNS := ["plain", "stripes", "twotone", "fade", "side", "hoop", "center", "chevron", "pinstripe", "split"]
## The wing, splitter, sills and diffuser: bare carbon, the body's colour, or the second colour.
const AERO := ["carbon", "body", "accent"]
## A paint as its layers (2026-11-21: "looks like plastic"): the base coat (the pigment: a broad, soft sheen, roughness
## 0.4-0.5, its own metallic share and flop) under a mirror-sharp clear coat. Plastic is one glossy layer all through;
## paint is a matte-ish colour seen through a glass-smooth lacquer, which is what carries the sharp reflections.
const FINISHES := {
	"gloss": {"metallic": 0.0, "roughness": 0.3, "clearcoat": 1.0, "pearl": 0.0, "flakes": 0.0, "flop": 0.0},
	"metallic": {"metallic": 0.7, "roughness": 0.3, "clearcoat": 1.0, "pearl": 0.0, "flakes": 1.0, "flop": 0.75},
	"matte": {"metallic": 0.0, "roughness": 0.62, "clearcoat": 0.0, "pearl": 0.0, "flakes": 0.0, "flop": 0.0},
	"pearl": {"metallic": 0.35, "roughness": 0.3, "clearcoat": 1.0, "pearl": 0.6, "flakes": 0.6, "flop": 0.4},
}
## The colours bots and other drivers get (by their id): racing colours that read well against the circuits.
const PALETTE := ["#c8102e", "#0a3d91", "#f2f2f2", "#111214", "#ffb000", "#00843d", "#ff5f00", "#5b2c83", "#00a3e0", "#9a9fa5", "#7a0019", "#e4002b", "#1d428a", "#ffd60a", "#2e7d32", "#ff6fae"]

## The paint material(s) of each model (by model id) when the name does not say it.
const PAINT_MATS := {
	"ferrari_296_gt3_verstappen": ["mat_220"],
	"bmw_m4_gt3_vecarz": ["BODY"],
	"vantage_gt3_evo_heart_of_racing": ["Body"],
}
const TYRE_MATS := {"ferrari_296_gt3_verstappen": ["mat_75"]}
## Label sheets and straps that are mostly lettering (seat belts, safety nets, display and switch labels full of
## suppliers' names): drawn in one plain dark colour. By name, and per model for anonymous materials.
const PLAIN_MATS := {
	"ferrari_296_gt3_verstappen": ["mat_46", "mat_215", "mat_216", "mat_217", "mat_47"],
	"bmw_m4_gt3_evo_2026": ["FUEL_LCD"],
}
static var _plain_re := RegEx.create_from_string("(?i)belt|schroth|^INT_NET$|lumi|_SAS$|^INT_SAS|INT_DETAILS_TEXT|INT_Details_2|LED_STEER|^Material_25$")

## Materials with brands or the model's own race number, not drawn (anonymous ones the name rules cannot see).
const HIDE_MATS := {"ferrari_296_gt3_verstappen": ["mat_73"]}
const RIM_MATS := {"ferrari_296_gt3_verstappen": ["mat_235", "mat_36"]}

static var _paint_re := RegEx.create_from_string("(?i)carpaint|livery")
static var _hide_re := RegEx.create_from_string("(?i)decal|banner|sticker|logo|number_?plate|badge|emblem")
static var _tyre_re := RegEx.create_from_string("(?i)tyre|tire|rubber|pneu")
static var _disc_re := RegEx.create_from_string("(?i)disc|disk|rotor")
static var _hidden: ShaderMaterial
static var _cull_off_shader: Shader

## The default livery for a driver who has not chosen one (bots, other players): from their id, so it stays the same.
static func livery_for(id: String, number: int = -1) -> Dictionary:
	var h := hash(id)
	var base: String = PALETTE[absi(h) % PALETTE.size()]
	var accent: String = PALETTE[absi(h / 17) % PALETTE.size()]
	if accent == base:
		accent = "#f2f2f2" if base != "#f2f2f2" else "#111214"
	return {
		"base": base, "accent": accent, "finish": ["metallic", "metallic", "pearl", "gloss"][absi(h / 7) % 4],
		"design": DESIGNS[absi(h / 3) % DESIGNS.size()], "number": number if number >= 0 else 2 + absi(h / 11) % 97,
		"aero": AERO[absi(h / 19) % 2], "showNumber": true, "numberColor": "#111214" if Color(base).get_luminance() > 0.6 else "#ffffff",
		"rims": ["#1c1c1e", "#9a9fa5", "#c9a227", "#f2f2f2"][absi(h / 5) % 4], "calipers": ["#ffd60a", "#c8102e", "#1c1c1e"][absi(h / 13) % 3],
	}

## Paints a car (all its levels and its cockpit model). Call again with a new livery to repaint it.
static func apply(visual: CarVisual, livery: Dictionary) -> void:
	var mid := CarVisual.model_id(visual.entry)
	# a class car names its materials' roles in its entry (tools/godot/class-cars.json "materials"), beside the tables
	var roles: Dictionary = visual.entry.get("materials", {}) if visual.entry.get("materials") is Dictionary else {}
	var paint_names: Array = (PAINT_MATS.get(mid, []) as Array) + (roles.get("paint", []) as Array)
	var hide_names: Array = (HIDE_MATS.get(mid, []) as Array) + (roles.get("hide", []) as Array)
	var rim_names: Array = (RIM_MATS.get(mid, []) as Array) + (roles.get("rim", []) as Array)
	var plain_names: Array = (PLAIN_MATS.get(mid, []) as Array) + (roles.get("plain", []) as Array)
	var tyre_names: Array = (TYRE_MATS.get(mid, []) as Array) + (roles.get("tyre", []) as Array)
	# drawn as modelled, whatever their names say (a switch panel's labels in a "decals" sheet, its makers' marks painted
	# out of the texture by tools/godot/debrand.json; a roll cage in a "carpaint" material)
	var keep_names: Array = roles.get("keep", [])
	var number_tex := _number_texture(visual, livery)
	var aabb := _body_box(visual)
	var fin: Dictionary = FINISHES.get(livery.get("finish", "gloss"), FINISHES.gloss)
	for n: Node in CarVisual._walk(visual):
		if not (n is MeshInstance3D) or (n as MeshInstance3D).mesh == null:
			continue
		var mi := n as MeshInstance3D
		var node_name := String(mi.name) + "|" + String(mi.get_parent().name if mi.get_parent() else "")
		var in_caliper := node_name.contains("caliper")
		var in_spin := node_name.contains("spin")
		var tyres := _tyre_surfaces(mi) if in_spin else []
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			var nm: String = m.get_meta("paint_src_name", m.resource_name) if m != null else ""
			if m is ShaderMaterial and m.has_meta("car_paint"):
				# already painted: new colours
				_set_paint(m as ShaderMaterial, livery, fin, number_tex, visual, mi, aabb)
				continue
			if not (m is StandardMaterial3D):
				continue
			var sm := m as StandardMaterial3D
			# coloured below (rims, calipers, tyres, plain parts): this surface's own copy. The wheels' meshes use the
			# body's materials too (Chassis, Interior, FLOOR, EXT_Mechanics: the car's copies are shared by its meshes),
			# so a rim or caliper colour painted the chassis, the floor and the interior (the user, 2026-11-24;
			# tests/paint_wheels_test.gd: every car leaked)
			var own := func() -> StandardMaterial3D:
				if sm.has_meta("paint_own") and mi.get_surface_override_material(s) == sm:
					return sm
				var c := sm.duplicate() as StandardMaterial3D
				c.set_meta("paint_src_name", nm)
				c.set_meta("paint_own", true)
				mi.set_surface_override_material(s, c)
				return c
			# (not on a wheel: the Trofeo's label on a damper turned with it, white, further out than the tyre)
			if keep_names.has(nm) and not in_spin:
				continue
			if _hide_re.search(nm) != null or hide_names.has(nm):
				mi.set_surface_override_material(s, _hidden_mat())
			elif not in_spin and not in_caliper and rim_names.has(nm):
				# a wheel material on the body: the tyres' sidewalls, textured with real tyre makers' names (the 296's
				# mat_235: they showed in the intro and on the bots, found 2026-11-24). Plain rubber; hidden, the tyres
				# were hollow
				_flat(own.call(), Color(0.045, 0.045, 0.05), 0.0, 0.88)
			elif paint_names.has(nm) or (_paint_re.search(nm) != null and not nm.begins_with("LIGHT_")):
				var pm := ShaderMaterial.new()
				if sm.cull_mode == BaseMaterial3D.CULL_DISABLED:
					pm.shader = _cull_off()
				else:
					pm.shader = SHADER
				pm.set_meta("car_paint", true)
				pm.set_meta("paint_src_name", nm)
				if sm.normal_enabled and sm.normal_texture != null:
					pm.set_shader_parameter("normal_tex", sm.normal_texture)
					pm.set_shader_parameter("has_normal", true)
					pm.set_shader_parameter("normal_depth", sm.normal_scale)
				_set_paint(pm, livery, fin, number_tex, visual, mi, aabb)
				mi.set_surface_override_material(s, pm)
			elif _plain_re.search(nm) != null or plain_names.has(nm):
				_flat(own.call(), Color(0.11, 0.11, 0.12), 0.0, 0.8)
			elif tyres.has(s):
				# the wheel's outermost surface is its tyre, whatever its material is called (the Wrenfeld's took the
				# rims' colour: orange tyres)
				_flat(own.call(), Color(0.045, 0.045, 0.05), 0.0, 0.88)
			elif in_caliper:
				_flat(own.call(), Color(livery.get("calipers", "#ffd60a")), 0.45, 0.35)
			elif _tyre_re.search(nm) != null or tyre_names.has(nm):
				_flat(own.call(), Color(0.045, 0.045, 0.05), 0.0, 0.88)
			# the rims keep the car's own wheels, textures and all (the user, 2026-11-25: "delete those ugly wheels fully
			# flat with no design, leave the default ones": a rim colour painted them one flat colour)
	visual.apply_dents()

## A wheel's tyre surfaces: those reaching (within TYRE_REACH) the wheel's outer radius round its axle (the node's X
## axis; the spin node sits on the hub). Cached by mesh.
const TYRE_REACH := 0.97
static var _tyres_of := {}

static func _tyre_surfaces(mi: MeshInstance3D) -> Array:
	var key := mi.mesh.get_rid()
	if _tyres_of.has(key):
		return _tyres_of[key]
	var radius: Array = []
	var outer := 0.0
	for s in mi.mesh.get_surface_count():
		var r := 0.0
		var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for v in verts:
			r = maxf(r, v.y * v.y + v.z * v.z)
		r = sqrt(r)
		radius.append(r)
		outer = maxf(outer, r)
	var out: Array = []
	for s in radius.size():
		if outer > 0.0 and float(radius[s]) >= outer * TYRE_REACH:
			out.append(s)
	_tyres_of[key] = out
	return out

static func _flat(sm: StandardMaterial3D, col: Color, metallic: float, roughness: float) -> void:
	sm.albedo_texture = null
	sm.albedo_color = Color(col, sm.albedo_color.a)
	sm.metallic_texture = null
	sm.metallic = metallic
	sm.roughness_texture = null
	sm.roughness = roughness

static func _set_paint(pm: ShaderMaterial, livery: Dictionary, fin: Dictionary, number_tex: Texture2D, visual: CarVisual, mi: MeshInstance3D, box: AABB) -> void:
	pm.set_shader_parameter("base_color", Color(livery.get("base", "#c8102e")))
	pm.set_shader_parameter("accent_color", Color(livery.get("accent", "#f2f2f2")))
	pm.set_shader_parameter("design", maxi(0, DESIGNS.find(livery.get("design", "plain"))))
	pm.set_shader_parameter("metallic_v", fin.metallic)
	pm.set_shader_parameter("roughness_v", fin.roughness)
	pm.set_shader_parameter("clearcoat_v", fin.clearcoat)
	pm.set_shader_parameter("pearl", fin.pearl)
	pm.set_shader_parameter("flakes", fin.get("flakes", 0.0))
	pm.set_shader_parameter("flop", fin.get("flop", 0.0))
	# (the lacquer's depth: every lacquered finish)
	pm.set_shader_parameter("paint_depth", 0.0 if fin.clearcoat <= 0.0 else 0.8)
	# the aero (the livery's "aero"): the wing all of it, the lowest band of the body too; carbon, or painted in
	# the second colour; "body": no trim
	var aero: String = livery.get("aero", "carbon")
	var trimmed := aero != "body"
	pm.set_shader_parameter("trim_all", trimmed and String(mi.name) == "part_wing")
	pm.set_shader_parameter("trim_height", 0.11 if trimmed else 0.0)
	pm.set_shader_parameter("trim_paint", aero == "accent")
	pm.set_shader_parameter("trim_color", Color(livery.get("accent", "#f2f2f2")) if aero == "accent" else Color(0.035, 0.037, 0.04))
	pm.set_shader_parameter("show_number", bool(livery.get("showNumber", true)))
	pm.set_shader_parameter("number_tex", number_tex)
	# mesh space -> car space (the visual's own frame)
	var to_car := visual.global_transform.affine_inverse() * mi.global_transform if mi.is_inside_tree() and visual.is_inside_tree() else _rel(visual, mi)
	pm.set_shader_parameter("to_car", Projection(to_car))
	pm.set_shader_parameter("box", Vector4(maxf(0.5, maxf(absf(box.position.x), absf(box.end.x))), box.position.y, box.end.y, box.position.z))
	pm.set_shader_parameter("box_front", box.end.z)
	var e := visual.entry
	var fz: float = e.wheels.FL.position[2]
	var rz: float = e.wheels.RL.position[2]
	var wb := fz - rz
	# the door number just behind the front wheel, half way up the body; the bonnet's over the front axle
	pm.set_shader_parameter("door_number", Vector3(fz - wb * 0.36, box.position.y + (box.end.y - box.position.y) * 0.42, minf(0.5, (box.end.y - box.position.y) * 0.4)))
	pm.set_shader_parameter("hood_number", Vector2(fz - 0.1, 0.5))

## A node's transform relative to the visual, outside the tree.
static func _rel(visual: Node3D, n: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != visual:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t

## The body's box in car space (all levels' body meshes; the first level is enough).
static func _body_box(visual: CarVisual) -> AABB:
	var out := AABB()
	var first := true
	for n: Node in CarVisual._walk(visual):
		if not (n is MeshInstance3D) or (n as MeshInstance3D).mesh == null:
			continue
		var mi := n as MeshInstance3D
		if String(mi.name) == "body" or (mi.get_parent() != null and String(mi.get_parent().name) == "body"):
			var b := _rel(visual, mi) * mi.mesh.get_aabb()
			out = b if first else out.merge(b)
			first = false
	if first:
		var d: Dictionary = visual.entry.dims
		out = AABB(Vector3(-d.width / 2.0, 0.0, -d.length / 2.0), Vector3(d.width, d.height, d.length))
	return out

## The race number, drawn once into a small texture (a viewport of the car's own).
static func _number_texture(visual: CarVisual, livery: Dictionary) -> Texture2D:
	var vp := visual.get_node_or_null("number_vp") as SubViewport
	if vp == null:
		vp = SubViewport.new()
		vp.name = "number_vp"
		vp.size = Vector2i(256, 256)
		vp.transparent_bg = true
		vp.disable_3d = true
		var l := Label.new()
		l.name = "n"
		l.size = Vector2(256, 256)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", UIKit.font(true, 800))
		l.add_theme_font_size_override("font_size", 190)
		l.add_theme_constant_override("outline_size", 22)
		vp.add_child(l)
		visual.add_child(vp)
	var lab := vp.get_node("n") as Label
	var col := Color(livery.get("numberColor", "#ffffff"))
	lab.text = str(int(livery.get("number", 7)))
	lab.add_theme_color_override("font_color", col)
	lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85) if col.get_luminance() > 0.5 else Color(1, 1, 1, 0.85))
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	return vp.get_texture()

static func _hidden_mat() -> ShaderMaterial:
	if _hidden == null:
		var sh := Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded, depth_draw_never, cull_disabled;\nvoid vertex() { POSITION = vec4(2.0, 2.0, 2.0, 1.0); }\nvoid fragment() { discard; }\n"
		_hidden = ShaderMaterial.new()
		_hidden.shader = sh
	return _hidden

static func _cull_off() -> Shader:
	if _cull_off_shader == null:
		_cull_off_shader = Shader.new()
		_cull_off_shader.code = SHADER.code.replace("cull_back", "cull_disabled")
	return _cull_off_shader
