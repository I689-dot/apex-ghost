class_name MobileHome
extends RefCounted
## The phone's home (the user, 2026-12-20: the approved prototype's menu): your car in the studio (MobileStage), who you
## are and your wallet along the top, what is on (the pass, the week's event, the free bonus, the chests) down the left,
## the career's next race with the big RACE at the bottom right, the garage's and the game's pages in the dock. On a
## touch screen unless Display › Menu layout says otherwise (App.mobile_layout()). Also what the pages share: the
## after-race rewards, the rivals' cards, the free bonus.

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
		_small("video", I18n.t("Free"), I18n.t("Watch") if bonus <= 0 else Progression.fmt_left(bonus), bonus <= 0, func() -> void: free_bonus(app, rerender)),
		_small("chest", I18n.t("Chests"), "×%d" % int(d.chests), int(d.chests) > 0, func() -> void: _open_chest(app, rerender))], 0.7)], 0.7)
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
		MobileKit.trim(MobileKit.text(I18n.t("{track}, {n} laps", {"track": MobileModes.short_name(app, race[0]), "n": int(race[1])}), 1.5, Color.WHITE, 700))], 0.0)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var next := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 1.0, Vector2(1.1, 0.5)), MobileKit.row([TrackOutline.new(race[0], MobileKit.v(4.6, 4.6)), line, MobileKit.icon("caret-right", 1.6)], 1.0), MobileKit.v(25.0, 5.8))
	next.tooltip_text = I18n.t("Game modes")
	next.pressed.connect(func() -> void: MobileModes.show(app))
	var go := MobileKit.go_button(I18n.t("Race"), func() -> void: MobileModes.start_cup_race(app, nx[0], nx[1]), 25.0)
	MobileKit.pin(p, MobileKit.enter(MobileKit.col([next, go], 0.8), "b", 0.06), "br", MobileKit.PAD + 0.6, 1.6)

	var dock := MobileKit.hbox(0.0)
	for it: Array in [["car-profile", I18n.t("Garage"), func() -> void: MobileCars.show(app), not Garage.unrevealed().is_empty()],
			["paint-brush", I18n.t("Paint"), func() -> void: MobilePaint.show(app), false],
			["wrench", I18n.t("Upgrades"), func() -> void: MobileCars.upgrades(app, str(car.get("id", "")), rerender), Garage.can_upgrade(str(car.get("id", "")))],
			["shopping-cart-simple", I18n.t("Shop"), func() -> void: open_store(app, "foryou"), Shop.has_free() or Shop.starter_left_s() > 0],
			["target", I18n.t("Goals"), func() -> void: MobileDaily.show(app, "daily"), Progression.goals_ready() > 0],
			["users-three", I18n.t("Friends"), func() -> void: app.show_classic_menu("friends"), false]]:
		var l := MobileKit.text(it[1], 1.2, Color.WHITE, 700)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var c := MobileKit.vbox(0.2)
		c.alignment = BoxContainer.ALIGNMENT_CENTER
		c.add_child(MobileKit.icon(it[0], 2.2))
		c.add_child(l)
		var b := MobileKit.Tap.new(MobileKit.box(Color(1, 1, 1, 0), 0.7), c, MobileKit.v(6.7, 5.8))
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

## A small tile under the cards: an icon, a name, what waits; its dot when something does.
static func _small(icon: String, title: String, sub: String, hot: bool, cb: Callable) -> Control:
	var c := MobileKit.col([MobileKit.trim(MobileKit.text(title, 1.25, Color.WHITE, 700)), MobileKit.text(sub, 1.15, MobileKit.GO if hot else MobileKit.SOFT)], 0.0)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.9, Vector2(0.9, 0.0)), MobileKit.row([MobileKit.icon(icon, 2.3), c], 0.7), MobileKit.v(9.9, 4.6))
	b.pressed.connect(cb)
	if hot:
		MobileKit.red_dot(b)
	return b

static func _open_chest(app: App, rerender: Callable) -> void:
	var r := Progression.open_chest()
	if r.is_empty():
		app.toast(I18n.t("Win races to fill the daily chests."))
		return
	var lines: Array = [I18n.t("{n} credits", {"n": StoreScreen.fmt(r[0])}), I18n.t("{n} pass XP", {"n": r[1]})]
	if r.size() > 2:
		lines.append(blueprint_text(r[2]))
	MobileUI.reward_popup(app, I18n.t("Chest opened"), lines)
	rerender.call()

# ----------------------------------------------------------------- shared ---

static func nick() -> String:
	var a: Variant = Account.account()
	if a != null:
		return str(a.user.nick)
	var n := str(Settings.data.get("nickname", ""))
	return n if n != "" else I18n.t("Driver")

## The free bonus: a rewarded ad placeholder, then credits and pass XP (every few hours).
static func free_bonus(app: App, rerender: Callable) -> void:
	var left := Progression.free_bonus_left_s()
	if left > 0:
		app.toast(I18n.t("The next free bonus in {t}.", {"t": Progression.fmt_left(left)}))
		return
	var m := UIW.modal(app.overlay_layer, 520)
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Free bonus"), func() -> void: m.root.queue_free())
	b.add_child(UIKit.label(I18n.t("Watch a video to claim all the rewards."), 17, UIKit.SOFT))
	var row := UIW.hbox(10)
	for r: Array in [["credit", "5,000"], ["star", I18n.t("150 XP")]]:
		var t := PanelContainer.new()
		t.add_theme_stylebox_override("panel", UIKit.box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.15), 1, 6, Vector2(14, 10)))
		var c := UIW.vbox(4)
		var ic := CenterContainer.new()
		ic.add_child(MobileUI.Icon.make(r[0], 34, MobileUI.GOLD))
		c.add_child(ic)
		c.add_child(UIKit.label(r[1], 18, UIKit.TEXT, true, 700))
		t.add_child(c)
		row.add_child(t)
	b.add_child(row)
	var go := UIKit.button(I18n.t("Get free"), func() -> void:
		m.root.queue_free()
		MobileAds.rewarded(app, I18n.t("5,000 credits and 150 pass XP"), func(ok: bool) -> void:
			if not ok:
				return
			var r := Progression.claim_free_bonus()
			if not r.is_empty():
				var lines: Array = [I18n.t("{n} credits", {"n": StoreScreen.fmt(r[0])}), I18n.t("{n} pass XP", {"n": r[1]})]
				if r.size() > 2:
					lines.append(MobileHome.blueprint_text(r[2]))
				MobileUI.reward_popup(app, I18n.t("Free bonus"), lines)
			rerender.call()), true)
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.add_child(go)
	go.grab_focus.call_deferred()

## A grant of blueprints ([car id, n, unlocked], Garage.grant_goal) as a reward line.
static func blueprint_text(bp: Array) -> String:
	var name := str(CarsDb.by_id(str(bp[0])).get("name", ""))
	if bp[2]:
		return I18n.t("{n} blueprints: {car} unlocked!", {"n": int(bp[1]), "car": name})
	return I18n.t("{n} blueprints for the {car}", {"n": int(bp[1]), "car": name})

## The day's three contracts, each claimable when done.
static func contracts(app: App, rerender: Callable) -> void:
	var m := UIW.modal(app.overlay_layer, 620)
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Contracts"), func() -> void: m.root.queue_free(), I18n.t("Today"))
	var list: Array = Progression.data().contracts
	for i in list.size():
		var c: Dictionary = list[i]
		var rw := Progression.contract_reward(c)
		var row := UIW.hbox(12)
		var col := UIW.vbox(4)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.label(Progression.contract_text(c), 19, UIKit.TEXT, true, 600))
		var pr := UIW.hbox(8)
		var bar := MobileUI.bar(float(c.progress) / maxf(1.0, float(c.target)), MobileUI.TEAL)
		bar.custom_minimum_size = Vector2(220, 6)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pr.add_child(bar)
		pr.add_child(UIKit.label("%d/%d" % [int(c.progress), int(c.target)], 15, UIKit.SOFT, true, 600))
		pr.add_child(UIKit.label(I18n.t("{c} credits · {x} XP", {"c": StoreScreen.fmt(rw[0]), "x": rw[1]}), 15, MobileUI.GOLD, true, 600))
		col.add_child(pr)
		row.add_child(col)
		if c.claimed:
			row.add_child(UIKit.label(I18n.t("Claimed"), 17, UIKit.GOOD, true, 700))
		else:
			var idx := i
			var claim := UIKit.button(I18n.t("Claim"), func() -> void:
				var r := Progression.claim_contract(idx)
				if not r.is_empty():
					m.root.queue_free()
					MobileUI.reward_popup(app, I18n.t("Contract complete"), [I18n.t("{n} credits", {"n": StoreScreen.fmt(r[0])}), I18n.t("{n} pass XP", {"n": r[1]})])
					rerender.call(), true)
			claim.disabled = int(c.progress) < int(c.target)
			row.add_child(claim)
		b.add_child(UIW.row_line(row))
	b.add_child(UIW.muted(I18n.t("New contracts every day. Offline races count."), 14))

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

## After an offline session (App.show_results, the mobile layout): what it gave, as the references' rewards (033, 085,
## 086): the race prize and the callouts' credits by category, a cup race's stars, the pass XP with the pass's bar, the
## goals advanced, a daily-wins chest; then the big ×2 card: watch an ad to double the credits, or miss out. Closing may
## show an interstitial (every few races, never after the ×2 ad); after a three-star race, once, the rate-us prompt.
## bonus: the race's callouts ({overtake, clean_lap, slipstream} credits, already paid: RaceObjective).
static func race_rewards(app: App, prog: Dictionary, ev: Dictionary, gain: Variant, bonus: Dictionary = {}) -> void:
	var lines: Array = []
	var credits := int(ev.get("credits", 0))
	if gain != null and int(gain.get("coins", 0)) > 0:
		credits += int(gain.coins)
	if credits > 0:
		lines.append([I18n.t("Race prize"), StoreScreen.fmt(credits)])
	for k: Array in [["overtake", I18n.t("Overtakes")], ["clean_lap", I18n.t("Clean laps")], ["slipstream", I18n.t("Slipstream")]]:
		if int(bonus.get(k[0], 0)) > 0:
			lines.append([k[1], StoreScreen.fmt(int(bonus[k[0]]))])
			credits += int(bonus[k[0]])
	if not ev.is_empty():
		var what := I18n.t("Featured event") if ev.get("weekly", false) else I18n.t(Progression.cup(ev.cup)[2])
		lines.append([what, I18n.t("{n} stars", {"n": int(ev.trophies)}) + (I18n.t(" (+{g} new)", {"g": int(ev.gained)}) if int(ev.gained) > 0 and not ev.get("weekly", false) else "")])
	lines.append([I18n.t("Pass XP"), "+%d" % int(prog.get("passXp", 0))])
	for i: int in prog.get("contracts", []):
		var c: Dictionary = Progression.data().contracts[i]
		lines.append([Progression.contract_text(c), "%d/%d" % [int(c.progress), int(c.target)]])
	if prog.get("chest", false):
		lines.append([I18n.t("Daily wins chest"), "+1"])
	var m := UIW.modal(app.overlay_layer, 760)
	var b: VBoxContainer = m.body
	var close_all := func(doubled: bool) -> void:
		m.root.queue_free()
		# the rival beaten for the first time, then a cup completed or fully starred: their cards next (phone polish
		# item 27)
		var cup_card := func() -> void:
			if ev.has("cupDone") or ev.has("cupFull"):
				cup_complete(app, ev)
		if ev.has("rivalBeaten"):
			rival_card(app, str(ev.cup), true, cup_card)
			return
		if ev.has("cupDone") or ev.has("cupFull"):
			cup_complete(app, ev)
			return
		var won: bool = not ev.is_empty() and int(ev.trophies) == 3
		if won and Progression.rate_prompt_due():
			_rate(app)
		elif not doubled:
			MobileAds.interstitial(app, func() -> void: pass)
	UIW.modal_head(b, I18n.t("Total rewards"), func() -> void: close_all.call(false))
	if not ev.is_empty():
		var tr := CenterContainer.new()
		tr.add_child(MobileUI.stars(int(ev.trophies), 3, 44))
		b.add_child(tr)
	for l: Array in lines:
		var row := UIW.hbox(10)
		var t := UIKit.label(l[0], 17, UIKit.SOFT)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(t)
		row.add_child(UIKit.label(l[1], 19, UIKit.TEXT, true, 700))
		b.add_child(UIW.row_line(row))
	# the pass's bar (reference 033)
	var pr := UIW.hbox(10)
	pr.add_child(UIKit.label(I18n.t("Season pass · tier {n}", {"n": Progression.pass_tier()}).to_upper(), 15, UIKit.SOFT, true, 700))
	var pb := MobileUI.bar(Progression.pass_into() / float(Progression.PASS_TIER_XP))
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pr.add_child(pb)
	pr.add_child(UIKit.label("%d/%d" % [Progression.pass_into(), Progression.PASS_TIER_XP], 15, UIKit.TEXT, true, 700))
	b.add_child(pr)
	# ×2 (references 034, 086): the doubled number large, WATCH AD, or MISS OUT
	if credits > 0:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIKit.box(Color("d81b72"), Color(1, 1, 1, 0.3), 1, 8, Vector2(18, 12)))
		var crow := UIW.hbox(16)
		var x2 := UIKit.label("×2", 64, Color.WHITE, true, 800)
		x2.add_theme_font_override("font", UIKit.font(true, 800, true))
		crow.add_child(x2)
		var cc := UIW.vbox(2)
		cc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cc.add_child(UIKit.label(I18n.t("Double your earnings!").to_upper(), 22, Color.WHITE, true, 800))
		var amt := UIW.hbox(6)
		amt.add_child(MobileUI.Icon.make("credit", 24, Color.WHITE))
		amt.add_child(UIKit.label(StoreScreen.fmt(credits * 2), 30, Color.WHITE, true, 800))
		cc.add_child(amt)
		crow.add_child(cc)
		var watch := MobileUI.buy_button(I18n.t("Watch ad"), "", "", func() -> void:
			MobileAds.rewarded(app, I18n.t("{n} more credits", {"n": StoreScreen.fmt(credits)}), func(ok: bool) -> void:
				# closed as the other buttons close it (close_all): the rival's and the cup's cards follow (freeing it
				# here skipped them: the audit, A-APP-9); no interstitial after an ad
				close_all.call(true)
				if ok:
					Progression.add_credits(credits)
					MobileUI.reward_popup(app, I18n.t("Credits doubled"), [I18n.t("{n} credits", {"n": StoreScreen.fmt(credits)})])))
		watch.custom_minimum_size = Vector2(200, 54)
		crow.add_child(watch)
		card.add_child(crow)
		b.add_child(card)
	var acts := UIW.hbox(10)
	acts.alignment = BoxContainer.ALIGNMENT_END
	var ok := UIKit.button(I18n.t("Miss out") + "  »" if credits > 0 else I18n.t("Continue"), func() -> void: close_all.call(false), credits <= 0)
	acts.add_child(ok)
	b.add_child(acts)
	ok.grab_focus.call_deferred()

## A cup's rival (Progression.RIVALS, reference 080): before their race (`beaten` false: their helmet, flag, name and
## a line, RACE goes on with `then`) or once beaten (their line after it, the next cup open; CONTINUE goes on).
static func rival_card(app: App, cup_id: String, beaten: bool, then: Callable) -> void:
	var look: Dictionary = Progression.RIVALS.get(cup_id, {})
	var name := str(Progression.BOSSES.get(cup_id, ""))
	var c := Progression.cup(cup_id)
	var m := UIW.modal(app.overlay_layer, 820)
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Rival defeated") if beaten else I18n.t("Rival race"), func() -> void: m.root.queue_free(), I18n.t(c[2]))
	var row := UIW.hbox(26)
	var pic := MobileUI.Icon.make("helmet_" + cup_id, 210, Color.WHITE if not beaten else Color(1, 1, 1, 0.5))
	row.add_child(pic)
	var col := UIW.vbox(10)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var nrow := UIW.hbox(12)
	var flag_path := "res://assets_static/flags/%s.png" % str(look.get("cc", ""))
	if ResourceLoader.exists(flag_path):
		var fl := TextureRect.new()
		fl.texture = load(flag_path)
		fl.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fl.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fl.custom_minimum_size = Vector2(54, 36)
		nrow.add_child(fl)
	var nl := UIKit.label(name.to_upper(), 44, Color.WHITE, true, 800)
	nl.add_theme_font_override("font", UIKit.font(true, 800, true))
	nrow.add_child(nl)
	col.add_child(nrow)
	col.add_child(MobileUI.badge((I18n.t("You beat them") if beaten else I18n.t("The rival of the cup")).to_upper(), UIKit.GOOD if beaten else MobileUI.PURPLE, Color.WHITE))
	var q := UIKit.label("“%s”" % I18n.t(str(look.get("beaten" if beaten else "line", ""))), 24, UIKit.TEXT, true, 600)
	q.add_theme_font_override("font", UIKit.font(true, 600, true))
	q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(q)
	if beaten:
		# the next cup, opened by this win
		for i in Progression.CUPS.size() - 1:
			if Progression.CUPS[i][0] == cup_id:
				col.add_child(UIKit.label(I18n.t("{cup} is open.", {"cup": I18n.t(Progression.CUPS[i + 1][2])}), 19, MobileUI.GOLD, true, 700))
	else:
		col.add_child(UIKit.label(I18n.t("Finish ahead of {n} to open the next cup at once.", {"n": name}), 17, UIKit.SOFT, true, 600))
	row.add_child(col)
	b.add_child(row)
	var go := MobileUI.main_button(I18n.t("Continue") if beaten else I18n.t("Race"), func() -> void:
		m.root.queue_free()
		then.call())
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.add_child(go)
	go.grab_focus.call_deferred()

## A cup completed (every race with a star) or fully starred (three in every race): the trophy, the cup, its prizes.
static func cup_complete(app: App, ev: Dictionary) -> void:
	var c := Progression.cup(str(ev.cup))
	var m := UIW.modal(app.overlay_layer, 620)
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Cup complete") if not ev.has("cupFull") else I18n.t("Every star!"), func() -> void: m.root.queue_free(), I18n.t(c[2]))
	var pic := CenterContainer.new()
	pic.add_child(MobileUI.Icon.make("trophy", 150, Color.WHITE))
	b.add_child(pic)
	var name := UIKit.label(I18n.t(c[2]).to_upper(), 34, MobileUI.GOLD, true, 800)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_child(name)
	var st := CenterContainer.new()
	st.add_child(MobileUI.stars(3 if ev.has("cupFull") else 1, 3, 40))
	b.add_child(st)
	var lines: Array = []
	if ev.has("cupDone"):
		lines.append(["credit", I18n.t("{n} credits", {"n": StoreScreen.fmt(int(ev.cupDone))})])
	if ev.has("cupFull") and not (ev.cupFull as Array).is_empty():
		lines.append(["blueprint", blueprint_text(ev.cupFull)])
	for l: Array in lines:
		var row := UIW.hbox(12)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(MobileUI.Icon.make(l[0], 44, Color.WHITE))
		row.add_child(UIKit.label(l[1], 22, UIKit.TEXT, true, 700))
		b.add_child(row)
	var go := MobileUI.main_button(I18n.t("Continue"), func() -> void: m.root.queue_free())
	go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.add_child(go)
	go.grab_focus.call_deferred()

static func _rate(app: App) -> void:
	var m := UIW.modal(app.overlay_layer, 520)
	var b: VBoxContainer = m.body
	UIW.modal_head(b, I18n.t("Enjoying GridCorsa?"), func() -> void: Progression.rate_prompt_answered(false); m.root.queue_free())
	var stars := UIW.hbox(6)
	stars.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in 5:
		stars.add_child(MobileUI.Icon.make("star", 44, MobileUI.GOLD))
	b.add_child(stars)
	b.add_child(UIKit.label(I18n.t("Your rating helps other drivers find the game."), 17, UIKit.SOFT))
	var acts := UIW.hbox(10)
	acts.alignment = BoxContainer.ALIGNMENT_END
	acts.add_child(UIKit.button(I18n.t("Later"), func() -> void: Progression.rate_prompt_answered(false); m.root.queue_free()))
	# (the store page opens here once the game is published: OS.shell_open with its listing)
	acts.add_child(UIKit.button(I18n.t("Rate it"), func() -> void: Progression.rate_prompt_answered(true); m.root.queue_free(); app.toast(I18n.t("Thank you!")), true))
	b.add_child(acts)
