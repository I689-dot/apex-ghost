extends Node
## The phone's paint shop (MobilePaint, 2026-11-25): a choice goes on your paint; a career prize not yet won is only
## tried on (your saved paint keeps its own) until it is worn for the day (as after its ad); a prize won is yours.
## In memory only (Progression.dry, the runner's Settings.testing).
##   tools/godot/gd.sh tests/mobile_paint_test.gd

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	Settings.data.introCinematic = false
	Progression.dry = true
	Progression.reset_cache()
	Progression.data().login = {"streak": 1, "last": Progression.today()}
	Settings.data.livery = {"base": "#c8102e", "accent": "#f2f2f2", "finish": "gloss", "design": "plain", "rims": "#1c1c1e", "calipers": "#ffd60a", "number": 7, "showNumber": true, "numberColor": "#ffffff", "aero": "carbon"}
	var app = load("res://scripts/app/app.gd").new()
	add_child(app)
	await get_tree().create_timer(0.5).timeout
	MobilePaint.show(app)
	await get_tree().create_timer(0.5).timeout
	_ok(app.screen == "m_paint", "the paint shop opens")
	_ok(not MobilePaint.unlocked("finish:pearl"), "pearl is a career prize, locked at the start")
	_ok(MobilePaint.unlocked("finish:metallic"), "metallic is free")
	MobilePaint._wear_for_today("finish:pearl")
	_ok(MobilePaint.unlocked("finish:pearl"), "worn for the day after its ad")
	Progression.data().cups = {"rookie_cup": [3, 3, 3], "d_trophy": [3, 3, 3, 3]}
	_ok(MobilePaint.unlocked("design:split"), "18 career stars win the split design")
	Progression.data().bosses = {"rookie_cup": true}
	_ok(MobilePaint.unlocked("design:chevron"), "beating the Rookie Cup's rival wins the chevron")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
