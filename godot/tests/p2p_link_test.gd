extends Node
## Races hosted on a device when the link between the two does not come up (the audit, A-NET-9), with the real WebRTC
## library and the server's relay (apps/server/src/signal.ts) played by a small HTTP server in the test, so it needs
## no network: a guest joins (the host's game and the guest's in this one process); a guest that never finishes its
## connection is let go by the host; a guest whose host never answers, or whose link never opens, gets a message and is
## back in the menu's hands; a guest closed in the middle of the handshake stops there. At its end the game closes while
## it hosts: it hung there for ever (a WebRTC connection never freed), so a run that prints "0 failures" and is then
## stopped by its time limit has failed. About a minute (the limits are real time).
##   tools/godot/gd.sh tests/p2p_link_test.gd

## The most a link may take to open (P2p.LINK_S), and a margin (s).
const LINK_S := 20.0
const MARGIN_S := 4.0

var failures := 0
var relay: Relay
var errors := Errors.new()

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

## Every script error of the run.
class Errors:
	extends Logger
	var list: Array = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING and (file.contains("p2p.gd") or code.contains("after await") or rationale.contains("after await") or rationale.contains("null instance")):
			list.append("%s:%d %s %s" % [file.get_file(), line, code, rationale])

## The relay's endpoints over plain HTTP. modes[code]: "" passes the offers to the host's poll; "silent" never answers;
## "deaf" answers itself for a peer that is gone, so the link never opens.
class Relay:
	extends Node
	var modes := {}
	## Called with (code, what) before each answer, what: "offer", "offers", "answer" (the guest's poll).
	var on_request: Callable
	var offers := {} # code -> how many were posted
	var port := 0
	var _tcp := TCPServer.new()
	var _open: Array = [] # {peer, buf}
	var _pending := {} # id -> {code, offer, answer}
	var _n := 0

	func _ready() -> void:
		var err := _tcp.listen(0, "127.0.0.1")
		assert(err == OK)
		port = _tcp.get_local_port()

	func _process(_dt: float) -> void:
		while _tcp.is_connection_available():
			_open.append({"peer": _tcp.take_connection(), "buf": PackedByteArray()})
		for c: Dictionary in _open.duplicate():
			var peer: StreamPeerTCP = c.peer
			if peer.poll() != OK or peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_open.erase(c)
				continue
			if peer.get_available_bytes() > 0:
				# (written back: a packed array read out of a dictionary is a copy)
				var buf: PackedByteArray = c.buf
				buf.append_array(peer.get_data(peer.get_available_bytes())[1])
				c.buf = buf
			var text := (c.buf as PackedByteArray).get_string_from_utf8()
			var head_end := text.find("\r\n\r\n")
			if head_end < 0:
				continue
			var length := 0
			for l: String in text.substr(0, head_end).split("\r\n"):
				if l.to_lower().begins_with("content-length:"):
					length = int(l.get_slice(":", 1))
			if (c.buf as PackedByteArray).size() < head_end + 4 + length:
				continue
			_open.erase(c)
			var line := text.get_slice("\r\n", 0).split(" ")
			_serve(peer, line[0], line[1], text.substr(head_end + 4))

	func _serve(peer: StreamPeerTCP, method: String, path: String, body: String) -> void:
		var parts := path.split("/", false) # api, p2p, code, action, id
		var code := parts[2]
		var action := parts[3] if parts.size() > 3 else ""
		var data: Dictionary = JSON.parse_string(body) if body != "" else {}
		var mode := str(modes.get(code, ""))
		if on_request.is_valid():
			on_request.call(code, action)
		match [method, action]:
			["GET", ""]:
				_reply(peer, 200, {"hosted": true})
			["POST", "host"]:
				_reply(peer, 200, {"ok": true})
			["POST", "offer"]:
				_n += 1
				var id := "g%d" % _n
				offers[code] = int(offers.get(code, 0)) + 1
				_pending[id] = {"code": code, "offer": str(data.sdp), "answer": ""}
				_reply(peer, 200, {"id": id})
				if mode == "deaf":
					_answer_for_nobody(id)
			["GET", "offers"]:
				var list: Array = []
				for id: String in _pending:
					var p: Dictionary = _pending[id]
					if p.code == code and p.answer == "" and mode == "":
						list.append({"id": id, "sdp": p.offer})
				_reply(peer, 200, {"offers": list})
			["POST", "answer"]:
				_pending[data.id].answer = str(data.sdp)
				_reply(peer, 200, {"ok": true})
			["GET", "answer"]:
				var p: Dictionary = _pending.get(parts[4], {})
				if p.is_empty():
					_reply(peer, 404, {})
				elif p.answer == "":
					_reply(peer, 204, {})
				else:
					_reply(peer, 200, {"sdp": p.answer})
			_:
				_reply(peer, 404, {})

	## A whole answer with no address to reach it at, its peer closed.
	func _answer_for_nobody(id: String) -> void:
		var hs := P2p.Handshake.new()
		var _err := hs.pc.set_remote_description("offer", _pending[id].offer)
		var sdp := await hs.complete()
		hs.pc.close()
		_pending[id].answer = "\r\n".join(Array(sdp.split("\r\n")).filter(func(l: String) -> bool: return not l.begins_with("a=candidate")))

	func _reply(peer: StreamPeerTCP, status: int, data: Dictionary) -> void:
		var body := JSON.stringify(data) if status != 204 else ""
		var _err := peer.put_data(("HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [status, body.length(), body]).to_utf8_buffer())
		peer.disconnect_from_host()

func _ready() -> void:
	_run.call_deferred()

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _guest(code: String, nick: String) -> Connection:
	P2p._known[code] = true
	var c := Connection.new().setup(code, nick)
	add_child(c)
	return c

## Joins and reports through `out`: {result, s}.
func _join(c: Connection, out: Dictionary) -> void:
	var t0 := Time.get_ticks_msec()
	out.result = await c.connect_to_room()
	out.s = (Time.get_ticks_msec() - t0) / 1000.0

func _run() -> void:
	OS.add_logger(errors)
	relay = Relay.new()
	add_child(relay)
	Config.SERVER_URL = "http://127.0.0.1:%d" % relay.port

	# a guest joins: the whole path, the room in this game
	var r := await P2p.host_race()
	var code := str(r.get("code", ""))
	_ok(code != "", "a race is hosted on this device (%s)" % [r])
	if code == "":
		get_tree().quit(1)
		return
	var host := Connection.new().setup(code, "Host")
	add_child(host)
	await host.connect_to_room()
	# the guest is in this game too: without this its Connection would take the host's way in (the room itself, and the
	# host's session)
	LocalRoom.hosted_code = ""
	Settings.set_session(code, null)
	var guest := _guest(code, "Guest")
	var fatal: Array = []
	guest.message.connect(func(m: Dictionary) -> void: if m.t == "error" and m.get("fatal", false): fatal.append(m))
	var g := {}
	await _join(guest, g)
	_ok(g.result.ok and LocalRoom.room.players.size() == 2, "a guest joins it over WebRTC in %.1f s: %d drivers" % [g.s, LocalRoom.room.players.size()])
	_ok(P2p.instance._peers.size() == 1, "the host holds one link (%d)" % P2p.instance._peers.size())

	# at once, as none needs another: 1. a guest that asks, gets its answer and never connects (its app closed)
	var ghost := P2p.Handshake.new()
	var ghost_dc := ghost.pc.create_data_channel("race", {"ordered": true})
	_ok(ghost_dc != null and ghost.pc.create_offer() == OK, "a guest's offer, whose app then closes")
	var ghost_sdp := await ghost.complete()
	ghost.pc.close()
	await JsonHttp.request(P2p._api(code, "/offer"), {"sdp": ghost_sdp})
	var t_ghost := Time.get_ticks_msec()
	# 2. a guest whose host never answers (its code still listed)
	relay.modes["SILNT"] = "silent"
	var silent := _guest("SILNT", "Two")
	var s2 := {}
	_join(silent, s2)
	# 3. a guest that is answered by a device it cannot reach
	relay.modes["DEAFF"] = "deaf"
	var deaf := _guest("DEAFF", "Three")
	var s3 := {}
	_join(deaf, s3)
	# 4. a guest that gives up while its offer is being made, and one while the answer is on its way
	var early := P2p.P2pSocket.new("EARLY")
	await get_tree().process_frame
	await get_tree().process_frame
	early.close()
	relay.modes["LATEE"] = "deaf"
	var late := P2p.P2pSocket.new("LATEE")
	relay.on_request = func(c: String, action: String) -> void:
		if c == "LATEE" and action == "answer":
			late.close()
	# 5. a guest let go while the socket is still at work (Connection drops its last reference)
	relay.modes["DROPD"] = "silent"
	var dropped := _guest("DROPD", "Four")
	_join(dropped, {})
	get_tree().create_timer(1.0).timeout.connect(dropped.close_connection)

	while P2p.instance._peers.size() < 2 and Time.get_ticks_msec() - t_ghost < 10000:
		await get_tree().process_frame
	_ok(P2p.instance._peers.size() == 2, "the host answers the guest whose app closed (%d links)" % P2p.instance._peers.size())
	t_ghost = Time.get_ticks_msec()
	while (P2p.instance._peers.size() > 1 or not s2.has("s") or not s3.has("s")) and Time.get_ticks_msec() - t_ghost < (LINK_S + MARGIN_S) * 1000.0:
		await get_tree().process_frame
	_ok(P2p.instance._peers.size() == 1, "and lets it go: %d link(s) %.1f s later" % [P2p.instance._peers.size(), (Time.get_ticks_msec() - t_ghost) / 1000.0])
	_ok(guest.state == "open" and LocalRoom.room.players.size() == 2, "the guest that is racing stays")
	for s: Array in [["the host never answers", s2, silent], ["the link never opens", s3, deaf]]:
		var out: Dictionary = s[1]
		var msg := str(out.get("result", {}).get("message", ""))
		_ok(out.has("s") and not out.result.ok and msg.contains("device hosting"), "%s: told so after %.1f s: \"%s\"" % [s[0], out.get("s", -1.0), msg])
		_ok((s[2] as Connection).state == "closed", "and the connection is closed, no more tries")
	_ok(int(relay.offers.get("EARLY", 0)) == 0, "a guest gone while making its offer sends none (%d sent)" % int(relay.offers.get("EARLY", 0)))
	_ok(late.ready_state == 3 and early.ready_state == 3, "the sockets closed early stay closed")

	# the link of a guest in the race breaks and never opens again: it is told, not left "reconnecting" for ever
	relay.modes[code] = "deaf"
	var t_lost := Time.get_ticks_msec()
	P2p.instance._peers[0].pc.close()
	var limit := Const.RECONNECT_GRACE_MS + (LINK_S + MARGIN_S) * 1000.0
	while fatal.is_empty() and Time.get_ticks_msec() - t_lost < limit:
		await get_tree().process_frame
	_ok(not fatal.is_empty() and str(fatal[0].message).contains("device hosting") and guest.state == "closed",
		"a link lost in the race that never comes back: \"%s\" after %.0f s (%s)" % [fatal[0].message if not fatal.is_empty() else "nothing", (Time.get_ticks_msec() - t_lost) / 1000.0, guest.state])

	P2p.stop_hosting()
	_ok(P2p.instance == null, "the race is no longer hosted")
	# closed in the middle of it all: hosting, a guest linked, another still asking
	code = str((await P2p.host_race()).get("code", ""))
	var last := _guest(code, "Last")
	LocalRoom.hosted_code = ""
	var l := {}
	await _join(last, l)
	_ok(l.result.ok and P2p.instance._peers.size() == 1, "hosted again, a guest joins")
	_join(_guest(code, "Asking"), {})
	await _wait(0.5)
	_ok(errors.list.is_empty(), "no script error in all that (%d: %s)" % [errors.list.size(), errors.list.slice(0, 4)])
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
