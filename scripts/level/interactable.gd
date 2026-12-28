extends Node3D
## Something a player can use with E: a pickup, an ammo pile, a door, a gate
## control panel, the finale radio. The player finds the nearest one it is
## looking at (see player.gd) and shows the prompt.
##
## When used:
##   local_only = true  -> handled on the player's own machine (ammo refill)
##   otherwise          -> the player asks the host via level.request_interact,
##                         and the host runs level._on_interact(...) for everyone.

var action := "" # "pickup", "ammo", "door", "gate", "radio"
var prompt := ""
var hold_time := 0.0
var radius := 2.2
var local_only := false
var enabled := true
var data := {} # extra info, e.g. {"item": "medkit"}


func _ready() -> void:
	add_to_group("interactables")


func configure(p_action: String, p_prompt: String, p_hold: float = 0.0, p_local: bool = false, p_data: Dictionary = {}) -> void:
	action = p_action
	prompt = p_prompt
	hold_time = p_hold
	local_only = p_local
	data = p_data
