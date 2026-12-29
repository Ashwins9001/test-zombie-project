extends RefCounted
## Static game data: weapons, shop items, enemy types and money rules.
## Rebalance the game by editing numbers here; no other code needs to change.
##
## Usage from any script:  const Catalog = preload("res://data/catalog.gd")
##                         var w: Dictionary = Catalog.WEAPONS["smg"]

# slot 0 = primary, 1 = sidearm, 2 = special (found in the world, limited ammo).
# kind: gun | beam | launcher | flame | sword
# reserve = spare ammo carried (-1 means unlimited). Specials have no reserve.
# spread / move_spread are in radians (accuracy standing still / while moving).
# pierce = how many enemies one bullet can pass through.
# ads_fov = camera field of view while aiming down sights (0 = can't aim).
const WEAPONS := {
	"pistol": {
		"name": "VK-9 Sidearm", "slot": 1, "kind": "gun", "model": "pistol", "sound": "shot_pistol",
		"damage": 28.0, "rate": 0.14, "auto": false, "mag": 15, "reserve": -1, "reload": 1.4,
		"spread": 0.008, "move_spread": 0.025, "pellets": 1, "range": 80.0, "recoil": 0.012, "pierce": 1,
		"ads_fov": 62.0,
	},
	"revolver": {
		"name": "Hammer Magnum", "slot": 1, "kind": "gun", "model": "revolver", "sound": "shot_magnum",
		"damage": 85.0, "rate": 0.32, "auto": false, "mag": 6, "reserve": -1, "reload": 2.0,
		"spread": 0.004, "move_spread": 0.03, "pellets": 1, "range": 100.0, "recoil": 0.06, "pierce": 3,
		"ads_fov": 58.0,
	},
	"akimbo_revolver": {
		"name": "Twin Hammers", "slot": 1, "kind": "gun", "model": "revolver", "sound": "shot_magnum",
		"damage": 80.0, "rate": 0.17, "auto": false, "mag": 12, "reserve": -1, "reload": 2.6,
		"spread": 0.012, "move_spread": 0.035, "pellets": 1, "range": 90.0, "recoil": 0.03, "pierce": 3,
		"ads_fov": 0.0, "akimbo": true,
		"desc": "A magnum in each hand. Click as fast as you like; they take turns.",
	},
	"akimbo_smg": {
		"name": "Twin Wasps", "slot": 0, "kind": "gun", "model": "smg", "sound": "shot_smg",
		"damage": 19.0, "rate": 0.04, "auto": true, "mag": 100, "reserve": 800, "reload": 2.6,
		"spread": 0.035, "move_spread": 0.05, "pellets": 1, "range": 60.0, "recoil": 0.005, "pierce": 1,
		"ads_fov": 0.0, "akimbo": true,
		"desc": "Two PDWs, hip fire only. A wall of lead at close range.",
	},
	"smg": {
		"name": "Wasp PDW", "slot": 0, "kind": "gun", "model": "smg", "sound": "shot_smg",
		"damage": 20.0, "rate": 0.065, "auto": true, "mag": 50, "reserve": 650, "reload": 2.0,
		"spread": 0.02, "move_spread": 0.04, "pellets": 1, "range": 70.0, "recoil": 0.006, "pierce": 1,
		"ads_fov": 62.0,
	},
	"shotgun": {
		"name": "Breacher Shotgun", "slot": 0, "kind": "gun", "model": "shotgun", "sound": "shot_shotgun",
		"damage": 22.0, "rate": 0.85, "auto": false, "mag": 8, "reserve": 72, "reload": 2.6,
		"spread": 0.075, "move_spread": 0.09, "pellets": 9, "range": 35.0, "recoil": 0.08, "pierce": 1,
		"ads_fov": 66.0,
	},
	"rifle": {
		"name": "AR-77 Pulse Carbine", "slot": 0, "kind": "gun", "model": "rifle", "sound": "shot_rifle",
		"damage": 33.0, "rate": 0.09, "auto": true, "mag": 40, "reserve": 360, "reload": 2.3,
		"spread": 0.009, "move_spread": 0.035, "pellets": 1, "range": 120.0, "recoil": 0.01, "pierce": 2,
		"ads_fov": 34.0, "scope": "acog",
	},
	"ak47": {
		"name": "AK-47", "slot": 0, "kind": "gun", "model": "ak47", "sound": "shot_ak",
		"damage": 44.0, "rate": 0.105, "auto": true, "mag": 30, "reserve": 300, "reload": 2.5,
		"spread": 0.013, "move_spread": 0.042, "pellets": 1, "range": 110.0, "recoil": 0.026, "pierce": 2,
		"ads_fov": 54.0, "desc": "Heavy 7.62 rounds on full auto. Hits harder than the carbine and kicks like it.",
	},
	"auto_shotgun": {
		"name": "Riot Cannon", "slot": 0, "kind": "gun", "model": "auto_shotgun", "sound": "shot_shotgun",
		"damage": 20.0, "rate": 0.28, "auto": true, "mag": 10, "reserve": 90, "reload": 3.0,
		"spread": 0.085, "move_spread": 0.1, "pellets": 10, "range": 35.0, "recoil": 0.055, "pierce": 1,
		"ads_fov": 66.0,
	},
	"sniper": {
		"name": "Longwatch Rail Rifle", "slot": 0, "kind": "gun", "model": "sniper", "sound": "shot_sniper",
		"damage": 260.0, "rate": 1.35, "auto": false, "mag": 8, "bolt_action": true, "reserve": 96, "reload": 3.4,
		"spread": 0.0005, "move_spread": 0.05, "pellets": 1, "range": 420.0, "recoil": 0.09, "pierce": 6,
		"blast_radius": 3.5, "blast_damage": 160.0, # explosive rounds: burst on impact
		"ads_fov": 18.0, "scope": true, "hip_penalty": 3.5,
		"ads_time": 0.34, "weight": 0.86, "kick": 2.8, # a heavy rifle: slow to shoulder, slows you down, hits like a truck
		"desc": "Anti-materiel rail rifle. Slow, heavy, and nothing walks away from it.",
	},
	"dmr": {
		"name": "Vanta Marksman", "slot": 0, "kind": "gun", "model": "dmr", "sound": "shot_magnum",
		"damage": 72.0, "rate": 0.22, "auto": false, "mag": 20, "reserve": 160, "reload": 2.5,
		"spread": 0.003, "move_spread": 0.03, "pellets": 1, "range": 160.0, "recoil": 0.045, "pierce": 3,
		"ads_fov": 40.0, "desc": "Semi-automatic marksman rifle. Fast, accurate, hits like a magnum.",
	},
	"lmg": {
		"name": "Bulwark LMG", "slot": 0, "kind": "gun", "model": "lmg", "sound": "shot_rifle",
		"damage": 30.0, "rate": 0.075, "auto": true, "mag": 120, "reserve": 480, "reload": 4.2,
		"spread": 0.022, "move_spread": 0.06, "pellets": 1, "range": 100.0, "recoil": 0.014, "pierce": 2,
		"ads_fov": 55.0, "desc": "A 120-round drum. Plant your feet and hold the line.",
	},
	"machine_pistol": {
		"name": "Kite Machine Pistol", "slot": 1, "kind": "gun", "model": "machine_pistol", "sound": "shot_smg",
		"damage": 16.0, "rate": 0.055, "auto": true, "mag": 30, "reserve": -1, "reload": 1.6,
		"spread": 0.03, "move_spread": 0.04, "pellets": 1, "range": 50.0, "recoil": 0.006, "pierce": 1,
		"ads_fov": 64.0, "desc": "Full-auto sidearm. Replaces your pistol. Unlimited spare mags.",
	},
	# Ripcord Sawcarbine: a carbine with a chain blade under the barrel. Left
	# click fires; hold right click to rev the blade (no fuel: it never runs dry).
	"sawcarbine": {
		"name": "Ripcord Sawcarbine", "slot": 0, "kind": "sawgun", "model": "sawcarbine", "sound": "shot_rifle",
		"damage": 30.0, "rate": 0.085, "auto": true, "mag": 45, "reserve": 360, "reload": 2.4,
		"spread": 0.012, "move_spread": 0.04, "pellets": 1, "range": 100.0, "recoil": 0.011, "pierce": 2,
		"ads_fov": 0.0, "saw_damage": 280.0, "saw_range": 2.2,
		"desc": "Carbine with a chain blade underneath. Shoot, then hold right click and carve.",
	},
	# ---- Heavy melee (primary slot). Short reach, brutal hits; kills tear them apart.
	"cleaver": {
		"name": "Butcher Cleaver", "slot": 0, "kind": "melee", "model": "cleaver", "sound": "sword_swing",
		"damage": 150.0, "mag": 1, "reserve": -1, "auto": true, "range": 2.0, "force": 6.0,
		"swing": 0.62, "gib": 0.7, "ads_fov": 0.0,
		"desc": "A heavy cleaver. Fast chops; every third one takes a limb.",
	},
	"sledge": {
		"name": "Breach Sledge", "slot": 0, "kind": "melee", "model": "sledge", "sound": "sword_swing",
		"damage": 260.0, "mag": 1, "reserve": -1, "auto": true, "range": 2.2, "force": 16.0,
		"swing": 1.0, "gib": 0.9, "ads_fov": 0.0,
		"desc": "A demolition sledgehammer. Slow. Nothing gets back up.",
	},
	# Thunder Maul (original design): a storm-forged hammer with copper coils
	# round the head. Heavy hits (third and fourth in a combo) crack down a
	# lightning shockwave that throws back everything round the target.
	"stormmaul": {
		"name": "Thunder Maul", "slot": 0, "kind": "melee", "model": "stormmaul", "sound": "sword_swing",
		"damage": 210.0, "mag": 1, "reserve": -1, "auto": true, "range": 2.3, "force": 14.0,
		"swing": 0.9, "gib": 0.6, "ads_fov": 0.0, "shock_radius": 4.5, "shock_damage": 130.0,
		"desc": "Storm hammer. Every heavy blow calls down a lightning shockwave.",
	},
	# Ember Glaive (original design): a long polearm with a curved blade that
	# glows like a forge. Long reach, wide sweeps, and it sets them alight.
	"emberglaive": {
		"name": "Ember Glaive", "slot": 0, "kind": "melee", "model": "emberglaive", "sound": "sword_swing",
		"damage": 125.0, "mag": 1, "reserve": -1, "auto": true, "range": 3.3, "force": 7.0,
		"swing": 0.6, "gib": 0.55, "ads_fov": 0.0, "burn_damage": 18.0, "burn_time": 4.0, "polearm": true,
		"desc": "Forge-hot polearm. Long sweeping cuts that leave them burning.",
	},
	"machete": {
		"name": "Ash Machete", "slot": 0, "kind": "melee", "model": "machete", "sound": "sword_swing",
		"damage": 115.0, "mag": 1, "reserve": -1, "auto": true, "range": 1.9, "force": 4.0,
		"swing": 0.48, "gib": 0.5, "ads_fov": 0.0,
		"desc": "Light and quick. Cuts through necks.",
	},
	# Solace Arc Blade (original design): a single straight amber hard-light
	# blade on an angular hilt. Left click: melee combo. Right click: throw a
	# crescent slash-wave that cuts through everything in a line.
	"arcblade": {
		"name": "Solace Arc Blade", "slot": 0, "kind": "arcblade", "model": "arcblade", "sound": "sword_swing",
		"damage": 170.0, "mag": 1, "reserve": -1, "auto": true, "range": 2.3, "force": 9.0,
		"swing": 0.55, "gib": 0.8, "ads_fov": 0.0,
		"wave_damage": 140.0, "wave_range": 22.0, "wave_width": 1.8, "wave_cd": 1.3,
		"desc": "Hard-light blade. Left click to cut; right click to hurl a slash-wave down the street.",
	},
	# ---- Heavy starters (primary slot, refillable at ammo piles)
	# Revenant Chainsaw Gun (original design): a chain-bladed greatsword with
	# twin bolt barrels along its spine. Left click: heavy explosive-tipped
	# bolts. Hold right click: the chain screams up and you carve in combos.
	"chainsword": {
		"name": "Revenant Chainsaw Gun", "slot": 0, "kind": "chainsword", "model": "chainsword", "sound": "shot_launcher",
		"damage": 62.0, "rate": 0.2, "mag": 24, "reserve": 192, "reload": 2.5, "auto": true, "range": 90.0,
		"spread": 0.01, "move_spread": 0.035, "pellets": 1, "recoil": 0.035, "pierce": 1, "kick": 0.25,
		"blast_radius": 1.6, "blast_damage": 45.0,
		"swing_damage": 140.0, "swing_range": 2.6, "saw_damage": 240.0, "force": 6.0, "ads_fov": 0.0,
		"desc": "Chain-bladed greatsword with twin bolt barrels. Left click fires bursting bolts; hold right click to rev the chain and carve.",
	},
	"torch": {
		"name": "Hellfire Projector", "slot": 0, "kind": "flame", "model": "torch", "sound": "flame_loop",
		"damage": 55.0, "mag": 100, "reserve": 300, "reload": 2.4, "drain": 9.0, "range": 8.5, "auto": true,
		"ads_fov": 0.0, "desc": "A flamethrower. Hold to spray fire; everything in the cone burns.",
	},
	"helion": {
		"name": "Helion Charge Laser", "slot": 0, "kind": "charge", "model": "helion", "sound": "orb_fire",
		"damage": 70.0, "charge_damage": 650.0, "charge_time": 1.2, "mag": 8, "reserve": 48, "reload": 2.6,
		"range": 140.0, "pierce": 12, "auto": false, "ads_fov": 45.0,
		"desc": "Hold to charge, release to fire a piercing laser. A full charge cuts through a whole street.",
	},
	"rocket": {
		"name": "Grimhammer Rocket Launcher", "slot": 0, "kind": "rocket", "model": "rocket", "sound": "rocket_fire",
		"damage": 600.0, "rate": 0.9, "mag": 1, "reserve": 14, "reload": 2.2, "radius": 7.0, "auto": false,
		"ads_fov": 55.0, "desc": "Fires a rocket that explodes on impact. Don't use it point blank.",
	},
	# ---- Specials: found in the world, limited ammo, can't be refilled.
	"lance": {
		"name": "Lumen Lance", "slot": 2, "kind": "beam", "model": "lance", "sound": "laser_loop",
		"damage": 140.0, "mag": 100, "reserve": 0, "drain": 11.0, "range": 60.0, "pierce": 8, "auto": true,
		"ads_fov": 0.0, "desc": "Hold to fire a burning beam that cuts through everything in a line.",
	},
	# Wonder weapons (one case per chapter: pick one of the three).
	"singularity": {
		"name": "Singularity Blaster", "slot": 2, "kind": "wonder", "wonder": "blackhole", "model": "singularity", "sound": "launcher",
		"damage": 0.0, "rate": 1.4, "mag": 5, "reserve": 0, "auto": false, "ads_fov": 0.0,
		"desc": "Fires a black hole that drags in and crushes every infected nearby. 5 rounds.",
	},
	"puppeteer": {
		"name": "Puppeteer", "slot": 2, "kind": "wonder", "wonder": "control", "model": "puppeteer", "sound": "laser",
		"damage": 0.0, "rate": 1.0, "mag": 1, "reserve": 0, "auto": false, "ads_fov": 0.0,
		"desc": "One shot. Every infected caught in the burst turns on its own kind for 25 seconds.",
	},
	"chronos": {
		"name": "Chronos Lance", "slot": 2, "kind": "wonder", "wonder": "freeze", "model": "chronos", "sound": "laser",
		"damage": 0.0, "rate": 1.0, "mag": 3, "reserve": 0, "auto": false, "ads_fov": 0.0,
		"desc": "Stops time around you for 8 seconds. They can't move. You can. 3 charges.",
	},
	"ripsaw": {
		"name": "Ripsaw", "slot": 2, "kind": "launcher", "model": "ripsaw", "sound": "launcher",
		"damage": 380.0, "rate": 0.75, "mag": 10, "reserve": 0, "auto": false,
		"saw_damage": 260.0, "fuel": 100.0, "saw_drain": 4.0, "saw_regen": 6.0, # the saw refuels while idle
		"ads_fov": 0.0, "desc": "Left click lobs explosive shells. Hold right click to rev the chainsaw.",
	},
	"furnace": {
		"name": "Furnace", "slot": 2, "kind": "flame", "model": "furnace", "sound": "flame_loop",
		"damage": 70.0, "mag": 100, "reserve": 0, "drain": 8.0, "range": 8.0, "auto": true,
		"ads_fov": 0.0, "desc": "Hold to spray fire. Sets everything in the cone alight.",
	},
	"breaker": {
		"name": "Breaker Blade", "slot": 2, "kind": "sword", "model": "breaker", "sound": "sword_swing",
		"damage": 90.0, "charge_damage": 260.0, "force": 7.0, "charge_force": 24.0, "charge_time": 1.0,
		"mag": 30, "reserve": 0, "auto": false, "range": 3.4,
		"ads_fov": 0.0, "desc": "Hold to charge, release to swing. A full charge launches enemies across the street.",
	},
}

## Guns on the rack in the chapter 1 shelter. Take one, swap any time.
const STARTER_WEAPONS := ["arcblade", "chainsword", "sawcarbine", "smg", "akimbo_smg", "shotgun", "sniper", "rifle", "ak47", "dmr", "lmg", "torch", "helion", "rocket", "cleaver", "sledge", "machete", "machine_pistol", "stormmaul", "emberglaive"]
## Guns that turn up as random drops (crates, fallen troopers, power-up caches).
const DROP_WEAPONS := ["smg", "shotgun", "rifle", "ak47", "dmr", "lmg", "sawcarbine", "auto_shotgun", "sniper", "machine_pistol", "cleaver", "sledge", "machete", "akimbo_smg", "arcblade", "stormmaul", "emberglaive"]
## Specials that can turn up in side alleys and boss arenas.
const SPECIAL_WEAPONS := ["lance", "ripsaw", "furnace", "breaker"]

# What the between-chapter shop sells. kind: weapon | item | upgrade
const SHOP_ITEMS := [
	{"id": "smg", "kind": "weapon", "price": 300, "desc": "Fast-firing and light. Big magazine, weak bullets."},
	{"id": "shotgun", "kind": "weapon", "price": 350, "desc": "Devastating up close. Clears a doorway in one shot."},
	{"id": "sniper", "kind": "weapon", "price": 450, "desc": "Scoped, huge damage, pierces a whole line of them."},
	{"id": "rifle", "kind": "weapon", "price": 900, "desc": "Accurate full-auto with a 4x prism scope."},
	{"id": "ak47", "kind": "weapon", "price": 950, "desc": "Hard-hitting 7.62 full-auto on iron sights. Kicks hard."},
	{"id": "auto_shotgun", "kind": "weapon", "price": 1200, "desc": "Semi-automatic shotgun. Hordes evaporate."},
	{"id": "chainsword", "kind": "weapon", "price": 400, "desc": "Greatsword with a chainsaw edge. Unlimited use."},
	{"id": "torch", "kind": "weapon", "price": 700, "desc": "Flamethrower. Refill fuel at ammo piles."},
	{"id": "helion", "kind": "weapon", "price": 1000, "desc": "Charge-up laser that pierces everything."},
	{"id": "rocket", "kind": "weapon", "price": 1300, "desc": "Rocket launcher. Huge blast radius."},
	{"id": "revolver", "kind": "weapon", "price": 500, "desc": "Replaces your pistol. Slow, brutal, unlimited ammo."},
	{"id": "akimbo_revolver", "kind": "weapon", "price": 900, "desc": "Two magnums at once. Replaces your sidearm."},
	{"id": "akimbo_smg", "kind": "weapon", "price": 800, "desc": "Two PDWs, hip fire only. Shreds anything close."},
	{"id": "medkit", "kind": "item", "name": "Trauma Kit", "price": 250, "max": 1, "desc": "Hold H for 3 seconds to heal most of your missing health. Can also get you back up."},
	{"id": "pills", "kind": "item", "name": "Combat Stim", "price": 150, "max": 1, "desc": "Press Q: +40 health and 6 seconds of unlimited stamina. Can also get you back up."},
	{"id": "grenade", "kind": "item", "name": "Frag Grenade", "price": 200, "max": 2, "desc": "Press X to throw. Explodes after 2 seconds."},
	{"id": "molotov", "kind": "item", "name": "Firebomb", "price": 250, "max": 1, "desc": "Press F to throw. Sets an area on fire for 8 seconds."},
	{"id": "armor", "kind": "upgrade", "name": "Ballistic Plating", "price": 450, "max": 1, "desc": "Take 25% less damage. Lost if you go down."},
]

# hp is scaled up 10% per chapter. walk = wandering speed, run = chasing speed (m/s).
# ranged enemies: proj = projectile type, proj_rate = seconds between volleys.
const ENEMIES := {
	"husk": {"name": "Husk", "hp": 45.0, "walk": 1.0, "run": 4.6, "damage": 2.0, "attack_rate": 1.0, "scale": 1.0, "reward": 10},
	"sporer": {"name": "Sporer", "hp": 90.0, "walk": 0.8, "run": 2.4, "damage": 5.0, "attack_rate": 1.2, "scale": 1.12, "reward": 50,
		"proj": "spore", "proj_rate": 3.2, "keep_away": 14.0},
	"needler": {"name": "Needler", "hp": 110.0, "walk": 1.2, "run": 4.2, "damage": 4.0, "attack_rate": 1.0, "scale": 1.0, "reward": 50,
		"proj": "needle", "proj_rate": 2.6, "keep_away": 16.0},
	"stalker": {"name": "Stalker", "hp": 160.0, "walk": 2.0, "run": 6.6, "damage": 12.0, "attack_rate": 0.8, "scale": 0.95, "reward": 60},
	"wisp": {"name": "Wisp", "hp": 60.0, "walk": 2.0, "run": 5.5, "damage": 0.0, "attack_rate": 1.0, "scale": 1.0, "reward": 40,
		"proj": "orb", "proj_rate": 2.0, "keep_away": 10.0},
	# Phaser: blinks out in a burst of violet static and reappears right behind you.
	"phaser": {"name": "Phaser", "hp": 85.0, "walk": 1.4, "run": 3.4, "damage": 8.0, "attack_rate": 0.9, "scale": 1.06, "reward": 60},
	# Berserker: an armoured husk in what's left of a trooper's plate; attacks in frenzied 4-hit flurries.
	"berserker": {"name": "Berserker", "hp": 220.0, "walk": 1.5, "run": 5.2, "damage": 5.0, "attack_rate": 0.28, "scale": 1.12, "reward": 70},
	# Glass Flats chasers (The Run): built to run down a moving war rig.
	# Dune Runner: sun-bleached, wrapped in rags and goggles, sprints at 12 m/s.
	"runner": {"name": "Dune Runner", "hp": 55.0, "walk": 2.0, "run": 12.0, "damage": 4.0, "attack_rate": 0.7, "scale": 0.95, "reward": 20, "chaser": true},
	# Ravager: a hulk grown through with black glass; rams the rig.
	"ravager": {"name": "Ravager", "hp": 420.0, "walk": 1.5, "run": 11.0, "damage": 14.0, "attack_rate": 1.4, "scale": 1.35, "reward": 90, "chaser": true},
	# Leaper: long limbs, red eyes; jumps up onto the rig's bed.
	"leaper": {"name": "Leaper", "hp": 90.0, "walk": 2.0, "run": 10.5, "damage": 7.0, "attack_rate": 0.8, "scale": 1.05, "reward": 40, "chaser": true},
	# Hexer: a spellcaster. Keeps its distance and casts a glowing sigil under
	# you; a second later it erupts (move!). Every few casts it calls a ring of them.
	"hexer": {"name": "Hexer", "hp": 120.0, "walk": 1.0, "run": 3.2, "damage": 6.0, "attack_rate": 1.0, "scale": 1.05, "reward": 70,
		"keep_away": 15.0, "cast_rate": 4.5, "cast_damage": 26.0, "cast_radius": 2.8, "cast_delay": 1.15},
	# Skitter: small, starved and quick; comes in packs inside the hordes.
	"skitter": {"name": "Skitter", "hp": 40.0, "walk": 2.2, "run": 9.0, "damage": 4.0, "attack_rate": 0.45, "scale": 0.74, "reward": 15, "chaser": true},
	# Shellback: a hunched brute with a slab of bone plate grown over its
	# chest and head. Shots from the front barely scratch it: flank it.
	"shellback": {"name": "Shellback", "hp": 380.0, "walk": 1.2, "run": 4.2, "damage": 16.0, "attack_rate": 1.5, "scale": 1.2, "reward": 80,
		"front_armor": 0.35},
	# Listener (The Ascent's deep cave): eyeless, hunts by sound. Walk past it and
	# it never knows you're there; run, shoot an unsuppressed gun or brush past it
	# and it charges. Hits hard.
	"listener": {"name": "Listener", "hp": 260.0, "walk": 1.0, "run": 7.6, "damage": 28.0, "attack_rate": 1.1, "scale": 1.1, "reward": 80, "blind": true},
	"screamer": {"name": "Screamer", "hp": 70.0, "walk": 1.0, "run": 7.0, "damage": 6.0, "attack_rate": 0.7, "scale": 0.95, "reward": 40},
	# Bosses
	"shrieker": {"name": "The Shrieker", "hp": 2400.0, "walk": 2.0, "run": 6.2, "damage": 14.0, "attack_rate": 1.2, "scale": 1.5, "reward": 300,
		"boss": true, "desc": "It doesn't hunt you. It calls everything else to hunt you."},
	"behemoth": {"name": "The Behemoth", "hp": 3400.0, "walk": 2.0, "run": 4.4, "damage": 22.0, "attack_rate": 1.8, "scale": 1.75, "reward": 400,
		"boss": true, "proj": "rock", "proj_rate": 5.0,
		"desc": "It was a bus driver once. The Bloom kept feeding it."},
	"matriarch": {"name": "The Matriarch", "hp": 2900.0, "walk": 1.2, "run": 2.0, "damage": 18.0, "attack_rate": 1.6, "scale": 1.9, "reward": 400,
		"boss": true, "proj": "spore", "proj_rate": 2.4,
		"desc": "The Bloom's mother node. Everything nearby answers her call."},
}

## How much each projectile hurts, how fast it flies and whether gravity pulls it.
const PROJECTILES := {
	"spore": {"damage": 7.0, "speed": 15.0, "gravity": 12.0, "radius": 0.25, "splash": 3.0},
	"needle": {"damage": 5.0, "speed": 30.0, "gravity": 0.0, "radius": 0.08, "splash": 0.0},
	"orb": {"damage": 6.0, "speed": 13.0, "gravity": 0.0, "radius": 0.2, "splash": 0.0},
	"rock": {"damage": 18.0, "speed": 22.0, "gravity": 14.0, "radius": 0.5, "splash": 2.5},
}

const MONEY := {
	"start": 800,          # cash at the start of a campaign
	"chapter_bonus": 300,  # everyone gets this for reaching a shelter
	"alive_bonus": 150,    # extra if you were still alive at the end
}

const HEADSHOT_MULTIPLIER := 3.0
const MAX_HEALTH := 100.0


## Gunsmith attachments: what fits each gun, slot by slot. The first entry of
## each slot is the default. "factory" means the optic the gun ships with.
const ATTACH_NAMES := {
	"iron": "Iron sights", "reddot": "Red dot", "holo": "Holographic", "acog": "4x prism scope", "factory": "Factory scope",
	"none": "None", "silencer": "Suppressor", "standard": "Standard", "extended": "Extended (+50%)", "launcher": "Grenade launcher",
}
const ATTACH_SLOTS := [["optic", "OPTIC"], ["muzzle", "MUZZLE"], ["mag", "MAGAZINE"], ["under", "UNDERBARREL"]]
const GUN_ATTACH := {
	"pistol": {"optic": ["iron", "reddot"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"]},
	"machine_pistol": {"optic": ["iron", "reddot"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"]},
	"smg": {"optic": ["reddot", "iron", "holo"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"]},
	"rifle": {"optic": ["acog", "iron", "reddot", "holo"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"], "under": ["none", "launcher"]},
	"ak47": {"optic": ["iron", "reddot", "holo"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"], "under": ["none", "launcher"]},
	"dmr": {"optic": ["factory", "iron", "reddot", "holo"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"], "under": ["none", "launcher"]},
	"lmg": {"optic": ["iron", "reddot", "holo"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"]},
	"sniper": {"optic": ["factory"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"]},
	"shotgun": {"optic": ["iron", "reddot", "holo"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"]},
	"auto_shotgun": {"optic": ["iron", "reddot", "holo"], "muzzle": ["none", "silencer"], "mag": ["standard", "extended"]},
}
## ADS zoom with each optic (the gun's own ads_fov is used for "factory"/"acog").
const OPTIC_FOV := {"iron": 56.0, "reddot": 52.0, "holo": 50.0}


## A weapon's stats with its Gunsmith attachments applied: the extended mag,
## suppressor (silent: the infected don't hear it), optic zoom and the
## underbarrel launcher. `attach` is {slot: choice} (see Armory.attachments).
static func weapon_with(id: String, attach: Dictionary) -> Dictionary:
	var w: Dictionary = weapon(id)
	if attach.is_empty() or not GUN_ATTACH.has(id):
		return w
	w = w.duplicate()
	if attach.get("mag", "standard") == "extended" and w.has("mag"):
		w["mag"] = int(round(float(w["mag"]) * 1.5))
		w["reload"] = float(w["reload"]) * 1.1
	if attach.get("muzzle", "none") == "silencer":
		w["silenced"] = true
		w["damage"] = float(w["damage"]) * 0.95
	var optic := String(attach.get("optic", (GUN_ATTACH[id]["optic"] as Array)[0]))
	if OPTIC_FOV.has(optic):
		# A red dot / holo works like the ACOG: aimed in, the HUD shows the
		# sight picture (hud.gd scope overlay); irons use the gun model.
		w["scope"] = optic if optic in ["reddot", "holo"] else false
		var base_fov := float(w.get("ads_fov", 0.0))
		w["ads_fov"] = maxf(base_fov, float(OPTIC_FOV[optic])) if base_fov > 0.0 else 0.0
	if attach.get("under", "none") == "launcher":
		w["launcher"] = true
	return w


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
