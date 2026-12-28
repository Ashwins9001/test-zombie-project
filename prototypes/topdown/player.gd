extends CharacterBody2D
## The player: WASD movement, mouse aiming, shooting, reloading, weapon switching.

signal died
signal damaged
signal stats_changed

const BulletScript = preload("res://prototypes/topdown/bullet.gd")

const RADIUS := 16.0
const SPEED := 260.0
const LAYER_WALLS := 1
const LAYER_PLAYER := 2
const LAYER_ZOMBIES := 4

const WEAPONS := [
	{"name": "Pistol", "damage": 26.0, "rate": 0.22, "mag": 12, "reload": 1.0, "spread": 0.03, "pellets": 1, "bullet_speed": 1300.0, "unlock_wave": 1},
	{"name": "SMG", "damage": 15.0, "rate": 0.075, "mag": 36, "reload": 1.6, "spread": 0.09, "pellets": 1, "bullet_speed": 1400.0, "unlock_wave": 3},
	{"name": "Shotgun", "damage": 16.0, "rate": 0.75, "mag": 6, "reload": 1.9, "spread": 0.32, "pellets": 8, "bullet_speed": 1100.0, "unlock_wave": 5},
]

var max_health := 100.0
var health := 100.0
var dead := false
var weapon_index := 0
var unlocked_count := 1
var ammo: Array[int] = []
var fire_cooldown := 0.0
var reload_timer := 0.0
var hurt_flash := 0.0
var invulnerable := 0.0
var muzzle_flash := 0.0
var aim_dir := Vector2.RIGHT


func _ready() -> void:
	add_to_group("player")
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING # top-down: no gravity/floor
	collision_layer = LAYER_PLAYER
	collision_mask = LAYER_WALLS | LAYER_ZOMBIES
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	cs.shape = circle
	add_child(cs)
	for w in WEAPONS:
		ammo.append(w["mag"])


func _physics_process(delta: float) -> void:
	if dead:
		return

	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity = input * SPEED
	move_and_slide()

	var to_mouse := get_global_mouse_position() - global_position
	if to_mouse.length() > 1.0:
		aim_dir = to_mouse.normalized()

	fire_cooldown -= delta
	hurt_flash -= delta
	invulnerable -= delta
	muzzle_flash -= delta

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
	if Input.is_action_pressed("shoot") and fire_cooldown <= 0.0 and reload_timer <= 0.0:
		_shoot()

	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if dead:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			switch_weapon((weapon_index + 1) % unlocked_count)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			switch_weapon((weapon_index - 1 + unlocked_count) % unlocked_count)


func switch_weapon(i: int) -> void:
	if i >= unlocked_count or i == weapon_index:
		return
	weapon_index = i
	reload_timer = 0.0
	fire_cooldown = 0.15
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
	muzzle_flash = 0.05
	var spread: float = w["spread"]
	var muzzle := global_position + aim_dir * (RADIUS + 12.0)
	for i in int(w["pellets"]):
		var b = BulletScript.new()
		b.setup(muzzle, aim_dir.rotated(randf_range(-spread, spread)), w["bullet_speed"], w["damage"])
		get_parent().add_child(b)
	if ammo[weapon_index] <= 0:
		start_reload()
	stats_changed.emit()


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
	hurt_flash = 0.15
	invulnerable = 0.25
	damaged.emit()
	stats_changed.emit()
	if health <= 0.0:
		dead = true
		velocity = Vector2.ZERO
		queue_redraw()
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


func _draw() -> void:
	if dead:
		draw_circle(Vector2.ZERO, RADIUS, Color(0.3, 0.08, 0.08))
		return
	var body := Color(0.25, 0.55, 0.95)
	if hurt_flash > 0.0:
		body = Color(1.0, 0.35, 0.35)
	var gun_len := RADIUS + 12.0
	draw_line(Vector2.ZERO, aim_dir * gun_len, Color(0.12, 0.12, 0.12), 7.0)
	draw_circle(Vector2.ZERO, RADIUS, body)
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 24, Color(0.1, 0.2, 0.4), 2.0)
	draw_circle(aim_dir * 5.0, 6.0, Color(0.95, 0.8, 0.65))
	if muzzle_flash > 0.0:
		draw_circle(aim_dir * (gun_len + 4.0), 7.0, Color(1.0, 0.9, 0.4))
	if reload_timer > 0.0:
		var total: float = WEAPONS[weapon_index]["reload"]
		var pct := 1.0 - reload_timer / total
		draw_rect(Rect2(-20, -34, 40, 5), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(-20, -34, 40 * pct, 5), Color(1.0, 0.85, 0.3))
