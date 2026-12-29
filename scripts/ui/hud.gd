extends CanvasLayer
## In-game HUD: team health (bottom left), weapon/ammo/items (bottom right),
## objective (top left), cash (top right), crosshair, interaction prompt and
## progress bar, radio subtitles, big centre messages, the chapter intro card,
## a countdown timer, the Esc menu, plus: stamina bar, boss health bar,
## sniper scope overlay and the jump-scare flash. Hidden during cutscenes.

const Truck = preload("res://scripts/level/truck.gd")
const Catalog = preload("res://data/catalog.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")
const Crosshair = preload("res://scripts/ui/crosshair.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const HeliHud = preload("res://scripts/ui/heli_hud.gd")
const Waymarker = preload("res://scripts/ui/waymarker.gd")
const Mat = preload("res://scripts/fx/materials.gd")
const DriveDash = preload("res://scripts/ui/drive_dash.gd")
const Vehicles = preload("res://data/vehicles.gd")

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
var stamina_bar: ProgressBar
var _exhaust_label: Label
var _ability_label: Label
var _ability_bar: ProgressBar
var _weapon_rows: Array = [] # [panel, key label, name label, ammo label]
var boss_box: VBoxContainer
var boss_label: Label
var boss_bar: ProgressBar
var truck_box: VBoxContainer
var truck_label: Label
var truck_bar: ProgressBar
## Driving HUD (The Run, at the wheel): speed, where you are across the road,
## distance to go, controls, and that Rook is on the gun.
var drive_panel: PanelContainer
var dash: Control
var dash_keys: Label
var _was_cine := false
var garage: Control
var _garage_pick := ""
var _garage_cb: Callable
var _garage_labels := {}
var drive_speed: Label
var drive_info: Label
var drive_lane: ProgressBar
var drive_route: ProgressBar
var _driving := false
var scope: ColorRect
var scare_rect: ColorRect
var hud_root: Control # everything except the menu (hidden in cutscenes)
var combo_label: Label
var _combo := 0
var _combo_t := 0.0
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

	# Sniper scope: black everywhere except a circle, with thin crosshairs.
	scope = ColorRect.new()
	scope.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec2 screen = vec2(1920.0, 1080.0);
uniform int kind = 0;
float seg(vec2 p, vec2 a, vec2 b, float w) {
	vec2 pa = p - a, ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return 1.0 - smoothstep(w * 0.6, w, length(pa - ba * h));
}
void fragment() {
	vec2 p = (UV - 0.5) * screen / screen.y;
	if (kind == 1) {
		// ACOG: a wide eyepiece with a soft dark ring and the housing's
		// shadow, an illuminated chevron and a bullet-drop ladder below it.
		float r = length(p);
		float ring = smoothstep(0.36, 0.47, r);
		float housing = smoothstep(0.47, 0.5, r);
		float shade = ring * 0.92 + housing;
		float chev = seg(p, vec2(-0.022, 0.024), vec2(0.0, 0.0), 0.0035) + seg(p, vec2(0.022, 0.024), vec2(0.0, 0.0), 0.0035);
		chev += seg(p, vec2(0.0, 0.0), vec2(0.0, -0.002), 0.003);
		float ladder = seg(p, vec2(0.0, 0.03), vec2(0.0, 0.17), 0.0015) * 0.0;
		for (int i = 1; i <= 4; i++) {
			float y = 0.035 * float(i) + 0.01;
			float w = 0.018 - 0.003 * float(i);
			ladder += seg(p, vec2(-w, y), vec2(w, y), 0.0016);
		}
		ladder += seg(p, vec2(0.0, 0.03), vec2(0.0, 0.155), 0.0014);
		ladder += seg(p, vec2(-0.3, 0.0), vec2(-0.1, 0.0), 0.0016) + seg(p, vec2(0.1, 0.0), vec2(0.3, 0.0), 0.0016);
		vec4 c = vec4(0.0, 0.0, 0.0, clamp(shade + ladder * 0.85, 0.0, 1.0));
		c = mix(c, vec4(1.0, 0.15, 0.08, 1.0), clamp(chev, 0.0, 1.0));
		COLOR = c;
	} else if (kind == 2 || kind == 3) {
		// Red dot (2) / holographic (3): a 1x reflex sight. The world stays
		// bright; the sight's housing frames a clear window with a faint blue
		// coating, and the reticle floats dead centre.
		float r = length(p);
		float frame;
		float win;
		if (kind == 2) {
			// a round tube: its rim, and the dark body round it
			win = 1.0 - smoothstep(0.30, 0.31, r);
			frame = smoothstep(0.30, 0.31, r) * (1.0 - smoothstep(0.36, 0.38, r)) * 0.95;
			frame += smoothstep(0.38, 0.6, r) * 0.35;
		} else {
			// a wide rectangular window under a hood
			vec2 q = abs(p) - vec2(0.34, 0.22);
			float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.03;
			win = 1.0 - smoothstep(0.0, 0.006, d);
			frame = smoothstep(0.0, 0.006, d) * (1.0 - smoothstep(0.05, 0.07, d)) * 0.95;
			frame += smoothstep(0.07, 0.35, d) * 0.3;
		}
		vec3 red = vec3(1.0, 0.12, 0.06);
		float dot_c = 1.0 - smoothstep(0.0025, 0.0045, r);
		float halo = (1.0 - smoothstep(0.0, 0.016, r)) * 0.35;
		float ret = dot_c;
		if (kind == 3) {
			float ring = 1.0 - smoothstep(0.0012, 0.0026, abs(r - 0.055));
			float ticks = 0.0;
			ticks += seg(p, vec2(0.0, 0.062), vec2(0.0, 0.078), 0.0024);
			ticks += seg(p, vec2(0.0, -0.062), vec2(0.0, -0.078), 0.0024);
			ticks += seg(p, vec2(0.062, 0.0), vec2(0.078, 0.0), 0.0024);
			ticks += seg(p, vec2(-0.062, 0.0), vec2(-0.078, 0.0), 0.0024);
			ret = clamp(dot_c + ring + ticks, 0.0, 1.0);
			halo += (1.0 - smoothstep(0.0, 0.012, abs(r - 0.055))) * 0.18;
		}
		vec4 c = vec4(0.03, 0.035, 0.04, clamp(frame, 0.0, 1.0));
		c = mix(c, vec4(0.55, 0.75, 1.0, 0.07), win * (1.0 - ret)); // lens coating
		c = mix(c, vec4(red, 1.0), clamp(ret + halo * win, 0.0, 1.0));
		COLOR = c;
	} else {
	float r = length(p);
	float edge = smoothstep(0.42, 0.435, r);
	float line = (abs(p.x) < 0.0012 || abs(p.y) < 0.0012) ? 1.0 : 0.0;
	line *= step(0.02, r); // gap in the middle
	float dot_c = 1.0 - smoothstep(0.003, 0.005, r);
	float vignette = smoothstep(0.25, 0.43, r) * 0.5;
	COLOR = vec4(0.0, 0.0, 0.0, clamp(edge + line * 0.85 + vignette, 0.0, 1.0));
	COLOR = mix(COLOR, vec4(1.0, 0.2, 0.1, 1.0), dot_c);
	}
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	scope.material = sm
	scope.visible = false
	root.add_child(scope)

	scare_rect = ColorRect.new()
	scare_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scare_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scare_rect.color = Color(0.75, 1.0, 0.92, 0.0)
	root.add_child(scare_rect)

	hud_root = Control.new()
	hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud_root)
	var main_root := root
	root = hud_root # build the rest of the HUD inside hud_root

	var marker := Waymarker.new()
	marker.level = level
	root.add_child(marker)
	var heli_hud := HeliHud.new()
	heli_hud.level = level
	root.add_child(heli_hud)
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
	wbox.offset_top = -330
	wbox.add_theme_constant_override("separation", 3)
	# Your guns, one row each, in key order (1 2 3 primaries, 4 sidearm,
	# 5 special). The one in your hands is highlighted; empty slots are dim.
	for i in 5:
		var row := PanelContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		row.add_child(hb)
		var key := UI.label("", 18, Color(1.0, 0.85, 0.4))
		key.custom_minimum_size = Vector2(26, 0)
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var nm := UI.label("", 17)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var am := UI.label("", 17, Color(0.8, 0.8, 0.78))
		am.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hb.add_child(key)
		hb.add_child(nm)
		hb.add_child(am)
		wbox.add_child(row)
		_weapon_rows.append([row, key, nm, am])
	weapon_label = UI.label("", 18, Color(0.8, 0.78, 0.72))
	ammo_label = UI.label("", 44)
	items_label = UI.label("", 16, Color(0.8, 0.8, 0.75))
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

	# Stamina: a thin bar under the crosshair area, only shown when not full.
	stamina_bar = UI.bar(Color(0.85, 0.85, 0.75), 6.0)
	root.add_child(stamina_bar)
	stamina_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	stamina_bar.offset_left = -160
	stamina_bar.offset_right = 160
	stamina_bar.offset_top = -48
	stamina_bar.offset_bottom = -42

	# Boss health bar along the top.
	boss_box = VBoxContainer.new()
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(boss_box)
	boss_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	boss_box.offset_left = -380
	boss_box.offset_right = 380
	boss_box.offset_top = 70
	boss_box.offset_bottom = 120
	boss_label = UI.label("", 22, Color(0.55, 1.0, 0.85))
	boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_box.add_child(boss_label)
	boss_bar = UI.bar(Color(0.25, 0.85, 0.7), 12.0)
	boss_box.add_child(boss_bar)
	boss_box.visible = false

	# Escort chapter: the truck's armour.
	truck_box = VBoxContainer.new()
	truck_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(truck_box)
	truck_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	truck_box.offset_left = -220
	truck_box.offset_right = 220
	truck_box.offset_top = -120
	truck_box.offset_bottom = -80
	truck_label = UI.label("", 18, Color(1.0, 0.75, 0.35))
	truck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	truck_box.add_child(truck_label)
	truck_bar = UI.bar(Color(1.0, 0.6, 0.2), 10.0)
	truck_box.add_child(truck_bar)
	truck_box.visible = false

	drive_panel = PanelContainer.new()
	drive_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.02, 0.03, 0.05, 0.72)
	dsb.border_color = Color(0.3, 0.85, 1.0, 0.8)
	dsb.set_border_width_all(2)
	dsb.set_corner_radius_all(6)
	dsb.content_margin_left = 16
	dsb.content_margin_right = 16
	dsb.content_margin_top = 8
	dsb.content_margin_bottom = 8
	drive_panel.add_theme_stylebox_override("panel", dsb)
	root.add_child(drive_panel)
	drive_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	drive_panel.offset_left = -260
	drive_panel.offset_right = 260
	drive_panel.offset_top = -300
	drive_panel.offset_bottom = -130
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 4)
	drive_panel.add_child(dv)
	var top := HBoxContainer.new()
	dv.add_child(top)
	var dt := UI.label("DRIVING", 22, Color(0.4, 0.9, 1.0))
	top.add_child(dt)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	drive_speed = UI.label("0 km/h", 30, Color(1, 1, 1))
	top.add_child(drive_speed)
	dv.add_child(UI.label("ACROSS THE ROAD", 13, Color(0.7, 0.75, 0.8)))
	drive_lane = UI.bar(Color(0.4, 0.9, 1.0), 8.0)
	dv.add_child(drive_lane)
	dv.add_child(UI.label("ROUTE", 13, Color(0.7, 0.75, 0.8)))
	drive_route = UI.bar(Color(1.0, 0.75, 0.3), 8.0)
	dv.add_child(drive_route)
	drive_info = UI.label("", 15, Color(0.9, 0.9, 0.9))
	dv.add_child(drive_info)
	dv.add_child(UI.label("W gas   S brake/reverse   A / D steer   T camera   E hand back", 14, Color(0.75, 0.8, 0.85)))
	drive_panel.visible = false
	# The real instruments (scripts/ui/drive_dash.gd) replace the old panel.
	dash = DriveDash.new()
	dash.level = level
	dash.visible = false
	root.add_child(dash)
	dash_keys = UI.label("W gas   S brake / reverse   A / D steer   SPACE handbrake   T view   E hand back", 14, Color(0.8, 0.85, 0.9, 0.8))
	root.add_child(dash_keys)
	dash_keys.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	dash_keys.offset_left = -620
	dash_keys.offset_right = 620
	dash_keys.offset_top = -262
	dash_keys.offset_bottom = -240
	dash_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dash_keys.visible = false

	# Arcade kill combo, right of the crosshair.
	combo_label = UI.label("", 30, Color(1.0, 0.8, 0.3))
	root.add_child(combo_label)
	combo_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	combo_label.offset_left = 90
	combo_label.offset_right = 500
	combo_label.offset_top = -60
	combo_label.offset_bottom = -20

	_build_intro()
	root = main_root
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
	# Spoken too, if there's a recording (assets/voice, see tools/gen_voices.py).
	var spoken := Sfx.play_voice(speaker, text) if not (level and level.cinematic) else 0.0
	_line_t = maxf(7.0, spoken + 1.5)


## Closed caption for a survivor's spoken line (yours or a teammate's).
var _bark_label: Label
var _bark_t := 0.0


func show_bark(who: String, text: String) -> void:
	if _bark_label == null:
		_bark_label = UI.label("", 19, Color(0.95, 0.95, 0.85))
		hud_root.add_child(_bark_label)
		_bark_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_bark_label.offset_left = -500
		_bark_label.offset_right = 500
		_bark_label.offset_top = -232
		_bark_label.offset_bottom = -200
		_bark_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_bark_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		_bark_label.add_theme_constant_override("outline_size", 6)
	_bark_label.text = "%s:  %s" % [who, text]
	_bark_label.visible = true
	_bark_t = 3.5


func show_hit(headshot: bool) -> void:
	crosshair.show_hit(headshot)


## Blood thrown onto your visor (chainsword kills): a few dark red blots that
## run down a little and fade. strength 0..1.
func blood_splat(strength: float) -> void:
	var vs := get_viewport().get_visible_rect().size
	for i in int(2 + strength * 6):
		var blot := TextureRect.new()
		blot.texture = Mat.radial_texture(0.35)
		blot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		var sz := randf_range(60.0, 220.0) * (0.6 + strength)
		blot.size = Vector2(sz, sz * randf_range(0.7, 1.3))
		blot.position = Vector2(randf_range(0.0, vs.x - sz), randf_range(0.0, vs.y - sz))
		blot.modulate = Color(0.35, 0.0, 0.0, randf_range(0.55, 0.85))
		blot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud_root.add_child(blot)
		var tw := blot.create_tween()
		tw.tween_property(blot, "position:y", blot.position.y + randf_range(20.0, 80.0), 2.2)
		tw.parallel().tween_property(blot, "modulate:a", 0.0, 2.2).set_delay(0.6)
		tw.tween_callback(blot.queue_free)


## A kill: floating "+points" text and the combo counter.
func on_kill(points: int, headshot: bool, special: bool) -> void:
	_combo = _combo + 1 if _combo_t > 0.0 else 1
	_combo_t = 2.5
	var text := "+%d" % points
	if headshot:
		text = "HEADSHOT  " + text
	var color := Color(1.0, 0.35, 0.25) if headshot else (Color(0.4, 1.0, 0.85) if special else Color(0.95, 0.92, 0.8))
	var pop := UI.label(text, 22 if not special else 28, color)
	hud_root.add_child(pop)
	var vs := get_viewport().get_visible_rect().size
	pop.position = vs * 0.5 + Vector2(randf_range(40, 90), randf_range(-10, 20))
	var tween := pop.create_tween()
	tween.tween_property(pop, "position:y", pop.position.y - 70.0, 0.9).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(pop, "modulate:a", 0.0, 0.9).set_delay(0.3)
	tween.tween_callback(pop.queue_free)
	if _combo >= 3:
		var names := {3: "TRIPLE", 4: "QUAD", 5: "RAMPAGE", 8: "MASSACRE", 12: "UNSTOPPABLE"}
		var word := "x%d" % _combo
		for k in names:
			if _combo >= k:
				word = "x%d  %s" % [_combo, names[k]]
		combo_label.text = word
		combo_label.scale = Vector2(1.25, 1.25)
		combo_label.create_tween().tween_property(combo_label, "scale", Vector2.ONE, 0.2)
		if _combo in names:
			Sfx.play_ui("ding" if Sfx.streams.has("ding") else "pickup", -6.0, 0.0)


## Show a countdown (seconds), or hide it with -1.
func set_timer(seconds: float) -> void:
	_timer_left = seconds


func show_intro(ch: Dictionary, title_only: bool = false) -> void:
	intro.get_node("Box/Sub").text = ch["subtitle"].to_upper()
	intro.get_node("Box/Title").text = ch["title"].to_upper()
	var text: String = "" if title_only else String(ch.get("intro", ""))
	if text == "" and not title_only:
		var lines := []
		for l in ch.get("cutscene", []):
			lines.append(l[1])
		text = "\n".join(lines)
	intro.get_node("Box/Text").text = text
	intro.visible = true
	intro.modulate.a = 1.0
	_intro_t = 6.0


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	if _bark_label and _bark_t > 0.0:
		_bark_t -= delta
		if _bark_t <= 0.0:
			_bark_label.visible = false
	_combo_t -= delta
	combo_label.modulate.a = clampf(_combo_t / 0.6, 0.0, 1.0)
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

	var cine: bool = level != null and bool(level.cinematic)
	hud_root.visible = not cine
	if cine != _was_cine:
		_was_cine = cine
		# World-space tags (name tags over players and the like) go too.
		for n in get_tree().get_nodes_in_group("hide_in_cinematic"):
			if n is CanvasLayer:
				(n as CanvasLayer).visible = not cine
			elif n is GeometryInstance3D:
				(n as GeometryInstance3D).transparency = 1.0 if cine else 0.0
			elif n is CanvasItem:
				(n as CanvasItem).modulate.a = 0.0 if cine else 1.0
		if cine:
			dash_keys.visible = false
			center_label.modulate.a = 0.0
			_center_t = 0.0
	var p = level.local_player if level else null
	if p == null or not is_instance_valid(p):
		scope.visible = false
		return
	_update_local(p, delta)
	_update_team()
	_update_boss()
	_update_truck()


func _update_local(p, delta: float) -> void:
	var w: Dictionary = p._wstat(p.weapon_id)
	var order: Array = p.SLOT_ORDER
	for r in order.size():
		var i: int = order[r]
		var row: Array = _weapon_rows[r]
		var id: String = p.slots[i]
		var held: bool = i == p.slot
		(row[1] as Label).text = str(p.SLOT_KEY[i])
		(row[2] as Label).text = Catalog.item_name(id).to_upper() if id != "" else ("- empty -" if i != 2 else "- special -")
		var am := ""
		if id != "" and p.ammo.has(id):
			var a: Array = p.ammo[id]
			var k := String(Catalog.weapon(id).get("kind", "gun"))
			if k in ["gun", "charge", "rocket", "sawgun"]:
				am = "%d/%s" % [int(a[0]), "∞" if a[1] < 0 else str(int(a[1]))]
			elif k in ["melee", "chainsword", "arcblade"]:
				am = "MELEE"
		(row[3] as Label).text = am
		(row[0] as Control).modulate = Color(1, 1, 1, 1.0) if held else Color(1, 1, 1, 0.55 if id != "" else 0.25)
		(row[0] as Control).self_modulate = Color(1.0, 0.8, 0.3, 0.9) if held else Color(1, 1, 1, 0.35)
	weapon_label.text = ("[B] BARRICADE KITS x%d" % p.barricade_kits) if p.barricade_kits > 0 else ""
	if p.ammo.has(p.weapon_id):
		var a: Array = p.ammo[p.weapon_id]
		match String(w.get("kind", "gun")):
			"melee", "arcblade":
				ammo_label.text = "MELEE" if w.get("kind") == "melee" else "RIGHT CLICK: SLASH-WAVE"
			"gun", "charge", "rocket", "sawgun":
				ammo_label.text = "%d  /  %s" % [int(a[0]), "∞" if a[1] < 0 else str(int(a[1]))]
				if p.reload_left > 0.0:
					ammo_label.text = "RELOADING"
				if w.get("launcher", false):
					ammo_label.text += "   [N] 40mm x%d" % int(p.gl_ammo)
			"chainsword":
				ammo_label.text = "∞"
			"flame" when int(w["slot"]) != 2:
				ammo_label.text = "%d%%  /  %d" % [int(ceilf(float(a[0]))), int(a[1])]
				if p.reload_left > 0.0:
					ammo_label.text = "REFUELLING"
			"launcher":
				ammo_label.text = "%d SHELLS   SAW %d%%" % [int(a[0]), int(a[1])]
			"sword":
				ammo_label.text = "%d SWINGS" % int(a[0])
			_:
				ammo_label.text = "%d%%" % int(ceilf(float(a[0])))
	var dark: bool = p.scoped
	scope.visible = dark and not p.dead
	if dark:
		var vs := get_viewport().get_visible_rect().size
		(scope.material as ShaderMaterial).set_shader_parameter("screen", vs)
		(scope.material as ShaderMaterial).set_shader_parameter("kind", p.scope_kind)
	scare_rect.color.a = clampf(p.scare_flash, 0.0, 1.0) * 0.45
	stamina_bar.visible = p.stamina < 99.0 and not p.dead
	stamina_bar.value = p.stamina
	# Colour tells you where you are: white = fine, amber = a slide or dive
	# from now will leave you short, flashing red = exhausted (winded, slower).
	var sfill: StyleBoxFlat = stamina_bar.get_theme_stylebox("fill")
	var low: bool = p.stamina < p._slide_cost() + 6.0
	if p.exhausted:
		sfill.bg_color = Color(0.9, 0.2, 0.15).lerp(Color(1.0, 0.6, 0.5), 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012))
	elif p.adrenaline > 0.0:
		sfill.bg_color = Color(1.0, 0.85, 0.3)
	elif low:
		sfill.bg_color = Color(1.0, 0.6, 0.15)
	else:
		sfill.bg_color = Color(0.85, 0.85, 0.75)
	stamina_bar.tooltip_text = ""
	if _exhaust_label == null:
		_exhaust_label = UI.label("EXHAUSTED", 13, Color(1.0, 0.45, 0.35))
		hud_root.add_child(_exhaust_label) # inside hud_root: gone in cutscenes
		_exhaust_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_exhaust_label.offset_left = -60
		_exhaust_label.offset_right = 60
		_exhaust_label.offset_top = -66
		_exhaust_label.offset_bottom = -50
		_exhaust_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_exhaust_label.visible = p.exhausted and not p.dead
	# Class ability readout above the stamina bar.
	# Class ability: a recharge bar that fills up; full = ready (it pulses).
	var ci: Dictionary = p.ability_info()
	if _ability_label == null:
		_ability_bar = UI.bar(ci["color"], 14.0)
		hud_root.add_child(_ability_bar)
		_ability_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_ability_bar.offset_left = -130
		_ability_bar.offset_right = 130
		_ability_bar.offset_top = -100
		_ability_bar.offset_bottom = -86
		_ability_label = UI.label("", 16, Color.WHITE)
		hud_root.add_child(_ability_label)
		_ability_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_ability_label.offset_left = -200
		_ability_label.offset_right = 200
		_ability_label.offset_top = -124
		_ability_label.offset_bottom = -102
		_ability_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var key := Game.bind_label("ability")
	var full := float(ci["cooldown"]) * (0.5 if p.perks.has("overdrive") else 1.0)
	_ability_bar.value = 100.0 * (1.0 - clampf(p.ability_cd / maxf(full, 0.01), 0.0, 1.0))
	var afill: StyleBoxFlat = _ability_bar.get_theme_stylebox("fill")
	if p.ability_cd > 0.0:
		_ability_label.text = "%s  -  %ds" % [String(ci["ability"]).to_upper(), ceili(p.ability_cd)]
		_ability_label.modulate = Color(0.75, 0.75, 0.75)
		afill.bg_color = (ci["color"] as Color).darkened(0.45)
	else:
		_ability_label.text = "[%s]  %s  READY" % [key, String(ci["ability"]).to_upper()]
		_ability_label.modulate = ci["color"]
		afill.bg_color = (ci["color"] as Color).lerp(Color.WHITE, 0.25 + 0.25 * sin(Time.get_ticks_msec() * 0.008))
	if p.cloaked:
		_ability_label.text = "CLOAKED - %ds" % ceili(p._cloak_t)
	_ability_label.visible = not p.dead
	_ability_bar.visible = not p.dead
	if p._slide_chain >= 2 and p.sliding: # how deep the slide chain is
		stamina_bar.modulate = Color(1.0, 1.0 - 0.12 * p._slide_chain, 1.0 - 0.12 * p._slide_chain)
	else:
		stamina_bar.modulate = Color.WHITE
	var lo: Dictionary = Game.loadout
	# Kit: short, and only what you actually have.
	var parts := []
	if int(lo["medkit"]) > 0:
		parts.append("H  MEDKIT")
	if int(lo["pills"]) > 0:
		parts.append("Q  STIM")
	if int(lo["grenade"]) > 0:
		parts.append("X  FRAG x%d" % int(lo["grenade"]))
	if int(lo["molotov"]) > 0:
		parts.append("%s  FIREBOMB" % Game.bind_label("throw_molotov"))
	items_label.text = "     ".join(parts)

	var ads: float = p.view_model.ads_amount() if p.view_model else 0.0
	# A fitted red dot / holo: aimed in, its reticle replaces the crosshair.
	var opt: String = String(p.view_model.optic_kind) if p.view_model else ""
	# (Red dot / holo now show the full sight picture through the scope
	# overlay like the ACOG; the crosshair's reticle drawing stays unused.)
	var dot_on: bool = opt != "" and false
	crosshair.reticle = opt if dot_on else ""
	crosshair.reticle_a = clampf((ads - 0.75) / 0.2, 0.0, 1.0)
	if p.view_model:
		p.view_model.show_optic_reticle(not dot_on)
	crosshair.visible = not p.dead and not menu.visible and (ads < 0.5 or dot_on) and not p.piloting # pilots get the helmet display's reticle
	crosshair.spread = clampf(p.move_speed / 6.0, 0.0, 1.0) * (1.0 - ads)
	prompt_label.text = p.interact_prompt if not p.dead else ""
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
		var you := "  (you)" if p == level.local_player else ""
		r["name"].text = "%s%s%s   %d" % [p.display_name, you, status, ceili(maxf(hp, 0.0))]
		r["bar"].value = hp
		var fill: StyleBoxFlat = r["bar"].get_theme_stylebox("fill")
		fill.bg_color = color
	for id in _team_rows.keys():
		if not seen.has(id):
			_team_rows[id]["row"].queue_free()
			_team_rows.erase(id)


func set_driving(on: bool) -> void:
	_driving = on
	drive_panel.visible = false
	dash.visible = on
	if on:
		key_hint("W gas   S brake / reverse   A / D steer   SPACE handbrake   T view   E hand back", 12.0)
	else:
		key_hint("", 0.0)


var _enemy_card: PanelContainer
var _enemy_tw: Tween
## "NEW INFECTED" card on the right: how to fight one you just met.
func enemy_tip(title: String, text: String) -> void:
	if _enemy_card == null:
		_enemy_card = PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.02, 0.02, 0.85)
		sb.border_color = Color(1.0, 0.35, 0.25, 0.9)
		sb.border_width_left = 3
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		_enemy_card.add_theme_stylebox_override("panel", sb)
		_enemy_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		_enemy_card.offset_left = -430
		_enemy_card.offset_right = -24
		_enemy_card.offset_top = -170
		_enemy_card.offset_bottom = -80
		hud_root.add_child(_enemy_card)
		var box := VBoxContainer.new()
		box.name = "Box"
		_enemy_card.add_child(box)
		var h := UI.label("", 15, Color(1.0, 0.45, 0.35))
		h.name = "Head"
		box.add_child(h)
		var b := UI.label("", 16, Color(0.95, 0.92, 0.9))
		b.name = "Body"
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(380, 0)
		box.add_child(b)
	(_enemy_card.get_node("Box/Head") as Label).text = "NEW INFECTED  -  " + title
	(_enemy_card.get_node("Box/Body") as Label).text = text
	Sfx.play_ui("beacon", -10.0)
	if _enemy_tw:
		_enemy_tw.kill()
	_enemy_card.modulate.a = 0.0
	_enemy_card.visible = true
	_enemy_tw = create_tween()
	_enemy_tw.tween_property(_enemy_card, "modulate:a", 1.0, 0.3)
	_enemy_tw.tween_interval(7.0)
	_enemy_tw.tween_property(_enemy_card, "modulate:a", 0.0, 0.6)


var _hint_id := 0
## A strip of control hints near the bottom of the screen for `seconds`
## (empty text hides it). Hidden in cutscenes with the rest of the HUD.
func key_hint(text: String, seconds: float) -> void:
	_hint_id += 1
	var my := _hint_id
	dash_keys.text = text
	dash_keys.visible = text != ""
	if text != "" and seconds > 0.0:
		get_tree().create_timer(seconds).timeout.connect(func():
			if my == _hint_id:
				dash_keys.visible = false)


func _update_truck() -> void:
	var t = level.truck if level else null
	truck_box.visible = t != null and is_instance_valid(t)
	if not truck_box.visible:
		drive_panel.visible = false
		return
	drive_panel.visible = false
	dash.visible = _driving
	if _driving and drive_panel.visible:
		drive_speed.text = "%d km/h" % int(round(float(t.shown_speed) * 3.6))
		var lim: float = maxf(float(t.lat_limit), 1.0)
		drive_lane.value = (float(t.lat) / lim * 0.5 + 0.5) * 100.0
		drive_route.value = clampf(float(t.dist) / maxf(float(t.end_dist), 1.0), 0.0, 1.0) * 100.0
		var left_m: float = maxf(float(t.end_dist) - float(t.dist), 0.0)
		drive_info.text = "%s to go   -   ROOK IS ON THE GUN" % ("%.1f km" % (left_m / 1000.0) if left_m >= 1000.0 else "%d m" % int(left_m))
	truck_bar.value = t.hp_frac() * 100.0
	var status := ""
	match t.state:
		Truck.State.PARKED, Truck.State.WAITING:
			status = "  -  WAITING: GET ON BOARD"
		Truck.State.BLOCKED:
			status = "  -  ROAD BLOCKED"
		Truck.State.ARRIVED:
			status = "  -  ARRIVED"
		Truck.State.DESTROYED:
			status = "  -  DESTROYED"
	truck_label.text = ("ROOK'S WAR RIG" if level.chapter.get("truck", {}).get("chase", false) else ("ROOK'S TRUCK" if t.vehicle == "carrier" else String(t.veh["name"]))) + status


func _update_boss() -> void:
	var boss = null
	for b in get_tree().get_nodes_in_group("bosses"):
		if not b.is_dead():
			boss = b
			break
	boss_box.visible = boss != null
	if boss:
		boss_label.text = String(Catalog.ENEMIES[boss.zombie_type]["name"]).to_upper()
		boss_bar.value = boss.hp_frac * 100.0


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
	var settings_panel := SettingsPanel.new()
	settings_panel.visible = false
	box.add_child(UI.button("Settings & Graphics", func(): settings_panel.visible = true))
	menu.add_child(settings_panel)
	box.add_child(UI.button("Quit to main menu", func(): Game.quit_to_menu()))
	menu.visible = false


func _unhandled_input(event: InputEvent) -> void:
	# Clicking the window grabs the mouse again (e.g. after alt-tab).
	if event is InputEventMouseButton and event.pressed and not menu.visible and not (garage and garage.visible) and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Rook's garage: pick the ride for the run. Browsing swaps the parked
## vehicle so you can walk round it; TAKE IT tells the host.
func open_garage(current: String, on_pick: Callable) -> void:
	_garage_cb = on_pick
	if garage == null:
		_build_garage()
	garage.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var p = level.local_player if level else null
	if p and is_instance_valid(p):
		p.input_enabled = false
	_garage_show(current)


func _build_garage() -> void:
	garage = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.01, 0.015, 0.03, 0.88)
	sb.border_color = Color(1.0, 0.6, 0.25, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(18)
	garage.add_theme_stylebox_override("panel", sb)
	root.add_child(garage)
	garage.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	garage.offset_left = -560
	garage.offset_right = -30
	garage.offset_top = -270
	garage.offset_bottom = 270
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	garage.add_child(v)
	v.add_child(UI.label("ROOK'S GARAGE", 30, Color(1.0, 0.75, 0.4)))
	v.add_child(UI.label("\"Pick your ride. I'll keep the rest running.\"", 15, Color(0.8, 0.8, 0.85)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	v.add_child(row)
	for id in Vehicles.ORDER:
		var b := UI.button(String(Vehicles.VEHICLES[id]["name"]).replace("THE ", "").replace("ROOK'S ", ""), func(): _garage_show(id), 96)
		b.add_theme_font_size_override("font_size", 13)
		b.custom_minimum_size = Vector2(96, 40)
		row.add_child(b)
	_garage_labels["name"] = UI.label("", 26, Color(1, 1, 1))
	v.add_child(_garage_labels["name"])
	_garage_labels["kind"] = UI.label("", 15, Color(1.0, 0.75, 0.4))
	v.add_child(_garage_labels["kind"])
	_garage_labels["desc"] = UI.label("", 15, Color(0.85, 0.88, 0.92))
	(_garage_labels["desc"] as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(_garage_labels["desc"] as Label).custom_minimum_size = Vector2(480, 44)
	v.add_child(_garage_labels["desc"])
	for st in [["top", "TOP SPEED"], ["accel", "ACCELERATION"], ["grip", "GRIP"], ["drift", "DRIFT"], ["hp", "ARMOUR"]]:
		var h := HBoxContainer.new()
		var l := UI.label(String(st[1]), 14, Color(0.7, 0.75, 0.8))
		l.custom_minimum_size = Vector2(140, 22)
		h.add_child(l)
		var bar := UI.bar(Color(1.0, 0.65, 0.3), 10.0)
		bar.custom_minimum_size = Vector2(330, 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(bar)
		v.add_child(h)
		_garage_labels[st[0]] = bar
	_garage_labels["seats"] = UI.label("", 14, Color(0.7, 0.75, 0.8))
	v.add_child(_garage_labels["seats"])
	v.add_child(UI.button("TAKE IT", func(): _garage_take(), 200))


func _garage_show(id: String) -> void:
	_garage_pick = id
	var veh: Dictionary = Vehicles.get_vehicle(id)
	(_garage_labels["name"] as Label).text = String(veh["name"])
	(_garage_labels["kind"] as Label).text = String(veh["kind"]).to_upper()
	(_garage_labels["desc"] as Label).text = String(veh["desc"])
	(_garage_labels["top"] as ProgressBar).value = float(veh["top"]) / 30.0 * 100.0
	(_garage_labels["accel"] as ProgressBar).value = float(veh["accel"]) / 8.0 * 100.0
	(_garage_labels["grip"] as ProgressBar).value = float(veh["grip"]) / 8.5 * 100.0
	(_garage_labels["drift"] as ProgressBar).value = (1.0 - float(veh["hb_grip"]) / 2.8) * 100.0 + 8.0
	(_garage_labels["hp"] as ProgressBar).value = float(veh["hp"]) / 500.0 * 100.0
	var seats: Array = veh["seats"]
	(_garage_labels["seats"] as Label).text = "CREW: a walled troop bay for the whole squad" if seats.is_empty() else "CREW: driver + %d seats (everyone can shoot)" % seats.size()
	if level and level.truck and is_instance_valid(level.truck):
		level.truck.set_vehicle(id) # preview it where it's parked


func _garage_take() -> void:
	garage.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var p = level.local_player if level else null
	if p and is_instance_valid(p):
		p.input_enabled = true
	if _garage_cb.is_valid():
		_garage_cb.call(_garage_pick)


func toggle_menu() -> void:
	menu.visible = not menu.visible
	var p = level.local_player if level else null
	if p and is_instance_valid(p):
		p.input_enabled = not menu.visible
	if not Net.is_online:
		get_tree().paused = menu.visible # solo only; you can't pause co-op
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu.visible else Input.MOUSE_MODE_CAPTURED
