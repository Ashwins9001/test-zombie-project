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
const Vehicles = preload("res://data/vehicles.gd")
const RIDES := "res://assets/models/rides.glb"

const LAYER_WORLD := 1 # same layer as walls: players and enemies collide with it
var MAX_HP := 500.0
const REPAIR_RATE := 3.0 # armour per second Rook patches up while nothing is clawing
const BED_HEIGHT := 1.0
var LENGTH := 7.2
var WIDTH := 2.7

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
const ROOK_SEAT := Vector3(-0.55, 1.06, -2.55) # seated in the cab, eye at the driver's eye (seen through the windscreen)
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
## Rook's garage (data/vehicles.gd): which ride this is. Synced; every peer
## rebuilds the body when it changes.
var vehicle := "carrier"
var _built := ""
var veh: Dictionary = Vehicles.get_vehicle("carrier")
var _shapes: Array = [] # collision shapes of the current body
var _visual: Node3D # the body meshes, wheels and lamps (rolls and pitches)
var _front_wheels: Array = []
## Free driving (the player at the wheel): the ride has a heading of its own
## relative to the road (yaw_off) and a velocity that only follows the nose
## as fast as the tyres grip, so it can slide. V is in road space: x across
## the road (metres/s to the right), y along it.
var yaw_off := 0.0 # synced
var slip := 0.0 # synced: sideways speed in the car's frame (drift)
var steer_in := 0.0 # synced: the driver's steering
var throttle_in := 0.0 # synced: gas (+) / brake (-)
var handbrake := false
var _V := Vector2.ZERO
var _yaw_rate := 0.0
var _hit_t := 0.0
var drift_score := 0.0 # local: points for the current slide
## Passenger seats (the cars): who sits where. 0 = empty, -1 = Rook, else a peer.
var seat_peers: Array = []
## The first-person cockpit (only shown to the local driver in cockpit view).
var cockpit: Node3D
var cockpit_wheel: Node3D
var cockpit_shifter: Node3D
var _smoke: Array = []
var _skid: AudioStreamPlayer3D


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
	NetUtil.add_synchronizer(self, ["net_dist", "hp", "state", "driver_peer", "lat", "briefed", "vehicle", "yaw_off", "slip", "speed", "steer_in", "throttle_in", "seat_peers"], 0.05)


func _ready() -> void:
	collision_layer = LAYER_WORLD
	collision_mask = 0
	sync_to_physics = true
	_build()
	_place(true)


# ---------------------------------------------------------------- model

func _build() -> void:
	_build_body(vehicle)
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
	_build_cockpit()
	# "Climb aboard" from anywhere around the truck.
	var it := Interactable.new()
	it.name = "TruckBoard"
	it.configure("board", "Climb aboard the truck", 0.0, true)
	it.radius = 3.5
	it.position = Vector3(0, 1.0, 3.6)
	add_child(it)
	_board_it = it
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
		_wheel_it = wheel
		if level:
			level.info["interactables"]["TruckWheel"] = wheel
	# Engine.
	_engine = AudioStreamPlayer3D.new()
	_engine.stream = (Sfx.streams["engine_loop"] if Sfx.streams.has("engine_loop") else Sfx.streams["saw_loop"])[0]
	_engine.pitch_scale = 0.35
	_engine.volume_db = -6.0
	_engine.unit_size = 8.0
	_engine.autoplay = true
	add_child(_engine)
	if Sfx.streams.has("skid_loop"):
		_skid = AudioStreamPlayer3D.new()
		_skid.stream = Sfx.streams["skid_loop"][0]
		_skid.volume_db = -60.0
		_skid.unit_size = 10.0
		_skid.autoplay = true
		add_child(_skid)
	_place_interactables()


var _board_it: Node3D
var _wheel_it: Node3D


## Build (or rebuild) the body of the chosen ride: collision, the model,
## wheels, lamps, the bed / seats. Called again when the pick changes.
func _build_body(id: String) -> void:
	_built = id
	veh = Vehicles.get_vehicle(id)
	for n in _shapes:
		if is_instance_valid(n):
			n.free()
	_shapes.clear()
	if _visual:
		_visual.free()
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_wheels.clear()
	_front_wheels.clear()
	LENGTH = float(veh["length"])
	WIDTH = float(veh["width"])
	var hp_was := hp_frac() if MAX_HP > 0.0 else 1.0
	MAX_HP = float(veh["hp"])
	hp = MAX_HP * hp_was
	var seats: Array = veh["seats"]
	if seat_peers.size() != seats.size():
		seat_peers = []
		for k in seats.size():
			seat_peers.append(0)
	if id == "carrier":
		_build_carrier()
	else:
		_build_car(id)
	_bed_zone = AABB(Vector3(-WIDTH * 0.5, BED_HEIGHT - 0.3, -1.3), Vector3(WIDTH, 2.3, 4.9)) if id == "carrier" else AABB()
	_place_interactables()
	if cockpit:
		_fit_cockpit()


func _place_interactables() -> void:
	if _board_it:
		_board_it.position = Vector3(0, 1.0, 3.6) if vehicle == "carrier" else Vector3(WIDTH * 0.5 + 0.4, 0.9, 0.6)
		(_board_it as Interactable).prompt = "Climb aboard the truck" if vehicle == "carrier" else "Get in (passenger seat)"
	if _wheel_it:
		var eye: Vector3 = veh["eye"]
		_wheel_it.position = Vector3(-1.6, 1.2, -2.6) if vehicle == "carrier" else Vector3(-WIDTH * 0.5 - 0.5, 1.0, eye.z)
		(_wheel_it as Interactable).prompt = "Drive the %s (Rook rides shotgun)" % ("truck" if vehicle == "carrier" else String(veh["name"]).capitalize())


func _build_carrier() -> void:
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
		body.name = "Body"
		# The cab is hollow with real windows: see-through glass, so the
		# cockpit view looks out over the road instead of at a wall.
		for i in body.mesh.get_surface_count():
			var m := body.mesh.surface_get_material(i)
			if m and m.resource_name == "Glass":
				body.set_surface_override_material(i, Mat.vehicle_glass())
		_visual.add_child(body)
		for z in [-2.4, 0.2, 2.4]:
			for side in [-1.0, 1.0]:
				_add_wheel(model["Wheel_0"], Vector3(side * (WIDTH * 0.5 - 0.1), 0.56, z), side, 1.0, z < -2.0)
	else:
		_vis(Vector3(0, 1.4, 0), Vector3(WIDTH, 2.0, LENGTH), dark)
	_lamps(Vector3(0.85, 1.0, -3.8), 7.0)
	var work := OmniLight3D.new()
	work.light_color = Color(0.4, 0.85, 1.0)
	work.light_energy = 1.4
	work.omni_range = 6.0
	work.position = Vector3(0, BED_HEIGHT + 1.7, 1.0)
	_visual.add_child(work)
	_smoke_at([Vector3(-1.2, 0.2, 2.4), Vector3(1.2, 0.2, 2.4)])


## One of the cars from rides.glb: a body box to collide with, the model in
## its paint, four wheels and two headlamps.
func _build_car(id: String) -> void:
	var kit := Humanoid.kit(RIDES)
	var bh := float(veh.get("body_h", 0.9))
	_solid(Vector3(0, 0.25 + bh * 0.5, 0), Vector3(WIDTH - 0.1, bh, LENGTH - 0.2), null)
	if kit.has(String(veh["model"])):
		var body := MeshInstance3D.new()
		body.mesh = kit[String(veh["model"])]
		body.name = "Body"
		var paint := Mat.surface("rusty_metal_02", 1.5, veh["paint"], 0.38, 0.55) if id == "scorcher" or id == "mule" else Mat.flat(veh["paint"], 0.28, 0.45)
		for i in body.mesh.get_surface_count():
			var m := body.mesh.surface_get_material(i)
			if m and m.resource_name == "Paint":
				body.set_surface_override_material(i, paint)
		_visual.add_child(body)
	var wname := String(veh["wheel"])
	var ws := float(veh["wheel_scale"])
	var r := (0.36 if wname == "Ride_Wheel" else 0.46) * ws
	for z in veh["wheel_z"]:
		for side in [-1.0, 1.0]:
			if not kit.has(wname):
				continue
			_add_wheel(kit[wname], Vector3(side * float(veh["wheel_x"]), r, float(z)), side, ws, float(z) < 0.0)
	_lamps(Vector3(0.65, 0.75, -LENGTH * 0.5 - 0.1), 5.0)
	var zr: float = float((veh["wheel_z"] as Array)[1])
	_smoke_at([Vector3(-float(veh["wheel_x"]), 0.15, zr), Vector3(float(veh["wheel_x"]), 0.15, zr)])


## A wheel: a steering pivot at its hub, a half-turn for the left side (so
## the hub cap faces out without a mirroring negative scale, which turned
## wheels inside out once they steered and spun) and the spinning tyre.
func _add_wheel(mesh: Mesh, at: Vector3, side: float, ws: float, front: bool) -> void:
	var pivot := Node3D.new()
	pivot.position = at
	_visual.add_child(pivot)
	var flip := Node3D.new()
	if side < 0.0:
		flip.rotation.y = PI
	pivot.add_child(flip)
	var wmi := MeshInstance3D.new()
	wmi.mesh = mesh
	wmi.scale = Vector3.ONE * ws
	wmi.set_meta("spin", side)
	flip.add_child(wmi)
	_wheels.append(wmi)
	if front:
		_front_wheels.append(pivot)


func _lamps(at: Vector3, energy: float) -> void:
	for x in [-at.x, at.x]:
		var hl := SpotLight3D.new()
		hl.position = Vector3(x, at.y, at.z)
		hl.light_energy = energy
		hl.spot_range = 40.0
		hl.spot_angle = 28.0
		hl.shadow_enabled = true
		_visual.add_child(hl)


## Tyre smoke at the rear wheels: billows while the ride slides.
func _smoke_at(points: Array) -> void:
	_smoke.clear()
	for pt in points:
		var ps := CPUParticles3D.new()
		ps.position = pt
		ps.emitting = false
		ps.amount = 40
		ps.lifetime = 1.4
		ps.local_coords = false
		ps.direction = Vector3(0, 1, 0.4)
		ps.spread = 35.0
		ps.initial_velocity_min = 0.6
		ps.initial_velocity_max = 1.8
		ps.gravity = Vector3(0, 0.4, 0)
		ps.scale_amount_min = 0.6
		ps.scale_amount_max = 1.4
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.3))
		curve.add_point(Vector2(1, 2.2))
		ps.scale_amount_curve = curve
		var q := QuadMesh.new()
		q.size = Vector2(0.9, 0.9)
		var sm := StandardMaterial3D.new()
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		sm.albedo_texture = Mat.radial_texture(1.0)
		sm.albedo_color = Color(0.75, 0.74, 0.72, 0.35)
		sm.vertex_color_use_as_albedo = true
		q.material = sm
		ps.mesh = q
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 0.8))
		grad.set_color(1, Color(1, 1, 1, 0.0))
		ps.color_ramp = grad
		_visual.add_child(ps)
		_smoke.append(ps)


## The driver's cockpit: a dashboard with lit dials, a centre console with
## the gear lever and a steering wheel that turns with your hands. Only the
## local driver sees it, in the cockpit view (player.gd toggles it).
func _build_cockpit() -> void:
	var kit := Humanoid.kit(RIDES)
	cockpit = Node3D.new()
	cockpit.name = "Cockpit"
	cockpit.visible = false
	add_child(cockpit)
	if kit.has("Cockpit_Dash"):
		var d := MeshInstance3D.new()
		d.mesh = kit["Cockpit_Dash"]
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cockpit.add_child(d)
	var col := Node3D.new() # the column: tilted toward the driver
	col.position = Vector3(0, -0.36, -0.42)
	col.rotation.x = deg_to_rad(-22.0)
	cockpit.add_child(col)
	cockpit_wheel = Node3D.new()
	col.add_child(cockpit_wheel)
	if kit.has("Cockpit_Wheel"):
		var w := MeshInstance3D.new()
		w.mesh = kit["Cockpit_Wheel"]
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cockpit_wheel.add_child(w)
	cockpit_shifter = Node3D.new()
	cockpit_shifter.position = Vector3(0.42, -0.53, -0.22)
	cockpit.add_child(cockpit_shifter)
	if kit.has("Cockpit_Shifter"):
		var sh := MeshInstance3D.new()
		sh.mesh = kit["Cockpit_Shifter"]
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cockpit_shifter.add_child(sh)
	var glow := OmniLight3D.new() # the dials light your hands a little
	glow.light_color = Color(0.4, 0.9, 1.0)
	glow.light_energy = 0.5
	glow.omni_range = 1.2
	glow.position = Vector3(0, -0.25, -0.5)
	cockpit.add_child(glow)
	_fit_cockpit()


func _fit_cockpit() -> void:
	var eye: Vector3 = veh["eye"]
	cockpit.position = eye
	# The carrier's cab is wide and tall; the cars are snug.
	cockpit.scale = Vector3.ONE * (1.1 if vehicle == "carrier" else 1.0)


## Everyone: show the ride the host picked (and Rook's garage preview).
func set_vehicle(id: String) -> void:
	if not Vehicles.VEHICLES.has(id):
		return
	vehicle = id
	if _built != id:
		_build_body(id)


## World point where a passenger in seat k sits (their feet).
func seat_point(k: int) -> Vector3:
	var seats: Array = veh["seats"]
	if k < 0 or k >= seats.size():
		return bed_point()
	return global_transform * (seats[k] as Vector3)


func seat_of(peer: int) -> int:
	return seat_peers.find(peer)


## Host: a passenger wants in. Rook gives up his seat if that's the last one.
@rpc("any_peer", "call_local", "reliable")
func request_seat() -> void:
	if not multiplayer.is_server():
		return
	var who := Net.sender_id()
	if who == 0:
		who = multiplayer.get_unique_id()
	if seat_of(who) >= 0 or who == driver_peer:
		return
	var k := seat_peers.find(0)
	if k < 0:
		k = seat_peers.find(-1) # Rook hops out for you
	if k < 0:
		return
	var sp := seat_peers.duplicate()
	sp[k] = who
	seat_peers = sp


@rpc("any_peer", "call_local", "reliable")
func request_leave_seat() -> void:
	if not multiplayer.is_server():
		return
	var who := Net.sender_id()
	if who == 0:
		who = multiplayer.get_unique_id()
	free_seat(who)


func free_seat(who: int) -> void:
	var k := seat_of(who)
	if k >= 0:
		var sp := seat_peers.duplicate()
		sp[k] = 0
		seat_peers = sp


## Where you step out: beside the passenger door.
func exit_point(k: int) -> Vector3:
	var seats: Array = veh["seats"]
	var x := WIDTH * 0.5 + 0.7
	if k >= 0 and k < seats.size() and (seats[k] as Vector3).x < 0.0:
		x = -x
	var z := (seats[k] as Vector3).z if k >= 0 and k < seats.size() else 0.0
	return global_transform * Vector3(x, 0.2, z)


func _solid(pos: Vector3, size: Vector3, mat: Material) -> Node3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	add_child(cs)
	_shapes.append(cs)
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
	_visual.add_child(mi)


# ---------------------------------------------------------------- queries

## World-space point in the middle of the flatbed.
func driver_seat() -> Vector3:
	if vehicle == "carrier":
		return global_transform * Vector3(-0.55, 0.55, -2.55)
	var eye: Vector3 = veh["eye"]
	return global_transform * (eye - Vector3(0, CROUCH_EYE_OFFSET, 0.0))


const CROUCH_EYE_OFFSET := 1.0 # a seated (crouched) player's eye is this far above their feet


## World position of the driver's eye in the cockpit.
func eye_point() -> Vector3:
	return global_transform * (veh["eye"] as Vector3)


## Host: the driver's controls, ~20 times a second.
@rpc("any_peer", "call_local", "unreliable")
func drive_input(v: Vector2, hb: bool = false) -> void:
	if multiplayer.is_server() and Net.sender_id() == driver_peer:
		_input = v
		handbrake = hb
		_input_age = 0.0


func set_local_input(v: Vector2) -> void:
	_input = v
	_input_age = 0.0


func bed_point() -> Vector3:
	return global_transform * Vector3(randf_range(-0.6, 0.6), BED_HEIGHT + 0.2, randf_range(0.0, 2.2))


func is_aboard(p) -> bool:
	if vehicle != "carrier":
		return seat_of(int(p.peer_id)) >= 0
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
	if vehicle != _built:
		_build_body(vehicle)
	if multiplayer.is_server():
		_server_drive(delta)
	else:
		dist = lerpf(dist, net_dist, minf(delta * 8.0, 1.0))
	_place(false)
	_tick_feel(delta)
	if briefed and not _brief_seen: # late joiners get it through the synchronizer
		set_briefed()
	if _rook:
		_tick_gunner(delta)
	if delta > 0.0:
		shown_speed = lerpf(shown_speed, absf(dist - _prev_dist) / delta, minf(delta * 4.0, 1.0))
		var st_in := local_steer if driver_peer == multiplayer.get_unique_id() else steer_in
		var steer_target := st_in * 2.4 if driver_peer != 0 else clampf((lat - _prev_lat) / delta * 0.6, -2.4, 2.4)
		_steer = lerpf(_steer, steer_target, minf(delta * 8.0, 1.0))
		if cockpit_wheel:
			cockpit_wheel.rotation.z = -_steer * 0.75 # lock to lock: about 1.5 turns
		for fw in _front_wheels:
			(fw as Node3D).rotation.y = -_steer * 0.16
	_prev_dist = dist
	_prev_lat = lat
	var thr := throttle_in
	if driver_peer == multiplayer.get_unique_id():
		thr = -_input.y
	var rpm := Vehicles.rpm_at(veh, speed, thr)
	var want_pitch := float(veh.get("engine_pitch", 0.35)) * (0.55 + rpm / float(veh["rpm_max"]) * 1.25)
	_engine.pitch_scale = lerpf(_engine.pitch_scale, want_pitch, minf(delta * 6.0, 1.0))
	_engine.volume_db = lerpf(_engine.volume_db, -10.0 + clampf(absf(thr), 0.0, 1.0) * 6.0, minf(delta * 4.0, 1.0))
	for wmi in _wheels:
		var w3 := wmi as Node3D
		w3.rotation.x = wrapf(w3.rotation.x - float(w3.get_meta("spin", 1.0)) * speed * delta / 0.45, -PI, PI)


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
	var rook_seat := ROOK_SEAT
	var rook_bay := ROOK_BAY
	if vehicle != "carrier":
		var eye: Vector3 = veh["eye"]
		# Seated in the driver's seat (same height as the front passenger seat).
		var front_seat: Vector3 = (veh["seats"] as Array)[0] if not (veh["seats"] as Array).is_empty() else eye - Vector3(0, 1.0, 0)
		rook_seat = Vector3(eye.x, front_seat.y, eye.z)
		var k := seat_peers.find(-1)
		if gunner and k < 0:
			_rook.visible = false # no room: he waits at the garage
			_gun.visible = false
			return
		_rook.visible = true
		if k >= 0:
			rook_bay = (veh["seats"] as Array)[k]
	_gun.visible = gunner
	if not gunner:
		if _rook.position != rook_seat:
			_rook.position = rook_seat
			_rook.rotation = Vector3.ZERO
			_rook.pose = Humanoid.Pose.SIT
			_rook.animate(0.0, 0.0)
		return
	if _rook.position != rook_bay:
		_rook.position = rook_bay
		_rook.pose = Humanoid.Pose.NORMAL if vehicle == "carrier" else Humanoid.Pose.SIT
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
	var want := max_speed * clampf(float(veh["top"]) / 15.5, 1.0, 1.35)
	_input_age += delta
	# Rook takes a free seat to shoot from when you drive (the cars).
	if vehicle != "carrier":
		var rk := seat_peers.find(-1)
		if driver_peer != 0 and rk < 0 and seat_peers.find(0) >= 0:
			var sp := seat_peers.duplicate()
			sp[sp.find(0)] = -1
			seat_peers = sp
		elif driver_peer == 0 and rk >= 0:
			var sp2 := seat_peers.duplicate()
			sp2[rk] = 0
			seat_peers = sp2
	if driver_peer != 0:
		if _input_age > 0.5:
			_input = Vector2.ZERO
			handbrake = false
		# Keys are all-or-nothing: the wheel winds on over a quarter second
		# and snaps back quicker, like a pad's stick.
		var st_rate := 4.5 if absf(_input.x) > absf(steer_in) else 7.0
		steer_in = move_toward(steer_in, _input.x, delta * st_rate)
		throttle_in = -_input.y
	else:
		steer_in = 0.0
		throttle_in = 1.0 if speed < want - 0.5 else 0.0
		lat = move_toward(lat, 0.0, delta * 1.5)
		yaw_off = move_toward(yaw_off, 0.0, delta * 0.8)
		slip = 0.0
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
	if driver_peer != 0:
		_free_drive(delta, new_state == State.WAITING)
	else:
		var accel := 3.0 if want > speed else 6.0
		speed = move_toward(speed, want, delta * accel)
		dist = maxf(dist + speed * delta, 2.0)
		_V = Vector2(0.0, speed)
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


## Host: you at the wheel. A small arcade car model in road space:
## the nose has its own heading (yaw_off), the velocity only swings round to
## follow it as fast as the tyres grip, so a hard turn at speed - or the
## handbrake (SPACE) - steps the tail out into a drift. Hitting the edge of
## the road (the barriers) bounces you back and scrapes the armour.
func _free_drive(delta: float, hold: bool) -> void:
	var thr := throttle_in
	if hold:
		thr = minf(thr, 0.0) # not everyone's aboard: she won't go
	var f := Vector2(-sin(yaw_off), cos(yaw_off)) # forward in road space (x right, y along)
	var r := Vector2(cos(yaw_off), sin(yaw_off)) # right
	var vf := _V.dot(f)
	var vr := _V.dot(r)
	var top := float(veh["top"])
	# Gas / brake / reverse, with the gearbox's shove fading near the top.
	if thr > 0.1:
		if vf < -0.4:
			vf = move_toward(vf, 0.0, float(veh["brake"]) * delta)
		else:
			var g := Vehicles.gear_at(veh, vf, thr)
			var push := float(veh["accel"]) * thr * (1.15 - 0.25 * float(g) / float((veh["gears"] as Array).size() + 1))
			vf += push * (1.0 - clampf(vf / top, 0.0, 1.0) * clampf(vf / top, 0.0, 1.0)) * delta
	elif thr < -0.1:
		if vf > 0.4:
			vf = move_toward(vf, 0.0, float(veh["brake"]) * -thr * delta)
		else:
			vf = move_toward(vf, -float(veh["reverse"]), float(veh["accel"]) * 0.6 * delta)
	else:
		vf = move_toward(vf, 0.0, (0.9 + 0.012 * vf * vf) * delta) # rolling resistance and drag
	if handbrake:
		vf = move_toward(vf, 0.0, 4.0 * delta)
	# Tyres: sideways speed bleeds away by grip; less with the handbrake,
	# and less when you're hard on the gas through a turn (power oversteer).
	var grip := float(veh["grip"])
	if handbrake:
		grip = float(veh["hb_grip"])
	elif thr > 0.6 and absf(steer_in) > 0.4 and vf > top * 0.45:
		grip *= 0.55
	vr *= exp(-grip * delta)
	# Steering: turn rate grows with speed, softens near the top, flips in reverse.
	var spd_k := clampf(absf(vf) / 5.0, 0.0, 1.0) * lerpf(1.0, 0.62, clampf(absf(vf) / top, 0.0, 1.0))
	var target_rate := -steer_in * float(veh["turn"]) * spd_k * signf(vf if absf(vf) > 0.1 else 1.0)
	if handbrake:
		target_rate *= 1.6
	# Self-centre: off the wheel she straightens up with the road.
	if absf(steer_in) < 0.1 and not handbrake:
		target_rate += -yaw_off * 1.2 * clampf(absf(vf) / 8.0, 0.2, 1.0)
	_yaw_rate = lerpf(_yaw_rate, target_rate, minf(delta * (9.0 if grip > 4.0 else 4.0), 1.0))
	# The nose can only swing so far from the road's line: further while drifting.
	var lim := 1.25 if handbrake or absf(vr) > 2.0 else 0.95
	yaw_off = clampf(yaw_off + _yaw_rate * delta, -1.25, 1.25)
	if absf(yaw_off) > lim:
		yaw_off = move_toward(yaw_off, signf(yaw_off) * lim, delta * 1.5)
	f = Vector2(-sin(yaw_off), cos(yaw_off))
	r = Vector2(cos(yaw_off), sin(yaw_off))
	_V = f * vf + r * vr
	speed = vf
	slip = vr
	# Integrate along / across the road.
	dist = maxf(dist + _V.y * delta, 2.0)
	lat += _V.x * delta
	_hit_t -= delta
	if absf(lat) > lat_limit:
		var side := signf(lat)
		lat = side * lat_limit
		var hit := absf(_V.x)
		_V.x = -side * hit * 0.25
		_V.y *= 0.9
		yaw_off *= 0.6
		_yaw_rate = 0.0
		if hit > 3.0 and _hit_t <= 0.0:
			_hit_t = 0.4
			damage(hit * 1.2)
			_scrape.rpc(hit)
	# Wrecks across the road: you stop dead against them.
	for s in stops:
		if dist < s and dist > s - 7.5 - LENGTH * 0.5:
			var hit2 := _V.y
			dist = s - 7.5 - LENGTH * 0.5
			_V.y = minf(_V.y, 0.0)
			if hit2 > 4.0 and _hit_t <= 0.0:
				_hit_t = 0.6
				damage(hit2 * 2.0)
				_scrape.rpc(hit2)


## Everyone: a scrape or a crash - sparks, a crunch, a jolt for the driver.
@rpc("authority", "call_local", "unreliable")
func _scrape(force: float) -> void:
	var at := global_transform * Vector3(signf(lat) * WIDTH * 0.5, 0.8, -LENGTH * 0.3)
	Sfx.play_3d("slam", at, clampf(force * 0.8, 0.0, 8.0), 0.15)
	Fx.burst(level.fx_root if level else self, at, Color(1.0, 0.8, 0.4), int(clampf(force * 2.0, 6.0, 30.0)))
	if level and level.local_player and level.local_player.peer_id == driver_peer:
		level.local_player.shake = maxf(level.local_player.shake, clampf(force * 0.25, 0.5, 2.0))


## Everyone: the ride leans into turns, squats under power, dives on the
## brakes; tyre smoke and a squeal while it slides.
func _tick_feel(delta: float) -> void:
	if _visual == null:
		return
	var lean := clampf(-steer_in * absf(speed) * 0.006 + slip * 0.012, -0.07, 0.07)
	var pitch := clampf(throttle_in * 0.018, -0.03, 0.03) if absf(speed) > 1.0 or throttle_in > 0.1 else 0.0
	_visual.rotation.z = lerpf(_visual.rotation.z, lean, minf(delta * 5.0, 1.0))
	_visual.rotation.x = lerpf(_visual.rotation.x, pitch, minf(delta * 4.0, 1.0))
	var sliding := absf(slip) > 2.2 or (handbrake and absf(speed) > 4.0)
	for ps in _smoke:
		(ps as CPUParticles3D).emitting = sliding
	if _skid:
		_skid.volume_db = lerpf(_skid.volume_db, -2.0 if sliding else -60.0, minf(delta * 8.0, 1.0))
		_skid.pitch_scale = 0.9 + clampf(absf(slip) * 0.03, 0.0, 0.4)
	if sliding and driver_peer == multiplayer.get_unique_id():
		drift_score += absf(slip) * absf(speed) * delta * 2.0
	elif drift_score > 0.0 and driver_peer == multiplayer.get_unique_id():
		drift_score = move_toward(drift_score, 0.0, delta * 400.0)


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
	pos += b.x * lat
	global_transform = Transform3D(Basis(Vector3.UP, _yaw + yaw_off), Vector3(pos.x, 0.0, pos.z))


## Everyone: blow it up.
func explode() -> void:
	Fx.explosion(level.fx_root, global_position + Vector3.UP)
	Fx.fire(level.fx_root, global_position + Vector3.UP * 0.5, 2.5)
	Sfx.play_3d("explosion", global_position, 12.0, 0.0, 200.0)
	_engine.stop()
