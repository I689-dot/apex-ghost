class_name JoyDevices
extends RefCounted
## The connected controllers, wheels and pedal sets with their names, kept between frames. Asking the engine builds a
## new list and new strings on every call, and every bound function needs the list every frame (the audit, A-PERF-6:
## 27 bindings on 3 devices took 194 us a frame). What is connected changes only when the engine says so
## (Input.joy_connection_changed: plugged in, unplugged, a phone's Bluetooth pad that turns up late), and the signal,
## a deferred call, comes before the nodes' _process of that frame: the list is read again then, and only then.
## Only the devices are kept, never the bindings or a pad's button setup: those are read live, so a control bound in
## the settings (or a loaded settings profile) works at once.

static var _started := false
static var _ids: Array[int] = []
static var _names: Array[String] = []
## PadMap.pad_key of each name: what bindings and button setups are stored under.
static var _keys: Array[String] = []
## The simulated list (DeviceBindings.fake) this was read from, null for the real one.
static var _source: Variant = null

## Reads the devices again. New arrays, not the old ones changed: a caller may be going through the old list.
static func refresh() -> void:
	if not _started:
		_started = true
		Input.joy_connection_changed.connect(_on_connection)
	_source = DeviceBindings.fake.get("ids")
	var ids: Array[int] = []
	var names: Array[String] = []
	var keys: Array[String] = []
	for d: int in DeviceBindings.joypads():
		var name := DeviceBindings.joy_name(d)
		ids.append(d)
		names.append(name)
		keys.append(PadMap.pad_key(name))
	_ids = ids
	_names = names
	_keys = keys

static func _on_connection(_device: int, _on: bool) -> void:
	refresh()

## A test changes its simulated devices without a signal: a new list is seen here, once a frame.
static func check_simulated() -> void:
	if not is_same(DeviceBindings.fake.get("ids"), _source):
		refresh()

## The connected devices, in the engine's order. Not to be changed by the caller.
static func ids() -> Array[int]:
	if not _started:
		refresh()
	return _ids

static func name_of(device: int) -> String:
	var i := ids().find(device)
	return _names[i] if i >= 0 else Input.get_joy_name(device)

static func key_of(device: int) -> String:
	var i := ids().find(device)
	return _keys[i] if i >= 0 else PadMap.pad_key(Input.get_joy_name(device))

## The nth connected device stored under that key (two pedal sets can have one name), -1 when it is not connected.
## (The key is a Variant: it comes from the settings file.)
static func find(key: Variant, nth: int) -> int:
	if not _started:
		refresh()
	var n := 0
	for i in _keys.size():
		if _keys[i] == key:
			if n == nth:
				return _ids[i]
			n += 1
	return -1
