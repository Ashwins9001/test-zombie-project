extends Node3D
## 3D first-person game manager: builds the night-time arena, runs the endless
## wave loop and tracks score. Everything is created from code, so main.tscn is
## just one Node3D with this script attached.

const PlayerScript = preload("res://prototypes/arena3d/player.gd")
const ZombieScript = preload("res://prototypes/arena3d/zombie.gd")
const PickupScript = preload("res://prototypes/arena3d/pickup.gd")
const HudScript = preload("res://prototypes/arena3d/hud.gd")

const ARENA_HALF := 60.0 # the arena spans -60..60 metres on X and Z
const WALL_HEIGHT := 5.0
const SAVE_PATH := "user://highscore_fps.save"
const LAYER_WORLD := 1
const MAX_ALIVE := 40
const HEALTH_DROP_CHANCE := 0.1

var world: Node3D
var player
var hud

var wave := 0
var zombies_to_spawn := 0
var zombies_alive := 0
var spawn_timer := 0.0
var break_timer := 3.0
var score := 0
var kills := 0
var high_score := 0
var is_game_over := false
var obstacles: Array[AABB] = []
var _materials := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # keeps running while paused so it can un-pause
	randomize()
	_setup_input()
	_load_high_score()

	world = Node3D.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	_build_environment()
	_build_arena()

	player = PlayerScript.new()
	player.name = "Player"
	player.position = Vector3(0, 0.1, 0)
	world.add_child(player)
	player.died.connect(_on_player_died)
	player.stats_changed.connect(_update_hud)
	player.damaged.connect(func(): hud.flash_damage())
	player.hit_confirmed.connect(func(headshot: bool, killed: bool): hud.show_hit(headshot, killed))

	hud = HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	hud.show_message("SURVIVE THE NIGHT", 4.0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	# Clicking the window grabs the mouse again (e.g. after alt-tabbing).
	if event is InputEventMouseButton and event.pressed and not is_game_over and not get_tree().paused:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if is_game_over:
		if Input.is_action_just_pressed("restart") or Input.is_action_just_pressed("reload"):
			get_tree().paused = false
			get_tree().reload_current_scene()
		return

	if Input.is_action_just_pressed("pause"):
		_toggle_pause()
	if get_tree().paused:
		return

	hud.set_capture_hint(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED)
	_update_waves(delta)


# ---------------------------------------------------------------- waves

func _update_waves(delta: float) -> void:
	if break_timer > 0.0:
		break_timer -= delta
		if break_timer <= 0.0:
			_start_wave()
		return

	if zombies_to_spawn > 0:
		spawn_timer -= delta
		if spawn_timer <= 0.0 and zombies_alive < MAX_ALIVE:
			_spawn_zombie()
			zombies_to_spawn -= 1
			spawn_timer = maxf(0.25, 1.4 - wave * 0.08)
	elif zombies_alive <= 0:
		_end_wave()


func _start_wave() -> void:
	wave += 1
	zombies_to_spawn = 5 + wave * 3
	spawn_timer = 0.0
	var msg := "WAVE %d" % wave
	var unlocked: String = player.unlock_for_wave(wave)
	if unlocked != "":
		msg += "\n%s unlocked!" % unlocked
	hud.show_message(msg, 3.0)
	_update_hud()


func _end_wave() -> void:
	var bonus := wave * 50
	score += bonus
	player.heal(25.0)
	break_timer = 5.0
	hud.show_message("Wave %d cleared!  +%d\n+25 HP" % [wave, bonus], 3.5)
	_update_hud()


func _spawn_zombie() -> void:
	var type := "walker"
	var r := randf()
	if wave >= 4 and r < minf(0.05 + wave * 0.015, 0.22):
		type = "tank"
	elif wave >= 2 and r < minf(0.25 + wave * 0.03, 0.55):
		type = "runner"

	var z = ZombieScript.new()
	z.setup(type, wave, player)
	z.position = _find_spawn_point()
	z.rotation.y = randf() * TAU
	z.died.connect(_on_zombie_died)
	world.add_child(z)
	zombies_alive += 1


## A random spot 22-40 m from the player, inside the arena and not inside a crate.
func _find_spawn_point() -> Vector3:
	var limit := ARENA_HALF - 3.0
	var p_pos: Vector3 = player.global_position
	for i in 50:
		var angle := randf() * TAU
		var dist := randf_range(22.0, 40.0)
		var p := Vector3(p_pos.x + cos(angle) * dist, 0.1, p_pos.z + sin(angle) * dist)
		if absf(p.x) > limit or absf(p.z) > limit:
			continue
		if _point_blocked(p):
			continue
		return p
	# Fallback: the arena corner furthest from the player.
	var best := Vector3(limit, 0.1, limit)
	for c in [Vector3(-limit, 0.1, limit), Vector3(limit, 0.1, -limit), Vector3(-limit, 0.1, -limit)]:
		if c.distance_to(p_pos) > best.distance_to(p_pos):
			best = c
	return best


func _point_blocked(p: Vector3) -> bool:
	for box in obstacles:
		if box.grow(1.5).has_point(Vector3(p.x, box.position.y + 0.1, p.z)):
			return true
	return false


func _on_zombie_died(pos: Vector3, points: int) -> void:
	zombies_alive -= 1
	kills += 1
	score += points
	if randf() < HEALTH_DROP_CHANCE:
		var pickup = PickupScript.new()
		pickup.position = Vector3(pos.x, 0.0, pos.z)
		world.add_child.call_deferred(pickup)
	_update_hud()


func _on_player_died() -> void:
	is_game_over = true
	var new_best := score > high_score
	if new_best:
		high_score = score
		_save_high_score()
	hud.show_game_over(score, wave, kills, high_score, new_best)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _toggle_pause() -> void:
	var paused := not get_tree().paused
	get_tree().paused = paused
	hud.set_paused(paused)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


func _update_hud() -> void:
	if hud == null or player == null:
		return
	hud.update_stats(player.health, player.max_health, player.get_weapon_text(),
		wave, score, kills, high_score, zombies_alive + zombies_to_spawn)


# ---------------------------------------------------------------- world building

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.025, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.34, 0.45)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.04, 0.05, 0.07)
	env.fog_density = 0.035
	env.glow_enabled = true # makes zombie eyes and muzzle flashes bloom
	env.glow_intensity = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.65, 0.9)
	moon.light_energy = 0.35
	moon.shadow_enabled = true
	moon.rotation_degrees = Vector3(-50, 30, 0)
	add_child(moon)


func _build_arena() -> void:
	# Ground: an infinite collision plane plus a big textured visual plane.
	var ground := StaticBody3D.new()
	ground.collision_layer = LAYER_WORLD
	ground.collision_mask = 0
	var gshape := CollisionShape3D.new()
	gshape.shape = WorldBoundaryShape3D.new()
	ground.add_child(gshape)
	var gmesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(ARENA_HALF * 2 + 40, ARENA_HALF * 2 + 40)
	gmesh.mesh = plane
	var gmat := StandardMaterial3D.new()
	var noise_tex := NoiseTexture2D.new()
	noise_tex.noise = FastNoiseLite.new()
	noise_tex.seamless = true
	noise_tex.color_ramp = Gradient.new()
	noise_tex.color_ramp.set_color(0, Color(0.12, 0.14, 0.09))
	noise_tex.color_ramp.set_color(1, Color(0.22, 0.24, 0.16))
	gmat.albedo_texture = noise_tex
	gmat.uv1_scale = Vector3(12, 12, 12)
	gmat.roughness = 1.0
	gmesh.material_override = gmat
	ground.add_child(gmesh)
	world.add_child(ground)

	# Border walls.
	var h := ARENA_HALF
	var wall_col := Color(0.3, 0.3, 0.32)
	_add_box(Vector3(0, WALL_HEIGHT / 2, -h - 0.5), Vector3(h * 2 + 2, WALL_HEIGHT, 1), wall_col, false)
	_add_box(Vector3(0, WALL_HEIGHT / 2, h + 0.5), Vector3(h * 2 + 2, WALL_HEIGHT, 1), wall_col, false)
	_add_box(Vector3(-h - 0.5, WALL_HEIGHT / 2, 0), Vector3(1, WALL_HEIGHT, h * 2), wall_col, false)
	_add_box(Vector3(h + 0.5, WALL_HEIGHT / 2, 0), Vector3(1, WALL_HEIGHT, h * 2), wall_col, false)

	# Crates and concrete blocks for cover. The middle stays clear.
	var tries := 0
	var placed := 0
	while placed < 45 and tries < 600:
		tries += 1
		var is_block := randf() < 0.3
		var size: Vector3
		if is_block:
			size = Vector3(randf_range(3, 7), randf_range(2.5, 4.5), randf_range(3, 7))
		else:
			var s := randf_range(1.2, 2.2)
			size = Vector3(s, s, s)
		var pos := Vector3(randf_range(-h + 5, h - 5), size.y / 2, randf_range(-h + 5, h - 5))
		if Vector2(pos.x, pos.z).length() < 10.0:
			continue
		var box := AABB(pos - size / 2, size)
		var overlaps := false
		for other in obstacles:
			if other.grow(3.0).intersects(box):
				overlaps = true
				break
		if overlaps:
			continue
		var col := Color(0.42, 0.42, 0.4) if is_block else Color(0.45, 0.32, 0.18)
		var body := _add_box(pos, size, col, true)
		body.rotation.y = 0.0 if is_block else randf_range(-0.3, 0.3)
		# Sometimes stack a smaller crate on top.
		if not is_block and randf() < 0.35:
			var top := size * 0.7
			_add_box(pos + Vector3(randf_range(-0.2, 0.2), size.y / 2 + top.y / 2, randf_range(-0.2, 0.2)), top, col, false)
		placed += 1

	# A few street lamps for pools of warm light in the dark.
	for i in 8:
		var angle := i * TAU / 8.0 + 0.4
		var lp := Vector3(cos(angle) * 30.0, 0, sin(angle) * 30.0)
		if _point_blocked(lp):
			continue
		_add_lamp(lp)


func _add_box(pos: Vector3, size: Vector3, color: Color, is_obstacle: bool) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _material(color)
	body.add_child(mi)
	world.add_child(body)
	if is_obstacle:
		obstacles.append(AABB(pos - size / 2, size))
	return body


func _add_lamp(pos: Vector3) -> void:
	var pole := _add_box(pos + Vector3(0, 2.5, 0), Vector3(0.18, 5, 0.18), Color(0.15, 0.15, 0.17), true)
	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	bulb.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.4)
	mat.emission_energy_multiplier = 4.0
	mat.albedo_color = Color(1.0, 0.8, 0.5)
	bulb.material_override = mat
	bulb.position = Vector3(0, 2.6, 0)
	pole.add_child(bulb)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.4)
	light.light_energy = 2.5
	light.omni_range = 13.0
	light.position = Vector3(0, 2.4, 0)
	pole.add_child(light)


func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.9
		_materials[color] = m
	return _materials[color]


# ---------------------------------------------------------------- setup helpers

func _setup_input() -> void:
	# Input actions are registered from code so there's nothing to configure in
	# the editor. (You can also add them in Project > Project Settings > Input Map.)
	_add_key_action("move_up", [KEY_W, KEY_UP])
	_add_key_action("move_down", [KEY_S, KEY_DOWN])
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("jump", [KEY_SPACE])
	_add_key_action("sprint", [KEY_SHIFT])
	_add_key_action("reload", [KEY_R])
	_add_key_action("weapon_1", [KEY_1])
	_add_key_action("weapon_2", [KEY_2])
	_add_key_action("weapon_3", [KEY_3])
	_add_key_action("next_weapon", [KEY_Q])
	_add_key_action("pause", [KEY_ESCAPE, KEY_P])
	_add_key_action("restart", [KEY_ENTER, KEY_KP_ENTER])
	if not InputMap.has_action("shoot"):
		InputMap.add_action("shoot")
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("shoot", mb)


func _add_key_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _load_high_score() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if f:
			high_score = f.get_32()


func _save_high_score() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_32(high_score)
