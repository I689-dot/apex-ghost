class_name MobileResults
extends RefCounted
## The phone's results (the user, 2026-12-20: the approved prototype): your car in the studio before your place in giant
## letters; at the left the verdict, the drivers round you and the stars; at the right what the session gave, counted up,
## an advert to double it, the pass; then Next: the rival beaten, the cup finished, and home, the credits flying to the
## wallet. After a race also "Race again" or the career's next race, and the parts shop off a career's podium. After
## qualifying the race's countdown takes Next's place. The whole classification, the career's gain, the weekend and the
## championship are a page of their own (standings()), which is also where an online session ends.

## What the results of a session show first (App.show_results). prog, ev: Progression's outcome ({} for none: an online
## or a watched session), bonus: the race's callouts' credits, boss: the race's rival.
static func open(app: App, m: Dictionary, gain: Variant, prog: Dictionary, ev: Dictionary, bonus: Dictionary, boss: String) -> void:
	ResultsScreen.record_weekend(app, m)
	# (scored now, whatever page is looked at: it was the old page's building that scored it)
	var champ := ResultsScreen.score_championship(app, m)
	if prog.is_empty():
		standings(app, m, gain, champ)
		return
	# (a race hosted here for others: its room stays open, its lobby is where it goes on)
	var hosted := app.conn != null and LocalRoom.is_hosted_code(app.conn.code)
	var next := func() -> void: standings(app, m, gain, champ)
	show(app, m, app.me, boss, next, not ev.is_empty() and not ev.get("weekly", false), {"prog": prog, "ev": ev, "gain": gain, "bonus": bonus, "champ": champ, "stay": hosted, "race": m.kind == "race"})

## Leaves the room for the menu; the credits just won fly to the wallet, which counts up to them.
static func home(app: App, credits: int = 0, from: Vector2 = Vector2.ZERO) -> void:
	app.leave()
	if credits <= 0 or app.screen != "menu":
		return
	MobileKit.earn(app, "credit", from, Progression.credits() - credits)

## Your place in words: the wall's and the verdict.
static func _verdict(m: Dictionary, pos: int) -> Array:
	if m.kind != "race":
		if pos == 0:
			return [I18n.t("NO TIME"), I18n.t("No time set")]
		if m.get("raceAt") == null:
			return [I18n.t("DONE"), I18n.t("Session over")]
		return ["P%d" % pos, I18n.t("Pole position") if pos == 1 else I18n.t("P{n} on the grid", {"n": pos})]
	if pos == 0:
		return [I18n.t("DNF"), I18n.t("Did not finish")]
	var nth := "%d%s" % [pos, "TH" if pos % 100 in [11, 12, 13] else {1: "ST", 2: "ND", 3: "RD"}.get(pos % 10, "TH")]
	return [nth, I18n.t("You win") if pos == 1 else (I18n.t("On the podium") if pos <= 3 else (I18n.t("In the top 6") if pos <= 6 else I18n.t("Out of the top 6")))]

## boss: the race's rival ("" for none; the race's event is already scored and cleared when this shows).
## `career`: a career race (its parts apply): off the podium the results offer them.
## won: what it gave ({prog, ev, gain, bonus, champ, stay}: open()); without it the places only. Next goes home, or, after
## a championship round (champ) and in a hosted race (stay), to `next`.
static func show(app: App, m: Dictionary, me: String, boss: String, next: Callable, career: bool = false, won: Dictionary = {}) -> void:
	app.screen = "m_results"
	var race: bool = m.kind == "race"
	var rows: Array = m.get("rows", [])
	var mine: Dictionary = {}
	var at := 0
	var boss_row := {}
	for i in rows.size():
		if rows[i].id == me:
			mine = rows[i]
			at = i
		if boss != "" and str(rows[i].nick) == boss:
			boss_row = rows[i]
	var pos := int(mine.get("position", 0)) if not mine.is_empty() and ResultsScreen.classified(mine, race) else 0
	var ev: Dictionary = won.get("ev", {})
	var p := MobileKit.page(app)
	app.bg.visible = true
	# the car it was raced in (a trial one has gone back already)
	var car := CarsDb.by_id(str(mine.get("carId", "")))
	if car.is_empty():
		car = CarStudio.my_car()
	var words := _verdict(m, pos)
	var back := backdrop_of(pos)
	_stage(app, words[0], car, back)
	# (over the backdrop's shade)
	var ink := Color.WHITE

	# the left: the circuit, the verdict, the rival, the drivers round you
	var left := MobileKit.vbox(0.4)
	var track := str(app.pending_race.get("trackId", ""))
	var where := MobileModes.short_name(app, track) if track != "" else ""
	if not race:
		where += " · " + (I18n.t("Practice") if m.kind == "practice" else I18n.t("Qualifying"))
	elif ev.has("cup"):
		where += " · " + (I18n.t("Featured event") if ev.get("weekly", false) else I18n.t(Progression.cup(str(ev.cup))[2]))
	left.add_child(MobileKit.text(where, 1.4, ink, 800))
	left.add_child(MobileKit.title(words[1], 3.6, ink))
	if not boss_row.is_empty():
		var beat := pos > 0 and (not ResultsScreen.classified(boss_row, true) or pos < int(boss_row.position))
		left.add_child(MobileKit.tag(I18n.t("You beat {n}", {"n": boss}) if beat else I18n.t("{n} finished ahead", {"n": boss}), MobileKit.BUY if beat else MobileKit.INK, MobileKit.INK if beat else Color.WHITE, "check" if beat else "flag-pennant"))
	var list := MobileKit.vbox(0.4)
	list.custom_minimum_size.x = MobileKit.r(24.5)
	list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(list)
	var from0 := clampi(at - 2, 0, maxi(0, rows.size() - 5))
	for i in range(from0, mini(rows.size(), from0 + 5)):
		list.add_child(MobileKit.enter(_row(rows[i], rows[i].id == me, race, boss), "r", 0.12 + (i - from0) * 0.06))
	var full := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.6, Vector2(1.0, 0.0)), MobileKit.row([MobileKit.icon("flag-checkered", 1.5), MobileKit.trim(MobileKit.text(I18n.t("Full results"), 1.3, Color.WHITE, 800)), MobileKit.icon("caret-right", 1.3)], 0.8), MobileKit.v(0.0, 2.8))
	full.tooltip_text = I18n.t("Full results")
	full.pressed.connect(func() -> void: standings(app, m, won.get("gain"), {}, func() -> void: show(app, m, me, boss, next, career, won)))
	full.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var foot := MobileKit.row([full], 0.5)
	list.add_child(foot)
	MobileKit.pin(p, MobileKit.enter(left, "l"), "tl", MobileKit.PAD, 1.5)

	# the stars of a career race, one after the other
	if not ev.is_empty():
		var got := int(ev.get("trophies", 0))
		var stars := MobileKit.hbox(0.5)
		for i in 3:
			var s := MobileKit.icon("star", 3.2, MobileKit.GO if i < got else Color(0.36, 0.38, 0.42))
			stars.add_child(MobileKit.enter(s, "in", 0.5 + i * 0.16) if i < got else s)
		if int(ev.get("gained", 0)) > 0 and not ev.get("weekly", false):
			stars.add_child(MobileKit.enter(MobileKit.tag(I18n.t("{g} new", {"g": int(ev.gained)}), MobileKit.INK), "in", 1.0))
		MobileKit.pin(p, stars, "bl", MobileKit.PAD, 1.8)

	var st := {"credits": 0, "doubled": false, "ad": bool(won.get("ad", false)), "sum": null, "left": false}
	if not won.is_empty():
		MobileKit.pin(p, MobileKit.enter(_rewards(app, won, st), "r", 0.06), "tr", MobileKit.PAD, 1.8)

	# what comes next; once (each ends the page)
	var leave := func(then: Callable) -> void:
		if st.left:
			return
		st.left = true
		_after(app, ev, st, func() -> void: then.call())
	_replay_buttons(app, foot, m, leave)
	var champ_next: bool = not (won.get("champ", {}) as Dictionary).is_empty()
	var stay: bool = won.is_empty() or champ_next or bool(won.get("stay", false))
	var on := func() -> void:
		leave.call(func() -> void:
			if stay:
				next.call()
			else:
				var l: Variant = st.sum
				home(app, int(st.credits), (l as Control).get_global_rect().get_center() if is_instance_valid(l) else Vector2.ZERO))
	var acts := MobileKit.hbox(1.6)
	if m.get("raceAt") != null:
		# the weekend goes on by itself; back leaves it
		app.back_to = func() -> void: app.leave()
		acts.add_child(MobileKit.panel(MobileKit.row([MobileKit.icon("timer", 2.2, MobileKit.GO), _countdown(app, m)], 0.9), Vector2(1.6, 1.0)))
	else:
		# back takes the same step as Next (without it, back ran the page before the race's back action: the rewards were
		# skipped and the room's connection was left open: the audit, A-APP-2)
		app.back_to = on
		for a: Array in _again(app, pos, race, career, ev, champ_next, car, _stage.bind(app, words[0], car, back)) if not won.is_empty() else []:
			var b := MobileKit.btn(a[0], a[1], (func() -> void: leave.call(a[2])) if a.size() < 5 else a[2], {"icon": a[3], "h": 4.8, "size": 1.5})
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			acts.add_child(b)
		acts.add_child(MobileKit.go_button(I18n.t("Next"), on, 19.0))
	MobileKit.pin(p, MobileKit.enter(acts, "b", 0.1), "br", MobileKit.PAD + (0.6 if m.get("raceAt") == null else 0.0), 1.6)
	if race and pos == 1:
		var l := CarStudio.livery_of(str(car.get("id", "")))
		var paper := MobileConfetti.new([Color(str(l.get("base", "#e3122b"))), Color(str(l.get("accent", "#ffffff"))), MobileKit.GO, Color.WHITE])
		p.add_child(paper)
		# (behind the words and the panels)
		p.move_child(paper, 0)
	app.set_ui(p)

## Beside Full results, the session's replay (saved by itself in the log: App.last_replay): the star keeps it, play
## watches it (leaving the room; not while the weekend goes on, the next session is coming). `leave` ends the page.
static func _replay_buttons(app: App, foot: HBoxContainer, m: Dictionary, leave: Callable) -> void:
	var id := app.last_replay
	if not ReplayLog.listed(id):
		return
	var mark := MobileKit.icon("star", 1.5, MobileKit.GO if ReplayLog.is_kept(id) else Color.WHITE)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var star := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.6), mark, MobileKit.v(3.6, 2.8))
	star.tooltip_text = I18n.t("Keep this replay")
	star.pressed.connect(func() -> void:
		var on := not ReplayLog.is_kept(id)
		ReplayLog.set_kept(id, on)
		mark.self_modulate = MobileKit.GO if on else Color.WHITE
		app.toast(I18n.t("Replay kept: Driver › Replays") if on else I18n.t("Replay no longer kept")))
	foot.add_child(star)
	if m.get("raceAt") != null:
		return
	var play := MobileKit.icon("play", 1.5)
	play.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var watch := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.6), play, MobileKit.v(3.6, 2.8))
	watch.tooltip_text = I18n.t("Watch replay")
	watch.pressed.connect(func() -> void: leave.call(func() -> void: app.watch_replay(id, func() -> void: MobileProfile.show(app, "replays"))))
	foot.add_child(watch)

## The photo behind the results for a place (0: not finished): the win's (confetti, a crowd), the podium's (a sunset),
## the rest's (an empty pit lane in the rain). None has a car: the car raced stands in it.
static func backdrop_of(pos: int) -> String:
	return "results_win" if pos == 1 else ("results_podium" if pos > 0 and pos <= 3 else "results_defeat")

## The backdrops' shades: the verdict and the drivers at the left, the stars along the foot.
const SHADES := [[[[0.0, 0.62], [0.24, 0.42], [0.46, 0.0]], "right"], [[[0.0, 0.5], [0.2, 0.0]], "up"]]
## The studio's lights before the backdrop off the podium: the car in the photo's grey day.
const LIGHTS_OFF := 0.72

## The studio behind the results: the car it was raced in before the backdrop of its place, your place across it.
static func _stage(app: App, word: String, car: Dictionary, back: String) -> void:
	var stage := MobileStage.show_car(app, "results", word, car, back, SHADES)
	if back == "results_defeat":
		stage.lights(LIGHTS_OFF)

## The buttons beside Next: [words, kind, what it does, icon, (true: it does not end the page)]. A cup's race again or the career's next one, a quick
## race's or the week's event again; the parts shop after a career race off the podium.
static func _again(app: App, pos: int, race: bool, career: bool, ev: Dictionary, champ: bool, car: Dictionary, back: Callable) -> Array:
	if not race or champ:
		return []
	var podium := pos > 0 and pos <= 3
	var out: Array = []
	var id := str(car.get("id", ""))
	if career and not podium and Garage.owns(id):
		# (a page over this one, which waits for it: MobileCars.upgrades; `back` sets its studio as it was)
		out.append([I18n.t("Upgrade"), "dark", func() -> void: MobileCars.upgrades(app, id, back), "wrench", true])
	if career and podium:
		var nx := Progression.next_race()
		out.append([I18n.t("Next race"), "white", func() -> void: MobileModes.start_cup_race(app, nx[0], nx[1]), "flag-checkered"])
	elif career:
		out.append([I18n.t("Race again"), "white", func() -> void: MobileModes.start_cup_race(app, str(ev.cup), int(ev.race), true), "arrows-clockwise"])
	elif ev.get("weekly", false):
		out.append([I18n.t("Race again"), "white", func() -> void: MobileModes.start_weekly(app), "arrows-clockwise"])
	else:
		out.append([I18n.t("Race again"), "white", func() -> void:
			app.screen = "results"
			app.show_lobby(), "arrows-clockwise"])
	return out

## After the page: the rival beaten for the first time, then a cup completed or fully starred (phone polish item 27),
## else the rate-us prompt after a three-star race, or an interstitial when one is due (never after an ad).
static func _after(app: App, ev: Dictionary, st: Dictionary, then: Callable) -> void:
	# a cup's prize is paid with the race: its credits fly to the wallet with the race's (home)
	st.credits = int(st.credits) + int(ev.get("cupDone", 0))
	var cup := func() -> void:
		if ev.has("cupDone") or ev.has("cupFull"):
			MobileHome.cup_complete(app, ev, then)
		else:
			then.call()
	if ev.has("rivalBeaten"):
		MobileHome.rival_card(app, str(ev.cup), true, cup)
	elif ev.has("cupDone") or ev.has("cupFull"):
		cup.call()
	elif not ev.is_empty() and int(ev.get("trophies", 0)) == 3 and Progression.rate_prompt_due():
		MobileHome._rate(app, then)
	elif not st.ad:
		MobileAds.interstitial(app, then)
	else:
		then.call()

## A driver: place, name, time or gap; yours white, the rival marked.
static func _row(r: Dictionary, me: bool, race: bool, boss: String = "") -> Control:
	var fg := MobileKit.INK if me else Color.WHITE
	var done := ResultsScreen.classified(r, race)
	var place := MobileKit.text(str(int(r.get("position", 0))) if done else "–", 1.4, fg, 800)
	place.custom_minimum_size.x = MobileKit.r(1.9)
	var parts: Array = [place, MobileKit.trim(MobileKit.text(str(r.get("nick", "")), 1.35, fg, 700 if me else 600))]
	if boss != "" and str(r.get("nick", "")) == boss:
		parts.append(MobileKit.icon("flag-pennant", 1.4, MobileKit.GO))
	parts.append(MobileKit.text(_time(r, race), 1.35, fg, 700))
	var p := MobileKit.panel(MobileKit.row(parts, 0.8), Vector2(1.0, 0.0), Color.WHITE if me else MobileKit.PANEL, 0.6)
	p.custom_minimum_size.y = MobileKit.r(3.0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

static func _time(r: Dictionary, race: bool) -> String:
	if not ResultsScreen.classified(r, race):
		return I18n.t("DNF") if race else I18n.t("No time")
	if int(r.get("position", 0)) > 1 and r.get("gapMs") != null:
		return "+%.3f" % (float(r.gapMs) / 1000.0)
	return ResultsScreen.fmt_time(float(r.totalMs) + float(r.get("penaltyMs", 0.0)) if race else r.bestLapMs)

static func _countdown(app: App, m: Dictionary) -> Label:
	var l := MobileKit.text("", 1.7, Color.WHITE, 800)
	var tick := func() -> void:
		if app.conn == null:
			return
		var left := maxi(0, ceili((m.raceAt - app.conn.server_now()) / 1000.0))
		l.text = I18n.t("Qualifying starts in {s} s", {"s": left}) if m.kind == "practice" else I18n.t("The race starts in {s} s", {"s": left})
	var t := Timer.new()
	t.wait_time = 0.25
	t.autostart = true
	t.timeout.connect(tick)
	l.add_child(t)
	tick.call()
	return l

# --------------------------------------------------------------- rewards ---

## The height of a line of the rewards (rem).
const LINE := 2.05

## What a session gave (references 033, 085, 086): the race prize and the callouts' credits, the goals advanced, a
## daily-wins chest; the credits' sum counted up; an advert that doubles them; the pass. The credits are already paid
## (App.show_results); st takes what the page needs of them (credits, doubled, sum: the label).
static func _rewards(app: App, won: Dictionary, st: Dictionary) -> Control:
	var prog: Dictionary = won.prog
	var gain: Variant = won.get("gain")
	var bonus: Dictionary = won.get("bonus", {})
	var lines: Array = []
	var credits := int((won.ev as Dictionary).get("credits", 0))
	if gain != null and int(gain.get("coins", 0)) > 0:
		credits += int(gain.coins)
	if credits > 0:
		lines.append([I18n.t("Race prize") if won.get("race", true) else I18n.t("Session prize"), StoreScreen.fmt(credits)])
	for k: Array in [["overtake", I18n.t("Overtakes")], ["clean_lap", I18n.t("Clean laps")], ["slipstream", I18n.t("Slipstream")]]:
		if int(bonus.get(k[0], 0)) > 0:
			lines.append([k[1], StoreScreen.fmt(int(bonus[k[0]]))])
			credits += int(bonus[k[0]])
	if prog.get("chest", false):
		lines.append([I18n.t("Daily wins chest"), "+1"])
	for i: int in prog.get("contracts", []):
		var c: Dictionary = Progression.data().contracts[i]
		lines.append([Progression.contract_text(c), "%d/%d" % [int(c.progress), int(c.target)]])
	if won.get("doubled", false):
		credits *= 2
	st.credits = credits
	st.doubled = bool(won.get("doubled", false))
	var col := MobileKit.vbox(0.5)
	col.custom_minimum_size.x = MobileKit.r(23.4)
	var list := MobileKit.list([], 0.0)
	for i in lines.size():
		var l := MobileKit.row([MobileKit.trim(MobileKit.text(lines[i][0], 1.3, MobileKit.SOFT)), MobileKit.text(lines[i][1], 1.3, Color.WHITE, 800)], 0.8)
		l.custom_minimum_size.y = MobileKit.r(LINE)
		list.get_child(0).add_child(MobileKit.enter(l, "r", 0.35 + i * 0.1))
	# (more lines than there is room for over Next: they scroll)
	var room := MobileKit.screen.y - 1.8 - 8.8 - 2.4 - (12.8 if credits > 0 else 4.2)
	list.custom_minimum_size.y = MobileKit.r(lines.size() * LINE if lines.size() * LINE <= room else (floorf(room / LINE - 0.5) + 0.5) * LINE)
	if not lines.is_empty():
		col.add_child(list)
	if credits > 0:
		var sum := MobileKit.title("0", 3.6)
		st.sum = sum
		# (the figures' own height, not their line's)
		sum.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		sum.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		UIKit.full(sum)
		sum.grow_vertical = Control.GROW_DIRECTION_BOTH
		var figure := MobileKit.gap()
		figure.add_child(sum)
		var line := MobileKit.row([MobileKit.icon("credit", 3.6), figure], 0.6)
		line.custom_minimum_size.y = MobileKit.r(4.0)
		col.add_child(line)
		sum.tree_entered.connect(func() -> void: MobileKit.count(sum, 0, credits, 1.2), CONNECT_ONE_SHOT)
		var holder := MarginContainer.new()
		holder.add_child(_done_button() if st.doubled else MobileKit.btn(I18n.t("Double it with an ad"), "dark", func() -> void: _double(app, st, holder), {"icon": "video", "h": 4.4, "size": 1.45}))
		col.add_child(holder)
	var xp := int(prog.get("passXp", 0))
	col.add_child(MobileKit.pad(MobileKit.row([MobileKit.trim(MobileKit.text(I18n.t("Season pass, tier {n}", {"n": Progression.pass_tier()}), 1.3, MobileKit.SOFT, 700)), MobileKit.text(I18n.t("+{n} XP", {"n": xp}), 1.35, Color.WHITE, 800)], 0.6), 0.0, 0.5, 0.0, 0.0))
	col.add_child(MobileKit.bar(Progression.pass_into() / float(Progression.PASS_TIER_XP), MobileKit.GO, 0.7))
	# (kept for the page built again behind the full results)
	st.won = won
	return MobileKit.panel(col, Vector2(1.4, 1.2))

## ×2 (references 034, 086): watched to the end, the credits are paid a second time, once.
static func _double(app: App, st: Dictionary, holder: Control) -> void:
	if st.doubled:
		return
	MobileAds.rewarded(app, I18n.t("{n} more credits", {"n": StoreScreen.fmt(int(st.credits))}), func(ok: bool) -> void:
		# (no interstitial after an ad, watched or closed)
		st.ad = true
		st.won.ad = true
		if not ok or st.doubled:
			return
		Progression.add_credits(int(st.credits))
		st.won.doubled = true
		st.doubled = true
		st.credits = int(st.credits) * 2
		if is_instance_valid(holder):
			for c in holder.get_children():
				c.queue_free()
			holder.add_child(MobileKit.enter(_done_button(), "in"))
			MobileKit.count(st.sum, int(st.credits) / 2, int(st.credits), 0.9))

static func _done_button() -> Control:
	var r := MobileKit.row([MobileKit.icon("check", 1.9, MobileKit.BUY), MobileKit.text(I18n.t("Doubled"), 1.45, Color.WHITE, 800)], 0.7)
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	var p := MobileKit.panel(r, Vector2(1.5, 0.0), Color(1, 1, 1, 0.1), 0.7)
	p.custom_minimum_size.y = MobileKit.r(4.4)
	return p

# ------------------------------------------------------------- standings ---

## [head, width (rem), right aligned] of the classification's columns; the car's takes what is left, and goes on a
## narrow screen.
const COLS := [["Pos", 3.2], ["Driver", 13.0], ["Car", 0.0], ["Time", 8.4], ["Gap", 7.0], ["Best lap", 8.0], ["Laps", 4.0], ["Penalties", 6.4]]

## The whole session: the classification, what the career got, the weekend, the championship after its round, a page
## each. `back`: where it was opened from (the results); without it the session ends here: the countdown to the next
## one, the championship's next round, or back to the lobby (an online room's) or the menu.
static func standings(app: App, m: Dictionary, gain: Variant, champ: Dictionary = {}, back: Callable = Callable()) -> void:
	var race: bool = m.kind == "race"
	var last := not back.is_valid()
	# (a session that ends here is App's "results": its lobby, its back button)
	app.screen = "m_standings" if not last else "results"
	app.back_to = back
	var p := MobileKit.page(app)
	app.bg.visible = true
	MobileStage.show_flat(app, I18n.t("RESULTS"))
	var leave := func() -> void: app.leave()
	MobileKit.top_bar(app, p, I18n.t("Race results") if race else (I18n.t("Practice results") if m.kind == "practice" else I18n.t("Qualifying results")), back if not last else leave, [MobileKit.gap()], false)
	var by := "race" if race else ("practice" if m.kind == "practice" else "qualify")
	var tabs: Array = [["table", I18n.t("Classification")]]
	if not champ.is_empty():
		tabs.push_front(["champ", I18n.t("Championship")])
	if gain != null:
		tabs.append(["career", I18n.t("Career")])
	if not ResultsScreen.weekend_rows(app, by).is_empty():
		tabs.append(["weekend", I18n.t("Weekend")])
	var bar := MarginContainer.new()
	MobileKit.pin(p, bar, "tr", MobileKit.PAD, 0.95)
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MobileKit.inset(p, holder, MobileKit.PAD, MobileKit.TOP, MobileKit.PAD, 1.6 if not last else 7.6)
	var _self := {}
	_self.pick = func(k: String) -> void:
		if tabs.size() > 1:
			MobileKit.swap(bar, MobileKit.tabs(tabs, k, _self.pick), false)
		var body: Control
		match k:
			"career": body = _career(gain)
			"weekend": body = _weekend(app, by)
			"champ": body = _championship(app, champ)
			_: body = _table(app, m, race)
		UIKit.full(body)
		if holder.is_inside_tree():
			MobileKit.swap(holder, body)
		else:
			holder.add_child(MobileKit.enter(body, "b"))
	_self.pick.call(tabs[0][0])
	if last:
		_bottom(app, p, m, champ)
	app.set_ui(p)

## What comes next, along the bottom.
static func _bottom(app: App, p: Control, m: Dictionary, champ: Dictionary) -> void:
	var acts := MobileKit.hbox(1.6)
	var offline := app.conn == null or LocalRoom.is_local_code(app.conn.code)
	if m.get("raceAt") != null:
		acts.add_child(MobileKit.panel(MobileKit.row([MobileKit.icon("timer", 2.2, MobileKit.GO), _countdown(app, m)], 0.9), Vector2(1.6, 1.0)))
	elif not champ.is_empty() and not champ.over:
		var c: Dictionary = champ.champ
		var exit := MobileKit.btn(I18n.t("Home"), "dark", func() -> void: app.leave(), {"icon": "house", "h": 4.8, "size": 1.5})
		exit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		acts.add_child(exit)
		acts.add_child(MobileKit.go_button(I18n.t("Next: {track}", {"track": MobileModes.short_name(app, c.rounds[c.done])}), func() -> void:
			if app.conn != null:
				app.conn.leave()
			app.teardown_connection()
			MobileChampionship.start_round(app, c), 28.0, 5.2, 2.5))
	else:
		# (an online room, or a race hosted here for others: its lobby waits)
		var lobby := not offline or (app.conn != null and LocalRoom.is_hosted_code(app.conn.code))
		acts.add_child(MobileKit.go_button(I18n.t("Back to the lobby") if lobby else I18n.t("Home"), func() -> void:
			if lobby:
				app.show_lobby()
			else:
				app.leave(), 24.0 if lobby else 17.0, 5.2, 2.5))
	MobileKit.pin(p, MobileKit.enter(acts, "b", 0.06), "br", MobileKit.PAD + 0.6, 1.6)

## A line of a table: [[words, width, colour], ...] with a width of 0 for the one that takes what is left.
static func _cells(cells: Array, me: bool, h: float = 3.1) -> Control:
	var row := MobileKit.hbox(0.8)
	for c: Array in cells:
		var l := MobileKit.trim(MobileKit.text(str(c[0]), 1.35, MobileKit.INK if me else c[2], 700))
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if float(c[1]) > 0.0:
			l.size_flags_horizontal = Control.SIZE_FILL
			l.custom_minimum_size.x = MobileKit.r(c[1])
		row.add_child(l)
	var p := MobileKit.panel(row, Vector2(1.1, 0.0), Color.WHITE if me else MobileKit.PANEL, 0.6)
	p.custom_minimum_size.y = MobileKit.r(h)
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	return p

static func _table(app: App, m: Dictionary, race: bool) -> Control:
	var fastest: Variant = m.fastestLap.id if m.get("fastestLap") != null else null
	# (a timed session has no race time: its best lap is the time)
	var keep := func(i: int) -> bool: return (race or i != 3) and not (i == 2 and MobileKit.screen.x < 80.0)
	var heads: Array = []
	for i in COLS.size():
		if keep.call(i):
			heads.append([I18n.t(COLS[i][0]), COLS[i][1], MobileKit.SOFT])
	if MobileKit.screen.x < 80.0:
		heads[1][1] = 0.0
	var out := MobileKit.vbox(0.4)
	out.add_child(_cells(heads, false, 2.6))
	var rows: Array = []
	for r: Dictionary in m.rows:
		var ok := ResultsScreen.classified(r, race)
		var me: bool = r.id == app.me
		var best := ResultsScreen.fmt_time(r.bestLapMs) if r.get("bestLapMs") != null else (I18n.t("No time") if not race else "")
		var pen := float(r.get("penaltyMs", 0.0))
		var cells: Array = [str(int(r.position)) if ok else "–", r.nick, str(CarsDb.resolve(str(r.get("carId", ""))).get("name", "")), _time_total(r, race),
			"+%.3f" % (float(r.gapMs) / 1000.0) if ok and r.get("gapMs") else "", best, str(int(r.get("validLaps", 0))) + (" · " + I18n.t("DNF") if r.get("dnf", false) and not race else ""), "+%.1f s" % (pen / 1000.0) if pen > 0.0 else ""]
		var list: Array = []
		for i in cells.size():
			if keep.call(i):
				var c := Color.WHITE
				if i == 2 or i == 4:
					c = MobileKit.SOFT
				elif i == 5 and fastest == r.id:
					c = MobileKit.BUY
				elif i == 7:
					c = Color("ff8d86")
				list.append([cells[i], COLS[i][1], c])
		if MobileKit.screen.x < 80.0:
			list[1][1] = 0.0
		rows.append(_cells(list, me))
	if fastest != null:
		for r: Dictionary in m.rows:
			if r.id == fastest:
				rows.append(_note(I18n.t("Fastest lap: {nick}, {time}", {"nick": r.nick, "time": ResultsScreen.fmt_time(m.fastestLap.ms)}), MobileKit.BUY))
	rows.append(_note(I18n.t("Race time includes penalties: track limits after 3 warnings (0.5–3 s), reset (5 s), shortcut (5 s and more).") if race else I18n.t("Ranked by best lap. Penalties are added to the lap: track limits after 3 warnings (0.5–3 s), reset (5 s), shortcut (5 s and more)."), Color.WHITE))
	out.add_child(MobileKit.list(rows, 0.35))
	return out

static func _time_total(r: Dictionary, race: bool) -> String:
	return ResultsScreen.fmt_time(float(r.totalMs) + float(r.get("penaltyMs", 0.0))) if race and ResultsScreen.classified(r, race) else I18n.t("DNF")

static func _note(words: String, c: Color) -> Control:
	var p := MobileKit.panel(MobileKit.wrap(MobileKit.text(words, 1.25, c)), Vector2(1.1, 0.6), MobileKit.PANEL, 0.6)
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	return p

## The weekend so far: each driver's place in practice, qualifying and the race.
static func _weekend(app: App, by: String) -> Control:
	var rows: Array = []
	for r: Array in ResultsScreen.weekend_rows(app, by):
		var w: Dictionary = r[1]
		var quali := ("P%d" % int(w.qualify) if w.get("qualify") else "–") + ("   " + ResultsScreen.fmt_time(w.qualifyMs) if w.get("qualifyMs") else "")
		rows.append(_cells([["#%d" % int(w.num) if w.get("num") else "", 4.4, MobileKit.SOFT], [w.nick, 0.0, Color.WHITE], ["P%d" % int(w.practice) if w.get("practice") else "–", 8.0, Color.WHITE],
			[quali, 15.0, Color.WHITE], [str(int(w.grid)) if w.get("grid") else "–", 5.0, Color.WHITE], [str(w.get("race", "–")), 6.0, Color.WHITE]], r[0] == app.me))
	var out := MobileKit.vbox(0.4)
	out.add_child(_cells([["", 4.4, MobileKit.SOFT], [I18n.t("Driver"), 0.0, MobileKit.SOFT], [I18n.t("Practice"), 8.0, MobileKit.SOFT], [I18n.t("Qualifying"), 15.0, MobileKit.SOFT], [I18n.t("Grid"), 5.0, MobileKit.SOFT], [I18n.t("Race"), 6.0, MobileKit.SOFT]], false, 2.6))
	out.add_child(MobileKit.list(rows, 0.35))
	return out

static func _championship(app: App, champ: Dictionary) -> Control:
	var c: Dictionary = champ.champ
	var nick: String = app.my_info().get("nick", Settings.data.nickname)
	var out := MobileKit.vbox(0.6)
	var table := Championship.standings(c)
	var words := I18n.t("Final standings") if champ.over else I18n.t("After round {n} of {m}", {"n": int(c.done), "m": (c.rounds as Array).size()})
	if champ.over and not table.is_empty():
		words += ": " + I18n.t("{nick} is the champion!", {"nick": table[0].nick})
	out.add_child(MobileKit.title(words, 2.0, MobileStage.ink_on_wall(CarStudio.my_livery())))
	out.add_child(MobileChampionship.standings(c, nick))
	return out

## What a session gave the career: the XP line by line, the level, the licence and its Safety Rating, the Driver
## Rating, the achievements.
static func _career(g: Dictionary) -> Control:
	var c := CareerData.load_career()
	var lv := CareerData.level_of(c.xp)
	var rank := CareerData.rank_of(lv.level)
	var left := MobileKit.vbox(0.35)
	for l: Array in g.lines:
		var r := MobileKit.row([MobileKit.trim(MobileKit.text(I18n.t(l[0]), 1.4, MobileKit.SOFT)), MobileKit.text(I18n.t("+{n} XP", {"n": int(l[1])}), 1.4, Color.WHITE, 700)])
		r.custom_minimum_size.y = MobileKit.r(2.4)
		left.add_child(r)
	left.add_child(MobileKit.row([MobileKit.trim(MobileKit.text(I18n.t("Total"), 1.6, Color.WHITE, 800)), MobileKit.title(I18n.t("+{n} XP", {"n": int(g.xp)}), 2.4, MobileKit.GO)]))
	var right := MobileKit.vbox(0.7)
	right.add_child(MobileKit.row([MobileKit.text(I18n.t("Level {n}", {"n": int(lv.level)}), 1.6, Color.WHITE, 800), MobileKit.tag(I18n.t(rank.name), rank.colour, MobileKit.on(rank.colour)), MobileKit.gap(), MobileKit.text("%d / %d XP" % [int(lv.into), int(lv.need)], 1.3, MobileKit.SOFT)]))
	right.add_child(MobileKit.bar(float(lv.into) / float(lv.need), MobileKit.GO, 0.8))
	if g.levelAfter > g.levelBefore:
		right.add_child(MobileKit.tag(I18n.t("Level up! Level {n}", {"n": int(g.levelAfter)}), MobileKit.BUY, MobileKit.INK))
	if g.get("rankAfter", "") != g.get("rankBefore", ""):
		right.add_child(MobileKit.tag(I18n.t("New rank: {rank}", {"rank": I18n.t(g.rankAfter)}), MobileKit.GO, MobileKit.INK))
	var lic: String = g.licenceAfter
	var d_sr: float = g.srAfter - g.srBefore
	right.add_child(_fact(I18n.t("Licence"), "%s · %s" % [lic, I18n.t(CareerData.LICENCE_NAME[lic])], 0.0))
	right.add_child(_fact(I18n.t("Safety Rating"), "%.2f" % float(c.sr), d_sr, "%.2f"))
	if lic != g.licenceBefore:
		var up: bool = CareerData.LICENCES.find(lic) > CareerData.LICENCES.find(g.licenceBefore)
		right.add_child(MobileKit.tag(I18n.t("Promoted to {lic}!", {"lic": I18n.t(CareerData.LICENCE_NAME[lic])}) if up else I18n.t("Back to {lic}: keep it clean", {"lic": I18n.t(CareerData.LICENCE_NAME[lic])}), MobileKit.BUY if up else MobileKit.HOT, MobileKit.INK if up else Color.WHITE))
	if g.has("ratingAfter"):
		right.add_child(_fact(I18n.t("Driver Rating"), str(int(g.ratingAfter)), float(int(g.ratingAfter) - int(g.get("ratingBefore", 0))), "%.0f"))
	for a: Array in g.get("achievements", []):
		var w := MobileKit.wrap(MobileKit.text("%s · %s" % [I18n.t(a[1]), I18n.t(a[2])], 1.3, Color.WHITE, 700))
		w.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.add_child(MobileKit.panel(MobileKit.row([MobileKit.icon("medal", 2.0, MobileKit.GO), w, MobileKit.text(I18n.t("+{n} XP", {"n": int(a[3])}), 1.3, MobileKit.GO, 800)]), Vector2(1.0, 0.5), Color(1, 1, 1, 0.08), 0.7))
	var cols := MobileKit.row([], 1.0)
	for side: Control in [left, right]:
		var p := MobileKit.panel(MobileKit.list([side]))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(p)
	return cols

static func _fact(name: String, value: String, change: float, form: String = "") -> Control:
	var r := MobileKit.row([MobileKit.trim(MobileKit.text(name, 1.4, MobileKit.SOFT)), MobileKit.text(value, 1.5, Color.WHITE, 800)])
	if form != "":
		var flat := (form % absf(change)).to_float() == 0.0
		r.add_child(MobileKit.text("±0" if flat else ("+" if change > 0.0 else "−") + form % absf(change), 1.35, MobileKit.SOFT if flat else (MobileKit.BUY if change > 0.0 else Color("ff8d86")), 800))
	return r
