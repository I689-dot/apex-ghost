class_name WorldColours
extends RefCounted
## The one colour profile of the game: every circuit takes its light, its grade and the colour of each kind of surface
## from here (the user, 2026-12-20: "each race track has its own colors and is weird. Make the same profile of colors
## for every map"). Until then each circuit's look carried its own numbers: the same asphalt run-off was 0.11 to 0.22,
## gravel 0.25 to 0.36, haze 0.10 to 0.34, and Spa's lawn twice as bright as Monza's.
##
## A circuit's look (*_look.gd) only says which of its materials is which surface ("target": [[pattern, "gravel"]]), and
## never a colour of its own but for what exists there alone (a pond, a pink run-off). tests/colour_profile_test.gd
## checks it. A circuit with no look gets new_circuit(): name its materials by the conventions there and it is done.
##
## Colours are albedos: linear RGB, the share of the light a surface sends back, as measured on real ones. The light is
## one clear afternoon; weather and time of day change it alike everywhere (GameEnvironment).

## The light and the grade (GameEnvironment.look): multipliers on the atmosphere's haze, the fog, the sun, the sky's fill
## and the sky itself, the clouds' cover, the tonemapper, the camera's white balance and exposure, the grade.
## The exposure is a light meter's: 18 % grey in the sun comes out a middle grey (about 130 / 255). At 1.0, until
## 2026-12-20, it came out near 200: red paint salmon, gravel and concrete white, the grass neon.
const LIGHT := {
	"haze": 0.16, "fog": 0.15, "cover": 0.28, "cirrus": 0.22, "sun": 2.2, "ambient": 1.95, "sky": 0.98,
	"tonemap": "agx", "white": 6.0, "balance": 0.8, "exposure": 0.66, "contrast": 1.05, "saturation": 1.12,
}

## Each kind of surface's albedo.
const SURFACES := {
	# paved. The road at 0.08: the user's choice (2026-11-30, "Darker, like old Ultra")
	"road": Color(0.081, 0.0785, 0.081),
	"runoff": Color(0.136, 0.133, 0.135),
	"paddock": Color(0.16, 0.16, 0.16),
	"concrete": Color(0.23, 0.226, 0.214),
	# loose ground
	"gravel": Color(0.185, 0.163, 0.13),
	"soil": Color(0.15, 0.124, 0.09),
	"sand": Color(0.24, 0.214, 0.16),
	"forest_floor": Color(0.045, 0.042, 0.03),
	# the models' satellite photos of the land round the circuit: between the lawn and the forest
	"land": Color(0.07, 0.085, 0.04),
	"water": Color(0.022, 0.042, 0.042),
	# paint and plastic
	"paint_green": Color(0.006, 0.22, 0.075),
	"paint_red": Color(0.46, 0.04, 0.035),
	"paint_yellow": Color(0.55, 0.4, 0.03),
	"paint_blue": Color(0.03, 0.09, 0.2),
	"paint_white": Color(0.72, 0.72, 0.7),
	"astroturf": Color(0.03, 0.1, 0.042),
	"tyres": Color(0.035, 0.035, 0.037),
	"glass": Color(0.045, 0.05, 0.055),
}

## Mown circuit grass as an albedo, and the lawn photo's mean colour as every lawn draws it (assets/textures/lawn_spa.jpg
## times GroundDetail.LAWN_TINT, which the shells and the flat lawn take as linear factors): their ratio tints the flat
## lawn, the grass shells and the blades alike.
const LAWN := Color(0.055, 0.1, 0.03)
const LAWN_PHOTO := Color(0.0683, 0.1201, 0.0397)
## The scanned forest's tint, and the flat tree cards' of the models (an sRGB multiplier), so both read as one wood.
const FOREST_TINT := Vector3(0.34, 0.4, 0.22)
const TREE_CARDS := [0.6, 0.58, 0.41]

## A surface's albedo by name; an unknown name is a mistake in a look: said, and drawn as the road's run-off.
static func surface(kind: String) -> Color:
	if not SURFACES.has(kind):
		push_error("WorldColours: no surface \"%s\"" % kind)
		return SURFACES.runoff
	return SURFACES[kind]

static func lawn_tint() -> Vector3:
	return Vector3(LAWN.r / LAWN_PHOTO.r, LAWN.g / LAWN_PHOTO.g, LAWN.b / LAWN_PHOTO.b)

## The look of a circuit that has none of its own: what its materials' names say. A new circuit needs no look file when
## it names them so: asph* / pits* (road), runoff*, curb*, lines*, grass*, gravel*, sand*, soil*, top2* / terrain*
## (the land), conc* / pavement* / wall*, tyrewall*, water*, fence*, tree* / pine*, openstand* (the crowd's seats).
static func new_circuit(track_data: Dictionary) -> Dictionary:
	var id := str(track_data.get("map", track_data.get("id", "")))
	return {
		"name": id,
		"draw": [
			["(?i)^(tree|pine|bush|hedge|fence|grille)", "scissor"],
			["(?i)^(asph|pits|runoff|curb|lines|grass|gravel|sand|soil|top2|terrain|conc|pavement|wall|tyrewall|grail|galvanized|water)", "opaque"],
		],
		"road_re": "(?i)^(asph|pits|runoff)",
		"target": [
			["(?i)^(asph|pits)", "road"],
			["(?i)^runoff", "runoff"],
			["(?i)^gravel", "gravel"],
			["(?i)^sand", "sand"],
			["(?i)^soil", "soil"],
			["(?i)^(top2|terrain)", "land"],
			["(?i)^(conc|pavement|wall)", "concrete"],
			["(?i)^tyrewall", "tyres"],
			["(?i)^water", "water"],
		],
		"scans": [["(?i)^gravel", "gravel_floor", SpaLook.GRAVEL_TILE]],
		"tint": [["(?i)^(tree|bush)", TREE_CARDS]],
		"lawn_re": "(?i)^grass",
		"paint_re": "^$",
		"own_re": "^$",
		"kerb_re": "(?i)^curb",
		"fence_re": "(?i)^fence",
		"conifer_re": "(?i)^pine",
		"detail": [["(?i)^(conc|pavement|wall)", "concrete", 2.7], ["(?i)^(grail|galvanized)", "metal", 1.0]],
		"own_wear": false,
		"wear_strength": 0.6,
		"far_dir": "assets/maps/%s" % id,
		"stand_re": "(?i)^openstand",
	}
