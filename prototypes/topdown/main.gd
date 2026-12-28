extends Node2D
## Game manager: builds the arena, runs the endless wave loop, tracks score.
## Everything (player, zombies, HUD) is created from code, so main.tscn is just
## a single node with this script attached.

const PlayerScript = preload("res://prototypes/topdown/player.gd")
const ZombieScript = preload("res://prototypes/topdown/zombie.gd")
const PickupScript = preload("res://prototypes/topdown/pickup.gd")
const HudScript = preload("res://prototypes/topdown/hud.gd")

const ARENA := Rect2(-1200, -800, 2400, 1600)
const WALL_THICKNESS := 40.0
const SAVE_PATH := "user://highscore.save"
const LAYER_WALLS := 1
const HEALTH_DROP_CHANCE := 0.08

var world: Node2D
var player
var hud
var camera: Camera2D

var wave := 0
var zombies_to_spawn := 0
var zombies_alive := 0
var spawn_timer := 0.0
var break_timer := 2.5
var score := 0
var kills := 0
var high_score := 0
var is_game_over := false
var shake := 0.0
var wall_rects: Array[Rect2] = []
var obstacles: Array[Rect2] = []
var splats: Array = [] # each entry: [position, radius]


func _ready() -> void:
	# Main keeps running while paused so it can un-pause; the World node pauses.
	process_mode = Node.PROCESS_MODE_ALWAYS
	randomize()
	_setup_input()
	_load_high_score()

	world = Node2D.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	_build_arena()

	player = PlayerScript.new()
	player.name = "Player"
	world.add_child(player)
	player.died.connect(_on_player_died)
	player.stats_changed.connect(_update_hud)
	player.damaged.connect(func(): add_shake(7.0))

	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	camera.limit_left = int(ARENA.position.x - WALL_THICKNESS)
	camera.limit_top = int(ARENA.position.y - WALL_THICKNESS)
	camera.limit_right = int(ARENA.end.x + WALL_THICKNESS)
	camera.limit_bottom = int(ARENA.end.y + WALL_THICKNESS)
	player.add_child(camera)

	hud = HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	hud.show_message("SURVIVE\nWASD move  ·  Mouse aim  ·  Click shoot", 3.0)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_update_hud()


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

	shake = move_toward(shake, 0.0, 30.0 * delta)
	camera.offset = Vector2(randf_range(-shake, shake), randf_range(-shake, shake))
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
		if spawn_timer <= 0.0:
			_spawn_zombie()
			zombies_to_spawn -= 1
			spawn_timer = maxf(0.12, 0.9 - wave * 0.05)
	elif zombies_alive <= 0:
		_end_wave()


func _start_wave() -> void:
	wave += 1
	zombies_to_spawn = 6 + wave * 4
	spawn_timer = 0.0
	var msg := "Wave %d" % wave
	var unlocked: String = player.unlock_for_wave(wave)
	if unlocked != "":
		msg += "\n%s unlocked!" % unlocked
	hud.show_message(msg, 2.5)
	_update_hud()


func _end_wave() -> void:
	var bonus := wave * 50
	score += bonus
	player.heal(20.0)
	break_timer = 4.0
	hud.show_message("Wave %d cleared!  +%d\n+20 HP" % [wave, bonus], 3.0)
	_update_hud()


func _spawn_zombie() -> void:
	var type := "walker"
	var r := randf()
	if wave >= 4 and r < minf(0.06 + wave * 0.015, 0.25):
		type = "tank"
	elif wave >= 2 and r < minf(0.3 + wave * 0.02, 0.6):
		type = "runner"

	var z = ZombieScript.new()
	z.setup(type, wave, player)
	z.position = _find_spawn_point()
	z.died.connect(_on_zombie_died)
	world.add_child(z)
	zombies_alive += 1


func _find_spawn_point() -> Vector2:
	var inner := ARENA.grow(-60.0)
	for i in 40:
		var p := Vector2(randf_range(inner.position.x, inner.end.x), randf_range(inner.position.y, inner.end.y))
		if p.distance_to(player.global_position) < 650.0:
			continue
		if _point_blocked(p, 40.0):
			continue
		return p
	# Fallback: the arena corner furthest from the player.
	var corners := [inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)]
	var best: Vector2 = corners[0]
	for c in corners:
		if c.distance_to(player.global_position) > best.distance_to(player.global_position):
			best = c
	return best


func _point_blocked(p: Vector2, margin: float) -> bool:
	for rect in obstacles:
		if rect.grow(margin).has_point(p):
			return true
	return false


func _on_zombie_died(pos: Vector2, points: int) -> void:
	zombies_alive -= 1
	kills += 1
	score += points
	add_shake(2.5)
	splats.append([pos, randf_range(12.0, 24.0)])
	if splats.size() > 250:
		splats.pop_front()
	queue_redraw()
	if randf() < HEALTH_DROP_CHANCE:
		var pickup = PickupScript.new()
		pickup.position = pos
		# Deferred: we're inside a physics callback (bullet hit), where adding
		# new physics objects directly is not allowed.
		world.add_child.call_deferred(pickup)
	_update_hud()


func _on_player_died() -> void:
	is_game_over = true
	camera.offset = Vector2.ZERO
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
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_HIDDEN


func add_shake(amount: float) -> void:
	shake = minf(shake + amount, 14.0)


func _update_hud() -> void:
	if hud == null or player == null:
		return
	hud.update_stats(player.health, player.max_health, player.get_weapon_text(),
		wave, score, kills, high_score, zombies_alive + zombies_to_spawn)


# ---------------------------------------------------------------- arena

func _build_arena() -> void:
	var t := WALL_THICKNESS
	var a := ARENA
	_add_wall(Rect2(a.position.x - t, a.position.y - t, a.size.x + 2 * t, t), true)
	_add_wall(Rect2(a.position.x - t, a.end.y, a.size.x + 2 * t, t), true)
	_add_wall(Rect2(a.position.x - t, a.position.y, t, a.size.y), true)
	_add_wall(Rect2(a.end.x, a.position.y, t, a.size.y), true)

	# Random crates for cover. Keep the spawn area in the middle clear.
	var tries := 0
	while obstacles.size() < 14 and tries < 300:
		tries += 1
		var size := Vector2(randf_range(60, 160), randf_range(60, 160))
		var pos := Vector2(
			randf_range(a.position.x + 100, a.end.x - 100 - size.x),
			randf_range(a.position.y + 100, a.end.y - 100 - size.y))
		var rect := Rect2(pos, size)
		if rect.grow(250).has_point(Vector2.ZERO):
			continue
		var overlaps := false
		for other in obstacles:
			if other.grow(90).intersects(rect):
				overlaps = true
				break
		if overlaps:
			continue
		_add_wall(rect, false)
	queue_redraw()


func _add_wall(rect: Rect2, is_border: bool) -> void:
	if is_border:
		wall_rects.append(rect)
	else:
		obstacles.append(rect)
	var body := StaticBody2D.new()
	body.collision_layer = LAYER_WALLS
	body.collision_mask = 0
	body.position = rect.get_center()
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	cs.shape = shape
	body.add_child(cs)
	world.add_child(body)


func _draw() -> void:
	draw_rect(ARENA.grow(WALL_THICKNESS + 600), Color(0.04, 0.04, 0.05))
	draw_rect(ARENA, Color(0.15, 0.16, 0.14))
	var grid_col := Color(1, 1, 1, 0.04)
	var x := ARENA.position.x
	while x <= ARENA.end.x:
		draw_line(Vector2(x, ARENA.position.y), Vector2(x, ARENA.end.y), grid_col, 2.0)
		x += 80.0
	var y := ARENA.position.y
	while y <= ARENA.end.y:
		draw_line(Vector2(ARENA.position.x, y), Vector2(ARENA.end.x, y), grid_col, 2.0)
		y += 80.0
	for s in splats:
		draw_circle(s[0], s[1], Color(0.4, 0.04, 0.04, 0.55))
	for r in wall_rects:
		draw_rect(r, Color(0.28, 0.28, 0.3))
	for r in obstacles:
		draw_rect(r, Color(0.45, 0.33, 0.2))
		draw_rect(r.grow(-8), Color(0.52, 0.39, 0.24))
		draw_rect(r, Color(0.25, 0.17, 0.1), false, 3.0)


# ---------------------------------------------------------------- setup helpers

func _setup_input() -> void:
	# Input actions are registered from code so there's nothing to configure in
	# the editor. (You can also add them in Project > Project Settings > Input Map.)
	_add_key_action("move_up", [KEY_W, KEY_UP])
	_add_key_action("move_down", [KEY_S, KEY_DOWN])
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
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
