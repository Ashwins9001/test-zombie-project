extends RefCounted
## Builds a chapter's level from its settings in data/campaign.gd.
##
## Layout: one long street running from z = 0 (start safe room) toward
## z = -length (end safe room, or the pier in the finale). The road is
## x in [-6, 6], sidewalks out to |x| = 9, buildings beyond.
##
## Everything is placed with a seeded random number generator, so the same
## chapter always produces the same level on every player's machine. That is
## how multiplayer peers agree on the map without sending it over the network.

const Mat = preload("res://scripts/fx/materials.gd")
const Props = preload("res://scripts/level/props.gd")
const Interactable = preload("res://scripts/level/interactable.gd")
const Catalog = preload("res://data/catalog.gd")

const ROAD_HALF := 6.0
const KERB := 9.0 # distance from the centre line to the building fronts
const ROOM_HALF := 4.0
const ROOM_DEPTH := 8.0
const WALL := 0.3

var rng := RandomNumberGenerator.new()
var root: Node3D
var chapter: Dictionary
var length := 200.0
var style := "residential"
var finale := false
var half_width := KERB
var info := {}
var _win_dark: Array = []
var _win_lit: Array = []
var _win_board: Array = []
var _dashes: Array = []
var _occupied: Array = [] # [x, z, radius] of placed props, to avoid overlaps
var _blocked_z: Array = [] # [z_min, z_max] ranges kept clear (gate area)
var _pickup_count := 0


func build(parent: Node3D, ch: Dictionary) -> Dictionary:
	root = parent
	chapter = ch
	rng.seed = int(ch["seed"])
	length = ch["length"]
	style = ch["style"]
	half_width = 11.0 if style == "highway" else KERB
	for e in ch["events"]:
		if e["type"] == "finale":
			finale = true
	info = {"spawn_points": [], "player_spawns": [], "end_zone": AABB(), "length": length,
		"gate": {}, "finale": {}, "interactables": {}, "start_door": null}
	_ground()
	if style == "highway":
		_highway()
	else:
		_buildings(-1.0)
		_buildings(1.0)
	_start_room()
	if finale:
		_pier()
	else:
		_end_room()
	_events()
	_street_props()
	_lamps()
	_pickups()
	_spawn_points()
	_flush_multimeshes()
	return info


# ---------------------------------------------------------------- ground

func _ground() -> void:
	var far_end := -length - (60.0 if finale else 25.0)
	var near_end := 25.0
	var total := near_end - far_end
	var cz := (near_end + far_end) * 0.5
	var wet: bool = chapter["rain"]
	Props.blocker(root, Vector3(0, -0.5, cz), Vector3(90, 1.0, total))
	Props.box(root, Vector3(0, -0.04, cz), Vector3(90, 0.1, total), Mat.surface("asphalt_02", 4.0, Color(0.7, 0.7, 0.7), 0.45 if wet else 1.0), false)
	if style != "highway":
		var pave := Mat.surface("concrete_pavement", 2.5, Color(0.75, 0.75, 0.75), 0.6 if wet else 1.0)
		var kerb := Mat.surface("concrete_wall_008", 1.0, Color(0.7, 0.7, 0.7))
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * (ROAD_HALF + 1.5), 0.02, cz), Vector3(3.0, 0.08, total), pave, false)
			Props.box(root, Vector3(side * ROAD_HALF, 0.05, cz), Vector3(0.22, 0.14, total), kerb, false)
	var z := -3.0
	while z > -length:
		_dashes.append(Transform3D(Basis(), Vector3(0, 0.012, z)))
		z -= 6.0


# ---------------------------------------------------------------- buildings

func _buildings(side: float) -> void:
	var z := 16.0
	var end_z := -length if finale else -length - 16.0
	while z > end_z + 1.0:
		var w := rng.randf_range(8.0, 16.0)
		if style == "downtown":
			w = rng.randf_range(10.0, 20.0)
		elif style == "harbor":
			w = rng.randf_range(14.0, 26.0)
		w = minf(w, z - end_z)
		if z < -12.0 and z - w > -length + 14.0 and rng.randf() < 0.18:
			_alley(side, z, 3.6)
			z -= 3.6
			continue
		_building(side, z, w)
		z -= w


func _building(side: float, z_start: float, w: float) -> void:
	var depth := rng.randf_range(12.0, 18.0)
	var h := 10.0
	var mat: Material
	var trim := Mat.surface("concrete_wall_008", 2.0, Color(0.6, 0.6, 0.58))
	match style:
		"downtown":
			h = rng.randf_range(12.0, 32.0)
			mat = Mat.surface("concrete_wall_008", 4.0, Color(0.55, 0.54, 0.52)) if rng.randf() < 0.5 else Mat.surface("red_brick_03", 3.0, Color(0.55, 0.5, 0.48))
		"harbor":
			h = rng.randf_range(7.0, 11.0)
			var tints := [Color(0.7, 0.45, 0.35), Color(0.4, 0.5, 0.6), Color(0.6, 0.6, 0.6), Color(0.45, 0.55, 0.45)]
			mat = Mat.surface("corrugated_iron_02", 3.0, tints[rng.randi() % tints.size()], 0.9, 0.4)
		_:
			h = rng.randf_range(7.0, 14.0)
			if rng.randf() < 0.6:
				mat = Mat.surface("red_brick_03", 3.0, Color(0.75, 0.68, 0.62).darkened(rng.randf() * 0.3))
			else:
				var plaster_tints := [Color(0.75, 0.7, 0.6), Color(0.6, 0.62, 0.6), Color(0.7, 0.6, 0.55)]
				mat = Mat.surface("plastered_wall_04", 4.0, plaster_tints[rng.randi() % plaster_tints.size()])
	var cz := z_start - w * 0.5
	Props.box(root, Vector3(side * (KERB + depth * 0.5), h * 0.5, cz), Vector3(depth, h, w), mat, true)
	# Cornice along the roofline and a ledge between floors.
	Props.box(root, Vector3(side * (KERB - 0.15), h - 0.25, cz), Vector3(0.4, 0.5, w), trim, false)
	if h > 8.0:
		Props.box(root, Vector3(side * (KERB - 0.06), 3.6, cz), Vector3(0.15, 0.25, w), trim, false)

	# Upper-floor windows (collected into MultiMeshes, drawn in one go).
	var face := side * (KERB - 0.04)
	var cols := maxi(1, int((w - 2.0) / 2.8))
	var spacing := (w - 2.0) / cols
	var y := 4.6
	if style != "harbor":
		while y < h - 1.5:
			for c in cols:
				var wz := z_start - 1.0 - spacing * (c + 0.5)
				var t := Transform3D(Basis(), Vector3(face, y + 0.75, wz))
				var r := rng.randf()
				if r < 0.1:
					_win_lit.append(t)
				elif r < 0.25:
					_win_board.append(t)
				else:
					_win_dark.append(t)
			y += 3.3
		# Ground floor: a door and a shopfront, sometimes an awning.
		var door_z := cz + rng.randf_range(-w * 0.3, w * 0.3)
		Props.box(root, Vector3(side * (KERB - 0.05), 1.1, door_z), Vector3(0.1, 2.2, 1.2), Mat.surface("weathered_planks", 1.0, Color(0.35, 0.28, 0.22)), false)
		if rng.randf() < 0.6:
			var shop_z := cz + (w * 0.25 if door_z < cz else -w * 0.25)
			var lit := rng.randf() < 0.3
			var shop_mat: Material = Mat.emissive(Color(0.9, 0.7, 0.45), 0.6) if lit else Mat.glass()
			Props.box(root, Vector3(side * (KERB - 0.04), 1.6, shop_z), Vector3(0.06, 2.0, w * 0.35), shop_mat, false)
			if rng.randf() < 0.5:
				var awning := [Color(0.35, 0.1, 0.08), Color(0.1, 0.25, 0.15), Color(0.12, 0.15, 0.3)][rng.randi() % 3] as Color
				var aw := Props.box(root, Vector3(side * (KERB - 0.75), 3.0, shop_z), Vector3(1.5, 0.08, w * 0.45), Mat.organic(awning, 0.4, 0.0, 0.95, 0.0, 61), false)
				aw.rotation.z = side * 0.2
		# Fire escapes on brick walk-ups.
		if style == "residential" and h > 9.0 and rng.randf() < 0.4:
			_fire_escape(side, cz + rng.randf_range(-w * 0.2, w * 0.2), h)
	else:
		# Warehouse: a big roll-up door and a few high windows.
		Props.box(root, Vector3(side * (KERB - 0.05), 2.2, cz), Vector3(0.1, 4.4, minf(5.0, w * 0.5)), Mat.surface("corrugated_iron_02", 1.5, Color(0.35, 0.35, 0.33), 0.9, 0.5), false)
		for c in cols:
			_win_dark.append(Transform3D(Basis(), Vector3(face, h - 2.0, z_start - 1.0 - spacing * (c + 0.5))))


func _fire_escape(side: float, z: float, h: float) -> void:
	var metal := Mat.surface("rusty_metal_02", 1.0, Color(0.35, 0.3, 0.28), 0.8, 0.7)
	var y := 4.2
	while y < h - 1.0:
		Props.box(root, Vector3(side * (KERB - 0.5), y, z), Vector3(1.0, 0.05, 2.8), metal, false)
		Props.box(root, Vector3(side * (KERB - 0.98), y + 0.5, z), Vector3(0.04, 1.0, 2.8), metal, false)
		var ladder := Props.box(root, Vector3(side * (KERB - 0.5), y + 1.65, z + 0.6), Vector3(0.5, 0.04, 3.6), metal, false)
		ladder.rotation.x = 1.0
		y += 3.3


func _alley(side: float, z_start: float, gap: float) -> void:
	var cz := z_start - gap * 0.5
	Props.box(root, Vector3(side * (KERB + 8.5), 3.0, cz), Vector3(1.0, 6.0, gap), Mat.surface("red_brick_03", 3.0, Color(0.5, 0.48, 0.45)), true)
	info["spawn_points"].append(Vector3(side * (KERB + 5.5), 0.0, cz))
	if rng.randf() < 0.6:
		Props.dumpster(root, Vector3(side * (KERB + 3.0), 0.0, cz), PI / 2.0)


func _highway() -> void:
	var concrete := Mat.surface("concrete_wall_008", 3.0, Color(0.6, 0.6, 0.58))
	var total := length + 50.0
	var cz := -length * 0.5
	for side in [-1.0, 1.0]:
		Props.box(root, Vector3(side * (half_width + 0.3), 2.25, cz), Vector3(0.6, 4.5, total), concrete, true)
		Props.box(root, Vector3(side * (half_width + 0.3), 5.2, cz), Vector3(0.05, 1.4, total), Mat.surface("corrugated_iron_02", 2.0, Color(0.4, 0.38, 0.35), 0.9, 0.6), false)
	# Overhead sign gantries.
	var z := -40.0
	var metal := Mat.surface("rusty_metal_02", 1.0, Color(0.45, 0.45, 0.45), 0.8, 0.7)
	while z > -length + 20.0:
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * (half_width - 0.6), 3.5, z), Vector3(0.35, 7.0, 0.35), metal, true)
		Props.box(root, Vector3(0, 6.8, z), Vector3(half_width * 2.0, 0.4, 0.4), metal, false)
		Props.box(root, Vector3(-3.0, 6.0, z + 0.1), Vector3(5.0, 1.6, 0.08), Mat.emissive(Color(0.05, 0.25, 0.12), 0.25), false)
		z -= rng.randf_range(60.0, 90.0)
	# Broken median of concrete barriers.
	z = -12.0
	while z > -length + 10.0:
		if rng.randf() < 0.65:
			Props.jersey_barrier(root, Vector3(0, 0, z), 0.0)
			_occupied.append([0.0, z, 1.8])
		z -= 3.2


# ---------------------------------------------------------------- safe rooms

## Builds the solid block that surrounds a safe room. front_z = street-facing
## wall; dir = -1 if the room extends toward negative z (end room).
func _room_shell(front_z: float, dir: float, exterior: Material) -> Vector3:
	var interior := Mat.surface("plastered_wall_04", 3.0, Color(0.7, 0.68, 0.62))
	var hw := half_width + 1.0
	var height := 12.0
	var wall_z := front_z + dir * WALL * 0.5
	Props.box(root, Vector3((-hw - 1.0) * 0.5, height * 0.5, wall_z), Vector3(hw - 1.0, height, WALL), exterior, true)
	Props.box(root, Vector3((hw + 1.0) * 0.5, height * 0.5, wall_z), Vector3(hw - 1.0, height, WALL), exterior, true)
	Props.box(root, Vector3(0, 2.5 + (height - 2.5) * 0.5, wall_z), Vector3(2.0, height - 2.5, WALL), exterior, true)
	var room_c := front_z + dir * (WALL + ROOM_DEPTH * 0.5)
	Props.box(root, Vector3(0, 3.2 + (height - 3.2) * 0.5, room_c), Vector3(ROOM_HALF * 2.0, height - 3.2, ROOM_DEPTH), interior, true)
	for side in [-1.0, 1.0]:
		Props.box(root, Vector3(side * (ROOM_HALF + (hw - ROOM_HALF) * 0.5), height * 0.5, room_c), Vector3(hw - ROOM_HALF, height, ROOM_DEPTH), interior, true)
	Props.box(root, Vector3(0, height * 0.5, front_z + dir * (WALL + ROOM_DEPTH + 2.0)), Vector3(hw * 2.0, height, 4.0), interior, true)
	Props.box(root, Vector3(0, 0.01, room_c), Vector3(ROOM_HALF * 2.0, 0.04, ROOM_DEPTH), Mat.surface("concrete_wall_008", 2.0, Color(0.45, 0.45, 0.45)), false)
	# Door frame
	var frame := Mat.surface("rusty_metal_02", 1.0, Color(0.4, 0.38, 0.36), 0.8, 0.6)
	for x in [-1.05, 1.05]:
		Props.box(root, Vector3(x, 1.25, front_z - dir * 0.03), Vector3(0.12, 2.5, 0.12), frame, false)
	Props.box(root, Vector3(0, 2.52, front_z - dir * 0.03), Vector3(2.2, 0.12, 0.12), frame, false)
	# Furniture: a table with supplies and an ammo pile.
	var wood := Mat.surface("weathered_planks", 1.0, Color(0.6, 0.5, 0.4))
	Props.box(root, Vector3(-2.9, 0.45, room_c), Vector3(1.0, 0.9, 2.2), wood, true)
	var ammo := _interactable("Ammo%d" % (0 if dir > 0 else 1), Vector3(2.9, 0.0, room_c), "ammo", "Refill ammo", 0.0, true)
	Props.item_visual(ammo, "ammo")
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.85, 0.6)
	lamp.light_energy = 2.0
	lamp.omni_range = 9.0
	lamp.shadow_enabled = true
	lamp.position = Vector3(0, 2.9, room_c)
	root.add_child(lamp)
	var bulb := Props.box(root, Vector3(0, 3.1, room_c), Vector3(0.15, 0.15, 0.15), Mat.emissive(Color(1.0, 0.85, 0.6), 6.0), false)
	bulb.name = "Bulb"
	return Vector3(0, 0, room_c)


func _start_room() -> void:
	var front := 0.5
	var c := _room_shell(front, 1.0, _facade_mat())
	var door_mat := Mat.surface("rusty_metal_02", 1.5, Color(0.9, 0.35, 0.28), 0.8, 0.6)
	var door := Props.box(root, Vector3(0, 1.25, front + WALL * 0.5), Vector3(2.0, 2.5, 0.12), door_mat, true)
	door.name = "StartDoor"
	info["start_door"] = door
	_interactable("Door", Vector3(0, 1.2, front + WALL + 0.7), "door", "Open the safe room door")
	for p in [Vector3(-0.8, 0.1, c.z - 1.0), Vector3(0.8, 0.1, c.z - 1.0), Vector3(-0.8, 0.1, c.z + 1.5), Vector3(0.8, 0.1, c.z + 1.5)]:
		info["player_spawns"].append(p)


func _end_room() -> void:
	var front := -length - 0.5
	var c := _room_shell(front, -1.0, _facade_mat())
	info["end_zone"] = AABB(Vector3(-ROOM_HALF + 0.3, -1.0, c.z - ROOM_DEPTH * 0.5 + 0.3), Vector3(ROOM_HALF * 2.0 - 0.6, 4.0, ROOM_DEPTH - 0.9))
	# The red "safe house" light above the door.
	Props.box(root, Vector3(0, 2.9, front + 0.1), Vector3(0.5, 0.2, 0.2), Mat.emissive(Color(1.0, 0.12, 0.08), 5.0), false)
	var red := OmniLight3D.new()
	red.light_color = Color(1.0, 0.15, 0.1)
	red.light_energy = 3.0
	red.omni_range = 10.0
	red.position = Vector3(0, 2.8, front + 0.6)
	root.add_child(red)


func _facade_mat() -> Material:
	match style:
		"downtown":
			return Mat.surface("concrete_wall_008", 4.0, Color(0.55, 0.54, 0.52))
		"harbor":
			return Mat.surface("corrugated_iron_02", 3.0, Color(0.5, 0.5, 0.5), 0.9, 0.4)
		"highway":
			return Mat.surface("concrete_wall_008", 3.0, Color(0.6, 0.6, 0.58))
	return Mat.surface("red_brick_03", 3.0, Color(0.7, 0.62, 0.58))


func _pier() -> void:
	var pz := -length
	var deck := Mat.surface("weathered_planks", 2.5, Color(0.55, 0.5, 0.45), 0.8)
	Props.box(root, Vector3(0, 0.03, pz - 16.0), Vector3(30.0, 0.06, 32.0), deck, false)
	# Water
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(500, 500)
	water.mesh = plane
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.02, 0.04, 0.05)
	wmat.metallic = 0.6
	wmat.roughness = 0.08
	wmat.normal_enabled = true
	var wn := NoiseTexture2D.new()
	wn.seamless = true
	wn.as_normal_map = true
	wn.bump_strength = 3.0
	wn.noise = FastNoiseLite.new()
	wmat.normal_texture = wn
	wmat.uv1_scale = Vector3(60, 60, 60)
	water.material_override = wmat
	water.position = Vector3(0, -1.6, pz - 150.0)
	root.add_child(water)
	# Invisible edges + bollards and railings.
	Props.blocker(root, Vector3(-15.5, 2.0, pz - 16.0), Vector3(1.0, 4.0, 32.0))
	Props.blocker(root, Vector3(15.5, 2.0, pz - 16.0), Vector3(1.0, 4.0, 32.0))
	Props.blocker(root, Vector3(0, 2.0, pz - 32.5), Vector3(32.0, 4.0, 1.0))
	var iron := Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.28, 0.26), 0.8, 0.7)
	var z := pz - 2.0
	while z > pz - 32.0:
		for x in [-14.8, 14.8]:
			Props.cylinder(root, Vector3(x, 0.4, z), 0.18, 0.8, iron)
		z -= 4.0
	for x in range(-14, 15, 4):
		Props.cylinder(root, Vector3(x, 0.4, pz - 31.8), 0.18, 0.8, iron)
	# Containers as cover, leaving the centre lane open.
	var colors := [Color(0.6, 0.2, 0.15), Color(0.15, 0.3, 0.5), Color(0.25, 0.45, 0.3), Color(0.6, 0.5, 0.2)]
	for i in 5:
		var side := -1.0 if i % 2 == 0 else 1.0
		var cz := pz - 5.0 - i * 5.0
		Props.container(root, Vector3(side * rng.randf_range(8.0, 11.5), 0, cz), rng.randf_range(-0.3, 0.3), colors[i % colors.size()], rng.randf() < 0.5)
		_occupied.append([side * 10.0, cz, 4.0])
	# Harbormaster's radio.
	Props.box(root, Vector3(5.0, 0.5, pz - 20.0), Vector3(1.4, 1.0, 1.0), Mat.surface("weathered_planks", 1.0, Color(0.5, 0.55, 0.4)), true)
	Props.box(root, Vector3(5.0, 1.15, pz - 20.0), Vector3(0.6, 0.3, 0.35), Mat.flat(Color(0.15, 0.17, 0.14), 0.6, 0.3), false)
	Props.box(root, Vector3(5.0, 1.2, pz - 20.18), Vector3(0.08, 0.06, 0.01), Mat.emissive(Color(1.0, 0.2, 0.1), 4.0), false)
	var radio := _interactable("Radio", Vector3(5.0, 1.3, pz - 20.0), "radio", "Radio the Marigold", 2.0)
	var boat := Props.boat(root)
	boat.position = Vector3(0, -1.0, pz - 160.0)
	boat.visible = false
	var zone := AABB(Vector3(-6.0, -1.0, pz - 31.5), Vector3(12.0, 4.0, 6.0))
	info["end_zone"] = zone
	info["finale"] = {"radio": radio, "boat": boat, "boat_dock": Vector3(0, -1.0, pz - 44.0)}
	for x in [-13.0, 13.0]:
		Props.street_lamp(root, Vector3(x, 0, pz - 14.0), signf(x), "on")


# ---------------------------------------------------------------- events

func _events() -> void:
	for e in chapter["events"]:
		if e["type"] == "gate":
			_gate(e)


func _gate(e: Dictionary) -> void:
	var z: float = e["z"]
	_blocked_z.append([z - 5.0, z + 7.0])
	var metal := Mat.surface("corrugated_iron_02", 2.0, Color(0.42, 0.45, 0.38), 0.9, 0.5)
	var frame := Mat.surface("rusty_metal_02", 1.0, Color(0.4, 0.4, 0.38), 0.8, 0.7)
	for x in [-KERB + 0.3, KERB - 0.3]:
		Props.box(root, Vector3(x, 3.0, z), Vector3(0.6, 6.0, 0.6), frame, true)
	Props.box(root, Vector3(0, 6.2, z), Vector3(KERB * 2.0, 0.5, 0.6), frame, false)
	var gate := Props.box(root, Vector3(0, 2.25, z), Vector3(KERB * 2.0 - 1.2, 4.5, 0.25), metal, true)
	gate.name = "Gate"
	# Military checkpoint dressing.
	Props.sandbags(root, Vector3(-4.5, 0, z + 2.5), 4.0, 0.0)
	Props.sandbags(root, Vector3(4.5, 0, z - 2.5), 4.0, 0.0)
	Props.box(root, Vector3(-7.2, 1.2, z + 4.0), Vector3(2.2, 2.4, 2.2), Mat.surface("corrugated_iron_02", 1.5, Color(0.35, 0.4, 0.3), 0.9, 0.4), true) # guard booth
	var gen := Props.box(root, Vector3(7.3, 0.55, z + 3.0), Vector3(1.0, 1.1, 1.6), Mat.surface("rusty_metal_02", 1.0, Color(0.6, 0.55, 0.3), 0.8, 0.6), true)
	Props.box(gen, Vector3(-0.51, 0.25, 0), Vector3(0.02, 0.12, 0.12), Mat.emissive(Color(1.0, 0.2, 0.1), 3.0), false)
	var panel := _interactable("Gate", Vector3(6.6, 1.1, z + 3.0), "gate", "Start the generator (this will be LOUD)", 1.5)
	info["gate"] = {"body": gate, "z": z, "duration": e["duration"], "panel": panel, "after": e.get("objective_after", "")}


# ---------------------------------------------------------------- street dressing

func _is_free(x: float, z: float, r: float) -> bool:
	if z > -6.0 or z < -length + 6.0:
		return false
	for b in _blocked_z:
		if z > b[0] and z < b[1]:
			return false
	for o in _occupied:
		if Vector2(x - o[0], z - o[1]).length() < r + float(o[2]):
			return false
	return true


func _street_props() -> void:
	var car_colors := [Color(0.5, 0.5, 0.52), Color(0.08, 0.08, 0.09), Color(0.35, 0.08, 0.07), Color(0.12, 0.18, 0.28), Color(0.6, 0.58, 0.55), Color(0.25, 0.28, 0.22), Color(0.45, 0.38, 0.25)]
	var cars: int = chapter["cars"]
	var burning: int = chapter["burning"]
	for i in cars:
		for attempt in 30:
			var z := rng.randf_range(-length + 8.0, -8.0)
			var x := 0.0
			var yaw := 0.0
			if style == "highway":
				x = rng.randf_range(-half_width + 1.5, half_width - 1.5)
				yaw = rng.randf_range(-0.6, 0.6) + (PI if rng.randf() < 0.3 else 0.0)
			elif rng.randf() < 0.2:
				x = rng.randf_range(-3.5, 3.5) # crashed in the road
				yaw = rng.randf() * TAU
			else:
				var side := -1.0 if rng.randf() < 0.5 else 1.0
				x = side * (ROAD_HALF - 1.3) + rng.randf_range(-0.2, 0.2)
				yaw = (0.0 if side > 0.0 else PI) + rng.randf_range(-0.12, 0.12)
			if _is_free(x, z, 2.4):
				Props.car(root, Vector3(x, 0, z), yaw, car_colors[rng.randi() % car_colors.size()], i < burning)
				_occupied.append([x, z, 2.4])
				break

	# Half-street blockades every so often, forcing you to zig-zag.
	var bz := -35.0
	while bz > -length + 25.0:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		if _is_free(side * 4.5, bz, 0.5):
			match style:
				"highway":
					for k in 3:
						Props.jersey_barrier(root, Vector3(side * (2.5 + k * 3.0), 0, bz), PI / 2.0)
				"downtown":
					Props.sandbags(root, Vector3(side * 4.8, 0, bz), 7.5, 0.0)
				_:
					Props.wood_barricade(root, Vector3(side * 4.8, 0, bz), 7.5, 0.0, rng)
			_occupied.append([side * 4.5, bz, 4.0])
		bz -= rng.randf_range(40.0, 65.0)

	if style != "highway":
		for i in 6:
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var z := rng.randf_range(-length + 8.0, -8.0)
			if _is_free(side * (KERB - 1.1), z, 1.3):
				Props.dumpster(root, Vector3(side * (KERB - 1.1), 0, z), PI / 2.0 + rng.randf_range(-0.2, 0.2))
				_occupied.append([side * (KERB - 1.1), z, 1.3])
	for i in 7:
		var x := rng.randf_range(-half_width + 1.0, half_width - 1.0)
		var z := rng.randf_range(-length + 8.0, -8.0)
		if _is_free(x, z, 0.8):
			Props.barrel(root, Vector3(x, 0, z), rng.randf() < 0.5)
			_occupied.append([x, z, 0.8])
	for i in 16:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var z := rng.randf_range(-length + 4.0, -4.0)
		Props.trash_pile(root, Vector3(side * rng.randf_range(7.0, half_width - 0.6), 0, z), rng)
	# Rubble and blood on the road (purely visual).
	var rubble := Mat.surface("concrete_wall_008", 1.0, Color(0.55, 0.55, 0.52))
	for i in 60:
		var s := rng.randf_range(0.08, 0.35)
		var chunk := Props.box(root, Vector3(rng.randf_range(-half_width, half_width), s * 0.3, rng.randf_range(-length, 0.0)), Vector3(s, s * 0.6, s * 0.8), rubble, false, rng.randf() * TAU)
		chunk.rotation.x = rng.randf_range(-0.4, 0.4)
	for i in 14:
		var d := Decal.new()
		d.texture_albedo = Mat.splat_texture(i % 4)
		var sz := rng.randf_range(1.0, 2.6)
		d.size = Vector3(sz, 1.0, sz)
		d.cull_mask = 1
		d.position = Vector3(rng.randf_range(-half_width, half_width), 0.3, rng.randf_range(-length, -5.0))
		d.rotation.y = rng.randf() * TAU
		root.add_child(d)


func _lamps() -> void:
	var spacing: float = chapter["lamp_spacing"]
	var z := -6.0
	var side := 1.0
	var limit := -length + (0.0 if finale else 4.0)
	while z > limit:
		var r := rng.randf()
		var condition := "on" if r < 0.68 else ("faulty" if r < 0.85 else "off")
		var x := side * (half_width - (0.4 if style == "highway" else 1.0))
		Props.street_lamp(root, Vector3(x, 0, z), side, condition)
		_occupied.append([x, z, 0.5])
		side = -side
		z -= spacing


func _pickups() -> void:
	var kinds := ["pills", "medkit", "pills", "grenade", "molotov"]
	if chapter["length"] > 220.0:
		kinds.append("grenade")
	for kind in kinds:
		for attempt in 30:
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var x := side * rng.randf_range(6.8, half_width - 1.2)
			var z := rng.randf_range(-length + 15.0, -15.0)
			if _is_free(x, z, 0.8):
				var node := _interactable("Pickup%d" % _pickup_count, Vector3(x, 0.0, z), "pickup", "Pick up " + Catalog.item_name(kind), 0.0, false, {"item": kind})
				Props.item_visual(node, kind)
				_pickup_count += 1
				_occupied.append([x, z, 0.8])
				break
	# An extra ammo pile halfway through.
	for attempt in 30:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var z := -length * 0.5 + rng.randf_range(-15.0, 15.0)
		var x := side * (half_width - 1.4)
		if _is_free(x, z, 1.0):
			var ammo := _interactable("Ammo2", Vector3(x, 0.0, z), "ammo", "Refill ammo", 0.0, true)
			Props.item_visual(ammo, "ammo")
			_occupied.append([x, z, 1.0])
			break


func _spawn_points() -> void:
	var z := -14.0
	while z > -length + 6.0:
		for side in [-1.0, 1.0]:
			var x: float = side * (half_width - 0.9)
			if _is_free(x, z, 1.0):
				info["spawn_points"].append(Vector3(x, 0.0, z))
		var cx := rng.randf_range(-4.0, 4.0)
		if _is_free(cx, z + 3.0, 1.5):
			info["spawn_points"].append(Vector3(cx, 0.0, z + 3.0))
		z -= 6.0
	if finale:
		var pz := -length
		for p in [Vector3(-12, 0, pz - 8), Vector3(12, 0, pz - 12), Vector3(-12, 0, pz - 26), Vector3(12, 0, pz - 28), Vector3(0, 0, pz + 6)]:
			info["spawn_points"].append(p)


func _interactable(node_name: String, pos: Vector3, action: String, prompt: String, hold: float = 0.0, local_only: bool = false, data: Dictionary = {}) -> Node3D:
	var it := Interactable.new()
	it.name = node_name
	it.configure(action, prompt, hold, local_only, data)
	root.add_child(it)
	it.position = pos
	info["interactables"][node_name] = it
	return it


# ---------------------------------------------------------------- multimeshes

func _flush_multimeshes() -> void:
	var win := BoxMesh.new()
	win.size = Vector3(0.08, 1.5, 1.1)
	_mm(_win_dark, win, Mat.glass())
	var lit_mat := Mat.emissive(Color(0.95, 0.7, 0.42), 1.1)
	_mm(_win_lit, win, lit_mat)
	var board := BoxMesh.new()
	board.size = Vector3(0.14, 1.55, 1.15)
	_mm(_win_board, board, Mat.surface("weathered_planks", 1.0, Color(0.6, 0.5, 0.4)))
	var dash := BoxMesh.new()
	dash.size = Vector3(0.14, 0.005, 2.4)
	_mm(_dashes, dash, Mat.flat(Color(0.55, 0.5, 0.35), 0.8))


func _mm(transforms: Array, mesh: Mesh, mat: Material) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	root.add_child(mmi)
