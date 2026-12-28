extends Control
## The objective waymarker: a diamond over the place you need to go, with a
## label and the distance. level.waypoint() decides what it points at.
##
## Projection: Camera3D.unproject_position turns the 3D point into screen
## pixels. If the point is off screen (or behind you - then the projection is
## mirrored, so the direction is flipped) the diamond sticks to the screen edge
## with an arrow, pushed out from the centre along the direction to the
## target until it touches the margin rectangle:
##     k = min(half_width / |dx|, half_height / |dy|),   edge point = centre + k * (dx, dy)

var level = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if level == null or level.cinematic:
		return
	var wp: Dictionary = level.waypoint()
	var cam := get_viewport().get_camera_3d()
	if wp.is_empty() or cam == null:
		return
	var pos: Vector3 = wp["pos"]
	var col: Color = wp["color"]
	var c := size * 0.5
	var margin := 70.0
	var half := c - Vector2(margin, margin)
	var behind := cam.is_position_behind(pos)
	var sp := cam.unproject_position(pos)
	var on_screen := not behind and absf(sp.x - c.x) < half.x and absf(sp.y - c.y) < half.y
	var dir := sp - c
	if not on_screen:
		if behind:
			dir = -dir
		if dir.length() < 1.0:
			dir = Vector2(0, 1)
		var k := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
		sp = c + dir * k
	var pulse := 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.006)
	var r := 11.0 * pulse
	var shadow := Color(0, 0, 0, 0.6)
	var pts := PackedVector2Array([sp + Vector2(0, -r), sp + Vector2(r, 0), sp + Vector2(0, r), sp + Vector2(-r, 0), sp + Vector2(0, -r)])
	draw_polyline(pts, shadow, 6.0, true)
	draw_polyline(pts, col, 3.0, true)
	draw_circle(sp, 3.0, col)
	if not on_screen: # arrow pointing on towards the target
		var n := dir.normalized()
		var tip := sp + n * (r + 16.0)
		var side := Vector2(-n.y, n.x)
		draw_colored_polygon(PackedVector2Array([tip, tip - n * 12.0 + side * 8.0, tip - n * 12.0 - side * 8.0]), col)
	var f := ThemeDB.fallback_font
	var dist := cam.global_position.distance_to(pos)
	for item in [[String(wp["label"]), -r - 10.0, 16], ["%d m" % int(dist), r + 22.0, 15]]:
		var at := sp + Vector2(-150, item[1])
		draw_string_outline(f, at, item[0], HORIZONTAL_ALIGNMENT_CENTER, 300, item[2], 5, shadow)
		draw_string(f, at, item[0], HORIZONTAL_ALIGNMENT_CENTER, 300, item[2], col)
