extends Node
## The AI Director (host only). Instead of fixed spawns, it watches the
## survivors and decides when and where infected appear:
##
##   * Wanderers: keeps a population of idle zombies ahead of the team, spawned
##     out of sight (behind cover, around corners, beyond the fog).
##   * Hordes: every minute or two, a wave of zombies that all charge at once.
##   * Specials: Sporers, Needlers, Stalkers and Wisps every 25-45 seconds
##     (which ones depends on the chapter).
##   * Crescendo: during events (the finale) it streams enemies continuously.
##   * Boss fights: it pauses wanderers and hordes so the fight stays readable.
##   * Pacing: "intensity" rises when survivors get hurt; when it's high the
##     director backs off for a while (a relax period), like a tension curve.

var level = null
var active := false
var intensity := 0.0
var relax_t := 0.0
var wander_t := 2.0
var horde_t := 0.0
var special_t := 40.0
var crescendo := false
var crescendo_t := 0.0
var _horde_queue := 0
var _horde_tick := 0.0
var paused := false # true during boss fights

# Which specials appear in each chapter (weights).
const SPECIALS_BY_CHAPTER := [
	{"sporer": 2, "stalker": 1, "needler": 1},
	{"sporer": 2, "needler": 2, "stalker": 1, "wisp": 1},
	{"needler": 2, "stalker": 2, "wisp": 2, "sporer": 1},
	{"stalker": 2, "needler": 1, "sporer": 1, "wisp": 2}, # The Run (truck)
	{"sporer": 2, "needler": 2, "stalker": 2, "wisp": 2},
]

const MAX_ALIVE := 34


func start() -> void:
	active = true
	horde_t = randf_range(110.0, 150.0)


func add_intensity(amount: float) -> void:
	intensity = clampf(intensity + amount, 0.0, 1.0)
	if intensity >= 0.95 and relax_t <= 0.0 and not crescendo:
		relax_t = 18.0 # survivors are overwhelmed: ease off


func start_crescendo(duration: float) -> void:
	crescendo = true
	crescendo_t = duration
	start_horde(8 + 3 * level.alive_player_count())


var final_stand := false # the beacon's lit: one last horde, then nothing new

func start_horde(count: int) -> void:
	_horde_queue += int(round(count * Game.difficulty_value("horde")))
	level.horde_alert.rpc()


func _physics_process(delta: float) -> void:
	if not active or not multiplayer.is_server() or level.cinematic:
		return
	intensity = maxf(0.0, intensity - delta * 0.04)
	relax_t -= delta
	var players: int = level.alive_player_count()
	if players == 0:
		return
	if level.all_players_safe():
		return # everyone is on a helipad roof: nothing spawns until they leave it
	var alive := _alive_count()

	# Horde members spawn a few per tick until the queue is empty.
	if _horde_queue > 0:
		_horde_tick -= delta
		if _horde_tick <= 0.0 and alive < MAX_ALIVE:
			_horde_tick = 0.18 # one enemy per tick spreads the spawn cost over many frames
			var p = level.spawn_point_for_director(15.0, 45.0)
			if p != null:
				var kind := "husk"
				if crescendo and randf() < 0.08:
					kind = _pick_special()
				level.spawn_zombie(kind, p, true)
				_horde_queue -= 1

	if crescendo:
		crescendo_t -= delta
		if crescendo_t <= 0.0:
			crescendo = false
			relax_t = 12.0
		elif _horde_queue < 3 and alive < MAX_ALIVE - 5:
			_horde_queue += 1 + players / 2

	# Wanderers
	wander_t -= delta
	if wander_t <= 0.0 and not paused:
		wander_t = 2.5
		var target_pop := int((5 + players * 2) * Game.difficulty_value("horde"))
		if relax_t <= 0.0 and _idle_count() < target_pop and alive < MAX_ALIVE:
			for i in randi_range(1, 2):
				var p = level.spawn_point_for_director(22.0, 65.0, true)
				if p != null:
					level.spawn_zombie("husk", p, false)

	# Hordes
	horde_t -= delta
	if horde_t <= 0.0 and not paused:
		horde_t = randf_range(130.0, 200.0)
		if relax_t <= 0.0 and not crescendo:
			start_horde(8 + players * 3)

	# Specials
	special_t -= delta
	if special_t <= 0.0:
		special_t = randf_range(40.0, 70.0) * (0.7 if crescendo else 1.0)
		if relax_t <= 0.0 and not final_stand and (not paused or randf() < 0.3) and _special_count() < 1 + players / 2:
			var kind := _pick_special()
			var p = level.spawn_point_for_director(18.0, 45.0)
			if p != null:
				level.spawn_zombie(kind, p, true)


func _pick_special() -> String:
	var table: Dictionary = level.chapter.get("specials", SPECIALS_BY_CHAPTER[clampi(Game.chapter_index, 0, SPECIALS_BY_CHAPTER.size() - 1)])
	var total := 0
	for k in table:
		total += int(table[k])
	var r := randi() % total
	for k in table:
		r -= int(table[k])
		if r < 0:
			return k
	return "husk"


func _alive_count() -> int:
	var n := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead():
			n += 1
	return n


func _idle_count() -> int:
	var n := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and z.zombie_type == "husk":
			n += 1
	return n


func _special_count() -> int:
	var n := 0
	for z in get_tree().get_nodes_in_group("zombies"):
		if not z.is_dead() and z.zombie_type not in ["husk", "screamer"] and not z.is_boss:
			n += 1
	return n
