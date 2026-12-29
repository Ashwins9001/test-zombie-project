extends RefCounted
## Free-for-all PvP: the arena, the class builds, perks and killstreaks.
## Rebalance here; scripts/level/pvp_match.gd runs the match.
##
##   const PvP = preload("res://data/pvp.gd")

const SCORE_LIMIT := 30 # first to 30 kills wins
const TIME_LIMIT := 600.0 # or the most kills after 10 minutes
const RESPAWN_TIME := 3.0
const SPAWN_SHIELD := 2.0 # seconds of damage immunity after spawning (ends when you fire)
const HEADSHOT_MULT := 1.5 # PvP headshots (the campaign's multiplier is tuned for infected)
const DAMAGE_MULT := 0.85 # every gun hits a little softer on people than on infected

## The arena, built by scripts/level/arena_builder.gd. Same keys as a
## campaign chapter (data/campaign.gd) so the level's lighting, sky, fog and
## post-processing code all just work.
const ARENA := {
	"id": "pvp_kappa",
	"pvp": true,
	"title": "Kappa Relay",
	"subtitle": "Free-for-all",
	"objective": "FREE-FOR-ALL: first to 30 kills",
	"seed": 4242,
	"style": "arena",
	"route": [],
	"events": [],
	"rain": false,
	"daylight": true,
	"sky": "desert_sky.hdr",
	"sky_energy": 1.25,
	"ambient_color": Color(0.62, 0.6, 0.72),
	"ambient_mult": 1.3,
	"exposure_mult": 1.05,
	"moon_color": Color(1.0, 0.78, 0.6), # the low evening sun
	"fog_color": Color(0.55, 0.45, 0.5),
	"fog_density": 0.006,
	"smog": 0.0,
	"cars": 0,
	"burning": 0,
	"lamp_spacing": 30.0,
	"backdrop": [],
}

## Hollow Star: the purpose-built free-for-all map (scripts/level/ship_builder.gd),
## a derelict carrier in orbit, with three lanes, a hangar with high ground and
## two spawn decks.
const SHIP := {
	"id": "pvp_hollow_star",
	"pvp": true,
	"title": "Hollow Star",
	"subtitle": "Free-for-all",
	"objective": "FREE-FOR-ALL: first to 30 kills",
	"seed": 7177,
	"style": "ship",
	"space": true, # starfield and planet outside the windows; normal gravity aboard
	"space_ambient": 0.85,
	"route": [],
	"events": [],
	"rain": false,
	"daylight": false,
	"backdrop": ["space", "galaxy"],
	"ambient_color": Color(0.55, 0.6, 0.72),
	"moon_color": Color(1.0, 0.95, 0.88),
	"moon_energy": 1.2,
	"fog_color": Color(0.3, 0.36, 0.45),
	"fog_density": 0.002,
	"smog": 0.0,
	"cars": 0,
	"burning": 0,
	"lamp_spacing": 30.0,
}

## The map list for the PvP lobby (index saved in settings "pvp_map").
const MAPS := [SHIP, ARENA]


static func map(index: int) -> Dictionary:
	return MAPS[clampi(index, 0, MAPS.size() - 1)]


## Guns allowed in class builds (hitscan only: no launchers, flamers or wonder weapons).
const PRIMARIES := ["rifle", "ak47", "smg", "shotgun", "auto_shotgun", "sniper", "akimbo_smg"]
const SECONDARIES := ["pistol", "revolver", "akimbo_revolver"]
const LETHALS := ["frag", "none"]

## Three perk tiers; pick one from each (like a create-a-class).
const PERKS := [
	{
		"lightweight": {"name": "Lightweight", "desc": "Move 10% faster and take no fall damage."},
		"scavenger": {"name": "Scavenger", "desc": "Every kill refills your magazine and spare ammo."},
		"flak": {"name": "Flak Jacket", "desc": "Take half damage from explosions."},
	},
	{
		"quickdraw": {"name": "Quickdraw", "desc": "Aim down sights 40% faster."},
		"fast_hands": {"name": "Fast Hands", "desc": "Reload and swap weapons 40% faster."},
		"steady": {"name": "Steady Aim", "desc": "35% tighter hip-fire spread and 25% less recoil."},
	},
	{
		"ghost": {"name": "Ghost", "desc": "You never show on enemy radar, even when firing or when they call a UAV."},
		"marathon": {"name": "Marathon", "desc": "Unlimited sprint, and faster tactical sprint."},
		"toughness": {"name": "Toughness", "desc": "Your aim barely flinches when you're shot, and health comes back sooner."},
	},
]

## Ready-made builds; the "Custom" class is edited in the menu and saved in settings.
const CLASSES := [
	{"name": "Assault", "primary": "rifle", "secondary": "pistol", "lethal": "frag", "perks": ["scavenger", "steady", "toughness"],
		"desc": "Pulse carbine for every range, a frag for the corner campers."},
	{"name": "Rusher", "primary": "smg", "secondary": "pistol", "lethal": "frag", "perks": ["lightweight", "quickdraw", "marathon"],
		"desc": "Sprint, slide, shoot first. Wins every fight inside 15 metres."},
	{"name": "Marksman", "primary": "sniper", "secondary": "revolver", "lethal": "none", "perks": ["lightweight", "quickdraw", "ghost"],
		"desc": "One shot, one kill, never on the radar."},
	{"name": "Breacher", "primary": "shotgun", "secondary": "revolver", "lethal": "frag", "perks": ["flak", "fast_hands", "marathon"],
		"desc": "Clear rooms. The magnum covers whatever the shells can't reach."},
	{"name": "Gunslinger", "primary": "akimbo_smg", "secondary": "akimbo_revolver", "lethal": "frag", "perks": ["scavenger", "fast_hands", "toughness"],
		"desc": "Two of everything. Hip fire only, all day."},
]

## Kills in a row without dying.
const STREAKS := {
	3: {"id": "uav", "name": "UAV", "desc": "Every enemy shows on your radar for 25 seconds."},
	5: {"id": "overclock", "name": "Overclock", "desc": "Faster fire rate and reloads for 20 seconds."},
	7: {"id": "aegis", "name": "Aegis Plating", "desc": "Take 40% less damage until you die."},
}

const MEDALS := {2: "DOUBLE KILL", 3: "TRIPLE KILL", 4: "FURY KILL", 5: "FRENZY KILL"}


static func perk_info(id: String) -> Dictionary:
	for tier in PERKS:
		if tier.has(id):
			return tier[id]
	return {"name": id, "desc": ""}


static func perk_tier(id: String) -> int:
	for i in PERKS.size():
		if PERKS[i].has(id):
			return i
	return -1
