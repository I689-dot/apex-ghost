class_name GroundQuery
extends RefCounted
## Wheel rays against the track (port of Track.groundQuery in game/track.ts). Surface of a hit comes from the
## "surface" meta of the collider's body ("asphalt", "curb", "grass", "gravel", "sand", "wall").

## Half the widest hole in the road a wheel rolls over (m).
const SPAN_M := 0.35

var _world: World3D
var _query := PhysicsRayQueryParameters3D.new()
var _space: PhysicsDirectSpaceState3D = null
## The game's smoothed pit lane and rough stretches (RoadPatches), or null.
var patches: RoadPatches = null
## The surface of each collider hit so far (by its id): the circuit's bodies keep theirs for the session.
var _surfaces := {}

func _init(world: World3D, road_patches: RoadPatches = null) -> void:
	_world = world
	patches = road_patches
	_query.collision_mask = VehicleConsts.RAY_MASK
	_query.hit_from_inside = false
	_query.collide_with_areas = false

## Cast a ray; returns {} when nothing is hit within max_dist, else {dist, pos, normal, surface}.
func cast(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	# the world's space state, fetched once (the same object each time; fetching it was 1.5 us a ray)
	if _space == null:
		_space = _world.direct_space_state
	var space := _space
	_query.from = origin
	_query.to = origin + dir * max_dist
	var hit := space.intersect_ray(_query)
	if hit.is_empty():
		return {}
	var surface := "asphalt"
	var col: Object = hit.collider
	if col != null and col.has_meta("surface"):
		surface = col.get_meta("surface")
	var normal: Vector3 = hit.normal
	if normal.dot(dir) > 0.0:
		normal = -normal
	var out := {"dist": origin.distance_to(hit.position), "pos": hit.position, "normal": normal, "surface": surface}
	if patches != null and surface != "wall":
		patches.apply(origin, dir, max_dist, out)
	return out

## A wheel's ray, its hit left in the wheel (hit, hit_dist, hit_pos, hit_n, hit_surface): cast() without its second
## dictionary and with the surface remembered by collider (6.1 -> ~4 us a ray: four a car, every step).
## A hole narrower than 2 x SPAN_M under the wheel (across the car: side, its left) is no hole to a tyre 30 cm wide: the
## road beside it holds it. (Some circuits' painted edge lines have no collision: at Interlagos nearly the whole lap's.
## A wheel dropped into the gap and the car tripped over: tests/ground_gaps.gd.)
func cast_wheel(w: Wheel, origin: Vector3, dir: Vector3, max_dist: float, side: Vector3) -> void:
	if _space == null:
		_space = _world.direct_space_state
	_query.from = origin
	_query.to = origin + dir * max_dist
	var h := _space.intersect_ray(_query)
	w.hit = not h.is_empty()
	if not w.hit:
		_span(w, origin, dir, max_dist, side * SPAN_M)
		return
	var pos: Vector3 = h.position
	var normal: Vector3 = h.normal
	if normal.dot(dir) > 0.0:
		normal = -normal
	var surface := _surface_of(h)
	w.hit_dist = origin.distance_to(pos)
	w.hit_pos = pos
	w.hit_n = normal
	w.hit_surface = surface
	if patches != null and surface != "wall" and patches.covers(pos):
		var out := {"dist": w.hit_dist, "pos": pos, "normal": normal, "surface": surface}
		patches.apply(origin, dir, max_dist, out)
		w.hit_dist = out.dist
		w.hit_pos = out.pos
		w.hit_n = out.normal

func _span(w: Wheel, origin: Vector3, dir: Vector3, max_dist: float, off: Vector3) -> void:
	var a := cast(origin + off, dir, max_dist)
	var b := cast(origin - off, dir, max_dist)
	if not a.is_empty() and a.surface == "wall":
		a = {}
	if not b.is_empty() and b.surface == "wall":
		b = {}
	if a.is_empty() and b.is_empty():
		return
	var one: Dictionary = b if a.is_empty() else a
	var two: Dictionary = a if b.is_empty() else b
	w.hit = true
	w.hit_dist = (one.dist + two.dist) * 0.5
	w.hit_pos = origin + dir * w.hit_dist
	w.hit_n = ((one.normal as Vector3) + (two.normal as Vector3)).normalized()
	w.hit_surface = one.surface

## Only how far the road is along a ray (INF: nothing there, or a wall): the tyre's shape over kerbs.
func road_dist(origin: Vector3, dir: Vector3, max_dist: float) -> float:
	_query.from = origin
	_query.to = origin + dir * max_dist
	var h := _space.intersect_ray(_query)
	if h.is_empty():
		return INF
	var surface := _surface_of(h)
	if surface == "wall":
		return INF
	var pos: Vector3 = h.position
	if patches != null and patches.covers(pos):
		var out := {"dist": origin.distance_to(pos), "pos": pos, "normal": h.normal, "surface": surface}
		patches.apply(origin, dir, max_dist, out)
		return out.dist
	return origin.distance_to(pos)

func _surface_of(h: Dictionary) -> String:
	var known: Variant = _surfaces.get(h.collider_id)
	if known != null:
		return known
	var surface := "asphalt"
	var col: Object = h.collider
	if col != null and col.has_meta("surface"):
		surface = col.get_meta("surface")
	_surfaces[h.collider_id] = surface
	return surface

## Ground height under (x, z) from y_top down at most max_d (null: no ground, or a wall): for RoadPatches.build.
func height_below(x: float, y_top: float, z: float, max_d: float) -> Variant:
	var space := _world.direct_space_state
	_query.from = Vector3(x, y_top, z)
	_query.to = Vector3(x, y_top - max_d, z)
	var hit := space.intersect_ray(_query)
	if hit.is_empty():
		return null
	var col: Object = hit.collider
	if col != null and col.has_meta("surface") and col.get_meta("surface") == "wall":
		return null
	return hit.position.y
