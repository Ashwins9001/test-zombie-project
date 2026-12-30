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
const STATION_H := 7.5 # station module ceiling height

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
var _puddles: Array = []
var helicopter := false # chapter 6: fly from the clinic roof over the rescue roofs to Mercy General (see _landing_district)
var _district_xf := Transform3D.IDENTITY # where the Mercy General district sits
## Rescue rooftops on the gunship run, in the last segment's frame:
## [centre x, roof height, centre z offset from the segment end, survivors].
const RESCUE_ROOFS := [[-24.0, 10.0, -38.0, 2], [28.0, 15.0, -52.0, 1], [-12.0, 7.0, -74.0, 2]]
const RESCUE_SIZE := 15.0
var _pickup_count := 0


func build(parent: Node3D, ch: Dictionary) -> Dictionary:
	if ch.get("pvp", false) and ch.get("style", "") == "ship":
		return preload("res://scripts/level/ship_builder.gd").new().build(parent, ch)
	if ch.get("pvp", false): # the free-for-all arena has its own builder
		return preload("res://scripts/level/arena_builder.gd").new().build(parent, ch)
	base = parent
	chapter = ch
	rng.seed = int(ch["seed"])
	style = ch["style"]
	half_width = 11.0 if style == "highway" else (16.0 if style == "wasteland" else KERB)
	width = half_width * 2.0
	for e in ch["events"]:
		if e["type"] == "finale":
			finale = true
	helicopter = ch.has("helicopter")
	info = {"spawn_points": [], "player_spawns": [], "end_zone": AABB(), "start_zone": AABB(),
		"path": [], "length": 0.0, "interactables": {}, "start_door": null, "scare_points": [],
		"blockades": [], "finale": {}, "bounds": AABB(), "beacon": {}, "wrecks": [],
		"safe_zones": [], "lurk_points": [], "rescue_roofs": [], "roof_points": []}
	_layout()
	if chapter.get("coast", false):
		# The sea starts where the last street ends (it runs west, -x, onto
		# the pier): everything west of coast_x is water.
		var path: Array = info["path"]
		info["coast_x"] = (path[path.size() - 1] as Vector3).x
	elif chapter.get("coast_start", false):
		# The first street runs along the beach: the sea is west of its sand.
		info["coast_x"] = (info["path"][0] as Vector3).x - (KERB + 5.0 + 30.0)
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
	elif helicopter:
		_hospital_tower()
		_rooftops()
		_landing_district()
	elif chapter.get("office_tower", false):
		_office_tower()
	elif chapter.get("office_floors", false):
		_office_floors()
	elif style == "mountain":
		_summit_climb()
	elif style == "wasteland":
		_end_room()
		_lifter()
	else:
		_end_room()
	if info.has("coast_x") and chapter.get("pier", false) and not finale:
		_beach_pier()
	if info.has("coast_x"):
		_ocean()
	_place_recorders()
	_place_wonder_case()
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
		node.transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, float(chapter.get("slope", 0.0))), pos)
		base.add_child(node)
		segs.append({"node": node, "len": length, "start": dist, "blocked": [], "occupied": [],
			"first": i == 0, "last": i == route.size() - 1,
			"style": String(r.get("style", chapter["style"])), # per-segment street style
			"sea": float(r.get("sea", 0.0))}) # which side the beach and ocean are on (-1 left, 1 right, 0 none)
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
			path.append(node.transform * Vector3(0, 0, -length)) # follows the slope uphill
			dist += length
	info["path"] = path
	info["length"] = dist
	var bounds := AABB(path[0], Vector3.ZERO)
	for p in path:
		bounds = bounds.expand(p)
	if helicopter:
		# Mercy General's district: past the clinic, beyond a block of
		# rooftops, offset to one side so the flight isn't a straight line.
		var last: Node3D = segs[segs.size() - 1]["node"]
		var F := -float(segs[segs.size() - 1]["len"]) - 0.5
		_district_xf = last.transform * Transform3D(Basis(Vector3.UP, 0.3), Vector3(34.0, 0.0, F - 102.0))
		for z in [20.0, -60.0]:
			bounds = bounds.expand(_district_xf * Vector3(0, 0, z))
	bounds = bounds.grow(50.0)
	bounds.position.y = -2.0
	bounds.size.y = 22.0 if chapter.has("helicopter") else (34.0 if chapter.get("office_tower", false) else (26.0 if chapter.get("office_floors", false) else 14.0)) # hospital roof 12 m, office tower 24 m, field office 20 m
	if chapter.has("slope"): # the trail climbs all the way to the summit
		bounds.position.y = -6.0
		bounds.size.y = (path[path.size() - 1] as Vector3).y + 26.0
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
	style = String(s.get("style", chapter["style"]))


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
	if info.has("coast_x"): # nothing solid west of the shoreline
		var cx: float = info["coast_x"]
		b = AABB(Vector3(cx, b.position.y, b.position.z), Vector3(b.end.x - cx, b.size.y, b.size.z))
	var c := b.get_center()
	var wet: bool = chapter["rain"]
	if chapter.has("slope"):
		_mountain_mats()
		for sg in segs:
			var L: float = sg["len"]
			var node: Node3D = sg["node"]
			# The glacier under the trail, plus a strip past the open ledge (right),
			# split by a crevasse you cross on a narrow ledge against the cliff.
			var cz := -L * 0.42
			var gap := 4.0
			var z_near := 44.0
			var z_far := -L - 20.0
			Props.box(node, Vector3(-8.0, -0.5, (z_near + cz + gap) * 0.5), Vector3(width + 46.0, 1.0, z_near - (cz + gap)), _snow_mat, true)
			Props.box(node, Vector3(-8.0, -0.5, (cz - gap + z_far) * 0.5), Vector3(width + 46.0, 1.0, (cz - gap) - z_far), _snow_mat, true)
			_crevasse(node, cz, gap)
			# Nothing random (towers, pickups, camps) on the gap or the bridge approaches.
			var cx := -KERB
			while cx <= KERB:
				for dz in [-12.0, -6.0, 0.0, 6.0, 12.0]:
					sg["occupied"].append([cx, cz + dz, 3.5])
				cx += 3.0
			# The ledge's rock face dropping into the valley.
			Props.box(node, Vector3(half_width + 9.0, -14.0, -L * 0.5 + 12.0), Vector3(2.0, 27.0, L + 64.0), _facade_mat(), false)
		return
	Props.blocker(base, Vector3(c.x, -0.5, c.z), Vector3(b.size.x, 1.0, b.size.z))
	var ground_tex: String = chapter.get("ground", "asphalt_02")
	var ground_tint: Color = chapter.get("ground_tint", Color(0.7, 0.7, 0.7))
	var sheen := style not in ["desert", "mars", "mountain", "wasteland"] # sand, regolith and snow stay matte; streets and decks get a sheen
	var ground_mat: Material = Mat.surface(ground_tex, 4.0, ground_tint, 0.35 if wet else (0.62 if sheen else 1.0), 0.05 if sheen else 0.0)
	if chapter.get("ground_gloss", false):
		ground_mat = Mat.flat(ground_tint, 0.12, 0.1) # polished deck
	Props.box(base, Vector3(c.x, -0.04, c.z), Vector3(b.size.x, 0.1, b.size.z), ground_mat, false)


func _sidewalks(length: float, z0: float) -> void:
	if style in ["highway", "desert", "station", "mars", "mountain", "wasteland"]: # open roads, sand, decks, regolith and trails have no kerbs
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
	var sea := float(s.get("sea", 0.0))
	if style == "station":
		for side in [-1.0, 1.0]:
			_buildings(side, z_start, z_end)
		_station_interior(z_start, z_end)
		_pickups(length)
		_powerups(length)
		_spawn_points(length)
		return
	if style == "wasteland":
		_wasteland(length)
		_pickups(length)
		_powerups(length)
		_spawn_points(length)
		return
	if style == "mountain":
		for side in [-1.0, 1.0]:
			_buildings(side, z_start, z_end)
		_mountain_props(length)
		_pickups(length)
		_powerups(length)
		_spawn_points(length)
		return
	if style == "mars":
		for side in [-1.0, 1.0]:
			_buildings(side, z_start, z_end)
		_mars_props(length)
		_lamps(length)
		_pickups(length)
		_powerups(length)
		_spawn_points(length)
		return
	if style == "highway":
		_highway(length, s["first"], s["last"])
	else:
		for side in [-1.0, 1.0]:
			if side == sea:
				_beach(side, length, z_start)
			else:
				_buildings(side, z_start, z_end)
	_street_props(length)
	_lamps(length)
	_pickups(length)
	_powerups(length)
	_spawn_points(length)


func _buildings(side: float, z_from: float, z_to: float) -> void:
	if style in ["station", "mars", "mountain"]:
		var zz := z_from
		while zz > z_to + 0.5:
			var ww := minf(rng.randf_range(6.0, 12.0) if style == "station" else rng.randf_range(11.0, 16.0), zz - z_to)
			if style == "station":
				_station_wall(side, zz, ww)
			elif style == "mountain":
				if side > 0.0 and chapter.has("slope"):
					_mountain_ledge(zz, ww)
				else:
					_mountain_plot(side, zz, ww)
			else:
				_mars_plot(side, zz, ww)
			zz -= ww
		return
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
		"industrial":
			var tints := [Color(0.5, 0.45, 0.35), Color(0.35, 0.4, 0.42), Color(0.55, 0.3, 0.2)]
			return Mat.surface("corrugated_iron_02", 3.0, tints[rng.randi() % tints.size()], 0.85, 0.5) if rng.randf() < 0.6 else Mat.surface("concrete_wall_008", 4.0, Color(0.5, 0.5, 0.48))
		"hospital":
			var tints := [Color(0.82, 0.84, 0.85), Color(0.7, 0.76, 0.8), Color(0.78, 0.8, 0.74)]
			return Mat.surface("plastered_wall_04", 4.0, tints[rng.randi() % tints.size()])
		"beach": # sun-bleached pastel stucco
			var tints := [Color(0.95, 0.66, 0.55), Color(0.65, 0.88, 0.78), Color(0.98, 0.9, 0.72), Color(0.62, 0.8, 0.92), Color(0.85, 0.72, 0.88), Color(0.98, 0.96, 0.9)]
			return Mat.surface("plastered_wall_04", 4.0, tints[rng.randi() % tints.size()])
		"glass": # downtown curtain-wall towers
			var tints := [Color(0.45, 0.6, 0.72), Color(0.55, 0.5, 0.42), Color(0.4, 0.62, 0.6), Color(0.6, 0.64, 0.68)]
			return Mat.curtain_wall(tints[rng.randi() % tints.size()])
		"station": # satin grey starship panels (pure white glared)
			return Mat.flat(Color(0.62, 0.64, 0.68), 0.32, 0.1)
		"mars": # rust-red basalt cliffs
			return Mat.surface("sand_01", 6.0, Color(0.6, 0.32, 0.2).darkened(rng.randf() * 0.2))
		"mountain": # frost-dark granite
			return Mat.surface("concrete_wall_008", 7.0, Color(0.36, 0.38, 0.42).darkened(rng.randf() * 0.25))
		"wasteland": # wind-carved sandstone
			return Mat.surface("sandstone_brick_wall_01", 6.0, Color(0.9, 0.72, 0.52).darkened(rng.randf() * 0.25))
		"desert": # sandstone blocks, some lime-washed in ochre
			if rng.randf() < 0.7:
				return Mat.surface("sandstone_brick_wall_01", 3.0, Color(1.0, 0.92, 0.82).darkened(rng.randf() * 0.2))
			var tints := [Color(0.85, 0.65, 0.42), Color(0.92, 0.82, 0.66), Color(0.78, 0.55, 0.4)]
			return Mat.surface("plastered_wall_04", 4.0, tints[rng.randi() % tints.size()])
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
		"industrial":
			return rng.randf_range(6.0, 11.0)
		"hospital":
			return rng.randf_range(10.0, 18.0)
		"beach":
			return rng.randf_range(6.0, 13.0)
		"glass":
			return rng.randf_range(26.0, 62.0)
		"desert":
			return rng.randf_range(4.0, 9.0)
		"station":
			return STATION_H
		"mars":
			return rng.randf_range(7.0, 16.0)
		"mountain":
			return rng.randf_range(16.0, 34.0)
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

	if h < 16.0 and w > 6.0: # a roof edge the infected can drop off (swarms)
		info["roof_points"].append(_g(Vector3(side * (KERB - 0.4), h + 0.2, cz)))
	# High ground: about half the low and mid-rise blocks have a steel ladder
	# up the front at one end, so you can take the roof and shoot down.
	if h < float(chapter.get("ladder_max_h", 16.0 if not chapter.has("ladder_chance") else 22.0)) and w > 7.0 and rng.randf() < float(chapter.get("ladder_chance", 0.5)):
		var lz := z_start - 1.0 if rng.randf() < 0.5 else z_start - w + 1.0
		_ladder(root, Vector3(side * (KERB - 0.06), 0.0, lz), h, -side * PI * 0.5)
		var marker := OmniLight3D.new() # a dim amber lamp over it so it can be found
		marker.light_color = Color(1.0, 0.7, 0.3)
		marker.light_energy = 0.8
		marker.omni_range = 3.0
		marker.position = Vector3(side * (KERB - 0.6), h + 0.6, lz)
		root.add_child(marker)
	var face := side * (KERB - 0.04)
	var cols := maxi(1, int((w - 2.0) / 2.8))
	var spacing := (w - 2.0) / cols
	var y := 4.6
	if style == "glass":
		# The whole facade is window: a darker lobby band, a steel canopy
		# over the entrance and a lit sign.
		Props.box(root, Vector3(side * (KERB - 0.05), 2.0, cz), Vector3(0.1, 4.0, w - 0.6), Mat.glass(), false)
		Props.box(root, Vector3(side * (KERB - 1.0), 4.1, cz), Vector3(2.0, 0.15, minf(6.0, w * 0.5)), Mat.surface("rusty_metal_02", 1.0, Color(0.6, 0.62, 0.64), 0.4, 0.8), false)
		Props.box(root, Vector3(side * (KERB - 0.06), h - 1.5, cz), Vector3(0.12, 1.2, w * 0.5), Mat.flat(Color(0.12, 0.13, 0.15), 0.4, 0.6), false)
		return
	if style == "desert":
		# Small deep-set windows, a wooden door, a cloth awning, roof parapet and water jar.
		for c in cols:
			var wz := z_start - 1.0 - spacing * (c + 0.5)
			if rng.randf() < 0.6:
				_window(_win_dark, Vector3(face, 2.4 if h < 6.0 else 4.6, wz))
		Props.box(root, Vector3(side * (KERB + depth * 0.5), h + 0.35, cz), Vector3(depth + 0.3, 0.7, w + 0.3), mat, false)
		Props.box(root, Vector3(side * (KERB - 0.05), 1.2, cz), Vector3(0.12, 2.4, 1.3), Mat.surface("weathered_planks", 1.0, Color(0.5, 0.36, 0.24)), false)
		if rng.randf() < 0.55:
			var cloth := [Color(0.7, 0.2, 0.12), Color(0.85, 0.65, 0.25), Color(0.2, 0.35, 0.55), Color(0.85, 0.82, 0.72)][rng.randi() % 4] as Color
			var aw := Props.box(root, Vector3(side * (KERB - 1.1), 2.8, cz + rng.randf_range(-w * 0.2, w * 0.2)), Vector3(2.2, 0.1, minf(4.0, w * 0.6)), Mat.organic(cloth, 0.3, 0.0, 0.95, 0.0, 63), false)
			aw.rotation.z = side * 0.25
		return
	if style not in ["harbor", "industrial"]:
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
		if rng.randf() < 0.08:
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


## The sea side of a beach street: a plank boardwalk with palms, then the
## sand down to the shoreline (info["coast_x"]), with lifeguard towers,
## abandoned umbrellas and towels, a crashed car or two, and Bloom growths
## washed up along the tide line. The infected come up off the sand, so some
## spawn points go down there too.
func _beach(side: float, length: float, z_start: float) -> void:
	var z0 := z_start
	var z1 := -length - (16.0 if _seg["last"] else 1.0)
	var seg_len := z0 - z1
	var cz := (z0 + z1) * 0.5
	# How far it is from the kerb to the water, measured along this side.
	var kerb_w := _g(Vector3(side * KERB, 0, cz))
	var dir := (_g(Vector3(side * (KERB + 1.0), 0, cz)) - kerb_w).normalized()
	var to_sea: float = 60.0
	if info.has("coast_x") and absf(dir.x) > 0.5:
		to_sea = maxf(12.0, (kerb_w.x - float(info["coast_x"])) * signf(-dir.x))
	var planks := Mat.surface("weathered_planks", 2.0, Color(0.72, 0.64, 0.52), 0.9)
	var sand := Mat.surface("sand_01", 5.0, Color(1.0, 0.95, 0.85), 1.0)
	# Boardwalk: 5 m of planks, posts and a rail on the sand side.
	Props.box(root, Vector3(side * (KERB + 2.5), 0.08, cz), Vector3(5.0, 0.12, seg_len), planks, false)
	var post := Mat.surface("weathered_planks", 1.0, Color(0.55, 0.48, 0.4))
	Props.box(root, Vector3(side * (KERB + 5.0), 0.95, cz), Vector3(0.08, 0.08, seg_len), post, false)
	var pz := z0 - 1.0
	while pz > z1:
		Props.box(root, Vector3(side * (KERB + 5.0), 0.5, pz), Vector3(0.12, 1.0, 0.12), post, false)
		pz -= 3.0
	# Sand all the way to the water.
	Props.box(root, Vector3(side * (KERB + 5.0 + to_sea * 0.5), 0.03, cz), Vector3(to_sea + 0.2, 0.06, seg_len), sand, false)
	# Palms along the boardwalk.
	var z := z0 - rng.randf_range(2.0, 8.0)
	while z > z1 + 3.0:
		Props.palm(root, Vector3(side * (KERB + 4.3), 0.1, z), rng.randi(), rng.randf() * TAU)
		_seg["occupied"].append([side * (KERB + 4.3), z, 0.6])
		z -= rng.randf_range(9.0, 15.0)
	# Out on the sand: lifeguard towers, umbrellas and towels, wrecks, Bloom.
	var umbrella := [Color(0.9, 0.25, 0.2), Color(0.2, 0.55, 0.85), Color(0.95, 0.8, 0.25), Color(0.25, 0.7, 0.45)]
	z = z0 - rng.randf_range(10.0, 25.0)
	while z > z1 + 5.0:
		var x := side * (KERB + 5.0 + to_sea * rng.randf_range(0.35, 0.6))
		Props.lifeguard(root, Vector3(x, 0.05, z), PI if side < 0.0 else 0.0)
		z -= rng.randf_range(45.0, 70.0)
	for i in int(seg_len / 9.0):
		var x := side * (KERB + 6.0 + rng.randf_range(0.0, to_sea - 6.0))
		var zz := rng.randf_range(z1 + 2.0, z0 - 2.0)
		var col: Color = umbrella[rng.randi() % umbrella.size()]
		if rng.randf() < 0.5:
			Props.cylinder(root, Vector3(x, 1.1, zz), 0.03, 2.2, post, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)))
			var top := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.05
			cone.bottom_radius = 1.3
			cone.height = 0.5
			cone.radial_segments = 8
			top.mesh = cone
			top.material_override = Mat.organic(col, 0.25, 0.0, 0.9, 0.0, 64)
			top.position = Vector3(x, 2.25, zz)
			root.add_child(top)
		else: # a towel, dropped where someone ran
			Props.box(root, Vector3(x, 0.07, zz), Vector3(0.9, 0.01, 1.8), Mat.organic(col, 0.35, 0.05, 0.95, 0.0, 65), false, rng.randf() * TAU)
	for i in int(seg_len / 60.0) + 1:
		var x := side * (KERB + 8.0 + rng.randf_range(0.0, to_sea * 0.5))
		var zz := rng.randf_range(z1 + 6.0, z0 - 6.0)
		Props.wreck(root, Vector3(x, 0.0, zz), rng.randf() * TAU, rng.randi_range(1, 2), false)
	for i in int(seg_len / 40.0):
		var x := side * (KERB + 5.0 + to_sea - rng.randf_range(1.0, 6.0))
		var zz := rng.randf_range(z1 + 2.0, z0 - 2.0)
		Props.bloom(root, Vector3(x, 0.0, zz), rng.randi(), rng.randf() * TAU, rng.randf_range(0.6, 1.4))
	# The infected come up off the beach.
	z = z0 - 8.0
	while z > z1 + 4.0:
		info["spawn_points"].append(_g(Vector3(side * (KERB + 5.0 + to_sea * rng.randf_range(0.4, 0.9)), 0.0, z)))
		z -= 18.0


## Pier Six: a plank pier from the beach out over the water, with rails you
## can't fall over, lamps, a moored hydrofoil wreck and an ammo crate at the end.
func _beach_pier() -> void:
	var cx: float = info["coast_x"]
	var p0: Vector3 = info["path"][0]
	var z := p0.z - 34.0
	info["pier_z"] = z
	var planks := Mat.surface("weathered_planks", 2.0, Color(0.6, 0.52, 0.42), 0.9)
	var post := Mat.surface("weathered_planks", 1.0, Color(0.4, 0.34, 0.28))
	var L := 46.0
	var x0 := cx + 4.0 # starts on the sand
	var x1 := cx - L + 4.0
	var mid := (x0 + x1) * 0.5
	Props.box(base, Vector3(mid, 0.9, z), Vector3(L, 0.2, 4.4), planks, true)
	var ramp := Props.box(base, Vector3(x0 + 2.4, 0.45, z), Vector3(5.2, 0.15, 4.4), planks, true)
	ramp.rotation.z = -atan2(0.9, 5.0)
	for sd in [-1.0, 1.0]:
		Props.box(base, Vector3(mid, 1.55, z + sd * 2.15), Vector3(L, 0.08, 0.08), post, false)
		var g := Props.box(base, Vector3(mid, 1.6, z + sd * 2.2), Vector3(L, 1.4, 0.1), null, true)
		for gc in g.get_children():
			if gc is MeshInstance3D:
				gc.visible = false
		var x := x0
		while x > x1:
			Props.box(base, Vector3(x, 0.2, z + sd * 2.1), Vector3(0.25, 2.6, 0.25), post, false)
			x -= 4.0
	var endg := Props.box(base, Vector3(x1 - 0.1, 1.6, z), Vector3(0.1, 1.4, 4.4), null, true)
	for gc in endg.get_children():
		if gc is MeshInstance3D:
			gc.visible = false
	for k in 4:
		var lx := x0 - 6.0 - k * 11.0
		Props.cylinder(base, Vector3(lx, 2.3, z + 2.0), 0.05, 2.8, post)
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.75, 0.45)
		lamp.light_energy = 1.4
		lamp.omni_range = 8.0
		lamp.position = Vector3(lx, 3.6, z + 1.6)
		base.add_child(lamp)
		Props.box(base, Vector3(lx, 3.65, z + 1.8), Vector3(0.3, 0.2, 0.3), Mat.emissive(Color(1.0, 0.75, 0.45), 3.0), false)
	var hull := Props.box(base, Vector3(x1 + 6.0, 0.2, z - 5.5), Vector3(14.0, 2.2, 3.6), Mat.flat(Color(0.85, 0.86, 0.88), 0.4, 0.3), false)
	hull.rotation = Vector3(0.12, 0.1, 0.08) # a hydrofoil, half sunk
	Props.box(base, Vector3(x1 + 8.0, 1.7, z - 5.4), Vector3(5.0, 1.4, 2.6), Mat.flat(Color(0.2, 0.3, 0.45), 0.2, 0.5), false).rotation = hull.rotation
	_sign("PIER SIX", Vector3(x0 - 1.0, 3.2, z), PI * 0.5, Color(1.0, 0.6, 0.25))
	var am := _interactable("PierAmmo", Vector3(x1 + 2.0, 1.0, z), "ammo", "Refill ammo", 0.0, true)
	am.get_parent().remove_child(am)
	base.add_child(am)
	am.position = Vector3(x1 + 2.0, 1.0, z)
	Props.item_visual(am, "ammo")


## A low concrete sea wall closing a junction's side that faces the sand.
func _sea_wall(d: Vector3) -> void:
	var hw := width * 0.5
	var along := Vector3(absf(d.z), 0, absf(d.x))
	var c := d * (hw + 0.3) + Vector3.UP * 0.6
	Props.box(root, c, along * (width + 0.6) + Vector3(absf(d.x), 0, absf(d.z)) * 0.6 + Vector3.UP * 1.2, Mat.surface("concrete_wall_008", 2.0, Color(0.8, 0.78, 0.72)), true)
	Props.blocker(root, c + Vector3.UP * 1.4, along * (width + 0.6) + Vector3(absf(d.x), 0, absf(d.z)) * 0.6 + Vector3.UP * 1.6)


## The ocean west of the shoreline: a big animated water plane (shaders/
## ocean.gdshader: rolling waves, fresnel, foam where it meets the sand), the
## wet sand line, and an invisible wall so nobody wades out.
func _ocean() -> void:
	var cx: float = info["coast_x"]
	var b: AABB = info["bounds"]
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(900.0, b.size.z + 900.0)
	plane.subdivide_width = 120
	plane.subdivide_depth = 120
	water.mesh = plane
	var wm := ShaderMaterial.new()
	wm.shader = load("res://shaders/ocean.gdshader")
	wm.set_shader_parameter("shore_x", cx)
	var chop := NoiseTexture2D.new()
	chop.seamless = true
	chop.as_normal_map = true
	chop.bump_strength = 4.0
	chop.width = 256
	chop.height = 256
	var cn := FastNoiseLite.new()
	cn.frequency = 0.03
	chop.noise = cn
	wm.set_shader_parameter("chop", chop)
	water.material_override = wm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(cx - 445.0, -0.35, b.get_center().z)
	base.add_child(water)
	# Wet, darker sand sloping into the surf, and the wall.
	Props.box(base, Vector3(cx + 3.0, 0.02, b.get_center().z), Vector3(6.0, 0.05, b.size.z), Mat.surface("sand_01", 4.0, Color(0.62, 0.55, 0.45), 0.35), false)
	# The wall runs the whole shore except a gap for the pier (finale chapters).
	var gap_z: float = (info["path"][info["path"].size() - 1] as Vector3).z
	var gap := 16.0 if finale else 0.0
	if info.has("pier_z"):
		gap_z = float(info["pier_z"])
		gap = 2.4
	var z_lo := b.position.z
	var z_hi := b.end.z
	for span in [[z_lo, gap_z - gap], [gap_z + gap, z_hi]]:
		var l: float = span[1] - span[0]
		if l > 0.5:
			Props.blocker(base, Vector3(cx - 0.5, 2.0, (span[0] + span[1]) * 0.5), Vector3(1.0, 6.0, l))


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
	var idx := int(x["index"])
	style = String(segs[mini(idx + 1, segs.size() - 1)]["style"]) # the street you turn into
	var sea := float(segs[idx].get("sea", 0.0)) # coming off the beach: no buildings on the sand side
	var hw := width * 0.5
	var turn: String = x["turn"]
	var exit_dir := Vector3.LEFT if turn == "left" else Vector3.RIGHT
	var closed: Array = [Vector3.FORWARD, Vector3.RIGHT if turn == "left" else Vector3.LEFT]

	# Corner blocks fill the four corners (set a little behind the street facades).
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			if sea != 0.0 and sx == sea:
				continue
			var h := _building_height()
			var c := Vector3(sx * (hw + 0.3 + CORNER * 0.5), h * 0.5, sz * (hw + 0.3 + CORNER * 0.5))
			Props.box(root, c, Vector3(CORNER, h, CORNER), _facade_mat(), true)

	# The two sides you don't take: maybe a dead-end street with loot, otherwise walled off.
	var side_kind: String = x["side"]
	for i in closed.size():
		var d: Vector3 = closed[i]
		if sea != 0.0 and d.x == sea:
			_sea_wall(d) # a low wall onto the sand instead of a building
		elif i == 0 and side_kind != "":
			_stub(node, d, side_kind, String(x["special"]))
		else:
			_closed_side(d)

	if style == "station":
		_station_ceiling(Vector3(0, 0, 0), Vector2(width + CORNER, width + CORNER))
		_station_light(Vector3(0, STATION_H - 0.3, 0))
		info["spawn_points"].append(_g(-exit_dir * 5.0 + Vector3(0, 0, -6.5)))
		return
	if style == "wasteland":
		info["spawn_points"].append(_g(-exit_dir * 5.0 + Vector3(0, 0, -6.5)))
		return
	if style == "mountain":
		_flare(Vector3(-exit_dir.x * (hw - 1.5), 0, -(hw - 1.5)))
		info["spawn_points"].append(_g(-exit_dir * 5.0 + Vector3(0, 0, -6.5)))
		return
	if style == "mars":
		Props.street_lamp(root, Vector3(-exit_dir.x * (hw - 0.8), 0, -(hw - 0.8)), -exit_dir.x, "on")
		Props.model(root, "mars.glb", "Rover_0", -exit_dir * 4.0 + Vector3(0, 0, -4.0), rng.randf() * TAU, 1.0, Vector3(3.2, 2.2, 4.8))
		info["spawn_points"].append(_g(-exit_dir * 5.0 + Vector3(0, 0, -6.5)))
		return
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
	if style == "wasteland": # just more dunes
		_dune(d * (hw + 10.0), 12.0)
		return
	if style == "mountain": # a rock wall with a drift and pines, no buildings
		var mh := _building_height()
		var malong := Vector3(absf(d.z), 0, absf(d.x))
		Props.box(root, d * (hw + 6.3) + Vector3.UP * mh * 0.5, malong * (width + 0.6) + Vector3(absf(d.x), 0, absf(d.z)) * 12.0 + Vector3.UP * mh, _facade_mat(), true)
		_mountain_mats()
		Props.box(root, d * (hw + 6.3) + Vector3.UP * (mh + 0.3), malong * (width + 1.2) + Vector3(absf(d.x), 0, absf(d.z)) * 12.6 + Vector3.UP * 0.6, _snow_mat, false)
		for k in 3:
			_pine(d * (hw - 1.5) + malong * (-6.0 + k * 6.0 + rng.randf_range(-1.0, 1.0)), rng.randf_range(5.0, 9.0))
		return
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
	elif style == "mountain":
		_mountain_plot(-1.0, -0.5, STUB_LEN + 0.5)
		_mountain_plot(1.0, -0.5, STUB_LEN + 0.5)
	else:
		_building(-1.0, -0.5, STUB_LEN + 0.5)
		_building(1.0, -0.5, STUB_LEN + 0.5)
	# Dead end: a building across the far end plus a heap of wrecks.
	var h := _building_height()
	Props.box(root, Vector3(0, h * 0.5, -STUB_LEN - 6.0), Vector3(width + 8.0, h, 12.0), _facade_mat(), true)
	if style in ["station", "mars", "mountain"]:
		if style == "mountain":
			_pine(Vector3(-4.0, 0, -STUB_LEN + 3.0), 7.0)
		elif style == "station":
			_station_ceiling(Vector3(0, 0, -STUB_LEN * 0.5), Vector2(width + 2.0, STUB_LEN + 1.0))
			Props.model(root, "station.glb", "Hatch_0", Vector3(0, 0, -STUB_LEN + 0.05), 0.0)
			_station_light(Vector3(0, STATION_H - 0.3, -STUB_LEN * 0.5))
		else:
			Props.model(root, "mars.glb", "Rover_0", Vector3(-3.5, 0, -STUB_LEN + 4.0), 0.4, 1.0, Vector3(3.2, 2.2, 4.8))
		var loot := Vector3(1.0, 0.0, -STUB_LEN + 4.0)
		_stub_loot(kind, special, loot)
		root = prev_root
		_seg = prev_seg
		return
	Props.car(root, Vector3(-3.5, 0, -STUB_LEN + 3.0), 0.4, Color(0.25, 0.2, 0.18), true)
	Props.trash_pile(root, Vector3(-6.5, 0, -10.0), rng)
	Props.trash_pile(root, Vector3(6.5, 0, -16.0), rng)
	if style != "highway":
		Props.dumpster(root, Vector3(KERB - 1.1, 0, -STUB_LEN + 2.0), PI / 2.0)
		_bloom_patch(Vector3(-(KERB - 0.03), 1.5, -12.0), -1.0)
	Props.street_lamp(root, Vector3(half_width - 1.0, 0, -8.0), 1.0, "faulty")
	_stub_loot(kind, special, Vector3(1.0, 0.0, -STUB_LEN + 4.0))
	root = prev_root
	_seg = prev_seg


## What's waiting at the end of a dead-end stub: a special weapon or supplies.
func _stub_loot(kind: String, special: String, loot_pos: Vector3) -> void:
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
	if style == "mountain": # a timber hut cut into the rock
		interior = Mat.surface("weathered_planks", 1.5, Color(0.55, 0.42, 0.3))
	if chapter.get("warp_intro", false) and dir > 0.0: # the Long Night's cargo bay: ribbed grey hull plating
		interior = Mat.surface("rusty_metal_02", 2.0, Color(0.42, 0.44, 0.47), 0.6, 0.7)
	var hw := half_width + 1.0
	var height := 12.0
	# Red Silence: the start "room" is the crashed Long Night's cargo bay. The
	# blocky shell stays as invisible collision; the hull (_crashed_ship) is
	# what you see outside, with thin bay panels inside.
	var ship_bay: bool = chapter.get("warp_intro", false) and dir > 0.0
	var shell: Array = []
	var wall_z := front_z + dir * WALL * 0.5
	shell.append(Props.box(root, Vector3((-hw - 1.0) * 0.5, height * 0.5, wall_z), Vector3(hw - 1.0, height, WALL), exterior, true))
	shell.append(Props.box(root, Vector3((hw + 1.0) * 0.5, height * 0.5, wall_z), Vector3(hw - 1.0, height, WALL), exterior, true))
	shell.append(Props.box(root, Vector3(0, 2.5 + (height - 2.5) * 0.5, wall_z), Vector3(2.0, height - 2.5, WALL), exterior, true))
	var room_c := front_z + dir * (WALL + ROOM_DEPTH * 0.5)
	shell.append(Props.box(root, Vector3(0, 3.2 + (height - 3.2) * 0.5, room_c), Vector3(ROOM_HALF * 2.0, height - 3.2, ROOM_DEPTH), interior, true))
	for side in [-1.0, 1.0]:
		shell.append(Props.box(root, Vector3(side * (ROOM_HALF + (hw - ROOM_HALF) * 0.5), height * 0.5, room_c), Vector3(hw - ROOM_HALF, height, ROOM_DEPTH), interior, true))
	shell.append(Props.box(root, Vector3(0, height * 0.5, front_z + dir * (WALL + ROOM_DEPTH + 2.0)), Vector3(hw * 2.0, height, 4.0), interior, true))
	if ship_bay:
		for b in shell:
			for ch in (b as Node).get_children():
				if ch is MeshInstance3D:
					ch.visible = false
		# The bay inside: ribbed plating walls, a ceiling with ribs, the rear bulkhead.
		var ribs := Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.31, 0.33), 0.6, 0.8)
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * (ROOM_HALF + 0.05), 1.65, room_c), Vector3(0.1, 3.3, ROOM_DEPTH), interior, false)
			Props.box(root, Vector3(side * (1.0 + (ROOM_HALF - 1.0) * 0.5), 1.65, front_z + 0.2), Vector3(ROOM_HALF - 1.0, 3.3, 0.1), interior, false)
		Props.box(root, Vector3(0, 2.9, front_z + 0.2), Vector3(2.0, 0.8, 0.1), interior, false)
		Props.box(root, Vector3(0, 3.25, room_c), Vector3(ROOM_HALF * 2.0, 0.1, ROOM_DEPTH), interior, false)
		Props.box(root, Vector3(0, 1.65, front_z + WALL + ROOM_DEPTH + 0.05), Vector3(ROOM_HALF * 2.0, 3.3, 0.1), interior, false)
		var rz := front_z + 1.0
		while rz < front_z + ROOM_DEPTH:
			Props.box(root, Vector3(0, 3.15, rz), Vector3(ROOM_HALF * 2.0, 0.14, 0.18), ribs, false)
			for side in [-1.0, 1.0]:
				Props.box(root, Vector3(side * (ROOM_HALF - 0.05), 1.6, rz), Vector3(0.14, 3.2, 0.18), ribs, false)
			rz += 1.6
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


## Red Silence: the Long Night, hard down on Mars, seen from outside. Its
## tail (and the cargo ramp, the start door) faces down the route; the nose
## is ploughed into the regolith behind, the hull canted, with a gouged
## trench, scattered panels, small fires and smoke.
func _crashed_ship(front: float) -> void:
	# The dropship hull with a doorway cut through its tail (tools/blender/ship_wreck.py).
	var k: Dictionary = preload("res://scripts/actors/humanoid.gd").kit("res://assets/models/long_night_wreck.glb")
	if not k.has("LongNight_Wreck"):
		return
	var ship := Node3D.new()
	ship.name = "LongNightWreck"
	root.add_child(ship)
	var S := 2.0
	# Its tail (local +Z, 11.6 m unscaled) ends just behind the ramp.
	ship.position = Vector3(0, 1.0, front - 0.6 + 11.6 * S)
	ship.rotation = Vector3(-0.02, PI, 0.03) # nose down into the dirt, a slight list
	var hull := MeshInstance3D.new()
	hull.mesh = k["LongNight_Wreck"]
	hull.scale = Vector3.ONE * S
	ship.add_child(hull)
	var scorch := Mat.flat(Color(0.06, 0.05, 0.05), 0.95, 0.1)
	var plate := Mat.surface("rusty_metal_02", 1.5, Color(0.42, 0.44, 0.47), 0.6, 0.7)
	# Scorch streaks down the flanks from re-entry.
	for side in [-1.0, 1.0]:
		var st := Props.box(ship, Vector3(side * 3.6 * S, 0.9 * S, 2.0 * S), Vector3(0.06, 0.8 * S, 8.0 * S), scorch, false)
		st.rotation.z = side * 0.2
	# The trench it dug coming in, and the dirt heaped round the nose.
	var dirt := Mat.surface("sand_01", 6.0, Color(0.52, 0.27, 0.16))
	for i in 6:
		var mound := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 1.0
		mound.mesh = sm
		mound.material_override = dirt
		root.add_child(mound)
		mound.position = Vector3(rng.randf_range(-12.0, 12.0), -0.6, front + 24.0 * S * 0.5 + 6.0 + i * 3.0)
		mound.scale = Vector3(rng.randf_range(5.0, 9.0), rng.randf_range(2.0, 4.0), rng.randf_range(4.0, 7.0))
	# Torn panels and debris scattered behind the ramp, a few still burning.
	for i in 9:
		var x := rng.randf_range(-half_width + 1.5, half_width - 1.5)
		var z := front - rng.randf_range(4.0, 22.0)
		if absf(x) < 2.0 and z > front - 8.0:
			continue # keep the foot of the ramp clear
		var pnl := Props.box(root, Vector3(x, 0.15, z), Vector3(rng.randf_range(0.8, 2.2), 0.08, rng.randf_range(0.6, 1.6)), plate, false)
		pnl.rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
		if i % 3 == 0: # still smouldering
			Props.box(root, Vector3(x, 0.25, z), Vector3(0.3, 0.3, 0.3), Mat.emissive(Color(1.0, 0.4, 0.1), 4.0), false)
			var fl := OmniLight3D.new()
			fl.light_color = Color(1.0, 0.45, 0.15)
			fl.light_energy = 1.5
			fl.omni_range = 5.0
			fl.position = Vector3(x, 0.8, z)
			fl.set_script(preload("res://scripts/fx/flicker.gd"))
			root.add_child(fl)
	# Smoke and a flicker of fire from a torn engine.
	var eng := OmniLight3D.new()
	eng.light_color = Color(1.0, 0.45, 0.15)
	eng.light_energy = 3.0
	eng.omni_range = 14.0
	eng.position = Vector3(3.0, 3.5, front + 1.0)
	eng.set_script(preload("res://scripts/fx/flicker.gd"))
	root.add_child(eng)
	var smoke := CPUParticles3D.new()
	smoke.amount = 40
	smoke.lifetime = 6.0
	smoke.direction = Vector3.UP
	smoke.spread = 15.0
	smoke.gravity = Vector3(0.4, 0.6, 0)
	smoke.initial_velocity_min = 1.0
	smoke.initial_velocity_max = 2.0
	smoke.scale_amount_min = 2.0
	smoke.scale_amount_max = 5.0
	var sq := QuadMesh.new()
	sq.size = Vector2(1.0, 1.0)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.albedo_color = Color(0.12, 0.1, 0.1, 0.35)
	smat.vertex_color_use_as_albedo = true
	sq.material = smat
	smoke.mesh = sq
	var ramp_g := Gradient.new()
	ramp_g.set_color(0, Color(1, 1, 1, 0.8))
	ramp_g.set_color(1, Color(1, 1, 1, 0.0))
	smoke.color_ramp = ramp_g
	smoke.position = Vector3(3.0, 5.0, front + 3.0)
	root.add_child(smoke)


## Chapter 1: your landed drop pod in the street outside the (sealed) start
## room, hatch open toward the route, with the weapon rack strapped inside it
## and an ammo crate beside it. level.gd plays the intro around it.
func _drop_pod(rack: Array) -> void:
	var k: Dictionary = preload("res://scripts/actors/humanoid.gd").kit("res://assets/models/pod.glb")
	var pod := Node3D.new()
	pod.name = "DropPod"
	root.add_child(pod)
	pod.position = Vector3(1.4, 0, -6.5)
	pod.rotation.y = 0.0 # hatch (-Z) faces down the street
	for part in ["Pod_Body", "Pod_Inner"]:
		var mi := MeshInstance3D.new()
		if k.has(part):
			mi.mesh = k[part]
		pod.add_child(mi)
	var hatch := MeshInstance3D.new()
	if k.has("Pod_Hatch"):
		hatch.mesh = k["Pod_Hatch"]
	pod.add_child(hatch)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	for a in 7: # a ring of thin wall pieces: solid hull, open where the hatch was
		var ang := (a + 0.5) / 8.0 * TAU + PI / 8.0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.62, 2.8, 0.12)
		cs.shape = bs
		cs.position = Vector3(sin(ang) * 0.78, 1.4, cos(ang) * 0.78)
		cs.rotation.y = ang
		body.add_child(cs)
	pod.add_child(body)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.45, 0.15)
	glow.light_energy = 1.5
	glow.omni_range = 4.0
	glow.position = Vector3(0, 0.3, 0)
	glow.set_script(preload("res://scripts/fx/flicker.gd"))
	pod.add_child(glow)
	var inner := OmniLight3D.new()
	inner.light_color = Color(1.0, 0.35, 0.25)
	inner.light_energy = 1.6
	inner.omni_range = 2.2
	inner.position = Vector3(0, 2.1, 0)
	pod.add_child(inner)
	# The weapons, clamped around the inside wall.
	for i in rack.size():
		var ang := lerpf(-1.9, 1.9, float(i) / maxf(1.0, rack.size() - 1.0)) + PI # behind and beside the seat
		var local := Vector3(sin(ang) * 0.55, 1.15 + (i % 2) * 0.45, cos(ang) * 0.55)
		var id: String = rack[i]
		var it := _interactable("Rack%d" % i, Vector3.ZERO, "weapon", "Take the " + Catalog.item_name(id), 0.0, true, {"weapon": id})
		it.get_parent().remove_child(it)
		pod.add_child(it)
		it.position = local
		it.radius = 1.6
		var gun := ViewModel.new()
		gun.display = true
		gun.set_weapon(id)
		gun.basis = Basis(Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)).scaled(Vector3.ONE * 1.1)
		gun.rotation.y += ang
		it.add_child(gun)
	var ammo := _interactable("PodAmmo", Vector3(2.8, 0.0, -5.0), "ammo", "Refill ammo", 0.0, true)
	Props.item_visual(ammo, "ammo")
	info["pod"] = {"node": pod, "hatch": hatch, "exit": root.transform * Vector3(1.4, 0.1, -8.4)}


func _start_room() -> void:
	var front := 0.5
	var c := _room_shell(front, 1.0, _facade_mat())
	if style == "mountain":
		_mountain_mats()
		Props.box(root, Vector3(0, 12.3, front + 6.0), Vector3(half_width * 2.0 + 4.0, 0.6, 14.0), _snow_mat, false)
		_sign("KELL BASE CAMP  -  SAINT VEYRA SURVEY", Vector3(0, 3.3, front - 0.05), PI, Color(1.0, 0.55, 0.15))
		_tent(Vector3(-5.0, 0, front - 3.5), 0.4)
		_flare(Vector3(2.0, 0, front - 2.0))
	var door_mat := Mat.surface("rusty_metal_02", 1.5, Color(0.9, 0.35, 0.28), 0.8, 0.6)
	var door := Props.box(root, Vector3(0, 1.25, front + WALL * 0.5), Vector3(2.0, 2.5, 0.12), door_mat, true)
	door.name = "StartDoor"
	info["start_door"] = door
	_interactable("Door", Vector3(0, 1.2, front + WALL + 0.7), "door", "Lower the ramp" if chapter.get("warp_intro", false) else "Open the shelter door")
	if chapter.get("warp_intro", false): # the start room is the Long Night's cargo bay
		_crashed_ship(front)
		_sign("LONG NIGHT  -  CARGO BAY 2  -  RAMP CONTROL", Vector3(0, 2.9, front + WALL + 0.25), 0.0, Color(1.0, 0.6, 0.2))
		var amber := OmniLight3D.new()
		amber.light_color = Color(1.0, 0.55, 0.2)
		amber.light_energy = 2.5
		amber.omni_range = 8.0
		amber.position = Vector3(0, 2.6, front + WALL + 2.0)
		amber.set_script(preload("res://scripts/fx/flicker.gd"))
		root.add_child(amber)
		# The crash shook the weapons locker open: take what you want from it.
		var picks: Array = Catalog.DROP_WEAPONS.duplicate()
		picks.shuffle()
		for i in 4:
			var id: String = picks[i]
			var gp := Vector3(-2.6 + i * 1.75, 1.1, c.z + 2.6)
			var it := _interactable("BayRack%d" % i, gp, "weapon", "Take the " + Catalog.item_name(id), 0.0, true, {"weapon": id})
			it.radius = 1.4
			var gun := ViewModel.new()
			gun.display = true
			gun.set_weapon(id)
			gun.basis = Basis(Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)).scaled(Vector3.ONE * 1.1)
			it.add_child(gun)
		Props.box(root, Vector3(0, 0.55, c.z + 2.9), Vector3(7.6, 1.1, 0.5), Mat.surface("rusty_metal_02", 1.5, Color(0.3, 0.32, 0.35), 0.7, 0.6), true)
		_sign("WEAPONS LOCKER", Vector3(0, 2.0, c.z + 3.1), PI, Color(1.0, 0.35, 0.2))
		var bay_ammo := _interactable("BayAmmo", Vector3(3.6, 0.0, c.z + 1.2), "ammo", "Refill ammo", 0.0, true)
		Props.item_visual(bay_ammo, "ammo")
	for p in [Vector3(-0.8, 0.1, c.z - 1.0), Vector3(0.8, 0.1, c.z - 1.0), Vector3(-0.8, 0.1, c.z + 1.5), Vector3(0.8, 0.1, c.z + 1.5)]:
		info["player_spawns"].append(_g(p))
	info["start_zone"] = root.transform * AABB(Vector3(-ROOM_HALF, -1.0, front), Vector3(ROOM_HALF * 2.0, 4.0, ROOM_DEPTH + 0.6))
	# Gun rack on the back wall: take any of these, swap whenever you like.
	var rack: Array = chapter.get("rack", [])
	if chapter.get("pod_intro", false):
		_drop_pod(rack) # chapter 1: the guns ride down inside your drop pod instead
		rack = []
	var back := front + WALL + ROOM_DEPTH - 0.1
	if not rack.is_empty():
		Props.box(root, Vector3(0, 1.3, back), Vector3(ROOM_HALF * 1.8, 1.5, 0.06), Mat.surface("weathered_planks", 1.0, Color(0.45, 0.35, 0.25)), false)
	for i in rack.size():
		var x := 0.0
		if rack.size() > 1:
			x = -2.6 + 5.2 * float(i) / float(rack.size() - 1)
		var id: String = rack[i]
		var it := _interactable("Rack%d" % i, Vector3(x, 1.2, back - 0.2), "weapon", "Take the " + Catalog.item_name(id), 0.0, true, {"weapon": id})
		it.radius = 2.8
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
	var it := _interactable("Beacon", beacon_pos + Vector3(0, 1.0, 0), "beacon",
		"Engage the warp drive (everyone must be aboard)" if chapter.get("warp", false) else "Light the beacon (everyone must be inside)", 1.5)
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
	if not info.has("coast_x"): # coast chapters have the animated ocean instead (_ocean)
		root.add_child(water)
	else:
		water.free()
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
		if e["type"] == "eva":
			_build_eva(e)
			continue
		if e["type"] == "holdout" and e.has("blockade"):
			var rh := _seg_at(float(e["blockade"]))
			if not rh.is_empty():
				_begin(rh[0])
				var zh: float = rh[1]
				_seg["blocked"].append([zh - 6.0, zh + 6.0])
				info["blockades"].append({"node": _shutter(zh), "at": float(e["blockade"]), "shutter": true})
			continue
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


## Kestrel Station EVA: a pressure door seals the module (the hull beyond
## is breached), a harness rack by it, and outside, high above the station,
## a stretch of white hull with three ruptured panels to weld shut.
func _build_eva(e: Dictionary) -> void:
	var r := _seg_at(float(e["blockade"]))
	if r.is_empty():
		push_warning("eva blockade in an intersection")
		return
	_begin(r[0])
	var z: float = r[1]
	_seg["blocked"].append([z - 6.0, z + 6.0])
	var door := _shutter(z)
	info["blockades"].append({"node": door, "at": float(e["blockade"]), "shutter": true})
	# A red emergency strip on the door.
	Props.box(door, Vector3(0, 1.5, -0.85), Vector3(half_width * 1.6, 0.12, 0.05), Mat.emissive(Color(1.0, 0.1, 0.05), 3.0), false)
	var inside := _g(Vector3(KERB - 2.5, 0.2, z + 5.0))
	var harness := _interactable("EvaHarness", _g(Vector3(KERB - 1.2, 1.2, z + 4.0)) - root.position + root.position, "eva_harness", "Put on the EVA harness and go outside", 1.5)
	harness.reparent(base)
	harness.global_position = _g(Vector3(KERB - 1.2, 1.2, z + 4.0))
	var rack := Props.box(base, harness.global_position + Vector3(0, -0.2, 0), Vector3(0.6, 1.8, 0.8), Mat.flat(Color(0.95, 0.5, 0.1), 0.4, 0.3), false)
	rack.name = "HarnessRack"
	# The airlock booth in the corridor, beside the rack, its door facing the
	# middle of the corridor. Its twin hangs under the hull hatch outside;
	# the cycle carries you from one to the other while the doors are shut.
	_seg["blocked"].append([z + 6.0, z + 11.0])
	var booth_in := _airlock_booth(root, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(KERB - 1.55, 0.0, z + 8.2)), "AirlockIn")
	# The hull outside: 45 m up, a broad white deck with ribs and antennae.
	var out := Node3D.new()
	out.name = "Exterior"
	base.add_child(out)
	var c := _g(Vector3(0, 0, z))
	var dirv := (_g(Vector3(0, 0, z - 1.0)) - c).normalized()
	out.global_position = c + Vector3.UP * 45.0
	out.look_at(out.global_position + dirv, Vector3.UP)
	var hull := Mat.flat(Color(0.9, 0.91, 0.93), 0.25, 0.1)
	var dark := Mat.flat(Color(0.1, 0.1, 0.12), 0.4, 0.6)
	# The deck, in pieces round a real opening for the airlock hatch (1.8 m
	# square at z = 20): you climb up out of it, so nothing may cover it.
	var hz := 20.0
	var ho := AIRLOCK_SHAFT * 0.5 + 0.1
	Props.box(out, Vector3(0, -0.5, (-23.0 + hz - ho) * 0.5), Vector3(16.0, 1.0, hz - ho + 23.0), hull, true)
	Props.box(out, Vector3(0, -0.5, (hz + ho + 23.0) * 0.5), Vector3(16.0, 1.0, 23.0 - hz - ho), hull, true)
	for sx in [-1.0, 1.0]:
		Props.box(out, Vector3(sx * (8.0 + ho) * 0.5, -0.5, hz), Vector3(8.0 - ho, 1.0, ho * 2.0), hull, true)
	for k in 8:
		if absf(-21.0 + k * 6.0 - hz) < 2.0:
			continue # no rib across the hatch
		Props.box(out, Vector3(0, 0.15, -21.0 + k * 6.0), Vector3(16.2, 0.3, 0.5), dark, true)
	for sx in [-1.0, 1.0]:
		Props.box(out, Vector3(sx * 7.6, 0.6, 0), Vector3(0.12, 1.2, 46.0), Mat.flat(Color(0.95, 0.6, 0.1), 0.5, 0.3), true) # handrails
		Props.box(out, Vector3(sx * 7.6, 0.1, 0), Vector3(0.6, 0.2, 46.0), dark, true)
	# The dorsal deck: a raised sensor housing at the bow, 4 m up a ladder,
	# with rails round its edge. The last breach is up there.
	Props.box(out, Vector3(0, 2.0, -15.5), Vector3(11.0, 4.0, 11.0), hull, true)
	Props.box(out, Vector3(0, 4.05, -15.5), Vector3(11.2, 0.1, 11.2), dark, false)
	for sx in [-1.0, 1.0]:
		Props.box(out, Vector3(sx * 5.4, 4.6, -15.5), Vector3(0.1, 1.0, 11.0), Mat.flat(Color(0.95, 0.6, 0.1), 0.5, 0.3), true)
	Props.box(out, Vector3(0, 4.6, -20.9), Vector3(11.0, 1.0, 0.1), Mat.flat(Color(0.95, 0.6, 0.1), 0.5, 0.3), true)
	for sx in [-1.0, 1.0]: # the front rail, with a gap at the ladder head
		Props.box(out, Vector3(sx * 3.2, 4.6, -10.1), Vector3(4.4, 1.0, 0.1), Mat.flat(Color(0.95, 0.6, 0.1), 0.5, 0.3), true)
	_ladder(out, Vector3(0, 0.0, -9.95), 4.1, 0.0)
	for k in 3: # antennae and a dish on the housing
		var ax := -4.0 + k * 4.0
		Props.box(out, Vector3(ax, 7.0, -19.0 + k * 1.0), Vector3(0.12, 6.0, 0.12), dark, false)
		Props.box(out, Vector3(ax, 10.0, -19.0 + k * 1.0), Vector3(0.25, 0.25, 0.25), Mat.emissive(Color(1, 0.2, 0.1), 4.0), false)
	var hatch_pos := Vector3(0, 0.0, hz)
	# The lock under the hatch: the corridor booth's twin, its floor
	# AIRLOCK_RISE below the deck so its shaft comes up through the hull.
	var booth_out := _airlock_booth(out, Transform3D(Basis.IDENTITY, hatch_pos - Vector3(0, AIRLOCK_RISE, 0)), "AirlockOut")
	var lid_pivot: Node3D = booth_out["lid"]
	var hatch_wheel: Node3D = booth_out["wheel"]
	var welds: Array = []
	var spots := [Vector3(-4.5, 0.05, 8.0), Vector3(4.0, 0.05, -4.0), Vector3(-2.0, 4.1, -14.0)]
	for i in spots.size():
		var holder := Node3D.new()
		out.add_child(holder)
		holder.position = spots[i]
		Props.box(holder, Vector3(0, 0.08, 0), Vector3(2.2, 0.16, 2.2), dark, false)
		var crack := Props.box(holder, Vector3(0, 0.18, 0), Vector3(1.4, 0.04, 0.18), Mat.emissive(Color(1.0, 0.45, 0.1), 5.0), false)
		crack.rotation.y = 0.6 * i
		var sp := CPUParticles3D.new() # venting atmosphere and sparks
		sp.amount = 30
		sp.lifetime = 1.0
		sp.direction = Vector3.UP
		sp.spread = 25.0
		sp.initial_velocity_min = 1.5
		sp.initial_velocity_max = 3.0
		sp.gravity = Vector3.ZERO
		var q := QuadMesh.new()
		q.size = Vector2(0.06, 0.06)
		var pm := StandardMaterial3D.new()
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		pm.albedo_color = Color(1.6, 0.9, 0.5)
		q.material = pm
		sp.mesh = q
		sp.position = Vector3(0, 0.25, 0)
		holder.add_child(sp)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.5, 0.2)
		light.light_energy = 2.0
		light.omni_range = 4.0
		light.position = Vector3(0, 0.6, 0)
		holder.add_child(light)
		var it := _interactable("EvaWeld%d" % i, Vector3.ZERO, "eva_weld", "Weld the breach shut", 3.5, false, {"index": i})
		it.reparent(holder)
		it.position = Vector3(0, 0.6, 0)
		welds.append({"node": it, "fx": sp, "crack": crack, "light": light})
	info["eva"] = {"harness": harness, "inside": inside, "outside": out.to_global(hatch_pos + Vector3(0, 0.3, -2.5)),
		"booth_in": booth_in, "booth_out": booth_out,
		"anchor": out.to_global(hatch_pos + Vector3(0, 1.0, 0)), "welds": welds, "exterior": out, "lid": lid_pivot, "hatch_wheel": hatch_wheel, "ladder": out.to_global(Vector3(0, 0, -9.6)), "at": float(e["at"]), "blockade": float(e["blockade"])}


## Kestrel airlock booth (two identical ones are built: in the corridor
## and under the hull hatch). Local frame: origin on the floor centre, the
## door in the +z wall, the ladder against the -z side of the shaft, the
## shaft rising through the ceiling to a hatch AIRLOCK_RISE above the floor
## (the hull deck, outside). Returns its parts for the cycle in level.gd.
const AIRLOCK_RISE := 3.4 # floor to the top of the shaft (the hull deck)
const AIRLOCK_SHAFT := 1.6 # inside width of the shaft
const AIRLOCK_ROOM := Vector3(2.4, 2.4, 2.6) # inside size of the chamber

func _airlock_booth(parent: Node3D, xf: Transform3D, node_name: String) -> Dictionary:
	var b := Node3D.new()
	b.name = node_name
	parent.add_child(b)
	b.transform = xf
	var wall := Mat.surface("corrugated_iron_02", 1.0, Color(0.62, 0.64, 0.67), 0.55, 0.5)
	var trim := Mat.flat(Color(0.16, 0.17, 0.19), 0.45, 0.7)
	var hazard := Mat.flat(Color(0.95, 0.6, 0.1), 0.5, 0.3)
	var hw := AIRLOCK_ROOM.x * 0.5
	var hd := AIRLOCK_ROOM.z * 0.5
	var h := AIRLOCK_ROOM.y
	var t := 0.15
	var s2 := AIRLOCK_SHAFT * 0.5
	# Floor (grating look), the side and back walls, the door wall in two
	# parts round a 1.2 x 2.1 m doorway, and the ceiling round the shaft.
	Props.box(b, Vector3(0, -0.05, 0), Vector3(AIRLOCK_ROOM.x + t * 2.0, 0.1, AIRLOCK_ROOM.z + t * 2.0), Mat.surface("corrugated_iron_02", 2.0, Color(0.3, 0.31, 0.33), 0.6, 0.7), true)
	for sx in [-1.0, 1.0]:
		Props.box(b, Vector3(sx * (hw + t * 0.5), h * 0.5, 0), Vector3(t, h, AIRLOCK_ROOM.z + t * 2.0), wall, true)
	Props.box(b, Vector3(0, h * 0.5, -hd - t * 0.5), Vector3(AIRLOCK_ROOM.x, h, t), wall, true)
	for sx in [-1.0, 1.0]:
		Props.box(b, Vector3(sx * (0.6 + (hw - 0.6) * 0.5), h * 0.5, hd + t * 0.5), Vector3(hw - 0.6, h, t), wall, true)
	Props.box(b, Vector3(0, 2.1 + (h - 2.1) * 0.5, hd + t * 0.5), Vector3(1.2, h - 2.1, t), wall, true)
	Props.box(b, Vector3(0, h - 0.02, (-hd + -s2 - 0.1) * 0.5), Vector3(AIRLOCK_ROOM.x + t * 2.0, 0.1, hd - s2 - 0.1), wall, true)
	Props.box(b, Vector3(0, h - 0.02, (hd + s2 + 0.1) * 0.5), Vector3(AIRLOCK_ROOM.x + t * 2.0, 0.1, hd - s2 - 0.1), wall, true)
	for sx in [-1.0, 1.0]:
		Props.box(b, Vector3(sx * (s2 + 0.1 + (hw + t - s2 - 0.1) * 0.5), h - 0.02, 0), Vector3(hw + t - s2 - 0.1, 0.1, AIRLOCK_SHAFT + 0.2), wall, true)
	# The shaft up to the hatch, and the coaming ring round it (outside it
	# stands on the hull deck).
	var sh := AIRLOCK_RISE - h
	for sx in [-1.0, 1.0]:
		Props.box(b, Vector3(sx * (s2 + 0.05), h + sh * 0.5, 0), Vector3(0.1, sh, AIRLOCK_SHAFT + 0.2), trim, true)
		Props.box(b, Vector3(0, h + sh * 0.5, sx * (s2 + 0.05)), Vector3(AIRLOCK_SHAFT, sh, 0.1), trim, true)
		Props.box(b, Vector3(sx * (s2 + 0.1), AIRLOCK_RISE + 0.15, 0), Vector3(0.2, 0.3, AIRLOCK_SHAFT + 0.4), trim, true)
		Props.box(b, Vector3(0, AIRLOCK_RISE + 0.15, sx * (s2 + 0.1)), Vector3(AIRLOCK_SHAFT, 0.3, 0.2), trim, true)
	for sx in [-1.0, 1.0]: # hazard stripes on the coaming top
		Props.box(b, Vector3(0, AIRLOCK_RISE + 0.305, sx * (s2 + 0.1)), Vector3(AIRLOCK_SHAFT + 0.4, 0.01, 0.08), hazard, false)
	_ladder(b, Vector3(0, 0, -s2 + 0.08), AIRLOCK_RISE + 0.3, 0.0)
	# The hatch: a lid hinged on the +z side of the coaming, and a hand-wheel
	# on its underside you see from below (it spins when it unlocks).
	var lid_pivot := Node3D.new()
	lid_pivot.name = "LidPivot"
	b.add_child(lid_pivot)
	lid_pivot.position = Vector3(0, AIRLOCK_RISE + 0.34, s2 + 0.2)
	Props.box(lid_pivot, Vector3(0, 0, -s2 - 0.2), Vector3(AIRLOCK_SHAFT + 0.4, 0.08, AIRLOCK_SHAFT + 0.4), Mat.flat(Color(0.9, 0.91, 0.93), 0.3, 0.2), true)
	Props.box(lid_pivot, Vector3(0, 0.045, -s2 - 0.2), Vector3(0.9, 0.01, 0.1), hazard, false)
	var wheel := Node3D.new()
	wheel.name = "HatchWheel"
	lid_pivot.add_child(wheel)
	wheel.position = Vector3(0, -0.12, -s2 - 0.2)
	var wheel_mat := Mat.flat(Color(0.85, 0.12, 0.08), 0.4, 0.6)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.3
	tm.outer_radius = 0.36
	tm.rings = 24
	rim.mesh = tm
	rim.material_override = wheel_mat
	wheel.add_child(rim)
	for k in 3:
		var spoke := Props.box(wheel, Vector3.ZERO, Vector3(0.66, 0.035, 0.035), wheel_mat, false)
		spoke.rotation.y = k * PI / 3.0
	Props.cylinder(wheel, Vector3(0, 0.05, 0), 0.05, 0.1, wheel_mat)
	# The inner door: a slab that slides sideways over the outside of the
	# door wall. Closed to start with.
	var door := Props.box(b, Vector3(0, 1.05, hd + t + 0.06), Vector3(1.4, 2.2, 0.1), Mat.surface("corrugated_iron_02", 1.0, Color(0.5, 0.52, 0.55), 0.5, 0.6), true)
	door.name = "Door"
	Props.box(door, Vector3(0, 0.25, 0.06), Vector3(0.5, 0.35, 0.02), Mat.flat(Color(0.05, 0.07, 0.08), 0.1, 0.2), false) # window
	Props.box(door, Vector3(0, -0.9, 0.06), Vector3(1.3, 0.12, 0.02), hazard, false)
	Props.box(door, Vector3(0, 0.25, -0.06), Vector3(0.5, 0.35, 0.02), Mat.flat(Color(0.05, 0.07, 0.08), 0.1, 0.2), false)
	# Light strips along the ceiling edges (they turn red while it cycles),
	# the lamp, a handrail, and the pressure panel by the ladder.
	var strips: Array = []
	for sx in [-1.0, 1.0]:
		var st := Props.box(b, Vector3(sx * (hw - 0.05), h - 0.12, 0), Vector3(0.06, 0.06, AIRLOCK_ROOM.z - 0.3), Mat.emissive(Color(0.85, 0.92, 1.0), 2.5), false)
		strips.append(st)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(0.85, 0.92, 1.0)
	lamp.light_energy = 1.3
	lamp.omni_range = 4.5
	lamp.shadow_enabled = false
	lamp.position = Vector3(0, h - 0.4, 0.4)
	b.add_child(lamp)
	for sx in [-1.0, 1.0]:
		Props.box(b, Vector3(sx * (hw - 0.06), 1.05, 0), Vector3(0.05, 0.05, AIRLOCK_ROOM.z - 0.6), trim, false)
	Props.box(b, Vector3(-hw + 0.03, 1.55, -0.6), Vector3(0.04, 0.5, 0.7), Mat.flat(Color(0.03, 0.04, 0.05), 0.2, 0.3), false)
	var panel := Label3D.new()
	panel.font = preload("res://assets/fonts/Oswald.ttf")
	panel.font_size = 40
	panel.pixel_size = 0.004
	panel.modulate = Color(0.4, 0.95, 1.0)
	panel.outline_size = 0
	panel.text = "AIRLOCK\n101.3 kPa"
	panel.position = Vector3(-hw + 0.06, 1.58, -0.6)
	panel.rotation.y = PI * 0.5
	b.add_child(panel)
	# Vents in the floor corners: frost mist when the air is pumped out.
	var mist := CPUParticles3D.new()
	mist.emitting = false
	mist.amount = 40
	mist.lifetime = 1.6
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist.emission_box_extents = Vector3(hw - 0.2, 0.05, hd - 0.2)
	mist.direction = Vector3.UP
	mist.spread = 30.0
	mist.initial_velocity_min = 0.6
	mist.initial_velocity_max = 1.4
	mist.gravity = Vector3(0, 0.2, 0)
	mist.scale_amount_min = 1.0
	mist.scale_amount_max = 2.5
	var mq := QuadMesh.new()
	mq.size = Vector2(0.35, 0.35)
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.albedo_texture = Mat.radial_texture(1.0)
	mm.albedo_color = Color(0.8, 0.9, 1.0, 0.18)
	mq.material = mm
	mist.mesh = mq
	mist.position = Vector3(0, 0.1, 0)
	b.add_child(mist)
	for p in [Vector3(-hw + 0.3, 0.005, hd - 0.3), Vector3(hw - 0.3, 0.005, -hd + 0.3)]:
		Props.box(b, p, Vector3(0.4, 0.01, 0.4), trim, false) # vent grilles
	return {"node": b, "door": door, "lid": lid_pivot, "wheel": wheel, "strips": strips, "lamp": lamp, "panel": panel, "mist": mist}


## Holdout chapter: a steel security shutter across the street. It rolls up
## when the last wave is beaten.
func _shutter(z: float) -> Node3D:
	var steel := Mat.surface("corrugated_iron_02", 1.5, Color(0.45, 0.45, 0.47), 0.6, 0.7)
	var node := Props.box(root, Vector3(0, 3.0, z), Vector3(half_width * 2.0 + 0.4, 6.0, 0.4), steel, true)
	node.name = "Shutter"
	var hazard := Mat.flat(Color(0.85, 0.65, 0.1), 0.6)
	for i in 8: # yellow hazard stripes along the bottom
		var stripe := Props.box(node, Vector3(-half_width + 1.2 + i * 2.4, -2.6, 0.22), Vector3(1.0, 0.5, 0.04), hazard, false)
		stripe.rotation.z = 0.6
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.6, 0.1)
	lamp.light_energy = 2.5
	lamp.omni_range = 10.0
	lamp.position = Vector3(0, 3.4, 1.0)
	lamp.set_script(preload("res://scripts/fx/flicker.gd"))
	node.add_child(lamp)
	return node


## A white ambulance with a red stripe and a flashing light bar.
func _ambulance(pos: Vector3, yaw: float) -> void:
	var car := Props.car(root, pos, yaw, Color(0.88, 0.88, 0.86), false)
	var red := Mat.emissive(Color(1.0, 0.1, 0.08), 4.0)
	var blue := Mat.emissive(Color(0.2, 0.35, 1.0), 4.0)
	Props.box(car, Vector3(0, 0.9, 0.6), Vector3(1.75, 1.1, 2.6), Mat.paint(Color(0.88, 0.88, 0.86)), false) # box body
	Props.box(car, Vector3(0, 0.6, 0.6), Vector3(1.78, 0.18, 2.62), Mat.paint(Color(0.7, 0.08, 0.06)), false) # stripe
	Props.box(car, Vector3(-0.4, 1.5, 0.0), Vector3(0.5, 0.12, 0.25), red, false)
	Props.box(car, Vector3(0.4, 1.5, 0.0), Vector3(0.5, 0.12, 0.25), blue, false)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.15, 0.1) if rng.randf() < 0.5 else Color(0.25, 0.35, 1.0)
	l.light_energy = 2.0
	l.omni_range = 7.0
	l.position = Vector3(0, 1.8, 0)
	var flick := preload("res://scripts/fx/flicker.gd")
	l.set_script(flick)
	l.set("mode", "faulty")
	car.add_child(l)


## Mercy General's stairwell tower at the end of the hospital chapter.
##
##   F = the tower's front face (local z). The street side has a door into a
##   small lobby; behind it a stairwell shaft climbs 12 m to the roof in four
##   switchback flights (each 3 m up over a 5 m run, about 31 degrees, which
##   both players and the enemy navigation can walk). Two lanes sit side by
##   side (A at x < 0, B at x > 0) with landings joining them at each end:
##
##     y=0  lobby -> flight 1 (lane A, going away) -> far landing  y=3
##     y=3  -> flight 2 (lane B, coming back)      -> near landing y=6
##     y=6  -> flight 3 (lane A, going away)       -> far landing  y=9
##     y=9  -> flight 4 (lane B, coming back)      -> out onto the roof at y=12
##
##   The roof has a helipad with the evac helicopter (level.gd spawns it at
##   info["heli_pad"]).
func _hospital_tower() -> void:
	var F: float = -float(_seg["len"]) - 0.5
	var pad := _stair_tower(F, Color(0.8, 0.82, 0.84))
	_sign("CALDER ST. CLINIC", Vector3(0, 8.5, F + 0.2), 0.0, Color(0.4, 0.9, 1.0))
	info["heli_pad"] = pad
	info["tower_door"] = root.transform * Vector3(0, 1.4, F) # where the waymarker points before the climb
	info["heli_yaw"] = root.rotation.y + PI / 2.0 # parked sideways so the tail clears the parapet


## The Halvorsen tower at the end of downtown: a glass corporate skyscraper.
## Its emergency stairwell climbs eight flights (24 m) to a setback terrace
## where the beacon is: the chapter ends up there instead of in a shelter. The
## glass body of the tower keeps rising behind the terrace.
## Lights Out ends in the Halvorsen field office: five storeys you fight up
## through. The building is planned so nothing snags:
##   * a central stair core, clear of every wall: two lanes either side of a
##     spine, 10 m flights rising 2 m each (11 degrees), a half-landing at the
##     back, and rails round every opening; you arrive at the front end of the
##     core on each floor and turn straight into the next flight up;
##   * an outside fire escape on the back wall (the same switchback, two lanes)
##     with a door into every floor, so a horde can run up from the street;
##   * smashed-out windows on both side walls of every upper floor: during a
##     horde, infected climb the facade and come in through them
##     (info["office_windows"], used by level.gd / zombie.gd).
## The shelter and beacon are on the top floor.
func _office_floors() -> void:
	var F: float = -float(_seg["len"]) - 0.5
	var W := 10.0 # half width
	var D := 20.0 # depth
	var FH := 4.0 # floor height
	var FLOORS := 5
	var z0 := F
	var z1 := F - D
	var zc := (z0 + z1) * 0.5
	var R := 5.0 # half length of a core flight
	var LD := 2.4 # depth of the half-landing at the back of the core
	var CX := 3.6 # half width of the core
	var shell := Mat.surface("plastered_wall_04", 4.0, Color(0.32, 0.34, 0.38))
	var carpet := Mat.surface("concrete_pavement", 2.0, Color(0.25, 0.27, 0.32))
	var desk_mat := Mat.surface("weathered_planks", 1.0, Color(0.45, 0.33, 0.22))
	var part_mat := Mat.flat(Color(0.35, 0.38, 0.42), 0.8, 0.0)
	var glass_lit := Mat.emissive(Color(0.75, 0.85, 1.0), 0.8)
	var ceiling_light := Mat.emissive(Color(0.9, 0.95, 1.0), 3.0)
	var steel := Mat.surface("rusty_metal_02", 1.0, Color(0.42, 0.4, 0.38), 0.8, 0.7)
	var rail_mat := Mat.flat(Color(0.75, 0.6, 0.15), 0.4, 0.8)
	var H := FH * FLOORS + 1.0
	# Ground apron round the sides and back (the fire escape and the climbers stand on it).
	Props.box(root, Vector3(0, -0.15, (z0 + z1 - 5.0) * 0.5), Vector3(W * 2.0 + 8.0, 0.3, D + 5.0), Mat.surface("concrete_pavement", 4.0, Color(0.4, 0.4, 0.42)), true)
	# Front wall with the entrance.
	Props.box(root, Vector3(-(W + 1.5) * 0.5 - 0.75, H * 0.5, z0), Vector3(W - 1.5, H, WALL), shell, true)
	Props.box(root, Vector3((W + 1.5) * 0.5 + 0.75, H * 0.5, z0), Vector3(W - 1.5, H, WALL), shell, true)
	Props.box(root, Vector3(0, 2.6 + (H - 2.6) * 0.5, z0), Vector3(3.0, H - 2.6, WALL), shell, true)
	# Back wall with a fire-escape door on every floor (x -8..-6).
	Props.box(root, Vector3((-6.0 + W) * 0.5, H * 0.5, z1), Vector3(W + 6.0, H, WALL), shell, true)
	Props.box(root, Vector3((-W - 8.0) * 0.5, H * 0.5, z1), Vector3(W - 8.0, H, WALL), shell, true)
	for fl in FLOORS:
		var y0: float = fl * FH
		Props.box(root, Vector3(-7.0, y0 + 2.6 + (FH - 2.6) * 0.5, z1), Vector3(2.0, FH - 2.6, WALL), shell, true)
	Props.box(root, Vector3(-7.0, FLOORS * FH + 0.5, z1), Vector3(2.0, 1.0, WALL), shell, true)
	# Side walls with two smashed windows per upper floor (z = zc + 2 and zc - 6).
	var win_z := [zc + 2.0, zc - 6.0]
	if not info.has("office_windows"):
		info["office_windows"] = []
	for side in [-1.0, 1.0]:
		var x: float = side * W
		for fl in FLOORS:
			var y0: float = fl * FH
			if fl == 0:
				Props.box(root, Vector3(x, FH * 0.5, zc), Vector3(WALL, FH, D), shell, true)
				continue
			# Solid strips between and around the openings, plus the lintel above.
			var edges := [z1, win_z[1] - 1.2, win_z[1] + 1.2, win_z[0] - 1.2, win_z[0] + 1.2, z0]
			for k in [0, 2, 4]:
				var za: float = edges[k]
				var zb: float = edges[k + 1]
				Props.box(root, Vector3(x, y0 + FH * 0.5, (za + zb) * 0.5), Vector3(WALL, FH, zb - za), shell, true)
			for wz in win_z:
				Props.box(root, Vector3(x, y0 + 2.6 + (FH - 2.6) * 0.5, wz), Vector3(WALL, FH - 2.6, 2.4), shell, true)
				# Broken glass teeth round the frame (no collision).
				for t in 4:
					Props.box(root, Vector3(x + side * 0.02, y0 + 2.45, wz - 0.9 + t * 0.6), Vector3(0.03, 0.3 + rng.randf() * 0.25, 0.2), Mat.flat(Color(0.5, 0.65, 0.75), 0.1, 0.6), false)
				# Climb target: local +z points out of the wall, so zombie.gd's
				# climb runs in to 0.95 m, scales up to the sill, lands 1.6 m inside.
				var xf := root.global_transform if root.is_inside_tree() else root.transform
				var basis := Basis(Vector3(0, 0, -side), Vector3.UP, Vector3(side, 0, 0))
				var wi: int = info["office_windows"].size()
				info["office_windows"].append({"xf": xf * Transform3D(basis, Vector3(x, 0.0, wz)), "h": y0, "floor": fl})
				# Board it up from inside (hold E): climbers have to smash through first.
				_interactable("WinBoard%d" % wi, Vector3(x - side * 0.7, y0 + 1.2, wz), "board_window",
					"Board up the window (hold)", 1.2, false, {"win": wi})
	Props.box(root, Vector3(-W, FLOORS * FH + 0.5, zc), Vector3(WALL, 1.0, D), shell, true)
	Props.box(root, Vector3(W, FLOORS * FH + 0.5, zc), Vector3(WALL, 1.0, D), shell, true)
	# Rows of lit and dead windows on the front.
	for fl in FLOORS:
		for k in 8:
			var wx := -W + 1.25 + k * 2.5
			if absf(wx) < 2.0 and fl == 0:
				continue
			Props.box(root, Vector3(wx, fl * FH + 2.2, z0 + 0.17), Vector3(1.4, 1.2, 0.03), glass_lit if rng.randf() < 0.3 else Mat.flat(Color(0.03, 0.04, 0.05), 0.1, 0.8), false)
	_sign("HALVORSEN  FIELD OFFICE", Vector3(0, 3.2, z0 + 0.2), PI, Color(0.35, 0.95, 1.0))
	# Floor slabs, each with the core opening (x -CX..CX, z zc-R-LD..zc+R); a solid roof.
	var hz0 := zc - R - LD
	var hz1 := zc + R
	for fl in range(1, FLOORS + 1):
		var y: float = fl * FH
		if fl == FLOORS:
			Props.box(root, Vector3(0, y - 0.15, zc), Vector3(W * 2.0, 0.3, D), carpet, true)
			continue
		Props.box(root, Vector3(0, y - 0.15, (z1 + hz0) * 0.5), Vector3(W * 2.0, 0.3, hz0 - z1), carpet, true)
		Props.box(root, Vector3(0, y - 0.15, (hz1 + z0) * 0.5), Vector3(W * 2.0, 0.3, z0 - hz1), carpet, true)
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * (CX + W) * 0.5, y - 0.15, (hz0 + hz1) * 0.5), Vector3(W - CX, 0.3, hz1 - hz0), carpet, true)
		# Rails round the opening: both long sides and the back; the front edge
		# stays open (that's where you step off one flight and onto the next).
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * CX, y + 0.5, (hz0 + hz1) * 0.5), Vector3(0.08, 1.0, hz1 - hz0), rail_mat, true)
		Props.box(root, Vector3(0, y + 0.5, hz0), Vector3(CX * 2.0, 1.0, 0.08), rail_mat, true)
	Props.box(root, Vector3(0, 0.01, zc), Vector3(W * 2.0, 0.04, D), carpet, false)
	# The stair core: per floor, lane L (x < 0) climbs toward the back to the
	# half-landing, lane R (x > 0) climbs back to the front onto the next floor.
	# A spine wall between the lanes along the flights.
	for fl in FLOORS - 1:
		var y0: float = fl * FH
		_flight(Vector3(-1.85, y0, zc + R), Vector3(0, 0, -1), FH * 0.5, R * 2.0, 3.4)
		_flight(Vector3(1.85, y0 + FH * 0.5, zc - R), Vector3(0, 0, 1), FH * 0.5, R * 2.0, 3.4)
		Props.box(root, Vector3(0, y0 + FH * 0.5 - 0.15, zc - R - LD * 0.5), Vector3(CX * 2.0, 0.3, LD), carpet, true) # half-landing
		Props.box(root, Vector3(0, y0 + FH * 0.5 + 0.5, zc - R - LD + 0.04), Vector3(CX * 2.0, 1.0, 0.08), rail_mat, true)
	Props.box(root, Vector3(0, FLOORS * FH * 0.5, zc), Vector3(0.2, FLOORS * FH, R * 2.0), shell, true) # the spine
	for fl in FLOORS - 1:
		_sign("STAIRS  UP  %d" % (fl + 1), Vector3(-1.85, fl * FH + 2.6, zc + R + 0.2), 0.0, Color(0.3, 1.0, 0.5))
	info["office_entry"] = _g(Vector3(0, 0.2, z0 - 3.0))
	info["office_box"] = (root.global_transform if root.is_inside_tree() else root.transform) * AABB(Vector3(-W, -0.5, z1), Vector3(W * 2.0, FLOORS * FH + 1.0, D))
	# The fire escape: a two-lane steel switchback on the back wall, 2 m per
	# flight over 11.6 m, landings at x = -7 (doors) and x = +7 (half-landings).
	var ez_a := z1 - 1.0 # lane A, against the wall
	var ez_b := z1 - 2.8 # lane B, outside
	for fl in FLOORS - 1:
		var y0: float = fl * FH
		_flight(Vector3(-5.8, y0, ez_a), Vector3(1, 0, 0), FH * 0.5, 11.6, 1.7, steel)
		_flight(Vector3(5.8, y0 + FH * 0.5, ez_b), Vector3(-1, 0, 0), FH * 0.5, 11.6, 1.7, steel)
		Props.box(root, Vector3(7.0, y0 + FH * 0.5 - 0.1, z1 - 1.9), Vector3(2.4, 0.2, 3.6), steel, true)
		Props.box(root, Vector3(8.15, y0 + FH * 0.5 + 0.5, z1 - 1.9), Vector3(0.06, 1.0, 3.6), rail_mat, true)
		Props.box(root, Vector3(-7.0, y0 + FH - 0.1, z1 - 1.9), Vector3(2.4, 0.2, 3.6), steel, true)
		Props.box(root, Vector3(-8.15, y0 + FH + 0.5, z1 - 1.9), Vector3(0.06, 1.0, 3.6), rail_mat, true)
		Props.box(root, Vector3(0, y0 + FH * 0.5 + 0.5, z1 - 3.68), Vector3(11.6, 1.0, 0.06), rail_mat, true) # outer rail
	# Office lighting: rows of fluorescent panels on every floor (a few flicker).
	var flick := preload("res://scripts/fx/flicker.gd")
	for fl in FLOORS:
		for k in [-1.0, 1.0]:
			for r in 2:
				var lp := Vector3(k * 7.0, fl * FH + FH - 0.35, zc + 5.0 - r * 10.0)
				Props.box(root, lp, Vector3(1.6, 0.06, 0.5), ceiling_light, false)
				var l := OmniLight3D.new()
				l.light_color = Color(0.88, 0.94, 1.0)
				l.light_energy = 2.4
				l.omni_range = 10.0
				l.position = lp + Vector3.DOWN * 0.3
				if rng.randf() < 0.15:
					l.set_script(flick)
				root.add_child(l)
		var cl := OmniLight3D.new() # the stair core is always lit
		cl.light_color = Color(1.0, 0.85, 0.6)
		cl.light_energy = 1.8
		cl.omni_range = 9.0
		cl.position = Vector3(0, fl * FH + 3.0, zc)
		root.add_child(cl)
	# Cubicles either side of the core, leaving a 1.4 m aisle round it, a
	# clear lane to each window and the back door.
	for fl in FLOORS:
		var y: float = fl * FH
		for side in [-1.0, 1.0]:
			for row in 4:
				var rz := z0 - 3.5 - row * 4.0
				var near_win := false
				for wz in win_z:
					if absf(rz - wz) < 2.2:
						near_win = true
				if near_win or (side < 0 and rz < z1 + 3.5) or rng.randf() < 0.2:
					continue
				var rx: float = side * 7.4
				Props.box(root, Vector3(rx, y + 0.65, rz), Vector3(3.2, 1.3, 0.08), part_mat, true)
				Props.box(root, Vector3(rx - side * 1.6, y + 0.65, rz + 0.8), Vector3(0.08, 1.3, 1.6), part_mat, true)
				Props.box(root, Vector3(rx + side * 0.3, y + 0.38, rz + 0.7), Vector3(1.6, 0.06, 0.8), desk_mat, true)
		info["spawn_points"].append(_g(Vector3(-7.0, y + 0.2, z1 + 2.0)))
		info["spawn_points"].append(_g(Vector3(7.0, y + 0.2, z0 - 2.0)))
		if not info.has("office_spawns"):
			info["office_spawns"] = []
		for k2 in 4:
			info["office_spawns"].append(_g(Vector3((-1.0 if k2 % 2 == 0 else 1.0) * 5.2, y + 0.2, zc + 6.0 - (k2 / 2) * 12.0)))
	# Top floor: the shelter (end zone) and the beacon, back right.
	var top := FH * (FLOORS - 1)
	info["end_zone"] = root.transform * AABB(Vector3(4.0, top - 1.0, z1 + 0.5), Vector3(5.5, 4.0, 8.0))
	var bp := Vector3(7.5, top, z1 + 2.5)
	Props.cylinder(root, bp + Vector3(0, 0.6, 0), 0.08, 1.2, steel)
	var head_mat := Mat.emissive(Color(1.0, 0.15, 0.08), 0.2).duplicate() as StandardMaterial3D
	var head := Props.box(root, bp + Vector3(0, 1.3, 0), Vector3(0.35, 0.3, 0.35), head_mat, false)
	var it := _interactable("Beacon", bp + Vector3(0, 1.0, 0), "beacon", "Light the beacon (everyone must be on the top floor)", 1.5)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.2, 0.1)
	light.light_energy = 0.0
	light.omni_range = 14.0
	light.position = bp + Vector3(0, 1.6, 0)
	root.add_child(light)
	info["beacon"] = {"node": it, "head": head, "mat": head_mat, "light": light}
	var ammo := _interactable("Ammo1", Vector3(5.0, top, z1 + 1.0), "ammo", "Refill ammo", 0.0, true)
	Props.item_visual(ammo, "ammo")


## One straight flight of stairs from `start` (bottom centre) along the
## horizontal `dir`: solid visible steps over a smooth hidden ramp (so feet and
## the navmesh see a slope, not a staircase), glowing nosings and handrails.
func _flight(start: Vector3, dir: Vector3, rise: float, run: float, w: float, mat: Material = null) -> void:
	var pivot := Node3D.new()
	pivot.position = start
	pivot.rotation.y = atan2(-dir.z, dir.x) # local +x = dir
	root.add_child(pivot)
	var stair: Material = mat if mat else Mat.surface("concrete_pavement", 1.5, Color(0.62, 0.62, 0.6))
	var nosing := Mat.emissive(Color(1.0, 0.75, 0.3), 1.2)
	var rail := Mat.flat(Color(0.75, 0.6, 0.15), 0.4, 0.8)
	var steps := maxi(6, int(round(rise / 0.18)))
	var sh := rise / steps
	var sr := run / steps
	for i in steps:
		var sx := (i + 0.5) * sr
		var top := (i + 1) * sh
		Props.box(pivot, Vector3(sx, top * 0.5, 0), Vector3(sr + 0.02, top, w), stair, false)
		Props.box(pivot, Vector3(sx + sr * 0.45, top + 0.005, 0), Vector3(0.05, 0.02, w - 0.2), nosing, false)
	var slope := sqrt(run * run + rise * rise)
	var ramp := Props.box(pivot, Vector3(run * 0.5, rise * 0.5 - 0.05 * run / slope, 0), Vector3(slope + 0.3, 0.1, w), null, true)
	ramp.rotation.z = atan2(rise, run)
	for ch in ramp.get_children():
		if ch is MeshInstance3D:
			ch.visible = false
	for sz in [-1.0, 1.0]:
		var r := Props.box(pivot, Vector3(run * 0.5, rise * 0.5 + 0.95, sz * (w * 0.5 - 0.05)), Vector3(slope, 0.06, 0.06), rail, false)
		r.rotation.z = atan2(rise, run)
		# Invisible guard under the handrail: you can't step off the side of a flight.
		var g := Props.box(pivot, Vector3(run * 0.5, rise * 0.5 + 0.55, sz * (w * 0.5 - 0.03)), Vector3(slope, 1.0, 0.06), null, true)
		g.rotation.z = atan2(rise, run)
		for gc in g.get_children():
			if gc is MeshInstance3D:
				gc.visible = false


## A clear flight of office stairs: 16 solid steps (a smooth ramp underneath
## for walking), handrails, glowing step edges, a lit "STAIRS UP" sign.
func _office_stairs(start: Vector3, dir: float, h: float, run: float = 7.6) -> void:
	var steps := 16
	var w := 3.0
	var stair := Mat.surface("concrete_pavement", 1.5, Color(0.62, 0.62, 0.6))
	var nosing := Mat.emissive(Color(1.0, 0.75, 0.3), 1.2)
	var rail := Mat.flat(Color(0.75, 0.6, 0.15), 0.4, 0.8)
	var sh := h / steps
	var sr := run / steps
	for i in steps:
		var sx := start.x + dir * (i + 0.5) * sr
		var top := start.y + (i + 1) * sh
		Props.box(root, Vector3(sx, (start.y + top) * 0.5, start.z), Vector3(sr + 0.02, top - start.y, w), stair, false)
		Props.box(root, Vector3(sx + dir * sr * 0.45, top + 0.005, start.z), Vector3(0.05, 0.02, w - 0.2), nosing, false)
	var slope := sqrt(run * run + h * h)
	var ramp := Props.box(root, Vector3(start.x + dir * run * 0.5, start.y + h * 0.5 - 0.05 * run / slope, start.z), Vector3(slope + 0.3, 0.1, w), null, true)
	ramp.rotation.z = atan2(h, run) * dir
	for ch in ramp.get_children():
		if ch is MeshInstance3D:
			ch.visible = false
	for side in [-1.0, 1.0]:
		var r := Props.box(root, Vector3(start.x + dir * run * 0.5, start.y + h * 0.5 + 0.95, start.z + side * (w * 0.5 - 0.05)), Vector3(slope, 0.06, 0.06), rail, false)
		r.rotation.z = atan2(h, run) * dir
		var g := Props.box(root, Vector3(start.x + dir * run * 0.5, start.y + h * 0.5 + 0.55, start.z + side * (w * 0.5 - 0.03)), Vector3(slope, 1.0, 0.06), null, true)
		g.rotation.z = atan2(h, run) * dir
		for gc in g.get_children():
			if gc is MeshInstance3D:
				gc.visible = false
	_sign("STAIRS  UP", start + Vector3(-dir * 0.6, 2.4, 0), PI * 0.5 * dir, Color(0.3, 1.0, 0.5))
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.85, 0.6)
	l.light_energy = 1.8
	l.omni_range = 7.0
	l.position = start + Vector3(dir * run * 0.5, h * 0.5 + 2.0, 0)
	root.add_child(l)


func _office_tower() -> void:
	var F: float = -float(_seg["len"]) - 0.5
	var H := 24.0
	var hw := half_width + 1.0
	var pad := _stair_tower(F, Color(0.2, 0.23, 0.27), false, 8, false)
	# Glass curtain wall: dark glass panels with lit and dead office windows.
	var glass := Mat.flat(Color(0.04, 0.06, 0.08), 0.08, 0.85)
	var lit := Mat.emissive(Color(0.75, 0.85, 1.0), 1.4)
	var warm := Mat.emissive(Color(1.0, 0.8, 0.5), 1.2)
	var frame := Mat.flat(Color(0.12, 0.13, 0.15), 0.3, 0.9)
	for side in [-1.0, 1.0]:
		Props.box(root, Vector3(side * (hw + 0.05), H * 0.5, F - 8.0), Vector3(0.1, H, 16.0), glass, false)
	Props.box(root, Vector3(-(hw + 3.2) * 0.5 - 0.8, H * 0.5, F + 0.02), Vector3(hw - 3.2 - 1.6, H, 0.06), glass, false)
	Props.box(root, Vector3((hw + 3.2) * 0.5 + 0.8, H * 0.5, F + 0.02), Vector3(hw - 3.2 - 1.6, H, 0.06), glass, false)
	for fl in 8:
		var y := fl * 3.0 + 1.6
		Props.box(root, Vector3(0, fl * 3.0 + 0.05, F + 0.06), Vector3(hw * 2.0, 0.12, 0.08), frame, false) # floor bands
		for k in 10:
			var x := -hw + 1.2 + k * (hw * 2.0 - 2.4) / 9.0
			if absf(x) < 2.0 or rng.randf() < 0.5:
				continue
			Props.box(root, Vector3(x, y, F + 0.07), Vector3(1.0, 1.4, 0.02), lit if rng.randf() < 0.7 else warm, false)
	# The tower body keeps going up behind the terrace (visual only).
	var body_d := 12.0
	Props.box(root, Vector3(0, H + 30.0, F - 16.0 - body_d * 0.5), Vector3(hw * 2.0, 60.0, body_d), glass, false)
	for fl in 18:
		for k in 8:
			if rng.randf() < 0.55:
				continue
			var x := -hw + 1.5 + k * (hw * 2.0 - 3.0) / 7.0
			Props.box(root, Vector3(x, H + 1.6 + fl * 3.2, F - 15.95), Vector3(1.2, 1.5, 0.02), lit if rng.randf() < 0.6 else warm, false)
	_sign("HALVORSEN", Vector3(0, H + 4.0, F - 15.9), 0.0, Color(0.4, 0.9, 1.0))
	_sign("HALVORSEN BIOSYSTEMS", Vector3(0, 4.2, F + 0.2), 0.0, Color(0.9, 0.95, 1.0))
	var red_tip := OmniLight3D.new() # aircraft warning light at the top
	red_tip.light_color = Color(1.0, 0.1, 0.05)
	red_tip.light_energy = 6.0
	red_tip.omni_range = 30.0
	red_tip.position = Vector3(0, H + 61.0, F - 22.0)
	red_tip.set_script(preload("res://scripts/fx/flicker.gd"))
	root.add_child(red_tip)
	# The beacon on the terrace, and the end zone all over it.
	var bp := root.transform.affine_inverse() * pad
	info["end_zone"] = root.transform * AABB(Vector3(-hw + 0.5, H - 0.5, F - 15.5), Vector3(hw * 2.0 - 1.0, 4.0, 15.0))
	var metal := Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.3, 0.3), 0.8, 0.7)
	Props.cylinder(root, bp + Vector3(0, 0.6, 0), 0.08, 1.2, metal)
	var head_mat := Mat.emissive(Color(1.0, 0.15, 0.08), 0.2).duplicate() as StandardMaterial3D
	var head := Props.box(root, bp + Vector3(0, 1.3, 0), Vector3(0.35, 0.3, 0.35), head_mat, false)
	var it := _interactable("Beacon", bp + Vector3(0, 1.0, 0), "beacon", "Light the beacon (everyone must be on the roof)", 1.5)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.2, 0.1)
	light.light_energy = 0.0
	light.omni_range = 18.0
	light.position = bp + Vector3(0, 1.6, 0)
	root.add_child(light)
	info["beacon"] = {"node": it, "head": head, "mat": head_mat, "light": light}
	info["tower_door"] = root.transform * Vector3(0, 1.4, F)


## A stairwell tower with a helipad on the roof; returns the pad's world position.
## The roof is added to info["safe_zones"]: enemies never target anyone up
## there (see level.is_safe). door = true (Mercy General) closes the bottom of
## the last flight with a door, so the infected wandering the stairwell below
## can't reach the roof until the survivors open it.
func _stair_tower(F: float, tint: Color, door: bool = false, floors: int = 4, safe: bool = true) -> Vector3:
	var hw := half_width + 1.0
	var H := 3.0 * floors # floors must be even: the last flight comes back up lane B
	var shell := Mat.surface("plastered_wall_04", 4.0, tint)
	var inner := Mat.surface("concrete_wall_008", 2.0, Color(0.55, 0.57, 0.58))
	var stair_mat := Mat.surface("concrete_pavement", 1.5, Color(0.6, 0.6, 0.6))
	var SH := 3.2 # shaft half-width
	# Solid blocks around the hollow shaft (their tops form most of the roof).
	Props.box(root, Vector3(-(hw + SH) * 0.5, H * 0.5, F - 8.0), Vector3(hw - SH, H, 16.0), shell, true)
	Props.box(root, Vector3((hw + SH) * 0.5, H * 0.5, F - 8.0), Vector3(hw - SH, H, 16.0), shell, true)
	Props.box(root, Vector3(0, H * 0.5, F - 13.5), Vector3(SH * 2.0, H, 5.0), shell, true)
	# Front wall with the door.
	Props.box(root, Vector3(-(SH + 1.1) * 0.5, H * 0.5, F - 0.15), Vector3(SH - 1.1, H, 0.3), shell, true)
	Props.box(root, Vector3((SH + 1.1) * 0.5, H * 0.5, F - 0.15), Vector3(SH - 1.1, H, 0.3), shell, true)
	Props.box(root, Vector3(0, 2.6 + (H - 2.6) * 0.5, F - 0.15), Vector3(2.2, H - 2.6, 0.3), shell, true)
	Props.box(root, Vector3(0, 3.0, F + 0.05), Vector3(3.0, 0.5, 0.1), Mat.emissive(Color(0.3, 1.0, 0.5), 3.0), false) # green EXIT sign
	# Stairs. A flight is a sloped slab (collision, walkable) with steps drawn on top.
	var flights := [] # [x, start height, -1 away / +1 back]
	for i in floors:
		flights.append([-1.6 if i % 2 == 0 else 1.6, i * 3.0, -1.0 if i % 2 == 0 else 1.0])
	var run := 5.0
	var rise := 3.0
	var slope := atan2(rise, run)
	for f in flights:
		var x: float = f[0]
		var y0: float = f[1]
		var away: bool = float(f[2]) < 0.0
		var mid := Vector3(x, y0 + rise * 0.5 - 0.15, F - 5.5)
		var ramp := Props.box(root, mid, Vector3(2.8, 0.3, sqrt(run * run + rise * rise) + 0.2), inner, true)
		ramp.rotation.x = slope if away else -slope
		for k in 15: # visual steps
			var step_z := F - 3.0 - (k + 0.5) * run / 15.0 if away else F - 8.0 + (k + 0.5) * run / 15.0
			var step_y := y0 + (k + 1) * rise / 15.0
			Props.box(root, Vector3(x, step_y - 0.1, step_z), Vector3(2.8, 0.2, run / 15.0 + 0.02), stair_mat, false)
	# Landings (y = top surface).
	var landings := []
	for i in range(1, floors):
		landings.append([i * 3.0, F - 9.5 if i % 2 == 1 else F - 1.7])
	for l in landings:
		var ly: float = l[0]
		var lz: float = l[1]
		var depth := 3.0 if lz < F - 5.0 else 2.6
		Props.box(root, Vector3(0, ly - 0.15, lz), Vector3(SH * 2.0, 0.3, depth), stair_mat, true)
		# Railing on the open edge of each landing.
		var rail_z := lz + (depth * 0.5 if lz < F - 5.0 else -depth * 0.5)
		Props.box(root, Vector3(0, ly + 0.5, rail_z), Vector3(0.1, 1.0, 0.06), inner, false)
	# Wall between the two lanes (stops falls between flights).
	Props.box(root, Vector3(0, H * 0.5, F - 5.5), Vector3(0.3, H, 5.0), inner, true)
	# Roof slab over the shaft with a hole above flight 4 (lane B) to climb out.
	Props.box(root, Vector3(-SH * 0.5, H - 0.15, F - 5.5), Vector3(SH, 0.3, 11.0), shell, true) # over lane A
	Props.box(root, Vector3(SH * 0.5, H - 0.15, F - 9.6), Vector3(SH, 0.3, 2.8), shell, true) # lane B, far end
	Props.box(root, Vector3(SH * 0.5, H - 0.15, F - 1.5), Vector3(SH, 0.3, 3.0), shell, true) # lane B, near end
	# Guard rail along the inner side of the roof opening (on top of the lane
	# wall). Besides stopping falls it keeps the navmesh honest: without it the
	# wall top sits within one "step" of the top of the ramp, and the infected
	# would path onto a ledge they can't physically climb. (A second rail on
	# the outer side made the navmesh bake drop the whole stairwell, so the
	# outer edge is left open.)
	var rail := Mat.surface("rusty_metal_02", 1.0, Color(0.75, 0.7, 0.3), 0.7, 0.6)
	Props.box(root, Vector3(0, H + 0.55, F - 5.6), Vector3(0.12, 1.1, 5.2), rail, true)
	# Lobby floor and lights up the shaft (failing fluorescents, red emergency lamps).
	Props.box(root, Vector3(0, 0.01, F - 1.5), Vector3(SH * 2.0, 0.04, 3.0), Mat.surface("concrete_pavement", 1.0, Color(0.7, 0.72, 0.7)), false)
	var flick := preload("res://scripts/fx/flicker.gd")
	var lamp_ys := []
	for i in floors:
		lamp_ys.append(i * 3.0 + 2.6)
	for ly in lamp_ys:
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(0.85, 0.95, 1.0) if int(ly) % 2 == 0 else Color(1.0, 0.15, 0.1)
		lamp.light_energy = 1.8
		lamp.omni_range = 7.0
		lamp.position = Vector3(0, ly, F - 5.5)
		lamp.set_script(flick)
		lamp.set("mode", "faulty")
		root.add_child(lamp)
	# Roof: parapet, helipad markings, floodlights.
	for side in [-1.0, 1.0]:
		Props.box(root, Vector3(side * (hw - 0.15), H + 0.5, F - 8.0), Vector3(0.3, 1.0, 16.0), shell, true)
	Props.box(root, Vector3(0, H + 0.5, F - 15.85), Vector3(hw * 2.0, 1.0, 0.3), shell, true)
	Props.box(root, Vector3(0, H + 0.5, F - 0.15), Vector3(hw * 2.0, 1.0, 0.3), shell, true)
	var pad := Props.cylinder(root, Vector3(0, H + 0.02, F - 10.5), 4.5, 0.04, Mat.flat(Color(0.18, 0.2, 0.22), 0.7))
	pad.rotation = Vector3.ZERO
	if door: # Mercy General: a big red cross on a white square
		Props.box(root, Vector3(0, H + 0.045, F - 10.5), Vector3(5.2, 0.02, 5.2), Mat.emissive(Color(0.9, 0.9, 0.88), 0.5), false)
		var red := Mat.emissive(Color(1.0, 0.08, 0.05), 2.2)
		Props.box(root, Vector3(0, H + 0.06, F - 10.5), Vector3(1.3, 0.02, 4.2), red, false)
		Props.box(root, Vector3(0, H + 0.06, F - 10.5), Vector3(4.2, 0.02, 1.3), red, false)
	else:
		var paint := Mat.emissive(Color(0.95, 0.9, 0.6), 0.8)
		Props.box(root, Vector3(-1.0, H + 0.05, F - 10.5), Vector3(0.4, 0.02, 3.0), paint, false) # "H"
		Props.box(root, Vector3(1.0, H + 0.05, F - 10.5), Vector3(0.4, 0.02, 3.0), paint, false)
		Props.box(root, Vector3(0, H + 0.05, F - 10.5), Vector3(2.0, 0.02, 0.4), paint, false)
	for corner in [Vector3(-hw + 1, H + 1.2, F - 1.5), Vector3(hw - 1, H + 1.2, F - 1.5), Vector3(-hw + 1, H + 1.2, F - 15), Vector3(hw - 1, H + 1.2, F - 15)]:
		var flood := OmniLight3D.new()
		flood.light_color = Color(1.0, 0.95, 0.85)
		flood.light_energy = 2.5
		flood.omni_range = 12.0
		flood.position = corner
		root.add_child(flood)
	info["roof_corners"] = [root.transform * Vector3(-7, H, F - 3), root.transform * Vector3(7, H, F - 3), root.transform * Vector3(-7, H, F - 14.5), root.transform * Vector3(7, H, F - 14.5)]
	# Safe zone: the roof (a world-space box around the rotated tower top).
	var zone := AABB(root.transform * Vector3(-hw, H - 0.6, F), Vector3.ZERO)
	for cx in [-hw, hw]:
		for cy in [H - 0.6, H + 12.0]:
			for cz in [F + 0.5, F - 16.5]:
				zone = zone.expand(root.transform * Vector3(cx, cy, cz))
	if safe:
		info["safe_zones"].append(zone)
	if door:
		# A steel door across the foot of flight 4 (lane B, on the y = 9 landing).
		var steel := Mat.surface("rusty_metal_02", 1.5, Color(0.55, 0.22, 0.18), 0.8, 0.6)
		var d := Props.box(root, Vector3(1.65, 9.0 + 1.3, F - 8.12), Vector3(2.9, 2.6, 0.12), steel, true)
		d.name = "StairDoor"
		info["stair_door"] = d
		Props.box(root, Vector3(1.65, 11.65, F - 8.12), Vector3(3.1, 0.1, 0.2), inner, false) # lintel (visual: a solid one confused the navmesh bake)
		Props.box(root, Vector3(1.65, 11.85, F - 7.95), Vector3(1.0, 0.18, 0.06), Mat.emissive(Color(1.0, 0.2, 0.1), 3.0), false) # red sign
		var it := _interactable("StairDoor", Vector3(1.65, 10.4, F - 7.3), "stair_door", "Open the stairwell door", 0.8)
		it.radius = 2.2
		info["stair_door_pos"] = root.transform * Vector3(1.65, 10.2, F - 7.6)
		# Where the infected loiter behind it: the landings and the lobby.
		for lp in [Vector3(-1.8, 9.1, F - 9.6), Vector3(1.6, 9.1, F - 10.2), Vector3(-1.5, 6.1, F - 1.7), Vector3(1.5, 6.1, F - 1.6),
				Vector3(1.8, 3.1, F - 9.6), Vector3(-1.8, 3.1, F - 9.4), Vector3(-1.5, 0.1, F - 1.5), Vector3(1.5, 0.1, F - 2.0)]:
			info["lurk_points"].append(root.transform * lp)
	return root.transform * Vector3(0, H, F - 10.5)


## A block of rooftops between the clinic and Mercy General: you fly over
## it. Heights vary (6-24 m) so the pilot has to climb over the tall ones.
func _rooftops() -> void:
	var F: float = -float(_seg["len"]) - 0.5
	var flick := preload("res://scripts/fx/flicker.gd")
	for r in RESCUE_ROOFS:
		_rescue_roof(Vector3(r[0], r[1], F + float(r[2])), int(r[3]))
	var x := -40.0
	while x < 70.0:
		var z := F - 20.0
		while z > F - 82.0:
			var w := rng.randf_range(10.0, 15.0)
			var d := rng.randf_range(10.0, 15.0)
			var h := rng.randf_range(6.0, 24.0)
			var c := Vector3(x + w * 0.5, h * 0.5, z - d * 0.5)
			if rng.randf() < 0.82 and not _hits_district(c, Vector3(w - 1.5, h, d - 1.5)) and not _hits_rescue(c, Vector3(w - 1.5, h, d - 1.5), F):
				Props.box(root, c, Vector3(w - 1.5, h, d - 1.5), _facade_mat(), true)
				for k in rng.randi_range(0, 3): # rooftop clutter: vents, AC units, water tanks
					Props.box(root, Vector3(c.x + rng.randf_range(-w * 0.3, w * 0.3), h + 0.6, c.z + rng.randf_range(-d * 0.3, d * 0.3)), Vector3(1.4, 1.2, 1.4), Mat.surface("rusty_metal_02", 1.0, Color(0.4, 0.4, 0.4), 0.8, 0.6), false)
				for k in rng.randi_range(0, 4): # a few lit windows
					_window(_win_lit, Vector3(c.x - (w - 1.5) * 0.5 - 0.05, rng.randf_range(3.0, h - 1.0), c.z + rng.randf_range(-d * 0.3, d * 0.3)))
				if h > 19.0:
					var beacon := OmniLight3D.new()
					beacon.light_color = Color(1.0, 0.1, 0.05)
					beacon.light_energy = 2.5
					beacon.omni_range = 9.0
					beacon.position = Vector3(c.x, h + 0.8, c.z)
					beacon.set_script(flick)
					beacon.set("mode", "faulty")
					root.add_child(beacon)
			z -= d
		x += rng.randf_range(10.0, 15.0)


## Would a filler block overlap one of the rescue buildings (plus a 5 m gap,
## so the rotor clears its neighbours)?
func _hits_rescue(c: Vector3, sz: Vector3, F: float) -> bool:
	for r in RESCUE_ROOFS:
		var m := RESCUE_SIZE * 0.5 + 5.0
		if absf(c.x - float(r[0])) < m + sz.x * 0.5 and absf(c.z - (F + float(r[2]))) < m + sz.z * 0.5:
			return true
	return false


## One rescue rooftop: a flat-roofed block with a low parapet, a stair hut and
## water tank in one corner, a ring of orange flares around a clear landing
## spot, and the survivors huddled by the hut. Where the infected prowl and
## where the survivors stand go into info["rescue_roofs"] for level.gd.
func _rescue_roof(c: Vector3, survivors: int) -> void:
	var S := RESCUE_SIZE
	var h := c.y
	var mat := _facade_mat()
	Props.box(root, Vector3(c.x, h * 0.5, c.z), Vector3(S, h, S), mat, true)
	for side in [-1.0, 1.0]: # parapet, knee high
		Props.box(root, Vector3(c.x + side * (S * 0.5 - 0.15), h + 0.25, c.z), Vector3(0.3, 0.5, S), mat, true)
		Props.box(root, Vector3(c.x, h + 0.25, c.z + side * (S * 0.5 - 0.15)), Vector3(S, 0.5, 0.3), mat, true)
	var hut := Vector3(c.x - S * 0.5 + 2.2, h, c.z - S * 0.5 + 2.2)
	Props.box(root, hut + Vector3(0, 1.4, 0), Vector3(3.2, 2.8, 3.2), mat, true)
	Props.box(root, hut + Vector3(1.61, 1.0, 0.6), Vector3(0.05, 2.0, 1.0), Mat.surface("rusty_metal_02", 1.0, Color(0.5, 0.3, 0.25), 0.7, 0.6), false)
	Props.cylinder(root, hut + Vector3(0.2, 3.6, 0.0), 1.1, 1.6, Mat.surface("rusty_metal_02", 1.0, Color(0.45, 0.42, 0.38), 0.8, 0.5))
	var pad := Vector3(c.x + 1.8, h, c.z + 1.8)
	var orange := Mat.emissive(Color(1.0, 0.45, 0.1), 5.0)
	for k in 6:
		var a := TAU * k / 6.0
		Props.cylinder(root, pad + Vector3(cos(a) * 4.8, 0.15, sin(a) * 4.8), 0.1, 0.3, orange)
	var flick := preload("res://scripts/fx/flicker.gd")
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.2)
	light.light_energy = 3.0
	light.omni_range = 14.0
	light.position = pad + Vector3.UP * 1.5
	light.set_script(flick)
	light.set("mode", "fire")
	root.add_child(light)
	var zombies: Array = []
	for k in 10: # where the infected prowl: around the landing spot and the edges
		var a := TAU * k / 10.0 + rng.randf_range(-0.2, 0.2)
		var rr := rng.randf_range(2.5, 5.5)
		zombies.append(root.transform * (pad + Vector3(cos(a) * rr, 0.1, sin(a) * rr)))
	var people: Array = []
	for k in survivors: # huddled beside the hut, on top of a crate stack out of reach
		people.append(root.transform * (hut + Vector3(2.4 + k * 0.9, 0.0, 0.3 + k * 0.4)))
	info["rescue_roofs"].append({"pad": root.transform * pad, "zombies": zombies, "survivors": people,
		"center": root.transform * Vector3(c.x, h, c.z)})


## A glowing building sign (Label3D) on a wall, facing local +z rotated by yaw.
func _sign(text: String, pos: Vector3, yaw: float, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = preload("res://assets/fonts/Oswald.ttf")
	l.font_size = 160
	l.pixel_size = 0.008
	l.modulate = color
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.position = pos
	l.rotation.y = yaw
	root.add_child(l)


## Would a rooftop block (centre c, size sz, in the current frame) overlap
## Mercy General or its street? Checked in the district's own frame, where
## the tower covers z 0..+17 and the street z 0..-42 (plus a margin).
func _hits_district(c: Vector3, sz: Vector3) -> bool:
	var inv := _district_xf.affine_inverse()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sx in [-0.5, 0.5]:
		for sz2 in [-0.5, 0.5]:
			var p: Vector3 = inv * (root.transform * (c + Vector3(sx * sz.x, 0.0, sz2 * sz.z)))
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
	var m := half_width + 6.0
	return hi.x > -m and lo.x < m and hi.y > -46.0 and lo.y < 22.0


## Mercy General's district, reachable only by air: the hospital tower (pad B on
## its roof, stairwell down), a short walled street, and the shelter at the
## end of it. Laid out like one more street segment (frame _district_xf).
func _landing_district() -> void:
	var L := 42.0
	var node := Node3D.new()
	node.name = "MercyDistrict"
	node.transform = _district_xf
	base.add_child(node)
	var dseg := {"node": node, "len": L, "start": float(info["length"]), "blocked": [], "occupied": [], "first": false, "last": false}
	_begin(dseg)
	_street(dseg)
	# Walls closing the gaps beside the tower and the shelter.
	for z in [0.0, -L + 0.5]:
		for side in [-1.0, 1.0]:
			Props.box(root, Vector3(side * 19.0, 6.0, z), Vector3(18.0, 12.0, 1.5), _facade_mat(), true)
	_end_room()
	# The tower faces down the street: its own frame is turned around.
	var tnode := Node3D.new()
	tnode.name = "MercyTower"
	tnode.transform = _district_xf * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	base.add_child(tnode)
	root = tnode
	var pad := _stair_tower(-0.5, Color(0.86, 0.86, 0.84), true)
	info["pad_b"] = pad
	_sign("MERCY GENERAL", Vector3(0, 8.5, -0.3), 0.0, Color(1.0, 0.15, 0.1)) # over the street
	_sign("MERCY GENERAL", Vector3(0, 8.5, -16.7), PI, Color(1.0, 0.15, 0.1)) # facing the incoming gunship
	# More loiterers in the street between the tower and the shelter.
	for k in 8:
		info["lurk_points"].append(_district_xf * Vector3(rng.randf_range(-5.0, 5.0), 0.1, rng.randf_range(-8.0, -34.0)))
	# Landing marker: green flares, a green light and a tall beam visible from the hospital.
	var green := Mat.emissive(Color(0.2, 1.0, 0.35), 5.0)
	for k in 6:
		var a := TAU * k / 6.0
		Props.cylinder(base, pad + Vector3(cos(a) * 4.6, 0.15, sin(a) * 4.6), 0.12, 0.3, green)
	var gl := OmniLight3D.new()
	gl.light_color = Color(0.3, 1.0, 0.4)
	gl.light_energy = 4.0
	gl.omni_range = 22.0
	gl.position = pad + Vector3.UP * 2.0
	base.add_child(gl)
	var beam := Props.cylinder(base, pad + Vector3.UP * 45.0, 0.35, 90.0, Mat.emissive(Color(0.25, 1.0, 0.4), 2.5))
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Continue the route through the district so "how far along" keeps counting.
	var path: Array = info["path"]
	var last: Vector3 = path[path.size() - 1]
	for p in [_district_xf * Vector3(0, 0, 0), _district_xf * Vector3(0, 0, -L)]:
		info["length"] = float(info["length"]) + last.distance_to(p)
		path.append(p)
		last = p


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
				if i < burning: # burnt-out wrecks are the Blender model
					Props.wreck(root, Vector3(x, 0, z), yaw, 0, true)
				elif style in ["desert", "beach"] and rng.randf() < 0.6: # sun-faded, rusted, stripped
					Props.wreck(root, Vector3(x, 0, z), yaw, rng.randi_range(1, 2), false)
				else:
					Props.car(root, Vector3(x, 0, z), yaw, car_colors[rng.randi() % car_colors.size()], false)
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
				"downtown", "hospital":
					Props.sandbags(root, Vector3(side * 4.8, 0, bz), 7.5, 0.0)
				"industrial":
					Props.container(root, Vector3(side * 4.2, 0, bz), PI / 2.0 + rng.randf_range(-0.2, 0.2), [Color(0.5, 0.2, 0.1), Color(0.15, 0.3, 0.45), Color(0.35, 0.4, 0.2)][rng.randi() % 3], rng.randf() < 0.3)
				_:
					Props.wood_barricade(root, Vector3(side * 4.8, 0, bz), 7.5, 0.0, rng)
			occ.append([side * 4.5, bz, 4.0])
		bz -= rng.randf_range(40.0, 65.0)
	if style == "hospital": # ambulances abandoned along the kerb, light bars still flashing
		for i in int(length / 45.0) + 1:
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var z := rng.randf_range(-length + 8.0, -8.0)
			var x := side * (ROAD_HALF - 1.4)
			if _is_free(x, z, 2.6):
				_ambulance(Vector3(x, 0, z), (0.0 if side > 0.0 else PI) + rng.randf_range(-0.15, 0.15))
				occ.append([x, z, 2.6])
	if chapter["rain"]: # puddles that mirror the lights (drawn as one MultiMesh)
		for i in int(length / 6.0):
			var x := rng.randf_range(-ROAD_HALF + 0.8, ROAD_HALF - 0.8)
			var z := rng.randf_range(-length + 2.0, -2.0)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(rng.randf_range(0.8, 2.4), 1.0, rng.randf_range(0.6, 1.6)))
			_puddles.append(root.transform * Transform3D(basis, Vector3(x, 0.015, z)))
	if style == "desert": # rocks against the walls, the odd palm, no bins
		for i in int(length / 9.0):
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var x := side * rng.randf_range(KERB - 2.5, KERB - 0.8)
			var z := rng.randf_range(-length + 4.0, -4.0)
			if _is_free(x, z, 1.5):
				Props.rock(root, Vector3(x, 0, z), rng.randi(), rng.randf() * TAU, rng.randf_range(0.5, 1.0))
				occ.append([x, z, 1.5])
		for i in int(length / 40.0) + 1:
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var z := rng.randf_range(-length + 6.0, -6.0)
			if _is_free(side * (KERB - 1.5), z, 1.0):
				Props.palm(root, Vector3(side * (KERB - 1.5), 0, z), rng.randi(), rng.randf() * TAU)
				occ.append([side * (KERB - 1.5), z, 1.0])
	if style == "beach": # palms along the shop side of the promenade
		var z := -rng.randf_range(4.0, 10.0)
		var sea := float(_seg.get("sea", 0.0))
		while z > -length + 4.0:
			for side in [-1.0, 1.0]:
				if side != sea and _is_free(side * (ROAD_HALF + 1.2), z, 0.8):
					Props.palm(root, Vector3(side * (ROAD_HALF + 1.2), 0, z), rng.randi(), rng.randf() * TAU)
					occ.append([side * (ROAD_HALF + 1.2), z, 0.8])
			z -= rng.randf_range(12.0, 18.0)
	# Bloom growths pushing up through the pavement, glowing (every chapter).
	for i in int(length / 120.0):
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var x := side * rng.randf_range(ROAD_HALF + 0.5, KERB - 0.6)
		var z := rng.randf_range(-length + 5.0, -5.0)
		if _is_free(x, z, 1.0):
			Props.bloom(root, Vector3(x, 0, z), rng.randi(), rng.randf() * TAU, rng.randf_range(0.5, 1.1))
	if style not in ["highway", "desert"]:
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
		var condition := "on" if r < 0.62 else ("faulty" if r < 0.8 else "off")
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


const PERKS := {"endurance": Color(0.3, 1.0, 0.45), "quickhands": Color(1.0, 0.75, 0.2), "swiftness": Color(0.35, 0.8, 1.0), "vitality": Color(1.0, 0.25, 0.3),
	"deadeye": Color(1.0, 0.4, 0.9), "bulwark": Color(0.55, 0.65, 1.0), "scavenger": Color(0.95, 0.95, 0.4), "overdrive": Color(0.2, 1.0, 0.95)}
var _wonder_placed := false

## A power-up canister: a glowing capsule on a little stand. Plus, once per
## chapter (in the middle of the route), the prototype wonder-weapon case.
func _powerups(length: float) -> void:
	if length < 40.0 or chapter.get("space", false) and chapter.get("eva_only", false):
		return
	_vantage(length)
	var kinds := PERKS.keys()
	# One per 45 m of segment (at least one), each a different kind.
	var count := clampi(int(length / 45.0), 1, 3)
	kinds.shuffle()
	for n in count:
		var kind: String = kinds[(rng.randi() + n) % kinds.size()]
		for attempt in 30:
			var x := rng.randf_range(-half_width + 3.0, half_width - 3.0)
			var z := rng.randf_range(-length + 12.0, -12.0)
			if _is_free(x, z, 1.0):
				_powerup_node(Vector3(x, 0.0, z), kind)
				_seg["occupied"].append([x, z, 1.0])
				break


## High ground on every route: steel scaffold towers, a ladder up to a railed
## deck 5-7 m up with an ammo crate (and sometimes a power-up) as the reward.
func _vantage(length: float) -> void:
	if length < 35.0 or chapter.get("eva_only", false) or chapter.get("space", false):
		return
	var count := clampi(int(length / 60.0), 1, 2)
	var steel := Mat.surface("rusty_metal_02", 1.0, Color(0.45, 0.42, 0.38), 0.8, 0.7)
	var deck := Mat.surface("corrugated_iron_02", 1.5, Color(0.5, 0.48, 0.45), 0.7, 0.6)
	var rail := Mat.flat(Color(0.95, 0.65, 0.1), 0.4, 0.6)
	for n in count:
		for attempt in 30:
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var x := side * rng.randf_range(half_width - 5.0, half_width - 2.5)
			var z := rng.randf_range(-length + 10.0, -10.0)
			if not _is_free(x, z, 2.6):
				continue
			_seg["occupied"].append([x, z, 2.6])
			var h := rng.randf_range(5.0, 7.0)
			var S := 2.0 # half size of the deck
			for px in [-1.0, 1.0]:
				for pz in [-1.0, 1.0]:
					Props.box(root, Vector3(x + px * (S - 0.1), h * 0.5, z + pz * (S - 0.1)), Vector3(0.16, h, 0.16), steel, true)
			for k in 2: # cross bracing
				var br := Props.box(root, Vector3(x, h * (0.3 + k * 0.35), z - S + 0.1), Vector3(S * 2.0, 0.08, 0.08), steel, false)
				br.rotation.z = 0.5 * (1 if k == 0 else -1)
			Props.box(root, Vector3(x, h - 0.1, z), Vector3(S * 2.0, 0.2, S * 2.0), deck, true)
			# Rails on three sides; the side facing the road (where the ladder comes up) has a gap.
			Props.box(root, Vector3(x + side * S, h + 0.5, z), Vector3(0.06, 1.0, S * 2.0), rail, true)
			Props.box(root, Vector3(x, h + 0.5, z + S), Vector3(S * 2.0, 1.0, 0.06), rail, true)
			Props.box(root, Vector3(x, h + 0.5, z - S), Vector3(S * 2.0, 1.0, 0.06), rail, true)
			# Ladder on the road side, climbing toward the tower.
			_ladder(root, Vector3(x - side * (S + 0.05), 0.0, z), h, -side * PI * 0.5)
			var lamp := OmniLight3D.new()
			lamp.light_color = Color(1.0, 0.7, 0.3)
			lamp.light_energy = 1.2
			lamp.omni_range = 5.0
			lamp.position = Vector3(x, h + 1.6, z)
			root.add_child(lamp)
			var am := _interactable("TowerAmmo%d" % _pickup_count, Vector3(x + side * 0.8, h, z + 0.8), "ammo", "Refill ammo", 0.0, true)
			Props.item_visual(am, "ammo")
			_pickup_count += 1
			if rng.randf() < 0.4:
				var kinds := PERKS.keys()
				_powerup_node(Vector3(x - side * 0.6, h, z - 0.8), kinds[rng.randi() % kinds.size()])
			info["roof_points"].append(_g(Vector3(x, h + 0.2, z)))
			break


func _powerup_node(pos: Vector3, kind: String) -> void:
	var col: Color = PERKS[kind]
	var labels := {"endurance": "ENDURANCE (sprint longer)", "quickhands": "QUICK HANDS (faster reloads)", "swiftness": "SWIFTNESS (move faster)", "vitality": "VITALITY (+50 health)",
		"deadeye": "DEADEYE (+25% gun damage)", "bulwark": "BULWARK (take 25% less damage)", "scavenger": "SCAVENGER (refill all ammo)", "overdrive": "OVERDRIVE (ability recharges 2x)"}
	var it := _interactable("Perk%d" % _pickup_count, pos, "powerup", "Take " + String(labels[kind]), 0.0, false, {"perk": kind})
	it.radius = 2.8
	_pickup_count += 1
	var stand := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.18
	sm.bottom_radius = 0.24
	sm.height = 0.5
	stand.mesh = sm
	stand.material_override = Mat.flat(Color(0.15, 0.16, 0.18), 0.4, 0.8)
	stand.position.y = 0.25
	it.add_child(stand)
	var cap := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.11
	cm.height = 0.42
	cap.mesh = cm
	cap.material_override = Mat.emissive(col, 4.0)
	cap.position.y = 0.78
	it.add_child(cap)
	# Bob and spin so it reads as a pickup from across the street.
	var tw := cap.create_tween().set_loops()
	tw.tween_property(cap, "position:y", 0.95, 0.8).set_trans(Tween.TRANS_SINE)
	tw.tween_property(cap, "position:y", 0.78, 0.8).set_trans(Tween.TRANS_SINE)
	var spin := cap.create_tween().set_loops()
	spin.tween_property(cap, "rotation:y", TAU, 2.4).from(0.0)
	# A light beam straight up: visible from far down the route.
	var beam := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.05
	bm.bottom_radius = 0.22
	bm.height = 14.0
	bm.radial_segments = 10
	bm.cap_top = false
	bm.cap_bottom = false
	beam.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bmat.albedo_color = Color(col.r, col.g, col.b, 0.35)
	beam.material_override = bmat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position.y = 7.5
	it.add_child(beam)
	# A ground ring.
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.75
	rm.outer_radius = 0.85
	ring.mesh = rm
	ring.material_override = Mat.emissive(col, 2.5)
	ring.position.y = 0.03
	it.add_child(ring)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 2.2
	l.omni_range = 5.0
	l.position.y = 0.9
	it.add_child(l)


## One wonder case per chapter, always in the same place: on the main route,
## 40% of the way along, at the side of the road. A violet beam marks it from
## far off, and the waymarker points at it once you're within 70 m.
func _place_wonder_case() -> void:
	if chapter.get("eva_only", false) or not info.has("path"):
		return
	var L: float = info["length"]
	var d := L * 0.4
	var pos := point_at(info["path"], d)
	var fwd := dir_at(info["path"], d)
	var right := Vector3(-fwd.z, 0, fwd.x)
	pos += right * minf(3.5, half_width - 2.0)
	var prev := root
	root = base
	_wonder_case(base.to_local(pos))
	root = prev
	info["wonder_case"] = pos


func _wonder_case(pos: Vector3) -> void:
	var it := _interactable("WonderCase", pos, "wonder_case", "Open the prototype case (choose a wonder weapon)", 0.8)
	it.radius = 3.0
	var case_mat := Mat.flat(Color(0.08, 0.08, 0.1), 0.3, 0.8)
	var glow := Mat.emissive(Color(0.65, 0.3, 1.0), 4.0)
	var b := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.4, 0.45, 0.7)
	b.mesh = bm
	b.material_override = case_mat
	b.position.y = 0.22
	it.add_child(b)
	var strip := MeshInstance3D.new()
	var sbm := BoxMesh.new()
	sbm.size = Vector3(1.42, 0.04, 0.72)
	strip.mesh = sbm
	strip.material_override = glow
	strip.position.y = 0.36
	it.add_child(strip)
	var l := OmniLight3D.new()
	l.light_color = Color(0.65, 0.3, 1.0)
	l.light_energy = 2.5
	l.omni_range = 5.0
	l.position.y = 0.8
	it.add_child(l)
	var beam := MeshInstance3D.new() # a column of violet light, visible down the street
	var cm := CylinderMesh.new()
	cm.top_radius = 0.25
	cm.bottom_radius = 0.25
	cm.height = 14.0
	beam.mesh = cm
	var bmat := Mat.emissive(Color(0.65, 0.3, 1.0), 2.0).duplicate() as StandardMaterial3D
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.albedo_color.a = 0.35
	beam.material_override = bmat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position.y = 7.0
	it.add_child(beam)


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
	var puddle := CylinderMesh.new()
	puddle.top_radius = 0.5
	puddle.bottom_radius = 0.5
	puddle.height = 0.01
	puddle.radial_segments = 16
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.02, 0.022, 0.025)
	water.roughness = 0.04 # nearly a mirror: screen-space reflections show the lamps in it
	water.metallic_specular = 0.9
	_mm(_puddles, puddle, water)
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


# ---------------------------------------------------------------- orbital station (Kestrel)

## One wall section of a station module: padded panels from deck to ceiling,
## a porthole (an actual hole with glass, so you see space) or a rack of
## drawers and strapped-down cargo, chamfered corners and a yellow handrail.
## Clear viewport glass: you see the stars and the planet through it.
var _sg: StandardMaterial3D
func _space_glass() -> StandardMaterial3D:
	if _sg == null:
		_sg = StandardMaterial3D.new()
		_sg.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_sg.albedo_color = Color(0.6, 0.75, 0.9, 0.08)
		_sg.metallic = 0.3
		_sg.roughness = 0.02
	return _sg


func _station_wall(side: float, z_start: float, w: float) -> void:
	var panel := _facade_mat()
	var cz := z_start - w * 0.5
	var x := side * (KERB + 0.3)
	var H := STATION_H
	if w > 5.0 and rng.randf() < 0.7:
		# Observation viewport: most of the wall is window.
		var y0 := 1.4
		var y1 := 5.8
		Props.box(root, Vector3(x, y0 * 0.5, cz), Vector3(0.6, y0, w), panel, true)
		Props.box(root, Vector3(x, (y1 + H) * 0.5, cz), Vector3(0.6, H - y1, w), panel, true)
		for e in [z_start - 0.5, z_start - w + 0.5]:
			Props.box(root, Vector3(x, (y0 + y1) * 0.5, e), Vector3(0.6, y1 - y0, 1.0), panel, true)
		Props.box(root, Vector3(x, (y0 + y1) * 0.5, cz), Vector3(0.05, y1 - y0, w - 2.0), _space_glass(), true)
		var metal := Mat.flat(Color(0.5, 0.52, 0.55), 0.35, 0.85)
		var mz := z_start - 1.0
		while mz > z_start - w + 1.0:
			Props.box(root, Vector3(side * (KERB + 0.0), (y0 + y1) * 0.5, mz), Vector3(0.25, y1 - y0, 0.18), metal, false)
			mz -= 2.4
		Props.box(root, Vector3(side * (KERB - 0.6), y0 - 0.1, cz), Vector3(1.2, 0.2, w - 1.0), metal, true) # a ledge to stand on
	elif w > 4.5 and rng.randf() < 0.55:
		var wy := 3.4
		var hs := 0.72 # half the window opening
		Props.box(root, Vector3(x, (wy - hs) * 0.5, cz), Vector3(0.6, wy - hs, w), panel, true)
		Props.box(root, Vector3(x, (wy + hs + H) * 0.5, cz), Vector3(0.6, H - wy - hs, w), panel, true)
		var a := z_start - (cz + hs)
		Props.box(root, Vector3(x, wy, z_start - a * 0.5), Vector3(0.6, hs * 2.0, a), panel, true)
		var b := (cz - hs) - (z_start - w)
		Props.box(root, Vector3(x, wy, z_start - w + b * 0.5), Vector3(0.6, hs * 2.0, b), panel, true)
		Props.box(root, Vector3(x, wy, cz), Vector3(0.04, hs * 2.0, hs * 2.0), _space_glass(), true)
		Props.model(root, "station.glb", "Porthole_0", Vector3(side * (KERB - 0.02), wy, cz), 0.0)
	else:
		Props.box(root, Vector3(x, H * 0.5, cz), Vector3(0.6, H, w), panel, true)
		if w > 3.0:
			var rz := cz + rng.randf_range(-w * 0.2, w * 0.2)
			Props.model(root, "station.glb", "Rack_0", Vector3(side * (KERB - 0.25), 0, rz), 0.0 if side > 0.0 else PI)
			_seg["occupied"].append([side * (KERB - 0.5), rz, 1.6])
	# Chamfered corners where the walls meet deck and ceiling.
	for y in [1.1, H - 1.1]:
		var ch := Props.box(root, Vector3(side * (KERB - 1.0), y, cz), Vector3(0.3, 3.1, w), panel, false)
		ch.rotation.z = side * (0.785 if y < 2.0 else -0.785)
	# Black trim bands and a glowing strip where wall meets deck.
	var black := Mat.flat(Color(0.03, 0.03, 0.035), 0.25, 0.3)
	Props.box(root, Vector3(side * (KERB - 0.03), 6.3, cz), Vector3(0.06, 0.25, w), black, false)
	Props.box(root, Vector3(side * (KERB - 2.05), 0.03, cz), Vector3(0.12, 0.04, w), Mat.emissive(Color(0.75, 0.88, 1.0), 2.5), false)
	Props.box(root, Vector3(side * (KERB - 2.25), 0.025, cz), Vector3(0.25, 0.03, w), black, false)


## Ceiling, ring frames every 6 m, light bars, emergency lights and cargo
## bags drifting in the middle of the module.
func _station_interior(z_start: float, z_end: float) -> void:
	_station_ceiling(Vector3(0, 0, (z_start + z_end) * 0.5), Vector2(width + 1.2, z_start - z_end))
	var z := z_start - 3.0
	var k := 0
	while z > z_end + 1.0:
		Props.model(root, "station.glb", "Frame_0", Vector3(0, 0, z), 0.0)
		if k % 2 == 0:
			_station_light(Vector3(0, STATION_H - 0.3, z - 3.0))
		z -= 6.0
		k += 1
	for i in int((z_start - z_end) / 9.0):
		var bag := Props.model(root, "station.glb", "Bag_0", Vector3(rng.randf_range(-6.0, 6.0), rng.randf_range(2.2, 6.0), rng.randf_range(z_end + 3.0, z_start - 3.0)), rng.randf() * TAU)
		if bag:
			bag.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)
			bag.add_to_group("drift")


func _station_ceiling(center: Vector3, size: Vector2) -> void:
	Props.box(root, Vector3(center.x, STATION_H + 0.25, center.z), Vector3(size.x, 0.5, size.y), _facade_mat(), true)


## A ceiling light bar with a cold white light under it; one in five is a
## red emergency lamp instead (the core modules lost main power).
func _station_light(pos: Vector3) -> void:
	Props.model(root, "station.glb", "Light_0", pos, 0.0)
	var l := OmniLight3D.new()
	var emergency := rng.randf() < 0.22
	l.light_color = Color(1.0, 0.18, 0.12) if emergency else Color(0.85, 0.92, 1.0)
	l.light_energy = 2.2 if emergency else 1.35
	l.omni_range = 13.0
	l.shadow_enabled = false
	l.position = pos + Vector3(0, -0.6, 0)
	root.add_child(l)
	if emergency:
		l.add_to_group("flicker")


# ---------------------------------------------------------------- Mars (Tharsis Deep)

## One plot beside the path: a pressurised hab on legs, a greenhouse dome, a
## solar array farm or a rock outcrop, with the basalt cliff wall behind.
# ---------------------------------------------------------------- wasteland
## The Glass Flats: open desert the war rig races across. Rolling dunes,
## wind-carved rock, sheets of black glass, burnt-out convoys, bleached bones.
var _sand_mat: Material

func _dune(pos: Vector3, r: float) -> void:
	if _sand_mat == null:
		_sand_mat = Mat.surface("sand_01", 4.0, Color(1.0, 0.88, 0.7), 1.0)
	var d := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 1.0
	sm.radial_segments = 16
	sm.rings = 6
	d.mesh = sm
	d.material_override = _sand_mat
	d.position = pos + Vector3(0, -r * 0.08, 0)
	d.scale = Vector3(r * rng.randf_range(1.2, 2.2), r * rng.randf_range(0.25, 0.45), r)
	d.rotation.y = rng.randf() * TAU
	root.add_child(d)


func _wasteland(length: float) -> void:
	var rock := _facade_mat()
	var glass := Mat.flat(Color(0.02, 0.03, 0.035), 0.04, 0.7)
	var teal := Mat.emissive(Color(0.15, 0.9, 0.8), 1.5)
	var hw := half_width
	# Dunes rolling away on both sides, and rock outcrops / mesas further out.
	var z := 0.0
	while z > -length:
		for side in [-1.0, 1.0]:
			_dune(Vector3(side * rng.randf_range(hw + 6.0, hw + 22.0), 0, z - rng.randf_range(0.0, 10.0)), rng.randf_range(6.0, 12.0))
			if rng.randf() < 0.35:
				var h := rng.randf_range(8.0, 22.0)
				var m := Props.box(root, Vector3(side * rng.randf_range(hw + 26.0, hw + 45.0), h * 0.5, z - rng.randf_range(0.0, 14.0)),
					Vector3(rng.randf_range(8.0, 16.0), h, rng.randf_range(8.0, 16.0)), rock, false)
				m.rotation.y = rng.randf() * TAU
		z -= rng.randf_range(12.0, 20.0)
	# Invisible fences far out so nobody wanders off into the glass forever.
	for side in [-1.0, 1.0]:
		var body := StaticBody3D.new()
		body.collision_layer = Props.LAYER_WORLD
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(1.0, 10.0, length + 2.0)
		cs.shape = bs
		body.add_child(cs)
		body.position = Vector3(side * (hw + 4.0), 5.0, -length * 0.5)
		root.add_child(body)
	# On the road: glass sheets, wrecks of the convoys that tried before, bones, rocks.
	z = -10.0
	while z > -length + 8.0:
		var x := rng.randf_range(-hw + 2.0, hw - 2.0)
		var near_center := absf(x) < 4.0
		match rng.randi() % 5:
			0: # a sheet of black glass, glowing teal in its cracks
				var g := Props.box(root, Vector3(x, 0.02, z), Vector3(rng.randf_range(3.0, 7.0), 0.04, rng.randf_range(2.0, 5.0)), glass, false)
				g.rotation.y = rng.randf() * TAU
				var c := Props.box(root, Vector3(x, 0.05, z), Vector3(rng.randf_range(1.5, 3.0), 0.02, 0.06), teal, false)
				c.rotation.y = rng.randf() * TAU
			1: # a burnt-out convoy truck, off the line
				if not near_center:
					Props.wreck(root, Vector3(x, 0, z), rng.randf() * TAU, rng.randi(), rng.randf() < 0.2)
			2: # a boulder
				if not near_center:
					Props.rock(root, Vector3(x, 0, z), rng.randi(), rng.randf() * TAU, rng.randf_range(0.6, 1.2))
			3: # bleached bones and a skull
				var bone := Mat.flat(Color(0.9, 0.86, 0.76), 0.6)
				for b in 5:
					var bn := Props.cylinder(root, Vector3(x + rng.randf_range(-1.0, 1.0), 0.05, z + rng.randf_range(-1.0, 1.0)), 0.03, rng.randf_range(0.3, 0.7), bone, Vector3(PI / 2.0, rng.randf() * TAU, 0))
					bn.name = "Bone"
			4: # glass spikes growing out of the sand
				if not near_center:
					for k in rng.randi_range(3, 6):
						var sp := MeshInstance3D.new()
						var cm := CylinderMesh.new()
						cm.top_radius = 0.0
						cm.bottom_radius = rng.randf_range(0.15, 0.35)
						cm.height = rng.randf_range(1.0, 2.8)
						cm.radial_segments = 5
						sp.mesh = cm
						sp.material_override = glass if k % 3 else teal
						sp.position = Vector3(x + rng.randf_range(-1.2, 1.2), cm.height * 0.4, z + rng.randf_range(-1.2, 1.2))
						sp.rotation = Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
						root.add_child(sp)
		z -= rng.randf_range(7.0, 13.0)


## The orbital lifter Halcyon on its pad beside the survey station.
func _lifter() -> void:
	var F: float = -float(_seg["len"]) - 0.5
	var hull := Mat.flat(Color(0.82, 0.83, 0.86), 0.35, 0.6)
	var dark := Mat.flat(Color(0.12, 0.13, 0.15), 0.4, 0.8)
	var pad_c := Vector3(-18.0, 0, F - 4.0)
	Props.cylinder(root, pad_c + Vector3(0, 0.1, 0), 9.0, 0.2, Mat.flat(Color(0.25, 0.25, 0.27), 0.7, 0.2))
	Props.cylinder(root, pad_c + Vector3(0, 9.0, 0), 2.8, 18.0, hull)
	var nose := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 2.8
	cm.height = 6.0
	nose.mesh = cm
	nose.material_override = hull
	nose.position = pad_c + Vector3(0, 21.0, 0)
	root.add_child(nose)
	for a in 4:
		var ang := a * PI / 2.0
		var fin := Props.box(root, pad_c + Vector3(cos(ang) * 3.4, 3.0, sin(ang) * 3.4), Vector3(0.3, 6.0, 2.4), dark, true)
		fin.rotation.y = -ang
	for a2 in 3:
		var ang2 := a2 * TAU / 3.0
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.5, 0.2)
		l.light_energy = 3.0
		l.omni_range = 8.0
		l.position = pad_c + Vector3(cos(ang2) * 2.0, 0.8, sin(ang2) * 2.0)
		root.add_child(l)
	_sign("LIFTER HALCYON  -  SURVEY STATION GF-3", pad_c + Vector3(0, 12.0, 3.0), 0.0, Color(1.0, 0.6, 0.2))


# ---------------------------------------------------------------- mountain
## The ascent of Mount Kell: a switchback trail between granite cliffs that
## climb higher the further you go, snow-capped, pines on the ledges, red
## flares marking the way, boulders and drifts to fight around.
var _snow_mat: Material
var _pine_mat: Material
var _bark_mat: Material

func _mountain_mats() -> void:
	if _snow_mat == null:
		_snow_mat = Mat.surface("sand_01", 3.0, Color(0.9, 0.93, 1.0), 0.95)
		_pine_mat = Mat.flat(Color(0.06, 0.13, 0.09), 0.9, 0.0)
		_bark_mat = Mat.flat(Color(0.15, 0.1, 0.07), 0.95, 0.0)


var _cliff_mat: Material

## Granite for the sculpted cliffs: a rock texture, dark and a little blue.
func _cliff_rock() -> Material:
	if _cliff_mat == null:
		_cliff_mat = Mat.surface("concrete_wall_008", 6.0, Color(0.36, 0.38, 0.43), 0.9)
	return _cliff_mat


func _mountain_plot(side: float, z_start: float, w: float) -> void:
	_mountain_mats()
	var cz := z_start - w * 0.5
	var h := _building_height()
	var x0 := side * (KERB + 3.5)
	# Collision: an invisible wall behind the rock, so the trail stays a trail.
	var body := StaticBody3D.new()
	body.collision_layer = Props.LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(8.0, h, w + 0.4)
	cs.shape = bs
	body.add_child(cs)
	body.position = Vector3(x0 + side * 4.0, h * 0.5, cz)
	root.add_child(body)
	# The look: a sculpted granite cliff (tools/blender/cliffs.py) with strata,
	# overhangs and snow on every ledge, leaning back from the trail. A second,
	# taller one further back breaks up the ridge line.
	var cliff_mesh := Props.model_mesh("cliffs.glb", "Cliff_%d" % rng.randi_range(0, 3))
	if cliff_mesh:
		for layer in 2:
			var mi := MeshInstance3D.new()
			mi.mesh = cliff_mesh if layer == 0 else Props.model_mesh("cliffs.glb", "Cliff_%d" % rng.randi_range(0, 3))
			for si in mi.mesh.get_surface_count():
				var sm := mi.mesh.surface_get_material(si)
				mi.set_surface_override_material(si, _snow_mat if sm and sm.resource_name == "CliffSnow" else _cliff_rock())
			var k := rng.randf_range(0.8, 1.15) * (1.0 if layer == 0 else 1.5)
			mi.scale = Vector3((w + 3.0) / 15.0, k * maxf(h, 14.0) / 26.0, k)
			mi.position = Vector3(x0 + side * (0.3 + layer * 9.0), -0.3, cz + rng.randf_range(-1.0, 1.0))
			mi.rotation.y = side * PI * 0.5 + rng.randf_range(-0.08, 0.08)
			root.add_child(mi)
	else:
		var n := maxi(2, int(w / 4.5))
		for k in n:
			var z := z_start - (k + 0.5) * w / n + rng.randf_range(-1.0, 1.0)
			var ch := h * rng.randf_range(0.55, 1.25)
			var r := rng.randf_range(3.5, 6.5)
			_crag(Vector3(x0 + side * (r * 0.75 + rng.randf_range(0.0, 2.5)), 0, z), ch, r, side)
	for k in 2: # low boulders at the foot
		var b := MeshInstance3D.new()
		var bm := SphereMesh.new()
		bm.radius = 1.0
		bm.height = 1.6
		bm.radial_segments = 6
		bm.rings = 3
		b.mesh = bm
		b.material_override = _facade_mat()
		b.position = Vector3(x0 - side * 0.3, 0.3, cz + rng.randf_range(-w * 0.4, w * 0.4))
		b.scale = Vector3(rng.randf_range(0.8, 1.6), rng.randf_range(0.6, 1.0), rng.randf_range(0.8, 1.8))
		b.rotation.y = rng.randf() * TAU
		root.add_child(b)
	var drift := MeshInstance3D.new()
	var dm := SphereMesh.new()
	dm.radius = 1.0
	dm.height = 1.0
	drift.mesh = dm
	drift.material_override = _snow_mat
	drift.position = Vector3(x0 - side * 0.6, -0.15, cz)
	drift.scale = Vector3(1.6, 0.6, w * 0.45)
	root.add_child(drift)
	for t in rng.randi_range(1, 3): # pines on the ledge
		_pine(Vector3(x0 - side * rng.randf_range(0.5, 2.0), 0, cz + rng.randf_range(-w * 0.4, w * 0.4)), rng.randf_range(5.0, 9.0))


## Story recorders ("recorder" events): a blinking field recorder lying by
## the side of the route. Press E to play it (voiced, for you alone).
func _place_recorders() -> void:
	var prev := root
	root = base
	var n := 0
	for e in chapter.get("events", []):
		if e.get("type", "") != "recorder":
			continue
		var d := float(e["at"])
		var pos := point_at(info["path"], d)
		var fwd := dir_at(info["path"], d)
		var right := Vector3(-fwd.z, 0, fwd.x)
		pos += right * (half_width - 3.0)
		var it := _interactable("Recorder%d" % n, pos, "recorder", "Play the recording (%s)" % String(e["speaker"]).capitalize(), 0.0, true,
			{"speaker": e["speaker"], "text": e["text"]})
		it.radius = 2.8
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3, 0.12, 0.2)
		box.mesh = bm
		box.material_override = Mat.flat(Color(0.9, 0.55, 0.1), 0.5, 0.4)
		box.position.y = 0.06
		it.add_child(box)
		var blink := OmniLight3D.new()
		blink.light_color = Color(1.0, 0.25, 0.1)
		blink.light_energy = 1.5
		blink.omni_range = 3.0
		blink.position.y = 0.3
		blink.set_script(preload("res://scripts/fx/flicker.gd"))
		it.add_child(blink)
		n += 1
	root = prev


## A ladder against a wall. Its local -Z faces the wall; you climb from the
## +Z side (player._ladder_tick). h = how high it goes.
func _ladder(parent: Node3D, pos: Vector3, h: float, yaw: float) -> void:
	var l := Node3D.new()
	l.name = "Ladder"
	l.position = pos
	l.rotation.y = yaw
	l.set_meta("h", h)
	l.add_to_group("ladders")
	parent.add_child(l)
	var steel := Mat.flat(Color(0.75, 0.55, 0.15), 0.4, 0.8)
	for x in [-0.25, 0.25]:
		Props.box(l, Vector3(x, h * 0.5 + 0.3, 0.05), Vector3(0.05, h + 0.6, 0.05), steel, false)
	var y := 0.3
	while y < h + 0.2:
		Props.box(l, Vector3(0, y, 0.05), Vector3(0.5, 0.035, 0.035), steel, false)
		y += 0.3
	# A solid back behind the rungs (no mesh): you can't walk through the
	# ladder into whatever it leans on, and pressing W holds you on it. It
	# stops short of the top so you can step off onto the roof or deck.
	var back := StaticBody3D.new()
	back.collision_layer = 1
	back.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.9, maxf(h - 0.35, 0.5), 0.1)
	cs.shape = sh
	cs.position = Vector3(0, maxf(h - 0.35, 0.5) * 0.5, -0.06)
	back.add_child(cs)
	l.add_child(back)


## The Ascent's crevasse: a bottomless blue crack across the glacier,
## crossed Everest-style on aluminium ladders lashed end to end and laid flat,
## with fixed ropes either side. Fall in and you lose health and climb out
## where you started (level._check_falls).
func _crevasse(node: Node3D, cz: float, gap: float) -> void:
	_mountain_mats()
	var depth := 45.0
	var wide := width + 46.0
	var deep := Mat.flat(Color(0.02, 0.04, 0.08), 0.9, 0.0)
	Props.box(node, Vector3(-8.0, -depth, cz), Vector3(wide, 1.0, gap * 2.0), deep, true) # far, far down
	for zz0 in [cz + gap + 0.5, cz - gap - 0.5]: # invisible sheer walls: what you'd actually hit falling in
		var wall := Props.box(node, Vector3(-8.0, -depth * 0.5, zz0), Vector3(wide, depth, 1.0), null, true)
		for ch in wall.get_children():
			if ch is MeshInstance3D:
				ch.visible = false
	# The walls: not two flat sheets but a jumble of leaning ice slabs, each
	# row stepping in toward the middle as it drops, so the crack narrows into
	# a V and swallows the light. Deep blue near the lip, near black below.
	var ice_hi := Mat.flat(Color(0.38, 0.56, 0.72), 0.12, 0.0)
	var ice_mid := Mat.flat(Color(0.18, 0.36, 0.55), 0.1, 0.0)
	var ice_lo := Mat.flat(Color(0.04, 0.09, 0.16), 0.3, 0.0)
	for side in [1.0, -1.0]:
		var x := -8.0 - wide * 0.5
		while x < -8.0 + wide * 0.5:
			var w := rng.randf_range(1.6, 3.4)
			for k in 5:
				var inset := k * 0.75 + rng.randf_range(-0.35, 0.35)
				var zz: float = cz + side * (gap + 0.4 - inset)
				var h := rng.randf_range(8.0, 11.0)
				var slab := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(w + rng.randf_range(0.0, 0.8), h, rng.randf_range(1.0, 2.2))
				slab.mesh = bm
				slab.material_override = ice_hi if k == 0 else (ice_mid if k < 3 else ice_lo)
				slab.position = Vector3(x + w * 0.5, -k * 8.5 - h * 0.5 + 0.2, zz + side * bm.size.z * 0.5)
				slab.rotation = Vector3(side * rng.randf_range(0.05, 0.22), rng.randf_range(-0.12, 0.12), rng.randf_range(-0.08, 0.08))
				slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				node.add_child(slab)
			x += w
	# The lip: wind-sculpted snow cornices curling out over the drop, so the
	# edge is ragged and overhanging, never a straight line.
	for side2 in [1.0, -1.0]:
		var cx := -8.0 - wide * 0.5
		while cx < -8.0 + wide * 0.5:
			var cw := rng.randf_range(1.2, 3.0)
			var corn := MeshInstance3D.new()
			var cs := SphereMesh.new()
			cs.radius = 1.0
			cs.height = 1.0
			cs.radial_segments = 10
			cs.rings = 5
			corn.mesh = cs
			corn.material_override = _snow_mat
			corn.position = Vector3(cx + cw * 0.5, -0.05, cz + side2 * (gap - rng.randf_range(0.1, 0.7)))
			corn.scale = Vector3(cw * 0.75, rng.randf_range(0.35, 0.7), rng.randf_range(0.9, 1.6))
			node.add_child(corn)
			cx += cw * rng.randf_range(0.7, 1.0)
	for k in 10: # icicles hanging off the lip
		var x2 := rng.randf_range(-KERB - 6.0, KERB + 6.0)
		for zz2 in [cz + gap - 0.3, cz - gap + 0.3]:
			var ic := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = rng.randf_range(0.08, 0.18)
			cm.bottom_radius = 0.0
			cm.height = rng.randf_range(0.8, 2.4)
			ic.mesh = cm
			ic.material_override = ice_hi
			ic.position = Vector3(x2, -cm.height * 0.5 - 0.1, zz2)
			node.add_child(ic)
	# Cold mist breathing up out of the dark.
	var mist := CPUParticles3D.new()
	mist.amount = 60
	mist.lifetime = 7.0
	mist.preprocess = 7.0
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist.emission_box_extents = Vector3(wide * 0.45, 1.0, gap * 0.6)
	mist.direction = Vector3.UP
	mist.spread = 10.0
	mist.gravity = Vector3(0.15, 0.25, 0)
	mist.initial_velocity_min = 0.6
	mist.initial_velocity_max = 1.4
	mist.scale_amount_min = 2.5
	mist.scale_amount_max = 5.0
	var mq := QuadMesh.new()
	mq.size = Vector2(1, 1)
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.vertex_color_use_as_albedo = true
	mm.albedo_color = Color(0.6, 0.8, 1.0, 0.18)
	mq.material = mm
	mist.mesh = mq
	var mg := Gradient.new()
	mg.set_color(0, Color(1, 1, 1, 0.0))
	mg.add_point(0.3, Color(1, 1, 1, 1.0))
	mg.set_color(mg.get_point_count() - 1, Color(1, 1, 1, 0.0))
	mist.color_ramp = mg
	mist.position = Vector3(-8.0, -9.0, cz)
	node.add_child(mist)
	# The moan of wind down in the crack.
	if Sfx.streams.has("wind"):
		var moan := AudioStreamPlayer3D.new()
		moan.stream = Sfx.streams["wind"][0]
		moan.volume_db = -2.0
		moan.pitch_scale = 0.55
		moan.unit_size = 6.0
		moan.max_distance = 40.0
		moan.autoplay = true
		moan.position = Vector3(0, -6.0, cz)
		node.add_child(moan)
	# The ladder bridge: two ladders end to end, lying flat, lashed with rope.
	var alu := Mat.flat(Color(0.78, 0.8, 0.84), 0.3, 0.9)
	var rope := Mat.flat(Color(0.9, 0.35, 0.05), 0.6, 0.0)
	var span := gap * 2.0 + 2.4
	for x in [-0.27, 0.27]:
		Props.box(node, Vector3(x, 0.0, cz), Vector3(0.05, 0.07, span), alu, false)
	var z := cz + span * 0.5 - 0.15
	while z > cz - span * 0.5:
		Props.box(node, Vector3(0, 0.02, z), Vector3(0.56, 0.035, 0.04), alu, false)
		z -= 0.3
	var walk := Props.box(node, Vector3(0, -0.04, cz), Vector3(0.62, 0.08, span), alu, true) # what you actually walk on
	for ch in walk.get_children():
		if ch is MeshInstance3D:
			ch.visible = false
	Props.box(node, Vector3(0, 0.03, cz), Vector3(0.62, 0.05, 0.12), rope, false) # the lashing in the middle
	for x2 in [-0.7, 0.7]: # fixed-rope handrails, staked into the ice both sides
		for e in [1.0, -1.0]:
			Props.cylinder(node, Vector3(x2, 0.55, cz + e * (span * 0.5 + 0.4)), 0.035, 1.1, _bark_mat)
		Props.cylinder(node, Vector3(x2, 1.0, cz), 0.012, span + 0.8, rope, Vector3(PI / 2.0, 0, 0))
		# The rope rails are solid: chest-high invisible walls along the bridge,
		# so a stumble doesn't drop you in.
		var guard := Props.box(node, Vector3(x2, 0.7, cz), Vector3(0.1, 1.5, span + 0.8), null, true)
		for ch in guard.get_children():
			if ch is MeshInstance3D:
				ch.visible = false
	for d in [[-5.0, 0.9, 10.0], [-18.0, 1.6, 16.0]]: # a faint, cold glow welling up from far below
		var l := OmniLight3D.new()
		l.light_color = Color(0.25, 0.55, 1.0)
		l.light_energy = d[1]
		l.omni_range = d[2]
		l.position = Vector3(0, d[0], cz)
		node.add_child(l)
	info["crevasse"] = {"y": (node.transform * Vector3(0, 0, cz)).y, "respawn": node.transform * Vector3(0, 0.4, cz + gap + 2.5),
		"center": node.transform * Vector3(0, 0, cz), "gap": gap, "xf": node.transform, "cz": cz}


## A rock step across the trail: a 3.5 m sheer face with two fixed ladders.
## The far side slopes back down, so whatever is waiting up there can come at you.
func _rock_step(node: Node3D, z0: float) -> void:
	var rock := _facade_mat()
	var x0 := -(KERB + 3.5)
	var x1 := half_width + 7.0
	var cx := (x0 + x1) * 0.5
	var h := 3.5
	Props.box(node, Vector3(cx, h * 0.5, z0 - 3.0), Vector3(x1 - x0, h, 6.0), rock, true)
	Props.box(node, Vector3(cx, h + 0.15, z0 - 3.0), Vector3(x1 - x0, 0.3, 6.0), _snow_mat, false)
	var ramp := Props.box(node, Vector3(cx, h * 0.5 - 0.3, z0 - 6.0 - 4.0), Vector3(x1 - x0, 0.6, 8.6), rock, true)
	ramp.rotation.x = -atan2(h, 8.0)
	for x in [-4.0, 4.0]:
		_ladder(node, Vector3(x, 0.0, z0 + 0.05), h, 0.0)


## The open side of the trail: a snow berm, boulders and a rope fence at the
## lip of the drop, so you look out over the valley, lakes and ridges below.
func _mountain_ledge(z_start: float, w: float) -> void:
	_mountain_mats()
	var cz := z_start - w * 0.5
	var lip := half_width + 7.0
	var body := StaticBody3D.new() # invisible: nobody falls off the mountain
	body.collision_layer = Props.LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.0, 8.0, w + 0.4)
	cs.shape = bs
	body.add_child(cs)
	body.position = Vector3(lip, 4.0, cz)
	root.add_child(body)
	var berm := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 1.0
	bm.height = 1.0
	berm.mesh = bm
	berm.material_override = _snow_mat
	berm.position = Vector3(lip - 0.5, -0.1, cz)
	berm.scale = Vector3(1.4, 0.7, w * 0.5)
	root.add_child(berm)
	for k in rng.randi_range(1, 3):
		var b := MeshInstance3D.new()
		var rm := SphereMesh.new()
		rm.radius = 1.0
		rm.height = 1.6
		rm.radial_segments = 6
		rm.rings = 3
		b.mesh = rm
		b.material_override = _facade_mat()
		b.position = Vector3(lip - rng.randf_range(0.0, 2.0), 0.4, cz + rng.randf_range(-w * 0.4, w * 0.4))
		b.scale = Vector3(rng.randf_range(0.8, 1.6), rng.randf_range(0.7, 1.3), rng.randf_range(0.8, 1.8))
		b.rotation.y = rng.randf() * TAU
		root.add_child(b)
	var rope := Mat.flat(Color(0.9, 0.35, 0.05), 0.6, 0.0)
	var z := z_start
	while z > z_start - w:
		Props.cylinder(root, Vector3(lip - 1.0, 0.6, z), 0.04, 1.2, _bark_mat)
		Props.cylinder(root, Vector3(lip - 1.0, 1.1, z - 2.0), 0.015, 4.0, rope, Vector3(PI / 2.0, 0, 0))
		z -= 4.0
	if rng.randf() < 0.5:
		_pine(Vector3(lip - 1.5, 0, cz), rng.randf_range(4.0, 7.0))


## One crag: a low-poly, tilted rock spire with a snow cap.
## A cliff from cliffs.glb facing +z (toward the trail), positioned so its
## inner edge sits at x = edge (side -1: the cliff extends to -x, +1: to +x,
## 0: centred on edge). w_scale / h_scale stretch it.
func _cave_cliff(variant: int, edge: float, side: float, z: float, w_scale: float, h_scale: float, depth: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Props.model_mesh("cliffs.glb", "Cliff_%d" % variant)
	for si in mi.mesh.get_surface_count():
		var sm := mi.mesh.surface_get_material(si)
		mi.set_surface_override_material(si, _snow_mat if sm and sm.resource_name == "CliffSnow" else _cliff_rock())
	var ab := mi.mesh.get_aabb()
	mi.rotation.y = PI # the face looked down -z; now toward the trail
	mi.scale = Vector3(w_scale, h_scale, depth)
	# After the half turn, local +x points to world -x.
	var half := ab.size.x * 0.5 * w_scale
	var cx := -(ab.position.x + ab.size.x * 0.5) * w_scale # mesh centre offset, flipped
	mi.position = Vector3(edge + side * half - cx, -0.4, z)
	root.add_child(mi)
	return mi


func _crag(pos: Vector3, h: float, r: float, lean_side: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r * rng.randf_range(0.08, 0.3)
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = rng.randi_range(4, 7)
	cm.rings = 2
	mi.mesh = cm
	mi.material_override = _facade_mat()
	mi.position = pos + Vector3(0, h * 0.5 - 0.5, 0)
	mi.rotation = Vector3(rng.randf_range(-0.1, 0.1), rng.randf() * TAU, -lean_side * rng.randf_range(0.0, 0.12))
	root.add_child(mi)
	var cap := MeshInstance3D.new()
	var cc := CylinderMesh.new()
	cc.top_radius = cm.top_radius * 1.05
	cc.bottom_radius = lerpf(cm.top_radius, r, 0.3) * 1.05
	cc.height = h * 0.3
	cc.radial_segments = cm.radial_segments
	cc.rings = 1
	cap.mesh = cc
	cap.material_override = _snow_mat
	cap.position = Vector3(0, h * 0.35, 0)
	mi.add_child(cap)


func _pine(pos: Vector3, h: float) -> void:
	_mountain_mats()
	Props.cylinder(root, pos + Vector3(0, h * 0.2, 0), 0.18, h * 0.4, _bark_mat)
	for k in 4:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = h * (0.32 - k * 0.06)
		cm.height = h * 0.38
		cm.radial_segments = 9
		mi.mesh = cm
		mi.material_override = _pine_mat if k < 3 else _snow_mat
		mi.position = pos + Vector3(0, h * (0.3 + k * 0.17), 0)
		if k == 3:
			mi.scale = Vector3(0.45, 0.35, 0.45)
			mi.position.y = h * 0.92
		root.add_child(mi)
	var col := StaticBody3D.new()
	col.collision_layer = Props.LAYER_WORLD
	col.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.3
	cyl.height = h * 0.6
	cs.shape = cyl
	col.add_child(cs)
	col.position = pos + Vector3(0, h * 0.3, 0)
	root.add_child(col)


## An expedition tent: a ridge tent in high-vis orange, half buried in snow.
func _tent(pos: Vector3, yaw: float) -> void:
	_mountain_mats()
	var t := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 2.4
	cm.radial_segments = 3
	cm.rings = 1
	t.mesh = cm
	t.material_override = Mat.flat(Color(0.95, 0.4, 0.08), 0.7, 0.0)
	t.rotation = Vector3(0, yaw, PI / 2.0)
	t.rotate_object_local(Vector3.UP, PI / 2.0) # flat side down, ridge up
	t.position = pos + Vector3(0, 0.5, 0)
	root.add_child(t)
	var drift := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 0.8
	drift.mesh = sm
	drift.material_override = _snow_mat
	drift.position = pos + Vector3(0.6, 0.0, 0.3)
	drift.scale = Vector3(1.4, 0.6, 1.0)
	root.add_child(drift)
	var col := StaticBody3D.new()
	col.collision_layer = Props.LAYER_WORLD
	col.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.6, 1.2, 2.4)
	cs.shape = bs
	col.add_child(cs)
	col.position = pos + Vector3(0, 0.6, 0)
	col.rotation.y = yaw
	root.add_child(col)


func _flare(pos: Vector3) -> void:
	Props.box(root, pos + Vector3(0, 0.25, 0), Vector3(0.06, 0.5, 0.06), Mat.emissive(Color(1.0, 0.15, 0.08), 6.0), false)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.2, 0.1)
	l.light_energy = 2.2
	l.omni_range = 9.0
	l.position = pos + Vector3(0, 0.8, 0)
	l.set_script(preload("res://scripts/fx/flicker.gd"))
	root.add_child(l)


func _mountain_props(length: float) -> void:
	_mountain_mats()
	var rock := _facade_mat()
	var z := -6.0
	var crev_z := -length * 0.42 # the crevasse (see _ground): keep its ladder bridge and approaches clear
	while z > -length + 4.0:
		var x := rng.randf_range(-KERB + 2.0, KERB - 2.0)
		var kind := rng.randi() % 4
		if absf(z - crev_z) < 16.0:
			z -= rng.randf_range(9.0, 15.0)
			continue
		match kind:
			0: # boulder
				var b := Props.box(root, Vector3(x, 0.7, z), Vector3(rng.randf_range(1.2, 2.4), 1.6, rng.randf_range(1.2, 2.2)), rock, true)
				b.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
			1: # snowdrift
				var d := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = 1.6
				sm.height = 1.2
				d.mesh = sm
				d.material_override = _snow_mat
				d.position = Vector3(x, -0.1, z)
				d.scale = Vector3(1.6, 0.7, 1.0)
				root.add_child(d)
			2: # fallen pine
				var log := Props.cylinder(root, Vector3(x, 0.3, z), 0.3, rng.randf_range(4.0, 6.0), _bark_mat, Vector3(0, rng.randf() * TAU, PI / 2.0))
				log.name = "Log"
			3: # an abandoned expedition camp: tents, gear crates, a stove
				_tent(Vector3(x, 0, z), rng.randf() * TAU)
				Props.box(root, Vector3(x + 1.8, 0.35, z + 0.6), Vector3(0.9, 0.7, 0.6), Mat.surface("rusty_metal_02", 1.0, Color(0.55, 0.45, 0.15), 0.7, 0.6), true)
		z -= rng.randf_range(9.0, 15.0)
	# Blue glacier ice showing through the snow, and crevasse cracks.
	var ice := Mat.flat(Color(0.34, 0.5, 0.64), 0.16, 0.0)
	var crack := Mat.flat(Color(0.05, 0.12, 0.2), 0.3, 0.0)
	var iz := -8.0
	while iz > -length + 6.0:
		var p := Props.box(root, Vector3(rng.randf_range(-KERB + 3.0, KERB - 3.0), 0.01, iz), Vector3(rng.randf_range(3.0, 7.0), 0.02, rng.randf_range(2.0, 5.0)), ice, false)
		p.rotation.y = rng.randf() * TAU
		var cr := Props.box(root, Vector3(rng.randf_range(-KERB + 2.0, KERB - 2.0), 0.025, iz - 4.0), Vector3(rng.randf_range(2.0, 5.0), 0.02, 0.12), crack, false)
		cr.rotation.y = rng.randf_range(-0.6, 0.6)
		iz -= rng.randf_range(10.0, 18.0)
	# Prayer-flag lines strung across the trail, and fixed ropes along the cliffs.
	var flag_cols := [Color(0.85, 0.15, 0.1), Color(0.95, 0.8, 0.1), Color(0.2, 0.6, 0.25), Color(0.95, 0.95, 0.95), Color(0.15, 0.35, 0.8)]
	var lz := -10.0
	while lz > -length + 5.0:
		var y0 := rng.randf_range(4.0, 6.0)
		var span := (KERB + 3.0) * 2.0
		Props.cylinder(root, Vector3(0, y0, lz), 0.01, span, _bark_mat, Vector3(0, 0, PI / 2.0))
		for k in 18:
			var fx := -span * 0.5 + (k + 0.5) * span / 18.0
			var sag := (1.0 - pow(fx / (span * 0.5), 2.0)) * 0.8
			var f := Props.box(root, Vector3(fx, y0 - sag - 0.15, lz), Vector3(0.3, 0.3, 0.01), Mat.flat(flag_cols[k % flag_cols.size()], 0.8, 0.0), false)
			f.rotation.x = rng.randf_range(-0.4, 0.4)
		lz -= rng.randf_range(28.0, 40.0)
	for side in ([-1.0] if chapter.has("slope") else [-1.0, 1.0]):
		var rz := -3.0
		while rz > -length + 3.0:
			Props.cylinder(root, Vector3(side * (KERB + 1.6), 0.6, rz), 0.04, 1.2, _bark_mat) # stake
			Props.cylinder(root, Vector3(side * (KERB + 1.6), 1.1, rz - 3.0), 0.015, 6.0, Mat.flat(Color(0.9, 0.35, 0.05), 0.6, 0.0), Vector3(PI / 2.0, 0, 0)) # orange fixed rope
			rz -= 6.0
	var fz := -4.0
	var fs := 1.0
	while fz > -length:
		_flare(Vector3(fs * (KERB - 1.5), 0, fz))
		fs = -fs
		fz -= 16.0


## The Saint Veyra cache: a cave in the summit rock where the trail ends.
## Crystal light, research crates, a rack of prototype weapons, a case of
## combat serums, and the beacon (the chapter ends in here).
## Transform from root's space to the level's (root may be nested).
func _root_xf() -> Transform3D:
	var xf := root.transform
	var n := root.get_parent()
	while n != null and n != base:
		xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## The summit: a 16 m cliff across the end of the trail and one way up, two
## long fixed ladders side by side. The infected climb the face with you
## (level.gd starts them when you reach the foot). The cave is on top.
const SUMMIT_H := 16.0

func _summit_climb() -> void:
	_mountain_mats()
	var L: float = _seg["len"]
	var seg: Node3D = _seg["node"]
	var foot: Vector3 = seg.transform * Vector3(0, 0, -L + 8.0)
	var fwd := -seg.transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var cliff := Node3D.new()
	cliff.name = "Summit"
	base.add_child(cliff)
	cliff.transform = Transform3D(Basis(Vector3.UP, atan2(-fwd.x, -fwd.z)), foot)
	var prev := root
	root = cliff
	var CH := SUMMIT_H
	var rock := Mat.surface("concrete_wall_008", 6.0, Color(0.3, 0.32, 0.36))
	Props.box(root, Vector3(0, CH * 0.5 - 3.0, -22.0), Vector3(90.0, CH + 6.0, 44.0), rock, true) # the cliff and plateau
	Props.box(root, Vector3(0, CH + 0.06, -22.0), Vector3(90.0, 0.12, 44.0), _snow_mat, false)
	for x in [-34.0, -24.0, -14.0, -7.0, 7.0, 14.0, 24.0, 34.0]: # crags breaking up the face, clear of the ladders
		_crag(Vector3(x + rng.randf_range(-1.5, 1.5), -2.0, -1.5), CH * rng.randf_range(1.05, 1.5), rng.randf_range(3.5, 6.0), 0.0)
	# The climbing line: a frozen waterfall poured down the middle of the face.
	_icefall(CH)
	var climb := _interactable("IceClimb", Vector3(0, 1.2, 1.2), "ice_climb", "Draw your ice axes and climb", 0.0, true)
	climb.radius = 4.5
	for k in 4: # work lights bolted to the face, either side of the climbing line
		# (they used to hang right on the line, so the climber's camera went
		# straight through each one and the ice blew out to white)
		var side := -2.8 if k % 2 == 0 else 2.8
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.85, 0.6)
		lamp.light_energy = 0.9
		lamp.light_specular = 0.3
		lamp.omni_range = 7.0
		lamp.position = Vector3(side, 2.0 + k * 4.0, 1.4)
		root.add_child(lamp)
		Props.box(root, Vector3(side, 2.0 + k * 4.0, 0.3), Vector3(0.3, 0.2, 0.2), Mat.emissive(Color(1.0, 0.85, 0.6), 2.0), false)
	_sign("SAINT VEYRA CACHE  -  ICE FACE  -  16 M", Vector3(-6.5, 3.0, 0.3), 0.0, Color(1.0, 0.6, 0.2))
	info["summit"] = {"xf": cliff.transform, "h": CH}
	# The cave sits back from the cliff edge, on the plateau.
	var top := Node3D.new()
	top.name = "SummitTop"
	top.position = Vector3(0, CH, -9.0)
	cliff.add_child(top)
	root = top
	_cave(0.0)
	root = prev


## The summit icefall: a frozen waterfall, not a flat sheet. Bulging columns
## of translucent glacier-blue ice (lit from behind so they glow), frozen
## ripples across them, a fringe of icicles hanging off the lip, cauliflower
## ice at the foot, a fixed rope with anchors up the line, and cold mist
## rolling off it. None of it collides; the cliff box behind is the wall.
func _icefall(CH: float) -> void:
	var ice := StandardMaterial3D.new()
	ice.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Deep glacier blue, darker than the snow round it: it was glowing like a
	# lamp (emission, strong rim and backlight on a pale albedo). Now only a
	# trace of inner glow; the light it shows is what the lamps put on it.
	ice.albedo_color = Color(0.26, 0.47, 0.66, 0.84)
	ice.roughness = 0.2
	ice.metallic_specular = 0.6
	ice.rim_enabled = true
	ice.rim = 0.22
	ice.rim_tint = 0.6
	ice.emission_enabled = true
	ice.emission = Color(0.04, 0.12, 0.22)
	ice.emission_energy_multiplier = 0.25
	ice.backlight_enabled = true
	ice.backlight = Color(0.08, 0.18, 0.3)
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.as_normal_map = true
	nt.bump_strength = 8.0
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 5
	nt.noise = fn
	nt.seamless = true
	ice.normal_enabled = true
	ice.normal_texture = nt
	ice.uv1_scale = Vector3(1, 4, 1)
	var deep := ice.duplicate() as StandardMaterial3D # the old blue ice in the hollows
	deep.albedo_color = Color(0.1, 0.24, 0.42, 0.92)
	deep.emission = Color(0.02, 0.07, 0.15)
	# The backing sheet: dark blue ice glazed over the rock.
	var sheet := MeshInstance3D.new()
	var sbm := BoxMesh.new()
	sbm.size = Vector3(9.5, CH + 1.0, 0.3)
	sheet.mesh = sbm
	sheet.material_override = deep
	sheet.position = Vector3(0, CH * 0.5 - 0.5, 0.05)
	root.add_child(sheet)
	# Columns: where the water ran thickest, fat pillars that bulge and pinch.
	for k in 9:
		var x := -4.0 + k + rng.randf_range(-0.3, 0.3)
		var y := 0.0
		while y < CH:
			var hseg := rng.randf_range(1.6, 3.2)
			var col := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			var r := rng.randf_range(0.35, 0.7) * (1.0 - absf(x) * 0.06)
			cm.top_radius = r * rng.randf_range(0.7, 1.1)
			cm.bottom_radius = r * rng.randf_range(0.9, 1.3)
			cm.height = hseg
			cm.radial_segments = 7
			cm.rings = 2
			col.mesh = cm
			col.material_override = ice
			col.position = Vector3(x, y + hseg * 0.5, 0.2 + r * 0.45)
			col.scale = Vector3(1.0, 1.0, 0.55)
			col.rotation = Vector3(rng.randf_range(-0.06, 0.06), rng.randf() * TAU, rng.randf_range(-0.08, 0.08))
			col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(col)
			y += hseg * 0.85
	# Frozen ripples: low ridges across the flow, where it froze in pulses.
	for k in 14:
		var rip := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = rng.randf_range(0.12, 0.22)
		cap.height = rng.randf_range(2.0, 4.5)
		cap.radial_segments = 8
		rip.mesh = cap
		rip.material_override = ice
		rip.rotation.z = PI * 0.5 + rng.randf_range(-0.2, 0.2)
		rip.position = Vector3(rng.randf_range(-3.0, 3.0), rng.randf_range(1.0, CH - 1.0), 0.55)
		rip.scale = Vector3(1.0, 1.0, 0.6)
		rip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(rip)
	# The icicle fringe hanging off the lip, and a few long daggers.
	for k in 40:
		var ic := MeshInstance3D.new()
		var icm := CylinderMesh.new()
		var long := rng.randf() < 0.15
		icm.top_radius = rng.randf_range(0.06, 0.16) * (1.6 if long else 1.0)
		icm.bottom_radius = 0.0
		icm.height = rng.randf_range(2.5, 4.5) if long else rng.randf_range(0.4, 1.6)
		icm.radial_segments = 5
		icm.rings = 1
		ic.mesh = icm
		ic.material_override = ice
		ic.position = Vector3(rng.randf_range(-6.5, 6.5), CH - icm.height * 0.5 + 0.1, rng.randf_range(0.3, 1.1))
		ic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ic)
	# Cauliflower ice and spray-frozen boulders at the foot.
	for k in 10:
		var b := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = rng.randf_range(0.4, 0.9)
		sm.height = sm.radius * 1.4
		sm.radial_segments = 8
		sm.rings = 4
		b.mesh = sm
		b.material_override = ice
		b.position = Vector3(rng.randf_range(-4.5, 4.5), 0.1, rng.randf_range(0.6, 1.8))
		b.scale = Vector3(1.0, 0.7, 0.8)
		root.add_child(b)
	# A fixed rope up the line (left of centre), on anchors every 3 m.
	var rope := Mat.flat(Color(0.95, 0.3, 0.05), 0.6, 0.0)
	var steel := Mat.flat(Color(0.7, 0.72, 0.76), 0.3, 0.9)
	var y2 := 1.0
	var px := -2.2
	while y2 < CH - 0.5:
		var nx := px + rng.randf_range(-0.4, 0.4)
		var a0 := Vector3(px, y2, 0.75)
		var a1 := Vector3(nx, minf(y2 + 3.0, CH), 0.75)
		var seg := MeshInstance3D.new()
		var scm := CylinderMesh.new()
		scm.top_radius = 0.015
		scm.bottom_radius = 0.015
		scm.height = a0.distance_to(a1)
		scm.radial_segments = 5
		seg.mesh = scm
		seg.material_override = rope
		seg.position = (a0 + a1) * 0.5
		seg.rotation.z = -atan2(a1.x - a0.x, a1.y - a0.y)
		root.add_child(seg)
		var screw := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.025
		tm.outer_radius = 0.045
		screw.mesh = tm
		screw.material_override = steel
		screw.position = a0 + Vector3(0, 0, -0.05)
		screw.rotation.x = PI * 0.5
		root.add_child(screw)
		px = nx
		y2 += 3.0
	# Cold light inside the ice, so the columns glow from within.
	for k in 3:
		var gl := OmniLight3D.new()
		gl.light_color = Color(0.35, 0.7, 1.0)
		gl.light_energy = 0.45 # the climber's face passes within a metre of these: keep it a glow, not a hotspot
		gl.light_specular = 0.0
		gl.omni_range = 7.0
		gl.omni_attenuation = 1.6
		gl.position = Vector3(rng.randf_range(-2.5, 2.5), 3.0 + k * 5.0, -0.2)
		root.add_child(gl)
	# Mist rolling off the foot of the fall.
	var mist := CPUParticles3D.new()
	mist.amount = 40
	mist.lifetime = 6.0
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist.emission_box_extents = Vector3(5.0, 0.3, 1.0)
	mist.direction = Vector3(0, 0.3, 1)
	mist.spread = 30.0
	mist.initial_velocity_min = 0.2
	mist.initial_velocity_max = 0.6
	mist.gravity = Vector3.ZERO
	mist.scale_amount_min = 2.0
	mist.scale_amount_max = 4.0
	var mq := QuadMesh.new()
	mq.size = Vector2(1, 1)
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mm.albedo_color = Color(0.85, 0.92, 1.0, 0.08)
	mq.material = mm
	mist.mesh = mq
	mist.position = Vector3(0, 0.4, 1.4)
	root.add_child(mist)


func _cave(F: float = INF) -> void:
	_mountain_mats()
	if F == INF:
		F = -float(_seg["len"]) - 0.5
	var hw := half_width + 1.0
	var rock := Mat.surface("concrete_wall_008", 5.0, Color(0.28, 0.3, 0.34))
	var H := 26.0
	info["cave_mouth"] = _g(Vector3(0, 2.0, F)) # (dev --cavetest probes the view into it)
	info["cave_out"] = _g(Vector3(0, 1.7, F + 14.0))
	# The summit face with a cave mouth (5 m wide, 4.5 m high).
	# Collision for the summit face (kept invisible); the look is crags.
	for face in [Props.box(root, Vector3(-(hw + 2.5) * 0.5, H * 0.5, F - 1.0), Vector3(hw - 2.5, H, 2.0), rock, true),
			Props.box(root, Vector3((hw + 2.5) * 0.5, H * 0.5, F - 1.0), Vector3(hw - 2.5, H, 2.0), rock, true),
			Props.box(root, Vector3(0, 4.5 + (H - 4.5) * 0.5, F - 1.0), Vector3(5.0, H - 4.5, 2.0), rock, true)]:
		for ch in face.get_children():
			if ch is MeshInstance3D:
				ch.visible = false
	# The face itself: sculpted granite cliffs (cliffs.glb) turned to face the
	# trail, butting up to either side of the 5 m mouth, a third one sitting
	# on top of it as the lintel, and the summit rising behind. (Was faceted
	# 5-sided cones and a stretched low-poly sphere.)
	if Props.model_mesh("cliffs.glb", "Cliff_0") != null:
		# The two beside the mouth and the lintel are pressed shallow (the
		# chamber, 14 m wide, is right behind them); the outer ones are deep.
		_cave_cliff(0, -2.5, -1.0, F + 0.2, 1.0, 1.25, 0.1)
		_cave_cliff(2, 2.5, 1.0, F + 0.2, 1.0, 1.15, 0.1)
		_cave_cliff(1, -14.0, -1.0, F - 1.0, 1.0, 1.0, 1.0)
		_cave_cliff(3, 14.0, 1.0, F - 1.0, 1.0, 0.95, 1.0)
		var top := _cave_cliff(3, 0.0, 0.0, F + 0.2, 0.42, 0.75, 0.1) # over the mouth
		top.position.y = 4.85
		var back := _cave_cliff(1, 0.0, 0.0, F - 15.0, 1.6, 1.3, 1.0) # the summit, behind the chamber
		back.position.y = 6.0
	else:
		for sd in [-1.0, 1.0]:
			_crag(Vector3(sd * 11.8, 0, F - 3.0), rng.randf_range(30.0, 38.0), 9.0, -sd)
	# Rubble at the foot of the mouth.
	for sd in [-1.0, 1.0]:
		var rb := Props.model_mesh("rocks.glb", "Rock_%d" % (1 if sd < 0 else 3))
		if rb:
			var r := MeshInstance3D.new()
			r.mesh = rb
			r.material_override = rock
			r.position = Vector3(sd * 3.9, -0.2, F + 0.8)
			r.rotation.y = rng.randf() * TAU
			r.scale = Vector3.ONE * 0.55
			root.add_child(r)
	for k in 7: # icicles hanging from the lintel
		var ic := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.08
		cm.bottom_radius = 0.0
		cm.height = rng.randf_range(0.5, 1.3)
		ic.mesh = cm
		ic.material_override = Mat.flat(Color(0.48, 0.63, 0.78), 0.12, 0.0)
		ic.position = Vector3(-2.1 + k * 0.7, 4.6 - cm.height * 0.5, F + 0.05)
		root.add_child(ic)
	_flare(Vector3(-3.2, 0, F + 1.0))
	_flare(Vector3(3.2, 0, F + 1.0))
	# The survey team froze the cache door shut: break the ice (hold E).
	# Glacial ice, not a flat slab: translucent and frosted, rippled by a
	# noise normal map, lit from behind by a cold glow in the cave, with
	# crystal shards pushing out round its rim so the edge is ragged.
	var ice_mat := StandardMaterial3D.new()
	ice_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ice_mat.albedo_color = Color(0.32, 0.53, 0.72, 0.7)
	ice_mat.roughness = 0.18
	ice_mat.metallic_specular = 0.6
	ice_mat.rim_enabled = true
	ice_mat.rim = 0.25
	ice_mat.rim_tint = 0.7
	ice_mat.emission_enabled = true
	ice_mat.emission = Color(0.05, 0.14, 0.25)
	ice_mat.emission_energy_multiplier = 0.3
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.as_normal_map = true
	nt.bump_strength = 6.0
	var fn := FastNoiseLite.new()
	fn.frequency = 0.02
	fn.fractal_octaves = 4
	nt.noise = fn
	ice_mat.normal_enabled = true
	ice_mat.normal_texture = nt
	ice_mat.normal_scale = 0.8
	ice_mat.uv1_scale = Vector3(2, 2, 2)
	var ice_wall := Props.box(root, Vector3(0, 2.25, F - 1.0), Vector3(5.0, 4.5, 1.6), ice_mat, true)
	ice_wall.name = "IceSeal"
	info["ice_seal"] = ice_wall
	var shard_mat := ice_mat.duplicate() as StandardMaterial3D
	shard_mat.albedo_color = Color(0.42, 0.62, 0.8, 0.8)
	for k in 16: # crystals round the rim (children of the seal: they go when it breaks)
		var t := float(k) / 16.0
		var edge_p: Vector2
		if t < 0.3:
			edge_p = Vector2(-2.5, lerpf(-2.25, 2.25, t / 0.3))
		elif t < 0.5:
			edge_p = Vector2(lerpf(-2.5, 2.5, (t - 0.3) / 0.2), 2.25)
		elif t < 0.8:
			edge_p = Vector2(2.5, lerpf(2.25, -2.25, (t - 0.5) / 0.3))
		else:
			edge_p = Vector2(lerpf(2.5, -2.5, (t - 0.8) / 0.2), -2.25)
		var cr := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(rng.randf_range(0.3, 0.7), rng.randf_range(0.8, 1.8), rng.randf_range(0.3, 0.7))
		cr.mesh = pm
		cr.material_override = shard_mat
		ice_wall.add_child(cr)
		cr.position = Vector3(edge_p.x * 0.92, edge_p.y * 0.92, rng.randf_range(0.2, 0.9))
		cr.rotation = Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, atan2(-edge_p.x, edge_p.y) + rng.randf_range(-0.5, 0.5))
	var cave_glow := OmniLight3D.new() # light inside the cave, shining through the ice
	cave_glow.light_color = Color(0.4, 0.75, 1.0)
	cave_glow.light_energy = 1.1
	cave_glow.omni_range = 7.0
	cave_glow.position = Vector3(0, 2.2, -2.2)
	ice_wall.add_child(cave_glow)
	var seal_it := _interactable("IceSealUse", Vector3(0, 1.2, F + 0.6), "ice_seal", "Break the ice seal on the cache (hold E)", 3.0)
	seal_it.radius = 3.0
	# The chamber: 14 m wide, 12 m deep, 5.5 m high.
	var cz := F - 8.0
	Props.box(root, Vector3(-7.5, 3.0, cz), Vector3(1.0, 6.0, 13.0), rock, true)
	Props.box(root, Vector3(7.5, 3.0, cz), Vector3(1.0, 6.0, 13.0), rock, true)
	if chapter.get("deep_cave", false): # a passage on the right of the back wall leads deeper into the mountain
		Props.box(root, Vector3(-1.75, 3.0, cz - 6.5), Vector3(12.5, 6.0, 1.0), rock, true)
		Props.box(root, Vector3(7.5, 3.0, cz - 6.5), Vector3(1.0, 6.0, 1.0), rock, true)
		Props.box(root, Vector3(5.75, 4.6, cz - 6.5), Vector3(2.5, 2.8, 1.0), rock, true)
	else:
		Props.box(root, Vector3(0, 3.0, cz - 6.5), Vector3(16.0, 6.0, 1.0), rock, true)
	Props.box(root, Vector3(0, 5.9, cz), Vector3(16.0, 0.8, 13.0), rock, true)
	Props.box(root, Vector3(0, 0.01, cz), Vector3(14.0, 0.04, 12.0), Mat.surface("concrete_wall_008", 3.0, Color(0.22, 0.23, 0.25)), false)
	# Glowing crystals and icicles.
	var crystal := Mat.emissive(Color(0.3, 0.85, 1.0), 3.0)
	for i in 14:
		var c := Props.box(root, Vector3(rng.randf_range(-6.5, 6.5), rng.randf_range(0.2, 0.6), cz + rng.randf_range(-5.5, 5.5)),
			Vector3(0.18, rng.randf_range(0.5, 1.4), 0.18), crystal, false)
		c.rotation = Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5))
		if absf(c.position.x) < 3.0 and absf(c.position.z - cz) < 3.0:
			c.position.x += 4.0 * signf(c.position.x + 0.01)
	for i in 6:
		var l := OmniLight3D.new()
		l.light_color = Color(0.4, 0.85, 1.0)
		l.light_energy = 1.6
		l.omni_range = 7.0
		l.position = Vector3(rng.randf_range(-5.0, 5.0), 1.5, cz + rng.randf_range(-4.5, 4.5))
		root.add_child(l)
	# Research crates and a work light.
	var steel := Mat.surface("rusty_metal_02", 1.0, Color(0.5, 0.52, 0.55), 0.8, 0.7)
	for p in [Vector3(-5.5, 0.5, cz + 4.0), Vector3(-5.8, 0.5, cz + 2.6), Vector3(5.6, 0.5, cz + 4.2), Vector3(-5.6, 1.4, cz + 3.4)]:
		Props.box(root, p, Vector3(1.0, 1.0, 1.0), steel, true)
	_sign("SAINT VEYRA  -  FIELD CACHE K", Vector3(0, 4.4, cz - 5.9), 0.0, Color(0.4, 0.9, 1.0))
	# The prototype weapon rack on the back wall.
	var rack: Array = chapter.get("cave_rack", [])
	Props.box(root, Vector3(0, 1.4, cz - 5.9), Vector3(9.0, 1.6, 0.08), steel, false)
	for i in rack.size():
		var x := -3.6 + 7.2 * float(i) / maxf(1.0, rack.size() - 1.0)
		var id: String = rack[i]
		var it := _interactable("CaveRack%d" % i, Vector3(x, 1.3, cz - 5.7), "weapon", "Take the prototype " + Catalog.item_name(id), 0.0, true, {"weapon": id})
		it.radius = 1.8
		var gun := ViewModel.new()
		gun.display = true
		gun.set_weapon(id)
		gun.basis = Basis(Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)).scaled(Vector3.ONE * 1.4)
		gun.position = Vector3(0, -0.1, 0.1)
		it.add_child(gun)
	var rl := SpotLight3D.new()
	rl.light_energy = 4.0
	rl.spot_range = 7.0
	rl.spot_angle = 50.0
	rl.position = Vector3(0, 4.8, cz - 3.0)
	rl.rotation = Vector3(-1.1, 0, 0)
	root.add_child(rl)
	# The serum case on a table: three injectors, one each.
	var sk: Dictionary = preload("res://scripts/actors/humanoid.gd").kit("res://assets/models/serum.glb")
	var table := Vector3(4.6, 0.0, cz - 1.0)
	Props.box(root, table + Vector3(0, 0.45, 0), Vector3(1.6, 0.9, 0.9), steel, true)
	if sk.has("Case_0"):
		var case_mi := MeshInstance3D.new()
		case_mi.mesh = sk["Case_0"]
		case_mi.position = table + Vector3(0, 0.9, 0)
		case_mi.scale = Vector3.ONE * 2.0
		root.add_child(case_mi)
	var kinds := [["adrenal", Color(0.3, 1.0, 0.4)], ["titan", Color(0.3, 0.6, 1.0)], ["fury", Color(1.0, 0.25, 0.15)]]
	for i in 3:
		var kd: Array = kinds[i]
		var it := _interactable("Serum%d" % i, table + Vector3(-0.35 + i * 0.35, 1.05, 0.0), "serum",
			"Inject the %s serum" % String(kd[0]).to_upper() + (" (+35% speed)" if kd[0] == "adrenal" else (" (half damage taken)" if kd[0] == "titan" else " (+60% damage)")), 0.6, true, {"serum": kd[0]})
		it.radius = 1.4
		if sk.has("Serum_0"):
			var mi := MeshInstance3D.new()
			mi.mesh = sk["Serum_0"]
			mi.scale = Vector3.ONE * 2.2
			var glow := StandardMaterial3D.new()
			glow.albedo_color = kd[1]
			glow.emission_enabled = true
			glow.emission = kd[1]
			glow.emission_energy_multiplier = 5.0
			for si in mi.mesh.get_surface_count():
				var m := mi.mesh.surface_get_material(si)
				if m and m.resource_name == "SerumGlow":
					mi.set_surface_override_material(si, glow)
			it.add_child(mi)
		var sl := OmniLight3D.new()
		sl.light_color = kd[1]
		sl.light_energy = 0.8
		sl.omni_range = 1.5
		sl.position = Vector3(0, 0.3, 0)
		it.add_child(sl)
	# The beacon and the end zone: the whole chamber (or, with the deep
	# cave, the control room at the bottom of it).
	info["end_zone"] = _root_xf() * AABB(Vector3(-7.0, -1.0, cz - 6.0), Vector3(14.0, 5.0, 12.0))
	var bp := Vector3(-3.0, 0, cz - 2.0)
	if chapter.get("deep_cave", false):
		# The cache chamber is the checkpoint: a wipe after the ice is down
		# restarts the team here.
		var cps: Array = []
		for k in 4:
			cps.append(_root_xf() * Vector3(-2.0 + k * 1.3, 0.2, cz + 3.5))
		info["checkpoint_spawns"] = cps
		bp = _deep_cave(cz, rock)
	Props.cylinder(root, bp + Vector3(0, 0.6, 0), 0.08, 1.2, steel)
	var head_mat := Mat.emissive(Color(1.0, 0.15, 0.08), 0.2).duplicate() as StandardMaterial3D
	var head := Props.box(root, bp + Vector3(0, 1.3, 0), Vector3(0.35, 0.3, 0.35), head_mat, false)
	var it2 := _interactable("Beacon", bp + Vector3(0, 1.0, 0), "beacon", "Light the beacon (everyone must be in the cave)" if not chapter.get("deep_cave", false) else "Light the beacon (everyone in the control room)", 1.5)
	if chapter.get("deep_cave", false):
		it2.enabled = false # after the intel is downloaded
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.2, 0.1)
	light.light_energy = 0.0
	light.omni_range = 14.0
	light.position = bp + Vector3(0, 1.6, 0)
	root.add_child(light)
	info["beacon"] = {"node": it2, "head": head, "mat": head_mat, "light": light}


## The deep cave behind the cache (The Ascent): a 25 m passage, a great
## dark cavern of rock columns and crystal where blind Listeners wander, a
## second passage, and the survey team's control room: the intel terminal and
## the beacon. Coordinates are in the summit-top frame (cz = the cache
## chamber's centre). Returns the beacon's position.
func _deep_cave(cz: float, rock: Material) -> Vector3:
	var dark_rock := Mat.surface("concrete_wall_008", 4.0, Color(0.16, 0.17, 0.2))
	var floor_mat := Mat.surface("concrete_wall_008", 3.0, Color(0.13, 0.13, 0.15), 0.85)
	var crystal := Mat.emissive(Color(0.3, 0.85, 1.0), 2.5)
	var steel := Mat.surface("rusty_metal_02", 1.0, Color(0.42, 0.44, 0.47), 0.7, 0.7)
	var z0 := cz - 7.0 # the back wall of the chamber
	# Passage A: from the chamber's back-right doorway straight in.
	var ax := 5.75
	var a1 := z0 - 25.0
	_cave_hall(Vector3(ax, 0, (z0 + a1) * 0.5), Vector3(3.2, 3.4, z0 - a1), dark_rock, floor_mat)
	# The cavern: 24 x 28 m, 9 m high.
	var c0 := a1
	var c1 := a1 - 28.0
	var cxm := 2.0
	var cw := 24.0
	var ch := 9.0
	var ccz := (c0 + c1) * 0.5
	Props.box(root, Vector3(cxm, -0.25, ccz), Vector3(cw + 2.0, 0.5, c0 - c1 + 2.0), floor_mat, true)
	Props.box(root, Vector3(cxm, ch + 0.5, ccz), Vector3(cw + 2.0, 1.0, c0 - c1 + 2.0), dark_rock, true)
	Props.box(root, Vector3(cxm - cw * 0.5 - 0.5, ch * 0.5, ccz), Vector3(1.0, ch, c0 - c1 + 2.0), dark_rock, true)
	Props.box(root, Vector3(cxm + cw * 0.5 + 0.5, ch * 0.5, ccz), Vector3(1.0, ch, c0 - c1 + 2.0), dark_rock, true)
	var bx := -5.0 # passage B leaves the far wall here
	_wall_with_gap(c0 + 0.5, cxm - cw * 0.5 - 1.0, cxm + cw * 0.5 + 1.0, ax, 3.2, 3.4, ch, dark_rock)
	_wall_with_gap(c1 - 0.5, cxm - cw * 0.5 - 1.0, cxm + cw * 0.5 + 1.0, bx, 3.2, 3.4, ch, dark_rock)
	# Rock columns (cover to creep between), stalactites, crystals, a black pool.
	var columns := [Vector3(-4.0, 0, c0 - 6.0), Vector3(6.5, 0, c0 - 9.0), Vector3(-1.0, 0, c0 - 14.0), Vector3(9.5, 0, c0 - 17.0),
		Vector3(-7.0, 0, c0 - 19.0), Vector3(3.0, 0, c0 - 22.0), Vector3(11.0, 0, c0 - 4.0)]
	for cp in columns:
		var col := Props.box(root, cp + Vector3(0, ch * 0.5, 0), Vector3(1.6, ch, 1.6), rock, true, rng.randf() * TAU)
		col.scale = Vector3(rng.randf_range(0.8, 1.4), 1.0, rng.randf_range(0.8, 1.4))
		for k in 3:
			var g := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.0 if k == 0 else 1.1
			cm.bottom_radius = 1.3 if k == 0 else 0.0
			cm.height = rng.randf_range(1.5, 3.0)
			cm.radial_segments = 6
			g.mesh = cm
			g.material_override = rock
			g.position = cp + Vector3(rng.randf_range(-0.3, 0.3), cm.height * 0.5 if k == 0 else ch - cm.height * 0.5, rng.randf_range(-0.3, 0.3))
			root.add_child(g)
	for i in 22: # stalactites
		var st := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = rng.randf_range(0.15, 0.45)
		sm.bottom_radius = 0.0
		sm.height = rng.randf_range(0.8, 3.0)
		sm.radial_segments = 5
		st.mesh = sm
		st.material_override = dark_rock
		st.position = Vector3(cxm + rng.randf_range(-cw * 0.45, cw * 0.45), ch - sm.height * 0.5, rng.randf_range(c1 + 1.0, c0 - 1.0))
		root.add_child(st)
	for i in 26:
		var cr := Props.box(root, Vector3(cxm + rng.randf_range(-cw * 0.47, cw * 0.47), rng.randf_range(0.2, 0.5), rng.randf_range(c1 + 1.0, c0 - 1.0)),
			Vector3(0.16, rng.randf_range(0.4, 1.2), 0.16), crystal, false)
		cr.rotation = Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5))
	var pool := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(7.0, 5.0)
	pool.mesh = pm
	pool.material_override = Mat.flat(Color(0.01, 0.02, 0.03), 0.02, 0.3)
	pool.position = Vector3(cxm + 6.0, 0.03, c0 - 12.0)
	root.add_child(pool)
	for lp in [Vector3(cxm - 6.0, 1.2, c0 - 8.0), Vector3(cxm + 7.0, 1.0, c0 - 12.0), Vector3(cxm, 1.2, c0 - 20.0), Vector3(cxm - 8.0, 1.0, c1 + 3.0)]:
		var l := OmniLight3D.new() # faint crystal glow: you'll want your flashlight
		l.light_color = Color(0.35, 0.8, 1.0)
		l.light_energy = 0.9
		l.omni_range = 7.5
		l.position = lp
		root.add_child(l)
	# Where the Listeners wander.
	var homes: Array = []
	for hp in [Vector3(cxm - 5.0, 0.1, c0 - 9.0), Vector3(cxm + 5.0, 0.1, c0 - 6.0), Vector3(cxm + 2.0, 0.1, c0 - 16.0),
			Vector3(cxm - 7.0, 0.1, c0 - 23.0), Vector3(cxm + 8.0, 0.1, c0 - 22.0), Vector3(cxm - 2.0, 0.1, c0 - 25.0)]:
		homes.append(_root_xf() * hp)
	info["listener_homes"] = homes
	info["deep_cave_entry"] = _root_xf() * Vector3(ax, 0.5, c0)
	info["deep_cave_door"] = _root_xf() * Vector3(ax, 1.6, z0 + 4.0) # in the cache chamber, looking down passage A
	_sign("SURVEY TUNNEL K-2  -  CONTROL ROOM >", Vector3(ax - 1.55, 2.4, z0 - 3.0), PI * 0.5, Color(1.0, 0.6, 0.2))
	# Frame the doorway so it reads as a way in, not a dark patch of wall:
	# steel posts and a header in hazard orange, and a caged lamp over it.
	var frame_mat := Mat.flat(Color(0.9, 0.5, 0.1), 0.45, 0.6)
	for sx in [-1.0, 1.0]:
		Props.box(root, Vector3(ax + sx * 1.33, 1.6, z0 + 1.1), Vector3(0.18, 3.2, 0.18), frame_mat, false)
	Props.box(root, Vector3(ax, 3.29, z0 + 1.1), Vector3(2.84, 0.18, 0.18), frame_mat, false)
	Props.box(root, Vector3(ax, 3.55, z0 + 1.2), Vector3(0.35, 0.18, 0.2), Mat.emissive(Color(1.0, 0.75, 0.45), 3.0), false)
	var door_lamp := OmniLight3D.new()
	door_lamp.light_color = Color(1.0, 0.75, 0.45)
	door_lamp.light_energy = 1.4
	door_lamp.omni_range = 6.0
	door_lamp.position = Vector3(ax, 3.3, z0 + 1.5) # spills into the mouth of the passage and onto the chamber floor
	root.add_child(door_lamp)
	# Passage B to the control room.
	var b1 := c1 - 16.0
	_cave_hall(Vector3(bx, 0, (c1 + b1) * 0.5), Vector3(3.2, 3.4, c1 - b1), dark_rock, floor_mat)
	# The control room: steel-panelled, 14 x 12 m.
	var r0 := b1
	var r1 := b1 - 12.0
	var rcx := -5.0
	var rw := 14.0
	var rh := 4.5
	var rcz := (r0 + r1) * 0.5
	var panel := Mat.surface("concrete_wall_008", 2.0, Color(0.32, 0.34, 0.37), 0.6, 0.3)
	Props.box(root, Vector3(rcx, -0.25, rcz), Vector3(rw + 2.0, 0.5, r0 - r1 + 2.0), Mat.surface("corrugated_iron_02", 1.5, Color(0.3, 0.31, 0.33), 0.7, 0.6), true)
	Props.box(root, Vector3(rcx, rh + 0.25, rcz), Vector3(rw + 2.0, 0.5, r0 - r1 + 2.0), panel, true)
	Props.box(root, Vector3(rcx - rw * 0.5 - 0.5, rh * 0.5, rcz), Vector3(1.0, rh, r0 - r1 + 2.0), panel, true)
	Props.box(root, Vector3(rcx + rw * 0.5 + 0.5, rh * 0.5, rcz), Vector3(1.0, rh, r0 - r1 + 2.0), panel, true)
	Props.box(root, Vector3(rcx, rh * 0.5, r1 - 0.5), Vector3(rw + 2.0, rh, 1.0), panel, true)
	_wall_with_gap(r0 + 0.5, rcx - rw * 0.5 - 1.0, rcx + rw * 0.5 + 1.0, bx, 3.2, 3.4, rh, panel)
	# Consoles along the back wall, a map table, dead screens and one live one.
	for k in 4:
		var x := rcx - 4.5 + k * 3.0
		Props.box(root, Vector3(x, 0.5, r1 + 0.8), Vector3(2.4, 1.0, 0.9), steel, true)
		Props.box(root, Vector3(x, 1.6, r1 + 0.35), Vector3(2.0, 1.0, 0.08), Mat.emissive(Color(0.2, 0.6, 0.9), 0.6 if k != 1 else 2.0), false)
	Props.box(root, Vector3(rcx, 0.45, rcz + 1.0), Vector3(3.2, 0.9, 1.8), steel, true)
	Props.box(root, Vector3(rcx, 0.92, rcz + 1.0), Vector3(3.0, 0.04, 1.6), Mat.emissive(Color(0.25, 0.9, 0.6), 1.2), false)
	_sign("SAINT VEYRA  -  SURVEY CONTROL", Vector3(rcx, 3.6, r1 + 0.05), 0.0, Color(0.4, 0.9, 1.0))
	var intel := _interactable("Intel", Vector3(rcx - 1.5, 1.2, r1 + 1.5), "intel", "Download the survey team's intel (hold E)", 4.0)
	intel.radius = 2.4
	info["intel"] = intel
	for lx in [rcx - 4.0, rcx + 4.0]:
		var rl := OmniLight3D.new()
		rl.light_color = Color(0.85, 0.92, 1.0)
		rl.light_energy = 1.6
		rl.omni_range = 9.0
		rl.position = Vector3(lx, rh - 0.5, rcz)
		rl.add_to_group("flicker")
		root.add_child(rl)
		Props.box(root, Vector3(lx, rh - 0.05, rcz), Vector3(1.6, 0.06, 0.3), Mat.emissive(Color(0.85, 0.92, 1.0), 3.0), false)
	info["end_zone"] = _root_xf() * AABB(Vector3(rcx - rw * 0.5 + 0.3, -1.0, r1 + 0.3), Vector3(rw - 0.6, 5.0, r0 - r1 - 0.6))
	# Indoors (no snow, thin fog): the cache chamber and everything past it.
	info["indoor_zones"] = [_root_xf() * AABB(Vector3(-13.0, -1.0, r1 - 1.0), Vector3(30.0, 11.0, cz + 5.0 - (r1 - 1.0)))]
	# Off the route but in play: the out-of-bounds check lets you be in here.
	if not info.has("play_zones"):
		info["play_zones"] = []
	info["play_zones"].append(_root_xf() * AABB(Vector3(-16.0, -4.0, r1 - 4.0), Vector3(36.0, 20.0, cz + 8.0 - (r1 - 4.0))))
	# Keep all of it inside the play area (out-of-bounds checks).
	var b: AABB = info["bounds"]
	for corner in [Vector3(cxm - cw, -3.0, c1 - 20.0), Vector3(cxm + cw, 14.0, c1 - 20.0), Vector3(rcx - rw, -3.0, r1 - 10.0), Vector3(rcx + rw, 14.0, r1 - 10.0)]:
		b = b.expand(_root_xf() * corner)
	info["bounds"] = b
	# From outside: the mountain closes over all of it. The rock is hollowed
	# out wherever the cave runs through it (passages, cavern, control room),
	# or its crags would stand across the passages: open to walk through but
	# looking like a dead end.
	var holes := [AABB(Vector3(ax - 1.7, -0.2, a1 - 0.5), Vector3(3.4, 3.7, z0 - a1 + 1.0)),
		AABB(Vector3(cxm - cw * 0.5, -0.2, c1), Vector3(cw, ch + 0.2, c0 - c1)),
		AABB(Vector3(bx - 1.7, -0.2, b1 - 0.5), Vector3(3.4, 3.7, c1 - b1 + 1.0)),
		AABB(Vector3(rcx - rw * 0.5, -0.2, r1), Vector3(rw, rh + 0.2, r0 - r1)),
		AABB(Vector3(-7.0, -0.2, cz - 6.0), Vector3(14.0, 5.5, 12.0))] # and the cache chamber
	var cm_mesh := Props.model_mesh("cliffs.glb", "Cliff_3")
	if cm_mesh:
		for spec in [[Vector3(4.0, -1.0, a1 + 6.0), Vector3(2.4, 1.0, 3.2)], [Vector3(-2.0, -1.0, c1 - 4.0), Vector3(2.4, 1.1, 2.6)]]:
			var mi := MeshInstance3D.new()
			mi.position = spec[0]
			mi.scale = spec[1]
			mi.mesh = Props.carve(cm_mesh, mi.transform, holes)
			for si in mi.mesh.get_surface_count():
				var sm2 := mi.mesh.surface_get_material(si)
				mi.set_surface_override_material(si, _snow_mat if sm2 and sm2.resource_name == "CliffSnow" else _cliff_rock())
			root.add_child(mi)
	return Vector3(rcx + 3.5, 0, rcz - 2.0)


## A rock passage along -z: floor, two walls and a low ceiling.
func _cave_hall(center: Vector3, size: Vector3, wall: Material, floor_mat: Material) -> void:
	var w := size.x
	var h := size.y
	var l := size.z
	Props.box(root, center + Vector3(0, -0.25, 0), Vector3(w + 2.0, 0.5, l + 0.2), floor_mat, true)
	Props.box(root, center + Vector3(0, h + 0.4, 0), Vector3(w + 2.0, 0.8, l + 0.2), wall, true)
	for sd in [-1.0, 1.0]:
		Props.box(root, center + Vector3(sd * (w * 0.5 + 0.5), h * 0.5, 0), Vector3(1.0, h, l + 0.2), wall, true)
	for k in int(l / 6.0): # dim work lamps strung along it
		var l2 := OmniLight3D.new()
		l2.light_color = Color(1.0, 0.7, 0.4)
		l2.light_energy = 0.7
		l2.omni_range = 5.0
		l2.position = center + Vector3(w * 0.5 - 0.3, h - 0.4, l * 0.5 - 3.0 - k * 6.0)
		root.add_child(l2)
		Props.box(root, l2.position + Vector3(0.1, 0.15, 0), Vector3(0.15, 0.12, 0.15), Mat.emissive(Color(1.0, 0.7, 0.4), 2.5), false)


## A wall across -z at z, from x_lo to x_hi, height h, with a gap gw wide and
## gh tall centred on x = gx.
func _wall_with_gap(z: float, x_lo: float, x_hi: float, gx: float, gw: float, gh: float, h: float, mat: Material) -> void:
	var g0 := gx - gw * 0.5
	var g1 := gx + gw * 0.5
	Props.box(root, Vector3((x_lo + g0) * 0.5, h * 0.5, z), Vector3(g0 - x_lo, h, 1.0), mat, true)
	Props.box(root, Vector3((g1 + x_hi) * 0.5, h * 0.5, z), Vector3(x_hi - g1, h, 1.0), mat, true)
	Props.box(root, Vector3(gx, (gh + h) * 0.5, z), Vector3(gw, h - gh, 1.0), mat, true)


func _mars_plot(side: float, z_start: float, w: float) -> void:
	var cz := z_start - w * 0.5
	var h := _building_height()
	Props.box(root, Vector3(side * (KERB + 16.0), h * 0.5, cz), Vector3(8.0, h, w + 0.5), _facade_mat(), true)
	var r := rng.randf()
	if r < 0.35 and w >= 11.5:
		Props.model(root, "mars.glb", "Hab_0", Vector3(side * (KERB + 4.5), 0, cz), 0.0, 1.0, Vector3(4.2, 4.3, 11.0))
		info["roof_points"].append(_g(Vector3(side * (KERB + 3.0), 4.4, cz)))
	elif r < 0.6 and w >= 10.0:
		Props.model(root, "mars.glb", "Dome_0", Vector3(side * (KERB + 6.0), 0, cz), rng.randf() * TAU, 1.0, Vector3(4.6, 4.6, 0), true)
		var l := OmniLight3D.new()
		l.light_color = Color(0.55, 1.0, 0.6) # grow lights still on inside
		l.light_energy = 1.5
		l.omni_range = 9.0
		l.position = Vector3(side * (KERB + 6.0), 2.0, cz)
		root.add_child(l)
	elif r < 0.8:
		for k in 3:
			Props.model(root, "mars.glb", "Solar_0", Vector3(side * (KERB + 3.0 + k * 3.0), 0, cz + rng.randf_range(-2, 2)), 0.0 if side > 0 else PI, 1.0, Vector3(0.3, 2.4, 0.3), true)
	else:
		for k in 3:
			Props.model(root, "mars.glb", "MarsRock_%d" % k, Vector3(side * (KERB + rng.randf_range(2.0, 8.0)), 0, cz + rng.randf_range(-w * 0.35, w * 0.35)), rng.randf() * TAU, rng.randf_range(1.0, 2.2), Vector3(1.6, 1.0, 1.6), true)


## In the path: abandoned rovers, scattered rocks, a comms mast now and then.
func _mars_props(length: float) -> void:
	for i in int(chapter.get("cars", 3)):
		var x := rng.randf_range(-5.0, 5.0)
		var z := rng.randf_range(-length + 10.0, -10.0)
		if _is_free(x, z, 3.0):
			Props.model(root, "mars.glb", "Rover_0", Vector3(x, 0, z), rng.randf() * TAU, 1.0, Vector3(3.2, 2.2, 4.8))
			_seg["occupied"].append([x, z, 3.0])
	for i in 6:
		var x := rng.randf_range(-KERB + 1.0, KERB - 1.0)
		var z := rng.randf_range(-length + 4.0, -4.0)
		if _is_free(x, z, 1.2):
			Props.model(root, "mars.glb", "MarsRock_%d" % (i % 3), Vector3(x, 0, z), rng.randf() * TAU, rng.randf_range(0.3, 0.7), Vector3(0.8, 0.5, 0.8), true)
			_seg["occupied"].append([x, z, 1.2])
	if rng.randf() < 0.6:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		Props.model(root, "mars.glb", "Mast_0", Vector3(side * (KERB - 1.0), 0, -length * 0.5), 0.0, 1.0, Vector3(0.4, 9.0, 0.4), true)
