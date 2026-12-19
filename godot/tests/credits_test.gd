extends Node
## The Credits page (the audit, A-REL-2): credits.json is what assets_credits.md says, every row that must be credited has its
## title, author, licence and link, no private model is named, every licence's text is there and covered by the export's
## include filters, and the page opens from the settings and builds, its long texts only when they are opened.
## CREDITS_SHOT=<dir> saves pictures of it (a rendered run: tools/godot/offscreen.sh; APEX_TOUCH=1 for the phone).
##   tools/godot/gd.sh tests/credits_test.gd

const Build := preload("res://tests/build_credits.gd")

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var raw := FileAccess.get_file_as_string(CreditsScreen.FILE)
	_ok(raw == Build.json(), "credits.json is made from assets_credits.md (else: tools/godot/gd.sh tests/build_credits.gd)")
	var d := CreditsScreen.data()
	var rows: Array = []
	for g: Dictionary in d.groups:
		rows.append_array(g.rows)
	var bad := rows.filter(func(r: Dictionary) -> bool: return r.what == "" or r.author == "" or r.licence == "" or not r.url.begins_with("https://"))
	_ok(rows.size() > 30 and bad.is_empty(), "%d credits in %d groups, each with a title, an author, a licence and a link %s" % [rows.size(), d.groups.size(), bad])
	var ccby := rows.filter(func(r: Dictionary) -> bool: return r.licence.begins_with("CC-BY"))
	_ok(ccby.size() > 10 and ccby.all(func(r: Dictionary) -> bool: return d.licences.has(r.licence)), "%d CC-BY credits, their licence's address given" % ccby.size())
	# as many rows as the document's tables have with a CC-BY licence (none lost by the parser)
	var in_md := 0
	for line in FileAccess.get_file_as_string(Build.SOURCE).split("\n"):
		in_md += int(line.begins_with("|") and line.contains("| CC-BY") and line.count("|") > 4)
	_ok(ccby.size() == in_md, "every CC-BY row of the document is there (%d)" % in_md)
	_ok(d.notices.any(func(n: String) -> bool: return n.contains("Copernicus WorldDEM-30")), "the Copernicus notice is shown")
	for w in ["RESOURCES", "supplied by", "vecarz", ".zip", "user's own", "tools/"]:
		_ok(not raw.contains(w), "nothing of the private part: no \"%s\"" % w)

	# the licences' texts, and the files in the export
	var files: Array = rows.map(func(r: Dictionary) -> String: return r.file).filter(func(f: String) -> bool: return f != "")
	_ok(files.size() >= 10, "%d credits name their licence's file" % files.size())
	for f: String in files:
		_ok(FileAccess.get_file_as_string(f).length() > 400, "%s is there" % f)
	files.append(CreditsScreen.FILE)
	var cfg := ConfigFile.new()
	_ok(cfg.load("res://export_presets.cfg") == OK, "the export presets load")
	var presets := 0
	for s in cfg.get_sections():
		# (the circuits' packs export named resources only)
		if cfg.get_value(s, "export_filter", "") != "all_resources":
			continue
		presets += 1
		var out := files.filter(func(f: String) -> bool: return not _matches(f, cfg.get_value(s, "include_filter")) or _matches(f, cfg.get_value(s, "exclude_filter")))
		_ok(out.is_empty(), "%s exports every one of them %s" % [cfg.get_value(s, "name"), out])
	_ok(presets >= 2, "%d app presets checked" % presets)

	# the pages
	Settings.data.introCinematic = false
	var app: App = load("res://scripts/app/app.gd").new()
	add_child(app)
	await _frames(4)
	app.show_menu()
	await _frames(4)
	SettingsPanel._tab = "about"
	var panel := SettingsPanel.build(app, func() -> void: pass)
	await _frames(4)
	await _shot("about")
	var b := _button(panel, "OPEN")
	_ok(b != null, "Settings › Account › About has the credits' button")
	if b == null:
		get_tree().quit(1)
		return
	b.pressed.emit()
	await _frames(4)
	var page: Control = app.top_modal()
	_ok(page != panel, "it opens the credits over the settings")
	await _shot("credits")
	var shown := page.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_ok(rows.all(func(r: Dictionary) -> bool: return shown.has(r.what)), "every credit is on the page")
	_ok(page.find_children("*", "Button", true, false).filter(func(x: Button) -> bool: return x.text == "OPEN").size() == rows.size() + d.licences.size(), "each with a button that opens its source")
	_ok(not shown.any(func(t: String) -> bool: return t.length() > 600), "no licence text is built before it is opened")
	var sc: ScrollContainer = page.find_children("*", "ScrollContainer", true, false)[0]
	_ok(sc.get_child(0).size.x <= sc.size.x + 0.5, "the page fits its width (%d of %d)" % [sc.get_child(0).size.x, sc.size.x])
	await _frames(4)
	_ok(sc.scroll_vertical == 0, "it opens at its top")
	if OS.get_environment("CREDITS_SHOT") != "":
		for i in [1, 2, 3]:
			sc.scroll_vertical = int(sc.size.y * 0.95 * i)
			await _shot("credits_%d" % i)
		sc.scroll_vertical = 1000000
		await _shot("credits_end")
	var texts := CreditsScreen.licence_texts(d)
	var reads := page.find_children("*", "Button", true, false).filter(func(x: Button) -> bool: return x.text == "READ")
	_ok(reads.size() == texts.size(), "%d licences to read in full" % reads.size())
	for i in texts.size():
		(reads[i] as Button).pressed.emit()
		await _frames(1)
		var reader: Control = app.top_modal()
		var lts := reader.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is LicenceText)
		if reader == page or lts.is_empty():
			_ok(false, "%s opens" % texts[i][0])
			continue
		var lt: LicenceText = lts[0]
		var longest := 0.0
		var t := Time.get_ticks_usec()
		for k in 2000:
			if lt.done():
				break
			await get_tree().process_frame
			longest = maxf(longest, (Time.get_ticks_usec() - t) / 1000.0)
			t = Time.get_ticks_usec()
		await _frames(2)
		var all := "\n".join(lt.get_children().map(func(l: Label) -> String: return l.text))
		var want: String = texts[i][2].call()
		_ok(want.length() > 400 and all == want.strip_edges(false), "%s: the whole text is shown (%d lines)" % [texts[i][0], want.split("\n").size()])
		# (a line for people: compare.sh leaves the times out)
		print("%s: longest frame while it fills %.1f ms, %d blocks" % [texts[i][0], longest, lt.get_child_count()])
		if i < 3:
			await _shot("licence_%d" % i)
		if i == 1:
			var rsc: ScrollContainer = reader.find_children("*", "ScrollContainer", true, false)[0]
			var down := InputEventAction.new()
			down.action = "ui_down"
			down.pressed = true
			rsc.gui_input.emit(down)
			_ok(rsc.scroll_vertical > 50, "down on the pad scrolls the text")
			rsc.scroll_vertical = int(rsc.get_v_scroll_bar().max_value * 0.7)
			await _shot("licence_1_far")
		_ok(app.go_back() and app.top_modal() == page, "back closes it, the credits stay")
		await _frames(2)
	_ok(app.go_back() and app.top_modal() == panel, "back closes the credits, the settings stay")
	_ok(app.go_back() and app.top_modal() == null, "back closes the settings")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot(n: String) -> void:
	var dir := OS.get_environment("CREDITS_SHOT")
	if dir == "":
		return
	await get_tree().create_timer(0.4).timeout
	get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [dir, "phone" if UIKit.touch() else "pc", n])

func _button(root: Node, text: String) -> Button:
	for x: Button in root.find_children("*", "Button", true, false):
		if x.text == text:
			return x
	return null

## As the exporter's filters: a pattern against the path in the project or the file's name, any case.
func _matches(path: String, filter: String) -> bool:
	for p in filter.split(","):
		var pat := p.strip_edges()
		if pat != "" and (path.trim_prefix("res://").matchn(pat) or path.get_file().matchn(pat)):
			return true
	return false
