extends Node3D
## Main menu (scenes/menu.tscn): a slow camera drift down a rainy street. The
## title screen has only PLAY; PLAY opens setup (solo / co-op lobby / settings).
##
## Testing shortcuts (command line, after "--"):
##   --solo [--chapter=N]         start the campaign immediately
##   --host [--autostart=2]       host, and start once 2 players are in
##   --join=127.0.0.1             join a host
##   --name=Bob                   player name

const Classes = preload("res://data/classes.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const Campaign = preload("res://data/campaign.gd")
const Builder = preload("res://scripts/level/level_builder.gd")
const Humanoid = preload("res://scripts/actors/humanoid.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")
const Armory = preload("res://data/armory.gd")
const Props = preload("res://scripts/level/props.gd")
const ViewModel = preload("res://scripts/weapons/view_model.gd")
const Catalog = preload("res://data/catalog.gd")

var camera: Camera3D
var ui: Control
var main_panel: VBoxContainer
var lobby_panel: VBoxContainer
var lobby_list: Label
var lobby_status: Label
var start_button: Button
var chapter_pick: OptionButton
var name_edit: LineEdit
var ip_edit: LineEdit
var invite_button: Button
var pvp_button: Button
var _class_panel: PanelContainer
var _class_desc: Label
var _class_opts := {}
var message: Label
var _t := 0.0
var _zombies: Array = []


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_backdrop()
	_build_ui()
	Net.players_changed.connect(_refresh_lobby)
	Net.connection_failed.connect(func(reason: String): _show_main(reason))
	Net.connected_to_host.connect(func(): lobby_status.text = "Connected. Waiting for the host to start...")
	Net.steam_lobby_ready.connect(func(lobby: int):
		lobby_status.text = "Steam lobby open. Click INVITE STEAM FRIENDS, or send friends the lobby code below: they paste it into the JOIN box on the main menu.\nLOBBY CODE: %d" % lobby
		invite_button.visible = true
		code_button.visible = true
		_refresh_lobby())
	Net.steam_invited.connect(_show_invite_popup)
	Net.steam_joining.connect(func(_lobby: int):
		_apply_name()
		main_panel.visible = false
		lobby_panel.visible = true
		start_button.visible = false
		invite_button.visible = false
		lobby_status.text = "Joining your friend's Steam lobby..."
		lobby_list.text = "")
	if Game.menu_message != "":
		message.text = Game.menu_message
		Game.menu_message = ""
	add_child(Sfx.make_loop_player("rain", -16.0))
	add_child(Sfx.make_loop_player("drone", -20.0))
	add_child(Sfx.make_loop_player("score_piano_loop", -6.0))
	_handle_command_line.call_deferred()
	if Game.cmd.has("gs_shot"): # dev: --gs_shot=C:/dir saves Gunsmith shots of attachment builds (nothing is saved)
		var gdir := String(Game.cmd["gs_shot"])
		await get_tree().create_timer(2.0).timeout
		_go_setup(false)
		_open_gunsmith()
		var builds := [["ak47", {}], ["ak47", {"optic": "reddot", "muzzle": "silencer", "mag": "extended", "under": "launcher"}],
			["rifle", {}], ["rifle", {"optic": "holo", "muzzle": "silencer", "under": "launcher"}], ["rifle", {"optic": "iron"}],
			["sniper", {}], ["sniper", {"muzzle": "silencer", "mag": "extended"}], ["smg", {"optic": "iron", "mag": "extended"}],
			["lmg", {"optic": "reddot"}], ["dmr", {"optic": "iron", "under": "launcher"}], ["shotgun", {"optic": "holo", "mag": "extended", "muzzle": "silencer"}],
			["pistol", {"optic": "reddot", "muzzle": "silencer"}]]
		for i in builds.size():
			var b: Array = builds[i]
			_gs_index = _gs_weapons.find(b[0])
			_loadout["attach"] = {b[0]: b[1]}
			_gs_yaw = 1.57
			_gs_refresh()
			await get_tree().create_timer(0.8).timeout
			get_viewport().get_texture().get_image().save_png(gdir + "/gs_%02d_%s.png" % [i, b[0]])
		get_tree().quit()
		return
	if Game.cmd.has("demo_loadout"): # dev (README capture, with --nosave): the armoury, one suit after another
		await get_tree().create_timer(2.0).timeout
		_go_setup(false)
		await get_tree().create_timer(2.0).timeout
		_open_armory()
		var looks := [
			{"set": "ranger", "body": "male", "helmet": "none", "hair": 1, "face": 1, "paint": 0, "visor": 1},
			{"set": "vanguard", "body": "female", "helmet": "none", "hair": 0, "face": 0, "paint": 3, "visor": 0},
			{"set": "wolf", "body": "male", "helmet": "wolf", "hair": 2, "face": 2, "paint": 1, "visor": 2},
			{"set": "shade", "body": "female", "helmet": "none", "hair": 3, "face": 1, "paint": 1, "visor": 4},
			{"set": "synchro", "body": "female", "helmet": "synchro", "hair": 5, "face": 2, "paint": 7, "visor": 3}]
		for extra in ["bastion", "atlas"]:
			if extra in Armory.SET_ORDER:
				looks.append({"set": extra, "body": "male", "helmet": extra, "hair": 0, "face": 0, "paint": 2, "visor": 1})
		while is_inside_tree():
			for lk in looks:
				for k in lk:
					_loadout[k] = lk[k]
				for slot in Armory.SLOTS:
					_loadout[slot] = lk["set"]
				_loadout["helmet"] = lk["helmet"]
				_loadout_changed()
				await get_tree().create_timer(1.6).timeout
	if Game.cmd.has("menu_shot"): # dev: --menu_shot=C:/dir saves title.png and setup.png, then quits
		var dir := String(Game.cmd["menu_shot"])
		await get_tree().create_timer(4.0).timeout
		get_viewport().get_texture().get_image().save_png(dir + "/title.png")
		_go_setup(false)
		await get_tree().create_timer(1.0).timeout
		get_viewport().get_texture().get_image().save_png(dir + "/setup.png")
		_open_armory()
		for set_id in Armory.SET_ORDER:
			_loadout["set"] = set_id
			for slot in Armory.SLOTS:
				_loadout[slot] = set_id
			_loadout["body"] = "female" if set_id in ["shade", "synchro", "vanguard"] else "male"
			_loadout["camo"] = {"ranger": 1, "vanguard": 0, "wolf": 0, "shade": 0, "synchro": 6}[set_id]
			_loadout["helmet"] = "none" if set_id in ["ranger", "shade", "vanguard"] else set_id
			_loadout["hair"] = {"ranger": 2, "vanguard": 1, "wolf": 0, "shade": 0, "synchro": 2}[set_id]
			_loadout["hair_color"] = {"ranger": 0, "vanguard": 3, "wolf": 1, "shade": 0, "synchro": 5}[set_id]
			_loadout["face"] = {"ranger": 1, "vanguard": 0, "wolf": 2, "shade": 1, "synchro": 2}[set_id]
			_loadout["eyes"] = {"ranger": 2, "vanguard": 3, "wolf": 7, "shade": 6, "synchro": 1}[set_id]
			_loadout["marking"] = {"ranger": 1, "vanguard": 5, "wolf": 3, "shade": 4, "synchro": 0}[set_id]
			_loadout["facial"] = {"ranger": 2, "vanguard": 0, "wolf": 3, "shade": 0, "synchro": 0}[set_id]
			_loadout["hair"] = {"ranger": 1, "vanguard": 0, "wolf": 2, "shade": 3, "synchro": 5}[set_id]
			_loadout["paint"] = {"ranger": 0, "vanguard": 3, "wolf": 1, "shade": 1, "synchro": 7}[set_id]
			_loadout["trim"] = {"ranger": 0, "vanguard": 2, "wolf": 1, "shade": 0, "synchro": 4}[set_id]
			_loadout["visor"] = {"ranger": 1, "vanguard": 0, "wolf": 2, "shade": 4, "synchro": 3}[set_id]
			_loadout_changed()
			await get_tree().create_timer(1.2).timeout
			get_viewport().get_texture().get_image().save_png(dir + "/armory_%s.png" % set_id)
			_face_zoom_want = 1.0
			await get_tree().create_timer(1.6).timeout
			get_viewport().get_texture().get_image().save_png(dir + "/face_%s.png" % set_id)
			_face_zoom_want = 0.0
			_face_zoom = 0.0
		# Click test: real mouse events on the FEMALE button and the HELMET ">".
		for target in [_body_buttons["female"], _armory_labels["helmet"].get_parent().get_child(3)]:
			var c: Vector2 = (target as Control).get_global_rect().get_center()
			for pressed in [true, false]:
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = pressed
				ev.position = c
				ev.global_position = c
				get_viewport().push_input(ev)
				await get_tree().process_frame
		print("[ClickTest] body=%s helmet=%s" % [_loadout["body"], _loadout["helmet"]])
		await get_tree().create_timer(1.0).timeout
		get_viewport().get_texture().get_image().save_png(dir + "/armory_click.png")
		armory_screen.visible = false
		_open_gunsmith()
		_gs_index = maxi(_gs_weapons.find("rifle"), 0)
		_gs_set_camo(12)
		await get_tree().create_timer(1.0).timeout
		get_viewport().get_texture().get_image().save_png(dir + "/gunsmith.png")
		_gs_set_camo(5)
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png(dir + "/gunsmith2.png")
		get_tree().quit()


func _handle_command_line() -> void:
	var cmd: Dictionary = Game.cmd
	if cmd.has("friendtest"): # dev: check the in-game Steam friend list builds (prints counts only)
		var fr := Net.steam_friends()
		print("[Test] steam friends: %d, online: %d" % [fr.size(), fr.filter(func(f): return f["online"]).size()])
		_open_friends_panel()
		print("[Test] friend rows: %d" % _friends_list.get_child_count())
		return
	if cmd.has("heliplay") and not cmd.has("host") and not cmd.has("join"):
		_on_heli_playtest()
	elif cmd.has("pvp"): # dev: --pvp starts a solo free-for-all on the arena
		Net.start_solo()
		Game.start_pvp(int(cmd.get("map", -1)))
	elif cmd.has("solo"):
		Net.start_solo()
		Game.start_campaign(int(cmd.get("chapter", 0)))
	elif cmd.has("host"):
		_on_host()
		if cmd.has("autopvp"): # dev: host starts a free-for-all once someone has joined
			get_tree().create_timer(float(cmd.get("autopvp_delay", 8.0))).timeout.connect(func(): Game.start_pvp())
	elif cmd.has("join"):
		ip_edit.text = String(cmd["join"])
		_on_join()
	elif Platform.launch_lobby != 0 and Net.steam_available():
		# Launched by Steam from a friend's invite: straight into their lobby.
		var lobby := Platform.launch_lobby
		Platform.launch_lobby = 0
		_go_setup(true)
		Net.steam_join(lobby)
	Game.cmd.erase("solo")
	Game.cmd.erase("host")
	Game.cmd.erase("join")


func _process(delta: float) -> void:
	_t += delta
	camera.position = Vector3(sin(_t * 0.05) * 0.35, 0.15 + sin(_t * 0.21) * 0.06, 0.0)
	camera.rotation = Vector3(0.04 + sin(_t * 0.13) * 0.01, sin(_t * 0.04) * 0.04, 0)
	for z in _zombies:
		z.animate(delta, 0.0)
	for d in _debris:
		var n: Node3D = d[0]
		n.rotate(d[1].normalized(), delta * float(d[2]))
		n.position.x += delta * 0.12
		if n.position.x > 18.0:
			n.position.x = -18.0
	if _hero:
		_hero.animate(delta, 0.0)
	if armory_screen and armory_screen.visible and _preview_body:
		_face_zoom = move_toward(_face_zoom, _face_zoom_want, delta * 2.5)
		var fz := _face_zoom * _face_zoom * (3.0 - 2.0 * _face_zoom)
		if not _dragging:
			if _face_zoom_want > 0.5: # turn the face toward the camera, slight three-quarter
				_preview_yaw = lerp_angle(_preview_yaw, -0.35 + sin(_t * 0.5) * 0.25, minf(delta * 3.0, 1.0))
			else:
				_preview_yaw += delta * 0.35
		_preview_pivot.rotation.y = _preview_yaw
		_preview_body.animate(delta, 0.0)
		if _armory_cam and _preview_body.get("head"):
			var hp: Vector3 = _preview_body.head.global_position + Vector3(0, 0.1, 0)
			var look := Vector3(0, 0.95, 0).lerp(hp, fz)
			_armory_cam.position = Vector3(0, 1.05, -5.6).lerp(hp + Vector3(-0.12, 0.02, -1.25), fz)
			_armory_cam.look_at(look)
	if gunsmith_screen and gunsmith_screen.visible and _gs_pivot:
		if not _dragging:
			_gs_yaw += delta * 0.4
		_gs_pivot.rotation.y = _gs_yaw
	_animate_title(delta)
	if _ticker and setup_screen.visible:
		_ticker_x -= delta * 60.0
		if _ticker_x < -_ticker.size.x:
			_ticker_x = get_viewport().get_visible_rect().size.x
		_ticker.position.x = _ticker_x
	if _hero_pivot: # the hero steps to the centre between rail and dossier on the setup screen
		var want := -0.1 if setup_screen.visible else -1.55
		_hero_pivot.position.x = lerpf(_hero_pivot.position.x, want, minf(delta * 3.0, 1.0))
	if _reticle:
		_reticle.rotation += delta * 0.15
	var target := int(Game.cmd.get("autostart", 0))
	if target > 0 and Net.is_host() and Net.is_online and Net.players.size() >= target:
		Game.cmd.erase("autostart")
		_on_start()


# ---------------------------------------------------------------- backdrop

const SINGULARITY_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;
uniform float spin = 0.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float n2(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	// The accretion disc: hot and thin at the inner edge, violet and ragged further out,
	// streaked as it spirals in. Nothing inside the event horizon.
	float swirl = n2(vec2(a * 3.0 + TIME * spin - r * 9.0, r * 14.0)) * 0.6 + n2(vec2(a * 9.0 - TIME * spin * 2.0, r * 40.0)) * 0.4;
	float ring = smoothstep(0.26, 0.31, r) * smoothstep(1.0, 0.35, r);
	float inner = exp(-pow((r - 0.31) * 18.0, 2.0)) * 2.5;
	vec3 hot = vec3(1.0, 0.85, 0.7);
	vec3 cold = vec3(0.45, 0.25, 1.0);
	vec3 col = mix(hot, cold, smoothstep(0.3, 0.75, r)) * (ring * swirl * 1.6 + inner);
	col += vec3(0.25, 0.8, 1.0) * exp(-pow((r - 0.29) * 60.0, 2.0)) * 1.5; // photon ring
	ALBEDO = col;
}
"""

var _singularity: MeshInstance3D
var _debris: Array = []
var _hero: Node3D
var _hero_pivot: Node3D


## The void: a dark-matter singularity with a turning accretion disc, a sea
## of stars, wreckage of a station drifting past, a couple of the infected
## tumbling in the dark, and your own survivor on a lit plinth.
func _build_backdrop() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.008)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.3, 0.5)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 1.1
	env.glow_bloom = 0.15
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	camera = Camera3D.new()
	camera.fov = 55.0
	add_child(camera)
	camera.current = true
	# Stars.
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.albedo_color = Color(1.6, 1.6, 1.8)
	q.material = sm
	mm.mesh = q
	mm.instance_count = 1400
	for i in mm.instance_count:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.15, 0.6)), d * 300.0))
	var stars := MultiMeshInstance3D.new()
	stars.multimesh = mm
	add_child(stars)
	# The singularity: a black sphere inside the disc.
	var hole := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 5.0
	hs.height = 10.0
	hole.mesh = hs
	hole.material_override = Mat.flat(Color(0, 0, 0), 1.0, 0.0)
	add_child(hole)
	hole.position = Vector3(-3.0, 15.0, -60.0)
	_singularity = MeshInstance3D.new()
	var dq := QuadMesh.new()
	dq.size = Vector2(36, 36)
	_singularity.mesh = dq
	var dmat := ShaderMaterial.new()
	var dsh := Shader.new()
	dsh.code = SINGULARITY_SHADER
	dmat.shader = dsh
	dmat.set_shader_parameter("spin", 0.35)
	_singularity.material_override = dmat
	add_child(_singularity)
	_singularity.position = hole.position
	_singularity.rotation = Vector3(-1.25, 0.2, 0.15) # seen nearly edge-on
	var halo := _singularity.duplicate() as MeshInstance3D # the light bent over the top
	halo.rotation = Vector3(0, 0, 0)
	halo.scale = Vector3.ONE * 0.55
	add_child(halo)
	halo.position = hole.position + Vector3(0, 0, 0.5)
	# Wreckage drifting past.
	var parts := ["Frame_0", "Rack_0", "Hatch_0", "Bag_0", "Light_0", "Frame_0"]
	for i in parts.size():
		var holder := Node3D.new()
		add_child(holder)
		Props.model(holder, "station.glb", parts[i], Vector3.ZERO, 0.0)
		holder.position = Vector3(rng.randf_range(-14, 14), rng.randf_range(-3, 7), rng.randf_range(-40, -14))
		holder.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)
		_debris.append([holder, Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.2, 0.2)), rng.randf_range(0.05, 0.25)])
	# Two of the infected, suited, tumbling slowly in the void.
	for i in 2:
		var body := Humanoid.new()
		body.build({"zombie": true, "skin": Mat.organic(Color(0.45, 0.46, 0.4), 0.35, 0.4, 0.55, 0.25, 100 + i),
			"shirt": Mat.organic(Color(0.8, 0.8, 0.78), 0.5, 0.6, 0.9, 0.0, 200 + i),
			"pants": Mat.organic(Color(0.8, 0.8, 0.78), 0.45, 0.3, 0.9, 0.0, 300 + i),
			"shoes": Mat.flat(Color(0.2, 0.2, 0.22)), "eyes": Mat.emissive(Color(0.3, 1.0, 0.85), 4.0)})
		var k := Humanoid.kit("res://assets/models/astro_kit.glb")
		var map := {"Suit": Mat.flat(Color(0.82, 0.82, 0.8), 0.6, 0.0)}
		body._kit_part(body.head, k, "AstroHelmet_0", map)
		body._kit_part(body.spine, k, "AstroPack_0", map)
		body.arms_forward = true
		add_child(body)
		body.position = Vector3(-6.0 + i * 13.0, 2.5 + i * 2.0, -26.0 - i * 8.0)
		_debris.append([body, Vector3(0.25, 0.4, 0.15) * (1.0 if i == 0 else -1.0), 0.12])
		_zombies.append(body)
	# Your survivor, in your armour, on a lit plinth at the left of frame.
	_hero_pivot = Node3D.new()
	add_child(_hero_pivot)
	_hero_pivot.position = Vector3(-1.55, -0.95, -4.2)
	var plinth := MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 0.7
	pc.bottom_radius = 0.8
	pc.height = 0.12
	pc.radial_segments = 6
	plinth.mesh = pc
	plinth.material_override = Mat.flat(Color(0.05, 0.05, 0.07), 0.3, 0.7)
	plinth.position.y = -0.06
	_hero_pivot.add_child(plinth)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.72
	tm.outer_radius = 0.76
	tm.rings = 6
	ring.mesh = tm
	ring.material_override = Mat.emissive(Color(0.35, 0.95, 1.0), 4.0)
	_hero_pivot.add_child(ring)
	var key := SpotLight3D.new()
	key.position = Vector3(1.4, 3.0, 2.5)
	key.light_color = Color(0.75, 0.85, 1.0)
	key.light_energy = 6.0
	key.spot_range = 8.0
	key.spot_angle = 30.0
	_hero_pivot.add_child(key)
	key.look_at(_hero_pivot.global_position + Vector3(0, 1.0, 0))
	var rim := OmniLight3D.new()
	rim.position = Vector3(-0.8, 1.8, 1.0)
	rim.light_color = Color(0.6, 0.3, 1.0)
	rim.light_energy = 4.0
	rim.omni_range = 4.0
	_hero_pivot.add_child(rim)
	_rebuild_hero()
	var post := CanvasLayer.new()
	post.layer = 1
	add_child(post)
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/post_process.gdshader")
	rect.material = mat
	post.add_child(rect)


func _rebuild_hero() -> void:
	if _hero:
		_hero.queue_free()
	var body := Humanoid.new()
	var cfg := {"zombie": false,
		"skin": Mat.organic(Color(0.72, 0.55, 0.44), 0.15, 0.0, 0.6, 0.0, 10),
		"shirt": Mat.organic(Color(0.12, 0.13, 0.15), 0.4, 0.05, 0.9, 0.0, 20),
		"pants": Mat.organic(Color(0.1, 0.1, 0.12), 0.35, 0.0, 0.95, 0.0, 30),
		"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
		"hair": Mat.organic(Color(0.1, 0.07, 0.05), 0.3, 0.0, 0.8, 0.0, 40),
		"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2)}
	cfg.merge(Armory.body_config(Game.settings.get("armor", {})), true)
	body.build(cfg)
	body.arms_forward = false
	_hero_pivot.add_child(body)
	body.rotation.y = PI - 0.5 # three-quarter toward the camera
	if body.female:
		body.scale = Vector3.ONE * 0.95
	var gun := ViewModel.new()
	gun.display = true
	gun.gun_loadout = Armory.sanitize(Game.settings.get("armor", {}))
	gun.set_weapon("rifle")
	body.spine.add_child(gun)
	gun.position = Vector3(0.1, 0.42, -0.3)
	gun.scale = Vector3.ONE * 1.1
	_hero = body


# ---------------------------------------------------------------- UI
#
# Two screens. The title: nothing but DARK MATTER flickering like a dying
# tube, a slow heartbeat, a line of text that sometimes isn't what it was,
# and one button - PLAY. PLAY tears through static to the setup screen
# (name, chapter, solo / co-op, settings).

const BLOOD := Color(0.55, 0.3, 1.0) # accent (violet)
const BONE := Color(0.9, 0.95, 1.0)
const CYAN := Color(0.35, 0.95, 1.0)
const MAGENTA := Color(1.0, 0.2, 0.6)
const WHISPERS := ["it is still dark down there", "they remember you", "do not let the lights go out",
	"something answered the signal", "nobody came back from the deep", "you were never alone in here"]

var title_screen: Control
var setup_screen: Control
var title_label: Label
var title_ghost: Label
var whisper: Label
var static_rect: ColorRect
var _flicker_t := 0.0
var _whisper_t := 4.0
var _beat_t := 0.0


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.theme = UI.get_theme()
	layer.add_child(ui)

	var dark := ColorRect.new()
	dark.color = Color(0, 0, 0, 0.0)
	dark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(dark)
	_build_title()
	_build_setup()
	_build_armory()
	_build_gunsmith()
	# TV static used for the cut between screens.
	static_rect = ColorRect.new()
	static_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	static_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float amount = 0.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 cell = floor(UV * vec2(320.0, 180.0));
	float n = h(cell + floor(TIME * 40.0));
	float band = step(0.97, fract(UV.y * 3.0 - TIME * 1.7));
	COLOR = vec4(vec3(n * 0.8 + band * 0.2), amount * (0.75 + 0.25 * n));
}"""
	sm.shader = sh
	static_rect.material = sm
	ui.add_child(static_rect)
	if Game.menu_message != "" or Game.cmd.has("host") or Game.cmd.has("join"):
		_go_setup(false)


var title_ghost2: Label

## Title: DARK MATTER, wide and cold, split into cyan and magenta ghosts that
## slip off-register; a thin rule; the tagline; one button.
func _build_title() -> void:
	title_screen = Control.new()
	title_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(title_screen)
	# An orbital targeting reticle turning slowly behind the title: rings,
	# tick marks and broken arcs in cyan, one magenta arc sweeping round.
	_reticle = ColorRect.new()
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.custom_minimum_size = Vector2(640, 640)
	_reticle.size = Vector2(640, 640)
	_reticle.pivot_offset = Vector2(320, 320)
	title_screen.add_child(_reticle)
	_reticle.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_reticle.position = Vector2(get_viewport().get_visible_rect().size.x - 445.0 - 320.0, get_viewport().get_visible_rect().size.y * 0.5 - 330.0)
	var rm := ShaderMaterial.new()
	var rs := Shader.new()
	rs.code = """shader_type canvas_item;
float ring(float r, float at, float w) { return smoothstep(w, 0.0, abs(r - at)); }
void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	float a = atan(p.y, p.x) / 6.28318 + 0.5;
	float c = ring(r, 0.96, 0.004) * 0.6 + ring(r, 0.8, 0.003) * 0.35;
	c += ring(r, 0.9, 0.012) * step(0.5, fract(a * 72.0)) * 0.5; // ticks
	c += ring(r, 0.7, 0.006) * step(0.35, fract(a * 6.0)) * 0.55; // broken arcs
	float mag = ring(r, 0.86, 0.007) * smoothstep(0.0, 0.18, fract(a - TIME * 0.12)) * step(fract(a - TIME * 0.12), 0.18);
	vec3 col = vec3(0.35, 0.95, 1.0) * c + vec3(1.0, 0.2, 0.6) * mag * 2.0;
	COLOR = vec4(col, clamp(c * 0.55 + mag, 0.0, 1.0));
}"""
	rm.shader = rs
	_reticle.material = rm
	var box := VBoxContainer.new()
	title_screen.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	box.offset_left = -820
	box.offset_right = -70
	box.offset_top = -200
	box.offset_bottom = 240
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	box.add_child(UI.label("// SIGNAL RECEIVED  -  ORIGIN: TETHYS SYSTEM", 15, Color(CYAN, 0.7)))
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(750, 110)
	box.add_child(holder)
	var tf := UI.title_font(14)
	title_ghost = UI.label(Campaign.TITLE, 76, Color(CYAN, 0.5))
	title_ghost2 = UI.label(Campaign.TITLE, 76, Color(MAGENTA, 0.45))
	title_label = UI.label(Campaign.TITLE, 76, BONE)
	for l in [title_ghost, title_ghost2, title_label]:
		if tf:
			l.add_theme_font_override("font", tf)
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.add_theme_constant_override("outline_size", 0)
		holder.add_child(l)
	var rule := ColorRect.new()
	rule.color = Color(CYAN, 0.6)
	rule.custom_minimum_size = Vector2(0, 2)
	box.add_child(rule)
	var tag := UI.label(Campaign.TAGLINE.to_upper(), 19, Color(0.7, 0.78, 0.88))
	box.add_child(tag)
	box.add_child(_spacer(40))
	var play := UI.button("PLAY", func():
		Sfx.play_ui("distant_scream", -8.0, 0.0)
		_go_setup(true), 280)
	play.custom_minimum_size = Vector2(280, 62)
	var pf := UI.title_font(8)
	if pf:
		play.add_theme_font_override("font", pf)
	play.add_theme_font_size_override("font_size", 28)
	play.mouse_entered.connect(func(): Sfx.play_ui("helmet_click", -12.0, 0.1))
	var row := HBoxContainer.new()
	row.add_child(play)
	box.add_child(row)
	whisper = UI.label("", 17, Color(CYAN.lerp(MAGENTA, 0.3), 0.0))
	box.add_child(whisper)
	message = UI.label("", 18, Color(1.0, 0.5, 0.6))
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Corner readouts.
	var corner := UI.label("DM-0  //  HALCYON RELAY  //  BUILD %s" % Time.get_date_string_from_system().replace("-", "."), 13, Color(0.5, 0.6, 0.75, 0.7))
	title_screen.add_child(corner)
	corner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	corner.offset_left = 30
	corner.offset_top = -40


func _go_setup(with_static: bool) -> void:
	if with_static:
		var sm := static_rect.material as ShaderMaterial
		var set_amount := func(v: float): sm.set_shader_parameter("amount", v)
		var tw := create_tween()
		tw.tween_method(set_amount, 0.0, 1.0, 0.08)
		tw.tween_callback(func():
			title_screen.visible = false
			setup_screen.visible = true)
		tw.tween_interval(0.25)
		tw.tween_method(set_amount, 1.0, 0.0, 0.5)
	else:
		title_screen.visible = false
		setup_screen.visible = true


func _go_title() -> void:
	setup_screen.visible = false
	title_screen.visible = true


## The setup screen is a derelict-ship "Bloom terminal": a command rail of
## angled, numbered buttons on the left (they slide out on hover and explain
## themselves underneath), a mission dossier for the chosen chapter on the
## right (huge chapter number, briefing, objective, terrain, weather, known
## hostiles), and a transmission ticker crawling along the bottom.
var _hint: Label
var _dossier := {}
var _ticker: Label
var _ticker_x := 0.0
var _reticle: Control

func _rail_style(bg: Color, edge: Color, pad: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.border_width_left = 4
	sb.border_width_bottom = 1
	sb.skew = Vector2(0.28, 0.0) # parallelogram, leaning forward
	sb.content_margin_left = pad
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _rail_button(num: String, text: String, hint: String, callback: Callable, w: float = 400.0) -> Button:
	var b := UI.button("%s   %s" % [num, text], callback, w)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(w, 44)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", 20)
	var tf := UI.title_font(4)
	if tf:
		b.add_theme_font_override("font", tf)
	b.add_theme_stylebox_override("normal", _rail_style(Color(0.02, 0.03, 0.06, 0.78), Color(CYAN, 0.45), 22))
	b.add_theme_stylebox_override("hover", _rail_style(Color(0.08, 0.05, 0.16, 0.92), MAGENTA, 40))
	b.add_theme_stylebox_override("pressed", _rail_style(Color(0.2, 0.06, 0.2, 0.95), BONE, 44))
	b.add_theme_stylebox_override("focus", _rail_style(Color(0, 0, 0, 0), Color(CYAN, 0.0), 22))
	b.add_theme_color_override("font_color", Color(0.78, 0.86, 0.95))
	b.add_theme_color_override("font_hover_color", BONE)
	b.mouse_entered.connect(func():
		Sfx.play_ui("helmet_click", -14.0, 0.15)
		if _hint:
			_hint.text = "> " + hint)
	return b


func _build_setup() -> void:
	setup_screen = Control.new()
	setup_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	setup_screen.visible = false
	ui.add_child(setup_screen)
	# Scanlines, a violet vignette and a slow sweep line over everything.
	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vm := ShaderMaterial.new()
	var vs := Shader.new()
	vs.code = """shader_type canvas_item;
void fragment() {
	vec2 uv = UV;
	float scan = 0.06 * step(0.5, fract(uv.y * 240.0));
	float vig = smoothstep(0.35, 1.05, length((uv - 0.5) * vec2(1.4, 1.0)));
	float sweep = smoothstep(0.012, 0.0, abs(fract(TIME * 0.07) - uv.y)) * 0.12;
	vec3 tint = mix(vec3(0.2, 0.05, 0.35), vec3(0.0, 0.25, 0.3), uv.x);
	COLOR = vec4(tint * (vig + sweep * 3.0), clamp(scan + vig * 0.75 + sweep, 0.0, 0.9));
}"""
	vm.shader = vs
	veil.material = vm
	setup_screen.add_child(veil)

	# ---- the command rail (left)
	var rail := VBoxContainer.new()
	setup_screen.add_child(rail)
	rail.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	rail.offset_left = 56
	rail.offset_right = 520
	rail.offset_top = 32
	rail.offset_bottom = -62
	rail.add_theme_constant_override("separation", 5)
	var head := UI.label(Campaign.TITLE, 36, BONE)
	var tf := UI.title_font(12)
	if tf:
		head.add_theme_font_override("font", tf)
	rail.add_child(head)
	var sub := UI.label("BLOOM TERMINAL  //  HALCYON RELAY  //  NODE 9", 13, Color(CYAN, 0.75))
	rail.add_child(sub)
	var rule := ColorRect.new()
	rule.color = Color(MAGENTA, 0.6)
	rule.custom_minimum_size = Vector2(420, 2)
	rail.add_child(rule)
	rail.add_child(_spacer(6))

	main_panel = VBoxContainer.new()
	main_panel.add_theme_constant_override("separation", 5)
	# In a scroll box: opening the co-op options adds rows, and on a small
	# window they scroll rather than run off the bottom.
	var main_scroll := ScrollContainer.new()
	main_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_scroll.custom_minimum_size = Vector2(440, 0)
	rail.add_child(main_scroll)
	main_scroll.add_child(main_panel)
	main_panel.visibility_changed.connect(func(): main_scroll.visible = main_panel.visible)
	var cs_row := HBoxContainer.new()
	cs_row.add_theme_constant_override("separation", 10)
	var cs_lab := UI.label("CALLSIGN", 14, Color(CYAN, 0.8))
	cs_lab.custom_minimum_size = Vector2(90, 0)
	cs_row.add_child(cs_lab)
	name_edit = LineEdit.new()
	name_edit.text = Game.settings["name"]
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(300, 40)
	cs_row.add_child(name_edit)
	main_panel.add_child(cs_row)
	chapter_pick = OptionButton.new() # lives in the dossier, built below
	for i in Campaign.CHAPTERS.size():
		var ch: Dictionary = Campaign.CHAPTERS[i]
		chapter_pick.add_item("%s: %s" % [ch["subtitle"], ch["title"]], i)
	main_panel.add_child(_rail_button("1", "PLAY SOLO", "Start the campaign alone.", _on_solo))
	var coop_box := VBoxContainer.new()
	coop_box.add_theme_constant_override("separation", 6)
	coop_box.visible = false
	main_panel.add_child(_rail_button("2", "PLAY WITH FRIENDS", "Co-op for up to 4: host on Steam, host by IP, or join a friend.", func(): coop_box.visible = not coop_box.visible))
	main_panel.add_child(coop_box)
	var steam_btn := _rail_button("  >", "HOST ON STEAM", "Friends-only Steam lobby: invite friends through Steam, no IP or port forwarding. " + Platform.steam_status, _on_steam_host, 360)
	steam_btn.disabled = not Net.steam_available()
	coop_box.add_child(steam_btn)
	coop_box.add_child(_rail_button("  >", "HOST BY IP", "Open a squad channel for up to three friends on your network or by IP.", _on_host, 360))
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.placeholder_text = "Host IP address"
	ip_edit.custom_minimum_size = Vector2(160, 44)
	join_row.add_child(ip_edit)
	ip_edit.placeholder_text = "Host IP or Steam lobby code"
	join_row.add_child(_rail_button(">", "JOIN", "Type the host's IP address, or paste their Steam LOBBY CODE.", _on_join, 190))
	coop_box.add_child(join_row)
	var settings_panel := SettingsPanel.new()
	settings_panel.visible = false
	ui.add_child.call_deferred(settings_panel)
	var help := PanelContainer.new()
	help.visible = false
	main_panel.add_child(_rail_button("3", "PVP", "Free-for-all: pick a map and your class, then host on Steam, host by IP, or practise alone.", func():
		main_panel.visible = false
		pvp_panel.visible = true))
	_build_class_panel()
	main_panel.add_child(_rail_button("4", "LOADOUT", "Your class power, weapons and armour, all on one page.", _open_loadout))
	var diff_btn := _rail_button("5", "", "", func(): pass)
	var set_diff_text := func():
		var d := clampi(int(Game.settings.get("difficulty", 1)), 0, 3)
		diff_btn.text = "5   DIFFICULTY:  %s" % Game.DIFFICULTIES[d]
		if _hint:
			_hint.text = "> " + Game.DIFFICULTY_DESC[d]
	diff_btn.pressed.connect(func():
		Game.settings["difficulty"] = (int(Game.settings.get("difficulty", 1)) + 1) % 4
		Game.save_settings()
		set_diff_text.call())
	diff_btn.mouse_entered.connect(func(): set_diff_text.call())
	set_diff_text.call()
	main_panel.add_child(diff_btn)
	main_panel.add_child(_rail_button("6", "SETTINGS", "Graphics, field of view, audio and quality.", func(): settings_panel.visible = true))
	main_panel.add_child(_rail_button("7", "CONTROLS", "Rebind any key or mouse button.", func():
		help.visible = not help.visible
		_refresh_binds()))
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	row2.add_child(_rail_button("<", "BACK", "Back to the signal.", _go_title, 196))
	row2.add_child(_rail_button("X", "QUIT", "Cut the link.", func(): get_tree().quit(), 196))
	main_panel.add_child(row2)
	_hint = UI.label("> select an order", 15, Color(MAGENTA.lerp(BONE, 0.35), 0.9))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(420, 44)
	_hint.size = Vector2(420, 44)
	_hint.max_lines_visible = 2
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	main_panel.add_child(_hint)
	var ver := UI.label(preload("res://data/version.gd").label(), 12, Color(BONE, 0.45))
	ver.name = "VersionLabel"
	ui.add_child(ver)
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -320
	ver.offset_top = -26
	ver.offset_right = -12
	ver.offset_bottom = -6
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_build_pvp_panel(rail)

	lobby_panel = VBoxContainer.new()
	lobby_panel.add_theme_constant_override("separation", 10)
	rail.add_child(lobby_panel)
	lobby_panel.add_child(UI.label("SQUAD CHANNEL", 30, BONE))
	lobby_status = UI.label("", 18, Color(0.75, 0.75, 0.7))
	lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_panel.add_child(lobby_status)
	lobby_list = UI.label("", 22)
	lobby_panel.add_child(lobby_list)
	start_button = _rail_button(">>", "START CAMPAIGN", "Everyone in? Go.", _on_start)
	lobby_panel.add_child(start_button)
	pvp_button = _rail_button("X", "START FREE-FOR-ALL", "PvP on the map picked in the PvP lobby: everyone for themselves, first to 30 kills.", func():
		if Net.is_host():
			Game.start_pvp(int(Game.settings.get("pvp_map", 0))))
	lobby_panel.add_child(pvp_button)
	start_button.visibility_changed.connect(func():
		pvp_button.visible = start_button.visible
		lobby_panel.move_child(pvp_button, start_button.get_index() + (0 if _pvp_lobby else 1)))
	invite_button = _rail_button("+", "INVITE STEAM FRIENDS", "Pick friends to invite: they get a Steam chat invite, and a pop-up if their game is open.", func():
		_open_friends_panel())
	invite_button.visible = false
	lobby_panel.add_child(invite_button)
	code_button = _rail_button("#", "COPY LOBBY CODE", "Copies the code: paste it to friends (Discord, Steam chat). They put it in the JOIN box.", func():
		DisplayServer.clipboard_set(str(Net.lobby_id))
		message.text = "Lobby code %d copied." % Net.lobby_id)
	code_button.visible = false
	lobby_panel.add_child(code_button)
	lobby_panel.add_child(_rail_button("<", "LEAVE", "Close the channel.", func():
		Net.leave()
		_show_main("")))
	lobby_panel.visible = false
	message.custom_minimum_size = Vector2(440, 0)
	message.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	message.max_lines_visible = 3
	message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rail.add_child(message)
	rail.clip_contents = true

	# ---- the mission dossier (right)
	var card := PanelContainer.new()
	setup_screen.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	card.offset_left = -600
	card.offset_right = -56
	card.offset_top = -275
	card.offset_bottom = 275
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.015, 0.02, 0.045, 0.82)
	csb.border_color = Color(CYAN, 0.35)
	csb.set_border_width_all(1)
	csb.border_width_top = 3
	csb.corner_detail = 1
	csb.set_corner_radius_all(0)
	csb.content_margin_left = 26
	csb.content_margin_right = 26
	csb.content_margin_top = 18
	csb.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", csb)
	card.clip_contents = true
	var dc := VBoxContainer.new()
	dc.custom_minimum_size = Vector2(492, 0)
	dc.add_theme_constant_override("separation", 6)
	card.add_child(dc)
	var top := HBoxContainer.new()
	top.add_child(UI.label("MISSION DOSSIER", 14, Color(CYAN, 0.85)))
	var grow := Control.new()
	grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(grow)
	top.add_child(UI.label("CLASSIFIED  //  EYES ONLY", 12, Color(MAGENTA, 0.8)))
	dc.add_child(top)
	var num_row := HBoxContainer.new()
	num_row.add_theme_constant_override("separation", 18)
	var num := UI.label("01", 96, Color(BONE, 0.14))
	num.custom_minimum_size = Vector2(120, 0)
	var nf := UI.title_font(2)
	if nf:
		num.add_theme_font_override("font", nf)
	num_row.add_child(num)
	var tcol := VBoxContainer.new()
	tcol.alignment = BoxContainer.ALIGNMENT_CENTER
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tcol.custom_minimum_size = Vector2(300, 0)
	tcol.clip_contents = true
	var sub_l := UI.label("", 16, Color(CYAN, 0.8))
	var title_l := UI.label("", 36, BONE)
	var tf2 := UI.title_font(6)
	if tf2:
		title_l.add_theme_font_override("font", tf2)
	for tl in [sub_l, title_l]:
		tl.clip_text = true
		tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tl.custom_minimum_size = Vector2(300, 0)
	tcol.add_child(sub_l)
	tcol.add_child(title_l)
	num_row.add_child(tcol)
	dc.add_child(num_row)
	var pick_row := HBoxContainer.new()
	pick_row.add_theme_constant_override("separation", 6)
	pick_row.add_child(UI.button("<", func(): _pick_chapter(-1), 46))
	chapter_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chapter_pick.clip_text = true
	chapter_pick.fit_to_longest_item = false
	chapter_pick.custom_minimum_size = Vector2(380, 44)
	chapter_pick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pick_row.add_child(chapter_pick)
	pick_row.add_child(UI.button(">", func(): _pick_chapter(1), 46))
	dc.add_child(pick_row)
	# The briefing text scrolls in a fixed box: the card never grows off-screen.
	var text_scroll := ScrollContainer.new()
	text_scroll.custom_minimum_size = Vector2(492, 200)
	text_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dc.add_child(text_scroll)
	var tbox := VBoxContainer.new()
	tbox.add_theme_constant_override("separation", 6)
	tbox.custom_minimum_size = Vector2(476, 0)
	tbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_scroll.add_child(tbox)
	var brief := UI.label("", 16, Color(0.82, 0.84, 0.88))
	brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief.custom_minimum_size = Vector2(470, 0)
	tbox.add_child(brief)
	var line2 := ColorRect.new()
	line2.color = Color(CYAN, 0.25)
	line2.custom_minimum_size = Vector2(0, 1)
	tbox.add_child(line2)
	var obj := UI.label("", 16, Color(1.0, 0.85, 0.45))
	obj.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	obj.custom_minimum_size = Vector2(470, 0)
	tbox.add_child(obj)
	var tags := UI.label("", 14, Color(CYAN, 0.85))
	tags.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tags.custom_minimum_size = Vector2(470, 0)
	tbox.add_child(tags)
	var threat := UI.label("", 14, Color(1.0, 0.4, 0.45))
	threat.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	threat.custom_minimum_size = Vector2(470, 0)
	tbox.add_child(threat)
	_dossier = {"num": num, "sub": sub_l, "title": title_l, "brief": brief, "obj": obj, "tags": tags, "threat": threat}
	if Game.cmd.has("menutest"): # dev: the card and rail must keep their size for every chapter
		_menu_test.call_deferred(card, rail)
	chapter_pick.item_selected.connect(func(_i: int):
		Sfx.play_ui("helmet_click", -10.0, 0.1)
		_update_dossier())
	_update_dossier()

	# ---- the transmission ticker (bottom)
	var strip := ColorRect.new()
	strip.color = Color(0.0, 0.0, 0.0, 0.6)
	setup_screen.add_child(strip)
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -34
	strip.clip_contents = true
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lines: Array = []
	for ch in Campaign.CHAPTERS:
		for l in ch.get("cutscene", []):
			lines.append("[%s] %s" % [l[0], l[1]])
	_ticker = UI.label("   ///   ".join(lines), 14, Color(CYAN, 0.7))
	_ticker.position = Vector2(0, 7)
	strip.add_child(_ticker)

	setup_screen.add_child(help)
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	help.offset_left = -600
	help.offset_top = -380
	help.offset_right = -56
	help.offset_bottom = -50
	var hcol := VBoxContainer.new()
	hcol.add_theme_constant_override("separation", 6)
	help.add_child(hcol)
	var htop := HBoxContainer.new()
	htop.add_child(UI.label("CONTROLS  //  click a binding, then press a key", 16, Color(CYAN, 0.9)))
	hcol.add_child(htop)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	hcol.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for pair in Game.REBINDABLE:
		var action: String = pair[0]
		var row := HBoxContainer.new()
		var lab := UI.label(String(pair[1]), 16, Color(0.82, 0.84, 0.88))
		lab.custom_minimum_size = Vector2(250, 0)
		row.add_child(lab)
		var b := Button.new()
		b.custom_minimum_size = Vector2(230, 32)
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(func():
			_rebinding = action
			b.text = "PRESS A KEY...  (ESC cancels)")
		row.add_child(b)
		list.add_child(row)
		_bind_buttons[action] = b
	var hb2 := HBoxContainer.new()
	hb2.add_theme_constant_override("separation", 8)
	hb2.add_child(UI.button("RESET DEFAULTS", func():
		Game.reset_binds()
		_refresh_binds(), 250))
	hb2.add_child(UI.button("CLOSE", func(): help.visible = false, 250))
	hcol.add_child(hb2)
	hcol.add_child(UI.label("Slide: crouch while sprinting. Slide-cancel: jump mid-slide for a speed boost.", 13, Color(0.7, 0.72, 0.76)))
	_refresh_binds()


var _rebinding := ""
var _bind_buttons := {}

func _refresh_binds() -> void:
	for action in _bind_buttons.keys():
		(_bind_buttons[action] as Button).text = Game.bind_label(action)


func _input(event: InputEvent) -> void:
	if _rebinding == "":
		return
	var ok := false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			_rebinding = ""
			_refresh_binds()
			get_viewport().set_input_as_handled()
			return
		ok = true
	elif event is InputEventMouseButton and event.pressed:
		ok = true
	if ok:
		Game.set_bind(_rebinding, event)
		_rebinding = ""
		_refresh_binds()
		Sfx.play_ui("helmet_click", -6.0, 0.0)
		get_viewport().set_input_as_handled()


func _pick_chapter(dir: int) -> void:
	var n := chapter_pick.item_count
	chapter_pick.select((chapter_pick.selected + dir + n) % n)
	_update_dossier()


func _menu_test(card: Control, rail: Control) -> void:
	for i in Campaign.CHAPTERS.size():
		chapter_pick.select(i)
		_update_dossier()
		for k in 3:
			await get_tree().process_frame
		print("[menutest] ch%d card %s rail %s" % [i, card.size, rail.size])
	for t in ["short", Game.DIFFICULTY_DESC[3] + " " + Game.DIFFICULTY_DESC[2]]:
		_hint.text = "> " + t
		await get_tree().process_frame
		await get_tree().process_frame
		print("[menutest] hint %s rail min %.0f fits in %.0f (at 720p)" % [_hint.size, rail.get_combined_minimum_size().y, 720.0 - rail.offset_top + rail.offset_bottom])
	get_tree().quit()


func _update_dossier() -> void:
	if _dossier.is_empty():
		return
	var idx := maxi(chapter_pick.selected, 0)
	var ch: Dictionary = Campaign.CHAPTERS[idx]
	_dossier["num"].text = "%02d" % (idx + 1)
	_dossier["sub"].text = String(ch["subtitle"]).to_upper()
	_dossier["title"].text = String(ch["title"]).to_upper()
	var cut: Array = ch.get("cutscene", [])
	_dossier["brief"].text = ("\"%s\"" % cut[0][1]) if not cut.is_empty() else ""
	_dossier["obj"].text = "OBJECTIVE  //  " + String(ch.get("objective", "")).to_upper()
	var terrain := {"residential": "crash site, suburbs", "downtown": "downtown", "industrial": "flooded depot", "highway": "overpass",
		"mountain": "glacier, alpine summit", "hospital": "hospital district", "beach": "beach district", "desert": "desert",
		"station": "orbital station", "mars": "martian surface", "wasteland": "open glass desert"}
	var weather := String(ch.get("weather", "rain" if ch.get("rain", false) else "clear"))
	var t := "TERRAIN  %s     WEATHER  %s" % [String(terrain.get(ch.get("style", ""), ch.get("style", ""))).to_upper(), weather.to_upper()]
	if ch.has("flood"):
		t += "  +  FLOODING"
	if ch.get("office_tower", false):
		t += "     CLIMB  HALVORSEN TOWER"
	_dossier["tags"].text = t
	var names: Array = []
	for id in ch.get("specials", {}).keys():
		if Catalog.ENEMIES.has(id):
			names.append(String(Catalog.ENEMIES[id]["name"]).to_upper())
	for e in ch.get("events", []):
		if e.get("type") == "boss" and Catalog.ENEMIES.has(e.get("boss", "")):
			names.append("BOSS: " + String(Catalog.ENEMIES[e["boss"]]["name"]).to_upper())
	_dossier["threat"].text = ("KNOWN HOSTILES  //  " + ",  ".join(names)) if not names.is_empty() else ""


## Title screen life: the title flickers like a failing tube (sometimes going
## out for a few frames), the red ghost slides off-register, a heartbeat
## thumps, and now and then a whisper line surfaces and sinks.
func _animate_title(delta: float) -> void:
	if not title_screen.visible:
		return
	_flicker_t -= delta
	if _flicker_t <= 0.0:
		_flicker_t = randf_range(0.04, 0.1) if randf() < 0.25 else randf_range(1.0, 4.0)
		title_label.modulate.a = 0.3 if randf() < 0.5 else 1.0
	else:
		title_label.modulate.a = move_toward(title_label.modulate.a, 1.0, delta * 3.0)
	var glitch := randf() < 0.06
	var jit := randf_range(-18.0, 18.0) if glitch else 0.0
	var sep := 3.0 + 2.0 * sin(_t * 0.8)
	title_ghost.position = Vector2(-sep + jit, 0.0)
	title_ghost2.position = Vector2(sep - jit * 0.5, 1.0)
	_beat_t -= delta
	if _beat_t <= 0.0:
		_beat_t = 1.6
		Sfx.play_ui("heartbeat", -14.0, 0.0)
	_whisper_t -= delta
	if _whisper_t <= 0.0:
		_whisper_t = randf_range(7.0, 12.0)
		whisper.text = "> " + WHISPERS[randi() % WHISPERS.size()]
		var tw := create_tween()
		tw.tween_property(whisper, "theme_override_colors/font_color:a", 0.85, 1.2)
		tw.tween_interval(2.5)
		tw.tween_property(whisper, "theme_override_colors/font_color:a", 0.0, 2.0)


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _apply_name() -> void:
	var n := name_edit.text.strip_edges()
	Game.settings["name"] = n if n != "" else "Survivor"
	Game.save_settings()
	Net.local_name = Platform.get_player_name(Game.settings["name"])


func _on_solo() -> void:
	_apply_name()
	Net.start_solo()
	Game.start_campaign(chapter_pick.selected)


## Jump straight into Mercy General sitting in the helicopter's pilot seat on
## the hospital roof (skips the climb), for testing the flying.
func _on_heli_playtest() -> void:
	_apply_name()
	Game.cmd["heliplay"] = true
	Game.cmd["skipcutscene"] = true
	var index := 0
	for i in Campaign.CHAPTERS.size():
		if Campaign.CHAPTERS[i]["id"] == "hospital":
			index = i
	Net.start_solo()
	Game.start_campaign(index)


func _on_host() -> void:
	_apply_name()
	var err := Net.host()
	if err != OK:
		_show_main("Could not host (port %d in use?)" % Net.DEFAULT_PORT)
		return
	main_panel.visible = false
	lobby_panel.visible = true
	start_button.visible = true
	invite_button.visible = false
	lobby_status.text = "Hosting on port %d. Friends on your network join with your IP address.\n(Over the internet: use HOST ON STEAM instead, or Tailscale / port forwarding.)" % Net.DEFAULT_PORT
	_refresh_lobby()


# ---------------------------------------------------------------- PvP class build

const PvPData = preload("res://data/pvp.gd")


# ---------------------------------------------------------------- Steam invites

var code_button: Button
var _friends_panel: PanelContainer
var _friends_list: VBoxContainer
var _invite_popup: PanelContainer


func _panel_style(border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.015, 0.02, 0.045, 0.96)
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_content_margin_all(16)
	return sb


## Our own invite list (the Steam overlay only works when the game is started
## from the Steam library; try it first, then show this either way).
func _open_friends_panel() -> void:
	Net.steam_invite()
	if _friends_panel == null:
		_friends_panel = PanelContainer.new()
		_friends_panel.add_theme_stylebox_override("panel", _panel_style(Color(CYAN, 0.45)))
		_friends_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		ui.add_child(_friends_panel)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 8)
		_friends_panel.add_child(v)
		v.add_child(UI.label("INVITE STEAM FRIENDS", 26, BONE))
		v.add_child(UI.label("Friends playing Dark Matter are listed first. They need the game open to see the pop-up;\notherwise the invite waits in their Steam chat (they open the game first, then accept).", 14, Color(0.7, 0.75, 0.8)))
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size = Vector2(560, 380)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		v.add_child(scroll)
		_friends_list = VBoxContainer.new()
		_friends_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(_friends_list)
		var row := HBoxContainer.new()
		row.add_child(UI.button("REFRESH", func(): _fill_friends(), 180))
		row.add_child(UI.button("CLOSE", func(): _friends_panel.visible = false, 180))
		v.add_child(row)
	_fill_friends()
	_friends_panel.visible = true


func _fill_friends() -> void:
	for c in _friends_list.get_children():
		c.queue_free()
	var friends := Net.steam_friends()
	if friends.is_empty():
		_friends_list.add_child(UI.label("No Steam friends found (is Steam running and signed in?).", 16, Color(0.8, 0.6, 0.5)))
		return
	for f in friends:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var status := "PLAYING DARK MATTER" if f["in_game"] else ("online" if f["online"] else "offline")
		var col := Color(0.4, 1.0, 0.6) if f["in_game"] else (BONE if f["online"] else Color(0.5, 0.5, 0.55))
		var lab := UI.label("%s   [%s]" % [f["name"], status], 17, col)
		lab.custom_minimum_size = Vector2(380, 36)
		lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(lab)
		var fid := int(f["id"])
		var b := UI.button("INVITE", func(): pass, 130)
		b.pressed.connect(func():
			var ok := Net.steam_invite_friend(fid)
			b.text = "SENT" if ok else "FAILED"
			b.disabled = ok)
		h.add_child(b)
		_friends_list.add_child(h)


## A friend invited us while the game is open: one click to join.
func _show_invite_popup(from_name: String, lobby: int) -> void:
	if _invite_popup:
		_invite_popup.queue_free()
	_invite_popup = PanelContainer.new()
	_invite_popup.add_theme_stylebox_override("panel", _panel_style(Color(0.4, 1.0, 0.6, 0.7)))
	_invite_popup.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_invite_popup.position.y += 40
	ui.add_child(_invite_popup)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_invite_popup.add_child(v)
	v.add_child(UI.label("%s invited you to their lobby" % from_name, 22, BONE))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var popup := _invite_popup
	row.add_child(UI.button("JOIN", func():
		popup.queue_free()
		Net.leave()
		Net.steam_join(lobby), 160))
	row.add_child(UI.button("IGNORE", func(): popup.queue_free(), 160))
	v.add_child(row)


# ---------------------------------------------------------------- PvP lobby

var pvp_panel: VBoxContainer
var _pvp_lobby := false # the open lobby was made from the PvP panel: put START FREE-FOR-ALL first


func _build_pvp_panel(rail: Control) -> void:
	pvp_panel = VBoxContainer.new()
	pvp_panel.add_theme_constant_override("separation", 8)
	pvp_panel.visible = false
	rail.add_child(pvp_panel)
	pvp_panel.add_child(UI.label("PVP: FREE-FOR-ALL", 30, BONE))
	pvp_panel.add_child(UI.label("Everyone for themselves. First to %d kills or most kills in %d minutes." % [PvPData.SCORE_LIMIT, int(PvPData.TIME_LIMIT / 60.0)], 15, Color(0.75, 0.75, 0.7)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lab := UI.label("MAP", 14, Color(CYAN, 0.8))
	lab.custom_minimum_size = Vector2(60, 0)
	row.add_child(lab)
	var pick := OptionButton.new()
	for i in PvPData.MAPS.size():
		var m: Dictionary = PvPData.MAPS[i]
		pick.add_item(String(m["title"]), i)
	pick.selected = clampi(int(Game.settings.get("pvp_map", 0)), 0, PvPData.MAPS.size() - 1)
	pick.custom_minimum_size = Vector2(330, 40)
	pick.item_selected.connect(func(i: int):
		Game.settings["pvp_map"] = i
		Game.save_settings())
	row.add_child(pick)
	pvp_panel.add_child(row)
	var desc := UI.label("Hollow Star: a derelict carrier in orbit. Long gallery, hangar with high ground, tight tunnels.\nKappa Relay: an open relay station at dusk.", 14, Color(0.65, 0.72, 0.8))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(420, 0)
	pvp_panel.add_child(desc)
	pvp_panel.add_child(_rail_button("C", "CLASS BUILD", "Guns, lethal and three perks. Saved for every match.", _toggle_class_panel))
	var steam := _rail_button("S", "HOST PVP ON STEAM", "Friends-only Steam lobby: invite friends, then START FREE-FOR-ALL. " + Platform.steam_status, func():
		_pvp_lobby = true
		pvp_panel.visible = false
		_on_steam_host())
	steam.disabled = not Net.steam_available()
	pvp_panel.add_child(steam)
	pvp_panel.add_child(_rail_button("H", "HOST PVP BY IP", "Friends join with your IP address (port %d)." % Net.DEFAULT_PORT, func():
		_pvp_lobby = true
		pvp_panel.visible = false
		_on_host()))
	pvp_panel.add_child(_rail_button(">", "PRACTICE SOLO", "Jump straight in alone: learn the map and try your class.", func():
		_apply_name()
		Net.start_solo()
		Game.start_pvp(int(Game.settings.get("pvp_map", 0)))))
	pvp_panel.add_child(_rail_button("<", "BACK", "Back to the main orders.", func():
		_class_panel.visible = false
		pvp_panel.visible = false
		main_panel.visible = true))


func _toggle_class_panel() -> void:
	_class_panel.visible = not _class_panel.visible
	_refresh_class_panel()


func _build_class_panel() -> void:
	_class_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.015, 0.02, 0.045, 0.94)
	sb.border_color = Color(CYAN, 0.45)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(16)
	_class_panel.add_theme_stylebox_override("panel", sb)
	_class_panel.visible = false
	_class_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_class_panel.offset_left = -330
	_class_panel.offset_right = 330
	_class_panel.offset_top = -270
	_class_panel.offset_bottom = 270
	ui.add_child.call_deferred(_class_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_class_panel.add_child(v)
	v.add_child(UI.label("PVP CLASS BUILD", 28, BONE))
	var names := []
	for c in PvPData.CLASSES:
		names.append(String(c["name"]))
	names.append("Custom")
	_class_opts["class"] = _class_row(v, "CLASS", names, int(Game.settings.get("pvp_class", 0)) if int(Game.settings.get("pvp_class", 0)) >= 0 else names.size() - 1)
	var custom: Dictionary = Game.settings.get("pvp_custom", PvPData.CLASSES[0])
	var gun_names := func(ids: Array) -> Array:
		return ids.map(func(id): return String(Catalog.weapon(id).get("name", id)))
	_class_opts["primary"] = _class_row(v, "PRIMARY", gun_names.call(PvPData.PRIMARIES), maxi(0, PvPData.PRIMARIES.find(custom.get("primary", "rifle"))))
	_class_opts["secondary"] = _class_row(v, "SIDEARM", gun_names.call(PvPData.SECONDARIES), maxi(0, PvPData.SECONDARIES.find(custom.get("secondary", "pistol"))))
	_class_opts["lethal"] = _class_row(v, "LETHAL", ["Frag grenade", "None"], maxi(0, PvPData.LETHALS.find(custom.get("lethal", "frag"))))
	var cperks: Array = custom.get("perks", ["scavenger", "steady", "toughness"])
	for t in 3:
		var keys: Array = PvPData.PERKS[t].keys()
		var labels := keys.map(func(k): return String(PvPData.PERKS[t][k]["name"]))
		var cur := keys.find(cperks[t] if t < cperks.size() else keys[0])
		_class_opts["perk%d" % t] = _class_row(v, "PERK %d" % (t + 1), labels, maxi(0, cur))
	_class_desc = UI.label("", 15, Color(0.8, 0.85, 0.9))
	_class_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_class_desc.custom_minimum_size = Vector2(600, 130)
	v.add_child(_class_desc)
	v.add_child(_rail_button("<", "DONE", "Save the build.", func():
		_class_panel.visible = false, 300))
	for k in _class_opts:
		(_class_opts[k] as OptionButton).item_selected.connect(func(_i: int): _save_class())


func _class_row(parent: Control, label: String, items: Array, selected: int) -> OptionButton:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := UI.label(label, 16, Color(CYAN, 0.85))
	l.custom_minimum_size = Vector2(120, 0)
	h.add_child(l)
	var o := OptionButton.new()
	for it in items:
		o.add_item(String(it))
	o.select(clampi(selected, 0, items.size() - 1))
	o.custom_minimum_size = Vector2(420, 36)
	h.add_child(o)
	parent.add_child(h)
	return o


func _save_class() -> void:
	var ci: int = (_class_opts["class"] as OptionButton).selected
	var custom_i := PvPData.CLASSES.size()
	Game.settings["pvp_class"] = ci if ci < custom_i else -1
	var perks := []
	for t in 3:
		perks.append(PvPData.PERKS[t].keys()[(_class_opts["perk%d" % t] as OptionButton).selected])
	Game.settings["pvp_custom"] = {"name": "Custom",
		"primary": PvPData.PRIMARIES[(_class_opts["primary"] as OptionButton).selected],
		"secondary": PvPData.SECONDARIES[(_class_opts["secondary"] as OptionButton).selected],
		"lethal": PvPData.LETHALS[(_class_opts["lethal"] as OptionButton).selected],
		"perks": perks}
	Game.save_settings()
	_refresh_class_panel()


func _refresh_class_panel() -> void:
	if _class_desc == null:
		return
	var c := Game.pvp_class()
	var custom := int(Game.settings.get("pvp_class", 0)) < 0
	for k in ["primary", "secondary", "lethal", "perk0", "perk1", "perk2"]:
		(_class_opts[k] as OptionButton).disabled = not custom
	var lines := ["%s  -  %s / %s / %s" % [String(c["name"]).to_upper(), Catalog.weapon(c["primary"])["name"], Catalog.weapon(c["secondary"])["name"], "frag" if c.get("lethal", "") == "frag" else "no lethal"]]
	if c.has("desc"):
		lines.append(String(c["desc"]))
	for pk in c.get("perks", []):
		var info: Dictionary = PvPData.perk_info(String(pk))
		lines.append("+ %s: %s" % [info["name"], info["desc"]])
	if not custom:
		lines.append("(pick Custom to edit every slot)")
	_class_desc.text = "\n".join(lines)


func _on_steam_host() -> void:
	_apply_name()
	var err := Net.steam_host()
	if err != OK:
		_show_main(Platform.steam_status)
		return
	main_panel.visible = false
	lobby_panel.visible = true
	start_button.visible = true
	invite_button.visible = false
	lobby_status.text = "Opening a Steam lobby..."
	lobby_list.text = ""


func _on_join() -> void:
	_apply_name()
	if Net.is_lobby_code(ip_edit.text): # a Steam lobby code, not an IP
		if not Net.steam_available():
			_show_main("That's a Steam lobby code: start Steam, then restart the game. " + Platform.steam_status)
			return
		Net.steam_join(int(ip_edit.text.strip_edges()))
		return
	var err := Net.join(ip_edit.text.strip_edges())
	if err != OK:
		_show_main("Could not start connecting.")
		return
	main_panel.visible = false
	lobby_panel.visible = true
	start_button.visible = false
	lobby_status.text = "Connecting to %s..." % ip_edit.text
	lobby_list.text = ""


func _on_start() -> void:
	if Net.is_host():
		Game.start_campaign(chapter_pick.selected if not Game.cmd.has("chapter") else int(Game.cmd["chapter"]))


func _refresh_lobby() -> void:
	var lines := []
	var ids := Net.players.keys()
	ids.sort()
	for id in ids:
		lines.append(("> " if id == 1 else "   ") + Net.players[id]["name"] + ("  (host)" if id == 1 else ""))
	lobby_list.text = "\n".join(lines)


func _show_main(msg: String) -> void:
	_go_setup(false)
	if code_button:
		code_button.visible = false
	if _friends_panel:
		_friends_panel.visible = false
	_pvp_lobby = false
	if pvp_panel:
		pvp_panel.visible = false
	main_panel.visible = true
	lobby_panel.visible = false
	message.text = msg


# ---------------------------------------------------------------- Armory

var armory_screen: Control
var _loadout: Dictionary
var _preview_pivot: Node3D
var _armory_cam: Camera3D
var _face_zoom := 0.0 # 0 = whole body, 1 = close on the face (editing face rows)
var _face_zoom_want := 0.0
const FACE_KEYS := ["face", "skin", "eyes", "marking", "hair", "hair_color", "facial"]
var _preview_body: Node3D
var _preview_yaw := 0.4
var _dragging := false
var _armory_labels := {}
var _set_desc: Label
var _body_buttons := {}


## Full-screen survivor customisation: armour set, paint job, trim and visor,
## with a turntable preview you can drag round. Saved straight to settings.
func _build_armory() -> void:
	_loadout = Armory.sanitize(Game.settings.get("armor", {}))
	armory_screen = Control.new()
	armory_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	armory_screen.visible = false
	ui.add_child(armory_screen)
	var bg := ColorRect.new()
	bg.color = Color(0.01, 0.01, 0.015, 0.92)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	armory_screen.add_child(bg)
	# Turntable preview in its own little world.
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	svc.offset_left = 520
	armory_screen.add_child(svc)
	svc.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			_dragging = e.pressed
		elif e is InputEventMouseMotion and _dragging:
			_preview_yaw += e.relative.x * 0.01)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	svc.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.35, 0.42)
	env.ambient_light_energy = 1.1
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(-0.6, PI - 0.5, 0) # shine onto the front (the camera is on -z)
	key.light_energy = 2.2
	key.shadow_enabled = true
	vp.add_child(key)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-1.2, 2.2, 1.6)
	rim.light_color = Color(1.0, 0.25, 0.2)
	rim.light_energy = 3.0
	rim.omni_range = 5.0
	vp.add_child(rim)
	var fill := OmniLight3D.new()
	fill.position = Vector3(1.5, 1.2, -1.8)
	fill.light_color = Color(0.5, 0.7, 1.0)
	fill.light_energy = 1.5
	fill.omni_range = 5.0
	vp.add_child(fill)
	var floor_mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.8
	disc.bottom_radius = 0.85
	disc.height = 0.06
	floor_mi.mesh = disc
	floor_mi.material_override = Mat.flat(Color(0.08, 0.08, 0.09), 0.4, 0.6)
	floor_mi.position.y = -0.03
	vp.add_child(floor_mi)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 1.05, -5.6)
	vp.add_child(cam)
	cam.look_at(Vector3(0, 0.95, 0))
	_armory_cam = cam
	_preview_pivot = Node3D.new()
	vp.add_child(_preview_pivot)

	var frame := PanelContainer.new()
	armory_screen.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	frame.offset_left = 30
	frame.offset_right = 500
	frame.offset_top = 24
	frame.offset_bottom = -24
	var outer := VBoxContainer.new()
	frame.add_child(outer)
	var head := UI.label("ARMORY", 32, BONE)
	var tf := UI.title_font(10)
	if tf:
		head.add_theme_font_override("font", tf)
	outer.add_child(head)
	_set_desc = UI.label("", 15, Color(0.7, 0.78, 0.88))
	_set_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_set_desc.custom_minimum_size = Vector2(420, 44)
	outer.add_child(_set_desc)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	scroll.add_child(col)
	col.add_child(UI.label("// SURVIVOR", 13, Color(CYAN, 0.8)))
	var bodies := HBoxContainer.new()
	bodies.add_theme_constant_override("separation", 6)
	for b in Armory.BODIES:
		var bb := UI.button(String(b).to_upper(), func():
			if _loadout["body"] != b:
				_loadout["hair"] = 0 # the style lists start with each body's usual cuts
				_loadout["face"] = 0
			_loadout["body"] = b
			_loadout_changed(), 200)
		bb.toggle_mode = true
		bb.custom_minimum_size = Vector2(200, 40)
		bodies.add_child(bb)
		_body_buttons[b] = bb
	col.add_child(bodies)
	var rows := [["face", "FACE"], ["skin", "SKIN TONE"], ["eyes", "EYES"], ["marking", "MARKINGS"], ["hair", "HAIRSTYLE"], ["hair_color", "HAIR COLOUR"], ["facial", "FACIAL HAIR"], ["#", "ARMOUR PIECES"]]
	for slot in Armory.SLOTS:
		rows.append([slot, Armory.SLOT_NAMES[slot]])
	rows += [["#", "FINISH"], ["paint", "ARMOUR PAINT"], ["camo", "ARMOUR CAMO"], ["trim", "TRIM"], ["visor", "VISOR / GLOW"]]
	for row in rows:
		if row[0] == "#":
			var hl := UI.label("// " + row[1], 13, Color(CYAN, 0.8))
			col.add_child(hl)
			continue
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 4)
		var name_l := UI.label(row[1], 15, Color(0.6, 0.68, 0.8))
		name_l.custom_minimum_size = Vector2(130, 34)
		name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(name_l)
		var lb := UI.button("<", _cycle_loadout.bind(row[0], -1), 40)
		lb.custom_minimum_size = Vector2(40, 34)
		h.add_child(lb)
		var l := UI.label("", 19, BONE)
		l.custom_minimum_size = Vector2(170, 34)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(l)
		var rb := UI.button(">", _cycle_loadout.bind(row[0], 1), 40)
		rb.custom_minimum_size = Vector2(40, 34)
		h.add_child(rb)
		col.add_child(h)
		_armory_labels[row[0]] = l
	var btns := HBoxContainer.new()
	btns.add_child(UI.button("RANDOMISE", func():
		var l2 := {"body": _loadout["body"], "paint": randi() % Armory.PAINTS.size(), "camo": randi() % Armory.CAMOS.size(),
			"trim": randi() % Armory.TRIMS.size(), "visor": randi() % Armory.VISORS.size(), "guns": _loadout["guns"],
			"hair": randi() % 7, "hair_color": randi() % Armory.HAIR_COLORS.size(), "skin": randi() % Armory.SKIN_TONES.size(),
			"face": randi() % 3, "eyes": randi() % Armory.EYE_COLORS.size(), "marking": randi() % Armory.MARKINGS.size(), "facial": randi() % Armory.FACIAL.size()}
		for slot in Armory.SLOTS:
			l2[slot] = Armory.SET_ORDER[randi() % Armory.SET_ORDER.size()]
		_loadout = l2
		_loadout_changed(), 205))
	btns.add_child(UI.button("DONE", func():
		armory_screen.visible = false
		setup_screen.visible = true
		_rebuild_hero(), 205))
	outer.add_child(btns)
	outer.add_child(UI.label("Drag the survivor to turn them.", 13, Color(0.5, 0.55, 0.65)))


# ---------------------------------------------------------------- LOADOUT (one page)
## Class power, weapons and armour on a single page: three columns of big
## click-to-cycle buttons. The full Armory (3D preview, mix pieces from
## different sets) and Gunsmith (per-gun camos) are one click away.
var _loadout_panel: Control
var _lo_refresh: Array = [] # [Button, Callable returning its text]


func _open_loadout() -> void:
	if _loadout_panel == null:
		_build_loadout_page()
	_loadout_panel.visible = true
	_refresh_loadout()


func _refresh_loadout() -> void:
	for r in _lo_refresh:
		(r[0] as Button).text = (r[1] as Callable).call()


func _lo_armor() -> Dictionary:
	return Armory.sanitize(Game.settings.get("armor", {}))


func _lo_set_armor(key: String, value) -> void:
	var a := _lo_armor()
	a[key] = value
	if key == "set":
		for slot in Armory.SLOTS:
			a[slot] = value
	Game.settings["armor"] = a
	Game.save_settings()
	_refresh_loadout()


func _lo_cycle(key: String, count: int) -> void:
	var a := _lo_armor()
	_lo_set_armor(key, (int(a.get(key, 0)) + 1) % count)


func _lo_option(col: VBoxContainer, label_fn: Callable, on_click: Callable, hint: String) -> Button:
	var b := _rail_button("", "", hint, func():
		on_click.call()
		_refresh_loadout(), 380)
	b.add_theme_font_size_override("font_size", 17)
	col.add_child(b)
	_lo_refresh.append([b, label_fn])
	return b


func _build_loadout_page() -> void:
	_loadout_panel = PanelContainer.new()
	_loadout_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.01, 0.015, 0.03, 0.94)
	bg.content_margin_left = 48
	bg.content_margin_right = 48
	bg.content_margin_top = 36
	bg.content_margin_bottom = 36
	_loadout_panel.add_theme_stylebox_override("panel", bg)
	ui.add_child(_loadout_panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 18)
	_loadout_panel.add_child(outer)
	var head := HBoxContainer.new()
	head.add_child(UI.label("LOADOUT", 40, BONE))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_rail_button("<", "DONE", "Back to the menu.", func(): _loadout_panel.visible = false, 200))
	outer.add_child(head)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 36)
	outer.add_child(cols)
	var power := VBoxContainer.new()
	var guns := VBoxContainer.new()
	for c in [power, guns]:
		c.add_theme_constant_override("separation", 8)
		cols.add_child(c)
	# --- POWER: the class and its ability
	power.add_child(UI.label("POWER  (class ability, key %s)" % Game.bind_label("ability"), 22, CYAN))
	for id in Classes.ORDER:
		var cid: String = id
		var b := _lo_option(power, func():
			var c: Dictionary = Classes.info(cid)
			var on := String(Game.settings.get("spec", "jetstriker")) == cid
			return "%s %s  -  %s" % ["●" if on else "○", String(c["name"]).to_upper(), String(c["ability"]).to_upper()],
			func():
				Game.settings["spec"] = cid
				Game.save_settings(), String(Classes.info(cid)["desc"]))
		b.custom_minimum_size.y = 52
	var desc := UI.label("", 15, Color(0.8, 0.85, 0.9))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(380, 90)
	power.add_child(desc)
	_lo_refresh.append([Button.new(), func():
		desc.text = String(Classes.info(String(Game.settings.get("spec", "jetstriker")))["desc"])
		return ""])
	# --- WEAPONS
	guns.add_child(UI.label("WEAPONS", 22, CYAN))
	var starters: Array = [""]
	for id in Catalog.STARTER_WEAPONS:
		if int(Catalog.weapon(id).get("slot", 0)) == 0:
			starters.append(id)
	_lo_option(guns, func():
		var cur := String(Game.settings.get("start_primary", ""))
		return "START WITH:  %s" % ("NOTHING (find guns)" if cur == "" else Catalog.item_name(cur).to_upper()),
		func():
			var i := starters.find(String(Game.settings.get("start_primary", "")))
			Game.settings["start_primary"] = starters[(i + 1) % starters.size()]
			Game.save_settings(), "The primary you start every chapter with (you still find more on the way).")
	_lo_option(guns, func():
		var cur := int(Game.settings.get("all_gun_camo", 0))
		return "CAMO ON ALL GUNS:  %s" % String(Armory.GUN_CAMOS[cur][0]).to_upper(),
		func():
			var n := (int(Game.settings.get("all_gun_camo", 0)) + 1) % Armory.GUN_CAMOS.size()
			Game.settings["all_gun_camo"] = n
			var a := _lo_armor()
			var g := {}
			if n > 0:
				for id in Catalog.WEAPONS:
					g[id] = n
			a["guns"] = g
			Game.settings["armor"] = a
			Game.save_settings(), "Put one camo on every weapon at once.")
	guns.add_child(_rail_button(">", "GUNSMITH (per-gun camos)", "Pick a different camo for each weapon, with a preview.", func():
		_loadout_panel.visible = false
		_open_gunsmith(), 380))
	# --- ARMOUR: its own page, so this one stays readable
	guns.add_child(Control.new())
	guns.add_child(UI.label("ARMOUR", 22, CYAN))
	guns.add_child(_rail_button(">", "ARMOUR & APPEARANCE", "Suit, paint, camo, visor, face, hair and beard.", func():
		_loadout_panel.visible = false
		_open_armor_page(), 380))
	_loadout_panel.visible = false


var _armor_panel: Control


func _open_armor_page() -> void:
	if _armor_panel == null:
		_build_armor_page()
	_armor_panel.visible = true
	_refresh_loadout()


## Armour & appearance: the suit on the left, your face and hair on the right.
func _build_armor_page() -> void:
	_armor_panel = PanelContainer.new()
	_armor_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.01, 0.015, 0.03, 0.94)
	bg.content_margin_left = 48
	bg.content_margin_right = 48
	bg.content_margin_top = 36
	bg.content_margin_bottom = 36
	_armor_panel.add_theme_stylebox_override("panel", bg)
	ui.add_child(_armor_panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 18)
	_armor_panel.add_child(outer)
	var head := HBoxContainer.new()
	head.add_child(UI.label("ARMOUR & APPEARANCE", 40, BONE))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_rail_button("<", "BACK TO LOADOUT", "Back to power and weapons.", func():
		_armor_panel.visible = false
		_open_loadout(), 260))
	outer.add_child(head)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 36)
	outer.add_child(cols)
	var suit := VBoxContainer.new()
	var look := VBoxContainer.new()
	for c in [suit, look]:
		c.add_theme_constant_override("separation", 8)
		cols.add_child(c)
	suit.add_child(UI.label("SUIT", 22, CYAN))
	look.add_child(UI.label("FACE & HAIR", 22, CYAN))
	_lo_option(suit, func(): return "BODY:  %s" % String(_lo_armor()["body"]).to_upper(),
		func(): _lo_set_armor("body", "female" if _lo_armor()["body"] == "male" else "male"), "Male or female build.")
	_lo_option(suit, func(): return "SUIT:  %s" % String(Armory.SETS[String(_lo_armor()["set"])]["name"]),
		func():
			var i := Armory.SET_ORDER.find(String(_lo_armor()["set"]))
			_lo_set_armor("set", Armory.SET_ORDER[(i + 1) % Armory.SET_ORDER.size()]), "Whole armour set (mix single pieces in the full Armory).")
	_lo_option(suit, func(): return "PAINT:  %s" % String(Armory.PAINTS[int(_lo_armor()["paint"])][0]).to_upper(),
		func(): _lo_cycle("paint", Armory.PAINTS.size()), "Main armour colour and finish.")
	_lo_option(suit, func(): return "CAMO:  %s" % String(Armory.CAMOS[int(_lo_armor()["camo"])]).to_upper(),
		func(): _lo_cycle("camo", Armory.CAMOS.size()), "Pattern over the paint (✦ = animated).")
	_lo_option(suit, func(): return "TRIM:  %s" % String(Armory.TRIMS[int(_lo_armor()["trim"])][0]).to_upper(),
		func(): _lo_cycle("trim", Armory.TRIMS.size()), "Edge and detail colour.")
	_lo_option(suit, func(): return "VISOR:  %s" % String(Armory.VISORS[int(_lo_armor()["visor"])][0]).to_upper(),
		func(): _lo_cycle("visor", Armory.VISORS.size()), "Visor glow.")
	_lo_option(look, func():
		var a := _lo_armor()
		return "FACE:  %s" % String(Armory.FACES[String(a["body"])][int(a["face"])][0]).to_upper(),
		func(): _lo_cycle("face", 3), "Face shape.")
	_lo_option(look, func():
		var a := _lo_armor()
		return "HAIR:  %s" % String(Armory.HAIR_STYLES[String(a["body"])][int(a["hair"])][0]).to_upper(),
		func(): _lo_cycle("hair", Armory.HAIR_STYLES["male"].size()), "Hairstyle (hidden under full helmets).")
	_lo_option(look, func(): return "HAIR COLOUR:  %s" % String(Armory.HAIR_COLORS[int(_lo_armor()["hair_color"])][0]).to_upper(),
		func(): _lo_cycle("hair_color", Armory.HAIR_COLORS.size()), "Hair colour.")
	_lo_option(look, func(): return "FACIAL HAIR:  %s" % String(Armory.FACIAL[int(_lo_armor()["facial"])]).to_upper(),
		func(): _lo_cycle("facial", Armory.FACIAL.size()), "Stubble, goatee, beards.")
	look.add_child(_rail_button(">", "FULL ARMORY (3D preview)", "See yourself in 3D and mix pieces from different sets.", func():
		_armor_panel.visible = false
		_open_armory(), 380))
	_armor_panel.visible = false


func _open_armory() -> void:
	setup_screen.visible = false
	armory_screen.visible = true
	_loadout_changed()


func _cycle_loadout(key: String, dir: int) -> void:
	_face_zoom_want = 1.0 if key in FACE_KEYS else 0.0
	var piece_order: Array = Armory.SET_ORDER + ["none"]
	match key:
		"paint":
			_loadout[key] = posmod(int(_loadout[key]) + dir, Armory.PAINTS.size())
		"camo":
			_loadout[key] = posmod(int(_loadout[key]) + dir, Armory.CAMOS.size())
		"trim":
			_loadout["trim"] = posmod(int(_loadout["trim"]) + dir, Armory.TRIMS.size())
		"hair":
			_loadout["hair"] = posmod(int(_loadout["hair"]) + dir, Armory.HAIR_STYLES[_loadout["body"]].size())
		"face":
			_loadout["face"] = posmod(int(_loadout["face"]) + dir, 3)
		"eyes":
			_loadout["eyes"] = posmod(int(_loadout["eyes"]) + dir, Armory.EYE_COLORS.size())
		"marking":
			_loadout["marking"] = posmod(int(_loadout["marking"]) + dir, Armory.MARKINGS.size())
		"hair_color":
			_loadout["hair_color"] = posmod(int(_loadout["hair_color"]) + dir, Armory.HAIR_COLORS.size())
		"skin":
			_loadout["skin"] = posmod(int(_loadout["skin"]) + dir, Armory.SKIN_TONES.size())
		"facial":
			_loadout["facial"] = posmod(int(_loadout["facial"]) + dir, Armory.FACIAL.size())
		"visor":
			_loadout["visor"] = posmod(int(_loadout["visor"]) + dir, Armory.VISORS.size())
		_:
			if key in Armory.SLOTS:
				var i := piece_order.find(_loadout[key])
				_loadout[key] = piece_order[posmod(i + dir, piece_order.size())]
	_loadout_changed()


func _loadout_changed() -> void:
	_loadout = Armory.sanitize(_loadout)
	Game.settings["armor"] = _loadout.duplicate()
	Game.save_settings()
	Net.local_armor = _loadout.duplicate()
	var chest_id := String(_loadout["chest"])
	var s: Dictionary = Armory.SETS[chest_id] if Armory.SETS.has(chest_id) else Armory.SETS["ranger"]
	for b in _body_buttons:
		_body_buttons[b].button_pressed = b == _loadout["body"]
	_armory_labels["hair"].text = Armory.HAIR_STYLES[_loadout["body"]][_loadout["hair"]][0]
	_armory_labels["hair_color"].text = Armory.HAIR_COLORS[_loadout["hair_color"]][0]
	_armory_labels["skin"].text = Armory.SKIN_TONES[_loadout["skin"]][0]
	_armory_labels["face"].text = Armory.FACES[_loadout["body"]][_loadout["face"]][0]
	_armory_labels["eyes"].text = Armory.EYE_COLORS[_loadout["eyes"]][0]
	_armory_labels["marking"].text = Armory.MARKINGS[_loadout["marking"]][0]
	_armory_labels["facial"].text = "-" if _loadout["body"] == "female" else Armory.FACIAL[_loadout["facial"]]
	for slot in Armory.SLOTS:
		var v := String(_loadout[slot])
		_armory_labels[slot].text = "NONE" if v == "none" else Armory.SETS[v]["name"]
	_armory_labels["paint"].text = Armory.PAINTS[_loadout["paint"]][0]
	_armory_labels["camo"].text = Armory.CAMOS[_loadout["camo"]]
	_armory_labels["trim"].text = Armory.TRIMS[_loadout["trim"]][0]
	_armory_labels["visor"].text = Armory.VISORS[_loadout["visor"]][0]
	_set_desc.text = s["desc"]
	if _preview_body:
		_preview_body.queue_free()
	var body := Humanoid.new()
	var cfg := {"zombie": false,
		"skin": Mat.organic(Color(0.72, 0.55, 0.44), 0.15, 0.0, 0.6, 0.0, 10),
		"shirt": Mat.organic(Color(0.18, 0.2, 0.17), 0.4, 0.05, 0.9, 0.0, 20),
		"pants": Mat.organic(Color(0.12, 0.13, 0.14), 0.35, 0.0, 0.95, 0.0, 30),
		"shoes": Mat.flat(Color(0.06, 0.05, 0.05), 0.7),
		"hair": Mat.organic(Color(0.1, 0.07, 0.05), 0.3, 0.0, 0.8, 0.0, 40),
		"eyes": Mat.flat(Color(0.05, 0.05, 0.05), 0.2)}
	cfg.merge(Armory.body_config(_loadout), true)
	body.build(cfg)
	body.arms_forward = false
	if body.female:
		body.scale = Vector3.ONE * 0.95
	_preview_pivot.add_child(body)
	_preview_body = body
	# Their rifle slung across the chest, in the chosen gun finish.
	var gun := ViewModel.new()
	gun.display = true
	gun.gun_loadout = _loadout
	gun.set_weapon("rifle")
	body.spine.add_child(gun)
	gun.position = Vector3(0.05, 0.38, -0.26)
	gun.rotation = Vector3(0.0, 0.0, 0.9)
	gun.scale = Vector3.ONE * 1.1


# ---------------------------------------------------------------- Gunsmith
#
# Camos per weapon: pick a gun, pick a camo, it's saved for that gun only
# (loadout["guns"][id]). Your teammates see it on your gun too.

var gunsmith_screen: Control
var _gs_pivot: Node3D
var _gs_gun: Node3D
var _gs_yaw := 0.6
var _gs_weapons: Array = []
var _gs_index := 0
var _gs_name: Label
var _gs_camo_label: Label
var _gs_camo_buttons: Array = []
var _gs_attach_rows := {} # slot -> [row HBox, value Label]


func _build_gunsmith() -> void:
	for id in Catalog.WEAPONS:
		var w: Dictionary = Catalog.WEAPONS[id]
		if String(w.get("kind", "")) in ["melee", "saw", "sword"] or String(id).begins_with("akimbo_"):
			continue
		_gs_weapons.append(id)
	gunsmith_screen = Control.new()
	gunsmith_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gunsmith_screen.visible = false
	ui.add_child(gunsmith_screen)
	var bg := ColorRect.new()
	bg.color = Color(0.005, 0.008, 0.02, 0.94)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gunsmith_screen.add_child(bg)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	svc.offset_left = 520
	gunsmith_screen.add_child(svc)
	svc.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			_dragging = e.pressed
		elif e is InputEventMouseMotion and _dragging:
			_gs_yaw += e.relative.x * 0.01)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	svc.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.012, 0.025)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.42, 0.5)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	# A sky only for reflections, so gold and diamond have something to shine with.
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.5, 0.55, 0.9)
	psm.sky_horizon_color = Color(0.9, 0.85, 0.8)
	psm.ground_bottom_color = Color(0.05, 0.05, 0.08)
	sky.sky_material = psm
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(-0.7, 0.6, 0)
	key.light_energy = 2.4
	vp.add_child(key)
	for l in [[Vector3(-1.2, 0.6, 1.0), Color(0.55, 0.3, 1.0)], [Vector3(1.2, 0.3, -1.0), Color(0.35, 0.95, 1.0)]]:
		var o := OmniLight3D.new()
		o.position = l[0]
		o.light_color = l[1]
		o.light_energy = 3.0
		o.omni_range = 4.0
		vp.add_child(o)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 0.2, 3.0)
	vp.add_child(cam)
	cam.look_at(Vector3(0, 0.0, 0))
	_gs_pivot = Node3D.new()
	vp.add_child(_gs_pivot)

	var frame := PanelContainer.new()
	gunsmith_screen.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	frame.offset_left = 30
	frame.offset_right = 500
	frame.offset_top = 24
	frame.offset_bottom = -24
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	frame.add_child(col)
	var head := UI.label("GUNSMITH", 32, BONE)
	var tf := UI.title_font(10)
	if tf:
		head.add_theme_font_override("font", tf)
	col.add_child(head)
	col.add_child(UI.label("// WEAPON", 13, Color(CYAN, 0.8)))
	var h := HBoxContainer.new()
	h.add_child(UI.button("<", func(): _gs_pick(-1), 46))
	_gs_name = UI.label("", 21, BONE)
	_gs_name.custom_minimum_size = Vector2(318, 40)
	_gs_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gs_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(_gs_name)
	h.add_child(UI.button(">", func(): _gs_pick(1), 46))
	col.add_child(h)
	col.add_child(UI.label("// ATTACHMENTS", 13, Color(CYAN, 0.8)))
	for sl in Catalog.ATTACH_SLOTS:
		var slot_id: String = sl[0]
		var row := HBoxContainer.new()
		var cap := UI.label(String(sl[1]), 15, Color(0.7, 0.78, 0.88))
		cap.custom_minimum_size = Vector2(130, 34)
		cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(cap)
		row.add_child(UI.button("<", func(): _gs_cycle_attach(slot_id, -1), 40))
		var val := UI.label("", 17, BONE)
		val.custom_minimum_size = Vector2(200, 34)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(val)
		row.add_child(UI.button(">", func(): _gs_cycle_attach(slot_id, 1), 40))
		col.add_child(row)
		_gs_attach_rows[slot_id] = [row, val]
	col.add_child(UI.label("// CAMO", 13, Color(CYAN, 0.8)))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	var scroll := ScrollContainer.new() # 40+ camos: scroll through them
	scroll.custom_minimum_size = Vector2(420, 200)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(grid)
	col.add_child(scroll)
	for i in Armory.GUN_CAMOS.size():
		var b := UI.button(String(Armory.GUN_CAMOS[i][0]), func(): _gs_set_camo(i), 134)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(134, 40)
		b.add_theme_font_size_override("font_size", 16)
		grid.add_child(b)
		_gs_camo_buttons.append(b)
	_gs_camo_label = UI.label("", 15, Color(0.7, 0.78, 0.88))
	col.add_child(_gs_camo_label)
	var btns := HBoxContainer.new()
	btns.add_child(UI.button("APPLY TO ALL GUNS", func():
		var cur := int(_loadout["guns"].get(_gs_weapons[_gs_index], 0))
		for id in _gs_weapons:
			_loadout["guns"][id] = cur
		_gs_save(), 250))
	btns.add_child(UI.button("DONE", func():
		gunsmith_screen.visible = false
		setup_screen.visible = true
		_rebuild_hero(), 160))
	col.add_child(btns)
	col.add_child(UI.label("Drag the gun to turn it. Each gun keeps its own camo and attachments.\nSuppressed shots don't draw the infected. N fires the grenade launcher.", 13, Color(0.5, 0.55, 0.65)))


func _open_gunsmith() -> void:
	_loadout = Armory.sanitize(Game.settings.get("armor", {}))
	setup_screen.visible = false
	gunsmith_screen.visible = true
	_gs_refresh()


func _gs_pick(dir: int) -> void:
	_gs_index = posmod(_gs_index + dir, _gs_weapons.size())
	_gs_refresh()


func _gs_set_camo(i: int) -> void:
	_loadout["guns"][_gs_weapons[_gs_index]] = i
	_gs_save()


## Step a Gunsmith attachment slot of the shown gun through what fits it.
func _gs_cycle_attach(slot_id: String, dir: int) -> void:
	var id: String = _gs_weapons[_gs_index]
	var fits: Dictionary = Catalog.GUN_ATTACH.get(id, {})
	if not fits.has(slot_id):
		return
	var opts: Array = fits[slot_id]
	var cur: Dictionary = Armory.attachments(_loadout, id)
	var i := opts.find(cur.get(slot_id, opts[0]))
	cur[slot_id] = opts[posmod(i + dir, opts.size())]
	if not _loadout.has("attach") or not (_loadout["attach"] is Dictionary):
		_loadout["attach"] = {}
	_loadout["attach"][id] = cur
	Sfx.play_ui("mag_in", -6.0)
	_gs_save()


func _gs_save() -> void:
	_loadout = Armory.sanitize(_loadout)
	Game.settings["armor"] = _loadout.duplicate(true)
	Game.save_settings()
	Net.local_armor = _loadout.duplicate(true)
	_gs_refresh()


func _gs_refresh() -> void:
	var id: String = _gs_weapons[_gs_index]
	_gs_name.text = Catalog.item_name(id).to_upper()
	var cur := int(_loadout["guns"].get(id, 0))
	for i in _gs_camo_buttons.size():
		_gs_camo_buttons[i].button_pressed = i == cur
	_gs_camo_label.text = "Equipped: %s" % Armory.GUN_CAMOS[cur][0]
	var fits: Dictionary = Catalog.GUN_ATTACH.get(id, {})
	var at: Dictionary = Armory.attachments(_loadout, id)
	for slot_id in _gs_attach_rows:
		var r: Array = _gs_attach_rows[slot_id]
		var has_slot: bool = fits.has(slot_id) and (fits[slot_id] as Array).size() > 1
		(r[0] as Control).modulate.a = 1.0 if has_slot else 0.35
		(r[1] as Label).text = String(Catalog.ATTACH_NAMES.get(at.get(slot_id, ""), "-")) if fits.has(slot_id) else "-"
	if _gs_gun:
		_gs_gun.queue_free()
	var gun := ViewModel.new()
	gun.display = true
	gun.gun_loadout = _loadout
	gun.set_weapon(id)
	_gs_pivot.add_child(gun)
	var long_gun := {"sniper": 1.05, "lmg": 1.2, "dmr": 1.2, "rifle": 1.3, "ak47": 1.3, "shotgun": 1.3, "auto_shotgun": 1.3, "sawcarbine": 1.3, "rocket": 1.2}
	var k: float = float(long_gun.get(id, 1.7))
	gun.position = Vector3(0, -0.05, 0.25 * k / 1.7)
	gun.scale = Vector3.ONE * k
	_gs_gun = gun
