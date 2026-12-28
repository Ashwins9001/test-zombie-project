extends Node3D
## An enemy projectile: spore sac, bone needle, glowing orb or a chunk of rubble.
##
## Every peer simulates its own copy, so it flies smoothly everywhere without
## sending positions over the network. Only the HOST's copy checks for hits:
## when it hits a survivor or a wall, the host applies damage and tells every
## peer to remove its copy (level.gd: fire_projectile / _projectile_end).

const Catalog = preload("res://data/catalog.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const LAYER_WORLD := 1

var kind := "spore"
var proj_id := 0
var velocity := Vector3.ZERO
var level = null
var data: Dictionary
var _life := 6.0
var _done := false


func setup(k: String, id: int, origin: Vector3, vel: Vector3, lvl) -> void:
	kind = k
	proj_id = id
	velocity = vel
	level = lvl
	name = "P%d" % id
	position = origin
	data = Catalog.PROJECTILES[kind]


func _ready() -> void:
	var mi := MeshInstance3D.new()
	var r: float = data["radius"]
	var light_color := Color(0.3, 1.0, 0.8)
	match kind:
		"needle":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.03
			c.height = 0.45
			mi.mesh = c
			mi.material_override = Mat.emissive(Color(0.95, 0.9, 0.75), 1.5)
			mi.rotation.x = -PI / 2.0
			light_color = Color(1.0, 0.9, 0.7)
		"rock":
			var b := BoxMesh.new()
			b.size = Vector3.ONE * r * 1.6
			mi.mesh = b
			mi.material_override = Mat.surface("concrete_wall_008", 1.0, Color(0.5, 0.5, 0.48))
			light_color = Color.BLACK
		_:
			var s := SphereMesh.new()
			s.radius = r
			s.height = r * 2.0
			mi.mesh = s
			mi.material_override = Mat.emissive(Color(0.35, 1.0, 0.7) if kind == "spore" else Color(0.5, 0.9, 1.0), 3.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if light_color != Color.BLACK:
		var light := OmniLight3D.new()
		light.light_color = light_color
		light.light_energy = 1.2
		light.omni_range = 3.5
		add_child(light)
	_orient()


func _orient() -> void:
	if velocity.length() > 0.1:
		var up := Vector3.UP if absf(velocity.normalized().y) < 0.98 else Vector3.RIGHT
		look_at(global_position + velocity, up)


func _physics_process(delta: float) -> void:
	if _done:
		return
	_life -= delta
	velocity.y -= float(data["gravity"]) * delta
	var from := global_position
	var to := from + velocity * delta
	if kind == "rock":
		rotation += Vector3(3.0, 2.0, 0.0) * delta
	else:
		global_position = to
		_orient()
	global_position = to
	if not multiplayer.is_server():
		return
	# Host: hit a survivor?
	var r: float = float(data["radius"]) + 0.4
	for p in level.get_players():
		if p.dead:
			continue
		var center: Vector3 = p.global_position + Vector3.UP * (0.9 if not (p.crouched or p.downed) else 0.5)
		var seg_closest := Geometry3D.get_closest_point_to_segment(center, from, to)
		if seg_closest.distance_to(center) < r + 0.25 and absf(seg_closest.y - center.y) < 1.0:
			_hit(seg_closest, p)
			return
	# Host: hit the world?
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		_hit(hit["position"], null)
		return
	if _life <= 0.0 or global_position.y < -5.0:
		_hit(global_position, null)


func _hit(pos: Vector3, direct) -> void:
	_done = true
	level.server_projectile_hit(kind, proj_id, pos, direct)
