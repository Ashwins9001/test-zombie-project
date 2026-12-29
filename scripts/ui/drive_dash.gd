extends Control
## The driver's instruments, drawn along the bottom of the screen while you
## drive one of Rook's rides: a speedometer and a tachometer with a redline,
## the gear you're in between them, the H-pattern shift gate with the lever in
## its slot, a steering wheel that turns with your hands, the handbrake lamp,
## a drift meter and the run's progress.

const Vehicles = preload("res://data/vehicles.gd")

var level = null
var _gear := 0
var _shift_flash := 0.0
var _needle_kmh := 0.0
var _needle_rpm := 0.0
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font


func _process(delta: float) -> void:
	var t = level.truck if level and level.truck and is_instance_valid(level.truck) else null
	if t == null or not visible:
		return
	var me := multiplayer.get_unique_id()
	var thr: float = t.throttle_in
	if t.driver_peer == me:
		thr = -t._input.y
	var v: Dictionary = t.veh
	var g := Vehicles.gear_at(v, t.speed, thr)
	if g != _gear:
		if g > _gear and _gear > 0:
			Sfx.play_ui("bolt_up", -14.0, 0.05) # the clunk of the upshift
		_shift_flash = 0.35
		_gear = g
	_shift_flash = maxf(_shift_flash - delta, 0.0)
	_needle_kmh = lerpf(_needle_kmh, absf(t.speed) * 3.6, minf(delta * 10.0, 1.0))
	_needle_rpm = lerpf(_needle_rpm, Vehicles.rpm_at(v, t.speed, thr), minf(delta * 12.0, 1.0))
	queue_redraw()


func _draw() -> void:
	var t = level.truck if level and level.truck and is_instance_valid(level.truck) else null
	if t == null:
		return
	var v: Dictionary = t.veh
	var sz := size
	var base_y := sz.y - 118.0
	var cx := sz.x * 0.5
	# Dark backing strip so the dials read on snow and sun alike.
	draw_rect(Rect2(cx - 430, base_y - 100, 860, 210), Color(0.0, 0.01, 0.02, 0.45))
	# Speedometer (left) and tachometer (right).
	var top_kmh := ceilf(float(v["top"]) * 3.6 / 20.0) * 20.0 + 20.0
	_dial(Vector2(cx - 300, base_y), 92.0, _needle_kmh / top_kmh, top_kmh, 20.0, "km/h", "%d" % int(round(_needle_kmh)), -1.0)
	var rmax := float(v["rpm_max"])
	_dial(Vector2(cx + 300, base_y), 92.0, _needle_rpm / (rmax * 1.1), rmax * 1.1 / 1000.0, 1.0, "x1000 rpm", "", rmax * 0.88 / (rmax * 1.1))
	# Gear indicator.
	var gtxt := "R" if _gear < 0 else ("N" if _gear == 0 else str(_gear))
	var gcol := Color(1.0, 0.85, 0.3) if _shift_flash > 0.0 else Color(0.85, 0.95, 1.0)
	draw_string(_font, Vector2(cx - 150 - 22, base_y + 30), gtxt, HORIZONTAL_ALIGNMENT_CENTER, 44, 64, gcol)
	draw_string(_font, Vector2(cx - 150 - 30, base_y - 44), "GEAR", HORIZONTAL_ALIGNMENT_CENTER, 60, 14, Color(0.6, 0.75, 0.85))
	# Shift gate: an H with the lever in the current slot.
	_gate(Vector2(cx + 150, base_y + 4), (v["gears"] as Array).size() + 1)
	# Steering wheel.
	var steer: float = t._steer
	var lp = level.local_player
	if lp == null or int(lp.drive_view) != 0: # in the cockpit you see the real wheel
		_wheel(Vector2(cx, base_y + 40), 86.0, -steer * 0.75)
	# Handbrake lamp and drift meter.
	if t.handbrake or (t.driver_peer == multiplayer.get_unique_id() and Input.is_action_pressed("jump")):
		draw_string(_font, Vector2(cx - 60, base_y - 70), "(!) HANDBRAKE", HORIZONTAL_ALIGNMENT_CENTER, 120, 15, Color(1.0, 0.35, 0.25))
	if t.drift_score > 20.0:
		var a := clampf(t.drift_score / 200.0, 0.4, 1.0)
		draw_string(_font, Vector2(cx - 150, base_y - 130), "DRIFT  +%d" % int(t.drift_score), HORIZONTAL_ALIGNMENT_CENTER, 300, 30, Color(1.0, 0.7, 0.2, a))
	# The run: a thin progress line along the bottom.
	var frac := clampf(float(t.dist) / maxf(float(t.end_dist), 1.0), 0.0, 1.0)
	var y := sz.y - 12.0
	draw_line(Vector2(cx - 300, y), Vector2(cx + 300, y), Color(1, 1, 1, 0.2), 4.0)
	draw_line(Vector2(cx - 300, y), Vector2(cx - 300 + 600.0 * frac, y), Color(1.0, 0.75, 0.3, 0.9), 4.0)
	var left_m: float = maxf(float(t.end_dist) - float(t.dist), 0.0)
	var info := "%s TO GO" % ("%.1f km" % (left_m / 1000.0) if left_m >= 1000.0 else "%d m" % int(left_m))
	draw_string(_font, Vector2(cx - 300, y - 8), info, HORIZONTAL_ALIGNMENT_LEFT, 300, 13, Color(1, 1, 1, 0.7))
	draw_string(_font, Vector2(cx, y - 8), String(v["name"]), HORIZONTAL_ALIGNMENT_RIGHT, 300, 13, Color(1, 1, 1, 0.7))


## A round gauge: a 240-degree sweep from bottom-left to bottom-right.
func _dial(c: Vector2, r: float, frac: float, max_v: float, step: float, unit: String, readout: String, red_from: float) -> void:
	draw_circle(c, r + 6.0, Color(0.02, 0.03, 0.04, 0.85))
	draw_arc(c, r + 4.0, 0.0, TAU, 64, Color(0.6, 0.65, 0.7, 0.7), 2.0, true)
	var a0 := deg_to_rad(150.0)
	var sweep := deg_to_rad(240.0)
	if red_from > 0.0:
		draw_arc(c, r - 6.0, a0 + sweep * red_from, a0 + sweep, 24, Color(1.0, 0.2, 0.15, 0.9), 8.0, true)
	var n := int(round(max_v / step))
	for i in n + 1:
		var f := float(i) / float(n)
		var a := a0 + sweep * f
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * (r - 14.0), c + d * (r - 2.0), Color(0.9, 0.95, 1.0), 2.0, true)
		if n <= 16 or i % 2 == 0:
			var lbl := str(int(round(step * i)))
			draw_string(_font, c + d * (r - 30.0) - Vector2(14, -5), lbl, HORIZONTAL_ALIGNMENT_CENTER, 28, 12, Color(0.8, 0.88, 0.95))
		var half := a + sweep / float(n) * 0.5
		if i < n:
			var d2 := Vector2(cos(half), sin(half))
			draw_line(c + d2 * (r - 8.0), c + d2 * (r - 2.0), Color(0.6, 0.7, 0.8), 1.0, true)
	var na := a0 + sweep * clampf(frac, 0.0, 1.02)
	var nd := Vector2(cos(na), sin(na))
	draw_line(c - nd * 10.0, c + nd * (r - 8.0), Color(1.0, 0.35, 0.2), 3.0, true)
	draw_circle(c, 7.0, Color(0.15, 0.15, 0.17))
	if readout != "":
		draw_string(_font, c + Vector2(-40, 44), readout, HORIZONTAL_ALIGNMENT_CENTER, 80, 26, Color(1, 1, 1))
	draw_string(_font, c + Vector2(-40, 62), unit, HORIZONTAL_ALIGNMENT_CENTER, 80, 11, Color(0.6, 0.75, 0.85))


## The H-pattern gate: R and 1..n in their slots, the knob where you are.
func _gate(c: Vector2, slots: int) -> void:
	var cols := int(ceil(float(slots + 1) / 2.0))
	var w := 26.0 * float(cols - 1)
	var h := 30.0
	draw_rect(Rect2(c - Vector2(w * 0.5 + 18, h + 18), Vector2(w + 36, h * 2 + 36)), Color(0.02, 0.03, 0.04, 0.85))
	var gate_col := Color(0.55, 0.6, 0.65)
	draw_line(c - Vector2(w * 0.5, 0), c + Vector2(w * 0.5, 0), gate_col, 3.0)
	# Slot order: R, 1, 2, 3 ... laid out as up/down pairs per column.
	var labels := ["R"]
	for i in slots - 1:
		labels.append(str(i + 1))
	var knob := Vector2.ZERO
	for i in labels.size():
		var col := i / 2
		var up := i % 2 == 0
		var p := c + Vector2(-w * 0.5 + 26.0 * col, -h if up else h)
		draw_line(Vector2(p.x, c.y), p, gate_col, 3.0)
		draw_string(_font, p + Vector2(-10, -6 if up else 20), labels[i], HORIZONTAL_ALIGNMENT_CENTER, 20, 12, Color(0.8, 0.88, 0.95))
		var g := -1 if labels[i] == "R" else int(labels[i])
		if g == _gear:
			knob = p
	if _gear == 0:
		knob = c
	draw_circle(knob, 9.0, Color(0.1, 0.1, 0.12))
	draw_circle(knob, 7.0, Color(1.0, 0.85, 0.3) if _shift_flash > 0.0 else Color(0.85, 0.9, 0.95))
	draw_string(_font, c + Vector2(-30, -h - 22), "SHIFT", HORIZONTAL_ALIGNMENT_CENTER, 60, 11, Color(0.6, 0.75, 0.85))


## A steering wheel seen from the driver's seat, turned by `rot` radians.
func _wheel(c: Vector2, r: float, rot: float) -> void:
	var rim := Color(0.06, 0.06, 0.07, 0.95)
	draw_arc(c, r, 0.0, TAU, 64, rim, 14.0, true)
	draw_arc(c, r + 6.0, 0.0, TAU, 64, Color(0.3, 0.32, 0.35, 0.6), 1.5, true)
	for a in [PI, 0.0, PI * 0.5]:
		var d := Vector2(cos(a + rot), sin(a + rot))
		draw_line(c + d * 18.0, c + d * (r - 6.0), rim, 12.0, true)
	draw_circle(c, 22.0, Color(0.08, 0.08, 0.09, 0.95))
	draw_circle(c, 9.0, Color(0.3, 0.9, 1.0, 0.9))
	var top := Vector2(cos(-PI * 0.5 + rot), sin(-PI * 0.5 + rot))
	draw_line(c + top * (r - 7.0), c + top * (r + 7.0), Color(0.3, 0.9, 1.0), 5.0, true)
