extends CharacterBody3D
## A survivor. Every peer has one Player node per connected player.
##
## Authority: the peer that owns this survivor (peer_id) is its "authority". Only
## the authority reads input, moves it, fires its weapons and tracks its health,
## stamina and ammo. Other peers display the replicated state (position, aim,
## crouch/slide, health, downed/dead) and play effects when told to via RPC.
##
## Damage flow:   enemy (on host) -> receive_damage.rpc_id(owner) -> owner updates health
## Shooting flow: owner raycasts locally -> enemy.server_hit.rpc_id(1) -> host applies damage
##
## Movement: walk, sprint (drains stamina), crouch, jump, and SLIDE (crouch while
## sprinting). During a slide, jump or crouch/sprint again to "slide cancel":
## you pop out of the slide keeping your speed, so chained slides are fast.

const Builder = preload("res://scripts/level/level_builder.gd")
const Armory = preload("res://data/armory.gd")
const Catalog = preload("res://data/catalog.gd")
const Humanoid = preload("res://scripts/actors/humanoid.gd")
const ViewModel = preload("res://scripts/weapons/view_model.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")

const WALK_SPEED := 5.0
const SPRINT_SPEED := 7.8
const CROUCH_SPEED := 2.6
const ADS_SPEED_MULT := 0.6
const SLIDE_SPEED := 12.0
const SLIDE_MAX_SPEED := 16.0
const SLIDE_DECEL := 6.0
const SLIDE_TIME := 1.1
const SLIDE_MIN_SPEED := 4.3 # how fast you must be moving to start a slide (walking counts)
const JUMP_VELOCITY := 5.2
const GRAVITY := 16.0
const EYE_HEIGHT := 1.62
const CROUCH_EYE := 1.0
const SLIDE_EYE := 0.75
const DOWNED_EYE_HEIGHT := 0.65
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.1
const MAX_STAMINA := 100.0
const SPRINT_DRAIN := 12.0
const STAMINA_REGEN := 35.0
const REGEN_DELAY := 0.8
const JUMP_COST := 10.0
const SLIDE_COST := 8.0
const EXHAUSTED_UNTIL := 30.0
const SLIDE_CHAIN_WINDOW := 1.6 # slides started this soon after the last one cost more
const DIVE_COST := 14.0
const DIVE_SPEED := 11.5
const LAYER_WORLD := 1
const LAYER_PLAYERS := 2
const LAYER_ZOMBIES := 4
const PvP = preload("res://data/pvp.gd")
# Movement feel (all modes).
const COYOTE_TIME := 0.12 # you can still jump this long after running off a ledge
const JUMP_BUFFER := 0.12 # a jump pressed this long before landing still happens
const TAC_SPRINT_SPEED := 9.6 # double-tap sprint: a short, faster burst
const TAC_SPRINT_TIME := 2.6
const MANTLE_MIN := 0.55 # ledges between these heights (above your feet) can be vaulted / climbed
const MANTLE_MAX := 1.95
var _coyote := 0.0
var _jump_buf := 0.0
var _tac_t := 0.0 # tactical sprint time left
var _tac_cd := 0.0
var _sprint_tap := 0.0 # time since the last sprint tap (double-tap detection)
var _mantle_t := -1.0
var _mantle_from := Vector3.ZERO
var _mantle_to := Vector3.ZERO
var _was_floor := true
var _fall_speed := 0.0
const FALL_SAFE := 10.5 # m/s at landing before fall damage starts
var land_dip := 0.0 # camera dip on landing
var _cam_bob_phase := 0.0 # first-person stride bob (see the camera block in _physics_process)
var _cam_bob_amp := 0.0
var _cam_lean := 0.0
# Gunplay: recoil climbs over a burst and mostly recovers when you let go.
var _burst := 0
var _burst_t := 0.0
var _recoil_debt := 0.0 # pitch kicked up by the current burst, recovered after
var _pvp_killer := 0
var _pvp_weapon := ""
const REVIVE_TIME := 4.0
const SELF_REVIVE_TIME := 5.0
const HEAL_TIME := 3.0
const BLEED_RATE := 2.0 # downed "health" lost per second
const MAX_DOWNS := 2 # going down a third time kills you
const REGEN_AFTER := 4.0 # seconds without taking damage before health regenerates
const REGEN_RATE := 3.0 # health per second
const REGEN_CAP := 60.0 # regeneration stops here; medkits heal the rest
const MELEE_DAMAGE := 80.0
const MELEE_RANGE := 2.7
const RELOADABLE := ["gun", "flame", "charge", "rocket", "sawgun"]
const TP_OFFSET := Vector3(0.55, 0.3, 2.7) # third-person camera, over the right shoulder
const TP_AIM_OFFSET := Vector3(0.5, 0.18, 1.3)

const VISORS := [Color(0.35, 0.9, 1.0), Color(1.0, 0.55, 0.2), Color(0.5, 1.0, 0.45), Color(1.0, 0.3, 0.35)]
const LOOKS := [
	{"jacket": Color(0.24, 0.26, 0.17), "pants": Color(0.12, 0.12, 0.13), "skin": Color(0.72, 0.55, 0.43), "hair": Color(0.12, 0.09, 0.07)},
	{"jacket": Color(0.36, 0.1, 0.09), "pants": Color(0.16, 0.17, 0.2), "skin": Color(0.45, 0.31, 0.22), "hair": Color(0.05, 0.04, 0.04)},
	{"jacket": Color(0.14, 0.19, 0.28), "pants": Color(0.25, 0.22, 0.18), "skin": Color(0.85, 0.68, 0.56), "hair": Color(0.55, 0.4, 0.2)},
	{"jacket": Color(0.45, 0.38, 0.25), "pants": Color(0.1, 0.1, 0.1), "skin": Color(0.62, 0.45, 0.34), "hair": Color(0.25, 0.22, 0.2)},
]

# ---- Replicated to all peers by the MultiplayerSynchronizer
var net_position := Vector3.ZERO
var net_yaw := 0.0
var net_pitch := 0.0
var weapon_id := "pistol"
var health := 100.0
var downed := false
var dead := false
var move_speed := 0.0
var crouched := false
var sliding := false
var fx_state := 0 # 0 none, 1 laser beam, 2 flamethrower, 3 chainsaw
## Body stance for the third-person model (synced): 0 normal, 1 prone,
## 2 diving, 3 belly slide, 4 seated, 5 rocket-boot launch.
var stance := 0
var prone := false
var _prone_hold := 0.0
const PRONE_EYE := 0.42
const PRONE_SPEED := 1.1
## Melee swings (synced counter: each new value plays a third-person swing).
var melee_seq := 0
var _melee_seen := 0
var _grind_sound_t := 0.0
var flashlight_on := true

# ---- Set at spawn
var peer_id := 1
var display_name := "Survivor"
var look_index := 0
var armor_loadout: Dictionary = {}
var level = null # the Level node

# ---- Local (owner only)
var is_local := false
var input_enabled := true
var head: Node3D
var camera: Camera3D
var view_model
var body
var collision: CollisionShape3D
var capsule: CapsuleShape3D
var flashlight: SpotLight3D
var name_label: Label3D
var tp_gun
var tp_gun_id := ""
var ammo := {} # weapon id -> [in magazine, reserve (-1 = unlimited)]; specials: [ammo, fuel]
## [primary 1, sidearm, special, primary 2, primary 3]: up to three primaries
## and a pistol (keys 1-2-3 and 4), plus a found special / wonder weapon (5).
var slots := ["", "pistol", "", "", ""]
const PRIMARY_SLOTS := [0, 3, 4]
const SLOT_ORDER := [0, 3, 4, 1, 2] # wheel / HUD order
const SLOT_KEY := {0: 1, 3: 2, 4: 3, 1: 4, 2: 5}
var slot := 1
var downs := 0
var armor := false
var stamina := MAX_STAMINA
var exhausted := false
var adrenaline := 0.0
var charge := 0.0 # Breaker Blade charge 0..1
var fire_cooldown := 0.0
var reload_left := 0.0
var shove_cooldown := 0.0
var throw_cooldown := 0.0
var noise_cooldown := 0.0
var heal_progress := 0.0
var interact_target = null
var interact_progress := 0.0
var interact_prompt := ""
var footstep_t := 0.0
var shake := 0.0
var gas_time := 0.0
var damage_flash := 0.0
var scare_flash := 0.0
var aiming := false
var scoped := false
var bolt_t := 0.0
var _boost_cd := 0.0
var _weld_fx_t := 0.0
var _was_welding := false # bolt-action cycle time left after a shot
var scope_kind := 0 # 0 sniper scope, 1 ACOG, 2 red dot, 3 holographic
var _regen_wait := 0.0
var _slide_t := 0.0
var _slide_speed := 0.0
var _slide_dir := Vector3.ZERO
var _slide_cd := 0.0
var _momentum_t := 0.0
var _sprint_block := 0.0
var _special_tick := 0.0
var _beam_acc := {} # enemy -> damage accumulated this tick
var _beam: Node3D
var _loop: AudioStreamPlayer3D
var _scan_t := 0.0
var _remote_flash := 0.0
var _corpse := false
var _was_exhausted := false
var _since_hurt := 99.0
var melee_cooldown := 0.0
var barricade_kits := 0 # B builds one (see level.request_barricade)
var piloting := false # flying the helicopter (see heli.gd)
var _heli = null
var pilot_yaw := 0.0
var pilot_pitch := -0.15
var pilot_aim_point := Vector3.ZERO # where the nose gun's rounds land (drawn by heli_hud.gd)
var pilot_alt := 0.0 # height above whatever is below the helicopter
var _build_cooldown := 0.0
var third_person := false
var _tp_amount := 0.0 # 0 = first person, 1 = fully third person
var _tp_shown := false
var _slide_buffer := 0.0
var _slide_chain := 0 # slides chained back to back (each costs more stamina)
var _since_slide := 99.0
var diving := false # dolphin dive in flight
var _dive_land := false # the slide after a dive is a belly slide (lower, longer)
var _air_t := 0.0
var _beam_hold := 0.0


## Called by the level's spawn function before the node enters the tree.
func setup(data: Dictionary, lvl) -> void:
	peer_id = data["peer"]
	name = str(peer_id)
	display_name = data["name"]
	look_index = int(data["look"]) % LOOKS.size()
	armor_loadout = Armory.sanitize(data.get("armor", {}))
	position = data["pos"]
	rotation.y = data.get("yaw", 0.0)
	net_position = position
	net_yaw = rotation.y
	level = lvl
	NetUtil.add_synchronizer(self, ["net_position", "net_yaw", "net_pitch", "weapon_id",
		"health", "downed", "dead", "move_speed", "crouched", "sliding", "fx_state", "flashlight_on", "ice_climbing", "grime", "cloaked", "spec", "stance", "melee_seq"], 0.0)


func _enter_tree() -> void:
	set_multiplayer_authority(peer_id) # this player's own machine controls it


func _ready() -> void:
	add_to_group("players")
	if level and level.daylight:
		flashlight_on = false # broad daylight
	collision_layer = LAYER_PLAYERS
	collision_mask = LAYER_WORLD | LAYER_ZOMBIES
	floor_max_angle = deg_to_rad(50)
	floor_snap_length = 0.45
	floor_constant_speed = true # same speed up and down ramps

	collision = CollisionShape3D.new()
	capsule = CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = STAND_HEIGHT
	collision.shape = capsule
	collision.position.y = STAND_HEIGHT * 0.5
	add_child(collision)

	head = Node3D.new()
	head.position.y = EYE_HEIGHT
	add_child(head)

	var look: Dictionary = LOOKS[look_index]
	body = Humanoid.new()
	var cfg := {
		"zombie": false,
		"skin": Mat.organic(look["skin"], 0.15, 0.0, 0.6, 0.0, 10 + look_index),
		"shirt": Mat.organic(look["jacket"], 0.4, 0.05, 0.9, 0.0, 20 + look_index),
		"pants": Mat.organic(look["pants"], 0.35, 0.0, 0.95, 0.0, 30 + look_index),
		"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
		"hair": Mat.organic(look["hair"], 0.3, 0.0, 0.8, 0.0, 40 + look_index),
		"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2),
		"armor": Mat.surface("rusty_metal_02", 0.8, (look["jacket"] as Color).lightened(0.35), 0.45, 0.65),
		"visor": Mat.emissive(VISORS[look_index], 3.0),
		"model": "res://assets/models/survivor.glb", # drop a Blender export here to replace the placeholder
	}
	cfg.merge(Armory.body_config(armor_loadout), true) # the Armory screen's set and paint
	# Our own copies of the armour and suit, so they can get filthy over the level.
	for key in ["armor", "trim", "shirt", "pants", "shoes"]:
		if cfg.get(key) is StandardMaterial3D:
			var m: StandardMaterial3D = (cfg[key] as StandardMaterial3D).duplicate()
			cfg[key] = m
			_dirt_mats.append([m, m.albedo_color, m.roughness])
	body.build(cfg)
	if body.female:
		body.scale = Vector3.ONE * 0.95
	add_child(body)

	flashlight = SpotLight3D.new()
	flashlight.light_color = Color(1.0, 0.94, 0.82)
	flashlight.spot_range = 50.0
	flashlight.spot_angle = 32.0
	flashlight.spot_attenuation = 0.65 # lower = the beam stays bright further out
	flashlight.light_cull_mask = 0xFFFFF & ~ViewModel.LAYER
	head.add_child(flashlight)

	_loop = AudioStreamPlayer3D.new()
	_loop.unit_size = 6.0
	_loop.max_distance = 60.0
	_loop.position.y = 1.4
	add_child(_loop)

	is_local = is_multiplayer_authority()
	if is_local:
		_setup_local()
	else:
		flashlight.light_energy = 3.5
		flashlight.position = Vector3(0.2, -0.2, -0.3)
		name_label = Label3D.new()
		name_label.add_to_group("hide_in_cinematic")
		name_label.text = display_name
		name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_label.no_depth_test = true # visible through walls, like teammate outlines
		name_label.fixed_size = true
		name_label.pixel_size = 0.0016
		name_label.font_size = 26
		name_label.outline_size = 8
		name_label.position.y = 2.15
		add_child(name_label)


func _setup_local() -> void:
	if level and level.pvp:
		_apply_pvp_perks()
	camera = Camera3D.new()
	camera.fov = _base_fov()
	camera.near = 0.02
	camera.far = 9000.0 if level and level.chapter.get("space", false) else 400.0 # orbit: the planets are kilometres away
	if level and camera.far < 3200.0:
		var bd: Array = level.chapter.get("backdrop", [])
		if "alpine" in bd or "mars" in bd:
			camera.far = 3200.0 # real mountain ranges / the Martian sky are kilometres off
	camera.current = not (level and level.cinematic) # a cutscene keeps its own camera
	head.add_child(camera)
	flashlight.light_energy = 9.0
	flashlight.shadow_enabled = true
	flashlight.position = Vector3(0.25, -0.2, 0.0)
	body.set_shadow_only(true) # you see your shadow but not your own body
	view_model = ViewModel.new()
	if Game.cmd.has("attach") and Game.cmd.has("weapon"): # dev: --weapon=ak47 --attach=optic:reddot,muzzle:silencer
		var one := {}
		for kv in String(Game.cmd["attach"]).split(","):
			var pair := kv.split(":")
			if pair.size() == 2:
				one[pair[0]] = pair[1]
		armor_loadout["attach"] = {String(Game.cmd["weapon"]): one}
		armor_loadout = Armory.sanitize(armor_loadout)
	var al := Armory.sanitize(armor_loadout)
	view_model.sleeve_mat = Armory.skin_material(int(al["paint"]), int(al["camo"]))
	view_model.gun_loadout = al
	camera.add_child(view_model)
	if level and not level.pvp: # every survivor starts each chapter with at least one combat stim
		Game.loadout["pills"] = maxi(int(Game.loadout.get("pills", 0)), 1)
	_load_loadout()
	spec = String(Game.cmd.get("class", Game.settings.get("spec", "jetstriker")))
	if not Classes.CLASSES.has(spec):
		spec = "jetstriker"
	barricade_kits = int(level.chapter.get("barricades", 2))
	third_person = Game.cmd.has("shot_tp") # dev flag
	if Game.cmd.has("autobarricade") and is_multiplayer_authority(): # dev flag: build one right away
		get_tree().create_timer(1.5).timeout.connect(_build_barricade)
	if Game.cmd.has("weapon"): # dev flag: start holding this weapon
		take_weapon(String(Game.cmd["weapon"]))
	if Game.cmd.has("climbtest") and is_local: # dev: climb the Ascent's ice face start to finish
		_dev_climb_test.call_deferred()
	if Game.cmd.has("meleetest") and is_local: # dev: each new melee weapon on a pack of infected, then a Rocket Charge
		_dev_melee_test.call_deferred()
	if Game.cmd.has("abilitytest"): # dev: fire each class power in turn
		for k in 6:
			get_tree().create_timer(4.0 + k * 3.0).timeout.connect(func():
				spec = ["jetstriker", "wraith", "warden"][k % 3]
				ability_cd = 0.0
				ability_lock = 0.0
				use_ability()
				print("[abilitytest] ", spec))


## A weapon's stats with this survivor's Gunsmith attachments applied
## (extended mag, suppressor, optic zoom, underbarrel launcher).
func _wstat(id: String) -> Dictionary:
	return Catalog.weapon_with(id, Armory.attachments(armor_loadout, id))


const LAUNCHER_ROUNDS := 3
var gl_ammo := LAUNCHER_ROUNDS # 40 mm grenades for the underbarrel launcher (refilled at ammo crates)
var _gl_cool := 0.0


## Fire the underbarrel grenade launcher (N): a 40 mm round on a shallow arc
## that bursts on contact, like the Ripsaw's shells.
func _fire_underbarrel(w: Dictionary) -> void:
	if not w.get("launcher", false) or _gl_cool > 0.0 or reload_left > 0.0:
		return
	if gl_ammo <= 0:
		Sfx.play_ui("dry_fire")
		level.hud.show_center("No 40 mm rounds - refill at an ammo crate", 1.2)
		_gl_cool = 0.4
		return
	gl_ammo -= 1
	_gl_cool = 1.1
	Sfx.play_ui("shot_launcher", 2.0, 0.04)
	view_model.on_fire()
	shake = maxf(shake, 1.2)
	head.rotation.x = clampf(head.rotation.x + 0.05, deg_to_rad(-88), deg_to_rad(88))
	var forward := -camera.global_transform.basis.z
	var origin := camera.global_position + forward * 0.8 - camera.global_transform.basis.y * 0.12
	level.request_throw.rpc_id(1, "shell", origin, forward * 34.0 + Vector3.UP * 1.5)
	_make_noise()


func _load_loadout() -> void:
	if view_model:
		view_model.ads_time = 0.11 if perks.has("quickdraw") else 0.18
	var lo: Dictionary = Game.loadout
	slots = [lo["primary"], lo["secondary"], lo.get("special", ""), String(lo.get("primary2", "")), String(lo.get("primary3", ""))]
	armor = lo["armor"]
	ammo.clear()
	for id in slots:
		if id != "":
			_fresh_ammo(id)
	if slots[2] != "" and lo.get("special_ammo", []) is Array and lo["special_ammo"].size() == 2:
		ammo[slots[2]] = lo["special_ammo"].duplicate()
	slot = 0 if slots[0] != "" else 1
	weapon_id = slots[slot]
	view_model.set_weapon(weapon_id)


func _fresh_ammo(id: String) -> void:
	var w := _wstat(id)
	if int(w["slot"]) == 2:
		ammo[id] = [float(w["mag"]), float(w.get("fuel", 0.0))]
	else:
		ammo[id] = [int(w["mag"]), int(w["reserve"])]


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if not is_local or not _can_act() or dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if event.relative.length() > 400.0:
			return # the cursor jump when the mouse is first captured; not a real flick
		# Slower turning while zoomed in, so aiming stays precise.
		var sens: float = 0.0022 * float(Game.settings["mouse_sensitivity"]) * (camera.fov / _base_fov())
		if piloting: # the mouse aims the helicopter instead of your body
			pilot_yaw -= event.relative.x * sens
			pilot_pitch = clampf(pilot_pitch - event.relative.y * sens, -1.3, 0.6)
			return
		rotate_y(-event.relative.x * sens)
		head.rotate_x(-event.relative.y * sens)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-88), deg_to_rad(88))
		view_model.on_mouse_motion(event.relative)
	elif event is InputEventMouseButton and event.pressed and not downed and not piloting:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_slot(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_slot(1)


## Field of view from the settings menu (default 95).
func _base_fov() -> float:
	return float(Game.settings.get("fov", 95.0))


## Y: the infrared sight (handled by the level: it's a local, screen-wide effect).
## The left hand reaches up to the switch on the helmet first; the sight
## flips on when the finger presses it.
func toggle_infrared() -> void:
	if level == null:
		return
	var delay := 0.0
	if view_model and view_model.visible:
		delay = view_model.on_helmet_switch()
	if delay <= 0.0:
		level.toggle_thermal()
		return
	get_tree().create_timer(delay).timeout.connect(func():
		Sfx.play_ui("helmet_click", -2.0)
		if is_instance_valid(level):
			level.toggle_thermal())


func _can_act() -> bool:
	return input_enabled and not (level and level.cinematic) and ability_lock <= 0.0


# ---------------------------------------------------------------- per-frame

## Smooth first person: physics runs at a fixed tick, the screen faster.
## The eye is drawn between the last two physics positions so motion
## doesn't step on high-refresh displays.
var _head_base := Vector3.ZERO
var _prev_pos := Vector3.ZERO
var _cur_pos := Vector3.ZERO

func _process(_delta: float) -> void:
	_update_dirt(_delta)
	if serum_left > 0.0:
		serum_left -= _delta
		if serum_left <= 0.0 and is_local:
			level.hud.show_center("%s SERUM WORE OFF" % SERUMS[serum][0], 2.0)
	if not is_local or piloting or _head_base == Vector3.ZERO:
		return
	var f := Engine.get_physics_interpolation_fraction()
	var offset := _prev_pos.lerp(_cur_pos, f) - _cur_pos
	if offset.length() > 1.0: # teleported
		offset = Vector3.ZERO
	head.position = _head_base + global_transform.basis.inverse() * offset


func _physics_process(delta: float) -> void:
	if is_local and _head_base != Vector3.ZERO:
		head.position = _head_base
	if is_local:
		if Game.cmd.has("demo"):
			_dev_demo(delta)
		_prev_pos = global_position
		_local_physics(delta)
		_cur_pos = global_position
		_head_base = head.position
	else:
		_remote_physics(delta)
	body.pitch = head.rotation.x if is_local else net_pitch
	_update_class_gear()
	_ability_visuals()
	if dead:
		if not _corpse: # fall over (runs on every peer when `dead` replicates)
			_corpse = true
			body.pose_dead()
			var tween := create_tween()
			tween.tween_property(body, "rotation:x", PI / 2.0, 0.6)
	else:
		if is_local:
			stance = _local_stance()
		if melee_seq != _melee_seen:
			_melee_seen = melee_seq
			body.melee_t = 0.0
			body.melee_style = melee_seq % 4
		if body.melee_t >= 0.0:
			body.melee_t += delta / 0.42
			if body.melee_t > 1.0:
				body.melee_t = -1.0
		if downed:
			body.pose = Humanoid.Pose.DOWNED
		elif stance == 1:
			body.pose = Humanoid.Pose.PRONE
		elif stance == 2:
			body.pose = Humanoid.Pose.DIVE
		elif stance == 3:
			body.pose = Humanoid.Pose.BELLY
		elif stance == 4:
			body.pose = Humanoid.Pose.SIT
		elif stance == 5:
			body.pose = Humanoid.Pose.JET
		elif stance == 6:
			body.pose = Humanoid.Pose.HARNESS
		elif stance == 7:
			body.pose = Humanoid.Pose.DOWNED
		elif stance == 8:
			body.pose = Humanoid.Pose.KICK
		elif stance == 9:
			body.pose = Humanoid.Pose.CROUCH
		elif stance == 10:
			body.pose = Humanoid.Pose.CHARGE
		elif crouched or sliding or piloting or _remote_pilot():
			body.pose = Humanoid.Pose.CROUCH
		else:
			body.pose = Humanoid.Pose.NORMAL
		body.animate(delta, move_speed)
		if ice_climbing:
			body.pose_climb(global_position.y * 1.0)
	_update_hand_axes()
	_update_loop_sound()


## Set by scripted scenes (the EVA suit-up): 6 harness, 7 pinned, 8 kick, 9 crouched.
var scripted_stance := -1

func _local_stance() -> int:
	if scripted_stance >= 0:
		return scripted_stance
	if _seat_k >= 0 or (driving and level.truck and is_instance_valid(level.truck) and level.truck.vehicle != "carrier"):
		return 4
	if _dash_t > 0.0:
		return 10 if _charge_strike else 5
	if diving:
		return 2
	if sliding and _dive_land:
		return 3
	if prone:
		return 1
	return 0


## A melee swing: the third-person body swings too (everyone sees it), and
## a trail of light follows the blade. style: 0 forehand, 1 backhand,
## 2 overhead, 3 thrust.
func _melee_anim(style: int) -> void:
	melee_seq = (melee_seq - melee_seq % 4) + 4 + clampi(style, 0, 3)
	var fwd := -camera.global_transform.basis.z
	level.ability_fx.rpc("slash%d" % clampi(style, 0, 3), camera.global_position + fwd * 0.9 + Vector3.DOWN * 0.15, fwd)


## A melee blow landed at `at`: flash, sparks, shock ring, for everyone.
func _melee_impact(at: Vector3, heavy: bool) -> void:
	var fwd := -camera.global_transform.basis.z
	level.ability_fx.rpc("melee_heavy" if heavy else "melee_hit", at, fwd)


## Halo-style lunge: a quick melee pulls you onto a target that's close.
func _melee_lunge(max_dist: float) -> void:
	var forward := -global_transform.basis.z
	var best: Node3D = null
	var bd := max_dist
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var to: Vector3 = z.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d < bd and d > 1.4 and forward.dot(to.normalized()) > 0.7:
			bd = d
			best = z
	if best == null:
		return
	var dir := best.global_position - global_position
	dir.y = 0.0
	dir = dir.normalized()
	var spd := clampf((bd - 1.2) / 0.16, 4.0, 16.0)
	velocity.x = dir.x * spd
	velocity.z = dir.z * spd
	_momentum_t = 0.18
	Sfx.play_ui("cloth", -6.0, 0.1)


func _remote_physics(delta: float) -> void:
	if _remote_pilot(): # sit exactly in the moving cockpit instead of lagging behind it
		global_position = level.heli.pilot_seat()
		rotation.y = level.heli.global_rotation.y
	elif global_position.distance_to(net_position) > 4.0:
		global_position = net_position
	else:
		global_position = global_position.lerp(net_position, minf(delta * 15.0, 1.0))
	rotation.y = lerp_angle(rotation.y, net_yaw, minf(delta * 15.0, 1.0))
	head.rotation.x = net_pitch
	var eye := EYE_HEIGHT
	if downed:
		eye = DOWNED_EYE_HEIGHT
	elif sliding:
		eye = SLIDE_EYE
	elif crouched:
		eye = CROUCH_EYE
	head.position.y = lerpf(head.position.y, eye, delta * 10.0)
	flashlight.visible = flashlight_on and not dead
	if name_label:
		var hp_color := Color(0.4, 1.0, 0.4) if health > 40.0 else (Color(1.0, 0.85, 0.3) if health > 20.0 else Color(1.0, 0.3, 0.3))
		name_label.modulate = Color(0.6, 0.6, 0.6) if dead else (Color(1.0, 0.25, 0.25) if downed else hp_color)
		name_label.text = display_name + ("  [DOWN]" if downed and not dead else ("  [DEAD]" if dead else ""))
		name_label.position.y = 2.15 if not (crouched or sliding) else 1.5
	_update_tp_gun()
	_remote_flash -= delta
	# Special weapon effects for other players' weapons.
	if tp_gun:
		tp_gun.set_flame(fx_state == 2)
	if fx_state == 1 and tp_gun and tp_gun.muzzle:
		var aim := (Basis(Vector3.UP, rotation.y) * Basis(Vector3.RIGHT, net_pitch)) * Vector3.FORWARD
		var from: Vector3 = tp_gun.muzzle.global_position
		var q := PhysicsRayQueryParameters3D.create(from, from + aim * 60.0, LAYER_WORLD)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		_draw_beam(from, from + aim * 60.0 if hit.is_empty() else hit["position"])
	elif _beam:
		_beam.visible = false


## Ladders (level_builder._ladder): inside one, W/S climb, jump lets go.
var _on_ladder := false

func _ladder_tick() -> bool:
	_on_ladder = false
	if downed or dead:
		return false
	for l in get_tree().get_nodes_in_group("ladders"):
		var local: Vector3 = (l as Node3D).global_transform.affine_inverse() * global_position
		var h: float = l.get_meta("h", 3.0)
		if absf(local.x) < 0.55 and local.y > -0.3 and local.y < h + 0.4 and local.z > -0.2 and local.z < 0.9:
			var inp := Input.get_vector("move_left", "move_right", "move_forward", "move_back") if _can_act() else Vector2.ZERO
			velocity.y = -inp.y * 3.6
			if _can_act() and Input.is_action_just_pressed("jump"):
				velocity = (l as Node3D).global_transform.basis.z * 4.0 + Vector3.UP * 3.0
				return false
			# Stay on the rails: drift to the ladder's centre line, just off the rungs.
			var lt := (l as Node3D).global_transform
			var want: Vector3 = lt * Vector3(0.0, local.y, 0.4)
			var dt := get_physics_process_delta_time()
			global_position.x = lerpf(global_position.x, want.x, minf(dt * 10.0, 1.0))
			global_position.z = lerpf(global_position.z, want.z, minf(dt * 10.0, 1.0))
			velocity.x = 0.0
			velocity.z = 0.0
			if local.y > h - 0.7 and inp.y < -0.1: # over the top: a step up and forward off it
				velocity.y = maxf(velocity.y, 4.0)
				velocity += -lt.basis.z * 3.5
				global_position += -lt.basis.z * 0.05
			if _ladder_snd <= 0.0 and absf(velocity.y) > 0.5:
				_ladder_snd = 0.35
				Sfx.play_ui("footstep" if Sfx.streams.has("footstep") else "helmet_click", -10.0, 0.2)
			_ladder_snd -= get_physics_process_delta_time()
			_on_ladder = true
			return true
	return false

var _ladder_snd := 0.0


func _local_physics(delta: float) -> void:
	_tick_ability(delta)
	_tick_bounds(delta)
	if _ladder_tick():
		pass
	elif not is_on_floor():
		var g: float = level.gravity_scale if level else 1.0
		velocity.y -= GRAVITY * g * delta
		if g < 0.3 and not downed and not dead and Input.is_action_just_pressed("sprint") and _boost_cd <= 0.0:
			# Rocket blasters: a burst along where you're looking.
			_boost_cd = 0.9
			velocity += -camera.global_transform.basis.z * 9.0
			velocity = velocity.limit_length(13.0)
			Sfx.play_ui("rocket_fire", -6.0, 0.1)
			level.launch_puff(global_position + Vector3.UP * 0.6)
		if g < 0.3 and not downed and not dead:
			# Micro-gravity: suit thrusters. Hold jump to rise, crouch to sink.
			if Input.is_action_pressed("jump"):
				velocity.y = minf(velocity.y + 9.0 * delta, 2.6)
			elif Input.is_action_pressed("crouch"):
				velocity.y = maxf(velocity.y - 9.0 * delta, -4.0)
	fire_cooldown -= delta
	_burst_t -= delta
	if _burst_t <= 0.0 and _recoil_debt > 0.0001:
		# Let go of the trigger and the sights settle most of the way back.
		var rec := _recoil_debt * minf(1.0, delta * 9.0)
		head.rotation.x = clampf(head.rotation.x - rec * 0.7, deg_to_rad(-88), deg_to_rad(88))
		_recoil_debt -= rec
	shove_cooldown -= delta
	melee_cooldown -= delta
	_beam_hold -= delta
	throw_cooldown -= delta
	_gl_cool -= delta
	noise_cooldown -= delta
	_slide_cd -= delta
	_boost_cd -= delta
	_momentum_t -= delta
	_sprint_block -= delta
	adrenaline -= delta
	shake = move_toward(shake, 0.0, delta * 7.0)
	gas_time -= delta
	damage_flash = move_toward(damage_flash, 0.0, delta * 2.0)
	scare_flash = move_toward(scare_flash, 0.0, delta * 1.5)
	var can_act := _can_act() and not dead
	var w := _wstat(weapon_id)

	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		fx_state = 0
		_sync_out()
		return

	if piloting:
		_pilot_physics(delta)
		return
	if driving:
		_drive_physics(delta)
		return
	_tick_seat()
	if ice_climbing:
		_climb_physics(delta)
		return

	# Arcade-style health regeneration up to REGEN_CAP.
	_since_hurt += delta
	if level.pvp:
		# PvP: full health comes back quickly after a few seconds out of fire.
		var wait := 2.6 if perks.has("toughness") else 3.8
		if _since_hurt > wait and health < 100.0:
			health = minf(100.0, health + 40.0 * delta)
	elif not downed and _since_hurt > REGEN_AFTER and health < REGEN_CAP:
		health = minf(REGEN_CAP, health + REGEN_RATE * Game.difficulty_value("regen") * delta)

	# --- movement
	var target_speed := 0.0
	var sprinting := false
	if downed:
		health -= BLEED_RATE * delta
		if health <= 0.0:
			_die()
		velocity.x = 0.0
		velocity.z = 0.0
		sliding = false
		crouched = false
		aiming = false
	else:
		var input := Vector2.ZERO
		if can_act:
			input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var wish := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
		var crouch_pressed := can_act and Input.is_action_just_pressed("crouch")
		var crouch_held := can_act and Input.is_action_pressed("crouch")
		var horiz := Vector3(velocity.x, 0, velocity.z)

		_since_slide += delta
		if _since_slide > SLIDE_CHAIN_WINDOW:
			_slide_chain = 0
		# Dolphin dive: crouch in mid-air while carrying speed (after a
		# slide-jump, or off a full sprint): launch forward, land on your belly.
		if diving:
			if is_on_floor():
				diving = false
				_dive_land = true
				_start_slide(Vector3(velocity.x, 0, velocity.z).normalized() if Vector2(velocity.x, velocity.z).length() > 0.5 else -transform.basis.z)
				shake = maxf(shake, 1.4)
				land_dip = maxf(land_dip, 0.18)
				Sfx.play_ui("slide", -1.0, 0.1)
		elif not sliding and not is_on_floor() and crouch_pressed and _mantle_t < 0.0 \
				and (_momentum_t > 0.0 or horiz.length() > SPRINT_SPEED * 0.85) and (stamina >= DIVE_COST * 0.5 or adrenaline > 0.0):
			diving = true
			bark("dive")
			var fwd := horiz.normalized() if horiz.length() > 0.5 else -transform.basis.z
			var spd := maxf(horiz.length() * 1.2, DIVE_SPEED)
			velocity.x = fwd.x * spd
			velocity.z = fwd.z * spd
			velocity.y = maxf(velocity.y, 3.2)
			_slide_buffer = 0.0
			_spend_stamina(DIVE_COST)
			Sfx.play_ui("slide", -3.0, 0.15)
			shake = maxf(shake, 0.8)
		if sliding:
			_slide_t -= delta
			_slide_speed = move_toward(_slide_speed, 0.0, SLIDE_DECEL * delta)
			if wish != Vector3.ZERO:
				_slide_dir = _slide_dir.slerp(wish, minf(delta * 2.5, 1.0)).normalized() # steer a little
			velocity.x = _slide_dir.x * _slide_speed
			velocity.z = _slide_dir.z * _slide_speed
			_air_t = 0.0 if is_on_floor() else _air_t + delta
			if can_act and Input.is_action_just_pressed("jump") and _air_t < 0.25:
				# Slide-jump cancel: free, and boosts the slide's speed into the air.
				_end_slide(false)
				velocity.y = JUMP_VELOCITY
				velocity.x *= 1.15
				velocity.z *= 1.15
				_momentum_t = 0.8
			elif crouch_pressed or (can_act and Input.is_action_just_pressed("sprint")):
				# Slide cancel: stand straight up, carrying the speed. Cancelling
				# early (in the first half) hands back part of the slide's cost.
				if _slide_t > SLIDE_TIME * 0.5:
					stamina = minf(MAX_STAMINA, stamina + SLIDE_COST * 0.4)
				_end_slide(false)
				_momentum_t = 0.7
			elif _slide_t <= 0.0 or _slide_speed < 3.0 or _air_t > 0.35:
				_end_slide(crouch_held)
		else:
			# Start a slide: crouch while moving at a run (walking pace is enough).
			# Pressing crouch just before landing also counts (input buffer).
			if crouch_pressed and not is_on_floor():
				_slide_buffer = 0.3
			_slide_buffer -= delta
			var slide_now := is_on_floor() and (crouch_pressed or (_slide_buffer > 0.0 and crouch_held))
			if slide_now and horiz.length() > SLIDE_MIN_SPEED and _slide_cd <= 0.0 and (stamina >= _slide_cost() * 0.5 or adrenaline > 0.0):
				_slide_buffer = 0.0
				_start_slide(horiz.normalized())
			else:
				if crouch_held:
					crouched = true
					# Keep holding crouch (not sprinting) to drop prone.
					_prone_hold += delta
					if _prone_hold > 0.45 and is_on_floor() and not prone and horiz.length() < SPRINT_SPEED * 0.8:
						prone = true
						Sfx.play_ui("cloth", -4.0, 0.1)
						land_dip = maxf(land_dip, 0.06)
				else:
					_prone_hold = 0.0
					if prone:
						prone = false # release crouch: up to a crouch first
					elif crouched and _can_stand():
						crouched = false
				var wants_sprint := can_act and Input.is_action_pressed("sprint") and input.y < -0.1
				sprinting = wants_sprint and not aiming and not crouched and not exhausted and heal_progress <= 0.0 and _sprint_block <= 0.0
				# Tactical sprint: double-tap sprint while moving forward.
				_sprint_tap += delta
				_tac_cd -= delta
				if can_act and Input.is_action_just_pressed("sprint"):
					if _sprint_tap < 0.3 and _tac_cd <= 0.0 and input.y < -0.1 and (stamina > 20.0 or perks.has("marathon")):
						_tac_t = TAC_SPRINT_TIME * (1.4 if perks.has("marathon") else 1.0)
						_tac_cd = 5.0
						Sfx.play_ui("cloth", -8.0, 0.1)
					_sprint_tap = 0.0
				if not sprinting:
					_tac_t = 0.0
				_tac_t -= delta
				target_speed = WALK_SPEED
				if sprinting:
					target_speed = SPRINT_SPEED
					if _tac_t > 0.0:
						target_speed = TAC_SPRINT_SPEED * (1.05 if perks.has("marathon") else 1.0)
				elif prone:
					target_speed = PRONE_SPEED
				elif crouched:
					target_speed = CROUCH_SPEED
				if aiming:
					target_speed *= ADS_SPEED_MULT
				target_speed *= float(w.get("weight", 1.0)) # a heavy rifle slows you down
				if heal_progress > 0.0:
					target_speed *= 0.35
				if exhausted:
					target_speed *= 0.85 # winded: a little slower until you get your breath back
				target_speed *= (1.05 if spec == "jetstriker" else 1.0)
				target_speed *= serum_mult("adrenal") * (1.15 if perks.has("swiftness") else 1.0) * (1.1 if perks.has("lightweight") else 1.0)
				if level.chapter.has("flood") and global_position.y < float(level.chapter["flood"]) - 0.1:
					target_speed *= 0.82 # wading through the flood
				var accel := 12.0 if is_on_floor() else 4.0 # a bit more air control
				if _momentum_t > 0.0 and horiz.length() > target_speed:
					accel = 2.0 # keep slide-cancel momentum for a moment
				if _on_ladder:
					wish = Vector3.ZERO # on a ladder W/S climb; you don't walk
				velocity.x = lerpf(velocity.x, wish.x * target_speed, accel * delta)
				velocity.z = lerpf(velocity.z, wish.z * target_speed, accel * delta)
				# Jumping forgives a late press (coyote time after leaving a ledge)
				# and an early one (buffered until you land).
				if is_on_floor():
					_coyote = COYOTE_TIME
				else:
					_coyote -= delta
				_jump_buf -= delta
				if can_act and Input.is_action_just_pressed("jump"):
					_jump_buf = JUMP_BUFFER
					if _try_mantle():
						_jump_buf = 0.0
				if prone and _jump_buf > 0.0:
					prone = false # jump from prone: just get up
					_prone_hold = -10.0
					_jump_buf = 0.0
				if _jump_buf > 0.0 and _coyote > 0.0 and _mantle_t < 0.0:
					_jump_buf = 0.0
					_coyote = 0.0
					if crouched and _can_stand():
						crouched = false
					velocity.y = JUMP_VELOCITY
					_spend_stamina(JUMP_COST)
				elif not is_on_floor() and can_act and Input.is_action_pressed("jump") and velocity.y < 1.5 and _mantle_t < 0.0:
					_try_mantle() # hold jump into a ledge to climb it
	if prone and (sliding or diving or not is_on_floor() or downed or driving or _seat_k >= 0 or ice_climbing):
		prone = false
	_update_stamina(delta, sprinting)
	_update_collision_height(delta)
	if _seat_k >= 0 and level.truck and is_instance_valid(level.truck):
		# A passenger: sat in the seat, free to look round and shoot.
		crouched = true
		sliding = false
		velocity = Vector3.ZERO
		_fall_speed = 0.0
		global_position = level.truck.seat_point(_seat_k)
		_follow_ride_yaw(level.truck)
		if can_act and Input.is_action_just_pressed("jump"):
			level.truck.request_leave_seat.rpc_id(1)
	elif _mantle_t >= 0.0:
		_mantle_tick(delta)
	else:
		if not is_on_floor():
			_fall_speed = maxf(_fall_speed, -velocity.y)
		_step_up(delta)
		move_and_slide()
		if is_on_floor() and not _was_floor:
			land_dip = clampf(_fall_speed / 14.0, 0.0, 1.0) * 0.12
			if _fall_speed > 6.0:
				Sfx.play_ui("footstep", -12.0, 0.1)
			# Fall damage: a hard landing from more than ~5.5 m hurts; 20 m+ puts you down.
			if _fall_speed > FALL_SAFE and not diving and _ability_tp == false:
				var fd := (_fall_speed - FALL_SAFE) * 9.0
				land_dip = 0.3
				shake = maxf(shake, 2.0)
				Sfx.play_ui("hurt", -2.0)
				_take_damage(fd)
			_fall_speed = 0.0
		_was_floor = is_on_floor()
	land_dip = move_toward(land_dip, 0.0, delta * 0.6)
	move_speed = Vector2(velocity.x, velocity.z).length()

	var target_eye := EYE_HEIGHT
	if downed:
		target_eye = DOWNED_EYE_HEIGHT
	elif diving or (sliding and _dive_land):
		target_eye = SLIDE_EYE - 0.3 # flat out, nose to the floor
	elif sliding:
		target_eye = SLIDE_EYE
	elif prone:
		target_eye = PRONE_EYE
	elif crouched:
		target_eye = CROUCH_EYE
	head.position.y = lerpf(head.position.y, target_eye - land_dip, delta * 10.0)

	# Footsteps
	if is_on_floor() and move_speed > 1.0 and not sliding:
		footstep_t += delta * move_speed
		if footstep_t > 2.2:
			footstep_t = 0.0
			Sfx.play_ui("footstep", -26.0 if crouched else -20.0, 0.15)

	# --- weapons
	var can_fight := can_act and heal_progress <= 0.0
	var wants_aim := can_fight and (Input.is_action_pressed("aim") or Game.cmd.has("dev_aim")) and not sliding and not downed
	# Bolt-action: after the shot you come off the scope to work the bolt,
	# then (still holding aim) go straight back in.
	if bolt_t > 0.0:
		bolt_t -= delta
	var bolting := bolt_t > 0.0 and bolt_t < 0.95
	aiming = wants_aim and float(w.get("ads_fov", 0.0)) > 0.0 and reload_left <= 0.0 and not bolting
	if reload_left > 0.0:
		reload_left -= delta
		if reload_left <= 0.0:
			_finish_reload()
	fx_state = 0
	if can_act:
		if Input.is_action_just_pressed("weapon_primary") and not downed:
			switch_slot(0)
		if Input.is_action_just_pressed("weapon_primary2") and not downed:
			switch_slot(3)
		if Input.is_action_just_pressed("weapon_primary3") and not downed:
			switch_slot(4)
		if Input.is_action_just_pressed("weapon_secondary"):
			switch_slot(1)
		if Input.is_action_just_pressed("weapon_special") and not downed:
			switch_slot(2)
		if Input.is_action_just_pressed("reload"):
			start_reload()
		if Input.is_action_just_pressed("melee") and not downed:
			_melee()
		if Input.is_action_just_pressed("infrared"):
			toggle_infrared()
		if Input.is_action_just_pressed("inspect") and not downed:
			view_model.inspect()
		if Input.is_action_just_pressed("flashlight"):
			flashlight_on = not flashlight_on
			Sfx.play_ui("ui_click", -4.0)
		if Input.is_action_just_pressed("camera_toggle"):
			third_person = not third_person
		_build_cooldown -= delta
		if Input.is_action_just_pressed("barricade") and not downed:
			_build_barricade()
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if can_fight and captured:
		match String(w.get("kind", "gun")):
			"gun":
				var trigger := Input.is_action_pressed("shoot") if w["auto"] else Input.is_action_just_pressed("shoot")
				if trigger and fire_cooldown <= 0.0 and reload_left <= 0.0:
					_fire()
			"beam":
				if Input.is_action_pressed("shoot"):
					_beam_tick(delta, w)
			"flame":
				if Input.is_action_pressed("shoot") and reload_left <= 0.0:
					_flame_tick(delta, w)
			"chainsword": # left click: bolts; hold right click: rev the chain and carve
				if wants_aim and reload_left <= 0.0:
					_chainsword_tick(delta, w, true)
				else:
					view_model.set_grinding(false)
					if Input.is_action_pressed("shoot") and fire_cooldown <= 0.0 and reload_left <= 0.0:
						_fire()
			"sawgun": # shoot, or hold right click to rev the blade
				if wants_aim and reload_left <= 0.0:
					_saw_grind(delta, w, float(w["saw_range"]))
				else:
					view_model.set_grinding(false)
					var trig := Input.is_action_pressed("shoot")
					if trig and fire_cooldown <= 0.0 and reload_left <= 0.0:
						_fire()
			"melee":
				_heavy_melee_tick(w)
			"arcblade": # left click cuts, right click throws a slash-wave
				_wave_cd -= delta
				if wants_aim and _wave_cd <= 0.0:
					_wave_cd = float(w["wave_cd"])
					_arc_wave(w)
				elif not wants_aim:
					_heavy_melee_tick(w)
			"charge":
				_charge_tick(delta, w)
			"rocket":
				if Input.is_action_just_pressed("shoot") and fire_cooldown <= 0.0 and reload_left <= 0.0:
					_fire_rocket(w)
			"launcher":
				if wants_aim:
					_saw_tick(delta, w)
				elif Input.is_action_just_pressed("shoot") and fire_cooldown <= 0.0:
					_fire_launcher(w)
			"sword":
				_sword_tick(delta, w)
			"wonder":
				if Input.is_action_just_pressed("shoot") and fire_cooldown <= 0.0:
					_fire_wonder(w)
	elif charge > 0.0:
		charge = 0.0
	if fx_state != 1 and _beam and _beam_hold <= 0.0:
		_beam.visible = false
		var tip: OmniLight3D = _beam.get_meta("light")
		tip.visible = false
	view_model.set_flame(fx_state == 2)
	var welding: bool = interact_target != null and is_instance_valid(interact_target) and interact_target.get("action") == "eva_weld" and Input.is_action_pressed("interact")
	if welding or _was_welding:
		view_model.set_welding(welding)
	_was_welding = welding
	view_model.set_sawing(fx_state == 3)
	view_model.set_charge(charge)
	if can_act and Input.is_action_just_pressed("shove") and captured:
		_shove()

	# --- items
	if can_act and not downed:
		_update_items(delta)
	else:
		heal_progress = 0.0

	# --- interaction
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.1
		_find_interact_target()
	_update_interaction(delta, can_act)

	# --- camera & view model
	var wall_dist := _wall_distance()
	view_model.update(delta, move_speed, sprinting, is_on_floor(), wall_dist, aiming, sliding, crouched)
	var ads: float = view_model.ads_amount()
	var sc = w.get("scope", false)
	scoped = (sc is bool and sc or sc is String) and ads > 0.85
	scope_kind = int({"acog": 1, "reddot": 2, "holo": 3}.get(sc, 0)) if sc is String else 0
	if Game.cmd.has("dev_aim") and is_local and Engine.get_process_frames() % 120 == 0:
		print("[aimtest] %s scope=%s scoped=%s kind=%d ads=%.2f vm=%s" % [weapon_id, str(sc), scoped, scope_kind, ads, view_model.visible])
	_update_third_person(delta, w, ads)
	view_model.visible = not dead and not scoped and not _tp_shown and not ice_climbing and not driving and not piloting and scripted_stance < 0
	flashlight.visible = flashlight_on
	var fov := _base_fov() + (4.0 if sprinting else 0.0) + (8.0 if sliding else 0.0)
	var ads_fov: float = float(w.get("ads_fov", 0.0))
	if ads_fov > 0.0:
		fov = lerpf(fov, ads_fov, ads)
	camera.fov = lerpf(camera.fov, fov, minf(delta * 14.0, 1.0))
	var roll := 0.0
	if sliding:
		roll = 0.07
	# Stride: in first person the camera rises and dips with your steps (a
	# hint of sway and roll too) and leans into strafes, so moving has weight.
	# Small, eased in and out, damped while aiming; "Camera bob" turns it off.
	var fp_free := _tp_amount <= 0.0 and not driving and not piloting and not ice_climbing and scripted_stance < 0 and not dead
	var striding := fp_free and is_on_floor() and move_speed > 0.6 and not sliding and not downed
	var bob_want := clampf(move_speed / 7.0, 0.0, 1.35) * (1.0 - ads * 0.85) if (striding and Game.settings.get("camera_bob", true)) else 0.0
	_cam_bob_amp = lerpf(_cam_bob_amp, bob_want, minf(delta * 7.0, 1.0))
	if striding:
		_cam_bob_phase = fmod(_cam_bob_phase + delta * move_speed * 1.45, TAU * 2.0)
	if fp_free:
		var s1 := sin(_cam_bob_phase)
		camera.position = Vector3(s1 * 0.011, -absf(s1) * 0.026 + 0.013, 0.0) * _cam_bob_amp
		var lateral := velocity.dot(global_transform.basis.x)
		var lean_want := -clampf(lateral / 7.0, -1.0, 1.0) * 0.014 * (1.0 - ads * 0.7) if Game.settings.get("camera_bob", true) else 0.0
		_cam_lean = lerpf(_cam_lean, lean_want, minf(delta * 6.0, 1.0))
		roll += _cam_lean + s1 * 0.0035 * _cam_bob_amp
	camera.rotation.z = lerpf(camera.rotation.z, roll, minf(delta * 8.0, 1.0))
	# Shake: a smooth sway (no per-frame random jitter), small and capped.
	var sk := minf(shake, 2.0) * 0.012
	var st := Time.get_ticks_msec() * 0.001
	camera.h_offset = sin(st * 31.0) * sin(st * 7.3) * sk
	camera.v_offset = cos(st * 27.0) * sin(st * 5.1) * sk
	_sync_out()


## Host -> owner: move this survivor (EVA airlock in and out).
@rpc("any_peer", "call_local", "reliable")
func teleport_to(pos: Vector3) -> void:
	if not is_local:
		return
	global_position = pos
	velocity = Vector3.ZERO
	_prev_pos = pos
	_cur_pos = pos


## Carry this survivor from one room to an identical one (the EVA airlock
## booths): the same spot and facing inside it, velocity turned with it, so
## the view doesn't jump at all.
func carry_between(from_xf: Transform3D, to_xf: Transform3D) -> void:
	if not is_local:
		return
	var rel := to_xf * from_xf.affine_inverse()
	global_position = rel * global_position
	rotation.y += rel.basis.get_euler().y
	velocity = rel.basis * velocity
	_prev_pos = global_position
	_cur_pos = global_position
	_sync_out()


func _sync_out() -> void:
	net_position = global_position
	net_yaw = rotation.y
	net_pitch = head.rotation.x


func _wall_distance() -> float:
	var from := head.global_position
	var to := from - head.global_transform.basis.z * 1.2
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return 9.0 if hit.is_empty() else from.distance_to(hit["position"])


# ---------------------------------------------------------------- movement helpers

func _start_slide(dir: Vector3) -> void:
	sliding = true
	crouched = true
	_slide_t = SLIDE_TIME
	_slide_dir = dir
	_slide_speed = minf(SLIDE_MAX_SPEED, maxf(SLIDE_SPEED, Vector2(velocity.x, velocity.z).length() * 1.15))
	if _dive_land:
		_slide_t = SLIDE_TIME * 1.3 # a belly slide out of a dive goes further
	_air_t = 0.0
	if not _dive_land:
		_spend_stamina(_slide_cost())
		_slide_chain += 1
	_since_slide = 0.0
	Sfx.play_ui("slide", -6.0, 0.1)
	shake = maxf(shake, 0.6)


## Back-to-back slides get pricier: 8, 13, 18, 23... so chaining
## slide-cancels is fast but can't go on forever; a short break resets it.
func _slide_cost() -> float:
	return SLIDE_COST + 5.0 * float(_slide_chain) * (0.5 if perks.has("marathon") else 1.0)


func _end_slide(stay_crouched: bool) -> void:
	sliding = false
	_dive_land = false
	_slide_cd = 0.1
	crouched = stay_crouched or not _can_stand()


func _can_stand() -> bool:
	var from := global_position + Vector3.UP * (CROUCH_HEIGHT - 0.05)
	var q := PhysicsRayQueryParameters3D.create(from, global_position + Vector3.UP * (STAND_HEIGHT + 0.05), LAYER_WORLD)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _update_collision_height(delta: float) -> void:
	var h := CROUCH_HEIGHT if (crouched or sliding or downed) else STAND_HEIGHT
	capsule.height = move_toward(capsule.height, h, delta * 6.0)
	collision.position.y = capsule.height * 0.5


func _spend_stamina(amount: float) -> void:
	if adrenaline > 0.0:
		return
	stamina = maxf(0.0, stamina - amount)
	_regen_wait = REGEN_DELAY


func _update_stamina(delta: float, sprinting: bool) -> void:
	if adrenaline > 0.0:
		stamina = MAX_STAMINA
		exhausted = false
		return
	if sprinting and move_speed > 1.0 and not perks.has("marathon"):
		stamina = maxf(0.0, stamina - SPRINT_DRAIN * delta * (0.5 if perks.has("endurance") else 1.0) * (1.6 if _tac_t > 0.0 else 1.0))
		_regen_wait = REGEN_DELAY
	else:
		_regen_wait -= delta
		if _regen_wait <= 0.0:
			stamina = minf(MAX_STAMINA, stamina + STAMINA_REGEN * delta)
	if stamina <= 0.0:
		exhausted = true
	elif exhausted and stamina >= EXHAUSTED_UNTIL:
		exhausted = false
	if exhausted and not _was_exhausted:
		Sfx.play_ui("breath", -6.0, 0.1)
	_was_exhausted = exhausted


# ---------------------------------------------------------------- weapons

func switch_slot(i: int) -> void:
	if i == slot or slots[i] == "" or (downed and i != 1):
		return
	slot = i
	weapon_id = slots[i]
	reload_left = 0.0
	charge = 0.0
	fire_cooldown = 0.35 * (0.55 if perks.has("fast_hands") else 1.0)
	view_model.set_weapon(weapon_id)
	var w := _wstat(weapon_id)
	if String(w["kind"]) in RELOADABLE and ammo[weapon_id][0] <= 0:
		start_reload()


func _cycle_slot(step: int) -> void:
	var at := SLOT_ORDER.find(slot)
	for k in range(1, SLOT_ORDER.size()):
		var i: int = SLOT_ORDER[posmod(at + step * k, SLOT_ORDER.size())]
		if slots[i] != "" and not (downed and i != 1):
			switch_slot(i)
			return


## Take a gun (rack, drop, crate): it goes into a free primary slot, or
## replaces the primary in your hands when all three are full. Taking one you
## already carry refills it. Sidearms replace the sidearm.
## Which slot a picked-up weapon goes into (pure, unit-tested): a sidearm
## replaces the sidearm; a gun you already carry refills in place; otherwise
## the first empty primary slot (up to 3 primaries + the sidearm); with all
## three full, it replaces the primary in your hands (or the first one).
static func target_slot(held: Array, id: String, weapon_slot: int, current: int) -> int:
	if weapon_slot == 1:
		return 1
	if held.has(id):
		return held.find(id)
	for i in PRIMARY_SLOTS:
		if held[i] == "":
			return i
	return current if current in PRIMARY_SLOTS else 0


func take_weapon(id: String) -> void:
	bark("weapon")
	var w := _wstat(id)
	var into := target_slot(slots, id, int(w.get("slot", 0)), slot)
	slots[into] = id
	_save_primaries()
	_fresh_ammo(id)
	slot = -1
	switch_slot(into)
	Sfx.play_ui("reload", -4.0)
	level.hud.show_center("Took the " + Catalog.item_name(id), 1.5)


## Pick up a special weapon (replaces any special you already carry).
func take_special(id: String) -> void:
	slots[2] = id
	_fresh_ammo(id)
	_save_special()
	slot = -1
	switch_slot(2)
	level.hud.show_center(Catalog.item_name(id).to_upper() + "\n" + String(_wstat(id).get("desc", "")), 4.0)


func _save_primaries() -> void:
	Game.loadout["primary"] = slots[0]
	Game.loadout["secondary"] = slots[1]
	Game.loadout["primary2"] = slots[3]
	Game.loadout["primary3"] = slots[4]


func _save_special() -> void:
	Game.loadout["special"] = slots[2]
	Game.loadout["special_ammo"] = ammo[slots[2]].duplicate() if slots[2] != "" else []


func _special_empty() -> void:
	var id: String = slots[2]
	slots[2] = ""
	ammo.erase(id)
	_save_special()
	level.hud.show_center("The %s is spent." % Catalog.item_name(id), 2.0)
	if _beam:
		_beam.visible = false
	slot = -1
	switch_slot(0 if slots[0] != "" else 1)


func start_reload() -> void:
	if ammo.has(weapon_id) and (ammo[weapon_id] as Array)[1] >= 0 and (ammo[weapon_id] as Array)[1] < float(_wstat(weapon_id).get("mag", 1)):
		bark("low_ammo")
	var w := _wstat(weapon_id)
	if String(w["kind"]) not in RELOADABLE or int(w["slot"]) == 2:
		return
	var a: Array = ammo[weapon_id]
	if reload_left > 0.0 or float(a[0]) >= float(w["mag"]) - 0.5 or a[1] == 0:
		return
	charge = 0.0
	reload_left = w["reload"] * (0.6 if perks.has("quickhands") or perks.has("fast_hands") else 1.0) * (0.7 if _overclocked() else 1.0)
	view_model.on_reload(reload_left)
	if is_multiplayer_authority() and randf() < 0.35:
		bark("reload")
	if not view_model.has_part_sounds():
		Sfx.play_ui("reload", -6.0)


func _finish_reload() -> void:
	var w := _wstat(weapon_id)
	var a: Array = ammo[weapon_id]
	var needed: int = int(ceilf(float(w["mag"]) - float(a[0])))
	var take: int = needed if a[1] < 0 else mini(needed, int(a[1]))
	if String(w["kind"]) == "flame":
		a[0] = minf(float(w["mag"]), float(a[0]) + take)
	else:
		a[0] = int(a[0]) + take
	if a[1] >= 0:
		a[1] = int(a[1]) - take


func refill_ammo() -> void:
	for id in ammo.keys():
		var w := _wstat(id)
		if int(w["slot"]) == 2:
			continue # specials can't be refilled
		ammo[id][1] = int(w["reserve"])
		if float(ammo[id][0]) <= 0.0:
			ammo[id][0] = int(w["mag"])
	gl_ammo = LAUNCHER_ROUNDS
	Sfx.play_ui("pickup")


func _fire() -> void:
	var w := _wstat(weapon_id)
	var a: Array = ammo[weapon_id]
	if a[0] <= 0:
		if a[1] != 0:
			start_reload()
		else:
			Sfx.play_ui("dry_fire")
			fire_cooldown = 0.3
		return
	a[0] -= 1
	fire_cooldown = w["rate"] * (0.78 if _overclocked() else 1.0)
	_burst = _burst + 1 if _burst_t > 0.0 else 0
	_burst_t = float(w["rate"]) + 0.12
	_sprint_block = 0.3
	view_model.on_fire()
	if w.get("silenced", false):
		Sfx.play_ui("shot_suppressed", -2.0, 0.06)
	else:
		Sfx.play_ui(w["sound"], 1.0 if not w.get("bolt_action", false) else 9.0, 0.04)
		if weapon_id == "sniper": # the anti-materiel round: a crack and a deep thump
			Sfx.play_ui("explosion", -6.0, 0.05)
			Sfx.play_ui("slam", 0.0, 0.05)
	if float(w.get("kick", 0.0)) > 0.0: # heavy rifle: the whole view slams back
		shake = maxf(shake, float(w["kick"]))
		_recoil_debt += 0.02
	if w.get("bolt_action", false):
		bolt_t = 1.12
		shake = maxf(shake, 1.6)
		if a[0] > 0:
			for st in [[0.32, "bolt_up", -4.0], [0.44, "slide_back", -3.0], [0.66, "slide_fwd", -3.0], [0.78, "bolt_up", -6.0]]:
				get_tree().create_timer(st[0]).timeout.connect(Sfx.play_ui.bind(st[1], st[2], 0.04))
	if weapon_id == "shotgun":
		get_tree().create_timer(0.35).timeout.connect(func(): Sfx.play_ui("pump", -8.0))
	var ads: float = view_model.ads_amount()
	var moving := clampf(move_speed / WALK_SPEED, 0.0, 1.0)
	var spread: float = lerpf(float(w["spread"]), float(w["move_spread"]), moving)
	spread *= lerpf(float(w.get("hip_penalty", 1.0)), 0.25, ads) # aiming down sights tightens the spread
	if _burst == 0 and int(w["pellets"]) == 1:
		spread *= 0.5 # the first shot of a burst goes where you aim
	if perks.has("steady") and ads < 0.5:
		spread *= 0.65
	if crouched and not sliding:
		spread *= 0.7
	if sliding:
		spread *= 1.5
	if downed:
		spread *= 1.5
	var muzzle_pos: Vector3 = view_model.muzzle.global_position if not scoped else camera.global_position - camera.global_transform.basis.y * 0.1
	var ends := []
	var any_head := false
	var any_hit := false
	for i in int(w["pellets"]):
		var r: Array = _fire_ray(w, spread)
		ends.append([r[0], r[1]])
		any_hit = any_hit or r[1]
		any_head = any_head or r[2]
		Fx.tracer(level.fx_root, muzzle_pos, r[0])
	if any_hit:
		level.hud.show_hit(any_head)
		Sfx.play_ui("headshot" if any_head else "hit_flesh", -10.0)
	if float(w.get("blast_radius", 0.0)) > 0.0 and not ends.is_empty():
		# Explosive round: bursts where it lands, catching the ones nearby.
		var bp: Vector3 = ends[0][0]
		if bp.distance_to(camera.global_position) > 3.0 and bp.distance_to(camera.global_position) < float(w["range"]) - 1.0:
			level.request_round_blast.rpc_id(1, bp, float(w["blast_radius"]), float(w["blast_damage"]))
	_remote_shot.rpc(muzzle_pos, ends, weapon_id)
	# Recoil comes AFTER the bullet leaves: the shot goes where you aimed,
	# then the kick throws the view. (Applying it first sent every shot off
	# by the kick: badly so through a scope.)
	var recoil: float = float(w["recoil"]) * lerpf(1.0, 0.55, ads) * (0.8 if crouched else 1.0) * (0.75 if perks.has("steady") else 1.0) * (0.6 if prone else 1.0)
	# Learnable pattern: the kick climbs over the first shots of a burst and
	# drifts right-then-left; a little randomness on top.
	var climb := 1.0 + minf(float(_burst), 8.0) * 0.07
	var kick := recoil * climb
	head.rotation.x = clampf(head.rotation.x + kick, deg_to_rad(-88), deg_to_rad(88))
	_recoil_debt += kick
	rotate_y((sin(float(_burst) * 0.7) * 0.35 + randf_range(-0.15, 0.15)) * recoil)
	shake = maxf(shake, minf(recoil * 6.0, 0.5)) # recoil kicks the aim, barely the camera
	if not w.get("silenced", false): # suppressed shots don't carry: the infected don't hear them
		_make_noise()
	if a[0] <= 0:
		start_reload()


func _make_noise() -> void:
	if noise_cooldown <= 0.0:
		noise_cooldown = 0.5
		level.report_noise.rpc_id(1, global_position)


## One bullet from the centre of the screen, passing through up to `pierce`
## enemies. Returns [end_point, hit_flesh, headshot].
func _fire_ray(w: Dictionary, spread: float) -> Array:
	var cam_basis := camera.global_transform.basis
	var dir := -cam_basis.z
	dir = dir.rotated(cam_basis.x.normalized(), randf_range(-spread, spread))
	dir = dir.rotated(cam_basis.y.normalized(), randf_range(-spread, spread))
	var from := camera.global_position
	var max_range: float = w["range"]
	var to := from + dir * max_range
	var exclude: Array[RID] = [get_rid()]
	var pierce: int = w["pierce"]
	var end := to
	var flesh := false
	var headshot := false
	var space := get_world_3d().direct_space_state
	for i in pierce + 1:
		var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD | LAYER_ZOMBIES | (LAYER_PLAYERS if level.pvp else 0), exclude)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var collider = hit["collider"]
		end = hit["position"]
		if level.pvp and collider != null and collider.has_method("pvp_hit"):
			if collider.dead:
				exclude.append(collider.get_rid())
				continue
			var head_y: float = collider.global_position.y + (collider.head.position.y - 0.2)
			var is_head_p: bool = end.y > head_y
			var dist_p := from.distance_to(end)
			var dmg_p: float = float(w["damage"]) * PvP.DAMAGE_MULT * (PvP.HEADSHOT_MULT if is_head_p else 1.0)
			if dist_p > max_range * 0.5:
				dmg_p *= lerpf(1.0, 0.5, (dist_p - max_range * 0.5) / (max_range * 0.5))
			level.pvp_match.request_damage.rpc_id(1, collider.peer_id, dmg_p, is_head_p, weapon_id)
			Fx.blood(level.fx_root, end, dir)
			flesh = true
			headshot = headshot or is_head_p
			break
		if collider != null and collider.has_method("server_hit"):
			if collider.is_dead():
				exclude.append(collider.get_rid())
				continue
			var is_head: bool = end.y - collider.global_position.y > collider.head_height()
			var dist := from.distance_to(end)
			var dmg: float = w["damage"] * (Catalog.HEADSHOT_MULTIPLIER if is_head else 1.0) * serum_mult("fury") * (1.25 if perks.has("deadeye") else 1.0)
			if dist > max_range * 0.5:
				dmg *= lerpf(1.0, 0.4, (dist - max_range * 0.5) / (max_range * 0.5))
			collider.server_hit.rpc_id(1, dmg, is_head, dir, peer_id)
			Fx.blood(level.fx_root, end, dir)
			flesh = true
			headshot = headshot or is_head
			if is_head:
				Game.stats["headshots"] += 1
			exclude.append(collider.get_rid())
			if i >= pierce - 1:
				break
		else:
			Fx.impact(level.fx_root, end, hit["normal"])
			if collider != null and collider.is_in_group("cars"):
				level.damage_car.rpc_id(1, int(collider.get_meta("car_id", -1)), float(w["damage"]))
			break
	return [end, flesh, headshot]


@rpc("authority", "call_remote", "unreliable")
func _remote_shot(from: Vector3, ends: Array, wid: String) -> void:
	if level.pvp and level.pvp_match:
		level.pvp_match.shot_at[peer_id] = Time.get_ticks_msec()
	var w := _wstat(wid)
	if w.get("silenced", false):
		Sfx.play_3d("shot_suppressed", from, -4.0, 0.06, 30.0)
	else:
		Sfx.play_3d(w["sound"], from, 5.0 if wid != "sniper" else 12.0, 0.06, 160.0 if wid != "sniper" else 320.0)
	_remote_flash = 0.06
	for e in ends:
		Fx.tracer(level.fx_root, from, e[0])
		if e[1]:
			Fx.blood(level.fx_root, e[0], (e[0] - from).normalized())
		else:
			Fx.impact(level.fx_root, e[0], (from - e[0]).normalized())


# ---------------------------------------------------------------- special weapons

## Lumen Lance: a continuous beam that pierces every enemy in a line.
func _beam_tick(delta: float, w: Dictionary) -> void:
	var a: Array = ammo[weapon_id]
	a[0] = maxf(0.0, a[0] - float(w["drain"]) * delta)
	fx_state = 1
	var from := camera.global_position
	var dir := -camera.global_transform.basis.z
	var to := from + dir * float(w["range"])
	var exclude: Array[RID] = [get_rid()]
	var end := to
	var space := get_world_3d().direct_space_state
	for i in int(w["pierce"]):
		var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD | LAYER_ZOMBIES, exclude)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var c = hit["collider"]
		if c != null and c.has_method("server_hit"):
			if not c.is_dead():
				_beam_acc[c] = float(_beam_acc.get(c, 0.0)) + float(w["damage"]) * delta
			exclude.append(c.get_rid())
		else:
			end = hit["position"]
			break
	_draw_beam(_muzzle_pos(), end)
	_special_tick -= delta
	if _special_tick <= 0.0:
		_special_tick = 0.1
		var any := false
		for z in _beam_acc.keys():
			if is_instance_valid(z):
				z.server_hit.rpc_id(1, float(_beam_acc[z]), false, dir, peer_id)
				Fx.blood(level.fx_root, z.global_position + Vector3.UP * 1.2, dir)
				any = true
		_beam_acc.clear()
		if any:
			level.hud.show_hit(false)
		Fx.impact(level.fx_root, end, -dir)
		_make_noise()
	_save_special()
	if a[0] <= 0.0:
		_special_empty()


func _draw_beam(from: Vector3, to: Vector3) -> void:
	if _beam == null:
		_beam = Node3D.new()
		level.fx_root.add_child(_beam)
		var core := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.025
		cyl.bottom_radius = 0.025
		cyl.height = 1.0
		cyl.radial_segments = 8
		core.mesh = cyl
		core.material_override = Mat.glow(Color(0.85, 0.97, 1.0, 1.0), 8.0)
		core.rotation.x = PI / 2.0
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam.add_child(core)
		var outer := MeshInstance3D.new()
		var cyl2 := CylinderMesh.new()
		cyl2.top_radius = 0.09
		cyl2.bottom_radius = 0.09
		cyl2.height = 1.0
		cyl2.radial_segments = 8
		outer.mesh = cyl2
		outer.material_override = Mat.glow(Color(0.2, 0.7, 1.0, 0.35), 4.0)
		outer.rotation.x = PI / 2.0
		outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam.add_child(outer)
		var light := OmniLight3D.new()
		light.light_color = Color(0.4, 0.8, 1.0)
		light.light_energy = 3.0
		light.omni_range = 5.0
		light.name = "Tip"
		level.fx_root.add_child(light)
		_beam.set_meta("light", light)
	var length := from.distance_to(to)
	if length < 0.05:
		return
	_beam.visible = true
	_beam.global_position = (from + to) * 0.5
	_beam.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
	_beam.scale = Vector3(1.0 + randf() * 0.3, 1.0 + randf() * 0.3, length)
	var light: OmniLight3D = _beam.get_meta("light")
	light.global_position = to
	light.visible = true
	set_meta("beam_frame", Engine.get_physics_frames())


## Furnace flamethrower: everything in a cone in front of you catches fire.
func _flame_tick(delta: float, w: Dictionary) -> void:
	var a: Array = ammo[weapon_id]
	a[0] = maxf(0.0, a[0] - float(w["drain"]) * delta)
	fx_state = 2
	_special_tick -= delta
	if _special_tick <= 0.0:
		_special_tick = 0.1
		var forward := -camera.global_transform.basis.z
		var origin := camera.global_position
		for z in get_tree().get_nodes_in_group("zombies"):
			if z.is_dead():
				continue
			var to: Vector3 = z.global_position + Vector3.UP * 1.0 - origin
			if to.length() > float(w["range"]) or forward.dot(to.normalized()) < 0.88:
				continue
			if level.has_line_of_sight(origin, z.global_position + Vector3.UP * 1.0):
				z.server_burn.rpc_id(1, float(w["damage"]) * 0.1, 4.0, peer_id)
		_make_noise()
	if int(w["slot"]) != 2:
		if a[0] <= 0.0:
			start_reload()
		return
	_save_special()
	if a[0] <= 0.0:
		_special_empty()


## Ripsaw: click lobs an explosive shell.
func _fire_wonder(w: Dictionary) -> void:
	var a: Array = ammo[weapon_id]
	if float(a[0]) <= 0.0:
		Sfx.play_ui("dry_fire")
		fire_cooldown = 0.3
		return
	a[0] -= 1
	fire_cooldown = w["rate"]
	view_model.on_fire()
	shake = maxf(shake, 1.0)
	var forward := -camera.global_transform.basis.z
	level.request_wonder.rpc_id(1, String(w["wonder"]), camera.global_position, forward)
	_make_noise()
	_save_special()
	if float(a[0]) <= 0.0:
		get_tree().create_timer(0.6).timeout.connect(func():
			if slots[2] == weapon_id:
				_special_empty())


## Power-ups found on the map last the rest of the chapter.
var perks := {}

func grant_perk(kind: String) -> void:
	bark("powerup")
	perks[kind] = true
	match kind:
		"vitality":
			health = Catalog.MAX_HEALTH + 50.0
		"scavenger":
			refill_ammo()
		"overdrive":
			ability_cd = 0.0
	var names := {"endurance": "ENDURANCE  -  sprint drains half as fast", "quickhands": "QUICK HANDS  -  40% faster reloads",
		"swiftness": "SWIFTNESS  -  +15% move speed", "vitality": "VITALITY  -  +50 health",
		"deadeye": "DEADEYE  -  +25% gun damage", "bulwark": "BULWARK  -  25% less damage taken",
		"scavenger": "SCAVENGER  -  all ammo refilled", "overdrive": "OVERDRIVE  -  class ability recharges twice as fast"}
	level.hud.show_center(String(names.get(kind, kind)), 2.5)
	Sfx.play_ui("pump", 0.0)


func _fire_launcher(w: Dictionary) -> void:
	var a: Array = ammo[weapon_id]
	if a[0] <= 0.0:
		Sfx.play_ui("dry_fire")
		fire_cooldown = 0.3
		return
	a[0] -= 1.0
	fire_cooldown = w["rate"]
	view_model.on_fire()
	Sfx.play_ui("launcher", -2.0, 0.05)
	shake = maxf(shake, 1.2)
	var forward := -camera.global_transform.basis.z
	var origin: Vector3 = view_model.muzzle.global_position
	level.request_throw.rpc_id(1, "shell", origin, forward * 30.0 + Vector3.UP * 1.5)
	_make_noise()
	_save_special()
	if a[0] <= 0.0 and a[1] <= 0.0:
		_special_empty()


## Ripsaw: hold aim to rev the chainsaw and carve anything right in front of you.
func _saw_tick(delta: float, w: Dictionary) -> void:
	var a: Array = ammo[weapon_id]
	if a[1] <= 0.0:
		return
	a[1] = maxf(0.0, a[1] - float(w["saw_drain"]) * delta)
	fx_state = 3
	shake = maxf(shake, 0.25)
	_special_tick -= delta
	if _special_tick <= 0.0:
		_special_tick = 0.1
		var forward := -global_transform.basis.z
		var hit := false
		for z in get_tree().get_nodes_in_group("zombies"):
			if z.is_dead():
				continue
			var to: Vector3 = z.global_position - global_position
			to.y = 0.0
			if to.length() < 2.4 and forward.dot(to.normalized()) > 0.5:
				z.server_hit.rpc_id(1, float(w["saw_damage"]) * 0.1, false, forward, peer_id)
				Fx.blood(level.fx_root, z.global_position + Vector3.UP * 1.1, forward)
				hit = true
		if hit:
			level.hud.show_hit(false)
			shake = maxf(shake, 0.8)
	_save_special()
	if a[0] <= 0.0 and a[1] <= 0.0:
		_special_empty()


## Breaker Blade: hold to charge, release to swing. Charge = damage + knockback.
func _sword_tick(delta: float, w: Dictionary) -> void:
	if Input.is_action_pressed("shoot") and fire_cooldown <= 0.0:
		if charge == 0.0:
			Sfx.play_ui("sword_charge", -6.0, 0.0)
		charge = minf(1.0, charge + delta / float(w["charge_time"]))
	elif charge > 0.0:
		var c := charge
		charge = 0.0
		fire_cooldown = 0.45
		view_model.on_swing()
		Sfx.play_ui("sword_heavy" if c > 0.7 else "sword_swing", -2.0, 0.08)
		_melee_anim(2 if c > 0.7 else 0)
		var dmg := lerpf(float(w["damage"]), float(w["charge_damage"]), c)
		var force := lerpf(float(w["force"]), float(w["charge_force"]), c)
		var forward := -global_transform.basis.z
		var hits := 0
		for z in get_tree().get_nodes_in_group("zombies"):
			if z.is_dead():
				continue
			var to: Vector3 = z.global_position - global_position
			to.y = 0.0
			if to.length() < float(w["range"]) and forward.dot(to.normalized()) > 0.25:
				z.server_knock.rpc_id(1, (to.normalized() + forward).normalized(), force, dmg, peer_id)
				Fx.blood(level.fx_root, z.global_position + Vector3.UP * 1.2, forward)
				_melee_impact(z.global_position + Vector3.UP * 1.2 - forward * 0.3, c > 0.7)
				hits += 1
		if hits > 0:
			level.hud.show_hit(c > 0.9)
			shake = maxf(shake, 1.0 + c * 2.0)
			Sfx.play_ui("hit_flesh", -4.0)
		var a: Array = ammo[weapon_id]
		a[0] -= 1.0
		_save_special()
		if a[0] <= 0.0:
			_special_empty()


func _update_loop_sound() -> void:
	var want := ""
	match fx_state:
		1: want = "laser_loop"
		2: want = "flame_loop"
		3: want = "saw_loop"
	if want == "" and weapon_id in ["chainsword", "sawcarbine"] and not dead:
		want = "saw_idle" # the engine ticks over while you hold it
	if want == "":
		if _loop.playing:
			_loop.stop()
		return
	if _loop.get_meta("sound", "") != want:
		_loop.stream = Sfx.streams[want][0]
		_loop.set_meta("sound", want)
		_loop.play()
	elif not _loop.playing:
		_loop.play()


func _shove() -> void:
	if shove_cooldown > 0.0:
		return
	shove_cooldown = 0.75
	view_model.on_shove()
	Sfx.play_ui("shove", -6.0)
	var forward := -global_transform.basis.z
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var to: Vector3 = z.global_position - global_position
		to.y = 0.0
		if to.length() < 2.4 and forward.dot(to.normalized()) > 0.4:
			z.server_shove.rpc_id(1, to.normalized(), peer_id)


# ---------------------------------------------------------------- items

func _update_items(delta: float) -> void:
	var lo: Dictionary = Game.loadout
	# Trauma kit: hold H.
	if Input.is_action_pressed("use_medkit") and int(lo["medkit"]) > 0 and health < Catalog.MAX_HEALTH:
		heal_progress += delta
		if heal_progress >= HEAL_TIME:
			heal_progress = 0.0
			health = minf(Catalog.MAX_HEALTH, health + (Catalog.MAX_HEALTH - health) * 0.8)
			lo["medkit"] = int(lo["medkit"]) - 1
			Sfx.play_ui("pickup")
	else:
		heal_progress = 0.0
	# Adrenaline shot: press Q.
	if Input.is_action_just_pressed("use_pills") and int(lo["pills"]) > 0:
		health = minf(Catalog.MAX_HEALTH, health + 40.0)
		adrenaline = 6.0
		lo["pills"] = int(lo["pills"]) - 1
		Sfx.play_ui("pickup")
		level.hud.show_center("STIM INJECTED", 1.0)
	# Throwables.
	if throw_cooldown <= 0.0:
		if Input.is_action_just_pressed("throw_grenade") and int(lo["grenade"]) > 0:
			_throw("grenade")
		elif Input.is_action_just_pressed("throw_grenade") and int(lo["molotov"]) > 0:
			_throw("molotov") # out of frags: X throws a firebomb
		elif Input.is_action_just_pressed("throw_molotov") and int(lo["molotov"]) > 0:
			_throw("molotov")
	if Input.is_action_just_pressed("ability") and not downed and not dead:
		use_ability()
	if Input.is_action_just_pressed("launcher") and not downed and not dead:
		_fire_underbarrel(_wstat(weapon_id))


# ---------------------------------------------------------------- class abilities

const Vehicles = preload("res://data/vehicles.gd")
const Classes = preload("res://data/classes.gd")
var spec := "jetstriker" # specialist class (data/classes.gd), synced
var cloaked := false # Wraith cloak active (synced: others render us faint; infected ignore us)
var ability_cd := 0.0
var _cloak_t := 0.0
var _dash_t := 0.0


func ability_info() -> Dictionary:
	return Classes.info(spec)


## Abilities (one key, default F, with a cooldown bar on the HUD):
##  Jetstriker: boot rockets fire and you're flung forward. The camera pulls
##    out to third person for the dash (no shooting or steering meanwhile),
##    then snaps back to first person.
##  Wraith: your body vanishes for 6 s. The infected can't see you, even
##    while you shoot and cut them: they don't attack you.
##  Warden: plant your feet, arms out, and charge for a second while the chest
##    core builds; then a big sphere of lightning bursts out of it and
##    throws everything back.
const DASH_TIME := 0.6
const REPULSE_CHARGE := 1.0
var ability_lock := 0.0 # > 0: an ability owns you (no steering / shooting)
var _ability_tp := false # forced third person while it plays
var _dash_dir := Vector3.ZERO
var _repulse_t := 0.0 # charging
var _chest_glow: MeshInstance3D


func use_ability() -> void:
	if ability_cd > 0.0 or level.cinematic or ability_lock > 0.0 or downed or dead:
		return
	var c := ability_info()
	ability_cd = float(c["cooldown"]) * (0.5 if perks.has("overdrive") else 1.0)
	match spec:
		"jetstriker":
			var look := -camera.global_transform.basis.z
			_dash_dir = Vector3(look.x, 0, look.z).normalized()
			if _dash_dir.length() < 0.1:
				_dash_dir = -transform.basis.z
			velocity = _dash_dir * 19.0 + Vector3.UP * 3.5
			_dash_t = DASH_TIME
			# Holding a melee weapon: the boots become a Rocket Charge, weapon first.
			_charge_strike = _is_melee_weapon()
			_charge_hit.clear()
			if _charge_strike:
				velocity.y = 1.5 # flatter and lower: through them, not over them
				view_model.on_swing()
				Sfx.play_ui("sword_charge", 0.0, 0.05)
				level.hud.show_center("ROCKET CHARGE", 0.8)
			bark("dash")
			ability_lock = DASH_TIME
			_ability_tp = true
			_momentum_t = 1.0
			shake = maxf(shake, 1.2)
			Sfx.play_ui("rocket_fire", -4.0, 0.1)
			level.ability_fx.rpc("dash", global_position, _dash_dir)
		"wraith":
			cloaked = true
			_cloak_t = float(c.get("duration", 6.0))
			Sfx.play_ui("blink", -4.0, 0.1)
			level.ability_fx.rpc("cloak", global_position, Vector3.ZERO)
			level.hud.show_center("CLOAKED - they can't see you", 1.2)
			bark("cloak")
		"warden":
			_repulse_t = REPULSE_CHARGE
			ability_lock = REPULSE_CHARGE + 0.35
			_ability_tp = true
			velocity = Vector3(0, minf(velocity.y, 0.0), 0)
			Sfx.play_ui("charge_up", 0.0, 0.05)
			Sfx.play_ui("blink", -6.0, 0.05)
			level.ability_fx.rpc("charge", global_position, Vector3.ZERO)
			bark("repulse")


func _release_repulse() -> void:
	var r := float(ability_info().get("radius", 7.0))
	var chest := global_position + Vector3.UP * 1.3
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var to: Vector3 = z.global_position - global_position
		if to.length() < r * (1.3 if z.is_boss else 1.0):
			var push := (Vector3(to.x, 0, to.z).normalized() + Vector3.UP * 0.45).normalized()
			z.server_knock.rpc_id(1, push, (20.0 if not z.is_boss else 6.0) * (1.0 - to.length() / (r * 1.3)) + 8.0, 45.0, peer_id)
	if level.pvp:
		for p in level.get_players():
			if p == self or p.dead:
				continue
			var tp: Vector3 = p.global_position - global_position
			if tp.length() < r:
				level.pvp_match.request_damage.rpc_id(1, p.peer_id, 20.0, false, "repulse")
				p.receive_knockback.rpc_id(p.peer_id, Vector3(tp.x, 0, tp.z).normalized() * 14.0 + Vector3.UP * 5.0)
	shake = maxf(shake, 3.0)
	Sfx.play_ui("slam", 2.0, 0.1)
	level.ability_fx.rpc("repulse", chest, Vector3.ZERO)


## Class gear on the body (seen in third person and by other players):
## Jetstriker calf thrusters, a Wraith's hood and half-cape, a Warden's
## shoulder plates and chest core. In first person it's shadow-only like the
## rest of your body, so nothing hangs in front of the camera.
var _gear_spec := ""
var _gear: Array = []
var _thrust_mats: Array = []


func _update_class_gear() -> void:
	if _gear_spec == spec or body == null or not (body is Node3D):
		return
	_gear_spec = spec
	for g in _gear:
		if is_instance_valid(g):
			if body.get("meshes") != null:
				body.meshes.erase(g)
			g.queue_free()
	_gear.clear()
	_thrust_mats.clear()
	_chest_glow = null
	if body.get("external") != null or body.get("head") == null:
		return
	var c: Color = ability_info()["color"]
	var steel := Mat.flat(Color(0.2, 0.21, 0.23), 0.35, 0.85)
	match spec:
		"jetstriker":
			for knee in [body.l_knee, body.r_knee]:
				if knee == null:
					continue
				_gear_box(knee, Vector3(0, -0.22, 0.09), Vector3(0.1, 0.22, 0.08), steel)
				var glow: StandardMaterial3D = Mat.emissive(c, 1.0).duplicate()
				_thrust_mats.append(glow)
				_gear_box(knee, Vector3(0, -0.35, 0.1), Vector3(0.07, 0.03, 0.06), glow)
		"wraith":
			var cloth := Mat.organic(Color(0.12, 0.1, 0.16), 0.6, 0.0, 0.95, 0.0, 901)
			if body.head:
				var hood := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = 0.15
				sm.height = 0.3
				hood.mesh = sm
				hood.material_override = cloth
				hood.position = Vector3(0, 0.08, 0.03)
				hood.scale = Vector3(1.05, 1.0, 1.1)
				body.head.add_child(hood)
				_own_gear(hood)
			if body.spine:
				_gear_box(body.spine, Vector3(0, 0.1, 0.16), Vector3(0.42, 0.6, 0.025), cloth).rotation.x = 0.12
				_gear_box(body.spine, Vector3(0, 0.38, 0.12), Vector3(0.36, 0.03, 0.03), Mat.emissive(c, 2.0))
		"warden":
			for sh in [body.l_shoulder, body.r_shoulder]:
				if sh == null:
					continue
				_gear_box(sh, Vector3(0, 0.05, 0), Vector3(0.2, 0.06, 0.22), steel).rotation.z = 0.15
				_gear_box(sh, Vector3(0, 0.085, 0), Vector3(0.21, 0.012, 0.02), Mat.emissive(c, 2.5))
			if body.spine:
				_gear_box(body.spine, Vector3(0, 0.3, -0.14), Vector3(0.16, 0.16, 0.04), steel)
				_chest_glow = MeshInstance3D.new() # the chest core the pulse comes out of
				var sph := SphereMesh.new()
				sph.radius = 0.055
				sph.height = 0.11
				_chest_glow.mesh = sph
				_chest_glow.material_override = Mat.emissive(c, 4.0)
				_chest_glow.position = Vector3(0, 0.3, -0.17)
				body.spine.add_child(_chest_glow)
				_own_gear(_chest_glow)


func _own_gear(mi: MeshInstance3D) -> void:
	_gear.append(mi)
	if body.get("meshes") != null:
		body.meshes.append(mi) # follows set_shadow_only (first person) and set_layers
	if is_local:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _tp_shown else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


func _gear_box(parent: Node3D, pos: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	_own_gear(mi)
	return mi


func _tick_ability(delta: float) -> void:
	ability_cd = maxf(0.0, ability_cd - delta)
	if ability_lock > 0.0:
		ability_lock -= delta
		if ability_lock <= 0.0:
			_ability_tp = false
	if _dash_t > 0.0:
		_dash_t -= delta
		# Boots burning: hold the dash direction, trail fire.
		velocity.x = _dash_dir.x * 19.0
		velocity.z = _dash_dir.z * 19.0
		if Engine.get_physics_frames() % 2 == 0:
			level.ability_fx.rpc("boost", global_position, _dash_dir)
		if _charge_strike:
			_rocket_charge_tick()
			if _dash_t <= 0.0:
				_rocket_charge_finish()
	if _repulse_t > 0.0:
		_repulse_t -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		shake = maxf(shake, 0.4 + (1.0 - _repulse_t / REPULSE_CHARGE))
		if _repulse_t <= 0.0:
			_release_repulse()
	if cloaked:
		_cloak_t -= delta
		if _cloak_t <= 0.0:
			break_cloak()


func _dev_climb_test() -> void:
	await get_tree().create_timer(4.0).timeout
	if not level.info.has("summit"):
		print("[climbtest] no summit")
		return
	var sxf: Transform3D = level.info["summit"]["xf"]
	for k in 6: # some infected right at the foot
		level.spawn_zombie("husk", sxf * Vector3(randf_range(-4, 4), 0.3, randf_range(4, 9)), true)
	global_position = sxf * Vector3(0, 0.3, 1.5)
	await get_tree().create_timer(1.5).timeout
	start_ice_climb()
	await get_tree().create_timer(1.5).timeout
	print("[climbtest] climbing=%s ready=%s headlamp=%s pos=%s" % [ice_climbing, _climb_ready, _headlamp != null, _climb_pos])
	var hunters := 0
	var lunged := false
	for i in 80:
		if not ice_climbing:
			break
		if _climb_slip <= 0.0 and _ice_mantle_t < 0.0:
			_axe_strike(Vector2(0, -1))
		if not lunged and _climb_pos.y > 5.0:
			stamina = 100.0
			var y0 := _climb_pos.y
			_climb_lunge()
			lunged = true
			await get_tree().create_timer(0.8).timeout
			print("[climbtest] lunge %.1f -> %.1f" % [y0, _climb_pos.y])
		for z in get_tree().get_nodes_in_group("zombies"):
			if not z.is_dead() and z.target == self:
				hunters += 1
		await get_tree().create_timer(0.4).timeout
	await get_tree().create_timer(1.5).timeout
	var lp := sxf.affine_inverse() * global_position
	print("[climbtest] done climbing=%s local=%s on_top=%s hunter_ticks=%d paused=%s" % [ice_climbing, lp.snapped(Vector3.ONE * 0.1), lp.y > level.info["summit"]["h"] - 0.5, hunters, level.director.paused])


func _dev_melee_test() -> void:
	await get_tree().create_timer(5.0).timeout
	for id in ["stormmaul", "emberglaive", "chainsword", "sledge"]:
		take_weapon(id)
		await get_tree().create_timer(0.6).timeout
		var fwd := -global_transform.basis.z
		for k in 4:
			level.spawn_zombie("husk", global_position + fwd * (1.6 + k * 0.4) + global_transform.basis.x * (k - 1.5) * 0.6, true)
		await get_tree().create_timer(0.5).timeout
		var w: Dictionary = Catalog.WEAPONS[id]
		var before := get_tree().get_nodes_in_group("zombies").filter(func(z): return not z.is_dead()).size()
		if id == "chainsword":
			for k in 3:
				fire_cooldown = 0.0
				_fire()
				await get_tree().create_timer(0.25).timeout
			for k in 3:
				fire_cooldown = 0.0
				_chain_swing(w)
				await get_tree().create_timer(0.5).timeout
		else:
			for c in [0, 2, 3]:
				_heavy_melee_hit(w, c, id)
				await get_tree().create_timer(0.3).timeout
		await get_tree().create_timer(1.0).timeout
		var after := get_tree().get_nodes_in_group("zombies").filter(func(z): return not z.is_dead()).size()
		print("[meleetest] %s: alive %d -> %d (ammo %s)" % [id, before, after, str(ammo.get(id, []))])
	# Rocket Charge with the maul.
	take_weapon("stormmaul")
	spec = "jetstriker"
	var fwd2 := -global_transform.basis.z
	for k in 5:
		level.spawn_zombie("husk", global_position + fwd2 * (3.0 + k * 1.5), true)
	await get_tree().create_timer(0.6).timeout
	ability_cd = 0.0
	ability_lock = 0.0
	use_ability()
	print("[meleetest] charge: strike=%s stance=%d" % [_charge_strike, _local_stance()])
	await get_tree().create_timer(1.2).timeout
	print("[meleetest] charge hit %d" % _charge_hit.size())


## Rocket Charge (Jetstriker + any melee weapon): what the dash runs through.
var _charge_strike := false
var _charge_hit: Dictionary = {}

func _is_melee_weapon() -> bool:
	var w: Dictionary = Catalog.WEAPONS.get(weapon_id, {})
	return String(w.get("kind", "")) in ["melee", "chainsword", "arcblade", "sword"]


func _rocket_charge_tick() -> void:
	var w: Dictionary = Catalog.WEAPONS.get(weapon_id, {})
	var dmg: float = float(w.get("swing_damage", w.get("damage", 120.0))) * 2.2
	if Engine.get_physics_frames() % 6 == 0:
		level.ability_fx.rpc("slash3", camera.global_position + _dash_dir * 1.2 - Vector3.UP * 0.3, _dash_dir)
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead() or _charge_hit.has(z.get_instance_id()):
			continue
		var to: Vector3 = z.global_position - global_position
		if absf(to.y) > 2.0:
			continue
		to.y = 0.0
		if to.length() < 2.4 * (1.3 if z.is_boss else 1.0) and _dash_dir.dot(to.normalized()) > 0.2:
			_charge_hit[z.get_instance_id()] = true
			var side := _dash_dir.cross(Vector3.UP) * signf(_dash_dir.cross(Vector3.UP).dot(to) + 0.001)
			var fling := (_dash_dir + side * 0.6 + Vector3.UP * 0.5).normalized()
			z.server_knock.rpc_id(1, fling, 20.0, dmg, peer_id)
			var at: Vector3 = z.global_position + Vector3.UP * 1.2 * z.size_scale()
			Fx.gore(level.fx_root, at, _dash_dir + Vector3.UP * 0.4)
			_melee_impact(at - _dash_dir * 0.3, true)
			view_model.hitstop(0.05)
			view_model.add_gore(0.1)
			level.hud.show_hit(false)
			shake = maxf(shake, 2.2)
	if level.pvp:
		for p in level.get_players():
			if p == self or p.dead or _charge_hit.has(p.get_instance_id()):
				continue
			var tp: Vector3 = p.global_position - global_position
			if absf(tp.y) < 1.6 and Vector2(tp.x, tp.z).length() < 2.2 and _dash_dir.dot(Vector3(tp.x, 0, tp.z).normalized()) > 0.3:
				_charge_hit[p.get_instance_id()] = true
				level.pvp_match.request_damage.rpc_id(1, p.peer_id, dmg * 0.35, false, weapon_id)


## The charge ends in a ground slam that throws back whatever is left round you.
func _rocket_charge_finish() -> void:
	_charge_strike = false
	var at := global_position + _dash_dir * 1.2
	if not level.pvp: # (in PvP the slam would catch you too)
		level.request_round_blast.rpc_id(1, at, 3.5, 90.0)
	level.ability_fx.rpc("melee_heavy", at + Vector3.UP * 0.5, _dash_dir)
	Sfx.play_ui("slam", 4.0)
	shake = maxf(shake, 2.5)


## Everyone, each frame: ability poses and glows on the body.
func _ability_visuals() -> void:
	if is_local: # replicated so other screens play the boost / charge too
		if _dash_t > 0.0:
			fx_state = 6
		elif _repulse_t > 0.0:
			fx_state = 7
	var boosting := _dash_t > 0.0 or (not is_local and fx_state == 6)
	for m in _thrust_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = 8.0 if boosting else 1.0
	var charging := _repulse_t > 0.0 or (not is_local and fx_state == 7)
	if _chest_glow:
		_chest_glow.scale = Vector3.ONE * (1.0 + (2.5 if charging else 0.0) + sin(Time.get_ticks_msec() * 0.04) * (0.4 if charging else 0.0))
	if charging and body is Node3D and body.get("l_shoulder") != null:
		# Feet planted, arms flung out and back, chest open: the pulse pose.
		body.l_shoulder.rotation = Vector3(-0.3, 0.0, 1.35)
		body.r_shoulder.rotation = Vector3(-0.3, 0.0, -1.35)
		if body.l_elbow:
			body.l_elbow.rotation = Vector3(0.0, 0.0, 0.25)
			body.r_elbow.rotation = Vector3(0.0, 0.0, -0.25)
		if body.spine:
			body.spine.rotation.x = -0.18
	# Cloak: the body is gone for everyone (a rare shimmer for others), and
	# in first person your own hands and gun go to an active-camo shimmer.
	if body is Node3D:
		(body as Node3D).visible = not cloaked or (not is_local and Engine.get_physics_frames() % 40 == 0)
	if is_local and view_model and (cloaked or view_model._cloak_on):
		view_model.set_cloak(cloaked)
	if tp_gun and is_instance_valid(tp_gun) and cloaked:
		tp_gun.visible = false # (it comes back through _update_tp_gun / _update_third_person)


## The cloak ends when its time runs out (attacking doesn't break it).
func break_cloak() -> void:
	if cloaked:
		cloaked = false
		_cloak_t = 0.0
		Sfx.play_ui("blink", -8.0, 0.1)
		if level and level.hud and is_local:
			level.hud.show_center("Cloak faded", 0.8)


func _throw(kind: String) -> void:
	Game.loadout[kind] = int(Game.loadout[kind]) - 1
	throw_cooldown = 1.0
	view_model.on_shove()
	Sfx.play_ui("shove", -6.0)
	var forward := -camera.global_transform.basis.z
	var origin := camera.global_position + forward * 0.6
	var vel := forward * 15.0 + Vector3.UP * 3.5 + Vector3(velocity.x, 0, velocity.z)
	level.request_throw.rpc_id(1, kind, origin, vel)


# ---------------------------------------------------------------- interaction

func _find_interact_target() -> void:
	interact_target = null
	interact_prompt = ""
	var forward := -camera.global_transform.basis.z
	var best := 999.0
	if downed:
		if int(Game.loadout["medkit"]) > 0 or int(Game.loadout["pills"]) > 0:
			interact_target = self
			interact_prompt = "Hold E to get yourself up (uses %s)" % ("a combat stim" if int(Game.loadout["pills"]) > 0 else "a trauma kit")
		return
	for p in get_tree().get_nodes_in_group("players"):
		if p != self and p.downed and not p.dead:
			var d := global_position.distance_to(p.global_position)
			if d < 2.2 and d < best:
				best = d
				interact_target = p
				interact_prompt = "Hold E to help %s up" % p.display_name
	if interact_target:
		return
	for it in get_tree().get_nodes_in_group("interactables"):
		if not it.enabled:
			continue
		if it.action == "board" and level.truck and level.truck.is_aboard(self):
			continue
		if it.action == "heli_board" and level.heli and level.heli.is_aboard(self):
			continue
		# Measure from the body, not the camera: in third person the camera
		# is 2.7 m behind the shoulder and objectives right in front of you
		# would be out of reach. Facing uses the view direction, flattened
		# and looser in third person (the camera looks past your shoulder).
		var eye := global_position + Vector3.UP * 1.5
		var to: Vector3 = it.global_position - eye
		var d := to.length()
		if d > it.radius + (0.6 if third_person else 0.0):
			continue
		var flat_to := Vector3(to.x, 0.0, to.z)
		var flat_fwd := Vector3(forward.x, 0.0, forward.z)
		var facing := forward.dot(to.normalized())
		if third_person and flat_to.length() > 0.05 and flat_fwd.length() > 0.05:
			facing = maxf(facing, flat_fwd.normalized().dot(flat_to.normalized()))
		if facing < (0.25 if third_person else 0.4) and d > 1.8:
			continue
		var score := d * (2.0 - facing)
		if score < best:
			best = score
			interact_target = it
			interact_prompt = ("Hold E: " if it.hold_time > 0.0 else "Press E: ") + it.prompt


func _update_interaction(delta: float, can_act: bool) -> void:
	if interact_target == null or not is_instance_valid(interact_target) or not can_act:
		interact_progress = 0.0
		return
	var hold := _interact_hold_time()
	if hold <= 0.0:
		if Input.is_action_just_pressed("interact"):
			_complete_interaction()
		return
	if Input.is_action_pressed("interact"):
		interact_progress += delta
		if interact_target.get("action") == "eva_weld": # the welding torch: sparks and a hiss
			_weld_fx_t -= delta
			if _weld_fx_t <= 0.0:
				_weld_fx_t = 0.07
				var tp: Vector3 = interact_target.global_position + Vector3(randf_range(-0.3, 0.3), -0.35, randf_range(-0.3, 0.3))
				Fx.impact(level.fx_root, tp, Vector3.UP)
				if randf() < 0.3:
					Sfx.play_3d("saw_grind", tp, -10.0, 0.2, 20.0)
		if interact_progress >= hold:
			interact_progress = 0.0
			_complete_interaction()
	else:
		interact_progress = 0.0


func _interact_hold_time() -> float:
	if interact_target == self:
		return SELF_REVIVE_TIME
	if interact_target is CharacterBody3D:
		return REVIVE_TIME
	return interact_target.hold_time


func interact_fraction() -> float:
	if charge > 0.0:
		return charge
	var hold := _interact_hold_time() if interact_target else 0.0
	if hold <= 0.0:
		return heal_progress / HEAL_TIME
	return interact_progress / hold


func _complete_interaction() -> void:
	var t = interact_target
	if t == self:
		var item := "pills" if int(Game.loadout["pills"]) > 0 else "medkit"
		Game.loadout[item] = int(Game.loadout[item]) - 1
		receive_revive()
	elif t is CharacterBody3D:
		t.receive_revive.rpc_id(t.peer_id)
	elif t.local_only:
		match t.action:
			"ammo":
				refill_ammo()
			"weapon":
				take_weapon(t.data["weapon"])
			"ice_climb":
				start_ice_climb()
			"recorder":
				Sfx.play_ui("radio", -4.0)
				Sfx.play_voice(String(t.data["speaker"]), String(t.data["text"]))
				level.hud.show_line(String(t.data["speaker"]), String(t.data["text"]))
			"serum":
				apply_serum(String(t.data["serum"]))
				t.enabled = false
				t.visible = false
			"heli_board":
				if level.heli:
					var ids := Net.players.keys()
					ids.sort()
					global_position = level.heli.seat(maxi(ids.find(peer_id), 0))
					velocity = Vector3.ZERO
			"board":
				if level.truck and level.truck.vehicle != "carrier":
					level.truck.request_seat.rpc_id(1)
				elif level.truck:
					global_position = level.truck.bed_point()
					velocity = Vector3.ZERO
	else:
		level.request_interact.rpc_id(1, t.name)
	interact_target = null


# ---------------------------------------------------------------- health (owner side)

## Serums from the Saint Veyra cache: a temporary power-up injected on the spot.
##   adrenal  +35% move speed      titan  take half damage      fury  +60% damage
const SERUMS := {"adrenal": ["ADRENAL", Color(0.3, 1.0, 0.4)], "titan": ["TITAN", Color(0.3, 0.6, 1.0)], "fury": ["FURY", Color(1.0, 0.25, 0.15)]}
const SERUM_TIME := 60.0
var serum := ""
var serum_left := 0.0

func apply_serum(kind: String) -> void:
	if not SERUMS.has(kind):
		return
	serum = kind
	serum_left = SERUM_TIME
	Sfx.play_ui("pump", 0.0)
	Sfx.play_ui("breath", -2.0)
	level.hud.show_center("%s SERUM  -  %d s" % [SERUMS[kind][0], int(SERUM_TIME)], 2.5)


func serum_mult(kind: String) -> float:
	if serum != kind or serum_left <= 0.0:
		return 1.0
	return {"adrenal": 1.35, "titan": 0.5, "fury": 1.6}[kind]


const Barks = preload("res://data/barks.gd")
var _bark_cd := 0.0

## The survivor says something (owner only); everyone hears it from them.
func bark(kind: String) -> void:
	if not is_multiplayer_authority() or level.cinematic:
		return
	var now := Time.get_ticks_msec() * 0.001
	var urgent := kind in ["down", "dash", "cloak", "repulse", "boards_broken", "boss"]
	if now < _bark_cd and not (urgent and now > _bark_cd - 5.0):
		return
	_bark_cd = now + 7.0
	var body := String(armor_loadout.get("body", "male"))
	var set_lines: Array = Barks.LINES.get(body, Barks.LINES["male"]).get(kind, [])
	if set_lines.is_empty():
		return
	var l: Array = set_lines[randi() % set_lines.size()]
	_bark_play.rpc(String(l[0]), String(l[1]))


@rpc("any_peer", "call_local", "unreliable")
func _bark_play(speaker: String, text: String) -> void:
	# Closed captions: always, recorded or not, for you and anyone nearby.
	var lp = level.local_player if level else null
	if lp and is_instance_valid(lp) and (lp == self or lp.global_position.distance_to(global_position) < 30.0):
		level.hud.show_bark("YOU" if lp == self else display_name, text)
	var st: AudioStream = Sfx.voice_stream(speaker, text)
	if st == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = st
	p.unit_size = 10.0
	p.volume_db = 0.0 if is_multiplayer_authority() else -2.0
	p.bus = Sfx.voice_bus(speaker)
	add_child(p)
	p.position = Vector3(0, 1.6, 0)
	p.play()
	p.finished.connect(p.queue_free)


# ---------------------------------------------------------------- PvP

func _overclocked() -> bool:
	return level != null and level.pvp and level.pvp_match != null and level.pvp_match.overclocked()


## Host -> victim (PvP): someone shot / stabbed / fragged you.
@rpc("any_peer", "call_local", "reliable")
func pvp_hit(amount: float, attacker: int, head_hit: bool, weapon: String) -> void:
	if Net.sender_id() != 1 or dead or not is_local:
		return
	amount *= level.pvp_match.damage_taken_mult()
	_since_hurt = 0.0
	health -= amount
	damage_flash = 1.0
	shake = maxf(shake, 1.2 if not perks.has("toughness") else 0.4)
	if not perks.has("toughness"):
		head.rotation.x = clampf(head.rotation.x + randf_range(0.01, 0.03), deg_to_rad(-88), deg_to_rad(88)) # flinch
	Sfx.play_ui("hurt", -6.0)
	if health <= 0.0:
		health = 0.0
		dead = true
		downed = false
		sliding = false
		reload_left = 0.0
		_pvp_killer = attacker
		_pvp_weapon = weapon
		level.pvp_match.on_local_death(attacker, weapon)
		level.pvp_match.report_death.rpc_id(1, attacker, head_hit, weapon)


## Host -> player (PvP): back in, fresh class loadout, at a safe spawn.
@rpc("any_peer", "call_local", "reliable")
func pvp_respawn(pos: Vector3, yaw: float) -> void:
	if Net.sender_id() != 1 or not is_local:
		return
	Game.pvp_loadout()
	dead = false
	downed = false
	health = 100.0
	stamina = MAX_STAMINA
	exhausted = false
	_since_hurt = 99.0
	_apply_pvp_perks()
	_load_loadout()
	teleport_to(pos)
	rotation.y = yaw
	head.rotation.x = 0.0
	level.pvp_match.on_local_respawn()


func _apply_pvp_perks() -> void:
	perks.clear()
	for k in Game.pvp_class().get("perks", []):
		perks[String(k)] = true
	if view_model:
		view_model.ads_time = 0.11 if perks.has("quickdraw") else 0.18


## Vault or climb onto a ledge in front of you (chest-high walls, crates,
## container tops): a short, smooth lift instead of a jump-and-pray.
func _try_mantle() -> bool:
	if _mantle_t >= 0.0 or crouched or sliding or downed or dead:
		return false
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var space := get_world_3d().direct_space_state
	var base := global_position
	# Something solid right in front at knee-to-chest height...
	var q := PhysicsRayQueryParameters3D.create(base + Vector3.UP * 0.7, base + Vector3.UP * 0.7 + fwd * 0.9, LAYER_WORLD, [get_rid()])
	var wall := space.intersect_ray(q)
	if wall.is_empty():
		q = PhysicsRayQueryParameters3D.create(base + Vector3.UP * 1.4, base + Vector3.UP * 1.4 + fwd * 0.9, LAYER_WORLD, [get_rid()])
		wall = space.intersect_ray(q)
		if wall.is_empty():
			return false
	# ...with a top we can stand on.
	var over: Vector3 = (wall["position"] as Vector3) + fwd * 0.45
	q = PhysicsRayQueryParameters3D.create(Vector3(over.x, base.y + MANTLE_MAX + 0.4, over.z), Vector3(over.x, base.y + 0.3, over.z), LAYER_WORLD, [get_rid()])
	var top := space.intersect_ray(q)
	if top.is_empty():
		return false
	var h: float = (top["position"] as Vector3).y - base.y
	if h < MANTLE_MIN or h > MANTLE_MAX or (top["normal"] as Vector3).y < 0.7:
		return false
	# Room to stand up there?
	var shape := SphereShape3D.new()
	shape.radius = 0.35
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = shape
	sq.collision_mask = LAYER_WORLD
	sq.transform = Transform3D(Basis(), (top["position"] as Vector3) + Vector3.UP * 1.0)
	if not space.intersect_shape(sq, 1).is_empty():
		return false
	_mantle_from = global_position
	_mantle_to = (top["position"] as Vector3) + Vector3.UP * 0.05
	_mantle_t = 0.0
	velocity = Vector3.ZERO
	Sfx.play_ui("cloth", -4.0, 0.1)
	shake = maxf(shake, 0.6)
	return true


## Walk straight over small lips (kerbs, debris, door sills, ramp seams)
## instead of stopping dead: if moving would hit something, try the same
## move from STEP_HEIGHT higher and, if that's clear, drop onto the top.
const STEP_HEIGHT := 0.35
func _step_up(delta: float) -> void:
	if not is_on_floor() or velocity.y > 0.5:
		return
	var motion := Vector3(velocity.x, 0, velocity.z) * delta
	if motion.length() < 0.001:
		return
	var xf := global_transform
	if not test_move(xf, motion):
		return
	var up := Vector3.UP * STEP_HEIGHT
	if test_move(xf, up):
		return
	var raised := xf.translated(up)
	var ahead := motion.normalized() * maxf(motion.length(), 0.08)
	if test_move(raised, ahead):
		return # a real wall, not a step
	var col := KinematicCollision3D.new()
	var moved := raised.translated(ahead)
	if test_move(moved, -up * 1.05, col):
		if col.get_normal().y < 0.7:
			return # landing on a slope too steep to stand on
		var drop := col.get_travel()
		var new_pos := moved.origin + drop
		if new_pos.y - xf.origin.y > 0.03:
			global_position = Vector3(xf.origin.x, new_pos.y + 0.01, xf.origin.z)
			land_dip = maxf(land_dip, 0.03) # a small dip so the step is felt, not jarring


func _mantle_tick(delta: float) -> void:
	var dur := 0.32 if (_mantle_to.y - _mantle_from.y) < 1.2 else 0.5
	_mantle_t += delta / dur
	var t := clampf(_mantle_t, 0.0, 1.0)
	# Up first, then over the lip.
	var up := smoothstep(0.0, 0.7, t)
	var over := smoothstep(0.35, 1.0, t)
	global_position = Vector3(lerpf(_mantle_from.x, _mantle_to.x, over), lerpf(_mantle_from.y, _mantle_to.y + 0.15, up) - 0.15 * over, lerpf(_mantle_from.z, _mantle_to.z, over))
	velocity = Vector3.ZERO
	if t >= 1.0:
		_mantle_t = -1.0
		global_position = _mantle_to
		var fwd := -global_transform.basis.z
		velocity = Vector3(fwd.x, 0, fwd.z) * 3.0 # keep moving
		_was_floor = true


@rpc("any_peer", "call_local", "reliable")
func receive_damage(amount: float) -> void:
	if Net.sender_id() != 1:
		return
	_take_damage(amount)


func _take_damage(amount: float) -> void:
	if dead or (level and level.cinematic) or Game.cmd.has("god"): # --god: dev flag, take no damage
		return
	if downed:
		health -= amount
		if health <= 0.0:
			_die()
		return
	if armor:
		amount *= 0.75
	amount *= serum_mult("titan") * Game.difficulty_value("player_damage")
	if spec == "warden":
		amount *= 0.85 # Warden passive: plated
	if perks.has("bulwark"):
		amount *= 0.75
	add_grime(amount * 0.002)
	_since_hurt = 0.0
	health -= amount
	damage_flash = 1.0
	shake = maxf(shake, 1.5)
	if randf() < 0.4:
		Sfx.play_ui("hurt", -4.0)
	if health < 35.0:
		bark("hurt")
	if health <= 0.0:
		_go_down()


@rpc("any_peer", "call_local", "reliable")
func receive_revive() -> void:
	if not downed or dead:
		return
	downed = false
	health = 30.0
	Sfx.play_ui("pickup")


@rpc("any_peer", "call_local", "reliable")
func receive_knockback(impulse: Vector3) -> void:
	if Net.sender_id() != 1:
		return
	if sliding:
		_end_slide(false)
	velocity += impulse
	shake = maxf(shake, 4.0)


func receive_gas(seconds: float) -> void:
	gas_time = maxf(gas_time, seconds)


## A jump scare happened near you (local effect only).
func scare(strength: float) -> void:
	scare_flash = maxf(scare_flash, strength)
	shake = maxf(shake, 4.0 * strength)
	head.rotation.x = clampf(head.rotation.x + 0.06 * strength, deg_to_rad(-88), deg_to_rad(88))


func _go_down() -> void:
	bark("down")
	downs += 1
	Game.stats["downs"] += 1
	if downs > MAX_DOWNS:
		_die()
		return
	downed = true
	sliding = false
	health = 100.0 # this becomes the bleed-out timer
	armor = false
	Game.loadout["armor"] = false
	heal_progress = 0.0
	charge = 0.0
	if slots[1] != "":
		slot = -1 # force switch_slot to run
		switch_slot(1)
	level.hud.show_center("You're down! Wait for help... or use a combat stim / trauma kit", 4.0)


## Out of bounds: past the edge of the map, or fallen below it. You get
## 5 seconds (a countdown on screen) to get back, then you die.
const OOB_GRACE := 5.0
var _oob_t := -1.0

func is_out_of_bounds() -> bool:
	if level == null or not level.info.has("bounds"):
		return false
	var b: AABB = level.info["bounds"]
	if b.size == Vector3.ZERO:
		return false
	var p := global_position
	if p.y < b.position.y - 6.0:
		return true # fell under the world
	if level.info.has("crevasse"): # down in the crevasse: no climbing out of that
		var cv: Dictionary = level.info["crevasse"]
		if cv.has("xf"):
			var lp: Vector3 = (cv["xf"] as Transform3D).affine_inverse() * p
			if lp.y < -2.5 and absf(lp.z - float(cv["cz"])) < float(cv["gap"]) + 0.6:
				return true
	if p.x < b.position.x or p.x > b.end.x or p.z < b.position.z or p.z > b.end.z:
		return true
	# The box round a winding route has big empty corners: also stay within
	# reach of the route itself (the street plus its buildings either side),
	# unless you're in an area built off it (a cave, a rescue roof...).
	if not level.pvp and level.path.size() > 1 and level.builder and not level.chapter.get("space", false):
		for z in level.info.get("play_zones", []):
			if (z as AABB).grow(1.0).has_point(p):
				return false
		var now := Time.get_ticks_msec()
		if now - _route_check_ms > 250:
			_route_check_ms = now
			var d: float = Builder.progress_of(level.path, p)
			var c: Vector3 = Builder.point_at(level.path, d)
			var lateral := Vector2(p.x - c.x, p.z - c.z).length()
			var limit := float(level.builder.half_width) + float(level.info.get("oob_margin", 45.0))
			_route_out = lateral > limit
			if _route_out and Game.cmd.has("god") and not _route_logged:
				_route_logged = true
				print("[oob] off route: %.1f m from the centre line at %.0f m (limit %.0f)" % [lateral, d, limit])
		return _route_out
	return false


var _route_check_ms := 0
var _route_out := false
var _route_logged := false


func _tick_bounds(delta: float) -> void:
	if dead or piloting or level == null or level.cinematic:
		_oob_t = -1.0
		return
	if not is_out_of_bounds():
		if _oob_t >= 0.0:
			_oob_t = -1.0
			level.hud.show_center("", 0.1)
		return
	if _oob_t < 0.0:
		_oob_t = OOB_GRACE
	var before := ceili(_oob_t)
	_oob_t -= delta
	if ceili(_oob_t) != before or _oob_t == OOB_GRACE - delta:
		level.hud.show_center("OUT OF BOUNDS\nGet back in %d" % maxi(ceili(_oob_t), 0), 1.1)
		Sfx.play_ui("heartbeat", -4.0)
	if _oob_t <= 0.0:
		_oob_t = -1.0
		_oob_death()


func _oob_death() -> void:
	if Game.cmd.has("god"):
		return
	if level.pvp and level.pvp_match:
		health = 0.0
		dead = true
		downed = false
		sliding = false
		reload_left = 0.0
		_pvp_killer = peer_id
		_pvp_weapon = "bounds"
		level.pvp_match.on_local_death(peer_id, "bounds")
		level.pvp_match.report_death.rpc_id(1, peer_id, false, "bounds")
		return
	_die()
	level.hud.show_center("You left the area and the Bloom took you.\nYou'll rejoin at the next shelter.", 5.0)


func _die() -> void:
	dead = true
	downed = false
	health = 0.0
	level.hud.show_center("You died. You'll rejoin at the next shelter.", 5.0)


func is_alive() -> bool:
	return not dead



# ---------------------------------------------------------------- melee, heavy weapons

## G: a quick strike with whatever you're holding. One-shots a husk.
func _melee() -> void:
	if melee_cooldown > 0.0 or heal_progress > 0.0:
		return
	melee_cooldown = 0.55
	if reload_left > 0.0: # a strike interrupts a reload
		reload_left = 0.0
		view_model.cancel_reload()
	charge = 0.0
	view_model.on_melee()
	Sfx.play_ui("sword_swing", -4.0, 0.1)
	_melee_lunge(4.5)
	_melee_anim(3 if randf() < 0.3 else 0)
	var forward := -global_transform.basis.z
	var hits := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var to: Vector3 = z.global_position - global_position
		to.y = 0.0
		if to.length() < MELEE_RANGE * (1.0 + 0.3 * float(z.is_boss)) and forward.dot(to.normalized()) > 0.35:
			z.server_knock.rpc_id(1, (to.normalized() + forward).normalized(), 7.0, MELEE_DAMAGE, peer_id)
			Fx.blood(level.fx_root, z.global_position + Vector3.UP * 1.2, forward)
			_melee_impact(z.global_position + Vector3.UP * 1.25 * z.size_scale() - forward * 0.3, false)
			hits += 1
	if level.pvp:
		for p in level.get_players():
			if p == self or p.dead:
				continue
			var tp: Vector3 = p.global_position - global_position
			if absf(tp.y) < 1.5 and Vector2(tp.x, tp.z).length() < MELEE_RANGE + 0.4 and forward.dot(Vector3(tp.x, 0, tp.z).normalized()) > 0.4:
				level.pvp_match.request_damage.rpc_id(1, p.peer_id, 105.0, false, "melee")
				Fx.blood(level.fx_root, p.global_position + Vector3.UP * 1.3, forward)
				hits += 1
				break
	if hits > 0:
		level.hud.show_hit(false)
		Sfx.play_ui("hit_flesh", -3.0)
		Sfx.play_ui("slam", -10.0, 0.1)
		shake = maxf(shake, 1.8)
		view_model.hitstop(0.06)
	_make_noise()


## Revenant Chainsword: click = heavy cleave, hold right click = rev the chain.
## Revving into something holds it on the teeth: the engine bogs and grinds,
## blood sprays back over you and the blade, and a kill takes it apart.
func _chainsword_tick(delta: float, w: Dictionary, revving: bool) -> void:
	var forward := -global_transform.basis.z
	if revving:
		fx_state = 3
		shake = maxf(shake, 0.3)
		_special_tick -= delta
		_grind_sound_t -= delta
		if _special_tick <= 0.0:
			_special_tick = 0.1
			var hit := false
			for z in get_tree().get_nodes_in_group("zombies"):
				if z.is_dead():
					continue
				var to: Vector3 = z.global_position - global_position
				to.y = 0.0
				if to.length() < float(w.get("swing_range", w["range"])) * (1.3 if z.is_boss else 1.0) and forward.dot(to.normalized()) > 0.45:
					z.server_saw.rpc_id(1, float(w["saw_damage"]) * 0.1, forward, peer_id)
					var contact: Vector3 = z.global_position + Vector3.UP * 1.15 * z.size_scale() - to.normalized() * 0.35
					Fx.gore(level.fx_root, contact, -forward + Vector3.UP * 0.4)
					hit = true
			view_model.set_grinding(hit)
			if hit:
				level.hud.show_hit(false)
				shake = maxf(shake, 1.8)
				view_model.add_gore(0.04)
				if randf() < 0.35:
					level.hud.blood_splat(0.3)
				if _grind_sound_t <= 0.0:
					_grind_sound_t = 0.32
					Sfx.play_ui("saw_grind", -1.0, 0.05)
			_make_noise()
		# The chain's running: it swings in combos on its own while you hold.
		if fire_cooldown <= 0.0:
			_chain_swing(w)
		return
	view_model.set_grinding(false)
	if Input.is_action_pressed("shoot") and fire_cooldown <= 0.0:
		_chain_swing(w)


func _chain_swing(w: Dictionary) -> void:
	view_model.on_swing()
	var combo: int = view_model.swing_index()
	var times: Array = view_model.SWING_TIME
	fire_cooldown = float(times[combo]) * 0.85
	Sfx.play_ui("chainsword_swing", -1.0 if combo < 3 else 1.5, 0.06)
	_melee_anim([0, 1, 2, 0][combo])
	# The blade connects at the cut, not on the click.
	var cut: float = float(view_model.SWINGS[combo][2][0]) * float(times[combo]) * 0.75
	get_tree().create_timer(cut).timeout.connect(_chainsword_hit.bind(w, combo))


## A revving chain blade (the Sawcarbine's, no fuel): everything in a short
## cone in front is held on the teeth and ground up; kills come apart.
func _saw_grind(delta: float, w: Dictionary, reach: float) -> void:
	var forward := -global_transform.basis.z
	fx_state = 3
	shake = maxf(shake, 0.3)
	_special_tick -= delta
	_grind_sound_t -= delta
	if _special_tick > 0.0:
		return
	_special_tick = 0.1
	var hit := false
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var to: Vector3 = z.global_position - global_position
		to.y = 0.0
		if to.length() < reach * (1.3 if z.is_boss else 1.0) and forward.dot(to.normalized()) > 0.55:
			z.server_saw.rpc_id(1, float(w["saw_damage"]) * 0.1, forward, peer_id)
			Fx.gore(level.fx_root, z.global_position + Vector3.UP * 1.15 * z.size_scale() - to.normalized() * 0.35, -forward + Vector3.UP * 0.4)
			hit = true
	if level.pvp:
		for p in level.get_players():
			if p == self or p.dead:
				continue
			var tp: Vector3 = p.global_position - global_position
			if absf(tp.y) < 1.5 and Vector2(tp.x, tp.z).length() < reach and forward.dot(Vector3(tp.x, 0, tp.z).normalized()) > 0.55:
				level.pvp_match.request_damage.rpc_id(1, p.peer_id, 30.0, false, "saw")
				hit = true
	view_model.set_grinding(hit)
	if hit:
		level.hud.show_hit(false)
		shake = maxf(shake, 1.8)
		view_model.add_gore(0.04)
		if randf() < 0.35:
			level.hud.blood_splat(0.3)
		if _grind_sound_t <= 0.0:
			_grind_sound_t = 0.32
			Sfx.play_ui("saw_grind", -1.0, 0.05)
	_make_noise()


var _wave_cd := 0.0


## The Arc Blade's slash-wave: a crescent of hard light flies ~22 m along the
## aim and cuts everything in a 1.8 m-wide lane (host decides the hits).
func _arc_wave(w: Dictionary) -> void:
	view_model.on_swing()
	var fwd := -camera.global_transform.basis.z
	var origin := camera.global_position + fwd * 0.6 + Vector3.DOWN * 0.25
	level.request_arc_wave.rpc_id(1, origin, fwd, float(w["wave_damage"]), float(w["wave_range"]), float(w["wave_width"]), peer_id)
	Sfx.play_ui("sword_swing", 2.0, 0.05)
	Sfx.play_ui("blink", -4.0, 0.1)
	shake = maxf(shake, 1.4)
	fire_cooldown = 0.35
	_make_noise()


## Heavy melee weapons (cleaver, sledge, machete): click to swing a combo.
## Short reach and a narrow arc, but each hit lands hard: hit-stop, a spray of
## gore, a big shove, and a kill can tear them apart (the "gib" chance).
func _heavy_melee_tick(w: Dictionary) -> void:
	if not Input.is_action_pressed("shoot") or fire_cooldown > 0.0:
		return
	view_model.on_swing()
	var combo: int = view_model.swing_index()
	var t: float = float(view_model.SWING_TIME[combo]) * view_model.swing_scale
	fire_cooldown = t * 0.82
	Sfx.play_ui("chainsword_swing" if weapon_id == "sledge" else "sword_swing", -2.0 if combo < 3 else 1.0, 0.08)
	if combo == 0:
		_melee_lunge(3.6)
	_melee_anim([0, 1, 2, 2][combo] if weapon_id == "sledge" else [0, 1, 2, 3][combo])
	var cut: float = float(view_model.SWINGS[combo][2][0]) * t * 0.75
	get_tree().create_timer(cut).timeout.connect(_heavy_melee_hit.bind(w, combo, weapon_id))


var _first_hit_at := Vector3.ZERO

func _heavy_melee_hit(w: Dictionary, combo: int, id: String) -> void:
	if dead or weapon_id != id:
		return
	var forward := -global_transform.basis.z
	var arc: float = [0.5, 0.5, 0.75, 0.4][combo] # narrow: you have to aim a melee weapon
	var mult: float = [1.0, 1.0, 1.3, 1.7][combo]
	var reach := float(w.get("swing_range", w["range"]))
	var hits := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var to: Vector3 = z.global_position - global_position
		to.y = 0.0
		if to.length() < reach * (1.25 if z.is_boss else 1.0) and forward.dot(to.normalized()) > arc:
			var dmg := float(w.get("swing_damage", w["damage"])) * mult
			var dir := (to.normalized() + forward).normalized()
			if randf() < float(w.get("gib", 0.5)) or combo == 3:
				z.server_saw.rpc_id(1, dmg, dir, peer_id) # a kill with this one takes them apart
				z.server_knock.rpc_id(1, dir, float(w["force"]) * mult, 0.0, peer_id)
			else:
				z.server_knock.rpc_id(1, dir, float(w["force"]) * mult, dmg, peer_id)
			var at: Vector3 = z.global_position + Vector3.UP * 1.3 * z.size_scale()
			Fx.gore(level.fx_root, at, -forward + Vector3.UP * 0.6)
			Fx.blood(level.fx_root, at, forward)
			_melee_impact(at - forward * 0.3, id == "sledge" or combo == 3)
			if w.has("burn_damage"): # the Ember Glaive leaves them burning
				z.server_burn.rpc_id(1, float(w["burn_damage"]), float(w["burn_time"]), peer_id)
			if hits == 0:
				_first_hit_at = z.global_position
			hits += 1
	if level.pvp:
		for p in level.get_players():
			if p == self or p.dead:
				continue
			var tp: Vector3 = p.global_position - global_position
			if absf(tp.y) < 1.5 and Vector2(tp.x, tp.z).length() < reach + 0.3 and forward.dot(Vector3(tp.x, 0, tp.z).normalized()) > arc:
				level.pvp_match.request_damage.rpc_id(1, p.peer_id, float(w.get("swing_damage", w["damage"])) * 0.55 * mult, false, id)
				Fx.blood(level.fx_root, p.global_position + Vector3.UP * 1.3, forward)
				hits += 1
	# The Thunder Maul's heavy blows call down a lightning shockwave.
	if hits > 0 and w.has("shock_radius") and combo >= 2 and not level.pvp:
		level.request_round_blast.rpc_id(1, _first_hit_at, float(w["shock_radius"]), float(w["shock_damage"]))
		level.ability_fx.rpc("storm", _first_hit_at, forward)
	if hits > 0:
		level.hud.show_hit(false)
		Sfx.play_ui("hit_flesh", 0.0)
		Sfx.play_ui("slam" if id == "sledge" else "hit_flesh", -6.0, 0.1)
		shake = maxf(shake, (3.0 if id == "sledge" else 2.0) * mult)
		view_model.add_gore(0.14)
		view_model.hitstop(0.07 + 0.03 * combo + (0.05 if id == "sledge" else 0.0))
		level.hud.blood_splat(0.3 + 0.12 * hits)
	_make_noise()


## The moment a greatsword swing connects. Each swing of the combo has its own
## arc; the finisher hits hardest, knocks them flying and shakes the screen.
func _chainsword_hit(w: Dictionary, combo: int) -> void:
	if dead or weapon_id != "chainsword":
		return
	var forward := -global_transform.basis.z
	var arc: float = [0.15, 0.15, 0.55, 0.05][combo] # overhead chop is narrow, sweeps are wide
	var mult: float = [1.0, 1.0, 1.35, 1.8][combo]
	var hits := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var to: Vector3 = z.global_position - global_position
		to.y = 0.0
		if to.length() < float(w.get("swing_range", w["range"])) * (1.3 if z.is_boss else 1.0) and forward.dot(to.normalized()) > arc:
			z.server_knock.rpc_id(1, (to.normalized() + forward).normalized(), float(w["force"]) * mult, float(w.get("swing_damage", w["damage"])) * mult, peer_id)
			Fx.gore(level.fx_root, z.global_position + Vector3.UP * 1.2 * z.size_scale(), -forward + Vector3.UP * 0.5)
			_melee_impact(z.global_position + Vector3.UP * 1.2 * z.size_scale() - forward * 0.3, combo >= 2)
			hits += 1
	if hits > 0:
		level.hud.show_hit(false)
		Sfx.play_ui("hit_flesh", -1.0)
		Sfx.play_ui("saw_grind", -4.0, 0.08)
		shake = maxf(shake, 2.2 * mult)
		view_model.add_gore(0.12)
		view_model.hitstop(0.05 + 0.04 * combo)
		level.hud.blood_splat(0.25 + 0.1 * hits)
	_make_noise()


## Helion Charge Laser: hold to charge, release to fire. Damage and piercing grow with charge.
func _charge_tick(delta: float, w: Dictionary) -> void:
	var a: Array = ammo[weapon_id]
	if reload_left > 0.0:
		charge = 0.0
		return
	if Input.is_action_pressed("shoot") and fire_cooldown <= 0.0 and int(a[0]) > 0:
		if charge == 0.0:
			Sfx.play_ui("sword_charge", -4.0, 0.0)
		charge = minf(1.0, charge + delta / float(w["charge_time"]))
		shake = maxf(shake, charge * 0.35)
	elif charge > 0.0:
		_fire_charge(w, maxf(charge, 0.1))
		charge = 0.0
	elif Input.is_action_just_pressed("shoot") and int(a[0]) <= 0:
		if a[1] != 0:
			start_reload()
		else:
			Sfx.play_ui("dry_fire")


func _fire_charge(w: Dictionary, c: float) -> void:
	var a: Array = ammo[weapon_id]
	a[0] = int(a[0]) - 1
	fire_cooldown = 0.35
	view_model.on_fire()
	Sfx.play_ui("orb_fire", 0.0, 0.05)
	if c > 0.9:
		Sfx.play_ui("shot_sniper", -4.0, 0.05)
	var shot := w.duplicate()
	shot["damage"] = lerpf(float(w["damage"]), float(w["charge_damage"]), c * c)
	shot["pierce"] = int(lerpf(1.0, float(w["pierce"]), c))
	var r: Array = _fire_ray(shot, 0.002)
	if r[1]:
		level.hud.show_hit(r[2])
	var from := _muzzle_pos()
	_draw_beam(from, r[0])
	if _beam:
		_beam.scale.x *= 0.5 + c * 2.5
		_beam.scale.y *= 0.5 + c * 2.5
		_beam_hold = 0.12
	head.rotation.x = clampf(head.rotation.x + 0.015 + c * 0.05, deg_to_rad(-88), deg_to_rad(88))
	shake = maxf(shake, 1.0 + c * 3.0)
	_remote_shot.rpc(from, [[r[0], r[1]]], weapon_id)
	_make_noise()
	if int(a[0]) <= 0:
		start_reload()


## Grimhammer: fire a rocket at whatever the crosshair is on.
func _fire_rocket(w: Dictionary) -> void:
	var a: Array = ammo[weapon_id]
	if int(a[0]) <= 0:
		if a[1] != 0:
			start_reload()
		else:
			Sfx.play_ui("dry_fire")
			fire_cooldown = 0.3
		return
	a[0] = int(a[0]) - 1
	fire_cooldown = float(w["rate"])
	view_model.on_fire()
	Sfx.play_ui("rocket_fire", 0.0, 0.05)
	shake = maxf(shake, 2.5)
	head.rotation.x = clampf(head.rotation.x + 0.06, deg_to_rad(-88), deg_to_rad(88))
	var origin := _muzzle_pos()
	level.request_throw.rpc_id(1, "rocket", origin, _aim_dir(origin) * 42.0)
	_make_noise()
	if int(a[0]) <= 0:
		start_reload()


# ---------------------------------------------------------------- helicopter pilot

func _remote_pilot() -> bool:
	return not is_local and level != null and level.heli != null and level.heli.pilot_id == peer_id


var driving := false
var _seat_k := -1 # passenger seat in one of Rook's cars (-1 = not seated)


## Passengers: the host's seat list (synced on the ride) says where we sit.
func _tick_seat() -> void:
	var t = level.truck if level and level.truck and is_instance_valid(level.truck) else null
	var k: int = t.seat_of(peer_id) if t and is_local and not dead else -1
	if k == _seat_k:
		return
	if k >= 0 and _seat_k < 0:
		add_collision_exception_with(t)
		_last_ride_yaw = t.global_rotation.y
		level.hud.show_center("SEATED - shoot from the window\nSPACE to hop out", 2.5)
	elif k < 0 and _seat_k >= 0 and t:
		remove_collision_exception_with(t)
		global_position = t.exit_point(_seat_k)
		velocity = Vector3.ZERO
		crouched = false
	_seat_k = k

func set_driving(on: bool) -> void:
	if on == driving:
		return
	driving = on
	view_model.visible = not on
	level.hud.set_driving(on)
	crouched = false
	sliding = false
	var t = level.truck if level.truck and is_instance_valid(level.truck) else null
	if on:
		level.hud.show_center("YOU'RE DRIVING\nW gas   S brake / reverse   A / D steer   SPACE handbrake (drift!)\nMouse looks around   %s: cockpit / chase / bonnet view   E hands the wheel back" % _key_name("camera_toggle"), 6.0)
		drive_view = 0
		if t:
			rotation.y = t.global_rotation.y # start looking down the road
			head.rotation.x = -0.08
			_last_ride_yaw = t.global_rotation.y
			add_collision_exception_with(t)
	else:
		camera.position = Vector3.ZERO
		if t:
			t.cockpit.visible = false
			remove_collision_exception_with(t)
			if t.vehicle == "carrier":
				global_position = t.bed_point()
			else: # out of the driver's seat into a passenger seat (if there's one)
				global_position = t.global_transform * Vector3(-t.WIDTH * 0.5 - 0.8, 0.2, 0.0)
				t.request_seat.rpc_id(1)
			velocity = Vector3.ZERO


## Each physics frame at the wheel: sit in the cab, send WASD to the host.
func _drive_physics(_delta: float) -> void:
	var t = level.truck
	if t == null or not is_instance_valid(t):
		set_driving(false)
		return
	velocity = Vector3.ZERO
	move_speed = 0.0
	crouched = t.vehicle != "carrier" # sat low in a car
	global_position = t.driver_seat()
	_follow_ride_yaw(t)
	var v := Vector2.ZERO
	var hb := false
	if _can_act():
		v = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		hb = Input.is_action_pressed("jump")
		if Game.cmd.has("autodrive"): # dev: weave down the road, flicking the handbrake
			var at := Time.get_ticks_msec() * 0.001
			v = Vector2(sin(at * 0.9) * 0.9, -1.0)
			hb = fmod(at, 6.0) < 0.6
			if fmod(at, 3.0) < 0.05:
				print("[autodrive] dist %.0f lat %.1f speed %.1f yaw_off %.2f slip %.1f hp %.0f seats %s gear %d" % [t.dist, t.lat, t.speed, t.yaw_off, t.slip, t.hp, str(t.seat_peers), Vehicles.gear_at(t.veh, t.speed, 1.0)])
		if Input.is_action_just_pressed("interact"):
			level.request_interact.rpc_id(1, "TruckWheel")
		if Input.is_action_just_pressed("camera_toggle"):
			drive_view = (drive_view + 1) % 3
	t.drive_input.rpc_id(1, v, hb)
	t.local_steer = v.x
	_drive_camera(t)
	_sync_out()


## In a moving ride your view turns with it (you look relative to the car).
var _last_ride_yaw := 0.0

func _follow_ride_yaw(t) -> void:
	var y: float = t.global_rotation.y
	rotation.y += wrapf(y - _last_ride_yaw, -PI, PI)
	_last_ride_yaw = y


## The driver's camera: 0 = the cockpit (your eyes in the driver's seat,
## dashboard, wheel and gear lever in front of you), 1 = a chase camera
## behind the ride (the mouse swings it round), 2 = low over the bonnet.
var drive_view := 0

func _key_name(action: String) -> String:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			return OS.get_keycode_string(e.physical_keycode if e.physical_keycode != 0 else e.keycode)
	return action

func _drive_camera(t) -> void:
	view_model.visible = false
	var look := -head.global_transform.basis.z
	var pos: Vector3
	t.cockpit.visible = drive_view == 0
	if drive_view == 0:
		camera.global_position = t.eye_point()
		return
	if drive_view == 2:
		pos = t.global_transform * (Vector3(0.0, 3.3, -1.7) if t.vehicle == "carrier" else Vector3(0.0, float(t.veh.get("body_h", 0.9)) + 0.65, -t.LENGTH * 0.5 + 0.6))
	else:
		var focus: Vector3 = t.global_position + Vector3.UP * 2.4
		pos = focus - look * 11.0 + Vector3.UP * 1.4
		var q := PhysicsRayQueryParameters3D.create(focus, pos, LAYER_WORLD, [get_rid(), t.get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty(): # a wall behind: pull in
			pos = focus.lerp(hit["position"], 0.88)
		pos.y = maxf(pos.y, t.global_position.y + 1.2)
	camera.global_position = pos


## The Ascent's summit: an ice-axe climb up a 16 m frozen face. You holster
## your gun, draw two axes and swing your way up - W climbs (sprint climbs
## faster, eating stamina), A/D traverse. You can't shoot up there, so the
## infected that come up the face after you have to be outclimbed.
var ice_climbing := false
var _climb_xf := Transform3D()
var _climb_h := 16.0
var _climb_pos := Vector2.ZERO # x across the face, y up it
var _climb_swing := 0.0
var _climb_left := true
var _axes: Array = []
var _climb_ready := false

func start_ice_climb() -> void:
	if ice_climbing or downed or dead or not level.info.has("summit"):
		return
	var sm: Dictionary = level.info["summit"]
	_climb_xf = sm["xf"]
	_climb_h = float(sm["h"])
	var local := _climb_xf.affine_inverse() * global_position
	_climb_pos = Vector2(clampf(local.x, -4.0, 4.0), 0.0)
	ice_climbing = true
	_climb_ready = false
	_climb_pull = 0.0
	_climb_slip = 0.0
	_climb_swing = 0.0
	_climb_gust = 3.0
	view_model.visible = false # both hands are on the axes: the gun's slung
	_ice_mantle_t = -1.0
	_headlamp = SpotLight3D.new() # a headlamp: a warm cone on the ice ahead
	_headlamp.light_color = Color(1.0, 0.93, 0.8)
	_headlamp.light_energy = 0.4 # the ice is half a metre from the lens and mirror-shiny: keep the hotspot from blowing out at arm's length
	_headlamp.light_specular = 0.12
	_headlamp.spot_range = 7.0
	_headlamp.spot_angle = 32.0
	_headlamp.spot_angle_attenuation = 1.6
	_headlamp.spot_attenuation = 1.4
	_headlamp.shadow_enabled = false
	camera.add_child(_headlamp)
	if tp_gun and is_instance_valid(tp_gun):
		tp_gun.visible = false
	crouched = false
	sliding = false
	velocity = Vector3.ZERO
	# Face the wall.
	var face := _climb_xf.basis.z
	rotation.y = atan2(face.x, face.z)
	head.rotation.x = 0.35
	# The axes come out of the pack: one, then the other, a ring of steel each.
	for side in [-1.0, 1.0]:
		var axe := _make_axe()
		camera.add_child(axe)
		axe.position = Vector3(side * 0.32, -0.7, -0.35)
		axe.rotation = Vector3(-0.9, 0, side * 0.2)
		_axes.append(axe)
	Sfx.play_ui("melee", -2.0)
	var tw := create_tween()
	for i in 2:
		var a: Node3D = _axes[i]
		var side := -1.0 if i == 0 else 1.0
		tw.tween_property(a, "position", Vector3(side * 0.28, -0.22, -0.45), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(a, "rotation", Vector3(0.25, 0, side * 0.15), 0.35)
		tw.tween_callback(func(): Sfx.play_ui("metal_hit" if Sfx.streams.has("metal_hit") else "melee", -4.0))
		tw.tween_interval(0.15)
	tw.tween_callback(func():
		_climb_ready = true
		level.hud.show_line("MARIGOLD", "Axes out. Nothing's following you up that ice - take it steady. SPACE to lunge for a higher hold when you've got the breath."))


## The axes in the body's hands (what your squad sees, and you in third
## person); the first-person pair on the camera hides when you're in third.
var _hand_axes: Array = []

func _update_hand_axes() -> void:
	var want := ice_climbing and not dead
	if want and _hand_axes.is_empty() and body.r_hand and body.l_hand:
		for hand in [body.l_hand, body.r_hand]:
			var a := _make_axe()
			for m in a.get_children():
				m.layers = 1
			hand.add_child(a)
			a.position = Vector3(0, -0.05, 0)
			a.rotation = Vector3(PI, 0, 0) # pick end beyond the fist, pointing at the ice
			_hand_axes.append(a)
	elif not want and not _hand_axes.is_empty():
		for a in _hand_axes:
			if is_instance_valid(a):
				a.queue_free()
		_hand_axes.clear()
	for a in _axes:
		if is_instance_valid(a):
			a.visible = not _tp_shown


func _make_axe() -> Node3D:
	var axe := Node3D.new()
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.016
	cm.bottom_radius = 0.02
	cm.height = 0.5
	shaft.mesh = cm
	shaft.material_override = Mat.flat(Color(0.1, 0.1, 0.12), 0.5, 0.3)
	axe.add_child(shaft)
	var pick := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.02, 0.05, 0.26)
	pick.mesh = bm
	pick.material_override = Mat.flat(Color(0.75, 0.78, 0.82), 0.25, 0.9)
	pick.position = Vector3(0, 0.25, -0.08)
	pick.rotation.x = 0.25
	axe.add_child(pick)
	var grip := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.024
	gm.bottom_radius = 0.024
	gm.height = 0.14
	grip.mesh = gm
	grip.material_override = Mat.flat(Color(0.9, 0.4, 0.05), 0.7, 0.0)
	grip.position.y = -0.18
	axe.add_child(grip)
	for m in [shaft, pick, grip]:
		m.layers = ViewModel.LAYER
	return axe


func _end_ice_climb(top: bool) -> void:
	ice_climbing = false
	_ice_mantle_t = -1.0
	if _headlamp and is_instance_valid(_headlamp):
		_headlamp.queue_free()
	_headlamp = null
	view_model.visible = not _tp_shown
	if tp_gun and is_instance_valid(tp_gun):
		tp_gun.visible = _tp_shown or not is_local
	for a in _axes:
		if is_instance_valid(a):
			a.queue_free()
	_axes.clear()
	if top: # (the mantle has already carried you over the lip)
		global_position = _climb_xf * Vector3(_climb_pos.x, _climb_h + 0.15, -1.8)
		Sfx.play_ui("land", 0.0)
		shake = maxf(shake, 0.4)
		if level.hud:
			level.hud.show_center("SUMMIT", 1.6)


const CLIMB_OFF := 0.95 # how far off the face you hang (the icefall bulges ~0.9 m)
var _headlamp: SpotLight3D = null
var _ice_mantle_t := -1.0 # >= 0: hauling over the lip
var _ice_mantle_from := Vector3.ZERO

## SPACE on the ice: a lunge. Both axes fly up and bite high, and you haul a
## big move at once; costs a good chunk of stamina.
func _climb_lunge() -> void:
	if stamina < 22.0 or _climb_pos.y >= _climb_h - 2.5:
		if level.hud and stamina < 22.0:
			level.hud.show_center("TOO WINDED TO LUNGE", 0.8)
		return
	_spend_stamina(22.0)
	_climb_pull += 1.6
	_climb_swing = -0.25 # a beat before the next ordinary strike
	camera.fov += 7.0
	shake = maxf(shake, 0.7)
	land_dip = maxf(land_dip, 0.18)
	Sfx.play_ui("melee", -2.0, 0.1)
	Sfx.play_ui("cloth", -4.0, 0.2)
	for i in _axes.size():
		var a: Node3D = _axes[i]
		if not is_instance_valid(a):
			continue
		var sd := -1.0 if i == 0 else 1.0
		var tw := create_tween()
		tw.tween_property(a, "position", Vector3(sd * 0.25, 0.3, -0.6), 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(a, "rotation:x", -0.9, 0.1)
		tw.tween_property(a, "position", Vector3(sd * 0.28, -0.22, -0.45), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(a, "rotation:x", 0.25, 0.35)
		_bite_mark(_climb_xf * Vector3(_climb_pos.x + sd * 0.35, _climb_pos.y + 2.8, CLIMB_OFF - 0.35))
	Fx.burst(level.fx_root, _climb_xf * Vector3(_climb_pos.x, _climb_pos.y + 2.8, CLIMB_OFF - 0.3), Color(0.8, 0.92, 1.0), 30)


## A glowing scar where an axe bit: a little star of cold light that fades.
func _bite_mark(at: Vector3) -> void:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	m.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.5, 0.85, 1.0, 0.9)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	mat.albedo_texture = gt
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	level.fx_root.add_child(m)
	m.global_position = at
	var tw := m.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 5.0).set_delay(1.0)
	tw.tween_callback(m.queue_free)


## Over the lip: hook both axes on the top, haul up in an arc and roll onto
## the plateau (0.8 s), instead of popping up there.
func _start_mantle() -> void:
	if _ice_mantle_t >= 0.0:
		return
	_ice_mantle_t = 0.0
	_ice_mantle_from = global_position
	Sfx.play_ui("melee", -3.0)
	Sfx.play_ui("cloth", -3.0, 0.1)
	shake = maxf(shake, 0.5)


func _tick_mantle(delta: float) -> void:
	_ice_mantle_t += delta / 0.8
	var k := clampf(_ice_mantle_t, 0.0, 1.0)
	var top := _climb_xf * Vector3(_climb_pos.x, _climb_h + 0.15, -1.8)
	var lip := _climb_xf * Vector3(_climb_pos.x, _climb_h + 0.6, 0.3)
	# up to the lip first, then forward over it
	var p := _ice_mantle_from.lerp(lip, minf(k / 0.55, 1.0))
	if k > 0.55:
		p = lip.lerp(top, (k - 0.55) / 0.45)
	global_position = p
	head.rotation.x = lerpf(head.rotation.x, -0.15 if k > 0.55 else 0.25, minf(1.0, delta * 8.0))
	camera.rotation.z = sin(k * PI) * 0.08
	for a in _axes:
		if is_instance_valid(a):
			(a as Node3D).position.y = lerpf((a as Node3D).position.y, -0.6, minf(1.0, delta * 6.0))
	if k >= 1.0:
		camera.rotation.z = 0.0
		_end_ice_climb(true)
	_sync_out()


var _climb_pull := 0.0 # metres still to haul up from the last axe strike
var _climb_slip := 0.0 # > 0: sliding back down after the ice gave way
var _climb_gust := 3.0
var _climb_strikes := 0

## The ice wall: you don't glide up it. Each axe strike bites (W), then you
## haul yourself up half a metre on it, left, right, left. Sprint swings
## faster and burns stamina. Sometimes a placement shears off a plate of ice
## and you slide before the other axe catches. Spindrift pours down on gusts.
func _climb_physics(delta: float) -> void:
	velocity = Vector3.ZERO
	move_speed = 0.0
	if downed or dead:
		_end_ice_climb(false)
		return
	if _ice_mantle_t >= 0.0:
		_tick_mantle(delta)
		return
	var v := Vector2.ZERO
	if _can_act() and _climb_ready:
		v = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Input.is_action_just_pressed("jump") and _climb_pos.y < 1.5: # step back off near the bottom
			_end_ice_climb(false)
			return
		if Input.is_action_just_pressed("jump") and _climb_slip <= 0.0:
			_climb_lunge()
	var fast := Input.is_action_pressed("sprint") and stamina > 5.0 and v.y < -0.1
	if fast:
		stamina = maxf(0.0, stamina - 16.0 * delta)
	var swing_every := (0.3 if fast else 0.44) / (1.15 if perks.has("swiftness") else 1.0)
	if _climb_slip > 0.0:
		# Sliding: the axes skitter on the ice, then one bites.
		var d := minf(_climb_slip, delta * 4.5)
		_climb_slip -= d
		_climb_pos.y = maxf(0.0, _climb_pos.y - d)
		shake = maxf(shake, 0.5)
		if _climb_slip <= 0.0:
			Sfx.play_ui("melee", -2.0)
			shake = maxf(shake, 1.2)
			land_dip = maxf(land_dip, 0.12)
	elif v.y < -0.1 or absf(v.x) > 0.1:
		_climb_swing += delta
		if _climb_swing >= swing_every:
			_climb_swing = 0.0
			_axe_strike(v)
	# The haul: the body follows the axe that just bit.
	if _climb_pull > 0.0:
		var d2 := minf(_climb_pull, delta * (4.2 if fast else 3.0))
		_climb_pull -= d2
		_climb_pos.y = clampf(_climb_pos.y + d2, 0.0, _climb_h)
		land_dip = maxf(land_dip, 0.03)
	_climb_pos.x = clampf(_climb_pos.x + v.x * 0.9 * delta, -4.0, 4.0)
	# Spindrift: every few seconds a gust pours snow down the face.
	_climb_gust -= delta
	if _climb_gust <= 0.0:
		_climb_gust = randf_range(3.5, 7.0)
		var above := _climb_xf * Vector3(_climb_pos.x + randf_range(-1.0, 1.0), _climb_pos.y + 4.0, CLIMB_OFF + 0.3)
		Fx.burst(level.fx_root, above, Color(0.92, 0.96, 1.0), 40)
		Fx.burst(level.fx_root, above + Vector3.DOWN * 2.0, Color(0.92, 0.96, 1.0), 30)
		Sfx.play_ui("cloth", -6.0, 0.2) # the gust tugging at your jacket
		shake = maxf(shake, 0.25)
	global_position = _climb_xf * Vector3(_climb_pos.x, _climb_pos.y, CLIMB_OFF)
	var face := _climb_xf.basis.z # stay square to the ice (look up and down freely)
	rotation.y = lerp_angle(rotation.y, atan2(face.x, face.z), minf(1.0, delta * 10.0))
	# A lean into whichever axe holds you.
	camera.rotation.z = lerpf(camera.rotation.z, (0.05 if _climb_left else -0.05) * (1.0 if _climb_pull > 0.0 else 0.4), minf(1.0, delta * 6.0))
	if _climb_pos.y >= _climb_h - 1.3:
		_start_mantle()
	_sync_out()


func _axe_strike(v: Vector2) -> void:
	_climb_left = not _climb_left
	_climb_strikes += 1
	var side := -1.0 if _climb_left else 1.0
	var a: Node3D = _axes[0 if _climb_left else 1] if _axes.size() == 2 else null
	if a:
		var tw := create_tween()
		tw.tween_property(a, "position", Vector3(side * 0.22, 0.12, -0.62), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(a, "rotation:x", -0.7, 0.07)
		tw.tween_property(a, "position", Vector3(side * 0.28, -0.25, -0.42), 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(a, "rotation:x", 0.3, 0.26)
	var bite := _climb_xf * Vector3(_climb_pos.x + side * 0.3, _climb_pos.y + 2.1, CLIMB_OFF - 0.35)
	Fx.burst(level.fx_root, bite, Color(0.8, 0.92, 1.0), 12)
	Fx.burst(level.fx_root, _climb_xf * Vector3(_climb_pos.x - side * 0.15, _climb_pos.y + 0.1, CLIMB_OFF - 0.35), Color(0.85, 0.93, 1.0), 6) # crampon kick
	_bite_mark(bite)
	Sfx.play_ui("melee", -8.0, 0.15)
	shake = maxf(shake, 0.18)
	camera.fov += 1.5 # a kick on every strike
	head.rotation.x += 0.012
	# Brittle ice: now and then the placement shears (never near the bottom
	# or the lip, and not twice in a row).
	if v.y < -0.1 and _climb_pos.y > 3.0 and _climb_pos.y < _climb_h - 4.0 and _climb_strikes > 6 and randf() < 0.07:
		_climb_strikes = 0
		_climb_pull = 0.0
		_climb_slip = randf_range(0.8, 1.5)
		Sfx.play_ui("glass", 2.0, 0.1)
		Fx.burst(level.fx_root, bite, Color(0.75, 0.9, 1.0), 40)
		_spend_stamina(12.0)
		shake = maxf(shake, 1.6)
		if level.hud:
			level.hud.show_center("THE ICE GAVE WAY", 1.2)
		return
	if v.y < -0.1:
		_climb_pull += 0.55


## Grime: 0 = factory fresh, 1 = caked in mud, ash and blood. It builds up
## over time, with every kill you make and every hit you take (owner decides,
## replicated so your squad sees it too).
var grime := 0.0
var _dirt_mats: Array = []
var _grime_shown := -1.0
const DIRT := Color(0.24, 0.19, 0.14)
const GORE := Color(0.32, 0.04, 0.03)

func add_grime(amount: float) -> void:
	if is_local:
		grime = clampf(grime + amount, 0.0, 1.0)


func _update_dirt(delta: float) -> void:
	if is_local:
		grime = minf(1.0, grime + delta / 540.0) # about nine minutes to fully filthy
	if absf(grime - _grime_shown) < 0.01:
		return
	_grime_shown = grime
	for entry in _dirt_mats:
		var m: StandardMaterial3D = entry[0]
		var base: Color = entry[1]
		var dirty := base.lerp(DIRT, grime * 0.6)
		dirty = dirty.lerp(GORE, clampf(grime - 0.35, 0.0, 1.0) * 0.35) # blood soaks in later
		m.albedo_color = dirty
		m.roughness = lerpf(float(entry[2]), 0.97, grime * 0.8)


## Called by heli.gd when we become the pilot.
func start_piloting(h) -> void:
	piloting = true
	_heli = h
	pilot_yaw = h.current_yaw()
	pilot_pitch = -0.15
	camera.top_level = true # the helicopter places the camera directly
	view_model.visible = false
	crouched = false
	sliding = false
	interact_target = null
	level.hud.show_center("YOU'RE FLYING - follow the green marker", 4.0)
	level.hud.key_hint("MOUSE steer & aim (look down: the nose dips onto it)   W/S fly   A/D strafe   SPACE/C up/down   SHIFT boost   LMB nose gun   RMB missile   T camera   E land & exit", 20.0)


## Called by heli.gd when we leave the seat (or the seat is taken from us).
func stop_piloting() -> void:
	if not piloting:
		return
	piloting = false
	level.hud.key_hint("", 0.0)
	camera.top_level = false
	camera.transform = Transform3D.IDENTITY
	if _heli and is_instance_valid(_heli):
		_heli.set_cockpit_view(false)
		# Step out of the cockpit door - onto solid roof at the helicopter's
		# level, not into a stairwell opening: try each side, then the back.
		var out: Vector3 = _heli.global_transform * Vector3(-2.2, 0.3, -2.4)
		for off in [Vector3(-2.2, 0.3, -2.4), Vector3(2.2, 0.3, -2.4), Vector3(-2.4, 0.3, 0.6), Vector3(2.4, 0.3, 0.6), Vector3(0, 0.3, 3.0)]:
			var spot: Vector3 = _heli.global_transform * off
			var q := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 1.0, spot + Vector3.DOWN * 1.5, LAYER_WORLD, [_heli.get_rid()])
			var g := get_world_3d().direct_space_state.intersect_ray(q)
			if not g.is_empty() and absf((g["position"] as Vector3).y - _heli.global_position.y) < 0.4 and (g["normal"] as Vector3).y > 0.9:
				out = (g["position"] as Vector3) + Vector3.UP * 0.1
				break
		global_position = out
		rotation.y = _heli.current_yaw()
	head.rotation.x = 0.0
	velocity = Vector3.ZERO
	body.set_shadow_only(not _tp_shown)
	_heli = null


## Each physics frame while flying: sit in the seat, read the controls,
## send them to the host, place the camera (cockpit or chase).
func _pilot_physics(delta: float) -> void:
	if _heli == null or not is_instance_valid(_heli):
		stop_piloting()
		return
	velocity = Vector3.ZERO
	move_speed = 0.0
	global_position = _heli.pilot_seat()
	rotation.y = _heli.current_yaw()
	# Keep the view within ~70 degrees of the nose; the helicopter turns to follow it.
	var hy: float = _heli.current_yaw()
	pilot_yaw = hy + clampf(wrapf(pilot_yaw - hy, -PI, PI), -1.2, 1.2)
	if _heli.autopilot: # test robot flying: look where the nose points
		pilot_yaw = hy
		pilot_pitch = -0.25
	var can := _can_act() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var move := Vector3.ZERO
	if can:
		move = Vector3(Input.get_axis("move_left", "move_right"),
			(1.0 if Input.is_action_pressed("jump") else 0.0) - (1.0 if Input.is_action_pressed("crouch") else 0.0),
			Input.get_axis("move_back", "move_forward"))
		if Input.is_action_just_pressed("camera_toggle"):
			third_person = not third_person
		if Input.is_action_just_pressed("flashlight"):
			flashlight_on = not flashlight_on
	body.set_shadow_only(not third_person)
	_heli.set_cockpit_view(not third_person)
	camera.global_transform = _heli.pilot_camera(pilot_yaw, pilot_pitch, third_person)
	camera.fov = lerpf(camera.fov, _base_fov() + 6.0, minf(delta * 8.0, 1.0)) # a little wider in the air
	head.rotation.x = pilot_pitch
	# The nose gun fires at whatever is under the crosshair.
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * 200.0
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD | LAYER_ZOMBIES, [_heli.get_rid(), get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and from.distance_to(hit["position"]) > 6.0:
		to = hit["position"]
	var aim: Vector3 = (to - _heli.nose_point()).normalized()
	pilot_aim_point = to
	_heli.pilot_input.rpc_id(1, move, pilot_yaw, aim, can and Input.is_action_pressed("sprint"), can and Input.is_action_pressed("shoot"))
	if can and Input.is_action_just_pressed("aim"): # right mouse: wing missile at the crosshair
		var maim: Vector3 = (to - _heli.global_transform * Vector3(0, 2.15, -1.0)).normalized()
		_heli.request_missile.rpc_id(1, maim)
	# Height above whatever is below us (for the helmet display).
	var ground_q := PhysicsRayQueryParameters3D.create(_heli.global_position + Vector3.UP * 0.5, _heli.global_position + Vector3.DOWN * 200.0, LAYER_WORLD, [_heli.get_rid()])
	var g := get_world_3d().direct_space_state.intersect_ray(ground_q)
	pilot_alt = 0.0 if g.is_empty() else _heli.global_position.y - (g["position"] as Vector3).y
	# (Speed, altitude, heading and the pad's direction are on the helmet display, heli_hud.gd.)
	if _heli.grounded:
		interact_prompt = "Press E: leave the pilot seat   ·   T: cockpit / chase camera"
		if can and Input.is_action_just_pressed("interact"):
			_heli.request_leave.rpc_id(1)
	else:
		interact_prompt = ""
	flashlight.visible = flashlight_on
	_sync_out()


## B: build a barricade 2 m in front of you, facing the way you look.
func _build_barricade() -> void:
	if _build_cooldown > 0.0:
		return
	if barricade_kits <= 0:
		level.hud.show_center("No barricade kits left", 1.0)
		return
	if not is_on_floor():
		return
	_build_cooldown = 0.6
	barricade_kits -= 1
	var forward := -global_transform.basis.z
	forward.y = 0.0
	level.request_barricade.rpc_id(1, global_position + forward.normalized() * 2.0, rotation.y)
	view_model.on_shove()


## Where the visible gun's muzzle is (first- or third-person model).
func _muzzle_pos() -> Vector3:
	if _tp_shown and tp_gun and tp_gun.muzzle:
		return tp_gun.muzzle.global_position
	return view_model.muzzle.global_position


## Direction from `origin` to whatever is under the crosshair.
func _aim_dir(origin: Vector3) -> Vector3:
	var from := camera.global_position
	var fwd := -camera.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * 200.0, LAYER_WORLD | LAYER_ZOMBIES, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var point: Vector3 = from + fwd * 200.0 if hit.is_empty() else hit["position"]
	var d := point - origin
	return fwd if d.length() < 1.0 else d.normalized()


# ---------------------------------------------------------------- third-person camera (T)

func _update_third_person(delta: float, w: Dictionary, ads: float) -> void:
	# Scoped weapons always aim in first person.
	var want_tp := (third_person or _ability_tp) and not dead and not (str(w.get("scope", false)) != "false" and aiming)
	_tp_amount = move_toward(_tp_amount, 1.0 if want_tp else 0.0, delta * 5.0)
	# In a cutscene the camera is elsewhere: show your whole body (it's in shot).
	var shown: bool = _tp_amount > 0.5 or (level != null and level.cinematic)
	if shown != _tp_shown:
		_tp_shown = shown
		body.set_shadow_only(not shown)
		_update_tp_gun()
	if _tp_shown:
		_update_tp_gun()
	if tp_gun:
		tp_gun.visible = _tp_shown and not dead and not cloaked and not ice_climbing and not driving
		if _tp_shown:
			tp_gun.set_flame(fx_state == 2)
	if _tp_amount <= 0.0:
		camera.position = Vector3.ZERO
		return
	var offset := TP_OFFSET.lerp(TP_AIM_OFFSET, ads) * _tp_amount
	# Pull the camera in if a wall is behind you.
	var from := head.global_position
	var to: Vector3 = head.global_transform * offset
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var frac := maxf(0.0, (from.distance_to(hit["position"]) - 0.25) / maxf(from.distance_to(to), 0.01))
		offset *= frac
	camera.position = camera.position.lerp(offset, minf(delta * 20.0, 1.0))

# ---------------------------------------------------------------- third-person gun

func _update_tp_gun() -> void:
	if weapon_id == tp_gun_id or dead:
		if tp_gun:
			tp_gun.visible = not dead and not ice_climbing and not cloaked and not (is_local and driving) and (not is_local or _tp_shown)
			if tp_gun.flash_light:
				tp_gun.flash_light.visible = _remote_flash > 0.0
		return
	tp_gun_id = weapon_id
	if tp_gun:
		tp_gun.queue_free()
	tp_gun = ViewModel.new()
	tp_gun.display = true
	tp_gun.gun_loadout = armor_loadout
	tp_gun.set_weapon(weapon_id)
	body.spine.add_child(tp_gun)
	tp_gun.position = Vector3(0.1, 0.42, -0.3)
	tp_gun.scale = Vector3.ONE * 1.1


## Dev: --demo turns the local player into a hands-off demo gunner for README
## captures: it turns smoothly to the nearest infected in range and fires.
## --demo_walk also walks forward between targets.
var _demo_t := 0.0
func _dev_demo(delta: float) -> void:
	_demo_t += delta
	var best: Node3D = null
	var bd := 45.0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not is_instance_valid(z) or z.is_dead():
			continue
		var d := global_position.distance_to(z.global_position)
		if d < bd:
			bd = d
			best = z
	var fire := false
	if best:
		var eye := head.global_position
		var dir := (best.global_position + Vector3.UP * 1.1 - eye).normalized()
		var want_yaw := atan2(-dir.x, -dir.z)
		var want_pitch := asin(clampf(dir.y, -1.0, 1.0))
		var k := 1.0 - exp(-7.0 * delta)
		rotation.y = lerp_angle(rotation.y, want_yaw, k)
		head.rotation.x = lerpf(head.rotation.x, want_pitch, k)
		fire = absf(wrapf(rotation.y - want_yaw, -PI, PI)) < 0.12
	elif Game.cmd.has("demo_walk"):
		Input.action_press("move_forward")
	if best and Game.cmd.has("demo_walk"):
		Input.action_release("move_forward")
	# Tap the trigger so semi-automatics fire too.
	if fire and int(_demo_t * 8.0) % 2 == 0:
		Input.action_press("shoot")
	else:
		Input.action_release("shoot")
