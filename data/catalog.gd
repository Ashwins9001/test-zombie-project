extends RefCounted
## Static game data: weapons, shop items, enemy types and money rules.
## Rebalance the game by editing numbers here; no other code needs to change.
##
## Usage from any script:  const Catalog = preload("res://data/catalog.gd")
##                         var w: Dictionary = Catalog.WEAPONS["smg"]

# slot 0 = primary weapon, slot 1 = sidearm.
# reserve = spare ammo carried (-1 means unlimited).
# spread / move_spread are in radians (accuracy standing still / while moving).
# pierce = how many zombies one bullet can pass through.
const WEAPONS := {
	"pistol": {
		"name": "Service Pistol", "slot": 1, "model": "pistol", "sound": "shot_pistol",
		"damage": 28.0, "rate": 0.14, "auto": false, "mag": 15, "reserve": -1, "reload": 1.4,
		"spread": 0.008, "move_spread": 0.025, "pellets": 1, "range": 80.0, "recoil": 0.012, "pierce": 1,
	},
	"revolver": {
		"name": "Magnum Revolver", "slot": 1, "model": "revolver", "sound": "shot_magnum",
		"damage": 85.0, "rate": 0.32, "auto": false, "mag": 6, "reserve": -1, "reload": 2.0,
		"spread": 0.004, "move_spread": 0.03, "pellets": 1, "range": 100.0, "recoil": 0.04, "pierce": 3,
	},
	"smg": {
		"name": "Compact SMG", "slot": 0, "model": "smg", "sound": "shot_smg",
		"damage": 20.0, "rate": 0.065, "auto": true, "mag": 50, "reserve": 650, "reload": 2.0,
		"spread": 0.02, "move_spread": 0.04, "pellets": 1, "range": 70.0, "recoil": 0.006, "pierce": 1,
	},
	"shotgun": {
		"name": "Pump Shotgun", "slot": 0, "model": "shotgun", "sound": "shot_shotgun",
		"damage": 22.0, "rate": 0.85, "auto": false, "mag": 8, "reserve": 72, "reload": 2.6,
		"spread": 0.075, "move_spread": 0.09, "pellets": 9, "range": 35.0, "recoil": 0.05, "pierce": 1,
	},
	"rifle": {
		"name": "Assault Rifle", "slot": 0, "model": "rifle", "sound": "shot_rifle",
		"damage": 33.0, "rate": 0.09, "auto": true, "mag": 40, "reserve": 360, "reload": 2.3,
		"spread": 0.009, "move_spread": 0.035, "pellets": 1, "range": 120.0, "recoil": 0.01, "pierce": 2,
	},
	"auto_shotgun": {
		"name": "Combat Shotgun", "slot": 0, "model": "auto_shotgun", "sound": "shot_shotgun",
		"damage": 20.0, "rate": 0.28, "auto": true, "mag": 10, "reserve": 90, "reload": 3.0,
		"spread": 0.085, "move_spread": 0.1, "pellets": 10, "range": 35.0, "recoil": 0.04, "pierce": 1,
	},
	"sniper": {
		"name": "Hunting Rifle", "slot": 0, "model": "sniper", "sound": "shot_sniper",
		"damage": 160.0, "rate": 0.35, "auto": false, "mag": 15, "reserve": 150, "reload": 3.0,
		"spread": 0.002, "move_spread": 0.03, "pellets": 1, "range": 200.0, "recoil": 0.03, "pierce": 5,
	},
}

# What the between-chapter shop sells. kind: weapon | item | upgrade
const SHOP_ITEMS := [
	{"id": "smg", "kind": "weapon", "price": 400, "desc": "Fast-firing and light. Big magazine, weak bullets."},
	{"id": "shotgun", "kind": "weapon", "price": 450, "desc": "Devastating up close. Clears a doorway in one shot."},
	{"id": "rifle", "kind": "weapon", "price": 1100, "desc": "Accurate full-auto. Bullets punch through two zombies."},
	{"id": "auto_shotgun", "kind": "weapon", "price": 1300, "desc": "Semi-automatic shotgun. Hordes evaporate."},
	{"id": "sniper", "kind": "weapon", "price": 900, "desc": "Huge damage, pierces through a whole line of them."},
	{"id": "revolver", "kind": "weapon", "price": 500, "desc": "Replaces your pistol. Slow, brutal, unlimited ammo."},
	{"id": "medkit", "kind": "item", "name": "First Aid Kit", "price": 250, "max": 1, "desc": "Hold H for 3 seconds to heal most of your missing health. Can also revive yourself."},
	{"id": "pills", "kind": "item", "name": "Painkillers", "price": 120, "max": 1, "desc": "Press Q for an instant +40 health. Can also revive yourself."},
	{"id": "grenade", "kind": "item", "name": "Frag Grenade", "price": 200, "max": 2, "desc": "Press G to throw. Explodes after 2 seconds."},
	{"id": "molotov", "kind": "item", "name": "Molotov", "price": 250, "max": 1, "desc": "Press F to throw. Sets an area on fire for 8 seconds."},
	{"id": "armor", "kind": "upgrade", "name": "Kevlar Vest", "price": 450, "max": 1, "desc": "Take 25% less damage. Lost if you go down."},
]

# hp is scaled up 10% per chapter. walk = wandering speed, run = chasing speed (m/s).
const ENEMIES := {
	"common": {"hp": 50.0, "walk": 1.0, "run": 5.0, "damage": 3.0, "attack_rate": 1.0, "scale": 1.0, "reward": 10},
	"bloater": {"hp": 60.0, "walk": 0.8, "run": 2.2, "damage": 6.0, "attack_rate": 1.2, "scale": 1.12, "reward": 50},
	"leaper": {"hp": 180.0, "walk": 2.0, "run": 6.5, "damage": 5.0, "attack_rate": 0.5, "scale": 0.95, "reward": 60},
	"brute": {"hp": 2500.0, "walk": 2.0, "run": 6.0, "damage": 30.0, "attack_rate": 1.6, "scale": 1.7, "reward": 250},
}

const MONEY := {
	"start": 500,          # cash at the start of a campaign
	"chapter_bonus": 300,  # everyone gets this for reaching a safe room
	"alive_bonus": 150,    # extra if you were still alive at the end
}

const HEADSHOT_MULTIPLIER := 3.0
const MAX_HEALTH := 100.0


static func weapon(id: String) -> Dictionary:
	return WEAPONS.get(id, WEAPONS["pistol"])


static func shop_item(id: String) -> Dictionary:
	for it in SHOP_ITEMS:
		if it["id"] == id:
			return it
	return {}


static func item_name(id: String) -> String:
	if WEAPONS.has(id):
		return WEAPONS[id]["name"]
	var it := shop_item(id)
	return it.get("name", id)
