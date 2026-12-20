class_name MobileModes
extends RefCounted
## The phone's way into a race (the user, 2026-12-20: the approved prototype's menu): the Race page's four photo tiles
## (career, quick race, online, events), the events (the week's featured race with double credits, the championship, the
## time trial) and online (create a room, join by a code, host on this phone, friends: what the server offers). The
## career is MobileCareer's, a quick race goes straight to its setup (MobileRaceSetup), the championship is
## MobileChampionship's. Also what starts a cup race: its car class, its rival, its download.

## The page of a category: "" the four tiles, "career", "events", "online" or "quick" (the race setup).
static func show(app: App, cat: String = "") -> void:
	var need := locked(cat)
	if need != "":
		app.toast(need)
		cat = ""
	match cat:
		"career":
			MobileCareer.show(app)
		"events":
			_events(app)
		"online":
			_online(app)
		"quick":
			quick(app)
		_:
			_modes(app)

## What a category still needs before it opens ("" when open): the references' locked tabs (090), so a new player
## meets the career first. Events after the first trophy, online racing after the first race finished.
static func locked(cat: String) -> String:
	match cat:
		"events":
			return "" if Progression.total_trophies() >= 1 else I18n.t("Events open with your first career trophy.")
		"online":
			return "" if int(CareerData.load_career().races) >= 1 else I18n.t("Online racing opens after your first race.")
	return ""

# ----------------------------------------------------------------- tiles ---

const TILE_SHADE := [[0.0, 0.92], [0.16, 0.8], [0.46, 0.0]]
## The photo of the row's first tile is this much wider than the others.
const WIDE := 1.55

## A page of photo tiles: the bar with its name, the tiles side by side under it.
static func _tiles_page(app: App, id: String, word: String, name: String, back: Callable, tiles: Array) -> void:
	app.screen = id
	app.back_to = back
	var p := MobileKit.page(app)
	MobileStage.show_flat(app, word)
	MobileKit.top_bar(app, p, name, back)
	var row := MobileKit.hbox(1.0)
	for i in tiles.size():
		var t: Control = tiles[i]
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.size_flags_stretch_ratio = WIDE if i == 0 else 1.0
		row.add_child(MobileKit.enter(t, "b", i * 0.04))
	MobileKit.inset(p, row, MobileKit.PAD, MobileKit.TOP, MobileKit.PAD, 1.6)
	app.set_ui(p)

## The room for the words of a tile in a row of `n`: the first one is WIDE.
static func _tile_width(n: int, first: bool) -> float:
	return (MobileKit.screen.x - 2.0 * MobileKit.PAD - (n - 1)) / (WIDE + n - 1) * (WIDE if first else 1.0) - 3.2

## opts: photo, focus, sub (a line under the name), extra (a Control under it), tag ([words, icon, colour]), lock (what
## it still needs: a press says it), big; width: the room for its words (rem), _tile_width's.
static func _tile(app: App, title: String, cb: Callable, opts: Dictionary) -> MobileKit.Tap:
	var lock := str(opts.get("lock", ""))
	var c := MobileKit.vbox(-0.3)
	if lock != "":
		c.add_child(MobileKit.tag(I18n.t("Locked"), MobileKit.INK, Color.WHITE, "lock-simple"))
	elif opts.has("tag"):
		var t: Array = opts.tag
		c.add_child(MobileKit.tag(t[0], t[2], MobileKit.on(t[2]), t[1]))
	c.add_child(MobileKit.gap())
	# (on one line when that leaves it readable, else as big as its longest word lets it)
	var big := 3.6 if opts.get("big", false) else 2.6
	var size := MobileKit.fit(title, big, opts.width)
	if size < big * 0.75:
		for word in title.split(" "):
			big = MobileKit.fit(word, big, opts.width)
		size = big
	c.add_child(MobileKit.wrap(MobileKit.title(title, size)))
	var sub := lock if lock != "" else str(opts.get("sub", ""))
	if sub != "":
		c.add_child(MobileKit.wrap(MobileKit.text(sub, 1.3, Color("dfe2e8"), 500)))
	if opts.has("extra") and lock == "":
		c.add_child(opts.extra)
	var b := MobileKit.card(c, (func() -> void: app.toast(lock)) if lock != "" else cb, {"photo": opts.photo, "focus": opts.get("focus", Vector2(0.5, 0.5)),
		"shade": TILE_SHADE, "pad": Vector2(1.5, 1.3)})
	if lock != "":
		(b.body.get_child(0).get_child(0) as Control).self_modulate = Color.WHITE
		for ph: Node in b.body.get_child(0).get_child(0).get_children():
			if ph is MobileKit.Cover:
				(ph as Control).modulate = Color(0.45, 0.46, 0.5)
	b.tooltip_text = title
	return b

static func _modes(app: App) -> void:
	MobileKit.measure(app)
	var wide := _tile_width(4, true)
	var narrow := _tile_width(4, false)
	var nx := Progression.next_race()
	var cup := Progression.cup(nx[0])
	var most := 3 * (cup[3] as Array).size()
	var got := Progression.cup_trophies(nx[0])
	var stars := MobileKit.row([MobileKit.bar(got / float(most), MobileKit.GO), MobileKit.row([MobileKit.icon("star", 1.5, MobileKit.GO), MobileKit.text("%d / %d" % [got, most], 1.4, Color.WHITE, 800)], 0.4)], 1.0)
	var w := weekly(app)
	_tiles_page(app, "m_modes", I18n.t("RACE"), I18n.t("Race"), func() -> void: app.show_menu(), [
		UIW.default_focus(_tile(app, I18n.t("Career"), func() -> void: show(app, "career"), {"photo": "modo_career", "big": true, "width": wide,
			"sub": I18n.t("{cup}, race {n} of {m}", {"cup": I18n.t(cup[2]), "n": int(nx[1]) + 1, "m": (cup[3] as Array).size()}), "extra": MobileKit.pad(stars, 0.0, 0.8, 0.0, 0.0)})),
		_tile(app, I18n.t("Quick race"), func() -> void: show(app, "quick"), {"width": narrow, "photo": "modo_quick", "focus": Vector2(0.54, 0.5), "sub": I18n.t("Any circuit, any weather")}),
		_tile(app, I18n.t("Online"), func() -> void: show(app, "online"), {"width": narrow, "photo": "modo_online", "sub": I18n.t("12 drivers, equal cars"), "lock": locked("online")}),
		_tile(app, I18n.t("Events"), func() -> void: show(app, "events"), {"width": narrow, "photo": "modo_events", "tag": [Progression.fmt_left(w.left_s), "timer", MobileKit.INK], "lock": locked("events"),
			"sub": I18n.t("{track} sprint", {"track": short_name(app, w.track)}) + ", " + I18n.t("double credits")})])

# ---------------------------------------------------------------- career ---

## A cup's page: its races, its rival, its prizes (MobileCareer).
static func show_cup(app: App, id: String) -> void:
	if not Progression.cup(id).is_empty():
		MobileCareer.show(app, id)

## A circuit not on the phone yet (a track pack: Packs): its size, DOWNLOAD with a progress bar, then `then` (the
## race). Before, a toast pointed at Settings › Gameplay › Interface and the race did not start (found on the Pixel
## 10a, 2026-11-24: the Rookie Cup's Silverstone race). Closing it stops the download.
static func offer_download(app: App, layout_id: String, then: Callable) -> void:
	var pid := Packs.pack_of(layout_id)
	var name := short_name(app, layout_id)
	var m := MobileKit.modal(app, I18n.t("Download the circuit"), func() -> void: Packs.cancel(pid), 50.0)
	var b: VBoxContainer = m.body
	var face := MobileKit.vbox(0.1)
	face.add_child(MobileKit.gap())
	face.add_child(MobileKit.title(name, 2.8))
	face.add_child(MobileKit.text(MobileCircuit.place_of(app, layout_id), 1.3, Color("dfe2e8"), 500))
	b.add_child(MobileKit.card_face(face, {"photo": MobileKit.circuit(layout_id), "focus": Vector2(0.5, 0.6), "h": 13.0, "shade": [[0.0, 0.9], [0.5, 0.0]]}))
	var info := MobileKit.wrap(MobileKit.text("", 1.5, MobileKit.SOFT))
	info.custom_minimum_size.y = MobileKit.r(4.0)
	b.add_child(info)
	var bar := MobileKit.bar(0.0, MobileKit.GO, 0.8)
	b.add_child(bar)
	var go := MobileKit.btn(I18n.t("Download"), "go", func() -> void: Packs.download(pid), {"w": 18.0, "h": 5.0, "size": 1.8})
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.add_child(go)
	var update := func() -> void:
		if not is_instance_valid(info):
			return
		var job: Dictionary = Packs.jobs.get(pid, {})
		var mb := Packs.size_mb(pid)
		if Packs.present(pid):
			m.root.queue_free()
			then.call()
			return
		if not job.is_empty() and str(job.get("error", "")) == "":
			info.text = I18n.t("Downloading… {d} of {t} MB", {"d": roundi(float(job.done) / 1e6), "t": roundi(mb)})
			MobileKit.wake()
			bar.create_tween().tween_property(bar.get_child(0), "anchor_right", clampf(float(job.done) / maxf(1.0, float(job.total)), 0.0, 1.0), 0.2)
			go.disabled = true
		elif mb > 0.0:
			info.text = (str(job.get("error", "")) + "\n" if not job.is_empty() else "") + I18n.t("{n} needs a download of {mb} MB, once. Wi-Fi is best.", {"n": name, "mb": roundi(mb)})
			go.disabled = false
		else:
			info.text = I18n.t("Looking for the download… (no connection: try again online)")
			go.disabled = true
	go.pressed.connect(update)
	var on_change := func(id: String) -> void: if id == pid: update.call()
	Packs.changed.connect(on_change)
	m.root.tree_exited.connect(func() -> void: Packs.changed.disconnect(on_change))
	Packs.refresh()
	update.call()
	UIW.default_focus(go)
	UIW.focus_first.call_deferred(b)

## A cup race: a solo room on its circuit, a short qualifying, the race over its laps against its rivals at its AI level;
## the results score it (Progression.score_event).
## `met`: the rival's introduction seen (it comes before their race).
static func start_cup_race(app: App, cup_id: String, race: int, met: bool = false) -> void:
	# the cup's car classes: your car, else one of yours that fits, a trial, or the garage
	if not Progression.car_fits(cup_id, str(CarStudio.my_car().get("id", ""))):
		_class_prompt(app, cup_id, race)
		return
	if not met and Progression.boss_of(cup_id, race) != "":
		MobileHome.rival_card(app, cup_id, false, func() -> void: start_cup_race(app, cup_id, race, true))
		return
	var r: Array = Progression.cup(cup_id)[3][race]
	if not Packs.ready_for(str(r[0])):
		offer_download(app, str(r[0]), func() -> void: start_cup_race(app, cup_id, race, true))
		return
	Progression.set_event(cup_id, race)
	Progression.data().event.difficulty = Settings.data.ai.difficulty
	Settings.data.ai.difficulty = float(r[3])
	await _solo(app, str(r[0]), int(r[1]), int(r[2]), 2, Progression.boss_of(cup_id, race))

## The rarities a cup takes, as the cars' rarity tags ("Any car" for none).
static func class_tags(cup_id: String) -> Control:
	var row := MobileKit.hbox(0.5)
	var cls := Progression.cup_classes(cup_id)
	if cls.is_empty():
		row.add_child(MobileKit.tag(I18n.t("Any car")))
	for r: String in cls:
		row.add_child(MobileKit.tag(I18n.t(Garage.RARITY_NAME[r]), MobileKit.RARITY[r]))
	return row

## A cup race asked for with a car outside the cup's classes: one of yours that fits, else one race on trial in one
## that does (an ad, as the garage's "Try"), or the garage.
static func _class_prompt(app: App, cup_id: String, race: int) -> void:
	var m := MobileKit.modal(app, I18n.t("Car class"), Callable(), 58.0)
	var b: VBoxContainer = m.body
	var mine := CarStudio.my_car()
	b.add_theme_constant_override("separation", roundi(MobileKit.r(0.8)))
	b.add_child(MobileKit.row([MobileKit.text(I18n.t("{cup} is raced in these cars:", {"cup": I18n.t(Progression.cup(cup_id)[2])}), 1.5, MobileKit.SOFT), class_tags(cup_id)], 1.0))
	if not mine.is_empty():
		b.add_child(MobileKit.wrap(MobileKit.text(I18n.t("Your {car} is {r}.", {"car": str(mine.get("name", "")), "r": I18n.t(Garage.RARITY_NAME[Garage.rarity(str(mine.get("id", "")))])}), 1.5)))
	var fits: Array = CarsDb.selectable().filter(func(car: Dictionary) -> bool: return Progression.car_fits(cup_id, car.id))
	var owned: Array = fits.filter(func(car: Dictionary) -> bool: return Garage.owns(car.id))
	var acts := MobileKit.hbox(1.0)
	acts.add_child(MobileKit.btn(I18n.t("Open the garage"), "dark", func() -> void:
		m.root.queue_free()
		MobileCars.show(app, str(fits[0].id) if not fits.is_empty() else ""), {"icon": "car-profile"}))
	acts.add_child(MobileKit.gap())
	if not owned.is_empty():
		b.add_child(MobileKit.text(I18n.t("Race it in one of yours:"), 1.5, MobileKit.SOFT))
		b.add_child(car_strip(owned, func(cid: String) -> void:
			m.root.queue_free()
			Garage.drive(cid)
			start_cup_race(app, cup_id, race)))
	elif not fits.is_empty():
		# none of yours: the first that fits, for this race
		var t: Dictionary = fits[0]
		var tid: String = t.id
		b.add_child(car_strip([t], Callable()))
		acts.add_child(UIW.default_focus(MobileKit.btn(I18n.t("Try it for one race"), "go", func() -> void:
			m.root.queue_free()
			MobileAds.rewarded(app, I18n.t("One race in the {car}", {"car": str(t.name)}), func(ok: bool) -> void:
				if ok:
					Garage.try_car(tid)
					start_cup_race(app, cup_id, race)), {"icon": "video"})))
	b.add_child(acts)
	UIW.focus_first.call_deferred(b)

## Cars side by side as cards (picture in your paint, name, rarity, rating); `pick` gets the id of the one pressed, or
## nothing to press.
static func car_strip(cars: Array, pick: Callable, current: String = "") -> Control:
	var cards: Array = []
	for car: Dictionary in cars:
		var id: String = car.id
		var c := MobileKit.vbox(0.3)
		c.add_child(MobileKit.row([MobileKit.rarity_tag(id), MobileKit.gap(), MobileKit.text(I18n.t("{n} PR", {"n": MobileKit.rating(id)}), 1.25, Color.WHITE, 800)]))
		var pic := CarStudio.picture_rect(car, CarStudio.livery_of(id), Vector2.ZERO)
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.custom_minimum_size.y = MobileKit.r(5.6)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c.add_child(pic)
		c.add_child(MobileKit.trim(MobileKit.text(str(car.name).trim_prefix(str(car.get("manufacturer", ""))).strip_edges(), 1.35, Color.WHITE, 700)))
		var opts := {"w": 17.0, "h": 11.4, "color": Color("2b2e37"), "pad": Vector2(1.1, 1.0), "radius": 1.0}
		if id == current:
			opts.edge = Color.WHITE
		cards.append(MobileKit.card(c, pick.bind(id) if pick.is_valid() else Callable(), opts))
	var s := MobileKit.strip(cards)
	s.custom_minimum_size.y = MobileKit.r(11.4)
	s.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return s

static func short_name(app: App, id: String) -> String:
	return MobileCircuit.name_of(app, id)

## The week's featured race: a circuit by the week of the year, double credits from its trophies.
static func weekly(app: App) -> Dictionary:
	var ids: Array = app.track_index.filter(func(t: Dictionary) -> bool: return t.id != "nurburgring_24h").map(func(t: Dictionary) -> String: return t.id)
	if ids.is_empty():
		ids = ["spa"]
	var week := int(Time.get_unix_time_from_system() / (7 * 86400.0))
	var tid: String = ids[week % ids.size()]
	var left := int((week + 1) * 7 * 86400 - Time.get_unix_time_from_system())
	return {"track": tid, "name": I18n.t("{track} sprint", {"track": I18n.t(str(app.track_entry(tid).get("name", tid)))}), "left_s": left, "laps": 4, "bots": 11}

## While a room is made or reached: the last page leaves at once under these words (the press is answered before the
## work starts). `online`: it can take seconds; back goes home, and what comes later finds the page gone (waiting()).
static func wait_page(app: App, words: String, online: bool = false) -> void:
	app.screen = "m_wait"
	app.back_to = (func() -> void: app.show_menu()) if online else func() -> void: pass
	var p := MobileKit.page(app)
	var c := MobileKit.panel(MobileKit.row([MobileKit.icon("steering-wheel", 2.4, MobileKit.GO), MobileKit.text(words, 1.6, Color.WHITE, 700)], 1.0), Vector2(1.8, 1.2))
	c.set_anchors_preset(Control.PRESET_CENTER)
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	c.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.add_child(MobileKit.enter(c, "in", 0.12))
	app.set_ui(p)
	await app.get_tree().process_frame
	await app.get_tree().process_frame

static func waiting(app: App) -> bool:
	return app.screen == "m_wait"

## A cup's or the week's race that is not raced after all: nothing left to score, the AI back at your own level.
static func drop_event() -> void:
	var ev: Dictionary = Progression.data().event
	if ev.has("difficulty"):
		Settings.data.ai.difficulty = float(ev.difficulty)
	if not ev.is_empty():
		Progression.clear_event()

## A room alone with the AI, set up: the race setup shows it (App.render_lobby, MobileRaceSetup).
static func _solo(app: App, track: String, laps: int, bots: int, quali_min: int, boss: String = "") -> void:
	await wait_page(app, I18n.t("Getting the grid ready"))
	var err := await app.join(LocalRoom.create(), MobileHome.nick())
	if err != "":
		drop_event()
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

# ----------------------------------------------------------------- quick ---

## A quick race: its setup, on the circuit of the last one this run.
static var _quick_track := ""

static func quick(app: App, track: String = "") -> void:
	# a quick race is no cup's: a career race left unfinished stays recorded as the event until then (seen on the
	# phone, 2026-12-06: a quick race showed the Rookie Cup's fixed rules, and its result would have scored there)
	drop_event()
	if track != "":
		_quick_track = track
	var ids := app.track_index.map(func(t: Dictionary) -> String: return t.id)
	await _solo(app, _quick_track if ids.has(_quick_track) else str(ids[0]), 3, 9, 2)

# ---------------------------------------------------------------- events ---

## The week's featured race, for double credits.
static func start_weekly(app: App) -> void:
	var w := weekly(app)
	if not Packs.ready_for(w.track):
		offer_download(app, w.track, func() -> void: start_weekly(app))
		return
	Progression.set_event("weekly", 0)
	Progression.data().event.difficulty = Settings.data.ai.difficulty
	await _solo(app, w.track, int(w.laps), int(w.bots), 2)

static func _events(app: App) -> void:
	MobileKit.measure(app)
	var wide := _tile_width(3, true)
	var narrow := _tile_width(3, false)
	var w := weekly(app)
	var id := MobileKit.circuit(w.track)
	var champ: Variant = Championship.load_saved()
	_tiles_page(app, "m_events", I18n.t("EVENTS"), I18n.t("Events"), func() -> void: show(app), [
		UIW.default_focus(_tile(app, I18n.t("{track} sprint", {"track": short_name(app, w.track)}), func() -> void: start_weekly(app), {"photo": id, "big": true, "width": wide,
			"focus": Vector2(float(MobileKit.FOCUS.get(id.trim_prefix("c_"), 0.5)), 0.5), "tag": [Progression.fmt_left(w.left_s), "timer", MobileKit.INK],
			"sub": I18n.t("{n} laps, {b} rivals", {"n": int(w.laps), "b": int(w.bots)}),
			"extra": MobileKit.pad(MobileKit.row([MobileKit.icon("coins", 1.7, MobileKit.GO), MobileKit.text(I18n.t("Double credits"), 1.5, MobileKit.GO, 800)], 0.5), 0.0, 0.6, 0.0, 0.0)})),
		_tile(app, I18n.t("Championship"), func() -> void: MobileChampionship.show(app), {"width": narrow, "photo": "splash", "focus": Vector2(0.56, 0.5),
			"sub": I18n.t("Round {n} of {m}", {"n": champ.done + 1, "m": champ.rounds.size()}) if champ != null else I18n.t("A season on every circuit, points for the top ten")}),
		_tile(app, I18n.t("Time trial"), func() -> void: time_trial(app), {"width": narrow, "photo": "c_suzuka", "focus": Vector2(0.53, 0.5), "sub": I18n.t("Alone on track, 10 minutes: clean laps in a row count")})])

static func time_trial(app: App) -> void:
	await wait_page(app, I18n.t("Getting the grid ready"))
	var err := await app.join(LocalRoom.create(), MobileHome.nick())
	if err != "":
		app.show_menu(err)
		return
	app.send({"t": "setPractice", "minutes": 0})
	app.send({"t": "setSession", "minutes": 10})
	app.send({"t": "setRaceLaps", "laps": 0})
	app.send({"t": "setRaceMinutes", "minutes": 0})
	app.send({"t": "setRules", "rules": {"cleanStreak": true}})

# ---------------------------------------------------------------- online ---

static func _online(app: App) -> void:
	MobileKit.measure(app)
	var wide := _tile_width(4, true)
	var narrow := _tile_width(4, false)
	var signed: bool = Account.account() != null or Account.accounts_enabled() == false
	var lock := "" if signed else I18n.t("Online needs an account")
	_tiles_page(app, "m_online", I18n.t("ONLINE"), I18n.t("Online"), func() -> void: show(app), [
		UIW.default_focus(_tile(app, I18n.t("Create room"), func() -> void: _create_room(app), {"photo": "modo_online", "big": true, "width": wide, "focus": Vector2(0.5, 0.6), "lock": lock,
			"sub": I18n.t("Your own lobby: invite friends with its code")})),
		_tile(app, I18n.t("Join room"), func() -> void: _join_dialog(app), {"width": narrow, "photo": "c_nurburgring_24h", "focus": Vector2(0.56, 0.5), "sub": I18n.t("With the code a friend gives you"), "lock": lock}),
		_tile(app, I18n.t("Host on this phone"), func() -> void: _host(app), {"width": narrow, "photo": "c_shanghai", "focus": Vector2(0.47, 0.5), "sub": I18n.t("Friends nearby join your phone's race")}),
		_tile(app, I18n.t("Friends"), func() -> void: app.show_classic_menu("friends"), {"width": narrow, "photo": "c_silverstone", "focus": Vector2(0.53, 0.5), "sub": I18n.t("Their invitations, and where they race"), "lock": lock})])

static func _create_room(app: App) -> void:
	await wait_page(app, I18n.t("Opening a room"), true)
	var c := await Connection.create_room()
	if not waiting(app):
		return
	if c == "":
		app.show_menu(JsonHttp.unreachable())
		return
	var err := await app.join(c, MobileHome.nick())
	if err != "":
		app.show_menu(err)

static func _host(app: App) -> void:
	await wait_page(app, I18n.t("Opening a room"), true)
	var r: Dictionary = await P2p.host_race()
	if not waiting(app):
		P2p.stop_hosting()
		return
	if r.has("error"):
		app.show_menu(r.error)
		return
	var err := await app.join(r.code, MobileHome.nick())
	if err != "":
		app.show_menu(err)

static func _join_dialog(app: App) -> void:
	var m := MobileKit.modal(app, I18n.t("Join room"), Callable(), 44.0)
	# in the upper half: the phone's keyboard takes the lower one
	(m.root.get_child(1) as Control).offset_bottom = -MobileKit.r(14.0)
	var b: VBoxContainer = m.body
	var code := LineEdit.new()
	code.max_length = 7
	code.placeholder_text = I18n.t("Room code")
	code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code.custom_minimum_size = MobileKit.v(0.0, 5.6)
	code.add_theme_font_override("font", MobileKit.font(800, false, 112))
	code.add_theme_font_size_override("font_size", roundi(MobileKit.r(2.6)))
	for st: String in ["normal", "focus"]:
		code.add_theme_stylebox_override(st, MobileKit.box(Color(1, 1, 1, 0.1), 0.8, Vector2(1.4, 0.0), 0.2 if st == "focus" else 0.0))
	b.add_child(code)
	var msg := MobileKit.text("", 1.4, Color("ff8d86"), 700)
	var go := func() -> void:
		var c := Validation.normalize_room_code(code.text)
		if c == "":
			msg.text = I18n.t("Enter the 5-character room code.")
			return
		m.root.queue_free()
		await wait_page(app, I18n.t("Joining the room"), true)
		var err := await app.join_code(c, MobileHome.nick())
		if err != "":
			app.show_menu(err)
	code.text_submitted.connect(func(_t: String) -> void: go.call())
	b.add_child(MobileKit.row([MobileKit.trim(msg), MobileKit.btn(I18n.t("Join"), "go", go, {"w": 14.0, "h": 5.0, "size": 1.8})], 1.0))
	code.grab_focus.call_deferred()
