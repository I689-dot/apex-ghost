class_name CinematicCars
extends RefCounted
## The other cars as the pre-race cinematic films them: on their full model (lod0), painted as in the race, as your own
## car and the menus' studio draw theirs (CarStudio.FULL). In a race the others' cars are built from lod1 and lod2 (a
## phone draws lod1 only within 12 m of the camera, lod2 beyond; a phone's car casts its shadow from a merged lod2):
## in the grid pass some cars came out on their full model (those whose lod1 is lod0), some on a simplified lod1 (the
## BMW M4's 400k triangles for its 2.56 M), the far ones on lod2's 80k (the user, 2026-12-22: "some of the cars look
## better than others, with more triangles than others and others are weird and not ok").
## Each other car gets a stand-in on lod0, drawn in its place within CLOSE_M of the cinematic's camera; when the
## cinematic ends the stand-ins and the models only they used are let go, and the race goes on with lod1 / lod2.
## A computer builds every stand-in while the race loads. A phone holds a few at a time, following the grid pass from
## the back of the grid (where the opening shots are): all of them at once took 523 MB more graphics memory on a 10-car
## grid (off-screen, the phone's renderer), on a phone that has run short of memory before. The first ones are read
## while the race loads, the next in a thread while the cinematic runs, a car's model let go once the camera passed it.

## Within this distance of the camera (m) a car is drawn by its stand-in: the grid pass films the car in focus from
## 7-9 m and the car behind it at ~16 m; farther ones keep their race levels.
const CLOSE_M := 20.0
## A phone: the stand-ins made ready ahead of the car being filmed, and those kept behind it (in the frame behind it).
const PHONE_AHEAD := 2
const KEEP_BEHIND := 1
## The stand-ins' wheels at rest (set_pose's suspension: the cars stand on the grid).
const _REST := [0.0, 0.0, 0.0, 0.0]

class Stand:
	extends RefCounted
	var remote: SessionBase.Remote
	## Its place in the cinematic's order (0: the back of the grid, filmed first).
	var rank := 0
	var file := ""
	var visual: CarVisual = null
	## Its lod0 scene when this stand-in read it in a thread (kept: a resource nothing refers to is freed at once).
	var held: PackedScene = null
	var requested := false
	## Passed by the camera and let go (or its model missing): not built again.
	var gone := false

var _stands: Array[Stand] = []
var _parent: Node3D
var _livery_of: Callable
var _keep_id := ""
## How many stand-ins ahead of the car being filmed are made ready (every one on a computer).
var _ahead := 0

## A stand-in for each of these cars (SessionBase.Remote), painted by livery_of(id) -> Dictionary, under parent, ranked
## by order (the cinematic's: [{slot}], the back of the grid first). keep_id: a car whose lod0 stays loaded after the
## cinematic (your own). Await it: the first models are read in threads, frames going on (behind the loading screen).
func build(parent: Node3D, remotes: Array, order: Array, livery_of: Callable, keep_id: String) -> void:
	_parent = parent
	_livery_of = livery_of
	_keep_id = keep_id
	_ahead = PHONE_AHEAD if RenderingServer.get_current_rendering_method() == "gl_compatibility" else order.size()
	for rank in order.size():
		for r: SessionBase.Remote in remotes:
			if r.slot != int((order[rank] as Dictionary).slot):
				continue
			var files := Assets.car_files(r.entry, 1, false, 0)
			if files.is_empty():
				continue
			var st := Stand.new()
			st.remote = r
			st.rank = rank
			st.file = str(files[0])
			_stands.append(st)
	var first: Array = []
	for st: Stand in _stands:
		if _wanted(st, 0) and not first.has(st.file):
			first.append(st.file)
	var held := await Assets.fetch(first)
	for st: Stand in _stands:
		if _wanted(st, 0):
			_build(st)
	held.clear()

func count() -> int:
	return _stands.size()

## The stand-in of a car (tests), or null.
func stand_in(remote: SessionBase.Remote) -> CarVisual:
	for st: Stand in _stands:
		if st.remote == remote:
			return st.visual
	return null

## Each frame of the cinematic, after the cars were placed. focus: the car being filmed (Cinematic.focus). A car within
## CLOSE_M of the camera drawn by its stand-in, where the car is, with its wheels and lamps; the car itself hidden
## meanwhile. A phone: the next stand-ins read in a thread and built (one a frame), the passed ones let go.
func update(cam: Vector3, focus: int, headlights_on: bool, night: float) -> void:
	var reach := CLOSE_M * CLOSE_M
	var built := false
	for st: Stand in _stands:
		if st.visual == null:
			if st.gone or not _wanted(st, focus):
				continue
			if not st.requested:
				st.requested = true
				if not ResourceLoader.has_cached(Assets.path(st.file)):
					Assets.request(st.file)
			if built or not Assets.scene_ready(st.file):
				continue
			if not ResourceLoader.has_cached(Assets.path(st.file)):
				st.held = Assets.scene_result(st.file)
			_build(st)
			built = true
			if st.visual == null:
				continue
		elif st.rank < focus - KEEP_BEHIND:
			_let_go(st)
			continue
		var rv := st.remote.visual
		var close := not st.remote.departed and rv.global_position.distance_squared_to(cam) < reach
		if close:
			st.visual.global_transform = rv.global_transform
			st.visual.set_pose(rv.pose_steer, rv.pose_rot_f, rv.pose_rot_r, _REST)
			st.visual.set_lights(rv.brake_on, headlights_on, night)
		if close != st.visual.visible:
			st.visual.visible = close
			rv.visible = not close

## The cinematic is over: the stand-ins go, the cars are drawn as in the race, and the lod0 models only the stand-ins
## used are freed (nothing else holds them).
func dispose() -> void:
	for st: Stand in _stands:
		if st.visual != null:
			_let_go(st)
		# a model read in a thread and never built: collected (a load still running is left to finish)
		elif st.requested and ResourceLoader.load_threaded_get_status(Assets.path(st.file)) == ResourceLoader.THREAD_LOAD_LOADED:
			Assets.scene_result(st.file)
	_stands.clear()

func _wanted(st: Stand, focus: int) -> bool:
	return st.rank >= focus - KEEP_BEHIND and st.rank <= focus + _ahead

func _build(st: Stand) -> void:
	var model := Assets.load_car_model(st.remote.entry, 1, false, 0)
	if model.lods.is_empty() or model.lods[0] == null:
		st.gone = true
		return
	st.visual = CarVisual.new(st.remote.entry, model, false)
	st.visual.visible = false
	_parent.add_child(st.visual)
	CarPaint.apply(st.visual, _livery_of.call(st.remote.id))

## A stand-in goes: the car drawn again, and its model forgotten unless another stand-in or your own car uses it.
func _let_go(st: Stand) -> void:
	if st.visual.visible and not st.remote.departed:
		st.remote.visual.visible = true
	st.visual.queue_free()
	st.visual = null
	st.held = null
	st.gone = true
	var id := str(st.remote.entry.id)
	if id == _keep_id:
		return
	for other: Stand in _stands:
		if other != st and other.visual != null and str(other.remote.entry.id) == id:
			return
	Assets.forget_car_model(st.remote.entry, 1, false, 0)
