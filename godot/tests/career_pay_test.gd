extends Node
## What a session pays in the career (CareerData.add_session; the audit, A-SESS-8 and A-TEST-6: no test before): a
## win against a field pays the win and the prize money; a race alone pays neither (it farmed credits); a race with an
## incident pays no clean race bonus. Writes user://career.json: run through gd.sh (a user folder of its own).
##   tools/godot/gd.sh tests/career_pay_test.gd

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

static func _labels(lines: Array) -> Array:
	return lines.map(func(l: Array) -> String: return str(l[0]))

static func _race(position: int, field: int, incidents: int) -> Dictionary:
	return {"kind": "race", "km": 10.0, "laps": 3, "cleanLaps": 2, "corners": 40, "incidents": incidents, "personalBests": 0,
		"difficulty": 1.0, "position": position, "field": field, "start": position, "map": "spa"}

func _ready() -> void:
	if OS.get_environment("XDG_DATA_HOME") == "" and OS.get_name() == "Linux":
		print("FAIL run through tools/godot/gd.sh (it writes the career)")
		get_tree().quit(1)
		return
	var won := CareerData.add_session(_race(1, 8, 0))
	_ok(_labels(won.lines).has("Win"), "a win against 7 others pays the win (%s)" % str(_labels(won.lines)))
	_ok(_labels(won.coinLines).has("Prize money"), "and the prize money")
	_ok(_labels(won.coinLines).has("Clean race bonus"), "and, with no incident, the clean race bonus")
	var alone := CareerData.add_session(_race(1, 1, 0))
	_ok(not _labels(alone.lines).has("Win"), "a race alone pays no win (%s)" % str(_labels(alone.lines)))
	_ok(not _labels(alone.coinLines).has("Prize money"), "nor prize money (%s)" % str(_labels(alone.coinLines)))
	var cut := CareerData.add_session(_race(2, 8, 1))
	_ok(_labels(cut.lines).has("Podium") and not _labels(cut.coinLines).has("Clean race bonus"), "P2 with an incident: a podium, no clean race bonus")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
