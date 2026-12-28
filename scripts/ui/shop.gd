extends Control
## Between chapters (scenes/shop.tscn): spend your cash on weapons and supplies,
## read what's coming next, then press Ready. The next chapter starts once
## every player is ready. After the finale this screen shows the ending instead.

const Catalog = preload("res://data/catalog.gd")
const Campaign = preload("res://data/campaign.gd")
const UI = preload("res://scripts/ui/ui_theme.gd")

var money_label: Label
var loadout_label: Label
var status_label: Label
var ready_button: Button
var buttons := {} # item id -> Button
var _ready_sent := false


func _ready() -> void:
	theme = UI.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.035)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	add_child(Sfx.make_loop_player("drone", -16.0))
	if Game.showing_ending:
		_build_ending()
	else:
		_build_shop()
	Game.money_changed.connect(_refresh)
	Game.shop_ready_changed.connect(_refresh)
	Net.players_changed.connect(_refresh)
	_refresh()


func _build_shop() -> void:
	var done: Dictionary = Campaign.CHAPTERS[Game.chapter_index]
	var next: Dictionary = Campaign.CHAPTERS[Game.chapter_index + 1]
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 34)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	margin.add_child(cols)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	cols.add_child(left)
	left.add_child(UI.label("SAFE ROOM - %s COMPLETE" % done["title"].to_upper(), 20, Color(0.85, 0.3, 0.22)))
	left.add_child(UI.label("SUPPLY CACHE", 44))
	money_label = UI.label("", 30, Color(0.75, 0.95, 0.6))
	left.add_child(money_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	for item in Catalog.SHOP_ITEMS:
		var id: String = item["id"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var b := UI.button("", func(): _buy(id), 230)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		buttons[id] = b
		row.add_child(b)
		var desc := UI.label(item["desc"], 16, Color(0.7, 0.68, 0.64))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc.custom_minimum_size = Vector2(300, 0)
		row.add_child(desc)
		list.add_child(row)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(440, 0)
	right.add_theme_constant_override("separation", 10)
	cols.add_child(right)
	var gear := PanelContainer.new()
	right.add_child(gear)
	loadout_label = UI.label("", 19)
	gear.add_child(loadout_label)
	var next_panel := PanelContainer.new()
	right.add_child(next_panel)
	var next_box := VBoxContainer.new()
	next_panel.add_child(next_box)
	next_box.add_child(UI.label("NEXT: %s - %s" % [next["subtitle"].to_upper(), next["title"].to_upper()], 22, Color(0.95, 0.85, 0.6)))
	var intro := UI.label(String(next.get("objective", "")), 17, Color(0.78, 0.76, 0.72))
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(400, 0)
	next_box.add_child(intro)
	status_label = UI.label("", 18, Color(0.75, 0.75, 0.7))
	right.add_child(status_label)
	ready_button = UI.button("READY", _on_ready, 440)
	right.add_child(ready_button)
	right.add_child(UI.button("Quit to main menu", func(): Game.quit_to_menu(), 440))


func _build_ending() -> void:
	var box := VBoxContainer.new()
	add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -500
	box.offset_right = 500
	box.offset_top = -280
	box.offset_bottom = 280
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 16)
	var title := UI.label("YOU MADE IT", 80)
	var text := UI.label(Campaign.ENDING, 22, Color(0.8, 0.78, 0.74))
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var s: Dictionary = Game.stats
	var stats := UI.label("Infected killed: %d    Specials: %d    Headshots: %d    Times downed: %d" % [s["kills"], s["specials"], s["headshots"], s["downs"]], 20, Color(0.95, 0.85, 0.6))
	for l in [title, text, stats]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var b := UI.button("Return to main menu", func(): Game.quit_to_menu(), 320)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(b)


func _buy(id: String) -> void:
	if Game.buy(id):
		Sfx.play_ui("buy")
	_refresh()


func _on_ready() -> void:
	if _ready_sent:
		return
	_ready_sent = true
	Game.set_shop_ready()
	_refresh()


func _refresh() -> void:
	if Game.showing_ending or money_label == null:
		return
	money_label.text = "CASH: $%d" % Game.money
	for id in buttons.keys():
		var item := Catalog.shop_item(id)
		var reason: String = Game.can_buy(id)
		var b: Button = buttons[id]
		b.text = "%s   $%d" % [Catalog.item_name(id), int(item["price"])]
		if reason != "":
			b.text = "%s   (%s)" % [Catalog.item_name(id), reason]
		b.disabled = reason != "" or _ready_sent
	var lo: Dictionary = Game.loadout
	var primary: String = Catalog.item_name(lo["primary"]) if lo["primary"] != "" else "(none)"
	loadout_label.text = "YOUR GEAR\n\nPrimary:  %s\nSidearm:  %s\nFirst aid kits:  %d\nPainkillers:  %d\nFrag grenades:  %d\nMolotovs:  %d\nKevlar vest:  %s" % [
		primary, Catalog.item_name(lo["secondary"]), int(lo["medkit"]), int(lo["pills"]), int(lo["grenade"]), int(lo["molotov"]), "yes" if lo["armor"] else "no"]
	var ready_names := []
	var waiting := []
	for id in Net.players.keys():
		(ready_names if Game.shop_ready.has(id) else waiting).append(Net.player_name(id))
	status_label.text = "Ready: %s\nWaiting for: %s" % [", ".join(ready_names) if ready_names else "-", ", ".join(waiting) if waiting else "-"]
	ready_button.disabled = _ready_sent
	ready_button.text = "WAITING FOR TEAM..." if _ready_sent else "READY"
