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

## Each armour slot takes a piece from any set (or nothing), so sets mix.
const SLOTS := ["helmet", "chest", "back", "shoulders", "arms", "legs"]
const SLOT_NAMES := {"helmet": "HELMET", "chest": "CHEST", "back": "BACK", "shoulders": "SHOULDERS", "arms": "ARMS", "legs": "LEGS"}
const BODIES := ["male", "female"]
const CAMOS := ["None", "Woodland", "Digital", "Tiger Stripe", "Urban", "Arctic", "Hex Grid", "Blood Spatter"]

const DEFAULT := {"set": "ranger", "body": "male", "paint": 0, "camo": 0, "trim": 0, "visor": 1, "gun_paint": 0, "gun_camo": 0,
	"helmet": "ranger", "chest": "ranger", "back": "ranger", "shoulders": "ranger", "arms": "ranger", "legs": "ranger"}


static func sanitize(l) -> Dictionary:
	var d: Dictionary = DEFAULT.duplicate()
	if l is Dictionary:
		if SETS.has(String(l.get("set", ""))):
			d["set"] = String(l["set"])
		for slot in SLOTS: # an old save had just "set": every slot from it
			var v := String(l.get(slot, d["set"]))
			d[slot] = v if (SETS.has(v) or v == "none") else d["set"]
		d["body"] = "female" if String(l.get("body", "male")) == "female" else "male"
		d["paint"] = clampi(int(l.get("paint", 0)), 0, PAINTS.size() - 1)
		d["camo"] = clampi(int(l.get("camo", 0)), 0, CAMOS.size() - 1)
		d["trim"] = clampi(int(l.get("trim", 0)), 0, TRIMS.size() - 1)
		d["visor"] = clampi(int(l.get("visor", 1)), 0, VISORS.size() - 1)
		d["gun_paint"] = clampi(int(l.get("gun_paint", 0)), 0, PAINTS.size() - 1)
		d["gun_camo"] = clampi(int(l.get("gun_camo", 0)), 0, CAMOS.size() - 1)
	return d


static var _camo_cache := {}

## A camouflage pattern generated from noise in four tones of the base
## colour (urban and arctic use their own greys and whites). Cached.
static func camo_texture(kind: int, base: Color) -> ImageTexture:
	var key := "%d_%s" % [kind, base.to_html()]
	if _camo_cache.has(key):
		return _camo_cache[key]
	var n := FastNoiseLite.new()
	n.seed = 17 + kind * 31
	n.frequency = 0.012
	n.fractal_octaves = 3
	var tones: Array = [base, base.darkened(0.45), base.lightened(0.25).lerp(Color(0.45, 0.4, 0.3), 0.3), base.darkened(0.75)]
	match kind:
		4: tones = [Color(0.45, 0.46, 0.47), Color(0.25, 0.26, 0.27), Color(0.68, 0.68, 0.66), Color(0.1, 0.1, 0.11)]
		5: tones = [Color(0.88, 0.9, 0.92), Color(0.65, 0.68, 0.72), Color(0.97, 0.97, 0.98), Color(0.4, 0.43, 0.48)]
	var S := 256
	var img := Image.create(S, S, false, Image.FORMAT_RGB8)
	for y in S:
		for x in S:
			var c: Color = tones[0]
			match kind:
				2: # digital: blocky pixels
					var bx := int(x / 8) * 8
					var by := int(y / 8) * 8
					var v := n.get_noise_2d(bx * 1.6, by * 1.6)
					c = tones[3] if v > 0.35 else (tones[1] if v > 0.08 else (tones[2] if v < -0.3 else tones[0]))
				3: # tiger stripe: long thin horizontal bands
					var v := n.get_noise_2d(x * 0.35, y * 3.0)
					c = tones[3] if v > 0.3 else (tones[1] if v > 0.12 else tones[0])
				6: # hex grid: shaded cells with dark seams
					var q := Vector2(x, y) / 18.0
					var r := Vector2(q.x + q.y * 0.5, q.y * 0.866)
					var cell := Vector2(roundf(r.x), roundf(r.y))
					var f := (r - cell).length()
					var h := fposmod(sin(cell.x * 12.9898 + cell.y * 78.233) * 43758.5, 1.0)
					c = tones[3] if f > 0.47 else (tones[1] if h < 0.3 else (tones[2] if h > 0.85 else tones[0]))
				7: # blood spatter over the paint
					var v := n.get_noise_2d(x * 2.2, y * 2.2)
					c = Color(0.35, 0.02, 0.02) if v > 0.42 else (Color(0.2, 0.01, 0.01) if v > 0.36 else tones[0])
				_: # woodland / urban / arctic: big organic blobs
					var v := n.get_noise_2d(x, y)
					var w := n.get_noise_2d(x + 500.0, y + 300.0)
					c = tones[3] if w > 0.38 else (tones[1] if v > 0.15 else (tones[2] if v < -0.2 else tones[0]))
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_camo_cache[key] = tex
	return tex


## Paint plus camo: camo is projected (triplanar) over whatever part it's on.
static func skin_material(paint: int, camo: int) -> Material:
	if camo <= 0:
		return paint_material(paint)
	var p: Array = PAINTS[paint]
	var m := StandardMaterial3D.new()
	m.albedo_texture = camo_texture(camo, p[1])
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(1.2, 1.2, 1.2)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if camo == 2 else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	match String(p[2]):
		"chrome", "metal":
			m.metallic = 0.7
			m.roughness = 0.3
		"gloss":
			m.roughness = 0.2
		_:
			m.roughness = 0.7
	return m


## The gun's finish: paint 0 with no camo keeps the factory gunmetal.
static func gun_material(l: Dictionary) -> Material:
	l = sanitize(l)
	if int(l["gun_paint"]) == 0 and int(l["gun_camo"]) == 0:
		return null
	return skin_material(l["gun_paint"], l["gun_camo"])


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
	var slots := {}
	for slot in SLOTS:
		slots[slot] = l[slot]
	var helm := String(l["helmet"])
	var cfg := {"armor": skin_material(l["paint"], l["camo"]), "trim": trim_material(l["trim"]),
		"visor": visor_material(l["visor"]), "armor_set": "mixed", "armor_slots": slots,
		"hide_hair": SETS.has(helm) and bool(SETS[helm]["helmet"]),
		"female": l["body"] == "female", "bulk": 0.86 if l["body"] == "female" else 1.14}
	var chest := String(l["chest"])
	if SETS.has(chest) and SETS[chest]["suit"]:
		var suit := suit_material(l["paint"]) if int(l["camo"]) == 0 else skin_material(l["paint"], l["camo"])
		cfg["shirt"] = suit
		cfg["pants"] = suit
	return cfg
