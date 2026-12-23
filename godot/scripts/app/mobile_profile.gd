class_name MobileProfile
extends RefCounted
## The phone's driver (docs/prompts/mobile-f2p-pass.md 5; the look: the approved prototype, 2026-12-20): who you are
## (helmet, flag, level, rank, player ID), your numbers and your most driven car; then the career (licence, safety and
## driver ratings, the online licence, the ranks), the badges, the online ranking and the lap records, a tab each. On
## the PC they are CareerScreen and SocialUI.records_modal; the numbers are the same (CareerData, the server's). Opened
## from the home's driver card. The last tab is your sessions' replays (ReplaysUI).

const TABS := [["driver", "Driver"], ["career", "Career"], ["badges", "Badges"], ["ranking", "Ranking"], ["records", "Records"], ["replays", "Replays"]]
const TOP := 6.4
const BAD := Color("ff8d86")
## A badge's medal by the XP it gives (the harder ones give more): bronze up to the first, silver up to the second, gold above.
const MEDAL_XP := [200, 400]
## A licence card's photo: dark enough for its words, a shade over it all the same (the bar and the note on the right).
const LICENCE_SHADE := [[0.0, 0.78], [0.45, 0.45], [1.0, 0.25]]

static func show(app: App, tab: String = "driver") -> void:
	app.screen = "m_profile"
	app.back_to = func() -> void: app.show_menu()
	var p := MobileKit.page(app)
	MobileStage.show_flat(app, I18n.t("Driver").to_upper())
	var tabs := MobileKit.hbox(0.0)
	MobileKit.top_bar(app, p, I18n.t("Driver"), app.back_to, [tabs])
	var body := MobileKit.slot(p)
	var st := {"tab": tab}
	var _self := {}
	_self.open = func(key: String) -> void:
		st.tab = key
		_self.draw.call("r")
	_self.draw = func(from: String) -> void:
		for c in tabs.get_children():
			c.hide()
			c.queue_free()
		var bar := MobileKit.tabs(TABS.map(func(t: Array) -> Array: return [t[0], I18n.t(t[1])]), st.tab, _self.open)
		# (as high as the back arrow beside it)
		for b: MobileKit.Tap in bar.get_child(0).get_children():
			b.base.y = MobileKit.r(3.1)
			b.custom_minimum_size.y = b.base.y
		tabs.add_child(bar)
		MobileKit.refill(body, func(s: Control) -> void:
			var c: Control = ReplaysUI.phone_tab(app, func() -> void: show(app, "replays")) if st.tab == "replays" else {"career": _career, "badges": _badges, "ranking": _ranking, "records": _records}.get(st.tab, _driver).call(app, _self)
			MobileKit.inset(s, c, MobileKit.PAD, TOP, MobileKit.PAD, 1.6)
			if from != "":
				MobileKit.enter(c, from))
	_self.draw.call("b")
	app.set_ui(p)
	# the online licence: the server's wallet (fetched at most every 20 s), shown once it is in
	StoreScreen.refresh(func() -> void: if is_instance_valid(p) and app.screen == "m_profile" and st.tab == "career": _self.draw.call(""))

## A dark card of the page: its title, its content below.
static func _card(title: String, share: float = 1.0) -> PanelContainer:
	var c := MobileKit.vbox(0.5)
	if title != "":
		c.add_child(MobileKit.title(title, 2.0))
	var p := MobileKit.panel(c, Vector2(1.4, 1.0), MobileKit.PANEL, 1.2)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = share
	return p

static func _in(card: PanelContainer) -> VBoxContainer:
	return card.get_child(0) as VBoxContainer

## A big number over its name.
static func _stat(value: String, name: String, size: float = 2.8) -> Control:
	var c := MobileKit.col([MobileKit.title(value, size), MobileKit.text(name, 1.3, MobileKit.SOFT)], -0.5)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c

static func _licence_tag(lic: String) -> Control:
	return MobileKit.tag(I18n.t(CareerData.LICENCE_NAME.get(lic, lic)), Color(CareerData.LICENCE_COLOUR.get(lic, "#8b9099")))

# ---------------------------------------------------------------- driver ---

static func _driver(app: App, ctl: Dictionary) -> Control:
	var c := CareerData.load_career()
	return MobileKit.row([_who(app, c), _numbers(c, ctl), _most_driven(app, c, ctl)], 1.0)

static func _who(app: App, c: Dictionary) -> Control:
	var lv: Dictionary = CareerData.level_of(c.xp)
	var rk := CareerData.rank_of(int(lv.level))
	var a: Variant = Account.account()
	var v := MobileKit.vbox(0.1)
	v.alignment = BoxContainer.ALIGNMENT_END
	var line := MobileKit.row([MobileKit.text(I18n.t("Level {n}", {"n": lv.level}), 1.45, Color.WHITE, 700), MobileKit.text(I18n.t(rk.name), 1.45, rk.colour, 700)], 0.8)
	var cc := str(a.user.get("country", "")) if a != null and a.user.get("country") != null else ""
	if cc != "":
		line.add_child(MobileKit.flag(cc, 1.5))
		line.move_child(line.get_child(-1), 0)
	# the driver's rank emblem beside the name
	var who := MobileKit.col([MobileKit.trim(MobileKit.title(MobileHome.nick(), 2.6)), line], 0.1)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(MobileKit.row([emblem(int(rk.index), 5.0), who], 0.8))
	v.add_child(MobileKit.row([MobileKit.text(I18n.t("Level {n}", {"n": int(lv.level) + 1}), 1.25, MobileKit.SOFT), MobileKit.gap(),
		MobileKit.text("%s / %s XP" % [StoreScreen.fmt(int(lv.into)), StoreScreen.fmt(int(lv.need))], 1.25, Color.WHITE, 700)]))
	v.add_child(MobileKit.bar(float(lv.into) / float(lv.need), MobileKit.GO, 0.8))
	if a != null:
		# friends add each other by driver name (unique per account: Account.add_friend), so the name is the player ID
		var nick := str(a.user.nick)
		var small := {"h": 3.7, "size": 1.3}
		var invite := MobileKit.btn(I18n.t("Invite"), "dark", func() -> void:
			DisplayServer.clipboard_set(I18n.t("Race me in GridCorsa! Add me as {nick}, and use my invite code {code} for free coins.", {"nick": nick, "code": StoreScreen.my_invite().code}))
			app.toast(I18n.t("Invite copied: paste it in a message to a friend.")), small.merged({"tip": I18n.t("Invite a friend")}))
		var copy := MobileKit.btn(I18n.t("Copy ID"), "dark", func() -> void: MobileFriends.copy_id(app), small)
		var friends := MobileKit.square("users-three", I18n.t("Friends"), func() -> void: MobileFriends.show(app), false, Color.WHITE, MobileKit.INK)
		for b: Control in [invite, copy]:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(MobileKit.pad(MobileKit.row([invite, copy, friends], 0.6), 0.0, 0.8, 0.0, 0.0))
	else:
		v.add_child(MobileKit.wrap(MobileKit.text(I18n.t("Sign in to get a player ID your friends can add."), 1.3, MobileKit.SOFT)))
	var f := MobileKit.card_face(v, {"photo": "piloto", "focus": Vector2(0.5, 0.42), "shade": [[0.0, 0.97], [0.36, 0.9], [0.52, 0.45], [0.66, 0.0]], "pad": Vector2(1.4, 1.3)})
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return f

static func _numbers(c: Dictionary, ctl: Dictionary) -> Control:
	var card := _card(I18n.t("Progress"), 1.1)
	var races := int(c.races)
	var all := [[str(races), I18n.t("Races")], [str(int(c.wins)), I18n.t("Wins")], [str(int(c.podiums)), I18n.t("Podiums")], [str(int(c.poles)), I18n.t("Poles")],
		[StoreScreen.fmt(roundi(float(c.km))), I18n.t("km driven")], [str(int(c.cleanLaps)), I18n.t("Clean laps")]]
	for from: int in [0, 3]:
		var r := MobileKit.hbox(0.8)
		for s: Array in all.slice(from, from + 3):
			r.add_child(_stat(s[0], s[1]))
		r.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
		_in(card).add_child(r)
	var lic := MobileKit.row([_licence_tag(str(c.licence)), MobileKit.text(I18n.t("Safety {sr}", {"sr": "%.2f" % float(c.sr)}), 1.35, Color.WHITE, 700),
		MobileKit.text(I18n.t("Rating {r}", {"r": int(c.get("rating", CareerData.RATING_START))}), 1.35, Color.WHITE, 700)], 1.0)
	_in(card).add_child(lic)
	var full := MobileKit.btn(I18n.t("Full career"), "dark", func() -> void: ctl.open.call("career"), {"h": 3.9, "size": 1.35})
	_in(card).add_child(full)
	return card

static func _most_driven(_app: App, c: Dictionary, ctl: Dictionary) -> Control:
	var card := _card(I18n.t("Most driven"))
	var md := Progression.most_driven()
	var car := CarsDb.by_id(md) if md != "" else CarStudio.my_car()
	if not car.is_empty():
		_in(card).add_child(MobileStore.big(MobileStore.car_picture(car), 1.25, 1.5))
		_in(card).add_child(MobileKit.trim(MobileKit.text(str(car.name), 1.55, Color.WHITE, 700)))
		var n := int((Progression.data().carUse as Dictionary).get(car.id, 0))
		_in(card).add_child(MobileKit.text(I18n.t("1 race") if n == 1 else I18n.t("{n} races", {"n": n}), 1.3, MobileKit.SOFT))
	var got: Array = c.get("achievements", [])
	# the badges earned last, five at most; the rest of the row greyed
	var row := MobileKit.hbox(0.0)
	for i in 5:
		var earned := i < mini(5, got.size())
		var ic := medal(_achievement(str(got[got.size() - 1 - i])) if earned else ["", "", "", 0], earned, 3.0)
		if not earned:
			ic.modulate.a = 0.6
		ic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(ic)
	_in(card).add_child(row)
	_in(card).add_child(MobileKit.btn(I18n.t("Badges, {n} of {m}", {"n": got.size(), "m": CareerData.ACHIEVEMENTS.size()}), "dark", func() -> void: ctl.open.call("badges"), {"h": 3.9, "size": 1.35}))
	return card

# ---------------------------------------------------------------- badges ---

## An achievement's icon, by what it is about.
static func badge_icon(id: String) -> String:
	for k: Array in [["win_", "flag-checkered"], ["wins", "crown"], ["first_win", "trophy"], ["podium", "medal"], ["clean", "sparkle"], ["km_", "road-horizon"], ["licence", "steering-wheel"],
			["pole", "timer"], ["pbs", "timer"], ["circuits", "globe-hemisphere-west"], ["level", "star"], ["rating", "gauge"], ["hat", "fire"], ["flag", "flag-checkered"], ["comeback", "lightning"]]:
		if id.contains(k[0]):
			return k[1]
	return "trophy"

## A badge's achievement ([id, name, what it takes, XP]), by its id.
static func _achievement(id: String) -> Array:
	for a: Array in CareerData.ACHIEVEMENTS:
		if a[0] == id:
			return a
	return [id, "", "", 0]

## A badge: its icon on its medal (MEDAL_XP); not earned, a padlock on the medal greyed.
static func medal(a: Array, done: bool, size: float) -> TextureRect:
	var xp := int(a[3])
	var disc := MobileKit.picture("medal_bronze" if xp <= MEDAL_XP[0] else ("medal_silver" if xp <= MEDAL_XP[1] else "medal_gold"), size, size)
	disc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not done:
		disc.self_modulate = Color(0.4, 0.41, 0.45)
	var mid := CenterContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(mid)
	mid.add_child(MobileKit.icon(badge_icon(str(a[0])) if done else "lock-simple", size * 0.48, Color(MobileKit.INK, 0.88) if done else Color("17181c")))
	disc.add_child(mid)
	return disc

## Every badge, the earned ones first.
static func _badges(_app: App, _ctl: Dictionary) -> Control:
	var got: Array = CareerData.load_career().get("achievements", [])
	var grid := GridContainer.new()
	grid.columns = 3
	for k: String in ["h_separation", "v_separation"]:
		grid.add_theme_constant_override(k, roundi(MobileKit.r(0.8)))
	var mine := CareerData.ACHIEVEMENTS.filter(func(a: Array) -> bool: return got.has(a[0]))
	for a: Array in mine + CareerData.ACHIEVEMENTS.filter(func(x: Array) -> bool: return not got.has(x[0])):
		var done := got.has(a[0])
		var words := MobileKit.col([MobileKit.wrap(MobileKit.text(I18n.t(a[1]), 1.4, Color.WHITE, 700)), MobileKit.wrap(MobileKit.text(I18n.t(a[2]), 1.2, MobileKit.SOFT))], 0.0)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		var p := MobileKit.panel(MobileKit.row([medal(a, done, 3.6), words,
			MobileKit.text("+%d XP" % a[3], 1.2, MobileKit.GO if done else MobileKit.SOFT, 700)], 1.0), Vector2(1.2, 0.6), MobileKit.PANEL, 0.9)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.custom_minimum_size.y = MobileKit.r(5.4)
		grid.add_child(p)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := MobileKit.tag(I18n.t("{n} of {m} earned", {"n": got.size(), "m": CareerData.ACHIEVEMENTS.size()}), MobileKit.INK, Color.WHITE, "medal")
	return MobileKit.list([head, grid], 0.8)

# ---------------------------------------------------------------- career ---

static func _career(_app: App, _ctl: Dictionary) -> Control:
	var c := CareerData.load_career()
	var lics := MobileKit.vbox(0.8)
	lics.add_child(_licence(I18n.t("Career licence"), str(c.licence), float(c.sr), I18n.t("Drive clean: every corner without an incident counts."), "licence_career"))
	var on := StoreScreen.online_licence()
	if not on.is_empty():
		var last: Variant = on.get("srLast")
		lics.add_child(_licence(I18n.t("Online licence"), str(on.licence), float(on.sr),
			(I18n.t("Last session {d}", {"d": "%+.2f" % float(last)}) + ". " if last != null else "") + I18n.t("Off the track 1 point, contact 4, a reset 4."), "licence_online"))
	for l: Control in lics.get_children():
		l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lics.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := MobileKit.list([lics])
	left.get_child(0).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var races := int(c.races)
	var rest := _card(I18n.t("Career stats"))
	for r: Array in [[I18n.t("Driver Rating"), str(int(c.get("rating", CareerData.RATING_START)))], [I18n.t("Win rate"), ("%d %%" % roundi(100.0 * c.wins / races)) if races > 0 else "–"],
			[I18n.t("Sessions"), str(int(c.sessions))], [I18n.t("Personal bests"), str(int(c.get("pbs", 0)))], [I18n.t("Credits"), StoreScreen.fmt(Progression.credits())]]:
		var line := MobileKit.row([MobileKit.trim(MobileKit.text(r[0], 1.4, MobileKit.SOFT)), MobileKit.title(r[1], 1.8)])
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_in(rest).add_child(line)
	return MobileKit.row([left, rest, _ranks(c)], 1.0)

## A licence over its photo: its class, the Safety Rating on its way to the next one.
static func _licence(head: String, lic: String, sr: float, note: String, photo: String) -> Control:
	var c := MobileKit.vbox(0.5)
	c.add_child(MobileKit.title(head, 2.0))
	var target := 3.0 if lic == "R" else 4.0
	c.add_child(MobileKit.row([_licence_tag(lic), MobileKit.gap(), MobileKit.text(I18n.t("Safety Rating"), 1.3, MobileKit.SOFT), MobileKit.title("%.2f" % sr, 2.2)], 0.8))
	c.add_child(MobileKit.bar(sr / target, MobileKit.GO, 0.8))
	c.add_child(MobileKit.wrap(MobileKit.text((I18n.t("Promotion at {sr}", {"sr": "%.2f" % target}) if lic != "P" else I18n.t("The top licence")) + ". " + note, 1.2, MobileKit.SOFT)))
	var card := MobileKit.card_face(c, {"photo": photo, "shade": LICENCE_SHADE, "color": MobileKit.PANEL, "pad": Vector2(1.4, 1.0)})
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return card

## A rank's emblem (ui/menu/rank_<its name>), `size` rem square at most.
static func emblem(index: int, size: float) -> TextureRect:
	var e := MobileKit.picture("rank_" + str(CareerData.RANKS[index][1]).to_lower().replace(" ", "_"), size, size)
	e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return e

## The ranks under yours, its emblem large; each with its emblem, yours lit, the ones behind you ticked, the ones ahead dim.
static func _ranks(c: Dictionary) -> Control:
	var lv: Dictionary = CareerData.level_of(c.xp)
	var rank := CareerData.rank_of(int(lv.level))
	var card := _card(I18n.t("Ranks"))
	var mine := MobileKit.col([MobileKit.trim(MobileKit.title(I18n.t(rank.name), 1.9, rank.colour)),
		MobileKit.wrap(MobileKit.text(I18n.t("Next rank at level {n}", {"n": rank.next}) if int(rank.next) > 0 else I18n.t("Top rank"), 1.25, MobileKit.SOFT))], 0.0)
	mine.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_in(card).add_child(MobileKit.row([emblem(int(rank.index), 4.6), mine], 0.8))
	var rows: Array = []
	for i in CareerData.RANKS.size():
		var r: Array = CareerData.RANKS[i]
		var on: bool = i == rank.index
		var fg := MobileKit.INK if on else (Color.WHITE if i < int(rank.index) else MobileKit.SOFT)
		var e := emblem(i, 2.5)
		if i > int(rank.index):
			e.modulate = Color(1, 1, 1, 0.55)
		var line := MobileKit.row([e, MobileKit.trim(MobileKit.text(I18n.t(r[1]), 1.4, fg, 700)), MobileKit.text(I18n.t("Level {n}", {"n": r[0]}), 1.25, fg)], 0.8)
		if i < int(rank.index):
			line.add_child(MobileKit.icon("check", 1.5, MobileKit.BUY))
		var p := MobileKit.panel(line, Vector2(0.7, 0.1), Color.WHITE if on else Color(1, 1, 1, 0.05), 0.6)
		p.custom_minimum_size.y = MobileKit.r(2.9)
		rows.append(p)
	_in(card).add_child(MobileKit.list(rows, 0.4))
	return card

# --------------------------------------------------------------- ranking ---

static func _message(t: String) -> Control:
	var l := MobileKit.wrap(MobileKit.text(t, 1.5, MobileKit.SOFT))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return MobileKit.panel(l, Vector2(2.0, 1.6))

static func _refill(list: ScrollContainer, rows: Array) -> void:
	var col := list.get_child(0)
	for c in col.get_children():
		col.remove_child(c)
		c.queue_free()
	for r: Control in rows:
		col.add_child(r)

## One line of a table: cells [words, width in rem (0: what is left), centred]; yours is white.
static func _line(cells: Array, mine: bool, head: bool = false) -> Control:
	var r := MobileKit.hbox(1.0)
	for cell: Array in cells:
		var fg := MobileKit.INK if mine else (MobileKit.SOFT if head else Color.WHITE)
		var l := MobileKit.trim(MobileKit.text(str(cell[0]), 1.2 if head else 1.4, fg, 800 if mine else 600))
		if float(cell[1]) > 0.0:
			l.size_flags_horizontal = Control.SIZE_FILL
			l.custom_minimum_size.x = MobileKit.r(cell[1])
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if cell.size() > 2 else HORIZONTAL_ALIGNMENT_LEFT
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(l)
	if head:
		return MobileKit.pad(r, 1.2, 0.0, 1.2, 0.0)
	var p := MobileKit.panel(r, Vector2(1.2, 0.2), Color.WHITE if mine else MobileKit.PANEL, 0.7)
	p.custom_minimum_size.y = MobileKit.r(3.6)
	return p

## The online ranking: the drivers by Driver Rating (everyone, or me and my friends), my place in it.
static func _ranking(_app: App, _ctl: Dictionary) -> Control:
	if Account.account() == null:
		var m := _message(I18n.t("You are playing offline: the ranking needs the game server."))
		m.custom_minimum_size.x = MobileKit.r(minf(50.0, MobileKit.screen.x - 12.0))
		return MobileFriends.offline_card(m)
	var list := MobileKit.list([], 0.4)
	var mine := MobileKit.tag("", MobileKit.INK)
	mine.visible = false
	var head := MobileKit.hbox(1.0)
	var st := {"scope": "global"}
	var _self := {}
	_self.load = func(scope: String) -> void:
		st.scope = scope
		for c in head.get_children():
			if c != mine:
				c.hide()
				c.queue_free()
		head.add_child(MobileKit.tabs([["global", I18n.t("Everyone"), "globe-hemisphere-west"], ["friends", I18n.t("Friends"), "users-three"]], scope, _self.load))
		head.add_child(MobileKit.gap())
		head.move_child(mine, -1)
		_refill(list, [_message(I18n.t("Loading…"))])
		var r: Dictionary = await Account.ranking(scope)
		if not is_instance_valid(list) or st.scope != scope:
			return
		ranking_rows(list, mine, r)
	head.add_child(mine)
	_self.load.call("global")
	var note := MobileKit.wrap(MobileKit.text(I18n.t("Online races against people move your Driver Rating: up for finishing ahead of the field's middle, down behind it, more in a bigger field."), 1.2, MobileStage.ink_on_wall(CarStudio.my_livery())))
	return MobileKit.col([head, list, note], 0.7)

static func ranking_rows(list: ScrollContainer, mine: Control, r: Dictionary) -> void:
	if not r.ok:
		_refill(list, [_message(ErrorText.plain(I18n.t(str(r.error))))])
		return
	var me: Variant = r.data.get("me")
	mine.visible = me != null
	if me != null:
		(mine.find_children("*", "Label", true, false)[0] as Label).text = I18n.t("You: {rank} with {rating}, {n} races", {"rank": "#%d" % int(me.rank), "rating": int(me.rating), "n": int(me.races)})
	var rows: Array = r.data.get("rows", [])
	if rows.is_empty():
		_refill(list, [_message(I18n.t("Nobody has raced online yet: be the first."))])
		return
	var a: Variant = Account.account()
	var my_nick := str(a.user.nick) if a != null else ""
	var out: Array = [_line([["#", 3.4], [I18n.t("Driver"), 0.0], [I18n.t("Country"), 6.0], [I18n.t("Licence"), 8.0], [I18n.t("Races"), 6.0, true], [I18n.t("Rating"), 6.0, true]], false, true)]
	for i in rows.size():
		var e: Dictionary = rows[i]
		out.append(_line([[i + 1, 3.4], [str(e.nick) + (" · " + str(e.abbr) if e.get("abbr") else ""), 0.0], [str(e.country) if e.get("country") else "–", 6.0],
			["%s %.2f" % [str(e.licence), float(e.get("sr", CareerData.SR_START))] if e.get("licence") else "–", 8.0], [int(e.races), 6.0, true], [int(e.rating), 6.0, true]], str(e.nick) == my_nick))
	_refill(list, out)

# --------------------------------------------------------------- records ---

## The lap records of a circuit (a car or all, everyone or friends, dry or wet) and your own best laps.
static func _records(app: App, _ctl: Dictionary) -> Control:
	var st := {"track": str(app.track_index[0].id), "car": "", "scope": "global", "wet": false}
	for t: Dictionary in app.track_index:
		if t.get("default", false):
			st.track = t.id
	var tracks := app.track_index.map(func(t: Dictionary) -> Array: return [t.id, I18n.t(str(t.name))])
	var cars: Array = [["", I18n.t("All cars")]]
	for c: Dictionary in app.cars.cars:
		if c.role != "safety":
			cars.append([c.id, c.name])
	var list := MobileKit.list([], 0.4)
	var bar := MobileKit.hbox(0.8)
	var _self := {"n": 0}
	_self.load = func() -> void:
		for c in bar.get_children():
			c.hide()
			c.queue_free()
		bar.add_child(_choice(app, "flag-checkered", I18n.t("Circuit"), tracks, st, "track", _self.load))
		bar.add_child(_choice(app, "car-profile", I18n.t("Car"), cars, st, "car", _self.load))
		bar.add_child(MobileKit.tabs([["global", I18n.t("Everyone")], ["friends", I18n.t("Friends")]], st.scope, func(k: String) -> void: st.scope = k; _self.load.call()))
		bar.add_child(MobileKit.tabs([[false, I18n.t("Dry")], [true, I18n.t("Wet")]], st.wet, func(k: bool) -> void: st.wet = k; _self.load.call()))
		_refill(list, [_message(I18n.t("Loading…"))])
		# (only the answer to the last choice is shown)
		_self.n += 1
		var n: int = _self.n
		var rows: Array = await Account.records(st)
		if is_instance_valid(list) and _self.n == n:
			record_rows(list, rows)
	_self.load.call()
	var mine := _card(I18n.t("Your best laps"))
	mine.size_flags_horizontal = Control.SIZE_FILL
	mine.custom_minimum_size.x = MobileKit.r(27.0)
	_my_laps(app, _in(mine))
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var below := MobileKit.row([list, mine], 1.0)
	below.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return MobileKit.col([bar, below], 0.8)

static func record_rows(list: ScrollContainer, rows: Array) -> void:
	if rows.is_empty():
		_refill(list, [_message(I18n.t("No laps here yet. Set the first one!"))])
		return
	var best := float(rows[0].lapMs)
	var out: Array = [_line([["#", 2.6], [I18n.t("Driver"), 0.0], [I18n.t("Car"), 12.0], [I18n.t("Lap"), 7.0, true], [I18n.t("Gap"), 5.4, true]], false, true)]
	for r: Dictionary in rows:
		out.append(_line([[int(r.position), 2.6], [r.nick, 0.0], [MobileStore.short_car(CarsDb.by_id(str(r.carId))), 12.0], [UIKit.fmt_lap(r.lapMs), 7.0, true],
			["" if int(r.position) == 1 else "+%.3f" % ((float(r.lapMs) - best) / 1000.0), 5.4, true]], bool(r.get("me", false))))
	_refill(list, out)

static func _name(options: Array, key: String) -> String:
	for o: Array in options:
		if str(o[0]) == key:
			return str(o[1])
	return key

static func _my_laps(app: App, into: VBoxContainer) -> void:
	if Account.account() == null:
		into.add_child(MobileKit.wrap(MobileKit.text(I18n.t("Sign in to see your career."), 1.4, MobileKit.SOFT)))
		return
	var s: Dictionary = await Account.stats()
	if not is_instance_valid(into):
		return
	var best: Array = s.get("best", [])
	var n := MobileKit.text(I18n.t("{r} online races, {w} wins, {l} timed laps", {"r": int(s.get("races", 0)), "w": int(s.get("wins", 0)), "l": int(s.get("laps", 0))}), 1.25, MobileKit.SOFT)
	into.add_child(n)
	if best.is_empty():
		into.add_child(MobileKit.text(I18n.t("No timed laps yet."), 1.4, MobileKit.SOFT))
		return
	var rows := best.map(func(b: Dictionary) -> Control:
		return MobileKit.panel(MobileKit.row([MobileKit.trim(MobileKit.text(MobileModes.short_name(app, str(b.trackId)), 1.35)), MobileKit.text(UIKit.fmt_lap(b.lapMs), 1.4, Color.WHITE, 700)], 0.8), Vector2(0.9, 0.3), Color(1, 1, 1, 0.06), 0.6))
	into.add_child(MobileKit.list(rows, 0.4))

## A choice from a list: the button with what is chosen, the list in a window.
static func _choice(app: App, icon: String, head: String, options: Array, st: Dictionary, key: String, then: Callable) -> Control:
	var now := _name(options, str(st[key]))
	var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.9, Vector2(1.2, 0.0)), MobileKit.row([MobileKit.icon(icon, 1.8), MobileKit.trim(MobileKit.text(now, 1.35, Color.WHITE, 700)), MobileKit.icon("caret-right", 1.4, MobileKit.SOFT)], 0.8), MobileKit.v(0.0, 4.5))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = head
	b.pressed.connect(func() -> void:
		var m := MobileKit.modal(app, head, Callable(), 64.0, "choice")
		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for k: String in ["h_separation", "v_separation"]:
			grid.add_theme_constant_override(k, roundi(MobileKit.r(0.6)))
		for o: Array in options:
			var lit := str(o[0]) == str(st[key])
			var t := MobileKit.Tap.new(MobileKit.box(Color.WHITE if lit else Color(1, 1, 1, 0.08), 0.7, Vector2(1.2, 0.0)), MobileKit.trim(MobileKit.text(str(o[1]), 1.4, MobileKit.INK if lit else Color.WHITE, 700)), MobileKit.v(0.0, 4.2))
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			t.pressed.connect(func() -> void:
				st[key] = o[0]
				m.close.call()
				then.call())
			grid.add_child(UIW.default_focus(t) if lit else t)
		var l := MobileKit.list([grid])
		l.custom_minimum_size.y = MobileKit.r(minf(MobileKit.screen.y - 12.0, ceilf(options.size() / 2.0) * 4.8))
		(m.body as Control).add_child(l)
		UIW.focus_first.call_deferred(m.body))
	return b
