extends Node3D
## The Ascent's ice seal breaking (level.gd places one over the seal).
##
## While someone holds E on the seal, glowing cracks spread across its face
## from the middle out, the ice creaks and chips flake off. When the hold
## completes, shatter() swaps the wall for ~60 shards that burst outward,
## spin, bounce on the floor, then shrink away while a cold mist rolls out.

const Mat = preload("res://scripts/fx/materials.gd")
const Fx = preload("res://scripts/fx/fx.gd")

var size := Vector3(5.0, 4.5, 1.6)
var _cracks: Array = [] # [node, threshold, full length]
var _crack_mat: StandardMaterial3D
var _progress := 0.0
var _shown := 0.0
var _creak_t := 0.0
var _shards: Array = [] # [node, velocity, spin]
var _t := -1.0
var _rng := RandomNumberGenerator.new()
var _ice_mat: StandardMaterial3D


func setup(wall_size: Vector3) -> void:
	size = wall_size
	_rng.seed = 7
	_crack_mat = StandardMaterial3D.new()
	_crack_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_crack_mat.albedo_color = Color(0.75, 0.95, 1.0)
	_crack_mat.emission_enabled = true
	_crack_mat.emission = Color(0.5, 0.9, 1.0)
	_crack_mat.emission_energy_multiplier = 2.5
	# Cracks: branching zig-zag lines out from the middle of the front face.
	var front := size.z * 0.5 + 0.01
	for arm in 9:
		var ang := TAU * float(arm) / 9.0 + _rng.randf_range(-0.2, 0.2)
		var p := Vector2(_rng.randf_range(-0.15, 0.15), _rng.randf_range(-0.1, 0.3))
		var steps := _rng.randi_range(4, 6)
		for k in steps:
			ang += _rng.randf_range(-0.5, 0.5)
			var seg := _rng.randf_range(0.35, 0.6)
			var q := p + Vector2(cos(ang), sin(ang)) * seg
			q.x = clampf(q.x, -size.x * 0.5 + 0.1, size.x * 0.5 - 0.1)
			q.y = clampf(q.y, -size.y * 0.5 + 0.1, size.y * 0.5 - 0.1)
			var th := (float(k) + _rng.randf_range(0.0, 0.6)) / float(steps + 1)
			_crack(p, q, front, th, 0.035 - k * 0.004)
			if _rng.randf() < 0.45: # a side branch
				var ba := ang + _rng.randf_range(0.7, 1.3) * (1.0 if _rng.randf() < 0.5 else -1.0)
				var r := p.lerp(q, 0.5) + Vector2(cos(ba), sin(ba)) * _rng.randf_range(0.2, 0.4)
				_crack(p.lerp(q, 0.5), r, front, th + 0.12, 0.02)
			p = q


func _crack(a: Vector2, b: Vector2, z: float, threshold: float, width: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var length := a.distance_to(b)
	bm.size = Vector3(1.0, maxf(width, 0.012), 0.02)
	mi.mesh = bm
	mi.material_override = _crack_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pivot := Node3D.new() # grows from point a towards b
	pivot.position = Vector3(a.x, a.y, z)
	pivot.rotation.z = (b - a).angle()
	add_child(pivot)
	mi.position = Vector3(0.5, 0, 0)
	pivot.add_child(mi)
	pivot.scale = Vector3(0.0001, 1, 1)
	pivot.visible = false
	_cracks.append([pivot, clampf(threshold, 0.0, 0.95), length])


## 0..1: how far through the hold the breaker is.
func set_progress(f: float) -> void:
	_progress = clampf(f, 0.0, 1.0)


func _process(delta: float) -> void:
	if _t >= 0.0:
		_tick_shards(delta)
		return
	# Cracks catch up with the hold (and slowly heal back if it stops).
	var rate := 3.0 if _progress > _shown else 0.6
	_shown = move_toward(_shown, _progress, delta * rate)
	for c in _cracks:
		var piv: Node3D = c[0]
		var th: float = c[1]
		var grow := clampf((_shown - th) / 0.18, 0.0, 1.0)
		piv.visible = grow > 0.0
		piv.scale.x = maxf(grow * float(c[2]), 0.0001)
	_crack_mat.emission_energy_multiplier = 1.5 + _shown * 4.0 + sin(Time.get_ticks_msec() * 0.02) * _shown * 1.5
	if _progress > 0.05 and _progress < 1.0:
		_creak_t -= delta
		if _creak_t <= 0.0:
			_creak_t = _rng.randf_range(0.35, 0.7) * (1.2 - _progress)
			var at := global_transform * Vector3(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.0, 1.5), size.z * 0.5)
			Sfx.play_3d("glass", at, -14.0 + _progress * 8.0, 0.3, 30.0)
			Fx.burst(get_parent(), at, Color(0.8, 0.95, 1.0), 6)


## The wall goes: shards burst out toward whoever broke it.
func shatter() -> void:
	_t = 0.0
	for c in _cracks:
		(c[0] as Node3D).visible = false
	_ice_mat = StandardMaterial3D.new()
	_ice_mat.albedo_color = Color(0.62, 0.84, 1.0, 0.82)
	_ice_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ice_mat.roughness = 0.04
	_ice_mat.metallic_specular = 1.0
	_ice_mat.rim_enabled = true
	_ice_mat.rim = 0.6
	_ice_mat.emission_enabled = true
	_ice_mat.emission = Color(0.2, 0.45, 0.6)
	_ice_mat.emission_energy_multiplier = 0.6
	var nx := 6
	var ny := 5
	var nz := 2
	for ix in nx:
		for iy in ny:
			for iz in nz:
				var cell := Vector3(size.x / nx, size.y / ny, size.z / nz)
				var c := Vector3(-size.x * 0.5 + cell.x * (ix + 0.5), -size.y * 0.5 + cell.y * (iy + 0.5), -size.z * 0.5 + cell.z * (iz + 0.5))
				var mi := MeshInstance3D.new()
				var shape: PrimitiveMesh = PrismMesh.new() if _rng.randf() < 0.5 else BoxMesh.new()
				var sz := cell * Vector3(_rng.randf_range(0.6, 1.05), _rng.randf_range(0.6, 1.05), _rng.randf_range(0.7, 1.1))
				if shape is PrismMesh:
					(shape as PrismMesh).size = sz
					(shape as PrismMesh).left_to_right = _rng.randf()
				else:
					(shape as BoxMesh).size = sz
				mi.mesh = shape
				mi.material_override = _ice_mat
				mi.position = c + Vector3(_rng.randf_range(-0.05, 0.05), _rng.randf_range(-0.05, 0.05), 0.0)
				mi.rotation = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.6, 0.6))
				add_child(mi)
				# Out from the middle, mostly toward the breaker (+z), and up.
				var out := Vector3(c.x * 0.9, c.y * 0.5 + 1.0, 0.0)
				var v := out * _rng.randf_range(1.2, 2.4) + Vector3(0, _rng.randf_range(1.0, 3.5), _rng.randf_range(3.0, 8.0) * (1.0 if iz == 1 else 0.7))
				var spin := Vector3(_rng.randf_range(-9, 9), _rng.randf_range(-9, 9), _rng.randf_range(-9, 9))
				_shards.append([mi, v, spin])
	var mid := global_position
	Fx.burst(get_parent(), mid, Color(0.75, 0.92, 1.0), 160)
	Fx.burst(get_parent(), mid + global_transform.basis.z * 1.0, Color(0.95, 0.98, 1.0), 80)
	Sfx.play_3d("glass", mid, 10.0, 0.0, 70.0)
	Sfx.play_3d("slam", mid, 6.0, 0.1, 70.0)
	_mist(mid)


func _tick_shards(delta: float) -> void:
	_t += delta
	var floor_y := -size.y * 0.5 + 0.05
	for s in _shards:
		var mi: MeshInstance3D = s[0]
		var v: Vector3 = s[1]
		v.y -= 14.0 * delta
		mi.position += v * delta
		mi.rotation += (s[2] as Vector3) * delta
		if mi.position.y < floor_y:
			mi.position.y = floor_y
			v.y = -v.y * 0.3
			v.x *= 0.6
			v.z *= 0.6
			s[2] = (s[2] as Vector3) * 0.5
			if absf(v.y) < 0.6:
				v.y = 0.0
		s[1] = v
		if _t > 2.2:
			mi.scale = Vector3.ONE * clampf(1.0 - (_t - 2.2) / 1.0, 0.0, 1.0)
	_ice_mat.emission_energy_multiplier = maxf(0.0, 0.6 - _t * 0.2)
	if _t > 3.4:
		queue_free()


## A cold mist rolling out of the broken seal.
func _mist(at: Vector3) -> void:
	var ps := CPUParticles3D.new()
	ps.one_shot = true
	ps.explosiveness = 0.85
	ps.amount = 36
	ps.lifetime = 2.6
	ps.local_coords = false
	ps.direction = Vector3(0, 0.2, 1)
	ps.spread = 70.0
	ps.initial_velocity_min = 1.0
	ps.initial_velocity_max = 4.0
	ps.gravity = Vector3(0, -0.3, 0)
	ps.damping_min = 1.0
	ps.damping_max = 2.0
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	ps.emission_box_extents = Vector3(2.2, 2.0, 0.6)
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, 2.5))
	ps.scale_amount_curve = curve
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 1.6)
	var sm := StandardMaterial3D.new()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.albedo_texture = Mat.radial_texture(1.0)
	sm.vertex_color_use_as_albedo = true
	q.material = sm
	ps.mesh = q
	var grad := Gradient.new()
	grad.set_color(0, Color(0.85, 0.95, 1.0, 0.5))
	grad.set_color(1, Color(0.85, 0.95, 1.0, 0.0))
	ps.color_ramp = grad
	get_parent().add_child(ps)
	ps.global_position = at
	ps.emitting = true
	get_tree().create_timer(3.5).timeout.connect(ps.queue_free)
