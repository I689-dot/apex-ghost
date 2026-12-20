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
	get_tree().quit(0)

## [name, how to open it, seconds to settle]
func _screens() -> Array:
	return [
		["garage", func() -> void: Garage.drive(VANGUARD); MobileCars.show(app), 4.0],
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
	] + _shop_screens() + _driver_screens()

## The store, the pass, the rewards and their windows.
func _shop_screens() -> Array:
	var out: Array = []
	for c: String in ["foryou", "cars", "coins", "cosmetics", "vip", "free", "codes"]:
		out.append(["shop_" + c, func() -> void: MobileStore.show(app, c), 5.0 if c == "cars" or c == "cosmetics" else 1.5])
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
