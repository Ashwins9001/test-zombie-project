extends Node3D
## The far background around a chapter's playable area: a ring of city towers
## and the chapter's landmark on the horizon, so every level has its own
## skyline (chapter key "backdrop" in data/campaign.gd).
##
## Nothing here has collision; it's pure scenery placed beyond the map bounds.
## The towers are ONE MultiMesh (one draw call for ~60 buildings), their lit
## windows a second MultiMesh. Built from the chapter seed, so it's identical
## for every player.
##
## Landmarks:
##   "ship"     - the crashed research ship Saint Veyra: a broken hull with glowing teal cracks
##   "spire"    - a huge twisted spire of Bloom growth, pulsing teal
##   "refinery" - chimney stacks with burning gas flares lighting the clouds orange
##   "hospital" - Mercy General's tower with a red cross and a blinking helipad light
##   "fleet"    - the quarantine fleet's lights in the sky over the sea
##   "ferris"   - the Brightwater pier's Ferris wheel (Blender model), slowly turning
##   "smoke"    - columns of black smoke rising from fires across the city
##   "dunes"    - rolling dunes and flat-topped mesas ringing the desert
##   "carrier"  - the crashed evacuation carrier, broken in two on the dunes (Blender model)
##   "cathedral"- a gothic cathedral with twin spires and lit windows (Blender model)
##
## By day (chapter "daylight") the skyline uses pale concrete and glass
## instead of dark towers, and the windows aren't lit.

const Mat = preload("res://scripts/fx/materials.gd")
const Fx = preload("res://scripts/fx/fx.gd")

var _blinkers: Array = []
var _pulse: Array = [] # [material, base energy]
var _t := 0.0
var _spin: Array = [] # [node, radians per second]
var _day := false


func build(chapter: Dictionary, bounds: AABB) -> void:
	name = "Backdrop"
	var rng := RandomNumberGenerator.new()
	rng.seed = int(chapter["seed"]) + 77
	var center := bounds.get_center()
	center.y = 0.0
	var radius := maxf(bounds.size.x, bounds.size.z) * 0.5 + 40.0
	_day = chapter.get("daylight", false)
	var kinds: Array = chapter.get("backdrop", ["skyline"])
	if "skyline" in kinds or kinds.is_empty():
		_skyline(rng, center, radius)
	for k in kinds:
		var a := rng.randf() * TAU
		var p := center + Vector3(cos(a), 0, sin(a)) * (radius + 60.0)
		match String(k):
			"ship":
				_ship(p, a)
			"spire":
				_spire(p)
			"refinery":
				_refinery(p, rng)
			"hospital":
				_hospital(p)
			"fleet":
				_fleet(center, radius, rng)
			"ferris":
				_ferris(chapter, center, radius)
			"smoke":
				_smoke(center, radius, rng)
			"dunes":
				_dunes(center, radius, rng)
			"carrier":
				_model("carrier.glb", p, -a + PI * 0.5 + 0.4, 1.0)
				_light(p + Vector3(0, 20, 0), Color(1.0, 0.55, 0.25), 6.0, 90.0)
				Fx.fire(self, p + Vector3(8, 6, 0), 3.0).scale = Vector3.ONE * 4.0
			"cathedral":
				_model("cathedral.glb", p, -a + PI * 0.5, 1.0)


func _process(delta: float) -> void:
	_t += delta
	for s in _spin:
		(s[0] as Node3D).rotate_object_local(Vector3.RIGHT, float(s[1]) * delta) # the axle runs along local x
	for b in _blinkers:
		b.visible = fmod(_t + float(b.get_meta("offset")), 1.6) < 0.25
	for p in _pulse:
		(p[0] as StandardMaterial3D).emission_energy_multiplier = float(p[1]) * (0.75 + 0.25 * sin(_t * 1.3 + float(p[2])))


## Ring of dark towers with scattered lit windows.
func _skyline(rng: RandomNumberGenerator, center: Vector3, radius: float) -> void:
	var towers: Array = []
	var windows: Array = []
	for i in 64:
		var a := TAU * i / 64.0 + rng.randf_range(-0.03, 0.03)
		var d := radius + rng.randf_range(10.0, 70.0)
		var w := rng.randf_range(10.0, 22.0)
		var h := rng.randf_range(18.0, 70.0)
		var pos := center + Vector3(cos(a), 0, sin(a)) * d
		var basis := Basis(Vector3.UP, -a).scaled(Vector3(w, h, w))
		towers.append(Transform3D(basis, pos + Vector3.UP * h * 0.5))
		# A few lit windows on the side facing the city.
		var facing := (center - pos).normalized()
		for k in rng.randi_range(2, 9):
			var wp := pos + facing * (w * 0.5 + 0.1) + Vector3(-facing.z, 0, facing.x) * rng.randf_range(-w * 0.4, w * 0.4)
			wp.y = rng.randf_range(4.0, h - 2.0)
			windows.append(Transform3D(Basis(Vector3.UP, atan2(facing.x, facing.z)), wp))
		if h > 50.0 and rng.randf() < 0.6: # red aircraft warning light on tall towers
			var beacon := OmniLight3D.new()
			beacon.light_color = Color(1.0, 0.1, 0.05)
			beacon.light_energy = 3.0
			beacon.omni_range = 12.0
			beacon.position = pos + Vector3.UP * (h + 1.0)
			beacon.set_meta("offset", rng.randf() * 1.6)
			add_child(beacon)
			_blinkers.append(beacon)
	var box := BoxMesh.new()
	if _day:
		_mm(towers, box, Mat.curtain_wall(Color(0.62, 0.7, 0.78)))
		return
	_mm(towers, box, Mat.surface("concrete_wall_008", 8.0, Color(0.16, 0.17, 0.19)))
	var win := QuadMesh.new()
	win.size = Vector2(1.6, 1.2)
	_mm(windows, win, Mat.emissive(Color(1.0, 0.72, 0.4), 1.6))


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
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _box(pos: Vector3, size: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _glow(color: Color, energy: float, phase: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = Mat.emissive(color, energy).duplicate()
	_pulse.append([m, energy, phase])
	return m


func _light(pos: Vector3, color: Color, energy: float, rng_m: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng_m
	l.position = pos
	add_child(l)


## The Saint Veyra: a broken hull nose-down in the city with glowing cracks.
func _ship(p: Vector3, a: float) -> void:
	var hull := Mat.surface("rusty_metal_02", 10.0, Color(0.3, 0.32, 0.34), 0.6, 0.7)
	var glow := _glow(Color(0.25, 0.95, 0.75), 4.0, 0.0)
	var yaw := -a + PI * 0.5
	_box(p + Vector3(0, 25, 0), Vector3(30, 22, 120), hull, Vector3(0.35, yaw, 0.12))
	_box(p + Vector3(0, 10, 0) + Vector3(cos(a), 0, sin(a)) * 50.0, Vector3(24, 18, 50), hull, Vector3(-0.2, yaw + 0.4, -0.3))
	for i in 6:
		_box(p + Vector3(randf_range(-10, 10), 18 + i * 5.0, randf_range(-10, 10)), Vector3(1.2, 12, 1.0), glow, Vector3(randf(), yaw, randf()))
	_light(p + Vector3(0, 30, 0), Color(0.3, 1.0, 0.8), 8.0, 120.0)


## A twisted Bloom spire 120 m tall.
func _spire(p: Vector3) -> void:
	var flesh := Mat.organic(Color(0.2, 0.24, 0.21), 0.6, 0.3, 0.4, 0.5, 91)
	var glow := _glow(Color(0.25, 0.95, 0.75), 3.0, 1.0)
	for i in 12:
		var mi := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 9.0 - i * 0.7
		c.bottom_radius = 10.0 - i * 0.7
		c.height = 11.0
		c.radial_segments = 10
		mi.mesh = c
		mi.material_override = glow if i % 3 == 2 else flesh
		mi.position = p + Vector3(sin(i * 0.7) * 3.0, 5.5 + i * 10.0, cos(i * 0.7) * 3.0)
		mi.rotation = Vector3(sin(i) * 0.12, i * 0.5, cos(i) * 0.12)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_light(p + Vector3(0, 60, 0), Color(0.3, 1.0, 0.8), 10.0, 160.0)


## Chimney stacks with gas flares.
func _refinery(p: Vector3, rng: RandomNumberGenerator) -> void:
	var metal := Mat.surface("rusty_metal_02", 6.0, Color(0.3, 0.28, 0.26), 0.7, 0.6)
	for i in 5:
		var q := p + Vector3(rng.randf_range(-40, 40), 0, rng.randf_range(-40, 40))
		var h := rng.randf_range(30.0, 60.0)
		var mi := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 2.0
		c.bottom_radius = 3.0
		c.height = h
		mi.mesh = c
		mi.material_override = metal
		mi.position = q + Vector3.UP * h * 0.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var flare := Fx.fire(self, q + Vector3.UP * (h + 2.0), 2.5)
		flare.scale = Vector3.ONE * 3.0
		_light(q + Vector3.UP * (h + 6.0), Color(1.0, 0.5, 0.15), 10.0, 90.0)
	# Big storage tanks.
	for i in 4:
		var mi := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 12.0
		c.bottom_radius = 12.0
		c.height = 14.0
		mi.mesh = c
		mi.material_override = metal
		mi.position = p + Vector3(-50 + i * 30.0, 7.0, 45.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


## Mercy General: a pale tower with a red cross and a helipad light.
func _hospital(p: Vector3) -> void:
	var white := Mat.surface("plastered_wall_04", 8.0, Color(0.75, 0.78, 0.8))
	_box(p + Vector3(0, 35, 0), Vector3(40, 70, 30), white)
	var red := Mat.emissive(Color(1.0, 0.1, 0.1), 4.0)
	var face := (Vector3.ZERO - p).normalized() * 15.2
	_box(p + Vector3(0, 60, 0) + face, Vector3(10, 3, 0.5), red, Vector3(0, atan2(face.x, face.z), 0))
	_box(p + Vector3(0, 60, 0) + face, Vector3(3, 10, 0.5), red, Vector3(0, atan2(face.x, face.z), 0))
	var b := OmniLight3D.new()
	b.light_color = Color(1.0, 0.2, 0.1)
	b.light_energy = 6.0
	b.omni_range = 30.0
	b.position = p + Vector3.UP * 72.0
	b.set_meta("offset", 0.0)
	add_child(b)
	_blinkers.append(b)


## The quarantine fleet: rows of navigation lights hanging in the sky.
func _fleet(center: Vector3, radius: float, rng: RandomNumberGenerator) -> void:
	var a := rng.randf() * TAU
	for s in 5:
		var p := center + Vector3(cos(a + s * 0.18), 0, sin(a + s * 0.18)) * (radius + 220.0) + Vector3.UP * rng.randf_range(80.0, 140.0)
		var hull := Mat.flat(Color(0.05, 0.05, 0.06), 0.6, 0.5)
		_box(p, Vector3(70, 10, 18), hull, Vector3(0, a + s * 0.18 + PI * 0.5, 0))
		for k in 6:
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.9, 0.7) if k % 2 == 0 else Color(1.0, 0.15, 0.1)
			l.light_energy = 4.0
			l.omni_range = 25.0
			l.position = p + Vector3(rng.randf_range(-30, 30), -5.0, rng.randf_range(-8, 8))
			l.set_meta("offset", rng.randf() * 1.6)
			add_child(l)
			if k % 2 == 1:
				_blinkers.append(l)


## One mesh from a Blender landmark glb (assets/models), placed whole.
func _model(file: String, p: Vector3, yaw: float, scl: float) -> Node3D:
	var path := "res://assets/models/" + file
	if not ResourceLoader.exists(path):
		return null
	var n: Node3D = (load(path) as PackedScene).instantiate()
	n.position = p
	n.rotation.y = yaw
	n.scale = Vector3.ONE * scl
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return n


## The pier's Ferris wheel. It stands out at sea past the end of the route
## (the pier the chapter ends on), so it's in view down the whole boardwalk.
func _ferris(chapter: Dictionary, center: Vector3, radius: float) -> void:
	var p := center + Vector3(-radius - 30.0, 0, 0)
	var n := _model("ferris.glb", p, PI * 0.5, 1.0)
	if n == null:
		return
	var wheel := n.find_child("FerrisWheel", true, false) as Node3D
	if wheel:
		_spin.append([wheel, 0.05])


## Black smoke columns: tall stretched particle plumes, leaning with the wind.
func _smoke(center: Vector3, radius: float, rng: RandomNumberGenerator) -> void:
	for i in 5:
		var a := rng.randf() * TAU
		var p := center + Vector3(cos(a), 0, sin(a)) * (radius + rng.randf_range(20.0, 120.0))
		var pt := CPUParticles3D.new()
		pt.amount = 40
		pt.lifetime = 14.0
		pt.preprocess = 14.0
		pt.position = p
		pt.direction = Vector3(0.25, 1, 0)
		pt.spread = 8.0
		pt.gravity = Vector3(0.6, 0, 0.2)
		pt.initial_velocity_min = 5.0
		pt.initial_velocity_max = 7.0
		pt.scale_amount_min = 0.8 # particle scale multiplies the 10 m quad below
		pt.scale_amount_max = 1.4
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.4))
		curve.add_point(Vector2(1, 2.6))
		pt.scale_amount_curve = curve
		var q := QuadMesh.new()
		q.size = Vector2.ONE * 10.0
		var m := StandardMaterial3D.new()
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = _puff()
		q.material = m
		pt.mesh = q
		var g := Gradient.new()
		g.set_color(0, Color(0.05, 0.045, 0.04, 0.0))
		g.add_point(0.1, Color(0.08, 0.07, 0.06, 0.85))
		g.set_color(g.get_point_count() - 1, Color(0.25, 0.23, 0.22, 0.0))
		pt.color_ramp = g
		add_child(pt)
		var glow := Fx.fire(self, p, 3.0)
		glow.scale = Vector3.ONE * 4.0


func _puff() -> Texture2D:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2(x - 15.5, y - 15.5).length() / 15.5
			img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0) ** 1.5))
	return ImageTexture.create_from_image(img)


## The desert around Glass Flats: long sand dunes (flattened spheres in the
## sand texture) and sandstone mesas with flat tops, from near to far.
func _dunes(center: Vector3, radius: float, rng: RandomNumberGenerator) -> void:
	var sand := Mat.surface("sand_01", 30.0, Color(1.0, 0.9, 0.75))
	var stone := Mat.surface("sandstone_brick_wall_01", 20.0, Color(0.85, 0.62, 0.45))
	var dunes: Array = []
	for i in 40:
		var a := TAU * i / 40.0 + rng.randf_range(-0.05, 0.05)
		var d := radius + rng.randf_range(15.0, 90.0)
		var p := center + Vector3(cos(a), -rng.randf_range(2.0, 6.0), sin(a)) * Vector3(d, 1.0, d)
		var w := rng.randf_range(40.0, 90.0)
		dunes.append(Transform3D(Basis(Vector3.UP, -a + rng.randf_range(-0.4, 0.4)).scaled(Vector3(w, rng.randf_range(8.0, 22.0), w * 0.45)), p))
	var sph := SphereMesh.new()
	sph.radial_segments = 24
	sph.rings = 10
	_mm(dunes, sph, sand)
	var mesas: Array = []
	for i in 9:
		var a := rng.randf() * TAU
		var d := radius + rng.randf_range(160.0, 300.0)
		var w := rng.randf_range(40.0, 110.0)
		var h := rng.randf_range(30.0, 70.0)
		mesas.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(w, h, w * rng.randf_range(0.5, 0.9))), center + Vector3(cos(a) * d, h * 0.5 - 1.0, sin(a) * d)))
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.5
	cyl.height = 1.0
	cyl.radial_segments = 9
	_mm(mesas, cyl, stone)
