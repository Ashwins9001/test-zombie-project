extends Area3D
## A spinning medkit dropped by zombies. Walk into it to heal. Vanishes after a while.

const LAYER_PLAYER := 2
const HEAL_AMOUNT := 30.0

var lifetime := 20.0
var t := 0.0
var visual: Node3D


func _ready() -> void:
	collision_layer = 0
	collision_mask = LAYER_PLAYER
	monitorable = false
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.9
	cs.shape = sphere
	cs.position.y = 0.6
	add_child(cs)

	visual = Node3D.new()
	add_child(visual)
	_box(Vector3(0.5, 0.35, 0.5), Vector3.ZERO, Color(0.95, 0.95, 0.95), 0.0)
	_box(Vector3(0.12, 0.37, 0.36), Vector3.ZERO, Color(0.9, 0.08, 0.08), 1.5)
	_box(Vector3(0.36, 0.37, 0.12), Vector3.ZERO, Color(0.9, 0.08, 0.08), 1.5)
	var light := OmniLight3D.new()
	light.light_color = Color(0.4, 1.0, 0.5)
	light.light_energy = 1.2
	light.omni_range = 3.0
	visual.add_child(light)


func _box(size: Vector3, pos: Vector3, color: Color, glow: float) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = glow
	mi.material_override = mat
	mi.position = pos
	visual.add_child(mi)


func _physics_process(delta: float) -> void:
	t += delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()
		return
	visual.position.y = 0.6 + sin(t * 3.0) * 0.12
	visual.rotation.y = t * 1.5
	visual.visible = lifetime > 4.0 or int(t * 8.0) % 2 == 0 # blink before vanishing
	# Polling overlaps (instead of body_entered) means it still works if you were
	# at full health when you first walked into it.
	for body in get_overlapping_bodies():
		if body.is_in_group("player") and not body.dead and body.health < body.max_health:
			body.heal(HEAL_AMOUNT)
			queue_free()
			return
