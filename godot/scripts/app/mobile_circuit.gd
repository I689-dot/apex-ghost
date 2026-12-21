class_name MobileCircuit
extends Control
## A circuit's shape on the phone's menus (the user, 2026-12-20: the approved prototype): one clean line, in the colour
## asked for; with `share` it draws itself, that much of the lap lit over a faint whole (the loading screen). The line
## comes from TrackOutline's store; a layout nobody has read yet is read in a thread (a track file is a few MB) and
## comes in when it is there.

## The circuits' everyday names, where each is and its flag ("" for the invented one).
const NAMES := {"nurburgring_gp_2022": "Nürburgring", "nurburgring_short": "Nürburgring Short", "nurburgring_24h": "Nürburgring 24h", "spa": "Spa",
	"zandvoort": "Zandvoort", "silverstone": "Silverstone", "shanghai": "Shanghai", "barcelona": "Barcelona", "valle_serena": "Valle Serena",
	"monza": "Monza", "imola": "Imola", "suzuka": "Suzuka", "albert_park": "Albert Park", "interlagos": "Interlagos"}

## Layouts being read: id -> the WorkerThreadPool task.
static var _reading := {}

var layout_id := ""
var colour := Color.WHITE
## The line's width, in shares of the control's smaller side.
var pen := 0.045
## How much of the lap is lit (0..1); below 0 all of it, with no faint line under it.
var share := -1.0:
	set(v):
		if not is_equal_approx(v, share):
			share = v
			queue_redraw()

func _init(id: String, size_rem: float, c: Color = Color.WHITE, line: float = 0.045) -> void:
	layout_id = id
	colour = c
	pen = line
	custom_minimum_size = MobileKit.v(size_rem, size_rem)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	resized.connect(queue_redraw)

func _ready() -> void:
	if not TrackOutline.points(layout_id).is_empty():
		return
	modulate.a = 0.0
	read(layout_id)
	set_process(true)

## Waits for its line only (a circuit shown from the store never processes).
func _process(_dt: float) -> void:
	if TrackOutline.points(layout_id).is_empty():
		return
	set_process(false)
	if modulate.a < 1.0:
		queue_redraw()
		create_tween().tween_property(self, "modulate:a", 1.0, 0.25)

## Reads a layout's line in a thread, once.
static func read(id: String) -> void:
	if _reading.has(id) or not TrackOutline.points(id).is_empty():
		return
	_reading[id] = WorkerThreadPool.add_task(func() -> void:
		var d := Assets.load_track_file(id)
		(func() -> void:
			TrackOutline.learn(id, d)
			WorkerThreadPool.wait_for_task_completion(_reading[id])
			_reading.erase(id)).call_deferred())

func _draw() -> void:
	var pts := TrackOutline.points(layout_id)
	if pts.size() < 2:
		return
	var s := minf(size.x, size.y) / 100.0
	var off := (size - Vector2(100, 100) * s) * 0.5
	var w := minf(size.x, size.y) * pen
	var line := PackedVector2Array()
	for p in pts:
		line.append(off + p * s)
	line.append(line[0])
	if share < 0.0:
		_stroke(line, colour, w)
		return
	_stroke(line, Color(1, 1, 1, 0.28), w)
	var upto := share * (line.size() - 1)
	var lit := line.slice(0, int(upto) + 1)
	if int(upto) + 1 < line.size():
		lit.append(line[int(upto)].lerp(line[int(upto) + 1], upto - floorf(upto)))
	if lit.size() > 1 and share > 0.0:
		_stroke(lit, colour, w)

func _stroke(line: PackedVector2Array, c: Color, w: float) -> void:
	draw_polyline(line, c, w, true)

static func name_of(app: App, id: String) -> String:
	return I18n.t(str(NAMES.get(id, app.track_entry(id).get("name", id))))

## A race's length in laps, one read as one.
static func laps(n: int) -> String:
	return I18n.t("1 lap") if n == 1 else I18n.t("{n} laps", {"n": n})

## Where it is ("Stavelot, Belgium").
static func place_of(app: App, id: String) -> String:
	return I18n.t(str(LobbyScreen.LOCATION.get(str(app.track_entry(id).get("map", "")), "")))

static func flag_of(app: App, id: String, h: float = 1.5) -> TextureRect:
	var e := app.track_entry(id)
	var cc: Variant = LobbyScreen.MAP_COUNTRY.get(LobbyScreen.circuit_of(e), "DE") if not e.is_empty() else null
	return MobileKit.flag(str(cc) if cc != null else "", h)
