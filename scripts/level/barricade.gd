extends StaticBody3D
## A barricade a survivor builds with B: planks and scrap metal, 3.2 m wide and
## chest high, so you can shoot over it but enemies have to stop and smash it.
##
## It's a StaticBody3D on the world layer, so players and enemies collide with
## it. The navigation mesh is NOT rebaked when one goes up, on purpose: enemies
## keep walking their old path straight into it and then claw at it (see
## zombie.gd: _attack_barricade) instead of calmly walking around.
##
## Health lives on the host. Every hit is sent to all players (level.gd:
## _barricade_hit) so the planks visibly splinter and tilt as it weakens, and
## it collapses at 0.

const Mat = preload("res://scripts/fx/materials.gd")

const WIDTH := 3.2
const HEIGHT := 1.25
const DEPTH := 0.35
const MAX_HP := 600.0

var hp := MAX_HP
var width := WIDTH # narrower when bolted onto a vehicle
var _planks: Array = []


func _ready() -> void:
	add_to_group("barricades")
	collision_layer = 1
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, HEIGHT, DEPTH)
	cs.shape = shape
	cs.position.y = HEIGHT * 0.5
	add_child(cs)
	var wood := Mat.surface("weathered_planks", 1.0, Color(0.7, 0.58, 0.45))
	var metal := Mat.surface("corrugated_iron_02", 1.5, Color(0.5, 0.48, 0.45), 0.7, 0.6)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	for i in 4: # horizontal planks, slightly crooked
		var p := _box(Vector3(rng.randf_range(-0.1, 0.1), 0.2 + i * 0.3, 0.0), Vector3(width + rng.randf_range(-0.2, 0.2) * width / WIDTH, 0.22, 0.08), wood)
		p.rotation.z = rng.randf_range(-0.06, 0.06)
		_planks.append(p)
	for x in [-width * 0.4, 0.0, width * 0.4]: # posts
		_box(Vector3(x, HEIGHT * 0.5, -0.12), Vector3(0.14, HEIGHT + 0.1, 0.14), wood)
	_box(Vector3(rng.randf_range(-0.6, 0.6), 0.55, 0.08), Vector3(1.4, 0.9, 0.03), metal).rotation.z = rng.randf_range(-0.2, 0.2) # scrap sheet
	# Feet so it reads as braced.
	for x in [-width * 0.4, width * 0.4]:
		var brace := _box(Vector3(x, 0.4, -0.4), Vector3(0.1, 0.9, 0.1), wood)
		brace.rotation.x = 0.7


func _box(pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


## Everyone: show damage. Planks fall away as health drops.
func show_hp(new_hp: float) -> void:
	hp = new_hp
	var frac := hp / MAX_HP
	for i in _planks.size():
		var p: MeshInstance3D = _planks[i]
		# Plank i drops off once health falls below its threshold.
		var gone := frac < float(i + 1) / (_planks.size() + 1)
		p.visible = not gone
		p.rotation.z += randf_range(-0.05, 0.05)
	position.x += randf_range(-0.02, 0.02) # shudder
