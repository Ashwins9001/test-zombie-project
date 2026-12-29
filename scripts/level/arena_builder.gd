extends RefCounted
## Kappa Relay: the free-for-all arena (data/pvp.gd), an 84 x 84 m relay
## station on a plateau at dusk. Classic three-lane layout:
##
##   * Centre: a raised plaza with gentle ramps on every side and a hologram
##     mast as the landmark; low walls on its corners for cover.
##   * Two two-storey habs in opposite corners (north-west, south-east): ground
##     floor rooms, an inside ramp to an upper floor whose windows overlook the
##     plaza.
##   * West lane: a container yard (stacked boxes make sightline breaks).
##   * East lane: a covered walkway of arches with neon strips.
##   * Two sniper perches in the other corners, reached by ramps.
##
## Everything walkable is a smooth ramp or flat slab (no step-ups to snag on),
## all edges are trimmed and lit, and the whole thing is static boxes so the
## navmesh, physics and multiplayer need nothing special.
## Returns the same info dictionary as level_builder.gd.

const Props = preload("res://scripts/level/props.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const LAYER_WORLD := 1
const HALF := 42.0

var root: Node3D
var info := {}

var floor_mat: Material
var wall_mat: Material
var metal_mat: Material
var trim_mat: Material
var panel_mat: Material
var cyan: Material
var magenta: Material
var amber: Material


func build(parent: Node3D, _ch: Dictionary) -> Dictionary:
	root = Node3D.new()
	root.name = "Arena"
	parent.add_child(root)
	info = {"spawn_points": [], "player_spawns": [], "end_zone": AABB(Vector3(0, -500, 0), Vector3.ONE), "start_zone": AABB(),
		"path": [], "length": 0.0, "interactables": {}, "start_door": null, "scare_points": [],
		"blockades": [], "finale": {}, "bounds": AABB(), "beacon": {}, "wrecks": [],
		"safe_zones": [], "lurk_points": [], "rescue_roofs": [], "roof_points": [], "pvp_spawns": []}
	floor_mat = Mat.surface("concrete_pavement", 5.0, Color(0.78, 0.78, 0.82), 0.85)
	wall_mat = Mat.surface("concrete_wall_008", 4.0, Color(0.82, 0.83, 0.88), 0.9)
	metal_mat = Mat.surface("corrugated_iron_02", 2.0, Color(0.42, 0.47, 0.55), 0.55, 0.6)
	panel_mat = Mat.surface("rusty_metal_02", 2.5, Color(0.55, 0.57, 0.62), 0.5, 0.75)
	trim_mat = Mat.flat(Color(0.07, 0.075, 0.09), 0.4, 0.7)
	cyan = Mat.emissive(Color(0.25, 0.85, 1.0), 4.0)
	magenta = Mat.emissive(Color(1.0, 0.25, 0.7), 4.0)
	amber = Mat.emissive(Color(1.0, 0.62, 0.2), 4.0)
	_ground()
	_perimeter()
	_plaza()
	_hab(Vector3(-25.0, 0, -24.0), 0.0, cyan)
	_hab(Vector3(25.0, 0, 24.0), PI, magenta)
	_container_yard()
	_arcade()
	_perch(Vector3(30.0, 0, -30.0), PI * 0.25)
	_perch(Vector3(-30.0, 0, 30.0), PI * 1.25)
	_scatter_cover()
	_spawns()
	# A loop round the lanes: the level code measures "progress" along a path.
	var path := [Vector3(-34, 0, 34), Vector3(-34, 0, -34), Vector3(34, 0, -34), Vector3(34, 0, 34), Vector3(-34, 0, 34)]
	info["path"] = path
	info["length"] = 68.0 * 4.0
	info["bounds"] = AABB(Vector3(-HALF - 6, -2.0, -HALF - 6), Vector3(HALF * 2 + 12, 20.0, HALF * 2 + 12))
	info["player_spawns"] = info["pvp_spawns"].map(func(s): return s[0])
	return info


# ---------------------------------------------------------------- helpers

func _box(pos: Vector3, size: Vector3, mat: Material, collide: bool = true, rot_y: float = 0.0, parent: Node3D = null) -> Node3D:
	var b := Props.box(parent if parent else root, pos, size, mat, collide, rot_y)
	return b


## A smooth ramp: `from` is the bottom edge centre, rising `rise` metres
## over `run` metres along `dir_yaw` (0 = towards -z).
func _ramp(from: Vector3, run: float, rise: float, width: float, dir_yaw: float, mat: Material, parent: Node3D = null) -> void:
	var p: Node3D = parent if parent else root
	var length := sqrt(run * run + rise * rise)
	var angle := atan2(rise, run)
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	var fwd := Vector3(-sin(dir_yaw), 0, -cos(dir_yaw))
	var thick := 0.3
	var centre := from + fwd * run * 0.5 + Vector3.UP * (rise * 0.5)
	body.transform = Transform3D(Basis(Vector3.UP, dir_yaw) * Basis(Vector3.RIGHT, angle), centre - (Basis(Vector3.UP, dir_yaw) * Basis(Vector3.RIGHT, angle)).y * thick * 0.5)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, thick, length)
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = shape.size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	# Glowing edge strips up both sides.
	for sx in [-1.0, 1.0]:
		var strip := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.06, 0.04, length)
		strip.mesh = sm
		strip.material_override = cyan
		strip.position = Vector3(sx * (width * 0.5 - 0.05), thick * 0.5 + 0.01, 0)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(strip)
	p.add_child(body)


func _light(pos: Vector3, color: Color, energy: float = 2.0, rng: float = 10.0, shadows: bool = false, parent: Node3D = null) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.4
	l.shadow_enabled = shadows
	l.position = pos
	(parent if parent else root).add_child(l)


func _neon(pos: Vector3, size: Vector3, mat: Material, parent: Node3D = null) -> void:
	var n := _box(pos, size, mat, false, 0.0, parent)
	(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---------------------------------------------------------------- the map

func _ground() -> void:
	_box(Vector3(0, -0.25, 0), Vector3(HALF * 2 + 12, 0.5, HALF * 2 + 12), floor_mat)
	# Painted lane lines and inlaid light strips (no collision, flush with the floor).
	var paint := Mat.flat(Color(0.85, 0.7, 0.2), 0.7)
	for x in [-14.0, 14.0]:
		_neon(Vector3(x, 0.012, 0), Vector3(0.18, 0.02, HALF * 2 - 4), paint)
	for z in [-14.0, 14.0]:
		_neon(Vector3(0, 0.012, z), Vector3(HALF * 2 - 4, 0.02, 0.18), paint)
	for i in 8:
		var a := i * TAU / 8.0
		_neon(Vector3(cos(a) * 11.5, 0.015, sin(a) * 11.5), Vector3(1.6, 0.02, 0.12), cyan)
	# Floor plates under the plaza ring (darker metal).
	_box(Vector3(0, 0.005, 0), Vector3(26, 0.01, 26), panel_mat, false)


func _perimeter() -> void:
	var h := 7.0
	for s in [-1.0, 1.0]:
		_box(Vector3(0, h * 0.5, s * (HALF + 0.5)), Vector3(HALF * 2 + 2, h, 1.0), wall_mat)
		_box(Vector3(s * (HALF + 0.5), h * 0.5, 0), Vector3(1.0, h, HALF * 2 + 2), wall_mat)
		# Trim and neon along the top, buttresses every 12 m.
		_box(Vector3(0, h + 0.15, s * (HALF + 0.5)), Vector3(HALF * 2 + 2.4, 0.3, 1.4), trim_mat)
		_box(Vector3(s * (HALF + 0.5), h + 0.15, 0), Vector3(1.4, 0.3, HALF * 2 + 2.4), trim_mat)
		_neon(Vector3(0, h - 0.6, s * HALF), Vector3(HALF * 2, 0.1, 0.06), magenta if s > 0 else cyan)
		_neon(Vector3(s * HALF, h - 0.6, 0), Vector3(0.06, 0.1, HALF * 2), amber)
		var k := -HALF + 6.0
		while k < HALF - 3.0:
			_box(Vector3(k, h * 0.5, s * (HALF - 0.2)), Vector3(0.8, h, 0.8), trim_mat)
			_box(Vector3(s * (HALF - 0.2), h * 0.5, k), Vector3(0.8, h, 0.8), trim_mat)
			k += 12.0
	# Floodlight masts in the corners.
	for cx in [-1.0, 1.0]:
		for cz in [-1.0, 1.0]:
			var c := Vector3(cx * (HALF - 2.0), 0, cz * (HALF - 2.0))
			Props.cylinder(root, c + Vector3(0, 6, 0), 0.25, 12.0, trim_mat)
			_box(c + Vector3(0, 12.2, 0), Vector3(1.6, 0.4, 0.6), panel_mat, false, atan2(cx, cz))
			var spot := SpotLight3D.new()
			spot.light_color = Color(1.0, 0.92, 0.82)
			spot.light_energy = 3.0
			spot.spot_range = 70.0
			spot.spot_angle = 42.0
			spot.shadow_enabled = true
			spot.position = c + Vector3(0, 12.0, 0)
			root.add_child(spot)
			spot.look_at(Vector3(-cx * 6.0, 0, -cz * 6.0), Vector3.UP)


func _plaza() -> void:
	var h := 1.2
	var half := 8.0
	_box(Vector3(0, h * 0.5, 0), Vector3(half * 2, h, half * 2), panel_mat)
	_box(Vector3(0, h + 0.02, 0), Vector3(half * 2 - 0.6, 0.04, half * 2 - 0.6), floor_mat, false)
	for s in [-1.0, 1.0]:
		_neon(Vector3(0, h - 0.1, s * (half + 0.01)), Vector3(half * 2, 0.06, 0.04), cyan)
		_neon(Vector3(s * (half + 0.01), h - 0.1, 0), Vector3(0.04, 0.06, half * 2), cyan)
	# A ramp in the middle of each side.
	for i in 4:
		var yaw := i * PI / 2.0
		var out := Vector3(sin(yaw), 0, cos(yaw))
		_ramp(out * (half + 5.0), 5.0, h, 5.0, yaw, floor_mat)
	# Hologram mast: dark plinth, glowing core, two floating rings.
	Props.cylinder(root, Vector3(0, h + 0.5, 0), 1.3, 1.0, trim_mat)
	var core := Props.cylinder(root, Vector3(0, h + 4.5, 0), 0.35, 7.0, cyan)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.3
	cyl.height = 8.0
	cs.shape = cyl
	cs.position = Vector3(0, h + 4.0, 0)
	body.add_child(cs)
	root.add_child(body)
	for k in 2:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 1.5 + k * 0.6
		tm.outer_radius = 1.62 + k * 0.6
		ring.mesh = tm
		ring.material_override = magenta if k == 0 else cyan
		ring.position = Vector3(0, h + 3.0 + k * 2.6, 0)
		ring.rotation = Vector3(0.25 * (1 - 2 * k), 0, 0.15)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring)
	_light(Vector3(0, h + 3.0, 0), Color(0.4, 0.85, 1.0), 3.0, 16.0, true)
	# Corner cover: low L-shaped walls on the plaza.
	for cx in [-1.0, 1.0]:
		for cz in [-1.0, 1.0]:
			var c := Vector3(cx * (half - 1.6), h, cz * (half - 1.6))
			_box(c + Vector3(cx * 0.0, 0.55, cz * 1.0), Vector3(3.2, 1.1, 0.5), wall_mat)
			_box(c + Vector3(cx * 1.35, 0.55, 0.0), Vector3(0.5, 1.1, 2.5), wall_mat)
			_neon(c + Vector3(0, 1.12, cz * 1.0), Vector3(3.2, 0.04, 0.52), amber)


## A two-storey hab block. `at` = centre of its footprint, `yaw` turns it.
## Local layout (before turning): 18 m along x, 12 m along z, the open side
## (doors, windows) facing +z (towards the map centre for the NW hab).
func _hab(at: Vector3, yaw: float, accent: Material) -> void:
	var n := Node3D.new()
	n.position = at
	n.rotation.y = yaw
	root.add_child(n)
	var w := 18.0
	var d := 12.0
	var fh := 3.6 # upper floor height
	var h := 7.4
	var t := 0.4
	# Back and side walls (solid), with windows on the upper floor of the sides.
	_box(Vector3(0, h * 0.5, -d * 0.5), Vector3(w, h, t), wall_mat, true, 0.0, n)
	for sx in [-1.0, 1.0]:
		var x: float = sx * w * 0.5
		_box(Vector3(x, fh * 0.5, 0), Vector3(t, fh, d), wall_mat, true, 0.0, n)
		_box(Vector3(x, fh + 0.5, 0), Vector3(t, 1.0, d), wall_mat, true, 0.0, n) # sill
		_box(Vector3(x, h - 0.9, 0), Vector3(t, 1.8, d), wall_mat, true, 0.0, n) # lintel
		for z in [-d * 0.5 + 1.0, 0.0, d * 0.5 - 1.0]:
			_box(Vector3(x, fh + 1.8, z), Vector3(t, 2.0, 1.2), wall_mat, true, 0.0, n) # window posts
	# Front wall: two doorways below, a long window band above.
	var front := d * 0.5
	for seg in [[-w * 0.5, -5.0], [-2.6, 2.6], [5.0, w * 0.5]]:
		var x0: float = seg[0]
		var x1: float = seg[1]
		_box(Vector3((x0 + x1) * 0.5, fh * 0.5, front), Vector3(x1 - x0, fh, t), wall_mat, true, 0.0, n)
	for dx in [-3.8, 3.8]:
		_box(Vector3(dx, fh - 0.5, front), Vector3(2.4, 1.0, t), wall_mat, true, 0.0, n) # over the doors
		_neon(Vector3(dx, fh - 1.05, front + 0.22), Vector3(2.4, 0.06, 0.04), accent, n)
	_box(Vector3(0, fh + 0.55, front), Vector3(w, 1.1, t), wall_mat, true, 0.0, n) # window sill
	_box(Vector3(0, h - 0.9, front), Vector3(w, 1.8, t), wall_mat, true, 0.0, n)
	for x in [-6.0, -2.0, 2.0, 6.0]:
		_box(Vector3(x, fh + 1.85, front), Vector3(0.6, 1.9, t), wall_mat, true, 0.0, n)
	# Upper floor (leaves a hole for the ramp) and the roof.
	_box(Vector3(2.5, fh - 0.15, 0), Vector3(w - 5.0, 0.3, d), panel_mat, true, 0.0, n)
	_box(Vector3(-w * 0.5 + 2.5, fh - 0.15, -d * 0.5 + 2.0), Vector3(5.0, 0.3, 4.0), panel_mat, true, 0.0, n) # landing at the ramp top
	_box(Vector3(0, h + 0.15, 0), Vector3(w + 0.6, 0.3, d + 0.6), metal_mat, true, 0.0, n)
	_box(Vector3(0, h + 0.4, 0), Vector3(w + 0.9, 0.2, d + 0.9), trim_mat, false, 0.0, n)
	# Inside ramp (along the left wall, up towards the back), with a rail.
	_ramp(Vector3(-w * 0.5 + 2.5, 0, d * 0.5 - 1.0), 7.0, fh, 3.2, 0.0, panel_mat, n)
	# Rail along the edge of the upper floor, over the ramp well.
	_box(Vector3(-4.0, fh + 0.5, 2.0), Vector3(0.08, 1.0, 8.0), trim_mat, true, 0.0, n)
	# Furniture-ish cover: consoles and crates.
	_box(Vector3(3.0, 0.55, -3.5), Vector3(4.0, 1.1, 1.2), panel_mat, true, 0.0, n)
	_neon(Vector3(3.0, 1.12, -3.5), Vector3(3.6, 0.04, 0.8), accent, n)
	_box(Vector3(6.5, 0.6, 2.0), Vector3(1.2, 1.2, 1.2), metal_mat, true, 0.3, n)
	_box(Vector3(5.0, fh + 0.55, -3.0), Vector3(3.0, 1.1, 1.0), panel_mat, true, 0.0, n)
	_box(Vector3(-0.5, fh + 0.6, -4.2), Vector3(1.2, 1.2, 1.2), metal_mat, true, 0.0, n)
	# Lights: ceiling strips on both floors and a warm lamp by each door.
	for x in [-4.0, 4.0]:
		_neon(Vector3(x, fh - 0.32, 0), Vector3(3.0, 0.05, 0.3), cyan, n)
		_neon(Vector3(x, h - 0.05, 0), Vector3(3.0, 0.05, 0.3), cyan, n)
		_light(Vector3(x, fh - 0.6, 0), Color(0.75, 0.9, 1.0), 1.6, 9.0, false, n)
		_light(Vector3(x, h - 0.5, 0), Color(0.75, 0.9, 1.0), 1.6, 9.0, false, n)
	for dx in [-3.8, 3.8]:
		_light(Vector3(dx, fh - 0.2, front + 1.2), Color(1.0, 0.7, 0.4), 1.4, 6.0, false, n)
	# Rooftop clutter for the silhouette: vents, an antenna, a beacon.
	_box(Vector3(-5.0, h + 0.9, -2.0), Vector3(2.0, 1.2, 2.0), panel_mat, false, 0.0, n)
	_box(Vector3(4.0, h + 0.7, 2.5), Vector3(3.0, 0.8, 1.4), panel_mat, false, 0.0, n)
	Props.cylinder(n, Vector3(6.5, h + 3.0, -3.5), 0.08, 6.0, trim_mat)
	_neon(Vector3(6.5, h + 6.1, -3.5), Vector3(0.3, 0.3, 0.3), accent, n)
	# Spawns inside, both floors.
	for p in [Vector3(-4.0, 0.1, -3.5), Vector3(6.0, fh + 0.1, 0.0)]:
		info["pvp_spawns"].append([n.transform * p, yaw])


func _container_yard() -> void:
	var cols := [Color(0.65, 0.22, 0.12), Color(0.12, 0.35, 0.55), Color(0.75, 0.6, 0.15), Color(0.2, 0.45, 0.3)]
	var spots := [[Vector3(-33.0, 0, -8.0), 0.0, true], [Vector3(-27.0, 0, -2.0), PI / 2.0, false],
		[Vector3(-34.0, 0, 6.0), 0.0, false], [Vector3(-26.0, 0, 11.0), 0.15, true],
		[Vector3(-20.0, 0, 3.0), 0.0, false], [Vector3(-37.0, 0, 16.0), PI / 2.0, false]]
	for i in spots.size():
		var s: Array = spots[i]
		Props.container(root, s[0], s[1], cols[i % cols.size()], s[2])
	# A gantry crane over the yard (scenery and a landmark).
	for x in [-38.0, -18.0]:
		_box(Vector3(x, 5.0, 4.0), Vector3(0.6, 10.0, 0.6), trim_mat, true)
	_box(Vector3(-28.0, 10.2, 4.0), Vector3(21.0, 0.8, 1.0), amber, false)
	_box(Vector3(-28.0, 10.2, 4.0), Vector3(21.2, 0.5, 1.2), panel_mat, false)
	_light(Vector3(-28.0, 8.5, 4.0), Color(1.0, 0.75, 0.45), 2.5, 18.0, true)


func _arcade() -> void:
	# A covered walkway down the east lane: arches every 6 m, a roof of slats,
	# neon under the beams, low planters between the columns.
	var x := 31.0
	var z := -18.0
	while z <= 12.0:
		for sx in [-1.0, 1.0]:
			_box(Vector3(x + sx * 3.2, 2.0, z), Vector3(0.6, 4.0, 0.6), wall_mat, true)
		_box(Vector3(x, 4.2, z), Vector3(7.2, 0.5, 0.7), trim_mat, true)
		_neon(Vector3(x, 3.92, z), Vector3(6.0, 0.05, 0.12), magenta)
		if z < 12.0:
			_box(Vector3(x - 3.2, 0.45, z + 3.0), Vector3(0.8, 0.9, 3.4), panel_mat, true)
		z += 6.0
	_box(Vector3(x, 4.6, -3.0), Vector3(7.6, 0.15, 31.0), metal_mat, false)
	for zz in [-15.0, -3.0, 9.0]:
		_light(Vector3(x, 3.6, zz), Color(1.0, 0.45, 0.8), 1.8, 11.0, false)


## A sniper perch: a 2.6 m platform with a parapet and a long ramp.
func _perch(at: Vector3, yaw: float) -> void:
	var n := Node3D.new()
	n.position = at
	n.rotation.y = yaw
	root.add_child(n)
	var h := 2.6
	_box(Vector3(0, h * 0.5, 0), Vector3(6.0, h, 6.0), panel_mat, true, 0.0, n)
	_box(Vector3(0, h + 0.5, -2.8), Vector3(6.0, 1.0, 0.4), wall_mat, true, 0.0, n)
	for sx in [-1.0, 1.0]:
		_box(Vector3(sx * 2.8, h + 0.5, -0.8), Vector3(0.4, 1.0, 4.0), wall_mat, true, 0.0, n)
	_neon(Vector3(0, h + 1.02, -2.8), Vector3(6.0, 0.04, 0.42), amber, n)
	_ramp(Vector3(0, 0, 3.0 + 7.0), 7.0, h, 3.0, 0.0, floor_mat, n)
	_light(Vector3(0, h + 2.0, 0), Color(1.0, 0.7, 0.4), 1.5, 8.0, false, n)


func _scatter_cover() -> void:
	# North and south lanes: barrier lines, crate stacks and a few sandbag nests.
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for s in [-1.0, 1.0]:
		for x in [-8.0, 0.0, 8.0]:
			Props.jersey_barrier(root, Vector3(x + s * 2.0, 0, s * 22.0), PI / 2.0 + rng.randf_range(-0.2, 0.2))
		_box(Vector3(s * 12.0, 0.6, s * 31.0), Vector3(1.2, 1.2, 1.2), metal_mat, true, 0.4)
		_box(Vector3(s * 12.8, 1.8, s * 31.2), Vector3(1.2, 1.2, 1.2), metal_mat, true, 0.1)
		_box(Vector3(s * -10.0, 0.6, s * 33.0), Vector3(2.4, 1.2, 1.2), metal_mat, true, 0.0)
		Props.sandbags(root, Vector3(s * -18.0, 0, s * 18.0), 3.0, s * 0.8)
		Props.sandbags(root, Vector3(s * 18.0, 0, s * -10.0), 3.0, 1.2)
	# Glowing bollards round the plaza ramps.
	for i in 4:
		var yaw := i * PI / 2.0
		var out := Vector3(sin(yaw), 0, cos(yaw))
		var side := Vector3(out.z, 0, -out.x)
		for sx in [-1.0, 1.0]:
			var p: Vector3 = out * 13.6 + side * sx * 3.0
			_box(p + Vector3(0, 0.45, 0), Vector3(0.3, 0.9, 0.3), trim_mat, true)
			_neon(p + Vector3(0, 0.8, 0), Vector3(0.32, 0.12, 0.32), cyan)


func _spawns() -> void:
	# Spread round the edge of every lane, facing inwards.
	var pts := [Vector3(-38, 0.1, -38), Vector3(0, 0.1, -38), Vector3(38, 0.1, -20), Vector3(38, 0.1, 38),
		Vector3(0, 0.1, 38), Vector3(-38, 0.1, 22), Vector3(-20, 0.1, 30), Vector3(20, 0.1, -30),
		Vector3(-38, 0.1, 0), Vector3(38, 0.1, 0), Vector3(14, 0.1, -38), Vector3(-14, 0.1, 38)]
	for p in pts:
		info["pvp_spawns"].append([p, atan2(p.x, p.z)])
	for s in info["pvp_spawns"]:
		info["spawn_points"].append(s[0])
