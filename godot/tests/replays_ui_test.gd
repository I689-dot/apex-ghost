extends Node
## The phone's Replays tab (ReplaysUI on the driver page): the saved sessions newest first, the filters, the star, delete
## asked first, and a replay of a circuit no longer in the game (the Nürburgring's short and 24 h layouts, 2026-12-23):
## listed, its Watch saying so instead of loading. Headless, no server.
##   tools/godot/gd.sh tests/replays_ui_test.gd   (APEX_MOBILE_UI is set here)

var failures := 0
var app: App

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	OS.set_environment("APEX_MOBILE_UI", "1")
	_run.call_deferred()

func _wait(s: float = 0.2) -> void:
	await get_tree().create_timer(s).timeout

func _texts(n: Node) -> Array:
	return n.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.is_visible_in_tree()).map(func(l: Label) -> String: return l.text)

func _buttons(root: Node, words: String) -> Array:
	return root.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
		return b.is_visible_in_tree() and not b.is_queued_for_deletion() and (b.tooltip_text == words or _texts(b).has(words)))

func _save(track: String, kind: String) -> String:
	var rp := Replay.new()
	rp.clear(["me", "b1"])
	var poses := PackedFloat32Array()
	poses.resize(2 * Replay.STRIDE)
	for i in 60:
		rp.add(i * 50.0, poses)
	return ReplayLog.save(rp, {"race": {"trackId": track, "kind": kind}, "room": {}, "me": "me"}, {"trackId": track, "carId": "", "kind": kind, "position": 2, "field": 2, "bestLapMs": 99000.0, "rivals": ["Bo"]})

func _run() -> void:
	Settings.data.introCinematic = false
	Progression.dry = true
	Progression.reset_cache()
	Progression.data().login = {"streak": 1, "last": Progression.today()}
	for e: Dictionary in ReplayLog.entries():
		ReplayLog.remove(str(e.id))
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await _wait(0.6)
	var old := _save("nurburgring_24h", "race")
	var quali := _save("zandvoort", "qualifying")
	var race := _save("zandvoort", "race")
	ReplayLog.flush()
	MobileProfile.show(app, "replays")
	await _wait()
	_ok(_buttons(app.ui, "Watch").size() == 3, "three replays listed")
	var heads := _texts(app.ui).filter(func(t: String) -> bool: return t.contains(" · Race") or t.contains(" · Qualifying"))
	_ok(heads.size() == 3 and heads[0].ends_with("Race") and heads[1].ends_with("Qualifying"), "newest first: %s" % str(heads))
	_ok(_texts(app.ui).any(func(t: String) -> bool: return t.begins_with("This circuit is no longer in the game")), "the retired circuit's replay says so")
	(_buttons(app.ui, "Races")[0] as Button).pressed.emit()
	await _wait()
	_ok(_buttons(app.ui, "Watch").size() == 2, "Races: the two races")
	(_buttons(app.ui, "Kept")[0] as Button).pressed.emit()
	await _wait()
	_ok(_buttons(app.ui, "Watch").is_empty() and _texts(app.ui).has("Nothing here yet."), "Kept: none yet")
	(_buttons(app.ui, "All")[0] as Button).pressed.emit()
	await _wait()
	# the star of the second row (the qualifying)
	(_buttons(app.ui, "Keep this replay")[1] as Button).pressed.emit()
	await _wait()
	_ok(ReplayLog.is_kept(quali) and not ReplayLog.is_kept(race), "the star keeps that one")
	_ok(_buttons(app.ui, "Unstar").size() == 1, "and shows it kept")
	# the retired one: Watch says so, nothing loads
	(_buttons(app.ui, "Watch")[2] as Button).pressed.emit()
	await _wait()
	_ok(app.screen == "m_profile" and app.session == null, "a retired circuit's replay does not load")
	_ok(_texts(app.toasts).any(func(t: String) -> bool: return t.contains("no longer in the game")), "and says why")
	# delete: asked first, then gone with its file
	(_buttons(app.ui, "Delete")[2] as Button).pressed.emit()
	await _wait()
	_ok(app.top_modal() != null and ReplayLog.listed(old), "delete asks first")
	var yes := _buttons(app.overlay_layer, "Delete").filter(func(b: Button) -> bool: return b.tooltip_text == "")
	(yes[0] as Button).pressed.emit()
	await _wait()
	_ok(not ReplayLog.listed(old) and not FileAccess.file_exists(ReplayLog._path(old)) and _buttons(app.ui, "Watch").size() == 2, "deleted, the list drawn again")
	for e: Dictionary in ReplayLog.entries():
		ReplayLog.remove(str(e.id))
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
