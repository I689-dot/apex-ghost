class_name ReplaysUI
extends RefCounted
## The replays' log on screen (ReplayLog; the user, 2026-12-22: "a log with all your games and you can watch your
## replays"): your sessions newest first, each with its circuit, kind, date, car, your result, best lap and rivals;
## Watch opens it in the replay viewer (App.watch_replay: cameras, scrubbing), the star keeps it from the limit, Delete
## removes it. Kept shallow, as Gran Turismo's library: one list, three filters. The phone's is a tab of the driver page
## (MobileProfile, opened from the home's driver card and from the results); a computer's a window from the Career
## tab.

const FILTERS := [["all", "All"], ["race", "Races"], ["kept", "Kept"]]
const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

# ----------------------------------------------------------------- words ---

## When it was driven, in the device's time: "22 Dec 15:30".
static func when(at: int) -> String:
	var d := Time.get_datetime_dict_from_unix_time(at + int(Time.get_time_zone_from_system().get("bias", 0)) * 60)
	return "%d %s %02d:%02d" % [int(d.day), I18n.t(MONTHS[clampi(int(d.month) - 1, 0, 11)]), int(d.hour), int(d.minute)]

static func kind_name(kind: String) -> String:
	return I18n.t("Race") if kind == "race" else (I18n.t("Practice") if kind == "practice" else I18n.t("Qualifying"))

## Your result: "P3 of 12", "DNF" (a race not finished), "No time".
static func result(e: Dictionary) -> String:
	var pos := int(e.get("position", 0))
	if pos <= 0:
		return I18n.t("DNF") if str(e.get("kind", "")) == "race" else I18n.t("No time")
	return I18n.t("P{n} of {m}", {"n": pos, "m": int(e.get("field", 0))})

## The other drivers: "vs Ann, Bo +9"; "Alone" without any.
static func rivals(e: Dictionary) -> String:
	var r: Array = e.get("rivals", [])
	if r.is_empty():
		return I18n.t("Alone")
	var names := ", ".join(PackedStringArray(r.slice(0, 2)))
	return I18n.t("vs {names}", {"names": names}) + (" +%d" % (r.size() - 2) if r.size() > 2 else "")

static func best(e: Dictionary) -> String:
	return I18n.t("Best {lap}", {"lap": UIKit.fmt_lap(float(e.bestLapMs))}) if e.get("bestLapMs") != null else I18n.t("No timed lap")

## A circuit no longer in the game (the Nürburgring's short and 24 h layouts went on 2026-12-23): listed, not played.
static func retired(app: App, e: Dictionary) -> bool:
	return app.track_entry(str(e.get("trackId", ""))).is_empty()

static func car_name(e: Dictionary) -> String:
	var c := CarsDb.by_id(str(e.get("carId", "")))
	return MobileStore.short_car(c) if not c.is_empty() else ""

static func _shown(filter: String) -> Array:
	return ReplayLog.entries().filter(func(e: Dictionary) -> bool:
		return filter == "all" or (filter == "kept" and bool(e.get("kept", false))) or (filter == "race" and str(e.get("kind", "")) == "race"))

## Asks before a replay goes (a star's does not).
static func _confirm_delete(app: App, id: String, then: Callable) -> void:
	var m := MobileKit.modal(app, I18n.t("Delete this replay?"), Callable(), 36.0, "replay_delete")
	var b: VBoxContainer = m.body
	b.add_child(MobileKit.wrap(MobileKit.text(I18n.t("It cannot be watched again."), 1.4, MobileKit.SOFT)))
	var go := MobileKit.btn(I18n.t("Delete"), "white", func() -> void:
		ReplayLog.remove(id)
		m.close.call()
		then.call(), {"icon": "x"})
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_child(MobileKit.row([UIW.default_focus(MobileKit.btn(I18n.t("Cancel"), "dark", m.close, {"w": 13.0})), go]))
	UIW.focus_first.call_deferred(b)

# ----------------------------------------------------------------- phone ---

## The driver page's Replays tab: the filters and a note at the top, the list under them. `back` comes back here
## after watching.
static func phone_tab(app: App, back: Callable) -> Control:
	var st := {"filter": "all"}
	var list := MobileKit.list([], 0.5)
	var bar := MobileKit.hbox(1.0)
	var _self := {}
	_self.draw = func() -> void:
		for c in bar.get_children():
			c.hide()
			c.queue_free()
		bar.add_child(MobileKit.tabs(FILTERS.map(func(f: Array) -> Array: return [f[0], I18n.t(f[1])]), st.filter, func(k: String) -> void:
			st.filter = k
			_self.draw.call()))
		var note := MobileKit.wrap(MobileKit.text(I18n.t("The last {n} sessions are kept, the starred ones for good. A replay holds the session's last {m} minutes.", {"n": ReplayLog.KEEP_LAST, "m": roundi(Replay.MAX_SECONDS / 60.0)}), 1.2, MobileStage.ink_on_wall(CarStudio.my_livery())))
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(note)
		var col := list.get_child(0)
		for c in col.get_children():
			col.remove_child(c)
			c.queue_free()
		var rows := _shown(str(st.filter))
		if rows.is_empty():
			var l := MobileKit.wrap(MobileKit.text(I18n.t("Finish a session and its replay is saved here.") if st.filter == "all" else I18n.t("Nothing here yet."), 1.5, MobileKit.SOFT))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			col.add_child(MobileKit.panel(l, Vector2(2.0, 1.6)))
		for i in rows.size():
			col.add_child(_phone_row(app, rows[i], _self.draw, back, i == 0))
	_self.draw.call()
	return MobileKit.col([bar, list], 0.8)

static func _phone_row(app: App, e: Dictionary, redraw: Callable, back: Callable, first: bool) -> Control:
	var id := str(e.id)
	var kept := bool(e.get("kept", false))
	var head := MobileKit.trim(MobileKit.text(MobileModes.short_name(app, str(e.trackId)) + " · " + kind_name(str(e.kind)), 1.45, Color.WHITE, 800))
	var sub := MobileKit.trim(MobileKit.text(when(int(e.get("at", 0))) + " · " + car_name(e), 1.2, MobileKit.SOFT))
	var gone := retired(app, e)
	var more := MobileKit.trim(MobileKit.text((I18n.t("This circuit is no longer in the game") if gone else best(e)) + " · " + rivals(e), 1.2, MobileKit.SOFT))
	var words := MobileKit.col([head, sub, more], 0.0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pos := int(e.get("position", 0))
	var place := MobileKit.title(("P%d" % pos) if pos > 0 else ("DNF" if str(e.kind) == "race" else "–"), 2.4, MobileKit.GO if pos > 0 and pos <= 3 else Color.WHITE)
	place.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place.custom_minimum_size.x = MobileKit.r(5.0)
	place.tooltip_text = result(e)
	place.mouse_filter = Control.MOUSE_FILTER_PASS
	var star := MobileKit.square("star", I18n.t("Unstar") if kept else I18n.t("Keep this replay"), func() -> void:
		ReplayLog.set_kept(id, not kept)
		redraw.call(), false, Color.WHITE if kept else MobileKit.DARK, MobileKit.INK if kept else Color.WHITE)
	var watch := MobileKit.btn(I18n.t("Watch"), "go", func() -> void: app.watch_replay(id, back), {"icon": "play", "h": 3.9, "size": 1.4})
	var del := MobileKit.square("x", I18n.t("Delete"), func() -> void: _confirm_delete(app, id, redraw), false, MobileKit.DARK)
	# (a retired circuit has no line to draw: its file is gone)
	var mark: Control = MobileKit.icon("flag-checkered", 3.0, MobileKit.SOFT) if gone else TrackOutline.new(str(e.trackId), MobileKit.v(4.2, 4.2))
	mark.custom_minimum_size = MobileKit.v(4.2, 4.2)
	var r := MobileKit.row([mark, words, place, star, UIW.default_focus(watch) if first else watch, del], 1.0)
	return MobileKit.panel(r, Vector2(1.0, 0.5))

# ------------------------------------------------------------------- PC ---

## A computer's list, in a window (the Career tab's Replays): the same rows and actions in the classic look.
static func pc_modal(app: App) -> void:
	var m := UIW.modal(app.overlay_layer, 860)
	var b: VBoxContainer = m.body
	var close := func() -> void: m.root.queue_free()
	UIW.modal_head(b, I18n.t("Replays"), close)
	b.add_child(UIW.muted(I18n.t("The last {n} sessions are kept, the starred ones for good. A replay holds the session's last {m} minutes.", {"n": ReplayLog.KEEP_LAST, "m": roundi(Replay.MAX_SECONDS / 60.0)})))
	var rows := UIW.vbox(6)
	b.add_child(rows)
	var _self := {}
	_self.draw = func() -> void:
		for c in rows.get_children():
			c.queue_free()
		var list := ReplayLog.entries()
		if list.is_empty():
			rows.add_child(UIW.muted(I18n.t("Finish a session and its replay is saved here.")))
		for e: Dictionary in list:
			var id := str(e.id)
			var kept := bool(e.get("kept", false))
			var words := UIW.vbox(2)
			words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			words.add_child(UIKit.label("%s · %s · %s" % [I18n.t(str(app.track_entry(str(e.trackId)).get("name", e.trackId))), kind_name(str(e.kind)), result(e)], 17, UIKit.TEXT, true, 700))
			words.add_child(UIW.muted("%s · %s · %s · %s" % [when(int(e.get("at", 0))), car_name(e), best(e), rivals(e)], 14))
			var line := UIW.hbox(8)
			line.add_child(words)
			line.add_child(UIKit.button(I18n.t("Unstar") if kept else I18n.t("Keep"), func() -> void:
				ReplayLog.set_kept(id, not kept)
				_self.draw.call()))
			line.add_child(UIKit.button(I18n.t("Delete"), func() -> void:
				ReplayLog.remove(id)
				_self.draw.call()))
			line.add_child(UIKit.button(I18n.t("Watch"), func() -> void: app.watch_replay(id, func() -> void: app.show_career()), true))
			rows.add_child(line)
	_self.draw.call()
	UIW.focus_first.call_deferred(b)
