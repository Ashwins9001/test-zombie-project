extends Node3D
## A procedural human body: rounded capsules and spheres connected by joint
## nodes (hips -> spine -> neck -> head, shoulders -> elbows -> hands,
## hips -> knees -> feet). Animation is done in code by rotating the joints
## each frame, so there are no animation files.
##
## Used for both zombies (hunched, arms reaching) and survivors (upright,
## holding a gun). Call build(config) once, then animate(delta, speed) every frame.
##
## Orientation: origin at the feet, the body faces -Z (Godot's "forward").
##
## Extra detail (optional config keys):
##   "armor": Material   -> survivors get a sci-fi armour kit: helmet with a
##                          glowing visor, chest plate, shoulder guards, pack.
##   "visor": Material   -> visor / suit-light colour.
##   "veins": Material   -> zombies get glowing Bloom veins and torn flesh.
##   "kit": false       -> zombies skip the Blender part kit (see below).
##
## Blender part kits (tools/blender/characters.py): zombie_kit.glb replaces a
## zombie's head, jaw, arms and hands with sculpted parts (gaunt skull, long
## fangs, sinewy limbs, hooked claws) and adds ribs and a spine ridge;
## armor_kit.glb gives survivors a modelled helmet, cuirass, pauldrons,
## gauntlets, knee pads and pack. Each part is modelled in its joint's local
## space and simply parented to that joint, so every procedural animation
## still drives it. Materials named "Skin" / "Armor" / "Visor" in the kit are
## swapped for this body's own, so colour variety stays. The meshes are loaded
## once and shared by every body (one Mesh resource each).
##   "model": "res://assets/models/xyz.glb" -> if that file exists, it is shown
##       INSTEAD of the procedural body (drop in your Blender models here).
##       The invisible joints still animate; if the model has an
##       AnimationPlayer with "idle" / "walk" / "run" / "attack" / "death"
##       animations they are played automatically.

static var _mesh_cache := {}
static var _kits := {} # kit path -> {part name: Mesh}
const ZOMBIE_KIT := "res://assets/models/zombie_kit.glb"
const ARMOR_KIT := "res://assets/models/armor_kit.glb"
const HEADS := "res://assets/models/heads.glb"
const ARMOR_SETS := "res://assets/models/armor_sets.glb"
const BODY_KIT := "res://assets/models/body_kit.glb" # tools/blender/bodies.py
var _feet: Array = [] # the placeholder box feet, swapped for Blender boots
var _body_kit := false
var _belly := false
var _hair_mi: MeshInstance3D

var hips: Node3D
var spine: Node3D
var neck: Node3D
var head: Node3D
var l_shoulder: Node3D
var l_elbow: Node3D
var r_shoulder: Node3D
var r_elbow: Node3D
var r_hand: Node3D
var l_hand: Node3D
var jaw: Node3D # zombies: hinged lower jaw
var _skin_mat: Material
var _twitch := Vector3.ZERO
var _twitch_t := 1.0
var l_hip: Node3D
var l_knee: Node3D
var r_hip: Node3D
var r_knee: Node3D
var meshes: Array[MeshInstance3D] = []
var external: Node3D = null # a Blender model replacing the procedural body
var _anim: AnimationPlayer
var _anim_name := ""

# Look and behaviour settings
var is_zombie := true
var arms_forward := true
var hunch := 0.15
var head_tilt := 0.0
var limp := 0.0
var bulk := 1.0

# Animation state (set by the owner)
enum Pose { NORMAL, DOWNED, DEAD, CROUCH, PINNING, SIT, PRONE, DIVE, BELLY, JET, HARNESS, KICK, CHARGE }
var pose: Pose = Pose.NORMAL
var pitch := 0.0 # survivors: aim up/down (radians)
var flinch := 0.0 # set to ~0.5 when hit; decays
var attack := 0.0 # set to 1.0 on an attack; decays
var attack_style := 0 # zombies: 0 claw swipe, 1 overhead slam, 2 lunging bite, 3 backhand, 4 berserk flurry
var phase := 0.0
var _t := 0.0


var female := false
var _beard_mi: MeshInstance3D
var _beard_full: MeshInstance3D

func build(cfg: Dictionary) -> void:
	is_zombie = cfg.get("zombie", true)
	bulk = cfg.get("bulk", 1.0)
	var skin: Material = cfg["skin"]
	_skin_mat = skin
	var shirt: Material = cfg["shirt"]
	var pants: Material = cfg["pants"]
	var shoes: Material = cfg["shoes"]
	var hair: Material = cfg.get("hair", null)
	var sleeves: Material = shirt if cfg.get("long_sleeves", true) else skin

	female = cfg.get("female", false)
	hips = _pivot(self, Vector3(0, 0.95, 0))
	# One smooth torso, lathed from cross-sections (see _lathe): the pelvis
	# rides the hips, the upper body the spine, and the two meet at the waist
	# with the same section so there's no seam. Female: narrow waist, wide
	# hips, a bust. Male: broad chest and shoulders over narrow hips.
	var bx := 1.0 if female else bulk
	if female:
		# One smooth pelvis (no separate glute or hip balls): the fuller depth
		# low down gives the curve of the hips and seat.
		_mesh(hips, _lathe([[-0.17, 0.13, 0.11], [-0.12, 0.172, 0.13], [-0.06, 0.185, 0.135], [0.0, 0.175, 0.125], [0.06, 0.148, 0.106], [0.1, 0.13, 0.095]]), Vector3.ZERO, Vector3.ONE, pants)
	else:
		_mesh(hips, _lathe([[-0.16, 0.12, 0.1], [-0.08, 0.165 * bx, 0.12], [0.0, 0.17 * bx, 0.12], [0.06, 0.165 * bx, 0.115], [0.1, 0.165 * bx, 0.115]]), Vector3.ZERO, Vector3.ONE, pants)
	spine = _pivot(hips, Vector3(0, 0.08, 0))
	if female:
		_mesh(spine, _lathe([[0.0, 0.14, 0.1], [0.02, 0.13, 0.095], [0.12, 0.122, 0.09], [0.26, 0.15, 0.105], [0.4, 0.17, 0.115], [0.5, 0.175, 0.105], [0.57, 0.14, 0.085], [0.62, 0.07, 0.055], [0.66, 0.05, 0.048]]), Vector3.ZERO, Vector3.ONE, shirt)
		for sx in [-1.0, 1.0]:
			_mesh(spine, _sphere(0.068), Vector3(sx * 0.066, 0.39, -0.072), Vector3(1.0, 0.9, 0.85), shirt)
	else:
		# Male: square pecs, a heavy trapezius sloping into the neck, lats.
		for sx in [-1.0, 1.0]:
			_mesh(spine, _sphere(0.08), Vector3(sx * 0.08, 0.44, -0.095 * bx), Vector3(1.35 * bx, 0.75, 0.55), shirt)
			_mesh(spine, _sphere(0.06), Vector3(sx * 0.11, 0.6, 0.02), Vector3(1.5 * bx, 0.6, 1.1), shirt)
			_mesh(spine, _sphere(0.08), Vector3(sx * 0.15 * bx, 0.36, 0.03), Vector3(0.6, 1.4, 1.0), shirt)
		_mesh(spine, _lathe([[0.0, 0.165 * bx, 0.115], [0.02, 0.165 * bx, 0.115], [0.16, 0.18 * bx, 0.12], [0.32, 0.215 * bx, 0.135], [0.45, 0.245 * bx, 0.14], [0.54, 0.23 * bx, 0.125], [0.6, 0.15, 0.09], [0.64, 0.075, 0.065], [0.68, 0.06, 0.056]]), Vector3.ZERO, Vector3.ONE, shirt)
	if cfg.get("belly", false):
		_mesh(spine, _sphere(0.3), Vector3(0, 0.2, -0.12), Vector3(1.1, 1.0, 1.0), skin)
	neck = _pivot(spine, Vector3(0, 0.6, 0))
	_mesh(neck, _lathe([[-0.04, 0.062, 0.058], [0.04, 0.05, 0.05], [0.12, 0.048, 0.05]]), Vector3.ZERO, Vector3.ONE * (0.88 if female else 1.0), skin)
	head = _pivot(neck, Vector3(0, 0.1, 0))
	var hk := kit(HEADS) if not is_zombie else {}
	var head_id: String = cfg.get("head", "F_Head_0" if female else "M_Head_0")
	if hk.has(head_id) and cfg.get("eyes", null) != null:
		_build_sculpted_head(hk, head_id, skin, hair, cfg)
	else:
		_mesh(head, _sphere(0.115), Vector3(0, 0.1, 0.005), Vector3(0.9, 1.12, 1.0), skin)
		if not is_zombie: # zombies get a hinged jaw and no nose (see _build_scary_face)
			if female:
				_mesh(head, _sphere(0.062), Vector3(0, 0.035, -0.045), Vector3(0.9, 0.72, 1.0), skin) # finer jaw
			else:
				_mesh(head, _sphere(0.075), Vector3(0, 0.03, -0.045), Vector3(1.2, 0.78, 1.0), skin) # square jaw
				if int(cfg.get("facial", 1)) == 1:
					_beard_mi = _mesh(head, _sphere(0.076), Vector3(0, 0.025, -0.05), Vector3(1.22, 0.72, 1.0), Mat_flat(Color(0.09, 0.07, 0.06), 0.9, 0.0)) # stubble
				_mesh(head, _sphere(0.03), Vector3(0, 0.155, -0.085), Vector3(2.8, 0.55, 1.0), skin) # heavy brow ridge
			_build_face(skin, cfg.get("hair", null))
			_mesh(head, _sphere(0.022), Vector3(0, 0.09, -0.112), Vector3(0.8, 1.3, 1.0), skin) # nose
		else:
			_mesh(head, _sphere(0.02), Vector3(0, 0.085, -0.108), Vector3(1.2, 0.8, 0.5), Mat_flat(Color(0.03, 0.01, 0.01), 0.9, 0.0)) # rotted-away nose
		_mesh(head, _sphere(0.03), Vector3(-0.105, 0.09, 0.0), Vector3(0.4, 1.0, 0.8), skin) # ears
		_mesh(head, _sphere(0.03), Vector3(0.105, 0.09, 0.0), Vector3(0.4, 1.0, 0.8), skin)
		var style: String = cfg.get("hair_style", "F_Hair" if female else "M_Crop")
		if hair and not is_zombie and not kit(ARMOR_SETS).is_empty():
			if style != "":
				_hair_mi = _kit_part(head, kit(ARMOR_SETS), style, {"Hair": hair, "Dark": hair})
			if int(cfg.get("facial", 0)) == 2:
				_beard_full = _kit_part(head, kit(ARMOR_SETS), "M_Beard", {"Hair": hair})
		elif hair:
			_hair_mi = _mesh(head, _sphere(0.122), Vector3(0, 0.145, 0.02), Vector3(0.95, 0.72, 1.04), hair)
		var eye_mat: Material = cfg.get("eyes", null)
		if eye_mat and is_zombie:
			_build_scary_face(eye_mat)
		elif eye_mat:
			var white := Mat_flat(Color(0.9, 0.88, 0.85), 0.3, 0.0)
			for sx in [-1.0, 1.0]:
				_mesh(head, _sphere(0.017), Vector3(sx * 0.038, 0.115, -0.096), Vector3(1.2, 0.8, 0.8), white)
				_mesh(head, _sphere(0.009), Vector3(sx * 0.038, 0.115, -0.108), Vector3.ONE, eye_mat)


	for side in [-1.0, 1.0]:
		var sh := _pivot(spine, Vector3((0.178 if female else 0.24 * bulk) * side, 0.49, 0))
		var ls := (0.86 if female else lerpf(1.0, bulk, 0.6))
		# Tapered limbs; the joint fillers sit just inside the segments' round
		# ends so they only show in the crook of a bent joint, never as balls.
		_mesh(sh, _sphere(0.054 if female else 0.059), Vector3(0, -0.012, 0), Vector3.ONE * ls, shirt)
		if female:
			_mesh(sh, _lathe([[0.0, 0.058, 0.056], [-0.12, 0.052, 0.05], [-0.3, 0.042, 0.042]], true), Vector3.ZERO, Vector3.ONE * ls, shirt)
		else: # biceps and triceps bulge
			_mesh(sh, _lathe([[0.0, 0.064, 0.062], [-0.13, 0.068, 0.07], [-0.3, 0.047, 0.047]], true), Vector3.ZERO, Vector3.ONE * ls, shirt)
		var el := _pivot(sh, Vector3(0, -0.3, 0))
		_mesh(el, _sphere(0.039 if female else 0.043), Vector3.ZERO, Vector3.ONE * ls, sleeves)
		_mesh(el, _lathe([[0.0, 0.047, 0.047], [-0.1, 0.05, 0.046], [-0.29, 0.034, 0.03]], true), Vector3.ZERO, Vector3.ONE * ls, sleeves)
		var hand := _pivot(el, Vector3(0, -0.29, 0))
		_mesh(hand, _sphere(0.05), Vector3(0, -0.03, 0), Vector3(0.75, 1.25, 0.55), skin)
		if is_zombie:
			_build_claws(hand)
		if side < 0.0:
			l_shoulder = sh
			l_elbow = el
			l_hand = hand
		else:
			r_shoulder = sh
			r_elbow = el
			r_hand = hand

	for side in [-1.0, 1.0]:
		var hp := _pivot(hips, Vector3((0.098 if female else 0.1 * bulk) * side, -0.03, 0))
		var lw := (0.95 if female else bulk)
		if female: # full thigh tapering to a slim knee; the top sits inside the pelvis so the hip line is one smooth curve
			_mesh(hp, _lathe([[0.03, 0.072, 0.078], [-0.07, 0.088, 0.092], [-0.25, 0.074, 0.078], [-0.45, 0.056, 0.058]], true), Vector3.ZERO, Vector3(lw, 1.0, lw), pants)
		else:
			_mesh(hp, _lathe([[0.04, 0.085, 0.085], [-0.06, 0.092, 0.095], [-0.25, 0.078, 0.08], [-0.45, 0.06, 0.062]], true), Vector3.ZERO, Vector3(lw, 1.0, lw), pants)
		var kn := _pivot(hp, Vector3(0, -0.45, 0))
		_mesh(kn, _sphere(0.052), Vector3.ZERO, Vector3.ONE * lw, pants)
		_mesh(kn, _lathe([[0.0, 0.06, 0.062], [-0.1, 0.062, 0.07], [-0.3, 0.048, 0.05], [-0.44, 0.038, 0.04]], true), Vector3.ZERO, Vector3.ONE * (0.92 if female else 1.0), pants)
		_feet.append(_mesh(kn, _box(Vector3(0.11, 0.08, 0.27)), Vector3(0, -0.45, -0.05), Vector3.ONE, shoes))
		if side < 0.0:
			l_hip = hp
			l_knee = kn
		else:
			r_hip = hp
			r_knee = kn

	if is_zombie and cfg.get("kit", true):
		_apply_body_kit(int(cfg.get("rng_seed", 0)), skin, shirt, pants, shoes, cfg.get("belly", false))
		_apply_zombie_kit(int(cfg.get("rng_seed", 0)))
	elif not is_zombie:
		_apply_boots(shoes)
	if cfg.has("armor_slots") and not kit(ARMOR_SETS).is_empty():
		_build_armor_slots(cfg["armor_slots"], cfg["armor"], cfg.get("trim", null), cfg.get("visor", null), bool(cfg.get("hide_hair", false)))
	elif cfg.has("armor") and String(cfg.get("armor_set", "ranger")) != "ranger" and not kit(ARMOR_SETS).is_empty():
		_build_armor_set(String(cfg["armor_set"]), cfg["armor"], cfg.get("trim", null), cfg.get("visor", null), bool(cfg.get("hide_hair", false)))
	elif cfg.has("armor"):
		_build_armor(cfg["armor"], cfg.get("visor", null), pants)
	if cfg.has("veins"):
		_build_rot(cfg["veins"], skin, cfg.get("rng_seed", 0))
	# Performance: tiny parts (teeth, claws, veins, pupils...) are invisible at a
	# distance, so stop drawing them past 24 m and never let them cast shadows.
	for mi in meshes:
		var size: float = mi.mesh.get_aabb().size.length() * mi.scale.length() * 0.577
		if size < 0.14:
			mi.visibility_range_end = 24.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var model_path: String = cfg.get("model", "")
	if model_path != "" and ResourceLoader.exists(model_path):
		_use_external(model_path)


## One of the Armory sets (tools/blender/armor_sets.py): every part the set
## has goes on its joint; the left side is the right part mirrored.
func _build_armor_set(id: String, armor: Material, trim: Material, visor: Material, hide_hair: bool) -> void:
	var k := kit(ARMOR_SETS)
	var map := {"Armor": armor, "Trim": trim if trim else armor, "Visor": visor if visor else Mat_emissive(Color(1, 0.7, 0.2), 3.0)}
	var helm := _kit_part(head, k, id + "_Helmet", map)
	_kit_part(head, k, id + "_Visor", map)
	if hide_hair and _hair_mi and helm:
		_hair_mi.visible = false
	_kit_part(spine, k, id + "_Chest", map, Vector3(bulk, 1.0, bulk))
	_kit_part(spine, k, id + "_Pack", map, Vector3(1.0, 1.0, bulk))
	_kit_part(spine, k, id + "_Cape", map, Vector3(bulk, 1.0, 1.0))
	_kit_part(r_shoulder, k, id + "_Pauldron", map)
	_kit_part(l_shoulder, k, id + "_Pauldron", map, Vector3(-1, 1, 1))
	_kit_part(r_elbow, k, id + "_Gauntlet", map)
	_kit_part(l_elbow, k, id + "_Gauntlet", map, Vector3(-1, 1, 1))
	_kit_part(r_knee, k, id + "_KneePad", map)
	_kit_part(l_knee, k, id + "_KneePad", map, Vector3(-1, 1, 1))
	_kit_part(r_hip, k, id + "_Thigh", map)
	_kit_part(l_hip, k, id + "_Thigh", map, Vector3(-1, 1, 1))


## Survivors: the sculpted Blender head (heads.py) with its own eyes, brows
## and lashes, a hairstyle, facial hair and a face marking from the Armory.
func _build_sculpted_head(hk: Dictionary, head_id: String, skin: Material, hair: Material, cfg: Dictionary) -> void:
	var sc := (skin as BaseMaterial3D).albedo_color if skin is BaseMaterial3D else Color(0.75, 0.55, 0.45)
	# Textured (noise) materials need UVs the sculpted meshes don't have:
	# give them smooth copies of the same colour.
	if skin is BaseMaterial3D and (skin as BaseMaterial3D).albedo_texture != null:
		sc = _ramp_colour(skin, sc)
		skin = Armory_skin(sc)
	if hair is BaseMaterial3D and (hair as BaseMaterial3D).albedo_texture != null:
		hair = Armory_hair(_ramp_colour(hair, Color(0.1, 0.07, 0.05)))
	var lip := Mat_flat(sc.lerp(Color(0.62, 0.28, 0.3), 0.4 if female else 0.15), 0.45, 0.0)
	var brow: Material = hair if hair else Mat_flat(Color(0.08, 0.06, 0.05), 0.8, 0.0)
	var iris: Material = cfg.get("iris", Mat_flat(Color(0.25, 0.15, 0.08), 0.3, 0.0))
	_kit_part(head, hk, head_id, {"Skin": skin, "Lip": lip, "Iris": iris, "Brow": brow})
	var mark := String(cfg.get("marking", ""))
	if mark != "":
		_kit_part(head, hk, head_id + "_Mark_" + mark, {"Mark": cfg.get("mark_mat", null)})
	var hc := (hair as BaseMaterial3D).albedo_color if hair is BaseMaterial3D else Color(0.1, 0.07, 0.05)
	var fade := Mat_flat(sc.lerp(hc, 0.55), 0.9, 0.0)
	var style := String(cfg.get("hair_style", "H_Long" if female else "H_Crop"))
	if hair and style != "":
		_hair_mi = _kit_part(head, hk, style, {"Hair": hair, "Dark": fade})
	if not female:
		match int(cfg.get("facial", 1)):
			1:
				_beard_mi = _kit_part(head, hk, head_id + "_Stubble", {"Dark": fade})
			2:
				_beard_full = _kit_part(head, hk, head_id + "_Goatee", {"Hair": hair})
			3:
				_beard_full = _kit_part(head, hk, head_id + "_Beard", {"Hair": hair})
			4:
				_beard_full = _kit_part(head, hk, head_id + "_Boxed", {"Hair": hair})
			5:
				_beard_full = _kit_part(head, hk, head_id + "_Strap", {"Hair": hair})
			6:
				_beard_full = _kit_part(head, hk, head_id + "_LongBeard", {"Hair": hair})


## The base colour of a noise-textured material (Mat.organic): the middle of its ramp.
static func _ramp_colour(m: BaseMaterial3D, fallback: Color) -> Color:
	var t = m.albedo_texture
	if t is NoiseTexture2D and t.color_ramp:
		return t.color_ramp.get_color(0).lerp(t.color_ramp.get_color(t.color_ramp.get_point_count() - 1), 0.6)
	return fallback


static func Armory_skin(c: Color) -> Material:
	return preload("res://data/armory.gd").skin_tone_material(c)


static func Armory_hair(c: Color) -> Material:
	return preload("res://data/armory.gd").hair_material(c)


## Face detail for survivors: eyebrows, lips, cheekbones; softer and
## fuller-lipped on the female face, with lashes.
func _build_face(skin: Material, hair) -> void:
	var brow: Material = hair if hair else Mat_flat(Color(0.08, 0.06, 0.05), 0.8, 0.0)
	var lip := Mat_flat((skin as BaseMaterial3D).albedo_color.lerp(Color(0.6, 0.25, 0.25), 0.5) if skin is BaseMaterial3D else Color(0.55, 0.3, 0.28), 0.5, 0.0)
	for sx in [-1.0, 1.0]:
		var b := _mesh(head, _box(Vector3(0.034, 0.007 if female else 0.011, 0.01)), Vector3(sx * 0.04, 0.138, -0.103), Vector3.ONE, brow)
		b.rotation.z = sx * (0.18 if female else 0.06)
		_mesh(head, _sphere(0.024), Vector3(sx * 0.055, 0.085, -0.085), Vector3(1.0, 0.7, 0.8), skin) # cheekbones
		if female:
			var lash := _mesh(head, _box(Vector3(0.03, 0.004, 0.006)), Vector3(sx * 0.04, 0.124, -0.106), Vector3.ONE, Mat_flat(Color(0.02, 0.02, 0.02), 0.8, 0.0))
			lash.rotation.z = sx * 0.12
	_mesh(head, _sphere(0.02), Vector3(0, 0.05, -0.103), Vector3(1.4 if female else 1.3, 0.38 if female else 0.28, 0.6), lip)


## Armory loadout: each slot takes its piece from its own set (ranger parts
## come from the original armour kit). The female body wears the sculpted
## <set>_ChestF cuirass and slimmer shoulder pieces.
func _build_armor_slots(slots: Dictionary, armor: Material, trim: Material, visor: Material, hide_hair: bool) -> void:
	var ks := kit(ARMOR_SETS)
	var kr := kit(ARMOR_KIT)
	var dark := Mat_flat(Color(0.08, 0.085, 0.09), 0.5, 0.4)
	var vis: Material = visor if visor else Mat_emissive(Color(0.35, 0.9, 1.0), 3.0)
	var map := {"Armor": armor, "Trim": trim if trim else armor, "Visor": vis, "Dark": dark}
	var sh_scale := 0.74 if female else 1.08
	var helm := String(slots.get("helmet", "none"))
	if helm == "ranger":
		_kit_part(head, kr, "Helmet_0", map)
		_kit_part(head, kr, "Visor_0", map)
	elif helm != "none":
		_kit_part(head, ks, helm + "_Helmet", map)
		_kit_part(head, ks, helm + "_Visor", map)
	if hide_hair and _hair_mi:
		_hair_mi.visible = false
	if hide_hair and _beard_mi:
		_beard_mi.visible = false
	if hide_hair and _beard_full:
		_beard_full.visible = false
	var chest := String(slots.get("chest", "none"))
	if chest != "none":
		if female:
			_kit_part(spine, ks, chest + "_ChestF", map)
		elif chest == "ranger":
			_kit_part(spine, kr, "Chest_0", map, Vector3(bulk, 1.0, bulk))
		else:
			_kit_part(spine, ks, chest + "_Chest", map, Vector3(bulk, 1.0, bulk))
	var back := String(slots.get("back", "none"))
	if back == "ranger":
		_kit_part(spine, kr, "Pack_0", map, Vector3(1.0, 1.0, bulk))
	elif back != "none":
		_kit_part(spine, ks, back + "_Pack", map, Vector3(1.0, 1.0, bulk))
		_kit_part(spine, ks, back + "_Cape", map, Vector3(bulk, 1.0, 1.0))
	var sho := String(slots.get("shoulders", "none"))
	if sho != "none":
		var part := "Pauldron_0" if sho == "ranger" else sho + "_Pauldron"
		var k2 := kr if sho == "ranger" else ks
		_kit_part(r_shoulder, k2, part, map, Vector3.ONE * sh_scale)
		_kit_part(l_shoulder, k2, part, map, Vector3(-sh_scale, sh_scale, sh_scale))
	var arms := String(slots.get("arms", "none"))
	if arms != "none":
		var part := "Gauntlet_0" if arms == "ranger" else arms + "_Gauntlet"
		var k2 := kr if arms == "ranger" else ks
		# Female limb armour is sleeker: narrower, close to the limb.
		var ga := Vector3(0.84, 1.0, 0.84) if female else Vector3.ONE
		_kit_part(r_elbow, k2, part, map, ga)
		_kit_part(l_elbow, k2, part, map, ga * Vector3(-1, 1, 1))
	var lg := Vector3(0.8, 1.0, 0.85) if female else Vector3.ONE
	var legs := String(slots.get("legs", "none"))
	if legs == "ranger":
		_kit_part(r_knee, kr, "KneePad_0", map, lg)
		_kit_part(l_knee, kr, "KneePad_0", map, lg * Vector3(-1, 1, 1))
		for hp in [l_hip, r_hip]:
			_mesh(hp, _box(Vector3(0.11, 0.2, 0.06)), Vector3(0, -0.2, -0.08), lg, armor)
	elif legs != "none":
		for pair in [[r_knee, r_hip, lg], [l_knee, l_hip, lg * Vector3(-1, 1, 1)]]:
			_kit_part(pair[0], ks, legs + "_KneePad", map, pair[2])
			_kit_part(pair[1], ks, legs + "_Thigh", map, pair[2])


## Sci-fi armour kit for survivors: helmet + glowing visor, chest plate,
## shoulder guards, gauntlets, knee pads, belt and a backpack with a light.
func _build_armor(armor: Material, visor: Material, under: Material) -> void:
	var dark := Mat_flat(Color(0.08, 0.085, 0.09), 0.5, 0.4)
	if visor == null:
		visor = Mat_emissive(Color(0.35, 0.9, 1.0), 3.0)
	var k := kit(ARMOR_KIT)
	if not k.is_empty():
		var map := {"Armor": armor, "Dark": dark, "Visor": visor}
		_kit_part(head, k, "Helmet_0", map)
		_kit_part(head, k, "Visor_0", map)
		_kit_part(spine, k, "Chest_0", map, Vector3(bulk, 1.0, bulk))
		_kit_part(spine, k, "Pack_0", map, Vector3(1.0, 1.0, bulk))
		_kit_part(r_shoulder, k, "Pauldron_0", map)
		_kit_part(l_shoulder, k, "Pauldron_0", map, Vector3(-1, 1, 1)) # mirrored for the left
		_kit_part(r_elbow, k, "Gauntlet_0", map)
		_kit_part(l_elbow, k, "Gauntlet_0", map, Vector3(-1, 1, 1))
		_kit_part(r_knee, k, "KneePad_0", map)
		_kit_part(l_knee, k, "KneePad_0", map, Vector3(-1, 1, 1))
		_mesh(hips, _box(Vector3(0.38 * bulk, 0.06, 0.28 * bulk)), Vector3(0, 0.06, 0), Vector3.ONE, dark) # belt
		for hp in [l_hip, r_hip]:
			_mesh(hp, _box(Vector3(0.11, 0.2, 0.06)), Vector3(0, -0.2, -0.08), Vector3.ONE, armor) # thigh plate
		return
	# Helmet: a shell over the skull, a brow ridge and a visor band across the eyes.
	_mesh(head, _sphere(0.135), Vector3(0, 0.12, 0.01), Vector3(1.0, 1.0, 1.08), armor)
	_mesh(head, _box(Vector3(0.22, 0.035, 0.08)), Vector3(0, 0.17, -0.11), Vector3.ONE, armor)
	_mesh(head, _box(Vector3(0.2, 0.04, 0.05)), Vector3(0, 0.11, -0.12), Vector3.ONE, visor)
	_mesh(head, _box(Vector3(0.06, 0.08, 0.08)), Vector3(-0.13, 0.08, 0.0), Vector3.ONE, armor) # ear guards
	_mesh(head, _box(Vector3(0.06, 0.08, 0.08)), Vector3(0.13, 0.08, 0.0), Vector3.ONE, armor)
	_mesh(head, _box(Vector3(0.12, 0.05, 0.06)), Vector3(0, 0.0, -0.09), Vector3.ONE, dark) # rebreather
	# Torso: chest plate, collar, abdomen plates, belt.
	_mesh(spine, _box(Vector3(0.36 * bulk, 0.3, 0.07)), Vector3(0, 0.36, -0.13 * bulk), Vector3.ONE, armor)
	_mesh(spine, _box(Vector3(0.28 * bulk, 0.1, 0.06)), Vector3(0, 0.16, -0.12 * bulk), Vector3.ONE, armor)
	_mesh(spine, _box(Vector3(0.3, 0.05, 0.22)), Vector3(0, 0.55, 0.0), Vector3.ONE, armor) # collar
	_mesh(spine, _box(Vector3(0.05, 0.015, 0.015)), Vector3(0.1, 0.42, -0.17 * bulk), Vector3.ONE, visor) # suit light
	_mesh(hips, _box(Vector3(0.38 * bulk, 0.06, 0.28 * bulk)), Vector3(0, 0.06, 0), Vector3.ONE, dark) # belt
	_mesh(hips, _box(Vector3(0.08, 0.08, 0.06)), Vector3(-0.15, 0.03, -0.13), Vector3.ONE, dark) # pouches
	_mesh(hips, _box(Vector3(0.08, 0.08, 0.06)), Vector3(0.15, 0.03, -0.13), Vector3.ONE, dark)
	# Backpack with a status light.
	_mesh(spine, _box(Vector3(0.3, 0.36, 0.14)), Vector3(0, 0.34, 0.19 * bulk), Vector3.ONE, dark)
	_mesh(spine, _box(Vector3(0.22, 0.05, 0.03)), Vector3(0, 0.46, 0.27 * bulk), Vector3.ONE, visor)
	_mesh(spine, _capsule(0.03, 0.3), Vector3(0.12, 0.38, 0.27 * bulk), Vector3.ONE, armor) # tank
	# Shoulder guards, gauntlets, knee pads, boots.
	for sh in [l_shoulder, r_shoulder]:
		_mesh(sh, _sphere(0.085), Vector3(0, 0.0, 0), Vector3(1.25, 0.8, 1.2), armor)
	for el in [l_elbow, r_elbow]:
		_mesh(el, _capsule(0.058, 0.16), Vector3(0, -0.18, 0), Vector3.ONE, armor)
	for kn in [l_knee, r_knee]:
		_mesh(kn, _sphere(0.065), Vector3(0, 0.0, -0.05), Vector3(1.0, 1.1, 0.7), armor)
		_mesh(kn, _box(Vector3(0.13, 0.12, 0.3)), Vector3(0, -0.42, -0.04), Vector3.ONE, dark)
	for hp in [l_hip, r_hip]:
		_mesh(hp, _box(Vector3(0.11, 0.2, 0.06)), Vector3(0, -0.2, -0.08), Vector3.ONE, armor) # thigh plate


## The Bloom's damage on a zombie: glowing veins along limbs, exposed ribs,
## a torn jaw and fungal growth bursting from the back.
func _build_rot(veins: Material, skin: Material, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var bone := Mat_flat(Color(0.52, 0.47, 0.38), 0.7, 0.0)
	var wound := Mat_flat(Color(0.25, 0.04, 0.03), 0.35, 0.0)
	# Veins down the arms and neck.
	for el in [l_elbow, r_elbow, l_shoulder, r_shoulder]:
		if rng.randf() < 0.75:
			var v := _mesh(el, _capsule(0.008, 0.2), Vector3(rng.randf_range(-0.03, 0.03), -0.13, -0.045), Vector3.ONE, veins)
			v.rotation.z = rng.randf_range(-0.3, 0.3)
	_mesh(neck, _capsule(0.01, 0.12), Vector3(0.03, 0.04, -0.045), Vector3.ONE, veins)
	# Exposed ribs through a torn shirt (the sculpted Blender torso has its own).
	if rng.randf() < 0.6 and not _body_kit:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		_mesh(spine, _box(Vector3(0.14, 0.18, 0.02)), Vector3(side * 0.08, 0.32, -0.135 * bulk), Vector3.ONE, wound)
		for i in 4:
			_mesh(spine, _capsule(0.008, 0.11), Vector3(side * 0.08, 0.26 + i * 0.04, -0.142 * bulk), Vector3.ONE, bone).rotation.z = PI / 2.0 + side * 0.25
	# Blood down the chest from the mouth.
	if not _body_kit:
		_mesh(spine, _capsule(0.012, 0.24), Vector3(rng.randf_range(-0.04, 0.04), 0.42, -0.148 * bulk), Vector3.ONE, wound)
	# Fungal stalks bursting out of the back and head.
	for i in rng.randi_range(2, 5):
		var stalk := _mesh(spine, _capsule(0.025, rng.randf_range(0.15, 0.35)), Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.25, 0.55), 0.13 * bulk), Vector3.ONE, skin)
		stalk.rotation = Vector3(rng.randf_range(0.4, 1.1), 0, rng.randf_range(-0.6, 0.6))
		_mesh(stalk, _sphere(0.035), Vector3(0, 0.15, 0), Vector3.ONE, veins)
	if rng.randf() < 0.5:
		_mesh(head, _sphere(0.06), Vector3(rng.randf_range(-0.07, 0.07), 0.2, 0.03), Vector3(1.0, 0.7, 1.0), veins)


## Zombie face: hollow black eye sockets with pinpoint glowing pupils, a gaping
## mouth, a hinged lower jaw full of teeth, and blood running off the chin.
func _build_scary_face(eye_mat: Material) -> void:
	var socket := Mat_flat(Color(0.015, 0.01, 0.01), 0.9, 0.0)
	var mouth := Mat_flat(Color(0.08, 0.0, 0.0), 0.4, 0.0)
	var tooth := Mat_flat(Color(0.72, 0.66, 0.5), 0.5, 0.0)
	var blood := Mat_flat(Color(0.22, 0.02, 0.01), 0.25, 0.0)
	var glow: Color = (eye_mat as StandardMaterial3D).emission if eye_mat is StandardMaterial3D else Color(0.8, 1.0, 0.9)
	var pupil := Mat_emissive(glow.lightened(0.4), 6.0)
	for x in [-0.04, 0.04]:
		_mesh(head, _sphere(0.03), Vector3(x, 0.112, -0.088), Vector3(1.25, 0.95, 0.6), socket)
		_mesh(head, _sphere(0.008), Vector3(x, 0.11, -0.104), Vector3.ONE, pupil).set_meta("keep", true) # kept with the kit head
	# Gaping mouth and upper teeth.
	_mesh(head, _sphere(0.042), Vector3(0, 0.025, -0.088), Vector3(1.2, 1.15, 0.55), mouth)
	for i in 7:
		var x := -0.033 + i * 0.011
		_mesh(head, _box(Vector3(0.007, 0.016 + (i % 2) * 0.008, 0.007)), Vector3(x, 0.05, -0.108), Vector3.ONE, tooth)
	# Lower jaw on a hinge (animated: hangs open, gnashes when attacking).
	jaw = _pivot(head, Vector3(0, 0.05, -0.02))
	_mesh(jaw, _sphere(0.055), Vector3(0, -0.04, -0.045), Vector3(1.0, 0.55, 1.05), _skin_mat)
	for i in 6:
		var x := -0.028 + i * 0.011
		_mesh(jaw, _box(Vector3(0.007, 0.018, 0.007)), Vector3(x, -0.02, -0.09), Vector3.ONE, tooth)
	_mesh(jaw, _box(Vector3(0.025, 0.07, 0.006)), Vector3(0.012, -0.08, -0.085), Vector3.ONE, blood)
	_mesh(head, _box(Vector3(0.02, 0.05, 0.006)), Vector3(-0.03, 0.005, -0.11), Vector3.ONE, blood)


## Long bony claws on a zombie hand.
func _build_claws(hand: Node3D) -> void:
	var claw := Mat_flat(Color(0.2, 0.17, 0.13), 0.4, 0.0)
	for i in 4:
		var c := _mesh(hand, _capsule(0.005, 0.15), Vector3(-0.024 + i * 0.016, -0.11, -0.015), Vector3.ONE, claw)
		c.rotation = Vector3(-0.45, 0, (i - 1.5) * 0.18) # splayed, hooked forward

## The meshes of a Blender part kit, by object name (loaded once, shared).
static func kit(path: String) -> Dictionary:
	if _kits.has(path):
		return _kits[path]
	var d := {}
	if ResourceLoader.exists(path):
		var inst: Node = (load(path) as PackedScene).instantiate()
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			d[String(mi.name)] = (mi as MeshInstance3D).mesh
		inst.free()
	_kits[path] = d
	return d


## Parent one kit part to a joint, swapping its named materials (map).
func _kit_part(parent: Node3D, k: Dictionary, part: String, map: Dictionary, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	if not k.has(part):
		return null
	var mesh: Mesh = k[part]
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = scl
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i)
		if m and map.has(m.resource_name):
			mi.set_surface_override_material(i, map[m.resource_name])
	parent.add_child(mi)
	meshes.append(mi)
	return mi


## Remove the procedural meshes directly under a joint (except ones marked
## "keep", like the glowing pupils), so a kit part can take their place.
func _strip(joint: Node3D) -> void:
	for c in joint.get_children():
		if c is MeshInstance3D and not c.has_meta("keep"):
			meshes.erase(c)
			c.free()


## Zombies: swap in the sculpted Blender parts (see the header).
func _apply_zombie_kit(seed_value: int) -> void:
	var k := kit(ZOMBIE_KIT)
	if k.is_empty():
		return
	var map := {"Skin": _skin_mat}
	_strip(head)
	_kit_part(head, k, "Head_%d" % (absi(seed_value) % 3), map)
	if jaw:
		_strip(jaw)
		_kit_part(jaw, k, "Jaw_0", map)
	var limb := Vector3.ONE * lerpf(1.0, bulk, 0.6)
	for side in [[l_shoulder, l_elbow, l_hand, -1.0], [r_shoulder, r_elbow, r_hand, 1.0]]:
		var mirror := Vector3(side[3], 1.0, 1.0) * limb
		_strip(side[0])
		_kit_part(side[0], k, "UpperArm_0", map, mirror)
		_strip(side[1])
		_kit_part(side[1], k, "Forearm_0", map, mirror)
		_strip(side[2])
		_kit_part(side[2], k, "Claw_0", map, mirror * 1.15)
	_kit_part(spine, k, "SpineRidge_0", map, Vector3(bulk, 1.0, bulk))
	if absi(seed_value) % 2 == 0 and not _belly:
		_kit_part(spine, k, "Ribs_0", map, Vector3(bulk, 1.0, bulk))


## Zombies: sculpted torso (torn shirt, tatters, wounds), belted trousers,
## creased trouser legs with ragged cuffs and real boots from body_kit.glb,
## in place of the lathed tubes. Each takes this body's own materials.
func _apply_body_kit(seed_value: int, skin: Material, shirt: Material, pants: Material, shoes: Material, belly: bool) -> void:
	var k := kit(BODY_KIT)
	if k.is_empty():
		return
	var map := {"Skin": skin, "Shirt": shirt, "Pants": pants, "Shoes": shoes}
	var w := Vector3(bulk, 1.0, bulk)
	_body_kit = true
	_belly = belly
	if not female:
		_strip(spine)
		_kit_part(spine, k, "Z_Torso_%d" % (int(absi(seed_value) / 3.0) % 3), map, w)
		if belly:
			_mesh(spine, _sphere(0.3), Vector3(0, 0.2, -0.12), Vector3(1.1, 1.0, 1.0), skin)
		_strip(hips)
		_kit_part(hips, k, "Z_Pelvis_0", map, w)
	for pair in [[l_hip, l_knee, -1.0], [r_hip, r_knee, 1.0]]:
		var lw := Vector3(0.95, 1.0, 0.95) if female else Vector3(bulk, 1.0, bulk)
		_strip(pair[0])
		_kit_part(pair[0], k, "Z_Thigh_0", map, lw * Vector3(pair[2], 1.0, 1.0))
		_strip(pair[1])
		_kit_part(pair[1], k, "Z_Shin_%d" % (int(absi(seed_value) / 7.0) % 2), map, lw * Vector3(pair[2], 1.0, 1.0))
		_kit_part(pair[1], k, "Boot_0", map, Vector3(pair[2], 1.0, 1.0))
	_feet.clear()


## Survivors: modelled boots instead of the box feet.
func _apply_boots(shoes: Material) -> void:
	var k := kit(BODY_KIT)
	if k.is_empty() or _feet.size() != 2:
		return
	for i in 2:
		var f: MeshInstance3D = _feet[i]
		var knee := f.get_parent() as Node3D
		meshes.erase(f)
		f.free()
		_kit_part(knee, k, "Boot_0", {"Shoes": shoes}, Vector3(-1.0 if i == 0 else 1.0, 1.0, 1.0))
	_feet.clear()


static func Mat_flat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var key := "flat%s%f%f" % [c, rough, metal]
	if not _mesh_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func Mat_emissive(c: Color, energy: float) -> StandardMaterial3D:
	var key := "emi%s%f" % [c, energy]
	if not _mesh_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
		_mesh_cache[key] = m
	return _mesh_cache[key]


## Swap in an imported model: hide the procedural meshes but keep the joints
## (other code still reads them), and drive the model's own animations.
func _use_external(path: String) -> void:
	var scene: PackedScene = load(path)
	if scene == null:
		return
	external = scene.instantiate()
	add_child(external)
	for m in meshes:
		m.visible = false
	meshes.clear()
	for n in external.find_children("*", "MeshInstance3D", true, false):
		meshes.append(n)
	var players := external.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		_anim = players[0]


func _play_external(speed: float) -> void:
	if _anim == null:
		return
	var want := "idle"
	if pose == Pose.DEAD:
		want = "death"
	elif attack > 0.5:
		want = "attack"
	elif speed > 3.5:
		want = "run"
	elif speed > 0.4:
		want = "walk"
	if not _anim.has_animation(want):
		return
	if want != _anim_name:
		_anim_name = want
		_anim.play(want, 0.2)


func set_shadow_only(enabled: bool) -> void:
	for m in meshes:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func set_layers(layer_bits: int) -> void:
	for m in meshes:
		m.layers = layer_bits


# ---------------------------------------------------------------- animation

## speed = how fast the body is moving (m/s). Call every frame.
func animate(delta: float, speed: float) -> void:
	_t += delta
	if external:
		_play_external(speed)
	flinch = move_toward(flinch, 0.0, delta * 3.0)
	attack = move_toward(attack, 0.0, delta * 2.2)
	if pose != Pose.JET:
		_jet_t0 = -1.0
	if pose != Pose.HARNESS and pose != Pose.KICK:
		_script_t0 = -1.0
	match pose:
		Pose.DOWNED:
			_pose_downed()
			return
		Pose.DEAD:
			return
		Pose.CROUCH:
			if is_zombie:
				_pose_crouch(0.0)
			else:
				_pose_survivor_crouch(speed)
			return
		Pose.PINNING:
			_pose_crouch(1.0)
			return
		Pose.SIT:
			_pose_sit()
			return
		Pose.PRONE:
			_pose_prone(delta, speed)
			return
		Pose.DIVE, Pose.BELLY:
			_pose_dive(pose == Pose.BELLY)
			return
		Pose.JET:
			_pose_jet()
			return
		Pose.HARNESS:
			_pose_harness()
			return
		Pose.CHARGE:
			_pose_charge()
			return
		Pose.KICK:
			_pose_kick()
			return

	var run := clampf(speed / 4.5, 0.0, 1.0)
	var moving := clampf(speed / 1.2, 0.0, 1.0)
	var stride := lerpf(0.35, 0.85, run) * moving
	phase += delta * (1.5 + speed * 1.9)
	var s := sin(phase)
	var c := cos(phase)

	l_hip.rotation = Vector3(s * stride, 0, 0)
	r_hip.rotation = Vector3(-s * stride * (1.0 - limp * 0.6), 0, 0)
	l_knee.rotation.x = -(0.08 + maxf(0.0, c) * stride * 1.5)
	r_knee.rotation.x = -(0.08 + maxf(0.0, -c) * stride * 1.5 * (1.0 - limp * 0.6))
	var crouch_drop := 0.06 * run if is_zombie else 0.03 * run
	hips.position.y = 0.95 - absf(c) * 0.05 * stride - crouch_drop - limp * maxf(0.0, -s) * 0.05
	hips.rotation = Vector3(0, s * 0.1 * stride, 0)

	var lean := -hunch - run * (0.4 if is_zombie else 0.12)
	spine.rotation = Vector3(lean + flinch * 0.8, -s * 0.12 * stride, sin(phase * 0.5) * (0.06 if is_zombie else 0.0))
	head.rotation = Vector3(-lean * 0.7 - (pitch * 0.5 if not is_zombie else 0.0), 0, head_tilt + (sin(phase * 0.5) * 0.06 if is_zombie else 0.0))
	if is_zombie:
		# Unnatural, jerky head twitches and a hanging, gnashing jaw.
		_twitch_t -= delta
		if _twitch_t <= 0.0:
			_twitch_t = randf_range(0.5, 2.8)
			_twitch = Vector3(randf_range(-0.45, 0.45), randf_range(-0.8, 0.8), randf_range(-0.7, 0.7))
		_twitch = _twitch.move_toward(Vector3.ZERO, delta * 3.5)
		head.rotation += _twitch
		if jaw:
			jaw.rotation.x = 0.5 + sin(_t * 1.7) * 0.1 + absf(sin(_t * 14.0)) * 0.35 * sin(attack * PI)

	if is_zombie:
		var swing := sin(attack * PI) # 0 -> 1 -> 0 over the attack
		if attack > 0.0 and attack_style != 0:
			_attack_pose(swing)
		elif arms_forward or attack > 0.0:
			var reach := 1.3 + sin(phase * 0.5) * 0.12 + swing * 1.1
			l_shoulder.rotation = Vector3(reach + sin(_t * 1.7) * 0.05, 0.0, 0.2)
			r_shoulder.rotation = Vector3(reach + cos(_t * 1.9) * 0.05, 0.0, -0.2)
			l_elbow.rotation.x = 0.25 + swing * 0.3
			r_elbow.rotation.x = 0.2 + swing * 0.3
		else:
			l_shoulder.rotation = Vector3(-s * stride * 0.9, 0, 0.12)
			r_shoulder.rotation = Vector3(s * stride * 0.9, 0, -0.12)
			l_elbow.rotation.x = 0.3 + run * 0.6
			r_elbow.rotation.x = 0.3 + run * 0.6
	else:
		# Survivor: both hands on the gun, arms follow the aim pitch.
		r_shoulder.rotation = Vector3(1.2 + pitch, -0.1, -0.3)
		r_elbow.rotation = Vector3(0.45, 0, 0)
		l_shoulder.rotation = Vector3(1.3 + pitch, 0.25, 0.6)
		l_elbow.rotation = Vector3(0.7, 0, 0)
		_melee_overlay()


## The other zombie strikes. `attack` runs 1 -> 0 over the strike, so
## (1 - attack) is how far through it we are; swing = sin(attack * PI).
func _attack_pose(swing: float) -> void:
	var k := 1.0 - attack
	match attack_style:
		1: # overhead slam: both arms raised high, then hammered down
			var up := 2.9 - smoothstep(0.35, 0.6, k) * 2.0
			l_shoulder.rotation = Vector3(up, 0.0, 0.25)
			r_shoulder.rotation = Vector3(up, 0.0, -0.25)
			l_elbow.rotation.x = 0.5 * (1.0 - k)
			r_elbow.rotation.x = 0.5 * (1.0 - k)
			spine.rotation.x += -0.25 + smoothstep(0.35, 0.6, k) * 0.8
		2: # lunging bite: arms grab wide, torso and head snap forward
			l_shoulder.rotation = Vector3(1.4, 0.0, 0.9 - swing * 0.6)
			r_shoulder.rotation = Vector3(1.4, 0.0, -0.9 + swing * 0.6)
			l_elbow.rotation.x = 0.6
			r_elbow.rotation.x = 0.6
			spine.rotation.x += swing * 0.7
			head.rotation.x += swing * 0.5
			if jaw:
				jaw.rotation.x = 0.4 + swing * 0.7
		3: # backhand: one arm sweeps across the body, the torso twists into it
			r_shoulder.rotation = Vector3(1.5, 0.0, -1.6 + k * 2.6)
			r_elbow.rotation.x = 0.2
			l_shoulder.rotation = Vector3(0.6, 0.0, 0.3)
			l_elbow.rotation.x = 0.8
			spine.rotation.y += -0.6 + k * 1.2
		4: # berserk flurry: alternating wild hacks, shoulders thrashing
			var flip := 1.0 if int(phase * 3.0) % 2 == 0 else -1.0
			l_shoulder.rotation = Vector3(1.2 + swing * 1.6 * flip, 0.0, 0.3)
			r_shoulder.rotation = Vector3(1.2 - swing * 1.6 * flip, 0.0, -0.3)
			l_elbow.rotation.x = 0.4 + swing * 0.5
			r_elbow.rotation.x = 0.4 + swing * 0.5
			spine.rotation.y += swing * 0.5 * flip
			spine.rotation.x += 0.25


func _pose_downed() -> void:
	hips.position.y = 0.22
	hips.rotation = Vector3.ZERO
	spine.rotation = Vector3(0.55, 0, 0.1)
	head.rotation = Vector3(-0.45, 0, 0.15)
	l_hip.rotation = Vector3(1.45, 0, 0.15)
	r_hip.rotation = Vector3(1.3, 0, -0.1)
	l_knee.rotation.x = -0.35
	r_knee.rotation.x = -0.7
	r_shoulder.rotation = Vector3(1.0 + pitch, 0, -0.2)
	r_elbow.rotation = Vector3(0.4, 0, 0)
	l_shoulder.rotation = Vector3(0.2, 0, 0.5)
	l_elbow.rotation = Vector3(0.6, 0, 0)


var _jet_t0 := -1.0
var _crawl := 0.0
## Melee (survivors): 0..1 through a swing, and which swing of the combo.
var melee_t := -1.0
var melee_style := 0


## Sat in a car seat: thighs forward, shins down, still aiming.
func _pose_sit() -> void:
	hips.position.y = 0.42
	hips.rotation = Vector3(0.12, 0, 0)
	spine.rotation = Vector3(-0.18, 0, 0)
	head.rotation = Vector3(0.1 - pitch * 0.5, 0, 0)
	l_hip.rotation = Vector3(1.45, 0, 0.12)
	r_hip.rotation = Vector3(1.45, 0, -0.12)
	l_knee.rotation.x = -1.25
	r_knee.rotation.x = -1.35
	r_shoulder.rotation = Vector3(1.2 + pitch, -0.1, -0.3)
	r_elbow.rotation = Vector3(0.45, 0, 0)
	l_shoulder.rotation = Vector3(1.3 + pitch, 0.25, 0.6)
	l_elbow.rotation = Vector3(0.7, 0, 0)
	_melee_overlay()


## Flat on the belly, gun out in front; legs and elbows work when crawling.
func _pose_prone(delta: float, speed: float) -> void:
	_crawl += delta * speed * 3.2
	var mv := clampf(speed / 0.8, 0.0, 1.0)
	var s := sin(_crawl) * mv
	hips.position.y = 0.2
	hips.rotation = Vector3(-PI * 0.5 + 0.06, s * 0.06, 0)
	spine.rotation = Vector3(0.08, s * 0.1, s * 0.05)
	head.rotation = Vector3(1.3 - pitch * 0.4, 0, 0)
	l_hip.rotation = Vector3(0.1 + s * 0.35, 0, 0.18 + maxf(s, 0.0) * 0.3)
	r_hip.rotation = Vector3(0.1 - s * 0.35, 0, -0.18 - maxf(-s, 0.0) * 0.3)
	l_knee.rotation.x = -0.15 - maxf(s, 0.0) * 1.1
	r_knee.rotation.x = -0.15 - maxf(-s, 0.0) * 1.1
	r_shoulder.rotation = Vector3(2.75 + pitch * 0.6 + s * 0.08, -0.1, -0.25)
	r_elbow.rotation = Vector3(0.75, 0, 0)
	l_shoulder.rotation = Vector3(2.85 + pitch * 0.6 - s * 0.12, 0.2, 0.35)
	l_elbow.rotation = Vector3(0.95, 0, 0)


## Dolphin dive: launched flat out like a torpedo, gun first. `belly`:
## landed and sliding along the ground on your chest.
func _pose_dive(belly: bool) -> void:
	hips.position.y = 0.3 if belly else 0.75
	hips.rotation = Vector3(-PI * 0.5 + (0.12 if belly else 0.35), 0, 0)
	spine.rotation = Vector3(0.05 if belly else -0.12, 0, 0)
	head.rotation = Vector3(1.25 - pitch * 0.4, 0, 0)
	var kick := sin(_t * 7.0) * (0.0 if belly else 0.12)
	l_hip.rotation = Vector3(-0.15 + kick, 0, 0.08)
	r_hip.rotation = Vector3(-0.05 - kick, 0, -0.08)
	l_knee.rotation.x = -0.25 if belly else -0.55
	r_knee.rotation.x = -0.4 if belly else -0.9
	r_shoulder.rotation = Vector3(2.7 + pitch * 0.5, -0.1, -0.25)
	r_elbow.rotation = Vector3(0.55, 0, 0)
	l_shoulder.rotation = Vector3(2.8 + pitch * 0.5, 0.2, 0.35)
	l_elbow.rotation = Vector3(0.8, 0, 0)


## Rocket Boots: a crouched spring off the ground with the knees tucked,
## then stretched out flying low and fast, free arm swept back, one fist
## of the gun forward like a hero landing in reverse.
func _pose_jet() -> void:
	if _jet_t0 < 0.0:
		_jet_t0 = _t
	var k := clampf((_t - _jet_t0) / 0.18, 0.0, 1.0) # 0 tuck -> 1 stretched
	var e := k * k * (3.0 - 2.0 * k)
	hips.position.y = lerpf(0.6, 0.85, e)
	hips.rotation = Vector3(lerpf(-0.35, -1.05, e), 0, sin(_t * 9.0) * 0.06)
	spine.rotation = Vector3(lerpf(0.5, 0.1, e), 0, 0)
	head.rotation = Vector3(lerpf(-0.1, 0.85, e) - pitch * 0.4, 0, 0)
	l_hip.rotation = Vector3(lerpf(1.7, -0.25, e), 0, 0.06)
	r_hip.rotation = Vector3(lerpf(1.3, 0.05, e), 0, -0.06)
	l_knee.rotation.x = lerpf(-2.1, -0.35, e)
	r_knee.rotation.x = lerpf(-1.8, -0.8, e)
	r_shoulder.rotation = Vector3(lerpf(1.2, 2.2, e) + pitch * 0.5, -0.1, -0.3)
	r_elbow.rotation = Vector3(0.4, 0, 0)
	l_shoulder.rotation = Vector3(lerpf(0.4, -0.9, e), 0.0, lerpf(0.5, 0.35, e)) # swept back
	l_elbow.rotation = Vector3(lerpf(1.2, 0.2, e), 0, 0)


var _script_t0 := -1.0

func _script_k(length: float) -> float:
	if _script_t0 < 0.0:
		_script_t0 = _t
	return clampf((_t - _script_t0) / length, 0.0, 1.0)


## Suiting up for an EVA (2.4 s): hands up over the head pulling the straps
## down onto the shoulders, both hands snapping the chest buckle, then
## reaching up to twist the helmet seal.
func _pose_harness() -> void:
	var k := _script_k(2.4)
	hips.position.y = 0.95
	hips.rotation = Vector3.ZERO
	l_hip.rotation = Vector3(0.05, 0, 0.06)
	r_hip.rotation = Vector3(-0.05, 0, -0.06)
	l_knee.rotation.x = -0.1
	r_knee.rotation.x = -0.1
	var straps := 1.0 - smoothstep(0.0, 0.4, k) # arms come down from overhead
	var buckle := smoothstep(0.3, 0.45, k) * (1.0 - smoothstep(0.62, 0.72, k))
	var helmet := smoothstep(0.66, 0.8, k)
	var up := lerpf(1.0, 2.9, straps)
	var sh_x := lerpf(up, 0.9, buckle)
	sh_x = lerpf(sh_x, 2.5, helmet)
	l_shoulder.rotation = Vector3(sh_x, 0.0, lerpf(0.5, 0.35, buckle) + helmet * 0.4)
	r_shoulder.rotation = Vector3(sh_x, 0.0, -lerpf(0.5, 0.35, buckle) - helmet * 0.4)
	l_elbow.rotation = Vector3(lerpf(0.6, 1.9, buckle) + helmet * 1.2, 0, 0)
	r_elbow.rotation = Vector3(lerpf(0.6, 1.9, buckle) + helmet * 1.2, 0, 0)
	spine.rotation = Vector3(0.15 * buckle - 0.08 * straps, sin(k * 12.0) * 0.05 * straps, 0)
	head.rotation = Vector3(0.35 * buckle - 0.1 * helmet, 0, sin(_t * 9.0) * 0.08 * helmet)


## Rocket Charge: flying forward behind the weapon, both hands driving it
## out in front, body stretched flat out, legs streaming behind the boots.
func _pose_charge() -> void:
	var flutter := sin(_t * 30.0) * 0.06
	hips.position.y = 0.95
	hips.rotation = Vector3(-0.55, 0, 0) # pitched forward into it
	spine.rotation = Vector3(-0.25, 0, 0)
	head.rotation = Vector3(0.6, 0, 0) # eyes up, on the target
	l_shoulder.rotation = Vector3(1.75, 0.0, 0.25)
	r_shoulder.rotation = Vector3(1.6, 0.0, -0.15)
	l_elbow.rotation = Vector3(0.2, 0, 0)
	r_elbow.rotation = Vector3(0.35, 0, 0)
	l_hip.rotation = Vector3(-0.35 + flutter, 0, 0.05)
	r_hip.rotation = Vector3(-0.15 - flutter, 0, -0.05)
	l_knee.rotation.x = -0.5
	r_knee.rotation.x = -0.25


## Flat on your back, kicking something off you with both feet.
func _pose_kick() -> void:
	var k := _script_k(0.5)
	var kick := sin(minf(k, 1.0) * PI) # out and back
	hips.position.y = 0.2
	hips.rotation = Vector3(PI * 0.5 - 0.15, 0, 0) # on the back
	spine.rotation = Vector3(-0.4, 0, 0)
	head.rotation = Vector3(-0.5, 0, 0)
	l_hip.rotation = Vector3(lerpf(2.2, 1.1, kick), 0, 0.15)
	r_hip.rotation = Vector3(lerpf(2.1, 1.0, kick), 0, -0.15)
	l_knee.rotation.x = lerpf(-2.2, -0.05, kick)
	r_knee.rotation.x = lerpf(-2.1, -0.1, kick)
	l_shoulder.rotation = Vector3(0.6, 0, 1.0)
	r_shoulder.rotation = Vector3(0.6, 0, -1.0)
	l_elbow.rotation.x = 1.2
	r_elbow.rotation.x = 1.2


## Survivor melee in third person, layered on whatever the legs are doing:
## a wind-up over the shoulder, a hard follow-through, the torso throwing
## its weight into it. Styles: 0 forehand slash, 1 backhand, 2 overhead
## smash, 3 thrust / bash.
func _melee_overlay() -> void:
	if melee_t < 0.0 or is_zombie:
		return
	var k := melee_t
	var wind := smoothstep(0.0, 0.25, k) * (1.0 - smoothstep(0.25, 0.42, k))
	var hit := smoothstep(0.25, 0.45, k) * (1.0 - smoothstep(0.7, 1.0, k))
	match melee_style % 4:
		0:
			r_shoulder.rotation = Vector3(1.6 + wind * 0.9 - hit * 0.3, -0.1, -0.3 - wind * 1.1 + hit * 1.9)
			r_elbow.rotation.x = 0.4 + wind * 1.1 - hit * 0.3
			spine.rotation.y += wind * 0.55 - hit * 0.75
		1:
			r_shoulder.rotation = Vector3(1.4 + wind * 0.6, 0.0, 1.0 * wind - hit * 1.6 - 0.2)
			r_elbow.rotation.x = 0.3 + wind * 1.3
			spine.rotation.y += -wind * 0.6 + hit * 0.7
		2:
			r_shoulder.rotation = Vector3(1.3 + wind * 1.8 - hit * 1.2, -0.1, -0.2)
			l_shoulder.rotation = Vector3(1.3 + wind * 1.8 - hit * 1.2, 0.1, 0.2)
			r_elbow.rotation.x = 0.3 + wind * 0.9
			l_elbow.rotation.x = 0.3 + wind * 0.9
			spine.rotation.x += -wind * 0.35 + hit * 0.55
		3:
			r_shoulder.rotation = Vector3(1.4 + hit * 0.25, -0.1, -0.3)
			r_elbow.rotation.x = 1.4 * wind + 0.15 * (1.0 - hit)
			spine.rotation.x += hit * 0.3
			spine.rotation.y += -wind * 0.3 + hit * 0.2
	hips.rotation.y += hit * 0.15 * (1.0 if melee_style % 2 == 0 else -1.0)


## Crouched to pounce (amount 0) or on top of a victim clawing (amount 1).
func _pose_crouch(clawing: float) -> void:
	hips.position.y = 0.5
	hips.rotation = Vector3.ZERO
	spine.rotation = Vector3(-0.9, 0, 0)
	head.rotation = Vector3(0.6, 0, head_tilt)
	l_hip.rotation = Vector3(1.3, 0, 0.25)
	r_hip.rotation = Vector3(1.3, 0, -0.25)
	l_knee.rotation.x = -2.1
	r_knee.rotation.x = -2.1
	var claw := sin(_t * 18.0) * 0.7 * clawing
	l_shoulder.rotation = Vector3(1.1 + claw, 0, 0.3)
	r_shoulder.rotation = Vector3(1.1 - claw, 0, -0.3)
	l_elbow.rotation.x = 0.5
	r_elbow.rotation.x = 0.5


## A survivor crouching (or sliding when moving fast), still aiming.
func _pose_survivor_crouch(speed: float) -> void:
	var sliding := speed > 6.0
	phase += get_physics_process_delta_time() * (1.0 + speed * 1.2)
	var s := sin(phase) * clampf(speed / 3.0, 0.0, 1.0) * (0.0 if sliding else 0.35)
	hips.position.y = 0.45 if sliding else 0.62
	hips.rotation = Vector3(-0.5 if sliding else 0.0, 0, 0)
	spine.rotation = Vector3(0.35 if sliding else -0.25, 0, 0)
	head.rotation = Vector3(-pitch * 0.5, 0, 0)
	l_hip.rotation = Vector3((1.5 if sliding else 1.1) + s, 0, 0.1)
	r_hip.rotation = Vector3((0.6 if sliding else 1.1) - s, 0, -0.1)
	l_knee.rotation.x = -0.3 if sliding else -1.6
	r_knee.rotation.x = -1.9 if sliding else -1.6
	r_shoulder.rotation = Vector3(1.2 + pitch, -0.1, -0.3)
	r_elbow.rotation = Vector3(0.45, 0, 0)
	l_shoulder.rotation = Vector3(1.3 + pitch, 0.25, 0.6)
	l_elbow.rotation = Vector3(0.7, 0, 0)
	_melee_overlay()


## Limp, sprawled limbs for a corpse. The owner rotates the whole body to the floor.
## Ice-axe climbing on a vertical face: arms overhead, swinging alternately,
## knees driving up, chest against the ice. `t` advances with height climbed.
func pose_climb(t: float) -> void:
	var s := sin(t * PI * 2.0)
	l_shoulder.rotation = Vector3(2.7 + s * 0.35, 0.0, 0.25)
	r_shoulder.rotation = Vector3(2.7 - s * 0.35, 0.0, -0.25)
	l_elbow.rotation.x = 0.5 - s * 0.35
	r_elbow.rotation.x = 0.5 + s * 0.35
	l_hip.rotation = Vector3(0.55 - s * 0.35, 0, 0)
	r_hip.rotation = Vector3(0.55 + s * 0.35, 0, 0)
	l_knee.rotation.x = -(0.9 - s * 0.4)
	r_knee.rotation.x = -(0.9 + s * 0.4)
	hips.position.y = 0.95
	hips.rotation = Vector3.ZERO
	spine.rotation = Vector3(-0.12, s * 0.08, 0)
	head.rotation = Vector3(-0.35, 0, 0)


func pose_dead() -> void:
	pose = Pose.DEAD
	if external:
		_play_external(0.0)
	hips.position.y = 0.95
	spine.rotation = Vector3(randf_range(-0.2, 0.3), randf_range(-0.3, 0.3), 0)
	head.rotation = Vector3(randf_range(-0.3, 0.5), 0, randf_range(-0.8, 0.8))
	l_shoulder.rotation = Vector3(randf_range(-0.5, 2.5), 0, randf_range(0.6, 1.5))
	r_shoulder.rotation = Vector3(randf_range(-0.5, 2.5), 0, -randf_range(0.6, 1.5))
	l_elbow.rotation.x = randf_range(0.0, 1.2)
	r_elbow.rotation.x = randf_range(0.0, 1.2)
	l_hip.rotation = Vector3(randf_range(-0.2, 0.5), 0, randf_range(0.0, 0.3))
	r_hip.rotation = Vector3(randf_range(-0.2, 0.5), 0, -randf_range(0.0, 0.3))
	l_knee.rotation.x = -randf_range(0.0, 0.9)
	r_knee.rotation.x = -randf_range(0.0, 0.9)


# ---------------------------------------------------------------- building helpers

func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, scl: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scl
	mi.material_override = mat
	parent.add_child(mi)
	meshes.append(mi)
	return mi


## A smooth body segment lathed round the y axis through elliptical
## cross-sections [y, half-width x, half-depth z], capped at both ends
## (rounded caps with `round_ends`). Cached by profile.
static func _lathe(profile: Array, round_ends: bool = false) -> ArrayMesh:
	var key := "l" + str(profile) + str(round_ends)
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var secs: Array = profile.duplicate()
	if round_ends: # add shrinking rings past each end, like a capsule
		var a: Array = secs[0]
		var b: Array = secs[secs.size() - 1]
		var up := 1.0 if float(a[0]) > float(b[0]) else -1.0
		secs.push_front([float(a[0]) + up * float(a[1]) * 0.45, float(a[1]) * 0.75, float(a[2]) * 0.75])
		secs.push_front([float(a[0]) + up * float(a[1]) * 0.8, float(a[1]) * 0.3, float(a[2]) * 0.3])
		secs.push_back([float(b[0]) - up * float(b[1]) * 0.45, float(b[1]) * 0.75, float(b[2]) * 0.75])
		secs.push_back([float(b[0]) - up * float(b[1]) * 0.8, float(b[1]) * 0.3, float(b[2]) * 0.3])
	var N := 18
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for sec in secs:
		var ring: Array = []
		for i in N:
			var ang := TAU * i / N
			ring.append(Vector3(cos(ang) * float(sec[1]), float(sec[0]), sin(ang) * float(sec[2])))
		rings.append(ring)
	for r in rings.size() - 1:
		for i in N:
			var a: Vector3 = rings[r][i]
			var b: Vector3 = rings[r][(i + 1) % N]
			var c: Vector3 = rings[r + 1][(i + 1) % N]
			var d: Vector3 = rings[r + 1][i]
			if float(secs[r][0]) > float(secs[r + 1][0]):
				st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
				st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
			else:
				st.add_vertex(a); st.add_vertex(c); st.add_vertex(b)
				st.add_vertex(a); st.add_vertex(d); st.add_vertex(c)
	# End caps (fans).
	for e in [0, rings.size() - 1]:
		var ctr := Vector3(0, float(secs[e][0]), 0)
		var top: bool = (e == 0) == (float(secs[0][0]) > float(secs[secs.size() - 1][0]))
		for i in N:
			var a: Vector3 = rings[e][i]
			var b: Vector3 = rings[e][(i + 1) % N]
			if top:
				st.add_vertex(ctr); st.add_vertex(b); st.add_vertex(a)
			else:
				st.add_vertex(ctr); st.add_vertex(a); st.add_vertex(b)
	st.index() # merge shared vertices so the normals come out smooth
	st.generate_normals()
	var m := st.commit()
	_mesh_cache[key] = m
	return m


static func _capsule(radius: float, height: float) -> CapsuleMesh:
	var key := "c%.3f_%.3f" % [radius, height]
	if not _mesh_cache.has(key):
		var m := CapsuleMesh.new()
		m.radius = radius
		m.height = height
		m.radial_segments = 20
		m.rings = 8
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _sphere(radius: float) -> SphereMesh:
	var key := "s%.3f" % radius
	if not _mesh_cache.has(key):
		var m := SphereMesh.new()
		m.radius = radius
		m.height = radius * 2.0
		m.radial_segments = 22
		m.rings = 12
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _box(size: Vector3) -> BoxMesh:
	var key := "b%s" % size
	if not _mesh_cache.has(key):
		var m := BoxMesh.new()
		m.size = size
		_mesh_cache[key] = m
	return _mesh_cache[key]
