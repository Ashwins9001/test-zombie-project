extends Node
## Auto performance: if the frame rate stays under TARGET for a few seconds
## in a level, turn off the most expensive effects one at a time (screen-space
## indirect light, volumetric fog, SSAO, then 85% render scale) until it
## recovers. Only this session's settings change, not what's saved, and
## the HUD says what it turned off. "auto_perf": false in settings disables it.

const TARGET := 45.0
const STEPS := [["ssil", "indirect lighting"], ["volumetric_fog", "volumetric fog"], ["ssao", "ambient occlusion"], ["render_scale", "render scale 85%"]]

var level = null
var _low_t := 0.0
var _step := 0
var _cool := 8.0 # give loading hitches time to pass first


func _process(delta: float) -> void:
	if not bool(Game.settings.get("auto_perf", true)) or _step >= STEPS.size():
		return
	if DisplayServer.get_name() == "headless" or not Engine.get_write_movie_path().is_empty():
		return # (a Movie Maker recording runs slower than real time on purpose)
	_cool -= delta
	if _cool > 0.0:
		return
	var fps := Engine.get_frames_per_second()
	_low_t = _low_t + delta if fps < TARGET else maxf(0.0, _low_t - delta * 2.0)
	if _low_t < 5.0:
		return
	_low_t = 0.0
	_cool = 6.0
	var key: String = STEPS[_step][0]
	_step += 1
	var was = Game.settings.get(key)
	if key == "render_scale":
		if float(Game.settings.get("render_scale", 1.0)) <= 0.85:
			return
		Game.settings["render_scale"] = 0.85
	else:
		if not bool(Game.settings.get(key, false)):
			return # already off: next step next time
		Game.settings[key] = false
	if Game.has_method("apply_settings"):
		Game.apply_settings()
	# The effect is now off for this session, but the settings stay as you
	# chose them, so nothing lowered here is ever saved to disk.
	Game.settings[key] = was
	if level and level.hud:
		level.hud.show_center("Low frame rate: turned off %s" % STEPS[_step - 1][1], 2.0)
	print("[Perf] fps %d: turned off %s" % [fps, key])
