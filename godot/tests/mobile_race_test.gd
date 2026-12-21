extends Node
## The phone's way to a race and back, its rules (2026-12-20, the new menus): the modes' locks, a cup's page, its race
## set up with the cup's rules and what backing out leaves, a quick race's choices reaching the room without the page
## being built again, the loading line, and the results: what was won, doubled once, the rival's and the cup's cards
## before home, a championship round scored once. No server, nothing driven; the credits are counted in memory.
##   tools/godot/gd.sh tests/mobile_race_test.gd   (APEX_MOBILE_UI is set here)

const VANGUARD := "vantage_gt3_evo_heart_of_racing"
var failures := 0
var app: App

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	OS.set_environment("APEX_MOBILE_UI", "1")
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

## Until it is so (a room reads every track file first: a second or two on a busy machine), at most 20 s.
func _until(so: Callable) -> void:
	var t0 := Time.get_ticks_msec()
	while not so.call() and Time.get_ticks_msec() - t0 < 20000:
		await get_tree().process_frame

## A room set up with its rivals, as the buttons that lead to a race leave it.
func _set_up(rivals: int) -> void:
	await _until(func() -> bool: return app.screen == "lobby" and _bots() == rivals)
	await _wait(0.1)

## The button that says these words (or has them as its tip), on the page or in a window.
func _button(words: String, root: Node = app.ui) -> Button:
	var found: Button = null
	for b: Node in root.find_children("*", "Button", true, false):
		if b.is_queued_for_deletion() or not (b as Button).is_visible_in_tree():
			continue
		if (b as Button).tooltip_text == words or (b as Button).text.to_lower() == words.to_lower() or b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == words):
			# (a button inside a card is nearer to the words than the card)
			if found == null or found.is_ancestor_of(b):
				found = b
	return found

func _says(words: String, root: Node = app.ui) -> bool:
	return root.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == words and not l.is_queued_for_deletion())

func _press(words: String, root: Node = app.ui) -> void:
	var b := _button(words, root)
	_ok(b != null, "there is a button \"%s\"" % words)
	if b != null:
		b.pressed.emit()

func _bots() -> int:
	return MobileRaceSetup._bots(app.room).size() if app.room.has("players") else -1

func _page() -> Control:
	return app.ui.get_child(app.ui.get_child_count() - 1)

func _rows(pos: int, boss: String = "") -> Array:
	var names := ["A", "B", "C", "D", "E", "F", "G"]
	if boss != "":
		names[2] = boss
	names.insert(pos - 1, "Me")
	var rows: Array = []
	for i in names.size():
		rows.append({"id": "me" if names[i] == "Me" else "b%d" % i, "nick": names[i], "carId": VANGUARD, "position": i + 1, "dnf": false, "totalMs": 300000.0 + i * 1500.0,
			"gapMs": null if i == 0 else i * 1500.0, "bestLapMs": 98000.0 + i * 100.0, "validLaps": 3, "penaltyMs": 0.0})
	return rows

func _results(ev: Dictionary, pos: int, champ: Dictionary = {}) -> void:
	app.me = "me"
	app.pending_race = {"trackId": "zandvoort"}
	MobileResults.show(app, {"kind": "race", "rows": _rows(pos), "raceAt": null}, "me", "", func() -> void: pass, true,
		{"prog": {"passXp": 100, "contracts": [], "chest": false}, "ev": ev, "gain": {"coins": 3000}, "bonus": {"overtake": 500}, "champ": champ})

func _run() -> void:
	Settings.data.introCinematic = false
	Progression.dry = true
	Progression.reset_cache()
	var d := Progression.data()
	d.login = {"streak": 1, "last": Progression.today()}
	d.rated = true
	d.garage = {"owned": [VANGUARD], "bp": {}, "revealed": [VANGUARD], "goal": "", "upg": {}}
	Settings.data.lastCar = VANGUARD
	Settings.data.ai.difficulty = 0.86
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await _wait(0.5)

	# the modes and their locks
	MobileModes.show(app)
	_ok(app.screen == "m_modes" and app.ui.find_children("*", "Button", true, false).all(func(b: Node) -> bool: return b is MobileKit.Tap), "the race page, its buttons all Taps")
	_press("Events")
	_ok(app.screen == "m_modes", "a new driver's events stay shut")
	_press("Career")
	_ok(app.screen == "m_career" and _says("Nico Varga"), "the career opens on the first cup, with its rival")
	_press("Class B Grand Prix")
	_ok(_says("Ingrid Solheim") and _says("Locked"), "another cup chosen: its rival, shut")
	_press("Locked")
	await _wait(0.05)
	_ok(app.screen == "m_career", "and it does not start")

	# a cup race: its rules, its field, its AI; back out of it
	MobileModes.show_cup(app, "rookie_cup")
	_press("Race")
	await _set_up(7)
	_ok(app.screen == "lobby" and _page() is MobileRaceSetup.Page and int(app.room.raceLaps) == 3 and _bots() == 7 and str(app.room.conditions.trackId) == "zandvoort", "the cup's first race is set up: 3 laps, 7 rivals, Zandvoort")
	_ok(_button("Nürburgring 24h") == null and is_equal_approx(Settings.data.ai.difficulty, 0.88), "nothing of it can be changed; the AI at the cup's level")
	_press("Back")
	_ok(app.screen == "m_career" and (Progression.data().event as Dictionary).is_empty() and app.conn == null, "back: the cup's page, no race left behind")
	_ok(is_equal_approx(Settings.data.ai.difficulty, 0.86), "and the AI back at your own level (%.2f)" % Settings.data.ai.difficulty)

	# its last race: the rival first
	MobileModes.start_cup_race(app, "rookie_cup", 2)
	_ok(app.top_modal() != null and app.conn == null, "the last race: the rival comes first")
	_press("Not yet", app.overlay_layer)
	await _wait(0.1)
	_ok(app.top_modal() == null and app.screen == "m_career", "not yet: still on the cup")
	MobileModes.start_cup_race(app, "rookie_cup", 2)
	_press("Race", app.top_modal())
	await _set_up(7)
	_ok((app.room.players as Array).any(func(p: Dictionary) -> bool: return p.nick == "Nico Varga"), "met: they are on the grid")
	MobileRaceSetup._leave(app)

	# a car the cup does not take
	d.garage.owned = [VANGUARD, "2024_porsche_992_gt3_r"]
	Garage.drive("2024_porsche_992_gt3_r")
	MobileModes.start_cup_race(app, "rookie_cup", 0)
	_ok(app.top_modal() != null and _button("Vanguard GT3", app.top_modal()) != null, "a car outside the cup's class: one of yours that fits is offered")
	_press("Vanguard GT3", app.top_modal())
	await _set_up(7)
	_ok(str(Settings.data.lastCar) == VANGUARD and app.screen == "lobby", "chosen, it is the one driven, and the race is set up")
	MobileRaceSetup._leave(app)

	# a quick race: the choices reach the room, the page stays
	await MobileModes.quick(app, "spa")
	await _wait(0.3)
	var page := _page()
	_ok(str(app.room.conditions.trackId) == "spa" and _bots() == 9 and int(app.room.raceLaps) == 3, "a quick race at Spa: 3 laps, 9 rivals")
	_press("Night")
	_press("Rain")
	_press("Monza" if _button("Monza") != null else "Autodromo Nazionale Monza")
	await _wait(0.2)
	_ok(str(app.room.conditions.time) == "night" and str(app.room.conditions.weather) == "light_rain" and str(app.room.conditions.trackId) == "monza", "night, rain and Monza, in the room")
	var steps := page.find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return (b as Button).tooltip_text == "Rivals")
	(steps[1] as Button).pressed.emit()
	await _wait(0.2)
	_ok(_bots() == 10, "one rival more (%d)" % _bots())
	_ok(_page() == page, "and the page was never built again")
	await _wait(0.4)
	var strip: ScrollContainer = page._strip
	var card: Control = page._cards["monza"]
	_ok(card.global_position.x >= strip.global_position.x and card.global_position.x + card.size.x <= strip.global_position.x + strip.size.x + 1.0, "the circuit chosen is whole in its strip")
	app.send({"t": "ready", "ready": true})
	app.leave()
	_ok(app.screen == "menu" and app.conn == null, "left")

	# the loading line: only forwards, to the steps behind it, never the end before it
	app.room = {"players": []}
	var load_page := MobileLoading.new(app, {"trackId": "spa", "kind": "race", "laps": 3, "grid": [], "sessionMs": 0}, "Clear")
	add_child(load_page)
	var last := 0.0
	var forwards := true
	for i in MobileLoading.STEPS.size():
		load_page.step(1.0, 1.0, "x")
		for k in 30:
			load_page._process(0.05)
			forwards = forwards and load_page._shown >= last
			last = load_page._shown
	_ok(forwards and last > 0.85 and last < 1.0, "the loading line only goes forwards, %.2f in the last step" % last)
	load_page.queue_free()
	app.room = {}

	# the results: the sum, doubled once by an ad, the cards in their order, home
	var ev := {"trophies": 3, "gained": 3, "credits": 4500, "cup": "rookie_cup", "race": 2, "rivalBeaten": true, "cupDone": 8000}
	_results(ev, 1)
	await _wait(1.6)
	_ok(_says("You win") and _says("8,000"), "a win: 4,500 + 3,000 + 500 credits")
	var before := int(d.get("dryCredits", 0))
	_press("Double it with an ad")
	await _wait(MobileAds.REWARDED_S + 0.5)
	_press("Claim reward", app.top_modal())
	await _wait(1.2)
	_ok(int(d.get("dryCredits", 0)) == before + 8000 and _says("16,000") and _button("Double it with an ad") == null, "doubled by the ad, once")
	_press("Full results")
	_ok(app.screen == "m_standings" and _says("1:38.000"), "the whole classification")
	app.go_back()
	await _wait(1.6)
	_ok(app.screen == "m_results" and _says("16,000") and _button("Double it with an ad") == null, "back on the results, still doubled")
	_press("Next")
	_ok(app.top_modal() != null and _says("Nico Varga", app.top_modal()), "next: the rival beaten")
	app.go_back()
	await _wait(0.1)
	_ok(app.top_modal() != null and _says("Cup complete", app.top_modal()), "closed with back, the cup's card still comes")
	_press("Continue", app.top_modal())
	await _wait(0.1)
	_ok(app.screen == "menu" and app.top_modal() == null, "then home")

	# off the podium: the race again, the parts
	d.racesSinceAd = 0
	_results({"trophies": 0, "gained": 0, "credits": 0, "cup": "rookie_cup", "race": 1}, 7)
	await _wait(0.1)
	_ok(_button("Race again") != null and _button("Upgrade") != null and _button("Next race") == null, "lost: again, or better parts")
	var lost := _page()
	_press("Upgrade")
	await _wait(0.4)
	_ok(app.screen == "m_upgrades", "the parts, a page over the results")
	app.go_back()
	await _wait(0.4)
	_ok(app.screen == "m_results" and _page() == lost and MobileStage.of(app).written() == "7TH" and MobileStage.of(app)._photo_file == MobileStage.BACKDROP + "results_defeat"
		and is_equal_approx(MobileStage.of(app)._light_to, MobileResults.LIGHTS_OFF), "and back on them, the room as dark as it was (the defeat's backdrop, the lights down)")
	_press("Race again")
	await _set_up(7)
	_ok(app.screen == "lobby" and str((Progression.data().event as Dictionary).get("cup", "")) == "rookie_cup" and int(Progression.data().event.race) == 1, "again: the same race of the cup")
	MobileRaceSetup._leave(app)
	_results({"trophies": 2, "gained": 2, "credits": 3000, "cup": "rookie_cup", "race": 0}, 3)
	await _wait(0.1)
	_ok(_button("Next race") != null and _button("Upgrade") == null, "on the podium: the career's next race")

	# a championship round is scored when its results come, once
	var kept: Variant = Championship.load_saved()
	var c := Championship.create(["zandvoort", "spa"], 3, 10, 5)
	var round_id := Championship.begin_round(c)
	Championship.save(c)
	app.champ_round = round_id
	app.room = {"conditions": {"trackId": "zandvoort"}, "players": []}
	app.me = "me"
	var m := {"kind": "race", "raceId": 2, "rows": _rows(2), "fastestLap": null, "raceAt": null}
	MobileResults.open(app, m, null, {"passXp": 10, "contracts": []}, {}, {}, "")
	# (the page before goes at the end of the frame)
	await _wait(0.1)
	var saved: Dictionary = Championship.load_saved()
	_ok(int(saved.done) == 1 and int(saved.drivers.Me.points) == 18, "a championship round: scored with its results")
	_ok(ResultsScreen.score_championship(app, m).size() > 0 and int(Championship.load_saved().done) == 1, "and not a second time")
	_ok(_button("Race again") == null, "no second try at it")
	_press("Next")
	await _wait(0.1)
	_ok(app.screen == "results" and _says("After round 1 of 2") and _button("Next: Spa") != null, "next: its standings, and the next round")
	Championship.save(kept)
	app.champ_round = ""
	app.room = {}
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
