extends Node
## Networking: hosting, joining and the list of connected players. Autoloaded as "Net".
##
## How Godot multiplayer works, briefly:
##   * Every game instance is a "peer" with a numeric id. The host is always 1.
##   * The host is the "server": it is the authority for zombies, the AI
##     director, pickups and game flow. Each player is the authority for their
##     own character (movement, aim, health).
##   * Functions marked @rpc can be called on other peers: foo.rpc(args) calls
##     foo on everyone, foo.rpc_id(peer, args) calls it on one peer.
##   * MultiplayerSpawner / MultiplayerSynchronizer nodes (see net_util.gd)
##     replicate spawned nodes and their properties automatically.
##
## Solo play uses exactly the same code with an OfflineMultiplayerPeer, which
## makes this instance the server of a one-player game.
##
## STEAM: to use Steam networking instead of direct IP, replace the
## ENetMultiplayerPeer in host()/join() with GodotSteam's SteamMultiplayerPeer
## (create_host / create_client with a lobby). Everything else stays the same.

signal players_changed
signal connected_to_host
signal connection_failed(reason: String)
signal disconnected(reason: String)

const DEFAULT_PORT := 24680
const MAX_PLAYERS := 4

## peer_id -> {"name": String, "index": int}  (index picks the survivor's look)
var players := {}
var local_name := "Survivor"
var local_armor: Dictionary = {} # Armory loadout (data/armory.gd), sent to the host on join
var is_online := false


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func start_solo() -> void:
	_reset_peer()
	is_online = false
	players = {1: {"name": local_name, "index": 0, "armor": local_armor}}
	players_changed.emit()


func host(port: int = DEFAULT_PORT) -> Error:
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_online = true
	players = {1: {"name": local_name, "index": 0, "armor": local_armor}}
	players_changed.emit()
	print("[Net] Hosting on port ", port)
	return OK


func join(address: String, port: int = DEFAULT_PORT) -> Error:
	_reset_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_online = true
	print("[Net] Connecting to ", address, ":", port)
	return OK


func leave() -> void:
	_reset_peer()
	is_online = false
	players.clear()
	players_changed.emit()


func _reset_peer() -> void:
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func my_id() -> int:
	return multiplayer.get_unique_id()


func is_host() -> bool:
	return multiplayer.is_server()


func player_name(peer_id: int) -> String:
	if players.has(peer_id):
		return players[peer_id]["name"]
	return "Survivor"


## Use inside an @rpc function to find out who called it. Works for local calls too.
func sender_id() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else multiplayer.get_unique_id()


# ---------------------------------------------------------------- connection events

func _on_connected_to_server() -> void:
	_register.rpc_id(1, local_name, local_armor)
	connected_to_host.emit()


func _on_connection_failed() -> void:
	leave()
	connection_failed.emit("Could not connect to host.")


func _on_server_disconnected() -> void:
	leave()
	disconnected.emit("The host closed the game.")


func _on_peer_connected(_id: int) -> void:
	pass # a joining client introduces itself via _register


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	players.erase(id)
	_sync_players.rpc(players)


@rpc("any_peer", "reliable")
func _register(player_name_in: String, armor: Dictionary = {}) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	# Only allow joining from the lobby, and only up to 4 players.
	if get_node("/root/Game").in_campaign or players.size() >= MAX_PLAYERS:
		_rejected.rpc_id(id, "Game already in progress or full.")
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	var used := []
	for p in players.values():
		used.append(p["index"])
	var index := 0
	while index in used:
		index += 1
	players[id] = {"name": player_name_in.substr(0, 16), "index": index, "armor": armor}
	_sync_players.rpc(players)


@rpc("authority", "call_local", "reliable")
func _sync_players(new_players: Dictionary) -> void:
	players = new_players
	players_changed.emit()


@rpc("authority", "reliable")
func _rejected(reason: String) -> void:
	connection_failed.emit(reason)
