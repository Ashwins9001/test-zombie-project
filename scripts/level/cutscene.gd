extends CanvasLayer
## In-engine cutscenes: the camera glides between "shots" while black
## letterbox bars, subtitles and an optional title card play on top.
##
## While a cutscene runs, level.cinematic is true: players can't move or shoot
## and enemies freeze (so nobody gets hurt during it). Every peer plays the
## same cutscene at the same time; in single player you can skip with Space.
##
## A shot is a Dictionary:
##   {"from": Vector3, "to": Vector3,            # camera start / end position
##    "look": Vector3, "look_to": Vector3,       # point it looks at (start / end)
##    "time": float}                             # seconds
##
## Usage:  cutscene.play(shots, lines, "Chapter 1", "Lights Out", on_done)

const UI = preload("res://scripts/ui/ui_theme.gd")

signal finished

var level = null
var camera: Camera3D
var _top: ColorRect
var _bottom: ColorRect
var _speaker: Label
var _text: Label
var _title: Label
var _subtitle: Label
var _hint: Label
var _shots: Array = []
var _lines: Array = []
var _shot_i := 0
var _shot_t := 0.0
var _line_i := -1
var _line_t := 0.0
var _line_len := 3.0
var _total := 0.0
var _elapsed := 0.0
var _title_t := 0.0
var _running := false
var _on_done: Callable


func _ready() -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.get_theme()
	add_child(root)
	_top = ColorRect.new()
	_top.color = Color.BLACK
	_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	root.add_child(_top)
	_bottom = ColorRect.new()
	_bottom.color = Color.BLACK
	_bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	root.add_child(_bottom)

	_speaker = UI.label("", 20, Color(0.45, 0.95, 0.8))
	_speaker.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_speaker.offset_left = -600
	_speaker.offset_right = 600
	_speaker.offset_top = -118
	_speaker.offset_bottom = -92
	_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_speaker)
	_text = UI.label("", 26, Color(0.95, 0.93, 0.88))
	_text.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_text.offset_left = -640
	_text.offset_right = 640
	_text.offset_top = -92
	_text.offset_bottom = -20
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_text)

	_subtitle = UI.label("", 26, Color(0.75, 0.72, 0.65))
	_subtitle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_subtitle.offset_left = -600
	_subtitle.offset_right = 600
	_subtitle.offset_top = -90
	_subtitle.offset_bottom = -50
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_subtitle)
	_title = UI.label("", 72, Color(0.95, 0.92, 0.85))
	_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_title.offset_left = -700
	_title.offset_right = 700
	_title.offset_top = -50
	_title.offset_bottom = 50
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_title)

	_hint = UI.label("", 16, Color(0.6, 0.6, 0.6))
	_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_hint.offset_left = -360
	_hint.offset_right = -24
	_hint.offset_top = 16
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(_hint)

	camera = Camera3D.new()
	camera.fov = 60.0
	camera.far = 400.0
	visible = false


func _exit_tree() -> void:
	if camera and camera.get_parent() == null:
		camera.free() # never used (no cutscene played): it isn't in the tree, so free it ourselves


func is_running() -> bool:
	return _running


func play(shots: Array, lines: Array, subtitle: String, title: String, on_done: Callable = Callable()) -> void:
	_shots = shots
	_lines = lines
	_on_done = on_done
	_shot_i = 0
	_shot_t = 0.0
	_line_i = -1
	_line_t = 0.0
	_elapsed = 0.0
	_total = 0.0
	for s in shots:
		_total += float(s["time"])
	_line_len = _total / maxf(1.0, lines.size()) if not lines.is_empty() else 0.0
	_title.text = title
	_subtitle.text = subtitle
	_title_t = 4.0 if title != "" else 0.0
	_speaker.text = ""
	_text.text = ""
	_hint.text = "SPACE to skip" if Net.players.size() <= 1 else ""
	if camera.get_parent() == null:
		level.add_child(camera)
	camera.current = true
	_running = true
	visible = true
	level.cinematic = true
	_apply_shot(0.0)


func stop() -> void:
	if not _running:
		return
	_running = false
	visible = false
	level.cinematic = false
	camera.current = false
	if level.local_player and is_instance_valid(level.local_player) and level.local_player.camera:
		level.local_player.camera.current = true
	finished.emit()
	if _on_done.is_valid():
		_on_done.call()


func _unhandled_input(event: InputEvent) -> void:
	if not _running or Net.players.size() > 1:
		return
	if event is InputEventKey and event.pressed and (event.keycode == KEY_SPACE or event.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		stop()


func _process(delta: float) -> void:
	if not _running:
		return
	_elapsed += delta
	# Letterbox bars slide in, then out at the end.
	var bar := 90.0 * clampf(minf(_elapsed, _total - _elapsed) / 0.6, 0.0, 1.0)
	_top.offset_bottom = bar
	_bottom.offset_top = -bar
	# Title card fades.
	_title_t -= delta
	var ta := clampf(minf(_title_t, 4.0 - _title_t) / 0.8, 0.0, 1.0)
	_title.modulate.a = ta
	_subtitle.modulate.a = ta
	# Subtitles.
	if not _lines.is_empty():
		var idx := mini(int(_elapsed / _line_len), _lines.size() - 1)
		if idx != _line_i:
			_line_i = idx
			_speaker.text = String(_lines[idx][0])
			_text.text = String(_lines[idx][1])
			Sfx.play_ui("radio", -12.0)
	# Camera.
	_shot_t += delta
	while _shot_i < _shots.size() and _shot_t > float(_shots[_shot_i]["time"]):
		_shot_t -= float(_shots[_shot_i]["time"])
		_shot_i += 1
	if _shot_i >= _shots.size():
		stop()
		return
	_apply_shot(_shot_t)


func _apply_shot(t: float) -> void:
	var s: Dictionary = _shots[_shot_i]
	var k := clampf(t / float(s["time"]), 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k) # ease in/out
	var pos: Vector3 = (s["from"] as Vector3).lerp(s.get("to", s["from"]), k)
	var look: Vector3 = (s["look"] as Vector3).lerp(s.get("look_to", s["look"]), k)
	camera.global_position = pos
	if pos.distance_to(look) > 0.01:
		camera.look_at(look, Vector3.UP)
	# Small handheld sway so it doesn't feel robotic.
	var w := Time.get_ticks_msec() * 0.001
	camera.rotation.z = sin(w * 0.7) * 0.01
	camera.rotation.x += sin(w * 1.1) * 0.004
