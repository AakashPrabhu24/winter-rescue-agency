class_name VehicleEntity
extends Node3D

signal telemetry_updated(speed_kmh: float, rpm_pct: float, altitude_m: float, fuel_pct: float, is_active: bool)
signal interaction_prompt_changed(vehicle_name: String, prompt: String, visible: bool)
signal active_state_changed(is_active: bool)

@export var vehicle_display_name: String = "Rescue Vehicle"
@export var enter_prompt: String = "[E] Enter Vehicle"
@export var exit_prompt: String = "[F / E] Exit Vehicle"
@export var chase_spring_length: float = 8.0
@export var mouse_sensitivity: float = 0.0028
@export var max_fuel: float = 100.0
@export var fuel_burn_rate: float = 0.25
@export var seat_local_offset: Vector3 = Vector3(-0.42, 0.72, -0.18)

const CHASE_PITCH_MIN := deg_to_rad(-60.0)
const CHASE_PITCH_MAX := deg_to_rad(75.0)
const COCKPIT_PITCH_MIN := deg_to_rad(-35.0)
const COCKPIT_PITCH_MAX := deg_to_rad(35.0)
const COCKPIT_YAW_MAX := deg_to_rad(75.0)

var is_active: bool = false
var is_transitioning: bool = false
var lights_on: bool = false
var siren_on: bool = false
var use_cockpit_cam: bool = false
var fuel: float = 100.0
var driver_player_id: String = ""
var local_player_id: String = ""

var _player_ref: CharacterBody3D = null
var _player_in_zone: bool = false
var _player_orig_parent: Node = null
var _cam_yaw: float = 0.0
var _cam_pitch: float = -0.22
var _head_yaw: float = 0.0
var _head_pitch: float = 0.0
var _auto_center_timer: float = 0.0
var _siren_phase: float = 0.0
var _cockpit_base_rot: Vector3 = Vector3.ZERO
var _trans_cam: Camera3D = null

var physics_body: Node3D
var interaction_area: Area3D
var exit_marker: Marker3D
var cam_pivot: Node3D
var spring_arm: SpringArm3D
var chase_camera: Camera3D
var cockpit_camera: Camera3D


func setup_shared_rig(body: Node3D) -> void:
	physics_body = body
	fuel = max_fuel
	interaction_area = body.get_node_or_null("InteractionZone") as Area3D
	exit_marker = body.get_node_or_null("ExitMarker") as Marker3D
	cam_pivot = body.get_node_or_null("CameraPivot") as Node3D
	spring_arm = body.get_node_or_null("CameraPivot/SpringArm3D") as SpringArm3D
	chase_camera = body.get_node_or_null("CameraPivot/SpringArm3D/ChaseCamera") as Camera3D
	cockpit_camera = body.get_node_or_null("CockpitCamera") as Camera3D

	if cockpit_camera:
		_cockpit_base_rot = cockpit_camera.rotation

	if spring_arm:
		spring_arm.collision_mask = 1
		spring_arm.spring_length = chase_spring_length
		spring_arm.margin = 0.45
		if body is CollisionObject3D:
			spring_arm.add_excluded_object((body as CollisionObject3D).get_rid())

	if interaction_area:
		interaction_area.collision_layer = 0
		interaction_area.collision_mask = 1 | 4
		interaction_area.body_entered.connect(_on_zone_entered)
		interaction_area.body_exited.connect(_on_zone_exited)

	if chase_camera:
		chase_camera.current = false
		chase_camera.far = 4000.0
	if cockpit_camera:
		cockpit_camera.current = false
		cockpit_camera.far = 4000.0

	_trans_cam = Camera3D.new()
	_trans_cam.name = "EntryTransitionCam"
	_trans_cam.far = 4000.0
	_trans_cam.current = false
	add_child(_trans_cam)


func _on_zone_entered(body: Node) -> void:
	if body is CharacterBody3D and body.name == "Player":
		_player_ref = body as CharacterBody3D
		_player_in_zone = true
		if not is_active and not is_transitioning:
			var p_txt: String = enter_prompt if can_board_multiplayer() else "Vehicle / Seats Occupied"
			interaction_prompt_changed.emit(vehicle_display_name, p_txt, true)


func _on_zone_exited(body: Node) -> void:
	if body == _player_ref and not is_active and not is_transitioning:
		_player_in_zone = false
		interaction_prompt_changed.emit(vehicle_display_name, "", false)


func set_local_player_id(pid: String) -> void:
	local_player_id = pid


func set_remote_driver(pid: String) -> void:
	driver_player_id = pid


func release_player_seat(pid: String) -> void:
	if pid != "" and driver_player_id == pid:
		driver_player_id = ""
	if physics_body and physics_body.has_method("release_player_seat"):
		physics_body.call("release_player_seat", pid)


func can_board_multiplayer() -> bool:
	if physics_body and physics_body.has_method("can_board_multiplayer"):
		return bool(physics_body.call("can_board_multiplayer"))
	if driver_player_id != "" and driver_player_id != local_player_id:
		return false
	return true


func can_enter() -> bool:
	if not (_player_in_zone and not is_active and not is_transitioning and _player_ref != null):
		return false
	return can_board_multiplayer()


func get_active_camera() -> Camera3D:
	if is_transitioning and _trans_cam:
		return _trans_cam
	if not is_active:
		return null
	return cockpit_camera if use_cockpit_cam else chase_camera


func deactivate_cameras() -> void:
	if chase_camera:
		chase_camera.current = false
	if cockpit_camera:
		cockpit_camera.current = false
	if _trans_cam:
		_trans_cam.current = false


func _set_player_head_visible(player: Node, vis: bool) -> void:
	for n in player.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nm := String(mi.name).to_lower()
		if nm.ends_with("_head") or nm == "sphere" or nm == "cylinder":
			mi.visible = vis
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if vis else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


func _play_player_clip(player: Node, want_substr: String) -> void:
	for ap in player.find_children("*", "AnimationPlayer", true, false):
		var anim := ap as AnimationPlayer
		for clip in anim.get_animation_list():
			if want_substr in clip:
				anim.play(clip, 0.2)
				return


func enter_vehicle(player: CharacterBody3D) -> void:
	if is_active or is_transitioning or player == null:
		return
	if not can_board_multiplayer():
		interaction_prompt_changed.emit(vehicle_display_name, "Vehicle / Seats Occupied", true)
		return
	if physics_body and physics_body.has_method("prepare_local_boarding"):
		if not bool(physics_body.call("prepare_local_boarding")):
			interaction_prompt_changed.emit(vehicle_display_name, "Vehicle / Seats Occupied", true)
			return
	if physics_body and not physics_body.has_method("can_board_multiplayer"):
		driver_player_id = local_player_id if local_player_id != "" else "local"
	_player_ref = player
	_player_orig_parent = player.get_parent()
	is_transitioning = true
	use_cockpit_cam = false
	_reset_camera_angles()

	# Snapshot player camera transform for seamless glide into vehicle camera
	var start_cam: Camera3D = player.get_active_camera() if player.has_method("get_active_camera") else null
	var start_cam_xf: Transform3D = start_cam.global_transform if start_cam else player.global_transform.translated(Vector3.UP * 1.6)
	var fp_cam := player.get_node_or_null("CameraPivot/FirstPersonCamera") as Camera3D
	var tp_cam := player.get_node_or_null("CameraPivot/ThirdPersonArm/ThirdPersonCamera") as Camera3D
	if fp_cam: fp_cam.current = false
	if tp_cam: tp_cam.current = false

	# Disable player physics & collider while keeping character VISIBLE during entry animation!
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.set_walking(false, 0.0)
		audio.play_sfx("car_get_in", -3.5, randf_range(0.96, 1.04))
	player.velocity = Vector3.ZERO
	player.visible = true
	player.set_physics_process(false)
	player.set_process_unhandled_input(false)
	var pcol := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if pcol:
		pcol.disabled = true

	# Activate transition camera blending smoothly from player eye -> chase camera
	_trans_cam.global_transform = start_cam_xf
	_trans_cam.current = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	interaction_prompt_changed.emit(vehicle_display_name, "Getting in...", true)

	# Step 1: Move player smoothly to door outside marker
	var door_pos := _compute_safe_exit_position()
	var seat_world := physics_body.to_global(seat_local_offset)
	_play_player_clip(player, "Walk")

	var tw1 := create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw1.tween_property(player, "global_position", door_pos, 0.28)
	var face_yaw := physics_body.global_rotation.y
	tw1.tween_property(player, "rotation:y", face_yaw, 0.28)
	await tw1.finished

	if not is_instance_valid(player) or not is_instance_valid(physics_body):
		is_transitioning = false
		return

	# Step 2: Step/climb smoothly into the driver/pilot seat while blending camera to ChaseCamera
	_play_player_clip(player, "Idle")
	var visual := player.get_node_or_null("VisualPivot") as Node3D
	var target_cam_xf := chase_camera.global_transform if chase_camera else physics_body.global_transform.translated(Vector3(0, 2.8, 7.0))

	var tw2 := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw2.tween_property(player, "global_position", seat_world, 0.42)
	if visual:
		tw2.tween_property(visual, "scale", Vector3(0.86, 0.72, 0.86), 0.42)
	tw2.tween_property(_trans_cam, "global_transform", target_cam_xf, 0.50)
	await tw2.finished

	if not is_instance_valid(player) or not is_instance_valid(physics_body):
		is_transitioning = false
		return

	# Parent seated player cleanly inside the cabin so they stay visible while driving/flying!
	if player.get_parent() != physics_body:
		player.get_parent().remove_child(player)
		physics_body.add_child(player)
	player.position = seat_local_offset
	player.rotation = Vector3.ZERO
	_set_player_head_visible(player, not use_cockpit_cam)

	_trans_cam.current = false
	is_transitioning = false
	is_active = true
	_apply_vehicle_camera()
	interaction_prompt_changed.emit(vehicle_display_name, exit_prompt, true)
	active_state_changed.emit(true)
	_on_entered()


func exit_vehicle() -> void:
	if not is_active or is_transitioning or _player_ref == null:
		return
	is_active = false
	is_transitioning = true
	var player := _player_ref
	var was_rappelling: bool = bool(player.get("rappelling"))
	var start_cam := cockpit_camera if use_cockpit_cam else chase_camera
	var start_cam_xf := start_cam.global_transform if start_cam else physics_body.global_transform.translated(Vector3(0, 2.6, 6.0))
	deactivate_cameras()
	_trans_cam.global_transform = start_cam_xf
	_trans_cam.current = true
	interaction_prompt_changed.emit(vehicle_display_name, "Getting out...", true)
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_sfx("car_get_in", -5.0, randf_range(0.90, 0.98))

	# Unparent back into world scene while animating outward to a raycast-checked safe spot
	var seat_world := player.global_position
	var safe_pos := player.global_position if was_rappelling else _compute_safe_exit_position()
	var restore_parent := _player_orig_parent if is_instance_valid(_player_orig_parent) else physics_body.get_parent()
	if player.get_parent() != restore_parent:
		player.get_parent().remove_child(player)
		restore_parent.add_child(player)
	player.global_position = seat_world
	player.global_rotation = Vector3(0.0, physics_body.global_rotation.y, 0.0)
	_set_player_head_visible(player, true)

	var visual := player.get_node_or_null("VisualPivot") as Node3D
	_play_player_clip(player, "Walk")
	var end_cam_xf := Transform3D(Basis(Vector3.UP, physics_body.global_rotation.y), safe_pos + Vector3.UP * 1.65)

	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if not was_rappelling:
		tw.tween_property(player, "global_position", safe_pos, 0.45)
	if visual:
		tw.tween_property(visual, "scale", Vector3.ONE, 0.38)
	tw.tween_property(_trans_cam, "global_transform", end_cam_xf, 0.45)
	await tw.finished

	if not is_instance_valid(player):
		is_transitioning = false
		return

	if was_rappelling:
		player.set("rappelling", false)
		player.set("rope_length", 0.0)
		var heli_velocity: Variant = physics_body.get("linear_velocity")
		if heli_velocity is Vector3:
			player.velocity = heli_velocity
	else:
		player.velocity = Vector3.ZERO
	player.visible = true
	var pcol := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if pcol:
		pcol.disabled = false
	player.set_physics_process(true)
	player.set_process_unhandled_input(true)
	_play_player_clip(player, "Idle")

	_trans_cam.current = false
	is_transitioning = false
	_reset_camera_angles()
	if player.has_method("restore_camera_state"):
		player.restore_camera_state()
	elif player.has_method("set_third_person"):
		player.set_third_person(false)

	interaction_prompt_changed.emit(vehicle_display_name, enter_prompt if _player_in_zone else "", _player_in_zone)
	if physics_body and not physics_body.has_method("can_board_multiplayer"):
		if driver_player_id == local_player_id or driver_player_id == "local":
			driver_player_id = ""
	active_state_changed.emit(false)
	_on_exited()


func _reset_camera_angles() -> void:
	_cam_yaw = 0.0
	_cam_pitch = -0.20
	_head_yaw = 0.0
	_head_pitch = 0.0
	_auto_center_timer = 0.0
	if cam_pivot:
		cam_pivot.rotation = Vector3(_cam_pitch, _cam_yaw, 0.0)
	if cockpit_camera:
		cockpit_camera.rotation = _cockpit_base_rot


func _compute_safe_exit_position() -> Vector3:
	var target := physics_body.global_position + physics_body.global_transform.basis.x * -2.2 + Vector3.UP * 0.4
	if exit_marker:
		target = exit_marker.global_position
	var space := physics_body.get_world_3d().direct_space_state
	if space:
		var query := PhysicsRayQueryParameters3D.create(target + Vector3.UP * 3.5, target + Vector3.DOWN * 8.0)
		query.collision_mask = 1
		if physics_body is CollisionObject3D:
			query.exclude = [(physics_body as CollisionObject3D).get_rid()]
		var hit := space.intersect_ray(query)
		if hit.has("position"):
			var hp: Vector3 = hit["position"]
			target.y = hp.y + 0.05
	return target


func toggle_camera() -> void:
	use_cockpit_cam = not use_cockpit_cam
	_head_yaw = 0.0
	_head_pitch = 0.0
	if cockpit_camera:
		cockpit_camera.rotation = _cockpit_base_rot
	if is_active and is_instance_valid(_player_ref):
		# Keep seated player visible in ChaseCam, hide head in CockpitCam so it never blocks view!
		_set_player_head_visible(_player_ref, not use_cockpit_cam)
	_apply_vehicle_camera()


func _apply_vehicle_camera() -> void:
	if chase_camera:
		chase_camera.current = is_active and not use_cockpit_cam
	if cockpit_camera:
		cockpit_camera.current = is_active and use_cockpit_cam


func handle_shared_input(event: InputEvent) -> bool:
	if not is_active or is_transitioning:
		return false
	if is_instance_valid(_player_ref) and _player_ref.has_method("is_input_blocked") and bool(_player_ref.call("is_input_blocked")):
		return false
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := mouse_sensitivity
		if has_node("/root/CursorGuard"):
			sens = get_node("/root/CursorGuard").mouse_sensitivity
		if use_cockpit_cam:
			_head_yaw = clampf(_head_yaw - event.relative.x * sens, -COCKPIT_YAW_MAX, COCKPIT_YAW_MAX)
			_head_pitch = clampf(_head_pitch - event.relative.y * sens, COCKPIT_PITCH_MIN, COCKPIT_PITCH_MAX)
			if cockpit_camera:
				cockpit_camera.rotation = _cockpit_base_rot + Vector3(_head_pitch, _head_yaw, 0.0)
		else:
			_cam_yaw -= event.relative.x * sens
			_cam_pitch = clampf(_cam_pitch - event.relative.y * sens, CHASE_PITCH_MIN, CHASE_PITCH_MAX)
			_auto_center_timer = 1.6
		return true
	if event.is_action_pressed("veh_cam_toggle"):
		toggle_camera()
		return true
	if event.is_action_pressed("veh_lights"):
		lights_on = not lights_on
		_on_lights_toggled(lights_on)
		return true
	if event.is_action_pressed("veh_siren"):
		siren_on = not siren_on
		_on_siren_toggled(siren_on)
		return true
	return false


func update_chase_camera(delta: float, forward_speed: float) -> void:
	if not is_active or is_transitioning or cam_pivot == null or use_cockpit_cam:
		return
	if _auto_center_timer > 0.0:
		_auto_center_timer -= delta
	elif absf(forward_speed) > 1.5:
		var f := 1.0 - exp(-2.8 * delta)
		_cam_yaw = lerpf(_cam_yaw, 0.0, f)
		_cam_pitch = lerpf(_cam_pitch, -0.20, 1.0 - exp(-2.0 * delta))
	cam_pivot.rotation = Vector3(_cam_pitch, _cam_yaw, 0.0)
	# Speed-reactive FOV on chase camera (SnowRunner / GTA V feel)
	if chase_camera:
		var target_fov := lerpf(68.0, 84.0, clampf(absf(forward_speed) / 26.0, 0.0, 1.0))
		chase_camera.fov = lerpf(chase_camera.fov, target_fov, 1.0 - exp(-5.0 * delta))
	# Speed-reactive FOV on chase camera (SnowRunner / GTA V feel)
	if chase_camera:
		var target_fov := lerpf(68.0, 84.0, clampf(absf(forward_speed) / 26.0, 0.0, 1.0))
		chase_camera.fov = lerpf(chase_camera.fov, target_fov, 1.0 - exp(-5.0 * delta))


func update_siren_phase(delta: float) -> float:
	if siren_on:
		_siren_phase += delta * 10.5
	return _siren_phase


func emit_telemetry(speed_kmh: float, rpm_pct: float, altitude_m: float) -> void:
	telemetry_updated.emit(speed_kmh, rpm_pct, altitude_m, fuel, is_active)


func _on_entered() -> void:
	pass

func _on_exited() -> void:
	pass

func _on_lights_toggled(_on: bool) -> void:
	pass

func _on_siren_toggled(_on: bool) -> void:
	pass
