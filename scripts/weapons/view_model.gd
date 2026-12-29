extends Node3D
const Armory = preload("res://data/armory.gd")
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
##
## Blender models (tools/blender/weapons.py -> assets/models/weapons.glb): the
## firearms, the knife and the gloved hands are modelled meshes. Moving parts
## ("<gun>__slide", "__mag", "__bolt", "__pump", "__cylinder", ...) are
## separate meshes in `parts`, animated on top of the whole-gun motion: the
## slide blows back when you fire, magazines drop out and go back in on a
## reload, a shotgun pumps after each shot, and every gun has its own
## INSPECT (V) - a keyframed routine like turning the gun over, a press check,
## spinning a revolver cylinder or working a bolt (see _inspect_track).
## Guns without a model (the special weapons) keep their built-from-boxes look.

const Mat = preload("res://scripts/fx/materials.gd")
const LAYER := 2 # rendered on visual layer 2 so the flashlight can skip it
const Catalog = preload("res://data/catalog.gd")
const MODELS := "res://assets/models/weapons.glb"
static var _glb := {} # node name -> [Mesh, Transform3D], loaded once

var display := false
var weapon_id := ""
var sleeve_mat: Material
var gun_skin: Material # Gunsmith camo (null = factory finish)
var gun_loadout = null # if set, the camo is looked up per weapon in set_weapon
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
var _swing_combo := 3 # so the first click plays swing 0
var _swing_gap := 9.0 # seconds since the last swing ended
var _grinding := false # chain biting into something: violent shake, pushed in
var _gore := 0.0 # 0..1 how much blood is on the blade
var _gore_mats: Array = [] # [material, clean colour] that blood darkens
var _hitstop := 0.0 # a heavy hit freezes the swing for a moment

# Modelled moving parts and the keyframed animations that drive them
var parts := {} # part name ("slide", "mag", ...) -> MeshInstance3D
var _rest := {} # part name -> its rest Transform3D
var _inspect := -1.0 # seconds into the inspect animation (< 0 = not inspecting)
var _inspect_keys: Array = []
var _inspect_sound := 0 # index of the next key whose sound hasn't played
var _blowback := 0.0 # slide / bolt kick after a shot
var _cycle := -1.0 # shotgun pump / sniper bolt cycle after a shot (seconds)
var _reload_sounds := 0
var _melee_combo := 0
var _trail: MeshInstance3D
var _trail_mesh: ImmediateMesh
var _trail_pts: Array = [] # [tip, base, age] in view-model space
var _arm: Node3D # left arm that reaches up to the helmet switch
var _arm_t := -1.0
# Left hand during reloads (modelled gloves only)
var _lh: Node3D
var gun2: Node3D # akimbo: the left-hand gun
var flash2: Node3D
var flash2_light: OmniLight3D
var _flash2_time := 0.0
var _akimbo_side := 0
var _kick1 := 0.0 # akimbo per-gun recoil
var _kick2 := 0.0
var _model_children := 0 # how many of gun's children are the weapon itself (before the hands)
var _lh_rest_pos := Vector3.ZERO
var _lh_rest_rot := Vector3.ZERO
var _l_elbow := Vector3.ZERO
var _l_fore_limb: MeshInstance3D
var _l_sleeve: MeshInstance3D
var _l_upper: MeshInstance3D
var _held := {} # item name -> MeshInstance3D carried in the left hand
var _reload_keys: Array = []
var _spent := false # rocket fired: no warhead until the reload
# Reload "physics": a damped spring the gun body rides on. Each reload beat
# (mag out, mag slapped home, slide racked, shell thumbed in) kicks it, so
# the weapon reacts to the hands instead of floating on a curve.
var _jolt_p := Vector3.ZERO
var _jolt_r := Vector3.ZERO
var _jolt_pv := Vector3.ZERO
var _jolt_rv := Vector3.ZERO
var _mag_dropped := false
var _drops: Array = [] # [node, velocity, spin, age] of spent mags falling out of view
var ads_time := 0.18
var _ads_mult := 1.0
var _knife_sleeve: MeshInstance3D # re-aimed every frame from the wrist to an off-screen shoulder
var _arm_sleeve: MeshInstance3D


func set_weapon(id: String) -> void:
	if id == weapon_id:
		return
	weapon_id = id
	_switch = 1.0
	var cw: Dictionary = Catalog.weapon(id) if id != "" else {}
	swing_scale = float(cw.get("swing", 0.8)) / 0.8 if String(cw.get("kind", "")) == "melee" else 1.0
	_ads_mult = float(cw.get("ads_time", 0.18)) / 0.18 # heavy rifles are slower to shoulder
	if gun:
		gun.queue_free()
	gun = Node3D.new()
	add_child(gun)
	glow_mat = null
	saw_chain = null
	_chain = {}
	flame_particles = null
	_silenced = false
	parts = {}
	_rest = {}
	_gore_mats = []
	_gore = 0.0
	_lh = null
	_held = {}
	_spent = false
	_inspect = -1.0
	_cycle = -1.0
	if gun2:
		gun2.queue_free()
		gun2 = null
	flash2 = null
	if id.begins_with("akimbo_"):
		_build(id.substr(7))
		_build_akimbo(id.substr(7))
	else:
		_build(id)


func on_fire() -> void:
	if gun2:
		# Akimbo: the guns take turns, each kicking on its own.
		_akimbo_side = 1 - _akimbo_side
		_kick = 0.35
		if _akimbo_side == 1:
			_kick2 = 1.0
			_flash2_time = 0.05
			if flash2:
				flash2.rotation.z = randf() * TAU
			return
		_kick1 = 1.0
	else:
		_kick = 1.0
	_flash_time = 0.05
	_blowback = 1.0
	_inspect = -1.0
	if weapon_id == "rocket":
		_spent = true
	if parts.has("pump") or weapon_id == "sniper":
		_cycle = 0.0
	if flash:
		flash.rotation.z = randf() * TAU


func on_reload(duration: float) -> void:
	_reload_total = duration
	_reload_left = duration
	_reload_sounds = 0
	_inspect = -1.0
	_reload_keys = _reload_track(weapon_id) if _lh else []
	_mag_dropped = false


func cancel_reload() -> void:
	_reload_left = 0.0
	_reload_keys = []


func on_shove() -> void:
	_shove = 1.0


## Weapons that use the big combo swing track (greatsword-style).
const BIG_SWINGERS := ["chainsword", "breaker", "cleaver", "sledge", "machete", "arcblade", "stormmaul", "emberglaive"]
var swing_scale := 1.0 # per-weapon swing speed (heavy melee: catalog "swing")


func on_swing() -> void:
	_swing = 1.0
	if weapon_id in BIG_SWINGERS:
		# Chain the next swing of the combo if you keep clicking; a pause resets it.
		_swing_combo = (_swing_combo + 1) % SWINGS.size() if _swing_gap < 0.5 else 0
		_swing_gap = 0.0
		_trail_pts.clear()


## Which swing of the combo is playing (0..3): the player uses it for damage.
func swing_index() -> int:
	return _swing_combo


# Greatsword combo, offsets of the whole weapon over one swing (0..1):
# wind up, a fast cut with a long follow-through, then recover.
const SWINGS := [
	[ # 0: right-to-left horizontal cleave
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.22, Vector3(0.3, 0.1, -0.1), Vector3(0.15, -0.7, -0.5)],
		[0.42, Vector3(-0.3, -0.05, -0.2), Vector3(-0.1, 1.2, 0.9)],
		[0.62, Vector3(-0.38, -0.12, -0.12), Vector3(-0.25, 1.35, 1.1)],
		[1.0, Vector3.ZERO, Vector3.ZERO]],
	[ # 1: backhand rising slash, left to right
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.2, Vector3(-0.25, -0.12, -0.1), Vector3(-0.35, 0.8, 1.1)],
		[0.42, Vector3(0.28, 0.15, -0.2), Vector3(0.4, -1.1, -0.8)],
		[0.62, Vector3(0.35, 0.2, -0.12), Vector3(0.5, -1.25, -1.0)],
		[1.0, Vector3.ZERO, Vector3.ZERO]],
	[ # 2: overhead chop straight down
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.26, Vector3(-0.05, 0.15, -0.1), Vector3(1.0, 0.15, 0.15)],
		[0.46, Vector3(-0.08, -0.28, -0.25), Vector3(-0.9, 0.1, 0.1)],
		[0.66, Vector3(-0.08, -0.32, -0.2), Vector3(-1.05, 0.1, 0.1)],
		[1.0, Vector3.ZERO, Vector3.ZERO]],
	[ # 3: finisher - a big diagonal down-left with the whole body behind it
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.3, Vector3(0.25, 0.2, -0.05), Vector3(0.8, -0.8, -0.9)],
		[0.5, Vector3(-0.3, -0.25, -0.25), Vector3(-0.8, 1.1, 1.0)],
		[0.72, Vector3(-0.36, -0.32, -0.18), Vector3(-0.95, 1.25, 1.15)],
		[1.0, Vector3.ZERO, Vector3.ZERO]],
]
const SWING_TIME := [0.78, 0.78, 0.85, 1.05] # seconds per swing (heavy, deliberate)


## Quick melee (G): a combat knife combo - a backhand slash, then an
## overhand stab - with a blade trail and the gun shoved out of the way.
func on_melee() -> void:
	_melee = 1.0
	_melee_combo = (_melee_combo + 1) % 2
	_inspect = -1.0
	_trail_pts.clear()
	if _knife == null and not display:
		_build_knife()


## V: turn the gun over and look at it (each weapon has its own routine).
func inspect() -> void:
	if display or gun == null or _reload_left > 0.0:
		return
	if _inspect >= 0.0:
		return
	_inspect_keys = _inspect_track(weapon_id)
	_inspect = 0.0
	_inspect_sound = 0


func is_inspecting() -> bool:
	return _inspect >= 0.0


## Y: the left hand reaches up and presses the switch on the side of the
## helmet. Returns the delay until the finger presses it (when the sight
## should actually toggle).
func on_helmet_switch() -> float:
	if display:
		return 0.0
	if _arm == null:
		_build_arm()
	_arm_t = 0.0
	_inspect = -1.0
	return 0.3


func on_mouse_motion(rel: Vector2) -> void:
	_sway += rel * 0.0006 * (1.0 - _ads * 0.8)


## 0..1 charge for the Breaker Blade (makes the edge glow and pulls it back).
## Active camo (Wraith cloak) in first person: the hands and gun turn into a
## faint refractive shimmer, like heat haze bending what's behind them.
var _cloak_on := false
static var _camo_mat: ShaderMaterial = null

func set_cloak(on: bool) -> void:
	if on == _cloak_on and not on:
		return
	_cloak_on = on
	if _camo_mat == null:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, depth_draw_never, cull_back, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	vec2 off = NORMAL.xy * 0.035 + vec2(sin(TIME * 6.0 + VERTEX.y * 60.0), cos(TIME * 5.0 + VERTEX.x * 50.0)) * 0.004;
	vec3 bg = texture(screen_tex, SCREEN_UV + off).rgb;
	ALBEDO = bg + vec3(0.35, 0.3, 0.7) * rim * 0.5;
}
"""
		_camo_mat = ShaderMaterial.new()
		_camo_mat.shader = sh
	for mi in find_children("*", "GeometryInstance3D", true, false):
		var g := mi as GeometryInstance3D
		if on:
			if not g.has_meta("pre_camo"):
				g.set_meta("pre_camo", g.material_override if g.material_override else false)
				g.set_meta("pre_camo_shadow", g.cast_shadow)
			g.material_override = _camo_mat
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif g.has_meta("pre_camo"):
			var prev = g.get_meta("pre_camo")
			g.material_override = prev if prev is Material else null
			g.cast_shadow = g.get_meta("pre_camo_shadow")
			g.remove_meta("pre_camo")
			g.remove_meta("pre_camo_shadow")


func set_charge(c: float) -> void:
	_charge = c


func set_sawing(on: bool) -> void:
	_sawing = on


func set_grinding(on: bool) -> void:
	_grinding = on


## Blood on the blade (chainsword): builds up with every hit, dries off slowly.
func add_gore(amount: float) -> void:
	_gore = minf(1.0, _gore + amount)
	_apply_gore()


func hitstop(seconds: float) -> void:
	_hitstop = seconds


func _apply_gore() -> void:
	for e in _gore_mats:
		var m: StandardMaterial3D = e[0]
		m.albedo_color = (e[1] as Color).lerp(Color(0.28, 0.015, 0.01), _gore * 0.85)
		m.roughness = lerpf(0.4, 0.12, _gore) # wet


## EVA: the gun goes away and a plasma welding torch comes up in a gloved
## hand, its tip spitting a blue-white flame while you hold E on a breach.
var _welder: Node3D
var _weld_flame: MeshInstance3D
var _weld_light: OmniLight3D
func set_welding(on: bool) -> void:
	if on and _welder == null:
		_welder = Node3D.new()
		add_child(_welder)
		_welder.position = Vector3(0.14, -0.13, -0.26)
		_welder.rotation = Vector3(0.2, 0.2, 0.0)
		_welder.scale = Vector3.ONE * 1.7
		var body := Mat.flat(Color(0.85, 0.5, 0.1), 0.4, 0.3)
		var metal := Mat.flat(Color(0.4, 0.42, 0.45), 0.25, 0.9)
		var glove := Mat.flat(Color(0.9, 0.9, 0.88), 0.7, 0.0)
		_cyl_on(_welder, 0.035, 0.22, Vector3(0, 0, 0.05), body)
		_cyl_on(_welder, 0.02, 0.12, Vector3(0, 0.02, -0.12), metal)
		_cyl_on(_welder, 0.01, 0.05, Vector3(0, 0.02, -0.2), metal)
		var grip := MeshInstance3D.new()
		var gb := BoxMesh.new()
		gb.size = Vector3(0.05, 0.11, 0.05)
		grip.mesh = gb
		grip.material_override = body
		grip.position = Vector3(0, -0.07, 0.1)
		grip.rotation.x = 0.3
		_welder.add_child(grip)
		var hand := MeshInstance3D.new()
		var hb := SphereMesh.new()
		hb.radius = 0.055
		hb.height = 0.11
		hand.mesh = hb
		hand.material_override = glove
		hand.position = Vector3(0, -0.06, 0.12)
		hand.scale = Vector3(1.0, 1.2, 1.4)
		_welder.add_child(hand)
		_weld_flame = MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = 0.0
		fm.bottom_radius = 0.012
		fm.height = 0.08
		_weld_flame.mesh = fm
		_weld_flame.material_override = Mat.emissive(Color(0.6, 0.85, 1.0), 12.0)
		_weld_flame.rotation.x = -PI / 2.0
		_weld_flame.position = Vector3(0, 0.02, -0.26)
		_welder.add_child(_weld_flame)
		_weld_light = OmniLight3D.new()
		_weld_light.light_color = Color(0.6, 0.85, 1.0)
		_weld_light.omni_range = 3.0
		_weld_light.position = Vector3(0, 0.02, -0.3)
		_welder.add_child(_weld_light)
		for c in _welder.get_children():
			if c is MeshInstance3D:
				_layer(c)
	if _welder:
		_welder.visible = on
		_weld_flame.visible = on
		_weld_light.light_energy = randf_range(2.0, 4.0) if on else 0.0
		_weld_flame.scale = Vector3.ONE * randf_range(0.7, 1.3)
	if gun:
		gun.visible = not on
	if gun2:
		gun2.visible = not on


func _cyl_on(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	mi.mesh = cm
	mi.material_override = mat
	mi.rotation.x = PI / 2.0
	mi.position = pos
	parent.add_child(mi)


func set_flame(on: bool) -> void:
	if flame_particles:
		flame_particles.emitting = on
		flame_light.light_energy = 4.0 if on else 0.0


## How far into aim-down-sights the gun is (0 = hip, 1 = fully aimed).
## The fitted red dot / holo ("" for irons or a scope). Aimed in, the HUD
## draws its reticle (crosshair.gd) and the little 3D one hides, so it's
## always crisp and dead centre.
var optic_kind := ""
var _reticle_nodes: Array = []

func show_optic_reticle(on: bool) -> void:
	for n in _reticle_nodes:
		if is_instance_valid(n):
			(n as Node3D).visible = on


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
	if _hitstop > 0.0:
		_hitstop -= delta # the blade sticks in for a beat
	else:
		var big := weapon_id in BIG_SWINGERS
		_swing = move_toward(_swing, 0.0, delta * (1.0 / (float(SWING_TIME[_swing_combo]) * swing_scale) if big else 3.2))
		if _swing == 0.0:
			_swing_gap += delta
	if _gore > 0.0 and not _gore_mats.is_empty():
		_gore = maxf(0.0, _gore - delta * 0.008)
		if Engine.get_process_frames() % 30 == 0:
			_apply_gore()
	_melee = move_toward(_melee, 0.0, delta / 0.42)
	_blowback = move_toward(_blowback, 0.0, delta * 14.0)
	_switch = move_toward(_switch, 0.0, delta * 3.0)
	_sprint = move_toward(_sprint, 1.0 if sprinting and not aiming else 0.0, delta * 6.0)
	_slide = move_toward(_slide, 1.0 if sliding else 0.0, delta * 7.0)
	_crouch = move_toward(_crouch, 1.0 if crouching else 0.0, delta * 6.0)
	_ads = move_toward(_ads, 1.0 if aiming else 0.0, delta / (ads_time * _ads_mult)) # 0.18 s to raise the sights (Quickdraw: faster)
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
		var rt := clampf(1.0 - _reload_left / _reload_total, 0.0, 1.0)
		if _reload_keys.is_empty():
			reload = sin(rt * PI)
		else:
			# Hand-animated: snap into the reload pose, hold it steady while the
			# hands work, then bring the gun back up at the end.
			reload = smoothstep(0.0, 0.12, rt) * (1.0 - smoothstep(0.88, 1.0, rt))
		if gun2:
			reload *= 0.15 # akimbo guns animate their own reload below
	# A hand-animated reload tilts the gun up and rolls it towards you so you
	# can watch the magazine well; the old one dips it out of view.
	var dip_y := 0.12
	var dip_x := 0.55
	var roll := 0.5
	if not _reload_keys.is_empty():
		dip_y = -0.1 # raised into view
		dip_x = -0.1
		roll = 0.5
	var shove_curve := sin(_shove * PI)
	var swing_curve := sin(_swing * PI)
	var big_swing := weapon_id in BIG_SWINGERS
	if big_swing:
		swing_curve = 0.0 # the combo track below drives it instead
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
		_sway.y * 0.5 - reload * dip_y - _switch * 0.35 - _sprint * 0.05 - _slide * 0.06 - raise * 0.02 + cp * 0.05,
		_kick * (0.07 - ads_e * 0.03) - shove_curve * 0.18 + _retract * 0.15 + cp * 0.08) + bob
	rotation = Vector3(
		_kick * (0.12 - ads_e * 0.08) - reload * dip_x + _sway.y + _retract * 0.6 - _sprint * 0.3 + cp * 0.5 - swing_curve * 0.9,
		_sway.x + shove_curve * 0.5 + _sprint * 0.6 + swing_curve * 1.4 - cp * 0.3,
		reload * roll + shove_curve * 0.6 + sin(_bob * 0.5) * 0.02 * bob_amt + raise * 0.22 + _slide * 0.35 + _crouch * 0.05)

	if big_swing and _swing > 0.0:
		var sw := _sample(SWINGS[_swing_combo], 1.0 - _swing, {})
		position += sw[0]
		rotation += sw[1]
		var k := 1.0 - _swing
		var cut: Array = SWINGS[_swing_combo]
		if k > float(cut[1][0]) and k < float(cut[3][0]) + 0.05:
			_trail_pts.append([transform * (gun.transform * Vector3(0, 0.03, -1.1)), transform * (gun.transform * Vector3(0, 0.03, -0.35)), 0.0])

	# Bolt-action: the rifle rolls over to the right so you see the bolt worked.
	if weapon_id == "sniper" and _cycle >= 0.0:
		var bc := _bump(clampf((_cycle - 0.18) / 0.8, 0.0, 1.0), 0.0, 1.0)
		position += Vector3(-0.04, -0.03, 0.04) * bc
		rotation += Vector3(0.12, 0.1, 0.45) * bc

	# Melee: the gun is shoved down and right, out of the knife's way.
	if not _reload_keys.is_empty():
		position += Vector3(-0.08, 0.0, 0.03) * reload
		# Cant the gun to show the magazine well while the mag is swapped,
		# then level it for the rack.
		var rt2 := clampf(1.0 - _reload_left / _reload_total, 0.0, 1.0) if _reload_total > 0.0 else 0.0
		var well := smoothstep(0.05, 0.18, rt2) * (1.0 - smoothstep(0.66, 0.78, rt2))
		rotation += Vector3(0.08, -0.12, 0.28) * well
		position += Vector3(0.02, 0.025, 0.0) * well
	_tick_jolt(delta)
	_tick_drops(delta)
	position += _jolt_p * 0.08
	rotation += _jolt_r * 0.08
	position += Vector3(0.14, -0.45, 0.04) * melee_dip
	rotation += Vector3(-0.35, 0.0, 0.35) * melee_dip
	_update_knife(delta, melee_k)

	# Inspect: keyframed offsets of the whole gun plus its parts.
	var part_off := {}
	if _inspect >= 0.0:
		if aiming or sprinting or _switch > 0.5:
			_inspect = -1.0
		else:
			_inspect += delta
			var k := _sample(_inspect_keys, _inspect, part_off)
			position += k[0]
			rotation += k[1]
			_inspect_sounds()
			if _inspect >= float(_inspect_keys[-1][0]):
				_inspect = -1.0
	_update_arm(delta)
	_animate_parts(delta, part_off)
	_flash_time -= delta
	var show_flash := _flash_time > 0.0
	if flash:
		flash.visible = show_flash
	if flash_light:
		flash_light.visible = show_flash
	if gun2:
		_flash2_time -= delta
		flash2.visible = _flash2_time > 0.0
		flash2_light.visible = _flash2_time > 0.0
		_kick1 = move_toward(_kick1, 0.0, delta * 9.0)
		_kick2 = move_toward(_kick2, 0.0, delta * 9.0)
		var ka := sin(_kick1 * PI * 0.5)
		var kb := sin(_kick2 * PI * 0.5)
		# Akimbo animation: each gun snaps up and rolls outward when it fires,
		# both breathe out of phase at idle, and on a reload they drop out of
		# view one after the other (right first), twirl and come back up.
		var tt := Time.get_ticks_msec() * 0.001
		var idle_a := Vector3(0, sin(tt * 1.6) * 0.004, 0)
		var idle_b := Vector3(0, sin(tt * 1.6 + 1.7) * 0.004, 0)
		var rr := 0.0
		if _reload_left > 0.0 and _reload_total > 0.0:
			rr = clampf(1.0 - _reload_left / _reload_total, 0.0, 1.0)
		var drop_a := sin(clampf(rr * 1.6, 0.0, 1.0) * PI)
		var drop_b := sin(clampf(rr * 1.6 - 0.6, 0.0, 1.0) * PI)
		var spin_a := clampf(rr * 1.6, 0.0, 1.0) * TAU
		var spin_b := clampf(rr * 1.6 - 0.6, 0.0, 1.0) * TAU
		gun.position = Vector3(ka * 0.012, ka * 0.025 - drop_a * 0.22, ka * 0.08) + idle_a
		gun.rotation = Vector3(ka * 0.3 - drop_a * 0.6 + (spin_a if rr > 0.0 else 0.0), 0, -ka * 0.18 + drop_a * 0.4)
		gun2.position = AKIMBO_LEFT + Vector3(-kb * 0.012, kb * 0.025 - drop_b * 0.22, kb * 0.08) + idle_b
		gun2.rotation = Vector3(kb * 0.3 - drop_b * 0.6 + (spin_b if rr > 0.0 else 0.0), 0, kb * 0.18 - drop_b * 0.4)
	_animate_specials(delta)


func _animate_specials(delta: float) -> void:
	if glow_mat:
		var e := 1.5
		match weapon_id:
			"breaker":
				e = 0.6 + _charge * 7.0 + sin(Time.get_ticks_msec() * 0.03) * _charge
			"lance":
				e = 1.5 + 0.5 * sin(Time.get_ticks_msec() * 0.01)
			"singularity", "puppeteer", "chronos":
				e = 2.5 + 1.0 * sin(Time.get_ticks_msec() * 0.006)
				for k in parts.keys():
					if String(k).begins_with("ring") or String(k).begins_with("cog"):
						(parts[k] as Node3D).rotate_object_local(Vector3.UP, delta * (3.0 if String(k).begins_with("ring") else -1.5))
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
			var j := 0.014 if _grinding else 0.003
			gun.position = Vector3(randf_range(-j, j), randf_range(-j, j), -0.05 if _grinding else 0.0)
		else:
			gun.position = Vector3.ZERO


# ---------------------------------------------------------------- model building

func _build(id: String) -> void:
	var dark_metal: Material = Mat.surface("rusty_metal_02", 0.6, Color(0.32, 0.32, 0.34), 0.7, 0.85)
	var polymer: Material = Mat.surface("concrete_wall_008", 0.3, Color(0.13, 0.13, 0.13), 0.85)
	var wood := Mat.surface("weathered_planks", 0.5, Color(0.65, 0.42, 0.25), 0.8)
	var steel := Mat.flat(Color(0.5, 0.5, 0.52), 0.3, 1.0)
	if gun_loadout != null:
		gun_skin = Armory.gun_material(gun_loadout, id)
	var skin_on: bool = gun_skin != null and not id in ["chainsword", "knife", "axe", "cleaver", "sledge", "machete", "arcblade", "stormmaul", "emberglaive"]
	if skin_on: # the Gunsmith camo also covers the hand-built guns
		dark_metal = gun_skin
		polymer = gun_skin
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
		"singularity": # a black-hole projector: a containment sphere in a cage of rings
			length = 0.55
			glow_mat = Mat.emissive(Color(0.65, 0.3, 1.0), 3.0).duplicate()
			var obsidian: Material = gun_skin if skin_on else Mat.flat(Color(0.05, 0.05, 0.07), 0.15, 0.9)
			_part(Vector3(0.07, 0.09, 0.34), Vector3(0, -0.01, 0.0), obsidian) # body
			var orb := MeshInstance3D.new()
			var om := SphereMesh.new()
			om.radius = 0.055
			om.height = 0.11
			orb.mesh = om
			var black := StandardMaterial3D.new()
			black.albedo_color = Color.BLACK
			black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			orb.material_override = black
			orb.position = Vector3(0, 0.0, -0.3)
			gun.add_child(orb)
			for i in 3: # rings around the orb
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.07
				tm.outer_radius = 0.08
				ring.mesh = tm
				ring.material_override = glow_mat
				ring.position = Vector3(0, 0.0, -0.3)
				ring.rotation = Vector3(PI / 2.0 + i * 0.6, i * 1.1, 0)
				gun.add_child(ring)
				parts["ring%d" % i] = ring
			_cyl(0.03, 0.16, Vector3(0, 0.0, -0.44), obsidian)
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.08, 0.06), polymer, Vector3(0.25, 0, 0))
			grip = Vector3(0, -0.09, 0.07)
			fore = Vector3(0, -0.05, -0.16)
		"puppeteer": # a bio-organic pistol: green nerve filaments under a translucent shell
			length = 0.32
			glow_mat = Mat.emissive(Color(0.3, 1.0, 0.35), 3.0).duplicate()
			var bone: Material = gun_skin if skin_on else Mat.flat(Color(0.82, 0.8, 0.7), 0.5, 0.0)
			_part(Vector3(0.05, 0.06, 0.26), Vector3(0, 0.02, -0.08), bone)
			for i in 4:
				_part(Vector3(0.054, 0.008, 0.008), Vector3(0, 0.02 + (i % 2) * 0.02, -0.02 - i * 0.05), glow_mat)
			_cyl(0.022, 0.1, Vector3(0, 0.02, -0.25), glow_mat)
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.06, 0.03), bone, Vector3(0.25, 0, 0))
			grip = Vector3(0, -0.08, 0.04)
			fore = Vector3(0, -0.04, -0.1)
		"chronos": # a time lance: brass clockwork rings around a pale blue crystal
			length = 0.6
			glow_mat = Mat.emissive(Color(0.55, 0.85, 1.0), 3.0).duplicate()
			var brass := Mat.flat(Color(0.75, 0.6, 0.3), 0.3, 1.0)
			_part(Vector3(0.06, 0.07, 0.38), Vector3(0, 0.0, -0.05), gun_skin if skin_on else Mat.flat(Color(0.85, 0.86, 0.9), 0.3, 0.4))
			_part(Vector3(0.03, 0.03, 0.2), Vector3(0, 0.0, -0.38), glow_mat) # crystal
			for i in 3:
				var cog := MeshInstance3D.new()
				var tm2 := TorusMesh.new()
				tm2.inner_radius = 0.035
				tm2.outer_radius = 0.05
				tm2.ring_segments = 12
				cog.mesh = tm2
				cog.material_override = brass
				cog.position = Vector3(0, 0.0, -0.3 - i * 0.06)
				cog.rotation.x = PI / 2.0
				gun.add_child(cog)
				parts["cog%d" % i] = cog
			_part(Vector3(0.035, 0.1, 0.045), Vector3(0, -0.07, 0.07), polymer, Vector3(0.25, 0, 0))
			grip = Vector3(0, -0.09, 0.07)
			fore = Vector3(0, -0.05, -0.22)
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
		"arcblade":
			# Solace Arc Blade: one straight blade of amber hard light from an
			# angular hilt with a gold collar; the blade hums and flickers.
			length = 1.0
			glow_mat = Mat.emissive(Color(1.0, 0.62, 0.18), 5.0).duplicate()
			var core := Mat.emissive(Color(1.0, 0.92, 0.7), 8.0)
			_part(Vector3(0.016, 0.05, 0.8), Vector3(0, 0.0, -0.52), glow_mat) # the blade
			_part(Vector3(0.006, 0.02, 0.78), Vector3(0, 0.0, -0.52), core) # white-hot core
			_part(Vector3(0.016, 0.03, 0.06), Vector3(0, 0.0, -0.95), glow_mat, Vector3(0.5, 0, 0)) # tip
			_part(Vector3(0.055, 0.055, 0.04), Vector3(0, 0.0, -0.1), Mat.flat(Color(0.75, 0.6, 0.25), 0.25, 1.0)) # gold collar
			_part(Vector3(0.04, 0.045, 0.2), Vector3(0, -0.005, 0.03), dark_metal) # angular hilt
			_part(Vector3(0.046, 0.01, 0.16), Vector3(0, 0.022, 0.03), polymer)
			_part(Vector3(0.03, 0.03, 0.03), Vector3(0, 0.0, 0.15), glow_mat) # emitter cap
			grip = Vector3(0, -0.02, 0.04)
			fore = Vector3(0, -0.02, 0.1)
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
		"stormmaul":
			# A storm hammer: a squared iron head ringed with copper coils that
			# crackle blue, on a long wrapped haft.
			length = 0.85
			var iron := Mat.surface("rusty_metal_02", 0.6, Color(0.3, 0.31, 0.34), 0.55, 0.9)
			var copper := Mat.flat(Color(0.75, 0.42, 0.2), 0.3, 1.0)
			glow_mat = Mat.emissive(Color(0.45, 0.75, 1.0), 4.0).duplicate()
			_cyl(0.02, 0.75, Vector3(0, 0.0, -0.2), wood) # haft
			_part(Vector3(0.16, 0.13, 0.13), Vector3(0, 0.0, -0.62), iron) # head
			_part(Vector3(0.2, 0.05, 0.05), Vector3(0, 0.0, -0.62), iron) # striking faces
			for k in 3:
				_part(Vector3(0.17, 0.015, 0.14), Vector3(0, -0.045 + k * 0.045, -0.62), copper) # coils
			_part(Vector3(0.04, 0.04, 0.15), Vector3(0, 0.08, -0.62), glow_mat) # the charged core
			_part(Vector3(0.03, 0.03, 0.12), Vector3(0, 0.0, 0.18), copper) # pommel
			grip = Vector3(0, 0.0, 0.14)
			fore = Vector3(0, 0.0, -0.18)
			sight_height = 0.0
			if not display:
				gun.rotation = Vector3(0.5, 0.3, -0.35)
		"emberglaive":
			# A polearm: a long black haft and a curved blade glowing forge-orange.
			length = 1.4
			var haft := Mat.flat(Color(0.08, 0.07, 0.07), 0.6, 0.3)
			glow_mat = Mat.emissive(Color(1.0, 0.45, 0.1), 3.5).duplicate()
			_cyl(0.017, 1.3, Vector3(0, 0.0, -0.5), haft)
			for k in 4: # the curved blade, in segments
				var seg := _part(Vector3(0.012, 0.07 - k * 0.012, 0.12), Vector3(0, 0.03 + k * 0.03, -1.15 - k * 0.1), glow_mat)
				seg.rotation.x = 0.25 + k * 0.18
			_part(Vector3(0.05, 0.04, 0.05), Vector3(0, 0.0, -1.1), Mat.flat(Color(0.6, 0.45, 0.2), 0.3, 1.0)) # collar
			_part(Vector3(0.03, 0.03, 0.06), Vector3(0, 0.0, 0.18), Mat.flat(Color(0.6, 0.45, 0.2), 0.3, 1.0))
			grip = Vector3(0, 0.0, 0.1)
			fore = Vector3(0, 0.0, -0.35)
			sight_height = 0.0
			if not display:
				gun.rotation = Vector3(0.35, 0.3, -0.25)
		"chainsword":
			# Two-handed greatsword: a long toothed bar with a chain running round it.
			length = 1.25
			var bar: StandardMaterial3D = Mat.flat(Color(0.35, 0.36, 0.38), 0.3, 1.0).duplicate()
			_gore_mats.append([bar, bar.albedo_color])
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
			# The gun half: twin bolt barrels along the spine, a receiver over
			# the motor and a drum magazine hanging off the side.
			for bx in [-0.028, 0.028]:
				var brl := MeshInstance3D.new()
				var bc := CylinderMesh.new()
				bc.top_radius = 0.019
				bc.bottom_radius = 0.019
				bc.height = 0.62
				brl.mesh = bc
				brl.material_override = dark_metal
				brl.rotation.x = PI * 0.5
				brl.position = Vector3(bx, 0.145, -0.38)
				_layer(brl)
				gun.add_child(brl)
				_part(Vector3(0.03, 0.03, 0.05), Vector3(bx, 0.145, -0.7), trim) # muzzle shrouds
			_part(Vector3(0.1, 0.06, 0.2), Vector3(0, 0.13, -0.02), dark_metal) # receiver
			_cyl(0.06, 0.05, Vector3(0.085, 0.06, 0.02), trim) # drum mag
			_part(Vector3(0.012, 0.03, 0.04), Vector3(0, 0.175, 0.04), Mat.emissive(Color(1.0, 0.3, 0.1), 3.0)) # aiming rune
			grip = Vector3(0, -0.04, 0.3)
			fore = Vector3(0, -0.04, 0.12)
			sight_height = 0.175
			if not display:
				gun.rotation = Vector3(0.08, 0.12, -0.06) # held forward like a heavy rifle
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
	var gmap := {"GunMetal": dark_metal, "Polymer": polymer, "Wood": wood, "Steel": steel}
	if gun_skin and not id in ["chainsword", "knife", "axe", "cleaver", "sledge", "machete", "arcblade", "stormmaul", "emberglaive"]:
		gmap["GunMetal"] = gun_skin
		gmap["Polymer"] = gun_skin
		gmap["Olive"] = gun_skin
	if _apply_model(id, gmap):
		match id: # sight lines of the modelled guns
			"pistol":
				sight_height = 0.04
			"smg":
				sight_height = 0.058
			"rifle":
				sight_height = 0.095 # ACOG axis
			"rocket":
				sight_height = 0.13
			"dmr":
				sight_height = 0.1 # scope axis
				length = 0.79
			"lmg":
				sight_height = 0.082
				length = 0.72
				fore = Vector3(0, -0.1, -0.33)
			"machine_pistol":
				sight_height = 0.045
				length = 0.19
				grip = Vector3(0, -0.08, 0.025)
				fore = grip + Vector3(-0.01, 0.0, 0.01)
			"sawcarbine":
				sight_height = 0.09
				length = 0.56
				fore = Vector3(0, -0.075, -0.17) # on the motor housing
				_build_chain(-0.18, -0.62, -0.07, -0.02, 26)
			"cleaver", "machete":
				length = 0.5
				grip = Vector3(0, 0.0, 0.04)
				fore = Vector3(0, 0.0, 0.08)
			"sledge":
				length = 0.8
				grip = Vector3(0, 0.0, 0.18)
				fore = Vector3(0, 0.0, -0.18)
			"ak47":
				sight_height = 0.062
				length = 0.68
				fore = Vector3(0, -0.04, -0.28)
				grip = Vector3(0, -0.075, 0.05)
			"sniper":
				length = 0.93
				fore = Vector3(0, -0.04, -0.34)
		var fit := _fit_attachments(id, gmap)
		if fit.has("length"):
			length = fit["length"]
		if fit.has("fore"):
			fore = fit["fore"]
	_model_children = gun.get_child_count()
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.02, -length) if id != "chainsword" else Vector3(0, 0.145, -0.74) # the chainsaw gun's barrels
	gun.add_child(muzzle)
	if id == "furnace" or id == "torch":
		_build_flame()
	if id not in ["breaker", "lance", "furnace", "torch", "singularity", "puppeteer", "chronos", "cleaver", "sledge", "machete", "arcblade", "stormmaul", "emberglaive"]:
		_build_flash()
		if _silenced and flash: # a suppressor all but hides the flash
			flash.scale = Vector3.ONE * 0.3
			if flash_light:
				flash_light.light_energy *= 0.2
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
	var dark: StandardMaterial3D = Mat.flat(Color(0.2, 0.2, 0.22), 0.35, 0.9).duplicate()
	var bright: StandardMaterial3D = Mat.flat(Color(0.6, 0.6, 0.62), 0.25, 1.0).duplicate()
	_gore_mats.append([dark, dark.albedo_color])
	_gore_mats.append([bright, bright.albedo_color])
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
## It lives in camera space (a sibling of the gun), so the gun being shoved
## aside doesn't drag it, and leaves a fading trail behind the blade.
func _build_knife() -> void:
	_knife = Node3D.new()
	get_parent().add_child(_knife)
	var body_node := gun
	gun = _knife
	var glove := Mat.organic(Color(0.07, 0.065, 0.06), 0.4, 0.0, 0.65, 0.0, 3)
	if glb().has("knife"):
		_model_mesh("knife", {}, _knife)
		var fist := _model_mesh("Hand_Grip", {"Glove": glove, "GlovePad": Mat.flat(Color(0.05, 0.055, 0.05), 0.6, 0.3)}, _knife)
		fist.transform = Transform3D(Basis.from_euler(Vector3(-PI / 2.0, 0.0, 0.0)), Vector3(0.0, 0.0, 0.035))
		_knife_sleeve = _sleeve_mesh(0.05)
	else:
		var steel := Mat.flat(Color(0.7, 0.72, 0.75), 0.2, 1.0)
		_part(Vector3(0.01, 0.03, 0.2), Vector3(0, 0.0, -0.14), steel) # blade
		_part(Vector3(0.05, 0.012, 0.02), Vector3(0, 0.0, -0.03), steel) # guard
		_part(Vector3(0.025, 0.03, 0.1), Vector3(0, 0.0, 0.03), Mat.flat(Color(0.08, 0.08, 0.08), 0.7)) # handle
		_blob(Vector3(0, -0.01, 0.03), Vector3(0.05, 0.065, 0.09), glove) # gloved fist
	gun = body_node
	_knife.visible = false
	if _trail_mesh == null:
		_build_trail()


func _build_trail() -> void:
	_trail_mesh = ImmediateMesh.new()
	_trail = MeshInstance3D.new()
	_trail.mesh = _trail_mesh
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tm.vertex_color_use_as_albedo = true
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail.material_override = tm
	_trail.layers = LAYER
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(_trail)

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
	if glb().has("Hand_Grip"):
		# Modelled gloves: the right hand wraps the grip; the left either cups
		# the right (handguns) or holds the fore-end from below, mirrored.
		var gm := {"Glove": glove, "GlovePad": Mat.flat(Color(0.05, 0.055, 0.05), 0.6, 0.3)}
		var rh := _model_mesh("Hand_Grip", gm, gun)
		rh.transform = Transform3D(Basis.from_euler(Vector3(0.25, 0, 0)), grip)
		# The left hand is its own node so reloads can take it off the gun:
		# it grabs magazines, thumbs in shells and racks the action, and its
		# sleeve is re-aimed every frame (_pose_left_hand).
		_lh = Node3D.new()
		gun.add_child(_lh)
		_model_mesh("Hand_Support", gm, _lh)
		if fore.distance_to(grip) < 0.06:
			_lh_rest_rot = Vector3(0.25, 0, 0.35)
			_lh_rest_pos = grip + Vector3(-0.024, -0.014, 0.014)
		else:
			_lh_rest_rot = Vector3(PI / 2.0, 0, 0)
			_lh_rest_pos = fore + Vector3(0, -0.012, 0)
		_l_elbow = l_hand + Vector3(-0.17, -0.14, 0.2)
		_l_fore_limb = _limb_mesh(gun, 0.04, glove)
		_l_sleeve = _limb_mesh(gun, 0.05, sleeve)
		_l_upper = _limb_mesh(gun, 0.055, sleeve)
		for item in ["shell_12g", "speedloader", "rifle__mag"]:
			if glb().has(item) and item != "rifle__mag":
				_held[item] = _model_mesh(item, {"Polymer": Mat.flat(Color(0.08, 0.08, 0.08), 0.7, 0.0)}, _lh)
				_held[item].transform = Transform3D(Basis.from_euler(Vector3(PI / 2.0, 0, 0)), Vector3(-0.005, 0.0, -0.01))
				_held[item].visible = false
		_pose_left_hand(_lh_rest_pos, Vector3.ZERO)
	else:
		_blob(r_hand, Vector3(0.05, 0.07, 0.09), glove)
		_blob(l_hand, Vector3(0.05, 0.065, 0.085), glove)
	var r_elbow := r_hand + Vector3(0.09, -0.16, 0.22)
	var l_elbow := l_hand + Vector3(-0.17, -0.14, 0.2)
	_limb(r_hand + Vector3(0, -0.02, 0.03), r_elbow, 0.035, glove)
	# Upper arms run well back past the camera so their ends never show,
	# even while the gun is turned over during an inspect.
	_limb(r_elbow, r_elbow + Vector3(0.22, -0.42, 0.75), 0.055, sleeve)
	_limb(r_hand + Vector3(0, -0.01, 0.06), r_elbow, 0.045, sleeve)
	if _lh == null:
		_limb(l_hand + Vector3(0, -0.02, 0.03), l_elbow, 0.035, glove)
		_limb(l_elbow, l_elbow + Vector3(-0.26, -0.42, 0.75), 0.055, sleeve)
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


# ---------------------------------------------------------------- Blender models

## The meshes in weapons.glb by node name, with their rest transforms.
static func glb() -> Dictionary:
	if not _glb.is_empty() or not ResourceLoader.exists(MODELS):
		return _glb
	var inst: Node = (load(MODELS) as PackedScene).instantiate()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		_glb[String(mi.name)] = [(mi as MeshInstance3D).mesh, (mi as Node3D).transform]
	inst.free()
	return _glb


## Add one model mesh under `parent`, swapping named materials for ours.
func _model_mesh(mesh_name: String, map: Dictionary, parent: Node3D) -> MeshInstance3D:
	var e: Array = glb()[mesh_name]
	var mi := MeshInstance3D.new()
	var mesh: Mesh = e[0]
	mi.mesh = mesh
	mi.transform = e[1]
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i)
		if m and map.has(m.resource_name):
			mi.set_surface_override_material(i, map[m.resource_name])
	_layer(mi)
	if not display:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Where the Gunsmith attachments go on each modelled gun (gun-local, metres):
## rail = top of the optic rail, oz = optic centre z, mz = [y, z] of the muzzle,
## ul = [y, z] of the underbarrel clamp (no key = no launcher), irons = the
## iron sight line, mount = an optic needs a mount block first (the AK).
const MOUNTS := {
	"pistol": {"rail": 0.044, "oz": 0.0, "mz": [0.022, -0.162], "irons": 0.04, "mag": 1.35},
	"machine_pistol": {"rail": 0.045, "oz": -0.03, "mz": [0.019, -0.19], "irons": 0.045, "mag": 1.3},
	"smg": {"rail": 0.045, "oz": -0.05, "mz": [0.01, -0.36], "irons": 0.068, "mag": 1.4},
	"rifle": {"rail": 0.047, "oz": -0.08, "mz": [0.005, -0.66], "ul": [-0.026, -0.27], "irons": 0.074, "mag": 1.35},
	"ak47": {"rail": 0.058, "oz": -0.03, "mz": [0.008, -0.68], "ul": [-0.02, -0.22], "irons": 0.062, "mag": 1.3, "mount": true},
	"dmr": {"rail": 0.04, "oz": -0.08, "mz": [0.008, -0.79], "ul": [-0.025, -0.3], "irons": 0.066, "mag": 1.4},
	"lmg": {"rail": 0.075, "oz": -0.05, "mz": [0.02, -0.72], "irons": 0.098, "mag": 1.2},
	"sniper": {"rail": 0.05, "oz": -0.3, "mz": [0.02, -0.926], "irons": 0.085, "mag": 1.4, "can": 1.6},
	"shotgun": {"rail": 0.049, "oz": -0.02, "mz": [0.025, -0.66], "irons": 0.05, "tube": true},
	"auto_shotgun": {"rail": 0.049, "oz": -0.02, "mz": [0.025, -0.66], "irons": 0.05, "mag": 1.3},
}
## The optic each gun ships with (its own "<gun>__optic" model part).
const FACTORY_OPTIC := {"rifle": "acog", "dmr": "factory", "sniper": "factory"}


## Fit this survivor's Gunsmith attachments to the modelled gun: swap the
## optic (factory / irons / red dot / holo), screw on a suppressor, stretch the
## magazine and clamp a grenade launcher under the barrel. Sets sight_height
## for the chosen sight; returns {"length": muzzle distance, "fore": support
## hand} when they change.
func _fit_attachments(id: String, gmap: Dictionary) -> Dictionary:
	var out := {}
	if not MOUNTS.has(id) or weapon_id.begins_with("akimbo_") or gun_loadout == null:
		return out
	var m: Dictionary = MOUNTS[id]
	var at: Dictionary = Armory.attachments(gun_loadout, id)
	if at.is_empty():
		return out
	var g := glb()
	var metal: Material = gmap["GunMetal"]
	# Optic.
	var optic := String(at.get("optic", "iron"))
	var factory := String(FACTORY_OPTIC.get(id, ""))
	optic_kind = optic if optic in ["reddot", "holo"] and optic != factory else ""
	_reticle_nodes.clear()
	if parts.has("optic"):
		(parts["optic"] as Node3D).visible = optic == factory
	if parts.has("irons"):
		(parts["irons"] as Node3D).visible = optic == "iron"
	if optic == "iron":
		sight_height = float(m["irons"])
	elif optic in ["reddot", "holo"] and optic != factory:
		var rail: float = float(m["rail"])
		if m.get("mount", false): # the AK has no top rail: a side-mount plate over the dust cover
			_part(Vector3(0.03, 0.008, 0.075), Vector3(0, rail - 0.004, float(m["oz"])), metal)
			_part(Vector3(0.006, 0.03, 0.05), Vector3(-0.027, rail - 0.02, float(m["oz"])), metal)
		var key := "att_" + optic
		if g.has(key):
			var mi := _model_mesh(key, gmap, gun)
			mi.position = Vector3(0, rail, float(m["oz"]))
			# See-through glass and a bright reticle that floats on it.
			var lens := StandardMaterial3D.new()
			lens.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			lens.albedo_color = Color(0.55, 0.75, 1.0, 0.12)
			lens.roughness = 0.05
			lens.metallic_specular = 0.9
			for i in mi.mesh.get_surface_count():
				var sm := mi.mesh.surface_get_material(i)
				if sm and sm.resource_name == "Lens":
					mi.set_surface_override_material(i, lens)
			var dot := MeshInstance3D.new()
			var dm := SphereMesh.new()
			dm.radius = 0.0011
			dm.height = 0.0022
			dot.mesh = dm
			dot.material_override = Mat.glow(Color(1.0, 0.15, 0.08), 6.0, false)
			dot.position = Vector3(0, 0.026 if optic == "reddot" else 0.036, -0.012)
			dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_layer(dot)
			mi.add_child(dot)
			_reticle_nodes.append(dot)
			if optic == "holo":
				# The holographic reticle: a thin glowing ring round the dot,
				# floating in the middle of the window.
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.0068
				tm.outer_radius = 0.0076
				tm.rings = 24
				tm.ring_segments = 6
				ring.mesh = tm
				ring.material_override = dot.material_override
				ring.rotation.x = PI * 0.5 # face the eye (torus lies in XZ)
				ring.position = Vector3(0, 0.036, -0.012)
				ring.scale = Vector3(1, 0.15, 1)
				ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_layer(ring)
				mi.add_child(ring)
				_reticle_nodes.append(ring)
				for k in 4: # tick marks at 12, 3, 6, 9
					var tk := MeshInstance3D.new()
					var bm := BoxMesh.new()
					bm.size = Vector3(0.0008, 0.0025, 0.0005) if k % 2 == 0 else Vector3(0.0025, 0.0008, 0.0005)
					tk.mesh = bm
					tk.material_override = dot.material_override
					var a := k * PI * 0.5
					tk.position = Vector3(sin(a) * 0.0095, 0.036 + cos(a) * 0.0095, -0.012)
					_layer(tk)
					mi.add_child(tk)
					_reticle_nodes.append(tk)
		sight_height = rail + (0.026 if optic == "reddot" else 0.036)
	# Suppressor.
	var mz: Array = m["mz"]
	if at.get("muzzle", "none") == "silencer" and g.has("att_silencer"):
		var can := _model_mesh("att_silencer", gmap, gun)
		var sc: float = float(m.get("can", 1.0))
		can.transform = Transform3D(Basis().scaled(Vector3(sc, sc, 1.0 + (sc - 1.0) * 0.5)), Vector3(0, float(mz[0]), float(mz[1]) + 0.005))
		out["length"] = -float(mz[1]) + 0.17 * (1.0 + (sc - 1.0) * 0.5)
		_silenced = true
	# Extended magazine: the same mag, longer (or an extension on a tube).
	if at.get("mag", "standard") == "extended":
		if parts.has("mag") and parts["mag"] is Node3D:
			var mg: Node3D = parts["mag"]
			var k: float = float(m.get("mag", 1.35))
			mg.scale = Vector3(1.0, k, 1.0) if id != "lmg" else Vector3(k, k, k)
			_rest["mag"] = mg.transform
		elif m.get("tube", false):
			_cyl(0.017, 0.08, Vector3(0, -0.012, -0.59), metal)
	# Underbarrel grenade launcher: hides the vertical foregrip; the support
	# hand moves onto the launcher tube.
	if at.get("under", "none") == "launcher" and m.has("ul") and g.has("att_launcher"):
		var ul: Array = m["ul"]
		var gl := _model_mesh("att_launcher", gmap, gun)
		gl.position = Vector3(0, float(ul[0]), float(ul[1]))
		if not gmap.has("Olive"): # factory finish: an olive drab tube
			for i in gl.mesh.get_surface_count():
				var sm := gl.mesh.surface_get_material(i)
				if sm and sm.resource_name == "Olive":
					gl.set_surface_override_material(i, Mat.surface("rusty_metal_02", 0.8, Color(0.3, 0.33, 0.22), 0.6, 0.5))
		if parts.has("foregrip"):
			(parts["foregrip"] as Node3D).visible = false
		out["fore"] = Vector3(0, float(ul[0]) - 0.065, float(ul[1]) - 0.1)
	return out


var _silenced := false


## Replace the box placeholder gun with the modelled one (and its moving parts).
func _apply_model(id: String, map: Dictionary) -> bool:
	var g := glb()
	if not g.has(id):
		return false
	for c in gun.get_children():
		c.free()
	_model_mesh(id, map, gun)
	for key: String in g:
		if key.begins_with(id + "__"):
			var part := key.substr(id.length() + 2)
			var mi := _model_mesh(key, map, gun)
			parts[part] = mi
			_rest[part] = mi.transform
	return true


## True if this gun's reload is voiced by its parts (mag out / in, rack).
func has_part_sounds() -> bool:
	return parts.has("mag") or parts.has("cylinder") or (_lh != null and not parts.is_empty())


## A reload beat hits the gun: push the spring. pos in metres/s, rot in rad/s.
func _jolt(pos: Vector3, rot: Vector3) -> void:
	_jolt_pv += pos
	_jolt_rv += rot


## The gun's reaction to each reload sound: the beat names are shared by
## every weapon, so one table covers pistols to launchers.
func _jolt_for(sound: String) -> void:
	match sound:
		"mag_out":
			_jolt(Vector3(0.0, 0.25, 0.0), Vector3(0.9, 0.0, -0.6))
		"mag_in":
			_jolt(Vector3(0.0, 0.55, 0.1), Vector3(2.6, 0.0, 0.9)) # slapped home: the gun jumps up
		"slide_back", "pump_back":
			_jolt(Vector3(0.05, 0.0, 0.5), Vector3(-1.2, 0.5, -1.4))
		"slide_fwd", "pump_fwd":
			_jolt(Vector3(-0.05, 0.1, -0.45), Vector3(1.4, -0.3, 1.0))
		"bolt_up":
			_jolt(Vector3.ZERO, Vector3(0.0, 0.0, -1.2))
		"shell_in":
			_jolt(Vector3(0.0, 0.12, 0.08), Vector3(0.7, 0.0, 0.2))
		"cyl_open":
			_jolt(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 2.0))
		"cyl_close":
			_jolt(Vector3(0.05, 0.1, 0.0), Vector3(0.6, 0.0, -2.6)) # flicked shut
		"shells_out":
			_jolt(Vector3(0.0, 0.3, 0.0), Vector3(-2.2, 0.0, 0.0)) # muzzle up, brass falls out
		"rocket_load":
			_jolt(Vector3(0.0, -0.15, 0.25), Vector3(-0.8, 0.0, 0.0))


func _tick_jolt(delta: float) -> void:
	# Stiff, slightly under-damped spring: a quick bounce that settles in ~0.3 s.
	var k := 260.0
	var c := 22.0
	var steps := maxi(1, int(ceil(delta / 0.008)))
	var h := delta / steps
	for i in steps:
		_jolt_pv += (-_jolt_p * k - _jolt_pv * c) * h
		_jolt_rv += (-_jolt_r * k - _jolt_rv * c) * h
		_jolt_p += _jolt_pv * h
		_jolt_r += _jolt_rv * h


## The empty magazine falls away out of the bottom of the screen, tumbling,
## while the hand goes to the belt for a fresh one.
func _drop_mag() -> void:
	if display or not parts.has("mag") or not (parts["mag"] is MeshInstance3D):
		return
	var src: MeshInstance3D = parts["mag"]
	var m := MeshInstance3D.new()
	m.mesh = src.mesh
	for i in src.get_surface_override_material_count():
		m.set_surface_override_material(i, src.get_surface_override_material(i))
	m.material_override = src.material_override
	_layer(m)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	m.global_transform = src.global_transform
	_drops.append([m, Vector3(randf_range(-0.15, 0.05), -0.6, 0.15), Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-6, 6)), 0.0])


func _tick_drops(delta: float) -> void:
	for i in range(_drops.size() - 1, -1, -1):
		var d: Array = _drops[i]
		var m: MeshInstance3D = d[0]
		d[3] = float(d[3]) + delta
		d[1] = (d[1] as Vector3) + Vector3.DOWN * 9.0 * delta
		if not is_instance_valid(m) or float(d[3]) > 0.9:
			if is_instance_valid(m):
				m.queue_free()
			_drops.remove_at(i)
			continue
		m.position += (d[1] as Vector3) * delta
		m.rotation += (d[2] as Vector3) * delta


func _bump(x: float, a: float, b: float) -> float:
	return sin(PI * clampf((x - a) / maxf(b - a, 0.001), 0.0, 1.0))


## Moving parts: fire blowback, pump / bolt cycling, reload, plus the inspect
## offsets (`off`: part -> [position offset, rotation offset]).
func _animate_parts(delta: float, off: Dictionary) -> void:
	if parts.is_empty():
		return
	var reloading := _reload_left > 0.0 and _reload_total > 0.0
	var r := 1.0 - _reload_left / _reload_total if reloading else 0.0
	var hand_pos := _lh_rest_pos
	var hand_rot := Vector3.ZERO
	var tracked := reloading and not _reload_keys.is_empty()
	for item in _held:
		_held[item].visible = false
	if tracked:
		# Keyframed reload: the left hand and the parts it handles. Inspect
		# offsets are ignored while reloading.
		off = {}
		var k := _sample(_reload_keys, r, off)
		hand_pos = k[0]
		hand_rot = k[1]
		var i := 0
		while i < _reload_keys.size() - 1 and r >= float(_reload_keys[i + 1][0]):
			i += 1
		var cur: Array = _reload_keys[i]
		if cur.size() > 5 and String(cur[5]) != "" and _held.has(String(cur[5])):
			_held[String(cur[5])].visible = true
		while _reload_sounds < _reload_keys.size() and r >= float(_reload_keys[_reload_sounds][0]):
			var key: Array = _reload_keys[_reload_sounds]
			if key.size() > 4 and String(key[4]) != "" and not display:
				Sfx.play_ui(String(key[4]), -4.0, 0.04)
				_jolt_for(String(key[4]))
			_reload_sounds += 1
		# Magazine guns: the old mag is let go just after it clears the well,
		# and the one that comes back with the hand is a fresh one.
		if parts.has("mag") and not _mag_dropped and r >= 0.22:
			_mag_dropped = true
			_drop_mag()
		reloading = false # the built-in part motions below stay out of it
	elif reloading and not display:
		_reload_part_sounds(r)
	if _lh:
		_pose_left_hand(hand_pos, hand_rot)
	if parts.has("warhead"):
		if _spent and (not _lh or (tracked and r > 0.42)):
			_spent = false # the new warhead is in the hand now
		parts["warhead"].visible = not _spent
	var c := -1.0
	if _cycle >= 0.0:
		_cycle += delta
		if weapon_id == "sniper":
			c = clampf((_cycle - 0.22) / 0.7, 0.0, 1.0) # recoil settles in the scope first
			if _cycle > 0.92:
				c = 1.0
		else:
			c = _cycle / 0.6
		if c >= 1.0:
			_cycle = -1.0
			c = -1.0
	for part: String in parts:
		var p := Vector3.ZERO
		var rot := Vector3.ZERO
		var vis := true
		match part:
			"slide":
				p.z += _blowback * 0.03
				if reloading:
					p.z += _bump(r, 0.8, 0.94) * 0.035
			"charge":
				if reloading:
					p.z += _bump(r, 0.8, 0.94) * 0.05
			"bolt":
				if weapon_id == "sniper":
					var lift := 0.0
					var back := 0.0
					if c >= 0.0:
						lift = _bump(c, 0.1, 0.95)
						back = _bump(c, 0.25, 0.8)
					if reloading:
						lift = maxf(lift, _bump(r, 0.05, 0.95))
						back = maxf(back, _bump(r, 0.1, 0.9))
					rot.z = lift * 1.0
					p.z = back * 0.08
				else:
					p.z += _blowback * 0.04
					if reloading:
						p.z += _bump(r, 0.8, 0.94) * 0.05
			"mag":
				if reloading:
					var out := smoothstep(0.1, 0.28, r) * (1.0 - smoothstep(0.52, 0.72, r))
					p += Vector3(0.0, -0.32, 0.06) * out
					vis = out < 0.55
			"pump":
				if c >= 0.0:
					p.z += _bump(c, 0.25, 0.85) * 0.075
			"cylinder":
				if reloading:
					var out := smoothstep(0.06, 0.18, r) * (1.0 - smoothstep(0.82, 0.92, r))
					p += Vector3(-0.04, -0.008, 0.0) * out
					rot.z = r * TAU * 2.0
			"hammer":
				rot.x = -_blowback * 0.5
		if off.has(part):
			p += off[part][0]
			rot += off[part][1]
		if part == "mag" and tracked and r >= 0.22 and r < 0.4:
			vis = false # dropped: the hand is still on its way back with the new one
		if not _rest.has(part) or not (parts[part] is MeshInstance3D):
			continue # spinning rings / cogs on the wonder weapons animate themselves
		var rest: Transform3D = _rest[part]
		var mi: MeshInstance3D = parts[part]
		mi.transform = Transform3D(rest.basis * Basis.from_euler(rot), rest.origin + p)
		if part != "warhead":
			mi.visible = vis


func _reload_part_sounds(r: float) -> void:
	var marks := [[0.12, "mag_out"], [0.6, "mag_in"], [0.82, "slide_back"], [0.9, "slide_fwd"]]
	if parts.has("cylinder"):
		marks = [[0.08, "cyl_open"], [0.3, "shells_out"], [0.6, "mag_in"], [0.86, "cyl_close"]]
	elif not (parts.has("slide") or parts.has("charge") or parts.has("bolt")):
		marks.resize(2)
	while _reload_sounds < marks.size() and r >= float(marks[_reload_sounds][0]):
		Sfx.play_ui(String(marks[_reload_sounds][1]), -5.0, 0.04)
		_jolt_for(String(marks[_reload_sounds][1]))
		_reload_sounds += 1


## Sample a keyframe track at time t. Each key: [time, position offset,
## rotation offset, {part: [pos, rot]} (optional), sound (optional)].
## Smoothstep between keys; part offsets missing from a key are zero.
func _sample(keys: Array, t: float, part_off: Dictionary) -> Array:
	var i := 0
	while i < keys.size() - 2 and t > float(keys[i + 1][0]):
		i += 1
	var a: Array = keys[i]
	var b: Array = keys[mini(i + 1, keys.size() - 1)]
	var u := clampf((t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001), 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u)
	var pa: Dictionary = a[3] if a.size() > 3 else {}
	var pb: Dictionary = b[3] if b.size() > 3 else {}
	for part: String in pa.keys() + pb.keys():
		if part_off.has(part):
			continue
		var va: Array = pa.get(part, [Vector3.ZERO, Vector3.ZERO])
		var vb: Array = pb.get(part, [Vector3.ZERO, Vector3.ZERO])
		part_off[part] = [(va[0] as Vector3).lerp(vb[0], u), (va[1] as Vector3).lerp(vb[1], u)]
	return [(a[1] as Vector3).lerp(b[1], u), (a[2] as Vector3).lerp(b[2], u)]


func _inspect_sounds() -> void:
	while _inspect_sound < _inspect_keys.size() and _inspect >= float(_inspect_keys[_inspect_sound][0]):
		var key: Array = _inspect_keys[_inspect_sound]
		if key.size() > 4 and String(key[4]) != "":
			Sfx.play_ui(String(key[4]), -6.0, 0.04)
		_inspect_sound += 1


## Each weapon's inspect routine (see _sample for the key format).
func _inspect_track(id: String) -> Array:
	var Z := Vector3.ZERO
	var V := func(x: float, y: float, z: float) -> Vector3: return Vector3(x, y, z)
	match id:
		"pistol":
			# Turn it over, press-check the slide, flip to the other side.
			var s1: Vector3 = V.call(-0.12, 0.08, 0.05)
			var r1: Vector3 = V.call(0.15, 0.6, 1.1)
			var back := {"slide": [V.call(0, 0, 0.035), Z]}
			return [[0.0, Z, Z], [0.35, s1, r1 * 0.9, {}, "cloth"], [1.0, s1, r1],
				[1.2, s1, r1, back, "slide_back"], [1.55, s1, r1, back], [1.7, s1, r1, {}, "slide_fwd"],
				[2.1, V.call(-0.05, 0.06, 0.03), V.call(0.25, -0.5, -0.6), {}, "cloth"],
				[2.7, V.call(-0.05, 0.06, 0.03), V.call(0.2, -0.6, -0.7)], [3.1, Z, Z]]
		"revolver":
			# Swing the cylinder out, spin it, flick it shut.
			var s1: Vector3 = V.call(-0.1, 0.06, 0.04)
			var r1: Vector3 = V.call(0.1, 0.3, 0.9)
			var out: Vector3 = V.call(-0.04, -0.008, 0.0)
			var spun: Vector3 = V.call(0, 0, TAU * 3.0)
			return [[0.0, Z, Z], [0.3, s1, r1, {}, "cloth"],
				[0.55, s1, r1, {"cylinder": [out, Z]}, "cyl_open"],
				[0.7, s1, r1, {"cylinder": [out, Z]}, "cyl_spin"],
				[1.6, s1, r1, {"cylinder": [out, spun]}],
				[1.8, s1, r1, {"cylinder": [out, spun]}],
				[1.95, V.call(-0.08, 0.05, 0.04), V.call(0.0, 0.3, 0.6), {"cylinder": [Z, spun]}, "cyl_close"],
				[2.45, V.call(-0.05, 0.05, 0.03), V.call(0.2, -0.4, -0.5), {"cylinder": [Z, spun]}],
				[2.9, Z, Z, {"cylinder": [Z, spun]}]]
		"smg":
			var s1: Vector3 = V.call(-0.08, 0.05, 0.04)
			var r1: Vector3 = V.call(0.1, 0.45, 0.8)
			return [[0.0, Z, Z], [0.35, s1, r1, {}, "cloth"], [0.9, s1, r1],
				[1.05, s1, r1, {"mag": [V.call(0, -0.03, 0), Z]}, "mag_out"], [1.25, s1, r1, {}, "mag_in"],
				[1.45, s1, r1, {"bolt": [V.call(0, 0, 0.06), Z]}, "slide_back"], [1.6, s1, r1, {}, "slide_fwd"],
				[2.1, V.call(-0.03, 0.04, 0.02), V.call(0.15, -0.35, -0.4), {}, "cloth"], [2.7, Z, Z]]
		"rifle":
			# Roll it to show the ejection port, pull the charging handle, mag check.
			var s1: Vector3 = V.call(-0.06, 0.06, 0.06)
			var r1: Vector3 = V.call(0.05, -0.4, -1.0)
			var s2: Vector3 = V.call(-0.08, 0.04, 0.05)
			var r2: Vector3 = V.call(0.35, 0.35, 0.6)
			var ch := {"charge": [V.call(0, 0, 0.05), Z]}
			var mg := {"mag": [V.call(0, -0.04, 0.01), Z]}
			return [[0.0, Z, Z], [0.4, s1, r1 * 0.9, {}, "cloth"], [1.1, s1, r1],
				[1.3, s1, r1, ch, "slide_back"], [1.5, s1, r1, ch], [1.6, s1, r1, {}, "slide_fwd"],
				[2.0, s2, r2, {}, "cloth"], [2.3, s2, r2, mg, "mag_out"], [2.6, s2, r2, mg],
				[2.75, s2, r2, {}, "mag_in"], [3.3, Z, Z]]
		"shotgun", "auto_shotgun":
			# Half-rack to check the chamber, then a full roll of the gun.
			var s1: Vector3 = V.call(-0.05, 0.05, 0.05)
			var r1: Vector3 = V.call(0.05, 0.3, 0.7)
			var part := "pump" if id == "shotgun" else "bolt"
			var rk := {part: [V.call(0, 0, 0.06), Z]}
			var spin: Vector3 = V.call(0, 0, -TAU)
			return [[0.0, Z, Z], [0.35, s1, r1, {}, "cloth"], [0.9, s1, r1],
				[1.1, s1, r1, rk, "pump_back"], [1.4, s1, r1, rk], [1.55, s1, r1, {}, "pump_fwd"],
				[1.75, V.call(-0.03, 0.08, 0.02), V.call(0.2, 0, 0)],
				[2.35, V.call(-0.03, 0.08, 0.02), V.call(0.2, 0, 0) + spin, {}, "shove"],
				[2.8, Z, spin]]
		"sniper":
			# Bring the scope up to look at it, then work the bolt.
			var s1: Vector3 = V.call(-0.1, 0.1, 0.12)
			var r1: Vector3 = V.call(0.05, 0.55, 0.3)
			var s2: Vector3 = V.call(-0.04, 0.05, 0.06)
			var r2: Vector3 = V.call(0.1, -0.25, -0.3)
			var up: Vector3 = V.call(0, 0, 1.0)
			return [[0.0, Z, Z], [0.45, s1, r1, {}, "cloth"], [1.2, s1, r1 * 1.08],
				[1.4, s2, r2, {"bolt": [Z, up]}, "bolt_up"],
				[1.6, s2, r2, {"bolt": [V.call(0, 0, 0.08), up]}, "slide_back"],
				[1.9, s2, r2, {"bolt": [V.call(0, 0, 0.08), up]}],
				[2.05, s2, r2, {"bolt": [Z, up]}, "slide_fwd"],
				[2.2, s2, r2, {}, "bolt_up"], [2.8, Z, Z]]
		"rocket":
			var s1: Vector3 = V.call(-0.05, 0.08, 0.06)
			var r1: Vector3 = V.call(0.1, 0.35, 0.4)
			return [[0.0, Z, Z], [0.5, s1, r1, {}, "cloth"], [1.3, s1, r1 * 1.15],
				[1.5, s1, r1 * 1.15, {"warhead": [V.call(0, 0, -0.01), V.call(0, 0, 0.6)]}, "knock"],
				[1.8, s1, r1 * 1.15], [2.6, Z, Z]]
		"chainsword", "breaker":
			# Show the edge, then roll the blade over the wrist.
			var s1: Vector3 = V.call(-0.15, 0.05, 0.1)
			var r1: Vector3 = V.call(0.5, 0.7, 1.0)
			var flip: Vector3 = V.call(0, 0, PI)
			return [[0.0, Z, Z], [0.45, s1, r1, {}, "cloth"], [1.3, s1, r1 * 1.05],
				[1.8, s1, r1 + flip, {}, "shove"], [2.5, s1, r1 + flip], [3.0, Z, Z + flip * 0.0]]
	# Everything else: turn it to one side, then the other.
	return [[0.0, Z, Z], [0.45, V.call(-0.1, 0.06, 0.05), V.call(0.15, 0.5, 0.8), {}, "cloth"],
		[1.4, V.call(-0.1, 0.07, 0.05), V.call(0.1, 0.6, 0.9)],
		[1.9, V.call(-0.04, 0.05, 0.03), V.call(0.25, -0.4, -0.6), {}, "cloth"],
		[2.6, V.call(-0.04, 0.05, 0.03), V.call(0.2, -0.5, -0.7)], [3.0, Z, Z]]


# ---------------------------------------------------------------- melee knife

# Two strikes in camera space (the knife's blade points along its -z):
# a backhand slash from right to left, then an overhand stab.
const MELEE_SLASH := [
	[0.0, Vector3(0.36, -0.12, -0.5), Vector3(0.1, 0.7, -0.9)],
	[0.2, Vector3(0.44, 0.0, -0.46), Vector3(0.25, 0.85, -1.1)],
	[0.48, Vector3(0.0, -0.06, -0.64), Vector3(-0.05, 0.35, -0.2)],
	[0.68, Vector3(-0.35, -0.18, -0.59), Vector3(-0.25, 0.0, 0.5)],
	[1.0, Vector3(-0.45, -0.6, -0.49), Vector3(-0.5, -0.1, 0.9)],
]
const MELEE_STAB := [
	[0.0, Vector3(0.12, -0.55, -0.44), Vector3(0.6, 0.2, 0.3)],
	[0.24, Vector3(0.14, 0.12, -0.36), Vector3(1.15, 0.15, 0.25)],
	[0.46, Vector3(0.02, -0.06, -0.76), Vector3(-0.25, 0.05, 0.1)],
	[0.62, Vector3(0.0, -0.1, -0.72), Vector3(-0.3, 0.05, 0.15)],
	[1.0, Vector3(0.22, -0.6, -0.44), Vector3(-0.6, 0.0, 0.4)],
]


func _update_knife(delta: float, k: float) -> void:
	for p in _trail_pts:
		p[2] += delta
	while not _trail_pts.is_empty() and float(_trail_pts[0][2]) > 0.12:
		_trail_pts.pop_front()
	if _knife == null:
		_draw_trail(Color(1.0, 0.75, 0.6) if _gore > 0.2 else Color(0.85, 0.95, 1.0))
		return
	_knife.visible = _melee > 0.0
	if _knife_sleeve:
		_knife_sleeve.visible = _melee > 0.0
	if _melee > 0.0:
		var s := _sample(MELEE_SLASH if _melee_combo == 0 else MELEE_STAB, k, {})
		_knife.position = s[0]
		_knife.rotation = s[1]
		if _knife_sleeve:
			_aim_limb(_knife_sleeve, _knife.transform * Vector3(0.0, -0.01, 0.1), Vector3(0.32, -0.62, 0.45))
		if k > 0.18 and k < 0.72:
			_trail_pts.append([_knife.transform * Vector3(0, 0, -0.25), _knife.transform * Vector3(0, 0, -0.07), 0.0])
	_draw_trail(Color(0.85, 0.95, 1.0))


func _draw_trail(c: Color) -> void:
	if _trail_mesh == null:
		if _trail_pts.is_empty() or display:
			return
		_build_trail()
	_trail_mesh.clear_surfaces()
	if _trail_pts.size() >= 2:
		_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for p in _trail_pts:
			var a := clampf(1.0 - float(p[2]) / 0.12, 0.0, 1.0)
			_trail_mesh.surface_set_color(Color(c, a * 0.55))
			_trail_mesh.surface_add_vertex(p[0])
			_trail_mesh.surface_set_color(Color(c, 0.0))
			_trail_mesh.surface_add_vertex(p[1])
		_trail_mesh.surface_end()


# ---------------------------------------------------------------- helmet switch arm

const ARM_KEYS := [
	[0.0, Vector3(-0.34, -0.5, -0.2), Vector3(0.4, 0.5, 0.3)],
	[0.26, Vector3(-0.25, 0.02, -0.24), Vector3(1.0, 0.9, 0.7)],
	[0.32, Vector3(-0.27, 0.06, -0.21), Vector3(1.05, 0.95, 0.75)],
	[0.44, Vector3(-0.25, 0.02, -0.24), Vector3(1.0, 0.9, 0.7)],
	[0.75, Vector3(-0.34, -0.55, -0.15), Vector3(0.4, 0.5, 0.3)],
]


## Left arm: gloved pointing hand, wrist computer and sleeve, in camera space.
func _build_arm() -> void:
	_arm = Node3D.new()
	get_parent().add_child(_arm)
	_arm.visible = false
	var glove := Mat.organic(Color(0.07, 0.065, 0.06), 0.4, 0.0, 0.65, 0.0, 3)
	var sleeve: Material = sleeve_mat if sleeve_mat else Mat.organic(Color(0.2, 0.22, 0.16), 0.5, 0.1, 0.9, 0.0, 4)
	var body_node := gun
	gun = _arm # _limb / _model_mesh build into `gun`
	if glb().has("Hand_Point"):
		var h := _model_mesh("Hand_Point", {"Glove": glove, "GlovePad": Mat.flat(Color(0.05, 0.055, 0.05), 0.6, 0.3)}, _arm)
		h.transform = Transform3D(Basis().scaled(Vector3(-1, 1, 1)), Vector3.ZERO)
		var b := _model_mesh("Bracer", {}, _arm)
		b.transform = Transform3D(Basis.from_euler(Vector3(-PI / 2.0, 0, 0)).scaled(Vector3(-1, 1, 1)), Vector3(-0.025, -0.06, 0.1))
	else:
		_blob(Vector3.ZERO, Vector3(0.05, 0.07, 0.09), glove)
	gun = body_node
	_arm_sleeve = _sleeve_mesh(0.05)
	_arm_sleeve.material_override = sleeve


func _update_arm(_delta: float) -> void:
	if _arm == null or _arm_t < 0.0:
		return
	_arm_t += _delta
	var dur: float = ARM_KEYS[-1][0]
	if _arm_t >= dur:
		_arm_t = -1.0
		_arm.visible = false
		_arm_sleeve.visible = false
		return
	_arm.visible = true
	var s := _sample(ARM_KEYS, _arm_t, {})
	_arm.position = s[0]
	_arm.rotation = s[1]
	_arm_sleeve.visible = true
	_aim_limb(_arm_sleeve, _arm.transform * Vector3(-0.03, -0.07, 0.14), Vector3(-0.4, -0.6, 0.35))
	var dip := sin(PI * _arm_t / dur)
	position += Vector3(0.04, -0.08, 0.03) * dip
	rotation.z -= 0.18 * dip


## A sleeve capsule in camera space (a sibling of the gun), aimed each frame.
func _sleeve_mesh(radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = 1.0
	mi.mesh = cap
	mi.material_override = sleeve_mat if sleeve_mat else Mat.organic(Color(0.2, 0.22, 0.16), 0.5, 0.1, 0.9, 0.0, 4)
	mi.layers = LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	get_parent().add_child(mi)
	return mi


## Stretch and turn a 1 m capsule so it runs from a to b.
func _aim_limb(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var y := b - a
	var len := y.length()
	y = y / maxf(len, 0.001)
	var x := y.cross(Vector3.FORWARD).normalized()
	if x.length() < 0.1:
		x = Vector3.RIGHT
	var z := x.cross(y).normalized()
	var cap: CapsuleMesh = mi.mesh
	mi.transform = Transform3D(Basis(x, y * (len + cap.radius * 2.0), z), (a + b) * 0.5)


# ---------------------------------------------------------------- reload animation

## A capsule under `parent`, aimed each frame with _aim_limb.
func _limb_mesh(parent: Node3D, radius: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = 1.0
	mi.mesh = cap
	mi.material_override = mat
	_layer(mi)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Put the left hand at `pos` (gun space) turned by `rot` from its rest pose,
## and stretch the glove cuff, forearm and upper arm after it. The elbow
## follows the hand half way, so the arm bends rather than stretching.
func _pose_left_hand(pos: Vector3, rot: Vector3) -> void:
	_lh.transform = Transform3D(Basis.from_euler(_lh_rest_rot + rot).scaled(Vector3(-1, 1, 1)), pos)
	var wrist := _lh.transform * Vector3(0.03, -0.075, 0.08)
	var elbow := _l_elbow + (pos - _lh_rest_pos) * 0.55
	_aim_limb(_l_fore_limb, _lh.transform * Vector3(0.025, -0.05, 0.06), wrist)
	_aim_limb(_l_sleeve, wrist, elbow)
	_aim_limb(_l_upper, elbow, elbow + Vector3(-0.26, -0.42, 0.75))


## The keyframes of each gun's reload, over the reload's length (0..1).
## Keys: [t, left hand position (gun space), hand rotation from rest,
## {part: [pos, rot]}, sound, item held in the hand].
## Magazine guns: drop the mag, fetch a fresh one from the belt, seat it with
## a slap, then rack the slide / charging handle / bolt. The shotgun thumbs
## shells into the tube one at a time; the revolver swings its cylinder out,
## ejects and uses a speedloader; the launcher takes a new warhead up front.
func _reload_track(id: String) -> Array:
	var Z := Vector3.ZERO
	var fore := _lh_rest_pos
	var away := fore + Vector3(-0.12, -0.5, 0.28) # down at the belt, out of view
	var grab := Vector3(-PI / 2.0, 0.0, 0.0) if _lh_rest_rot.x > 1.0 else Vector3(-0.25, 0.0, -0.35) # hand upright round a mag
	match id:
		"shotgun", "auto_shotgun":
			var port: Vector3 = Vector3(0.0, -0.06, -0.01)
			var below := port + Vector3(-0.06, -0.32, 0.12)
			var prot := Vector3(-0.6, 0.0, 0.3)
			var keys := [[0.0, fore, Z], [0.06, below, prot, {}, "", "shell_12g"]]
			for i in 3:
				var b := 0.08 + i * 0.24
				keys.append([b, below, prot, {}, "", "shell_12g"])
				keys.append([b + 0.1, port + Vector3(0, -0.035, 0.03), prot, {}, "", "shell_12g"])
				keys.append([b + 0.15, port, prot, {}, "shell_in", ""])
				keys.append([b + 0.19, port + Vector3(0, -0.05, 0.04), prot, {}, "", ""])
			if id == "shotgun":
				var pk := {"pump": [Vector3(0, 0, 0.07), Z]}
				keys.append_array([[0.86, fore, Z], [0.91, fore + Vector3(0, 0, 0.07), Z, pk, "pump_back"],
					[0.96, fore, Z, {}, "pump_fwd"], [1.0, fore, Z]])
			else:
				var rack: Vector3 = _rest["bolt"].origin + Vector3(0.015, 0.03, 0.03)
				var bk := {"bolt": [Vector3(0, 0, 0.05), Z]}
				keys.append_array([[0.84, rack, Vector3(-1.0, 0.0, 0.8)], [0.9, rack + Vector3(0, 0, 0.05), Vector3(-1.0, 0.0, 0.8), bk, "slide_back"],
					[0.93, rack + Vector3(0, 0, 0.04), Vector3(-1.0, 0.0, 0.8), {}, "slide_fwd"], [1.0, fore, Z]])
			return keys
		"revolver":
			var cyl: Vector3 = _rest["cylinder"].origin
			var out := Vector3(-0.04, -0.008, 0.0)
			var co := {"cylinder": [out, Z]}
			var rear := cyl + out + Vector3(-0.01, -0.01, 0.05)
			return [[0.0, fore, Z], [0.1, cyl + Vector3(-0.03, -0.02, -0.03), Vector3(0.2, 0, 0.6), co, "cyl_open"],
				[0.22, cyl + out + Vector3(0, 0, -0.05), Vector3(0.6, 0, 0.6), co],
				[0.28, cyl + out + Vector3(0, 0, -0.03), Vector3(0.6, 0, 0.6), co, "shells_out"],
				[0.4, away, Vector3(0.6, 0, 0.6), co, "", "speedloader"],
				[0.52, away, Vector3(0.9, 0, 0.6), co, "", "speedloader"],
				[0.66, rear + Vector3(0, -0.02, 0.06), Vector3(1.2, 0, 0.4), co, "", "speedloader"],
				[0.72, rear, Vector3(1.2, 0, 0.4), co, "mag_in", "speedloader"],
				[0.78, rear + Vector3(-0.05, -0.08, 0.06), Vector3(1.0, 0, 0.4), co],
				[0.88, cyl + Vector3(-0.04, -0.02, 0.0), Vector3(0.2, 0, 0.6), {"cylinder": [Z, Vector3(0, 0, TAU)]}, "cyl_close"],
				[1.0, fore, Z]]
		"rocket":
			var wh: Vector3 = _rest["warhead"].origin
			var load := wh + Vector3(-0.03, -0.06, -0.05)
			var front := Vector3(0, -0.3, -0.35)
			return [[0.0, fore, Z], [0.14, fore + Vector3(-0.05, 0.02, -0.25), Vector3(0.0, 0, 0.4)],
				[0.32, away, Vector3(0.3, 0, 0.4)],
				[0.42, away, Vector3(0.3, 0, 0.4), {"warhead": [away - load + front, Z]}],
				[0.62, load + Vector3(0, 0, -0.18), Vector3(0.0, 0, 0.3), {"warhead": [Vector3(0, 0, -0.18), Z]}, "rocket_load"],
				[0.76, load, Vector3(0.0, 0, 0.3), {"warhead": [Z, Z]}],
				[0.8, load + Vector3(0, -0.01, 0.0), Vector3(0.0, 0, 0.3), {}, "mag_in"],
				[1.0, fore, Z]]
	if not parts.has("mag"):
		return []
	# Magazine-fed: pistol, SMG, rifle, sniper.
	var mag: Vector3 = _rest["mag"].origin + Vector3(-0.005, -0.08, 0.005)
	var dm := Vector3(0, -0.12, 0.03)
	var md := func(d: Vector3) -> Dictionary: return {"mag": [d, Z]}
	var keys := [[0.0, fore, Z], [0.1, mag + Vector3(0, -0.025, 0), grab],
		[0.16, mag, grab, md.call(Z), "mag_out"],
		[0.26, mag + dm, grab, md.call(dm)],
		[0.36, away, grab, md.call(away - mag)],
		[0.46, away, grab, md.call(away - mag)],
		[0.58, mag + Vector3(0, -0.1, 0.02), grab, md.call(Vector3(0, -0.1, 0.02))],
		[0.64, mag + Vector3(0, 0.006, 0), grab, md.call(Z), "mag_in"],
		[0.7, mag + Vector3(0, -0.01, 0), grab]]
	var rack_part := ""
	for pn in ["charge", "slide", "bolt"]:
		if parts.has(pn):
			rack_part = pn
			break
	if rack_part == "":
		keys.append([1.0, fore, Z])
		return keys
	var rk: Vector3 = _rest[rack_part].origin
	var rrot := Vector3(-1.1, 0.0, 0.7)
	if rack_part == "slide": # pistol: pinch the rear of the slide
		rk = Vector3(-0.01, 0.03, 0.03)
		rrot = Vector3(-1.3, 0.0, 1.2)
	elif rack_part == "charge":
		rk += Vector3(-0.01, 0.03, 0.03)
	elif id == "sniper": # reach over to the bolt handle on the right
		rk = Vector3(0.05, 0.02, 0.05)
		rrot = Vector3(-0.6, 0.0, 1.6)
	else:
		rk += Vector3(-0.02, 0.0, 0.01)
	if id == "sniper":
		var up := Vector3(0, 0, 1.0)
		keys.append_array([[0.74, rk, rrot],
			[0.78, rk + Vector3(-0.005, 0.02, 0), rrot, {"bolt": [Z, up]}, "bolt_up"],
			[0.84, rk + Vector3(-0.005, 0.02, 0.08), rrot, {"bolt": [Vector3(0, 0, 0.08), up]}, "slide_back"],
			[0.89, rk + Vector3(-0.005, 0.02, 0), rrot, {"bolt": [Z, up]}, "slide_fwd"],
			[0.92, rk, rrot, {}, "bolt_up"], [1.0, fore, Z]])
		return keys
	var pull := Vector3(0, 0, 0.035 if rack_part == "slide" else 0.05)
	keys.append_array([[0.76, rk, rrot],
		[0.82, rk + pull, rrot, {rack_part: [pull, Z]}, "slide_back"],
		[0.85, rk + pull + Vector3(-0.01, 0.0, 0.01), rrot, {}, "slide_fwd"],
		[1.0, fore, Z]])
	return keys


# ---------------------------------------------------------------- akimbo

const AKIMBO_LEFT := Vector3(-0.4, 0.0, 0.03) # left gun, relative to the right one


## Akimbo: a copy of the gun in the left hand. The usual support hand comes off
## the right gun and grips the second one instead; each gun gets its own flash.
func _build_akimbo(base: String) -> void:
	gun2 = Node3D.new()
	add_child(gun2)
	gun2.position = AKIMBO_LEFT
	for i in _model_children:
		gun2.add_child(gun.get_child(i).duplicate())
	if _lh:
		for n in [_lh, _l_fore_limb, _l_sleeve, _l_upper]:
			if n:
				n.queue_free()
		_lh = null
		_held = {}
		_l_fore_limb = null
		_l_sleeve = null
		_l_upper = null
	var grip := Vector3(0, -0.08, 0.025) if base == "pistol" else (Vector3(0, -0.09, 0.0) if base == "revolver" else Vector3(0, -0.07, 0.06))
	var glove := Mat.organic(Color(0.07, 0.065, 0.06), 0.4, 0.0, 0.65, 0.0, 3)
	var sleeve: Material = sleeve_mat if sleeve_mat else Mat.organic(Color(0.2, 0.22, 0.16), 0.5, 0.1, 0.9, 0.0, 4)
	var keep := gun
	gun = gun2
	if display:
		pass
	elif glb().has("Hand_Grip"):
		var lh := _model_mesh("Hand_Grip", {"Glove": glove, "GlovePad": Mat.flat(Color(0.05, 0.055, 0.05), 0.6, 0.3)}, gun2)
		lh.transform = Transform3D(Basis.from_euler(Vector3(0.25, 0, 0)).scaled(Vector3(-1, 1, 1)), grip)
	else:
		_blob(grip, Vector3(0.05, 0.07, 0.09), glove)
	if not display:
		var hand := grip + Vector3(-0.012, -0.01, 0.0)
		var elbow := hand + Vector3(-0.09, -0.16, 0.22)
		_limb(hand + Vector3(0, -0.02, 0.03), elbow, 0.035, glove)
		_limb(elbow, elbow + Vector3(-0.22, -0.42, 0.75), 0.055, sleeve)
		_limb(hand + Vector3(0, -0.01, 0.06), elbow, 0.045, sleeve)
	gun = keep
	# Second muzzle flash.
	var m2 := Node3D.new()
	m2.position = muzzle.position
	gun2.add_child(m2)
	var keep_m := muzzle
	var keep_f := flash
	var keep_l := flash_light
	muzzle = m2
	_build_flash()
	flash2 = flash
	flash2_light = flash_light
	muzzle = keep_m
	flash = keep_f
	flash_light = keep_l
	flash2.visible = false
	flash2_light.visible = false
