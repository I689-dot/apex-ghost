class_name MobilePaint
extends RefCounted
## The phone's paint shop (the user, 2026-11-24: "improve the paint page for cars, should be more interactive, like the
## photos you have from resources phone ui references"; docs/prompts/mobile-f2p-pass.md 9, 10, 21; references 020,
## 069-073): your car large and turning in the middle; the categories along the bottom (colour, finish, design,
## second colour, aero, number, rims, calipers); the chosen category's choices above them as big swatches or cards,
## each shown on the car at once. A few finishes and designs are won in the career (PRIZES); a locked one can still be
## tried on the car, and worn for the day by watching an ad. Your paint is Settings "livery", as the lobby's Paint page.

## The colours offered: racing reds, blues, greens, yellows, oranges, purples, whites, greys, blacks.
const COLOURS := [
	"#c8102e", "#e4002b", "#7a0019", "#ff5f00", "#ffb000", "#ffd60a", "#2e7d32", "#00843d", "#0b5d3b", "#00a3e0",
	"#1d428a", "#0a3d91", "#0a1f4d", "#5b2c83", "#ff6fae", "#f2f2f2", "#c9cbcf", "#9a9fa5", "#4a4e55", "#111214",
]
const RIMS := ["#1c1c1e", "#4a4e55", "#9a9fa5", "#f2f2f2", "#c9a227", "#b87333", "#c8102e", "#0a3d91"]
const CALIPERS := ["#ffd60a", "#c8102e", "#ff5f00", "#0a84ff", "#30d158", "#f2f2f2", "#1c1c1e", "#5b2c83"]
const NUMBER_COLOURS := ["#ffffff", "#111214", "#ffd60a", "#c8102e", "#0a3d91", "#00843d"]
const FINISHES := [["gloss", "Gloss"], ["metallic", "Metallic"], ["matte", "Matte"], ["pearl", "Pearl"]]
const DESIGNS := [["plain", "Plain"], ["stripes", "Stripes"], ["twotone", "Two-tone"], ["fade", "Fade"], ["side", "Side stripe"],
	["hoop", "Hoop"], ["center", "Centre stripe"], ["chevron", "Chevron"], ["pinstripe", "Pinstripes"], ["split", "Split"]]
## Choices won in the career: [livery key, value, what it takes, test (Callable-free: a kind and an amount)].
const PRIZES := {
	"finish:pearl": ["stars", 9, "Earn 9 career stars"],
	"design:chevron": ["boss", "rookie_cup", "Beat Nico Varga (Rookie Cup)"],
	"design:split": ["stars", 18, "Earn 18 career stars"],
	"design:pinstripe": ["wins", 3, "Win 3 races"],
}
const CATS := [["base", "Colour", "brush"], ["finish", "Finish", "star"], ["design", "Design", "flag"], ["accent", "Second colour", "brush"],
	["aero", "Aero", "car"], ["number", "Number", "list"], ["rims", "Rims", "gear"], ["calipers", "Calipers", "gear"]]

static func show(app: App) -> void:
	app.screen = "m_paint"
	app.back_to = func() -> void: app.show_menu()
	var lv: Dictionary = (Settings.data.livery as Dictionary).duplicate()
	var car := CarStudio.my_car()
	var root := Control.new()
	UIKit.full(root)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.01, 0.03, 0.55)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(shade)
	root.add_child(shade)
	var pv := CarStudio.Preview.new(car, lv)
	pv.anchor_left = 0.12
	pv.anchor_right = 0.88
	pv.anchor_top = 0.08
	pv.anchor_bottom = 0.7
	root.add_child(pv)
	var st := {"cat": "base", "tried": ""}
	var options := Control.new()
	options.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	options.offset_top = -200
	options.offset_bottom = -76
	root.add_child(options)
	var note := UIKit.label("", 17, MobileUI.GOLD, true, 700)
	note.set_anchors_preset(Control.PRESET_CENTER_TOP)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.position = Vector2(-400, 64)
	note.size = Vector2(800, 30)
	root.add_child(note)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UIKit.box(Color(0, 0, 0, 0.82), Color(1, 1, 1, 0.08), 1, 0, Vector2(10, 6)))
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -72
	root.add_child(bar)
	var _self := {}
	# a choice: on the car at once; kept if it is yours, else only tried on
	_self.pick = func(key: String, value: Variant) -> void:
		lv[key] = value
		pv.set_livery(lv)
		var prize := "%s:%s" % [key, value]
		if PRIZES.has(prize) and not unlocked(prize):
			st.tried = prize
			note.text = I18n.t("Locked: {how}. On the car to try it.", {"how": I18n.t(PRIZES[prize][2])})
		else:
			if st.tried != "" and st.tried.begins_with(key + ":"):
				st.tried = ""
			note.text = ""
			var keep: Dictionary = Settings.data.livery
			keep[key] = value
			Settings.save()
		_self.fill.call()
	_self.fill = func() -> void:
		for c in options.get_children():
			c.queue_free()
		options.add_child(_options(app, st, lv, _self))
		for c in bar.get_children():
			c.queue_free()
		bar.add_child(_bar(st, _self))
	var top := UIW.top_bar({"title": I18n.t("Paint"), "back": func() -> void:
		# a locked choice only tried on: your own paint back
		app.show_menu(),
		"right": [MobileUI.currency("credit", Progression.credits(), func() -> void: MobileStore.show(app, "cosmetics"))]})
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	root.add_child(top)
	_self.fill.call()
	app.set_ui(root)

## Whether a prize is yours: won in the career, or worn today after an ad.
static func unlocked(prize: String) -> bool:
	var p: Array = PRIZES.get(prize, [])
	if p.is_empty():
		return true
	var today: Dictionary = Progression.data().get("paintAds", {})
	if str(today.get(prize, "")) == Progression.today():
		return true
	match p[0]:
		"stars":
			return Progression.total_trophies() >= int(p[1])
		"boss":
			return Progression.boss_beaten(str(p[1]))
		"wins":
			return int(CareerData.load_career().wins) >= int(p[1])
	return false

static func _wear_for_today(prize: String) -> void:
	var d := Progression.data()
	if not d.has("paintAds"):
		d.paintAds = {}
	d.paintAds[prize] = Progression.today()
	Progression.save()

static func _bar(st: Dictionary, s: Dictionary) -> Control:
	var row := UIW.hbox(4)
	for c: Array in CATS:
		var key: String = c[0]
		var on: bool = st.cat == key
		var b := Button.new()
		b.focus_mode = Control.FOCUS_ALL
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 58)
		for sname: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(sname, UIKit.box(MobileUI.MAIN if on else Color(1, 1, 1, 0.0 if sname == "normal" else 0.1), Color(0, 0, 0, 0), 0, 4))
		var col := UIW.vbox(0)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UIKit.full(col)
		var ic := CenterContainer.new()
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.add_child(MobileUI.Icon.make(c[2], 22, UIKit.INK if on else UIKit.TEXT))
		col.add_child(ic)
		var l := UIKit.label(I18n.t(c[1]).to_upper(), 13, UIKit.INK if on else UIKit.TEXT, true, 700)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
		b.add_child(col)
		b.pressed.connect(func() -> void: st.cat = key; s.fill.call())
		row.add_child(b)
	return row

## The chosen category's choices, a strip that scrolls sideways.
static func _options(app: App, st: Dictionary, lv: Dictionary, s: Dictionary) -> Control:
	var row := UIW.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var key: String = st.cat
	match key:
		"base", "accent":
			for hex: String in COLOURS:
				row.add_child(_swatch(hex, Color(str(lv.get(key, ""))).to_html(false) == Color(hex).to_html(false), func() -> void: s.pick.call(key, hex)))
		"rims":
			for hex: String in RIMS:
				row.add_child(_swatch(hex, Color(str(lv.get(key, ""))).to_html(false) == Color(hex).to_html(false), func() -> void: s.pick.call(key, hex)))
		"calipers":
			for hex: String in CALIPERS:
				row.add_child(_swatch(hex, Color(str(lv.get(key, ""))).to_html(false) == Color(hex).to_html(false), func() -> void: s.pick.call(key, hex)))
		"finish":
			for f: Array in FINISHES:
				var v: String = f[0]
				row.add_child(_card(I18n.t(f[1]), str(lv.get("finish", "")) == v, "finish:" + v, app, func() -> void: s.pick.call("finish", v), s))
		"design":
			for f: Array in DESIGNS:
				var v: String = f[0]
				row.add_child(_card(I18n.t(f[1]), str(lv.get("design", "")) == v, "design:" + v, app, func() -> void: s.pick.call("design", v), s))
		"aero":
			for f: Array in [["carbon", "Carbon"], ["body", "Body colour"], ["accent", "Second colour"]]:
				var v: String = f[0]
				row.add_child(_card(I18n.t(f[1]), str(lv.get("aero", "carbon")) == v, "", app, func() -> void: s.pick.call("aero", v), s))
		"number":
			var shown := bool(lv.get("showNumber", true))
			row.add_child(_card(I18n.t("Number on") if not shown else I18n.t("Number off"), false, "", app, func() -> void: s.pick.call("showNumber", not shown), s))
			var n := int(lv.get("number", 7))
			row.add_child(_card("−", false, "", app, func() -> void: s.pick.call("number", posmod(n - 2, 99) + 1), s))
			var big := UIKit.label(str(n), 44, UIKit.TEXT, true, 800)
			big.custom_minimum_size = Vector2(90, 0)
			big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			row.add_child(big)
			row.add_child(_card("+", false, "", app, func() -> void: s.pick.call("number", n % 99 + 1), s))
			for hex: String in NUMBER_COLOURS:
				row.add_child(_swatch(hex, Color(str(lv.get("numberColor", ""))).to_html(false) == Color(hex).to_html(false), func() -> void: s.pick.call("numberColor", hex)))
	var sc := UIW.hscroll(row)
	sc.set_anchors_preset(Control.PRESET_FULL_RECT)
	var wrap := VBoxContainer.new()
	UIKit.full(wrap)
	wrap.alignment = BoxContainer.ALIGNMENT_END
	# a locked choice tried on: what wins it, or an ad to wear it today
	if st.tried != "" and st.tried.begins_with(key + ":"):
		var prize: String = st.tried
		var lock := UIW.hbox(10)
		lock.alignment = BoxContainer.ALIGNMENT_CENTER
		lock.add_child(MobileUI.Icon.make("lock", 22, MobileUI.GOLD))
		lock.add_child(UIKit.label(I18n.t(PRIZES[prize][2]), 17, UIKit.TEXT, true, 700))
		lock.add_child(MobileUI.buy_button(I18n.t("Watch ad"), I18n.t("Wear it today"), "tv", func() -> void:
			MobileAds.rewarded(app, I18n.t("Wear it today"), func(ok: bool) -> void:
				if ok:
					_wear_for_today(prize)
					var parts := prize.split(":")
					s.pick.call(parts[0], parts[1]))))
		wrap.add_child(lock)
	wrap.add_child(sc)
	return wrap

static func _swatch(hex: String, on: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(64, 64)
	var c := Color(hex)
	for sname: String in ["normal", "hover", "pressed", "focus"]:
		var sb := UIKit.box(c, Color.WHITE if on else Color(1, 1, 1, 0.25), 4 if on else 1, 32)
		sb.shadow_color = Color(0, 0, 0, 0.5)
		sb.shadow_size = 4
		b.add_theme_stylebox_override(sname, sb)
	b.pressed.connect(cb)
	return b

static func _card(text: String, on: bool, prize: String, _app: App, cb: Callable, _s: Dictionary) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(150, 64)
	for sname: String in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(sname, UIKit.box(Color(0, 0, 0, 0.65), MobileUI.MAIN if on else Color(1, 1, 1, 0.2), 3 if on else 1, 8, Vector2(12, 6)))
	var row := UIW.hbox(6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(row)
	if prize != "" and PRIZES.has(prize) and not unlocked(prize):
		row.add_child(MobileUI.Icon.make("lock", 18, MobileUI.GOLD))
	row.add_child(UIKit.label(text.to_upper(), 16, MobileUI.MAIN if on else UIKit.TEXT, true, 700))
	b.add_child(row)
	b.pressed.connect(cb)
	return b
