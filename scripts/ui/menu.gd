extends Node3D
## Main menu (scenes/menu.tscn): a slow camera drift down a rainy street behind
## the title, with Solo / Host / Join buttons, a co-op lobby, and settings.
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
	add_child(Sfx.make_loop_player("rain", -14.0))
	add_child(Sfx.make_loop_player("drone", -16.0))
	_handle_command_line.call_deferred()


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

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.theme = UI.get_theme()
	layer.add_child(ui)

	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 520
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(shade)

	var col := VBoxContainer.new()
	ui.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 60
	col.offset_right = 480
	col.offset_top = 70
	col.offset_bottom = -40
	col.add_theme_constant_override("separation", 10)

	col.add_child(UI.label(Campaign.TITLE, 76, Color(0.92, 0.9, 0.85)))
	var tag := UI.label(Campaign.TAGLINE, 18, Color(0.85, 0.3, 0.22))
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tag)
	col.add_child(_spacer(20))

	main_panel = VBoxContainer.new()
	main_panel.add_theme_constant_override("separation", 10)
	col.add_child(main_panel)
	main_panel.add_child(UI.label("YOUR NAME", 15, Color(0.6, 0.6, 0.58)))
	name_edit = LineEdit.new()
	name_edit.text = Game.settings["name"]
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(300, 40)
	main_panel.add_child(name_edit)
	main_panel.add_child(UI.label("START AT", 15, Color(0.6, 0.6, 0.58)))
	chapter_pick = OptionButton.new()
	for i in Campaign.CHAPTERS.size():
		var ch: Dictionary = Campaign.CHAPTERS[i]
		chapter_pick.add_item("%s: %s" % [ch["subtitle"], ch["title"]], i)
	main_panel.add_child(chapter_pick)
	main_panel.add_child(_spacer(6))
	main_panel.add_child(UI.button("Solo Campaign", _on_solo))
	main_panel.add_child(UI.button("Playtest: Gunship", _on_heli_playtest))
	main_panel.add_child(UI.button("Host Co-op Game", _on_host))
	var join_row := HBoxContainer.new()
	ip_edit = LineEdit.new()
	ip_edit.text = "127.0.0.1"
	ip_edit.placeholder_text = "Host IP address"
	ip_edit.custom_minimum_size = Vector2(170, 46)
	join_row.add_child(ip_edit)
	join_row.add_child(UI.button("Join Co-op", _on_join, 150))
	main_panel.add_child(join_row)
	var settings_panel := SettingsPanel.new()
	settings_panel.visible = false
	main_panel.add_child(UI.button("Settings & Graphics", func(): settings_panel.visible = true))
	ui.add_child.call_deferred(settings_panel)
	main_panel.add_child(UI.button("Quit", func(): get_tree().quit()))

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

	message = UI.label("", 18, Color(1.0, 0.5, 0.4))
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(message)

	var help := PanelContainer.new()
	ui.add_child(help)
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	help.offset_left = -470
	help.offset_top = -330
	help.offset_right = -40
	help.offset_bottom = -40
	var help_text := UI.label("CONTROLS\n\nWASD move   SHIFT sprint (uses stamina)   SPACE jump\nC / CTRL crouch  -  while running: SLIDE\n(jump during a slide to slide-cancel with a speed boost)\nLEFT CLICK shoot   RIGHT CLICK aim down sights\nG melee   R reload   Z / MMB shove   V inspect   E use / revive\nT first / third person   L flashlight   Y infrared sight   B build barricade\nHELICOPTER: mouse steer  W/S A/D  SPACE/C up/down  SHIFT boost  LMB nose gun  RMB missiles\n1 / 2 / 3 / wheel switch weapons (3 = special)\nH trauma kit   Q combat stim   X grenade   F firebomb\nESC menu   F11 fullscreen\n\nStick together. Reach the next shelter.", 17, Color(0.8, 0.78, 0.74))
	help.add_child(help_text)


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
	main_panel.visible = true
	lobby_panel.visible = false
	message.text = msg
