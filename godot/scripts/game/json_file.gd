class_name JsonFile
## A dictionary kept as a JSON file (the player's saves under user://), written atomically: the new text goes to
## <path>.tmp, the previous file is kept as <path>.bak, then the new one is renamed into place. A write cut off (the
## app killed, the power gone, a full disk) leaves the previous save whole, and a file that does not parse is read
## from its backup. (Until 2026-12-08 it was written in place: a cut-off file read as {}, which reset the career, the
## progression, the settings and the device key: the audit, A-SAVE-1.)

## Tests: how many more files are written before the app counts as killed (every later write is dropped); -1: no limit.
static var writes_left := -1

## The file's dictionary; {} when it is missing or holds something else. A file that does not parse (cut off) is read
## from its backup; a missing one from a whole .tmp (the app stopped between write's two renames). A file deleted on
## purpose stays deleted (remove takes the backup with it; a test that deletes only the file does not get it back).
static func read(path: String) -> Dictionary:
	var v: Variant = _parse(path)
	if v == null:
		v = _parse(path + ".bak") if FileAccess.file_exists(path) else _parse(path + ".tmp")
	return v if v != null else {}

static func _parse(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else null

static func write(path: String, d: Dictionary) -> void:
	if writes_left == 0:
		return
	writes_left = maxi(-1, writes_left - 1)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	var ok := f.store_string(JSON.stringify(d))
	f.close()
	# a write that failed (a full disk) leaves the save as it was
	var err := OK
	if not ok:
		err = DirAccess.remove_absolute(_abs(tmp))
		push_warning("[save] %s not written (disk full?)" % path)
		return
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak"):
			err = DirAccess.remove_absolute(_abs(path + ".bak"))
		err = DirAccess.rename_absolute(_abs(path), _abs(path + ".bak"))
	err = DirAccess.rename_absolute(_abs(tmp), _abs(path))
	if err != OK:
		push_warning("[save] %s not moved into place: %s" % [path, error_string(err)])

## Deletes the file with its backup (a deleted save must not come back from it).
static func remove(path: String) -> void:
	for p: String in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(p) and DirAccess.remove_absolute(_abs(p)) != OK:
			push_warning("[save] %s not deleted" % p)

static func _abs(path: String) -> String:
	return ProjectSettings.globalize_path(path)
