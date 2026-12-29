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
##   "space"    - orbit: a starfield, the planet Tethys below (oceans, cloud bands,
##                Bloom-teal glow on the night side), the sun and a small moon
##   "mars"     - the Tharsis horizon: a vast shield volcano, red mesas and
##                dunes, and Phobos and Deimos in the butterscotch sky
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


## Mount Kell's range: a ring of jagged snow-capped peaks and nearer ridges
## standing all round the trail, fading into the blizzard.
func _alpine(rng: RandomNumberGenerator, center: Vector3, radius: float) -> void:
	var rocks := []
	var snows := []
	for ring in 2: # nearer ridges darker and crisper, the far range paler (aerial haze)
		var rock := StandardMaterial3D.new()
		rock.albedo_color = Color(0.2, 0.22, 0.26).lerp(Color(0.55, 0.6, 0.68), 0.25 + ring * 0.4)
		rock.roughness = 0.95
		rock.disable_fog = true
		var snow := StandardMaterial3D.new()
		snow.albedo_color = Color(0.9, 0.93, 0.98).lerp(Color(0.75, 0.8, 0.88), ring * 0.4)
		snow.roughness = 0.9
		snow.disable_fog = true
		rocks.append(rock)
		snows.append(snow)
	# The valley below the trail: frozen lakes and dark pine forest on the floor.
	var lake := StandardMaterial3D.new()
	lake.albedo_color = Color(0.35, 0.5, 0.62)
	lake.roughness = 0.12
	lake.metallic = 0.3
	lake.disable_fog = true
	var forest := StandardMaterial3D.new()
	forest.albedo_color = Color(0.06, 0.11, 0.09)
	forest.roughness = 0.95
	forest.disable_fog = true
	for i in 6:
		var a := rng.randf() * TAU
		var lk := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = rng.randf_range(30.0, 70.0)
		cm.bottom_radius = cm.top_radius
		cm.height = 0.5
		cm.radial_segments = 20
		lk.mesh = cm
		lk.material_override = lake
		lk.position = center + Vector3(cos(a), 0, sin(a)) * (radius + rng.randf_range(10.0, 60.0)) + Vector3(0, -30.0, 0)
		lk.scale = Vector3(1.0, 1.0, rng.randf_range(0.4, 0.8))
		lk.rotation.y = rng.randf() * TAU
		add_child(lk)
	var trees: Array = []
	for i in 500:
		var a := rng.randf() * TAU
		var d := radius + rng.randf_range(-20.0, 140.0)
		var th := rng.randf_range(8.0, 16.0)
		trees.append(Transform3D(Basis().scaled(Vector3(th * 0.35, th, th * 0.35)), center + Vector3(cos(a), 0, sin(a)) * d + Vector3(0, -31.0 + th * 0.5, 0)))
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 6
	_mm(trees, cone, forest)
	# The valley floor itself, far below.
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.8, 0.84, 0.9)
	floor_mat.disable_fog = true
	var vf := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(radius * 6.0, radius * 6.0)
	vf.mesh = pm
	vf.material_override = floor_mat
	vf.position = center + Vector3(0, -31.0, 0)
	add_child(vf)
	# Two real mountain ranges ring the climb: ridged-noise terrain with
	# craggy summits, couloirs and snowfields (snow on high, flatter faces;
	# bare rock on the steep ones). The far range is paler with haze.
	_ridge_range(rng, center, radius + 45.0, radius + 300.0, 190.0, 0.0, -31.0)
	_ridge_range(rng, center, radius + 280.0, radius + 820.0, 420.0, 0.45, -31.0)


## A ring of mountains between radii r0 and r1: a grid in polar coordinates
## whose height is ridged fractal noise shaped by a profile that rises from
## the valley and falls away behind the crest. Vertex colours paint rock and
## snow by height and slope. `haze` blends toward the sky (aerial perspective).
func _ridge_range(rng: RandomNumberGenerator, center: Vector3, r0: float, r1: float, peak: float, haze: float, base_y: float) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	noise.fractal_octaves = 6
	noise.fractal_lacunarity = 2.1
	noise.fractal_gain = 0.48
	noise.frequency = 1.0 / (r1 - r0) * 2.2
	var warp := FastNoiseLite.new()
	warp.seed = noise.seed + 1
	warp.frequency = noise.frequency * 0.35
	var A := 360 # around
	var R := 40 # outward
	var hs: PackedFloat32Array = []
	hs.resize((A + 1) * (R + 1))
	var pts: PackedVector3Array = []
	pts.resize((A + 1) * (R + 1))
	for i in A + 1:
		var ang := TAU * float(i % A) / A
		for j in R + 1:
			var t := float(j) / R
			var r := lerpf(r0, r1, t)
			var x := cos(ang) * r
			var z := sin(ang) * r
			var n := (noise.get_noise_2d(x, z) + 1.0) * 0.5 # ridged: sharp crests
			n = pow(n, 1.6)
			var big := 0.6 + 0.4 * (warp.get_noise_2d(x, z) + 1.0) * 0.5 # whole massifs rise and fall
			var profile := smoothstep(0.0, 0.35, t) * (1.0 - smoothstep(0.75, 1.0, t) * 0.7)
			var h := peak * n * big * profile
			hs[i * (R + 1) + j] = h
			pts[i * (R + 1) + j] = center + Vector3(x, base_y + h, z)
	var rock_a := Color(0.26, 0.27, 0.3)
	var rock_b := Color(0.38, 0.36, 0.35)
	var snow := Color(0.92, 0.95, 1.0)
	var sky := Color(0.72, 0.8, 0.9)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in A:
		for j in R:
			var idx := [i * (R + 1) + j, (i + 1) * (R + 1) + j, (i + 1) * (R + 1) + j + 1, i * (R + 1) + j + 1]
			var p0: Vector3 = pts[idx[0]]
			var p1: Vector3 = pts[idx[1]]
			var p3: Vector3 = pts[idx[3]]
			var nrm := (p3 - p0).cross(p1 - p0).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			for k in [0, 1, 2, 0, 2, 3]:
				var h: float = hs[idx[k]]
				var c := rock_a.lerp(rock_b, clampf(h / peak * 1.5, 0.0, 1.0))
				var snow_line := peak * (0.38 + 0.08 * sin(float(idx[k]) * 0.37))
				if h > snow_line and nrm.y > 0.55:
					c = snow.lerp(c, clampf((0.75 - nrm.y) * 2.0, 0.0, 0.6))
				c = c.lerp(sky, haze)
				st.set_color(c)
				st.add_vertex(pts[idx[k]])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.92
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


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
	if "alpine" in kinds:
		_alpine(rng, center, radius)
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
			"space":
				_space(chapter, center)
			"galaxy":
				_galaxy(center)
			"mars":
				_mars(center, radius, rng)
				_mars_sky(center, rng)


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


# ---------------------------------------------------------------- orbit

const PLANET_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;
uniform vec3 sun_dir = vec3(0.6, 0.5, 0.6);
float h(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
float n3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 5; i++) { s += a * n3(p); p *= 2.03; a *= 0.5; } return s; }
varying vec3 obj_n;
void vertex() { obj_n = normalize(VERTEX); }
void fragment() {
	// Earth-like from low orbit: oceans with shallows, continents (green,
	// desert, mountains), ice caps, swirling clouds, a sun glint on the sea
	// and city lights on the night side (some of them Bloom-teal now).
	vec3 n = obj_n;
	float h0 = fbm(n * 9.0) + 0.25 * fbm(n * 40.0);
	float land = smoothstep(0.6, 0.63, h0);
	float shallow = smoothstep(0.52, 0.6, h0) * (1.0 - land);
	vec3 ocean = mix(vec3(0.01, 0.05, 0.16), vec3(0.04, 0.25, 0.4), shallow);
	float dry = fbm(n * 22.0 + 7.0);
	vec3 ground = mix(vec3(0.12, 0.22, 0.08), vec3(0.55, 0.45, 0.28), smoothstep(0.45, 0.65, dry));
	ground = mix(ground, vec3(0.35, 0.3, 0.27), smoothstep(0.72, 0.8, h0)); // mountains
	vec3 col = mix(ocean, ground, land);
	col = mix(col, vec3(0.92, 0.95, 1.0), smoothstep(0.82, 0.9, abs(n.y))); // ice caps
	vec3 q = n * 18.0 + vec3(TIME * 0.003, 0.0, 0.0);
	q += vec3(fbm(q * 0.5), fbm(q * 0.5 + 3.1), 0.0) * 1.5; // swirls
	float cloud = smoothstep(0.5, 0.72, fbm(q));
	col = mix(col, vec3(0.97), cloud * 0.9);
	vec3 wn = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
	float ndl = dot(wn, normalize(sun_dir));
	float lit = clamp(ndl * 1.1 + 0.05, 0.0, 1.0);
	vec3 refl = reflect(-VIEW, NORMAL);
	float glint = pow(clamp(dot(refl, normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz)), 0.0, 1.0), 60.0) * (1.0 - land) * (1.0 - cloud);
	float night = smoothstep(0.1, -0.15, ndl);
	float cities = step(0.78, fbm(n * 120.0)) * land * night * (1.0 - cloud);
	vec3 city_col = mix(vec3(1.0, 0.7, 0.35), vec3(0.2, 1.0, 0.8), step(0.6, fbm(n * 30.0 + 9.0)));
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = col * lit + vec3(1.0, 0.95, 0.85) * glint * 1.5 + city_col * cities * 1.4 + vec3(0.35, 0.6, 1.0) * rim * (0.2 + lit);
}
"""


## Orbit: stars all round, Tethys filling the view below, the sun (a hot
## disc with a glow, where the level's directional light comes from) and a
## small grey moon. Placed far outside the station so the portholes frame them.
func _space(chapter: Dictionary, center: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var stars: Array = []
	for i in 1800:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var sz := rng.randf_range(0.6, 2.4) * (3.0 if rng.randf() < 0.03 else 1.0)
		stars.append(Transform3D(Basis().scaled(Vector3.ONE * sz), center + d * 1500.0))
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.albedo_color = Color(1.4, 1.4, 1.5)
	sm.disable_fog = true
	_mm(stars, q, sm)
	# The sun sits opposite the direction the level's sunlight travels.
	var light_dir := Basis.from_euler(Vector3(deg_to_rad(-38.0), deg_to_rad(35.0), 0.0)) * Vector3.FORWARD
	var sun_pos := center - light_dir * 1400.0
	var sun := MeshInstance3D.new()
	var ss := SphereMesh.new()
	ss.radius = 38.0
	ss.height = 76.0
	sun.mesh = ss
	var sun_m := StandardMaterial3D.new()
	sun_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sun_m.albedo_color = Color(4.0, 3.7, 3.2)
	sun_m.disable_fog = true
	sun.material_override = sun_m
	add_child(sun)
	sun.global_position = sun_pos
	var glow := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(420, 420)
	glow.mesh = gq
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	gm.albedo_texture = Mat.radial_texture(1.0)
	gm.albedo_color = Color(1.0, 0.85, 0.6, 0.8)
	gm.disable_fog = true
	glow.material_override = gm
	add_child(glow)
	glow.global_position = sun_pos
	# Tethys: a huge sphere below and to one side, lit from the sun.
	var planet := MeshInstance3D.new()
	var ps := SphereMesh.new()
	ps.radius = 3000.0
	ps.height = 6000.0
	ps.radial_segments = 160
	ps.rings = 80
	planet.mesh = ps
	var pm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = PLANET_SHADER
	pm.shader = sh
	pm.set_shader_parameter("sun_dir", -light_dir)
	planet.material_override = pm
	add_child(planet)
	planet.global_position = center + Vector3(0.0, -3400.0, 0.0) # 400 m below: a clearly curved horizon, like from the ISS
	_spin.append([planet, 0.0015])
	var moon := MeshInstance3D.new()
	var ms := SphereMesh.new()
	ms.radius = 30.0
	ms.height = 60.0
	moon.mesh = ms
	moon.material_override = Mat.flat(Color(0.55, 0.53, 0.5), 0.95, 0.0)
	add_child(moon)
	moon.global_position = center + Vector3(700.0, 260.0, 600.0)
	_space_extras(center, light_dir)


# ---------------------------------------------------------------- Mars

func _mars(center: Vector3, radius: float, rng: RandomNumberGenerator) -> void:
	var sand := Mat.surface("sand_01", 30.0, Color(0.78, 0.42, 0.26))
	var rock := Mat.surface("sand_01", 20.0, Color(0.5, 0.26, 0.16))
	var dunes: Array = []
	for i in 40:
		var a := TAU * i / 40.0 + rng.randf_range(-0.05, 0.05)
		var d := radius + rng.randf_range(15.0, 90.0)
		var w := rng.randf_range(40.0, 90.0)
		dunes.append(Transform3D(Basis(Vector3.UP, -a).scaled(Vector3(w, rng.randf_range(6.0, 18.0), w * 0.5)), center + Vector3(cos(a) * d, -3.0, sin(a) * d)))
	var sph := SphereMesh.new()
	sph.radial_segments = 24
	sph.rings = 10
	_mm(dunes, sph, sand)
	var mesas: Array = []
	for i in 10:
		var a := rng.randf() * TAU
		var d := radius + rng.randf_range(160.0, 320.0)
		var w := rng.randf_range(50.0, 120.0)
		var hh := rng.randf_range(25.0, 60.0)
		mesas.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(w, hh, w * 0.7)), center + Vector3(cos(a) * d, hh * 0.5 - 1.0, sin(a) * d)))
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.38
	cyl.bottom_radius = 0.5
	cyl.height = 1.0
	cyl.radial_segments = 9
	_mm(mesas, cyl, rock)
	# A shield volcano so wide it fills a quarter of the horizon.
	var volcano := MeshInstance3D.new()
	var vc := CylinderMesh.new()
	vc.top_radius = 120.0
	vc.bottom_radius = 900.0
	vc.height = 220.0
	vc.radial_segments = 48
	volcano.mesh = vc
	volcano.material_override = rock
	add_child(volcano)
	volcano.global_position = center + Vector3(-1100.0, 90.0, -900.0)
	# Phobos (lumpy, close) and Deimos (a bright dot).
	for m in [[Vector3(400, 520, -700), 28.0], [Vector3(-600, 700, 500), 9.0]]:
		var mi := MeshInstance3D.new()
		var s2 := SphereMesh.new()
		s2.radius = m[1]
		s2.height = m[1] * 1.6
		mi.mesh = s2
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color(0.45, 0.4, 0.36)
		mm.disable_fog = true
		mi.material_override = mm
		add_child(mi)
		mi.global_position = center + (m[0] as Vector3)


const GALAXY_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, fog_disabled, depth_draw_never;
uniform vec3 tint = vec3(0.6, 0.7, 1.0);
uniform float seed = 1.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233)) + seed) * 43758.5453); }
float n2(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 6; i++) { s += a * n2(p); p *= 2.1; a *= 0.5; } return s; }
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	// Two logarithmic spiral arms, a bright core, dust lanes and scattered stars.
	float arms = pow(0.5 + 0.5 * cos(2.0 * ang - log(r + 0.02) * 5.5), 3.0);
	float dust = fbm(p * 6.0);
	float core = exp(-r * 9.0) * 2.5;
	float disc = smoothstep(1.0, 0.1, r);
	float stars = step(0.996, h(floor(UV * 900.0))) * disc;
	float v = (arms * dust * 1.6 + core) * disc;
	vec3 col = mix(tint, vec3(1.0, 0.85, 0.65), clamp(core, 0.0, 1.0)) * v + vec3(stars);
	ALBEDO = col * 2.4;
}
"""

const GIANT_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled;
uniform vec3 sun_dir = vec3(0.5, 0.4, 0.7);
varying vec3 obj_n;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float n2(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void vertex() { obj_n = normalize(VERTEX); }
void fragment() {
	float lat = obj_n.y;
	float lon = atan(obj_n.z, obj_n.x);
	float turb = n2(vec2(lon * 6.0 + TIME * 0.01, lat * 30.0)) * 0.6 + n2(vec2(lon * 20.0, lat * 90.0)) * 0.3;
	float band = sin(lat * 26.0 + turb * 2.5);
	vec3 col = mix(vec3(0.85, 0.62, 0.42), vec3(0.98, 0.9, 0.78), band * 0.5 + 0.5);
	col = mix(col, vec3(0.6, 0.3, 0.2), smoothstep(0.7, 0.95, n2(vec2(lon * 3.0, lat * 12.0))) * 0.6);
	// A great storm.
	float storm = smoothstep(0.12, 0.0, length(vec2((lon - 0.8) * 0.6, lat + 0.25)));
	col = mix(col, vec3(0.75, 0.25, 0.15), storm);
	vec3 wn = normalize((MODEL_MATRIX * vec4(obj_n, 0.0)).xyz);
	float lit = clamp(dot(wn, normalize(sun_dir)) * 1.3 + 0.15, 0.03, 1.0);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = col * lit * 1.3 + vec3(1.0, 0.8, 0.6) * rim * lit * 0.6;
}
"""

const RING_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float bands = 0.5 + 0.5 * sin(r * 140.0) * sin(r * 37.0);
	float ring = smoothstep(0.55, 0.6, r) * smoothstep(1.0, 0.92, r) * (1.0 - smoothstep(0.74, 0.76, r) * smoothstep(0.79, 0.77, r));
	ALBEDO = vec3(0.9, 0.78, 0.62) * ring * (0.4 + bands * 0.6) * 0.8;
}
"""

const ATMO_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, fog_disabled;
void fragment() {
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.5);
	ALBEDO = vec3(0.3, 0.6, 1.0) * rim * 1.6;
}
"""


## A ringed gas giant high in the sky and a blue atmosphere limb on Tethys.
func _space_extras(center: Vector3, light_dir: Vector3) -> void:
	var giant := MeshInstance3D.new()
	var gs := SphereMesh.new()
	gs.radius = 260.0
	gs.height = 520.0
	gs.radial_segments = 96
	gs.rings = 48
	giant.mesh = gs
	var gm := ShaderMaterial.new()
	var gsh := Shader.new()
	gsh.code = GIANT_SHADER
	gm.shader = gsh
	gm.set_shader_parameter("sun_dir", -light_dir)
	giant.material_override = gm
	add_child(giant)
	giant.global_position = center + Vector3(-900.0, 420.0, -1300.0)
	giant.rotation = Vector3(0.35, 0.0, 0.25)
	var ring := MeshInstance3D.new()
	var rq := QuadMesh.new()
	rq.size = Vector2(1300, 1300)
	rq.orientation = PlaneMesh.FACE_Y
	ring.mesh = rq
	var rmat := ShaderMaterial.new()
	var rsh := Shader.new()
	rsh.code = RING_SHADER
	rmat.shader = rsh
	ring.material_override = rmat
	giant.add_child(ring)
	# Tethys' atmosphere: a thin glowing limb all along the horizon.
	var atmo := MeshInstance3D.new()
	var asp := SphereMesh.new()
	asp.radius = 3060.0
	asp.height = 6120.0
	asp.radial_segments = 160
	asp.rings = 80
	atmo.mesh = asp
	var am := ShaderMaterial.new()
	var ash := Shader.new()
	ash.code = ATMO_SHADER
	am.shader = ash
	atmo.material_override = am
	add_child(atmo)
	atmo.global_position = center + Vector3(0.0, -3400.0, 0.0)
	# Coloured star clusters.
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	for c in 5:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.05, 0.8), rng.randf_range(-1, 1)).normalized()
		var tint: Color = [Color(1.4, 0.8, 1.6), Color(0.8, 1.2, 1.8), Color(1.8, 1.3, 0.8)][c % 3]
		var ts: Array = []
		for i in 160:
			var off := Vector3(rng.randfn(0, 1), rng.randfn(0, 1), rng.randfn(0, 1)) * 60.0
			ts.append(Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.8, 2.6)), center + dir * 1450.0 + off))
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		sm.albedo_color = tint
		sm.disable_fog = true
		_mm(ts, q, sm)


## A spiral galaxy and two nebula clouds hanging in the black, seen through
## the station's big windows.
func _galaxy(center: Vector3) -> void:
	var specs := [
		[Vector3(900, 350, -1100), 900.0, Color(0.55, 0.65, 1.0), 1.0],
		[Vector3(-1200, 500, 400), 1300.0, Color(1.0, 0.35, 0.55), 7.0], # a magenta nebula
		[Vector3(600, 150, 1200), 1100.0, Color(0.3, 0.9, 0.8), 13.0], # teal
	]
	for g in specs:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(g[1], g[1])
		mi.mesh = q
		var m := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = GALAXY_SHADER
		m.shader = sh
		m.set_shader_parameter("tint", g[2])
		m.set_shader_parameter("seed", g[3])
		mi.material_override = m
		add_child(mi)
		mi.global_position = center + (g[0] as Vector3)
		mi.look_at(center, Vector3.UP)
		mi.rotate_object_local(Vector3.FORWARD, float(g[3]))


## Mars has a thin atmosphere: space shows through it. A dim star field
## (brighter toward the zenith), two small, lumpy moons, and one pale blue
## point low over the horizon. None of it is fogged; the sky tint shows behind.
func _mars_sky(center: Vector3, rng: RandomNumberGenerator) -> void:
	var stars: Array = []
	for i in 900:
		var az := rng.randf() * TAU
		var el := asin(rng.randf_range(0.05, 1.0)) # more near the zenith
		var d := Vector3(cos(el) * cos(az), sin(el), cos(el) * sin(az))
		var sz := rng.randf_range(1.5, 4.5) * (1.6 if rng.randf() < 0.05 else 1.0)
		var xf := Transform3D(Basis().scaled(Vector3.ONE * sz), center + d * 2600.0)
		stars.append(xf.looking_at(center, Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT))
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.albedo_color = Color(1.0, 0.95, 0.9, 0.55)
	sm.disable_fog = true
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mm(stars, q, sm)
	# Two moons: lumpy grey rocks, one larger and higher, one tiny and low.
	for spec in [[Vector3(-0.45, 0.42, -0.79), 70.0, Color(0.42, 0.38, 0.35)], [Vector3(0.7, 0.18, 0.69), 26.0, Color(0.55, 0.5, 0.46)]]:
		var moon := MeshInstance3D.new()
		var ms := SphereMesh.new()
		ms.radius = 1.0
		ms.height = 2.0
		ms.radial_segments = 20
		ms.rings = 10
		moon.mesh = ms
		var mm := StandardMaterial3D.new()
		mm.albedo_color = spec[2]
		mm.roughness = 1.0
		mm.disable_fog = true
		moon.material_override = mm
		moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		moon.scale = Vector3(1.0, 0.78, 0.86) * float(spec[1])
		moon.rotation = Vector3(rng.randf(), rng.randf(), rng.randf())
		moon.position = center + (spec[0] as Vector3).normalized() * 2300.0
		add_child(moon)
	var home := MeshInstance3D.new() # a pale blue point of light low in the sky
	var hq := QuadMesh.new()
	hq.size = Vector2(14, 14)
	home.mesh = hq
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hm.albedo_color = Color(0.55, 0.75, 1.0, 0.9)
	hm.disable_fog = true
	home.material_override = hm
	add_child(home)
	var hp := center + Vector3(0.3, 0.12, -0.95).normalized() * 2500.0
	home.global_position = hp
	home.look_at(center, Vector3.UP)
