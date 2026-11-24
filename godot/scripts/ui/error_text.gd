class_name ErrorText
extends RefCounted
## What a player reads when something goes wrong (the user, 2026-11-24: "the error messages are trash"): the messages the
## room, the game server and the app's own code give, put in plain words with what to do next. The server and the
## shared room code keep their messages (the web game shows them too); they are rewritten here, where they are shown
## (App.toast_error, App.show_menu). Anything not listed is shown as it is.

## [pattern (regex on the message), plain message]. {n}: the pattern's first number.
const PLAIN := [
	["(?i)^server error \\((\\d+)\\)", "Our server had a problem. Try again in a minute."],
	["(?i)server returned no room code", "The room could not be created. Try again in a moment."],
	["(?i)^malformed message|^say hello first", "Something went wrong talking to the room. Leave and join again."],
	["(?i)version mismatch", "A newer version of GridCorsa is out. Update the app to race online."],
	["(?i)^room not found", "No room has that code. Check it with your friend; the room may have closed."],
	["(?i)^room is full \\((\\d+)", "That room is full ({n} drivers). Try another room or create your own."],
	["(?i)too many spectators", "That room has no room for more spectators. Try again later."],
	["(?i)nickname is already taken in this room", "Someone in that room already uses your driver name. Change it in your profile, then join again."],
	["(?i)connection lost for too long", "Your connection dropped for too long, so you left the room. Check your internet and join again."],
	["(?i)only the host can start", "Only the room's host can start the race."],
	["(?i)everyone needs a car and must be ready", "Every driver needs a car and must press READY before the race can start."],
	["(?i)no free car left for a bot", "Every car is taken, so no AI driver can be added."],
	["(?i)no driver on this device", "No driver is saved on this phone. Sign in, or race as a guest."],
	["(?i)webrtc is not available", "This device cannot host a race. Join a friend's room or race offline."],
	["(?i)cannot reach the game server", "No connection to the game server. Check your Wi-Fi or mobile data; you can still race the AI offline."],
	["(?i)^(request|http).*(timed? ?out|timeout)", "The server took too long to answer. Check your connection and try again."],
]

static var _res: Array = []

## The plain message for a raw one (already translated or not).
static func plain(raw: String) -> String:
	var t := raw.strip_edges()
	if t == "":
		return t
	if _res.is_empty():
		for p: Array in PLAIN:
			_res.append([RegEx.create_from_string(p[0]), p[1]])
	for r: Array in _res:
		var m: RegExMatch = (r[0] as RegEx).search(t)
		if m != null:
			var n := m.get_string(1) if m.get_group_count() >= 1 else ""
			return I18n.t(r[1], {"n": n})
	return t
