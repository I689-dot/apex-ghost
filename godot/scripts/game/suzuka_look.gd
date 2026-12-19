class_name SuzukaLook
extends RefCounted
## Suzuka's look (the user's model of the 2001 layout, 2026-12-08: "add them the same way you have done until now"):
## SpaLook's treatment through a profile of the model's materials (tools/asset-pipeline/circuit/suzuka.json names them
## asph_sz_*, curb_sz ...), as for Barcelona, Shanghai, Monza and Imola. The light is an Ise Bay autumn afternoon: the
## coast's soft haze, a lower sun than the European summers, the wooded hills of the Suzuka range behind.
##
## The model's road strips paint their white edge lines into the asphalt texture (road01): the scanned asphalt covers
## that, and prep.py's lines_sz_edge strips draw the lines again (as Silverstone's). The grid's slots, the finish line,
## the pit lane's yellow lines and the hatchings are the paint of their photos alone (textures.py's keyPaint), over the
## same scanned asphalt: with their whole photos they were brown stretches in a grey road.

const PROFILE := {
	"name": "suzuka",
	# the Ise Bay's autumn afternoon: Monza's light with a little more of the coast's haze
	"env": {"haze": 0.16, "fog": 0.15, "cover": 0.3, "cirrus": 0.35, "sun": 2.1, "ambient": 2.1, "sky": 0.68, "tonemap": "agx", "white": 6.0},
	"draw": [
		# the source's rubber and skid marks: decals over the road
		["(?i)^asph_sz_g\\d", "blend"],
		["(?i)^(trees_sz|fence_sz|lines_sz|ZHUANPAN0[03])", "scissor"],
		["(?i)^(asph|curb|lines|grass|sand|pavement|astroturf|wall_|grail)", "opaque"],
	],
	# every road, pit lane and paved run-off: one scanned asphalt
	"road_re": "^asph_sz_[a-z]",
	"target": [
		["^asph_sz_[a-z]", SpaLook.ROAD_ALBEDO],
		# the edge lines: geometry over the scanned asphalt (white paint, not glossy)
		["^lines_sz_edge$", [1.0, 1.0, 1.0]],
		# the paddock's and car parks' old cracked asphalt: a shade paler than the track
		["^pavement_sz_paddock$", [0.15, 0.15, 0.15]],
		# Suzuka's gravel: a pale grey-beige
		["^sand_sz$", [0.25, 0.23, 0.19]],
	],
	"scans": [["^sand_sz$", "gravel_floor", SpaLook.GRAVEL_TILE]],
	"tint": [
		["^asph_sz_g1", [1.0, 1.0, 1.0, 0.6]],
		["@forest", SpaLook.FOREST_TINT],
	],
	# the verges and the banks: one lawn, drawn as the 3D grass draws it
	"lawn_re": "^grass_sz(_ext|_bank|_bank2|_bank3)?$",
	# the green-painted run-off: the game's run-off green, no 3D grass
	"paint_re": "^astroturf_sz",
	"paint_blue": false,
	# the painted run-off, and the grass's edge onto the gravel (its own photo: grass thinning into the stones)
	"own_re": "^(astroturf_sz|grass_sz_border$)",
	"kerb_re": "^curb_sz$",
	"fence_re": "^fence_sz$",
	# the hills' woods are mostly broadleaved
	"conifer_re": "^$",
	# no firs: a narrow tree card is a spruce on Spa's hills, not here
	"no_conifers": true,
	"detail": [
		["^(wall_sz$|wall_sz_c|wall_sz_conc|GSTANDBARE|GSTANDBASE)", "concrete", 2.7],
		["^grail_sz", "metal", 1.0],
	],
	"own_wear": true,
	"far_dir": "assets/maps/suzuka",
	"stand_re": "(?i)^gstandbar",
}
