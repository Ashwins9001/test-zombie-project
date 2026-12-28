extends CharacterBody3D
## A survivor. Every peer has one Player node per connected player.
##
## Authority: the peer that owns this survivor (peer_id) is its "authority". Only
## the authority reads input, moves it, fires its guns and tracks its health
## and ammo. Other peers just display the replicated state (position, aim,
## health, downed/dead) and play effects when told to via RPC.
##
## Damage flow:   zombie (on host) -> receive_damage.rpc_id(owner) -> owner updates health
## Shooting flow: owner raycasts locally -> zombie.server_hit.rpc_id(1) -> host applies damage

const Catalog = preload("res://data/catalog.gd")
const Humanoid = preload("res://scripts/actors/humanoid.gd")
const ViewModel = preload("res://scripts/weapons/view_model.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")

const WALK_SPEED := 5.2
const SPRINT_SPEED := 7.4
const JUMP_VELOCITY := 5.0
const GRAVITY := 16.0
const EYE_HEIGHT := 1.62
const DOWNED_EYE_HEIGHT := 0.65
const LAYER_WORLD := 1
const LAYER_PLAYERS := 2
const LAYER_ZOMBIES := 4
const REVIVE_TIME := 4.0
const SELF_REVIVE_TIME := 5.0
const HEAL_TIME := 3.0
const BLEED_RATE := 2.0 # downed "health" lost per second
const MAX_DOWNS := 2 # going down a third time kills you
const PIN_ESCAPE_SHOVES := 6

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
var pinned := false
var move_speed := 0.0

# ---- Set at spawn
var peer_id := 1
var display_name := "Survivor"
var look_index := 0
var level = null # the Level node

# ---- Local (owner only)
var is_local := false
var input_enabled := true
var head: Node3D
var camera: Camera3D
var view_model
var body
var flashlight: SpotLight3D
var name_label: Label3D
var tp_gun: Node3D
var tp_gun_id := ""
var ammo := {} # weapon id -> [in magazine, reserve (-1 = unlimited)]
var slots := ["", "pistol"] # [primary, secondary]
var slot := 1
var downs := 0
var armor := false
var fire_cooldown := 0.0
var reload_left := 0.0
var shove_cooldown := 0.0
var throw_cooldown := 0.0
var noise_cooldown := 0.0
var heal_progress := 0.0
var interact_target = null
var interact_progress := 0.0
var interact_prompt := ""
var pin_escape := 0
var footstep_t := 0.0
var shake := 0.0
var gas_time := 0.0
var damage_flash := 0.0
var _scan_t := 0.0
var _remote_flash := 0.0
var _corpse := false


## Called by the level's spawn function before the node enters the tree.
func setup(data: Dictionary, lvl) -> void:
	peer_id = data["peer"]
	name = str(peer_id)
	display_name = data["name"]
	look_index = int(data["look"]) % LOOKS.size()
	position = data["pos"]
	rotation.y = data.get("yaw", 0.0)
	net_position = position
	net_yaw = rotation.y
	level = lvl
	NetUtil.add_synchronizer(self, ["net_position", "net_yaw", "net_pitch", "weapon_id",
		"health", "downed", "dead", "pinned", "move_speed"], 0.0)


func _enter_tree() -> void:
	set_multiplayer_authority(peer_id) # this player's own machine controls it


func _ready() -> void:
	add_to_group("players")
	collision_layer = LAYER_PLAYERS
	collision_mask = LAYER_WORLD | LAYER_ZOMBIES
	floor_max_angle = deg_to_rad(50)
	floor_snap_length = 0.3

	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.8
	cs.shape = capsule
	cs.position.y = 0.9
	add_child(cs)

	head = Node3D.new()
	head.position.y = EYE_HEIGHT
	add_child(head)

	var look: Dictionary = LOOKS[look_index]
	body = Humanoid.new()
	body.build({
		"zombie": false,
		"skin": Mat.organic(look["skin"], 0.15, 0.0, 0.6, 0.0, 10 + look_index),
		"shirt": Mat.organic(look["jacket"], 0.4, 0.05, 0.9, 0.0, 20 + look_index),
		"pants": Mat.organic(look["pants"], 0.35, 0.0, 0.95, 0.0, 30 + look_index),
		"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
		"hair": Mat.organic(look["hair"], 0.3, 0.0, 0.8, 0.0, 40 + look_index),
		"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2),
	})
	add_child(body)

	flashlight = SpotLight3D.new()
	flashlight.light_color = Color(1.0, 0.94, 0.82)
	flashlight.spot_range = 32.0
	flashlight.spot_angle = 26.0
	flashlight.spot_attenuation = 0.9
	flashlight.light_cull_mask = 0xFFFFF & ~ViewModel.LAYER
	head.add_child(flashlight)

	is_local = is_multiplayer_authority()
	if is_local:
		_setup_local()
	else:
		flashlight.light_energy = 2.5
		flashlight.position = Vector3(0.2, -0.2, -0.3)
		name_label = Label3D.new()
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
	camera = Camera3D.new()
	camera.fov = 78.0
	camera.near = 0.02
	camera.far = 400.0
	camera.current = true
	head.add_child(camera)
	flashlight.light_energy = 5.0
	flashlight.shadow_enabled = true
	flashlight.position = Vector3(0.25, -0.2, 0.0)
	body.set_shadow_only(true) # you see your shadow but not your own body
	view_model = ViewModel.new()
	view_model.sleeve_mat = Mat.organic(LOOKS[look_index]["jacket"], 0.4, 0.05, 0.9, 0.0, 20 + look_index)
	camera.add_child(view_model)
	_load_loadout()


func _load_loadout() -> void:
	var lo: Dictionary = Game.loadout
	slots = [lo["primary"], lo["secondary"]]
	armor = lo["armor"]
	ammo.clear()
	for id in slots:
		if id != "":
			var w := Catalog.weapon(id)
			ammo[id] = [int(w["mag"]), int(w["reserve"])]
	slot = 0 if slots[0] != "" else 1
	weapon_id = slots[slot]
	view_model.set_weapon(weapon_id)


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if not is_local or not input_enabled or dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if event.relative.length() > 400.0:
			return # the cursor jump when the mouse is first captured; not a real flick
		var sens: float = 0.0022 * float(Game.settings["mouse_sensitivity"])
		rotate_y(-event.relative.x * sens)
		head.rotate_x(-event.relative.y * sens)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-88), deg_to_rad(88))
		view_model.on_mouse_motion(event.relative)
	elif event is InputEventMouseButton and event.pressed and not downed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			switch_slot(1 - slot)


# ---------------------------------------------------------------- per-frame

func _physics_process(delta: float) -> void:
	if is_local:
		_local_physics(delta)
	else:
		_remote_physics(delta)
	body.pitch = head.rotation.x if is_local else net_pitch
	if dead:
		if not _corpse: # fall over (runs on every peer when `dead` replicates)
			_corpse = true
			body.pose_dead()
			var tween := create_tween()
			tween.tween_property(body, "rotation:x", PI / 2.0, 0.6)
	else:
		body.pose = Humanoid.Pose.DOWNED if downed else Humanoid.Pose.NORMAL
		body.animate(delta, move_speed)


func _remote_physics(delta: float) -> void:
	if global_position.distance_to(net_position) > 4.0:
		global_position = net_position
	else:
		global_position = global_position.lerp(net_position, minf(delta * 15.0, 1.0))
	rotation.y = lerp_angle(rotation.y, net_yaw, minf(delta * 15.0, 1.0))
	head.rotation.x = net_pitch
	head.position.y = DOWNED_EYE_HEIGHT if downed else EYE_HEIGHT
	flashlight.visible = not dead
	if name_label:
		var hp_color := Color(0.4, 1.0, 0.4) if health > 40.0 else (Color(1.0, 0.85, 0.3) if health > 20.0 else Color(1.0, 0.3, 0.3))
		name_label.modulate = Color(0.6, 0.6, 0.6) if dead else (Color(1.0, 0.25, 0.25) if downed else hp_color)
		name_label.text = display_name + ("  [DOWN]" if downed and not dead else ("  [DEAD]" if dead else ""))
	_update_tp_gun()
	_remote_flash -= delta


func _local_physics(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	fire_cooldown -= delta
	shove_cooldown -= delta
	throw_cooldown -= delta
	noise_cooldown -= delta
	shake = move_toward(shake, 0.0, delta * 3.0)
	gas_time -= delta
	damage_flash = move_toward(damage_flash, 0.0, delta * 2.0)
	var can_act := input_enabled and not dead

	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		_sync_out()
		return

	# --- movement
	var speed := 0.0
	if downed:
		health -= BLEED_RATE * delta
		if health <= 0.0:
			_die()
		velocity.x = 0.0
		velocity.z = 0.0
	elif pinned:
		velocity.x = 0.0
		velocity.z = 0.0
	else:
		var input := Vector2.ZERO
		if can_act:
			input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
		var sprinting := can_act and Input.is_action_pressed("sprint") and input.y < -0.1 and reload_left <= 0.0 and heal_progress <= 0.0
		speed = SPRINT_SPEED if sprinting else WALK_SPEED
		if heal_progress > 0.0:
			speed *= 0.35
		var accel := 12.0 if is_on_floor() else 2.5
		velocity.x = lerpf(velocity.x, dir.x * speed, accel * delta)
		velocity.z = lerpf(velocity.z, dir.z * speed, accel * delta)
		if can_act and is_on_floor() and Input.is_action_just_pressed("jump"):
			velocity.y = JUMP_VELOCITY
	move_and_slide()
	move_speed = Vector2(velocity.x, velocity.z).length()
	var target_eye := DOWNED_EYE_HEIGHT if downed else EYE_HEIGHT
	head.position.y = lerpf(head.position.y, target_eye, delta * 6.0)

	# Footsteps
	if is_on_floor() and move_speed > 1.0:
		footstep_t += delta * move_speed
		if footstep_t > 2.2:
			footstep_t = 0.0
			Sfx.play_ui("footstep", -20.0, 0.15)

	# --- weapons
	if reload_left > 0.0:
		reload_left -= delta
		if reload_left <= 0.0:
			_finish_reload()
	if can_act and not pinned:
		if Input.is_action_just_pressed("weapon_primary") and not downed:
			switch_slot(0)
		if Input.is_action_just_pressed("weapon_secondary"):
			switch_slot(1)
		if Input.is_action_just_pressed("reload"):
			start_reload()
		var w := Catalog.weapon(weapon_id)
		var trigger := Input.is_action_pressed("shoot") if w["auto"] else Input.is_action_just_pressed("shoot")
		if trigger and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and fire_cooldown <= 0.0 and reload_left <= 0.0 and heal_progress <= 0.0:
			_fire()
	if can_act and Input.is_action_just_pressed("shove") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_shove()

	# --- items
	if can_act and not downed and not pinned:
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
	view_model.update(delta, move_speed, speed > WALK_SPEED + 0.1, is_on_floor(), wall_dist)
	view_model.visible = not dead
	camera.h_offset = randf_range(-shake, shake) * 0.05
	camera.v_offset = randf_range(-shake, shake) * 0.05
	_sync_out()


func _sync_out() -> void:
	net_position = global_position
	net_yaw = rotation.y
	net_pitch = head.rotation.x


func _wall_distance() -> float:
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * 1.2
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return 9.0 if hit.is_empty() else from.distance_to(hit["position"])


# ---------------------------------------------------------------- weapons

func switch_slot(i: int) -> void:
	if i == slot or slots[i] == "" or (downed and i == 0):
		return
	slot = i
	weapon_id = slots[i]
	reload_left = 0.0
	fire_cooldown = 0.35
	view_model.set_weapon(weapon_id)
	if ammo[weapon_id][0] <= 0:
		start_reload()


func start_reload() -> void:
	var w := Catalog.weapon(weapon_id)
	var a: Array = ammo[weapon_id]
	if reload_left > 0.0 or a[0] >= int(w["mag"]) or a[1] == 0:
		return
	reload_left = w["reload"]
	view_model.on_reload(reload_left)
	Sfx.play_ui("reload", -6.0)


func _finish_reload() -> void:
	var w := Catalog.weapon(weapon_id)
	var a: Array = ammo[weapon_id]
	var needed: int = int(w["mag"]) - a[0]
	var take: int = needed if a[1] < 0 else mini(needed, a[1])
	a[0] += take
	if a[1] >= 0:
		a[1] -= take


func refill_ammo() -> void:
	for id in ammo.keys():
		var w := Catalog.weapon(id)
		ammo[id][1] = int(w["reserve"])
		if ammo[id][0] == 0:
			ammo[id][0] = int(w["mag"])
	Sfx.play_ui("pickup")


func _fire() -> void:
	var w := Catalog.weapon(weapon_id)
	var a: Array = ammo[weapon_id]
	if a[0] <= 0:
		if a[1] != 0:
			start_reload()
		else:
			Sfx.play_ui("dry_fire")
			fire_cooldown = 0.3
		return
	a[0] -= 1
	fire_cooldown = w["rate"]
	view_model.on_fire()
	Sfx.play_ui(w["sound"], -3.0, 0.04)
	if weapon_id == "shotgun":
		get_tree().create_timer(0.35).timeout.connect(func(): Sfx.play_ui("pump", -8.0))
	var recoil: float = w["recoil"]
	head.rotation.x = clampf(head.rotation.x + recoil, deg_to_rad(-88), deg_to_rad(88))
	rotate_y(randf_range(-0.4, 0.4) * recoil)
	shake = maxf(shake, recoil * 20.0)

	var moving := clampf(move_speed / WALK_SPEED, 0.0, 1.0)
	var spread: float = lerpf(float(w["spread"]), float(w["move_spread"]), moving)
	if downed:
		spread *= 1.5
	var muzzle_pos: Vector3 = view_model.muzzle.global_position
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
	_remote_shot.rpc(muzzle_pos, ends, weapon_id)
	if noise_cooldown <= 0.0:
		noise_cooldown = 0.5
		level.report_noise.rpc_id(1, global_position)
	if a[0] <= 0:
		start_reload()


## One bullet from the centre of the screen, passing through up to `pierce`
## zombies. Returns [end_point, hit_flesh, headshot].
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
		var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD | LAYER_ZOMBIES, exclude)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var collider = hit["collider"]
		end = hit["position"]
		if collider != null and collider.has_method("server_hit"):
			if collider.is_dead():
				exclude.append(collider.get_rid())
				continue
			var is_head: bool = end.y - collider.global_position.y > collider.head_height()
			var dist := from.distance_to(end)
			var dmg: float = w["damage"] * (Catalog.HEADSHOT_MULTIPLIER if is_head else 1.0)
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
			break
	return [end, flesh, headshot]


@rpc("authority", "call_remote", "unreliable")
func _remote_shot(from: Vector3, ends: Array, wid: String) -> void:
	var w := Catalog.weapon(wid)
	Sfx.play_3d(w["sound"], from, 2.0, 0.06, 140.0)
	_remote_flash = 0.06
	for e in ends:
		Fx.tracer(level.fx_root, from, e[0])
		if e[1]:
			Fx.blood(level.fx_root, e[0], (e[0] - from).normalized())
		else:
			Fx.impact(level.fx_root, e[0], (from - e[0]).normalized())


func _shove() -> void:
	if shove_cooldown > 0.0:
		return
	shove_cooldown = 0.75
	view_model.on_shove()
	Sfx.play_ui("shove", -6.0)
	if pinned:
		pin_escape += 1
		level.hud.show_center("Shove to break free! %d/%d" % [pin_escape, PIN_ESCAPE_SHOVES], 0.8)
		if pin_escape >= PIN_ESCAPE_SHOVES:
			pin_escape = 0
			level.request_break_pin.rpc_id(1)
		return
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
	# Medkit: hold H.
	if Input.is_action_pressed("use_medkit") and int(lo["medkit"]) > 0 and health < Catalog.MAX_HEALTH:
		heal_progress += delta
		if heal_progress >= HEAL_TIME:
			heal_progress = 0.0
			health = minf(Catalog.MAX_HEALTH, health + (Catalog.MAX_HEALTH - health) * 0.8)
			lo["medkit"] = int(lo["medkit"]) - 1
			Sfx.play_ui("pickup")
	else:
		heal_progress = 0.0
	# Pills: press Q.
	if Input.is_action_just_pressed("use_pills") and int(lo["pills"]) > 0 and health < Catalog.MAX_HEALTH:
		health = minf(Catalog.MAX_HEALTH, health + 40.0)
		lo["pills"] = int(lo["pills"]) - 1
		Sfx.play_ui("pickup")
	# Throwables.
	if throw_cooldown <= 0.0:
		if Input.is_action_just_pressed("throw_grenade") and int(lo["grenade"]) > 0:
			_throw("grenade")
		elif Input.is_action_just_pressed("throw_molotov") and int(lo["molotov"]) > 0:
			_throw("molotov")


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
			interact_prompt = "Hold E to get yourself up (uses %s)" % ("painkillers" if int(Game.loadout["pills"]) > 0 else "first aid kit")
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
		var to: Vector3 = it.global_position - camera.global_position
		var d := to.length()
		if d > it.radius:
			continue
		var facing := forward.dot(to.normalized())
		if facing < 0.4 and d > 1.8:
			continue
		var score := d * (2.0 - facing)
		if score < best:
			best = score
			interact_target = it
			interact_prompt = ("Hold E: " if it.hold_time > 0.0 else "Press E: ") + it.prompt


func _update_interaction(delta: float, can_act: bool) -> void:
	if interact_target == null or not is_instance_valid(interact_target) or not can_act or pinned:
		interact_progress = 0.0
		return
	var hold := _interact_hold_time()
	if hold <= 0.0:
		if Input.is_action_just_pressed("interact"):
			_complete_interaction()
		return
	if Input.is_action_pressed("interact"):
		interact_progress += delta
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
		if t.action == "ammo":
			refill_ammo()
	else:
		level.request_interact.rpc_id(1, t.name)
	interact_target = null


# ---------------------------------------------------------------- health (owner side)

@rpc("any_peer", "call_local", "reliable")
func receive_damage(amount: float) -> void:
	if Net.sender_id() != 1 or dead:
		return
	if downed:
		health -= amount
		if health <= 0.0:
			_die()
		return
	if armor:
		amount *= 0.75
	health -= amount
	damage_flash = 1.0
	shake = maxf(shake, 1.5)
	if randf() < 0.4:
		Sfx.play_ui("hurt", -4.0)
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
func set_pinned(value: bool) -> void:
	if Net.sender_id() != 1:
		return
	pinned = value
	pin_escape = 0


@rpc("any_peer", "call_local", "reliable")
func receive_knockback(impulse: Vector3) -> void:
	if Net.sender_id() != 1:
		return
	velocity += impulse
	shake = maxf(shake, 4.0)


func receive_gas(seconds: float) -> void:
	gas_time = maxf(gas_time, seconds)


func _go_down() -> void:
	downs += 1
	Game.stats["downs"] += 1
	if downs > MAX_DOWNS:
		_die()
		return
	downed = true
	pinned = false
	health = 100.0 # this becomes the bleed-out timer
	armor = false
	Game.loadout["armor"] = false
	heal_progress = 0.0
	if slots[1] != "":
		slot = 0 # force switch_slot to run
		switch_slot(1)
	level.hud.show_center("You're down! Wait for help... or use painkillers/first aid", 4.0)


func _die() -> void:
	dead = true
	downed = false
	pinned = false
	health = 0.0
	level.hud.show_center("You died. You'll rejoin at the next safe room.", 5.0)


func is_alive() -> bool:
	return not dead


# ---------------------------------------------------------------- third-person gun

func _update_tp_gun() -> void:
	if weapon_id == tp_gun_id or dead:
		if tp_gun:
			tp_gun.visible = not dead
			var light: OmniLight3D = tp_gun.get_meta("light")
			light.visible = _remote_flash > 0.0
		return
	tp_gun_id = weapon_id
	if tp_gun:
		tp_gun.queue_free()
	tp_gun = Node3D.new()
	var w := Catalog.weapon(weapon_id)
	var length := 0.25 if w["slot"] == 1 else 0.7
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.05, 0.08, length)
	mi.mesh = box
	mi.material_override = Mat.surface("rusty_metal_02", 0.6, Color(0.3, 0.3, 0.32), 0.7, 0.8)
	mi.position.z = -length * 0.4
	tp_gun.add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.35)
	light.light_energy = 3.0
	light.omni_range = 8.0
	light.position.z = -length
	light.visible = false
	tp_gun.add_child(light)
	tp_gun.set_meta("light", light)
	body.spine.add_child(tp_gun)
	tp_gun.position = Vector3(0.1, 0.42, -0.42)
