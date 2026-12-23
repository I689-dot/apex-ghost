class_name SettingsPanel
extends RefCounted
## Settings (port of ui/settingsPanel.ts, reorganised after iRacing's options and laid out as Le Mans Ultimate's):
## five top tabs (Graphics, Gameplay, Audio, Controls, Account) with their pages as sub-tabs (Quality, Display, View;
## Driving, Interface; Keyboard / Touch, Controller; Account, Presets, About: SettingsPages), each page in big titled sections of hairline rows with ‹ value › steppers,
## switches and sliders, and the help for the row under the pointer or the pad on the right. Every change is saved and
## `on_change` called after it.

const ACTION_LABEL := {
	"throttle": "Throttle", "brake": "Brake / reverse", "steerLeft": "Steer left", "steerRight": "Steer right", "handbrake": "Handbrake",
	"shiftUp": "Shift up", "shiftDown": "Shift down", "resetCar": "Reset to track", "toggleGearbox": "Manual / automatic",
	"lookLeft": "Look left", "lookRight": "Look right", "lookBack": "Look back", "timing": "Timing screen (hold)", "pause": "Pause menu",
	"camera": "Change camera", "damage": "Damage report (hold)", "tvCamera": "TV cameras",
	"deltaMode": "Delta reference (best / optimal / sectors)",
	"brakeBiasUp": "Brake bias forward", "brakeBiasDown": "Brake bias rearward", "tcCycle": "Traction control level", "absToggle": "ABS on / off", "chat": "Text chat", "replay": "Replay",
}
## The graphics page's detail groups by section (a group takes its settings from the preset picked for it).
const SECTIONS := [
	["World detail", [
		["viewDistance", "View distance", "How far buildings, barriers and detailed cars are drawn"],
		["trees", "Trees", "Forest density and distance"], ["grass", "Grass", "The 3D lawn and grass blades on the verges"],
		["crowd", "Spectators", "People on the grandstands"], ["clouds", "Sky and clouds", "Flat, lit, or with deep self-shadowing"],
	]],
	["Shadows and lighting", [
		["shadows", "Shadows", "Shadow sharpness and how far they reach"], ["ao", "Ambient occlusion", "Soft contact shadows in corners and under cars"],
	]],
	["Image quality", [["textures", "Textures and reflections", "Texture filtering at grazing angles, reflections"]]],
	["Post-processing", [["effects", "Effects", "Bloom, colour grade and rain"]]],
	["Your car", [["cockpit", "Cockpit detail", "The full interior model in the cockpit view"], ["mirrors", "Mirror updates", "Low: the mirrors redraw every other frame"]]],
	["Other cars", [["carDetail", "Car detail distance", "How far other cars keep their detailed model"]]],
]
const PRESET_NOTE := {
	"low": "Low: no shadows or post-processing, short view distance. For integrated graphics and phones.",
	"medium": "Medium: shadows, bloom and grass at a moderate distance. A good default for phones.",
	"high": "High: sharper shadows, ambient occlusion and a long view distance.",
	"ultra": "Ultra: the best picture the game can make, with no regard to performance.",
}

static var _tab := "graphics"
## Old page names (a player's last page) and their new ones.
const RENAMED := {"general": "interface", "camera": "view", "sound": "audio"}
## The pages under the five top tabs (Le Mans Ultimate's Gameplay / Controls / Graphics / Sound with sub-tabs, and the
## account with its presets and the credits).
const GROUPS := [["graphics", "Graphics", ["graphics", "display", "view"]], ["gameplay", "Gameplay", ["driving", "interface"]], ["audio", "Audio", ["audio"]], ["controls", "Controls", ["controls", "controller"]], ["account", "Account", ["account", "presets", "about"]]]
## The help column: the row under the pointer or the pad's focus explains itself there (a phone shows the help in the rows).
static var _help_title: Label = null
static var _help_text: Label = null
static var _inline_hints := true
## Which look builds the rows: the phone's (MobileSettings) while its page draws, else the PC's. The page builders
## below are the one list of settings; the row helpers draw them in either look.
static var _phone := false

static func _pct(v: float) -> String:
	return "%d %%" % roundi(v * 100.0)

static func _group_of(page: String) -> Array:
	for g: Array in GROUPS:
		if (g[2] as Array).has(page):
			return g
	return GROUPS[0]

## The settings, over whatever is on screen (menu, lobby or the pause menu): a page of its own with the top bar, the
## rows in the middle and the help on the right. Closes with Done, ‹, Esc or the pad's B.
static func build(app: App, on_change: Callable) -> Control:
	if app.mobile_layout():
		return MobileSettings.build(app, on_change)
	var touch := UIKit.touch()
	var vp := app.get_viewport().get_visible_rect().size
	var wide := not touch and vp.x >= 1180.0
	_inline_hints = not wide
	var root := Control.new()
	UIKit.full(root)
	root.theme = UIKit.theme
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.02, 0.05, 0.97)
	UIKit.full(dim)
	root.add_child(dim)
	var decor := MenuDecor.new()
	UIKit.full(decor)
	root.add_child(decor)
	var close := func() -> void:
		_help_title = null
		_help_text = null
		root.queue_free()
	root.set_meta("close", close)
	var changed := func() -> void:
		Settings.save()
		on_change.call()
	var is_touch := DisplayServer.is_touchscreen_available()
	var page_label := _page_names(is_touch)
	var holder := MarginContainer.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sub_row := CenterContainer.new()
	sub_row.custom_minimum_size = Vector2(0, 42 if touch else 46)
	var help_col := UIW.vbox(10)
	help_col.custom_minimum_size = Vector2(300, 0)
	help_col.visible = wide
	_help_title = UIKit.label("", 26, UIKit.DIM, true, 600)
	_help_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_text = UIKit.label("", 15, UIKit.SOFT)
	_help_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_col.add_child(_help_title)
	var help_box := PanelContainer.new()
	help_box.add_theme_stylebox_override("panel", UIKit.box(Color(1, 1, 1, 0.05), Color(1, 1, 1, 0.16), 1, 2, Vector2(14, 12)))
	help_box.add_child(_help_text)
	help_col.add_child(help_box)
	var devices := UIW.vbox(2)
	help_col.add_child(UIW.spacer())
	help_col.add_child(devices)
	# the bar is made after the page switcher: the switcher finds its tab row through this dictionary
	var bar := {}
	# (a lambda captures by value: it reaches itself through this dictionary, else it calls an empty Callable)
	var _self := {}
	_self.show = func(key: String) -> void:
		_tab = key
		_phone = false
		var grp := _group_of(key)
		for b: UIW.TabButton in (bar.tabs.get_children() if bar.has("tabs") and bar.tabs != null else []):
			b.set_active(b.get_meta("key") == grp[0])
		for c in sub_row.get_children():
			c.queue_free()
		if (grp[2] as Array).size() > 1:
			sub_row.add_child(UIW.tabs((grp[2] as Array).map(func(k: String) -> Array: return [k, page_label[k]]), key, func(k: String) -> void: _self.show.call(k), true))
		for c in holder.get_children():
			c.queue_free()
		_help_title.text = String(page_label[key]).to_upper()
		_help_text.text = I18n.t("Point at a setting, or move to it with the pad, to see what it does.")
		for c in devices.get_children():
			c.queue_free()
		if key == "controls" or key == "controller":
			devices.add_child(UIKit.label(I18n.t("Detected devices").to_upper(), 22, UIKit.DIM, true, 600))
			var pads := Input.get_connected_joypads()
			if pads.is_empty():
				devices.add_child(UIKit.label(I18n.t("No controller connected"), 14, UIKit.SOFT))
			for d in pads:
				devices.add_child(UIKit.label(Input.get_joy_name(d), 14, UIKit.SOFT))
		var col := UIW.vbox(0)
		_fill(col, key, app, changed, _self.show, is_touch)
		col.add_child(UIW.spacer(false))
		var sc := UIW.scroll(UIW.margins(col, 0, 0, 14, 12))
		holder.add_child(sc)
	var on_group := func(g: String) -> void:
		for grp: Array in GROUPS:
			if grp[0] == g:
				_self.show.call(grp[2][0])
				UIW.focus_first.call_deferred(holder)
	var top := UIW.top_bar({
		"title": I18n.t("Settings"), "back": close,
		"tabs": GROUPS.map(func(g: Array) -> Array: return [g[0], I18n.t(g[1])]), "tab": "", "on_tab": on_group, "tabs_left": touch,
	})
	# the tab row is the bar's own: found once to light the current group
	bar.tabs = _find_tabs(top)
	var body := UIW.hbox(36)
	var mid := UIW.vbox(0)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_stretch_ratio = 2.6
	mid.add_child(holder)
	body.add_child(mid)
	help_col.size_flags_stretch_ratio = 1.0
	help_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(help_col)
	var col := UIW.vbox(0)
	col.add_child(top)
	col.add_child(sub_row)
	var done := UIW.action(I18n.t("Done"), close, true)
	var scr := UIW.screen(col, body, UIW.action_bar(null, [done]))
	UIKit.full(scr)
	root.add_child(scr)
	_self.show.call(_start_page())
	UIW.open_modal(app.overlay_layer, root, "settings")
	root.modulate.a = 0.0
	root.create_tween().tween_property(root, "modulate:a", 1.0, 0.15)
	UIW.focus_first.call_deferred(holder)
	return root

## The pages' names on their tabs.
static func _page_names(is_touch: bool) -> Dictionary:
	return {
		"graphics": I18n.t("Quality"), "display": I18n.t("Display"), "view": I18n.t("View"), "driving": I18n.t("Driving"), "interface": I18n.t("Interface"),
		"audio": I18n.t("Audio"), "controls": I18n.t("Touch") if is_touch else I18n.t("Keyboard"), "controller": I18n.t("Controller"),
		"account": I18n.t("Account"), "presets": I18n.t("Presets"), "about": I18n.t("About"),
	}

## The page the settings open on: the one last shown (an old name: its new one), else Quality.
static func _start_page() -> String:
	var start: String = RENAMED.get(_tab, _tab)
	for g: Array in GROUPS:
		if (g[2] as Array).has(start):
			return start
	return "graphics"

## A page's rows into `col`; `show` draws a page (this one again after a change that moves other rows).
static func _fill(col: Control, key: String, app: App, changed: Callable, show: Callable, is_touch: bool) -> void:
	match key:
		"graphics":
			_graphics(col, changed, show)
		"display":
			_display(col, changed)
		"view":
			_view(col, changed)
		"driving":
			_driving(col, changed, func() -> void: show.call("driving"))
		"interface":
			_interface(col, changed, app)
		"audio":
			_sound(col, changed)
		"controls":
			if is_touch:
				_touch(col)
			else:
				_controls(col, changed, show)
		"controller":
			_controller(col, changed, app)
		"account":
			SettingsPages.account(col, app, changed, func() -> void: show.call("account"))
		"presets":
			SettingsPages.presets(col, app, changed, func() -> void: show.call("presets"))
		"about":
			SettingsPages.about(col, app)

static func _find_tabs(n: Node) -> HBoxContainer:
	for c in n.get_children():
		if c is HBoxContainer and c.get_child_count() > 0 and c.get_child(0) is UIW.TabButton:
			return c
		var r := _find_tabs(c)
		if r != null:
			return r
	return null

# --------------------------------------------------------------- row kinds ---

## A row: the label on the left, the control on the right, a hairline under it; the pointer or the focus lights it and
## puts its help in the help column (or under the label on a phone).
static func _row(label: String, ctrl: Control, hint: String = "") -> Control:
	if _phone:
		return MobileSettings.row(label, ctrl, hint)
	var touch := UIKit.touch()
	var p := PanelContainer.new()
	var normal := UIKit.box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0, Vector2(10, 6 if touch else 4))
	normal.border_color = UIKit.HAIR
	normal.border_width_bottom = 1
	var lit: StyleBoxFlat = normal.duplicate()
	lit.bg_color = UIKit.ROW_HI
	p.add_theme_stylebox_override("panel", normal)
	p.custom_minimum_size = Vector2(0, 50 if touch else 40)
	var r := UIW.hbox(12)
	var left := UIW.vbox(0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(UIKit.label(label, 17 if touch else 16, UIKit.TEXT, false, 600))
	if hint != "" and _inline_hints:
		left.add_child(UIW.muted(hint, 13))
	r.add_child(left)
	ctrl.size_flags_horizontal = Control.SIZE_SHRINK_END
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(ctrl)
	p.add_child(r)
	var on := func() -> void:
		p.add_theme_stylebox_override("panel", lit)
		if _help_title != null and is_instance_valid(_help_title):
			_help_title.text = label.to_upper()
			_help_text.text = hint if hint != "" else I18n.t("Point at a setting, or move to it with the pad, to see what it does.")
	var off := func() -> void:
		if not p.is_inside_tree():
			return
		var f := p.get_viewport().gui_get_focus_owner()
		var focused := f != null and p.is_ancestor_of(f)
		if not focused and not p.get_global_rect().has_point(p.get_global_mouse_position()):
			p.add_theme_stylebox_override("panel", normal)
	p.mouse_entered.connect(on)
	p.mouse_exited.connect(off)
	for c: Control in _focusables(ctrl):
		c.focus_entered.connect(on)
		c.focus_exited.connect(off)
	return p

static func _focusables(c: Control) -> Array:
	var out: Array = []
	if c.focus_mode != Control.FOCUS_NONE:
		out.append(c)
	for ch in c.get_children():
		if ch is Control:
			out.append_array(_focusables(ch))
	return out

static func _toggle(col: Control, label: String, hint: String, d: Dictionary, key: String, changed: Callable) -> void:
	var sw := _switch(d[key], func(v: bool) -> void: d[key] = v; changed.call())
	col.add_child(_row(label, sw, hint))

static func _range(col: Control, label: String, hint: String, d: Dictionary, key: String, lo: float, hi: float, step: float, fmt: Callable, changed: Callable) -> void:
	if _phone:
		col.add_child(_row(label, MobileSettings.slider(d[key], lo, hi, step, fmt, func(v: float) -> void: d[key] = v; changed.call()), hint))
		return
	var out := UIKit.label(fmt.call(d[key]), 16, UIKit.TEXT, false, 600)
	out.custom_minimum_size = Vector2(76, 0)
	out.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var s := UIW.slider(d[key], lo, hi, step, func(v: float) -> void: d[key] = v; out.text = fmt.call(v); changed.call())
	s.custom_minimum_size = Vector2(240, 30)
	var box := UIW.hbox(10)
	box.add_child(s)
	box.add_child(out)
	col.add_child(_row(label, box, hint))

static func _select(col: Control, label: String, hint: String, d: Dictionary, key: String, options: Array, changed: Callable, cast: Callable = Callable()) -> void:
	var cur: Variant = d[key]
	var o := _stepper(str(cur), options, func(v: Variant) -> void: d[key] = cast.call(v) if cast.is_valid() else v; changed.call())
	col.add_child(_row(label, o, hint))

## A section's heading (a gap above all but the first).
static func _head(col: Control, text: String) -> void:
	if _phone:
		MobileSettings.head(col, text)
		return
	if col.get_child_count() > 0:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 22)
		col.add_child(gap)
	col.add_child(UIW.section(text))

## Buttons under a section, on the left.
static func _buttons(col: Control, buttons: Array) -> void:
	if _phone:
		MobileSettings.buttons(col, buttons)
		return
	var row := UIW.hbox(8)
	for b: Control in buttons:
		row.add_child(b)
	col.add_child(UIW.margins(row, 0, 10, 0, 4))

## The controls a row holds, in the look that draws (see _phone).
static func _switch(value: bool, on: Variant) -> Control:
	return MobileSettings.toggle(value, on) if _phone else UIW.switch(value, on)

static func _stepper(current: Variant, options: Array, on: Callable) -> Control:
	return MobileSettings.choice(current, options, on) if _phone else UIW.stepper(current, options, on)

## A slider; with `fmt`, its value beside it.
static func _slide(value: float, lo: float, hi: float, step: float, on: Callable, fmt: Callable = Callable()) -> Control:
	if _phone:
		return MobileSettings.slider(value, lo, hi, step, fmt if fmt.is_valid() else _pct, on)
	if not fmt.is_valid():
		return UIW.slider(value, lo, hi, step, on)
	var out := UIKit.label(fmt.call(value), 15, UIKit.MUTED)
	var s := UIW.slider(value, lo, hi, step, func(v: float) -> void: on.call(v); out.text = fmt.call(v))
	var r := UIW.hbox(8)
	r.add_child(s)
	r.add_child(out)
	return r

static func _button(text: String, cb: Callable = Callable(), primary: bool = false) -> Button:
	return MobileSettings.button(text, cb, primary) if _phone else UIKit.button(text, cb, primary)

## A button's words, changed after it was made.
static func _words(b: Button, text: String) -> void:
	if b is MobileKit.Tap:
		MobileSettings.words(b, text)
	else:
		b.text = text

## A line of explanation between the rows, and the margins round it.
static func _note(text: String, size: int = 15) -> Label:
	return MobileSettings.note(text) if _phone else UIW.muted(text, size)

static func _margins(c: Control, l: int, t: int, r: int, b: int) -> Control:
	return MobileSettings.margins(c) if _phone else UIW.margins(c, l, t, r, b)

## A PC widget on the page (the controller's and the wheel's setups): the phone's letters and buttons on it.
static func _skin(c: Control) -> Control:
	return MobileSettings.skin(c) if _phone else c

## A value shown in a row (not a control).
static func _value(text: String, size: int = 16, colour: Color = UIKit.SOFT, display: bool = false, weight: int = 500) -> Label:
	return MobileSettings.value(text) if _phone else UIKit.label(text, size, colour, display, weight)

# ------------------------------------------------------------------- tabs ---

static func _levels() -> Array:
	return [["", I18n.t("Preset")], ["low", I18n.t("Low")], ["medium", I18n.t("Medium")], ["high", I18n.t("High")], ["ultra", I18n.t("Ultra")]]

## A graphics override row: "Preset" follows the preset; any other level takes that preset's values for the group.
static func _override(col: Control, label: String, hint: String, key: String, options: Array, cast: Callable, changed: Callable) -> void:
	var g: Dictionary = Settings.data.graphics
	col.add_child(_row(label, _stepper(str(g.get(key, "")), options, func(v: Variant) -> void:
		if v == "":
			g.erase(key)
		else:
			g[key] = cast.call(v) if cast.is_valid() else v
		changed.call()), hint))

static func _graphics(col: Control, changed: Callable, show: Callable) -> void:
	var S: Dictionary = Settings.data
	_head(col, I18n.t("Presets"))
	var note := _note("", 13)
	var refresh := func() -> void:
		var n := (S.graphics as Dictionary).size()
		note.text = I18n.t(PRESET_NOTE[S.quality]) + ("" if n == 0 else "\n" + I18n.t("Custom: {n} settings differ from the preset.", {"n": n}))
	var on_change := func() -> void:
		changed.call()
		refresh.call()
	_select(col, I18n.t("Quality preset"), "", S, "quality", [["low", I18n.t("Low")], ["medium", I18n.t("Medium")], ["high", I18n.t("High")], ["ultra", I18n.t("Ultra")]], func() -> void:
		S.graphics = {}
		S.qualityAuto = false
		changed.call()
		show.call("graphics"))
	col.add_child(_margins(note, 10, 8, 10, 0))
	refresh.call()
	_buttons(col, [_button(I18n.t("Back to the preset"), func() -> void:
		S.graphics = {}
		changed.call()
		show.call("graphics")), _button(I18n.t("Detect for this device"), func() -> void:
		S.quality = Settings.detect_quality()
		S.graphics = {}
		changed.call()
		show.call("graphics"))])
	for sec: Array in SECTIONS:
		_head(col, I18n.t(sec[0]))
		for grp: Array in sec[1]:
			_override(col, I18n.t(grp[1]), I18n.t(grp[2]), grp[0], _levels(), Callable(), on_change)
		if sec[0] == "Image quality":
			_override(col, I18n.t("Anti-aliasing"), I18n.t("TAA smooths jagged distant edges, fences and shimmering textures best"), "antialias",
				[["", I18n.t("Preset")], ["native", I18n.t("MSAA (fast)")], ["msaa", I18n.t("MSAA 4×")], ["smaa", I18n.t("SMAA")], ["taa", I18n.t("TAA (smoothest)")]], Callable(), on_change)
			_override(col, I18n.t("Supersampling"), I18n.t("Renders above your screen resolution and scales down: the sharpest, cleanest picture, at a big cost"), "superSample",
				[["", I18n.t("Preset")], ["1", I18n.t("Off")], ["1.25", "1.25×"], ["1.5", "1.5×"], ["2", I18n.t("2× (4 × the pixels)")]], func(v: Variant) -> float: return float(v), on_change)
		if sec[0] == "Your car":
			_toggle(col, I18n.t("Rear-view mirror"), I18n.t("What is behind you, at the top of the screen"), S, "mirror", changed)
		if sec[0] == "Other cars":
			if not S.has("carsFullDetail"):
				S["carsFullDetail"] = false
			_toggle(col, I18n.t("Full-resolution cars"), I18n.t("Every car with its full model at any distance (up to 2.5 million triangles each): the most detail, a big cost with a full grid (from the next session)"), S, "carsFullDetail", changed)

static func _display(col: Control, changed: Callable) -> void:
	var S: Dictionary = Settings.data
	var d: Dictionary = S.display
	var hz := roundi(DisplayServer.screen_get_refresh_rate())
	if not OS.has_feature("mobile"):
		_head(col, I18n.t("Window"))
		_select(col, I18n.t("Window mode"), "", d, "windowMode", [["windowed", I18n.t("Windowed")], ["borderless", I18n.t("Borderless full screen")], ["fullscreen", I18n.t("Exclusive full screen")]], changed)
		if not d.has("uiSize"):
			d["uiSize"] = "medium"
		_select(col, I18n.t("Interface size"), I18n.t("The menus and the HUD: Small for a big screen seen from close, Large to read them from the sofa."), d, "uiSize", [["small", I18n.t("Small")], ["medium", I18n.t("Medium")], ["large", I18n.t("Large")]], func() -> void:
			Graphics.apply_ui_size()
			changed.call())
		_toggle(col, I18n.t("Vertical sync"), I18n.t("No tearing; the frame rate stays at most the display's refresh rate"), d, "vsync", changed)
		if DisplayServer.get_screen_count() > 1:
			var screens: Array = [["-1", I18n.t("Automatic")]]
			for i in DisplayServer.get_screen_count():
				var sz := DisplayServer.screen_get_size(i)
				screens.append([str(i), I18n.t("Screen {n} ({w} × {h})", {"n": i + 1, "w": sz.x, "h": sz.y})])
			_select(col, I18n.t("Monitor"), I18n.t("Which screen the game opens on"), d, "screen", screens, changed, func(v: Variant) -> int: return int(v))
			_head(col, I18n.t("Triple screens"))
			_select(col, I18n.t("Side screens"), I18n.t("While racing, the monitors beside the game's carry the view on, each a window of its own (from the next race)"), d, "sideScreens", [["off", I18n.t("Off")], ["both", I18n.t("Left and right")], ["left", I18n.t("Left only")], ["right", I18n.t("Right only")]], changed)
			var angles: Array = [["0", I18n.t("Automatic (views meet edge to edge)")]]
			for a in range(30, 95, 5):
				angles.append([str(a), "%d°" % a])
			_select(col, I18n.t("Side screen angle"), I18n.t("How far round each side view is turned: match how your side monitors are angled"), d, "sideAngle", angles, changed, func(v: Variant) -> int: return int(v))
	_head(col, I18n.t("Frame rate"))
	var caps: Array = [["0", I18n.t("No limit")]]
	for r: int in [30, 45, 60, 90, 120, 144, 165, 240]:
		if r <= maxi(hz, 60) + 2 or r == 30:
			caps.append([str(r), "%d fps" % r])
	_select(col, I18n.t("Frame rate limit"), I18n.t("Lower: cooler and quieter, longer on a battery"), d, "maxFps", caps, changed, func(v: Variant) -> int: return int(v))
	var rates: Array = [[str(45), "45 fps"], [str(60), "60 fps"]]
	for r: int in [90, 120, 144]:
		if hz >= r - 2:
			rates.append([str(r), "%d fps" % r])
	_toggle(col, I18n.t("Dynamic resolution"), I18n.t("Lowers the resolution for a moment when the frame rate falls under the target"), S, "dynamicResolution", changed)
	_select(col, I18n.t("Dynamic resolution target"), "", S, "refreshRate", rates, changed, func(v: Variant) -> int: return int(v))
	_head(col, I18n.t("Resolution"))
	_range(col, I18n.t("Resolution scale"), I18n.t("The 3D picture's resolution against the screen's (the HUD stays sharp)"), S, "resolutionScale", 0.5, 1.0, 0.05, _pct, changed)
	_select(col, I18n.t("Upscaling"), I18n.t("How a picture under 100 % is brought to the screen: FSR keeps it sharper"), d, "upscaler", Graphics.upscalers().map(func(o: Array) -> Array: return [o[0], I18n.t(o[1])]), changed)
	_head(col, I18n.t("Menus"))
	if not d.has("menuLayout"):
		d.menuLayout = "auto"
	_select(col, I18n.t("Menu layout"), I18n.t("Phone: the garage home, career cups, season pass and contracts. PC: the sections along the top. From the next visit to the menu"), d, "menuLayout",
		[["auto", I18n.t("Automatic (phone on a touch screen)")], ["mobile", I18n.t("Phone")], ["classic", I18n.t("PC")]], changed)
	_head(col, I18n.t("Picture"))
	_range(col, I18n.t("Brightness"), "", S, "brightness", 0.6, 1.5, 0.05, _pct, changed)
	_range(col, I18n.t("Contrast"), "", d, "contrast", 0.8, 1.25, 0.01, _pct, changed)
	_range(col, I18n.t("Colour saturation"), "", d, "saturation", 0.6, 1.4, 0.01, _pct, changed)
	for k: Array in [["eyeAdaptation", true], ["lensFlare", true], ["hdr", false]]:
		if not d.has(k[0]):
			d[k[0]] = k[1]
	if not OS.has_feature("mobile"):
		_toggle(col, I18n.t("Eye adaptation"), I18n.t("The exposure follows what you see, slowly, as your eyes do: out of the forest into the sun, into the dark under the trees, the night (from the next session)"), d, "eyeAdaptation", changed)
		_toggle(col, I18n.t("Sun lens flare"), I18n.t("The sun's glare and flare when you look towards it"), d, "lensFlare", changed)
		if Graphics.hdr_supported():
			_toggle(col, I18n.t("HDR output"), I18n.t("On an HDR screen: the sun, headlights and floodlights as bright as they really are"), d, "hdr", func() -> void:
				Graphics.apply_hdr()
				changed.call())
		else:
			col.add_child(_row(I18n.t("HDR output"), _switch(false, null), I18n.t("Needs an HDR screen with HDR on in the system (Windows, macOS, or Linux on Wayland)")))

static func _view(col: Control, changed: Callable) -> void:
	var S: Dictionary = Settings.data
	_head(col, I18n.t("Camera"))
	_select(col, I18n.t("Pit stop camera"), "", S, "pitCamera", [["tv", I18n.t("TV camera on the crew")], ["car", I18n.t("Stay in the car")]], changed)
	_range(col, I18n.t("Head movement"), I18n.t("The head thrown by braking, acceleration and corners"), S, "headMovement", 0.0, 1.0, 0.05, _pct, changed)
	_range(col, I18n.t("Camera shake"), I18n.t("Kerbs, bumps and a flat-spotted tyre"), S, "cameraShake", 0.0, 1.0, 0.05, _pct, changed)
	_range(col, I18n.t("Look to apex"), I18n.t("The cockpit view turns into corners with the steering"), S, "lookToApex", 0.0, 2.0, 0.1, _pct, changed)
	_head(col, I18n.t("Field of view"))
	_range(col, I18n.t("Field of view"), I18n.t("Vertical, as iRacing and ACC count it: lower is more realistic on a desk monitor"), S, "fov", 25, 95, 1, func(v: float) -> String: return "%d°" % int(v), changed)
	# the calculator: the vertical angle the screen really covers from the eyes (16:9 assumed from its width)
	var sc: Dictionary = S.screen
	var result := _note("", 13)
	var calc := func() -> float:
		var aspect := maxf(1.0, float(DisplayServer.window_get_size().x) / maxf(1.0, float(DisplayServer.window_get_size().y)))
		var h := float(sc.widthCm) / aspect
		return rad_to_deg(2.0 * atan(h / 2.0 / maxf(1.0, float(sc.distanceCm))))
	var upd := func() -> void:
		result.text = I18n.t("Your screen covers {v}° of your view vertically.", {"v": "%.0f" % calc.call()})
	var cm := func(v: float) -> String: return "%d cm" % int(v)
	_range(col, I18n.t("Screen width"), I18n.t("The picture's visible width"), sc, "widthCm", 20, 200, 1, cm, func() -> void: changed.call(); upd.call())
	_range(col, I18n.t("Eyes to screen"), "", sc, "distanceCm", 30, 200, 1, cm, func() -> void: changed.call(); upd.call())
	col.add_child(_margins(result, 10, 8, 10, 0))
	upd.call()
	_buttons(col, [_button(I18n.t("Use this field of view"), func() -> void:
		S.fov = clampf(roundf(calc.call()), 25.0, 95.0)
		changed.call()
		result.text = I18n.t("Field of view set to {v}°.", {"v": "%d" % int(S.fov)}))])
	_head(col, I18n.t("Seat"))
	_range(col, I18n.t("Seat height"), I18n.t("Raise the cockpit camera to see more road"), S, "seatHeight", -0.1, 0.2, 0.01, func(v: float) -> String: return "%s%d cm" % ["+" if v >= 0 else "", roundi(v * 100)], changed)
	_range(col, I18n.t("Seat position"), I18n.t("Forward / back"), S, "seatForward", -0.25, 0.25, 0.01, func(v: float) -> String: return "%s%d cm" % ["+" if v >= 0 else "", roundi(v * 100)], changed)
	_head(col, I18n.t("Chase camera"))
	_range(col, I18n.t("Distance"), "", S.chase, "distance", 0.7, 1.6, 0.05, _pct, changed)
	_range(col, I18n.t("Height"), "", S.chase, "height", 0.5, 2.0, 0.05, _pct, changed)
	_range(col, I18n.t("Camera lag"), I18n.t("More: the car turns more in the frame before the camera follows"), S.chase, "lag", 0.3, 2.5, 0.05, _pct, changed)

static func _driving(col: Control, changed: Callable, refresh: Callable = Callable()) -> void:
	var S: Dictionary = Settings.data
	_head(col, I18n.t("Assist level"))
	col.add_child(_row(I18n.t("Level"), SettingsPages.assist_row(changed, refresh if refresh.is_valid() else func() -> void: pass), I18n.t("Casual: every assist and the full racing line. Standard: ABS, some traction control, braking zones. Expert: as the real car, manual gears, no line. Change any one below for Custom.")))
	_head(col, I18n.t("Assists"))
	_toggle(col, I18n.t("ABS"), "", S.assists, "abs", changed)
	_select(col, I18n.t("Traction control"), "", S.assists, "tc", [["0", I18n.t("Off")], ["1", I18n.t("Low")], ["2", I18n.t("High")]], changed, func(v: Variant) -> int: return int(v))
	_toggle(col, I18n.t("Stability control"), "", S.assists, "stability", changed)
	_toggle(col, I18n.t("Steering assist"), I18n.t("Automatic counter-steer"), S.assists, "steering", changed)
	_toggle(col, I18n.t("Manual gearbox"), "", S, "manualGearbox", changed)
	_head(col, I18n.t("Aids"))
	_select(col, I18n.t("Racing line"), I18n.t("Red: brake · yellow: lift · green: throttle"), S, "racingLine", [["off", I18n.t("Off")], ["corners", I18n.t("Braking zones")], ["full", I18n.t("Full lap")]], changed)
	_toggle(col, I18n.t("Best-lap ghost"), I18n.t("Your best valid lap replayed as a ghost car"), S, "ghost", changed)
	_head(col, I18n.t("Opponents"))
	_range(col, I18n.t("AI difficulty"), I18n.t("Their pace in the races you play solo or host (from the next session)"), S.ai, "difficulty", 0.8, 1.06, 0.01, _pct, changed)

static func _interface(col: Control, changed: Callable, app: App = null) -> void:
	var S: Dictionary = Settings.data
	_packs(col)
	_head(col, I18n.t("On-screen displays"))
	_select(col, I18n.t("Speed units"), "", S, "units", [["kmh", "km/h"], ["mph", "mph"]], changed)
	_toggle(col, I18n.t("Performance overlay"), I18n.t("Frame time, network and draw calls in a corner"), S, "showPerf", changed)
	_toggle(col, I18n.t("Opening titles"), I18n.t("The studio cinematic when the game starts"), S, "introCinematic", changed)
	_head(col, I18n.t("HUD"))
	var h: Dictionary = S.hud
	var edit := _button(I18n.t("Edit layout"), func() -> void:
		var ed := HudEditor.new()
		UIW.open_modal(app.overlay_layer if app != null else col.get_tree().root, ed, "hud_editor")
		ed.closed.connect(changed), true)
	col.add_child(_row(I18n.t("HUD layout"), edit, I18n.t("Move and size every block of the race HUD: the timing tower, the times, the dial, the map, the tyres.")))
	_range(col, I18n.t("HUD size"), "", h, "scale", 0.7, 1.4, 0.05, _pct, changed)
	_range(col, I18n.t("HUD opacity"), "", h, "opacity", 0.3, 1.0, 0.05, _pct, changed)
	_toggle(col, I18n.t("Timing tower"), "", h, "timing", changed)
	_toggle(col, I18n.t("Lap and position"), I18n.t("Lap, position and the lap times"), h, "lapInfo", changed)
	_toggle(col, I18n.t("Tyres and damage"), "", h, "tyres", changed)
	_toggle(col, I18n.t("Shift lights"), "", h, "revLights", changed)
	_toggle(col, I18n.t("On-screen messages"), I18n.t("Flags, penalties and lap messages"), h, "messages", changed)
	_toggle(col, I18n.t("Track map"), "", h, "map", changed)
	_head(col, I18n.t("Race overlays"))
	var o: Dictionary = S.overlays
	_toggle(col, I18n.t("Relative"), I18n.t("The cars just ahead and behind on the road, with the time to each"), o, "relative", changed)
	_toggle(col, I18n.t("Delta bar"), I18n.t("Gaining or losing against your best lap, as a bar"), o, "deltaBar", changed)
	_toggle(col, I18n.t("Inputs"), I18n.t("Throttle, brake and steering"), o, "inputs", changed)
	_toggle(col, I18n.t("Circuit map"), I18n.t("The whole circuit with numbered corners and cars (off: the map turning with you)"), o, "trackMap", changed)
	_toggle(col, I18n.t("Spotter"), I18n.t("Marks the side of the screen when a car is alongside"), o, "spotter", changed)

static func _sound(col: Control, changed: Callable) -> void:
	var A: Dictionary = Settings.data.audio
	_head(col, I18n.t("Main audio levels"))
	_range(col, I18n.t("Master volume"), "", A, "master", 0.0, 1.0, 0.05, _pct, changed)
	_range(col, I18n.t("Engines"), I18n.t("Your car and the cars around you"), A, "engine", 0.0, 1.0, 0.05, _pct, changed)
	_range(col, I18n.t("Effects"), I18n.t("Tyres, kerbs, wind, impacts, beeps"), A, "effects", 0.0, 1.0, 0.05, _pct, changed)
	_range(col, I18n.t("Ambience"), I18n.t("Crowd, birds, wind in the trees, thunder"), A, "ambience", 0.0, 1.0, 0.05, _pct, changed)
	_head(col, I18n.t("Mix"))
	_range(col, I18n.t("Opponents"), I18n.t("The other cars' engines"), A, "opponents", 0.0, 1.0, 0.05, _pct, changed)
	_range(col, I18n.t("Tyres and surfaces"), I18n.t("Squeal, kerbs, gravel, grass, scrapes"), A, "tyres", 0.0, 1.0, 0.05, _pct, changed)
	_toggle(col, I18n.t("Chimes and beeps"), I18n.t("Lap chimes and the start beeps"), A, "chimes", changed)

static func _key_name(code: String) -> String:
	var names := {"Space": "Space", "ShiftLeft": "L-Shift", "ShiftRight": "R-Shift", "ControlLeft": "L-Ctrl", "ControlRight": "R-Ctrl", "Escape": "Esc", "ArrowUp": "↑", "ArrowDown": "↓", "ArrowLeft": "←", "ArrowRight": "→"}
	if names.has(code):
		return names[code]
	return code.trim_prefix("Key").trim_prefix("Digit")

static func _controls(col: Control, changed: Callable, show: Callable) -> void:
	var S: Dictionary = Settings.data
	_head(col, I18n.t("Controls"))
	col.add_child(_margins(_note(I18n.t("Click a key, then press the new one. Two keys per action.")), 10, 8, 10, 6))
	for a: String in ACTION_LABEL:
		var keys := UIW.hbox(6)
		var codes: Array = S.bindings[a]
		for idx in codes.size():
			keys.add_child(_key_button(a, idx, _key_name(codes[idx]), S, changed, show))
		if codes.size() < 2:
			keys.add_child(_key_button(a, codes.size(), "+", S, changed, show))
		col.add_child(_row(I18n.t(ACTION_LABEL[a]), keys))
	_buttons(col, [_button(I18n.t("Reset keys"), func() -> void:
		S.bindings = Settings.DEFAULT_BINDINGS.duplicate(true)
		changed.call()
		show.call("controls"))])

static func _key_button(action: String, idx: int, text: String, S: Dictionary, changed: Callable, show: Callable) -> Button:
	var b := UIKit.button(text)
	b.custom_minimum_size = Vector2(78, 0)
	b.pressed.connect(func() -> void:
		b.text = "…"
		var listener := KeyCapture.new()
		b.add_child(listener)
		listener.captured.connect(func(code: String) -> void:
			listener.queue_free()
			if code != "":
				for other: String in S.bindings:
					S.bindings[other] = S.bindings[other].filter(func(k: String) -> bool: return k != code)
				var list: Array = S.bindings[action].duplicate()
				if idx < list.size():
					list[idx] = code
				else:
					list.append(code)
				S.bindings[action] = list.filter(func(k: String) -> bool: return k != "")
			changed.call()
			show.call("controls")))
	return b

## Waits for one key press (Esc clears the slot).
class KeyCapture:
	extends Node
	signal captured(code: String)
	func _input(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and not e.echo:
			get_viewport().set_input_as_handled()
			captured.emit("" if e.physical_keycode == KEY_ESCAPE else KeyMap.code_of(e.physical_keycode))

static func _touch(col: Control) -> void:
	_head(col, I18n.t("Touch"))
	var steer: Dictionary = {"steer": TouchPrefs.get_pref("steer")}
	col.add_child(_row(I18n.t("Steering"), _stepper(steer.steer, [["buttons", I18n.t("Arrow buttons")], ["slider", I18n.t("Slider")], ["tilt", I18n.t("Tilt the phone")]], func(v: Variant) -> void: TouchPrefs.set_pref("steer", v))))
	col.add_child(_row(I18n.t("Brake pedal"), _stepper(str(TouchPrefs.get_pref("brake")), [["analog", I18n.t("By thumb height")], ["full", I18n.t("Full at a touch")]], func(v: Variant) -> void: TouchPrefs.set_pref("brake", v)), I18n.t("By thumb height: low on the pedal brakes lightly, the top brakes fully")))
	var tr := {"v": TouchPrefs.get_pref("tiltRange")}
	var r := _slide(tr.v, 10, 50, 1, func(v: float) -> void: TouchPrefs.set_pref("tiltRange", v), func(v: float) -> String: return "%d°" % int(v))
	col.add_child(_row(I18n.t("Tilt range"), r, I18n.t("Tilt angle that gives full steering")))
	var inv := _switch(TouchPrefs.get_pref("tiltInvert"), func(v: bool) -> void: TouchPrefs.set_pref("tiltInvert", v))
	col.add_child(_row(I18n.t("Invert tilt"), inv, I18n.t("Swap the tilt direction")))
	var sz := _slide(TouchPrefs.get_pref("size"), 0.8, 1.3, 0.05, func(v: float) -> void: TouchPrefs.set_pref("size", v))
	col.add_child(_row(I18n.t("Pedal size"), sz))
	var op := _slide(TouchPrefs.get_pref("opacity"), 0.25, 1.0, 0.05, func(v: float) -> void: TouchPrefs.set_pref("opacity", v))
	col.add_child(_row(I18n.t("Controls opacity"), op))
	var hp := _switch(TouchPrefs.get_pref("haptics"), func(v: bool) -> void: TouchPrefs.set_pref("haptics", v))
	col.add_child(_row(I18n.t("Vibration"), hp, I18n.t("Short vibration on gear shifts and button presses")))

static func _controller(col: Control, changed: Callable, app: App = null) -> void:
	var S: Dictionary = Settings.data
	_head(col, I18n.t("Controller"))
	if app != null and app.gamepad != null:
		col.add_child(_margins(_skin(PadSetup.new(app.gamepad)), 10, 8, 10, 4))
	_head(col, I18n.t("Wheel, pedals and shifter"))
	col.add_child(_margins(_note(I18n.t("Bind each function to any connected device: a wheel base, separate pedals, an H-pattern or sequential shifter, a handbrake. Bound devices drive the car directly; nothing bound, a wheel is read as a gamepad."), 13), 10, 8, 10, 6))
	col.add_child(_margins(_skin(DeviceSetup.new(changed)), 10, 4, 10, 8))
	_head(col, I18n.t("Steering wheel"))
	col.add_child(_margins(_note(I18n.t("Logitech, Thrustmaster, Fanatec, Moza, Simucube and Simagic wheels are recognised. Set the wheel to 900° in its own software and the same here: each car then turns as its real lock allows."), 13), 10, 8, 10, 6))
	_select(col, I18n.t("Device"), "", S.wheel, "mode", [["auto", I18n.t("Recognise wheels automatically")], ["wheel", I18n.t("Always a steering wheel")], ["pad", I18n.t("Always a gamepad")]], changed)
	_range(col, I18n.t("Wheel rotation"), I18n.t("Lock to lock, as set on the wheel base: the car's own lock is used within it"), S.wheel, "rotationDeg", 180, 1080, 10, func(v: float) -> String: return "%d°" % int(v), changed)
	_range(col, I18n.t("Brake pedal curve"), I18n.t("1 = linear; higher = more travel near the locking point (load-cell pedals: about 1)"), S.wheel, "brakeCurve", 0.6, 2.4, 0.1, func(v: float) -> String: return "%.1f" % v, changed)
	_head(col, I18n.t("Gamepad"))
	var p: Dictionary = S.pad
	_range(col, I18n.t("Steering curve"), I18n.t("Higher = finer near the centre, same full lock"), p, "steerCurve", 1.0, 3.0, 0.1, func(v: float) -> String: return "%.1f" % v, changed)
	_range(col, I18n.t("Steering speed"), I18n.t("How fast the front wheels follow the stick"), p, "steerSpeed", 0.5, 1.6, 0.05, _pct, changed)
	_range(col, I18n.t("Speed sensitivity"), I18n.t("Calmer steering at high speed"), p, "speedSens", 0.0, 1.0, 0.05, _pct, changed)
	_range(col, I18n.t("Stick dead zone"), I18n.t("Raise it if the car drifts with the stick centred"), p, "deadzone", 0.0, 0.25, 0.01, _pct, changed)
	_range(col, I18n.t("Brake curve"), I18n.t("Higher = more trigger travel near the locking point"), p, "brakeCurve", 1.0, 2.5, 0.1, func(v: float) -> String: return "%.1f" % v, changed)
	_toggle(col, I18n.t("Vibration"), "", p, "vibration", changed)
	_head(col, I18n.t("Pedals"))
	_select(col, I18n.t("Pedals on"), "", p, "pedals", [["triggers", I18n.t("Triggers")], ["rightStick", I18n.t("Right stick (up / down)")]], changed)
	_range(col, I18n.t("Throttle dead zone"), "", p, "throttleDeadzone", 0.0, 0.3, 0.01, _pct, changed)
	_range(col, I18n.t("Throttle saturation"), I18n.t("Where the trigger reaches 100 %"), p, "throttleSaturation", 0.5, 1.0, 0.01, _pct, changed)
	_range(col, I18n.t("Throttle curve"), I18n.t("1 = linear; higher = finer at the start"), p, "throttleCurve", 0.6, 2.5, 0.1, func(v: float) -> String: return "%.1f" % v, changed)
	_range(col, I18n.t("Brake dead zone"), "", p, "brakeDeadzone", 0.0, 0.3, 0.01, _pct, changed)
	_range(col, I18n.t("Brake saturation"), "", p, "brakeSaturation", 0.5, 1.0, 0.01, _pct, changed)
	_range(col, I18n.t("Steering saturation"), I18n.t("Stick travel for full lock"), p, "steerSaturation", 0.6, 1.0, 0.01, _pct, changed)
	_range(col, I18n.t("On / off triggers ramp"), I18n.t("Triggers with no travel (Switch Pro): held, they reach full over this time"), p, "digitalRamp", 0.1, 2.0, 0.05, func(v: float) -> String: return "%.2f s" % v, changed)
	_head(col, I18n.t("Keyboard"))
	var k: Dictionary = S.keyboard
	_range(col, I18n.t("Throttle ramp"), I18n.t("Time from nothing to full throttle: longer, a tap gives part throttle"), k, "throttleRamp", 0.05, 1.5, 0.05, func(v: float) -> String: return "%.2f s" % v, changed)
	_range(col, I18n.t("Brake ramp"), I18n.t("Time from nothing to full brake"), k, "brakeRamp", 0.05, 1.5, 0.05, func(v: float) -> String: return "%.2f s" % v, changed)
	_range(col, I18n.t("Steering speed"), "", k, "steerSpeed", 0.5, 1.6, 0.05, _pct, changed)
	_buttons(col, [_button(I18n.t("Reset the controller settings"), func() -> void:
		var layouts: Dictionary = S.pad.layouts
		S.pad = Settings.default_settings().pad
		S.pad.layouts = layouts
		changed.call())])

## Downloaded circuits (Packs): each circuit that comes as a download, whether it is installed, its size and version,
## and Download / Update / Remove; the row follows a download's progress.
static func _packs(col: Control) -> void:
	_head(col, I18n.t("Downloaded circuits"))
	if Packs.manifest.is_empty():
		Packs.refresh()
	for id: String in Packs.PROBES:
		var status := _value("", 15, UIKit.SOFT)
		var btn := _button("")
		var rm := _button(I18n.t("Remove"))
		var line := UIW.hbox(10)
		line.add_child(status)
		line.add_child(btn)
		line.add_child(rm)
		var p: Dictionary = (Packs.manifest.get("packs", {}) as Dictionary).get(id, {})
		var name := str(p.get("name", "Spa-Francorchamps" if id == "spa" else id))
		col.add_child(_row(name, line, I18n.t("A circuit too big for the app comes as a separate download; installed, it works offline.")))
		var show := func() -> void:
			if not is_instance_valid(status):
				return
			var j: Dictionary = Packs.jobs.get(id, {})
			var installed: bool = Packs.state.has(id)
			var mb := Packs.size_mb(id)
			rm.visible = installed
			btn.visible = true
			btn.disabled = false
			if not j.is_empty() and j.phase != "failed":
				var pct := int(100.0 * float(j.done) / maxf(1.0, float(j.total)))
				status.text = I18n.t("Checking {p} %", {"p": pct}) if j.phase == "checking" else I18n.t("Downloading {p} %", {"p": pct})
				_words(btn, I18n.t("Cancel"))
			elif installed:
				status.text = I18n.t("Installed · {n} MB · version {v}", {"n": "%.0f" % (float(Packs.state[id].size) / 1e6), "v": str(Packs.state[id].version)})
				_words(btn, I18n.t("Update ({n} MB)", {"n": "%.0f" % mb}))
				btn.visible = Packs.update_available(id)
			elif Packs.present(id):
				status.text = I18n.t("Included in this version of the app")
				btn.visible = false
			else:
				status.text = ErrorText.plain(I18n.t(str(j.error))) if not j.is_empty() else (I18n.t("Not installed") if mb > 0.0 else I18n.t("Not installed: no connection"))
				_words(btn, I18n.t("Download ({n} MB)", {"n": "%.0f" % mb}))
				btn.disabled = mb <= 0.0
		btn.pressed.connect(func() -> void:
			if Packs.jobs.has(id) and Packs.jobs[id].phase != "failed":
				Packs.cancel(id)
			else:
				Packs.download(id))
		rm.pressed.connect(func() -> void: Packs.remove(id))
		var on_change := func(cid: String) -> void:
			if cid == id:
				show.call()
		Packs.changed.connect(on_change)
		status.tree_exiting.connect(func() -> void: if Packs.changed.is_connected(on_change): Packs.changed.disconnect(on_change))
		show.call()

