class_name MobileBriefing
extends RefCounted
## A phone's briefing before a session of a room with other people (the user, 2026-12-22: the PC's BriefingScreen in
## the approved look): the conditions are final; the circuit and the forecast, then your car's setup for them (the
## engineer's call, the tyres, the rear wing, the brake balance, the fuel when the room burns it) and the drivers who
## are ready, the time left and Ready to go. The room goes on to the loading screen once everyone is (or the time runs
## out: RoomCore). Sends what the PC's briefing sends (setTyre, briefed); the setup is saved as there (Settings
## carSetup). The deeper setup and the saved setups stay the computer's (BriefingScreen's Advanced and Saved pages).

const SIDE_W := MobileLobby.SIDE_W
## The fuel a tap adds or takes (l).
const FUEL_STEP := 5

static func wanted(app: App) -> bool:
	return app.mobile_layout() and not app.room.is_empty() and not MobileRaceSetup.wanted(app)

static func build(app: App) -> Control:
	MobileKit.measure(app)
	return Page.new(app)

## The page already up takes the room's news; false when there is none.
static func refreshed(app: App) -> bool:
	for c in app.ui.get_children():
		if c is Page and not c.is_queued_for_deletion() and (c as Page).conn == app.conn:
			(c as Page).refresh()
			return true
	return false

class Page:
	extends Control
	var conn: Connection
	var _app: App
	var _holders := {}
	var _drawn := {}
	var _clock: Label = null
	var _left := -1

	func _init(app: App) -> void:
		_app = app
		conn = app.conn
		UIKit.full(self)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ready() -> void:
		_clock = MobileKit.text("", 1.6, MobileKit.INK, 800)
		var chip := MobileKit.panel(MobileKit.row([MobileKit.icon("timer", 1.8, MobileKit.INK), _clock], 0.5), Vector2(1.2, 0.0), MobileKit.GO, 0.7)
		chip.custom_minimum_size.y = MobileKit.r(3.9)
		chip.tooltip_text = I18n.t("Time left to get ready")
		MobileKit.top_bar(_app, self, I18n.t("Briefing"), func() -> void: MobileLobby.leave(_app), [chip, MobileKit.square("gear-six", I18n.t("Settings"), _app.open_settings)], false)
		var setup := MobileKit.vbox(0.7)
		setup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		setup.add_child(_holder("head"))
		setup.add_child(MobileKit.col([_holder("engineer"), _holder("tyres")], 0.5))
		var pair := MobileKit.row([_holder("wing"), _holder("brake")], 0.7)
		for h: Control in pair.get_children():
			h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		setup.add_child(pair)
		setup.add_child(_holder("fuel"))
		var list := MobileKit.list([setup], 0.0)
		MobileKit.inset(self, MobileKit.enter(list, "l"), MobileKit.PAD, MobileKit.TOP, MobileKit.PAD + MobileBriefing.SIDE_W + 1.4, 1.6)
		var drivers := _holder("drivers")
		drivers.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var side := MobileKit.col([drivers, _holder("note"), _holder("go")], 0.8)
		MobileKit.inset(self, MobileKit.enter(side, "r", 0.04), MobileKit.screen.x - MobileKit.PAD - MobileBriefing.SIDE_W, MobileKit.TOP, MobileKit.PAD, 1.6)
		refresh()

	func _holder(k: String) -> MarginContainer:
		var h := MarginContainer.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_holders[k] = h
		return h

	func _part(k: String, from: Array, make: Callable) -> void:
		var key := str(from)
		if _drawn.get(k, "") == key:
			return
		var again := _drawn.has(k)
		_drawn[k] = key
		MobileKit.swap(_holders[k], make.call() as Control, again)

	func _process(_dt: float) -> void:
		var until: Variant = _app.room.get("briefingUntil")
		if until == null or conn == null or not is_instance_valid(conn):
			return
		var left := ceili(maxf(0.0, float(until) - conn.server_now()) / 1000.0)
		if left != _left:
			_left = left
			_clock.text = I18n.t("{s} s", {"s": left})

	func refresh() -> void:
		var room := _app.room
		if room.is_empty() or room.get("players") == null:
			return
		var c: Dictionary = room.conditions
		var track := str(c.trackId)
		var cs: Dictionary = Settings.data.carSetup
		var mine := _app.my_info()
		var plan := Weather.plan_weather(int(c.seed), c)
		var rec := CarSetup.recommend_setup(plan)
		var fuel: bool = room.get("rules", {}).get("fuel", false)
		_app.bg.visible = true
		MobileStage.show_photo(_app, MobileKit.circuit(track), MobileLobby.SHADES, Vector2(0.5, 0.6))
		var a := _app
		var again := refresh
		_part("head", [c, mine.get("num"), mine.get("nick")], func() -> Control: return MobileBriefing._head(a, room, plan, mine))
		_part("engineer", [rec, cs.tyre, cs.wing], func() -> Control: return MobileBriefing._engineer(a, rec, again))
		_part("tyres", [cs.tyre], func() -> Control: return MobileBriefing._tyres(a, again))
		_part("wing", [cs.wing], func() -> Control: return MobileBriefing._wing(again))
		_part("brake", [roundi(float(cs.brakeBias) * 100.0)], func() -> Control: return MobileBriefing._brake(again))
		if fuel:
			_part("fuel", [cs.fuelL, room.raceLaps, room.get("raceMinutes", 0), room.get("rules", {}), track], func() -> Control: return MobileBriefing._fuel(a, room, again))
		var list: Array = (room.players as Array).filter(func(p: Dictionary) -> bool: return p.carId != null and (p.connected or p.bot) and not p.get("waiting", false))
		_part("drivers", list.map(func(p: Dictionary) -> Array: return [p.id, p.nick, p.get("tyre"), p.briefed, p.id == a.me]), func() -> Control: return MobileBriefing._drivers(a, list))
		_part("note", [], func() -> Control: return MobileKit.wrap(MobileKit.text(I18n.t("The conditions are final. Set up your car for them; the session loads when everyone is ready."), 1.3, MobileKit.SOFT, 600)))
		var done: bool = mine.get("briefed", false)
		_part("go", [done], func() -> Control: return MobileBriefing._go(a, done))

# ----------------------------------------------------------------- parts ---

## The circuit and you on its grid, the forecast at the right.
static func _head(app: App, room: Dictionary, plan: Dictionary, mine: Dictionary) -> Control:
	var c: Dictionary = room.conditions
	var track := str(c.trackId)
	var w0 := Weather.weather_at(plan, 0.0)
	var temp0 := Weather.temperatures(plan, w0, app.track_entry(track).get("map", "nurburgring"))
	var name := MobileCircuit.name_of(app, track)
	var who := (("#%s  " % str(mine.num)) if mine.get("num") else "") + str(mine.get("nick", ""))
	var words := MobileKit.col([MobileKit.trim(MobileKit.text(who, 1.35, MobileKit.GO, 800)), MobileKit.title(name, MobileKit.fit(name, 2.6, 11.0))], 0.1)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var icon := UIW.WeatherIcon.new(plan.kind, MobileKit.r(3.6))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sky: Array = [icon, MobileKit.col([MobileKit.text(I18n.t(Weather.LABEL[plan.kind]) + "  ·  " + Weather.format_hour(plan.startHour), 1.4, Color.WHITE, 800),
		MobileKit.text("%s %d °C  ·  %s %d °C" % [I18n.t("Air"), roundi(temp0.airC), I18n.t("Track"), roundi(temp0.trackC)], 1.25, MobileKit.SOFT, 600)], 0.0)]
	if plan.get("change") != null:
		sky.append(MobileKit.icon("caret-right", 1.4, MobileKit.SOFT))
		var later := UIW.WeatherIcon.new(plan.change.to, MobileKit.r(2.8))
		later.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		later.tooltip_text = I18n.t("{weather} from about minute {min}", {"weather": I18n.t(Weather.LABEL[plan.change.to]), "min": maxi(1, roundi(plan.change.atSec / 60.0))})
		sky.append(later)
	var p := MobileKit.panel(MobileKit.row([MobileCircuit.new(track, 4.4, MobileKit.GO, 0.05), words, MobileKit.row(sky, 0.6)], 1.2), Vector2(1.3, 0.7))
	return p

## The engineer's call for these conditions over the tyres; one tap sets its tyre and wing.
static func _engineer(app: App, rec: Dictionary, again: Callable) -> Control:
	var cs: Dictionary = Settings.data.carSetup
	var use := MobileKit.btn(I18n.t("Use {tyre} + {wing} wing", {"tyre": I18n.t(Tyres.COMPOUNDS[rec.tyre].name), "wing": I18n.t(CarSetup.WING[rec.wing].label).split(" (")[0].to_lower()}), "dark", func() -> void:
		cs.tyre = rec.tyre
		cs.wing = rec.wing
		app.send({"t": "setTyre", "tyre": rec.tyre})
		Settings.save()
		again.call(), {"icon": "wrench", "h": 4.0, "size": 1.3})
	use.disabled = cs.tyre == rec.tyre and cs.wing == rec.wing
	var note := MobileKit.wrap(MobileKit.text(I18n.t("Engineer: {note}.", {"note": rec.note}), 1.25, Color("dfe2e8"), 600))
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return MobileKit.row([MobileKit.title(I18n.t("Tyres"), 1.8), note, use], 1.0)

## The four compounds, the one chosen white.
static func _tyres(app: App, again: Callable) -> Control:
	var cs: Dictionary = Settings.data.carSetup
	var row := MobileKit.hbox(0.7)
	for id: String in BriefingScreen.COMPOUNDS:
		var comp: Dictionary = Tyres.COMPOUNDS[id]
		var on: bool = cs.tyre == id
		var pic := UIW.image("res://assets/ui/tyre_%s.webp" % id, MobileKit.v(2.4, 2.4))
		pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var words := MobileKit.trim(MobileKit.text(I18n.t(comp.name), 1.35, MobileKit.INK if on else Color.WHITE, 800))
		var b := MobileKit.Tap.new(MobileKit.box(Color.WHITE if on else MobileKit.PANEL, 0.8, Vector2(0.6, 0.0)), MobileKit.row([pic, words], 0.4), MobileKit.v(0.0, 4.6))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = I18n.t("{name}: grip {dry} % dry / {wet} % wet, wear ×{wear}", {"name": I18n.t(comp.name), "dry": roundi(comp.grip * 100), "wet": roundi(comp.wetGrip * 100), "wear": comp.wear})
		var tid: String = id
		b.pressed.connect(func() -> void:
			if cs.tyre == tid:
				return
			cs.tyre = tid
			app.send({"t": "setTyre", "tyre": tid})
			Settings.save()
			again.call())
		row.add_child(b)
	return row

static func _wing(again: Callable) -> Control:
	var cs: Dictionary = Settings.data.carSetup
	var items: Array = ["low", "medium", "high"].map(func(k: String) -> Array: return [k, I18n.t(CarSetup.WING[k].label).split(" (")[0]])
	var tabs := MobileKit.tabs(items, cs.wing, func(k: Variant) -> void:
		cs.wing = str(k)
		Settings.save()
		again.call(), 1.25)
	return _over(I18n.t("Rear wing"), tabs)

static func _brake(again: Callable) -> Control:
	var cs: Dictionary = Settings.data.carSetup
	var lo := roundi(float(BriefingScreen.BRAKE_BIAS[0]) * 100.0)
	var hi := roundi(float(BriefingScreen.BRAKE_BIAS[1]) * 100.0)
	var now := roundi(float(cs.brakeBias) * 100.0)
	return _over(I18n.t("Brake balance"), _amount(I18n.t("Brake balance"), I18n.t("{pct} % front", {"pct": now}), now > lo, now < hi, func(d: int) -> void:
		cs.brakeBias = clampi(now + d, lo, hi) / 100.0
		Settings.save()
		again.call()))

## A setting's name over its control, in a panel (two side by side).
static func _over(label: String, c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p := MobileKit.panel(MobileKit.col([MobileKit.text(label, 1.35, Color.WHITE, 700), c], 0.4), Vector2(1.2, 0.8))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p

## The fuel when the room burns it: the litres, what they last, the race's need and the pit window.
static func _fuel(app: App, room: Dictionary, again: Callable) -> Control:
	var cs: Dictionary = Settings.data.carSetup
	var plan := BriefingScreen.fuel_plan(room, float(app.track_entry(str(room.conditions.trackId)).get("length", 5000)))
	var per_lap: float = plan.per_lap
	var tank := int(VehicleConsts.FUEL.tankL)
	var l := int(cs.fuelL)
	var amount := _amount(I18n.t("Fuel"), I18n.t("{l} l", {"l": l}), l > 10, l < tank, func(d: int) -> void:
		cs.fuelL = clampi(l + d * FUEL_STEP, 10, tank)
		Settings.save()
		again.call())
	var top: Array = [MobileKit.text(I18n.t("Fuel"), 1.35, Color.WHITE, 700), MobileKit.trim(MobileKit.text(I18n.t("{laps} laps · {kg} kg", {"laps": "%.1f" % (l / per_lap), "kg": roundi(l * VehicleConsts.FUEL.kgPerL)}), 1.25, MobileKit.SOFT, 600)), amount]
	# (Saira's tilde reads as a minus at this size: "about")
	var note := MobileKit.wrap(MobileKit.text(str(plan.note).replace("~", I18n.t("about") + " "), 1.25, MobileKit.SOFT, 500))
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var foot: Array = [note]
	if plan.need != null:
		var need := int(plan.need)
		var all := MobileKit.btn(I18n.t("Fuel for the whole race ({l} l)", {"l": need}), "dark", func() -> void:
			cs.fuelL = need
			Settings.save()
			again.call(), {"h": 4.2, "size": 1.3})
		all.disabled = l == need
		all.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		foot.append(all)
	return MobileKit.panel(MobileKit.col([MobileKit.row(top, 0.8), MobileKit.row(foot, 0.8)], 0.4), Vector2(1.2, 0.8))

## A value between two arrows that move it a step (the brake balance, the fuel).
static func _amount(label: String, value: String, less: bool, more: bool, move: Callable) -> Control:
	var v := MobileKit.trim(MobileKit.text(value, 1.45, Color.WHITE, 800))
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := MobileKit.hbox(0.0)
	var arrow := func(kind: String, d: int, can: bool) -> Control:
		var i := MobileKit.icon(kind, 1.7, Color.WHITE if can else Color(1, 1, 1, 0.25))
		i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var b := MobileKit.Tap.new(MobileKit.box(Color(1, 1, 1, 0), 0.6), i, MobileKit.v(4.2, 4.2))
		b.disabled = not can
		b.add_theme_stylebox_override("disabled", StyleBoxEmpty.new())
		b.tooltip_text = label
		b.pressed.connect(func() -> void: move.call(d))
		return b
	row.add_child(arrow.call("caret-left", -1, less))
	row.add_child(v)
	row.add_child(arrow.call("caret-right", 1, more))
	var box := MobileKit.panel(row, Vector2.ZERO, Color(1, 1, 1, 0.1), 0.6)
	box.custom_minimum_size = MobileKit.v(13.0, 4.2)
	return box

## The drivers of the session and who is ready.
static func _drivers(app: App, list: Array) -> Control:
	var done := list.filter(func(p: Dictionary) -> bool: return p.briefed).size()
	var rows: Array = []
	for p: Dictionary in list:
		var me: bool = p.id == app.me
		var nick := MobileKit.trim(MobileKit.text(str(p.nick), 1.4, MobileKit.INK if me else Color.WHITE, 700))
		var parts: Array = [MobileFriends.helmet(str(p.id)), nick]
		var tyre := UIW.image("res://assets/ui/tyre_%s.webp" % str(p.get("tyre", "medium")), MobileKit.v(2.2, 2.2))
		tyre.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		parts.append(tyre)
		parts.append(MobileKit.icon("check", 1.8, MobileKit.BUY) if p.briefed else MobileKit.text("…", 1.6, MobileKit.SOFT, 800))
		(parts[0] as Control).custom_minimum_size = MobileKit.v(3.2, 3.2)
		var r := MobileKit.panel(MobileKit.row(parts, 0.8), Vector2(0.9, 0.2), Color.WHITE if me else MobileKit.PANEL, 0.8)
		r.custom_minimum_size.y = MobileKit.r(4.2)
		rows.append(r)
	var head := MobileKit.row([MobileKit.title(I18n.t("Drivers"), 1.8), MobileKit.gap(), MobileKit.text(I18n.t("{n} of {max} ready", {"n": done, "max": list.size()}), 1.3, MobileKit.SOFT, 700)], 0.8)
	var col := MobileKit.col([head, MobileKit.list(rows, 0.4)], 0.6)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return col

static func _go(app: App, done: bool) -> Control:
	if done:
		var w := MobileKit.btn(I18n.t("Ready"), "white", Callable(), {"icon": "check", "w": SIDE_W, "h": 5.6, "size": 2.0})
		w.disabled = true
		w.add_theme_stylebox_override("disabled", MobileKit.box(Color(1, 1, 1, 0.85), 0.7))
		return w
	var words := I18n.t("Ready to go")
	return MobileKit.go_button(words, func() -> void: app.send({"t": "briefed"}), SIDE_W, 5.6, MobileKit.fit(words, 2.6, SIDE_W - 3.0))
