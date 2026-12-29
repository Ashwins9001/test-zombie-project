extends RefCounted
## Visual effects: blood, sparks, tracers, decals, explosions, fire and gas.
## All functions are static: Fx.blood(parent, position, normal).
## Effects are purely cosmetic and run locally on each peer.

const Mat = preload("res://scripts/fx/materials.gd")
const MAX_DECALS := 80

static var _decals: Array = []


static func _particles(parent: Node, pos: Vector3, amount: int, lifetime: float, mat: Material, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = lifetime
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = mat
	p.mesh = quad
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


static func _billboard_mat(color: Color, additive: bool) -> StandardMaterial3D:
	var m: StandardMaterial3D = Mat.glow(color, 3.0 if additive else 1.0, additive).duplicate()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = Mat.radial_texture(0.8)
	m.vertex_color_use_as_albedo = true
	if not additive:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.emission_enabled = false
	return m


static var _blood_mat: StandardMaterial3D
static var _spark_mat: StandardMaterial3D
static var _dust_mat: StandardMaterial3D
static var _smoke_mat: StandardMaterial3D
static var _fire_mat: StandardMaterial3D
static var _gas_mat: StandardMaterial3D


static func _init_mats() -> void:
	if _blood_mat:
		return
	_blood_mat = _billboard_mat(Color(0.35, 0.02, 0.02, 0.95), false)
	_spark_mat = _billboard_mat(Color(1.0, 0.75, 0.35, 1.0), true)
	_dust_mat = _billboard_mat(Color(0.45, 0.42, 0.38, 0.5), false)
	_smoke_mat = _billboard_mat(Color(0.08, 0.08, 0.08, 0.55), false)
	_fire_mat = _billboard_mat(Color(1.0, 0.45, 0.12, 1.0), true)
	_gas_mat = _billboard_mat(Color(0.35, 0.5, 0.15, 0.35), false)


static var _burst_mats := {}


## A puff of glowing static motes in any colour (phaser blinks, missile smoke).
static func burst(parent: Node, pos: Vector3, color: Color, amount: int = 30) -> Node3D:
	if parent == null:
		return null
	if not _burst_mats.has(color):
		_burst_mats[color] = _billboard_mat(color, true)
	var p := _particles(parent, pos, amount, 0.7, _burst_mats[color], 0.09)
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0, 1.5, 0)
	p.damping_min = 3.0
	p.damping_max = 5.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 2.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.3, 0.9, 0.3)
	return p


## A spray of blood where a bullet hits flesh.
static func blood(parent: Node, pos: Vector3, dir: Vector3) -> void:
	_init_mats()
	var p := _particles(parent, pos, 30, 0.75, _blood_mat, 0.07)
	p.direction = -dir
	p.spread = 40.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.5
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.8


## A chainsaw / greatsword hit: a heavy spray of blood, flesh chunks that
## tumble and fall, and a splat on the ground.
static func gore(parent: Node, pos: Vector3, dir: Vector3) -> void:
	_init_mats()
	var p := _particles(parent, pos, 40, 0.9, _blood_mat, 0.09)
	p.direction = dir
	p.spread = 55.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 8.0
	p.gravity = Vector3(0, -12.0, 0)
	var c := CPUParticles3D.new()
	c.one_shot = true
	c.explosiveness = 0.95
	c.amount = 10
	c.lifetime = 1.4
	c.local_coords = false
	var bm := BoxMesh.new()
	bm.size = Vector3(0.07, 0.05, 0.06)
	bm.material = Mat.flat(Color(0.25, 0.02, 0.02), 0.3, 0.0)
	c.mesh = bm
	c.direction = dir + Vector3.UP * 0.6
	c.spread = 50.0
	c.initial_velocity_min = 2.5
	c.initial_velocity_max = 6.0
	c.angular_velocity_min = -600.0
	c.angular_velocity_max = 600.0
	c.gravity = Vector3(0, -14.0, 0)
	parent.add_child(c)
	c.global_position = pos
	c.emitting = true
	c.finished.connect(c.queue_free)
	if randf() < 0.5:
		blood_decal(parent, Vector3(pos.x, 0.02, pos.z) + Vector3(dir.x, 0, dir.z) * 0.8, randf_range(0.8, 1.6))


## Blood pumping out of a wound (a severed neck) for a couple of seconds.
## Attached to `node`, so it follows the falling body.
static func blood_fountain(node: Node3D, duration: float = 2.0) -> void:
	_init_mats()
	var p := CPUParticles3D.new()
	p.amount = 60
	p.lifetime = 0.8
	p.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2(0.08, 0.08)
	quad.material = _blood_mat
	p.mesh = quad
	p.direction = Vector3.UP
	p.spread = 22.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0, -10.0, 0)
	node.add_child(p)
	p.emitting = true
	node.get_tree().create_timer(duration).timeout.connect(func():
		if is_instance_valid(p):
			p.emitting = false
			node.get_tree().create_timer(1.0).timeout.connect(p.queue_free))


## Sparks and dust where a bullet hits a wall.
static func impact(parent: Node, pos: Vector3, normal: Vector3) -> void:
	_init_mats()
	var p := _particles(parent, pos, 6, 0.25, _spark_mat, 0.04)
	p.direction = normal
	p.spread = 40.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0, -9.8, 0)
	var d := _particles(parent, pos, 5, 0.8, _dust_mat, 0.25)
	d.direction = normal
	d.spread = 30.0
	d.initial_velocity_min = 0.3
	d.initial_velocity_max = 1.0
	d.gravity = Vector3(0, 0.2, 0)
	d.scale_amount_min = 0.5
	d.scale_amount_max = 1.5


## A blood splat decal projected onto the ground.
static func blood_decal(parent: Node, pos: Vector3, size: float = 1.4) -> void:
	var decal := Decal.new()
	decal.texture_albedo = Mat.splat_texture(randi() % 4)
	decal.size = Vector3(size, 1.0, size)
	decal.cull_mask = 1 # only project onto world geometry (layer 1)
	decal.upper_fade = 0.2
	decal.lower_fade = 0.2
	parent.add_child(decal)
	decal.global_position = Vector3(pos.x, pos.y + 0.3, pos.z)
	decal.rotation.y = randf() * TAU
	_decals.append(decal)
	while _decals.size() > MAX_DECALS:
		var old = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()


## A short bright streak along a bullet's path.
static func tracer(parent: Node, from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 1.0:
		return
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.012, 0.012, minf(length, 6.0))
	mi.mesh = box
	mi.material_override = Mat.glow(Color(1.0, 0.8, 0.45, 0.8), 4.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var dir := (to - from).normalized()
	mi.global_position = from + dir * minf(length, 6.0) * 0.5
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	mi.look_at(mi.global_position + dir, up)
	var tween := mi.create_tween()
	tween.tween_property(mi, "global_position", to - dir * minf(length, 6.0) * 0.5, minf(length / 300.0, 0.15))
	tween.tween_callback(mi.queue_free)


## Fireball, smoke, a flash of light and a scorch.
static func explosion(parent: Node, pos: Vector3) -> void:
	_init_mats()
	var f := _particles(parent, pos + Vector3.UP * 0.5, 30, 0.7, _fire_mat, 1.2)
	f.direction = Vector3.UP
	f.spread = 180.0
	f.initial_velocity_min = 2.0
	f.initial_velocity_max = 7.0
	f.gravity = Vector3(0, 2.0, 0)
	f.damping_min = 4.0
	f.damping_max = 6.0
	f.scale_amount_min = 0.6
	f.scale_amount_max = 1.6
	var s := _particles(parent, pos + Vector3.UP, 20, 2.5, _smoke_mat, 2.0)
	s.direction = Vector3.UP
	s.spread = 60.0
	s.initial_velocity_min = 1.0
	s.initial_velocity_max = 3.0
	s.gravity = Vector3(0, 0.8, 0)
	s.damping_min = 1.0
	s.damping_max = 2.0
	s.scale_amount_min = 1.0
	s.scale_amount_max = 2.5
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 12.0
	light.omni_range = 16.0
	parent.add_child(light)
	light.global_position = pos + Vector3.UP
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, 0.6)
	tween.tween_callback(light.queue_free)
	var scorch := Decal.new()
	scorch.texture_albedo = Mat.radial_texture(0.6)
	scorch.modulate = Color(0.02, 0.02, 0.02, 0.85)
	scorch.size = Vector3(4, 2, 4)
	scorch.cull_mask = 1
	parent.add_child(scorch)
	scorch.global_position = pos
	_decals.append(scorch)


## A continuous smoke trail behind a missile (world-space particles, so the
## smoke stays where it was puffed out and slowly spreads and rises).
## heavy = a thick, long-lasting trail (gunship missiles).
static func smoke_trail(parent: Node3D, offset: Vector3, heavy: bool = false) -> CPUParticles3D:
	_init_mats()
	var p := CPUParticles3D.new()
	p.amount = 220 if heavy else 70
	p.lifetime = 3.2 if heavy else 1.8
	p.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2(1.5, 1.5) if heavy else Vector2(0.7, 0.7)
	quad.material = _dust_mat
	p.mesh = quad
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.8
	p.gravity = Vector3(0, 0.4, 0)
	p.damping_min = 0.5
	p.damping_max = 1.0
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.6
	var curve := Curve.new() # puffs grow as they age
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 2.2))
	p.scale_amount_curve = curve
	var grad := Gradient.new() # and fade out
	grad.set_color(0, Color(1, 1, 1, 0.9))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = grad
	p.position = offset
	parent.add_child(p)
	p.emitting = true
	return p


## A big blast (gunship missile): three overlapping explosions, a rising
## fireball, a shower of sparks and a bright flash that lights the block.
static func big_blast(parent: Node, pos: Vector3) -> void:
	_init_mats()
	explosion(parent, pos)
	explosion(parent, pos + Vector3(1.2, 0.8, 0.4))
	explosion(parent, pos + Vector3(-0.9, 1.5, -0.7))
	var ball := _particles(parent, pos + Vector3.UP * 1.5, 40, 1.4, _fire_mat, 2.4)
	ball.direction = Vector3.UP
	ball.spread = 35.0
	ball.initial_velocity_min = 3.0
	ball.initial_velocity_max = 9.0
	ball.gravity = Vector3(0, 3.0, 0)
	ball.damping_min = 2.0
	ball.damping_max = 4.0
	ball.scale_amount_min = 1.0
	ball.scale_amount_max = 2.5
	var sp := _particles(parent, pos + Vector3.UP * 0.5, 60, 1.2, _spark_mat, 0.15)
	sp.direction = Vector3.UP
	sp.spread = 90.0
	sp.initial_velocity_min = 8.0
	sp.initial_velocity_max = 18.0
	sp.gravity = Vector3(0, -12.0, 0)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.35)
	light.light_energy = 30.0
	light.omni_range = 40.0
	parent.add_child(light)
	light.global_position = pos + Vector3.UP * 2.0
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, 0.9)
	tween.tween_callback(light.queue_free)


## A burning area (molotov, burning car). Returns the node so callers can free it.
static func fire(parent: Node, pos: Vector3, radius: float, with_light: bool = true) -> Node3D:
	_init_mats()
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos
	var p := CPUParticles3D.new()
	p.amount = int(clampf(radius * 18.0, 12, 60))
	p.lifetime = 0.9
	var quad := QuadMesh.new()
	quad.size = Vector2(0.7, 0.9)
	quad.material = _fire_mat
	p.mesh = quad
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = 15.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 2.2
	p.gravity = Vector3(0, 1.5, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 0.0))
	p.scale_amount_curve = curve
	root.add_child(p)
	p.position.y = 0.2
	var smoke := CPUParticles3D.new()
	smoke.amount = 10
	smoke.lifetime = 3.0
	var sq := QuadMesh.new()
	sq.size = Vector2(1.6, 1.6)
	sq.material = _smoke_mat
	smoke.mesh = sq
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = radius * 0.6
	smoke.direction = Vector3.UP
	smoke.spread = 10.0
	smoke.initial_velocity_min = 1.0
	smoke.initial_velocity_max = 2.0
	smoke.scale_amount_min = 1.0
	smoke.scale_amount_max = 2.5
	root.add_child(smoke)
	smoke.position.y = 1.5
	if with_light:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.5, 0.2)
		light.light_energy = 3.0
		light.omni_range = 9.0 + radius * 2.0
		light.position.y = 1.0
		light.set_script(preload("res://scripts/fx/flicker.gd"))
		root.add_child(light)
	return root


## A lingering cloud of toxic gas (the Bloater's death).
static func gas_cloud(parent: Node, pos: Vector3, duration: float) -> void:
	_init_mats()
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = 2.5
	var quad := QuadMesh.new()
	quad.size = Vector2(2.2, 2.2)
	quad.material = _gas_mat
	p.mesh = quad
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 3.0
	p.direction = Vector3.UP
	p.spread = 90.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.8
	p.gravity = Vector3(0, 0.1, 0)
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.8
	parent.add_child(p)
	p.global_position = pos + Vector3.UP
	var tween := p.create_tween()
	tween.tween_interval(duration)
	tween.tween_callback(func(): p.emitting = false)
	tween.tween_interval(3.0)
	tween.tween_callback(p.queue_free)
