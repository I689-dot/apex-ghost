class_name MobileDaily
extends RefCounted
## The phone's rewards (docs/prompts/mobile-f2p-pass.md 32, 33; the look: the approved prototype, 2026-12-20): the login
## week (seven days side by side, today's the one to claim, the seventh the big one), the day's five goals and the
## week's three, each claimable when done; goals also give blueprints for the car being collected (Garage.goal), shown
## beside them. The calendar opens by itself the first time the home shows on a day with its reward unclaimed (once a
## run).

const BODY := 11.3
const DAY := {"credits": [Color("45618a"), Color("141c29")], "blueprints": [Color("1f5fd0"), Color("0d1a3a")], "passXp": [Color("8a5cf0"), Color("1f1440")]}
const GOLD := [Color("e7a417"), Color("4a2c05")]
const BLUE := [Color("2f74ee"), Color("0b1c48")]
## Day 7's studio (studio_gold, 9:16): the platform kept under the car, the words over the dark under it.
const GOLD_FOCUS := Vector2(0.5, 0.56)
const GOLD_SHADE := [[0.0, 0.85], [0.22, 0.5], [0.4, 0.0]]
const GOAL_ICON := {"finish": "road-horizon", "win": "trophy", "podium": "medal", "clean": "timer", "km": "path", "overtakes": "flag-checkered"}

static var _login_shown := false

static func show(app: App, tab: String = "") -> void:
	app.screen = "m_daily"
	app.back_to = func() -> void: app.show_menu()
	var p := MobileKit.page(app)
	MobileStage.show_flat(app, I18n.t("Rewards").to_upper())
	MobileKit.top_bar(app, p, I18n.t("Rewards"), app.back_to)
	var st := {"tab": tab if tab != "" else ("login" if Progression.login_ready() else "daily")}
	var bar := MobileKit.slot(p)
	var body := MobileKit.slot(p)
	var _self := {}
	_self.open = func(key: String) -> void:
		st.tab = key
		_self.draw.call("r")
	_self.draw = func(from: String) -> void:
		MobileKit.refill(bar, func(s: Control) -> void: _tabs(s, st.tab, _self.open))
		MobileKit.refill(body, func(s: Control) -> void:
			var c := _login(app, _self) if st.tab == "login" else _goals(app, st.tab == "weekly", _self)
			MobileKit.inset(s, c, MobileKit.PAD, BODY, MobileKit.PAD, 1.6)
			if from != "":
				MobileKit.enter(c, from))
	_self.draw.call("b")
	MobileKit.enter(bar, "l")
	app.set_ui(p)

## The home's first showing today with the login reward waiting: the calendar (MobileHome.build).
static func maybe_auto(app: App) -> void:
	if _login_shown or not Progression.login_ready():
		return
	_login_shown = true
	show.call_deferred(app, "login")

## The tabs, a dot where something waits, and the time the goals have left.
static func _tabs(s: Control, tab: String, open: Callable) -> void:
	var t := MobileKit.tabs([["login", I18n.t("Login week")], ["daily", I18n.t("Daily goals")], ["weekly", I18n.t("Weekly goals")]], tab, open)
	var weekly := Progression.goals_ready() - Progression.contracts_ready()
	var waits: Array = [Progression.login_ready(), Progression.contracts_ready() > 0, weekly > 0]
	for i in waits.size():
		if waits[i]:
			MobileKit.red_dot(t.get_child(0).get_child(i))
	MobileKit.pin(s, t, "tl", MobileKit.PAD, 6.2)
	var note := I18n.t("Come back every day: missing a day does not start the week again.") if Progression.login_ready() else I18n.t("Next reward tomorrow.")
	if tab != "login":
		var left := Progression.weekly_left_s() if tab == "weekly" else int(86400 - int(Time.get_unix_time_from_system()) % 86400)
		note = I18n.t("New goals in {t}", {"t": Progression.fmt_left(left)})
	var right := MobileKit.tag(note, MobileKit.PANEL, Color.WHITE, "timer" if tab != "login" else "")
	right.custom_minimum_size.y = MobileKit.r(3.2)
	MobileKit.pin(s, right, "tr", MobileKit.PAD, 6.8)

# ----------------------------------------------------------------- login ---

static func _login(app: App, ctl: Dictionary) -> Control:
	var row := MobileKit.hbox(0.8)
	var day := Progression.login_day()
	var ready := Progression.login_ready()
	# claimed today: the day shown as claimed is the one before the next (the seventh when the week has just ended)
	if not ready and day == 0 and int(Progression.data().login.streak) > 0:
		day = Progression.LOGIN.size()
	for i in Progression.LOGIN.size():
		row.add_child(_day(app, i, i < day, i == day and ready, ctl))
	return row

## A day of the week: what it gives, ticked once claimed; today's is larger, lit, and claims.
static func _day(app: App, i: int, got: bool, now: bool, ctl: Dictionary) -> Control:
	var rw: Array = Progression.LOGIN[i]
	var last := i == Progression.LOGIN.size() - 1
	var goal := CarsDb.by_id(Garage.goal())
	var c := MobileKit.vbox(0.0)
	var name := MobileKit.title(I18n.t("Today"), 1.9) if now else MobileKit.text(I18n.t("Day {n}", {"n": i + 1}), 1.35, Color.WHITE, 700)
	var what := {"credits": I18n.t("credits"), "blueprints": I18n.t("blueprints"), "passXp": I18n.t("pass XP")}[rw[0]] as String
	if rw[0] == "blueprints" and last and not goal.is_empty():
		what = I18n.t("blueprints for the {car}", {"car": MobileStore.short_car(goal)})
	var pic: Control
	if last and not goal.is_empty():
		pic = MobileStore.big(MobileStore.car_picture(goal), 1.36, 1.5)
	elif rw[0] == "credits":
		pic = MobileStore.big(MobileKit.picture("credit_%d" % (2 if int(rw[1]) > 20000 else (1 if int(rw[1]) > 8000 else 0))), 1.2)
	else:
		pic = MobileKit.icon("blueprint" if rw[0] == "blueprints" else "star", 6.4, MobileKit.GO)
	pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pic.size_flags_horizontal = Control.SIZE_FILL
	var n := MobileKit.title(("×%d" % int(rw[1])) if rw[0] == "blueprints" else StoreScreen.fmt(int(rw[1])), 2.8 if now or last else 2.1)
	var words := MobileKit.wrap(MobileKit.text(what, 1.25))
	for l: Label in [name, n, words]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for part: Control in [name, pic, n, words]:
		c.add_child(part)
	var opts := {"glow": GOLD if last else DAY[rw[0]], "radius": 1.1, "pad": Vector2(0.5, 1.1)}
	if last and not goal.is_empty():
		# the big one: the car under a gold spotlight, on its platform
		opts.erase("glow")
		opts.merge({"photo": "studio_gold", "focus": GOLD_FOCUS, "shade": GOLD_SHADE, "color": Color("0b0908")})
	var out: Control
	if now:
		opts.edge = MobileKit.GO
		opts.pad = Vector2(0.8, 1.1)
		var claim := MobileKit.text(I18n.t("Claim"), 1.6, MobileKit.INK, 800)
		claim.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		claim.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var go := MobileKit.panel(claim, Vector2.ZERO, MobileKit.GO, 0.7)
		go.custom_minimum_size.y = MobileKit.r(4.2)
		go.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(MobileKit.pad(go, 0.0, 0.7, 0.0, 0.0))
		# the whole day claims
		out = UIW.default_focus(MobileKit.card(c, func() -> void:
			MobileHome.claim(app, func() -> Array:
				var line := Progression.claim_login()
				ctl.draw.call("")
				return [[MobileHome.reward_icon(str(rw[0])), line]] if line != "" and rw[0] != "credits" else []), opts))
	else:
		out = MobileKit.card_face(c, opts)
		if got:
			out.modulate = Color(0.55, 0.56, 0.6)
			out.add_child(Tick.new())
	out.clip_contents = true
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.size_flags_stretch_ratio = 1.9 if last else (1.35 if now else 1.0)
	# the days beside today's and the last one's stand a little lower
	if now or last:
		return out
	var low := MobileKit.pad(out, 0.0, 1.4, 0.0, 1.4)
	low.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return low

## The bold tick over a day already claimed.
class Tick:
	extends Control
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var r := MobileKit.r(1.0)
		var at := size * 0.5
		var line := PackedVector2Array([at + Vector2(-2.0, 0.1) * r, at + Vector2(-0.6, 1.5) * r, at + Vector2(2.1, -1.5) * r])
		draw_polyline(line, Color("5bff97"), r * 0.75, true)
		for p: Vector2 in line:
			draw_circle(p, r * 0.375, Color("5bff97"), true, -1.0, true)

# ----------------------------------------------------------------- goals ---

static func _goals(app: App, weekly: bool, ctl: Dictionary) -> Control:
	var col := MobileKit.vbox(0.5)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var list: Array = Progression.data().weekly if weekly else Progression.data().contracts
	var done := 0
	for i in list.size():
		var g: Dictionary = list[i]
		if int(g.progress) >= int(g.target):
			done += 1
		var r := _goal(app, g, i, weekly, ctl)
		r.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(r)
	col.add_child(MobileKit.text(I18n.t("Offline races count: career, events and quick races."), 1.2, MobileStage.ink_on_wall(CarStudio.my_livery())))
	return MobileKit.row([col, _goal_car(app, I18n.t("{n} of {m} goals done", {"n": done, "m": list.size()}))], 1.0)

## A goal: its progress in steps, what it pays, Claim when done (Go: the races to do it in).
static func _goal(app: App, g: Dictionary, i: int, weekly: bool, ctl: Dictionary) -> Control:
	var credits := int(Progression.WEEKLY[i][2] if weekly else Progression.contract_reward(g)[0])
	var bp := int(Progression.WEEKLY[i][4] if weekly else Progression.BLUEPRINTS_GOAL)
	var ok := int(g.progress) >= int(g.target)
	var got := bool(g.claimed)
	var fg := MobileKit.INK if ok or got else Color.WHITE
	var ic := MobileKit.icon("check" if got else GOAL_ICON.get(str(g.kind), "target"), 2.1, fg)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var mark := MobileKit.panel(ic, Vector2.ZERO, MobileKit.BUY if got else (MobileKit.GO if ok else Color(1, 1, 1, 0.12)), 0.9)
	mark.custom_minimum_size = MobileKit.v(3.5, 3.5)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var steps: Control = MobileKit.pips(int(g.progress), int(g.target), 0.0, 0.6) if int(g.target) <= 12 else MobileKit.bar(float(g.progress) / float(g.target), MobileKit.GO, 0.6)
	steps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var what := MobileKit.col([MobileKit.wrap(MobileKit.text(Progression.contract_text(g), 1.4, Color.WHITE, 700)), MobileKit.row([steps, MobileKit.text("%d/%d" % [int(g.progress), int(g.target)], 1.2, MobileKit.SOFT, 700)], 0.8)], -0.5)
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	what.alignment = BoxContainer.ALIGNMENT_CENTER
	var pays := MobileKit.row([MobileKit.icon("credit", 2.0), MobileKit.text(StoreScreen.fmt(credits), 1.4, Color.WHITE, 700), MobileKit.icon("blueprint", 2.0), MobileKit.text("×%d" % bp, 1.4, Color.WHITE, 700)], 0.5)
	var b: MobileKit.Tap
	if got:
		b = MobileKit.btn(I18n.t("Claimed"), "dark", Callable(), {"w": 9.4, "h": 3.5, "size": 1.4}).off(true)
	elif ok:
		b = MobileKit.btn(I18n.t("Claim"), "go", func() -> void:
			MobileHome.claim(app, func() -> Array:
				var r := Progression.claim_weekly(i) if weekly else Progression.claim_contract(i)
				ctl.draw.call("")
				return MobileHome.other_lines(r)), {"w": 9.4, "h": 3.5, "size": 1.4})
	else:
		b = MobileKit.btn(I18n.t("Go"), "dark", func() -> void: MobileModes.show(app), {"w": 9.4, "h": 3.5, "size": 1.4, "tip": I18n.t("Game modes")})
	return MobileKit.panel(MobileKit.row([mark, what, pays, b], 1.1), Vector2(0.8, 0.2))

## The car the goals' blueprints go to (reference 078); a tap chooses another.
static func _goal_car(app: App, head: String) -> Control:
	var id := Garage.goal()
	var c := MobileKit.vbox(0.2)
	c.add_child(MobileKit.text(head, 1.3, Color.WHITE, 700))
	if id == "":
		c.add_child(MobileKit.gap())
		c.add_child(MobileKit.wrap(MobileKit.title(I18n.t("Every car is in your garage."), 2.2)))
		# (every car owned: the ten of them in the garage behind the words, not an empty glow)
		return MobileKit.card_face(c, {"photo": "shop_garage", "focus": Vector2(0.5, 0.4), "color": MobileKit.PANEL2, "shade": [[0.0, 0.95], [0.3, 0.8], [0.5, 0.0], [0.8, 0.0], [1.0, 0.88]], "w": 26.0, "pad": Vector2(1.4, 1.2)})
	var car := CarsDb.by_id(id)
	c.add_child(MobileStore.big(MobileStore.car_picture(car), 1.36, 1.6))
	c.add_child(MobileKit.title(MobileStore.short_car(car), 2.2))
	var need := Garage.blueprints_needed(id)
	var slots := GridContainer.new()
	slots.columns = 10
	slots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k: String in ["h_separation", "v_separation"]:
		slots.add_theme_constant_override(k, roundi(MobileKit.r(0.3)))
	for i in need:
		var s := Panel.new()
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s.custom_minimum_size.y = MobileKit.r(1.0 if need <= 20 else 0.7)
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.add_theme_stylebox_override("panel", MobileKit.box(Color.WHITE if i < Garage.blueprints(id) else Color(1, 1, 1, 0.2), 0.25))
		slots.add_child(s)
	c.add_child(slots)
	c.add_child(MobileKit.text(I18n.t("{n} of {m} blueprints", {"n": Garage.blueprints(id), "m": need}), 1.3, Color.WHITE, 700))
	c.add_child(MobileKit.row([MobileKit.text(I18n.t("Choose another car"), 1.25, Color("c9d8ff"), 700), MobileKit.icon("caret-right", 1.3, Color("c9d8ff"))], 0.3))
	# (the blueprint room behind the car being collected)
	var b := MobileKit.card(c, func() -> void: MobileCars.show(app, id), {"photo": "studio_blueprint", "focus": Vector2(0.5, 0.52), "color": Color("0b1c30"),
		"shade": [[0.0, 0.92], [0.3, 0.75], [0.55, 0.15], [1.0, 0.45]], "w": 26.0, "pad": Vector2(1.4, 1.2)})
	b.body.clip_contents = true
	b.tooltip_text = I18n.t("Complete goals to get blueprints for this car")
	return b
