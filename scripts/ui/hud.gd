extends CanvasLayer
## In-game HUD: team health (bottom left), weapon/ammo/items (bottom right),
## objective (top left), cash (top right), crosshair, interaction prompt and
## progress bar, radio subtitles, big centre messages, the chapter intro card,
## a countdown timer, and the Esc menu.

const Catalog = preload("res://data/catalog.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")
const Crosshair = preload("res://scripts/ui/crosshair.gd")

var level = null

var root: Control
var crosshair
var objective_label: Label
var money_label: Label
var center_label: Label
var line_panel: PanelContainer
var line_label: Label
var prompt_label: Label
var progress: ProgressBar
var weapon_label: Label
var ammo_label: Label
var items_label: Label
var timer_label: Label
var team_box: VBoxContainer
var intro: ColorRect
var menu: ColorRect
var _team_rows := {}
var _center_t := 0.0
var _line_t := 0.0
var _intro_t := 0.0
var _timer_left := -1.0
var _heartbeat_t := 0.0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.get_theme()
	add_child(root)

	crosshair = Crosshair.new()
	root.add_child(crosshair)

	objective_label = UI.label("", 20, Color(0.95, 0.85, 0.6))
	root.add_child(objective_label)
	objective_label.position = Vector2(28, 22)

	money_label = UI.label("", 26, Color(0.75, 0.95, 0.6))
	root.add_child(money_label)
	money_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	money_label.offset_left = -360
	money_label.offset_right = -28
	money_label.offset_top = 18
	money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	timer_label = UI.label("", 40, Color(1.0, 0.85, 0.4))
	root.add_child(timer_label)
	timer_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	timer_label.offset_left = -200
	timer_label.offset_right = 200
	timer_label.offset_top = 16
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	center_label = UI.label("", 38, Color(1.0, 0.92, 0.85))
	root.add_child(center_label)
	center_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	center_label.offset_left = -600
	center_label.offset_right = 600
	center_label.offset_top = -220
	center_label.offset_bottom = -120
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	prompt_label = UI.label("", 22)
	root.add_child(prompt_label)
	prompt_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	prompt_label.offset_left = -400
	prompt_label.offset_right = 400
	prompt_label.offset_top = 60
	prompt_label.offset_bottom = 95
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	progress = UI.bar(Color(0.95, 0.8, 0.3), 8.0)
	root.add_child(progress)
	progress.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	progress.offset_left = -130
	progress.offset_right = 130
	progress.offset_top = 100
	progress.offset_bottom = 108
	progress.visible = false

	line_panel = PanelContainer.new()
	line_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(line_panel)
	line_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	line_panel.offset_left = -420
	line_panel.offset_right = 420
	line_panel.offset_top = -190
	line_panel.offset_bottom = -130
	line_label = UI.label("", 20)
	line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line_panel.add_child(line_label)
	line_panel.visible = false

	# Bottom right: weapon
	var wbox := VBoxContainer.new()
	wbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wbox)
	wbox.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	wbox.offset_left = -420
	wbox.offset_right = -28
	wbox.offset_top = -150
	wbox.offset_bottom = -22
	wbox.alignment = BoxContainer.ALIGNMENT_END
	weapon_label = UI.label("", 20, Color(0.8, 0.78, 0.72))
	ammo_label = UI.label("", 44)
	items_label = UI.label("", 17, Color(0.75, 0.75, 0.7))
	for l in [weapon_label, ammo_label, items_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		wbox.add_child(l)

	# Bottom left: team
	team_box = VBoxContainer.new()
	team_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	team_box.add_theme_constant_override("separation", 6)
	root.add_child(team_box)
	team_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	team_box.offset_left = 28
	team_box.offset_right = 330
	team_box.offset_top = -260
	team_box.offset_bottom = -22
	team_box.alignment = BoxContainer.ALIGNMENT_END

	_build_intro()
	_build_menu()


# ---------------------------------------------------------------- public API

func set_objective(text: String) -> void:
	objective_label.text = "OBJECTIVE\n" + text.to_upper()


func show_center(text: String, duration: float = 2.5) -> void:
	center_label.text = text
	_center_t = duration


func show_line(speaker: String, text: String) -> void:
	line_label.text = "[%s]  %s" % [speaker, text]
	line_panel.visible = true
	_line_t = 7.0


func show_hit(headshot: bool) -> void:
	crosshair.show_hit(headshot)


## Show a countdown (seconds), or hide it with -1.
func set_timer(seconds: float) -> void:
	_timer_left = seconds


func show_intro(ch: Dictionary) -> void:
	intro.get_node("Box/Sub").text = ch["subtitle"].to_upper()
	intro.get_node("Box/Title").text = ch["title"].to_upper()
	intro.get_node("Box/Text").text = ch["intro"]
	intro.visible = true
	intro.modulate.a = 1.0
	_intro_t = 6.0


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	_center_t -= delta
	center_label.modulate.a = clampf(_center_t, 0.0, 1.0)
	_line_t -= delta
	line_panel.modulate.a = clampf(_line_t, 0.0, 1.0)
	if _intro_t > 0.0:
		_intro_t -= delta
		intro.modulate.a = clampf(_intro_t / 1.5, 0.0, 1.0)
		intro.visible = _intro_t > 0.0
	if _timer_left >= 0.0:
		_timer_left = maxf(0.0, _timer_left - delta)
		timer_label.text = "%d:%02d" % [int(_timer_left) / 60, int(_timer_left) % 60]
	else:
		timer_label.text = ""
	money_label.text = "$%d" % Game.money

	if Input.is_action_just_pressed("menu"):
		toggle_menu()

	var p = level.local_player if level else null
	if p == null or not is_instance_valid(p):
		return
	_update_local(p, delta)
	_update_team()


func _update_local(p, delta: float) -> void:
	var w := Catalog.weapon(p.weapon_id)
	weapon_label.text = w["name"].to_upper()
	if p.ammo.has(p.weapon_id):
		var a: Array = p.ammo[p.weapon_id]
		ammo_label.text = "%d  /  %s" % [a[0], "∞" if a[1] < 0 else str(a[1])]
		if p.reload_left > 0.0:
			ammo_label.text = "RELOADING"
	var lo: Dictionary = Game.loadout
	var parts := []
	if int(lo["medkit"]) > 0:
		parts.append("[H] FIRST AID")
	if int(lo["pills"]) > 0:
		parts.append("[Q] PILLS")
	if int(lo["grenade"]) > 0:
		parts.append("[G] FRAG x%d" % int(lo["grenade"]))
	if int(lo["molotov"]) > 0:
		parts.append("[F] MOLOTOV")
	if p.armor:
		parts.append("KEVLAR")
	items_label.text = "   ".join(parts)

	crosshair.visible = not p.dead and not menu.visible
	crosshair.spread = clampf(p.move_speed / 6.0, 0.0, 1.0)
	prompt_label.text = p.interact_prompt if not p.dead else ""
	if p.pinned:
		prompt_label.text = "PINNED! Mash RIGHT CLICK to shove it off"
	var frac: float = p.interact_fraction()
	progress.visible = frac > 0.0
	progress.value = frac * 100.0

	# Heartbeat when badly hurt.
	if not p.dead and (p.health < 25.0 or p.downed):
		_heartbeat_t -= delta
		if _heartbeat_t <= 0.0:
			_heartbeat_t = 0.9
			Sfx.play_ui("heartbeat", -4.0, 0.0)


func _update_team() -> void:
	var players: Array = level.get_players()
	var seen := {}
	for p in players:
		seen[p.peer_id] = true
		if not _team_rows.has(p.peer_id):
			var row := VBoxContainer.new()
			row.add_theme_constant_override("separation", 1)
			var name_l := UI.label(p.display_name, 18)
			var bar := UI.bar(Color(0.3, 0.75, 0.3), 9.0)
			row.add_child(name_l)
			row.add_child(bar)
			team_box.add_child(row)
			_team_rows[p.peer_id] = {"row": row, "name": name_l, "bar": bar}
		var r: Dictionary = _team_rows[p.peer_id]
		var hp: float = p.health
		var status := ""
		var color := Color(0.3, 0.75, 0.3) if hp > 40.0 else (Color(0.85, 0.7, 0.2) if hp > 20.0 else Color(0.85, 0.2, 0.15))
		if p.dead:
			status = "  DEAD"
			color = Color(0.3, 0.3, 0.3)
			hp = 0.0
		elif p.downed:
			status = "  DOWN"
			color = Color(0.9, 0.15, 0.1)
		elif p.pinned:
			status = "  PINNED"
		var you := "  (you)" if p == level.local_player else ""
		r["name"].text = "%s%s%s   %d" % [p.display_name, you, status, ceili(maxf(hp, 0.0))]
		r["bar"].value = hp
		var fill: StyleBoxFlat = r["bar"].get_theme_stylebox("fill")
		fill.bg_color = color
	for id in _team_rows.keys():
		if not seen.has(id):
			_team_rows[id]["row"].queue_free()
			_team_rows.erase(id)


# ---------------------------------------------------------------- intro card & menu

func _build_intro() -> void:
	intro = ColorRect.new()
	intro.color = Color(0, 0, 0, 0.82)
	intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(intro)
	intro.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -480
	box.offset_right = 480
	box.offset_top = -170
	box.offset_bottom = 170
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var sub := UI.label("", 24, Color(0.85, 0.25, 0.18))
	sub.name = "Sub"
	var title := UI.label("", 72)
	title.name = "Title"
	var text := UI.label("", 21, Color(0.8, 0.78, 0.74))
	text.name = "Text"
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for l in [sub, title, text]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	intro.visible = false


func _build_menu() -> void:
	menu = ColorRect.new()
	menu.color = Color(0, 0, 0, 0.7)
	root.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	menu.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -160
	box.offset_right = 160
	box.offset_top = -150
	box.offset_bottom = 150
	box.add_theme_constant_override("separation", 12)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := UI.label("PAUSED" if not Net.is_online else "MENU", 44)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	box.add_child(UI.button("Resume", toggle_menu))
	var sens_l := UI.label("Mouse sensitivity", 18)
	box.add_child(sens_l)
	var sens := HSlider.new()
	sens.min_value = 0.2
	sens.max_value = 3.0
	sens.step = 0.05
	sens.value = float(Game.settings["mouse_sensitivity"])
	sens.value_changed.connect(func(v: float):
		Game.settings["mouse_sensitivity"] = v
		Game.save_settings())
	box.add_child(sens)
	box.add_child(UI.button("Quit to main menu", func(): Game.quit_to_menu()))
	menu.visible = false


func _unhandled_input(event: InputEvent) -> void:
	# Clicking the window grabs the mouse again (e.g. after alt-tab).
	if event is InputEventMouseButton and event.pressed and not menu.visible and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func toggle_menu() -> void:
	menu.visible = not menu.visible
	var p = level.local_player if level else null
	if p and is_instance_valid(p):
		p.input_enabled = not menu.visible
	if not Net.is_online:
		get_tree().paused = menu.visible # solo only; you can't pause co-op
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu.visible else Input.MOUSE_MODE_CAPTURED
