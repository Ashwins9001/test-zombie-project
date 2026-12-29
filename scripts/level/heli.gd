extends AnimatableBody3D
## The "Corvid", Vesper's attack gunship in Mercy General (chapter 6). One
## survivor flies it, everyone else rides in the open cabin as a door gunner.
##
## Flow:
##   1. It sits on the Calder Street Clinic roof (pad A). "Fly the gunship"
##      (E at the cockpit door) makes you the pilot; "Climb aboard" (E at the
##      cabin) puts you in the back. It can only lift off once every living
##      survivor is aboard.
##   2. Rescue run (level.gd _tick_rescue): strafe each marked rooftop until
##      the infected on it are dead, land, and the survivors there run aboard
##      and sit in the cabin. The cabin's door walls stay shut while you're
##      down on a rescue roof, so nobody tumbles out.
##   3. Then fly to pad B, the red cross on Mercy General's roof, and land.
##      Everyone gets out, opens the stairwell door and works down past the
##      infected loitering in the stairwell to the shelter.
##
## The hull is assets/models/gunship.glb (built by tools/blender/gunship.py)
## when it exists, with a box-model fallback. Collision is always the same
## invisible boxes, so the model never changes how it flies or lands.
##
## Controls (pilot), arcade-style like Halo vehicles:
##   mouse = where you look; the helicopter turns to follow your view
##   W/S forward/back, A/D strafe, Space climb, C/Ctrl descend, Shift boost,
##   left mouse = chin chaingun (fires where your crosshair points),
##   right mouse = missile from the wing rails (MISSILES of them; big blast),
##   T = cockpit view <-> chase camera behind the helicopter, E = leave the seat (landed only)
##
## Networking: the HOST simulates the flight. The pilot's game sends its
## controls to the host ~60 times a second (pilot_input, unreliable); the host
## moves the helicopter and replicates position/heading/tilt; other players
## smoothly interpolate towards those values. Because it's an AnimatableBody3D,
## physics carries everyone standing in the cabin along with it.
##
## Flight model (host, each physics frame):
##   desired velocity  v* = R(yaw) * (strafe*6, climb*5, -forward*speed)   speed 10 m/s, 17 boosted
##   actual velocity   v  = lerp(v, v*, 1 - e^(-1.3 dt))     floaty, frame-rate independent
##   heading           yaw -> lerp_angle(yaw, view_yaw, 1 - e^(-1.6 dt))
##   tilt              nose dips with forward speed, banks with sideways speed
##   collision         test_move() the step; on contact slide along the surface
##                     (remove the velocity component into the surface normal)

const Humanoid = preload("res://scripts/actors/humanoid.gd")
const Interactable = preload("res://scripts/level/interactable.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")

enum State { PARKED, FLYING, ARRIVED }

const LAYER_WORLD := 1
const LAYER_ZOMBIES := 4
const FLOOR_Y := 0.9 # cabin floor height above the skids
const SPEED := 10.0 # m/s (36 km/h): slow enough to look around and line up the landing
const BOOST_SPEED := 17.0
const STRAFE_SPEED := 6.0
const CLIMB_SPEED := 5.0
const TURN_RATE := 1.6 # how quickly the nose follows your view (1/s)
const ACCEL := 1.3 # how quickly velocity follows the stick (1/s)
const EYE := Vector3(0.0, FLOOR_Y + 1.32, -3.0) # pilot's eye (raised rear seat of the tandem cockpit), right behind the glass
const MAX_ALT := 55.0
const GUN_RATE := 0.085
const GUN_DAMAGE := 38.0
const CABIN := AABB(Vector3(-1.3, FLOOR_Y - 0.3, -1.9), Vector3(2.6, 2.6, 3.8))
const NOSE := Vector3(0, 0.38, -5.0) # chin turret muzzle
const MODEL := "res://assets/models/gunship.glb"
const MISSILES := 12
const MISSILE_SPEED := 18.0 # leaves the rail slowly; its motor accelerates it (throwable.gd)
const MISSILE_CD := 0.55
## Where each wing-rail missile sits (Missile_0..3 in the model); launches
## alternate left and right.
const RAILS := [Vector3(-3.38, 2.15, 0.6), Vector3(-3.02, 2.15, 0.6), Vector3(3.02, 2.15, 0.6), Vector3(3.38, 2.15, 0.6)]
## Cabin seats for rescued survivors: a bench along the rear wall facing
## forward, two places by the front bulkhead facing back (Vesper sits between).
const NPC_SEATS := [[Vector3(-0.8, FLOOR_Y, 1.45), 0.0], [Vector3(0.0, FLOOR_Y, 1.45), 0.0], [Vector3(0.8, FLOOR_Y, 1.45), 0.0],
	[Vector3(-0.85, FLOOR_Y, -1.4), PI], [Vector3(0.85, FLOOR_Y, -1.4), PI]]

# Replicated (host -> everyone)
var state := State.PARKED
var pilot_id := 0
var grounded := true
var firing := false
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_tilt := Vector2.ZERO # x = pitch, y = roll
var net_aim := Vector3.FORWARD
var missiles := MISSILES
var doors_shut := false # level.gd: down on a rescue roof - keep the door walls up

var level = null
var pad_b := Vector3.ZERO
var autopilot := false # dev/test flag --autoheli
var _yaw := 0.0
var _tilt := Vector2.ZERO
var _vel := Vector3.ZERO
var _input := {"move": Vector3.ZERO, "yaw": 0.0, "aim": Vector3.FORWARD, "boost": false, "fire": false, "age": 99.0}
var _gun_cd := 0.0
var _fx_cd := 0.0
var _warn_t := 0.0
var _near_b := false
var _rotor: Node3D
var _tail_rotor: Node3D
var _sound: AudioStreamPlayer3D
var _rotor_speed := 2.0
var _side_walls: Array = []
var _pilot_it: Node3D
var _board_it: Node3D
var _prev_pilot := 0
var _glass: Array = [] # canopy panes: hidden in the pilot's own cockpit view (no haze or glare)
var _cockpit_view := false
var _model: Node3D = null
var _missile_nodes: Array = []
var _missile_cd := 0.0
var _rearm_t := 0.0
var _rail := 0
var seated := 0 # rescued survivors sitting in the cabin


func setup(lvl, pad_pos: Vector3, yaw: float, pad_b_pos: Vector3) -> void:
	level = lvl
	name = "Heli"
	pad_b = pad_b_pos
	_yaw = yaw
	net_yaw = yaw
	net_pos = pad_pos
	position = pad_pos
	rotation.y = yaw
	NetUtil.add_synchronizer(self, ["state", "pilot_id", "grounded", "firing", "net_pos", "net_yaw", "net_tilt", "net_aim", "missiles", "doors_shut"], 0.03)


func _ready() -> void:
	add_to_group("no_climb") # the infected can't scale the gunship (zombie.gd wall climb)
	collision_layer = LAYER_WORLD
	collision_mask = LAYER_WORLD # for test_move against buildings and the ground
	sync_to_physics = true
	_build()


# ---------------------------------------------------------------- queries

func pilot_seat() -> Vector3:
	return global_transform * Vector3(0.0, FLOOR_Y - 0.25, -2.75)


## Next free cabin seat for a rescued survivor: [local position, local yaw].
func take_npc_seat() -> Array:
	var s: Array = NPC_SEATS[seated % NPC_SEATS.size()]
	seated += 1
	return s


## Where survivors run to when boarding (the nearer cabin door, on the roof).
func door_point(from: Vector3) -> Vector3:
	var local := global_transform.affine_inverse() * from
	return global_transform * Vector3(signf(local.x if absf(local.x) > 0.01 else 1.0) * 1.9, 0.0, -0.1)


func seat(i: int) -> Vector3:
	return global_transform * Vector3(-0.6 + 1.2 * (i % 2), FLOOR_Y + 0.2, -0.9 + 0.9 * (i / 2 % 3))


func is_aboard(p: Node3D) -> bool:
	return CABIN.has_point(global_transform.affine_inverse() * p.global_position)


func nose_point() -> Vector3:
	return global_transform * NOSE


func current_yaw() -> float:
	return _yaw


## Current speed in m/s (host simulates it; everyone else estimates it from movement).
var _last_pos := Vector3.ZERO
var _speed := 0.0
var est_vel := Vector3.ZERO # velocity estimated from movement (works on every peer)
func speed() -> float:
	return _speed


## The local pilot is looking from the cockpit: hide the canopy panes (from
## inside they only add haze and reflections - the frame still reads as a
## cockpit), and swap the interior light to a dim one that doesn't wash out
## the view.
func set_cockpit_view(on: bool) -> void:
	if on == _cockpit_view:
		return
	_cockpit_view = on
	for g in _glass:
		g.visible = not on


## Camera for the pilot: cockpit eye, or a chase camera behind and above.
func pilot_camera(view_yaw: float, view_pitch: float, chase: bool) -> Transform3D:
	var look := Basis(Vector3.UP, view_yaw) * Basis(Vector3.RIGHT, view_pitch)
	if not chase:
		var eye := global_transform * EYE
		# Lean with the helicopter's roll a little so you feel the bank.
		return Transform3D(look * Basis(Vector3.BACK, _tilt.y * 0.35), eye)
	var center := global_position + Vector3.UP * 2.0
	var want: Vector3 = center + Basis(Vector3.UP, view_yaw) * Basis(Vector3.RIGHT, clampf(view_pitch * 0.7 - 0.18, -1.2, 0.6)) * Vector3(0, 0, 12.5)
	# Pull the camera in if a building is in the way.
	var q := PhysicsRayQueryParameters3D.create(center, want, LAYER_WORLD, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		want = center.lerp(hit["position"], 0.9)
	return Transform3D(look, want)


# ---------------------------------------------------------------- model

func _build() -> void:
	var hull := Mat.surface("rusty_metal_02", 1.5, Color(0.48, 0.54, 0.5), 0.5, 0.6)
	var dark := Mat.flat(Color(0.06, 0.06, 0.07), 0.6, 0.4)
	var has_model := ResourceLoader.exists(MODEL)
	var shell = null if has_model else hull # the model draws the walls and roof itself
	# Collision: landing gear (what it rests on), the cabin floor, invisible
	# waist-high walls in the door openings (airborne, or down on a rescue
	# roof), bulkheads, roof.
	_solid(Vector3(0, 0.05, -0.3), Vector3(2.4, 0.1, 4.2), null)
	_solid(Vector3(0, FLOOR_Y - 0.1, 0), Vector3(2.4, 0.2, 3.6), Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.31, 0.3), 0.6, 0.5))
	_side_walls.append(_solid(Vector3(-1.25, FLOOR_Y + 0.7, 0), Vector3(0.1, 1.4, 3.6), null))
	_side_walls.append(_solid(Vector3(1.25, FLOOR_Y + 0.7, 0), Vector3(0.1, 1.4, 3.6), null))
	_solid(Vector3(0, FLOOR_Y + 1.0, -1.85), Vector3(2.4, 2.0, 0.1), null) # bulkhead to the cockpit
	_solid(Vector3(0, FLOOR_Y + 1.0, 1.85), Vector3(2.4, 2.0, 0.1), shell) # rear wall
	_solid(Vector3(0, FLOOR_Y + 2.1, 0), Vector3(2.4, 0.12, 3.8), shell) # roof
	if has_model:
		_load_model()
	else:
		_build_box_exterior(hull, dark)
	_build_cockpit(hull, dark)
	# Rear bench for rescued survivors.
	_vis(Vector3(0, FLOOR_Y + 0.22, 1.55), Vector3(2.2, 0.08, 0.45), dark)
	_vis(Vector3(0, FLOOR_Y + 0.65, 1.76), Vector3(2.2, 0.7, 0.06), Mat.organic(Color(0.25, 0.22, 0.18), 0.3, 0.0, 0.9, 0.0, 77))
	# Lights: nav lights, a searchlight under the nose, red cabin light.
	for side in [[-1.2, Color(1.0, 0.1, 0.1)], [1.2, Color(0.1, 1.0, 0.2)]]:
		var nav := OmniLight3D.new()
		nav.light_color = side[1]
		nav.light_energy = 1.5
		nav.omni_range = 5.0
		nav.position = Vector3(side[0] * 2.8, FLOOR_Y + 1.6, 1.8)
		add_child(nav)
	var search := SpotLight3D.new()
	search.light_energy = 14.0
	search.spot_range = 80.0
	search.spot_angle = 26.0
	search.position = Vector3(0, 0.3, -4.2)
	search.rotation = Vector3(-0.9, 0, 0)
	add_child(search)
	var body_light := OmniLight3D.new() # lights the hull so you can see the helicopter in the chase camera
	body_light.light_color = Color(0.85, 0.9, 1.0)
	body_light.light_energy = 1.4
	body_light.omni_range = 10.0
	body_light.position = Vector3(0, FLOOR_Y + 4.5, 3.0)
	add_child(body_light)
	var cabin := OmniLight3D.new()
	cabin.light_color = Color(1.0, 0.4, 0.3)
	cabin.light_energy = 1.0
	cabin.omni_range = 4.0
	cabin.position = Vector3(0, FLOOR_Y + 1.8, 0)
	add_child(cabin)
	# Vesper, the wounded pilot, slumped against the front bulkhead of the cabin.
	var vesper := Humanoid.new()
	vesper.build({"zombie": false,
		"skin": Mat.organic(Color(0.6, 0.45, 0.35), 0.15, 0.0, 0.6, 0.0, 12),
		"shirt": Mat.organic(Color(0.15, 0.18, 0.2), 0.4, 0.3, 0.9, 0.0, 22),
		"pants": Mat.organic(Color(0.12, 0.12, 0.13), 0.35, 0.0, 0.95, 0.0, 32),
		"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
		"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2),
		"armor": Mat.surface("rusty_metal_02", 0.8, Color(0.4, 0.45, 0.5), 0.45, 0.65),
		"visor": Mat.emissive(Color(1.0, 0.3, 0.3), 3.0)})
	vesper.is_zombie = false
	vesper.pose = Humanoid.Pose.CROUCH
	vesper.position = Vector3(0.0, FLOOR_Y, -1.5)
	vesper.rotation.y = PI
	add_child(vesper)
	vesper.animate(0.0, 0.0)
	# Interactions.
	_pilot_it = Interactable.new()
	_pilot_it.name = "HeliPilot"
	_pilot_it.configure("heli_pilot", "Fly the gunship", 0.0, false)
	_pilot_it.radius = 2.6
	_pilot_it.position = Vector3(-1.4, FLOOR_Y + 0.8, -2.6)
	add_child(_pilot_it)
	level.info["interactables"]["HeliPilot"] = _pilot_it
	_board_it = Interactable.new()
	_board_it.name = "HeliBoard"
	_board_it.configure("heli_board", "Climb aboard as a door gunner", 0.0, true)
	_board_it.radius = 3.5
	_board_it.position = Vector3(0, FLOOR_Y + 1.0, 0)
	add_child(_board_it)
	level.info["interactables"]["HeliBoard"] = _board_it
	_sound = AudioStreamPlayer3D.new()
	_sound.stream = Sfx.streams["rotor_loop"][0]
	_sound.unit_size = 15.0
	_sound.max_distance = 220.0
	_sound.volume_db = -6.0
	_sound.autoplay = true
	add_child(_sound)


## The Blender hull (gunship.glb). Its "Hull" material is swapped for the
## game's rusty metal, mapped in the model's own space so it doesn't swim as
## the gunship moves; glass gets the clear canopy material; the rotors and
## rail missiles are picked out by name.
func _load_model() -> void:
	var scene: PackedScene = load(MODEL)
	_model = scene.instantiate()
	_model.name = "Model"
	add_child(_model)
	var metal := StandardMaterial3D.new()
	metal.albedo_texture = load("res://assets/textures/rusty_metal_02_diff.jpg")
	metal.normal_enabled = true
	metal.normal_texture = load("res://assets/textures/rusty_metal_02_nor.jpg")
	metal.roughness_texture = load("res://assets/textures/rusty_metal_02_rough.jpg")
	metal.albedo_color = Color(0.42, 0.46, 0.4)
	metal.metallic = 0.55
	metal.uv1_triplanar = true
	metal.uv1_scale = Vector3.ONE * 0.6
	metal.uv1_triplanar_sharpness = 4.0
	metal.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var clear := _glass_mat()
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var nm := String(m.name)
		if nm.begins_with("FrameGunner"):
			_glass.append(m) # hidden in the cockpit view with the glass
		if nm.begins_with("Glass"):
			m.material_override = clear
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_glass.append(m)
			continue
		for i in m.mesh.get_surface_count():
			var sm := m.mesh.surface_get_material(i)
			if sm and sm.resource_name == "Hull":
				m.set_surface_override_material(i, metal)
		if nm.begins_with("Missile_"):
			_missile_nodes.append(m)
	_missile_nodes.sort_custom(func(a, b): return String(a.name) < String(b.name))
	_rotor = _model.find_child("Rotor", true, false)
	_tail_rotor = _model.find_child("TailRotor", true, false)
	for r in [_rotor, _tail_rotor]:
		for mi in r.find_children("*", "MeshInstance3D", true, false) + ([r] if r is MeshInstance3D else []):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _glass_mat() -> StandardMaterial3D:
	var clear := StandardMaterial3D.new() # the canopy: tinted, see-through glass
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.albedo_color = Color(0.55, 0.75, 0.85, 0.1)
	clear.roughness = 0.05
	clear.metallic_specular = 0.8
	clear.cull_mode = BaseMaterial3D.CULL_DISABLED
	return clear


## The inside of the tandem cockpit (always built; the model is only the
## outer shell): floor, the pilot's raised seat with a low dash and glowing
## flight screens, and the gunner's seat down in the nose. Built for the view
## out: from EYE nothing solid sits between ~55 degrees below the horizon and
## ~55 above except thin canopy frames.
func _build_cockpit(hull: Material, dark: Material) -> void:
	_vis(Vector3(0, FLOOR_Y - 0.4, -2.8), Vector3(1.9, 0.6, 1.8), hull) # pilot floor
	_vis(Vector3(0, 0.55, -4.15), Vector3(1.1, 0.12, 1.0), hull) # gunner floor
	var panel := _vis(Vector3(0, FLOOR_Y + 0.18, -3.42), Vector3(1.3, 0.16, 0.26), Mat.flat(Color(0.16, 0.17, 0.18), 0.6, 0.3))
	panel.rotation.x = 0.55
	var screen := Mat.emissive(Color(0.35, 0.85, 1.0), 0.8)
	var amber := Mat.emissive(Color(1.0, 0.65, 0.25), 0.8)
	for x in [-0.36, 0.36]: # two flight screens
		var mfd := _vis(Vector3(x, FLOOR_Y + 0.25, -3.36), Vector3(0.28, 0.17, 0.02), screen)
		mfd.rotation.x = 0.55
	for i in 4: # small warning lamps
		var lamp := _vis(Vector3(-0.15 + i * 0.1, FLOOR_Y + 0.24, -3.38), Vector3(0.05, 0.035, 0.02), amber)
		lamp.rotation.x = 0.55
	var cockpit_light := OmniLight3D.new() # soft fill from behind the seat: lights the frame, not the glass
	cockpit_light.light_color = Color(0.75, 0.9, 1.0)
	cockpit_light.light_energy = 0.35
	cockpit_light.omni_range = 2.2
	cockpit_light.position = Vector3(0, FLOOR_Y + 1.6, -2.1)
	add_child(cockpit_light)
	_vis(Vector3(0, FLOOR_Y + 0.1, -2.95), Vector3(0.05, 0.6, 0.05), dark) # control stick
	_vis(Vector3(0, FLOOR_Y - 0.05, -2.45), Vector3(0.6, 0.15, 0.6), dark) # pilot seat
	_vis(Vector3(0, FLOOR_Y + 0.35, -2.15), Vector3(0.6, 0.8, 0.1), dark)
	_vis(Vector3(0, 0.75, -3.95), Vector3(0.5, 0.12, 0.5), dark) # gunner seat (empty: the pilot works the turret)
	var gsight := _vis(Vector3(0, 1.05, -4.45), Vector3(0.3, 0.2, 0.15), Mat.flat(Color(0.12, 0.12, 0.13), 0.5, 0.5))
	gsight.rotation.x = 0.3


## The old box-model exterior, used when gunship.glb is missing.
func _build_box_exterior(hull: Material, dark: Material) -> void:
	_vis(Vector3(0, FLOOR_Y - 0.4, 0), Vector3(2.2, 0.6, 3.8), hull) # belly
	_vis(Vector3(0, FLOOR_Y + 0.4, -1.85), Vector3(2.4, 0.8, 0.1), hull) # bulkhead, lower half
	_vis(Vector3(0, FLOOR_Y + 1.9, -1.85), Vector3(2.4, 0.4, 0.1), hull) # bulkhead, top strip
	var frame := Mat.surface("rusty_metal_02", 1.0, Color(0.62, 0.66, 0.64), 0.6, 0.5)
	var clear := _glass_mat()
	for x in [-1.0, 1.0]:
		_vis(Vector3(x, FLOOR_Y - 0.02, -2.8), Vector3(0.06, 0.16, 1.9), hull) # low sills
		_glass.append(_vis(Vector3(x * 0.98, FLOOR_Y + 0.95, -2.85), Vector3(0.03, 1.8, 1.7), clear)) # side windows
		var pillar := _vis(Vector3(x * 0.92, FLOOR_Y + 1.0, -3.6), Vector3(0.045, 1.7, 0.045), frame) # A-pillars
		pillar.rotation.x = 0.35
		_vis(Vector3(x * 0.98, FLOOR_Y + 1.92, -2.85), Vector3(0.04, 0.04, 1.7), frame) # roof rails
	_vis(Vector3(0, FLOOR_Y + 2.0, -2.45), Vector3(2.0, 0.08, 1.2), hull) # cockpit roof
	var canopy := _vis(Vector3(0, FLOOR_Y + 1.0, -3.66), Vector3(1.9, 1.75, 0.03), clear)
	canopy.rotation.x = 0.35
	_glass.append(canopy)
	var chin_glass := _vis(Vector3(0, FLOOR_Y - 0.12, -3.98), Vector3(1.7, 0.45, 0.03), clear)
	chin_glass.rotation.x = 0.9
	_glass.append(chin_glass)
	for g in _glass:
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vis(Vector3(0, FLOOR_Y + 1.88, -3.3), Vector3(1.9, 0.05, 0.05), frame)
	_vis(Vector3(0, FLOOR_Y - 0.4, -3.85), Vector3(1.6, 0.25, 0.35), hull) # nose
	_vis(NOSE + Vector3(0, 0.1, 0.3), Vector3(0.25, 0.25, 0.5), dark) # chin gun
	for side in [-1.0, 1.0]: # stub wings with a missile pod each
		_vis(Vector3(side * 2.4, FLOOR_Y + 1.8, 1.6), Vector3(2.4, 0.12, 1.2), hull)
		_vis(Vector3(side * 3.2, FLOOR_Y + 1.5, 1.3), Vector3(0.4, 0.4, 1.8), dark)
	_vis(Vector3(0, FLOOR_Y + 1.2, 5.0), Vector3(0.5, 0.5, 6.5), hull) # tail boom, fin, tail rotor
	_vis(Vector3(0, FLOOR_Y + 2.0, 8.0), Vector3(0.12, 1.6, 1.0), hull)
	_tail_rotor = Node3D.new()
	_tail_rotor.position = Vector3(0.25, FLOOR_Y + 2.0, 8.0)
	add_child(_tail_rotor)
	var tb := MeshInstance3D.new()
	var tbm := BoxMesh.new()
	tbm.size = Vector3(0.04, 1.6, 0.15)
	tb.mesh = tbm
	tb.material_override = dark
	_tail_rotor.add_child(tb)
	for x in [-1.1, 1.1]: # skids
		_vis(Vector3(x, 0.05, -0.3), Vector3(0.1, 0.1, 4.2), dark)
		for z in [-1.2, 0.8]:
			_vis(Vector3(x * 0.9, 0.45, z), Vector3(0.08, 0.8, 0.08), dark)
	_vis(Vector3(0, FLOOR_Y + 2.5, 0), Vector3(0.2, 0.6, 0.2), dark) # rotor mast and blades
	_rotor = Node3D.new()
	_rotor.position = Vector3(0, FLOOR_Y + 2.85, 0)
	add_child(_rotor)
	for k in 4:
		var blade := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3, 0.04, 6.0)
		blade.mesh = bm
		blade.material_override = dark
		blade.position = Vector3(sin(k * PI / 2.0), 0, cos(k * PI / 2.0)) * 3.0
		blade.rotation.y = k * PI / 2.0
		blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rotor.add_child(blade)


func _solid(pos: Vector3, size: Vector3, mat) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	add_child(cs)
	if mat != null:
		_vis(pos, size, mat)
	return cs


func _vis(pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


# ---------------------------------------------------------------- per frame

func _physics_process(delta: float) -> void:
	var spinning := state == State.FLYING or pilot_id != 0
	_rotor_speed = move_toward(_rotor_speed, (24.0 if not grounded else 14.0) if spinning else 3.0, delta * 5.0)
	_rotor.rotation.y += _rotor_speed * delta
	_tail_rotor.rotation.x += _rotor_speed * 1.6 * delta
	_sound.pitch_scale = 0.55 + _rotor_speed / 40.0
	if multiplayer.is_server():
		_simulate(delta)
	else:
		# Smoothly chase the host's latest values (exponential smoothing).
		var k := 1.0 - exp(-14.0 * delta)
		_yaw = lerp_angle(_yaw, net_yaw, k)
		_tilt = _tilt.lerp(net_tilt, k)
		global_transform = _make_transform(global_position.lerp(net_pos, k))
	# Walls in the door openings: up while airborne and while down on a rescue
	# roof; down once parked or landed at the destination so you can step out.
	var walls_off := grounded and not doors_shut
	for w in _side_walls:
		if w.disabled != walls_off:
			w.set_deferred("disabled", walls_off)
	for i in _missile_nodes.size(): # rail missiles disappear as they're fired
		_missile_nodes[i].visible = missiles > i * MISSILES / _missile_nodes.size()
	_pilot_it.enabled = pilot_id == 0
	if pilot_id != _prev_pilot:
		var old := _prev_pilot
		_prev_pilot = pilot_id
		_pilot_changed(old, pilot_id)
	_gun_fx(delta)
	est_vel = est_vel.lerp((global_position - _last_pos) / maxf(delta, 0.001), 0.2)
	_speed = est_vel.length()
	_last_pos = global_position


func _make_transform(pos: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _tilt.x) * Basis(Vector3.BACK, _tilt.y), pos)


## Host: one step of the flight model.
func _simulate(delta: float) -> void:
	_input["age"] = float(_input["age"]) + delta
	_warn_t -= delta
	var pilot = level.get_player(pilot_id) if pilot_id != 0 else null
	if pilot_id != 0 and (pilot == null or pilot.dead or pilot.downed):
		pilot_id = 0 # the pilot went down: the helicopter hovers until someone else takes over
	var move := Vector3.ZERO
	var view_yaw := _yaw
	var boost := false
	var fire := false
	var aim: Vector3 = _input["aim"]
	if autopilot and pilot_id != 0:
		var r := _autopilot()
		move = r[0]
		view_yaw = r[1]
		fire = r[2]
		if fire:
			aim = r[3]
			if r[4] and missiles > MISSILES - 2: # test: fire a couple of missiles too
				_launch_missile(aim)
	elif pilot_id != 0 and float(_input["age"]) < 0.5:
		move = _input["move"]
		view_yaw = _input["yaw"]
		boost = _input["boost"]
		fire = _input["fire"]
	# Lift-off only with everyone aboard.
	if state == State.PARKED and move.length() > 0.1:
		if level.all_alive_aboard_heli():
			state = State.FLYING
			level.on_heli_takeoff()
		elif _warn_t <= 0.0:
			_warn_t = 3.0
			level.tell_player(pilot_id, "Wait - everyone still alive has to be aboard before you lift off.")
	if state == State.PARKED:
		move = Vector3.ZERO
	doors_shut = state == State.FLYING # down on a rescue roof the door walls stay up
	_yaw = lerp_angle(_yaw, view_yaw, 1.0 - exp(-TURN_RATE * delta))
	var yaw_basis := Basis(Vector3.UP, _yaw)
	var speed := BOOST_SPEED if boost else SPEED
	var desired := yaw_basis * Vector3(move.x * STRAFE_SPEED, 0.0, -move.z * speed) + Vector3.UP * move.y * CLIMB_SPEED
	if pilot_id == 0:
		desired = Vector3.ZERO # nobody at the stick: hover in place
	_vel = _vel.lerp(desired, 1.0 - exp(-ACCEL * delta))
	# Move, sliding along anything we bump into.
	var motion := _vel * delta
	var col := KinematicCollision3D.new()
	for i in 3:
		if not test_move(global_transform, motion, col, 0.02):
			break
		var n := col.get_normal()
		motion = motion.slide(n)
		_vel = _vel.slide(n)
		if i == 2:
			motion = Vector3.ZERO
	var pos := global_position + motion
	pos.y = minf(pos.y, MAX_ALT)
	var b: AABB = level.info["bounds"]
	pos.x = clampf(pos.x, b.position.x - 30.0, b.end.x + 30.0)
	pos.z = clampf(pos.z, b.position.z - 30.0, b.end.z + 30.0)
	grounded = test_move(Transform3D(global_transform.basis, pos), Vector3.DOWN * 0.2, null, 0.02) and _vel.length() < 4.0
	# Tilt: nose down when flying forward, bank when strafing or turning.
	# A real helicopter tips its rotor disc the way it wants to go, so the
	# body leans with the speed it has AND with the stick (acceleration):
	# pushing forward dips the nose hard, pulling back to brake or reverse
	# rears it up, strafing and turning bank it into the move.
	var lv := yaw_basis.inverse() * _vel
	var la := yaw_basis.inverse() * (desired - _vel) # what the stick is asking for
	var turn := wrapf(view_yaw - _yaw, -PI, PI)
	# Looking down at a target dips the nose onto it, so the nose gun and
	# the reticle line up (a gunship hovers nose-down to strafe the ground).
	var aim_v: Vector3 = _input.get("aim", Vector3.FORWARD)
	var aim_dip := clampf(asin(clampf(aim_v.y, -1.0, 1.0)), -0.9, 0.0) * 0.55
	var want_tilt := Vector2(
		clampf(lv.z * 0.022 + la.z * 0.035 + aim_dip, -0.62, 0.42),
		clampf(-lv.x * 0.05 - la.x * 0.05 - turn * 0.3, -0.5, 0.5))
	if grounded:
		want_tilt = Vector2.ZERO
	_tilt = _tilt.lerp(want_tilt, 1.0 - exp(-3.5 * delta))
	global_transform = _make_transform(pos)
	net_pos = pos
	net_yaw = _yaw
	net_tilt = _tilt
	# Nose gun.
	_gun_cd -= delta
	firing = fire and state != State.PARKED
	if firing:
		net_aim = aim
		if _gun_cd <= 0.0:
			_gun_cd = GUN_RATE
			_gun_shot(aim)
	_missile_cd -= delta
	# Down on a roof or the pad: the ground crew's rockets go back on the rails.
	if grounded and state != State.PARKED and missiles < MISSILES:
		_rearm_t -= delta
		if _rearm_t <= 0.0:
			_rearm_t = 0.6
			missiles += 1
	# Getting close to pad B / landing on it (only once the rescues are done).
	var flat := Vector2(pos.x - pad_b.x, pos.z - pad_b.z).length()
	if state == State.FLYING and level.rescues_done():
		if not _near_b and flat < 80.0:
			_near_b = true
			level.on_heli_near_pad_b()
		if grounded and flat < 9.0 and absf(pos.y - pad_b.y) < 2.0:
			state = State.ARRIVED
			level.on_heli_arrived()


## Host: the nose gun hits whatever is under the crosshair.
func _gun_shot(dir: Vector3) -> void:
	var from := nose_point()
	dir = dir.rotated(Vector3.UP, randf_range(-0.015, 0.015))
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 160.0, LAYER_WORLD | LAYER_ZOMBIES, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var c = hit["collider"]
	if c != null and c.has_method("server_hit") and not c.is_dead():
		c.server_hit(GUN_DAMAGE, false, dir, pilot_id)


## Everyone: tracers, impacts and the gun sound while the nose gun fires.
func _gun_fx(delta: float) -> void:
	_fx_cd -= delta
	if not firing or _fx_cd > 0.0:
		return
	_fx_cd = GUN_RATE
	var from := nose_point()
	var to := from + net_aim * 160.0
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD | LAYER_ZOMBIES, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		to = hit["position"]
		if hit["collider"] != null and hit["collider"].has_method("server_hit"):
			Fx.blood(level.fx_root, to, net_aim)
		else:
			Fx.impact(level.fx_root, to, hit["normal"])
	Fx.tracer(level.fx_root, from, to)
	Sfx.play_3d("smg", from, 0.0, 0.08, 160.0)


## Host: the autopilot used by the --autoheli test. level.heli_goal() says
## what to do: fly to a point and land on it, or hover off a rescue roof and
## shoot the infected on it. Returns [move, view_yaw, fire, aim, missile].
func _autopilot() -> Array:
	var goal: Dictionary = level.heli_goal()
	var pos := global_position
	var target: Vector3 = goal.get("pos", pad_b)
	var land: bool = goal.get("land", true)
	var shoot = goal.get("shoot", null)
	if shoot != null: # strafing: hold position 22 m off the roof, 12 m above it, nose on the target
		var away := Vector3(pos.x - target.x, 0, pos.z - target.z)
		if away.length() < 1.0:
			away = Vector3.BACK
		target = target + away.normalized() * 22.0 + Vector3.UP * 12.0
	var to := target - pos
	var flat := Vector2(to.x, to.z).length()
	var view_yaw := _yaw
	if shoot != null:
		var ts: Vector3 = shoot - pos
		view_yaw = atan2(-ts.x, -ts.z)
	elif flat > 3.0:
		view_yaw = atan2(-to.x, -to.z)
	var alt := target.y
	if land:
		alt = maxf(32.0, target.y + 8.0) if flat > 4.0 else target.y
	var move := Vector3(0, clampf((alt - pos.y) / 4.0, -1.0, 1.0), 0)
	var inv := Basis(Vector3.UP, _yaw).inverse()
	var local_to := inv * Vector3(to.x, 0, to.z)
	var lv := inv * _vel
	if pos.y > alt - 12.0 or flat < 12.0:
		# PD controller in the helicopter's frame: steer towards the goal, damped by velocity.
		move.x = clampf(local_to.x * 0.08 - lv.x * 0.25, -1.0, 1.0)
		move.z = clampf(-local_to.z * 0.06 + lv.z * 0.12, -1.0, 1.0)
	var fire := false
	var aim := Vector3.FORWARD
	var missile := false
	if shoot != null and flat < 8.0:
		aim = ((shoot as Vector3) + Vector3.UP * 0.9 - nose_point()).normalized()
		fire = true
		missile = true
	return [move, view_yaw, fire, aim, missile]


# ---------------------------------------------------------------- RPCs and pilot changes

## The pilot's game sends its controls every physics frame.
@rpc("any_peer", "call_local", "unreliable_ordered")
func pilot_input(move: Vector3, view_yaw: float, aim: Vector3, boost: bool, fire: bool) -> void:
	if not multiplayer.is_server() or Net.sender_id() != pilot_id:
		return
	_input = {"move": move, "yaw": view_yaw, "aim": aim.normalized(), "boost": boost, "fire": fire, "age": 0.0}


## Host: someone pressed E on the cockpit door.
func request_pilot(id: int) -> void:
	if pilot_id == 0:
		pilot_id = id
		_input["age"] = 99.0


## The pilot asks to leave the seat (only on the ground, and not on a rescue roof).
@rpc("any_peer", "call_local", "reliable")
func request_leave() -> void:
	if multiplayer.is_server() and Net.sender_id() == pilot_id and grounded and not doors_shut:
		pilot_id = 0


## The pilot pressed right mouse: fire a missile along the aim direction.
@rpc("any_peer", "call_local", "reliable")
func request_missile(aim: Vector3) -> void:
	if multiplayer.is_server() and Net.sender_id() == pilot_id:
		_launch_missile(aim.normalized())


## Host: launch one rail missile (alternating wings). It is a throwable of
## kind "missile" (throwable.gd), which ignores the gunship's own collision.
func _launch_missile(aim: Vector3) -> void:
	if missiles <= 0 or _missile_cd > 0.0 or state == State.PARKED:
		return
	_missile_cd = MISSILE_CD
	missiles -= 1
	var rail: Vector3 = RAILS[_rail % RAILS.size()]
	_rail += 1
	var origin := global_transform * (rail + Vector3(0, 0, -1.6))
	level.request_throw("missile", origin, aim * MISSILE_SPEED + _vel)
	level.play_sound_at.rpc("missile", origin, 6.0)
	level.launch_puff.rpc(origin)
	level.missile_away.rpc(pilot_id, origin, aim)


## Everyone: the pilot changed (pilot_id replicated). The local player starts
## or stops flying.
func _pilot_changed(old_id: int, new_id: int) -> void:
	var me = level.local_player
	if me == null or not is_instance_valid(me):
		return
	if old_id == me.peer_id and new_id != me.peer_id:
		me.stop_piloting()
	if new_id == me.peer_id:
		me.start_piloting(self)
