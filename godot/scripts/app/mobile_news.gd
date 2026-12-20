class_name MobileNews
extends RefCounted
## What's new (docs/prompts/mobile-f2p-pass.md 37; references 055, 095): the game's recent changes as dated cards, newest
## first, from the home's top-right icon; its red dot until the newest has been seen (Settings "newsSeen").

## [date, title, text], newest first.
const NEWS := [
	["2026-11-24", "Your garage", "Cars now unlock with credits or blueprints. Collect blueprints from chests, goals and the free bonus, or try a locked car for one race."],
	["2026-11-24", "Career rivals and upgrades", "Every cup has a rival to beat in its last race. Upgrade your car's parts for the career: online races stay equal."],
	["2026-11-24", "Daily goals and login rewards", "Five goals a day, three a week and a reward every day you race: the seventh day is the big one."],
	["2026-11-24", "The new store", "Daily, weekly and monthly deals, free packs and the ad relay, and the VIP membership."],
	["2026-11-23", "Tyre smoke and 3D clouds", "Wheelspin and slides now smoke, gravel throws dust, and the sky has real clouds on High and Ultra."],
]

static func unseen() -> bool:
	return str(Settings.data.get("newsSeen", "")) < str(NEWS[0][0])

static func show(app: App, on_close: Callable) -> void:
	Settings.data.newsSeen = str(NEWS[0][0])
	Settings.save()
	var m := MobileKit.modal(app, I18n.t("What's new"), on_close, 62.0, "news")
	var cards: Array = []
	for n: Array in NEWS:
		var head := MobileKit.row([MobileKit.trim(MobileKit.title(I18n.t(n[1]), 1.8)), MobileKit.tag(_date(n[0]), Color(1, 1, 1, 0.12))], 1.0)
		cards.append(MobileKit.panel(MobileKit.col([head, MobileKit.wrap(MobileKit.text(I18n.t(n[2]), 1.4, MobileKit.SOFT))], 0.4), Vector2(1.4, 1.0), Color(1, 1, 1, 0.07), 0.9))
	var list := MobileKit.list(cards, 0.7)
	list.custom_minimum_size.y = MobileKit.r(MobileKit.screen.y - 14.0)
	(m.body as Control).add_child(list)

## "2026-11-24" as "24 Nov 2026".
static func _date(d: String) -> String:
	var p := d.split("-")
	return "%d %s %s" % [int(p[2]), I18n.t(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][int(p[1]) - 1]), p[0]]
