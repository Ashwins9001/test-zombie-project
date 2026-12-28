extends Node3D
## The first-person weapon you see in your hands: the gun, gloved hands and
## sleeves, all built from simple shapes, with procedural animation: walk bob,
## mouse sway, recoil kick, reload dip, melee, weapon switch, sprint, slide tilt
## and aim-down-sights (the gun swings up to the centre of the screen so you
## look through its sights).
##
## Attach to the player's camera. Call set_weapon(id), then the on_*() hooks
## and update() every frame.
##
## display = true builds just the weapon (no hands, normal render layer, no
## animation). Used for gun racks, pickups and the gun other players hold.

const Mat = preload("res://scripts/fx/materials.gd")
const LAYER := 2 # rendered on visual layer 2 so the flashlight can skip it

var display := false
var weapon_id := ""
var sleeve_mat: Material
var gun: Node3D
var muzzle: Node3D
var flash: Node3D
var flash_light: OmniLight3D
var sight_height := 0.05 # how far the sight line sits above the gun's origin

# Special-weapon parts animated from the outside
var glow_mat: StandardMaterial3D # lance coil / sword edge / furnace pilot
var saw_chain: Node3D # (unused, kept for compatibility)
var _chain := {} # running chainsaw teeth: see _build_chain
var _knife: Node3D
var _melee := 0.0
var flame_particles: CPUParticles3D
var flame_light: OmniLight3D

var _kick := 0.0
var _sway := Vector2.ZERO
var _bob := 0.0
var _reload_total := 0.0
var _reload_left := 0.0
var _shove := 0.0
var _switch := 0.0
var _sprint := 0.0
var _slide := 0.0
var _crouch := 0.0
var _retract := 0.0
var _flash_time := 0.0
var _ads := 0.0
var _charge := 0.0
var _sawing := false
var _swing := 0.0


func set_weapon(id: String) -> void:
	if id == weapon_id:
		return
	weapon_id = id
	_switch = 1.0
	if gun:
		gun.queue_free()
	gun = Node3D.new()
	add_child(gun)
	glow_mat = null
	saw_chain = null
	_chain = {}
	flame_particles = null
	_build(id)


func on_fire() -> void:
	_kick = 1.0
	_flash_time = 0.05
	if flash:
		flash.rotation.z = randf() * TAU


func on_reload(duration: float) -> void:
	_reload_total = duration
	_reload_left = duration


func cancel_reload() -> void:
	_reload_left = 0.0


func on_shove() -> void:
	_shove = 1.0


func on_swing() -> void:
	_swing = 1.0


## Quick melee (tap R): a combat knife slashes across the screen.
func on_melee() -> void:
	_melee = 1.0
	if _knife == null and not display:
		_build_knife()


func on_mouse_motion(rel: Vector2) -> void:
	_sway += rel * 0.0006 * (1.0 - _ads * 0.8)


## 0..1 charge for the Breaker Blade (makes the edge glow and pulls it back).
func set_charge(c: float) -> void:
	_charge = c


func set_sawing(on: bool) -> void:
	_sawing = on


func set_flame(on: bool) -> void:
	if flame_particles:
		flame_particles.emitting = on
		flame_light.light_energy = 4.0 if on else 0.0


## How far into aim-down-sights the gun is (0 = hip, 1 = fully aimed).
func ads_amount() -> float:
	return _ads


## speed: horizontal move speed. wall_dist: metres to a wall in front (pulls the gun back).
## aiming: holding aim. sliding / crouching: lower and tilt the gun.
func update(delta: float, speed: float, sprinting: bool, on_floor: bool, wall_dist: float,
		aiming: bool = false, sliding: bool = false, crouching: bool = false) -> void:
	if gun == null:
		return
	_kick = move_toward(_kick, 0.0, delta * 7.0)
	_shove = move_toward(_shove, 0.0, delta * 3.5)
	_swing = move_toward(_swing, 0.0, delta * 3.2)
	_melee = move_toward(_melee, 0.0, delta / 0.38)
	_switch = move_toward(_switch, 0.0, delta * 3.0)
	_sprint = move_toward(_sprint, 1.0 if sprinting and not aiming else 0.0, delta * 6.0)
	_slide = move_toward(_slide, 1.0 if sliding else 0.0, delta * 7.0)
	_crouch = move_toward(_crouch, 1.0 if crouching else 0.0, delta * 6.0)
	_ads = move_toward(_ads, 1.0 if aiming else 0.0, delta / 0.18) # 0.18 s to raise the sights
	_retract = lerpf(_retract, clampf(1.0 - (wall_dist - 0.4) / 0.6, 0.0, 1.0), delta * 10.0)
	_sway = _sway.lerp(Vector2.ZERO, delta * 8.0)
	_sway = _sway.clamp(Vector2(-0.08, -0.08), Vector2(0.08, 0.08))
	if on_floor and speed > 0.5 and not sliding:
		_bob += delta * speed * 1.7
	var ads_e := _ads * _ads * (3.0 - 2.0 * _ads) # smoothstep
	var bob_amt := minf(speed / 6.0, 1.5) * (1.0 - ads_e * 0.85)
	var bob := Vector3(sin(_bob) * 0.012, -absf(cos(_bob)) * 0.014, 0.0) * bob_amt

	var reload := 0.0
	if _reload_left > 0.0:
		_reload_left -= delta
		reload = sin(clampf(1.0 - _reload_left / _reload_total, 0.0, 1.0) * PI)
	var shove_curve := sin(_shove * PI)
	var swing_curve := sin(_swing * PI)
	var melee_k := 1.0 - _melee # 0 -> 1 through the slash
	var melee_dip := sin(_melee * PI) # gun ducks out of the way

	# Hip position vs. aimed position (sights on the screen centre).
	var hip := Vector3(0.2, -0.2, -0.38)
	var aimed := Vector3(0.0, -sight_height, -0.3)
	var base := hip.lerp(aimed, ads_e)
	# During the raise the gun rolls in and dips slightly, then settles.
	var raise := sin(_ads * PI) * (1.0 if aiming else -0.6)

	var cp := _charge if weapon_id == "breaker" else _charge * 0.15 # only the sword winds back
	position = base + Vector3(
		-_sway.x * 0.5 - shove_curve * 0.12 - _sprint * 0.06 - _slide * 0.05 - swing_curve * 0.25,
		_sway.y * 0.5 - reload * 0.12 - _switch * 0.35 - _sprint * 0.05 - _slide * 0.06 - raise * 0.02 + cp * 0.05,
		_kick * (0.07 - ads_e * 0.03) - shove_curve * 0.18 + _retract * 0.15 + cp * 0.08) + bob
	rotation = Vector3(
		_kick * (0.12 - ads_e * 0.08) - reload * 0.55 + _sway.y + _retract * 0.6 - _sprint * 0.3 + cp * 0.5 - swing_curve * 0.9,
		_sway.x + shove_curve * 0.5 + _sprint * 0.6 + swing_curve * 1.4 - cp * 0.3,
		reload * 0.5 + shove_curve * 0.6 + sin(_bob * 0.5) * 0.02 * bob_amt + raise * 0.22 + _slide * 0.35 + _crouch * 0.05)

	position += Vector3(0.12, -0.28, 0.08) * melee_dip
	rotation.z += melee_dip * 0.5
	if _knife:
		_knife.visible = _melee > 0.0
		if _melee > 0.0:
			# Slash along an arc from upper right to lower left, fast in the middle.
			var e := melee_k * melee_k * (3.0 - 2.0 * melee_k)
			_knife.position = Vector3(lerpf(0.32, -0.28, e), lerpf(0.02, -0.24, e) + sin(e * PI) * 0.06, -0.42 - sin(e * PI) * 0.08)
			_knife.rotation = Vector3(-0.3, lerpf(0.9, -0.6, e), lerpf(-0.9, 0.7, e))
	_flash_time -= delta
	var show_flash := _flash_time > 0.0
	if flash:
		flash.visible = show_flash
	if flash_light:
		flash_light.visible = show_flash
	_animate_specials(delta)


func _animate_specials(delta: float) -> void:
	if glow_mat:
		var e := 1.5
		match weapon_id:
			"breaker":
				e = 0.6 + _charge * 7.0 + sin(Time.get_ticks_msec() * 0.03) * _charge
			"lance":
				e = 1.5 + 0.5 * sin(Time.get_ticks_msec() * 0.01)
			"helion":
				e = 0.8 + _charge * 9.0 + sin(Time.get_ticks_msec() * 0.05) * _charge * 1.5
		glow_mat.emission_energy_multiplier = e
	if not _chain.is_empty():
		# Teeth run round the bar: fast while revving, slowly while swinging.
		var spd := 1.5 if _sawing else (0.5 if _swing > 0.0 else 0.0)
		if spd > 0.0:
			_chain["offset"] = fmod(float(_chain["offset"]) + spd * delta, float(_chain["length"]))
			_place_chain()
		if _sawing:
			gun.position = Vector3(randf_range(-0.003, 0.003), randf_range(-0.003, 0.003), 0)
		else:
			gun.position = Vector3.ZERO


# ---------------------------------------------------------------- model building

func _build(id: String) -> void:
	var dark_metal := Mat.surface("rusty_metal_02", 0.6, Color(0.32, 0.32, 0.34), 0.7, 0.85)
	var polymer := Mat.surface("concrete_wall_008", 0.3, Color(0.13, 0.13, 0.13), 0.85)
	var wood := Mat.surface("weathered_planks", 0.5, Color(0.65, 0.42, 0.25), 0.8)
	var steel := Mat.flat(Color(0.5, 0.5, 0.52), 0.3, 1.0)
	var grip := Vector3(0, -0.07, 0.06)
	var fore := Vector3(0, -0.05, -0.22)
	var length := 0.5
	sight_height = 0.05
	match id:
		"pistol":
			length = 0.2
			sight_height = 0.045
			_part(Vector3(0.035, 0.04, 0.2), Vector3(0, 0.015, -0.06), dark_metal) # slide
			_part(Vector3(0.032, 0.03, 0.17), Vector3(0, -0.015, -0.05), polymer) # frame
			_part(Vector3(0.03, 0.11, 0.045), Vector3(0, -0.07, 0.02), polymer, Vector3(0.2, 0, 0)) # grip
			_part(Vector3(0.006, 0.012, 0.008), Vector3(0, 0.04, -0.15), steel) # front sight
			_part(Vector3(0.02, 0.012, 0.008), Vector3(0, 0.04, 0.03), steel) # rear sight
			grip = Vector3(0, -0.08, 0.025)
			fore = grip + Vector3(-0.01, 0.0, 0.01)
		"revolver":
			length = 0.28
			sight_height = 0.04
			_cyl(0.012, 0.2, Vector3(0, 0.02, -0.16), steel)
			_cyl(0.028, 0.05, Vector3(0, 0.005, -0.03), steel)
			_part(Vector3(0.03, 0.05, 0.09), Vector3(0, 0.005, -0.02), steel)
			_part(Vector3(0.006, 0.014, 0.01), Vector3(0, 0.035, -0.25), steel)
			_part(Vector3(0.032, 0.11, 0.045), Vector3(0, -0.065, 0.04), wood, Vector3(0.35, 0, 0))
			grip = Vector3(0, -0.08, 0.05)
			fore = grip + Vector3(-0.01, 0.0, 0.01)
		"smg":
			length = 0.42
			sight_height = 0.075
			_part(Vector3(0.045, 0.07, 0.3), Vector3(0, 0.0, -0.08), polymer)
			_cyl(0.012, 0.14, Vector3(0, 0.01, -0.29), dark_metal)
			_part(Vector3(0.03, 0.17, 0.04), Vector3(0, -0.11, -0.12), dark_metal, Vector3(-0.1, 0, 0)) # magazine
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.07, 0.03), polymer, Vector3(0.25, 0, 0))
			_part(Vector3(0.025, 0.04, 0.18), Vector3(0, 0.0, 0.14), polymer) # stock
			_part(Vector3(0.03, 0.03, 0.06), Vector3(0, 0.05, -0.04), dark_metal) # sight
			grip = Vector3(0, -0.08, 0.04)
			fore = Vector3(0, -0.04, -0.2)
		"shotgun", "auto_shotgun":
			length = 0.75
			sight_height = 0.05
			_cyl(0.017, 0.62, Vector3(0, 0.025, -0.35), dark_metal) # barrel
			_cyl(0.015, 0.45, Vector3(0, -0.012, -0.27), dark_metal) # tube magazine
			_part(Vector3(0.05, 0.075, 0.2), Vector3(0, 0.0, -0.02), dark_metal) # receiver
			var pump_mat := wood if id == "shotgun" else polymer
			_part(Vector3(0.055, 0.055, 0.16), Vector3(0, -0.01, -0.3), pump_mat) # pump
			_part(Vector3(0.04, 0.1, 0.05), Vector3(0, -0.07, 0.08), pump_mat, Vector3(0.3, 0, 0))
			_part(Vector3(0.045, 0.08, 0.26), Vector3(0, -0.03, 0.22), pump_mat, Vector3(-0.08, 0, 0)) # stock
			_part(Vector3(0.008, 0.012, 0.008), Vector3(0, 0.046, -0.64), steel) # bead sight
			grip = Vector3(0, -0.09, 0.08)
			fore = Vector3(0, -0.04, -0.3)
		"rifle":
			length = 0.7
			sight_height = 0.07
			_part(Vector3(0.05, 0.08, 0.32), Vector3(0, 0.0, -0.05), dark_metal) # receiver
			_part(Vector3(0.06, 0.07, 0.22), Vector3(0, 0.0, -0.3), polymer) # handguard
			_cyl(0.012, 0.25, Vector3(0, 0.005, -0.5), dark_metal)
			_part(Vector3(0.035, 0.19, 0.06), Vector3(0, -0.12, -0.1), dark_metal, Vector3(-0.25, 0, 0)) # curved mag
			_part(Vector3(0.035, 0.11, 0.045), Vector3(0, -0.08, 0.06), polymer, Vector3(0.3, 0, 0))
			_part(Vector3(0.045, 0.09, 0.24), Vector3(0, -0.02, 0.23), polymer) # stock
			# Red-dot sight: a hollow frame with a glowing dot in the middle.
			_part(Vector3(0.036, 0.006, 0.07), Vector3(0, 0.048, -0.06), dark_metal)
			_part(Vector3(0.036, 0.006, 0.07), Vector3(0, 0.092, -0.06), dark_metal)
			_part(Vector3(0.006, 0.05, 0.07), Vector3(-0.018, 0.07, -0.06), dark_metal)
			_part(Vector3(0.006, 0.05, 0.07), Vector3(0.018, 0.07, -0.06), dark_metal)
			_part(Vector3(0.004, 0.004, 0.002), Vector3(0, 0.07, -0.09), Mat.emissive(Color(1.0, 0.15, 0.1), 6.0))
			grip = Vector3(0, -0.09, 0.06)
			fore = Vector3(0, -0.04, -0.3)
		"sniper":
			length = 0.9
			sight_height = 0.085
			_cyl(0.014, 0.55, Vector3(0, 0.02, -0.5), dark_metal)
			_part(Vector3(0.055, 0.08, 0.7), Vector3(0, -0.02, -0.1), wood) # stock/body
			_cyl(0.022, 0.3, Vector3(0, 0.085, -0.08), dark_metal) # scope
			_cyl(0.028, 0.05, Vector3(0, 0.085, -0.23), dark_metal)
			_cyl(0.026, 0.05, Vector3(0, 0.085, 0.06), dark_metal)
			_part(Vector3(0.012, 0.03, 0.04), Vector3(0.03, 0.02, 0.02), steel) # bolt
			grip = Vector3(0, -0.08, 0.08)
			fore = Vector3(0, -0.06, -0.3)
		"lance":
			length = 0.62
			glow_mat = Mat.emissive(Color(0.3, 0.85, 1.0), 1.5).duplicate()
			var white := Mat.flat(Color(0.75, 0.77, 0.8), 0.25, 0.6)
			_part(Vector3(0.06, 0.09, 0.42), Vector3(0, 0.0, -0.08), white) # body
			_part(Vector3(0.07, 0.03, 0.3), Vector3(0, 0.06, -0.1), dark_metal) # top rail
			for i in 5: # glowing coils around the barrel
				_cyl(0.034, 0.018, Vector3(0, 0.0, -0.32 - i * 0.05), glow_mat)
			_cyl(0.02, 0.3, Vector3(0, 0.0, -0.42), dark_metal)
			_part(Vector3(0.05, 0.05, 0.12), Vector3(0, -0.06, 0.1), glow_mat) # energy cell
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.08, 0.02), polymer, Vector3(0.25, 0, 0))
			grip = Vector3(0, -0.09, 0.03)
			fore = Vector3(0, -0.05, -0.26)
		"ripsaw":
			length = 0.55
			var yellow := Mat.surface("rusty_metal_02", 0.6, Color(0.75, 0.55, 0.12), 0.6, 0.5)
			_cyl(0.045, 0.5, Vector3(0, 0.03, -0.2), dark_metal) # launcher tube
			_cyl(0.05, 0.08, Vector3(0, 0.03, -0.44), dark_metal)
			_part(Vector3(0.1, 0.12, 0.26), Vector3(0, -0.02, 0.0), yellow) # engine housing
			_part(Vector3(0.02, 0.07, 0.5), Vector3(0, -0.12, -0.32), steel) # saw bar under the tube
			_build_chain(-0.08, -0.57, -0.157, -0.083, 24)
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.09, 0.1), polymer, Vector3(0.25, 0, 0))
			grip = Vector3(0, -0.1, 0.1)
			fore = Vector3(0, 0.02, -0.25)
		"furnace":
			length = 0.6
			var tank := Mat.surface("rusty_metal_02", 0.8, Color(0.55, 0.15, 0.1), 0.6, 0.6)
			_cyl(0.022, 0.5, Vector3(0, 0.0, -0.3), dark_metal) # nozzle pipe
			_cyl(0.035, 0.08, Vector3(0, 0.0, -0.55), dark_metal)
			_cyl(0.055, 0.28, Vector3(0, -0.09, -0.05), tank) # fuel tank
			_part(Vector3(0.05, 0.06, 0.2), Vector3(0, 0.0, 0.02), dark_metal)
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.07, 0.08), polymer, Vector3(0.25, 0, 0))
			glow_mat = Mat.emissive(Color(0.3, 0.6, 1.0), 2.0).duplicate()
			_part(Vector3(0.012, 0.012, 0.02), Vector3(0, -0.03, -0.6), glow_mat) # pilot light
			grip = Vector3(0, -0.08, 0.08)
			fore = Vector3(0, -0.03, -0.32)
		"breaker":
			length = 1.0
			glow_mat = Mat.emissive(Color(1.0, 0.45, 0.15), 0.6).duplicate()
			_part(Vector3(0.012, 0.09, 0.85), Vector3(0, 0.02, -0.5), Mat.flat(Color(0.6, 0.62, 0.66), 0.2, 1.0)) # blade
			_part(Vector3(0.014, 0.02, 0.85), Vector3(0, 0.075, -0.5), glow_mat) # glowing edge
			_part(Vector3(0.05, 0.03, 0.12), Vector3(0, 0.0, -0.05), dark_metal) # guard
			_cyl(0.022, 0.18, Vector3(0, -0.02, 0.06), polymer) # handle
			_part(Vector3(0.04, 0.04, 0.05), Vector3(0, 0.0, 0.17), glow_mat) # power core pommel
			grip = Vector3(0, -0.04, 0.05)
			fore = Vector3(0, -0.04, 0.12)
		"chainsword":
			# Two-handed greatsword: a long toothed bar with a chain running round it.
			length = 1.25
			var bar := Mat.flat(Color(0.35, 0.36, 0.38), 0.3, 1.0)
			var trim := Mat.surface("rusty_metal_02", 0.6, Color(0.6, 0.45, 0.15), 0.5, 0.8)
			var red := Mat.flat(Color(0.35, 0.03, 0.02), 0.5, 0.2)
			_part(Vector3(0.025, 0.13, 1.0), Vector3(0, 0.03, -0.62), bar) # blade body
			_part(Vector3(0.03, 0.02, 1.0), Vector3(0, 0.1, -0.62), trim) # spine
			_part(Vector3(0.03, 0.1, 0.12), Vector3(0, 0.03, -1.16), bar, Vector3(0.6, 0, 0)) # tip
			_build_chain(-0.14, -1.1, -0.05, 0.12, 40)
			_part(Vector3(0.11, 0.14, 0.22), Vector3(0, 0.0, -0.03), trim) # motor housing
			_cyl(0.05, 0.12, Vector3(0.0, 0.0, -0.03), Mat.flat(Color(0.1, 0.1, 0.1), 0.6, 0.5)) # exhaust
			_part(Vector3(0.18, 0.03, 0.05), Vector3(0, 0.03, -0.14), trim) # cross guard
			for k in 3: # blood-red purity seals hanging off the guard
				_part(Vector3(0.025, 0.08, 0.004), Vector3(-0.06 + k * 0.06, -0.04, -0.15), red)
			_cyl(0.022, 0.3, Vector3(0, -0.01, 0.2), polymer) # long two-handed grip
			_part(Vector3(0.05, 0.05, 0.05), Vector3(0, -0.01, 0.37), trim) # pommel
			grip = Vector3(0, -0.04, 0.3)
			fore = Vector3(0, -0.04, 0.12)
			sight_height = 0.0
			if not display:
				gun.rotation = Vector3(0.45, 0.35, -0.3) # held angled up across the body
		"torch":
			# Heavy flamethrower with twin fuel tanks under the barrel.
			length = 0.72
			var tank := Mat.surface("rusty_metal_02", 0.8, Color(0.6, 0.38, 0.08), 0.6, 0.6)
			var hazard := Mat.flat(Color(0.08, 0.08, 0.08), 0.6)
			_cyl(0.03, 0.55, Vector3(0, 0.02, -0.38), dark_metal) # barrel
			_cyl(0.05, 0.12, Vector3(0, 0.02, -0.66), dark_metal) # nozzle shroud
			for x in [-0.045, 0.045]:
				_cyl(0.045, 0.34, Vector3(x, -0.08, -0.12), tank)
				_cyl(0.047, 0.03, Vector3(x, -0.08, -0.06), hazard)
			_part(Vector3(0.07, 0.08, 0.24), Vector3(0, 0.02, 0.02), dark_metal)
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.07, 0.12), polymer, Vector3(0.25, 0, 0))
			glow_mat = Mat.emissive(Color(0.3, 0.6, 1.0), 2.0).duplicate()
			_part(Vector3(0.014, 0.014, 0.02), Vector3(0, -0.03, -0.71), glow_mat) # pilot light
			grip = Vector3(0, -0.08, 0.12)
			fore = Vector3(0, -0.02, -0.34)
		"helion":
			# Charge laser: heavy white body, a row of capacitor rings that glow with charge.
			length = 0.85
			glow_mat = Mat.emissive(Color(1.0, 0.35, 0.25), 1.0).duplicate()
			var shell := Mat.flat(Color(0.82, 0.82, 0.8), 0.3, 0.4)
			_part(Vector3(0.07, 0.1, 0.5), Vector3(0, 0.0, -0.1), shell)
			_part(Vector3(0.05, 0.05, 0.38), Vector3(0, 0.0, -0.55), dark_metal)
			for i in 6:
				_cyl(0.045, 0.02, Vector3(0, 0.0, -0.4 - i * 0.065), glow_mat)
			_cyl(0.018, 0.2, Vector3(0, 0.0, -0.76), dark_metal)
			_part(Vector3(0.03, 0.04, 0.16), Vector3(0, 0.075, -0.1), dark_metal) # sight rail
			_part(Vector3(0.06, 0.06, 0.1), Vector3(0, -0.07, 0.06), glow_mat) # power cell
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.08, 0.0), polymer, Vector3(0.25, 0, 0))
			_part(Vector3(0.05, 0.08, 0.2), Vector3(0, -0.01, 0.22), shell) # stock
			sight_height = 0.095
			grip = Vector3(0, -0.09, 0.01)
			fore = Vector3(0, -0.05, -0.36)
		"rocket":
			# Shoulder-fired tube with a big optic and a warhead poking out.
			length = 0.75
			var olive := Mat.surface("rusty_metal_02", 0.8, Color(0.3, 0.33, 0.22), 0.6, 0.5)
			_cyl(0.07, 1.0, Vector3(0, 0.03, -0.25), olive)
			_cyl(0.08, 0.06, Vector3(0, 0.03, -0.74), dark_metal)
			_cyl(0.08, 0.06, Vector3(0, 0.03, 0.24), dark_metal)
			var tip := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.055
			cone.height = 0.14
			tip.mesh = cone
			_finish(tip, Vector3(0, 0.03, -0.82), Vector3(-PI / 2.0, 0, 0), Mat.flat(Color(0.45, 0.1, 0.06), 0.5, 0.4))
			_part(Vector3(0.04, 0.06, 0.12), Vector3(0.0, 0.13, -0.15), dark_metal) # optic
			_part(Vector3(0.005, 0.005, 0.002), Vector3(0, 0.15, -0.21), Mat.emissive(Color(1.0, 0.2, 0.1), 6.0))
			_part(Vector3(0.035, 0.11, 0.045), Vector3(0, -0.1, 0.0), polymer, Vector3(0.25, 0, 0))
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.09, -0.3), polymer, Vector3(-0.1, 0, 0))
			sight_height = 0.15
			grip = Vector3(0, -0.11, 0.0)
			fore = Vector3(0, -0.11, -0.3)
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.02, -length)
	gun.add_child(muzzle)
	if id == "furnace" or id == "torch":
		_build_flame()
	if id not in ["breaker", "lance", "furnace", "torch", "chainsword"]:
		_build_flash()
	if not display:
		_build_hands(grip, fore)


## A chainsaw chain: `count` teeth spaced evenly around a loop that runs along
## the bar's bottom edge (y0) from z0 out to z1, round a semicircle at the tip,
## back along the top edge (y1) and round the near end. _place_chain() moves
## every tooth `offset` metres along that loop, so advancing the offset each
## frame makes the teeth visibly run round the blade.
func _build_chain(z0: float, z1: float, y0: float, y1: float, count: int) -> void:
	var node := Node3D.new()
	gun.add_child(node)
	var r := (y1 - y0) * 0.5
	var straight := absf(z1 - z0)
	_chain = {"node": node, "teeth": [], "z0": z0, "z1": z1, "y0": y0, "y1": y1, "r": r,
		"straight": straight, "length": 2.0 * straight + TAU * r, "offset": 0.0}
	var dark := Mat.flat(Color(0.2, 0.2, 0.22), 0.35, 0.9)
	var bright := Mat.flat(Color(0.6, 0.6, 0.62), 0.25, 1.0)
	var body_node := gun
	gun = node # _part() builds into `gun`
	for i in count:
		# Alternate big hooked cutters and small links so the motion reads clearly.
		var big := i % 2 == 0
		var t := _part(Vector3(0.03, 0.03 if big else 0.016, 0.022), Vector3.ZERO, bright if big else dark)
		_chain["teeth"].append(t)
	gun = body_node
	_place_chain()


func _place_chain() -> void:
	var teeth: Array = _chain["teeth"]
	var length: float = _chain["length"]
	var straight: float = _chain["straight"]
	var r: float = _chain["r"]
	var z0: float = _chain["z0"]
	var z1: float = _chain["z1"]
	var yc: float = (float(_chain["y0"]) + float(_chain["y1"])) * 0.5
	var half_turn := PI * r
	for i in teeth.size():
		var u := fmod(float(_chain["offset"]) + length * i / teeth.size(), length)
		var p := Vector3.ZERO
		var ang := 0.0 # tooth points outward from the bar
		if u < straight: # bottom edge, moving out to the tip
			p = Vector3(0, yc - r, z0 - u)
			ang = PI
		elif u < straight + half_turn: # round the tip
			var a := (u - straight) / r
			p = Vector3(0, yc - cos(a) * r, z1 - sin(a) * r)
			ang = PI - a
		elif u < 2.0 * straight + half_turn: # top edge, coming back
			p = Vector3(0, yc + r, z1 + (u - straight - half_turn))
			ang = 0.0
		else: # round the near end
			var a := (u - 2.0 * straight - half_turn) / r
			p = Vector3(0, yc + cos(a) * r, z0 + sin(a) * r)
			ang = -a
		var t: Node3D = teeth[i]
		t.position = p
		t.rotation.x = ang


## Combat knife used by the quick melee, built on first use.
func _build_knife() -> void:
	_knife = Node3D.new()
	add_child(_knife)
	var body_node := gun
	gun = _knife
	var steel := Mat.flat(Color(0.7, 0.72, 0.75), 0.2, 1.0)
	var grip_mat := Mat.flat(Color(0.08, 0.08, 0.08), 0.7)
	_part(Vector3(0.01, 0.03, 0.2), Vector3(0, 0.0, -0.14), steel) # blade
	_part(Vector3(0.012, 0.012, 0.2), Vector3(0, 0.016, -0.14), Mat.flat(Color(0.85, 0.87, 0.9), 0.1, 1.0)) # edge glint
	_part(Vector3(0.05, 0.012, 0.02), Vector3(0, 0.0, -0.03), steel) # guard
	_part(Vector3(0.025, 0.03, 0.1), Vector3(0, 0.0, 0.03), grip_mat) # handle
	_blob(Vector3(0, -0.01, 0.03), Vector3(0.05, 0.065, 0.09), Mat.organic(Color(0.07, 0.065, 0.06), 0.4, 0.0, 0.65, 0.0, 3)) # gloved fist
	gun = body_node
	_knife.visible = false

func _build_flash() -> void:
	flash = Node3D.new()
	muzzle.add_child(flash)
	var mat: StandardMaterial3D = Mat.glow(Color(1.0, 0.75, 0.35, 0.9), 6.0).duplicate()
	mat.albedo_texture = Mat.radial_texture(0.5)
	for angle in [0.0, PI / 2.0]:
		var q := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(0.09, 0.22)
		q.mesh = quad
		q.material_override = mat
		q.rotation = Vector3(PI / 2.0, 0, angle)
		q.position.z = -0.06
		_layer(q)
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flash.add_child(q)
	var front := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(0.12, 0.12)
	front.mesh = fq
	front.material_override = mat
	_layer(front)
	flash.add_child(front)
	flash.visible = false
	flash_light = OmniLight3D.new()
	flash_light.light_color = Color(1.0, 0.7, 0.35)
	flash_light.light_energy = 4.0 if not display else 3.0
	flash_light.omni_range = 9.0
	flash_light.visible = false
	muzzle.add_child(flash_light)


func _build_flame() -> void:
	flame_particles = CPUParticles3D.new()
	flame_particles.emitting = false
	flame_particles.amount = 60
	flame_particles.lifetime = 0.45
	flame_particles.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2(0.35, 0.35)
	var m: StandardMaterial3D = Mat.glow(Color(1.0, 0.5, 0.15, 0.9), 4.0).duplicate()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = Mat.radial_texture(0.8)
	m.vertex_color_use_as_albedo = true
	quad.material = m
	flame_particles.mesh = quad
	flame_particles.direction = Vector3(0, 0, -1)
	flame_particles.spread = 9.0
	flame_particles.initial_velocity_min = 13.0
	flame_particles.initial_velocity_max = 17.0
	flame_particles.gravity = Vector3(0, 2.0, 0)
	flame_particles.damping_min = 6.0
	flame_particles.damping_max = 10.0
	flame_particles.scale_amount_min = 0.6
	flame_particles.scale_amount_max = 2.6
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(0.5, 1.0))
	curve.add_point(Vector2(1, 1.6))
	flame_particles.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(0.6, 0.8, 1.0, 1.0))
	grad.add_point(0.15, Color(1.0, 0.75, 0.3, 1.0))
	grad.set_color(grad.get_point_count() - 1, Color(0.3, 0.05, 0.0, 0.0))
	flame_particles.color_ramp = grad
	muzzle.add_child(flame_particles)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.2)
	light.light_energy = 0.0
	light.omni_range = 10.0
	light.position.z = -1.5
	muzzle.add_child(light)
	flame_light = light


## Gloved hands on the grip and the fore-grip, with sleeves reaching off screen.
func _build_hands(grip: Vector3, fore: Vector3) -> void:
	var glove := Mat.organic(Color(0.07, 0.065, 0.06), 0.4, 0.0, 0.65, 0.0, 3)
	var sleeve: Material = sleeve_mat if sleeve_mat else Mat.organic(Color(0.2, 0.22, 0.16), 0.5, 0.1, 0.9, 0.0, 4)
	var r_hand := grip + Vector3(0.012, -0.01, 0.0)
	var l_hand := fore + Vector3(-0.015, -0.025, 0.0)
	_blob(r_hand, Vector3(0.05, 0.07, 0.09), glove)
	_blob(l_hand, Vector3(0.05, 0.065, 0.085), glove)
	var r_elbow := r_hand + Vector3(0.09, -0.16, 0.22)
	var l_elbow := l_hand + Vector3(-0.17, -0.14, 0.2)
	_limb(r_hand + Vector3(0, -0.02, 0.03), r_elbow, 0.035, glove)
	_limb(l_hand + Vector3(0, -0.02, 0.03), l_elbow, 0.035, glove)
	_limb(r_elbow, r_elbow + Vector3(0.1, -0.2, 0.3), 0.055, sleeve)
	_limb(l_elbow, l_elbow + Vector3(-0.12, -0.2, 0.3), 0.055, sleeve)
	_limb(r_hand + Vector3(0, -0.01, 0.06), r_elbow, 0.045, sleeve)
	_limb(l_hand + Vector3(0, -0.01, 0.06), l_elbow, 0.045, sleeve)


func _part(size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	return _finish(mi, pos, rot, mat)


func _cyl(radius: float, length: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = length
	c.radial_segments = 12
	mi.mesh = c
	return _finish(mi, pos, Vector3(PI / 2.0, 0, 0), mat)


func _blob(pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	mi.mesh = s
	_finish(mi, pos, Vector3.ZERO, mat).scale = size


func _limb(a: Vector3, b: Vector3, radius: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = maxf(a.distance_to(b) + radius * 2.0, radius * 2.0)
	mi.mesh = cap
	_finish(mi, (a + b) * 0.5, Vector3.ZERO, mat)
	var y := (b - a).normalized()
	var x := y.cross(Vector3.FORWARD).normalized()
	if x.length() < 0.1:
		x = Vector3.RIGHT
	var z := x.cross(y).normalized()
	mi.basis = Basis(x, y, z)


func _layer(mi: GeometryInstance3D) -> void:
	if not display:
		mi.layers = LAYER


func _finish(mi: MeshInstance3D, pos: Vector3, rot: Vector3, mat: Material) -> MeshInstance3D:
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	_layer(mi)
	if not display:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gun.add_child(mi)
	return mi
