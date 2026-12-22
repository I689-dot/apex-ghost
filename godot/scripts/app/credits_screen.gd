class_name CreditsScreen
extends RefCounted
## The Credits page (Settings › Account › About): everything of other people's in the game, with its author, licence and
## source, then the licences in full. The CC-BY, OFL, MPL, BSD and MIT licences and the Copernicus terms need this to
## reach the player (the audit, A-REL-2). The credits come from assets_static/credits.json, which
## tests/build_credits.gd makes from assets_credits.md (edit that one); the engine's own licences from Engine.
## A licence opens on a page of its own, over this one, and its text is read and laid out only then (LicenceText).

const FILE := "res://assets_static/credits.json"
## The widest the page's column gets on a PC (px): a line of text across the whole screen is hard to read.
const COLUMN_W := 1040.0
## The width (px) a credit's texts start at, about what they end up with: from no width they were first laid out one
## word to a line, and the page took twice as long to build (62 -> 32 ms on the PC).
const TEXT_W := 800.0

static func data() -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	return d if d is Dictionary else {"notices": [], "groups": [], "licences": {}}

## The licences shown in full: [[title, licence, text (Callable() -> String)], ...], each file once.
static func licence_texts(d: Dictionary) -> Array:
	var out: Array = [
		["Godot Engine", "MIT", func() -> String: return Engine.get_license_text()],
		[I18n.t("Components of Godot Engine"), I18n.t("Several"), engine_components],
	]
	var seen := {}
	for g: Dictionary in d.groups:
		for r: Dictionary in g.rows:
			var path: String = r.file
			if path != "" and not seen.has(path):
				seen[path] = true
				out.append([r.source, r.licence, func() -> String: return FileAccess.get_file_as_string(path)])
	return out

## The libraries built into the engine: each one's copyright lines and licence, then those licences' texts.
static func engine_components() -> String:
	var out := PackedStringArray()
	for c: Dictionary in Engine.get_copyright_info():
		out.append(c.name)
		for p: Dictionary in c.parts:
			for who: String in p.copyright:
				out.append("    © " + who)
			out.append("    " + I18n.t("Licence: {l}", {"l": p.license}))
		out.append("")
	var texts := Engine.get_license_info()
	for k: String in texts:
		out.append_array(["", "-".repeat(60), k, "-".repeat(60), "", texts[k]])
	return "\n".join(out)

# ------------------------------------------------------------------ pages ---

static func open(app: App) -> Control:
	var d := data()
	# a phone's page in its menus' look (MobileKit), a computer's as it was
	var phone := app.mobile_layout()
	if phone:
		MobileKit.measure(app)
	var col := MobileKit.vbox(0.2) if phone else UIW.vbox(0)
	for n: String in d.notices:
		col.add_child(MobileKit.wrap(MobileKit.text(I18n.t(n), 1.25, MobileKit.SOFT, 500)) if phone else UIW.margins(UIW.muted(I18n.t(n)), 8, 0, 8, 6))
	for g: Dictionary in d.groups:
		_head(col, I18n.t(g.title), phone)
		for r: Dictionary in g.rows:
			var by := "%s · %s" % [r.author, r.licence]
			# where it is from, unless its name or its author says so already
			if not (String(r.author) + String(r.what)).contains(r.source):
				by += " · " + String(r.source)
			col.add_child(_row(r.what, by, _link(r.url, phone), phone))
	_head(col, I18n.t("Licences on the web"), phone)
	for k: String in d.licences:
		col.add_child(_row(k, d.licences[k], _link(d.licences[k], phone), phone))
	_head(col, I18n.t("Licences in full"), phone)
	for t: Array in licence_texts(d):
		var read := func() -> void: open_text(app, t[0], t[2])
		col.add_child(_row(t[0], t[1], MobileKit.btn(I18n.t("Read"), "dark", read, {"h": 3.6}) if phone else UIKit.button(I18n.t("Read"), read), phone))
	if phone:
		return _phone_page(app, I18n.t("Credits"), col)
	return _page(app, I18n.t("Credits"), UIW.scroll(_column(app, col)))

## One licence's text, on a page over the credits.
static func open_text(app: App, title: String, text: Callable) -> Control:
	var lt := LicenceText.new(text.call())
	if app.mobile_layout():
		var page := _phone_page(app, title, lt)
		lt.scrolled_by(page.get_meta("scroll") as ScrollContainer)
		return page
	var sc := UIW.scroll(_column(app, lt))
	lt.scrolled_by(sc)
	return _page(app, title, sc)

## A full page over whatever is on screen, as the settings': ‹, Done, Esc, the pad's B and the phone's back close it.
static func _page(app: App, title: String, sc: ScrollContainer) -> Control:
	var root := Control.new()
	UIKit.full(root)
	root.theme = UIKit.theme
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.02, 0.05, 0.98)
	UIKit.full(dim)
	root.add_child(dim)
	var decor := MenuDecor.new()
	UIKit.full(decor)
	root.add_child(decor)
	# the page below gets the pad's focus back where it was
	var from := app.get_viewport().gui_get_focus_owner()
	var shown := from != null and from.has_focus(true)
	var close := func() -> void:
		root.queue_free()
		if is_instance_valid(from) and from.is_visible_in_tree():
			from.grab_focus(not shown)
	root.set_meta("close", close)
	# a dark panel under the text: the backdrop's crimson corner made its first lines hard to read
	sc.add_theme_stylebox_override("panel", UIKit.box(Color(UIKit.NAVY_SOLID, 0.94), UIKit.HAIR, 1, 8, Vector2(16, 12)))
	var scr := UIW.screen(UIW.top_bar({"title": title, "back": close}), sc, UIW.action_bar(null, [UIW.action(I18n.t("Done"), close, true)]))
	UIKit.full(scr)
	root.add_child(scr)
	UIW.open_modal(app.overlay_layer, root, "credits|" + title)
	root.modulate.a = 0.0
	root.create_tween().tween_property(root, "modulate:a", 1.0, 0.15)
	_focus_when_laid_out(sc)
	return root

## The page on a phone: the menus' top bar (back closes it; Esc, the pad's B and the phone's back too) over a dark
## panel that scrolls, everything in rem.
static func _phone_page(app: App, title: String, content: Control) -> Control:
	var root := Control.new()
	UIKit.full(root)
	root.theme = UIKit.theme
	var dim := ColorRect.new()
	dim.color = Color(MobileKit.INK, 0.97)
	UIKit.full(dim)
	root.add_child(dim)
	var from := app.get_viewport().gui_get_focus_owner()
	var shown := from != null and from.has_focus(true)
	var close := func() -> void:
		root.queue_free()
		if is_instance_valid(from) and from.is_visible_in_tree():
			from.grab_focus(not shown)
	root.set_meta("close", close)
	# (no wallet: nothing is bought here)
	MobileKit.top_bar(app, root, title, close, [Control.new()], false)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var inner := MobileKit.pad(content, 0.0, 0.0, 1.0, 0.0)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(inner)
	root.set_meta("scroll", sc)
	var box := MobileKit.panel(sc, Vector2(1.6, 1.2))
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: Array in [[SIDE_LEFT, MobileKit.PAD], [SIDE_TOP, MobileKit.TOP], [SIDE_RIGHT, -MobileKit.PAD], [SIDE_BOTTOM, -1.6]]:
		box.set_offset(side[0], MobileKit.r(side[1]))
	root.add_child(MobileKit.enter(box, "b"))
	UIW.open_modal(app.overlay_layer, root, "credits|" + title)
	_focus_when_laid_out(sc)
	return root

## The first focus, once the texts have wrapped: before, they were one word wide and the page so tall that following the
## focus left it scrolled to its end.
static func _focus_when_laid_out(sc: ScrollContainer) -> void:
	var tree := sc.get_tree()
	for i in 2:
		await tree.process_frame
	if is_instance_valid(sc):
		UIW.focus_first(sc)

## The page's content: the whole width on a phone, a centred column on a PC.
static func _column(app: App, c: Control) -> Control:
	var m := UIW.margins(c, 0, 0, 14, 12)
	if UIKit.touch():
		return m
	# (the screen's margins, the panel's and the scroll bar)
	m.custom_minimum_size.x = minf(COLUMN_W, app.get_viewport().get_visible_rect().size.x - 140.0)
	var mid := UIW.hbox(0)
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_child(m)
	return mid

# ------------------------------------------------------------------- rows ---

## A section's heading (a gap above all but the first).
static func _head(col: Control, text: String, phone: bool = false) -> void:
	if phone:
		col.add_child(MobileKit.pad(MobileKit.title(text, 1.9), 0.0, 1.6 if col.get_child_count() > 0 else 0.4, 0.0, 0.4))
		return
	col.add_child(UIW.margins(UIW.section(text), 0, 22 if col.get_child_count() > 0 else 0, 0, 0))

## What it is over who made it and its licence (both wrap: some are long), with a button on the right.
static func _row(what: String, by: String, button: Button, phone: bool = false) -> Control:
	if phone:
		var words := MobileKit.vbox(0.2)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.add_child(MobileKit.wrap(MobileKit.text(what, 1.45, Color.WHITE, 700)))
		words.add_child(MobileKit.wrap(MobileKit.text(by, 1.2, MobileKit.SOFT, 500)))
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		return MobileKit.pad(MobileKit.row([words, button], 1.2), 0.0, 0.5, 0.0, 0.5)
	var line := UIW.hbox(14)
	var text := UIW.vbox(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	var name := UIKit.label(what, 17 if UIKit.touch() else 16, UIKit.TEXT, false, 600)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var who := UIW.muted(by, 14)
	for l: Label in [name, who]:
		l.size.x = TEXT_W
		text.add_child(l)
	line.add_child(text)
	button.custom_minimum_size.x = 104
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(button)
	return UIW.row_line(line)

## A button that opens an address in the browser.
static func _link(url: String, phone: bool = false) -> Button:
	var open_it := func() -> void: OS.shell_open(url)
	var b: Button = MobileKit.btn(I18n.t("Open"), "dark", open_it, {"h": 3.6}) if phone else UIKit.button(I18n.t("Open"), open_it)
	b.tooltip_text = url
	return b
