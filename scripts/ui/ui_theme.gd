extends RefCounted
## Shared look for all UI: Rajdhani for text and Orbitron for titles (both
## SIL Open Font License, see assets/fonts/OFL-*.txt), void-black panels with
## chamfered corners and cold cyan edges that light violet on hover.

static var _theme: Theme


## Palette: void black, cold cyan lines, violet light. Chamfered corners.
const CYAN := Color(0.35, 0.95, 1.0)
const VIOLET := Color(0.55, 0.3, 1.0)
const INK := Color(0.015, 0.02, 0.04)
static var _title_font: Font


## Orbitron (OFL, assets/fonts/OFL-Orbitron.txt), wide-spaced, for titles.
static func title_font(spacing: int = 10) -> Font:
	var base := load("res://assets/fonts/Orbitron.ttf") as FontFile
	if base == null:
		return null
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {"wght": 800}
	fv.spacing_glyph = spacing
	return fv


static func _chamfer(bg: Color, border: Color, width: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.corner_radius_top_left = 12
	sb.corner_radius_bottom_right = 12
	sb.corner_detail = 1 # straight diagonal cuts, not rounded
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	var font := load("res://assets/fonts/Rajdhani-SemiBold.ttf") as FontFile
	if font:
		var fv := FontVariation.new()
		fv.base_font = font
		fv.spacing_glyph = 1
		t.default_font = fv
	t.default_font_size = 21

	var panel := _chamfer(Color(INK, 0.84), Color(CYAN, 0.35))
	panel.content_margin_left = 22
	panel.content_margin_right = 22
	panel.content_margin_top = 16
	panel.content_margin_bottom = 16
	t.set_stylebox("panel", "PanelContainer", panel)

	var normal := _chamfer(Color(0.03, 0.05, 0.09, 0.78), Color(CYAN, 0.32))
	var hover := _chamfer(Color(VIOLET.darkened(0.45), 0.9), Color(CYAN, 0.95), 2)
	hover.shadow_color = Color(CYAN, 0.35)
	hover.shadow_size = 10
	var pressed := _chamfer(Color(CYAN.darkened(0.55), 0.95), CYAN, 2)
	var disabled := _chamfer(Color(0.03, 0.03, 0.05, 0.5), Color(0.3, 0.32, 0.4, 0.3))
	for kind in ["Button", "OptionButton"]:
		t.set_stylebox("normal", kind, normal)
		t.set_stylebox("hover", kind, hover)
		t.set_stylebox("pressed", kind, pressed)
		t.set_stylebox("disabled", kind, disabled)
		t.set_stylebox("focus", kind, StyleBoxEmpty.new())
		t.set_color("font_color", kind, Color(0.78, 0.9, 0.98))
		t.set_color("font_hover_color", kind, Color(1, 1, 1))
		t.set_color("font_pressed_color", kind, Color(1, 1, 1))
		t.set_color("font_disabled_color", kind, Color(0.4, 0.42, 0.5))
	var edit := _chamfer(Color(0.0, 0.01, 0.02, 0.9), Color(CYAN, 0.25))
	t.set_stylebox("normal", "LineEdit", edit)
	t.set_stylebox("focus", "LineEdit", _chamfer(Color(0.0, 0.01, 0.02, 0.95), CYAN, 2))
	t.set_color("font_color", "LineEdit", Color(0.85, 0.97, 1.0))
	t.set_color("caret_color", "LineEdit", CYAN)
	t.set_color("font_color", "Label", Color(0.86, 0.9, 0.95))
	t.set_color("font_outline_color", "Label", Color(0, 0, 0.02))
	t.set_constant("outline_size", "Label", 4)
	var popup := _chamfer(Color(INK, 0.96), Color(CYAN, 0.4))
	t.set_stylebox("panel", "PopupMenu", popup)
	t.set_stylebox("hover", "PopupMenu", _chamfer(Color(VIOLET.darkened(0.4), 0.9), CYAN))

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
