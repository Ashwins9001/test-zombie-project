extends CanvasLayer
## On-screen UI: health bar, ammo, wave/score, big messages, pause and game-over screens.

const CrosshairScript = preload("res://prototypes/topdown/crosshair.gd")

var health_bar: ProgressBar
var health_label: Label
var weapon_label: Label
var stats_label: Label
var message_label: Label
var help_label: Label
var overlay: ColorRect
var overlay_label: Label
var crosshair: Node2D
var message_time := 0.0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS

	health_bar = ProgressBar.new()
	health_bar.position = Vector2(20, 20)
	health_bar.size = Vector2(280, 28)
	health_bar.show_percentage = false
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.85, 0.15, 0.15)
	health_bar.add_theme_stylebox_override("background", bg)
	health_bar.add_theme_stylebox_override("fill", fill)
	add_child(health_bar)

	health_label = _make_label(18)
	health_bar.add_child(health_label)
	health_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	health_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	weapon_label = _make_label(20)
	weapon_label.position = Vector2(20, 56)
	add_child(weapon_label)

	stats_label = _make_label(22)
	add_child(stats_label)
	stats_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	stats_label.offset_left = 20
	stats_label.offset_right = -20
	stats_label.offset_top = 16
	stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	message_label = _make_label(46)
	add_child(message_label)
	message_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	message_label.offset_top = 120
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))

	help_label = _make_label(15)
	add_child(help_label)
	help_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	help_label.offset_left = 20
	help_label.offset_top = -34
	help_label.offset_bottom = -10
	help_label.modulate.a = 0.7
	help_label.text = "WASD move  |  Mouse aim, Left-click shoot  |  R reload  |  1-3 / Q / wheel switch weapon  |  Esc pause"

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

	crosshair = CrosshairScript.new()
	add_child(crosshair)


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


func update_stats(health: float, max_health: float, weapon_text: String, wave: int,
		score: int, kills: int, high_score: int, remaining: int) -> void:
	health_bar.max_value = max_health
	health_bar.value = health
	health_label.text = "HP  %d / %d" % [ceili(health), int(max_health)]
	weapon_label.text = weapon_text
	stats_label.text = "Wave %d\nScore %d\nKills %d\nZombies left %d\nBest %d" % [
		wave, score, kills, remaining, high_score]


func show_message(text: String, duration: float = 2.0) -> void:
	message_label.text = text
	message_time = duration


func set_paused(paused: bool) -> void:
	overlay.visible = paused
	crosshair.visible = not paused
	overlay_label.text = "PAUSED\n\nPress Esc to resume"


func show_game_over(score: int, wave: int, kills: int, best: int, new_best: bool) -> void:
	overlay.visible = true
	crosshair.visible = false
	var best_line := "NEW HIGH SCORE!" if new_best else "Best: %d" % best
	overlay_label.text = "YOU DIED\n\nScore: %d\nReached wave %d  ·  %d kills\n%s\n\nPress Enter or R to play again" % [
		score, wave, kills, best_line]
