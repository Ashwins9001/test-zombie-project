extends CharacterBody3D
## First-person player: mouse look, WASD + sprint + jump, hitscan weapons with
## recoil, a flashlight, and a simple blocky gun model that bobs and kicks.

signal died
signal damaged
signal stats_changed
signal hit_confirmed(headshot: bool, killed: bool)

const WALK_SPEED := 6.0
const SPRINT_SPEED := 9.5
const JUMP_VELOCITY := 5.5
const GRAVITY := 18.0
const MOUSE_SENSITIVITY := 0.0025
const EYE_HEIGHT := 1.6
const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ZOMBIES := 4
const VIEWMODEL_LAYER := 2 # render layer for the gun model (layer 2)

# spread is in radians. "range" is how far the hitscan ray reaches (metres).
const WEAPONS := [
	{"name": "Pistol", "damage": 34.0, "rate": 0.2, "mag": 12, "reload": 1.1, "spread": 0.006, "pellets": 1, "range": 120.0, "recoil": 0.012, "auto": false, "unlock_wave": 1, "color": Color(0.2, 0.2, 0.22), "length": 0.28},
	{"name": "SMG", "damage": 20.0, "rate": 0.075, "mag": 36, "reload": 1.7, "spread": 0.022, "pellets": 1, "range": 90.0, "recoil": 0.006, "auto": true, "unlock_wave": 3, "color": Color(0.15, 0.18, 0.15), "length": 0.45},
	{"name": "Shotgun", "damage": 18.0, "rate": 0.8, "mag": 6, "reload": 2.2, "spread": 0.07, "pellets": 9, "range": 45.0, "recoil": 0.05, "auto": false, "unlock_wave": 5, "color": Color(0.35, 0.22, 0.12), "length": 0.62},
]

var max_health := 100.0
var health := 100.0
var dead := false
var weapon_index := 0
var unlocked_count := 1
var ammo: Array[int] = []
var fire_cooldown := 0.0
var reload_timer := 0.0
var invulnerable := 0.0

var head: Node3D
var camera: Camera3D
var gun_pivot: Node3D
var muzzle: Node3D
var muzzle_light: OmniLight3D
var muzzle_flash_time := 0.0
var gun_kick := 0.0
var bob_time := 0.0
var death_tilt := 0.0


func _ready() -> void:
	add_to_group("player")
	collision_layer = LAYER_PLAYER
	collision_mask = LAYER_WORLD | LAYER_ZOMBIES
	floor_max_angle = deg_to_rad(50)

	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	cs.shape = capsule
	cs.position.y = 0.9
	add_child(cs)

	head = Node3D.new()
	head.position.y = EYE_HEIGHT
	add_child(head)

	camera = Camera3D.new()
	camera.fov = 80.0
	camera.near = 0.03
	camera.current = true
	head.add_child(camera)

	var flashlight := SpotLight3D.new()
	flashlight.light_energy = 4.0
	flashlight.spot_range = 35.0
	flashlight.spot_angle = 28.0
	flashlight.spot_attenuation = 0.8
	flashlight.light_color = Color(1.0, 0.95, 0.85)
	flashlight.shadow_enabled = true
	flashlight.light_cull_mask = 0xFFFFF & ~VIEWMODEL_LAYER # don't blow out the gun model
	flashlight.position = Vector3(0.2, -0.15, 0)
	camera.add_child(flashlight)

	# A soft light that only touches the gun model so it's readable in the dark.
	var gun_light := OmniLight3D.new()
	gun_light.light_cull_mask = VIEWMODEL_LAYER
	gun_light.light_energy = 0.7
	gun_light.omni_range = 2.0
	gun_light.position = Vector3(-0.3, 0.4, 0.2)
	camera.add_child(gun_light)

	gun_pivot = Node3D.new()
	gun_pivot.position = Vector3(0.28, -0.25, -0.45)
	camera.add_child(gun_pivot)

	for w in WEAPONS:
		ammo.append(w["mag"])
	_build_gun_model()


# ---------------------------------------------------------------- input & movement

func _unhandled_input(event: InputEvent) -> void:
	if dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		head.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85), deg_to_rad(85))
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			switch_weapon((weapon_index + 1) % unlocked_count)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			switch_weapon((weapon_index - 1 + unlocked_count) % unlocked_count)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	if dead:
		# Slump to the ground.
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		death_tilt = move_toward(death_tilt, 1.0, delta * 1.5)
		head.position.y = lerpf(EYE_HEIGHT, 0.3, death_tilt)
		head.rotation.z = lerpf(0.0, 1.2, death_tilt)
		return

	if is_on_floor() and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_VELOCITY

	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var sprinting := Input.is_action_pressed("sprint") and input.y < 0.0 and reload_timer <= 0.0
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	var accel := 12.0 if is_on_floor() else 3.0
	velocity.x = lerpf(velocity.x, dir.x * speed, accel * delta)
	velocity.z = lerpf(velocity.z, dir.z * speed, accel * delta)
	move_and_slide()

	fire_cooldown -= delta
	invulnerable -= delta

	if reload_timer > 0.0:
		reload_timer -= delta
		if reload_timer <= 0.0:
			ammo[weapon_index] = WEAPONS[weapon_index]["mag"]
			stats_changed.emit()

	for i in WEAPONS.size():
		if Input.is_action_just_pressed("weapon_%d" % (i + 1)):
			switch_weapon(i)
	if Input.is_action_just_pressed("next_weapon"):
		switch_weapon((weapon_index + 1) % unlocked_count)
	if Input.is_action_just_pressed("reload"):
		start_reload()

	var w: Dictionary = WEAPONS[weapon_index]
	var trigger := Input.is_action_pressed("shoot") if w["auto"] else Input.is_action_just_pressed("shoot")
	if trigger and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and fire_cooldown <= 0.0 and reload_timer <= 0.0:
		_shoot()


func _process(delta: float) -> void:
	# Gun view-model animation: walk bob, recoil kick, reload dip.
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horizontal_speed > 0.5:
		bob_time += delta * horizontal_speed * 1.6
	var bob := Vector3(sin(bob_time) * 0.012, absf(cos(bob_time)) * 0.014, 0) * minf(horizontal_speed / WALK_SPEED, 1.5)
	gun_kick = move_toward(gun_kick, 0.0, delta * 6.0)
	var reload_dip := 0.0
	if reload_timer > 0.0:
		var total: float = WEAPONS[weapon_index]["reload"]
		reload_dip = sin(clampf(1.0 - reload_timer / total, 0.0, 1.0) * PI)
	gun_pivot.position = Vector3(0.28, -0.25 - reload_dip * 0.15, -0.45 + gun_kick * 0.12) + bob
	gun_pivot.rotation = Vector3(gun_kick * 0.35 - reload_dip * 0.7, 0, reload_dip * 0.3)
	gun_pivot.visible = not dead

	muzzle_flash_time -= delta
	muzzle_light.visible = muzzle_flash_time > 0.0
	muzzle.visible = muzzle_flash_time > 0.0


# ---------------------------------------------------------------- weapons

func switch_weapon(i: int) -> void:
	if i >= unlocked_count or i == weapon_index or dead:
		return
	weapon_index = i
	reload_timer = 0.0
	fire_cooldown = 0.25
	_build_gun_model()
	if ammo[i] <= 0:
		start_reload()
	stats_changed.emit()


func start_reload() -> void:
	var w: Dictionary = WEAPONS[weapon_index]
	if reload_timer > 0.0 or ammo[weapon_index] >= w["mag"]:
		return
	reload_timer = w["reload"]
	stats_changed.emit()


func _shoot() -> void:
	var w: Dictionary = WEAPONS[weapon_index]
	if ammo[weapon_index] <= 0:
		start_reload()
		return
	ammo[weapon_index] -= 1
	fire_cooldown = w["rate"]
	muzzle_flash_time = 0.05
	gun_kick = 1.0
	head.rotation.x = clampf(head.rotation.x + w["recoil"], deg_to_rad(-85), deg_to_rad(85))
	rotate_y(randf_range(-0.3, 0.3) * w["recoil"])

	var any_hit := false
	var any_headshot := false
	var any_kill := false
	for i in int(w["pellets"]):
		var result: Array = _fire_ray(w)
		any_hit = any_hit or result[0]
		any_headshot = any_headshot or result[1]
		any_kill = any_kill or result[2]
	if any_hit:
		hit_confirmed.emit(any_headshot, any_kill)

	if ammo[weapon_index] <= 0:
		start_reload()
	stats_changed.emit()


## Casts one bullet ray from the centre of the screen. Returns [hit_zombie, headshot, killed].
func _fire_ray(w: Dictionary) -> Array:
	var spread: float = w["spread"]
	var cam_basis := camera.global_transform.basis
	var dir := -cam_basis.z
	dir = dir.rotated(cam_basis.x.normalized(), randf_range(-spread, spread))
	dir = dir.rotated(cam_basis.y.normalized(), randf_range(-spread, spread))
	var from := camera.global_position
	var to := from + dir * float(w["range"])

	var query := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD | LAYER_ZOMBIES, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var end_point := to
	var result := [false, false, false]
	if not hit.is_empty():
		end_point = hit["position"]
		var collider = hit["collider"]
		if collider != null and collider.has_method("take_hit"):
			var r: Array = collider.take_hit(w["damage"], end_point, dir)
			result = [true, r[0], r[1]]
			_spawn_impact(end_point, Color(0.5, 0.03, 0.03), 0.12)
		else:
			_spawn_impact(end_point, Color(0.8, 0.75, 0.6), 0.06)
	_spawn_tracer(muzzle.global_position, end_point)
	return result


func _spawn_impact(pos: Vector3, color: Color, size: float) -> void:
	var mi := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = size
	sphere.height = size * 2
	sphere.radial_segments = 8
	sphere.rings = 4
	mi.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	get_parent().add_child(mi)
	mi.global_position = pos
	var tween := mi.create_tween()
	tween.tween_property(mi, "scale", Vector3.ONE * 0.01, 0.35)
	tween.tween_callback(mi.queue_free)


func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.5:
		return
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.015, 0.015, length)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.4)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.8, 0.3)
	mat.emission_energy_multiplier = 3.0
	mi.material_override = mat
	get_parent().add_child(mi)
	mi.global_position = (from + to) / 2.0
	var up := Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT
	mi.look_at(to, up)
	var tween := mi.create_tween()
	tween.tween_interval(0.04)
	tween.tween_callback(mi.queue_free)


## Builds the blocky view-model for the current weapon out of boxes.
func _build_gun_model() -> void:
	for c in gun_pivot.get_children():
		c.queue_free()
	var w: Dictionary = WEAPONS[weapon_index]
	var length: float = w["length"]
	var col: Color = w["color"]
	_gun_box(Vector3(0.07, 0.09, length * 0.55), Vector3(0, 0, -length * 0.2), col) # body
	_gun_box(Vector3(0.035, 0.035, length * 0.6), Vector3(0, 0.02, -length * 0.6), col.darkened(0.3)) # barrel
	_gun_box(Vector3(0.06, 0.14, 0.06), Vector3(0, -0.09, 0.0), col.darkened(0.2)).rotation.x = 0.25 # grip
	if weapon_index == 1:
		_gun_box(Vector3(0.04, 0.16, 0.05), Vector3(0, -0.1, -length * 0.3), col.darkened(0.4)) # magazine
	if weapon_index == 2:
		_gun_box(Vector3(0.08, 0.06, length * 0.3), Vector3(0, -0.05, -length * 0.55), Color(0.4, 0.26, 0.14)) # pump
	_gun_box(Vector3(0.02, 0.025, 0.02), Vector3(0, 0.06, -length * 0.42), Color(0.9, 0.9, 0.9)) # sight

	muzzle = MeshInstance3D.new()
	var flash := SphereMesh.new()
	flash.radius = 0.05
	flash.height = 0.1
	muzzle.mesh = flash
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.albedo_color = Color(1.0, 0.85, 0.4)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.7, 0.2)
	fmat.emission_energy_multiplier = 6.0
	muzzle.material_override = fmat
	muzzle.position = Vector3(0, 0.02, -length * 0.95)
	muzzle.visible = false
	muzzle.layers = VIEWMODEL_LAYER
	gun_pivot.add_child(muzzle)

	muzzle_light = OmniLight3D.new()
	muzzle_light.light_color = Color(1.0, 0.75, 0.35)
	muzzle_light.light_energy = 3.0
	muzzle_light.omni_range = 8.0
	muzzle_light.visible = false
	muzzle.add_child(muzzle_light)


func _gun_box(size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = 0.4
	mat.roughness = 0.5
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = VIEWMODEL_LAYER
	gun_pivot.add_child(mi)
	return mi


# ---------------------------------------------------------------- health

## Called at the start of each wave. Returns the name of a newly unlocked weapon, or "".
func unlock_for_wave(wave: int) -> String:
	var newly := ""
	for i in WEAPONS.size():
		if i >= unlocked_count and wave >= WEAPONS[i]["unlock_wave"]:
			unlocked_count = i + 1
			newly = "%s (press %d)" % [WEAPONS[i]["name"], i + 1]
	if newly != "":
		stats_changed.emit()
	return newly


func take_damage(amount: float) -> void:
	if dead or invulnerable > 0.0:
		return
	health = maxf(health - amount, 0.0)
	invulnerable = 0.3
	damaged.emit()
	stats_changed.emit()
	if health <= 0.0:
		dead = true
		died.emit()


func heal(amount: float) -> void:
	if dead:
		return
	health = minf(health + amount, max_health)
	stats_changed.emit()


func get_weapon_text() -> String:
	var w: Dictionary = WEAPONS[weapon_index]
	var text := "%s   %d / %d" % [w["name"], ammo[weapon_index], w["mag"]]
	if reload_timer > 0.0:
		text += "   RELOADING"
	var owned := []
	for i in WEAPONS.size():
		if i < unlocked_count:
			owned.append("[%d] %s" % [i + 1, WEAPONS[i]["name"]])
		else:
			owned.append("[%d] wave %d" % [i + 1, WEAPONS[i]["unlock_wave"]])
	return text + "\n" + "   ".join(owned)
