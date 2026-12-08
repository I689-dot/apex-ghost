class_name Championship
extends RefCounted
## A solo championship (port of championship.ts): rounds on different circuits against the same AI drivers,
## qualifying then a race each, points for the top ten as in F1 (25-18-15-12-10-8-6-4-2-1, one for the fastest lap
## in the top ten). Kept on this device between rounds. A championship is a Dictionary
## {rounds, done, raceLaps, qualiMinutes, bots, drivers: {nick: ChampDriver}, lastScored}.

const CHAMP_POINTS := [25, 18, 15, 12, 10, 8, 6, 4, 2, 1]
const SAVE_PATH := "user://championship.json"

## The saved championship, or null. Its counts come back from JSON as floats: made ints here, once (they were shown
## as "round 2.0" and "43.0" points: the audit, A-SAVE-3).
static func load_saved() -> Variant:
	var c := JsonFile.read(SAVE_PATH)
	return null if c.is_empty() else with_ints(c)

## A championship read from JSON with its counts as ints again (done, laps, minutes, bots, each driver's points, wins
## and podiums).
static func with_ints(c: Dictionary) -> Dictionary:
	for k: String in ["done", "raceLaps", "qualiMinutes", "bots"]:
		if c.has(k):
			c[k] = int(c[k])
	for d: Variant in (c.get("drivers", {}) as Dictionary).values():
		if d is Dictionary:
			for k: String in ["points", "wins", "podiums"]:
				if (d as Dictionary).has(k):
					d[k] = int(d[k])
	return c

## Save, or delete the saved championship with null.
static func save(c: Variant) -> void:
	if c == null:
		JsonFile.remove(SAVE_PATH)
	else:
		JsonFile.write(SAVE_PATH, c)

static func create(rounds: Array, race_laps: int, quali_minutes: int, bots: int) -> Dictionary:
	return {"rounds": rounds, "done": 0, "raceLaps": race_laps, "qualiMinutes": quali_minutes, "bots": bots, "drivers": {}, "lastScored": ""}

## Starts the next round: its own id (the caller saves it), for the results to know the race is this round's (App.champ_round)
## and to score it once (race_key). (Until 2026-12-08 the key was the room's code and race id, the same "SOLO1-2"
## every round, as each round is a new offline room: from round 2 nothing was scored and the championship could not
## go on; and any offline race on the next round's circuit counted as the round: the audit, A-SESS-1 and -2.)
static func begin_round(c: Dictionary) -> String:
	c.roundId = "%d-%d" % [int(c.done) + 1, int(Time.get_unix_time_from_system() * 1000.0)]
	return c.roundId

## The key a race of the current round is scored under (score_race scores a key once).
static func race_key(c: Dictionary, race_id: int) -> String:
	return "%s-%d" % [str(c.get("roundId", "")), race_id]

## Scores a race: order = classification [{nick, carId, classified}], fastest = the fastest lap's nick (or null).
static func score_race(c: Dictionary, race_key: String, order: Array, fastest: Variant) -> void:
	if c.lastScored == race_key:
		return
	c.lastScored = race_key
	var round_i: int = c.done
	for i in order.size():
		var r: Dictionary = order[i]
		if not c.drivers.has(r.nick):
			c.drivers[r.nick] = {"nick": r.nick, "carId": r.carId, "points": 0, "wins": 0, "podiums": 0, "results": []}
		var d: Dictionary = c.drivers[r.nick]
		if r.carId != null:
			d.carId = r.carId
		var pos: int = i + 1 if r.classified else 0
		while d.results.size() <= round_i:
			d.results.append(null)
		d.results[round_i] = pos
		if pos > 0 and pos <= CHAMP_POINTS.size():
			d.points += CHAMP_POINTS[pos - 1]
		if pos == 1:
			d.wins += 1
		if pos > 0 and pos <= 3:
			d.podiums += 1
		if fastest != null and r.nick == fastest and pos > 0 and pos <= 10:
			d.points += 1
	c.done += 1

## The table: points, then wins, then best results (count-back), as the FIA ties are broken.
static func standings(c: Dictionary) -> Array:
	var list: Array = c.drivers.values()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.points != b.points:
			return a.points > b.points
		if a.wins != b.wins:
			return a.wins > b.wins
		if a.podiums != b.podiums:
			return a.podiums > b.podiums
		return a.nick.naturalnocasecmp_to(b.nick) < 0)
	return list
