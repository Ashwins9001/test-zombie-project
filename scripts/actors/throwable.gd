extends RigidBody3D
## A thrown frag grenade or molotov, or a Ripsaw shell (explodes on contact). Every peer simulates its own copy of the
## physics so it looks right everywhere; the HOST's copy decides where it
## detonates and tells everyone (see level.gd: request_throw / _detonate).

const Mat = preload("res://scripts/fx/materials.gd")
const FUSE := 2.2

var kind := "grenade"
var throw_id := 0
var level = null
var _t := 0.0
var _done := false


func setup(k: String, id: int, origin: Vector3, vel: Vector3, lvl) -> void:
	kind = k
	throw_id = id
	level = lvl
	name = "T%d" % id
	position = origin
	linear_velocity = vel
	angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 if kind not in ["shell", "rocket"] else 1 | 4 # shells and rockets also hit enemies
	mass = 0.5
	if kind == "shell":
		gravity_scale = 0.6
	elif kind == "rocket":
		gravity_scale = 0.0
		lock_rotation = true
	contact_monitor = true
	max_contacts_reported = 2
	continuous_cd = true
	var cs := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.06
	cs.shape = shape
	add_child(cs)
	var mi := MeshInstance3D.new()
	if kind == "rocket":
		var body_mesh := CylinderMesh.new()
		body_mesh.top_radius = 0.05
		body_mesh.bottom_radius = 0.05
		body_mesh.height = 0.5
		mi.mesh = body_mesh
		mi.material_override = Mat.flat(Color(0.3, 0.33, 0.22), 0.5, 0.5)
		var dir := linear_velocity.normalized()
		if dir.length() > 0.1:
			mi.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT) * Basis(Vector3.RIGHT, PI / 2.0)
		var flame := MeshInstance3D.new() # rocket motor glow at the back
		var fs := SphereMesh.new()
		fs.radius = 0.09
		fs.height = 0.18
		flame.mesh = fs
		flame.material_override = Mat.glow(Color(1.0, 0.6, 0.2, 1.0), 8.0)
		flame.position = -dir * 0.3
		add_child(flame)
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.6, 0.25)
		glow.light_energy = 3.0
		glow.omni_range = 7.0
		glow.position = -dir * 0.35
		add_child(glow)
		angular_velocity = Vector3.ZERO
	elif kind == "shell":
		var sh := CylinderMesh.new()
		sh.top_radius = 0.035
		sh.bottom_radius = 0.045
		sh.height = 0.16
		mi.mesh = sh
		mi.material_override = Mat.flat(Color(0.6, 0.45, 0.1), 0.4, 0.7)
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.6, 0.2)
		glow.light_energy = 1.0
		glow.omni_range = 3.0
		add_child(glow)
		angular_velocity = Vector3.ZERO
	elif kind == "grenade":
		var s := SphereMesh.new()
		s.radius = 0.055
		s.height = 0.13
		mi.mesh = s
		mi.material_override = Mat.flat(Color(0.2, 0.24, 0.15), 0.6, 0.3)
	else:
		var c := CylinderMesh.new()
		c.top_radius = 0.025
		c.bottom_radius = 0.045
		c.height = 0.25
		mi.mesh = c
		mi.material_override = Mat.flat(Color(0.25, 0.35, 0.15, 0.8), 0.1, 0.0)
		var rag := OmniLight3D.new() # the burning rag
		rag.light_color = Color(1.0, 0.55, 0.2)
		rag.light_energy = 1.5
		rag.omni_range = 4.0
		add_child(rag)
	add_child(mi)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	_t += delta
	if _done or not multiplayer.is_server():
		return
	if kind == "grenade" and _t >= FUSE:
		_detonate()
	elif kind in ["shell", "rocket"] and _t > 0.05:
		if _t > 4.0:
			_detonate()
			return
		for z in get_tree().get_nodes_in_group("zombies"):
			if not z.is_dead() and (z.global_position + Vector3.UP * z.size_scale()).distance_to(global_position) < 1.3 * z.size_scale():
				_detonate()
				return
	elif _t > 6.0:
		_detonate()


func _on_body_entered(_body: Node) -> void:
	if kind in ["molotov", "shell", "rocket"] and multiplayer.is_server() and not _done and _t > 0.05:
		_detonate()


func _detonate() -> void:
	_done = true
	level.server_detonate(kind, throw_id, global_position)
