class_name MobileHome
extends RefCounted
## The mobile layout's home (the user, 2026-11-20: a phone UI after RESOURCES/UI-MOBILE-REFERENCE): the garage. Your car
## turns in the middle; the left column carries the season pass, the featured event and the special offer; the top
## right your currencies and the icons (contracts, friends, news, settings); the right side the free bonus (a rewarded
## ad placeholder), the daily-wins chests and the championship; the bottom bar Shop, Cars, Paint, Contracts and RACE
## (MobileModes). On a touch screen unless Display › Menu layout says otherwise (App.mobile_layout()).

static func build(app: App) -> Control:
	var root := Control.new()
	UIKit.full(root)
	var p := Progression.data()
	var rerender := func() -> void: if app.screen == "menu": app.show_menu()

	# your car in its garage (GarageScene), filling the screen under the menus; a drag across the floor turns it
	var car := CarStudio.my_car()
	if not car.is_empty():
		var garage := GarageScene.new(car, CarStudio.my_livery())
		UIKit.full(garage)
		root.add_child(garage)

	# top left: the driver
	root.add_child(_place(_driver(app), Control.PRESET_TOP_LEFT, Vector2(16, 12)))
	# top right: icons and currencies
	var tr := UIW.hbox(8)
	tr.add_child(MobileUI.icon_button("calendar", I18n.t("Daily"), func() -> void: MobileDaily.show(app), Progression.login_ready() or Progression.goals_ready() > 0))
	tr.add_child(MobileUI.icon_button("people", I18n.t("Friends"), func() -> void: app.show_classic_menu("friends")))
	tr.add_child(MobileUI.icon_button("mail", I18n.t("What's new"), func() -> void: MobileNews.show(app, rerender), MobileNews.unseen()))
	# (as the classic menu: a change applies at once to the audio, the graphics and a session)
	tr.add_child(MobileUI.icon_button("gear", I18n.t("Settings"), func() -> void: app.open_settings()))
	tr.add_child(MobileUI.currency("credit", Progression.credits(), func() -> void: open_store(app, "coins")))
	tr.add_child(MobileUI.currency("coin", StoreScreen.coins(), func() -> void: open_store(app, "coins")))
	root.add_child(_place(tr, Control.PRESET_TOP_RIGHT, Vector2(-16, 12)))

	# left column: pass, featured event, offer
	var left := UIW.vbox(8)
	left.custom_minimum_size = Vector2(290, 0)
	left.add_child(_section(I18n.t("Season pass")))
	left.add_child(_pass_card(app))
	left.add_child(_section(I18n.t("Featured event")))
	left.add_child(_event_card(app))
	left.add_child(_section(I18n.t("Special offer")))
	left.add_child(_offer_card(app))
	# a scroller down to the bottom bar: on a phone the column is taller than the room it has (the offer sat under the
	# bar, out of reach)
	var lsc := UIW.scroll(left)
	lsc.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	lsc.offset_left = 16
	lsc.offset_top = 76
	lsc.offset_right = 16 + 290
	lsc.offset_bottom = -84
	root.add_child(lsc)

	# right column: free bonus, chests, championship, daily wins
	var right := UIW.vbox(10)
	right.alignment = BoxContainer.ALIGNMENT_END
	var tiles := UIW.hbox(8)
	tiles.alignment = BoxContainer.ALIGNMENT_END
	var left_s := Progression.free_bonus_left_s()
	tiles.add_child(_tile("tv", I18n.t("Free"), Progression.fmt_left(left_s) if left_s > 0 else I18n.t("Watch"), left_s <= 0, func() -> void: free_bonus(app, rerender)))
	tiles.add_child(_tile("chest", I18n.t("Chests"), "×%d" % int(p.chests), int(p.chests) > 0, func() -> void:
		var r := Progression.open_chest()
		if r.is_empty():
			app.toast(I18n.t("Win races to fill the daily chests."))
			return
		var lines: Array = [I18n.t("{n} credits", {"n": StoreScreen.fmt(r[0])}), I18n.t("{n} pass XP", {"n": r[1]})]
		if r.size() > 2:
			lines.append(MobileHome.blueprint_text(r[2]))
		MobileUI.reward_popup(app, I18n.t("Chest opened"), lines)
		rerender.call()))
	right.add_child(tiles)
	var champ := Button.new()
	champ.text = I18n.t("Championship").to_upper()
	champ.add_theme_font_override("font", UIKit.font(true, 700, true))
	champ.add_theme_font_size_override("font_size", 22)
	for st: String in ["normal", "hover", "pressed"]:
		var sb := UIKit.box(MobileUI.PURPLE.darkened(0.15 if st == "normal" else 0.0), Color(1, 1, 1, 0.3), 1, 4, Vector2(18, 8))
		sb.skew = Vector2(0.22, 0)
		champ.add_theme_stylebox_override(st, sb)
	champ.pressed.connect(func() -> void: ChampionshipUI.open(app, func() -> String: return nick()))
	right.add_child(champ)
	var wins := UIW.vbox(4)
	var wl := UIW.hbox(8)
	var wt := UIKit.label(I18n.t("Daily wins").to_upper(), 14, UIKit.SOFT, true, 600)
	wt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wl.add_child(wt)
	wl.add_child(UIKit.label("%d/%d" % [int(p.wins), Progression.DAILY_WINS], 14, UIKit.TEXT, true, 700))
	wins.add_child(wl)
	var slots := UIW.hbox(4)
	for i in Progression.DAILY_WINS:
		var sp := PanelContainer.new()
		sp.add_theme_stylebox_override("panel", UIKit.box(Color(0, 0, 0, 0.55), MobileUI.GOLD if i < int(p.wins) else Color(1, 1, 1, 0.15), 1, 4, Vector2(4, 4)))
		sp.add_child(MobileUI.Icon.make("chest", 24, MobileUI.GOLD if i < int(p.wins) else Color(1, 1, 1, 0.25)))
		slots.add_child(sp)
	wins.add_child(slots)
	var wp := PanelContainer.new()
	wp.add_theme_stylebox_override("panel", UIKit.box(MobileUI.GLASS, Color(1, 1, 1, 0.12), 1, 6, Vector2(10, 8)))
	wp.add_child(wins)
	right.add_child(wp)
	root.add_child(_place(right, Control.PRESET_BOTTOM_RIGHT, Vector2(-16, -96)))

	# the car's name and the arrows to change it
	if not car.is_empty():
		var cn := UIW.hbox(14)
		cn.alignment = BoxContainer.ALIGNMENT_CENTER
		var prev := MobileUI.icon_button("back", I18n.t("Previous car"), func() -> void: _cycle_car(-1); rerender.call())
		cn.add_child(prev)
		var cc := UIW.vbox(2)
		var nm := UIKit.label(str(car.name).to_upper(), 24, UIKit.TEXT, true, 700)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cc.add_child(nm)
		var tags := UIW.hbox(6)
		tags.alignment = BoxContainer.ALIGNMENT_CENTER
		tags.add_child(UIW.tag("GT3", MobileUI.PURPLE))
		var kw := float(car.get("specs", {}).get("powerKw", 0.0))
		if kw > 0.0:
			tags.add_child(UIW.tag("%d hp" % LobbyScreen.hp(kw), Color(0, 0, 0, 0.6)))
		# the rating with the career parts (the cups recommend one)
		tags.add_child(UIW.tag(I18n.t("{n} PR", {"n": int(Garage.stats(car).pr) + Garage.upgrade_pr(str(car.id))}), Color(0, 0, 0, 0.6)))
		cc.add_child(tags)
		cn.add_child(cc)
		var nxt := MobileUI.icon_button("play", I18n.t("Next car"), func() -> void: _cycle_car(1); rerender.call())
		cn.add_child(nxt)
		# the career parts at hand (they were only inside the Cars screen: phone polish item 26)
		if Garage.owns(str(car.id)):
			var up := MobileUI.main_button(I18n.t("Upgrade"), func() -> void: MobileCars.upgrades(app, str(car.id), rerender))
			up.custom_minimum_size = Vector2(150, 46)
			cn.add_child(up)
		var holder := CenterContainer.new()
		holder.anchor_left = 0.25
		holder.anchor_right = 0.75
		holder.anchor_top = 1.0
		holder.anchor_bottom = 1.0
		holder.offset_top = -150
		holder.offset_bottom = -84
		root.add_child(holder)
		holder.add_child(cn)

	# the bottom bar
	root.add_child(_bottom_bar(app, rerender))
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
	return root

## The bar along the bottom: Shop, Cars, Paint, Contracts and RACE.
static func _bottom_bar(app: App, rerender: Callable) -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UIKit.box(Color(0, 0, 0, 0.82), Color(1, 1, 1, 0.08), 1, 0, Vector2(18, 6)))
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -76
	var row := UIW.hbox(6)
	for it: Array in [["cart", I18n.t("Shop"), func() -> void: open_store(app, "foryou"), Shop.has_free() or Shop.starter_left_s() > 0],
			["car", I18n.t("Cars"), func() -> void: MobileCars.show(app), not Garage.unrevealed().is_empty() or Garage.can_upgrade(str(CarStudio.my_car().get("id", "")))],
			["brush", I18n.t("Paint"), func() -> void: MobilePaint.show(app), false],
			["calendar", I18n.t("Daily"), func() -> void: MobileDaily.show(app), Progression.login_ready() or Progression.goals_ready() > 0]]:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_ALL
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 60)
		for st: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, UIKit.box(Color(1, 1, 1, 0.0 if st == "normal" else 0.1), Color(0, 0, 0, 0), 0, 4))
		var c := UIW.hbox(8)
		c.alignment = BoxContainer.ALIGNMENT_CENTER
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UIKit.full(c)
		c.add_child(MobileUI.Icon.make(it[0], 26, MobileUI.GOLD if it[0] == "cart" else UIKit.TEXT))
		c.add_child(UIKit.label(String(it[1]).to_upper(), 21, MobileUI.GOLD if it[0] == "cart" else UIKit.TEXT, true, 600))
		if it[3]:
			c.add_child(MobileUI.Icon.make("dot", 10, UIKit.BAD))
		b.add_child(c)
		b.pressed.connect(it[2])
		row.add_child(b)
		row.add_child(UIW.hair(true, Color(1, 1, 1, 0.12)))
	var race := MobileUI.race_button(I18n.t("Race"), func() -> void: MobileModes.show(app))
	race.custom_minimum_size = Vector2(260, 60)
	row.add_child(UIW.default_focus(race))
	bar.add_child(row)
	return bar

static func _place(c: Control, preset: int, offset: Vector2) -> Control:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.set_anchors_preset(preset)
	holder.add_child(c)
	var put := func() -> void:
		var s2 := c.get_combined_minimum_size().max(c.size)
		if preset == Control.PRESET_TOP_RIGHT:
			c.position = Vector2(offset.x - s2.x, offset.y)
		elif preset == Control.PRESET_BOTTOM_RIGHT:
			c.position = Vector2(offset.x - s2.x, offset.y - s2.y)
		else:
			c.position = offset
	put.call()
	c.resized.connect(put)
	return holder

static func _section(t: String) -> Label:
	return UIKit.label(t.to_upper(), 14, UIKit.SOFT, true, 600)

static func _driver(app: App) -> Control:
	var career := CareerData.load_career()
	var lv: Dictionary = CareerData.level_of(career.xp)
	var on := StoreScreen.online_licence()
	var lic: String = on.licence if not on.is_empty() else career.licence
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	for st: String in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, UIKit.box(Color(0, 0, 0, 0.6 if st == "normal" else 0.8), Color(1, 1, 1, 0.15), 1, 6, Vector2(8, 6)))
	var row := UIW.hbox(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var av := PanelContainer.new()
	av.add_theme_stylebox_override("panel", UIKit.box(Color(CareerData.LICENCE_COLOUR[lic]), Color.WHITE, 2, 20, Vector2(10, 2)))
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av.add_child(UIKit.label(lic, 22, Color.WHITE, true, 800))
	row.add_child(av)
	var col := UIW.vbox(2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(UIKit.label(nick().to_upper(), 18, UIKit.TEXT, true, 700))
	var l2 := UIW.hbox(6)
	l2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l2.add_child(UIKit.label(I18n.t("LV. {n}", {"n": lv.level}), 14, MobileUI.TEAL, true, 700))
	var bar := MobileUI.bar(lv.into / float(lv.need), MobileUI.TEAL, 4)
	bar.custom_minimum_size = Vector2(110, 4)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l2.add_child(bar)
	col.add_child(l2)
	row.add_child(col)
	b.add_child(row)
	b.custom_minimum_size = row.get_combined_minimum_size() + Vector2(16, 12)
	row.position = Vector2(8, 6)
	b.pressed.connect(func() -> void: MobileProfile.show(app))
	return b

static func _pass_card(app: App) -> Control:
	var b := MobileUI.card("", "res://assets/ui/photo_straight_spa.webp", 0.9)
	b.custom_minimum_size = Vector2(290, 112)
	var body := MobileUI.card_body(b)
	var col := UIW.vbox(4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := UIW.hbox(6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	top.add_child(MobileUI.badge(Progression.fmt_left(Progression.pass_season_left_s()), Color(0, 0, 0, 0.75), UIKit.TEXT, "clock"))
	col.add_child(top)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(fill)
	var l := UIW.hbox(6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_child(MobileUI.Icon.make("star", 18, MobileUI.GOLD))
	var xp := UIKit.label("%d/%d" % [Progression.pass_into(), Progression.PASS_TIER_XP], 16, UIKit.TEXT, true, 700)
	xp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_child(xp)
	var unclaimed := Progression.pass_unclaimed()
	if unclaimed > 0:
		l.add_child(MobileUI.badge(I18n.t("{n} to claim", {"n": unclaimed}), UIKit.BAD))
	l.add_child(UIKit.label(I18n.t("Tier {n}", {"n": Progression.pass_tier()}).to_upper(), 18, UIKit.TEXT, true, 700))
	col.add_child(l)
	col.add_child(MobileUI.bar(Progression.pass_into() / float(Progression.PASS_TIER_XP)))
	body.add_child(col)
	b.pressed.connect(func() -> void: MobilePass.show(app))
	return b

## The week's featured event: a cup race on the week's circuit, double credits (MobileModes.weekly()).
static func _event_card(app: App) -> Control:
	var w := MobileModes.weekly(app)
	var b := MobileUI.card("", MobileUI.photo(MobileUI.map_of(app, w.track), "pole"), 0.9)
	b.custom_minimum_size = Vector2(290, 100)
	var body := MobileUI.card_body(b)
	var col := UIW.vbox(2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := UIW.hbox(6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(MobileUI.badge(I18n.t("×2 credits"), MobileUI.GOLD, UIKit.INK))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	top.add_child(MobileUI.badge(Progression.fmt_left(w.left_s), Color(0, 0, 0, 0.75), UIKit.TEXT, "clock"))
	col.add_child(top)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(fill)
	col.add_child(UIKit.label(str(w.name).to_upper(), 20, UIKit.TEXT, true, 700))
	body.add_child(col)
	b.pressed.connect(func() -> void: MobileModes.show(app, "events"))
	return b

static func _offer_card(app: App) -> Control:
	var b := MobileUI.card("", "res://assets/ui/photo_grid.webp", 0.85)
	b.custom_minimum_size = Vector2(290, 80)
	var body := MobileUI.card_body(b)
	var row := UIW.hbox(8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := UIW.vbox(0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# the live offer (docs/prompts/mobile-f2p-pass.md 2): the starter pack while it lasts, else the day's deal, with
	# its countdown
	var starter := Shop.starter_left_s()
	var d := Shop.deal("day")
	var title := I18n.t("Starter pack") if starter > 0 else I18n.t(d.deal[1])
	var tag := I18n.t("Once only") if starter > 0 else str(d.deal[4])
	col.add_child(UIKit.label(title.to_upper(), 20, UIKit.TEXT, true, 700))
	col.add_child(MobileUI.badge(Progression.fmt_left(starter if starter > 0 else int(d.left_s)), Color(0, 0, 0, 0.75), UIKit.TEXT, "clock"))
	row.add_child(col)
	row.add_child(MobileUI.badge(tag, UIKit.BAD))
	body.add_child(row)
	b.pressed.connect(func() -> void: open_store(app, "foryou" if starter > 0 else "deals"))
	return b

static func _tile(icon: String, title: String, sub: String, hot: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(86, 86)
	for st: String in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, UIKit.box(Color(0, 0, 0, 0.6 if st == "normal" else 0.8), MobileUI.GOLD if hot else Color(1, 1, 1, 0.15), 2 if hot else 1, 6))
	var col := UIW.vbox(0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(col)
	var ic := CenterContainer.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.add_child(MobileUI.Icon.make(icon, 34, MobileUI.GOLD if hot else UIKit.TEXT))
	col.add_child(ic)
	for t: Array in [[title.to_upper(), 14, UIKit.TEXT], [sub, 13, MobileUI.GOLD if hot else UIKit.SOFT]]:
		var l := UIKit.label(t[0], t[1], t[2], true, 600)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	b.add_child(col)
	b.pressed.connect(cb)
	return b

# ----------------------------------------------------------------- shared ---

static func nick() -> String:
	var a: Variant = Account.account()
	if a != null:
		return str(a.user.nick)
	var n := str(Settings.data.get("nickname", ""))
	return n if n != "" else I18n.t("Driver")

static func _cycle_car(step: int) -> void:
	var cars := CarsDb.selectable().filter(func(c: Dictionary) -> bool: return Garage.owns(c.id))
	if cars.is_empty():
		return
	var i := 0
	for k in cars.size():
		if cars[k].id == CarStudio.my_car().id:
			i = k
	Settings.data.lastCar = cars[posmod(i + step, cars.size())].id
	Settings.save()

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
