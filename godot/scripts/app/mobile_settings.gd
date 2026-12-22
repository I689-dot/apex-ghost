class_name MobileSettings
extends RefCounted
## The settings on a phone (the user, 2026-12-20: every phone page in the approved prototype's look): the same pages,
## rows, ranges, saved keys and hints as the PC's (SettingsPanel's page builders are the one list of settings), drawn
## with the phone menus' parts: the kit's top bar with the page's sub-tabs, the five sections down a rail on the left,
## the rows in a dark panel on the right, each finger-high (ROW_H) with its hint under its name. A choice of a few short
## words is a row of buttons, the chosen one white (the prototype's Off / On); a longer list is ‹ value ›; a range is
## a slider with its value. Over the home the studio's wall shows behind it (MobileStage.show_flat); over a race or a
## lobby, a dark veil. SettingsPanel.build opens it when the phone layout is on.

## The rail's width, the control column's and a row's least height (rem).
const RAIL_W := 15.0
const CTRL_W := 25.0
const ROW_H := 4.6
## A choice is a row of buttons when it has at most this many options and each fits its share of CTRL_W.
const SEG_MOST := 4
const SEG_TEXT := 1.35
## Each section's icon on the rail.
const ICON := {"graphics": "sparkle", "gameplay": "flag-checkered", "audio": "speaker-high", "controls": "steering-wheel", "account": "user"}
const HAIR := Color(1, 1, 1, 0.08)
const LIT := Color(1, 1, 1, 0.07)
## The veil over a race or a page that is not the phone's home.
const VEIL := Color(0.067, 0.071, 0.086, 0.94)

static var _knobs := {}

# ------------------------------------------------------------------ page ---

static func build(app: App, on_change: Callable) -> Control:
	var root := MobileKit.page(app)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.theme = UIKit.theme
	var is_touch := UIKit.touch()
	var labels := SettingsPanel._page_names(is_touch)
	# over the home: the studio's wall with the page's word, the home's page hidden meanwhile (as MobileCars.reveal),
	# its car back after
	var home: Control = app.ui.get_child(-1) if app.screen == "menu" and app.ui.get_child_count() > 0 else null
	if home != null:
		MobileStage.show_flat(app, I18n.t("Settings").to_upper())
		app.ui.visible = false
	else:
		var veil := ColorRect.new()
		veil.color = VEIL
		UIKit.full(veil)
		root.add_child(veil)
	root.tree_exiting.connect(func() -> void:
		SettingsPanel._phone = false
		if home == null:
			return
		app.ui.visible = true
		# (signed out or reconnected from here: another screen is there now, with its own studio)
		if is_instance_valid(home) and not home.is_queued_for_deletion() and home.get_parent() == app.ui and home.get_index() == app.ui.get_child_count() - 1 and app.screen == "menu":
			MobileStage.show_car(app, "home"))
	var close := func() -> void: root.queue_free()
	root.set_meta("close", close)
	var changed := func() -> void:
		Settings.save()
		on_change.call()
	var subs := MobileKit.hbox(0.0)
	MobileKit.top_bar(app, root, I18n.t("Settings"), close, [subs], false)
	var rail := MobileKit.slot(root)
	var host := MarginContainer.new()
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MobileKit.inset(root, host, MobileKit.PAD + RAIL_W + 1.0, MobileKit.TOP, MobileKit.PAD, 1.6)
	var st := {"page": ""}
	var _self := {}
	_self.show = func(key: String) -> void:
		var again: bool = key == st.page
		var group_changed: bool = SettingsPanel._group_of(key) != SettingsPanel._group_of(str(st.page))
		st.page = key
		SettingsPanel._tab = key
		SettingsPanel._phone = true
		var grp := SettingsPanel._group_of(key)
		if group_changed or not again:
			MobileKit.refill(rail, func(s: Control) -> void:
				var items: Array = SettingsPanel.GROUPS.map(func(g: Array) -> Array: return [g[0], I18n.t(g[1]), ICON[g[0]]])
				MobileKit.pin(s, MobileKit.rail(items, grp[0], _self.group, RAIL_W, 4.3), "tl", MobileKit.PAD, MobileKit.TOP))
			for c in subs.get_children():
				c.hide()
				c.queue_free()
			if (grp[2] as Array).size() > 1:
				var bar := MobileKit.tabs((grp[2] as Array).map(func(k: String) -> Array: return [k, labels[k]]), key, func(k: String) -> void:
					if k != st.page:
						_self.show.call(k))
				# (as high as the back arrow beside it)
				for b: MobileKit.Tap in bar.get_child(0).get_children():
					b.base.y = MobileKit.r(3.1)
					b.custom_minimum_size.y = b.base.y
				subs.add_child(bar)
		var col := MobileKit.vbox(0.0)
		SettingsPanel._fill(col, key, app, changed, func(k: String) -> void: _self.show.call(k), is_touch)
		col.add_child(MobileKit.sized(Control.new(), 0.0, 1.0))
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(col)
		var panel := MobileKit.panel(sc, Vector2(1.6, 0.6), MobileKit.PANEL, 1.2)
		# the same page drawn again keeps its place in the list; it follows the focus once laid out (before, it
		# scrolled to a focused row by its place of the moment: the Driving page opened at its foot)
		var old: Array = host.find_children("*", "ScrollContainer", true, false)
		var at: int = (old[0] as ScrollContainer).scroll_vertical if again and not old.is_empty() else 0
		# (by its id: the settings may be closed, and the list gone, before the next frame)
		var sid := sc.get_instance_id()
		sc.tree_entered.connect(func() -> void: sc.get_tree().process_frame.connect(func() -> void: _laid_out(sid, at), CONNECT_ONE_SHOT), CONNECT_ONE_SHOT)
		# the same page drawn again (a preset picked, a key bound): in place; another page slides in (the first comes
		# in with the rest)
		MobileKit.swap(host, panel, not again and host.get_child_count() > 0)
	# a section on the rail: its first page
	_self.group = func(g: String) -> void:
		for gg: Array in SettingsPanel.GROUPS:
			if gg[0] == g and gg[0] != SettingsPanel._group_of(str(st.page))[0]:
				_self.show.call(gg[2][0])
	_self.show.call(SettingsPanel._start_page())
	MobileKit.enter(rail, "l", 0.03)
	MobileKit.enter(subs, "r", 0.03)
	MobileKit.enter(host, "b", 0.05)
	UIW.open_modal(app.overlay_layer, root, "settings")
	UIW.focus_first.call_deferred(host)
	return root

## A page's list, laid out: back at its place, then following the focus.
static func _laid_out(sid: int, at: int) -> void:
	var sc := instance_from_id(sid) as ScrollContainer
	if sc != null:
		sc.scroll_vertical = at
		sc.follow_focus = true

# ------------------------------------------------------------------ rows ---

## A row: its name and its hint (wrapped) on the left, the control in the column on the right, a hairline under it;
## lit while the pad or the keys are on its control. A control marked "below" (a name to type and its button) takes
## the row's whole width under its name.
static func row(label: String, ctrl: Control, hint: String = "") -> Control:
	var normal := MobileKit.box(Color(0, 0, 0, 0), 0.0, Vector2(0.9, 0.55))
	normal.border_color = HAIR
	normal.border_width_bottom = maxi(1, roundi(MobileKit.r(0.1)))
	var lit := MobileKit.box(LIT, 0.6, Vector2(0.9, 0.55))
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", normal)
	p.custom_minimum_size = MobileKit.v(0.0, ROW_H)
	var left := MobileKit.vbox(0.1)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(MobileKit.wrap(MobileKit.text(label, 1.5, Color.WHITE, 700)))
	if hint != "":
		left.add_child(MobileKit.wrap(MobileKit.text(hint, 1.2, MobileKit.SOFT, 500)))
	var right := MobileKit.hbox(0.6)
	right.alignment = BoxContainer.ALIGNMENT_END
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL if ctrl.has_meta("fill") or ctrl.has_meta("below") else Control.SIZE_SHRINK_END
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.add_child(ctrl)
	if ctrl.has_meta("below"):
		p.add_child(MobileKit.col([left, right], 0.6))
	else:
		right.custom_minimum_size.x = MobileKit.r(CTRL_W)
		p.add_child(MobileKit.row([left, right], 1.6))
	for c: Control in SettingsPanel._focusables(ctrl):
		# (lit for the pad and the keys, not for a focus kept hidden on a touch screen)
		c.focus_entered.connect(func() -> void: if c.has_focus(true): p.add_theme_stylebox_override("panel", lit))
		c.focus_exited.connect(func() -> void: p.add_theme_stylebox_override("panel", normal))
	return p

## A section's heading (a gap above all but the first).
static func head(col: Control, text_: String) -> void:
	var t := MobileKit.title(text_, 1.9, Color.WHITE, 800)
	col.add_child(MobileKit.pad(t, 0.9, 1.0 if col.get_child_count() == 0 else 2.4, 0.9, 0.5))

## A line of explanation between the rows.
static func note(t: String) -> Label:
	return MobileKit.wrap(MobileKit.text(t, 1.25, MobileKit.SOFT, 500))

## Something to say between the rows, with the rows' margins.
static func margins(c: Control) -> Control:
	return MobileKit.pad(c, 0.9, 0.7, 0.9, 0.7)

## A value shown in a row's column (not a control).
static func value(t: String) -> Label:
	return MobileKit.text(t, 1.4, Color.WHITE, 700)

## A button in a row or under a section: white for its page's main action, else dark.
static func button(t: String, cb: Callable, primary: bool = false) -> MobileKit.Tap:
	return MobileKit.btn(t, "white" if primary else "dark", cb, {"h": 3.9, "size": 1.4})

## Buttons under a section, from the left.
static func buttons(col: Control, list: Array) -> void:
	var r := MobileKit.hbox(0.8)
	for b: Control in list:
		r.add_child(b)
	col.add_child(MobileKit.pad(r, 0.9, 0.9, 0.9, 0.5))

## A button's words changed after it was made (a download's progress).
static func words(b: Button, t: String) -> void:
	var l := b.find_children("*", "Label", true, false)
	if not l.is_empty():
		(l[0] as Label).text = t

## Off / On, the one that is on white; `on` null: shown, not changeable.
static func toggle(on_now: bool, on: Variant) -> Control:
	var c := seg(on_now, [[false, I18n.t("Off")], [true, I18n.t("On")]], func(v: Variant) -> void:
		if on != null:
			(on as Callable).call(bool(v)))
	if on == null:
		# (not disabled: a disabled button loses its look, and the value would not show)
		for b: Node in c.get_children():
			(b as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
			(b as Control).focus_mode = Control.FOCUS_NONE
		c.modulate.a = 0.5
	return c

## One of [[value, words], ...]: a row of buttons when they fit, else ‹ value ›.
static func choice(current: Variant, options: Array, on: Callable) -> Control:
	if options.size() <= SEG_MOST:
		var f := MobileKit.font(700)
		var share := (CTRL_W - 0.4 * (options.size() - 1)) / float(options.size())
		var fits := true
		for o: Array in options:
			# (the words' width in rem, with the button's own margins)
			if f.get_string_size(str(o[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0 * SEG_TEXT + 1.6 > share:
				fits = false
		if fits:
			return seg(current, options, on)
	return Pick.new(current, options, on)

## Choices side by side, the chosen one white; a press lights it at once and calls `pick` with its value.
static func seg(current: Variant, options: Array, pick: Callable) -> HBoxContainer:
	var h := MobileKit.hbox(0.4)
	h.set_meta("fill", true)
	var st := {"cur": current}
	var light := func() -> void:
		for b: MobileKit.Tap in h.get_children():
			var on: bool = str(b.get_meta("value")) == str(st.cur)
			b.look(_seg_box(on))
			(b.find_children("*", "Label", true, false)[0] as Label).add_theme_color_override("font_color", MobileKit.INK if on else Color.WHITE)
	for o: Array in options:
		var l := MobileKit.trim(MobileKit.text(str(o[1]), SEG_TEXT, Color.WHITE, 700))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var b := MobileKit.Tap.new(_seg_box(false), l, MobileKit.v(0.0, 3.9))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.set_meta("value", o[0])
		var val: Variant = o[0]
		b.pressed.connect(func() -> void:
			if str(val) == str(st.cur):
				return
			st.cur = val
			light.call()
			pick.call(val))
		h.add_child(b)
	light.call()
	return h

static func _seg_box(on: bool) -> StyleBoxFlat:
	return MobileKit.box(Color.WHITE if on else Color(1, 1, 1, 0.1), 0.6, Vector2(0.8, 0.0))

## A range: the slider (yellow up to the knob) and its value as `fmt` writes it.
static func slider(v: float, lo: float, hi: float, step: float, fmt: Callable, on: Callable) -> Control:
	var out := MobileKit.text(fmt.call(v), 1.4, Color.WHITE, 700)
	out.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	MobileKit.sized(out, 6.0)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = v
	s.focus_mode = Control.FOCUS_ALL
	# (a finger scrolling the list over it, a mouse wheel, does not move it)
	s.scrollable = false
	s.custom_minimum_size = MobileKit.v(0.0, 3.9)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var track := MobileKit.box(Color(1, 1, 1, 0.18), 0.3)
	track.content_margin_top = MobileKit.r(0.3)
	track.content_margin_bottom = MobileKit.r(0.3)
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = MobileKit.GO
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.add_theme_icon_override("grabber", _knob(Color.WHITE))
	s.add_theme_icon_override("grabber_highlight", _knob(MobileKit.GO))
	s.add_theme_stylebox_override("focus", MobileKit.box(Color(1, 1, 1, 0), 0.6, Vector2.ZERO, 0.25, Color.WHITE))
	s.value_changed.connect(func(x: float) -> void:
		out.text = fmt.call(x)
		MobileKit.wake(300))
	s.value_changed.connect(on)
	var h := MobileKit.row([s, out], 1.0)
	h.set_meta("fill", true)
	return h

## The slider's knob: a disc with a soft edge, the size of a fingertip's aim (cached by size and colour).
static func _knob(c: Color) -> Texture2D:
	var px := roundi(MobileKit.r(2.4))
	var key := "%d/%s" % [px, c.to_html()]
	if not _knobs.has(key):
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.86, 1.0])
		g.colors = PackedColorArray([c, c, Color(c, 0.0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = px
		t.height = px
		_knobs[key] = t
	return _knobs[key]

## ‹ value ›: a press on its left part steps back, anywhere else forward (the pad's A too); the pad's left and right
## step it. It answers as every button does (Tap), the value changes under the finger.
class Pick:
	extends MobileKit.Tap
	## the room for the value between the arrows (rem: CTRL_W less the margins, the arrows and the gaps)
	const PICK_ROOM := 18.4
	var options: Array
	var index := 0
	var _dir := 1
	var _words: Label
	var _back: TextureRect
	var _next: TextureRect
	var _on: Callable

	func _init(current: Variant, opts: Array, on: Callable) -> void:
		options = opts
		_on = on
		for i in opts.size():
			if str(opts[i][0]) == str(current):
				index = i
		_words = MobileKit.trim(MobileKit.text("", 1.4, Color.WHITE, 700))
		_words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_back = MobileKit.icon("caret-left", 1.7)
		_next = MobileKit.icon("caret-right", 1.7)
		super(MobileKit.box(Color(1, 1, 1, 0.1), 0.6, Vector2(0.9, 0.0)), MobileKit.row([_back, _words, _next], 0.6), MobileKit.v(0.0, 3.9))
		set_meta("fill", true)
		pressed.connect(func() -> void:
			step(_dir)
			_dir = 1)
		_show()

	func step(d: int) -> void:
		var n := clampi(index + d, 0, options.size() - 1)
		if n == index:
			return
		index = n
		_show()
		_on.call(options[index][0])

	func _show() -> void:
		_words.text = str(options[index][1]) if not options.is_empty() else ""
		# a long value in smaller letters (not under 1.15 rem), cut only past that
		var w := MobileKit.font(700).get_string_size(_words.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x / 100.0
		_words.add_theme_font_size_override("font_size", roundi(MobileKit.r(clampf(PICK_ROOM / maxf(0.01, w), 1.15, 1.4))))
		_back.modulate.a = 0.25 if index == 0 else 1.0
		_next.modulate.a = 0.25 if index >= options.size() - 1 else 1.0

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_dir = -1 if (e as InputEventMouseButton).position.x < size.x * 0.4 else 1
		elif e.is_action_pressed("ui_left", true):
			step(-1)
			accept_event()
		elif e.is_action_pressed("ui_right", true):
			step(1)
			accept_event()

## A PC widget shown on a phone's page (the controller's live view and button setup, the wheel's bindings, the
## driver profile's fields): its words in the menus' face, at least 1.25 rem and in sentence case, its buttons and
## lines the menus' dark ones, answering a press.
static func skin(c: Control) -> Control:
	var look := MobileKit.box(MobileKit.DARK, 0.6, Vector2(1.1, 0.0))
	var size := roundi(MobileKit.r(1.3))
	for n: Node in c.find_children("*", "", true, false) + [c]:
		if n is LineEdit:
			var e := n as LineEdit
			e.add_theme_stylebox_override("normal", MobileKit.box(Color(1, 1, 1, 0.1), 0.6, Vector2(1.0, 0.0)))
			e.add_theme_stylebox_override("focus", MobileKit.box(Color(1, 1, 1, 0.0), 0.6, Vector2(1.0, 0.0), 0.2, MobileKit.GO))
			e.add_theme_font_override("font", MobileKit.font(700))
			e.add_theme_font_size_override("font_size", size)
			e.custom_minimum_size.y = MobileKit.r(3.9)
		elif n is Button:
			var b := n as Button
			for st: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
				b.add_theme_stylebox_override(st, look)
			b.add_theme_stylebox_override("focus", MobileKit.ring(look))
			b.add_theme_font_override("font", MobileKit.font(700))
			b.add_theme_font_size_override("font_size", size)
			for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(k, Color.WHITE)
			b.custom_minimum_size.y = MobileKit.r(3.9 if b is OptionButton or b is ColorPickerButton else 3.4)
			# (UIKit.button wrote its words in capitals; a list's choice or a colour keeps its own)
			if b.get_class() == "Button":
				b.text = _sentence(b.text)
			MobileKit.feel(b, look)
		elif n is Label:
			var l := n as Label
			var px := l.get_theme_font_size("font_size")
			l.add_theme_font_override("font", MobileKit.font(600))
			l.add_theme_font_size_override("font_size", roundi(MobileKit.r(1.45 if px >= 18 else 1.25)))
			# (a PC heading in capitals: UIW.h3, UIW.field; a code of three letters stays as it is)
			if l.text.length() > 3 and l.text == l.text.to_upper():
				l.text = _sentence(l.text)
	return c

static func _sentence(t: String) -> String:
	return t.substr(0, 1) + t.substr(1).to_lower()

# --------------------------------------------------------------- account ---

## The driver at the top of the Account page: the rank's emblem, the name, the licence and its Safety Rating, the rank
## and level, the code and the country.
static func driver(u: Dictionary, career: Dictionary, lv: int, rk: Dictionary) -> Control:
	var line := MobileKit.row([MobileKit.tag("%s %.2f" % [career.licence, career.sr], Color(CareerData.LICENCE_COLOUR[career.licence])),
		MobileKit.text("%s · %s" % [I18n.t(rk.name), I18n.t("Lv {n}", {"n": lv})], 1.4, rk.colour, 700)], 0.8)
	if u.get("abbr"):
		line.add_child(MobileKit.tag(str(u.abbr), Color(1, 1, 1, 0.16)))
	if u.get("country"):
		line.add_child(MobileKit.text(str(u.country), 1.4, MobileKit.SOFT, 700))
	var who := MobileKit.col([MobileKit.trim(MobileKit.title(str(u.nick), 2.6)), line], 0.2)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return MobileKit.pad(MobileKit.row([MobileProfile.emblem(int(rk.index), 5.0), who], 1.0), 0.9, 1.0, 0.9, 0.4)
