class_name RoomSettings
extends RefCounted
## The room's race settings, one list for the two lobbies (LobbyScreen's Event page on a computer, MobileLobby's race
## settings on a phone): each one's choices as [value, words], its value now and the messages that change it. RoomCore
## and the server take them from the host only, in the lobby; the page shows the room's answer.

## The formats as the sims offer them (ACC: quick race, sprint and endurance weekends, hotlap): [key, name, practice
## min, qualifying min, race laps, race min, (the clean-lap streak)]. Time trial (solo): 30 minutes alone, and the best
## lap is the fastest of consecutive clean laps; only in a room this game runs.
static func formats(local: bool) -> Array:
	var list := [
		["quick", I18n.t("Quick race"), 0, 10, 5, 0],
		["sprint", I18n.t("Sprint weekend"), 20, 15, 0, 30],
		["endurance", I18n.t("Endurance"), 30, 20, 0, 60],
		["hotlap", I18n.t("Hotlap"), 0, 30, 0, 0, false],
	]
	if local:
		list.append(["trial", I18n.t("Time trial"), 0, 30, 0, 0, true])
	return list

## The format the room's lengths make, "" when none (custom).
static func format_now(room: Dictionary, local: bool) -> String:
	var now := ""
	for f: Array in formats(local):
		var rm: int = int(room.get("raceMinutes", 0))
		var streak_now: bool = room.get("rules", {}).get("cleanStreak", false)
		if int(room.get("practiceMinutes", 0)) == f[2] and room.sessionMinutes == f[3] and ((rm == f[5]) if f[5] > 0 else (rm == 0 and room.raceLaps == f[4])) \
				and (f.size() < 7 or streak_now == f[6]):
			now = f[0]
	return now

## The formats as choices, "Custom" first when the room's lengths make none.
static func format_options(room: Dictionary, local: bool) -> Array:
	var opts: Array = formats(local).map(func(f: Array) -> Array: return [f[0], f[1]])
	if format_now(room, local) == "":
		opts.push_front(["", I18n.t("Custom")])
	return opts

static func send_format(app: App, key: Variant, local: bool) -> void:
	for f: Array in formats(local):
		if f[0] == key:
			app.send({"t": "setPractice", "minutes": f[2]})
			app.send({"t": "setSession", "minutes": f[3]})
			app.send({"t": "setRaceMinutes", "minutes": f[5]})
			if f[5] == 0:
				app.send({"t": "setRaceLaps", "laps": f[4]})
			if local:
				app.send({"t": "setRules", "rules": {"cleanStreak": f.size() > 6 and f[6]}})

# --------------------------------------------------------------- lengths ---

static func practice_options() -> Array:
	return Const.PRACTICE_MINUTE_CHOICES.map(func(m: int) -> Array: return [m, I18n.t("No practice") if m == 0 else I18n.t("{m} min", {"m": m})])

static func send_practice(app: App, v: Variant) -> void:
	app.send({"t": "setPractice", "minutes": int(v)})

static func session_options() -> Array:
	return Const.SESSION_MINUTES.map(func(m: int) -> Array: return [m, I18n.t("{m} min", {"m": m})])

static func send_session(app: App, v: Variant) -> void:
	app.send({"t": "setSession", "minutes": int(v)})

## A race's length as a key: "L5" (laps; "L0" qualifying only) or "T20" (minutes, then a lap).
static func race_key(room: Dictionary) -> String:
	return ("T%d" % room.raceMinutes) if int(room.get("raceMinutes", 0)) > 0 else ("L%d" % room.raceLaps)

static func race_label(k: String) -> String:
	var n := int(k.substr(1))
	if k[0] == "T":
		return I18n.t("Race: {m} min + 1 lap", {"m": n})
	return I18n.t("Qualifying only") if n == 0 else I18n.t("Race: {n} laps", {"n": n})

static func race_options() -> Array:
	var opts: Array = []
	for n: int in Const.RACE_LAP_CHOICES:
		opts.append(["L%d" % n, race_label("L%d" % n)])
	for m: int in Const.RACE_MINUTE_CHOICES:
		if m > 0:
			opts.append(["T%d" % m, race_label("T%d" % m)])
	return opts

## Laps or minutes: choosing one clears the other.
static func send_race(app: App, v: Variant) -> void:
	var n := int(String(v).substr(1))
	if String(v)[0] == "T":
		app.send({"t": "setRaceMinutes", "minutes": n})
	else:
		app.send({"t": "setRaceMinutes", "minutes": 0})
		app.send({"t": "setRaceLaps", "laps": n})

# ------------------------------------------------------------ conditions ---

static func weather_options() -> Array:
	var opts: Array = [["random", I18n.t("Random")]]
	for k: String in Weather.KINDS:
		opts.append([k, I18n.t(Weather.LABEL[k])])
	return opts

static func time_options() -> Array:
	var opts: Array = []
	for k: String in Weather.TIME_LABEL:
		opts.append([k, I18n.t(Weather.TIME_LABEL[k])])
	return opts

static func change_options() -> Array:
	return [["random", I18n.t("Possible")], ["off", I18n.t("Stable")], ["on", I18n.t("Changing")]]

## A change of the circuit, the weather, the time, the changes, or a new forecast ({"reroll": true}).
static func send_conditions(app: App, patch: Dictionary) -> void:
	var m := {"t": "setConditions"}
	m.merge(patch)
	app.send(m)

# ----------------------------------------------------------------- rules ---

## [the room's rule, its name, what it does]
static func rules() -> Array:
	return [
		["contact", I18n.t("Car contact"), I18n.t("Cars collide and take damage (off: ghost cars that pass through each other)")],
		["pitWindow", I18n.t("Mandatory pit stop"), I18n.t("Race: one stop with a driver change inside the pit window, as in GT World Challenge Sprint")],
		["fuel", I18n.t("Fuel and refuelling"), I18n.t("Engines burn fuel, you choose your fuel load, stops can refuel (endurance)")],
		["raceControl", I18n.t("Race control"), I18n.t("Yellow flags, full-course yellow, the safety car, blue flags and drive-through penalties")],
	]

static func send_rule(app: App, k: String, v: bool) -> void:
	app.send({"t": "setRules", "rules": {k: v}})

## Listed in the public rooms (a room on the game's server only).
static func send_public(app: App, v: bool) -> void:
	app.send({"t": "setPublic", "isPublic": v})
