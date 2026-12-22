extends Node
## The launch's logo (the user, 2026-12-22: a black screen, then a grey one, before the game showed anything): the
## engine's splash and the app's own cover show the same picture on the same colour, the cover is over everything from
## the app's first frame, and it goes once there is something under it.

var _fails := 0

func _ok(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		_fails += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	_ok(bool(ProjectSettings.get_setting("application/boot_splash/show_image")), "the engine's splash shows a picture")
	_ok(str(ProjectSettings.get_setting("application/boot_splash/image")) == App.BOOT_LOGO, "the app's own logo")
	_ok((ProjectSettings.get_setting("application/boot_splash/bg_color") as Color).is_equal_approx(App.BOOT_BG), "on the same colour")
	_ok((ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color") as Color).is_equal_approx(App.BOOT_BG), "and the empty window's colour is that one, not grey")
	Settings.data.introCinematic = false
	var app: App = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	var covers := app.get_children().filter(func(n: Node) -> bool: return n is CanvasLayer and (n as CanvasLayer).layer == 120)
	_ok(covers.size() == 1, "the logo is up in the app's first frame")
	var layers := app.get_children().filter(func(n: Node) -> bool: return n is CanvasLayer).map(func(n: Node) -> int: return (n as CanvasLayer).layer)
	_ok(layers.max() == 120, "over every other layer")
	await get_tree().create_timer(1.0).timeout
	_ok(covers.is_empty() or not is_instance_valid(covers[0]), "and gone once the menu is there")
	print("%d failures" % _fails)
	get_tree().quit(1 if _fails > 0 else 0)
