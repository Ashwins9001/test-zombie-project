extends RefCounted
## Survivor customisation: armour sets (tools/blender/armor_sets.py and the
## original kit in characters.py), paint jobs, trim colours and visor glows.
## A loadout is a small Dictionary saved in the settings and sent to the host
## when you join, so everyone sees your armour:
##   {"set": "vanguard", "paint": 3, "trim": 1, "visor": 0}

const Mat = preload("res://scripts/fx/materials.gd")

# suit: the body suit itself takes the paint (skin-tight sets).
# helmet: covers the head (hair hidden).
const SETS := {
	"ranger": {"name": "RANGER", "desc": "Colony security kit. Rebreather helmet, segmented plate, a pack full of spares.",
		"suit": false, "helmet": true},
	"vanguard": {"name": "VANGUARD", "desc": "Powered assault armour. Wraparound visor, a chest like a bulkhead, thrusters on the back.",
		"suit": false, "helmet": true},
	"wolf": {"name": "WOLFPLATE", "desc": "Blackened iron forged for a war nobody remembers. The helm has a snout and teeth.",
		"suit": false, "helmet": true},
	"shade": {"name": "SHADE SUIT", "desc": "A skin-tight black suit with glowing nodes. Nobody knows who issued it.",
		"suit": true, "helmet": false},
	"synchro": {"name": "SYNCHRO", "desc": "A glossy interface suit with neural clips at the temples and a core over the heart.",
		"suit": true, "helmet": false},
}
const SET_ORDER := ["ranger", "vanguard", "wolf", "shade", "synchro"]

# [name, colour, finish]  finish: worn | matte | metal | gloss | chrome
const PAINTS := [
	["Gunmetal", Color(0.36, 0.38, 0.41), "worn"],
	["Obsidian", Color(0.04, 0.04, 0.05), "gloss"],
	["Blood Iron", Color(0.22, 0.05, 0.04), "worn"],
	["Spartan Olive", Color(0.3, 0.36, 0.22), "matte"],
	["Arctic", Color(0.82, 0.85, 0.88), "matte"],
	["Royal Gold", Color(0.8, 0.6, 0.2), "metal"],
	["Night Violet", Color(0.28, 0.14, 0.45), "gloss"],
	["Unit Orange", Color(0.95, 0.42, 0.08), "gloss"],
	["Hazard Yellow", Color(0.92, 0.75, 0.1), "matte"],
	["Bone", Color(0.78, 0.72, 0.6), "matte"],
	["Crimson", Color(0.7, 0.05, 0.06), "gloss"],
	["Chrome", Color(0.8, 0.82, 0.85), "chrome"],
	["Cobalt", Color(0.1, 0.25, 0.65), "metal"],
	["Toxic Green", Color(0.3, 0.85, 0.2), "gloss"],
]
const TRIMS := [
	["Black", Color(0.05, 0.05, 0.06)],
	["Blood", Color(0.5, 0.04, 0.03)],
	["Gold", Color(0.85, 0.65, 0.2)],
	["White", Color(0.9, 0.9, 0.88)],
	["Neon Green", Color(0.35, 1.0, 0.3)],
	["Violet", Color(0.5, 0.2, 0.85)],
	["Orange", Color(1.0, 0.45, 0.1)],
	["Steel", Color(0.55, 0.57, 0.6)],
]
const VISORS := [
	["Gold", Color(1.0, 0.7, 0.2)],
	["Cyan", Color(0.3, 0.9, 1.0)],
	["Red", Color(1.0, 0.15, 0.1)],
	["Green", Color(0.4, 1.0, 0.35)],
	["Violet", Color(0.7, 0.3, 1.0)],
	["White", Color(0.95, 0.95, 1.0)],
	["Blue", Color(0.25, 0.45, 1.0)],
]

const DEFAULT := {"set": "ranger", "paint": 0, "trim": 0, "visor": 1}


static func sanitize(l) -> Dictionary:
	var d: Dictionary = DEFAULT.duplicate()
	if l is Dictionary:
		if SETS.has(String(l.get("set", ""))):
			d["set"] = String(l["set"])
		d["paint"] = clampi(int(l.get("paint", 0)), 0, PAINTS.size() - 1)
		d["trim"] = clampi(int(l.get("trim", 0)), 0, TRIMS.size() - 1)
		d["visor"] = clampi(int(l.get("visor", 1)), 0, VISORS.size() - 1)
	return d


static func paint_material(index: int) -> Material:
	var p: Array = PAINTS[index]
	var c: Color = p[1]
	match String(p[2]):
		"worn":
			return Mat.surface("rusty_metal_02", 0.8, c, 0.5, 0.7)
		"matte":
			return Mat.flat(c, 0.75, 0.05)
		"metal":
			return Mat.flat(c, 0.3, 0.9)
		"chrome":
			return Mat.flat(c, 0.06, 1.0)
		_:
			return Mat.flat(c, 0.15, 0.2) # gloss


static func trim_material(index: int) -> Material:
	return Mat.flat(TRIMS[index][1], 0.35, 0.5)


static func visor_material(index: int) -> Material:
	return Mat.emissive(VISORS[index][1], 3.0)


## The body suit for skin-tight sets: glossy, in the paint colour.
static func suit_material(index: int) -> Material:
	var c: Color = PAINTS[index][1]
	return Mat.flat(c.darkened(0.1), 0.18, 0.15)


## Humanoid.build() keys for a loadout, merged into the survivor's config.
static func body_config(l: Dictionary) -> Dictionary:
	l = sanitize(l)
	var s: Dictionary = SETS[l["set"]]
	var cfg := {"armor": paint_material(l["paint"]), "trim": trim_material(l["trim"]),
		"visor": visor_material(l["visor"]), "armor_set": l["set"], "hide_hair": s["helmet"]}
	if s["suit"]:
		var suit := suit_material(l["paint"])
		cfg["shirt"] = suit
		cfg["pants"] = suit
	return cfg
