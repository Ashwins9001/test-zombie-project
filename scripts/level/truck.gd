extends AnimatableBody3D
## Rook's armoured truck for the escort chapter ("The Run").
##
## It follows the route's centre line. Survivors ride on the flatbed (an
## AnimatableBody3D carries anything standing on it, so players move with it
## automatically). The HOST decides how far along the route it is and how
## much armour it has left; every peer gets those numbers through a
## MultiplayerSynchronizer and places its own copy of the truck from them.
##
## Rules:
##   * It only drives while at least half of the living survivors are aboard.
##   * It stops in front of wrecks blocking the road until someone clears them.
##   * Enemies next to it claw its armour; projectiles hitting it hurt it too.
##   * It runs over anything in front of it.
##   * Armour hits zero -> it explodes and the chapter is lost.

const Builder = preload("res://scripts/level/level_builder.gd")
const Humanoid = preload("res://scripts/actors/humanoid.gd")
const Interactable = preload("res://scripts/level/interactable.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const Props = preload("res://scripts/level/props.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")

const LAYER_WORLD := 1 # same layer as walls: players and enemies collide with it
const MAX_HP := 500.0
const REPAIR_RATE := 3.0 # armour per second Rook patches up while nothing is clawing
const BED_HEIGHT := 1.0
const LENGTH := 7.2
const WIDTH := 2.7

enum State { PARKED, DRIVING, WAITING, BLOCKED, ARRIVED, DESTROYED }

# Replicated (host -> everyone)
var net_dist := 0.0
var hp := MAX_HP
var state := State.PARKED

var level = null
var path: Array = []
var dist := 0.0
var speed := 0.0
var max_speed := 6.0
var end_dist := 0.0
var stops: Array = [] # distances of wrecks that still block the road
var _yaw := 0.0
var _claw_t := 0.0
var _engine: AudioStreamPlayer3D
var _bed_zone: AABB


func setup(lvl, route_path: Array, cfg: Dictionary, length: float) -> void:
	level = lvl
	path = route_path
	name = "Truck"
	dist = float(cfg.get("start", 20.0))
	net_dist = dist
	max_speed = float(cfg.get("speed", 6.0))
	stops = (cfg.get("stops", []) as Array).duplicate()
	end_dist = length - 16.0
	NetUtil.add_synchronizer(self, ["net_dist", "hp", "state"], 0.05)


func _ready() -> void:
	collision_layer = LAYER_WORLD
	collision_mask = 0
	sync_to_physics = true
	_build()
	_place(true)


# ---------------------------------------------------------------- model

func _build() -> void:
	var armour := Mat.surface("rusty_metal_02", 1.2, Color(0.62, 0.64, 0.56), 0.55, 0.35)
	var dark := Mat.flat(Color(0.07, 0.07, 0.08), 0.6, 0.4)
	var hazard := Mat.surface("rusty_metal_02", 1.0, Color(0.75, 0.55, 0.12), 0.6, 0.5)
	var glass := Mat.glass()
	# Chassis and the flatbed you stand on.
	_solid(Vector3(0, 0.55, 0), Vector3(WIDTH - 0.2, 0.5, LENGTH), dark)
	_solid(Vector3(0, BED_HEIGHT - 0.1, 1.0), Vector3(WIDTH, 0.2, 4.6), armour) # bed floor
	# Low side rails (you can jump over them) and a front wall behind the cab.
	for side in [-1.0, 1.0]:
		_solid(Vector3(side * (WIDTH * 0.5 - 0.06), BED_HEIGHT + 0.28, 1.0), Vector3(0.12, 0.56, 4.6), armour)
		_vis(Vector3(side * (WIDTH * 0.5 - 0.0), BED_HEIGHT + 0.5, 1.0), Vector3(0.04, 0.06, 4.6), hazard)
	_solid(Vector3(0, BED_HEIGHT + 0.5, -1.3), Vector3(WIDTH, 1.0, 0.15), armour)
	# Ramp off the back so you can run up onto the bed.
	var ramp := _solid(Vector3(0, BED_HEIGHT * 0.5 - 0.05, 4.4), Vector3(1.6, 0.12, 2.4), hazard)
	ramp.rotation.x = -atan2(BED_HEIGHT, 2.3)
	# Cab: one invisible collision box, built visually as a shell with open windows.
	_solid(Vector3(0, 1.45, -2.45), Vector3(WIDTH - 0.1, 1.5, 2.2), null)
	_vis(Vector3(0, 1.0, -2.45), Vector3(WIDTH - 0.1, 0.6, 2.2), armour) # lower body
	_vis(Vector3(0, 2.15, -2.45), Vector3(WIDTH - 0.05, 0.12, 2.3), armour) # roof
	_vis(Vector3(0, 1.6, -1.38), Vector3(WIDTH - 0.1, 1.2, 0.08), armour) # back wall
	for x in [-1.0, 1.0]:
		for z in [-3.52, -1.42]:
			_vis(Vector3(x * (WIDTH * 0.5 - 0.1), 1.75, z), Vector3(0.1, 0.75, 0.1), armour) # pillars
		_vis(Vector3(x * (WIDTH * 0.5 - 0.08), 1.75, -2.45), Vector3(0.04, 0.12, 2.1), Mat.flat(Color(0.6, 0.6, 0.6), 0.3, 1.0)) # window bars
	_vis(Vector3(0, 1.75, -3.56), Vector3(WIDTH - 0.5, 0.55, 0.03), glass)
	var dash := OmniLight3D.new() # dim dashboard glow so you can see the driver
	dash.light_color = Color(0.4, 0.9, 0.7)
	dash.light_energy = 0.8
	dash.omni_range = 2.0
	dash.position = Vector3(-0.4, 1.5, -3.1)
	add_child(dash)
	_vis(Vector3(0, 0.95, -3.62), Vector3(WIDTH - 0.2, 0.5, 0.2), dark) # bull bar
	for x in [-0.9, 0.0, 0.9]:
		_vis(Vector3(x, 0.95, -3.75), Vector3(0.12, 0.6, 0.12), armour)
	# Wheels.
	for z in [-2.4, 0.2, 2.4]:
		for side in [-1.0, 1.0]:
			var w := Props.cylinder(self, Vector3(side * (WIDTH * 0.5 - 0.15), 0.45, z), 0.45, 0.35, dark, Vector3(0, 0, PI / 2.0))
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Headlights and a roof spotlight.
	for x in [-0.95, 0.95]:
		_vis(Vector3(x, 1.0, -3.6), Vector3(0.3, 0.18, 0.05), Mat.emissive(Color(1.0, 0.95, 0.8), 6.0))
		var hl := SpotLight3D.new()
		hl.position = Vector3(x, 1.0, -3.7)
		hl.light_energy = 6.0
		hl.spot_range = 35.0
		hl.spot_angle = 30.0
		hl.shadow_enabled = true
		add_child(hl)
	_vis(Vector3(0, BED_HEIGHT + 0.25, 3.35), Vector3(2.2, 0.1, 0.05), Mat.emissive(Color(1.0, 0.1, 0.05), 3.0)) # tail lights
	var work := OmniLight3D.new() # work light over the bed so the crew can see each other
	work.light_color = Color(1.0, 0.85, 0.6)
	work.light_energy = 1.6
	work.omni_range = 8.0
	work.position = Vector3(0, BED_HEIGHT + 2.4, 1.0)
	add_child(work)
	var beacon := OmniLight3D.new()
	beacon.position = Vector3(0, 2.4, -2.4)
	beacon.light_color = Color(1.0, 0.55, 0.1)
	beacon.light_energy = 2.0
	beacon.omni_range = 10.0
	beacon.set_script(preload("res://scripts/fx/flicker.gd"))
	add_child(beacon)
	_vis(Vector3(0, 2.25, -2.4), Vector3(0.25, 0.12, 0.25), Mat.emissive(Color(1.0, 0.55, 0.1), 4.0))
	# Rook, the driver.
	var rook := Humanoid.new()
	rook.build({"zombie": false,
		"skin": Mat.organic(Color(0.45, 0.31, 0.22), 0.15, 0.0, 0.6, 0.0, 11),
		"shirt": Mat.organic(Color(0.3, 0.28, 0.2), 0.4, 0.05, 0.9, 0.0, 21),
		"pants": Mat.organic(Color(0.12, 0.12, 0.13), 0.35, 0.0, 0.95, 0.0, 31),
		"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
		"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2),
		"armor": Mat.surface("rusty_metal_02", 0.8, Color(0.55, 0.5, 0.35), 0.45, 0.65),
		"visor": Mat.emissive(Color(1.0, 0.6, 0.2), 3.0)})
	rook.is_zombie = false
	rook.position = Vector3(-0.55, 0.35, -2.7)
	rook.pose = Humanoid.Pose.CROUCH # seated
	add_child(rook)
	rook.animate(0.0, 0.0)
	# "Climb aboard" from anywhere around the truck.
	var it := Interactable.new()
	it.name = "TruckBoard"
	it.configure("board", "Climb aboard the truck", 0.0, true)
	it.radius = 3.5
	it.position = Vector3(0, 1.0, 3.6)
	add_child(it)
	# Engine.
	_engine = AudioStreamPlayer3D.new()
	_engine.stream = Sfx.streams["saw_loop"][0]
	_engine.pitch_scale = 0.35
	_engine.volume_db = -8.0
	_engine.unit_size = 8.0
	_engine.autoplay = true
	add_child(_engine)
	_bed_zone = AABB(Vector3(-WIDTH * 0.5, BED_HEIGHT - 0.3, -1.3), Vector3(WIDTH, 2.5, 4.9))


func _solid(pos: Vector3, size: Vector3, mat: Material) -> Node3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	add_child(cs)
	if mat == null:
		return cs
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	cs.add_child(mi)
	if pos.y > 1.2: # tall parts (cab, front wall) don't block the crew's flashlights
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return cs


func _vis(pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	if pos.y > 1.2:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ---------------------------------------------------------------- queries

## World-space point in the middle of the flatbed.
func bed_point() -> Vector3:
	return global_transform * Vector3(randf_range(-0.6, 0.6), BED_HEIGHT + 0.2, randf_range(0.0, 2.2))


func is_aboard(p) -> bool:
	return _bed_zone.has_point(global_transform.affine_inverse() * p.global_position)


## Horizontal distance from a point to the truck's body.
func distance_to(pos: Vector3) -> float:
	var local: Vector3 = global_transform.affine_inverse() * pos
	var dx := maxf(absf(local.x) - WIDTH * 0.5, 0.0)
	var dz := maxf(absf(local.z - 0.0) - LENGTH * 0.5, 0.0)
	return Vector2(dx, dz).length()


func hp_frac() -> float:
	return hp / MAX_HP


# ---------------------------------------------------------------- driving

func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_drive(delta)
	else:
		dist = lerpf(dist, net_dist, minf(delta * 8.0, 1.0))
	_place(false)
	_engine.pitch_scale = lerpf(_engine.pitch_scale, 0.3 + speed * 0.05, delta * 3.0)


func _server_drive(delta: float) -> void:
	if state == State.DESTROYED or state == State.ARRIVED:
		speed = 0.0
		return
	if level.cinematic:
		speed = 0.0
		net_dist = dist
		return
	# Who's aboard?
	var alive := 0
	var aboard := 0
	for p in level.get_players():
		if not p.dead:
			alive += 1
			if is_aboard(p):
				aboard += 1
	var want := max_speed
	var new_state := State.DRIVING
	if alive == 0 or aboard * 2 < alive or aboard == 0:
		want = 0.0
		new_state = State.WAITING
	# Wreck ahead?
	for s in stops:
		if dist < s and s - dist < 10.0:
			want = minf(want, maxf(0.0, (s - 7.5 - dist) * 1.5))
			if s - dist < 8.5:
				new_state = State.BLOCKED
	if new_state != state:
		var old := state
		state = new_state
		level.on_truck_state(old, state)
	speed = move_toward(speed, want, delta * (3.0 if want > speed else 6.0))
	dist += speed * delta
	net_dist = dist
	if dist >= end_dist:
		state = State.ARRIVED
		level.on_truck_state(State.DRIVING, State.ARRIVED)
	_claw_t -= delta
	if _claw_t <= 0.0:
		_claw_t = 0.5
		_tick_enemies()


## Host: enemies claw at the armour; anything in front gets run over.
func _tick_enemies() -> void:
	var front: Vector3 = global_transform * Vector3(0, 0.8, -LENGTH * 0.5 - 0.6)
	var fwd: Vector3 = -global_transform.basis.z
	var clawing := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var d := distance_to(z.global_position)
		if speed > 2.5 and z.global_position.distance_to(front) < 2.4:
			z.server_knock(fwd + Vector3.UP * 0.3, 10.0 if not z.is_boss else 2.0, 160.0 if not z.is_boss else 30.0, 0)
		elif d < 1.6 and z.zombie_type != "wisp":
			clawing += 3 if z.is_boss else 1
	if clawing > 0:
		damage(clawing * 0.8)
	elif state == State.DRIVING:
		hp = minf(MAX_HP, hp + REPAIR_RATE * 0.5)


func damage(amount: float) -> void:
	if not multiplayer.is_server() or state == State.DESTROYED:
		return
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		state = State.DESTROYED
		level.on_truck_state(State.DRIVING, State.DESTROYED)


func clear_stop(at: float) -> void:
	stops.erase(at)


## The truck's transform when parked at distance d along the route.
func transform_at(d: float) -> Transform3D:
	var pos := Builder.point_at(path, d)
	var dir := Builder.point_at(path, d + 6.0) - pos
	return Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), Vector3(pos.x, 0.0, pos.z))


func _place(snap: bool) -> void:
	var pos := Builder.point_at(path, dist)
	var ahead := Builder.point_at(path, dist + 6.0)
	var dir := ahead - pos
	var target_yaw := _yaw
	if dir.length() > 0.1:
		target_yaw = atan2(-dir.x, -dir.z)
	_yaw = target_yaw if snap else lerp_angle(_yaw, target_yaw, minf(get_physics_process_delta_time() * 2.5, 1.0))
	global_transform = Transform3D(Basis(Vector3.UP, _yaw), Vector3(pos.x, 0.0, pos.z))


## Everyone: blow it up.
func explode() -> void:
	Fx.explosion(level.fx_root, global_position + Vector3.UP)
	Fx.fire(level.fx_root, global_position + Vector3.UP * 0.5, 2.5)
	Sfx.play_3d("explosion", global_position, 12.0, 0.0, 200.0)
	_engine.stop()
