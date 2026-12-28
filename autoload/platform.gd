extends Node
## Platform services (Steam later). Autoloaded as "Platform".
##
## The rest of the game only ever calls these functions, never Steam directly.
## When you add the GodotSteam plugin (https://godotsteam.com), fill in the
## Steam branches below and nothing else in the game has to change.
## (Networking has the same kind of seam in net.gd.)

var steam = null # the GodotSteam singleton, if the plugin is installed
var steam_running := false
var unlocked := {}


func _ready() -> void:
	# GodotSteam registers an engine singleton called "Steam". Looking it up by
	# name (instead of writing Steam.foo) means this file still parses when the
	# plugin is not installed.
	if Engine.has_singleton("Steam"):
		steam = Engine.get_singleton("Steam")
		var result = steam.steamInitEx()
		steam_running = typeof(result) == TYPE_DICTIONARY and int(result.get("status", 1)) == 0
		print("[Platform] Steam initialised: ", steam_running)
	else:
		print("[Platform] Steam not available - running standalone")


func _process(_delta: float) -> void:
	if steam_running:
		steam.run_callbacks()


func get_player_name(fallback: String) -> String:
	if steam_running:
		return steam.getPersonaName()
	return fallback


func unlock_achievement(id: String) -> void:
	if unlocked.has(id):
		return
	unlocked[id] = true
	print("[Platform] Achievement unlocked: ", id)
	if steam_running:
		steam.setAchievement(id)
		steam.storeStats()
