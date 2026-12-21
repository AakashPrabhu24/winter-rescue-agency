extends Node

## Global audio manager for Rescue Agency (Autoload: /root/AudioManager).
## Handles:
##  - 5 loopable music tracks with smooth crossfading (menu, lobby, ingame, tutorial, disaster)
##  - Master / Music / SFX / Ambience audio buses
##  - Pooled one-shot SFX (uploaded MP3s + synthesized procedural WAVs)
##  - Continuous pitch-scaled loops (snow footsteps, car engine, heli rotor, siren, winter wind)

const MUSIC_PATHS := {
	"menu": "res://assets/audio/music/menu_theme.mp3",
	"lobby": "res://assets/audio/music/lobby_theme.mp3",
	"ingame": "res://assets/audio/music/ingame_ost.mp3",
	"tutorial": "res://assets/audio/music/tutorial_theme.mp3",
	"disaster": "res://assets/audio/music/disaster_rush.mp3",
}

const SFX_PATHS := {
	# Uploaded audio pack SFX (MP3)
	"ui_hover": "res://assets/audio/sfx/ui_hover.wav",
	"ui_click": "res://assets/audio/sfx/ui_click.wav",
	"footsteps_snow": "res://assets/audio/sfx/footsteps_snow.wav",
	"car_engine_idle": "res://assets/audio/sfx/car_engine_idle.wav",
	"car_accelerate": "res://assets/audio/sfx/car_accelerate.wav",
	"car_brake": "res://assets/audio/sfx/car_brake.wav",
	"car_get_in": "res://assets/audio/sfx/car_get_in.wav",
	# Compressed OGG ambient/loop/large SFX
	"heli_rotor_loop": "res://assets/audio/sfx/heli_rotor_loop.ogg",
	"siren_loop": "res://assets/audio/sfx/siren_loop.ogg",
	"wind_ambience": "res://assets/audio/sfx/wind_ambience.ogg",
	"jump": "res://assets/audio/sfx/jump.wav",
	"land_snow": "res://assets/audio/sfx/land_snow.wav",
	"gunshot_pistol": "res://assets/audio/sfx/gunshot_pistol.wav",
	"gunshot_shotgun": "res://assets/audio/sfx/gunshot_shotgun.wav",
	"gunshot_rifle": "res://assets/audio/sfx/gunshot_rifle.wav",
	"reload_click": "res://assets/audio/sfx/reload_click.wav",
	"melee_swing": "res://assets/audio/sfx/melee_swing.wav",
	"item_pickup": "res://assets/audio/sfx/item_pickup.wav",
	"repair_wrench": "res://assets/audio/sfx/repair_wrench.wav",
	"tailgate_clunk": "res://assets/audio/sfx/tailgate_clunk.wav",
	"explosion_fire": "res://assets/audio/sfx/explosion_fire.ogg",
	"avalanche_rumble": "res://assets/audio/sfx/avalanche_rumble.ogg",
	"sos_dispatch": "res://assets/audio/sfx/sos_dispatch.ogg",
	"mission_complete": "res://assets/audio/sfx/mission_complete.ogg",
	"mission_fail": "res://assets/audio/sfx/mission_fail.ogg",
}

const DEFAULT_MUSIC_VOL := 0.50
const DEFAULT_SFX_VOL := 0.85
const DEFAULT_AMBIENCE_VOL := 0.45
const ENGINE_PITCH_MIN := 0.85
const ENGINE_PITCH_MAX := 1.48
const ACCEL_COOLDOWN_MS := 1400
const BRAKE_COOLDOWN_MS := 950
const HOVER_COOLDOWN_MS := 55
const SFX_POOL_SIZE := 10

var music_volume: float = DEFAULT_MUSIC_VOL
var sfx_volume: float = DEFAULT_SFX_VOL
var muted: bool = false
var current_music: String = ""

var _music_streams: Dictionary = {}
var _sfx_streams: Dictionary = {}
var _music_players: Array[AudioStreamPlayer] = []
var _active_music_idx: int = 0
var _music_tween: Tween = null

var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_idx: int = 0

var _footstep_player: AudioStreamPlayer
var _engine_player: AudioStreamPlayer
var _heli_player: AudioStreamPlayer
var _siren_player: AudioStreamPlayer
var _wind_player: AudioStreamPlayer

var _is_walking: bool = false
var _in_car: bool = false
var _was_accelerating: bool = false
var _was_braking: bool = false
var _last_accel_ms: int = 0
var _last_brake_ms: int = 0
var _last_hover_ms: int = 0
var _siren_active: bool = false
var _wind_target_vol: float = 0.0
var _music_ducked: bool = false
var _base_music_db: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	_create_players()
	_preload_streams()
	set_music_volume(music_volume)
	set_sfx_volume(sfx_volume)


func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX", "Ambience"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _create_players() -> void:
	for i in range(2):
		var mp := AudioStreamPlayer.new()
		mp.name = "MusicPlayer_%d" % i
		mp.bus = "Music"
		mp.process_mode = Node.PROCESS_MODE_ALWAYS
		mp.volume_db = -80.0
		add_child(mp)
		_music_players.append(mp)

	for i in range(SFX_POOL_SIZE):
		var sp := AudioStreamPlayer.new()
		sp.name = "SfxPlayer_%d" % i
		sp.bus = "SFX"
		sp.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(sp)
		_sfx_pool.append(sp)

	_footstep_player = AudioStreamPlayer.new()
	_footstep_player.name = "FootstepLoop"
	_footstep_player.bus = "SFX"
	_footstep_player.volume_db = -8.0
	add_child(_footstep_player)

	_engine_player = AudioStreamPlayer.new()
	_engine_player.name = "CarEngineLoop"
	_engine_player.bus = "SFX"
	_engine_player.volume_db = -80.0
	add_child(_engine_player)

	_heli_player = AudioStreamPlayer.new()
	_heli_player.name = "HeliRotorLoop"
	_heli_player.bus = "SFX"
	_heli_player.volume_db = -80.0
	add_child(_heli_player)

	_siren_player = AudioStreamPlayer.new()
	_siren_player.name = "SirenLoop"
	_siren_player.bus = "SFX"
	_siren_player.volume_db = -14.0
	add_child(_siren_player)

	_wind_player = AudioStreamPlayer.new()
	_wind_player.name = "WindAmbienceLoop"
	_wind_player.bus = "Ambience"
	_wind_player.volume_db = -80.0
	add_child(_wind_player)


func _force_loop(stream: AudioStream) -> void:
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		var bytes_per_sample := 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
		var ch := 2 if wav.stereo else 1
		var total_frames := int(wav.data.size() / max(1, bytes_per_sample * ch))
		if total_frames > 0:
			wav.loop_end = total_frames
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true


func _preload_streams() -> void:
	# Keep the menu responsive: load its track plus continuous ambience/vehicle
	# loops up front. Other music and one-shot effects load when first requested.
	_load_music_stream("menu")

	for k in SFX_PATHS.keys():
		if k not in ["footsteps_snow", "car_engine_idle", "heli_rotor_loop", "siren_loop", "wind_ambience"]:
			continue
		var path: String = SFX_PATHS[k]
		if ResourceLoader.exists(path):
			var st := load(path) as AudioStream
			if st:
				_force_loop(st)
				_sfx_streams[k] = st

	if _sfx_streams.has("footsteps_snow"):
		_footstep_player.stream = _sfx_streams["footsteps_snow"]
	if _sfx_streams.has("car_engine_idle"):
		_engine_player.stream = _sfx_streams["car_engine_idle"]
	if _sfx_streams.has("heli_rotor_loop"):
		_heli_player.stream = _sfx_streams["heli_rotor_loop"]
	if _sfx_streams.has("siren_loop"):
		_siren_player.stream = _sfx_streams["siren_loop"]
	if _sfx_streams.has("wind_ambience"):
		_wind_player.stream = _sfx_streams["wind_ambience"]


func _load_music_stream(track_name: String) -> AudioStream:
	if _music_streams.has(track_name):
		return _music_streams[track_name] as AudioStream
	var path: String = MUSIC_PATHS.get(track_name, "")
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream:
		_force_loop(stream)
		_music_streams[track_name] = stream
	return stream


func _load_sfx_stream(sfx_name: String) -> AudioStream:
	if _sfx_streams.has(sfx_name):
		return _sfx_streams[sfx_name] as AudioStream
	var path: String = SFX_PATHS.get(sfx_name, "")
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream:
		_sfx_streams[sfx_name] = stream
	return stream


func _linear_to_safe_db(lin: float) -> float:
	if lin <= 0.0005:
		return -80.0
	return linear_to_db(lin)


# --- Music Control ---

func play_music(track_name: String, fade_sec: float = 1.0) -> void:
	var stream := _load_music_stream(track_name)
	if stream == null:
		return
	if current_music == track_name:
		var cur_p := _music_players[_active_music_idx]
		if not cur_p.playing:
			cur_p.play()
		return

	var prev_p := _music_players[_active_music_idx]
	_active_music_idx = 1 - _active_music_idx
	var next_p := _music_players[_active_music_idx]
	current_music = track_name

	next_p.stream = stream
	next_p.volume_db = -80.0
	next_p.play()

	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()

	var target_db := -5.0 if _music_ducked else 0.0
	_base_music_db = target_db
	if fade_sec <= 0.05:
		prev_p.stop()
		next_p.volume_db = target_db
		return

	_music_tween = create_tween().set_parallel(true)
	_music_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_music_tween.tween_property(next_p, "volume_db", target_db, fade_sec)
	if prev_p.playing:
		_music_tween.tween_property(prev_p, "volume_db", -80.0, fade_sec)
		_music_tween.chain().tween_callback(func():
			if prev_p != _music_players[_active_music_idx]:
				prev_p.stop()
		)


func stop_music(fade_sec: float = 0.8) -> void:
	current_music = ""
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween().set_parallel(true)
	_music_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	for mp in _music_players:
		if mp.playing:
			_music_tween.tween_property(mp, "volume_db", -80.0, fade_sec)
	_music_tween.chain().tween_callback(func():
		for mp in _music_players:
			if current_music == "":
				mp.stop()
	)


func set_music_ducked(ducked: bool) -> void:
	_music_ducked = ducked
	var mp := _music_players[_active_music_idx]
	if mp and mp.playing:
		var tw := create_tween()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_property(mp, "volume_db", -6.5 if ducked else 0.0, 0.25)


# --- One-Shot SFX ---

func play_sfx(sfx_name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if muted:
		return
	var stream := _load_sfx_stream(sfx_name)
	if stream == null:
		return
	var p := _sfx_pool[_sfx_pool_idx]
	_sfx_pool_idx = (_sfx_pool_idx + 1) % _sfx_pool.size()
	p.stop()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch, 0.5, 2.0)
	p.play()


func play_ui_hover() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_hover_ms < HOVER_COOLDOWN_MS:
		return
	_last_hover_ms = now
	play_sfx("ui_hover", -9.0, randf_range(0.97, 1.04))


func play_ui_click() -> void:
	play_sfx("ui_click", -4.0, randf_range(0.96, 1.04))


# --- Continuous Looped SFX ---

func set_walking(active: bool, speed_ratio: float = 1.0) -> void:
	if _footstep_player == null or _footstep_player.stream == null:
		return
	_is_walking = active
	if active and not muted:
		_footstep_player.pitch_scale = clampf(0.76 + speed_ratio * 0.58, 0.72, 1.42)
		_footstep_player.volume_db = lerpf(-15.0, -5.5, clampf(speed_ratio, 0.0, 1.0))
		if not _footstep_player.playing:
			_footstep_player.play()
	else:
		if _footstep_player.playing:
			_footstep_player.stop()


func update_vehicle_audio(in_car: bool, speed_norm: float, is_accelerating: bool, is_braking: bool, delta: float = 0.016) -> void:
	var speed := clampf(speed_norm, 0.0, 1.0)
	if in_car and not _in_car:
		_in_car = true
		if _engine_player.stream and not _engine_player.playing:
			_engine_player.play()
	elif not in_car and _in_car:
		_in_car = false
		_was_accelerating = false
		_was_braking = false

	if _in_car and not muted and _engine_player.stream:
		if not _engine_player.playing:
			_engine_player.play()
		var tgt_pitch := ENGINE_PITCH_MIN + speed * (ENGINE_PITCH_MAX - ENGINE_PITCH_MIN)
		var tgt_db := lerpf(-14.0, -3.5, speed)
		var f := clampf(delta * 8.0, 0.0, 1.0)
		_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, tgt_pitch, f)
		_engine_player.volume_db = lerpf(_engine_player.volume_db, tgt_db, f)

		var now_ms := Time.get_ticks_msec()
		if is_accelerating and not _was_accelerating and now_ms - _last_accel_ms >= ACCEL_COOLDOWN_MS:
			_last_accel_ms = now_ms
			play_sfx("car_accelerate", -5.5, 0.92 + speed * 0.28)
		_was_accelerating = is_accelerating

		if is_braking and not _was_braking and speed > 0.14 and now_ms - _last_brake_ms >= BRAKE_COOLDOWN_MS:
			_last_brake_ms = now_ms
			play_sfx("car_brake", lerpf(-10.0, -2.5, speed), randf_range(0.95, 1.05))
		_was_braking = is_braking
	else:
		if _engine_player.playing:
			_engine_player.volume_db = move_toward(_engine_player.volume_db, -80.0, delta * 90.0)
			if _engine_player.volume_db <= -60.0:
				_engine_player.stop()


func update_heli_audio(active: bool, engine_rpm: float, delta: float = 0.016) -> void:
	if _heli_player == null or _heli_player.stream == null:
		return
	var rpm := clampf(engine_rpm, 0.0, 1.0)
	if rpm > 0.04 and not muted:
		if not _heli_player.playing:
			_heli_player.play()
		var base_db := -5.0 if active else -18.0
		var tgt_db := lerpf(-28.0, base_db, rpm)
		var tgt_pitch := lerpf(0.52, 1.26, rpm)
		var f := clampf(delta * 6.0, 0.0, 1.0)
		_heli_player.pitch_scale = lerpf(_heli_player.pitch_scale, tgt_pitch, f)
		_heli_player.volume_db = lerpf(_heli_player.volume_db, tgt_db, f)
	else:
		if _heli_player.playing:
			_heli_player.volume_db = move_toward(_heli_player.volume_db, -80.0, delta * 80.0)
			if _heli_player.volume_db <= -60.0:
				_heli_player.stop()


func set_siren(active: bool) -> void:
	_siren_active = active
	if _siren_player == null or _siren_player.stream == null:
		return
	if active and not muted:
		if not _siren_player.playing:
			_siren_player.play()
	else:
		if _siren_player.playing:
			_siren_player.stop()


func set_wind_intensity(intensity: float) -> void:
	_wind_target_vol = clampf(intensity, 0.0, 1.5)
	if _wind_player == null or _wind_player.stream == null:
		return
	if _wind_target_vol > 0.02 and not muted:
		if not _wind_player.playing:
			_wind_player.play()
		_wind_player.volume_db = lerpf(-26.0, -4.5, clampf(_wind_target_vol / 1.4, 0.0, 1.0))
		_wind_player.pitch_scale = lerpf(0.85, 1.22, clampf(_wind_target_vol / 1.4, 0.0, 1.0))
	else:
		if _wind_player.playing:
			_wind_player.stop()


func stop_gameplay_loops() -> void:
	set_walking(false, 0.0)
	_in_car = false
	_was_accelerating = false
	_was_braking = false
	if _engine_player and _engine_player.playing:
		_engine_player.stop()
	if _heli_player and _heli_player.playing:
		_heli_player.stop()
	set_siren(false)
	set_wind_intensity(0.0)


# --- Volume & Mute Control ---

func set_master_volume(val: float) -> void:
	var v := clampf(val, 0.0, 1.0)
	AudioServer.set_bus_volume_db(0, _linear_to_safe_db(v))


func set_music_volume(val: float) -> void:
	music_volume = clampf(val, 0.0, 1.0)
	var idx := AudioServer.get_bus_index("Music")
	if idx != -1:
		AudioServer.set_bus_volume_db(idx, _linear_to_safe_db(0.0 if muted else music_volume))


func set_sfx_volume(val: float) -> void:
	sfx_volume = clampf(val, 0.0, 1.0)
	var idx := AudioServer.get_bus_index("SFX")
	if idx != -1:
		AudioServer.set_bus_volume_db(idx, _linear_to_safe_db(0.0 if muted else sfx_volume))
	var amb_idx := AudioServer.get_bus_index("Ambience")
	if amb_idx != -1:
		AudioServer.set_bus_volume_db(amb_idx, _linear_to_safe_db(0.0 if muted else sfx_volume * DEFAULT_AMBIENCE_VOL))


func set_muted(is_muted: bool) -> void:
	muted = is_muted
	set_music_volume(music_volume)
	set_sfx_volume(sfx_volume)
	if muted:
		stop_gameplay_loops()
