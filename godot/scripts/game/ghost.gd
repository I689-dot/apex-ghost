class_name BestLapGhost
extends RefCounted
## Your best valid lap as a ghost (port of game/ghost.ts): the current lap is recorded at the state sample rate; when
## it becomes the new personal best it replaces the ghost, which is then replayed by lap time on the following laps.
##
## Smooth at any frame rate (the user, 2026-12-22: "the best-lap ghost isn't smooth on the phone, it goes by
## teleporting"). The samples are stamped with the clock of the frame whose physics steps made them: up to a frame
## late, and on a phone at 30 fps (60 Hz physics, a sample every 3 steps) two samples of one frame share a stamp, so the
## ghost stood still and then jumped 2-3 m. The steps are evenly spaced in simulated time, so a kept lap's stamps are
## put back on that spacing (regularise); the pose between samples is a cubic in time (position and rotation), and the
## first sample is extrapolated back to the line so the ghost does not blink out as a lap starts.

const STRIDE := 8 # lapMs, x, y, z, qx, qy, qz, qw
## Simulated time between two samples (ms): the session samples every STEPS_PER_SAMPLE physics steps, 1 / STATE_HZ.
const SAMPLE_MS := 1000.0 / Const.STATE_HZ
## How far before its first sample a lap is drawn, from the first two samples' speed (ms: the first sample is up to
## one sample after the line).
const LEAD_MS := 2.0 * SAMPLE_MS

var _cur := PackedFloat32Array()
var _n := 0
var _best := PackedFloat32Array()
var _best_n := 0
var _hint := 0
## The pose at(lap_ms) found (value types: nothing is allocated per frame).
var pose_pos := Vector3.ZERO
var pose_rot := Quaternion.IDENTITY

func record(lap_ms: float, p: Vector3, q: Quaternion) -> void:
	if (_n + 1) * STRIDE > _cur.size():
		_cur.resize(maxi(STRIDE * 4096, _cur.size() * 2))
	var o := _n * STRIDE
	_cur[o] = lap_ms
	_cur[o + 1] = p.x
	_cur[o + 2] = p.y
	_cur[o + 3] = p.z
	_cur[o + 4] = q.x
	_cur[o + 5] = q.y
	_cur[o + 6] = q.z
	_cur[o + 7] = q.w
	_n += 1

## A lap ended: keep it when it was the new best, then start recording the next one.
func lap_ended(new_best: bool) -> void:
	if new_best and _n > 10:
		_best = _cur.slice(0, _n * STRIDE)
		_best_n = _n
		_hint = 0
		regularise(_best, _best_n)
	_n = 0

## Discard the lap in progress (pit stop, reset).
func abort_lap() -> void:
	_n = 0

## Puts n samples' stamps back on the simulated clock. Sample k was made SAMPLE_MS * k after the first; its stamp is
## that plus the frame's lateness (0 .. a frame, different for each) plus what the simulation has lost to the clock so
## far (frames longer than the engine's step limit: a few ms a lap). The new stamps are evenly spaced from the lap's
## start to its end, each end taken where it was least late (the smallest stamp - SAMPLE_MS * k of the first and of the
## last ENDS samples): the lost time is spread over the lap, which keeps its length.
const ENDS := 40

static func regularise(b: PackedFloat32Array, n: int) -> void:
	var w := clampi(n >> 2, 1, ENDS)
	var first := INF
	var last := INF
	for k in w:
		first = minf(first, b[k * STRIDE] - SAMPLE_MS * k)
		last = minf(last, b[(n - 1 - k) * STRIDE] - SAMPLE_MS * (n - 1 - k))
	for k in n:
		b[k * STRIDE] = first + (last - first) * k / maxf(1.0, n - 1.0) + SAMPLE_MS * k

## The best lap's pose at lap_ms into pose_pos / pose_rot: false outside the recorded lap (before LEAD_MS ahead of its first
## sample, or after its last).
func at(lap_ms: float) -> bool:
	var b := _best
	var n := _best_n
	if n < 4 or lap_ms < b[0] - LEAD_MS or lap_ms > b[(n - 1) * STRIDE]:
		return false
	if lap_ms < b[0]:
		# before the first sample: along the first two samples' line
		var f0 := (lap_ms - b[0]) / maxf(1.0, b[STRIDE] - b[0])
		pose_pos = _p(b, 0).lerp(_p(b, 1), f0)
		pose_rot = _q(b, 0)
		return true
	# the sample at or before lap_ms: the last frame's or one a few after it (the lap time only moves on), else a search
	var lo := clampi(_hint, 0, n - 2)
	var walk := 0
	while lo < n - 2 and b[(lo + 1) * STRIDE] <= lap_ms and walk < 4:
		lo += 1
		walk += 1
	if b[lo * STRIDE] > lap_ms or (lo < n - 2 and b[(lo + 1) * STRIDE] <= lap_ms):
		lo = 0
		var hi := n - 1
		while hi - lo > 1:
			var m := (lo + hi) >> 1
			if b[m * STRIDE] <= lap_ms:
				lo = m
			else:
				hi = m
	_hint = lo
	var c := lo + 1
	var ta := b[lo * STRIDE]
	var tc := b[c * STRIDE]
	var span := maxf(1.0, tc - ta)
	var f := (lap_ms - ta) / span
	var pa := _p(b, lo)
	var pc := _p(b, c)
	var qa := _q(b, lo)
	var qc := _q(b, c)
	# the neighbours (times relative to the segment's start); at the lap's ends, the segment carried on straight
	var pre := _p(b, lo - 1) if lo > 0 else pa * 2.0 - pc
	var q_pre := _q(b, lo - 1) if lo > 0 else qa
	var t_pre := b[(lo - 1) * STRIDE] - ta if lo > 0 else -span
	var post := _p(b, c + 1) if c + 1 < n else pc * 2.0 - pa
	var q_post := _q(b, c + 1) if c + 1 < n else qc
	var t_post := b[(c + 1) * STRIDE] - ta if c + 1 < n else span * 2.0
	pose_pos = pa.cubic_interpolate_in_time(pc, pre, post, f, span, t_pre, t_post)
	pose_rot = qa.spherical_cubic_interpolate_in_time(qc, q_pre, q_post, f, span, t_pre, t_post)
	return true

static func _p(b: PackedFloat32Array, k: int) -> Vector3:
	var o := k * STRIDE
	return Vector3(b[o + 1], b[o + 2], b[o + 3])

static func _q(b: PackedFloat32Array, k: int) -> Quaternion:
	var o := k * STRIDE
	return Quaternion(b[o + 4], b[o + 5], b[o + 6], b[o + 7])

## Slipstream: how much of a car's wake reaches a follower at pos moving along vel (0 .. 1), from n cars' places and
## velocities (the follower is the one at index me). Strongest a few metres behind, gone ~45 m back or ~2-3 m to the
## side; the leader must be going the same way.
static func wake_strength(pos: Vector3, vel: Vector3, cars: PackedVector3Array, vels: PackedVector3Array, n: int, me: int) -> float:
	var speed := vel.length()
	if speed < 15.0:
		return 0.0
	var dir := vel / speed
	var best := 0.0
	for i in n:
		if i == me:
			continue
		var rel := cars[i] - pos
		var along := rel.dot(dir)
		if along < 3.0 or along > 45.0:
			continue
		if vels[i].dot(dir) < speed * 0.6:
			continue
		var lateral := (rel - dir * along).length()
		var width := 2.2 + along * 0.025
		if lateral > width:
			continue
		var s := (1.0 - (along - 3.0) / 42.0) * (1.0 - lateral / width)
		if s > best:
			best = s
	return best
