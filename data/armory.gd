extends RefCounted
## Survivor customisation: armour sets (tools/blender/armor_sets.py and the
## original kit in characters.py), paint jobs, trim colours and visor glows.
## A loadout is a small Dictionary saved in the settings and sent to the host
## when you join, so everyone sees your armour:
##   {"set": "vanguard", "paint": 3, "trim": 1, "visor": 0}

const Mat = preload("res://scripts/fx/materials.gd")
const Catalog = preload("res://data/catalog.gd")

# suit: the body suit itself takes the paint (skin-tight sets).
# helmet: covers the head (hair hidden).
const SETS := {
	"ranger": {"name": "RANGER", "desc": "Colony security kit. Rebreather helmet, segmented plate, a pack full of spares.",
		"suit": false, "helmet": true},
	"bastion": {"name": "BASTION", "desc": "Layered powered plate built for breaching: a slab helm with a narrow visor bar, stacked pauldrons and a reactor in the chest.",
		"suit": false, "helmet": true},
	"atlas": {"name": "ATLAS FRAME", "desc": "A mech exoskeleton: a caged cockpit helm with twin optics, hydraulic pistons along every limb and a power spine.",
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
const SET_ORDER := ["ranger", "bastion", "atlas", "vanguard", "wolf", "shade", "synchro"]

# [name, colour, finish]  finish: worn | matte | metal | gloss | chrome
const PAINTS := [
	["Gunmetal", Color(0.36, 0.38, 0.41), "worn"],
	["Obsidian", Color(0.04, 0.04, 0.05), "gloss"],
	["Blood Iron", Color(0.22, 0.05, 0.04), "worn"],
	["Field Olive", Color(0.3, 0.36, 0.22), "matte"],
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
const CAMOS := ["None", "Woodland", "Digital", "Tiger Stripe", "Urban", "Arctic", "Hex Grid", "Blood Spatter",
	"Neon Circuit ✦", "Molten ✦", "Galaxy ✦", "Hellfire ✦", "Aurora ✦", "Vortex ✦", "Arc Plasma ✦", "Hologram ✦"]
## Armour camos from index 8 on are animated: [shader mode, colour a, colour b].
const ANIM_ARMOR := [["circuit", Color(0.2, 0.95, 1.0), Color(0.1, 0.3, 0.5)], ["lava", Color(1.0, 0.45, 0.08), Color(0.1, 0.03, 0.02)],
	["galaxy", Color(0.55, 0.25, 0.95), Color(0.1, 0.6, 1.0)], ["flames", Color(1.0, 0.5, 0.05), Color(0.06, 0.03, 0.03)],
	["aurora", Color(0.1, 0.95, 0.6), Color(0.6, 0.2, 1.0)], ["void", Color(0.6, 0.3, 1.0), Color(0.05, 0.02, 0.1)],
	["plasma", Color(0.4, 0.8, 1.0), Color(0.05, 0.1, 0.2)], ["holo", Color(0.3, 0.9, 1.0), Color(0.1, 0.3, 0.4)]]
const ANIM_MODES := {"circuit": 0, "lava": 1, "flames": 2, "galaxy": 3, "aurora": 4, "void": 5, "plasma": 6, "holo": 7}
static var _anim_cache := {}


## An animated finish (shaders/animated_skin.gdshader), shared per look.
static func animated_material(kind: String, a: Color, b: Color, scl: float) -> ShaderMaterial:
	var key := "%s|%s|%s|%s" % [kind, a, b, scl]
	if _anim_cache.has(key):
		return _anim_cache[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/animated_skin.gdshader")
	m.set_shader_parameter("mode", int(ANIM_MODES.get(kind, 0)))
	m.set_shader_parameter("color_a", a)
	m.set_shader_parameter("color_b", b)
	m.set_shader_parameter("scale", scl)
	_anim_cache[key] = m
	return m
## Gunsmith camos, per weapon. [name, pattern, colours..., finish]
## pattern: camo kind (as above) or "gold" / "diamond" / "damascus" / "carbon"
const GUN_CAMOS := [
	["Factory", "none"],
	["Woodland", 1, Color(0.3, 0.33, 0.2)],
	["Desert Digital", 2, Color(0.72, 0.62, 0.45)],
	["Urban", 4, Color(0.5, 0.5, 0.5)],
	["Arctic", 5, Color(0.9, 0.9, 0.9)],
	["Red Tiger", "tiger", Color(0.75, 0.06, 0.04), Color(0.05, 0.02, 0.02)],
	["Blue Tiger", "tiger", Color(0.1, 0.35, 0.95), Color(0.02, 0.03, 0.08)],
	["Orange Fall", "tiger", Color(0.95, 0.45, 0.08), Color(0.12, 0.06, 0.02)],
	["Fall", 1, Color(0.55, 0.38, 0.2)],
	["Toxic", 6, Color(0.3, 0.9, 0.2)],
	["Carbon Fibre", "carbon", Color(0.1, 0.1, 0.11)],
	["Damascus", "damascus", Color(0.6, 0.6, 0.62)],
	["Gold", "gold", Color(1.0, 0.76, 0.3)],
	["Diamond", "diamond", Color(0.8, 0.92, 1.0)],
	["Dark Matter", "void", Color(0.5, 0.3, 1.0)],
	# ---- more colourways of the classics
	["Jungle Digital", 2, Color(0.25, 0.4, 0.2)],
	["Night Digital", 2, Color(0.12, 0.14, 0.2)],
	["Green Tiger", "tiger", Color(0.25, 0.65, 0.15), Color(0.03, 0.05, 0.02)],
	["Purple Tiger", "tiger", Color(0.5, 0.15, 0.8), Color(0.04, 0.01, 0.06)],
	["Crimson Hex", 6, Color(0.6, 0.06, 0.08)],
	["Cobalt Hex", 6, Color(0.1, 0.3, 0.8)],
	["Red Carbon", "carbon", Color(0.35, 0.04, 0.05)],
	["Rose Gold", "gold", Color(0.95, 0.6, 0.55)],
	["Obsidian", "damascus", Color(0.12, 0.1, 0.14)],
	# ---- new finishes
	# Animated (shaders/animated_skin.gdshader): these move and glow.
	["Neon Circuit ✦", "anim_circuit", Color(0.2, 0.95, 1.0)],
	["Magenta Circuit ✦", "anim_circuit", Color(1.0, 0.25, 0.75)],
	["Molten ✦", "anim_lava", Color(1.0, 0.45, 0.08)],
	["Blue Magma ✦", "anim_lava", Color(0.3, 0.6, 1.0)],
	["Galaxy ✦", "anim_galaxy", Color(0.55, 0.25, 0.95), Color(0.1, 0.6, 1.0)],
	["Nebula Rose ✦", "anim_galaxy", Color(1.0, 0.3, 0.55), Color(0.95, 0.65, 0.2)],
	["Aurora ✦", "anim_aurora", Color(0.1, 0.95, 0.6), Color(0.6, 0.2, 1.0)],
	["Hellfire ✦", "anim_flames", Color(1.0, 0.5, 0.05), Color(0.06, 0.03, 0.03)],
	["Blue Flame ✦", "anim_flames", Color(0.2, 0.6, 1.0), Color(0.02, 0.03, 0.06)],
	["Vortex ✦", "anim_void", Color(0.6, 0.3, 1.0)],
	["Arc Plasma ✦", "anim_plasma", Color(0.4, 0.8, 1.0)],
	["Hologram ✦", "anim_holo", Color(0.3, 0.9, 1.0)],
	["Gold Hologram ✦", "anim_holo", Color(1.0, 0.75, 0.3)],
	["Dragon Scale", "dragon", Color(0.15, 0.55, 0.3), Color(0.9, 0.75, 0.3)],
	["Ember Scale", "dragon", Color(0.55, 0.08, 0.05), Color(1.0, 0.55, 0.15)],
	["Chrome", "chrome", Color(0.85, 0.87, 0.9)],
	["Black Chrome", "chrome", Color(0.15, 0.15, 0.17)],
	["White Marble", "marble", Color(0.92, 0.91, 0.88), Color(0.35, 0.35, 0.38)],
	["Jade Marble", "marble", Color(0.25, 0.6, 0.45), Color(0.9, 0.95, 0.9)],
	["Splinter", "splinter", Color(0.55, 0.5, 0.38), Color(0.2, 0.22, 0.16)],
	["Zebra", "zebra", Color(0.95, 0.95, 0.95), Color(0.05, 0.05, 0.05)],
	["Candy Stripe", "candy", Color(1.0, 0.3, 0.6), Color(0.3, 0.9, 1.0)],
]

## Face and hair: sculpted Blender heads, hairstyles, facial hair and
## markings (tools/blender/heads.py -> heads.glb). Hair hides under helmets.
## Every style is open to both bodies; the lists just start with the usual ones.
const _F_HAIR := [["Long Layers", "H_Long"], ["Sleek Bob", "H_Bob"], ["High Ponytail", "H_Ponytail"], ["Twin Tails", "H_TwinTails"],
	["Pixie", "H_Pixie"], ["Space Buns", "H_Buns"], ["Braided Crown", "H_Crown"], ["Long Waves", "H_Waves"], ["Side Braid", "H_SideBraid"], ["Curls", "H_Curls"]]
const _M_HAIR := [["Textured Crop", "H_Crop"], ["Undercut", "H_Undercut"], ["Man Bun", "H_ManBun"], ["Spiked", "H_Spiked"],
	["Slick Back", "H_Slick"], ["Mohawk", "H_Mohawk"], ["Shoulder Length", "H_LongM"], ["Buzz Fade", "H_Buzz"], ["Curls", "H_Curls"]]
const HAIR_STYLES := {"female": _F_HAIR + _M_HAIR + [["Shaved", ""]], "male": _M_HAIR + _F_HAIR + [["Shaved", ""]]}
const FACES := {"female": [["Classic", "F_Head_0"], ["Sharp", "F_Head_1"], ["Round", "F_Head_2"]],
	"male": [["Rugged", "M_Head_0"], ["Lean", "M_Head_1"], ["Broad", "M_Head_2"]]}
const EYE_COLORS := [["Brown", Color(0.25, 0.14, 0.07), 0.0], ["Hazel", Color(0.4, 0.3, 0.12), 0.0], ["Blue", Color(0.2, 0.45, 0.75), 0.0],
	["Green", Color(0.2, 0.5, 0.25), 0.0], ["Grey", Color(0.5, 0.55, 0.58), 0.0], ["Amber", Color(0.8, 0.5, 0.1), 0.0],
	["Cyber Cyan", Color(0.2, 0.95, 1.0), 3.0], ["Infected Red", Color(1.0, 0.1, 0.05), 3.0]]
## name, mesh suffix, colour, glow
const MARKINGS := [["None", "", Color.BLACK, 0.0], ["Scar", "Scar", Color(0.75, 0.45, 0.42), 0.0], ["War Paint", "Paint", Color(0.04, 0.04, 0.05), 0.0],
	["Red Paint", "Paint", Color(0.5, 0.03, 0.03), 0.0], ["Cyber Lines", "Cyber", Color(0.2, 0.95, 1.0), 2.5], ["Freckles", "Freckles", Color(0.4, 0.22, 0.12), 0.0]]
const HAIR_COLORS := [["Black", Color(0.03, 0.025, 0.02)], ["Dark Brown", Color(0.12, 0.07, 0.04)], ["Auburn", Color(0.35, 0.12, 0.05)],
	["Blonde", Color(0.75, 0.6, 0.35)], ["Platinum", Color(0.88, 0.86, 0.82)], ["Crimson", Color(0.6, 0.04, 0.06)], ["Teal", Color(0.05, 0.5, 0.5)], ["Violet", Color(0.35, 0.15, 0.6)]]
const SKIN_TONES := [["Fair", Color(0.86, 0.7, 0.6)], ["Light", Color(0.78, 0.6, 0.48)], ["Olive", Color(0.66, 0.5, 0.36)],
	["Tan", Color(0.58, 0.4, 0.28)], ["Brown", Color(0.42, 0.28, 0.18)], ["Deep", Color(0.25, 0.16, 0.1)]]
const FACIAL := ["Clean", "Stubble", "Goatee", "Full Beard", "Boxed Beard", "Chin Strap", "Long Beard"]

const DEFAULT := {"hair": 0, "hair_color": 1, "skin": 1, "facial": 1, "face": 0, "eyes": 0, "marking": 0, "set": "ranger", "body": "male", "paint": 0, "camo": 0, "trim": 0, "visor": 1, "guns": {},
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
		d["hair"] = clampi(int(l.get("hair", 0)), 0, HAIR_STYLES["male"].size() - 1)
		d["face"] = clampi(int(l.get("face", 0)), 0, 2)
		d["eyes"] = clampi(int(l.get("eyes", 0)), 0, EYE_COLORS.size() - 1)
		d["marking"] = clampi(int(l.get("marking", 0)), 0, MARKINGS.size() - 1)
		d["hair_color"] = clampi(int(l.get("hair_color", 1)), 0, HAIR_COLORS.size() - 1)
		d["skin"] = clampi(int(l.get("skin", 1)), 0, SKIN_TONES.size() - 1)
		d["facial"] = clampi(int(l.get("facial", 1)), 0, FACIAL.size() - 1)
		d["paint"] = clampi(int(l.get("paint", 0)), 0, PAINTS.size() - 1)
		d["camo"] = clampi(int(l.get("camo", 0)), 0, CAMOS.size() - 1)
		d["trim"] = clampi(int(l.get("trim", 0)), 0, TRIMS.size() - 1)
		d["visor"] = clampi(int(l.get("visor", 1)), 0, VISORS.size() - 1)
		var guns := {}
		var g = l.get("guns", {})
		if g is Dictionary:
			for k in g:
				var v := clampi(int(g[k]), 0, GUN_CAMOS.size() - 1)
				if v > 0:
					guns[String(k)] = v
		d["guns"] = guns
		var at := {}
		var a = l.get("attach", {})
		if a is Dictionary:
			for k in a:
				var gid := String(k)
				if not Catalog.GUN_ATTACH.has(gid) or not (a[k] is Dictionary):
					continue
				var fits: Dictionary = Catalog.GUN_ATTACH[gid]
				var one := {}
				for slot in fits:
					var v := String(a[k].get(slot, ""))
					if v in (fits[slot] as Array):
						one[slot] = v
				if not one.is_empty():
					at[gid] = one
		d["attach"] = at
	else:
		d["guns"] = {}
		d["attach"] = {}
	return d


## The Gunsmith attachments fitted to a gun: {slot: choice} for every slot
## the gun has (defaults filled in).
static func attachments(l, weapon_id: String) -> Dictionary:
	var id := weapon_id.trim_prefix("akimbo_")
	if not Catalog.GUN_ATTACH.has(id):
		return {}
	var fits: Dictionary = Catalog.GUN_ATTACH[id]
	var have: Dictionary = {}
	if l is Dictionary and l.get("attach", {}) is Dictionary:
		have = l.get("attach", {}).get(id, {})
	var out := {}
	for slot in fits:
		var v := String(have.get(slot, ""))
		out[slot] = v if v in (fits[slot] as Array) else String((fits[slot] as Array)[0])
	return out


static var _gun_cache := {}

## A gunsmith camo material (null = factory finish), cached per camo.
static func gun_camo_material(index: int) -> Material:
	if index <= 0 or index >= GUN_CAMOS.size():
		return null
	if _gun_cache.has(index):
		return _gun_cache[index]
	var c: Array = GUN_CAMOS[index]
	if c[1] is String and String(c[1]).begins_with("anim_"):
		var am := animated_material(String(c[1]).substr(5), c[2], c[3] if c.size() > 3 else Color(c[2]).darkened(0.6), 9.0)
		_gun_cache[index] = am
		return am
	var m := StandardMaterial3D.new()
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(4.0, 4.0, 4.0)
	m.roughness = 0.55
	var pat = c[1]
	if pat is int:
		m.albedo_texture = camo_texture(pat, c[2])
		if pat == 2:
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	else:
		m.albedo_texture = _special_texture(String(pat), c[2], c[3] if c.size() > 3 else Color.BLACK)
		match String(pat):
			"gold":
				m.metallic = 1.0
				m.roughness = 0.18
			"diamond":
				m.metallic = 0.9
				m.roughness = 0.05
				m.emission_enabled = true
				m.emission = Color(0.4, 0.6, 0.8)
				m.emission_energy_multiplier = 0.25
				m.emission_texture = m.albedo_texture
			"damascus":
				m.metallic = 1.0
				m.roughness = 0.25
			"carbon":
				m.roughness = 0.3
				m.clearcoat_enabled = true
			"void", "galaxy", "aurora":
				m.metallic = 0.6
				m.roughness = 0.2
				m.emission_enabled = true
				m.emission = Color(1, 1, 1)
				m.emission_energy_multiplier = 1.2 if String(pat) == "void" else 0.7
				m.emission_texture = m.albedo_texture
			"circuit", "lava", "flames":
				# Dark body; only the bright lines / cracks / flames glow.
				m.metallic = 0.5
				m.roughness = 0.3
				m.emission_enabled = true
				m.emission = Color(1, 1, 1)
				m.emission_energy_multiplier = 2.2
				m.emission_texture = _glow_mask(String(pat), c[2])
			"chrome":
				m.metallic = 1.0
				m.roughness = 0.04
			"marble":
				m.roughness = 0.12
				m.clearcoat_enabled = true
			"dragon":
				m.metallic = 0.7
				m.roughness = 0.3
	_gun_cache[index] = m
	return m


static func _special_texture(kind: String, a: Color, b: Color) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = kind.hash()
	n.frequency = 0.02
	var S := 256
	var img := Image.create(S, S, false, Image.FORMAT_RGB8)
	for y in S:
		for x in S:
			var c := a
			match kind:
				"tiger": # bold MW-style tiger: thick dark strokes over a vivid base
					var v := n.get_noise_2d(x * 0.5, y * 2.4) + 0.25 * n.get_noise_2d(x * 3.0, y * 3.0)
					c = b if v > 0.18 else (a.darkened(0.25) if v > 0.08 else a)
				"gold": # polished gold with faint engraved swirls
					var v := n.get_noise_2d(x * 1.5, y * 1.5)
					c = a.darkened(0.15) if absf(v) < 0.03 else a.lightened(0.05 * v)
				"diamond": # facets: voronoi-ish cells, bright edges
					var cx := floorf(x / 24.0)
					var cy := floorf(y / 24.0)
					var h := fposmod(sin(cx * 12.99 + cy * 78.23) * 43758.5, 1.0)
					var fx := fposmod(x / 24.0, 1.0) - 0.5
					var fy := fposmod(y / 24.0, 1.0) - 0.5
					var edge := maxf(absf(fx + fy), absf(fx - fy))
					c = Color(1, 1, 1) if edge > 0.46 else a.lerp(Color(0.5, 0.8, 1.0), h * 0.6).lightened(h * 0.3)
				"damascus": # folded steel: wavy light/dark bands
					var v := sin((y + n.get_noise_2d(x, y) * 60.0) * 0.35)
					c = a.lightened(0.25) if v > 0.3 else (a.darkened(0.45) if v < -0.3 else a)
				"carbon": # woven carbon fibre
					var cell := (int(x / 8) + int(y / 8)) % 2
					var t := fposmod((x if cell == 0 else y) / 8.0, 1.0)
					c = a.lightened(0.12 * sin(t * PI)) if cell == 0 else a.darkened(0.3).lightened(0.1 * sin(t * PI))
				"circuit": # dark PCB with glowing traces and pads
					c = _circuit_px(x, y, a, true)
				"lava": # black crust, glowing cracks
					c = _lava_px(n, x, y, a, true)
				"flames": # licks of fire rising over a dark base
					c = _flame_px(n, x, y, a, b, true)
				"galaxy": # deep space with two-colour nebulae and stars
					var v1 := n.get_noise_2d(x * 0.8, y * 0.8)
					var v2 := n.get_noise_2d(x * 0.8 + 400.0, y * 0.8 + 200.0)
					c = Color(0.01, 0.01, 0.03).lerp(a, clampf(v1 * 2.2, 0.0, 1.0)).lerp(b, clampf(v2 * 2.0, 0.0, 0.8))
					if fposmod(sin(x * 91.3 + y * 17.7) * 43758.5, 1.0) > 0.993:
						c = Color(1, 1, 1)
				"aurora": # dark sky with flowing bands of light
					var v := sin(y * 0.05 + n.get_noise_2d(x * 0.6, y * 0.3) * 6.0)
					c = Color(0.01, 0.02, 0.05).lerp(a.lerp(b, fposmod(x / 256.0 + v * 0.2, 1.0)), clampf(v * 1.4, 0.0, 1.0))
				"dragon": # overlapping scales with bright rims
					var sx := x / 16.0 + (0.5 if int(y / 12) % 2 == 1 else 0.0)
					var sy := y / 12.0
					var fx := fposmod(sx, 1.0) - 0.5
					var fy := fposmod(sy, 1.0)
					var d := Vector2(fx, (fy - 0.15) * 0.9).length()
					c = b if absf(d - 0.48) < 0.06 else a.lightened(0.25 * (1.0 - fy)).darkened(0.3 * d)
				"chrome": # mirror steel with soft horizon banding
					var v := sin(y * 0.04 + n.get_noise_2d(x, y) * 2.0)
					c = a.lightened(0.15 * v) if v > 0.0 else a.darkened(0.3 * -v)
				"marble": # veined stone
					var v := absf(sin((x + y) * 0.03 + n.get_noise_2d(x * 1.3, y * 1.3) * 8.0))
					c = b if v < 0.06 else a.darkened(0.08 * (1.0 - v))
				"splinter": # sharp angular shards
					var v := n.get_noise_2d(floorf(x / 6.0) * 6.0 * 1.5 + y * 0.2, floorf(y / 3.0) * 3.0 * 0.6)
					c = b if v > 0.15 else (a.darkened(0.25) if v > -0.05 else a)
				"zebra": # bold black wavy stripes
					var v := sin((x + n.get_noise_2d(x * 0.8, y * 0.8) * 40.0) * 0.18)
					c = b if v > 0.2 else a
				"candy": # diagonal two-tone stripes with a white pinline
					var t := fposmod((x + y) / 24.0, 1.0)
					c = a if t < 0.45 else (Color(1, 1, 1) if t < 0.52 else b)
				"void": # black with violet nebula veins and a few stars
					var v := n.get_noise_2d(x, y)
					c = Color(0.02, 0.01, 0.04).lerp(a, clampf((v - 0.1) * 3.0, 0.0, 1.0))
					if fposmod(sin(x * 91.3 + y * 17.7) * 43758.5, 1.0) > 0.995:
						c = Color(1, 1, 1)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## Emission masks: only the glowing parts of circuit / lava / flame skins.
static func _glow_mask(kind: String, a: Color) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = kind.hash()
	n.frequency = 0.02
	var S := 256
	var img := Image.create(S, S, false, Image.FORMAT_RGB8)
	for y in S:
		for x in S:
			var c := Color.BLACK
			match kind:
				"circuit":
					c = _circuit_px(x, y, a, false)
				"lava":
					c = _lava_px(n, x, y, a, false)
				"flames":
					c = _flame_px(n, x, y, a, Color.BLACK, false)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _circuit_px(x: int, y: int, a: Color, base: bool) -> Color:
	var cx := int(x / 32)
	var cy := int(y / 32)
	var h := fposmod(sin(cx * 12.99 + cy * 78.23) * 43758.5, 1.0)
	var lx := x % 32
	var ly := y % 32
	var trace := (h < 0.5 and absi(ly - 16) <= 1) or (h >= 0.5 and absi(lx - 16) <= 1) or (h > 0.75 and absi(lx - ly) <= 1)
	var pad := Vector2(lx - 16, ly - 16).length() < 3.5 and h > 0.3
	if trace or pad:
		return a
	return Color(0.03, 0.05, 0.06) if base else Color.BLACK


static func _lava_px(n: FastNoiseLite, x: int, y: int, a: Color, base: bool) -> Color:
	var v := absf(n.get_noise_2d(x * 1.4, y * 1.4))
	if v < 0.05:
		return a.lightened(0.3)
	if v < 0.1:
		return a
	return Color(0.05, 0.04, 0.04).lightened(v * 0.1) if base else Color.BLACK


static func _flame_px(n: FastNoiseLite, x: int, y: int, a: Color, b: Color, base: bool) -> Color:
	var rise := float(y) / 256.0 # flames lick up from the bottom of the texture
	var v := n.get_noise_2d(x * 1.2, y * 0.5) + (rise - 0.5) * 1.4
	if v > 0.35:
		return a.lightened(0.4) if v > 0.6 else a
	return b if base else Color.BLACK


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
	if camo >= 8 and camo - 8 < ANIM_ARMOR.size():
		var an: Array = ANIM_ARMOR[camo - 8]
		return animated_material(String(an[0]), an[1], an[2], 4.0)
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


## The camo the Gunsmith put on this weapon (null = factory finish).
static func gun_material(l: Dictionary, weapon_id: String) -> Material:
	l = sanitize(l)
	var id := weapon_id.trim_prefix("akimbo_")
	var idx := int(l["guns"].get(weapon_id, l["guns"].get(id, 0)))
	return gun_camo_material(idx)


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
## Smooth skin: soft subsurface scattering and a faint rim, no texture (the
## sculpted heads carry their own shape).
static func skin_tone_material(c: Color) -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.62
	m.metallic_specular = 0.35
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_strength = 0.15
	m.rim_enabled = true
	m.rim = 0.06
	m.rim_tint = 0.7
	return m


## Hair: a soft sheen with a rim light so the strands read in the dark.
static func hair_material(c: Color) -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.42
	m.metallic_specular = 0.7
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.8
	return m


static func _glow_mat(c: Color, glow: float) -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.4
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


static func body_config(l: Dictionary) -> Dictionary:
	l = sanitize(l)
	var slots := {}
	for slot in SLOTS:
		slots[slot] = l[slot]
	var helm := String(l["helmet"])
	var cfg := {"armor": skin_material(l["paint"], l["camo"]), "trim": trim_material(l["trim"]),
		"visor": visor_material(l["visor"]), "armor_set": "mixed", "armor_slots": slots,
		"hide_hair": SETS.has(helm) and bool(SETS[helm]["helmet"]),
		"female": l["body"] == "female", "bulk": 0.84 if l["body"] == "female" else 1.22,
		"hair_style": HAIR_STYLES[l["body"]][l["hair"]][1],
		"hair": hair_material(HAIR_COLORS[l["hair_color"]][1]),
		"skin": skin_tone_material(SKIN_TONES[l["skin"]][1]),
		"facial": 0 if l["body"] == "female" else int(l["facial"]),
		"head": FACES[l["body"]][l["face"]][1],
		"iris": _glow_mat(EYE_COLORS[l["eyes"]][1], EYE_COLORS[l["eyes"]][2]),
		"marking": MARKINGS[l["marking"]][1],
		"mark_mat": _glow_mat(MARKINGS[l["marking"]][2], MARKINGS[l["marking"]][3])}
	var chest := String(l["chest"])
	if SETS.has(chest) and SETS[chest]["suit"]:
		var suit := suit_material(l["paint"]) if int(l["camo"]) == 0 else skin_material(l["paint"], l["camo"])
		cfg["shirt"] = suit
		cfg["pants"] = suit
	return cfg
