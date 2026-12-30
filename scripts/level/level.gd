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
const PvPData = preload("res://data/pvp.gd")
const PvPMatch = preload("res://scripts/level/pvp_match.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const IceBreak = preload("res://scripts/fx/ice_break.gd")
const Props = preload("res://scripts/level/props.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const TruckScript = preload("res://scripts/level/truck.gd")
const CrowdLod = preload("res://scripts/level/crowd_lod.gd")
const Backdrop = preload("res://scripts/level/backdrop.gd")
const AMBIENT := 1.0 # ambient (fill) light energy (darker: the flashlight matters)
const EXPOSURE := 1.65 # camera exposure; the Brightness setting multiplies this
const HeliScript = preload("res://scripts/level/heli.gd")
const BarricadeScript = preload("res://scripts/level/barricade.gd")
const LAYER_WORLD := 1

var chapter: Dictionary
var gravity_scale := 1.0 # chapter "gravity": 0.22 in orbit, 0.38 on Mars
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
var _throw_owner := {} # throwable id -> peer who threw it (PvP kill credit)
var pvp := false # free-for-all match (data/pvp.gd); no infected, no story
var pvp_match: Node = null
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
var daylight := false # a daytime chapter (beach, desert): sun instead of moon
var _ambient := AMBIENT
var _exposure := EXPOSURE
var _fog_base := 0.012
var _vfog_base := 0.02
var _smog: FogVolume
var _ink: MeshInstance3D
var thermal_on := false # local: the infrared sight (Y)
var thermal_battery := 1.0
var _thermal_k := 0.0
var _thermal_mat: ShaderMaterial
var _creep_t := 25.0
var _static_player: AudioStreamPlayer
var _static_t := 0.0
var _static_k := 0.0
var stair_door_open := false # Mercy General: the door between the roof and the stairwell
var _lurkers: Array = [] # Mercy General: infected loitering behind that door
var _lurk_t := 0.0


func _ready() -> void:
	name = "Level"
	if Game.cmd.has("checkpoint"): # dev/test: --checkpoint=cave starts from that checkpoint
		Game.checkpoint = String(Game.cmd["checkpoint"])
	if not Game.in_campaign:
		# Running level.tscn directly from the editor (F6): start a solo test
		# session. --chapter=N on the command line picks the chapter.
		Net.start_solo()
		Game.reset_loadout()
		Game.in_campaign = true
		Game.chapter_index = int(Game.cmd.get("chapter", 0))
	if Game.mode == "pvp":
		chapter = PvPData.map(Game.pvp_map)
		pvp = true
	else:
		chapter = Game.current_chapter()
	_build_environment()
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Nav"
	add_child(nav_region)
	builder = Builder.new()
	info = builder.build(nav_region, chapter)
	path = info["path"]
	# Explodable cars: every peer builds the same map, so numbering them in
	# tree order gives the same ids everywhere.
	for c in get_tree().get_nodes_in_group("cars"):
		c.set_meta("car_id", _cars.size())
		_cars.append(c)
		_car_hp.append(CAR_HP)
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
		_build_rescue_survivors()
		if Game.cmd.has("autoheli") and multiplayer.is_server(): # dev flag: the host takes the stick and an autopilot flies
			get_tree().create_timer(4.0).timeout.connect(func():
				heli.autopilot = true
				heli.request_pilot(1))
	if chapter.has("truck"):
		truck = TruckScript.new()
		truck.setup(self, path, chapter["truck"], info["length"])
		add_child(truck)
		# Rook waits by the cab: talk to him before the run starts.
		get_tree().create_timer(1.5).timeout.connect(func():
			if truck and not truck.briefed and not _finished:
				hud.set_objective("Talk to Rook by the truck (press E)"))
		if Game.cmd.has("autoshelter") or Game.cmd.has("autobrief"): # dev/test: talk to him automatically
			get_tree().create_timer(3.0).timeout.connect(func():
				if multiplayer.is_server() and truck and not truck.briefed:
					request_interact("RookTalk"))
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
	var minimap := preload("res://scripts/ui/minimap.gd").new()
	minimap.level = self
	hud.add_child(minimap)
	if chapter.get("cracker_outro", false) and not info.get("beacon", {}).is_empty():
		info["beacon"]["node"].prompt = "Hold E: upload the dig logs and arm the planet cracker"
	cutscene = Cutscene.new()
	cutscene.level = self
	add_child(cutscene)
	_add_ambience()
	if chapter["rain"]:
		_add_rain()
	if chapter.has("weather"):
		_add_weather(String(chapter["weather"]))
	if chapter.has("flood"):
		_add_flood(float(chapter["flood"]))
	objective = chapter["objective"]
	hud.set_objective(objective)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Game.graphics_changed.connect(_apply_graphics)
	_apply_graphics()
	if pvp:
		pvp_match = PvPMatch.new()
		pvp_match.level = self
		add_child(pvp_match)
		_pvp_when_loaded()
	else:
		_intro_when_loaded()
	if Game.cmd.has("cavetest") and info.has("cave_mouth"): # dev: which visible meshes sit across the view into the cave
		var a: Vector3 = info["cave_out"]
		_dev_probe_view(a, info["cave_mouth"] + (info["cave_mouth"] - a).normalized() * 2.0, "mouth")
		if info.has("deep_cave_door"): # and down the passage to the Listeners' cavern
			_dev_probe_view(info["deep_cave_door"], info["deep_cave_entry"] + Vector3.UP * 1.1, "deep")
	if Game.cmd.has("crevassetest") and info.has("crevasse"): # dev: list solid props near the ladder bridge
		var cc: Vector3 = info["crevasse"]["center"]
		var n := 0
		for b in find_children("*", "StaticBody3D", true, false):
			var bp: Vector3 = (b as Node3D).global_position
			if Vector2(bp.x - cc.x, bp.z - cc.z).length() < 12.0 and absf(bp.y - cc.y) < 3.0:
				n += 1
				var par: Node = b.get_parent()
				var names := []
				for ch in par.get_children():
					if (ch as Node3D) and (ch as Node3D).global_position.distance_to(bp) < 4.0 and ch != b:
						names.append("%s:%s" % [ch.name, ch.get_class()])
				print("[crevasse] near: %s (%s) at %s  siblings=%s  parent=%s" % [b.name, b.get_children().map(func(c): return c.get_class()), bp - cc, names.slice(0, 6), par.name])
		print("[crevasse] solid props near bridge: %d" % n)
	if Game.cmd.has("eruptiontest") and multiplayer.is_server(): # dev: --eruptiontest starts the Mars eruption 8 s in
		get_tree().create_timer(8.0).timeout.connect(func(): _eruption_start.rpc(120.0))
	if Game.cmd.has("eva_test"): # dev: --eva_test=DIR runs the Kestrel EVA and warp, saving screenshots
		_dev_eva.call_deferred(String(Game.cmd["eva_test"]))
	_add_cover()
	if Game.cmd.has("burst"): # dev flag: --burst=DIR saves a frame every 0.25 s for the first 10 s
		_dev_burst.call_deferred(String(Game.cmd["burst"]))
	if Game.cmd.has("shot"): # dev flag: --shot=C:/path.png [--shot_delay=S] saves a screenshot, --shot_tp uses third person
		get_tree().create_timer(float(Game.cmd.get("shot_delay", 12.0))).timeout.connect(_dev_screenshot)

	var gov := preload("res://scripts/level/perf_governor.gd").new()
	gov.name = "PerfGovernor"
	gov.level = self
	add_child(gov)
	_route_probes()
	if multiplayer.is_server():
		director = Director.new()
		director.level = self
		add_child(director)
		_bake_navigation()
		_ready_peers[1] = true
		if Game.checkpoint == "cave" and info.has("listener_homes"): # restarting from the cave checkpoint
			for i in (chapter["events"] as Array).size():
				_events_done[i] = true
			get_tree().create_timer(3.0).timeout.connect(_spawn_listeners)
		multiplayer.peer_disconnected.connect(_on_peer_left)
	else:
		_client_ready.rpc_id(1)
	if Game.checkpoint == "cave" and info.has("listener_homes"):
		var seal = info.get("ice_seal")
		if seal and is_instance_valid(seal):
			seal.queue_free()
		_interact_done("IceSealUse")
		get_tree().create_timer(2.0).timeout.connect(func(): hud.set_objective("Go deeper: find the survey team's control room"))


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
	var o := warm.global_position
	Fx.blood(warm, o, Vector3.UP)
	Fx.explosion(warm, o)
	Fx.fire(warm, o, 1.0)
	# ...and the rest of a firefight: hits, tracers, gore, decals, blasts.
	Fx.impact(warm, o + Vector3(2, 0, 0), Vector3.UP)
	Fx.tracer(warm, o, o + Vector3(6, 0, 0))
	Fx.gore(warm, o + Vector3(4, 0, 0), Vector3.UP)
	Fx.blood_decal(warm, o + Vector3(6, 0, 0))
	Fx.burst(warm, o + Vector3(8, 0, 0), Color(0.3, 1.0, 0.8))
	Fx.big_blast(warm, o + Vector3(10, 0, 0))
	Fx.smoke_trail(warm, Vector3(12, 0, 0))
	# It stays until the level has settled behind the black cover, sitting in
	# front of the camera there (see _settle_frames) so everything in it is
	# actually drawn once and its pipelines are built before you can see.
	_warm = warm
	get_tree().create_timer(15.0).timeout.connect(func(): if is_instance_valid(warm): warm.queue_free())
	var t_pool := Time.get_ticks_msec()
	for k in BODY_POOL_SIZE:
		_pool_build_one()
	print("[Level] warmed up enemy assets in %d ms (pool of %d husk bodies: %.1f ms each)" % [Time.get_ticks_msec() - t, BODY_POOL_SIZE, float(Time.get_ticks_msec() - t_pool) / BODY_POOL_SIZE])


## Enemy body pool. Building a body (the ~100 mesh parts of a Humanoid, its
## growths and lights) is the expensive part of a spawn, a few milliseconds
## each: done mid-horde, two in a frame is a hitch. So husk bodies, the bulk
## of every horde, are built ahead: a pool filled while the level loads and
## topped up one at a time in frames with time to spare. A new husk takes
## one ready-made (zombie._ready) instead of building it.
const BODY_POOL_SIZE := 16
var _warm: Node3D
var _body_pool: Array = []
var _pool_seed := 0
var _pool_t := 0.0


func _pool_build_one() -> void:
	var z := ZombieScript.new()
	z.zombie_type = "husk"
	_pool_seed += 1
	z.look_seed = 7000 + _pool_seed * 131
	z.stats = Catalog.ENEMIES["husk"]
	z.scale_f = float(z.stats["scale"])
	z.level = self
	z._build_body()
	var kids: Array = z.get_children()
	for c in kids:
		z.remove_child(c)
	_body_pool.append({"kids": kids, "body": z.body, "floater": z.floater, "phase": z._float_phase})
	z.free()


## A ready-made body for a new enemy, or null (not a husk, pool empty).
func take_pooled_body(type: String, space_drift: bool):
	if type != "husk" or space_drift or _body_pool.is_empty():
		return null
	return _body_pool.pop_back()


func _tick_body_pool(delta: float) -> void:
	_pool_t -= delta
	if _pool_t > 0.0 or _body_pool.size() >= BODY_POOL_SIZE:
		return
	_pool_t = 0.05
	if Performance.get_monitor(Performance.TIME_PROCESS) < 0.008: # only when the frame has slack
		_pool_build_one()


func _exit_tree() -> void:
	for e in _body_pool: # bodies never handed out: not in the tree, free them by hand
		for c in e["kids"]:
			if is_instance_valid(c):
				(c as Node).free()
	_body_pool.clear()



## Dev: print every visible mesh that sits across the line of sight a -> b
## (big meshes such as cliffs are tested triangle by triangle).
func _dev_probe_view(a: Vector3, b: Vector3, tag: String) -> void:
	for mi in find_children("*", "GeometryInstance3D", true, false):
		var g := mi as GeometryInstance3D
		if not g.is_visible_in_tree() or g is GPUParticles3D or g is CPUParticles3D or _glare_nodes.has(g):
			continue
		var box: AABB = g.global_transform * g.get_aabb()
		if box.size.length() > 60.0 and g is MeshInstance3D and (g as MeshInstance3D).mesh:
			var faces: PackedVector3Array = (g as MeshInstance3D).mesh.get_faces()
			var xf := g.global_transform
			for fi in range(0, faces.size(), 3):
				var hit = Geometry3D.segment_intersects_triangle(a, b, xf * faces[fi], xf * faces[fi + 1], xf * faces[fi + 2])
				if hit != null:
					print("[cavetest:%s] TRIANGLES %s size %s at %s (%.1f m along), node at %s" % [tag, g.get_path(), box.size.snapped(Vector3.ONE), (hit as Vector3).snapped(Vector3.ONE * 0.1), a.distance_to(hit), g.position.snapped(Vector3.ONE * 0.1)])
					break
			continue
		if box.intersects_segment(a, b):
			print("[cavetest:%s] %s  %s  size %s  at %s" % [tag, g.get_path(), (g as MeshInstance3D).mesh.get_class() if g is MeshInstance3D and (g as MeshInstance3D).mesh else "", box.size.snapped(Vector3.ONE * 0.1), box.position.snapped(Vector3.ONE * 0.1)])
	print("[cavetest:%s] %s -> %s" % [tag, a, b])

func _dev_burst(dir: String) -> void:
	for k in 40:
		await get_tree().create_timer(0.25, true).timeout
		get_viewport().get_texture().get_image().save_png(dir + "/b%02d.png" % k)


func _dev_screenshot() -> void:
	# --shot_at=D: first move the local player D metres along the route
	# (facing along it; --shot_turn=R adds R radians of yaw), wait a moment
	# for the view to settle, then take the shot.
	if Game.cmd.has("shot_xyz") and not has_meta("shot_moved") and local_player: # --shot_xyz=x,y,z,yaw
		set_meta("shot_moved", true)
		var v := String(Game.cmd["shot_xyz"]).split_floats(",")
		local_player.global_position = Vector3(v[0], v[1], v[2])
		local_player.rotation.y = v[3] if v.size() > 3 else 0.0
		local_player.flashlight_on = true
		get_tree().create_timer(1.5).timeout.connect(_dev_screenshot)
		return
	if Game.cmd.has("shot_at") and not has_meta("shot_moved") and local_player:
		set_meta("shot_moved", true)
		var d := float(Game.cmd["shot_at"])
		var p := Builder.point_at(path, d)
		var ahead := Builder.point_at(path, d + 3.0)
		local_player.global_position = p + Vector3.UP * 0.2
		local_player.rotation.y = atan2(p.x - ahead.x, p.z - ahead.z) + float(Game.cmd.get("shot_turn", 0.0))
		get_tree().create_timer(1.5).timeout.connect(_dev_screenshot)
		return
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
	gravity_scale = float(chapter.get("gravity", 1.0))
	daylight = chapter.get("daylight", false)
	env = Environment.new()
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = load("res://assets/textures/%s" % chapter.get("sky", "night_sky.hdr"))
	sky_mat.energy_multiplier = float(chapter.get("sky_energy", 0.45)) * (1.0 if daylight else 1.6)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# Ambient = the soft fill light that reaches everything, even in shadow.
	# A night sky is nearly black, so most of the fill comes from a cool
	# blue-grey colour instead: dark and moody, but you can see shapes.
	# By day the bright sky itself lights the scene.
	_ambient = (AMBIENT if not daylight else 0.9) * float(chapter.get("ambient_mult", 1.0))
	env.ambient_light_energy = _ambient
	env.ambient_light_sky_contribution = 0.25 if not daylight else 0.85
	env.ambient_light_color = (chapter.get("ambient_color", Color(0.27, 0.3, 0.38)) as Color).lightened(0.3)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_exposure = (EXPOSURE if not daylight else 0.95) * float(chapter.get("exposure_mult", 1.0))
	env.tonemap_exposure = _exposure
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.0
	env.ssao_detail = 0.8 # crisper contact shadow in creases, under cars and at wall feet
	env.ssao_sharpness = 0.98
	env.ssr_enabled = true # wet street reflections
	env.ssr_max_steps = 48
	env.glow_enabled = true
	env.glow_intensity = 0.7 if not daylight else 0.45
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	# Bloom kept tight on the lights: most weight on the small blur levels
	# (a close halo), little on the wide ones. The weights add up to ~2.05,
	# about the default's total (levels 3 and 5 at 1.0), so brightness holds.
	for lv in 7:
		env.set_glow_level(lv, [0.0, 0.35, 0.8, 0.5, 0.3, 0.1, 0.0][lv]) # weight on the small levels: halos stay close to the light
	var fog_color: Color = chapter["fog_color"]
	env.fog_enabled = true
	env.fog_light_color = fog_color.lightened(0.12) if not daylight else fog_color
	_fog_base = 0.012 if not daylight else 0.0035
	env.fog_density = _fog_base
	env.fog_sky_affect = 0.85 if not daylight else 0.25
	env.volumetric_fog_enabled = true
	_vfog_base = float(chapter["fog_density"]) * 0.55
	env.volumetric_fog_density = _vfog_base
	# By default volumetric fog ignores ambient light, which makes it a black,
	# light-swallowing haze: let the ambient light brighten it instead.
	env.volumetric_fog_ambient_inject = 0.5 if not daylight else 0.4
	env.volumetric_fog_albedo = Color(0.7, 0.72, 0.78) if not daylight else fog_color
	# A faint glow in the fog, so buildings show up as dark shapes against it.
	env.volumetric_fog_emission = fog_color * 0.3 + Color(0.008, 0.01, 0.016) if not daylight else Color.BLACK
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 70.0 if not daylight else 120.0
	# Aerial perspective: distant things take on the sky's colour through the
	# fog, so depth reads in layers instead of one flat grey.
	env.fog_aerial_perspective = 0.3 if daylight else 0.12
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.1 if not daylight else 1.06
	env.adjustment_saturation = 0.78 if not daylight else 0.95
	if chapter.get("space", false):
		# Orbit: black sky (the stars, planet and sun are in the backdrop),
		# no haze, a hard white sun through the portholes.
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.0, 0.0, 0.004)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_ambient = float(chapter.get("space_ambient", 0.4))
		env.ambient_light_energy = _ambient
		env.ambient_light_color = Color(0.8, 0.85, 1.0)
		env.fog_density = 0.0015
		_fog_base = 0.0015
		env.volumetric_fog_density = 0.002
		_vfog_base = 0.002
		env.volumetric_fog_emission = Color.BLACK
		env.fog_sky_affect = 0.0
	elif chapter.get("mars", false):
		# Mars: a butterscotch sky, blue only right around the sun.
		var ps := ProceduralSkyMaterial.new()
		ps.sky_top_color = Color(0.42, 0.28, 0.2)
		ps.sky_horizon_color = Color(0.86, 0.6, 0.42)
		ps.ground_horizon_color = Color(0.7, 0.45, 0.3)
		ps.ground_bottom_color = Color(0.3, 0.17, 0.1)
		ps.sun_angle_max = 8.0
		ps.energy_multiplier = 1.4
		env.sky.sky_material = ps
	if not pvp:
		_clear_air()
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# The moon (or by day the sun): the one shadow-casting light over the map.
	moon = DirectionalLight3D.new()
	moon.light_color = chapter.get("moon_color", Color(0.55, 0.62, 0.85))
	_moon_energy = float(chapter.get("moon_energy", 0.3)) * (1.8 if not daylight else 1.0)
	moon.light_energy = _moon_energy
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 80.0 if not daylight else 120.0
	# The sun/moon has a size: soft penumbrae that harden where an object
	# touches the ground. Cascades blend into each other (no seam lines) and
	# shadows fade out at range rather than stopping on a line.
	moon.light_angular_distance = 0.6 if daylight else 0.9
	moon.directional_shadow_blend_splits = true
	moon.directional_shadow_fade_start = 0.75
	moon.shadow_blur = 1.2
	moon.light_volumetric_fog_energy = 0.4
	# By day a low sun (34 degrees up): long raking shadows that model the
	# shapes, and with the sky-lit ambient (cool) filling the shaded side so
	# it doesn't crush to black.
	moon.rotation_degrees = Vector3(-38, 35, 0) if not daylight else Vector3(-34, -28, 0)
	add_child(moon)
	if not pvp and not chapter.get("space", false):
		_sky_glare()


## The campaign gets the free-for-all maps' look: thinner haze (the skyline,
## mountains and ships in the backdrop stay visible), stronger glare off
## bright lights, sharper reflections.
func _clear_air() -> void:
	env.fog_density *= 0.55
	_fog_base = env.fog_density
	env.fog_sky_affect = minf(env.fog_sky_affect, 0.4 if not daylight else 0.15)
	env.volumetric_fog_density *= 0.65
	_vfog_base = env.volumetric_fog_density
	env.glow_intensity = 0.95 if not daylight else 0.6
	# Tight bloom: only what's genuinely brighter than white glows (lamps,
	# signs, muzzle flashes), and its brightest cores are capped, so a lamp
	# doesn't wash out the brickwork round it. (glow_bloom 0.1 used to bloom
	# every pixel a little, a grey veil over the whole frame.)
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.glow_hdr_luminance_cap = 8.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.ssr_max_steps = 64
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.adjustment_saturation = minf(env.adjustment_saturation + 0.1, 1.0)


## A glare disc where the sun or moon sits in the sky: a hot core and a wide
## soft halo that the bloom spreads across the sky.
func _sky_glare() -> void:
	var dir := moon.global_transform.basis.z.normalized() # toward the light source
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.18, Color(1, 1, 1, 0.85))
	g.add_point(0.45, Color(1, 1, 1, 0.18))
	tex.gradient = g
	tex.width = 256
	tex.height = 256
	var col: Color = moon.light_color
	for layer in [[900.0, 0.45], [260.0, 3.0]]:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(float(layer[0]), float(layer[0]))
		q.mesh = qm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.disable_fog = true
		m.no_depth_test = false
		m.albedo_texture = tex
		m.albedo_color = Color(col.r, col.g, col.b, 1.0) * float(layer[1])
		q.material_override = m
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.set_meta("follow_dir", dir)
		add_child(q)
		_glare_nodes.append(q)


var _glare_nodes: Array = []

## Keep the glare in the sky around the camera (it's "at infinity").
func _tick_glare() -> void:
	if _glare_nodes.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for q in _glare_nodes:
		q.global_position = cam.global_position + (q.get_meta("follow_dir") as Vector3) * 2400.0


## Reflection probes along the route (rendered once at load), so streets,
## decks and metal reflect the buildings and lights around them.
func _route_probes() -> void:
	if pvp or not Game.settings.get("reflections", true) or path.size() < 2:
		return
	var L := float(info.get("length", 0.0))
	if L <= 0.0:
		return
	var step := maxf(40.0, L / 12.0)
	var hw := float(builder.half_width) if builder else 10.0
	var d := step * 0.5
	while d < L:
		var at: Vector3 = Builder.point_at(path, d)
		var fwd: Vector3 = Builder.dir_at(path, d)
		var probe := ReflectionProbe.new()
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.size = Vector3(hw * 2.0 + 12.0, 18.0, step + 6.0)
		probe.box_projection = true
		probe.interior = false
		probe.enable_shadows = false
		probe.max_distance = 200.0
		probe.position = at + Vector3.UP * 3.0
		probe.rotation.y = atan2(fwd.x, fwd.z)
		add_child(probe)
		d += step


## Apply the graphics settings (Game.settings) to this level's effects.
func _apply_graphics() -> void:
	var s: Dictionary = Game.settings
	env.glow_enabled = s["bloom"]
	env.ssao_enabled = s["ssao"]
	env.ssr_enabled = s["reflections"]
	env.volumetric_fog_enabled = s["volumetric_fog"]
	env.tonemap_exposure = _exposure * float(s.get("brightness", 1.0))
	env.ssil_enabled = s.get("ssil", true)
	_fog_base = (0.012 if s["volumetric_fog"] else 0.022) if not daylight else 0.0035 # plain fog keeps the mood when volumetrics are off
	env.fog_density = _fog_base
	if chapter.get("space", false): # vacuum: no haze for the flashlight to light up
		env.volumetric_fog_enabled = false
		env.fog_enabled = false
		_fog_base = 0.0
	if _smog:
		_smog.visible = s["volumetric_fog"] and s.get("smog", true)
	if _ink:
		_ink.visible = s.get("ink", true)
	moon.shadow_enabled = s["shadows"]
	_set_shadows(nav_region, s["shadows"])
	if post_material:
		post_material.set_shader_parameter("grain", 0.055 if s["film_fx"] else 0.0)
		post_material.set_shader_parameter("vignette", 0.55 if s["film_fx"] else 0.25)
		post_material.set_shader_parameter("aberration", 0.0012 if s["film_fx"] else 0.0)
		post_material.set_shader_parameter("lofi", (0.22 if daylight else 0.38) if s.get("lofi", true) else 0.0)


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
	post_material.set_shader_parameter("daylight", 1.0 if daylight else 0.0)
	post_material.set_shader_parameter("heat", float(chapter.get("heat_haze", 0.0)))
	post_material.set_shader_parameter("paint", 0.6 if not daylight else 0.45)
	if chapter.has("shadow_tint"):
		post_material.set_shader_parameter("shadow_tint", chapter["shadow_tint"])
	if chapter.has("highlight_tint"):
		post_material.set_shader_parameter("highlight_tint", chapter["highlight_tint"])
	elif daylight:
		post_material.set_shader_parameter("shadow_tint", Vector3(0.88, 0.95, 1.08))
		post_material.set_shader_parameter("highlight_tint", Vector3(1.06, 1.0, 0.9))
	_add_ink()
	_add_smog()


## Ink outlines (shaders/ink_outline.gdshader) on a screen-covering quad. Its
## vertex shader places it on the screen itself, so it doesn't matter where
## the node is - it just must never be culled (huge custom AABB).
func _add_ink() -> void:
	_ink = MeshInstance3D.new()
	_ink.name = "InkOutlines"
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	_ink.mesh = quad
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/ink_outline.gdshader")
	m.render_priority = -100 # before every other transparent thing
	if daylight:
		m.set_shader_parameter("ink_color", Color(0.09, 0.07, 0.06))
		m.set_shader_parameter("strength", 0.7)
		m.set_shader_parameter("fade_end", 80.0)
	_ink.material_override = m
	_ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ink.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	_ink.extra_cull_margin = 16384.0
	add_child(_ink)


## Smog: one big FogVolume over the map running shaders/smog.gdshader.
## Chapter keys: "smog" (density, 0 = none), "smog_height", "smog_color".
func _add_smog() -> void:
	var amount := float(chapter.get("smog", 0.0))
	if amount <= 0.0:
		return
	var b: AABB = info["bounds"]
	var h := float(chapter.get("smog_height", 4.0))
	_smog = FogVolume.new()
	_smog.name = "Smog"
	_smog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	_smog.size = Vector3(b.size.x, h + 4.0, b.size.z)
	_smog.position = Vector3(b.get_center().x, (h + 4.0) * 0.5 - 1.5, b.get_center().z)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/smog.gdshader")
	var tex := NoiseTexture3D.new()
	tex.width = 64
	tex.height = 64
	tex.depth = 64
	tex.seamless = true
	var noise := FastNoiseLite.new()
	noise.frequency = 0.06
	noise.fractal_octaves = 3
	tex.noise = noise
	m.set_shader_parameter("noise_tex", tex)
	m.set_shader_parameter("density", amount)
	m.set_shader_parameter("height", h)
	m.set_shader_parameter("albedo", chapter.get("smog_color", Color(0.6, 0.55, 0.46)))
	if not daylight:
		m.set_shader_parameter("emission", (chapter["fog_color"] as Color) * 0.25)
	_smog.material = m
	add_child(_smog)


# ---------------------------------------------------------------- infrared sight

## Local: Y toggles the thermal sight. It has no battery: once switched on it
## stays on for as long as you like, until you press Y again. While it's on, the post-process maps the
## picture to a heat palette, fog and smog thin out (thermal sees through
## haze), and every enemy and teammate wears the glowing overlay.
func toggle_thermal() -> void:
	thermal_on = not thermal_on
	Sfx.play_ui("ads", 2.0)
	Sfx.play_ui("blink", -14.0)
	_apply_thermal_all()


func _tick_thermal(delta: float) -> void:
	thermal_battery = 1.0 # unlimited
	var want := 1.0 if thermal_on else 0.0
	if absf(_thermal_k - want) < 0.001:
		return
	_thermal_k = move_toward(_thermal_k, want, delta * 5.0)
	post_material.set_shader_parameter("thermal", _thermal_k)
	env.volumetric_fog_density = _vfog_base * (1.0 - 0.8 * _thermal_k)
	env.fog_density = _fog_base * (1.0 - 0.7 * _thermal_k)
	if _smog:
		(_smog.material as ShaderMaterial).set_shader_parameter("density", float(chapter.get("smog", 0.0)) * (1.0 - 0.85 * _thermal_k))


## Inside a cave or other closed space (info["indoor_zones"]): the weather
## stops and the outdoor fog thins out.
var _indoor_k := 0.0

func _tick_indoor(delta: float) -> void:
	if not info.has("indoor_zones") or local_player == null or not is_instance_valid(local_player):
		return
	var inside := false
	for z in info["indoor_zones"]:
		if (z as AABB).has_point(local_player.global_position):
			inside = true
			break
	var want := 1.0 if inside else 0.0
	if absf(_indoor_k - want) < 0.001:
		return
	_indoor_k = move_toward(_indoor_k, want, delta * 1.5)
	if weather:
		weather.visible = _indoor_k < 0.5
	env.fog_density = _fog_base * (1.0 - 0.7 * _thermal_k) * (1.0 - 0.85 * _indoor_k)
	env.volumetric_fog_density = _vfog_base * (1.0 - 0.8 * _thermal_k) * (1.0 - 0.8 * _indoor_k)


func _apply_thermal_all() -> void:
	for z in get_tree().get_nodes_in_group("zombies"):
		apply_thermal(z)
	for p in get_players():
		if p != local_player:
			apply_thermal(p)
	for n in get_tree().get_nodes_in_group("thermal"):
		apply_thermal(n)
	var crowd := get_node_or_null("CrowdLOD") as GeometryInstance3D
	if crowd:
		crowd.material_overlay = _thermal_overlay() if thermal_on else null


## Give (or remove) the heat overlay on everything drawn under `node`.
func apply_thermal(node: Node) -> void:
	_set_overlay(node, _thermal_overlay() if thermal_on else null)


func _set_overlay(node: Node, mat: Material) -> void:
	if node is GeometryInstance3D and not node is GPUParticles3D and not node is CPUParticles3D:
		(node as GeometryInstance3D).material_overlay = mat
	for c in node.get_children():
		_set_overlay(c, mat)


func _thermal_overlay() -> ShaderMaterial:
	if _thermal_mat == null:
		_thermal_mat = ShaderMaterial.new()
		_thermal_mat.shader = load("res://shaders/thermal.gdshader")
	return _thermal_mat


# ---------------------------------------------------------------- creeping dread

## Local, cosmetic: the horror soundscape.
##  - Pocket radio: static that crackles louder (and tears the picture a
##    little) the closer the nearest enemy is - you hear them before you see
##    them in the smog.
##  - Every 18-40 s something happens somewhere out of sight: a knock behind
##    a wall, a groan of metal, a music box, a scream far down the street.
func _tick_creep(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _static_player == null:
		_static_player = Sfx.make_loop_player("static_loop", -60.0)
		add_child(_static_player)
	_static_t -= delta
	if _static_t <= 0.0:
		_static_t = 0.25
		var nearest := INF
		for z in get_tree().get_nodes_in_group("zombies"):
			if not z.is_dead():
				nearest = minf(nearest, z.global_position.distance_to(cam.global_position))
		var want := 1.0 - smoothstep(5.0, 26.0, nearest)
		if cinematic or (local_player != null and is_instance_valid(local_player) and local_player.piloting):
			want = 0.0
		_static_k = want
	var k := _static_player.get_meta("k", 0.0) as float
	k = move_toward(k, _static_k, delta * 1.5)
	_static_player.set_meta("k", k)
	_static_player.volume_db = lerpf(-60.0, -15.0, k) if k > 0.01 else -80.0
	if post_material:
		post_material.set_shader_parameter("interference", k * (0.15 if Game.settings["film_fx"] else 0.0))
	if _motes:
		_motes.global_position = cam.global_position
	_tick_glimpse(delta, cam)
	_creep_t -= delta
	if _creep_t <= 0.0 and not cinematic:
		_creep_t = randf_range(18.0, 40.0) if not daylight else randf_range(30.0, 60.0)
		var pool := ["knock", "creak", "music_box", "distant_scream", "whisper", "creak", "distant_scream"]
		if daylight:
			pool = ["distant_scream", "swarm_roar", "distant_scream"]
		var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
		var pos := cam.global_position + dir * randf_range(14.0, 30.0) + Vector3.UP * 2.0
		Sfx.play_3d(pool.pick_random(), pos, -2.0, 0.1, 70.0)


## Drifting motes that hang around the camera: grey ash by night, warm dust
## by day, with a few glowing teal Bloom spores mixed in. One particle system
## re-centred on the camera every frame; the particles live in world space,
## so they drift past as you move instead of travelling with you.
var _motes: CPUParticles3D
var _glimpse: Node3D
var _glimpse_t := 25.0
var _glimpse_life := 0.0


func _add_motes() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_motes = CPUParticles3D.new()
	_motes.amount = 220
	_motes.lifetime = 9.0
	_motes.preprocess = 9.0
	_motes.local_coords = false
	_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_motes.emission_box_extents = Vector3(16, 6, 16)
	_motes.direction = Vector3(0.4, -0.2, 0.1)
	_motes.spread = 60.0
	_motes.gravity = Vector3(0.15, -0.05, 0.05)
	_motes.initial_velocity_min = 0.1
	_motes.initial_velocity_max = 0.5
	_motes.scale_amount_min = 0.5
	_motes.scale_amount_max = 1.4
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.03 # the dot size (particle scale varies it 0.5-1.4x)
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	# A soft round dot, faded out within 2.5 m of the camera so nothing
	# drifts right across the lens as a big blob.
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var r := Vector2(x - 7.5, y - 7.5).length() / 7.5
			img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - r, 0.0, 1.0)))
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 1.0
	m.distance_fade_max_distance = 2.5
	q.material = m
	_motes.mesh = q
	var base := Color(0.62, 0.6, 0.58, 0.55) if not daylight else Color(0.95, 0.85, 0.65, 0.45)
	var g := Gradient.new()
	g.set_color(0, Color(base, 0.0))
	g.add_point(0.15, base)
	g.add_point(0.8, base)
	g.set_color(g.get_point_count() - 1, Color(base, 0.0))
	_motes.color_ramp = g
	# Per-particle hue: most are ash/dust, ~1 in 8 a glowing spore.
	var hue := Gradient.new()
	hue.set_color(0, Color(1, 1, 1))
	hue.add_point(0.86, Color(1, 1, 1))
	hue.add_point(0.87, Color(0.5, 2.2, 1.8))
	hue.set_color(hue.get_point_count() - 1, Color(0.5, 2.2, 1.8))
	_motes.color_initial_ramp = hue
	add_child(_motes)


## Night only, now and then: a still, dark figure standing at the edge of
## the street 20-35 m ahead, off to one side of your view. It vanishes the
## moment you look straight at it, or after a couple of seconds. It is not
## an enemy and nobody else sees it.
func _tick_glimpse(delta: float, cam: Camera3D) -> void:
	if _glimpse and is_instance_valid(_glimpse):
		_glimpse_life -= delta
		var to := (_glimpse.global_position + Vector3.UP * 1.5 - cam.global_position).normalized()
		if _glimpse_life <= 0.0 or (-cam.global_basis.z).dot(to) > 0.985:
			_glimpse.queue_free()
			_glimpse = null
		return
	if daylight or cinematic or local_player == null or not is_instance_valid(local_player):
		return
	_glimpse_t -= delta
	if _glimpse_t > 0.0:
		return
	_glimpse_t = randf_range(45.0, 90.0)
	var front := Builder.progress_of(path, local_player.global_position)
	var d := front + randf_range(20.0, 35.0)
	var p := Builder.point_at(path, d)
	var dir := Builder.dir_at(path, d)
	var side := Vector3(-dir.z, 0, dir.x) * (1.0 if randf() < 0.5 else -1.0)
	p += side * randf_range(6.5, 8.0)
	var to := (p + Vector3.UP * 1.5 - cam.global_position).normalized()
	var dot := (-cam.global_basis.z).dot(to)
	if dot < 0.55 or dot > 0.95: # somewhere in view, but not dead centre
		return
	if not has_line_of_sight(cam.global_position, p + Vector3.UP * 1.5):
		return
	_glimpse = Node3D.new()
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0, 0, 0)
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for part in [[Vector3(0, 1.05, 0), Vector3(0.42, 1.35, 0.22)], [Vector3(0, 1.95, 0), Vector3(0.24, 0.3, 0.24)],
			[Vector3(-0.27, 1.0, 0), Vector3(0.09, 1.1, 0.09)], [Vector3(0.27, 1.0, 0), Vector3(0.09, 1.1, 0.09)]]:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = part[1]
		mi.mesh = b
		mi.position = part[0]
		mi.material_override = black
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_glimpse.add_child(mi)
	_glimpse.scale = Vector3(1.0, 1.15, 1.0) # a little too tall
	add_child(_glimpse)
	_glimpse.global_position = p
	_glimpse.look_at(Vector3(cam.global_position.x, p.y, cam.global_position.z), Vector3.UP, true)
	_glimpse_life = randf_range(1.5, 3.0)


func _add_ambience() -> void:
	_add_motes()
	if chapter.get("space", false):
		add_child(Sfx.make_loop_player("drone", -14.0)) # life support hum, no wind in orbit
	else:
		add_child(Sfx.make_loop_player("wind", -16.0 if chapter.get("style") not in ["desert", "mars"] else -9.0))
	if not daylight:
		add_child(Sfx.make_loop_player("drone", -20.0))
		add_child(Sfx.make_loop_player("dread_loop", -21.0))
	if chapter.get("surf", false):
		add_child(Sfx.make_loop_player("surf_loop", -10.0))
	# The score: the out-of-tune piano (tools/gen_music.py), low under it all.
	var score := Sfx.make_loop_player("score_piano_loop", float(chapter.get("score_db", -15.0)))
	score.name = "Score"
	add_child(score)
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


## Chapter weather other than rain, so every chapter feels different:
##   spores - glowing teal Bloom motes drifting up and around
##   embers - hot sparks and grey ash falling from the burning towers
##   acid   - slanting sickly-green rain
##   snow   - a driving blizzard
var weather: GPUParticles3D
func _add_weather(kind: String) -> void:
	weather = GPUParticles3D.new()
	weather.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))
	weather.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 6, 22)
	var quad := QuadMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	match kind:
		"spores":
			weather.amount = 900
			weather.lifetime = 7.0
			pm.direction = Vector3(0, 1, 0)
			pm.spread = 60.0
			pm.initial_velocity_min = 0.1
			pm.initial_velocity_max = 0.5
			pm.gravity = Vector3(0, 0.05, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 1.5
			quad.size = Vector2(0.05, 0.05)
			m.albedo_color = chapter.get("weather_color", Color(0.4, 2.2, 1.7, 0.85))
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		"ash": # grey flakes drifting down from the burning wreck
			weather.amount = 2200
			weather.lifetime = 8.0
			pm.direction = Vector3(0.3, -1, 0.1)
			pm.spread = 30.0
			pm.initial_velocity_min = 0.4
			pm.initial_velocity_max = 1.0
			pm.gravity = Vector3(0.15, -0.35, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 1.2
			pm.emission_box_extents = Vector3(24, 8, 24)
			quad.size = Vector2(0.04, 0.04)
			var ga := Gradient.new()
			ga.set_color(0, Color(0.55, 0.52, 0.5, 0.9))
			ga.set_color(1, Color(1.8, 0.6, 0.15, 1.0)) # a few still glowing
			ga.set_offset(1, 1.0)
			ga.add_point(0.9, Color(0.4, 0.38, 0.37, 0.9))
			var gta := GradientTexture1D.new()
			gta.gradient = ga
			pm.color_initial_ramp = gta
		"dust": # an amber toxic dust storm blowing sideways
			weather.amount = 3500
			weather.lifetime = 2.5
			pm.direction = Vector3(1, -0.05, 0.25)
			pm.spread = 12.0
			pm.initial_velocity_min = 7.0
			pm.initial_velocity_max = 13.0
			pm.gravity = Vector3(0, -0.2, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 2.5
			pm.emission_box_extents = Vector3(26, 5, 26)
			quad.size = Vector2(0.18, 0.03)
			m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			m.albedo_color = Color(0.85, 0.62, 0.3, 0.35)
		"embers":
			weather.amount = 1400
			weather.lifetime = 5.0
			pm.direction = Vector3(0.2, -1, 0)
			pm.spread = 40.0
			pm.initial_velocity_min = 0.5
			pm.initial_velocity_max = 1.5
			pm.gravity = Vector3(0.3, -0.4, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 0.8
			quad.size = Vector2(0.045, 0.045)
			var g := Gradient.new()
			g.set_color(0, Color(2.5, 0.9, 0.2, 1.0))
			g.set_color(1, Color(0.35, 0.33, 0.32, 0.8)) # glowing ember cooling to ash
			var gt := GradientTexture1D.new()
			gt.gradient = g
			pm.color_initial_ramp = gt
		"acid":
			weather.amount = 4000
			weather.lifetime = 1.1
			pm.emission_box_extents = Vector3(22, 0.5, 22)
			pm.direction = Vector3(0.35, -1, 0.1)
			pm.spread = 4.0
			pm.initial_velocity_min = 18.0
			pm.initial_velocity_max = 24.0
			pm.gravity = Vector3(0, -12, 0)
			quad.size = Vector2(0.014, 0.5)
			m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
			m.albedo_color = Color(0.55, 0.9, 0.3, 0.3)
		"blizzard":
			weather.amount = 12000
			weather.lifetime = 2.2
			pm.direction = Vector3(1, -0.25, 0.3)
			pm.spread = 15.0
			pm.initial_velocity_min = 14.0
			pm.initial_velocity_max = 22.0
			pm.gravity = Vector3(0, -2.0, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 3.0
			pm.emission_box_extents = Vector3(28, 8, 28)
			quad.size = Vector2(0.06, 0.045)
			m.albedo_color = Color(0.95, 0.97, 1.0, 0.85)
			_bliz_wind = Sfx.make_loop_player("wind", -6.0)
			add_child(_bliz_wind)
			_bliz_pm = pm
			_add_blizzard_extras()
		"snow":
			weather.amount = 5000
			weather.lifetime = 4.0
			pm.direction = Vector3(1, -0.4, 0.2)
			pm.spread = 20.0
			pm.initial_velocity_min = 5.0
			pm.initial_velocity_max = 9.0
			pm.gravity = Vector3(0, -1.5, 0)
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 2.0
			pm.emission_box_extents = Vector3(26, 8, 26)
			quad.size = Vector2(0.05, 0.05)
			m.albedo_color = Color(0.95, 0.97, 1.0, 0.9)
	weather.process_material = pm
	quad.material = m
	weather.draw_pass_1 = quad
	add_child(weather)


## The Ascent's blizzard on top of the snow particles: spindrift streaming
## low over the ground, frost creeping in at the screen edges, and gusts that
## thicken the whiteout, drive the snow harder and make the wind howl.
var _bliz_pm: ParticleProcessMaterial
var _bliz_wind: AudioStreamPlayer
var _bliz_drift: GPUParticles3D
var _bliz_frost: ColorRect
var _gust_t := 6.0
var _gust := 0.0
var _gust_len := 0.0
var _gust_age := 0.0

func _add_blizzard_extras() -> void:
	_bliz_drift = GPUParticles3D.new()
	_bliz_drift.amount = 2500
	_bliz_drift.lifetime = 1.6
	_bliz_drift.local_coords = false
	_bliz_drift.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 20, 60))
	var dpm := ParticleProcessMaterial.new()
	dpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	dpm.emission_box_extents = Vector3(20, 0.4, 20)
	dpm.direction = Vector3(1, 0.05, 0.3)
	dpm.spread = 8.0
	dpm.initial_velocity_min = 9.0
	dpm.initial_velocity_max = 15.0
	dpm.gravity = Vector3.ZERO
	dpm.turbulence_enabled = true
	dpm.turbulence_noise_strength = 1.5
	dpm.scale_min = 0.6
	dpm.scale_max = 1.6
	_bliz_drift.process_material = dpm
	var dq := QuadMesh.new()
	dq.size = Vector2(0.9, 0.12) # streaks of blown snow
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	dm.albedo_color = Color(0.95, 0.97, 1.0, 0.16)
	# Soft wisps, not hard-edged bars: a radial falloff stretched along the
	# streak, and they fade out close to the lens.
	var wisp := GradientTexture2D.new()
	wisp.fill = GradientTexture2D.FILL_RADIAL
	wisp.fill_from = Vector2(0.5, 0.5)
	wisp.fill_to = Vector2(0.5, 0.0)
	var wg := Gradient.new()
	wg.set_color(0, Color(1, 1, 1, 1))
	wg.set_color(1, Color(1, 1, 1, 0))
	wisp.gradient = wg
	wisp.width = 64
	wisp.height = 64
	dm.albedo_texture = wisp
	dm.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	dm.distance_fade_min_distance = 0.6
	dm.distance_fade_max_distance = 3.5
	dq.material = dm
	_bliz_drift.draw_pass_1 = dq
	add_child(_bliz_drift)
	var layer := CanvasLayer.new()
	layer.layer = 3
	layer.add_to_group("hide_in_cinematic")
	add_child(layer)
	_bliz_frost = ColorRect.new()
	_bliz_frost.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bliz_frost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	var fsh := Shader.new()
	fsh.code = """shader_type canvas_item;
uniform float amount = 0.3;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.6, 1.0);
	float edge = smoothstep(0.45, 0.95, length(p));
	float frost = n(UV * 18.0) * 0.6 + n(UV * 55.0) * 0.4;
	float a = clamp(edge * (0.55 + frost * 0.6) * amount * 1.6, 0.0, 0.85);
	COLOR = vec4(mix(vec3(0.82, 0.9, 1.0), vec3(1.0), frost), a);
}"""
	fm.shader = fsh
	_bliz_frost.material = fm
	layer.add_child(_bliz_frost)


func _tick_blizzard(delta: float) -> void:
	if _bliz_pm == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam and _bliz_drift:
		_bliz_drift.global_position = Vector3(cam.global_position.x, cam.global_position.y - 1.3, cam.global_position.z)
	# Gusts: every 6-13 s, a 2-4 s blast that swells and dies away.
	_gust_t -= delta
	if _gust_t <= 0.0 and _gust_len <= 0.0:
		_gust_len = randf_range(2.0, 4.0)
		_gust_age = 0.0
		_gust_t = randf_range(6.0, 13.0)
	if _gust_len > 0.0:
		_gust_age += delta
		_gust = sin(clampf(_gust_age / _gust_len, 0.0, 1.0) * PI)
		if _gust_age >= _gust_len:
			_gust_len = 0.0
			_gust = 0.0
	var out := 1.0 - _indoor_k
	_bliz_pm.initial_velocity_min = 14.0 + 12.0 * _gust
	_bliz_pm.initial_velocity_max = 22.0 + 16.0 * _gust
	if _bliz_drift:
		_bliz_drift.visible = out > 0.5
		_bliz_drift.amount_ratio = 0.35 + 0.65 * _gust
	if _bliz_wind:
		_bliz_wind.volume_db = lerpf(-8.0, 1.0, _gust) - 14.0 * _indoor_k
		_bliz_wind.pitch_scale = 1.0 + 0.15 * _gust
	if _bliz_frost:
		(_bliz_frost.material as ShaderMaterial).set_shader_parameter("amount", (0.3 + 0.5 * _gust) * out)
	env.fog_density = _fog_base * (1.0 + 1.3 * _gust) * (1.0 - 0.7 * _thermal_k) * (1.0 - 0.85 * _indoor_k)
	var me = local_player
	if me and is_instance_valid(me) and _gust > 0.6 and out > 0.5:
		me.shake = maxf(me.shake, 0.25 * _gust)


## Flood chapters: one sheet of dark water over the whole map, rippling under
## the rain and reflecting the lights. The ground is still walkable under it.
const FLOOD_SHADER := """shader_type spatial;
render_mode cull_disabled;
uniform vec4 tint : source_color = vec4(0.02, 0.05, 0.05, 0.82);
float h(vec2 p) { return sin(p.x * 1.7 + TIME * 1.3) * 0.5 + sin(p.y * 2.3 - TIME * 1.1) * 0.5 + sin((p.x + p.y) * 4.1 + TIME * 2.7) * 0.25; }
void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = wp.xz;
	float e = 0.05;
	vec2 g = vec2(h(p + vec2(e, 0.0)) - h(p - vec2(e, 0.0)), h(p + vec2(0.0, e)) - h(p - vec2(0.0, e)));
	// rain rings
	vec2 c = floor(p * 1.5);
	float t = fract(TIME * 0.9 + fract(sin(dot(c, vec2(12.9, 78.2))) * 43758.5));
	float d = length(fract(p * 1.5) - 0.5);
	float ring = smoothstep(0.04, 0.0, abs(d - t * 0.45)) * (1.0 - t);
	vec3 n = normalize(vec3(-g.x * 0.12, 1.0, -g.y * 0.12) + vec3(ring * 0.3, 0.0, ring * 0.3));
	NORMAL = (VIEW_MATRIX * vec4(n, 0.0)).xyz;
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
	METALLIC = 0.2;
	ROUGHNESS = 0.03;
	SPECULAR = 0.8;
}
"""

func _add_flood(depth: float) -> void:
	var b: AABB = info["bounds"]
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(b.size.x + 120.0, b.size.z + 120.0)
	water.mesh = plane
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = FLOOD_SHADER
	sm.shader = sh
	water.material_override = sm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	water.global_position = Vector3(b.get_center().x, depth, b.get_center().z)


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
	# Mercy General's stairwell door is left out too: the navmesh always has the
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
		checks.append(["Mercy roof -> shelter", info["pad_b"], ez.get_center()])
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

## Nothing talks until the level is really there: navigation baked, you've
## spawned, and a few frames have rendered (no voices over a loading hitch).
func _pvp_when_loaded() -> void:
	cinematic = true
	var waited := 0.0
	while waited < 30.0 and not (_nav_baked and local_player != null and is_instance_valid(local_player)):
		await get_tree().process_frame
		waited += get_process_delta_time()
	await _settle_frames()
	cinematic = false
	_lift_cover()
	hud.show_center("FREE-FOR-ALL\nFirst to %d kills" % PvPData.SCORE_LIMIT, 3.0)


func _intro_when_loaded() -> void:
	cinematic = true # no events or radio until we're in
	var waited := 0.0
	while waited < 30.0 and not (_nav_baked and local_player != null and is_instance_valid(local_player)):
		await get_tree().process_frame
		waited += get_process_delta_time()
	await _settle_frames()
	cinematic = false
	_play_intro()
	# Let the intro's own camera draw a few frames before the black lifts,
	# so the first thing seen is the shot, not the spawn view or bare sky.
	for i in 5:
		await get_tree().process_frame
	_lift_cover()


## Wait (behind the black cover) until the world has finished its first-draw
## hitches: shaders compiling, textures streaming. Up to 6 s.
func _settle_frames() -> void:
	var stable := 0
	var waited := 0.0
	var cam := get_viewport().get_camera_3d()
	if is_instance_valid(_warm) and cam:
		# The warm-up set (one of each enemy and effect), shrunk to fit the
		# view, 5 m in front of the camera, behind the black cover.
		_warm.global_transform = cam.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.12), Vector3(-1.2, -0.4, -5.0))
	while stable < 15 and waited < 6.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		waited += dt
		stable = stable + 1 if dt < 0.045 else 0
	if is_instance_valid(_warm):
		_warm.queue_free()


## A black screen over the first moments of a level (the world loading, the
## player's view before the intro starts), lifted once the intro is running.
var _cover: CanvasLayer

func _add_cover() -> void:
	_cover = CanvasLayer.new()
	_cover.layer = 7 # over the HUD, under the cutscene letterbox and text
	var r := ColorRect.new()
	r.color = Color.BLACK
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(r)
	add_child(_cover)
	get_tree().create_timer(40.0).timeout.connect(_lift_cover) # never stuck


func _lift_cover() -> void:
	if _cover == null or not is_instance_valid(_cover):
		return
	var c := _cover
	_cover = null
	var tw := create_tween()
	tw.tween_interval(0.15)
	tw.tween_property(c.get_child(0), "modulate:a", 0.0, 0.45)
	tw.tween_callback(c.queue_free)


## The chapter's opening fly-through (once per chapter; restarts skip it).
func _play_intro() -> void:
	if chapter.get("pod_intro", false):
		_play_pod_intro()
		return
	if chapter.get("warp_intro", false):
		var skipw: bool = Game.seen_cutscenes.has(Game.chapter_index) or Game.cmd.has("skipcutscene") or DisplayServer.get_name() == "headless"
		if skipw:
			hud.show_intro(chapter)
		else:
			Game.seen_cutscenes[Game.chapter_index] = true
			_warp_intro_sequence()
		return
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


# ---------------------------------------------------------------- ODST pod intro
## Chapter 1 opens in first person: strapped into a pod rack inside a burning
## dropship over Harrow Bay, alarms, a hit, the pods drop. You fall through
## the sky in your pod watching the ship plough into the skyline, slam into
## the street, the hatch blows off and you step out into the level.
const POD_SLIT_SHADER := """shader_type canvas_item;
uniform float alt = 1.0;
void fragment() {
	vec2 p = (UV - vec2(0.5, 0.42)) * vec2(1.0, 1.6);
	float slit = smoothstep(0.0, 0.03, 0.34 - abs(p.x) - max(0.0, abs(p.y) - 0.08) * 2.4);
	float frame = 1.0 - slit;
	float scan = step(0.996, fract(UV.y * 2.0 - TIME * 0.6)) * 0.08;
	COLOR = vec4(mix(vec3(1.0, 0.2, 0.1) * scan, vec3(0.012, 0.01, 0.01), frame), max(frame * 0.98, scan));
}
"""

var _pod: Node3D
var _pod_exit := Vector3.ZERO

func _cull_off(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(i)
		if m is BaseMaterial3D:
			var c := (m as BaseMaterial3D).duplicate()
			c.cull_mode = BaseMaterial3D.CULL_DISABLED
			mi.set_surface_override_material(i, c)


func _pod_part(k: Dictionary, part: String, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if k.has(part):
		mi.mesh = k[part]
	parent.add_child(mi)
	return mi


func _ground_y(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 30.0, at + Vector3.DOWN * 30.0)
	q.collision_mask = LAYER_WORLD
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if hit else 0.0


## Builds the landed pod in the street outside the start room (every peer),
## then plays the sequence (or, skipped, just puts everyone at the hatch).
func _play_pod_intro() -> void:
	var k := Humanoid.kit("res://assets/models/pod.glb")
	var pinfo: Dictionary = info.get("pod", {})
	if pinfo.is_empty():
		hud.show_intro(chapter)
		return
	_pod = pinfo["node"]
	var hatch: MeshInstance3D = pinfo["hatch"]
	_pod_exit = pinfo["exit"]
	var spot := _pod.global_position
	var dir := -_pod.global_transform.basis.z
	var side := Vector3(-dir.z, 0, dir.x)
	var seen: bool = Game.seen_cutscenes.has(Game.chapter_index)
	if seen or Game.cmd.has("skipcutscene") or (DisplayServer.get_name() == "headless" and not Game.cmd.has("forcecutscene")):
		hatch.position = Vector3(0.9, -1.2, -1.6)
		hatch.rotation = Vector3(-1.4, 0.3, 0.2)
		get_tree().create_timer(1.0).timeout.connect(_pod_release)
		hud.show_intro(chapter)
		get_tree().create_timer(4.0).timeout.connect(_start_tutorial)
		return
	Game.seen_cutscenes[Game.chapter_index] = true
	if not Game.seen_cutscenes.has("prologue"):
		Game.seen_cutscenes["prologue"] = true
		await _play_prologue(false)
	_pod_sequence(k, spot, dir, side, hatch)


## Chapter 1 field tips: a small panel in the corner walks through the
## controls, one card every few seconds (the first time only).
const TIPS := [
	["MOVE", "W A S D to move   ·   SHIFT sprint   ·   SPACE jump   ·   C / CTRL crouch"],
	["ARM UP", "Look at a gun and press E to take it   ·   1 2 3 primaries   ·   4 sidearm   ·   5 special"],
	["FIGHT", "LMB fire   ·   RMB aim down sights   ·   R reload   ·   G melee   ·   Z / MMB shove them off you"],
	["SLIDE", "Sprint, then press CROUCH to slide under attacks and through gaps"],
	["SLIDE CANCEL", "Mid-slide: JUMP to slide-jump (keeps and boosts your speed) or tap CROUCH / SHIFT to stand up running"],
	["DOLPHIN DIVE", "Sprint, JUMP, then press CROUCH while still in the air: you launch forward and land in a long belly slide"],
	["PRONE", "Hold CROUCH (not sprinting) to drop flat: less recoil, harder to spot. Release to get up; SPACE springs you up"],
	["CLASS POWER", "F uses your class power (Rocket Boots / Cloak / Repulse); the bar above your stamina shows when it's ready"],
	["HIGH GROUND", "Amber lamps mark ladders up to rooftops and scaffold towers; most towers have ammo on top"],
	["SURVIVE", "H medkit   ·   Q stim   ·   X grenade   ·   K firebomb   ·   B barricade   ·   hold E at a window to board it up"],
	["SEE", "L flashlight   ·   Y infrared   ·   T third person   ·   V inspect your weapon"],
]

func _start_tutorial() -> void:
	if Game.settings.get("tips_done", false) or DisplayServer.get_name() == "headless" or Game.cmd.has("demo"):
		return
	var layer := CanvasLayer.new()
	layer.layer = 6
	layer.add_to_group("hide_in_cinematic")
	add_child(layer)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.03, 0.05, 0.82)
	sb.border_color = Color(0.3, 0.9, 1.0, 0.8)
	sb.border_width_left = 3
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	panel.offset_left = -440
	panel.offset_right = -24
	panel.offset_top = -40
	panel.offset_bottom = 60
	layer.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	var head := Label.new()
	head.add_theme_font_size_override("font_size", 15)
	head.add_theme_color_override("font_color", Color(0.4, 0.95, 1.0))
	box.add_child(head)
	var body := Label.new()
	body.add_theme_font_size_override("font_size", 17)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(390, 0)
	box.add_child(body)
	panel.modulate.a = 0.0
	var tw := create_tween()
	for i in TIPS.size():
		var tip: Array = TIPS[i]
		tw.tween_callback(func():
			head.text = "FIELD TIP  %d/%d  -  %s" % [i + 1, TIPS.size(), tip[0]]
			body.text = tip[1]
			Sfx.play_ui("ui_click", -8.0))
		tw.tween_property(panel, "modulate:a", 1.0, 0.35)
		tw.tween_interval(6.5)
		tw.tween_property(panel, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func():
		layer.queue_free()
		Game.settings["tips_done"] = true
		if Game.has_method("save_settings"):
			Game.save_settings())


## Host: everyone stands at the open hatch; the start-room door opens too.
func _pod_release() -> void:
	if not multiplayer.is_server():
		return
	var n := 0
	for p in get_players():
		var off := Vector3((n % 3 - 1) * 1.1, 0, (n / 3) * 1.1)
		p.teleport_to.rpc_id(p.peer_id, _pod_exit + off)
		n += 1
	if not door_open:
		_open_door.rpc()


func _pod_sequence(k: Dictionary, spot: Vector3, dir: Vector3, side: Vector3, hatch: MeshInstance3D) -> void:
	cinematic = true
	var cam := Camera3D.new()
	cam.far = 4000.0
	cam.fov = 78.0
	add_child(cam)
	cam.current = true
	# Overlay: letterbox, subtitles, black/white flashes, the pod slit, readout.
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var slit := ColorRect.new()
	slit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = POD_SLIT_SHADER
	sm.shader = sh
	slit.material = sm
	slit.visible = false
	layer.add_child(slit)
	var flash := ColorRect.new()
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color = Color(0, 0, 0, 1)
	layer.add_child(flash)
	var readout := Label.new()
	readout.add_theme_font_size_override("font_size", 20)
	readout.add_theme_color_override("font_color", Color(1.0, 0.3, 0.2))
	readout.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	readout.offset_top = -190
	readout.offset_left = -300
	readout.offset_right = 300
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(readout)
	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 22)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	sub.offset_top = -110
	sub.offset_bottom = -30
	sub.offset_left = -520
	sub.offset_right = 520
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(sub)
	var lines: Array = chapter.get("cutscene", []).duplicate()
	lines.append(chapter.get("pod_pilot", ["PILOT", "Pods away!"]))
	var line_at := [0.4, 2.6, 4.2, 6.0] # the briefing is cut off by the hit

	# --- the dropship bay, flying in over the city ---
	var s0 := spot - dir * 260.0 + side * 30.0 + Vector3.UP * 170.0
	var s1 := spot + dir * 40.0 + side * 10.0 + Vector3.UP * 120.0
	var bay := Node3D.new()
	add_child(bay)
	var metal := Mat.flat(Color(0.09, 0.09, 0.1), 0.5, 0.7)
	(metal as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	var panel := Mat.flat(Color(0.16, 0.16, 0.17), 0.4, 0.8)
	(panel as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	var bay_boxes := [[Vector3(0, -0.1, 0), Vector3(3.2, 0.2, 7.0), metal], [Vector3(0, 2.5, 0), Vector3(3.2, 0.2, 7.0), metal],
		[Vector3(-1.6, 1.2, 0), Vector3(0.1, 2.6, 7.0), panel], [Vector3(1.6, 1.2, 0), Vector3(0.1, 2.6, 7.0), panel],
		[Vector3(0, 1.2, 3.5), Vector3(3.2, 2.6, 0.1), metal],
		# front wall around a wide window
		[Vector3(0, 0.25, -3.5), Vector3(3.2, 0.7, 0.1), metal], [Vector3(0, 2.25, -3.5), Vector3(3.2, 0.5, 0.1), metal],
		[Vector3(-1.3, 1.25, -3.5), Vector3(0.6, 1.3, 0.1), metal], [Vector3(1.3, 1.25, -3.5), Vector3(0.6, 1.3, 0.1), metal]]
	for b in bay_boxes:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = b[1]
		mi.mesh = bm
		mi.material_override = b[2]
		mi.position = b[0]
		bay.add_child(mi)
	for z in [-1.8, 0.0, 1.8]: # pods racked along the walls
		for x in [-1.2, 1.2]:
			var rp := _pod_part(k, "Pod_Body", bay)
			rp.position = Vector3(x, 0.0, z)
			rp.scale = Vector3.ONE * 0.75
			rp.rotation.y = -signf(x) * PI / 2.0
	var alarm := OmniLight3D.new()
	alarm.light_color = Color(1.0, 0.1, 0.05)
	alarm.omni_range = 9.0
	alarm.position = Vector3(0, 2.2, 0)
	bay.add_child(alarm)
	var fire_glow := OmniLight3D.new() # the burning engine outside the window
	fire_glow.light_color = Color(1.0, 0.5, 0.15)
	fire_glow.omni_range = 7.0
	fire_glow.position = Vector3(1.4, 0.8, -4.5)
	fire_glow.set_script(preload("res://scripts/fx/flicker.gd"))
	bay.add_child(fire_glow)

	# --- the dropship you see crash, once you are out ---
	var ship := Node3D.new()
	add_child(ship)
	var ship_mi := _pod_part(k, "Dropship_0", ship)
	ship.visible = false
	var trail := GPUParticles3D.new()
	var tpm := ParticleProcessMaterial.new()
	tpm.direction = Vector3(0, 0.3, 1)
	tpm.spread = 25.0
	tpm.initial_velocity_min = 4.0
	tpm.initial_velocity_max = 9.0
	tpm.gravity = Vector3(0, 2.0, 0)
	tpm.scale_min = 2.0
	tpm.scale_max = 5.0
	var tg := Gradient.new()
	tg.set_color(0, Color(3.0, 1.2, 0.3, 1.0))
	tg.set_color(1, Color(0.08, 0.07, 0.07, 0.0))
	var tgt := GradientTexture1D.new()
	tgt.gradient = tg
	tpm.color_ramp = tgt
	trail.process_material = tpm
	trail.amount = 260
	trail.lifetime = 3.0
	trail.local_coords = false
	trail.visibility_aabb = AABB(Vector3(-400, -400, -400), Vector3(800, 800, 800))
	var tq := QuadMesh.new()
	tq.size = Vector2(1.5, 1.5)
	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	tmat.vertex_color_use_as_albedo = true
	tq.material = tmat
	trail.draw_pass_1 = tq
	trail.position = Vector3(3.2, 0.3, 11.0)
	ship.add_child(trail)
	var crash_at := spot + dir * 330.0 - side * 60.0
	crash_at.y = 0.0
	var crash_light := OmniLight3D.new()
	crash_light.light_color = Color(1.0, 0.5, 0.15)
	crash_light.omni_range = 160.0
	crash_light.light_energy = 0.0
	crash_light.position = crash_at + Vector3.UP * 20.0
	add_child(crash_light)

	var alarm_snd := Sfx.make_loop_player("klaxon_loop", -9.0)
	add_child(alarm_snd)
	var rumble := Sfx.make_loop_player("rotor_loop", -10.0) # engines straining
	rumble.pitch_scale = 0.55
	add_child(rumble)
	var wind := Sfx.make_loop_player("wind", -40.0)
	add_child(wind)
	Sfx.play_ui("radio", -6.0)
	var T := 21.0
	var t := 0.0
	var line_i := -1
	var events := {}
	var skip := false
	while t < T:
		var dt := get_process_delta_time()
		t += dt
		if Net.players.size() <= 1 and (Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_ESCAPE)) and t > 0.5:
			skip = true
			break
		# Subtitles.
		var li := -1
		for i in line_at.size():
			if i < lines.size() and t >= float(line_at[i]) and t < 11.5:
				li = i
		if li != line_i:
			line_i = li
			sub.text = ("%s:  %s" % [lines[li][0], lines[li][1]]) if li >= 0 else ""
			if li >= 0:
				Sfx.play_ui("radio", -12.0)
				Sfx.play_voice(String(lines[li][0]), String(lines[li][1])) # the voiceover, over the klaxon
		if t < 8.8:
			# ---- inside the dropship ----
			flash.color.a = maxf(0.0, 1.0 - t * 1.2) if t < 2.0 else flash.color.a * (1.0 - dt * 4.0)
			var f := t / 8.8
			var sp := s0.lerp(s1, f)
			bay.global_position = sp
			bay.look_at(sp + (s1 - s0).normalized(), Vector3.UP)
			var roll := sin(t * 1.3) * 0.08 + (0.0 if t < 5.0 else sin(t * 9.0) * 0.05 + (t - 5.0) * 0.06)
			bay.rotate_object_local(Vector3.FORWARD, roll)
			bay.rotate_object_local(Vector3.RIGHT, -0.12 - maxf(0.0, t - 5.0) * 0.04)
			alarm.light_energy = 3.0 * (0.5 + 0.5 * sin(t * 9.0))
			var shake := 0.01 + (0.05 if t > 5.0 else 0.0) + (0.1 * maxf(0.0, 1.0 - absf(t - 5.0) * 2.0))
			cam.global_transform = bay.global_transform * Transform3D(Basis.from_euler(Vector3(-0.08 + randf_range(-shake, shake), randf_range(-shake, shake), 0)), Vector3(0, 1.45, 2.4))
			if t > 5.0 and not events.has("hit"):
				events["hit"] = true # sudden: a missile-sized blast tears through the port side
				Sfx.play_ui("explosion", 8.0)
				Sfx.play_ui("slam", 6.0)
				get_tree().create_timer(0.15).timeout.connect(func(): Sfx.play_ui("explosion", 4.0))
				get_tree().create_timer(0.4).timeout.connect(func(): Sfx.play_ui("glass", 2.0))
				alarm_snd.volume_db = -4.0
				alarm_snd.pitch_scale = 1.25
				rumble.pitch_scale = 0.4
				flash.color = Color(1.0, 0.6, 0.3, 0.95)
				fire_glow.light_energy = 6.0
				Fx.impact(self, bay.global_transform * Vector3(1.5, 1.6, -2.0), bay.global_transform.basis.x * -1.0)
			if t > 7.6 and not events.has("drop"):
				events["drop"] = true
				Sfx.play_ui("slam", 4.0)
				Sfx.play_ui("pump", 0.0)
		elif t < 15.2:
			# ---- the pod falls; the ship goes down in flames ----
			if not events.has("pod"):
				events["pod"] = true
				bay.queue_free()
				slit.visible = true
				flash.color = Color(0, 0, 0, 1)
				ship.visible = true
				alarm_snd.volume_db = -18.0
				rumble.volume_db = -30.0
			flash.color.a = flash.color.a * (1.0 - dt * 5.0)
			var u := (t - 8.8) / 6.4
			var e := u * u * (3.0 - 2.0 * u) * 0.75 + u * 0.25
			var top := s1 + Vector3.DOWN * 4.0
			var pod_pos := top.lerp(spot + Vector3.UP * 1.6, e)
			wind.volume_db = lerpf(-30.0, -4.0, minf(u * 2.0, 1.0))
			# The ship: on past you, nose down, into the skyline.
			var su := clampf((t - 8.8) / 4.2, 0.0, 1.0)
			var ship_pos := (s1 + dir * 30.0).lerp(crash_at + Vector3.UP * 6.0, su * su)
			if su < 1.0:
				ship.global_position = ship_pos
				ship.look_at(ship_pos + (crash_at - s1).normalized(), Vector3.UP)
				ship.rotate_object_local(Vector3.FORWARD, su * 1.2)
			elif not events.has("crash"):
				events["crash"] = true
				ship_mi.visible = false
				trail.emitting = false
				Fx.explosion(self, crash_at + Vector3.UP * 3.0)
				Sfx.play_ui("explosion", 6.0)
				get_tree().create_timer(0.8).timeout.connect(func(): Sfx.play_ui("thunder", 2.0))
				crash_light.light_energy = 40.0
				flash.color = Color(1.0, 0.7, 0.4, 0.5)
			if events.has("crash"):
				crash_light.light_energy = lerpf(crash_light.light_energy, 9.0 + randf() * 3.0, dt * 2.0)
			var look := ship.global_position if su < 1.0 else crash_at + Vector3.UP * 10.0
			look = look.lerp(spot, clampf((t - 13.2) / 1.6, 0.0, 1.0))
			var shake2 := 0.004 + 0.02 * u
			cam.global_position = pod_pos + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake2 * 4.0
			cam.look_at(look, Vector3.UP)
			sm.set_shader_parameter("alt", 1.0 - e)
			readout.text = "DROP POD 04   ALT %04d M   %s" % [int(maxf(0.0, pod_pos.y - spot.y)), "BRACE" if u > 0.8 else "DESCENT"]
		else:
			# ---- impact, the hatch blows, out you go ----
			if not events.has("impact"):
				events["impact"] = true
				Sfx.play_ui("slam", 6.0)
				Sfx.play_ui("explosion", -2.0)
				flash.color = Color(0, 0, 0, 1)
				slit.visible = false
				wind.volume_db = -80.0
				readout.text = "IMPACT   -   POD INTEGRITY 31%"
				sub.text = ""
			var inside := _pod.global_transform * Vector3(0, 1.55, 0.15)
			var out := _pod_exit + Vector3.UP * 1.6
			if t < 16.6:
				flash.color.a = 1.0 if t < 15.9 else maxf(0.0, 1.0 - (t - 15.9) * 1.2)
				cam.global_position = inside
				cam.look_at(_pod.global_transform * Vector3(0, 1.4, -2.0), Vector3.UP)
				if t > 16.0 and not events.has("breath"):
					events["breath"] = true
					Sfx.play_ui("breath", -4.0)
			else:
				if not events.has("hatch"):
					events["hatch"] = true
					readout.text = ""
					Sfx.play_ui("explosion", 0.0)
					Sfx.play_ui("slam", 2.0)
					flash.color = Color(1, 1, 1, 0.6)
					var ht := create_tween()
					ht.tween_property(hatch, "position", Vector3(0.9, -1.2, -1.6), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
					ht.parallel().tween_property(hatch, "rotation", Vector3(-1.4, 0.3, 0.2), 0.5)
					Fx.impact(self, _pod.global_transform * Vector3(0, 1.3, -1.0), dir)
				flash.color.a = flash.color.a * (1.0 - dt * 4.0)
				var w := clampf((t - 17.6) / 2.4, 0.0, 1.0)
				w = w * w * (3.0 - 2.0 * w)
				cam.global_position = inside.lerp(out, w) + Vector3(0, sin(w * PI * 2.0) * 0.03, 0)
				var look2 := (_pod.global_transform * Vector3(0, 1.4, -4.0)).lerp(out + dir * 6.0 + side * sin(t * 0.8) * 1.5, w)
				cam.look_at(look2, Vector3.UP)
		await get_tree().process_frame
	# Done (or skipped): tidy up, hand control back at the hatch.
	if is_instance_valid(bay):
		bay.queue_free()
	ship.queue_free()
	alarm_snd.queue_free()
	rumble.queue_free()
	wind.queue_free()
	Sfx.stop_voice()
	hatch.position = Vector3(0.9, -1.2, -1.6)
	hatch.rotation = Vector3(-1.4, 0.3, 0.2)
	if crash_light.light_energy < 1.0:
		crash_light.light_energy = 9.0 # the wreck burns on the skyline
	# Put everyone at the hatch first and let that land, THEN switch to their
	# own camera: switching first showed the spawn spot for a moment.
	_pod_release()
	for i in 3:
		await get_tree().physics_frame
	if local_player and is_instance_valid(local_player) and local_player.camera:
		local_player.camera.current = true
	if Game.cmd.has("forcecutscene") and local_player:
		print("[podtest] handover: player %.1f m from the hatch, layer alive %s" % [local_player.global_position.distance_to(_pod_exit), is_instance_valid(layer)])
	await get_tree().process_frame
	layer.queue_free()
	cam.queue_free()
	cinematic = false
	hud.show_intro(chapter, true) # just the title: the lines were just spoken
	hud.set_objective(objective)
	get_tree().create_timer(1.2).timeout.connect(func(): if local_player and is_instance_valid(local_player): local_player.bark("start"))
	_start_tutorial()


@rpc("authority", "call_local", "reliable")
func _boss_intro(event_index: int, pos: Vector3) -> void:
	if local_player and is_instance_valid(local_player):
		local_player.bark("boss")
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
	# No cutscene: it just arrives. A name on screen and the roar.
	shots.clear()
	hud.show_center(String(stats["name"]).to_upper(), 3.0)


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
	cutscene.play(shots, chapter.get("boat_cutscene", Campaign.ENDING_CUTSCENE), "", "", func():
		if multiplayer.is_server():
			_complete())


## The chapter's closing scene in the shelter, after the beacon is lit: the
## camera drifts through the safe room over the squad while the radio (and
## whatever the survivors find in there) tells the next part of the story.
## Lines come from the chapter's "outro". The host ends the chapter when it's
## over; every peer plays the same length, so they finish together.
@rpc("authority", "call_local", "reliable")
func _play_outro() -> void:
	if chapter.get("warp", false):
		_play_warp()
		return
	if chapter.get("cracker_outro", false):
		var headless_c := DisplayServer.get_name() == "headless" and not Game.cmd.has("forcecutscene")
		if headless_c or Game.cmd.has("skipcutscene"):
			print("[Level] chapter outro (planet cracker, skipped)")
			if multiplayer.is_server():
				_complete()
		else:
			_play_cracker()
		return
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
	cutscene.no_skip = true # the way on to the next chapter always plays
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
		if Game.checkpoint == "cave" and info.has("checkpoint_spawns"):
			var cps: Array = info["checkpoint_spawns"]
			pos = cps[i % cps.size()]
			yaw = PI
		elif start_at >= 0.0:
			var d := Builder.dir_at(path, start_at)
			pos = Builder.point_at(path, start_at) + Vector3(-d.z, 0, d.x) * (i - 1.5) + Vector3.UP * 0.2
			yaw = atan2(-d.x, -d.z)
			if truck: # escort chapter test: start on the truck bed
				# (computed, not read back: an AnimatableBody's new transform only applies on the next physics step)
				pos = truck.transform_at(truck.dist) * Vector3(-0.6 + 0.4 * (i % 4), TruckScript.BED_HEIGHT + 0.3, 0.6 + 0.5 * (i / 4))
		if heli and Game.cmd.has("heliplay"): # helicopter playtest: start in the helicopter, player 1 at the stick
			pos = heli.seat(i) if i > 0 else heli.pilot_seat() + Vector3.UP * 0.3
			yaw = heli.current_yaw()
		if pvp:
			var sp: Array = pvp_match.pick_spawn(i)
			pos = sp[0]
			yaw = sp[1]
		if Game.cmd.has("debug"):
			print("[Debug] spawn %d at %s" % [id, pos])
		player_spawner.spawn({"peer": id, "name": Net.player_name(id), "look": int(Net.players[id]["index"]), "armor": Net.players[id].get("armor", {}),
			"pos": pos, "yaw": yaw})
	if not pvp:
		_place_screamers()
		_populate_office()
	if heli and Game.cmd.has("heliplay") and multiplayer.is_server():
		get_tree().create_timer(0.5).timeout.connect(func(): heli.request_pilot(ids[0]))
	if Game.cmd.has("autodoor") or start_at >= 0.0 or Game.cmd.has("heliplay"): # dev/test flag: open the shelter door automatically
		get_tree().create_timer(2.0).timeout.connect(func(): request_interact("Door"))
	if Game.cmd.has("dmgtest"): # dev: log player health and the difficulty every 2 s
		var t := Timer.new()
		t.wait_time = 2.0
		t.autostart = true
		add_child(t)
		t.timeout.connect(func():
			for p in get_players():
				var near := INF
				var st := ""
				for z in get_tree().get_nodes_in_group("zombies"):
					var dz: float = (z as Node3D).global_position.distance_to(p.global_position)
					if dz < near:
						near = dz
						st = "state %s cd %.2f climb %s vel %s dy %.2f anim %s" % [z.get("state"), float(z.get("attack_cd")), z.get("_climb"), (z as CharacterBody3D).velocity.round(), (z as Node3D).global_position.y - p.global_position.y, z.get("anim_speed")]
				print("[Test] diff %d  hp %.0f  cine %s  pos %s  nearest %.1f m (%s)" % [Game.difficulty, p.health, cinematic, p.global_position.round(), near, st]))
		get_tree().create_timer(6.0).timeout.connect(func():
			var pl: Array = get_players()
			if pl.is_empty():
				return
			var p0: Node3D = pl[0]
			for k in 3:
				spawn_zombie("husk", p0.global_position + Vector3(2.0 * cos(k * 2.1), 0.2, 2.0 * sin(k * 2.1)), true))
	if Game.cmd.has("icetest") and info.has("ice_seal"): # dev/test: break the ice seal, then report the Listeners
		get_tree().create_timer(5.0).timeout.connect(func():
			for p in get_players():
				p.global_position = info["interactables"]["IceSealUse"].global_position + Vector3(0, 0.2, 1.5)
			request_interact("IceSealUse")
			get_tree().create_timer(6.0).timeout.connect(func():
				var n := 0
				for z in get_tree().get_nodes_in_group("zombies"):
					if z.zombie_type == "listener":
						n += 1
						print("[Test] listener at %s state %d" % [z.global_position.round(), z.state])
				print("[Test] listeners %d checkpoint '%s'" % [n, Game.checkpoint])))
	if Game.cmd.has("testhorde"): # dev/test flag: send a horde right away
		get_tree().create_timer(6.0).timeout.connect(func(): director.start_horde(15))
	if Game.cmd.has("endtest"): # dev/test flag: into the end zone, light the beacon, fight the final stand
		get_tree().create_timer(5.0).timeout.connect(func():
			var ez: AABB = info["end_zone"]
			for p in get_players():
				p.global_position = ez.get_center() + Vector3(0, -ez.size.y * 0.5 + 1.2, 0)
			if info.has("intel"):
				request_interact("Intel")
			get_tree().create_timer(1.0).timeout.connect(func(): request_interact("Beacon")))
	if Game.cmd.has("wondertest") and info.has("wonder_case"): # dev/test flag: stand at the wonder case, report the prompt, open it
		get_tree().create_timer(4.0).timeout.connect(func():
			var wc: Vector3 = info["wonder_case"]
			var fwd := Builder.dir_at(path, Builder.progress_of(path, wc))
			local_player.global_position = wc - fwd * 2.0
			local_player.rotation.y = atan2(fwd.x, fwd.z) + PI
			local_player.head.rotation.x = -0.5
			get_tree().create_timer(1.5).timeout.connect(func():
				var t = local_player.interact_target
				print("[Test] wonder case target: ", t.name if t and is_instance_valid(t) else "none")
				request_interact("WonderCase")))
	if Game.cmd.has("demo") and multiplayer.is_server(): # dev: README captures, a pack of infected comes at you every few seconds
		_demo_packs()
	if Game.cmd.has("wonderfire"): # dev/test flag: --wonderfire=blackhole|control|freeze fires it at the nearest infected and reports
		get_tree().create_timer(8.0).timeout.connect(func():
			var d0 := Builder.progress_of(path, local_player.global_position)
			for i in 10:
				var sp := Builder.point_at(path, d0 + 10.0 + (i % 3) * 2.0) + Vector3(randf_range(-3, 3), 0.3, randf_range(-3, 3))
				spawn_zombie("husk", sp, false))
		get_tree().create_timer(11.0).timeout.connect(func():
			var kind := String(Game.cmd["wonderfire"])
			var nz = nearest_zombie(local_player.global_position)
			if nz == null:
				print("[Test] no infected to shoot")
				return
			var from: Vector3 = local_player.camera.global_position
			var before := 0
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead():
					before += 1
			print("[Test] firing %s at %.1f m, %d infected alive" % [kind, from.distance_to(nz.global_position), before])
			request_wonder(kind, from, (nz.global_position + Vector3.UP - from).normalized())
			for t in [1.0, 4.0, 9.0]:
				get_tree().create_timer(t).timeout.connect(func():
					var c := {0: 0, 1: 0, 2: 0, 3: 0, 4: 0}
					var alive := 0
					for z in get_tree().get_nodes_in_group("zombies"):
						if not z.is_dead():
							alive += 1
							c[z.status] = c.get(z.status, 0) + 1
					print("[Test] +%.0fs: %d alive  frozen %d  charmed %d  pulled %d  brawling %d" % [t, alive, c[1], c[2], c[3], c[4]])))
	if Game.cmd.has("tp"): # dev/test flag: --tp=x,y,z,yaw_degrees,pitch_degrees puts player 1 there (for screenshots)
		get_tree().create_timer(4.0).timeout.connect(func():
			var v := String(Game.cmd["tp"]).split(",")
			if local_player and v.size() >= 3:
				local_player.global_position = Vector3(float(v[0]), float(v[1]), float(v[2]))
				if v.size() >= 4:
					local_player.rotation.y = deg_to_rad(float(v[3]))
				if v.size() >= 5:
					local_player.head.rotation.x = deg_to_rad(float(v[4]))
				local_player.velocity = Vector3.ZERO)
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
	if _final_stand and not extra.has("final"):
		return # the final stand is one fixed horde: nothing else spawns once the beacon is lit
	extra.erase("final")
	var now := bool(extra.get("now", false))
	extra.erase("now")
	_zombie_id += 1 # the id (and node name Z<id>) is fixed now, even if it spawns a frame or two later
	var data := {"type": type, "pos": pos, "aggro": aggro, "seed": randi(), "id": _zombie_id}
	data.merge(extra)
	# Staggered: at most SPAWNS_PER_FRAME new enemies a physics frame; a burst
	# (an office floor, a swarm, a final stand) queues and drains over the
	# next frames instead of building 10-40 bodies in one.
	var f := Engine.get_physics_frames()
	if f != _spawn_frame:
		_spawn_frame = f
		_spawned_now = 0
	if not now and (_spawned_now >= SPAWNS_PER_FRAME or not _spawn_queue.is_empty()):
		_spawn_queue.append(data)
		return
	_spawned_now += 1
	zombie_spawner.spawn(data)


const SPAWNS_PER_FRAME := 2
var _spawn_queue: Array = []
var _spawn_frame := -1
var _spawned_now := 0


func _drain_spawn_queue() -> void:
	if _spawn_queue.is_empty() or not multiplayer.is_server():
		return
	var f := Engine.get_physics_frames()
	if f != _spawn_frame:
		_spawn_frame = f
		_spawned_now = 0
	while not _spawn_queue.is_empty() and _spawned_now < SPAWNS_PER_FRAME:
		_spawned_now += 1
		zombie_spawner.spawn(_spawn_queue.pop_front())


## A spawn still waiting in the queue (counts as alive for anyone tracking it).
func zombie_pending(node_name: String) -> bool:
	for d in _spawn_queue:
		if "Z%d" % int(d["id"]) == node_name:
			return true
	return false


## Host: the Halvorsen office is already occupied - infected standing among
## the cubicles on every floor, waiting for you to come up the stairs.
func _populate_office() -> void:
	if not multiplayer.is_server() or not chapter.get("office_floors", false):
		return
	var pts: Array = info.get("office_spawns", [])
	pts.shuffle()
	var n := int(round(10 * Game.difficulty_value("horde")))
	for i in mini(n, pts.size()):
		var t: String = "husk" if randf() < 0.75 else ["runner", "leaper", "berserker"].pick_random()
		spawn_zombie(t, pts[i], false, {"yaw": randf() * TAU})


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
## board, and you arrive on Mercy General without a welcoming party.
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
		if p.dead or is_safe(p.global_position) or p.get("ice_climbing"):
			continue # (nobody goes after you on the ice face)
		var d := pos.distance_squared_to(p.global_position)
		if p.get("cloaked"):
			continue # a cloaked Wraith: the infected can't see it at all
		if d < best_d:
			best_d = d
			best = p
	return best


## Host: the Arc Blade's slash-wave. Hits every infected (and PvP player) in
## a lane along `dir`, out to the first wall; the visual flies on every screen.
@rpc("any_peer", "call_local", "reliable")
func request_arc_wave(origin: Vector3, dir: Vector3, dmg: float, reach: float, width: float, shooter: int) -> void:
	if not multiplayer.is_server():
		return
	dir = dir.normalized()
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * reach, LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		reach = origin.distance_to(hit["position"])
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var c: Vector3 = z.global_position + Vector3.UP * 1.0 * z.size_scale()
		var t := (c - origin).dot(dir)
		if t < 0.0 or t > reach:
			continue
		if (origin + dir * t).distance_to(c) < width * (1.4 if z.is_boss else 1.0):
			var flat := Vector3(dir.x, 0.0, dir.z).normalized()
			if randf() < 0.6:
				z.server_saw(dmg, flat, shooter) # kills come apart
				z.server_knock(flat, 6.0, 0.0, shooter)
			else:
				z.server_knock(flat, 8.0, dmg, shooter)
	if pvp and pvp_match:
		for p in get_players():
			if p.dead or p.peer_id == shooter:
				continue
			var c2: Vector3 = p.global_position + Vector3.UP
			var t2 := (c2 - origin).dot(dir)
			if t2 > 0.0 and t2 < reach and (origin + dir * t2).distance_to(c2) < width:
				pvp_match.request_damage(p.peer_id, dmg * 0.45, false, "arcblade")
	_arc_wave_fx.rpc(origin, dir, reach)


@rpc("authority", "call_local", "unreliable")
func _arc_wave_fx(origin: Vector3, dir: Vector3, reach: float) -> void:
	var wave := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.0
	tm.outer_radius = 1.12
	tm.rings = 24
	wave.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.65, 0.2, 0.9)
	wave.material_override = m
	wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx_root.add_child(wave)
	# A thin, upright crescent facing along the throw.
	wave.global_position = origin
	wave.look_at(origin + dir, Vector3.UP)
	wave.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	wave.scale = Vector3(0.9, 0.15, 0.35)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.2)
	l.light_energy = 3.0
	l.omni_range = 5.0
	wave.add_child(l)
	var t := reach / 30.0
	var tw := wave.create_tween()
	tw.set_parallel(true)
	tw.tween_property(wave, "global_position", origin + dir * reach, t)
	tw.tween_property(wave, "scale", Vector3(1.6, 0.15, 0.5), t)
	tw.tween_property(m, "albedo_color:a", 0.0, t).set_delay(t * 0.6)
	tw.chain().tween_callback(wave.queue_free)
	Sfx.play_3d("sword_swing", origin, 2.0, 0.1, 40.0)


## Everyone: the visual for a class ability (dash flames, cloak shimmer, the
## Warden's shockwave ring).
@rpc("any_peer", "call_local", "unreliable")
func ability_fx(kind: String, pos: Vector3, dir: Vector3) -> void:
	if kind.begins_with("slash"):
		_slash_fx(int(kind.substr(5)), pos, dir)
		return
	match kind:
		"melee_hit", "melee_heavy":
			_melee_hit_fx(pos, dir, kind == "melee_heavy")
		"storm":
			_storm_fx(pos)
		"dash":
			Fx.burst(fx_root, pos + Vector3.UP * 0.2 - dir * 0.4, Color(1.0, 0.5, 0.1), 40)
			Sfx.play_3d("rocket_fire", pos, -4.0, 0.1, 40.0)
			# Launch: a ring of fire kicked off the ground and speed lines.
			var crown := _fx_mesh("FX_Shock_Crown", Color(1.0, 0.5, 0.15), 0.9)
			if crown:
				crown.position = pos + Vector3.UP * 0.05
				crown.scale = Vector3(0.4, 0.3, 0.4)
				var ct := crown.create_tween().set_parallel(true)
				ct.tween_property(crown, "scale", Vector3(3.2, 0.05, 3.2), 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
				ct.tween_property(crown.material_override, "albedo_color:a", 0.0, 0.35)
				ct.chain().tween_callback(crown.queue_free)
			for k in 8:
				var st := _fx_mesh("FX_Streak", Color(1.0, 0.75, 0.4), 0.8)
				if st == null:
					break
				var side := Vector3(-dir.z, 0, dir.x)
				st.position = pos + Vector3.UP * randf_range(0.3, 1.7) + side * randf_range(-0.6, 0.6)
				st.look_at(st.position - dir, Vector3.UP) # tails stream back along the dash
				st.scale = Vector3(1, 1, randf_range(1.5, 3.0))
				var stw := st.create_tween().set_parallel(true)
				stw.tween_property(st, "scale:z", 0.1, 0.4)
				stw.tween_property(st.material_override, "albedo_color:a", 0.0, 0.4)
				stw.chain().tween_callback(st.queue_free)
		"boost": # boot-rocket exhaust: two flame plumes from the heels
			for side in [-0.15, 0.15]:
				var off: Vector3 = Vector3(-dir.z, 0, dir.x) * float(side)
				Fx.burst(fx_root, pos + off + Vector3.UP * 0.15 - dir * 0.3, Color(1.0, 0.55, 0.15), 3)
				var pl := _fx_mesh("FX_Plume", Color(1.0, 0.55, 0.15), 0.85)
				if pl:
					pl.position = pos + off + Vector3.UP * 0.12
					pl.look_at(pl.position + (Vector3.DOWN * 0.6 - dir).normalized(), Vector3.UP) # flame trails down and back
					pl.scale = Vector3.ONE * randf_range(1.0, 1.4)
					var pt := pl.create_tween().set_parallel(true)
					pt.tween_property(pl, "scale", Vector3(0.6, 0.6, 1.6), 0.16)
					pt.tween_property(pl.material_override, "albedo_color:a", 0.0, 0.16)
					pt.chain().tween_callback(pl.queue_free)
		"cloak":
			Fx.burst(fx_root, pos + Vector3.UP * 1.0, Color(0.6, 0.5, 1.0), 30)
			# Active camo: a lattice of hex panels sweeps up over the body,
			# flares, then lets go and fades as you vanish.
			var shell := _fx_mesh("FX_Hex_Shell", Color(0.65, 0.55, 1.0), 0.85)
			if shell:
				shell.position = pos
				shell.scale = Vector3(1.0, 0.02, 1.0)
				var sh := shell.create_tween()
				sh.tween_property(shell, "scale", Vector3.ONE, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				sh.parallel().tween_property(shell, "rotation:y", 0.8, 0.9)
				sh.tween_property(shell, "scale", Vector3(1.25, 1.05, 1.25), 0.55)
				sh.parallel().tween_property(shell.material_override, "albedo_color:a", 0.0, 0.55)
				sh.tween_callback(shell.queue_free)
			var rip := _fx_mesh("FX_Rune_Ring", Color(0.6, 0.5, 1.0), 0.6)
			if rip:
				rip.position = pos + Vector3.UP * 0.04
				rip.scale = Vector3.ONE * 0.3
				var rt2 := rip.create_tween().set_parallel(true)
				rt2.tween_property(rip, "scale", Vector3.ONE * 2.2, 0.5)
				rt2.tween_property(rip.material_override, "albedo_color:a", 0.0, 0.5)
				rt2.chain().tween_callback(rip.queue_free)
		"charge": # crackling motes drawn into the Warden's chest
			Fx.burst(fx_root, pos + Vector3.UP * 1.3, Color(0.4, 0.95, 1.0), 24)
			# Glyph rings light up under the Warden's feet, spinning faster.
			for k in 2:
				var rr := _fx_mesh("FX_Rune_Ring", Color(0.35, 0.9, 1.0), 0.05)
				if rr == null:
					break
				rr.position = pos + Vector3.UP * (0.04 + k * 0.02)
				rr.scale = Vector3.ONE * (1.6 if k == 0 else 0.9)
				var rw := rr.create_tween().set_parallel(true)
				rw.tween_property(rr.material_override, "albedo_color:a", 0.9, 0.9)
				rw.tween_property(rr, "rotation:y", (TAU if k == 0 else -TAU) * 1.2, 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				rw.tween_property(rr, "scale", Vector3.ONE * (0.9 if k == 0 else 0.5), 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				rw.chain().tween_callback(rr.queue_free)
			var l := OmniLight3D.new()
			l.light_color = Color(0.4, 0.9, 1.0)
			l.light_energy = 0.5
			l.omni_range = 6.0
			l.position = pos + Vector3.UP * 1.3
			fx_root.add_child(l)
			var lt := l.create_tween()
			lt.tween_property(l, "light_energy", 6.0, 1.0)
			lt.tween_callback(l.queue_free)
		"repulse": # a sphere of lightning bursting out of the chest core
			var cr := _fx_mesh("FX_Shock_Crown", Color(0.4, 0.95, 1.0), 1.0)
			if cr:
				cr.position = Vector3(pos.x, pos.y - 1.25, pos.z)
				cr.scale = Vector3(0.6, 0.2, 0.6)
				var crt := cr.create_tween()
				crt.tween_property(cr, "scale", Vector3(5.0, 1.8, 5.0), 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
				crt.tween_property(cr, "scale", Vector3(7.5, 0.1, 7.5), 0.35)
				crt.parallel().tween_property(cr.material_override, "albedo_color:a", 0.0, 0.35)
				crt.tween_callback(cr.queue_free)
			var sphere := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 1.0
			sm.height = 2.0
			sm.radial_segments = 32
			sm.rings = 16
			sphere.mesh = sm
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.albedo_color = Color(0.35, 0.85, 1.0, 0.55)
			m.rim_enabled = true
			m.rim = 1.0
			sphere.material_override = m
			sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sphere.position = pos
			sphere.scale = Vector3.ONE * 0.2
			fx_root.add_child(sphere)
			var tw := sphere.create_tween()
			tw.set_parallel(true)
			tw.tween_property(sphere, "scale", Vector3.ONE * 7.5, 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			tw.tween_property(m, "albedo_color:a", 0.0, 0.6).set_delay(0.15)
			tw.chain().tween_callback(sphere.queue_free)
			# Lightning arcs: jagged bolts flung out in every direction.
			var bolt_m := Mat.emissive(Color(0.7, 0.95, 1.0), 8.0)
			for k in 14:
				var d := Vector3(randf_range(-1, 1), randf_range(-0.4, 0.8), randf_range(-1, 1)).normalized()
				var prev := pos
				for seg in 4:
					var nxt := pos + d * (seg + 1) * 1.7 + Vector3(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4), randf_range(-0.4, 0.4))
					var bolt := MeshInstance3D.new()
					var bm := BoxMesh.new()
					var seg_len := prev.distance_to(nxt)
					bm.size = Vector3(0.05, 0.05, seg_len)
					bolt.mesh = bm
					bolt.material_override = bolt_m
					fx_root.add_child(bolt)
					bolt.global_position = (prev + nxt) * 0.5
					if seg_len > 0.01:
						bolt.look_at(nxt, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT)
					get_tree().create_timer(0.18 + randf() * 0.15).timeout.connect(bolt.queue_free)
					prev = nxt
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.9
			tm.outer_radius = 1.0
			ring.mesh = tm
			ring.material_override = m
			ring.position = Vector3(pos.x, pos.y - 1.2, pos.z)
			fx_root.add_child(ring)
			var rt := ring.create_tween()
			rt.tween_property(ring, "scale", Vector3(8.0, 1.0, 8.0), 0.4)
			rt.tween_callback(ring.queue_free)
			var fl := OmniLight3D.new()
			fl.light_color = Color(0.5, 0.9, 1.0)
			fl.light_energy = 10.0
			fl.omni_range = 14.0
			fl.position = pos
			fx_root.add_child(fl)
			var ft := fl.create_tween()
			ft.tween_property(fl, "light_energy", 0.0, 0.5)
			ft.tween_callback(fl.queue_free)
			Fx.burst(fx_root, pos, Color(0.4, 0.95, 1.0), 60)
			Sfx.play_3d("slam", pos, 2.0, 0.1, 50.0)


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
## Every candidate is snapped onto the navmesh and must have a walkable path
## to a survivor that is not much longer than the straight line, so infected
## never appear at the bottom of a crevasse, under a cliff the team is on top
## of, inside a wall or on a different office floor with no way up.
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
	var tries := 0
	for p in candidates:
		if tries >= 8:
			break
		tries += 1
		var q = _valid_spawn(p, max_d, true)
		if q != null:
			return q
	# Nothing on the street list works (the team is up a cliff, on an office
	# floor, in a cave...): sample the navmesh in a ring around a survivor.
	if heli_active:
		return null
	var alive: Array = []
	for pl in get_players():
		if not pl.dead:
			alive.append(pl)
	if alive.is_empty():
		return null
	for i in 14:
		var pl: Node3D = alive.pick_random()
		var ang := randf() * TAU
		var r := randf_range(min_d, minf(max_d, min_d + 22.0))
		var want := pl.global_position + Vector3(cos(ang) * r, 0.0, sin(ang) * r)
		if ahead and Builder.progress_of(path, want) < front - 5.0 and i < 8:
			continue
		var q = _valid_spawn(want, max_d, false)
		if q != null:
			return q
	return null


## Host: snap a wanted spawn spot onto the navmesh and check it is a fair place
## for an infected to appear: really walkable (close to where we asked), not
## in sight of anyone, and connected by a sensible path to a survivor.
func _valid_spawn(want: Vector3, max_d: float, from_list: bool, behind_ok: bool = false, open_ok: bool = false):
	var map := get_world_3d().navigation_map
	if not _nav_baked or NavigationServer3D.map_get_iteration_id(map) == 0:
		return want + Vector3(randf_range(-1, 1), 0.05, randf_range(-1, 1)) if from_list else null
	var snap := NavigationServer3D.map_get_closest_point(map, want)
	var flat := Vector2(snap.x - want.x, snap.z - want.z).length()
	if flat > 2.0:
		return null # the spot is inside something, or over a drop
	if from_list and absf(snap.y - want.y) > 3.0:
		return null # e.g. the bottom of the crevasse
	var pl = nearest_player(snap)
	if pl == null:
		return null
	var ppos: Vector3 = pl.global_position
	var straight := snap.distance_to(ppos)
	if straight > max_d + 10.0 or absf(snap.y - ppos.y) > 9.0 and not heli_active:
		return null
	if not heli_active:
		for other in get_players():
			if other.dead:
				continue
			var od: float = other.global_position.distance_to(snap)
			if od < 6.0:
				return null
			if not open_ok and od < 35.0 and has_line_of_sight(other.global_position + Vector3.UP * 1.6, snap + Vector3.UP * 1.5):
				# Flank spawns may be in the open as long as they're behind
				# where that survivor is looking.
				if not behind_ok or _facing_dot(other, snap) > -0.25:
					return null
		var target := NavigationServer3D.map_get_closest_point(map, ppos)
		var route := NavigationServer3D.map_get_path(map, snap, target, true)
		if route.is_empty() or (route[route.size() - 1] as Vector3).distance_to(target) > 2.5:
			return null # no way to reach the team from here
		var length := 0.0
		for k in route.size() - 1:
			length += route[k].distance_to(route[k + 1])
		if length > maxf(straight * 2.2, straight + 25.0):
			return null # technically connected, but via a huge detour
	return snap + Vector3(randf_range(-0.4, 0.4), 0.1, randf_range(-0.4, 0.4))


## Holdouts ("kill them all before you move on"): a spot 14-32 m from the
## team, on the same level as them and with a short, real path in, so the
## wave comes at you across ground you can shoot over, instead of trickling
## in from somewhere unreachable. They may appear in plain sight.
func spawn_point_fight(min_d: float = 14.0, max_d: float = 32.0):
	var alive: Array = []
	var centre := Vector3.ZERO
	for pl in get_players():
		if not pl.dead:
			alive.append(pl)
			centre += pl.global_position
	if alive.is_empty():
		return null
	centre /= float(alive.size())
	for i in 16:
		var ang := randf() * TAU
		var r := randf_range(min_d, max_d)
		var want := centre + Vector3(cos(ang) * r, 0.0, sin(ang) * r)
		var q = _valid_spawn(want, max_d + 8.0, false, false, true)
		if q != null and absf((q as Vector3).y - centre.y) < 4.0:
			return q
	return spawn_point_for_director(min_d, max_d + 10.0)


var _straggler_t := 0.0

## Holdouts: the last few of a wave must not get lost. Every 2 s, any that
## are far off or haven't moved in 6 s are moved to a fair spot near the
## team, and (when 6 or fewer remain) all of them are shown on the radar and
## through walls (see zombie.gd: reveal()).
func _herd_stragglers(delta: float) -> void:
	_straggler_t -= delta
	if _straggler_t > 0.0:
		return
	_straggler_t = 2.0
	var left: Array = []
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead():
			left.append(z)
	for z in left:
		var last: Vector3 = z.get_meta("hold_last", z.global_position)
		var still: float = z.get_meta("hold_still", 0.0)
		still = still + 2.0 if last.distance_to(z.global_position) < 1.0 else 0.0
		z.set_meta("hold_last", z.global_position)
		z.set_meta("hold_still", still)
		var far := distance_to_nearest_player(z.global_position) > 42.0
		if (far or still >= 6.0) and not z.is_boss and not z.get("_climb"):
			var p = spawn_point_fight(12.0, 24.0)
			if p != null:
				z.global_position = p
				z.velocity = Vector3.ZERO
				z.set_meta("hold_still", 0.0)
	if left.size() <= 6 and director._horde_queue == 0:
		_reveal_stragglers.rpc()


@rpc("authority", "call_local", "unreliable")
func _reveal_stragglers() -> void:
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and z.has_method("reveal"):
			z.reveal(2.5)


## How directly a survivor is looking at a point: 1 = dead ahead, -1 = behind.
func _facing_dot(pl: Node3D, at: Vector3) -> float:
	var cam: Camera3D = pl.get("camera")
	var fwd: Vector3 = -(cam.global_transform.basis.z if cam else pl.global_transform.basis.z)
	fwd.y = 0.0
	var to := at - pl.global_position
	to.y = 0.0
	if fwd.length() < 0.01 or to.length() < 0.01:
		return 0.0
	return fwd.normalized().dot(to.normalized())


## Host: a spawn point BEHIND a survivor (outside their view cone), for the
## flanking share of hordes on the harder difficulties.
func spawn_point_behind(min_d: float, max_d: float):
	var alive: Array = []
	for pl in get_players():
		if not pl.dead and not pl.downed:
			alive.append(pl)
	if alive.is_empty() or heli_active:
		return null
	for i in 12:
		var pl: Node3D = alive.pick_random()
		var cam: Camera3D = pl.get("camera")
		var fwd: Vector3 = -(cam.global_transform.basis.z if cam else pl.global_transform.basis.z)
		fwd.y = 0.0
		if fwd.length() < 0.01:
			continue
		var back := -fwd.normalized()
		var ang := randf_range(-0.95, 0.95) # within about 55 degrees of straight behind
		var dir := back.rotated(Vector3.UP, ang)
		var want := pl.global_position + dir * randf_range(min_d, minf(max_d, min_d + 14.0))
		var q = _valid_spawn(want, max_d, false, true)
		if q != null:
			return q
	return null


## Host: during a horde in the Halvorsen office, a climb spot below a smashed
## window on the floor a survivor is on: {pos, xf, h}. Empty if nobody's up
## there (or this isn't the office).
func office_climb_spot() -> Dictionary:
	if not info.has("office_windows") or not info.has("office_box"):
		return {}
	var box: AABB = info["office_box"]
	var floors := []
	for pl in get_players():
		if pl.dead or not box.grow(0.5).has_point(pl.global_position):
			continue
		var fl := int(floor((pl.global_position.y - box.position.y - 0.4) / 4.0))
		if fl >= 1:
			floors.append(fl)
	if floors.is_empty():
		return {}
	var want: int = floors.pick_random()
	var wins: Array = info["office_windows"].filter(func(w): return int(w["floor"]) == want)
	if wins.is_empty():
		return {}
	var w: Dictionary = wins.pick_random()
	var xf: Transform3D = w["xf"]
	return {"pos": xf * Vector3(randf_range(-1.5, 1.5), 0.15, randf_range(2.6, 3.6)), "xf": xf, "h": float(w["h"]),
		"win": (info["office_windows"] as Array).find(w)}


# ---------------------------------------------------------------- window boards (office)
## Each office window can be boarded up from inside (hold E). Boards have HP;
## infected that climb up to a boarded window hang on the sill clawing at it
## until it breaks. Host-authoritative; everyone sees the planks.
const WINDOW_BOARD_HP := 260.0
var window_boards := {} # window index -> hp (host)
var _board_nodes := {} # window index -> Node3D with planks (everyone)


func window_board_hp(win: int) -> float:
	return float(window_boards.get(win, 0.0))


func server_damage_window(win: int, amount: float) -> void:
	var hp := window_board_hp(win)
	if hp <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	window_boards[win] = hp
	_window_boards.rpc(win, hp)


@rpc("authority", "call_local", "reliable")
func _window_boards(win: int, hp: float) -> void:
	if multiplayer.is_server():
		window_boards[win] = hp
	var wins: Array = info.get("office_windows", [])
	if win < 0 or win >= wins.size():
		return
	var n: Node3D = _board_nodes.get(win)
	var xf: Transform3D = wins[win]["xf"]
	var h := float(wins[win]["h"])
	if n == null or not is_instance_valid(n):
		n = Node3D.new()
		add_child(n)
		n.global_transform = xf * Transform3D(Basis(), Vector3(0, h, -0.05))
		_board_nodes[win] = n
		var wood := Mat.surface("weathered_planks", 1.0, Color(0.7, 0.58, 0.45))
		for i in 4:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(2.6, 0.24, 0.07)
			mi.mesh = bm
			mi.material_override = wood
			mi.position = Vector3(0, 0.4 + i * 0.55, 0)
			mi.rotation.z = randf_range(-0.12, 0.12)
			n.add_child(mi)
	var left := ceili(hp / WINDOW_BOARD_HP * 4.0)
	for i in n.get_child_count():
		(n.get_child(i) as Node3D).visible = i < left
	var at: Vector3 = n.global_position + Vector3.UP * 1.2
	var lp = local_player if local_player and is_instance_valid(local_player) else null
	if lp and lp.global_position.distance_to(at) < 14.0:
		if hp <= 0.0:
			lp.bark("boards_broken")
		elif hp >= WINDOW_BOARD_HP - 1.0:
			lp.bark("board")
	if hp <= 0.0:
		Sfx.play_3d("door", at, 2.0, 0.3)
		Fx.burst(fx_root, at, Color(0.55, 0.42, 0.3), 30)
	elif hp >= WINDOW_BOARD_HP - 1.0:
		Sfx.play_3d("door", at, 0.0, 0.2)
	else:
		Fx.burst(fx_root, at, Color(0.55, 0.42, 0.3), 6)
	var it = info["interactables"].get("WinBoard%d" % win)
	if it and is_instance_valid(it):
		it.prompt = "Board up the window (hold)" if hp <= 0.0 else ("Repair the boards (hold)" if hp < WINDOW_BOARD_HP else "Window boarded")


## Everyone: your survivor reacts out loud (with a caption) to a team event.
@rpc("authority", "call_local", "reliable")
func team_bark(kind: String) -> void:
	if local_player and is_instance_valid(local_player) and not local_player.dead:
		local_player.bark(kind)


## Host: somewhere a stuck infected can re-enter near a target at `tpos`:
## in the office, a stair-core spawn on the target's floor (they come up the
## stairs at you); elsewhere a fair fightable spot near the team.
func unstick_spot(tpos: Vector3):
	var pts: Array = info.get("office_spawns", [])
	var box: AABB = info.get("office_box", AABB())
	if not pts.is_empty() and box.grow(1.0).has_point(tpos):
		var cands := pts.filter(func(p): return absf((p as Vector3).y - tpos.y) < 1.5 and (p as Vector3).distance_to(tpos) > 6.0)
		cands.shuffle()
		for c in cands:
			var near := false
			for pl in get_players():
				if not pl.dead and pl.global_position.distance_to(c) < 5.0:
					near = true
			if not near:
				return c
	return spawn_point_fight(10.0, 22.0)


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
		env.ambient_light_energy = _ambient + strike * 1.5
	elif moon.light_energy != _moon_energy:
		moon.light_energy = _moon_energy
		env.ambient_light_energy = _ambient


func _physics_process(delta: float) -> void:
	_drain_spawn_queue()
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
	_tick_rescue(delta)
	_tick_swarm(delta)
	_truck_nag_t -= delta
	if not cinematic:
		_tick_events(delta)
	_tick_end_conditions(delta)


var _deep_hint := false

func _tick_events(delta: float) -> void:
	if not _deep_hint and info.has("deep_cave_entry"):
		var e: Vector3 = info["deep_cave_entry"]
		for p in get_players():
			if not p.dead and p.global_position.distance_to(e) < 7.0:
				_deep_hint = true
				_radio.rpc("MARIGOLD", "Stop. Hear that clicking? Those things are blind - they hunt by sound. Walk, don't run, and don't fire unless you have to.")
				break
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
				"swarm":
					_start_swarm(e, front)
				"avalanche":
					_avalanche.rpc(front)
	if finale_state == 2:
		finale_left -= delta
		if finale_left <= 0.0:
			_boat_ready.rpc()


func _tick_end_conditions(delta: float) -> void:
	if _finished or pvp:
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


## Host: the beacon is lit, and every infected in the area heard it. One
## last horde comes, nothing new spawns after it, and every one still
## standing anywhere on the map comes for you. The chapter ends only when
## the last of them is dead.
var _final_stand := false

func _start_final_stand() -> void:
	_final_stand = true
	if Game.cmd.has("autoshelter"): # tests: skip straight to the outro
		get_tree().create_timer(2.0).timeout.connect(func(): _play_outro.rpc())
		return
	director.paused = true
	director.final_stand = true
	director._horde_queue = 0 # nothing queued may linger in the count without ever showing up
	var count := int(round((18 + 5 * alive_player_count()) * Game.difficulty_value("horde")))
	_fs_pending = count
	# They come in where you came in: through the front door and up the stairs.
	for i in count:
		get_tree().create_timer(0.35 * i).timeout.connect(func():
			_fs_pending -= 1
			if not _finished:
				spawn_zombie("husk" if randf() < 0.8 else director._pick_special(), _final_stand_spawn(), true, {"final": true}))
	_set_objective_all.rpc("Kill every last one - the beacon drew them in")
	await get_tree().create_timer(5.0).timeout
	var last := -1
	var stuck := 0.0
	while not _finished:
		var left := 0
		var players := get_players()
		for z in get_tree().get_nodes_in_group("zombies"):
			if z.is_dead():
				continue
			left += 1
			if z.target == null and not players.is_empty(): # everyone comes for you
				var best = null
				var bd := INF
				for p in players:
					if p.dead:
						continue
					var d: float = p.global_position.distance_to(z.global_position)
					if d < bd:
						bd = d
						best = p
				if best:
					z.aggro(best)
		director._horde_queue = 0
		left += maxi(_fs_pending, 0)
		_pull_stragglers()
		if Game.cmd.has("endtest"): # dev/test: report the countdown, and with --fsclear kill whatever reaches you
			_fs_report_t -= 0.5
			if _fs_report_t <= 0.0:
				_fs_report_t = 10.0
				var far := 0
				for z in get_tree().get_nodes_in_group("zombies"):
					if not z.is_dead() and distance_to_nearest_player(z.global_position) > 30.0:
						far += 1
				print("[FinalStand] left %d (pending %d, over 30 m away %d)" % [left, maxi(_fs_pending, 0), far])
			if Game.cmd.has("fsclear") and local_player: # simulate shooting: anything within 12 m in clear sight dies
				var space := get_world_3d().direct_space_state
				for z in get_tree().get_nodes_in_group("zombies"):
					if z.is_dead() or local_player.global_position.distance_to(z.global_position) > 12.0:
						continue
					var q := PhysicsRayQueryParameters3D.create(local_player.global_position + Vector3.UP * 1.5, z.global_position + Vector3.UP * 1.2, LAYER_WORLD)
					if space.intersect_ray(q).is_empty():
						z.server_damage(99999.0, 0)
		stuck = stuck + 0.5 if left == last else 0.0
		if stuck > 30.0 and left <= 8: # stragglers wedged somewhere unreachable: the Bloom takes them
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead():
					z.server_damage(99999.0, 0)
			stuck = 0.0
		if left != last:
			last = left
			_set_objective_all.rpc("Kill every last one: %d infected left" % left if left > 0 else "Area clear")
		if left == 0:
			break
		await get_tree().create_timer(0.5).timeout
	if _finished:
		return
	_radio.rpc("COMMAND", "That's the last of them. Area clear - well done.")
	await get_tree().create_timer(3.0).timeout
	_play_outro.rpc()


## Where the beacon's horde comes in: the office entrance in Chapter 1,
## otherwise a hidden spot 15-45 m from the team.
func _final_stand_spawn() -> Vector3:
	if info.has("office_entry"):
		return (info["office_entry"] as Vector3) + Vector3(randf_range(-4.0, 4.0), 0, randf_range(0.0, 6.0))
	var p = spawn_point_for_director(15.0, 45.0)
	return p if p != null else (info["end_zone"] as AABB).get_center()


## Final stand: every infected still counted must be one you can find and
## kill. Every 2 s, any that is far away, has not moved for 5 s, is hanging
## on an outside wall (a climber at a boarded window), or is on a different
## level from everyone, is moved to a spot near the team (in the office, the
## stair core on your floor) and sent at you. When 10 or fewer are left they
## all show through walls.
var _pull_t := 0.0
var _fs_pending := 0
var _fs_report_t := 0.0

func _pull_stragglers() -> void:
	_pull_t -= 0.5
	if _pull_t > 0.0:
		return
	_pull_t = 2.0
	var players := get_players()
	var left := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		left += 1
		if z.is_boss:
			continue
		var near := INF
		var np = null
		for p in players:
			if p.dead:
				continue
			var d: float = p.global_position.distance_to(z.global_position)
			if d < near:
				near = d
				np = p
		if np == null:
			continue
		var last: Vector3 = z.get_meta("fs_last", z.global_position)
		var still: float = z.get_meta("fs_still", 0.0)
		still = still + 2.0 if last.distance_to(z.global_position) < 1.0 else 0.0
		z.set_meta("fs_last", z.global_position)
		z.set_meta("fs_still", still)
		var dy := absf(np.global_position.y - z.global_position.y)
		var climbing := bool(z.get("_climb"))
		# Getting any closer? Pacing behind a wall it can't path around counts as stuck too.
		var best: float = z.get_meta("fs_best", INF)
		var noprog: float = z.get_meta("fs_noprog", 0.0)
		if near < best - 1.0:
			best = near
			noprog = 0.0
		else:
			noprog += 2.0
		z.set_meta("fs_best", best)
		z.set_meta("fs_noprog", noprog)
		var lost := near > 40.0 or (still >= 8.0 and near > 2.5) or (noprog >= 8.0 and near > 3.0) or (climbing and still >= 4.0) or (dy > 3.0 and still >= 4.0)
		if lost and not _seen_by_anyone(z.global_position + Vector3.UP):
			var spot = null
			var moves: int = z.get_meta("fs_moves", 0)
			if moves >= 1: # moved once already and still can't get to you: it comes in right behind you
				spot = _behind_player(np)
			for tries in (0 if spot != null else 6):
				var c = unstick_spot(np.global_position) if tries < 3 else spawn_point_behind(8.0, 24.0)
				if c != null and not _seen_by_anyone(c + Vector3.UP) and _nav_reaches(c, np.global_position):
					spot = c
					break
			if spot == null and (noprog >= 14.0 or still >= 14.0):
				spot = _behind_player(np) # no route in at all: it comes in right behind you
			if spot == null:
				continue # try again in 2 s rather than pop in where someone can see
			z.set("_climb", false)
			z.set("_climb_own", false)
			z.set("_climb_win", -1)
			z.global_position = spot
			z.net_position = z.global_position
			z.velocity = Vector3.ZERO
			z.set_meta("fs_still", 0.0)
			z.set_meta("fs_best", INF)
			z.set_meta("fs_noprog", 0.0)
			z.set_meta("fs_moves", moves + 1)
			z.aggro(np)
	if left > 0 and left <= 10:
		_reveal_stragglers.rpc()


## A clear spot 2-5 m behind a survivor (a ray checks there is no wall in between).
func _behind_player(p):
	var cam: Camera3D = p.get("camera")
	var fwd: Vector3 = -(cam.global_transform.basis.z if cam else p.global_transform.basis.z)
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var space := get_world_3d().direct_space_state
	var from: Vector3 = p.global_position + Vector3.UP * 1.0
	for dist_back in [5.0, 3.5, 2.0]:
		for turn in [0.0, 0.6, -0.6]:
			var to: Vector3 = from - fwd.rotated(Vector3.UP, turn) * dist_back
			var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
			if space.intersect_ray(q).is_empty():
				return to + Vector3.DOWN * 0.8
	return null


## Is there a walkable route on the navmesh from `a` that ends next to `b`?
func _nav_reaches(a: Vector3, b: Vector3) -> bool:
	var map := get_world_3d().navigation_map
	var route := NavigationServer3D.map_get_path(map, a, b, true)
	return route.size() > 0 and route[route.size() - 1].distance_to(b) < 2.5


## Is this point on anyone's screen with a clear line of sight? (Stragglers
## are only ever moved when nobody can see it happen.)
func _seen_by_anyone(at: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	for p in get_players():
		if p.dead:
			continue
		var cam: Camera3D = p.get("camera")
		var eye: Vector3 = cam.global_position if cam else p.global_position + Vector3.UP * 1.6
		if eye.distance_to(at) > 60.0 or _facing_dot(p, at) < 0.45:
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, at, LAYER_WORLD)
		if space.intersect_ray(q).is_empty():
			return true
	return false


## The nearest living infected (for the final-stand waypoint).
func nearest_zombie(from: Vector3):
	var best = null
	var bd := INF
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var d: float = z.global_position.distance_to(from)
		if d < bd:
			bd = d
			best = z
	return best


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
	spawn_zombie(e["boss"], pos + Vector3.UP * 0.2, true, {"yaw": atan2(dir.x, dir.z), "now": true})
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
	if e.get("eruption", false) and multiplayer.is_server():
		# Mars: the boss's death throes are the last straw. The mountain goes.
		var from := float(e.get("at", 0.0))
		get_tree().create_timer(4.0).timeout.connect(func(): _eruption_start.rpc(from))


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
		_sting())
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
		_sting()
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
	_sting()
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
		_sting()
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


# ---------------------------------------------------------------- rescue run (Mercy General)
#
# After take-off the gunship visits each rescue roof in order (level_builder
# RESCUE_ROOFS). Host state per roof: the infected spawn idle when the gunship
# comes within 90 m; the roof is "clear" when they're all dead; landing within
# 8 m of the flares on a clear roof starts boarding (_rescue_board on every
# machine: the survivors run to the nearer cabin door and take a seat); after
# BOARD_TIME the next roof is up. Clients learn the progress from
# _rescue_state, which the HUD reads through rescue_status().

const BOARD_TIME := 6.0
var rescue_index := 0 # roof being worked on; == roof count when all are done
var rescue_left := -1 # infected still alive on that roof (-1: not spawned yet)
var rescue_boarding := false
var _rescue_spawned := {} # roof index -> [zombie node names]
var _rescue_t := 0.0
var _rescue_warn := 0.0
var _rescue_npcs: Array = [] # per roof: the survivor bodies waiting there
var _boarders: Array = [] # [body, seat position, seat yaw] running to the gunship


## Every machine: build the stranded survivors on each rescue roof.
func _build_rescue_survivors() -> void:
	var looks := [Color(0.55, 0.3, 0.15), Color(0.2, 0.3, 0.45), Color(0.4, 0.42, 0.25), Color(0.5, 0.15, 0.15), Color(0.3, 0.3, 0.32)]
	var n := 0
	for r in info.get("rescue_roofs", []):
		var group: Array = []
		for p in r["survivors"]:
			var h := Humanoid.new()
			h.build({"zombie": false,
				"skin": Mat.organic(Color(0.62, 0.47, 0.36).darkened(0.25 * (n % 3)), 0.15, 0.0, 0.6, 0.0, 50 + n),
				"shirt": Mat.organic(looks[n % looks.size()], 0.4, 0.15, 0.9, 0.0, 60 + n),
				"pants": Mat.organic(Color(0.14, 0.14, 0.16), 0.35, 0.0, 0.95, 0.0, 70 + n),
				"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
				"hair": Mat.organic(Color(0.1, 0.07, 0.05), 0.3, 0.0, 0.8, 0.0, 80 + n),
				"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2)})
			h.is_zombie = false
			h.name = "Stranded%d" % n
			add_child(h)
			h.global_position = p
			h.look_at(Vector3(r["pad"].x, p.y, r["pad"].z), Vector3.UP)
			group.append(h)
			n += 1
		_rescue_npcs.append(group)


func rescues_done() -> bool:
	return rescue_index >= info.get("rescue_roofs", []).size()


## For the helmet display: {} once the rescues are done, else the roof's
## state (index, count, pad, infected left, boarding).
func rescue_status() -> Dictionary:
	var roofs: Array = info.get("rescue_roofs", [])
	if heli == null or rescue_index >= roofs.size():
		return {}
	return {"index": rescue_index, "count": roofs.size(), "pad": roofs[rescue_index]["pad"], "left": rescue_left, "boarding": rescue_boarding}


## For the --autoheli test robot: where to go and what to shoot.
func heli_goal() -> Dictionary:
	var roofs: Array = info.get("rescue_roofs", [])
	if rescue_index >= roofs.size():
		return {"pos": heli.pad_b, "land": true}
	var r: Dictionary = roofs[rescue_index]
	var pad: Vector3 = r["pad"]
	if rescue_boarding or rescue_left == 0:
		return {"pos": pad, "land": true}
	for n in _rescue_spawned.get(rescue_index, []):
		var z = zombies_root.get_node_or_null(n)
		if z and not z.is_dead():
			return {"pos": pad, "land": false, "shoot": z.global_position}
	return {"pos": pad + Vector3.UP * 14.0, "land": false} # not spawned yet: come in high


## Host, every physics frame while the gunship flies the rescue run.
func _tick_rescue(delta: float) -> void:
	var roofs: Array = info.get("rescue_roofs", [])
	if heli == null or heli.state != HeliScript.State.FLYING or rescue_index >= roofs.size():
		return
	var r: Dictionary = roofs[rescue_index]
	var pad: Vector3 = r["pad"]
	var hp: Vector3 = heli.global_position
	var flat := Vector2(hp.x - pad.x, hp.z - pad.z).length()
	_rescue_warn -= delta
	if not _rescue_spawned.has(rescue_index):
		if flat < 90.0:
			var ids: Array = []
			var pts: Array = r["zombies"]
			for i in mini(pts.size(), 5 + alive_player_count()):
				ids.append("Z%d" % (_zombie_id + 1))
				spawn_zombie("stalker" if i == 0 and rescue_index > 0 else "husk", pts[i], false)
			_rescue_spawned[rescue_index] = ids
			rescue_left = ids.size()
			_send_rescue_state()
			_radio.rpc("VESPER", ["Flares at your twelve - that's the first roof. Infected all over it. Light them up before you set down.",
				"Second roof. One survivor, waving like mad. Strafe that roof clean - rockets on right mouse if you need them.",
				"Last pickup. Same drill: clear it, land on the orange flares, and don't clip the water tank."][mini(rescue_index, 2)])
		return
	if rescue_boarding:
		_rescue_t -= delta
		if _rescue_t <= 0.0:
			rescue_boarding = false
			rescue_index += 1
			rescue_left = -1
			_send_rescue_state()
			if rescue_index >= roofs.size():
				_radio.rpc("VESPER", "That's everyone. Mercy General - follow the beam to the red cross on the roof. The shelter's in the basement.")
				_set_objective_all("Fly to Mercy General and land on the red cross")
			else:
				_radio.rpc("VESPER", "They're strapped in. Next roof - follow the marker.")
				_set_objective_all("Rescue the survivors on the next rooftop (%d of %d)" % [rescue_index + 1, roofs.size()])
		return
	var left := 0
	for n in _rescue_spawned[rescue_index]:
		var z = zombies_root.get_node_or_null(n)
		if (z and not z.is_dead()) or (z == null and zombie_pending(n)):
			left += 1
	if left != rescue_left:
		var was := rescue_left
		rescue_left = left
		_send_rescue_state()
		if left == 0 and was > 0:
			_radio.rpc("VESPER", "Roof's clear! Set her down on the flares - gently - and they'll run to you.")
			_set_objective_all("Land on the rooftop's orange flares to pick up the survivors")
	if heli.grounded and flat < 8.0 and absf(hp.y - pad.y) < 2.0:
		if left == 0:
			rescue_boarding = true
			_rescue_t = BOARD_TIME
			_send_rescue_state()
			_rescue_board.rpc(rescue_index)
		elif _rescue_warn <= 0.0:
			_rescue_warn = 3.0
			tell_player(heli.pilot_id, "Clear the roof first - %d infected still up here." % left)


func _send_rescue_state() -> void:
	_rescue_state.rpc(rescue_index, rescue_left, rescue_boarding)


@rpc("authority", "call_local", "reliable")
func _rescue_state(index: int, left: int, boarding: bool) -> void:
	rescue_index = index
	rescue_left = left
	rescue_boarding = boarding


## Every machine: the survivors on roof i run to the gunship and sit down.
@rpc("authority", "call_local", "reliable")
func _rescue_board(i: int) -> void:
	if i >= _rescue_npcs.size() or heli == null:
		return
	for h in _rescue_npcs[i]:
		var seat: Array = heli.take_npc_seat()
		_boarders.append([h, seat[0], seat[1]])
	_rescue_npcs[i] = []
	hud.show_line("SURVIVOR", ["Oh thank God - go, go, go!", "I thought nobody was coming...", "Get us off this roof!"][i % 3])


## Every machine, every frame: waving survivors, and the ones running aboard.
func _tick_survivors(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for group in _rescue_npcs:
		for h in group:
			h.animate(delta, 0.0)
			# Wave one arm over the head (shoulder pitched up past vertical, swinging sideways).
			h.r_shoulder.rotation = Vector3(2.9, 0.0, -0.3 + sin(t * 7.0 + h.position.x) * 0.45)
			h.r_elbow.rotation.x = 0.3
			h.l_shoulder.rotation = Vector3(0.2, 0.0, 0.15)
	for b in _boarders.duplicate():
		var h: Node3D = b[0]
		if not is_instance_valid(h) or heli == null:
			_boarders.erase(b)
			continue
		var door: Vector3 = heli.door_point(h.global_position)
		var to := Vector3(door.x - h.global_position.x, 0.0, door.z - h.global_position.z)
		if to.length() < 0.5:
			# Aboard: become part of the gunship and sit on the bench.
			h.get_parent().remove_child(h)
			heli.add_child(h)
			h.position = b[1]
			h.rotation = Vector3(0, b[2], 0)
			h.pose = Humanoid.Pose.CROUCH
			h.animate(0.0, 0.0)
			_boarders.erase(b)
			continue
		var step := minf(3.8 * delta, to.length())
		h.global_position += to.normalized() * step
		h.look_at(h.global_position + to, Vector3.UP)
		h.animate(delta, 3.8)


## Where the on-screen waymarker points for the local player right now:
## {"pos": Vector3, "label": String, "color": Color}, or {} for none.
## Gunship chapter: stairwell -> gunship -> each rescue roof -> Mercy General's
## pad -> stairwell door -> shelter. Every chapter: the shelter beacon once you're close to it.
func waypoint() -> Dictionary:
	var me = local_player
	if me == null or not is_instance_valid(me) or me.dead or pvp:
		return {}
	var green := Color(0.35, 1.0, 0.5)
	var amber := Color(1.0, 0.75, 0.3)
	if objective.begins_with("Kill every last one"):
		var nz = nearest_zombie(me.global_position)
		if nz:
			return {"pos": nz.global_position + Vector3.UP * 2.2, "label": "NEAREST INFECTED", "color": Color(1.0, 0.3, 0.25)}
	if info.has("summit") and not me.ice_climbing:
		var sxf: Transform3D = info["summit"]["xf"]
		var lp: Vector3 = sxf.affine_inverse() * me.global_position
		if lp.y < float(info["summit"]["h"]) - 2.0 and lp.z > -1.0 and lp.z < 60.0:
			return {"pos": sxf * Vector3(0, 1.8, 1.0), "label": "CLIMB THE ICE FACE  (E)", "color": Color(0.5, 0.85, 1.0)}
	if heli:
		match heli.state:
			HeliScript.State.PARKED:
				if me.piloting or heli.is_aboard(me):
					return _flight_waypoint()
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
				return _flight_waypoint()
			HeliScript.State.ARRIVED:
				if not stair_door_open:
					return {"pos": info["stair_door_pos"], "label": "STAIRWELL DOOR", "color": amber}
	if info.has("eva"):
		var ew := _eva_waypoint(me)
		if not ew.is_empty():
			return ew
	var intel = info.get("intel")
	if intel != null and is_instance_valid(intel) and intel.enabled and not is_instance_valid(info.get("ice_seal")):
		if me.global_position.distance_to(intel.global_position) < 120.0: # the ice is down: on to the control room
			return {"pos": intel.global_position + Vector3.UP * 0.6, "label": "SURVEY CONTROL ROOM", "color": Color(0.4, 0.9, 1.0)}
	var b: Dictionary = info.get("beacon", {})
	if not b.is_empty() and b["node"].enabled:
		var bp: Vector3 = b["node"].global_position
		if heli or me.global_position.distance_to(bp) < 45.0:
			return {"pos": bp, "label": ("CAVE CACHE" if chapter.get("style") == "mountain" else ("UPLINK MAST" if chapter.get("cracker_outro", false) else ("TOP FLOOR BEACON" if chapter.get("office_floors", false) else "SHELTER"))), "color": Color(1.0, 0.35, 0.25)}
	# Always something to follow: the start door, the rig, the ice seal, then the route ahead.
	var dn = info["interactables"].get("Door")
	if not door_open and dn != null and is_instance_valid(dn) and dn.enabled and not chapter.get("pod_intro", false):
		return {"pos": dn.global_position + Vector3.UP * 0.6, "label": "LOWER THE RAMP" if chapter.get("warp_intro", false) else "OPEN THE DOOR", "color": green}
	if truck and not truck.briefed:
		var rt = info["interactables"].get("RookTalk")
		if rt != null and is_instance_valid(rt) and rt.enabled:
			return {"pos": rt.global_position + Vector3.UP * 1.3, "label": "TALK TO ROOK", "color": green}
	if truck and truck.state != TruckScript.State.ARRIVED and truck.state != TruckScript.State.DESTROYED and not truck.is_aboard(me) and truck.driver_peer != me.peer_id:
		return {"pos": truck.global_position + Vector3.UP * (3.0 if truck.vehicle == "carrier" else 1.8), "label": "GET ON THE WAR RIG" if chapter.get("truck", {}).get("chase", false) else ("GET ON THE TRUCK" if truck.vehicle == "carrier" else "GET IN THE CAR"), "color": green}
	var wc = info["interactables"].get("WonderCase")
	if wc != null and is_instance_valid(wc) and wc.enabled and wc.visible and me.global_position.distance_to(wc.global_position) < 70.0:
		return {"pos": wc.global_position + Vector3.UP * 1.2, "label": "WONDER CASE", "color": Color(0.75, 0.4, 1.0)}
	var seal = info["interactables"].get("IceSealUse")
	if seal != null and is_instance_valid(seal) and seal.enabled and me.global_position.distance_to(seal.global_position) < 40.0:
		return {"pos": seal.global_position + Vector3.UP, "label": "BREAK THE ICE SEAL", "color": Color(0.5, 0.85, 1.0)}
	var L: float = info["length"]
	var d := Builder.progress_of(path, me.global_position)
	if d > L - 6.0:
		return {}
	var ahead := Builder.point_at(path, minf(d + 30.0, L))
	return {"pos": ahead + Vector3.UP * 1.6, "label": "%s   %d M" % [_short_objective(), int(L - d)], "color": amber}


func _short_objective() -> String:
	var t := String(chapter.get("objective", "GO")).to_upper()
	return t if t.length() < 34 else t.substr(0, 31) + "..."


## In the air: the rescue roof being worked on, or Mercy General's pad.
func _flight_waypoint() -> Dictionary:
	var r := rescue_status()
	if r.is_empty():
		return {"pos": heli.pad_b + Vector3.UP * 1.0, "label": "MERCY GENERAL - LAND ON THE CROSS", "color": Color(1.0, 0.3, 0.25)}
	var label := "ROOF %d: CLEAR THE INFECTED" % (r["index"] + 1) if r["left"] > 0 else "ROOF %d: LAND HERE" % (r["index"] + 1)
	if r["left"] < 0:
		label = "ROOF %d: SURVIVORS SIGNALLING" % (r["index"] + 1)
	if r["boarding"]:
		label = "SURVIVORS BOARDING"
	return {"pos": (r["pad"] as Vector3) + Vector3.UP * 1.0, "label": label, "color": Color(1.0, 0.6, 0.2)}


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
	hud.show_line("VESPER", "Easy on the stick... that's it, you're flying! There are people signalling from the rooftops - follow the orange marker. Gunners, keep them off the skids!")
	set_objective_text("Rescue the survivors on the rooftops (1 of %d)" % info.get("rescue_roofs", []).size())


## Host: closing in on Mercy General. The roof is clear (it's a safe zone),
## but the stairwell and the street below are full of infected wandering
## about, not yet aware of you. They're spawned now, idle, behind the
## stairwell door.
func on_heli_near_pad_b() -> void:
	_radio.rpc("VESPER", "Mercy's roof looks clear - set her down on the red cross. Something's moving in the stairwell, though... this was the first quarantine ward.")
	var spots: Array = info.get("lurk_points", [])
	var count := mini(spots.size(), 10 + 2 * alive_player_count())
	for i in count:
		var p: Vector3 = spots[i]
		var id := _zombie_id + 1
		spawn_zombie("husk", p + Vector3(randf_range(-0.4, 0.4), 0.05, randf_range(-0.4, 0.4)), false)
		_lurkers.append("Z%d" % id)


## Host: landed on Mercy General. No horde: the director stays quiet while
## everyone is on the (safe) roof; below the door the loiterers wait.
func on_heli_arrived() -> void:
	heli_active = false
	# The infected on the pad are what's left: no more come while you get out.
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and not z.is_boss and z.global_position.distance_to(heli.global_position) > 60.0:
			z.queue_free()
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
					var kt := find_child("MercyTower", true, false) as Node3D
					get_tree().create_timer(0.5).timeout.connect(func():
						if local_player and kt:
							local_player.global_position = kt.global_transform * Vector3(-5.0, 12.3, -13.0)))
				if Game.cmd.has("debug"):
					get_tree().create_timer(5.0).timeout.connect(_debug_nav_check))


@rpc("authority", "call_local", "reliable")
func _open_stair_door() -> void:
	stair_door_open = true
	# Mercy General's roof stops being a safe zone: the loiterers can now come up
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
	set_objective_text("Get down Mercy General's stairwell to the basement shelter")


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
		if z == null and zombie_pending(n):
			continue # not spawned yet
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
	hud.show_line("VESPER", "Touchdown. Nice flying. I'll stay with the survivors and the bird. Shelter's in the basement - stairwell door is by the roof hatch.")
	set_objective_text("Open the stairwell door on Mercy General's roof")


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
				var p = spawn_point_fight(16.0, 34.0)
				if p != null:
					spawn_zombie(director._pick_special(), p, true)
			if holdout_wave == waves and e.has("boss"):
				var bp = spawn_point_fight(20.0, 36.0)
				if bp != null:
					spawn_zombie(String(e["boss"]), bp, true)
			_holdout_message.rpc(holdout_wave, waves, 0.0)
		return
	# A wave ends when its horde has finished arriving and almost nothing is left alive.
	_holdout_wave_t += delta
	_herd_stragglers(delta)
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
	if local_player and is_instance_valid(local_player):
		local_player.bark("clear")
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
	# On (or right beside) a moving vehicle? Then it's bolted to the vehicle
	# and rides along: armour plating across the bay or the tailgate.
	var on = _vehicle_for(pos)
	if on != null:
		var lp: Vector3 = on.to_local(pos)
		lp.x = clampf(lp.x, -1.2, 1.2)
		var ly: float = yaw - on.global_rotation.y
		_spawn_barricade_on.rpc(_barricade_id, String(on.get_path()), lp, ly)
		return
	_spawn_barricade.rpc(_barricade_id, pos, yaw)


## The vehicle (truck / carrier) a barricade at `pos` belongs on, or null.
func _vehicle_for(pos: Vector3):
	for v in [truck]:
		if v == null or not is_instance_valid(v):
			continue
		var lp: Vector3 = v.to_local(pos)
		if absf(lp.x) < 2.6 and absf(lp.z) < 5.2 and lp.y > -0.5 and lp.y < 3.5:
			return v
	return null


@rpc("authority", "call_local", "reliable")
func _spawn_barricade_on(id: int, vehicle_path: String, local_pos: Vector3, local_yaw: float) -> void:
	var v := get_node_or_null(vehicle_path)
	if v == null:
		return
	var b := BarricadeScript.new()
	b.name = "B%d" % id
	b.width = 2.4
	b.position = local_pos
	b.rotation.y = local_yaw
	v.add_child(b)
	Sfx.play_3d("door", v.to_global(local_pos), 0.0, 0.2)
	if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(v.to_global(local_pos)) < 6.0:
		hud.show_center("Barricade bolted to the vehicle", 1.5)


func _find_barricade(bname: String):
	for b in get_tree().get_nodes_in_group("barricades"):
		if String(b.name) == bname:
			return b
	return null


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
	var b = _find_barricade(bname)
	if b:
		b.show_hp(hp)
		Sfx.play_3d("hit_flesh", b.global_position + Vector3.UP, -4.0, 0.3)


@rpc("authority", "call_local", "reliable")
func _barricade_broken(bname: String) -> void:
	var b = _find_barricade(bname)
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
			if truck and truck.driver_peer != 0:
				truck.driver_peer = 0
				_driver_changed.rpc(0)
			_radio.rpc("ROOK", "End of the line! Get into that shelter and light the beacon. I'll meet you at the pier!" if not chapter.get("truck", {}).get("chase", false) else "Survey station! Everybody out - get to the lifter pad and light the beacon!")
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
		_sting()
		local_player.scare(0.8)


func server_jump_scare(pos: Vector3, _who) -> void:
	_jump_scare.rpc(pos)
	director.start_horde(4 + 2 * alive_player_count())


@rpc("authority", "call_local", "reliable")
func _jump_scare(pos: Vector3) -> void:
	Sfx.play_3d("leaper_shriek", pos + Vector3.UP * 1.5, 10.0, 0.05, 80.0)
	if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < 16.0:
		_sting()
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
		"powerup":
			_interact_done.rpc(node_name)
			_grant_perk.rpc_id(sender, it.data["perk"])
		"wonder_case":
			_interact_done.rpc(node_name)
			_open_wonder_case.rpc_id(sender)
		"ice_seal":
			_interact_done.rpc(node_name)
			_break_ice.rpc()
			director.start_horde(8 + 2 * alive_player_count())
			if info.has("listener_homes"):
				_spawn_listeners()
				_set_checkpoint.rpc("cave")
		"intel":
			_interact_done.rpc(node_name)
			_intel_downloaded.rpc()
		"rook_talk":
			if truck == null or truck.briefed or _brief_started:
				return
			# The Run: Rook's garage first (dev runs take --vehicle=ID or the carrier).
			var auto := Game.cmd.has("autoshelter") or Game.cmd.has("autobrief") or Game.cmd.has("vehicle")
			if truck.drivable and not auto:
				_open_garage.rpc_id(sender, truck.vehicle)
				return
			_start_briefing(sender, String(Game.cmd.get("vehicle", truck.vehicle)))
		"truck_wheel":
			if truck == null or not truck.briefed:
				return
			if truck.driver_peer == 0 and truck.seat_of(sender) >= 0:
				truck.free_seat(sender) # from the passenger seat round to the wheel
			if truck.driver_peer == 0:
				truck.driver_peer = sender
			elif truck.driver_peer == sender:
				truck.driver_peer = 0
			else:
				return
			_driver_changed.rpc(truck.driver_peer)
		"board_window":
			var win := int(it.data["win"])
			if window_board_hp(win) < WINDOW_BOARD_HP:
				window_boards[win] = WINDOW_BOARD_HP
				_window_boards.rpc(win, WINDOW_BOARD_HP)
		"special":
			_interact_done.rpc(node_name)
			_grant_special.rpc_id(sender, it.data["weapon"])
		"door":
			if not door_open:
				_open_door.rpc()
				director.start()
				get_tree().create_timer(1.5).timeout.connect(_bake_navigation)
		"beacon":
			if _all_alive_in_end_zone() and not _final_stand:
				_beacon_lit.rpc()
				_start_final_stand()
			else:
				_tell.rpc_id(sender, "Everyone still alive has to be inside first.")
		"eva_harness":
			if eva_state == 0:
				# Harness and helmet on, in first person; then the airlock booth
				# beside the rack opens and you walk in (see _tick_airlock).
				eva_state = -1
				director.paused = true
				_eva_suit_up.rpc()
				get_tree().create_timer(1.8).timeout.connect(func(): _airlock_door.rpc(true))
				_airlock_phase = "out_wait"
				_airlock_wait = 0.0
		"eva_weld":
			_eva_welded.rpc(int(it.data["index"]))
			if _welds_done >= info["eva"]["welds"].size():
				# Back down the hatch into the lock; it cycles when everyone's in.
				_airlock_phase = "in_wait"
				_airlock_wait = 0.0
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


## Everyone: Rook's pre-run briefing, spoken to whoever talked to him.
@rpc("authority", "call_local", "reliable")
func _rook_briefing(_talker: int) -> void:
	var chase: bool = chapter.get("truck", {}).get("chase", false)
	var ride := "This rig" if truck == null or truck.vehicle == "carrier" else ("The %s" % String(truck.veh["name"]).replace("THE ", "").capitalize())
	hud.show_line("ROOK", "There you are. Name's Rook. %s is the only thing with wheels between here and the survey station." % ride)
	get_tree().create_timer(3.6).timeout.connect(func():
		hud.show_line("ROOK", "Engine noise brings them running across the Flats. Once we roll, we don't stop for anything." if chase else "Once we roll, we don't stop for anything."))
	get_tree().create_timer(7.0).timeout.connect(func():
		if truck and truck.drivable:
			hud.show_line("ROOK", "Your call. Take the wheel at my door and I'll man the gun, or climb in the back and I'll drive.")
		else:
			hud.show_line("ROOK", "Climb in the back and keep them off us. I'll drive."))


var _brief_started := false


## Host: the ride is picked; Rook gives his briefing.
func _start_briefing(sender: int, vehicle_id: String) -> void:
	if _brief_started or truck == null:
		return
	_brief_started = true
	truck.set_vehicle(vehicle_id)
	_interact_done.rpc("RookTalk")
	_rook_briefing.rpc(sender)
	get_tree().create_timer(9.5 if not Game.cmd.has("autoshelter") else 1.0).timeout.connect(func():
		if truck and not truck.briefed:
			_rook_briefed.rpc())


## The talker: open Rook's garage.
@rpc("authority", "call_local", "reliable")
func _open_garage(current: String) -> void:
	hud.open_garage(current, func(id: String): request_vehicle.rpc_id(1, id))
	hud.show_line("ROOK", "Before we roll: pick a ride. The carrier's slow but it'll take a beating.")


## Host: the talker picked a ride from the garage.
@rpc("any_peer", "call_local", "reliable")
func request_vehicle(id: String) -> void:
	if not multiplayer.is_server():
		return
	_start_briefing(Net.sender_id(), id)


## Everyone: the briefing's done; the wheel unlocks and Rook heads for his seat.
@rpc("authority", "call_local", "reliable")
func _rook_briefed() -> void:
	if truck == null:
		return
	truck.set_briefed()
	if Game.cmd.has("autodrive") and multiplayer.is_server(): # dev: take the wheel
		get_tree().create_timer(1.0).timeout.connect(func(): request_interact("TruckWheel"))
	if truck.drivable and truck.vehicle != "carrier":
		hud.set_objective("Drive (E at the driver's door), or get in a passenger seat and Rook drives")
		hud.show_center("DRIVE: press E at the driver's door - Rook rides shotgun\nRIDE: E at the passenger side - shoot from your seat", 6.0)
	elif truck.drivable:
		hud.set_objective("Drive the truck (E at the driver's door), or climb in the back and Rook drives")
		hud.show_center("DRIVE: press E at the driver's door - Rook takes the gun\nRIDE: climb in the back - Rook drives", 6.0)
	else:
		hud.set_objective(chapter["objective"])


@rpc("authority", "call_local", "reliable")
func _driver_changed(peer: int) -> void:
	if truck == null:
		return
	truck.driver_peer = peer
	var wheel = info["interactables"].get("TruckWheel")
	var me := multiplayer.get_unique_id()
	if wheel:
		wheel.prompt = "Hand the wheel back to Rook" if peer == me else ("Drive the truck (Rook takes the gun)" if truck.vehicle == "carrier" else "Drive (Rook rides shotgun)")
		wheel.enabled = truck.briefed and (peer == 0 or peer == me)
	if local_player and is_instance_valid(local_player):
		local_player.set_driving(peer == me)
	if peer == 0:
		hud.show_line("ROOK", "My rig again. Get in the back and shoot!" if truck.vehicle == "carrier" else "My wheel again. Get in and shoot!")
	elif peer == me:
		hud.show_line("ROOK", "She's all yours. W for gas, S to brake, SPACE for the handbrake if you want her sideways. I've got the gun.")
	else:
		hud.show_line("ROOK", "%s's driving. Lord help us." % Net.players.get(peer, {}).get("name", "Someone") if Net.players.get(peer) is Dictionary else "Someone else is driving.")


@rpc("authority", "call_local", "reliable")
func _grant_perk(kind: String) -> void:
	if local_player and is_instance_valid(local_player):
		local_player.grant_perk(kind)


## The wonder-weapon case: it hands you one of the three prototypes at
## random (no menu: grab it and keep fighting).
@rpc("authority", "call_local", "reliable")
func _open_wonder_case() -> void:
	var id: String = ["singularity", "puppeteer", "chronos"].pick_random()
	Sfx.play_ui("pickup")
	if local_player and is_instance_valid(local_player):
		local_player.take_special(id)
		hud.show_center("%s\n%s\n(press 5 to equip)" % [String(Catalog.weapon(id)["name"]).to_upper(), String(Catalog.weapon(id).get("desc", ""))], 4.0)


## Wonder weapons: the host finds where the shot lands and applies it.
@rpc("any_peer", "call_local", "reliable")
func request_wonder(kind: String, origin: Vector3, dir: Vector3) -> void:
	if not multiplayer.is_server():
		return
	# The shot stops at the first wall OR infected it meets.
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 45.0, LAYER_WORLD | 4)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var point: Vector3 = hit["position"] - dir * 0.5 if not hit.is_empty() else origin + dir * 45.0
	match kind:
		"blackhole":
			point = origin + dir * minf(18.0, origin.distance_to(point))
			point.y = maxf(point.y, origin.y - 0.4)
			_wonder_fx.rpc(kind, point)
			for k in 12: # pulses for ~3.6 s, sweeping up anything that wanders close
				get_tree().create_timer(k * 0.3).timeout.connect(func():
					for z in get_tree().get_nodes_in_group("zombies"):
						if not z.is_dead() and z.global_position.distance_to(point) < 15.0 and z.status != 3:
							z.server_status(3, 4.0, point + Vector3.UP * 0.6))
		"control":
			_wonder_fx.rpc(kind, point)
			# Half of them turn (every other one, nearest first); the rest fight back.
			var caught: Array = []
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead() and not z.is_boss and z.global_position.distance_to(point) < 14.0:
					caught.append(z)
			caught.sort_custom(func(a, b): return a.global_position.distance_to(point) < b.global_position.distance_to(point))
			var turned: Array = []
			for i in caught.size():
				if i % 2 == 0 or caught.size() == 1:
					caught[i].server_status(2, 25.0)
					turned.append(caught[i])
			for i in caught.size():
				if i % 2 == 1 and caught.size() > 1:
					var z2 = caught[i]
					z2.status = 4
					z2._status_t = 25.0
					z2.target = turned[mini(i / 2, turned.size() - 1)]
		"freeze":
			_wonder_fx.rpc(kind, origin)
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead() and z.global_position.distance_to(origin) < 32.0:
					z.server_status(1, 8.0)


@rpc("authority", "call_local", "reliable")
func _wonder_fx(kind: String, point: Vector3) -> void:
	match kind:
		"blackhole":
			var hole := Node3D.new()
			fx_root.add_child(hole)
			hole.global_position = point + Vector3.UP * 0.6
			var core := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.7
			sm.height = 1.4
			core.mesh = sm
			var black := StandardMaterial3D.new()
			black.albedo_color = Color.BLACK
			black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			core.material_override = black
			hole.add_child(core)
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.9
			tm.outer_radius = 2.2
			ring.mesh = tm
			ring.material_override = Mat.emissive(Color(0.65, 0.3, 1.0), 6.0)
			ring.scale = Vector3(1, 0.08, 1)
			ring.rotation.x = 0.35
			hole.add_child(ring)
			var l := OmniLight3D.new()
			l.light_color = Color(0.6, 0.3, 1.0)
			l.light_energy = 6.0
			l.omni_range = 14.0
			hole.add_child(l)
			Sfx.play_3d("drone", point, 10.0, 0.0, 60.0)
			Sfx.play_3d("blink", point, 8.0, 0.0, 60.0)
			var tw := hole.create_tween()
			hole.scale = Vector3.ONE * 0.1
			tw.tween_property(hole, "scale", Vector3.ONE, 0.35)
			tw.parallel().tween_property(ring, "rotation:y", TAU * 6.0, 4.0)
			tw.tween_property(hole, "scale", Vector3.ONE * 0.05, 0.3)
			tw.tween_callback(func():
				Fx.explosion(fx_root, hole.global_position)
				hole.queue_free())
		"control":
			Fx.burst(fx_root, point + Vector3.UP, Color(0.3, 1.0, 0.35), 90)
			Sfx.play_3d("blink", point, 6.0, 0.0, 50.0)
			var l2 := OmniLight3D.new()
			l2.light_color = Color(0.3, 1.0, 0.3)
			l2.light_energy = 8.0
			l2.omni_range = 10.0
			fx_root.add_child(l2)
			l2.global_position = point + Vector3.UP
			l2.create_tween().tween_property(l2, "light_energy", 0.0, 1.2).finished.connect(l2.queue_free)
		"freeze":
			Sfx.play_ui("drone", 0.0)
			Sfx.play_3d("glass", point, 4.0, 0.0, 60.0)
			var layer := CanvasLayer.new()
			layer.layer = 30
			add_child(layer)
			var tint := ColorRect.new()
			tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tint.color = Color(0.5, 0.75, 1.0, 0.0)
			layer.add_child(tint)
			if local_player and local_player.global_position.distance_to(point) < 32.0:
				var tw2 := tint.create_tween()
				tw2.tween_property(tint, "color:a", 0.22, 0.25)
				tw2.tween_interval(7.3)
				tw2.tween_property(tint, "color:a", 0.0, 0.5)
				tw2.tween_callback(layer.queue_free)
			else:
				layer.queue_free()
			var wave := MeshInstance3D.new()
			var ws := SphereMesh.new()
			ws.radius = 1.0
			ws.height = 2.0
			wave.mesh = ws
			var wm := StandardMaterial3D.new()
			wm.albedo_color = Color(0.6, 0.85, 1.0, 0.25)
			wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			wm.cull_mode = BaseMaterial3D.CULL_DISABLED
			wave.material_override = wm
			fx_root.add_child(wave)
			wave.global_position = point
			var tw3 := wave.create_tween()
			tw3.tween_property(wave, "scale", Vector3.ONE * 32.0, 0.6)
			tw3.parallel().tween_property(wm, "albedo_color:a", 0.0, 0.6)
			tw3.tween_callback(wave.queue_free)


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
	if chapter.get("warp_intro", false):
		# The cargo ramp: hydraulics hiss, it swings down onto the sand, dust blows in.
		tween.tween_property(door, "rotation:x", -PI * 0.46, 2.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.parallel().tween_property(door, "position", door.position + Vector3(0, -1.1, -1.25), 2.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(func():
			Sfx.play_3d("slam", door.global_position, 4.0)
			Fx.burst(fx_root, door.global_position, Color(0.8, 0.5, 0.3), 80))
		Sfx.play_3d("door", door.global_position, 6.0)
		Sfx.play_3d("blink", door.global_position, 0.0)
		hud.show_line("VESPER", "Ramp's down. Welcome to Mars. Watch your oxygen and watch your backs.")
		return
	tween.tween_property(door, "position:y", door.position.y + 2.6, 1.2).set_trans(Tween.TRANS_SINE)
	Sfx.play_3d("door", door.global_position, 4.0)


## The Ascent: the mountain lets go. A roar, the ground shakes, a wall of
## snow buries the trail behind you (no going back).
@rpc("authority", "call_local", "reliable")
func _avalanche(front: float) -> void:
	Sfx.play_ui("thunder", 6.0)
	Sfx.play_ui("boss_roar", -6.0)
	hud.show_line("MARIGOLD", "AVALANCHE! Get against the cliff and keep moving uphill!")
	var behind := Builder.point_at(path, maxf(front - 28.0, 2.0))
	var fwd := Builder.dir_at(path, maxf(front - 28.0, 2.0))
	var wall := StaticBody3D.new()
	wall.collision_layer = LAYER_WORLD
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(builder.half_width * 2.0 + 20.0, 6.0, 4.0)
	cs.shape = bs
	wall.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 1.0
	bm.height = 1.0
	mi.mesh = bm
	mi.material_override = Mat.flat(Color(0.92, 0.95, 1.0), 0.9, 0.0)
	mi.scale = Vector3(bs.size.x * 0.6, 4.0, 4.0)
	wall.add_child(mi)
	add_child(wall)
	wall.global_transform = Transform3D(Basis(Vector3.UP, atan2(-fwd.x, -fwd.z)), behind + Vector3.UP * 1.0)
	wall.position.y += 12.0
	var tw := create_tween()
	tw.tween_property(wall, "position:y", wall.position.y - 12.0, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for k in 6:
		get_tree().create_timer(k * 0.3).timeout.connect(func():
			if not is_inside_tree():
				return
			Fx.burst(fx_root, behind + Vector3(randf_range(-8, 8), randf_range(1, 6), randf_range(-3, 3)), Color(0.95, 0.97, 1.0), 60))
	if local_player and is_instance_valid(local_player):
		var lp_ref: WeakRef = weakref(local_player)
		for k in 14:
			get_tree().create_timer(k * 0.25).timeout.connect(func():
				var lp = lp_ref.get_ref()
				if lp != null:
					lp.shake = maxf(lp.shake, 1.4 - k * 0.08))


## Host: a survivor started up the ice face. The infected below follow them
## up - a wave of climbers, then a few more while anyone's still on the wall.
var _climbers_sent := 0.0

@rpc("any_peer", "call_local", "reliable")
func request_climbers(_peer: int) -> void:
	if not multiplayer.is_server() or not info.has("summit"):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _climbers_sent < 12.0:
		return
	_climbers_sent = now
	var sm: Dictionary = info["summit"]
	var xf: Transform3D = sm["xf"]
	var n := int(round((5 + 2 * alive_player_count()) * Game.difficulty_value("horde")))
	for i in n:
		var t := 1.2 + i * 0.7
		get_tree().create_timer(t).timeout.connect(func():
			var start := xf * Vector3(randf_range(-4.0, 4.0), 0.2, randf_range(5.0, 14.0))
			spawn_zombie("runner" if randf() < 0.35 else "husk", start, true, {"climb": true}))


@rpc("authority", "call_local", "reliable")
func _break_ice() -> void:
	var seal = info.get("ice_seal")
	if seal and is_instance_valid(seal):
		_tick_ice_seal()
		if _ice_fx and is_instance_valid(_ice_fx):
			_ice_fx.shatter()
		else:
			Fx.burst(fx_root, seal.global_position, Color(0.7, 0.9, 1.0), 140)
			Sfx.play_3d("glass", seal.global_position, 8.0, 0.0, 60.0)
		if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(seal.global_position) < 18.0:
			local_player.shake = maxf(local_player.shake, 2.0)
		seal.queue_free()
	if info.has("listener_homes"):
		hud.show_line("MARIGOLD", "Ice is down - and every Bloomed on the mountain heard that. Grab what you can and go deeper. The survey team's control room is at the bottom.")
		hud.set_objective("Go deeper: find the survey team's control room")
	else:
		hud.show_line("MARIGOLD", "Ice is down - and every Bloomed on the mountain heard that. Get inside and light the beacon!")


## The Ascent's ice seal: cracks spread over it while you hold E on it.
var _ice_fx: Node3D = null

func _tick_ice_seal() -> void:
	var seal = info.get("ice_seal")
	if seal == null or not is_instance_valid(seal) or seal.is_queued_for_deletion():
		return
	if _ice_fx == null:
		_ice_fx = IceBreak.new()
		seal.get_parent().add_child(_ice_fx)
		_ice_fx.global_transform = seal.global_transform
		_ice_fx.setup(Vector3(5.0, 4.5, 1.6))
	var f := 0.0
	var it = info["interactables"].get("IceSealUse")
	if local_player and is_instance_valid(local_player) and it != null and local_player.interact_target == it:
		f = float(local_player.interact_progress) / maxf(float(it.hold_time), 0.1)
	_ice_fx.set_progress(f)


## A melee swing's trail: a crescent of light (FX_Slash) sweeping through
## the arc of the swing, angled per style, gone in a fifth of a second.
func _slash_fx(style: int, pos: Vector3, dir: Vector3) -> void:
	if style == 3:
		# A thrust: a short streak punched straight ahead.
		var st := _fx_mesh("FX_Streak", Color(0.9, 0.95, 1.0), 0.8)
		if st:
			st.position = pos
			st.look_at(pos - dir, Vector3.UP)
			st.scale = Vector3(3.0, 3.0, 0.3)
			var t3 := st.create_tween().set_parallel(true)
			t3.tween_property(st, "scale:z", 1.6, 0.1)
			t3.tween_property(st.material_override, "albedo_color:a", 0.0, 0.18)
			t3.chain().tween_callback(st.queue_free)
		return
	var sl := _fx_mesh("FX_Slash", Color(0.95, 0.9, 0.8), 0.75)
	if sl == null:
		return
	var holder := Node3D.new()
	fx_root.add_child(holder)
	holder.global_position = pos - dir * 0.6
	holder.look_at(holder.global_position + dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)
	sl.reparent(holder, false)
	sl.transform = Transform3D.IDENTITY
	sl.scale = Vector3.ONE * 1.15
	# Forehand sweeps right-to-left, backhand left-to-right, overhead top-down.
	var tilt: float = [0.35, -0.35, PI * 0.5][clampi(style, 0, 2)]
	holder.rotate_object_local(Vector3.FORWARD, tilt)
	var spin: float = [-1.0, 1.0, -1.0][clampi(style, 0, 2)]
	sl.rotation.y = -spin * 0.9
	var tw := sl.create_tween().set_parallel(true)
	tw.tween_property(sl, "rotation:y", spin * 0.6, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(sl.material_override, "albedo_color:a", 0.0, 0.2).set_delay(0.04)
	tw.chain().tween_callback(holder.queue_free)


## A melee blow connecting: a starburst flash facing the striker, sparks
## and gore flying out the far side, a shock ring, a flash of light.
## Heavy (finishers, sledge, charged sword): bigger, with a ground crack.
func _melee_hit_fx(pos: Vector3, dir: Vector3, heavy: bool) -> void:
	var k := 1.6 if heavy else 1.0
	var star := _fx_mesh("FX_Impact", Color(1.0, 0.85, 0.6), 0.95)
	if star:
		star.position = pos
		star.look_at(pos - dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)
		star.rotate_object_local(Vector3.FORWARD, randf() * TAU)
		star.scale = Vector3.ONE * 0.15
		var st := star.create_tween().set_parallel(true)
		st.tween_property(star, "scale", Vector3.ONE * 0.75 * k, 0.08).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		st.tween_property(star.material_override, "albedo_color:a", 0.0, 0.16).set_delay(0.05)
		st.chain().tween_callback(star.queue_free)
	var ring := _fx_mesh("FX_Rune_Ring", Color(1.0, 0.7, 0.4), 0.6)
	if ring:
		ring.position = pos
		ring.look_at(pos - dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)
		ring.rotate_object_local(Vector3.RIGHT, PI * 0.5) # ring plane faces the blow
		ring.scale = Vector3.ONE * 0.2
		var rt := ring.create_tween().set_parallel(true)
		rt.tween_property(ring, "scale", Vector3.ONE * 1.3 * k, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		rt.tween_property(ring.material_override, "albedo_color:a", 0.0, 0.22)
		rt.chain().tween_callback(ring.queue_free)
	Fx.burst(fx_root, pos, Color(1.0, 0.75, 0.35), int(18 * k))
	Fx.burst(fx_root, pos + dir * 0.4, Color(0.55, 0.05, 0.03), int(22 * k))
	var fl := OmniLight3D.new()
	fl.light_color = Color(1.0, 0.75, 0.45)
	fl.light_energy = 4.0 * k
	fl.omni_range = 5.0
	fx_root.add_child(fl)
	fl.global_position = pos
	var ft := fl.create_tween()
	ft.tween_property(fl, "light_energy", 0.0, 0.15)
	ft.tween_callback(fl.queue_free)
	if heavy:
		var crown := _fx_mesh("FX_Shock_Crown", Color(1.0, 0.6, 0.3), 0.8)
		if crown:
			crown.position = Vector3(pos.x, pos.y - 1.2, pos.z)
			crown.scale = Vector3(0.3, 0.2, 0.3)
			var ct := crown.create_tween()
			ct.tween_property(crown, "scale", Vector3(1.8, 0.7, 1.8), 0.15).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			ct.tween_property(crown.material_override, "albedo_color:a", 0.0, 0.25)
			ct.tween_callback(crown.queue_free)
		Sfx.play_3d("slam", pos, 0.0, 0.1, 40.0)


## A Blender-made ability shape (assets/models/ability_fx.glb) under fx_root,
## drawn as an additive glow of `color` (alpha a), ready to tween.
func _fx_mesh(mesh_name: String, color: Color, a: float) -> MeshInstance3D:
	var kit := Humanoid.kit("res://assets/models/ability_fx.glb")
	if not kit.has(mesh_name):
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = kit[mesh_name]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(color.r, color.g, color.b, a)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx_root.add_child(mi)
	return mi


## Host: the blind Listeners wandering the deep cavern (The Ascent).
func _spawn_listeners() -> void:
	var homes: Array = info["listener_homes"]
	var n := mini(homes.size() + 2, 5 + alive_player_count())
	for i in n:
		var h: Vector3 = homes[i % homes.size()] + Vector3(randf_range(-1.5, 1.5), 0.0, randf_range(-1.5, 1.5))
		spawn_zombie("listener", h, false, {"home": h})


## Everyone: a checkpoint. A wipe from here on restarts the team at it, with
## the guns they have now.
@rpc("authority", "call_local", "reliable")
func _set_checkpoint(cp: String) -> void:
	if Game.checkpoint == cp:
		return
	Game.checkpoint = cp
	Game._snapshot["loadout"] = Game.loadout.duplicate(true)
	Game._snapshot["money"] = Game.money
	hud.show_center("CHECKPOINT", 2.5)


## Everyone: the survey team's intel is ours; the beacon can be lit.
@rpc("authority", "call_local", "reliable")
func _intel_downloaded() -> void:
	var b: Dictionary = info.get("beacon", {})
	if b.has("node") and is_instance_valid(b["node"]):
		b["node"].enabled = true
	Sfx.play_ui("pickup")
	hud.show_center("INTEL DOWNLOADED", 3.0)
	hud.show_line("SURVEY LOG", "Core samples from the Tharsis dig match the Bloom. The Saint Veyra brought it home from Mars. Whatever's down here is the same thing.")
	hud.set_objective("Light the beacon in the control room")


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




# ---------------------------------------------------------------- swarms (host)
#
# A "swarm" event: {"type": "swarm", "at": metres, "count": runners,
# "drops": roof droppers, "speaker"/"text": optional line}. A roar rolls in
# from ahead, then `count` fast runners (40% quicker than a husk) pour out of
# spawn points 20-70 m ahead, and `drops` more fall off the roof edges just
# ahead of the squad (info["roof_points"], at the roofline in front of the
# facade, so they visibly drop into the street). Spawns are spread out over a
# few seconds (one every 0.12 s) to keep frame times smooth.

var _swarm_runners := 0
var _swarm_drops: Array = []
var _swarm_t := 0.0


func _start_swarm(e: Dictionary, front: float) -> void:
	_swarm_runners += int(e.get("count", 20)) + 4 * (alive_player_count() - 1)
	var ahead: Array = []
	for p in info.get("roof_points", []):
		var prog := Builder.progress_of(path, p)
		if prog > front + 8.0 and prog < front + 50.0:
			ahead.append(p)
	ahead.shuffle()
	for i in mini(int(e.get("drops", 0)), ahead.size() * 2):
		_swarm_drops.append(ahead[i % ahead.size()] + Vector3(randf_range(-2.0, 2.0), 0, randf_range(-2.0, 2.0)))
	var roar_at := Builder.point_at(path, front + 70.0)
	play_sound_at.rpc("swarm_roar", roar_at + Vector3.UP * 6.0, 14.0)
	_swarm_alarm.rpc(String(e.get("speaker", "")), String(e.get("text", "")))
	horde_alert()


@rpc("authority", "call_local", "reliable")
func _swarm_alarm(speaker: String, text: String) -> void:
	if local_player and is_instance_valid(local_player):
		local_player.shake = maxf(local_player.shake, 2.5)
	if text != "":
		hud.show_line(speaker, text)


func _tick_swarm(delta: float) -> void:
	if _swarm_runners <= 0 and _swarm_drops.is_empty():
		return
	_swarm_t -= delta
	if _swarm_t > 0.0 or zombies_root.get_child_count() >= 70:
		return
	_swarm_t = 0.12
	if not _swarm_drops.is_empty():
		spawn_zombie("husk", _swarm_drops.pop_back(), true, {"fast": true})
		return
	var p = spawn_point_for_director(20.0, 70.0, true)
	if p == null:
		p = spawn_point_for_director(15.0, 90.0)
	if p != null:
		spawn_zombie("husk", p, true, {"fast": true})
	_swarm_runners -= 1


@rpc("authority", "call_local", "reliable")
func horde_alert() -> void:
	Sfx.play_ui("scream", -3.0)
	hud.show_center("THE BLOOM STIRS", 2.5)
	if local_player and is_instance_valid(local_player):
		get_tree().create_timer(1.5).timeout.connect(func(): if is_instance_valid(local_player): local_player.bark("horde"))


## Host: a Hexer's sigil. Everyone sees the warning circle; after `delay`
## the host damages whoever is still inside it.
func server_hex_cast(pos: Vector3, radius: float, delay: float, dmg: float) -> void:
	if not multiplayer.is_server():
		return
	var map := get_world_3d().navigation_map
	if _nav_baked and NavigationServer3D.map_get_iteration_id(map) != 0:
		var snap := NavigationServer3D.map_get_closest_point(map, pos)
		if snap.distance_to(pos) < 3.0:
			pos = snap
	_hex_fx.rpc(pos, radius, delay)
	get_tree().create_timer(delay).timeout.connect(func():
		for p in get_players():
			if p.dead:
				continue
			var off: Vector3 = p.global_position - pos
			if Vector2(off.x, off.z).length() < radius and absf(off.y) < 2.5:
				p.receive_damage.rpc_id(p.peer_id, dmg)
				p.receive_knockback.rpc_id(p.peer_id, Vector3.UP * 5.0 + Vector3(off.x, 0, off.z).normalized() * 3.0))


## Everyone: the sigil (a spinning glowing ring that tightens), then the
## eruption (a flash, a pillar of light, a burst of sparks).
@rpc("authority", "call_local", "reliable")
func _hex_fx(pos: Vector3, radius: float, delay: float) -> void:
	var root3 := Node3D.new()
	root3.position = pos + Vector3.UP * 0.05
	fx_root.add_child(root3)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.12
	tm.outer_radius = radius
	tm.rings = 48
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.25, 0.7)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.25, 0.7)
	mat.emission_energy_multiplier = 4.0
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root3.add_child(ring)
	var inner := MeshInstance3D.new() # a second ring that closes in on the first
	inner.mesh = tm
	inner.material_override = mat
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inner.scale = Vector3.ONE * 0.2
	root3.add_child(inner)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.3, 0.7)
	glow.light_energy = 1.5
	glow.omni_range = radius * 2.0
	glow.position = Vector3.UP * 0.6
	root3.add_child(glow)
	Sfx.play_3d("whisper", pos + Vector3.UP, 2.0, 0.1, 40.0)
	var tw := root3.create_tween()
	tw.set_parallel(true)
	tw.tween_property(inner, "scale", Vector3.ONE, delay)
	tw.tween_property(ring, "rotation:y", TAU, delay)
	tw.tween_property(glow, "light_energy", 4.0, delay)
	tw.chain().tween_callback(func():
		Fx.burst(fx_root, pos + Vector3.UP * 0.5, Color(1.0, 0.35, 0.8), 60)
		Sfx.play_3d("blink", pos + Vector3.UP, 6.0, 0.1, 50.0)
		var pillar := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = radius * 0.6
		cm.bottom_radius = radius
		cm.height = 6.0
		pillar.mesh = cm
		var pm := mat.duplicate() as StandardMaterial3D
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm.albedo_color = Color(1.0, 0.3, 0.75, 0.55)
		pillar.material_override = pm
		pillar.position = Vector3.UP * 3.0
		root3.add_child(pillar)
		glow.light_energy = 8.0
		var t2 := root3.create_tween()
		t2.tween_property(pm, "albedo_color:a", 0.0, 0.45)
		t2.parallel().tween_property(glow, "light_energy", 0.0, 0.45)
		t2.tween_callback(root3.queue_free))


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
	if local_player and is_instance_valid(local_player):
		local_player.add_grime(0.012 if not headshot else 0.02)
	if local_player and is_instance_valid(local_player) and randf() < (0.5 if special else 0.12):
		local_player.bark("kill")


## Everyone: a gunship missile left the rail. The pilot hears it go (not
## positional, so it's loud in the cockpit) and sees a bright streak race out
## along the aim line ahead of the real missile's smoke.
@rpc("authority", "call_local", "reliable")
func missile_away(pilot: int, origin: Vector3, aim: Vector3) -> void:
	if local_player == null or not is_instance_valid(local_player) or local_player.peer_id != pilot:
		return
	Sfx.play_ui("rocket_fire", 2.0, 0.05)
	Sfx.play_ui("missile", -2.0, 0.08)
	var streak := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.25
	cap.height = 6.0
	streak.mesh = cap
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(4.0, 2.6, 1.2)
	streak.material_override = m
	fx_root.add_child(streak)
	streak.global_position = origin
	streak.look_at(origin + aim, Vector3.UP if absf(aim.y) < 0.95 else Vector3.RIGHT)
	streak.rotate_object_local(Vector3.RIGHT, PI / 2.0)
	var tw := streak.create_tween()
	tw.tween_property(streak, "global_position", origin + aim * 90.0, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(streak.queue_free)


## Everyone: where a gunship missile landed and what it did. The pilot gets a
## loud impact (not positional), a hit marker, a kill count and a red ring
## on the ground at the impact point so you can see what you hit from the air.
@rpc("authority", "call_local", "reliable")
func _missile_report(pos: Vector3, hits: int, kills: int) -> void:
	if local_player == null or not is_instance_valid(local_player) or not local_player.piloting:
		return
	Sfx.play_ui("explosion", 0.0, 0.05)
	if hits > 0:
		hud.show_hit(kills > 0)
		hud.show_center("MISSILE HIT  -  %d KILLED" % kills if kills > 0 else "MISSILE HIT", 1.6)
	else:
		hud.show_center("MISSED", 1.0)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 9.0
	tm.outer_radius = 10.0
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(1.0, 0.2, 0.1, 0.9) if hits > 0 else Color(1.0, 0.8, 0.3, 0.7)
	rm.no_depth_test = true
	ring.material_override = rm
	fx_root.add_child(ring)
	ring.global_position = pos + Vector3.UP * 0.3
	var tw := ring.create_tween()
	tw.tween_property(rm, "albedo_color:a", 0.0, 2.0)
	tw.tween_callback(ring.queue_free)


## Everyone: a burst of grey smoke and sparks at a missile rail as it fires.
@rpc("authority", "call_local", "unreliable")
func launch_puff(pos: Vector3) -> void:
	Fx.burst(fx_root, pos, Color(1.0, 0.7, 0.35), 24)
	var trail := Fx.smoke_trail(fx_root, Vector3.ZERO, true)
	trail.global_position = pos
	trail.one_shot = true
	trail.explosiveness = 0.9
	trail.amount = 40
	get_tree().create_timer(4.0).timeout.connect(trail.queue_free)


@rpc("any_peer", "call_local", "reliable")
func request_throw(kind: String, origin: Vector3, vel: Vector3) -> void:
	if not multiplayer.is_server():
		return
	_throw_id += 1
	_throw_owner[_throw_id] = Net.sender_id()
	_spawn_throwable.rpc(kind, _throw_id, origin, vel)


@rpc("authority", "call_local", "reliable")
func _spawn_throwable(kind: String, id: int, origin: Vector3, vel: Vector3) -> void:
	var t := ThrowableScript.new()
	t.setup(kind, id, origin, vel, self)
	throw_root.add_child(t)


# ---------------------------------------------------------------- explodable cars

const CAR_HP := 320.0
var _cars: Array = []
var _car_hp: Array = [] # host: hit points per car id (<= 0 = gone up)


## Host: damage a car. Below a third it catches fire and blows a few seconds
## later; at zero it blows at once. Explosions nearby set off chain reactions.
@rpc("any_peer", "call_local", "reliable")
func damage_car(id: int, amount: float) -> void:
	if not multiplayer.is_server() or id < 0 or id >= _cars.size():
		return
	var hp: float = _car_hp[id]
	if hp <= 0.0:
		return
	var was := hp
	hp -= amount
	_car_hp[id] = hp
	if hp <= 0.0:
		_explode_car(id)
	elif was > CAR_HP / 3.0 and hp <= CAR_HP / 3.0:
		_car_burning.rpc(id)
		get_tree().create_timer(randf_range(2.5, 4.0)).timeout.connect(func():
			if _car_hp[id] > 0.0:
				_car_hp[id] = 0.0
				_explode_car(id))


func _explode_car(id: int) -> void:
	_car_hp[id] = 0.0
	var car: Node3D = _cars[id]
	var pos := car.global_position + Vector3.UP * 0.8
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var d: float = z.global_position.distance_to(pos)
		if d < 8.0:
			z.server_damage(lerpf(900.0, 80.0, d / 8.0))
	for p in get_tree().get_nodes_in_group("players"):
		var d: float = p.global_position.distance_to(pos)
		if d < 5.0:
			p.receive_damage.rpc_id(p.peer_id, lerpf(45.0, 8.0, d / 5.0))
	report_noise(pos)
	_car_boom.rpc(id)
	# Chain reaction: neighbouring cars take a beating.
	for j in _cars.size():
		if j != id and _car_hp[j] > 0.0 and (_cars[j] as Node3D).global_position.distance_to(pos) < 7.0:
			get_tree().create_timer(randf_range(0.15, 0.5)).timeout.connect(damage_car.bind(j, CAR_HP * 0.8))


## Everyone: smoke and flames pour out from under the hood.
@rpc("authority", "call_local", "reliable")
func _car_burning(id: int) -> void:
	var car: Node3D = _cars[id]
	var vis: Node3D = car.get_node_or_null("Visual")
	Fx.fire(vis if vis else car, car.global_position + Vector3(0, 0.9, -1.3).rotated(Vector3.UP, car.rotation.y), 0.6)
	var trail := Fx.smoke_trail(vis if vis else car, Vector3(0, 1.0, -1.3), true)
	trail.amount = 60
	Sfx.play_3d("fire", car.global_position, 2.0, 0.05, 40.0)


## Everyone: the car goes up - fireball, the body jumps and lands charred,
## the hood flies open, and it keeps burning.
@rpc("authority", "call_local", "reliable")
func _car_boom(id: int) -> void:
	var car: Node3D = _cars[id]
	car.remove_from_group("cars")
	var pos := car.global_position + Vector3.UP * 0.8
	Fx.big_blast(fx_root, pos)
	Sfx.play_3d("explosion", pos, 14.0, 0.05, 220.0)
	if local_player and is_instance_valid(local_player):
		var d: float = local_player.global_position.distance_to(pos)
		if d < 30.0:
			local_player.shake = maxf(local_player.shake, lerpf(7.0, 1.5, d / 30.0))
	if car.has_method("get_node_or_null") and car.get_node_or_null("Visual"):
		Props.paint_car(car, true)
		var vis: Node3D = car.get_node("Visual")
		var tw := create_tween()
		var tilt := Vector3(randf_range(-0.25, 0.25), 0.0, randf_range(-0.35, 0.35))
		tw.tween_property(vis, "position:y", 1.3, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(vis, "rotation", tilt, 0.22)
		tw.tween_property(vis, "position:y", 0.0, 0.3).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(vis, "rotation", tilt * 0.25, 0.3)
		var hood: Node3D = vis.get_node_or_null("Hood")
		if hood:
			create_tween().tween_property(hood, "rotation:x", -1.9, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		Fx.fire(vis, pos + Vector3.UP * 0.2, 1.1)
	else:
		Fx.fire(car, pos, 1.1)


## Host: a throwable went off.
func server_detonate(kind: String, id: int, pos: Vector3) -> void:
	_detonated.rpc(kind, id, pos)
	if pvp and pvp_match and kind in ["grenade", "shell", "rocket"]:
		pvp_match.explosion(pos, 7.0 if kind == "grenade" else 5.5, 150.0, int(_throw_owner.get(id, 0)))
	_throw_owner.erase(id)
	if kind in ["grenade", "shell", "rocket", "missile"]:
		var blast_r := 6.0 if kind != "missile" else 11.0
		for j in _cars.size():
			if _car_hp[j] > 0.0 and (_cars[j] as Node3D).global_position.distance_to(pos) < blast_r:
				damage_car(j, CAR_HP * (1.2 if kind in ["rocket", "missile"] else 0.7))
	if kind in ["grenade", "shell", "rocket", "missile"]:
		var radius := 7.5 if kind == "grenade" else 5.5
		var top: float = 500.0 if kind == "grenade" else float(Catalog.weapon("ripsaw")["damage"])
		if kind == "rocket":
			radius = float(Catalog.weapon("rocket")["radius"])
			top = float(Catalog.weapon("rocket")["damage"])
		elif kind == "missile": # gunship missile: clears a rooftop
			radius = 10.0
			top = 1200.0
		var hits := 0
		var kills := 0
		for z in get_tree().get_nodes_in_group("zombies"):
			if z.is_dead():
				continue
			var d: float = z.global_position.distance_to(pos)
			if d < radius:
				z.server_damage(lerpf(top, 60.0, d / radius))
				hits += 1
				if z.is_dead():
					kills += 1
		if kind == "missile":
			_missile_report.rpc(pos, hits, kills)
	else:
		_molotov_zones.append([pos, 8.0, 0.0])
	report_noise(pos)


## Mercy General: while the gunship sits on a roof or the pad (and the
## stairwell isn't open yet), no new infected are spawned at it.
var _heli_hold := false

## The Ascent's ice face is a breather: while anyone is on it the director
## sends nobody new, and the infected already about lose interest.
var _climb_hold := false

func _tick_climb_hold() -> void:
	if not multiplayer.is_server() or director == null or not info.has("summit"):
		return
	var hold := false
	for p in get_players():
		if p.get("ice_climbing"):
			hold = true
			break
	if hold != _climb_hold:
		_climb_hold = hold
		director.paused = hold
		if hold:
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead() and z.target != null and is_instance_valid(z.target) and z.target.get("ice_climbing"):
					z.target = null


func _tick_heli_hold() -> void:
	if not multiplayer.is_server() or heli == null or not is_instance_valid(heli) or director == null:
		return
	var hold: bool = heli.grounded and heli.state != HeliScript.State.PARKED and not stair_door_open
	if hold != _heli_hold:
		_heli_hold = hold
		director.paused = hold


## The Thunder Maul's shockwave: a jagged bolt from the sky onto the target,
## a blue ring racing out over the ground, crackling sparks and a thunderclap.
func _storm_fx(pos: Vector3) -> void:
	var blue := Color(0.5, 0.8, 1.0)
	var bolt := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	bolt.mesh = im
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(0.85, 0.95, 1.0)
	bm.emission_enabled = true
	bm.emission = blue
	bm.emission_energy_multiplier = 8.0
	bolt.material_override = bm
	fx_root.add_child(bolt)
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	var p := pos + Vector3(randf_range(-3, 3), 26.0, randf_range(-3, 3))
	for k in 12:
		im.surface_add_vertex(p)
		p = p.lerp(pos, 1.0 / (12 - k)) + Vector3(randf_range(-0.8, 0.8), 0, randf_range(-0.8, 0.8)) * (1.0 - k / 12.0)
	im.surface_add_vertex(pos)
	im.surface_end()
	get_tree().create_timer(0.18).timeout.connect(bolt.queue_free)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 32
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rm.albedo_color = Color(0.5, 0.8, 1.0, 0.9)
	ring.material_override = rm
	fx_root.add_child(ring)
	ring.global_position = Vector3(pos.x, pos.y + 0.15, pos.z)
	ring.scale = Vector3(0.3, 0.2, 0.3)
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(4.8, 0.2, 4.8), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(rm, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(ring.queue_free)
	Fx.burst(fx_root, pos + Vector3.UP * 0.5, blue, 40)
	var l := OmniLight3D.new()
	l.light_color = blue
	l.light_energy = 10.0
	l.omni_range = 14.0
	fx_root.add_child(l)
	l.global_position = pos + Vector3.UP * 2.0
	l.create_tween().tween_property(l, "light_energy", 0.0, 0.35)
	get_tree().create_timer(0.4).timeout.connect(l.queue_free)
	Sfx.play_3d("thunder", pos, 6.0, 0.1, 120.0)
	Sfx.play_3d("slam", pos, 2.0, 0.1, 60.0)


## Mars: Olympus Mons erupts (eruption.gd): cutscene, lava bombs, lava flow.
var eruption: Node3D = null

@rpc("authority", "call_local", "reliable")
func _eruption_start(from_progress: float) -> void:
	if eruption != null or _finished:
		return
	eruption = preload("res://scripts/level/eruption.gd").new()
	add_child(eruption)
	eruption.begin(self, from_progress)


@rpc("authority", "call_local", "reliable")
func lava_bomb(at: Vector3) -> void:
	if eruption and is_instance_valid(eruption):
		eruption.bomb_visual(at)


## Outside on the hull, the tether's the boundary: drift (or jump) too far
## from the deck and it hauls you back to the airlock.
func _eva_tether_limit() -> void:
	var me = local_player
	if me == null or not is_instance_valid(me) or me.dead or cinematic or _airlock_busy:
		return # (cycling, you may already be back in the station booth)
	var ex: Node3D = info["eva"]["exterior"]
	var lp: Vector3 = ex.to_local(me.global_position)
	if absf(lp.x) > 9.0 or absf(lp.z) > 24.5 or lp.y > 16.0 or lp.y < -4.0:
		me.teleport_to(info["eva"]["outside"])
		hud.show_center("TETHER TAUT\nIt hauls you back to the airlock.", 2.0)
		Sfx.play_ui("cloth", 0.0)


## The Longwatch's explosive round bursting where it lands: hurts every
## infected within `radius` (host), shown to everyone.
@rpc("any_peer", "call_local", "reliable")
func request_round_blast(pos: Vector3, radius: float, top: float) -> void:
	if not multiplayer.is_server():
		return
	_round_blast_fx.rpc(pos, radius)
	var shooter := Net.sender_id()
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var d: float = z.global_position.distance_to(pos)
		if d < radius:
			var dir: Vector3 = (z.global_position - pos)
			dir.y = 0.0
			z.server_knock(dir.normalized() if dir.length() > 0.05 else Vector3.FORWARD, lerpf(9.0, 3.0, d / radius), lerpf(top, top * 0.35, d / radius), shooter)
	if pvp and pvp_match:
		pvp_match.explosion(pos, radius, top * 0.4, shooter)
	report_noise(pos)


@rpc("authority", "call_local", "reliable")
func _round_blast_fx(pos: Vector3, radius: float) -> void:
	Fx.explosion(fx_root, pos)
	var ring := _fx_mesh("FX_Shock_Crown", Color(1.0, 0.6, 0.25), 0.9)
	if ring:
		ring.position = pos
		ring.scale = Vector3(0.3, 0.3, 0.3)
		var rt := ring.create_tween().set_parallel(true)
		rt.tween_property(ring, "scale", Vector3(radius, radius * 0.4, radius), 0.25).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		rt.tween_property(ring.material_override, "albedo_color:a", 0.0, 0.3)
		rt.chain().tween_callback(ring.queue_free)
	Sfx.play_3d("explosion", pos, 4.0, 0.1, 150.0)


@rpc("authority", "call_local", "reliable")
func _detonated(kind: String, id: int, pos: Vector3) -> void:
	var t := throw_root.get_node_or_null("T%d" % id)
	if t:
		t.detach_trail(fx_root)
		t.queue_free()
	if kind in ["grenade", "shell", "rocket", "missile"]:
		if kind == "missile":
			Fx.big_blast(fx_root, pos)
			Sfx.play_3d("explosion", pos, 14.0, 0.05, 260.0)
		else:
			Fx.explosion(fx_root, pos)
		if kind == "rocket":
			Fx.explosion(fx_root, pos + Vector3.UP * 0.8)
		if kind != "missile":
			Sfx.play_3d("explosion", pos, 8.0, 0.1, 150.0)
		var shake_r := 45.0 if kind == "missile" else 20.0
		if local_player and is_instance_valid(local_player) and local_player.global_position.distance_to(pos) < shake_r:
			local_player.shake = maxf(local_player.shake, 6.0 if kind in ["grenade", "missile"] else 3.0)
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

## How to fight each infected: a card the first time you see one this session.
const ENEMY_TIPS := {
	"sporer": ["SPORER", "Lobs spore sacs from range and hangs back. Close the distance or flush it with a grenade; don't stand in the green cloud."],
	"needler": ["NEEDLER", "Fires bone needles from 16 m. Break line of sight, then rush it: it's weak up close."],
	"stalker": ["STALKER", "Fast and hits hard. Backpedal and aim centre mass, or slide past it and shoot it in the back."],
	"wisp": ["WISP", "Floating orb-thrower. Small target: aim down sights and tap the head."],
	"phaser": ["PHASER", "Blinks out in violet static and reappears BEHIND you. When it vanishes, turn around."],
	"berserker": ["BERSERKER", "Armoured husk with 4-hit flurries. Don't trade blows: back off while it swings, punish when it stops."],
	"runner": ["DUNE RUNNER", "Sprints at 12 m/s to catch the rig. Shoot them before they reach the sides."],
	"ravager": ["RAVAGER", "Rams vehicles. Focus fire before it closes, or swerve away when it charges."],
	"leaper": ["LEAPER", "Jumps onto the rig's bed. Watch the back and shove them off (Z / middle mouse)."],
	"hexer": ["HEXER", "Casts a glowing sigil under you that erupts a second later: MOVE off the circle, then hunt it down."],
	"skitter": ["SKITTER", "Small packs that swarm. Shotguns, melee and grenades; don't let them surround you."],
	"shellback": ["SHELLBACK", "Bone plate on the front shrugs off shots. Flank it, hit it from behind or use explosives."],
	"listener": ["LISTENER", "Blind, hunts by sound. WALK or crouch past; running, unsuppressed shots and bumping it set it off."],
	"screamer": ["SCREAMER", "Its scream calls the horde. Kill it first, from range, before it opens its mouth."],
}
var _tip_scan := 0.0

func _tick_enemy_tips(delta: float) -> void:
	_tip_scan -= delta
	if _tip_scan > 0.0 or cinematic or local_player == null or not is_instance_valid(local_player):
		return
	_tip_scan = 0.5
	if not Game.has_meta("seen_enemies"):
		Game.set_meta("seen_enemies", {})
	var seen: Dictionary = Game.get_meta("seen_enemies")
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for z in get_tree().get_nodes_in_group("zombies"):
		var zt := String(z.get("zombie_type"))
		if not ENEMY_TIPS.has(zt) or seen.has(zt) or z.is_dead():
			continue
		var at: Vector3 = z.global_position + Vector3.UP
		if at.distance_to(cam.global_position) > 30.0 or cam.is_position_behind(at):
			continue
		seen[zt] = true
		var tip: Array = ENEMY_TIPS[zt]
		hud.enemy_tip(String(tip[0]), String(tip[1]))
		break


func _process(delta: float) -> void:
	_tick_heli_hold()
	_tick_climb_hold()
	_tick_ice_seal()
	_tick_enemy_tips(delta)
	_tick_glare()
	_tick_lightning(delta)
	_tick_station(delta)
	_tick_body_pool(delta)
	_process_eva()
	_tick_airlock(delta)
	_tick_thermal(delta)
	_tick_indoor(delta)
	_tick_blizzard(delta)
	_tick_creep(delta)
	_tick_survivors(delta)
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
	if weather and cam:
		weather.global_position = cam.global_position + Vector3(0, 4, 0)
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


## Kestrel Station: loose cargo drifts and tumbles, emergency lamps stutter.
var _station_t := 0.0
func _tick_station(delta: float) -> void:
	if not chapter.get("space", false):
		return
	_station_t += delta
	for n in get_tree().get_nodes_in_group("drift"):
		var nd := n as Node3D
		nd.rotate_object_local(Vector3(0.3, 1.0, 0.2).normalized(), delta * 0.25)
		nd.position.y += sin(_station_t * 0.7 + nd.position.z) * delta * 0.15
	for l in get_tree().get_nodes_in_group("flicker"):
		var light := l as OmniLight3D
		var on := fmod(_station_t * 1.3 + light.position.z * 0.37, 2.2) < 1.5 or randf() < 0.03
		light.light_energy = 2.6 if on else 0.15


## The scare sting (a ringing chord): quiet, and at most once every 40 s.
var _sting_ms := -100000
func _sting() -> void:
	var now := Time.get_ticks_msec()
	if now - _sting_ms < 40000:
		return
	_sting_ms = now
	Sfx.play_ui("scare_sting", -9.0)


# ---------------------------------------------------------------- Kestrel EVA

var eva_state := 0 # 0 not started, 1 outside welding, 2 done
var _welds_done := 0
var _tether: MeshInstance3D


## Everyone: the harness clips on and the helmet seals, in first person and
## with control kept: the visor frame fades in and its readout boots up.
@rpc("authority", "call_local", "reliable")
func _eva_suit_up() -> void:
	var me = local_player
	if me and is_instance_valid(me):
		_eva_prev_tp = me.third_person
		me.third_person = false
		Sfx.play_ui("cloth", -2.0)
		get_tree().create_timer(0.5).timeout.connect(func():
			_put_harness_on(me)
			Sfx.play_ui("mag_in", -2.0))
	get_tree().create_timer(1.1).timeout.connect(func():
		Sfx.play_ui("helmet_click", 0.0)
		_visor_on())
	hud.show_line("VESPER", "Harness on, clip the chest strap, seal the helmet. Good. Into the airlock, I'll cycle it when you're all in.")
	set_objective_text("Step into the airlock")


## Host: the airlock watcher. Going out, it cycles once every survivor still
## standing is inside the corridor booth; coming back, once they're all down
## in the lock under the hatch. Anyone who isn't there after a while is
## brought in, so a co-op squad can't get stuck waiting on one player.
var _airlock_phase := "" # host: "", "out_wait", "in_wait" or "cycling"
var _airlock_busy := false # everyone: a cycle is running
var _airlock_wait := 0.0
const AIRLOCK_GRACE := 35.0

func _tick_airlock(delta: float) -> void:
	if not multiplayer.is_server() or _airlock_phase == "" or _airlock_phase == "cycling" or not info.has("eva"):
		return
	_airlock_wait += delta
	var booth: Dictionary = info["eva"]["booth_in" if _airlock_phase == "out_wait" else "booth_out"]
	if _airlock_phase == "out_wait" and _airlock_wait < 2.6:
		return # the door is still opening
	var bx: Transform3D = (booth["node"] as Node3D).global_transform
	var all_in := true
	var k := 0
	for p in get_players():
		if p.dead or p.downed:
			continue
		if not _in_booth(bx, p.global_position):
			all_in = false
			if _airlock_wait > AIRLOCK_GRACE: # bring the straggler in
				p.teleport_to.rpc_id(p.peer_id, bx * Vector3(-0.6 + (k % 3) * 0.6, 0.1, 0.6))
				k += 1
	if all_in:
		_airlock_phase = "cycling"
		_airlock_cycle.rpc(_welds_done >= info["eva"]["welds"].size())


## Inside a booth's chamber or its shaft, but not up in the hatch (its lid
## swings through there).
func _in_booth(bx: Transform3D, pos: Vector3) -> bool:
	var lp := bx.affine_inverse() * pos
	var hw: float = Builder.AIRLOCK_ROOM.x * 0.5
	var hd: float = Builder.AIRLOCK_ROOM.z * 0.5
	return absf(lp.x) < hw and lp.z > -hd and lp.z < hd and lp.y > -0.5 and lp.y < Builder.AIRLOCK_RISE - 0.6


@rpc("authority", "call_local", "reliable")
func _airlock_door(open: bool) -> void:
	var door: Node3D = info["eva"]["booth_in"]["door"]
	var x := 1.45 if open else 0.0
	create_tween().tween_property(door, "position:x", x, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	Sfx.play_3d("door", door.global_position, -2.0)


## Everyone: the cycle, played on both booths at once (they're identical):
## the inner door (or the hatch) shuts, the light goes red, the air is pumped
## out with frost mist and the panel counting down (or back in, counting up),
## and while everything is shut you're carried to the other booth, standing
## and facing exactly as you were. Then the hatch opens onto space (or the
## inner door onto the station). No camera change, no fade.
@rpc("authority", "call_local", "reliable")
func _airlock_cycle(returning: bool) -> void:
	_airlock_busy = true
	var e: Dictionary = info["eva"]
	var bi: Dictionary = e["booth_in"]
	var bo: Dictionary = e["booth_out"]
	var booths := [bi, bo]
	var tw := create_tween()
	if returning:
		tw.tween_callback(func():
			for b in booths:
				var lt := create_tween()
				lt.tween_property(b["wheel"], "rotation:y", 0.0, 0.01)
				lt.tween_property(b["lid"], "rotation:x", 0.0, 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
				lt.tween_property(b["wheel"], "rotation:y", -TAU * 1.5, 0.8)
			Sfx.play_ui("door", -2.0)
			hud.show_line("VESPER", "Hatch is shut. Repressurising."))
		tw.tween_interval(1.3)
	else:
		tw.tween_callback(func():
			create_tween().tween_property(bi["door"], "position:x", 0.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			Sfx.play_ui("door", -3.0))
		tw.tween_interval(1.1)
	tw.tween_callback(func():
		Sfx.play_ui("bolt_up", -4.0)
		_carry_local_between(bo if returning else bi, bi if returning else bo)
		for b in booths:
			_booth_alarm(b, true)
			(b["mist"] as CPUParticles3D).emitting = not returning
		Sfx.play_ui("pump", -2.0)
		Sfx.play_ui("vent_hiss", -6.0))
	tw.tween_method(func(f: float):
		var pr := lerpf(0.0, 101.3, f) if returning else lerpf(101.3, 0.0, f)
		for b in booths:
			(b["panel"] as Label3D).text = ("REPRESSURISING" if returning else "DEPRESSURISING") + "\n%05.1f kPa" % pr, 0.0, 1.0, 3.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		for b in booths:
			(b["mist"] as CPUParticles3D).emitting = false
			(b["panel"] as Label3D).text = ("PRESSURE EQUAL\nINNER DOOR OPEN" if returning else "VACUUM\nOUTER HATCH OPEN")
		Sfx.play_ui("bolt_up", -6.0))
	if returning:
		tw.tween_callback(func():
			for b in booths:
				_booth_alarm(b, false)
			create_tween().tween_property(bi["door"], "position:x", 1.45, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			Sfx.play_ui("door", -2.0)
			_airlock_busy = false
			_eva_end())
	else:
		# The hatch unlocks (the wheel spins) and swings open onto space.
		tw.tween_callback(func():
			for b in booths:
				var lt := create_tween()
				lt.tween_property(b["wheel"], "rotation:y", TAU * 1.5, 0.8).set_trans(Tween.TRANS_SINE)
				lt.tween_property(b["lid"], "rotation:x", -1.9, 1.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			Sfx.play_ui("ads", -2.0))
		tw.tween_interval(0.9)
		tw.tween_callback(func():
			for b in booths:
				_booth_alarm(b, false, Color(1.0, 0.6, 0.15))
			_airlock_busy = false
			_eva_begin())


## The booth's light strips and lamp: red and pulsing while it cycles.
func _booth_alarm(b: Dictionary, on: bool, idle: Color = Color(0.85, 0.92, 1.0)) -> void:
	var lamp: OmniLight3D = b["lamp"]
	var col := Color(1.0, 0.12, 0.08) if on else idle
	lamp.light_color = col
	lamp.light_energy = 1.6 if on else 1.3
	for st in b["strips"]:
		for m in (st as Node).find_children("*", "MeshInstance3D", true, false) + ([st] if st is MeshInstance3D else []):
			(m as GeometryInstance3D).material_override = Mat.emissive(col, 3.0 if on else 2.5)


## This peer's survivor, from booth a to booth b: same spot, same facing.
func _carry_local_between(a: Dictionary, b: Dictionary) -> void:
	var me = local_player
	if me == null or not is_instance_valid(me) or me.dead:
		return
	var ax: Transform3D = (a["node"] as Node3D).global_transform
	if not _in_booth(ax, me.global_position):
		return # not in it (left behind, downed outside): the host's watcher handled them
	me.carry_between(ax, (b["node"] as Node3D).global_transform)


var _visor: CanvasLayer
var _space_spawn_t := 0.0
var _breath_t := 0.0

## The helmet visor: a curved frame and a faint readout while suited.
func _visor_on() -> void:
	if _visor:
		return
	_visor = CanvasLayer.new()
	_visor.layer = 5
	add_child(_visor)
	var vr := ColorRect.new()
	vr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vm := ShaderMaterial.new()
	var vsh := Shader.new()
	vsh.code = "shader_type canvas_item;\nvoid fragment() {\n\tvec2 p = (UV - 0.5) * vec2(1.6, 1.0);\n\tfloat r = length(p);\n\tfloat frame = smoothstep(0.66, 0.78, r);\n\tfloat glint = smoothstep(0.02, 0.0, abs(UV.x + UV.y * 0.4 - 0.25)) * 0.05;\n\tfloat scan = step(0.995, fract(UV.y * 3.0 - TIME * 0.2)) * 0.04;\n\tCOLOR = vec4(mix(vec3(0.6, 0.9, 1.0) * (glint + scan), vec3(0.01, 0.012, 0.015), frame), max(frame * 0.97, glint + scan));\n}"
	vm.shader = vsh
	vr.material = vm
	_visor.add_child(vr)
	var read := Label.new()
	read.name = "Readout"
	read.text = "O2 96%   SUIT 100%   SEAL OK"
	read.add_theme_font_size_override("font_size", 15)
	read.add_theme_color_override("font_color", Color(0.4, 0.95, 1.0, 0.8))
	read.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	read.offset_top = -120
	read.offset_left = -200
	read.offset_right = 200
	read.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_visor.add_child(read)
	# The helmet boots up: the frame fades in, the readout types itself out.
	vr.modulate.a = 0.0
	read.visible_ratio = 0.0
	var vt := _visor.create_tween()
	vt.tween_property(vr, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)
	vt.parallel().tween_property(read, "visible_ratio", 1.0, 1.1).set_delay(0.35)


@rpc("authority", "call_local", "reliable")
func _eva_begin() -> void:
	eva_state = 1
	_visor_on()
	var rd = _visor.get_node_or_null("Readout")
	if rd:
		(rd as Label).text = "O2 96%   SUIT 100%   TETHER LOCKED"
	var e: Dictionary = info["eva"]
	e["harness"].enabled = false
	# The hatch is open above you: climb the ladder out onto the hull.
	var me = local_player
	if me and is_instance_valid(me):
		_put_harness_on(me) # (anyone brought in late)
	Sfx.play_ui("breath", -8.0, 0.1)
	hud.key_hint("Climb the ladder out through the hatch (W).", 6.0)
	set_objective_text("Weld the hull breaches shut (0/%d)" % e["welds"].size())
	hud.show_line("VESPER", "Hatch is open. Clip in up top, you're on a line, you won't drift off. Find the venting panels and torch them shut.")
	# A tether from your harness back to the airlock.
	_tether = MeshInstance3D.new()
	_tether.mesh = ImmediateMesh.new()
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color(1.0, 0.6, 0.15)
	_tether.material_override = tm
	fx_root.add_child(_tether)


@rpc("authority", "call_local", "reliable")
func _eva_welded(index: int) -> void:
	var w: Dictionary = info["eva"]["welds"][index]
	if not w["node"].enabled:
		return
	w["node"].enabled = false
	w["fx"].emitting = false
	(w["light"] as OmniLight3D).light_energy = 0.0
	w["crack"].material_override = Mat.flat(Color(0.35, 0.36, 0.4), 0.3, 0.8) # a fresh weld seam
	_welds_done += 1
	Sfx.play_ui("beacon", -6.0)
	var total: int = info["eva"]["welds"].size()
	set_objective_text("Weld the hull breaches shut (%d/%d)" % [_welds_done, total])
	if _welds_done >= total:
		hud.show_line("VESPER", "Pressure's holding! Back down the hatch into the airlock, the command deck is past that door.")
		hud.show_center("HULL SEALED", 2.5)
		set_objective_text("Climb back down the hatch into the airlock")


@rpc("authority", "call_local", "reliable")
func _eva_end() -> void:
	eva_state = 2
	if local_player and is_instance_valid(local_player):
		local_player.third_person = _eva_prev_tp
		_strip_harness(local_player)
	if _visor:
		_visor.queue_free()
		_visor = null
	if _tether:
		_tether.queue_free()
		_tether = null
	var e: Dictionary = info["eva"]
	_blockades_open[float(e["blockade"])] = true
	for bl in info["blockades"]:
		if float(bl["at"]) == float(e["blockade"]) and is_instance_valid(bl["node"]):
			var node: Node3D = bl["node"]
			var tw := create_tween()
			tw.tween_property(node, "position:y", node.position.y + 6.5, 3.0).set_trans(Tween.TRANS_SINE)
			tw.tween_callback(node.queue_free)
	set_objective_text("Reach the command deck and engage the warp drive")
	if multiplayer.is_server():
		_airlock_phase = ""
		director.paused = false
		for z in get_tree().get_nodes_in_group("zombies"): # whatever was still drifting round the hull
			if z._space_drift and not z.is_dead():
				z.server_damage(99999.0)
		get_tree().create_timer(3.5).timeout.connect(_bake_navigation)
		# Back inside, and the noise drew them: a horde through the opening shutter.
		get_tree().create_timer(4.5).timeout.connect(func():
			if not _finished:
				_start_swarm({"count": 14, "speaker": "VESPER", "text": "Contacts! The whole deck heard you, they're coming through the shutter!"}, float(info["eva"]["blockade"]) - 20.0))


## Kestrel: the way past the breach shutter. Before: the harness rack (with
## a one-time hint when you reach the shutter). Outside: the next breach,
## via the ladder for the ones up on the dorsal deck.
var _eva_hinted := false

func _eva_waypoint(me) -> Dictionary:
	var e: Dictionary = info["eva"]
	var orange := Color(1.0, 0.6, 0.15)
	if eva_state == 0 and e["harness"].enabled:
		var hp: Vector3 = (e["harness"] as Node3D).global_position
		if me.global_position.distance_to(hp) < 70.0:
			if not _eva_hinted and me.global_position.distance_to(hp) < 18.0:
				_eva_hinted = true
				hud.key_hint("The door's sealed: the hull is breached outside.   Go to the ORANGE HARNESS RACK and press E to suit up and go out.", 12.0)
				hud.show_line("VESPER", "That shutter won't open with the hull venting. Harness rack, on your left. Suit up and go seal it from outside.")
			return {"pos": hp + Vector3.UP * 0.9, "label": "EVA HARNESS  (E)  -  OPENS THE WAY", "color": orange}
	if eva_state == -1 and _airlock_phase != "cycling":
		var bn: Node3D = e["booth_in"]["node"]
		return {"pos": bn.global_transform * Vector3(0, 1.4, 0), "label": "AIRLOCK", "color": orange}
	if eva_state == 1 and _welds_done >= e["welds"].size():
		var bo: Node3D = e["booth_out"]["node"]
		return {"pos": bo.global_transform * Vector3(0, Builder.AIRLOCK_RISE + 0.6, 0), "label": "AIRLOCK HATCH  -  CLIMB DOWN (S)", "color": orange}
	if eva_state == 1:
		var ex: Node3D = e["exterior"]
		var lp: Vector3 = ex.to_local(me.global_position)
		for w in e["welds"]:
			var node: Node3D = w["node"]
			if not node.enabled:
				continue
			var wl: Vector3 = ex.to_local(node.global_position)
			if wl.y > 3.0 and lp.y < 3.0 and e.has("ladder"):
				return {"pos": (e["ladder"] as Vector3) + Vector3.UP * 1.5, "label": "LADDER UP", "color": orange}
			return {"pos": node.global_position + Vector3.UP * 0.6, "label": "WELD THE BREACH  (hold E)", "color": orange}
	return {}


var _eva_prev_tp := false

## An orange EVA harness on the body: shoulder straps, chest buckle, belt and
## the tether reel on the hip (removed when you come back in).
func _put_harness_on(me) -> void:
	if me == null or not is_instance_valid(me) or me.body == null or me.body.get("spine") == null:
		return
	var sp: Node3D = me.body.spine
	if sp.get_node_or_null("EvaHarness"):
		return
	var h := Node3D.new()
	h.name = "EvaHarness"
	sp.add_child(h)
	var strap := Mat.flat(Color(1.0, 0.55, 0.1), 0.5, 0.1)
	var steel := Mat.flat(Color(0.7, 0.72, 0.75), 0.3, 0.9)
	for sx in [-1.0, 1.0]:
		Props.box(h, Vector3(sx * 0.11, 0.32, -0.15), Vector3(0.06, 0.5, 0.02), strap, false) # over the chest
		Props.box(h, Vector3(sx * 0.11, 0.32, 0.15), Vector3(0.06, 0.5, 0.02), strap, false) # down the back
		Props.box(h, Vector3(sx * 0.11, 0.58, 0.0), Vector3(0.06, 0.02, 0.32), strap, false) # over the shoulder
	Props.box(h, Vector3(0, 0.3, -0.17), Vector3(0.12, 0.09, 0.04), steel, false) # buckle
	Props.box(h, Vector3(0, 0.02, 0), Vector3(0.4, 0.06, 0.34), strap, false) # belt
	Props.cylinder(h, Vector3(0.2, 0.02, 0.05), 0.07, 0.08, steel) # tether reel
	# Part of the body: hidden (shadow only) in first person, like the rest of it.
	for m in h.find_children("*", "MeshInstance3D", true, false):
		me.body.meshes.append(m)
		(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if me._tp_shown else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


func _strip_harness(me) -> void:
	if me and is_instance_valid(me) and me.body and me.body.get("spine") != null:
		var h = (me.body.spine as Node3D).get_node_or_null("EvaHarness")
		if h:
			for m in (h as Node).find_children("*", "MeshInstance3D", true, false):
				me.body.meshes.erase(m)
			h.queue_free()


func _process_eva() -> void:
	if eva_state == 1:
		_eva_tether_limit()
		_breath_t -= get_process_delta_time()
		if _breath_t <= 0.0:
			_breath_t = 3.2
			Sfx.play_ui("breath", -10.0, 0.1)
		# Host: the infected outside the hull drift in at you while you weld.
		if multiplayer.is_server():
			_space_spawn_t -= get_process_delta_time()
			if _space_spawn_t <= 0.0:
				_space_spawn_t = 7.0
				var alive := 0
				for z in get_tree().get_nodes_in_group("zombies"):
					if not z.is_dead() and z._space_drift:
						alive += 1
				if alive < 6:
					var ex: Node3D = info["eva"]["exterior"]
					for i in 2:
						var local := Vector3(randf_range(-14.0, 14.0), 2.5, randf_range(-22.0, 22.0))
						local.x = signf(local.x) * maxf(absf(local.x), 10.0) # from off the edges of the hull
						spawn_zombie(["husk", "stalker"][randi() % 2], ex.to_global(local), true, {"space_drift": true})
	if _tether == null or local_player == null or not is_instance_valid(local_player):
		return
	var im := _tether.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	var a: Vector3 = info["eva"]["anchor"]
	var b: Vector3 = local_player.global_position + Vector3.UP * 1.0
	for i in 17: # a slack curve
		var t := i / 16.0
		im.surface_add_vertex(a.lerp(b, t) + Vector3.UP * sin(t * PI) * 0.8)
	im.surface_end()


# ---------------------------------------------------------------- warp jump

## The Long Night for the story cutscenes: the dropship hull (pod.glb) scaled
## up to a transfer ship, with engine glow, an engine light and an exhaust
## trail. Its nose is -Z. Returns {"node", "glow", "light", "trail"}.
func _long_night(scale_k: float = 2.2) -> Dictionary:
	var k := Humanoid.kit("res://assets/models/pod.glb")
	var ship := Node3D.new()
	add_child(ship)
	var hull := _pod_part(k, "Dropship_0", ship)
	hull.scale = Vector3.ONE * scale_k
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(0.5, 0.85, 1.0)
	glow.emission_enabled = true
	glow.emission = Color(0.4, 0.8, 1.0)
	glow.emission_energy_multiplier = 0.0
	for sx in [-1.0, 1.0]:
		var e := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.1 * scale_k * 0.5
		cm.bottom_radius = 1.1 * scale_k * 0.5
		cm.height = 0.3
		e.mesh = cm
		e.material_override = glow
		e.rotation.x = PI * 0.5
		e.position = Vector3(sx * 2.4 * scale_k * 0.5, 0.4 * scale_k, 11.2 * scale_k)
		ship.add_child(e)
	var light := OmniLight3D.new()
	light.light_color = Color(0.5, 0.85, 1.0)
	light.light_energy = 0.0
	light.omni_range = 40.0
	light.position = Vector3(0, 0.5 * scale_k, 13.0 * scale_k)
	ship.add_child(light)
	var trail := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 8.0
	pm.initial_velocity_min = 20.0
	pm.initial_velocity_max = 30.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 2.0
	pm.scale_max = 4.0
	var g := Gradient.new()
	g.set_color(0, Color(1.5, 2.2, 3.0, 1.0))
	g.set_color(1, Color(0.2, 0.3, 0.5, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	trail.process_material = pm
	trail.amount = 200
	trail.lifetime = 1.2
	trail.local_coords = false
	trail.emitting = false
	trail.visibility_aabb = AABB(Vector3(-600, -600, -600), Vector3(1200, 1200, 1200))
	var q := QuadMesh.new()
	q.size = Vector2(1.5, 1.5)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.vertex_color_use_as_albedo = true
	q.material = qm
	trail.draw_pass_1 = q
	trail.position = Vector3(0, 0.4 * scale_k, 12.0 * scale_k)
	ship.add_child(trail)
	return {"node": ship, "glow": glow, "light": light, "trail": trail}


## Kestrel's ending (it always plays in full): from outside the station, the
## Long Night's docking clamps let go, it backs off the ring, the engines
## light, and it blasts away and jumps to warp, a streak of light toward Mars.
func _play_warp() -> void:
	cinematic = true
	var lines: Array = chapter.get("outro", [])
	var L := float(info.get("length", 100.0))
	var end_p: Vector3 = Builder.point_at(path, L)
	var fwd: Vector3 = Builder.dir_at(path, L)
	var side := Vector3(-fwd.z, 0, fwd.x)
	var dock := end_p + side * 45.0 + Vector3.UP * 8.0
	var ln := _long_night()
	var ship: Node3D = ln["node"]
	var glow: StandardMaterial3D = ln["glow"]
	var elight: OmniLight3D = ln["light"]
	var trail: GPUParticles3D = ln["trail"]
	ship.global_position = dock
	ship.look_at(dock + fwd, Vector3.UP) # nose along the station's long axis
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = WARP_SHADER
	sm.shader = sh
	sm.set_shader_parameter("amount", 0.0)
	rect.material = sm
	layer.add_child(rect)
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(flash)
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 6000.0
	add_child(cam)
	cam.current = true
	var hum: AudioStreamPlayer = Sfx.make_loop_player("drone", -8.0)
	add_child(hum)
	var line_at := [0.3, 3.6, 7.2, 12.6, 16.6]
	var li := 0
	var T := 21.0
	var t := 0.0
	var lit := false
	var jumped := false
	var pos := dock
	var vel := 0.0
	while t < T:
		var dt := get_process_delta_time()
		t += dt
		# 0-3.5 s: docked. 3.5-6.5: drifting back off the ring. 6.5-12: engines, accelerating. 12-13.5: warp.
		if t > 3.5 and t < 6.5:
			pos += side * 2.0 * dt
		elif t >= 6.5 and t < 12.0:
			if not lit:
				lit = true
				trail.emitting = true
				Sfx.play_ui("rocket_fire", 4.0)
			vel += 26.0 * dt
			pos += fwd * vel * dt
			glow.emission_energy_multiplier = minf(glow.emission_energy_multiplier + dt * 6.0, 12.0)
			elight.light_energy = minf(elight.light_energy + dt * 4.0, 8.0)
		elif t >= 12.0 and not jumped:
			jumped = true
			Sfx.play_ui("big_blast" if Sfx.streams.has("big_blast") else "explosion", 0.0)
		if jumped:
			var w := clampf((t - 12.0) / 1.2, 0.0, 1.0)
			vel += 900.0 * dt
			pos += fwd * vel * dt
			ship.scale = Vector3(1.0, 1.0, 1.0 + w * 10.0) # stretched into a streak
			sm.set_shader_parameter("amount", clampf((t - 12.0) / 2.0, 0.0, 1.0))
			flash.color.a = clampf(1.0 - absf(t - 12.6) * 2.0, 0.0, 0.9)
			if t > T - 2.0:
				flash.color = Color(0, 0, 0, clampf((t - (T - 2.0)) / 1.6, 0.0, 1.0))
		ship.global_position = pos
		# The camera: a wide shot from off the ring, then chasing beside the ship.
		var cpos: Vector3
		var clook: Vector3
		if t < 6.5:
			cpos = dock + side * 34.0 - fwd * 30.0 + Vector3.UP * 10.0
			clook = ship.global_position
		elif not jumped:
			cpos = ship.global_position + side * 26.0 + fwd * -18.0 + Vector3.UP * 7.0
			clook = ship.global_position + fwd * 10.0
		else:
			cpos = cam.global_position
			clook = cam.global_position + fwd * 100.0
		cam.global_position = cam.global_position.lerp(cpos, minf(dt * 2.5, 1.0)) if t > 0.1 else cpos
		if cam.global_position.distance_to(clook) > 0.5:
			cam.look_at(clook, Vector3.UP)
		while li < lines.size() and li < line_at.size() and t >= float(line_at[li]):
			hud.show_line(String(lines[li][0]), String(lines[li][1]))
			Sfx.play_voice(String(lines[li][0]), String(lines[li][1]))
			li += 1
		await get_tree().process_frame
	hum.queue_free()
	if multiplayer.is_server():
		_complete()


## The story so far: four narrated title cards over black, before Chapter 1.
## reveal: fade the black out at the end. The pod intro follows straight on
## from black, so it passes false: fading out showed the bare spawn view
## and HUD for a moment between the two.
func _play_prologue(reveal: bool = true) -> void:
	cinematic = true
	var layer := CanvasLayer.new()
	layer.layer = 70
	add_child(layer)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(black)
	var UI = preload("res://scripts/ui/ui_theme.gd")
	var head := UI.label("PROLOGUE", 18, Color(0.35, 0.95, 1.0))
	layer.add_child(head)
	head.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	head.offset_top = 120
	head.offset_left = -300
	head.offset_right = 300
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var text := UI.label("", 30, Color(0.9, 0.92, 0.95))
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(text)
	text.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	text.offset_left = -560
	text.offset_right = 560
	text.offset_top = -120
	text.offset_bottom = 120
	var hint := UI.label("SPACE to skip", 14, Color(0.6, 0.65, 0.7))
	layer.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.offset_left = -200
	hint.offset_top = -50
	add_child(Sfx.make_loop_player("drone", -14.0))
	for line in Campaign.PROLOGUE:
		text.text = String(line[1])
		text.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(text, "modulate:a", 1.0, 0.8)
		Sfx.play_voice(String(line[0]), String(line[1]))
		var dur := clampf(String(line[1]).length() * 0.065, 4.5, 9.0)
		var t := 0.0
		var skip := false
		while t < dur:
			t += get_process_delta_time()
			if Input.is_action_just_pressed("jump"):
				skip = true
				break
			await get_tree().process_frame
		if skip:
			break
	var tw2 := create_tween()
	if reveal:
		tw2.tween_property(black, "color:a", 0.0, 0.6)
	tw2.parallel().tween_property(text, "modulate:a", 0.0, 0.4)
	tw2.parallel().tween_property(head, "modulate:a", 0.0, 0.4)
	tw2.parallel().tween_property(hint, "modulate:a", 0.0, 0.4)
	await tw2.finished
	layer.queue_free()
	if reveal:
		cinematic = false


## Finale intro: the Long Night drops out of warp over Mars and sets down.
## You're left in the cargo bay to lower the ramp yourself (E at the door).
func _warp_intro_sequence() -> void:
	cinematic = true
	var lines: Array = chapter.get("cutscene", [])
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = WARP_SHADER
	sm.shader = sh
	rect.material = sm
	layer.add_child(rect)
	var fade := ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(fade)
	var cam := Camera3D.new()
	cam.fov = 72.0
	cam.far = 4000.0
	add_child(cam)
	cam.current = true
	var door: Vector3 = (info["start_door"] as Node3D).global_position
	var dir := Builder.dir_at(path, 0.0)
	var land := door - dir * 4.0
	var s0 := land + Vector3.UP * 380.0 - dir * 420.0
	var s1 := land + Vector3.UP * 7.0 - dir * 3.0
	var rumble: AudioStreamPlayer = Sfx.make_loop_player("wind", -10.0)
	add_child(rumble)
	Sfx.play_ui("rocket_fire", 2.0)
	# The Long Night itself, hit on the way in: burning, trailing smoke, and
	# coming down hard on the plateau next to the outpost.
	var ln := _long_night(2.0)
	var ship: Node3D = ln["node"]
	(ln["trail"] as GPUParticles3D).emitting = true
	var ppm: ParticleProcessMaterial = (ln["trail"] as GPUParticles3D).process_material
	var fg := Gradient.new()
	fg.set_color(0, Color(3.0, 1.3, 0.3, 1.0))
	fg.set_color(1, Color(0.1, 0.08, 0.08, 0.0))
	var fgt := GradientTexture1D.new()
	fgt.gradient = fg
	ppm.color_ramp = fgt
	ppm.initial_velocity_min = 6.0
	ppm.initial_velocity_max = 12.0
	ppm.spread = 25.0
	(ln["trail"] as GPUParticles3D).lifetime = 3.0
	(ln["glow"] as StandardMaterial3D).emission = Color(1.0, 0.45, 0.15)
	(ln["glow"] as StandardMaterial3D).emission_energy_multiplier = 8.0
	(ln["light"] as OmniLight3D).light_color = Color(1.0, 0.5, 0.2)
	(ln["light"] as OmniLight3D).light_energy = 6.0
	Fx.fire(ship, Vector3(3.0, 2.0, 6.0), 2.0).scale = Vector3.ONE * 2.5
	var crash := land + dir * 18.0
	var c0 := crash + Vector3.UP * 300.0 - dir * 380.0
	var T := 16.0
	var t := 0.0
	var li := 0
	var line_at := [0.2, 3.2, 8.0, 12.2]
	var landed := false
	while t < T:
		var dt := get_process_delta_time()
		t += dt
		sm.set_shader_parameter("amount", clampf(1.0 - t / 2.4, 0.0, 1.0))
		var k := clampf((t - 1.8) / 11.4, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * (0.25 * (1.0 - e) + (0.4 if absf(t - 13.2) < 0.6 else 0.0))
		# The ship dives in ahead of the camera, nose down, and slams in at 13.2 s.
		var sk := clampf((t - 1.0) / 12.2, 0.0, 1.0)
		var se := sk * sk * (3.0 - 2.0 * sk)
		var sp: Vector3 = c0.lerp(crash + Vector3.UP * 2.5, se) + Vector3(sin(t * 3.1), sin(t * 2.3) * 0.6, 0) * (1.0 - se) * 3.0
		if t > 13.2: # skidding to a stop
			sp = crash + Vector3.UP * 2.0 + dir * minf((t - 13.2) * 9.0 * (1.0 - (t - 13.2) / 4.0), 12.0)
		var ahead: Vector3 = sp + (crash - c0).normalized() if t <= 13.2 else sp + dir
		if sp.distance_to(ahead) > 0.01:
			ship.global_position = sp
			ship.look_at(ahead, Vector3.UP)
			ship.rotate_object_local(Vector3.FORWARD, sin(t * 1.7) * 0.25 * (1.0 - se))
		var chase := sp - (crash - c0).normalized() * 70.0 + Vector3.UP * 22.0 if t < 13.2 else crash - dir * 55.0 + Vector3.UP * 16.0 + Vector3(-dir.z, 0, dir.x) * 25.0
		cam.global_position = (s0.lerp(s1, e) if t < 1.0 else cam.global_position.lerp(chase, minf(dt * 2.0, 1.0))) + jitter
		cam.look_at(ship.global_position + Vector3.UP * 2.0, Vector3.UP)
		while li < lines.size() and li < line_at.size() and t >= float(line_at[li]):
			hud.show_line(String(lines[li][0]), String(lines[li][1]))
			Sfx.play_voice(String(lines[li][0]), String(lines[li][1]))
			li += 1
		if t > 13.2 and not landed:
			landed = true
			Sfx.play_ui("slam", 4.0)
			Sfx.play_ui("thunder", -2.0)
			Sfx.play_ui("big_blast" if Sfx.streams.has("big_blast") else "explosion", 2.0)
			Fx.burst(fx_root, crash, Color(0.8, 0.5, 0.3), 160)
			Fx.fire(fx_root, crash + Vector3.UP * 1.0, 6.0).scale = Vector3.ONE * 4.0
		if t > T - 1.4:
			fade.color.a = clampf((t - (T - 1.4)) / 1.2, 0.0, 1.0)
		await get_tree().process_frame
	cam.queue_free()
	rumble.queue_free()
	ship.queue_free() # from here on you're inside it: the cargo bay
	if local_player and is_instance_valid(local_player):
		local_player.camera.current = true
	cinematic = false
	hud.show_intro(chapter)
	hud.set_objective("Grab weapons from the locker, then lower the cargo ramp (E at the ramp control)")
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 0.0, 1.0)
	tw.tween_callback(layer.queue_free)


## Finale ending: the warhead goes down the dig shaft and Mars comes apart,
## seen from the Long Night as it climbs away. Then the ending screen.
func _play_cracker() -> void:
	cinematic = true
	var lines: Array = chapter.get("outro", [])
	# Act 1 on the ground (cracker_ending.gd): the warhead, the shaft, the
	# fissures and the Long Night's escape. Act 2 below: Mars from orbit.
	var act1 = preload("res://scripts/level/cracker_ending.gd").new()
	add_child(act1)
	await act1.run(self, lines)
	var layer := CanvasLayer.new()
	layer.layer = 55
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color.BLACK
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = PLANET_CRACK_SHADER
	sm.shader = sh
	rect.material = sm
	layer.add_child(rect)
	rect.modulate.a = 1.0
	act1.queue_free()
	Sfx.play_ui("thunder", 2.0)
	var T := 20.0
	var t := 0.0
	var boom := false
	var rumble := 0.0
	while t < T:
		var dt := get_process_delta_time()
		t += dt
		var p := lerpf(0.33, 1.0, clampf(t / 18.0, 0.0, 1.0)) # from just after impact
		sm.set_shader_parameter("p", p)
		# The shake builds as the core goes critical, peaks at the split.
		var shk := smoothstep(0.4, 0.62, p) * 0.6 + (1.0 - smoothstep(0.62, 0.85, p)) * (1.0 if boom else 0.0) * 1.4
		sm.set_shader_parameter("shake", shk)
		rumble -= dt
		if p > 0.42 and p < 0.62 and rumble <= 0.0:
			rumble = 1.4
			Sfx.play_ui("thunder", -2.0 + (p - 0.42) * 30.0, 0.2)
		if p > 0.62 and not boom:
			boom = true
			Sfx.play_ui("big_blast" if Sfx.streams.has("big_blast") else "explosion", 10.0)
			Sfx.play_ui("explosion", 8.0)
			Sfx.play_ui("thunder", 8.0)
			Sfx.play_ui("slam", 6.0)
		await get_tree().process_frame
	cinematic = false
	if multiplayer.is_server():
		_complete()


const PLANET_CRACK_SHADER := """
shader_type canvas_item;
uniform float p = 0.0;
uniform float shake = 0.0;
float h(vec2 v) { return fract(sin(dot(v, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 v) {
	vec2 i = floor(v); vec2 f = fract(v); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 v) { float a = 0.5; float s = 0.0; for (int i = 0; i < 5; i++) { s += a * noise(v); v *= 2.03; a *= 0.5; } return s; }
void fragment() {
	vec2 jit = vec2(h(vec2(TIME * 31.0, 1.0)), h(vec2(TIME * 29.0, 7.0))) - 0.5;
	vec2 uv = (UV - 0.5 + jit * shake * 0.02) * vec2(1.777, 1.0);
	// slow push in on the planet
	uv /= 1.0 + p * 0.35;
	// the shockwave bends space as it passes
	float sw_r = (p - 0.62) * 2.4;
	float sw = smoothstep(0.08, 0.0, abs(length(uv) - sw_r)) * step(0.62, p);
	uv += normalize(uv + 1e-5) * sw * 0.03;
	vec3 col = vec3(step(0.9975, h(floor(UV * vec2(900.0, 500.0))))) * 0.9;
	float R = 0.3 * (1.0 + 0.06 * smoothstep(0.45, 0.62, p) * (1.0 - step(0.62, p))); // it swells before it goes
	float split = smoothstep(0.62, 1.0, p);
	float ang = atan(uv.y, uv.x);
	float wedge = floor((ang + 3.14159) / 6.28318 * 11.0);
	float wa = (wedge + 0.5) / 11.0 * 6.28318 - 3.14159;
	vec2 off = vec2(cos(wa), sin(wa)) * split * 0.5 * (0.5 + 1.0 * h(vec2(wedge, 3.0)));
	vec2 q = uv - off;
	float r = length(q);
	float qa = atan(q.y, q.x);
	float same = 1.0 - step(0.5, abs(floor((qa + 3.14159) / 6.28318 * 11.0) - wedge));
	float inside = step(r, R * (1.0 - split * 0.15)) * (split > 0.001 ? same : 1.0);
	if (inside > 0.5) {
		float z = sqrt(max(R * R - r * r, 0.0)) / R;
		vec3 n = normalize(vec3(q / R, z));
		float light = clamp(dot(n, normalize(vec3(-0.6, 0.4, 0.7))), 0.05, 1.0);
		float m = fbm(q * 9.0 + 2.0);
		vec3 mars = mix(vec3(0.45, 0.16, 0.07), vec3(0.85, 0.45, 0.22), m);
		mars = mix(mars, vec3(0.9, 0.85, 0.8), smoothstep(0.8, 0.95, abs(q.y) / R) * 0.7); // polar caps
		col = mars * light;
		float crack = smoothstep(0.32, 0.62, p);
		float c = 1.0 - smoothstep(0.0, 0.012 + 0.05 * crack, abs(fbm(q * 5.0 + 7.0) - 0.5));
		float pulse = 0.5 + 0.5 * sin(TIME * (6.0 + p * 20.0));
		col = mix(col, vec3(1.0, 0.45, 0.08) * (2.5 + pulse * 2.0 * smoothstep(0.45, 0.62, p)), c * crack);
		col += vec3(1.0, 0.3, 0.05) * smoothstep(0.45, 0.62, p) * pulse * 0.35 * (1.0 - split); // the core showing through
		col += vec3(1.0, 0.5, 0.1) * split * 1.5 * (1.0 - r / R); // molten interior
	}
	// the atmosphere rim
	float rim = smoothstep(0.03, 0.0, abs(length(uv) - R)) * (1.0 - split);
	col += vec3(0.9, 0.45, 0.3) * rim * 0.4;
	// the warhead: a bright streak falling into the planet
	float wt = clamp((p - 0.04) / 0.26, 0.0, 1.0);
	if (p > 0.04 && p < 0.32) {
		vec2 wp = mix(vec2(0.75, -0.42), vec2(0.0, 0.0), wt);
		float d = length(uv - wp);
		col += vec3(1.0, 0.9, 0.7) * smoothstep(0.012, 0.0, d) * 3.0;
		vec2 tail = normalize(vec2(0.75, -0.42));
		float along = dot(uv - wp, tail);
		float across = length((uv - wp) - tail * along);
		col += vec3(1.0, 0.6, 0.3) * smoothstep(0.006, 0.0, across) * step(0.0, along) * smoothstep(0.25, 0.0, along);
	}
	// impact flash and the core blast
	col += vec3(1.0, 0.8, 0.5) * smoothstep(0.06, 0.0, abs(p - 0.31)) * smoothstep(0.15, 0.0, length(uv));
	col += vec3(1.0, 0.7, 0.4) * smoothstep(0.08, 0.0, abs(p - 0.64)) * 3.0 * smoothstep(0.5, 0.0, length(uv));
	// the molten heart left hanging in the middle
	col += vec3(1.0, 0.6, 0.2) * smoothstep(0.12, 0.0, length(uv)) * split * 2.0;
	// debris ring
	float ring = smoothstep(0.02, 0.0, abs(length(uv) - (R + split * 0.55))) * split * (1.0 - split) * 4.0;
	col += vec3(1.0, 0.55, 0.25) * ring * fbm(vec2(atan(uv.y, uv.x) * 6.0, 1.0) * 3.0);
	// the shockwave: a white-hot ring tearing outward
	col += vec3(1.0, 0.85, 0.7) * sw * 2.5 * (1.0 - smoothstep(0.62, 1.0, p));
	// debris streaking out past the camera
	float da = floor((ang + 3.14159) * 40.0);
	float dpos = fract(h(vec2(da, 9.0)) + (p - 0.62) * 1.8);
	float streak = smoothstep(0.03, 0.0, abs(length(uv) - dpos * 1.2)) * step(0.85, h(vec2(da, 4.0))) * split;
	col += vec3(1.0, 0.6, 0.3) * streak * 2.0;
	col = mix(col, vec3(1.0), smoothstep(0.62, 0.635, p) * (1.0 - smoothstep(0.635, 0.7, p))); // the flash
	col = mix(col, vec3(1.0), smoothstep(0.93, 1.0, p));
	COLOR = vec4(col, 1.0);
}
"""


const WARP_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
float h(float n) { return fract(sin(n * 127.1) * 43758.5453); }
void fragment() {
	vec2 p = UV - 0.5;
	p.x *= 1.777;
	float r = length(p);
	float a = atan(p.y, p.x);
	// Streaks: each angle bucket is a star stretched outward, longer as we speed up.
	float bucket = floor(a * 120.0);
	float off = h(bucket);
	float speed = amount * amount * 3.0;
	float pos = fract(off + TIME * (0.3 + speed));
	float len = 0.02 + speed * 0.25;
	float streak = smoothstep(len, 0.0, abs(r - pos * 0.9)) * step(0.6, h(bucket + 7.0));
	vec3 col = mix(vec3(0.6, 0.8, 1.0), vec3(0.8, 0.5, 1.0), off) * streak * 2.0;
	// A white tunnel bloom at the end.
	float flash = smoothstep(0.75, 1.0, amount);
	col += vec3(0.7, 0.85, 1.0) * smoothstep(0.5, 0.0, r) * amount * 0.6;
	COLOR = vec4(mix(col, vec3(1.0), flash), clamp(amount * 1.5, 0.0, 1.0) * max(streak, max(flash, amount * 0.5)));
}
"""


func _dev_shot(file: String) -> void:
	if DisplayServer.get_name() == "headless": # the dummy renderer has no image: skip, quietly
		print("[shot] skipped (headless): ", file.get_file())
		return
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png(file)


func _dev_eva(dir: String) -> void:
	# Plays the whole EVA the way a player does: suit up at the rack, walk
	# into the booth, ride the cycle, climb the ladder out, weld, walk back to
	# the hatch, climb down, ride the cycle back. Logs any camera switch or
	# full-screen fade along the way (there must be none).
	await get_tree().create_timer(6.0).timeout
	var me = local_player
	var cam0: Camera3D = get_viewport().get_camera_3d()
	var watch := func(tag: String):
		var c := get_viewport().get_camera_3d()
		var fades := 0
		for n in find_children("*", "CanvasLayer", true, false):
			if (n as CanvasLayer).layer >= 30 and (n as CanvasLayer).visible:
				fades += 1
		print("[EvaTest] %s: cine=%s tp=%s cam_same=%s fade_layers=%d state=%d phase=%s pos=%s" % [tag, cinematic, me.third_person, c == cam0, fades, eva_state, _airlock_phase, me.global_position.snapped(Vector3.ONE * 0.1)])
	var e: Dictionary = info["eva"]
	request_interact("EvaHarness")
	await get_tree().create_timer(1.5).timeout
	watch.call("suited")
	print("[EvaTest] harness=%s visor=%s" % [me.body.spine.get_node_or_null("EvaHarness") != null, _visor != null])
	await get_tree().create_timer(1.5).timeout
	# Walk to the booth door and in (straight-line moves: the robot's legs).
	var bi: Node3D = e["booth_in"]["node"]
	for wp in [Vector3(0, 0.1, 2.6), Vector3(0, 0.1, 0.4)]:
		var target: Vector3 = bi.global_transform * wp
		var t := 0.0
		while Vector2(me.global_position.x - target.x, me.global_position.z - target.z).length() > 0.3 and t < 4.0:
			var d: Vector3 = target - me.global_position
			d.y = 0.0
			me.global_position += d.limit_length(get_physics_process_delta_time() * 3.0)
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
	me.rotation.y = bi.global_rotation.y # face the ladder (the booth's -z)
	watch.call("in booth")
	await get_tree().create_timer(1.0).timeout
	_dev_shot(dir + "/eva_booth.png")
	await get_tree().create_timer(6.5).timeout
	watch.call("cycled out")
	print("[EvaTest] in the outer lock: %s" % _in_booth((e["booth_out"]["node"] as Node3D).global_transform, me.global_position))
	# Nothing may block the way out: the line up the shaft, through the open
	# hatch and 5 m into space, hits no collider and crosses no mesh.
	var bxf: Transform3D = (e["booth_out"]["node"] as Node3D).global_transform
	var up_a: Vector3 = bxf * Vector3(0, 1.6, -0.1)
	var up_b: Vector3 = bxf * Vector3(0, Builder.AIRLOCK_RISE + 5.0, -0.1)
	var ray := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(up_a, up_b, 1, [me.get_rid()]))
	print("[EvaTest] hatch clear: ray=%s" % ("clear" if ray.is_empty() else str(ray["collider"].get_path())))
	_dev_probe_view(up_a, up_b, "hatch")
	me.head.rotation.x = 0.6
	_dev_shot(dir + "/eva_hatch_up.png")
	# Climb: hold W (the ladder climbs and steps off the top).
	Input.action_press("move_forward")
	await get_tree().create_timer(3.5).timeout
	Input.action_release("move_forward")
	await get_tree().create_timer(1.5).timeout
	var ex: Node3D = e["exterior"]
	var lp: Vector3 = ex.to_local(me.global_position)
	print("[EvaTest] climbed out: on deck=%s local=%s" % [lp.y > -0.2 and lp.y < 2.5, lp.snapped(Vector3.ONE * 0.1)])
	watch.call("outside")
	me.head.rotation.x = 0.0
	_dev_shot(dir + "/eva_out.png")
	for i in 3:
		request_interact("EvaWeld%d" % i)
	await get_tree().create_timer(2.0).timeout
	print("[EvaTest] welds=%d phase=%s" % [_welds_done, _airlock_phase])
	# Back to the hatch and down the ladder (S).
	var bo: Node3D = e["booth_out"]["node"]
	me.global_position = bo.global_transform * Vector3(0, Builder.AIRLOCK_RISE + 0.4, -0.3)
	me.rotation.y = bo.global_rotation.y
	await get_tree().physics_frame
	Input.action_press("move_back")
	await get_tree().create_timer(2.5).timeout
	Input.action_release("move_back")
	watch.call("down in lock")
	await get_tree().create_timer(7.0).timeout
	watch.call("cycled in")
	print("[EvaTest] in the station booth: %s harness=%s visor=%s" % [_in_booth(bi.global_transform, me.global_position), me.body.spine.get_node_or_null("EvaHarness") != null, _visor != null])
	print("[EvaTest] state=%d welds=%d" % [eva_state, _welds_done])
	_dev_shot(dir + "/eva_back.png")
	_play_warp()
	await get_tree().create_timer(4.5).timeout
	_dev_shot(dir + "/warp.png")
	get_tree().quit()


## Dev (--demo, for README captures): packs of the chapter's infected come at
## the local player from 14-24 m ahead, so a hands-off recording has a fight in it.
## --demo_types=husk,runner picks the kinds.
func _demo_packs() -> void:
	await get_tree().create_timer(float(Game.cmd.get("demo_delay", 4.0))).timeout
	var kinds := String(Game.cmd.get("demo_types", "husk")).split(",")
	while is_inside_tree():
		if local_player and is_instance_valid(local_player) and not cinematic:
			var alive := 0
			for z in get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead():
					alive += 1
			if alive < 10:
				var fwd: Vector3 = -local_player.global_transform.basis.z
				fwd.y = 0.0
				fwd = fwd.normalized()
				for i in 4:
					var sp: Vector3 = local_player.global_position + fwd * randf_range(14.0, 24.0) + fwd.cross(Vector3.UP) * randf_range(-5.0, 5.0)
					var nav := NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, sp)
					if nav != Vector3.ZERO and nav.distance_to(sp) < 3.0:
						sp = nav
					spawn_zombie(kinds[i % kinds.size()], sp + Vector3.UP * 0.3, true, {"now": true})
		await get_tree().create_timer(5.0).timeout
