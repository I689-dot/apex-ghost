extends Node
## A purchase or a reward is all or nothing when the app is killed in the middle of it (the audit, A-ECON-4): every
## one of them is stopped after each file it writes (JsonFile.writes_left), then the app "starts again" from the files:
## the credits and what they paid for (or the reward and its claim) are both there or both not, never one without the
## other; the repair itself may be killed too, and a second start changes nothing more. Also: saves from before the
## running total, a lost or an older file. Writes user://career.json and progression.json: run through gd.sh.
##   tools/godot/gd.sh tests/purchase_test.gd

const START := 1000000
const CAR := "mercedes_amg_gt3_evo"
## (more files than any purchase writes: a run that is not cut)
const MAX_WRITES := 40
var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	if OS.get_environment("XDG_DATA_HOME") == "" and OS.get_name() == "Linux":
		print("FAIL run through tools/godot/gd.sh (it writes the career)")
		get_tree().quit(1)
		return
	_run.call_deferred()

## The app closed and opened again: everything read from the files.
func _restart() -> void:
	JsonFile.writes_left = -1
	Progression.reset_cache()
	Progression.data()

## A player with credits and something to claim of each kind, saved.
func _player() -> void:
	JsonFile.writes_left = -1
	JsonFile.remove(Progression.SAVE_PATH)
	JsonFile.remove(CareerData.SAVE_PATH)
	Progression.reset_cache()
	var d := Progression.data()
	Garage.set_goal("2024_porsche_992_gt3_r")
	d.passXp = Progression.PASS_TIER_XP * 3
	d.chests = 1
	for g: Dictionary in (d.contracts as Array) + (d.weekly as Array):
		g.progress = g.target
	d.cups = {"rookie_cup": [3, 3, 0]}
	d.event = {"cup": "rookie_cup", "race": 2, "at": Progression.now()}
	Shop._s()
	var c := CareerData.load_career()
	c.coins = START
	CareerData.save_career(c)
	Progression.add_credits(0)
	Progression.save()

## Everything the progression keeps, but its account of the credits (compared by the balance).
func _things() -> String:
	var d := Progression.data().duplicate(true)
	d.erase("creditsTotal")
	# (the same numbers whether they come from a save, as floats, or not)
	return JSON.stringify(JSON.parse_string(JSON.stringify(d)))

## Each thing that pays or charges: what it does, returning the credits it is to change the balance by.
func _deals() -> Dictionary:
	return {
		"a car for credits": func() -> int: return -Garage.price(CAR) if Garage.buy(CAR) else 0,
		"a part for credits": func() -> int:
			var cost := Garage.stage_cost(Garage.STARTERS[0], "engine")
			return -cost if Garage.upgrade(Garage.STARTERS[0], "engine") else 0,
		"a part for an ad": func() -> int: return 0 if Garage.upgrade(Garage.STARTERS[0], "turbo", true) else 1,
		"the blueprints that unlock a car": func() -> int: return 0 if Garage.add_blueprints(CAR, Garage.blueprints_needed(CAR)) else 1,
		"a pass tier": func() -> int: return int(Progression.claim_pass(1, false)[1]),
		"a daily goal": func() -> int: return int(Progression.claim_contract(0)[0]),
		"a weekly goal": func() -> int: return int(Progression.claim_weekly(0)[0]),
		"the login reward": func() -> int:
			Progression.claim_login()
			return int(Progression.LOGIN[0][1]),
		"a chest": func() -> int: return int(Progression.open_chest()[0]),
		"the free bonus": func() -> int: return int(Progression.claim_free_bonus()[0]),
		"the day's gift": func() -> int: return 5000 if not Shop.claim_gift().is_empty() else 0,
		"a step of the ad relay": func() -> int:
			Shop.ladder_watched()
			return int(Shop.LADDER[0][1][1]),
		"a cup race, its stars and both cup prizes": func() -> int:
			var r := Progression.score_event(1, 8)
			return int(r.credits) + int(r.cupDone),
		"a race's rewards as the results give them": func() -> int:
			var app := App.new()
			app.pending_race = {"trackId": "nurburgring_gp_2022"}
			var s := {"kind": "race", "position": 1, "field": 8, "start": 5, "laps": 2, "cleanLaps": 2, "km": 10.0}
			var got: Dictionary = Progression.together(app._score_progression.bind({"kind": "race", "rows": []}, s, {"overtake": 700}))
			app.free()
			return 700 + int(got.event.credits) + int(got.event.cupDone),
	}

func _run() -> void:
	var deals := _deals()
	for what: String in deals:
		_cut(what, deals[what])
	_killed_repair()
	_free_packs()
	_old_saves()
	_lost_files()
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)

## The deal stopped after 0, 1, 2... files until it runs whole.
func _cut(what: String, deal: Callable) -> void:
	var bad: Array = []
	var writes := 0
	for cut in MAX_WRITES:
		_player()
		var before := _things()
		JsonFile.writes_left = cut
		var delta: int = deal.call()
		var whole := JsonFile.writes_left > 0
		var after := _things()
		_restart()
		# killed again as it puts things right, then started twice more
		Progression.reset_cache()
		JsonFile.writes_left = cut % 2
		Progression.data()
		for again in 2:
			_restart()
			var credits := Progression.credits()
			var things := _things()
			var none := credits == START and things == before
			var all := credits == START + delta and things == after
			if not all and (whole or not none):
				bad.append("after %d file(s): %+d credits, %s" % [cut, credits - START, "got it" if things == after else ("got nothing" if things == before else "got a part of it")])
				break
		if whole:
			break
		writes = cut
	_ok(bad.is_empty() and writes > 0 and writes < MAX_WRITES, "%s: whole or not at all, killed after any of its %d files %s" % [what, writes, bad])

## The repair killed half-way: the deal's first file only, then starts that can write nothing, one file, everything.
func _killed_repair() -> void:
	_player()
	JsonFile.writes_left = 1
	var bought := Garage.buy(CAR)
	for writes: int in [0, 0, 1, -1]:
		Progression.reset_cache()
		JsonFile.writes_left = writes
		Progression.data()
	_restart()
	_ok(bought and Garage.owns(CAR) == (Progression.credits() == START - Garage.price(CAR)) and Progression.credits() in [START, START - Garage.price(CAR)], "killed in the repair as well: charged once for the car (%d credits, car %s)" % [Progression.credits(), Garage.owns(CAR)])
	# and the next deal starts from there
	var was := Progression.credits()
	_ok(Garage.upgrade(Garage.STARTERS[0], "engine") and Progression.credits() == was - 8000, "the next purchase takes its own price only")
	_restart()
	_ok(Progression.credits() == was - 8000 and Garage.stage(Garage.STARTERS[0], "engine") == 1, "and is kept")

## The free packs draw at random: many of them, each killed after its first file.
func _free_packs() -> void:
	var bad := 0
	for i in 40:
		_player()
		var left := Shop.free_packs_left()
		var before := _things()
		JsonFile.writes_left = 1
		Shop.open_free_pack()
		var after := _things()
		var credits := Progression.credits()
		_restart()
		var none := _things() == before and Progression.credits() == START
		if not none and not (_things() == after and Progression.credits() == credits and Shop.free_packs_left() == left - 1):
			bad += 1
	_ok(bad == 0, "40 free packs killed after their first file: %d of them used up or paid by halves" % bad)

## Saves from before the running total (2026-12-19): the balance is as it was, nothing is paid or charged on reading.
func _old_saves() -> void:
	JsonFile.remove(Progression.SAVE_PATH)
	JsonFile.remove(CareerData.SAVE_PATH)
	JsonFile.write(CareerData.SAVE_PATH, {"xp": 1200, "coins": 98765.0, "races": 4})
	JsonFile.write(Progression.SAVE_PATH, {"passXp": 900.0, "garage": {"owned": ["ford_mustang_gt3"], "bp": {}, "revealed": ["ford_mustang_gt3"], "goal": ""}})
	_restart()
	_ok(Progression.credits() == 98765 and Garage.owned() == ["ford_mustang_gt3"], "an older save: its balance and cars (%d)" % Progression.credits())
	# its first purchase ever, killed after each file
	var bad: Array = []
	for cut in 5:
		JsonFile.remove(Progression.SAVE_PATH)
		JsonFile.remove(CareerData.SAVE_PATH)
		JsonFile.write(CareerData.SAVE_PATH, {"xp": 1200, "coins": 98765.0, "races": 4})
		JsonFile.write(Progression.SAVE_PATH, {"passXp": 900.0, "garage": {"owned": ["ford_mustang_gt3"], "bp": {}, "revealed": ["ford_mustang_gt3"], "goal": ""}})
		Progression.reset_cache()
		JsonFile.writes_left = cut
		var bought := Garage.buy(CAR)
		_restart()
		if not bought or Progression.credits() != (98765 - Garage.price(CAR) if Garage.owns(CAR) else 98765):
			bad.append("%d files: %d credits, car %s" % [cut, Progression.credits(), Garage.owns(CAR)])
	_ok(bad.is_empty(), "an older save's first purchase, killed after any file %s" % [bad])

## One of the two files gone (or read from its backup): no credits made or taken by the other's account of them.
func _lost_files() -> void:
	_player()
	Garage.buy(CAR)
	var left := Progression.credits()
	JsonFile.remove(Progression.SAVE_PATH)
	_restart()
	_ok(Progression.credits() == left, "the progression lost: the balance stays (%d)" % Progression.credits())
	_player()
	Garage.buy(CAR)
	JsonFile.remove(CareerData.SAVE_PATH)
	_restart()
	_ok(Progression.credits() == int(CareerData._start().coins), "the career lost: a new one's balance (%d)" % Progression.credits())
	_player()
	Garage.buy(CAR)
	var f := FileAccess.open(Progression.SAVE_PATH, FileAccess.WRITE)
	f.store_string("{\"garage\": {\"own")
	f.close()
	_restart()
	_ok(Progression.credits() == (START - Garage.price(CAR) if Garage.owns(CAR) else START), "the progression read from its backup: the car (%s) and its price agree (%d credits)" % [Garage.owns(CAR), Progression.credits()])
