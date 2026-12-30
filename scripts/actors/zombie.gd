extends CharacterBody3D
## One of the Bloomed: people taken over by the glowing fungus. The HOST runs
## all enemy AI (pathfinding, attacking, health); the other peers only see the
## replicated position/animation and play effects.
##
## Types (stats in Catalog.ENEMIES):
##   husk     - the common infected. Wanders until it notices you, then runs at you.
##   sporer   - swollen with fungus. Keeps its distance and lobs spore sacs that splash.
##   needler  - spiny. Keeps its distance and fires quick volleys of bone needles.
##   stalker  - lean and fast. Lunges at you, hits hard, then backs off to try again.
##   wisp     - a floating glowing mass. Flies (no pathfinding) and shoots slow orbs.
##   screamer - hides, dormant, until you get close. Then it shrieks and calls the horde.
##   behemoth - BOSS. Charges in straight lines, slams the ground, throws rubble.
##   matriarch- BOSS. Barrages of spores, summons her brood, rings of needles when hurt.
##
## AI states: IDLE (wander) -> CHASE (move toward the target) -> attack.

const RagdollFlop = preload("res://scripts/fx/ragdoll_flop.gd")
const Catalog = preload("res://data/catalog.gd")
const Humanoid = preload("res://scripts/actors/humanoid.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")
const CrowdLod = preload("res://scripts/level/crowd_lod.gd")
const Props = preload("res://scripts/level/props.gd")

const GRAVITY := 18.0
const LAYER_WORLD := 1
const LAYER_PLAYERS := 2
const LAYER_ZOMBIES := 4
const BURN_DPS := 18.0
const WISP_HEIGHT := 3.2

enum State { IDLE, CHASE, STAGGER, WINDUP, LUNGE, RETREAT, DORMANT, CHARGE, DEAD }

const SKIN_TONES := [Color(0.62, 0.6, 0.55), Color(0.46, 0.49, 0.43), Color(0.56, 0.5, 0.47), Color(0.36, 0.35, 0.33), Color(0.7, 0.68, 0.64), Color(0.42, 0.36, 0.34)] # corpse-pale and grey
const CLOTHES := [Color(0.55, 0.53, 0.48), Color(0.35, 0.12, 0.1), Color(0.15, 0.18, 0.26), Color(0.1, 0.1, 0.11), Color(0.3, 0.32, 0.22), Color(0.45, 0.4, 0.3), Color(0.12, 0.15, 0.3), Color(0.5, 0.55, 0.6)]
const PANTS := [Color(0.12, 0.14, 0.2), Color(0.1, 0.1, 0.1), Color(0.28, 0.25, 0.2), Color(0.2, 0.2, 0.22)]
const BLOOM := Color(0.25, 0.95, 0.75)

# ---- Replicated (host -> everyone)
var net_position := Vector3.ZERO
var net_yaw := 0.0
var anim_speed := 0.0
var anim_pose := 0
var attack_tick := 0
var hit_tick := 0
var burning := false
var hp_frac := 1.0

# ---- Set at spawn
var zombie_type := "husk"
var look_seed := 0
var level = null
var scale_f := 1.0
var is_boss := false
var flying := false

# ---- Host-only AI state
var state := State.IDLE
var hp := 50.0
var max_hp := 50.0
var stats: Dictionary
var target = null
var nav: NavigationAgent3D
var repath_t := 0.0
var retarget_t := 0.0
var sense_t := 0.0
var attack_cd := 0.0
var proj_cd := 2.0
var special_cd := 3.0
var summon_cd := 8.0
var ring_cd := 6.0
var stagger_t := 0.0
var wander_dir := Vector3.ZERO
var wander_t := 0.0
var knockback := Vector3.ZERO
var windup_t := 0.0
var windup_kind := ""
var lunge_t := 0.0
var lunge_dir := Vector3.ZERO
var lunge_hit := false
var retreat_t := 0.0
var strafe := 1.0
var strafe_t := 0.0
var burn_t := 0.0
var burn_tick := 0.0
var burn_by := 0
var speed_mul := 1.0
var phase2 := false

# ---- Cosmetic (every peer)
var body # Humanoid (or a plain Node3D for the wisp)
var growl_t := 0.0
var _was_running := false
var _gib_next := false # host: the hit being applied dismembers on a kill
var _seen_attack := 0
var _seen_hit := 0
var _died := false
var _fire_fx: Node3D
var _bob_t := 0.0
var _combo := 0 # berserker flurry counter
var _fast := false # spawned by a swarm: runs 40% faster
var floater := false # drifting weightless (zero-g chapters)
var _space_drift := false # outside the station (EVA): flies straight at you, no navmesh
## Wonder-weapon states (host decides, "status" replicates for the look):
## 1 = frozen in time, 2 = mind-controlled (fights its own kind), 3 = caught by a black hole.
var status := 0
var _status_t := 0.0
var _pull_point := Vector3.ZERO
var _status_fx: Node3D
var _float_base := 0.0
var _float_phase := 0.0
var _vis_pos := Vector3.ZERO # last drawn position (spots a phaser's blink)
var blind := false # Listener: no sight, only hearing
var _home := Vector3.ZERO # where a Listener wanders
var _listen_t := 0.0 # seconds left on the last thing it heard
var lod_far := false # far from the camera: drawn by the level's CrowdLOD MultiMesh instead
var _lod_t := 0.0
const MID_DISTANCE := 16.0
var _lod_mid := false # 16 m+: no shadow, half-rate animation
var _anim_acc := 0.0
var _anim_flip := false
var _shadow_parts: Array = []


func setup(data: Dictionary, lvl) -> void:
	zombie_type = data["type"]
	if not Catalog.ENEMIES.has(zombie_type):
		zombie_type = "husk"
	look_seed = data["seed"]
	name = "Z%d" % int(data["id"])
	position = data["pos"]
	rotation.y = data.get("yaw", randf() * TAU)
	net_position = position
	net_yaw = rotation.y
	level = lvl
	stats = Catalog.ENEMIES[zombie_type]
	scale_f = stats["scale"]
	is_boss = stats.get("boss", false)
	flying = zombie_type == "wisp"
	_fast = data.get("fast", false)
	blind = bool(stats.get("blind", false))
	_home = data.get("home", position)
	_space_drift = data.get("space_drift", false)
	if _space_drift:
		_float_base = position.y - 2.5
	_climb = data.get("climb", false)
	if data.has("climb_xf"): # its own wall (the office windows), not the Ascent's ice face
		_climb_xf = data["climb_xf"]
		_climb_h = float(data.get("climb_h", 4.0))
		_climb_halfw = float(data.get("climb_halfw", 0.9))
		_climb_win = int(data.get("climb_win", -1))
		_climb_own = true
	if data.get("dormant", false):
		state = State.DORMANT
	elif data.get("aggro", false):
		state = State.CHASE
	NetUtil.add_synchronizer(self, ["net_position", "net_yaw", "anim_speed", "anim_pose",
		"attack_tick", "hit_tick", "burning", "hp_frac", "status"], 0.05)


func _ready() -> void:
	add_to_group("zombies")
	if is_boss:
		add_to_group("bosses")
	collision_layer = LAYER_ZOMBIES
	collision_mask = LAYER_WORLD | LAYER_ZOMBIES | LAYER_PLAYERS
	if flying:
		collision_mask = LAYER_WORLD
	floor_snap_length = 0.3
	var cs := CollisionShape3D.new()
	if flying:
		var sphere := SphereShape3D.new()
		sphere.radius = 0.55
		cs.shape = sphere
	else:
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.33 * scale_f * (1.4 if is_boss else 1.0)
		capsule.height = maxf(1.85 * scale_f, capsule.radius * 2.0)
		cs.shape = capsule
		cs.position.y = capsule.height * 0.5
	add_child(cs)
	var pooled = level.take_pooled_body(zombie_type, _space_drift) if level and level.has_method("take_pooled_body") else null
	if flying:
		_build_wisp()
	elif pooled != null:
		# A body the level built ahead (its pool): just move it in. Its look
		# came from its own seed, so a pooled husk may look different on each
		# peer; behaviour and animation timing still follow look_seed.
		for c in pooled["kids"]:
			add_child(c)
		body = pooled["body"]
		body.scale = Vector3.ONE * scale_f
		floater = pooled["floater"]
		_float_phase = pooled["phase"]
	else:
		_build_body()
	growl_t = randf_range(1.0, 8.0)
	if level and level.thermal_on:
		level.apply_thermal(self)

	if multiplayer.is_server():
		var chapter_scale := 1.0 + 0.1 * Game.chapter_index
		hp = float(stats["hp"]) * chapter_scale * Game.difficulty_value("enemy_hp")
		if is_boss:
			hp *= 0.6 + 0.4 * Net.players.size()
		max_hp = hp
		speed_mul = randf_range(0.9, 1.12) if not is_boss else 1.0
		if _fast:
			speed_mul *= 1.4 # swarm runners
		proj_cd = randf_range(1.0, float(stats.get("proj_rate", 3.0)))
		strafe = -1.0 if randf() < 0.5 else 1.0
		if not flying:
			nav = NavigationAgent3D.new()
			nav.path_desired_distance = 0.8
			nav.target_desired_distance = 0.8
			nav.radius = 0.4
			nav.height = 1.8
			add_child(nav)


# ---------------------------------------------------------------- looks

func _build_body() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = look_seed
	var skin_color: Color = SKIN_TONES[rng.randi() % SKIN_TONES.size()]
	var shirt_color: Color = CLOTHES[rng.randi() % CLOTHES.size()]
	var pants_color: Color = PANTS[rng.randi() % PANTS.size()]
	var blood: float = [0.55, 0.75, 0.95][rng.randi() % 3]
	var v := rng.randi() % 2 # texture variation, kept small so materials are shared (and pre-built, see prewarm_materials)
	var cfg := {
		"zombie": true,
		"skin": Mat.organic(skin_color, 0.35, blood * 0.6, 0.55, 0.25, 100 + v),
		"shirt": Mat.organic(shirt_color, 0.5, blood, 0.95, 0.0, 200 + v),
		"pants": Mat.organic(pants_color, 0.45, blood * 0.5, 0.95, 0.0, 300 + v),
		"shoes": Mat.flat(Color(0.07, 0.06, 0.05), 0.8),
		"eyes": Mat.emissive(Color(0.75, 1.0, 0.92), 3.0),
		"long_sleeves": rng.randf() < 0.5,
	}
	if rng.randf() < 0.6:
		cfg["hair"] = Mat.organic(Color(0.1, 0.08, 0.07).lightened(float(rng.randi() % 3) * 0.12), 0.3, 0.0, 0.9, 0.0, 400 + v)
	var growths := 3 # number of glowing fungus clusters on the body
	match zombie_type:
		"sporer":
			cfg["belly"] = true
			cfg["bulk"] = 1.55
			cfg["skin"] = Mat.organic(Color(0.45, 0.52, 0.42), 0.4, 0.3, 0.35, 0.5, 501)
			cfg["long_sleeves"] = false
			growths = 10
		"needler":
			cfg["shirt"] = Mat.organic(Color(0.2, 0.2, 0.2), 0.4, 0.7, 0.95, 0.0, 502)
			cfg["bulk"] = 0.9
			growths = 4
		"stalker":
			cfg["shirt"] = Mat.organic(Color(0.12, 0.12, 0.14), 0.4, 0.6, 0.95, 0.0, 503)
			cfg["bulk"] = 0.82
			cfg["eyes"] = Mat.emissive(Color(1.0, 0.35, 0.2), 2.0)
			growths = 2
		"screamer":
			cfg["skin"] = Mat.organic(Color(0.78, 0.76, 0.72), 0.2, 0.3, 0.45, 0.4, 504)
			cfg["shirt"] = cfg["skin"]
			cfg["long_sleeves"] = false
			cfg["bulk"] = 0.75
			cfg.erase("hair")
			growths = 2
		"behemoth":
			cfg["bulk"] = 1.6
			cfg["skin"] = Mat.organic(Color(0.42, 0.4, 0.38), 0.4, 0.4, 0.5, 0.3, 505)
			cfg["shirt"] = Mat.organic(Color(0.15, 0.25, 0.4), 0.5, 0.6, 0.95, 0.0, 506) # what's left of a bus driver's uniform
			cfg["long_sleeves"] = false
			cfg.erase("hair")
			growths = 14
		"shrieker":
			cfg["skin"] = Mat.organic(Color(0.8, 0.78, 0.74), 0.25, 0.5, 0.4, 0.45, 508)
			cfg["shirt"] = cfg["skin"]
			cfg["pants"] = Mat.organic(Color(0.1, 0.09, 0.09), 0.4, 0.8, 0.95, 0.0, 509)
			cfg["eyes"] = Mat.emissive(Color(1.0, 0.25, 0.2), 4.0)
			cfg["long_sleeves"] = false
			cfg["bulk"] = 0.78
			cfg.erase("hair")
			growths = 8
		"phaser":
			cfg["skin"] = Mat.organic(Color(0.62, 0.58, 0.72), 0.25, 0.2, 0.4, 0.45, 510)
			cfg["shirt"] = Mat.organic(Color(0.08, 0.07, 0.1), 0.4, 0.5, 0.95, 0.0, 511)
			cfg["eyes"] = Mat.emissive(Color(0.75, 0.45, 1.0), 4.0)
			cfg["long_sleeves"] = false
			cfg["bulk"] = 0.72
			cfg.erase("hair")
			growths = 3
		"hexer":
			cfg["skin"] = Mat.organic(Color(0.5, 0.46, 0.52), 0.25, 0.3, 0.45, 0.4, 512)
			cfg["shirt"] = Mat.organic(Color(0.22, 0.04, 0.12), 0.4, 0.5, 0.95, 0.0, 513) # a ragged robe
			cfg["pants"] = cfg["shirt"]
			cfg["eyes"] = Mat.emissive(Color(1.0, 0.3, 0.75), 5.0)
			cfg["long_sleeves"] = true
			cfg["bulk"] = 0.8
			cfg.erase("hair")
			growths = 6
		"berserker":
			cfg["bulk"] = 1.3
			cfg["armor"] = Mat.surface("rusty_metal_02", 0.8, Color(0.22, 0.2, 0.2), 0.6, 0.7)
			cfg["visor"] = Mat.emissive(Color(1.0, 0.12, 0.05), 4.0)
			cfg["eyes"] = Mat.emissive(Color(1.0, 0.2, 0.1), 3.0)
			cfg["shirt"] = Mat.organic(Color(0.18, 0.08, 0.07), 0.5, 0.9, 0.95, 0.0, 512)
			growths = 5
		"runner": # sun-bleached skin, rag wraps, glowing amber goggle-eyes
			cfg["skin"] = Mat.organic(Color(0.74, 0.62, 0.5), 0.3, 0.4, 0.5, 0.3, 520)
			cfg["shirt"] = Mat.organic(Color(0.62, 0.52, 0.38), 0.6, 0.6, 0.95, 0.0, 521)
			cfg["pants"] = Mat.organic(Color(0.45, 0.37, 0.27), 0.6, 0.5, 0.95, 0.0, 522)
			cfg["eyes"] = Mat.emissive(Color(1.0, 0.6, 0.1), 4.0)
			cfg["long_sleeves"] = true
			cfg["bulk"] = 0.72
			cfg.erase("hair")
			growths = 2
		"ravager": # a hulk grown through with black volcanic glass
			cfg["bulk"] = 1.7
			cfg["skin"] = Mat.organic(Color(0.32, 0.26, 0.24), 0.45, 0.6, 0.45, 0.3, 523)
			cfg["shirt"] = cfg["skin"]
			cfg["pants"] = Mat.organic(Color(0.2, 0.17, 0.14), 0.5, 0.7, 0.95, 0.0, 524)
			cfg["eyes"] = Mat.emissive(Color(0.2, 1.0, 0.85), 4.0)
			cfg["long_sleeves"] = false
			cfg.erase("hair")
			growths = 6
		"leaper": # long-limbed, hunched, red-eyed
			cfg["skin"] = Mat.organic(Color(0.55, 0.38, 0.36), 0.3, 0.7, 0.45, 0.4, 525)
			cfg["shirt"] = cfg["skin"]
			cfg["pants"] = Mat.organic(Color(0.15, 0.1, 0.1), 0.5, 0.8, 0.95, 0.0, 526)
			cfg["eyes"] = Mat.emissive(Color(1.0, 0.1, 0.1), 5.0)
			cfg["long_sleeves"] = false
			cfg["bulk"] = 0.8
			cfg.erase("hair")
			growths = 3
		"skitter": # gaunt and grey, all ribs, white eyes
			cfg["skin"] = Mat.organic(Color(0.6, 0.6, 0.58), 0.3, 0.5, 0.5, 0.35, 530)
			cfg["shirt"] = cfg["skin"]
			cfg["pants"] = Mat.organic(Color(0.2, 0.18, 0.17), 0.6, 0.8, 0.95, 0.0, 531)
			cfg["eyes"] = Mat.emissive(Color(0.9, 0.95, 1.0), 3.0)
			cfg["long_sleeves"] = false
			cfg["bulk"] = 0.62
			cfg.erase("hair")
			growths = 1
		"shellback": # bone plate over the chest and skull
			cfg["bulk"] = 1.45
			cfg["skin"] = Mat.organic(Color(0.4, 0.34, 0.32), 0.4, 0.6, 0.5, 0.3, 532)
			cfg["shirt"] = cfg["skin"]
			cfg["armor"] = Mat.organic(Color(0.82, 0.78, 0.66), 0.15, 0.3, 0.35, 0.0, 533) # bone
			cfg["visor"] = Mat.organic(Color(0.75, 0.7, 0.6), 0.15, 0.4, 0.35, 0.0, 534)
			cfg["eyes"] = Mat.emissive(Color(1.0, 0.55, 0.1), 3.0)
			cfg["long_sleeves"] = false
			cfg.erase("hair")
			growths = 9
		"listener": # pale, eyeless, long-armed; the head is the Blender fan-skull
			cfg["skin"] = Mat.organic(Color(0.5, 0.5, 0.52), 0.25, 0.5, 0.45, 0.35, 540)
			cfg["shirt"] = cfg["skin"]
			cfg["pants"] = Mat.organic(Color(0.14, 0.12, 0.12), 0.6, 0.8, 0.95, 0.0, 541)
			cfg["eyes"] = Mat.flat(Color(0.4, 0.4, 0.42), 0.6) # skin grown over them
			cfg["long_sleeves"] = false
			cfg["bulk"] = 0.85
			cfg.erase("hair")
			growths = 2
		"matriarch":
			cfg["bulk"] = 1.3
			cfg["belly"] = true
			cfg["skin"] = Mat.organic(Color(0.35, 0.42, 0.38), 0.5, 0.2, 0.3, 0.6, 507)
			cfg["shirt"] = cfg["skin"]
			cfg["pants"] = cfg["skin"]
			cfg["long_sleeves"] = false
			cfg.erase("hair")
			growths = 22
	var astro: bool = level != null and String(level.chapter.get("zombie_kit", "")) == "astro" and not is_boss
	if astro:
		# Tharsis crew: what's left of their pressure suits, grimy and torn.
		var suit_col: Color = [Color(0.85, 0.84, 0.8), Color(0.9, 0.5, 0.2), Color(0.75, 0.76, 0.78)][rng.randi() % 3]
		cfg["shirt"] = Mat.organic(suit_col, 0.5, blood * 0.7, 0.9, 0.0, 700 + v)
		cfg["pants"] = cfg["shirt"]
		cfg["long_sleeves"] = true
		cfg.erase("hair")
	cfg["veins"] = Mat.emissive(BLOOM.darkened(0.2), 0.8)
	cfg["rng_seed"] = look_seed
	cfg["model"] = "res://assets/models/%s.glb" % zombie_type # drop a Blender export here to replace the placeholder
	var hb := Humanoid.new()
	hb.build(cfg)
	hb.arms_forward = rng.randf() < 0.55 and zombie_type == "husk"
	hb.hunch = rng.randf_range(0.1, 0.4) + (0.35 if zombie_type in ["stalker", "screamer", "shrieker", "leaper", "skitter"] else 0.0) + (0.5 if zombie_type == "shellback" else 0.0)
	hb.head_tilt = rng.randf_range(-0.5, 0.5)
	hb.limp = rng.randf() if rng.randf() < 0.25 and not is_boss else 0.0
	hb.scale = Vector3.ONE * scale_f
	add_child(hb)
	body = hb
	if astro:
		var k := Humanoid.kit("res://assets/models/astro_kit.glb")
		var map := {"Suit": cfg["shirt"]}
		hb._kit_part(hb.head, k, "AstroHelmet_0", map)
		hb._kit_part(hb.spine, k, "AstroPack_0", map)
		hb._kit_part(hb.spine, k, "AstroSuit_0", map)
		hb._kit_part(hb.r_elbow, k, "AstroCuff_0", map)
		hb._kit_part(hb.l_elbow, k, "AstroCuff_0", map, Vector3(-1, 1, 1))
		hb._kit_part(hb.r_knee, k, "AstroBoot_0", map)
		hb._kit_part(hb.l_knee, k, "AstroBoot_0", map, Vector3(-1, 1, 1))
	# Zero-g (Kestrel Station): some of the infected drift weightless,
	# tumbling slowly with their arms out. Decided from the look seed, so
	# every peer agrees without syncing anything.
	var share := float(level.chapter.get("floaters", 0.0)) if level else 0.0
	floater = _space_drift or (share > 0.0 and not is_boss and zombie_type in ["husk", "stalker", "phaser", "screamer"] and rng.randf() < share)
	if floater:
		_float_phase = rng.randf() * TAU
		hb.arms_forward = true
	if hb.external == null:
		_add_growths(rng, growths)
	if zombie_type == "needler":
		var bone := Mat.flat(Color(0.85, 0.82, 0.72), 0.5)
		for i in 9:
			var spike := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.025
			cone.height = rng.randf_range(0.18, 0.35)
			spike.mesh = cone
			spike.material_override = bone
			spike.position = Vector3(rng.randf_range(-0.18, 0.18), rng.randf_range(0.15, 0.55), 0.12)
			spike.rotation = Vector3(rng.randf_range(0.6, 1.3), 0, rng.randf_range(-0.6, 0.6))
			hb.spine.add_child(spike)
	if zombie_type == "runner": # rag wraps round the head and dust goggles
		var rag := Mat.flat(Color(0.6, 0.5, 0.36), 0.95)
		var wrap := MeshInstance3D.new()
		var wm := CylinderMesh.new()
		wm.top_radius = 0.105
		wm.bottom_radius = 0.115
		wm.height = 0.08
		wrap.mesh = wm
		wrap.material_override = rag
		wrap.position = Vector3(0, 0.03, 0)
		hb.head.add_child(wrap)
		for gx in [-0.04, 0.04]:
			var g := MeshInstance3D.new()
			var gm := CylinderMesh.new()
			gm.top_radius = 0.028
			gm.bottom_radius = 0.028
			gm.height = 0.03
			g.mesh = gm
			g.material_override = Mat.emissive(Color(1.0, 0.55, 0.1), 2.5)
			g.rotation.x = PI / 2.0
			g.position = Vector3(gx, 0.06, 0.1)
			hb.head.add_child(g)
	if zombie_type == "ravager": # black glass shards bursting out of its back and shoulders
		var glass := Mat.flat(Color(0.03, 0.04, 0.05), 0.05, 0.6)
		var glow := Mat.emissive(Color(0.2, 1.0, 0.85), 2.0)
		for i in 12:
			var sh := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.0
			cm.bottom_radius = rng.randf_range(0.04, 0.08)
			cm.height = rng.randf_range(0.3, 0.6)
			cm.radial_segments = 4
			sh.mesh = cm
			sh.material_override = glow if i % 4 == 0 else glass
			sh.position = Vector3(rng.randf_range(-0.22, 0.22), rng.randf_range(0.25, 0.6), -0.12)
			sh.rotation = Vector3(rng.randf_range(-1.3, -0.5), 0, rng.randf_range(-0.7, 0.7))
			hb.spine.add_child(sh)
		var plate := MeshInstance3D.new() # a glass-crusted ramming shoulder
		var pm := SphereMesh.new()
		pm.radius = 0.14
		pm.height = 0.2
		plate.mesh = pm
		plate.material_override = glass
		plate.position = Vector3(0.18, 0.5, 0.05)
		plate.scale = Vector3(1.3, 0.9, 1.4)
		hb.spine.add_child(plate)
	if zombie_type == "leaper": # bony spurs on the elbows and a ridge of spines
		var bone2 := Mat.flat(Color(0.85, 0.8, 0.7), 0.5)
		for j in [hb.l_elbow, hb.r_elbow]:
			var sp := MeshInstance3D.new()
			var cm2 := CylinderMesh.new()
			cm2.top_radius = 0.0
			cm2.bottom_radius = 0.03
			cm2.height = 0.22
			sp.mesh = cm2
			sp.material_override = bone2
			sp.position = Vector3(0, 0.02, -0.05)
			sp.rotation.x = -2.2
			j.add_child(sp)
		for k2 in 6:
			var sp2 := MeshInstance3D.new()
			var cm3 := CylinderMesh.new()
			cm3.top_radius = 0.0
			cm3.bottom_radius = 0.022
			cm3.height = 0.16
			sp2.mesh = cm3
			sp2.material_override = bone2
			sp2.position = Vector3(0, 0.1 + k2 * 0.08, -0.13)
			sp2.rotation.x = -0.9
			hb.spine.add_child(sp2)
	if zombie_type == "listener": # the fan-skull from tools/blender/listener.py
		var lh := Props.model_mesh("listener_head.glb", "Listener_Head")
		if lh:
			var hm := MeshInstance3D.new()
			hm.mesh = lh
			hm.scale = Vector3.ONE * 1.1
			hm.position = Vector3(0, -0.04, 0)
			hb.head.add_child(hm)
	if zombie_type == "hexer": # burning sigils hover over both hands
		for side in [-1.0, 1.0]:
			var orb := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.09
			sm.height = 0.18
			orb.mesh = sm
			orb.material_override = Mat.emissive(Color(1.0, 0.3, 0.75), 6.0)
			orb.position = Vector3(side * 0.42, 1.05, -0.25)
			orb.add_to_group("hex_orb")
			add_child(orb)
		var hl := OmniLight3D.new()
		hl.light_color = Color(1.0, 0.3, 0.75)
		hl.light_energy = 1.4
		hl.omni_range = 5.0
		hl.position = Vector3(0, 1.2, -0.2)
		add_child(hl)
	if zombie_type == "phaser": # a cold violet glow that gives it away in the dark
		var pl := OmniLight3D.new()
		pl.light_color = Color(0.65, 0.4, 1.0)
		pl.light_energy = 1.2
		pl.omni_range = 4.0
		pl.position = Vector3(0, 1.5, 0)
		add_child(pl)
	if is_boss:
		var light := OmniLight3D.new()
		light.light_color = Color(0.3, 1.0, 0.8)
		light.light_energy = 2.5
		light.omni_range = 9.0
		light.position = Vector3(0, 1.4 * scale_f, 0)
		add_child(light)


## Build every material an enemy can use up front (at level load), so no new
## procedural textures are generated in the middle of a horde. Each
## Mat.organic() call is cached by its arguments, so later calls are free.
static func prewarm_materials() -> void:
	for sc in SKIN_TONES:
		for blood in [0.55, 0.75, 0.95]:
			for v in 2:
				Mat.organic(sc, 0.35, blood * 0.6, 0.55, 0.25, 100 + v)
				for cc in CLOTHES:
					Mat.organic(cc, 0.5, blood, 0.95, 0.0, 200 + v)
				for pc in PANTS:
					Mat.organic(pc, 0.45, blood * 0.5, 0.95, 0.0, 300 + v)
	for v in 2:
		for k in 3:
			Mat.organic(Color(0.1, 0.08, 0.07).lightened(float(k) * 0.12), 0.3, 0.0, 0.9, 0.0, 400 + v)


## Glowing fungus clusters stuck to the body (the Bloom).
func _add_growths(rng: RandomNumberGenerator, count: int) -> void:
	var glow := Mat.emissive(BLOOM, 0.9)
	var flesh := Mat.organic(Color(0.3, 0.33, 0.28), 0.5, 0.3, 0.4, 0.5, 600)
	var parts: Array = [body.spine, body.spine, body.head, body.l_shoulder, body.r_shoulder, body.hips]
	for i in count:
		var parent: Node3D = parts[rng.randi() % parts.size()]
		var mi := MeshInstance3D.new()
		var r := rng.randf_range(0.03, 0.09) * (1.6 if is_boss else 1.0)
		mi.mesh = Humanoid._sphere(snappedf(r, 0.01)) # shared, cached sphere meshes
		mi.visibility_range_end = 26.0 # tiny detail: skip drawing it far away
		mi.material_override = glow if rng.randf() < 0.55 else flesh
		mi.position = Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.0, 0.5), rng.randf_range(-0.14, 0.14))
		if parent == body.l_shoulder or parent == body.r_shoulder:
			mi.position = Vector3(rng.randf_range(-0.05, 0.05), rng.randf_range(-0.25, -0.02), rng.randf_range(-0.05, 0.05))
		elif parent == body.hips:
			mi.position = Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(-0.05, 0.1), rng.randf_range(-0.12, 0.12))
		if parent == body.head:
			mi.position = Vector3(rng.randf_range(-0.09, 0.09), rng.randf_range(0.08, 0.2), rng.randf_range(-0.02, 0.1))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)


## The Wisp: a pulsing knot of fungus with trailing tendrils and a light inside.
func _build_wisp() -> void:
	body = Node3D.new()
	add_child(body)
	var core := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.32
	s.height = 0.64
	core.mesh = s
	core.material_override = Mat.emissive(BLOOM, 3.0)
	body.add_child(core)
	var shell_mat := Mat.organic(Color(0.25, 0.3, 0.27), 0.5, 0.3, 0.35, 0.6, 610)
	var rng := RandomNumberGenerator.new()
	rng.seed = look_seed
	for i in 7:
		var lobe := MeshInstance3D.new()
		var ls := SphereMesh.new()
		var r := rng.randf_range(0.14, 0.24)
		ls.radius = r
		ls.height = r * 2.0
		lobe.mesh = ls
		lobe.material_override = shell_mat
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1)).normalized()
		lobe.position = d * 0.3
		body.add_child(lobe)
	for i in 5:
		var t := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.04
		c.bottom_radius = 0.0
		c.height = rng.randf_range(0.7, 1.3)
		t.mesh = c
		t.material_override = shell_mat
		t.position = Vector3(rng.randf_range(-0.2, 0.2), -0.25 - c.height * 0.5, rng.randf_range(-0.2, 0.2))
		t.rotation = Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
		body.add_child(t)
	var light := OmniLight3D.new()
	light.light_color = Color(0.3, 1.0, 0.8)
	light.light_energy = 1.6
	light.omni_range = 6.0
	body.add_child(light)


## Holdouts: show this one through walls for `t` seconds (a red glow drawn
## over everything) so the last few of a wave can always be found.
static var _reveal_mat: StandardMaterial3D
var _reveal_until := 0


func reveal(t: float) -> void:
	if body == null or not is_instance_valid(body):
		return
	if _reveal_mat == null:
		_reveal_mat = StandardMaterial3D.new()
		_reveal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_reveal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_reveal_mat.no_depth_test = true
		_reveal_mat.albedo_color = Color(1.0, 0.15, 0.1, 0.28)
		_reveal_mat.render_priority = 10
	var was_on := _reveal_until > Time.get_ticks_msec()
	_reveal_until = Time.get_ticks_msec() + int(t * 1000.0)
	if was_on:
		return
	_set_overlay(body, _reveal_mat)
	get_tree().create_timer(t + 0.1).timeout.connect(func():
		if is_instance_valid(self) and Time.get_ticks_msec() >= _reveal_until and body and is_instance_valid(body):
			_set_overlay(body, null))


func _set_overlay(n: Node, m: Material) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).material_overlay = m
	for c in n.get_children():
		_set_overlay(c, m)


func is_dead() -> bool:
	return state == State.DEAD or _died


func head_height() -> float:
	if flying:
		return 0.1
	return 1.48 * scale_f


func size_scale() -> float:
	return 0.6 if flying else scale_f


# ---------------------------------------------------------------- per-frame

func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_tick(delta)
	elif not _died:
		if global_position.distance_to(net_position) > 4.0:
			global_position = net_position
		else:
			global_position = global_position.lerp(net_position, minf(delta * 12.0, 1.0))
		rotation.y = lerp_angle(rotation.y, net_yaw, minf(delta * 12.0, 1.0))
	_visual_tick(delta)


func _visual_tick(delta: float) -> void:
	if not _died:
		_status_visual()
		if status == 1: # time-frozen: the body stops dead mid-motion
			return
	if burning and _fire_fx == null and not _died:
		_fire_fx = Fx.fire(self, global_position + Vector3.UP * 0.9 * size_scale(), 0.5 * size_scale(), false)
	elif (not burning or _died) and _fire_fx != null:
		_fire_fx.queue_free()
		_fire_fx = null
	if _died:
		if lod_far:
			lod_far = false
			body.visible = true
		return
	_lod_t -= delta
	if _lod_t <= 0.0:
		_lod_t = 0.25 + randf() * 0.1
		var cam := get_viewport().get_camera_3d()
		# Through a scope distant ones look close: zoom shrinks the distance.
		var zoom := clampf(cam.fov / 70.0, 0.12, 1.0) if cam else 1.0
		var far := cam != null and not is_boss and not flying and global_position.distance_to(cam.global_position) * zoom > CrowdLod.FAR_DISTANCE
		if far != lod_far:
			lod_far = far
			body.visible = not far
		# Middle distance: still drawn in full, but no shadow (each of the ~100
		# parts is a draw call per shadow cascade, and at 16 m+ the shadow of
		# a figure is a smudge) and animated every other frame.
		var mid := cam != null and not is_boss and global_position.distance_to(cam.global_position) * zoom > MID_DISTANCE
		if mid != _lod_mid:
			_lod_mid = mid
			if _shadow_parts.is_empty(): # the parts that cast one to begin with (not the eyes and glows)
				for g in body.find_children("*", "GeometryInstance3D", true, false):
					if (g as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
						_shadow_parts.append(g)
			for g in _shadow_parts:
				if is_instance_valid(g):
					(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mid else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if zombie_type == "phaser":
		if _vis_pos != Vector3.ZERO and _vis_pos.distance_to(global_position) > 3.0:
			_blink_fx(_vis_pos)
			_blink_fx(global_position)
		_vis_pos = global_position
		if not lod_far:
			body.visible = randf() > 0.06 # it never quite holds together: glitchy flicker
	if lod_far:
		return # the CrowdLOD MultiMesh draws us; skip the per-bone animation too
	if flying:
		_bob_t += delta
		body.position.y = sin(_bob_t * 2.0) * 0.15
		body.rotation.y += delta * 1.5
		var pulse := 1.0 + 0.08 * sin(_bob_t * 6.0)
		body.scale = Vector3.ONE * pulse * (1.3 if hit_tick != _seen_hit else 1.0)
		_seen_hit = hit_tick
	else:
		if attack_tick != _seen_attack:
			_seen_attack = attack_tick
			body.attack = 1.0
			# Vary the strike: claw swipe, overhead slam, lunging bite, backhand.
			# Picked from the replicated attack counter, so every peer agrees.
			body.attack_style = 4 if zombie_type == "berserker" else (attack_tick + look_seed) % 4
			if (attack_tick + look_seed) % 2 == 0 and not is_boss:
				_local_sound("zombie_attack", -2.0)
		if hit_tick != _seen_hit:
			_seen_hit = hit_tick
			body.flinch = 0.6
		_anim_acc += delta
		_anim_flip = not _anim_flip
		if not _lod_mid or _anim_flip: # (middle distance: every other frame, with both frames' time)
			var adt := _anim_acc
			_anim_acc = 0.0
			if anim_pose == CLIMB_POSE: # clawing up a wall
				body.pose = Humanoid.Pose.NORMAL
				body.animate(adt, 0.0)
				body.pose_climb(global_position.y * 1.2)
			else:
				body.pose = anim_pose
				body.animate(adt, anim_speed if not floater else 0.0)
		if floater and state != State.DEAD:
			var ft := Time.get_ticks_msec() * 0.001 + _float_phase
			body.rotation = Vector3(sin(ft * 0.6) * 0.35, 0.0, cos(ft * 0.45) * 0.3)
	# Groans (cosmetic, local only). The moment one starts running at you it
	# often lets out a shriek first.
	var running := anim_speed > 3.0
	if running and not _was_running and not is_boss and not flying and randf() < 0.12:
		_local_sound("zombie_shriek", -3.0)
		growl_t = maxf(growl_t, 2.5)
	_was_running = running
	growl_t -= delta
	if growl_t <= 0.0:
		var chasing := anim_speed > 3.0
		growl_t = randf_range(1.5, 4.0) if chasing else randf_range(4.0, 10.0)
		if anim_pose == Humanoid.Pose.CROUCH and zombie_type == "screamer":
			growl_t = randf_range(5.0, 9.0)
			_local_sound("whisper", -10.0)
			return
		var snd := "growl"
		if is_boss or zombie_type == "sporer":
			snd = "growl_big"
		elif flying:
			snd = "whisper"
		_local_sound(snd, 0.0 if chasing else -6.0)


## A burst of violet static where a phaser leaves or arrives.
func _blink_fx(at: Vector3) -> void:
	var fx := Fx.burst(level.fx_root, at + Vector3.UP * 1.0, Color(0.7, 0.4, 1.0), 40)
	if fx == null:
		return
	Sfx.play_3d("blink", at + Vector3.UP, 2.0, 0.1, 40.0)


func _local_sound(snd: String, vol: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(global_position) < 40.0:
		Sfx.play_3d(snd, global_position + Vector3.UP * 1.5, vol, 0.15, 45.0)


func _server_tick(delta: float) -> void:
	if state == State.DEAD:
		return
	if level.cinematic:
		velocity = Vector3.ZERO
		anim_speed = 0.0
		_sync_out()
		return
	if _climb and status == 0:
		_climb_tick(delta)
		return
	if status != 0:
		if _tick_status(delta):
			return
	if floater:
		# Hold a drifting height: high up the module while it closes in,
		# down at your level once it's on you.
		var t := Time.get_ticks_msec() * 0.001
		var near := target != null and is_instance_valid(target) and global_position.distance_to(target.global_position) < 4.0
		var want := _float_base + (0.5 if near else 1.6 + 1.3 * sin(t * 0.5 + _float_phase))
		velocity.y = clampf((want - global_position.y) * 1.6, -2.5, 2.5)
	elif not flying and not is_on_floor():
		velocity.y -= GRAVITY * delta * level.gravity_scale
	attack_cd -= delta
	proj_cd -= delta
	special_cd -= delta
	knockback = knockback.move_toward(Vector3.ZERO, 14.0 * delta)
	_tick_burn(delta)

	retarget_t -= delta
	if target != null and is_instance_valid(target) and target.get("cloaked"):
		retarget_t = 0.0 # lost a cloaked Wraith: look for someone else
	if retarget_t <= 0.0:
		retarget_t = 0.8
		if state != State.LUNGE and state != State.CHARGE and not blind:
			target = level.nearest_target(global_position) # nobody standing in a safe zone

	var speed := 0.0
	match state:
		State.DORMANT:
			_tick_dormant()
		State.IDLE:
			speed = _tick_listen(delta) if blind else _tick_idle(delta)
		State.CHASE:
			if blind:
				_listen_chase(delta)
			speed = _tick_chase(delta) if state == State.CHASE else 0.0
		State.STAGGER:
			stagger_t -= delta
			velocity.x = knockback.x
			velocity.z = knockback.z
			if stagger_t <= 0.0 and (is_on_floor() or flying or floater):
				state = State.CHASE
		State.WINDUP:
			velocity.x = 0.0
			velocity.z = 0.0
			if _valid_target():
				_face(target.global_position, delta, 12.0 if windup_kind != "charge" else 4.0)
			windup_t -= delta
			if windup_t <= 0.0:
				_release_windup()
		State.LUNGE:
			speed = _tick_lunge(delta)
		State.CHARGE:
			speed = _tick_charge(delta)
		State.RETREAT:
			speed = _tick_retreat(delta)

	if flying:
		_hover(delta)
	_tick_wall_climb(delta)
	move_and_slide()
	anim_speed = speed if speed > 0.0 else Vector2(velocity.x, velocity.z).length()
	_sync_out()

	# Despawn enemies left far behind (saves performance). Never bosses.
	if not is_boss and state != State.DORMANT and level.distance_to_nearest_player(global_position) > 110.0:
		queue_free()


## Scaling walls: when the one it's chasing is up on a roof or a ledge and
## it's pressed against a wall, it claws its way straight up the face and
## hauls itself over the top. (Bosses, fliers and floaters don't.)
const CLIMB_POSE := 50 # anim_pose value for "on the wall"
var _wclimb := false
var _wnormal := Vector3.ZERO
var _wclimb_t := 0.0
var _wall_push_t := 0.0

func _tick_wall_climb(delta: float) -> void:
	if is_boss or flying or floater or blind or state == State.DEAD:
		_wclimb = false
		return
	var chasing := state == State.CHASE and _valid_target()
	if _wclimb:
		_wclimb_t += delta
		var up := clampf(float(stats["run"]) * speed_mul * 0.4, 1.6, 3.6)
		velocity = Vector3(-_wnormal.x * 1.2, up, -_wnormal.z * 1.2)
		if _wclimb_t > 0.35 and not is_on_wall():
			# Over the lip: haul up and forward onto the top.
			velocity = -_wnormal * 3.2 + Vector3.UP * 3.0
			_wclimb = false
		elif _wclimb_t > 12.0 or not chasing or target.global_position.y < global_position.y - 0.5:
			_wclimb = false
		elif is_on_ceiling():
			_wclimb = false # an overhang: give up and drop
		return
	if not chasing:
		_wall_push_t = 0.0
		return
	var dy: float = target.global_position.y - global_position.y
	var flat := Vector2(target.global_position.x - global_position.x, target.global_position.z - global_position.z).length()
	# Never up the gunship (or after anyone riding it), or anything marked no_climb.
	var hl = level.get("heli") if level else null
	if hl and is_instance_valid(hl) and (target.get("piloting") or hl.is_aboard(target)):
		_wall_push_t = 0.0
		return
	if is_on_wall():
		var wc := get_last_slide_collision()
		if wc and wc.get_collider() is Node and (wc.get_collider() as Node).is_in_group("no_climb"):
			_wall_push_t = 0.0
			return
	if dy > 2.0 and flat < 16.0 and is_on_wall() and absf(get_wall_normal().y) < 0.3:
		_wall_push_t += delta
		if _wall_push_t > 0.35: # it's not getting round: go up
			_wclimb = true
			_wclimb_t = 0.0
			_wnormal = Vector3(get_wall_normal().x, 0.0, get_wall_normal().z).normalized()
			rotation.y = atan2(_wnormal.x, _wnormal.z) # face the wall
	else:
		_wall_push_t = maxf(0.0, _wall_push_t - delta)


func _sync_out() -> void:
	net_position = global_position
	net_yaw = rotation.y
	hp_frac = clampf(hp / max_hp, 0.0, 1.0)
	if _wclimb:
		anim_pose = CLIMB_POSE
		return
	match state:
		State.WINDUP, State.LUNGE, State.DORMANT:
			anim_pose = Humanoid.Pose.CROUCH
		_:
			anim_pose = Humanoid.Pose.NORMAL


func _valid_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead and not level.is_safe(target.global_position) and not target.get("ice_climbing")


func _tick_idle(delta: float) -> float:
	wander_t -= delta
	if wander_t <= 0.0:
		wander_t = randf_range(2.0, 6.0)
		wander_dir = Vector3.ZERO if randf() < 0.5 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
	if wander_dir != Vector3.ZERO and level.is_safe(global_position + wander_dir * 1.5):
		wander_dir = -wander_dir # turn back at the edge of a safe zone
	var spd: float = float(stats["walk"]) * speed_mul if wander_dir != Vector3.ZERO else 0.0
	velocity.x = wander_dir.x * spd + knockback.x
	velocity.z = wander_dir.z * spd + knockback.z
	if wander_dir != Vector3.ZERO:
		_face(global_position + wander_dir, delta, 3.0)
	sense_t -= delta
	if sense_t <= 0.0:
		sense_t = 0.4
		if _valid_target():
			var d := global_position.distance_to(target.global_position)
			var sight := 22.0 if not target.crouched else 13.0 # crouching keeps you hidden longer
			var close := 7.0 if not target.crouched else 4.0
			if d < close or (d < sight and level.has_line_of_sight(global_position + Vector3.UP * 1.6, target.global_position + Vector3.UP * 1.4)):
				aggro()
	return spd


## Listener, idle: shuffles around its patch of cave, head cocked, and
## listens. Anyone running (or sliding) within 16 m, walking within 2.5 m,
## or touching distance whatever they do, gets charged.
func _tick_listen(delta: float) -> float:
	wander_t -= delta
	if wander_t <= 0.0:
		wander_t = randf_range(2.5, 6.0)
		var to_home := _home - global_position
		to_home.y = 0.0
		if to_home.length() > 7.0:
			wander_dir = to_home.normalized()
		else:
			wander_dir = Vector3.ZERO if randf() < 0.4 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
	var spd: float = float(stats["walk"]) if wander_dir != Vector3.ZERO else 0.0
	velocity.x = wander_dir.x * spd + knockback.x
	velocity.z = wander_dir.z * spd + knockback.z
	if wander_dir != Vector3.ZERO:
		_face(global_position + wander_dir, delta, 2.0)
	sense_t -= delta
	if sense_t <= 0.0:
		sense_t = 0.25
		var heard = _hear_player()
		if heard:
			target = heard
			_listen_t = 5.0
			state = State.CHASE
			growl_t = 0.0
			level.play_sound_at.rpc("scream", global_position, 2.0)
	return spd


## Listener, hunting: keeps going for whoever it heard while they keep making
## noise; 5 s of quiet (and not right on top of them) and it loses them.
func _listen_chase(delta: float) -> void:
	_listen_t -= delta
	if _valid_target():
		var d := global_position.distance_to(target.global_position)
		if d < noise_radius(target) or d < 2.2:
			_listen_t = 5.0
	if _listen_t <= 0.0 or not _valid_target():
		state = State.IDLE
		target = null
		wander_t = 0.0


func _hear_player():
	var best = null
	var bd := INF
	for p in level.get_players():
		if p.dead:
			continue
		var d: float = global_position.distance_to(p.global_position)
		if (d < 2.0 or d < noise_radius(p)) and d < bd:
			bd = d
			best = p
	return best


## How far away a player can be heard: crouch-walking is nearly silent,
## walking carries a couple of metres, sprinting or sliding a long way.
static func noise_radius(p) -> float:
	if p.dead:
		return 0.0
	var ms: float = p.move_speed
	if p.sliding:
		return 12.0
	if ms > 6.2:
		return 16.0
	if p.crouched:
		return 1.2 if ms > 0.3 else 0.0
	if ms > 0.5:
		return 2.5
	return 0.0


## Screamer lying in wait.
func _tick_dormant() -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	sense_t -= get_physics_process_delta_time()
	if sense_t > 0.0:
		return
	sense_t = 0.2
	if _valid_target() and global_position.distance_to(target.global_position) < 6.5:
		_wake_screamer()


func _wake_screamer() -> void:
	state = State.CHASE
	attack_cd = 0.6
	level.server_jump_scare(global_position, self)
	# Its shriek wakes every husk in earshot.
	for z in get_tree().get_nodes_in_group("zombies"):
		if z != self and not z.is_dead() and z.global_position.distance_to(global_position) < 45.0:
			z.aggro()


func _tick_chase(delta: float) -> float:
	if not _valid_target():
		state = State.IDLE
		return 0.0
	var tpos: Vector3 = target.global_position
	var to := tpos - global_position
	to.y = 0.0
	var dist := to.length()
	var attack_range := 0.95 + 0.35 * scale_f * (1.4 if is_boss else 1.0)
	var see := false

	# Special moves.
	match zombie_type:
		"stalker":
			if special_cd <= 0.0 and dist > 3.5 and dist < 11.0 and not target.downed:
				if level.has_line_of_sight(global_position + Vector3.UP, tpos + Vector3.UP):
					_start_windup("lunge", 0.45)
					_play_sound.rpc("leaper_shriek", 3.0)
					return 0.0
		"behemoth":
			if special_cd <= 0.0 and dist > 7.0 and dist < 30.0:
				if level.has_line_of_sight(global_position + Vector3.UP * 1.5, tpos + Vector3.UP):
					_start_windup("charge", 1.0)
					_play_sound.rpc("boss_roar", 8.0)
					return 0.0
			if dist < 4.5 and attack_cd <= 0.0 and randf() < 0.5:
				_start_windup("slam", 0.7)
				return 0.0
		"phaser":
			# Blink: vanish, reappear 2 m behind the target, strike a beat later.
			if special_cd <= 0.0 and dist > 4.0 and dist < 30.0 and not target.downed:
				special_cd = randf_range(4.5, 7.5)
				if _blink_behind(target):
					return 0.0
		"hexer":
			# Cast a sigil under the target when it can see them, then back off.
			if special_cd <= 0.0 and dist < 32.0 and not target.downed and level.has_line_of_sight(global_position + Vector3.UP * 1.5, tpos + Vector3.UP):
				special_cd = float(stats["cast_rate"]) * randf_range(0.8, 1.2)
				_casts += 1
				var lead: Vector3 = (target as CharacterBody3D).velocity * 0.5 # aim a little ahead of a runner
				lead.y = 0.0
				level.server_hex_cast(tpos + lead, float(stats["cast_radius"]), float(stats["cast_delay"]), float(stats["cast_damage"]))
				if _casts % 3 == 0: # every third cast: a ring of sigils round them
					for k in 4:
						var a := k * TAU / 4.0 + randf() * 0.5
						level.server_hex_cast(tpos + Vector3(cos(a), 0, sin(a)) * 4.0, float(stats["cast_radius"]) * 0.8, float(stats["cast_delay"]) + 0.4, float(stats["cast_damage"]) * 0.7)
				_play_sound.rpc("whisper", 6.0)
				_face(tpos, delta, 20.0)
				return 0.0
			if dist < float(stats["keep_away"]) * 1.4:
				return _keep_distance(delta, to, dist, float(stats["keep_away"]))
		"matriarch":
			_matriarch_specials()
		"shrieker":
			if _shrieker_specials(dist, tpos):
				return 0.0

	# Ranged enemies: shoot when they have a clear line, and keep their distance.
	if stats.has("proj"):
		see = dist < 45.0 and level.has_line_of_sight(_muzzle(), tpos + Vector3.UP * 1.2)
		if see and proj_cd <= 0.0 and (not is_boss or dist > 8.0):
			proj_cd = float(stats["proj_rate"]) * randf_range(0.85, 1.2) * (0.7 if phase2 else 1.0)
			_shoot()
		if stats.has("keep_away") and see:
			return _keep_distance(delta, to, dist, float(stats["keep_away"]))

	if flying:
		return _fly_toward(delta, tpos + Vector3.UP * WISP_HEIGHT, float(stats["run"]))
	# Chasers sprint straight at you, but only on the same level: if you're a
	# floor up (the office, a roof) they follow the navmesh up the stairs.
	if stats.get("chaser", false) and dist >= attack_range and absf(tpos.y - global_position.y) < 1.5:
		return _chase_direct(delta, to, dist, tpos)
	if _space_drift and dist >= attack_range: # drifting in across the hull, straight at you
		var d := Vector3(to.x, 0.0, to.z).normalized()
		velocity.x = d.x * float(stats["run"]) * 0.55
		velocity.z = d.z * float(stats["run"]) * 0.55
		_face(tpos, delta, 4.0)
		return 0.0

	# In reach: close sideways AND roughly level (not a floor above or below,
	# e.g. you on the roof with them in the stairwell underneath).
	if dist < attack_range and absf(tpos.y - global_position.y) < 1.6 * scale_f:
		velocity.x = knockback.x
		velocity.z = knockback.z
		_face(tpos, delta, 10.0)
		if attack_cd <= 0.0:
			_attack()
		return 0.0
	# A barricade between us and the target: smash it.
	var bar = _blocking_barricade(tpos)
	if bar != null:
		velocity.x = knockback.x
		velocity.z = knockback.z
		_face(bar.global_position, delta, 8.0)
		if attack_cd <= 0.0:
			attack_cd = stats["attack_rate"]
			attack_tick += 1
			level.server_damage_barricade(bar, clampf(float(stats["damage"]) * 0.6, 4.0, 12.0) * (4.0 if is_boss else 1.0)) # chip damage: a barricade should hold a pack for 15-20 s
		return 0.0
	return _path_to(delta, tpos, float(stats["run"]) * speed_mul * (1.35 if phase2 else 1.0))


## Glass Flats chasers run straight at you across the open desert (no
## navmesh: it's flat and they're fast). Leapers jump the last few metres up
## onto the war rig's bed.
func _chase_direct(delta: float, to: Vector3, dist: float, tpos: Vector3) -> float:
	var d := Vector3(to.x, 0.0, to.z).normalized()
	var spd := float(stats["run"]) * speed_mul
	if zombie_type == "leaper" and dist < 9.0 and dist > 2.0 and special_cd <= 0.0 and is_on_floor():
		special_cd = randf_range(3.0, 5.0)
		var flat := Vector3(to.x, 0.0, to.z)
		velocity = flat / 0.55 + Vector3.UP * (maxf(0.0, to.y) / 0.55 + 0.5 * GRAVITY * level.gravity_scale * 0.55)
		_play_sound.rpc("zombie_shriek", 0.0)
		return spd
	if not is_on_floor() and zombie_type == "leaper":
		return spd # mid-leap: keep the arc
	velocity.x = d.x * spd + knockback.x
	velocity.z = d.z * spd + knockback.z
	_face(tpos, delta, 8.0)
	return spd


# ---------------------------------------------------------------- wonder weapons

## Host: freeze (1), mind-control (2) or black-hole pull (3) for t seconds.
## Host: hit by a mind-controlled infected. Takes the damage and turns on it
## (unless it's a boss, frozen, being pulled into a black hole, or charmed itself).
func charm_hit(from, amount: float) -> void:
	server_damage(amount, 0)
	if state == State.DEAD or is_boss or status in [1, 2, 3]:
		return
	status = 4
	_status_t = 25.0
	target = from
	# Its neighbours join the brawl too.
	for z in get_tree().get_nodes_in_group("zombies"):
		if z != self and z != from and not z.is_dead() and not z.is_boss and z.status == 0 and z.global_position.distance_to(global_position) < 6.0:
			z.status = 4
			z._status_t = 25.0
			z.target = from


func server_status(kind: int, t: float, point: Vector3 = Vector3.ZERO) -> void:
	if state == State.DEAD or (is_boss and kind == 2):
		return
	if is_boss:
		t *= 0.4
	status = kind
	_status_t = t
	_pull_point = point


## Returns true when the status took over this tick (the normal AI is skipped).
func _tick_status(delta: float) -> bool:
	_status_t -= delta
	if _status_t <= 0.0:
		if status in [2, 4]: # back to hunting players: drop the zombie it was fighting
			target = null
			state = State.CHASE
		status = 0
		return false
	match status:
		1: # frozen in time: not a twitch
			velocity = Vector3.ZERO
			anim_speed = 0.0
			_sync_out()
			return true
		3: # dragged into the black hole, lifted off the ground, crushed in the core
			var to := _pull_point - global_position
			velocity = to.normalized() * clampf(22.0 - to.length(), 6.0, 20.0)
			move_and_slide()
			if to.length() < 2.0:
				server_damage(99999.0, 0)
			elif to.length() < 5.0: # torn apart as it nears the core
				server_damage(120.0 * delta, 0)
			anim_speed = 0.0
			_sync_out()
			return true
		4: # attacked by a mind-controlled one: fights it back, ignores you
			if target == null or not is_instance_valid(target) or target.is_dead() or target.status != 2:
				status = 0
				target = null
				state = State.CHASE
				return false
			if not is_on_floor() and not flying:
				velocity.y -= GRAVITY * delta * level.gravity_scale
			attack_cd -= delta
			var spd4 := 0.0
			var to4: Vector3 = target.global_position - global_position
			to4.y = 0.0
			if to4.length() < 0.95 + 0.35 * scale_f + 0.4:
				velocity.x = 0.0
				velocity.z = 0.0
				_face(target.global_position, delta, 10.0)
				if attack_cd <= 0.0:
					attack_cd = float(stats["attack_rate"])
					attack_tick += 1
					target.server_damage(maxf(12.0, float(stats["damage"]) * 2.0), 0)
			else:
				spd4 = float(stats["run"])
				velocity.x = to4.normalized().x * spd4
				velocity.z = to4.normalized().z * spd4
				_face(target.global_position, delta, 8.0)
			move_and_slide()
			anim_speed = spd4
			_sync_out()
			return true
		2: # mind-controlled: hunts the nearest of its own kind
			retarget_t -= delta
			if retarget_t <= 0.0 or target == null or not is_instance_valid(target) or (target.has_method("is_dead") and target.is_dead()) or not target.has_method("is_dead"):
				retarget_t = 0.6
				target = null
				var best := 40.0
				for z in get_tree().get_nodes_in_group("zombies"):
					if z == self or z.is_dead() or z.status == 2:
						continue
					var dd := global_position.distance_to(z.global_position)
					if dd < best:
						best = dd
						target = z
			if not is_on_floor() and not flying:
				velocity.y -= GRAVITY * delta * level.gravity_scale
			attack_cd -= delta
			var spd := 0.0
			if target != null:
				var to2: Vector3 = target.global_position - global_position
				to2.y = 0.0
				if to2.length() < 0.95 + 0.35 * scale_f + 0.4:
					velocity.x = 0.0
					velocity.z = 0.0
					_face(target.global_position, delta, 10.0)
					if attack_cd <= 0.0:
						attack_cd = float(stats["attack_rate"])
						attack_tick += 1
						target.charm_hit(self, maxf(18.0, float(stats["damage"]) * 4.0))
				else:
					spd = float(stats["run"])
					var dn := to2.normalized()
					velocity.x = dn.x * spd
					velocity.z = dn.z * spd
					_face(target.global_position, delta, 8.0)
			move_and_slide()
			anim_speed = spd
			_sync_out()
			return true
	return false


func _status_visual() -> void:
	if body == null:
		return
	var want := status
	if want == 4:
		want = 0 # brawling back: no effect, it just fights
	if want == 0:
		if _status_fx:
			_status_fx.queue_free()
			_status_fx = null
		return
	if _status_fx and int(_status_fx.get_meta("kind", 0)) == want:
		return
	if _status_fx:
		_status_fx.queue_free()
	var l := OmniLight3D.new()
	l.set_meta("kind", want)
	l.omni_range = 3.0
	l.light_energy = 2.0
	l.light_color = [Color.WHITE, Color(0.4, 0.8, 1.0), Color(0.3, 1.0, 0.3), Color(0.7, 0.3, 1.0)][want]
	l.position = Vector3(0, 1.2, 0)
	add_child(l)
	_status_fx = l
	if want == 1: # rime of frost
		Fx.burst(level.fx_root, global_position + Vector3.UP, Color(0.6, 0.9, 1.0), 24)


var _stuck_t := 0.0
var _stuck_pos := Vector3.ZERO


func _path_to(delta: float, tpos: Vector3, spd: float) -> float:
	repath_t -= delta
	if repath_t <= 0.0:
		repath_t = randf_range(0.2, 0.4)
		nav.target_position = tpos
	var next := nav.get_next_path_position()
	var dir := next - global_position
	dir.y = 0.0
	if dir.length() < 0.1 or nav.is_navigation_finished():
		dir = tpos - global_position
		dir.y = 0.0
	# Stuck (no progress for 4 s), or under a target a floor up with no route
	# left: come back in somewhere fair near them (in the office, up the
	# stair core onto their floor) instead of milling about out of sight.
	_stuck_t += delta
	if global_position.distance_to(_stuck_pos) > 1.5:
		_stuck_pos = global_position
		_stuck_t = 0.0
	var under := tpos.y - global_position.y > 2.0 and nav.is_navigation_finished()
	if _stuck_t > 4.0 or (under and _stuck_t > 1.5):
		_stuck_t = 0.0
		var p = level.unstick_spot(tpos)
		if p != null:
			global_position = p
			velocity = Vector3.ZERO
			_stuck_pos = global_position
			return spd
	dir = dir.normalized()
	velocity.x = dir.x * spd + knockback.x
	velocity.z = dir.z * spd + knockback.z
	_face(global_position + dir, delta, 10.0)
	return spd


## Ranged enemies hover around their preferred distance, strafing sideways.
func _keep_distance(delta: float, to: Vector3, dist: float, ideal: float) -> float:
	strafe_t -= delta
	if strafe_t <= 0.0:
		strafe_t = randf_range(1.5, 3.5)
		strafe = -strafe
	var dir := to.normalized()
	var side := Vector3(-dir.z, 0, dir.x) * strafe
	var move := side * 0.6
	if dist < ideal * 0.65:
		move -= dir
	elif dist > ideal * 1.3:
		move += dir
	move = move.normalized()
	var spd := float(stats["walk"]) * 1.4
	if flying:
		return _fly_toward(delta, global_position + move * 3.0 + Vector3.UP * 0.0, spd * 1.5, target.global_position)
	velocity.x = move.x * spd + knockback.x
	velocity.z = move.z * spd + knockback.z
	_face(target.global_position, delta, 8.0)
	return spd


func _fly_toward(delta: float, point: Vector3, spd: float, look_at_point = null) -> float:
	var d := point - global_position
	d.y = 0.0
	var move := d.normalized() * minf(spd, d.length() * 2.0)
	velocity.x = move.x + knockback.x
	velocity.z = move.z + knockback.z
	_face(look_at_point if look_at_point != null else point, delta, 6.0)
	return spd


## Wisps float at a fixed height above whatever is below them.
func _hover(delta: float) -> void:
	var q := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * 12.0, LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var ground: float = hit["position"].y if not hit.is_empty() else 0.0
	var want := ground + WISP_HEIGHT + sin(Time.get_ticks_msec() * 0.001 + look_seed) * 0.5
	velocity.y = clampf((want - global_position.y) * 3.0, -4.0, 4.0) + knockback.y
	knockback.y = move_toward(knockback.y, 0.0, delta * 10.0)


func _face(point: Vector3, delta: float, rate: float) -> void:
	var d := point - global_position
	if Vector2(d.x, d.z).length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), minf(delta * rate, 1.0))


## The Ascent's ice face: run to the foot of the wall, then claw straight up
## it after whoever's climbing, swiping at them if they catch up. Over the lip
## they go back to hunting normally.
var _climb := false
var _casts := 0 # Hexer: sigils cast so far
var _climb_own := false # climbing a target given at spawn (climb_xf / climb_h)
var _climb_xf := Transform3D.IDENTITY
var _climb_h := 0.0
var _climb_halfw := 4.0 # how far sideways along the wall it may drift toward its prey
var _climb_win := -1 # office window index (boards can block it)

func _climb_tick(delta: float) -> void:
	var xf: Transform3D
	var h: float
	if _climb_own:
		xf = _climb_xf
		h = _climb_h
	else:
		var sm: Dictionary = level.info.get("summit", {})
		if sm.is_empty():
			_climb = false
			return
		xf = sm["xf"]
		h = float(sm["h"])
	var lp := xf.affine_inverse() * global_position
	# Who's on the wall?
	var prey = null
	var best := INF
	for p in level.get_players():
		if p.dead or p.downed:
			continue
		var d: float = p.global_position.distance_to(global_position)
		if d < best:
			best = d
			prey = p
	var tx := lp.x
	if prey:
		tx = (xf.affine_inverse() * prey.global_position).x
	var spd := float(stats["run"]) * speed_mul
	if lp.z > 1.0: # still running in across the snow
		var want := xf * Vector3(clampf(tx, -_climb_halfw, _climb_halfw), 0.0, 0.9)
		var d2 := want - global_position
		d2.y = 0.0
		velocity = d2.normalized() * spd
		velocity.y -= 9.8 * delta * 4.0
		move_and_slide()
		anim_speed = spd
	else:
		velocity = Vector3.ZERO
		lp.z = 0.95
		lp.y += spd * 0.2 * delta # about 1.8 m/s for a husk, 2.4 for a runner
		lp.x = move_toward(lp.x, clampf(tx, -_climb_halfw, _climb_halfw), 1.2 * delta)
		if _climb_win >= 0 and lp.y >= h - 0.6 and level.window_board_hp(_climb_win) > 0.0:
			# Hanging on the sill, clawing at the boards until they give.
			lp.y = h - 0.6
			global_position = xf * lp
			anim_speed = 0.5
			attack_cd -= delta
			if attack_cd <= 0.0:
				attack_cd = float(stats["attack_rate"])
				attack_tick += 1
				level.server_damage_window(_climb_win, clampf(float(stats["damage"]) * 0.8, 5.0, 14.0))
			_sync_out()
			return
		global_position = xf * lp
		anim_speed = 2.5
		if lp.y >= h - 0.6:
			global_position = xf * Vector3(lp.x, h + 0.1, -1.6)
			_climb = false
			state = State.CHASE
	var face := -xf.basis.z
	rotation.y = atan2(face.x, face.z) if lp.z <= 1.0 else rotation.y
	attack_cd -= delta
	if prey and best < 1.5 and attack_cd <= 0.0:
		target = prey
		_attack()
	_sync_out()


func _attack() -> void:
	attack_cd = stats["attack_rate"]
	if zombie_type == "berserker": # a 4-hit flurry, then it stops to breathe
		_combo += 1
		if _combo >= 4:
			_combo = 0
			attack_cd = 1.7
	attack_tick += 1
	var dmg: float = stats["damage"]
	if dmg <= 0.0:
		return
	target.receive_damage.rpc_id(target.peer_id, dmg)
	if is_boss:
		var push: Vector3 = (target.global_position - global_position).normalized() * 9.0 + Vector3.UP * 4.0
		target.receive_knockback.rpc_id(target.peer_id, push)
		level.play_sound_at.rpc("slam", global_position, 0.0)


# ---------------------------------------------------------------- special moves

## Phaser: teleport to a walkable spot just behind the target (on the
## navigation mesh, same floor). Everyone sees the jump in net_position and
## plays the effect (see _visual_tick), so nothing extra goes over the network.
func _blink_behind(t) -> bool:
	var back: Vector3 = t.global_transform.basis.z
	back.y = 0.0
	back = back.normalized().rotated(Vector3.UP, randf_range(-0.7, 0.7))
	var want: Vector3 = t.global_position + back * 2.2
	var map := get_world_3d().navigation_map
	var p := NavigationServer3D.map_get_closest_point(map, want)
	if p.distance_to(want) > 1.2 or absf(p.y - t.global_position.y) > 0.8 or level.is_safe(p):
		return false
	global_position = p + Vector3.UP * 0.05
	velocity = Vector3.ZERO
	_face(t.global_position, 1.0, 100.0)
	attack_cd = 0.45 # a beat to react before the strike
	return true


func _start_windup(kind: String, t: float) -> void:
	state = State.WINDUP
	windup_kind = kind
	windup_t = t


func _release_windup() -> void:
	match windup_kind:
		"lunge":
			if not _valid_target():
				state = State.CHASE
				return
			var to: Vector3 = target.global_position - global_position
			to.y = 0.0
			lunge_dir = to.normalized()
			lunge_t = 0.55
			lunge_hit = false
			velocity.y = 3.0
			state = State.LUNGE
		"charge":
			lunge_dir = -global_transform.basis.z
			lunge_dir.y = 0.0
			lunge_dir = lunge_dir.normalized()
			lunge_t = 2.4
			lunge_hit = false
			state = State.CHARGE
		"slam":
			_slam()
			state = State.CHASE
			attack_cd = 2.0
		"scream":
			attack_tick += 1
			level.server_shriek(global_position, phase2)
			state = State.CHASE
			attack_cd = 0.8


## Stalker lunge: fly at the target, hit once, then back off.
func _tick_lunge(delta: float) -> float:
	lunge_t -= delta
	velocity.x = lunge_dir.x * 13.0
	velocity.z = lunge_dir.z * 13.0
	if not lunge_hit:
		for p in level.get_players():
			if not p.dead and p.global_position.distance_to(global_position) < 1.5:
				lunge_hit = true
				attack_tick += 1
				p.receive_damage.rpc_id(p.peer_id, float(stats["damage"]))
				p.receive_knockback.rpc_id(p.peer_id, lunge_dir * 5.0 + Vector3.UP * 2.0)
				break
	if lunge_t <= 0.0 or (lunge_hit and lunge_t < 0.35):
		state = State.RETREAT
		retreat_t = randf_range(1.0, 1.8)
		special_cd = randf_range(3.0, 5.0)
	return 13.0


func _tick_retreat(delta: float) -> float:
	retreat_t -= delta
	if retreat_t <= 0.0 or not _valid_target():
		state = State.CHASE
		return 0.0
	var away: Vector3 = global_position - target.global_position
	away.y = 0.0
	var side := Vector3(-away.z, 0, away.x).normalized() * strafe
	var p: Vector3 = global_position + (away.normalized() + side * 0.7) * 6.0
	return _path_to(delta, p, float(stats["run"]) * 0.8)


## Behemoth charge: a straight-line rush. It stuns itself if it hits a wall.
func _tick_charge(delta: float) -> float:
	lunge_t -= delta
	velocity.x = lunge_dir.x * 15.0
	velocity.z = lunge_dir.z * 15.0
	_face(global_position + lunge_dir, delta, 20.0)
	for p in level.get_players():
		if p.dead or lunge_hit:
			continue
		var to: Vector3 = p.global_position - global_position
		to.y = 0.0
		if to.length() < 2.2:
			lunge_hit = true
			p.receive_damage.rpc_id(p.peer_id, 22.0)
			var sidestep := Vector3(-lunge_dir.z, 0, lunge_dir.x) * signf(to.dot(Vector3(-lunge_dir.z, 0, lunge_dir.x)) + 0.01)
			p.receive_knockback.rpc_id(p.peer_id, lunge_dir * 12.0 + sidestep * 6.0 + Vector3.UP * 6.0)
			level.play_sound_at.rpc("slam", global_position, 6.0)
	# Hit a wall or a car?
	if is_on_wall() and lunge_t < 2.2:
		state = State.STAGGER
		stagger_t = 2.8
		knockback = -lunge_dir * 3.0
		special_cd = 6.0
		level.play_sound_at.rpc("explosion", global_position + lunge_dir * 1.5, 2.0)
		level.announce.rpc("It's stunned! Unload on it!")
		return 0.0
	if lunge_t <= 0.0:
		state = State.CHASE
		special_cd = randf_range(5.0, 8.0)
	return 15.0


## Behemoth ground slam: shockwave around it.
func _slam() -> void:
	attack_tick += 1
	level.server_shockwave(global_position, 6.5, 16.0)


func _matriarch_specials() -> void:
	if not phase2 and hp < max_hp * 0.5:
		phase2 = true
		level.announce.rpc("The Matriarch is enraged!")
		_play_sound.rpc("boss_roar", 10.0)
		summon_cd = 0.0
	summon_cd -= get_physics_process_delta_time()
	if summon_cd <= 0.0:
		summon_cd = 16.0 if not phase2 else 12.0
		_play_sound.rpc("boss_roar", 6.0)
		attack_tick += 1
		var count := 3 + Net.players.size()
		for i in count:
			var a := TAU * i / count
			var p := global_position + Vector3(cos(a), 0, sin(a)) * 4.0
			level.spawn_zombie("husk" if i % 3 != 2 else "needler", p, true)
	if phase2:
		ring_cd -= get_physics_process_delta_time()
		if ring_cd <= 0.0:
			ring_cd = 6.0
			_needle_ring()


## A barricade right in front of us that stands between us and `tpos`?
## In the barricade's own frame (x along its width, z through it) we must be
## within its width and less than 0.9 m from its face, and the target must be
## on the other side (opposite sign of z).
func _blocking_barricade(tpos: Vector3):
	for b in get_tree().get_nodes_in_group("barricades"):
		var inv: Transform3D = b.global_transform.affine_inverse()
		var me: Vector3 = inv * global_position
		if absf(me.x) > 2.1 or absf(me.z) > 0.95 * scale_f + 0.3:
			continue
		var them: Vector3 = inv * tpos
		if signf(me.z) != signf(them.z):
			return b
	return null


## The Shrieker: screams that call the horde and rattle survivors, and fast leaps.
func _shrieker_specials(dist: float, tpos: Vector3) -> bool:
	if not phase2 and hp < max_hp * 0.5:
		phase2 = true
		level.announce.rpc("The Shrieker is enraged!")
		summon_cd = 0.0
	summon_cd -= get_physics_process_delta_time()
	if summon_cd <= 0.0:
		summon_cd = 12.0 if not phase2 else 8.0
		_start_windup("scream", 1.1)
		_play_sound.rpc("boss_roar", 6.0)
		return true
	if special_cd <= 0.0 and dist > 4.0 and dist < 15.0 and not target.downed:
		if level.has_line_of_sight(global_position + Vector3.UP * 1.5, tpos + Vector3.UP):
			_start_windup("lunge", 0.5 if not phase2 else 0.3)
			_play_sound.rpc("leaper_shriek", 6.0)
			return true
	return false


func _needle_ring() -> void:
	attack_tick += 1
	var origin := global_position + Vector3.UP * 1.6 * scale_f
	var spd: float = Catalog.PROJECTILES["needle"]["speed"] * 0.6
	for i in 18:
		var a := TAU * i / 18.0
		level.fire_projectile("needle", origin, Vector3(cos(a), 0, sin(a)) * spd)
	_play_sound.rpc("needle_fire", 6.0)


# ---------------------------------------------------------------- shooting

func _muzzle() -> Vector3:
	if flying:
		return global_position
	return global_position + Vector3.UP * 1.5 * scale_f - global_transform.basis.z * 0.4 * scale_f


func _shoot() -> void:
	if not _valid_target():
		return
	var kind: String = stats["proj"]
	var pd: Dictionary = Catalog.PROJECTILES[kind]
	var origin := _muzzle()
	var aim: Vector3 = target.global_position + Vector3.UP * 1.1
	attack_tick += 1
	match zombie_type:
		"needler":
			_play_sound.rpc("needle_fire", 0.0)
			_needle_shot()
			get_tree().create_timer(0.14).timeout.connect(_needle_shot)
			get_tree().create_timer(0.28).timeout.connect(_needle_shot)
		"wisp":
			_play_sound.rpc("orb_fire", 0.0)
			level.fire_projectile("orb", origin, (aim - origin).normalized() * float(pd["speed"]))
		"matriarch":
			_play_sound.rpc("spit", 6.0)
			for i in 5:
				var off := Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
				level.fire_projectile(kind, origin, _lob(origin, target.global_position + off, float(pd["speed"]), float(pd["gravity"])))
		"behemoth":
			_play_sound.rpc("boss_roar", 2.0)
			level.fire_projectile(kind, origin + Vector3.UP * 0.8, _lob(origin, target.global_position, float(pd["speed"]), float(pd["gravity"])))
		_:
			_play_sound.rpc("spit", 2.0)
			level.fire_projectile(kind, origin, _lob(origin, target.global_position, float(pd["speed"]), float(pd["gravity"])))


func _needle_shot() -> void:
	if is_dead() or not _valid_target():
		return
	var a: Vector3 = target.global_position + Vector3.UP * 1.1 + Vector3(randf_range(-0.6, 0.6), randf_range(-0.3, 0.3), randf_range(-0.6, 0.6))
	var from := _muzzle()
	level.fire_projectile("needle", from, (a - from).normalized() * float(Catalog.PROJECTILES["needle"]["speed"]))


## Velocity to lob a projectile from `from` to land at `to` under gravity g.
static func _lob(from: Vector3, to: Vector3, horiz_speed: float, g: float) -> Vector3:
	var d := to - from
	var flat := Vector3(d.x, 0, d.z)
	var t := maxf(flat.length() / horiz_speed, 0.35)
	var v := flat / t
	v.y = (d.y + 0.5 * g * t * t) / t
	return v


# ---------------------------------------------------------------- reacting

func aggro(attacker = null) -> void:
	if blind:
		_listen_t = 6.0
		if attacker == null:
			attacker = level.nearest_target(global_position)
	if state == State.DORMANT:
		_wake_screamer()
	if state == State.IDLE:
		state = State.CHASE
	if attacker != null:
		target = attacker


## Host: a gunshot was heard at pos.
func hear_noise(pos: Vector3, radius: float) -> void:
	if blind: # gunfire carries further for something that lives by its ears
		if global_position.distance_to(pos) < radius * 1.4:
			var best = null
			var bd := INF
			for p in level.get_players():
				if not p.dead and p.global_position.distance_to(pos) < bd:
					bd = p.global_position.distance_to(pos)
					best = p
			if best:
				target = best
				_listen_t = 6.0
				if state == State.IDLE:
					state = State.CHASE
		return
	if state == State.IDLE and global_position.distance_to(pos) < radius:
		aggro()


func _tick_burn(delta: float) -> void:
	if burn_t <= 0.0:
		burning = false
		return
	burn_t -= delta
	burning = true
	burn_tick -= delta
	if burn_tick <= 0.0:
		burn_tick = 0.5
		_take(BURN_DPS * 0.5 * (0.4 if is_boss else 1.0), false, Vector3.ZERO, burn_by)


# ---------------------------------------------------------------- damage (host)

@rpc("any_peer", "call_local", "reliable")
func server_hit(damage: float, headshot: bool, dir: Vector3, shooter: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	var mass := 8.0 if is_boss else 1.0
	knockback += Vector3(dir.x, 0.0, dir.z).normalized() * clampf(damage / 25.0, 0.3, 3.0) / mass
	aggro(level.get_player(shooter))
	_take(damage, headshot, dir, shooter)


## Host: carved by a chainsaw edge: it's held in place while the chain
## bites, and a kill this way dismembers it.
@rpc("any_peer", "call_local", "reliable")
func server_saw(damage: float, dir: Vector3, shooter: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	if not is_boss:
		knockback = Vector3.ZERO
		state = State.STAGGER
		stagger_t = maxf(stagger_t, 0.25)
	aggro(level.get_player(shooter))
	_gib_next = true
	_take(damage, false, dir, shooter)
	_gib_next = false


## Host: set on fire by the Furnace (or a firebomb).
@rpc("any_peer", "call_local", "reliable")
func server_burn(damage: float, duration: float, shooter: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	burn_t = maxf(burn_t, duration)
	burn_by = shooter
	aggro(level.get_player(shooter))
	_take(damage, false, Vector3.ZERO, shooter)


## Host: a heavy blow that launches the enemy (Breaker Blade).
@rpc("any_peer", "call_local", "reliable")
func server_knock(dir: Vector3, force: float, damage: float, shooter: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	var mass := 6.0 if is_boss else 1.0
	knockback = Vector3(dir.x, 0, dir.z).normalized() * force / mass
	if not is_boss:
		velocity.y = force * 0.35
		if flying:
			knockback.y = force * 0.2
		state = State.STAGGER
		stagger_t = 0.5 + force * 0.04
	hit_tick += 1
	aggro(level.get_player(shooter))
	_gib_next = damage >= 100.0 # a greatsword cleave takes them apart
	_take(damage, false, dir, shooter)
	_gib_next = false


@rpc("any_peer", "call_local", "reliable")
func server_shove(dir: Vector3, shooter: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	if is_boss:
		return
	state = State.STAGGER
	stagger_t = 0.9
	knockback = dir * 6.0
	hit_tick += 1
	aggro(level.get_player(shooter))


func server_damage(amount: float, attacker: int = 0) -> void:
	if state == State.DEAD:
		return
	aggro(level.get_player(attacker) if attacker != 0 else null)
	_take(amount, false, Vector3.ZERO, attacker)


func _take(damage: float, headshot: bool, dir: Vector3, shooter: int) -> void:
	if state == State.DEAD:
		return
	# Shellback: the bone plate in front shrugs off most of a frontal hit.
	var fa := float(Catalog.ENEMIES.get(zombie_type, {}).get("front_armor", 1.0))
	if fa < 1.0 and dir != Vector3.ZERO:
		var fwd := -global_transform.basis.z
		if Vector2(dir.x, dir.z).normalized().dot(Vector2(fwd.x, fwd.z)) < -0.3:
			damage *= fa
	hp -= damage
	hit_tick += 1
	if hp <= 0.0:
		_die(dir, headshot, shooter)


func _die(dir: Vector3, headshot: bool, killer: int) -> void:
	state = State.DEAD
	burning = false
	hp_frac = 0.0
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", LAYER_WORLD)
	velocity = Vector3.ZERO
	level.on_zombie_killed(self, killer, headshot)
	if zombie_type == "sporer":
		level.server_gas(global_position, false)
	_on_death.rpc(dir, headshot, _gib_next, knockback.length() if not is_boss else 0.0)
	get_tree().create_timer(10.0).timeout.connect(queue_free)


@rpc("authority", "call_local", "reliable")
func _on_death(dir: Vector3, headshot: bool, gib: bool = false, fling: float = 0.0) -> void:
	_died = true
	var chest := global_position + Vector3.UP * (1.5 if headshot else 1.1) * scale_f
	if flying:
		chest = global_position
		Fx.explosion(level.fx_root, global_position)
		Sfx.play_3d("bloater_pop", chest, 2.0)
		body.visible = false
		return
	body.pose_dead()
	if not is_boss:
		_local_sound("zombie_death", -3.0)
	if gib and not is_boss:
		_dismember(dir)
	elif headshot and not is_boss:
		_pop_head(dir)
	if fling > 4.0 and not is_boss:
		# A hard hit throws the body: tumbling ragdoll flight (ragdoll_flop.gd).
		var rag := RagdollFlop.new()
		add_child(rag)
		rag.launch(body, dir, fling, LAYER_WORLD)
		Fx.blood(level.fx_root, chest, dir if dir != Vector3.ZERO else Vector3.UP)
		Fx.blood_decal(level.fx_root, global_position + dir * 0.6, 1.9 * scale_f)
		if headshot or gib:
			Fx.gore(level.fx_root, chest, dir if dir != Vector3.ZERO else Vector3.UP)
		return
	var local_dir := global_transform.basis.inverse() * dir
	var fall := PI / 2.0 if local_dir.z > 0.0 else -PI / 2.0
	var tween := create_tween()
	tween.tween_property(body, "rotation:x", fall, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(body, "position:y", 0.12 * scale_f, 0.45)
	Fx.blood(level.fx_root, chest, dir if dir != Vector3.ZERO else Vector3.UP)
	Fx.blood_decal(level.fx_root, global_position + dir * 0.6, 1.9 * scale_f)
	Fx.blood_decal(level.fx_root, global_position + dir * 1.6 + Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.5, 0.5)), 1.1 * scale_f)
	if headshot or gib:
		Fx.gore(level.fx_root, chest, dir if dir != Vector3.ZERO else Vector3.UP)
	if zombie_type == "sporer":
		Sfx.play_3d("bloater_pop", chest, 4.0)
	if is_boss:
		Sfx.play_3d("boss_roar", chest, 10.0, 0.0, 200.0)
	tween.tween_interval(7.0)
	tween.tween_property(body, "position:y", -0.6, 2.0)


@rpc("authority", "call_local", "reliable")
func _play_sound(sound: String, volume: float) -> void:
	Sfx.play_3d(sound, global_position + Vector3.UP * 1.5, volume, 0.1, 80.0 if is_boss else 60.0)


## Client: a headshot kill bursts the head: it's gone, the neck pumps,
## and a spray of blood and flesh goes out the back.
func _pop_head(dir: Vector3) -> void:
	if body == null or body.head == null or not body.visible:
		return
	var hp: Vector3 = body.head.global_position
	body.head.visible = false
	Fx.gore(level.fx_root, hp, (dir if dir != Vector3.ZERO else Vector3.UP) + Vector3.UP * 0.3)
	Fx.blood(level.fx_root, hp, -dir if dir != Vector3.ZERO else Vector3.DOWN)
	if body.neck:
		Fx.blood_fountain(body.neck, 1.6)
	Sfx.play_3d("hit_flesh", hp, 2.0, 0.1, 30.0)


## Client: a chainsaw / greatsword kill. The head (and sometimes an arm) comes
## off as a tumbling physics piece, the neck pumps blood as the body drops,
## and flesh sprays everywhere.
func _dismember(dir: Vector3) -> void:
	if body == null or body.head == null or not body.visible:
		return
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(global_position) > 35.0:
		return
	var pieces: Array = [body.head]
	if randf() < 0.5 and body.r_elbow:
		pieces.append(body.r_elbow)
	for piece: Node3D in pieces:
		var gt := piece.global_transform
		var rb := RigidBody3D.new()
		rb.collision_layer = 0
		rb.collision_mask = 1
		rb.mass = 3.0
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = 0.1
		cs.shape = sh
		rb.add_child(cs)
		level.fx_root.add_child(rb)
		rb.global_transform = gt
		piece.get_parent().remove_child(piece)
		rb.add_child(piece)
		piece.transform = Transform3D.IDENTITY
		var fling := (dir if dir != Vector3.ZERO else -global_transform.basis.z) * randf_range(2.0, 4.0)
		rb.linear_velocity = fling + Vector3.UP * randf_range(3.5, 5.5)
		rb.angular_velocity = Vector3(randf_range(-12, 12), randf_range(-12, 12), randf_range(-12, 12))
		Fx.blood_fountain(rb, 1.2)
		get_tree().create_timer(9.0).timeout.connect(rb.queue_free)
	if body.neck:
		Fx.blood_fountain(body.neck, 2.2)
	Fx.gore(level.fx_root, global_position + Vector3.UP * 1.5 * scale_f, Vector3.UP + dir * 0.5)
