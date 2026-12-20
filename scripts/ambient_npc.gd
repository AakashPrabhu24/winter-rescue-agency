class_name AmbientNPC
extends Node3D

## Lightweight ambient pedestrian / indoor NPC with distance-based AI & animation
## throttling and simple player avoidance. (No car-boarding logic — traffic runs
## independently on physics-based VehicleBody3D loops.)

enum Mode { IDLE_SOCIAL, PATROL }

@export var model_path: String = "res://assets/models/characters/Casual Character.glb"
@export var walk_speed: float = 1.55
@export var pause_seconds: float = 1.8
@export var mode: Mode = Mode.IDLE_SOCIAL
@export var waypoints: PackedVector3Array = PackedVector3Array()
@export var role_label: String = "Civilian"

var player_ref: Node3D = null

var _model: Node3D
var _anim: AnimationPlayer
var _current_clip: String = ""
var _wp_idx: int = 0
var _wait_timer: float = 0.0
var _throttle_accum: float = 0.0
var _phase: float = 0.0
var _is_walking: bool = false
var _ground_ray_timer: float = 0.0


func setup(p_player: Node3D = null, add_shadow := true) -> void:
	player_ref = p_player
	_phase = randf() * TAU

	if not ResourceLoader.exists(model_path):
		push_warning("AmbientNPC: missing model " + model_path)
		return
	var packed := load(model_path) as PackedScene
	if packed == null:
		return
	_model = packed.instantiate() as Node3D
	_model.name = "Model"
	add_child(_model)

	var is_web: bool = OS.has_feature("web")
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(_model, meshes)
	for mi in meshes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (add_shadow and not is_web) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 95.0 if is_web else 155.0

	_anim = _find_anim_player(_model)
	if _anim:
		for clip in _anim.get_animation_list():
			var a := _anim.get_animation(clip)
			if a and ("Idle" in clip or "Walk" in clip or "Run" in clip):
				a.loop_mode = Animation.LOOP_LINEAR
		_play_idle()

	if add_shadow:
		_add_contact_shadow()


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for ch in node.get_children():
		_collect_meshes(ch, out)


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for ch in node.get_children():
		var f := _find_anim_player(ch)
		if f:
			return f
	return null


func _add_contact_shadow() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2(0.95, 0.95)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.02, 0.03, 0.06, 0.34)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.position = Vector3(0.0, 0.03, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 65.0
	add_child(mi)


func _play_clip(candidates: Array[String]) -> void:
	if _anim == null:
		return
	var all := _anim.get_animation_list()
	for want in candidates:
		for clip in all:
			if want in clip:
				if _current_clip != clip:
					_current_clip = clip
					_anim.play(clip, 0.25)
				return


func _play_idle() -> void:
	_is_walking = false
	_play_clip(["Idle_Neutral", "Idle"])


func _play_walk() -> void:
	_is_walking = true
	_play_clip(["Walk", "Run"])


func _process(delta: float) -> void:
	var is_web := OS.has_feature("web")
	var dist := 0.0
	if is_instance_valid(player_ref):
		dist = global_position.distance_to(player_ref.global_position)
	var cull_dist := float(get_meta("cull_dist_override", 35.0 if is_web else 110.0))
	var offscreen := false
	var cam := get_viewport().get_camera_3d()
	if cam and dist > 18.0 and not cam.is_position_in_frustum(global_position + Vector3.UP * 1.0):
		offscreen = true
	if dist > cull_dist or offscreen:
		if _anim and _anim.is_playing():
			_anim.pause()
		if is_physics_processing():
			set_physics_process(false)
		return
	elif not is_web and dist > minf(68.0, cull_dist * 0.72):
		_throttle_accum += delta
		if _throttle_accum < 0.14:
			return
		delta = _throttle_accum
		_throttle_accum = 0.0
		if _anim and _anim.is_playing():
			_anim.pause()
	else:
		if _anim and not _anim.is_playing() and _current_clip != "":
			_anim.play()
		if not is_physics_processing():
			set_physics_process(true)

	match mode:
		Mode.IDLE_SOCIAL:
			if _model:
				_model.position.y = sin(Time.get_ticks_msec() * 0.002 + _phase) * 0.006
			rotation.y += sin(Time.get_ticks_msec() * 0.0005 + _phase) * 0.05 * delta

		Mode.PATROL:
			if waypoints.size() < 2:
				mode = Mode.IDLE_SOCIAL
				return
			if _wait_timer > 0.0:
				_wait_timer -= delta
				if _is_walking:
					_play_idle()
				return
			if _move_toward_point(waypoints[_wp_idx], delta):
				_wp_idx = (_wp_idx + 1) % waypoints.size()
				_wait_timer = pause_seconds
				_play_idle()


func _move_toward_point(target: Vector3, delta: float) -> bool:
	var diff := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	var d := diff.length()
	if d < 0.35:
		return true

	if not _is_walking:
		_play_walk()
	var dir := diff / d

	if is_instance_valid(player_ref):
		var to_me := Vector3(global_position.x - player_ref.global_position.x, 0.0, global_position.z - player_ref.global_position.z)
		var pd := to_me.length()
		if pd > 0.01 and pd < 2.6:
			dir = (dir + (to_me / pd) * 1.15).normalized()

	global_position += dir * minf(d, walk_speed * delta)
	global_position.y = lerpf(global_position.y, target.y, clampf(delta * 5.0, 0.0, 1.0))

	_ground_ray_timer += delta
	if _ground_ray_timer > 0.25 and is_instance_valid(player_ref) and global_position.distance_to(player_ref.global_position) < 60.0:
		_ground_ray_timer = 0.0
		var space := get_world_3d().direct_space_state
		if space:
			var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 2.2, global_position + Vector3.DOWN * 3.5)
			q.collision_mask = 1
			var hit := space.intersect_ray(q)
			if hit.has("position"):
				global_position.y = (hit["position"] as Vector3).y + 0.02

	var yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 6.0, 0.0, 1.0))
	return false
