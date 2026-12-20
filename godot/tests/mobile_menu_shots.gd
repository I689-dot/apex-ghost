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
	]

func _part(key: String) -> void:
	(app.ui.get_child(-1) as MobileCars.Workshop)._pick(key)

func _booth() -> MobilePaint.Booth:
	return app.ui.get_child(-1) as MobilePaint.Booth

func _tab(key: String) -> void:
	_booth()._pick_cat(key)
