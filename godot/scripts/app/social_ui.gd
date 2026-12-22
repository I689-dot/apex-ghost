class_name SocialUI
extends RefCounted
## The account parts of the menu (port of ui/social.ts): sign in / create an account, the friends list with where each
## friend is, live public sessions, the records and the driver profile.

const COUNTRIES := "GB DE FR IT ES NL BE AT CH PT DK SE NO FI PL CZ HU MC US CA MX BR AR CL CO JP CN KR AU NZ ZA AE SA QA BH IN TH MY SG ID IE IS LU LT LV EE SK SI HR RS RO BG GR TR UA RU UY PE VE EC PY BO CR PA GT CU DO PR MA DZ TN EG NG KE IL PH VN TW HK"

# ----------------------------------------------------------------- sign in ---

## The sign-in screen the game opens on (the user, 2026-11-17: you are signed in before the menu; 2026-11-20: "login
## with google play games or playing as guests, not real accounts"): the logo, then Continue with Google Play Games
## (Android with the plugin: PlayGames) and Play as guest (a driver name, nothing else: the server gives this device a
## key), or Continue as the driver this device already has. An older nickname-and-password account still signs in
## from the small link under them. If the server cannot be reached, a solo-only way in ("Play offline"); if it keeps no
## accounts at all, the game goes straight to the menu (App.show_start).
static func sign_in_screen(app: App, on_done: Callable, on_offline: Callable) -> Control:
	# (a landscape phone is shorter than the card: it scrolls, centred while it fits; 2026-11-21 on a Pixel 10a the
	# Sign in button was off the bottom of the screen)
	var touch := UIKit.touch()
	var vp := app.get_viewport().get_visible_rect().size
	var scroll := ScrollContainer.new()
	UIKit.full(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var root := CenterContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(root)
	# (centred by its expand flags: the scroll gives it its own size, in the UI canvas's units, whenever that is larger)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UIKit.box(Color(UIKit.NAVY_SOLID, 0.94), Color(1, 1, 1, 0.18), 1, 10, Vector2(28, 16) if touch else Vector2(34, 28)))
	card.custom_minimum_size = Vector2(minf(560.0 if touch else 520.0, vp.x - 32.0), 0)
	var body := UIW.vbox(8 if touch else 12)
	var logo := UIW.logo(40 if touch else 52)
	logo.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(logo)
	body.add_child(UIW.hair())
	var offline_box := UIW.vbox(8)
	offline_box.visible = false
	var unreachable := func() -> void: offline_box.visible = true
	var err := UIKit.label("", 15, UIKit.BAD)
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var lead := UIW.muted(I18n.t("Race in seconds: no e-mail, no password."), 15)
	lead.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(lead)
	var ways := UIW.vbox(10)
	body.add_child(ways)
	var buttons: Array[Button] = []
	# one sign-in at a time: every button off while one is asked; r: the server's answer
	var busy := func(on: bool) -> void:
		for b in buttons:
			if is_instance_valid(b):
				b.disabled = on
	var answer := func(r: Dictionary) -> void:
		if r.ok:
			on_done.call()
			return
		err.text = ErrorText.plain(I18n.t(str(r.error)))
		if r.status == 0:
			unreachable.call()
	var tall := func(b: Button) -> Button:
		b.custom_minimum_size = Vector2(0, 56)
		buttons.append(b)
		return b
	# the driver this device already has
	var dev := Account.device()
	if not dev.is_empty():
		var cont := UIKit.button(I18n.t("Continue as {nick}", {"nick": str(dev.get("nick", ""))}).to_upper(), Callable(), true)
		cont.pressed.connect(func() -> void:
			err.text = ""
			busy.call(true)
			var r: Dictionary = await Account.resume()
			if not is_instance_valid(cont):
				return
			busy.call(false)
			if r.status == 401:
				cont.visible = false
			answer.call(r))
		ways.add_child(tall.call(cont))
	if PlayGames.available():
		var pg := UIKit.button(I18n.t("Continue with Google Play Games"), Callable(), dev.is_empty())
		pg.pressed.connect(func() -> void:
			err.text = ""
			busy.call(true)
			var code: String = await PlayGames.auth_code()
			if not is_instance_valid(pg):
				return
			if code == "":
				busy.call(false)
				err.text = I18n.t("Google Play Games did not sign you in.")
				return
			var r: Dictionary = await Account.play_games(code)
			if not is_instance_valid(pg):
				return
			busy.call(false)
			answer.call(r))
		ways.add_child(tall.call(pg))
	# a guest: the driver name (empty: the server picks one), a friend's invite code if there is one
	var guest_box := UIW.vbox(8)
	guest_box.visible = false
	var nick := LineEdit.new()
	nick.max_length = 16
	nick.placeholder_text = I18n.t("Your driver name (optional)")
	guest_box.add_child(UIW.field(I18n.t("Driver name"), nick))
	var invite := LineEdit.new()
	invite.max_length = 12
	invite.placeholder_text = "CG-XXXXX"
	invite.text_changed.connect(func(t: String) -> void: invite.text = t.to_upper(); invite.caret_column = invite.text.length())
	guest_box.add_child(UIW.field(I18n.t("A friend's invite code (optional: you both get coins)"), invite))
	var note := UIW.muted(I18n.t("A guest driver is kept on this device.") + ("  " + I18n.t("Link Google Play Games later in Settings › Account to keep it on any phone.") if PlayGames.available() else ""), 13)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guest_box.add_child(note)
	var start := UIKit.button(I18n.t("Start racing").to_upper(), Callable(), true)
	var go_guest := func() -> void:
		err.text = ""
		busy.call(true)
		var r: Dictionary = await Account.guest(nick.text, invite.text)
		if not is_instance_valid(start):
			return
		busy.call(false)
		answer.call(r)
	start.pressed.connect(go_guest)
	nick.text_submitted.connect(func(_t: String) -> void: go_guest.call())
	guest_box.add_child(tall.call(start))
	var guest := UIKit.button(I18n.t("Play as guest"), Callable(), dev.is_empty() and not PlayGames.available())
	guest.pressed.connect(func() -> void:
		guest.visible = false
		guest_box.visible = true
		if not touch:
			nick.grab_focus())
	ways.add_child(tall.call(guest))
	ways.add_child(guest_box)
	body.add_child(err)
	# an older nickname-and-password account
	var legacy_box := UIW.vbox(8)
	legacy_box.visible = false
	_sign_in_form(legacy_box, on_done, unreachable)
	var legacy := LinkButton.new()
	legacy.text = I18n.t("I have a nickname and password")
	legacy.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	legacy.add_theme_color_override("font_color", UIKit.SOFT)
	legacy.add_theme_font_size_override("font_size", 14)
	legacy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	legacy.pressed.connect(func() -> void:
		legacy.visible = false
		legacy_box.visible = true)
	body.add_child(legacy)
	body.add_child(legacy_box)
	var ol := UIW.muted(I18n.t("The game server cannot be reached, so you cannot sign in now. You can still race the AI offline."), 14)
	ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	offline_box.add_child(ol)
	offline_box.add_child(UIKit.button(I18n.t("Play offline (solo only)"), on_offline))
	body.add_child(offline_box)
	card.add_child(body)
	root.add_child(card)
	# unreachable already? say so at once
	var probe := func() -> void:
		var r: Dictionary = await Account.api("account/me")
		if is_instance_valid(offline_box) and r.status == 0:
			offline_box.visible = true
	probe.call()
	return scroll

## Signing in to one of the first accounts (a nickname and a password; no new ones are made). on_unreachable: called
## when the server cannot be reached.
static func _sign_in_form(body: VBoxContainer, on_done: Callable, on_unreachable: Callable = Callable()) -> void:
	var nick := LineEdit.new()
	nick.max_length = 16
	nick.placeholder_text = I18n.t("Your nickname")
	var pw := LineEdit.new()
	pw.max_length = 72
	pw.secret = true
	pw.placeholder_text = I18n.t("Password")
	var err := UIKit.label("", 15, UIKit.BAD)
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var submit := UIKit.button(I18n.t("Sign in").to_upper(), Callable(), false)
	body.add_child(UIW.field(I18n.t("Nickname"), nick))
	body.add_child(UIW.field(I18n.t("Password"), pw))
	body.add_child(UIW.row(I18n.t("Show password"), UIW.switch(false, func(on: bool) -> void: pw.secret = not on)))
	body.add_child(err)
	var go := func() -> void:
		err.text = ""
		submit.disabled = true
		var r: Dictionary = await Account.login(nick.text, pw.text)
		if not is_instance_valid(submit):
			return
		submit.disabled = false
		if r.ok:
			on_done.call()
		else:
			err.text = ErrorText.plain(I18n.t(str(r.error)))
			if r.status == 0 and on_unreachable.is_valid():
				on_unreachable.call()
	submit.pressed.connect(go)
	pw.text_submitted.connect(func(_t: String) -> void: go.call())
	nick.text_submitted.connect(func(_t: String) -> void: pw.grab_focus())
	submit.custom_minimum_size = Vector2(0, 48)
	body.add_child(submit)

# ----------------------------------------------------------------- friends ---

static func where(p: Variant, app: App) -> String:
	if p == null:
		return I18n.t("Offline")
	var track: String = app.track_entry(str(p.get("trackId", ""))).get("name", "")
	var session: String = {"race": I18n.t("race"), "qualifying": I18n.t("qualifying"), "practice": I18n.t("practice")}.get(p.get("session"), "")
	if p.state == "menu":
		return I18n.t("Online · in the menu")
	if p.state == "lobby":
		return I18n.t("In lobby {room}", {"room": p.room}) if p.get("room") != null else I18n.t("In a lobby")
	if p.state == "watching":
		return I18n.t("Watching {room}", {"room": p.get("room", "")})
	return I18n.t("Racing · {track} {session}", {"track": track, "session": session}).strip_edges() if track != "" else I18n.t("Racing")

static func ago(ms: Variant) -> String:
	if ms == null or ms == 0:
		return ""
	var m := roundi((Time.get_unix_time_from_system() * 1000.0 - ms) / 60000.0)
	if m < 60:
		return I18n.t("{n} min ago", {"n": maxi(1, m)})
	var hrs := roundi(m / 60.0)
	return I18n.t("{n} h ago", {"n": hrs}) if hrs < 48 else I18n.t("{n} days ago", {"n": roundi(hrs / 24.0)})

static func friends_panel(app: App, join: Callable, watch: Callable) -> Control:
	var list := UIW.vbox(6)
	var err := UIKit.label("", 15, UIKit.BAD)
	var input := LineEdit.new()
	input.max_length = 16
	input.placeholder_text = I18n.t("Add a friend by nickname")
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card := UIW.vbox(8)
	# (a lambda captures by value: it reaches itself through this dictionary, else it calls an empty Callable)
	var _self := {}
	_self.refresh = func() -> void:
		var got: Dictionary = await Account.friends_and_invites()
		var all: Array = got.friends
		if not is_instance_valid(list):
			return
		var rank := func(f: Dictionary) -> int:
			if f.status == "incoming":
				return 0
			if f.get("presence") != null:
				return 1 if f.presence.state == "racing" else 2
			return 4 if f.status == "outgoing" else 3
		all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return rank.call(a) < rank.call(b) or (rank.call(a) == rank.call(b) and a.nick.naturalnocasecmp_to(b.nick) < 0))
		for c in list.get_children():
			c.queue_free()
		# race invitations first (the user, 2026-11-24: "allow users to send invitations to races to other friends")
		for inv: Dictionary in got.invites:
			var irow := UIW.hbox(10)
			var it := UIKit.label(I18n.t("{nick} invites you to race", {"nick": str(inv.nick)}), 18, MobileUI.GOLD, true, 700)
			it.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			irow.add_child(it)
			var room := str(inv.room)
			irow.add_child(UIKit.button(I18n.t("Join"), func() -> void: join.call(room), true))
			list.add_child(UIW.row_line(irow))
		if all.is_empty():
			list.add_child(UIW.muted(I18n.t("No friends yet: add them by their nickname.")))
		for f: Dictionary in all:
			list.add_child(UIW.row_line(_friend_row(app, f, join, watch, _self.refresh, err)))
	var add := func() -> void:
		err.text = ""
		var r: Dictionary = await Account.add_friend(input.text)
		# (the panel closed or its tab changed meanwhile: a script error on its freed controls: the audit, A-APP-11)
		if not is_instance_valid(input) or not is_instance_valid(err):
			return
		if r.ok:
			input.text = ""
			_self.refresh.call()
		else:
			err.text = ErrorText.plain(I18n.t(str(r.error)))
	input.text_submitted.connect(func(_t: String) -> void: add.call())
	var row := UIW.hbox(8)
	row.add_child(input)
	row.add_child(UIKit.button(I18n.t("Add"), add))
	card.add_child(UIW.section(I18n.t("Friends")))
	card.add_child(UIW.scroll(list))
	card.add_child(row)
	card.add_child(err)
	var timer := Timer.new()
	timer.wait_time = 15.0
	timer.autostart = true
	timer.timeout.connect(func() -> void: _self.refresh.call())
	card.add_child(timer)
	_self.refresh.call.call_deferred()
	return UIW.panel(card)

static func _friend_row(app: App, f: Dictionary, join: Callable, watch: Callable, refresh: Callable, err: Label) -> Control:
	var p: Variant = f.get("presence")
	var row := UIW.hbox(10)
	var info := UIW.vbox(0)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UIKit.label(f.nick, 18, UIKit.GOOD if p != null else UIKit.TEXT, false, 700))
	var status := ""
	if f.status == "incoming":
		status = I18n.t("Wants to be your friend")
	elif f.status == "outgoing":
		status = I18n.t("Request sent")
	elif p != null:
		status = where(p, app)
	else:
		status = "%s · %s" % [I18n.t("Offline"), ago(f.get("lastSeen"))]
	info.add_child(UIKit.label(status, 13, UIKit.MUTED))
	row.add_child(info)
	var act := func(label: String, fn: Callable) -> void:
		row.add_child(UIKit.button(label, func() -> void:
			err.text = ""
			await fn.call()
			refresh.call()))
	if f.status == "incoming":
		act.call(I18n.t("Accept"), func() -> void: await Account.accept_friend(f.id))
		act.call(I18n.t("Decline"), func() -> void: await Account.remove_friend(f.id))
	elif f.status == "outgoing":
		act.call(I18n.t("Cancel"), func() -> void: await Account.remove_friend(f.id))
	elif p != null and p.get("room") != null and p.state == "lobby":
		act.call(I18n.t("Join"), func() -> void: join.call(p.room))
	elif p != null and p.get("room") != null and (p.state == "racing" or p.state == "watching"):
		act.call(I18n.t("Watch"), func() -> void: watch.call(p.room))
	if f.status == "friend":
		act.call("×", func() -> void: await Account.remove_friend(f.id))
	return row

# ----------------------------------------------------------------- records ---

static func records_modal(app: App) -> void:
	var m := UIW.modal(app.overlay_layer, 960)
	var body: VBoxContainer = m.body
	var close := func() -> void: m.root.queue_free()
	UIW.modal_head(body, I18n.t("Records"), close)
	var tracks: Array = app.track_index
	var cars: Array = app.cars.cars
	var state := {"track": tracks[0].id, "car": "", "scope": "global", "wet": false}
	for t: Dictionary in tracks:
		if t.get("default", false):
			state.track = t.id
	var car_name := func(id: String) -> String:
		for c: Dictionary in cars:
			if c.id == id:
				return c.name
		return id
	var results := UIW.vbox(4)
	var load := Callable()
	load = func() -> void:
		for c in results.get_children():
			c.queue_free()
		results.add_child(UIW.muted(I18n.t("Loading…")))
		var rows: Array = await Account.records(state)
		if not is_instance_valid(results):
			return
		for c in results.get_children():
			c.queue_free()
		if rows.is_empty():
			results.add_child(UIW.muted(I18n.t("No laps here yet. Set the first one!")))
			return
		var best: float = rows[0].lapMs
		var grid := GridContainer.new()
		grid.columns = 6
		grid.add_theme_constant_override("h_separation", 14)
		for h: String in [I18n.t("Pos"), I18n.t("Driver"), I18n.t("Car"), I18n.t("Lap"), I18n.t("Gap"), I18n.t("Laps")]:
			grid.add_child(UIKit.label(String(h).to_upper(), 14, UIKit.SOFT, true, 600))
		for r: Dictionary in rows:
			var col := UIKit.ACCENT_2 if r.get("me", false) else UIKit.TEXT
			grid.add_child(UIKit.label(str(int(r.position)), 15, col))
			grid.add_child(UIKit.label(r.nick, 15, col))
			grid.add_child(UIKit.label(car_name.call(r.carId), 15, col))
			grid.add_child(UIKit.label(UIKit.fmt_lap(r.lapMs), 15, col))
			grid.add_child(UIKit.label("" if r.position == 1 else "+%.3f" % ((r.lapMs - best) / 1000.0), 15, UIKit.MUTED))
			grid.add_child(UIKit.label(str(r.laps), 15, UIKit.MUTED))
		results.add_child(grid)
	var filters := UIW.hbox(8)
	filters.add_child(UIW.select(state.track, tracks.map(func(t: Dictionary) -> Array: return [t.id, I18n.t(t.name)]), func(v: Variant) -> void: state.track = v; load.call()))
	var car_opts: Array = [["", I18n.t("All cars")]]
	for c: Dictionary in cars:
		if c.role != "safety":
			car_opts.append([c.id, c.name])
	filters.add_child(UIW.select("", car_opts, func(v: Variant) -> void: state.car = v; load.call()))
	filters.add_child(UIW.select("global", [["global", I18n.t("Everyone")], ["friends", I18n.t("Friends")]], func(v: Variant) -> void: state.scope = v; load.call()))
	filters.add_child(UIW.select("dry", [["dry", I18n.t("Dry")], ["wet", I18n.t("Wet")]], func(v: Variant) -> void: state.wet = v == "wet"; load.call()))
	body.add_child(filters)
	var sc := UIW.scroll(results)
	sc.custom_minimum_size = Vector2(0, 220)
	body.add_child(sc)
	# the career
	var career := UIW.vbox(6)
	body.add_child(career)
	var load_career := func() -> void:
		if Account.account() == null:
			career.add_child(UIW.muted(I18n.t("Sign in to see your career.")))
			return
		var s: Dictionary = await Account.stats()
		if not is_instance_valid(career) or s.is_empty():
			return
		career.add_child(UIW.section(s.nick))
		var tiles := UIW.hbox(18)
		for t: Array in [[I18n.t("Races"), s.races], [I18n.t("Wins"), s.wins], [I18n.t("Podiums"), s.podiums], [I18n.t("Qualifyings"), s.qualifyings], [I18n.t("Poles"), s.poles], [I18n.t("Timed laps"), s.laps]]:
			var c := UIW.vbox(0)
			c.add_child(UIKit.label(str(t[1]), 26, UIKit.TEXT, true, 700))
			c.add_child(UIKit.label(t[0], 12, UIKit.MUTED))
			tiles.add_child(c)
		career.add_child(tiles)
		career.add_child(UIW.h3(I18n.t("Your best laps")))
		if s.best.is_empty():
			career.add_child(UIW.muted(I18n.t("No timed laps yet.")))
		for b: Dictionary in s.best:
			career.add_child(UIKit.label("%s   %s   %s" % [I18n.t(app.track_entry(b.trackId).get("name", b.trackId)), UIKit.fmt_lap(b.lapMs), car_name.call(b.carId)], 15))
	load.call()
	load_career.call()

# ----------------------------------------------------------------- profile ---

static func profile_modal(app: App, on_done: Callable) -> void:
	var me: Dictionary = Account.account().user
	# a phone: the menus' window, the same fields in its letters (MobileSettings.skin), Save in yellow
	var phone := app.mobile_layout()
	var m := MobileKit.modal(app, I18n.t("Driver profile"), on_done, 56.0) if phone else UIW.modal(app.overlay_layer, 480)
	var body: VBoxContainer = m.body
	var close: Callable = func() -> void: m.root.queue_free(); on_done.call()
	var fields: Array = []
	if phone:
		close = m.close
	else:
		UIW.modal_head(body, I18n.t("Driver profile"), close, str(me.nick))
	body.add_child(UIW.muted(I18n.t("How you appear on the timing screens: your flag, your number and your three-letter code.")))
	var opts: Array = [["", I18n.t("Not set")]]
	for c in COUNTRIES.split(" "):
		opts.append([c, c])
	var country := UIW.select(me.get("country", ""), opts, func(_v: Variant) -> void: pass)
	var row := UIW.hbox(8)
	row.add_child(country)
	fields.append(UIW.field(I18n.t("Country"), row))
	var num := SpinBox.new()
	num.min_value = 0
	num.max_value = 999
	num.value = me.get("num", 0) if me.get("num") != null else 0
	fields.append(UIW.field(I18n.t("Car number") + " (1 - 999)", num))
	var abbr := LineEdit.new()
	abbr.max_length = 3
	abbr.text = me.get("abbr", "") if me.get("abbr") != null else ""
	abbr.text_changed.connect(func(t: String) -> void: abbr.text = t.to_upper(); abbr.caret_column = abbr.text.length())
	fields.append(UIW.field(I18n.t("Code"), abbr))
	var colour := ColorPickerButton.new()
	colour.color = Color(me.get("colour", "#ff2d3d") if me.get("colour") != null else "#ff2d3d")
	colour.custom_minimum_size = Vector2(0, 40)
	fields.append(UIW.field(I18n.t("Helmet colour"), colour))
	if phone:
		# (two by two, the window within the phone's height)
		var grid := GridContainer.new()
		grid.columns = 2
		for k: String in ["h_separation", "v_separation"]:
			grid.add_theme_constant_override(k, roundi(MobileKit.r(1.0)))
		for f: Control in fields:
			f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(f)
		body.add_child(grid)
	else:
		for f: Control in fields:
			body.add_child(f)
	var err := UIKit.label("", 15, UIKit.BAD)
	body.add_child(err)
	var save := UIKit.button(I18n.t("Save"), func() -> void:
		err.text = ""
		var n: Variant = int(num.value) if num.value > 0 else null
		var a: Variant = abbr.text if abbr.text != "" else null
		if n != null and (n < 1 or n > 999):
			err.text = I18n.t("The number goes from 1 to 999.")
			return
		if a != null and not RegEx.create_from_string("^[A-Z]{3}$").search(a):
			err.text = I18n.t("The code is three letters.")
			return
		var r: Dictionary = await Account.save_profile({"country": country_value(country, opts), "num": n, "abbr": a, "colour": "#" + colour.color.to_html(false)})
		# (closed meanwhile, as above)
		if not is_instance_valid(err):
			return
		if r.ok:
			close.call()
		else:
			err.text = ErrorText.plain(str(r.error)), true)
	body.add_child(save)
	if phone:
		# (the fields, not the window's own head)
		for i in range(1, body.get_child_count()):
			MobileSettings.skin(body.get_child(i))
		var go := MobileKit.box(MobileKit.GO, 0.6, Vector2(1.1, 0.0))
		for st: String in ["normal", "hover", "pressed", "hover_pressed"]:
			save.add_theme_stylebox_override(st, go)
		for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			save.add_theme_color_override(k, MobileKit.INK)
		save.custom_minimum_size.y = MobileKit.r(4.6)
		save.add_theme_font_size_override("font_size", roundi(MobileKit.r(1.6)))

static func country_value(sel: OptionButton, opts: Array) -> Variant:
	var v: String = opts[sel.selected][0]
	return v if v != "" else null
