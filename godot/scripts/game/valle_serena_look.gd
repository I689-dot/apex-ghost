class_name ValleSerenaLook
extends RefCounted
## Valle Serena's look (the generated circuit: tools/asset-pipeline/new_circuit): SpaLook's treatment through a profile,
## as every other circuit has. Without one it was drawn with the default environment and the generator's own colours:
## washed-out colours, and the road, its aprons and the pit lane in different greys under the wear decal (the user,
## 2026-12-07: "the road still have different tones", "the new map seems to have washed colors"). Spa's measured
## values are reused (an invented valley in the same climate as the Ardennes and the Eifel): the clear afternoon's
## environment and grade, one scanned asphalt at Spa's road albedo for every paved surface, Spa's lawn on the verges
## and the meadow alike, the scanned gravel.
##
## The generator's materials (blender_build.py): asph_valle (the road), asph_valle_apron, pits_asphalt, lines_white,
## curb_valle, grass_valle (the verges), top2_valle_meadow (the slopes), gravel_valle, grail_armco*, galvanized_posts,
## fence_valle (alpha-masked wire), walls_new_concrete, tyrewall_valle, building_*, paddock_roof_valle,
## openstand_seats, marshal_post_valle, signs_board_*, ad_board_*, details_black_panel, red / green_lights_valle,
## pine_cards (the card trees the forest replaces).

const PROFILE := {
	"name": "valle_serena",
	# Spa's / the Nürburgring's clear afternoon
	"env": {"haze": 0.18, "fog": 0.16, "cover": 0.3, "cirrus": 0.2, "sun": 2.2, "ambient": 2.1, "sky": 0.7, "tonemap": "agx", "white": 6.0},
	"draw": [
		["(?i)^fence_valle", "scissor"],
		["(?i)^(asph|pits|curb|lines|grass|gravel|top2|wall|grail|galvanized|tyrewall|building|paddock|openstand|marshal|signs|ad_board|details)", "opaque"],
	],
	# every paved surface the cars drive on: one scanned asphalt (the road, the aprons, the pit lane)
	"road_re": "^(asph_valle|asph_valle_apron|pits_asphalt)$",
	"target": [
		["^(asph_valle|asph_valle_apron|pits_asphalt)$", SpaLook.ROAD_ALBEDO],
		["^walls_new_concrete", [0.2, 0.19, 0.17]],
		["^gravel_valle", [0.3, 0.24, 0.17]],
	],
	"scans": [["^gravel_valle$", "gravel_floor", SpaLook.GRAVEL_TILE]],
	"tint": [
		["@forest", SpaLook.FOREST_TINT],
	],
	# the verges and the meadow: one lawn, drawn as the 3D grass draws it
	"lawn_re": "^(grass_valle|top2_valle_meadow)$",
	"paint_re": "^$",
	"paint_blue": false,
	"own_re": "^$",
	"kerb_re": "^curb_valle$",
	"fence_re": "^fence_valle$",
	"conifer_re": "(?i)^pine",
	"detail": [
		["^(walls_new|building)", "concrete", 2.7],
		["^(galvanized|grail)", "metal", 1.0],
	],
	"own_wear": false,
	# the rubbered line and the patches at 60 %: on its single even asphalt the full pass read from above as a dark
	# second tone through every corner (the user's "different tones on the road")
	"wear_strength": 0.6,
	# no far terrain of its own (Spa's would be drawn round it)
	"far_dir": "assets/maps/valle_serena",
	"stand_re": "^openstand",
}
