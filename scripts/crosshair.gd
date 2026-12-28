extends Node2D
## Draws a crosshair at the mouse position (the OS cursor is hidden during play).


func _process(_delta: float) -> void:
	position = get_viewport().get_mouse_position()
	queue_redraw()


func _draw() -> void:
	var c := Color(1, 1, 1, 0.9)
	draw_arc(Vector2.ZERO, 10.0, 0.0, TAU, 24, c, 2.0)
	draw_line(Vector2(-16, 0), Vector2(-6, 0), c, 2.0)
	draw_line(Vector2(6, 0), Vector2(16, 0), c, 2.0)
	draw_line(Vector2(0, -16), Vector2(0, -6), c, 2.0)
	draw_line(Vector2(0, 6), Vector2(0, 16), c, 2.0)
	draw_circle(Vector2.ZERO, 1.5, c)
