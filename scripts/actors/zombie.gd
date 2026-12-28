extends CharacterBody3D
## An infected. The HOST runs all zombie AI (pathfinding, attacking, health);
## the other peers only see the replicated position/animation and play effects.
##
## Types (see Catalog.ENEMIES):
##   common  - shambles around until it notices you, then sprints at you
##   bloater - slow and swollen; bursts into a cloud of toxic gas when killed
##   leaper  - crouches, then pounces and pins a survivor until shot or shoved off
##   brute   - huge, very tough, punches survivors across the street
##
## AI states: IDLE (wander) -> CHASE (pathfind to target) -> attack when close.

const Catalog = preload("res://data/catalog.gd")
const Humanoid = preload("res://scripts/actors/humanoid.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")

const GRAVITY := 18.0
const LAYER_WORLD := 1
const LAYER_PLAYERS := 2
const LAYER_ZOMBIES := 4

enum State { IDLE, CHASE, STAGGER, WINDUP, LEAP, PIN, DEAD }

const SKIN_TONES := [Color(0.55, 0.55, 0.47), Color(0.5, 0.52, 0.42), Color(0.6, 0.52, 0.45), Color(0.42, 0.4, 0.36), Color(0.38, 0.3, 0.26)]
const CLOTHES := [Color(0.55, 0.53, 0.48), Color(0.35, 0.12, 0.1), Color(0.15, 0.18, 0.26), Color(0.1, 0.1, 0.11), Color(0.3, 0.32, 0.22), Color(0.45, 0.4, 0.3), Color(0.12, 0.15, 0.3), Color(0.5, 0.55, 0.6)]
const PANTS := [Color(0.12, 0.14, 0.2), Color(0.1, 0.1, 0.1), Color(0.28, 0.25, 0.2), Color(0.2, 0.2, 0.22)]

# ---- Replicated (host -> everyone)
var net_position := Vector3.ZERO
var net_yaw := 0.0
var anim_speed := 0.0
var anim_pose := 0
var attack_tick := 0
var hit_tick := 0

# ---- Set at spawn
var zombie_type := "common"
var look_seed := 0
var level = null
var scale_f := 1.0

# ---- Host-only AI state
var state := State.IDLE
var hp := 50.0
var stats: Dictionary
var target = null
var nav: NavigationAgent3D
var repath_t := 0.0
var retarget_t := 0.0
var sense_t := 0.0
var attack_cd := 0.0
var stagger_t := 0.0
var wander_dir := Vector3.ZERO
var wander_t := 0.0
var knockback := Vector3.ZERO
var windup_t := 0.0
var leap_cd := 2.0
var leap_air_t := 0.0
var pin_victim = null
var pin_tick := 0.0
var speed_mul := 1.0

# ---- Cosmetic (every peer)
var body
var growl_t := 0.0
var _seen_attack := 0
var _seen_hit := 0
var _died := false


func setup(data: Dictionary, lvl) -> void:
	zombie_type = data["type"]
	look_seed = data["seed"]
	name = "Z%d" % int(data["id"])
	position = data["pos"]
	rotation.y = randf() * TAU
	net_position = position
	net_yaw = rotation.y
	level = lvl
	stats = Catalog.ENEMIES[zombie_type]
	scale_f = stats["scale"]
	if data.get("aggro", false):
		state = State.CHASE
	NetUtil.add_synchronizer(self, ["net_position", "net_yaw", "anim_speed", "anim_pose", "attack_tick", "hit_tick"], 0.05)


func _ready() -> void:
	add_to_group("zombies")
	collision_layer = LAYER_ZOMBIES
	collision_mask = LAYER_WORLD | LAYER_ZOMBIES | LAYER_PLAYERS
	floor_snap_length = 0.3
	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.33 * scale_f
	capsule.height = 1.85 * scale_f
	cs.shape = capsule
	cs.position.y = 0.925 * scale_f
	add_child(cs)
	_build_body()
	growl_t = randf_range(1.0, 8.0)

	if multiplayer.is_server():
		var chapter_scale := 1.0 + 0.1 * Game.chapter_index
		hp = float(stats["hp"]) * chapter_scale
		if zombie_type == "brute":
			hp *= 0.75 + 0.25 * Net.players.size()
		speed_mul = randf_range(0.9, 1.12)
		nav = NavigationAgent3D.new()
		nav.path_desired_distance = 0.8
		nav.target_desired_distance = 0.8
		nav.radius = 0.4
		nav.height = 1.8
		add_child(nav)


func _build_body() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = look_seed
	var skin_color: Color = SKIN_TONES[rng.randi() % SKIN_TONES.size()]
	var shirt_color: Color = CLOTHES[rng.randi() % CLOTHES.size()]
	var pants_color: Color = PANTS[rng.randi() % PANTS.size()]
	var blood: float = [0.35, 0.6, 0.85][rng.randi() % 3]
	var v := rng.randi() % 3 # texture variation, kept small so materials are shared
	var cfg := {
		"zombie": true,
		"skin": Mat.organic(skin_color, 0.35, blood * 0.6, 0.55, 0.25, 100 + v),
		"shirt": Mat.organic(shirt_color, 0.5, blood, 0.95, 0.0, 200 + v),
		"pants": Mat.organic(pants_color, 0.45, blood * 0.5, 0.95, 0.0, 300 + v),
		"shoes": Mat.flat(Color(0.07, 0.06, 0.05), 0.8),
		"eyes": Mat.flat(Color(0.75, 0.75, 0.62), 0.3),
		"long_sleeves": rng.randf() < 0.5,
	}
	if rng.randf() < 0.6:
		cfg["hair"] = Mat.organic(Color(0.1, 0.08, 0.07).lightened(rng.randf() * 0.3), 0.3, 0.0, 0.9, 0.0, 400 + v)
	match zombie_type:
		"bloater":
			cfg["belly"] = true
			cfg["bulk"] = 1.6
			cfg["skin"] = Mat.organic(Color(0.6, 0.6, 0.4), 0.4, 0.5, 0.35, 0.5, 501)
			cfg["long_sleeves"] = false
		"leaper":
			cfg["shirt"] = Mat.organic(Color(0.12, 0.12, 0.14), 0.4, 0.6, 0.95, 0.0, 502)
			cfg["bulk"] = 0.85
			cfg["eyes"] = Mat.emissive(Color(0.9, 0.85, 0.4), 1.2)
		"brute":
			cfg["bulk"] = 1.5
			cfg["skin"] = Mat.organic(Color(0.45, 0.42, 0.4), 0.4, 0.4, 0.5, 0.3, 503)
			cfg["shirt"] = cfg["skin"]
			cfg["long_sleeves"] = false
			cfg.erase("hair")
	body = Humanoid.new()
	body.build(cfg)
	body.arms_forward = rng.randf() < 0.55 and zombie_type == "common"
	body.hunch = rng.randf_range(0.05, 0.35) + (0.35 if zombie_type == "leaper" else 0.0)
	body.head_tilt = rng.randf_range(-0.35, 0.35)
	body.limp = rng.randf() if rng.randf() < 0.25 else 0.0
	body.scale = Vector3.ONE * scale_f
	add_child(body)


func is_dead() -> bool:
	return state == State.DEAD or _died


func head_height() -> float:
	return 1.48 * scale_f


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
	if _died:
		return
	if attack_tick != _seen_attack:
		_seen_attack = attack_tick
		body.attack = 1.0
	if hit_tick != _seen_hit:
		_seen_hit = hit_tick
		body.flinch = 0.6
	body.pose = anim_pose
	body.animate(delta, anim_speed)
	# Groans (cosmetic, local only).
	growl_t -= delta
	if growl_t <= 0.0:
		var chasing := anim_speed > 3.0
		growl_t = randf_range(1.5, 4.0) if chasing else randf_range(4.0, 10.0)
		var cam := get_viewport().get_camera_3d()
		if cam and cam.global_position.distance_to(global_position) < 35.0:
			var snd := "growl_big" if zombie_type == "brute" or zombie_type == "bloater" else "growl"
			Sfx.play_3d(snd, global_position + Vector3.UP * 1.5, 0.0 if chasing else -6.0, 0.15, 40.0)


func _server_tick(delta: float) -> void:
	if state == State.DEAD:
		return
	if not is_on_floor() and state != State.PIN:
		velocity.y -= GRAVITY * delta
	attack_cd -= delta
	leap_cd -= delta
	knockback = knockback.move_toward(Vector3.ZERO, 14.0 * delta)

	retarget_t -= delta
	if retarget_t <= 0.0:
		retarget_t = 0.8
		if state != State.PIN and state != State.LEAP:
			target = level.nearest_player(global_position)

	var speed := 0.0
	match state:
		State.IDLE:
			speed = _tick_idle(delta)
		State.CHASE:
			speed = _tick_chase(delta)
		State.STAGGER:
			stagger_t -= delta
			velocity.x = knockback.x
			velocity.z = knockback.z
			if stagger_t <= 0.0:
				state = State.CHASE
		State.WINDUP:
			velocity.x = 0.0
			velocity.z = 0.0
			_face(target.global_position if _valid_target() else global_position - global_transform.basis.z, delta, 12.0)
			windup_t -= delta
			if windup_t <= 0.0:
				_do_leap()
		State.LEAP:
			leap_air_t += delta
			if _valid_target() and global_position.distance_to(target.global_position) < 1.6 and not target.downed:
				_start_pin(target)
			elif leap_air_t > 0.3 and is_on_floor():
				state = State.CHASE
				leap_cd = 4.0
		State.PIN:
			_tick_pin(delta)
			_sync_out(0.0)
			return

	move_and_slide()
	anim_speed = speed if state == State.CHASE or state == State.IDLE else Vector2(velocity.x, velocity.z).length()
	_sync_out(anim_speed)

	# Despawn zombies left far behind (saves performance).
	if level.distance_to_nearest_player(global_position) > 110.0:
		queue_free()


func _sync_out(_speed: float) -> void:
	net_position = global_position
	net_yaw = rotation.y
	match state:
		State.WINDUP, State.LEAP:
			anim_pose = Humanoid.Pose.CROUCH
		State.PIN:
			anim_pose = Humanoid.Pose.PINNING
		_:
			anim_pose = Humanoid.Pose.NORMAL


func _valid_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func _tick_idle(delta: float) -> float:
	wander_t -= delta
	if wander_t <= 0.0:
		wander_t = randf_range(2.0, 6.0)
		wander_dir = Vector3.ZERO if randf() < 0.5 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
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
			if d < 7.0 or (d < 22.0 and level.has_line_of_sight(global_position + Vector3.UP * 1.6, target.global_position + Vector3.UP * 1.4)):
				aggro()
	return spd


func _tick_chase(delta: float) -> float:
	if not _valid_target():
		state = State.IDLE
		return 0.0
	var tpos: Vector3 = target.global_position
	var to := tpos - global_position
	to.y = 0.0
	var dist := to.length()
	var attack_range := 0.95 + 0.35 * scale_f

	# Leaper: pounce from medium range when it can see the target.
	if zombie_type == "leaper" and leap_cd <= 0.0 and dist > 4.0 and dist < 14.0 and not target.downed:
		if level.has_line_of_sight(global_position + Vector3.UP, tpos + Vector3.UP):
			state = State.WINDUP
			windup_t = 0.7
			_play_sound.rpc("leaper_shriek", 3.0)
			return 0.0

	if dist < attack_range:
		velocity.x = knockback.x
		velocity.z = knockback.z
		_face(tpos, delta, 10.0)
		if attack_cd <= 0.0:
			_attack()
		return 0.0

	repath_t -= delta
	if repath_t <= 0.0:
		repath_t = randf_range(0.2, 0.4)
		nav.target_position = tpos
	var next := nav.get_next_path_position()
	var dir := next - global_position
	dir.y = 0.0
	if dir.length() < 0.1 or nav.is_navigation_finished():
		dir = to
	dir = dir.normalized()
	var spd: float = float(stats["run"]) * speed_mul
	velocity.x = dir.x * spd + knockback.x
	velocity.z = dir.z * spd + knockback.z
	_face(global_position + dir, delta, 10.0)
	return spd


func _face(point: Vector3, delta: float, rate: float) -> void:
	var d := point - global_position
	if Vector2(d.x, d.z).length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), minf(delta * rate, 1.0))


func _attack() -> void:
	attack_cd = stats["attack_rate"]
	attack_tick += 1
	var dmg: float = stats["damage"]
	target.receive_damage.rpc_id(target.peer_id, dmg)
	if zombie_type == "brute":
		var push: Vector3 = (target.global_position - global_position).normalized() * 10.0 + Vector3.UP * 4.0
		target.receive_knockback.rpc_id(target.peer_id, push)
		level.play_sound_at.rpc("explosion", global_position, -6.0)


func _do_leap() -> void:
	if not _valid_target():
		state = State.CHASE
		return
	var to: Vector3 = target.global_position - global_position
	to.y = 0.0
	var flight := clampf(to.length() / 13.0, 0.3, 1.1)
	velocity = to / flight + Vector3.UP * (GRAVITY * flight * 0.5)
	state = State.LEAP
	leap_air_t = 0.0


func _start_pin(victim) -> void:
	state = State.PIN
	pin_victim = victim
	pin_tick = 0.0
	victim.set_pinned.rpc_id(victim.peer_id, true)
	level.announce.rpc("%s is pinned! Shoot or shove it off!" % victim.display_name)


func _tick_pin(delta: float) -> void:
	if pin_victim == null or not is_instance_valid(pin_victim) or pin_victim.dead:
		release_pin()
		return
	var p: Vector3 = pin_victim.global_position
	global_position = p + pin_victim.global_transform.basis.z * -0.5 + Vector3.UP * 0.2
	_face(p, delta, 20.0)
	pin_tick -= delta
	if pin_tick <= 0.0:
		pin_tick = stats["attack_rate"]
		attack_tick += 1
		pin_victim.receive_damage.rpc_id(pin_victim.peer_id, float(stats["damage"]))


## Lets go of a pinned survivor (when shoved off, killed, or the victim dies).
func release_pin() -> void:
	if pin_victim != null and is_instance_valid(pin_victim):
		pin_victim.set_pinned.rpc_id(pin_victim.peer_id, false)
		knockback = (global_position - pin_victim.global_position).normalized() * 7.0
		knockback.y = 0.0
	pin_victim = null
	if state != State.DEAD:
		state = State.STAGGER
		stagger_t = 2.0
		leap_cd = 5.0


func aggro(attacker = null) -> void:
	if state == State.IDLE:
		state = State.CHASE
	if attacker != null:
		target = attacker


## Host: a gunshot was heard at pos.
func hear_noise(pos: Vector3, radius: float) -> void:
	if state == State.IDLE and global_position.distance_to(pos) < radius:
		aggro()


# ---------------------------------------------------------------- damage (host)

@rpc("any_peer", "call_local", "reliable")
func server_hit(damage: float, headshot: bool, dir: Vector3, shooter: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	hp -= damage
	hit_tick += 1
	var mass := 6.0 if zombie_type == "brute" else 1.0
	knockback += Vector3(dir.x, 0.0, dir.z).normalized() * clampf(damage / 25.0, 0.3, 3.0) / mass
	aggro(level.get_player(shooter))
	if hp <= 0.0:
		_die(dir, headshot, shooter)


@rpc("any_peer", "call_local", "reliable")
func server_shove(dir: Vector3, shooter: int) -> void:
	if not multiplayer.is_server() or state == State.DEAD:
		return
	if state == State.PIN:
		release_pin()
		return
	if zombie_type == "brute":
		return
	state = State.STAGGER
	stagger_t = 0.9
	knockback = dir * 6.0
	hit_tick += 1
	aggro(level.get_player(shooter))


func server_damage(amount: float, attacker: int = 0) -> void:
	server_hit(amount, false, Vector3.ZERO, attacker)


func _die(dir: Vector3, headshot: bool, killer: int) -> void:
	if state == State.PIN or pin_victim != null:
		release_pin()
	state = State.DEAD
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", LAYER_WORLD)
	velocity = Vector3.ZERO
	level.on_zombie_killed(self, killer, headshot)
	if zombie_type == "bloater":
		level.server_gas(global_position)
	_on_death.rpc(dir, headshot)
	get_tree().create_timer(10.0).timeout.connect(queue_free)


@rpc("authority", "call_local", "reliable")
func _on_death(dir: Vector3, headshot: bool) -> void:
	_died = true
	body.pose_dead()
	var local_dir := global_transform.basis.inverse() * dir
	var fall := PI / 2.0 if local_dir.z > 0.0 else -PI / 2.0
	var tween := create_tween()
	tween.tween_property(body, "rotation:x", fall, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(body, "position:y", 0.12 * scale_f, 0.45)
	var chest := global_position + Vector3.UP * (1.5 if headshot else 1.1) * scale_f
	Fx.blood(level.fx_root, chest, dir if dir != Vector3.ZERO else Vector3.UP)
	Fx.blood_decal(level.fx_root, global_position + dir * 0.6, 1.2 * scale_f)
	if zombie_type == "bloater":
		Sfx.play_3d("bloater_pop", chest, 4.0)
	tween.tween_interval(7.0)
	tween.tween_property(body, "position:y", -0.6, 2.0)


@rpc("authority", "call_local", "reliable")
func _play_sound(sound: String, volume: float) -> void:
	Sfx.play_3d(sound, global_position + Vector3.UP * 1.5, volume, 0.1, 60.0)
