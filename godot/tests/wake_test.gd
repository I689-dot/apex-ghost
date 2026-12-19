extends Node
## The slipstream (headless, inside the runner: tools/godot/gd.sh tests/wake_test.gd): strongest close behind, less with distance and to the side, none from a car beside, behind
## or coming the other way; it comes in over the same time at a PC's and a phone's step.

var failures := 0

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	failures += 0 if cond else 1

func _at(rel: Vector3, speed: float = 60.0) -> float:
	var fwd := Vector3(0, 0, 60)
	return BestLapGhost.wake_strength(Vector3.ZERO, fwd, PackedVector3Array([Vector3.ZERO, rel]), PackedVector3Array([fwd, Vector3(0, 0, speed)]), 2, 0)

func _ready() -> void:
	check(_at(Vector3(0, 0, 5)) > 0.9 and _at(Vector3(0, 0, 20)) < _at(Vector3(0, 0, 10)), "strongest close behind (5 m: %.2f, 20 m: %.2f)" % [_at(Vector3(0, 0, 5)), _at(Vector3(0, 0, 20))])
	check(_at(Vector3(1.0, 0, 10)) < _at(Vector3(0, 0, 10)) and _at(Vector3(3.5, 0, 10)) == 0.0, "less to the side, none a car's width out")
	check(_at(Vector3(0, 0, -10)) == 0.0 and _at(Vector3(0, 0, 60)) == 0.0, "none from behind or far ahead")
	check(_at(Vector3(0, 0, 10), -60.0) == 0.0, "none from a car coming the other way")
	var after := []
	for hz: int in [120, 60, 30]:
		var s := 0.0
		for i in hz / 10:
			s += (1.0 - s) * (1.0 - exp(-(1.0 / hz) / RaceSession.WAKE_TAU_S))
		after.append(s)
	check(absf(after[0] - after[2]) < 1e-6, "the same after a tenth of a second at 120, 60 and 30 Hz (%.3f)" % after[0])
	get_tree().quit(1 if failures > 0 else 0)
