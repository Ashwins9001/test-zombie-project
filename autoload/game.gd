extends Node
## Global game state that survives scene changes. Autoloaded as "Game".
##
## Owns: campaign progress, your money and loadout, settings, and the flow
##   menu -> chapter (level.tscn) -> shop (shop.tscn) -> next chapter ... -> ending
##
## Scene changes are driven by the host via RPCs so every peer moves together.
## Money and loadout are kept per player on that player's own machine (co-op, so
## we trust clients); the host tells a player when they earned money.

signal money_changed
signal shop_ready_changed

const Campaign = preload("res://data/campaign.gd")
const Catalog = preload("res://data/catalog.gd")

const MENU_SCENE := "res://scenes/menu.tscn"
const LEVEL_SCENE := "res://scenes/level.tscn"
const SHOP_SCENE := "res://scenes/shop.tscn"
const SETTINGS_PATH := "user://settings.cfg"

var in_campaign := false
var chapter_index := 0
var showing_ending := false
var money := 0
## Your gear. primary/secondary are weapon ids from Catalog.WEAPONS ("" = none).
var loadout := {}
var stats := {"kills": 0, "specials": 0, "headshots": 0, "downs": 0}
var shop_ready := {} # host only: peer_id -> true
var menu_message := "" # shown on the menu after e.g. a disconnect

var settings := {"mouse_sensitivity": 1.0, "volume": 0.8, "fullscreen": false, "name": "Survivor"}
## Command line options for quick testing, e.g.  -- --host --chapter=2
var cmd := {}

var _snapshot := {} # money/loadout at chapter start, restored if the team wipes


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_args()
	_setup_input()
	load_settings()
	reset_loadout()
	Net.disconnected.connect(func(reason: String): quit_to_menu(reason))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("fullscreen"):
		settings["fullscreen"] = not settings["fullscreen"]
		apply_settings()
		save_settings()


func reset_loadout() -> void:
	money = Catalog.MONEY["start"]
	loadout = {"primary": "", "secondary": "pistol", "medkit": 0, "pills": 1, "grenade": 0, "molotov": 0, "armor": false}
	stats = {"kills": 0, "specials": 0, "headshots": 0, "downs": 0}


func current_chapter() -> Dictionary:
	return Campaign.CHAPTERS[clampi(chapter_index, 0, Campaign.CHAPTERS.size() - 1)]


func is_last_chapter() -> bool:
	return chapter_index >= Campaign.CHAPTERS.size() - 1


# ---------------------------------------------------------------- flow (host calls these)

func start_campaign(from_chapter: int = 0) -> void:
	if not multiplayer.is_server():
		return
	_begin_campaign.rpc(from_chapter)


@rpc("authority", "call_local", "reliable")
func _begin_campaign(from_chapter: int) -> void:
	reset_loadout()
	in_campaign = true
	showing_ending = false
	_load_chapter(from_chapter)


func _load_chapter(index: int) -> void:
	chapter_index = index
	_snapshot = {"money": money, "loadout": loadout.duplicate(true)}
	get_tree().change_scene_to_file(LEVEL_SCENE)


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
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(SHOP_SCENE)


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
	apply_settings()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key in settings.keys():
		cfg.set_value("settings", key, settings[key])
	cfg.save(SETTINGS_PATH)


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(clampf(settings["volume"], 0.0, 1.0)))
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if settings["fullscreen"] else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() != mode:
		DisplayServer.window_set_mode(mode)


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
	_keys("reload", [KEY_R])
	_keys("interact", [KEY_E])
	_keys("weapon_primary", [KEY_1])
	_keys("weapon_secondary", [KEY_2])
	_keys("use_medkit", [KEY_H])
	_keys("use_pills", [KEY_Q])
	_keys("throw_grenade", [KEY_G])
	_keys("throw_molotov", [KEY_F])
	_keys("shove", [KEY_V])
	_keys("menu", [KEY_ESCAPE])
	_keys("fullscreen", [KEY_F11])
	_mouse("shoot", MOUSE_BUTTON_LEFT)
	_mouse("shove", MOUSE_BUTTON_RIGHT)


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

