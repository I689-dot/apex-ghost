class_name ReplayLog
extends RefCounted
## The replays of your finished sessions (the user, 2026-12-22: "a log with all your games and you can watch your
## replays"; Gran Turismo's library: a list, play, favourite, delete). Each is the session's Replay as it was recorded
## (its last Replay.MAX_SECONDS: the recording is not changed for it) in a file of its own, user://replays/<id>.rpl:
## a small JSON head (the race, the room's drivers, who you were) and every sample's floats, zstd-compressed. The list
## is user://replays/index.json (JsonFile), newest first. The oldest replays go beyond KEEP_LAST or MAX_BYTES; kept
## ones (the star) stay.
##
## The end of a race on a phone must not wait for it: the samples are packed into one array on the main thread (one
## copy each, a few ms) and compressed and written by a worker thread; the list is written at once (its entry without
## a file is dropped when the list is read, should the app be killed meanwhile).

const DIR := "user://replays"
const INDEX := "user://replays/index.json"
const MAGIC := "GCRP"
## The file's layout; a later one keeps reading this one.
const VERSION := 1
## Replays not kept: the newest this many, and at most this many bytes of them (a 12-car race's 6 minutes are about
## 3.2 MB, exact floats: tests/replay_log_test.gd).
const KEEP_LAST := 25
const MAX_BYTES := 80 * 1024 * 1024
## Fewer samples than this (2 s) is not a replay worth keeping (as RaceSession.open_replay asks for).
const MIN_FRAMES := 40

## The writes not finished yet (WorkerThreadPool task ids).
static var _tasks: Array[int] = []

# ------------------------------------------------------------------ list ---

## The saved replays, newest first: {id, at (unix s), trackId, carId, kind, position (0: none), field, bestLapMs
## (null: none), rivals (the other drivers by result), kept, bytes, ms (length)}.
static func entries() -> Array:
	flush()
	var d := JsonFile.read(INDEX)
	var out: Array = []
	for e: Variant in d.get("list", []):
		if e is Dictionary and FileAccess.file_exists(_path(str(e.get("id", "")))):
			out.append(e)
	return out

static func entry(id: String) -> Dictionary:
	for e: Dictionary in entries():
		if str(e.id) == id:
			return e
	return {}

## Whether the list names it (a save still being written included: nothing waits for it).
static func listed(id: String) -> bool:
	return id != "" and _list().any(func(e: Dictionary) -> bool: return str(e.id) == id)

## Whether it is kept (the star), without waiting for a save being written.
static func is_kept(id: String) -> bool:
	return _list().any(func(e: Dictionary) -> bool: return str(e.id) == id and bool(e.get("kept", false)))

static func set_kept(id: String, on: bool) -> void:
	var list := _list()
	for e: Dictionary in list:
		if str(e.id) == id:
			e.kept = on
	_write(list)
	if not on:
		_trim()

static func remove(id: String) -> void:
	var list := _list().filter(func(e: Dictionary) -> bool: return str(e.id) != id)
	_write(list)
	_delete_file(id)

## The list as saved (entries whose write is still running included).
static func _list() -> Array:
	return (JsonFile.read(INDEX).get("list", []) as Array).filter(func(e: Variant) -> bool: return e is Dictionary)

static func _write(list: Array) -> void:
	_make_dir()
	JsonFile.write(INDEX, {"v": VERSION, "list": list})

static func _make_dir() -> void:
	if DirAccess.make_dir_recursive_absolute(DIR) != OK:
		push_warning("[replays] %s not made" % DIR)

static func _path(id: String) -> String:
	return "%s/%s.rpl" % [DIR, id]

static func _delete_file(id: String) -> void:
	for p: String in [_path(id), _path(id) + ".tmp"]:
		if FileAccess.file_exists(p) and DirAccess.remove_absolute(ProjectSettings.globalize_path(p)) != OK:
			push_warning("[replays] %s not deleted" % p)

## The oldest replays not kept beyond KEEP_LAST or MAX_BYTES go, and files the list no longer names.
static func _trim() -> void:
	var list := _list()
	var keep: Array = []
	var n := 0
	var bytes := 0
	var gone: Array = []
	for e: Dictionary in list:
		if bool(e.get("kept", false)):
			keep.append(e)
			continue
		n += 1
		bytes += int(e.get("bytes", 0))
		if n > KEEP_LAST or bytes > MAX_BYTES:
			gone.append(str(e.id))
		else:
			keep.append(e)
	if not gone.is_empty():
		_write(keep)
		for id: String in gone:
			_delete_file(id)
	# files left by a list written without them (the app killed between the two)
	var named := {}
	for e: Dictionary in keep:
		named[str(e.id) + ".rpl"] = true
	if not _tasks.is_empty():
		return
	for f: String in DirAccess.get_files_at(DIR):
		if (f.ends_with(".rpl") and not named.has(f)) or f.ends_with(".rpl.tmp"):
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR + "/" + f)) != OK:
				push_warning("[replays] %s not deleted" % f)

# ------------------------------------------------------------------ save ---

## Saves a finished session's replay; returns its id ("" when there is nothing to save). head: {race, room, me,
## myLivery, raceMs0 (the race's clock at the first sample)}; info: the list's facts (trackId, carId, kind, position,
## field, bestLapMs, rivals).
static func save(rp: Replay, head: Dictionary, info: Dictionary) -> String:
	if rp == null or rp.size() < MIN_FRAMES or rp.ids.is_empty():
		return ""
	var per := 1 + rp.ids.size() * Replay.STRIDE
	var floats := PackedFloat32Array()
	for f: PackedFloat32Array in rp.frames:
		if f.size() != per:
			return ""
		floats.append_array(f)
	var h := head.duplicate()
	h.merge({"v": VERSION, "ids": rp.ids.duplicate(), "hz": Replay.HZ, "stride": Replay.STRIDE, "frames": rp.size()}, true)
	var at := int(Time.get_unix_time_from_system())
	var id := "%s-%04d" % [Time.get_datetime_string_from_unix_time(at).replace(":", "").replace("-", "").replace("T", "-"), randi() % 10000]
	var e := info.duplicate()
	e.merge({"id": id, "at": at, "kept": false, "ms": roundi(rp.duration_ms())}, true)
	var raw := floats.to_byte_array()
	# (the file's size is known once it is compressed: the list's entry carries an estimate until then)
	e.bytes = raw.size() >> 1
	var list := _list()
	list.push_front(e)
	_write(list)
	var path := _path(id)
	var head_bytes := JSON.stringify(h).to_utf8_buffer()
	var count := rp.size()
	_tasks.append(WorkerThreadPool.add_task(func() -> void: _write_file(path, head_bytes, raw, count, per), false, "replay save"))
	_trim()
	return id

## (worker thread) The file: magic, version, the head's length and JSON, the samples' raw size, their count and
## floats each, then the compressed floats; written beside and renamed into place.
static func _write_file(path: String, head: PackedByteArray, raw: PackedByteArray, frames: int, per: int) -> void:
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	var ok := f.store_buffer(MAGIC.to_ascii_buffer()) and f.store_32(VERSION) and f.store_32(head.size()) and f.store_buffer(head) \
		and f.store_32(raw.size()) and f.store_32(frames) and f.store_32(per) and f.store_buffer(packed)
	f.close()
	var tmp := ProjectSettings.globalize_path(path + ".tmp")
	# (a full disk: no replay, nothing half written left)
	var err := DirAccess.rename_absolute(tmp, ProjectSettings.globalize_path(path)) if ok else DirAccess.remove_absolute(tmp)
	if err != OK or not ok:
		push_warning("[replays] %s not written" % path)

## Waits for the writes still running, then sets each new entry's real size (a test; the list's screen before it
## reads the files).
static func flush() -> void:
	if _tasks.is_empty():
		return
	for t: int in _tasks:
		if WorkerThreadPool.wait_for_task_completion(t) != OK:
			push_warning("[replays] a save was lost")
	_tasks.clear()
	var list := _list()
	var changed := false
	for e: Dictionary in list:
		var p := _path(str(e.id))
		if FileAccess.file_exists(p):
			var n := FileAccess.get_file_as_bytes(p).size()
			if n != int(e.get("bytes", 0)):
				e.bytes = n
				changed = true
	if changed:
		_write(list)
	_trim()

# ------------------------------------------------------------------ load ---

## A saved replay: its head ({race, room, me, myLivery, raceMs0, ids...}) and its Replay under "replay"; {} when the
## file is missing or not one of ours.
static func load_replay(id: String) -> Dictionary:
	flush()
	var f := FileAccess.open(_path(id), FileAccess.READ)
	if f == null or f.get_length() < 24:
		return {}
	if f.get_buffer(4).get_string_from_ascii() != MAGIC:
		return {}
	var version := f.get_32()
	if version < 1 or version > VERSION:
		return {}
	var head: Variant = JSON.parse_string(f.get_buffer(f.get_32()).get_string_from_utf8())
	if not (head is Dictionary):
		return {}
	var raw_size := f.get_32()
	var frames := f.get_32()
	var per := f.get_32()
	var packed := f.get_buffer(f.get_length() - f.get_position())
	f.close()
	var raw := packed.decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	var ids: Array = head.get("ids", [])
	if raw.size() != raw_size or per != 1 + ids.size() * Replay.STRIDE or raw_size != frames * per * 4:
		return {}
	var floats := raw.to_float32_array()
	var rp := Replay.new()
	rp.clear(ids)
	for i in frames:
		rp.frames.append(floats.slice(i * per, (i + 1) * per))
	var out: Dictionary = head
	out.replay = rp
	return out
