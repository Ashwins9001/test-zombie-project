extends Node
## A corpse flung by a hard hit (melee, explosion): the body flies off along
## the blow, tumbling, its limbs flailing, bounces off the floor and walls,
## then flops down flat and settles. Purely visual; every peer runs its own.
## The node rides along on the dead zombie and moves its Humanoid `body`.

var body: Node3D
var mask := 1
var _vel := Vector3.ZERO
var _axis := Vector3.RIGHT
var _spin := 0.0
var _angle := 0.0
var _basis0 := Basis.IDENTITY
var _scale := Vector3.ONE
var _from := Basis.IDENTITY
var _target := Basis.IDENTITY
var _t := 0.0
var _settled := false
var _bounces := 0
var _limb_seed := Vector4.ZERO


func launch(b: Node3D, dir: Vector3, force: float, world_mask: int) -> void:
	body = b
	mask = world_mask
	var h := Vector3(dir.x, 0, dir.z)
	h = h.normalized() if h.length() > 0.01 else Vector3.FORWARD
	var f := clampf(force, 2.0, 22.0)
	_vel = h * f * 0.6 + Vector3.UP * (2.2 + f * 0.28)
	_axis = h.cross(Vector3.UP).normalized() * -1.0 # head goes back, feet go up
	_spin = f * 0.9 + randf_range(-1.0, 1.0)
	_scale = body.global_transform.basis.get_scale()
	_basis0 = body.global_transform.basis.orthonormalized()
	_limb_seed = Vector4(randf() * TAU, randf() * TAU, randf() * TAU, randf() * TAU)


func _physics_process(delta: float) -> void:
	if body == null or not is_instance_valid(body):
		queue_free()
		return
	_t += delta
	if _settled:
		return
	var space := body.get_world_3d().direct_space_state
	var pos := body.global_position
	_vel.y -= 18.0 * delta
	var next := pos + _vel * delta
	# Walls: bounce off them instead of passing through.
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.6, next + Vector3.UP * 0.6, mask)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var n: Vector3 = hit["normal"]
		_vel = _vel.bounce(n) * 0.35
		_spin *= 0.6
		next = pos + n * 0.05
	# Floor.
	var dq := PhysicsRayQueryParameters3D.create(next + Vector3.UP * 1.0, next + Vector3.DOWN * 3.0, mask)
	var floor_hit := space.intersect_ray(dq)
	var floor_y: float = (floor_hit["position"] as Vector3).y if not floor_hit.is_empty() else next.y - 10.0
	if next.y <= floor_y + 0.08 and _vel.y < 0.0:
		next.y = floor_y + 0.08
		_bounces += 1
		_vel.y = -_vel.y * 0.28
		_vel.x *= 0.55
		_vel.z *= 0.55
		_spin *= 0.45
		if _bounces >= 3 or _vel.length() < 1.2:
			_settle()
	body.global_position = next
	_angle += _spin * delta
	body.global_transform.basis = (Basis(_axis, _angle) * _basis0).scaled(_scale)
	_flail()


func _flail() -> void:
	# Limbs thrown about by the tumble, calming down as it slows.
	var a := clampf(absf(_spin) / 10.0, 0.15, 1.0)
	var hb = body
	if hb.get("l_shoulder") == null:
		return
	hb.l_shoulder.rotation = Vector3(sin(_t * 11.0 + _limb_seed.x) * 1.6 * a + 1.0, 0, 0.9 + sin(_t * 7.0) * 0.6 * a)
	hb.r_shoulder.rotation = Vector3(sin(_t * 9.0 + _limb_seed.y) * 1.6 * a + 1.0, 0, -0.9 - sin(_t * 8.0) * 0.6 * a)
	hb.l_elbow.rotation.x = 0.6 + sin(_t * 13.0 + _limb_seed.z) * 0.6 * a
	hb.r_elbow.rotation.x = 0.6 + sin(_t * 12.0 + _limb_seed.w) * 0.6 * a
	hb.l_hip.rotation = Vector3(sin(_t * 8.0 + _limb_seed.y) * 1.0 * a + 0.3, 0, 0.3)
	hb.r_hip.rotation = Vector3(sin(_t * 10.0 + _limb_seed.x) * 1.0 * a + 0.3, 0, -0.3)
	hb.l_knee.rotation.x = -0.5 - absf(sin(_t * 9.0)) * 0.8 * a
	hb.r_knee.rotation.x = -0.5 - absf(sin(_t * 7.0)) * 0.8 * a
	hb.head.rotation = Vector3(sin(_t * 6.0) * 0.6 * a, 0, sin(_t * 5.0 + _limb_seed.z) * 0.5 * a)


## Flop flat: on the back or the front, whichever it was closer to.
func _settle() -> void:
	_settled = true
	var cur := body.global_transform.basis.orthonormalized()
	var up := cur.y
	var fwd := cur.z
	var yaw := atan2(up.x, up.z) if Vector2(up.x, up.z).length() > 0.2 else atan2(fwd.x, fwd.z)
	var face_down := up.y < 0.0 or fwd.y > 0.0
	_from = cur
	_target = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI / 2.0 if face_down else -PI / 2.0)
	var tw := body.create_tween()
	tw.tween_method(_settle_step, 0.0, 1.0, 0.35)
	tw.tween_property(self, "_spin", 0.0, 0.5)
	tw.tween_interval(6.0)
	tw.tween_property(body, "global_position:y", body.global_position.y - 0.7, 2.0)


func _settle_step(f: float) -> void:
	if body == null or not is_instance_valid(body):
		return
	body.global_transform.basis = _from.slerp(_target, f).scaled(_scale)
	_flail()
