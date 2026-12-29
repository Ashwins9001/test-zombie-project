extends Control
## Centre crosshair that opens up while moving, plus a hit marker
## (white on hit, red on headshot).

var spread := 0.0 # 0..1
var hit_time := 0.0
var hit_head := false
var reticle := "" # "reddot" / "holo" while aimed in with one: draw that instead
var reticle_a := 1.0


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
	if reticle != "":
		_draw_reticle(c)
		_draw_hit(c)
		return
	var col := Color(0.95, 0.95, 0.9, 0.85)
	var gap := 5.0 + spread * 14.0
	var arm := 8.0
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + d * gap, c + d * (gap + arm), Color(0, 0, 0, 0.6), 4.0)
		draw_line(c + d * gap, c + d * (gap + arm), col, 2.0)
	draw_circle(c, 1.4, col)
	_draw_hit(c)


func _draw_hit(c: Vector2) -> void:
	if hit_time > 0.0:
		var hc := Color(1.0, 0.2, 0.15) if hit_head else Color(1, 1, 1)
		hc.a = clampf(hit_time / 0.2, 0.0, 1.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 7.0, c + d * 15.0, hc, 2.5)


## A red dot: a bright core with a soft bloom. A holo: the dot inside a
## 65 MOA-style ring with four ticks, the classic holographic look.
func _draw_reticle(c: Vector2) -> void:
	var red := Color(1.0, 0.18, 0.1, reticle_a)
	var glow := Color(1.0, 0.25, 0.15, 0.25 * reticle_a)
	var k := size.y / 720.0
	draw_circle(c, 5.0 * k, glow)
	draw_circle(c, 2.2 * k, red)
	if reticle == "holo":
		var r := 26.0 * k
		draw_arc(c, r, 0.0, TAU, 64, glow, 5.0 * k, true)
		draw_arc(c, r, 0.0, TAU, 64, red, 1.6 * k, true)
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + d * (r - 5.0 * k), c + d * (r + 5.0 * k), red, 1.8 * k)
