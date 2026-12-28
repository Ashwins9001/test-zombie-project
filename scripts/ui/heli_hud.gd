extends Control
## The pilot's helmet display (drawn while you fly the helicopter), in the
## spirit of a gunship HUD: green lines projected over the world.
##
##   * Gun reticle at the centre: the nose gun fires where it points.
##   * Horizon line and pitch ladder (rungs every 10 degrees). Each rung is a
##     real direction in the world - flat forward tilted up/down by the rung's
##     angle - projected to the screen with Camera3D.unproject_position, so it
##     tilts and slides with the helicopter's bank and your view by itself.
##   * Heading tape along the top (N = -Z, clockwise degrees: heading =
##     atan2(forward.x, -forward.z)), with a diamond at the waypoint's bearing.
##   * Speed (left) and altitude above the ground + climb rate (right).
##   * Flight path marker: the small winged circle shows where the helicopter
##     is actually travelling (its velocity projected ahead).
##   * Weapons readout under the reticle: chaingun and missiles left (RMB).
##   * A status line: who's still not aboard, the rescue roof's infected
##     count, distance to the next landing, landing cues.

var level = null

const COL := Color(0.45, 1.0, 0.6, 0.92)
const DIM := Color(0.45, 1.0, 0.6, 0.5)
const SHADOW := Color(0, 0, 0, 0.55)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	var p = level.local_player if level else null
	visible = p != null and is_instance_valid(p) and p.piloting and not level.cinematic
	if visible:
		queue_redraw()


func _line(a: Vector2, b: Vector2, col: Color = COL, w: float = 2.0) -> void:
	draw_line(a, b, SHADOW, w + 2.0, true)
	draw_line(a, b, col, w, true)


func _text(pos: Vector2, s: String, fsize: int = 18, col: Color = COL, align := HORIZONTAL_ALIGNMENT_CENTER, width := 200.0) -> void:
	var f := ThemeDB.fallback_font
	var at := pos - Vector2(width * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else (width if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0), 0)
	draw_string_outline(f, at, s, align, width, fsize, 4, SHADOW)
	draw_string(f, at, s, align, width, fsize, col)


func _draw() -> void:
	var p = level.local_player if level else null
	if p == null or not is_instance_valid(p) or not p.piloting:
		return
	var h = p._heli
	var cam := get_viewport().get_camera_3d()
	if h == null or not is_instance_valid(h) or cam == null:
		return
	var c := size * 0.5
	var eye := cam.global_position
	var fwd := -cam.global_basis.z
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	if flat.length() < 0.01:
		return
	flat = flat.normalized()
	var right := flat.cross(Vector3.UP).normalized()

	# --- gun reticle
	draw_arc(c, 20.0, 0.0, TAU, 32, SHADOW, 4.0, true)
	draw_arc(c, 20.0, 0.0, TAU, 32, COL, 2.0, true)
	draw_circle(c, 2.0, COL)
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_line(c + d * 26.0, c + d * 36.0)
	# --- weapons: chaingun and missile count, one pip per missile
	var wy := c.y + 70.0
	_text(Vector2(c.x - 120, wy), "GUN  LMB", 15, DIM, HORIZONTAL_ALIGNMENT_CENTER, 120.0)
	var msl_col := COL if h.missiles > 0 else Color(1.0, 0.4, 0.3)
	_text(Vector2(c.x + 120, wy), "MSL %02d  RMB" % h.missiles, 15, msl_col, HORIZONTAL_ALIGNMENT_CENTER, 140.0)
	for i in h.MISSILES:
		var pip := Vector2(c.x + 62 + i * 10.0, wy + 10)
		if i < h.missiles:
			draw_rect(Rect2(pip, Vector2(6, 12)), COL, true)
		else:
			draw_rect(Rect2(pip, Vector2(6, 12)), DIM, false, 1.0)

	# --- pitch ladder and horizon
	var limit := size.y * 0.32
	for deg in [-30, -20, -10, 0, 10, 20, 30]:
		var a := deg_to_rad(float(deg))
		var dir := flat * cos(a) + Vector3.UP * sin(a)
		var base := eye + dir * 500.0
		if cam.is_position_behind(base):
			continue
		var sp := cam.unproject_position(base)
		if sp.distance_to(c) > limit:
			continue
		var along := (cam.unproject_position(base + right * 25.0) - sp).normalized()
		var normal := Vector2(-along.y, along.x)
		var gap := 60.0
		var length := 150.0 if deg == 0 else 70.0
		for sgn in [-1.0, 1.0]:
			var a0: Vector2 = sp + along * sgn * gap
			var a1: Vector2 = sp + along * sgn * (gap + length)
			if deg < 0: # below the horizon: dashed
				_line(a0, a0.lerp(a1, 0.4), DIM)
				_line(a0.lerp(a1, 0.6), a1, DIM)
			else:
				_line(a0, a1, COL if deg == 0 else DIM, 2.5 if deg == 0 else 2.0)
			if deg != 0:
				_line(a1, a1 + normal * (8.0 if deg > 0 else -8.0), DIM) # end ticks point at the horizon
				_text(a1 + along * sgn * 22.0 + Vector2(0, 6), str(absi(deg)), 14, DIM, HORIZONTAL_ALIGNMENT_CENTER, 40.0)

	# --- flight path marker
	var v: Vector3 = h.est_vel
	if v.length() > 2.0:
		var fp := eye + v.normalized() * 200.0
		if not cam.is_position_behind(fp):
			var q := cam.unproject_position(fp)
			draw_arc(q, 8.0, 0.0, TAU, 20, COL, 2.0, true)
			_line(q + Vector2(-20, 0), q + Vector2(-8, 0))
			_line(q + Vector2(8, 0), q + Vector2(20, 0))
			_line(q + Vector2(0, -8), q + Vector2(0, -15))

	# --- heading tape
	var heading := fposmod(rad_to_deg(atan2(flat.x, -flat.z)), 360.0)
	var tape_y := 46.0
	var px_per_deg := 5.0
	_line(Vector2(c.x - 230, tape_y + 14), Vector2(c.x + 230, tape_y + 14), DIM, 1.5)
	var first := int(floor((heading - 45.0) / 5.0)) * 5
	for d in range(first, first + 95, 5):
		var x := c.x + (float(d) - heading) * px_per_deg
		if absf(x - c.x) > 230.0:
			continue
		var major := d % 15 == 0
		_line(Vector2(x, tape_y + 14), Vector2(x, tape_y + (2.0 if major else 8.0)), COL if major else DIM, 1.5)
		if d % 30 == 0:
			var hd := posmod(d, 360)
			var lbl: String = {0: "N", 90: "E", 180: "S", 270: "W"}.get(hd, "%02d" % (hd / 10))
			_text(Vector2(x, tape_y - 4), lbl, 15, COL, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	_line(Vector2(c.x, tape_y + 18), Vector2(c.x - 7, tape_y + 28))
	_line(Vector2(c.x, tape_y + 18), Vector2(c.x + 7, tape_y + 28))
	_text(Vector2(c.x, tape_y + 48), "%03d" % (int(round(heading)) % 360), 18)
	var wp: Dictionary = level.waypoint()
	if not wp.is_empty():
		var to: Vector3 = wp["pos"] - eye
		var bearing := fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0)
		var rel := wrapf(bearing - heading, -180.0, 180.0)
		var wx := c.x + clampf(rel * px_per_deg, -230.0, 230.0)
		var dm := Vector2(wx, tape_y + 8)
		var wc: Color = wp["color"]
		draw_colored_polygon(PackedVector2Array([dm + Vector2(0, -7), dm + Vector2(7, 0), dm + Vector2(0, 7), dm + Vector2(-7, 0)]), wc)

	# --- speed (left) and altitude / climb rate (right)
	var box_y := c.y + 6.0
	var lx := c.x - size.y * 0.42
	var rx := c.x + size.y * 0.42
	for bx in [lx, rx]:
		draw_rect(Rect2(bx - 55, box_y - 24, 110, 36), SHADOW, true)
		draw_rect(Rect2(bx - 55, box_y - 24, 110, 36), COL, false, 2.0)
	_text(Vector2(lx, box_y + 2), "%d" % int(h.speed() * 3.6), 24)
	_text(Vector2(lx, box_y + 34), "KM/H", 14, DIM)
	_text(Vector2(rx, box_y + 2), "%d" % int(p.pilot_alt), 24)
	var climb: float = v.y
	_text(Vector2(rx, box_y + 34), "ALT M   %s%.1f" % ["+" if climb >= 0.0 else "-", absf(climb)], 14, DIM, HORIZONTAL_ALIGNMENT_CENTER, 160.0)

	# --- status line
	var status := ""
	var warn := false
	match h.state:
		h.State.PARKED:
			var missing := 0
			for pl in level.get_players():
				if not pl.dead and pl != p and not h.is_aboard(pl):
					missing += 1
			if missing > 0:
				status = "WAITING: %d SURVIVOR%s NOT ABOARD" % [missing, "" if missing == 1 else "S"]
				warn = true
			else:
				status = "ALL ABOARD  -  SPACE TO LIFT OFF"
		h.State.FLYING:
			var r: Dictionary = level.rescue_status()
			if not r.is_empty(): # on the rescue run
				var to_r: Vector3 = r["pad"] - h.global_position
				var fd := Vector2(to_r.x, to_r.z).length()
				if r["boarding"]:
					status = "SURVIVORS BOARDING - HOLD STEADY"
				elif r["left"] < 0:
					status = "ROOF %d/%d  -  SURVIVORS SIGNALLING  %d M" % [r["index"] + 1, r["count"], int(fd)]
				elif r["left"] > 0:
					status = "ROOF %d/%d  -  %d INFECTED ON THE ROOF  -  STRAFE IT  %d M" % [r["index"] + 1, r["count"], r["left"], int(fd)]
					warn = true
				else:
					status = "ROOF %d/%d CLEAR  -  LAND ON THE ORANGE FLARES  %d M" % [r["index"] + 1, r["count"], int(fd)]
			else:
				var to_pad: Vector3 = h.pad_b - h.global_position
				var flat_d := Vector2(to_pad.x, to_pad.z).length()
				status = "MERCY GENERAL PAD  %d M" % int(flat_d)
				if flat_d < 30.0:
					status = "OVER THE PAD - C TO DESCEND" if flat_d < 7.0 else "SLOW DOWN AND LINE UP ON THE RED CROSS  %d M" % int(flat_d)
		h.State.ARRIVED:
			status = "LANDED  -  E TO LEAVE THE SEAT"
	if status != "":
		_text(Vector2(c.x, size.y - 150), status, 20, Color(1.0, 0.75, 0.3) if warn else COL, HORIZONTAL_ALIGNMENT_CENTER, 800.0)
