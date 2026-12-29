extends RefCounted
## Specialist classes (PvE and PvP). Each has one ability on the "ability"
## key (default F) with a cooldown, and a small passive.
##   Jetstriker: Rocket Boots - a jet-assisted dash where you're looking.
##   Wraith:     Cloak - invisible for a few seconds; infected lose you,
##               PvP players barely see you and you're off their radar.
##   Warden:     Repulse - a shockwave that hurls everything nearby away.

const CLASSES := {
	"jetstriker": {"name": "Jetstriker", "ability": "Rocket Boots", "cooldown": 6.0, "color": Color(1.0, 0.55, 0.15),
		"desc": "F: a jet-assisted dash wherever you look (works in the air). Passive: 5% faster."},
	"wraith": {"name": "Wraith", "ability": "Cloak", "cooldown": 20.0, "duration": 6.0, "color": Color(0.55, 0.45, 1.0),
		"desc": "F: vanish for 6 s - the infected lose you, players barely see you. Attacking breaks it. Passive: quieter footsteps."},
	"warden": {"name": "Warden", "ability": "Repulse", "cooldown": 14.0, "radius": 7.0, "color": Color(0.3, 0.9, 1.0),
		"desc": "F: a shockwave that throws back everything within 7 m. Passive: 15% less damage."},
}
const ORDER := ["jetstriker", "wraith", "warden"]


static func info(id: String) -> Dictionary:
	return CLASSES.get(id, CLASSES["jetstriker"])
