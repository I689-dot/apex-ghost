class_name InterlagosLook
extends RefCounted
## Interlagos's look (the user's model of the 2023 layout, 2026-12-08: "add them the same way you have done until
## now"): SpaLook's treatment through a profile of the model's materials (tools/asset-pipeline/circuit/interlagos.json
## names them asph_il_*, curb_il ...), as for the other circuits. The light is a Sao Paulo spring afternoon, 760 m up:
## a high sun through a little of the city's haze, scattered cumulus, a deep green lawn.
##
## The grid, the pit boxes and the pit exit's chevrons are paint lifted over the scanned asphalt (the prep's underlay).

const PROFILE := {
	"name": "interlagos",
	# a high, warm sun, more cumulus than the Mediterranean circuits', the city's haze
	"env": {"haze": 0.17, "fog": 0.15, "cover": 0.36, "cirrus": 0.25, "sun": 2.25, "ambient": 2.15, "sky": 0.67, "tonemap": "agx", "white": 6.0},
	"draw": [
		# the marbles on the grid: a decal over the road
		["(?i)^asph_il_g\\d", "blend"],
		["(?i)^(trees_il|fence_il|lines_il)", "scissor"],
		["(?i)^(asph|curb|lines|grass|sand|pavement|astroturf|top2|wall_|grail|water)", "opaque"],
	],
	# the racing surface: one scanned asphalt
	"road_re": "^asph_il_(road|road2|runoff|inner)",
	"target": [
		["^asph_il_(road|road2)$", SpaLook.ROAD_ALBEDO],
		# the run-off and the pit lane: a paler, older asphalt
		["^asph_il_(runoff|inner)", [0.11, 0.11, 0.11]],
		# the old circuit's concrete, the service roads
		["^pavement_il", [0.16, 0.15, 0.13]],
		# the run-off's paints: the green and the blue-green
		["^astroturf_il$", [0.012, 0.2, 0.085]],
		["^astroturf_il_blue$", [0.02, 0.12, 0.085]],
		# the satellite photo of the valley and the city
		["^top2_il", [0.055, 0.068, 0.036]],
		["^water_il$", [0.02, 0.045, 0.04]],
	],
	"scans": [],
	"tint": [
		["^asph_il_g1", [1.0, 1.0, 1.0, 0.6]],
		["@lawn", [0.95, 1.08, 0.75]],
		["@forest", SpaLook.FOREST_TINT],
	],
	"lawn_re": "^grass_il$",
	"paint_re": "^$",
	"paint_blue": false,
	# the painted run-off, the lawn's ragged edges and the satellite ground keep their own pictures
	"own_re": "^(astroturf_il|grass_il_(verge|crete)|top2_il|water_il|asph_il_hatch)",
	"kerb_re": "^curb_il(_2|_3|_g)?$",
	"fence_re": "^fence_il(_b|_c)?$",
	"conifer_re": "^$",
	# no firs: a narrow tree card is a spruce on Spa's hills, not here
	"no_conifers": true,
	"detail": [
		["^(wall_il(_b|_c|_2|_3|_4)?$|gstands_.*cement|concrete_)", "concrete", 2.7],
		["^grail_il", "metal", 1.0],
	],
	"own_wear": true,
	"far_dir": "assets/maps/interlagos",
	"stand_re": "^(gstands_seats|gsdseatsa|gseseatsa)",
}
