class_name Progression
extends RefCounted
## The mobile layout's progression (the user, 2026-11-20: a phone UI after RESOURCES/UI-MOBILE-REFERENCE, a free-to-play
## racing game's: career cups, a season pass, daily contracts and rewards with ads). Kept on this device
## (user://progression.json), beside the career (CareerData: XP, licence, credits) whose credits it pays into.
##
##  - Career cups: a ladder of cups by class (CUPS), each a few races; a race gives trophies by the finishing place (3 a
##    win, 2 a podium, 1 a top-6 finish), its best kept. A cup opens at a total number of trophies.
##  - Season pass: XP from every offline session; a tier every PASS_TIER_XP; each tier a free reward and a premium one
##    (the premium track is a store preview: no payments, StoreScreen).
##  - Contracts: three a day, the same for everyone that day (seeded by the date), progressed by offline sessions.
##  - Daily wins: a chest a win, up to DAILY_WINS a day.
##  - Ads: placeholders (MobileAds): the free bonus every FREE_BONUS_S, double rewards after a race, an interstitial
##    every few races. No ad network is set up.

const SAVE_PATH := "user://progression.json"
const PASS_TIERS := 30
const PASS_TIER_XP := 400
const PASS_SEASON_DAYS := 42
const DAILY_WINS := 6
const FREE_BONUS_S := 4 * 3600
## Races between two interstitial placeholders (never after a race the player doubled with a rewarded ad).
const INTERSTITIAL_EVERY := 3

## [id, class (licence letter), name, races: [trackId, laps, bots, AI difficulty], trophies needed, credits a trophy]
const CUPS := [
	# (the Rookie Cup on circuits in the app: a new driver's first rival race needs no download; its third race was
	# Silverstone, a track pack, before 2026-11-24. The short Nürburgring and the 24h layout left the game on
	# 2026-12-22: Valle Serena and a longer GP race take their places, each cup keeping its races and stars)
	["rookie_cup", "R", "Rookie Cup", [["zandvoort", 3, 7, 0.88], ["valle_serena", 3, 7, 0.9], ["nurburgring_gp_2022", 2, 7, 0.9]], 0, 1500],
	["d_trophy", "D", "Class D Trophy", [["barcelona", 3, 9, 0.92], ["spa", 2, 9, 0.92], ["zandvoort", 4, 9, 0.93], ["shanghai", 2, 9, 0.93]], 6, 2000],
	["c_series", "C", "Class C Series", [["nurburgring_gp_2022", 3, 9, 0.95], ["silverstone", 3, 9, 0.95], ["barcelona", 4, 9, 0.96], ["spa", 3, 9, 0.96]], 16, 2600],
	["b_grand_prix", "B", "Class B Grand Prix", [["shanghai", 3, 11, 0.98], ["zandvoort", 5, 11, 0.98], ["spa", 3, 11, 0.99], ["silverstone", 4, 11, 0.99], ["nurburgring_gp_2022", 4, 11, 1.0]], 30, 3400],
	["a_masters", "A", "Class A Masters", [["spa", 4, 11, 1.02], ["barcelona", 5, 11, 1.02], ["shanghai", 4, 11, 1.03], ["silverstone", 5, 11, 1.04], ["nurburgring_gp_2022", 5, 11, 1.05]], 48, 4400],
	["pro_endurance", "P", "Pro Endurance", [["nurburgring_gp_2022", 8, 11, 1.05], ["spa", 8, 11, 1.06], ["silverstone", 8, 11, 1.06]], 66, 6000],
]

## The career's chapters are its cups; each has a rival, met in its last race (references 080-084: "Beat Zeke"). Beating
## the rival there opens the next cup at once, whatever its trophies. Invented names (the game carries no real ones).
const BOSSES := {
	"rookie_cup": "Nico Varga", "d_trophy": "Elena Roux", "c_series": "Dario Castell",
	"b_grand_prix": "Ingrid Solheim", "a_masters": "Ken Arata", "pro_endurance": "Viktor Hale",
}
## The car rarities a cup takes (the user, 2026-12-01: "car classes per cup, so different cars get used through the
## career"); empty: any. A new driver's two starters are Common; Class C asks for a Rare (blueprints, credits, or one
## race on trial).
const CUP_CLASSES := {
	"rookie_cup": ["common"], "d_trophy": ["common", "rare"], "c_series": ["rare"], "b_grand_prix": ["rare", "epic"],
	"a_masters": ["epic", "legendary"], "pro_endurance": [],
}

## A cup's prizes beyond its trophies' credits (the user, 2026-12-01: "each cup shows what it gives ... a celebration
## when a cup is completed"): [credits when every race has a trophy, blueprints (for the goal car) when every race has
## three], each given once.
const CUP_PRIZE := {
	"rookie_cup": [8000, 10], "d_trophy": [12000, 15], "c_series": [18000, 20], "b_grand_prix": [26000, 25],
	"a_masters": [36000, 30], "pro_endurance": [50000, 40],
}

## Every race of the cup with a trophy / with three.
static func cup_done(id: String) -> bool:
	return cup_results(id).all(func(t: int) -> bool: return t >= 1)

static func cup_full(id: String) -> bool:
	return cup_results(id).all(func(t: int) -> bool: return t >= 3)

## A cup's prize given already ("done" or "full").
static func cup_prize_given(id: String, kind: String) -> bool:
	return bool((data().get("cupPrize", {}) as Dictionary).get(id, {}).get(kind, false))

## The trophies' credits a cup can pay in all (three a race).
static func cup_max_credits(id: String) -> int:
	var c := cup(id)
	return int(c[5]) * 3 * (c[3] as Array).size()

## The cup's prizes now due, given and recorded: {done: credits} and / or {full: [car, n, unlocked]} (Garage.grant_goal).
static func _give_cup_prizes(id: String) -> Dictionary:
	var out := {}
	var d := data()
	if not d.has("cupPrize"):
		d.cupPrize = {}
	var given: Dictionary = (d.cupPrize as Dictionary).get(id, {})
	if cup_done(id) and not bool(given.get("done", false)):
		given.done = true
		add_credits(int(CUP_PRIZE[id][0]))
		out.done = int(CUP_PRIZE[id][0])
	if cup_full(id) and not bool(given.get("full", false)):
		given.full = true
		out.full = Garage.grant_goal(int(CUP_PRIZE[id][1]))
	d.cupPrize[id] = given
	return out

static func cup_classes(id: String) -> Array:
	return CUP_CLASSES.get(id, [])

## Can this car race this cup (its rarity in the cup's classes)?
static func car_fits(cup_id: String, car_id: String) -> bool:
	# (every cup so far is a GT3 one, and its bots drive your car's class: a hot hatch turned it into a hot hatch race)
	if CarsDb.class_of(car_id) != "gt3":
		return false
	var cls := cup_classes(cup_id)
	return cls.is_empty() or cls.has(Garage.rarity(car_id))

## The rivals' country (its flag), helmet colours (assets_static/ui/rewards/helmet_<cup>.png, tests/reward_icons.gd)
## and what they say before their race and once beaten (phone polish item 27: the rival introductions, reference 080).
const RIVALS := {
	"rookie_cup": {"cc": "hu", "colour": "c8102e", "accent": "f2f2f2", "line": "Rookies are cute. Just stay out of my mirrors.", "beaten": "Beginner's luck. It won't happen twice."},
	"d_trophy": {"cc": "fr", "colour": "1f4fbf", "accent": "f2f2f2", "line": "I have seen faster pit crews than you.", "beaten": "Fine. You can drive. A little."},
	"c_series": {"cc": "it", "colour": "1b8a3c", "accent": "f2a11b", "line": "Class C is not a playground. Brake late or go home.", "beaten": "Bravo. Now the real season starts."},
	"b_grand_prix": {"cc": "no", "colour": "f2f2f2", "accent": "c8102e", "line": "Ice in my veins. Nothing in your tank.", "beaten": "Cold, clean, fast. I respect that."},
	"a_masters": {"cc": "jp", "colour": "141414", "accent": "e0b020", "line": "Precision beats noise. Every lap, every corner.", "beaten": "A perfect race. Mine was not."},
	"pro_endurance": {"cc": "gb", "colour": "5b2a86", "accent": "c9ccd2", "line": "Endurance is about who breaks first. It won't be me.", "beaten": "You outlasted me. The crown is yours."},
}

## The car rating (Garage PR, parts included) a cup is meant for (reference 091's recommended rank).
const RECOMMENDED_PR := {"rookie_cup": 590, "d_trophy": 600, "c_series": 610, "b_grand_prix": 622, "a_masters": 635, "pro_endurance": 650}
## The three stars of a race (they are the trophies: 1 a top six, 2 a podium, 3 a win or a podium without an incident).
const STAR_TEXT := ["Finish in the top 6", "Finish on the podium", "Win, or a clean podium"]

## Contract kinds: [kind, text (with {n}), target range [lo, hi], credits, pass XP]
const CONTRACTS := [
	["finish", "Finish {n} races", [2, 3], 3000, 120],
	["win", "Win {n} races", [1, 1], 4000, 160],
	["podium", "Finish {n} races on the podium", [1, 2], 3500, 140],
	["clean", "Drive {n} clean laps", [4, 8], 2500, 100],
	["km", "Drive {n} km", [20, 40], 2500, 100],
	["overtakes", "Gain {n} places in races", [3, 6], 3000, 120],
]

## The same texts for a target of one.
const CONTRACT_ONE := {"finish": "Finish a race", "win": "Win a race", "podium": "Finish a race on the podium", "clean": "Drive a clean lap", "overtakes": "Gain a place in a race"}

## Daily goals a day (5 of the CONTRACTS kinds; 3 before 2026-11-24), each also BLUEPRINTS_GOAL blueprints for the goal
## car (Garage.goal: references 078, "complete daily goals to get blueprints for this car").
const DAILY_GOALS := 5
const BLUEPRINTS_GOAL := 2
## Weekly goals: [kind, target, credits, pass XP, blueprints]; the same every week, progressed by the same sessions.
const WEEKLY := [
	["finish", 12, 40000, 400, 6],
	["win", 4, 50000, 500, 8],
	["clean", 30, 30000, 300, 6],
]
## The 7-day login calendar (reference 055): a reward a day the game is opened, the seventh the big one; a missed day
## does not start it again.
const LOGIN := [["credits", 5000], ["blueprints", 2], ["credits", 10000], ["passXp", 250], ["blueprints", 4], ["credits", 25000], ["blueprints", 10]]

## The pass's rewards: [kind, amount] by tier (1-based); premium doubles credits and adds paint and pass XP boosts.
static func pass_reward(tier: int, premium: bool) -> Array:
	if premium:
		if tier % 5 == 0:
			return ["paint", tier / 5]
		return ["credits", 4000 + tier * 300]
	if tier % 10 == 0:
		return ["coins", 50]
	return ["credits", 1500 + tier * 150]

static var _data: Dictionary = {}
## Tests: nothing written (the progression stays in memory, credits counted in it, not paid into the career).
static var dry := false
## How deep in together() the code is: save() waits for its end, and whether one was asked for.
static var _together := 0
static var _save_due := false

static func _start() -> Dictionary:
	return {
		"cups": {}, "passXp": 0, "passSeason": _season_index(), "passClaimed": {"free": [], "premium": []}, "passPremium": false,
		"contractsDay": "", "contracts": [], "winsDay": "", "wins": 0, "chests": 0,
		"freeBonusAt": 0, "racesSinceAd": 0, "rated": false, "ratePromptAt": 0, "event": {},
		"login": {"streak": 0, "last": ""}, "weekIndex": -1, "weekly": [], "carUse": {},
	}

static func data() -> Dictionary:
	if _data.is_empty():
		_data = _start()
		if not dry:
			_data.merge(JsonFile.read(SAVE_PATH), true)
		# a new pass season: its XP and claims start again
		if int(_data.passSeason) != _season_index():
			_data.passSeason = _season_index()
			_data.passXp = 0
			_data.passClaimed = {"free": [], "premium": []}
		_daily()
		if not dry:
			# a save from before the total, or a new one beside an older career: nothing owed either way
			if not _data.has("creditsTotal"):
				_data.creditsTotal = int(CareerData.load_career().get("creditsTaken", 0))
			_settle_credits()
	return _data

static func save() -> void:
	if dry:
		return
	if _together > 0:
		_save_due = true
		return
	JsonFile.write(SAVE_PATH, _data)
	_settle_credits()

## A purchase or a reward with everything it changes, saved as one: the saves asked for inside wait for its end, so
## the file never holds a part of it (a goal's credits without its claim: it paid again after the app was killed).
## Use it for whatever changes more than one thing; returns what `change` returns.
static func together(change: Callable) -> Variant:
	_together += 1
	var out: Variant = change.call()
	_together -= 1
	if _together == 0 and _save_due:
		_save_due = false
		save()
	return out

## Tests: forget what is in memory (the next data() reads the file again).
static func reset_cache() -> void:
	_data = {}

static func now() -> int:
	return int(Time.get_unix_time_from_system())

static func today() -> String:
	return Time.get_date_string_from_system(true)

# ------------------------------------------------------------------ cups ---

static func cup(id: String) -> Array:
	for c: Array in CUPS:
		if c[0] == id:
			return c
	return []

## The best trophies of each race of a cup (0..3 each).
static func cup_results(id: String) -> Array:
	var d := data()
	var c := cup(id)
	var r: Array = (d.cups.get(id, []) as Array).duplicate()
	while r.size() < (c[3] as Array).size():
		r.append(0)
	return r

static func cup_trophies(id: String) -> int:
	var n := 0
	for t: int in cup_results(id):
		n += int(t)
	return n

static func total_trophies() -> int:
	var n := 0
	for c: Array in CUPS:
		n += cup_trophies(c[0])
	return n

static func cup_open(id: String) -> bool:
	if total_trophies() >= int(cup(id)[4]):
		return true
	# the previous cup's rival beaten
	for i in range(1, CUPS.size()):
		if CUPS[i][0] == id:
			return bool((data().get("bosses", {}) as Dictionary).get(CUPS[i - 1][0], false))
	return false

## The career race to drive next: [cup id, race]: in the first open cup whose rival is unbeaten, the first race without
## a star, else the one with the fewest.
static func next_race() -> Array:
	var id := str(CUPS[0][0])
	for c: Array in CUPS:
		if cup_open(str(c[0])):
			id = str(c[0])
			if not boss_beaten(id):
				break
	var best := 0
	var res := cup_results(id)
	for i in res.size():
		if int(res[i]) < int(res[best]):
			best = i
	return [id, best]

## The rival of a cup race: their name in its last race, else "".
static func boss_of(cup_id: String, race: int) -> String:
	var c := cup(cup_id)
	if c.is_empty() or race != (c[3] as Array).size() - 1:
		return ""
	return str(BOSSES.get(cup_id, ""))

static func boss_beaten(cup_id: String) -> bool:
	return bool((data().get("bosses", {}) as Dictionary).get(cup_id, false))

## The rival race's result: beaten when you finished ahead of them.
static func record_boss(cup_id: String, beaten: bool) -> void:
	if not beaten:
		return
	if not data().has("bosses"):
		data().bosses = {}
	data().bosses[cup_id] = true
	save()

## The boss of the career race being driven ("" for none).
static func current_boss() -> String:
	var ev: Dictionary = data().event
	if ev.is_empty() or str(ev.get("cup", "")) == "weekly":
		return ""
	return boss_of(str(ev.cup), int(ev.get("race", 0)))

static func trophies_for(position: int, field: int) -> int:
	if position <= 0:
		return 0
	if position == 1:
		return 3
	if position <= 3:
		return 2
	return 1 if position <= mini(6, maxi(1, field)) else 0

## A cup race being driven (set when it starts, read when the results come).
static func set_event(cup_id: String, race: int) -> void:
	data().event = {"cup": cup_id, "race": race, "at": now()}
	save()

static func clear_event() -> void:
	data().event = {}
	save()

## A cup race of the career being driven now (not the week's featured race): Garage's parts apply.
static func career_race_active() -> bool:
	var ev: Dictionary = data().event
	return not ev.is_empty() and str(ev.get("cup", "")) != "weekly" and now() - int(ev.get("at", 0)) < 3 * 3600

## A finished cup race: its trophies (the best kept) and credits for the new ones. {trophies, gained, credits}
static func score_event(position: int, field: int, s: Dictionary = {}) -> Dictionary:
	return together(_score_event.bind(position, field, s))

static func _score_event(position: int, field: int, s: Dictionary) -> Dictionary:
	var d := data()
	var ev: Dictionary = d.event
	if ev.is_empty():
		return {}
	var id: String = ev.cup
	# the week's featured race: double credits for its place, no cup to record it in
	if id == "weekly":
		var t := trophies_for(position, field)
		var cr := t * 2 * 2000
		if cr > 0:
			add_credits(cr)
		d.event = {}
		save()
		return {"trophies": t, "gained": t, "credits": cr, "cup": id, "race": 0, "weekly": true}
	var r := cup_results(id)
	var i: int = ev.race
	var got := trophies_for(position, field)
	# the third star: a win, or a podium without an incident (the session's count, when given)
	if got == 2 and int(s.get("incidents", -1)) == 0:
		got = 3
	var gained := maxi(0, got - int(r[i]))
	r[i] = maxi(int(r[i]), got)
	d.cups[id] = r
	var credits := gained * int(cup(id)[5])
	if credits > 0:
		add_credits(credits)
	d.event = {}
	# the cup completed or fully starred by this race: its prizes (the keys only when given)
	var out := {"trophies": got, "gained": gained, "credits": credits, "cup": id, "race": i}
	var prizes := _give_cup_prizes(id) if gained > 0 else {}
	if prizes.has("done"):
		out.cupDone = prizes.done
	if prizes.has("full"):
		out.cupFull = prizes.full
	save()
	return out

# ------------------------------------------------------------------ pass ---

static func _season_index() -> int:
	return int(Time.get_unix_time_from_system() / (PASS_SEASON_DAYS * 86400.0))

static func pass_season_left_s() -> int:
	return int((_season_index() + 1) * PASS_SEASON_DAYS * 86400 - Time.get_unix_time_from_system())

static func pass_tier() -> int:
	return mini(PASS_TIERS, int(data().passXp) / PASS_TIER_XP)

static func pass_into() -> int:
	return int(data().passXp) % PASS_TIER_XP if pass_tier() < PASS_TIERS else PASS_TIER_XP

static func add_pass_xp(xp: int) -> void:
	data().passXp = int(data().passXp) + xp
	save()

static func pass_claimable(tier: int, premium: bool) -> bool:
	var d := data()
	if tier > pass_tier() or (premium and not bool(d.passPremium)):
		return false
	return not pass_claimed(tier, premium)

## The claimed tiers come back from the save as JSON numbers (floats): Array.has(int) never found them, and every
## claimed tier could be claimed again after a restart (the audit, A-ECON-1). Compared as ints.
static func pass_claimed(tier: int, premium: bool) -> bool:
	for t: Variant in data().passClaimed["premium" if premium else "free"] as Array:
		if int(t) == tier:
			return true
	return false

## Claim a tier's reward; returns it ([kind, amount]) or [] when not claimable.
static func claim_pass(tier: int, premium: bool) -> Array:
	if not pass_claimable(tier, premium):
		return []
	var rw := pass_reward(tier, premium)
	together(func() -> void:
		(data().passClaimed["premium" if premium else "free"] as Array).append(tier)
		grant(rw)
		save())
	return rw

static func pass_unclaimed() -> int:
	var n := 0
	for t in range(1, pass_tier() + 1):
		if pass_claimable(t, false):
			n += 1
		if pass_claimable(t, true):
			n += 1
	return n

# ------------------------------------------------------------- contracts ---

static func _daily() -> void:
	var d := _data
	var day := today()
	if d.winsDay != day:
		d.winsDay = day
		d.wins = 0
	var week := int(Time.get_unix_time_from_system() / (7 * 86400.0))
	if int(d.weekIndex) != week:
		d.weekIndex = week
		d.weekly = []
		for w: Array in WEEKLY:
			d.weekly.append({"kind": w[0], "target": w[1], "progress": 0, "claimed": false})
	# today's goals stay as they are (a player updating mid-day keeps their three and their progress; the five come with
	# the next day)
	if d.contractsDay == day and not (d.contracts as Array).is_empty():
		return
	d.contractsDay = day
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(day)
	var kinds := range(CONTRACTS.size())
	var picked: Array = []
	while picked.size() < DAILY_GOALS:
		var k: int = kinds[rng.randi() % kinds.size()]
		if not picked.has(k):
			picked.append(k)
	d.contracts = []
	for k: int in picked:
		var c: Array = CONTRACTS[k]
		var n := rng.randi_range(c[2][0], c[2][1])
		d.contracts.append({"kind": c[0], "target": n, "progress": 0, "claimed": false})

static func contract_text(c: Dictionary) -> String:
	if int(c.target) == 1 and CONTRACT_ONE.has(c.kind):
		return I18n.t(CONTRACT_ONE[c.kind])
	for k: Array in CONTRACTS:
		if k[0] == c.kind:
			return I18n.t(k[1], {"n": int(c.target)})
	return ""

static func contract_reward(c: Dictionary) -> Array:
	for k: Array in CONTRACTS:
		if k[0] == c.kind:
			return [k[3], k[4]]
	return [0, 0]

## A daily goal done: its credits, pass XP and blueprints. [credits, xp, (blueprints: Garage.grant_goal)] or [].
static func claim_contract(i: int) -> Array:
	var c: Dictionary = data().contracts[i]
	if c.claimed or int(c.progress) < int(c.target):
		return []
	return _pay_goal(c, contract_reward(c), BLUEPRINTS_GOAL)

## A goal's claim with what it pays (`r`: [credits, pass XP]); returns r with the blueprints' line added.
static func _pay_goal(c: Dictionary, r: Array, blueprints: int) -> Array:
	together(func() -> void:
		c.claimed = true
		add_credits(r[0])
		add_pass_xp(r[1])
		var bp := Garage.grant_goal(blueprints)
		if not bp.is_empty():
			r.append(bp)
		save())
	return r

## A weekly goal done: [credits, xp, (blueprints)] or [].
static func claim_weekly(i: int) -> Array:
	var c: Dictionary = data().weekly[i]
	if c.claimed or int(c.progress) < int(c.target):
		return []
	var w: Array = WEEKLY[i]
	return _pay_goal(c, [w[2], w[3]], int(w[4]))

static func weekly_left_s() -> int:
	var week := int(Time.get_unix_time_from_system() / (7 * 86400.0))
	return int((week + 1) * 7 * 86400 - Time.get_unix_time_from_system())

## Daily and weekly goals done and not claimed (their red dot).
static func goals_ready() -> int:
	var n := contracts_ready()
	for c: Dictionary in data().weekly:
		if not c.claimed and int(c.progress) >= int(c.target):
			n += 1
	return n

# ----------------------------------------------------------------- login ---

static func login_ready() -> bool:
	return str(data().login.last) != today()

## The calendar's day to claim next (0..6).
static func login_day() -> int:
	return int(data().login.streak) % LOGIN.size()

## Today's login reward: its line, or "" when claimed today.
static func claim_login() -> String:
	if not login_ready():
		return ""
	var l: Dictionary = data().login
	var rw: Array = LOGIN[login_day()]
	return together(func() -> String:
		l.streak = int(l.streak) + 1
		l.last = today()
		var line := Shop.grant(rw)
		save()
		return line)

## Races driven in each car (the profile's most-driven car).
static func most_driven() -> String:
	var best := ""
	var n := 0
	for id: String in (data().carUse as Dictionary):
		if int(data().carUse[id]) > n:
			n = int(data().carUse[id])
			best = id
	return best

static func contracts_ready() -> int:
	var n := 0
	for c: Dictionary in data().contracts:
		if not c.claimed and int(c.progress) >= int(c.target):
			n += 1
	return n

# ---------------------------------------------------------- after a race ---

## An offline session's outcome (the same stats the career takes: kind, position, field, start, laps, cleanLaps, km):
## the pass XP, the contracts' progress, the day's wins. Returns {passXp, contracts: [indices advanced], chest}.
static func record_session(s: Dictionary) -> Dictionary:
	var d := data()
	_daily()
	var race: bool = s.get("kind") == "race"
	var pos := int(s.get("position", 0))
	var field := int(s.get("field", 1))
	var xp := 40 + int(s.get("laps", 0)) * 15 + int(s.get("cleanLaps", 0)) * 10
	if race and pos > 0:
		xp += 60 + maxi(0, field - pos) * 12
	var advanced: Array = []
	for i in (d.contracts as Array).size():
		if _advance(d.contracts[i], s, race, pos, field):
			advanced.append(i)
	for w: Dictionary in d.weekly:
		_advance(w, s, race, pos, field)
	if race and str(s.get("carId", "")) != "":
		d.carUse[str(s.carId)] = int((d.carUse as Dictionary).get(str(s.carId), 0)) + 1
	var chest := false
	if race and pos == 1 and field > 1 and int(d.wins) < DAILY_WINS:
		d.wins = int(d.wins) + 1
		d.chests = int(d.chests) + 1
		chest = true
	d.passXp = int(d.passXp) + xp
	if race:
		d.racesSinceAd = int(d.racesSinceAd) + 1
	save()
	return {"passXp": xp, "contracts": advanced, "chest": chest}

## A goal (daily or weekly) moved on by a session; true when it advanced.
static func _advance(c: Dictionary, s: Dictionary, race: bool, pos: int, field: int) -> bool:
	if c.claimed or int(c.progress) >= int(c.target):
		return false
	var add := 0.0
	match c.kind:
		"finish": add = 1 if race and pos > 0 else 0
		"win": add = 1 if race and pos == 1 and field > 1 else 0
		"podium": add = 1 if race and pos > 0 and pos <= 3 and field > 1 else 0
		"clean": add = int(s.get("cleanLaps", 0))
		"km": add = floorf(float(s.get("km", 0.0)))
		"overtakes": add = maxi(0, int(s.get("start", pos)) - pos) if race and pos > 0 else 0
	if add <= 0:
		return false
	c.progress = mini(int(c.target), int(c.progress) + int(add))
	return true

## A daily-wins chest: credits, pass XP and blueprints. [credits, xp, (blueprints)] or [] with none to open.
static func open_chest() -> Array:
	var d := data()
	if int(d.chests) <= 0:
		return []
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var r: Array = [rng.randi_range(4, 12) * 500, rng.randi_range(2, 5) * 40]
	together(func() -> void:
		d.chests = int(d.chests) - 1
		add_credits(r[0])
		d.passXp = int(d.passXp) + r[1]
		# blueprints for the car being collected (Garage.goal), 1 to 3
		var bp := Garage.grant_goal(rng.randi_range(1, 3))
		if not bp.is_empty():
			r.append(bp)
		save())
	return r

# ------------------------------------------------------------------- ads ---

static func free_bonus_left_s() -> int:
	return maxi(0, int(data().freeBonusAt) + FREE_BONUS_S - now())

## The free bonus (watched an ad placeholder): credits, pass XP; the next one in FREE_BONUS_S.
static func claim_free_bonus() -> Array:
	if free_bonus_left_s() > 0:
		return []
	var r: Array = [5000, 150]
	together(func() -> void:
		data().freeBonusAt = now()
		add_credits(r[0])
		data().passXp = int(data().passXp) + r[1]
		var bp := Garage.grant_goal(2)
		if not bp.is_empty():
			r.append(bp)
		save())
	return r

static func interstitial_due() -> bool:
	return int(data().racesSinceAd) >= INTERSTITIAL_EVERY

static func interstitial_shown() -> void:
	data().racesSinceAd = 0
	save()

## The rate-us prompt: after a win, once, and not again for a week if dismissed.
static func rate_prompt_due() -> bool:
	var d := data()
	return not bool(d.rated) and now() - int(d.ratePromptAt) > 7 * 86400

static func rate_prompt_answered(rated: bool) -> void:
	data().rated = rated
	data().ratePromptAt = now()
	save()

# --------------------------------------------------------------- credits ---

## Testing on a phone (the user, 2026-12-05: "give me infinite coins on my phone for testing"): the hidden setting
## devInfinite, honoured only by a debug build (never a release), shows endless credits and coins and spends none.
## The saved balances stay as they are underneath.
static func dev_infinite() -> bool:
	return OS.is_debug_build() and bool(Settings.data.get("devInfinite", false))

const DEV_CREDITS := 999999999

## Credits paid (or charged, below 0). The balance is the career's, in another file than what the credits buy, and the
## app killed between the two files took the credits and gave nothing, or paid and forgot the claim (the audit,
## A-ECON-4: Android kills apps at any time). So this file keeps the running total of everything paid and charged
## here (creditsTotal), written in the same write as the car, the part or the claim; the career keeps how much of that
## total is in its balance (creditsTaken), written in the same write as the balance. The difference is what a kill left
## undone: _settle_credits adds it at the next start, and adding it twice is not possible, as after it there is none.
static func add_credits(n: int) -> void:
	if n < 0 and dev_infinite():
		return
	if dry:
		_data.dryCredits = int(_data.get("dryCredits", 0)) + n
		return
	var d := data()
	# a career with no account of the total yet (an older save) gets it before the total moves: after a kill nobody
	# could tell whether this change is in its balance
	var c := CareerData.load_career()
	if not c.has("creditsTaken"):
		c.creditsTaken = int(d.creditsTotal)
		CareerData.save_career(c)
	d.creditsTotal = int(d.creditsTotal) + n
	save()

## What the progression paid or charged and the career's balance does not have yet.
static func _credits_owed(c: Dictionary) -> int:
	var total := int(data().creditsTotal)
	return total - int(c.get("creditsTaken", total))

## Brings the career's balance up to the progression's total (after its file is written, and at the start).
static func _settle_credits() -> void:
	var c := CareerData.load_career()
	var owed := _credits_owed(c)
	if owed == 0:
		return
	c.coins = maxi(0, int(c.coins) + owed)
	c.creditsTaken = int(data().creditsTotal)
	CareerData.save_career(c)

static func credits() -> int:
	if dev_infinite():
		return DEV_CREDITS
	if dry:
		return int(CareerData.load_career().coins)
	var c := CareerData.load_career()
	return maxi(0, int(c.coins) + _credits_owed(c))

static func grant(rw: Array) -> void:
	match rw[0]:
		"credits":
			add_credits(int(rw[1]))
		"coins":
			# store coins are the server's when signed in (only it awards them): offline / preview balance only
			if not StoreScreen.signed_in():
				StoreScreen.preview_coins += int(rw[1])
		_:
			pass

static func reward_text(rw: Array) -> String:
	match rw[0]:
		"credits":
			return I18n.t("{n} credits", {"n": StoreScreen.fmt(int(rw[1]))})
		"coins":
			return I18n.t("{n} coins", {"n": int(rw[1])})
		"paint":
			return I18n.t("Paint design #{n}", {"n": int(rw[1])})
	return ""

static func fmt_left(s: int) -> String:
	if s >= 86400:
		return "%dd %dh" % [s / 86400, (s % 86400) / 3600]
	if s >= 3600:
		return "%dh %dm" % [s / 3600, (s % 3600) / 60]
	return "%dm %ds" % [s / 60, s % 60]
