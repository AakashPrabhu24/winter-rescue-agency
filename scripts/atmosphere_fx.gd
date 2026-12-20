class_name AtmosphereFX
extends Node3D

## Comprehensive GL-Compatibility-safe atmospheric & post-processing overhaul:
##   1. Full-screen cinematic post-processing shader (vignette, frost border,
##      directional golden-hour/night light wash, film grain, impact flash, static glitch)
##   2. 5 layered particle & mist systems following the active camera:
##        - Primary Snowfall (soft radial flakes with turbulent crosswind)
##        - Fast Wind-Driven Powder / Sleet (micro-streaks across the wind axis)
##        - Ground-Hugging Spindrift & Snow Dust (billowing low-altitude smoke/dust sheets)
##        - Sparkling Ambient Ice / Dust Motes (backlit bokeh motes)
##        - Low-Lying Valley Mist Banks (soft feathered drifting fog billboards)
##   3. Avalanche dust plume burst helper synced to MissionManager

var _day_night: DayNightSystem
var _legacy_snow: GPUParticles3D
var _follow_rig: Node3D

var _snow_mid: GPUParticles3D
var _snow_powder: GPUParticles3D
var _spindrift: GPUParticles3D
var _dust_motes: GPUParticles3D

var _snow_mid_mat: StandardMaterial3D
var _snow_powder_mat: StandardMaterial3D
var _spindrift_mat: StandardMaterial3D
var _dust_motes_mat: StandardMaterial3D

var _mist_root: Node3D
var _mist_mats: Array[ShaderMaterial] = []
var _puff_tex: ImageTexture
var _spindrift_grad: Gradient
var _spindrift_grad_tex: GradientTexture1D

var _pp_layer: CanvasLayer
var _pp_rect: ColorRect
var _pp_mat: ShaderMaterial

var _wind_strength: float = 0.7
var _blizzard: bool = false
var _night_squall: bool = false
var _glitch_target: float = 0.0
var _glitch_current: float = 0.0
var _impact_flash: float = 0.0
var _elapsed: float = 0.0
var _altitude_y: float = 0.0
var _alt_factor: float = 0.0
var _alt_external_timer: float = 0.0
var _last_buffet_cam: Camera3D = null
var _last_buffet_offset: Vector3 = Vector3.ZERO
var _inside_hq: bool = false

# Cached state to skip redundant material/shader uniform writes unless changed past epsilon
var _mood_initialized: bool = false
var _last_applied_nf: float = -1.0
var _last_applied_t: float = -1.0
var _last_applied_wind: float = -1.0
var _last_applied_alt_factor: float = -1.0
var _last_applied_blizzard: bool = false
var _last_applied_night_squall: bool = false
var _last_applied_web_perf: bool = false
var _last_pp_flash: float = -1.0
var _last_pp_glitch: float = -1.0

const HQ_INTERIOR_BOUNDS := AABB(Vector3(1.5, 28.5, -79.5), Vector3(27.0, 7.6, 19.0))
const WEB_MAX_SNOW_MID := 36
const WEB_MAX_SNOW_POWDER := 20

@export var web_perf_mode: bool = false


func _is_web_perf() -> bool:
	return OS.has_feature("web") or web_perf_mode


func _is_inside_hq_interior(pos: Vector3) -> bool:
	return HQ_INTERIOR_BOUNDS.has_point(pos)


func _sync_particle_emitting_state() -> void:
	var is_web := _is_web_perf()
	var outdoor_active := not _inside_hq
	if _snow_mid:
		_snow_mid.emitting = outdoor_active
		_snow_mid.visible = outdoor_active
	if _snow_powder:
		_snow_powder.emitting = outdoor_active
		_snow_powder.visible = outdoor_active
	if _spindrift:
		var sp_active := outdoor_active and (not is_web)
		_spindrift.emitting = sp_active
		_spindrift.visible = sp_active
	if _dust_motes:
		var dm_active := outdoor_active and (not is_web)
		_dust_motes.emitting = dm_active
		_dust_motes.visible = dm_active


func apply_web_perf_mode(enabled: bool = true) -> void:
	web_perf_mode = enabled
	if _pp_layer:
		_pp_layer.visible = not enabled
	if _mist_root:
		# Hide ValleyMistBanks cleanly on Web perf mode instead of replacing with
		# untextured StandardMaterial3D (which created sharp-edged white barrier blocks
		# outside HQ & in town and added heavy billboard overdraw).
		_mist_root.visible = not enabled
	if enabled:
		if _snow_mid:
			_snow_mid.amount = mini(_snow_mid.amount, WEB_MAX_SNOW_MID)
		if _snow_powder:
			_snow_powder.amount = mini(_snow_powder.amount, WEB_MAX_SNOW_POWDER)
		if _spindrift:
			_spindrift.amount = 1
			_spindrift.emitting = false
			_spindrift.visible = false
		if _dust_motes:
			_dust_motes.amount = 1
			_dust_motes.emitting = false
			_dust_motes.visible = false
	else:
		if _spindrift:
			_spindrift.amount = 48
		if _dust_motes:
			_dust_motes.amount = 80
	_sync_particle_emitting_state()
	_apply_mood_and_weather(true)


func setup(day_night: DayNightSystem, legacy_snow: GPUParticles3D = null) -> void:
	_day_night = day_night
	_legacy_snow = legacy_snow
	# Disable old single-layer flat snow node so the new 5-layer system takes over cleanly
	if _legacy_snow:
		_legacy_snow.emitting = false
		_legacy_snow.visible = false

	_follow_rig = Node3D.new()
	_follow_rig.name = "CameraFollowFX"
	add_child(_follow_rig)

	_build_snow_layers()
	_build_valley_mist_banks()
	if not _is_web_perf():
		_build_post_process_overlay()
	var cam := get_viewport().get_camera_3d() if is_inside_tree() and get_viewport() else null
	if cam:
		_inside_hq = _is_inside_hq_interior(cam.global_position)
	if _is_web_perf():
		apply_web_perf_mode(true)
	else:
		_sync_particle_emitting_state()
		_apply_mood_and_weather(true)
	print("[AtmosphereFX] Overhaul active — 5 atmospheric layers (web_perf=%s)." % str(_is_web_perf()))


func set_weather(wind: float, blizzard: bool, night_squall: bool, glitch: float = 0.0) -> void:
	_wind_strength = clampf(wind, 0.35, 2.8)
	_blizzard = blizzard
	_night_squall = night_squall
	_glitch_target = clampf(glitch, 0.0, 1.0)
	_apply_mood_and_weather(true)


func clear_weather() -> void:
	_wind_strength = 0.7
	_blizzard = false
	_night_squall = false
	_glitch_target = 0.0
	_apply_mood_and_weather(true)


func set_altitude(alt_y: float) -> void:
	_altitude_y = alt_y
	_alt_external_timer = 1.0
	var raw_t: float = clampf((alt_y - 45.0) / (180.0 - 45.0), 0.0, 1.0)
	_alt_factor = raw_t * raw_t * (3.0 - 2.0 * raw_t)


func trigger_avalanche_dust(world_pos: Vector3) -> void:
	_impact_flash = 0.85
	var puff_tex := load("res://assets/vfx/whitePuff01.png") as Texture2D
	var burst := GPUParticles3D.new()
	burst.position = world_pos + Vector3(0.0, 2.0, 0.0)
	burst.one_shot = true
	burst.explosiveness = 0.65
	burst.amount = 32 if _is_web_perf() else 64
	burst.lifetime = 4.2
	burst.visibility_aabb = AABB(Vector3(-35, -18, -35), Vector3(70, 36, 70))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(12.0, 2.5, 10.0)
	pm.direction = Vector3(0.25, 0.35, 0.85).normalized()
	pm.spread = 48.0
	pm.initial_velocity_min = 4.5
	pm.initial_velocity_max = 11.5
	pm.gravity = Vector3(0.0, -1.6, 0.0)
	pm.damping_min = 0.8
	pm.damping_max = 1.8
	pm.scale_min = 2.8
	pm.scale_max = 6.2
	pm.color = Color(0.92, 0.96, 1.0, 0.62)
	burst.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = puff_tex
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var q := QuadMesh.new()
	q.size = Vector2(2.6, 2.6)
	q.material = mat
	burst.draw_pass_1 = q
	add_child(burst)
	burst.emitting = true
	get_tree().create_timer(6.0).timeout.connect(func():
		if is_instance_valid(burst):
			burst.queue_free()
	)


func _make_soft_circle_tex(size := 64, hardness := 2.2) -> ImageTexture:
	# Pure soft white radial sprite with real transparent alpha (ZERO black boxes!)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size - 1) * 0.5
	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var d := sqrt(dx * dx + dy * dy)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = pow(a, hardness)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


func _make_soft_puff_tex(size := 96) -> ImageTexture:
	# Soft organic cloud/dust puff with smooth radial alpha falloff
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	var half := float(size - 1) * 0.5
	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half) / half
			var dy := (float(y) - half) / half
			var d := sqrt(dx * dx + dy * dy)
			var radial := pow(clampf(1.0 - d, 0.0, 1.0), 1.65)
			var n := clampf(noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.55, 0.15, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, radial * n))
	return ImageTexture.create_from_image(img)


func _build_snow_layers() -> void:
	var is_web := _is_web_perf()
	var flake_tex := _make_soft_circle_tex(48, 2.0)
	_puff_tex = _make_soft_puff_tex(64 if is_web else 96)
	var mote_tex := _make_soft_circle_tex(48, 3.2)

	# 1. Primary Falling Snow (soft velvety flakes with turbulent crosswind drift)
	_snow_mid_mat = _make_particle_mat(flake_tex, Color(0.96, 0.98, 1.0, 0.85), false)
	var pm1 := ParticleProcessMaterial.new()
	pm1.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm1.emission_box_extents = Vector3(42.0, 18.0, 42.0)
	pm1.direction = Vector3(0.24, -1.0, 0.08).normalized()
	pm1.spread = 22.0
	pm1.initial_velocity_min = 3.8
	pm1.initial_velocity_max = 7.2
	pm1.gravity = Vector3(0.45, -1.1, 0.12)
	pm1.turbulence_enabled = true
	pm1.turbulence_noise_strength = 1.65
	pm1.turbulence_noise_scale = 5.5
	pm1.scale_min = 0.12
	pm1.scale_max = 0.28
	pm1.color = Color(0.96, 0.98, 1.0, 0.82)
	var init_mid: int = WEB_MAX_SNOW_MID if is_web else 260
	_snow_mid = _make_particles("SnowMid", init_mid, 4.8, Vector3(0.0, 14.0, 0.0), pm1, Vector2(0.36, 0.36), _snow_mid_mat)

	# 2. Fast Wind-Driven Powder / Sleet (dense shimmering micro-crystals)
	_snow_powder_mat = _make_particle_mat(flake_tex, Color(0.92, 0.96, 1.0, 0.62), true)
	var pm2 := ParticleProcessMaterial.new()
	pm2.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm2.emission_box_extents = Vector3(36.0, 14.0, 36.0)
	pm2.direction = Vector3(0.55, -0.78, 0.22).normalized()
	pm2.spread = 18.0
	pm2.initial_velocity_min = 8.5
	pm2.initial_velocity_max = 15.0
	pm2.gravity = Vector3(1.2, -1.6, 0.4)
	pm2.turbulence_enabled = true
	pm2.turbulence_noise_strength = 2.4
	pm2.turbulence_noise_scale = 7.0
	pm2.scale_min = 0.06
	pm2.scale_max = 0.14
	pm2.color = Color(0.92, 0.96, 1.0, 0.58)
	var init_pow: int = WEB_MAX_SNOW_POWDER if is_web else 320
	_snow_powder = _make_particles("SnowPowder", init_pow, 2.8, Vector3(0.0, 10.0, 0.0), pm2, Vector2(0.24, 0.24), _snow_powder_mat)

	# 3. Ground-Hugging Spindrift & Snow Dust (billowing soft organic haze ribbons; disabled on Web)
	_spindrift_mat = _make_particle_mat(_puff_tex, Color(0.92, 0.95, 1.0, 0.20), false)
	var pm3 := ParticleProcessMaterial.new()
	pm3.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm3.emission_box_extents = Vector3(40.0, 1.8, 40.0)
	pm3.direction = Vector3(0.92, 0.05, 0.35).normalized()
	pm3.spread = 20.0
	pm3.initial_velocity_min = 3.2
	pm3.initial_velocity_max = 7.5
	pm3.gravity = Vector3(0.35, -0.05, 0.12)
	pm3.scale_min = 2.8
	pm3.scale_max = 6.2
	pm3.angle_min = -180.0
	pm3.angle_max = 180.0
	pm3.angular_velocity_min = -8.0
	pm3.angular_velocity_max = 8.0
	_spindrift_grad_tex = _make_fade_ramp(Color(0.94, 0.96, 1.0, 0.22))
	_spindrift_grad = _spindrift_grad_tex.gradient
	pm3.color_ramp = _spindrift_grad_tex
	_spindrift = _make_particles("GroundSpindrift", 1 if is_web else 48, 5.5, Vector3(0.0, -0.6, 0.0), pm3, Vector2(3.6, 1.8), _spindrift_mat)
	if is_web:
		_spindrift.emitting = false
		_spindrift.visible = false

	# 4. Backlit Ambient Dust & Diamond-Dust Ice Motes (gentle sparkling bokeh; disabled on Web)
	_dust_motes_mat = _make_particle_mat(mote_tex, Color(1.0, 0.94, 0.84, 0.50), true)
	var pm4 := ParticleProcessMaterial.new()
	pm4.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm4.emission_box_extents = Vector3(24.0, 9.0, 24.0)
	pm4.direction = Vector3(0.3, 0.12, 0.1).normalized()
	pm4.spread = 180.0
	pm4.initial_velocity_min = 0.25
	pm4.initial_velocity_max = 0.9
	pm4.gravity = Vector3(0.0, 0.05, 0.0)
	pm4.turbulence_enabled = true
	pm4.turbulence_noise_strength = 0.65
	pm4.turbulence_noise_scale = 3.2
	pm4.scale_min = 0.08
	pm4.scale_max = 0.20
	pm4.color_ramp = _make_fade_ramp(Color(1.0, 0.94, 0.84, 0.52))
	_dust_motes = _make_particles("AmbientDustMotes", 1 if is_web else 80, 6.5, Vector3(0.0, 2.2, 0.0), pm4, Vector2(0.30, 0.30), _dust_motes_mat)
	if is_web:
		_dust_motes.emitting = false
		_dust_motes.visible = false

	# Warm up active emitters with a quick pre-process so frame 1 already looks lush
	for p in [_snow_mid, _snow_powder]:
		p.preprocess = 2.8
	if not is_web:
		for p in [_spindrift, _dust_motes]:
			p.preprocess = 2.8


func _make_particle_mat(tex: Texture2D, col: Color, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = col
	m.albedo_texture = tex
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


func _make_fade_ramp(peak_col: Color) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.22, 0.72, 1.0])
	g.colors = PackedColorArray([
		Color(peak_col.r, peak_col.g, peak_col.b, 0.0),
		peak_col,
		Color(peak_col.r, peak_col.g, peak_col.b, peak_col.a * 0.85),
		Color(peak_col.r, peak_col.g, peak_col.b, 0.0),
	])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	return gt


func _make_particles(
	pname: String,
	count: int,
	life: float,
	offset: Vector3,
	pm: ParticleProcessMaterial,
	quad_size: Vector2,
	mat: Material
) -> GPUParticles3D:
	var gp := GPUParticles3D.new()
	gp.name = pname
	gp.position = offset
	gp.amount = count
	gp.lifetime = life
	gp.visibility_aabb = AABB(Vector3(-75, -35, -75), Vector3(150, 60, 150))
	gp.process_material = pm
	var q := QuadMesh.new()
	q.size = quad_size
	q.material = mat
	gp.draw_pass_1 = q
	gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_follow_rig.add_child(gp)
	return gp


func _build_valley_mist_banks() -> void:
	_mist_root = Node3D.new()
	_mist_root.name = "ValleyMistBanks"
	_mist_root.visible = not _is_web_perf()
	add_child(_mist_root)

	var mist_shader := load("res://shaders/valley_mist.gdshader") as Shader
	var puff_tex: ImageTexture = _puff_tex if _puff_tex != null else _make_soft_puff_tex(128)
	if mist_shader == null:
		return

	# Place ultra-soft drifting mist clouds across key scenic basins:
	# HQ ridge edge, Town valley grid, Frozen Lake, East Pass, North Ridge
	var bank_specs := [
		{"pos": Vector3(-18.0, 26.5, -14.0), "sz": Vector2(120, 32)},
		{"pos": Vector3(68.0, 24.0, -52.0), "sz": Vector2(150, 38)},
		{"pos": Vector3(195.0, 14.5, 360.0), "sz": Vector2(210, 42)},
		{"pos": Vector3(385.0, 15.0, 520.0), "sz": Vector2(240, 46)},
		{"pos": Vector3(120.0, 14.0, 610.0), "sz": Vector2(220, 44)},
		{"pos": Vector3(-410.0, 134.0, -720.0), "sz": Vector2(260, 58)},
		{"pos": Vector3(-280.0, 132.0, -580.0), "sz": Vector2(210, 48)},
		{"pos": Vector3(520.0, 92.0, -180.0), "sz": Vector2(260, 54)},
		{"pos": Vector3(790.0, 88.0, -320.0), "sz": Vector2(230, 50)},
		{"pos": Vector3(-190.0, 20.0, 210.0), "sz": Vector2(180, 40)},
		{"pos": Vector3(240.0, 22.0, 165.0), "sz": Vector2(190, 42)},
		{"pos": Vector3(-45.0, 18.0, 440.0), "sz": Vector2(210, 44)},
	]

	for i in range(bank_specs.size()):
		var sp: Dictionary = bank_specs[i]
		var smat := ShaderMaterial.new()
		smat.shader = mist_shader
		smat.set_shader_parameter("mist_tex", puff_tex)
		smat.set_shader_parameter("drift_speed", 0.012 + float(i % 4) * 0.005)
		smat.set_shader_parameter("mist_color", Color(0.86, 0.90, 0.96, 0.22))
		_mist_mats.append(smat)

		var mi := MeshInstance3D.new()
		mi.name = "MistBank_%d" % i
		var qm := QuadMesh.new()
		qm.size = sp["sz"]
		qm.material = smat
		mi.mesh = qm
		mi.position = sp["pos"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mist_root.add_child(mi)


func _build_post_process_overlay() -> void:
	var pp_shader := load("res://shaders/post_process_grade.gdshader") as Shader
	if pp_shader == null:
		return
	_pp_layer = CanvasLayer.new()
	_pp_layer.name = "PostProcessLayer"
	_pp_layer.layer = 2 # Above 3D scene, cleanly below all HUD/menu UI layers!
	add_child(_pp_layer)

	_pp_mat = ShaderMaterial.new()
	_pp_mat.shader = pp_shader

	_pp_rect = ColorRect.new()
	_pp_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pp_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pp_rect.material = _pp_mat
	_pp_layer.add_child(_pp_rect)


func _apply_mood_and_weather(force: bool = false) -> void:
	var nf := _day_night.get_night_factor() if _day_night else 0.2
	var t := _day_night.time_of_day if _day_night else 0.68
	var is_web := _is_web_perf()

	if _mood_initialized and not force:
		if absf(nf - _last_applied_nf) <= 0.01 \
				and absf(t - _last_applied_t) <= 0.005 \
				and absf(_wind_strength - _last_applied_wind) <= 0.01 \
				and absf(_alt_factor - _last_applied_alt_factor) <= 0.01 \
				and _blizzard == _last_applied_blizzard \
				and _night_squall == _last_applied_night_squall \
				and is_web == _last_applied_web_perf:
			return

	_mood_initialized = true
	_last_applied_nf = nf
	_last_applied_t = t
	_last_applied_wind = _wind_strength
	_last_applied_alt_factor = _alt_factor
	_last_applied_blizzard = _blizzard
	_last_applied_night_squall = _night_squall
	_last_applied_web_perf = is_web

	var golden_w := clampf(1.0 - absf(t - 0.695) / 0.09, 0.0, 1.0)
	var dawn_w := clampf(1.0 - absf(t - 0.255) / 0.06, 0.0, 1.0)
	var warm_w := maxf(golden_w, dawn_w)
	var w: float = _wind_strength + _alt_factor * 1.15

	# Scale particle counts & wind velocities cleanly with mission storm level + altitude
	# On Web, strictly cap active CameraFollowFX layers: SnowMid <= 36, SnowPowder <= 20,
	# and GroundSpindrift & AmbientDustMotes disabled.
	if _snow_mid:
		if is_web:
			_snow_mid.amount = mini(maxi(1, int(round(26.0 * (0.75 + w * 0.35) * (1.25 if _blizzard else 1.0)))), WEB_MAX_SNOW_MID)
		else:
			_snow_mid.amount = clampi(int(round(190.0 * (0.75 + w * 0.65) * (1.35 if _blizzard else 1.0))), 160, 640)
		var pm1: ParticleProcessMaterial = _snow_mid.process_material as ParticleProcessMaterial
		if pm1:
			pm1.direction = Vector3(0.24 * w, -1.0, 0.09 * w).normalized()
			pm1.initial_velocity_min = 3.5 + w * 2.4
			pm1.initial_velocity_max = 6.2 + w * 3.8
			pm1.turbulence_noise_strength = 1.4 + w * 1.1

	if _snow_powder:
		if is_web:
			_snow_powder.amount = mini(maxi(1, int(round(14.0 * (0.65 + w * 0.35) * (1.25 if _blizzard else 1.0)))), WEB_MAX_SNOW_POWDER)
		else:
			_snow_powder.amount = clampi(int(round(200.0 * (0.55 + w * 0.85) * (1.45 if _blizzard else 1.0))), 120, 720)
		var pm2: ParticleProcessMaterial = _snow_powder.process_material as ParticleProcessMaterial
		if pm2:
			pm2.direction = Vector3(0.65 * w, -0.72, 0.24 * w).normalized()
			pm2.initial_velocity_min = 8.0 + w * 4.5
			pm2.initial_velocity_max = 14.0 + w * 6.8

	if _spindrift and not is_web:
		_spindrift.amount = clampi(int(round(32.0 * (0.75 + w * 0.65) * (1.5 if _blizzard else 1.0))), 24, 96)
		var pm3: ParticleProcessMaterial = _spindrift.process_material as ParticleProcessMaterial
		if pm3:
			pm3.initial_velocity_min = 2.8 + w * 2.6
			pm3.initial_velocity_max = 6.5 + w * 4.2
			var peak_col := Color(
				lerpf(0.94, 0.36, nf),
				lerpf(0.96, 0.44, nf),
				lerpf(1.0, 0.60, nf),
				clampf(0.18 + (w - 0.5) * 0.09 + (0.14 if _blizzard else 0.0), 0.14, 0.48)
			)
			if _spindrift_grad:
				_spindrift_grad.colors = PackedColorArray([
					Color(peak_col.r, peak_col.g, peak_col.b, 0.0),
					peak_col,
					Color(peak_col.r, peak_col.g, peak_col.b, peak_col.a * 0.85),
					Color(peak_col.r, peak_col.g, peak_col.b, 0.0),
				])
			else:
				pm3.color_ramp = _make_fade_ramp(peak_col)

	# Tint motes & mist seamlessly to golden-hour / dusk / night / blizzard / altitude palette
	if _mist_root and _mist_root.visible and not _mist_mats.is_empty():
		var mist_col: Color = Color(0.84, 0.90, 0.97, 0.20)
		if warm_w > 0.05:
			mist_col = mist_col.lerp(Color(0.98, 0.74, 0.54, 0.25), warm_w * 0.75)
		if nf > 0.05:
			mist_col = mist_col.lerp(Color(0.18, 0.25, 0.42, 0.24), nf * 0.85)
		if _blizzard:
			mist_col = mist_col.lerp(Color(0.82, 0.88, 0.96, 0.38), 0.55)
		if _night_squall:
			mist_col = mist_col.lerp(Color(0.08, 0.12, 0.22, 0.34), 0.65)
		if _alt_factor > 0.01:
			mist_col = mist_col.lerp(Color(0.76, 0.86, 0.98, clampf(mist_col.a + 0.14, 0.0, 0.52)), _alt_factor * 0.55)

		for sm: ShaderMaterial in _mist_mats:
			sm.set_shader_parameter("mist_color", mist_col)

	if _dust_motes_mat and not is_web:
		var mcol: Color = Color(1.0, 0.94, 0.82, 0.46)
		if nf > 0.3:
			mcol = mcol.lerp(Color(0.62, 0.80, 1.0, 0.42), nf)
		if _alt_factor > 0.01:
			mcol = mcol.lerp(Color(0.78, 0.90, 1.0, 0.52), _alt_factor * 0.5)
		_dust_motes_mat.albedo_color = mcol

	# Post-processing shader mood parameters (+ glacial cold grading at high altitude)
	if _pp_mat and _pp_layer and _pp_layer.visible:
		var vig: float = 0.28 + nf * 0.14 + _alt_factor * 0.10 + (0.16 if _blizzard else 0.0) + (0.18 if _night_squall else 0.0)
		var frost: float = clampf(0.06 + (w - 0.6) * 0.22 + _alt_factor * 0.24 + (0.36 if _blizzard else 0.0) + (0.18 if _night_squall else 0.0), 0.04, 0.84)
		var wash_col: Color = Color(0.76, 0.86, 1.0)
		var wash_s: float = 0.03
		if warm_w > 0.05:
			wash_col = Color(1.0, 0.66, 0.34)
			wash_s = 0.03 + warm_w * 0.11
		elif nf > 0.25:
			wash_col = Color(0.28, 0.42, 0.78)
			wash_s = 0.03 + nf * 0.05
		if _alt_factor > 0.01:
			wash_col = wash_col.lerp(Color(0.64, 0.82, 1.0), _alt_factor * 0.65)
			wash_s = maxf(wash_s, 0.03 + _alt_factor * 0.09)
		if _blizzard:
			wash_col = wash_col.lerp(Color(0.84, 0.90, 0.98), 0.65)
			wash_s = maxf(wash_s, 0.10)

		_pp_mat.set_shader_parameter("vignette_strength", clampf(vig, 0.0, 0.68))
		_pp_mat.set_shader_parameter("vignette_color", Color(0.015, 0.025, 0.055) if not _blizzard else Color(0.18, 0.24, 0.32))
		_pp_mat.set_shader_parameter("storm_frost", frost)
		_pp_mat.set_shader_parameter("frost_color", Color(0.86, 0.92, 1.0) if not _night_squall else Color(0.32, 0.46, 0.68))
		_pp_mat.set_shader_parameter("wash_color", wash_col)
		_pp_mat.set_shader_parameter("wash_strength", wash_s)


func _process(delta: float) -> void:
	_elapsed += delta
	# Anchor all camera-following atmospheric particle systems cleanly to active camera
	var cam: Camera3D = get_viewport().get_camera_3d()
	if _last_buffet_cam and is_instance_valid(_last_buffet_cam):
		_last_buffet_cam.h_offset -= _last_buffet_offset.x
		_last_buffet_cam.v_offset -= _last_buffet_offset.y
	_last_buffet_offset = Vector3.ZERO
	_last_buffet_cam = null

	if cam and _follow_rig:
		var cam_pos := cam.global_position
		_follow_rig.global_position = cam_pos
		var inside_now := _is_inside_hq_interior(cam_pos)
		if inside_now != _inside_hq:
			_inside_hq = inside_now
			_sync_particle_emitting_state()

		if _alt_external_timer > 0.0:
			_alt_external_timer -= delta
		else:
			_altitude_y = cam_pos.y
			var raw_t: float = clampf((_altitude_y - 45.0) / (180.0 - 45.0), 0.0, 1.0)
			_alt_factor = raw_t * raw_t * (3.0 - 2.0 * raw_t)

		# Subtle altitude-based camera wind buffeting (zero drift via h_offset/v_offset undo)
		if not _inside_hq and (_alt_factor > 0.04 or _blizzard):
			var gust: float = (_alt_factor * 0.022 + (0.018 if _blizzard else 0.0))
			var ox: float = (sin(_elapsed * 7.3) * 0.6 + sin(_elapsed * 13.7) * 0.4) * gust
			var oy: float = (cos(_elapsed * 6.1) * 0.6 + sin(_elapsed * 11.9) * 0.4) * gust * 0.75
			cam.h_offset += ox
			cam.v_offset += oy
			_last_buffet_offset = Vector3(ox, oy, 0.0)
			_last_buffet_cam = cam

	# Smoothly decay impact flash & animate glitch
	_impact_flash = maxf(0.0, _impact_flash - delta * 0.55)
	_glitch_current = move_toward(_glitch_current, _glitch_target, delta * 2.2)

	# Refresh mood colors ~4x/sec (skips all writes unless mood/weather/altitude changed past epsilon)
	if int(_elapsed * 4.0) != int((_elapsed - delta) * 4.0):
		_apply_mood_and_weather(false)

	if _pp_mat and _pp_layer and _pp_layer.visible:
		_pp_mat.set_shader_parameter("time_sec", _elapsed)
		if absf(_impact_flash - _last_pp_flash) > 0.001:
			_last_pp_flash = _impact_flash
			_pp_mat.set_shader_parameter("impact_flash", _impact_flash)
		if absf(_glitch_current - _last_pp_glitch) > 0.001:
			_last_pp_glitch = _glitch_current
			_pp_mat.set_shader_parameter("glitch_strength", _glitch_current)
	if _mist_root and _mist_root.visible and not _mist_mats.is_empty():
		for sm: ShaderMaterial in _mist_mats:
			sm.set_shader_parameter("time_sec", _elapsed)
