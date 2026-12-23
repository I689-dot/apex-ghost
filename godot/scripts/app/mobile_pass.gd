class_name MobilePass
extends RefCounted
## The season pass (the approved prototype, 2026-12-20: black and gold): the tier, its XP and the time left over the
## black car's photo, then the season's tiers on a strip, the free reward of each above its number and the premium one,
## gold, below. A tier is reached with pass XP (every offline session, goals, chests, the free bonus); a reached reward
## is claimed by a tap and flies to the wallet. The premium track is a preview: unlocking it would be a purchase (the
## store's checkout preview), so its rewards stay locked.

const BLACK := Color("0a0908")
const GOLD := Color("5a4208")
const PRICE := 9.99
## The car's photo at the top right (rem).
const PHOTO_W := 52.0
const REWARD := {"credits": "credit", "coins": "coin", "paint": "paint-brush"}

static func show(app: App) -> void:
	app.screen = "m_pass"
	app.back_to = func() -> void: app.show_menu()
	var p := MobileKit.page(app)
	var scr := MobileKit.screen
	MobileStage.show_photo(app, "pase", [[[[0.0, 1.0], [1.0 - PHOTO_W / scr.x, 1.0], [1.0 - 34.0 / scr.x, 0.0]], "right"],
		[[[0.0, 1.0], [1.0 - 20.5 / scr.y, 1.0], [1.0 - 14.0 / scr.y, 0.0]], "up"]], Vector2.ZERO, BLACK, PHOTO_W)
	MobileKit.top_bar(app, p, I18n.t("Season pass"), app.back_to)
	var tier := Progression.pass_tier()
	var premium := bool(Progression.data().passPremium)
	var buy: Control
	if premium:
		buy = MobileKit.tag(I18n.t("Premium"), Color("c98f10"), Color.WHITE, "crown")
	else:
		buy = MobileKit.btn(I18n.t("Premium {p}", {"p": StoreScreen.money(PRICE)}), "go", func() -> void: _premium(app), {"icon": "crown", "h": 4.0, "size": 1.5})
	var xp := MobileKit.row([MobileKit.bar(Progression.pass_into() / float(Progression.PASS_TIER_XP), MobileKit.GO),
		MobileKit.text("%d / %d XP" % [Progression.pass_into(), Progression.PASS_TIER_XP], 1.35, Color.WHITE, 700),
		MobileKit.row([MobileKit.icon("timer", 1.6, MobileKit.SOFT), MobileKit.text(Progression.fmt_left(Progression.pass_season_left_s()), 1.35, MobileKit.SOFT)], 0.4)], 1.2)
	xp.custom_minimum_size.x = MobileKit.r(36.0)
	xp.tooltip_text = I18n.t("Season ends in {t}", {"t": Progression.fmt_left(Progression.pass_season_left_s())})
	var head := MobileKit.row([MobileKit.title(I18n.t("Tier {n}", {"n": tier}), 4.0), buy], 2.0)
	var how := MobileKit.text(I18n.t("Pass XP from every offline race, the goals, the chests and the free bonus."), 1.2, MobileKit.SOFT)
	how.tooltip_text = how.text
	var h := clampf((scr.y - 23.4) * 0.5, 7.8, 15.0)
	MobileKit.pin(p, MobileKit.enter(MobileKit.col([head, xp, how], -0.2), "l"), "tl", MobileKit.PAD, 5.3)

	# the tiers: a column each, free above, premium below
	var cols: Array = [_room()]
	for t in range(1, Progression.PASS_TIERS + 1):
		var c := MobileKit.vbox(0.6)
		c.alignment = BoxContainer.ALIGNMENT_END
		c.add_child(_reward(app, t, false, h))
		var n := MobileKit.text(str(t), 1.3, MobileKit.INK if t <= tier else Color.WHITE, 800)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var mark := MobileKit.panel(n, Vector2.ZERO, MobileKit.GO if t <= tier else Color(0.067, 0.071, 0.086, 0.8), 0.5)
		mark.custom_minimum_size = MobileKit.v(2.8, 2.8)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		c.add_child(mark)
		c.add_child(_reward(app, t, true, h))
		cols.append(c)
	cols.append(_room())
	var strip := MobileKit.strip(cols, 0.9)
	MobileKit.centre_on(strip, cols[clampi(tier, 1, Progression.PASS_TIERS)])
	var track := MobileKit.inset(p, MobileKit.enter(strip, "b", 0.04), 0.0, scr.y - 1.4 - h * 2.0 - 4.6, 0.0, 1.0)
	track.mouse_filter = Control.MOUSE_FILTER_PASS
	app.set_ui(p)

## The strip's margin before its first tier and after its last.
static func _room() -> Control:
	var c := Control.new()
	c.custom_minimum_size.x = MobileKit.r(MobileKit.PAD - 0.9)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## A tier's reward: yellow round it when it can be claimed, ticked once claimed, a lock on the premium ones.
static func _reward(app: App, t: int, premium: bool, h: float) -> Control:
	var rw := Progression.pass_reward(t, premium)
	var can := Progression.pass_claimable(t, premium)
	var claimed := Progression.pass_claimed(t, premium)
	var locked := premium and not bool(Progression.data().passPremium)
	var words := I18n.t("Design {n}", {"n": int(rw[1])}) if rw[0] == "paint" else StoreScreen.fmt(int(rw[1]))
	var l := MobileKit.text(words, 1.3, Color.WHITE, 700)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ic := MobileKit.icon(REWARD.get(rw[0], "gift"), 4.0)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var c := MobileKit.col([ic, l], 0.3)
	c.alignment = BoxContainer.ALIGNMENT_CENTER
	if claimed:
		c.modulate.a = 0.5
	var b := MobileKit.Tap.new(MobileKit.box(GOLD if premium else MobileKit.PANEL2, 0.9, Vector2.ZERO, 0.25 if can else 0.0, MobileKit.GO), c, MobileKit.v(9.4, h))
	b.tooltip_text = Progression.reward_text(rw)
	if claimed or locked:
		var mark := MobileKit.icon("check" if claimed else "lock-simple", 1.7, MobileKit.BUY if claimed else Color.WHITE)
		mark.size = mark.custom_minimum_size
		mark.position = MobileKit.v(9.4 - 2.2, 0.5)
		b.add_child(mark)
	b.pressed.connect(func() -> void:
		if can:
			MobileHome.claim(app, func() -> Array:
				var got := Progression.claim_pass(t, premium)
				_put_back(b, _reward(app, t, premium, h))
				# credits and coins fly; anything else says what it is (coins of an account are the server's to give)
				return [] if got.is_empty() or got[0] == "credits" or (got[0] == "coins" and not StoreScreen.signed_in()) else [[MobileHome.reward_icon(str(got[0])), Progression.reward_text(got)]])
		elif claimed:
			app.toast(I18n.t("Claimed"))
		elif locked:
			_premium(app)
		else:
			app.toast(I18n.t("Reach tier {n} to claim this.", {"n": t})))
	b.pressed.connect(UIW.rest_spending)
	return b

## The claimed reward drawn again in its place, the pad's focus with it.
static func _put_back(old: Control, new: Control) -> void:
	var at := old.get_index()
	var c := old.get_parent()
	var ring := old.has_focus()
	var hidden := ring and not old.has_focus(true)
	old.hide()
	old.queue_free()
	c.add_child(new)
	c.move_child(new, at)
	if ring:
		new.grab_focus(hidden)

## What the premium track gives and its price: on to the checkout preview.
static func _premium(app: App) -> void:
	var m := MobileKit.modal(app, I18n.t("Premium pass"), Callable(), 56.0, "premium")
	var b: VBoxContainer = m.body
	# the black and gold car along the top, its nose at the right
	b.add_child(MobileKit.card_face(null, {"photo": "pass_premium", "focus": Vector2(0.62, 0.52), "color": BLACK, "shade": [[0.0, 0.0], [1.0, 0.0]], "h": 11.0}))
	# what it gives, two by two (four lines under the photo would not fit a phone's height)
	var perks := GridContainer.new()
	perks.columns = 2
	perks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	perks.add_theme_constant_override("h_separation", roundi(MobileKit.r(1.4)))
	perks.add_theme_constant_override("v_separation", roundi(MobileKit.r(0.8)))
	for l: Array in [["credit", I18n.t("Twice the credits on every tier")], ["paint-brush", I18n.t("Exclusive paint designs")], ["coin", I18n.t("Coins on the last tiers")], ["check", I18n.t("Rewards of the tiers already reached at once")]]:
		var words := MobileKit.wrap(MobileKit.text(l[1], 1.4, Color.WHITE, 700))
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var line := MobileKit.row([MobileKit.icon(l[0], 2.4, MobileKit.GO), words], 0.9)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		perks.add_child(line)
	b.add_child(perks)
	var go := MobileKit.btn(StoreScreen.money(PRICE), "buy", func() -> void:
		m.close.call()
		StoreScreen.checkout(app, I18n.t("Premium pass"), [[I18n.t("This season's premium track")], [I18n.t("Rewards of the tiers already reached at once")]], PRICE), {"tip": I18n.t("Unlock")})
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_child(MobileKit.row([MobileKit.btn(I18n.t("Not now"), "dark", m.close, {"w": 14.0}), go]))
	UIW.focus_first.call_deferred(b)
