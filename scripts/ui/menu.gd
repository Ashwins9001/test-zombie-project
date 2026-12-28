extends Node3D
## Main menu (scenes/menu.tscn): a slow camera drift down a rainy street. The
## title screen has only PLAY; PLAY opens setup (solo / co-op lobby / settings).
##
## Testing shortcuts (command line, after "--"):
##   --solo [--chapter=N]         start the campaign immediately
##   --host [--autostart=2]       host, and start once 2 players are in
##   --join=127.0.0.1             join a host
##   --name=Bob                   player name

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
	if Game.menu_message != "":
		message.text = Game.menu_message
		Game.menu_message = ""
	add_child(Sfx.make_loop_player("rain", -16.0))
	add_child(Sfx.make_loop_player("drone", -20.0))
	add_child(Sfx.make_loop_player("score_piano_loop", -6.0))
	_handle_command_line.call_deferred()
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
			_loadout["paint"] = {"ranger": 0, "vanguard": 3, "wolf": 1, "shade": 1, "synchro": 7}[set_id]
			_loadout["trim"] = {"ranger": 0, "vanguard": 2, "wolf": 1, "shade": 0, "synchro": 4}[set_id]
			_loadout["visor"] = {"ranger": 1, "vanguard": 0, "wolf": 2, "shade": 4, "synchro": 3}[set_id]
			_loadout_changed()
			await get_tree().create_timer(1.2).timeout
			get_viewport().get_texture().get_image().save_png(dir + "/armory_%s.png" % set_id)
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
	if cmd.has("heliplay") and not cmd.has("host") and not cmd.has("join"):
		_on_heli_playtest()
	elif cmd.has("solo"):
		Net.start_solo()
		Game.start_campaign(int(cmd.get("chapter", 0)))
	elif cmd.has("host"):
		_on_host()
	elif cmd.has("join"):
		ip_edit.text = String(cmd["join"])
		_on_join()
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
		if not _dragging:
			_preview_yaw += delta * 0.35
		_preview_pivot.rotation.y = _preview_yaw
		_preview_body.animate(delta, 0.0)
	if gunsmith_screen and gunsmith_screen.visible and _gs_pivot:
		if not _dragging:
			_gs_yaw += delta * 0.4
		_gs_pivot.rotation.y = _gs_yaw
	_animate_title(delta)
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


func _build_setup() -> void:
	setup_screen = Control.new()
	setup_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	setup_screen.visible = false
	ui.add_child(setup_screen)
	var frame := PanelContainer.new()
	setup_screen.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	frame.offset_left = -520
	frame.offset_right = -50
	frame.offset_top = 40
	frame.offset_bottom = -40
	var col := VBoxContainer.new()
	frame.add_child(col)
	col.add_theme_constant_override("separation", 8)
	var head := UI.label(Campaign.TITLE, 30, BONE)
	var tf := UI.title_font(8)
	if tf:
		head.add_theme_font_override("font", tf)
	col.add_child(head)
	col.add_child(UI.label("MISSION TERMINAL  //  AWAITING ORDERS", 14, Color(CYAN, 0.75)))

	main_panel = VBoxContainer.new()
	main_panel.add_theme_constant_override("separation", 8)
	col.add_child(main_panel)
	main_panel.add_child(UI.label("CALLSIGN", 14, Color(CYAN, 0.8)))
	name_edit = LineEdit.new()
	name_edit.text = Game.settings["name"]
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(300, 40)
	main_panel.add_child(name_edit)
	main_panel.add_child(UI.label("CHAPTER", 14, Color(CYAN, 0.8)))
	chapter_pick = OptionButton.new()
	for i in Campaign.CHAPTERS.size():
		var ch: Dictionary = Campaign.CHAPTERS[i]
		chapter_pick.add_item("%s: %s" % [ch["subtitle"], ch["title"]], i)
	main_panel.add_child(chapter_pick)
	main_panel.add_child(UI.button("01   GO IN ALONE", _on_solo, 400))
	main_panel.add_child(UI.button("02   HOST CO-OP", _on_host, 400))
	var join_row := HBoxContainer.new()
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.placeholder_text = "Host IP address"
	ip_edit.custom_minimum_size = Vector2(170, 46)
	join_row.add_child(ip_edit)
	join_row.add_child(UI.button("03   JOIN", _on_join, 226))
	main_panel.add_child(join_row)
	var settings_panel := SettingsPanel.new()
	settings_panel.visible = false
	ui.add_child.call_deferred(settings_panel)
	var help := PanelContainer.new()
	help.visible = false
	main_panel.add_child(UI.button("04   ARMORY", _open_armory, 400))
	var row1 := HBoxContainer.new()
	row1.add_child(UI.button("Settings", func(): settings_panel.visible = true, 198))
	row1.add_child(UI.button("Controls", func(): help.visible = not help.visible, 198))
	main_panel.add_child(row1)
	main_panel.add_child(UI.button("05   GUNSMITH", _open_gunsmith, 400))
	main_panel.add_child(UI.button("06   GUNSHIP PLAYTEST", _on_heli_playtest, 400))
	var row2 := HBoxContainer.new()
	row2.add_child(UI.button("Back", _go_title, 198))
	row2.add_child(UI.button("Quit", func(): get_tree().quit(), 198))
	main_panel.add_child(row2)

	lobby_panel = VBoxContainer.new()
	lobby_panel.add_theme_constant_override("separation", 10)
	col.add_child(lobby_panel)
	lobby_panel.add_child(UI.label("CO-OP LOBBY", 30))
	lobby_status = UI.label("", 18, Color(0.75, 0.75, 0.7))
	lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_panel.add_child(lobby_status)
	lobby_list = UI.label("", 22)
	lobby_panel.add_child(lobby_list)
	start_button = UI.button("Start Campaign", _on_start)
	lobby_panel.add_child(start_button)
	lobby_panel.add_child(UI.button("Leave", func():
		Net.leave()
		_show_main("")))
	lobby_panel.visible = false
	col.add_child(message)

	setup_screen.add_child(help)
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	help.offset_left = -470
	help.offset_top = -330
	help.offset_right = -40
	help.offset_bottom = -40
	var help_text := UI.label("CONTROLS\n\nWASD move   SHIFT sprint (uses stamina)   SPACE jump\nC / CTRL crouch  -  while running: SLIDE\n(jump during a slide to slide-cancel with a speed boost)\nLEFT CLICK shoot   RIGHT CLICK aim down sights\nG melee   R reload   Z / MMB shove   V inspect   E use / revive\nT first / third person   L flashlight   Y infrared sight   B build barricade\nHELICOPTER: mouse steer  W/S A/D  SPACE/C up/down  SHIFT boost  LMB nose gun  RMB missiles\n1 / 2 / 3 / wheel switch weapons (3 = special)\nH trauma kit   Q combat stim   X grenade   F firebomb\nESC menu   F11 fullscreen\n\nStick together. Reach the next shelter.", 17, Color(0.8, 0.78, 0.74))
	help.add_child(help_text)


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
	lobby_status.text = "Hosting on port %d. Friends on your network join with your IP address.\n(Over the internet you need port forwarding until Steam networking is added.)" % Net.DEFAULT_PORT
	_refresh_lobby()


func _on_join() -> void:
	_apply_name()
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
	main_panel.visible = true
	lobby_panel.visible = false
	message.text = msg


# ---------------------------------------------------------------- Armory

var armory_screen: Control
var _loadout: Dictionary
var _preview_pivot: Node3D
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
			_loadout["body"] = b
			_loadout_changed(), 200)
		bb.toggle_mode = true
		bb.custom_minimum_size = Vector2(200, 40)
		bodies.add_child(bb)
		_body_buttons[b] = bb
	col.add_child(bodies)
	var rows := [["hair", "HAIRSTYLE"], ["hair_color", "HAIR COLOUR"], ["skin", "SKIN TONE"], ["facial", "FACIAL HAIR"], ["#", "ARMOUR PIECES"]]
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
			"trim": randi() % Armory.TRIMS.size(), "visor": randi() % Armory.VISORS.size(), "guns": _loadout["guns"]}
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


func _open_armory() -> void:
	setup_screen.visible = false
	armory_screen.visible = true
	_loadout_changed()


func _cycle_loadout(key: String, dir: int) -> void:
	var piece_order: Array = Armory.SET_ORDER + ["none"]
	match key:
		"paint":
			_loadout[key] = posmod(int(_loadout[key]) + dir, Armory.PAINTS.size())
		"camo":
			_loadout[key] = posmod(int(_loadout[key]) + dir, Armory.CAMOS.size())
		"trim":
			_loadout["trim"] = posmod(int(_loadout["trim"]) + dir, Armory.TRIMS.size())
		"hair":
			_loadout["hair"] = posmod(int(_loadout["hair"]) + dir, 4)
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


func _build_gunsmith() -> void:
	for id in Catalog.WEAPONS:
		var w: Dictionary = Catalog.WEAPONS[id]
		if String(w.get("kind", "")) in ["melee", "saw", "sword", "beam", "flame"] or String(id).begins_with("akimbo_"):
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
	col.add_child(UI.label("// CAMO", 13, Color(CYAN, 0.8)))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	col.add_child(grid)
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
	col.add_child(UI.label("Drag the gun to turn it. Each gun keeps its own camo.", 13, Color(0.5, 0.55, 0.65)))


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
	if _gs_gun:
		_gs_gun.queue_free()
	var gun := ViewModel.new()
	gun.display = true
	gun.gun_loadout = _loadout
	gun.set_weapon(id)
	_gs_pivot.add_child(gun)
	gun.position = Vector3(0, -0.05, 0.25)
	gun.scale = Vector3.ONE * 1.7
	_gs_gun = gun
