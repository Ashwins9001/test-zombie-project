extends Node3D
## Red Silence ending: the planet cracker.
##
## Act 1, on the ground (3D, in the level): the sky over the uplink mast. The
##   warhead comes down out of the clouds like a falling star and punches into
##   the dig shaft. Silence. Then the ground answers: a white pillar of light
##   bursts out of the shaft, glowing fissures race outward across the
##   regolith, lava geysers erupt along them, and Olympus Mons blows again on
##   the horizon. The Long Night roars in low over the outpost and climbs
##   away with the survivors aboard, the camera chasing it up into the dark.
## Act 2, from orbit (the PLANET_CRACK_SHADER in level.gd, upgraded): Mars
##   swells and glows along its cracks, the core goes critical, and it breaks
##   into shards round a molten heart. A shockwave ring tears outward, debris
##   streaks past the camera, the screen shakes, then everything goes white.
## The dialogue runs over the top. Called by level._play_cracker.

const Fx = preload("res://scripts/fx/fx.gd")
const Builder = preload("res://scripts/level/level_builder.gd")

var level: Node
var cam: Camera3D
var _look := Vector3.ZERO
var _shake := 0.0
var _cam_base := Vector3.ZERO


func run(lvl: Node, lines: Array) -> void:
	level = lvl
	name = "CrackerEnding"
	var mast: Vector3 = level.info["beacon"]["node"].global_position if not level.info.get("beacon", {}).is_empty() else level.local_player.global_position
	mast.y = 0.0
	var L: float = level.info["length"]
	var dirv: Vector3 = (mast - Builder.point_at(level.path, maxf(L - 30.0, 0.0))).normalized()
	dirv.y = 0.0
	if dirv.length() < 0.1:
		dirv = Vector3.FORWARD
	dirv = dirv.normalized()
	var shaft: Vector3 = mast + dirv * 38.0 # the dig, out past the mast
	var side := dirv.cross(Vector3.UP).normalized()
	cam = Camera3D.new()
	cam.fov = 58.0
	cam.far = 6000.0
	add_child(cam)
	_cam_base = mast - dirv * 22.0 + side * 10.0 + Vector3.UP * 9.0
	cam.global_position = _cam_base
	_look = shaft + Vector3.UP * 30.0
	cam.look_at(_look, Vector3.UP)
	cam.current = true
	var say := func(i: int) -> void:
		if i < lines.size():
			level.hud.show_line(String(lines[i][0]), String(lines[i][1]))
			Sfx.play_voice(String(lines[i][0]), String(lines[i][1]))
	say.call(0)
	_pan(_cam_base + side * -4.0 + Vector3.UP * 2.0, shaft + Vector3.UP * 60.0, 5.5)
	await _wait(5.5)
	say.call(1)
	await _wait(4.0)
	say.call(2)
	await _wait(1.5)
	# --- the warhead falls
	var star := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.2
	sm.height = 2.4
	star.mesh = sm
	star.material_override = _glow(Color(1.0, 0.9, 0.7), 12.0)
	add_child(star)
	var sky_from: Vector3 = shaft + Vector3.UP * 520.0 - dirv * 180.0 + side * 90.0
	star.global_position = sky_from
	var sl := OmniLight3D.new()
	sl.light_color = Color(1.0, 0.75, 0.45)
	sl.light_energy = 8.0
	sl.omni_range = 60.0
	star.add_child(sl)
	Sfx.play_ui("missile", 4.0)
	var fall := 3.2
	var ft := 0.0
	while ft < fall:
		var d := get_process_delta_time()
		ft += d
		var f := ft / fall
		star.global_position = sky_from.lerp(shaft, f * f)
		_look = _look.lerp(star.global_position, minf(d * 6.0, 1.0))
		if Engine.get_process_frames() % 2 == 0:
			Fx.burst(level.fx_root, star.global_position, Color(1.0, 0.6, 0.25), 6)
		_shake = f * 0.3
		_frame()
		await get_tree().process_frame
	star.queue_free()
	Sfx.play_ui("big_blast", 8.0)
	_flash(Color(1.0, 0.85, 0.6), 0.7, 0.9)
	_shake = 1.2
	Fx.big_blast(level.fx_root, shaft)
	await _wait(0.5)
	# --- silence... then the ground answers
	_shake = 0.15
	Sfx.play_ui("heartbeat", 2.0)
	_pan(mast - dirv * 40.0 + side * 22.0 + Vector3.UP * 26.0, shaft, 2.2)
	await _wait(2.0)
	Sfx.play_ui("thunder", 8.0)
	Sfx.play_ui("swarm_roar", 2.0)
	_pillar(shaft)
	_flash(Color(1.0, 1.0, 1.0), 0.8, 0.6)
	_shake = 1.6
	for k in 9:
		_fissure(shaft, randf() * TAU, randf_range(80.0, 160.0), k * 0.12)
	var vt: Vector3 = level.get_meta("volcano_top", Vector3.ZERO)
	if vt != Vector3.ZERO and level.eruption == null:
		var er = load("res://scripts/level/eruption.gd").new()
		level.add_child(er)
		er.level = level
		er._summit_blast(vt)
	elif vt != Vector3.ZERO and level.eruption:
		level.eruption._summit_blast(vt)
	for k in 10: # geysers bursting along the cracks
		get_tree().create_timer(0.3 + k * 0.28).timeout.connect(func():
			var a := randf() * TAU
			var r := randf_range(15.0, 90.0)
			var p := shaft + Vector3(cos(a) * r, 0.0, sin(a) * r)
			Fx.big_blast(level.fx_root, p)
			Sfx.play_3d("explosion", p, 8.0, 0.1, 400.0))
	await _wait(2.6)
	say.call(3)
	# --- the Long Night comes in low and climbs away
	var ship: Dictionary = level._long_night(2.2)
	var sn: Node3D = ship["node"]
	(ship["glow"] as StandardMaterial3D).emission_energy_multiplier = 8.0
	(ship["light"] as OmniLight3D).light_energy = 6.0
	(ship["trail"] as GPUParticles3D).emitting = true
	var s0: Vector3 = mast - side * 160.0 + Vector3.UP * 30.0 - dirv * 20.0
	var s1: Vector3 = mast + side * 10.0 + Vector3.UP * 22.0
	var s2: Vector3 = mast + side * 120.0 + Vector3.UP * 420.0 + dirv * 60.0
	sn.global_position = s0
	Sfx.play_ui("rocket_fire", 6.0)
	var st := 0.0
	var dur := 6.5
	var prev := s0
	while st < dur:
		var d := get_process_delta_time()
		st += d
		var f := st / dur
		var a := s0.lerp(s1, f)
		var b := s1.lerp(s2, f)
		var pos := a.lerp(b, f * f)
		if (pos - prev).length() > 0.01:
			sn.look_at(pos + (pos - prev).normalized() * 10.0, Vector3.UP)
		prev = pos
		sn.global_position = pos
		_look = _look.lerp(pos, minf(d * 4.0, 1.0))
		if f > 0.45: # the camera gives chase as it climbs
			_cam_base = _cam_base.lerp(pos + Vector3(0, -6.0, 0) - (pos - s0).normalized() * 30.0, minf(d * 1.2, 1.0))
		_shake = maxf(0.25, _shake - d * 0.6)
		_frame()
		await get_tree().process_frame
	_flash(Color(1, 1, 1), 1.0, 0.5)
	await _wait(0.5)


func _wait(secs: float) -> void:
	var t := 0.0
	while t < secs:
		t += get_process_delta_time()
		_frame()
		await get_tree().process_frame


func _frame() -> void:
	if not is_instance_valid(cam):
		return
	_shake = maxf(_shake - get_process_delta_time() * 0.5, 0.0)
	var j := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.35
	cam.global_position = _cam_base + j
	if (_look - cam.global_position).length() > 0.1:
		cam.look_at(_look, Vector3.UP)
	var me = level.local_player
	if me and is_instance_valid(me):
		me.shake = maxf(me.shake, _shake)


func _pan(to_pos: Vector3, to_look: Vector3, secs: float) -> void:
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "_cam_base", to_pos, secs).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(self, "_look", to_look, secs).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _glow(c: Color, e: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	m.disable_fog = true
	return m


func _flash(c: Color, a: float, secs: float) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 54
	add_child(layer)
	var r := ColorRect.new()
	r.color = Color(c.r, c.g, c.b, a)
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(r)
	var tw := create_tween()
	tw.tween_property(r, "color:a", 0.0, secs)
	tw.tween_callback(layer.queue_free)


## The core's light bursting out of the shaft: a white column into the sky.
func _pillar(at: Vector3) -> void:
	var col := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	col.mesh = cm
	col.material_override = _glow(Color(1.0, 0.85, 0.6), 10.0)
	add_child(col)
	col.global_position = at
	col.scale = Vector3(0.5, 1.0, 0.5)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(col, "scale", Vector3(9.0, 1600.0, 9.0), 0.8).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(col, "global_position", at + Vector3.UP * 800.0, 0.8).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.7, 0.4)
	l.light_energy = 16.0
	l.omni_range = 260.0
	l.omni_attenuation = 0.5
	add_child(l)
	l.global_position = at + Vector3.UP * 12.0


## A glowing crack racing out across the ground from the shaft.
func _fissure(from: Vector3, ang: float, length: float, delay: float) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = from + Vector3.UP * 0.08
	var mat := _glow(Color(1.0, 0.45, 0.08), 6.0)
	var pos := Vector3.ZERO
	var a := ang
	var made := 0.0
	var segs: Array = []
	while made < length:
		var seg_len := randf_range(4.0, 9.0)
		a += randf_range(-0.5, 0.5)
		var d := Vector3(cos(a), 0, sin(a))
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(lerpf(2.2, 0.4, made / length), 0.1, seg_len)
		mi.mesh = bm
		mi.material_override = mat
		holder.add_child(mi)
		mi.position = pos + d * seg_len * 0.5
		mi.look_at(holder.global_position + pos + d * seg_len, Vector3.UP)
		mi.visible = false
		segs.append(mi)
		pos += d * seg_len
		made += seg_len
	var tw := create_tween()
	tw.tween_interval(delay)
	for i in segs.size():
		var m: MeshInstance3D = segs[i]
		tw.tween_callback(func(): m.visible = true)
		tw.tween_interval(0.05)
