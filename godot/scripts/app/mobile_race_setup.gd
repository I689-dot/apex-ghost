class_name MobileRaceSetup
extends RefCounted
## A phone's race setup for a race alone with the AI (the user, 2026-12-05: one screen, not the PC lobby's six tabs;
## 2026-12-20: the approved prototype's quick race): the circuit's photo behind, its shape and facts at the left over
## your car and its tyres, the choices at the right (time, weather, laps, rivals, the AI's level, qualifying), the
## circuits along the bottom, RACE. A career or featured race keeps its own laps, field and AI: its rules in place of
## the choices, only the car and the tyres to choose; a championship round and a time trial are set by theirs.
## Sends the room the same messages as the lobby (RoomCore): setConditions, setRaceLaps, setSession, addBot,
## removeBot, setTyre, selectCar, ready, start; the briefing is skipped (App: the tyres were chosen here).

const LAPS_MAX := 20
const RIVALS_MAX := 11
## [name, Settings ai.difficulty]
const LEVELS := [["Easy", 0.86], ["Medium", 0.92], ["Hard", 0.97], ["Pro", 1.02]]
## [name, the room's weather, icon]
const WEATHERS := [["Clear", "clear", "sun"], ["Cloudy", "cloudy", "cloud"], ["Rain", "light_rain", "cloud-rain"], ["Random", "random", "arrows-clockwise"]]
## [name, the room's time, icon]
const TIMES := [["Morning", "morning", "road-horizon"], ["Midday", "midday", "sun"], ["Evening", "evening", "circle-half"], ["Night", "night", "moon"]]
const QUALI_MIN := [2, 5, 10]
const TYRES := [["Soft", "soft"], ["Medium", "medium"], ["Hard", "hard"], ["Wet", "wet"]]
const PHOTO_SHADES := [[[[0.0, 0.84], [0.48, 0.45], [0.75, 0.12]], "right"], [[[0.0, 0.8], [0.4, 0.0], [0.8, 0.0], [1.0, 0.5]], "up"]]

## Shown for a race alone with the AI on a phone (App.render_lobby).
static func wanted(app: App) -> bool:
	return app.mobile_layout() and str(app.room.get("code", "")) == LocalRoom.LOCAL_CODE

static func build(app: App) -> Control:
	MobileKit.measure(app)
	return Page.new(app)

## The page already up takes the room's news (only what changed is drawn again); false when there is none to take it.
static func refreshed(app: App) -> bool:
	for c in app.ui.get_children():
		if c is Page and not c.is_queued_for_deletion() and (c as Page).conn == app.conn and (c as Page).kind == kind_of(app):
			(c as Page).refresh()
			return true
	return false

## What race this is: "quick", "trial" (the time trial), "champ" (a championship round) or the event's cup and race.
static func kind_of(app: App) -> String:
	var ev: Dictionary = Progression.data().event
	if not ev.is_empty():
		return "%s:%d" % [ev.cup, int(ev.get("race", 0))]
	if app.champ_round != "":
		return "champ"
	return "quick" if int(app.room.get("raceLaps", 1)) > 0 else "trial"

class Page:
	extends Control
	var conn: Connection
	var kind := ""
	var _app: App
	## each part of the page: its holder, and what it was last drawn from
	var _holders := {}
	var _drawn := {}
	var _cards := {}
	var _lit := ""
	var _strip: ScrollContainer = null

	func _init(app: App) -> void:
		_app = app
		conn = app.conn
		kind = MobileRaceSetup.kind_of(app)
		UIKit.full(self)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ready() -> void:
		MobileKit.top_bar(_app, self, MobileRaceSetup._title(kind), func() -> void: MobileRaceSetup._leave(_app))
		for k: String in ["info", "mine", "rules", "foot"]:
			var h := MarginContainer.new()
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_holders[k] = h
		MobileKit.pin(self, MobileKit.enter(_holders.info, "l"), "tl", MobileKit.PAD, 6.8)
		MobileKit.pin(self, MobileKit.enter(_holders.rules, "r"), "tr", MobileKit.PAD, MobileKit.TOP)
		MobileKit.pin(self, MobileKit.enter(_holders.mine, "l", 0.05), "bl", MobileKit.PAD, 11.4 if kind == "quick" else 1.6)
		MobileKit.pin(self, MobileKit.enter(_holders.foot, "b", 0.05), "br", MobileKit.PAD + 0.6, 1.6)
		if kind == "quick":
			_build_strip()
		refresh()


	## Draws a part again when what it shows has changed.
	func _part(k: String, from: Array, make: Callable, side: String = "") -> void:
		var key := str(from)
		if _drawn.get(k, "") == key:
			return
		var first := not _drawn.has(k)
		_drawn[k] = key
		var h: MarginContainer = _holders[k]
		for old in h.get_children():
			old.queue_free()
		var c: Control = make.call()
		h.add_child(c if first or side == "" else MobileKit.enter(c, side))

	func refresh() -> void:
		var room := _app.room
		if room.is_empty():
			return
		var c: Dictionary = room.conditions
		var track := str(c.trackId)
		var ev: Dictionary = Progression.data().event
		var bots := MobileRaceSetup._bots(room).size()
		_app.bg.visible = true
		MobileStage.show_photo(_app, MobileKit.circuit(track), MobileRaceSetup.PHOTO_SHADES, Vector2(0.5, 0.6))
		_part("info", [track, room.raceLaps], func() -> Control: return MobileRaceSetup._info(_app, track, int(room.raceLaps)), "l" if _lit != track else "")
		var car := CarStudio.my_car()
		_part("mine", [car.get("id", ""), Settings.data.carSetup.tyre, MobileKit.rating(str(car.get("id", "")))], func() -> Control: return MobileRaceSetup._mine(_app, car))
		_part("rules", [c.weather, c.time, room.raceLaps, room.sessionMinutes, bots, Settings.data.ai.difficulty], func() -> Control:
			return MobileRaceSetup._choices(_app, room) if kind == "quick" else MobileRaceSetup._fixed_rules(_app, room, ev))
		_part("foot", [car.is_empty(), room.phase, track], func() -> Control: return MobileRaceSetup._go(_app, track, car.is_empty() or room.phase != "lobby"))
		_light(track)

	## The circuits along the bottom: a photo, its shape, its name; the one chosen has a yellow edge.
	func _build_strip() -> void:
		var cards: Array = []
		for t: Dictionary in _app.track_index:
			var id: String = t.id
			# (the room has every track file open: its line costs no second read)
			if LocalRoom.room != null:
				TrackOutline.learn(id, (LocalRoom.room.env.tracks as Dictionary).get(id, {}))
			var line := MobileCircuit.new(id, 4.2)
			line.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			var top: Array = [MobileKit.gap(), line]
			if not Packs.ready_for(id):
				top.push_front(MobileKit.tag(I18n.t("Download"), Color(0, 0, 0, 0.7)))
				(top[0] as Control).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			var col := MobileKit.col([MobileKit.row(top, 0.2), MobileKit.gap(), MobileKit.trim(MobileKit.text(MobileModes.short_name(_app, id), 1.25, Color.WHITE, 800))], 0.0)
			var b := MobileKit.card(col, func() -> void: _app.send({"t": "setConditions", "trackId": id}), {"photo": "t_" + MobileKit.circuit(id).trim_prefix("c_"), "w": 12.8, "h": 8.2, "radius": 1.0, "pad": Vector2(0.9, 0.6),
				"shade": [[0.0, 0.92], [0.7, 0.28], [1.0, 0.35]], "edge": MobileKit.GO})
			_cards[id] = b
			b.tooltip_text = I18n.t(str(t.name))
			cards.append(b)
		_strip = MobileKit.strip(cards, 0.8)
		MobileKit.inset(self, MobileKit.enter(_strip, "b", 0.03), 0.0, 0.0, MobileKit.PAD + 20.4, 1.6)
		_strip.anchor_top = 1.0
		_strip.offset_top = -MobileKit.r(9.8)
		# (it runs to the screen's left edge, its first card at the page's margin)
		(_strip.get_child(0) as Control).add_child(MobileKit.sized(Control.new(), MobileKit.PAD - 0.8))
		(_strip.get_child(0) as Control).move_child((_strip.get_child(0) as Control).get_child(-1), 0)
		for b: MobileKit.Tap in _cards.values():
			_edge(b).modulate.a = 0.0

	func _edge(b: MobileKit.Tap) -> Control:
		return b.body.get_child(0).get_child(1)

	func _light(track: String) -> void:
		if _lit == track:
			return
		if _cards.has(_lit):
			create_tween().tween_property(_edge(_cards[_lit]), "modulate:a", 0.0, 0.15)
		if _cards.has(track):
			create_tween().tween_property(_edge(_cards[track]), "modulate:a", 1.0, 0.15)
			_show_card(_cards[track])
		_lit = track

	## The chosen circuit glides to the middle of the strip when an edge cuts it, once the strip is laid out. (The room
	## starts on the default circuit and gets the one asked for a message later: the strip stayed on the first.)
	func _show_card(card: Control) -> void:
		await get_tree().process_frame
		if not is_instance_valid(card) or not is_instance_valid(_strip):
			return
		var left := card.position.x - _strip.scroll_horizontal
		if left < 0.0 or left + card.size.x > _strip.size.x:
			MobileKit.wake()
			create_tween().tween_property(_strip, "scroll_horizontal", roundi(card.position.x + card.size.x * 0.5 - _strip.size.x * 0.5), 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

# ----------------------------------------------------------------- parts ---

static func _title(kind: String) -> String:
	match kind:
		"quick":
			return I18n.t("Quick race")
		"trial":
			return I18n.t("Time trial")
		"champ":
			return I18n.t("Championship")
	var c := Progression.cup(kind.get_slice(":", 0))
	return I18n.t("Featured event") if c.is_empty() else I18n.t(str(c[2])) + " · " + I18n.t("Race {n}", {"n": int(kind.get_slice(":", 1)) + 1})

## The circuit: its shape, where it is, its name, the lap, the corners, the race's distance.
static func _info(app: App, track: String, laps: int) -> Control:
	var t := app.track_entry(track)
	var km := float(t.get("length", 0.0)) / 1000.0
	var facts := MobileKit.hbox(2.0)
	var list: Array = [["%.2f km" % km, I18n.t("Lap")]]
	if t.get("turns") != null:
		list.append([str(int(t.turns)), I18n.t("Corners")])
	if laps > 0:
		list.append(["%.1f km" % (km * laps), I18n.t("Race")])
	for f: Array in list:
		facts.add_child(MobileKit.col([MobileKit.text(f[0], 1.8, Color.WHITE, 800), MobileKit.text(f[1], 1.2, MobileKit.SOFT)], -0.3))
	var place := MobileKit.row([], 0.7)
	var fl := MobileCircuit.flag_of(app, track, 1.5)
	if fl.texture != null:
		place.add_child(fl)
	place.add_child(MobileKit.text(MobileCircuit.place_of(app, track), 1.4, Color.WHITE, 700))
	# (a long name is made to fit before the panel at the right, 32.8 rem wide)
	var name := MobileModes.short_name(app, track)
	var words := MobileKit.col([place, MobileKit.title(name, MobileKit.fit(name, 4.2, MobileKit.screen.x - 2.0 * MobileKit.PAD - 14.0 - 34.2)), facts], 0.2)
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return MobileKit.row([MobileCircuit.new(track, 12.4, MobileKit.GO, 0.034), words], 1.6)

## Your car (a tap changes it) and the tyres it starts on.
static func _mine(app: App, car: Dictionary) -> Control:
	# (a squarer screen: the two end before the choices' panel)
	var wide := MobileKit.screen.x > 80.0
	var id := str(car.get("id", ""))
	var name := MobileKit.trim(MobileKit.text(str(car.get("name", I18n.t("Pick a car"))).trim_prefix(str(car.get("manufacturer", ""))).strip_edges(), 1.4, Color.WHITE, 800))
	var words := MobileKit.col([name], 0.1)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if id != "":
		words.add_child(MobileKit.text(I18n.t("{n} PR", {"n": MobileKit.rating(id)}) + " · " + I18n.t(Garage.RARITY_NAME[Garage.rarity(id)]), 1.2, MobileKit.SOFT))
	var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.9, Vector2(1.1, 0.0)), MobileKit.row([MobileKit.icon("car-profile", 2.2), words, MobileKit.icon("caret-right", 1.4, MobileKit.SOFT)], 0.8), MobileKit.v(17.0 if wide else 14.2, 5.6))
	b.tooltip_text = I18n.t("Change the car")
	b.pressed.connect(func() -> void: _car_picker(app))
	var on := str(Settings.data.carSetup.tyre)
	var items := TYRES.map(func(o: Array) -> Array: return [o[1], I18n.t(o[0])])
	var tabs := MobileKit.tabs(items, on, func(k: String) -> void:
		Settings.data.carSetup.tyre = k
		Settings.save()
		app.send({"t": "setTyre", "tyre": k})
		app.render_lobby(), 1.25 if wide else 1.15)
	var tyres := MobileKit.col([MobileKit.text(I18n.t("Tyres"), 1.2, Color.WHITE, 700), tabs], 0.1)
	b.size_flags_vertical = Control.SIZE_SHRINK_END
	return MobileKit.row([b, tyres], 0.8)

## A quick race's choices, two to a row.
static func _choices(app: App, room: Dictionary) -> Control:
	var c: Dictionary = room.conditions
	var bots := _bots(room).size()
	var lv := 0
	for k in LEVELS.size():
		if absf(float(Settings.data.ai.difficulty) - float(LEVELS[k][1])) < absf(float(Settings.data.ai.difficulty) - float(LEVELS[lv][1])):
			lv = k
	var laps := int(room.raceLaps)
	var quali := int(room.sessionMinutes)
	var qi := 0
	for k in QUALI_MIN.size():
		if QUALI_MIN[k] <= quali:
			qi = k
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", roundi(MobileKit.r(1.3)))
	grid.add_theme_constant_override("v_separation", roundi(MobileKit.r(0.6)))
	grid.add_child(_icons(I18n.t("Time of day"), TIMES, str(c.time), func(k: String) -> void: app.send({"t": "setConditions", "time": k})))
	grid.add_child(_icons(I18n.t("Weather"), WEATHERS, str(c.weather), func(k: String) -> void: app.send({"t": "setConditions", "weather": k})))
	grid.add_child(_step(I18n.t("Laps"), str(laps), laps > 1, laps < LAPS_MAX, func(d: int) -> void: app.send({"t": "setRaceLaps", "laps": clampi(laps + d, 1, LAPS_MAX)})))
	grid.add_child(_step(I18n.t("Rivals"), str(bots), bots > 0, bots < RIVALS_MAX, func(d: int) -> void: _set_opponents(app, room, bots + d)))
	grid.add_child(_step(I18n.t("AI level"), I18n.t(LEVELS[lv][0]), lv > 0, lv < LEVELS.size() - 1, func(d: int) -> void:
		Settings.data.ai.difficulty = float(LEVELS[lv + d][1])
		Settings.save()
		app.render_lobby()))
	grid.add_child(_step(I18n.t("Qualifying"), I18n.t("{m} min", {"m": quali}), qi > 0, qi < QUALI_MIN.size() - 1, func(d: int) -> void: app.send({"t": "setSession", "minutes": QUALI_MIN[qi + d]})))
	return MobileKit.panel(grid, Vector2(1.3, 0.9))

## How wide a choice is, half the panel: less on a squarer screen, where your car and its tyres end beside it.
static func _half() -> float:
	return 14.45 if MobileKit.screen.x > 80.0 else 13.3

static func _head(label: String, value: String) -> Control:
	return MobileKit.row([MobileKit.text(label, 1.25, MobileKit.SOFT, 700), MobileKit.gap(), MobileKit.text(value, 1.25, Color.WHITE, 800)], 0.4)

## A choice as four icons, the chosen one white, its name over them.
static func _icons(label: String, items: Array, on: String, pick: Callable) -> Control:
	var row := MobileKit.hbox(0.35)
	var name := I18n.t("Random")
	for it: Array in items:
		var lit: bool = it[1] == on
		if lit:
			name = I18n.t(it[0])
		var i := MobileKit.icon(it[2], 1.9, MobileKit.INK if lit else Color.WHITE)
		i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var b := MobileKit.Tap.new(MobileKit.box(Color.WHITE if lit else Color(1, 1, 1, 0.1), 0.6), i, MobileKit.v((_half() - 1.05) / 4.0, 4.0))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = I18n.t(it[0])
		var key: String = it[1]
		b.pressed.connect(func() -> void: pick.call(key))
		row.add_child(b)
	return MobileKit.col([_head(label, name), row], 0.3)

## A choice as a value between two arrows.
static func _step(label: String, value: String, less: bool, more: bool, move: Callable) -> Control:
	var v := MobileKit.text(value, 1.6, Color.WHITE, 800)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := MobileKit.hbox(0.0)
	var arrow := func(kind: String, d: int, can: bool) -> Control:
		var i := MobileKit.icon(kind, 1.7, Color.WHITE if can else Color(1, 1, 1, 0.25))
		i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var b := MobileKit.Tap.new(MobileKit.box(Color(1, 1, 1, 0), 0.6), i, MobileKit.v(4.0, 4.0))
		b.disabled = not can
		b.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
		b.tooltip_text = label
		b.pressed.connect(func() -> void: move.call(d))
		return b
	row.add_child(arrow.call("caret-left", -1, less))
	row.add_child(v)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow.call("caret-right", 1, more))
	var box := MobileKit.panel(row, Vector2.ZERO, Color(1, 1, 1, 0.1), 0.6)
	var c := MobileKit.col([MobileKit.text(label, 1.25, MobileKit.SOFT, 700), box], 0.3)
	c.custom_minimum_size.x = MobileKit.r(_half())
	return c

## A race whose rules are set: the cup's, the week's event's, the championship's or the time trial's.
static func _fixed_rules(app: App, room: Dictionary, ev: Dictionary) -> Control:
	var col := MobileKit.vbox(0.55)
	col.custom_minimum_size.x = MobileKit.r(26.0)
	var cup := str(ev.get("cup", ""))
	var rival := Progression.current_boss()
	var lines: Array = []
	if int(room.raceLaps) > 0:
		lines.append([I18n.t("Laps"), str(int(room.raceLaps))])
		lines.append([I18n.t("Rivals"), str(_bots(room).size())])
		lines.append([I18n.t("AI level"), "%d%%" % roundi(float(Settings.data.ai.difficulty) * 100.0)])
		lines.append([I18n.t("Qualifying"), I18n.t("{m} min", {"m": int(room.sessionMinutes)})])
	else:
		lines.append([I18n.t("On track"), I18n.t("{m} min", {"m": int(room.sessionMinutes)})])
		lines.append([I18n.t("Scored by"), I18n.t("Clean laps in a row")])
	# two to a row
	var facts := GridContainer.new()
	facts.columns = 2 if lines.size() > 2 else 1
	facts.add_theme_constant_override("h_separation", roundi(MobileKit.r(2.0)))
	facts.add_theme_constant_override("v_separation", roundi(MobileKit.r(0.3)))
	for l: Array in lines:
		var line := MobileKit.row([MobileKit.text(l[0], 1.35, MobileKit.SOFT), MobileKit.gap(), MobileKit.text(l[1], 1.45, Color.WHITE, 800)], 0.6)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		facts.add_child(line)
	col.add_child(facts)
	if cup != "":
		for k in Progression.STAR_TEXT.size():
			col.add_child(MobileKit.row([MobileKit.stars(k + 1, 1.5), MobileKit.gap(), MobileKit.text(I18n.t(Progression.STAR_TEXT[k]), 1.35)], 0.6))
	var note := I18n.t("The cup sets the race: choose your tyres.")
	if rival != "":
		note = I18n.t("Finish ahead of {n} to open the next cup at once.", {"n": rival})
	elif cup == "weekly":
		note = I18n.t("Each star pays double credits this week.")
	elif cup == "":
		note = I18n.t("Choose your car and its tyres.")
	col.add_child(MobileKit.wrap(MobileKit.text(note, 1.3, MobileKit.GO if rival != "" else MobileKit.SOFT, 600)))
	return MobileKit.panel(col, Vector2(1.6, 1.3))

static func _go(app: App, track: String, off: bool) -> Control:
	var go := MobileKit.go_button(I18n.t("Race"), func() -> void:
		if not Packs.ready_for(track):
			MobileModes.offer_download(app, track, func() -> void: app.render_lobby())
			return
		if not app.my_info().get("ready", false):
			app.send({"t": "ready", "ready": true})
		app.send({"t": "start"}), 18.0)
	go.disabled = off
	return go

# --------------------------------------------------------------- actions ---

static func _bots(room: Dictionary) -> Array:
	return (room.players as Array).filter(func(p: Dictionary) -> bool: return bool(p.get("bot", false)))

static func _set_opponents(app: App, room: Dictionary, n: int) -> void:
	var bots := _bots(room)
	if n > bots.size():
		for i in mini(n, Const.MAX_PLAYERS - 1) - bots.size():
			app.send({"t": "addBot"})
	else:
		for i in range(bots.size() - 1, n - 1, -1):
			app.send({"t": "removeBot", "id": bots[i].id})

## Your cars that the event takes (a cup's classes), one tap each.
static func _car_picker(app: App) -> void:
	var cup := str(Progression.data().event.get("cup", ""))
	var cars := CarsDb.selectable().filter(func(car: Dictionary) -> bool:
		return Garage.usable(car.id) and (cup == "" or cup == "weekly" or Progression.car_fits(cup, car.id)))
	var m := MobileKit.modal(app, I18n.t("Your cars"), Callable(), 64.0)
	var strip := MobileModes.car_strip(cars, func(cid: String) -> void:
		m.root.queue_free()
		Garage.drive(cid)
		app.send({"t": "selectCar", "carId": cid})
		app.render_lobby(), str(CarStudio.my_car().get("id", "")))
	(m.body as VBoxContainer).add_child(strip)
	UIW.focus_first.call_deferred(strip)

## Back: the event dropped (a cup race not raced), the room left, the page it was started from.
static func _leave(app: App) -> void:
	var kind := kind_of(app)
	MobileModes.drop_event()
	if app.conn != null:
		app.conn.leave()
	app.teardown_connection()
	Account.set_presence({"state": "menu", "room": null, "trackId": null, "session": null})
	match kind:
		"quick":
			MobileModes.show(app)
		"trial", "weekly:0":
			MobileModes.show(app, "events")
		"champ":
			MobileChampionship.show(app)
		_:
			MobileModes.show_cup(app, kind.get_slice(":", 0))
