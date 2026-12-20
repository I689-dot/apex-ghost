extends Node
## The phone menus' screens as pictures, each once its animations have settled (2026-12-20, the new menu). A made-up
## progression in memory, nothing saved. SCREENS picks some (names below, comma separated), CAR the car driven.
##   APEX_TOUCH=1 APEX_UI_SCALE=1.5 APEX_MOBILE_UI=1 SHOTS=<dir> [SCREENS=home,paint] tools/godot/offscreen.sh
##       --path godot --resolution 1616x720 res://tests/runner.tscn -- res://tests/mobile_menu_shots.gd

const VANGUARD := "vantage_gt3_evo_heart_of_racing"
var app: App

func _ready() -> void:
	_run.call_deferred()

func _shot(n: String, wait: float = 0.9) -> void:
	await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [OS.get_environment("SHOTS"), n])
	print("shot ", n)

func _clear() -> void:
	for c in app.overlay_layer.get_children():
		if c != app.toasts:
			c.queue_free()
	await get_tree().process_frame

func _run() -> void:
	Settings.data.introCinematic = false
	TouchPrefs.set_pref("chosen", true)
	Progression.dry = true
	Progression.reset_cache()
	var p := Progression.data()
	p.passXp = 2650
	p.cups = {"rookie_cup": [3, 2, 3], "d_trophy": [3, 1, 0, 0]}
	p.bosses = {"rookie_cup": true}
	p.wins = 2
	p.chests = 1
	p.garage = {"owned": [VANGUARD, "ford_mustang_gt3"], "bp": {"2020_audi_r8_lms_evo": 13, "2024_porsche_992_gt3_r": 18}, "revealed": [VANGUARD, "ford_mustang_gt3"], "goal": "2020_audi_r8_lms_evo", "upg": {VANGUARD: {"engine": 2, "turbo": 1, "weight": 3, "tyres": 1}}}
	(p.contracts as Array)[0].progress = (p.contracts as Array)[0].target
	p.login = {"streak": 2, "last": Progression.today()}
	Progression.add_credits(185000)
	Settings.data.lastCar = VANGUARD
	Settings.data.livery = {"base": "#e3122b", "accent": "#ffffff", "finish": "metallic", "design": "stripes", "aero": "carbon", "number": 7, "showNumber": true, "numberColor": "#ffffff", "rims": "#1c1c1e", "calipers": "#ffd60a"}
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await get_tree().create_timer(1.0).timeout
	var only := OS.get_environment("SCREENS").split(",", false)
	for s: Array in _screens():
		if only.is_empty() or only.has(s[0]):
			await (s[1] as Callable).call()
			await _shot(s[0], float(s[2]))
			await _clear()
	if _own_data():
		Championship.save(null)
	get_tree().quit(0)

## Run with its own user:// (shots.sh sets XDG_DATA_HOME): the few pages that read a saved file may write one.
func _own_data() -> bool:
	return OS.get_environment("XDG_DATA_HOME") != ""

const RIVALS := ["Luca Bellandi", "Mika Saarinen", "Tom Ashby", "Joao Prates", "Yuki Tanabe", "Pierre Vasseur", "Max Keller", "Dan Okafor"]

## A session's results with you in `pos` (0: not finished) among nine; the cup's rival second to you, or first.
func _results(pos: int, kind: String = "race", boss: String = "") -> Dictionary:
	var names := RIVALS.duplicate()
	if boss != "":
		names.push_front(boss)
	names.insert((pos if pos > 0 else 9) - 1, "You")
	var ids := CarsDb.selectable().map(func(c: Dictionary) -> String: return c.id)
	app.me = "me"
	app.pending_race = {"trackId": "zandvoort"}
	var rows: Array = []
	for i in names.size():
		var mine: bool = names[i] == "You"
		rows.append({"id": "me" if mine else "b%d" % i, "nick": names[i], "carId": VANGUARD if mine else ids[i % ids.size()], "position": i + 1, "dnf": mine and pos == 0,
			"totalMs": null if mine and pos == 0 else 352170.0 + i * 1834.0, "gapMs": null if i == 0 else i * 1834.0, "bestLapMs": 98234.0 + i * 211.0, "validLaps": 3, "penaltyMs": 5000.0 if i == 3 else 0.0})
	return {"kind": kind, "raceId": 1, "rows": rows, "fastestLap": {"id": rows[0].id, "ms": 98234.0}, "raceAt": null}

const GAIN := {"lines": [["Race finished", 120], ["Position", 150], ["Clean laps", 40]], "xp": 310, "coins": 3600, "xpBefore": 0, "srBefore": 2.5, "srAfter": 2.62, "levelBefore": 1, "levelAfter": 2,
	"licenceBefore": "R", "licenceAfter": "R", "rankBefore": "Rookie", "rankAfter": "Rookie", "ratingBefore": 1350, "ratingAfter": 1372, "achievements": []}

func _show_results(pos: int, stars: int, boss: String = "", more: Dictionary = {}) -> void:
	var ev := {"trophies": stars, "gained": stars, "credits": stars * 2000, "cup": "d_trophy", "race": 3 if boss != "" else 1}
	ev.merge(more)
	app.champ_round = ""
	MobileResults.show(app, _results(pos, "race", boss), "me", boss, func() -> void: pass, true, {"prog": {"passXp": 260, "contracts": [0, 1], "chest": pos == 1}, "ev": ev, "gain": GAIN, "bonus": {"overtake": 750, "clean_lap": 900} if pos > 0 else {}, "champ": {}})

func _loading(race: Dictionary, boss: bool) -> void:
	await MobileModes.quick(app, str(race.trackId))
	await get_tree().create_timer(0.5).timeout
	if boss:
		Progression.data().event = {"cup": "d_trophy", "race": 3, "at": Progression.now()}
	race.merge({"grid": app.room.players.map(func(x: Dictionary) -> String: return x.id), "sessionMs": 120000})
	app.screen = "loading"
	app._apply_ui_scale()
	var page := MobileLoading.new(app, race, "Cloudy · 13:00")
	app.set_ui(page)
	for i in 6:
		page.step(1.0, 1.0, "Placing the cars on the grid")

func _modes_shots() -> Array:
	var cup := func(id: String) -> Array: return ["career_" + id.left(1), func() -> void: MobileModes.show_cup(app, id), 1.4]
	return [
		["modes", func() -> void:
			Garage.drive(VANGUARD)
			if _own_data():
				var c := CareerData.load_career()
				c.races = 3
				CareerData.save_career(c)
			MobileModes.show(app), 1.4],
		["modes_new", func() -> void:
			if _own_data():
				CareerData.save_career(CareerData.load_career().merged({"races": 0}, true))
			Progression.data().cups = {}
			MobileModes.show(app), 1.4],
		["career", func() -> void:
			Progression.data().cups = {"rookie_cup": [3, 2, 3], "d_trophy": [3, 1, 0, 0]}
			MobileModes.show(app, "career"), 1.4],
		cup.call("rookie_cup"), cup.call("b_grand_prix"), cup.call("pro_endurance"),
		["career_weak", func() -> void:
			Garage.drive("ford_mustang_gt3")
			MobileModes.show_cup(app, "d_trophy"), 1.4],
		["career_prizes", func() -> void:
			MobileModes.show_cup(app, "rookie_cup")
			MobileCareer.prizes_window(app, "rookie_cup"), 1.0],
		["rival", func() -> void: MobileHome.rival_card(app, "d_trophy", false, func() -> void: pass), 1.4],
		["rival_beaten", func() -> void: MobileHome.rival_card(app, "b_grand_prix", true, func() -> void: pass), 1.4],
		["class_prompt", func() -> void:
			MobileModes.show_cup(app, "d_trophy")
			Garage.drive("2024_porsche_992_gt3_r")
			MobileModes.start_cup_race(app, "d_trophy", 1), 2.5],
		["class_trial", func() -> void:
			MobileModes._class_prompt(app, "a_masters", 0), 2.5],
		["download", func() -> void:
			Garage.drive(VANGUARD)
			# (a circuit with no pack: its "pack" is never there, its size made up)
			Packs.manifest = {"packs": {"": {"pc": {"file": "x", "size": 241e6}}}}
			MobileModes.offer_download(app, "valle_serena", func() -> void: pass), 1.0],
		["events", func() -> void: MobileModes.show(app, "events"), 1.4],
		["online", func() -> void: MobileModes._online(app), 1.4],
		["join", func() -> void: MobileModes._join_dialog(app), 1.0],
		["champ_new", func() -> void: MobileChampionship.show(app), 1.4],
		["champ_running", func() -> void:
			var c := Championship.create(["spa", "monza", "suzuka", "imola"], 5, 10, 9)
			for k in 2:
				Championship.score_race(c, "k%d" % k, _results(2 + k).rows.map(func(r: Dictionary) -> Dictionary: return {"nick": MobileHome.nick() if r.nick == "You" else r.nick, "carId": r.carId, "classified": true}), null)
			if _own_data():
				Championship.save(c)
			MobileChampionship.show(app), 1.4],
		["quick", func() -> void: MobileModes.quick(app, "spa"), 2.0],
		["quick_long", func() -> void: MobileModes.quick(app, "nurburgring_short"), 2.0],
		["car_picker", func() -> void: MobileRaceSetup._car_picker(app), 2.0],
		["setup_cup", func() -> void:
			Progression.set_event("d_trophy", 3)
			await MobileModes._solo(app, "shanghai", 2, 9, 2, "Elena Roux"), 2.0],
		["setup_trial", func() -> void:
			Progression.clear_event()
			await MobileModes.time_trial(app), 2.0],
		["loading", func() -> void: await _loading({"trackId": "monza", "kind": "race", "laps": 3}, false), 3.0],
		["loading_quali", func() -> void: await _loading({"trackId": "nurburgring_short", "kind": "qualifying"}, false), 1.5],
		["loading_rival", func() -> void: await _loading({"trackId": "shanghai", "kind": "race", "laps": 2}, true), 1.5],
		["won", func() -> void:
			Progression.clear_event()
			app.screen = "race"
			app.teardown_connection()
			app.set_ui(Control.new())
			await get_tree().create_timer(0.3).timeout
			_show_results(1, 3), 1.3],
		["won_later", func() -> void: _show_results(1, 3, "Elena Roux"), 4.5],
		["podium", func() -> void: _show_results(3, 2), 4.0],
		["lost", func() -> void: _show_results(8, 0, "Elena Roux"), 4.0],
		["dnf", func() -> void: _show_results(0, 0), 4.0],
		["quali", func() -> void:
			var m := _results(4, "qualifying")
			MobileResults.show(app, m, "me", "", func() -> void: pass, false, {"prog": {"passXp": 85, "contracts": [0]}, "ev": {}, "gain": GAIN, "bonus": {}, "champ": {}, "race": false}), 4.0],
		["quali_next", func() -> void:
			await MobileModes.quick(app, "zandvoort")
			var m := _results(3, "qualifying")
			m.raceAt = app.conn.server_now() + 18000.0
			MobileResults.show(app, m, "me", "", func() -> void: pass, false, {"prog": {"passXp": 85, "contracts": [0]}, "ev": {}, "gain": null, "bonus": {}, "champ": {}, "race": false}), 4.0],
		["standings", func() -> void: MobileResults.standings(app, _results(4), GAIN), 1.4],
		["standings_career", func() -> void:
			MobileResults.standings(app, _results(4), GAIN)
			await get_tree().create_timer(0.4).timeout
			for b: Node in app.ui.find_children("*", "Button", true, false):
				if b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "Career"):
					(b as Button).pressed.emit(), 1.2],
		["standings_champ", func() -> void:
			var c := Championship.create(["spa", "monza", "suzuka", "imola"], 5, 10, 9)
			Championship.score_race(c, "k", _results(2).rows.map(func(r: Dictionary) -> Dictionary: return {"nick": r.nick, "carId": r.carId, "classified": true}), null)
			MobileResults.standings(app, _results(2), GAIN, {"champ": c, "over": false}), 1.2],
		["cup_complete", func() -> void: MobileHome.cup_complete(app, {"cup": "d_trophy", "cupDone": 12000, "cupFull": ["2020_audi_r8_lms_evo", 15, false]}), 1.4],
		["rate", func() -> void: MobileHome._rate(app), 1.0],
	]

## [name, how to open it, seconds to settle]
func _screens() -> Array:
	return [
		["home", func() -> void: app.show_menu(), 3.0],
		["home_ardent", func() -> void: Garage.drive("ford_mustang_gt3"); app.show_menu(), 3.0],
		["home_corsari", func() -> void: Garage.drive("ferrari_296_gt3_verstappen"); app.show_menu(), 3.0],
		["press", func() -> void:
			Garage.drive(VANGUARD)
			app.show_menu()
			await get_tree().create_timer(2.5).timeout
			for b: Node in app.ui.find_children("*", "Button", true, false):
				if b is MobileKit.Tap and b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == I18n.t("Shop")):
					(b as Button).button_down.emit(), 0.07],
	] + _modes_shots()
