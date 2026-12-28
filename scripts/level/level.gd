extends Node3D
## One chapter of the campaign (scenes/level.tscn).
##
## On every peer: builds the same street (seeded), the lighting/fog/rain, the
## HUD and post-processing, and the MultiplayerSpawners for players/zombies.
##
## On the host only: bakes the navigation mesh, spawns the players once every
## peer has loaded, runs the AI Director, events (door, gate, brute, finale),
## throwables, and checks for chapter complete / team wiped.
##
## Peers talk to the host through @rpc functions here, e.g. a player pressing E
## on a pickup calls request_interact.rpc_id(1, name), the host validates it and
## broadcasts the result with _interact_done.rpc(name).

const Builder = preload("res://scripts/level/level_builder.gd")
const Director = preload("res://scripts/level/director.gd")
const PlayerScript = preload("res://scripts/actors/player.gd")
const ZombieScript = preload("res://scripts/actors/zombie.gd")
const ThrowableScript = preload("res://scripts/actors/throwable.gd")
const Hud = preload("res://scripts/ui/hud.gd")
const NetUtil = preload("res://scripts/net/net_util.gd")
const Catalog = preload("res://data/catalog.gd")
const Fx = preload("res://scripts/fx/fx.gd")
const LAYER_WORLD := 1

var chapter: Dictionary
var info: Dictionary
var nav_region: NavigationRegion3D
var fx_root: Node3D
var players_root: Node3D
var zombies_root: Node3D
var throw_root: Node3D
var player_spawner: MultiplayerSpawner
var zombie_spawner: MultiplayerSpawner
var director
var hud
var post_material: ShaderMaterial
var rain: GPUParticles3D
var local_player = null
var spectate_cam: Camera3D
var objective := ""

# Shared event state (kept in sync by RPCs)
var door_open := false
var gate_state := 0 # 0 locked, 1 opening, 2 open
var finale_state := 0 # 0 waiting, 1 holding out, 2 boat coming, 3 boat docked
var finale_left := 0.0
var _gas_zones: Array = [] # [position, seconds left]
var _alarm: AudioStreamPlayer3D

# Host-only state
var _ready_peers := {}
var _nav_baked := false
var _players_spawned := false
var _spawn_timeout := 12.0
var _zombie_id := 0
var _throw_id := 0
var _events_done := {}
var _end_t := 0.0
var _fail_t := -1.0
var _finished := false
var _molotov_zones: Array = [] # [position, seconds left, tick timer]
var _gas_tick := 0.0
var _brute_finale := false
var _debug_t := 0.0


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
	info = Builder.new().build(nav_region, chapter)

	fx_root = _container("Fx")
	players_root = _container("Players")
	zombies_root = _container("Zombies")
	throw_root = _container("Throwables")
	player_spawner = NetUtil.add_spawner(self, "PlayerSpawner", players_root, _spawn_player)
	zombie_spawner = NetUtil.add_spawner(self, "ZombieSpawner", zombies_root, _spawn_zombie)

	_add_post_fx()
	hud = Hud.new()
	hud.level = self
	add_child(hud)
	_add_ambience()
	if chapter["rain"]:
		_add_rain()
	objective = chapter["objective"]
	hud.set_objective(objective)
	hud.show_intro(chapter)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if multiplayer.is_server():
		director = Director.new()
		director.level = self
		add_child(director)
		_bake_navigation()
		_ready_peers[1] = true
		multiplayer.peer_disconnected.connect(_on_peer_left)
	else:
		_client_ready.rpc_id(1)


func _container(n: String) -> Node3D:
	var node := Node3D.new()
	node.name = n
	add_child(node)
	return node


# ---------------------------------------------------------------- environment

func _build_environment() -> void:
	var env := Environment.new()
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = load("res://assets/textures/night_sky.hdr")
	sky_mat.energy_multiplier = 0.7
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.3
	env.ambient_light_sky_contribution = 0.6
	env.ambient_light_color = Color(0.35, 0.38, 0.46)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.7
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
	env.fog_light_color = fog_color
	env.fog_density = 0.012
	env.fog_sky_affect = 0.85
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = chapter["fog_density"]
	env.volumetric_fog_albedo = Color(0.6, 0.62, 0.68)
	env.volumetric_fog_emission = fog_color * 0.6
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 70.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.1
	env.adjustment_saturation = 0.78
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.62, 0.85)
	moon.light_energy = 0.5
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 60.0
	moon.light_volumetric_fog_energy = 0.4
	moon.rotation_degrees = Vector3(-38, 35, 0)
	add_child(moon)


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
	var l: float = info["length"]
	nm.filter_baking_aabb = AABB(Vector3(-17, -2, -l - 50.0), Vector3(34, 12, l + 66.0))
	nav_region.navigation_mesh = nm
	if not nav_region.bake_finished.is_connected(_on_nav_baked):
		nav_region.bake_finished.connect(_on_nav_baked)
	nav_region.bake_navigation_mesh(true)


func _on_nav_baked() -> void:
	if not _nav_baked:
		print("[Level] navigation baked")
	_nav_baked = true
	_try_spawn_players()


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
	for i in ids.size():
		var id: int = ids[i]
		if not _ready_peers.has(id):
			continue
		player_spawner.spawn({"peer": id, "name": Net.player_name(id), "look": int(Net.players[id]["index"]),
			"pos": spawns[i % spawns.size()], "yaw": 0.0})
	if Game.cmd.has("autodoor"): # dev/test flag: open the safe room door automatically
		get_tree().create_timer(2.0).timeout.connect(func(): request_interact("Door"))
	if Game.cmd.has("testhorde"): # dev/test flag: send a horde right away
		get_tree().create_timer(6.0).timeout.connect(func(): director.start_horde(15))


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


## Host: create a zombie that appears on every peer.
func spawn_zombie(type: String, pos: Vector3, aggro: bool) -> void:
	_zombie_id += 1
	zombie_spawner.spawn({"type": type, "pos": pos, "aggro": aggro, "seed": randi(), "id": _zombie_id})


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


func distance_to_nearest_player(pos: Vector3) -> float:
	var p = nearest_player(pos)
	return INF if p == null else pos.distance_to(p.global_position)


func has_line_of_sight(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func front_z() -> float:
	var z := INF
	for p in get_players():
		if not p.dead:
			z = minf(z, p.global_position.z)
	return z


## Host: pick a spawn point between min_d and max_d metres from the nearest
## survivor that no survivor can currently see. ahead = prefer ahead of the team.
func spawn_point_for_director(min_d: float, max_d: float, ahead: bool = false):
	var candidates: Array = []
	var team_front := front_z()
	for p in info["spawn_points"]:
		if gate_state < 2 and info["gate"].has("z") and p.z < float(info["gate"]["z"]):
			continue # don't spawn behind the locked gate
		if not door_open and p.z > -10.0:
			continue
		var d := distance_to_nearest_player(p)
		if d < min_d or d > max_d:
			continue
		if ahead and p.z > team_front + 5.0:
			continue
		candidates.append(p)
	candidates.shuffle()
	for i in mini(candidates.size(), 10):
		var p: Vector3 = candidates[i]
		var seen := false
		for pl in get_players():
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
	_tick_events()
	_tick_end_conditions(delta)


func _tick_events() -> void:
	var fz := front_z()
	var events: Array = chapter["events"]
	for i in events.size():
		var e: Dictionary = events[i]
		if _events_done.has(i) or not e.has("z"):
			continue
		if fz < float(e["z"]):
			_events_done[i] = true
			match e["type"]:
				"line":
					_show_line.rpc(i)
				"brute":
					_spawn_brute()
	if finale_state == 1:
		finale_left -= get_physics_process_delta_time()
		if not _brute_finale and finale_left < 45.0:
			_brute_finale = true
			_spawn_brute()
		if finale_left <= 0.0:
			_boat_arrive.rpc()


func _spawn_brute() -> void:
	var p = spawn_point_for_director(20.0, 50.0)
	if p == null:
		p = spawn_point_for_director(10.0, 80.0)
	if p != null:
		spawn_zombie("brute", p, true)
		announce.rpc("The ground shakes... something BIG is coming.")
		play_sound_at.rpc("growl_big", p, 10.0)


func _tick_end_conditions(delta: float) -> void:
	if _finished:
		return
	var players := get_players()
	if players.is_empty():
		return
	var alive := []
	var standing := 0
	for p in players:
		if not p.dead:
			alive.append(p)
			if not p.downed:
				standing += 1
	# Team wiped: everyone dead, or (in co-op) everyone down with nobody to help.
	if alive.is_empty() or (standing == 0 and players.size() > 1):
		if _fail_t < 0.0:
			_fail_t = 5.0
			_chapter_failed.rpc()
		_fail_t -= delta
		if _fail_t <= 0.0:
			_finished = true
			Game.server_restart_chapter()
		return
	_fail_t = -1.0
	# Everyone still alive is inside the safe room (or on the boat).
	var zone: AABB = info["end_zone"]
	var all_in := true
	for p in alive:
		if not zone.has_point(p.global_position + Vector3.UP * 0.5):
			all_in = false
			break
	if all_in and (finale_state == 3 or not info["finale"].has("boat")):
		_end_t += delta
		if _end_t > 1.5:
			_finished = true
			var alive_ids := []
			for p in alive:
				alive_ids.append(p.peer_id)
			Game.server_chapter_complete(alive_ids)
	else:
		_end_t = 0.0


@rpc("authority", "call_local", "reliable")
func _chapter_failed() -> void:
	hud.show_center("YOUR TEAM WAS OVERWHELMED\nRestarting the chapter...", 5.0)


# ---------------------------------------------------------------- interaction (host validates)

@rpc("any_peer", "call_local", "reliable")
func request_interact(node_name: String) -> void:
	if not multiplayer.is_server():
		return
	var it = info["interactables"].get(node_name)
	if it == null or not it.enabled:
		return
	var sender := Net.sender_id()
	match it.action:
		"pickup":
			_interact_done.rpc(node_name)
			_grant_item.rpc_id(sender, it.data["item"])
		"door":
			if not door_open:
				_open_door.rpc()
				director.start()
				get_tree().create_timer(1.5).timeout.connect(_bake_navigation)
		"gate":
			if gate_state == 0:
				var duration: float = info["gate"]["duration"]
				_gate_start.rpc(duration)
				director.start_crescendo(duration + 5.0)
				get_tree().create_timer(duration + 0.5).timeout.connect(_bake_navigation)
		"radio":
			if finale_state == 0:
				var dur := 90.0
				for e in chapter["events"]:
					if e["type"] == "finale":
						dur = e["duration"]
				_finale_start.rpc(dur)
				director.start_crescendo(dur + 25.0)


@rpc("authority", "call_local", "reliable")
func _interact_done(node_name: String) -> void:
	var it = info["interactables"].get(node_name)
	if it:
		it.enabled = false
		it.visible = false


@rpc("authority", "call_local", "reliable")
func _grant_item(item: String) -> void:
	Game.loadout[item] = int(Game.loadout.get(item, 0)) + 1
	Sfx.play_ui("pickup")
	hud.show_center("Picked up " + Catalog.item_name(item), 1.5)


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
func _gate_start(duration: float) -> void:
	gate_state = 1
	var gi: Dictionary = info["gate"]
	gi["panel"].enabled = false
	var gate: Node3D = gi["body"]
	_alarm = AudioStreamPlayer3D.new()
	_alarm.stream = Sfx.streams["alarm"][0]
	_alarm.unit_size = 20.0
	_alarm.max_distance = 150.0
	add_child(_alarm)
	_alarm.global_position = gate.global_position + Vector3.UP * 5.0
	_alarm.play()
	Sfx.play_3d("door", gate.global_position, 6.0)
	hud.show_center("ALARM! The gate is opening - hold out!", 4.0)
	set_objective_text("Survive until the gate opens")
	hud.set_timer(duration)
	var tween := create_tween()
	tween.tween_property(gate, "position:y", 6.9, duration)
	tween.tween_callback(_gate_opened)


func _gate_opened() -> void:
	gate_state = 2
	if _alarm:
		_alarm.queue_free()
	hud.set_timer(-1.0)
	hud.show_center("The gate is open! GO!", 3.0)
	var after: String = info["gate"].get("after", "")
	if after != "":
		set_objective_text(after)


@rpc("authority", "call_local", "reliable")
func _finale_start(duration: float) -> void:
	finale_state = 1
	finale_left = duration
	info["finale"]["radio"].enabled = false
	Sfx.play_ui("radio")
	hud.show_line("MARIGOLD", "We hear you! Coming in now - hold that pier for us. Ninety seconds!")
	set_objective_text("Hold out until the Marigold arrives")
	hud.set_timer(duration)
	horde_alert()


@rpc("authority", "call_local", "reliable")
func _boat_arrive() -> void:
	finale_state = 2
	hud.set_timer(-1.0)
	var boat: Node3D = info["finale"]["boat"]
	boat.visible = true
	Sfx.play_ui("radio")
	hud.show_line("MARIGOLD", "We're at the pier! Get aboard, NOW!")
	set_objective_text("Get to the end of the pier and board the boat!")
	var tween := create_tween()
	tween.tween_property(boat, "position", info["finale"]["boat_dock"], 14.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func(): finale_state = 3)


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
	hud.show_center("HERE THEY COME!", 2.5)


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


func on_zombie_killed(z, killer: int, _headshot: bool) -> void:
	var reward: int = Catalog.ENEMIES[z.zombie_type]["reward"]
	if get_player(killer) != null:
		Game.award(killer, reward)
		_stat_kill.rpc_id(killer, z.zombie_type != "common")


@rpc("authority", "call_local", "reliable")
func _stat_kill(special: bool) -> void:
	Game.stats["kills"] += 1
	if special:
		Game.stats["specials"] += 1


@rpc("any_peer", "call_local", "reliable")
func request_break_pin() -> void:
	if not multiplayer.is_server():
		return
	var victim = get_player(Net.sender_id())
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.pin_victim == victim and victim != null:
			z.release_pin()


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
	if kind == "grenade":
		for z in get_tree().get_nodes_in_group("zombies"):
			if z.is_dead():
				continue
			var d: float = z.global_position.distance_to(pos)
			if d < 7.5:
				z.server_damage(lerpf(500.0, 60.0, d / 7.5))
	else:
		_molotov_zones.append([pos, 8.0, 0.0])
	report_noise(pos)


@rpc("authority", "call_local", "reliable")
func _detonated(kind: String, id: int, pos: Vector3) -> void:
	var t := throw_root.get_node_or_null("T%d" % id)
	if t:
		t.queue_free()
	if kind == "grenade":
		Fx.explosion(fx_root, pos)
		Sfx.play_3d("explosion", pos, 8.0, 0.1, 150.0)
		if local_player and local_player.global_position.distance_to(pos) < 20.0:
			local_player.shake = maxf(local_player.shake, 6.0)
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
					z.server_damage(30.0)
	_molotov_zones = _molotov_zones.filter(func(zone): return zone[1] > 0.0)


## Host: a Bloater burst.
func server_gas(pos: Vector3) -> void:
	_gas.rpc(pos)
	if distance_to_nearest_player(pos) < 5.0:
		director.start_horde(8 + 2 * alive_player_count())


@rpc("authority", "call_local", "reliable")
func _gas(pos: Vector3) -> void:
	Fx.gas_cloud(fx_root, pos, 7.0)
	_gas_zones.append([pos, 7.0])


func _tick_gas(delta: float) -> void:
	if _gas_zones.is_empty():
		return
	_gas_tick -= delta
	var tick := _gas_tick <= 0.0
	if tick:
		_gas_tick = 1.0
	for zone in _gas_zones:
		zone[1] -= delta
		if local_player and not local_player.dead and local_player.global_position.distance_to(zone[0]) < 3.8:
			local_player.receive_gas(1.2)
		if tick and multiplayer.is_server():
			for p in get_players():
				if not p.dead and p.global_position.distance_to(zone[0]) < 3.8:
					p.receive_damage.rpc_id(p.peer_id, 4.0)
	_gas_zones = _gas_zones.filter(func(zone): return zone[1] > 0.0)


# ---------------------------------------------------------------- local presentation

func _process(delta: float) -> void:
	if Game.cmd.has("debug"):
		_debug_t -= delta
		if _debug_t <= 0.0:
			_debug_t = 5.0
			var hp := []
			for p in get_players():
				hp.append("%s:%d%s" % [p.display_name, int(p.health), " DOWN" if p.downed else (" DEAD" if p.dead else "")])
			print("[Debug] peer %d  zombies=%d  players=%s  money=%d" % [multiplayer.get_unique_id(), zombies_root.get_child_count(), ", ".join(hp), Game.money])
	var cam := get_viewport().get_camera_3d()
	if rain and cam:
		rain.global_position = cam.global_position + Vector3(0, 12, 0)
		var z := cam.global_position.z
		rain.emitting = z < 0.4 and not info["end_zone"].has_point(cam.global_position)
	if local_player and is_instance_valid(local_player):
		_update_spectator()
		_update_post_fx()
	if finale_state == 1:
		finale_left -= delta if not multiplayer.is_server() else 0.0


func _update_post_fx() -> void:
	var p = local_player
	var low := 0.0
	if not p.dead:
		low = clampf(1.0 - p.health / 35.0, 0.0, 1.0) if not p.downed else 0.8
	post_material.set_shader_parameter("damage", p.damage_flash)
	post_material.set_shader_parameter("low_health", low)
	post_material.set_shader_parameter("toxic", clampf(p.gas_time, 0.0, 1.0))
	post_material.set_shader_parameter("dead", 1.0 if p.dead else 0.0)


## When your survivor is dead, watch a living teammate over the shoulder.
func _update_spectator() -> void:
	if not local_player.dead:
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
