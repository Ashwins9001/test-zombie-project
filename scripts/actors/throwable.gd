extends RigidBody3D
## A thrown frag grenade or molotov, a Ripsaw shell or rocket (explode on
## contact), or a gunship missile (fast, straight, smoke trail, huge blast; it
## ignores the gunship that fired it via a collision exception). Every peer simulates its own copy of the
## physics so it looks right everywhere; the HOST's copy decides where it
## detonates and tells everyone (see level.gd: request_throw / _detonate).

const Mat = preload("res://scripts/fx/materials.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const FUSE := 2.2

var kind := "grenade"
var throw_id := 0
var level = null
var _t := 0.0
var _done := false
var _trail: CPUParticles3D = null
const ROCKETS := ["shell", "rocket", "missile"]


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
	collision_mask = 1 if kind not in ROCKETS else 1 | 4 # shells, rockets and missiles also hit enemies
	mass = 0.5
	if kind == "shell":
		gravity_scale = 0.6
	elif kind in ["rocket", "missile"]:
		gravity_scale = 0.0
		lock_rotation = true
	if kind == "missile" and level and level.heli:
		add_collision_exception_with(level.heli)
	contact_monitor = true
	max_contacts_reported = 2
	continuous_cd = true
	var cs := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.06
	cs.shape = shape
	add_child(cs)
	var mi := MeshInstance3D.new()
	if kind == "missile":
		_build_missile(mi)
	elif kind == "rocket":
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
	if kind == "missile" and not _done:
		# Motor: accelerate along the flight line; the plume flickers.
		var v := linear_velocity
		var spd := v.length()
		if spd > 0.1 and spd < MISSILE_TOP_SPEED:
			linear_velocity = v / spd * minf(spd + MISSILE_ACCEL * delta, MISSILE_TOP_SPEED)
		if _plume:
			_plume.scale = Vector3.ONE * randf_range(0.8, 1.2) * clampf(_t * 4.0, 0.3, 1.0)
	if _done or not multiplayer.is_server():
		return
	if kind == "grenade" and _t >= FUSE:
		_detonate()
	elif kind in ROCKETS and _t > 0.05:
		if _t > (5.0 if kind == "missile" else 4.0):
			_detonate()
			return
		var reach := 2.0 if kind == "missile" else 1.3
		for z in get_tree().get_nodes_in_group("zombies"):
			if not z.is_dead() and (z.global_position + Vector3.UP * z.size_scale()).distance_to(global_position) < reach * z.size_scale():
				_detonate()
				return
	elif _t > 6.0:
		_detonate()


func _on_body_entered(_body: Node) -> void:
	if (kind == "molotov" or kind in ROCKETS) and multiplayer.is_server() and not _done and _t > 0.05:
		_detonate()


func _detonate() -> void:
	_done = true
	level.server_detonate(kind, throw_id, global_position)


## The missile: the gunship model's own rail missile (or a bone-white tube
## with a red nose), a long flickering motor plume, a bright light and a thick
## smoke trail. It leaves the rail slowly and the motor kicks it up to full
## speed (see _physics_process), so you watch it streak away. The trail
## particles live in world space (local_coords off), so the smoke hangs in the
## air where the missile has been.
const MISSILE_TOP_SPEED := 85.0
const MISSILE_ACCEL := 140.0
var _plume: Node3D = null


func _build_missile(mi: MeshInstance3D) -> void:
	var dir := linear_velocity.normalized()
	var aim := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT) if dir.length() > 0.1 else Basis.IDENTITY
	var rail: MeshInstance3D = null
	if level and level.heli and not level.heli._missile_nodes.is_empty():
		rail = level.heli._missile_nodes[0]
	if rail and is_instance_valid(rail):
		# The rail mesh sits where it is on the wing in model space: scale it
		# like the model and shift it so its centre is on this body.
		var scl := rail.global_transform.basis.get_scale()
		mi.mesh = rail.mesh
		mi.basis = aim * Basis.from_scale(scl)
		mi.position = -(mi.basis * rail.mesh.get_aabb().get_center())
	else:
		var body_mesh := CylinderMesh.new()
		body_mesh.top_radius = 0.1
		body_mesh.bottom_radius = 0.1
		body_mesh.height = 1.6
		mi.mesh = body_mesh
		mi.material_override = Mat.flat(Color(0.78, 0.74, 0.62), 0.6, 0.2)
		mi.basis = aim * Basis(Vector3.RIGHT, PI / 2.0)
		var nose := MeshInstance3D.new()
		var nm := CylinderMesh.new()
		nm.top_radius = 0.0
		nm.bottom_radius = 0.1
		nm.height = 0.35
		nose.mesh = nm
		nose.material_override = Mat.flat(Color(0.45, 0.08, 0.04), 0.6, 0.2)
		nose.position = Vector3(0, 0.97, 0)
		mi.add_child(nose)
	# Motor plume: a hot core plus two crossed, stretched additive quads.
	_plume = Node3D.new()
	_plume.basis = aim
	_plume.position = -dir * 0.85
	add_child(_plume)
	var core := MeshInstance3D.new()
	var cs := SphereMesh.new()
	cs.radius = 0.2
	cs.height = 0.4
	core.mesh = cs
	core.material_override = Mat.glow(Color(1.0, 0.85, 0.55, 1.0), 14.0)
	_plume.add_child(core)
	var fm: StandardMaterial3D = Mat.glow(Color(1.0, 0.55, 0.2, 0.9), 9.0).duplicate()
	fm.albedo_texture = Mat.radial_texture(0.5)
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	for a in [0.0, PI / 2.0]:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.55, 2.6)
		q.mesh = qm
		q.material_override = fm
		q.rotation = Vector3(PI / 2.0, 0, a)
		q.position = Vector3(0, 0, 1.2) # trailing behind (+z is backwards)
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_plume.add_child(q)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.6, 0.25)
	glow.light_energy = 9.0
	glow.omni_range = 16.0
	_plume.add_child(glow)
	angular_velocity = Vector3.ZERO
	_trail = Fx.smoke_trail(self, -dir * 1.0, true)


## Leave the smoke trail behind in the world when the missile is removed:
## it stops emitting and fades out on its own.
func detach_trail(new_parent: Node) -> void:
	if _trail == null or not is_instance_valid(_trail):
		return
	var xf := _trail.global_transform
	remove_child(_trail)
	new_parent.add_child(_trail)
	_trail.global_transform = xf
	_trail.emitting = false
	get_tree().create_timer(_trail.lifetime + 0.2).timeout.connect(_trail.queue_free)
