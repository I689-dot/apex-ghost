extends Node
## The new phone menus' shared parts (2026-12-20): a button answers the moment it is pressed (it squashes and flashes)
## and springs back; every other button of the menus does too; the page left fades under the new one with its buttons
## dead; the menus draw at the display's rate while something moves; each car keeps its own paint; the career's next race;
## a claim's animation (what has no wallet pops up).
##   tools/godot/gd.sh tests/mobile_kit_test.gd   (APEX_MOBILE_UI is set here)

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	OS.set_environment("APEX_MOBILE_UI", "1")
	_run.call_deferred()

func _run() -> void:
	Settings.data.introCinematic = false
	Progression.dry = true
	Progression.reset_cache()
	Progression.data().login = {"streak": 1, "last": Progression.today()}
	var app: App = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await get_tree().create_timer(0.6).timeout
	var taps := app.ui.find_children("*", "Button", true, false)
	_ok(taps.size() >= 12 and taps.all(func(b: Node) -> bool: return b is MobileKit.Tap), "the home's %d buttons are all Taps" % taps.size())
	var shop: Button = taps.filter(func(b: Node) -> bool: return b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "Shop"))[0]
	var kids := shop.get_child_count(true)
	shop.button_down.emit()
	_ok(shop.get_child_count(true) == kids + 1 and MobileKit.lively(), "pressed: a flash at once, the menus at the display's rate")
	await get_tree().create_timer(0.1).timeout
	_ok(shop.offset_transform_scale.x < 0.99, "and it is squashed (%.2f)" % shop.offset_transform_scale.x)
	shop.button_up.emit()
	await get_tree().create_timer(0.5).timeout
	_ok(is_equal_approx(shop.offset_transform_scale.x, 1.0) and shop.get_child_count(true) == kids, "let go: back to its size, the flash gone")
	var old := app.ui.get_child(0)
	shop.pressed.emit()
	_ok(app.screen == "m_store" and old.get_parent() == app.leaving and app.ui.get_child_count() == 1, "the store is there at once, the home fading under it")
	_ok(not (old as Control).is_queued_for_deletion() and (old as Control).get_mouse_filter_with_override() == Control.MOUSE_FILTER_IGNORE, "nothing of the page left can be pressed")
	await get_tree().create_timer(0.5).timeout
	_ok(app.leaving.get_child_count() == 0, "and it is gone")
	var plain := UIKit.button("x")
	app.overlay_layer.add_child(plain)
	_ok(plain.has_meta("feel"), "a button of the older windows answers too")
	# a car's own paint
	var a := Garage.driven()
	var b := "ferrari_296_gt3_verstappen"
	Settings.data.livery.base = "#123456"
	_ok(Garage.livery_of(b).base == Garage.FACTORY[b][0], "a car never painted wears its own colours")
	Garage.drive(b)
	_ok(Settings.data.lastCar == b and Settings.data.livery.base == Garage.FACTORY[b][0] and Garage.livery_of(a).base == "#123456", "driving it takes its paint, the one before keeps its")
	Settings.data.livery.base = "#00ff00"
	Garage.drive(a)
	_ok(Settings.data.livery.base == "#123456" and Garage.livery_of(b).base == "#00ff00", "and back")
	# the career's next race
	_ok(Progression.next_race() == ["rookie_cup", 0], "a new driver: the Rookie Cup's first race")
	Progression.data().cups = {"rookie_cup": [3, 1, 2]}
	_ok(Progression.next_race() == ["rookie_cup", 1], "every race with a star: the one with the fewest")
	Progression.data().bosses = {"rookie_cup": true}
	_ok(Progression.next_race() == ["d_trophy", 0], "its rival beaten: the next cup")
	# a claim: what has no wallet pops up where it was pressed, quickly, and goes (the credits' flight is not seen here:
	# a dry progression's balance does not move)
	app.show_menu()
	await get_tree().create_timer(0.6).timeout
	var before := app.overlay_layer.get_child_count()
	MobileKit.press_at = MobileKit.v(30.0, 20.0)
	MobileHome.claim(app, func() -> Array: return MobileHome.other_lines([500, 150]))
	await get_tree().create_timer(0.5).timeout
	var chips := app.overlay_layer.get_children().filter(func(c: Node) -> bool: return c is PanelContainer and c.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "150 pass XP"))
	_ok(chips.size() == 1 and (chips[0] as Control).modulate.a > 0.5, "the pass XP pops up")
	_ok(app.top_modal() == null, "nothing to close: the player is not held")
	await get_tree().create_timer(1.4).timeout
	_ok(app.overlay_layer.get_child_count() == before, "all gone within 1.9 s")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
