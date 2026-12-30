extends Node
## Global game state that survives scene changes. Autoloaded as "Game".
##
## Owns: campaign progress, your money and loadout, settings, and the flow
##   menu -> chapter (level.tscn) -> next chapter ... -> ending (shop.tscn shows only the ending now)
##
## Scene changes are driven by the host via RPCs so every peer moves together.
## Money and loadout are kept per player on that player's own machine (co-op, so
## we trust clients); the host tells a player when they earned money.

signal money_changed
signal shop_ready_changed
signal graphics_changed # the level listens and re-applies its effects

const Campaign = preload("res://data/campaign.gd")
const Catalog = preload("res://data/catalog.gd")

const MENU_SCENE := "res://scenes/menu.tscn"
const LEVEL_SCENE := "res://scenes/level.tscn"
const SHOP_SCENE := "res://scenes/shop.tscn"
const SETTINGS_PATH := "user://settings.cfg"

var in_campaign := false
var mode := "campaign" # or "pvp" (free-for-all, data/pvp.gd)
var pvp_map := 0 # index into PvP.MAPS
var chapter_index := 0
var showing_ending := false
var money := 0
## Your gear. primary/secondary are weapon ids from Catalog.WEAPONS ("" = none).
var loadout := {}
var stats := {"kills": 0, "specials": 0, "headshots": 0, "downs": 0, "bosses": 0}
var seen_cutscenes := {} # chapter index -> true, so a restart skips the intro
var shop_ready := {} # host only: peer_id -> true
var menu_message := "" # shown on the menu after e.g. a disconnect

var settings := {"mouse_sensitivity": 1.0, "volume": 0.8, "fullscreen": false, "name": "Survivor",
	"fov": 95.0, "vsync": true, "render_scale": 1.0, "preset": 2,
	"shadows": true, "volumetric_fog": true, "reflections": true, "ssao": true, "bloom": true,
	"film_fx": true, "msaa": false, "aniso": true, "brightness": 1.0, "ssil": true, "auto_perf": true,
	"ink": true, "lofi": true, "smog": true, "camera_bob": true, "difficulty": 1, "binds": {}, "armor": {"set": "ranger", "paint": 0, "trim": 0, "visor": 1}}

## Graphics presets: [shadows, volumetric_fog, reflections, ssao, bloom, film_fx, msaa, aniso, render_scale]
const PRESETS := [
	# shadows, vol. fog, reflections, ssao, bloom, film fx, msaa, aniso, render scale, ssil
	[false, false, false, false, true, false, false, false, 0.7, false], # Low
	[true, false, false, true, true, true, false, true, 0.85, false],    # Medium
	[true, true, true, true, true, true, false, true, 1.0, true],        # High
	[true, true, true, true, true, true, true, true, 1.0, true],         # Ultra
]
## Command line options for quick testing, e.g.  -- --host --chapter=2
var cmd := {}

var _snapshot := {} # money/loadout at chapter start, restored if the team wipes
var checkpoint := "" # a mid-chapter checkpoint reached this chapter (e.g. "cave"); a wipe restarts there


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[Dark Matter] ", preload("res://data/version.gd").label())
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_title("Dark Matter")
	_parse_args()
	_setup_input()
	load_settings()
	apply_binds()
	reset_loadout()
	# Godot asks Windows for the high-performance (NVIDIA/AMD) GPU automatically
	# on laptops with two GPUs. This line shows which one actually got picked.
	print("[Game] GPU: %s (%s)" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor()])
	Net.disconnected.connect(func(reason: String): quit_to_menu(reason))
	_prefetch_assets()


# ---------------------------------------------------------------- asset prefetch

## Load times between rounds: every model file and the level and shop scenes
## start loading on background threads at startup (while you're in the
## menu), and stay pinned here for the whole session, so no chapter, retry or
## shop visit waits on the disk for them again. (The level itself is built
## from code; its procedural materials and meshes are cached in Mat, Props
## and Humanoid across rounds too.)
var _prefetch: Array = []
var _pinned := {}


func _prefetch_assets() -> void:
	if cmd.has("noprefetch"):
		return
	var paths: Array = [LEVEL_SCENE, SHOP_SCENE]
	for f in ResourceLoader.list_directory("res://assets/models/"):
		if String(f).ends_with(".glb"):
			paths.append("res://assets/models/" + f)
	for p in paths:
		if ResourceLoader.load_threaded_request(p, "", true) == OK:
			_prefetch.append(p)
	set_process(true)


func _process(_delta: float) -> void:
	if _prefetch.is_empty():
		set_process(false)
		return
	for p in _prefetch.duplicate():
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			_pinned[p] = ResourceLoader.load_threaded_get(p)
			_prefetch.erase(p)
		elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_prefetch.erase(p)
	if _prefetch.is_empty():
		print("[Game] prefetched %d assets" % _pinned.size())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("fullscreen"):
		settings["fullscreen"] = not settings["fullscreen"]
		apply_settings()
		save_settings()


func reset_loadout() -> void:
	money = Catalog.MONEY["start"]
	loadout = {"primary": "", "primary2": "", "primary3": "", "secondary": "pistol", "special": "", "special_ammo": 0.0,
		"medkit": 0, "pills": 1, "grenade": 0, "molotov": 0, "armor": false}
	var sp := String(settings.get("start_primary", "")) if settings else ""
	if sp != "" and Catalog.WEAPONS.has(sp):
		loadout["primary"] = sp # the Loadout page's "start with" pick
	stats = {"kills": 0, "specials": 0, "headshots": 0, "downs": 0, "bosses": 0}
	seen_cutscenes.clear()


func current_chapter() -> Dictionary:
	return Campaign.CHAPTERS[clampi(chapter_index, 0, Campaign.CHAPTERS.size() - 1)]


## Difficulty: chosen on the host's menu and sent to everyone when the
## campaign starts, so every peer plays by the same numbers.
const DIFFICULTIES := ["RECRUIT", "VETERAN", "NIGHTMARE", "DARK MATTER"]
const DIFFICULTY_DESC := ["Enemies are weaker and hit softer. Hordes are smaller.", "The intended experience.",
	"Tougher, harder-hitting infected and bigger hordes.", "Everything wants you dead. Half as much health regenerates."]
const DIFFICULTY_TABLE := {
	"enemy_hp": [0.7, 1.0, 1.45, 2.0],
	"player_damage": [0.55, 1.0, 1.5, 2.2],
	"horde": [0.8, 1.0, 1.5, 2.0],
	"regen": [1.3, 1.0, 0.8, 0.5],
}
var difficulty := 1

func difficulty_value(key: String) -> float:
	return float(DIFFICULTY_TABLE[key][clampi(difficulty, 0, 3)])


func is_last_chapter() -> bool:
	return chapter_index >= Campaign.CHAPTERS.size() - 1


# ---------------------------------------------------------------- flow (host calls these)

func start_campaign(from_chapter: int = 0) -> void:
	if not multiplayer.is_server():
		return
	var diff := int(cmd.get("difficulty", settings.get("difficulty", 1))) # --difficulty=N: dev override
	_begin_campaign.rpc(from_chapter, diff)


@rpc("authority", "call_local", "reliable")
func _begin_campaign(from_chapter: int, diff: int = 1) -> void:
	mode = "campaign"
	difficulty = diff
	reset_loadout()
	in_campaign = true
	showing_ending = false
	_load_chapter(from_chapter)


func _load_chapter(index: int) -> void:
	chapter_index = index
	_snapshot = {"money": money, "loadout": loadout.duplicate(true)}
	checkpoint = ""
	get_tree().change_scene_to_file(LEVEL_SCENE)


# ---------------------------------------------------------------- PvP

## The class this player picked (one of PvP.CLASSES, or the saved custom one).
func pvp_class() -> Dictionary:
	var PvP = load("res://data/pvp.gd")
	var i := int(settings.get("pvp_class", 0))
	if i >= 0 and i < PvP.CLASSES.size():
		return PvP.CLASSES[i]
	var c: Dictionary = settings.get("pvp_custom", {})
	if c.is_empty():
		return PvP.CLASSES[0]
	return c


## Host: start (or restart) a free-for-all match for everyone in the lobby.
func start_pvp(map_index: int = -1) -> void:
	if map_index < 0:
		map_index = int(settings.get("pvp_map", 0)) if map_index == -1 else pvp_map
	if multiplayer.is_server():
		_begin_pvp.rpc(map_index)


@rpc("authority", "call_local", "reliable")
func _begin_pvp(map_index: int = 0) -> void:
	pvp_map = map_index
	mode = "pvp"
	difficulty = 1
	in_campaign = true
	showing_ending = false
	pvp_loadout()
	get_tree().paused = false
	get_tree().change_scene_to_file(LEVEL_SCENE)


## Every life in PvP starts from the class build.
func pvp_loadout() -> void:
	var c := pvp_class()
	loadout = {"primary": String(c["primary"]), "secondary": String(c["secondary"]), "special": "", "special_ammo": 0.0,
		"medkit": 0, "pills": 0, "grenade": 1 if String(c.get("lethal", "none")) == "frag" else 0, "molotov": 0, "armor": false}


func server_chapter_complete(alive_peers: Array) -> void:
	if not multiplayer.is_server():
		return
	shop_ready.clear()
	_chapter_complete.rpc(alive_peers)


@rpc("authority", "call_local", "reliable")
func _chapter_complete(alive_peers: Array) -> void:
	money += Catalog.MONEY["chapter_bonus"]
	if multiplayer.get_unique_id() in alive_peers:
		money += Catalog.MONEY["alive_bonus"]
	Platform.unlock_achievement("CHAPTER_%d" % (chapter_index + 1))
	showing_ending = is_last_chapter()
	if showing_ending:
		Platform.unlock_achievement("CAMPAIGN_COMPLETE")
	shop_ready.clear()
	if showing_ending: # the finale: shop.tscn shows the ending screen
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file(SHOP_SCENE)
		return
	# No shop between chapters: everyone goes straight on to the next one
	# (this RPC reaches every peer, so each loads it itself).
	_load_chapter(chapter_index + 1)


func server_restart_chapter() -> void:
	if multiplayer.is_server():
		_restart_chapter.rpc()


@rpc("authority", "call_local", "reliable")
func _restart_chapter() -> void:
	money = _snapshot.get("money", money)
	loadout = _snapshot.get("loadout", loadout).duplicate(true)
	get_tree().change_scene_to_file(LEVEL_SCENE)


## Called by the shop's Ready button.
func set_shop_ready() -> void:
	_shop_ready.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _shop_ready() -> void:
	if not multiplayer.is_server():
		return
	shop_ready[Net.sender_id()] = true
	_sync_shop_ready.rpc(shop_ready)
	for id in Net.players.keys():
		if not shop_ready.has(id):
			return
	_next_chapter.rpc()


@rpc("authority", "call_local", "reliable")
func _sync_shop_ready(ready: Dictionary) -> void:
	shop_ready = ready
	shop_ready_changed.emit()


@rpc("authority", "call_local", "reliable")
func _next_chapter() -> void:
	_load_chapter(chapter_index + 1)


## Host -> player: you earned money (kills etc).
func award(peer_id: int, amount: int) -> void:
	if multiplayer.is_server():
		_add_money.rpc_id(peer_id, amount)


@rpc("authority", "call_local", "reliable")
func _add_money(amount: int) -> void:
	money += amount
	money_changed.emit()


func quit_to_menu(message: String = "") -> void:
	in_campaign = false
	mode = "campaign"
	showing_ending = false
	menu_message = message
	Net.leave()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)


# ---------------------------------------------------------------- shop

func can_buy(item_id: String) -> String:
	var item := Catalog.shop_item(item_id)
	if item.is_empty():
		return "Unknown item"
	if money < int(item["price"]):
		return "Not enough cash"
	match item["kind"]:
		"weapon":
			var slot_key := "primary" if Catalog.WEAPONS[item_id]["slot"] == 0 else "secondary"
			if loadout[slot_key] == item_id:
				return "Owned"
		"item":
			if int(loadout[item_id]) >= int(item["max"]):
				return "Full"
		"upgrade":
			if loadout.get(item_id, false):
				return "Owned"
	return ""


func buy(item_id: String) -> bool:
	if can_buy(item_id) != "":
		return false
	var item := Catalog.shop_item(item_id)
	money -= int(item["price"])
	match item["kind"]:
		"weapon":
			var slot_key := "primary" if Catalog.WEAPONS[item_id]["slot"] == 0 else "secondary"
			loadout[slot_key] = item_id
		"item":
			loadout[item_id] = int(loadout[item_id]) + 1
		"upgrade":
			loadout[item_id] = true
	money_changed.emit()
	return true


# ---------------------------------------------------------------- settings & input

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		for key in settings.keys():
			settings[key] = cfg.get_value("settings", key, settings[key])
	if cmd.has("name"):
		settings["name"] = cmd["name"]
	Net.local_name = Platform.get_player_name(settings["name"])
	Net.local_armor = settings["armor"] if settings["armor"] is Dictionary else {}
	apply_settings()


func save_settings() -> void:
	if cmd.has("nosave"): # dev: recordings and tests never touch your saved settings
		return
	var cfg := ConfigFile.new()
	for key in settings.keys():
		cfg.set_value("settings", key, settings[key])
	cfg.save(SETTINGS_PATH)


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(clampf(settings["volume"], 0.0, 1.0)))
	if DisplayServer.get_name() == "headless":
		return
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if settings["fullscreen"] else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != mode:
		DisplayServer.window_set_mode(mode)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings["vsync"] else DisplayServer.VSYNC_DISABLED)
	# Whole-screen settings live on the root viewport.
	var vp := get_viewport()
	var scale := clampf(float(settings["render_scale"]), 0.5, 1.0)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale
	vp.msaa_3d = Viewport.MSAA_2X if settings["msaa"] else Viewport.MSAA_DISABLED
	# SMAA: much sharper than FXAA on thin things (rails, wires, sign text, the
	# far skyline) at nearly the same cost.
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if not settings["msaa"] else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.anisotropic_filtering_level = Viewport.ANISOTROPY_8X if settings["aniso"] else Viewport.ANISOTROPY_DISABLED
	# Shadow resolution follows the shadow toggle.
	RenderingServer.directional_shadow_atlas_set_size(4096 if settings["shadows"] else 1024, true)
	# Soft, contact-hardening shadow edges (sharp at the foot of a wall, soft
	# further out) instead of hard aliased ones.
	var soft := RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if settings["shadows"] else RenderingServer.SHADOW_QUALITY_SOFT_LOW
	RenderingServer.directional_soft_shadow_filter_set_quality(soft)
	RenderingServer.positional_soft_shadow_filter_set_quality(soft)
	graphics_changed.emit()


func apply_preset(index: int) -> void:
	if index < 0 or index >= PRESETS.size():
		return
	var p: Array = PRESETS[index]
	var keys := ["shadows", "volumetric_fog", "reflections", "ssao", "bloom", "film_fx", "msaa", "aniso", "render_scale", "ssil"]
	for i in keys.size():
		settings[keys[i]] = p[i]
	settings["preset"] = index
	apply_settings()
	save_settings()


func _parse_args() -> void:
	# Arguments after "--" on the command line, e.g. --join=127.0.0.1 --name=Bob
	for arg in OS.get_cmdline_user_args():
		var a: String = arg.trim_prefix("--")
		if "=" in a:
			cmd[a.get_slice("=", 0)] = a.get_slice("=", 1)
		else:
			cmd[a] = true


func _setup_input() -> void:
	# All controls are registered from code, so there is nothing to set up in the
	# editor. (You could also define them in Project Settings > Input Map.)
	_keys("move_forward", [KEY_W, KEY_UP])
	_keys("move_back", [KEY_S, KEY_DOWN])
	_keys("move_left", [KEY_A, KEY_LEFT])
	_keys("move_right", [KEY_D, KEY_RIGHT])
	_keys("jump", [KEY_SPACE])
	_keys("sprint", [KEY_SHIFT])
	_keys("crouch", [KEY_C, KEY_CTRL])
	_keys("reload", [KEY_R])
	_keys("interact", [KEY_E])
	_keys("weapon_primary", [KEY_1])
	_keys("weapon_primary2", [KEY_2])
	_keys("weapon_primary3", [KEY_3])
	_keys("weapon_secondary", [KEY_4])
	_keys("weapon_special", [KEY_5])
	_keys("use_medkit", [KEY_H])
	_keys("use_pills", [KEY_Q])
	_keys("throw_grenade", [KEY_X])
	_keys("melee", [KEY_G])
	_keys("infrared", [KEY_Y])
	_keys("throw_molotov", [KEY_K])
	_keys("ability", [KEY_F])
	_keys("launcher", [KEY_N])
	_keys("shove", [KEY_Z])
	_keys("inspect", [KEY_V])
	_keys("flashlight", [KEY_L])
	_keys("camera_toggle", [KEY_T])
	_keys("barricade", [KEY_B])
	_keys("menu", [KEY_ESCAPE])
	_keys("fullscreen", [KEY_F11])
	_mouse("shoot", MOUSE_BUTTON_LEFT)
	_mouse("aim", MOUSE_BUTTON_RIGHT)
	_mouse("shove", MOUSE_BUTTON_MIDDLE)


## Rebindable actions, in the order the Controls screen lists them.
const REBINDABLE := [["move_forward", "Move forward"], ["move_back", "Move back"], ["move_left", "Move left"], ["move_right", "Move right"],
	["jump", "Jump"], ["sprint", "Sprint"], ["crouch", "Crouch / slide"], ["shoot", "Shoot"], ["aim", "Aim down sights"],
	["reload", "Reload"], ["interact", "Use / revive"], ["melee", "Melee"], ["shove", "Shove"], ["weapon_primary", "Primary weapon 1"],
	["weapon_primary2", "Primary weapon 2"], ["weapon_primary3", "Primary weapon 3"], ["weapon_secondary", "Sidearm"], ["weapon_special", "Special weapon"], ["use_medkit", "Trauma kit"], ["use_pills", "Combat stim"],
	["throw_grenade", "Frag grenade"], ["throw_molotov", "Firebomb"], ["ability", "Class ability"], ["launcher", "Underbarrel launcher"], ["barricade", "Build barricade"], ["infrared", "Infrared sight"],
	["flashlight", "Flashlight"], ["camera_toggle", "First / third person"], ["inspect", "Inspect weapon"]]

## Saved binds are {action: "k:<physical keycode>" or "m:<mouse button>"}.
func apply_binds() -> void:
	var binds: Dictionary = settings.get("binds", {}) if settings.get("binds", {}) is Dictionary else {}
	for action in binds.keys():
		if not InputMap.has_action(action):
			continue
		# v2.2 moved sidearm / special to 4 / 5: drop old saved binds still on 2 / 3.
		if action in ["weapon_secondary", "weapon_special"] and String(binds[action]) in ["k:%d" % KEY_2, "k:%d" % KEY_3]:
			continue
		var ev := decode_bind(String(binds[action]))
		if ev == null:
			continue
		InputMap.action_erase_events(action)
		InputMap.action_add_event(action, ev)


func decode_bind(code: String) -> InputEvent:
	if code.begins_with("k:"):
		var k := InputEventKey.new()
		k.physical_keycode = int(code.substr(2)) as Key
		return k
	if code.begins_with("m:"):
		var m := InputEventMouseButton.new()
		m.button_index = int(code.substr(2)) as MouseButton
		return m
	return null


func encode_bind(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var kc: int = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
		return "k:%d" % kc
	if ev is InputEventMouseButton:
		return "m:%d" % ev.button_index
	return ""


func bind_label(action: String) -> String:
	var names: Array = []
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var kc: int = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
			names.append(OS.get_keycode_string(kc).to_upper())
		elif ev is InputEventMouseButton:
			names.append({1: "LMB", 2: "RMB", 3: "MMB", 4: "WHEEL UP", 5: "WHEEL DOWN", 8: "MOUSE 4", 9: "MOUSE 5"}.get(ev.button_index, "MOUSE %d" % ev.button_index))
	return " / ".join(names)


func set_bind(action: String, ev: InputEvent) -> void:
	var code := encode_bind(ev)
	if code == "":
		return
	settings["binds"][action] = code
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, decode_bind(code))
	save_settings()


func reset_binds() -> void:
	settings["binds"] = {}
	for a in InputMap.get_actions():
		if not String(a).begins_with("ui_"):
			InputMap.erase_action(a)
	_setup_input()
	save_settings()


func _keys(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
