extends RefCounted
## Builders for street props: cars, dumpsters, lamps, barrels, barriers,
## containers, pickups and the rescue boat. All static, e.g.
##   Props.car(parent, Vector3(4, 0, -20), 0.1, Color.RED, false)
## Props that block movement get a StaticBody3D on collision layer 1 ("world"),
## which also makes them part of the zombies' navigation mesh.

const Mat = preload("res://scripts/fx/materials.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Flicker = preload("res://scripts/fx/flicker.gd")
const LAYER_WORLD := 1


## A box. collide=true makes it solid. Returns the created node.
static func box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, collide: bool = true, rot_y: float = 0.0) -> Node3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	if not collide:
		mi.position = pos
		mi.rotation.y = rot_y
		parent.add_child(mi)
		return mi
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rot_y
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	body.add_child(mi)
	parent.add_child(body)
	return body


## An invisible wall.
static func blocker(parent: Node3D, pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	return body


static func cylinder(parent: Node3D, pos: Vector3, radius: float, height: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 16
	mi.mesh = c
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## An abandoned car. Front faces -Z before rotation.
##
## The Blender cars (tools/blender/cars.py -> cars.glb) get stepped collision:
## a low body box (top 0.78 m, which a jump clears) and a cabin box on top, so
## you can jump onto the hood or trunk and up onto the roof. Intact cars join
## the "cars" group: shoot one enough and it starts burning, then explodes
## (level.gd: damage_car / _car_boom). Burned cars are already spent.
static func car(parent: Node3D, pos: Vector3, rot_y: float, color: Color, burned: bool, variant: int = -1) -> Node3D:
	if variant < 0:
		variant = absi(int(pos.x * 7.0) + int(pos.z * 13.0)) % 3
	var mesh := model_mesh("cars.glb", "Car_%d" % variant)
	if mesh:
		return _model_car(parent, pos, rot_y, color, burned, variant, mesh)
	var root := box(parent, pos + Vector3(0, 0.75, 0), Vector3(1.8, 1.5, 4.3), null, true, rot_y)
	root.get_child(1).queue_free() # we build our own visuals below instead of one box
	var paint: Material = Mat.surface("rusty_metal_02", 1.5, Color(0.25, 0.22, 0.2), 0.8, 0.6) if burned else Mat.paint(color)
	var glass: Material = Mat.flat(Color(0.02, 0.02, 0.02), 0.9) if burned else Mat.glass()
	var rubber := Mat.flat(Color(0.04, 0.04, 0.04), 0.9)
	var trim := Mat.flat(Color(0.08, 0.08, 0.08), 0.6)
	var v := Node3D.new()
	v.position.y = -0.75
	root.add_child(v)
	box(v, Vector3(0, 0.62, 0), Vector3(1.8, 0.6, 4.3), paint, false) # body
	box(v, Vector3(0, 0.95, -1.4), Vector3(1.72, 0.12, 1.4), paint, false) # hood
	box(v, Vector3(0, 1.2, 0.3), Vector3(1.62, 0.5, 2.1), glass, false) # cabin glass
	box(v, Vector3(0, 1.47, 0.35), Vector3(1.56, 0.06, 1.8), paint, false) # roof
	box(v, Vector3(0.8, 1.2, 0.3), Vector3(0.04, 0.5, 0.12), paint, false) # pillars
	box(v, Vector3(-0.8, 1.2, 0.3), Vector3(0.04, 0.5, 0.12), paint, false)
	box(v, Vector3(0, 0.42, -2.16), Vector3(1.86, 0.22, 0.12), trim, false) # bumpers
	box(v, Vector3(0, 0.42, 2.16), Vector3(1.86, 0.22, 0.12), trim, false)
	var head_mat: Material = trim if burned else Mat.emissive(Color(0.9, 0.85, 0.7), 0.4)
	var tail_mat: Material = trim if burned else Mat.emissive(Color(0.6, 0.05, 0.03), 0.6)
	for side in [-1.0, 1.0]:
		box(v, Vector3(0.6 * side, 0.72, -2.16), Vector3(0.32, 0.12, 0.04), head_mat, false)
		box(v, Vector3(0.65 * side, 0.75, 2.16), Vector3(0.28, 0.12, 0.04), tail_mat, false)
		for z in [-1.35, 1.35]:
			cylinder(v, Vector3(0.82 * side, 0.34, z), 0.34, 0.24, rubber, Vector3(0, 0, PI / 2.0))
	if burned:
		Fx.fire(v, root.global_position + Vector3(0, 0.9, -0.6).rotated(Vector3.UP, rot_y), 0.7)
	return root


static func _model_car(parent: Node3D, pos: Vector3, rot_y: float, color: Color, burned: bool, variant: int, mesh: Mesh) -> Node3D:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rot_y
	var tall := 0.1 if variant == 2 else 0.0 # the pickup sits higher
	for c in [[Vector3(1.8, 0.78 + tall, 4.3), Vector3(0, (0.78 + tall) * 0.5, 0.0)],
			[Vector3(1.55, 0.67, 2.0 if variant != 2 else 1.2), Vector3(0, 0.78 + tall + 0.335, 0.25 if variant != 2 else -0.3)]]:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = c[0]
		cs.shape = shape
		cs.position = c[1]
		body.add_child(cs)
	var vis := Node3D.new()
	vis.name = "Visual"
	body.add_child(vis)
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh
	vis.add_child(mi)
	add_lods(mi, "cars.glb", "Car_%d" % variant)
	var hood_mesh := model_mesh("cars.glb", "Car_%d_Hood" % variant)
	if hood_mesh:
		var hood := MeshInstance3D.new()
		hood.name = "Hood"
		hood.mesh = hood_mesh
		vis.add_child(hood)
		hood.position = _model_offsets.get("Car_%d_Hood" % variant, Vector3.ZERO)
	body.set_meta("paint", color)
	parent.add_child(body)
	paint_car(body, burned)
	if burned:
		Fx.fire(vis, body.global_position + Vector3(0, 0.9, -0.6).rotated(Vector3.UP, rot_y), 0.7)
	else:
		body.add_to_group("cars")
	return body


## Colour a modelled car: its own paint, or charred and blackened once burned.
static func paint_car(body: Node3D, burned: bool) -> void:
	var map := {}
	if burned:
		map = {"Paint": Mat.surface("rusty_metal_02", 1.5, Color(0.22, 0.19, 0.17), 0.85, 0.6),
			"Glass": Mat.flat(Color(0.02, 0.02, 0.02), 0.9), "Lamp": Mat.flat(Color(0.05, 0.05, 0.05), 0.8),
			"Tail": Mat.flat(Color(0.06, 0.03, 0.03), 0.8), "Chrome": Mat.flat(Color(0.12, 0.11, 0.1), 0.8, 0.5),
			"Rubber": Mat.flat(Color(0.02, 0.02, 0.02), 1.0),
			"Palette": Mat.surface("rusty_metal_02", 1.5, Color(0.1, 0.09, 0.08), 0.95, 0.4)} # the merged trim, chrome and tyres, charred
	else:
		map = {"Paint": Mat.paint(body.get_meta("paint", Color(0.4, 0.4, 0.42))), "Glass": Mat.glass()}
	for n in ["Visual/Body", "Visual/Body/LOD1", "Visual/Body/LOD2", "Visual/Body/LOD3", "Visual/Hood"]:
		var mi := body.get_node_or_null(n) as MeshInstance3D
		if mi == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			mi.set_surface_override_material(i, map.get(m.resource_name, null) if m else null)


static func dumpster(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var tint := [Color(0.25, 0.35, 0.25), Color(0.25, 0.28, 0.4), Color(0.45, 0.3, 0.2)].pick_random() as Color
	var mat := Mat.surface("rusty_metal_02", 1.0, tint * 2.0, 0.9, 0.5)
	var b := box(parent, pos + Vector3(0, 0.7, 0), Vector3(1.9, 1.4, 1.2), mat, true, rot_y)
	box(b, Vector3(0, 0.75, 0.05), Vector3(1.95, 0.08, 1.3), Mat.flat(Color(0.08, 0.08, 0.08), 0.7), false)


static func trash_pile(parent: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var bag_mat := Mat.flat(Color(0.03, 0.03, 0.035), 0.35)
	for i in rng.randi_range(2, 5):
		var mi := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 0.5
		s.height = 1.0
		mi.mesh = s
		mi.material_override = bag_mat
		var sz := rng.randf_range(0.4, 0.7)
		mi.scale = Vector3(sz, sz * 0.75, sz * 0.9)
		mi.position = pos + Vector3(rng.randf_range(-0.6, 0.6), sz * 0.3, rng.randf_range(-0.6, 0.6))
		mi.rotation.y = rng.randf() * TAU
		parent.add_child(mi)
	for i in rng.randi_range(1, 3): # cardboard
		box(parent, pos + Vector3(rng.randf_range(-0.8, 0.8), 0.15, rng.randf_range(-0.8, 0.8)),
			Vector3(0.5, 0.3, 0.4), Mat.flat(Color(0.35, 0.27, 0.18), 0.95), false, rng.randf() * TAU)


static func barrel(parent: Node3D, pos: Vector3, burning: bool) -> void:
	var body := box(parent, pos + Vector3(0, 0.45, 0), Vector3(0.6, 0.9, 0.6), null, true)
	body.get_child(1).queue_free()
	cylinder(body, Vector3.ZERO, 0.3, 0.9, Mat.surface("rusty_metal_02", 0.8, Color(0.6, 0.45, 0.35), 0.9, 0.5))
	if burning:
		Fx.fire(body, pos + Vector3(0, 0.95, 0), 0.25)


static func jersey_barrier(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var mat := Mat.surface("concrete_wall_008", 2.0, Color(0.8, 0.78, 0.72))
	var b := box(parent, pos + Vector3(0, 0.4, 0), Vector3(0.6, 0.8, 3.0), mat, true, rot_y)
	box(b, Vector3(0, -0.25, 0), Vector3(0.75, 0.3, 3.0), mat, false)


static func wood_barricade(parent: Node3D, pos: Vector3, width: float, rot_y: float, rng: RandomNumberGenerator) -> void:
	var wood := Mat.surface("weathered_planks", 1.5, Color(0.8, 0.7, 0.6))
	var b := box(parent, pos + Vector3(0, 0.8, 0), Vector3(width, 1.6, 0.4), null, true, rot_y)
	b.get_child(1).queue_free()
	for i in 5:
		var plank := box(b, Vector3(rng.randf_range(-0.2, 0.2), -0.6 + i * 0.32, 0), Vector3(width, 0.22, 0.06), wood, false)
		plank.rotation.z = rng.randf_range(-0.08, 0.08)
	for x in [-width * 0.4, width * 0.4]:
		box(b, Vector3(x, 0, 0.1), Vector3(0.12, 1.7, 0.12), wood, false)


static func container(parent: Node3D, pos: Vector3, rot_y: float, color: Color, stacked: bool) -> void:
	var mat := Mat.surface("corrugated_iron_02", 2.0, color, 0.9, 0.4)
	box(parent, pos + Vector3(0, 1.3, 0), Vector3(2.4, 2.6, 6.0), mat, true, rot_y)
	if stacked:
		box(parent, pos + Vector3(0, 3.9, 0), Vector3(2.4, 2.6, 6.0), Mat.surface("corrugated_iron_02", 2.0, color.lerp(Color(0.5, 0.5, 0.5), 0.5), 0.9, 0.4), true, rot_y + 0.05)


static func sandbags(parent: Node3D, pos: Vector3, width: float, rot_y: float) -> void:
	var mat := Mat.organic(Color(0.42, 0.38, 0.28), 0.3, 0.0, 0.95, 0.0, 77)
	var b := box(parent, pos + Vector3(0, 0.5, 0), Vector3(width, 1.0, 0.7), null, true, rot_y)
	b.get_child(1).queue_free()
	for row in 3:
		var count := int(width / 0.6)
		for i in count:
			var mi := MeshInstance3D.new()
			var cap := CapsuleMesh.new()
			cap.radius = 0.17
			cap.height = 0.62
			mi.mesh = cap
			mi.material_override = mat
			mi.rotation.z = PI / 2.0
			mi.position = Vector3(-width * 0.5 + 0.3 + i * 0.6 + (0.3 if row % 2 == 1 else 0.0), -0.35 + row * 0.3, 0)
			mi.scale = Vector3(1.0, 1.0, 0.7)
			b.add_child(mi)


## A street lamp at the kerb. side = -1 (left) / +1 (right); its arm reaches over the road.
static func street_lamp(parent: Node3D, pos: Vector3, side: float, condition: String) -> void:
	var metal := Mat.surface("rusty_metal_02", 1.0, Color(0.3, 0.3, 0.32), 0.8, 0.7)
	var pole := box(parent, pos + Vector3(0, 3.0, 0), Vector3(0.22, 6.0, 0.22), null, true)
	pole.get_child(1).queue_free()
	cylinder(pole, Vector3.ZERO, 0.08, 6.0, metal)
	box(pole, Vector3(-side * 0.7, 2.9, 0), Vector3(1.5, 0.08, 0.08), metal, false)
	var head := box(pole, Vector3(-side * 1.35, 2.82, 0), Vector3(0.55, 0.14, 0.3), metal, false)
	var lit := condition != "off"
	box(head, Vector3(0, -0.08, 0), Vector3(0.45, 0.02, 0.22), Mat.emissive(Color(1.0, 0.7, 0.4), 4.0) if lit else Mat.flat(Color(0.1, 0.1, 0.1)), false)
	if lit:
		var light := SpotLight3D.new()
		light.light_color = Color(1.0, 0.7, 0.42)
		light.light_energy = 10.0
		light.spot_range = 16.0
		light.spot_angle = 55.0
		light.spot_attenuation = 1.2
		light.light_volumetric_fog_energy = 2.0
		light.rotation.x = -PI / 2.0
		light.position = Vector3(-side * 1.35, 2.7, 0)
		pole.add_child(light)
		if condition == "faulty":
			light.set_script(Flicker)
			light.set("mode", "faulty")


## Visual for an item pickup lying on the ground.
static func item_visual(parent: Node3D, kind: String) -> void:
	match kind:
		"medkit":
			box(parent, Vector3(0, 0.12, 0), Vector3(0.45, 0.24, 0.3), Mat.flat(Color(0.75, 0.1, 0.08), 0.6), false)
			box(parent, Vector3(0, 0.25, 0), Vector3(0.18, 0.025, 0.05), Mat.flat(Color(0.9, 0.9, 0.9), 0.5), false)
			box(parent, Vector3(0, 0.25, 0), Vector3(0.05, 0.025, 0.18), Mat.flat(Color(0.9, 0.9, 0.9), 0.5), false)
		"pills":
			cylinder(parent, Vector3(0, 0.09, 0), 0.05, 0.16, Mat.flat(Color(0.85, 0.5, 0.15), 0.4))
			cylinder(parent, Vector3(0, 0.19, 0), 0.052, 0.04, Mat.flat(Color(0.95, 0.95, 0.95), 0.4))
		"grenade":
			var mi := MeshInstance3D.new()
			var s := SphereMesh.new()
			s.radius = 0.07
			s.height = 0.16
			mi.mesh = s
			mi.material_override = Mat.flat(Color(0.22, 0.26, 0.16), 0.6, 0.3)
			mi.position.y = 0.08
			parent.add_child(mi)
		"molotov":
			cylinder(parent, Vector3(0, 0.13, 0), 0.045, 0.26, Mat.flat(Color(0.3, 0.4, 0.15), 0.1))
			cylinder(parent, Vector3(0, 0.3, 0), 0.02, 0.1, Mat.flat(Color(0.8, 0.75, 0.6), 0.9))
		"ammo":
			box(parent, Vector3(0, 0.25, 0), Vector3(1.1, 0.5, 0.6), Mat.surface("weathered_planks", 1.0, Color(0.55, 0.6, 0.4)), false)
			for i in 4:
				box(parent, Vector3(-0.35 + i * 0.23, 0.6, randf_range(-0.1, 0.1)), Vector3(0.2, 0.2, 0.3), Mat.flat(Color(0.25, 0.3, 0.18), 0.7), false)
	# A faint glow so items can be spotted in the dark.
	var light := OmniLight3D.new()
	light.light_color = Color(0.7, 0.85, 1.0)
	light.light_energy = 0.6
	light.omni_range = 1.6
	light.position.y = 0.6
	parent.add_child(light)


## The rescue boat for the finale. Bow faces +Z (toward the pier).
static func boat(parent: Node3D) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	var hull := Mat.surface("rusty_metal_02", 3.0, Color(0.55, 0.55, 0.6), 0.8, 0.5)
	var white := Mat.surface("concrete_wall_008", 2.0, Color(0.85, 0.85, 0.8))
	box(root, Vector3(0, 0.6, 0), Vector3(7.0, 2.4, 20.0), hull, false)
	box(root, Vector3(0, 0.6, 11.5), Vector3(4.0, 2.4, 3.0), hull, false)
	box(root, Vector3(0, 2.0, -1.0), Vector3(6.6, 0.3, 17.0), Mat.surface("weathered_planks", 2.0), false)
	box(root, Vector3(0, 3.6, -4.0), Vector3(4.5, 3.0, 6.0), white, false)
	box(root, Vector3(0, 4.2, -1.0), Vector3(4.3, 0.9, 0.1), Mat.glass(), false)
	var mast := box(root, Vector3(0, 7.0, -4.0), Vector3(0.2, 4.0, 0.2), hull, false)
	box(mast, Vector3(0, 2.0, 0), Vector3(0.25, 0.25, 0.25), Mat.emissive(Color(1.0, 0.3, 0.2), 6.0), false)
	var search := SpotLight3D.new()
	search.light_color = Color(0.95, 0.95, 1.0)
	search.light_energy = 12.0
	search.spot_range = 60.0
	search.spot_angle = 18.0
	search.position = Vector3(0, 5.2, -1.0)
	search.rotation = Vector3(-0.25, 0, 0)
	root.add_child(search)
	var deck_light := OmniLight3D.new()
	deck_light.light_color = Color(1.0, 0.85, 0.6)
	deck_light.light_energy = 3.0
	deck_light.omni_range = 12.0
	deck_light.position = Vector3(0, 4.0, 4.0)
	root.add_child(deck_light)
	return root


# ---------------------------------------------------------------- Blender props (assets/models)
#
# palms.glb, rocks.glb, wrecks.glb, bloom.glb and lifeguard.glb come from
# tools/blender/props.py. Each holds a few variants (Palm_0, Rock_2...), one
# mesh each, modelled with the origin on the ground. The Mesh resources are
# loaded once and shared; every placement is just a MeshInstance3D plus, for
# solid props, a simple box or cylinder collider.

static var _model_meshes := {} # file -> {variant: Mesh}


## The mesh of one variant in a props glb, or null if the file is missing.
static var _model_offsets := {}
static func model_mesh(file: String, variant: String) -> Mesh:
	if not _model_meshes.has(file):
		var d := {}
		var path := "res://assets/models/" + file
		if ResourceLoader.exists(path):
			var inst: Node = (load(path) as PackedScene).instantiate()
			for mi in inst.find_children("*", "MeshInstance3D", true, false):
				d[String(mi.name)] = Mat.weather_mesh(file, (mi as MeshInstance3D).mesh) # weathered PBR, slots merged
				_model_offsets[String(mi.name)] = (mi as Node3D).position # pivots, e.g. a car hood's hinge
			inst.free()
		_model_meshes[file] = d
	return _model_meshes[file].get(variant, null)


## A copy of `mesh` with every triangle that lies inside one of `holes`
## removed (boxes in the parent's space; `xf` places the mesh there). Used to
## hollow a big rock mesh out where a cave runs through it, so you don't see
## its inside faces across the passage. Materials are kept.
static func carve(mesh: Mesh, xf: Transform3D, holes: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	for si in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if idx.is_empty():
			idx.resize(verts.size())
			for i in verts.size():
				idx[i] = i
		var keep := PackedInt32Array()
		for t in range(0, idx.size(), 3):
			var a := xf * verts[idx[t]]
			var b := xf * verts[idx[t + 1]]
			var c := xf * verts[idx[t + 2]]
			var inside := false
			for h in holes:
				var box: AABB = h
				if box.has_point((a + b + c) / 3.0) or (box.has_point(a) and box.has_point(b)) or (box.has_point(b) and box.has_point(c)) or (box.has_point(a) and box.has_point(c)):
					inside = true
					break
			if not inside:
				keep.append(idx[t])
				keep.append(idx[t + 1])
				keep.append(idx[t + 2])
		if keep.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(si))
	return out


## Hand LODs (tools/blender common.make_lods: <variant>_LOD1..3 at 1/2, 1/4
## and 1/8 of the triangles): drawn as children of `mi` by distance, each
## only inside its own range, so a road of cars costs a fraction as much
## past the first few. Hysteresis margins stop them flickering on a border.
const LOD_RANGES := [28.0, 60.0, 110.0]

static func add_lods(mi: MeshInstance3D, file: String, variant: String) -> void:
	if model_mesh(file, variant + "_LOD1") == null:
		return
	mi.visibility_range_end = LOD_RANGES[0]
	mi.visibility_range_end_margin = 2.0
	for i in 3:
		var m := model_mesh(file, "%s_LOD%d" % [variant, i + 1])
		if m == null:
			break
		var lod := MeshInstance3D.new()
		lod.name = "LOD%d" % (i + 1)
		lod.mesh = m
		lod.visibility_range_begin = LOD_RANGES[i]
		lod.visibility_range_begin_margin = 2.0
		if i < 2:
			lod.visibility_range_end = LOD_RANGES[i + 1]
			lod.visibility_range_end_margin = 2.0
		if i == 2:
			lod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # 110 m+: past the shadow range anyway
		mi.add_child(lod)


## Place a model variant. col = collider size (x, y, z; box from the ground
## up), or Vector3.ZERO for none; cyl = cylinder collider of radius col.x.
static func model(parent: Node3D, file: String, variant: String, pos: Vector3, rot_y: float, scl: float = 1.0,
		col: Vector3 = Vector3.ZERO, cyl: bool = false) -> Node3D:
	var mesh := model_mesh(file, variant)
	if mesh == null:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = Vector3.ONE * scl
	if col == Vector3.ZERO:
		mi.position = pos
		mi.rotation.y = rot_y
		parent.add_child(mi)
		return mi
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = rot_y
	var cs := CollisionShape3D.new()
	if cyl:
		var shape_c := CylinderShape3D.new()
		shape_c.radius = col.x
		shape_c.height = col.y
		cs.shape = shape_c
	else:
		var shape := BoxShape3D.new()
		shape.size = col
		cs.shape = shape
	cs.position.y = col.y * 0.5
	body.add_child(cs)
	body.add_child(mi)
	add_lods(mi, file, variant)
	parent.add_child(body)
	return body


## A wrecked car (burnt, rusted or faded; wheels missing on some).
static func wreck(parent: Node3D, pos: Vector3, rot_y: float, variant: int, burning: bool) -> Node3D:
	var n := model(parent, "wrecks.glb", "Wreck_%d" % (variant % 3), pos, rot_y, 1.0, Vector3(1.95, 1.5, 4.7))
	if n == null:
		return car(parent, pos, rot_y, Color(0.3, 0.25, 0.2), burning)
	if burning:
		Fx.fire(n, n.global_position + Vector3(0, 0.9, -0.6).rotated(Vector3.UP, rot_y), 0.7)
	return n


## A palm tree (trunk collider only, so you can walk under the fronds).
static func palm(parent: Node3D, pos: Vector3, variant: int, rot_y: float = 0.0) -> Node3D:
	return model(parent, "palms.glb", "Palm_%d" % (variant % 3), pos, rot_y, 1.0, Vector3(0.32, 4.0, 0.0), true)


## A weathered sandstone rock (box collider ~ its footprint).
static func rock(parent: Node3D, pos: Vector3, variant: int, rot_y: float, scl: float = 1.0) -> Node3D:
	var sizes := [Vector3(2.0, 0.8, 1.6), Vector3(3.2, 1.35, 2.4), Vector3(1.0, 0.4, 0.9), Vector3(4.4, 2.5, 3.6)]
	var v := variant % 4
	return model(parent, "rocks.glb", "Rock_%d" % v, pos, rot_y, scl, (sizes[v] as Vector3) * scl * 0.85)


## A glowing Bloom growth bursting out of the ground (no collision).
static func bloom(parent: Node3D, pos: Vector3, variant: int, rot_y: float, scl: float = 1.0) -> Node3D:
	var n := model(parent, "bloom.glb", "Bloom_%d" % (variant % 3), pos, rot_y, scl)
	if n:
		var l := OmniLight3D.new()
		l.light_color = Color(0.3, 1.0, 0.8)
		l.light_energy = 0.9
		l.omni_range = 3.5 * scl
		l.position = Vector3(0, 1.0, 0)
		n.add_child(l)
	return n


## A lifeguard tower on the sand.
static func lifeguard(parent: Node3D, pos: Vector3, rot_y: float) -> Node3D:
	return model(parent, "lifeguard.glb", "Lifeguard_0", pos, rot_y, 1.0, Vector3(2.6, 4.6, 2.6))
