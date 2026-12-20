extends Node
## The phone's store, pass, rewards, driver, friends and sign-in pages pressed as a player does (2026-12-20, the new
## menus): every category and tab opens, what is claimed is given once and shown, the ways in are the right ones. With a
## local server (APEX_SERVER=http://127.0.0.1:8799, `wrangler dev` in apps/server; never the live one) also a guest
## signed in, a friend added by name, accepted, shown and removed, from the pages themselves. Writes the saves: run
## through gd.sh (a user folder of its own).
##   tools/godot/gd.sh tests/phone_pages_test.gd

var failures := 0
var app: App

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	if OS.get_environment("XDG_DATA_HOME") == "" and OS.get_name() == "Linux":
		print("FAIL run through tools/godot/gd.sh (it writes the saves)")
		get_tree().quit(1)
		return
	OS.set_environment("APEX_MOBILE_UI", "1")
	_run.call_deferred()

func _wait(s: float = 0.1) -> void:
	await get_tree().create_timer(s).timeout

## Until something is so, for at most `s` seconds (a server's answer).
func _until(what: Callable, s: float = 8.0) -> bool:
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < end:
		if what.call():
			return true
		await get_tree().process_frame
	return false

func _texts(n: Node) -> Array:
	return n.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.is_visible_in_tree()).map(func(l: Label) -> String: return l.text)

## The buttons on screen with this text (or this tip).
func _buttons(root: Node, words: String) -> Array:
	return root.find_children("*", "Button", true, false).filter(func(b: Button) -> bool:
		return b.is_visible_in_tree() and not b.is_queued_for_deletion() and (b.tooltip_text == words or _texts(b).has(words)))

func _press(root: Node, words: String) -> bool:
	var b := _buttons(root, words)
	if b.is_empty() or (b[0] as Button).disabled:
		return false
	(b[0] as Button).pressed.emit()
	return true

func _close_all() -> void:
	for c: Node in app.overlay_layer.get_children():
		if c.has_meta("modal"):
			c.queue_free()
	await _wait()

func _run() -> void:
	Settings.data.introCinematic = false
	TouchPrefs.set_pref("chosen", true)
	Account.current = null
	Account._save_device({})
	Progression.reset_cache()
	Progression.data().login = {"streak": 0, "last": Progression.today()}
	app = (load("res://scripts/app/app.gd") as GDScript).new()
	add_child(app)
	await _wait(0.4)
	await _store()
	await _rewards()
	await _driver()
	await _sign_in()
	if Config.SERVER_URL.begins_with("http://127.0.0.1") and (await Account.api("account/me")).status != 0:
		await _friends()
	else:
		print("no local server: the friends are not tested")
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)

func _store() -> void:
	MobileHome.open_store(app, "deals")
	await _wait()
	_ok(app.screen == "m_store" and _texts(app.ui).has("Starter pack") and _buttons(app.ui, "€0.99").size() >= 1, "the store opens on its offers")
	for c: Array in MobileStore.CATS:
		_ok(_press(app.ui, I18n.t(c[1])), "its category %s can be pressed" % c[1])
		await _wait()
		var all := app.ui.find_children("*", "Button", true, false)
		_ok(all.size() > 10 and all.all(func(b: Node) -> bool: return b is MobileKit.Tap), "and shows its page, every button a Tap (%d)" % all.size())
	_press(app.ui, "Free")
	await _wait()
	var had := Progression.credits()
	_ok(_press(app.ui, "Claim"), "the day's gift is there to claim")
	await _wait()
	_ok(Progression.credits() == had + 5000 and _buttons(app.ui, "Claim").is_empty(), "claimed once: +%d, and no button left for it" % (Progression.credits() - had))
	await _wait(1.6)
	_ok(_texts(app.ui).has(StoreScreen.fmt(had + 5000)), "the wallet has counted up to it")
	_press(app.ui, "Coins")
	await _wait()
	_press(app.ui, "€4.99")
	await _wait()
	var pay := _buttons(app.overlay_layer, "Pay €4.99")
	_ok(pay.size() == 1 and (pay[0] as Button).disabled, "a price opens the checkout, its pay button off")
	await _close_all()

func _rewards() -> void:
	Progression.data().passXp = Progression.PASS_TIER_XP * 2
	MobilePass.show(app)
	await _wait()
	var had := Progression.credits()
	var first := Progression.pass_reward(1, false)
	_ok(_press(app.ui, Progression.reward_text(first)), "the pass's first tier can be pressed")
	await _wait()
	_press(app.ui, Progression.reward_text(first))
	await _wait()
	_ok(Progression.credits() == had + int(first[1]) and Progression.pass_claimed(1, false), "two presses on it: one reward (%d)" % (Progression.credits() - had))
	_press(app.ui, Progression.reward_text(Progression.pass_reward(1, true)))
	await _wait()
	_ok(_texts(app.overlay_layer).has("Premium pass") and not Progression.pass_claimed(1, true), "a premium reward offers the premium pass")
	await _close_all()
	Progression.data().login = {"streak": 0, "last": ""}
	MobileDaily.show(app)
	await _wait()
	had = Progression.credits()
	_ok(_press(app.ui, "Claim"), "the rewards open on the login week, today's to claim")
	await _wait()
	_ok(Progression.credits() == had + 5000 and not Progression.login_ready() and _buttons(app.ui, "Claim").is_empty(), "today's login reward: once")
	var g: Dictionary = Progression.data().contracts[0]
	g.progress = g.target
	_press(app.ui, "Daily goals")
	await _wait()
	had = Progression.credits()
	_ok(_press(app.ui, "Claim"), "a goal that is done can be claimed")
	await _wait()
	_ok(bool(g.claimed) and Progression.credits() == had + int(Progression.contract_reward(g)[0]) and _buttons(app.ui, "Claimed").size() == 1, "and is paid and marked")
	_press(app.ui, "Weekly goals")
	await _wait()
	_ok(_buttons(app.ui, "Go").size() == 3, "the week's three goals")
	Progression.data().chests = 1
	app.show_menu()
	await _wait()
	had = Progression.credits()
	_ok(_press(app.ui, "Chests"), "a chest on the home")
	await _wait()
	_ok(Progression.credits() > had and _press(app.overlay_layer, "Collect") and int(Progression.data().chests) == 0, "opens once, its rewards in a window")
	await _wait()
	_ok(app.top_modal() == null and app.screen == "menu", "collected, the window is gone")

func _driver() -> void:
	MobileProfile.show(app)
	await _wait()
	# (the back arrow has the first tab's name)
	for t: Array in MobileProfile.TABS.slice(1) + [MobileProfile.TABS[4]]:
		_ok(_press(app.ui, I18n.t(t[1])), "the driver's tab %s" % t[1])
		await _wait()
	_ok(_buttons(app.ui, "Circuit").size() == 1 and _press(app.ui, "Circuit"), "the records choose a circuit")
	await _wait()
	_ok(_press(app.overlay_layer, "Monza") or _press(app.overlay_layer, I18n.t(str(app.track_entry("monza").name))), "from a list")
	await _wait()
	_ok(app.top_modal() == null and _texts(_buttons(app.ui, "Circuit")[0]).any(func(x: String) -> bool: return x.contains("Monza")), "and show it")
	app.show_career()
	_ok(app.screen == "m_profile", "the career is the driver's, in the phone's look")
	_ok(app.go_back() and app.screen == "menu", "back to the home")

func _sign_in() -> void:
	app.show_classic_menu("friends")
	await _wait()
	_ok(app.screen == "m_friends" and _buttons(app.ui, "Connect again").size() == 1, "friends offline: the way back to the server")
	app.show_sign_in()
	await _wait()
	_ok(_buttons(app.ui, "Play as guest").size() == 1 and not _texts(app.ui).any(func(t: String) -> bool: return t.begins_with("Continue as")), "the sign-in screen: a guest, no driver on this device")
	_ok(_press(app.ui, "I have a nickname and password"), "the first accounts' link")
	await _wait()
	_ok(_buttons(app.ui, "Sign in").size() == 1 and app.ui.find_children("*", "LineEdit", true, false).any(func(e: LineEdit) -> bool: return e.secret), "opens their form, the password hidden")
	_press(app.ui, "Back")
	await _wait()
	Account._save_device({"id": "x", "key": "0".repeat(48), "nick": "Ana"})
	app.show_sign_in()
	await _wait()
	_ok(_buttons(app.ui, "Continue as Ana").size() == 1, "Continue as Ana with a driver on this device")
	Account._save_device({})

func _line(i: int, root: Node) -> LineEdit:
	return root.find_children("*", "LineEdit", true, false).filter(func(e: LineEdit) -> bool: return e.is_visible_in_tree())[i]

func _friends() -> void:
	var me := "Pg%d" % (randi() % 100000)
	app.show_sign_in()
	await _wait()
	_press(app.ui, "Play as guest")
	await _wait()
	_line(0, app.ui).text = me
	_press(app.ui, "Start racing")
	_ok(await _until(func() -> bool: return app.screen == "menu"), "a guest signs in from the screen")
	_ok(Account.account() != null and Account.account().user.nick == me, "as %s" % me)
	var other: Dictionary = await Account.api("account/guest", {"nick": me + "b"})
	var their := str(other.data.user.nick)
	MobileFriends.show(app)
	await _wait(0.4)
	_press(app.ui, "Add friend")
	await _wait()
	_line(0, app.overlay_layer).text = "nobody%d" % (randi() % 100000)
	_press(app.overlay_layer, "Send request")
	_ok(await _until(func() -> bool: return not _buttons(app.overlay_layer, "Send request").is_empty() and not (_buttons(app.overlay_layer, "Send request")[0] as Button).disabled) and app.top_modal() != null, "a name nobody has: the window stays and says why (%s)" % [_texts(app.overlay_layer).slice(1, 3)])
	_line(0, app.overlay_layer).text = their
	_press(app.overlay_layer, "Send request")
	_ok(await _until(func() -> bool: return _texts(app.ui).has(their)), "a request sent by name is in the list")
	_ok(_texts(app.ui).has("Request sent"), "as sent")
	var asks: Dictionary = await Account.api("friends", null, other.data.token)
	var mine: Array = (asks.data.friends as Array).filter(func(f: Dictionary) -> bool: return f.nick == me)
	_ok(mine.size() == 1 and mine[0].status == "incoming", "the other one is asked")
	await Account.api("friends/accept", {"id": mine[0].id}, other.data.token)
	await Account.api("presence", {"presence": {"state": "menu", "room": null, "trackId": null, "session": null}}, other.data.token)
	MobileFriends.show(app)
	_ok(await _until(func() -> bool: return _buttons(app.ui, "Invite").size() == 1), "accepted and in the menu: can be invited")
	_press(app.ui, "Remove friend")
	await _wait()
	_ok(_texts(app.overlay_layer).has("Remove %s?" % their) and _press(app.overlay_layer, "Remove"), "removing asks first")
	_ok(await _until(func() -> bool: return not _texts(app.ui).has(their)), "and then the friend is gone")
	# a request from them, answered here
	await Account.api("friends/add", {"nick": me}, other.data.token)
	MobileFriends.show(app)
	_ok(await _until(func() -> bool: return _buttons(app.ui, "Accept").size() == 1), "their request shows first")
	_press(app.ui, "Accept")
	_ok(await _until(func() -> bool: return _buttons(app.ui, "Accept").is_empty() and _texts(app.ui).has(their)), "accepted from the list")
	await Account.api("account/delete", {"password": other.data.key}, other.data.token)
	await Account.delete_account()
