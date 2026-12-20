extends Node
## The one colour profile (WorldColours): no circuit's look carries a light, a lawn or a surface colour of its own, every
## surface it names exists, every racing surface is "road", and a circuit without a look gets the shared colours.
## tools/godot/gd.sh tests/colour_profile_test.gd

## Colours only one circuit has: [look's name, its pattern].
const ALONE := [["barcelona", "^asph_bc_paint_pink"], ["interlagos", "^astroturf_il_blue$"], ["suzuka", "^lines_sz_edge$"]]

var _bad := 0

func _ok(cond: bool, what: String) -> void:
	if not cond:
		_bad += 1
		print("FAIL ", what)

func _ready() -> void:
	var checked := 0
	var light := ""
	for t: Dictionary in TrackData.list_layouts():
		var id := str(t.id)
		_ok(SpaLook.use(t), "%s has a look" % id)
		var p := SpaLook.profile
		var nm := str(p.get("name", "spa"))
		_ok(not p.has("env"), "%s has a light of its own" % id)
		light = JSON.stringify(SpaLook.env_look()) if light == "" else light
		_ok(JSON.stringify(SpaLook.env_look()) == light, "%s: another light" % id)
		_ok(SpaLook.global_tint("@lawn") == WorldColours.lawn_tint(), "%s: another lawn" % id)
		var roads := 0
		for r: Array in SpaLook._p("target", SpaLook.TARGET):
			_ok(RegEx.create_from_string(r[0]).is_valid(), "%s: pattern %s" % [id, r[0]])
			if r[1] is String:
				_ok(WorldColours.SURFACES.has(r[1]), "%s: no surface \"%s\"" % [id, r[1]])
				roads += 1 if r[1] == "road" else 0
			else:
				_ok(ALONE.any(func(a: Array) -> bool: return a[0] == nm and a[1] == r[0]), "%s: %s has a colour of its own" % [id, r[0]])
		_ok(roads > 0, "%s names its road" % id)
		for r: Array in SpaLook.tints():
			_ok(not String(r[0]).begins_with("@"), "%s tints %s itself" % [id, r[0]])
		checked += 1
	_ok(SpaLook.use({"id": "brand_new", "map": "brand_new"}), "a circuit without a look gets one")
	_ok(SpaLook.profile.name == "brand_new" and JSON.stringify(SpaLook.env_look()) == light, "with the shared light")
	for r: Array in SpaLook.profile.target:
		_ok(WorldColours.SURFACES.has(r[1]), "new circuit: no surface \"%s\"" % r[1])
	print("colour profile: %d circuits, %d problems" % [checked, _bad])
	get_tree().quit(1 if _bad > 0 else 0)
