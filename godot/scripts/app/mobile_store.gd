class_name MobileStore
extends RefCounted
## The phone store (docs/prompts/mobile-f2p-pass.md 22, 23, 25, 27-31, E; the new look: the approved prototype,
## 2026-12-20): the categories down the left, the offers as picture cards on a strip at the right, each with a tag
## ("-50 %", "Most popular"), the time it has left and a green price; what costs money says so. "For you" holds the
## starter pack and the day's, week's and month's deals (credits are sold in those only), then Cars, Coins, Paint, VIP,
## Free, Codes. Money is not taken (checkout below, a preview) until Google Play Billing is set up with the user's OK;
## credits, blueprints and free packs are real (Shop, Garage). The screen keeps its state to itself.

const CATS := [["foryou", "For you", "star"], ["cars", "Cars", "car-profile"], ["coins", "Coins", "coins"], ["cosmetics", "Paint", "paint-brush"],
	["vip", "VIP", "crown"], ["free", "Free", "gift"], ["codes", "Codes", "envelope-simple"]]
const TOP := 6.6
const RAIL := 15.0
## The shades over an offer's picture (MobileKit.shade): an upright one, the wide starter pack.
const UP := [[0.0, 0.96], [0.22, 0.96], [0.42, 0.72], [0.6, 0.0]]
const WIDE := [[0.0, 0.95], [0.14, 0.95], [0.3, 0.8], [0.54, 0.0]]
## What lies behind a heap of coins.
const GOLD := [Color("b06a09"), Color("2c1a06")]
## A deal's photo (ui/menu).
const DEAL_LOOK := {"d_cr": "shop_crate", "d_bp": "shop_blueprints", "d_mix": "tienda_pit", "w_bp": "tienda_planos", "w_cr": "shop_vault", "m_big": "shop_stockpile"}
## The upright offer photos (9:16: the thing in their upper part, dark ground under it for the words): the top kept.
const TALL := Vector2(0.5, 0.36)

static func show(app: App, cat: String = "foryou") -> void:
	Shop.opened()
	app.screen = "m_store"
	app.back_to = func() -> void: app.show_menu()
	var p := MobileKit.page(app)
	MobileStage.show_flat(app, I18n.t("Shop").to_upper())
	MobileKit.top_bar(app, p, I18n.t("Shop"), app.back_to)
	# (the deals are in For you, beside the starter pack)
	var st := {"cat": "foryou" if cat == "deals" else cat}
	var rail := MobileKit.slot(p)
	var body := MobileKit.slot(p)
	# (a lambda captures by value: it reaches itself through this dictionary)
	var _self := {}
	_self.open = func(key: String) -> void:
		st.cat = key
		_self.draw.call("r")
	# `from`: where the offers come in from; "": drawn again in their place (something claimed)
	_self.draw = func(from: String) -> void:
		if not is_instance_valid(p):
			return
		MobileKit.refill(rail, func(s: Control) -> void:
			var items := CATS.map(func(c: Array) -> Array: return [c[0], I18n.t(c[1]), c[2], "dot" if _dot(c[0]) else ""])
			MobileKit.pin(s, MobileKit.rail(items, st.cat, _self.open, RAIL - 1.0, 4.0), "tl", MobileKit.PAD, TOP))
		var at := 0
		if from == "":
			for old: Node in body.find_children("*", "ScrollContainer", true, false):
				at = (old as ScrollContainer).scroll_horizontal
		MobileKit.refill(body, func(s: Control) -> void:
			var c := _body(app, st.cat, _self)
			MobileKit.inset(s, c, MobileKit.PAD + RAIL + 0.9, TOP, 0.0 if c is ScrollContainer else MobileKit.PAD, 1.6)
			if from != "":
				MobileKit.enter(c, from)
			elif c is ScrollContainer:
				c.set_deferred("scroll_horizontal", at))
	_self.draw.call("r")
	MobileKit.enter(rail, "l")
	app.set_ui(p)
	# signed in: the server's coins and invite (the phone showed the preview's balance until a code was redeemed)
	StoreScreen.refresh(func() -> void:
		if is_instance_valid(p) and app.screen == "m_store":
			MobileKit.wallet_now(app)
			if st.cat == "codes":
				_self.draw.call(""))

static func _dot(key: String) -> bool:
	match key:
		"free": return Shop.has_free()
		"foryou": return Shop.starter_left_s() > 0
	return false

static func _body(app: App, cat: String, ctl: Dictionary) -> Control:
	var redraw := func() -> void: ctl.draw.call("")
	match cat:
		"cars": return _strip(_cars(app))
		"coins": return _strip(_coins(app))
		"cosmetics": return _strip(_paint(app, redraw))
		"vip": return _vip(app)
		"free": return _strip(_free(app, redraw))
		"codes": return _codes(app)
	return _strip(_for_you(app, ctl))

## The offers side by side, off the right edge of the screen; room after the last one.
static func _strip(cards: Array) -> ScrollContainer:
	var end := Control.new()
	end.custom_minimum_size.x = MobileKit.r(MobileKit.PAD - 0.9)
	end.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return MobileKit.strip(cards + [end])

# ----------------------------------------------------------------- cards ---

## An offer: its tags on top, a picture, the title, a line, then what it costs. opts: tags ([Control]), picture (a
## Control in the middle), photo / focus / glow / color / edge / shade (MobileKit.card_face), size (the title's), money.
static func _card(w: float, title: String, body: Variant, action: Control, opts: Dictionary = {}) -> Control:
	var c := MobileKit.vbox(0.0)
	var tags := MobileKit.row(opts.get("tags", []), 0.5)
	tags.custom_minimum_size.y = MobileKit.r(2.4)
	c.add_child(tags)
	if opts.has("picture"):
		c.add_child(opts.picture)
	else:
		c.add_child(MobileKit.gap())
	c.add_child(MobileKit.wrap(MobileKit.title(title, float(opts.get("size", 2.0)))))
	var b: Control = body if body is Control else MobileKit.wrap(MobileKit.text(str(body), 1.3, Color("dfe2e8")))
	c.add_child(MobileKit.pad(b, 0.0, 0.2, 0.0, 0.8))
	c.add_child(action)
	if opts.get("money", false):
		var note := MobileKit.text(I18n.t("Costs real money."), 1.15, MobileKit.SOFT)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		c.add_child(MobileKit.pad(note, 0.0, 0.2, 0.0, -0.5))
	var o := {"w": w, "color": MobileKit.PANEL2, "pad": Vector2(1.3, 1.2), "shade": UP, "focus": Vector2(0.5, 0.46)}
	o.merge(opts, true)
	var face := MobileKit.card_face(c, o)
	face.size_flags_vertical = Control.SIZE_EXPAND_FILL
	face.clip_contents = true
	return face

## A picture that takes the height left, `share` of its place wide: its edges run off the card. `tall`: the same in
## height (a car's picture has empty room over and under the car).
static func big(t: TextureRect, share: float, tall: float = 1.0) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	t.custom_minimum_size = Vector2.ZERO
	t.anchor_left = 0.5 - share * 0.5
	t.anchor_right = 0.5 + share * 0.5
	t.anchor_top = 0.5 - tall * 0.5
	t.anchor_bottom = 0.5 + tall * 0.5
	c.add_child(t)
	return c

static func _tag(t: String, c: Color = MobileKit.HOT) -> Control:
	return MobileKit.tag(t, c, MobileKit.on(c) if c != MobileKit.HOT else Color.WHITE)

static func _left(s: int) -> Control:
	return MobileKit.tag(Progression.fmt_left(s), Color(0, 0, 0, 0.7), Color.WHITE, "timer")

## A price in money: it opens the checkout.
static func _price(app: App, title: String, lines: Array, price: float) -> Control:
	return MobileKit.btn(StoreScreen.money(price), "buy", func() -> void:
		StoreScreen.checkout(app, title, lines.map(func(l: String) -> Array: return [l]), price), {"tip": I18n.t("Buy")})

## A heap of credits or coins, as wide as its card.
static func _heap(file: String) -> Control:
	return big(MobileKit.picture(file), 1.24)

# --------------------------------------------------------------- for you ---

static func _for_you(app: App, ctl: Dictionary) -> Array:
	var out: Array = []
	var left := Shop.starter_left_s()
	if left > 0:
		var lines: Array = [Shop.reward_text(["credits", Shop.STARTER.credits]), Shop.reward_text(["coins", Shop.STARTER.coins]), Shop.reward_text(["blueprints", Shop.STARTER.blueprints])]
		out.append(_card(34.0, I18n.t("Starter pack"), ", ".join(PackedStringArray(lines)), _price(app, I18n.t("Starter pack"), lines, Shop.STARTER.price),
			{"photo": "pack_inicio", "focus": Vector2(0.5, 1.0), "shade": WIDE, "size": 3.4, "money": true, "tags": [_tag(I18n.t("Once only")), _left(left)]}))
	for per: Array in [["day", "Daily deal"], ["week", "Weekly deal"], ["month", "Monthly deal"]]:
		var d := Shop.deal(per[0])
		var dl: Array = d.deal
		var lines := Shop.contents_text(dl[2])
		var look: String = DEAL_LOOK[dl[0]]
		var opts := {"money": true, "tags": [_tag(str(dl[4])), _left(d.left_s)], "photo": look}
		if look.begins_with("shop_"):
			opts.focus = TALL
		var body := MobileKit.col([MobileKit.text(I18n.t(per[1]), 1.25, MobileKit.GO, 700), MobileKit.wrap(MobileKit.text(", ".join(PackedStringArray(lines)), 1.25, Color("dfe2e8")))], -0.1)
		out.append(_card(21.0, I18n.t(dl[1]), body, _price(app, I18n.t(dl[1]), lines, dl[3]), opts))
	var ads: Array = [I18n.t("No more ads between races"), I18n.t("Rewarded ads stay: they are your choice")]
	out.append(_card(21.0, I18n.t("Remove ads"), ". ".join(PackedStringArray(ads)) + ".", _price(app, I18n.t("Remove ads"), ads, Shop.REMOVE_ADS), {"photo": "tienda_anuncios", "focus": Vector2(0.5, 0.64), "money": true}))
	out.append(_card(21.0, I18n.t("VIP membership"), I18n.t(Shop.VIP.perks[0]), MobileKit.btn(I18n.t("See VIP"), "go", func() -> void: ctl.open.call("vip")),
		{"photo": "shop_vip_pass", "focus": TALL, "tags": [_tag(I18n.t("{n} days free", {"n": Shop.VIP.trialDays}), MobileKit.GO)]}))
	if Shop.has_free():
		out.append(_card(21.0, I18n.t("Free rewards"), I18n.t("A gift every day and free packs"), MobileKit.btn(I18n.t("Open"), "go", func() -> void: ctl.open.call("free")), {"photo": "shop_free", "focus": TALL}))
	return out

# ------------------------------------------------------------------ cars ---

static func _cars(app: App) -> Array:
	var out: Array = []
	for c: Dictionary in CarsDb.selectable():
		if Garage.owns(c.id):
			continue
		var id: String = c.id
		var n := Garage.blueprints(id)
		var need := Garage.blueprints_needed(id)
		var bp := MobileKit.row([MobileKit.icon("blueprint", 1.8), MobileKit.bar(n / float(need), MobileKit.BLUEPRINT), MobileKit.text("%d/%d" % [n, need], 1.25, Color.WHITE, 700)], 0.6)
		bp.tooltip_text = I18n.t("{n}/{m} blueprints", {"n": n, "m": need})
		var body := MobileKit.col([MobileKit.row([MobileKit.rarity_tag(id), MobileKit.text(I18n.t("{n} PR", {"n": MobileKit.rating(id)}), 1.3, Color.WHITE, 700)], 0.7), bp], 0.8)
		out.append(_card(21.0, short_car(c), body, MobileKit.btn("", "buy", func() -> void: MobileCars.show(app, id), {"price": StoreScreen.fmt(Garage.price(id)), "tip": I18n.t("View")}),
			{"picture": big(car_picture(c), 1.6, 1.5), "glow": [Color("3a3d47"), MobileKit.PANEL2]}))
	if out.is_empty():
		out.append(_card(34.0, I18n.t("Every car is in your garage."), I18n.t("Their parts are the next step: every car has its own."), MobileKit.btn(I18n.t("Garage"), "white", func() -> void: MobileCars.show(app)), {"photo": "shop_garage", "focus": Vector2(0.5, 0.4), "size": 2.6}))
	return out

## A car's name without its maker's.
static func short_car(c: Dictionary) -> String:
	return str(c.get("name", "")).trim_prefix(str(c.get("manufacturer", ""))).strip_edges()

## A car in its own paint, from the near model, as large as its place.
static func car_picture(c: Dictionary) -> TextureRect:
	return CarStudio.picture_rect(c, CarStudio.livery_of(str(c.id)), Vector2.ZERO)

# ----------------------------------------------------------------- coins ---

## The coin packs, their bonus as "+N %".
static func _coins(app: App) -> Array:
	var out: Array = []
	for i in StoreScreen.PACKS.size():
		var pk: Dictionary = StoreScreen.PACKS[i]
		var total := int(pk.coins) + int(pk.bonus)
		var more := roundi(100.0 * int(pk.bonus) / maxf(1.0, float(pk.coins)))
		var top: bool = pk.tag == "Most popular"
		var tags: Array = []
		if str(pk.tag) != "" and not str(pk.tag).begins_with("+"):
			tags.append(_tag(I18n.t(str(pk.tag)), MobileKit.GO if top else Color.WHITE))
		if more > 0:
			tags.append(_tag("+%d %%" % more, Color.WHITE))
		var name := I18n.t("{n} coins", {"n": StoreScreen.fmt(total)})
		var lines: Array = [name]
		if more > 0:
			lines.append(I18n.t("{n} more than the base pack", {"n": "%d %%" % more}))
		var opts := {"picture": _heap("coin_%d" % mini(3, i)), "glow": GOLD, "size": 2.8, "money": true, "tags": tags}
		if top:
			opts.edge = MobileKit.GO
		out.append(_card(17.5, StoreScreen.fmt(total), I18n.t("coins"), _price(app, name, lines, float(pk.price)), opts))
	return out

# ----------------------------------------------------------------- paint ---

## Paint and parts for coins, each on your car.
static func _paint(app: App, redraw: Callable) -> Array:
	var out: Array = []
	var car := CarStudio.my_car()
	for it: Dictionary in StoreScreen.ITEMS:
		var item := it
		var paint := CarStudio.my_livery().duplicate()
		paint.merge(it.change, true)
		var b: Control
		if StoreScreen.owns_item(it):
			b = MobileKit.btn(I18n.t("Unlocked"), "dark", Callable(), {"icon": "check"}).off(true)
		else:
			b = MobileKit.btn("", "buy", func() -> void: StoreScreen.spend_item(app, item, redraw), {"price": StoreScreen.fmt(int(it.price)), "currency": "coin", "tip": I18n.t("Unlock")})
		out.append(_card(19.0, I18n.t(it.name), I18n.t(it.kind), b, {"picture": big(CarStudio.picture_rect(car, paint, Vector2.ZERO), 1.6, 1.5), "glow": [Color("3a3d47"), MobileKit.PANEL2]}))
	out.append(_card(19.0, I18n.t("Free for now"), I18n.t("Paint and parts for coins. Until the store opens they are free on the Paint page."), MobileKit.btn(I18n.t("Paint"), "white", func() -> void: MobilePaint.show(app)), {"photo": "shop_paint", "focus": TALL}))
	return out

# ------------------------------------------------------------------- VIP ---

static func _vip(app: App) -> Control:
	var price := float(Shop.VIP.price)
	var c := MobileKit.vbox(0.2)
	c.alignment = BoxContainer.ALIGNMENT_END
	c.add_child(MobileKit.title(I18n.t("VIP member"), 3.6))
	for perk: String in Shop.VIP.perks:
		c.add_child(MobileKit.row([MobileKit.icon("check", 1.6, MobileKit.GO), MobileKit.text(I18n.t(perk), 1.35)], 0.8))
	var go := MobileKit.btn(I18n.t("Try {n} days free", {"n": Shop.VIP.trialDays}), "go", func() -> void:
		StoreScreen.checkout(app, I18n.t("VIP membership"), [[I18n.t("{n} days free, then monthly", {"n": Shop.VIP.trialDays}), StoreScreen.money(price)]], price))
	c.add_child(MobileKit.pad(MobileKit.row([go, MobileKit.wrap(MobileKit.text(I18n.t("Then {p} a month. Cancel any time.", {"p": StoreScreen.money(price)}), 1.35), 14.0)], 1.2), 0.0, 0.4, 0.0, 0.3))
	var fine := MobileKit.wrap(MobileKit.text(I18n.t("{n}-day free trial, then {p} a month until you cancel. It renews by itself unless turned off at least 24 hours before the period ends; cancel at any time in Google Play › Subscriptions. Costs real money.", {"n": Shop.VIP.trialDays, "p": StoreScreen.money(price)}), 1.15, MobileKit.SOFT, 500), 40.0)
	fine.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	c.add_child(fine)
	var black := Color("0b0908")
	var opts := {"photo": "vip", "color": black, "pad": Vector2(1.8, 1.2)}
	if narrow():
		# a squarer screen: the car along the top, the words under it
		opts.merge({"part": 0.46, "focus": Vector2(0.62, 0.5), "shade": [[0.0, 1.0], [0.54, 1.0], [0.72, 0.0]]})
	else:
		opts.merge({"focus": Vector2(0.4, 0.5), "dir": "right", "shade": [[0.0, 0.9], [0.18, 0.9], [0.4, 0.72], [0.66, 0.0]]})
	opts.shade_color = black
	return MobileKit.card_face(c, opts)

## A 16:9 screen or squarer.
static func narrow() -> bool:
	return MobileKit.screen.x / MobileKit.screen.y < 1.95

# ------------------------------------------------------------------ free ---

static func _free(app: App, redraw: Callable) -> Array:
	# the gift of the day
	var gift := MobileKit.btn(I18n.t("Claim") if Shop.gift_ready() else I18n.t("Tomorrow"), "go" if Shop.gift_ready() else "dark", func() -> void:
		MobileHome.claim(app, func() -> Array:
			Shop.claim_gift()
			redraw.call()
			return []))
	gift.off(not Shop.gift_ready())
	var out: Array = [_card(18.4, I18n.t("Daily gift"), I18n.t("5,000 credits, every day"), gift, {"photo": "tienda_regalo"})]
	# the free pack: an ad, then one draw, its odds shown (decision C)
	var odds := MobileKit.vbox(0.1)
	for o: Array in Shop.FREE_PACK_ODDS:
		odds.add_child(MobileKit.row([MobileKit.sized(MobileKit.text("%d %%" % int(o[0]), 1.3, MobileKit.GO, 700), 3.4), MobileKit.text(Shop.odds_text(o), 1.3, Color("dfe2e8"))], 0.4))
	var left := Shop.free_packs_left()
	var pack := MobileKit.btn(I18n.t("Watch, {n} left", {"n": left}) if left > 0 else I18n.t("Tomorrow"), "white", func() -> void:
		MobileAds.rewarded(app, I18n.t("A free pack"), func(ok: bool) -> void:
			if not ok:
				return
			var before := Progression.credits()
			var from := MobileKit.press_at
			var line := Shop.open_free_pack()
			redraw.call()
			if line != "":
				# (credits fly to the wallet once the window is closed, the wallet counting up from what it held)
				MobileUI.reward_popup(app, I18n.t("Free pack"), [[_picture_of(line), line]], "chest", func() -> void:
					if Progression.credits() > before:
						MobileKit.earn(app, "credit", from, before))), {"icon": "video"})
	pack.off(left <= 0)
	out.append(_card(21.4, I18n.t("Free pack"), odds, pack, {"photo": "shop_mystery", "focus": TALL, "tags": [_tag(I18n.t("Odds shown"), Color.WHITE)]}))
	out.append(_relay(app, redraw))
	return out

## The picture for a reward's line ("12,000 credits").
static func _picture_of(line: String) -> String:
	return "credit" if line.contains(I18n.t("credits")) else ("blueprint" if line.contains(I18n.t("blueprints")) else "star")

## The ad relay (reference 036): each step takes more ads and gives more.
static func _relay(app: App, redraw: Callable) -> Control:
	var c := MobileKit.vbox(0.5)
	c.add_child(MobileKit.title(I18n.t("Ad relay"), 2.0))
	c.add_child(MobileKit.wrap(MobileKit.text(I18n.t("Each step takes a few ads and gives more. It starts again every day."), 1.2, MobileKit.SOFT)))
	for i in Shop.LADDER.size():
		var step: Array = Shop.LADDER[i]
		# (without the car they are for: the whole line has to fit)
		var gives := I18n.t("{n} blueprints", {"n": int(step[1][1])}) if step[1][0] == "blueprints" else Shop.reward_text(step[1])
		var done := i < Shop.ladder_step()
		var now := i == Shop.ladder_step()
		var what := MobileKit.col([MobileKit.text(I18n.t("Step {n}", {"n": i + 1}), 1.2, MobileKit.SOFT), MobileKit.trim(MobileKit.text(gives, 1.3, Color.WHITE, 700))], 0.0)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		what.alignment = BoxContainer.ALIGNMENT_CENTER
		var row := MobileKit.row([MobileKit.icon("credit" if step[1][0] == "credits" else "blueprint", 2.6), what], 0.9)
		if done:
			row.add_child(MobileKit.icon("check", 2.0, MobileKit.BUY))
			row.add_child(MobileKit.text(I18n.t("Collected"), 1.35, MobileKit.BUY, 700))
		elif now:
			row.add_child(MobileKit.btn("%d/%d" % [Shop.ladder_ads(), int(step[0])], "go", func() -> void:
				MobileAds.rewarded(app, Shop.reward_text(step[1]), func(ok: bool) -> void:
					if not ok:
						return
					MobileHome.claim(app, func() -> Array:
						var line := Shop.ladder_watched()
						redraw.call()
						return [[MobileHome.reward_icon(str(step[1][0])), line]] if line != "" and step[1][0] != "credits" else [])), {"icon": "video", "h": 3.8, "tip": I18n.t("Watch ad")}))
		else:
			row.add_child(MobileKit.icon("lock-simple", 1.9, MobileKit.SOFT))
		var line := MobileKit.panel(row, Vector2(1.1, 0.3), Color(1, 1, 1, 0.1 if now else 0.05), 0.8)
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c.add_child(line)
	# (the screens of the relay room, darkened under the steps)
	var face := MobileKit.card_face(c, {"w": 26.0, "color": MobileKit.PANEL2, "pad": Vector2(1.2, 1.1), "photo": "shop_relay", "focus": Vector2(0.5, 0.4), "shade": [[0.0, 0.85], [0.5, 0.66], [1.0, 0.6]]})
	face.size_flags_vertical = Control.SIZE_EXPAND_FILL
	face.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return face

# ----------------------------------------------------------------- codes ---

## A promotional code, and your own invite with what it gives.
static func _codes(app: App) -> Control:
	var c := MobileKit.vbox(0.8)
	c.add_child(MobileKit.title(I18n.t("Promotional code"), 1.75 if narrow() else 2.0))
	c.add_child(MobileKit.wrap(MobileKit.text(I18n.t("Codes come from events, partners, streams and the newsletter. One use per account."), 1.3, MobileKit.SOFT)))
	var code := MobileKit.Edit.new("XXXX-XXXX", 20, 2.0)
	code.text_changed.connect(func(t: String) -> void: code.text = t.to_upper(); code.caret_column = code.text.length())
	var msg := MobileKit.wrap(MobileKit.text("", 1.35, Color.WHITE, 700))
	var go := MobileKit.btn(I18n.t("Redeem"), "go", Callable())
	var redeem := func() -> void:
		go.disabled = true
		var before := StoreScreen.coins()
		var r: Dictionary = await StoreScreen.redeem(code.text)
		if not is_instance_valid(msg):
			return
		go.disabled = false
		msg.text = r.text
		msg.add_theme_color_override("font_color", MobileKit.BUY if r.ok else Color("ff8d86"))
		if r.ok:
			code.text = ""
			MobileKit.earn(app, "coin", MobileKit.press_at, before)
	go.pressed.connect(redeem)
	code.text_submitted.connect(func(_t: String) -> void: redeem.call())
	c.add_child(code)
	c.add_child(go)
	c.add_child(msg)
	c.add_child(MobileKit.gap())
	if not StoreScreen.signed_in():
		c.add_child(MobileKit.wrap(MobileKit.text(I18n.t("Try the preview's codes: WELCOME500, GRIDCORSA, SPA2026."), 1.2, MobileKit.SOFT)))
	var left := MobileKit.card_face(c, {"w": 18.2 if narrow() else 23.0, "color": MobileKit.PANEL, "pad": Vector2(1.5, 1.1), "photo": "shop_code", "focus": Vector2(0.4, 0.55), "shade": [[0.0, 0.8], [0.45, 0.55], [1.0, 0.66]]})

	var inv := StoreScreen.my_invite()
	var d := MobileKit.vbox(0.3)
	d.add_child(MobileKit.title(I18n.t("Invite friends"), 2.0))
	d.add_child(MobileKit.wrap(MobileKit.text(I18n.t("They get coins to start with, you get coins when they race."), 1.3, MobileKit.SOFT)))
	var mine := MobileKit.title(str(inv.code), 2.1 if narrow() else 2.8, MobileKit.GO)
	mine.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var copy := func(what: String, note: String) -> Callable:
		return func() -> void:
			DisplayServer.clipboard_set(what)
			app.toast(note)
	d.add_child(MobileKit.row([mine, MobileKit.btn(I18n.t("Copy code"), "white", copy.call(inv.code, I18n.t("Code copied")), {"h": 3.8, "size": 1.3}),
		MobileKit.btn(I18n.t("Copy link"), "dark", copy.call(inv.link, I18n.t("Link copied")), {"h": 3.8, "size": 1.3})], 0.7))
	for r: Array in StoreScreen.invite_rewards():
		var line := MobileKit.panel(MobileKit.row([_filling(MobileKit.text(r[0], 1.3)), MobileKit.text(r[1], 1.3, MobileKit.GO, 700)], 0.8), Vector2(1.0, 0.2), Color(1, 1, 1, 0.06), 0.6)
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
		d.add_child(line)
	d.add_child(MobileKit.row([MobileKit.text(I18n.t("Friends joined: {j} · racing: {n} of 3", {"j": inv.joined, "n": inv.racing}), 1.25, MobileKit.SOFT), MobileKit.bar(minf(1.0, inv.racing / 3.0), MobileKit.GO)], 1.0))
	# (the handshake at the right, the words over the dark at the left)
	var right := MobileKit.card_face(d, {"color": MobileKit.PANEL, "pad": Vector2(1.5, 1.1), "photo": "shop_invite", "focus": Vector2(0.5, 0.55), "dir": "right", "shade": [[0.0, 0.92], [0.4, 0.8], [1.0, 0.45]]})
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return MobileKit.row([left, right], 0.9)

# --------------------------------------------------------------- windows ---

## The checkout preview of something bought with money (StoreScreen.checkout): what is bought, what it costs, who takes
## the payment, the pay button (off: no payment is switched on) and the terms. lines: [what, (how much)].
static func checkout(app: App, title: String, lines: Array, price: float) -> void:
	var m := MobileKit.modal(app, title, Callable(), 72.0, "checkout")
	var b: VBoxContainer = m.body
	var order := MobileKit.vbox(0.5)
	for l: Array in lines:
		order.add_child(MobileKit.row([MobileKit.icon("check", 1.5, MobileKit.BUY), _filling(MobileKit.text(str(l[0]), 1.4))] + ([MobileKit.text(str(l[1]), 1.4, MobileKit.GO, 700)] if l.size() > 1 else []), 0.8))
	order.add_child(MobileKit.gap())
	var total := MobileKit.title(I18n.t("Total"), 1.9)
	total.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	order.add_child(MobileKit.row([total, MobileKit.title(StoreScreen.money(price), 2.6)]))
	order.add_child(_filling(MobileKit.text(I18n.t("VAT included where it applies (shown in your local currency in the real store)."), 1.15, MobileKit.SOFT)))
	var who := "Google Play" if OS.has_feature("android") else ("Apple Pay" if OS.has_feature("ios") else I18n.t("payment"))
	var pay := MobileKit.btn(I18n.t("Pay {p}", {"p": StoreScreen.money(price)}), "buy", Callable(), {"tip": I18n.t("Payments are not switched on in this preview")})
	pay.disabled = true
	pay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var how := MobileKit.col([MobileKit.tag(I18n.t("Preview"), MobileKit.GO, MobileKit.INK), _filling(MobileKit.text(StoreScreen.preview_text(), 1.25, MobileKit.SOFT)),
		_filling(MobileKit.text(I18n.t("You would finish paying in a {m} window, then come back here.", {"m": who}), 1.25)), MobileKit.gap(),
		MobileKit.row([MobileKit.btn(I18n.t("Cancel"), "dark", m.close, {"w": 10.0}), pay])], 0.8)
	var halves := MobileKit.row([MobileKit.panel(order, Vector2(1.3, 1.1), Color(1, 1, 1, 0.06), 0.9), how], 1.6)
	for half: Control in halves.get_children():
		half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_child(halves)
	b.add_child(_filling(MobileKit.text(I18n.t(StoreScreen.FINE_PRINT), 1.15, MobileKit.SOFT, 500)))
	UIW.focus_first.call_deferred(b)

## A text that wraps and takes the width left.
static func _filling(l: Label) -> Label:
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return MobileKit.wrap(l)

## Unlocking an item with coins (StoreScreen.spend_item): the balance before and after; `redraw` once it is yours.
static func unlock(app: App, it: Dictionary, redraw: Callable) -> void:
	var m := MobileKit.modal(app, I18n.t(it.name), Callable(), 44.0, "unlock")
	var b: VBoxContainer = m.body
	if StoreScreen.signed_in():
		# the real balance is not spent before the store opens: until then everything on the Paint page is free
		b.add_child(_filling(MobileKit.text(I18n.t("Unlocking with coins opens with the store. Until then this, and everything else on the Paint page, is free: choose it there."), 1.5, MobileKit.SOFT)))
		b.add_child(MobileKit.btn(I18n.t("OK"), "go", m.close))
	else:
		var price := int(it.price)
		var have := StoreScreen.coins()
		for r: Array in [[I18n.t("Your coins"), have], [I18n.t("Price"), -price], [I18n.t("Left after"), have - price]]:
			b.add_child(MobileKit.row([_filling(MobileKit.text(r[0], 1.5, MobileKit.SOFT)), MobileKit.icon("coin", 2.0), MobileKit.text(StoreScreen.fmt(r[1]), 1.6, Color("ff8d86") if r[1] < 0 and r[1] != -price else Color.WHITE, 700)], 0.6))
		var go: MobileKit.Tap
		if have >= price:
			go = MobileKit.btn(I18n.t("Unlock for {n} coins", {"n": StoreScreen.fmt(price)}), "buy", func() -> void:
				if StoreScreen.unlock_item(it):
					m.close.call()
					MobileKit.wallet_now(app)
					redraw.call())
		else:
			go = MobileKit.btn(I18n.t("Get coins"), "go", func() -> void: m.close.call(); show(app, "coins"))
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_child(MobileKit.row([MobileKit.btn(I18n.t("Cancel"), "dark", m.close, {"w": 13.0}), go]))
	# (a double tap's second press lands on this window's price)
	UIW.rest_spending()
	UIW.focus_first.call_deferred(b)
