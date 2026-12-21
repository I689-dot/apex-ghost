class_name MobileFriends
extends RefCounted
## The phone's friends (the look: the approved prototype, 2026-12-20; the PC has SocialUI.friends_panel): race
## invitations first, then requests to answer, then the friends with where each one is (join their lobby, watch their
## race, invite who is in the menu), the requests sent; beside them a room to race in together and your player ID. Drawn
## again every 15 s from the server. Playing offline: the way back to the server.

const REFRESH_S := 15.0
## The dot beside where a friend is: away, in the game, racing.
const AWAY := Color("6c727d")
## The helmets a friend can wear (ui/menu helmet_1 ... helmet_8).
const HELMETS := 8

static func show(app: App) -> void:
	app.screen = "m_friends"
	app.back_to = func() -> void: app.show_menu()
	var p := MobileKit.page(app)
	MobileStage.show_flat(app, I18n.t("Friends").to_upper())
	MobileKit.top_bar(app, p, I18n.t("Friends"), app.back_to)
	if Account.account() == null:
		_offline(app, p)
		app.set_ui(p)
		return
	var list := MobileKit.list([_note(I18n.t("Loading your friends…"))], 0.6)
	var _self := {}
	_self.refresh = func() -> void:
		var got: Dictionary = await Account.friends_and_invites()
		if is_instance_valid(list):
			fill(app, list, got, _self.refresh)
	MobileKit.inset(p, MobileKit.enter(list, "l"), MobileKit.PAD, 6.4, MobileKit.PAD + 27.0, 1.4)
	var side := MobileKit.col([_room(app), _id(app, _self.refresh)], 1.0)
	side.custom_minimum_size.x = MobileKit.r(26.0)
	(side.get_child(0) as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	MobileKit.inset(p, MobileKit.enter(side, "r", 0.04), MobileKit.screen.x - MobileKit.PAD - 26.0, 6.4, MobileKit.PAD, 1.4)
	var timer := Timer.new()
	timer.wait_time = REFRESH_S
	timer.autostart = true
	timer.timeout.connect(_self.refresh)
	p.add_child(timer)
	app.set_ui(p)
	_self.refresh.call()

static func _offline(app: App, p: Control) -> void:
	var c := MobileKit.col([MobileKit.title(I18n.t("You are playing offline"), 2.6), MobileKit.wrap(MobileKit.text(I18n.t("Friends, invitations and online rooms need the game server."), 1.5, MobileKit.SOFT), 38.0)], 0.9)
	c.add_child(UIW.default_focus(MobileKit.btn(I18n.t("Connect again"), "go", func() -> void: app.offline = false; app.show_start())))
	MobileKit.inset(p, MobileKit.enter(offline_card(MobileKit.panel(c, Vector2(2.2, 2.0))), "in"), MobileKit.PAD, 6.4, MobileKit.PAD, 1.4)

## The pit wall in the rain, empty, `c` over its middle: what needs the server while playing offline (the friends, the
## driver's ranking).
static func offline_card(c: Control) -> Control:
	var mid := CenterContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(c)
	var f := MobileKit.card_face(mid, {"photo": "offline", "focus": Vector2(0.5, 0.45), "shade": [[0.0, 0.5], [0.5, 0.2], [1.0, 0.35]], "pad": Vector2(1.4, 1.4)})
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return f

static func _note(t: String) -> Control:
	return MobileKit.panel(MobileKit.wrap(MobileKit.text(t, 1.45, MobileKit.SOFT)), Vector2(1.4, 1.2))

# ------------------------------------------------------------------ list ---

## Fills the list from what the server said ({friends, invites}: Account.friends_and_invites); the pad's focus and the
## scroll stay where they were.
static func fill(app: App, list: ScrollContainer, got: Dictionary, refresh: Callable) -> void:
	var col := list.get_child(0) as VBoxContainer
	var f := list.get_viewport().gui_get_focus_owner()
	var at := -1
	if f != null and col.is_ancestor_of(f):
		at = col.find_children("*", "Button", true, false).find(f)
	for c in col.get_children():
		col.remove_child(c)
		c.queue_free()
	# race invitations first (the user, 2026-11-24: "allow users to send invitations to races to other friends")
	for inv: Dictionary in got.invites:
		var room := str(inv.room)
		col.add_child(_row(_helmet(str(inv.get("from_id", inv.nick))), str(inv.nick), I18n.t("invites you to race"), MobileKit.GO, [MobileKit.btn(I18n.t("Join"), "go", func() -> void: go(app, room), _size())], true))
	var all := (got.friends as Array).duplicate()
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _rank(a) < _rank(b) or (_rank(a) == _rank(b) and str(a.nick).naturalnocasecmp_to(str(b.nick)) < 0))
	if all.is_empty():
		col.add_child(_none(list))
	for fr: Dictionary in all:
		col.add_child(_friend(app, fr, refresh))
	if at >= 0:
		var all_b := col.find_children("*", "Button", true, false)
		if not all_b.is_empty():
			(all_b[mini(at, all_b.size() - 1)] as Control).grab_focus()

## Requests to answer, then who races, who is in the game, who is away, the requests sent.
static func _rank(f: Dictionary) -> int:
	if f.status == "incoming":
		return 0
	if f.get("presence") != null:
		return 1 if f.presence.state == "racing" else 2
	return 4 if f.status == "outgoing" else 3

static func _size() -> Dictionary:
	return {"h": 3.8, "size": 1.45, "w": 8.6}

## A driver's helmet, always the same one for their id: from its MD5 (stable across runs, never the engine's object
## ids; String.hash() mod 8 is only the sum of the letters: most names fell on the same two helmets).
static func _helmet(id: String) -> Control:
	var h := MobileKit.picture("helmet_%d" % (1 + id.md5_buffer()[0] % HELMETS), 4.2, 4.2)
	h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return h

## No friends yet: two helmets on a bench, the words over the sky; as tall as the list.
static func _none(list: ScrollContainer) -> Control:
	var l := MobileKit.wrap(MobileKit.text(I18n.t("Add them by their driver name, or copy your player ID and send it to them."), 1.45, Color.WHITE, 700))
	var c := MobileKit.col([MobileKit.title(I18n.t("No friends yet"), 2.6), l], 0.4)
	var f := MobileKit.card_face(c, {"photo": "friends_none", "focus": Vector2(0.5, 0.6), "dir": "up", "shade": [[0.0, 0.0], [0.55, 0.0], [0.8, 0.55], [1.0, 0.8]], "pad": Vector2(1.6, 1.4)})
	f.custom_minimum_size.y = maxf(list.size.y, MobileKit.r(MobileKit.screen.y - 7.8))
	return f

static func _row(pic: Control, name: String, words: String, dot: Color, actions: Array, lit: bool = false) -> Control:
	var fg := MobileKit.INK if lit else Color.WHITE
	var mark := MobileKit.panel(null, Vector2.ZERO, dot, 0.5)
	mark.custom_minimum_size = MobileKit.v(0.9, 0.9)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var where := MobileKit.row([mark, MobileKit.trim(MobileKit.text(words, 1.3, Color("4a4e57") if lit else MobileKit.SOFT))], 0.6)
	var who := MobileKit.col([MobileKit.trim(MobileKit.text(name, 1.55, fg, 700)), where], -0.1)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	var p := MobileKit.panel(MobileKit.row([pic, who] + actions, 1.0), Vector2(1.1, 0.4), Color.WHITE if lit else MobileKit.PANEL)
	p.custom_minimum_size.y = MobileKit.r(5.4)
	return p

static func _friend(app: App, f: Dictionary, refresh: Callable) -> Control:
	var p: Variant = f.get("presence")
	var nick := str(f.nick)
	var id := str(f.id)
	var actions: Array = []
	# an answer to the server, then the list again
	var act := func(words: String, kind: String, fn: Callable, opts: Dictionary) -> void:
		var b := MobileKit.btn(words, kind, Callable(), opts)
		b.pressed.connect(func() -> void:
			b.disabled = true
			var r: Dictionary = await fn.call()
			if not r.ok:
				app.toast_error(I18n.t(str(r.error)))
			refresh.call())
		actions.append(b)
	var close := {"icon": "x", "h": 3.8, "w": 4.2}
	if f.status == "incoming":
		act.call(I18n.t("Accept"), "go", Account.accept_friend.bind(id), _size())
		act.call("", "dark", Account.remove_friend.bind(id), close.merged({"tip": I18n.t("Decline")}))
		return _row(_helmet(id), nick, I18n.t("wants to be your friend"), MobileKit.HOT, actions, true)
	if f.status == "outgoing":
		act.call(I18n.t("Cancel"), "dark", Account.remove_friend.bind(id), _size())
		return _row(_helmet(id), nick, I18n.t("Request sent"), AWAY, actions)
	var room: Variant = p.get("room") if p != null else null
	if room != null and p.state == "lobby":
		actions.append(MobileKit.btn(I18n.t("Join"), "white", func() -> void: go(app, str(room)), _size()))
	elif room != null and (p.state == "racing" or p.state == "watching"):
		actions.append(MobileKit.btn(I18n.t("Watch"), "dark", func() -> void: go(app, str(room), true), _size()))
	elif p != null and p.state == "menu":
		actions.append(MobileKit.btn(I18n.t("Invite"), "white", func() -> void: create(app, id, nick), _size()))
	actions.append(MobileKit.square("x", I18n.t("Remove friend"), func() -> void: _remove(app, id, nick, refresh), false, Color(1, 1, 1, 0.0), MobileKit.SOFT))
	var out := _row(_helmet(id), nick, SocialUI.where(p, app) if p != null else I18n.t("Offline") + ago(f.get("lastSeen")),
		AWAY if p == null else (MobileKit.GO if p.state == "racing" else MobileKit.BUY), actions)
	if p == null:
		out.modulate.a = 0.8
	return out

static func ago(last: Variant) -> String:
	var t := SocialUI.ago(last)
	return " · " + t if t != "" else ""

static func _remove(app: App, id: String, nick: String, refresh: Callable) -> void:
	var m := MobileKit.modal(app, I18n.t("Remove {nick}?", {"nick": nick}), Callable(), 42.0, "unfriend")
	var b: VBoxContainer = m.body
	b.add_child(MobileKit.wrap(MobileKit.text(I18n.t("You will no longer see where the other one races. You can add each other again at any time."), 1.45, MobileKit.SOFT)))
	var yes := MobileKit.btn(I18n.t("Remove"), "white", func() -> void:
		m.close.call()
		var r: Dictionary = await Account.remove_friend(id)
		if not r.ok:
			app.toast_error(I18n.t(str(r.error)))
		refresh.call())
	var no := MobileKit.btn(I18n.t("Cancel"), "dark", m.close)
	for x: Control in [no, yes]:
		x.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_child(MobileKit.row([no, yes]))
	UIW.focus_first.call_deferred(b)

# ----------------------------------------------------------------- rooms ---

## Into a friend's room, to race or to watch.
static func go(app: App, room: String, watch: bool = false) -> void:
	MobileSignIn.waiting(app, I18n.t("Joining…"))
	var err := await app.join_code(room, MobileHome.nick(), watch)
	if err != "":
		app.show_menu(err)

## A room of your own; `id`: the friend asked to it once it is open (they see it in their friends for 15 minutes).
static func create(app: App, id: String = "", nick: String = "") -> void:
	MobileSignIn.waiting(app, I18n.t("Opening the room…"))
	var code := await Connection.create_room()
	if code == "":
		app.show_menu(I18n.t(Connection.last_error) if Connection.last_error != "" else JsonHttp.unreachable())
		return
	var err := await app.join(code, MobileHome.nick())
	if err != "":
		app.show_menu(err)
		return
	if id == "":
		return
	var r: Dictionary = await Account.invite_to_race(id, code)
	if r.ok:
		app.toast(I18n.t("{nick} is invited to your room.", {"nick": nick}), 4000.0)
	else:
		app.toast_error(I18n.t(str(r.error)))

## Two cars side by side at night behind it.
static func _room(app: App) -> Control:
	return MobileKit.card_face(MobileKit.col([MobileKit.title(I18n.t("Race with friends"), 2.0),
		MobileKit.wrap(MobileKit.text(I18n.t("Open a private room and invite your friends to it, or share its code."), 1.35, Color("dfe2e8"))),
		MobileKit.gap(), UIW.default_focus(MobileKit.btn(I18n.t("Create room"), "go", func() -> void: create(app)))], 0.6),
		{"photo": "friends_race", "focus": Vector2(0.5, 0.55), "shade": [[0.0, 0.5], [0.22, 0.0], [0.45, 0.0], [0.64, 0.75], [1.0, 0.94]], "pad": Vector2(1.4, 1.3)})

## Your player ID (your driver name: it is unique, friends add each other by it), and adding a friend.
static func _id(app: App, refresh: Callable) -> Control:
	var nick := str(Account.account().user.nick)
	var copy := MobileKit.btn(I18n.t("Copy ID"), "dark", func() -> void: copy_id(app), {"h": 4.2, "size": 1.45})
	var add := MobileKit.btn(I18n.t("Add friend"), "white", func() -> void: _add(app, refresh), {"h": 4.2, "size": 1.45})
	for b: Control in [copy, add]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := MobileKit.row([MobileKit.text(I18n.t("Your player ID"), 1.3, MobileKit.SOFT), MobileKit.trim(MobileKit.text(nick, 1.5, Color.WHITE, 700))], 1.0)
	(head.get_child(1) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return MobileKit.panel(MobileKit.col([head, MobileKit.row([copy, add])], 0.8), Vector2(1.4, 1.1))

static func copy_id(app: App) -> void:
	DisplayServer.clipboard_set(str(Account.account().user.nick))
	app.toast(I18n.t("Player ID copied: a friend adds you with it in Friends."))

## Adding a friend by their driver name.
static func _add(app: App, refresh: Callable) -> void:
	var m := MobileKit.modal(app, I18n.t("Add friend"), Callable(), 44.0, "add friend")
	var b: VBoxContainer = m.body
	var nick := MobileKit.Edit.new(I18n.t("Their driver name"), 16)
	var err := MobileKit.wrap(MobileKit.text("", 1.35, Color("ff8d86"), 700))
	err.visible = false
	var go_ := MobileKit.btn(I18n.t("Send request"), "go", Callable())
	var send := func() -> void:
		go_.disabled = true
		var r: Dictionary = await Account.add_friend(nick.text)
		# (the window closed meanwhile: the audit, A-APP-11)
		if not is_instance_valid(err):
			return
		go_.disabled = false
		if r.ok:
			m.close.call()
			app.toast(I18n.t("Request sent"))
			refresh.call()
		else:
			err.visible = true
			err.text = ErrorText.plain(I18n.t(str(r.error)))
	go_.pressed.connect(send)
	nick.text_submitted.connect(func(_t: String) -> void: send.call())
	for c: Control in [nick, err, go_]:
		b.add_child(c)
	nick.grab_focus.call_deferred()
