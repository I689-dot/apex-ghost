class_name MobileModes
extends RefCounted
## The mobile layout's Game Modes (after RESOURCES/UI-MOBILE-REFERENCE): the categories down the left (Career, Events,
## Online racing, Quick race), the category's cards on the right as photo cards with a title strip and a corner badge.
## Career is the ladder of class cups (Progression.CUPS): a cup opens at a number of trophies; its page lists the races,
## each with its best trophies and a start. Events: the week's featured race (double credits), the championship and
## Time trial. Online racing: create a room, join with a code, host on this device, friends.

static var _cat := "career"

static func show(app: App, cat: String = "") -> void:
	if cat != "":
		_cat = cat
	if locked(_cat) != "":
		_cat = "career"
	app.screen = "m_modes"
	app.back_to = func() -> void: app.show_menu()
	app.set_backdrop("aerial")
	var holder := Control.new()
	UIKit.full(holder)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.01, 0.03, 0.62)
	UIKit.full(shade)
	holder.add_child(shade)
	var top := UIW.top_bar({"title": I18n.t("Game modes"), "back": func() -> void: app.show_menu(),
		"right": [MobileUI.currency("credit", Progression.credits(), func() -> void: MobileHome.open_store(app, "coins")), MobileUI.currency("coin", StoreScreen.coins(), func() -> void: MobileHome.open_store(app, "coins"))]})
	var row := UIW.hbox(18)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var cats := UIW.vbox(6)
	cats.custom_minimum_size = Vector2(210, 0)
	cats.alignment = BoxContainer.ALIGNMENT_CENTER
	for c: Array in [["career", I18n.t("Career")], ["events", I18n.t("Events")], ["online", I18n.t("Online racing")], ["quick", I18n.t("Quick race")]]:
		var b := Button.new()
		var need := locked(str(c[0]))
		b.text = String(c[1]).to_upper()
		if need != "":
			var lk := MobileUI.Icon.make("lock", 20, UIKit.SOFT)
			lk.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
			lk.position = Vector2(-30, -10)
			b.add_child(lk)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(200, 56)
		b.add_theme_font_override("font", UIKit.font(true, 700))
		b.add_theme_font_size_override("font_size", 22)
		var on: bool = c[0] == _cat
		b.add_theme_color_override("font_color", UIKit.TEXT if on else UIKit.SOFT)
		for st: String in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, UIKit.box(Color(1, 1, 1, 0.16 if on else (0.08 if st == "hover" else 0.0)), Color(0, 0, 0, 0), 0, 6, Vector2(16, 6)))
		var k: String = c[0]
		b.pressed.connect(func() -> void:
			if need != "":
				app.toast(need)
				return
			show(app, k))
		cats.add_child(b if not on else UIW.default_focus(b))
	row.add_child(cats)
	var cards := UIW.hbox(12)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# (a phone's screen is about 480 units high: the cards take the height there is; they ran off its bottom)
	cards.custom_minimum_size = Vector2(0, 0 if UIKit.touch() else 430)
	match _cat:
		"events":
			_events(app, cards)
		"online":
			_online(app, cards)
		"quick":
			_quick(app, cards)
		_:
			_career(app, cards)
	var sc := UIW.hscroll(cards)
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(sc)
	var body := UIW.margins(row, 22, 18, 0, 22)
	var scr := UIW.screen(top, body)
	UIKit.full(scr)
	holder.add_child(scr)
	app.set_ui(holder)

## What a category still needs before it opens ("" when open): the references' locked tabs (090), so a new player
## meets the career first. Events after the first trophy, online racing after the first race finished.
static func locked(cat: String) -> String:
	match cat:
		"events":
			return "" if Progression.total_trophies() >= 1 else I18n.t("Events open with your first career trophy.")
		"online":
			return "" if int(CareerData.load_career().races) >= 1 else I18n.t("Online racing opens after your first race.")
	return ""

## A mode card: the photo, the title strip, the line at the bottom, a lock with its condition.
static func _mode_card(title: String, photo: String, sub: String, cb: Callable, lock: String = "", size: Vector2 = Vector2(280, 0)) -> Button:
	var b := MobileUI.card(title, photo, 0.4 if lock != "" else 0.95)
	b.custom_minimum_size = size
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var col := UIW.vbox(4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(fill)
	if sub != "":
		var l := UIKit.label(sub, 16, UIKit.TEXT, false, 500)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(l)
	if lock != "":
		var lr := UIW.hbox(6)
		lr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lr.add_child(MobileUI.badge(lock, Color(UIKit.BAD, 0.9), Color.WHITE, "lock"))
		col.add_child(lr)
	MobileUI.card_body(b).add_child(col)
	if lock == "":
		b.pressed.connect(cb)
	else:
		b.pressed.connect(func() -> void: pass)
	return b

# ---------------------------------------------------------------- career ---

static func _career(app: App, cards: HBoxContainer) -> void:
	for c: Array in Progression.CUPS:
		var id: String = c[0]
		var open := Progression.cup_open(id)
		var b := _cup_card(app, c, open)
		cards.add_child(b)

static func _cup_card(app: App, c: Array, open: bool) -> Button:
	var id: String = c[0]
	var races: Array = c[3]
	var lic: String = c[1]
	var photo := MobileUI.photo(MobileUI.map_of(app, races[0][0]), "aerial")
	var b := MobileUI.card(I18n.t(c[2]), photo, 0.95 if open else 0.35)
	b.custom_minimum_size = Vector2(250, 0)
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var col := UIW.vbox(6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# the class badge, as the references' licence seal
	var seal := CenterContainer.new()
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var s := PanelContainer.new()
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lc := Color(CareerData.LICENCE_COLOUR[lic])
	s.add_theme_stylebox_override("panel", UIKit.box(Color(lc, 0.9), Color.WHITE if open else Color(1, 1, 1, 0.3), 3, 46, Vector2(22, 4)))
	s.add_child(UIKit.label(lic, 58, Color.WHITE, true, 800))
	seal.add_child(s)
	col.add_child(seal)
	col.add_child(UIKit.label(I18n.t(CareerData.LICENCE_NAME[lic]).to_upper() + " · " + I18n.t("{n} races", {"n": races.size()}), 15, UIKit.SOFT, true, 600))
	var tr := UIW.hbox(8)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if open:
		tr.add_child(MobileUI.badge("%d/%d" % [Progression.cup_trophies(id), 3 * races.size()], Color(0, 0, 0, 0.8), MobileUI.GOLD, "star"))
		tr.add_child(MobileUI.badge(I18n.t("{n} PR", {"n": int(Progression.RECOMMENDED_PR.get(id, 0))}), Color(0, 0, 0, 0.8), UIKit.TEXT))
	else:
		tr.add_child(MobileUI.badge(I18n.t("Unlock: {n}", {"n": int(c[4])}), Color(UIKit.BAD, 0.9), Color.WHITE, "lock"))
		tr.add_child(MobileUI.badge("%d" % Progression.total_trophies(), Color(0, 0, 0, 0.8), MobileUI.GOLD, "star"))
	col.add_child(tr)
	col.add_child(_class_tags(id))
	var boss := str(Progression.BOSSES.get(id, ""))
	if boss != "":
		col.add_child(MobileUI.badge(I18n.t("Rival: {n}", {"n": boss}).to_upper(), MobileUI.GOOD_BG if Progression.boss_beaten(id) else Color(MobileUI.PURPLE, 0.9), Color.WHITE))
	MobileUI.card_body(b).add_child(col)
	if open:
		b.pressed.connect(func() -> void: show_cup(app, id))
	else:
		b.pressed.connect(func() -> void: app.toast(I18n.t("Earn {n} stars in the career, or beat the rival of the cup before, to open this cup.", {"n": int(c[4])})))
	return b

## A cup's page: its races as cards (circuit, laps, the AI's level, your best trophies, start).
static func show_cup(app: App, id: String) -> void:
	var c := Progression.cup(id)
	if c.is_empty():
		return
	app.screen = "m_cup"
	app.back_to = func() -> void: show(app, "career")
	var races: Array = c[3]
	app.set_backdrop("grid", races[0][0])
	var holder := Control.new()
	UIKit.full(holder)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.01, 0.03, 0.6)
	UIKit.full(shade)
	holder.add_child(shade)
	# your car's rating (parts included) against the cup's (reference 091)
	var mine := CarStudio.my_car()
	var my_pr := int(Garage.stats(mine).pr) + Garage.upgrade_pr(str(mine.get("id", "")))
	var rec := int(Progression.RECOMMENDED_PR.get(id, 0))
	var right: Array = [_class_tags(id), MobileUI.badge(I18n.t("Recommended {r} PR · yours {m}", {"r": rec, "m": my_pr}), Color(0, 0, 0, 0.7), UIKit.GOOD if my_pr >= rec else UIKit.BAD)]
	if my_pr < rec and Garage.owns(str(mine.get("id", ""))):
		# under the cup's rating: the parts from here (phone polish item 26)
		var up := MobileUI.main_button(I18n.t("Upgrade"), func() -> void: MobileCars.upgrades(app, str(mine.get("id", "")), func() -> void: show_cup(app, id)))
		up.custom_minimum_size = Vector2(150, 44)
		right.append(up)
	right.append(MobileUI.badge("%d/%d" % [Progression.cup_trophies(id), 3 * races.size()], Color(0, 0, 0, 0.7), MobileUI.GOLD, "star"))
	var top := UIW.top_bar({"title": I18n.t(c[2]), "back": func() -> void: show(app, "career"), "right": right})
	var row := UIW.hbox(12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(0, 420)
	var res := Progression.cup_results(id)
	for i in races.size():
		var r: Array = races[i]
		var tr := app.track_entry(r[0])
		var rival := Progression.boss_of(id, i)
		var b := MobileUI.card(I18n.t("Race {n}", {"n": i + 1}) + (" · " + I18n.t("Rival race") if rival != "" else ""), MobileUI.photo(MobileUI.map_of(app, r[0]), "aerial"), 0.95)
		b.custom_minimum_size = Vector2(270, 0)
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var col := UIW.vbox(6)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := Control.new()
		fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(fill)
		var nm := UIKit.label(I18n.t(str(tr.get("name", r[0]))).to_upper(), 22, UIKit.TEXT, true, 700)
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(nm)
		col.add_child(UIKit.label(I18n.t("{l} laps · {b} rivals · AI {d}%", {"l": r[1], "b": r[2], "d": roundi(float(r[3]) * 100.0)}), 15, UIKit.SOFT, true, 600))
		if rival != "":
			col.add_child(MobileUI.badge(I18n.t("Beat {n}", {"n": rival}).to_upper(), UIKit.GOOD if Progression.boss_beaten(id) else Color(MobileUI.PURPLE, 0.95), Color.WHITE))
		col.add_child(MobileUI.stars(int(res[i]), 3, 24))
		var idx := i
		var go := MobileUI.race_button(I18n.t("Start"), func() -> void: start_cup_race(app, id, idx))
		go.custom_minimum_size = Vector2(0, 50)
		go.add_theme_font_size_override("font_size", 24)
		col.add_child(go)
		MobileUI.card_body(b).add_child(col)
		b.pressed.connect(func() -> void: start_cup_race(app, id, idx))
		row.add_child(b)
	var sc := UIW.hscroll(row)
	var body := UIW.vbox(10)
	var objs := UIW.hbox(18)
	for k in Progression.STAR_TEXT.size():
		var o := UIW.hbox(6)
		o.add_child(MobileUI.stars(k + 1, k + 1, 18))
		o.add_child(UIKit.label(I18n.t(Progression.STAR_TEXT[k]), 16, UIKit.SOFT, true, 600))
		objs.add_child(o)
	body.add_child(objs)
	body.add_child(_prize_row(id))
	if Progression.BOSSES.has(id):
		body.add_child(UIW.muted(I18n.t("Beat {n} in the last race to open the next cup at once. Your best result of each race counts.", {"n": Progression.BOSSES[id]}), 15))
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(sc)
	var scr := UIW.screen(top, UIW.margins(body, 22, 14, 0, 22))
	UIKit.full(scr)
	holder.add_child(scr)
	app.set_ui(holder)

## A circuit not on the phone yet (a track pack: Packs): its size, DOWNLOAD with a progress bar, then `then` (the
## race). Before, a toast pointed at Settings › Gameplay › Interface and the race did not start (found on the Pixel
## 10a, 2026-11-24: the Rookie Cup's Silverstone race).
static func offer_download(app: App, layout_id: String, then: Callable) -> void:
	var pid := Packs.pack_of(layout_id)
	var m := UIW.modal(app.overlay_layer, 560)
	var b: VBoxContainer = m.body
	var name := I18n.t(str(app.track_entry(layout_id).get("name", layout_id)))
	UIW.modal_head(b, I18n.t("Download the circuit"), func() -> void: Packs.cancel(pid); m.root.queue_free(), name)
	var info := UIKit.label("", 17, UIKit.SOFT)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_child(info)
	var bar := MobileUI.bar(0.0, MobileUI.TEAL, 8)
	b.add_child(bar)
	var go := MobileUI.main_button(I18n.t("Download"), Callable())
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.add_child(go)
	var show := func() -> void:
		if not is_instance_valid(info):
			return
		var job: Dictionary = Packs.jobs.get(pid, {})
		var mb := Packs.size_mb(pid)
		if Packs.present(pid):
			m.root.queue_free()
			then.call()
			return
		if not job.is_empty() and str(job.get("error", "")) == "":
			var frac := float(job.done) / maxf(1.0, float(job.total))
			info.text = I18n.t("Downloading… {d} of {t} MB", {"d": roundi(float(job.done) / 1e6), "t": roundi(mb)})
			(bar.get_child(0) as Control).anchor_right = clampf(frac, 0.0, 1.0)
			go.disabled = true
		elif mb > 0.0:
			info.text = (str(job.get("error", "")) + "\n" if not job.is_empty() else "") + I18n.t("{n} needs a download of {mb} MB, once. Wi-Fi is best.", {"n": name, "mb": roundi(mb)})
			go.disabled = false
		else:
			info.text = I18n.t("Looking for the download… (no connection: try again online)")
			go.disabled = true
	go.pressed.connect(func() -> void: Packs.download(pid); show.call())
	var on_change := func(id: String) -> void: if id == pid: show.call()
	Packs.changed.connect(on_change)
	m.root.tree_exited.connect(func() -> void: Packs.changed.disconnect(on_change))
	Packs.refresh()
	show.call()

## A cup race: a solo room on its circuit, a short qualifying, the race over its laps against its rivals at its AI level;
## the results score it (Progression.score_event).
## `met`: the rival's introduction seen (it comes before their race).
static func start_cup_race(app: App, cup_id: String, race: int, met: bool = false) -> void:
	# the cup's car classes: your car, else one of yours that fits, a trial, or the Cars screen
	if not Progression.car_fits(cup_id, str(CarStudio.my_car().get("id", ""))):
		_class_prompt(app, cup_id, race)
		return
	if not met and Progression.boss_of(cup_id, race) != "":
		MobileHome.rival_card(app, cup_id, false, func() -> void: start_cup_race(app, cup_id, race, true))
		return
	var r: Array = Progression.cup(cup_id)[3][race]
	if not Packs.ready_for(str(r[0])):
		offer_download(app, str(r[0]), func() -> void: start_cup_race(app, cup_id, race))
		return
	Progression.set_event(cup_id, race)
	Progression.data().event.difficulty = Settings.data.ai.difficulty
	Settings.data.ai.difficulty = float(r[3])
	await _solo(app, str(r[0]), int(r[1]), int(r[2]), 2, Progression.boss_of(cup_id, race))

## What a cup gives (phone polish item 27): its trophies' credits, the completion prize, the all-stars blueprints; a
## tick on a prize given.
static func _prize_row(id: String) -> Control:
	var row := UIW.hbox(22)
	var items: Array = [
		["credit", I18n.t("Up to {n} credits from stars", {"n": StoreScreen.fmt(Progression.cup_max_credits(id))}), false],
		["chest", I18n.t("Every race with a star: {n} credits", {"n": StoreScreen.fmt(int(Progression.CUP_PRIZE[id][0]))}), Progression.cup_prize_given(id, "done")],
		["blueprint", I18n.t("Every race with three: {n} blueprints", {"n": int(Progression.CUP_PRIZE[id][1])}), Progression.cup_prize_given(id, "full")],
	]
	for it: Array in items:
		var h := UIW.hbox(8)
		h.add_child(MobileUI.Icon.make(it[0], 30, Color.WHITE if not it[2] else Color(1, 1, 1, 0.4)))
		h.add_child(UIKit.label(it[1], 16, UIKit.TEXT if not it[2] else UIKit.DIM, true, 600))
		if it[2]:
			h.add_child(MobileUI.Icon.make("check", 20, UIKit.GOOD))
		row.add_child(h)
	return row

## The rarities a cup takes, as the cars' rarity badges ("Any car" for none).
static func _class_tags(cup_id: String) -> Control:
	var row := UIW.hbox(6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cls := Progression.cup_classes(cup_id)
	if cls.is_empty():
		row.add_child(MobileUI.badge(I18n.t("Any car").to_upper(), Color(0, 0, 0, 0.8), UIKit.TEXT))
	for r: String in cls:
		row.add_child(MobileUI.badge(I18n.t(Garage.RARITY_NAME[r]).to_upper(), Garage.RARITY_COLOUR[r], Color.WHITE))
	return row

## A cup race asked for with a car outside the cup's classes: one of yours that fits, else one race on trial in one
## that does (an ad, as the Cars screen's "Try it"), or the Cars screen.
static func _class_prompt(app: App, cup_id: String, race: int) -> void:
	var m := UIW.modal(app.overlay_layer, 640)
	var b: VBoxContainer = m.body
	var c := Progression.cup(cup_id)
	UIW.modal_head(b, I18n.t("Car class"), func() -> void: m.root.queue_free(), I18n.t(c[2]))
	var mine := CarStudio.my_car()
	b.add_child(UIKit.label(I18n.t("This cup is raced in these cars:"), 18, UIKit.SOFT, true, 600))
	b.add_child(_class_tags(cup_id))
	b.add_child(UIKit.label(I18n.t("Your {car} is {r}.", {"car": str(mine.get("name", "")), "r": I18n.t(Garage.RARITY_NAME[Garage.rarity(str(mine.get("id", "")))])}), 17, UIKit.TEXT, true, 600))
	var fits: Array = CarsDb.selectable().filter(func(car: Dictionary) -> bool: return Progression.car_fits(cup_id, car.id))
	var owned: Array = fits.filter(func(car: Dictionary) -> bool: return Garage.owns(car.id))
	if not owned.is_empty():
		b.add_child(UIKit.label(I18n.t("Race it in one of yours:"), 16, UIKit.SOFT, true, 600))
		for car: Dictionary in owned:
			var cid: String = car.id
			var row := UIW.hbox(10)
			var pick := MobileUI.main_button(str(car.name).to_upper(), func() -> void:
				m.root.queue_free()
				Settings.data.lastCar = cid
				Settings.save()
				start_cup_race(app, cup_id, race))
			pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(pick)
			row.add_child(MobileUI.rarity_tag(cid))
			b.add_child(row)
	elif not fits.is_empty():
		# none of yours: the first that fits, for this race
		var t: Dictionary = fits[0]
		var tid: String = t.id
		b.add_child(MobileUI.buy_button(I18n.t("Try the {car} · one race", {"car": str(t.name)}), "", "tv", func() -> void:
			m.root.queue_free()
			MobileAds.rewarded(app, I18n.t("One race in the {car}", {"car": str(t.name)}), func(ok: bool) -> void:
				if ok:
					Garage.try_car(tid)
					start_cup_race(app, cup_id, race))))
	var cars := UIKit.button(I18n.t("Open the cars"), func() -> void:
		m.root.queue_free()
		MobileCars.show(app, str(fits[0].id) if not fits.is_empty() else ""))
	cars.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.add_child(cars)

## The week's featured race: a circuit by the week of the year, double credits from its trophies.
static func weekly(app: App) -> Dictionary:
	var ids: Array = app.track_index.filter(func(t: Dictionary) -> bool: return t.id != "nurburgring_24h").map(func(t: Dictionary) -> String: return t.id)
	if ids.is_empty():
		ids = ["spa"]
	var week := int(Time.get_unix_time_from_system() / (7 * 86400.0))
	var tid: String = ids[week % ids.size()]
	var left := int((week + 1) * 7 * 86400 - Time.get_unix_time_from_system())
	return {"track": tid, "name": I18n.t("{track} sprint", {"track": I18n.t(str(app.track_entry(tid).get("name", tid)))}), "left_s": left, "laps": 4, "bots": 11}

static func _solo(app: App, track: String, laps: int, bots: int, quali_min: int, boss: String = "") -> void:
	app.set_ui(Control.new())
	var err := await app.join(LocalRoom.create(), MobileHome.nick())
	if err != "":
		Progression.clear_event()
		app.show_menu(err)
		return
	app.send({"t": "setConditions", "trackId": track})
	app.send({"t": "setPractice", "minutes": 0})
	app.send({"t": "setSession", "minutes": quali_min})
	app.send({"t": "setRaceMinutes", "minutes": 0})
	app.send({"t": "setRaceLaps", "laps": laps})
	for i in bots:
		# the cup's rival, by name, first (SessionBots makes them the fastest)
		app.send({"t": "addBot", "nick": boss} if i == 0 and boss != "" else {"t": "addBot"})

# ---------------------------------------------------------------- events ---

static func _events(app: App, cards: HBoxContainer) -> void:
	var w := weekly(app)
	cards.add_child(_mode_card(I18n.t("Featured event") + " · " + Progression.fmt_left(w.left_s), MobileUI.photo(MobileUI.map_of(app, w.track), "pole"),
		str(w.name) + " · " + I18n.t("double credits"), func() -> void:
			Progression.set_event("weekly", 0)
			Progression.data().event.difficulty = Settings.data.ai.difficulty
			await _solo(app, w.track, int(w.laps), int(w.bots), 2)))
	var champ: Variant = Championship.load_saved()
	cards.add_child(_mode_card(I18n.t("Championship"), "res://assets/ui/photo_aerial_spa.webp",
		I18n.t("Round {n} of {m}", {"n": champ.done + 1, "m": champ.rounds.size()}) if champ != null else I18n.t("A season on every circuit, F1 points"),
		func() -> void: ChampionshipUI.open(app, func() -> String: return MobileHome.nick())))
	cards.add_child(_mode_card(I18n.t("Time trial"), "res://assets/ui/photo_straight.webp", I18n.t("Alone on track, 10 minutes: clean laps in a row count"), func() -> void:
		app.set_ui(Control.new())
		var err := await app.join(LocalRoom.create(), MobileHome.nick())
		if err != "":
			app.show_menu(err)
			return
		app.send({"t": "setPractice", "minutes": 0})
		app.send({"t": "setSession", "minutes": 10})
		app.send({"t": "setRaceLaps", "laps": 0})
		app.send({"t": "setRaceMinutes", "minutes": 0})
		app.send({"t": "setRules", "rules": {"cleanStreak": true}})))

# ---------------------------------------------------------------- online ---

static func _online(app: App, cards: HBoxContainer) -> void:
	var online: bool = Account.account() != null or Account.accounts_enabled() == false
	var lock := "" if online else I18n.t("Sign in")
	cards.add_child(_mode_card(I18n.t("Create room"), "res://assets/ui/photo_grid.webp", I18n.t("Your lobby: invite friends with the code"), func() -> void:
		app.set_ui(Control.new())
		var c := await Connection.create_room()
		if c == "":
			app.show_menu(JsonHttp.unreachable())
			return
		var err := await app.join(c, MobileHome.nick())
		if err != "":
			app.show_menu(err), lock))
	cards.add_child(_mode_card(I18n.t("Join room"), "res://assets/ui/photo_pole_zandvoort.webp", I18n.t("A code from a friend"), func() -> void: _join_dialog(app), lock))
	cards.add_child(_mode_card(I18n.t("Host on this device"), "res://assets/ui/photo_hero.webp", I18n.t("Friends nearby join your phone's race"), func() -> void:
		app.set_ui(Control.new())
		var r: Dictionary = await P2p.host_race()
		if r.has("error"):
			app.show_menu(r.error)
			return
		var err := await app.join(r.code, MobileHome.nick())
		if err != "":
			app.show_menu(err)))
	cards.add_child(_mode_card(I18n.t("Friends"), "res://assets/ui/photo_aerial.webp", I18n.t("Your friends, their invitations, where they race"), func() -> void: app.show_classic_menu("friends"), lock))

static func _join_dialog(app: App) -> void:
	var m := UIW.modal(app.overlay_layer, 460)
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Join room"), func() -> void: m.root.queue_free())
	var code := LineEdit.new()
	code.max_length = 7
	code.placeholder_text = I18n.t("ROOM CODE")
	code.custom_minimum_size = Vector2(0, 56)
	code.add_theme_font_size_override("font_size", 26)
	b.add_child(code)
	var msg := UIKit.label("", 15, UIKit.BAD)
	b.add_child(msg)
	var go := func() -> void:
		var c := Validation.normalize_room_code(code.text)
		if c == "":
			msg.text = I18n.t("Enter the 5-character room code.")
			return
		m.root.queue_free()
		app.set_ui(Control.new())
		var err := await app.join_code(c, MobileHome.nick())
		if err != "":
			app.show_menu(err)
	code.text_submitted.connect(func(_t: String) -> void: go.call())
	var j := UIKit.button(I18n.t("Join"), go, true)
	j.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.add_child(j)
	code.grab_focus.call_deferred()

# ----------------------------------------------------------------- quick ---

static func _quick(app: App, cards: HBoxContainer) -> void:
	cards.add_child(_mode_card(I18n.t("Quick race"), "res://assets/ui/photo_hero_spa.webp", I18n.t("Any circuit, your settings, the AI"), func() -> void:
		app.set_ui(Control.new())
		var err := await app.join(LocalRoom.create(), MobileHome.nick())
		if err != "":
			app.show_menu(err)))
	for t: Dictionary in app.track_index:
		var id: String = t.id
		cards.add_child(_mode_card(I18n.t(str(t.name)), MobileUI.photo(str(t.get("map", "")), "aerial"), I18n.t("{km} km · 3 laps", {"km": "%.1f" % (float(t.length) / 1000.0)}), func() -> void:
			if not Packs.ready_for(id):
				offer_download(app, id, func() -> void: _solo(app, id, 3, 9, 2))
				return
			await _solo(app, id, 3, 9, 2), "", Vector2(240, 0)))
