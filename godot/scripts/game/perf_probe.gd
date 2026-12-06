class_name PerfProbe
extends Node
## Dev: where a phone's race frame goes (docs/prompts/phone-performance.md). Started by RaceSession only when the hidden
## setting "perfProbe" is true (set in settings.json over adb: a phone has no environment variables). A few seconds
## after the race loads, it hides one part of the scene at a time (the other cars, the crowd, the forest, the grass,
## the circuit, the sun's shadows), each for two seconds, and logs the draw calls, the renderer's CPU time and the frame
## time without it against the whole scene ("[perfprobe]" lines in logcat). Same race, same heat, same camera.

const SETTLE_S := 4.0
const HOLD_S := 2.0

var _s: RaceSession

func _init(session: RaceSession) -> void:
	_s = session
	name = "perf_probe"

func _ready() -> void:
	# the profiler's every section in the log too ("PROF" lines every 3 s, ms a frame)
	Prof.active = true
	Prof.on = true
	Prof.full = true
	_run.call_deferred()

func _run() -> void:
	await get_tree().create_timer(SETTLE_S).timeout
	await _measure("whole scene")
	var parts: Array = [
		["other cars", _cars()],
		["crowd", [_s.find_child("crowd", false, false)] if _s.find_child("crowd", false, false) != null else []],
		["forest", [_s.forest] if _s.forest != null else []],
		["grass", ([_s.shells] if _s.shells != null else []) + ([_s.blades] if _s.blades != null else [])],
		["circuit", [_s.track] if _s.track != null else []],
	]
	for p: Array in parts:
		var nodes: Array = p[1]
		for n: Variant in nodes:
			if is_instance_valid(n):
				(n as Node3D).visible = false
		await _measure("without " + str(p[0]))
		for n: Variant in nodes:
			if is_instance_valid(n):
				(n as Node3D).visible = true
	var sun := _s.env.sun
	sun.shadow_enabled = false
	await _measure("without the sun's shadows")
	sun.shadow_enabled = true
	await _measure("whole scene again")

func _cars() -> Array:
	var out: Array = []
	for r: Variant in _s.remotes.values():
		if r != null and r.visual != null:
			out.append(r.visual)
	return out

## Two seconds' average: frame time, the renderer's CPU time, and the most draw calls in a frame.
func _measure(label: String) -> void:
	await get_tree().create_timer(0.3).timeout
	var vp := get_viewport().get_viewport_rid()
	var t0 := Time.get_ticks_usec()
	var n := 0
	var rcpu := 0.0
	var draws := 0.0
	var objects := 0.0
	while Time.get_ticks_usec() - t0 < int(HOLD_S * 1e6):
		await get_tree().process_frame
		n += 1
		rcpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		draws = maxf(draws, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		objects = maxf(objects, Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	print("[perfprobe] %-28s frame %5.1f ms  render cpu %5.1f ms  draws %5d  objects %5d" % [label, (Time.get_ticks_usec() - t0) / 1000.0 / maxf(1, n), rcpu / maxf(1, n), int(draws), int(objects)])
