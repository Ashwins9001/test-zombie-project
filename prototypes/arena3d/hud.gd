extends CanvasLayer
## On-screen UI: health bar, ammo, wave/score, crosshair + hit marker, red damage
## flash, big wave messages, and the pause / game-over screens.

const CrosshairScript = preload("res://prototypes/arena3d/crosshair.gd")

var health_bar: ProgressBar
var health_label: Label
var weapon_label: Label
var stats_label: Label
var message_label: Label
var hint_label: Label
var help_label: Label
var damage_rect: ColorRect
var overlay: ColorRect
var overlay_label: Label
var crosshair: Control
var message_time := 0.0
var damage_alpha := 0.0
var low_health := false


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS

	damage_rect = ColorRect.new()
	damage_rect.color = Color(0.8, 0.0, 0.0, 0.0)
	damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(damage_rect)
	damage_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	crosshair = CrosshairScript.new()
	add_child(crosshair)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	health_bar = ProgressBar.new()
	health_bar.show_percentage = false
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.85, 0.15, 0.15)
	health_bar.add_theme_stylebox_override("background", bg)
	health_bar.add_theme_stylebox_override("fill", fill)
	add_child(health_bar)
	health_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	health_bar.offset_left = 24
	health_bar.offset_right = 324
	health_bar.offset_top = -70
	health_bar.offset_bottom = -40

	health_label = _make_label(18)
	health_bar.add_child(health_label)
	health_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	weapon_label = _make_label(22)
	add_child(weapon_label)
	weapon_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	weapon_label.offset_left = 24
	weapon_label.offset_right = -24
	weapon_label.offset_top = -80
	weapon_label.offset_bottom = -36
	weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	stats_label = _make_label(22)
	add_child(stats_label)
	stats_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	stats_label.offset_left = 24
	stats_label.offset_right = -24
	stats_label.offset_top = 16
	stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	message_label = _make_label(48)
	add_child(message_label)
	message_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	message_label.offset_top = 130
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))

	hint_label = _make_label(26)
	add_child(hint_label)
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.offset_left = -300
	hint_label.offset_right = 300
	hint_label.offset_top = -200
	hint_label.offset_bottom = -160
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.text = "Click to capture the mouse"
	hint_label.visible = false

	help_label = _make_label(15)
	add_child(help_label)
	help_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	help_label.offset_left = 24
	help_label.offset_top = 16
	help_label.modulate.a = 0.7
	help_label.text = "WASD move   Shift sprint   Space jump\nMouse look   Left-click shoot   R reload\n1-3 / Q / wheel switch weapon   Esc pause"

	overlay = ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.7)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.visible = false
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	overlay_label = _make_label(34)
	overlay.add_child(overlay_label)
	overlay_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _make_label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _process(delta: float) -> void:
	message_time -= delta
	message_label.modulate.a = clampf(message_time, 0.0, 1.0)
	damage_alpha = move_toward(damage_alpha, 0.0, delta * 1.5)
	# A faint pulsing red tint while health is low.
	var low := 0.0
	if low_health:
		low = 0.12 + sin(Time.get_ticks_msec() / 250.0) * 0.05
	damage_rect.color.a = maxf(damage_alpha, low)


func update_stats(health: float, max_health: float, weapon_text: String, wave: int,
		score: int, kills: int, high_score: int, remaining: int) -> void:
	health_bar.max_value = max_health
	health_bar.value = health
	health_label.text = "HP  %d / %d" % [ceili(health), int(max_health)]
	low_health = health > 0.0 and health < max_health * 0.3
	weapon_label.text = weapon_text
	stats_label.text = "Wave %d\nScore %d\nKills %d\nZombies left %d\nBest %d" % [
		wave, score, kills, remaining, high_score]


func show_message(text: String, duration: float = 2.0) -> void:
	message_label.text = text
	message_time = duration


func flash_damage() -> void:
	damage_alpha = 0.45


func show_hit(headshot: bool, killed: bool) -> void:
	crosshair.show_hit(headshot, killed)


func set_capture_hint(should_show: bool) -> void:
	hint_label.visible = should_show


func set_paused(paused: bool) -> void:
	overlay.visible = paused
	crosshair.visible = not paused
	overlay_label.text = "PAUSED\n\nPress Esc to resume"


func show_game_over(score: int, wave: int, kills: int, best: int, new_best: bool) -> void:
	overlay.visible = true
	crosshair.visible = false
	hint_label.visible = false
	var best_line := "NEW HIGH SCORE!" if new_best else "Best: %d" % best
	overlay_label.text = "YOU DIED\n\nScore: %d\nSurvived to wave %d  ·  %d kills\n%s\n\nPress Enter or R to play again" % [
		score, wave, kills, best_line]
