class_name AndroidDisplay
extends RefCounted
## A phone's display rate during a race (docs/prompts/phone-performance.md). The Pixel 10a runs apps at 60 Hz unless
## they ask: there a race frame of 20-33 ms waits for the second refresh and the race shows at 30 fps (26 with the slow
## ones), the frame's time is CPU (physics and the renderer), not pixels. At 120 Hz the refreshes come every 8.3 ms, so
## a 25 ms frame is shown at 40 fps. Android takes an app's wish as a vote on its drawing surface
## (Surface.setFrameRate, Android 11+), reached here through Godot's Java bridge: the activity (AndroidRuntime), its
## view tree down to Godot's SurfaceView, on the UI thread. Every step guarded: anything missing leaves the display as
## it is and says so in the log once.

## What a race asks for, and what the rest asks (0: no wish of the app's own).
const RACE_HZ := 120.0
const MENU_HZ := 0.0

static var _asked := -1.0
static var _warned := false

## Forget what was asked: the next want() asks again. Android makes a new drawing surface when the app comes back from
## the background, and the vote belonged to the old one (the race stayed at 60 Hz after a resume: the audit, A-APP-7;
## not yet measured on the phone).
static func forget() -> void:
	_asked = -1.0

## Ask for this rate (once per change).
static func want(hz: float) -> void:
	if is_equal_approx(hz, _asked) or not OS.has_feature("android") or not Engine.has_singleton("AndroidRuntime"):
		return
	_asked = hz
	var rt: Object = Engine.get_singleton("AndroidRuntime")
	var activity: Variant = rt.call("getActivity")
	if activity == null:
		_warn("no activity")
		return
	var run: Variant = JavaClassWrapper.create_sam_callback("java.lang.Runnable", func() -> void: _vote(activity, hz))
	if run == null:
		_warn("no Runnable")
		return
	(activity as Object).call("runOnUiThread", run)

static func _vote(activity: Variant, hz: float) -> void:
	var win: Variant = (activity as Object).call("getWindow")
	if win == null:
		_warn("no window")
		return
	var view: Variant = _surface_view((win as Object).call("getDecorView"), 0)
	if view == null:
		_warn("no SurfaceView")
		return
	var holder: Variant = (view as Object).call("getHolder")
	var surface: Variant = (holder as Object).call("getSurface") if holder != null else null
	if surface == null or not (surface as Object).call("isValid"):
		_warn("no surface")
		return
	# FRAME_RATE_COMPATIBILITY_DEFAULT (0): the app's content runs at this rate
	(surface as Object).call("setFrameRate", hz, 0)
	print("[display] frame rate asked: %s Hz" % ("none" if hz <= 0.0 else str(hz)))

## The first SurfaceView under a view (Godot draws into one), a few levels deep.
static func _surface_view(v: Variant, depth: int) -> Variant:
	if v == null or depth > 8:
		return null
	var cls: Variant = (v as Object).call("getClass")
	var cname := str((cls as Object).call("getName")) if cls != null else ""
	if cname.contains("SurfaceView") or cname.contains("GodotGLRenderView") or cname.contains("GodotVulkanRenderView"):
		return v
	var jo := v as JavaObject
	if jo == null or not jo.has_java_method("getChildCount"):
		return null
	var n := int((v as Object).call("getChildCount"))
	for i in n:
		var found: Variant = _surface_view((v as Object).call("getChildAt", i), depth + 1)
		if found != null:
			return found
	return null

static func _warn(why: String) -> void:
	if not _warned:
		_warned = true
		print("[display] cannot ask for a frame rate: ", why)
