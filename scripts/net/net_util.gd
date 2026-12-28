extends RefCounted
## Helpers for Godot's high-level multiplayer nodes, built from code.


## Adds a MultiplayerSynchronizer to `node` that replicates the given properties
## from the node's multiplayer authority to every other peer.
## `interval` is seconds between updates (0 = every network frame).
static func add_synchronizer(node: Node, properties: Array, interval: float = 0.0) -> MultiplayerSynchronizer:
	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var cfg := SceneReplicationConfig.new()
	for prop in properties:
		var path := NodePath(".:" + String(prop))
		cfg.add_property(path)
		cfg.property_set_spawn(path, true) # include in the initial spawn packet
		cfg.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync.replication_config = cfg
	sync.root_path = NodePath("..")
	sync.replication_interval = interval
	node.add_child(sync)
	return sync


## Creates a MultiplayerSpawner that replicates nodes added under `container`
## using a custom spawn function (instead of .tscn files).
static func add_spawner(parent: Node, spawner_name: String, container: Node, spawn_func: Callable) -> MultiplayerSpawner:
	var sp := MultiplayerSpawner.new()
	sp.name = spawner_name
	parent.add_child(sp)
	sp.spawn_path = sp.get_path_to(container)
	sp.spawn_function = spawn_func
	return sp
