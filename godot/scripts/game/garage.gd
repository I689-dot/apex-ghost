class_name Garage
extends RefCounted
## The phone layout's garage (the user's picks of 2026-11-24, docs/prompts/mobile-f2p-pass.md): which cars you own and
## how the others unlock, after the free-to-play racing games' (RESOURCES/UI-MOBILE-REFERENCE 011, 045, 061, 067):
##  - every car has a rarity (common, rare, epic, legendary) and a rating (PR) from its power, weight, speed, aero and
##    brakes; within a class (CarsDb.CLASSES) the ratings sit close together and the rarity tells the cars apart;
##  - a car unlocks with its credit price, or for free with enough of its blueprints (from chests, the free bonus, goals,
##    the pass);
##  - two starter cars are yours from the start, and the car you last drove before the garage came.
## Ownership counts in the phone layout's own pickers (the home, the solo lobby); online rooms and the PC menu keep every
## car (fair racing; web players share the rooms). Kept in the progression's file (Progression.data().garage).

const RARITY := ["common", "rare", "epic", "legendary"]
const RARITY_NAME := {"common": "Common", "rare": "Rare", "epic": "Epic", "legendary": "Legendary"}
const RARITY_COLOUR := {"common": Color("4fbf5a"), "rare": Color("3b8df0"), "epic": Color("a45af0"), "legendary": Color("f0a21b")}
## Credits and blueprints a car of each rarity takes to unlock.
const PRICE := {"common": 60000, "rare": 120000, "epic": 200000, "legendary": 320000}
const BLUEPRINTS := {"common": 10, "rare": 20, "epic": 35, "legendary": 50}

## The line-up's rarities (a car not listed is common).
const CARS := {
	"vantage_gt3_evo_heart_of_racing": "common",
	"ford_mustang_gt3": "common",
	"mercedes_amg_gt3_evo": "common",
	"bmw_m4_gt3_vecarz": "common",
	"2020_audi_r8_lms_evo": "rare",
	"bmw_m4_gt3_evo_2026": "rare",
	"mercedes_amg_gt3_red_bull_racing": "rare",
	"ferrari_296_gt3_verstappen": "epic",
	"2020_mclaren_720s_gt3": "epic",
	"2024_porsche_992_gt3_r": "legendary",
	# the classes beyond GT3: rarity by the class's place on the ladder (hot hatches common, GT4 / muscle / Formula C rare,
	# supercars / Trofeo / Formula B epic, hypercars and Formula A legendary)
	"hatch_civic_fl5": "common",
	"hatch_gr_yaris": "common",
	"hatch_rs3": "common",
	"sports_gr86": "common",
	"road_cayman_gt4": "rare",
	"sports_m2": "rare",
	"muscle_gt500": "rare",
	"muscle_c8": "rare",
	"super_gt3_rs": "epic",
	"super_gtd": "epic",
	"gt4_m4_evo": "rare",
	"gt4_a110": "rare",
	"gt4_r8": "rare",
	"trofeo_huracan_evo2": "epic",
	"lmdh_963": "legendary",
	"lmdh_v_series_r": "legendary",
	"fc_ft60": "rare",
	"fb_f2": "epic",
	"fa_fw48": "legendary",
	"fa_rb20": "legendary",
}
## Yours from the start.
const STARTERS := ["vantage_gt3_evo_heart_of_racing", "ford_mustang_gt3"]

## Each car keeps its own paint (the user, 2026-12-20: in the new menus every car has its colours, and the studio takes
## them). The paint of the car you drive is Settings "livery", as before (the rooms, the lobby's Paint page); the
## others' wait in "liveries". A car never painted wears these.
const FACTORY := {
	"vantage_gt3_evo_heart_of_racing": ["#e3122b", "#ffffff", "stripes", "metallic", 7],
	"ford_mustang_gt3": ["#1557e0", "#ffffff", "center", "gloss", 23],
	"mercedes_amg_gt3_evo": ["#00a188", "#f4f1e8", "side", "metallic", 44],
	"bmw_m4_gt3_vecarz": ["#3a3d44", "#ff5a1f", "hoop", "matte", 31],
	"2020_audi_r8_lms_evo": ["#ff7a00", "#15161a", "twotone", "metallic", 10],
	"bmw_m4_gt3_evo_2026": ["#5b34d6", "#c8ff3d", "side", "metallic", 46],
	"mercedes_amg_gt3_red_bull_racing": ["#14161b", "#ffd21f", "side", "metallic", 8],
	"ferrari_296_gt3_verstappen": ["#ffc400", "#14161b", "stripes", "gloss", 96],
	"2020_mclaren_720s_gt3": ["#00a5e5", "#ff5a1f", "fade", "metallic", 72],
	"2024_porsche_992_gt3_r": ["#c9ccd2", "#e3122b", "center", "metallic", 91],
	"hatch_civic_fl5": ["#f2f2f2", "#c8102e", "stripes", "gloss", 17],
	"hatch_gr_yaris": ["#c8102e", "#111214", "twotone", "gloss", 33],
	"hatch_rs3": ["#4c9a2a", "#111214", "side", "metallic", 25],
	"sports_gr86": ["#1f4fbf", "#f2f2f2", "stripes", "gloss", 86],
	"road_cayman_gt4": ["#c9ccd2", "#e3122b", "side", "metallic", 4],
	"sports_m2": ["#5b6b7a", "#00a3e0", "hoop", "metallic", 2],
	"muscle_gt500": ["#0f2a5c", "#f2f2f2", "stripes", "metallic", 50],
	"muscle_c8": ["#d1501d", "#111214", "center", "metallic", 8],
	"super_gt3_rs": ["#1c2026", "#c8ff3d", "split", "gloss", 63],
	"super_gtd": ["#2b3540", "#ff5f00", "center", "matte", 24],
	"gt4_m4_evo": ["#2b4c9b", "#f2f2f2", "chevron", "gloss", 40],
	"gt4_a110": ["#e94e77", "#00a3e0", "fade", "gloss", 36],
	"gt4_r8": ["#d9dde2", "#c8102e", "side", "metallic", 14],
	"trofeo_huracan_evo2": ["#6b7480", "#00843d", "stripes", "matte", 63],
	"lmdh_963": ["#e9ecef", "#c8102e", "split", "gloss", 6],
	"lmdh_v_series_r": ["#b3122a", "#111214", "fade", "metallic", 31],
	"fc_ft60": ["#f2f2f2", "#1d428a", "side", "gloss", 12],
	"fb_f2": ["#1b1f3a", "#ffd60a", "center", "gloss", 9],
	"fa_fw48": ["#00a3e0", "#111214", "fade", "metallic", 23],
	"fa_rb20": ["#1b1f3a", "#e3122b", "split", "matte", 1],
}

## The car you drive: the one last driven, else the first one there is.
static func driven() -> String:
	var last := str(Settings.data.get("lastCar", ""))
	if not CarsDb.by_id(last).is_empty():
		return last
	var cars := CarsDb.selectable()
	return "" if cars.is_empty() else str(cars[0].id)

## A car's own paint.
static func livery_of(id: String) -> Dictionary:
	if id == driven():
		return Settings.data.livery
	var saved: Variant = (Settings.data.get("liveries", {}) as Dictionary).get(id)
	if saved is Dictionary and not (saved as Dictionary).is_empty():
		return saved
	var l: Dictionary = (Settings.data.livery as Dictionary).duplicate()
	if FACTORY.has(id):
		var f: Array = FACTORY[id]
		l.merge({"base": f[0], "accent": f[1], "design": f[2], "finish": f[3], "number": f[4], "showNumber": true, "aero": "carbon", "calipers": "#ffd60a",
			"numberColor": "#111214" if Color(str(f[0])).get_luminance() > 0.5 else "#ffffff"}, true)
	return l

## From now on you drive this car, in its own paint; the one before keeps its.
static func drive(id: String) -> void:
	var was := driven()
	if id != was:
		var paint := livery_of(id).duplicate()
		if was != "":
			Settings.data.liveries[was] = (Settings.data.livery as Dictionary).duplicate()
		Settings.data.livery = paint
	Settings.data.lastCar = id
	Settings.save()

## Changes a car's own paint ({livery key: value}), the car you drive or another.
static func paint(id: String, change: Dictionary) -> void:
	var l := livery_of(id)
	if id != driven():
		l = l.duplicate()
		Settings.data.liveries[id] = l
	l.merge(change, true)
	Settings.save()

static func _g() -> Dictionary:
	var d := Progression.data()
	if not d.has("garage"):
		var owned: Array = STARTERS.duplicate()
		# a player from before the garage keeps the car they drove
		var last := str(Settings.data.get("lastCar", ""))
		if last != "" and not owned.has(last) and not CarsDb.by_id(last).is_empty():
			owned.append(last)
		d.garage = {"owned": owned, "bp": {}, "revealed": owned.duplicate(), "goal": ""}
		Progression.save()
	return d.garage

static func rarity(id: String) -> String:
	return CARS.get(id, "common")

static func owns(id: String) -> bool:
	return (_g().owned as Array).has(id)

## A car you may race now: yours, or the one on trial (try_car).
static func usable(id: String) -> bool:
	return owns(id) or str(_g().get("trial", "")) == id

## A locked car for one race (reference 028: "PLAY AD" on a locked car): it becomes the car you drive until the next
## results (end_trial gives your own back).
static func try_car(id: String) -> void:
	var g := _g()
	if str(g.get("trial", "")) == "":
		g.trialPrev = str(Settings.data.get("lastCar", ""))
	g.trial = id
	drive(id)
	Progression.save()

static func trial() -> String:
	return str(_g().get("trial", ""))

## After a race: the car on trial goes back, your own comes back.
static func end_trial() -> void:
	var g := _g()
	if str(g.get("trial", "")) == "":
		return
	if str(Settings.data.get("lastCar", "")) == str(g.trial):
		var back := str(g.get("trialPrev", ""))
		if CarsDb.by_id(back).is_empty():
			Settings.data.lastCar = back
			Settings.save()
		else:
			drive(back)
	g.trial = ""
	Progression.save()

static func owned() -> Array:
	return (_g().owned as Array).duplicate()

static func price(id: String) -> int:
	return PRICE[rarity(id)]

static func blueprints(id: String) -> int:
	return int((_g().bp as Dictionary).get(id, 0))

static func blueprints_needed(id: String) -> int:
	return BLUEPRINTS[rarity(id)]

## Credits for a car: false when it is yours already or the credits are short.
static func buy(id: String) -> bool:
	if owns(id) or Progression.credits() < price(id):
		return false
	Progression.together(func() -> void:
		Progression.add_credits(-price(id))
		_unlock(id))
	return true

## Blueprints for a car; it unlocks when they reach its number. Returns true when that unlocked it.
static func add_blueprints(id: String, n: int) -> bool:
	if owns(id) or n <= 0:
		return false
	var bp: Dictionary = _g().bp
	bp[id] = int(bp.get(id, 0)) + n
	if int(bp[id]) >= blueprints_needed(id):
		_unlock(id)
		return true
	Progression.save()
	return false

static func _unlock(id: String) -> void:
	var g := _g()
	if not (g.owned as Array).has(id):
		(g.owned as Array).append(id)
	(g.bp as Dictionary).erase(id)
	if g.goal == id:
		g.goal = ""
	# on trial until now: it is yours, so the next results do not give the car before it back (end_trial)
	if str(g.get("trial", "")) == id:
		g.trial = ""
	Progression.save()

## Unlocked but not yet shown in the full-screen reveal (MobileCars.reveal); shown once.
static func unrevealed() -> Array:
	var g := _g()
	return (g.owned as Array).filter(func(id: String) -> bool: return not (g.revealed as Array).has(id))

static func mark_revealed(id: String) -> void:
	var g := _g()
	if not (g.revealed as Array).has(id):
		(g.revealed as Array).append(id)
		Progression.save()

## The car the blueprints of chests and bonuses go to: the one the player chose, else the locked car closest to done.
static func goal() -> String:
	var g := _g()
	if str(g.goal) != "" and not owns(str(g.goal)):
		return str(g.goal)
	var best := ""
	var best_left := 1 << 30
	for c: Dictionary in CarsDb.selectable():
		if owns(c.id):
			continue
		var left := blueprints_needed(c.id) - blueprints(c.id)
		if left < best_left:
			best_left = left
			best = c.id
	return best

static func set_goal(id: String) -> void:
	_g().goal = id
	Progression.save()

## Blueprints for the goal car (chests, the free bonus): [car id, n, unlocked] or [] when every car is owned.
static func grant_goal(n: int) -> Array:
	var id := goal()
	if id == "":
		return []
	return [id, n, add_blueprints(id, n)]

# ----------------------------------------------------------------- stats ---

## A car's stats as the references show them: top speed (km/h), power-to-weight (hp a tonne), downforce (the aero
## area, m²), braking (the brakes' torque a tonne, kN·m/t), and the rating PR they add up to (about 600 for a GT3).
static func stats(c: Dictionary) -> Dictionary:
	var s: Dictionary = c.get("specs", {})
	var mass := maxf(1.0, float(s.get("massKg", 1400.0)))
	var hp_t := float(s.get("powerKw", 380.0)) * 1.341 / mass * 1000.0
	var top := float(s.get("topSpeedKmh", 280.0))
	var df := float(s.get("downforceArea", 3.0))
	var brake := float(s.get("brakeTorqueNm", 13000.0)) / mass
	var pr := roundi(hp_t * 0.65 + top * 0.5 + df * 40.0 + brake * 10.0)
	return {"top": top, "hpT": hp_t, "downforce": df, "brake": brake, "pr": pr}

## A stat's share of the line-up's range (0..1), for its bar: the slowest car of the line-up a third, the best full.
static func stat_share(key: String, value: float) -> float:
	var lo := INF
	var hi := -INF
	for c: Dictionary in CarsDb.selectable():
		var v: float = stats(c)[key]
		lo = minf(lo, v)
		hi = maxf(hi, v)
	if hi - lo < 1e-6:
		return 1.0
	return 0.35 + 0.65 * clampf((value - lo) / (hi - lo), 0.0, 1.0)

# -------------------------------------------------------------- upgrades ---
# Performance parts (decision A: the single-player career only; references 013-016, 048-054). Each part has stages;
# a stage costs credits (or one ad, a few a day) and raises the car's rating. They change the car's specs only in a
# career race (Progression's event: RaceSession applies apply_upgrades); online, quick races and the PC menu drive the
# car as it comes.

## [id, name, PR a stage, what a stage does]
const PARTS := [
	["engine", "Engine", 3, "+1.2 % torque"],
	["turbo", "Turbo", 2, "+0.8 % torque"],
	["gearbox", "Gearbox", 1, "4 ms quicker shifts"],
	["weight", "Weight", 2, "−0.8 % mass"],
	["tyres", "Tyres", 3, "+0.6 % grip"],
]
const MAX_STAGE := 5
## A stage's credits: this times the stage, times the rarity's factor.
const STAGE_CREDITS := 8000
const RARITY_FACTOR := {"common": 1.0, "rare": 1.5, "epic": 2.0, "legendary": 3.0}
## Stages bought with an ad (the references' "PLAY AD or 20,000"), a day.
const AD_STAGES_DAY := 2

static func stage(id: String, part: String) -> int:
	var u: Dictionary = (_g().get("upg", {}) as Dictionary).get(id, {})
	return int(u.get(part, 0))

static func stage_cost(id: String, part: String) -> int:
	return roundi(STAGE_CREDITS * (stage(id, part) + 1) * float(RARITY_FACTOR[rarity(id)]))

## The rating the parts add (on top of stats().pr).
static func upgrade_pr(id: String) -> int:
	var n := 0
	for p: Array in PARTS:
		n += stage(id, p[0]) * int(p[2])
	return n

## 0..3 stars: how far the car is upgraded (shown on its cards).
static func stars(id: String) -> int:
	var total := 0
	for p: Array in PARTS:
		total += stage(id, p[0])
	return mini(3, total * 3 / (PARTS.size() * MAX_STAGE))

## One stage of a part; `by_ad`: paid with an ad (AD_STAGES_DAY a day), else with credits. False when it cannot.
static func upgrade(id: String, part: String, by_ad: bool = false) -> bool:
	return Progression.together(_upgrade.bind(id, part, by_ad))

static func _upgrade(id: String, part: String, by_ad: bool) -> bool:
	if not owns(id) or not upgradable(id) or stage(id, part) >= MAX_STAGE:
		return false
	var g := _g()
	if by_ad:
		if ad_stages_left() <= 0:
			return false
		var day := Progression.today()
		if str(g.get("adDay", "")) != day:
			g.adDay = day
			g.adStages = 0
		g.adStages = int(g.get("adStages", 0)) + 1
	else:
		var cost := stage_cost(id, part)
		if Progression.credits() < cost:
			return false
		Progression.add_credits(-cost)
	if not g.has("upg"):
		g.upg = {}
	var u: Dictionary = (g.upg as Dictionary).get(id, {})
	u[part] = int(u.get(part, 0)) + 1
	g.upg[id] = u
	Progression.save()
	return true

## A stage of some part the credits can pay for now (the home's Cars tab shows a dot).
static func can_upgrade(id: String) -> bool:
	if not owns(id) or not upgradable(id):
		return false
	for p: Array in PARTS:
		if stage(id, p[0]) < MAX_STAGE and stage_cost(id, p[0]) <= Progression.credits():
			return true
	return false

static func ad_stages_left() -> int:
	var g := _g()
	if str(g.get("adDay", "")) != Progression.today():
		return AD_STAGES_DAY
	return maxi(0, AD_STAGES_DAY - int(g.get("adStages", 0)))

## The classes whose cars take parts (reports/Mobile racing career and car classes.md: open upgrades are the road
## classes'; GT3 and GT4 run them too, under Balance of Performance; one-make, spec and prototype cars race as built:
## a 30-45 ms racing gearbox has nothing left to give).
const UPGRADE_CLASSES := ["road_hatch", "road_sports", "road_muscle", "road_super", "gt4", "gt3"]

## Can this car take parts?
static func upgradable(id: String) -> bool:
	return UPGRADE_CLASSES.has(CarsDb.class_of(id))

## The parts' effect on a car's specs (a copy, as CarSetup.apply_setup gives): torque, shifts, mass, grip.
static func apply_upgrades(tuned: Dictionary) -> Dictionary:
	var id := str(tuned.get("id", ""))
	if id == "" or upgrade_pr(id) == 0 or not upgradable(id):
		return tuned
	var out := tuned.duplicate(true)
	var s: Dictionary = out.specs
	var torque := 1.0 + 0.012 * stage(id, "engine") + 0.008 * stage(id, "turbo")
	var curve: Array = []
	for pt: Array in s.torqueCurve:
		curve.append([pt[0], float(pt[1]) * torque])
	s.torqueCurve = curve
	s.powerKw = float(s.powerKw) * torque
	s.shiftTimeMs = maxf(30.0, float(s.shiftTimeMs) - 4.0 * stage(id, "gearbox"))
	s.massKg = float(s.massKg) * (1.0 - 0.008 * stage(id, "weight"))
	s.tyreGrip = float(s.tyreGrip) * (1.0 + 0.006 * stage(id, "tyres"))
	return out
