class_name ChatPanel
extends VBoxContainer
## Text chat in the race (iRacing: T to type, /rc for the admins): the last lines fade after a while, and an input line
## opens on the chat key (or the CHAT touch button). While it is open the car gets no input (RaceSession.chat_open).
## On a touch screen the line has SEND and a close button, and it closes when the phone's keyboard is put away or on the
## back button (the user, 2026-11-24: "when clicking the chat it bugs or freezes the game and doesn't allow you to click
## other things or even drive again": with no Escape key the line could not be closed, and the car stayed without input).

signal submitted(text: String)
signal closed

const SHOW_LINES := 6
const FADE_AFTER_MS := 12000.0
const MAX_KEPT := 40

var _lines: Array = [] # [Label, shown_at_ms]
var _input := LineEdit.new()
## The input line's row (the line, and on a touch screen SEND and close).
var _row := HBoxContainer.new()
var is_open := false
## The phone's keyboard was up since the line opened (its going away closes the line).
var _kb_seen := false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 2)
	_input.max_length = Validation.CHAT_MAX_LEN
	_input.placeholder_text = I18n.t("Chat (/rc: message to the host)")
	_input.custom_minimum_size = Vector2(360, 0)
	_row.visible = false
	_row.add_theme_constant_override("separation", 6)
	_input.text_submitted.connect(_on_submit)
	_input.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled())
	_row.add_child(_input)
	if UIKit.touch():
		_input.custom_minimum_size = Vector2(300, 44)
		_row.add_child(UIKit.button(I18n.t("Send"), func() -> void: _on_submit(_input.text), true))
		_row.add_child(UIKit.button("×", func() -> void: close()))
	add_child(_row)

## One line of chat: nick in the car's colour, then the text; rc lines (to the host) are marked.
func add_line(nick: String, text: String, rc: bool, colour: Color = Color.WHITE) -> void:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.custom_minimum_size = Vector2(420, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("normal_font_size", 16)
	l.add_theme_font_size_override("bold_font_size", 16)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.text = "%s[b][color=#%s]%s[/color][/b]  %s" % ["[color=#ffd60a][RC][/color] " if rc else "", colour.to_html(false), _esc(nick), _esc(text)]
	add_child(l)
	move_child(l, get_child_count() - 2 if _row.get_parent() == self else -1)
	_lines.append([l, Time.get_ticks_msec()])
	while _lines.size() > MAX_KEPT:
		var old: Array = _lines.pop_front()
		old[0].queue_free()

## Text that can't open a tag of the label.
static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")

func open() -> void:
	is_open = true
	_kb_seen = false
	_row.visible = true
	_input.text = ""
	_input.grab_focus()
	if UIKit.touch():
		DisplayServer.virtual_keyboard_show("", Rect2(), DisplayServer.KEYBOARD_TYPE_DEFAULT, Validation.CHAT_MAX_LEN)

func close() -> void:
	if not is_open:
		return
	is_open = false
	_input.release_focus()
	_row.visible = false
	if UIKit.touch():
		DisplayServer.virtual_keyboard_hide()
	closed.emit()

func _on_submit(text: String) -> void:
	var t := text.strip_edges()
	if not t.is_empty():
		submitted.emit(t)
	close()

func _process(_dt: float) -> void:
	# the phone's keyboard put away (its own back key, which the game never sees): the line closes
	if is_open and UIKit.touch():
		var kb_up := DisplayServer.virtual_keyboard_get_height() > 0
		if kb_up:
			_kb_seen = true
		elif _kb_seen:
			close()
	var now := Time.get_ticks_msec()
	var shown := 0
	for i in range(_lines.size() - 1, -1, -1):
		var l: RichTextLabel = _lines[i][0]
		var fresh: bool = now - float(_lines[i][1]) < FADE_AFTER_MS
		l.visible = (fresh or is_open) and shown < (SHOW_LINES if not is_open else MAX_KEPT / 4)
		if l.visible:
			shown += 1
