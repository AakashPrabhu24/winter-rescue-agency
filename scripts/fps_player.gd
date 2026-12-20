extends CharacterBody3D

const PlayerAnimatorScript := preload("res://scripts/player_animator.gd")
const WorldNameTagScript := preload("res://scripts/world_name_tag.gd")

@export var walk_speed: float = 5.0
@export var sprint_speed: float = 9.0
@export var crouch_speed: float = 2.8
@export var jump_velocity: float = 4.8
@export var mouse_sensitivity: float = 0.0025

@export var normal_fov: float = 75.0
@export var sprint_fov: float = 90.0
@export var crouch_fov: float = 70.0

@export var ground_acceleration: float = 32.0
@export var ground_deceleration: float = 28.0
@export var air_acceleration: float = 10.0
@export var air_deceleration: float = 2.0
@export var coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.12
@export var fall_gravity_multiplier: float = 1.25

@export var standing_height: float = 1.8
@export var crouch_height: float = 1.42
@export var standing_camera_y: float = 1.66
@export var crouch_camera_y: float = 1.21
@export var camera_forward_offset: float = -0.12

@onready var camera_pivot: Node3D = $CameraPivot
@onready var fp_camera: Camera3D = $CameraPivot/FirstPersonCamera
@onready var third_person_arm: SpringArm3D = $CameraPivot/ThirdPersonArm
@onready var tp_camera: Camera3D = $CameraPivot/ThirdPersonArm/ThirdPersonCamera
@onready var visual_pivot: Node3D = $VisualPivot
@onready var character_model: Node3D = $VisualPivot/CharacterModel
@onready var collision_shape: CollisionShape3D = $CollisionShape3D

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _is_third_person: bool = false
var _is_crouching: bool = false
var _is_sprinting: bool = false
var _stamina: float = 100.0
var _sprint_exhausted: bool = false
var _stamina_bar: ProgressBar

var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _was_jump_down: bool = false
var _was_on_floor: bool = true
var _last_air_vy: float = 0.0
var _landing_dip: float = 0.0

var _current_camera_y: float = 1.66
var _bob_phase: float = 0.0
var _bob_offset: Vector3 = Vector3.ZERO
var _strafe_roll: float = 0.0
var _anim_state_name: String = "idle"
var _mouse_captured: bool = true

var _animator: Node
var _swat_head_mesh: MeshInstance3D
var _fp_arms_hidden: bool = false
var _stand_check_shape: CapsuleShape3D
var _stand_check_query: PhysicsShapeQueryParameters3D
var _name_tag: Node3D = null
var _input_blocked: bool = false

# Multiplayer network sync state
var anim_state: String = "idle"
var in_vehicle: String = ""
var seat_idx: int = 0
var rappelling: bool = false
var rope_length: float = 0.0
var _rappel_anchor: Vector3 = Vector3.ZERO
var _rappel_anchor_velocity: Vector3 = Vector3.ZERO


func _ready() -> void:
	_mouse_captured = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_current_camera_y = standing_camera_y
	camera_pivot.position = Vector3(0.0, standing_camera_y, camera_forward_offset)
	fp_camera.near = 0.05
	fp_camera.fov = normal_fov
	tp_camera.fov = normal_fov

	if collision_shape and collision_shape.shape:
		collision_shape.shape = collision_shape.shape.duplicate()
		var cap := collision_shape.shape as CapsuleShape3D
		if cap:
			cap.height = standing_height
			collision_shape.position.y = standing_height * 0.5

	if third_person_arm:
		# Strictly collide with world/terrain layer (1) only — never clip inside player (4) or vehicles (2)
		third_person_arm.collision_mask = 1
		third_person_arm.add_excluded_object(get_rid())
		third_person_arm.margin = 0.35
		third_person_arm.spring_length = 3.2

	_stand_check_shape = CapsuleShape3D.new()
	_stand_check_shape.radius = 0.36
	_stand_check_shape.height = 0.72
	_stand_check_query = PhysicsShapeQueryParameters3D.new()
	_stand_check_query.shape = _stand_check_shape
	_stand_check_query.collision_mask = collision_mask

	_apply_locked_character_model()
	_configure_character_meshes(character_model)
	_animator = PlayerAnimatorScript.new()
	_animator.name = "PlayerAnimator"
	add_child(_animator)
	_animator.setup(self, character_model)

	_setup_name_tag()

	# Apply initial perspective (first person by default)
	_apply_perspective()
	_build_sprint_hud()


func _apply_locked_character_model() -> void:
	if not has_node("/root/GameState"):
		return
	var gs: Node = get_node("/root/GameState")
	if not gs.has_method("get_locked_model_path"):
		return
	var locked_path: String = String(gs.call("get_locked_model_path"))
	if locked_path == "" or not ResourceLoader.exists(locked_path):
		return
	if is_instance_valid(character_model) and String(character_model.scene_file_path) == locked_path:
		return
	var packed := load(locked_path) as PackedScene
	if not packed:
		return
	if is_instance_valid(character_model):
		visual_pivot.remove_child(character_model)
		character_model.queue_free()
	var new_model := packed.instantiate() as Node3D
	new_model.name = "CharacterModel"
	new_model.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	visual_pivot.add_child(new_model)
	character_model = new_model


func _setup_name_tag() -> void:
	if is_instance_valid(_name_tag):
		_name_tag.queue_free()
	_name_tag = WorldNameTagScript.new() as Node3D
	_name_tag.name = "WorldNameTag"
	_name_tag.position = Vector3(0.0, 2.25, 0.0)
	add_child(_name_tag)
	refresh_name_tag()


func refresh_name_tag() -> void:
	if not is_instance_valid(_name_tag):
		return
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	if gs != null and bool(gs.get("multiplayer_active")):
		var p_name: String = String(gs.get("display_name"))
		var p_role: String = String(gs.get("player_role"))
		if _name_tag.has_method("configure_multiplayer_player"):
			_name_tag.call("configure_multiplayer_player", p_name, p_role)
	else:
		_name_tag.set("is_player_tag", false)
		_name_tag.visible = false
		_name_tag.set_process(false)


func _configure_character_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_inst := node as MeshInstance3D
		if mesh_inst.name.ends_with("_Head") or mesh_inst.name == "Sphere" or mesh_inst.name == "Cylinder":
			_swat_head_mesh = mesh_inst
			mesh_inst.visible = _is_third_person
		elif mesh_inst.name in ["Swat_Body", "Swat_Legs", "Swat_Feet"]:
			mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for child in node.get_children():
		_configure_character_meshes(child)


func _build_sprint_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)

	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	card.offset_left = 20.0
	card.offset_right = 278.0
	card.offset_top = -72.0
	card.offset_bottom = -18.0
	card.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_glass(Color(0.065, 0.08, 0.115, 0.80), Color(0.84, 0.90, 1.0, 0.20), 14, 14, 8)
	)
	canvas.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)

	var lbl := Label.new()
	lbl.text = "Sprint [Shift] · Crouch [Ctrl] · View [V]"
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Color(0.82, 0.86, 0.92))
	vbox.add_child(lbl)

	_stamina_bar = RescueUITheme.make_rounded_progress_bar(Color(0.42, 0.82, 0.98), 7)
	_stamina_bar.min_value = 0.0
	_stamina_bar.max_value = 100.0
	_stamina_bar.value = 100.0
	vbox.add_child(_stamina_bar)


func set_fp_arms_hidden(hidden: bool) -> void:
	_fp_arms_hidden = hidden
	if visual_pivot:
		visual_pivot.visible = _is_third_person or (not _fp_arms_hidden)


func _apply_perspective() -> void:
	fp_camera.current = not _is_third_person
	tp_camera.current = _is_third_person
	visual_pivot.visible = _is_third_person or (not _fp_arms_hidden)
	if _swat_head_mesh:
		_swat_head_mesh.visible = _is_third_person
		_swat_head_mesh.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if _is_third_person
			else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		)
	if _animator:
		_animator.set_first_person(not _is_third_person)
	var parent_n := get_parent()
	if parent_n:
		var ic := parent_n.get_node_or_null("ItemController")
		if ic and ic.has_method("refresh_perspective"):
			ic.call("refresh_perspective", _is_third_person)


func _is_mouse_captured() -> bool:
	if DisplayServer.get_name() == "headless":
		return _mouse_captured
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused or _input_blocked:
		return
	if event is InputEventMouseMotion and _is_mouse_captured():
		var sens := mouse_sensitivity
		if has_node("/root/CursorGuard"):
			sens = get_node("/root/CursorGuard").mouse_sensitivity
		rotate_y(-event.relative.x * sens)
		var min_pitch := deg_to_rad(-60.0) if _is_third_person else deg_to_rad(-80.0)
		var max_pitch := deg_to_rad(75.0) if _is_third_person else deg_to_rad(80.0)
		camera_pivot.rotation.x = clampf(
			camera_pivot.rotation.x - event.relative.y * sens,
			min_pitch,
			max_pitch
		)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("veh_cam_toggle") or event.keycode == KEY_V:
			toggle_perspective()
			get_viewport().set_input_as_handled()


func restore_camera_state() -> void:
	_apply_perspective()


func _physics_process(delta: float) -> void:
	if rappelling:
		_physics_process_rappel(delta)
		return
	var on_floor := is_on_floor()

	if on_floor:
		_coyote_timer = coyote_time
		if not _was_on_floor:
			var impact_speed := maxf(0.0, -_last_air_vy)
			if impact_speed > 1.5:
				_landing_dip = clampf((impact_speed - 1.0) * 0.012, 0.0, 0.08)
				var audio := get_node_or_null("/root/AudioManager")
				if audio: audio.play_sfx("land_snow", lerpf(-13.0, -3.5, clampf((impact_speed - 1.5) / 10.0, 0.0, 1.0)), randf_range(0.92, 1.08))
			_last_air_vy = 0.0
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)
		_last_air_vy = minf(_last_air_vy, velocity.y)
		var grav := _gravity * (fall_gravity_multiplier if velocity.y < 0.0 else 1.0)
		velocity.y -= grav * delta

	var jump_down := false if _input_blocked else Input.is_key_pressed(KEY_SPACE)
	if jump_down and not _was_jump_down:
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)
	_was_jump_down = jump_down

	var wants_crouch := false if _input_blocked else Input.is_key_pressed(KEY_CTRL)
	if wants_crouch:
		_is_crouching = true
	elif _is_crouching and _can_stand_up():
		_is_crouching = false

	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0 and not _is_crouching:
		velocity.y = jump_velocity
		var audio := get_node_or_null("/root/AudioManager")
		if audio: audio.play_sfx("jump", -8.0, randf_range(0.94, 1.08))
		_coyote_timer = 0.0
		_jump_buffer_timer = 0.0
		_landing_dip = 0.0

	var input_dir := Vector2.ZERO
	if not _input_blocked:
		if Input.is_key_pressed(KEY_W):
			input_dir.y -= 1.0
		if Input.is_key_pressed(KEY_S):
			input_dir.y += 1.0
		if Input.is_key_pressed(KEY_A):
			input_dir.x -= 1.0
		if Input.is_key_pressed(KEY_D):
			input_dir.x += 1.0
	input_dir = input_dir.normalized()

	var wants_sprint := (not _input_blocked) and Input.is_key_pressed(KEY_SHIFT) and input_dir.length() > 0.1 and not _is_crouching
	if _sprint_exhausted and _stamina >= 15.0:
		_sprint_exhausted = false
	_is_sprinting = wants_sprint and not _sprint_exhausted and _stamina > 0.0

	if _is_sprinting:
		if on_floor:
			_stamina = maxf(0.0, _stamina - 32.0 * delta)
			if _stamina <= 0.0:
				_sprint_exhausted = true
				_is_sprinting = false
	else:
		_stamina = minf(100.0, _stamina + 20.0 * delta)

	if _stamina_bar:
		_stamina_bar.value = _stamina

	var target_speed := walk_speed
	if _is_crouching:
		target_speed = crouch_speed
	elif _is_sprinting:
		target_speed = sprint_speed

	var direction := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	if direction.length_squared() > 0.0001:
		direction = direction.normalized()

	var horiz_vel := Vector2(velocity.x, velocity.z)
	var target_vel := Vector2(direction.x, direction.z) * target_speed
	if on_floor:
		if input_dir.length() > 0.01:
			horiz_vel = horiz_vel.move_toward(target_vel, ground_acceleration * delta)
		else:
			horiz_vel = horiz_vel.move_toward(Vector2.ZERO, ground_deceleration * delta)
	else:
		if input_dir.length() > 0.01:
			horiz_vel = horiz_vel.move_toward(target_vel, air_acceleration * delta)
		else:
			horiz_vel = horiz_vel.move_toward(Vector2.ZERO, air_deceleration * delta)

	velocity.x = horiz_vel.x
	velocity.z = horiz_vel.y

	move_and_slide()
	var floor_after_move := is_on_floor()
	_was_on_floor = floor_after_move

	# Exponential smoothing for landing dip, capsule height, camera height & FOV
	var smooth_fast := _exp_factor(14.0, delta)
	var smooth_fov := _exp_factor(8.0, delta)

	_landing_dip = lerpf(_landing_dip, 0.0, smooth_fast)
	if _landing_dip < 0.0005:
		_landing_dip = 0.0

	if collision_shape and collision_shape.shape is CapsuleShape3D:
		var cap := collision_shape.shape as CapsuleShape3D
		var target_height := crouch_height if _is_crouching else standing_height
		cap.height = lerpf(cap.height, target_height, smooth_fast)
		collision_shape.position.y = cap.height * 0.5

	var target_cam_y := crouch_camera_y if _is_crouching else standing_camera_y
	_current_camera_y = lerpf(_current_camera_y, target_cam_y, smooth_fast)
	camera_pivot.position = Vector3(0.0, _current_camera_y - _landing_dip, camera_forward_offset)

	var target_fov := normal_fov
	if _is_sprinting:
		target_fov = sprint_fov
	elif _is_crouching:
		target_fov = crouch_fov
	fp_camera.fov = lerpf(fp_camera.fov, target_fov, smooth_fov)
	tp_camera.fov = lerpf(tp_camera.fov, target_fov, smooth_fov)

	# Subtle FP headbob & strafe roll
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.set_walking(floor_after_move and horiz_speed > 0.35, clampf(horiz_speed / maxf(sprint_speed, 0.01), 0.0, 1.0))
	if floor_after_move and horiz_speed > 0.25 and not _is_third_person:
		var speed_ratio := clampf(horiz_speed / maxf(sprint_speed, 0.01), 0.0, 1.0)
		var bob_freq := lerpf(7.5, 13.0, speed_ratio)
		_bob_phase += delta * bob_freq
		var amp_scale := clampf(horiz_speed / maxf(walk_speed, 0.01), 0.0, 1.25)
		var bob_y := sin(_bob_phase * 2.0) * 0.011 * amp_scale
		var bob_x := cos(_bob_phase) * 0.008 * amp_scale
		_bob_offset = _bob_offset.lerp(Vector3(bob_x, bob_y, 0.0), smooth_fast)
	else:
		_bob_offset = _bob_offset.lerp(Vector3.ZERO, _exp_factor(10.0, delta))

	var local_right_vel := Vector3(velocity.x, 0.0, velocity.z).dot(global_transform.basis.x)
	var target_roll := 0.0
	if not _is_third_person:
		target_roll = clampf(-local_right_vel / maxf(sprint_speed, 0.01), -1.0, 1.0) * deg_to_rad(1.1)
	_strafe_roll = lerpf(_strafe_roll, target_roll, _exp_factor(10.0, delta))

	fp_camera.position = _bob_offset
	fp_camera.rotation = Vector3(0.0, 0.0, _strafe_roll)
	visual_pivot.scale = Vector3.ONE

	_update_anim_state_name(floor_after_move, horiz_speed)
	anim_state = _anim_state_name
	if _animator:
		_animator.update_locomotion(
			delta,
			velocity,
			floor_after_move,
			_is_crouching,
			_is_sprinting,
			_landing_dip,
			camera_pivot.rotation.x,
			walk_speed,
			sprint_speed
		)


func set_rappel_tether(anchor: Vector3, length_m: float, anchor_velocity: Vector3) -> void:
	_rappel_anchor = anchor
	rope_length = maxf(0.5, length_m)
	_rappel_anchor_velocity = anchor_velocity


func set_rappel_mode(enabled: bool, anchor: Vector3, length_m: float, inherited_velocity: Vector3) -> void:
	rappelling = enabled
	if enabled:
		_rappel_anchor = anchor
		rope_length = maxf(0.5, length_m)
		_rappel_anchor_velocity = inherited_velocity
		velocity = inherited_velocity
		_is_crouching = false
		visible = true
		set_physics_process(true)
		set_process_unhandled_input(true)
		if collision_shape:
			collision_shape.disabled = false
		fp_camera.current = false
		tp_camera.current = false
	else:
		rope_length = 0.0
		velocity = Vector3.ZERO
		set_physics_process(false)
		set_process_unhandled_input(false)
		if collision_shape:
			collision_shape.disabled = true


func _physics_process_rappel(delta: float) -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio: audio.set_walking(false, 0.0)
	var dt := minf(maxf(delta, 0.0), 0.05)
	if dt <= 0.0:
		return

	# Move tangentially around the anchor while gravity supplies the pendulum swing.
	# The CharacterBody capsule remains collision tested against the world.
	var input_dir := Vector2.ZERO
	if not _input_blocked:
		# W/S reels the helicopter winch. Use A/D to pump lateral swing so the
		# same input is not trying to move the rescuer and shorten the cable.
		input_dir.x = float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
	input_dir = input_dir.normalized()
	var wish := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	wish.y = 0.0
	if wish.length_squared() > 0.0001:
		wish = wish.normalized()
		velocity += wish * 7.5 * dt

	velocity.y -= _gravity * dt
	move_and_slide()

	# Rope is attached to the rescue harness above the capsule origin.
	var harness_offset := Vector3.UP * 1.18
	var harness_pos := global_position + harness_offset
	var from_anchor := harness_pos - _rappel_anchor
	var dist := from_anchor.length()
	if dist > rope_length and dist > 0.0001:
		var rope_axis := from_anchor / dist
		var constrained_pos: Vector3 = _rappel_anchor + rope_axis * rope_length - harness_offset
		var correction: Vector3 = constrained_pos - global_position
		# Resolve rope tension through CharacterBody collision instead of snapping
		# through walls, floors, or the helicopter cabin.
		if correction.length_squared() > 0.000001:
			move_and_collide(correction)
		var rel_velocity := velocity - _rappel_anchor_velocity
		var outward_speed := rel_velocity.dot(rope_axis)
		if outward_speed > 0.0:
			velocity -= rope_axis * outward_speed
		velocity = _rappel_anchor_velocity + (velocity - _rappel_anchor_velocity) * 0.985

	var on_floor := is_on_floor()
	var speed := Vector2(velocity.x, velocity.z).length()
	_update_anim_state_name(on_floor, speed)
	anim_state = _anim_state_name
	if _animator:
		_animator.update_locomotion(dt, velocity, on_floor, false, false, 0.0, camera_pivot.rotation.x, walk_speed, sprint_speed)


func _can_stand_up() -> bool:
	var world := get_world_3d()
	if not world:
		return true
	var space_state := world.direct_space_state
	if not space_state:
		return true
	_stand_check_query.exclude = [get_rid()]
	_stand_check_query.collision_mask = collision_mask
	_stand_check_query.transform = global_transform.translated_local(Vector3(0.0, 1.44, 0.0))
	var hits := space_state.intersect_shape(_stand_check_query, 1)
	return hits.is_empty()


func _update_anim_state_name(on_floor: bool, horiz_speed: float) -> void:
	if not on_floor:
		_anim_state_name = "jump" if velocity.y > 0.2 else "fall"
	elif _is_crouching:
		_anim_state_name = "crouch_move" if horiz_speed > 0.25 else "crouch_idle"
	elif horiz_speed <= 0.25:
		_anim_state_name = "idle"
	else:
		var horiz_vec := Vector3(velocity.x, 0.0, velocity.z)
		var local_x := horiz_vec.dot(global_transform.basis.x)
		var local_fwd := -horiz_vec.dot(global_transform.basis.z)
		if local_fwd < -0.25 and absf(local_fwd) >= absf(local_x):
			_anim_state_name = "run_back"
		elif absf(local_x) > absf(local_fwd) * 1.15:
			_anim_state_name = "run_left" if local_x < 0.0 else "run_right"
		else:
			_anim_state_name = "run" if _is_sprinting else "walk"


func _exp_factor(rate: float, delta: float) -> float:
	return 1.0 - exp(-rate * minf(maxf(delta, 0.0), 0.05))


# --- Public Query / Testability API ---

func toggle_perspective() -> void:
	set_third_person(not _is_third_person)


func set_third_person(enabled: bool) -> void:
	_is_third_person = enabled
	_apply_perspective()


func is_third_person() -> bool:
	return _is_third_person


func is_crouching() -> bool:
	return _is_crouching


func is_sprinting() -> bool:
	return _is_sprinting


func get_stamina() -> float:
	return _stamina


func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func get_active_camera() -> Camera3D:
	return tp_camera if _is_third_person else fp_camera


func get_animation_state_name() -> String:
	return _anim_state_name


func get_animation_blend_position() -> Vector2:
	if _animator:
		return _animator.get_blend_position()
	return Vector2.ZERO


func get_animator() -> Node:
	return _animator


func set_input_blocked(blocked: bool) -> void:
	_input_blocked = blocked
	if blocked:
		_mouse_captured = false


func is_input_blocked() -> bool:
	return _input_blocked


func get_equipped_item_id() -> String:
	var ic: Node = get_node_or_null("ItemController")
	if ic == null and get_parent() != null:
		ic = get_parent().get_node_or_null("ItemController")
	if ic:
		if ic.has_method("get_active_item_id"):
			return String(ic.call("get_active_item_id"))
		if ic.has_method("get_equipped_item_id"):
			return String(ic.call("get_equipped_item_id"))
	return ""


func set_network_vehicle_state(veh_name: String, p_seat: int = 0, p_rappelling: bool = false, p_rope_len: float = 0.0) -> void:
	in_vehicle = veh_name
	seat_idx = p_seat
	rappelling = p_rappelling
	rope_length = p_rope_len


func get_anim_network_state() -> Dictionary:
	return {
		"pos": global_position,
		"yaw": rotation.y,
		"pitch": camera_pivot.rotation.x if camera_pivot else 0.0,
		"anim_state": _anim_state_name,
		"blend": get_animation_blend_position(),
		"equipped_item": get_equipped_item_id(),
		"in_vehicle": in_vehicle,
		"seat_idx": seat_idx,
		"rappelling": rappelling,
		"rope_length": rope_length,
	}
