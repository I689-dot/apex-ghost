extends SceneTree
## How smoothly another driver's car is drawn online (RemoteCarBuffer), headless (port of tools/sim/netsmooth.ts): a GT3's
## path (250 km/h, hard braking, a 60 m corner, back on the power) sent 20 times a second with latency, jitter, bursts, a
## 300 ms stall in the corner and a 0.7 s hitch at 250 km/h, drawn in the present at 60 fps. The drawn car's error, and
## its jumps: how far it moves in one frame beyond what its speed explains (a big one is a teleport).

const LAT := 60.0
const JIT := 25.0
const T := 14.0

## x, z, vx, vz, yaw rate, heading, every millisecond.
var path: Array = []
var _seed := 7

func _rnd() -> float:
	_seed = (_seed * 16807) % 2147483647
	return _seed / 2147483647.0

func _initialize() -> void:
	var x := 0.0
	var z := 0.0
	var h := 0.0
	var v := 69.0
	for ms in int(T * 1000.0) + 1:
		var s := ms / 1000.0
		if s < 4.0:
			v = 69.0
		elif s < 6.0:
			v = maxf(19.0, v - 0.025)
		elif s < 10.0:
			v = minf(30.0, v + 0.003)
		else:
			v = minf(60.0, v + 0.006)
		var wy := v / 60.0 if s >= 6.0 and s < 10.0 else 0.0
		path.append([x, z, sin(h) * v, cos(h) * v, wy, h])
		h += wy * 0.001
		x += sin(h) * v * 0.001
		z += cos(h) * v * 0.001
	var arrivals: Array = []
	var step_ms := 1000 / Const.STATE_HZ
	var seq := 0
	for ms in range(0, int(T * 1000.0) + 1, step_ms):
		var t := ms / 1000.0
		var p: Array = path[ms]
		var s := CarState.new()
		s.t = ms
		s.px = p[0]
		s.pz = p[1]
		s.vx = p[2] * (1.0 + (_rnd() - 0.5) * 0.02)
		s.vz = p[3] * (1.0 + (_rnd() - 0.5) * 0.02)
		s.wy = p[4] + (_rnd() - 0.5) * 0.25
		s.qy = sin(p[5] / 2.0)
		s.qw = cos(p[5] / 2.0)
		var at := ms + LAT + _rnd() * JIT + (step_ms if _rnd() < 0.15 else 0)
		if t > 8.0 and t < 8.3:
			at = 8300.0 + LAT
		if t > 2.0 and t < 2.7:
			at = 2700.0 + LAT
		arrivals.append([at, s, seq])
		seq += 1
	arrivals.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[2] < b[2]))
	var buf := RemoteCarBuffer.new()
	var ai := 0
	var last := Vector2.INF
	var worst := 0.0
	var total := 0.0
	var n := 0
	var jump := 0.0
	var jumps := 0
	for f in range(30, int(T * 60.0)):
		var now := f * 1000.0 / 60.0
		while ai < arrivals.size() and arrivals[ai][0] <= now:
			buf.push(arrivals[ai][1], arrivals[ai][2])
			ai += 1
		var s := buf.sample(now, 1.0 / 60.0, 0.0)
		if s == null:
			continue
		var p: Array = path[int(now)]
		var e := Vector2(s.px - p[0], s.pz - p[1]).length()
		worst = maxf(worst, e)
		total += e
		n += 1
		var here := Vector2(s.px, s.pz)
		if last != Vector2.INF:
			var extra := absf(here.distance_to(last) - Vector2(p[2], p[3]).length() / 60.0)
			jump = maxf(jump, extra)
			jumps += 1 if extra > 0.5 else 0
		last = here
	print("drawn %.2f m off on average, %.2f m at worst; biggest jump in a frame %.2f m, %d frames jump over half a metre" % [total / n, worst, jump, jumps])
	print("ok   no teleport" if jump < 1.0 else "FAIL the car teleports")
	quit(0 if jump < 1.0 else 1)
