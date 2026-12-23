class_name MobileCars
extends RefCounted
## The phone's garage (the user, 2026-12-20: the approved prototype's): the car shown stands in the studio (MobileStage);
## who makes it and its rating at the left, at the right its figures and what it takes (drive, upgrade and paint it, or
## its blueprints, its price and a race on trial), the line-up along the bottom with its filters. Choosing a car changes
## the car and the panels, not the page. Also a car's performance parts (upgrades()) and the moment a car becomes yours
## (reveal()). Each page keeps its state to itself.

## The garage, on this car (the one you drive when not said).
static func show(app: App, start_id: String = "") -> void:
	app.screen = "m_cars"
	app.back_to = func() -> void: app.show_menu()
	var page := Lot.new(app, start_id)
	app.set_ui(page)
	# a car unlocked elsewhere (a chest's blueprints) is revealed when the garage opens
	_reveal_pending(app, page)

## A car's performance parts (they count in the career only), a page of its own. `on_change` runs on the way back.
static func upgrades(app: App, id: String, on_change: Callable) -> void:
	var stage := MobileStage.of(app)
	var was := {"screen": app.screen, "back_to": app.back_to, "view": stage.view, "word": stage.written(), "car": stage.car_shown(), "page": null, "left": false}
	# (the results have nothing that draws them again: their page waits here and comes back)
	if app.screen == "m_results" and app.ui.get_child_count() > 0:
		was.page = app.ui.get_child(app.ui.get_child_count() - 1)
		app.ui.remove_child(was.page)
	var page := Workshop.new(app, id)
	app.screen = "m_upgrades"
	# (one call and nothing after it: the way back is replaced while it runs, and it loses what it captured then)
	app.back_to = func() -> void: _leave_upgrades(app, page, was, on_change)
	if was.page != null:
		page.tree_exiting.connect(func() -> void: if not was.left: (was.page as Control).queue_free(), CONNECT_ONE_SHOT)
	page.build()
	app.set_ui(page)

static func _leave_upgrades(app: App, page: Workshop, was: Dictionary, on_change: Callable) -> void:
	was.left = true
	app.screen = was.screen
	app.back_to = was.back_to
	if was.page != null:
		app.set_ui(was.page)
		if was.car:
			MobileStage.show_car(app, was.view, was.word)
		else:
			MobileStage.hide_for(app)
	on_change.call()
	# (it opened nothing: the home)
	if page.get_parent() == app.ui and not page.is_queued_for_deletion():
		app.show_menu()

# ------------------------------------------------------------------ shared ---

## A car's name without its maker.
static func model(car: Dictionary) -> String:
	return str(car.get("name", "")).trim_prefix(str(car.get("manufacturer", ""))).strip_edges()

## The way back to the garage, on this car. (Made here, not in the page: a page's own lambda is lost with it.)
static func _again(app: App, id: String) -> Callable:
	return func() -> void: show(app, id)

## A line, its name, its rarity and rating, written straight on the wall.
static func _plate(car: Dictionary, over: String, size: float) -> VBoxContainer:
	var id := str(car.id)
	var ink := MobileStage.ink_on_wall(Garage.livery_of(id))
	var tags := MobileKit.row([MobileKit.rarity_tag(id), MobileKit.tag(I18n.t("{n} PR", {"n": MobileKit.rating(id)}), MobileKit.INK, Color.WHITE, "gauge")], 0.6)
	return MobileKit.col([MobileKit.text(over, 1.5, Color(ink, 0.85), 700), MobileKit.title(model(car), size, ink), MobileKit.pad(tags, 0.0, 0.6, 0.0, 0.0)], 0.1)

## Not enough credits for a car: how many are missing and the two ways to them.
static func _short(app: App, missing: int) -> void:
	var m := MobileKit.modal(app, I18n.t("{n} credits short", {"n": StoreScreen.fmt(missing)}), Callable(), 44.0, "short")
	var body: VBoxContainer = m.body
	# the empty turntable, its words along its dark floor
	var words := MobileKit.wrap(MobileKit.text(I18n.t("Win races, finish today's goals or take an offer."), 1.5, Color.WHITE, 700))
	words.size_flags_vertical = Control.SIZE_SHRINK_END | Control.SIZE_EXPAND
	body.add_child(MobileKit.card_face(MobileKit.col([words]), {"photo": "credits_short", "focus": Vector2(0.5, 0.62), "h": 13.0, "radius": 1.0,
		"shade": [[0.0, 0.9], [0.24, 0.6], [0.5, 0.0]], "pad": Vector2(1.4, 1.0)}))
	var race := MobileKit.btn(I18n.t("Race"), "white", func() -> void:
		(m.close as Callable).call()
		MobileModes.show(app))
	var get_some := MobileKit.btn(I18n.t("Get credits"), "go", func() -> void:
		(m.close as Callable).call()
		MobileHome.open_store(app, "coins"))
	for b: Control in [race, get_some]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(MobileKit.row([race, get_some]))
	get_some.grab_focus.call_deferred()

# ------------------------------------------------------------------ garage ---

const ALL := "all"
const OWNED := "own"
const SEARCH := "search"
## The rating every part at its last stage adds (the sum of Garage.PARTS, times its stages).
const PARTS_PR := 55

class Lot:
	extends Control
	var app: App
	var id := ""
	var tab := ALL
	var query := ""
	var _name := MarginContainer.new()
	var _side := MarginContainer.new()
	var _tabs := MarginContainer.new()
	var _field := MarginContainer.new()
	var _line := MarginContainer.new()
	var _cards := {} # car id -> Card

	func _init(app_: App, start_id: String) -> void:
		app = app_
		MobileKit.measure(app)
		UIKit.full(self)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		id = start_id if not CarsDb.by_id(start_id).is_empty() else str(CarStudio.my_car().get("id", ""))
		for h: Control in [_name, _side, _tabs, _field, _line]:
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		MobileKit.pin(self, MobileKit.enter(_name, "l", 0.03), "tl", MobileKit.PAD, MobileKit.TOP)
		MobileKit.pin(self, MobileKit.enter(MobileKit.sized(MobileKit.panel(_side, Vector2(1.2, 0.8)), 27.0), "r", 0.03), "tr", MobileKit.PAD, MobileKit.TOP)
		MobileKit.pin(self, MobileKit.enter(_tabs, "b", 0.03), "bl", MobileKit.PAD, 11.0)
		MobileKit.pin(self, _field, "tl", 19.4, 1.2)
		# the line-up runs off both edges of the screen
		_line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		_line.offset_top = MobileKit.r(-10.4)
		_line.offset_bottom = MobileKit.r(-1.2)
		add_child(MobileKit.enter(_line, "b", 0.06))
		MobileKit.top_bar(app, self, I18n.t("Garage"), func() -> void: app.show_menu())
		_filters()
		_cars()
		refresh(false)

	## The car shown, its name and its panel, as they are now.
	func refresh(slide: bool = true) -> void:
		var car := CarsDb.by_id(id)
		if car.is_empty():
			return
		MobileStage.show_car(app, "garage", "", car)
		var engine := str((car.get("info", {}) as Dictionary).get("engine", "")).get_slice(",", 0)
		MobileKit.swap(_name, MobileCars._plate(car, I18n.t("{maker}, {engine}", {"maker": str(car.get("manufacturer", "")), "engine": engine}), 3.4), slide)
		MobileKit.swap(_side, _panel(car), slide)
		for c: String in _cards:
			(_cards[c] as Card).light(c == id)

	func _choose(car_id: String) -> void:
		if car_id != id:
			id = car_id
			refresh()

	func _panel(car: Dictionary) -> Control:
		var s := Garage.stats(car)
		var c := MobileKit.vbox(0.0)
		for f: Array in [[I18n.t("Top speed"), "%d" % roundi(s.top), "km/h", "top"], [I18n.t("Power"), "%d" % roundi(s.hpT), "hp/t", "hpT"],
				[I18n.t("Downforce"), "%.2f" % s.downforce, "m²", "downforce"], [I18n.t("Braking"), "%.1f" % s.brake, "kN·m/t", "brake"]]:
			c.add_child(_figure(f[0], f[1], f[2], Garage.stat_share(f[3], s[f[3]])))
		if Garage.owns(id):
			# (counted in the rating above)
			c.add_child(_figure(I18n.t("Career parts"), "+%d" % Garage.upgrade_pr(id), I18n.t("PR"), Garage.upgrade_pr(id) / float(MobileCars.PARTS_PR)))
		c.add_child(MobileKit.sized(Control.new(), 0.0, 0.4))
		c.add_child(_mine(car) if Garage.owns(id) else _locked(car))
		return c

	func _figure(title: String, value: String, unit: String, share: float) -> Control:
		var num := MobileKit.row([MobileKit.text(value, 1.5, Color.WHITE, 700), MobileKit.text(unit, 1.15, MobileKit.SOFT)], 0.4)
		num.alignment = BoxContainer.ALIGNMENT_END
		var line := MobileKit.row([MobileKit.sized(MobileKit.text(title, 1.3), 7.4), MobileKit.bar(share), MobileKit.sized(num, 8.4)], 0.8)
		# (closer than the letters' own line height: five of them and the buttons end above the line-up)
		line.set_anchors_preset(Control.PRESET_HCENTER_WIDE)
		line.grow_vertical = Control.GROW_DIRECTION_BOTH
		var host := MobileKit.sized(Control.new(), 0.0, 2.0)
		host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host.add_child(line)
		return host

	## A car of yours: drive it (or home, when you do), its parts and its paint.
	func _mine(car: Dictionary) -> Control:
		var first: Control
		if id == Garage.driven():
			first = MobileKit.btn(I18n.t("Your car"), "dark", func() -> void: app.show_menu(), {"icon": "check", "h": 4.2})
		else:
			first = MobileKit.btn(I18n.t("Drive this car"), "go", func() -> void:
				Garage.drive(id)
				app.toast(I18n.t("{car} is now your car", {"car": MobileCars.model(car)}))
				_cars()
				refresh(), {"h": 4.2})
		UIW.default_focus(first)
		var of := id
		var up := MobileKit.btn(I18n.t("Upgrade"), "white", func() -> void: MobileCars.upgrades(app, of, MobileCars._again(app, of)), {"icon": "wrench", "h": 4.2, "size": 1.5})
		if Garage.can_upgrade(id):
			MobileKit.red_dot(up)
		var paint := MobileKit.btn(I18n.t("Paint"), "white", func() -> void: MobilePaint.show(app, of, MobileCars._again(app, of)), {"icon": "paint-brush", "h": 4.2, "size": 1.5})
		for b: Control in [up, paint]:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return MobileKit.col([first, MobileKit.row([up, paint], 0.7)], 0.7)

	## A locked car: its blueprints and whether the chests fill them, its price, one race in it for an ad.
	func _locked(car: Dictionary) -> Control:
		var have := Garage.blueprints(id)
		var need := Garage.blueprints_needed(id)
		var head := MobileKit.row([MobileKit.icon("blueprint", 2.0), MobileKit.trim(MobileKit.text(I18n.t("{n} left to unlock", {"n": need - have}), 1.25, MobileKit.SOFT, 700)),
			MobileKit.text("%d / %d" % [have, need], 1.4, Color.WHITE, 700)], 0.6)
		var goal: Control
		if Garage.goal() == id:
			goal = MobileKit.row([MobileKit.icon("target", 1.6, MobileKit.GO), MobileKit.trim(MobileKit.text(I18n.t("Chests, bonuses and goals fill it"), 1.2))], 0.6)
			goal.custom_minimum_size.y = MobileKit.r(2.5)
		else:
			goal = MobileKit.btn(I18n.t("Collect blueprints for this car"), "dark", func() -> void:
				Garage.set_goal(id)
				refresh(), {"icon": "target", "h": 2.5, "size": 1.25})
		var price := Garage.price(id)
		var buy := MobileKit.btn(I18n.t("Buy"), "buy", _buy.bind(price), {"price": StoreScreen.fmt(price), "size": 1.5, "h": 4.0})
		buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIW.default_focus(buy)
		var on_trial := Garage.trial() == id
		var test := MobileKit.btn(I18n.t("Race it") if on_trial else I18n.t("Try"), "go" if on_trial else "white", _try.bind(car),
			{"size": 1.5, "h": 4.0, "tip": I18n.t("On trial: race it now")} if on_trial else {"icon": "video", "size": 1.5, "h": 4.0, "tip": I18n.t("Try it · one race")})
		return MobileKit.col([head, MobileKit.bar(have / float(need), MobileKit.BLUEPRINT, 0.6), goal, MobileKit.row([buy, test], 0.7)], 0.45)

	func _buy(price: int) -> void:
		var bought := id
		if Garage.buy(bought):
			MobileCars.reveal(app, bought, MobileCars._again(app, bought))
		else:
			MobileCars._short(app, price - Progression.credits())

	## One race in it by an ad; on trial already, to the races.
	func _try(car: Dictionary) -> void:
		var of := id
		if Garage.trial() == of:
			MobileModes.show(app)
			return
		MobileAds.rewarded(app, I18n.t("One race in the {car}", {"car": str(car.name)}), func(ok: bool) -> void:
			if ok:
				Garage.try_car(of)
				app.toast(I18n.t("The {car} is yours for one race.", {"car": str(car.name)}))
			if is_inside_tree():
				_cars()
				refresh())

	# the filters, the search and the line-up

	func _filters() -> void:
		var items: Array = [[ALL, I18n.t("All")], [OWNED, I18n.t("Owned {n}/{m}", {"n": Garage.owned().size(), "m": CarsDb.selectable().size()})]]
		# by the kind of racing (eleven classes do not fit a phone's width); the cards go class by class, named on each
		for k: Array in CarsDb.DISCIPLINES:
			items.append([k[0], I18n.t(k[1])])
		items.append([SEARCH, "", "magnifying-glass"])
		MobileKit.swap(_tabs, MobileKit.tabs(items, tab, _filter, 1.2), false)
		MobileKit.swap(_field, _search() if tab == SEARCH else Control.new(), is_inside_tree())

	func _filter(key: String) -> void:
		if key == tab:
			return
		tab = key
		query = ""
		_filters()
		_cars()

	## The search field: beside the page's name, where a phone's keyboard does not cover it.
	func _search() -> Control:
		var e := LineEdit.new()
		e.placeholder_text = I18n.t("Search")
		e.add_theme_font_override("font", MobileKit.font(600))
		e.add_theme_font_size_override("font_size", roundi(MobileKit.r(1.5)))
		for st: String in ["normal", "focus", "read_only"]:
			e.add_theme_stylebox_override(st, MobileKit.box(Color(1, 1, 1, 0), 0.7))
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		e.text_changed.connect(func(t: String) -> void:
			query = t
			_cars())
		e.grab_focus.call_deferred()
		return MobileKit.sized(MobileKit.panel(MobileKit.row([MobileKit.icon("magnifying-glass", 1.7, MobileKit.SOFT), e], 0.7), Vector2(1.0, 0.0), MobileKit.PANEL, 0.7), 17.0, 3.9)

	func _shown(c: Dictionary) -> bool:
		match tab:
			ALL:
				return true
			OWNED:
				return Garage.owns(c.id)
			SEARCH:
				return query.strip_edges() == "" or str(c.name).to_lower().contains(query.strip_edges().to_lower())
		return CarsDb.discipline_of(c.id) == tab

	func _cars() -> void:
		_cards.clear()
		# (the first card starts at the margin; the strip itself runs to the edge)
		var row: Array = [MobileKit.sized(Control.new(), MobileKit.PAD - 0.9)]
		var cars := CarsDb.selectable().filter(_shown)
		# class by class (CarsDb.CLASSES), the common ones first in each, as they unlock
		var order := {}
		for i in cars.size():
			order[cars[i].id] = CarsDb.class_index(CarsDb.class_of(cars[i].id)) * 10000 + Garage.RARITY.find(Garage.rarity(cars[i].id)) * 100 + i
		cars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return order[a.id] < order[b.id])
		for c: Dictionary in cars:
			var of := str(c.id)
			var card := Card.new(c, func() -> void: _choose(of))
			card.light(of == id)
			_cards[of] = card
			row.append(card)
		if _cards.is_empty():
			# an empty garage, its words on the dark left half (a card's height, the photo's shape)
			var words := MobileKit.wrap(MobileKit.title(I18n.t("No car by that name"), 1.8), 11.5)
			words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var none := MobileKit.card_face(MobileKit.row([words]), {"photo": "garage_empty", "w": 21.5, "h": 9.2, "radius": 1.0,
				"shade": [[0.0, 0.8], [0.4, 0.45], [0.6, 0.0]], "dir": "right", "pad": Vector2(1.4, 0.8)})
			none.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.append(none)
		row.append(MobileKit.sized(Control.new(), MobileKit.PAD - 0.9))
		var s := MobileKit.strip(row)
		if _cards.has(id):
			MobileKit.centre_on(s, _cards[id])
		MobileKit.swap(_line, s, is_inside_tree())

## A car of the line-up: its picture in its own paint, its rating, its rarity along the edge; a padlock on a locked one, a
## wheel on the one you drive.
class Card:
	extends MobileKit.Tap
	var _ring := Panel.new()

	func _init(c: Dictionary, cb: Callable) -> void:
		var edge := MobileKit.box(MobileKit.PANEL, 1.0)
		edge.border_width_left = roundi(MobileKit.r(0.5))
		edge.border_color = MobileKit.RARITY[Garage.rarity(c.id)]
		super(edge, null, MobileKit.v(15.0, 9.2))
		var face := Control.new()
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(face)
		var owned := Garage.owns(c.id)
		var pic := CarStudio.picture_rect(c, Garage.livery_of(c.id), Vector2(0.0, MobileKit.r(7.0)))
		# (the picture has room round its car: larger than the card, cut at its edges)
		face.clip_contents = true
		MobileKit.inset(face, pic, -1.8, -0.7, -2.6, -0.7)
		if not owned:
			pic.modulate = Color(0.5, 0.5, 0.55)
		var mark := ""
		if c.id == Garage.driven():
			mark = "steering-wheel"
		elif not owned:
			mark = "lock-simple"
		if mark != "":
			MobileKit.pin(face, MobileKit.icon(mark, 1.6, Color.WHITE if mark == "lock-simple" else MobileKit.GO), "tl", 1.1, 0.7)
		MobileKit.pin(face, MobileKit.text(str(MobileKit.rating(c.id)), 1.25, Color.WHITE, 800), "tr", 0.9, 0.4)
		MobileKit.pin(face, MobileKit.text(MobileCars.model(c), 1.25, Color.WHITE, 700), "bl", 1.2, 0.4)
		MobileKit.pin(face, MobileKit.text(I18n.t(str(c.category)), 1.0, MobileKit.SOFT, 700), "tr", 0.9, 2.0)
		_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ring.add_theme_stylebox_override("panel", MobileKit.box(Color(1, 1, 1, 0), 1.0, Vector2.ZERO, 0.28))
		UIKit.full(_ring)
		add_child(_ring)
		tooltip_text = str(c.name)
		pressed.connect(cb)
		pressed.connect(UIW.rest_spending)

	func light(on: bool) -> void:
		_ring.visible = on

# ---------------------------------------------------------------- upgrades ---

## Each part's icon and what it is for (its numbers: Garage.PARTS). The camera's view of it has the part's name.
const PART_LOOK := {
	"engine": ["engine", "More pull everywhere"],
	"turbo": ["wind", "More boost out of slow corners"],
	"gearbox": ["gear-six", "Quicker shifts"],
	"weight": ["scales", "Carbon panels, a lighter battery"],
	"tyres": ["tire", "A softer compound"],
}
## The height of a part's photo at the head of its panel (rem; 21:9 at the panel's 27 would be 11.6).
const PHOTO_H := 9.2
## The moment a part goes on (s): the lit grid runs along the car, then its new stage is on the wall.
const FIT_SCAN_S := 0.85
const FIT_SHOW_S := 1.9

class Workshop:
	extends Control
	var app: App
	var id := ""
	var part: Array = Garage.PARTS[0]
	var _rail := MarginContainer.new()
	var _side := MarginContainer.new()
	var _note: Control
	var _badge := MarginContainer.new()
	var _moment: Tween = null

	func _init(app_: App, car_id: String) -> void:
		app = app_
		id = car_id
		MobileKit.measure(app)
		UIKit.full(self)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		# (the page left behind: its moment must not move the next page's camera)
		tree_exiting.connect(func() -> void: if _moment != null: _moment.kill())

	func build() -> void:
		for h: Control in [_rail, _side, _badge]:
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		MobileKit.pin(self, MobileKit.enter(_rail, "l", 0.03), "tl", MobileKit.PAD, MobileKit.TOP)
		# (no padding: the part's photo runs to its edges; _panel pads the rest)
		MobileKit.pin(self, MobileKit.enter(MobileKit.sized(MobileKit.panel(_side, Vector2.ZERO), 27.0), "r", 0.03), "tr", MobileKit.PAD, MobileKit.TOP)
		_note = MobileKit.tag(I18n.t("Upgrades count in the career only. Online, every car is equal."))
		MobileKit.pin(self, MobileKit.enter(_note, "b", 0.06), "bl", MobileKit.PAD, 1.6)
		var mid := CenterContainer.new()
		mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mid.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		mid.offset_right = MobileKit.r(-29.4)
		mid.offset_top = MobileKit.r(-12.6)
		mid.offset_bottom = MobileKit.r(-1.6)
		mid.add_child(_badge)
		add_child(mid)
		MobileKit.top_bar(app, self, I18n.t("Upgrades"), app.back_to)
		MobileStage.show_car(app, part[0], "", CarsDb.by_id(id))
		_parts()
		MobileKit.swap(_side, _panel(), false)

	func _parts() -> void:
		var items: Array = []
		for p: Array in Garage.PARTS:
			items.append([p[0], I18n.t(p[1]), MobileCars.PART_LOOK[p[0]][0], "%d/%d" % [Garage.stage(id, p[0]), Garage.MAX_STAGE]])
		MobileKit.swap(_rail, MobileKit.rail(items, part[0], _pick, 20.0, 4.7), false)

	func _pick(key: String) -> void:
		if key == part[0]:
			return
		part = Garage.PARTS.filter(func(p: Array) -> bool: return p[0] == key)[0]
		_parts()
		MobileKit.swap(_side, _panel())
		MobileStage.of(app).look(key)

	func _panel() -> Control:
		var n := Garage.stage(id, part[0])
		var pr := MobileKit.rating(id)
		var name_ := I18n.t(part[1])
		# the part's photo at the head, its name and what it is for on the photo's dark left, the part on its right
		var words := MobileKit.col([MobileKit.title(name_, 2.6), MobileKit.text(I18n.t(MobileCars.PART_LOOK[part[0]][1]), 1.3, Color(1, 1, 1, 0.85))], 0.4)
		var head := MobileKit.card_face(words, {"photo": "part_" + str(part[0]), "focus": Vector2(0.5, 0.47), "h": MobileCars.PHOTO_H, "radius": 1.0,
			"shade": [[0.0, 0.9], [0.42, 0.72], [0.7, 0.0]], "dir": "right", "pad": Vector2(1.4, 1.2)})
		var c := MobileKit.col([MobileKit.text(I18n.t("Each stage: {e} · +{pr} PR", {"e": I18n.t(part[3]), "pr": int(part[2])}), 1.25, Color.WHITE, 700),
			MobileKit.pad(MobileKit.pips(n, Garage.MAX_STAGE), 0.0, 0.3, 0.0, 0.1)], 0.4)
		# the rating's name beside its numbers, on two lines if it must (a line saved for the photo)
		var what := MobileKit.wrap(MobileKit.text(I18n.t("Rating with parts"), 1.2, MobileKit.SOFT))
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rating := MobileKit.row([what, MobileKit.title(str(pr), 2.9)], 1.0)
		if n < Garage.MAX_STAGE:
			rating.add_child(MobileKit.icon("arrow-right", 2.0, MobileKit.SOFT))
			rating.add_child(MobileKit.title(str(pr + int(part[2])), 2.9, MobileKit.BUY))
		c.add_child(rating)
		var all := MobileKit.col([head, MobileKit.pad(c, 1.4, 0.0, 1.4, 1.2)], 0.5)
		if not Garage.owns(id):
			# (a car driven on trial)
			c.add_child(MobileKit.btn(I18n.t("Unlock the car first"), "white", func() -> void: MobileCars.show(app, id), {"icon": "lock-simple"}))
			return all
		if n >= Garage.MAX_STAGE:
			c.add_child(MobileKit.btn(I18n.t("Fully upgraded"), "dark", func() -> void: pass, {"icon": "check"}).off(true))
			return all
		c.add_child(UIW.default_focus(MobileKit.btn(I18n.t("Upgrade"), "buy", _buy, {"price": StoreScreen.fmt(Garage.stage_cost(id, part[0]))})))
		var left := Garage.ad_stages_left()
		var ad := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL2, 0.7, Vector2(1.5, 0.0)), MobileKit.row([MobileKit.icon("video", 1.9), MobileKit.text(I18n.t("Watch ad"), 1.5, Color.WHITE, 800),
			MobileKit.gap(), MobileKit.text(I18n.t("{n} left today", {"n": left}), 1.2, MobileKit.SOFT)], 0.8), MobileKit.v(0.0, 4.2)).off(left <= 0)
		ad.add_theme_stylebox_override("disabled", MobileKit.box(MobileKit.OFF, 0.7))
		ad.pressed.connect(func() -> void: MobileAds.rewarded(app, I18n.t("One {part} stage", {"part": name_}), func(ok: bool) -> void:
			var was := MobileKit.rating(id)
			if ok and Garage.upgrade(id, part[0], true) and is_inside_tree():
				_fitted(was)))
		ad.pressed.connect(UIW.rest_spending)
		c.add_child(ad)
		return all

	func _buy() -> void:
		var credits := Progression.credits()
		var was := MobileKit.rating(id)
		if not Garage.upgrade(id, part[0]):
			app.toast(I18n.t("Not enough credits."))
			return
		MobileKit.recount(app, credits)
		_fitted(was)

	## The part goes on: the studio dims, a lit grid runs along the car, the new stage lands on the wall. The panel stays in
	## hand: the next stage can be bought at once, and the moment starts again.
	func _fitted(was: int) -> void:
		_parts()
		MobileKit.swap(_side, _panel(), false)
		MobileKit.tick(25)
		var stage := MobileStage.of(app)
		if _moment != null:
			_moment.kill()
		_badge.visible = false
		_away(true)
		stage.look("scan")
		stage.dim(0.82, 0.2)
		stage.lights(0.3, Color("17181c"))
		stage.word("")
		stage.scan(FIT_SCAN_S + 0.2)
		_moment = create_tween()
		_moment.tween_interval(FIT_SCAN_S)
		_moment.tween_callback(func() -> void:
			stage.lights(1.0)
			stage.dim(0.0)
			stage.word(I18n.t("Stage {n}", {"n": Garage.stage(id, part[0])}).to_upper(), 1.0 - 29.4 / MobileKit.screen.x)
			MobileKit.tick(40)
			_land(was))
		_moment.tween_interval(FIT_SHOW_S)
		_moment.tween_callback(func() -> void:
			_badge.visible = false
			_away(false)
			stage.look(part[0])
			stage.word(MobileStage.word_of(CarsDb.by_id(id))))

	## The rail and the note make room for the moment, then come back.
	func _away(gone: bool) -> void:
		for c: Control in [_rail, _note]:
			c.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if gone else Control.MOUSE_BEHAVIOR_INHERITED
			c.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if gone else Control.FOCUS_BEHAVIOR_INHERITED
			c.create_tween().tween_property(c, "modulate:a", 0.0 if gone else 1.0, 0.18)

	func _land(was: int) -> void:
		var n := Garage.stage(id, part[0])
		var pips := MobileKit.pips(n, Garage.MAX_STAGE, 6.0, 1.4, MobileKit.GO, Color(MobileKit.INK, 0.35))
		var sum := MobileKit.title(str(was), 3.2)
		var rating := MobileKit.panel(MobileKit.row([MobileKit.icon("gauge", 2.8), sum, MobileKit.title("+%d" % int(part[2]), 2.2, MobileKit.BUY)], 0.9), Vector2(1.8, 0.4), MobileKit.INK, 0.9)
		var what := MobileKit.tag(I18n.t(part[1]), MobileKit.INK, Color.WHITE, MobileCars.PART_LOOK[part[0]][0])
		for c: Control in [what, pips, rating]:
			c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_badge.visible = true
		MobileKit.swap(_badge, MobileKit.enter(MobileKit.col([what, pips, rating], 1.1), "in"), false)
		MobileKit.count(sum, was, MobileKit.rating(id), 0.6)
		var fresh := pips.get_child(n - 1) as Control
		fresh.offset_transform_enabled = true
		fresh.offset_transform_pivot_ratio = Vector2(0.5, 0.5)
		fresh.offset_transform_scale = Vector2(2.2, 2.2)
		fresh.create_tween().tween_property(fresh, "offset_transform_scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

# ------------------------------------------------------------------ reveal ---

## Cars unlocked and not yet shown: their reveals one after the other, then the garage on the last.
static func _reveal_pending(app: App, page: Lot) -> void:
	var ids := Garage.unrevealed()
	if ids.is_empty():
		return
	var id := str(ids[0])
	reveal(app, id, func() -> void:
		if is_instance_valid(page) and page.is_inside_tree():
			show(app, id))

## The room dark but for a light in the colour of its rarity behind it, the camera along its flank; then the studio in its
## paint and the car whole. [s, from, to, light]; a view: [azimuth, elevation, distance, target, shift] (MobileStage.VIEWS).
const REVEAL_SHOTS := [
	[1.6, [2.0, 0.04, 5.4, Vector3(0, 0.5, 0.2), Vector2.ZERO], [1.2, 0.04, 5.0, Vector3(0, 0.5, 0.6), Vector2.ZERO], [0.03, 0.22]],
	[1.8, [0.9, 0.03, 5.5, Vector3(0, 0.5, 0.4), Vector2.ZERO], [0.5, 0.07, 10.4, Vector3(0, 0.56, 0), Vector2(0.0, 0.02)], [0.5, 1.0]],
]

## A car is yours: its entrance over the whole screen, once; a tap goes to its end. "Drive it" makes it your car, on the
## home; "To the garage", back and Esc go on with on_done.
static func reveal(app: App, id: String, on_done: Callable) -> void:
	Garage.mark_revealed(id)
	var car := CarsDb.by_id(id)
	if car.is_empty():
		on_done.call()
		return
	MobileKit.measure(app)
	var stage := MobileStage.show_car(app, "reveal", " ", car)
	var glow: Color = Garage.RARITY_COLOUR[Garage.rarity(id)]
	var root := Control.new()
	UIKit.full(root)
	root.theme = UIKit.theme
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	# the page under it steps aside: the studio is behind it
	app.ui.visible = false
	root.tree_exiting.connect(func() -> void: app.ui.visible = true)
	var close := func() -> void:
		root.queue_free()
		app.ui.visible = true
		stage.glow()
		on_done.call()
	# (the back button closes it as "To the garage" does: it left the page under it and the reveal stayed)
	root.set_meta("close", close)
	stage.dim(1.0, 0.0)
	stage.lights(0.02, Color("08090b"))
	stage.glow(glow, 2.2)
	var bars := _cinema(root)
	var ended := {"v": false}
	var light_up := func() -> void:
		stage.glow()
		stage.dim(0.0, 0.25)
		stage.lights(1.0)
		stage.word(MobileStage.word_of(car))
		stage.sweep(glow)
		MobileKit.tick(40)
	var finish := func() -> void:
		if ended.v or not is_instance_valid(root) or root.is_queued_for_deletion():
			return
		ended.v = true
		for c: Node in root.get_children():
			if c != bars:
				c.queue_free()
		_cinema_out(bars)
		_reveal_end(app, root, car, close)
	var skip := func() -> void:
		if ended.v:
			return
		stage.look("reveal")
		light_up.call()
		finish.call()
	root.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			skip.call())
	var sk := MobileKit.btn(I18n.t("Skip"), "dark", skip, {"h": 3.8})
	MobileKit.pin(root, sk, "br", MobileKit.PAD, 4.2)
	UIW.open_modal(app.overlay_layer, root, "reveal|" + id)
	sk.grab_focus.call_deferred(UIKit.touch())
	# the entrance starts when its model is there (a car never shown loads first)
	stage.when_shown(func() -> void:
		if ended.v or not is_instance_valid(root) or root.is_queued_for_deletion():
			return
		var a: Array = REVEAL_SHOTS[0]
		var b: Array = REVEAL_SHOTS[1]
		stage.play([{"s": a[0], "from": a[1], "to": a[2], "light": a[3]}, {"s": b[0], "from": b[1], "to": b[2], "light": b[3], "out": true, "on": light_up}], finish))

## The film's black bands, top and bottom.
static func _cinema(root: Control) -> Control:
	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(box)
	for top: bool in [true, false]:
		var b := ColorRect.new()
		b.color = Color.BLACK
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		b.offset_top = 0.0 if top else MobileKit.r(-3.0)
		b.offset_bottom = MobileKit.r(3.0) if top else 0.0
		box.add_child(b)
	root.add_child(box)
	return box

static func _cinema_out(box: Control) -> void:
	var t := box.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in 2:
		var b := box.get_child(i) as Control
		t.tween_property(b, "position:y", b.position.y + MobileKit.r(-3.2 if i == 0 else 3.2), 0.45)

## The car shown: its name and rating, drive it or back to the garage.
static func _reveal_end(app: App, root: Control, car: Dictionary, close: Callable) -> void:
	var id := str(car.id)
	var plate := _plate(car, I18n.t("New car") + " · " + str(car.get("manufacturer", "")), 4.6)
	MobileKit.pin(root, MobileKit.enter(plate, "l"), "tl", 3.4, 2.6)
	var drive := MobileKit.go_button(I18n.t("Drive it"), func() -> void:
		Garage.drive(id)
		if not Garage.unrevealed().is_empty():
			close.call()
			return
		root.queue_free()
		app.ui.visible = true
		app.show_menu())
	var stay := MobileKit.btn(I18n.t("To the garage"), "dark", close, {"h": 5.0})
	stay.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	MobileKit.pin(root, MobileKit.enter(MobileKit.row([stay, drive], 2.0), "r", 0.05), "br", 3.0, 2.0)
	drive.grab_focus.call_deferred(UIKit.touch())
