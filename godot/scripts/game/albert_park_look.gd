class_name AlbertParkLook
extends RefCounted
## Albert Park's look (the user's model of the 2018 layout, 2026-12-08: "add them the same way you have done until
## now"): SpaLook's treatment through a profile of the model's materials (tools/asset-pipeline/circuit/albert_park.json
## names them asph_ap_*, curb_ap ...), as for the other circuits. The light is a clear Melbourne afternoon by the bay:
## hardly any haze, a strong sun, dry grass round the lake.
##
## The model's textures are small (32 to 128 px, as Shanghai's): the scanned road and gravel and the grain layers carry it.

const PROFILE := {
	"name": "albert_park",
	# a clear southern afternoon: less haze than any European circuit's, a brighter sun
	"env": {"haze": 0.1, "fog": 0.1, "cover": 0.22, "cirrus": 0.3, "sun": 2.2, "ambient": 2.1, "sky": 0.7, "tonemap": "agx", "white": 6.0},
	"draw": [
		# the groove and the tyre marks: decals over the road (solid, the marks were a dark, striped road)
		["(?i)^(asph_ap_g\\d|skid)", "blend"],
		["(?i)^(trees_ap|treeline|fence_ap|lines_ap)", "scissor"],
		["(?i)^(asph|curb|lines|grass|sand|pavement|top2|wall_|grail|water)", "opaque"],
	],
	# every paved surface the cars race on: one scanned asphalt (the resurfaced patches, the pit lane)
	"road_re": "^asph_ap_(road|patch|pit)$",
	"target": [
		["^asph_ap_(road|patch|pit)$", SpaLook.ROAD_ALBEDO],
		# the garages' lane keeps its blue strip and joints
		["^asph_ap_pitbox$", [0.16, 0.16, 0.165]],
		# the park's roads and paths, the streets round it: older, paler asphalt
		["^pavement_ap_out$", [0.15, 0.15, 0.148]],
		["^pavement_ap_green$", [0.03, 0.11, 0.045]],
		["^grass_ap_dirt$", [0.22, 0.17, 0.12]],
		# the traps' pale, pinkish gravel
		["^sand_ap$", [0.27, 0.225, 0.175]],
		["^water_ap$", [0.03, 0.05, 0.05]],
		# the pit screens' tinted glass (mauve in the source)
		["^Vetr", [0.045, 0.05, 0.055]],
	],
	"scans": [["^sand_ap$", "gravel_floor", SpaLook.GRAVEL_TILE]],
	"tint": [
		["^asph_ap_g1", [1.0, 1.0, 1.0, 0.6]],
		# a late summer's lawn: drier than Spa's
		["@lawn", [1.0, 1.0, 0.7]],
		["@forest", SpaLook.FOREST_TINT],
	],
	"lawn_re": "^grass_ap$",
	"paint_re": "^$",
	"paint_blue": false,
	# the kerbs' edge strips, the dirt and the boards painted on the grass keep their own pictures
	"own_re": "^(grass_ap_(border|dirt|logo)|water_ap)",
	"kerb_re": "^curb_ap(_2|_3|_end)?$",
	"fence_re": "^fence_ap(_wire|_sq)?$",
	"conifer_re": "^$",
	# no firs: a narrow tree card is a spruce on Spa's hills, not here
	"no_conifers": true,
	"detail": [
		["^(wall_ap_(pit|bollard)|advert_side)", "concrete", 2.7],
		["^(fence_ap_frame|Metal_telaio)", "metal", 1.0],
		["^(mel_.*_building|portacabin)", "painted", 2.0],
	],
	"own_wear": true,
	"far_dir": "assets/maps/albert_park",
	"stand_re": "^(el_grandstand_brabham|mel_granstand_seat)",
}
