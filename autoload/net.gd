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
## Two transports, same game code:
##   * Direct IP (ENetMultiplayerPeer, UDP port 24680): LAN, Tailscale or a
##     forwarded port.
##   * Steam (GodotSteam's SteamMultiplayerPeer): the host opens a friends-only
##     Steam lobby, friends join it from the Steam overlay / friends list or an
##     invite, and traffic goes through Steam's relay network, so nobody has to
##     forward ports. See steam_host() / steam_join().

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
var is_steam := false
var lobby_id := 0 # the Steam lobby we're in (0 = none)

signal steam_lobby_ready(lobby: int) # host: the lobby is open, friends can be invited
signal steam_joining(lobby: int) # a Steam join started (invite, overlay or launch)
signal steam_invited(from_name: String, lobby: int) # a friend sent us an in-game invite


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_connect_steam.call_deferred()


# ---------------------------------------------------------------- Steam

func steam_available() -> bool:
	return Platform.steam_running and ClassDB.class_exists("SteamMultiplayerPeer")


func _connect_steam() -> void:
	if not steam_available():
		return
	var st = Platform.steam
	st.connect("lobby_created", _on_lobby_created)
	st.connect("lobby_joined", _on_lobby_joined)
	st.connect("join_requested", _on_join_requested)
	st.connect("lobby_invite", _on_lobby_invite)


## Host over Steam: open a friends-only lobby. The game peer is created once
## Steam confirms the lobby (_on_lobby_created).
func steam_host() -> Error:
	if not steam_available():
		return ERR_UNAVAILABLE
	_reset_peer()
	Platform.steam.createLobby(1, MAX_PLAYERS) # 1 = LOBBY_TYPE_FRIENDS_ONLY
	return OK


func _on_lobby_created(result: int, new_lobby: int) -> void:
	if result != 1: # Steam.RESULT_OK
		connection_failed.emit("Steam could not create a lobby (error %d)." % result)
		return
	lobby_id = new_lobby
	var st = Platform.steam
	st.setLobbyJoinable(lobby_id, true)
	st.setLobbyData(lobby_id, "game", "dark_matter")
	st.setLobbyData(lobby_id, "name", "%s's squad" % local_name)
	st.setRichPresence("connect", "+connect_lobby %d" % lobby_id)
	var peer = ClassDB.instantiate("SteamMultiplayerPeer")
	var err: Error = peer.create_host(0)
	if err != OK:
		connection_failed.emit("Steam networking failed to start (%d)." % err)
		return
	_relay(peer)
	multiplayer.multiplayer_peer = peer
	is_online = true
	is_steam = true
	players = {1: {"name": local_name, "index": 0, "armor": local_armor}}
	players_changed.emit()
	print("[Net] Steam lobby %d open" % lobby_id)
	steam_lobby_ready.emit(lobby_id)


## Join a friend's Steam lobby (from an invite, the overlay or +connect_lobby).
func steam_join(target_lobby: int) -> Error:
	if not steam_available():
		return ERR_UNAVAILABLE
	_reset_peer()
	steam_joining.emit(target_lobby)
	Platform.steam.joinLobby(target_lobby)
	return OK


func _on_lobby_joined(joined: int, _permissions: int, _locked, response: int) -> void:
	if response != 1: # CHAT_ROOM_ENTER_RESPONSE_SUCCESS
		var why := {2: "the lobby no longer exists", 4: "the lobby is full", 3: "you're not allowed in", 5: "of an error"}
		connection_failed.emit("Couldn't join the Steam lobby: %s." % why.get(response, "error %d" % response))
		return
	lobby_id = joined
	var st = Platform.steam
	var owner := int(st.getLobbyOwner(joined))
	if owner == Platform.steam_id():
		return # our own lobby (the host joins it automatically)
	if String(st.getLobbyData(joined, "game")) not in ["", "dark_matter"]:
		connection_failed.emit("That lobby is a different game.")
		st.leaveLobby(joined)
		lobby_id = 0
		return
	var peer = ClassDB.instantiate("SteamMultiplayerPeer")
	var err: Error = peer.create_client(owner, 0)
	if err != OK:
		connection_failed.emit("Steam networking failed to connect (%d)." % err)
		return
	_relay(peer)
	multiplayer.multiplayer_peer = peer
	is_online = true
	is_steam = true
	st.setRichPresence("connect", "+connect_lobby %d" % joined)
	print("[Net] Joined Steam lobby %d, connecting to host %d" % [joined, owner])


func _relay(peer) -> void:
	if "server_relay" in peer:
		peer.server_relay = true


## A friend clicked "Join Game" on us in the Steam friends list / overlay.
func _on_join_requested(target_lobby: int, _friend: int) -> void:
	if get_node("/root/Game").in_campaign:
		return # finish (or quit) the current game first
	steam_join(target_lobby)


## Open the Steam overlay's invite dialog for our lobby. The overlay only
## exists when the game was started from the Steam library, so this returns
## false otherwise and the menu shows its own friend list instead.
func steam_invite() -> bool:
	if not steam_available() or lobby_id == 0:
		return false
	if not bool(Platform.steam.isOverlayEnabled()):
		return false
	Platform.steam.activateGameOverlayInviteDialog(lobby_id)
	return true


## Our Steam friends, online ones first: [{id, name, online, in_game}].
## in_game = they're running Dark Matter (App 480) right now.
func steam_friends() -> Array:
	var out := []
	if not steam_available():
		return out
	var st = Platform.steam
	var n := int(st.getFriendCount(4)) # 4 = FRIEND_FLAG_IMMEDIATE (regular friends)
	for i in n:
		var fid := int(st.getFriendByIndex(i, 4))
		var state := int(st.getFriendPersonaState(fid)) # 0 = offline
		var played: Dictionary = st.getFriendGamePlayed(fid)
		var in_game := int(played.get("id", 0)) == int(st.getAppID()) if not played.is_empty() else false
		out.append({"id": fid, "name": String(st.getFriendPersonaName(fid)), "online": state != 0, "in_game": in_game})
	out.sort_custom(func(a, b):
		if a["in_game"] != b["in_game"]:
			return a["in_game"]
		if a["online"] != b["online"]:
			return a["online"]
		return String(a["name"]).nocasecmp_to(String(b["name"])) < 0)
	return out


## Send one friend an invite to our lobby (arrives in their Steam chat and,
## if they have the game open, as a pop-up in the menu).
func steam_invite_friend(friend_id: int) -> bool:
	if not steam_available() or lobby_id == 0:
		return false
	return bool(Platform.steam.inviteUserToLobby(lobby_id, friend_id))


func _on_lobby_invite(inviter: int, target_lobby: int, _game: int) -> void:
	if lobby_id == target_lobby or get_node("/root/Game").in_campaign:
		return
	steam_invited.emit(String(Platform.steam.getFriendPersonaName(inviter)), target_lobby)


## A Steam lobby code typed into the JOIN box (a 64-bit Steam ID, 17+ digits).
static func is_lobby_code(text: String) -> bool:
	var t := text.strip_edges()
	return t.length() >= 15 and t.is_valid_int()


func _leave_lobby() -> void:
	if lobby_id != 0 and steam_available():
		Platform.steam.leaveLobby(lobby_id)
		Platform.steam.clearRichPresence()
	lobby_id = 0
	is_steam = false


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
	_leave_lobby()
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
