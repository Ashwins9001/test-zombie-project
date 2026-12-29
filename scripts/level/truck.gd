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
var max_speed := 8.5
var _wheels: Array = []
var end_dist := 0.0
var stops: Array = [] # distances of wrecks that still block the road
var _yaw := 0.0
var _claw_t := 0.0
var _engine: AudioStreamPlayer3D
var _bed_zone: AABB
## Drivable (The Run): a player can take the wheel from Rook. The driver's
## WASD goes to the host: W floors it, S brakes, A/D steer across the road.
var driver_peer := 0
var lat := 0.0 # sideways offset from the road's centre line
var drivable := false
var chase := false
var lat_limit := 10.0
var _input := Vector2.ZERO
var _input_age := 0.0
var _chase_t := 4.0
var _rook: Humanoid
## Before the run Rook waits outside the cab until someone talks to him; the
## truck doesn't move until then. Then he walks to his door (or round to the
## ramp if a player takes the wheel).
var briefed := false
var _rook_out := true
var _brief_seen := false
const ROOK_OUTSIDE := Vector3(-2.4, 0.0, -0.6)
const ROOK_DOOR := Vector3(-1.75, 0.0, -2.6)
const ROOK_RAMP := Vector3(0.0, 0.0, 5.6)
## When a player drives, Rook climbs into the troop bay and shoots: he turns
## to the nearest infected and (on the host) hits it every GUN_RATE seconds.
const GUN_RATE := 0.3
const GUN_RANGE := 38.0
const GUN_DAMAGE := 38.0
const ROOK_SEAT := Vector3(-0.55, 0.35, -2.7)
const ROOK_BAY := Vector3(0.0, BED_HEIGHT + 0.02, 2.6)
var _gun: MeshInstance3D
var _gun_t := 0.0
var _aim_t := 0.0
var _aim_target = null # a zombie
## The cab's steering wheel (turns with the steering), and a speed every peer
## can read for the driving HUD.
var _wheel_spin: Node3D
var _steer := 0.0
var _prev_dist := 0.0
var _prev_lat := 0.0
var shown_speed := 0.0 # m/s, smoothed
var local_steer := 0.0 # the local driver's A/D, for the wheel


func setup(lvl, route_path: Array, cfg: Dictionary, length: float) -> void:
	level = lvl
	path = route_path
	name = "Truck"
	dist = float(cfg.get("start", 20.0))
	net_dist = dist
	max_speed = float(cfg.get("speed", 8.5))
	stops = (cfg.get("stops", []) as Array).duplicate()
	end_dist = length - 16.0
	drivable = cfg.get("drivable", false)
	chase = cfg.get("chase", false)
	lat_limit = maxf(2.0, float(lvl.builder.half_width) - 3.5)
	NetUtil.add_synchronizer(self, ["net_dist", "hp", "state", "driver_peer", "lat", "briefed"], 0.05)


func _ready() -> void:
	collision_layer = LAYER_WORLD
	collision_mask = 0
	sync_to_physics = true
	_build()
	_place(true)


# ---------------------------------------------------------------- model

func _build() -> void:
	var dark := Mat.flat(Color(0.03, 0.03, 0.035), 0.6, 0.4)
	var hazard := Mat.flat(Color(0.1, 0.1, 0.11), 0.4, 0.7)
	var model := Humanoid.kit("res://assets/models/carrier.glb")
	# Collision: chassis, bay floor, bay walls to the firing band, front wall,
	# roof over the bay, a ramp at the back. The visible hull is the Blender
	# carrier (tools/blender/vehicles.py): an all-black armoured troop carrier.
	_solid(Vector3(0, 0.55, 0), Vector3(WIDTH - 0.2, 0.5, LENGTH), null)
	_solid(Vector3(0, BED_HEIGHT - 0.1, 1.0), Vector3(WIDTH, 0.2, 4.6), null)
	for side in [-1.0, 1.0]:
		_solid(Vector3(side * (WIDTH * 0.5 - 0.08), BED_HEIGHT + 0.55, 1.0), Vector3(0.16, 1.1, 4.6), null)
	_solid(Vector3(0, BED_HEIGHT + 1.0, -1.3), Vector3(WIDTH, 2.0, 0.15), null)
	_solid(Vector3(0, BED_HEIGHT + 2.02, 1.0), Vector3(WIDTH, 0.14, 4.7), null)
	var ramp := _solid(Vector3(0, BED_HEIGHT * 0.5 - 0.05, 4.4), Vector3(1.6, 0.12, 2.4), hazard)
	ramp.rotation.x = -atan2(BED_HEIGHT, 2.3)
	_solid(Vector3(0, 1.45, -2.45), Vector3(WIDTH - 0.1, 1.5, 2.2), null)
	if model.has("Carrier_Body"):
		var body := MeshInstance3D.new()
		body.mesh = model["Carrier_Body"]
		add_child(body)
		for z in [-2.4, 0.2, 2.4]:
			for side in [-1.0, 1.0]:
				var wmi := MeshInstance3D.new()
				wmi.mesh = model["Wheel_0"]
				wmi.position = Vector3(side * (WIDTH * 0.5 - 0.1), 0.56, z)
				wmi.scale = Vector3(side, 1, 1)
				add_child(wmi)
				_wheels.append(wmi)
	else:
		_vis(Vector3(0, 1.4, 0), Vector3(WIDTH, 2.0, LENGTH), dark)
	# Headlights: hard white beams; cyan glow strips light the bay.
	for x in [-0.85, 0.85]:
		var hl := SpotLight3D.new()
		hl.position = Vector3(x, 1.0, -3.8)
		hl.light_energy = 7.0
		hl.spot_range = 40.0
		hl.spot_angle = 28.0
		hl.shadow_enabled = true
		add_child(hl)
	var work := OmniLight3D.new()
	work.light_color = Color(0.4, 0.85, 1.0)
	work.light_energy = 1.4
	work.omni_range = 6.0
	work.position = Vector3(0, BED_HEIGHT + 1.7, 1.0)
	add_child(work)
	var dash := OmniLight3D.new() # dim dashboard glow so you can see the driver
	dash.light_color = Color(0.4, 0.9, 0.7)
	dash.light_energy = 0.8
	dash.omni_range = 2.0
	dash.position = Vector3(-0.4, 1.5, -3.1)
	add_child(dash)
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
	rook.position = ROOK_OUTSIDE
	rook.rotation.y = PI * 0.5 # facing out from the door side
	add_child(rook)
	rook.animate(0.0, 0.0)
	_rook = rook
	_gun = MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.07, 0.11, 0.8)
	_gun.mesh = gb
	_gun.material_override = Mat.flat(Color(0.08, 0.08, 0.09), 0.5)
	_gun.position = Vector3(0.1, 1.28, -0.5)
	_gun.visible = false
	rook.add_child(_gun)
	# Steering wheel and dash in front of the driver's seat.
	var col := Node3D.new()
	col.position = Vector3(-0.55, 1.45, -3.1)
	col.rotation.x = deg_to_rad(65.0) # tilted up toward the driver
	add_child(col)
	_wheel_spin = Node3D.new()
	col.add_child(_wheel_spin)
	var rim := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.17
	tor.outer_radius = 0.205
	tor.rings = 24
	tor.ring_segments = 8
	rim.mesh = tor
	rim.material_override = Mat.flat(Color(0.05, 0.05, 0.06), 0.6)
	_wheel_spin.add_child(rim)
	for k in 3:
		var spoke := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = Vector3(0.03, 0.02, 0.19)
		spoke.mesh = sb
		spoke.material_override = rim.material_override
		spoke.rotation.y = k * TAU / 3.0
		spoke.position = Vector3(sin(k * TAU / 3.0), 0, cos(k * TAU / 3.0)) * 0.09
		_wheel_spin.add_child(spoke)
	var hub := MeshInstance3D.new()
	var hc := CylinderMesh.new()
	hc.top_radius = 0.05
	hc.bottom_radius = 0.05
	hc.height = 0.05
	hub.mesh = hc
	hub.material_override = Mat.emissive(Color(0.3, 0.9, 1.0), 2.0)
	_wheel_spin.add_child(hub)
	var shaft := MeshInstance3D.new()
	var shc := CylinderMesh.new()
	shc.top_radius = 0.025
	shc.bottom_radius = 0.03
	shc.height = 0.4
	shaft.mesh = shc
	shaft.material_override = rim.material_override
	shaft.position = Vector3(0, -0.22, 0)
	col.add_child(shaft)
	_vis(Vector3(-0.2, 1.2, -3.35), Vector3(2.2, 0.2, 0.35), Mat.flat(Color(0.08, 0.08, 0.09), 0.6)) # dash
	_vis(Vector3(-0.55, 1.33, -3.2), Vector3(0.3, 0.02, 0.12), Mat.emissive(Color(0.3, 0.9, 1.0), 1.5)) # gauge strip
	# "Climb aboard" from anywhere around the truck.
	var it := Interactable.new()
	it.name = "TruckBoard"
	it.configure("board", "Climb aboard the truck", 0.0, true)
	it.radius = 3.5
	it.position = Vector3(0, 1.0, 3.6)
	add_child(it)
	var talk := Interactable.new()
	talk.name = "RookTalk"
	talk.configure("rook_talk", "Talk to Rook", 0.0, false)
	talk.radius = 3.2
	talk.position = ROOK_OUTSIDE + Vector3.UP * 1.0
	add_child(talk)
	if level:
		level.info["interactables"]["RookTalk"] = talk
	if drivable:
		var wheel := Interactable.new()
		wheel.name = "TruckWheel"
		wheel.configure("truck_wheel", "Drive the truck (Rook takes the gun)", 0.0, false)
		wheel.radius = 3.4
		wheel.position = Vector3(-1.6, 1.2, -2.6) # at the driver's door
		wheel.enabled = false # after the briefing
		add_child(wheel)
		if level:
			level.info["interactables"]["TruckWheel"] = wheel
	# Engine.
	_engine = AudioStreamPlayer3D.new()
	_engine.stream = Sfx.streams["saw_loop"][0]
	_engine.pitch_scale = 0.35
	_engine.volume_db = -8.0
	_engine.unit_size = 8.0
	_engine.autoplay = true
	add_child(_engine)
	_bed_zone = AABB(Vector3(-WIDTH * 0.5, BED_HEIGHT - 0.3, -1.3), Vector3(WIDTH, 2.3, 4.9))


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
func driver_seat() -> Vector3:
	return global_transform * Vector3(-0.55, 0.55, -2.55)


## Host: the driver's controls, ~20 times a second.
@rpc("any_peer", "call_local", "unreliable")
func drive_input(v: Vector2) -> void:
	if multiplayer.is_server() and Net.sender_id() == driver_peer:
		_input = v
		_input_age = 0.0


func set_local_input(v: Vector2) -> void:
	_input = v
	_input_age = 0.0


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
	if briefed and not _brief_seen: # late joiners get it through the synchronizer
		set_briefed()
	if _rook:
		_tick_gunner(delta)
	if delta > 0.0:
		shown_speed = lerpf(shown_speed, absf(dist - _prev_dist) / delta, minf(delta * 4.0, 1.0))
		var steer_target := local_steer * 2.4 if driver_peer == multiplayer.get_unique_id() else clampf((lat - _prev_lat) / delta * 0.6, -2.4, 2.4)
		_steer = lerpf(_steer, steer_target, minf(delta * 8.0, 1.0))
		if _wheel_spin:
			_wheel_spin.rotation.y = _steer
	_prev_dist = dist
	_prev_lat = lat
	_engine.pitch_scale = lerpf(_engine.pitch_scale, 0.3 + speed * 0.05, delta * 3.0)
	for wmi in _wheels:
		wmi.rotate_object_local(Vector3.RIGHT, -speed * delta / 0.56)


## Rook: at the wheel when nobody else drives; otherwise standing in the bay
## with his rifle, turning to the nearest infected and shooting it.
func _tick_gunner(delta: float) -> void:
	if _rook_out:
		_gun.visible = false
		_rook.pose = Humanoid.Pose.NORMAL
		if not briefed: # waiting by the cab, turning to whoever's closest
			var p = _nearest_player(12.0)
			if p:
				var d := to_local(p.global_position) - _rook.position
				_rook.rotation.y = lerp_angle(_rook.rotation.y, atan2(-d.x, -d.z), minf(delta * 4.0, 1.0))
			_rook.animate(delta, 0.0)
			return
		# Briefed: walk to the door, or round the back to the ramp.
		var target := ROOK_DOOR if driver_peer == 0 else ROOK_RAMP
		var to := target - _rook.position
		to.y = 0.0
		if to.length() > 0.15:
			var step := minf(to.length(), 3.0 * delta)
			_rook.position += to.normalized() * step
			_rook.rotation.y = lerp_angle(_rook.rotation.y, atan2(-to.x, -to.z), minf(delta * 10.0, 1.0))
			_rook.animate(delta, 3.0)
			return
		_rook_out = false
		_rook.position = Vector3(99, 0, 0) # forces the seat / bay placement below
	var gunner := driver_peer != 0 and state != State.DESTROYED
	_gun.visible = gunner
	if not gunner:
		if _rook.position != ROOK_SEAT:
			_rook.position = ROOK_SEAT
			_rook.rotation = Vector3.ZERO
			_rook.pose = Humanoid.Pose.CROUCH
			_rook.animate(0.0, 0.0)
		return
	if _rook.position != ROOK_BAY:
		_rook.position = ROOK_BAY
		_rook.pose = Humanoid.Pose.NORMAL
	_aim_t -= delta
	if _aim_t <= 0.0:
		_aim_t = 0.2
		_aim_target = _nearest_infected(GUN_RANGE)
	if _aim_target and is_instance_valid(_aim_target) and not _aim_target.is_dead():
		var d := to_local(_aim_target.global_position) - _rook.position
		_rook.rotation.y = lerp_angle(_rook.rotation.y, atan2(-d.x, -d.z), minf(delta * 10.0, 1.0))
		_rook.pitch = clampf(atan2(d.y - 1.0, Vector2(d.x, d.z).length()), -0.6, 0.6)
	_rook.animate(delta, 0.0)
	if not multiplayer.is_server():
		return
	_gun_t -= delta
	if _gun_t > 0.0 or _aim_target == null or not is_instance_valid(_aim_target) or _aim_target.is_dead():
		return
	_gun_t = GUN_RATE
	var muzzle := _gun.global_position - _gun.global_transform.basis.z * 0.45
	var hit: Vector3 = _aim_target.global_position + Vector3.UP * 1.2
	var q := PhysicsRayQueryParameters3D.create(muzzle, hit, LAYER_WORLD, [get_rid()])
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return # no clear shot
	_aim_target.server_damage(GUN_DAMAGE, 0)
	_gunner_shot.rpc(hit)


func _nearest_player(max_d: float):
	var best = null
	var bd := max_d
	if level == null:
		return null
	var at: Vector3 = global_transform * _rook.position
	for p in level.get_players():
		var dd: float = p.global_position.distance_to(at)
		if dd < bd:
			bd = dd
			best = p
	return best


## Everyone (synced): Rook has said his piece; the wheel unlocks.
func set_briefed() -> void:
	briefed = true
	_brief_seen = true
	if level:
		var w = level.info["interactables"].get("TruckWheel")
		if w and is_instance_valid(w):
			w.enabled = driver_peer == 0 or driver_peer == multiplayer.get_unique_id()
		var t = level.info["interactables"].get("RookTalk")
		if t and is_instance_valid(t):
			t.enabled = false
			t.visible = false


func _nearest_infected(max_d: float):
	var best = null
	var bd := max_d
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var dd: float = z.global_position.distance_to(global_position)
		if dd < bd:
			bd = dd
			best = z
	return best


@rpc("authority", "call_local", "unreliable")
func _gunner_shot(to: Vector3) -> void:
	if _gun == null:
		return
	var muzzle := _gun.global_position - _gun.global_transform.basis.z * 0.45
	Fx.tracer(level if level else self, muzzle, to)
	Sfx.play_3d("shot_rifle", muzzle, -4.0, 0.1, 60.0)


func _server_drive(delta: float) -> void:
	if state == State.DESTROYED or state == State.ARRIVED:
		speed = 0.0
		return
	if level.cinematic or not briefed or _rook_out:
		speed = 0.0
		net_dist = dist
		return
	# Who's aboard?
	var alive := 0
	var aboard := 0
	for p in level.get_players():
		if not p.dead:
			alive += 1
			if is_aboard(p) or p.peer_id == driver_peer:
				aboard += 1
	var want := max_speed
	_input_age += delta
	if driver_peer != 0:
		if _input_age > 0.5:
			_input = Vector2.ZERO
		# All yours: W gas, S brake then reverse, nothing = coast to a stop.
		# A/D steer across the road (only while rolling).
		if _input.y < -0.2:
			want = 15.5 * minf(-_input.y, 1.0)
		elif _input.y > 0.2:
			want = -4.0 if speed <= 0.3 else 0.0
		else:
			want = 0.0
		lat = clampf(lat + _input.x * delta * minf(absf(speed), 9.0) * 0.9, -lat_limit, lat_limit)
	else:
		lat = move_toward(lat, 0.0, delta * 1.5)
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
	var accel := 3.0 if want > speed else 6.0
	if driver_peer != 0 and _input.y > -0.2 and _input.y < 0.2:
		accel = 1.6 # coasting: off the gas, she rolls to a stop
	speed = move_toward(speed, want, delta * accel)
	dist = maxf(dist + speed * delta, 2.0)
	net_dist = dist
	if dist >= end_dist:
		state = State.ARRIVED
		level.on_truck_state(State.DRIVING, State.ARRIVED)
	_claw_t -= delta
	if _claw_t <= 0.0:
		_claw_t = 0.5
		_tick_enemies()
	if chase and state == State.DRIVING:
		_chase_tick(delta)


## Host: the Glass Flats hunt the engine noise. Packs of chasers burst out
## of the dunes behind and beside the rig while it's moving.
func _chase_tick(delta: float) -> void:
	_chase_t -= delta
	if _chase_t > 0.0:
		return
	_chase_t = randf_range(2.2, 4.0) / Game.difficulty_value("horde")
	var alive := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead():
			alive += 1
	if alive > 36:
		return
	var table: Dictionary = level.chapter.get("specials", {"runner": 1})
	var fwd := -global_transform.basis.z
	var right := global_transform.basis.x
	var n: int = randi_range(2, 4) + int(level.alive_player_count()) / 2
	var ahead := randf() < 0.35
	for i in n:
		var total := 0.0
		for k in table.keys():
			total += float(table[k])
		var r := randf() * total
		var kind := "runner"
		for k in table.keys():
			r -= float(table[k])
			if r <= 0.0:
				kind = k
				break
		var pos := global_position
		if ahead: # out of the dunes ahead, off to the side
			pos += fwd * randf_range(35.0, 50.0) + right * (randf_range(14.0, 22.0) * (1.0 if randf() < 0.5 else -1.0))
		else:
			pos += -fwd * randf_range(22.0, 38.0) + right * randf_range(-16.0, 16.0)
		pos.y = global_position.y + 0.3
		level.spawn_zombie(kind, pos, true)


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
		elif z.zombie_type == "ravager" and d < 1.9 and z.special_cd <= 0.0:
			z.special_cd = 2.5 # the ram: a slam into the armour, and it bounces off
			damage(22.0)
			z.server_knock((z.global_position - global_position).normalized() + Vector3.UP * 0.2, 7.0, 0.0, 0)
			level.play_sound_at.rpc("slam", z.global_position, 4.0)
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
	var b := Basis(Vector3.UP, _yaw)
	var steer := 0.0
	if driver_peer != 0:
		steer = -_input.x * 0.18 * clampf(absf(speed) / 4.0, 0.0, 1.0) * (-1.0 if speed < -0.1 else 1.0)
	pos += b.x * lat
	global_transform = Transform3D(Basis(Vector3.UP, _yaw + steer), Vector3(pos.x, 0.0, pos.z))


## Everyone: blow it up.
func explode() -> void:
	Fx.explosion(level.fx_root, global_position + Vector3.UP)
	Fx.fire(level.fx_root, global_position + Vector3.UP * 0.5, 2.5)
	Sfx.play_3d("explosion", global_position, 12.0, 0.0, 200.0)
	_engine.stop()
