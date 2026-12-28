extends Light3D
## Makes a light flicker like fire or a failing bulb.

@export var mode := "fire" # "fire" = constant wobble, "faulty" = occasional blackouts
var base_energy := -1.0
var _t := 0.0
var _off_timer := 0.0


func _ready() -> void:
	base_energy = light_energy
	_t = randf() * 100.0


func _process(delta: float) -> void:
	_t += delta
	if mode == "faulty":
		_off_timer -= delta
		if _off_timer <= 0.0:
			_off_timer = randf_range(0.05, 2.5)
			light_energy = base_energy if randf() < 0.7 else base_energy * 0.05
		return
	var n := sin(_t * 13.0) * 0.5 + sin(_t * 23.7) * 0.3 + sin(_t * 7.1) * 0.2
	light_energy = base_energy * (0.8 + n * 0.25)
