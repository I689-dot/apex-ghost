class_name App
extends Node
## The game's shell (port of app.ts): screens (menu, lobby, briefing, loading, race, results), the connection to the
## room (offline RoomCore, a hosted game or the server), the race session and its HUD layers. Screens are built by the
## MenuScreen / LobbyScreen / ResultsScreen / SettingsPanel classes; this node owns the state and the flow.

var cars: Dictionary = {}
var track_index: Array = []
var conn: Connection = null
var room: Dictionary = {}
var me := ""
var session: RaceSession = null
var screen := "menu"
var spectating := false
## The lists' finger scrolling on a touch screen (null elsewhere).
var touch_scroll: TouchScroll = null
var pending_race: Dictionary = {}
## Where back goes from a screen of the mobile layout (screens named "m_..."): MobileModes, MobilePass, the store.
var back_to: Callable = Callable()
var pending_start_at: Variant = null
var audio: GameAudio = null
var gamepad: GamepadInput = null
var devices: DeviceBindings
## The weekend so far, per driver (practice / qualifying / grid / race) for the results tables.
var weekend := {}

var backdrop: TextureRect
var decor: MenuDecor
var bg: CanvasLayer
var ui_layer: CanvasLayer
var ui: Control
## The phone's page just left, fading under the new one (MobileKit.leave).
var leaving: Control
var hud_layer: CanvasLayer
var touch_layer: CanvasLayer
var overlay_layer: CanvasLayer
var toasts: VBoxContainer
var countdown: Control
var _count_big: Label
var _count_sub: Label
var _count_info: Label
var pause_ui: Control = null
var replay_ui: Control = null
## The last finished session's replay in the log (ReplayLog id; "" for none): the results keep or watch it.
var last_replay := ""
## Where closing a saved replay goes (watch_replay).
var _watch_back: Callable = Callable()
var _tyre_sent_for := ""
var _fill_timer: SceneTreeTimer = null
var _alone_since := 0.0
var _filled := false
var _brief_clock: Label = null
var touch: TouchControls = null
var perf: PerfOverlay = null
var graphics: Graphics = null
## The screen the UI shows (screen + page): a new one fades in, a re-render of the same one keeps the pad's focus.
var _ui_key := ""

func _ready() -> void:
	_show_boot_logo()
	# a phone's CPU: the vehicle model runs at 60 Hz (the lap time holds within 0.3 % of 120 Hz)
	if OS.has_feature("mobile"):
		Engine.physics_ticks_per_second = 60
	print("[boot] app")
	get_tree().root.theme = UIKit.build_theme()
	_build_layers()
	# lists that scroll under a finger (TouchScroll); a PC with APEX_TOUCH tries it with the mouse as the finger
	if UIKit.touch():
		if not DisplayServer.is_touchscreen_available():
			Input.emulate_touch_from_mouse = true
		touch_scroll = TouchScroll.new()
		add_child(touch_scroll)
	print("[boot] layers")
	# every button of the phone's menus answers the finger, the older windows' too (MobileKit.Tap does it by itself)
	get_tree().node_added.connect(func(n: Node) -> void: if n is BaseButton and screen != "race" and mobile_layout(): MobileKit.feel(n as BaseButton))
	cars = CarsDb.file()
	track_index = TrackData.list_layouts()
	print("[boot] data")
	audio = GameAudio.new()
	add_child(audio)
	print("[boot] audio")
	graphics = Graphics.new()
	add_child(graphics)
	print("[boot] graphics")
	gamepad = GamepadInput.new()
	gamepad.driving = func() -> bool: return screen == "race" and pause_ui == null and session != null
	gamepad.spectating = func() -> bool: return spectating
	add_child(gamepad)
	# wheels, pedal sets, shifters and handbrakes, each bound in the settings
	devices = DeviceBindings.new()
	add_child(devices)
	print("[boot] input")
	gamepad.connected_changed.connect(func(on: bool, name: String) -> void: toast(I18n.t("Controller connected: {name}", {"name": name}) if on else I18n.t("Controller disconnected")))
	Account.changed.connect(func(_a: Variant) -> void: if screen == "menu": show_start())
	show_start()
	print("[boot] start screen")
	var auto := dev_tour()
	if auto == "intro" or (auto == "" and Settings.data.get("introCinematic", true)):
		_play_intro()
		print("[boot] intro")
	else:
		_end_boot_logo()
	# the dev tours (DevTours): run once the app has started
	if auto == "intro":
		(func() -> void: DevTours.intro_shots(self)).call_deferred()
	elif auto == "ui":
		(func() -> void: DevTours.ui(self)).call_deferred()
	elif auto != "":
		(func() -> void: DevTours.solo(self)).call_deferred()

## The game's logo from the launch until there is something to see: the engine's own splash shows the same picture
## (project.godot boot_splash), and this one takes over from it. Before, the splash was black, then the window's grey
## showed while the opening's car loaded with the menus hidden (the user, 2026-12-22).
const BOOT_LOGO := "res://assets_static/ui/boot.png"
const BOOT_BG := Color(0.0196, 0.0196, 0.0235)
var _boot_logo: CanvasLayer = null

func _show_boot_logo() -> void:
	_boot_logo = CanvasLayer.new()
	_boot_logo.layer = 120
	var cover := ColorRect.new()
	cover.color = BOOT_BG
	UIKit.full(cover)
	var logo := TextureRect.new()
	logo.texture = load(BOOT_LOGO) as Texture2D
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	UIKit.full(logo)
	cover.add_child(logo)
	_boot_logo.add_child(cover)
	add_child(_boot_logo)

## It fades off what is ready under it.
func _end_boot_logo() -> void:
	if _boot_logo == null:
		return
	var layer := _boot_logo
	_boot_logo = null
	var cover := layer.get_child(0) as Control
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(cover.get_child(0) as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := cover.create_tween()
	t.tween_property(cover, "modulate:a", 0.0, 0.3)
	t.tween_callback(layer.queue_free)

func _build_layers() -> void:
	bg = CanvasLayer.new()
	bg.layer = -5
	add_child(bg)
	var black := ColorRect.new()
	black.color = UIKit.BG
	UIKit.full(black)
	bg.add_child(black)
	backdrop = TextureRect.new()
	UIKit.full(backdrop)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.modulate = Color(1, 1, 1, 0.8)
	bg.add_child(backdrop)
	# the photo drifts slowly behind the menus (one looping tween, no per-frame script)
	backdrop.resized.connect(func() -> void: backdrop.pivot_offset = backdrop.size * 0.5)
	var drift := backdrop.create_tween().set_loops()
	drift.tween_property(backdrop, "scale", Vector2(1.07, 1.07), 26.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	drift.tween_property(backdrop, "scale", Vector2.ONE, 26.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	decor = MenuDecor.new()
	UIKit.full(decor)
	bg.add_child(decor)
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 5
	add_child(hud_layer)
	touch_layer = CanvasLayer.new()
	touch_layer.layer = 6
	add_child(touch_layer)
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)
	ui = Control.new()
	UIKit.full(ui)
	# the menus' theme on their layer's root (the window's theme stops at the CanvasLayer)
	ui.theme = UIKit.theme
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	leaving = Control.new()
	UIKit.full(leaving)
	leaving.theme = UIKit.theme
	leaving.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(leaving)
	ui_layer.add_child(ui)
	overlay_layer = CanvasLayer.new()
	overlay_layer.layer = 30
	add_child(overlay_layer)
	toasts = VBoxContainer.new()
	toasts.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toasts.offset_top = 24
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	overlay_layer.add_child(toasts)
	# countdown text over the race
	countdown = Control.new()
	UIKit.full(countdown)
	countdown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cc := VBoxContainer.new()
	cc.set_anchors_preset(Control.PRESET_CENTER)
	cc.alignment = BoxContainer.ALIGNMENT_CENTER
	countdown.add_child(cc)
	_count_big = UIKit.label("", 84, UIKit.TEXT, true, 700)
	_count_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_sub = UIKit.label("", 22, UIKit.TEXT, true, 600)
	_count_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_info = UIKit.label("", 16, UIKit.MUTED)
	_count_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cc.add_child(_count_big)
	cc.add_child(_count_sub)
	cc.add_child(_count_info)
	hud_layer.add_child(countdown)
	countdown.visible = false

## A short message at the top (ms on screen).
func toast(text: String, ms: float = 2500.0) -> void:
	if mobile_layout() and screen != "race":
		var note := MobileKit.panel(MobileKit.text(text, 1.5, MobileKit.INK, 700), Vector2(1.8, 0.9), Color.WHITE, 0.8)
		_phone_note(note, ms)
		return
	toasts.offset_top = 24
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIKit.box(Color(0.04, 0.04, 0.05, 0.92), UIKit.LINE, 1, 20, Vector2(18, 8)))
	var l := UIKit.label(text, 18)
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toasts.add_child(p)
	get_tree().create_timer(ms / 1000.0).timeout.connect(func() -> void: if is_instance_valid(p): p.queue_free())

## A note of the phone's menus: in the middle, under the top bar (the notes began at the middle of the screen, and a long
## one ran off its right edge).
func _phone_note(note: Control, ms: float) -> void:
	toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toasts.offset_top = MobileKit.r(6.2)
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	note.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	toasts.add_child(MobileKit.enter(note, "in"))
	# (a method of the note's own: gone before its time, the timer lets go of it)
	get_tree().create_timer(ms / 1000.0).timeout.connect(note.queue_free)

## Something went wrong: the message in plain words (ErrorText), with a red edge and a warning mark, longer on screen.
func toast_error(text: String, ms: float = 5000.0) -> void:
	if mobile_layout() and screen != "race":
		var words := MobileKit.text(ErrorText.plain(text), 1.5, Color.WHITE, 700)
		if words.get_combined_minimum_size().x > MobileKit.r(46.0):
			MobileKit.wrap(words, 46.0)
		var note := MobileKit.panel(MobileKit.row([MobileKit.icon("x", 2.0), words], 1.0), Vector2(1.6, 0.9), Color("c4231b"), 0.8)
		_phone_note(note, ms)
		return
	toasts.offset_top = 24
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIKit.box(Color(0.08, 0.03, 0.04, 0.95), UIKit.BAD, 2, 10, Vector2(18, 10)))
	var row := UIW.hbox(12)
	var mark := PanelContainer.new()
	mark.add_theme_stylebox_override("panel", UIKit.box(UIKit.BAD, Color(0, 0, 0, 0), 0, 14, Vector2(10, 0)))
	mark.add_child(UIKit.label("!", 22, Color.WHITE, true, 800))
	row.add_child(mark)
	var l := UIKit.label(ErrorText.plain(text), 18)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(minf(560.0, get_viewport().get_visible_rect().size.x * 0.6), 0)
	row.add_child(l)
	p.add_child(row)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toasts.add_child(p)
	get_tree().create_timer(ms / 1000.0).timeout.connect(func() -> void: if is_instance_valid(p): p.queue_free())

func set_ui(c: Control) -> void:
	var key := "%s/%s/%s/%s" % [screen, LobbyScreen._page, MenuScreen._tab, CareerScreen._tab]
	# a re-render of the same page (the lobby redraws on every room update) puts the pad's focus back where it was
	var keep := PackedInt32Array()
	var hidden := true
	var old: Control = ui.get_child(ui.get_child_count() - 1) if ui.get_child_count() > 0 else null
	var f := get_viewport().gui_get_focus_owner()
	if key == _ui_key and old != null and f != null and old.is_ancestor_of(f):
		hidden = not f.has_focus(true)
		var n: Node = f
		while n != old:
			keep.insert(0, n.get_index())
			n = n.get_parent()
	# the phone: the page left fades back under the new one, whose parts come in on their own (MobileKit.enter)
	var phone := mobile_layout() and (screen == "menu" or screen.begins_with("m_") or screen == "results" or c is MobileRaceSetup.Page or c is MobileLoading or c is MobileLobby.Page or c is MobileBriefing.Page)
	for ch in ui.get_children():
		if phone and key != _ui_key and ch == old:
			MobileKit.leave(old, leaving)
		else:
			ch.queue_free()
	UIKit.full(c)
	ui.add_child(c)
	if key != _ui_key and not phone:
		c.modulate.a = 0.0
		c.create_tween().tween_property(c, "modulate:a", 1.0, 0.18)
	_ui_key = key
	_restore_focus.call_deferred(c, keep, hidden)

func _restore_focus(root: Control, path: PackedInt32Array, hidden: bool) -> void:
	if not is_instance_valid(root) or not root.is_inside_tree() or screen == "race":
		return
	for c in overlay_layer.get_children():
		if c.has_meta("modal"):
			return  # a modal keeps the focus
	var n: Node = root
	for i in path:
		if i >= n.get_child_count():
			n = null
			break
		n = n.get_child(i)
	if n != null and n != root and n is Control and (n as Control).get_focus_mode_with_override() != Control.FOCUS_NONE and (n as Control).is_visible_in_tree():
		(n as Control).grab_focus(hidden)
	elif get_viewport().gui_get_focus_owner() == null or not root.is_ancestor_of(get_viewport().gui_get_focus_owner()):
		UIW.focus_first(root)

func set_backdrop(name: String, track_id: String = "") -> void:
	# the 3D world is drawn first: the backdrop layer must not cover it during a race
	bg.visible = name != ""
	MobileStage.hide_for(self)
	if name == "":
		backdrop.texture = null
		return
	var map := ""
	for t: Dictionary in track_index:
		if t.id == track_id:
			map = str(t.get("map", ""))
	var suffix := "_" + map if map != "" and map != "nurburgring" and map != "nordschleife" else ""
	var path := "res://assets/ui/photo_%s%s.webp" % [name, suffix]
	if not ResourceLoader.exists(path):
		path = "res://assets/ui/photo_%s.webp" % name
	backdrop.texture = load(path) if ResourceLoader.exists(path) else null

func my_info() -> Dictionary:
	for p: Dictionary in room.get("players", []):
		if p.id == me:
			return p
	return {}

func track_entry(id: String) -> Dictionary:
	for t: Dictionary in track_index:
		if t.id == id:
			return t
	return {}

func send(m: Dictionary) -> void:
	if conn != null:
		conn.send_json(m)

# ------------------------------------------------------------------ menu ---

## Raced offline this session (the sign-in screen's way in when the server cannot be reached): solo only.
var offline := false

## The dev tour asked for (APEX_AUTO: DevTours), in a debug build only: in a release one it skipped the sign-in and
## let the AI drive whole races for their rewards (AUTODRIVE), as devAutodrive is kept to debug builds (the audit,
## A-REL-1).
static func dev_tour() -> String:
	return OS.get_environment("APEX_AUTO") if OS.is_debug_build() else ""
## The championship round this room was started for (Championship.begin_round), "" for any other race: only its
## race is scored for the championship.
var champ_round := ""

## Where the game opens: the sign-in screen, or the menu once signed in (also when playing offline, when the server
## keeps no accounts, in tests and in the automated runs).
func show_start() -> void:
	if Account.account() != null or offline or Account.accounts_enabled() == false or Settings.testing or dev_tour() != "":
		show_menu()
		return
	# the driver this device has (a guest, a Play Games player): back in without a word, unless it was signed out of
	if Account.auto_resume and not Account.device().is_empty():
		screen = "signin"
		# (a blank screen while it waited, up to the request's timeout: the audit, A-APP-5)
		if mobile_layout():
			MobileSignIn.waiting(self, I18n.t("Signing in…"))
		else:
			set_backdrop("hero")
			set_ui(MenuScreen.busy("Signing in…"))
		var r: Dictionary = await Account.resume()
		# (left meanwhile: a race joined, the menu shown by another path)
		if screen != "signin":
			return
		if r.ok:
			show_menu()
			return
	show_sign_in()

func show_sign_in() -> void:
	screen = "signin"
	# as show_menu: signing out from a race's settings left the pause menu over the sign-in screen and the display kept
	# on (the audit, A-APP-6)
	DisplayServer.screen_set_keep_on(false)
	set_pause(false)
	set_countdown("", "")
	teardown_connection()
	set_backdrop("hero")
	var build: Callable = MobileSignIn.build if mobile_layout() else SocialUI.sign_in_screen
	set_ui(build.call(self, func() -> void: show_menu(), func() -> void: offline = true; show_menu()))
	# a server that keeps no accounts: nobody signs in, straight on
	var on: bool = await Account.probe_accounts()
	if not on and screen == "signin":
		show_menu()

func show_menu(error: String = "") -> void:
	screen = "menu"
	DisplayServer.screen_set_keep_on(false)
	set_pause(false)
	set_countdown("", "")
	teardown_connection()
	set_backdrop("hero")
	Account.set_presence({"state": "menu", "room": null, "trackId": null, "session": null})
	# a career race left before it was raced: its AI level back, nothing scored
	var ev: Dictionary = Progression.data().event
	if ev.has("difficulty"):
		Settings.data.ai.difficulty = float(ev.difficulty)
		Progression.clear_event()
	if mobile_layout():
		set_ui(MobileHome.build(self))
		if error != "":
			toast_error(error)
		return
	set_ui(MenuScreen.build(self, ErrorText.plain(error)))

## The phone layout (MobileHome, after RESOURCES/UI-MOBILE-REFERENCE) or the PC's (MenuScreen): Display › Menu layout,
## "auto" picks the phone layout on a touch screen. APEX_MOBILE_UI=1 forces it (screenshots on the PC).
func mobile_layout() -> bool:
	return MobileUI.layout_on()

## The PC menu's tab from the mobile layout, with back to the home; its friends are a page of their own (MobileFriends).
func show_classic_menu(tab: String) -> void:
	if tab == "friends":
		MobileFriends.show(self)
		return
	MenuScreen._tab = tab
	screen = "m_classic"
	back_to = func() -> void: show_menu()
	set_ui(MenuScreen.build(self))

## The solo career's page (rank, licence, Driver Rating, record, achievements); the phone's is in the driver's.
func show_career() -> void:
	if mobile_layout():
		MobileProfile.show(self, "career")
		return
	screen = "career"
	set_backdrop("pole")
	set_ui(CareerScreen.build(self))

## Joins a room by the code a player typed. A race hosted on a device is looked up first: it needs no account (as on a
## LAN), and once known its code makes Connection connect over WebRTC instead of to the server's room. Returns "" or the
## error to show. (Before 2026-11-22 only the classic menu looked it up: the phone's Join could not reach a phone's race.)
func join_code(code: String, nick: String, spectate: bool = false) -> String:
	var hosted: bool = await P2p.is_p2p_code(code)
	if not hosted and Account.account() == null and Account.accounts_enabled() != false:
		return I18n.t("Online needs an account")
	return await join(code, nick, spectate)

func join(code: String, nick: String, spectate: bool = false) -> String:
	# a room still open (the championship's next round from the results, a back that skipped the menu) is left first:
	# a second Connection was added beside it, kept for the app's life with its pings (the audit, A-APP-2)
	if conn != null:
		teardown_connection()
	spectating = spectate
	champ_round = ""
	conn = Connection.new().setup(code, nick, spectate)
	add_child(conn)
	conn.message.connect(_on_message)
	var r := await conn.connect_to_room()
	if not r.ok:
		var msg := {
			"room_not_found": I18n.t("Room not found. Check the code with your friend."),
			"room_full": I18n.t("Room is full ({n} players).", {"n": Const.MAX_PLAYERS}),
			"nick_taken": I18n.t("That nickname is already used in this room. Pick another one."),
		}
		var text: String = msg.get(r.code, I18n.t(str(r.message)))
		teardown_connection()
		return text
	return ""

func teardown_connection() -> void:
	if conn != null and P2p.instance != null and conn.code == P2p.instance.code:
		P2p.stop_hosting()
	if conn != null:
		conn.close_connection()
		conn.queue_free()
		conn = null
	room = {}
	_filled = false
	_alone_since = 0.0
	_fill_timer = null
	# the replay's bar goes with its session (it called the freed session and covered the results' buttons: the
	# audit, A-SESS-3)
	set_replay(false)
	if session != null:
		session.dispose()
		session.queue_free()
		session = null
	_clear_race_layers()

func leave() -> void:
	if conn != null:
		conn.leave()
	show_menu()

func _clear_race_layers() -> void:
	for ch in hud_layer.get_children():
		if ch != countdown:
			ch.queue_free()
	for ch in touch_layer.get_children():
		ch.queue_free()
	touch = null

# -------------------------------------------------------------- messages ---

func _on_message(m: Dictionary) -> void:
	match m.t:
		"welcome":
			me = m.you
			room = m.room
			if m.get("race", null) != null and m.room.phase != "lobby":
				if session == null or session.race.raceId != m.race.raceId:
					start_loading(m.race, m.get("startAt", null))
			elif screen != "results":
				show_lobby()
			if spectating:
				toast(I18n.t("Watching this room: the next session will show here."), 4000.0)
			if my_info().get("waiting", false):
				toast(I18n.t("A race is in progress. You will join the next one."), 5000.0)
		"room":
			room = m.room
			_auto_fill()
			if m.room.phase == "briefing" and (screen == "lobby" or screen == "briefing"):
				render_briefing()
			elif screen == "briefing":
				show_lobby()
			elif screen == "lobby":
				render_lobby()
			elif screen == "watch":
				render_watch()
		"carLock":
			if not m.ok and m.get("carId", null) != null:
				var owner := ""
				for p: Dictionary in room.get("players", []):
					if p.id == m.get("owner"):
						owner = p.nick
				toast(I18n.t("{owner} already has that car.", {"owner": owner}) if owner != "" else I18n.t("That car is not available."))
		"raceSetup":
			start_loading(m.race, null)
		"countdown":
			if session != null:
				session.set_start_at(m.startAt)
			else:
				pending_start_at = m.startAt
		"error":
			if m.fatal:
				show_menu(I18n.t(m.message))
			else:
				toast_error(I18n.t(m.message))

## Nobody joined an online room within 15 s: the host gets AI drivers, as online games fill a lobby that is taking too long.
func _auto_fill() -> void:
	var online := conn != null and not LocalRoom.is_local_code(room.get("code", conn.code))
	var host: bool = my_info().get("host", false)
	var humans: int = room.get("players", []).filter(func(p: Dictionary) -> bool: return not p.bot).size()
	var bots: int = room.get("players", []).filter(func(p: Dictionary) -> bool: return p.bot).size()
	if room.is_empty() or not online or not host or room.phase != "lobby" or humans > 1 or bots > 0 or spectating:
		if room.is_empty() or room.phase != "lobby" or humans > 1:
			_alone_since = 0.0
		return
	if _filled:
		return
	if _alone_since == 0.0:
		_alone_since = Time.get_ticks_msec()
		var t := get_tree().create_timer(15.0)
		# (the connection by its id: held itself, it was freed when the room was left within 15 s, and the timer read
		# a freed capture)
		var for_conn := conn.get_instance_id()
		_fill_timer = t
		t.timeout.connect(func() -> void:
			# only for the room it was started in: a room left within 15 s had its timer fill the next one (a solo
			# lobby got 7 AI cars: the audit, A-APP-3)
			if _fill_timer != t or conn == null or conn.get_instance_id() != for_conn or room.is_empty() or room.phase != "lobby" or _filled:
				return
			if room.players.filter(func(p: Dictionary) -> bool: return not p.bot).size() > 1 or room.players.any(func(p: Dictionary) -> bool: return p.bot):
				return
			_filled = true
			for i in 7:
				send({"t": "addBot"})
			toast(I18n.t("Nobody joined in 15 s: AI drivers added. Players can still join."), 5000.0))

# ----------------------------------------------------------------- lobby ---

func show_lobby() -> void:
	if screen == "results":
		weekend.clear()
	if spectating:
		_drop_session()
		render_watch()
		return
	screen = "lobby"
	_drop_session()
	if not MobileRaceSetup.wanted(self) and not MobileLobby.wanted(self):
		set_backdrop("straight", room.get("conditions", {}).get("trackId", ""))
	if room.get("phase", "") == "briefing":
		render_briefing()
	else:
		render_lobby()

func _drop_session() -> void:
	set_replay(false)
	if session != null:
		session.dispose()
		session.queue_free()
		session = null
	_clear_race_layers()
	countdown.visible = false

func render_lobby() -> void:
	if room.is_empty() or conn == null:
		return
	if screen == "lobby" and not MobileRaceSetup.wanted(self) and not MobileLobby.wanted(self):
		set_backdrop("straight", room.conditions.trackId)
	var mine := my_info()
	# the room shows everyone's starting tyres: tell it ours (saved from last time)
	if not mine.is_empty() and (room.phase == "lobby" or room.phase == "briefing") and mine.get("tyre") != Settings.data.carSetup.tyre and _tyre_sent_for != room.code:
		_tyre_sent_for = room.code
		send({"t": "setTyre", "tyre": Settings.data.carSetup.tyre})
	LobbyScreen.ensure_car(self)
	# a phone's race alone with the AI: one screen of choices, not the PC lobby's tabs (MobileRaceSetup)
	if MobileRaceSetup.wanted(self):
		if not MobileRaceSetup.refreshed(self):
			set_ui(MobileRaceSetup.build(self))
		return
	# a phone's room with other people: its own page (MobileLobby), drawn again only where the room changed
	if MobileLobby.wanted(self):
		if not MobileLobby.refreshed(self):
			set_ui(MobileLobby.build(self))
		return
	set_ui(LobbyScreen.build(self))

func render_watch() -> void:
	screen = "watch"
	if MobileLobby.wanted(self):
		if not MobileLobby.refreshed(self):
			set_ui(MobileLobby.build(self))
		return
	set_ui(LobbyScreen.build_watch(self))

func render_briefing() -> void:
	if room.is_empty() or conn == null:
		return
	# a phone's qualifying rewards still open over its results: the race waits until they are closed (it used to load
	# and start behind them), up to the briefing's own limit (start_loading then closes them)
	if MobileRaceSetup.wanted(self) and top_modal() != null:
		var open := top_modal()
		if not open.tree_exited.is_connected(_briefing_after_modal):
			open.tree_exited.connect(_briefing_after_modal, CONNECT_ONE_SHOT)
		return
	screen = "briefing"
	var mine := my_info()
	if not mine.is_empty() and mine.get("tyre") != Settings.data.carSetup.tyre:
		send({"t": "setTyre", "tyre": Settings.data.carSetup.tyre})
	# the phone's setup chose the tyres: straight on to the race (the PC briefing's setup pages are not a phone's; its
	# own page stays up until the loading screen)
	if MobileRaceSetup.wanted(self):
		if not mine.get("briefed", false):
			send({"t": "briefed"})
		return
	if MobileBriefing.wanted(self):
		if not MobileBriefing.refreshed(self):
			set_ui(MobileBriefing.build(self))
		return
	# (the circuit from the grid, not from the air: "never show the top of a map", the user, 2026-12-22)
	set_backdrop("hero", room.conditions.trackId)
	set_ui(BriefingScreen.build_briefing(self))

func _briefing_after_modal() -> void:
	if not room.is_empty() and room.get("phase") == "briefing":
		render_briefing.call_deferred()

## Menus and modals are enlarged on a touch screen; the race (HUD, touch pads) keeps the base scale.
func _apply_ui_scale() -> void:
	var want := 1.0
	if UIKit.touch():
		var in_race := screen == "race" or screen == "loading"
		var modal_open := false
		# (by index: get_children() built an array every frame, the race's included: the audit, A-PERF-1)
		for i in overlay_layer.get_child_count():
			var c := overlay_layer.get_child(i)
			if c != toasts and c != perf:
				modal_open = true
				break
		if not in_race or modal_open:
			want = UIKit.ui_scale()
	var win := get_window()
	if not is_equal_approx(win.content_scale_factor, want):
		win.content_scale_factor = want

## A phone's menus at MENU_FPS (the user, 2026-12-02: "menus 30 fps", automatic, no setting): the garage home and the
## 2D screens drew at the display's full rate (up to 120 Hz) while nothing in them needs it; a race and its loading
## keep the player's cap (Settings display.maxFps, 0: none). Desktops unchanged. While something moves or a finger is
## down they draw at MENU_FPS_MOVING (the new menus' answers and camera moves, 2026-12-20: at 30 they read as steps).
const MENU_FPS := 30
const MENU_FPS_MOVING := 60

func _apply_frame_cap() -> void:
	if not OS.has_feature("mobile"):
		return
	var racing := screen == "race" or screen == "loading" or screen == "replay"
	# (a list let go slides on for a second and a half: at 30 its end stuttered, 2026-12-21 on a Pixel 10a)
	var moving := MobileKit.lively() or (touch_scroll != null and touch_scroll.flinging())
	var want := int(Settings.data.display.maxFps) if racing else (MENU_FPS_MOVING if moving else MENU_FPS)
	if Engine.max_fps != want:
		Engine.max_fps = want
	# the display at 120 Hz for a race (AndroidDisplay: a 25 ms frame shows at 40 fps there, at 30 on 60 Hz)
	AndroidDisplay.want(AndroidDisplay.RACE_HZ if racing else AndroidDisplay.MENU_HZ)

func _process(_dt: float) -> void:
	_apply_ui_scale()
	_apply_frame_cap()
	# while driving no button keeps the focus: Space and Enter are driving keys, not presses of the last clicked button
	if screen == "race" and pause_ui == null and replay_ui == null:
		var f := get_viewport().gui_get_focus_owner()
		if f is BaseButton:
			f.release_focus()
	# the touch controls make way for the intro and the pit menu, and come back after them (TouchControls)
	if touch != null and is_instance_valid(touch) and session != null and is_instance_valid(session):
		touch.set_cine(session.cinematic != null)
		touch.set_boxed(session.pit_menu != null)
		# (behind the pause menu, at the menus' larger scale, a phone's pit menu went off the screen)
		if session.pit_menu != null and UIKit.touch():
			session.pit_menu.visible = pause_ui == null
	# the performance overlay follows the setting (Settings → General)
	if Settings.data.showPerf and perf == null:
		perf = PerfOverlay.new()
		overlay_layer.add_child(perf)
	elif not Settings.data.showPerf and perf != null:
		perf.queue_free()
		perf = null
	if perf != null:
		perf.conn = conn
		perf.graphics = graphics
		perf.remotes = func() -> Array: return session.remotes.values().map(func(r: RaceSession.Remote) -> RemoteCarBuffer: return r.buffer) if session != null else []
	if screen == "briefing" and _brief_clock != null and is_instance_valid(_brief_clock) and conn != null and room.get("briefingUntil") != null:
		var left := maxf(0.0, room.briefingUntil - conn.server_now())
		_brief_clock.text = "%d s" % ceili(left / 1000.0)

# --------------------------------------------------------------- loading ---

func start_loading(race: Dictionary, start_at: Variant) -> void:
	# a circuit that comes as a download and is not installed (a room's host picked it): back to the lobby, where the
	# main action downloads it (LobbyScreen); the race goes on without us
	if not Packs.ready_for(str(race.trackId)):
		toast(I18n.t("Download the circuit to race here."))
		show_lobby()
		return
	if conn == null or room.is_empty():
		return
	if screen == "loading" and pending_race.get("raceId") == race.raceId:
		return
	# a modal left open (a phone's rewards when the briefing's time ran out first; the settings or an invite opened in
	# the lobby): not over the race (freed, not closed: closing the rewards can show an ad; they are paid already).
	# Every layout: a computer's lobby modal stayed over the race being driven (the audit, A-APP-1)
	for c in overlay_layer.get_children():
		if c.has_meta("modal"):
			c.queue_free()
	screen = "loading"
	pending_race = race
	pending_start_at = start_at
	var phone := mobile_layout()
	set_backdrop("" if phone else "hero", race.trackId)
	MobileStage.close(self)
	_drop_session()
	var info := _race_info(race)
	var progress := _loading_progress(race, info)
	var slot: int = race.slots.get(me, 0) + 1
	var s := RaceSession.new(race, room, me, cars, conn, {
		"on_countdown_text": func(text: String, sub: String = "") -> void: set_countdown(text, sub),
		"on_pause_toggle": func(open: bool) -> void: set_pause(open),
		"close_modal": func() -> bool: return top_modal() != null and go_back(),
		"on_replay_toggle": func(open: bool) -> void: set_replay(open),
		"on_results": func(m: Dictionary) -> void: show_results(m),
		"on_fatal": func(msg: String) -> void: show_menu(msg),
		"audio": func() -> GameAudio: return audio,
	}, spectating)
	session = s
	add_child(s)
	await s.load_session(progress)
	if session != s:
		return  # superseded
	if pending_start_at != null:
		s.set_start_at(pending_start_at)
	screen = "race"
	set_backdrop("")
	_count_info.text = "P%d · %s" % [slot, info]
	set_ui(Control.new())
	var hud := s.hud_node()
	if hud.get_parent() != null:
		hud.get_parent().remove_child(hud)
	# the sun's glare, under the HUD (drawn first in the same layer)
	if not OS.has_feature("mobile"):
		var flare := LensFlare.new()
		var sref: RaceSession = s
		flare.camera_of = func() -> Camera3D: return get_viewport().get_camera_3d()
		flare.sun_dir_of = func() -> Vector3: return sref.env.sun_dir if is_instance_valid(sref) and sref.env != null else Vector3.UP
		flare.strength_of = func() -> float: return sref.env.flare_strength if is_instance_valid(sref) and sref.env != null else 0.0
		hud_layer.add_child(flare)
	hud_layer.add_child(hud)
	UIKit.full(hud)
	if s.cinematic != null:
		hud_layer.add_child(s.cinematic.el)
	hud_layer.move_child(countdown, -1)
	touch = TouchControls.new()
	touch.key_action.connect(_touch_key)
	touch.skip_intro.connect(func() -> void:
		if pause_ui == null and session != null and session.cinematic != null:
			session.cinematic.skip())
	touch.spectator_key.connect(func(code: String) -> void: var k := KeyMap.key_of(code); _key_event(k, true); _key_event(k, false))
	touch.car_panel.connect(hud.toggle_car_panel)
	touch_layer.add_child(touch)
	touch.spectating = spectating
	touch.chat_enabled = LocalRoom.is_local_code(conn.code) and not spectating
	touch.set_cine(s.cinematic != null)
	touch.set_active(UIKit.touch())
	DisplayServer.screen_set_keep_on(true)
	s.start()
	Account.set_presence({"state": "watching" if spectating else "racing", "room": null if LocalRoom.is_local_code(conn.code) else conn.code, "trackId": race.trackId, "session": race.kind})

## The weather and the hour a race starts in, for its loading screen.
static func _race_info(race: Dictionary) -> String:
	var w0 := Weather.weather_at(race.weather, 0.0)
	var weather_txt := I18n.t(Weather.LABEL[race.weather.kind])
	if race.weather.get("change") != null:
		weather_txt = I18n.t("{weather} → {later} later", {"weather": I18n.t(Weather.LABEL[race.weather.kind]), "later": I18n.t(Weather.LABEL[race.weather.change.to])})
	return "%s · %s" % [weather_txt, Weather.format_hour(w0.hour)]

## The loading screen (the phone's or a computer's); returns what the loading tells of itself: called with (loaded,
## total, what it is doing).
func _loading_progress(race: Dictionary, info: String) -> Callable:
	if mobile_layout():
		# (a race's scale from here: set now, not with the next frame, for the page to be laid out once)
		_apply_ui_scale()
		var page := MobileLoading.new(self, race, info)
		set_ui(page)
		return page.step
	return _loading_page(race, info)

# --------------------------------------------------------- saved replays ---

## Saves the session that just ended in the replays' log (ReplayLog): the session's recording, the race and its
## drivers, and what the list shows (your result, best lap, rivals). Returns its id, "" when not saved (watching
## someone else's race, a saved replay, too short).
func _save_replay(m: Dictionary) -> String:
	if session == null or spectating or session.viewing:
		return ""
	var rows: Array = m.get("rows", [])
	var mine := {}
	var rivals: Array = []
	for r: Dictionary in rows:
		if r.id == me:
			mine = r
		else:
			rivals.append(str(r.get("nick", "")))
	var info := {
		"trackId": str(session.race.trackId), "carId": str(my_info().get("carId", "")), "kind": str(m.kind),
		"position": int(mine.position) if not mine.is_empty() and ResultsScreen.classified(mine, m.kind == "race") else 0,
		"field": rows.size(), "bestLapMs": mine.get("bestLapMs"), "rivals": rivals,
	}
	var head := {"race": session.race, "room": room, "me": me, "myLivery": Settings.data.livery, "raceMs0": session.replay_race_t0}
	return ReplayLog.save(session.replay, head, info)

## Watches a saved replay in the replay viewer (cameras, scrubbing: ReplayBar): that session's circuit and cars, nothing
## racing (RaceSession.viewing). Closing it goes to `back` (the menu without one). Leaves any room first.
func watch_replay(id: String, back: Callable = Callable()) -> void:
	var saved := ReplayLog.load_replay(id)
	if saved.is_empty() or not (saved.get("race") is Dictionary):
		toast(I18n.t("This replay can no longer be played."))
		return
	var race: Dictionary = saved.race
	if track_entry(str(race.get("trackId", ""))).is_empty():
		toast(I18n.t("This circuit is no longer in the game: its replay cannot be played."))
		return
	if not Packs.ready_for(str(race.get("trackId", ""))):
		toast(I18n.t("Download the circuit to watch this replay."))
		return
	if conn != null:
		conn.leave()
	teardown_connection()
	set_pause(false)
	for c in overlay_layer.get_children():
		if c.has_meta("modal"):
			c.queue_free()
	_watch_back = back
	screen = "loading"
	pending_race = race
	# the saved drivers for the loading's grid; nobody here drives (no host, no bots: nothing is simulated)
	var saved_room: Dictionary = (saved.get("room", {}) as Dictionary).duplicate(true)
	saved_room.code = "REPLAY"
	for p: Dictionary in saved_room.get("players", []):
		p.host = false
		p.bot = false
	room = saved_room
	set_backdrop("" if mobile_layout() else "aerial", race.trackId)
	MobileStage.close(self)
	_drop_session()
	var progress := _loading_progress(race, _race_info(race))
	var c := Connection.new()
	c.code = "REPLAY"
	var s := RaceSession.new(race, saved_room, str(saved.get("me", "")), cars, c, {}, false)
	s.cb = {
		"on_replay_toggle": func(open: bool) -> void:
			set_replay(open)
			if not open and session == s:
				_end_watch.call_deferred(),
		"on_fatal": func(msg: String) -> void:
			_drop_session()
			show_menu(msg),
	}
	s.viewing = true
	# (the connection never opens: what the session sends goes nowhere; freed with it)
	s.add_child(c)
	session = s
	add_child(s)
	await s.load_session(progress)
	if session != s:
		return
	screen = "replay"
	set_backdrop("")
	set_ui(Control.new())
	var hud := s.hud_node()
	if hud.get_parent() != null:
		hud.get_parent().remove_child(hud)
	hud_layer.add_child(hud)
	UIKit.full(hud)
	s.start()
	if saved.get("myLivery") is Dictionary:
		CarPaint.apply(s.my_visual, saved.myLivery)
	s.watch_saved(saved.replay, float(saved.get("raceMs0", 0.0)))

## A saved replay closed: back where it was opened from.
func _end_watch() -> void:
	if screen != "replay":
		return
	_drop_session()
	room = {}
	screen = "menu"
	var back := _watch_back
	_watch_back = Callable()
	if back.is_valid():
		back.call()
	else:
		show_menu()

## The loading screen of a computer: the circuit's reel, its name, the weather, a bar. Returns what load_session reports to.
func _loading_page(race: Dictionary, info: String) -> Callable:
	var bar := UIW.bar(Vector2(520, 4))
	var label := UIKit.label(I18n.t("Preparing…"), 17, UIKit.SOFT)
	var tr := track_entry(race.trackId)
	var title := I18n.t("{track} · {min}-minute qualifying", {"track": I18n.t(tr.get("name", "")), "min": roundi(race.sessionMs / 60000.0)}) if race.kind != "race" else I18n.t(tr.get("name", ""))
	var col := UIW.vbox(14)
	col.set_anchors_preset(Control.PRESET_CENTER)
	col.add_child(UIW.logo(40))
	col.add_child(UIKit.label(title.to_upper(), 40, UIKit.TEXT, true, 700))
	col.add_child(UIKit.label(info, 20, UIKit.SOFT))
	col.add_child(bar)
	col.add_child(label)
	var root := Control.new()
	var my_car: Variant = null
	for c: Dictionary in cars.cars:
		if c.id == my_info().get("carId"):
			my_car = {"url": CarStudio.picture(c, CarStudio.my_livery(), true), "name": c.name}
	var reel := CinematicReel.new(CinematicReel.track_reel(str(tr.get("map", "")), I18n.t(tr.get("name", "")), my_car, I18n.t("RACE") if race.kind == "race" else I18n.t("QUALIFYING")), {"loop": true, "shotMs": 4600.0})
	root.add_child(reel)
	var center := CenterContainer.new()
	UIKit.full(center)
	center.add_child(col)
	root.add_child(center)
	set_ui(root)
	return func(l: float, t: float, lbl: String) -> void:
		bar.value = (l / t) if t > 0.0 else 0.0
		label.text = lbl

func _touch_key(action: String, down: bool) -> void:
	var codes: Array = Settings.data.bindings.get(action, [])
	if not codes.is_empty():
		_key_event(KeyMap.key_of(codes[0]), down)

func _key_event(keycode: int, down: bool) -> void:
	if keycode == KEY_NONE:
		return
	var e := InputEventKey.new()
	e.physical_keycode = keycode
	e.keycode = keycode
	e.pressed = down
	Input.parse_input_event(e)

func set_countdown(text: String, sub: String) -> void:
	_count_big.text = I18n.t(text) if text == "GO" else text
	_count_big.add_theme_color_override("font_color", UIKit.GOOD if text == "GO" else UIKit.TEXT)
	_count_sub.text = sub
	_count_info.visible = (text != "" and text != "GO") or sub != ""
	countdown.visible = text != "" or sub != ""

# ----------------------------------------------------------------- pause ---

func set_pause(open: bool) -> void:
	if pause_ui != null:
		pause_ui.queue_free()
		pause_ui = null
	if not open:
		return
	if mobile_layout():
		_phone_pause()
		return
	var m := UIW.modal(overlay_layer, 440)
	pause_ui = m.root
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Paused"), func() -> void: if session != null: session.toggle_pause(false))
	# the session's own Esc closes the pause menu: App.go_back leaves it alone
	pause_ui.remove_meta("modal")
	pause_ui.remove_meta("close")
	b.add_child(UIW.muted(I18n.t("The race keeps running.")))
	b.add_child(UIW.default_focus(UIKit.button(I18n.t("Resume"), func() -> void: if session != null: session.toggle_pause(false), true)))
	if session != null and session.can_go_to_pits():
		b.add_child(UIKit.button(_pits_words(), _return_to_pits))
	b.add_child(UIKit.button(I18n.t("Reset to track (+5 s penalty)"), func() -> void:
		if session != null:
			session.toggle_pause(false)
			session.request_reset()))
	b.add_child(UIKit.button(I18n.t("Settings"), open_settings))
	b.add_child(UIKit.button(I18n.t("Leave race"), leave))

## The pause menu on a phone: the menus' window and buttons (MobileKit), each button doing what the PC's does. Built
## when it opens, nothing in it runs per frame.
func _phone_pause() -> void:
	var m := MobileKit.modal(self, I18n.t("Paused"), func() -> void: if session != null: session.toggle_pause(false), 36.0)
	pause_ui = m.root
	# the session's own Esc closes the pause menu: App.go_back leaves it alone
	pause_ui.remove_meta("modal")
	pause_ui.remove_meta("close")
	var b: VBoxContainer = m.body
	b.add_child(MobileKit.wrap(MobileKit.text(I18n.t("The race keeps running."), 1.4, MobileKit.SOFT, 500)))
	# (five of them in a race with a replay: at 5 rem they ran off a Pixel's screen, 2026-12-22)
	var big := {"h": 4.2, "size": 1.5}
	b.add_child(UIW.default_focus(MobileKit.btn(I18n.t("Resume"), "go", func() -> void: if session != null: session.toggle_pause(false), big.merged({"icon": "play"}))))
	if session != null and session.can_go_to_pits():
		b.add_child(MobileKit.btn(_pits_words(), "dark", _return_to_pits, big.merged({"icon": "wrench"})))
	b.add_child(MobileKit.btn(I18n.t("Reset to track (+5 s penalty)"), "dark", func() -> void:
		if session != null:
			session.toggle_pause(false)
			session.request_reset(), big.merged({"icon": "arrows-clockwise"})))
	b.add_child(MobileKit.btn(I18n.t("Settings"), "dark", open_settings, big.merged({"icon": "gear-six"})))
	b.add_child(MobileKit.btn(I18n.t("Leave race"), "dark", leave, big.merged({"icon": "arrow-right"})))
	UIW.focus_first.call_deferred(pause_ui)

## The pause menu's Return to pits (the user, 2026-12-22, in the place of its Replay: the replays are in the menus now,
## ReplayLog): the race says how long the tow takes (SessionPits.tow_wait_ms), practice and qualifying put you there
## at once (the lap is lost, as at any pit in).
func _pits_words() -> String:
	var wait := session.tow_wait_ms() if session != null else 0
	return I18n.t("Return to pits (tow: {s} s)", {"s": roundi(wait / 1000.0)}) if wait > 0 else I18n.t("Return to pits")

func _return_to_pits() -> void:
	if session != null:
		session.toggle_pause(false)
		session.request_pits()

## The replay's control bar (RaceSession.open_replay / close_replay).
func set_replay(open: bool) -> void:
	if replay_ui != null:
		replay_ui.queue_free()
		replay_ui = null
	if not open or session == null:
		return
	replay_ui = ReplayBar.new(session)
	overlay_layer.add_child(replay_ui)

func open_settings() -> void:
	var panel := SettingsPanel.build(self, func() -> void:
		if session != null:
			session.apply_settings()
		audio.set_levels(Settings.data.audio)
		graphics.apply_quality())
	# back on the screen under it, the pad's focus returns there (not with another modal still over that screen)
	panel.tree_exited.connect(func() -> void: if is_instance_valid(ui) and is_inside_tree() and screen != "race" and top_modal() == null: UIW.focus_first(ui))

# --------------------------------------------------------------- results ---

func show_results(m: Dictionary) -> void:
	set_pause(false)
	var gain: Variant = null
	var prog := {}
	var ev_result := {}
	var stats := {}
	# the phone's race callouts (RaceObjective): their credits, paid with the results
	var bonus := {}
	var boss := ""
	if session != null:
		stats = session.career_stats()
		if session.objective != null:
			bonus = session.objective.bonus.duplicate()
			boss = session.boss_name
	last_replay = _save_replay(m)
	if not stats.is_empty() and conn != null and LocalRoom.is_local_code(conn.code) and not spectating:
		var mine: Variant = null
		for r: Dictionary in m.rows:
			if r.id == me:
				mine = r
		var ok: bool = mine != null and ((not mine.dnf and mine.totalMs != null) if m.kind == "race" else mine.bestLapMs != null)
		var s := stats.duplicate()
		s.merge({
			"kind": "race" if m.kind == "race" else ("practice" if m.kind == "practice" else "qualifying"),
			"position": mine.position if ok else 0, "field": m.rows.size(),
			"start": session.race.grid.find(me) + 1, "difficulty": Settings.data.ai.difficulty,
			"map": str(track_entry(pending_race.get("trackId", "")).get("map", "")),
			"carId": str(my_info().get("carId", "")),
		}, true)
		gain = CareerData.add_session(s)
		# (saved as one: the app killed here loses the race's rewards or keeps them all)
		var got: Dictionary = Progression.together(_score_progression.bind(m, s, bonus))
		prog = got.prog
		ev_result = got.event
	_drop_session()
	# a car tried for one race goes back (Garage.try_car)
	if m.kind == "race":
		Garage.end_trial()
	screen = "results"
	set_backdrop("pole" if not mobile_layout() else "", pending_race.get("trackId", ""))
	if mobile_layout():
		MobileResults.open(self, m, gain, prog, ev_result, bonus, boss)
		return
	set_ui(ResultsScreen.build(self, m, gain))

## The mobile layout's progression after a session: pass XP, contracts, chests, the callouts' credits (`bonus`); a
## career cup race's trophies. {prog: Progression.record_session's, event: Progression.score_event's, {} for none}
func _score_progression(m: Dictionary, s: Dictionary, bonus: Dictionary) -> Dictionary:
	var out := {"prog": Progression.record_session(s), "event": {}}
	var paid := 0
	for k: String in bonus:
		paid += int(bonus[k])
	if paid > 0:
		Progression.add_credits(paid)
	var pev: Dictionary = Progression.data().event
	if m.kind != "race" or pev.is_empty():
		return out
	var want := str(app_event_track(pev))
	if want != "" and want != str(pending_race.get("trackId", "")):
		return out
	if pev.has("difficulty"):
		Settings.data.ai.difficulty = float(pev.difficulty)
	var rival := Progression.current_boss()
	var first := false
	if rival != "":
		var bpos := 0
		for r: Dictionary in m.rows:
			if str(r.get("nick", "")) == rival:
				bpos = int(r.get("position", 0))
		var beat := int(s.position) > 0 and (bpos == 0 or int(s.position) < bpos)
		first = beat and not Progression.boss_beaten(str(pev.cup))
		Progression.record_boss(str(pev.cup), beat)
	out.event = Progression.score_event(s.position, s.field, s)
	# the rival's victory card after the results (MobileResults)
	if first and not (out.event as Dictionary).is_empty():
		out.event.rivalBeaten = true
	return out

## The circuit of the career race being driven ("" for the week's featured race: MobileModes.weekly picks it).
func app_event_track(ev: Dictionary) -> String:
	if str(ev.get("cup", "")) == "weekly":
		return MobileModes.weekly(self).track
	var c := Progression.cup(str(ev.get("cup", "")))
	return str(c[3][int(ev.race)][0]) if not c.is_empty() else ""

## The intro when the game opens (Settings › introCinematic; a tap or a key skips it): the logo over a short reel of
## the circuit and a car, then the menu (port of playIntro in main.ts).
func _play_intro() -> void:
	# any of the grid's cars (a list of the web game's ids, 4 of 6 not in this game, left only two to show: the audit,
	# A-HEALTH-1)
	var pool: Array = cars.cars.filter(func(c: Dictionary) -> bool: return c.get("role", "") != "safety")
	if pool.is_empty():
		_end_boot_logo()
		return
	var entry: Dictionary = pool[randi() % pool.size()]
	# the studio is drawn by itself: the menu and its backdrop wait under it
	bg.visible = false
	ui.visible = false
	# the car read in a thread, frames going on (on the phone the main thread once waited for ever on a car's model:
	# a black screen at start); not there in time, no intro
	var f: String = str(entry.lods[0])
	Assets.request(f)
	var t0 := Time.get_ticks_msec()
	while not Assets.scene_ready(f) and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
	if not Assets.scene_ready(f):
		print("[boot] intro: %s not loaded after 8 s, skipped" % entry.id)
		bg.visible = true
		ui.visible = true
		_end_boot_logo()
		return
	# (held, not read: the threaded load's result must stay referenced until the intro loads it from the cache, else
	# it is freed at once and loaded again on the main thread)
	@warning_ignore("unused_variable")
	var held := Assets.scene_result(f)
	print("[boot] intro: %s in %d ms" % [entry.id, Time.get_ticks_msec() - t0])
	var intro := IntroCinematic.new(entry)
	held = null
	add_child(intro)
	var over := intro.overlay()
	overlay_layer.add_child(over)
	intro.finished.connect(func() -> void:
		bg.visible = true
		ui.visible = true
		ui.modulate.a = 0.0
		ui.create_tween().tween_property(ui, "modulate:a", 1.0, 0.5)
		over.queue_free()
		intro.queue_free()
		Assets.forget_car_model(entry, 1, false))
	intro.play()
	_end_boot_logo()

## A finger on the menus: they draw at the display's rate for a while (MobileKit.lively).
func _input(e: InputEvent) -> void:
	if screen != "race" and (e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouseButton):
		MobileKit.wake()

## Esc and the pad's B (GamepadInput sends Esc) step back in the menus: the top modal closes, a lobby page returns to
## its overview, the career to the menu. The race keeps Esc for its pause menu.
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE and screen != "race" and screen != "loading":
		if go_back():
			get_viewport().set_input_as_handled()

## The modal on top (the last one opened and not closing), or null.
func top_modal() -> Node:
	var top: Node = null
	for c in overlay_layer.get_children():
		if c.has_meta("modal") and not c.is_queued_for_deletion():
			top = c
	return top

## One step back (Esc, the pad's B, the phone's back button): the top modal closes, a phone page or a lobby page goes
## back, the career to the menu, a menu tab to Play. false when there is nowhere to go from here.
func go_back() -> bool:
	var top := top_modal()
	if top != null:
		if top.has_meta("close"):
			(top.get_meta("close") as Callable).call()
		else:
			top.queue_free()
		return true
	if screen.begins_with("m_") and back_to.is_valid():
		back_to.call()
		return true
	match screen:
		"career":
			show_menu()
			return true
		"lobby", "watch":
			# a phone's room: from its race settings to the room, from the room out (MobileLobby)
			if MobileLobby.back(self):
				return true
			if screen == "lobby" and LobbyScreen.back_page():
				render_lobby()
				return true
		"menu":
			if MenuScreen._tab != "play":
				MenuScreen._tab = "play"
				show_menu()
				return true
	return false

## The phone's back button, and the app going to the background.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			# as Esc (go_back), except: the race pauses, the classic menu closes the app (before its tab goes back to
			# Play), and the results, a lobby, the briefing and watching are left
			if screen == "race" and session != null and session.chat != null and session.chat.is_open:
				# the chat line first (it took the car's input while open)
				session.chat.close()
			elif screen == "race" and session != null and top_modal() != null and go_back():
				# a modal over the pause menu first (the audit, A-APP-1)
				pass
			elif screen == "race" and session != null:
				session.toggle_pause()
			elif screen == "replay" and session != null:
				# a saved replay: back closes it (and goes where it was opened from)
				session.close_replay()
			elif screen == "menu" and top_modal() == null:
				get_tree().quit()
			elif screen != "race" and go_back():
				pass
			elif screen == "results" or screen == "lobby" or screen == "briefing" or screen == "watch":
				leave()
			elif pause_ui != null and session != null:
				session.toggle_pause(false)
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			AudioServer.set_bus_mute(0, true)
			# a race you are driving waits in the pause menu (the web game pauses when the tab is hidden)
			if screen == "race" and session != null and not spectating and pause_ui == null and dev_tour() == "":
				session.toggle_pause(true)
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			AudioServer.set_bus_mute(0, false)
			# the display's rate is asked again (_apply_frame_cap, next frame)
			AndroidDisplay.forget()
			if conn != null:
				conn.resync()
