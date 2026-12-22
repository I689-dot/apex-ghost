extends Node
## A phone's room with other people (MobileLobby) and its briefing (MobileBriefing), driven as a player does, in a room
## run on this device (LocalRoom under a code, as a race hosted on the phone) with made-up drivers joining through the
## room's own messages: the page stays the same page while the room changes (a driver joins, readies, leaves; the host
## changes a setting) and only the part that changed is drawn again; who may change what; the car chosen; the chat;
## start, the briefing's tyres and Ready to go on to the loading; back and leaving; watching; and a computer's layout
## still showing the PC's lobby. No server; nothing saved (the runner's Settings.testing).
##   tools/godot/gd.sh tests/mobile_lobby_test.gd

const CODE := "K7P4Q"
var failures := 0
var app: App
var _fakes: Array = []

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _wait(s: float = 0.15) -> void:
	await get_tree().create_timer(s).timeout

func _until(so: Callable, s: float = 20.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not so.call() and Time.get_ticks_msec() - t0 < int(s * 1000.0):
		await get_tree().process_frame
	return so.call()

func _fake(nick: String) -> RoomConn:
	# (no callables: the room, a static, outlives this script, and lambdas of a freed script in it crashed the exit)
	var c := RoomConn.new("fake-%d" % _fakes.size())
	LocalRoom.room.on_message(c, JSON.stringify({"t": "hello", "v": Const.PROTOCOL_VERSION, "nick": nick, "session": null}))
	_fakes.append(c)
	return c

func _say(c: RoomConn, m: Dictionary) -> void:
	LocalRoom.room.on_message(c, JSON.stringify(m))

func _page() -> Control:
	return app.ui.get_child(app.ui.get_child_count() - 1)

func _lobby() -> MobileLobby.Page:
	return _page() as MobileLobby.Page

## The button with these words (or this tip), in the page or a window.
func _button(words: String, root: Node = app.ui) -> Button:
	var found: Button = null
	for b: Node in root.find_children("*", "Button", true, false):
		if b.is_queued_for_deletion() or not (b as Button).is_visible_in_tree():
			continue
		if (b as Button).tooltip_text == words or b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == words and not l.is_queued_for_deletion()):
			if found == null or found.is_ancestor_of(b):
				found = b
	return found

func _press(words: String, root: Node = app.ui) -> void:
	var b := _button(words, root)
	_ok(b != null and not b.disabled, "there is a button \"%s\" to press" % words)
	if b != null and not b.disabled:
		b.pressed.emit()

func _says(words: String, root: Node = app.ui) -> bool:
	return root.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == words and not l.is_queued_for_deletion() and l.is_visible_in_tree())

func _player(nick: String) -> Dictionary:
	for p: Dictionary in app.room.get("players", []):
		if p.nick == nick:
			return p
	return {}

## The row a driver's page shows them in (its holder's child), by their id.
func _row(id: String) -> Node:
	var h: Node = _lobby()._rows.get(id)
	return null if h == null or h.get_child_count() == 0 else h.get_child(h.get_child_count() - 1)

func _run() -> void:
	Settings.data.introCinematic = false
	Settings.data.display.menuLayout = "mobile"
	Progression.dry = true
	Progression.reset_cache()
	# four cars of your own: a race hosted on the phone offers the cars you own (LobbyScreen.cars_for)
	var own: Array = CarsDb.selectable().slice(0, 4).map(func(c: Dictionary) -> String: return str(c.id))
	Progression.data().garage = {"owned": own, "bp": {}, "revealed": own, "goal": "", "upg": {}}
	Settings.data.lastCar = own[0]
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await _wait(0.5)

	# a race hosted on this phone, you its host
	LocalRoom.create(CODE)
	var err := await app.join(CODE, "Alex Moreno")
	_ok(err == "", "joined the room hosted on this device")
	await _until(func() -> bool: return _page() is MobileLobby.Page and app.my_info().get("carId") != null)
	var page := _lobby()
	_ok(page != null and app.screen == "lobby", "a phone's room with other people is MobileLobby's page")
	_ok(app.my_info().get("host", false) and app.my_info().get("carId") != null, "you host it, with a car of yours already chosen (ensure_car)")
	_ok(_says(CODE) and _says(I18n.t("Hosted on this phone")), "the room's code shows, as a race hosted on this phone")
	_ok(app.ui.find_children("*", "Button", true, false).all(func(b: Node) -> bool: return b is MobileKit.Tap), "every button of the page is a Tap")
	_ok(_button(I18n.t("Start race")) != null, "alone, the host's action is Start race")
	var my_row := _row(app.me)
	var car_part: Node = page._holders.car.get_child(page._holders.car.get_child_count() - 1)

	# someone joins, takes a car and readies: their row comes, nothing else is drawn again
	var leo := _fake("Leo Brandt")
	await _until(func() -> bool: return page._rows.size() == 2)
	_ok(_page() == page and page._rows.size() == 2 and _says("Leo Brandt"), "a driver joins: their row comes in, the page stays")
	var leo_id: String = _player("Leo Brandt").id
	_say(leo, {"t": "selectCar", "carId": own[1]})
	await _wait()
	var leo_row := _row(leo_id)
	_say(leo, {"t": "ready", "ready": true})
	await _until(func() -> bool: return _player("Leo Brandt").get("ready", false))
	await _wait()
	_ok(_row(leo_id) != leo_row and _says(I18n.t("Ready")), "they are ready: their row is drawn again")
	_ok(_row(app.me) == my_row and page._holders.car.get_child(page._holders.car.get_child_count() - 1) == car_part, "your row and your car are not drawn again")

	# the host adds and removes an AI driver from the page
	_press(I18n.t("Add AI driver"))
	await _until(func() -> bool: return app.room.players.size() == 3)
	_ok(app.room.players.size() == 3 and (app.room.players as Array).any(func(p: Dictionary) -> bool: return p.bot), "Add AI driver: one more on the grid")
	_press(I18n.t("Remove"))
	await _until(func() -> bool: return app.room.players.size() == 2)
	_ok(app.room.players.size() == 2 and page._rows.size() == 2, "and its x takes it out, its row with it")

	# the race settings: the PC's list, sent as the PC sends it
	_press(I18n.t("Race settings"))
	await _wait()
	_ok(page.view == "settings" and _page() == page, "the circuit's card opens the race settings, on the same page")
	var laps := int(app.room.raceLaps)
	var arrows := _page().find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return (b as Button).tooltip_text == I18n.t("Race length") and not (b as Button).disabled and b.is_visible_in_tree())
	_ok(arrows.size() >= 1, "the host's race length has arrows")
	(arrows[arrows.size() - 1] as Button).pressed.emit()
	await _until(func() -> bool: return int(app.room.raceLaps) != laps or int(app.room.get("raceMinutes", 0)) > 0)
	_ok(int(app.room.raceLaps) != laps and _page() == page, "a longer race: the room has it (%d -> %d laps), the page stays" % [laps, int(app.room.raceLaps)])
	page._section = "rules"
	page.refresh()
	await _wait()
	var contact: bool = app.room.get("rules", {}).get("contact", false)
	var on_off := _button(I18n.t("Off") if not contact else I18n.t("On"))
	var all_on := _page().find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return b.is_visible_in_tree() and b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == I18n.t("On")))
	_ok(on_off != null and all_on.size() == 4, "the four rules, each on or off")
	(all_on[0] as Button).pressed.emit()
	await _until(func() -> bool: return app.room.get("rules", {}).get("contact", false) != contact)
	_ok(app.room.get("rules", {}).get("contact", false) != contact, "Car contact switched in the room")
	page._section = "circuit"
	page.refresh()
	await _wait()
	var track := str(app.room.conditions.trackId)
	var other := ""
	for t: Dictionary in app.track_index:
		if LobbyScreen.circuit_of(t) != LobbyScreen.circuit_of(app.track_entry(track)) and Packs.ready_for(str(t.id)):
			other = str(t.id)
			break
	_press(MobileCircuit.name_of(app, other))
	await _until(func() -> bool: return str(app.room.conditions.trackId) != track)
	_ok(str(app.room.conditions.trackId) != track, "another circuit chosen: the room is there (%s)" % str(app.room.conditions.trackId))
	_ok(app.go_back() and page.view == "room" and _page() == page, "back: from the settings to the room")

	# your car: a free one is taken, one taken by another driver cannot be
	page._pick_car()
	await _wait()
	var m: Node = app.top_modal()
	_ok(m != null, "your car opens the cars")
	var leo_car: Dictionary = CarsDb.resolve(str(_player("Leo Brandt").carId))
	var taken := _button(str(leo_car.name), m)
	_ok(taken != null and taken.focus_mode == Control.FOCUS_NONE, "the car Leo has cannot be chosen")
	var mine_before := str(app.my_info().carId)
	var free := ""
	for c: Dictionary in LobbyScreen.cars_for(app):
		if c.id != mine_before and c.id != leo_car.id:
			free = str(c.name)
			break
	_ok(free != "", "a free car to choose (%s)" % free)
	_press(free, m)
	await _until(func() -> bool: return str(app.my_info().get("carId")) != mine_before)
	_ok(str(app.my_info().carId) != mine_before and app.top_modal() == null, "another car chosen: the room has it, the window closed")

	# the chat
	_say(leo, {"t": "chat", "text": "Ready when you are"})
	await _wait()
	_ok(page._unread == 1 and page._chat.size() == 1, "a line comes: the chat's button waits with a dot")
	page._open_chat()
	await _wait()
	m = app.top_modal()
	_ok(page._unread == 0 and _says("Ready when you are", m), "opened, the line is there")
	var line := m.find_children("*", "LineEdit", true, false)[0] as LineEdit
	line.text = "gg"
	_press(I18n.t("Send"), m)
	await _until(func() -> bool: return page._chat.size() == 2)
	_ok(page._chat.size() == 2 and _says("gg", m) and line.text == "", "yours goes to the room and comes back to everyone")
	m.get_meta("close").call()
	await _wait()

	# a guest's view of the settings: no arrows; host's Start waits for everyone
	_ok(_button(I18n.t("Start race")) != null and _button(I18n.t("Start race")).disabled == false, "everyone is ready: Start race can be pressed")
	var sem := _fake("Sem van Doorn")
	await _until(func() -> bool: return page._rows.size() == 3)
	await _wait()
	_ok(_button(I18n.t("Start race")).disabled and _says(I18n.t("Waiting for everyone to be ready")), "a driver not ready yet: Start waits, and says why")
	_say(sem, {"t": "selectCar", "carId": CarsDb.selectable()[7].id})
	_say(sem, {"t": "ready", "ready": true})
	LocalRoom.room.on_close(sem)
	await _wait(0.3)
	_ok(_says(I18n.t("Offline")), "a driver gone shows as offline")

	# start: the briefing, the tyres, Ready to go, the loading
	await _until(func() -> bool: return not _button(I18n.t("Start race")).disabled)
	_press(I18n.t("Start race"))
	await _until(func() -> bool: return _page() is MobileBriefing.Page)
	var brief := _page()
	_ok(brief is MobileBriefing.Page and app.screen == "briefing", "Start race: the phone's briefing")
	var other_tyre := "soft" if str(Settings.data.carSetup.tyre) != "soft" else "hard"
	_press(I18n.t(Tyres.COMPOUNDS[other_tyre].name))
	await _until(func() -> bool: return app.my_info().get("tyre") == other_tyre)
	_ok(str(Settings.data.carSetup.tyre) == other_tyre and app.my_info().get("tyre") == other_tyre and _page() == brief, "a tyre chosen: kept, and the room knows it; the page stays")
	_press(I18n.t("Ready to go"))
	await _until(func() -> bool: return app.my_info().get("briefed", false))
	_ok(app.my_info().get("briefed", false), "Ready to go: briefed")
	_say(leo, {"t": "briefed"})
	await _until(func() -> bool: return app.screen == "loading" or app.screen == "race", 30.0)
	_ok(app.screen == "loading" or app.screen == "race", "everyone ready: on to the loading (%s)" % app.screen)

	# leaving from the room: the online page
	app.teardown_connection()
	app.show_menu()
	await _wait()
	_fakes.clear()
	LocalRoom.create(CODE)
	_fake("Leo Brandt")
	await app.join(CODE, "Alex Moreno")
	await _until(func() -> bool: return _page() is MobileLobby.Page)
	_ok(not app.my_info().get("host", true), "a guest in someone's room")
	_press(I18n.t("See all"))
	await _wait()
	_ok(_page().find_children("*", "Button", true, false).filter(func(b: Node) -> bool: return (b as Button).tooltip_text == I18n.t("Race length") and b.is_visible_in_tree()).is_empty() and _says(I18n.t("Only the host can change this")),
		"a guest sees the settings, without arrows")
	_ok(app.go_back(), "back: to the room")
	var out := "m_online" if MobileModes.locked("online") == "" else "m_modes"
	_ok(app.go_back() and app.screen == out and app.conn == null, "back again: out of the room, on the online page (the modes while it is shut: %s)" % app.screen)

	# watching
	LocalRoom.create(CODE)
	_fakes.clear()
	_fake("Leo Brandt")
	await app.join(CODE, "Alex Moreno", true)
	await _until(func() -> bool: return _page() is MobileLobby.Page)
	_ok(_lobby() != null and _lobby().watch and app.screen == "watch" and _button(I18n.t("Leave")) != null, "watching: the room's page, with Leave")
	_press(I18n.t("Leave"))
	await _wait()
	_ok(app.conn == null and app.screen == out, "Leave: out")

	# a computer's layout keeps the PC's lobby
	Settings.data.display.menuLayout = "pc"
	LocalRoom.create(CODE)
	_fakes.clear()
	_fake("Leo Brandt")
	await app.join(CODE, "Alex Moreno")
	await _until(func() -> bool: return app.screen == "lobby")
	await _wait()
	_ok(not (_page() is MobileLobby.Page) and app.ui.get_child_count() > 0, "a computer's layout: the PC's lobby")
	app.leave()
	await _wait()

	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
