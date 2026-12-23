class_name TouchPrefs
extends RefCounted
## Touch control preferences (port of mobile/touchSettings.ts, data part): how the phone steers (two arrow buttons, a
## drag slider, or tilting the phone like a wheel), button size, vibration, opacity. Saved to user://touch.json.

const SAVE_PATH := "user://touch.json"
## chosen: the control type picked on the first-launch screen (MobileControls). brake: "analog" (the thumb's height on
## the pedal is the pressure, TouchControls.brake_at_height) or "full" (full at a touch, as before 2026-12-22); a file
## saved before it has none and gets the default.
const DEFAULTS := {"steer": "buttons", "tiltRange": 28.0, "tiltInvert": false, "size": 1.0, "haptics": true, "opacity": 0.7, "chosen": false, "brake": "analog"}

static var data: Dictionary = {}
static var _listeners: Array[Callable] = []

static func _ensure() -> void:
	if not data.is_empty():
		return
	data = DEFAULTS.duplicate()
	data.merge(JsonFile.read(SAVE_PATH), true)

static func get_pref(key: String) -> Variant:
	_ensure()
	return data[key]

static func set_pref(key: String, value: Variant) -> void:
	_ensure()
	data[key] = value
	save()

static func save() -> void:
	_ensure()
	JsonFile.write(SAVE_PATH, data)
	_prune()
	for l in _listeners:
		l.call()

## fn runs after each change. A listener whose object is gone is dropped: every race's TouchControls added one and
## none left, so the list grew a race at a time and called freed controls on each change (the audit, A-PERF-2).
static func on_change(fn: Callable) -> void:
	_prune()
	_listeners.append(fn)

static func _prune() -> void:
	var keep: Array[Callable] = []
	for l in _listeners:
		if l.is_valid():
			keep.append(l)
	_listeners = keep
