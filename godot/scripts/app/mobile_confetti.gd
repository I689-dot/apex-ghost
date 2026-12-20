class_name MobileConfetti
extends Control
## Paper strips falling over a win or a finished cup (the phone's menus): one node that draws them all and goes when
## they are down.

const N := 60
const LIFE_S := 4.2

var _bits: Array = []
var _t := 0.0

func _init(colours: Array) -> void:
	UIKit.full(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in N:
		# [start x (share), delay (s), fall (s), drift (share), turns, colour]
		_bits.append([randf_range(0.2, 0.85), randf() * 0.8, randf_range(1.9, 3.3), randf_range(-0.12, 0.12), randf_range(1.0, 4.0), colours[i % colours.size()]])

func _process(dt: float) -> void:
	_t += dt
	MobileKit.wake(200)
	queue_redraw()
	if _t > LIFE_S:
		queue_free()

func _draw() -> void:
	var bit := MobileKit.v(0.9, 1.5)
	for b: Array in _bits:
		var p: float = (_t - b[1]) / b[2]
		if p <= 0.0 or p >= 1.0:
			continue
		var at := Vector2((b[0] + b[3] * p) * size.x, lerpf(-bit.y * 2.0, size.y + bit.y * 2.0, p * (0.6 + 0.4 * p)))
		# a strip turning in the air: it narrows as it shows its edge
		draw_set_transform(at, b[4] * TAU * p, Vector2(1.0, 0.25 + 0.75 * absf(cos(p * 17.0 + b[4]))))
		draw_rect(Rect2(-bit * 0.5, bit), b[5])
