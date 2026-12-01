extends Node
## A cup's prizes (Progression.CUP_PRIZE): credits once every race has a trophy, blueprints once every race has three,
## each given once, and nothing extra in a race that completes nothing. In memory (Progression.dry).
##   tools/godot/gd.sh tests/cup_prize_test.gd

var _fails := 0

func _ok(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c:
		_fails += 1

func _ready() -> void:
	Progression.dry = true
	Progression.reset_cache()
	var p := Progression.data()
	var done_cr := int(Progression.CUP_PRIZE.rookie_cup[0])
	p.cups["rookie_cup"] = [1, 0, 0]
	Progression.set_event("rookie_cup", 1)
	var r1 := Progression.score_event(5, 8)
	_ok(not r1.has("cupDone") and not r1.has("cupFull"), "a race that completes nothing: no cup prize (%s)" % str(r1))
	# (dry: the credits are counted in dryCredits, not the balance)
	var before := int(p.get("dryCredits", 0))
	Progression.set_event("rookie_cup", 2)
	var r2 := Progression.score_event(6, 8)
	_ok(int(r2.get("cupDone", 0)) == done_cr and int(p.get("dryCredits", 0)) == before + int(r2.credits) + done_cr, "the last race with a trophy: the completion credits (%s)" % str(r2))
	_ok(Progression.cup_prize_given("rookie_cup", "done") and not Progression.cup_prize_given("rookie_cup", "full"), "the completion prize recorded, the all-stars one not")
	Progression.set_event("rookie_cup", 2)
	var r3 := Progression.score_event(4, 8)
	_ok(not r3.has("cupDone"), "the completion prize is given once")
	p.cups["rookie_cup"] = [3, 3, 1]
	Progression.set_event("rookie_cup", 2)
	var r4 := Progression.score_event(1, 8)
	_ok(r4.has("cupFull") and not r4.has("cupDone") and Progression.cup_prize_given("rookie_cup", "full"), "three stars in every race: the blueprints (%s)" % str(r4))
	_ok(Progression.cup_max_credits("rookie_cup") == 1500 * 3 * 3, "the Rookie Cup's stars can pay 13,500 credits")
	print("%d failures" % _fails)
	get_tree().quit()
