extends Node3D
## Mars: Olympus Mons erupts after the first boss falls.
##
## 1. A short cutscene: the camera turns to the shield volcano on the horizon,
##    the summit blows (flash, a column of ash and fire, glowing bombs arcing
##    out), the shock rolls in and the sky goes dark red.
## 2. Lava bombs rain on the outpost: a red ring marks each landing spot for
##    1.6 s, then a burning rock comes down, explodes and leaves a burning
##    pool. They get more frequent the longer you take.
## 3. A lava flow pours down the route behind you at a jog: fall behind it
##    and you burn. It stops short of the uplink mast.
## The host decides bombs and damage (level.gd relays them); everything else
## runs the same on every peer from the same start.

const Fx = preload("res://scripts/fx/fx.gd")
const Builder = preload("res://scripts/level/level_builder.gd")

var level: Node
var start_progress := 0.0
var front := -1.0 # lava front, metres along the route (-1: not flowing yet)
const FLOW_DELAY := 9.0
const FLOW_SPEED := 2.3
var _t := 0.0
var _bomb_cd := 4.0
var _hurt_cd := 0.0
var _lava_mi: MeshInstance3D
var _lava_mat: ShaderMaterial
var _front_fx: Node3D
var _mesh_cd := 0.0
var _warned := 0.0
var _pools: Array = [] # host: [pos, time left]
var running := false


func begin(lvl: Node, from_progress: float) -> void:
	level = lvl
	start_progress = from_progress
	name = "Eruption"
	await _cutscene()
	running = true
	level.hud.set_objective("OLYMPUS MONS IS ERUPTING - outrun the lava to the uplink mast!")
	level.hud.show_center("OUTRUN THE LAVA", 3.0)
	_build_lava()


func volcano_top() -> Vector3:
	if level.has_meta("volcano_top"):
		return level.get_meta("volcano_top")
	var me = level.local_player
	var at: Vector3 = me.global_position if me and is_instance_valid(me) else Vector3.ZERO
	return at + Vector3(-1100.0, 200.0, -900.0)


# ---------------------------------------------------------------- cutscene

func _cutscene() -> void:
	var top := volcano_top()
	_summit_blast(top) # the plume stays on the horizon for the rest of the chapter
	_darken_sky()
	var skip: bool = (Game.cmd.has("skipcutscene") and not Game.cmd.has("eruptioncine")) or (DisplayServer.get_name() == "headless" and not Game.cmd.has("forcecutscene"))
	if skip:
		return
	level.cinematic = true
	var fog0: float = level.get("_fog_base")
	level.create_tween().tween_property(level, "_fog_base", fog0 * 0.15, 1.0)
	var me = level.local_player
	var here: Vector3 = me.global_position if me and is_instance_valid(me) else Vector3.ZERO
	# A crane shot high over the outpost (clear of every wall and roof),
	# rising as it pushes in toward the mountain.
	var to_v := Vector3(top.x - here.x, 0.0, top.z - here.z).normalized()
	var eye: Vector3 = here + Vector3.UP * 38.0 - to_v * 25.0
	var cam := Camera3D.new()
	cam.far = 8000.0
	cam.fov = 55.0
	add_child(cam)
	cam.global_position = eye
	cam.look_at(top + Vector3.UP * 60.0, Vector3.UP)
	cam.current = true
	var crane := create_tween()
	crane.tween_method(_crane_step.bind(cam, eye, here + Vector3.UP * 75.0 + to_v * 30.0, top + Vector3.UP * 80.0), 0.0, 1.0, 6.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	for top_bar in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if top_bar else Control.PRESET_BOTTOM_WIDE)
		if top_bar:
			bar.offset_bottom = 90
		else:
			bar.offset_top = -90
		layer.add_child(bar)
	var sub := Label.new()
	sub.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	sub.offset_top = -80
	sub.offset_bottom = -20
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 22)
	layer.add_child(sub)
	var flash := ColorRect.new()
	flash.color = Color(1.0, 0.75, 0.45, 0.0)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(flash)
	sub.text = "VESPER: The ground... it's moving. Look at the mountain!"
	Sfx.play_ui("swarm_roar", -14.0)
	var tw := create_tween()
	tw.tween_property(cam, "fov", 30.0, 6.0).set_trans(Tween.TRANS_SINE)
	await get_tree().create_timer(1.6).timeout
	var ft := create_tween()
	ft.tween_property(flash, "color:a", 0.55, 0.08)
	ft.tween_property(flash, "color:a", 0.0, 1.2)
	Sfx.play_ui("explosion", 6.0)
	sub.text = ""
	await get_tree().create_timer(1.4).timeout
	Sfx.play_ui("explosion", 10.0)
	Sfx.play_ui("slam", 6.0)
	sub.text = "COMMAND: Seismic spike off the scale. Olympus Mons just blew its top!"
	for k in 8: # the shockwave arrives: the camera shudders
		cam.h_offset = randf_range(-0.6, 0.6)
		cam.v_offset = randf_range(-0.5, 0.5)
		await get_tree().create_timer(0.07).timeout
	cam.h_offset = 0.0
	cam.v_offset = 0.0
	await get_tree().create_timer(1.6).timeout
	sub.text = "ROOK: Burning rock coming down everywhere - and lava behind us. MOVE! Get to the mast!"
	# Swing back round to where we're headed.
	var ahead: Vector3 = Builder.point_at(level.path, minf(start_progress + 40.0, float(level.info["length"])))
	crane.kill() # hand over to the swing back down
	var tw2 := create_tween()
	tw2.tween_method(_pan_step.bind(cam, top + Vector3.UP * 80.0, ahead + Vector3.UP * 2.0), 0.0, 1.0, 2.2).set_trans(Tween.TRANS_SINE)
	tw2.parallel().tween_property(cam, "fov", 60.0, 2.2)
	await get_tree().create_timer(2.8).timeout
	if me and is_instance_valid(me) and me.camera:
		me.camera.current = true
	layer.queue_free()
	cam.queue_free()
	level.cinematic = false
	level.create_tween().tween_property(level, "_fog_base", fog0 * 1.25, 3.0) # ash in the air


## The summit blows: a flash, a fire fountain, a towering ash column and a
## ring of shock spreading over the shield. Built at horizon scale.
func _summit_blast(top: Vector3) -> void:
	var holder := Node3D.new()
	holder.name = "Plume"
	level.add_child(holder)
	holder.global_position = top
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.45, 0.1)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.4, 0.05)
	glow.emission_energy_multiplier = 6.0
	glow.disable_fog = true # far out on the horizon: the haze would hide it
	var ash := StandardMaterial3D.new()
	ash.disable_fog = true
	ash.albedo_color = Color(0.16, 0.12, 0.11)
	ash.roughness = 1.0
	ash.emission_enabled = true
	ash.emission = Color(0.5, 0.12, 0.03) # lit from inside by the fire
	ash.emission_energy_multiplier = 0.6
	# The ash column: stacked billows rising and swelling over ~8 s.
	for k in 9:
		var b := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 1.7
		sm.radial_segments = 16
		sm.rings = 8
		b.mesh = sm
		b.material_override = ash
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(b)
		b.position = Vector3(randf_range(-20, 20), 10.0, randf_range(-20, 20))
		b.scale = Vector3.ONE * 10.0
		var r := 60.0 + k * 14.0
		var tw := b.create_tween().set_parallel(true)
		tw.tween_property(b, "position", Vector3(randf_range(-60, 60) * (k / 8.0), 40.0 + k * 75.0, randf_range(-60, 60) * (k / 8.0)), 6.0 + k * 0.6).set_delay(1.6 + k * 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "scale", Vector3(r, r * 0.8, r), 6.0 + k * 0.6).set_delay(1.6 + k * 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# The fire fountain at the vent.
	var fountain := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 0.4
	cm.height = 1.0
	fountain.mesh = cm
	fountain.material_override = glow
	holder.add_child(fountain)
	fountain.scale = Vector3(1, 0.01, 1)
	var fw := fountain.create_tween()
	fw.tween_interval(1.6)
	fw.tween_property(fountain, "scale", Vector3(70, 240, 70), 1.2).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	fw.parallel().tween_property(fountain, "position:y", 120.0, 1.2).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	fw.tween_property(fountain, "scale", Vector3(45, 160, 45), 4.0)
	fw.parallel().tween_property(fountain, "position:y", 80.0, 4.0)
	# Glowing bombs flung out in arcs.
	for k in 18:
		var bomb := MeshInstance3D.new()
		var bs := SphereMesh.new()
		bs.radius = 1.0
		bs.height = 2.0
		bomb.mesh = bs
		bomb.material_override = glow
		holder.add_child(bomb)
		bomb.scale = Vector3.ONE * randf_range(6.0, 14.0)
		var dir := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
		var far := randf_range(250.0, 600.0)
		var peak := randf_range(250.0, 450.0)
		var dur := randf_range(3.5, 5.5)
		var delay := 1.7 + randf() * 1.2
		bomb.visible = false
		var bt := bomb.create_tween()
		bt.tween_interval(delay)
		bt.tween_callback(func(): bomb.visible = true)
		bt.tween_method(_arc_step.bind(bomb, dir * far, peak), 0.0, 1.0, dur)
		bt.tween_callback(bomb.queue_free)
	# The shock ring rolling down the flanks.
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 48
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(1.0, 0.85, 0.7, 0.6)
	rm.disable_fog = true
	ring.material_override = rm
	holder.add_child(ring)
	ring.position.y = -60.0
	ring.scale = Vector3.ONE
	ring.visible = false
	var rt := ring.create_tween()
	rt.tween_interval(1.7)
	rt.tween_callback(func(): ring.visible = true)
	rt.tween_property(ring, "scale", Vector3(900, 40, 900), 4.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	rt.parallel().tween_property(rm, "albedo_color:a", 0.0, 4.0)
	rt.tween_callback(ring.queue_free)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.45, 0.15)
	light.omni_range = 1400.0
	light.omni_attenuation = 0.4
	light.light_energy = 0.0
	holder.add_child(light)
	light.position.y = 150.0
	var lt := light.create_tween()
	lt.tween_interval(1.6)
	lt.tween_property(light, "light_energy", 6.0, 0.2)
	lt.tween_property(light, "light_energy", 1.6, 3.0)


func _crane_step(f: float, cam: Camera3D, from: Vector3, to: Vector3, look: Vector3) -> void:
	if is_instance_valid(cam):
		cam.global_position = from.lerp(to, f)
		cam.look_at(look, Vector3.UP)


func _pan_step(f: float, cam: Camera3D, a: Vector3, b: Vector3) -> void:
	if is_instance_valid(cam):
		cam.look_at(a.lerp(b, f), Vector3.UP)


func _arc_step(f: float, node: Node3D, reach: Vector3, peak: float) -> void:
	if is_instance_valid(node):
		node.position = reach * f + Vector3.UP * (peak * 4.0 * f * (1.0 - f))


func _fall_step(f: float, rock: Node3D, from: Vector3, to: Vector3) -> void:
	if not is_instance_valid(rock):
		return
	rock.global_position = from.lerp(to, f * f)
	rock.rotation += Vector3(0.2, 0.3, 0.1)
	if Engine.get_process_frames() % 3 == 0:
		Fx.burst(level.fx_root, rock.global_position, Color(1.0, 0.5, 0.15), 4)


## The sky goes dark rust-red with ash; the light turns a smouldering orange.
func _darken_sky() -> void:
	var env: Environment = level.get("env")
	if env == null:
		return
	var tw := level.create_tween().set_parallel(true)
	if env.fog_enabled:
		tw.tween_property(env, "fog_light_color", Color(0.42, 0.16, 0.08), 8.0)
	tw.tween_property(env, "ambient_light_color", Color(0.7, 0.32, 0.18), 8.0)
	tw.tween_property(env, "background_energy_multiplier", env.background_energy_multiplier * 0.55, 8.0)


# ---------------------------------------------------------------- the flow

## The lava ribbon down the route: rebuilt as the front moves.
func _build_lava() -> void:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void fragment() {
	vec2 uv = UV * vec2(0.25, 0.25);
	float v = n(uv * 3.0 + vec2(0.0, TIME * 0.15)) * 0.6 + n(uv * 9.0 - vec2(TIME * 0.2, 0.0)) * 0.4;
	float crust = smoothstep(0.45, 0.62, v);
	vec3 hot = mix(vec3(1.0, 0.85, 0.3), vec3(1.0, 0.3, 0.02), v);
	ALBEDO = mix(hot * 3.0, vec3(0.08, 0.03, 0.02), crust * 0.85);
}
"""
	_lava_mat = ShaderMaterial.new()
	_lava_mat.shader = sh
	_lava_mi = MeshInstance3D.new()
	_lava_mi.material_override = _lava_mat
	_lava_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lava_mi)
	_front_fx = Node3D.new()
	add_child(_front_fx)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.4, 0.1)
	l.light_energy = 4.0
	l.omni_range = 30.0
	l.position.y = 3.0
	_front_fx.add_child(l)


func _rebuild_lava() -> void:
	if _lava_mi == null or front <= 0.0:
		return
	var hw: float = float(level.builder.half_width) + 6.0 if level.builder else 14.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var d := 0.0
	var step := 4.0
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var first := true
	while true:
		var dd := minf(d, front)
		var c: Vector3 = Builder.point_at(level.path, dd)
		var dir: Vector3 = Builder.dir_at(level.path, dd)
		var side := Vector3(-dir.z, 0, dir.x).normalized() * hw
		var wl := c - side + Vector3.UP * 0.12
		var wr := c + side + Vector3.UP * 0.12
		if not first:
			st.set_uv(Vector2(0, dd - step))
			st.add_vertex(prev_l)
			st.set_uv(Vector2(hw * 2.0, dd - step))
			st.add_vertex(prev_r)
			st.set_uv(Vector2(0, dd))
			st.add_vertex(wl)
			st.set_uv(Vector2(hw * 2.0, dd - step))
			st.add_vertex(prev_r)
			st.set_uv(Vector2(hw * 2.0, dd))
			st.add_vertex(wr)
			st.set_uv(Vector2(0, dd))
			st.add_vertex(wl)
		prev_l = wl
		prev_r = wr
		first = false
		if dd >= front:
			break
		d += step
	_lava_mi.mesh = st.commit()
	_front_fx.global_position = Builder.point_at(level.path, front)


func _process(delta: float) -> void:
	if not running or level == null:
		return
	_t += delta
	var length := float(level.info["length"])
	var stop_at := length - 32.0 # the mast's apron stays clear
	if _t > FLOW_DELAY:
		front = minf(maxf(start_progress - 45.0, 0.0) + (_t - FLOW_DELAY) * FLOW_SPEED, stop_at)
	_mesh_cd -= delta
	if _mesh_cd <= 0.0 and front > 0.0:
		_mesh_cd = 0.4
		_rebuild_lava()
		if randf() < 0.6:
			var fp: Vector3 = Builder.point_at(level.path, front)
			Fx.burst(level.fx_root, fp + Vector3(randf_range(-8, 8), 0.5, randf_range(-8, 8)), Color(1.0, 0.45, 0.1), 12)
	# Close behind you: a warning.
	var me = level.local_player
	if me and is_instance_valid(me) and front > 0.0 and not me.dead:
		var mp: float = Builder.progress_of(level.path, me.global_position)
		_warned -= delta
		if mp - front < 14.0 and _warned <= 0.0:
			_warned = 4.0
			level.hud.show_center("THE LAVA IS RIGHT BEHIND YOU - RUN!", 1.5)
	if multiplayer.is_server():
		_host_tick(delta, length)


func _host_tick(delta: float, length: float) -> void:
	if level.get("_finished"):
		running = false
		return
	if Game.cmd.has("eruptiontest") and int(_t / 5.0) != int((_t - delta) / 5.0):
		print("[eruption] t %.0f front %.1f pools %d players %s" % [_t, front, _pools.size(), str(level.get_players().map(func(p): return "%.0f hp %.0f" % [Builder.progress_of(level.path, p.global_position), p.health]))])
	# Lava bombs: faster the longer it goes on (every ~3.5 s down to ~0.9 s).
	_bomb_cd -= delta
	if _bomb_cd <= 0.0:
		_bomb_cd = maxf(0.9, 3.5 - _t * 0.03) * randf_range(0.7, 1.2)
		var players: Array = level.get_players().filter(func(p): return not p.dead)
		if not players.is_empty():
			var p = players.pick_random()
			var lead: Vector3 = Vector3(p.velocity.x, 0, p.velocity.z) * 1.6
			var off := Vector3(randf_range(-12, 12), 0, randf_range(-12, 12)) if randf() < 0.65 else Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
			var at: Vector3 = p.global_position + lead + off
			at.y = _ground_y(at)
			level.lava_bomb.rpc(at)
			get_tree().create_timer(1.6).timeout.connect(_bomb_hit.bind(at))
	_hurt_cd -= delta
	if _hurt_cd <= 0.0:
		_hurt_cd = 0.5
		for p in level.get_players():
			if p.dead:
				continue
			if front > 0.0 and Builder.progress_of(level.path, p.global_position) < front - 1.0:
				p.receive_damage.rpc_id(p.peer_id, 16.0) # in the flow: it burns fast
			for pool in _pools:
				if (p.global_position - (pool[0] as Vector3)).length() < 2.4:
					p.receive_damage.rpc_id(p.peer_id, 4.0)
		for pool in _pools:
			pool[1] = float(pool[1]) - 0.5
		_pools = _pools.filter(func(pl): return float(pl[1]) > 0.0)
		if front > 0.0:
			for z in level.get_tree().get_nodes_in_group("zombies"):
				if not z.is_dead() and not z.is_boss and Builder.progress_of(level.path, z.global_position) < front - 1.0:
					z.server_damage(60.0)


func _bomb_hit(at: Vector3) -> void:
	if level == null or level.get("_finished"):
		return
	for p in level.get_players():
		if p.dead:
			continue
		var d: float = p.global_position.distance_to(at)
		if d < 4.0:
			p.receive_damage.rpc_id(p.peer_id, lerpf(45.0, 10.0, d / 4.0))
	for z in level.get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and z.global_position.distance_to(at) < 4.5:
			z.server_damage(220.0)
	_pools.append([at, 6.0])
	level.report_noise(at)


func _ground_y(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 30.0, at + Vector3.DOWN * 30.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else at.y


## Everyone: one bomb coming down at `at`, landing 1.6 s from now.
func bomb_visual(at: Vector3) -> void:
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = Color(1.0, 0.25, 0.05, 0.0)
	var mark := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 3.3
	tm.outer_radius = 3.8
	tm.rings = 32
	mark.mesh = tm
	mark.material_override = glow
	level.fx_root.add_child(mark)
	mark.global_position = at + Vector3.UP * 0.08
	mark.scale = Vector3(1, 0.05, 1)
	var mt := mark.create_tween().set_parallel(true)
	mt.tween_property(glow, "albedo_color:a", 0.85, 0.4)
	mt.tween_property(mark, "scale", Vector3(0.35, 0.05, 0.35), 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	mt.chain().tween_callback(mark.queue_free)
	# The rock: from high up and off to one side, trailing fire.
	var rock := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.7
	sm.height = 1.3
	sm.radial_segments = 8
	sm.rings = 5
	rock.mesh = sm
	var hot := StandardMaterial3D.new()
	hot.albedo_color = Color(0.25, 0.08, 0.04)
	hot.emission_enabled = true
	hot.emission = Color(1.0, 0.4, 0.05)
	hot.emission_energy_multiplier = 4.0
	rock.material_override = hot
	level.fx_root.add_child(rock)
	var from := at + Vector3(randf_range(-30, 30), 70.0, randf_range(-30, 30))
	rock.global_position = from
	var rt := rock.create_tween()
	rt.tween_method(_fall_step.bind(rock, from, at), 0.0, 1.0, 1.6)
	rt.tween_callback(func():
		if is_instance_valid(rock):
			rock.queue_free()
		Fx.explosion(level.fx_root, at)
		Sfx.play_3d("explosion", at, 6.0, 0.1, 120.0)
		var fire: Node3D = Fx.fire(level.fx_root, at, 1.6)
		if fire:
			get_tree().create_timer(6.0).timeout.connect(fire.queue_free)
		var me = level.local_player
		if me and is_instance_valid(me) and me.global_position.distance_to(at) < 14.0:
			me.shake = maxf(me.shake, 1.6))
	Sfx.play_3d("rocket_fire", from, -2.0, 0.2, 200.0)
