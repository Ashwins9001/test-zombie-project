extends "res://scripts/level/arena_builder.gd"
## Hollow Star: a derelict carrier in high orbit, the free-for-all map built
## for PvP. 96 x 64 m. Original layout, built on the habits good arena
## shooter maps share:
##
##   * Three lanes with different ranges:
##       - north: the Observation Gallery, a long window on the stars, pillars
##         that break up the long sightlines (long range);
##       - centre: the Hangar, a docked shuttle in the middle so nobody can
##         see straight across, an overhead bridge and catwalks for high ground
##         that's exposed from every side (mid range);
##       - south: the Maintenance Tunnels, low ceiling, two parallel corridors,
##         crates and corners (close range).
##   * Two spawn decks at the ends (the Bridge to the west, the Reactor to the
##     east), each joined to all three lanes, so you choose your fight.
##   * Side rooms (the Cargo Hold and Medbay) joining the lanes near each
##     deck, for rotating and flanking without crossing mid.
##   * One window slit from the Gallery into the Hangar: a risky shortcut
##     sightline onto the shuttle.
##   * Rotational symmetry: what one side gets, the other gets turned round.
##
##        z = +32  ######## window to space ########
##                 #  Gallery (pillars)              #
##        z = +18  #==D=====[ slit ]=============D==#
##        BRIDGE   # Cargo |   HANGAR   | Medbay    #  REACTOR
##        (west)   #  hold D  shuttle   D           #  (east)
##                 #       |  catwalks  |           #
##        z = -18  #==D=========D==================D==#
##                 #  Tunnels (two corridors)        #
##        z = -32  ####################################
##                x=-48  -32   -18    0     18    32  48

const HX := 48.0
const HZ := 32.0
const H := 9.0

var glass: Material
var hull_mat: Material
var deck_mat: Material
var red: Material


func build(parent: Node3D, _ch: Dictionary) -> Dictionary:
	root = Node3D.new()
	root.name = "HollowStar"
	parent.add_child(root)
	info = {"spawn_points": [], "player_spawns": [], "end_zone": AABB(Vector3(0, -500, 0), Vector3.ONE), "start_zone": AABB(),
		"path": [], "length": 0.0, "interactables": {}, "start_door": null, "scare_points": [],
		"blockades": [], "finale": {}, "bounds": AABB(), "beacon": {}, "wrecks": [],
		"safe_zones": [], "lurk_points": [], "rescue_roofs": [], "roof_points": [], "pvp_spawns": []}
	deck_mat = Mat.surface("rusty_metal_02", 3.0, Color(0.5, 0.53, 0.58), 0.5, 0.7)
	floor_mat = Mat.surface("concrete_wall_008", 4.0, Color(0.62, 0.64, 0.7), 0.6)
	wall_mat = Mat.surface("corrugated_iron_02", 2.5, Color(0.72, 0.75, 0.8), 0.55, 0.5)
	hull_mat = Mat.surface("concrete_wall_008", 5.0, Color(0.85, 0.87, 0.92), 0.75)
	metal_mat = Mat.surface("corrugated_iron_02", 2.0, Color(0.35, 0.38, 0.45), 0.5, 0.65)
	panel_mat = Mat.surface("rusty_metal_02", 2.5, Color(0.42, 0.44, 0.5), 0.45, 0.75)
	trim_mat = Mat.flat(Color(0.06, 0.065, 0.08), 0.35, 0.75)
	cyan = Mat.emissive(Color(0.25, 0.85, 1.0), 4.0)
	magenta = Mat.emissive(Color(1.0, 0.25, 0.7), 4.0)
	amber = Mat.emissive(Color(1.0, 0.62, 0.2), 4.0)
	red = Mat.emissive(Color(1.0, 0.12, 0.08), 3.5)
	var g := StandardMaterial3D.new()
	g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	g.albedo_color = Color(0.55, 0.75, 1.0, 0.08)
	g.metallic = 0.3
	g.roughness = 0.03
	g.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass = g
	_hull()
	_gallery()
	_hangar()
	_side_rooms()
	_tunnels()
	_bridge_deck()
	_reactor_deck()
	_ship_spawns()
	info["path"] = [Vector3(-40, 0, -28), Vector3(40, 0, -28), Vector3(40, 0, 28), Vector3(-40, 0, 28), Vector3(-40, 0, -28)]
	info["length"] = 80.0 * 2.0 + 56.0 * 2.0
	info["bounds"] = AABB(Vector3(-HX - 6, -2.0, -HZ - 6), Vector3(HX * 2 + 12, 16.0, HZ * 2 + 12))
	info["player_spawns"] = info["pvp_spawns"].map(func(s): return s[0])
	return info


# ---------------------------------------------------------------- helpers

## A wall along x at `z` from x0 to x1, with door gaps [[a, b], ...]. Each
## door gets a header above 3.2 m and glowing jambs.
func _wall_x(z: float, x0: float, x1: float, gaps: Array, h: float = H, mat: Material = null, glow: Material = null) -> void:
	var m: Material = mat if mat else wall_mat
	var x := x0
	gaps.sort_custom(func(a, b): return a[0] < b[0])
	for gp in gaps:
		if gp[0] > x:
			_box(Vector3((x + gp[0]) * 0.5, h * 0.5, z), Vector3(gp[0] - x, h, 0.6), m)
		if h > 3.4:
			_box(Vector3((gp[0] + gp[1]) * 0.5, (h + 3.2) * 0.5, z), Vector3(gp[1] - gp[0], h - 3.2, 0.6), m)
		for jx in [gp[0], gp[1]]:
			_neon(Vector3(jx, 1.6, z), Vector3(0.08, 3.2, 0.66), glow if glow else cyan)
		x = gp[1]
	if x1 > x:
		_box(Vector3((x + x1) * 0.5, h * 0.5, z), Vector3(x1 - x, h, 0.6), m)
	_box(Vector3((x0 + x1) * 0.5, 0.15, z), Vector3(x1 - x0, 0.3, 0.8), trim_mat, false) # kick plate


func _wall_z(x: float, z0: float, z1: float, gaps: Array, h: float = H, mat: Material = null, glow: Material = null) -> void:
	var m: Material = mat if mat else wall_mat
	var z := z0
	gaps.sort_custom(func(a, b): return a[0] < b[0])
	for gp in gaps:
		if gp[0] > z:
			_box(Vector3(x, h * 0.5, (z + gp[0]) * 0.5), Vector3(0.6, h, gp[0] - z), m)
		if h > 3.4:
			_box(Vector3(x, (h + 3.2) * 0.5, (gp[0] + gp[1]) * 0.5), Vector3(0.6, h - 3.2, gp[1] - gp[0]), m)
		for jz in [gp[0], gp[1]]:
			_neon(Vector3(x, 1.6, jz), Vector3(0.66, 3.2, 0.08), glow if glow else cyan)
		z = gp[1]
	if z1 > z:
		_box(Vector3(x, h * 0.5, (z + z1) * 0.5), Vector3(0.6, h, z1 - z), m)
	_box(Vector3(x, 0.15, (z0 + z1) * 0.5), Vector3(0.8, 0.3, z1 - z0), trim_mat, false)


## Glass you can see through but not walk or shoot through.
func _glass(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = glass
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	root.add_child(body)


func _crate(pos: Vector3, s: float, yaw: float = 0.0, accent: Material = null) -> void:
	_box(pos + Vector3(0, s * 0.5, 0), Vector3(s, s, s), metal_mat, true, yaw)
	_box(pos + Vector3(0, s * 0.5, 0), Vector3(s + 0.04, 0.08, s + 0.04), accent if accent else amber, false, yaw)


# ---------------------------------------------------------------- hull

func _hull() -> void:
	# Deck plating, with darker walkways painted through each lane.
	_box(Vector3(0, -0.25, 0), Vector3(HX * 2 + 2, 0.5, HZ * 2 + 2), deck_mat)
	_box(Vector3(0, 0.006, 25), Vector3(64, 0.012, 3.0), panel_mat, false)
	_box(Vector3(0, 0.006, -21.5), Vector3(64, 0.012, 3.0), panel_mat, false)
	_box(Vector3(0, 0.006, 0), Vector3(36, 0.012, 36), floor_mat, false)
	# Outer hull walls. West and east get big viewports, north a long window.
	_wall_x(-HZ - 0.3, -HX - 0.6, HX + 0.6, [], H, hull_mat)
	_box(Vector3(0, 0.6, HZ + 0.3), Vector3(HX * 2 + 1.2, 1.2, 0.6), hull_mat)
	_box(Vector3(0, (H + 7.2) * 0.5, HZ + 0.3), Vector3(HX * 2 + 1.2, H - 7.2, 0.6), hull_mat)
	_glass(Vector3(0, 4.2, HZ + 0.3), Vector3(HX * 2, 6.0, 0.2))
	var fx := -HX
	while fx <= HX + 0.1: # window mullions
		_box(Vector3(fx, 4.2, HZ + 0.15), Vector3(0.5, 6.0, 0.5), trim_mat)
		fx += 8.0
	_neon(Vector3(0, 1.25, HZ), Vector3(HX * 2, 0.06, 0.1), cyan)
	for s in [-1.0, 1.0]:
		var x: float = s * (HX + 0.3)
		_box(Vector3(x, H * 0.5, -21.0), Vector3(0.6, H, 22.0), hull_mat)
		_box(Vector3(x, H * 0.5, 21.0), Vector3(0.6, H, 22.0), hull_mat)
		_box(Vector3(x, 0.75, 0), Vector3(0.6, 1.5, 20.0), hull_mat)
		_box(Vector3(x, (H + 6.5) * 0.5, 0), Vector3(0.6, H - 6.5, 20.0), hull_mat)
		_glass(Vector3(x, 4.0, 0), Vector3(0.2, 5.0, 20.0))
	# Ceiling: solid plating with a glass skylight over the hangar.
	var top := H + 0.15
	_box(Vector3(0, top, 25.0), Vector3(HX * 2 + 1, 0.3, 14.0), panel_mat)
	_box(Vector3(0, top, -25.0), Vector3(HX * 2 + 1, 0.3, 14.0), panel_mat)
	_box(Vector3(-33.0, top, 0), Vector3(30.0, 0.3, 36.0), panel_mat)
	_box(Vector3(33.0, top, 0), Vector3(30.0, 0.3, 36.0), panel_mat)
	_glass(Vector3(0, top, 0), Vector3(36.0, 0.25, 36.0))
	for i in 5: # skylight ribs
		_box(Vector3(-14.4 + i * 7.2, top - 0.3, 0), Vector3(0.4, 0.5, 36.0), trim_mat, false)
	# Ceiling light strips down each lane.
	for x in [-24.0, -8.0, 8.0, 24.0]:
		_neon(Vector3(x, H - 0.05, 25.0), Vector3(6.0, 0.08, 0.4), cyan)
	_neon(Vector3(-40.0, H - 0.05, 0), Vector3(0.4, 0.08, 30.0), cyan)
	_neon(Vector3(40.0, H - 0.05, 0), Vector3(0.4, 0.08, 30.0), magenta)


# ---------------------------------------------------------------- north lane

func _gallery() -> void:
	# The wall between the Gallery and the Hangar / side rooms: a door at each
	# end and a waist-high slit window in the middle (the risky sightline).
	_wall_x(18.0, -32.0, 32.0, [[-26.0, -23.0], [-8.0, 8.0], [23.0, 26.0]])
	_box(Vector3(0, 0.55, 18.0), Vector3(16.0, 1.1, 0.6), wall_mat) # slit sill
	_neon(Vector3(0, 1.12, 18.0), Vector3(16.0, 0.05, 0.64), amber)
	_neon(Vector3(0, 3.18, 18.0), Vector3(16.0, 0.05, 0.64), amber)
	# Pillars every 8 m along the middle of the lane break the long sightline
	# into chunks; the observation planter sits in the centre.
	for i in 8:
		var x := -28.0 + i * 8.0
		if absf(x) < 4.1:
			continue
		_box(Vector3(x, H * 0.5, 25.0), Vector3(1.4, H, 1.4), hull_mat)
		_neon(Vector3(x, 2.4, 25.0), Vector3(1.46, 0.08, 1.46), cyan)
		_light(Vector3(x, 6.0, 25.0), Color(0.6, 0.85, 1.0), 1.4, 12.0)
	# The centre: a ring planter with a hologram of the ship turning above it.
	Props.cylinder(root, Vector3(0, 0.5, 25.0), 2.6, 1.0, hull_mat)
	Props.cylinder(root, Vector3(0, 1.02, 25.0), 2.3, 0.04, Mat.emissive(Color(0.3, 1.0, 0.6), 1.2))
	var holo := Node3D.new()
	holo.position = Vector3(0, 3.2, 25.0)
	holo.add_to_group("drift")
	root.add_child(holo)
	_neon(Vector3(0, 0, 0), Vector3(2.6, 0.5, 0.9), cyan, holo)
	_neon(Vector3(0, 0, 0), Vector3(0.5, 0.3, 2.2), cyan, holo)
	_light(Vector3(0, 3.2, 25.0), Color(0.3, 0.9, 1.0), 2.0, 8.0)
	# Low benches (crouch cover) alternate by the window and by the wall.
	for i in 6:
		var x := -26.0 + i * 10.4
		var z := 29.5 if i % 2 == 0 else 20.6
		_box(Vector3(x, 0.45, z), Vector3(3.2, 0.9, 0.9), panel_mat)
		_neon(Vector3(x, 0.92, z), Vector3(3.2, 0.04, 0.92), amber)


# ---------------------------------------------------------------- centre lane

func _hangar() -> void:
	# Side walls of the hangar: two doors and a wide gap each side.
	for s in [-1.0, 1.0]:
		_wall_z(s * 18.0, -18.0, 18.0, [[-13.0, -10.0], [-3.0, 3.0], [10.0, 13.0]], H, wall_mat, amber)
	# The docked shuttle: breaks the long east-west sightline down the middle.
	var sh := Node3D.new()
	sh.name = "Shuttle"
	root.add_child(sh)
	var hull_w := Mat.flat(Color(0.82, 0.84, 0.88), 0.35, 0.4)
	_box(Vector3(0, 1.8, 0), Vector3(12.0, 2.6, 4.2), hull_w, true, 0.0, sh)
	_box(Vector3(7.2, 1.5, 0), Vector3(2.4, 2.0, 3.4), hull_w, true, 0.0, sh) # nose
	_box(Vector3(8.6, 1.4, 0), Vector3(0.8, 1.4, 2.4), hull_w, true, 0.0, sh)
	_box(Vector3(7.4, 2.35, 0), Vector3(1.8, 0.6, 2.8), Mat.flat(Color(0.05, 0.1, 0.16), 0.05, 0.8), false, 0.0, sh) # canopy
	_box(Vector3(-0.5, 2.35, 0), Vector3(4.0, 0.3, 10.0), hull_w, true, 0.0, sh) # wings (walk under them)
	_box(Vector3(-0.5, 2.52, 0), Vector3(4.0, 0.05, 10.0), magenta, false, 0.0, sh)
	for sz in [-1.0, 1.0]:
		_box(Vector3(-6.6, 1.8, sz * 1.2), Vector3(1.4, 1.4, 1.4), trim_mat, true, 0.0, sh)
		_neon(Vector3(-7.32, 1.8, sz * 1.2), Vector3(0.05, 1.1, 1.1), cyan, sh) # engine glow
		_box(Vector3(2.0, 0.25, sz * 1.6), Vector3(0.3, 0.5, 0.3), trim_mat, false, 0.0, sh) # landing struts
	_neon(Vector3(0, 1.2, 2.12), Vector3(12.0, 0.08, 0.05), cyan, sh)
	_neon(Vector3(0, 1.2, -2.12), Vector3(12.0, 0.08, 0.05), cyan, sh)
	_light(Vector3(-8.4, 1.8, 0), Color(0.3, 0.8, 1.0), 2.0, 7.0, false, sh)
	# High ground: catwalks along the north and south edges, joined by a
	# bridge right over the shuttle. One ramp each, on opposite ends, and you
	# can be seen from almost everywhere up there.
	var ch := 4.0
	_box(Vector3(0, ch - 0.15, 14.5), Vector3(16.0, 0.3, 3.0), panel_mat)
	_box(Vector3(0, ch - 0.15, -14.5), Vector3(16.0, 0.3, 3.0), panel_mat)
	_box(Vector3(0, ch - 0.15, 0), Vector3(3.0, 0.3, 26.0), panel_mat)
	_ramp(Vector3(16.0, 0, 14.5), 8.0, ch, 3.0, PI / 2.0, floor_mat)
	_ramp(Vector3(-16.0, 0, -14.5), 8.0, ch, 3.0, -PI / 2.0, floor_mat)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]: # catwalk rails on the hangar side, leaving the bridge open
			_box(Vector3(sx * 4.75, ch + 0.5, sz * 13.1), Vector3(6.5, 1.0, 0.12), trim_mat)
			_neon(Vector3(sx * 4.75, ch + 1.02, sz * 13.1), Vector3(6.5, 0.04, 0.14), cyan)
		for sx in [-1.0, 1.0]: # bridge rails
			_box(Vector3(sx * 1.45, ch + 0.5, sz * 7.0), Vector3(0.12, 1.0, 11.6), trim_mat)
	# Low cover on the bridge right above the shuttle.
	_box(Vector3(0, ch + 0.45, 0), Vector3(1.4, 0.9, 0.6), metal_mat)
	# Hangar floor cover: crates and fuel tanks in rotational pairs.
	for s in [-1.0, 1.0]:
		_crate(Vector3(s * 12.0, 0, s * 8.0), 1.4, 0.2, cyan)
		_crate(Vector3(s * 12.6, 1.4, s * 8.3), 1.1, -0.3, cyan)
		_crate(Vector3(s * -10.0, 0, s * 9.5), 1.4, 0.0, cyan)
		_box(Vector3(s * 5.0, 0.6, s * 9.0), Vector3(3.6, 1.2, 1.2), panel_mat) # fuel tank cradle
		Props.cylinder(root, Vector3(s * -14.0, 1.1, s * -4.0), 0.9, 2.2, Mat.flat(Color(0.75, 0.3, 0.1), 0.4, 0.6))
		_neon(Vector3(s * -14.0, 2.22, s * -4.0), Vector3(1.0, 0.04, 1.0), amber)
	# Floor markings and lights.
	for s in [-1.0, 1.0]:
		_neon(Vector3(0, 0.014, s * 6.0), Vector3(20.0, 0.02, 0.15), amber)
	_neon(Vector3(0, 0.014, 0), Vector3(0.15, 0.02, 10.0), amber)
	for x in [-11.0, 11.0]:
		for z in [-11.0, 11.0]:
			var sp := SpotLight3D.new()
			sp.light_color = Color(0.85, 0.92, 1.0)
			sp.light_energy = 3.5
			sp.spot_range = 16.0
			sp.spot_angle = 50.0
			sp.shadow_enabled = x < 0.0 and z < 0.0 or x > 0.0 and z > 0.0
			sp.position = Vector3(x, H - 0.4, z)
			root.add_child(sp)
			sp.look_at(Vector3(x * 0.3, 0, z * 0.3), Vector3.FORWARD)
			_box(Vector3(x, H - 0.25, z), Vector3(1.2, 0.3, 1.2), trim_mat, false)
	_light(Vector3(0, 6.5, 0), Color(0.7, 0.8, 1.0), 2.5, 22.0)


# ---------------------------------------------------------------- side rooms

func _side_rooms() -> void:
	# Doors from the spawn decks into the side rooms.
	_wall_z(-32.0, -18.0, 18.0, [[-10.0, -7.0], [7.0, 10.0]])
	_wall_z(32.0, -18.0, 18.0, [[-10.0, -7.0], [7.0, 10.0]], H, wall_mat, magenta)
	# Cargo Hold (west): crate stacks you can mantle onto for a peek.
	for p in [[-28.0, -13.0, 1.4], [-22.0, -6.0, 1.2], [-27.0, 4.0, 1.6], [-22.5, 13.5, 1.3], [-29.5, 13.0, 1.0]]:
		_crate(Vector3(p[0], 0, p[1]), p[2], 0.3 * p[1], amber)
	_crate(Vector3(-27.0, 1.6, 4.2), 1.0, 0.5, amber)
	_box(Vector3(-25.0, 0.6, -1.0), Vector3(1.2, 1.2, 4.0), metal_mat) # low wall
	_light(Vector3(-25.0, 7.0, 0), Color(1.0, 0.8, 0.55), 2.0, 16.0, true)
	# Medbay (east): beds and a glass partition with a gap.
	for z in [-12.0, -6.0, 6.0, 12.0]:
		_box(Vector3(29.0, 0.4, z), Vector3(2.0, 0.8, 1.0), Mat.flat(Color(0.85, 0.88, 0.9), 0.5))
		_neon(Vector3(30.0, 1.2, z), Vector3(0.05, 0.6, 0.9), Mat.emissive(Color(0.3, 1.0, 0.5), 2.0))
	_glass(Vector3(24.5, 1.5, -6.5), Vector3(0.15, 3.0, 7.0))
	_glass(Vector3(24.5, 1.5, 6.5), Vector3(0.15, 3.0, 7.0))
	for z in [-10.0, -3.0, 3.0, 10.0]:
		_box(Vector3(24.5, 1.5, z), Vector3(0.3, 3.0, 0.3), trim_mat)
	_box(Vector3(21.5, 0.55, 0), Vector3(1.2, 1.1, 3.2), panel_mat) # med cabinet
	_light(Vector3(26.0, 7.0, 0), Color(0.8, 1.0, 0.9), 2.0, 16.0, true)


# ---------------------------------------------------------------- south lane

func _tunnels() -> void:
	_wall_x(-18.0, -32.0, 32.0, [[-26.0, -23.0], [-1.5, 1.5], [23.0, 26.0]])
	# Low ceiling: the tunnels are 3.3 m tall.
	var th := 3.3
	_box(Vector3(0, th + 0.15, -25.0), Vector3(64.0, 0.3, 14.0), panel_mat)
	# Divider between the two corridors, with three crossings.
	_wall_x(-25.0, -32.0, 32.0, [[-21.0, -18.0], [-1.5, 1.5], [18.0, 21.0]], th, metal_mat, red)
	# Pipes along the walls and red emergency lighting.
	for z in [-31.4, -18.6]:
		_box(Vector3(0, 2.7, z), Vector3(64.0, 0.3, 0.3), trim_mat, false)
		_box(Vector3(0, 2.3, z), Vector3(64.0, 0.18, 0.18), Mat.flat(Color(0.5, 0.2, 0.1), 0.6, 0.5), false)
	for x in [-26.0, -13.0, 0.0, 13.0, 26.0]:
		_neon(Vector3(x, th - 0.05, -21.5), Vector3(1.6, 0.06, 0.3), red)
		_neon(Vector3(x + 6.0, th - 0.05, -28.5), Vector3(1.6, 0.06, 0.3), red)
		_light(Vector3(x, th - 0.4, -21.5), Color(1.0, 0.25, 0.15), 1.2, 7.0)
		_light(Vector3(x + 6.0, th - 0.4, -28.5), Color(1.0, 0.3, 0.2), 1.0, 7.0)
	# Staggered cover so no corridor is a straight shooting gallery.
	for p in [[-14.0, -20.0], [9.0, -23.0], [-6.0, -29.5], [16.0, -27.0], [-24.0, -30.0], [27.0, -20.5]]:
		_crate(Vector3(p[0], 0, p[1]), 1.2, 0.0, red)
	for s in [-1.0, 1.0]:
		_box(Vector3(s * 8.0, 0.55, -28.5), Vector3(0.6, 1.1, 3.0), metal_mat) # half-walls in the outer corridor
		_box(Vector3(s * 22.0, 0.55, -21.5), Vector3(0.6, 1.1, 3.0), metal_mat)


# ---------------------------------------------------------------- spawn decks

func _bridge_deck() -> void:
	# West: the command bridge. A raised dais with consoles facing the viewport.
	var x0 := -43.0
	_box(Vector3(x0, 0.5, 0), Vector3(6.0, 1.0, 12.0), panel_mat)
	_neon(Vector3(x0 + 3.02, 1.0, 0), Vector3(0.05, 0.05, 12.0), cyan)
	_ramp(Vector3(x0 + 3.0 + 3.0, 0, -3.0), 3.0, 1.0, 3.0, PI / 2.0, floor_mat)
	_ramp(Vector3(x0 + 3.0 + 3.0, 0, 3.0), 3.0, 1.0, 3.0, PI / 2.0, floor_mat)
	for z in [-4.0, 0.0, 4.0]:
		_box(Vector3(x0 - 1.5, 1.5, z), Vector3(1.0, 1.0, 2.4), trim_mat)
		_neon(Vector3(x0 - 1.5, 2.02, z), Vector3(0.9, 0.04, 2.2), Mat.emissive(Color(0.3, 0.9, 1.0), 2.5))
	# Captain's chair.
	_box(Vector3(x0 + 1.0, 1.5, 0), Vector3(0.8, 1.0, 0.8), Mat.flat(Color(0.15, 0.15, 0.18), 0.4))
	# Cover in the deck's lane mouths.
	for z in [-24.0, -14.0, 14.0, 24.0]:
		_box(Vector3(-38.0, 0.6, z), Vector3(1.2, 1.2, 3.2), metal_mat)
		_neon(Vector3(-38.0, 1.22, z), Vector3(1.22, 0.04, 3.2), cyan)
	_light(Vector3(-42.0, 6.0, 0), Color(0.6, 0.85, 1.0), 2.5, 20.0, true)
	_light(Vector3(-40.0, 6.0, -24.0), Color(0.6, 0.85, 1.0), 1.6, 14.0)
	_light(Vector3(-40.0, 6.0, 24.0), Color(0.6, 0.85, 1.0), 1.6, 14.0)


func _reactor_deck() -> void:
	# East: the reactor. A glowing core you can fight round.
	var c := Vector3(42.0, 0, 0)
	Props.cylinder(root, c + Vector3(0, H * 0.5, 0), 2.4, H, metal_mat)
	for i in 5:
		Props.cylinder(root, c + Vector3(0, 1.0 + i * 1.7, 0), 2.5, 0.25, magenta)
	Props.cylinder(root, c + Vector3(0, 0.4, 0), 3.4, 0.8, panel_mat)
	_light(c + Vector3(-3.5, 3.0, 0), Color(1.0, 0.35, 0.75), 3.0, 18.0, true)
	# Coolant tanks and pipes.
	for z in [-9.0, 9.0]:
		Props.cylinder(root, Vector3(45.0, 1.5, z), 1.1, 3.0, hull_mat)
		_neon(Vector3(45.0, 3.02, z), Vector3(1.2, 0.04, 1.2), magenta)
	for z in [-24.0, -14.0, 14.0, 24.0]:
		_box(Vector3(38.0, 0.6, z), Vector3(1.2, 1.2, 3.2), metal_mat)
		_neon(Vector3(38.0, 1.22, z), Vector3(1.22, 0.04, 3.2), magenta)
	_light(Vector3(40.0, 6.0, -24.0), Color(1.0, 0.6, 0.85), 1.6, 14.0)
	_light(Vector3(40.0, 6.0, 24.0), Color(1.0, 0.6, 0.85), 1.6, 14.0)


func _ship_spawns() -> void:
	var pts := [Vector3(-44, 0.1, -26), Vector3(-36, 0.1, -10), Vector3(-36, 0.1, 10), Vector3(-44, 0.1, 26),
		Vector3(44, 0.1, 26), Vector3(36, 0.1, 10), Vector3(36, 0.1, -10), Vector3(44, 0.1, -26),
		Vector3(0, 0.1, 30), Vector3(4, 0.1, -29), Vector3(-25, 0.1, 9), Vector3(26, 0.1, -9)]
	for p in pts:
		info["pvp_spawns"].append([p, atan2(p.x, p.z)])
	for s in info["pvp_spawns"]:
		info["spawn_points"].append(s[0])
