class_name P2p
extends Node
## Races hosted on a device (port of net/p2p.ts): a phone at a friend's house, a laptop at a LAN. The host's game runs the
## room itself, as offline play does (RoomCore), and the other players connect straight to it over WebRTC data channels
## (the godotengine/webrtc-native extension in addons/webrtc_native). The game server only relays each connection's offer and
## answer once (apps/server/src/signal.ts); on one Wi-Fi network the race then stays on it (direct host candidates), the
## host at no latency at all, as in a LAN game. One reliable, ordered channel per player. Web guests and hosts interoperate.

const ICE := {"iceServers": [{"urls": ["stun:stun.l.google.com:19302"]}]}
## The most a link may take to open (s), on both sides: a guest that went away after its offer, or one this device cannot
## be reached by, was polled for ever (the audit, A-NET-9). The slowest one that works takes about 9: two gatherings of
## 3 s, the relay's polls, the connection.
const LINK_S := 20.0

static var instance: P2p = null
static var _known := {}

var code := ""
## {pc: WebRTCPeerConnection, dc: WebRTCDataChannel (null until the guest's comes), conn: RoomConn, id: String,
## since: when its offer came (ms), open: it has been a link}
var _peers: Array = []
var _seen := {}
var _poll_in := 0.0
var _hosting := false

static func available() -> bool:
	return ClassDB.can_instantiate("WebRTCPeerConnection")

static func _api(c: String, path: String = "") -> String:
	return "%s/api/p2p/%s%s" % [Config.SERVER_URL, c, path]

static func is_known(c: String) -> bool:
	return _known.has(c)

## Is this room code a race hosted on a device right now?
static func is_p2p_code(c: String) -> bool:
	var r := await JsonHttp.request(_api(c))
	var yes: bool = r.status == 200 and r.data.get("hosted", false) == true
	if yes:
		_known[c] = true
	return yes

## A peer connection whose session description comes complete: its ICE candidates are gathered (at most 3 s) and written
## into it, so one offer / answer carries everything (the server relays each only once). {pc, sdp}
class Handshake:
	extends RefCounted
	var pc: WebRTCPeerConnection
	var type := ""
	var sdp := ""
	var candidates: Array = []
	var created := false

	func _init() -> void:
		pc = WebRTCPeerConnection.new()
		pc.initialize(P2p.ICE)
		# (methods, not lambdas: a lambda here holds this object, which holds the connection that holds the lambda:
		# neither was ever freed, and the game hung when it was closed after a race hosted on a device)
		var err := pc.session_description_created.connect(_on_description)
		err = pc.ice_candidate_created.connect(_on_candidate)
		if err != OK:
			push_warning("[p2p] handshake signals: %s" % error_string(err))

	func _on_description(t: String, s: String) -> void:
		type = t
		sdp = s
		pc.set_local_description(t, s)
		created = true

	func _on_candidate(_media: String, _index: int, name: String) -> void:
		candidates.append("a=%s" % name)

	## Waits for the local description and the candidates; `created` is still false when there is none.
	func complete() -> String:
		var tree := Engine.get_main_loop() as SceneTree
		var t0 := Time.get_ticks_msec()
		while not created and Time.get_ticks_msec() - t0 < 5000:
			pc.poll()
			await tree.process_frame
		t0 = Time.get_ticks_msec()
		while pc.get_gathering_state() != WebRTCPeerConnection.GATHERING_STATE_COMPLETE and Time.get_ticks_msec() - t0 < 3000:
			pc.poll()
			await tree.process_frame
		pc.poll()
		var lines := sdp.rstrip("\r\n")
		for c: String in candidates:
			lines += "\r\n" + c
		return lines + "\r\na=end-of-candidates\r\n"

## Hosts a race on this device: the room here, a code the other players join with. Returns {code} or {error}.
static func host_race() -> Dictionary:
	stop_hosting()
	if not available():
		return {"error": I18n.t("WebRTC is not available on this device.")}
	var c := ""
	for i in Const.ROOM_CODE_LENGTH:
		c += Const.ROOM_CODE_ALPHABET[randi() % Const.ROOM_CODE_ALPHABET.length()]
	var r := await JsonHttp.request(_api(c, "/host"), {})
	if r.status != 200:
		return {"error": I18n.t("Cannot reach the game server to share the code. Check your connection.")}
	LocalRoom.create(c)
	var h := P2p.new()
	h.code = c
	h._hosting = true
	instance = h
	(Engine.get_main_loop() as SceneTree).root.add_child(h)
	return {"code": c}

static func stop_hosting() -> void:
	if instance != null:
		instance._shutdown()
		instance.queue_free()
		instance = null

func _shutdown() -> void:
	_hosting = false
	for p: Dictionary in _peers.duplicate():
		_drop(p)

## A guest's link is over: out of the room (if it got that far), closed and forgotten.
func _drop(peer: Dictionary) -> void:
	_peers.erase(peer)
	var pc: WebRTCPeerConnection = peer.pc
	pc.close()
	if LocalRoom.room != null:
		LocalRoom.room.on_close(peer.conn)
	# (the room's way to send and the connection's signal hold this dictionary, which holds both: emptied, or the
	# connection is never freed, and a game with one left does not close)
	(peer.conn as RoomConn).on_send = Callable()
	peer.clear()

## The game closed while it hosts: the links go with it (see _drop).
func _exit_tree() -> void:
	_shutdown()

func _process(dt: float) -> void:
	if not _hosting:
		return
	var gone: Array = []
	for peer: Dictionary in _peers:
		var pc: WebRTCPeerConnection = peer.pc
		pc.poll()
		var dc: WebRTCDataChannel = peer.dc
		var st := dc.get_ready_state() if dc != null else WebRTCDataChannel.STATE_CONNECTING
		if st == WebRTCDataChannel.STATE_OPEN:
			peer.open = true
			while dc.get_available_packet_count() > 0:
				var pkt := dc.get_packet()
				var data: Variant = pkt.get_string_from_utf8() if dc.was_string_packet() else pkt
				# keepalive: answered here, as the server's edge answers it online
				if typeof(data) == TYPE_STRING and data == "ka":
					dc.write_mode = WebRTCDataChannel.WRITE_MODE_TEXT
					dc.put_packet("ka".to_utf8_buffer())
				elif LocalRoom.room != null:
					LocalRoom.room.on_message(peer.conn, data)
		elif st == WebRTCDataChannel.STATE_CLOSED:
			gone.append(peer)
		elif not peer.open and (Time.get_ticks_msec() - int(peer.since) > LINK_S * 1000.0 or pc.get_connection_state() == WebRTCPeerConnection.STATE_FAILED):
			# it never opened (a guest whose link works asks again by itself: Connection)
			gone.append(peer)
	for g: Dictionary in gone:
		_drop(g)
	# the server's relay: guests' offers are answered (every poll also keeps the code listed)
	_poll_in -= dt
	if _poll_in <= 0.0:
		_poll_in = 1.0
		_poll_offers()

func _poll_offers() -> void:
	var r := await JsonHttp.request(_api(code, "/offers"))
	if not _hosting or r.status != 200:
		return
	for o: Dictionary in r.data.get("offers", []):
		if not _seen.has(o.id):
			_seen[o.id] = true
			_accept(o.id, o.sdp)

## A guest's offer: answered, and its data channel becomes a connection to the room here.
func _accept(id: String, sdp: String) -> void:
	var hs := Handshake.new()
	var peer := {"pc": hs.pc, "dc": null, "id": id, "since": Time.get_ticks_msec(), "open": false}
	peer.conn = RoomConn.new("p2p-" + id, func(data: Variant) -> void:
		var dc: WebRTCDataChannel = peer.dc
		if dc != null and dc.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
			if typeof(data) == TYPE_STRING:
				dc.write_mode = WebRTCDataChannel.WRITE_MODE_TEXT
				dc.put_packet((data as String).to_utf8_buffer())
			else:
				dc.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
				dc.put_packet(data), func(_c: int, _r: String) -> void: hs.pc.close())
	_peers.append(peer)
	hs.pc.data_channel_received.connect(func(ch: WebRTCDataChannel) -> void: peer.dc = ch, CONNECT_ONE_SHOT)
	hs.pc.set_remote_description("offer", sdp)
	var answer := await hs.complete()
	# (no answer to an offer that was none, nor for a link dropped meanwhile)
	if not _hosting or not hs.created or not _peers.has(peer):
		return
	await JsonHttp.request(_api(code, "/answer"), {"id": id, "sdp": answer})

## A WebSocket look-alike over a data channel to the device hosting the race (the guest's side): the same interface as
## LocalRoom.LocalSocket, which Connection uses for offline rooms.
class P2pSocket:
	extends RefCounted
	const OPEN := 1
	var ready_state := 0
	var on_message: Callable
	var on_open: Callable
	var on_close: Callable
	var _pc: WebRTCPeerConnection = null
	var _dc: WebRTCDataChannel = null
	var _opened := false
	var _since := Time.get_ticks_msec()
	## What the player is told when this link does not open: what it was waiting for last (an English text for I18n.t).
	var problem := "Cannot reach the game server. Check your connection."

	func _init(room_code: String) -> void:
		P2pSocket._connect.call_deferred(self, room_code)

	## (static, the socket its argument: Connection lets go of a socket it closes, and the call waiting here was cut off
	## with an error. Closed meanwhile, `_pc` is null: looked at after every wait.)
	static func _connect(s: P2pSocket, room_code: String) -> void:
		if s.ready_state == 3:
			return
		if not P2p.available():
			s._shut()
			return
		var hs := P2p.Handshake.new()
		s._pc = hs.pc
		s._dc = hs.pc.create_data_channel("race", {"ordered": true})
		hs.pc.create_offer()
		var offer := await hs.complete()
		if s.ready_state == 3:
			return
		var r := await JsonHttp.request(P2p._api(room_code, "/offer"), {"sdp": offer})
		if s.ready_state == 3:
			return
		if r.status != 200:
			if r.sent:
				s.problem = "The device hosting this race is gone: the race was closed, or that device is offline."
			s._shut()
			return
		s.problem = "The device hosting this race does not answer. Check that the game is open on it, then join again."
		var id := str(r.data.get("id", ""))
		# (until poll's LINK_S shuts the socket)
		while true:
			await (Engine.get_main_loop() as SceneTree).create_timer(0.5).timeout
			if s.ready_state == 3:
				return
			var a := await JsonHttp.request(P2p._api(room_code, "/answer/" + id))
			if s.ready_state == 3:
				return
			if a.status == 204:
				continue
			if a.status != 200:
				s._shut()
				return
			s.problem = "No connection to the device hosting this race. Join the same Wi-Fi as that device, then try again."
			s._pc.set_remote_description("answer", str(a.data.get("sdp", "")))
			return

	## Called every frame by Connection.
	func poll() -> void:
		if _pc == null or _dc == null:
			return
		_pc.poll()
		var st := _dc.get_ready_state()
		if st == WebRTCDataChannel.STATE_OPEN and not _opened:
			_opened = true
			ready_state = 1
			if on_open.is_valid():
				on_open.call()
		while _opened and _dc.get_ready_state() == WebRTCDataChannel.STATE_OPEN and _dc.get_available_packet_count() > 0:
			var pkt := _dc.get_packet()
			if on_message.is_valid():
				on_message.call(pkt.get_string_from_utf8() if _dc.was_string_packet() else pkt)
		if _dc != null and _dc.get_ready_state() == WebRTCDataChannel.STATE_CLOSED and _opened:
			_shut()
		if _pc != null and _pc.get_connection_state() == WebRTCPeerConnection.STATE_FAILED:
			_shut()
		# a link that never opens nor fails: given up, so Connection tries again or tells the player
		if not _opened and ready_state != 3 and Time.get_ticks_msec() - _since > P2p.LINK_S * 1000.0:
			_shut()

	func send(data: Variant) -> void:
		if ready_state != 1 or _dc == null:
			return
		if typeof(data) == TYPE_STRING:
			_dc.write_mode = WebRTCDataChannel.WRITE_MODE_TEXT
			_dc.put_packet((data as String).to_utf8_buffer())
		else:
			_dc.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
			_dc.put_packet(data)

	func close() -> void:
		if _pc != null:
			_pc.close()
			_pc = null
		_dc = null
		_shut()

	func _shut() -> void:
		if ready_state == 3:
			return
		ready_state = 3
		if on_close.is_valid():
			on_close.call()
