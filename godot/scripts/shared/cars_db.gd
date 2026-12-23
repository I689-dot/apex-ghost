class_name CarsDb
extends RefCounted
## The cars file (res://data/cars.json, copied from the web game's assets/cars.json): a Dictionary
## {version, forward, up, units, cars: [CarEntry]} with the CarEntry fields of packages/shared/src/cars.ts.

static var _file: Dictionary = {}

static func file() -> Dictionary:
	if _file.is_empty():
		_file = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
		for c: Dictionary in _file.get("cars", []):
			var o: Dictionary = BRAND_FREE.get(c.id, {})
			if not o.is_empty():
				c.name = o.name
				c.manufacturer = o.maker
				c.info = {"engine": o.engine, "gearbox": o.gearbox, "team": o.team}
			# what the menus show and filter by is the class it races in ("GT3" and "GT3 Evo" are one)
			if c.get("role") != "safety":
				c.category = class_label(str(c.get("carClass", DEFAULT_CLASS)))
	return _file

## The game carries no brands (the user, 2026-11-16): the cars go by invented names and makers, and their facts name
## no maker, engine supplier or team. The ids stay (saved setups, records, the server's lists).
const BRAND_FREE := {
	"vantage_gt3_evo_heart_of_racing": {"name": "Hartwell Vanguard GT3", "maker": "Hartwell", "engine": "4.0 L twin-turbo V8", "gearbox": "6-speed sequential", "team": "Works team"},
	"aston_martin_vantage_safety_car": {"name": "Hartwell Vanguard Safety Car", "maker": "Hartwell", "engine": "4.0 L twin-turbo V8", "gearbox": "8-speed automatic", "team": "Race control"},
	"2020_audi_r8_lms_evo": {"name": "Kessler RS10 GT3", "maker": "Kessler", "engine": "5.2 L V10, naturally aspirated", "gearbox": "6-speed sequential", "team": "Customer racing"},
	"bmw_m4_gt3_vecarz": {"name": "Vogt R6 GT3", "maker": "Vogt", "engine": "3.0 L twin-turbo straight-six", "gearbox": "6-speed sequential", "team": "Customer racing"},
	"bmw_m4_gt3_evo_2026": {"name": "Vogt R6 GT3 Evo", "maker": "Vogt", "engine": "3.0 L twin-turbo straight-six", "gearbox": "6-speed sequential", "team": "Works team"},
	"ferrari_296_gt3_verstappen": {"name": "Corsari V6 GT3", "maker": "Corsari", "engine": "3.0 L twin-turbo V6", "gearbox": "6-speed sequential", "team": "Customer racing"},
	"ford_mustang_gt3": {"name": "Ardent V8 GT3", "maker": "Ardent", "engine": "5.4 L V8, naturally aspirated", "gearbox": "6-speed transaxle", "team": "Works team"},
	"2020_mclaren_720s_gt3": {"name": "Halden Sabre GT3", "maker": "Halden", "engine": "4.0 L twin-turbo V8", "gearbox": "6-speed sequential", "team": "Customer racing"},
	"mercedes_amg_gt3_evo": {"name": "Steinmark S8 GT3 Evo", "maker": "Steinmark", "engine": "6.2 L V8, naturally aspirated", "gearbox": "6-speed sequential transaxle", "team": "Customer racing"},
	"mercedes_amg_gt3_red_bull_racing": {"name": "Steinmark S8 GT3 Evo II", "maker": "Steinmark", "engine": "6.2 L V8, naturally aspirated", "gearbox": "6-speed sequential transaxle", "team": "Works team"},
	"2024_porsche_992_gt3_r": {"name": "Wrenfeld F6 GT3 R", "maker": "Wrenfeld", "engine": "4.2 L flat-six, naturally aspirated", "gearbox": "6-speed sequential", "team": "Customer racing"},
	# the classes beyond GT3 (tools/godot/class-cars.json, which builds them with these names)
	"lmdh_963": {"name": "Wrenfeld 96H", "maker": "Wrenfeld", "engine": "4.6 L twin-turbo V8 hybrid", "gearbox": "7-speed sequential", "team": "Works team"},
	"lmdh_v_series_r": {"name": "Bellcourt VR-H", "maker": "Bellcourt", "engine": "5.5 L V8 hybrid, naturally aspirated", "gearbox": "7-speed sequential", "team": "Works team"},
	"gt4_m4_evo": {"name": "Vogt R6 GT4", "maker": "Vogt", "engine": "3.0 L twin-turbo straight-six", "gearbox": "7-speed dual-clutch", "team": "Customer racing"},
	"trofeo_huracan_evo2": {"name": "Kessler Trofeo V10", "maker": "Kessler", "engine": "5.2 L V10, naturally aspirated", "gearbox": "6-speed sequential", "team": "One-make series"},
	"road_cayman_gt4": {"name": "Wrenfeld F6 Clubsport", "maker": "Wrenfeld", "engine": "4.0 L flat-six, naturally aspirated", "gearbox": "6-speed manual", "team": "Road car"},
	"hatch_civic_fl5": {"name": "Kaito Type-RS", "maker": "Kaito", "engine": "2.0 L turbo four", "gearbox": "6-speed manual", "team": "Road car"},
	"hatch_gr_yaris": {"name": "Tenra GR-4", "maker": "Tenra", "engine": "1.6 L turbo three", "gearbox": "6-speed manual", "team": "Road car"},
	"hatch_rs3": {"name": "Kessler R5 Sportback", "maker": "Kessler", "engine": "2.5 L turbo five", "gearbox": "7-speed dual-clutch", "team": "Road car"},
	"sports_gr86": {"name": "Tenra 86R", "maker": "Tenra", "engine": "2.4 L flat-four, naturally aspirated", "gearbox": "6-speed manual", "team": "Road car"},
	"sports_m2": {"name": "Vogt C2 Competition", "maker": "Vogt", "engine": "3.0 L twin-turbo straight-six", "gearbox": "8-speed automatic", "team": "Road car"},
	"muscle_gt500": {"name": "Ardent Stallion 500", "maker": "Ardent", "engine": "5.2 L supercharged V8", "gearbox": "7-speed dual-clutch", "team": "Road car"},
	"muscle_c8": {"name": "Brigham Vector V8", "maker": "Brigham", "engine": "6.2 L V8, naturally aspirated", "gearbox": "8-speed dual-clutch", "team": "Road car"},
	"super_gt3_rs": {"name": "Wrenfeld F6 RS", "maker": "Wrenfeld", "engine": "4.0 L flat-six, naturally aspirated", "gearbox": "7-speed dual-clutch", "team": "Road car"},
	"super_gtd": {"name": "Ardent GTX", "maker": "Ardent", "engine": "5.2 L supercharged V8", "gearbox": "8-speed dual-clutch transaxle", "team": "Road car"},
	"gt4_a110": {"name": "Valcourt A1 GT4", "maker": "Valcourt", "engine": "1.8 L turbo four", "gearbox": "6-speed sequential", "team": "Customer racing"},
	"gt4_r8": {"name": "Kessler RS10 GT4", "maker": "Kessler", "engine": "5.2 L V10, naturally aspirated", "gearbox": "7-speed dual-clutch", "team": "Customer racing"},
	"fc_ft60": {"name": "Corsa FR-60", "maker": "Corsa Formula", "engine": "1.8 L turbo four", "gearbox": "6-speed sequential", "team": "One-make series"},
	"fb_f2": {"name": "Corsa FB-24", "maker": "Corsa Formula", "engine": "3.4 L turbo V6", "gearbox": "6-speed sequential", "team": "One-make series"},
	"fa_fw48": {"name": "Hartwell FA-26", "maker": "Hartwell", "engine": "1.6 L turbo V6 hybrid", "gearbox": "8-speed sequential", "team": "Works team"},
	"fa_rb20": {"name": "Halden FA-24", "maker": "Halden", "engine": "1.6 L turbo V6 hybrid", "gearbox": "8-speed sequential", "team": "Works team"},
}

static func all() -> Array:
	return file().cars

## Cars the shared server still lists but the app no longer has (the 2026-11 line-up: docs/spa-rebuild): a web player
## can still pick one in a shared room. Drawn (and driven, for a bot) as the closest car the app has.
const FALLBACK := {
	"bmw_m4_touring_nh_24h": "bmw_m4_gt3_vecarz",
	"2025_bmw_m4_gt3_evo_g82": "bmw_m4_gt3_evo_2026",
	"corvette_z06_gt3r": "ford_mustang_gt3",
	"lexus_rc_f_gt3": "ford_mustang_gt3",
	"ferrari_296_challenge_2024": "ferrari_296_gt3_verstappen",
	# the Huracán shares the R8's V10 platform
	"lamborghini_huracan_gt3_evo": "2020_audi_r8_lms_evo",
	"2023_lamborghini_huracan_gt3_evo2": "2020_audi_r8_lms_evo",
	"lamborghini_huracan_gt3_evo2": "2020_audi_r8_lms_evo",
	"lamborghini_temerario_gt3": "2020_audi_r8_lms_evo",
	"2015_mclaren_650s_gt3": "2020_mclaren_720s_gt3",
	"mclaren_720s_gt3_inception_racing": "2020_mclaren_720s_gt3",
	"mclaren_720s_lmgt3_evo": "2020_mclaren_720s_gt3",
	"2015_mercedes_amg_gt3_marin_kitagawa": "mercedes_amg_gt3_evo",
	"2022_mercedes_amg_project_one": "mercedes_amg_gt3_evo",
	"porsche_992_gt3_r": "2024_porsche_992_gt3_r",
	"porsche_911_gt3_r_rennsport": "2024_porsche_992_gt3_r",
}
const DEFAULT_FALLBACK := "vantage_gt3_evo_heart_of_racing"

## The car to draw for an id: itself, else its FALLBACK, else the Vantage ({} only if the file has none of them).
static func resolve(id: String) -> Dictionary:
	var c := by_id(id)
	if not c.is_empty():
		return c
	c = by_id(FALLBACK.get(id, DEFAULT_FALLBACK))
	return c if not c.is_empty() else by_id(DEFAULT_FALLBACK)

## The car with this id, or {} when unknown.
static func by_id(id: String) -> Dictionary:
	for c: Dictionary in all():
		if c.id == id:
			return c
	return {}

## Cars a player can pick (the safety car is not one).
static func selectable() -> Array:
	return all().filter(func(c: Dictionary) -> bool: return c.get("role", null) != "safety")

## The race-control safety car, or {}.
static func safety_car() -> Dictionary:
	for c: Dictionary in all():
		if c.get("role", null) == "safety":
			return c
	return {}

# ---------------------------------------------------------------------------------------------------------------------
# Classes
# ---------------------------------------------------------------------------------------------------------------------

## The race classes (the user, 2026-12-22: 30 cars in real classes, and never two classes in one race: every grid, bots
## included, is one class). [id, name, discipline], in the career's order within each discipline
## (reports/Mobile racing career and car classes.md). The GT3s carry no "carClass" (their entries come from the web game's
## list): an entry without one is a GT3, as is an id the app does not have (a web player's car resolves to a GT3).
const CLASSES := [
	["road_hatch", "Hot Hatch", "road"], ["road_sports", "Sports Coupé", "road"], ["road_muscle", "Muscle", "road"],
	["road_super", "Supercar", "road"],
	["gt4", "GT4", "gt"], ["trofeo", "Trofeo Cup", "gt"], ["gt3", "GT3", "gt"],
	["hypercar", "Hypercar", "prototype"],
	["formula_c", "Formula C", "single_seater"], ["formula_b", "Formula B", "single_seater"], ["formula_a", "Formula A", "single_seater"],
]
## The class of a room before its host has a car, and of the online rooms (the shared server lists GT3s only).
const DEFAULT_CLASS := "gt3"

## A car's class id (CLASSES).
static func class_of(id: String) -> String:
	var c := by_id(id)
	return str(c.get("carClass", DEFAULT_CLASS)) if not c.is_empty() else DEFAULT_CLASS

## The kinds of racing, for the player (through I18n.t): [id, name].
const DISCIPLINES := [["road", "Road"], ["gt", "GT"], ["prototype", "Hypercar"], ["single_seater", "Formula"]]

## A class's place in CLASSES (the career's order), and its discipline.
static func class_index(cls: String) -> int:
	return CLASSES.find_custom(func(k: Array) -> bool: return k[0] == cls)

static func discipline_of(id: String) -> String:
	return str(CLASSES[maxi(0, class_index(class_of(id)))][2])

## A class's name, for the player (through I18n.t).
static func class_label(cls: String) -> String:
	for k: Array in CLASSES:
		if k[0] == cls:
			return str(k[1])
	return cls

## The cars a player can pick in a class, in the file's order.
static func in_class(cls: String) -> Array:
	return selectable().filter(func(c: Dictionary) -> bool: return str(c.get("carClass", DEFAULT_CLASS)) == cls)
