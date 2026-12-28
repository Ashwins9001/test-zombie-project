extends RefCounted
## Builds a chapter's map from its settings in data/campaign.gd.
##
## The map is a ROUTE of street segments. Each segment is built in its own
## local frame (a Node3D) where the street runs from z = 0 toward z = -len,
## the road is x in [-6, 6], sidewalks out to |x| = 9 and buildings beyond.
## Between segments is a square intersection where the route turns left or
## right. The side you don't take is either walled off or a short dead-end
## street holding loot (and usually something waiting in the dark).
##
## Everything is placed with a seeded random number generator, so the same
## chapter always produces the same map on every player's machine. That is
## how multiplayer peers agree on the map without sending it over the network.

const Mat = preload("res://scripts/fx/materials.gd")
const Props = preload("res://scripts/level/props.gd")
const Interactable = preload("res://scripts/level/interactable.gd")
const Catalog = preload("res://data/catalog.gd")
const ViewModel = preload("res://scripts/weapons/view_model.gd")

const ROAD_HALF := 6.0
const KERB := 9.0 # distance from the centre line to the building fronts
const ROOM_HALF := 4.0
const ROOM_DEPTH := 8.0
const WALL := 0.3
const STUB_LEN := 24.0
const CORNER := 14.0

var rng := RandomNumberGenerator.new()
var base: Node3D # the navigation region everything is built under
var root: Node3D # the frame currently being built in
var chapter: Dictionary
var style := "residential"
var finale := false
var half_width := KERB
var width := KERB * 2.0
var info := {}
var segs: Array = []
var inters: Array = []
var _seg: Dictionary # bookkeeping for the frame being built: blocked ranges, occupied spots
var _win_dark: Array = []
var _win_lit: Array = []
var _win_board: Array = []
var _dashes: Array = []
var _pickup_count := 0


func build(parent: Node3D, ch: Dictionary) -> Dictionary:
	base = parent
	chapter = ch
	rng.seed = int(ch["seed"])
	style = ch["style"]
	half_width = 11.0 if style == "highway" else KERB
	width = half_width * 2.0
	for e in ch["events"]:
		if e["type"] == "finale":
			finale = true
	info = {"spawn_points": [], "player_spawns": [], "end_zone": AABB(), "start_zone": AABB(),
		"path": [], "length": 0.0, "interactables": {}, "start_door": null, "scare_points": [],
		"blockades": [], "finale": {}, "bounds": AABB(), "beacon": {}, "wrecks": []}
	_layout()
	_ground()
	_place_blockades()
	_place_wrecks()
	for s in segs:
		_begin(s)
		_street(s)
	for x in inters:
		_intersection(x)
	_begin(segs[0])
	_start_room()
	_begin(segs[segs.size() - 1])
	if finale:
		_pier()
	else:
		_end_room()
	_flush_multimeshes()
	return info


# ---------------------------------------------------------------- layout

func _layout() -> void:
	var route: Array = chapter["route"]
	var pos := Vector3.ZERO
	var yaw := 0.0
	var dist := 0.0
	var path: Array = [pos]
	for i in route.size():
		var r: Dictionary = route[i]
		var length: float = r["len"]
		var node := Node3D.new()
		node.name = "Seg%d" % i
		node.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
		base.add_child(node)
		segs.append({"node": node, "len": length, "start": dist, "blocked": [], "occupied": [],
			"first": i == 0, "last": i == route.size() - 1})
		var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
		if i < route.size() - 1:
			var center := pos + fwd * (length + width * 0.5)
			path.append(center)
			var turn: String = r.get("turn", "left")
			inters.append({"center": center, "yaw": yaw, "turn": turn, "side": r.get("side", ""),
				"special": r.get("special", ""), "index": i})
			yaw += PI / 2.0 if turn == "left" else -PI / 2.0
			pos = center + Vector3(-sin(yaw), 0, -cos(yaw)) * (width * 0.5)
			dist += length + width
		else:
			path.append(pos + fwd * length)
			dist += length
	info["path"] = path
	info["length"] = dist
	var bounds := AABB(path[0], Vector3.ZERO)
	for p in path:
		bounds = bounds.expand(p)
	bounds = bounds.grow(50.0)
	bounds.position.y = -2.0
	bounds.size.y = 14.0
	info["bounds"] = bounds


## Distance along the route -> [segment, local z], or [] if it falls in an intersection.
func _seg_at(d: float) -> Array:
	for s in segs:
		if d >= s["start"] and d <= s["start"] + s["len"]:
			return [s, -(d - s["start"])]
	return []


func _begin(s: Dictionary) -> void:
	_seg = s
	root = s["node"]


func _g(local: Vector3) -> Vector3:
	return root.transform * local


## Distance along a polyline path to the point closest to pos (used for
## "how far has the team got" checks). Static so level.gd can use it too.
static func progress_of(path: Array, pos: Vector3) -> float:
	var best_d := INF
	var best := 0.0
	var acc := 0.0
	var flat := Vector3(pos.x, 0, pos.z)
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		var ab := b - a
		var t := clampf((flat - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var p := a + ab * t
		var d := flat.distance_squared_to(p)
		if d < best_d - 0.01:
			best_d = d
			best = acc + ab.length() * t
		acc += ab.length()
	return best


## The point on the route's centre line at distance d.
static func point_at(path: Array, d: float) -> Vector3:
	var acc := 0.0
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		var l := a.distance_to(b)
		if d <= acc + l:
			return a.lerp(b, clampf((d - acc) / maxf(l, 0.001), 0.0, 1.0))
		acc += l
	return path[path.size() - 1]


## Direction of travel at distance d.
static func dir_at(path: Array, d: float) -> Vector3:
	var acc := 0.0
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		var l := a.distance_to(b)
		if d <= acc + l or i == path.size() - 2:
			return (b - a).normalized()
		acc += l
	return Vector3.FORWARD


# ---------------------------------------------------------------- ground

func _ground() -> void:
	var b: AABB = info["bounds"]
	if finale:
		# Cut the ground off where the pier starts: past that is open water.
		var last: Dictionary = segs[segs.size() - 1]
		var t: Transform3D = last["node"].transform
		var e: Vector3 = t * Vector3(0, 0, -float(last["len"]))
		var fwd := -t.basis.z
		if fwd.z < -0.5:
			b = AABB(Vector3(b.position.x, b.position.y, e.z), Vector3(b.size.x, b.size.y, b.end.z - e.z))
		elif fwd.z > 0.5:
			b.size.z = e.z - b.position.z
		elif fwd.x < -0.5:
			b = AABB(Vector3(e.x, b.position.y, b.position.z), Vector3(b.end.x - e.x, b.size.y, b.size.z))
		else:
			b.size.x = e.x - b.position.x
	var c := b.get_center()
	var wet: bool = chapter["rain"]
	Props.blocker(base, Vector3(c.x, -0.5, c.z), Vector3(b.size.x, 1.0, b.size.z))
	Props.box(base, Vector3(c.x, -0.04, c.z), Vector3(b.size.x, 0.1, b.size.z), Mat.surface("asphalt_02", 4.0, Color(0.7, 0.7, 0.7), 0.45 if wet else 1.0), false)


func _sidewalks(length: float, z0: float) -> void:
	if style == "highway":
		return
	var wet: bool = chapter["rain"]
	var pave := Mat.surface("concrete_pavement", 2.5, Color(0.75, 0.75, 0.75), 0.6 if wet else 1.0)
	var kerb := Mat.surface("concrete_wall_008", 1.0, Color(0.7, 0.7, 0.7))
	var cz := z0 - length * 0.5
	for side in [-1.0, 1.0]:
		Props.box(root, Vector3(side * (ROAD_HALF + 1.5), 0.02, cz), Vector3(3.0, 0.08, length), pave, false)
		Props.box(root, Vector3(side * ROAD_HALF, 0.05, cz), Vector3(0.22, 0.14, length), kerb, false)
	var z := z0 - 3.0
	while z > z0 - length + 1.0:
		_dashes.append(root.transform * Transform3D(Basis(), Vector3(0, 0.012, z)))
		z -= 6.0


# ---------------------------------------------------------------- a street segment

func _street(s: Dictionary) -> void:
	var length: float = s["len"]
	var z_start := 16.0 if s["first"] else -1.0
	var z_end := -length + 1.0
	if s["last"]:
		z_end = -length if finale else -length - 16.0
	_sidewalks(length + (17.0 if s["first"] else 0.0), 17.0 if s["first"] else 0.0)
	if style == "highway":
		_highway(length, s["first"], s["last"])
	else:
		_buildings(-1.0, z_start, z_end)
		_buildings(1.0, z_start, z_end)
	_street_props(length)
	_lamps(length)
	_pickups(length)
	_spawn_points(length)


func _buildings(side: float, z_from: float, z_to: float) -> void:
	var z := z_from
	while z > z_to + 1.0:
		var w := rng.randf_range(8.0, 16.0)
		if style == "downtown":
			w = rng.randf_range(10.0, 20.0)
		elif style == "harbor":
			w = rng.randf_range(14.0, 26.0)
		w = minf(w, z - z_to)
		if z < -12.0 and z - w > z_to + 14.0 and rng.randf() < 0.18:
			_alley(side, z, 3.6)
			z -= 3.6
			continue
		_building(side, z, w)
		z -= w


func _window(list: Array, local: Vector3, yaw: float = 0.0) -> void:
	list.append(root.transform * Transform3D(Basis(Vector3.UP, yaw), local))


func _facade_mat() -> Material:
	match style:
		"downtown":
			return Mat.surface("concrete_wall_008", 4.0, Color(0.55, 0.54, 0.52)) if rng.randf() < 0.5 else Mat.surface("red_brick_03", 3.0, Color(0.55, 0.5, 0.48))
		"harbor":
			var tints := [Color(0.7, 0.45, 0.35), Color(0.4, 0.5, 0.6), Color(0.6, 0.6, 0.6), Color(0.45, 0.55, 0.45)]
			return Mat.surface("corrugated_iron_02", 3.0, tints[rng.randi() % tints.size()], 0.9, 0.4)
		"highway":
			return Mat.surface("concrete_wall_008", 3.0, Color(0.6, 0.6, 0.58))
	if rng.randf() < 0.6:
		return Mat.surface("red_brick_03", 3.0, Color(0.75, 0.68, 0.62).darkened(rng.randf() * 0.3))
	var plaster_tints := [Color(0.75, 0.7, 0.6), Color(0.6, 0.62, 0.6), Color(0.7, 0.6, 0.55)]
	return Mat.surface("plastered_wall_04", 4.0, plaster_tints[rng.randi() % plaster_tints.size()])


func _building_height() -> float:
	match style:
		"downtown":
			return rng.randf_range(12.0, 32.0)
		"harbor":
			return rng.randf_range(7.0, 11.0)
		"highway":
			return 4.5
	return rng.randf_range(7.0, 14.0)


func _building(side: float, z_start: float, w: float) -> void:
	var depth := rng.randf_range(12.0, 18.0)
	var h := _building_height()
	var mat := _facade_mat()
	var trim := Mat.surface("concrete_wall_008", 2.0, Color(0.6, 0.6, 0.58))
	var cz := z_start - w * 0.5
	Props.box(root, Vector3(side * (KERB + depth * 0.5), h * 0.5, cz), Vector3(depth, h, w), mat, true)
	Props.box(root, Vector3(side * (KERB - 0.15), h - 0.25, cz), Vector3(0.4, 0.5, w), trim, false)
	if h > 8.0:
		Props.box(root, Vector3(side * (KERB - 0.06), 3.6, cz), Vector3(0.15, 0.25, w), trim, false)

	var face := side * (KERB - 0.04)
	var cols := maxi(1, int((w - 2.0) / 2.8))
	var spacing := (w - 2.0) / cols
	var y := 4.6
	if style != "harbor":
		while y < h - 1.5:
			for c in cols:
				var wz := z_start - 1.0 - spacing * (c + 0.5)
				var r := rng.randf()
				if r < 0.1:
					_window(_win_lit, Vector3(face, y + 0.75, wz))
				elif r < 0.25:
					_window(_win_board, Vector3(face, y + 0.75, wz))
				else:
					_window(_win_dark, Vector3(face, y + 0.75, wz))
			y += 3.3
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
		if style == "residential" and h > 9.0 and rng.randf() < 0.4:
			_fire_escape(side, cz + rng.randf_range(-w * 0.2, w * 0.2), h)
		# Bloom growth creeping up some walls (glowing fungus).
		if rng.randf() < 0.3:
			_bloom_patch(Vector3(side * (KERB - 0.03), rng.randf_range(0.8, 3.0), cz + rng.randf_range(-w * 0.3, w * 0.3)), side)
	else:
		Props.box(root, Vector3(side * (KERB - 0.05), 2.2, cz), Vector3(0.1, 4.4, minf(5.0, w * 0.5)), Mat.surface("corrugated_iron_02", 1.5, Color(0.35, 0.35, 0.33), 0.9, 0.5), false)
		for c in cols:
			_window(_win_dark, Vector3(face, h - 2.0, z_start - 1.0 - spacing * (c + 0.5)))


## Glowing fungal growth on a wall: the visual signature of the Bloom.
func _bloom_patch(pos: Vector3, side: float) -> void:
	var glow := Mat.emissive(Color(0.25, 0.95, 0.75), 1.6)
	var flesh := Mat.organic(Color(0.25, 0.3, 0.26), 0.5, 0.2, 0.5, 0.3, 77)
	for i in rng.randi_range(4, 9):
		var mi := MeshInstance3D.new()
		var sph := SphereMesh.new()
		var r := rng.randf_range(0.08, 0.35)
		sph.radius = r
		sph.height = r * 2.0
		sph.radial_segments = 10
		sph.rings = 6
		mi.mesh = sph
		mi.material_override = glow if rng.randf() < 0.45 else flesh
		mi.position = pos + Vector3(-side * r * 0.4, rng.randf_range(-1.0, 1.2), rng.randf_range(-1.2, 1.2))
		mi.scale = Vector3(0.5, 1.0, 1.0)
		root.add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = Color(0.3, 1.0, 0.8)
	light.light_energy = 0.8
	light.omni_range = 3.5
	light.position = pos + Vector3(-side * 0.4, 0, 0)
	root.add_child(light)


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
	info["spawn_points"].append(_g(Vector3(side * (KERB + 5.5), 0.0, cz)))
	if rng.randf() < 0.6:
		Props.dumpster(root, Vector3(side * (KERB + 3.0), 0.0, cz), PI / 2.0)
		info["scare_points"].append(_g(Vector3(side * (KERB + 1.8), 0.0, cz)))


func _highway(length: float, first: bool, last: bool) -> void:
	var concrete := Mat.surface("concrete_wall_008", 3.0, Color(0.6, 0.6, 0.58))
	var z0 := 16.0 if first else -0.5
	var z1 := -length - 16.0 if last else -length + 0.5
	var total := z0 - z1
	var cz := (z0 + z1) * 0.5
	for side in [-1.0, 1.0]:
		Props.box(root, Vector3(side * (half_width + 0.3), 2.25, cz), Vector3(0.6, 4.5, total), concrete, true)
		Props.box(root, Vector3(side * (half_width + 0.3), 5.2, cz), Vector3(0.05, 1.4, total), Mat.surface("corrugated_iron_02", 2.0, Color(0.4, 0.38, 0.35), 0.9, 0.6), false)
	var metal := Mat.surface("rusty_metal_02", 1.0, Color(0.45, 0.45, 0.45), 0.8, 0.7)
	var z := -rng.randf_range(20.0, 40.0)
	while z > -length + 15.0:
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * (half_width - 0.6), 3.5, z), Vector3(0.35, 7.0, 0.35), metal, true)
		Props.box(root, Vector3(0, 6.8, z), Vector3(half_width * 2.0, 0.4, 0.4), metal, false)
		Props.box(root, Vector3(-3.0, 6.0, z + 0.1), Vector3(5.0, 1.6, 0.08), Mat.emissive(Color(0.05, 0.25, 0.12), 0.25), false)
		_seg["occupied"].append([-(half_width - 0.6), z, 0.6])
		_seg["occupied"].append([half_width - 0.6, z, 0.6])
		z -= rng.randf_range(50.0, 80.0)
	z = -12.0
	while z > -length + 10.0:
		if rng.randf() < 0.65 and _is_free(0.0, z, 1.8):
			Props.jersey_barrier(root, Vector3(0, 0, z), 0.0)
			_seg["occupied"].append([0.0, z, 1.8])
		z -= 3.2


# ---------------------------------------------------------------- intersections

func _intersection(x: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "X%d" % int(x["index"])
	node.transform = Transform3D(Basis(Vector3.UP, x["yaw"]), x["center"])
	base.add_child(node)
	root = node
	_seg = {"blocked": [], "occupied": [], "len": width}
	var hw := width * 0.5
	var turn: String = x["turn"]
	var exit_dir := Vector3.LEFT if turn == "left" else Vector3.RIGHT
	var closed: Array = [Vector3.FORWARD, Vector3.RIGHT if turn == "left" else Vector3.LEFT]

	# Corner blocks fill the four corners (set a little behind the street facades).
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var h := _building_height()
			var c := Vector3(sx * (hw + 0.3 + CORNER * 0.5), h * 0.5, sz * (hw + 0.3 + CORNER * 0.5))
			Props.box(root, c, Vector3(CORNER, h, CORNER), _facade_mat(), true)

	# The two sides you don't take: maybe a dead-end street with loot, otherwise walled off.
	var side_kind: String = x["side"]
	for i in closed.size():
		var d: Vector3 = closed[i]
		if i == 0 and side_kind != "":
			_stub(node, d, side_kind, String(x["special"]))
		else:
			_closed_side(d)

	if style != "highway":
		# Zebra crossing, a traffic light that still cycles a single colour.
		var white := Mat.flat(Color(0.7, 0.7, 0.65), 0.8)
		for k in 6:
			Props.box(root, Vector3(-4.5 + k * 1.8, 0.012, hw - 1.5), Vector3(0.8, 0.005, 2.4), white, false)
		var pole_mat := Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.3, 0.32), 0.8, 0.7)
		var corner := Vector3(-exit_dir.x * (hw - 1.0), 0, hw - 1.0)
		Props.cylinder(root, corner + Vector3(0, 2.2, 0), 0.08, 4.4, pole_mat)
		var lamp := Props.box(root, corner + Vector3(0, 4.0, -0.3), Vector3(0.3, 0.9, 0.3), pole_mat, false)
		var colors := [Color(1, 0.1, 0.05), Color(1, 0.7, 0.1), Color(0.1, 1, 0.3)]
		var on := rng.randi() % 3
		for k in 3:
			Props.box(lamp, Vector3(0, 0.28 - k * 0.28, -0.16), Vector3(0.16, 0.16, 0.02), Mat.emissive(colors[k], 3.0) if k == on else Mat.flat(Color(0.08, 0.08, 0.08)), false)
	Props.street_lamp(root, Vector3(-exit_dir.x * (hw - 0.8), 0, -(hw - 0.8)), -exit_dir.x, "on")
	Props.street_lamp(root, Vector3(exit_dir.x * (hw - 0.8), 0, hw - 0.8), exit_dir.x, "faulty")
	# A wreck on the far side of the junction, where it doesn't block the turn.
	if rng.randf() < 0.8:
		Props.car(root, -exit_dir * 3.5 + Vector3(0, 0, -3.5), rng.randf() * TAU, Color(0.3, 0.3, 0.32), rng.randf() < 0.5)
	info["spawn_points"].append(_g(-exit_dir * 5.0 + Vector3(0, 0, -6.5)))


## A building closing off one side of an intersection.
func _closed_side(d: Vector3) -> void:
	var hw := width * 0.5
	var h := _building_height()
	var depth := 12.0
	var along := Vector3(absf(d.z), 0, absf(d.x)) # the axis the wall runs along
	var c := d * (hw + 0.3 + depth * 0.5) + Vector3.UP * h * 0.5
	var size := along * (width + 0.6) + Vector3(absf(d.x), 0, absf(d.z)) * depth + Vector3.UP * h
	Props.box(root, c, size, _facade_mat(), true)
	var across := PI / 2.0 if absf(d.z) > 0.5 else 0.0
	if style == "highway":
		for k in 4:
			Props.jersey_barrier(root, d * (hw - 1.0) + along * (-6.0 + k * 4.0), across)
		return
	var yaw := 0.0 if absf(d.x) > 0.5 else PI / 2.0
	var face := d * (hw + 0.26)
	var y := 4.6
	while y < h - 1.5:
		for k in 5:
			var off := along * (-6.0 + k * 3.0)
			var r := rng.randf()
			var list := _win_lit if r < 0.12 else (_win_board if r < 0.3 else _win_dark)
			_window(list, face + off + Vector3.UP * (y + 0.75), yaw)
		y += 3.3
	if rng.randf() < 0.5:
		_bloom_patch(face - d * 0.02 + along * rng.randf_range(-5.0, 5.0) + Vector3.UP * 1.5, 1.0)
	Props.wood_barricade(root, d * (hw - 1.2), width - 4.0, 0.0 if absf(d.z) > 0.5 else PI / 2.0, rng)


## A short dead-end side street with something worth the detour at the end.
func _stub(inter_node: Node3D, d: Vector3, kind: String, special: String) -> void:
	var hw := width * 0.5
	var yaw := atan2(-d.x, -d.z) # so the stub's local -z points along d
	var node := Node3D.new()
	node.name = inter_node.name + "Stub"
	node.transform = inter_node.transform * Transform3D(Basis(Vector3.UP, yaw), d * hw)
	base.add_child(node)
	var prev_root := root
	var prev_seg := _seg
	root = node
	_seg = {"blocked": [], "occupied": [], "len": STUB_LEN}
	_sidewalks(STUB_LEN, 0.0)
	if style == "highway":
		var concrete := Mat.surface("concrete_wall_008", 3.0, Color(0.6, 0.6, 0.58))
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * (half_width + 0.3), 2.25, -STUB_LEN * 0.5), Vector3(0.6, 4.5, STUB_LEN), concrete, true)
	else:
		_building(-1.0, -0.5, STUB_LEN + 0.5)
		_building(1.0, -0.5, STUB_LEN + 0.5)
	# Dead end: a building across the far end plus a heap of wrecks.
	var h := _building_height()
	Props.box(root, Vector3(0, h * 0.5, -STUB_LEN - 6.0), Vector3(width + 8.0, h, 12.0), _facade_mat(), true)
	Props.car(root, Vector3(-3.5, 0, -STUB_LEN + 3.0), 0.4, Color(0.25, 0.2, 0.18), true)
	Props.trash_pile(root, Vector3(-6.5, 0, -10.0), rng)
	Props.trash_pile(root, Vector3(6.5, 0, -16.0), rng)
	if style != "highway":
		Props.dumpster(root, Vector3(KERB - 1.1, 0, -STUB_LEN + 2.0), PI / 2.0)
		_bloom_patch(Vector3(-(KERB - 0.03), 1.5, -12.0), -1.0)
	Props.street_lamp(root, Vector3(half_width - 1.0, 0, -8.0), 1.0, "faulty")
	var loot_pos := Vector3(1.0, 0.0, -STUB_LEN + 4.0)
	match kind:
		"special":
			var id := special if special != "" else String(Catalog.SPECIAL_WEAPONS[rng.randi() % Catalog.SPECIAL_WEAPONS.size()])
			special_pickup(root, "Special%d" % _pickup_count, loot_pos, id)
			_pickup_count += 1
		_:
			for k in ["medkit", "grenade", "pills"]:
				var it := _interactable("Pickup%d" % _pickup_count, loot_pos + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-1, 1)), "pickup", "Pick up " + Catalog.item_name(k), 0.0, false, {"item": k})
				Props.item_visual(it, k)
				_pickup_count += 1
			var ammo := _interactable("AmmoStub%d" % _pickup_count, loot_pos + Vector3(-3.5, 0, 0), "ammo", "Refill ammo", 0.0, true)
			Props.item_visual(ammo, "ammo")
			_pickup_count += 1
	# Something is usually hiding back here.
	info["scare_points"].append(_g(Vector3(-4.0, 0, -STUB_LEN + 7.0)))
	info["spawn_points"].append(_g(Vector3(0, 0, -STUB_LEN + 1.5)))
	root = prev_root
	_seg = prev_seg


## A weapons case with a special weapon on it. Also used by level.gd when a boss drops one.
func special_pickup(parent: Node3D, node_name: String, pos: Vector3, id: String) -> Node3D:
	var it := Interactable.new()
	it.name = node_name
	it.configure("special", "Take the " + Catalog.item_name(id), 0.0, false, {"weapon": id})
	parent.add_child(it)
	it.position = pos
	info["interactables"][node_name] = it
	Props.box(it, Vector3(0, 0.25, 0), Vector3(1.2, 0.5, 0.6), Mat.surface("rusty_metal_02", 1.0, Color(0.25, 0.28, 0.25), 0.7, 0.6), false)
	Props.box(it, Vector3(0, 0.505, 0), Vector3(1.0, 0.01, 0.45), Mat.emissive(Color(0.2, 0.9, 0.8), 0.8), false)
	var gun := ViewModel.new()
	gun.display = true
	gun.set_weapon(id)
	gun.position = Vector3(0, 0.62, 0)
	gun.rotation = Vector3(0, PI / 2.0, 0)
	it.add_child(gun)
	var light := OmniLight3D.new()
	light.light_color = Color(0.3, 1.0, 0.85)
	light.light_energy = 2.0
	light.omni_range = 4.0
	light.position.y = 1.2
	it.add_child(light)
	return it


# ---------------------------------------------------------------- shelters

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
	var frame := Mat.surface("rusty_metal_02", 1.0, Color(0.4, 0.38, 0.36), 0.8, 0.6)
	for x in [-1.05, 1.05]:
		Props.box(root, Vector3(x, 1.25, front_z - dir * 0.03), Vector3(0.12, 2.5, 0.12), frame, false)
	Props.box(root, Vector3(0, 2.52, front_z - dir * 0.03), Vector3(2.2, 0.12, 0.12), frame, false)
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
	Props.box(root, Vector3(0, 3.1, room_c), Vector3(0.15, 0.15, 0.15), Mat.emissive(Color(1.0, 0.85, 0.6), 6.0), false)
	return Vector3(0, 0, room_c)


func _start_room() -> void:
	var front := 0.5
	var c := _room_shell(front, 1.0, _facade_mat())
	var door_mat := Mat.surface("rusty_metal_02", 1.5, Color(0.9, 0.35, 0.28), 0.8, 0.6)
	var door := Props.box(root, Vector3(0, 1.25, front + WALL * 0.5), Vector3(2.0, 2.5, 0.12), door_mat, true)
	door.name = "StartDoor"
	info["start_door"] = door
	_interactable("Door", Vector3(0, 1.2, front + WALL + 0.7), "door", "Open the shelter door")
	for p in [Vector3(-0.8, 0.1, c.z - 1.0), Vector3(0.8, 0.1, c.z - 1.0), Vector3(-0.8, 0.1, c.z + 1.5), Vector3(0.8, 0.1, c.z + 1.5)]:
		info["player_spawns"].append(_g(p))
	info["start_zone"] = root.transform * AABB(Vector3(-ROOM_HALF, -1.0, front), Vector3(ROOM_HALF * 2.0, 4.0, ROOM_DEPTH + 0.6))
	# Gun rack on the back wall: take any of these, swap whenever you like.
	var rack: Array = chapter.get("rack", [])
	var back := front + WALL + ROOM_DEPTH - 0.1
	if not rack.is_empty():
		Props.box(root, Vector3(0, 1.3, back), Vector3(ROOM_HALF * 1.8, 1.5, 0.06), Mat.surface("weathered_planks", 1.0, Color(0.45, 0.35, 0.25)), false)
	for i in rack.size():
		var x := 0.0
		if rack.size() > 1:
			x = -2.6 + 5.2 * float(i) / float(rack.size() - 1)
		var id: String = rack[i]
		var it := _interactable("Rack%d" % i, Vector3(x, 1.2, back - 0.2), "weapon", "Take the " + Catalog.item_name(id), 0.0, true, {"weapon": id})
		it.radius = 2.0
		var gun := ViewModel.new()
		gun.display = true
		gun.set_weapon(id)
		# Hung muzzle-up with its side facing into the room.
		gun.basis = Basis(Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)).scaled(Vector3.ONE * 1.4)
		gun.position = Vector3(0, -0.1, 0.1)
		it.add_child(gun)
	if not rack.is_empty():
		var rack_light := SpotLight3D.new()
		rack_light.light_color = Color(1.0, 0.9, 0.7)
		rack_light.light_energy = 3.0
		rack_light.spot_range = 5.0
		rack_light.spot_angle = 45.0
		rack_light.position = Vector3(0, 2.9, back - 1.6)
		rack_light.rotation = Vector3(-1.2, PI, 0)
		root.add_child(rack_light)


func _end_room() -> void:
	var front: float = -float(_seg["len"]) - 0.5
	var c := _room_shell(front, -1.0, _facade_mat())
	info["end_zone"] = root.transform * AABB(Vector3(-ROOM_HALF + 0.3, -1.0, c.z - ROOM_DEPTH * 0.5 + 0.3), Vector3(ROOM_HALF * 2.0 - 0.6, 4.0, ROOM_DEPTH - 0.9))
	Props.box(root, Vector3(0, 2.9, front + 0.1), Vector3(0.5, 0.2, 0.2), Mat.emissive(Color(1.0, 0.12, 0.08), 5.0), false)
	var red := OmniLight3D.new()
	red.light_color = Color(1.0, 0.15, 0.1)
	red.light_energy = 3.0
	red.omni_range = 10.0
	red.position = Vector3(0, 2.8, front + 0.6)
	root.add_child(red)
	# The beacon: light it once everyone is inside to end the chapter.
	var beacon_pos := Vector3(0, 0, c.z - ROOM_DEPTH * 0.5 + 1.2)
	var metal := Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.3, 0.3), 0.8, 0.7)
	Props.cylinder(root, beacon_pos + Vector3(0, 0.6, 0), 0.08, 1.2, metal)
	var head_mat := Mat.emissive(Color(1.0, 0.15, 0.08), 0.2).duplicate() as StandardMaterial3D
	var head := Props.box(root, beacon_pos + Vector3(0, 1.3, 0), Vector3(0.35, 0.3, 0.35), head_mat, false)
	var it := _interactable("Beacon", beacon_pos + Vector3(0, 1.0, 0), "beacon", "Light the beacon (everyone must be inside)", 1.5)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.2, 0.1)
	light.light_energy = 0.0
	light.omni_range = 14.0
	light.position = beacon_pos + Vector3(0, 1.6, 0)
	root.add_child(light)
	info["beacon"] = {"node": it, "head": head, "mat": head_mat, "light": light}


func _pier() -> void:
	var pz: float = -float(_seg["len"])
	var deck := Mat.surface("weathered_planks", 2.5, Color(0.55, 0.5, 0.45), 0.8)
	Props.box(root, Vector3(0, 0.03, pz - 16.0), Vector3(30.0, 0.06, 32.0), deck, false)
	Props.blocker(root, Vector3(0, -0.5, pz - 16.0), Vector3(30.0, 1.0, 32.0))
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(600, 600)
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
	# Railings: invisible walls keep everyone on the pier.
	Props.blocker(root, Vector3(-15.5, 2.0, pz - 16.0), Vector3(1.0, 4.0, 32.0))
	Props.blocker(root, Vector3(15.5, 2.0, pz - 16.0), Vector3(1.0, 4.0, 32.0))
	Props.blocker(root, Vector3(0, 2.0, pz - 32.5), Vector3(32.0, 4.0, 1.0))
	# The quay edge either side of the pier.
	Props.blocker(root, Vector3(-40.0, 2.0, pz - 0.5), Vector3(50.0, 4.0, 1.0))
	Props.blocker(root, Vector3(40.0, 2.0, pz - 0.5), Vector3(50.0, 4.0, 1.0))
	var iron := Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.28, 0.26), 0.8, 0.7)
	var z := pz - 2.0
	while z > pz - 32.0:
		for x in [-14.8, 14.8]:
			Props.cylinder(root, Vector3(x, 0.4, z), 0.18, 0.8, iron)
		z -= 4.0
	var colors := [Color(0.6, 0.2, 0.15), Color(0.15, 0.3, 0.5), Color(0.25, 0.45, 0.3), Color(0.6, 0.5, 0.2)]
	for i in 5:
		var side := -1.0 if i % 2 == 0 else 1.0
		var cz := pz - 5.0 - i * 5.0
		Props.container(root, Vector3(side * rng.randf_range(8.5, 11.5), 0, cz), rng.randf_range(-0.3, 0.3), colors[i % colors.size()], rng.randf() < 0.5)
	# Three pump switches spread across the pier.
	var pumps: Array = []
	var pump_spots := [Vector3(-4.5, 0, pz - 8.0), Vector3(5.0, 0, pz - 17.0), Vector3(-3.5, 0, pz - 25.0)]
	for i in 3:
		var p: Vector3 = pump_spots[i]
		Props.box(root, p + Vector3(0, 0.6, 0), Vector3(1.0, 1.2, 0.8), Mat.surface("rusty_metal_02", 1.0, Color(0.55, 0.45, 0.15), 0.7, 0.6), true)
		var lamp_mat := Mat.emissive(Color(1.0, 0.15, 0.1), 3.0).duplicate() as StandardMaterial3D
		Props.box(root, p + Vector3(0, 1.3, 0), Vector3(0.2, 0.2, 0.2), lamp_mat, false)
		var it := _interactable("Pump%d" % i, p + Vector3(0, 1.0, 0.6), "pump", "Restart pump %d" % (i + 1), 3.0)
		it.radius = 2.5
		pumps.append({"node": it, "lamp": lamp_mat})
	var boat := Props.boat(root)
	boat.position = Vector3(0, -1.0, pz - 40.0)
	info["end_zone"] = root.transform * AABB(Vector3(-6.0, -1.0, pz - 32.0), Vector3(12.0, 4.0, 6.0))
	info["finale"] = {"pumps": pumps, "boat": boat, "boat_away": Vector3(0, -1.0, pz - 220.0),
		"pier_center": _g(Vector3(0, 0, pz - 16.0)), "boat_pos": _g(Vector3(0, 2.0, pz - 40.0)),
		"pier_end": _g(Vector3(0, 0, pz - 30.0))}
	for x in [-13.0, 13.0]:
		Props.street_lamp(root, Vector3(x, 0, pz - 14.0), signf(x), "on")
	for p in [Vector3(-12, 0, pz - 8), Vector3(12, 0, pz - 12), Vector3(-12, 0, pz - 26), Vector3(12, 0, pz - 28), Vector3(0, 0, pz + 6)]:
		info["spawn_points"].append(_g(p))


# ---------------------------------------------------------------- boss blockades

func _place_blockades() -> void:
	for e in chapter["events"]:
		if e["type"] != "boss":
			continue
		# Keep the boss arena clear of cars.
		var ra := _seg_at(float(e["at"]) + 22.0)
		if not ra.is_empty():
			ra[0]["blocked"].append([float(ra[1]) - 16.0, float(ra[1]) + 16.0])
		if e.has("blockade"):
			var r := _seg_at(float(e["blockade"]))
			if r.is_empty():
				push_warning("blockade at %s falls in an intersection" % e["blockade"])
				continue
			_begin(r[0])
			var z: float = r[1]
			_seg["blocked"].append([z - 6.0, z + 6.0])
			info["blockades"].append({"node": _blockade(z), "at": float(e["blockade"])})


## Escort chapter: piles of wrecked cars across the road that stop the truck
## until someone plants a breaching charge on them.
func _place_wrecks() -> void:
	var truck: Dictionary = chapter.get("truck", {})
	var stops: Array = truck.get("stops", [])
	for i in stops.size():
		var at := float(stops[i])
		var r := _seg_at(at)
		if r.is_empty():
			push_warning("truck stop at %s falls in an intersection" % at)
			continue
		_begin(r[0])
		var z: float = r[1]
		_seg["blocked"].append([z - 8.0, z + 8.0])
		var node := Node3D.new()
		node.name = "Wreck%d" % i
		node.position = Vector3(0, 0, z)
		root.add_child(node)
		Props.car(node, Vector3(-2.6, 0, 0), PI / 2.0 + 0.15, Color(0.2, 0.2, 0.2), true)
		Props.car(node, Vector3(2.4, 0, -0.6), -PI / 2.0 + 0.3, Color(0.3, 0.1, 0.08), true)
		Props.jersey_barrier(node, Vector3(0.3, 0, 1.6), 0.2)
		Props.barrel(node, Vector3(-0.4, 0, -1.8), true)
		var it := _interactable("WreckCharge%d" % i, Vector3(0, 1.0, z + 2.6), "wreck", "Plant a breaching charge on the wreck", 1.5, false, {"at": at, "index": i})
		it.radius = 4.0
		# A blinking red marker so you can find it.
		var marker := OmniLight3D.new()
		marker.light_color = Color(1.0, 0.25, 0.15)
		marker.light_energy = 2.0
		marker.omni_range = 5.0
		marker.position = Vector3(0, 1.5, 0)
		marker.set_script(preload("res://scripts/fx/flicker.gd"))
		it.add_child(marker)
		info["wrecks"].append({"node": node, "at": at, "charge": it})


## A wall of Bloom growth across the street. It dissolves when the boss dies.
func _blockade(z: float) -> Node3D:
	var node := Props.box(root, Vector3(0, 3.0, z), Vector3(half_width * 2.0 + 0.4, 6.0, 1.6), Mat.organic(Color(0.22, 0.26, 0.22), 0.6, 0.3, 0.45, 0.4, 88), true)
	node.name = "Blockade"
	var glow := Mat.emissive(Color(0.25, 0.95, 0.75), 2.2)
	var flesh := Mat.organic(Color(0.3, 0.32, 0.28), 0.5, 0.35, 0.4, 0.4, 89)
	for i in 40:
		var mi := MeshInstance3D.new()
		var sph := SphereMesh.new()
		var r := rng.randf_range(0.3, 1.4)
		sph.radius = r
		sph.height = r * 2.0
		sph.radial_segments = 12
		sph.rings = 8
		mi.mesh = sph
		mi.material_override = glow if rng.randf() < 0.3 else flesh
		mi.position = Vector3(rng.randf_range(-half_width, half_width), rng.randf_range(-3.0, 3.5), rng.randf_range(-1.2, 1.2))
		node.add_child(mi)
	for k in 3:
		var light := OmniLight3D.new()
		light.light_color = Color(0.3, 1.0, 0.8)
		light.light_energy = 2.0
		light.omni_range = 9.0
		light.position = Vector3(-half_width * 0.6 + k * half_width * 0.6, 0.0, 1.5)
		node.add_child(light)
	return node


# ---------------------------------------------------------------- street dressing

func _is_free(x: float, z: float, r: float) -> bool:
	var length: float = _seg["len"]
	var first: bool = _seg.get("first", false)
	if (first and z > -6.0) or z > -2.0 or z < -length + 3.0:
		return false
	for b in _seg["blocked"]:
		if z > b[0] and z < b[1]:
			return false
	for o in _seg["occupied"]:
		if Vector2(x - o[0], z - o[1]).length() < r + float(o[2]):
			return false
	return true


func _street_props(length: float) -> void:
	var car_colors := [Color(0.5, 0.5, 0.52), Color(0.08, 0.08, 0.09), Color(0.35, 0.08, 0.07), Color(0.12, 0.18, 0.28), Color(0.6, 0.58, 0.55), Color(0.25, 0.28, 0.22), Color(0.45, 0.38, 0.25)]
	var total_len: float = info["length"]
	var share := length / maxf(total_len * 0.85, 1.0)
	var cars := int(round(float(chapter["cars"]) * share))
	var burning := int(round(float(chapter["burning"]) * share))
	var occ: Array = _seg["occupied"]
	for i in cars:
		for attempt in 30:
			var z := rng.randf_range(-length + 6.0, -6.0)
			var x := 0.0
			var yaw := 0.0
			if style == "highway":
				x = rng.randf_range(-half_width + 1.5, half_width - 1.5)
				yaw = rng.randf_range(-0.6, 0.6) + (PI if rng.randf() < 0.3 else 0.0)
			elif rng.randf() < 0.2 and not chapter.get("vehicle", false):
				x = rng.randf_range(-3.5, 3.5)
				yaw = rng.randf() * TAU
			else:
				var side := -1.0 if rng.randf() < 0.5 else 1.0
				x = side * (ROAD_HALF - 1.3) + rng.randf_range(-0.2, 0.2)
				yaw = (0.0 if side > 0.0 else PI) + rng.randf_range(-0.12, 0.12)
			if _is_free(x, z, 2.4):
				Props.car(root, Vector3(x, 0, z), yaw, car_colors[rng.randi() % car_colors.size()], i < burning)
				occ.append([x, z, 2.4])
				break
	var bz := -rng.randf_range(25.0, 40.0)
	while bz > -length + 20.0:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		if _is_free(side * 4.5, bz, 0.5) and not chapter.get("vehicle", false):
			match style:
				"highway":
					for k in 3:
						Props.jersey_barrier(root, Vector3(side * (2.5 + k * 3.0), 0, bz), PI / 2.0)
				"downtown":
					Props.sandbags(root, Vector3(side * 4.8, 0, bz), 7.5, 0.0)
				_:
					Props.wood_barricade(root, Vector3(side * 4.8, 0, bz), 7.5, 0.0, rng)
			occ.append([side * 4.5, bz, 4.0])
		bz -= rng.randf_range(40.0, 65.0)
	if style != "highway":
		for i in int(length / 35.0) + 1:
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var z := rng.randf_range(-length + 6.0, -6.0)
			if _is_free(side * (KERB - 1.1), z, 1.3):
				Props.dumpster(root, Vector3(side * (KERB - 1.1), 0, z), PI / 2.0 + rng.randf_range(-0.2, 0.2))
				occ.append([side * (KERB - 1.1), z, 1.3])
				info["scare_points"].append(_g(Vector3(side * (KERB - 2.3), 0, z)))
	for i in int(length / 30.0) + 1:
		var x := rng.randf_range(-half_width + 1.0, half_width - 1.0)
		var z := rng.randf_range(-length + 6.0, -6.0)
		if chapter.get("vehicle", false) and absf(x) < 3.5:
			x = signf(x + 0.001) * 3.5 + x * 0.3 # keep the truck's lane clear
		if _is_free(x, z, 0.8):
			Props.barrel(root, Vector3(x, 0, z), rng.randf() < 0.5)
			occ.append([x, z, 0.8])
	for i in int(length / 12.0):
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var z := rng.randf_range(-length + 4.0, -4.0)
		Props.trash_pile(root, Vector3(side * rng.randf_range(7.0, half_width - 0.6), 0, z), rng)
	var rubble := Mat.surface("concrete_wall_008", 1.0, Color(0.55, 0.55, 0.52))
	for i in int(length / 3.5):
		var s := rng.randf_range(0.08, 0.35)
		var chunk := Props.box(root, Vector3(rng.randf_range(-half_width, half_width), s * 0.3, rng.randf_range(-length, 0.0)), Vector3(s, s * 0.6, s * 0.8), rubble, false, rng.randf() * TAU)
		chunk.rotation.x = rng.randf_range(-0.4, 0.4)
	for i in int(length / 15.0):
		var d := Decal.new()
		d.texture_albedo = Mat.splat_texture(i % 4)
		var sz := rng.randf_range(1.0, 2.6)
		d.size = Vector3(sz, 1.0, sz)
		d.cull_mask = 1
		d.position = Vector3(rng.randf_range(-half_width, half_width), 0.3, rng.randf_range(-length, -3.0))
		d.rotation.y = rng.randf() * TAU
		root.add_child(d)


func _lamps(length: float) -> void:
	var spacing: float = chapter["lamp_spacing"]
	var z := -6.0
	var side := 1.0
	while z > -length + 3.0:
		var r := rng.randf()
		var condition := "on" if r < 0.5 else ("faulty" if r < 0.72 else "off") # more dead lamps = darker streets
		var x := side * (half_width - (0.4 if style == "highway" else 1.0))
		Props.street_lamp(root, Vector3(x, 0, z), side, condition)
		_seg["occupied"].append([x, z, 0.5])
		side = -side
		z -= spacing


func _pickups(length: float) -> void:
	var kinds := ["pills", "grenade"] if rng.randf() < 0.5 else ["medkit", "molotov"]
	if length > 65.0:
		kinds.append("pills")
	for kind in kinds:
		for attempt in 30:
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var x := side * rng.randf_range(6.8, half_width - 1.2)
			var z := rng.randf_range(-length + 10.0, -10.0)
			if _is_free(x, z, 0.8):
				var node := _interactable("Pickup%d" % _pickup_count, Vector3(x, 0.0, z), "pickup", "Pick up " + Catalog.item_name(kind), 0.0, false, {"item": kind})
				Props.item_visual(node, kind)
				_pickup_count += 1
				_seg["occupied"].append([x, z, 0.8])
				break


func _spawn_points(length: float) -> void:
	var z := -6.0
	while z > -length + 3.0:
		for side in [-1.0, 1.0]:
			var x: float = side * (half_width - 0.9)
			if _is_free(x, z, 1.0):
				info["spawn_points"].append(_g(Vector3(x, 0.0, z)))
		var cx := rng.randf_range(-4.0, 4.0)
		if _is_free(cx, z + 3.0, 1.5):
			info["spawn_points"].append(_g(Vector3(cx, 0.0, z + 3.0)))
		z -= 6.0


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
	_mm(_win_lit, win, Mat.emissive(Color(0.95, 0.7, 0.42), 1.1))
	var board := BoxMesh.new()
	board.size = Vector3(0.14, 1.55, 1.15)
	_mm(_win_board, board, Mat.surface("weathered_planks", 1.0, Color(0.6, 0.5, 0.4)))
	var dash := BoxMesh.new()
	dash.size = Vector3(0.14, 0.005, 2.4)
	_mm(_dashes, dash, Mat.flat(Color(0.55, 0.5, 0.35), 0.8))
	# Remember lit windows so a "window" jump scare can use one.
	info["windows"] = _win_dark.slice(0, mini(_win_dark.size(), 400))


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
	base.add_child(mmi)
