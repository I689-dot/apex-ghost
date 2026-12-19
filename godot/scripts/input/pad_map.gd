class_name PadMap
extends RefCounted
## Turns whatever the engine reports for a controller into the layout the game reads (port of input/padMap.ts):
## buttons 0–16 = A B X Y LB RB LT RT View Menu L3 R3 ↑ ↓ ← → Home; axes LX LY RX RY.
## Godot maps known pads to the SDL standard layout itself; an unknown pad comes through with raw indices.
## A layout the player set up in Settings → Controller (per pad, see PadSetup) wins over both.

const STD_BUTTONS := 17

## Godot's JoyButton for each standard button index (triggers are axes in Godot: handled in read()).
const _JOY := [
	JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER, -1, -1,
	JOY_BUTTON_BACK, JOY_BUTTON_START, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK,
	JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_GUIDE,
]

const _AXES := [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]

## Storage key of a pad: its name without decoration.
static func pad_key(id: String) -> String:
	return " ".join(id.to_lower().split(" ", false)).strip_edges().substr(0, 80)

## "custom" (the player's own layout), "standard" (Godot knows the pad's mapping) or "raw".
static func layout_kind(device: int, custom: Variant) -> String:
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

## What a controller reads, in the standard layout. The caller keeps one and read() fills it again every frame (a new
## dictionary per button and per frame until 2026-12: the audit, A-PERF-6); to compare two frames, keep two.
class State:
	extends RefCounted
	var pressed: Array[bool] = []
	var value: Array[float] = []
	## LX, LY, RX, RY.
	var axes: Array[float] = [0.0, 0.0, 0.0, 0.0]
	## layout_kind's answer.
	var layout := ""
	var name := ""

	func _init() -> void:
		pressed.resize(STD_BUTTONS)
		value.resize(STD_BUTTONS)

static func read(device: int, into: State) -> void:
	var custom: Variant = Settings.data.pad.layouts.get(JoyDevices.key_of(device), null)
	into.layout = layout_kind(device, custom)
	into.name = JoyDevices.name_of(device)
	if custom == null:
		for i in STD_BUTTONS:
			if i == 6 or i == 7:
				into.value[i] = maxf(0.0, Input.get_joy_axis(device, JOY_AXIS_TRIGGER_LEFT if i == 6 else JOY_AXIS_TRIGGER_RIGHT))
				into.pressed[i] = into.value[i] > 0.5
			else:
				into.pressed[i] = Input.is_joy_button_pressed(device, _JOY[i])
				into.value[i] = 1.0 if into.pressed[i] else 0.0
		for i in 4:
			into.axes[i] = Input.get_joy_axis(device, _AXES[i])
		return
	for i in STD_BUTTONS:
		var s: Variant = custom.buttons[i] if i < custom.buttons.size() else null
		into.value[i] = source_value(device, s)
		into.pressed[i] = into.value[i] > 0.5
	for i in 4:
		var s: Variant = custom.axes[i] if i < custom.axes.size() else null
		into.axes[i] = Input.get_joy_axis(device, int(s.a)) * s.dir if s != null else 0.0
