extends Node
## Incidents from hits (headless, inside the runner): the impacts of one touch are one incident, at the worst of them; a
## later touch is another. tools/godot/gd.sh tests/incident_test.gd

var failures := 0

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	failures += 0 if cond else 1

## hits: [[ms, points], ...] -> the incidents a session counts for them.
func _count(hits: Array) -> int:
	var chain := SessionBase.HitChain.new()
	var n := 0
	for h: Array in hits:
		n += chain.add(h[1], h[0])
	return n

func _ready() -> void:
	var touch: Array = []
	for i in 16:
		touch.append([1000.0 + i * 8.0, 2])
	check(_count(touch) == 2, "sixteen impacts of one touch of a wall: 2 points (%d)" % _count(touch))
	check(_count([[0.0, 2], [400.0, 4], [900.0, 2]]) == 4, "a wall, then a car in the same crash: 4, the higher")
	check(_count([[0.0, 2], [8000.0, 2]]) == 4, "two walls eight seconds apart: 2 and 2")
	check(_count([[0.0, 4], [2500.0, 4], [5000.0, 4]]) == 4, "a crash that goes on: still one")
	get_tree().quit(1 if failures > 0 else 0)
