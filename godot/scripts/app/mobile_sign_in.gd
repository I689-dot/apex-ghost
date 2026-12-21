class_name MobileSignIn
extends RefCounted
## The phone's first screen (the splash photo of the approved prototype, 2026-12-20): the game's name, then one tap in:
## as the driver this device already has, with Google Play Games (Android with the plugin: PlayGames) or as a guest (a
## driver name, nothing else). The first accounts' nickname and password behind a small link. The server out of reach:
## a solo-only way in. The same steps and answers as the PC's screen (SocialUI.sign_in_screen); App.show_start decides
## when it shows.

const SHADES := [[[[0.0, 0.8], [0.42, 0.1], [1.0, 0.0]], "up"], [[[0.0, 0.82], [0.42, 0.35], [0.7, 0.0]], "right"]]
const FOCUS := Vector2(0.5, 0.62)
const W := 34.0
## Below this width to height a screen is a squarer one (splash_43).
const SQUARER := 1.6
## The waiting screen's photo (21:9): the car kept in view.
const WAIT_FOCUS := Vector2(0.6, 0.6)

static func build(app: App, on_done: Callable, on_offline: Callable) -> Control:
	var p := MobileKit.page(app)
	MobileStage.show_photo(app, splash(), SHADES, FOCUS)
	MobileKit.pin(p, MobileKit.enter(logo(), "l"), "tl", 3.4, 2.4)
	var err := MobileKit.wrap(MobileKit.text("", 1.4, Color("ffb3ae"), 700), W)
	var offline := _offline(on_offline)
	offline.visible = false
	# what the screen offers now: the ways in, a guest's name, the first accounts' form; one at a time
	var body := MobileKit.slot(p)
	var st := {"page": "ways", "busy": false, "out": false}
	var _self := {}
	# a sign-in, one at a time: `ask` returns the server's answer, {} when the player turned back
	_self.ask = func(ask: Callable) -> void:
		if st.busy:
			return
		st.busy = true
		err.text = I18n.t("Signing in…")
		err.add_theme_color_override("font_color", Color.WHITE)
		var r: Dictionary = await ask.call()
		if not is_instance_valid(p):
			return
		st.busy = false
		err.add_theme_color_override("font_color", Color("ffb3ae"))
		if r.ok:
			err.text = ""
			on_done.call()
			return
		err.text = ErrorText.plain(I18n.t(str(r.error)))
		if r.status == 0:
			st.out = true
			_self.corner.call()
		# the device's driver is not known any more: the other ways in
		if r.get("forgotten", false):
			st.known = false
			_self.open.call("ways")
	_self.open = func(page: String) -> void:
		if st.busy:
			return
		st.page = page
		if _self.has("corner"):
			_self.corner.call()
		MobileKit.refill(body, func(s: Control) -> void:
			var c: Control = {"ways": _ways, "guest": _guest, "account": _account}[page].call(st, _self)
			if page == "ways":
				MobileKit.pin(s, MobileKit.enter(c, "b"), "bl", 3.4, 2.4)
			else:
				# at the top right, clear of a phone's keyboard
				MobileKit.pin(s, MobileKit.enter(c, "r"), "tr", 3.4, 2.4))
	st.known = not Account.device().is_empty()
	_self.open.call("ways")
	MobileKit.pin(p, err, "tl", 3.8, 17.6)
	# (a squarer screen has no room beside the ways in: the note goes over the photo)
	MobileKit.pin(p, offline, "tr" if MobileStore.narrow() else "br", 3.4, 2.4)
	_self.corner = func() -> void: offline.visible = st.out and st.page == "ways"
	# unreachable already? say so at once
	var probe := func() -> void:
		var r: Dictionary = await Account.api("account/me")
		if is_instance_valid(offline) and r.status == 0:
			st.out = true
			_self.corner.call()
	probe.call()
	return p

## The splash photo: a squarer screen (a tablet, 4:3) has its own, framed for it.
static func splash() -> String:
	return "splash_43" if MobileKit.screen.x / MobileKit.screen.y < SQUARER else "splash"

## The game's name, as the prototype wrote it.
static func logo(size: float = 7.4) -> Control:
	var c := MobileKit.vbox(0.0)
	for w: String in ["Grid", "Corsa"]:
		var l := MobileKit.title(w, size)
		l.add_theme_font_override("font", MobileKit.font(900, true, 125))
		c.add_child(l)
	c.add_theme_constant_override("separation", -roundi(MobileKit.r(size * 0.72)))
	return c

## The ways in: the driver this device has, Play Games, a guest; the first is the yellow one.
static func _ways(st: Dictionary, ctl: Dictionary) -> Control:
	var c := MobileKit.vbox(0.9)
	var first := true
	if st.known:
		c.add_child(_way(I18n.t("Continue as {nick}", {"nick": str(Account.device().get("nick", ""))}), first, func() -> void:
			ctl.ask.call(func() -> Dictionary:
				var r: Dictionary = await Account.resume()
				r.forgotten = r.status == 401
				return r)))
		first = false
	if PlayGames.available():
		c.add_child(_way(I18n.t("Continue with Google Play Games"), first, func() -> void:
			ctl.ask.call(func() -> Dictionary:
				var code: String = await PlayGames.auth_code()
				if code == "":
					return {"ok": false, "status": -1, "error": "Google Play Games did not sign you in."}
				return await Account.play_games(code))))
		first = false
	c.add_child(_way(I18n.t("Play as guest"), first, func() -> void: ctl.open.call("guest")))
	var row := MobileKit.hbox(1.6)
	row.add_child(_link(I18n.t("I have a nickname and password"), func() -> void: ctl.open.call("account")))
	row.add_child(MobileKit.text(I18n.t("Race in seconds: no e-mail, no password."), 1.25, Color("dfe2e8")))
	c.add_child(row)
	return c

static func _way(words: String, main: bool, cb: Callable) -> Control:
	if main:
		var go := MobileKit.go_button(words, cb, W, 6.0, 2.5 if words.length() < 22 else 1.8)
		# (the slant leans out to the left of its place)
		var m := MobileKit.pad(go, 0.6, 0.0, 0.6, 0.0)
		m.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		return m
	var b := MobileKit.btn(words, "white", cb, {"w": W, "h": 4.8})
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return b

static func _link(words: String, cb: Callable) -> Control:
	var b := MobileKit.Tap.new(MobileKit.box(Color(0, 0, 0, 0.45), 0.6, Vector2(1.0, 0.0)), MobileKit.text(words, 1.3, Color.WHITE, 700), MobileKit.v(0.0, 3.4))
	b.pressed.connect(cb)
	return b

## A form's window: its title, what it asks, its yellow button, the way back.
static func _form(head: String, parts: Array, words: String, go: Callable, ctl: Dictionary) -> Control:
	var c := MobileKit.vbox(0.8)
	c.add_child(MobileKit.title(head, 2.2))
	for x: Control in parts:
		c.add_child(x)
	var yes := MobileKit.btn(words, "go", go)
	yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.add_child(MobileKit.row([MobileKit.btn(I18n.t("Back"), "dark", func() -> void: ctl.open.call("ways"), {"w": 9.0}), UIW.default_focus(yes)]))
	var p := MobileKit.panel(c, Vector2(1.8, 1.5), Color("1a1c21"), 1.4)
	p.custom_minimum_size.x = MobileKit.r(40.0)
	return p

## A guest: the driver name (empty: the server picks one), a friend's invite code if there is one.
static func _guest(_st: Dictionary, ctl: Dictionary) -> Control:
	var nick := MobileKit.Edit.new(I18n.t("Your driver name (optional)"), 16)
	var invite := MobileKit.Edit.new(I18n.t("A friend's invite code (CG-XXXXX)"), 12)
	invite.text_changed.connect(func(t: String) -> void: invite.text = t.to_upper(); invite.caret_column = invite.text.length())
	var go := func() -> void: ctl.ask.call(func() -> Dictionary: return await Account.guest(nick.text, invite.text))
	nick.text_submitted.connect(func(_t: String) -> void: go.call())
	invite.text_submitted.connect(func(_t: String) -> void: go.call())
	var note := I18n.t("The invite code is optional: you both get coins.") + " " + I18n.t("A guest driver is kept on this device.")
	if PlayGames.available():
		note += " " + I18n.t("Link Google Play Games later in Settings › Account to keep it on any phone.")
	return _form(I18n.t("Play as guest"), [nick, invite, MobileKit.wrap(MobileKit.text(note, 1.25, MobileKit.SOFT))], I18n.t("Start racing"), go, ctl)

## One of the first accounts (a nickname and a password; no new ones are made).
static func _account(_st: Dictionary, ctl: Dictionary) -> Control:
	var nick := MobileKit.Edit.new(I18n.t("Your nickname"), 16)
	var pw := MobileKit.Edit.new(I18n.t("Password"), 72)
	pw.secret = true
	pw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var show := MobileKit.btn(I18n.t("Show"), "dark", Callable(), {"w": 7.0, "size": 1.4, "tip": I18n.t("Show password")})
	show.pressed.connect(func() -> void:
		pw.secret = not pw.secret
		(show.find_children("*", "Label", true, false)[0] as Label).text = I18n.t("Show") if pw.secret else I18n.t("Hide"))
	var go := func() -> void: ctl.ask.call(func() -> Dictionary: return await Account.login(nick.text, pw.text))
	nick.text_submitted.connect(func(_t: String) -> void: pw.grab_focus())
	pw.text_submitted.connect(func(_t: String) -> void: go.call())
	return _form(I18n.t("Nickname and password"), [nick, MobileKit.row([pw, show])], I18n.t("Sign in"), go, ctl)

## The server cannot be reached: the AI can still be raced.
static func _offline(on_offline: Callable) -> Control:
	var c := MobileKit.col([MobileKit.wrap(MobileKit.text(I18n.t("The game server cannot be reached, so you cannot sign in now. You can still race the AI offline."), 1.3, MobileKit.SOFT)),
		MobileKit.btn(I18n.t("Play offline (solo only)"), "white", on_offline)], 0.9)
	var p := MobileKit.panel(c, Vector2(1.5, 1.3), Color(MobileKit.INK, 0.94))
	p.custom_minimum_size.x = MobileKit.r(30.0)
	return p

## A photo of the race with a word of what is going on, while a request runs (signing back in, a room opening).
static func waiting(app: App, words: String) -> void:
	var p := MobileKit.page(app)
	MobileStage.show_photo(app, "signin_wait", SHADES, WAIT_FOCUS)
	MobileKit.pin(p, logo(), "tl", 3.4, 2.4)
	var bar := MobileKit.pips(0, 8, 2.4, 0.8)
	MobileKit.pin(p, MobileKit.enter(MobileKit.col([MobileKit.title(words, 2.4), bar], 0.8), "b"), "bl", 3.4, 3.0)
	# a light running along the pips: the request has no percentage
	var lit := func(k: float) -> void:
		for i in bar.get_child_count():
			(bar.get_child(i) as Control).self_modulate = MobileKit.GO.lerp(Color.WHITE, clampf(absf(i - k) / 2.0, 0.0, 1.0))
	lit.call(0.0)
	var t := bar.create_tween().set_loops()
	t.tween_method(lit, 0.0, 7.0, 0.7).set_trans(Tween.TRANS_SINE)
	t.tween_method(lit, 7.0, 0.0, 0.7).set_trans(Tween.TRANS_SINE)
	app.set_ui(p)
