class_name ImolaLook
extends RefCounted
## Imola's look (the user's model, 2026-12-08: "add them the same way you have done until now"): SpaLook's treatment
## through a profile of the model's materials (tools/asset-pipeline/circuit/imola.json names them asph_im_*, curb_im
## ...), as for Barcelona, Shanghai and Monza. The light is a Romagna summer afternoon in the Santerno valley: the
## plain's light haze, the first Apennine hills, the park's trees and pines along the river.
##
## The model's own colours, measured (the render's materials.json): the racing surface asph_im_road, the darker patches
## asph_im_dark and the old asphalt asph_im_old 0.06; the pit lane asph_im_pit 0.33 (a pinkish detail texture: its
## colour came from the Assetto Corsa shader); the white concrete pavement_im_conc 0.71; the lawn grass_im and the
## satellite plates top2_im_a to d nothing (fully transparent: the conversion lost the plates' photos); the painted
## run-off grass_im_green a teal (0.001, 0.2, 0.09); the walls 0.12 (green paint and a red band); the gravel 0.2.

const PROFILE := {
	"name": "imola",
	# the Romagna plain's summer afternoon: Monza's light, a little less haze (the hills are closer than the Alps)
	"env": {"haze": 0.12, "fog": 0.12, "cover": 0.25, "cirrus": 0.3, "sun": 2.2, "ambient": 2.1, "sky": 0.68, "tonemap": "agx", "white": 6.0},
	"draw": [
		# the source's rubber and marbles: decals over the road
		["(?i)^asph_im_g", "blend"],
		["(?i)^(trees_im|treeline|fence_im|lines_im)", "scissor"],
		["(?i)^(asph|curb|lines|grass|sand|pavement|top2|wall_|grail)", "opaque"],
	],
	# every paved surface the cars drive on: one scanned asphalt (the racing surface, its darker and older patches, the
	# pit lane)
	"road_re": "^asph_im_(road|dark|old|pit)$",
	"target": [
		["^asph_im_(road|dark|old|pit)$", SpaLook.ROAD_ALBEDO],
		# the concrete: the white run-off slabs and the walls' faces laid flat (pavement_im_wallflat, split by the prep)
		["^pavement_im_(conc|wallflat)$", [0.3, 0.29, 0.27]],
		# Imola's gravel: a warm river gravel, as Monza's
		["^sand_im(_border)?$", [0.25, 0.22, 0.175]],
		# the satellite photo of the hills round the park: green, a little darker than the photo's haze
		["^top2_im$", [0.085, 0.1, 0.06]],
	],
	"scans": [["^sand_im(_border)?$", "gravel_floor", SpaLook.GRAVEL_TILE]],
	"tint": [
		["^asph_im_g1", [1.0, 1.0, 1.0, 0.6]],
		["@forest", SpaLook.FOREST_TINT],
	],
	# the verges and their borders: one lawn, drawn as the 3D grass draws it; and the four plates round the circuit
	# (top2_im_a to d), whose satellite photos the conversion lost (empty 256 px textures: drawn as they were, a
	# brown-grey smear round the paddock)
	"lawn_re": "^(grass_im(_border)?|top2_im_[a-d])$",
	# the green-painted run-off strips beyond the kerbs: the game's run-off green, no 3D grass
	"paint_re": "^grass_im_green$",
	"paint_blue": false,
	"own_re": "^grass_im_green$",
	"kerb_re": "^curb_im(_green)?$",
	"fence_re": "^fence_im(_box|_barbed)?$",
	# the umbrella pines along the river; the rest broadleaved
	"conifer_re": "^trees_im_pines$",
	# no firs: a narrow tree card is a spruce on Spa's hills, not here
	"no_conifers": true,
	"detail": [
		["^(wall_im$|pavement_im_(conc|wallflat)|gstand\\.)", "concrete", 2.7],
		["^grail_im", "metal", 1.0],
	],
	"own_wear": true,
	"far_dir": "assets/maps/imola",
	"stand_re": "^gstand\\.",
}
