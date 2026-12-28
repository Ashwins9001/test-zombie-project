extends RefCounted
## Shared look for all UI: the Oswald font (SIL Open Font License, see
## assets/fonts/OFL.txt), dark translucent panels and gritty buttons.

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	var font := load("res://assets/fonts/Oswald.ttf") as FontFile
	if font:
		var fv := FontVariation.new()
		fv.base_font = font
		fv.variation_opentype = {"wght": 500}
		t.default_font = fv
	t.default_font_size = 20

	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.03, 0.03, 0.035, 0.82)
	panel.border_color = Color(0.5, 0.12, 0.08, 0.8)
	panel.border_width_left = 3
	panel.content_margin_left = 18
	panel.content_margin_right = 18
	panel.content_margin_top = 12
	panel.content_margin_bottom = 12
	t.set_stylebox("panel", "PanelContainer", panel)

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.075, 0.07, 0.9)
	normal.border_color = Color(0.35, 0.3, 0.25, 0.6)
	normal.set_border_width_all(1)
	normal.content_margin_left = 16
	normal.content_margin_right = 16
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(0.45, 0.08, 0.05, 0.95)
	hover.border_color = Color(0.9, 0.3, 0.2, 0.9)
	var pressed: StyleBoxFlat = hover.duplicate()
	pressed.bg_color = Color(0.3, 0.05, 0.03, 1.0)
	var disabled: StyleBoxFlat = normal.duplicate()
	disabled.bg_color = Color(0.05, 0.05, 0.05, 0.6)
	for kind in ["Button", "OptionButton"]:
		t.set_stylebox("normal", kind, normal)
		t.set_stylebox("hover", kind, hover)
		t.set_stylebox("pressed", kind, pressed)
		t.set_stylebox("disabled", kind, disabled)
		t.set_stylebox("focus", kind, StyleBoxEmpty.new())
		t.set_color("font_color", kind, Color(0.88, 0.85, 0.8))
		t.set_color("font_hover_color", kind, Color(1, 1, 1))
		t.set_color("font_disabled_color", kind, Color(0.45, 0.43, 0.4))
	var edit: StyleBoxFlat = normal.duplicate()
	edit.bg_color = Color(0.02, 0.02, 0.02, 0.9)
	t.set_stylebox("normal", "LineEdit", edit)
	t.set_stylebox("focus", "LineEdit", hover)
	t.set_color("font_color", "Label", Color(0.9, 0.88, 0.84))
	t.set_color("font_outline_color", "Label", Color(0, 0, 0))
	t.set_constant("outline_size", "Label", 5)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0, 0, 0, 0.6)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color(0.3, 0.75, 0.3)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)
	_theme = t
	return t


static func label(text: String, size: int = 20, color: Color = Color(0.9, 0.88, 0.84)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, callback: Callable, min_width: float = 260.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 46)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(func():
		Sfx.play_ui("ui_click")
		callback.call())
	return b


static func bar(color: Color, height: float = 10.0) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, height)
	b.max_value = 100.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	b.add_theme_stylebox_override("fill", fill)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b
