class_name LicenceText
extends VBoxContainer
## A long plain text in a ScrollContainer (the licences: Godot's components are over 100,000 characters), cut into
## blocks of a few lines. One Label of it all was laid out in one go and drawn whole every frame; in blocks the renderer
## skips those off the screen, and one is made per frame, so the page opens at once on a phone. Closing the page frees
## them.

const BLOCK_LINES := 24
## The part of the page one press of up or down moves.
const STEP := 0.4

var _lines: PackedStringArray
var _next := 0

func _init(text: String) -> void:
	_lines = text.strip_edges(false).split("\n")
	# (the space between two blocks is the one between two lines)
	add_theme_constant_override("separation", 3)

## The scroller moves with the keyboard's and the pad's up and down: there is nothing to focus in a text.
func scrolled_by(sc: ScrollContainer) -> void:
	sc.focus_mode = Control.FOCUS_ALL
	sc.gui_input.connect(func(e: InputEvent) -> void:
		var dir := int(e.is_action_pressed("ui_down", true)) - int(e.is_action_pressed("ui_up", true))
		if dir == 0:
			return
		var was := sc.scroll_vertical
		sc.scroll_vertical += int(dir * sc.size.y * STEP)
		# at an end the press goes on to the next control
		if sc.scroll_vertical != was:
			sc.accept_event())

func done() -> bool:
	return _next >= _lines.size()

func _process(_dt: float) -> void:
	var l := UIKit.label("\n".join(_lines.slice(_next, _next + BLOCK_LINES)), 14, UIKit.SOFT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# at its width from the start: laid out one word to a line first, a block took 16 ms instead of 6.5 (on the PC)
	l.size.x = size.x
	add_child(l)
	_next += BLOCK_LINES
	set_process(not done())
