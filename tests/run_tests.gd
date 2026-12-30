extends SceneTree
## Dark Matter unit / regression tests. Godot has no built-in test framework,
## so this is a tiny one: every `test_*` method in the suites below runs, each
## `check()` that fails is printed, and the process exits with the number of
## failures (0 = all passed), so a build script or CI can stop on a failure.
##
## Run (headless, no window, no Steam):
##   godot --headless --path . -s res://tests/run_tests.gd
##   tools/run_tests.sh   (same, finds Godot for you)
##
## What it guards against (each of these has actually broken before):
##   - a script that no longer parses (every .gd file is compiled)
##   - an @rpc annotation knocked off its function (enemies stopped doing
##     damage when receive_damage lost its @rpc)
##   - catalog entries missing keys, unknown weapon kinds, models missing
##     from weapons.glb, campaign chapters naming enemies that don't exist
##   - difficulty tables out of order (higher difficulty must be harder)
##   - the 3-primaries + pistol inventory rule
##   - version.json malformed or out of step with project.godot

const Catalog = preload("res://data/catalog.gd")
const Campaign = preload("res://data/campaign.gd")
const Classes = preload("res://data/classes.gd")
const Version = preload("res://data/version.gd")

var _fails := 0
var _checks := 0
var _current := ""


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	print("Dark Matter tests  -  ", Version.label())
	var names: Array = []
	for m in get_method_list():
		var n := String(m["name"])
		if n.begins_with("test_"):
			names.append(n)
	names.sort()
	for n in names:
		_current = n
		var before := _fails
		call(n)
		print("  %s  %s" % ["ok  " if _fails == before else "FAIL", n])
	print("%d checks, %d failed, %d ms" % [_checks, _fails, Time.get_ticks_msec() - t0])
	quit(mini(_fails, 255))


func check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("    FAIL [%s] %s" % [_current, what])


# ---------------------------------------------------------------- helpers

func _gd_files(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		if sub.begins_with(".") or sub in ["addons", "build", "tools", "prototypes"]:
			continue
		_gd_files(dir.path_join(sub), out)


func _source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f else ""


func _project_scripts() -> Array:
	var files: Array = []
	for root in ["res://autoload", "res://data", "res://scripts"]:
		_gd_files(root, files)
	return files


# ---------------------------------------------------------------- suites

## Every game script compiles (a parse error anywhere fails here, not mid-game).
func test_all_scripts_compile() -> void:
	var files := _project_scripts()
	check(files.size() > 20, "found the project's scripts (%d)" % files.size())
	for p in files:
		var s = load(p)
		check(s != null and (s as Script).can_instantiate() or s is Script and (s as Script).is_abstract(), "compiles: %s" % p)


## Every function called with .rpc()/.rpc_id() has an @rpc annotation right
## above it. Without one the call fails at runtime ("Unable to get the RPC
## configuration") and, e.g., players stop taking damage.
func test_rpc_annotations() -> void:
	var funcs := {} # name -> true if annotated
	var called := {} # name -> first file that calls it
	var call_re := RegEx.create_from_string("\\b([a-z_][a-zA-Z0-9_]*)\\.rpc(?:_id)?\\(")
	for p in _project_scripts():
		var lines := _source(p).split("\n")
		for i in lines.size():
			var line: String = lines[i]
			if line.begins_with("func ") or line.begins_with("static func "):
				var nm := line.trim_prefix("static ").trim_prefix("func ").get_slice("(", 0).strip_edges()
				var k := i - 1
				while k >= 0 and (lines[k].strip_edges() == "" or lines[k].strip_edges().begins_with("#")):
					k -= 1
				var ann := k >= 0 and lines[k].strip_edges().begins_with("@rpc")
				funcs[nm] = bool(funcs.get(nm, false)) or ann
			for m in call_re.search_all(line):
				var nm2 := m.get_string(1)
				if not called.has(nm2):
					called[nm2] = p
	var n := 0
	for nm in called:
		if funcs.has(nm): # (calls on a Callable variable have no func to check)
			n += 1
			check(bool(funcs[nm]), "func %s is called with .rpc() (in %s) but has no @rpc" % [nm, called[nm]])
	check(n > 30, "found the RPC functions (%d)" % n)
	check(bool(funcs.get("receive_damage", false)), "player.receive_damage is an @rpc")


const KINDS := ["gun", "beam", "flame", "chainsword", "charge", "rocket", "launcher", "wonder", "sawgun", "melee", "sword", "arcblade"]

func test_weapon_catalog() -> void:
	var player_src := _source("res://scripts/actors/player.gd")
	for id in Catalog.WEAPONS:
		var w: Dictionary = Catalog.WEAPONS[id]
		var kind := String(w.get("kind", "gun"))
		check(w.has("name") and String(w["name"]) != "", "%s has a name" % id)
		check(int(w.get("slot", -1)) in [0, 1, 2], "%s has slot 0/1/2" % id)
		check(kind in KINDS, "%s kind '%s' is known" % [id, kind])
		check(player_src.contains("\"%s\":" % kind) or kind == "gun", "player.gd handles kind '%s'" % kind)
		check(float(w.get("damage", 0.0)) > 0.0 or kind in ["wonder"], "%s does damage" % id)
		if kind in ["gun", "sawgun"]:
			for k in ["rate", "mag", "reserve", "reload", "spread", "range"]:
				check(w.has(k), "%s (%s) has '%s'" % [id, kind, k])
			check(float(w["rate"]) > 0.0, "%s fires at a positive rate" % id)
	for list in [Catalog.STARTER_WEAPONS, Catalog.DROP_WEAPONS, Catalog.SPECIAL_WEAPONS]:
		for id in list:
			check(Catalog.WEAPONS.has(id), "listed weapon %s exists" % id)


## Melee is meant to be short and brutal: tight reach, heavy hits.
func test_melee_reach() -> void:
	for id in Catalog.WEAPONS:
		var w: Dictionary = Catalog.WEAPONS[id]
		var kind := String(w.get("kind", ""))
		if kind == "melee":
			var cap := 3.4 if w.get("polearm", false) else 2.3 # polearms trade speed for reach
			check(float(w["range"]) <= cap, "%s reach %.1f <= %.1f m" % [id, float(w["range"]), cap])
			check(float(w["damage"]) >= 100.0, "%s hits hard (%.0f)" % [id, float(w["damage"])])
			check(w.has("swing") and w.has("force"), "%s has swing and force" % id)
		if kind == "chainsword": # a gun too now: "range" is the bolts', "swing_range" the blade's
			var reach := float(w.get("swing_range", w["range"]))
			check(reach <= 2.6, "%s blade reach %.1f <= 2.6 m" % [id, reach])
	var saw: Dictionary = Catalog.WEAPONS.get("sawcarbine", {})
	check(not saw.is_empty() and not saw.has("fuel"), "the Sawcarbine blade has no fuel limit")
	var rip: Dictionary = Catalog.WEAPONS.get("ripsaw", {})
	check(float(rip.get("saw_regen", 0.0)) > 0.0, "the Ripsaw refuels")


## Weapons with a "model" have it (and any __mag part) in weapons.glb.
func test_weapon_models_exist() -> void:
	var scene: PackedScene = load("res://assets/models/weapons.glb")
	check(scene != null, "weapons.glb loads")
	if scene == null:
		return
	var inst := scene.instantiate()
	var names := {}
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		names[String(n.name)] = true
		stack.append_array(n.get_children())
	inst.free()
	for id in ["sawcarbine", "ak47", "dmr", "lmg", "machine_pistol", "cleaver", "sledge", "machete", "pistol", "rifle", "smg", "shotgun", "sniper"]:
		check(names.has(id), "weapons.glb has %s" % id)
	for part in ["sawcarbine__mag", "dmr__mag", "lmg__mag", "machine_pistol__slide", "machine_pistol__mag"]:
		check(names.has(part), "weapons.glb has %s" % part)


func test_vehicle_lods() -> void:
	# Cars and wrecks carry hand LODs, each lighter than the last, and the
	# placed model draws them by distance.
	var PropsS = load("res://scripts/level/props.gd")
	for pair in [["cars.glb", "Car_0"], ["cars.glb", "Car_2"], ["wrecks.glb", "Wreck_0"], ["wrecks.glb", "Wreck_1"]]:
		var prev: int = 1 << 30
		for i in 4:
			var m: Mesh = PropsS.model_mesh(pair[0], pair[1] + ("" if i == 0 else "_LOD%d" % i))
			check(m != null, "%s has %s LOD%d" % [pair[0], pair[1], i])
			if m == null:
				break
			var tris := 0
			for si in m.get_surface_count():
				tris += (m.surface_get_arrays(si)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			check(tris < prev, "%s LOD%d is lighter (%d tris)" % [pair[1], i, tris])
			prev = tris
	var holder := Node3D.new()
	var w: Node3D = PropsS.model(holder, "wrecks.glb", "Wreck_0", Vector3.ZERO, 0.0, 1.0, Vector3(2, 1.5, 4.7))
	var mi: MeshInstance3D = null
	for c in w.get_children():
		if c is MeshInstance3D:
			mi = c
	check(mi != null and mi.get_child_count() == 3 and mi.visibility_range_end > 0.0, "a placed wreck draws 3 LODs by distance")
	holder.free()


func test_weathered_models() -> void:
	# Weathered sets merge their plain flat-colour slots into one palette
	# surface; surfaces the game swaps by name keep their names.
	var PropsS = load("res://scripts/level/props.gd")
	var raw: PackedScene = load("res://assets/models/wrecks.glb")
	var inst := raw.instantiate()
	var orig := 0
	for mi in inst.find_children("Wreck_1", "MeshInstance3D", true, false):
		orig = (mi as MeshInstance3D).mesh.get_surface_count()
	inst.free()
	var m: Mesh = PropsS.model_mesh("wrecks.glb", "Wreck_1")
	check(m != null and m.get_surface_count() < orig, "Wreck_1: %d material slots merged to %d" % [orig, m.get_surface_count() if m else -1])
	var names := []
	for si in m.get_surface_count():
		names.append(m.surface_get_material(si).resource_name)
	check("Palette" in names, "Wreck_1 has a palette surface")
	var car: Mesh = PropsS.model_mesh("cars.glb", "Car_0")
	var cn := []
	for si in car.get_surface_count():
		cn.append(car.surface_get_material(si).resource_name)
	check("Paint" in cn and "Glass" in cn, "Car_0 keeps its Paint and Glass surfaces for per-car paint (%s)" % [cn])
	var shader: Shader = load("res://assets/shaders/weathered.gdshader")
	check(shader != null and shader.get_shader_uniform_list().size() >= 10, "weathered shader compiles")


func test_enemy_catalog_and_campaign() -> void:
	for id in Catalog.ENEMIES:
		var e: Dictionary = Catalog.ENEMIES[id]
		check(float(e.get("hp", 0.0)) > 0.0, "enemy %s has hp" % id)
	check(Catalog.ENEMIES.has("hexer"), "the Hexer spellcaster exists")
	var ids := {}
	for ch in Campaign.CHAPTERS:
		var cid := String(ch.get("id", ""))
		check(cid != "" and not ids.has(cid), "chapter id '%s' is unique" % cid)
		ids[cid] = true
		var specials: Dictionary = ch.get("specials", {})
		check(specials.size() >= 3, "%s has at least 3 special infected types (%d)" % [cid, specials.size()])
		check(specials.has("hexer"), "%s includes Hexers" % cid)
		for k in specials:
			check(Catalog.ENEMIES.has(k), "%s: special '%s' exists" % [cid, k])
		for ev in ch.get("events", []):
			if ev.has("boss"):
				check(Catalog.ENEMIES.has(String(ev["boss"])), "%s: boss '%s' exists" % [cid, ev["boss"]])


## Higher difficulty must never be easier.
func test_difficulty_scaling() -> void:
	var game: Script = load("res://autoload/game.gd")
	var table: Dictionary = game.get_script_constant_map()["DIFFICULTY_TABLE"]
	var names: Array = game.get_script_constant_map()["DIFFICULTIES"]
	check(names.size() == 4, "4 difficulties")
	for key in table:
		check((table[key] as Array).size() == names.size(), "%s has a value per difficulty" % key)
	for i in range(1, 4):
		check(table["enemy_hp"][i] >= table["enemy_hp"][i - 1], "enemy hp rises with difficulty")
		check(table["player_damage"][i] >= table["player_damage"][i - 1], "damage taken rises with difficulty")
		check(table["horde"][i] >= table["horde"][i - 1], "horde size rises with difficulty")
		check(table["regen"][i] <= table["regen"][i - 1], "regen falls with difficulty")
	check(table["player_damage"][0] > 0.0, "enemies do damage even on the easiest difficulty")


## 3 primaries + a sidearm (+ the special slot).
func test_inventory_slots() -> void:
	var P: Script = load("res://scripts/actors/player.gd")
	var held := ["rifle", "pistol", "", "", ""]
	check(P.target_slot(held, "machine_pistol", 1, 0) == 1, "a sidearm replaces the sidearm")
	check(P.target_slot(held, "rifle", 0, 0) == 0, "a gun you hold refills in place")
	check(P.target_slot(held, "smg", 0, 0) == 3, "a 2nd primary goes to the 2nd primary slot")
	held[3] = "smg"
	check(P.target_slot(held, "lmg", 0, 0) == 4, "a 3rd primary goes to the 3rd primary slot")
	held[4] = "lmg"
	check(P.target_slot(held, "dmr", 0, 3) == 3, "with 3 primaries, the one in hand is swapped")
	check(P.target_slot(held, "dmr", 0, 1) == 0, "holding the pistol, the first primary is swapped")
	check(P.target_slot(held, "dmr", 0, 1) != 1, "never replaces the sidearm with a primary")


func test_classes() -> void:
	check(Classes.ORDER.size() == 3, "three classes")
	for id in Classes.ORDER:
		var c: Dictionary = Classes.CLASSES.get(id, {})
		check(not c.is_empty(), "class %s exists" % id)
		check(float(c.get("cooldown", 0.0)) > 0.0, "%s has a cooldown" % id)
		check(String(c.get("ability", "")) != "" and String(c.get("desc", "")) != "", "%s is described" % id)
	check(Classes.info("nonsense")["name"] == Classes.info("jetstriker")["name"], "unknown class falls back")
	var src := _source("res://scripts/actors/player.gd")
	for id in Classes.ORDER:
		check(src.contains("\"%s\":" % id), "player.gd implements the %s ability" % id)


## Every power-up the level can place has a description when you take it.
func test_powerups() -> void:
	var B: Script = load("res://scripts/level/level_builder.gd")
	var perks: Dictionary = B.get_script_constant_map()["PERKS"]
	check(perks.size() >= 8, "at least 8 power-up kinds (%d)" % perks.size())
	var src := _source("res://scripts/actors/player.gd")
	for k in perks:
		check(src.contains("\"%s\": \"" % k), "player.gd describes power-up %s" % k)


func test_version() -> void:
	var v := Version.info()
	var parts := Version.version().split(".")
	check(parts.size() == 3, "version is MAJOR.MINOR.PATCH (%s)" % Version.version())
	for p in parts:
		check(p.is_valid_int(), "version part '%s' is a number" % p)
	check(Version.build() >= 1, "build number >= 1")
	check(v.has("save_format"), "version.json records the save format")
	check(String(ProjectSettings.get_setting("application/config/version", "")) == Version.version(),
		"project.godot config/version matches version.json")
	check(Version.label().begins_with("v" + Version.version()), "label starts with the version")


## Key bindings: every rebindable action has a default key.
func test_keybinds() -> void:
	var src := _source("res://autoload/game.gd")
	for action in ["weapon_primary", "weapon_primary2", "weapon_primary3", "weapon_secondary", "weapon_special", "ability", "throw_grenade", "throw_molotov"]:
		check(src.contains("_keys(\"%s\"" % action), "%s has a default key" % action)
