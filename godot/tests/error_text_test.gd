extends Node
## ErrorText (the user, 2026-11-24: "the error messages are trash"): the room's, the server's and the app's technical
## messages come out in plain words with what to do; anything unknown stays as it was.
##   tools/godot/gd.sh tests/error_text_test.gd

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_ok(ErrorText.plain("Server error (503).").begins_with("Our server had a problem"), "a server status code")
	_ok(ErrorText.plain("Room is full (12 players).").contains("12 drivers"), "a full room keeps its number")
	_ok(ErrorText.plain("Room not found. Check the code.").begins_with("No room has that code"), "an unknown room code")
	_ok(ErrorText.plain("Game version mismatch. Reload the page.").contains("Update the app"), "an old version: no web page talk")
	_ok(ErrorText.plain("Malformed message.").contains("Leave and join again"), "an internal protocol error")
	_ok(ErrorText.plain("Cannot reach the game server. Check your connection.").contains("race the AI offline"), "no connection")
	_ok(ErrorText.plain("That nickname is taken.") == "That nickname is taken.", "an unknown message is kept")
	_ok(ErrorText.plain("") == "", "nothing stays nothing")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
