class_name RescueAINpc
extends Node3D

## Shaded AI Rescue Crew NPC with patrol waypoints, idle/walk animation clips,
## Burley/rim shading synchronized to DayNightSystem, ground contact shadow,
## and optional shoulder flashlight that fades on at evening/night.

@export var role_name: String = "Rescue Crew"
@export var model_path: String = "res://assets/models/characters/Swat.glb"
@export var waypoints: PackedVector3Array = PackedVector3Array()
@export var walk_speed: float = 1.65
@export var wait_seconds: float = 3.2
@export var has_flashlight: bool = true
@export var accent_color: Color = Color(1.0, 0.45, 0.25)

var _model: Node3D
var _anim: AnimationPlayer
var _rim_mat: ShaderMaterial
var _flashlight: SpotLight3D
var _wp_idx: int = 0
var _wait_timer: float = 0.0
var _walking: bool = false
var _phase_offset: float = 0.0
var _current_clip: String = ""


static func apply_shaded_character_look(root: Node, day_night: DayNightSystem = null) -> ShaderMaterial:
	var is_web := OS.has_feature("web")
	var rim_mat: ShaderMaterial = null
	if not is_web:
		var rim_shader := load("res://shaders/ai_rim_highlight.gdshader") as Shader
		if rim_shader:
			rim_mat = ShaderMaterial.new()
			rim_mat.shader = rim_shader
			rim_mat.set_shader_parameter("rim_color", Color(0.75, 0.88, 1.0))
			rim_mat.set_shader_parameter("rim_power", 2.7)
			rim_mat.set_shader_parameter("rim_strength", 0.42)
			if day_night:
				day_night.register_rim_material(rim_mat)

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	for mi in meshes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if is_web else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if mi.mesh == null:
			continue
		for si in range(mi.mesh.get_surface_count()):
			var base_mat := mi.get_active_material(si)
			if base_mat is StandardMaterial3D:
				var m := (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
				m.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
				m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
				m.roughness = clampf(m.roughness, 0.36, 0.78)
				if rim_mat:
					m.next_pass = rim_mat
				mi.set_surface_override_material(si, m)
	return rim_mat


static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for ch in node.get_children():
		_collect_meshes(ch, out)


func setup(day_night: DayNightSystem = null) -> void:
	_phase_offset = randf() * TAU
	if not ResourceLoader.exists(model_path):
		push_warning("RescueAINpc: missing model " + model_path)
		return
	var packed := load(model_path) as PackedScene
	if packed == null:
		return
	_model = packed.instantiate() as Node3D
	_model.name = "CharacterModel"
	add_child(_model)

	_rim_mat = apply_shaded_character_look(_model, day_night)
	_create_contact_shadow()

	if has_flashlight:
		_flashlight = SpotLight3D.new()
		_flashlight.name = "ShoulderLight"
		_flashlight.position = Vector3(0.18, 1.38, 0.25)
		_flashlight.rotation_degrees = Vector3(-12.0, 180.0, 0.0)
		_flashlight.light_color = Color(1.0, 0.90, 0.74)
		_flashlight.light_energy = 0.0
		_flashlight.spot_range = 14.0
		_flashlight.spot_angle = 32.0
		_flashlight.spot_attenuation = 1.4
		_flashlight.shadow_enabled = false
		add_child(_flashlight)
		if day_night:
			day_night.register_night_light(_flashlight, 0.0, 2.2)

	_anim = _find_animation_player(_model)
	if _anim:
		for clip in _anim.get_animation_list():
			var a := _anim.get_animation(clip)
			if a and ("Idle" in clip or "Walk" in clip or "Run" in clip):
				a.loop_mode = Animation.LOOP_LINEAR
		_play_idle()

	if waypoints.size() > 1:
		_wait_timer = randf_range(0.5, wait_seconds)


func _create_contact_shadow() -> void:
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size * 0.5, size * 0.5)
	for y in range(size):
		for x in range(size):
			var d := Vector2(x, y).distance_to(center) / (size * 0.5)
			var alpha := clampf((1.0 - d) * (1.0 - d) * 0.55, 0.0, 0.55)
			img.set_pixel(x, y, Color(0.02, 0.04, 0.08, alpha))
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.18, 1.18)
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "ContactShadow"
	mi.mesh = quad
	mi.position = Vector3(0.0, 0.025, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for ch in node.get_children():
		var found := _find_animation_player(ch)
		if found:
			return found
	return null


func _play_clip_matching(candidates: Array[String]) -> void:
	if _anim == null:
		return
	var all := _anim.get_animation_list()
	for target in candidates:
		for clip in all:
			if target in clip:
				if _current_clip != clip:
					_current_clip = clip
					_anim.play(clip, 0.28)
				return


func _play_idle() -> void:
	_walking = false
	_play_clip_matching(["Idle_Neutral", "Idle"])


func _play_walk() -> void:
	_walking = true
	_play_clip_matching(["Walk", "Run"])


func _process(delta: float) -> void:
	if waypoints.size() < 2:
		# Subtle alive breathing sway if stationary
		if _model:
			_model.position.y = sin(Time.get_ticks_msec() * 0.002 + _phase_offset) * 0.008
		return

	if _wait_timer > 0.0:
		_wait_timer -= delta
		if _walking:
			_play_idle()
		return

	var target := waypoints[_wp_idx]
	var flat_delta := Vector3(target.x - position.x, 0.0, target.z - position.z)
	var dist := flat_delta.length()
	if dist < 0.22:
		_wp_idx = (_wp_idx + 1) % waypoints.size()
		_wait_timer = wait_seconds
		_play_idle()
		return

	if not _walking:
		_play_walk()
	var dir := flat_delta / dist
	position += dir * minf(dist, walk_speed * delta)
	position.y = lerpf(position.y, target.y, clampf(delta * 5.0, 0.0, 1.0))

	var target_yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 5.5, 0.0, 1.0))
