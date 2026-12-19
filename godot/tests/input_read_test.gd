extends Node
## The wheel, pedal and pad reading (JoyDevices, DeviceBindings, PadMap, GamepadInput) against the code it replaced
## (2026-12-19, the audit's A-PERF-6), copied below as it was: many random input states with bindings, button setups,
## modes and settings changing, devices of one name, devices unplugged and plugged in again. Every result and every
## pressed key must be the same. Then whether a frame allocates memory, and its time, old and new.
##   tools/godot/gd.sh tests/input_read_test.gd [-- steps]
## Axes and buttons go through the engine (joypad events); only which devices are connected is simulated.

const DEVS := [4, 5, 6, 7]
const NAMES := ["Fanatec CSL DD", "Xbox  Wireless Controller", "Fake Pedals", "fake pedals ", "Simagic GT Neo", "Pro Controller", ""]

var failures := 0
var rng := RandomNumberGenerator.new()
var driving := true
var spectating := false
var unequal := 0

func check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

# ------------------------------------------------------------- the code as it was ---

class OldPadMap:
	extends RefCounted
	# the engine is asked as before (its cost is part of the measurement), the simulated devices answer
	static func _ids() -> Array:
		var _real := Input.get_connected_joypads()
		return DeviceBindings.fake.ids

	static func _name(d: int) -> String:
		var _real := Input.get_joy_name(d)
		return str(DeviceBindings.fake.names.get(d, ""))

	static func layout_kind(device: int) -> String:
		var custom: Variant = Settings.data.pad.layouts.get(PadMap.pad_key(_name(device)), null)
		if custom != null:
			return "custom"
		return "standard" if Input.is_joy_known(device) else "raw"

	static func source_value(device: int, s: Variant) -> float:
		if s == null:
			return 0.0
		if s.has("b"):
			return 1.0 if Input.is_joy_button_pressed(device, int(s.b)) else 0.0
		var v := Input.get_joy_axis(device, int(s.a))
		var rest: float = s.rest
		var span := (1.0 - rest) if s.dir > 0 else (rest + 1.0)
		return clampf(((v - rest) * s.dir) / (span if span != 0.0 else 1.0), 0.0, 1.0)

	static func read(device: int) -> Dictionary:
		var kind := layout_kind(device)
		var layout: Variant = Settings.data.pad.layouts.get(PadMap.pad_key(_name(device)), null) if kind == "custom" else null
		var buttons: Array = []
		for i in PadMap.STD_BUTTONS:
			var v := 0.0
			var pressed := false
			if layout != null:
				var s: Variant = layout.buttons[i] if i < layout.buttons.size() else null
				v = source_value(device, s)
				pressed = Input.is_joy_button_pressed(device, int(s.b)) if s != null and s.has("b") else v > 0.5
			elif i == 6:
				v = maxf(0.0, Input.get_joy_axis(device, JOY_AXIS_TRIGGER_LEFT))
				pressed = v > 0.5
			elif i == 7:
				v = maxf(0.0, Input.get_joy_axis(device, JOY_AXIS_TRIGGER_RIGHT))
				pressed = v > 0.5
			else:
				pressed = Input.is_joy_button_pressed(device, PadMap._JOY[i])
				v = 1.0 if pressed else 0.0
			buttons.append({"pressed": pressed, "value": v})
		var axes := [0.0, 0.0, 0.0, 0.0]
		var std := [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]
		for i in 4:
			if layout != null:
				var s: Variant = layout.axes[i] if i < layout.axes.size() else null
				axes[i] = Input.get_joy_axis(device, int(s.a)) * s.dir if s != null else 0.0
			else:
				axes[i] = Input.get_joy_axis(device, std[i])
		return {"buttons": buttons, "axes": axes, "layout": kind, "name": _name(device)}

class OldRig:
	extends DeviceBindings
	var log: Array = []

	static func old_device_of(b: Dictionary) -> int:
		var n := 0
		for d: int in joypads():
			if PadMap.pad_key(joy_name(d)) == b.get("dev", ""):
				if n == int(b.get("nth", 0)):
					return d
				n += 1
		return -1

	static func old_axis_01(b: Dictionary) -> float:
		var d := old_device_of(b)
		if d < 0:
			return 0.0
		var v := joy_axis(d, int(b.index))
		var lo: float = b.get("min", -1.0)
		var hi: float = b.get("max", 1.0)
		if is_equal_approx(lo, hi):
			return 0.0
		var f := clampf((v - lo) / (hi - lo), 0.0, 1.0)
		var dz: float = b.get("deadzone", 0.02)
		return clampf((f - dz) / (1.0 - dz * 2.0), 0.0, 1.0)

	static func old_steer_value(b: Dictionary) -> float:
		var d := old_device_of(b)
		if d < 0:
			return 0.0
		var v := joy_axis(d, int(b.index))
		var lo: float = b.get("min", -1.0)
		var hi: float = b.get("max", 1.0)
		var mid := (lo + hi) * 0.5
		var half := absf(hi - lo) * 0.5
		if half < 1e-4:
			return 0.0
		var s := clampf((v - mid) / half * signf(hi - lo), -1.0, 1.0)
		return -s

	static func old_pressed(b: Dictionary) -> bool:
		var d := old_device_of(b)
		if d < 0:
			return false
		if b.get("kind", "button") == "axis":
			# a button made of an axis (a sequential shifter some report so): past the middle of its range
			var v := joy_axis(d, int(b.index))
			return (v - float(b.get("min", 0.0))) / maxf(1e-4, float(b.get("max", 1.0)) - float(b.get("min", 0.0))) > 0.5
		return joy_button(d, int(b.index))

	func _process(_dt: float) -> void:
		var bs := bindings()
		var rig: Dictionary = InputState.rig
		var drive_bound: bool = bs.has("steer") or bs.has("throttle") or bs.has("brake")
		var any_connected := false
		for k: String in ["steer", "throttle", "brake"]:
			if bs.has(k) and old_device_of(bs[k]) >= 0:
				any_connected = true
		rig.active = drive_bound and any_connected
		rig.steer = old_steer_value(bs.steer) if bs.has("steer") else 0.0
		rig.throttle = old_axis_01(bs.throttle) if bs.has("throttle") else 0.0
		rig.brake = pow(old_axis_01(bs.brake), float(Settings.data.wheel.get("brakeCurve", 1.0))) if bs.has("brake") else 0.0
		rig.clutch = old_axis_01(bs.clutch) if bs.has("clutch") else 0.0
		var hb := old_axis_01(bs.handbrakeAxis) if bs.has("handbrakeAxis") else 0.0
		if bs.has("handbrake") and old_pressed(bs.handbrake):
			hb = 1.0
		rig.handbrake = hb
		# the H-pattern: the gear whose position is held, else neutral when any gear is bound
		var gear := -99
		var h_bound := false
		for i in range(1, 8):
			var key := "gear%d" % i
			if bs.has(key):
				h_bound = true
				if old_pressed(bs[key]):
					gear = i
		if bs.has("gearR"):
			h_bound = true
			if old_pressed(bs.gearR):
				gear = -1
		rig.gear = (0 if gear == -99 else gear) if h_bound else -99
		# buttons: the game's actions, tapped or held
		for f: Array in FUNCTIONS:
			if f[1] != "button" or f[0] == "handbrake" or not bs.has(f[0]):
				continue
			var on := old_pressed(bs[f[0]])
			var was: bool = _prev_buttons.get(f[0], false)
			_prev_buttons[f[0]] = on
			if HOLD.has(f[0]):
				if on != was:
					_press_action(f[0], on)
			elif on and not was:
				_press_action(f[0], true)
				_press_action(f[0], false)

	func _press_action(action: String, down: bool) -> void:
		log.append([action, down])

class OldPad:
	extends GamepadInput
	var log: Array = []
	var _prev: Array = []
	var _old_held := {}

	func active_pad() -> int:
		var pads := OldPadMap._ids()
		if pads.is_empty():
			return -1
		if _last_pad in pads:
			return _last_pad
		_last_pad = pads[0]
		return _last_pad

	func is_wheel(name: String) -> bool:
		var m: String = Settings.data.wheel.mode
		return m == "wheel" or (m == "auto" and _wheel_re.search(name) != null)

	func _process(_dt: float) -> void:
		var dev := -1 if paused else active_pad()
		if dev < 0:
			if InputState.pad.active:
				_release()
			return
		# the pad touched last wins when several are plugged in
		for d in OldPadMap._ids():
			if d != dev and (Input.is_joy_button_pressed(d, JOY_BUTTON_A) or Input.is_joy_button_pressed(d, JOY_BUTTON_START)):
				dev = d
				_last_pad = d
		connected = true
		var pad := OldPadMap.read(dev)
		var now: Array = []
		for b: Dictionary in pad.buttons:
			now.append(b.pressed)
		var next := "drive" if driving.is_valid() and driving.call() else "menu"
		if next != _mode:
			_release()
			_mode = next
			# the button that switched the mode (Start, A on "Resume"…) must not act again in the new one
			_prev = now
			return
		var pressed := func(i: int) -> bool: return now[i] and not (_prev.size() > i and _prev[i])
		if _mode == "drive":
			old_drive(pad, now, pressed, spectating.is_valid() and spectating.call())
		else:
			old_menu(pressed)
		_prev = now

	func old_drive(pad: Dictionary, now: Array, pressed: Callable, spec: bool) -> void:
		var pd: Dictionary = InputState.pad
		var s: Dictionary = Settings.data.pad
		var val := func(i: int) -> float: return pad.buttons[i].value
		pd.active = true
		KeyboardDriver.PAD.rateScale = s.steerSpeed
		KeyboardDriver.PAD.speedSens = s.speedSens
		pd.wheel = is_wheel(pad.name)
		if pd.wheel:
			# a wheel: its angle as it is (the soft lock and no filters), linear pedals with the brake's own curve
			var ax: float = pad.axes[0]
			pd.steer = -(0.0 if absf(ax) < 0.002 else ax)
			pd.throttle = clampf((val.call(7) - 0.02) / 0.96, 0.0, 1.0)
			pd.brake = pow(clampf((val.call(6) - 0.02) / 0.96, 0.0, 1.0), Settings.data.wheel.brakeCurve)
		else:
			var stick: bool = s.pedals == "rightStick"
			var ry: float = pad.axes[3]
			# on / off triggers (a Switch Pro's ZL and ZR): pressed and held, they rise to full over the player's ramp
			var raw_thr := maxf(0.0, -ry) if stick else _digital_ramp(0, val.call(7))
			var raw_brk := maxf(0.0, ry) if stick else _digital_ramp(1, val.call(6))
			pd.throttle = _shape_pedal(raw_thr, s.throttleCurve, s.throttleDeadzone, s.throttleSaturation)
			# a finer brake curve: the short trigger travel is spent mostly around the locking point (ACC "brake gamma")
			pd.brake = _shape_pedal(raw_brk, s.brakeCurve, s.brakeDeadzone, s.brakeSaturation)
			pd.steer = -_shape_steer(pad.axes[0])  # + = left
		pd.handbrake = 1.0 if now[BTN.A] else 0.0
		# A also confirms (skips the intro); the handbrake is harmless then
		if pressed.call(BTN.A):
			_tap_key(KEY_ENTER)
		if spec:
			# change the car you watch
			if pressed.call(BTN.LEFT) or pressed.call(BTN.LB):
				_tap_key(KEY_LEFT)
			if pressed.call(BTN.RIGHT) or pressed.call(BTN.RB):
				_tap_key(KEY_RIGHT)
			if pressed.call(BTN.MENU):
				_tap_action("pause")
			return
		for t: Array in TAP:
			if pressed.call(t[0]):
				_tap_action(t[1])
		var want := {}
		for h: Array in HOLD:
			if now[h[0]]:
				want[h[1]] = true
		var rx: float = pad.axes[2]
		# (the right stick drives the pedals in that mode: no looking with it)
		if s.pedals != "rightStick":
			if rx < -0.6:
				want["lookLeft"] = true
			if rx > 0.6:
				want["lookRight"] = true
		for a: String in _old_held.keys():
			if not want.has(a):
				_press_action(a, false)
		for a: String in want.keys():
			if not _old_held.has(a):
				_press_action(a, true)
		_old_held = want

	func _release() -> void:
		for a: String in _old_held.keys():
			_press_action(a, false)
		_old_held.clear()
		var pd: Dictionary = InputState.pad
		pd.active = false
		pd.throttle = 0.0
		pd.brake = 0.0
		pd.handbrake = 0.0
		pd.steer = 0.0

	func old_menu(pressed: Callable) -> void:
		# focus navigation and A are Godot's ui_* actions; B and Menu go back
		if pressed.call(BTN.B) or pressed.call(BTN.MENU):
			var f := get_viewport().gui_get_focus_owner()
			if f is LineEdit or f is TextEdit:
				f.release_focus()  # Esc must reach the window
			_tap_key(KEY_ESCAPE)

	func _key(keycode: int, down: bool) -> void:
		log.append([keycode, down])

	# (unchanged by the new reading, and it follows the clock: left out of the comparison)
	func _digital_ramp(_i: int, raw: float) -> float:
		return raw

# the new code, its presses written down
class NewRig:
	extends DeviceBindings
	var log: Array = []
	func _press_action(action: String, down: bool) -> void:
		log.append([action, down])

class NewPad:
	extends GamepadInput
	var log: Array = []
	func _key(keycode: int, down: bool) -> void:
		log.append([keycode, down])
	func _digital_ramp(_i: int, raw: float) -> float:
		return raw

# ------------------------------------------------------------- random states ---

func _axis(d: int, a: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = d
	e.axis = a as JoyAxis
	e.axis_value = v
	Input.parse_input_event(e)

func _button(d: int, b: int, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = d
	e.button_index = b as JoyButton
	e.pressed = down
	Input.parse_input_event(e)

func _pick(a: Array) -> Variant:
	return a[rng.randi() % a.size()]

func _random_binding() -> Dictionary:
	var b := {"dev": PadMap.pad_key(_pick(NAMES)), "nth": _pick([0, 0, 0.0, 1, 1.0, 2]), "kind": _pick(["axis", "button"]),
		"index": float(rng.randi() % 6), "min": _pick([-1.0, 1.0, 0.0, -0.8]), "max": _pick([1.0, -1.0, 0.0, 0.7]), "deadzone": _pick([0.02, 0.0, 0.1])}
	# an old or damaged save: a key is missing
	if rng.randf() < 0.15:
		b.erase(_pick(["dev", "nth", "kind", "min", "max", "deadzone"]))
	return b

func _random_layout() -> Dictionary:
	var buttons: Array = []
	for i in _pick([17, 17, 12]):
		buttons.append(_pick([{"b": rng.randi() % 17}, {"b": float(rng.randi() % 17)}, {"a": rng.randi() % 6, "dir": _pick([1, -1]), "rest": _pick([0.0, 1.0, -1.0])}, null]))
	var axes: Array = []
	for i in _pick([4, 4, 2]):
		axes.append(_pick([{"a": rng.randi() % 6, "dir": _pick([1, -1])}, null]))
	return {"buttons": buttons, "axes": axes}

## Plugs in or unplugs a device. The list is changed in place, so only the engine's signal can tell of it.
func _plug(d: int, on: bool) -> void:
	var ids: Array = DeviceBindings.fake.ids
	if on == ids.has(d):
		return
	if on:
		ids.append(d)
		ids.sort()
		DeviceBindings.fake.names[d] = _pick(NAMES)
	else:
		ids.erase(d)
		DeviceBindings.fake.names.erase(d)
	Input.joy_connection_changed.emit(d, on)

func _random_change() -> void:
	for k in rng.randi() % 6:
		_axis(_pick(DEVS), rng.randi() % 6, _pick([-1.0, 1.0, 0.0, rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)]))
	for k in rng.randi() % 4:
		_button(_pick(DEVS), rng.randi() % 17, rng.randf() < 0.4)
	Input.flush_buffered_events()
	var s: Dictionary = Settings.data
	var f: String = _pick(DeviceBindings.FUNCTIONS)[0]
	match rng.randi() % 24:
		0, 1, 2: s.devices[f] = _random_binding()
		3: s.devices.erase(f)
		4: if s.devices.has(f): s.devices[f]["dev"] = PadMap.pad_key(_pick(NAMES))
		5: if s.devices.has(f): s.devices[f]["index"] = rng.randi() % 6
		6, 7: _plug(_pick(DEVS), true)
		8: _plug(_pick(DEVS), false)
		9: s.pad.layouts[PadMap.pad_key(_pick(NAMES))] = _random_layout()
		10: s.pad.layouts.erase(PadMap.pad_key(_pick(NAMES)))
		11: s.wheel.mode = _pick(["auto", "auto", "wheel", "pad"])
		12: s.pad.pedals = _pick(["triggers", "triggers", "rightStick"])
		13: s.wheel.brakeCurve = _pick([1.0, 1.6])
		14: driving = rng.randf() < 0.75
		15: spectating = rng.randf() < 0.3
		16: Settings.data = s.duplicate(true)  # a settings profile loaded

func _same(a: Variant, b: Variant, what: String) -> void:
	if a != b:
		unequal += 1
		if unequal <= 5:
			print("  differs: %s: was %s, now %s" % [what, a, b])

func _compare(steps: int) -> void:
	var old_rig := OldRig.new()
	var new_rig := NewRig.new()
	var old_pad := OldPad.new()
	var new_pad := NewPad.new()
	for n: Node in [old_rig, new_rig, old_pad, new_pad]:
		add_child(n)
		n.set_process(false)
	for p: GamepadInput in [old_pad, new_pad]:
		p.driving = func() -> bool: return driving
		p.spectating = func() -> bool: return spectating
	var rigs: Array[Dictionary] = [InputState.rig, InputState.rig.duplicate()]
	var pads: Array[Dictionary] = [InputState.pad, InputState.pad.duplicate()]
	var state := PadMap.State.new()
	var seen := {"rig": 0, "pad": 0, "wheel": 0, "custom": 0, "second": 0, "presses": 0}
	for i in steps:
		# unplugging makes both readers let go, inside the signal: on one shared state, then copied to the other
		InputState.pad = pads[0]
		var before := pads[0].duplicate()
		_random_change()
		if pads[0] != before:
			pads[1].merge(pads[0], true)
		if rng.randf() < 0.02:
			var on := not old_pad.paused
			InputState.pad = pads[0]
			old_pad.pause_pad(on)
			InputState.pad = pads[1]
			new_pad.pause_pad(on)
		InputState.rig = rigs[0]
		InputState.pad = pads[0]
		old_rig._process(0.016)
		old_pad._process(0.016)
		InputState.rig = rigs[1]
		InputState.pad = pads[1]
		new_rig._process(0.016)
		new_pad._process(0.016)
		_same(rigs[0], rigs[1], "rig, step %d" % i)
		_same(pads[0], pads[1], "pad, step %d" % i)
		_same(old_rig.log, new_rig.log, "bound buttons, step %d" % i)
		_same(old_pad.log, new_pad.log, "pad's keys, step %d" % i)
		_same(old_pad.active_pad(), new_pad.active_pad(), "active pad, step %d" % i)
		_same(old_pad.connected, new_pad.connected, "connected, step %d" % i)
		seen.rig += int(rigs[1].active)
		seen.pad += int(pads[1].active)
		seen.wheel += int(pads[1].active and pads[1].wheel)
		seen.presses += new_rig.log.size() + new_pad.log.size()
		for l: Array in [old_rig.log, new_rig.log, old_pad.log, new_pad.log]:
			l.clear()
		# what the settings page reads live, every function
		for key: String in Settings.data.devices:
			var b: Dictionary = Settings.data.devices[key]
			_same(OldRig.old_device_of(b), DeviceBindings.device_of(b), "device of %s, step %d" % [key, i])
			_same(OldRig.old_axis_01(b), DeviceBindings.axis_01(b), "axis of %s, step %d" % [key, i])
			_same(OldRig.old_steer_value(b), DeviceBindings.steer_value(b), "steering of %s, step %d" % [key, i])
			_same(OldRig.old_pressed(b), DeviceBindings.pressed(b), "button of %s, step %d" % [key, i])
			seen.second += int(DeviceBindings.device_of(b) >= 0 and int(b.get("nth", 0)) > 0)
		for d: int in DeviceBindings.fake.ids:
			var was := OldPadMap.read(d)
			PadMap.read(d, state)
			_same(was.buttons.map(func(b: Dictionary) -> bool: return b.pressed), Array(state.pressed), "buttons of %d, step %d" % [d, i])
			_same(was.buttons.map(func(b: Dictionary) -> float: return b.value), Array(state.value), "values of %d, step %d" % [d, i])
			_same(was.axes, Array(state.axes), "axes of %d, step %d" % [d, i])
			_same([was.layout, was.name], [state.layout, state.name], "layout of %d, step %d" % [d, i])
			seen.custom += int(state.layout == "custom")
	check(unequal == 0, "%d random steps read the same as before (%d differences)" % [steps, unequal])
	check(seen.values().min() > steps / 50, "the steps covered all of it: %s" % seen)
	for n: Node in [old_rig, new_rig, old_pad, new_pad]:
		n.free()

# ------------------------------------------------------------- a frame's cost ---

## Bytes the peak of the engine's memory rises while `f` runs with the memory in use filled up to that peak: 0 when
## it allocates nothing, even for a moment. (Only a debug build of the engine counts its memory, as the editor is.)
func _peak_rise(f: Callable) -> int:
	f.call()
	var fill: Array[PackedByteArray] = []
	fill.resize(64)
	for i in fill.size():
		var free := OS.get_static_memory_peak_usage() - OS.get_static_memory_usage()
		if free > 256:
			fill[i].resize(free / 2)
	for i in fill.size():
		if fill[i].is_empty():
			fill[i].resize(16)
	var at := OS.get_static_memory_peak_usage()
	f.call()
	return OS.get_static_memory_peak_usage() - at

func _best_us(f: Callable) -> float:
	var best := INF
	for k in 60:
		var t := Time.get_ticks_usec()
		for n in 100:
			f.call(0.016)
		best = minf(best, (Time.get_ticks_usec() - t) / 100.0)
	return best

func _cost() -> void:
	Settings.data = Settings.default_settings()
	DeviceBindings.fake = {"ids": [4, 5, 6], "names": {4: "Fake Wheel Base", 5: "Fake Pedals", 6: "Fake H Shifter"}}
	JoyDevices.refresh()
	for d: int in DEVS:
		for a in 6:
			_axis(d, a, 0.3)
		for b in 17:
			_button(d, b, false)
	Input.flush_buffered_events()
	var bs := DeviceBindings.bindings()
	for f: Array in DeviceBindings.FUNCTIONS.slice(0, 27):
		var axis: bool = f[1] == "steer" or f[1] == "axis"
		bs[f[0]] = {"dev": "fake wheel base" if f[1] == "steer" else ("fake pedals" if axis else "fake h shifter"), "nth": 0,
			"kind": "axis" if axis else "button", "index": bs.size() % 6, "min": -1.0, "max": 1.0, "deadzone": 0.02}
	var us := {}
	for pair: Array in [["bindings", OldRig.new(), NewRig.new()], ["pad", OldPad.new(), NewPad.new()]]:
		for i: int in [1, 2]:
			var n: Node = pair[i]
			add_child(n)
			n.set_process(false)
			if n is GamepadInput:
				n.driving = func() -> bool: return true
				n.spectating = func() -> bool: return false
			var once := func() -> void: n._process(0.016)
			for k in 3:
				once.call()
			var rise := _peak_rise(once)
			if i == 1:
				check(rise > 0, "%s: the old reading allocated (the peak rose %d bytes)" % [pair[0], rise])
			else:
				check(rise == 0, "%s: a frame allocates nothing (the peak rose %d bytes)" % [pair[0], rise])
			us["%s %s" % [pair[0], "old" if i == 1 else "new"]] = _best_us(n._process)
			n.free()
	print("time a frame, 3 devices and 27 bindings, best of 60 x 100 (us): %s" % us)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	rng.seed = 20261219
	DeviceBindings.fake = {"ids": [], "names": {}}
	JoyDevices.refresh()
	check(JoyDevices.ids().is_empty() and JoyDevices.find("fake pedals", 0) == -1, "nothing connected at first")
	_compare(int(args[1]) if args.size() > 1 else 6000)
	_cost()
	# back to the real devices: what the engine lists
	DeviceBindings.fake = {}
	JoyDevices.check_simulated()
	check(JoyDevices.ids() == Array(Input.get_connected_joypads()), "the engine's own list is read (%d connected)" % JoyDevices.ids().size())
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
