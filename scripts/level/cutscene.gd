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
##
## Voiceovers: if a line has a recording (assets/voice, made by
## tools/gen_voices.py) it is played, and the line stays up for as long as it
## takes to say. If the voices run longer than the camera shots, every shot is
## stretched by the same factor so the pictures and words end together.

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
var no_skip := false # story transitions (chapter endings) play in full; set before play()
var _lines: Array = []
var _shot_i := 0
var _shot_t := 0.0
var _line_i := -1
var _line_t := 0.0
var _line_len := 3.0
var _line_starts: Array = [] # when each line begins (seconds into the cutscene)
var _total := 0.0
var _elapsed := 0.0
var _title_t := 0.0
var _running := false
var _on_done: Callable
var root: Control


func _ready() -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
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
	camera.far = 9000.0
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
	# Voice timing.
	var lead := 1.2 if title != "" else 0.3
	var durations: Array = []
	var voiced := 0.0
	for l in lines:
		var st: AudioStream = Sfx.voice_stream(String(l[0]), String(l[1]))
		var d := st.get_length() + 0.7 if st else 0.0
		durations.append(d)
		voiced += d
	_line_starts.clear()
	if voiced > 0.0:
		for i in durations.size():
			if float(durations[i]) <= 0.0:
				durations[i] = 3.5
		var need := lead + 0.8
		for d in durations:
			need += float(d)
		if need > _total:
			var k := need / _total
			_shots = []
			for sh in shots:
				var c: Dictionary = sh.duplicate()
				c["time"] = float(sh["time"]) * k
				_shots.append(c)
			_total = need
		var t := lead
		for d in durations:
			_line_starts.append(t)
			t += float(d)
	_title.text = title
	_subtitle.text = subtitle
	_title_t = 4.0 if title != "" else 0.0
	_speaker.text = ""
	_text.text = ""
	_hint.text = "SPACE to skip" if Net.players.size() <= 1 and not no_skip else ""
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
	no_skip = false
	visible = false
	level.cinematic = false
	Sfx.stop_voice()
	camera.current = false
	if level.local_player and is_instance_valid(level.local_player) and level.local_player.camera:
		level.local_player.camera.current = true
	finished.emit()
	if _on_done.is_valid():
		_on_done.call()


func _unhandled_input(event: InputEvent) -> void:
	if not _running or Net.players.size() > 1 or no_skip:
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
		if not _line_starts.is_empty():
			idx = -1
			for i in _line_starts.size():
				if _elapsed >= float(_line_starts[i]):
					idx = i
		if idx != _line_i and idx >= 0:
			_line_i = idx
			_speaker.text = String(_lines[idx][0])
			_text.text = String(_lines[idx][1])
			Sfx.play_ui("radio", -12.0)
			Sfx.play_voice(String(_lines[idx][0]), String(_lines[idx][1]))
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


## A boss warning title card: a hard cut to black with stark white type, a
## hazard band and a contact number, held for a beat before the boss reveal
## shot fades in underneath. The big name is split so the last word is set
## huge and the rest small above it (THE / BEHEMOTH).
func warning_card(boss_name: String, contact: int) -> void:
	var card := ColorRect.new()
	card.color = Color(0.01, 0.01, 0.012)
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(card)
	var words := boss_name.to_upper().split(" ")
	var big := words[words.size() - 1]
	var small := " ".join(words.slice(0, words.size() - 1))
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	box.offset_left = 120
	box.offset_top = -170
	box.offset_bottom = 170
	box.offset_right = 1200
	box.add_theme_constant_override("separation", -8)
	card.add_child(box)
	box.add_child(UI.label("CONTACT %02d  //  BLOOM PATTERN CONFIRMED" % contact, 22, Color(0.95, 0.35, 0.15)))
	if small != "":
		box.add_child(UI.label(small, 54, Color(0.96, 0.95, 0.92)))
	var title := UI.label(big, 150, Color(0.98, 0.97, 0.94))
	box.add_child(title)
	var rule := ColorRect.new()
	rule.color = Color(0.96, 0.95, 0.92)
	rule.custom_minimum_size = Vector2(900, 3)
	box.add_child(rule)
	box.add_child(UI.label("ALL UNITS: DO NOT ENGAGE ALONE", 22, Color(0.7, 0.7, 0.68)))
	# Hazard band along the bottom: WARNING repeated, alternating colour.
	var band := Label.new()
	band.text = "  WARNING  ///  ".repeat(12)
	band.add_theme_font_size_override("font_size", 30)
	band.add_theme_color_override("font_color", Color(0.02, 0.02, 0.02))
	var bg := ColorRect.new()
	bg.color = Color(0.95, 0.35, 0.12)
	bg.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bg.offset_top = -140
	bg.offset_bottom = -96
	bg.clip_contents = true
	card.add_child(bg)
	bg.add_child(band)
	Sfx.play_ui("blink", 2.0, 0.0)
	var tw := card.create_tween()
	tw.tween_property(band, "position:x", -400.0, 2.0)
	tw.parallel().tween_interval(1.7)
	tw.tween_property(card, "modulate:a", 0.0, 0.35)
	tw.tween_callback(card.queue_free)
