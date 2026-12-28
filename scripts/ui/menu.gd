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
			_loadout["paint"] = {"ranger": 0, "vanguard": 3, "wolf": 1, "shade": 1, "synchro": 7}[set_id]
			_loadout["trim"] = {"ranger": 0, "vanguard": 2, "wolf": 1, "shade": 0, "synchro": 4}[set_id]
			_loadout["visor"] = {"ranger": 1, "vanguard": 0, "wolf": 2, "shade": 4, "synchro": 3}[set_id]
			_loadout_changed()
			await get_tree().create_timer(1.2).timeout
			get_viewport().get_texture().get_image().save_png(dir + "/armory_%s.png" % set_id)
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
	camera.position = Vector3(sin(_t * 0.07) * 1.5, 1.7 + sin(_t * 0.3) * 0.05, -6.0 - fmod(_t * 0.8, 40.0))
	camera.rotation = Vector3(-0.03, sin(_t * 0.05) * 0.15, 0)
	for z in _zombies:
		z.animate(delta, 0.0)
	if armory_screen and armory_screen.visible and _preview_body:
		if not _dragging:
			_preview_yaw += delta * 0.35
		_preview_pivot.rotation.y = _preview_yaw
		_preview_body.animate(delta, 0.0)
	_animate_title(delta)
	var target := int(Game.cmd.get("autostart", 0))
	if target > 0 and Net.is_host() and Net.is_online and Net.players.size() >= target:
		Game.cmd.erase("autostart")
		_on_start()


# ---------------------------------------------------------------- backdrop

func _build_backdrop() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.025, 0.035)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.2, 0.22, 0.28)
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.ssr_enabled = true
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.05
	env.volumetric_fog_albedo = Color(0.6, 0.62, 0.68)
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.75
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var street := Node3D.new()
	add_child(street)
	var ch: Dictionary = Campaign.CHAPTERS[0].duplicate(true)
	ch["length"] = 90.0
	ch["events"] = []
	ch["seed"] = 77
	Builder.new().build(street, ch)
	camera = Camera3D.new()
	camera.fov = 65.0
	add_child(camera)
	camera.current = true
	# A few infected standing in the fog down the street.
	for i in 4:
		var body := Humanoid.new()
		var shade := Color(0.5, 0.5, 0.44).darkened(i * 0.08)
		body.build({"zombie": true, "skin": Mat.organic(shade, 0.35, 0.4, 0.55, 0.25, 100 + i % 3),
			"shirt": Mat.organic(Color(0.3, 0.28, 0.26), 0.5, 0.7, 0.95, 0.0, 200 + i % 3),
			"pants": Mat.organic(Color(0.12, 0.13, 0.16), 0.45, 0.3, 0.95, 0.0, 300 + i % 3),
			"shoes": Mat.flat(Color(0.06, 0.05, 0.05))})
		body.arms_forward = i % 2 == 0
		body.head_tilt = randf_range(-0.4, 0.4)
		body.hunch = 0.25
		add_child(body)
		body.position = Vector3(randf_range(-4.0, 4.0), 0, -48.0 - i * 6.0)
		body.rotation.y = randf_range(-0.4, 0.4)
		_zombies.append(body)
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


# ---------------------------------------------------------------- UI
#
# Two screens. The title: nothing but DARK MATTER flickering like a dying
# tube, a slow heartbeat, a line of text that sometimes isn't what it was,
# and one button - PLAY. PLAY tears through static to the setup screen
# (name, chapter, solo / co-op, settings).

const BLOOD := Color(0.62, 0.06, 0.05)
const BONE := Color(0.86, 0.84, 0.78)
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
	dark.color = Color(0, 0, 0, 0.55)
	dark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(dark)
	_build_title()
	_build_setup()
	_build_armory()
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


func _build_title() -> void:
	title_screen = Control.new()
	title_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(title_screen)
	var box := VBoxContainer.new()
	title_screen.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -600
	box.offset_right = 600
	box.offset_top = -230
	box.offset_bottom = 260
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(1200, 130)
	box.add_child(holder)
	# A red "ghost" copy of the title jitters behind the real one.
	title_ghost = UI.label(Campaign.TITLE, 118, Color(BLOOD, 0.55))
	title_label = UI.label(Campaign.TITLE, 118, BONE)
	for l in [title_ghost, title_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.add_theme_constant_override("outline_size", 0)
		holder.add_child(l)
	var tag := UI.label(Campaign.TAGLINE.to_upper(), 17, Color(0.6, 0.58, 0.55))
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tag)
	box.add_child(_spacer(70))
	var play := Button.new()
	play.text = "PLAY"
	play.flat = true
	play.custom_minimum_size = Vector2(260, 70)
	play.add_theme_font_size_override("font_size", 40)
	play.add_theme_color_override("font_color", Color(0.75, 0.72, 0.68))
	play.add_theme_color_override("font_hover_color", Color(1.0, 0.2, 0.15))
	play.add_theme_color_override("font_focus_color", Color(1.0, 0.2, 0.15))
	play.mouse_entered.connect(func(): Sfx.play_ui("helmet_click", -12.0, 0.1))
	play.pressed.connect(func():
		Sfx.play_ui("distant_scream", -8.0, 0.0)
		_go_setup(true))
	var row := CenterContainer.new()
	row.add_child(play)
	box.add_child(row)
	whisper = UI.label("", 16, Color(0.55, 0.1, 0.08, 0.0))
	whisper.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(whisper)
	message = UI.label("", 18, Color(1.0, 0.5, 0.4))
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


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
	var strip := ColorRect.new()
	strip.color = Color(0.0, 0.0, 0.0, 0.6)
	strip.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	strip.offset_right = 500
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	setup_screen.add_child(strip)
	var edge := ColorRect.new()
	edge.color = BLOOD
	edge.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	edge.offset_left = 500
	edge.offset_right = 503
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	setup_screen.add_child(edge)

	var col := VBoxContainer.new()
	setup_screen.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 60
	col.offset_right = 460
	col.offset_top = 36
	col.offset_bottom = -20
	col.add_theme_constant_override("separation", 8)
	col.add_child(UI.label(Campaign.TITLE, 40, BONE))

	main_panel = VBoxContainer.new()
	main_panel.add_theme_constant_override("separation", 8)
	col.add_child(main_panel)
	main_panel.add_child(UI.label("CALLSIGN", 14, Color(0.6, 0.3, 0.26)))
	name_edit = LineEdit.new()
	name_edit.text = Game.settings["name"]
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(300, 40)
	main_panel.add_child(name_edit)
	main_panel.add_child(UI.label("CHAPTER", 14, Color(0.6, 0.3, 0.26)))
	chapter_pick = OptionButton.new()
	for i in Campaign.CHAPTERS.size():
		var ch: Dictionary = Campaign.CHAPTERS[i]
		chapter_pick.add_item("%s: %s" % [ch["subtitle"], ch["title"]], i)
	main_panel.add_child(chapter_pick)
	main_panel.add_child(UI.button("Go In Alone", _on_solo, 400))
	main_panel.add_child(UI.button("Host Co-op", _on_host, 400))
	var join_row := HBoxContainer.new()
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.placeholder_text = "Host IP address"
	ip_edit.custom_minimum_size = Vector2(170, 46)
	join_row.add_child(ip_edit)
	join_row.add_child(UI.button("Join Co-op", _on_join, 226))
	main_panel.add_child(join_row)
	var settings_panel := SettingsPanel.new()
	settings_panel.visible = false
	ui.add_child.call_deferred(settings_panel)
	var help := PanelContainer.new()
	help.visible = false
	main_panel.add_child(UI.button("Armory: Customise Your Survivor", _open_armory, 400))
	var row1 := HBoxContainer.new()
	row1.add_child(UI.button("Settings", func(): settings_panel.visible = true, 198))
	row1.add_child(UI.button("Controls", func(): help.visible = not help.visible, 198))
	main_panel.add_child(row1)
	main_panel.add_child(UI.button("Playtest: Gunship", _on_heli_playtest, 400))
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
		_flicker_t = randf_range(0.04, 0.12) if randf() < 0.25 else randf_range(0.8, 3.5)
		title_label.modulate.a = 0.15 if randf() < 0.5 else 1.0
	else:
		title_label.modulate.a = move_toward(title_label.modulate.a, 1.0, delta * 3.0)
	var jit := 0.0 if randf() > 0.08 else randf_range(-14.0, 14.0)
	title_ghost.position = Vector2(4.0 + jit + sin(_t * 0.9) * 3.0, 2.0 + cos(_t * 1.3) * 2.0)
	title_ghost.modulate.a = 0.45 + 0.35 * absf(sin(_t * 0.6))
	_beat_t -= delta
	if _beat_t <= 0.0:
		_beat_t = 1.6
		Sfx.play_ui("heartbeat", -14.0, 0.0)
	_whisper_t -= delta
	if _whisper_t <= 0.0:
		_whisper_t = randf_range(7.0, 12.0)
		whisper.text = WHISPERS[randi() % WHISPERS.size()]
		var tw := create_tween()
		tw.tween_property(whisper, "modulate:a", 0.0, 0.01)
		tw.tween_property(whisper, "theme_override_colors/font_color:a", 0.8, 1.5)
		tw.tween_interval(2.5)
		tw.tween_property(whisper, "theme_override_colors/font_color:a", 0.0, 2.0)
		whisper.modulate.a = 1.0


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

	var col := VBoxContainer.new()
	armory_screen.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 50
	col.offset_right = 480
	col.offset_top = 40
	col.add_theme_constant_override("separation", 12)
	col.add_child(UI.label("ARMORY", 44, BONE))
	_set_desc = UI.label("", 16, Color(0.7, 0.68, 0.64))
	_set_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_set_desc.custom_minimum_size = Vector2(420, 70)
	for row in [["set", "ARMOUR"], ["paint", "PAINT JOB"], ["trim", "TRIM"], ["visor", "VISOR / GLOW"]]:
		col.add_child(UI.label(row[1], 14, Color(0.6, 0.3, 0.26)))
		var h := HBoxContainer.new()
		h.add_child(UI.button("<", _cycle_loadout.bind(row[0], -1), 60))
		var l := UI.label("", 24, BONE)
		l.custom_minimum_size = Vector2(280, 46)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(l)
		h.add_child(UI.button(">", _cycle_loadout.bind(row[0], 1), 60))
		col.add_child(h)
		_armory_labels[row[0]] = l
		if row[0] == "set":
			col.add_child(_set_desc)
	col.add_child(UI.button("Randomise", func():
		_loadout = {"set": Armory.SET_ORDER[randi() % Armory.SET_ORDER.size()], "paint": randi() % Armory.PAINTS.size(),
			"trim": randi() % Armory.TRIMS.size(), "visor": randi() % Armory.VISORS.size()}
		_loadout_changed(), 400))
	col.add_child(UI.button("Done", func():
		armory_screen.visible = false
		setup_screen.visible = true, 400))
	col.add_child(UI.label("Drag the survivor to turn them.", 14, Color(0.5, 0.5, 0.5)))


func _open_armory() -> void:
	setup_screen.visible = false
	armory_screen.visible = true
	_loadout_changed()


func _cycle_loadout(key: String, dir: int) -> void:
	match key:
		"set":
			var i := Armory.SET_ORDER.find(_loadout["set"])
			_loadout["set"] = Armory.SET_ORDER[posmod(i + dir, Armory.SET_ORDER.size())]
		"paint":
			_loadout["paint"] = posmod(int(_loadout["paint"]) + dir, Armory.PAINTS.size())
		"trim":
			_loadout["trim"] = posmod(int(_loadout["trim"]) + dir, Armory.TRIMS.size())
		"visor":
			_loadout["visor"] = posmod(int(_loadout["visor"]) + dir, Armory.VISORS.size())
	_loadout_changed()


func _loadout_changed() -> void:
	_loadout = Armory.sanitize(_loadout)
	Game.settings["armor"] = _loadout.duplicate()
	Game.save_settings()
	Net.local_armor = _loadout.duplicate()
	var s: Dictionary = Armory.SETS[_loadout["set"]]
	_armory_labels["set"].text = s["name"]
	_armory_labels["paint"].text = Armory.PAINTS[_loadout["paint"]][0]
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
	_preview_pivot.add_child(body)
	_preview_body = body
