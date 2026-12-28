extends Control
## Centre crosshair that opens up while moving, plus a hit marker
## (white on hit, red on headshot).

var spread := 0.0 # 0..1
var hit_time := 0.0
var hit_head := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func show_hit(headshot: bool) -> void:
	hit_time = 0.2
	hit_head = headshot


func _process(delta: float) -> void:
	hit_time -= delta
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var col := Color(0.95, 0.95, 0.9, 0.85)
	var gap := 5.0 + spread * 14.0
	var arm := 8.0
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + d * gap, c + d * (gap + arm), Color(0, 0, 0, 0.6), 4.0)
		draw_line(c + d * gap, c + d * (gap + arm), col, 2.0)
	draw_circle(c, 1.4, col)
	if hit_time > 0.0:
		var hc := Color(1.0, 0.2, 0.15) if hit_head else Color(1, 1, 1)
		hc.a = clampf(hit_time / 0.2, 0.0, 1.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 7.0, c + d * 15.0, hc, 2.5)
