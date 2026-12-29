extends ColorRect
## Full-screen settings overlay used by both the main menu and the in-game
## pause menu: display, graphics quality toggles, field of view, mouse and
## audio. Every change is applied immediately and saved to disk.
##
## Graphics options and what they cost (biggest first):
##   Render scale   - renders the 3D view at a lower resolution and upscales
##                    it (AMD FSR). The single biggest speed-up.
##   Volumetric fog - the light shafts through fog. Pretty, quite expensive.
##   Shadows        - shadows from street lamps and the moon.
##   Reflections    - wet street reflections (screen-space reflections).
##   Ambient occl.  - soft contact shadows in corners (SSAO).
##   Bloom          - glow around bright lights.
##   Film effects   - film grain, vignette and colour fringing.

const UI = preload("res://scripts/ui/ui_theme.gd")

signal closed

var _box: VBoxContainer
var _preset: OptionButton


func _ready() -> void:
	color = Color(0, 0, 0, 0.85)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UI.get_theme()
	var scroll := ScrollContainer.new()
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	scroll.offset_left = -330
	scroll.offset_right = 330
	scroll.offset_top = -330
	scroll.offset_bottom = 330
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_box)
	_build()


func _build() -> void:
	var s: Dictionary = Game.settings
	_box.add_child(UI.label("SETTINGS", 40))
	var gpu := UI.label("Graphics card in use: %s" % RenderingServer.get_video_adapter_name(), 15, Color(0.55, 0.9, 0.8))
	gpu.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(gpu)

	_header("DISPLAY")
	_check("Fullscreen (F11)", "fullscreen")
	_check("VSync (no tearing, caps FPS to your monitor)", "vsync")
	_slider("Field of view", "fov", 70.0, 120.0, 1.0, "%d°")
	_slider("Render scale (lower = faster)", "render_scale", 0.5, 1.0, 0.05, "%d%%", 100.0)
	_slider("Brightness (the night is meant to be dark)", "brightness", 0.6, 1.8, 0.05, "%d%%", 100.0)

	_header("GRAPHICS")
	_preset = OptionButton.new()
	for n in ["Low (fastest)", "Medium", "High", "Ultra", "Custom"]:
		_preset.add_item(n)
	_preset.selected = int(s.get("preset", 2))
	_preset.item_selected.connect(func(i: int):
		Game.apply_preset(i)
		_rebuild())
	_box.add_child(UI.label("Quality preset", 16, Color(0.75, 0.75, 0.7)))
	_box.add_child(_preset)
	_check("Shadows", "shadows")
	_check("Volumetric fog (light shafts)", "volumetric_fog")
	_check("Screen-space reflections (wet streets)", "reflections")
	_check("Ambient occlusion", "ssao")
	_check("Bounce lighting (SSIL: fires and lamps light up nearby walls)", "ssil")
	_check("Bloom / glow", "bloom")
	_check("Film effects (grain, vignette)", "film_fx")
	_check("Ink outlines (the inked art style)", "ink")
	_check("Lo-fi dither (grimy low-colour look)", "lofi")
	_check("Smog (drifting ground haze, needs volumetric fog)", "smog")
	_check("Anti-aliasing (MSAA 2x)", "msaa")
	_check("Sharper distant textures (anisotropic filtering)", "aniso")

	_header("CONTROLS & AUDIO")
	_slider("Mouse sensitivity", "mouse_sensitivity", 0.2, 3.0, 0.05, "%.2f")
	_check("Camera bob and lean (turn off if movement makes you queasy)", "camera_bob")
	_slider("Volume", "volume", 0.0, 1.0, 0.05, "%d%%", 100.0)

	_box.add_child(UI.label("(There is no motion blur in this game, so nothing to turn off there.)", 14, Color(0.55, 0.55, 0.52)))
	_box.add_child(UI.button("Back", func():
		visible = false
		closed.emit()))


func _rebuild() -> void:
	for c in _box.get_children():
		c.queue_free()
	_build.call_deferred()


func _header(text: String) -> void:
	var l := UI.label(text, 20, Color(0.95, 0.75, 0.4))
	_box.add_child(l)


func _check(text: String, key: String) -> void:
	var cb := CheckButton.new()
	cb.text = text
	cb.button_pressed = bool(Game.settings[key])
	cb.toggled.connect(func(on: bool):
		Game.settings[key] = on
		if key in ["shadows", "volumetric_fog", "reflections", "ssao", "bloom", "film_fx", "msaa", "aniso"]:
			Game.settings["preset"] = 4 # custom
		Game.apply_settings()
		Game.save_settings())
	_box.add_child(cb)


func _slider(text: String, key: String, lo: float, hi: float, step: float, fmt: String, show_mult: float = 1.0) -> void:
	var row := HBoxContainer.new()
	var label := UI.label(text, 16, Color(0.75, 0.75, 0.7))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value_l := UI.label("", 16)
	row.add_child(label)
	row.add_child(value_l)
	_box.add_child(row)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.value = float(Game.settings[key])
	value_l.text = fmt % (sl.value * show_mult)
	sl.value_changed.connect(func(v: float):
		value_l.text = fmt % (v * show_mult)
		Game.settings[key] = v
		Game.apply_settings()
		Game.save_settings())
	_box.add_child(sl)
