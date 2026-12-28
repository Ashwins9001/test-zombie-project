extends Area2D
## A bullet that flies straight, damages the first zombie it touches, and stops at walls.

const LAYER_WALLS := 1
const LAYER_ZOMBIES := 4
const LAYER_BULLETS := 8

var direction := Vector2.RIGHT
var speed := 1200.0
var damage := 25.0
var lifetime := 1.0
var spent := false


func setup(pos: Vector2, dir: Vector2, spd: float, dmg: float) -> void:
	position = pos
	direction = dir
	speed = spd
	damage = dmg
	rotation = dir.angle()


func _ready() -> void:
	collision_layer = LAYER_BULLETS
	collision_mask = LAYER_WALLS | LAYER_ZOMBIES
	monitorable = false
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 4.0
	cs.shape = circle
	add_child(cs)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	position += direction * speed * delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func _on_body_entered(body: Node) -> void:
	if spent:
		return
	spent = true
	if body.has_method("take_hit"):
		body.take_hit(damage, direction)
	queue_free()


func _draw() -> void:
	draw_line(Vector2(-12, 0), Vector2(4, 0), Color(1.0, 0.85, 0.35), 3.0)
