class_name MobileLoading
extends Control
## The phone's loading screen (the user, 2026-12-20: the approved prototype): the circuit's photo, its name, the laps or
## the qualifying's minutes and the weather, the grid (or the rival, in their race), a driving tip, and the circuit's
## line drawing itself as the race loads. It only watches: RaceSession.load_session reports each thing it starts
## (step()), and the line runs to the share of the loading that is behind (STEPS), creeping inside a long step.

## What load_session does, in its order, each with the time it takes (s; measured on the PC, 2026-12-20, off-screen: the
## Nürburgring's short layout with 7 rivals, the mean of a qualifying and a race: tests/mobile_weekend_test.gd).
const STEPS := [0.8, 1.7, 1.0, 6.6, 0.1, 1.9, 4.2, 1.1, 1.0, 2.4]
## Inside a step the line creeps on over this share of it, slower and slower (its end is only drawn when it is done).
const CREEP := 0.85
const TIP_S := 6.0
## A driver's box on the grid (rem), two side by side.
const GRID_W := 16.0
const SHADES := [[[0.0, 0.88], [0.46, 0.0]], [[0.58, 0.0], [1.0, 0.6]]]

var _step := -1
var _shown := 0.0
var _in_step := 0.0
var _line: MobileCircuit
var _percent: Label
var _doing: Label
var _tip: Label
var _tip_i := 0
var _tip_left := TIP_S

func _init(app: App, race: Dictionary, info: String) -> void:
	MobileKit.measure(app, false)
	UIKit.full(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var id := str(race.trackId)
	var dark := ColorRect.new()
	dark.color = MobileKit.INK
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full(dark)
	add_child(dark)
	# (the crop of the race setup's photo: coming from there, it does not move)
	add_child(MobileKit.Cover.new(MobileKit.load_menu(MobileKit.circuit(id)), Vector2(0.5, 0.6)))
	for s: Array in SHADES:
		add_child(MobileKit.shade(s))
	var racing: bool = race.kind == "race"
	var what := I18n.t("{n}-minute qualifying", {"n": roundi(float(race.sessionMs) / 60000.0)})
	if race.kind == "practice":
		what = I18n.t("{n}-minute practice", {"n": roundi(float(race.sessionMs) / 60000.0)})
	elif racing:
		var laps := int(race.get("laps", 0))
		what = I18n.t("{n}-minute race", {"n": roundi(float(race.raceMs) / 60000.0)}) if float(race.get("raceMs", 0)) > 0.0 else (I18n.t("1 lap") if laps == 1 else I18n.t("{n} laps", {"n": laps}))
	var head := MobileKit.hbox(0.8)
	var fl := MobileCircuit.flag_of(app, id, 1.5)
	if fl.texture != null:
		head.add_child(fl)
	head.add_child(MobileKit.text(what + " · " + info, 1.45, Color.WHITE, 700))
	# (a long name is made to fit beside the grid)
	var name := MobileModes.short_name(app, id)
	MobileKit.pin(self, MobileKit.enter(MobileKit.col([head, MobileKit.title(name, MobileKit.fit(name, 5.8, MobileKit.screen.x - 6.8 - 2.0 * GRID_W - 2.0))], 0.2), "l", 0.05), "tl", 3.4, 2.4)
	_tip_i = randi() % MobileUI.TIPS.size()
	_tip = MobileKit.wrap(MobileKit.text(I18n.t(MobileUI.TIPS[_tip_i]), 1.45), minf(40.0, MobileKit.screen.x - 47.0))
	MobileKit.pin(self, MobileKit.enter(MobileKit.row([MobileKit.icon("steering-wheel", 2.8, MobileKit.GO), _tip], 1.0), "l", 0.1), "bl", 3.4, 2.2)

	var rival := Progression.current_boss() if racing and LocalRoom.is_local_code(str(app.room.get("code", ""))) else ""
	MobileKit.pin(self, MobileKit.enter(_rival_card(rival) if rival != "" else _grid(app, race), "r", 0.05), "tr", 3.4, 2.4)
	var crowd := (race.grid as Array).size() > 10
	_line = MobileCircuit.new(id, 12.0 if crowd else 13.5, MobileKit.GO, 0.042)
	_line.share = 0.0
	_percent = MobileKit.title("0 %", 3.4)
	_percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_doing = MobileKit.text("", 1.25, MobileKit.SOFT)
	_doing.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var words := MobileKit.col([_percent, _doing], 0.0)
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.custom_minimum_size.x = MobileKit.r(20.0)
	MobileKit.pin(self, MobileKit.enter(MobileKit.row([words, _line], 1.6), "b", 0.1), "br", 3.4, 2.0)

## The grid, two by two: yours white.
func _grid(app: App, race: Dictionary) -> Control:
	var names := {}
	for p: Dictionary in app.room.get("players", []):
		names[p.id] = str(p.nick)
	var grid: Array = race.grid
	var g := GridContainer.new()
	g.columns = 2
	for e: String in ["h_separation", "v_separation"]:
		g.add_theme_constant_override(e, roundi(MobileKit.r(0.5)))
	for i in grid.size():
		var mine: bool = grid[i] == app.me
		var fg := MobileKit.INK if mine else Color.WHITE
		var place := MobileKit.text(str(i + 1), 1.25, fg, 800)
		place.custom_minimum_size.x = MobileKit.r(1.8)
		var p := MobileKit.panel(MobileKit.row([place, MobileKit.trim(MobileKit.text(str(names.get(grid[i], "")), 1.25, fg))], 0.8), Vector2(1.0, 0.0), Color.WHITE if mine else Color(0.067, 0.071, 0.086, 0.82), 0.6)
		p.custom_minimum_size = MobileKit.v(GRID_W, 2.75)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.add_child(p)
	return g

## A cup's last race: its rival, and what beating them opens.
func _rival_card(rival: String) -> Control:
	var cup := str((Progression.data().event as Dictionary).cup)
	var look: Dictionary = Progression.RIVALS[cup]
	var c := MobileKit.vbox(0.3)
	c.add_child(MobileKit.gap())
	c.add_child(MobileKit.row([MobileKit.flag(str(look.cc), 1.3), MobileKit.text(I18n.t("Rival race"), 1.3, Color.WHITE, 800)], 0.7))
	c.add_child(MobileKit.title(rival, 2.2))
	c.add_child(MobileKit.wrap(MobileKit.text(I18n.t(str(look.line)), 1.25, Color("dfe2e8"), 500)))
	var f := MobileCareer.rival_face(cup, c, [[0.0, 1.0], [0.3, 0.94], [0.52, 0.0]])
	f.custom_minimum_size = MobileKit.v(21.0, 20.5)
	return f

## load_session's report: the next of its steps starts. (Its first two numbers say nothing more: 0 of 1, then 1 of 1.)
func step(_loaded: float, _total: float, label: String) -> void:
	_step += 1
	_in_step = 0.0
	_doing.text = label

func _ready() -> void:
	MobileCircuit.read(_line.layout_id)

func _process(dt: float) -> void:
	dt = minf(dt, 0.1)
	var all := 0.0
	var behind := 0.0
	for i in STEPS.size():
		all += STEPS[i]
		if i < _step:
			behind += STEPS[i]
	_in_step += dt
	var here: float = STEPS[_step] if _step >= 0 and _step < STEPS.size() else 0.0
	var to := (behind + here * CREEP * (1.0 - exp(-_in_step * 0.6))) / all
	_shown = maxf(_shown, lerpf(_shown, to, 1.0 - exp(-dt * 6.0)))
	_line.share = _shown
	_percent.text = "%d %%" % roundi(_shown * 100.0)
	_tip_left -= dt
	if _tip_left <= 0.0:
		_tip_left = TIP_S
		_tip_i = (_tip_i + 1) % MobileUI.TIPS.size()
		_tip.text = I18n.t(MobileUI.TIPS[_tip_i])
