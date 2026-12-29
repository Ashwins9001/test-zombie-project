extends Node3D
## Dev tool: open tools/character_preview.tscn and press F6 to see every
## character placeholder (or your Blender models in assets/models/) side by
## side under neutral light, slowly turning.

const Humanoid = preload("res://scripts/actors/humanoid.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const BLOOM := Color(0.25, 0.95, 0.75)

var _bodies: Array = []


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.06, 0.07)
	env.ambient_light_color = Color(0.5, 0.55, 0.6)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	floor_mi.mesh = plane
	floor_mi.material_override = Mat.surface("asphalt_02", 4.0, Color(0.6, 0.6, 0.6))
	add_child(floor_mi)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.5, 6.5)
	cam.rotation_degrees = Vector3(-6, 0, 0)
	cam.fov = 55
	cam.current = true
	add_child(cam)

	if Game.cmd.has("shot"): # --shot=path.png saves a screenshot and quits
		get_tree().create_timer(float(Game.cmd.get("shot_delay", 3.0))).timeout.connect(func():
			get_viewport().get_texture().get_image().save_png(String(Game.cmd["shot"]))
			get_tree().quit())
	if Game.cmd.has("close"): # --close: camera up close on the zombie faces
		cam.position = Vector3(float(Game.cmd.get("cx", 1.3)), float(Game.cmd.get("cy", 1.6)), float(Game.cmd.get("cz", 2.0)))
		cam.fov = 35
	var jackets := [Color(0.24, 0.26, 0.17), Color(0.36, 0.1, 0.09)]
	var visors := [Color(0.35, 0.9, 1.0), Color(1.0, 0.55, 0.2)]
	for i in 2:
		_add(Vector3(-3.0 + i * 1.3, 0, 0), {
			"zombie": false,
			"skin": Mat.organic(Color(0.72, 0.55, 0.43), 0.15, 0.0, 0.6, 0.0, 10),
			"shirt": Mat.organic(jackets[i], 0.4, 0.05, 0.9, 0.0, 20),
			"pants": Mat.organic(Color(0.12, 0.12, 0.13), 0.35, 0.0, 0.95, 0.0, 30),
			"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
			"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2),
			"armor": Mat.surface("rusty_metal_02", 0.8, (jackets[i] as Color).lightened(0.35), 0.45, 0.65),
			"visor": Mat.emissive(visors[i], 3.0),
			"model": "res://assets/models/survivor.glb",
		}, false, 1.0)
	var skins := [Color(0.55, 0.55, 0.47), Color(0.45, 0.52, 0.42), Color(0.78, 0.76, 0.72)]
	for i in 3:
		_add(Vector3(0.0 + i * 1.3, 0, 0), {
			"zombie": true,
			"skin": Mat.organic(skins[i], 0.35, 0.4, 0.55, 0.25, 100 + i),
			"shirt": Mat.organic(Color(0.3, 0.32, 0.22), 0.5, 0.7, 0.95, 0.0, 200 + i),
			"pants": Mat.organic(Color(0.12, 0.14, 0.2), 0.45, 0.4, 0.95, 0.0, 300 + i),
			"shoes": Mat.flat(Color(0.07, 0.06, 0.05), 0.8),
			"eyes": Mat.emissive(BLOOM, 1.4),
			"veins": Mat.emissive(BLOOM.darkened(0.2), 0.8),
			"rng_seed": i * 7 + 3,
			"long_sleeves": i != 1,
			"belly": i == 1,
			"bulk": [1.0, 1.4, 0.8][i],
			"model": "res://assets/models/husk.glb",
		}, true, 1.0)


func _add(pos: Vector3, cfg: Dictionary, zombie: bool, s: float) -> void:
	var h := Humanoid.new()
	h.build(cfg)
	h.is_zombie = zombie
	h.arms_forward = zombie
	h.hunch = 0.25 if zombie else 0.0
	h.scale = Vector3.ONE * s
	h.position = pos
	if Game.cmd.has("close"):
		h.rotation.y = PI # face the camera
	add_child(h)
	_bodies.append(h)


func _process(delta: float) -> void:
	for h in _bodies:
		if not Game.cmd.has("close"):
			h.rotation.y += delta * 0.4
		h.animate(delta, 0.0)
