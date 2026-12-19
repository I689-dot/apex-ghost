extends SceneTree
## Makes the Credits page's data from assets_credits.md, the document people edit: assets_static/credits.json, which is
## in the export (the .md is not: it also describes the private source models). tests/credits_test.gd fails when the
## two differ. What is taken and what stays out is written at the top of assets_credits.md.
##   tools/godot/gd.sh tests/build_credits.gd

const SOURCE := "res://assets_credits.md"
const OUT := "res://assets_static/credits.json"

func _initialize() -> void:
	var text := json()
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	if f == null:
		push_error("cannot write %s" % OUT)
		quit(1)
		return
	f.store_string(text)
	f.close()
	var d := parse(FileAccess.get_file_as_string(SOURCE))
	print("%s: %d groups, %d notices, %d licence addresses" % [OUT, d.groups.size(), d.notices.size(), d.licences.size()])
	quit(0)

## The file as it should be.
static func json() -> String:
	return JSON.stringify(parse(FileAccess.get_file_as_string(SOURCE)), "\t", false) + "\n"

## {notices: [text], groups: [{title, rows: [{what, source, url, author, licence, file}]}], licences: {name: address}}
## (file: the licence's text, "" when there is none).
static func parse(md: String) -> Dictionary:
	var notices: Array = []
	var groups: Array = []
	var licences := {}
	var title := ""
	var header: Array = []
	for line: String in md.split("\n"):
		if line.begins_with("## "):
			# (the heading without its note in brackets)
			title = line.substr(3).get_slice(" (", 0).strip_edges()
			header = []
		elif title == "Notices" and line.begins_with("- "):
			notices.append(line.substr(2).strip_edges())
		elif not line.begins_with("|"):
			header = []
		elif header.is_empty():
			header = _cells(line)
		elif line.begins_with("|---"):
			pass
		elif header.slice(0, 2) == ["Licence", "Address"]:
			licences[_cells(line)[0]] = _cells(line)[1]
		elif header.slice(0, 4) == ["What", "Source", "Author", "Licence"]:
			var c := _cells(line)
			if c[3].begins_with("user's own"):
				continue
			if groups.is_empty() or groups[-1].title != title:
				groups.append({"title": title, "rows": []})
			groups[-1].rows.append(_row(c))
	return {"notices": notices, "groups": groups, "licences": licences}

static func _cells(line: String) -> Array:
	return Array(line.trim_prefix("|").trim_suffix("|").split("|")).map(func(s: String) -> String: return s.strip_edges())

static func _row(c: Array) -> Dictionary:
	# the source: [name](address); what follows it (a package's name) is for the people who edit the file
	var link := RegEx.create_from_string("\\[([^\\]]+)\\]\\((\\S+)\\)").search(c[1])
	# the licence: its name, and its text's path in backticks
	var file := RegEx.create_from_string("\\s*\\(`([^`]+)`\\)").search(c[3])
	return {
		"what": c[0].replace("`", ""),
		"source": link.get_string(1) if link != null else "",
		"url": link.get_string(2) if link != null else "",
		"author": c[2],
		"licence": c[3].substr(0, file.get_start()) if file != null else c[3],
		"file": "res://" + file.get_string(1) if file != null else "",
	}
