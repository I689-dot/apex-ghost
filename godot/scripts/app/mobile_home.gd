class_name MobileHome
extends RefCounted
## The phone's home (the user, 2026-12-20: the approved prototype's menu): your car in the studio (MobileStage), who you
## are and your wallet along the top, what is on (the pass, the week's event, the free bonus, the chests) down the left,
## the career's next race with the big RACE at the bottom right, the garage's and the game's pages in the dock. On a
## touch screen unless Display › Menu layout says otherwise (App.mobile_layout()). Also what the pages share: the
## rivals' cards, a finished cup, the free bonus.

static func build(app: App) -> Control:
	var p := MobileKit.page(app)
	var rerender := func() -> void: if app.screen == "menu": app.show_menu()
	var car := CarStudio.my_car()
	MobileStage.show_car(app, "home")
	var ink := MobileStage.ink_on_wall(CarStudio.my_livery())
	MobileKit.pin(p, MobileKit.enter(_driver(app), "l"), "tl", MobileKit.PAD, 1.0)
	var d := Progression.data()
	MobileKit.pin(p, MobileKit.row([MobileKit.wallet(app),
		MobileKit.square("gift", I18n.t("Daily"), func() -> void: MobileDaily.show(app), Progression.login_ready()),
		MobileKit.square("envelope-simple", I18n.t("What's new"), func() -> void: MobileNews.show(app, rerender), MobileNews.unseen()),
		# (as the classic menu: a change applies at once to the audio, the graphics and a session)
		MobileKit.square("gear-six", I18n.t("Settings"), func() -> void: app.open_settings())]), "tr", MobileKit.PAD, 1.2)

	# what is on: the pass, the week's event, the free bonus and the chests
	var bonus := Progression.free_bonus_left_s()
	var on := MobileKit.col([_pass_card(app), _event_card(app), MobileKit.row([
		_small(MobileKit.icon("video", 2.3), I18n.t("Free"), I18n.t("Watch") if bonus <= 0 else Progression.fmt_left(bonus), bonus <= 0, func() -> void: free_bonus(app, rerender)),
		_small(MobileKit.picture("chest_closed", 2.6, 2.3), I18n.t("Chests"), "×%d" % int(d.chests), int(d.chests) > 0, func() -> void: _open_chest(app, rerender))], 0.7)], 0.7)
	MobileKit.pin(p, MobileKit.enter(on, "l", 0.04), "tl", MobileKit.PAD, 6.5)

	if not car.is_empty():
		var id := str(car.id)
		var maker := str(car.get("manufacturer", ""))
		var plate := MobileKit.vbox(0.1)
		plate.alignment = BoxContainer.ALIGNMENT_BEGIN
		for l: Label in [MobileKit.text(maker, 1.5, Color(ink, 0.85), 700), MobileKit.title(str(car.name).trim_prefix(maker).strip_edges(), 3.4, ink)]:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			plate.add_child(l)
		var tags := MobileKit.row([MobileKit.rarity_tag(id), MobileKit.tag(I18n.t("{n} PR", {"n": MobileKit.rating(id)}), MobileKit.INK, Color.WHITE, "gauge")], 0.6)
		tags.alignment = BoxContainer.ALIGNMENT_END
		plate.add_child(MobileKit.pad(tags, 0.0, 0.6, 0.0, 0.0))
		MobileKit.pin(p, MobileKit.enter(plate, "r", 0.04), "tr", MobileKit.PAD, 6.5)

	# the career's next race; RACE drives it
	var nx := Progression.next_race()
	var cup := Progression.cup(nx[0])
	var race: Array = cup[3][nx[1]]
	var line := MobileKit.col([MobileKit.text(I18n.t(cup[2]) + " · " + I18n.t("Race {n}", {"n": int(nx[1]) + 1}), 1.2, MobileKit.SOFT),
		MobileKit.trim(MobileKit.text(MobileModes.short_name(app, race[0]) + ", " + MobileCircuit.laps(int(race[1])), 1.5, Color.WHITE, 700))], 0.0)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var next := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 1.0, Vector2(1.1, 0.5)), MobileKit.row([TrackOutline.new(race[0], MobileKit.v(4.6, 4.6)), line, MobileKit.icon("caret-right", 1.6)], 1.0), MobileKit.v(25.0, 5.8))
	next.tooltip_text = I18n.t("Game modes")
	next.pressed.connect(func() -> void: MobileModes.show(app))
	var go := MobileKit.go_button(I18n.t("Race"), func() -> void: MobileModes.start_cup_race(app, nx[0], nx[1]), 25.0)
	MobileKit.pin(p, MobileKit.enter(MobileKit.col([next, go], 0.8), "b", 0.06), "br", MobileKit.PAD + 0.6, 1.6)

	var dock := MobileKit.hbox(0.0)
	# (seven of them: a squarer screen's are narrower, clear of the RACE button's 25 rem)
	var each := minf(6.7, (MobileKit.screen.x - 2.0 * MobileKit.PAD - 25.0 - 2.6) / 7.0)
	for it: Array in [["car-profile", I18n.t("Garage"), func() -> void: MobileCars.show(app), not Garage.unrevealed().is_empty()],
			["paint-brush", I18n.t("Paint"), func() -> void: MobilePaint.show(app), false],
			["wrench", I18n.t("Upgrades"), func() -> void: MobileCars.upgrades(app, str(car.get("id", "")), rerender), Garage.can_upgrade(str(car.get("id", "")))],
			["shopping-cart-simple", I18n.t("Shop"), func() -> void: open_store(app, "foryou"), Shop.has_free() or Shop.starter_left_s() > 0],
			["target", I18n.t("Goals"), func() -> void: MobileDaily.show(app, "daily"), Progression.goals_ready() > 0],
			["users-three", I18n.t("Friends"), func() -> void: MobileFriends.show(app), false],
			["play-circle", I18n.t("Replays"), func() -> void: MobileProfile.show(app, "replays"), false]]:
		var l := MobileKit.text(it[1], 1.2, Color.WHITE, 700)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var c := MobileKit.vbox(0.2)
		c.alignment = BoxContainer.ALIGNMENT_CENTER
		c.add_child(MobileKit.icon(it[0], 2.2))
		c.add_child(l)
		var b := MobileKit.Tap.new(MobileKit.box(Color(1, 1, 1, 0), 0.7), c, MobileKit.v(each, 5.8))
		b.pressed.connect(it[2])
		b.pressed.connect(UIW.rest_spending)
		if it[3]:
			MobileKit.red_dot(b, 1.3, 0.7)
		dock.add_child(b)
	MobileKit.pin(p, MobileKit.enter(MobileKit.panel(dock, Vector2(0.4, 0.4)), "b", 0.02), "bl", MobileKit.PAD, 1.6)

	# the first launch: the control type (MobileControls); else the login calendar, the first time today
	if MobileControls.needed():
		# a new driver goes straight into the first career race (references 039-042), or skips to the garage
		var first := int(CareerData.load_career().races) == 0 and Progression.total_trophies() == 0
		if first:
			MobileControls.show.call_deferred(app, func() -> void: MobileModes.start_cup_race(app, "rookie_cup", 0), func() -> void: app.show_menu())
		else:
			MobileControls.show.call_deferred(app, func() -> void: app.show_menu())
	else:
		MobileDaily.maybe_auto(app)
	return p

static func _driver(app: App) -> Control:
	var career := CareerData.load_career()
	var lv: Dictionary = CareerData.level_of(career.xp)
	var face := MobileKit.card_face(null, {"photo": "avatar", "shade": [[0.0, 0.0], [1.0, 0.0]], "radius": 0.7, "w": 4.3, "h": 4.3})
	var level := MobileKit.row([MobileKit.text(I18n.t("Level {n}", {"n": lv.level}), 1.15, MobileKit.SOFT), MobileKit.sized(MobileKit.bar(lv.into / float(lv.need), MobileKit.GO), 7.0, 0.5)], 0.6)
	var c := MobileKit.col([MobileKit.text(nick(), 1.45, Color.WHITE, 700), level], 0.0)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.7), MobileKit.pad(MobileKit.row([face, c], 1.0), 0.0, 0.0, 1.5, 0.0))
	b.tooltip_text = I18n.t("Driver profile")
	b.pressed.connect(func() -> void: MobileProfile.show(app))
	return b

const EVENT_SHADE := [[0.0, 0.88], [0.45, 0.66], [0.82, 0.0]]

static func _pass_card(app: App) -> Control:
	var c := MobileKit.vbox(0.1)
	c.alignment = BoxContainer.ALIGNMENT_END
	var top := MobileKit.text(I18n.t("Season pass"), 1.55, Color.WHITE, 800)
	c.add_child(top)
	c.add_child(MobileKit.text(I18n.t("Tier {n} of {m}", {"n": Progression.pass_tier(), "m": Progression.PASS_TIERS}) + " · " + Progression.fmt_left(Progression.pass_season_left_s()), 1.2))
	var b := MobileKit.sized(MobileKit.bar(Progression.pass_into() / float(Progression.PASS_TIER_XP), MobileKit.GO), 11.0, 0.5)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	c.add_child(MobileKit.pad(b, 0.0, 0.4, 0.0, 0.0))
	var t := MobileKit.card(c, func() -> void: MobilePass.show(app), {"photo": "pase_inicio", "shade": EVENT_SHADE, "dir": "right", "w": 20.5, "h": 7.6, "radius": 1.0, "pad": Vector2(1.1, 0.8)})
	if Progression.pass_unclaimed() > 0:
		MobileKit.red_dot(t)
	return t

## The week's featured event: a race on the week's circuit, double credits (MobileModes.weekly()).
static func _event_card(app: App) -> Control:
	var w := MobileModes.weekly(app)
	var c := MobileKit.vbox(0.1)
	c.alignment = BoxContainer.ALIGNMENT_END
	c.add_child(MobileKit.text(I18n.t("{track} sprint", {"track": MobileModes.short_name(app, w.track)}), 1.55, Color.WHITE, 800))
	c.add_child(MobileKit.row([MobileKit.icon("coins", 1.4), MobileKit.text(I18n.t("Double credits"), 1.2)], 0.4))
	c.add_child(MobileKit.row([MobileKit.icon("timer", 1.4), MobileKit.text(Progression.fmt_left(w.left_s), 1.2)], 0.4))
	var id := MobileKit.circuit(w.track)
	return MobileKit.card(c, func() -> void: MobileModes.show(app, "events"), {"photo": id, "focus": Vector2(maxf(0.0, float(MobileKit.FOCUS.get(id.trim_prefix("c_"), 0.5)) - 0.12), 0.62), "shade": EVENT_SHADE, "dir": "right", "w": 20.5, "h": 7.6, "radius": 1.0, "pad": Vector2(1.1, 0.8)})

## A small tile under the cards: an icon (or a picture), a name, what waits; its dot when something does.
static func _small(icon: Control, title: String, sub: String, hot: bool, cb: Callable) -> Control:
	var c := MobileKit.col([MobileKit.trim(MobileKit.text(title, 1.25, Color.WHITE, 700)), MobileKit.text(sub, 1.15, MobileKit.GO if hot else MobileKit.SOFT)], 0.0)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.9, Vector2(0.9, 0.0)), MobileKit.row([icon, c], 0.7), MobileKit.v(9.9, 4.6))
	b.pressed.connect(cb)
	if hot:
		MobileKit.red_dot(b)
	return b

static func _open_chest(app: App, rerender: Callable) -> void:
	var before := Progression.credits()
	var r := Progression.open_chest()
	if r.is_empty():
		app.toast(I18n.t("Win races to fill the daily chests."))
		return
	var lines: Array = [["credit", I18n.t("{n} credits", {"n": StoreScreen.fmt(r[0])})], ["star", I18n.t("{n} pass XP", {"n": r[1]})]]
	if r.size() > 2:
		lines.append(["blueprint", blueprint_text(r[2])])
	MobileUI.reward_popup(app, I18n.t("Chest opened"), lines, "chest", func() -> void:
		rerender.call()
		MobileKit.earn(app, "credit", MobileKit.press_at, before))

# ----------------------------------------------------------------- shared ---

static func nick() -> String:
	var a: Variant = Account.account()
	if a != null:
		return str(a.user.nick)
	var n := str(Settings.data.get("nickname", ""))
	return n if n != "" else I18n.t("Driver")

## Claims something and shows it: credits and coins fly from the button pressed to the wallet, the rest pops up there
## (MobileKit.pop: pass XP, blueprints, a paint); a car it unlocked gets a window. `give` claims, draws again what
## changed, and returns the lines of what it gave beside credits and coins: [icon, words] each (or the words alone),
## none: [].
static func claim(app: App, give: Callable) -> void:
	var credits := Progression.credits()
	var coins := StoreScreen.coins()
	var cars := Garage.owned().size()
	var from := MobileKit.press_at
	var lines: Array = give.call().map(func(l: Variant) -> Array: return l if l is Array else ["gift", str(l)])
	if Progression.credits() > credits:
		MobileKit.earn(app, "credit", from, credits)
	if StoreScreen.coins() > coins:
		MobileKit.earn(app, "coin", from, coins)
	if Garage.owned().size() > cars:
		MobileUI.reward_popup(app, I18n.t("New car"), lines.map(func(l: Array) -> Array: return ["car-profile", l[1]]))
		return
	for i in lines.size():
		# (one above the other)
		MobileKit.pop(app, str(lines[i][0]), from - Vector2(0.0, i * MobileKit.r(3.6)), str(lines[i][1]), 0.15 + i * 0.18)

## The lines beside the credits of [credits, pass XP, (blueprints)]: a goal's, the free bonus's, a chest's.
static func other_lines(r: Array) -> Array:
	if r.is_empty():
		return []
	var out: Array = [["star", I18n.t("{n} pass XP", {"n": r[1]})]]
	if r.size() > 2:
		out.append(["blueprint", blueprint_text(r[2])])
	return out

## A reward's icon by its kind (Progression's and Shop's [kind, n]).
static func reward_icon(kind: String) -> String:
	return {"credits": "credit", "coins": "coin", "blueprints": "blueprint", "passXp": "star", "paint": "paint-brush"}.get(kind, "gift")

## The free bonus: a rewarded ad placeholder, then credits and pass XP (every few hours).
static func free_bonus(app: App, rerender: Callable) -> void:
	var left := Progression.free_bonus_left_s()
	if left > 0:
		app.toast(I18n.t("The next free bonus in {t}.", {"t": Progression.fmt_left(left)}))
		return
	var m := MobileKit.modal(app, I18n.t("Free bonus"))
	var b: VBoxContainer = m.body
	# the header: the rewards bursting out of a lit screen, a play sign on it, what to do under it
	var play := MobileKit.icon("play", 3.6, MobileKit.INK)
	var mid := CenterContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(play)
	var say := MobileKit.text(I18n.t("Watch a video to claim all the rewards."), 1.4, Color.WHITE, 700)
	b.add_child(MobileKit.card_face(MobileKit.col([mid, say], 0.0), {"photo": "free_bonus", "focus": Vector2(0.47, 0.42), "shade": [[0.0, 0.92], [0.2, 0.7], [0.42, 0.0]], "h": 11.0, "pad": Vector2(1.2, 0.8)}))
	var row := MobileKit.hbox(0.8)
	for r: Array in [["credit", "5,000", I18n.t("credits")], ["star", "150", I18n.t("pass XP")], ["blueprint", "×2", I18n.t("blueprints")]]:
		if r[0] == "blueprint" and Garage.goal() == "":
			continue
		var ic := MobileKit.icon(r[0], 4.0, MobileKit.GO)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var n := MobileKit.title(r[1], 2.6)
		var what := MobileKit.text(r[2], 1.3, MobileKit.SOFT)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		what.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var t := MobileKit.panel(MobileKit.col([ic, n, what], 0.2), Vector2(1.0, 1.1), Color(1, 1, 1, 0.08), 1.0)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(t)
	b.add_child(row)
	b.add_child(UIW.default_focus(MobileKit.btn(I18n.t("Get free"), "go", func() -> void:
		m.root.queue_free()
		MobileAds.rewarded(app, I18n.t("5,000 credits and 150 pass XP"), func(ok: bool) -> void:
			if ok:
				claim(app, func() -> Array:
					var r := Progression.claim_free_bonus()
					rerender.call()
					return other_lines(r))), {"icon": "video"})))
	UIW.focus_first.call_deferred(b)

## A grant of blueprints ([car id, n, unlocked], Garage.grant_goal) as a reward line.
static func blueprint_text(bp: Array) -> String:
	var name := str(CarsDb.by_id(str(bp[0])).get("name", ""))
	if bp[2]:
		return I18n.t("{n} blueprints: {car} unlocked!", {"n": int(bp[1]), "car": name}) if int(bp[1]) != 1 else I18n.t("1 blueprint: {car} unlocked!", {"car": name})
	if int(bp[1]) == 1:
		return I18n.t("1 blueprint for the {car}", {"car": name})
	return I18n.t("{n} blueprints for the {car}", {"n": int(bp[1]), "car": name})

## Paint: the lobby's Paint page (the livery editor) in a solo room.
## The lobby's Paint page in a solo room (the home's Paint button opened it before MobilePaint, 2026-11-25; kept:
## tests/phone_paint_test.gd).
static func paint(app: App) -> void:
	app.set_ui(Control.new())
	var err := await app.join(LocalRoom.create(), nick())
	if err != "":
		app.show_menu(err)
		return
	LobbyScreen._page = "paint"
	app.render_lobby()

## The phone store (MobileStore), on its category: the PC store page's tab names still work (coins, items, offers).
static func open_store(app: App, tab: String) -> void:
	MobileStore.show(app, {"items": "cosmetics", "offers": "foryou"}.get(tab, tab))

## A cup's rival (Progression.RIVALS, reference 080): before their race (`beaten` false; RACE goes on with `then`) or
## once beaten (the next cup open; Continue goes on). They fill the screen (MobileCareer.versus).
static func rival_card(app: App, cup_id: String, beaten: bool, then: Callable) -> void:
	MobileCareer.versus(app, cup_id, beaten, then)

## A cup completed (every race with a star) or fully starred (three in every race): the trophy, the cup, its prizes.
## `then`: what comes after it, however it is closed.
static func cup_complete(app: App, ev: Dictionary, then: Callable = Callable()) -> void:
	MobileKit.measure(app)
	MobileKit.wake(2500)
	var full := ev.has("cupFull")
	var root := Control.new()
	UIKit.full(root)
	root.theme = UIKit.theme
	root.add_child(MobileKit.glow(Color("e7a417"), Color("3a2204"), Vector2(0.5, 0.42), 0.6))
	root.add_child(MobileConfetti.new([MobileKit.GO, Color.WHITE, Color("f0a21b"), MobileKit.HOT]))
	var close := func() -> void:
		root.queue_free()
		if then.is_valid():
			then.call()
	var col := MobileKit.vbox(0.2)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	# (its foot clear of the words under it: they touched at 11.5 rem on a Pixel)
	var cup := MobileKit.pad(MobileCareer.trophy_rect(str(ev.cup), 9.5, 9.5), 0.0, 0.0, 0.0, 1.4)
	var head := I18n.t("Every star!") if full else I18n.t("Cup complete")
	for c: Control in [MobileKit.enter(cup, "in"), MobileKit.enter(MobileKit.text(head, 1.8, Color.WHITE, 800), "b", 0.1), MobileKit.enter(MobileKit.title(I18n.t(Progression.cup(str(ev.cup))[2]), 4.0), "b", 0.14),
			MobileKit.enter(MobileKit.stars(3 if full else 1, 3.0), "in", 0.24)]:
		c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(c)
	var prizes := MobileKit.hbox(1.0)
	prizes.alignment = BoxContainer.ALIGNMENT_CENTER
	if ev.has("cupDone"):
		prizes.add_child(_prize("credit", I18n.t("{n} credits", {"n": StoreScreen.fmt(int(ev.cupDone))})))
	if full and not (ev.cupFull as Array).is_empty():
		prizes.add_child(_prize("blueprint", blueprint_text(ev.cupFull)))
	col.add_child(MobileKit.pad(MobileKit.enter(prizes, "b", 0.34), 0.0, 1.0, 0.0, 1.4))
	var go := MobileKit.go_button(I18n.t("Continue"), close)
	go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(MobileKit.enter(go, "b", 0.4))
	MobileKit.inset(root, col, 2.4, 1.0, 2.4, 1.0)
	root.set_meta("close", close)
	root.modulate.a = 0.0
	UIW.open_modal(app.overlay_layer, root, "cup_complete")
	root.create_tween().tween_property(root, "modulate:a", 1.0, 0.18)
	UIW.focus_first.call_deferred(root)

static func _prize(icon: String, words: String) -> Control:
	return MobileKit.panel(MobileKit.row([MobileKit.icon(icon, 3.0), MobileKit.text(words, 1.7, Color.WHITE, 800)], 0.9), Vector2(1.5, 0.8), Color(0, 0, 0, 0.45), 0.9)

## The rate-us prompt after a three-star race, once (Progression.rate_prompt_due); `then` follows however it is closed.
static func _rate(app: App, then: Callable = Callable()) -> void:
	var st := {"said": false}
	var m := MobileKit.modal(app, I18n.t("Enjoying GridCorsa?"), func() -> void:
		if not st.said:
			Progression.rate_prompt_answered(false)
		if then.is_valid():
			then.call(), 44.0)
	var b: VBoxContainer = m.body
	var stars := MobileKit.stars(5, 4.0, 5)
	stars.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(MobileKit.pad(stars, 0.0, 0.6, 0.0, 0.4))
	var words := MobileKit.wrap(MobileKit.text(I18n.t("Your rating helps other drivers find the game."), 1.5, MobileKit.SOFT))
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_child(words)
	# (the store page opens here once the game is published: OS.shell_open with its listing)
	b.add_child(MobileKit.row([MobileKit.btn(I18n.t("Later"), "dark", m.close, {"w": 13.0}), MobileKit.gap(), UIW.default_focus(MobileKit.btn(I18n.t("Rate it"), "go", func() -> void:
		st.said = true
		Progression.rate_prompt_answered(true)
		app.toast(I18n.t("Thank you!"))
		(m.close as Callable).call(), {"w": 17.0, "icon": "star"}))]))
	UIW.focus_first.call_deferred(b)
