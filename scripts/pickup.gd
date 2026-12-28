extends Area2D
## A medkit dropped by zombies. Walk over it to heal. Disappears after a while.

const LAYER_PLAYER := 2
const LAYER_PICKUPS := 16
const HEAL_AMOUNT := 25.0

var lifetime := 15.0
var t := 0.0


func _ready() -> void:
	collision_layer = LAYER_PICKUPS
	collision_mask = LAYER_PLAYER
	monitorable = false
	var cs := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 18.0
	cs.shape = circle
	add_child(cs)


func _physics_process(delta: float) -> void:
	t += delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()
		return
	visible = lifetime > 3.0 or int(t * 8.0) % 2 == 0 # blink before vanishing
	# Polling overlaps (instead of body_entered) means it still works if you were
	# at full health when you first walked onto it.
	for body in get_overlapping_bodies():
		if body.is_in_group("player") and not body.dead and body.health < body.max_health:
			body.heal(HEAL_AMOUNT)
			queue_free()
			return
	queue_redraw()


func _draw() -> void:
	var y := sin(t * 4.0) * 3.0
	draw_rect(Rect2(-12, -12 + y, 24, 24), Color(0.95, 0.95, 0.95))
	draw_rect(Rect2(-3, -8 + y, 6, 16), Color(0.85, 0.1, 0.1))
	draw_rect(Rect2(-8, -3 + y, 16, 6), Color(0.85, 0.1, 0.1))
