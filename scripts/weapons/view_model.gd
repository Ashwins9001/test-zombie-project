extends Node3D
## The first-person weapon you see in your hands: the gun, gloved hands and
## sleeves, all built from simple shapes, with procedural animation (walk bob,
## mouse sway, recoil kick, reload dip, shove, weapon switch, sprint).
##
## Attach to the player's camera. Call set_weapon(id), then the on_*() hooks.

const Mat = preload("res://scripts/fx/materials.gd")
const LAYER := 2 # rendered on visual layer 2 so the flashlight can skip it

var weapon_id := ""
var sleeve_mat: Material
var gun: Node3D
var muzzle: Node3D
var flash: Node3D
var flash_light: OmniLight3D

var _kick := 0.0
var _sway := Vector2.ZERO
var _bob := 0.0
var _reload_total := 0.0
var _reload_left := 0.0
var _shove := 0.0
var _switch := 0.0
var _sprint := 0.0
var _retract := 0.0
var _flash_time := 0.0


func set_weapon(id: String) -> void:
	if id == weapon_id:
		return
	weapon_id = id
	_switch = 1.0
	if gun:
		gun.queue_free()
	gun = Node3D.new()
	add_child(gun)
	_build(id)


func on_fire() -> void:
	_kick = 1.0
	_flash_time = 0.05
	flash.rotation.z = randf() * TAU


func on_reload(duration: float) -> void:
	_reload_total = duration
	_reload_left = duration


func cancel_reload() -> void:
	_reload_left = 0.0


func on_shove() -> void:
	_shove = 1.0


func on_mouse_motion(rel: Vector2) -> void:
	_sway += rel * 0.0006


## speed: horizontal move speed. wall_dist: metres to a wall in front (pulls the gun back).
func update(delta: float, speed: float, sprinting: bool, on_floor: bool, wall_dist: float) -> void:
	if gun == null:
		return
	_kick = move_toward(_kick, 0.0, delta * 7.0)
	_shove = move_toward(_shove, 0.0, delta * 3.5)
	_switch = move_toward(_switch, 0.0, delta * 3.0)
	_sprint = move_toward(_sprint, 1.0 if sprinting else 0.0, delta * 6.0)
	_retract = lerpf(_retract, clampf(1.0 - (wall_dist - 0.4) / 0.6, 0.0, 1.0), delta * 10.0)
	_sway = _sway.lerp(Vector2.ZERO, delta * 8.0)
	_sway = _sway.clamp(Vector2(-0.08, -0.08), Vector2(0.08, 0.08))
	if on_floor and speed > 0.5:
		_bob += delta * speed * 1.7
	var bob_amt := minf(speed / 6.0, 1.5)
	var bob := Vector3(sin(_bob) * 0.012, -absf(cos(_bob)) * 0.014, 0.0) * bob_amt

	var reload := 0.0
	if _reload_left > 0.0:
		_reload_left -= delta
		reload = sin(clampf(1.0 - _reload_left / _reload_total, 0.0, 1.0) * PI)
	var shove_curve := sin(_shove * PI)

	position = Vector3(
		0.2 - _sway.x * 0.5 - shove_curve * 0.12 - _sprint * 0.06,
		-0.2 + _sway.y * 0.5 - reload * 0.12 - _switch * 0.35 - _sprint * 0.05,
		-0.38 + _kick * 0.07 - shove_curve * 0.18 + _retract * 0.15) + bob
	rotation = Vector3(
		_kick * 0.12 - reload * 0.55 + _sway.y + _retract * 0.6 - _sprint * 0.3,
		_sway.x + shove_curve * 0.5 + _sprint * 0.6,
		reload * 0.5 + shove_curve * 0.6 + sin(_bob * 0.5) * 0.02 * bob_amt)

	_flash_time -= delta
	var show_flash := _flash_time > 0.0
	flash.visible = show_flash
	flash_light.visible = show_flash


# ---------------------------------------------------------------- model building

func _build(id: String) -> void:
	var dark_metal := Mat.surface("rusty_metal_02", 0.6, Color(0.32, 0.32, 0.34), 0.7, 0.85)
	var polymer := Mat.surface("concrete_wall_008", 0.3, Color(0.13, 0.13, 0.13), 0.85)
	var wood := Mat.surface("weathered_planks", 0.5, Color(0.65, 0.42, 0.25), 0.8)
	var steel := Mat.flat(Color(0.5, 0.5, 0.52), 0.3, 1.0)
	var grip := Vector3(0, -0.07, 0.06)
	var fore := Vector3(0, -0.05, -0.22)
	var length := 0.5
	match id:
		"pistol":
			length = 0.2
			_part(Vector3(0.035, 0.04, 0.2), Vector3(0, 0.015, -0.06), dark_metal) # slide
			_part(Vector3(0.032, 0.03, 0.17), Vector3(0, -0.015, -0.05), polymer) # frame
			_part(Vector3(0.03, 0.11, 0.045), Vector3(0, -0.07, 0.02), polymer, Vector3(0.2, 0, 0)) # grip
			_part(Vector3(0.006, 0.012, 0.008), Vector3(0, 0.04, -0.15), steel) # front sight
			_part(Vector3(0.02, 0.012, 0.008), Vector3(0, 0.04, 0.03), steel) # rear sight
			grip = Vector3(0, -0.08, 0.025)
			fore = grip + Vector3(-0.01, 0.0, 0.01)
		"revolver":
			length = 0.28
			_cyl(0.012, 0.2, Vector3(0, 0.02, -0.16), steel)
			_cyl(0.028, 0.05, Vector3(0, 0.005, -0.03), steel)
			_part(Vector3(0.03, 0.05, 0.09), Vector3(0, 0.005, -0.02), steel)
			_part(Vector3(0.032, 0.11, 0.045), Vector3(0, -0.065, 0.04), wood, Vector3(0.35, 0, 0))
			grip = Vector3(0, -0.08, 0.05)
			fore = grip + Vector3(-0.01, 0.0, 0.01)
		"smg":
			length = 0.42
			_part(Vector3(0.045, 0.07, 0.3), Vector3(0, 0.0, -0.08), polymer)
			_cyl(0.012, 0.14, Vector3(0, 0.01, -0.29), dark_metal)
			_part(Vector3(0.03, 0.17, 0.04), Vector3(0, -0.11, -0.12), dark_metal, Vector3(-0.1, 0, 0)) # magazine
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.07, 0.03), polymer, Vector3(0.25, 0, 0))
			_part(Vector3(0.025, 0.04, 0.18), Vector3(0, 0.0, 0.14), polymer) # stock
			_part(Vector3(0.03, 0.03, 0.06), Vector3(0, 0.05, -0.04), dark_metal) # sight
			grip = Vector3(0, -0.08, 0.04)
			fore = Vector3(0, -0.04, -0.2)
		"shotgun", "auto_shotgun":
			length = 0.75
			_cyl(0.017, 0.62, Vector3(0, 0.025, -0.35), dark_metal) # barrel
			_cyl(0.015, 0.45, Vector3(0, -0.012, -0.27), dark_metal) # tube magazine
			_part(Vector3(0.05, 0.075, 0.2), Vector3(0, 0.0, -0.02), dark_metal) # receiver
			var pump_mat := wood if id == "shotgun" else polymer
			_part(Vector3(0.055, 0.055, 0.16), Vector3(0, -0.01, -0.3), pump_mat) # pump
			_part(Vector3(0.04, 0.1, 0.05), Vector3(0, -0.07, 0.08), pump_mat, Vector3(0.3, 0, 0))
			_part(Vector3(0.045, 0.08, 0.26), Vector3(0, -0.03, 0.22), pump_mat, Vector3(-0.08, 0, 0)) # stock
			grip = Vector3(0, -0.09, 0.08)
			fore = Vector3(0, -0.04, -0.3)
		"rifle":
			length = 0.7
			_part(Vector3(0.05, 0.08, 0.32), Vector3(0, 0.0, -0.05), dark_metal) # receiver
			_part(Vector3(0.06, 0.07, 0.22), Vector3(0, 0.0, -0.3), polymer) # handguard
			_cyl(0.012, 0.25, Vector3(0, 0.005, -0.5), dark_metal)
			_part(Vector3(0.035, 0.19, 0.06), Vector3(0, -0.12, -0.1), dark_metal, Vector3(-0.25, 0, 0)) # curved mag
			_part(Vector3(0.035, 0.11, 0.045), Vector3(0, -0.08, 0.06), polymer, Vector3(0.3, 0, 0))
			_part(Vector3(0.045, 0.09, 0.24), Vector3(0, -0.02, 0.23), polymer) # stock
			_part(Vector3(0.03, 0.05, 0.1), Vector3(0, 0.06, -0.06), dark_metal) # optic
			_part(Vector3(0.026, 0.026, 0.005), Vector3(0, 0.07, -0.112), Mat.emissive(Color(1.0, 0.15, 0.1), 2.0)) # red dot
			grip = Vector3(0, -0.09, 0.06)
			fore = Vector3(0, -0.04, -0.3)
		"sniper":
			length = 0.9
			_cyl(0.014, 0.55, Vector3(0, 0.02, -0.5), dark_metal)
			_part(Vector3(0.055, 0.08, 0.7), Vector3(0, -0.02, -0.1), wood) # stock/body
			_cyl(0.022, 0.3, Vector3(0, 0.085, -0.08), dark_metal) # scope
			_cyl(0.028, 0.05, Vector3(0, 0.085, -0.23), dark_metal)
			_cyl(0.026, 0.05, Vector3(0, 0.085, 0.06), dark_metal)
			_part(Vector3(0.012, 0.03, 0.04), Vector3(0.03, 0.02, 0.02), steel) # bolt
			grip = Vector3(0, -0.08, 0.08)
			fore = Vector3(0, -0.06, -0.3)
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.02, -length)
	gun.add_child(muzzle)
	_build_flash()
	_build_hands(grip, fore)


func _build_flash() -> void:
	flash = Node3D.new()
	muzzle.add_child(flash)
	var mat: StandardMaterial3D = Mat.glow(Color(1.0, 0.75, 0.35, 0.9), 6.0).duplicate()
	mat.albedo_texture = Mat.radial_texture(0.5)
	for angle in [0.0, PI / 2.0]:
		var q := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(0.09, 0.22)
		q.mesh = quad
		q.material_override = mat
		q.rotation = Vector3(PI / 2.0, 0, angle)
		q.position.z = -0.06
		q.layers = LAYER
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.add_child(q)
	var front := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(0.12, 0.12)
	front.mesh = fq
	front.material_override = mat
	front.layers = LAYER
	flash.add_child(front)
	flash.visible = false
	flash_light = OmniLight3D.new()
	flash_light.light_color = Color(1.0, 0.7, 0.35)
	flash_light.light_energy = 4.0
	flash_light.omni_range = 9.0
	flash_light.visible = false
	muzzle.add_child(flash_light)


## Gloved hands on the grip and the fore-grip, with sleeves reaching off screen.
func _build_hands(grip: Vector3, fore: Vector3) -> void:
	var glove := Mat.organic(Color(0.07, 0.065, 0.06), 0.4, 0.0, 0.65, 0.0, 3)
	var sleeve: Material = sleeve_mat if sleeve_mat else Mat.organic(Color(0.2, 0.22, 0.16), 0.5, 0.1, 0.9, 0.0, 4)
	var r_hand := grip + Vector3(0.012, -0.01, 0.0)
	var l_hand := fore + Vector3(-0.015, -0.025, 0.0)
	_blob(r_hand, Vector3(0.05, 0.07, 0.09), glove)
	_blob(l_hand, Vector3(0.05, 0.065, 0.085), glove)
	var r_elbow := r_hand + Vector3(0.09, -0.16, 0.22)
	var l_elbow := l_hand + Vector3(-0.17, -0.14, 0.2)
	_limb(r_hand + Vector3(0, -0.02, 0.03), r_elbow, 0.035, glove)
	_limb(l_hand + Vector3(0, -0.02, 0.03), l_elbow, 0.035, glove)
	_limb(r_elbow, r_elbow + Vector3(0.1, -0.2, 0.3), 0.055, sleeve)
	_limb(l_elbow, l_elbow + Vector3(-0.12, -0.2, 0.3), 0.055, sleeve)
	_limb(r_hand + Vector3(0, -0.01, 0.06), r_elbow, 0.045, sleeve)
	_limb(l_hand + Vector3(0, -0.01, 0.06), l_elbow, 0.045, sleeve)


func _part(size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	return _finish(mi, pos, rot, mat)


func _cyl(radius: float, length: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = length
	c.radial_segments = 12
	mi.mesh = c
	return _finish(mi, pos, Vector3(PI / 2.0, 0, 0), mat)


func _blob(pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	mi.mesh = s
	_finish(mi, pos, Vector3.ZERO, mat).scale = size


func _limb(a: Vector3, b: Vector3, radius: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = maxf(a.distance_to(b) + radius * 2.0, radius * 2.0)
	mi.mesh = cap
	_finish(mi, (a + b) * 0.5, Vector3.ZERO, mat)
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD).normalized()
	if x.length() < 0.1:
		x = Vector3.RIGHT
	var z := x.cross(y).normalized()
	mi.basis = Basis(x, y, z)


func _finish(mi: MeshInstance3D, pos: Vector3, rot: Vector3, mat: Material) -> MeshInstance3D:
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.layers = LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gun.add_child(mi)
	return mi
