extends Node3D
## One chapter of the campaign (scenes/level.tscn).
##
## On every peer: builds the same map (seeded), the lighting/fog/rain, the
## HUD and post-processing, the cutscene player, and the MultiplayerSpawners
## for players and enemies.
##
## On the host only: bakes the navigation mesh, spawns the players once every
## peer has loaded, runs the AI Director, story events (radio lines, jump
## scares, boss fights, the pump finale), throwables and enemy projectiles,
## and checks for chapter complete / team wiped.
##
## Peers talk to the host through @rpc functions here, e.g. a player pressing E
## on a pickup calls request_interact.rpc_id(1, name), the host validates it and
## broadcasts the result with _interact_done.rpc(name).
##
## "Progress" = how far along the route (in metres) a point is. Events in
## data/campaign.gd fire when the furthest survivor passes their `at` distance.

const Builder = preload("res://scripts/level/level_builder.gd")
const Director = preload("res://scripts/level/director.gd")
const Cutscene = preload("res://scripts/level/cutscene.gd")
const PlayerScript = preload("res://scripts/actors/player.gd")
const ZombieScript = preload("res://scripts/actors/zombie.gd")
const ThrowableScript = preload("res://scripts/actors/throwable.gd")
const ProjectileScript = preload("res://scripts/actors/projectile.gd")
const Humanoid = preload("res://scripts/actors/humanoid.gd")
const Hud = preload("res://scripts/ui/hud.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")
const Catalog = preload("res://data/catalog.gd")
const Campaign = preload("res://data/campaign.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const TruckScript = preload("res://scripts/level/truck.gd")
const CrowdLod = preload("res://scripts/level/crowd_lod.gd")
const Backdrop = preload("res://scripts/level/backdrop.gd")
const AMBIENT := 1.7 # ambient (fill) light energy
const EXPOSURE := 2.0 # camera exposure; the Brightness setting multiplies this
const HeliScript = preload("res://scripts/level/heli.gd")
const BarricadeScript = preload("res://scripts/level/barricade.gd")
const LAYER_WORLD := 1

var chapter: Dictionary
var info: Dictionary
var builder
var path: Array = []
var nav_region: NavigationRegion3D
var fx_root: Node3D
var players_root: Node3D
var zombies_root: Node3D
var throw_root: Node3D
var player_spawner: MultiplayerSpawner
var zombie_spawner: MultiplayerSpawner
var director
var hud
var cutscene
var post_material: ShaderMaterial
var env: Environment
var moon: DirectionalLight3D
var rain: GPUParticles3D
var local_player = null
var spectate_cam: Camera3D
var objective := ""
var cinematic := false # true while a cutscene plays: no input, enemies frozen

# Shared event state (kept in sync by RPCs)
var door_open := false
var boss_active := false
var pumps_on := 0
var finale_state := 0 # 0 waiting, 1 pumps running, 2 engine warming up, 3 ready to board, 4 leaving
var finale_left := 0.0
var _gas_zones: Array = [] # [position, seconds left]
var _blockades_open := {} # progress -> true

# Host-only state
var _ready_peers := {}
var _nav_baked := false
var _players_spawned := false
var _spawn_timeout := 12.0
var _zombie_id := 0
var _throw_id := 0
var _proj_id := 0
var _events_done := {}
var _fail_t := -1.0
var _finished := false
var _molotov_zones: Array = [] # [position, seconds left, tick timer]
var _gas_tick := 0.0
var _boss_node = null
var _boss_event := -1
var _debug_t := 0.0
var _spawn_progress: Array = [] # progress of each director spawn point
var truck = null # Rook's truck in the escort chapter
var _truck_lost := false
var _truck_nag_t := 0.0
var heli = null # hospital chapter's evac helicopter
var heli_active := false
var barricades_root: Node3D
var _barricade_id := 0
var holdout_index := -1 # event index of the running holdout (-1 = none)
var holdout_wave := 0
var holdout_breather := 0.0
var holdout_in_wave := false
var _holdout_wave_t := 0.0
var _lightning_t := 12.0
var _flash := 0.0
var _moon_energy := 0.3
var stair_door_open := false # Kestrel Tower: the door between the roof and the stairwell
var _lurkers: Array = [] # Kestrel Tower: infected loitering behind that door
var _lurk_t := 0.0


func _ready() -> void:
	name = "Level"
	if not Game.in_campaign:
		# Running level.tscn directly from the editor (F6): start a solo test
		# session. --chapter=N on the command line picks the chapter.
		Net.start_solo()
		Game.reset_loadout()
		Game.in_campaign = true
		Game.chapter_index = int(Game.cmd.get("chapter", 0))
	chapter = Game.current_chapter()
	_build_environment()
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Nav"
	add_child(nav_region)
	builder = Builder.new()
	info = builder.build(nav_region, chapter)
	path = info["path"]
	for p in info["spawn_points"]:
		_spawn_progress.append(Builder.progress_of(path, p))

	fx_root = _container("Fx")
	players_root = _container("Players")
	zombies_root = _container("Zombies")
	throw_root = _container("Throwables")
	barricades_root = _container("Barricades")
	if info.has("heli_pad"):
		heli = HeliScript.new()
		heli.setup(self, info["heli_pad"], info["heli_yaw"], info["pad_b"])
		add_child(heli)
		if Game.cmd.has("autoheli") and multiplayer.is_server(): # dev flag: the host takes the stick and an autopilot flies
			get_tree().create_timer(4.0).timeout.connect(func():
				heli.autopilot = true
				heli.request_pilot(1))
	if chapter.has("truck"):
		truck = TruckScript.new()
		truck.setup(self, path, chapter["truck"], info["length"])
		add_child(truck)
	player_spawner = NetUtil.add_spawner(self, "PlayerSpawner", players_root, _spawn_player)
	zombie_spawner = NetUtil.add_spawner(self, "ZombieSpawner", zombies_root, _spawn_zombie)

	add_child(CrowdLod.new())
	var backdrop := Backdrop.new()
	add_child(backdrop)
	backdrop.build(chapter, info["bounds"])
	_warmup()
	_add_post_fx()
	hud = Hud.new()
	hud.level = self
	add_child(hud)
	cutscene = Cutscene.new()
	cutscene.level = self
	add_child(cutscene)
	_add_ambience()
	if chapter["rain"]:
		_add_rain()
	objective = chapter["objective"]
	hud.set_objective(objective)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Game.graphics_changed.connect(_apply_graphics)
	_apply_graphics()
	_play_intro()
	if Game.cmd.has("shot"): # dev flag: --shot=C:/path.png [--shot_delay=S] saves a screenshot, --shot_tp uses third person
		get_tree().create_timer(float(Game.cmd.get("shot_delay", 12.0))).timeout.connect(_dev_screenshot)

	if multiplayer.is_server():
		director = Director.new()
		director.level = self
		add_child(director)
		_bake_navigation()
		_ready_peers[1] = true
		multiplayer.peer_disconnected.connect(_on_peer_left)
	else:
		_client_ready.rpc_id(1)


## Cache everything a fight needs while the level loads, so the first horde
## doesn't stutter: every enemy material (procedural textures), one body of each
## enemy type and one of each effect. They're built 200 m underground (out of
## sight; the renderer still prepares their shaders) and deleted a moment later.
func _warmup() -> void:
	var t := Time.get_ticks_msec()
	ZombieScript.prewarm_materials()
	var warm := Node3D.new()
	warm.name = "Warmup"
	warm.position = Vector3(0, -200, 0)
	add_child(warm)
	var i := 0
	for type in Catalog.ENEMIES.keys():
		var z := ZombieScript.new()
		z.zombie_type = type
		z.look_seed = 1000 + i
		z.stats = Catalog.ENEMIES[type]
		z.scale_f = float(z.stats["scale"])
		z.is_boss = z.stats.get("boss", false)
		z.flying = type == "wisp"
		if z.flying:
			z._build_wisp()
		else:
			z._build_body()
		for c in z.get_children():
			z.remove_child(c)
			warm.add_child(c)
			if c is Node3D:
				(c as Node3D).position = Vector3(i * 3.0, 0, 0)
		z.free()
		i += 1
	Fx.blood(warm, warm.global_position, Vector3.UP)
	Fx.explosion(warm, warm.global_position)
	Fx.fire(warm, warm.global_position, 1.0)
	get_tree().create_timer(2.0).timeout.connect(warm.queue_free)
	print("[Level] warmed up enemy assets in %d ms" % (Time.get_ticks_msec() - t))


func _dev_screenshot() -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(String(Game.cmd["shot"]))
	print("[Level] screenshot saved")
	if Game.cmd.has("shot_quit"):
		get_tree().quit()


func _container(n: String) -> Node3D:
	var node := Node3D.new()
	node.name = n
	add_child(node)
	return node


# ---------------------------------------------------------------- environment

func _build_environment() -> void:
	env = Environment.new()
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = load("res://assets/textures/night_sky.hdr")
	sky_mat.energy_multiplier = float(chapter.get("sky_energy", 0.45)) * 1.6
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# Ambient = the soft fill light that reaches everything, even in shadow.
	# A night sky is nearly black, so most of the fill comes from a cool
	# blue-grey colour instead: dark and moody, but you can see shapes.
	env.ambient_light_energy = AMBIENT
	env.ambient_light_sky_contribution = 0.25
	env.ambient_light_color = (chapter.get("ambient_color", Color(0.27, 0.3, 0.38)) as Color).lightened(0.3)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = EXPOSURE
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.0
	env.ssr_enabled = true # wet street reflections
	env.ssr_max_steps = 48
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	var fog_color: Color = chapter["fog_color"]
	env.fog_enabled = true
	env.fog_light_color = fog_color.lightened(0.12)
	env.fog_density = 0.012
	env.fog_sky_affect = 0.85
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = float(chapter["fog_density"]) * 0.55
	# By default volumetric fog ignores ambient light, which makes it a black,
	# light-swallowing haze: let the ambient light brighten it instead.
	env.volumetric_fog_ambient_inject = 0.8
	env.volumetric_fog_albedo = Color(0.7, 0.72, 0.78)
	# A faint glow in the fog, so buildings show up as dark shapes against it.
	env.volumetric_fog_emission = fog_color * 0.6 + Color(0.018, 0.022, 0.032)
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 70.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.1
	env.adjustment_saturation = 0.78
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	moon = DirectionalLight3D.new()
	moon.light_color = chapter.get("moon_color", Color(0.55, 0.62, 0.85))
	_moon_energy = float(chapter.get("moon_energy", 0.3)) * 1.8
	moon.light_energy = _moon_energy
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 60.0
	moon.light_volumetric_fog_energy = 0.4
	moon.rotation_degrees = Vector3(-38, 35, 0)
	add_child(moon)


## Apply the graphics settings (Game.settings) to this level's effects.
func _apply_graphics() -> void:
	var s: Dictionary = Game.settings
	env.glow_enabled = s["bloom"]
	env.ssao_enabled = s["ssao"]
	env.ssr_enabled = s["reflections"]
	env.volumetric_fog_enabled = s["volumetric_fog"]
	env.tonemap_exposure = EXPOSURE * float(s.get("brightness", 1.0))
	env.ssil_enabled = s.get("ssil", true)
	env.fog_density = 0.012 if s["volumetric_fog"] else 0.022 # plain fog keeps the mood when volumetrics are off
	moon.shadow_enabled = s["shadows"]
	_set_shadows(nav_region, s["shadows"])
	if post_material:
		post_material.set_shader_parameter("grain", 0.055 if s["film_fx"] else 0.0)
		post_material.set_shader_parameter("vignette", 0.55 if s["film_fx"] else 0.25)
		post_material.set_shader_parameter("aberration", 0.0012 if s["film_fx"] else 0.0)


func _set_shadows(node: Node, on: bool) -> void:
	for c in node.get_children():
		if c is Light3D:
			if not c.has_meta("had_shadow"):
				c.set_meta("had_shadow", (c as Light3D).shadow_enabled)
			(c as Light3D).shadow_enabled = on and bool(c.get_meta("had_shadow"))
		_set_shadows(c, on)


func _add_post_fx() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_material = ShaderMaterial.new()
	post_material.shader = load("res://shaders/post_process.gdshader")
	rect.material = post_material
	layer.add_child(rect)


func _add_ambience() -> void:
	add_child(Sfx.make_loop_player("wind", -16.0))
	add_child(Sfx.make_loop_player("drone", -20.0))
	if chapter["rain"]:
		add_child(Sfx.make_loop_player("rain", -11.0))


func _add_rain() -> void:
	rain = GPUParticles3D.new()
	rain.amount = 5000
	rain.lifetime = 1.1
	rain.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 0.5, 22)
	pm.direction = Vector3(0.1, -1, 0)
	pm.spread = 3.0
	pm.initial_velocity_min = 20.0
	pm.initial_velocity_max = 26.0
	pm.gravity = Vector3(0, -12, 0)
	rain.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.012, 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.7, 0.75, 0.85, 0.28)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	quad.material = m
	rain.draw_pass_1 = quad
	rain.local_coords = false
	add_child(rain)


func _bake_navigation() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = LAYER_WORLD
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.5
	var b: AABB = info["bounds"]
	nm.filter_baking_aabb = b
	nav_region.navigation_mesh = nm
	if not nav_region.bake_finished.is_connected(_on_nav_baked):
		nav_region.bake_finished.connect(_on_nav_baked)
	# The helicopter moves: keep it out of the baked navmesh. (Parked on a
	# roof, it otherwise turns into part of the "level" and can cut the
	# stairwell under it out of the mesh.) The geometry is gathered during
	# this call, so its layer can be restored right after.
	# The Kestrel stairwell door is left out too: the navmesh always has the
	# doorway, and the closed door just blocks bodies physically. Opening it
	# then needs no rebake.
	var movers: Array = []
	if heli:
		movers.append(heli)
	if info.get("stair_door") != null:
		movers.append(info["stair_door"])
	var layers: Array = []
	for m in movers:
		layers.append(m.collision_layer)
		m.collision_layer = 0
	nav_region.bake_navigation_mesh(true)
	for i in movers.size():
		if movers[i] == info.get("stair_door") and stair_door_open:
			continue # opened meanwhile: stays off
		movers[i].collision_layer = layers[i]


## --debug: check that the stairwells connect (roof -> street) in the navmesh.
func _debug_nav_check() -> void:
	var map := get_world_3d().navigation_map
	var checks := []
	if info.has("heli_pad"):
		checks.append(["hospital roof -> route start", info["heli_pad"], path[0]])
	if info.has("pad_b"):
		var ez: AABB = info["end_zone"]
		checks.append(["Kestrel roof -> shelter", info["pad_b"], ez.get_center()])
	for c in checks:
		var pts := NavigationServer3D.map_get_path(map, c[1], c[2], true)
		var end_gap := INF if pts.is_empty() else (pts[pts.size() - 1] as Vector3).distance_to(NavigationServer3D.map_get_closest_point(map, c[2]))
		print("[Debug] nav %s: %d points, ends %.1f m from target  (from snaps %.1f m, to snaps %.1f m)" % [c[0], pts.size(), end_gap, (c[1] as Vector3).distance_to(NavigationServer3D.map_get_closest_point(map, c[1])), (c[2] as Vector3).distance_to(NavigationServer3D.map_get_closest_point(map, c[2]))])


func _on_nav_baked() -> void:
	if not _nav_baked:
		print("[Level] navigation baked")
		if Game.cmd.has("debug"):
			get_tree().create_timer(1.0).timeout.connect(_debug_nav_check)
	_nav_baked = true
	_try_spawn_players()


# ---------------------------------------------------------------- cutscenes

## The chapter's opening fly-through (once per chapter; restarts skip it).
func _play_intro() -> void:
	var seen: bool = Game.seen_cutscenes.has(Game.chapter_index)
	if seen or Game.cmd.has("skipcutscene") or DisplayServer.get_name() == "headless":
		hud.show_intro(chapter)
		return
	Game.seen_cutscenes[Game.chapter_index] = true
	var lines: Array = chapter.get("cutscene", [])
	var total := maxf(10.0, 4.6 * lines.size())
	var length: float = info["length"]
	var door: Vector3 = (info["start_door"] as Node3D).global_position
	var start_dir := Builder.dir_at(path, 0.0)
	var shots := [
		{"from": Builder.point_at(path, length) + Vector3.UP * 30.0, "to": Builder.point_at(path, length * 0.55) + Vector3.UP * 24.0,
			"look": Builder.point_at(path, length * 0.6), "look_to": Builder.point_at(path, length * 0.2), "time": total * 0.55},
		{"from": door + start_dir * 22.0 + Vector3.UP * 3.0, "to": door + start_dir * 9.0 + Vector3.UP * 1.8,
			"look": door + Vector3.UP * 1.2, "look_to": door + Vector3.UP * 1.3, "time": total * 0.45},
	]
	if truck:
		var tp: Vector3 = truck.global_position
		var tdir: Vector3 = -truck.global_transform.basis.z
		var tside := Vector3(-tdir.z, 0, tdir.x)
		shots[1] = {"from": tp + tdir * 9.0 + tside * 4.0 + Vector3.UP * 1.5, "to": tp + tdir * 6.0 + tside * 5.5 + Vector3.UP * 2.0,
			"look": tp + Vector3.UP * 1.2, "look_to": tp - tdir * 2.0 + Vector3.UP * 1.0, "time": total * 0.45}
	cutscene.play(shots, lines, chapter["subtitle"], chapter["title"], func(): hud.set_objective(objective))


@rpc("authority", "call_local", "reliable")
func _boss_intro(event_index: int, pos: Vector3) -> void:
	var e: Dictionary = chapter["events"][event_index]
	var stats: Dictionary = Catalog.ENEMIES[e["boss"]]
	boss_active = true
	var at: float = float(e["at"])
	var dir := Builder.dir_at(path, at)
	var side := Vector3(-dir.z, 0, dir.x)
	var h: float = 1.6 * float(stats["scale"])
	var shots := [
		{"from": pos - dir * 14.0 + side * 6.0 + Vector3.UP * 1.0, "to": pos - dir * 9.0 + side * 3.0 + Vector3.UP * 0.8,
			"look": pos + Vector3.UP * h, "time": 2.6},
		{"from": pos - dir * 4.5 - side * 2.0 + Vector3.UP * 0.5, "to": pos - dir * 3.8 - side * 1.0 + Vector3.UP * 0.6,
			"look": pos + Vector3.UP * h * 1.1, "time": 2.4},
	]
	Sfx.play_3d("boss_roar", pos + Vector3.UP * 2.0, 12.0, 0.0, 200.0)
	cutscene.play(shots, [[String(stats["name"]).to_upper(), stats.get("desc", "")]], "", String(stats["name"]).to_upper())


@rpc("authority", "call_local", "reliable")
func _play_ending() -> void:
	finale_state = 4
	var f: Dictionary = info["finale"]
	var boat: Node3D = f["boat"]
	var boat_pos: Vector3 = f["boat_pos"]
	var pier_end: Vector3 = f["pier_end"]
	var dir := (boat_pos - pier_end).normalized()
	var side := Vector3(-dir.z, 0, dir.x)
	var tween := create_tween()
	tween.tween_interval(2.0)
	tween.tween_property(boat, "position", f["boat_away"], 18.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	var shots := [
		{"from": pier_end + side * 8.0 + Vector3.UP * 3.0, "to": pier_end + side * 4.0 + Vector3.UP * 4.0,
			"look": boat_pos, "look_to": boat_pos + dir * 30.0, "time": 7.0},
		{"from": boat_pos + dir * 60.0 + Vector3.UP * 25.0, "to": boat_pos + dir * 90.0 + Vector3.UP * 35.0,
			"look": boat_pos + dir * 30.0, "look_to": pier_end - dir * 40.0, "time": 8.0},
	]
	# Hide the players: they're "on the boat" now.
	for p in get_players():
		p.visible = false
	cutscene.play(shots, Campaign.ENDING_CUTSCENE, "", "", func():
		if multiplayer.is_server():
			_complete())


## The chapter's closing scene in the shelter, after the beacon is lit: the
## camera drifts through the safe room over the squad while the radio (and
## whatever the survivors find in there) tells the next part of the story.
## Lines come from the chapter's "outro". The host ends the chapter when it's
## over; every peer plays the same length, so they finish together.
@rpc("authority", "call_local", "reliable")
func _play_outro() -> void:
	var lines: Array = chapter.get("outro", [])
	var headless := DisplayServer.get_name() == "headless" and not Game.cmd.has("forcecutscene") # --forcecutscene: run it headless too (tests)
	var skip: bool = lines.is_empty() or Game.cmd.has("skipcutscene") or headless
	print("[Level] chapter outro (%d lines%s)" % [lines.size(), ", skipped" if skip else ""])
	if skip or info.get("beacon", {}).is_empty():
		if multiplayer.is_server():
			_complete()
		return
	var beacon: Vector3 = info["beacon"]["node"].global_position
	var zone: AABB = info["end_zone"]
	var c := zone.get_center()
	var into := Vector3(c.x - beacon.x, 0.0, c.z - beacon.z).normalized() # from the beacon towards the door
	var side := Vector3(-into.z, 0, into.x)
	var squad := c + into * 0.5
	var n := 0
	var sum := Vector3.ZERO
	for p in get_players():
		if not p.dead:
			sum += p.global_position
			n += 1
	if n > 0:
		squad = sum / n
	var total := maxf(12.0, 5.0 * lines.size())
	var shots := [
		{"from": beacon + into * 0.6 + side * 1.8 + Vector3.UP * 2.5, "to": beacon + into * 1.2 - side * 1.2 + Vector3.UP * 2.2,
			"look": squad + Vector3.UP * 1.2, "look_to": squad + Vector3.UP * 1.0, "time": total * 0.4},
		{"from": squad + into * 2.6 - side * 1.4 + Vector3.UP * 1.5, "to": squad + into * 2.0 + side * 1.0 + Vector3.UP * 1.6,
			"look": beacon + Vector3.UP * 1.3, "look_to": squad + Vector3.UP * 1.3, "time": total * 0.35},
		{"from": squad + Vector3.UP * 3.2 + side * 0.3, "to": squad + Vector3.UP * 3.8 - into * 1.0,
			"look": squad, "look_to": beacon + Vector3.UP * 0.5, "time": total * 0.25},
	]
	# Keep every camera position inside the room (rooms are turned in 90°
	# steps, so the zone's box fits the room snugly).
	for shot in shots:
		for k in ["from", "to"]:
			var v: Vector3 = shot[k]
			shot[k] = Vector3(clampf(v.x, zone.position.x + 0.3, zone.end.x - 0.3), v.y, clampf(v.z, zone.position.z + 0.3, zone.end.z - 0.3))
	cutscene.play(shots, lines, "", "", func():
		if multiplayer.is_server():
			_complete())


# ---------------------------------------------------------------- spawning

@rpc("any_peer", "call_remote", "reliable")
func _client_ready() -> void:
	_ready_peers[multiplayer.get_remote_sender_id()] = true
	_try_spawn_players()


func _try_spawn_players(force: bool = false) -> void:
	if _players_spawned or not multiplayer.is_server():
		return
	if not _nav_baked and not force:
		return
	if not force:
		for id in Net.players.keys():
			if not _ready_peers.has(id):
				return
	_players_spawned = true
	var ids := Net.players.keys()
	ids.sort()
	var spawns: Array = info["player_spawns"]
	var yaw := 0.0
	var start_at := float(Game.cmd.get("start_at", -1.0)) # dev/test flag: start further along the route
	for i in ids.size():
		var id: int = ids[i]
		if not _ready_peers.has(id):
			continue
		var pos: Vector3 = spawns[i % spawns.size()]
		if start_at >= 0.0:
			var d := Builder.dir_at(path, start_at)
			pos = Builder.point_at(path, start_at) + Vector3(-d.z, 0, d.x) * (i - 1.5) + Vector3.UP * 0.2
			yaw = atan2(-d.x, -d.z)
			if truck: # escort chapter test: start on the truck bed
				# (computed, not read back: an AnimatableBody's new transform only applies on the next physics step)
				pos = truck.transform_at(truck.dist) * Vector3(-0.6 + 0.4 * (i % 4), TruckScript.BED_HEIGHT + 0.3, 0.6 + 0.5 * (i / 4))
		if heli and Game.cmd.has("heliplay"): # helicopter playtest: start in the helicopter, player 1 at the stick
			pos = heli.seat(i) if i > 0 else heli.pilot_seat() + Vector3.UP * 0.3
			yaw = heli.current_yaw()
		if Game.cmd.has("debug"):
			print("[Debug] spawn %d at %s" % [id, pos])
		player_spawner.spawn({"peer": id, "name": Net.player_name(id), "look": int(Net.players[id]["index"]),
			"pos": pos, "yaw": yaw})
	_place_screamers()
	if heli and Game.cmd.has("heliplay") and multiplayer.is_server():
		get_tree().create_timer(0.5).timeout.connect(func(): heli.request_pilot(ids[0]))
	if Game.cmd.has("autodoor") or start_at >= 0.0 or Game.cmd.has("heliplay"): # dev/test flag: open the shelter door automatically
		get_tree().create_timer(2.0).timeout.connect(func(): request_interact("Door"))
	if Game.cmd.has("testhorde"): # dev/test flag: send a horde right away
		get_tree().create_timer(6.0).timeout.connect(func(): director.start_horde(15))
	if Game.cmd.has("autoshelter"): # dev/test flag: jump everyone into the shelter and light the beacon (tests the outro)
		get_tree().create_timer(5.0).timeout.connect(func():
			var ez: AABB = info["end_zone"]
			for p in get_players():
				p.global_position = ez.get_center() + Vector3(randf_range(-0.8, 0.8), -ez.size.y * 0.5 + 1.2, randf_range(-0.8, 0.8))
			get_tree().create_timer(1.0).timeout.connect(func(): request_interact("Beacon")))


func _spawn_player(data: Dictionary) -> Node:
	var p := PlayerScript.new()
	p.setup(data, self)
	print("[Level] peer %d: spawned player %s (%s)" % [multiplayer.get_unique_id(), data["peer"], data["name"]])
	if int(data["peer"]) == multiplayer.get_unique_id():
		local_player = p
	return p


func _spawn_zombie(data: Dictionary) -> Node:
	var z := ZombieScript.new()
	z.setup(data, self)
	return z


## Host: create an enemy that appears on every peer.
func spawn_zombie(type: String, pos: Vector3, aggro: bool, extra: Dictionary = {}) -> void:
	_zombie_id += 1
	var data := {"type": type, "pos": pos, "aggro": aggro, "seed": randi(), "id": _zombie_id}
	data.merge(extra)
	zombie_spawner.spawn(data)


## Host: hide a few dormant Screamers at dark spots along the route.
func _place_screamers() -> void:
	var points: Array = info["scare_points"].duplicate()
	points.shuffle()
	var used: Array = []
	var want := 3 + mini(Game.chapter_index, 1)
	for p in points:
		if used.size() >= want:
			break
		var prog := Builder.progress_of(path, p)
		if prog < 35.0:
			continue
		var ok := true
		for u in used:
			if absf(u - prog) < 35.0:
				ok = false
		if ok:
			used.append(prog)
			spawn_zombie("screamer", p + Vector3.UP * 0.1, false, {"dormant": true, "yaw": randf() * TAU})


func _on_peer_left(id: int) -> void:
	var p := players_root.get_node_or_null(str(id))
	if p:
		p.queue_free()


# ---------------------------------------------------------------- queries used by AI

func get_players() -> Array:
	return players_root.get_children()


func get_player(peer: int):
	return players_root.get_node_or_null(str(peer))


func alive_player_count() -> int:
	var n := 0
	for p in get_players():
		if not p.dead:
			n += 1
	return n


func nearest_player(pos: Vector3):
	var best = null
	var best_d := INF
	for p in get_players():
		if p.dead:
			continue
		var d := pos.distance_squared_to(p.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


## Safe zones (helipad roofs): enemies never pick a target standing in one,
## the director doesn't spawn while every survivor is in one, and wandering
## infected turn back at their edge. So the launch pad is a calm place to
## board, and you arrive on Kestrel Tower without a welcoming party.
func is_safe(pos: Vector3) -> bool:
	for z in info.get("safe_zones", []):
		if (z as AABB).has_point(pos):
			return true
	return false


func all_players_safe() -> bool:
	if info.get("safe_zones", []).is_empty():
		return false
	for p in get_players():
		if not p.dead and not is_safe(p.global_position):
			return false
	return true


## The nearest survivor an enemy may go after (not one in a safe zone).
func nearest_target(pos: Vector3):
	var best = null
	var best_d := INF
	for p in get_players():
		if p.dead or is_safe(p.global_position):
			continue
		var d := pos.distance_squared_to(p.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


func distance_to_nearest_player(pos: Vector3) -> float:
	var p = nearest_player(pos)
	return INF if p == null else pos.distance_to(p.global_position)


func has_line_of_sight(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## How far along the route the furthest living survivor is (metres).
func front_progress() -> float:
	var best := 0.0
	for p in get_players():
		if not p.dead:
			best = maxf(best, Builder.progress_of(path, p.global_position))
	return best


## The next Bloom wall still standing (or INF).
func _blocked_from() -> float:
	var b := INF
	for bl in info["blockades"]:
		if not _blockades_open.has(bl["at"]):
			b = minf(b, float(bl["at"]))
	return b


## Host: pick a spawn point between min_d and max_d metres from the nearest
## survivor that no survivor can currently see. ahead = prefer ahead of the team.
func spawn_point_for_director(min_d: float, max_d: float, ahead: bool = false):
	if heli_active: # the survivors are 30 m up: widen the range so the streets below fill up
		max_d += 25.0
	var candidates: Array = []
	var front := front_progress()
	var wall := _blocked_from()
	var points: Array = info["spawn_points"]
	for i in points.size():
		var p: Vector3 = points[i]
		var prog: float = _spawn_progress[i]
		if prog > wall - 3.0:
			continue # don't spawn behind a Bloom wall
		if not door_open and prog < 10.0:
			continue
		var d := distance_to_nearest_player(p)
		if d < min_d or d > max_d:
			continue
		if ahead and prog < front - 5.0:
			continue
		candidates.append(p)
	candidates.shuffle()
	for i in mini(candidates.size(), 10):
		var p: Vector3 = candidates[i]
		var seen := false
		for pl in (get_players() if not heli_active else []): # from a helicopter everything is "visible"
			if pl.dead:
				continue
			var d: float = pl.global_position.distance_to(p)
			if d < 35.0 and has_line_of_sight(pl.global_position + Vector3.UP * 1.6, p + Vector3.UP * 1.5):
				seen = true
				break
		if not seen:
			return p + Vector3(randf_range(-1, 1), 0.05, randf_range(-1, 1))
	return null


func can_carry(item: String) -> bool:
	var it := Catalog.shop_item(item)
	return int(Game.loadout.get(item, 0)) < int(it.get("max", 1))


# ---------------------------------------------------------------- host game loop

## Storm chapters ("lightning": true): every 8-22 s the moon flares to light up
## the whole street for a split second (twice, like a real strike), and the
## thunder arrives a moment later (sound is slower than light).
func _tick_lightning(delta: float) -> void:
	if not chapter.get("lightning", false):
		return
	_lightning_t -= delta
	if _lightning_t <= 0.0:
		_lightning_t = randf_range(8.0, 22.0)
		_flash = 1.0
		get_tree().create_timer(randf_range(0.6, 2.2)).timeout.connect(func(): Sfx.play_ui("thunder", -2.0, 0.1))
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 4.0)
		var strike := 1.0 if (_flash > 0.75 or (_flash > 0.35 and _flash < 0.5)) else 0.0
		moon.light_energy = _moon_energy + strike * 4.0
		env.ambient_light_energy = AMBIENT + strike * 1.5
	elif moon.light_energy != _moon_energy:
		moon.light_energy = _moon_energy
		env.ambient_light_energy = AMBIENT


func _physics_process(delta: float) -> void:
	_tick_gas(delta)
	if not multiplayer.is_server():
		return
	if not _players_spawned:
		_spawn_timeout -= delta
		if _spawn_timeout <= 0.0:
			_try_spawn_players(true)
		return
	_tick_molotovs(delta)
	_tick_holdout(delta)
	_tick_lurkers(delta)
	_truck_nag_t -= delta
	if not cinematic:
		_tick_events(delta)
	_tick_end_conditions(delta)


func _tick_events(delta: float) -> void:
	var front := front_progress()
	var events: Array = chapter["events"]
	for i in events.size():
		var e: Dictionary = events[i]
		if _events_done.has(i) or not e.has("at"):
			continue
		if front >= float(e["at"]):
			_events_done[i] = true
			match e["type"]:
				"line":
					_show_line.rpc(i)
				"scare":
					_start_scare(e, front)
				"boss":
					_start_boss(i)
				"holdout":
					_start_holdout(i)
	if finale_state == 2:
		finale_left -= delta
		if finale_left <= 0.0:
			_boat_ready.rpc()


func _tick_end_conditions(delta: float) -> void:
	if _finished:
		return
	var players := get_players()
	if players.is_empty():
		return
	var standing := 0
	var alive := 0
	for p in players:
		if not p.dead:
			alive += 1
			if not p.downed:
				standing += 1
	# Team wiped: everyone dead, or (in co-op) everyone down with nobody to help.
	# In the escort chapter, losing the truck also ends it.
	if alive == 0 or (standing == 0 and players.size() > 1) or _truck_lost:
		if _fail_t < 0.0:
			_fail_t = 5.0
			_chapter_failed.rpc()
		_fail_t -= delta
		if _fail_t <= 0.0:
			_finished = true
			Game.server_restart_chapter()
		return
	_fail_t = -1.0
	# Finale: everyone alive on the end of the pier once the ferry is ready.
	if finale_state == 3 and _all_alive_in_end_zone():
		_play_ending.rpc()


func _all_alive_in_end_zone() -> bool:
	var zone: AABB = info["end_zone"]
	for p in get_players():
		if not p.dead and not zone.has_point(p.global_position + Vector3.UP * 0.5):
			return false
	return true


func _complete() -> void:
	if _finished:
		return
	_finished = true
	print("[Level] chapter complete")
	var alive_ids := []
	for p in get_players():
		if not p.dead:
			alive_ids.append(p.peer_id)
	Game.server_chapter_complete(alive_ids)


@rpc("authority", "call_local", "reliable")
func _chapter_failed() -> void:
	hud.show_center("THE BLOOM TOOK YOU\nRestarting the chapter...", 5.0)


# ---------------------------------------------------------------- bosses

func _start_boss(index: int) -> void:
	var e: Dictionary = chapter["events"][index]
	var at: float = float(e["at"]) + 22.0
	var pos := Builder.point_at(path, at)
	var dir := Builder.dir_at(path, at)
	_boss_event = index
	spawn_zombie(e["boss"], pos + Vector3.UP * 0.2, true, {"yaw": atan2(dir.x, dir.z)})
	_boss_node = zombies_root.get_node_or_null("Z%d" % _zombie_id)
	director.paused = true
	_boss_intro.rpc(index, pos)


func _on_boss_dead(z) -> void:
	director.paused = false
	_boss_node = null
	var idx := _boss_event
	_boss_event = -1
	_boss_defeated.rpc(idx, z.global_position)
	get_tree().create_timer(2.5).timeout.connect(_bake_navigation)


@rpc("authority", "call_local", "reliable")
func _boss_defeated(index: int, pos: Vector3) -> void:
	boss_active = false
	Game.stats["bosses"] += 1
	if index < 0:
		hud.show_center("It's down.", 3.0)
		return
	var e: Dictionary = chapter["events"][index]
	hud.show_center("%s IS DEAD\nThe Bloom wall is dying." % String(Catalog.ENEMIES[e["boss"]]["name"]).to_upper(), 4.0)
	# The Bloom wall shrivels away.
	if e.has("blockade"):
		_blockades_open[float(e["blockade"])] = true
		for bl in info["blockades"]:
			if float(bl["at"]) == float(e["blockade"]) and is_instance_valid(bl["node"]):
				var node: Node3D = bl["node"]
				var tween := create_tween()
				tween.tween_property(node, "scale", Vector3(1.0, 0.02, 1.0), 2.0).set_trans(Tween.TRANS_QUAD)
				tween.tween_callback(node.queue_free)
	# It drops a special weapon.
	if e.has("drop"):
		var ground := Vector3(pos.x, 0.0, pos.z)
		builder.special_pickup(nav_region, "BossDrop%d" % index, ground, String(e["drop"]))
	if e.has("after"):
		set_objective_text(e["after"])


# ---------------------------------------------------------------- jump scares

func _start_scare(e: Dictionary, front: float) -> void:
	var ahead := Builder.point_at(path, front + 9.0)
	match String(e["kind"]):
		"lights":
			_scare_lights.rpc(ahead)
			get_tree().create_timer(3.6).timeout.connect(func():
				for i in 2 + alive_player_count():
					var p = spawn_point_for_director(8.0, 30.0)
					if p != null:
						spawn_zombie("husk", p, true))
		"window":
			_scare_window.rpc(ahead)
			get_tree().create_timer(1.2).timeout.connect(func():
				var p = spawn_point_for_director(10.0, 30.0, true)
				if p != null:
					spawn_zombie("stalker", p, true))
		"drop":
			var d := Builder.dir_at(path, front + 9.0)
			var side := Vector3(-d.z, 0, d.x) * randf_range(-3.0, 3.0)
			_scare_drop.rpc(ahead + side)
			spawn_zombie("stalker", ahead + side + Vector3.UP * 8.0, true)


## Lights die, something is standing in the dark, lights come back.
@rpc("authority", "call_local", "reliable")
func _scare_lights(pos: Vector3) -> void:
	var lights: Array = []
	_collect_lights(nav_region, pos, lights)
	var energies := []
	for l in lights:
		energies.append(l.light_energy)
		l.light_energy = 0.0
		if l.get_script() != null:
			l.set_process(false)
	Sfx.play_ui("door", -8.0)
	var p = local_player
	var figure: Node3D = null
	if p and is_instance_valid(p) and not p.dead:
		p.flashlight.visible = false
		var fwd: Vector3 = -p.camera.global_transform.basis.z
		fwd.y = 0.0
		var spot: Vector3 = p.global_position + fwd.normalized() * 6.0
		figure = _silhouette(spot, p.global_position)
	get_tree().create_timer(1.6).timeout.connect(func():
		if p and is_instance_valid(p):
			p.flashlight.visible = true
			if not p.dead:
				p.scare(1.0)
		Sfx.play_ui("scare_sting", 2.0))
	get_tree().create_timer(2.3).timeout.connect(func():
		if figure:
			figure.queue_free())
	get_tree().create_timer(3.5).timeout.connect(func():
		for i in lights.size():
			if is_instance_valid(lights[i]):
				lights[i].light_energy = energies[i]
				lights[i].set_process(true))


func _collect_lights(node: Node, pos: Vector3, out: Array) -> void:
	for c in node.get_children():
		if c is Light3D and (c as Light3D).global_position.distance_to(pos) < 45.0:
			out.append(c)
		_collect_lights(c, pos, out)


## A tall, dark figure with glowing eyes (only ever seen for a moment).
func _silhouette(pos: Vector3, facing: Vector3) -> Node3D:
	var h := Humanoid.new()
	var black := Mat.flat(Color(0.01, 0.01, 0.01), 1.0)
	h.build({"zombie": true, "skin": black, "shirt": black, "pants": black, "shoes": black,
		"eyes": Mat.emissive(Color(0.4, 1.0, 0.85), 8.0), "bulk": 0.8})
	h.hunch = 0.1
	h.arms_forward = false
	h.scale = Vector3.ONE * 1.15
	fx_root.add_child(h)
	h.global_position = Vector3(pos.x, 0.0, pos.z)
	h.look_at(Vector3(facing.x, 0.0, facing.z), Vector3.UP)
	return h


## Something slams against a window right next to you.
@rpc("authority", "call_local", "reliable")
func _scare_window(_pos: Vector3) -> void:
	var p = local_player
	if p == null or not is_instance_valid(p) or p.dead:
		return
	var cam: Vector3 = p.camera.global_position
	var fwd: Vector3 = -p.camera.global_transform.basis.z
	var best = null
	var best_d := INF
	for t in info.get("windows", []):
		var w: Vector3 = (t as Transform3D).origin
		var to := w - cam
		var d := to.length()
		if d < 4.0 or d > 22.0 or to.normalized().dot(fwd) < 0.5 or w.y > 9.0:
			continue
		if d < best_d:
			best_d = d
			best = t
	if best == null:
		Sfx.play_ui("glass", 0.0)
		Sfx.play_ui("scare_sting", 0.0)
		p.scare(0.7)
		return
	var tr: Transform3D = best
	var normal: Vector3 = tr.basis.x.normalized()
	if normal.dot(cam - tr.origin) < 0.0:
		normal = -normal
	var face := Node3D.new()
	fx_root.add_child(face)
	face.global_position = tr.origin - normal * 0.12
	var pale := Mat.organic(Color(0.8, 0.78, 0.72), 0.2, 0.5, 0.4, 0.5, 777)
	var head := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.2
	s.height = 0.48
	head.mesh = s
	head.material_override = pale
	face.add_child(head)
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var es := SphereMesh.new()
		es.radius = 0.035
		es.height = 0.07
		eye.mesh = es
		eye.material_override = Mat.emissive(Color(0.4, 1.0, 0.85), 6.0)
		face.add_child(eye)
		eye.global_position = face.global_position + normal * 0.17 + tr.basis.z.normalized() * 0.07 * side + Vector3.UP * 0.05
		var hand := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(0.04, 0.22, 0.14)
		hand.mesh = hb
		hand.material_override = pale
		face.add_child(hand)
		hand.global_position = face.global_position + normal * 0.06 + tr.basis.z.normalized() * 0.4 * side + Vector3.UP * 0.1
	Sfx.play_3d("glass", tr.origin, 6.0)
	Sfx.play_ui("scare_sting", 2.0)
	p.scare(1.0)
	var tween := create_tween()
	tween.tween_interval(0.9)
	tween.tween_property(face, "global_position", face.global_position - normal * 1.5, 0.35)
	tween.tween_callback(face.queue_free)


## Something drops from the rooftops in front of you.
@rpc("authority", "call_local", "reliable")
func _scare_drop(pos: Vector3) -> void:
	get_tree().create_timer(0.55).timeout.connect(func():
		Sfx.play_3d("slam", pos, 6.0)
		Sfx.play_ui("scare_sting", 0.0)
		Fx.impact(fx_root, pos + Vector3.UP * 0.05, Vector3.UP)
		if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < 25.0:
			local_player.scare(0.9))


## Host: a dormant Screamer burst out at pos.
# ---------------------------------------------------------------- helicopter (Mercy General)

## Host: is every living survivor in the helicopter (cabin or pilot seat)?
func all_alive_aboard_heli() -> bool:
	for p in get_players():
		if p.dead:
			continue
		if p.peer_id != heli.pilot_id and not heli.is_aboard(p):
			return false
	return true


## Where the on-screen waymarker points for the local player right now:
## {"pos": Vector3, "label": String, "color": Color}, or {} for none.
## Helicopter chapter: stairwell -> helicopter -> Kestrel pad -> stairwell door
## -> shelter. Every chapter: the shelter beacon once you're close to it.
func waypoint() -> Dictionary:
	var me = local_player
	if me == null or not is_instance_valid(me) or me.dead:
		return {}
	var green := Color(0.35, 1.0, 0.5)
	var amber := Color(1.0, 0.75, 0.3)
	if heli:
		match heli.state:
			HeliScript.State.PARKED:
				if me.piloting or heli.is_aboard(me):
					return {"pos": heli.pad_b + Vector3.UP * 2.0, "label": "KESTREL TOWER", "color": green}
				var pad: Vector3 = info["heli_pad"]
				var roof: AABB = info["safe_zones"][0] # the hospital tower's footprint
				var mp: Vector3 = me.global_position
				var in_tower := mp.x > roof.position.x and mp.x < roof.end.x and mp.z > roof.position.z and mp.z < roof.end.z
				if in_tower or mp.y > pad.y - 2.0:
					return {"pos": heli.global_position + Vector3.UP * 2.0, "label": "BOARD THE HELICOPTER", "color": green}
				if me.global_position.distance_to(pad) < 70.0:
					return {"pos": info["tower_door"], "label": "STAIRWELL TO THE ROOF", "color": amber}
				return {}
			HeliScript.State.FLYING:
				return {"pos": heli.pad_b + Vector3.UP * 1.0, "label": "LAND HERE", "color": green}
			HeliScript.State.ARRIVED:
				if not stair_door_open:
					return {"pos": info["stair_door_pos"], "label": "STAIRWELL DOOR", "color": amber}
	var b: Dictionary = info.get("beacon", {})
	if not b.is_empty() and b["node"].enabled:
		var bp: Vector3 = b["node"].global_position
		if heli or me.global_position.distance_to(bp) < 45.0:
			return {"pos": bp, "label": "SHELTER", "color": Color(1.0, 0.35, 0.25)}
	return {}


## Host: show a message to one player.
func tell_player(peer: int, text: String) -> void:
	if peer != 0:
		_tell.rpc_id(peer, text)


## Host: the helicopter lifted off from the hospital roof.
func on_heli_takeoff() -> void:
	heli_active = true
	_heli_flying.rpc()
	director.paused = false
	director.start_crescendo(70.0)


@rpc("authority", "call_local", "reliable")
func _heli_flying() -> void:
	heli_active = true
	Sfx.play_ui("radio", -4.0)
	hud.show_line("VESPER", "Easy on the stick... that's it, you're flying! Follow the green marker to Kestrel Tower and take it slow. Gunners, keep them off the skids!")
	set_objective_text("Fly to the green flares on Kestrel Tower and land on its helipad")


## Host: closing in on Kestrel Tower. The roof is clear (it's a safe zone),
## but the stairwell and the street below are full of infected wandering
## about, not yet aware of you. They're spawned now, idle, behind the
## stairwell door.
func on_heli_near_pad_b() -> void:
	_radio.rpc("VESPER", "Roof looks clear - set her down gently on the green flares. Something's moving in the stairwell, though...")
	var spots: Array = info.get("lurk_points", [])
	var count := mini(spots.size(), 10 + 2 * alive_player_count())
	for i in count:
		var p: Vector3 = spots[i]
		var id := _zombie_id + 1
		spawn_zombie("husk", p + Vector3(randf_range(-0.4, 0.4), 0.05, randf_range(-0.4, 0.4)), false)
		_lurkers.append("Z%d" % id)


## Host: landed on Kestrel Tower. No horde: the director stays quiet while
## everyone is on the (safe) roof; below the door the loiterers wait.
func on_heli_arrived() -> void:
	heli_active = false
	director.crescendo = false
	director._horde_queue = 0
	director.horde_t = maxf(director.horde_t, 150.0)
	_heli_landed.rpc()
	if Game.cmd.has("autostairdoor"):
		get_tree().create_timer(3.0).timeout.connect(func():
			if not stair_door_open:
				_open_stair_door.rpc()
				# Test: the pilot climbs out onto the roof, and the nav check re-runs.
				get_tree().create_timer(2.0).timeout.connect(func():
					heli.pilot_id = 0
					var kt := find_child("KestrelTower", true, false) as Node3D
					get_tree().create_timer(0.5).timeout.connect(func():
						if local_player and kt:
							local_player.global_position = kt.global_transform * Vector3(-5.0, 12.3, -13.0)))
				if Game.cmd.has("debug"):
					get_tree().create_timer(5.0).timeout.connect(_debug_nav_check))


@rpc("authority", "call_local", "reliable")
func _open_stair_door() -> void:
	stair_door_open = true
	# The Kestrel roof stops being a safe zone: the loiterers can now come up
	# after you (one at a time, see _tick_lurkers). Zone 0 is the hospital roof.
	var zones: Array = info.get("safe_zones", [])
	if zones.size() > 1:
		zones.remove_at(1)
	var it = info["interactables"].get("StairDoor")
	if it:
		it.enabled = false
		it.visible = false
	var d: Node3D = info.get("stair_door")
	if d:
		# Off the world layer (no collision; the navmesh already has the
		# doorway, see _bake_navigation), then the panel slides into the wall.
		(d as CollisionObject3D).collision_layer = 0
		var tween := create_tween()
		tween.tween_property(d, "position:x", d.position.x + 2.9, 1.4).set_trans(Tween.TRANS_SINE)
		Sfx.play_3d("door", d.global_position, 4.0)
	hud.show_line("VESPER", "Quietly now. They don't know you're there yet - the longer you keep it that way, the better.")
	set_objective_text("Get down Kestrel Tower's stairwell to the shelter")


## Host: after the stairwell door opens, the loiterers notice one by one and
## come up - a trickle, not a wave.
func _tick_lurkers(delta: float) -> void:
	if not stair_door_open or _lurkers.is_empty():
		return
	_lurk_t -= delta
	if _lurk_t > 0.0:
		return
	_lurk_t = randf_range(5.0, 8.0)
	var door: Vector3 = info.get("stair_door_pos", Vector3.ZERO)
	var best = null
	var best_d := INF
	for n in _lurkers.duplicate():
		var z = zombies_root.get_node_or_null(n)
		if z == null or z.is_dead():
			_lurkers.erase(n)
			continue
		if z.state != z.State.IDLE:
			continue
		var d: float = z.global_position.distance_to(door)
		if d < best_d:
			best_d = d
			best = z
	if best:
		_lurkers.erase(String(best.name))
		best.aggro()


@rpc("authority", "call_local", "reliable")
func _heli_landed() -> void:
	heli_active = false
	Sfx.play_ui("radio", -4.0)
	hud.show_line("VESPER", "Touchdown. Nice flying. Shelter's at the bottom of the tower - stairwell door is by the roof hatch. Catch your breath first; nothing up here but us.")
	set_objective_text("Open the stairwell door on Kestrel Tower's roof")


# ---------------------------------------------------------------- holdout waves (Depot 9)

## Host: a holdout event began. Waves of enemies come one after another, with
## a short breather between them to build barricades. When the last wave is
## beaten, the shutter blocking the road rolls up.
func _start_holdout(index: int) -> void:
	holdout_index = index
	holdout_wave = 0
	holdout_in_wave = false
	holdout_breather = 20.0
	director.paused = true # no random hordes; the waves are scripted
	_holdout_message.rpc(0, int(chapter["events"][index].get("waves", 4)), holdout_breather)
	_give_kits.rpc(4)


func _tick_holdout(delta: float) -> void:
	if holdout_index < 0 or cinematic:
		return
	var e: Dictionary = chapter["events"][holdout_index]
	var waves := int(e.get("waves", 4))
	if not holdout_in_wave:
		holdout_breather -= delta
		if holdout_breather <= 0.0:
			holdout_wave += 1
			holdout_in_wave = true
			_holdout_wave_t = 0.0
			var players := alive_player_count()
			director.start_horde(8 + holdout_wave * 4 + players * 3)
			for k in mini(holdout_wave - 1, 3): # specials join from wave 2
				var p = spawn_point_for_director(18.0, 45.0)
				if p != null:
					spawn_zombie(director._pick_special(), p, true)
			if holdout_wave == waves and e.has("boss"):
				var bp = spawn_point_for_director(20.0, 50.0)
				if bp != null:
					spawn_zombie(String(e["boss"]), bp, true)
			_holdout_message.rpc(holdout_wave, waves, 0.0)
		return
	# A wave ends when its horde has finished arriving and almost nothing is left alive.
	_holdout_wave_t += delta
	if Game.cmd.has("autoclear") and _holdout_wave_t > 8.0 and director._horde_queue == 0: # dev flag
		for z in get_tree().get_nodes_in_group("zombies"):
			if not z.is_dead():
				z.server_damage(99999.0)
	if (director._horde_queue == 0 and director._alive_count() <= 2) or _holdout_wave_t > 90.0:
		holdout_in_wave = false
		if holdout_wave >= waves:
			var idx := holdout_index
			holdout_index = -1
			director.paused = false
			_holdout_done.rpc(idx)
		else:
			holdout_breather = 15.0
			_holdout_message.rpc(-holdout_wave, waves, holdout_breather)
			_give_kits.rpc(2)


## wave > 0: "WAVE n"; wave <= 0: a breather (|wave| waves beaten) of `breather` seconds.
@rpc("authority", "call_local", "reliable")
func _holdout_message(wave: int, waves: int, breather: float) -> void:
	if wave > 0:
		Sfx.play_ui("heartbeat", 0.0)
		hud.show_center("WAVE %d / %d" % [wave, waves], 3.0)
		set_objective_text("Survive wave %d of %d" % [wave, waves])
		hud.set_timer(0.0)
	else:
		hud.show_center("WAVE CLEARED\nBuild barricades: press B" if wave < 0 else "THEY'RE COMING\nBuild barricades: press B", 3.5)
		set_objective_text("Get ready - build barricades with B")
		hud.set_timer(breather)


@rpc("authority", "call_local", "reliable")
func _holdout_done(index: int) -> void:
	hud.set_timer(0.0)
	var e: Dictionary = chapter["events"][index]
	hud.show_center("DEPOT HELD\nThe shutter is opening.", 4.0)
	Sfx.play_3d("door", Builder.point_at(path, float(e.get("blockade", 0.0))), 10.0)
	if e.has("blockade"):
		_blockades_open[float(e["blockade"])] = true
		for bl in info["blockades"]:
			if float(bl["at"]) == float(e["blockade"]) and is_instance_valid(bl["node"]):
				var node: Node3D = bl["node"]
				var tween := create_tween()
				tween.tween_property(node, "position:y", node.position.y + 6.5, 3.0).set_trans(Tween.TRANS_SINE)
				tween.tween_callback(node.queue_free)
	if multiplayer.is_server():
		get_tree().create_timer(3.5).timeout.connect(_bake_navigation)
	if e.has("after"):
		set_objective_text(e["after"])


# ---------------------------------------------------------------- barricades (B)

@rpc("authority", "call_local", "reliable")
func _give_kits(count: int) -> void:
	if local_player and is_instance_valid(local_player):
		local_player.barricade_kits += count
		hud.show_center("+%d BARRICADE KITS" % count, 1.5)


## A player asks the host to build a barricade.
@rpc("any_peer", "call_local", "reliable")
func request_barricade(pos: Vector3, yaw: float) -> void:
	if not multiplayer.is_server():
		return
	var sender := Net.sender_id()
	# Find the ground under the spot, and refuse spots inside other things.
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 2.0, pos + Vector3.DOWN * 3.0, LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var ok := not hit.is_empty() and absf((hit["position"] as Vector3).y - pos.y) < 1.2
	if ok:
		pos = hit["position"]
		for b in get_tree().get_nodes_in_group("barricades"):
			if b.global_position.distance_to(pos) < 1.4:
				ok = false
		for p in get_players():
			if Vector2(p.global_position.x - pos.x, p.global_position.z - pos.z).length() < 0.8:
				ok = false
	if not ok:
		_refund_kit.rpc_id(sender)
		return
	_barricade_id += 1
	_spawn_barricade.rpc(_barricade_id, pos, yaw)


@rpc("authority", "call_local", "reliable")
func _refund_kit() -> void:
	if local_player and is_instance_valid(local_player):
		local_player.barricade_kits += 1
		hud.show_center("Can't build there", 1.0)


@rpc("authority", "call_local", "reliable")
func _spawn_barricade(id: int, pos: Vector3, yaw: float) -> void:
	var b := BarricadeScript.new()
	b.name = "B%d" % id
	b.position = pos
	b.rotation.y = yaw
	barricades_root.add_child(b)
	Sfx.play_3d("door", pos, 0.0, 0.2)


## Host: an enemy hits a barricade.
func server_damage_barricade(b, amount: float) -> void:
	if not is_instance_valid(b):
		return
	var new_hp: float = b.hp - amount
	if new_hp <= 0.0:
		_barricade_broken.rpc(String(b.name))
	else:
		_barricade_hit.rpc(String(b.name), new_hp)


@rpc("authority", "call_local", "reliable")
func _barricade_hit(bname: String, hp: float) -> void:
	var b = barricades_root.get_node_or_null(bname)
	if b:
		b.show_hp(hp)
		Sfx.play_3d("hit_flesh", b.global_position + Vector3.UP, -4.0, 0.3)


@rpc("authority", "call_local", "reliable")
func _barricade_broken(bname: String) -> void:
	var b = barricades_root.get_node_or_null(bname)
	if b:
		Sfx.play_3d("glass", b.global_position, 2.0, 0.3)
		Fx.impact(fx_root, b.global_position + Vector3.UP * 0.6, Vector3.UP)
		b.queue_free()


# ---------------------------------------------------------------- escort truck (The Run)

## Host: the truck changed state (called by truck.gd).
func on_truck_state(old: int, new: int) -> void:
	match new:
		TruckScript.State.WAITING:
			if old == TruckScript.State.DRIVING and _truck_nag_t <= 0.0:
				_truck_nag_t = 15.0
				_radio.rpc("ROOK", "I'm not leaving anyone behind. Get back on the truck!")
		TruckScript.State.BLOCKED:
			_radio.rpc("ROOK", "Wreck in the road! Hop off and blow it. I'll keep the engine running!")
			_set_objective_all.rpc("Plant a charge on the wreck blocking the road (hold E)")
			director.start_horde(5 + 2 * alive_player_count())
			if Game.cmd.has("autowreck"): # dev/test flag: plant the charge on the nearest wreck automatically
				get_tree().create_timer(2.0).timeout.connect(func():
					for w in info["wrecks"]:
						if is_instance_valid(w["node"]):
							var charge := "WreckCharge%d" % int(String(w["node"].name).trim_prefix("Wreck"))
							if info["interactables"].has(charge):
								request_interact(charge)
							return)
		TruckScript.State.DRIVING:
			if old == TruckScript.State.BLOCKED or old == TruckScript.State.PARKED:
				_set_objective_all.rpc(chapter["objective"])
		TruckScript.State.ARRIVED:
			_radio.rpc("ROOK", "End of the line! Get into that shelter and light the beacon. I'll meet you at the pier!")
			_set_objective_all.rpc("Get into the shelter and light the beacon")
		TruckScript.State.DESTROYED:
			_truck_lost = true
			_truck_destroyed.rpc()


## Host: the breaching charge goes off and the road is clear.
func _detonate_wreck(index: int, at: float) -> void:
	_wreck_cleared.rpc(index)
	if truck:
		truck.clear_stop(at)
	get_tree().create_timer(1.0).timeout.connect(_bake_navigation)


@rpc("authority", "call_local", "reliable")
func _radio(speaker: String, text: String) -> void:
	Sfx.play_ui("radio", -4.0)
	hud.show_line(speaker, text)


@rpc("authority", "call_local", "reliable")
func _set_objective_all(text: String) -> void:
	set_objective_text(text)


@rpc("authority", "call_local", "reliable")
func _truck_destroyed() -> void:
	if truck:
		truck.explode()
	hud.show_center("THE TRUCK IS GONE\nNobody walks out of here...", 5.0)


@rpc("authority", "call_local", "reliable")
func _charge_planted(_node_name: String) -> void:
	Sfx.play_ui("beacon", -4.0)
	hud.show_center("CHARGE PLANTED - GET CLEAR!", 2.5)


@rpc("authority", "call_local", "reliable")
func _wreck_cleared(index: int) -> void:
	for w in info["wrecks"].duplicate():
		if not is_instance_valid(w["node"]):
			info["wrecks"].erase(w) # already blown up
			continue
		var node: Node3D = w["node"]
		if node.name == "Wreck%d" % index:
			info["wrecks"].erase(w)
			var pos := node.global_position
			Fx.explosion(fx_root, pos + Vector3.UP)
			Fx.explosion(fx_root, pos + Vector3(2, 1, 0))
			Sfx.play_3d("explosion", pos, 12.0, 0.0, 200.0)
			if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < 25.0:
				local_player.shake = maxf(local_player.shake, 5.0)
			node.queue_free()
			if multiplayer.is_server():
				for z in get_tree().get_nodes_in_group("zombies"):
					if not z.is_dead() and z.global_position.distance_to(pos) < 7.0:
						z.server_damage(400.0)


## Host: the Shrieker screams. Hurts and rattles anyone close, calls enemies in.
func server_shriek(pos: Vector3, enraged: bool) -> void:
	_shriek_fx.rpc(pos)
	for p in get_players():
		if not p.dead and p.global_position.distance_to(pos) < 18.0:
			p.receive_damage.rpc_id(p.peer_id, 5.0)
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and z.global_position.distance_to(pos) < 60.0:
			z.aggro()
	var count := 2 + alive_player_count() + (2 if enraged else 0)
	for i in count:
		var a := TAU * i / count + randf() * 0.5
		var kind := "stalker" if enraged and i % 3 == 0 else "husk"
		spawn_zombie(kind, pos + Vector3(cos(a), 0.1, sin(a)) * 5.0, true)


@rpc("authority", "call_local", "reliable")
func _shriek_fx(pos: Vector3) -> void:
	Sfx.play_3d("leaper_shriek", pos + Vector3.UP * 2.0, 14.0, 0.0, 120.0)
	Sfx.play_3d("scream", pos + Vector3.UP * 2.0, 10.0, 0.1, 120.0)
	if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < 30.0:
		Sfx.play_ui("scare_sting", 0.0)
		local_player.scare(0.8)


func server_jump_scare(pos: Vector3, _who) -> void:
	_jump_scare.rpc(pos)
	director.start_horde(4 + 2 * alive_player_count())


@rpc("authority", "call_local", "reliable")
func _jump_scare(pos: Vector3) -> void:
	Sfx.play_3d("leaper_shriek", pos + Vector3.UP * 1.5, 10.0, 0.05, 80.0)
	if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < 16.0:
		Sfx.play_ui("scare_sting", 2.0)
		local_player.scare(1.0)


# ---------------------------------------------------------------- interaction (host validates)

@rpc("any_peer", "call_local", "reliable")
func request_interact(node_name: String) -> void:
	if not multiplayer.is_server():
		return
	var it = info["interactables"].get(node_name)
	if it == null or not is_instance_valid(it) or not it.enabled:
		return
	var sender := Net.sender_id()
	match it.action:
		"pickup":
			_interact_done.rpc(node_name)
			_grant_item.rpc_id(sender, it.data["item"])
		"special":
			_interact_done.rpc(node_name)
			_grant_special.rpc_id(sender, it.data["weapon"])
		"door":
			if not door_open:
				_open_door.rpc()
				director.start()
				get_tree().create_timer(1.5).timeout.connect(_bake_navigation)
		"beacon":
			if _all_alive_in_end_zone():
				_beacon_lit.rpc()
				get_tree().create_timer(2.0).timeout.connect(func(): _play_outro.rpc())
			else:
				_tell.rpc_id(sender, "Everyone still alive has to be inside first.")
		"heli_pilot":
			if heli:
				heli.request_pilot(sender)
		"stair_door":
			if not stair_door_open:
				_open_stair_door.rpc()
		"wreck":
			_interact_done.rpc(node_name)
			_charge_planted.rpc(node_name)
			get_tree().create_timer(3.0).timeout.connect(_detonate_wreck.bind(int(it.data["index"]), float(it.data["at"])))
		"pump":
			_pump_started.rpc(node_name)
			pumps_on += 1
			_on_pump_server()


func _on_pump_server() -> void:
	match pumps_on:
		1:
			director.start_crescendo(9999.0)
		2:
			var p = spawn_point_for_director(20.0, 55.0)
			if p != null:
				spawn_zombie("behemoth", p, true)
				announce.rpc("The noise woke something huge...")
		3:
			var dur := 35.0
			_engine_warming.rpc(dur)
			finale_left = dur


@rpc("authority", "call_local", "reliable")
func _interact_done(node_name: String) -> void:
	var it = info["interactables"].get(node_name)
	if it and is_instance_valid(it):
		it.enabled = false
		it.visible = false


@rpc("authority", "call_local", "reliable")
func _grant_item(item: String) -> void:
	Game.loadout[item] = int(Game.loadout.get(item, 0)) + 1
	Sfx.play_ui("pickup")
	hud.show_center("Picked up " + Catalog.item_name(item), 1.5)


@rpc("authority", "call_local", "reliable")
func _grant_special(id: String) -> void:
	Sfx.play_ui("pickup")
	if local_player and is_instance_valid(local_player):
		local_player.take_special(id)


@rpc("authority", "call_local", "reliable")
func _tell(text: String) -> void:
	hud.show_center(text, 2.5)


@rpc("authority", "call_local", "reliable")
func _open_door() -> void:
	door_open = true
	var it = info["interactables"].get("Door")
	if it:
		it.enabled = false
	var door: Node3D = info["start_door"]
	var tween := create_tween()
	tween.tween_property(door, "position:y", door.position.y + 2.6, 1.2).set_trans(Tween.TRANS_SINE)
	Sfx.play_3d("door", door.global_position, 4.0)


@rpc("authority", "call_local", "reliable")
func _beacon_lit() -> void:
	var b: Dictionary = info["beacon"]
	b["node"].enabled = false
	var mat: StandardMaterial3D = b["mat"]
	mat.emission_energy_multiplier = 8.0
	var light: OmniLight3D = b["light"]
	light.light_energy = 5.0
	light.set_script(preload("res://scripts/fx/flicker.gd"))
	Sfx.play_ui("beacon", 0.0)
	hud.show_center("BEACON LIT\nShelter secured.", 3.0)


@rpc("authority", "call_local", "reliable")
func _pump_started(node_name: String) -> void:
	pumps_on = maxi(pumps_on, 0)
	var it = info["interactables"].get(node_name)
	if it == null:
		return
	it.enabled = false
	for pump in info["finale"]["pumps"]:
		if pump["node"] == it:
			var m: StandardMaterial3D = pump["lamp"]
			m.albedo_color = Color(0.2, 1.0, 0.3)
			m.emission = Color(0.2, 1.0, 0.3)
	Sfx.play_3d("pump_start", it.global_position, 6.0)
	var on := 0
	for pump in info["finale"]["pumps"]:
		if not pump["node"].enabled:
			on += 1
	if on == 1:
		finale_state = 1
		hud.show_line("MARIGOLD", "That's one! Every Bloomed in the city heard that. Keep going!")
		horde_alert()
	set_objective_text("Restart the ferry's pumps (%d/3)" % on)


@rpc("authority", "call_local", "reliable")
func _engine_warming(duration: float) -> void:
	finale_state = 2
	finale_left = duration
	hud.show_line("MARIGOLD", "All three running! Engine's warming up - hold the pier!")
	set_objective_text("Hold the pier while the engine warms up")
	hud.set_timer(duration)


@rpc("authority", "call_local", "reliable")
func _boat_ready() -> void:
	finale_state = 3
	hud.set_timer(-1.0)
	Sfx.play_ui("radio")
	hud.show_line("MARIGOLD", "We're moving! Everybody to the end of the pier - jump aboard!")
	set_objective_text("Get to the end of the pier and board the Marigold!")


@rpc("authority", "call_local", "reliable")
func _show_line(index: int) -> void:
	var e: Dictionary = chapter["events"][index]
	Sfx.play_ui("radio", -4.0)
	hud.show_line(e["speaker"], e["text"])


func set_objective_text(text: String) -> void:
	objective = text
	hud.set_objective(text)


@rpc("authority", "call_local", "reliable")
func horde_alert() -> void:
	Sfx.play_ui("scream", -3.0)
	hud.show_center("THE BLOOM STIRS", 2.5)


@rpc("authority", "call_local", "reliable")
func announce(text: String) -> void:
	hud.show_center(text, 3.5)


@rpc("authority", "call_local", "unreliable")
func play_sound_at(sound: String, pos: Vector3, volume: float) -> void:
	Sfx.play_3d(sound, pos, volume, 0.1, 90.0)


# ---------------------------------------------------------------- combat helpers (host)

@rpc("any_peer", "call_local", "unreliable")
func report_noise(pos: Vector3) -> void:
	if not multiplayer.is_server():
		return
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead():
			z.hear_noise(pos, 30.0)


func on_zombie_killed(z, killer: int, headshot: bool) -> void:
	var reward: int = Catalog.ENEMIES[z.zombie_type]["reward"]
	if get_player(killer) != null:
		Game.award(killer, reward)
		_stat_kill.rpc_id(killer, z.zombie_type != "husk", reward, headshot)
	if z.is_boss:
		if z == _boss_node:
			_on_boss_dead(z)
		else:
			_boss_defeated.rpc(-1, z.global_position)


@rpc("authority", "call_local", "reliable")
func _stat_kill(special: bool, reward: int = 0, headshot: bool = false) -> void:
	Game.stats["kills"] += 1
	if special:
		Game.stats["specials"] += 1
	hud.on_kill(reward, headshot, special)


@rpc("any_peer", "call_local", "reliable")
func request_throw(kind: String, origin: Vector3, vel: Vector3) -> void:
	if not multiplayer.is_server():
		return
	_throw_id += 1
	_spawn_throwable.rpc(kind, _throw_id, origin, vel)


@rpc("authority", "call_local", "reliable")
func _spawn_throwable(kind: String, id: int, origin: Vector3, vel: Vector3) -> void:
	var t := ThrowableScript.new()
	t.setup(kind, id, origin, vel, self)
	throw_root.add_child(t)


## Host: a throwable went off.
func server_detonate(kind: String, id: int, pos: Vector3) -> void:
	_detonated.rpc(kind, id, pos)
	if kind in ["grenade", "shell", "rocket"]:
		var radius := 7.5 if kind == "grenade" else 5.5
		var top: float = 500.0 if kind == "grenade" else float(Catalog.weapon("ripsaw")["damage"])
		if kind == "rocket":
			radius = float(Catalog.weapon("rocket")["radius"])
			top = float(Catalog.weapon("rocket")["damage"])
		for z in get_tree().get_nodes_in_group("zombies"):
			if z.is_dead():
				continue
			var d: float = z.global_position.distance_to(pos)
			if d < radius:
				z.server_damage(lerpf(top, 60.0, d / radius))
	else:
		_molotov_zones.append([pos, 8.0, 0.0])
	report_noise(pos)


@rpc("authority", "call_local", "reliable")
func _detonated(kind: String, id: int, pos: Vector3) -> void:
	var t := throw_root.get_node_or_null("T%d" % id)
	if t:
		t.queue_free()
	if kind in ["grenade", "shell", "rocket"]:
		Fx.explosion(fx_root, pos)
		if kind == "rocket":
			Fx.explosion(fx_root, pos + Vector3.UP * 0.8)
		Sfx.play_3d("explosion", pos, 8.0, 0.1, 150.0)
		if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < 20.0:
			local_player.shake = maxf(local_player.shake, 6.0 if kind == "grenade" else 3.0)
	else:
		Sfx.play_3d("glass", pos, 4.0)
		var fire := Fx.fire(fx_root, pos, 2.8)
		var loop := AudioStreamPlayer3D.new()
		loop.stream = Sfx.streams["fire"][0]
		loop.autoplay = true
		fire.add_child(loop)
		get_tree().create_timer(8.0).timeout.connect(fire.queue_free)


func _tick_molotovs(delta: float) -> void:
	for zone in _molotov_zones:
		zone[1] -= delta
		zone[2] -= delta
		if zone[2] <= 0.0:
			zone[2] = 0.4
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead() and z.global_position.distance_to(zone[0]) < 3.2:
					z.server_burn(14.0, 3.0, 0)
	_molotov_zones = _molotov_zones.filter(func(zone): return zone[1] > 0.0)


## Host: a Sporer burst into a cloud of spores.
func server_gas(pos: Vector3, _unused: bool = false) -> void:
	_gas.rpc(pos)


@rpc("authority", "call_local", "reliable")
func _gas(pos: Vector3) -> void:
	Fx.gas_cloud(fx_root, pos, 6.0)
	_gas_zones.append([pos, 6.0])


func _tick_gas(delta: float) -> void:
	if _gas_zones.is_empty():
		return
	_gas_tick -= delta
	var tick := _gas_tick <= 0.0
	if tick:
		_gas_tick = 1.0
	for zone in _gas_zones:
		zone[1] -= delta
		if local_player and is_instance_valid(local_player) and not local_player.dead and local_player.global_position.distance_to(zone[0]) < 3.8:
			local_player.receive_gas(1.2)
		if tick and multiplayer.is_server():
			for p in get_players():
				if not p.dead and p.global_position.distance_to(zone[0]) < 3.8:
					p.receive_damage.rpc_id(p.peer_id, 4.0)
	_gas_zones = _gas_zones.filter(func(zone): return zone[1] > 0.0)


## Host: an enemy fires a projectile. Every peer simulates its own copy.
func fire_projectile(kind: String, origin: Vector3, vel: Vector3) -> void:
	_proj_id += 1
	_spawn_projectile.rpc(kind, _proj_id, origin, vel)


@rpc("authority", "call_local", "reliable")
func _spawn_projectile(kind: String, id: int, origin: Vector3, vel: Vector3) -> void:
	var p := ProjectileScript.new()
	p.setup(kind, id, origin, vel, self)
	throw_root.add_child(p)


## Host: a projectile hit something. direct = the survivor it hit (or null).
func server_projectile_hit(kind: String, id: int, pos: Vector3, direct) -> void:
	var data: Dictionary = Catalog.PROJECTILES[kind]
	var dmg: float = data["damage"]
	var splash: float = data["splash"]
	if truck and truck.distance_to(pos) < 1.2 and pos.y < 3.5:
		truck.damage(dmg * 0.6)
	for p in get_players():
		if p.dead:
			continue
		var amount := 0.0
		if p == direct:
			amount = dmg
		elif splash > 0.0:
			var d: float = (p.global_position + Vector3.UP * 0.9).distance_to(pos)
			if d < splash:
				amount = dmg * lerpf(0.8, 0.3, d / splash)
		if amount > 0.0:
			p.receive_damage.rpc_id(p.peer_id, amount)
			if kind == "rock":
				var push: Vector3 = (p.global_position - pos).normalized() * 6.0 + Vector3.UP * 3.0
				p.receive_knockback.rpc_id(p.peer_id, push)
	_projectile_end.rpc(kind, id, pos)


@rpc("authority", "call_local", "reliable")
func _projectile_end(kind: String, id: int, pos: Vector3) -> void:
	var n := throw_root.get_node_or_null("P%d" % id)
	if n:
		n.queue_free()
	match kind:
		"spore":
			Fx.gas_cloud(fx_root, pos, 1.5)
			Sfx.play_3d("spit", pos, 0.0)
		"rock":
			Fx.impact(fx_root, pos, Vector3.UP)
			Fx.impact(fx_root, pos, Vector3.UP)
			Sfx.play_3d("slam", pos, 4.0)
			if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < 12.0:
				local_player.shake = maxf(local_player.shake, 3.0)
		_:
			Fx.impact(fx_root, pos, Vector3.UP)


## Host: Behemoth ground slam.
func server_shockwave(pos: Vector3, radius: float, dmg: float) -> void:
	_shockwave_fx.rpc(pos, radius)
	for p in get_players():
		if p.dead:
			continue
		var to: Vector3 = p.global_position - pos
		var d := to.length()
		if d < radius:
			p.receive_damage.rpc_id(p.peer_id, dmg * lerpf(1.0, 0.4, d / radius))
			to.y = 0.0
			p.receive_knockback.rpc_id(p.peer_id, to.normalized() * 9.0 + Vector3.UP * 6.0)


@rpc("authority", "call_local", "reliable")
func _shockwave_fx(pos: Vector3, radius: float) -> void:
	Sfx.play_3d("slam", pos, 10.0, 0.05, 120.0)
	for i in 10:
		var a := TAU * i / 10.0
		Fx.impact(fx_root, pos + Vector3(cos(a), 0.05, sin(a)) * radius * 0.6, Vector3.UP)
	if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < radius * 3.0:
		local_player.shake = maxf(local_player.shake, 6.0)


# ---------------------------------------------------------------- local presentation

func _process(delta: float) -> void:
	_tick_lightning(delta)
	if Game.cmd.has("debug"):
		_debug_t -= delta
		if _debug_t <= 0.0:
			_debug_t = 5.0
			var hp := []
			for p in get_players():
				hp.append("%s:%d%s@%s" % [p.display_name, int(p.health), " DOWN" if p.downed else (" DEAD" if p.dead else ""), p.global_position.snapped(Vector3.ONE)])
			var types := {}
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead():
					types[z.zombie_type] = int(types.get(z.zombie_type, 0)) + 1
			print("[Debug] peer %d  enemies=%s  players=%s  money=%d  progress=%.0f/%.0f" % [multiplayer.get_unique_id(), str(types), ", ".join(hp), Game.money, front_progress(), info["length"]])
			if holdout_index >= 0:
				print("[Debug] holdout wave=%d in_wave=%s breather=%.0f queue=%d barricades=%d" % [holdout_wave, holdout_in_wave, holdout_breather, director._horde_queue, get_tree().get_nodes_in_group("barricades").size()])
			if heli:
				print("[Debug] heli state=%d pilot=%d grounded=%s pos=%s pad_b=%s" % [heli.state, heli.pilot_id, heli.grounded, heli.global_position.snapped(Vector3.ONE * 0.1), heli.pad_b.snapped(Vector3.ONE * 0.1)])
				var in_safe := 0
				var chasing_safe := 0
				for z in zombies_root.get_children():
					if z.is_dead():
						continue
					if is_safe(z.global_position):
						in_safe += 1
					if z.state == z.State.CHASE and z.target != null and is_instance_valid(z.target) and is_safe(z.target.global_position):
						chasing_safe += 1
				var near := INF
				var chasing := 0
				for z in zombies_root.get_children():
					if not z.is_dead() and local_player:
						near = minf(near, z.global_position.distance_to(local_player.global_position))
						if z.state == z.State.CHASE:
							chasing += 1
				print("[Debug] safe: players_safe=%s enemies_in_safe_zones=%d chasing_safe_player=%d lurkers_waiting=%d chasing=%d nearest_enemy=%.1f stair_door_open=%s waypoint=%s" % [all_players_safe(), in_safe, chasing_safe, _lurkers.size(), chasing, near, stair_door_open, waypoint().get("label", "-")])
			if truck:
				print("[Debug] truck state=%d dist=%.0f hp=%.0f stops=%s pos=%s" % [truck.state, truck.net_dist, truck.hp, str(truck.stops), truck.global_position.snapped(Vector3.ONE)])
	var cam := get_viewport().get_camera_3d()
	if rain and cam:
		rain.global_position = cam.global_position + Vector3(0, 12, 0)
		rain.emitting = not info["start_zone"].has_point(cam.global_position) and not info["end_zone"].has_point(cam.global_position)
	if local_player and is_instance_valid(local_player):
		_update_spectator()
		_update_post_fx()
	if finale_state == 2 and not multiplayer.is_server():
		finale_left -= delta


func _update_post_fx() -> void:
	var p = local_player
	var low := 0.0
	if not p.dead:
		low = clampf(1.0 - p.health / 35.0, 0.0, 1.0) if not p.downed else 0.8
	post_material.set_shader_parameter("damage", p.damage_flash)
	post_material.set_shader_parameter("low_health", low)
	post_material.set_shader_parameter("toxic", clampf(p.gas_time, 0.0, 1.0))
	post_material.set_shader_parameter("dead", 1.0 if p.dead and not cinematic else 0.0)


## When your survivor is dead, watch a living teammate over the shoulder.
func _update_spectator() -> void:
	if not local_player.dead or cinematic:
		return
	var target = null
	for p in get_players():
		if not p.dead and p != local_player:
			target = p
			break
	if target == null:
		return
	if spectate_cam == null:
		spectate_cam = Camera3D.new()
		spectate_cam.fov = 75.0
		add_child(spectate_cam)
	spectate_cam.current = true
	var back: Vector3 = target.global_transform.basis.z * 3.0 + Vector3.UP * 2.2
	spectate_cam.global_position = spectate_cam.global_position.lerp(target.global_position + back, 0.15)
	spectate_cam.look_at(target.global_position + Vector3.UP * 1.4)
