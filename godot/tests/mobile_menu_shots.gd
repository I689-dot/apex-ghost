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

## Two fingers opened wide on the car, through the window's own input (the garage's zoom at its limit).
func _spread() -> void:
	await get_tree().create_timer(2.5).timeout
	var mid := Vector2(get_window().size) * Vector2(0.45, 0.45)
	for k in 13:
		for i in 2:
			var at := mid + Vector2((40.0 + 20.0 * k) * (1.0 if i == 1 else -1.0), 0.0)
			if k == 0 or k == 12:
				var t := InputEventScreenTouch.new()
				t.index = i
				t.position = at
				t.pressed = k == 0
				Input.parse_input_event(t)
			else:
				var d := InputEventScreenDrag.new()
				d.index = i
				d.position = at
				d.relative = Vector2(20.0 if i == 1 else -20.0, 0.0)
				Input.parse_input_event(d)
		await get_tree().process_frame
	print("zoom %.2f, turned %.2f" % [MobileStage.of(app)._zoom, MobileStage.of(app)._turn])

func _clear() -> void:
	for c in app.overlay_layer.get_children() + app.toasts.get_children():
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
		["quick_long", func() -> void: MobileModes.quick(app, "valle_serena"), 2.0],
		["car_picker", func() -> void: MobileRaceSetup._car_picker(app), 2.0],
		["setup_cup", func() -> void:
			Progression.set_event("d_trophy", 3)
			await MobileModes._solo(app, "shanghai", 2, 9, 2, "Elena Roux"), 2.0],
		["setup_trial", func() -> void:
			Progression.clear_event()
			await MobileModes.time_trial(app), 2.0],
		["loading", func() -> void: await _loading({"trackId": "monza", "kind": "race", "laps": 3}, false), 3.0],
		["loading_quali", func() -> void: await _loading({"trackId": "nurburgring_gp_2022", "kind": "qualifying"}, false), 1.5],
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
		["garage", func() -> void: Garage.drive(VANGUARD); MobileCars.show(app), 4.0],
		["garage_zoom", func() -> void: Garage.drive(VANGUARD); MobileCars.show(app); await _spread(), 2.5],
		["garage_mine", func() -> void: MobileCars.show(app, "ford_mustang_gt3"), 3.0],
		["garage_locked", func() -> void: MobileCars.show(app, "2020_audi_r8_lms_evo"), 3.0],
		["garage_other", func() -> void: MobileCars.show(app, "2024_porsche_992_gt3_r"), 3.0],
		["garage_search", func() -> void:
			MobileCars.show(app)
			((app.ui.get_child(-1)) as MobileCars.Lot)._filter(MobileCars.SEARCH), 1.5],
		["garage_none", func() -> void:
			MobileCars.show(app)
			var lot := app.ui.get_child(-1) as MobileCars.Lot
			lot._filter(MobileCars.SEARCH)
			lot.query = "zzz"
			lot._cars(), 1.5],
		["garage_trial", func() -> void:
			Garage.try_car("2020_audi_r8_lms_evo")
			MobileCars.show(app, "2020_audi_r8_lms_evo"), 3.0],
		["up_trial", func() -> void: MobileCars.upgrades(app, "2020_audi_r8_lms_evo", func() -> void: pass), 2.0],
		["paint_boss", func() -> void:
			Garage.end_trial()
			Progression.data().bosses = {}
			MobilePaint.show(app)
			_tab("design")
			_booth()._pick("design", "chevron"), 3.0],
		["garage_short", func() -> void: MobileCars._short(app, 135000), 1.0],
		["up_engine", func() -> void: MobileCars.upgrades(app, VANGUARD, func() -> void: pass), 2.5],
		["up_turbo", func() -> void: _part("turbo"), 1.8],
		["up_gearbox", func() -> void: _part("gearbox"), 1.8],
		["up_weight", func() -> void: _part("weight"), 1.8],
		["up_tyres", func() -> void: _part("tyres"), 1.8],
		["up_scan", func() -> void: (app.ui.get_child(-1) as MobileCars.Workshop)._buy(), 0.5],
		["up_stage", func() -> void: pass, 0.8],
		["up_max", func() -> void:
			Progression.data().garage.upg[VANGUARD].engine = 5
			MobileCars.upgrades(app, VANGUARD, func() -> void: pass), 2.0],
		["reveal_1", func() -> void:
			MobileCars.show(app, "2024_porsche_992_gt3_r")
			await get_tree().create_timer(1.5).timeout
			MobileCars.reveal(app, "2024_porsche_992_gt3_r", func() -> void: pass), 0.9],
		["reveal_2", func() -> void:
			MobileCars.reveal(app, "2024_porsche_992_gt3_r", func() -> void: pass)
			await get_tree().create_timer(2.0).timeout, 0.0],
		["reveal", func() -> void: MobileCars.reveal(app, "2024_porsche_992_gt3_r", func() -> void: pass), 5.0],
		["paint_base", func() -> void: MobilePaint.show(app), 2.5],
		["paint_finish", func() -> void: _tab("finish"), 1.8],
		["paint_design", func() -> void: _tab("design"), 1.8],
		["paint_locked", func() -> void: _booth()._pick("design", "split"), 1.2],
		["paint_accent", func() -> void: _tab("accent"), 1.8],
		["paint_number", func() -> void: _tab("number"), 1.8],
		["paint_aero", func() -> void: _tab("aero"), 1.8],
		["paint_calipers", func() -> void: _tab("calipers"), 1.8],
		["paint_surprise", func() -> void:
			_tab("base")
			_booth()._surprise(), 2.0],
		["paint_other", func() -> void: MobilePaint.show(app, "2024_porsche_992_gt3_r", func() -> void: pass), 3.0],
		["controls", func() -> void:
			TouchPrefs.set_pref("steer", "buttons")
			MobileControls.show(app, func() -> void: pass, func() -> void: pass), 1.2],
		["controls_tilt", func() -> void:
			TouchPrefs.set_pref("steer", "tilt")
			MobileControls.show(app, func() -> void: pass), 1.2],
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
	] + _modes_shots() + _shop_screens() + _driver_screens() + _settings_screens() + _room_shots() + _replay_shots()

# ------------------------------------------------------------------ rooms ---

const DRIVERS := ["Maximilian Obers", "Sem van Doorn", "Lucas Moreau", "WWWWWWWWWWWWWWWW", "Harry Ashdown"]
var _fakes: Array = []

## A room with other people on this phone's own RoomCore (LocalRoom under a code; `online`: shown as a room of the
## game's server): `people` made-up drivers besides you, `bots` AI drivers; you host it, or the first of them does.
## Each made-up driver takes a car; `ready` of them are ready, the last `away` have gone.
func _room(people: int, bots: int, host: bool, ready: int = 0, away: int = 0, online: bool = true, watch: bool = false) -> void:
	if app.conn != null:
		app.teardown_connection()
	_fakes.clear()
	LocalRoom.create("K7P4Q")
	var ids: Array = CarsDb.selectable().map(func(c: Dictionary) -> String: return c.id)
	ids.erase(VANGUARD)
	if not host and people > 0:
		_fake(DRIVERS[0])
	await app.join("K7P4Q", "Alex Moreno", watch)
	for i in range(0 if host else 1, people):
		_fake(DRIVERS[i % DRIVERS.size()])
	for i in _fakes.size():
		_say(_fakes[i], {"t": "selectCar", "carId": ids[i * 3 % ids.size()]})
		_say(_fakes[i], {"t": "setTyre", "tyre": ["soft", "medium", "hard", "wet"][i % 4]})
		if i < ready:
			_say(_fakes[i], {"t": "ready", "ready": true})
	var host_conn: Variant = null if host else _fakes[0]
	for i in bots:
		if host_conn == null:
			app.send({"t": "addBot"})
		else:
			_say(host_conn, {"t": "addBot"})
	if host_conn != null:
		_say(host_conn, {"t": "setConditions", "trackId": "spa"})
	else:
		app.send({"t": "setConditions", "trackId": "spa"})
	for i in away:
		LocalRoom.room.on_close(_fakes[_fakes.size() - 1 - i])
	if online:
		# (the page is drawn again as a room of the server's: its code, the public room's switch)
		LocalRoom.hosted_code = ""
		app.set_ui(MobileLobby.build(app))
	await get_tree().create_timer(0.8).timeout

func _fake(nick: String) -> RoomConn:
	# (no callables: the room, a static, outlives this script, and lambdas of a freed script in it crashed the exit)
	var c := RoomConn.new("fake-%d" % _fakes.size())
	LocalRoom.room.on_message(c, JSON.stringify({"t": "hello", "v": Const.PROTOCOL_VERSION, "nick": nick, "session": null}))
	_fakes.append(c)
	return c

func _say(c: RoomConn, m: Dictionary) -> void:
	LocalRoom.room.on_message(c, JSON.stringify(m))

func _lobby() -> MobileLobby.Page:
	return app.ui.get_child(-1) as MobileLobby.Page

func _room_shots() -> Array:
	return [
		["room_1", func() -> void: await _room(0, 0, true), 1.4],
		["room_4_host", func() -> void: await _room(3, 0, true, 1, 1), 1.4],
		["room_4_guest", func() -> void:
			await _room(3, 0, false, 2)
			app.send({"t": "ready", "ready": true}), 1.4],
		["room_12", func() -> void: await _room(4, 7, true, 3), 1.4],
		["room_hosted", func() -> void: await _room(2, 1, true, 1, 0, false), 1.4],
		["room_chat", func() -> void:
			await _room(3, 0, false, 1)
			_say(_fakes[1], {"t": "chat", "text": "Ready when you are. Spa in the wet would be fun."})
			await get_tree().create_timer(0.1).timeout
			_say(_fakes[0], {"t": "chat", "text": "Two minutes, I am changing the conditions"})
			await get_tree().create_timer(0.8).timeout
			app.send({"t": "chat", "text": "gg everyone"})
			await get_tree().create_timer(0.2).timeout
			_lobby()._open_chat(), 1.0],
		["room_cars", func() -> void:
			await _room(3, 0, true)
			_lobby()._pick_car(), 2.0],
		["room_session", func() -> void:
			await _room(2, 0, true)
			_lobby().show_view("settings"), 1.2],
		["room_conditions", func() -> void:
			_lobby()._section = "conditions"
			_lobby().refresh(), 1.2],
		["room_circuit", func() -> void:
			_lobby()._section = "circuit"
			_lobby().refresh(), 1.6],
		["room_rules_guest", func() -> void:
			await _room(2, 0, false)
			_lobby().show_view("settings")
			_lobby()._section = "rules"
			_lobby().refresh(), 1.2],
		["room_watch", func() -> void: await _room(3, 2, false, 2, 0, true, true), 1.4],
		["briefing", func() -> void:
			await _room(3, 2, true, 3)
			app.send({"t": "setRules", "rules": {"fuel": true, "pitWindow": true}})
			app.send({"t": "ready", "ready": true})
			app.send({"t": "start"})
			await get_tree().create_timer(0.5).timeout
			_say(_fakes[0], {"t": "briefed"}), 1.4],
	]

## The store, the pass, the rewards and their windows.
func _shop_screens() -> Array:
	var out: Array = []
	for c: String in ["foryou", "cars", "coins", "cosmetics", "vip", "free", "codes"]:
		out.append(["shop_" + c, func() -> void: MobileStore.show(app, c), 5.0 if c == "cars" or c == "cosmetics" else 1.5])
	# a page drawn as when every car is owned, the garage as it was once it is drawn
	var every_car := func(draw: Callable) -> void:
		var g: Dictionary = Progression.data().garage
		var had: Array = g.owned
		g.owned = CarsDb.selectable().map(func(c: Dictionary) -> String: return str(c.id))
		draw.call()
		g.owned = had
	var scrolled := func(c: String, to: int) -> void:
		MobileStore.show(app, c)
		await get_tree().create_timer(3.0).timeout
		for s: Node in app.ui.find_children("*", "ScrollContainer", true, false):
			(s as ScrollContainer).scroll_horizontal = to
	out.append_array([
		["shop_foryou2", scrolled.bind("foryou", 900), 0.5],
		["shop_foryou3", scrolled.bind("foryou", 9000), 0.5],
		["shop_coins2", scrolled.bind("coins", 9000), 0.5],
		["shop_free2", scrolled.bind("free", 9000), 0.5],
		["shop_pay", func() -> void: StoreScreen.checkout(app, "Starter pack", [["150,000 credits"], ["300 coins"], ["10 blueprints for the RS10 GT3"]], 0.99), 1.0],
		["shop_unlock", func() -> void: StoreScreen.spend_item(app, StoreScreen.ITEMS[0], func() -> void: pass), 1.0],
		["pass", func() -> void: MobilePass.show(app), 1.5],
		["pass_premium", func() -> void: MobilePass.show(app); MobilePass._premium(app), 1.5],
		["pass_owned", func() -> void: Progression.data().passPremium = true; Progression.claim_pass(6, false); MobilePass.show(app); Progression.data().passPremium = false, 1.5],
		["pass_claim", func() -> void:
			MobilePass.show(app)
			await get_tree().create_timer(1.0).timeout
			MobileKit.earn(app, "credit", MobileKit.v(44, 20), 90000), 0.45],
		["daily_login", func() -> void: Progression.data().login = {"streak": 2, "last": ""}; MobileDaily.show(app, "login"), 4.0],
		["daily_claimed", func() -> void: Progression.data().login = {"streak": 3, "last": Progression.today()}; MobileDaily.show(app, "login"), 2.0],
		["daily_goals", func() -> void:
			var g: Array = Progression.data().contracts
			g[1].progress = 1
			g[2].progress = g[2].target
			g[2].claimed = true
			MobileDaily.show(app, "daily"), 2.0],
		["daily_weekly", func() -> void: Progression.data().weekly[0].progress = 12; Progression.data().weekly[2].progress = 11; MobileDaily.show(app, "weekly"), 2.0],
		["shop_cars_all", every_car.bind(func() -> void: MobileStore.show(app, "cars")), 1.5],
		["daily_all_owned", every_car.bind(func() -> void: MobileDaily.show(app, "daily")), 2.0],
		["news", func() -> void: MobileNews.show(app, func() -> void: pass), 1.0],
		["free_bonus", func() -> void: app.show_menu(); MobileHome.free_bonus(app, func() -> void: pass), 2.0],
		["ad", func() -> void: MobileAds.rewarded(app, "5,000 credits and 150 pass XP", func(_ok: bool) -> void: pass), 2.0],
		["ad_done", func() -> void: MobileAds.rewarded(app, "5,000 credits and 150 pass XP", func(_ok: bool) -> void: pass), 5.8],
		["chest", func() -> void: Progression.data().chests = 1; MobileHome._open_chest(app, func() -> void: pass), 1.6],
		["reward", func() -> void: MobileUI.reward_popup(app, "Credits doubled", ["12,400 credits"]), 1.0],
	])
	return out

## The driver, friends and the sign-in screen, with made-up answers in place of the server's.
func _driver_screens() -> Array:
	var ana := {"token": "x", "user": {"id": "me", "nick": "Ana Torres", "country": "ES", "abbr": "ANA", "kind": "guest"}}
	# (Account.current set straight: nothing is saved or sent)
	var as_ana := func() -> void: Account.current = ana
	var career := func() -> void:
		var c := CareerData.load_career()
		c.merge({"xp": 14200, "licence": "C", "sr": 3.42, "races": 48, "wins": 11, "podiums": 23, "poles": 6, "km": 812.0, "cleanLaps": 131, "sessions": 70, "pbs": 12, "rating": 1612,
			"achievements": ["first_race", "first_podium", "first_win", "clean_race", "km_100", "clean_laps_50", "licence_d"]}, true)
		CareerData.save_career(c)
		Progression.data().carUse = {VANGUARD: 31}
		StoreScreen._live = {"licence": "D", "sr": 2.84, "srLast": 0.12}
		StoreScreen._live_for = "me"
		StoreScreen._fetched_at = Time.get_ticks_msec()
	var lists := func() -> Array: return app.ui.find_children("*", "ScrollContainer", true, false)
	var now := Time.get_unix_time_from_system() * 1000.0
	var friend := func(nick: String, status: String, presence: Variant, ago_h: float = 0.0) -> Dictionary: return {"id": nick, "nick": nick, "status": status, "presence": presence, "lastSeen": now - ago_h * 3600000.0}
	var out: Array = []
	for t: String in ["driver", "career", "badges"]:
		out.append(["driver_" + t, func() -> void: as_ana.call(); career.call(); MobileProfile.show(app, t), 3.0 if t == "driver" else 1.2])
	out.append_array([
		["driver_new", func() -> void: Account.current = null; MobileProfile.show(app), 2.0],
		["driver_ranking", func() -> void:
			as_ana.call()
			MobileProfile.show(app, "ranking")
			await get_tree().create_timer(1.0).timeout
			var rows := []
			for i in 14:
				rows.append({"nick": ["Yuki T", "Max K", "Marta R", "Pierre V", "Ana Torres", "Tom A", "Leo B"][i % 7] + ("" if i < 7 else str(i)), "abbr": "ABC" if i % 2 == 0 else null, "country": ["JP", "DE", "ES", "FR"][i % 4], "licence": "B", "sr": 3.2, "races": 120 - i * 7, "rating": 2400 - i * 61})
			var l: Array = lists.call()
			var tag: Array = app.ui.find_children("*", "PanelContainer", true, false).filter(func(c: Node) -> bool: return not (c as Control).visible)
			MobileProfile.ranking_rows(l[-1], tag[0], {"ok": true, "data": {"me": {"rank": 5, "rating": 2156, "races": 92}, "rows": rows}}), 0.6],
		["driver_records", func() -> void:
			as_ana.call()
			MobileProfile.show(app, "records")
			await get_tree().create_timer(1.0).timeout
			var rows := []
			for i in 9:
				rows.append({"position": i + 1, "nick": ["Yuki T", "Ana Torres", "Max K"][i % 3], "carId": VANGUARD, "lapMs": 98412.0 + i * 317.0, "laps": 12, "me": i == 1})
			MobileProfile.record_rows(lists.call()[0], rows), 0.6],
		["driver_choice", func() -> void:
			as_ana.call()
			MobileProfile.show(app, "records")
			await get_tree().create_timer(0.5).timeout
			for b: Node in app.ui.find_children("*", "Button", true, false):
				if (b as Button).tooltip_text == "Circuit":
					(b as Button).pressed.emit(), 1.0],
		["driver_offline", func() -> void: Account.current = null; MobileProfile.show(app, "ranking"), 1.0],
		["friends", func() -> void:
			as_ana.call()
			MobileFriends.show(app)
			await get_tree().create_timer(1.0).timeout
			MobileFriends.fill(app, lists.call()[0], {"invites": [{"nick": "Marta Ruiz", "room": "7K4PQ"}], "friends": [
				friend.call("Iker Sanz", "incoming", null), friend.call("Marta Ruiz", "friend", {"state": "racing", "room": "7K4PQ", "trackId": "suzuka", "session": "race"}),
				friend.call("Leo Brandt", "friend", {"state": "menu", "room": null}), friend.call("Sofia Conti", "friend", {"state": "lobby", "room": "ABCDE"}),
				friend.call("Hugo Petit", "friend", null, 3.0), friend.call("Nora Lind", "outgoing", null)]}, func() -> void: pass), 0.8],
		["friends_error", func() -> void: as_ana.call(); MobileFriends.show(app); app.toast_error("Room not found. Check the code with your friend."); app.toast("Request sent", 4000.0), 1.2],
		["friends_none", func() -> void: as_ana.call(); MobileFriends.show(app), 2.0],
		["friends_offline", func() -> void: Account.current = null; MobileFriends.show(app), 1.0],
		["friends_add", func() -> void: as_ana.call(); MobileFriends.show(app); MobileFriends._add(app, func() -> void: pass), 1.0],
		["friends_remove", func() -> void: as_ana.call(); MobileFriends._remove(app, "x", "Leo Brandt", func() -> void: pass), 1.0],
		["signin", func() -> void: Account.current = null; Account._save_device({}); app.show_sign_in(), 1.5],
		["signin_known", func() -> void: Account._save_device({"id": "x", "key": "0".repeat(48), "nick": "Ana Torres"}); app.show_sign_in(), 1.5],
		["signin_guest", func() -> void: app.show_sign_in(); await _press("Play as guest"), 1.0],
		["signin_account", func() -> void: app.show_sign_in(); await _press("I have a nickname and password"), 1.0],
		["signin_wait", func() -> void: app.screen = "signin"; MobileSignIn.waiting(app, "Signing in…"), 1.2],
	])
	return out

func _press(words: String) -> void:
	await get_tree().create_timer(0.6).timeout
	for b: Node in app.ui.find_children("*", "Button", true, false):
		if b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == words):
			(b as Button).pressed.emit()
			return

func _part(key: String) -> void:
	(app.ui.get_child(-1) as MobileCars.Workshop)._pick(key)

func _booth() -> MobilePaint.Booth:
	return app.ui.get_child(-1) as MobilePaint.Booth

func _tab(key: String) -> void:
	_booth()._pick_cat(key)

## The settings over the home (each page, some scrolled down to their foot, the account's dialogs), and the race's pause menu with the
## settings over it (a screen that is not the home: the veil in place of the studio).
func _settings_screens() -> Array:
	var ana := {"token": "x", "user": {"id": "me", "nick": "Ana Torres", "country": "ES", "abbr": "ANA", "kind": "guest"}}
	var open := func(page: String, down: float = 0.0) -> void:
		if app.screen != "menu":
			app.show_menu()
			await get_tree().create_timer(2.0).timeout
		SettingsPanel._tab = page
		app.open_settings()
		if down > 0.0:
			await get_tree().create_timer(0.8).timeout
			for sc: Node in app.overlay_layer.find_children("*", "ScrollContainer", true, false):
				var s := sc as ScrollContainer
				s.scroll_vertical = int(down * s.get_v_scroll_bar().max_value)
	var out: Array = []
	for pg: String in ["graphics", "display", "view", "driving", "interface", "audio", "controls", "controller", "presets", "about"]:
		out.append(["settings_" + pg, open.bind(pg), 1.2])
	out.append_array([
		["settings_graphics_foot", open.bind("graphics", 1.0), 0.5],
		["settings_display_foot", open.bind("display", 1.0), 0.5],
		["settings_interface_mid", open.bind("interface", 0.5), 0.5],
		["settings_controller_mid", open.bind("controller", 0.4), 0.5],
		["settings_account_offline", func() -> void: Account.current = null; await open.call("account"), 1.2],
		["settings_account", func() -> void: Account.current = ana; await open.call("account"), 1.2],
		["settings_account_foot", func() -> void: Account.current = ana; await open.call("account", 1.0), 0.5],
		["settings_rename", func() -> void: Account.current = ana; await open.call("account"); SettingsPages._rename_modal(app, func() -> void: pass), 1.0],
		["settings_password", func() -> void: Account.current = ana; await open.call("account"); SettingsPages._password_modal(app), 1.0],
		["settings_delete", func() -> void: Account.current = ana; await open.call("account"); SettingsPages._delete_modal(app), 1.0],
		["settings_profile", func() -> void: Account.current = ana; await open.call("account"); SocialUI.profile_modal(app, func() -> void: pass), 1.0],
		["settings_closed", func() -> void:
			await open.call("audio")
			await get_tree().create_timer(1.0).timeout
			app.go_back(), 2.5],
		["credits", func() -> void: await open.call("about"); CreditsScreen.open(app), 1.2],
		["credits_text", func() -> void: CreditsScreen.open_text(app, "Godot Engine", func() -> String: return Engine.get_license_text()), 1.2],
		["pause", func() -> void:
			app.show_menu()
			await get_tree().create_timer(2.0).timeout
			app.screen = "m_shot"
			app.set_pause(true), 0.8],
		["pause_settings", func() -> void:
			# (the last one was freed by _clear, not closed)
			app.pause_ui = null
			app.screen = "m_shot"
			app.set_pause(true)
			SettingsPanel._tab = "driving"
			app.open_settings(), 1.2],
	])
	return out

## The replays' log (the driver page's last tab), filled with made-up sessions, and empty; the results with the
## session's replay beside Full results; a claim's pass XP and blueprints popping up.
func _replay_shots() -> Array:
	var fill := func() -> void:
		for e: Dictionary in ReplayLog.entries():
			ReplayLog.remove(str(e.id))
		var rp := Replay.new()
		rp.clear(["me", "b1"])
		var poses := PackedFloat32Array()
		poses.resize(2 * Replay.STRIDE)
		for i in 60:
			rp.add(i * 50.0, poses)
		var sessions := [["zandvoort", "race", 1, 12, 98234.0], ["spa", "qualifying", 3, 10, 139870.0], ["monza", "race", 0, 12, 108455.0],
			["suzuka", "practice", 5, 8, 96002.0], ["imola", "race", 7, 16, null], ["barcelona", "race", 2, 12, 99120.0]]
		for k in sessions.size():
			var x: Array = sessions[sessions.size() - 1 - k]
			ReplayLog.save(rp, {"race": {}, "room": {}, "me": "me"}, {"trackId": x[0], "carId": VANGUARD, "kind": x[1], "position": x[2], "field": x[3], "bestLapMs": x[4],
				"rivals": RIVALS.slice(0, x[3] - 1)})
		ReplayLog.flush()
		var list := ReplayLog.entries()
		ReplayLog.set_kept(str(list[1].id), true)
	return [
		["replays", func() -> void: fill.call(); MobileProfile.show(app, "replays"), 1.5],
		["replays_delete", func() -> void:
			MobileProfile.show(app, "replays")
			await get_tree().create_timer(0.8).timeout
			for b: Node in app.ui.find_children("*", "Button", true, false):
				if (b as Button).tooltip_text == "Delete":
					(b as Button).pressed.emit()
					break, 1.0],
		["replays_empty", func() -> void:
			for e: Dictionary in ReplayLog.entries():
				ReplayLog.remove(str(e.id))
			MobileProfile.show(app, "replays"), 1.5],
		["results_replay", func() -> void:
			fill.call()
			app.last_replay = str(ReplayLog.entries()[0].id)
			_show_results(3, 2), 4.0],
		["claim_pop", func() -> void:
			app.show_menu()
			await get_tree().create_timer(2.0).timeout
			MobileKit.press_at = MobileKit.v(30.0, 20.0)
			MobileHome.claim(app, func() -> Array:
				Progression.add_credits(5000)
				return MobileHome.other_lines([5000, 150, ["2020_audi_r8_lms_evo", 2, false]])), 0.75],
	]
