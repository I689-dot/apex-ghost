extends Node
## The audit's fixes (docs/audit/findings.md), headless and without touching the player's saves: each check failed
## before its fix.
##   A-SAVE-1  a save cut off mid-write is read back from its backup, not as {} (the career, settings... reset)
##   A-ECON-1  a pass tier claimed and read back from JSON (a float) stays claimed
##   A-SESS-1  two championship rounds, each in a new offline room (the same room code and race id), both scored
##   A-SAVE-3  a championship read from JSON shows its round and points as ints
##   A-NET-1   a join that fails (the connection's timeout) returns its failure instead of waiting for ever
##   tools/godot/gd.sh tests/audit_test.gd

const DIR := "user://audit_test/"

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	_saves()
	_pass_claims()
	_championship()
	await _failed_join()
	print("%d failed" % failures)
	get_tree().quit(1 if failures > 0 else 0)

func _saves() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var p := DIR + "save.json"
	JsonFile.remove(p)
	JsonFile.write(p, {"coins": 100})
	JsonFile.write(p, {"coins": 250})
	_ok(JsonFile.read(p).get("coins") == 250.0, "a save reads back")
	# the app killed mid-write: the file cut off
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("{\"coins\": 9")
	f.close()
	_ok(JsonFile.read(p).get("coins") == 100.0, "a save cut off is read from its backup, not as {} (got %s)" % str(JsonFile.read(p)))
	# stopped between the two renames: no file, the new one whole as .tmp
	JsonFile.write(p, {"coins": 400})
	DirAccess.rename_absolute(ProjectSettings.globalize_path(p), ProjectSettings.globalize_path(p + ".tmp"))
	_ok(JsonFile.read(p).get("coins") == 400.0, "a save stopped between the renames is read from its .tmp")
	JsonFile.remove(p)
	_ok(JsonFile.read(p).is_empty() and not FileAccess.file_exists(p + ".bak") and not FileAccess.file_exists(p + ".tmp"), "a removed save stays removed, backup included")
	# a file deleted by hand (as the account tests restore theirs) does not come back from its backup
	JsonFile.write(p, {"a": 1})
	JsonFile.write(p, {"a": 2})
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	_ok(JsonFile.read(p).is_empty(), "a save deleted by hand stays deleted")
	JsonFile.remove(p)

func _pass_claims() -> void:
	Progression.dry = true
	Progression.reset_cache()
	var d := Progression.data()
	# a claim as the save gives it back: a JSON number
	d.passClaimed = JSON.parse_string("{\"free\": [1, 2], \"premium\": []}")
	_ok(Progression.pass_claimed(1, false) and Progression.pass_claimed(2, false) and not Progression.pass_claimed(3, false), "claimed tiers read from JSON stay claimed")
	d.passXp = 1000000
	_ok(not Progression.pass_claimable(1, false) and Progression.claim_pass(1, false).is_empty(), "a tier claimed before a restart can't be claimed again")
	Progression.reset_cache()

func _championship() -> void:
	var c := Championship.create(["spa", "monza", "zandvoort"], 3, 5, 3)
	var order := [{"nick": "Max", "carId": null, "classified": true}, {"nick": "Bot", "carId": null, "classified": true}]
	# each round is a new offline room: the same code ("SOLO1") and race id (2: qualifying 1, the race 2)
	var r1 := Championship.begin_round(c)
	Championship.score_race(c, Championship.race_key(c, 2), order, null)
	_ok(int(c.done) == 1, "round 1 scored")
	Championship.score_race(c, Championship.race_key(c, 2), order, null)
	_ok(int(c.done) == 1, "the same race is not scored twice (results built again)")
	var r2 := Championship.begin_round(c)
	Championship.score_race(c, Championship.race_key(c, 2), order, null)
	_ok(r2 != r1 and int(c.done) == 2, "round 2 scored though its room and race id are round 1's (done %s)" % str(c.done))
	var back := Championship.with_ints(JSON.parse_string(JSON.stringify(c)))
	_ok(str(back.done) == "2" and str(back.drivers.Max.points) == "50", "read back from JSON: round and points as ints (%s, %s)" % [str(back.done), str(back.drivers.Max.points)])

func _failed_join() -> void:
	var conn := Connection.new().setup("NOPE1", "Max")
	add_child(conn)
	var st := {"result": null}
	var wait := func() -> void:
		var r: Array = await conn._wait_welcome()
		st.result = r[0]
	wait.call()
	await get_tree().process_frame
	conn.connect_failed.emit("timeout", "Connection timed out.")
	for i in 10:
		await get_tree().process_frame
	_ok(st.result != null and st.result.get("ok") == false and st.result.get("code") == "timeout", "a failed join returns its failure (%s)" % str(st.result))
	conn.queue_free()
