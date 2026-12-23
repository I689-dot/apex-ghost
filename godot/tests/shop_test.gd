extends Node
## The phone garage's and store's money (the audit, A-TEST-6: no test before): a car or a part takes exactly its price,
## once, is refused when the credits are one short and never leaves the balance below zero; a second call charges
## nothing; it all comes back from the saved files; blueprints unlock a car for nothing at their number; the store's
## free things are given once (a day, or each one earned); and a part gives a car what its line promises, in the specs
## the physics reads. Writes user://career.json and progression.json: run through gd.sh (a user folder of its own).
##   tools/godot/gd.sh tests/shop_test.gd

const START := 5000000
var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

## Sets the balance, as the career keeps it.
func _credits(n: int) -> void:
	var c := CareerData.load_career()
	c.coins = n
	CareerData.save_career(c)

## The app closed and opened again: everything read from the files.
func _reload() -> void:
	Progression.reset_cache()

func _locked() -> Array:
	return CarsDb.selectable().map(func(c: Dictionary) -> String: return c.id).filter(func(id: String) -> bool: return not Garage.owns(id))

func _ready() -> void:
	if OS.get_environment("XDG_DATA_HOME") == "" and OS.get_name() == "Linux":
		print("FAIL run through tools/godot/gd.sh (it writes the career)")
		get_tree().quit(1)
		return
	_run.call_deferred()

func _run() -> void:
	JsonFile.remove(Progression.SAVE_PATH)
	JsonFile.remove(CareerData.SAVE_PATH)
	_reload()
	_cars()
	_blueprints()
	_parts()
	_specs()
	_free_things()
	_trial()
	await _upgrade_button()
	await _double_presses()
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)

func _cars() -> void:
	_ok(Garage.owned().size() == 2 and Progression.credits() == 100000, "a new driver: %d cars, %d credits" % [Garage.owned().size(), Progression.credits()])
	var bad: Array = []
	for id: String in _locked():
		var price := Garage.price(id)
		_credits(price - 1)
		if Garage.buy(id) or Garage.owns(id) or Progression.credits() != price - 1:
			bad.append("%s sold one credit short" % id)
		_credits(price + 7)
		if not Garage.buy(id) or not Garage.owns(id) or Progression.credits() != 7:
			bad.append("%s: %d left of %d + 7" % [id, Progression.credits(), price])
		_credits(START)
		if Garage.buy(id) or Progression.credits() != START:
			bad.append("%s charged twice" % id)
		_reload()
		if not Garage.owns(id) or Garage.owned().count(id) != 1 or Progression.credits() != START:
			bad.append("%s after a reload: owned %s" % [id, Garage.owned().count(id)])
	_ok(bad.is_empty(), "every car: its exact price, refused one short, charged once, still yours after a reload %s" % [bad])
	_ok(_locked().is_empty(), "the whole line-up can be bought")
	# the last credits: nothing below zero
	var g := Garage._g()
	(g.owned as Array).erase("2024_porsche_992_gt3_r")
	_credits(Garage.price("2024_porsche_992_gt3_r"))
	_ok(Garage.buy("2024_porsche_992_gt3_r") and Progression.credits() == 0, "a car for the last credits leaves 0")

func _blueprints() -> void:
	var id := "2024_porsche_992_gt3_r"
	(Garage._g().owned as Array).erase(id)
	_credits(123)
	var need := Garage.blueprints_needed(id)
	_ok(not Garage.add_blueprints(id, need - 1) and not Garage.owns(id) and Garage.blueprints(id) == need - 1, "one blueprint short: still locked")
	_reload()
	_ok(Garage.blueprints(id) == need - 1, "the blueprints are kept over a reload (%d)" % Garage.blueprints(id))
	_ok(not Garage.add_blueprints(id, 0) and not Garage.add_blueprints(id, -5) and Garage.blueprints(id) == need - 1, "none or fewer than none change nothing")
	_ok(Garage.add_blueprints(id, 1) and Garage.owns(id) and Progression.credits() == 123, "the last one unlocks it, for no credits")
	_ok(not Garage.add_blueprints(id, 10) and Garage.owned().count(id) == 1, "more of them do not unlock it again")
	_ok(Garage.grant_goal(5).is_empty(), "every car owned: no car to collect for")

func _parts() -> void:
	var bad: Array = []
	for c: Dictionary in CarsDb.selectable():
		var id: String = c.id
		var factor: float = Garage.RARITY_FACTOR[Garage.rarity(id)]
		# a car of a class that takes no parts sells none, whatever the credits or the ads
		if not Garage.upgradable(id):
			_credits(START)
			for p: Array in Garage.PARTS:
				if Garage.upgrade(id, p[0]) or Garage.upgrade(id, p[0], true) or Garage.stage(id, p[0]) != 0 or Progression.credits() != START:
					bad.append("%s (no parts in its class) sold %s" % [id, p[0]])
			if Garage.can_upgrade(id):
				bad.append("%s (no parts in its class) offers upgrades" % id)
			continue
		for p: Array in Garage.PARTS:
			for i in Garage.MAX_STAGE:
				var cost := Garage.stage_cost(id, p[0])
				if cost != roundi(Garage.STAGE_CREDITS * (i + 1) * factor):
					bad.append("%s %s stage %d costs %d" % [id, p[0], i + 1, cost])
				_credits(cost - 1)
				if Garage.upgrade(id, p[0]) or Garage.stage(id, p[0]) != i or Progression.credits() != cost - 1:
					bad.append("%s %s sold one credit short" % [id, p[0]])
				_credits(cost)
				if not Garage.upgrade(id, p[0]) or Garage.stage(id, p[0]) != i + 1 or Progression.credits() != 0:
					bad.append("%s %s stage %d: %d left" % [id, p[0], i + 1, Progression.credits()])
			_credits(START)
			if Garage.upgrade(id, p[0]) or Garage.upgrade(id, p[0], true) or Progression.credits() != START:
				bad.append("%s %s past the last stage" % [id, p[0]])
	_ok(bad.is_empty(), "every car's parts: each stage its exact price, refused one short, none past the last %s" % [bad.slice(0, 4)])
	_ok(Garage.ad_stages_left() == Garage.AD_STAGES_DAY, "a refused stage uses none of the day's ads")
	var id0: String = CarsDb.selectable()[0].id
	_reload()
	_ok(Garage.stage(id0, "tyres") == Garage.MAX_STAGE and Garage.stars(id0) == 3, "the stages come back from the save")
	# by an ad: no credits, so many a day
	Garage._g().upg = {}
	_credits(50)
	var ads := 0
	while ads < 10 and Garage.upgrade(id0, "engine", true):
		ads += 1
	_reload()
	_ok(ads == Garage.AD_STAGES_DAY and Garage.stage(id0, "engine") == ads and Progression.credits() == 50 and Garage.ad_stages_left() == 0, "by ads: %d a day, no credits, still none left after a reload" % ads)
	(Garage._g().owned as Array).erase(id0)
	_credits(START)
	_ok(not Garage.upgrade(id0, "engine") and not Garage.can_upgrade(id0) and Progression.credits() == START, "no parts for a car that is not yours")
	(Garage._g().owned as Array).append(id0)

## The specs the physics gets, the lobby's setup applied first as the session does, against each part's own line.
func _specs() -> void:
	var bad: Array = []
	var num := RegEx.create_from_string("([0-9.]+)")
	for c: Dictionary in CarsDb.selectable():
		var id: String = c.id
		var plain := CarSetup.apply_setup(c, Settings.data.carSetup)
		Garage._g().upg = {}
		if Garage.apply_upgrades(plain) != plain:
			bad.append("%s changed without parts" % id)
		# a car of a class that takes no parts (one-make, spec, prototype) is never changed by them
		if not Garage.upgradable(id):
			for p: Array in Garage.PARTS:
				Garage._g().upg = {id: {p[0]: float(Garage.MAX_STAGE)}}
				if Garage.apply_upgrades(plain) != plain:
					bad.append("%s (no parts in its class) changed by %s" % [id, p[0]])
			continue
		for p: Array in Garage.PARTS:
			for stage: int in [1, 3, Garage.MAX_STAGE]:
				Garage._g().upg = {id: {p[0]: float(stage)}} # (a float, as a save gives it back)
				var said := num.search(str(p[3])).get_string().to_float()
				var v := _vehicle(Garage.apply_upgrades(plain))
				var v0 := _vehicle(plain)
				var want := {"torque": 1.0, "power": 1.0, "mass": 1.0, "grip": 1.0, "shift": 0.0}
				match str(p[0]):
					"engine", "turbo":
						want.torque = 1.0 + said / 100.0 * stage
						want.power = want.torque
					"gearbox": want.shift = -said * stage
					"weight": want.mass = 1.0 - said / 100.0 * stage
					"tyres": want.grip = 1.0 + said / 100.0 * stage
				var got := {"torque": v.torque / v0.torque, "power": v.power / v0.power, "mass": v.mass / v0.mass, "grip": v.grip / v0.grip, "shift": v.shift - v0.shift}
				for k: String in want:
					if absf(float(want[k]) - float(got[k])) > 1e-4:
						bad.append("%s %s %d: %s %.4f, said %.4f" % [id, p[0], stage, k, got[k], want[k]])
				if Garage.upgrade_pr(id) != int(p[2]) * stage:
					bad.append("%s %s rating" % [id, p[0]])
	_ok(bad.is_empty(), "every part gives the car what its line says, and nothing else %s" % [bad.slice(0, 5)])
	Garage._g().upg = {}

func _vehicle(car: Dictionary) -> Dictionary:
	var v := Vehicle.new()
	v.setup_car(car, null, {}, null)
	var peak := 0.0
	for pt: Array in v.drivetrain.s.torqueCurve:
		peak = maxf(peak, float(pt[1]))
	var out := {"torque": peak, "power": float(v.specs.powerKw), "mass": v.mass_kg, "grip": float(v.specs.tyreGrip), "shift": float(v.drivetrain.s.shiftTimeMs)}
	v.free()
	return out

func _free_things() -> void:
	# (a car still to collect for: with every car owned a blueprint reward has nowhere to go and gives nothing)
	(Garage._g().owned as Array).erase("2024_porsche_992_gt3_r")
	_credits(0)
	_ok(not Shop.claim_gift().is_empty() and Progression.credits() == 5000, "the day's gift: 5,000 credits")
	_reload()
	_ok(Shop.claim_gift().is_empty() and Progression.credits() == 5000, "once a day, over a reload too")
	var packs := 0
	var empty := 0
	while packs < 10 and Shop.free_packs_left() > 0:
		packs += 1
		if Shop.open_free_pack() == "":
			empty += 1
	var after := Progression.credits()
	_reload()
	_ok(packs == Shop.FREE_PACKS_DAY and empty == 0 and Shop.open_free_pack() == "" and Progression.credits() == after, "%d free packs a day, %d of them empty" % [packs, empty])
	_credits(0)
	var steps := 0
	var sum := 0
	for s: Array in Shop.LADDER:
		steps += int(s[0])
		if s[1][0] == "credits":
			sum += int(s[1][1])
	for i in steps + 5:
		Shop.ladder_watched()
	_ok(Progression.credits() == sum, "the ad relay pays its steps once: %d of %d credits" % [Progression.credits(), sum])
	_credits(0)
	Progression.data().chests = 1
	var r := Progression.open_chest()
	_ok(Progression.credits() == int(r[0]) and Progression.open_chest().is_empty() and Progression.credits() == int(r[0]), "a chest opens once, for the credits it shows (%d)" % int(r[0]))
	_credits(0)
	var goal: Dictionary = Progression.data().contracts[0]
	_ok(Progression.claim_contract(0).is_empty() and Progression.credits() == 0, "a goal not reached pays nothing")
	goal.progress = goal.target
	var paid: int = Progression.claim_contract(0)[0]
	_reload()
	_ok(Progression.claim_contract(0).is_empty() and Progression.credits() == paid, "a goal reached pays once (%d)" % Progression.credits())

## A car on trial that is then bought: it is yours, so the end of the trial must not take it out of your hands.
func _trial() -> void:
	var id := "ferrari_296_gt3_verstappen"
	var mine: String = Garage.STARTERS[0]
	(Garage._g().owned as Array).erase(id)
	Settings.data.lastCar = mine
	Garage.try_car(id)
	Garage.end_trial()
	_ok(str(Settings.data.lastCar) == mine and not Garage.usable(id), "a trial ends: your own car back")
	Garage.try_car(id)
	_credits(Garage.price(id))
	_ok(Garage.buy(id) and Progression.credits() == 0, "a car bought during its trial takes its price")
	Garage.end_trial()
	_ok(Garage.owns(id) and str(Settings.data.lastCar) == id, "and you still drive it after the race (%s)" % Settings.data.lastCar)

## The upgrade window's button pressed twice before it is drawn again: one stage, at the price it shows.
func _upgrade_button() -> void:
	Settings.data.introCinematic = false
	var app: App = load("res://scripts/app/app.gd").new()
	add_child(app)
	for i in 6:
		await get_tree().process_frame
	var id: String = Garage.STARTERS[0]
	Garage._g().upg = {}
	_credits(START)
	var cost := Garage.stage_cost(id, "engine")
	MobileCars.upgrades(app, id, func() -> void: pass)
	for i in 3:
		await get_tree().process_frame
	var up := _buy_button(app.ui, StoreScreen.fmt(cost))
	_ok(up != null, "the upgrade window shows the price %s" % StoreScreen.fmt(cost))
	if up == null:
		return
	up.grab_focus()
	for i in 2:
		for down: bool in [true, false]:
			var e := InputEventKey.new()
			e.keycode = KEY_ENTER
			e.physical_keycode = KEY_ENTER
			e.pressed = down
			get_viewport().push_input(e, true)
	_ok(Garage.stage(id, "engine") == 1 and START - Progression.credits() == cost, "Enter twice in one frame: %d stage(s), %d credits for a price of %d" % [Garage.stage(id, "engine"), START - Progression.credits(), cost])

## A double tap's second press (DOUBLE_S after the first) that lands on a price drawn since the first: it buys nothing;
## a press that comes later, on purpose, does (the audit, A-ECON-4).
const DOUBLE_S := 0.2
const ON_PURPOSE_S := 0.65

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _tap(b: Button) -> void:
	if b == null:
		_ok(false, "the button to tap is there")
		return
	var at := b.get_global_rect().get_center()
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = down
		get_viewport().push_input(e, true)

func _key(k: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		get_viewport().push_input(e, true)

func _clear(app: App) -> void:
	for c: Node in app.overlay_layer.get_children():
		if c.has_meta("modal"):
			c.queue_free()
	await _wait(ON_PURPOSE_S)

func _named(root: Node, text: String) -> Button:
	for b: Node in root.find_children("*", "Button", true, false):
		if not (b as Button).is_visible_in_tree():
			continue
		if (b as Button).text.to_upper() == text.to_upper():
			return b
		for l: Node in b.find_children("*", "Label", true, false):
			if (l as Label).text.to_upper() == text.to_upper():
				return b
	return null

func _double_presses() -> void:
	var app: App = get_children().filter(func(c: Node) -> bool: return c is App)[0]
	var id: String = Garage.STARTERS[0]
	var price := func() -> String: return StoreScreen.fmt(Garage.stage_cost(id, "engine"))
	for how: String in ["tap", "Enter"]:
		await _clear(app)
		Garage._g().upg = {}
		_credits(START)
		MobileCars.upgrades(app, id, func() -> void: pass)
		await _wait(0.1)
		var first := _buy_button(app.ui, price.call())
		if how == "tap":
			_tap(first)
		else:
			first.grab_focus()
			_key(KEY_ENTER)
		await _wait(DOUBLE_S)
		var one := Garage.stage(id, "engine")
		# (the window drawn again: the second press is on the new button; for the keys wherever the focus is)
		if how == "tap":
			_tap(_buy_button(app.ui, price.call()))
		else:
			_key(KEY_ENTER)
		await get_tree().process_frame
		_ok(one == 1 and Garage.stage(id, "engine") == 1, "%s twice, %.1f s apart, on Upgrade: one stage (%d, then %d)" % [how, DOUBLE_S, one, Garage.stage(id, "engine")])
		# (from the first press: the one refused in between does not count)
		await _wait(ON_PURPOSE_S - DOUBLE_S)
		if how == "tap":
			_tap(_buy_button(app.ui, price.call()))
		else:
			_key(KEY_ENTER)
		await get_tree().process_frame
		_ok(Garage.stage(id, "engine") == 2, "and %s again after %.2f s: the next stage (%d)" % [how, ON_PURPOSE_S, Garage.stage(id, "engine")])
	# the button that opens the window, pressed twice: the second lands on the price
	await _clear(app)
	Garage._g().upg = {}
	_credits(START)
	Settings.data.lastCar = id
	for c: String in Garage.unrevealed():
		Garage.mark_revealed(c)
	MobileCars.show(app, id)
	await _wait(ON_PURPOSE_S)
	_tap(_named(app.ui, I18n.t("Upgrade")))
	await _wait(DOUBLE_S)
	_tap(_buy_button(app.ui, price.call()))
	await get_tree().process_frame
	_ok(Garage.stage(id, "engine") == 0 and Progression.credits() == START, "a double tap that opens the window buys nothing in it (%d credits)" % (START - Progression.credits()))
	# an ad's Claim, pressed twice: the second lands on the window under the ad (the day's ads are used up above)
	await _clear(app)
	Garage._g().adStages = 0
	MobileCars.upgrades(app, id, func() -> void: pass)
	await _wait(ON_PURPOSE_S)
	_tap(_named(app.ui, I18n.t("Watch ad")))
	await _wait(MobileAds.REWARDED_S + 0.6)
	_tap(_named(app.overlay_layer, I18n.t("Claim reward")))
	await _wait(DOUBLE_S)
	_tap(_buy_button(app.ui, price.call()))
	await get_tree().process_frame
	_ok(Garage.stage(id, "engine") == 1 and Progression.credits() == START, "a double tap on an ad's Claim: its stage, no second one for credits (%d stages, %d credits)" % [Garage.stage(id, "engine"), START - Progression.credits()])
	# a car: bought once, its reveal over it
	await _clear(app)
	var car := "bmw_m4_gt3_evo_2026"
	(Garage._g().owned as Array).erase(car)
	MobileCars.show(app, car)
	await _wait(ON_PURPOSE_S)
	_tap(_buy_button(app.ui, StoreScreen.fmt(Garage.price(car))))
	await _wait(DOUBLE_S)
	_ok(Garage.owns(car) and START - Progression.credits() == Garage.price(car), "a car's Buy button takes a press (%d credits)" % (START - Progression.credits()))
	# an item for coins: Unlock opens the window whose own button spends them
	await _clear(app)
	var it: Dictionary = StoreScreen.ITEMS[0]
	var coins := StoreScreen.preview_coins
	var unlock := I18n.t("Unlock for {n} coins", {"n": StoreScreen.fmt(int(it.price))})
	StoreScreen.spend_item(app, it, func() -> void: pass)
	await _wait(DOUBLE_S)
	_tap(_named(app.overlay_layer, unlock))
	await get_tree().process_frame
	_ok(StoreScreen.preview_coins == coins, "a double tap on an item's Unlock spends no coins (%d)" % (coins - StoreScreen.preview_coins))
	await _wait(ON_PURPOSE_S)
	var again := _named(app.overlay_layer, unlock)
	if again != null:
		_tap(again)
	_ok(StoreScreen.preview_coins == coins - int(it.price), "a press on purpose does (%d)" % (coins - StoreScreen.preview_coins))

func _buy_button(root: Node, price: String) -> Button:
	for b: Node in root.find_children("*", "Button", true, false):
		if (b as Button).text.contains(price):
			return b
		for l: Node in b.find_children("*", "Label", true, false):
			if (l as Label).text.contains(price):
				return b
	return null
