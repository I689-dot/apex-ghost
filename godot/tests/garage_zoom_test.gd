extends Node
## The garage's zoom on a phone: two fingers apart bring the camera closer up to its limit, together back to the view and
## no farther; one finger does not zoom, another page does not, and a new view starts whole (headless).
var failures := 0
var stage: MobileStage

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += int(not ok)

func _touch(i: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = at
	e.pressed = down
	stage._gui_input(e)

func _drag(i: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = at
	stage._gui_input(e)

## Two fingers `from` px apart moved to `to` px apart.
func _pinch(from: float, to: float) -> void:
	var mid := Vector2(500, 300)
	_touch(0, mid - Vector2(from / 2.0, 0), true)
	_touch(1, mid + Vector2(from / 2.0, 0), true)
	for k in 10:
		var d := lerpf(from, to, (k + 1) / 10.0) / 2.0
		_drag(0, mid - Vector2(d, 0))
		_drag(1, mid + Vector2(d, 0))
	_touch(0, mid, false)
	_touch(1, mid, false)

func _ready() -> void:
	stage = MobileStage.new(null)
	add_child(stage)
	stage._box.visible = true
	stage.look("garage")
	_pinch(200.0, 300.0)
	check(absf(stage._zoom - 200.0 / 300.0) < 0.001, "fingers half as far again apart: the camera at 2/3 of its distance (%.3f)" % stage._zoom)
	_pinch(100.0, 900.0)
	check(is_equal_approx(stage._zoom, MobileStage.ZOOM_NEAR), "closest at its limit (%.2f)" % stage._zoom)
	_pinch(900.0, 100.0)
	check(is_equal_approx(stage._zoom, 1.0), "farthest at the view itself (%.2f)" % stage._zoom)
	_touch(0, Vector2(300, 300), true)
	_drag(0, Vector2(600, 300))
	_touch(0, Vector2(600, 300), false)
	check(is_equal_approx(stage._zoom, 1.0) and stage._fingers.is_empty(), "one finger does not zoom")
	_pinch(200.0, 300.0)
	stage.look("home")
	check(is_equal_approx(stage._zoom, 1.0), "another view starts whole")
	_pinch(200.0, 300.0)
	check(is_equal_approx(stage._zoom, 1.0), "the home does not zoom")
	print("failures: %d" % failures)
	get_tree().quit(failures)
