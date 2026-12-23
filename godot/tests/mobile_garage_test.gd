extends Node
## The phone's garage, its upgrades page, the new car's entrance and the paint shop (the new menus, 2026-12-20): choosing a
## car keeps the page and changes the car and the panels; driving one takes its paint; the filters and the search; a
## price out of reach says how much is missing; the upgrades go back where they were opened from, the results included; a
## new car is driven from its entrance, a tap skips it; a car is painted without driving it; a locked choice is only
## tried on. In memory only (Progression.dry, the runner's Settings.testing). Needs no server.
##   tools/godot/gd.sh tests/mobile_garage_test.gd   (APEX_MOBILE_UI is set here)

const MINE := "vantage_gt3_evo_heart_of_racing"
const OTHER := "ford_mustang_gt3"
const LOCKED := "2020_audi_r8_lms_evo"
const NEW := "ferrari_296_gt3_verstappen"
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

func _page() -> Control:
	return app.ui.get_child(app.ui.get_child_count() - 1) as Control

func _button(root: Node, words: String) -> Button:
	for b: Node in root.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree() and b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == words):
			return b
	return null

func _press(root: Node, words: String) -> void:
	var b := _button(root, words)
	_ok(b != null, "there is a \"%s\"" % words)
	if b != null:
		b.pressed.emit()
	await _wait(0.7)

func _run() -> void:
	Settings.data.introCinematic = false
	TouchPrefs.set_pref("chosen", true)
	Progression.dry = true
	Progression.reset_cache()
	var p := Progression.data()
	p.login = {"streak": 1, "last": Progression.today()}
	p.garage = {"owned": [MINE, OTHER], "bp": {LOCKED: 13}, "revealed": [MINE, OTHER], "goal": ""}
	Settings.data.lastCar = MINE
	Settings.data.liveries = {}
	var career := CareerData.load_career()
	career.coins = 30000
	CareerData.save_career(career)
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await _wait(0.5)

	MobileCars.show(app)
	await _wait(0.3)
	var lot := _page() as MobileCars.Lot
	_ok(lot != null and lot.id == MINE and _button(lot, "Your car") != null, "the garage opens on the car you drive")
	lot._choose(OTHER)
	await _wait(0.3)
	_ok(_page() == lot and lot.id == OTHER and MobileStage.of(app).entry.id == OTHER, "another car chosen: the same page, the car in the studio changed")
	await _press(lot, "Drive this car")
	_ok(Garage.driven() == OTHER and Settings.data.livery.base == Garage.FACTORY[OTHER][0] and _button(lot, "Your car") != null, "driven now, in its own paint")
	lot._choose(LOCKED)
	await _wait(0.3)
	_ok(_button(lot, "Drive this car") == null and _button(lot, "Upgrade") == null, "a locked car cannot be driven or upgraded")
	await _press(lot, "Buy")
	_ok(app.top_modal() != null and not Garage.owns(LOCKED), "30,000 credits for 120,000: not sold")
	_ok(app.top_modal().find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "90,000 credits short"), "and it says 90,000 are missing")
	_ok(app.go_back(), "back closes it")
	await _wait(0.1)
	lot._filter(MobileCars.OWNED)
	_ok(lot._cards.size() == 2, "Owned: %d cars" % lot._cards.size())
	lot._filter("road")
	var roads := CarsDb.selectable().filter(func(c: Dictionary) -> bool: return CarsDb.class_of(c.id).begins_with("road")).size()
	_ok(roads > 0 and lot._cards.size() == roads, "Road: only the road cars, all of them")
	lot._filter("gt")
	_ok(lot._cards.has("ford_mustang_gt3") and not lot._cards.has("lmdh_963"), "GT: the GT3s, no hypercar")
	lot._filter(MobileCars.SEARCH)
	lot.query = "vogt"
	lot._cars()
	var vogts := CarsDb.selectable().filter(func(c: Dictionary) -> bool: return str(c.name).to_lower().contains("vogt")).size()
	_ok(vogts > 0 and lot._cards.size() == vogts, "\"vogt\": only that maker's cars, all of them")

	# the upgrades: a page of their own, back to where they were opened from
	lot._choose(MINE)
	await _wait(0.2)
	await _press(lot, "Upgrade")
	_ok(app.screen == "m_upgrades" and _page() is MobileCars.Workshop, "Upgrade opens the parts' page")
	app.go_back()
	_ok(app.screen == "m_cars" and (_page() as MobileCars.Lot).id == MINE, "back: the garage, on the same car")
	app.show_menu()
	MobileCars.upgrades(app, MINE, func() -> void: if app.screen == "menu": app.show_menu())
	app.go_back()
	_ok(app.screen == "menu", "opened from the home: back to it (%s)" % app.screen)
	app.screen = "m_results"
	var results := Control.new()
	app.set_ui(results)
	MobileCars.upgrades(app, MINE, func() -> void: pass)
	await _wait(0.3)
	app.go_back()
	await _wait(0.4)
	_ok(app.screen == "m_results" and is_instance_valid(results) and _page() == results, "opened from the results: they come back as they were")
	MobileCars.upgrades(app, MINE, func() -> void: pass)
	app.show_menu()
	await _wait(0.4)
	_ok(not is_instance_valid(results), "gone home from there: the results are freed")

	# a new car: its entrance, skipped by a tap, then driven
	(p.garage.owned as Array).append(NEW)
	MobileCars.show(app)
	await _wait(0.2)
	var root := app.top_modal()
	_ok(root != null and not app.ui.visible, "a car not shown yet: its entrance over the garage")
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	(root as Control).gui_input.emit(tap)
	await _wait(0.1)
	_ok(_button(root, "Skip") == null and _button(root, "Drive it") != null, "a tap goes to its end")
	await _press(root, "Drive it")
	_ok(Garage.driven() == NEW and app.screen == "menu" and app.ui.visible and app.top_modal() == null, "Drive it: your car, on the home")
	_ok(Garage.unrevealed().is_empty(), "shown once")

	# the paint: of a car without driving it; a locked choice only tried on
	MobilePaint.show(app, MINE, func() -> void: MobileCars.show(app, MINE))
	await _wait(0.2)
	var booth := _page() as MobilePaint.Booth
	booth._pick("base", "#00a188")
	_ok(Garage.livery_of(MINE).base == "#00a188" and Garage.driven() == NEW and Settings.data.livery.base == Garage.FACTORY[NEW][0], "painted: that car, not the one you drive")
	var design: String = Garage.livery_of(MINE).design
	booth._pick_cat("design")
	booth._pick("design", "split")
	_ok(booth.worn.design == "split" and Garage.livery_of(MINE).design == design and _button(booth, "Wear it today") != null, "a locked design: on the car, not saved; what wins it is shown")
	booth._pick_cat("number")
	booth._pick("number", 99)
	for b: Node in booth.find_children("*", "Button", true, false):
		if (b as Button).tooltip_text == "Higher":
			b.pressed.emit()
	_ok(int(Garage.livery_of(MINE).number) == 1, "the number goes round after 99")
	for i in 12:
		booth._surprise()
		var l := Garage.livery_of(MINE)
		if not MobilePaint.unlocked("design:" + str(l.design)) or not MobilePaint.unlocked("finish:" + str(l.finish)) or l.base == l.accent:
			_ok(false, "a surprise paint gave something locked (%s)" % [l])
	await _press(booth, "Done")
	_ok(app.screen == "m_cars" and (_page() as MobileCars.Lot).id == MINE, "Done: back to the garage it was opened from")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
