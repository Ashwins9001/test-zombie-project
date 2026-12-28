extends Control
## Centre-screen crosshair plus a hit marker (white X on hit, red on headshot/kill).

var hit_time := 0.0
var hit_color := Color.WHITE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_hit(headshot: bool, killed: bool) -> void:
	hit_time = 0.18
	hit_color = Color(1.0, 0.2, 0.15) if (headshot or killed) else Color.WHITE


func _process(delta: float) -> void:
	hit_time -= delta
	queue_redraw()


func _draw() -> void:
	var c := size / 2.0
	var col := Color(1, 1, 1, 0.85)
	var gap := 6.0
	var arm_len := 9.0
	draw_line(c + Vector2(-gap - arm_len, 0), c + Vector2(-gap, 0), col, 2.0)
	draw_line(c + Vector2(gap, 0), c + Vector2(gap + arm_len, 0), col, 2.0)
	draw_line(c + Vector2(0, -gap - arm_len), c + Vector2(0, -gap), col, 2.0)
	draw_line(c + Vector2(0, gap), c + Vector2(0, gap + arm_len), col, 2.0)
	draw_circle(c, 1.5, col)
	if hit_time > 0.0:
		var hc := hit_color
		hc.a = clampf(hit_time / 0.18, 0.0, 1.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 8.0, c + d * 16.0, hc, 3.0)
