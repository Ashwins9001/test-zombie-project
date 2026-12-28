extends CharacterBody3D
## A blocky 3D zombie that walks toward the player with arms out and hits them
## up close. Three types: walker (basic), runner (fast, fragile), tank (big, tough).
## Shots to the head do double damage.

signal died(pos: Vector3, points: int)

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ZOMBIES := 4
const GRAVITY := 18.0
const HEADSHOT_MULTIPLIER := 2.0

const TYPES := {
	"walker": {"hp": 60.0, "speed": 2.3, "damage": 12.0, "size": 1.0, "skin": Color(0.42, 0.55, 0.36), "shirt": Color(0.3, 0.25, 0.35), "points": 10},
	"runner": {"hp": 35.0, "speed": 5.2, "damage": 8.0, "size": 0.9, "skin": Color(0.6, 0.6, 0.42), "shirt": Color(0.55, 0.2, 0.15), "points": 15},
	"tank": {"hp": 350.0, "speed": 1.6, "damage": 30.0, "size": 1.55, "skin": Color(0.38, 0.42, 0.4), "shirt": Color(0.2, 0.22, 0.25), "points": 50},
}

var target # the player node
var max_hp := 60.0
var hp := 60.0
var speed := 2.3
var damage := 12.0
var size := 1.0
var skin := Color.GREEN
var shirt := Color.GRAY
var points := 10
var attack_cooldown := 0.0
var attack_anim := 0.0
var knockback := Vector3.ZERO
var walk_time := 0.0
var stuck_time := 0.0
var sidestep_time := 0.0
var sidestep_sign := 1.0
var dying := false

var model: Node3D
var left_leg: Node3D
var right_leg: Node3D
var left_arm: Node3D
var right_arm: Node3D
var flash_materials: Array[StandardMaterial3D] = []
var flash_time := 0.0


## Call before adding to the tree. Zombies get tougher and faster every wave.
func setup(type_name: String, wave: int, player) -> void:
	var t: Dictionary = TYPES[type_name]
	max_hp = t["hp"] * (1.0 + 0.12 * (wave - 1))
	hp = max_hp
	speed = t["speed"] * minf(1.0 + 0.03 * (wave - 1), 1.6) * randf_range(0.85, 1.15)
	damage = t["damage"]
	size = t["size"]
	skin = t["skin"]
	shirt = t["shirt"]
	points = t["points"]
	target = player
	walk_time = randf() * TAU


func _ready() -> void:
	add_to_group("zombies")
	collision_layer = LAYER_ZOMBIES
	collision_mask = LAYER_WORLD | LAYER_PLAYER | LAYER_ZOMBIES

	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35 * size
	capsule.height = 1.9 * size
	cs.shape = capsule
	cs.position.y = 0.95 * size
	add_child(cs)
	_build_model()


func _build_model() -> void:
	model = Node3D.new()
	model.scale = Vector3.ONE * size
	add_child(model)
	var skin_mat := _mat(skin)
	var shirt_mat := _mat(shirt)
	var pants_mat := _mat(shirt.darkened(0.5))

	# Legs pivot at the hips so they can swing.
	left_leg = _limb(Vector3(-0.13, 0.85, 0), Vector3(0.2, 0.85, 0.24), pants_mat)
	right_leg = _limb(Vector3(0.13, 0.85, 0), Vector3(0.2, 0.85, 0.24), pants_mat)
	_part(Vector3(0, 1.2, 0), Vector3(0.55, 0.72, 0.3), shirt_mat) # torso
	_part(Vector3(0, 1.75, -0.03), Vector3(0.36, 0.36, 0.36), skin_mat) # head
	# Arms pivot at the shoulders; rotating them +90 degrees on X points them forward.
	left_arm = _limb(Vector3(-0.36, 1.5, 0), Vector3(0.15, 0.68, 0.15), skin_mat)
	right_arm = _limb(Vector3(0.36, 1.5, 0), Vector3(0.15, 0.68, 0.15), skin_mat)

	var eye_mat := StandardMaterial3D.new()
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_mat.albedo_color = Color(1.0, 0.2, 0.1)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1.0, 0.1, 0.05)
	eye_mat.emission_energy_multiplier = 5.0
	_part(Vector3(-0.08, 1.78, -0.215), Vector3(0.07, 0.05, 0.02), eye_mat)
	_part(Vector3(0.08, 1.78, -0.215), Vector3(0.07, 0.05, 0.02), eye_mat)


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	flash_materials.append(m)
	return m


func _part(pos: Vector3, box_size: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = box_size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	(parent if parent else model).add_child(mi)
	return mi


## A pivot node with a box hanging below it (for arms and legs).
func _limb(pivot_pos: Vector3, box_size: Vector3, mat: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pivot_pos
	model.add_child(pivot)
	_part(Vector3(0, -box_size.y / 2, 0), box_size, mat, pivot)
	return pivot


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = -0.5
	attack_cooldown -= delta
	attack_anim = move_toward(attack_anim, 0.0, delta * 3.0)
	_update_flash(delta)

	if dying:
		return
	if target == null or not is_instance_valid(target):
		return

	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	var dir := to_target / dist if dist > 0.01 else -global_transform.basis.z

	# Very simple obstacle handling: if we're pressed against something for a
	# moment, sidestep left or right for a bit.
	if is_on_wall() and dist > 2.0:
		stuck_time += delta
		if stuck_time > 0.3 and sidestep_time <= 0.0:
			sidestep_time = randf_range(0.6, 1.2)
			sidestep_sign = 1.0 if randf() < 0.5 else -1.0
	else:
		stuck_time = 0.0
	var move_dir := dir
	if sidestep_time > 0.0:
		sidestep_time -= delta
		move_dir = (dir + dir.cross(Vector3.UP) * sidestep_sign * 1.8).normalized()

	var current_speed := speed if dist > 1.0 * size else 0.0
	velocity.x = move_dir.x * current_speed + knockback.x
	velocity.z = move_dir.z * current_speed + knockback.z
	knockback = knockback.move_toward(Vector3.ZERO, 12.0 * delta)
	move_and_slide()

	# Face the player.
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), delta * 8.0)

	# Attack when close.
	var vertical_gap := absf(target.global_position.y - global_position.y)
	if dist < 1.0 + 0.45 * size and vertical_gap < 1.6 and attack_cooldown <= 0.0 and not target.dead:
		target.take_damage(damage)
		attack_cooldown = 1.0
		attack_anim = 1.0

	_animate(delta, current_speed)


func _animate(delta: float, current_speed: float) -> void:
	walk_time += delta * (2.0 + current_speed * 2.2)
	var swing := sin(walk_time) * 0.6 * minf(current_speed / 2.0, 1.0)
	left_leg.rotation.x = swing
	right_leg.rotation.x = -swing
	var reach := PI / 2.0 - attack_anim * 0.9 # arms swing up and down on attack
	left_arm.rotation.x = reach + sin(walk_time * 0.5) * 0.12
	right_arm.rotation.x = reach + cos(walk_time * 0.5) * 0.12
	model.rotation.z = sin(walk_time * 0.5) * 0.06 # shambling sway


## Called by the player's bullets. Returns [was_headshot, was_killed].
func take_hit(amount: float, hit_pos: Vector3, from_dir: Vector3) -> Array:
	if dying:
		return [false, false]
	var headshot := hit_pos.y - global_position.y > 1.55 * size
	if headshot:
		amount *= HEADSHOT_MULTIPLIER
	hp -= amount
	flash_time = 0.08
	var push := from_dir
	push.y = 0.0
	knockback += push.normalized() * (2.5 / size)
	if hp <= 0.0:
		_die(from_dir)
		return [headshot, true]
	return [headshot, false]


func _die(from_dir: Vector3) -> void:
	dying = true
	died.emit(global_position, points)
	# Stop colliding with bullets/player, fall over backwards, sink, disappear.
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", LAYER_WORLD)
	var tween := create_tween()
	tween.tween_property(model, "rotation:x", PI / 2.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(model, "position:y", 0.15, 0.45)
	tween.tween_interval(4.0)
	tween.tween_property(model, "position:y", -1.0, 1.5)
	tween.tween_callback(queue_free)


func _update_flash(delta: float) -> void:
	if flash_time <= 0.0:
		return
	flash_time -= delta
	var on := flash_time > 0.0
	for m in flash_materials:
		m.emission_enabled = on
		m.emission = Color(1, 1, 1)
		m.emission_energy_multiplier = 1.5
