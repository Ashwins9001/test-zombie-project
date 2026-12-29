extends Node
## Free-for-all match rules (data/pvp.gd). Added by level.gd when the level
## is the PvP arena. The host is the referee:
##
##   shooter's machine --request_damage--> host --pvp_hit--> victim's machine
##   victim's machine  --report_death---> host  (scores, streaks, kill feed)
##   host --pvp_respawn--> victim, RESPAWN_TIME later, at the spawn point
##   furthest from every living enemy.
##
## Each player picks a class build in the menu (weapons, lethal, three perks);
## their perks are sent to the host once so everyone knows who has Ghost.
## This node also draws the PvP HUD: score / leader / clock, kill feed,
## medals, the death screen, the scoreboard (hold Tab) and the results.

const PvP = preload("res://data/pvp.gd")
const Catalog = preload("res://data/catalog.gd")

var level = null
## peer -> {"name", "kills", "deaths", "streak", "best", "headshots", "perks"}
var scores := {}
var time_left := PvP.TIME_LIMIT
var over := false
var _spawn_shield := {} # host: peer -> time the shield ends (msec)
var _last_hit_by := {} # host: peer -> [attacker, msec]
var _multi := {} # local: kills inside the multi-kill window
var _multi_t := 0.0
var uav_until := 0.0 # local: my UAV reveals enemies until this time (msec)
var overclock_until := 0.0
var aegis := false
var shot_at := {} # local: peer -> msec of their last shot (radar ping)
var my_perks: Array = []

var _layer: CanvasLayer
var _top: Label
var _feed: VBoxContainer
var _medal: Label
var _death: Label
var _board: PanelContainer
var _board_text: RichTextLabel
var _results: Label
var _sync_t := 0.0


func _ready() -> void:
	my_perks = Array(Game.pvp_class().get("perks", []))
	_build_hud()
	if multiplayer.is_server():
		for id in Net.players.keys():
			_add_score(id)
	_send_class.call_deferred()
	if multiplayer.is_server() and Game.cmd.has("pvptest"): # dev: the host "shoots" peer 2 to test death and respawn
		get_tree().create_timer(8.0).timeout.connect(func():
			for i in 4:
				_deal(_first_guest(), 30.0, i == 3, "rifle", 1)
				await get_tree().create_timer(0.3).timeout)
		get_tree().create_timer(16.0).timeout.connect(func(): print("[Test] scores: ", scores))


func _send_class() -> void:
	await get_tree().create_timer(0.5).timeout
	register_class.rpc_id(1, my_perks, String(Game.pvp_class().get("name", "Custom")))


func _first_guest() -> int:
	for id in Net.players.keys():
		if id != 1:
			return id
	return 1


func _add_score(id: int) -> void:
	if not scores.has(id):
		scores[id] = {"name": Net.player_name(id), "kills": 0, "deaths": 0, "streak": 0, "best": 0, "headshots": 0, "perks": [], "class": ""}


func has_perk(peer: int, perk: String) -> bool:
	return scores.has(peer) and perk in scores[peer].get("perks", [])


# ---------------------------------------------------------------- host: referee

@rpc("any_peer", "call_local", "reliable")
func register_class(perks: Array, cls: String) -> void:
	if not multiplayer.is_server():
		return
	var id := Net.sender_id()
	_add_score(id)
	scores[id]["perks"] = perks.slice(0, 3)
	scores[id]["class"] = cls.substr(0, 16)
	_spawn_shield[id] = Time.get_ticks_msec() + int(PvP.SPAWN_SHIELD * 1000.0)
	_sync_scores.rpc(scores, time_left)


## A shooter says they hit `target` (hitscan, melee). The host checks it's
## plausible and forwards the damage to the victim's machine.
@rpc("any_peer", "call_local", "reliable")
func request_damage(target: int, amount: float, head: bool, weapon: String) -> void:
	if not multiplayer.is_server() or over:
		return
	var attacker := Net.sender_id()
	_deal(target, amount, head, weapon, attacker)


func _deal(target: int, amount: float, head: bool, weapon: String, attacker: int) -> void:
	var victim = level.get_player(target)
	if victim == null or victim.dead or amount <= 0.0:
		return
	if Time.get_ticks_msec() < int(_spawn_shield.get(target, 0)):
		return # just spawned
	if attacker != target:
		_spawn_shield.erase(attacker) # firing ends your own spawn protection
		_last_hit_by[target] = [attacker, Time.get_ticks_msec()]
	amount = minf(amount, 400.0)
	victim.pvp_hit.rpc_id(target, amount, attacker, head, weapon)


## Host: a frag (or shell) went off. Falloff from the centre; the thrower
## gets the credit, and can blow themselves up.
func explosion(pos: Vector3, radius: float, top: float, owner: int) -> void:
	for p in level.get_players():
		if p.dead:
			continue
		var d: float = p.global_position.distance_to(pos)
		if d > radius:
			continue
		if not level.has_line_of_sight(pos + Vector3.UP * 0.4, p.global_position + Vector3.UP * 1.0):
			d = lerpf(d, radius, 0.5) # behind cover: much less
		var dmg := lerpf(top, 15.0, d / radius)
		if has_perk(p.peer_id, "flak"):
			dmg *= 0.5
		_deal(p.peer_id, dmg, false, "frag", owner if owner != 0 else p.peer_id)


@rpc("any_peer", "call_local", "reliable")
func report_death(attacker: int, head: bool, weapon: String) -> void:
	if not multiplayer.is_server():
		return
	var victim := Net.sender_id()
	_add_score(victim)
	scores[victim]["deaths"] += 1
	scores[victim]["streak"] = 0
	var suicide := attacker == victim or attacker == 0
	if suicide:
		# Credit whoever hurt you last (within 5 s), otherwise you lose a kill.
		var lh: Array = _last_hit_by.get(victim, [0, 0])
		if int(lh[0]) != 0 and int(lh[0]) != victim and Time.get_ticks_msec() - int(lh[1]) < 5000:
			attacker = int(lh[0])
			suicide = false
		else:
			scores[victim]["kills"] = maxi(0, scores[victim]["kills"] - 1)
	if not suicide and scores.has(attacker):
		var s: Dictionary = scores[attacker]
		s["kills"] += 1
		s["streak"] += 1
		s["best"] = maxi(s["best"], s["streak"])
		if head:
			s["headshots"] += 1
		_got_kill.rpc_id(attacker, victim, head, int(s["streak"]))
	_last_hit_by.erase(victim)
	_kill_feed.rpc(attacker if not suicide else victim, victim, weapon, head, suicide)
	_sync_scores.rpc(scores, time_left)
	if not suicide and int(scores[attacker]["kills"]) >= PvP.SCORE_LIMIT:
		_end_match()
		return
	get_tree().create_timer(PvP.RESPAWN_TIME).timeout.connect(func(): _respawn(victim))


func _respawn(id: int) -> void:
	if over:
		return
	var p = level.get_player(id)
	if p == null:
		return
	var sp := pick_spawn(-1)
	_spawn_shield[id] = Time.get_ticks_msec() + int(PvP.SPAWN_SHIELD * 1000.0)
	p.pvp_respawn.rpc_id(id, sp[0], sp[1])


## The spawn whose nearest living enemy is furthest away (a little random
## among the best few, so you don't always pop up in the same place).
## index >= 0: the match start, everyone spread out in order.
func pick_spawn(index: int) -> Array:
	var spawns: Array = level.info.get("pvp_spawns", [])
	if spawns.is_empty():
		return [Vector3.UP, 0.0]
	if index >= 0:
		var order := [0, 3, 6, 9, 1, 4, 7, 10, 2, 5, 8, 11]
		return spawns[order[index % order.size()] % spawns.size()]
	var ranked: Array = []
	for s in spawns:
		var best := 999.0
		for p in level.get_players():
			if not p.dead:
				var d: float = p.global_position.distance_to(s[0])
				if d < best:
					best = d
					if d < 12.0 and level.has_line_of_sight(p.global_position + Vector3.UP * 1.6, s[0] + Vector3.UP * 1.6):
						best = 0.0 # someone's looking right at it
		ranked.append([best, s])
	ranked.sort_custom(func(a, b): return a[0] > b[0])
	return ranked[randi() % mini(3, ranked.size())][1]


func _process(delta: float) -> void:
	_multi_t -= delta
	if _multi_t <= 0.0:
		_multi.clear()
	if multiplayer.is_server() and not over and not level.cinematic:
		time_left -= delta
		_sync_t -= delta
		if _sync_t <= 0.0:
			_sync_t = 5.0
			_sync_time.rpc(time_left)
		if time_left <= 0.0:
			_end_match()
	elif not multiplayer.is_server():
		time_left = maxf(0.0, time_left - delta)
	_update_hud()


func _end_match() -> void:
	if over:
		return
	over = true
	var ids := scores.keys()
	ids.sort_custom(func(a, b): return int(scores[a]["kills"]) > int(scores[b]["kills"]))
	_match_over.rpc(ids[0] if not ids.is_empty() else 0, scores)
	get_tree().create_timer(15.0).timeout.connect(func():
		if is_instance_valid(self):
			Game.start_pvp(-2)) # rematch on the same map


# ---------------------------------------------------------------- everyone

@rpc("authority", "call_local", "reliable")
func _sync_scores(s: Dictionary, t: float) -> void:
	scores = s
	time_left = t


@rpc("authority", "call_local", "unreliable")
func _sync_time(t: float) -> void:
	time_left = t


@rpc("authority", "call_local", "reliable")
func _kill_feed(killer: int, victim: int, weapon: String, head: bool, suicide: bool) -> void:
	var w := "FRAG" if weapon == "frag" else ("MELEE" if weapon == "melee" else String(Catalog.weapon(weapon).get("name", weapon)).to_upper())
	var t := ""
	if suicide:
		t = "%s  [%s]" % [Net.player_name(victim), "SELF"]
	else:
		t = "%s  [%s%s]  %s" % [Net.player_name(killer), w, " ⌖" if head else "", Net.player_name(victim)]
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 17)
	var me := multiplayer.get_unique_id()
	var col := Color(1, 1, 1, 0.92)
	if killer == me and not suicide:
		col = Color(0.45, 1.0, 0.55)
	elif victim == me:
		col = Color(1.0, 0.4, 0.35)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 5)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_feed.add_child(l)
	while _feed.get_child_count() > 6:
		_feed.get_child(0).free()
	var tw := l.create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)


## You got a kill: medal, multi-kill, streak reward, Scavenger refill.
@rpc("authority", "call_local", "reliable")
func _got_kill(victim: int, head: bool, streak: int) -> void:
	_multi_t = 4.0
	_multi[victim] = true
	var n := _multi.size()
	var text := ("HEADSHOT  +" if head else "KILL  +") + Net.player_name(victim)
	if PvP.MEDALS.has(mini(n, 5)) and n >= 2:
		text = PvP.MEDALS[mini(n, 5)] + "\n" + text
	Sfx.play_ui("headshot" if head else "hit_flesh", -2.0)
	var lp = level.local_player
	if PvP.STREAKS.has(streak):
		var st: Dictionary = PvP.STREAKS[streak]
		text = "%d KILL STREAK: %s\n%s" % [streak, st["name"], st["desc"]]
		Sfx.play_ui("beacon", -4.0)
		match String(st["id"]):
			"uav":
				uav_until = Time.get_ticks_msec() + 25000.0
			"overclock":
				overclock_until = Time.get_ticks_msec() + 20000.0
			"aegis":
				aegis = true
	_show_medal(text)
	if lp and is_instance_valid(lp) and "scavenger" in my_perks:
		lp.refill_ammo()


func _show_medal(text: String) -> void:
	_medal.text = text
	_medal.modulate.a = 1.0
	_medal.scale = Vector2(1.25, 1.25)
	var tw := _medal.create_tween()
	tw.tween_property(_medal, "scale", Vector2.ONE, 0.15)
	tw.tween_interval(1.8)
	tw.tween_property(_medal, "modulate:a", 0.0, 0.6)


@rpc("authority", "call_local", "reliable")
func _match_over(winner: int, final_scores: Dictionary) -> void:
	over = true
	scores = final_scores
	var me := multiplayer.get_unique_id()
	var head := "VICTORY" if winner == me else "%s WINS" % Net.player_name(winner).to_upper()
	_results.text = head + "\n\n" + _score_lines() + "\n\nNext match in 15 s  ·  Esc > Quit to leave"
	_results.visible = true
	Sfx.play_ui("beacon", 0.0)


## Local: did I die / am I respawning?
func on_local_death(killer: int, weapon: String) -> void:
	aegis = false
	var w := "a frag" if weapon == "frag" else ("a knife" if weapon == "melee" else String(Catalog.weapon(weapon).get("name", weapon)))
	if killer == multiplayer.get_unique_id() or killer == 0:
		_death.text = "YOU KILLED YOURSELF\nrespawning..."
	else:
		_death.text = "KILLED BY %s\nwith %s\nrespawning..." % [Net.player_name(killer).to_upper(), w]
	_death.visible = true


func on_local_respawn() -> void:
	_death.visible = false


## Should this enemy show on MY radar? (fired in the last 2 s, or my UAV is
## up), unless they run Ghost.
func revealed(p) -> bool:
	if has_perk(p.peer_id, "ghost"):
		return false
	var now := Time.get_ticks_msec()
	if now < uav_until:
		return true
	return now - int(shot_at.get(p.peer_id, -99999)) < 2000


func damage_taken_mult() -> float:
	return 0.6 if aegis else 1.0


func overclocked() -> bool:
	return Time.get_ticks_msec() < overclock_until


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	var font: Font = load("res://assets/fonts/Oswald.ttf") if ResourceLoader.exists("res://assets/fonts/Oswald.ttf") else null
	_top = _label(24, Color(1, 1, 1), font)
	_top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_top.offset_left = -300
	_top.offset_right = 300
	_top.offset_top = 14
	_top.offset_bottom = 70
	_top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feed = VBoxContainer.new()
	_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_feed.offset_left = -560
	_feed.offset_right = -250
	_feed.offset_top = 70
	_feed.offset_bottom = 300
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_feed)
	_medal = _label(30, Color(1.0, 0.85, 0.35), font)
	_medal.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_medal.offset_left = -400
	_medal.offset_right = 400
	_medal.offset_top = 60
	_medal.offset_bottom = 200
	_medal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_medal.pivot_offset = Vector2(400, 40)
	_medal.modulate.a = 0.0
	_death = _label(40, Color(1.0, 0.4, 0.35), font)
	_death.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_death.offset_left = -500
	_death.offset_right = 500
	_death.offset_top = -160
	_death.offset_bottom = 40
	_death.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.visible = false
	_board = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.03, 0.06, 0.86)
	sb.border_color = Color(0.3, 0.85, 1.0, 0.5)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(18)
	_board.add_theme_stylebox_override("panel", sb)
	_board.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_board.offset_left = -380
	_board.offset_right = 380
	_board.offset_top = -220
	_board.offset_bottom = 220
	_board.visible = false
	_board_text = RichTextLabel.new()
	_board_text.bbcode_enabled = true
	_board_text.fit_content = true
	_board_text.add_theme_font_size_override("normal_font_size", 20)
	_board_text.add_theme_font_size_override("mono_font_size", 20)
	_board.add_child(_board_text)
	_layer.add_child(_board)
	_results = _label(30, Color(1, 1, 1), font)
	_results.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_results.offset_left = -500
	_results.offset_right = 500
	_results.offset_top = -260
	_results.offset_bottom = 260
	_results.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_results.visible = false
	var shade := StyleBoxFlat.new()
	shade.bg_color = Color(0, 0, 0, 0.7)
	_results.add_theme_stylebox_override("normal", shade)


func _label(size: int, col: Color, font: Font) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	if font:
		l.add_theme_font_override("font", font)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(l)
	return l


func _score_lines() -> String:
	var ids := scores.keys()
	ids.sort_custom(func(a, b): return int(scores[a]["kills"]) > int(scores[b]["kills"]) or (int(scores[a]["kills"]) == int(scores[b]["kills"]) and int(scores[a]["deaths"]) < int(scores[b]["deaths"])))
	var lines := []
	var rank := 1
	for id in ids:
		var s: Dictionary = scores[id]
		var kd := float(s["kills"]) / maxf(1.0, float(s["deaths"]))
		lines.append("%d.  %-16s  %3d K  %3d D   %.2f K/D   best streak %d" % [rank, String(s["name"]), int(s["kills"]), int(s["deaths"]), kd, int(s["best"])])
		rank += 1
	return "\n".join(lines)


func _update_hud() -> void:
	var me := multiplayer.get_unique_id()
	var mine: int = int(scores.get(me, {}).get("kills", 0))
	var lead := 0
	var lead_name := "-"
	for id in scores:
		if int(scores[id]["kills"]) > lead or (lead_name == "-" and id != me):
			lead = int(scores[id]["kills"])
			lead_name = String(scores[id]["name"])
	var mm := int(maxf(time_left, 0.0) / 60.0)
	var ss := int(maxf(time_left, 0.0)) % 60
	var extra := ""
	var now := Time.get_ticks_msec()
	if now < uav_until:
		extra += "   UAV %ds" % int((uav_until - now) / 1000.0)
	if now < overclock_until:
		extra += "   OVERCLOCK %ds" % int((overclock_until - now) / 1000.0)
	if aegis:
		extra += "   AEGIS"
	_top.text = "%d:%02d     YOU %d / %d     LEADER %s %d%s" % [mm, ss, mine, PvP.SCORE_LIMIT, lead_name, lead, extra]
	var show_board := Input.is_key_pressed(KEY_TAB) and not over
	_board.visible = show_board
	if show_board:
		_board_text.text = "[b]KAPPA RELAY  ·  FREE-FOR-ALL[/b]   first to %d\n\n[code]%s[/code]" % [PvP.SCORE_LIMIT, _score_lines()]
