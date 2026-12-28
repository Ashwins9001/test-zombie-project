extends Node3D
## Dev tool: renders the first-person view model - every weapon at rest and
## part-way through its inspect, the knife combo and the helmet-switch arm -
## to PNGs, then quits.  Run windowed:
##   godot tools/viewmodel_preview.tscn -- --vm_out=C:/some/folder [--vm_only=rifle]

const ViewModel = preload("res://scripts/weapons/view_model.gd")
const Mat = preload("res://scripts/fx/materials.gd")

var cam: Camera3D
var vm: Node3D
var out_dir := "user://vm_preview"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vm_out="):
			out_dir = a.substr(9)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.09, 0.1, 0.11)
	env.ambient_light_color = Color(0.55, 0.58, 0.62)
	env.ambient_light_energy = 1.4
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_energy = 1.6
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 95.0
	cam.near = 0.02
	add_child(cam)
	cam.current = true
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.3, 0.4, 0.2)
	lamp.light_energy = 2.5
	lamp.omni_range = 4.0
	cam.add_child(lamp)
	vm = ViewModel.new()
	cam.add_child(vm)
	_run()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


var ads := false


func _step(seconds: float) -> void:
	# Advance the view model by fixed steps so poses are repeatable.
	var t := 0.0
	while t < seconds:
		vm.update(1.0 / 60.0, 0.0, false, true, 5.0, ads)
		t += 1.0 / 60.0


func _shot(name: String) -> void:
	await _frames(3)
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))


func _run() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vm_only="):
			only = a.substr(10)
	var ids := ["pistol", "revolver", "smg", "shotgun", "auto_shotgun", "rifle", "sniper", "rocket", "chainsword"]
	if only == "akimbo":
		for id in ["akimbo_smg", "akimbo_revolver"]:
			vm.set_weapon(id)
			_step(1.0)
			await _shot(id + "_idle")
			vm.on_fire()
			_step(0.02)
			await _shot(id + "_fire1")
			_step(0.3)
			vm.on_fire()
			_step(0.02)
			await _shot(id + "_fire2")
			_step(0.5)
			vm.on_reload(2.5)
			_step(0.8)
			await _shot(id + "_reload")
			_step(2.5)
		vm.set_weapon("rifle")
		_step(1.0)
		ads = true
		_step(1.0)
		await _shot("rifle_ads")
		get_tree().quit()
		return
	if only == "swings":
		vm.set_weapon("chainsword")
		_step(1.0)
		for c in 4:
			vm.on_swing()
			var tt: float = vm.SWING_TIME[vm.swing_index()]
			var prev := 0.0
			for f in [0.2, 0.42, 0.62]:
				_step((f - prev) * tt)
				prev = f
				await _shot("swing%d_%.2f" % [c, f])
			_step((1.0 - prev) * tt + 0.05)
		get_tree().quit()
		return
	for id in ids:
		if only != "" and id != only:
			continue
		vm.set_weapon(id)
		_step(1.0)
		await _shot(id + "_0_idle")
		vm.inspect()
		var times := [0.8, 1.4, 2.2]
		var last := 0.0
		for t in times:
			_step(t - last)
			last = t
			await _shot("%s_inspect_%.1f" % [id, t])
		_step(3.5)
		vm.on_fire()
		_step(0.6)
		vm.on_reload(2.5)
		var rl := 0.0
		for rt in [0.3, 0.75, 1.15, 1.6, 2.05]:
			_step(rt - rl)
			rl = rt
			await _shot("%s_reload_%.2f" % [id, rt])
		_step(1.5)
	vm.set_weapon("rifle")
	_step(1.0)
	for combo in 2:
		vm.on_melee()
		for t in [0.1, 0.2, 0.28]:
			_step(t if t == 0.1 else 0.09 if t == 0.2 else 0.08)
			await _shot("melee%d_%.2f" % [combo, t])
		_step(0.6)
	vm.on_helmet_switch()
	_step(0.3)
	await _shot("helmet_arm")
	get_tree().quit()
