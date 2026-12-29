extends Node
## Platform services: Steam through GodotSteam (addons/godotsteam, the
## GDExtension build, MIT licence). Autoloaded as "Platform".
##
## The rest of the game only calls these functions, never Steam directly, and
## everything still works without Steam (no client running, or the addon
## removed): the game just falls back to direct IP co-op.
##
## App ID: 480 is Valve's public "Spacewar" test app. Any Steam account can
## use it for free, which is how small games play together over Steam without
## a store page: lobbies, friend invites and Steam's relay network (no port
## forwarding) all work. Friends will show as "Playing Spacewar". If the game
## ever gets its own Steam App ID (Steam Direct), change STEAM_APP_ID.

const STEAM_APP_ID := 480

var steam = null # the GodotSteam singleton, if the plugin is installed
var steam_running := false
var steam_status := "Steam not installed"
var unlocked := {}
## A lobby we were launched into from a Steam invite (+connect_lobby <id>).
var launch_lobby := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # callbacks must keep flowing while paused
	var args := OS.get_cmdline_args()
	var i := args.find("+connect_lobby")
	if i >= 0 and i + 1 < args.size():
		launch_lobby = int(args[i + 1])
	if "--nosteam" in OS.get_cmdline_user_args():
		steam_status = "Steam disabled (--nosteam)"
		print("[Platform] ", steam_status)
		return
	# GodotSteam registers an engine singleton called "Steam". Looking it up by
	# name (instead of writing Steam.foo) means this file still parses when the
	# plugin is not installed.
	if Engine.has_singleton("Steam"):
		steam = Engine.get_singleton("Steam")
		var result = steam.steamInitEx(STEAM_APP_ID, false)
		var status := int(result.get("status", 1)) if typeof(result) == TYPE_DICTIONARY else 1
		steam_running = status == 0
		match status:
			0:
				# Steam uses whoever is signed in to the Steam client on this PC;
				# the game never sees or stores a password or login token.
				steam_status = "Steam connected"
			2:
				steam_status = "Steam is not running - start Steam to play with friends over Steam"
			3:
				steam_status = "Steam client is out of date"
			_:
				steam_status = "Steam failed to start: %s" % String(result.get("verbal", "")) if typeof(result) == TYPE_DICTIONARY else "Steam failed to start"
		print("[Platform] ", steam_status)
	else:
		print("[Platform] Steam not available - running standalone")


func _process(_delta: float) -> void:
	if steam_running:
		steam.run_callbacks()


## Your callsign from the menu; the Steam name only fills in when you never
## set one.
func get_player_name(callsign: String) -> String:
	if steam_running and (callsign == "" or callsign == "Survivor"):
		return steam.getPersonaName()
	return callsign


func steam_id() -> int:
	return int(steam.getSteamID()) if steam_running else 0


func unlock_achievement(id: String) -> void:
	if unlocked.has(id):
		return
	unlocked[id] = true
	print("[Platform] Achievement unlocked: ", id)
	# Spacewar has its own achievements, not ours: only report them once the
	# game has a real App ID.
	if steam_running and STEAM_APP_ID != 480:
		steam.setAchievement(id)
		steam.storeStats()
