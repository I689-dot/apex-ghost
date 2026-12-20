class_name MobileAds
extends RefCounted
## Ad placements of the mobile layout (the user, 2026-11-20: "with ads for making revenue ... dont need to set up the
## ads"): where a free-to-play racing game shows them, as placeholders. No ad network is set up and nothing is
## fetched: each placement shows a labelled stand-in with a countdown, then gives what a real ad would.
##
##  - rewarded(): the player chooses to watch (the free bonus, double rewards after a race); the reward is given only
##    when the "video" has run to its end.
##  - interstitial(): between races, every Progression.INTERSTITIAL_EVERY races, closable after a few seconds; never
##    in the middle of a race, never right after a rewarded one.
##
## A real network (AdMob or similar, through an Android plugin) replaces _show(): load the ad, show it, and call
## on_done with whether it completed. Settings › Account would then carry the consent choices (GDPR / UMP).

const REWARDED_S := 5.0
const INTERSTITIAL_S := 3.0

## A rewarded placement: on_done(true) when watched to the end, on_done(false) when closed early.
static func rewarded(app: App, what: String, on_done: Callable) -> void:
	_show(app, true, what, on_done)

## An interstitial between races (when due); on_done() when closed.
static func interstitial(app: App, on_done: Callable) -> void:
	if not Progression.interstitial_due():
		on_done.call()
		return
	Progression.interstitial_shown()
	_show(app, false, "", func(_ok: bool) -> void: on_done.call())

## The stand-in, marked as one: what a network would show, how long is left, what it gives.
static func _show(app: App, reward: bool, what: String, on_done: Callable) -> void:
	MobileKit.measure(app)
	var layer := ColorRect.new()
	layer.color = Color("08090b")
	layer.theme = UIKit.theme
	UIKit.full(layer)
	var total := REWARDED_S if reward else INTERSTITIAL_S
	var col := MobileKit.vbox(1.2)
	col.custom_minimum_size.x = MobileKit.r(44.0)
	var tag := MobileKit.tag(I18n.t("AD"), MobileKit.GO, MobileKit.INK)
	tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(tag)
	var note := I18n.t("Placeholder: an ad network would show a video here.")
	for l: Label in [MobileKit.title(I18n.t("Advertisement"), 4.6), MobileKit.text(note, 1.5, MobileKit.SOFT)]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	if what != "":
		var gift := MobileKit.row([MobileKit.icon("gift", 2.0, MobileKit.GO), MobileKit.text(I18n.t("Reward: {what}", {"what": what}), 1.6, Color.WHITE, 700)], 0.8)
		gift.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_child(gift)
	var bar := UIW.bar(MobileKit.v(0.0, 0.8))
	bar.add_theme_stylebox_override("background", MobileKit.box(Color(1, 1, 1, 0.18), 0.4))
	bar.add_theme_stylebox_override("fill", MobileKit.box(MobileKit.GO, 0.4))
	col.add_child(bar)
	# what can be pressed keeps its room from the start: nothing moves under the finger when the time is up
	var acts := CenterContainer.new()
	acts.custom_minimum_size = MobileKit.v(0.0, 5.2)
	col.add_child(acts)
	var center := CenterContainer.new()
	UIKit.full(center)
	center.add_child(MobileKit.enter(col, "in"))
	layer.add_child(center)
	var left := MobileKit.text("", 1.6, MobileKit.SOFT, 700)
	var state := {"t": 0.0, "done": false}
	var finish := func(ok: bool) -> void:
		if state.done:
			return
		state.done = true
		layer.queue_free()
		on_done.call(ok)
		# what was under the ad is back, its prices too
		UIW.rest_spending()
	# the seconds left; a rewarded one can be left early (no reward)
	var early := MobileKit.row([left], 1.2)
	if reward:
		early.add_child(MobileKit.btn(I18n.t("Close (no reward)"), "dark", func() -> void: finish.call(false)))
	acts.add_child(early)
	var after := MobileKit.btn(I18n.t("Claim reward") if reward else I18n.t("Continue"), "go", func() -> void: finish.call(true), {"w": 20.0, "h": 5.0, "size": 1.9})
	after.visible = false
	acts.add_child(after)
	# (Esc and the back button: a rewarded one is left early, or its reward taken once it has run; the other waits)
	layer.set_meta("close", func() -> void: if reward or state.t >= total: finish.call(state.t >= total))
	UIW.open_modal(app.overlay_layer, layer, "ad|" + what)
	var timer := Timer.new()
	timer.wait_time = 0.1
	timer.autostart = true
	layer.add_child(timer)
	timer.timeout.connect(func() -> void:
		MobileKit.wake(400)
		state.t += 0.1
		bar.value = clampf(state.t / total, 0.0, 1.0)
		if state.t < total:
			left.text = I18n.t("{s} s", {"s": ceili(total - state.t)})
			return
		timer.stop()
		early.visible = false
		after.visible = true
		after.grab_focus(true))
