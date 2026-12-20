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
