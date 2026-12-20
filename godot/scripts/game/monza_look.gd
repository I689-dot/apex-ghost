class_name MonzaLook
extends RefCounted
## Monza's look (the user's model, 2026-12-08: "add them the same way you have done until now"): SpaLook's treatment
## through a profile of the model's materials (tools/asset-pipeline/circuit/monza.json names them asph_mz_*, curb_mz
## ...), as for Barcelona and Shanghai. The light is a Lombardy summer afternoon in the park: the Po plain's haze, a
## warm sun, the lawn and the old trees of the royal park.
##
## The model's own colours, measured (the render's materials.json): the racing surface asph_mz_road 0.19, the service
## road 0.19, the pit lane and the oval's pieces asph_mz_pit 0.44 (a pale concrete-like asphalt); the lawn 0.73 and the
## tyre walls 0.68 (white detail textures, as Barcelona's paints: their colour came from the Assetto Corsa shader); the
## concrete walls 0.39; the gravel 0.27; the satellite photo of the park 0.21.

const PROFILE := {
	"name": "monza",
	"draw": [
		# the source's rubber: decals over the road
		["(?i)^asph_mz_g", "blend"],
		["(?i)^(trees_mz|treeline_mz|fence_mz|lines_mz)", "scissor"],
		["(?i)^(asph|curb|lines|grass|sand|pavement|top2|wall_|grail)", "opaque"],
	],
	# every paved surface the cars drive on: one scanned asphalt (the racing surface, the service road, the pit lane)
	"road_re": "^asph_mz_(road|service|pit)$",
	"target": [
		["^asph_mz_(road|service|pit)$", "road"],
		# the tyre walls: black rubber (a white detail texture in the export)
		["^wall_mz_tyres", "tyres"],
		["^wall_mz$", "concrete"],
		# the concrete run-off in the chicanes (the walls' material laid flat: pavement_mz_conc, split by the prep)
		["^pavement_mz_conc$", "runoff"],
		# Monza's gravel: a pale, warm river gravel
		["^sand_mz$", "gravel"],
		# the satellite photo of the park: green, a little darker than the photo's haze
		["^top2_mz", "land"],
	],
	"scans": [["^sand_mz$", "gravel_floor", SpaLook.GRAVEL_TILE]],
	"tint": [
		["^asph_mz_g1", [1.0, 1.0, 1.0, 0.6]],
	],
	# the verges and their borders: one lawn, drawn as the 3D grass draws it
	"lawn_re": "^grass_mz(_border)?$",
	"paint_re": "^$",
	"paint_blue": false,
	# the road paintings (the grid, the pit lane's lines, the tricolour) keep their own colours
	"own_re": "^asph_mz_paint$",
	"kerb_re": "^curb_mz(_2)?$",
	"fence_re": "^fence_mz(_2)?$",
	# the park's trees are broadleaved
	"conifer_re": "^$",
	# no firs: a narrow tree card is a spruce on Spa's hills, not here
	"no_conifers": true,
	"detail": [
		["^(wall_mz$|wall_mz_serraglio|pavement_mz_conc|gstand\\.)", "concrete", 2.7],
		["^grail_mz", "metal", 1.0],
	],
	"own_wear": true,
	"far_dir": "assets/maps/monza",
	"stand_re": "^gstand\\.",
}
