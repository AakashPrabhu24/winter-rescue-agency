class_name DayNightSystem
extends Node

signal time_updated(time_of_day: float, phase_label: String, clock_text: String, night_factor: float)

# Full 20-minute cycle: 10 minutes Day (0.25 -> 0.75 = 600s) + 10 minutes Night (0.75 -> 0.25 = 600s)
const FULL_CYCLE_SECONDS: float = 1200.0
const SPEED_PRESETS: Array[float] = [1.0, 10.0, 30.0, 60.0, 120.0]
const WEB_STATE_UPDATE_INTERVAL: float = 0.2
const DESKTOP_STATE_UPDATE_INTERVAL: float = 1.0 / 30.0
const WEB_MAX_ACTIVE_NIGHT_LIGHTS: int = 8
const WEB_MAX_NIGHT_LIGHT_DIST_SQ: float = 95.0 * 95.0

const PHASE_JUMPS := {
	"dawn": 0.255,
	"morning": 0.365,
	"noon": 0.500,
	"golden": 0.685,
	"evening": 0.735,
	"night": 0.900,
}
const PHASE_ORDER: Array[String] = ["dawn", "morning", "noon", "golden", "evening", "night"]

# Carefully graded alpine winter keyframes:
# 0.00 = midnight | 0.25 = sunrise (6:00) | 0.50 = noon (12:00) | 0.75 = sunset (18:00)
const KEYFRAMES := [
	{
		"t": 0.000, "zenith": Color(0.024, 0.043, 0.098), "mid": Color(0.055, 0.102, 0.188),
		"horizon": Color(0.098, 0.165, 0.282), "ground": Color(0.045, 0.068, 0.115),
		"sun_col": Color(0.65, 0.76, 1.0), "sun_e": 0.0, "moon_e": 0.42,
		"amb_col": Color(0.24, 0.34, 0.54), "amb_e": 0.28,
		"fog_col": Color(0.08, 0.13, 0.24), "fog_d": 0.00058,
		"cloud_lit": Color(0.32, 0.42, 0.60), "cloud_shd": Color(0.10, 0.15, 0.26),
		"stars": 1.0, "aurora": 0.85, "exposure": 0.96, "glow": 0.52, "night": 1.0,
		"rim_col": Color(0.42, 0.68, 1.0), "rim_str": 0.52,
	},
	{
		"t": 0.195, "zenith": Color(0.040, 0.072, 0.155), "mid": Color(0.105, 0.158, 0.295),
		"horizon": Color(0.235, 0.240, 0.388), "ground": Color(0.08, 0.10, 0.16),
		"sun_col": Color(0.95, 0.62, 0.52), "sun_e": 0.04, "moon_e": 0.26,
		"amb_col": Color(0.30, 0.36, 0.54), "amb_e": 0.30,
		"fog_col": Color(0.18, 0.20, 0.33), "fog_d": 0.00052,
		"cloud_lit": Color(0.55, 0.45, 0.58), "cloud_shd": Color(0.16, 0.20, 0.34),
		"stars": 0.72, "aurora": 0.35, "exposure": 0.94, "glow": 0.42, "night": 0.82,
		"rim_col": Color(0.62, 0.58, 0.88), "rim_str": 0.46,
	},
	{
		"t": 0.250, "zenith": Color(0.115, 0.205, 0.410), "mid": Color(0.455, 0.315, 0.475),
		"horizon": Color(0.955, 0.555, 0.435), "ground": Color(0.28, 0.24, 0.29),
		"sun_col": Color(1.0, 0.64, 0.44), "sun_e": 0.68, "moon_e": 0.05,
		"amb_col": Color(0.76, 0.60, 0.66), "amb_e": 0.42,
		"fog_col": Color(0.78, 0.54, 0.52), "fog_d": 0.00046,
		"cloud_lit": Color(1.0, 0.74, 0.58), "cloud_shd": Color(0.38, 0.30, 0.45),
		"stars": 0.14, "aurora": 0.0, "exposure": 0.93, "glow": 0.38, "night": 0.30,
		"rim_col": Color(1.0, 0.72, 0.52), "rim_str": 0.48,
	},
	{
		"t": 0.315, "zenith": Color(0.165, 0.365, 0.640), "mid": Color(0.435, 0.625, 0.815),
		"horizon": Color(0.960, 0.785, 0.665), "ground": Color(0.42, 0.47, 0.56),
		"sun_col": Color(1.0, 0.86, 0.71), "sun_e": 1.02, "moon_e": 0.0,
		"amb_col": Color(0.78, 0.81, 0.90), "amb_e": 0.48,
		"fog_col": Color(0.84, 0.80, 0.78), "fog_d": 0.00034,
		"cloud_lit": Color(1.0, 0.94, 0.86), "cloud_shd": Color(0.56, 0.62, 0.74),
		"stars": 0.0, "aurora": 0.0, "exposure": 0.90, "glow": 0.24, "night": 0.0,
		"rim_col": Color(1.0, 0.90, 0.76), "rim_str": 0.34,
	},
	{
		"t": 0.400, "zenith": Color(0.135, 0.385, 0.695), "mid": Color(0.395, 0.640, 0.860),
		"horizon": Color(0.785, 0.875, 0.960), "ground": Color(0.48, 0.55, 0.66),
		"sun_col": Color(1.0, 0.95, 0.88), "sun_e": 1.18, "moon_e": 0.0,
		"amb_col": Color(0.76, 0.85, 0.96), "amb_e": 0.50,
		"fog_col": Color(0.74, 0.84, 0.94), "fog_d": 0.00028,
		"cloud_lit": Color(1.0, 0.99, 0.97), "cloud_shd": Color(0.60, 0.70, 0.82),
		"stars": 0.0, "aurora": 0.0, "exposure": 0.88, "glow": 0.18, "night": 0.0,
		"rim_col": Color(0.78, 0.90, 1.0), "rim_str": 0.30,
	},
	{
		"t": 0.500, "zenith": Color(0.110, 0.350, 0.665), "mid": Color(0.365, 0.615, 0.845),
		"horizon": Color(0.805, 0.895, 0.968), "ground": Color(0.50, 0.58, 0.68),
		"sun_col": Color(1.0, 0.97, 0.93), "sun_e": 1.24, "moon_e": 0.0,
		"amb_col": Color(0.78, 0.86, 0.97), "amb_e": 0.52,
		"fog_col": Color(0.76, 0.86, 0.95), "fog_d": 0.00026,
		"cloud_lit": Color(1.0, 1.0, 0.99), "cloud_shd": Color(0.62, 0.72, 0.84),
		"stars": 0.0, "aurora": 0.0, "exposure": 0.88, "glow": 0.16, "night": 0.0,
		"rim_col": Color(0.80, 0.91, 1.0), "rim_str": 0.28,
	},
	{
		"t": 0.625, "zenith": Color(0.140, 0.360, 0.650), "mid": Color(0.415, 0.610, 0.815),
		"horizon": Color(0.905, 0.845, 0.765), "ground": Color(0.45, 0.49, 0.58),
		"sun_col": Color(1.0, 0.91, 0.76), "sun_e": 1.12, "moon_e": 0.0,
		"amb_col": Color(0.80, 0.80, 0.86), "amb_e": 0.48,
		"fog_col": Color(0.84, 0.81, 0.78), "fog_d": 0.00032,
		"cloud_lit": Color(1.0, 0.93, 0.82), "cloud_shd": Color(0.55, 0.61, 0.72),
		"stars": 0.0, "aurora": 0.0, "exposure": 0.89, "glow": 0.24, "night": 0.0,
		"rim_col": Color(1.0, 0.88, 0.68), "rim_str": 0.36,
	},
	{
		"t": 0.690, "zenith": Color(0.175, 0.310, 0.555), "mid": Color(0.685, 0.440, 0.425),
		"horizon": Color(0.990, 0.685, 0.375), "ground": Color(0.36, 0.30, 0.32),
		"sun_col": Color(1.0, 0.67, 0.34), "sun_e": 0.96, "moon_e": 0.0,
		"amb_col": Color(0.85, 0.66, 0.56), "amb_e": 0.46,
		"fog_col": Color(0.92, 0.64, 0.44), "fog_d": 0.00044,
		"cloud_lit": Color(1.0, 0.78, 0.46), "cloud_shd": Color(0.45, 0.35, 0.44),
		"stars": 0.0, "aurora": 0.0, "exposure": 0.92, "glow": 0.36, "night": 0.12,
		"rim_col": Color(1.0, 0.68, 0.34), "rim_str": 0.52,
	},
	{
		"t": 0.735, "zenith": Color(0.105, 0.145, 0.345), "mid": Color(0.585, 0.245, 0.395),
		"horizon": Color(1.000, 0.435, 0.215), "ground": Color(0.24, 0.17, 0.24),
		"sun_col": Color(1.0, 0.44, 0.22), "sun_e": 0.62, "moon_e": 0.06,
		"amb_col": Color(0.84, 0.56, 0.58), "amb_e": 0.48,
		"fog_col": Color(0.76, 0.40, 0.36), "fog_d": 0.00044,
		"cloud_lit": Color(1.0, 0.56, 0.32), "cloud_shd": Color(0.32, 0.21, 0.36),
		"stars": 0.20, "aurora": 0.0, "exposure": 0.98, "glow": 0.44, "night": 0.48,
		"rim_col": Color(1.0, 0.54, 0.30), "rim_str": 0.36,
	},
	{
		"t": 0.780, "zenith": Color(0.055, 0.095, 0.245), "mid": Color(0.255, 0.185, 0.385),
		"horizon": Color(0.685, 0.325, 0.360), "ground": Color(0.13, 0.12, 0.20),
		"sun_col": Color(0.95, 0.40, 0.32), "sun_e": 0.18, "moon_e": 0.20,
		"amb_col": Color(0.38, 0.34, 0.54), "amb_e": 0.32,
		"fog_col": Color(0.28, 0.21, 0.34), "fog_d": 0.00054,
		"cloud_lit": Color(0.72, 0.38, 0.44), "cloud_shd": Color(0.15, 0.14, 0.27),
		"stars": 0.58, "aurora": 0.18, "exposure": 0.96, "glow": 0.50, "night": 0.78,
		"rim_col": Color(0.76, 0.48, 0.78), "rim_str": 0.52,
	},
	{
		"t": 0.840, "zenith": Color(0.030, 0.060, 0.150), "mid": Color(0.092, 0.142, 0.275),
		"horizon": Color(0.155, 0.220, 0.375), "ground": Color(0.06, 0.09, 0.15),
		"sun_col": Color(0.65, 0.76, 1.0), "sun_e": 0.0, "moon_e": 0.36,
		"amb_col": Color(0.26, 0.35, 0.56), "amb_e": 0.29,
		"fog_col": Color(0.11, 0.16, 0.29), "fog_d": 0.00056,
		"cloud_lit": Color(0.38, 0.46, 0.66), "cloud_shd": Color(0.11, 0.16, 0.28),
		"stars": 0.92, "aurora": 0.68, "exposure": 0.96, "glow": 0.52, "night": 0.96,
		"rim_col": Color(0.42, 0.68, 1.0), "rim_str": 0.52,
	},
	{
		"t": 1.000, "zenith": Color(0.024, 0.043, 0.098), "mid": Color(0.055, 0.102, 0.188),
		"horizon": Color(0.098, 0.165, 0.282), "ground": Color(0.045, 0.068, 0.115),
		"sun_col": Color(0.65, 0.76, 1.0), "sun_e": 0.0, "moon_e": 0.42,
		"amb_col": Color(0.24, 0.34, 0.54), "amb_e": 0.28,
		"fog_col": Color(0.08, 0.13, 0.24), "fog_d": 0.00058,
		"cloud_lit": Color(0.32, 0.42, 0.60), "cloud_shd": Color(0.10, 0.15, 0.26),
		"stars": 1.0, "aurora": 0.85, "exposure": 0.96, "glow": 0.52, "night": 1.0,
		"rim_col": Color(0.42, 0.68, 1.0), "rim_str": 0.52,
	},
]

@export_range(0.0, 1.0) var time_of_day: float = 0.705
@export var speed_multiplier: float = 1.0
@export var paused: bool = false
@export var sun_azimuth_deg: float = -38.0
@export var max_fog_density_scale: float = 1.0

var weather_fog_mult: float = 1.0
var weather_night_squall: bool = false
var weather_blizzard: bool = false
var _altitude_y: float = 0.0
var _alt_factor: float = 0.0


func set_altitude(alt_y: float) -> void:
	_altitude_y = alt_y
	var raw_t: float = clampf((alt_y - 45.0) / (180.0 - 45.0), 0.0, 1.0)
	_alt_factor = raw_t * raw_t * (3.0 - 2.0 * raw_t)


func set_weather_modifiers(fog_mult: float, night_squall: bool, blizzard: bool) -> void:
	weather_fog_mult = clampf(fog_mult, 0.5, 2.8)
	weather_night_squall = night_squall
	weather_blizzard = blizzard
	_apply_state(true)


func clear_weather_modifiers() -> void:
	weather_fog_mult = 1.0
	weather_night_squall = false
	weather_blizzard = false
	_apply_state(true)

var _sun_light: DirectionalLight3D
var _moon_light: DirectionalLight3D
var _env: Environment
var _sky_sphere: MeshInstance3D
var _sky_mat: ShaderMaterial
var _night_lights: Array[Dictionary] = []
var _night_emissive_mats: Array[Dictionary] = []
var _rim_materials: Array[ShaderMaterial] = []
var _elapsed: float = 0.0
var _state_update_accum: float = 0.0
var _last_ui_emit_time: float = -1.0
var _speed_idx: int = 0
var _current_night_factor: float = 0.0
var _current_rim_color: Color = Color(0.75, 0.88, 1.0)
var _current_rim_strength: float = 0.4
@export var web_perf_mode: bool = false


func _is_web_perf() -> bool:
	return OS.has_feature("web") or web_perf_mode


func apply_web_perf_mode(enabled: bool = true) -> void:
	web_perf_mode = enabled
	if _sky_mat:
		_sky_mat.set_shader_parameter("simple_web_mode", 1.0 if _is_web_perf() else 0.0)
	_apply_state(true)


func setup(
	world_env: WorldEnvironment,
	sun_light: DirectionalLight3D,
	sky_sphere: MeshInstance3D,
	start_time: float = 0.705,
	start_speed: float = 1.0,
	fog_scale: float = 1.0
) -> void:
	time_of_day = fposmod(start_time, 1.0)
	speed_multiplier = start_speed
	max_fog_density_scale = fog_scale
	_sync_speed_idx()

	_sun_light = sun_light
	if world_env:
		if world_env.environment == null:
			world_env.environment = Environment.new()
		_env = world_env.environment
		_configure_environment()

	if _sun_light:
		_sun_light.shadow_enabled = true
		if OS.has_feature("web"):
			_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			_sun_light.directional_shadow_max_distance = 70.0
		else:
			_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			_sun_light.directional_shadow_split_1 = 0.24
		_sun_light.shadow_normal_bias = 1.4

	# Create cool silver-blue MoonLight sibling for crisp night illumination
	_moon_light = DirectionalLight3D.new()
	_moon_light.name = "MoonLight"
	_moon_light.light_color = Color(0.68, 0.80, 1.0)
	_moon_light.light_energy = 0.0
	_moon_light.shadow_enabled = not OS.has_feature("web")
	_moon_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if OS.has_feature("web") else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_moon_light.directional_shadow_max_distance = 70.0 if OS.has_feature("web") else 140.0
	add_child(_moon_light)

	# Upgrade SkySphere to procedural day/evening/night sky shader and follow camera forever
	_sky_sphere = sky_sphere
	if _sky_sphere:
		var shader := load("res://shaders/day_night_sky.gdshader") as Shader
		if shader:
			_sky_mat = ShaderMaterial.new()
			_sky_mat.shader = shader
			_sky_mat.set_shader_parameter("simple_web_mode", 1.0 if _is_web_perf() else 0.0)
			_sky_sphere.material_override = _sky_mat
			_sky_sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_sky_sphere.extra_cull_margin = 16384.0

	_apply_state(true)


func _configure_environment() -> void:
	var is_web := _is_web_perf()
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_white = 1.25
	_env.fog_enabled = true
	_env.fog_sky_affect = 0.0
	_env.ssao_enabled = false
	_env.ssr_enabled = false
	_env.volumetric_fog_enabled = false
	_env.glow_enabled = not is_web
	_env.glow_intensity = 0.28
	_env.glow_strength = 0.78
	_env.glow_bloom = 0.14
	_env.glow_hdr_threshold = 0.92


func register_night_light(light: Light3D, day_energy: float = 0.0, night_energy: float = 3.5) -> void:
	if light == null:
		return
	var is_web := _is_web_perf()
	if is_web and (light is OmniLight3D or light is SpotLight3D):
		light.shadow_enabled = false
	_night_lights.append({"light": light, "day": day_energy, "night": night_energy})
	if is_web:
		_update_web_night_lights()
	else:
		_update_single_light(_night_lights.back(), _current_night_factor)


func register_emissive_material(mat: StandardMaterial3D, day_energy: float = 0.05, night_energy: float = 2.4) -> void:
	if mat == null:
		return
	mat.emission_enabled = true
	_night_emissive_mats.append({"mat": mat, "day": day_energy, "night": night_energy})
	mat.emission_energy_multiplier = lerpf(day_energy, night_energy, _current_night_factor)


func register_rim_material(mat: ShaderMaterial) -> void:
	if mat == null:
		return
	_rim_materials.append(mat)
	mat.set_shader_parameter("rim_color", _current_rim_color)
	mat.set_shader_parameter("rim_strength", _current_rim_strength)


func _sync_speed_idx() -> void:
	var best_i := 0
	var best_d := 9999.0
	for i in range(SPEED_PRESETS.size()):
		var d := absf(SPEED_PRESETS[i] - speed_multiplier)
		if d < best_d:
			best_d = d
			best_i = i
	_speed_idx = best_i


func _process(delta: float) -> void:
	_elapsed += delta
	if not paused:
		time_of_day = fposmod(time_of_day + (delta * speed_multiplier) / FULL_CYCLE_SECONDS, 1.0)
	# Keep SkySphere centered on the active camera so it can NEVER clip against Camera3D.far!
	if is_instance_valid(_sky_sphere):
		var cam := get_viewport().get_camera_3d()
		if cam:
			_sky_sphere.global_position = cam.global_position
	# Environment, light and material updates are expensive and the cycle changes
	# slowly. Apply at 5 Hz (0.2s) on Web and 30 Hz on desktop while keeping the
	# sky camera-following per frame.
	var update_interval: float = WEB_STATE_UPDATE_INTERVAL if _is_web_perf() else DESKTOP_STATE_UPDATE_INTERVAL
	_state_update_accum += delta
	if _state_update_accum >= update_interval:
		_state_update_accum = fmod(_state_update_accum, update_interval)
		_apply_state(false)


func set_time_of_day(t: float) -> void:
	time_of_day = fposmod(t, 1.0)
	_apply_state(true)


func set_speed_multiplier(mult: float) -> void:
	speed_multiplier = maxf(0.0, mult)
	_sync_speed_idx()
	_emit_ui_signal()


func cycle_speed() -> float:
	_speed_idx = (_speed_idx + 1) % SPEED_PRESETS.size()
	speed_multiplier = SPEED_PRESETS[_speed_idx]
	_emit_ui_signal()
	return speed_multiplier


func jump_to_phase(phase_name: String) -> void:
	var key := phase_name.to_lower().strip_edges()
	if PHASE_JUMPS.has(key):
		set_time_of_day(float(PHASE_JUMPS[key]))


func cycle_phase() -> String:
	var cur := 0
	var best_d := 99.0
	for i in range(PHASE_ORDER.size()):
		var target := float(PHASE_JUMPS[PHASE_ORDER[i]])
		var d := absf(_shortest_wrap_delta(time_of_day, target))
		if d < best_d:
			best_d = d
			cur = i
	var next_name: String = PHASE_ORDER[(cur + 1) % PHASE_ORDER.size()]
	jump_to_phase(next_name)
	return next_name


func get_night_factor() -> float:
	return _current_night_factor


func get_clock_string() -> String:
	var total_minutes := int(floor(fposmod(time_of_day, 1.0) * 1440.0))
	var hh := int(total_minutes / 60) % 24
	var mm := total_minutes % 60
	return "%02d:%02d" % [hh, mm]


func get_phase_label() -> String:
	var t := fposmod(time_of_day, 1.0)
	if t >= 0.215 and t < 0.285:
		return "DAWN"
	elif t >= 0.285 and t < 0.40:
		return "MORNING"
	elif t >= 0.40 and t < 0.635:
		return "DAY"
	elif t >= 0.635 and t < 0.705:
		return "GOLDEN HOUR"
	elif t >= 0.705 and t < 0.77:
		return "EVENING"
	elif t >= 0.77 and t < 0.83:
		return "DUSK"
	return "NIGHT"


func get_phase_accent() -> Color:
	var label := get_phase_label()
	match label:
		"DAWN":
			return Color(0.98, 0.58, 0.48)
		"MORNING":
			return Color(0.55, 0.82, 1.0)
		"DAY":
			return Color(0.45, 0.80, 1.0)
		"GOLDEN HOUR":
			return Color(1.0, 0.72, 0.28)
		"EVENING":
			return Color(1.0, 0.44, 0.24)
		"DUSK":
			return Color(0.76, 0.45, 0.88)
		_:
			return Color(0.48, 0.70, 1.0)


func is_daytime() -> bool:
	return time_of_day >= 0.25 and time_of_day < 0.75


func _shortest_wrap_delta(a: float, b: float) -> float:
	var d := fposmod(b - a + 0.5, 1.0) - 0.5
	return d


func _sample_keyframes(t: float) -> Dictionary:
	var n := KEYFRAMES.size()
	var a: Dictionary = KEYFRAMES[0]
	var b: Dictionary = KEYFRAMES[n - 1]
	for i in range(n - 1):
		var k0: Dictionary = KEYFRAMES[i]
		var k1: Dictionary = KEYFRAMES[i + 1]
		if t >= float(k0["t"]) and t <= float(k1["t"]):
			a = k0
			b = k1
			break
	var span := maxf(0.0001, float(b["t"]) - float(a["t"]))
	var u := clampf((t - float(a["t"])) / span, 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u)  # smoothstep interpolation for silky transitions
	var out := {}
	for key in a.keys():
		if key == "t":
			continue
		var va = a[key]
		var vb = b[key]
		if va is Color:
			out[key] = (va as Color).lerp(vb as Color, u)
		else:
			out[key] = lerpf(float(va), float(vb), u)
	return out


func _apply_state(force_emit: bool) -> void:
	var s := _sample_keyframes(time_of_day)

	# Sun travels from east (t=0.25) overhead (t=0.50) to west/evening (t=0.75)
	var sun_angle := (time_of_day - 0.25) * TAU
	var elev := sin(sun_angle)
	var horiz := cos(sun_angle)
	var az_rad := deg_to_rad(sun_azimuth_deg)
	var sun_dir := Vector3(
		horiz * cos(az_rad),
		elev,
		horiz * sin(az_rad) - 0.22
	).normalized()
	var moon_dir := (-sun_dir + Vector3(0.18, 0.14, 0.10)).normalized()

	# Position directional lights facing inward toward origin
	if _sun_light:
		var clamped_elev_dir := sun_dir
		if clamped_elev_dir.y < 0.04:
			clamped_elev_dir = Vector3(sun_dir.x, 0.04, sun_dir.z).normalized()
		_sun_light.basis = Basis.looking_at(-clamped_elev_dir, Vector3.UP)
		_sun_light.light_color = s["sun_col"]
		_sun_light.light_energy = float(s["sun_e"])
		_sun_light.visible = float(s["sun_e"]) > 0.01

	if _moon_light:
		var m_dir := moon_dir
		if m_dir.y < 0.12:
			m_dir = Vector3(m_dir.x, 0.12, m_dir.z).normalized()
		_moon_light.basis = Basis.looking_at(-m_dir, Vector3.UP)
		_moon_light.light_energy = float(s["moon_e"])
		_moon_light.visible = float(s["moon_e"]) > 0.01

	# Environment lighting, fog, exposure & subtle bloom (modulated by live mission weather)
	if _env:
		var fog_col: Color = s["fog_col"]
		var amb_col: Color = s["amb_col"]
		var amb_e := float(s["amb_e"])
		var sun_scale := 1.0
		if weather_blizzard:
			fog_col = fog_col.lerp(Color(0.72, 0.78, 0.86), 0.35)
		if weather_night_squall:
			fog_col = fog_col.lerp(Color(0.05, 0.08, 0.16), 0.62)
			amb_col = amb_col.lerp(Color(0.16, 0.22, 0.36), 0.65)
			amb_e *= 0.42
			sun_scale = 0.24
		if _sun_light:
			_sun_light.light_energy = float(s["sun_e"]) * sun_scale
		if _alt_factor > 0.01:
			fog_col = fog_col.lerp(Color(0.68, 0.78, 0.90), _alt_factor * 0.42)
			amb_col = amb_col.lerp(Color(0.64, 0.76, 0.94), _alt_factor * 0.30)
		var alt_fog_mult: float = 1.0 + _alt_factor * 1.45
		_env.background_color = (s["mid"] as Color).lerp(Color(0.04, 0.06, 0.12), 0.62 if weather_night_squall else 0.0)
		_env.ambient_light_color = amb_col
		_env.ambient_light_energy = amb_e
		_env.fog_light_color = fog_col
		_env.fog_density = float(s["fog_d"]) * max_fog_density_scale * weather_fog_mult * alt_fog_mult * (1.42 if weather_blizzard else 1.0)
		_env.fog_aerial_perspective = clampf(0.45 + _alt_factor * 0.25 + (0.28 if weather_blizzard else 0.0), 0.0, 0.90)
		_env.fog_sun_scatter = 0.28 if not weather_night_squall else 0.08
		_env.tonemap_mode = Environment.TONE_MAPPER_ACES
		_env.tonemap_exposure = float(s["exposure"]) * (0.88 if weather_night_squall else 1.0)
		if _is_web_perf():
			_env.glow_enabled = false
			_env.ssao_enabled = false
			_env.ssr_enabled = false
			_env.volumetric_fog_enabled = false
		else:
			_env.glow_enabled = true
			_env.glow_normalized = true
			_env.glow_hdr_threshold = 0.92
			_env.glow_intensity = clampf(float(s["glow"]) * 0.82 + (0.14 if weather_blizzard else 0.0), 0.0, 0.78)
			_env.glow_bloom = 0.14
			_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		_env.adjustment_enabled = true
		_env.adjustment_contrast = (1.08 if not weather_blizzard else 0.98) + _alt_factor * 0.04
		_env.adjustment_saturation = (1.08 if not weather_blizzard else 0.78) - _alt_factor * 0.16
		_env.adjustment_brightness = 0.99 if not weather_night_squall else 0.92

	# Sky shader uniforms
	if _sky_mat:
		_sky_mat.set_shader_parameter("simple_web_mode", 1.0 if _is_web_perf() else 0.0)
		_sky_mat.set_shader_parameter("zenith_color", s["zenith"])
		_sky_mat.set_shader_parameter("mid_color", s["mid"])
		_sky_mat.set_shader_parameter("horizon_color", s["horizon"])
		_sky_mat.set_shader_parameter("ground_color", s["ground"])
		_sky_mat.set_shader_parameter("sun_dir", sun_dir)
		_sky_mat.set_shader_parameter("sun_color", s["sun_col"])
		_sky_mat.set_shader_parameter("sun_intensity", clampf(float(s["sun_e"]) * 1.15 + 0.12, 0.0, 2.2))
		_sky_mat.set_shader_parameter("sun_glow", 1.35 if absf(sun_dir.y) < 0.25 else 0.72)
		_sky_mat.set_shader_parameter("moon_dir", moon_dir)
		_sky_mat.set_shader_parameter("moon_intensity", clampf(float(s["moon_e"]) * 2.6, 0.0, 1.5))
		_sky_mat.set_shader_parameter("star_strength", float(s["stars"]))
		_sky_mat.set_shader_parameter("aurora_strength", float(s["aurora"]))
		_sky_mat.set_shader_parameter("cloud_lit_color", s["cloud_lit"])
		_sky_mat.set_shader_parameter("cloud_shadow_color", s["cloud_shd"])
		_sky_mat.set_shader_parameter("time_sec", _elapsed)

	# Sync registered night lamps, glowing windows & shaded AI rim lighting
	_current_night_factor = maxf(float(s["night"]), 0.90 if weather_night_squall else 0.0)
	_current_rim_color = s["rim_col"]
	_current_rim_strength = float(s["rim_str"])

	if _is_web_perf():
		_update_web_night_lights()
	else:
		for i in range(_night_lights.size() - 1, -1, -1):
			var entry: Dictionary = _night_lights[i]
			if not is_instance_valid(entry.get("light")):
				_night_lights.remove_at(i)
				continue
			_update_single_light(entry, _current_night_factor)
	for entry in _night_emissive_mats:
		var mat := entry["mat"] as StandardMaterial3D
		if mat:
			mat.emission_energy_multiplier = lerpf(float(entry["day"]), float(entry["night"]), _current_night_factor)
	for rmat in _rim_materials:
		if rmat:
			rmat.set_shader_parameter("rim_color", _current_rim_color)
			rmat.set_shader_parameter("rim_strength", _current_rim_strength)

	if force_emit or _last_ui_emit_time < 0.0 or (_elapsed - _last_ui_emit_time) >= 0.25:
		_last_ui_emit_time = _elapsed
		_emit_ui_signal()


func _update_web_night_lights() -> void:
	var cam: Camera3D = null
	if is_inside_tree():
		var vp := get_viewport()
		if vp:
			cam = vp.get_camera_3d()
	var has_cam := is_instance_valid(cam)
	var cam_pos := cam.global_position if has_cam else Vector3.ZERO
	var candidates: Array[Dictionary] = []

	for i in range(_night_lights.size() - 1, -1, -1):
		var entry: Dictionary = _night_lights[i]
		var light := entry.get("light") as Light3D
		if not is_instance_valid(light):
			_night_lights.remove_at(i)
			continue
		var e := lerpf(float(entry["day"]), float(entry["night"]), _current_night_factor)
		light.light_energy = e
		if e <= 0.03:
			light.visible = false
			continue
		if not light.is_inside_tree():
			light.visible = false
			continue
		if has_cam:
			var d2 := light.global_position.distance_squared_to(cam_pos)
			if d2 <= WEB_MAX_NIGHT_LIGHT_DIST_SQ:
				candidates.append({"light": light, "d2": d2})
			else:
				light.visible = false
		else:
			candidates.append({"light": light, "d2": 0.0})

	if has_cam and candidates.size() > WEB_MAX_ACTIVE_NIGHT_LIGHTS:
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["d2"]) < float(b["d2"])
		)

	var limit := mini(candidates.size(), WEB_MAX_ACTIVE_NIGHT_LIGHTS)
	for idx in range(candidates.size()):
		var l := candidates[idx]["light"] as Light3D
		l.visible = idx < limit


func _update_single_light(entry: Dictionary, nf: float) -> void:
	var light := entry["light"] as Light3D
	if not is_instance_valid(light):
		return
	var e := lerpf(float(entry["day"]), float(entry["night"]), nf)
	light.light_energy = e
	light.visible = e > 0.03


func _emit_ui_signal() -> void:
	time_updated.emit(time_of_day, get_phase_label(), get_clock_string(), _current_night_factor)
