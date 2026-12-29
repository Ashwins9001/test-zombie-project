extends Control
## A round radar in the top-right corner. North-up is never used: it turns
## with you, so "up" on the map is always where you're facing.
##
## Shows: the route ahead (cyan line), where to go (the waymarker, amber
## diamond, pinned to the rim when it's off the map), teammates (green),
## the war rig / truck (orange), infected (red dots, bigger for specials and
## bosses), power-ups and the wonder case (their own colours), and the beacon.

var level = null
const R := 92.0 # radius in pixels
const SCALE := 1.5 # pixels per metre: about 60 m to the rim

var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -(R * 2.0 + 34.0)
	offset_right = -20.0
	offset_top = 64.0
	offset_bottom = 64.0 + R * 2.0 + 14.0
	_font = load("res://assets/fonts/Oswald.ttf") if ResourceLoader.exists("res://assets/fonts/Oswald.ttf") else ThemeDB.fallback_font


func _process(_delta: float) -> void:
	visible = level != null and level.local_player != null and is_instance_valid(level.local_player) and not level.cinematic
	# Out of the way of full panels (the pause menu, Rook's garage, the shop).
	var h = get_parent()
	if visible and h:
		if (h.get("menu") and (h.menu as Control).visible) or (h.get("garage") and (h.garage as Control).visible):
			visible = false
		elif h.get("shop") != null and h.shop is Control and (h.shop as Control).visible:
			visible = false
	if visible:
		queue_redraw()


func _to_map(me_pos: Vector3, yaw: float, p: Vector3) -> Vector2:
	var d := p - me_pos
	return Vector2(d.x, d.z).rotated(yaw) * SCALE


func _draw() -> void:
	if level == null or level.local_player == null or not is_instance_valid(level.local_player):
		return
	var me = level.local_player
	var c := Vector2(size.x * 0.5, R + 4.0)
	var yaw: float = me.rotation.y
	var mp: Vector3 = me.global_position
	draw_circle(c, R + 4.0, Color(0.0, 0.02, 0.04, 0.62))
	draw_arc(c, R + 4.0, 0.0, TAU, 72, Color(0.35, 0.95, 1.0, 0.55), 2.0)
	draw_arc(c, R * 0.5, 0.0, TAU, 48, Color(0.35, 0.95, 1.0, 0.12), 1.0)
	# The route: sampled every 3 m, drawn where it's on the map.
	var path: Array = level.path
	var L: float = level.info.get("length", 0.0)
	var prev = null
	var d := 0.0
	var Builder = preload("res://scripts/level/level_builder.gd")
	var here := Builder.progress_of(path, mp)
	d = maxf(0.0, here - 70.0)
	if level.pvp:
		d = L # no route in a free-for-all
	while d < minf(L, here + 90.0):
		var v := _to_map(mp, yaw, Builder.point_at(path, d)) + c
		if prev != null and (prev - c).length() < R and (v - c).length() < R:
			draw_line(prev, v, Color(0.35, 0.95, 1.0, 0.5 if d > here else 0.2), 3.0)
		prev = v
		d += 3.0
	# Pickups, power-ups, the wonder case, recorders.
	for it in get_tree().get_nodes_in_group("interactables"):
		if not it.enabled or not it.visible:
			continue
		var col := Color(0, 0, 0, 0)
		match String(it.action):
			"powerup":
				col = Color(0.4, 1.0, 0.5)
				var pv := _to_map(mp, yaw, it.global_position)
				if pv.length() > R - 6.0:
					pv = pv.normalized() * (R - 6.0) # pinned to the rim: always shown
				pv += c
				var pts := PackedVector2Array()
				for k in 10: # a little star
					var rr := 7.0 if k % 2 == 0 else 3.0
					pts.append(pv + Vector2.from_angle(-PI * 0.5 + k * TAU / 10.0) * rr)
				draw_colored_polygon(pts, col)
				continue
			"wonder_case":
				col = Color(0.75, 0.4, 1.0)
			"pickup", "special":
				col = Color(0.95, 0.95, 0.95, 0.8)
			"recorder":
				col = Color(1.0, 0.6, 0.2)
			"serum":
				col = Color(0.3, 1.0, 0.8)
		if col.a == 0.0:
			continue
		var v2 := _to_map(mp, yaw, it.global_position)
		if v2.length() < R - 3.0:
			draw_rect(Rect2(c + v2 - Vector2(3, 3), Vector2(6, 6)), col)
	# Infected.
	for z in get_tree().get_nodes_in_group("zombies"):
		if z.is_dead():
			continue
		var v3 := _to_map(mp, yaw, z.global_position)
		if v3.length() < R - 2.0:
			var rad := 2.2
			var col2 := Color(1.0, 0.2, 0.15, 0.85)
			if z.is_boss:
				rad = 6.0
			elif String(z.zombie_type) != "husk":
				rad = 3.2
				col2 = Color(1.0, 0.45, 0.2, 0.9)
			if z.status == 2:
				col2 = Color(0.3, 1.0, 0.3)
			elif z.status == 1:
				col2 = Color(0.55, 0.85, 1.0)
			draw_circle(c + v3, rad, col2)
	# The rig.
	if level.truck and is_instance_valid(level.truck):
		var v4 := _to_map(mp, yaw, level.truck.global_position)
		if v4.length() < R:
			draw_circle(c + v4, 6.0, Color(1.0, 0.6, 0.15))
	# Teammates (PvP: enemies, only when they fire or your UAV is up).
	for p in level.get_players():
		if p == me or p.dead:
			continue
		if level.pvp:
			if level.pvp_match and level.pvp_match.revealed(p):
				var ve := _to_map(mp, yaw, p.global_position)
				if ve.length() < R - 3.0:
					draw_circle(c + ve, 4.5, Color(1.0, 0.2, 0.15))
			continue
		var v5 := _to_map(mp, yaw, p.global_position)
		v5 = v5.limit_length(R - 4.0)
		draw_circle(c + v5, 4.5, Color(1.0, 0.85, 0.2) if p.downed else Color(0.35, 1.0, 0.45))
	# Where to go: the waymarker target, pinned to the rim when far.
	var wp: Dictionary = level.waypoint()
	if not wp.is_empty():
		var v6 := _to_map(mp, yaw, wp["pos"])
		var far := v6.length() > R - 8.0
		v6 = v6.limit_length(R - 8.0)
		var q := c + v6
		var col3: Color = wp.get("color", Color(1.0, 0.75, 0.3))
		var pts := PackedVector2Array([q + Vector2(0, -7), q + Vector2(7, 0), q + Vector2(0, 7), q + Vector2(-7, 0)])
		draw_colored_polygon(pts, col3)
		if far:
			draw_arc(q, 9.0, 0.0, TAU, 16, Color(col3, 0.6), 1.5)
	# North tick, and you in the middle.
	var n := Vector2(0, -1).rotated(yaw) * (R - 2.0)
	draw_string(_font, c + n - Vector2(4, -5), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.9, 1.0, 0.8))
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -8), c + Vector2(6, 6), c + Vector2(0, 3), c + Vector2(-6, 6)]), Color(1, 1, 1))
	# The objective under the map.
	draw_string(_font, Vector2(0, R * 2.0 + 22.0), "", HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, Color(1, 1, 1))
