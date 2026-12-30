extends Node
## Sound effects, synthesised from code at startup (no audio files needed).
## Autoloaded as "Sfx".
##
##   Sfx.play_3d("shot_rifle", position)   - positional sound in the world
##   Sfx.play_ui("buy")                    - flat 2D sound (UI, your own gun)
##   Sfx.make_loop_player("rain", -12.0)   - a looping ambience player
##
## Each sound is built sample-by-sample from noise, sine and saw waves with
## envelopes and simple filters. The gunshots, gun handling and zombie voices
## are then replaced by the designed versions in assets/sfx (see
## tools/gen_sfx.py and _load_files): same names, nothing else changes.

const RATE := 22050
const MAX_VOICES := 40

var streams := {} # name -> Array[AudioStreamWAV] (several variants each)
var _voices := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var t := Time.get_ticks_msec()
	_setup_buses()
	_generate_all()
	_load_files()
	print("[Sfx] synthesised %d sounds in %d ms" % [streams.size(), Time.get_ticks_msec() - t])


func play_3d(sound: String, pos: Vector3, volume_db: float = 0.0, pitch_var: float = 0.08, max_distance: float = 70.0) -> void:
	if not streams.has(sound) or _voices >= MAX_VOICES:
		return
	var scene := get_tree().current_scene
	if scene == null or not scene is Node3D:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[sound].pick_random()
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.max_distance = max_distance
	p.unit_size = 8.0
	p.attenuation_filter_cutoff_hz = 6000.0
	p.bus = "World"
	scene.add_child(p)
	p.global_position = pos
	p.play()
	_voices += 1
	p.finished.connect(func():
		_voices -= 1
		p.queue_free())


func play_ui(sound: String, volume_db: float = 0.0, pitch_var: float = 0.05) -> void:
	if not streams.has(sound):
		return
	var p := AudioStreamPlayer.new()
	p.stream = streams[sound].pick_random()
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


## A looping 2D player that the caller adds to its own scene (so it stops with it).
func make_loop_player(sound: String, volume_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	if streams.has(sound):
		p.stream = streams[sound][0]
	p.volume_db = volume_db
	p.autoplay = true
	return p


# ---------------------------------------------------------------- voices

## Audio buses (mixer channels) with effects, made from code:
##   World     - every 3D sound goes through a light reverb: streets and
##               stairwells ring a little, which is half of what makes it creepy
##   Radio     - voices over the radio: band-passed to a 350-3200 Hz "walkie
##               talkie" range with a touch of overdrive
##   Narrator  - pitched down slightly, a dark room reverb
##   Log       - Dr. Maren's recovered logs: lo-fi, crushed, like a damaged tape
func _setup_buses() -> void:
	_bus("World", [_reverb(0.55, 0.18, 0.5)])
	var hp := AudioEffectHighPassFilter.new()
	hp.cutoff_hz = 350.0
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 3200.0
	var drive := AudioEffectDistortion.new()
	drive.mode = AudioEffectDistortion.MODE_OVERDRIVE
	drive.drive = 0.22
	drive.post_gain = -2.0
	_bus("Radio", [hp, lp, drive, _reverb(0.15, 0.05, 0.2)])
	var pitch := AudioEffectPitchShift.new()
	pitch.pitch_scale = 0.9
	_bus("Narrator", [pitch, _reverb(0.7, 0.22, 0.4)])
	var hp2 := AudioEffectHighPassFilter.new()
	hp2.cutoff_hz = 500.0
	var lp2 := AudioEffectLowPassFilter.new()
	lp2.cutoff_hz = 2600.0
	var crush := AudioEffectDistortion.new()
	crush.mode = AudioEffectDistortion.MODE_LOFI
	crush.drive = 0.35
	crush.post_gain = -4.0
	_bus("Log", [hp2, lp2, crush, _reverb(0.4, 0.2, 0.3)])


func _bus(bus_name: String, effects: Array) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus_name)
	AudioServer.set_bus_send(i, "Master")
	for e in effects:
		AudioServer.add_bus_effect(i, e)


func _reverb(room: float, wet: float, damping: float) -> AudioEffectReverb:
	var r := AudioEffectReverb.new()
	r.room_size = room
	r.wet = wet
	r.dry = 1.0
	r.damping = damping
	return r


var _voice_player: AudioStreamPlayer


## The recorded voice line for (speaker, text), or null. Files are named by a
## hash of speaker + text (tools/gen_voices.py makes them), so editing a line
## in campaign.gd just needs the generator run again.
static func voice_path(speaker: String, text: String) -> String:
	return "res://assets/voice/%s.wav" % ("%s|%s" % [speaker, text]).md5_text().substr(0, 12)


func voice_stream(speaker: String, text: String) -> AudioStream:
	var path := voice_path(speaker, text)
	if not ResourceLoader.exists(path):
		return null
	return load(path)


## Play a voice line (cuts off the previous one). Returns its length in
## seconds, or 0 if there's no recording for it.
func play_voice(speaker: String, text: String, volume_db: float = 2.0) -> float:
	var stream := voice_stream(speaker, text)
	if stream == null:
		return 0.0
	if _voice_player == null:
		_voice_player = AudioStreamPlayer.new()
		add_child(_voice_player)
	_voice_player.stop()
	_voice_player.stream = stream
	_voice_player.bus = voice_bus(speaker)
	_voice_player.volume_db = volume_db
	_voice_player.play()
	return stream.get_length()


func stop_voice() -> void:
	if _voice_player:
		_voice_player.stop()


static func voice_bus(speaker: String) -> String:
	match speaker:
		"NARRATOR":
			return "Narrator"
		"MAREN LOG":
			return "Log"
	return "Radio"


# ---------------------------------------------------------------- synthesis

func _generate_all() -> void:
	seed(12345) # same sounds every run
	# _layered_shot(length, body_decay, body_freq_start, body_freq_end, sub_hz, sub_amt, crack_amt, mech_click, tail, gain)
	_add("shot_pistol", 3, func(): return _layered_shot(0.55, 26.0, 2600.0, 700.0, 110.0, 0.55, 0.9, 0.06, 0.25, 0.8))
	_add("shot_magnum", 2, func(): return _layered_shot(0.95, 11.0, 1800.0, 260.0, 70.0, 1.0, 1.0, 0.0, 0.4, 0.95))
	_add("shot_smg", 3, func(): return _layered_shot(0.32, 38.0, 3000.0, 1000.0, 130.0, 0.35, 0.7, 0.03, 0.15, 0.6))
	_add("shot_rifle", 3, func(): return _layered_shot(0.6, 20.0, 3200.0, 500.0, 90.0, 0.65, 1.0, 0.04, 0.3, 0.8))
	_add("shot_shotgun", 2, func(): return _layered_shot(1.0, 9.0, 1300.0, 150.0, 55.0, 1.2, 0.8, 0.0, 0.45, 1.0))
	_add("shot_sniper", 2, func(): return _layered_shot(1.4, 8.0, 3500.0, 300.0, 60.0, 1.1, 1.2, 0.0, 0.6, 1.0))
	_add("rocket_fire", 1, _rocket_whoosh)
	_add("thunder", 2, _thunder)
	_add("dry_fire", 1, func(): return _click(0.04, 0.5))
	_add("reload", 1, _reload_sound)
	_add("pump", 1, func(): return _two_clicks(0.18))
	_add("hit_flesh", 3, func(): return _thud(0.12, 0.18, 90.0))
	_add("headshot", 2, func(): return _thud(0.16, 0.3, 120.0))
	_add("shove", 2, _whoosh)
	_add("footstep", 4, func(): return _thud(0.06, 0.25, 70.0, 0.25))
	_add("explosion", 2, _explosion)
	_add("glass", 2, _glass)
	_add("growl", 6, _growl)
	_add("growl_big", 2, func(): return _growl(0.6))
	_add("scream", 2, _scream)
	_add("leaper_shriek", 2, func(): return _scream(1.8))
	_add("bloater_pop", 1, func(): return _thud(0.6, 0.12, 50.0, 1.0))
	_add("door", 1, _rumble)
	_add("buy", 1, func(): return _ding([1200.0, 1600.0], 0.12))
	_add("pickup", 1, func(): return _ding([900.0, 1350.0], 0.07))
	_add("ui_click", 1, func(): return _click(0.02, 0.4))
	_add("radio", 1, _radio_squelch)
	_add("heartbeat", 1, _heartbeat)
	_add("hurt", 2, func(): return _thud(0.15, 0.1, 60.0, 0.8))
	_add_loop("rain", _rain_loop())
	_add_loop("wind", _wind_loop())
	_add_loop("drone", _drone_loop())
	_add_loop("fire", _fire_loop())
	_add_loop("alarm", _alarm_loop())
	# Movement / weapons added for the special arsenal
	_add("launcher", 2, func(): return _gunshot(0.6, 10.0, 0.25, 0.02, 60.0, 1.0, 0.8))
	_add("sword_swing", 2, func(): return _swing(0.32))
	_add("sword_heavy", 1, func(): return _swing(0.5))
	_add("sword_charge", 1, _charge_up)
	_add("slide", 2, _slide)
	_add("breath", 2, _breath)
	_add("ads", 1, func(): return _click(0.05, 0.25))
	_add("slam", 2, func(): return _thud(0.9, 0.08, 40.0, 1.0))
	_add("spit", 3, _spit)
	_add("needle_fire", 2, func(): return _gunshot(0.18, 40.0, 0.7, 0.2, 400.0, 0.2, 0.35))
	_add("orb_fire", 2, _orb)
	_add("boss_roar", 2, func(): return _growl(0.45))
	_add("scare_sting", 2, _sting)
	_add("whisper", 2, _whisper)
	_add("beacon", 1, func(): return _ding([520.0, 780.0, 1040.0], 0.18))
	_add("pump_start", 1, _engine_start)
	_add_loop("laser_loop", _laser_loop())
	_add_loop("flame_loop", _flame_loop())
	_add_loop("saw_loop", _saw_loop())
	_add_loop("rotor_loop", _rotor_loop())
	_add_loop("klaxon_loop", _klaxon_loop())
	# Horror layer: creepy one-shots the level scatters around you, the
	# pocket-radio static that crackles when enemies are close, and more.
	_add("blink", 2, _blink)
	_add("creak", 2, _creak)
	_add("knock", 1, _knock)
	_add("music_box", 2, _music_box)
	_add("distant_scream", 2, _distant_scream)
	_add("swarm_roar", 2, _swarm_roar)
	_add("missile", 2, _rocket_whoosh)
	_add("vent_hiss", 1, _vent_hiss)
	_add_loop("static_loop", _static_loop())
	_add_loop("dread_loop", _dread_loop())
	_add_loop("surf_loop", _surf_loop())
	randomize()


## Designed sounds (tools/gen_sfx.py) in assets/sfx/<name>_<n>.wav replace
## the synthesised placeholder of the same name; the _<n> files are variants.
func _load_files() -> void:
	const DIR := "res://assets/sfx/"
	var found := {}
	for f: String in ResourceLoader.list_directory(DIR):
		if not f.ends_with(".wav"):
			continue
		var base := f.get_basename()
		var cut := base.rfind("_")
		if cut <= 0 or not base.substr(cut + 1).is_valid_int():
			continue
		var sound := base.substr(0, cut)
		var stream: AudioStream = load(DIR + f)
		if stream:
			if not found.has(sound):
				found[sound] = []
			found[sound].append(stream)
	for sound in found:
		if sound.ends_with("_loop") or sound.ends_with("_idle"):
			for st in found[sound]:
				var wav := st as AudioStreamWAV
				if wav:
					wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
					wav.loop_begin = 0
					wav.loop_end = int(wav.get_length() * wav.mix_rate)
		streams[sound] = found[sound]


func _add(sound: String, variants: int, gen: Callable) -> void:
	var list := []
	for i in variants:
		list.append(_to_stream(gen.call(), false))
	streams[sound] = list


func _add_loop(sound: String, samples: PackedFloat32Array) -> void:
	streams[sound] = [_to_stream(samples, true)]


func _to_stream(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = samples.size()
	return s


func _buffer(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b


## Adds a quick echo, like a shot bouncing off buildings.
func _echo(b: PackedFloat32Array, delay: float, feedback: float) -> void:
	var d := int(delay * RATE)
	for i in range(d, b.size()):
		b[i] += b[i - d] * feedback


## crack = sharp start, body = filtered noise, thump = low sine "punch".
func _gunshot(dur: float, decay: float, lp_start: float, lp_end: float, thump_hz: float, thump_amt: float, gain: float) -> PackedFloat32Array:
	var b := _buffer(dur)
	var lp := 0.0
	var crack_len := int(0.004 * RATE)
	for i in b.size():
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		lp += (noise - lp) * lerpf(lp_start, lp_end, minf(t * 6.0, 1.0))
		var env := exp(-t * decay)
		var thump := sin(TAU * thump_hz * t * (1.0 - t)) * exp(-t * 30.0) * thump_amt
		var s := lp * 1.8 * env + thump
		if i < crack_len:
			s += noise * (1.0 - float(i) / crack_len)
		b[i] = s * gain
	_echo(b, 0.11, 0.3)
	return b


## A layered gunshot:
##   crack - 2-3 ms burst of raw white noise (the supersonic "snap")
##   body  - noise through a resonant band-pass filter whose centre frequency
##           sweeps from body_f0 down to body_f1 (the "boom" that falls in pitch)
##   sub   - a sine sweeping down from sub_hz to ~40% of it (chest thump)
##   mech  - a tiny metallic tick ~45 ms later (the action cycling)
##   tail  - three filtered echoes (street reflections)
## The mix goes through tanh() soft clipping, which squashes peaks so the
## sound is loud and punchy without harsh digital distortion.
func _layered_shot(dur: float, body_decay: float, body_f0: float, body_f1: float, sub_hz: float,
		sub_amt: float, crack_amt: float, mech: float, tail: float, gain: float) -> PackedFloat32Array:
	var b := _buffer(dur)
	# State-variable filter (band-pass) state.
	var low := 0.0
	var band := 0.0
	var sub_phase := 0.0
	var crack_len := int(0.003 * RATE)
	var mech_at := int(0.045 * RATE)
	for i in b.size():
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		# Band-pass sweep: f = cutoff, q = resonance damping (lower = ringier).
		var fc := lerpf(body_f0, body_f1, minf(t * 9.0, 1.0))
		var f := 2.0 * sin(PI * fc / RATE)
		var q := 0.6
		low += f * band
		var high := noise - low - q * band
		band += f * high
		var body := band * exp(-t * body_decay) * 2.2
		# Sub thump: integrate a falling frequency to get a clean sweep.
		sub_phase += TAU * sub_hz * lerpf(1.0, 0.4, minf(t * 8.0, 1.0)) / RATE
		var sub := sin(sub_phase) * exp(-t * 22.0) * sub_amt
		var sample := body + sub
		if i < crack_len:
			sample += noise * crack_amt * (1.0 - float(i) / crack_len) * 1.5
		if mech > 0.0 and i >= mech_at and i < mech_at + 300:
			var k := i - mech_at
			sample += sin(TAU * 3800.0 * k / RATE) * exp(-k / 40.0) * mech * 6.0
		b[i] = tanh(sample * 1.6) * gain
	# Echo tail: delayed, quieter, duller copies.
	var dry := b.duplicate()
	for tap in [[0.07, 0.35], [0.16, 0.22], [0.29, 0.12]]:
		var d := int(float(tap[0]) * RATE)
		var lp := 0.0
		for i in range(d, b.size()):
			lp += (dry[i - d] - lp) * 0.25
			b[i] += lp * float(tap[1]) * tail * 2.0
	return b


## Thunder: a sharp crack followed by a long, slowly fading low rumble.
func _thunder() -> PackedFloat32Array:
	var b := _buffer(3.5)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.05
		lp2 += (lp - lp2) * 0.08
		var rumble := lp2 * 9.0 * exp(-t * 0.9) * (0.7 + 0.3 * sin(TAU * 1.3 * t))
		var crack := n * exp(-t * 12.0) * 0.6
		b[i] = tanh((rumble + crack) * 1.2) * 0.9
	return b


## Rocket launch: a thump plus a long hissing whoosh that fades away.
func _rocket_whoosh() -> PackedFloat32Array:
	var b := _layered_shot(1.2, 14.0, 900.0, 200.0, 60.0, 1.0, 0.6, 0.0, 0.3, 0.9)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * lerpf(0.5, 0.08, t)
		b[i] += lp * 0.6 * minf(t * 20.0, 1.0) * exp(-t * 2.2)
	return b


## Helicopter rotor: noise chopped by the blade-pass rate (~6 Hz "whup")
## over a low engine drone. Seamless so it loops.
func _rotor_loop() -> PackedFloat32Array:
	var b := _buffer(2.0)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.12
		var chop := pow(0.5 + 0.5 * sin(TAU * 6.0 * t), 6.0)
		var drone := sin(TAU * 55.0 * t) * 0.15 + sin(TAU * 110.0 * t) * 0.07
		b[i] = (lp * (0.25 + chop * 1.6) + drone) * 0.5
	return _seamless(b, 0.1)


func _click(dur: float, gain: float) -> PackedFloat32Array:
	var b := _buffer(dur)
	for i in b.size():
		var t := float(i) / RATE
		b[i] = (randf() * 2.0 - 1.0) * exp(-t * 300.0) * gain + sin(TAU * 2500.0 * t) * exp(-t * 200.0) * gain * 0.5
	return b


func _two_clicks(gap: float) -> PackedFloat32Array:
	var b := _buffer(gap + 0.1)
	var c := _click(0.06, 0.7)
	for i in c.size():
		b[i] += c[i]
		b[i + int(gap * RATE)] += c[i]
	return b


func _reload_sound() -> PackedFloat32Array:
	var b := _buffer(0.6)
	var c := _click(0.06, 0.6)
	for start in [0.0, 0.32, 0.42]:
		var o := int(start * RATE)
		for i in c.size():
			if o + i < b.size():
				b[o + i] += c[i]
	for i in range(int(0.32 * RATE), b.size()): # metallic ring of the magazine seating
		var t := float(i) / RATE - 0.32
		b[i] += sin(TAU * 1800.0 * t) * exp(-t * 40.0) * 0.15
	return b


func _thud(dur: float, lp_amt: float, freq: float, gain: float = 0.8) -> PackedFloat32Array:
	var b := _buffer(dur)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * lp_amt
		b[i] = (lp * 2.0 + sin(TAU * freq * t) * 0.6) * exp(-t * (8.0 / dur)) * gain
	return b


func _whoosh() -> PackedFloat32Array:
	var b := _buffer(0.25)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * (0.05 + t * 1.2)
		lp2 += (lp - lp2) * 0.3
		b[i] = (lp - lp2) * sin(PI * t / 0.25) * 1.6
	return b


## An airlock venting: a bright hiss that swells, then thins out as the
## pressure falls (3 s).
func _vent_hiss() -> PackedFloat32Array:
	var b := _buffer(3.0)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.35
		var env := minf(t / 0.15, 1.0) * pow(1.0 - t / 3.0, 1.6)
		b[i] = (n - lp) * env * 0.5
	return b


func _explosion() -> PackedFloat32Array:
	var b := _buffer(2.2)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * lerpf(0.6, 0.02, minf(t / 1.2, 1.0))
		var rumble := sin(TAU * (45.0 - t * 10.0) * t) * exp(-t * 2.0) * 0.6
		b[i] = (lp * 2.2 * exp(-t * 2.0) + rumble) * 0.9
	_echo(b, 0.18, 0.35)
	return b


func _glass() -> PackedFloat32Array:
	var b := _buffer(0.6)
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		b[i] = n * exp(-t * 12.0) * 0.5
	for k in 8: # tinkles
		var start := randi_range(0, int(0.4 * RATE))
		var f := randf_range(3000.0, 6000.0)
		for i in range(start, mini(start + 2000, b.size())):
			var t := float(i - start) / RATE
			b[i] += sin(TAU * f * t) * exp(-t * 60.0) * 0.2
	return b


## A gurgling zombie groan: saw-wave voice plus noise, wobbling in pitch and volume.
func _growl(pitch_mul: float = 1.0) -> PackedFloat32Array:
	var dur := randf_range(0.9, 1.6)
	var b := _buffer(dur)
	var base := randf_range(70.0, 110.0) * pitch_mul
	var am := randf_range(14.0, 28.0)
	var phase := 0.0
	var lp := 0.0
	var lp_noise := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var f := base * (1.0 + 0.15 * sin(TAU * 1.3 * t) + randf_range(-0.03, 0.03))
		phase = fmod(phase + f / RATE, 1.0)
		var saw := phase * 2.0 - 1.0
		lp += (saw - lp) * 0.08
		lp_noise += ((randf() * 2.0 - 1.0) - lp_noise) * 0.12
		var gurgle := 0.55 + 0.45 * sin(TAU * am * t)
		var env := sin(PI * t / dur)
		b[i] = (lp * 1.2 + lp_noise * 0.9) * gurgle * env * 0.8
	return b


## A rising shriek (horde incoming / leaper).
func _scream(dur: float = 1.6) -> PackedFloat32Array:
	var b := _buffer(dur)
	var phase := 0.0
	var lp := 0.0
	var start_f := randf_range(260.0, 320.0)
	for i in b.size():
		var t := float(i) / RATE
		var shape := sin(PI * minf(t / dur * 1.3, 1.0))
		var f := start_f + 380.0 * shape + 25.0 * sin(TAU * 7.0 * t)
		phase = fmod(phase + f / RATE, 1.0)
		var saw := phase * 2.0 - 1.0
		var n := randf() * 2.0 - 1.0
		lp += ((saw * 0.7 + n * 0.5) - lp) * 0.35
		b[i] = lp * sin(PI * t / dur) * 0.75
	_echo(b, 0.2, 0.35)
	return b


func _rumble() -> PackedFloat32Array:
	var b := _buffer(1.6)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.05
		b[i] = (lp * 2.5 + sin(TAU * 55.0 * t) * 0.3 + sin(TAU * 1100.0 * t) * 0.03 * randf()) * sin(PI * t / 1.6) * 0.8
	return b


func _ding(freqs: Array, gap: float) -> PackedFloat32Array:
	var b := _buffer(gap * freqs.size() + 0.4)
	for k in freqs.size():
		var o := int(k * gap * RATE)
		for i in range(o, b.size()):
			var t := float(i - o) / RATE
			b[i] += sin(TAU * float(freqs[k]) * t) * exp(-t * 9.0) * 0.35
	return b


func _radio_squelch() -> PackedFloat32Array:
	var b := _buffer(0.3)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.5
		b[i] = (n - lp) * 0.6 * (1.0 - t / 0.3)
	return b


func _heartbeat() -> PackedFloat32Array:
	var b := _buffer(0.8)
	for beat in [0.0, 0.22]:
		var o := int(beat * RATE)
		for i in range(o, mini(o + int(0.2 * RATE), b.size())):
			var t := float(i - o) / RATE
			b[i] += sin(TAU * 50.0 * t) * exp(-t * 25.0) * 0.9
	return b


## Makes a seamless loop by cross-fading the tail into the head.
func _seamless(b: PackedFloat32Array, fade: float) -> PackedFloat32Array:
	var f := int(fade * RATE)
	var n := b.size() - f
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = b[i]
	for i in f:
		var w := float(i) / f
		out[i] = b[i] * w + b[n + i] * (1.0 - w)
	return out


func _rain_loop() -> PackedFloat32Array:
	var b := _buffer(4.5)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.6
		lp2 += (n - lp2) * 0.08
		b[i] = (lp - lp2) * 0.35
		if randf() < 0.002: # individual drops
			b[i] += randf_range(-0.4, 0.4)
	return _seamless(b, 0.5)


func _wind_loop() -> PackedFloat32Array:
	var b := _buffer(8.5)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * (0.015 + 0.01 * sin(TAU * 0.13 * t))
		b[i] = lp * (2.5 + 1.5 * sin(TAU * 0.11 * t))
	return _seamless(b, 0.5)


## A low, uneasy pad for tension.
func _drone_loop() -> PackedFloat32Array:
	var b := _buffer(8.0)
	var p1 := 0.0
	var p2 := 0.0
	var p3 := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		p1 = fmod(p1 + 55.0 / RATE, 1.0)
		p2 = fmod(p2 + 55.4 / RATE, 1.0)
		p3 = fmod(p3 + 82.5 / RATE, 1.0)
		var s := (p1 * 2.0 - 1.0) + (p2 * 2.0 - 1.0) + (p3 * 2.0 - 1.0) * 0.5 * (0.5 + 0.5 * sin(TAU * 0.125 * t))
		lp += (s - lp) * 0.02
		b[i] = lp * 0.45
	return b # 8 s holds an exact number of cycles of every partial, so it loops cleanly


func _fire_loop() -> PackedFloat32Array:
	var b := _buffer(3.5)
	var lp := 0.0
	for i in b.size():
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.04
		b[i] = lp * 1.5
		if randf() < 0.0015: # crackles
			for k in range(i, mini(i + 60, b.size())):
				b[k] += randf_range(-0.5, 0.5) * (1.0 - float(k - i) / 60.0)
	return _seamless(b, 0.4)


func _alarm_loop() -> PackedFloat32Array:
	var b := _buffer(1.6)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var f := 720.0 if fmod(t, 0.8) < 0.4 else 960.0
		phase = fmod(phase + f / RATE, 1.0)
		b[i] = (1.0 if phase < 0.5 else -1.0) * 0.22
	return b


# ---------------------------------------------------------------- added sounds

func _swing(dur: float) -> PackedFloat32Array:
	var b := _buffer(dur)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * (0.02 + 0.5 * sin(PI * t / dur))
		lp2 += (lp - lp2) * 0.2
		b[i] = (lp - lp2) * sin(PI * t / dur) * 2.2 + sin(TAU * 1400.0 * t) * exp(-t * 30.0) * 0.05
	return b


func _charge_up() -> PackedFloat32Array:
	var b := _buffer(1.0)
	var phase := 0.0
	for i in b.size():
		var t := float(i) / RATE
		phase = fmod(phase + (180.0 + 700.0 * t * t) / RATE, 1.0)
		b[i] = (sin(TAU * phase) * 0.6 + (randf() - 0.5) * 0.15) * minf(t * 4.0, 1.0) * 0.35
	return b


func _slide() -> PackedFloat32Array:
	var b := _buffer(0.7)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.25
		b[i] = lp * 0.9 * exp(-t * 3.0) * minf(t * 30.0, 1.0)
	return b


## Ship klaxon: a rising two-tone whoop with a harsh square edge, 1.2 s, looping.
func _klaxon_loop() -> PackedFloat32Array:
	var b := _buffer(1.2)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var u := fmod(t, 0.6) / 0.6
		var f := lerpf(420.0, 880.0, u) if t < 0.6 else lerpf(880.0, 420.0, u * 0.25 + 0.75)
		ph += TAU * f / RATE
		var sq := signf(sin(ph)) * 0.35 + sin(ph) * 0.4 + sin(ph * 2.0) * 0.15
		b[i] = sq * 0.5 * (0.85 + 0.15 * sin(t * 40.0))
	return b


func _breath() -> PackedFloat32Array:
	var b := _buffer(0.9)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.3
		lp2 += (lp - lp2) * 0.05
		b[i] = (lp - lp2) * sin(PI * t / 0.9) * 0.8
	return b


func _spit() -> PackedFloat32Array:
	var b := _buffer(0.35)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.4
		b[i] = (lp + sin(TAU * (300.0 - t * 500.0) * t) * 0.4) * exp(-t * 12.0) * 0.9
	return b


func _orb() -> PackedFloat32Array:
	var b := _buffer(0.5)
	for i in b.size():
		var t := float(i) / RATE
		var f := 900.0 - t * 1200.0
		b[i] = sin(TAU * f * t) * exp(-t * 7.0) * 0.4 + sin(TAU * f * 1.5 * t) * exp(-t * 9.0) * 0.2
	return b


## A loud dissonant orchestral-style hit for jump scares.
func _sting() -> PackedFloat32Array:
	var b := _buffer(2.0)
	var freqs := [196.0, 207.6, 293.7, 311.1, 415.3, 587.3]
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var s := 0.0
		for f in freqs:
			s += sin(TAU * f * t + sin(TAU * 5.0 * t) * 0.3)
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.3
		var hit := lp * exp(-t * 18.0) * 2.0 # the "slam" at the start
		b[i] = (s / freqs.size() * 1.4 * exp(-t * 1.5) + hit) * minf(t * 200.0, 1.0)
	_echo(b, 0.23, 0.35)
	return b


func _whisper() -> PackedFloat32Array:
	var b := _buffer(1.6)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.5
		lp2 += (lp - lp2) * 0.12
		var syll := 0.5 + 0.5 * sin(TAU * 4.5 * t + sin(TAU * 1.1 * t) * 2.0)
		b[i] = (lp - lp2) * syll * sin(PI * t / 1.6) * 0.9
	_echo(b, 0.3, 0.4)
	return b


func _engine_start() -> PackedFloat32Array:
	var b := _buffer(2.0)
	var phase := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var f := 25.0 + 40.0 * minf(t / 1.2, 1.0)
		phase = fmod(phase + f / RATE, 1.0)
		var s := (1.0 if phase < 0.3 else -0.4)
		lp += (s - lp) * 0.1
		b[i] = (lp * 0.7 + (randf() - 0.5) * 0.2) * minf(t * 3.0, 1.0) * (1.0 - maxf(0.0, t - 1.6) / 0.4)
	return b


func _laser_loop() -> PackedFloat32Array:
	var b := _buffer(1.0) # exact cycles of 110 / 220 / 330 Hz in one second
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var s := sin(TAU * 110.0 * t) * 0.5 + sin(TAU * 220.0 * t) * 0.3 + sin(TAU * 330.0 * t) * 0.2
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.6
		b[i] = (s * (0.75 + 0.25 * sin(TAU * 12.0 * t)) + lp * 0.12) * 0.45
	return b


func _flame_loop() -> PackedFloat32Array:
	var b := _buffer(2.5)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.12
		lp2 += (n - lp2) * 0.5
		b[i] = (lp * 1.6 + lp2 * 0.25) * (0.8 + 0.2 * sin(TAU * 3.0 * t))
	return _seamless(b, 0.3)


func _saw_loop() -> PackedFloat32Array:
	var b := _buffer(1.0)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var phase := fmod(t * 90.0, 1.0)
		var s := (phase * 2.0 - 1.0) + (fmod(t * 180.0, 1.0) * 2.0 - 1.0) * 0.4
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.7
		b[i] = (s * (0.7 + 0.3 * sin(TAU * 30.0 * t)) + lp * 0.25) * 0.35
	return b


# ---------------------------------------------------------------- horror layer

## Phaser blink: a falling electric zap with crackle.
func _blink() -> PackedFloat32Array:
	var b := _buffer(0.6)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / RATE
		ph += (1800.0 * exp(-t * 7.0) + 60.0) / RATE
		var crackle := (randf() * 2.0 - 1.0) * (1.0 if randf() < 0.08 else 0.15)
		b[i] = (sin(TAU * ph) * 0.6 + crackle) * exp(-t * 6.0) * minf(t * 400.0, 1.0)
	_echo(b, 0.09, 0.3)
	return b


## A long metal groan: a slowly bending low tone with resonant overtones.
func _creak() -> PackedFloat32Array:
	var b := _buffer(2.6)
	var ph := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var f := 70.0 + 25.0 * sin(t * 1.3) + 12.0 * sin(t * 7.1)
		ph = fmod(ph + f / RATE, 1.0)
		var saw := ph * 2.0 - 1.0
		lp += (saw - lp) * 0.06
		var stick := 0.6 + 0.4 * sin(TAU * 11.0 * t) # stick-slip judder
		b[i] = lp * stick * sin(PI * t / 2.6) * 0.8
	_echo(b, 0.35, 0.45)
	return b


## Three slow knocks behind a wall.
func _knock() -> PackedFloat32Array:
	var b := _buffer(2.2)
	for k in 3:
		var start := int((0.15 + k * 0.55) * RATE)
		var lp := 0.0
		for i in int(0.18 * RATE):
			var t := float(i) / RATE
			lp += ((randf() * 2.0 - 1.0) - lp) * 0.08
			if start + i < b.size():
				b[start + i] += (lp * 2.0 + sin(TAU * 95.0 * t)) * exp(-t * 28.0) * 0.8
	_echo(b, 0.21, 0.35)
	return b


## A wind-up music box, out of tune and slowing down.
func _music_box() -> PackedFloat32Array:
	var b := _buffer(4.0)
	var notes := [783.99, 659.25, 698.46, 587.33, 622.25, 523.25, 493.88, 466.16]
	var t0 := 0.0
	var gap := 0.32
	for n in notes:
		var f: float = n * randf_range(0.985, 1.0)
		var start := int(t0 * RATE)
		for i in int(1.2 * RATE):
			var t := float(i) / RATE
			if start + i >= b.size():
				break
			b[start + i] += (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.01 * t)) * exp(-t * 4.5) * 0.35
		t0 += gap
		gap *= 1.09 # running down
	_echo(b, 0.27, 0.4)
	return b


## A scream far away down the streets: muffled, with a long echo.
func _distant_scream() -> PackedFloat32Array:
	var b := _scream(1.4)
	var lp := 0.0
	for i in b.size():
		lp += (b[i] - lp) * 0.12
		b[i] = lp * 0.9
	var out := _buffer(3.0)
	for i in b.size():
		out[i] = b[i]
	_echo(out, 0.42, 0.5)
	return out


## A swarm: dozens of voices shrieking at once, swelling like a wave.
func _swarm_roar() -> PackedFloat32Array:
	var b := _buffer(3.5)
	var phases := []
	var freqs := []
	for k in 14:
		phases.append(randf())
		freqs.append(randf_range(140.0, 520.0))
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var s := 0.0
		for k in 14:
			var f: float = freqs[k] * (1.0 + 0.25 * sin(t * (2.0 + k) + k)) * (1.0 + t * 0.12)
			phases[k] = fmod(float(phases[k]) + f / RATE, 1.0)
			s += (float(phases[k]) * 2.0 - 1.0) * (0.5 + 0.5 * sin(t * (5.0 + k * 0.7) + k))
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.25
		var env := smoothstep(0.0, 0.8, t) * (1.0 - smoothstep(2.6, 3.5, t))
		b[i] = tanh((s / 14.0 * 1.6 + lp * 0.5) * 1.5) * env * 0.85
	_echo(b, 0.18, 0.4)
	return b


## Pocket-radio static: hiss with crackles and a faint, unreadable tone that
## comes and goes. It plays louder the closer the nearest enemy is.
func _static_loop() -> PackedFloat32Array:
	var b := _buffer(4.0)
	var lp := 0.0
	var hp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.45
		hp = lp - hp * 0.2
		var pop := (randf() * 2.0 - 1.0) * (1.0 if randf() < 0.004 else 0.0)
		var tone := sin(TAU * 1170.0 * t) * 0.12 * maxf(0.0, sin(TAU * 0.5 * t))
		var flutter := 0.7 + 0.3 * sin(TAU * 7.0 * t + sin(TAU * 0.25 * t) * 3.0)
		b[i] = (hp * 0.45 * flutter + pop + tone)
	return _seamless(b, 0.2)


## Dread: a deep pulse and a dissonant, breathing choir-like pad.
func _dread_loop() -> PackedFloat32Array:
	var b := _buffer(8.0)
	var freqs := [55.0, 58.3, 82.4, 116.5, 123.5]
	for i in b.size():
		var t := float(i) / RATE
		var s := 0.0
		for k in freqs.size():
			var f: float = freqs[k]
			s += sin(TAU * f * t + 0.6 * sin(TAU * 0.13 * (k + 1) * t)) * (0.6 + 0.4 * sin(TAU * 0.0625 * (k + 1) * t))
		var pulse := 0.7 + 0.3 * pow(maxf(0.0, sin(TAU * 0.5 * t)), 8.0)
		b[i] = s / freqs.size() * 0.55 * pulse
	return _seamless(b, 0.5)


## Waves on a beach: slow swells of filtered noise with a hiss on each break.
func _surf_loop() -> PackedFloat32Array:
	var b := _buffer(8.0)
	var lp := 0.0
	var lp2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var n := randf() * 2.0 - 1.0
		lp += (n - lp) * 0.05
		lp2 += (n - lp2) * 0.4
		var swell := pow(0.5 + 0.5 * sin(TAU * t / 8.0 * 2.0), 2.0)
		var brk := pow(maxf(0.0, sin(TAU * t / 8.0 * 2.0 + 0.6)), 6.0)
		b[i] = lp * 2.2 * (0.3 + swell) * 0.5 + lp2 * brk * 0.25
	return _seamless(b, 0.6)
