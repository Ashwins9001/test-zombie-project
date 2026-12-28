extends CharacterBody2D
## A zombie that shambles toward the player and hurts them on contact.
## Three types: walker (basic), runner (fast, fragile), tank (slow, huge HP).

signal died(pos: Vector2, points: int)

const LAYER_WALLS := 1
const LAYER_PLAYER := 2
const LAYER_ZOMBIES := 4
const PLAYER_RADIUS := 16.0

const TYPES := {
	"walker": {"hp": 50.0, "speed": 80.0, "damage": 10.0, "radius": 15.0, "color": Color(0.36, 0.62, 0.3), "points": 10, "mass": 1.0},
	"runner": {"hp": 28.0, "speed": 160.0, "damage": 6.0, "radius": 12.0, "color": Color(0.72, 0.74, 0.28), "points": 15, "mass": 0.7},
	"tank": {"hp": 280.0, "speed": 52.0, "damage": 25.0, "radius": 25.0, "color": Color(0.45, 0.3, 0.55), "points": 50, "mass": 4.0},
}

var target # the player node
var max_hp := 50.0
var hp := 50.0
var speed := 80.0
var damage := 10.0
var radius := 15.0
var color := Color.GREEN
var points := 10
var mass := 1.0
var attack_cooldown := 0.0
var flash := 0.0
var knockback := Vector2.ZERO
var wobble := 0.0
var facing := Vector2.RIGHT
var dying := false


## Call before adding to the tree. Zombies get tougher and faster every wave.
func setup(type_name: String, wave: int, player) -> void:
	var t: Dictionary = TYPES[type_name]
	max_hp = t["hp"] * (1.0 + 0.12 * (wave - 1))
	hp = max_hp
	speed = t["speed"] * minf(1.0 + 0.025 * (wave - 1), 1.6) * randf_range(0.9, 1.1)
	damage = t["damage"]
	radius = t["radius"]
	color = t["color"]
	points = t["points"]
	mass = t["mass"]
	target = player
	wobble = randf() * TAU


func _ready() -> void:
	add_to_group("zombies")
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	collision_layer = LAYER_ZOMBIES
	collision_mask = LAYER_WALLS | LAYER_PLAYER | LAYER_ZOMBIES
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	cs.shape = circle
	add_child(cs)


func _physics_process(delta: float) -> void:
	attack_cooldown -= delta
	flash -= delta
	if target == null or not is_instance_valid(target):
		return

	var to_target: Vector2 = target.global_position - global_position
	var dist := to_target.length()
	if dist > 0.01:
		facing = to_target / dist
	wobble += delta * 3.0
	var move_dir := facing.rotated(sin(wobble) * 0.3)
	velocity = move_dir * speed + knockback
	knockback = knockback.move_toward(Vector2.ZERO, 1200.0 * delta)
	move_and_slide()

	if dist < radius + PLAYER_RADIUS + 6.0 and attack_cooldown <= 0.0 and not target.dead:
		target.take_damage(damage)
		attack_cooldown = 0.8

	queue_redraw()


func take_hit(amount: float, from_dir: Vector2) -> void:
	if dying:
		return
	hp -= amount
	flash = 0.08
	knockback += from_dir * (140.0 / mass)
	if hp <= 0.0:
		dying = true
		died.emit(global_position, points)
		queue_free()


func _draw() -> void:
	var body := color
	if flash > 0.0:
		body = Color.WHITE
	var side := facing.orthogonal()
	var arm_col := color.darkened(0.3)
	var arm_w := radius * 0.35
	draw_line(side * radius * 0.7, side * radius * 0.7 + facing * radius * 1.1, arm_col, arm_w)
	draw_line(-side * radius * 0.7, -side * radius * 0.7 + facing * radius * 1.1, arm_col, arm_w)
	draw_circle(Vector2.ZERO, radius, body)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 24, color.darkened(0.5), 2.0)
	var eye_base := facing * radius * 0.45
	draw_circle(eye_base + side * radius * 0.3, radius * 0.15, Color(1.0, 0.15, 0.1))
	draw_circle(eye_base - side * radius * 0.3, radius * 0.15, Color(1.0, 0.15, 0.1))
	if hp < max_hp:
		var w := radius * 2.0
		draw_rect(Rect2(-radius, -radius - 10, w, 4), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(-radius, -radius - 10, w * hp / max_hp, 4), Color(0.9, 0.2, 0.2))
