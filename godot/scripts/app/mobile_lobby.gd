class_name MobileLobby
extends RefCounted
## A phone's room with other people (the user, 2026-12-22: the last pages on the way to an online race in the approved
## look; a computer has LobbyScreen's six tabs): a room on the game's server, joined by its code or a friend's
## invitation, hosted on this phone, or watched. The drivers down the left (helmet, name, car, host, ready); at the right
## the circuit and the race's settings, your car and the one big action (LobbyScreen.main_state: Ready, Start race, Pick
## a car, the circuit's download); the room's code, the invitation, the chat and the settings in the top bar. The race
## settings are a page of their own, the PC's list (RoomSettings) in this look: the host changes them, the others see
## them. The room's news redraws only what changed (a driver's row, the circuit, the action), never the whole page.
## Sends the room what the PC's lobby sends (selectCar, setLivery, ready, start, addBot, removeBot, setConditions,
## setPractice, setSession, setRaceMinutes, setRaceLaps, setRules, setPublic) and the room's chat line ("chat").
## A race alone with the AI is MobileRaceSetup's.

## The right column's width (rem).
const SIDE_W := 29.0
## The race settings' sections: [key, words, icon].
const SECTIONS := [["circuit", "Circuit", "map-trifold"], ["session", "Session", "timer"], ["conditions", "Conditions", "cloud"], ["rules", "Rules", "flag-pennant"]]
## The chat lines kept on the page.
const CHAT_KEEP := 100
## The photo's shade: dark under the drivers, at the left.
const SHADES := [[[[0.0, 0.88], [0.55, 0.62], [1.0, 0.5]], "right"]]

## A room with other people (or watched) on a phone.
static func wanted(app: App) -> bool:
	return app.mobile_layout() and not app.room.is_empty() and not MobileRaceSetup.wanted(app)

static func build(app: App) -> Control:
	MobileKit.measure(app)
	return Page.new(app)

## The page already up takes the room's news (only what changed is drawn again); false when there is none.
static func refreshed(app: App) -> bool:
	var p := _up(app)
	if p == null:
		return false
	p.refresh()
	return true

static func _up(app: App) -> Page:
	for c in app.ui.get_children():
		if c is Page and not c.is_queued_for_deletion() and (c as Page).conn == app.conn and (c as Page).watch == app.spectating:
			return c as Page
	return null

## The phone's back button and Esc: from the race settings to the room, from the room out of it. False when no room
## page of the phone's is up.
static func back(app: App) -> bool:
	var p := _up(app)
	if p == null:
		return false
	if p.view == "settings":
		p.show_view("room")
	else:
		leave(app)
	return true

## Out of the room, to the online page it was reached from (the modes while it is shut).
static func leave(app: App) -> void:
	if app.conn != null:
		app.conn.leave()
	app.teardown_connection()
	Account.set_presence({"state": "menu", "room": null, "trackId": null, "session": null})
	# (a friend's invitation can bring a driver whose online page is still shut: the four modes)
	MobileModes.show(app, "online" if MobileModes.locked("online") == "" else "")

class Page:
	extends Control
	var conn: Connection
	## watching the room (a spectator's connection)
	var watch := false
	## "room" or "settings"
	var view := "room"
	var _app: App
	var _room_view: Control = null
	var _settings_view: Control = null
	var _section := "session"
	## each part: its holder, and what it was last drawn from
	var _holders := {}
	var _drawn := {}
	## the drivers' rows by id, and the list they are in
	var _rows := {}
	var _list: VBoxContainer = null
	## the chat: [nick, text, to race control, from], the lines not read yet, the window while it is open
	var _chat: Array = []
	var _unread := 0
	var _chat_box: VBoxContainer = null
	var _chat_buttons: Array = []

	func _init(app: App) -> void:
		_app = app
		conn = app.conn
		watch = app.spectating
		UIKit.full(self)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ready() -> void:
		if conn != null:
			conn.message.connect(_on_message)
		Packs.changed.connect(_on_pack)
		_room_view = _view_root()
		_build_room()
		refresh()

	func _exit_tree() -> void:
		if conn != null and is_instance_valid(conn) and conn.message.is_connected(_on_message):
			conn.message.disconnect(_on_message)
		if Packs.changed.is_connected(_on_pack):
			Packs.changed.disconnect(_on_pack)

	func _view_root() -> Control:
		var v := Control.new()
		UIKit.full(v)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(v)
		return v

	func _holder(k: String) -> MarginContainer:
		var h := MarginContainer.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_holders[k] = h
		_drawn.erase(k)
		return h

	## Draws a part again when what it shows has changed.
	func _part(k: String, from: Array, make: Callable) -> void:
		if not _holders.has(k) or not is_instance_valid(_holders[k]):
			return
		var key := str(from)
		if _drawn.get(k, "") == key:
			return
		var again := _drawn.has(k)
		_drawn[k] = key
		MobileKit.swap(_holders[k], make.call() as Control, again)

	# -------------------------------------------------------------- views ---

	func _build_room() -> void:
		var title := I18n.t("Watch") if watch else I18n.t("Race weekend")
		MobileKit.top_bar(_app, _room_view, title, func() -> void: MobileLobby.leave(_app), _top_right(true), false)
		var left := MobileKit.col([_holder("head"), _drivers()], 0.7)
		MobileKit.inset(_room_view, MobileKit.enter(left, "l"), MobileKit.PAD, MobileKit.TOP, MobileKit.PAD + MobileLobby.SIDE_W + 1.4, 1.6)
		var side := MobileKit.col([_holder("circuit"), _holder("car"), MobileKit.gap(), _holder("hint"), _holder("go")], 0.8)
		MobileKit.inset(_room_view, MobileKit.enter(side, "r", 0.04), MobileKit.screen.x - MobileKit.PAD - MobileLobby.SIDE_W, MobileKit.TOP, MobileKit.PAD, 1.6)

	func _build_settings() -> void:
		_settings_view = _view_root()
		MobileKit.top_bar(_app, _settings_view, I18n.t("Race settings"), func() -> void: show_view("room"), _top_right(false), false)
		var rail_h := _holder("rail")
		MobileKit.pin(_settings_view, MobileKit.enter(rail_h, "l"), "tl", MobileKit.PAD, MobileKit.TOP)
		var body := _holder("section")
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		MobileKit.inset(_settings_view, MobileKit.enter(body, "r", 0.04), MobileKit.PAD + 17.0 + 1.2, MobileKit.TOP, MobileKit.PAD, 1.6)

	## The room or its race settings.
	func show_view(v: String) -> void:
		if v == view:
			return
		view = v
		if v == "settings":
			if _settings_view != null:
				_settings_view.queue_free()
			_build_settings()
			_room_view.visible = false
		else:
			if _settings_view != null:
				for k: String in ["rail", "section"]:
					_holders.erase(k)
				for k: String in _drawn.keys():
					if str(k).begins_with("set_") or k == "rail" or k == "section":
						_drawn.erase(k)
				_settings_view.queue_free()
				_settings_view = null
			_room_view.visible = true
			for c: Node in _room_view.get_children():
				MobileKit.enter(c as Control, "in")
		refresh()
		UIW.focus_first.call_deferred(_settings_view if v == "settings" else _room_view)

	## The top bar's right: the room's code (a tap copies it), the invitation, the chat and the settings.
	func _top_right(with_code: bool) -> Array:
		var out: Array = []
		var code := str(_app.room.get("code", ""))
		var hosted := LocalRoom.is_hosted_code(code)
		if with_code:
			var words := MobileKit.row([MobileKit.text(I18n.t("Hosted on this phone") if hosted else I18n.t("Room code"), 1.25, MobileKit.SOFT, 700), MobileKit.title(code, 1.9, Color.WHITE, 900)], 0.7)
			var chip := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.7, Vector2(1.2, 0.0)), words, MobileKit.v(0.0, 3.9))
			chip.tooltip_text = I18n.t("Copy")
			chip.pressed.connect(func() -> void:
				DisplayServer.clipboard_set(code)
				_app.toast(I18n.t("Room code copied")))
			out.append(chip)
			if Account.account() != null and not hosted and not watch:
				out.append(MobileKit.square("users-three", I18n.t("Invite friends"), func() -> void: MobileLobby._invite(_app, code)))
		var chat := MobileKit.square("chat-circle-dots", I18n.t("Chat"), _open_chat)
		_chat_buttons.append(chat)
		_dot(chat)
		out.append(chat)
		out.append(MobileKit.square("gear-six", I18n.t("Settings"), _app.open_settings))
		return out

	# ------------------------------------------------------------ refresh ---

	func refresh() -> void:
		var room := _app.room
		if room.is_empty() or room.get("players") == null:
			return
		var c: Dictionary = room.conditions
		var track := str(c.trackId)
		var mine := _app.my_info()
		var edit: bool = mine.get("host", false) and room.phase == "lobby" and not watch
		_app.bg.visible = true
		MobileStage.show_photo(_app, MobileKit.circuit(track), MobileLobby.SHADES, Vector2(0.5, 0.6))
		if view == "room":
			_refresh_room(room, mine, edit)
		else:
			_refresh_settings(room, edit)

	func _refresh_room(room: Dictionary, mine: Dictionary, edit: bool) -> void:
		var c: Dictionary = room.conditions
		_part("head", [room.players.size(), room.get("spectators", 0), edit], func() -> Control: return MobileLobby._head(_app, room, edit))
		_part("circuit", [c, room.raceLaps, room.raceMinutes, room.sessionMinutes, room.get("practiceMinutes", 0), room.get("rules", {}), edit], func() -> Control: return MobileLobby._circuit_card(_app, room, edit, func() -> void: show_view("settings")))
		_fill_rows(room, edit)
		if watch:
			_part("car", [], func() -> Control: return MobileLobby._watching())
			_part("hint", [], func() -> Control: return Control.new())
			_part("go", [], func() -> Control: return MobileKit.btn(I18n.t("Leave"), "white", func() -> void: MobileLobby.leave(_app), {"w": MobileLobby.SIDE_W, "h": 5.0}))
			return
		var cars := LobbyScreen.cars_for(_app)
		var car := LobbyScreen.car_by_id(cars, mine.get("carId"))
		_part("car", [car.get("id", ""), room.phase, Settings.data.livery], func() -> Control: return MobileLobby._my_car(_app, car, room.phase == "lobby"))
		var st := LobbyScreen.main_state(_app, room, mine, car, mine.get("host", false))
		var dl := LobbyScreen.download_state(st.pack) if st.what == "download" else {}
		var hint: Variant = dl.get("hint") if st.what == "download" else st.hint
		if hint != null:
			_part("hint", [hint], func() -> Control: return MobileKit.wrap(MobileKit.text(str(hint), 1.25, MobileKit.SOFT, 600)))
		_part("go", [st, dl], func() -> Control: return MobileLobby._go(_app, st, dl, _pick_car))

	## The drivers' rows: one each, drawn again only when what it shows has changed; new ones come in, gone ones go.
	func _fill_rows(room: Dictionary, edit: bool) -> void:
		var seen := {}
		var i := 0
		for p: Dictionary in room.players:
			var id := str(p.id)
			seen[id] = true
			var key := str([p.nick, p.carId, p.ready, p.host, p.bot, p.connected, p.get("waiting", false), p.get("tyre", ""), id == _app.me, edit and p.bot])
			var h: MarginContainer = _rows.get(id)
			if h == null:
				h = MarginContainer.new()
				h.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_rows[id] = h
				_list.add_child(h)
				h.set_meta("key", key)
				h.add_child(MobileLobby._driver(_app, p, edit))
				if _drawn.has("rows"):
					MobileKit.enter(h, "in")
			elif str(h.get_meta("key")) != key:
				h.set_meta("key", key)
				MobileKit.swap(h, MobileLobby._driver(_app, p, edit), false)
			_list.move_child(h, i)
			i += 1
		for id: String in _rows.keys():
			if not seen.has(id):
				(_rows[id] as Control).queue_free()
				_rows.erase(id)
		_drawn["rows"] = true

	func _drivers() -> Control:
		var s := MobileKit.list([], 0.5)
		_list = s.get_child(0) as VBoxContainer
		return s

	func _refresh_settings(room: Dictionary, edit: bool) -> void:
		_part("rail", [_section], func() -> Control:
			return MobileKit.rail(MobileLobby.SECTIONS.map(func(s: Array) -> Array: return [s[0], I18n.t(s[1]), s[2]]), _section, func(k: Variant) -> void:
				_section = str(k)
				refresh(), 17.0))
		_part("section", [_section, edit, room.conditions.trackId], func() -> Control: return _section_page(room, edit))
		_refresh_rows(room, edit)

	## A section of the race settings: its rows, each a part of its own.
	func _section_page(room: Dictionary, edit: bool) -> Control:
		for k: String in _drawn.keys():
			if str(k).begins_with("set_"):
				_drawn.erase(k)
		var col := MobileKit.vbox(0.6)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not edit:
			col.add_child(MobileKit.tag(I18n.t("Only the host can change this"), MobileKit.PANEL, MobileKit.GO, "lock-simple"))
		var rows: Array = []
		match _section:
			"circuit":
				col.add_child(MobileLobby._circuits(_app, room, edit))
			"session":
				rows = ["format", "practice", "quali", "race"]
				if not LocalRoom.is_local_code(str(room.code)):
					rows.append("public")
			"conditions":
				rows = ["weather", "time", "changes", "forecast"]
			"rules":
				rows = RoomSettings.rules().map(func(r: Array) -> String: return r[0])
		for k: String in rows:
			col.add_child(_holder("set_" + k))
		return MobileKit.list([col], 0.0)

	func _refresh_rows(room: Dictionary, edit: bool) -> void:
		var c: Dictionary = room.conditions
		var local := LocalRoom.is_local_code(str(room.code))
		var a := _app
		match _section:
			"session":
				var fmt := RoomSettings.format_now(room, local)
				_part("set_format", [fmt, edit, local], func() -> Control: return MobileLobby._choice(I18n.t("Format"), "", RoomSettings.format_options(room, local), fmt, func(v: Variant) -> void: RoomSettings.send_format(a, v, local), edit))
				var pm := int(room.get("practiceMinutes", 0))
				_part("set_practice", [pm, edit], func() -> Control: return MobileLobby._choice(I18n.t("Practice length"), "", RoomSettings.practice_options(), pm, func(v: Variant) -> void: RoomSettings.send_practice(a, v), edit))
				var qm := int(room.sessionMinutes)
				_part("set_quali", [qm, edit], func() -> Control: return MobileLobby._choice(I18n.t("Qualifying length"), "", RoomSettings.session_options(), qm, func(v: Variant) -> void: RoomSettings.send_session(a, v), edit))
				var rk := RoomSettings.race_key(room)
				_part("set_race", [rk, edit], func() -> Control: return MobileLobby._choice(I18n.t("Race length"), "", RoomSettings.race_options(), rk, func(v: Variant) -> void: RoomSettings.send_race(a, v), edit))
				var pub: bool = room.get("isPublic", false)
				_part("set_public", [pub, edit], func() -> Control: return MobileLobby._toggle(I18n.t("Public room"), I18n.t("Public: listed, anyone can join or watch"), pub, func(v: bool) -> void: RoomSettings.send_public(a, v), edit))
			"conditions":
				_part("set_weather", [c.weather, edit], func() -> Control: return MobileLobby._choice(I18n.t("Weather"), "", RoomSettings.weather_options(), c.weather, func(v: Variant) -> void: RoomSettings.send_conditions(a, {"weather": v}), edit))
				_part("set_time", [c.time, edit], func() -> Control: return MobileLobby._choice(I18n.t("Time of day"), "", RoomSettings.time_options(), c.time, func(v: Variant) -> void: RoomSettings.send_conditions(a, {"time": v}), edit))
				_part("set_changes", [c.changes, edit], func() -> Control: return MobileLobby._choice(I18n.t("Weather changes"), "", RoomSettings.change_options(), c.changes, func(v: Variant) -> void: RoomSettings.send_conditions(a, {"changes": v}), edit))
				_part("set_forecast", [c, edit], func() -> Control: return MobileLobby._forecast(a, room, edit))
			"rules":
				var rules: Dictionary = room.get("rules", {})
				for r: Array in RoomSettings.rules():
					var k: String = r[0]
					var on: bool = rules.get(k, false)
					_part("set_" + k, [on, edit], func() -> Control: return MobileLobby._toggle(r[1], r[2], on, func(v: bool) -> void: RoomSettings.send_rule(a, k, v), edit))

	# --------------------------------------------------------------- news ---

	func _on_message(m: Dictionary) -> void:
		if m.get("t") != "chat":
			return
		_chat.append([str(m.get("nick", "")), str(m.get("text", "")), bool(m.get("rc", false)), str(m.get("from", ""))])
		if _chat.size() > MobileLobby.CHAT_KEEP:
			_chat.pop_front()
		if _chat_box != null and is_instance_valid(_chat_box):
			_chat_box.add_child(MobileLobby._chat_line(_app, _chat.back()))
			MobileLobby._chat_to_end(_chat_box)
		else:
			_unread += 1
			_dots()

	func _on_pack(_id: String) -> void:
		if is_inside_tree():
			refresh()

	## The chat's buttons on screen (the settings' top bar's goes with it: a list that can hold freed nodes, untyped).
	func _dots() -> void:
		_chat_buttons = _chat_buttons.filter(func(b: Variant) -> bool: return is_instance_valid(b))
		for b: Variant in _chat_buttons:
			_dot(b as Control)

	## The chat's button: a red dot while lines wait.
	func _dot(b: Control) -> void:
		var has := b.has_meta("dot")
		if _unread > 0 and not has:
			MobileKit.red_dot(b)
			b.set_meta("dot", b.get_child(-1))
		elif _unread == 0 and has:
			(b.get_meta("dot") as Node).queue_free()
			b.remove_meta("dot")

	func _open_chat() -> void:
		_unread = 0
		_dots()
		_chat_box = MobileLobby._chat_window(_app, _chat, watch)

	## Your cars to choose from (every car online; yours in a race hosted on this phone), the ones taken marked.
	func _pick_car() -> void:
		MobileLobby._car_picker(_app)

# -------------------------------------------------------------- the room ---

## The drivers' heading: how many of how many, who watches; the host adds AI drivers.
static func _head(app: App, room: Dictionary, edit: bool) -> Control:
	var words := I18n.t("{n} of {max}", {"n": room.players.size(), "max": Const.MAX_PLAYERS})
	if int(room.get("spectators", 0)) > 0:
		words += "  ·  " + I18n.t("{n} watching", {"n": int(room.spectators)})
	var parts: Array = [MobileKit.title(I18n.t("Drivers"), 2.0), MobileKit.text(words, 1.35, MobileKit.SOFT, 700), MobileKit.gap()]
	if edit:
		var add := MobileKit.btn(I18n.t("Add AI driver"), "dark", func() -> void: app.send({"t": "addBot"}), {"icon": "plus", "h": 3.9, "size": 1.4})
		add.disabled = room.players.size() >= Const.MAX_PLAYERS
		parts.append(add)
	var r := MobileKit.row(parts, 1.0)
	r.custom_minimum_size.y = MobileKit.r(3.9)
	return r

## A driver: their helmet, name and car; host, AI, ready or away; the host takes an AI driver out.
static func _driver(app: App, p: Dictionary, edit: bool) -> Control:
	var me: bool = p.id == app.me
	var fg := MobileKit.INK if me else Color.WHITE
	var soft := Color("4a4e57") if me else MobileKit.SOFT
	var car_words := I18n.t("choosing…")
	if p.carId != null:
		# a car the app no longer has shows as the one it is drawn as (CarsDb.FALLBACK)
		var shown := CarsDb.resolve(str(p.carId))
		car_words = str(shown.get("name", str(p.carId)))
	elif p.get("waiting", false):
		car_words = I18n.t("next race")
	# the host's and an AI driver's marks before the car, under the name
	var line: Array = []
	if p.host:
		line.append(MobileKit.tag(I18n.t("Host"), MobileKit.GO, MobileKit.INK, "crown"))
	if p.bot:
		line.append(MobileKit.tag(I18n.t("AI"), Color("5c616c")))
	line.append(MobileKit.trim(MobileKit.text(car_words, 1.3, soft, 600)))
	var who := MobileKit.col([MobileKit.trim(MobileKit.text(str(p.nick), 1.55, fg, 700)), MobileKit.row(line, 0.5)], 0.0)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	var parts: Array = [MobileFriends.helmet(str(p.id)), who]
	if p.carId != null and p.get("tyre") != null:
		var tyre := UIW.image("res://assets/ui/tyre_%s.webp" % str(p.get("tyre", "medium")), MobileKit.v(2.4, 2.4))
		tyre.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		parts.append(tyre)
	var state: Control
	if not p.connected:
		state = MobileKit.tag(I18n.t("Offline"), MobileKit.HOT)
	elif p.ready:
		state = MobileKit.tag(I18n.t("Ready"), MobileKit.BUY, MobileKit.INK, "check")
	else:
		state = MobileKit.text(I18n.t("Not ready"), 1.3, soft, 700)
	var box := CenterContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size.x = MobileKit.r(9.0)
	box.add_child(state)
	parts.append(box)
	if p.bot and edit:
		var id := str(p.id)
		parts.append(MobileKit.square("x", I18n.t("Remove"), func() -> void: app.send({"t": "removeBot", "id": id}), false, Color(1, 1, 1, 0.0), soft))
	var row := MobileKit.panel(MobileKit.row(parts, 1.0), Vector2(1.1, 0.35), Color.WHITE if me else MobileKit.PANEL)
	row.custom_minimum_size.y = MobileKit.r(5.0)
	if not p.connected:
		row.modulate.a = 0.75
	return row

## The circuit: its shape and name, the race in a few words; a tap opens the race settings (the host changes them).
static func _circuit_card(app: App, room: Dictionary, edit: bool, open: Callable) -> Control:
	var c: Dictionary = room.conditions
	var track := str(c.trackId)
	var t := app.track_entry(track)
	var plan := Weather.plan_weather(int(c.seed), c)
	var name := MobileCircuit.name_of(app, track)
	var title := MobileKit.row([], 0.6)
	var fl := MobileCircuit.flag_of(app, track, 1.4)
	if fl.texture != null:
		title.add_child(fl)
	title.add_child(MobileKit.title(name, MobileKit.fit(name, 2.4, SIDE_W - 11.0)))
	var facts_line := MobileCircuit.place_of(app, track)
	facts_line += ("  ·  " if facts_line != "" else "") + "%.2f km" % (float(t.get("length", 0.0)) / 1000.0)
	var words := MobileKit.col([title, MobileKit.trim(MobileKit.text(facts_line, 1.25, MobileKit.SOFT, 600))], 0.0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var head := MobileKit.row([MobileCircuit.new(track, 4.0, MobileKit.GO, 0.05), words], 0.9)
	var pm := int(room.get("practiceMinutes", 0))
	var rules: Dictionary = room.get("rules", {})
	var on := RoomSettings.rules().filter(func(r: Array) -> bool: return rules.get(r[0], false)).size()
	var icon := UIW.WeatherIcon.new(plan.kind, MobileKit.r(1.8))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# the race in a few words: the weather and the race, the sessions before it, the rules and the way in
	var fact := func(mark: Variant, words: String, c: Color = Color.WHITE) -> Control:
		var m: Control = mark if mark is Control else MobileKit.icon(str(mark), 1.7, c)
		var r := MobileKit.row([m, MobileKit.trim(MobileKit.text(words, 1.25, c, 700))], 0.5)
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return r
	var sessions := I18n.t("Qualifying {m} min", {"m": int(room.sessionMinutes)})
	if pm > 0:
		sessions = I18n.t("Practice {m} min", {"m": pm}) + "  ·  " + sessions
	var more := MobileKit.row([MobileKit.gap(), MobileKit.text(I18n.t("Change") if edit else I18n.t("See all"), 1.3, MobileKit.GO, 800), MobileKit.icon("caret-right", 1.4, MobileKit.GO)], 0.2)
	more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var facts := MobileKit.col([MobileKit.row([fact.call(icon, I18n.t(Weather.LABEL[plan.kind]) + " " + Weather.format_hour(plan.startHour)), fact.call("flag-checkered", _race_words(room))], 1.0),
		fact.call("timer", sessions),
		MobileKit.row([fact.call("flag-pennant", I18n.t("{n} of {max} rules on", {"n": on, "max": RoomSettings.rules().size()}) if on > 0 else I18n.t("Ghost cars")), more], 1.0)], 0.3)
	var b := MobileKit.card(MobileKit.col([head, facts], 0.6), open, {"photo": "t_" + MobileKit.circuit(track).trim_prefix("c_"), "w": SIDE_W, "radius": 1.0, "pad": Vector2(1.2, 0.9),
		"shade": [[0.0, 0.94], [0.6, 0.82], [1.0, 0.6]]})
	b.tooltip_text = I18n.t("Race settings")
	return b

## The race's length in a few words: "5 laps", "20 min + 1 lap", "Qualifying only".
static func _race_words(room: Dictionary) -> String:
	var k := RoomSettings.race_key(room)
	var n := int(k.substr(1))
	if k[0] == "T":
		return I18n.t("{m} min + 1 lap", {"m": n})
	return I18n.t("Qualifying only") if n == 0 else MobileCircuit.laps(n)

## Your car (a tap changes it, in the lobby).
static func _my_car(app: App, car: Dictionary, can: bool) -> Control:
	var id := str(car.get("id", ""))
	var name := MobileKit.trim(MobileKit.text(str(car.get("name", I18n.t("Pick a car"))).trim_prefix(str(car.get("manufacturer", ""))).strip_edges(), 1.45, Color.WHITE, 800))
	var words := MobileKit.col([name, MobileKit.trim(MobileKit.text(str(car.get("category", "")) if id != "" else I18n.t("Choose the car you race"), 1.25, MobileKit.SOFT, 600))], 0.0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pic: Control = MobileKit.icon("car-profile", 2.6)
	if id != "":
		pic = CarStudio.picture_rect(car, CarStudio.my_livery(), MobileKit.v(8.0, 4.2))
		pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var parts: Array = [pic, words]
	if can:
		parts.append(MobileKit.icon("caret-right", 1.5, MobileKit.SOFT))
	var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.9, Vector2(1.0, 0.3)), MobileKit.row(parts, 0.8), MobileKit.v(SIDE_W, 5.0))
	b.add_theme_stylebox_override("disabled", MobileKit.box(MobileKit.PANEL, 0.9, Vector2(1.0, 0.4)))
	b.tooltip_text = I18n.t("Change the car")
	b.disabled = not can
	b.pressed.connect(func() -> void: _car_picker(app))
	return b

## The big action: Ready, Start race, Pick a car, Waiting, or the circuit's download (main_state, download_state).
static func _go(app: App, st: Dictionary, dl: Dictionary, pick: Callable) -> Control:
	var words := ""
	var cb := func() -> void: LobbyScreen.press_main(app, st)
	var off := false
	match str(st.what):
		"download":
			words = str(dl.text)
			off = dl.off
			var id: String = st.pack
			cb = func() -> void: Packs.download(id)
			if Packs.remote(id).is_empty():
				Packs.refresh()
		"waiting":
			words = I18n.t("Waiting…")
			off = true
		"pick":
			words = I18n.t("Pick a car")
			cb = pick
		"start":
			words = I18n.t("Start race")
			off = not st.can
		_:
			words = I18n.t("Ready")
			if st.on:
				# ready: a white button with a tick (another tap and you are not)
				var w := MobileKit.btn(words, "white", cb, {"icon": "check", "w": SIDE_W, "h": 5.4, "size": 2.0})
				w.tooltip_text = I18n.t("Not ready")
				return UIW.default_focus(w)
	var g := MobileKit.go_button(words, cb, SIDE_W, 5.4, MobileKit.fit(words, 2.6, SIDE_W - 3.0))
	g.disabled = off
	return g

## Watching: what shows here, and when.
static func _watching() -> Control:
	var p := MobileKit.panel(MobileKit.row([MobileKit.icon("video", 2.2, MobileKit.GO), MobileKit.wrap(MobileKit.text(I18n.t("Watching this room: the next session will show here."), 1.35, Color.WHITE, 600))], 0.9), Vector2(1.3, 1.0))
	(p.get_child(0).get_child(1) as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.x = MobileKit.r(SIDE_W)
	return p

# ---------------------------------------------------------------- the car ---

## The cars to race: a class to show, then the cards; one taken by another driver shows who has it.
static func _car_picker(app: App) -> void:
	var m := MobileKit.modal(app, I18n.t("Choose your car"), Callable(), 74.0, "lobby_car")
	var b: VBoxContainer = m.body
	var cars := LobbyScreen.cars_for(app)
	var cats: Array = [["", I18n.t("All")]]
	for c: Dictionary in cars:
		if not cats.any(func(x: Array) -> bool: return x[0] == c.category):
			cats.append([c.category, str(c.category)])
	var slot := MobileKit.vbox(0.0)
	var show := {}
	show.f = func(cat: String) -> void:
		for o in slot.get_children():
			o.queue_free()
		var t := MobileKit.tabs(cats, cat, func(k: Variant) -> void: show.f.call(str(k)), 1.3)
		t.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		slot.add_child(t)
		var gap := Control.new()
		gap.custom_minimum_size.y = MobileKit.r(1.0)
		slot.add_child(gap)
		slot.add_child(_car_strip(app, cars.filter(func(c: Dictionary) -> bool: return cat == "" or c.category == cat), m.close))
	if cats.size() > 2:
		show.f.call("")
	else:
		slot.add_child(_car_strip(app, cars, m.close))
	b.add_child(slot)
	UIW.focus_first.call_deferred(b)

static func _car_strip(app: App, cars: Array, close: Callable) -> Control:
	var room := app.room
	var mine := str(app.my_info().get("carId", ""))
	var cards: Array = []
	var chosen: Control = null
	for car: Dictionary in cars:
		var id: String = car.id
		var owner: Variant = (room.get("carLocks", {}) as Dictionary).get(id)
		var taken := ""
		if owner != null and owner != app.me:
			for p: Dictionary in room.players:
				if p.id == owner:
					taken = str(p.nick)
		var c := MobileKit.vbox(0.3)
		var top: Array = [MobileKit.tag(str(car.category), MobileKit.DARK), MobileKit.gap()]
		if id == mine:
			top.append(MobileKit.icon("check", 1.6, MobileKit.BUY))
		c.add_child(MobileKit.row(top, 0.4))
		var pic := CarStudio.picture_rect(car, CarStudio.livery_of(id) if Garage.usable(id) else CarStudio.my_livery(), Vector2.ZERO)
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size.y = MobileKit.r(5.6)
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if taken != "":
			pic.modulate.a = 0.4
		c.add_child(pic)
		c.add_child(MobileKit.trim(MobileKit.text(str(car.name).trim_prefix(str(car.get("manufacturer", ""))).strip_edges(), 1.35, Color.WHITE, 700)))
		c.add_child(MobileKit.trim(MobileKit.text(taken if taken != "" else I18n.t("Your car") if id == mine else " ", 1.25, MobileKit.HOT if taken != "" else MobileKit.BUY, 700)))
		var opts := {"w": 16.0, "h": 13.4, "color": MobileKit.DARK, "pad": Vector2(1.1, 0.9), "radius": 1.0}
		if id == mine:
			opts.edge = Color.WHITE
		var pick := func() -> void:
			close.call()
			_choose(app, id)
		var card := MobileKit.card(c, pick if taken == "" and id != mine else Callable(), opts)
		card.tooltip_text = str(car.name)
		if id == mine:
			chosen = card
		cards.append(card)
	var s := MobileKit.strip(cards)
	s.custom_minimum_size.y = MobileKit.r(13.4)
	s.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if chosen != null:
		MobileKit.centre_on(s, chosen)
	return s

## A car chosen: yours is driven with its own paint (Garage.drive), and the room hears both, as when the lobby picks
## your first car (LobbyScreen.ensure_car); one you do not own is raced in the paint you have on (as on a computer).
static func _choose(app: App, id: String) -> void:
	var own := Garage.usable(id)
	if own:
		Garage.drive(id)
	app.send({"t": "selectCar", "carId": id})
	if own:
		app.send({"t": "setLivery", "livery": (Settings.data.livery as Dictionary).duplicate()})

# ----------------------------------------------------------- the settings ---

## A setting with its choices: the value between two arrows (the host's), or the value alone.
static func _choice(label: String, note: String, options: Array, current: Variant, pick: Callable, edit: bool) -> Control:
	var at := -1
	for i in options.size():
		if options[i][0] == current:
			at = i
	var words := str(options[at][1]) if at >= 0 else ""
	var v := MobileKit.trim(MobileKit.text(words, 1.45, Color.WHITE, 800))
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := MobileKit.hbox(0.0)
	if edit:
		var arrow := func(kind: String, d: int) -> Control:
			var to := at + d
			var can := to >= 0 and to < options.size()
			var i := MobileKit.icon(kind, 1.7, Color.WHITE if can else Color(1, 1, 1, 0.25))
			i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			var b := MobileKit.Tap.new(MobileKit.box(Color(1, 1, 1, 0), 0.6), i, MobileKit.v(4.2, 4.2))
			b.disabled = not can
			b.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
			b.tooltip_text = label
			if can:
				var key: Variant = options[to][0]
				b.pressed.connect(func() -> void: pick.call(key))
			return b
		row.add_child(arrow.call("caret-left", -1))
		row.add_child(v)
		row.add_child(arrow.call("caret-right", 1))
	else:
		row.add_child(v)
	var box := MobileKit.panel(row, Vector2(0.0 if edit else 1.0, 0.0), Color(1, 1, 1, 0.1), 0.6)
	box.custom_minimum_size = MobileKit.v(22.0, 4.2)
	return _setting(label, note, box)

## A rule or a choice that is on or off.
static func _toggle(label: String, note: String, on: bool, pick: Callable, edit: bool) -> Control:
	var right: Control
	if edit:
		right = MobileKit.tabs([[false, I18n.t("Off")], [true, I18n.t("On")]], on, func(v: Variant) -> void: if bool(v) != on: pick.call(bool(v)), 1.35)
	else:
		var t := MobileKit.text(I18n.t("On") if on else I18n.t("Off"), 1.45, MobileKit.BUY if on else MobileKit.SOFT, 800)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		right = MobileKit.panel(t, Vector2(1.0, 0.0), Color(1, 1, 1, 0.1), 0.6)
	right.custom_minimum_size = MobileKit.v(14.0, 4.2)
	return _setting(label, note, right)

static func _setting(label: String, note: String, right: Control) -> Control:
	var words := MobileKit.col([MobileKit.text(label, 1.45, Color.WHITE, 700)], 0.1)
	if note != "":
		words.add_child(MobileKit.wrap(MobileKit.text(note, 1.25, MobileKit.SOFT, 500)))
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var p := MobileKit.panel(MobileKit.row([words, right], 1.4), Vector2(1.4, 0.6))
	p.custom_minimum_size.y = MobileKit.r(5.4)
	return p

## The forecast the conditions make: the weather and the hour, the track, the air and the track's temperatures; the host
## asks for a new one.
static func _forecast(app: App, room: Dictionary, edit: bool) -> Control:
	var c: Dictionary = room.conditions
	var plan := Weather.plan_weather(int(c.seed), c)
	var w0 := Weather.weather_at(plan, 0.0)
	var temp0 := Weather.temperatures(plan, w0, app.track_entry(str(c.trackId)).get("map", "nurburgring"))
	var state := "wet" if w0.wetness > 0.3 else ("damp" if w0.wetness > 0.05 else "dry")
	var change := I18n.t("Stable conditions")
	if plan.get("change") != null:
		change = I18n.t("{weather} from about minute {min}", {"weather": I18n.t(Weather.LABEL[plan.change.to]), "min": maxi(1, roundi(plan.change.atSec / 60.0))})
	var icon := UIW.WeatherIcon.new(plan.kind, MobileKit.r(4.4))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var words := MobileKit.col([MobileKit.title(I18n.t(Weather.LABEL[plan.kind]) + "  " + Weather.format_hour(plan.startHour), 2.0),
		MobileKit.wrap(MobileKit.text(I18n.t("%s track" % state) + " · " + change, 1.3, MobileKit.SOFT, 600))], 0.2)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var temps := MobileKit.row([], 1.6)
	for t: Array in [[I18n.t("Air"), temp0.airC], [I18n.t("Track"), temp0.trackC]]:
		temps.add_child(MobileKit.col([MobileKit.text("%d °C" % roundi(t[1]), 1.8, Color.WHITE, 800), MobileKit.text(t[0], 1.25, MobileKit.SOFT, 600)], -0.2))
	var parts: Array = [icon, words, temps]
	if edit:
		parts.append(MobileKit.btn(I18n.t("New forecast"), "dark", func() -> void: RoomSettings.send_conditions(app, {"reroll": true}), {"icon": "arrows-clockwise", "h": 4.2, "size": 1.4}))
	var p := MobileKit.panel(MobileKit.row(parts, 1.2), Vector2(1.4, 0.9))
	p.custom_minimum_size.y = MobileKit.r(6.4)
	return p

## Every circuit as a card (its photo, shape and name; the one chosen lit), and the layouts of the one chosen.
static func _circuits(app: App, room: Dictionary, edit: bool) -> Control:
	var tracks: Array = app.track_index
	var track := app.track_entry(str(room.conditions.trackId))
	if track.is_empty():
		track = tracks[0]
	var col := MobileKit.vbox(0.9)
	var layouts: Array = tracks.filter(func(t: Dictionary) -> bool: return LobbyScreen.circuit_of(t) == LobbyScreen.circuit_of(track))
	if layouts.size() > 1:
		var items: Array = layouts.map(func(t: Dictionary) -> Array: return [t.id, "%s · %.2f km" % [I18n.t(str(t.name)).trim_prefix("Nürburgring ").strip_edges(), float(t.length) / 1000.0]])
		var tabs := MobileKit.tabs(items, track.id, func(k: Variant) -> void: if edit and str(k) != str(track.id): RoomSettings.send_conditions(app, {"trackId": str(k)}), 1.3)
		tabs.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		if not edit:
			for b: Node in tabs.find_children("*", "BaseButton", true, false):
				(b as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
				(b as Control).focus_mode = Control.FOCUS_NONE
		col.add_child(tabs)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", roundi(MobileKit.r(0.8)))
	grid.add_theme_constant_override("v_separation", roundi(MobileKit.r(0.8)))
	var w := (MobileKit.screen.x - 2.0 * MobileKit.PAD - 18.2 - 1.6) / 3.0
	var seen := {}
	for t: Dictionary in tracks:
		var key := LobbyScreen.circuit_of(t)
		if seen.has(key):
			continue
		seen[key] = true
		var group: Array = tracks.filter(func(x: Dictionary) -> bool: return LobbyScreen.circuit_of(x) == key)
		var on := LobbyScreen.circuit_of(track) == key
		var shown: Dictionary = track if on else group[0]
		var id: String = shown.id
		var line := MobileCircuit.new(id, 3.6)
		line.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var top: Array = [MobileKit.gap(), line]
		if not Packs.ready_for(id):
			var dl := MobileKit.tag(I18n.t("Download"), Color(0, 0, 0, 0.7))
			dl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			top.push_front(dl)
		var c := MobileKit.col([MobileKit.row(top, 0.2), MobileKit.gap(), MobileKit.trim(MobileKit.text(MobileCircuit.name_of(app, id), 1.3, Color.WHITE, 800))], 0.0)
		var first: String = group[0].id
		var opts := {"photo": "t_" + MobileKit.circuit(id).trim_prefix("c_"), "w": w, "h": 8.0, "radius": 1.0, "pad": Vector2(0.9, 0.6), "shade": [[0.0, 0.92], [0.7, 0.28], [1.0, 0.35]]}
		if on:
			opts.edge = MobileKit.GO
		var b := MobileKit.card(c, (func() -> void: RoomSettings.send_conditions(app, {"trackId": first})) if edit and not on else Callable(), opts)
		b.tooltip_text = MobileCircuit.name_of(app, id)
		if not edit and not on:
			b.modulate.a = 0.6
		grid.add_child(b)
	col.add_child(grid)
	return col

# --------------------------------------------------------------- invites ---

## Your friends, each with Invite: it shows in their friends list for 15 minutes with Join (Account.invite_to_race).
static func _invite(app: App, code: String) -> void:
	var m := MobileKit.modal(app, I18n.t("Invite friends"), Callable(), 52.0, "lobby_invite")
	var b: VBoxContainer = m.body
	var list := MobileKit.vbox(0.5)
	list.add_child(MobileKit.text(I18n.t("Loading your friends…"), 1.4, MobileKit.SOFT))
	var s := MobileKit.list([list], 0.0)
	s.custom_minimum_size.y = MobileKit.r(minf(24.0, MobileKit.screen.y - 15.0))
	b.add_child(s)
	var friends: Array = await Account.friends()
	if not is_instance_valid(list):
		return
	for c in list.get_children():
		c.queue_free()
	var any := false
	for f: Dictionary in friends:
		if f.status != "friend":
			continue
		any = true
		var id: String = f.id
		var btn := MobileKit.btn(I18n.t("Invite"), "white", Callable(), {"h": 3.8, "size": 1.45, "w": 10.0})
		btn.pressed.connect(func() -> void:
			btn.disabled = true
			var r: Dictionary = await Account.invite_to_race(id, code)
			if not is_instance_valid(btn):
				return
			if r.ok:
				(btn.find_children("*", "Label", true, false)[0] as Label).text = I18n.t("Invited")
			else:
				btn.disabled = false
				# (a game server from before invitations has no such route: "Not found.")
				var msg := str(r.error)
				app.toast_error(I18n.t("Invitations need the latest game server.") if msg == "" or msg.to_lower().begins_with("not found") else msg))
		var where := I18n.t("In the game") if f.get("presence") != null else I18n.t("Offline")
		var who := MobileKit.col([MobileKit.trim(MobileKit.text(str(f.nick), 1.5, Color.WHITE, 700)), MobileKit.text(where, 1.25, MobileKit.BUY if f.get("presence") != null else MobileKit.SOFT, 600)], -0.1)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := MobileKit.panel(MobileKit.row([MobileFriends.helmet(id), who, btn], 1.0), Vector2(1.1, 0.4), Color(1, 1, 1, 0.06))
		row.custom_minimum_size.y = MobileKit.r(5.0)
		list.add_child(row)
	if not any:
		list.add_child(MobileKit.wrap(MobileKit.text(I18n.t("No friends yet: add them by their driver name in Friends."), 1.4, MobileKit.SOFT)))
	UIW.focus_first.call_deferred(b)

# ------------------------------------------------------------------ chat ---

## The room's chat: the lines so far, and yours to send (drivers only: a spectator reads). Returns the lines' box, for
## the page to add to while it is open.
static func _chat_window(app: App, lines: Array, watch: bool) -> VBoxContainer:
	var m := MobileKit.modal(app, I18n.t("Chat"), Callable(), 58.0, "lobby_chat")
	var b: VBoxContainer = m.body
	var box := MobileKit.vbox(0.5)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for l: Array in lines:
		box.add_child(_chat_line(app, l))
	if lines.is_empty():
		box.add_child(MobileKit.text(I18n.t("No messages yet."), 1.35, MobileKit.SOFT, 600))
	var s := MobileKit.list([box], 0.0)
	s.custom_minimum_size.y = MobileKit.r(clampf(MobileKit.screen.y - 22.0, 10.0, 22.0))
	b.add_child(s)
	_chat_to_end(box)
	if watch:
		b.add_child(MobileKit.text(I18n.t("Watching: you can read the chat."), 1.3, MobileKit.SOFT, 600))
		return box
	var line := MobileKit.Edit.new(I18n.t("Say something"), Validation.CHAT_MAX_LEN, 1.5)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var send := MobileKit.btn(I18n.t("Send"), "go", Callable(), {"h": 4.4, "w": 10.0})
	var go := func() -> void:
		var text := Validation.clean_chat(line.text)
		if text.is_empty() or send.disabled:
			return
		app.send({"t": "chat", "text": text})
		line.clear()
		# the room takes a line every CHAT_MIN_GAP_MS at most: one sooner would be lost
		send.disabled = true
		var id := send.get_instance_id()
		app.get_tree().create_timer(Const.CHAT_MIN_GAP_MS / 1000.0).timeout.connect(func() -> void:
			var again := instance_from_id(id) as Button
			if again != null:
				again.disabled = false)
	send.pressed.connect(go)
	line.text_submitted.connect(func(_t: String) -> void: go.call())
	b.add_child(MobileKit.row([line, send], 0.8))
	return box

static func _chat_line(app: App, l: Array) -> Control:
	var me: bool = l[3] == app.me
	var nick := MobileKit.text(str(l[0]), 1.35, MobileKit.GO if me else Color.WHITE, 800)
	nick.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var parts: Array = [nick]
	if l[2]:
		var rc := MobileKit.tag(I18n.t("Race control"), MobileKit.BLUEPRINT, MobileKit.INK)
		rc.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		parts.append(rc)
	var said := MobileKit.wrap(MobileKit.text(str(l[1]), 1.35, Color("dfe2e8"), 500))
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parts.append(said)
	return MobileKit.row(parts, 0.7)

## The chat's list shows its last line, once laid out (by its id: the window may be closed before).
static func _chat_to_end(box: VBoxContainer) -> void:
	var s := box.get_parent().get_parent() as ScrollContainer
	if s == null:
		return
	var id := s.get_instance_id()
	var go := func() -> void:
		var sc := instance_from_id(id) as ScrollContainer
		if sc != null:
			sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value)
	var tree := Engine.get_main_loop() as SceneTree
	# (two frames: laid out, then the bar knows its end)
	tree.process_frame.connect(func() -> void: tree.process_frame.connect(go, CONNECT_ONE_SHOT), CONNECT_ONE_SHOT)
