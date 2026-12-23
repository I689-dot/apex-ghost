extends Node
## The phone's race HUD in a real race (rendered, off-screen): a local room with bots, the full RaceSession driven by
## the AI, the HUD and the touch controls over it as the app lays them out on a phone. Saves pictures, and measures what
## the rear-view mirror costs the phone's renderer (its viewport's GPU time, the frame's).
##   APEX_TOUCH=1 tools/godot/offscreen.sh --path godot --rendering-method gl_compatibility --resolution 1616x720
##     res://tests/runner.tscn -- res://tests/phone_hud_shot.gd <out dir> [seconds]
## MIRROR=0: the mirror switched off (the setting). PANEL=1: the car panel (tyres, damage, setup) opened for the picture,
## with the fuel rule on and, near the end, a knock on the nose (DAMAGE=0: none) so every row of it has a real value.
## The car starts on the track (TELEPORT=<m> along the lap, 300 by default), driven by the AI.
## PIT=1: the pit menu (pit_menu.png) and its service page (pit_service.png) instead, the car panel closed by it.
## TRACK=<id>, QUALITY=<preset>, CAMERA=<cockpit|chase|...>.

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _find(msgs: Array, t: String) -> Array:
	return msgs.filter(func(m: Variant) -> bool: return m is Dictionary and m.t == t)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[1] if args.size() > 1 else "user://"
	var seconds := float(args[2]) if args.size() > 2 else 12.0
	Settings.data.mirror = OS.get_environment("MIRROR") != "0"
	if OS.get_environment("QUALITY") != "":
		Settings.data.quality = OS.get_environment("QUALITY")
		Settings.data.graphics = {}
	if OS.get_environment("CAMERA") != "":
		Settings.data.camera = OS.get_environment("CAMERA")
	Settings.data.introCinematic = false
	var msgs: Array = []
	LocalRoom.create()
	var conn := Connection.new().setup(LocalRoom.LOCAL_CODE, "Max")
	add_child(conn)
	conn.message.connect(func(m: Variant) -> void: msgs.append(m))
	await conn.connect_to_room()
	conn.send_json({"t": "selectCar", "carId": OS.get_environment("CAR_ID") if OS.get_environment("CAR_ID") != "" else CarsDb.selectable()[0].id})
	for i in 3:
		conn.send_json({"t": "addBot"})
	if OS.get_environment("PANEL") != "":
		conn.send_json({"t": "setRules", "rules": {"fuel": true}})
	conn.send_json({"t": "ready", "ready": true})
	await get_tree().create_timer(0.3).timeout
	var cond := {"t": "setConditions", "weather": "clear", "time": "midday", "changes": "off"}
	if OS.get_environment("TRACK") != "":
		cond.trackId = OS.get_environment("TRACK")
	conn.send_json(cond)
	conn.send_json({"t": "start"})
	await get_tree().create_timer(0.3).timeout
	conn.send_json({"t": "briefed"})
	await get_tree().create_timer(0.5).timeout
	var setups := _find(msgs, "raceSetup")
	if setups.is_empty():
		print("FAIL no raceSetup")
		get_tree().quit(1)
		return
	var welcome: Dictionary = _find(msgs, "welcome")[0]
	var room: Dictionary = _find(msgs, "room").back().room if not _find(msgs, "room").is_empty() else welcome.room
	var session := RaceSession.new(setups.back().race, room, welcome.you, CarsDb.file(), conn, {"on_fatal": func(m: String) -> void: print("FATAL: ", m)})
	add_child(session)
	await session.load_session(func(_l: float, _t: float, _lbl: String) -> void: pass)
	# the HUD and the touch controls on their layers, as App.start_race puts them
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 5
	add_child(hud_layer)
	hud_layer.add_child(session.hud)
	UIKit.full(session.hud)
	var touch_layer := CanvasLayer.new()
	touch_layer.layer = 6
	add_child(touch_layer)
	var touch := TouchControls.new()
	touch_layer.add_child(touch)
	touch.set_active(true)
	session.start()
	if session.cinematic != null:
		session.cinematic.skip()
	var pt := TrackMath.point_at_distance(session.track_data, float(OS.get_environment("TELEPORT")) if OS.get_environment("TELEPORT") != "" else 300.0)
	session.vehicle.place(pt.x, pt.y + 0.5, pt.z, pt.yaw)
	session.autodrive = AiDriver.new(session.track_data, session.vehicle, 0.95, 0.0)
	print("viewport %s, touch rect %s, hud %s, window %s" % [get_viewport().get_visible_rect().size, touch.get_viewport_rect().size, session.hud.size, DisplayServer.window_get_size()])
	for w: TouchControls.Widget in touch.widgets:
		if w.name in ["throttle", "brake", "steer", "car"]:
			print("touch widget %s at %s" % [w.name, w.rect])
	_ok(UIKit.touch(), "a touch screen (APEX_TOUCH)")
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var mrid := session.mirror.viewport.get_viewport_rid() if session.mirror != null else RID()
	if mrid.is_valid():
		RenderingServer.viewport_set_measure_render_time(mrid, true)
	var elapsed := 0.0
	var frames := 0
	var dt_sum := 0.0
	var gpu_main := 0.0
	var gpu_mirror := 0.0
	var shown := 0
	var draws := 0.0
	var prims := 0.0
	while elapsed < seconds:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
		if OS.get_environment("PANEL") != "" and OS.get_environment("DAMAGE") != "0" and elapsed > seconds - 3.0 and session.damage.version == 0:
			session.impact_damage(session.vehicle.mass * 7.0, -session.vehicle.global_transform.basis.z)
		if elapsed > seconds * 0.4:
			frames += 1
			dt_sum += get_process_delta_time()
			gpu_main += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			if mrid.is_valid():
				gpu_mirror += RenderingServer.viewport_get_measured_render_time_gpu(mrid)
			if session.mirror != null and session.mirror.rect.visible:
				shown += 1
			draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	print("mirror setting %s (redrawn every %d frames): shown in %d of %d frames; frame %.2f ms, GPU main %.2f ms, mirror %.2f ms, %.0f draw calls, %.0f k primitives a frame" % [Settings.data.mirror, session.mirror.every if session.mirror != null else 0, shown, frames, dt_sum / maxf(1, frames) * 1000.0, gpu_main / maxf(1, frames), gpu_mirror / maxf(1, frames), draws / maxf(1, frames), prims / maxf(1, frames) / 1000.0])
	if Settings.data.mirror and session.mirror != null:
		_ok(shown > frames / 2, "the rear-view mirror is on the phone's screen with the setting on")
	if OS.get_environment("PANEL") != "" and session.hud.has_method("open_car_panel"):
		session.hud.call("open_car_panel", true)
		for i in 30:
			await get_tree().process_frame
	# PIT=1: the car panel open, then the pit menu over it (it closes the panel), pictured, then its service page
	if OS.get_environment("PIT") != "":
		session.hud.open_car_panel(true)
		await get_tree().process_frame
		session.open_pit_menu()
		touch.set_boxed(true)
		_ok(not session.hud.car_panel.visible, "the pit menu closes the car panel")
		for i in 20:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/pit_menu.png" % out)
		print("saved %s/pit_menu.png" % out)
		session.pit_menu.start()
		for i in 60:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/pit_service.png" % out)
		print("saved %s/pit_service.png" % out)
		print("failures: %d" % failures)
		get_tree().quit(1 if failures > 0 else 0)
		return
	await RenderingServer.frame_post_draw
	var name := OS.get_environment("SHOT_NAME") if OS.get_environment("SHOT_NAME") != "" else "phone_hud"
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved %s/%s.png" % [out, name])
	print("failures: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)
