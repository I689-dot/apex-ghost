class_name MobileRaceSetup
extends RefCounted
## A phone's race setup for a race alone with the AI (the user, 2026-12-05: "the way of showing the settings for the
## race when clicking start race is not that intuitive in phone ... so much information that you have to scroll"). The
## PC lobby has six tabs, sub-tabs and long lists; mobile racers show one screen: the event on one side, a few
## one-tap choices on the other, one big START (Asphalt's and GRID's event card, Real Racing's race settings). Every
## choice is a row of chips, all on one screen without scrolling; the rest (rules, setups, practice) stays the PC's.
## A career or featured race keeps its own laps, field and AI: its rules shown, only the tyres to choose.
## Sends the room the same messages as the lobby (RoomCore): setConditions, setRaceLaps, setSession, addBot,
## removeBot, setTyre, selectCar, ready, start; the briefing is skipped (App: the tyres were chosen here).

const LAPS := [1, 3, 5, 10]
const OPPONENTS := [0, 5, 9, 11]
## [name, Settings ai.difficulty]
const LEVELS := [["Easy", 0.86], ["Medium", 0.92], ["Hard", 0.97], ["Pro", 1.02]]
## [name, the room's weather]
const WEATHERS := [["Clear", "clear"], ["Cloudy", "cloudy"], ["Rain", "light_rain"], ["Random", "random"]]
## [name, the room's time]
const TIMES := [["Morning", "morning"], ["Midday", "midday"], ["Evening", "evening"], ["Night", "night"]]
const QUALI_MIN := [2, 5, 10]
const TYRES := [["Soft", "soft"], ["Medium", "medium"], ["Hard", "hard"], ["Wet", "wet"]]
## A row's height and the gap between rows (units): the seven rows and the bar fit a phone's height at its menu scale
## (54 and 10 ran past the Pixel 10a's screen, the laps cut off, 2026-12-06).
const ROW_H := 42
const ROW_GAP := 5

## Shown for a race alone with the AI on a phone (App.render_lobby).
static func wanted(app: App) -> bool:
	return app.mobile_layout() and str(app.room.get("code", "")) == LocalRoom.LOCAL_CODE

static func build(app: App) -> Control:
	var room: Dictionary = app.room
	var mine := app.my_info()
	var holder := Control.new()
	UIKit.full(holder)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.01, 0.03, 0.66)
	UIKit.full(shade)
	holder.add_child(shade)
	var track_id := str(room.conditions.trackId)
	var t: Dictionary = app.track_entry(track_id)
	var ev: Dictionary = Progression.data().event
	var fixed := not ev.is_empty()
	var top := UIW.top_bar({"title": I18n.t(str(t.get("name", track_id))), "back": func() -> void: _leave(app)})
	var row := UIW.hbox(18)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(_left(app, room, mine, t, track_id))
	var right := UIW.vbox(ROW_GAP)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	if fixed:
		right.add_child(_fixed_rules(room, ev))
	else:
		_rows(app, room, right)
	right.add_child(_chip_row(I18n.t("Tyres"), TYRES.map(func(o: Array) -> String: return I18n.t(o[0])),
		TYRES.map(func(o: Array) -> String: return o[1]).find(str(Settings.data.carSetup.tyre)), func(i: int) -> void:
			Settings.data.carSetup.tyre = TYRES[i][1]
			Settings.save()
			app.send({"t": "setTyre", "tyre": TYRES[i][1]})
			app.render_lobby()))
	row.add_child(right)
	var scr := UIW.screen(top, UIW.margins(row, 22, 8, 22, 10))
	UIKit.full(scr)
	holder.add_child(scr)
	return holder

## The rows a quick race can change.
static func _rows(app: App, room: Dictionary, col: VBoxContainer) -> void:
	var c: Dictionary = room.conditions
	col.add_child(_chip_row(I18n.t("Laps"), LAPS.map(func(n: int) -> String: return str(n)), LAPS.find(int(room.raceLaps)),
		func(i: int) -> void: app.send({"t": "setRaceLaps", "laps": LAPS[i]})))
	col.add_child(_chip_row(I18n.t("Opponents"), OPPONENTS.map(func(n: int) -> String: return str(n)), OPPONENTS.find(_bots(room).size()),
		func(i: int) -> void: _set_opponents(app, room, OPPONENTS[i])))
	var lv := 0
	for k in LEVELS.size():
		if absf(float(Settings.data.ai.difficulty) - float(LEVELS[k][1])) < absf(float(Settings.data.ai.difficulty) - float(LEVELS[lv][1])):
			lv = k
	col.add_child(_chip_row(I18n.t("AI level"), LEVELS.map(func(o: Array) -> String: return I18n.t(o[0])), lv, func(i: int) -> void:
		Settings.data.ai.difficulty = float(LEVELS[i][1])
		Settings.save()
		app.render_lobby()))
	col.add_child(_chip_row(I18n.t("Weather"), WEATHERS.map(func(o: Array) -> String: return I18n.t(o[0])),
		WEATHERS.map(func(o: Array) -> String: return o[1]).find(str(c.weather)), func(i: int) -> void:
			app.send({"t": "setConditions", "weather": WEATHERS[i][1]})))
	col.add_child(_chip_row(I18n.t("Time of day"), TIMES.map(func(o: Array) -> String: return I18n.t(o[0])),
		TIMES.map(func(o: Array) -> String: return o[1]).find(str(c.time)), func(i: int) -> void:
			app.send({"t": "setConditions", "time": TIMES[i][1]})))
	col.add_child(_chip_row(I18n.t("Qualifying"), QUALI_MIN.map(func(m: int) -> String: return I18n.t("{m} min", {"m": m})),
		QUALI_MIN.find(int(room.sessionMinutes)), func(i: int) -> void: app.send({"t": "setSession", "minutes": QUALI_MIN[i]})))

## A career or featured race: its rules, as set by the event.
static func _fixed_rules(room: Dictionary, ev: Dictionary) -> Control:
	var col := UIW.vbox(6)
	var c := Progression.cup(str(ev.get("cup", "")))
	var what := I18n.t("Featured event") if str(ev.get("cup", "")) == "weekly" or c.is_empty() else I18n.t(str(c[2]))
	col.add_child(UIKit.label(what.to_upper(), 22, MobileUI.GOLD, true, 800))
	for l: String in [I18n.t("{n} laps", {"n": int(room.raceLaps)}), I18n.t("{n} opponents", {"n": _bots(room).size()}),
			I18n.t("Qualifying: {m} min", {"m": int(room.sessionMinutes)}), I18n.t("The cup sets the race: choose your tyres.")]:
		col.add_child(UIKit.label(l, 18, UIKit.TEXT, true, 600))
	return UIW.tile(col, Vector2(16, 12))

## The circuit's picture and length, your car (tap to change), START.
static func _left(app: App, room: Dictionary, mine: Dictionary, t: Dictionary, track_id: String) -> Control:
	var col := UIW.vbox(8)
	col.custom_minimum_size = Vector2(330, 0)
	var card := MobileUI.card("", MobileUI.photo(str(t.get("map", "")), "aerial"), 0.95)
	card.custom_minimum_size = Vector2(330, 112)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var info := UIW.vbox(2)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_vertical = Control.SIZE_SHRINK_END
	info.add_child(UIKit.label("%.1f km" % (float(t.get("length", 0.0)) / 1000.0), 16, UIKit.TEXT, true, 700))
	MobileUI.card_body(card).add_child(info)
	col.add_child(card)
	var car := CarStudio.my_car()
	var cb := Button.new()
	cb.focus_mode = Control.FOCUS_ALL
	cb.custom_minimum_size = Vector2(330, 58)
	cb.add_theme_stylebox_override("normal", UIKit.box(MobileUI.GLASS, Color(1, 1, 1, 0.14), 1, 6, Vector2(12, 8)))
	cb.add_theme_stylebox_override("hover", UIKit.box(MobileUI.GLASS, Color(1, 1, 1, 0.3), 1, 6, Vector2(12, 8)))
	cb.add_theme_stylebox_override("pressed", UIKit.box(MobileUI.GLASS, Color(1, 1, 1, 0.4), 1, 6, Vector2(12, 8)))
	var cr := UIW.hbox(10)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	var cn := UIW.vbox(2)
	cn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cn.add_child(UIKit.label(str(car.get("name", I18n.t("Pick a car"))).to_upper(), 19, UIKit.TEXT, true, 800))
	if not car.is_empty():
		cn.add_child(UIKit.label(I18n.t("{n} PR · tap to change", {"n": int(Garage.stats(car).pr) + Garage.upgrade_pr(str(car.id))}), 14, UIKit.SOFT, true, 600))
	cr.add_child(cn)
	if not car.is_empty():
		cr.add_child(MobileUI.rarity_tag(str(car.id)))
	cb.add_child(cr)
	cb.pressed.connect(func() -> void: _car_picker(app))
	col.add_child(cb)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var go := MobileUI.main_button(I18n.t("Start race"), func() -> void:
		if not Packs.ready_for(track_id):
			MobileModes.offer_download(app, track_id, func() -> void: app.render_lobby())
			return
		if not mine.get("ready", false):
			app.send({"t": "ready", "ready": true})
		app.send({"t": "start"}))
	go.custom_minimum_size = Vector2(330, 58)
	go.disabled = car.is_empty() or room.phase != "lobby"
	col.add_child(go)
	go.grab_focus.call_deferred()
	return col

## A row: its label, then one chip per choice, the chosen one lit (-1: none).
static func _chip_row(label: String, names: Array, on: int, pick: Callable) -> Control:
	var r := UIW.hbox(8)
	var l := UIKit.label(label.to_upper(), 15, UIKit.SOFT, true, 700)
	l.custom_minimum_size = Vector2(150, 0)
	r.add_child(l)
	for i in names.size():
		# a pill: dark glass, gold and dark text when chosen (an underlined tab read weakly as something to tap)
		var b := Button.new()
		b.text = str(names[i]).to_upper()
		b.focus_mode = Control.FOCUS_ALL
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, ROW_H)
		var lit := i == on
		var fill := MobileUI.MAIN if lit else Color(1, 1, 1, 0.07)
		for st: String in ["normal", "hover", "pressed", "focus"]:
			var c := fill
			if st == "hover" or st == "focus":
				c = fill.lightened(0.12) if lit else Color(1, 1, 1, 0.14)
			elif st == "pressed":
				c = fill.darkened(0.12) if lit else Color(1, 1, 1, 0.2)
			b.add_theme_stylebox_override(st, UIKit.box(c, Color(1, 1, 1, 0.0 if lit else 0.12), 1, 8, Vector2(10, 4)))
		b.add_theme_font_override("font", UIKit.font(true, 700))
		b.add_theme_font_size_override("font_size", 18)
		for k2: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(k2, UIKit.INK if lit else UIKit.TEXT)
		var k := i
		b.pressed.connect(func() -> void: pick.call(k))
		r.add_child(b)
	return r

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
	var m := UIW.modal(app.overlay_layer, 620)
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Your cars"), func() -> void: m.root.queue_free())
	var cup := str(Progression.data().event.get("cup", ""))
	var list := UIW.vbox(6)
	for car: Dictionary in CarsDb.selectable():
		var cid: String = car.id
		if not Garage.owns(cid) or (cup != "" and cup != "weekly" and not Progression.car_fits(cup, cid)):
			continue
		var r := UIW.hbox(10)
		var pick := MobileUI.main_button(str(car.name).to_upper(), func() -> void:
			m.root.queue_free()
			Settings.data.lastCar = cid
			Settings.save()
			app.send({"t": "selectCar", "carId": cid})
			app.render_lobby())
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(pick)
		r.add_child(MobileUI.rarity_tag(cid))
		list.add_child(r)
	b.add_child(UIW.scroll(list))

## Back: the event dropped (a cup race not raced), the room left, the game modes.
static func _leave(app: App) -> void:
	if not Progression.data().event.is_empty():
		Progression.clear_event()
	app.leave()
	MobileModes.show(app)
