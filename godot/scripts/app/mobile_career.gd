class_name MobileCareer
extends RefCounted
## The career on the phone (the user, 2026-12-20: the approved prototype): the cups down the left (Progression.CUPS: a
## cup opens at a number of stars, or once the rival of the one before is beaten), the chosen cup's races side by side in
## the middle with your stars, its rival on the right with RACE. Under the races the car classes it takes and what it
## gives (a tap explains the stars and the prizes). Before a cup's last race, and once they are beaten, the rival fills
## the screen (versus()). It replaces the route over a map (CareerMap) and the cup's own page.

## The wall behind each rival (their suit's colour; from Progression.RIVALS, but for the white and the black one).
const WALL := {"b_grand_prix": "7d93a8", "a_masters": "b98d12"}
const CUPS_W := 20.0
const RIVAL_W := 21.0
const GAP := 1.2

## The page, on `cup_id` (the cup to race next when empty).
static func show(app: App, cup_id: String = "") -> void:
	app.screen = "m_career"
	var back := func() -> void: MobileModes.show(app)
	app.back_to = back
	var p := MobileKit.page(app)
	MobileStage.show_flat(app, I18n.t("CAREER"))
	MobileKit.top_bar(app, p, I18n.t("Career"), back)
	var cups := MobileKit.vbox(0.0)
	cups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows := MobileKit.list([cups])
	MobileKit.inset(p, MobileKit.enter(rows, "l"), MobileKit.PAD, MobileKit.TOP, 0.0, 1.4)
	rows.anchor_right = 0.0
	rows.offset_right = MobileKit.r(MobileKit.PAD + CUPS_W)
	var mid := Control.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MobileKit.inset(p, mid, MobileKit.PAD + CUPS_W + GAP, MobileKit.TOP, MobileKit.PAD + RIVAL_W + GAP, 1.4)
	var side := Control.new()
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MobileKit.inset(p, side, 0.0, MobileKit.TOP, MobileKit.PAD, 1.4)
	side.anchor_left = 1.0
	side.offset_left = -MobileKit.r(MobileKit.PAD + RIVAL_W)
	var _self := {}
	_self.pick = func(id: String) -> void:
		MobileKit.swap(cups, MobileKit.col(Progression.CUPS.map(func(c: Array) -> Control: return _cup_row(c, c[0] == id, _self.pick)), 0.6), false)
		_fill(mid, _races(app, id), "b")
		_fill(side, _rival(app, id), "r")
	var first := cup_id if cup_id != "" else str(Progression.next_race()[0])
	_self.pick.call(first)
	app.set_ui(p)
	# the chosen cup in sight (the last ones are under the edge)
	for i in Progression.CUPS.size():
		if Progression.CUPS[i][0] == first and i > 2:
			p.get_tree().process_frame.connect(func() -> void: if is_instance_valid(rows): rows.scroll_vertical = roundi(MobileKit.r(6.0 * (i - 2))), CONNECT_ONE_SHOT)

## A part of the page: it comes in with the page, and slides into place when another cup is chosen.
static func _fill(holder: Control, c: Control, from: String) -> void:
	UIKit.full(c)
	if holder.is_inside_tree():
		MobileKit.swap(holder, c)
	else:
		holder.add_child(MobileKit.enter(c, from, 0.04))

## The race of a cup to drive next: the one with the fewest stars.
static func next_in(id: String) -> int:
	var res := Progression.cup_results(id)
	var best := 0
	for i in res.size():
		if int(res[i]) < int(res[best]):
			best = i
	return best

static func _opens(c: Array) -> String:
	return I18n.t("Earn {n} stars in the career, or beat the rival of the cup before, to open this cup.", {"n": int(c[4])})

static func _cup_row(c: Array, lit: bool, pick: Callable) -> Control:
	var id: String = c[0]
	var open := Progression.cup_open(id)
	var fg := MobileKit.INK if lit else Color.WHITE
	var cup := trophy_rect(id, 3.2, 4.6, open)
	var sub := I18n.t("{n} of {m} stars", {"n": Progression.cup_trophies(id), "m": 3 * (c[3] as Array).size()}) if open else I18n.t("Opens at {n} stars", {"n": int(c[4])})
	var words := MobileKit.col([MobileKit.trim(MobileKit.text(I18n.t(c[2]), 1.35, fg, 700)), MobileKit.trim(MobileKit.text(sub, 1.2, Color(fg, 0.75), 500))], 0.0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var parts: Array = [cup, words]
	if not open:
		parts.append(MobileKit.icon("lock-simple", 1.6, fg))
	elif Progression.cup_full(id):
		parts.append(MobileKit.icon("trophy", 1.7, MobileKit.INK if lit else MobileKit.GO))
	elif Progression.boss_beaten(id):
		parts.append(MobileKit.icon("check", 1.6, MobileKit.INK if lit else MobileKit.BUY))
	var b := MobileKit.Tap.new(MobileKit.box(Color.WHITE if lit else MobileKit.PANEL, 0.9, Vector2(1.0, 0.0)), MobileKit.row(parts, 0.6), MobileKit.v(0.0, 5.4))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = I18n.t(c[2])
	b.pressed.connect(func() -> void: pick.call(id))
	b.pressed.connect(UIW.rest_spending)
	return b

# -------------------------------------------------------------- trophies ---

## How a closed cup's trophy is dimmed.
const TROPHY_DIM := Color(0.56, 0.57, 0.63, 0.85)
## What the cut-outs left beside a trophy (shares of the picture), cleared: a strip of the ground under the D trophy's
## foot, a fleck of its base left of the Masters'.
const TROPHY_SPECKS := {"d_trophy": Rect2(0.0, 0.955, 1.0, 0.045), "a_masters": Rect2(0.0, 0.87, 0.165, 0.055)}
static var _trophies := {}

## A cup's trophy (ui/menu/trophy_<cup id>, cut out), with mipmaps: imported without them, it is drawn much smaller than
## it is (a cup's row: 640 pixels into 85) and was grainy. Made once.
static func trophy(cup_id: String) -> Texture2D:
	if not _trophies.has(cup_id):
		var t := MobileKit.load_menu("trophy_" + cup_id)
		if t != null:
			var img := t.get_image()
			if TROPHY_SPECKS.has(cup_id):
				var cut: Rect2 = TROPHY_SPECKS[cup_id]
				var size := Vector2(img.get_size())
				img.fill_rect(Rect2i(Vector2i((cut.position * size).floor()), Vector2i((cut.size * size).ceil())), Color(0, 0, 0, 0))
			img.generate_mipmaps()
			t = ImageTexture.create_from_image(img)
		_trophies[cup_id] = t
	return _trophies[cup_id]

## A cup's trophy in a box (rem), whole, standing on its foot; dimmed while the cup is closed.
static func trophy_rect(cup_id: String, w: float, h: float, open: bool = true) -> TextureRect:
	var t := TextureRect.new()
	t.texture = trophy(cup_id)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.custom_minimum_size = MobileKit.v(w, h)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not open:
		t.modulate = TROPHY_DIM
	return t

# ----------------------------------------------------------------- races ---

static func _races(app: App, id: String) -> Control:
	var c := Progression.cup(id)
	var races: Array = c[3]
	var open := Progression.cup_open(id)
	var next := next_in(id) if open else -1
	var cards: Array = []
	for i in races.size():
		cards.append(_race_card(app, id, i, i == next, open))
	var strip := MobileKit.strip(cards)
	if next > 0:
		MobileKit.centre_on(strip, cards[next])
	# (a narrow screen has no room for the classes and the prizes in one line)
	var parts: Array = [strip, _prizes(app, id)]
	if MobileKit.screen.x < 84.0:
		parts.insert(0, MobileModes.class_tags(id))
	return MobileKit.col(parts, 0.7)

const TALL_SHADE := [[0.0, 1.0], [0.24, 1.0], [0.4, 0.66], [0.62, 0.0], [0.82, 0.0], [1.0, 0.4]]

static func _race_card(app: App, id: String, i: int, next: bool, open: bool) -> Control:
	var r: Array = Progression.cup(id)[3][i]
	var rival := Progression.boss_of(id, i)
	var tid: String = r[0]
	var what := I18n.t("Rival race") if rival != "" else I18n.t("Race {n}", {"n": i + 1})
	var tag := MobileKit.tag(what, MobileKit.BUY, MobileKit.INK, "check") if rival != "" and Progression.boss_beaten(id) else MobileKit.tag(what)
	var line := MobileCircuit.new(tid, 4.0)
	tag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var foot := MobileKit.row([MobileKit.stars(int(Progression.cup_results(id)[i])), MobileKit.gap(), MobileKit.text(I18n.t("AI {d}%", {"d": roundi(float(r[3]) * 100.0)}), 1.2, MobileKit.SOFT)], 0.4)
	var c := MobileKit.col([MobileKit.row([tag, MobileKit.gap(), line], 0.4), MobileKit.gap(),
		MobileKit.trim(MobileKit.title(MobileModes.short_name(app, tid), 1.9)),
		MobileKit.text(MobileCircuit.laps(int(r[1])) + " · " + I18n.t("{b} rivals", {"b": int(r[2])}), 1.25, Color("dfe2e8"), 500), foot], 0.4)
	var photo := MobileKit.circuit(tid)
	var opts := {"photo": photo, "focus": Vector2(float(MobileKit.FOCUS.get(photo.trim_prefix("c_"), 0.5)), 0.5), "part": 0.8, "shade": TALL_SHADE, "color": MobileKit.INK, "w": 17.5, "pad": Vector2(1.2, 1.1)}
	if next:
		opts.edge = MobileKit.GO
	var b := MobileKit.card(c, func() -> void:
		if open:
			MobileModes.start_cup_race(app, id, i)
		else:
			app.toast(_opens(Progression.cup(id))), opts)
	b.tooltip_text = what
	return b

## What the cup gives, in one line: its stars' credits, the prize for a star in every race, the one for three in every
## race (a tick on what was given); a tap explains it.
static func _prizes(app: App, id: String) -> Control:
	var h := MobileKit.hbox(0.5)
	if MobileKit.screen.x >= 84.0:
		h.add_child(MobileModes.class_tags(id))
		h.add_child(MobileKit.gap())
	for it: Array in prizes_of(id):
		var part := MobileKit.row([MobileKit.icon(it[0], 2.1), MobileKit.text(it[1], 1.3, Color.WHITE if not it[3] else MobileKit.SOFT, 700)], 0.5)
		if it[3]:
			part.add_child(MobileKit.icon("check", 1.3, MobileKit.BUY))
		h.add_child(part)
		h.add_child(MobileKit.gap())
	h.add_child(MobileKit.icon("caret-right", 1.4, MobileKit.SOFT))
	var b := MobileKit.Tap.new(MobileKit.box(MobileKit.PANEL, 0.9, Vector2(1.0, 0.0)), h, MobileKit.v(0.0, 4.2))
	b.tooltip_text = I18n.t("Stars and prizes")
	b.pressed.connect(func() -> void: prizes_window(app, id))
	return b

## [icon, the amount, what for, given already] for each prize of a cup.
static func prizes_of(id: String) -> Array:
	return [
		["credit", StoreScreen.fmt(Progression.cup_max_credits(id)), I18n.t("Credits its stars can pay"), false],
		["chest", StoreScreen.fmt(int(Progression.CUP_PRIZE[id][0])), I18n.t("Credits for a star in every race"), Progression.cup_prize_given(id, "done")],
		["blueprint", "×%d" % int(Progression.CUP_PRIZE[id][1]), I18n.t("Blueprints for three stars in every race"), Progression.cup_prize_given(id, "full")],
	]

## How the stars are earned, the cup's prizes, the rating it asks for, what its rival opens.
static func prizes_window(app: App, id: String) -> void:
	var m := MobileKit.modal(app, I18n.t(Progression.cup(id)[2]), Callable(), 62.0, "cup_prizes")
	var b: VBoxContainer = m.body
	var left := MobileKit.vbox(0.6)
	left.add_child(MobileKit.text(I18n.t("The stars of a race"), 1.4, MobileKit.SOFT, 700))
	for k in Progression.STAR_TEXT.size():
		left.add_child(_line(MobileKit.stars(k + 1, 1.6), I18n.t(Progression.STAR_TEXT[k]), ""))
	var right := MobileKit.vbox(0.6)
	right.add_child(MobileKit.text(I18n.t("What the cup gives"), 1.4, MobileKit.SOFT, 700))
	for it: Array in prizes_of(id):
		right.add_child(_line(MobileKit.icon(it[0], 2.4), it[2], it[1], it[3]))
	var cols := MobileKit.row([trophy_rect(id, 9.0, 15.0, Progression.cup_open(id)), left, right], 2.0)
	for c: Control in [left, right]:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	b.add_child(cols)
	var notes := I18n.t("Your best result of each race counts.")
	if Progression.BOSSES.has(id):
		notes = I18n.t("Beat {n} in the last race to open the next cup at once.", {"n": Progression.BOSSES[id]}) + " " + notes
	b.add_child(MobileKit.wrap(MobileKit.text(notes, 1.35, MobileKit.SOFT, 500)))

static func _line(mark: Control, words: String, value: String, done: bool = false) -> Control:
	var l := MobileKit.wrap(MobileKit.text(words, 1.35, Color.WHITE, 600))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var parts: Array = [mark, l]
	if value != "":
		parts.append(MobileKit.text(value, 1.5, Color.WHITE, 800))
	if done:
		parts.append(MobileKit.icon("check", 1.6, MobileKit.BUY))
	var p := MobileKit.panel(MobileKit.row(parts, 1.0), Vector2(1.1, 0.4), Color(1, 1, 1, 0.07), 0.7)
	p.custom_minimum_size.y = MobileKit.r(4.4)
	return p

# ----------------------------------------------------------------- rival ---

static func wall_of(cup_id: String) -> Color:
	return Color(str(WALL.get(cup_id, (Progression.RIVALS[cup_id] as Dictionary).colour)))

## The rival's picture, standing on the bottom of its box.
static func face(cup_id: String) -> TextureRect:
	var f := MobileKit.picture("rival_" + cup_id)
	f.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return f

## The rival's card: their picture before their colour, the words given at its foot. `h`: its height (rem).
static func rival_face(cup_id: String, content: Control, shade: Array = [[0.0, 1.0], [0.42, 0.96], [0.62, 0.0]]) -> Control:
	var clip := Panel.new()
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	clip.add_theme_stylebox_override("panel", MobileKit.box(MobileKit.INK, 1.2))
	var c := wall_of(cup_id)
	var pale := Color("f4eeee")
	clip.add_child(MobileKit.glow(pale, pale.lerp(c, 0.55), Vector2(0.5, 0.3), 0.7))
	var f := face(cup_id)
	f.anchor_right = 1.0
	f.offset_top = MobileKit.r(1.2)
	f.offset_bottom = f.offset_top + MobileKit.r(27.3)
	clip.add_child(f)
	clip.add_child(MobileKit.shade(shade))
	var root := MarginContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(clip)
	root.add_child(MobileKit.pad(content, 1.4, 1.2, 1.4, 1.2))
	return root

static func _rival(app: App, id: String) -> Control:
	var look: Dictionary = Progression.RIVALS.get(id, {})
	var name := str(Progression.BOSSES.get(id, ""))
	var open := Progression.cup_open(id)
	var beaten := Progression.boss_beaten(id)
	var c := MobileKit.vbox(0.4)
	c.add_child(MobileKit.gap())
	var head := MobileKit.row([MobileKit.flag(str(look.get("cc", "")), 1.3), MobileKit.text(I18n.t("Rival"), 1.3, Color.WHITE, 800)], 0.7)
	if beaten:
		head.add_child(MobileKit.tag(I18n.t("Beaten"), MobileKit.BUY, MobileKit.INK, "check"))
	c.add_child(head)
	c.add_child(MobileKit.wrap(MobileKit.title(name, 2.2)))
	c.add_child(MobileKit.wrap(MobileKit.text(I18n.t(str(look.get("beaten" if beaten else "line", ""))), 1.25, Color("dfe2e8"), 500)))
	# your car's rating (parts included) against the cup's (reference 091)
	var pr := MobileKit.rating(str(CarStudio.my_car().get("id", "")))
	var want := int(Progression.RECOMMENDED_PR.get(id, 0))
	var mine := str(CarStudio.my_car().get("id", ""))
	var line := MobileKit.row([MobileKit.icon("gauge", 1.5, MobileKit.SOFT), MobileKit.text(I18n.t("{m} PR", {"m": pr}), 1.3, MobileKit.BUY if pr >= want else Color("ff8d86"), 800),
		MobileKit.text(I18n.t("{r} advised", {"r": want}), 1.25, MobileKit.SOFT, 600)], 0.5)
	if open and pr < want and Garage.owns(mine):
		# under the cup's rating: the parts from here (phone polish item 26)
		var short := MobileKit.row([MobileKit.icon("gauge", 1.5, MobileKit.INK), MobileKit.trim(MobileKit.text(I18n.t("{m} of {r} PR", {"m": pr, "r": want}), 1.3, MobileKit.INK, 800)), MobileKit.icon("wrench", 1.6, MobileKit.INK)], 0.6)
		var up := MobileKit.Tap.new(MobileKit.box(Color.WHITE, 0.6, Vector2(0.9, 0.0)), short, MobileKit.v(0.0, 2.9))
		up.tooltip_text = I18n.t("Upgrade")
		up.pressed.connect(func() -> void: MobileCars.upgrades(app, mine, func() -> void: show(app, id)))
		up.pressed.connect(UIW.rest_spending)
		c.add_child(up)
	else:
		c.add_child(line)
	var go := MobileKit.go_button(I18n.t("Race") if open else I18n.t("Locked"), func() -> void:
		if open:
			MobileModes.start_cup_race(app, id, next_in(id))
		else:
			app.toast(_opens(Progression.cup(id))), 0.0, 5.2, 2.4)
	if not open:
		go.look(_grey_go())
	c.add_child(MobileKit.pad(go, 0.5, 0.4, 0.5, 0.0))
	var b := MobileKit.Tap.new(MobileKit.box(Color(1, 1, 1, 0), 1.2))
	b.body.add_child(rival_face(id, c))
	b.tooltip_text = name
	# the whole card shows them; with the cup open, RACE there is their race
	b.pressed.connect(func() -> void: versus(app, id, false, (func() -> void: MobileModes.start_cup_race(app, id, (Progression.cup(id)[3] as Array).size() - 1, true)) if open else Callable()))
	b.pressed.connect(UIW.rest_spending)
	return b

static func _grey_go() -> StyleBoxFlat:
	var s := MobileKit.box(Color("8f939c"), 0.8)
	s.skew = Vector2(0.2, 0.0)
	return s

## The rival fills the screen: before their race (`beaten` false: their line; RACE goes on with `then`, "Not yet" closes;
## a closed cup's rival has no RACE), or beaten (their answer, the cup it opens; Continue, and closing too, goes on).
static func versus(app: App, cup_id: String, beaten: bool, then: Callable) -> void:
	MobileKit.measure(app)
	MobileKit.wake(1800)
	var look: Dictionary = Progression.RIVALS.get(cup_id, {})
	var name := str(Progression.BOSSES.get(cup_id, ""))
	var wall := wall_of(cup_id)
	var root := Control.new()
	UIKit.full(root)
	root.theme = UIKit.theme
	root.clip_contents = true
	root.add_child(MobileKit.glow(Color.WHITE.lerp(wall, 0.4), wall, Vector2(0.72, 0.4), 0.55))
	# their surname across the floor, behind them
	var big := MobileKit.title(name.get_slice(" ", 1).to_upper(), 19.0, Color(1, 1, 1, 0.28))
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	big.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	big.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	big.grow_vertical = Control.GROW_DIRECTION_BEGIN
	big.offset_right = MobileKit.r(1.0)
	big.offset_bottom = MobileKit.r(5.0)
	root.add_child(MobileKit.enter(big, "r"))
	var f := face(cup_id)
	f.anchor_left = 0.71
	f.anchor_right = 0.71
	f.offset_left = -MobileKit.r(16.0)
	f.offset_right = MobileKit.r(16.0)
	# (cut at the knees by the screen's edge, as tall as the screen asks)
	f.offset_top = MobileKit.r(1.6)
	f.offset_bottom = MobileKit.r(1.6 + MobileKit.screen.y * 1.18)
	f.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	root.add_child(MobileKit.enter(f, "r", 0.1))
	root.add_child(MobileKit.shade([[0.0, 0.86], [0.2, 0.82], [0.62, 0.0]], "right"))
	var c := MobileKit.vbox(1.0)
	c.alignment = BoxContainer.ALIGNMENT_CENTER
	var kick := I18n.t(Progression.cup(cup_id)[2]) + ", " + I18n.t("last race")
	c.add_child(MobileKit.row([MobileKit.flag(str(look.get("cc", "")), 1.6), MobileKit.text(kick, 1.5, Color.WHITE, 800)], 0.9))
	if beaten:
		c.add_child(MobileKit.tag(I18n.t("Rival defeated"), MobileKit.BUY, MobileKit.INK, "check"))
	c.add_child(MobileKit.title(name, 5.2))
	c.add_child(MobileKit.wrap(MobileKit.text("“%s”" % I18n.t(str(look.get("beaten" if beaten else "line", ""))), 2.0, Color.WHITE, 500), 36.0))
	var note := ""
	if beaten:
		# the next cup, opened by this win
		for i in Progression.CUPS.size() - 1:
			if Progression.CUPS[i][0] == cup_id:
				note = I18n.t("{cup} is open.", {"cup": I18n.t(Progression.CUPS[i + 1][2])})
	else:
		note = I18n.t("Finish ahead of {n} to open the next cup at once.", {"n": name}) if cup_id != Progression.CUPS[-1][0] else I18n.t("Finish ahead of {n} to win the career's last rival race.", {"n": name})
	if note != "":
		c.add_child(MobileKit.wrap(MobileKit.text(note, 1.4, MobileKit.GO if beaten else MobileKit.SOFT, 700), 36.0))
	var close := func() -> void:
		root.queue_free()
		if beaten and then.is_valid():
			then.call()
	var acts := MobileKit.hbox(1.8)
	if beaten:
		acts.add_child(MobileKit.go_button(I18n.t("Continue"), close))
	else:
		if then.is_valid():
			acts.add_child(MobileKit.go_button(I18n.t("Race"), func() -> void:
				root.queue_free()
				then.call()))
		acts.add_child(MobileKit.btn(I18n.t("Not yet") if then.is_valid() else I18n.t("Back"), "dark", close, {"h": 4.8}))
	for a: Control in acts.get_children():
		a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.add_child(MobileKit.pad(acts, 0.7, 1.2, 0.0, 0.0))
	MobileKit.inset(root, MobileKit.enter(c, "l", 0.12), 3.4, 1.6, 0.0, 1.6)
	root.set_meta("close", close)
	root.modulate.a = 0.0
	UIW.open_modal(app.overlay_layer, root, "rival")
	root.create_tween().tween_property(root, "modulate:a", 1.0, 0.16)
	UIW.focus_first.call_deferred(root)
