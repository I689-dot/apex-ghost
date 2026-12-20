class_name MobileChampionship
extends RefCounted
## The championship on the phone (its rules and its rounds are ChampionshipUI's and Championship's): the one being driven
## (the standings, the rounds, Continue, or leaving it for a new one), else a new one: which circuits, how long the races
## are, how many AI drivers.

const LAPS := [3, 5, 10, 15]
const DRIVERS := [5, 9, 11]

static func show(app: App) -> void:
	app.screen = "m_champ"
	var back := func() -> void: MobileModes.show(app, "events")
	app.back_to = back
	var p := MobileKit.page(app)
	MobileStage.show_flat(app, I18n.t("SEASON"))
	MobileKit.top_bar(app, p, I18n.t("Championship"), back)
	var cur: Variant = Championship.load_saved()
	if cur != null:
		_running(app, p, cur)
	else:
		_new(app, p)
	app.set_ui(p)

## The left part of the page and the 24 rem wide panel at its right.
static func _split(p: Control, left: Control, right: Control) -> void:
	MobileKit.inset(p, MobileKit.enter(left, "b", 0.02), MobileKit.PAD, MobileKit.TOP, MobileKit.PAD + 25.2, 1.6)
	MobileKit.inset(p, MobileKit.enter(right, "r", 0.04), 0.0, MobileKit.TOP, MobileKit.PAD, 1.6)
	right.anchor_left = 1.0
	right.offset_left = -MobileKit.r(MobileKit.PAD + 24.0)

static func _running(app: App, p: Control, cur: Dictionary) -> void:
	_split(p, standings(cur, MobileHome.nick()), MobileKit.panel(MobileKit.col([], 0.4)))
	var side: VBoxContainer = p.get_child(p.get_child_count() - 1).get_child(0)
	var round_i := mini(int(cur.done), (cur.rounds as Array).size() - 1)
	var next: String = cur.rounds[round_i]
	side.add_child(MobileKit.text(I18n.t("Round {n} of {m}", {"n": int(cur.done) + 1, "m": (cur.rounds as Array).size()}), 1.4, MobileKit.SOFT, 700))
	side.add_child(MobileKit.trim(MobileKit.title(MobileModes.short_name(app, next), 2.6)))
	side.add_child(MobileKit.pips(int(cur.done), (cur.rounds as Array).size()))
	var o := MobileCircuit.new(next, 6.4, MobileKit.GO, 0.035)
	o.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	o.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	side.add_child(o)
	side.add_child(MobileKit.text(I18n.t("{n} laps, {b} rivals", {"n": int(cur.raceLaps), "b": int(cur.bots)}), 1.35, MobileKit.SOFT))
	side.add_child(MobileKit.pad(MobileKit.go_button(I18n.t("Continue"), func() -> void: start_round(app, cur), 0.0, 5.2, 2.5), 0.5, 0.2, 0.5, 0.2))
	side.add_child(MobileKit.btn(I18n.t("Start a new one"), "dark", func() -> void: _abandon(app), {"h": 3.9, "size": 1.4}))

## The championship's table: place, driver, their places so far, points; your row white.
static func standings(c: Dictionary, me: String) -> Control:
	var rows: Array = []
	var i := 0
	for d: Dictionary in Championship.standings(c):
		i += 1
		var mine: bool = d.nick == me
		var fg := MobileKit.INK if mine else Color.WHITE
		var place := MobileKit.text(str(i), 1.5, fg, 800)
		place.custom_minimum_size.x = MobileKit.r(2.2)
		var done := " ".join((d.results as Array).map(func(x: Variant) -> String: return "P%d" % int(x) if x != null and int(x) != 0 else "–"))
		rows.append(MobileKit.panel(MobileKit.row([place, MobileKit.trim(MobileKit.text(str(d.nick), 1.45, fg, 700)), MobileKit.text(done, 1.2, Color(fg, 0.7), 600), MobileKit.text(str(int(d.points)), 1.6, fg, 800)], 0.9), Vector2(1.2, 0.55), Color.WHITE if mine else MobileKit.PANEL, 0.7))
	if rows.is_empty():
		rows.append(MobileKit.panel(MobileKit.wrap(MobileKit.text(I18n.t("The standings start with the first race. Points for the top ten: 25, 18, 15, 12, 10, 8, 6, 4, 2, 1, and one for the fastest lap."), 1.5)), Vector2(1.6, 1.4)))
	for r: Control in rows:
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return MobileKit.list(rows, 0.4)

static func _abandon(app: App) -> void:
	var m := MobileKit.modal(app, I18n.t("Leave this championship?"), Callable(), 44.0)
	(m.body as VBoxContainer).add_child(MobileKit.wrap(MobileKit.text(I18n.t("Its rounds and points are lost, and a new one starts."), 1.5, MobileKit.SOFT)))
	(m.body as VBoxContainer).add_child(MobileKit.row([MobileKit.btn(I18n.t("Start a new one"), "dark", func() -> void:
		m.root.queue_free()
		Championship.save(null)
		show(app)), MobileKit.gap(), UIW.default_focus(MobileKit.btn(I18n.t("Keep it"), "white", m.close))]))
	UIW.focus_first.call_deferred(m.body)

static func _new(app: App, p: Control) -> void:
	var picks := {}
	var ids := ChampionshipUI.circuits(app)
	for id: String in ids:
		picks[id] = true
	var st := {"laps": 5, "bots": 9}
	var grid := GridContainer.new()
	grid.columns = 4 if MobileKit.screen.x > 82.0 else 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for e: String in ["h_separation", "v_separation"]:
		grid.add_theme_constant_override(e, roundi(MobileKit.r(0.8)))
	var side := MobileKit.vbox(0.4)
	var go := MobileKit.go_button(I18n.t("Start"), func() -> void:
		var rounds: Array = ids.filter(func(id: String) -> bool: return picks.has(id))
		if rounds.is_empty():
			app.toast(I18n.t("Pick at least one circuit."))
			return
		var c := Championship.create(rounds, st.laps, 10, st.bots)
		Championship.save(c)
		start_round(app, c), 0.0, 5.2, 2.5)
	var count := MobileKit.title("", 2.3)
	var say := func() -> void: count.text = I18n.t("{n} rounds", {"n": picks.size()}) if picks.size() != 1 else I18n.t("1 round")
	for id: String in ids:
		grid.add_child(_round_card(app, id, picks, say))
	say.call()
	side.add_child(count)
	side.add_child(MobileKit.wrap(MobileKit.text(I18n.t("Points for the top ten of each race."), 1.3, MobileKit.SOFT, 500)))
	side.add_child(MobileKit.gap())
	for c: Array in [[I18n.t("Laps a race"), LAPS, "laps"], [I18n.t("AI drivers"), DRIVERS, "bots"]]:
		side.add_child(MobileKit.text(c[0], 1.25, MobileKit.SOFT, 700))
		var holder := MarginContainer.new()
		var _self := {}
		var key: String = c[2]
		var values: Array = c[1]
		_self.draw = func() -> void:
			for old in holder.get_children():
				old.queue_free()
			holder.add_child(MobileKit.tabs(values.map(func(n: int) -> Array: return [n, str(n)]), st[key], func(n: int) -> void:
				st[key] = n
				_self.draw.call(), 1.5))
		_self.draw.call()
		side.add_child(holder)
	side.add_child(MobileKit.pad(go, 0.5, 0.5, 0.5, 0.0))
	_split(p, MobileKit.list([grid]), MobileKit.panel(side))

## A circuit of a new championship: lit while it is a round; a tap takes it in or out.
static func _round_card(app: App, id: String, picks: Dictionary, say: Callable) -> Control:
	var holder := MarginContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var _self := {}
	_self.draw = func() -> void:
		for old in holder.get_children():
			old.queue_free()
		var on := picks.has(id)
		var mark := MobileKit.panel(MobileKit.icon("check", 1.4, MobileKit.INK), Vector2(0.4, 0.4), MobileKit.GO, 0.5) if on else MobileKit.panel(MobileKit.sized(MobileKit.gap(), 1.4, 1.4), Vector2(0.4, 0.4), Color(0, 0, 0, 0.5), 0.5)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var km := MobileKit.text("%.2f km" % (float(app.track_entry(id).get("length", 0.0)) / 1000.0), 1.15, Color("dfe2e8"), 500)
		var c := MobileKit.col([MobileKit.row([mark, MobileKit.gap(), MobileCircuit.new(id, 3.6)]), MobileKit.gap(), MobileKit.trim(MobileKit.text(MobileModes.short_name(app, id), 1.4, Color.WHITE, 800)), km], 0.0)
		var opts := {"photo": "t_" + MobileKit.circuit(id).trim_prefix("c_"), "h": 9.6, "radius": 1.0, "pad": Vector2(0.9, 0.8), "shade": [[0.0, 0.92], [0.6, 0.2], [1.0, 0.3]]}
		if on:
			opts.edge = MobileKit.GO
		var b := MobileKit.card(c, func() -> void:
			if picks.has(id):
				picks.erase(id)
			else:
				picks[id] = true
			say.call()
			_self.draw.call(), opts)
		if not on:
			b.modulate = Color(0.62, 0.62, 0.66)
		b.tooltip_text = MobileModes.short_name(app, id)
		holder.add_child(b)
	_self.draw.call()
	return holder

static func start_round(app: App, c: Dictionary) -> void:
	var next: String = c.rounds[mini(int(c.done), (c.rounds as Array).size() - 1)]
	if not Packs.ready_for(next):
		MobileModes.offer_download(app, next, func() -> void: start_round(app, c))
		return
	await MobileModes.wait_page(app, I18n.t("Getting the grid ready"))
	await ChampionshipUI.start_round(app, c, MobileHome.nick())
