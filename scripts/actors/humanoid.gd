extends Node3D
## A procedural human body: rounded capsules and spheres connected by joint
## nodes (hips -> spine -> neck -> head, shoulders -> elbows -> hands,
## hips -> knees -> feet). Animation is done in code by rotating the joints
## each frame, so there are no animation files.
##
## Used for both zombies (hunched, arms reaching) and survivors (upright,
## holding a gun). Call build(config) once, then animate(delta, speed) every frame.
##
## Orientation: origin at the feet, the body faces -Z (Godot's "forward").

static var _mesh_cache := {}

var hips: Node3D
var spine: Node3D
var neck: Node3D
var head: Node3D
var l_shoulder: Node3D
var l_elbow: Node3D
var r_shoulder: Node3D
var r_elbow: Node3D
var r_hand: Node3D
var l_hip: Node3D
var l_knee: Node3D
var r_hip: Node3D
var r_knee: Node3D
var meshes: Array[MeshInstance3D] = []

# Look and behaviour settings
var is_zombie := true
var arms_forward := true
var hunch := 0.15
var head_tilt := 0.0
var limp := 0.0
var bulk := 1.0

# Animation state (set by the owner)
enum Pose { NORMAL, DOWNED, DEAD, CROUCH, PINNING }
var pose: Pose = Pose.NORMAL
var pitch := 0.0 # survivors: aim up/down (radians)
var flinch := 0.0 # set to ~0.5 when hit; decays
var attack := 0.0 # set to 1.0 on an attack; decays
var phase := 0.0
var _t := 0.0


func build(cfg: Dictionary) -> void:
	is_zombie = cfg.get("zombie", true)
	bulk = cfg.get("bulk", 1.0)
	var skin: Material = cfg["skin"]
	var shirt: Material = cfg["shirt"]
	var pants: Material = cfg["pants"]
	var shoes: Material = cfg["shoes"]
	var hair: Material = cfg.get("hair", null)
	var sleeves: Material = shirt if cfg.get("long_sleeves", true) else skin

	hips = _pivot(self, Vector3(0, 0.95, 0))
	_mesh(hips, _sphere(0.17), Vector3.ZERO, Vector3(1.15 * bulk, 0.75, 0.82 * bulk), pants)
	spine = _pivot(hips, Vector3(0, 0.08, 0))
	_mesh(spine, _capsule(0.19, 0.62), Vector3(0, 0.3, 0), Vector3(1.18 * bulk, 1.0, 0.72 * bulk), shirt)
	_mesh(spine, _sphere(0.2), Vector3(0, 0.47, 0), Vector3(1.28 * bulk, 0.55, 0.74 * bulk), shirt)
	if cfg.get("belly", false):
		_mesh(spine, _sphere(0.3), Vector3(0, 0.2, -0.12), Vector3(1.1, 1.0, 1.0), skin)
	neck = _pivot(spine, Vector3(0, 0.6, 0))
	_mesh(neck, _capsule(0.055, 0.16), Vector3(0, 0.04, 0), Vector3.ONE, skin)
	head = _pivot(neck, Vector3(0, 0.1, 0))
	_mesh(head, _sphere(0.115), Vector3(0, 0.1, 0.005), Vector3(0.9, 1.12, 1.0), skin)
	_mesh(head, _sphere(0.07), Vector3(0, 0.03, -0.045), Vector3(1.05, 0.75, 1.0), skin) # jaw
	_mesh(head, _sphere(0.022), Vector3(0, 0.09, -0.112), Vector3(0.8, 1.3, 1.0), skin) # nose
	_mesh(head, _sphere(0.03), Vector3(-0.105, 0.09, 0.0), Vector3(0.4, 1.0, 0.8), skin) # ears
	_mesh(head, _sphere(0.03), Vector3(0.105, 0.09, 0.0), Vector3(0.4, 1.0, 0.8), skin)
	if hair:
		_mesh(head, _sphere(0.122), Vector3(0, 0.145, 0.02), Vector3(0.95, 0.72, 1.04), hair)
	var eye_mat: Material = cfg.get("eyes", null)
	if eye_mat:
		_mesh(head, _sphere(0.016), Vector3(-0.038, 0.115, -0.098), Vector3.ONE, eye_mat)
		_mesh(head, _sphere(0.016), Vector3(0.038, 0.115, -0.098), Vector3.ONE, eye_mat)

	for side in [-1.0, 1.0]:
		var sh := _pivot(spine, Vector3(0.235 * side * bulk, 0.49, 0))
		_mesh(sh, _capsule(0.058, 0.33), Vector3(0, -0.15, 0), Vector3.ONE * lerpf(1.0, bulk, 0.6), shirt)
		var el := _pivot(sh, Vector3(0, -0.3, 0))
		_mesh(el, _capsule(0.05, 0.29), Vector3(0, -0.14, 0), Vector3.ONE * lerpf(1.0, bulk, 0.6), sleeves)
		var hand := _pivot(el, Vector3(0, -0.29, 0))
		_mesh(hand, _sphere(0.05), Vector3(0, -0.03, 0), Vector3(0.75, 1.25, 0.55), skin)
		if side < 0.0:
			l_shoulder = sh
			l_elbow = el
		else:
			r_shoulder = sh
			r_elbow = el
			r_hand = hand

	for side in [-1.0, 1.0]:
		var hp := _pivot(hips, Vector3(0.1 * side * bulk, -0.03, 0))
		_mesh(hp, _capsule(0.085, 0.47), Vector3(0, -0.22, 0), Vector3(bulk, 1.0, bulk), pants)
		var kn := _pivot(hp, Vector3(0, -0.45, 0))
		_mesh(kn, _capsule(0.066, 0.45), Vector3(0, -0.21, 0), Vector3.ONE, pants)
		_mesh(kn, _box(Vector3(0.11, 0.08, 0.27)), Vector3(0, -0.45, -0.05), Vector3.ONE, shoes)
		if side < 0.0:
			l_hip = hp
			l_knee = kn
		else:
			r_hip = hp
			r_knee = kn


func set_shadow_only(enabled: bool) -> void:
	for m in meshes:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func set_layers(layer_bits: int) -> void:
	for m in meshes:
		m.layers = layer_bits


# ---------------------------------------------------------------- animation

## speed = how fast the body is moving (m/s). Call every frame.
func animate(delta: float, speed: float) -> void:
	_t += delta
	flinch = move_toward(flinch, 0.0, delta * 3.0)
	attack = move_toward(attack, 0.0, delta * 2.2)
	match pose:
		Pose.DOWNED:
			_pose_downed()
			return
		Pose.DEAD:
			return
		Pose.CROUCH:
			_pose_crouch(0.0)
			return
		Pose.PINNING:
			_pose_crouch(1.0)
			return

	var run := clampf(speed / 4.5, 0.0, 1.0)
	var moving := clampf(speed / 1.2, 0.0, 1.0)
	var stride := lerpf(0.35, 0.85, run) * moving
	phase += delta * (1.5 + speed * 1.9)
	var s := sin(phase)
	var c := cos(phase)

	l_hip.rotation = Vector3(s * stride, 0, 0)
	r_hip.rotation = Vector3(-s * stride * (1.0 - limp * 0.6), 0, 0)
	l_knee.rotation.x = -(0.08 + maxf(0.0, c) * stride * 1.5)
	r_knee.rotation.x = -(0.08 + maxf(0.0, -c) * stride * 1.5 * (1.0 - limp * 0.6))
	var crouch_drop := 0.06 * run if is_zombie else 0.03 * run
	hips.position.y = 0.95 - absf(c) * 0.05 * stride - crouch_drop - limp * maxf(0.0, -s) * 0.05
	hips.rotation = Vector3(0, s * 0.1 * stride, 0)

	var lean := -hunch - run * (0.4 if is_zombie else 0.12)
	spine.rotation = Vector3(lean + flinch * 0.8, -s * 0.12 * stride, sin(phase * 0.5) * (0.06 if is_zombie else 0.0))
	head.rotation = Vector3(-lean * 0.7 - (pitch * 0.5 if not is_zombie else 0.0), 0, head_tilt + (sin(phase * 0.5) * 0.06 if is_zombie else 0.0))

	if is_zombie:
		var swing := sin(attack * PI) # 0 -> 1 -> 0 over the attack
		if arms_forward or attack > 0.0:
			var reach := 1.3 + sin(phase * 0.5) * 0.12 + swing * 1.1
			l_shoulder.rotation = Vector3(reach + sin(_t * 1.7) * 0.05, 0.0, 0.2)
			r_shoulder.rotation = Vector3(reach + cos(_t * 1.9) * 0.05, 0.0, -0.2)
			l_elbow.rotation.x = 0.25 + swing * 0.3
			r_elbow.rotation.x = 0.2 + swing * 0.3
		else:
			l_shoulder.rotation = Vector3(-s * stride * 0.9, 0, 0.12)
			r_shoulder.rotation = Vector3(s * stride * 0.9, 0, -0.12)
			l_elbow.rotation.x = 0.3 + run * 0.6
			r_elbow.rotation.x = 0.3 + run * 0.6
	else:
		# Survivor: both hands on the gun, arms follow the aim pitch.
		r_shoulder.rotation = Vector3(1.2 + pitch, -0.1, -0.3)
		r_elbow.rotation = Vector3(0.45, 0, 0)
		l_shoulder.rotation = Vector3(1.3 + pitch, 0.25, 0.6)
		l_elbow.rotation = Vector3(0.7, 0, 0)


func _pose_downed() -> void:
	hips.position.y = 0.22
	hips.rotation = Vector3.ZERO
	spine.rotation = Vector3(0.55, 0, 0.1)
	head.rotation = Vector3(-0.45, 0, 0.15)
	l_hip.rotation = Vector3(1.45, 0, 0.15)
	r_hip.rotation = Vector3(1.3, 0, -0.1)
	l_knee.rotation.x = -0.35
	r_knee.rotation.x = -0.7
	r_shoulder.rotation = Vector3(1.0 + pitch, 0, -0.2)
	r_elbow.rotation = Vector3(0.4, 0, 0)
	l_shoulder.rotation = Vector3(0.2, 0, 0.5)
	l_elbow.rotation = Vector3(0.6, 0, 0)


## Crouched to pounce (amount 0) or on top of a victim clawing (amount 1).
func _pose_crouch(clawing: float) -> void:
	hips.position.y = 0.5
	hips.rotation = Vector3.ZERO
	spine.rotation = Vector3(-0.9, 0, 0)
	head.rotation = Vector3(0.6, 0, head_tilt)
	l_hip.rotation = Vector3(1.3, 0, 0.25)
	r_hip.rotation = Vector3(1.3, 0, -0.25)
	l_knee.rotation.x = -2.1
	r_knee.rotation.x = -2.1
	var claw := sin(_t * 18.0) * 0.7 * clawing
	l_shoulder.rotation = Vector3(1.1 + claw, 0, 0.3)
	r_shoulder.rotation = Vector3(1.1 - claw, 0, -0.3)
	l_elbow.rotation.x = 0.5
	r_elbow.rotation.x = 0.5


## Limp, sprawled limbs for a corpse. The owner rotates the whole body to the floor.
func pose_dead() -> void:
	pose = Pose.DEAD
	hips.position.y = 0.95
	spine.rotation = Vector3(randf_range(-0.2, 0.3), randf_range(-0.3, 0.3), 0)
	head.rotation = Vector3(randf_range(-0.3, 0.5), 0, randf_range(-0.8, 0.8))
	l_shoulder.rotation = Vector3(randf_range(-0.5, 2.5), 0, randf_range(0.6, 1.5))
	r_shoulder.rotation = Vector3(randf_range(-0.5, 2.5), 0, -randf_range(0.6, 1.5))
	l_elbow.rotation.x = randf_range(0.0, 1.2)
	r_elbow.rotation.x = randf_range(0.0, 1.2)
	l_hip.rotation = Vector3(randf_range(-0.2, 0.5), 0, randf_range(0.0, 0.3))
	r_hip.rotation = Vector3(randf_range(-0.2, 0.5), 0, -randf_range(0.0, 0.3))
	l_knee.rotation.x = -randf_range(0.0, 0.9)
	r_knee.rotation.x = -randf_range(0.0, 0.9)


# ---------------------------------------------------------------- building helpers

func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, scl: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scl
	mi.material_override = mat
	parent.add_child(mi)
	meshes.append(mi)
	return mi


static func _capsule(radius: float, height: float) -> CapsuleMesh:
	var key := "c%.3f_%.3f" % [radius, height]
	if not _mesh_cache.has(key):
		var m := CapsuleMesh.new()
		m.radius = radius
		m.height = height
		m.radial_segments = 14
		m.rings = 6
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _sphere(radius: float) -> SphereMesh:
	var key := "s%.3f" % radius
	if not _mesh_cache.has(key):
		var m := SphereMesh.new()
		m.radius = radius
		m.height = radius * 2.0
		m.radial_segments = 18
		m.rings = 10
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _box(size: Vector3) -> BoxMesh:
	var key := "b%s" % size
	if not _mesh_cache.has(key):
		var m := BoxMesh.new()
		m.size = size
		_mesh_cache[key] = m
	return _mesh_cache[key]
