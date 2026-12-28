extends Node
## The AI Director (host only). Instead of fixed spawns, it watches the
## survivors and decides when and where infected appear:
##
##   * Wanderers: keeps a population of idle zombies ahead of the team, spawned
##     out of sight (behind cover, around corners, beyond the fog).
##   * Hordes: every minute or two, a wave of zombies that all charge at once.
##   * Specials: Bloaters and Leapers every 30-50 seconds.
##   * Crescendo: during events (gate, finale) it streams zombies continuously.
##   * Pacing: "intensity" rises when survivors get hurt; when it's high the
##     director backs off for a while (a relax period), like a tension curve.

var level = null
var active := false
var intensity := 0.0
var relax_t := 0.0
var wander_t := 2.0
var horde_t := 0.0
var special_t := 25.0
var crescendo := false
var crescendo_t := 0.0
var _horde_queue := 0
var _horde_tick := 0.0

const MAX_ALIVE := 48


func start() -> void:
	active = true
	horde_t = randf_range(60.0, 90.0)


func add_intensity(amount: float) -> void:
	intensity = clampf(intensity + amount, 0.0, 1.0)
	if intensity >= 0.95 and relax_t <= 0.0 and not crescendo:
		relax_t = 18.0 # survivors are overwhelmed: ease off


func start_crescendo(duration: float) -> void:
	crescendo = true
	crescendo_t = duration
	start_horde(10 + 4 * level.alive_player_count())


func start_horde(count: int) -> void:
	_horde_queue += count
	level.horde_alert.rpc()


func _physics_process(delta: float) -> void:
	if not active or not multiplayer.is_server():
		return
	intensity = maxf(0.0, intensity - delta * 0.04)
	relax_t -= delta
	var players: int = level.alive_player_count()
	if players == 0:
		return
	var alive := _alive_count()

	# Horde members spawn a few per tick until the queue is empty.
	if _horde_queue > 0:
		_horde_tick -= delta
		if _horde_tick <= 0.0 and alive < MAX_ALIVE:
			_horde_tick = 0.12
			var p = level.spawn_point_for_director(15.0, 45.0)
			if p != null:
				level.spawn_zombie("common", p, true)
				_horde_queue -= 1

	if crescendo:
		crescendo_t -= delta
		if crescendo_t <= 0.0:
			crescendo = false
			relax_t = 12.0
		elif _horde_queue < 3 and alive < MAX_ALIVE - 5:
			_horde_queue += 2 + players

	# Wanderers
	wander_t -= delta
	if wander_t <= 0.0:
		wander_t = 1.2
		var target_pop := 10 + players * 4
		if relax_t <= 0.0 and _idle_count() < target_pop and alive < MAX_ALIVE:
			for i in randi_range(1, 3):
				var p = level.spawn_point_for_director(22.0, 65.0, true)
				if p != null:
					level.spawn_zombie("common", p, false)

	# Hordes
	horde_t -= delta
	if horde_t <= 0.0:
		horde_t = randf_range(80.0, 140.0)
		if relax_t <= 0.0 and not crescendo:
			start_horde(12 + players * 5)

	# Specials
	special_t -= delta
	if special_t <= 0.0:
		special_t = randf_range(28.0, 50.0)
		if relax_t <= 0.0 and _special_count() < 1 + players / 2:
			var kind := "leaper" if randf() < 0.5 else "bloater"
			var p = level.spawn_point_for_director(20.0, 45.0)
			if p != null:
				level.spawn_zombie(kind, p, kind == "leaper")


func _alive_count() -> int:
	var n := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead():
			n += 1
	return n


func _idle_count() -> int:
	var n := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and z.zombie_type == "common":
			n += 1
	return n


func _special_count() -> int:
	var n := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and z.zombie_type != "common" and z.zombie_type != "brute":
			n += 1
	return n
