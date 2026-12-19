extends RefCounted

const FPS_PLAYER_SCENE := preload("res://scenes/fps_player.tscn")
const TUTORIAL_ROOM_SCENE := preload("res://scenes/tutorial_room.tscn")
const MAIN_SCENE := preload("res://scenes/main.tscn")

const TEST_KEYS := [
	KEY_W,
	KEY_A,
	KEY_S,
	KEY_D,
	KEY_SHIFT,
	KEY_CTRL,
	KEY_SPACE,
	KEY_V,
	KEY_ESCAPE,
	KEY_1,
	KEY_2,
	KEY_3,
]

var _tree: SceneTree
var _passed: int = 0
var _failed: int = 0
var _current_test: String = ""
var _current_failed: bool = false


func run_all(tree: SceneTree) -> Dictionary:
	_tree = tree
	_passed = 0
	_failed = 0

	var tests: Array[String] = [
		"test_scene_and_script_integrity",
		"test_r1_smooth_accel_decel_and_walk",
		"test_r1_sprint_stamina_and_fov",
		"test_r1_crouch_and_ceiling_clearance",
		"test_r1_jump_and_landing",
		"test_r1_mouse_look_yaw_and_pitch",
		"test_r2_animation_loop_modes_and_blendspace",
		"test_r2_skeleton_motion_and_posture_modifiers",
		"test_r3_perspective_toggle_head_shadow_and_spring_arm",
		"test_r3_fp_hands_visible_neutral_pitch_and_body_clearance",
		"test_r3_fp_downward_pitch_lower_body_frustum",
	]

	for test_name in tests:
		_current_test = test_name
		_current_failed = false
		print("[RUN ] %s" % test_name)
		await call(test_name)
		await _release_all_keys()
		if _current_failed:
			_failed += 1
			print("[FAIL] %s" % test_name)
		else:
			_passed += 1
			print("[PASS] %s" % test_name)

	_tree = null
	return {"passed": _passed, "failed": _failed}


# ---------------------------------------------------------------------------
# Assertions
# ---------------------------------------------------------------------------

func _fail(message: String) -> void:
	_current_failed = true
	printerr("  ASSERTION FAILED (%s): %s" % [_current_test, message])


func _assert_true(cond: bool, message: String) -> bool:
	if not cond:
		_fail(message)
		return false
	return true


func _assert_false(cond: bool, message: String) -> bool:
	if cond:
		_fail(message)
		return false
	return true


func _assert_approx(actual: float, expected: float, tolerance: float, label: String) -> bool:
	if absf(actual - expected) > tolerance:
		_fail("%s: expected %.4f +/- %.4f, got %.4f" % [label, expected, tolerance, actual])
		return false
	return true


func _assert_gt(actual: float, threshold: float, label: String) -> bool:
	if not (actual > threshold):
		_fail("%s: expected > %.4f, got %.4f" % [label, threshold, actual])
		return false
	return true


func _assert_lt(actual: float, threshold: float, label: String) -> bool:
	if not (actual < threshold):
		_fail("%s: expected < %.4f, got %.4f" % [label, threshold, actual])
		return false
	return true


# ---------------------------------------------------------------------------
# Scene / Arena Helpers
# ---------------------------------------------------------------------------

func _create_arena(with_low_ceiling: bool = false) -> Dictionary:
	var root := Node3D.new()
	root.name = "TestArena"

	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.15, 0.18, 0.22)
	env.environment = environment
	root.add_child(env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	root.add_child(light)

	var floor_body := StaticBody3D.new()
	floor_body.name = "FloorBody"
	var floor_col := CollisionShape3D.new()
	floor_col.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_col)
	root.add_child(floor_body)

	var ceiling_body: StaticBody3D = null
	if with_low_ceiling:
		ceiling_body = StaticBody3D.new()
		ceiling_body.name = "LowCeiling"
		# Bottom face at Y = 1.55: crouched capsule (1.42m) fits; standing (1.80m) is blocked.
		ceiling_body.position = Vector3(0.0, 1.65, 0.0)
		var ceil_col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(3.0, 0.2, 3.0)
		ceil_col.shape = box
		ceiling_body.add_child(ceil_col)
		root.add_child(ceiling_body)

	var player: CharacterBody3D = FPS_PLAYER_SCENE.instantiate()
	player.position = Vector3(0.0, 0.05, 0.0)
	root.add_child(player)

	_tree.root.add_child(root)
	return {
		"root": root,
		"player": player,
		"ceiling": ceiling_body,
	}


func _cleanup_node(node: Node) -> void:
	if is_instance_valid(node):
		if node.get_parent():
			node.get_parent().remove_child(node)
		node.queue_free()
	await _tree.process_frame
	await _tree.process_frame
	await _tree.process_frame


func _step_physics(count: int) -> void:
	for _i in range(count):
		await _tree.physics_frame


func _step_frames(count: int) -> void:
	for _i in range(count):
		await _tree.process_frame
		await _tree.physics_frame


# ---------------------------------------------------------------------------
# Input Helpers
# ---------------------------------------------------------------------------

func _send_key(keycode: Key, pressed: bool, echo: bool = false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	ev.echo = echo
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _send_mouse_motion(rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _release_all_keys() -> void:
	for key in TEST_KEYS:
		if Input.is_key_pressed(key):
			_send_key(key, false, false)
	Input.flush_buffered_events()
	await _tree.process_frame


# ---------------------------------------------------------------------------
# Node & Bone Inspection Helpers
# ---------------------------------------------------------------------------

func _find_by_class(node: Node, target_class: String) -> Node:
	if node.get_class() == target_class or node.is_class(target_class):
		return node
	for child in node.get_children():
		var found := _find_by_class(child, target_class)
		if found:
			return found
	return null


func _find_by_name(node: Node, target_name: String) -> Node:
	if node.name == target_name:
		return node
	for child in node.get_children():
		var found := _find_by_name(child, target_name)
		if found:
			return found
	return null


func _get_bone_world_pos(skeleton: Skeleton3D, bone_name: String) -> Vector3:
	var idx := skeleton.find_bone(bone_name)
	_assert_true(idx >= 0, "Skeleton3D missing bone '%s'" % bone_name)
	if idx < 0:
		return Vector3.ZERO
	return skeleton.to_global(skeleton.get_bone_global_pose(idx).origin)


func _get_bone_local_rot(skeleton: Skeleton3D, bone_name: String) -> Quaternion:
	var idx := skeleton.find_bone(bone_name)
	if idx < 0:
		return Quaternion.IDENTITY
	return skeleton.get_bone_pose_rotation(idx)


func _get_capsule_height(player: Node) -> float:
	var col := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col and col.shape is CapsuleShape3D:
		return (col.shape as CapsuleShape3D).height
	return -1.0


# ---------------------------------------------------------------------------
# Acceptance Tests (SPEC.md §4 Milestone 2)
# ---------------------------------------------------------------------------

func test_scene_and_script_integrity() -> void:
	# 1. Main menu scene
	var main_inst: Node = MAIN_SCENE.instantiate()
	_assert_true(main_inst != null, "main.tscn failed to instantiate")
	_tree.root.add_child(main_inst)
	await _step_frames(4)
	_assert_true(main_inst.get_node_or_null("MenuUI/MenuManager") != null, "main.tscn missing MenuUI/MenuManager")
	await _cleanup_node(main_inst)

	# 2. Tutorial room scene + player floor settle + role hotkeys not swallowed
	var tut_inst: Node = TUTORIAL_ROOM_SCENE.instantiate()
	_assert_true(tut_inst != null, "tutorial_room.tscn failed to instantiate")
	_tree.root.add_child(tut_inst)
	await _step_physics(25)

	var tut_player := _find_by_class(tut_inst, "CharacterBody3D") as CharacterBody3D
	_assert_true(tut_player != null, "tutorial_room.tscn did not spawn a CharacterBody3D player")
	if tut_player:
		_assert_true(tut_player.is_on_floor(), "tutorial_room player did not land on floor after 25 physics frames")
		_assert_approx(tut_player.position.y, 0.0, 0.15, "tutorial_room player resting Y")

	_send_key(KEY_2, true, false)
	await _tree.process_frame
	_send_key(KEY_2, false, false)
	await _tree.process_frame
	_assert_true(tut_inst.get("selected_role") == "Police", "tutorial_room KEY_2 role select failed (fps_player may be swallowing input)")
	_assert_true(tut_inst.get("can_handle_all_weaponry") == true, "tutorial_room KEY_2 weaponry flag not set")
	await _cleanup_node(tut_inst)

	# 3. Standalone fps_player.tscn node hierarchy & public API
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	await _step_frames(12)

	var required_paths := [
		"CollisionShape3D",
		"VisualPivot",
		"VisualPivot/CharacterModel",
		"CameraPivot",
		"CameraPivot/FirstPersonCamera",
		"CameraPivot/ThirdPersonArm",
		"CameraPivot/ThirdPersonArm/ThirdPersonCamera",
	]
	for path in required_paths:
		_assert_true(player.get_node_or_null(path) != null, "fps_player.tscn missing required node '%s'" % path)

	var required_methods := [
		"toggle_perspective",
		"set_third_person",
		"is_third_person",
		"is_crouching",
		"is_sprinting",
		"get_stamina",
		"get_horizontal_speed",
		"get_active_camera",
		"get_animation_state_name",
		"get_animation_blend_position",
	]
	for m in required_methods:
		_assert_true(player.has_method(m), "fps_player.gd missing public method '%s'" % m)

	_assert_approx(float(player.get("walk_speed")), 5.0, 0.01, "walk_speed export")
	_assert_approx(float(player.get("sprint_speed")), 9.0, 0.01, "sprint_speed export")
	_assert_approx(float(player.get("crouch_speed")), 2.8, 0.01, "crouch_speed export")
	_assert_approx(float(player.get("jump_velocity")), 4.8, 0.01, "jump_velocity export")
	_assert_approx(float(player.get("normal_fov")), 75.0, 0.01, "normal_fov export")
	_assert_approx(float(player.get("sprint_fov")), 90.0, 0.01, "sprint_fov export")
	_assert_approx(float(player.get("crouch_fov")), 70.0, 0.01, "crouch_fov export")

	await _cleanup_node(arena["root"])


func test_r1_smooth_accel_decel_and_walk() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	await _step_physics(12)
	_assert_true(player.is_on_floor(), "Player must start on floor")

	var walk_speed := float(player.get("walk_speed"))

	# Hold W: frame 1 must be strictly between 0 and walk_speed (smooth ramp, no instant snap)
	_send_key(KEY_W, true, false)
	await _step_physics(1)
	var speed_frame_1: float = player.call("get_horizontal_speed")
	_assert_gt(speed_frame_1, 0.05, "Speed after 1 physics frame of W")
	_assert_lt(speed_frame_1, walk_speed - 0.5, "Speed after 1 physics frame must not snap to walk_speed")

	# Step 25 more frames: speed should converge toward walk_speed
	await _step_physics(25)
	var speed_steady: float = player.call("get_horizontal_speed")
	_assert_approx(speed_steady, walk_speed, 0.25, "Steady walk speed")

	# Release W: frame 1 must decelerate gradually (not instant zero)
	_send_key(KEY_W, false, false)
	await _step_physics(1)
	var decel_frame_1: float = player.call("get_horizontal_speed")
	_assert_gt(decel_frame_1, 0.5, "Speed after 1 frame of release must not snap to 0")
	_assert_lt(decel_frame_1, speed_steady - 0.05, "Speed must start decreasing on release")

	# Step 30 more frames: settles to 0
	await _step_physics(30)
	var speed_stopped: float = player.call("get_horizontal_speed")
	_assert_lt(speed_stopped, 0.05, "Speed after full deceleration")

	await _cleanup_node(arena["root"])


func test_r1_sprint_stamina_and_fov() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	var fp_cam := player.get_node("CameraPivot/FirstPersonCamera") as Camera3D
	await _step_physics(12)

	var walk_speed := float(player.get("walk_speed"))
	var sprint_speed := float(player.get("sprint_speed"))
	var normal_fov := float(player.get("normal_fov"))
	var initial_stamina: float = player.call("get_stamina")
	_assert_approx(initial_stamina, 100.0, 0.5, "Initial stamina")

	_send_key(KEY_SHIFT, true, false)
	_send_key(KEY_W, true, false)
	await _step_physics(35)

	var sprint_spd: float = player.call("get_horizontal_speed")
	var stamina_after_sprint: float = player.call("get_stamina")
	_assert_true(player.call("is_sprinting"), "is_sprinting() should be true during Shift+W")
	_assert_gt(sprint_spd, walk_speed + 1.0, "Sprint speed must exceed walk_speed")
	_assert_approx(sprint_spd, sprint_speed, 0.4, "Sprint speed target")
	_assert_lt(stamina_after_sprint, initial_stamina - 5.0, "Stamina must drain while sprinting")
	_assert_gt(fp_cam.fov, normal_fov + 5.0, "FOV must increase toward sprint_fov")

	# Release sprint & move: stamina regenerates and FOV recovers
	_send_key(KEY_SHIFT, false, false)
	_send_key(KEY_W, false, false)
	await _step_physics(45)

	var stamina_recovered: float = player.call("get_stamina")
	_assert_false(player.call("is_sprinting"), "is_sprinting() should be false after release")
	_assert_gt(stamina_recovered, stamina_after_sprint + 5.0, "Stamina must regenerate after stopping sprint")
	_assert_lt(fp_cam.fov, normal_fov + 2.0, "FOV must return toward normal_fov")

	await _cleanup_node(arena["root"])


func test_r1_crouch_and_ceiling_clearance() -> void:
	# Spawn player under a low ceiling (bottom at Y = 1.55)
	var arena := _create_arena(true)
	var player: CharacterBody3D = arena["player"]
	var camera_pivot := player.get_node("CameraPivot") as Node3D
	var fp_cam := player.get_node("CameraPivot/FirstPersonCamera") as Camera3D
	await _step_physics(12)

	var standing_height := _get_capsule_height(player)
	var standing_cam_y := camera_pivot.position.y
	var crouch_speed := float(player.get("crouch_speed"))
	var normal_fov := float(player.get("normal_fov"))

	_assert_approx(standing_height, 1.8, 0.05, "Standing capsule height")

	# Hold Ctrl to crouch
	_send_key(KEY_CTRL, true, false)
	await _step_physics(30)

	var crouch_height := _get_capsule_height(player)
	var crouch_cam_y := camera_pivot.position.y
	_assert_true(player.call("is_crouching"), "is_crouching() should be true when Ctrl held")
	_assert_lt(crouch_height, standing_height - 0.25, "Crouch capsule height must decrease")
	_assert_approx(crouch_height, 1.42, 0.08, "Crouch capsule height target")
	_assert_lt(crouch_cam_y, standing_cam_y - 0.30, "CameraPivot.position.y must lower on crouch")
	_assert_approx(crouch_cam_y, 1.21, 0.08, "Crouch CameraPivot.position.y target")
	_assert_lt(fp_cam.fov, normal_fov - 1.0, "Crouch FOV should decrease toward crouch_fov")

	# Move while crouched: speed must be bounded by crouch_speed
	_send_key(KEY_W, true, false)
	await _step_physics(15)
	var move_spd: float = player.call("get_horizontal_speed")
	_assert_gt(move_spd, 0.5, "Player should move while crouched")
	_assert_lt(move_spd, crouch_speed + 0.2, "Crouched speed must stay bounded by crouch_speed")
	_send_key(KEY_W, false, false)
	await _step_physics(15)

	# Move back to origin under low ceiling and release Ctrl -> must remain crouched!
	player.position = Vector3(0.0, 0.05, 0.0)
	await _step_physics(4)
	_send_key(KEY_CTRL, false, false)
	await _step_physics(25)

	_assert_true(player.call("is_crouching"), "Player must remain crouched under low StaticBody3D ceiling")
	_assert_lt(_get_capsule_height(player), 1.55, "Capsule must remain crouched under low ceiling")

	# Walk out from under ceiling (ceiling ends at z = -1.5; capsule radius 0.4 -> clear past z = -2.2)
	_send_key(KEY_W, true, false)
	for _i in range(90):
		await _tree.physics_frame
		if player.position.z < -2.3:
			break
	_send_key(KEY_W, false, false)
	await _step_physics(30)

	_assert_false(player.call("is_crouching"), "Player must automatically uncrouch once clear of low ceiling")
	_assert_approx(_get_capsule_height(player), 1.8, 0.08, "Capsule height recovers to standing")
	_assert_approx(camera_pivot.position.y, standing_cam_y, 0.08, "CameraPivot.position.y recovers to standing")

	await _cleanup_node(arena["root"])


func test_r1_jump_and_landing() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	await _step_physics(12)
	_assert_true(player.is_on_floor(), "Player must be on floor before jumping")

	var start_y := player.position.y
	_send_key(KEY_SPACE, true, false)
	await _step_physics(2)

	_assert_gt(player.velocity.y, 1.0, "Jump must impart upward velocity.y")
	await _step_physics(3)
	_assert_false(player.is_on_floor(), "Player must leave floor after jumping")

	_send_key(KEY_SPACE, false, false)

	var landed := false
	for _i in range(100):
		await _tree.physics_frame
		if player.is_on_floor():
			landed = true
			break

	_assert_true(landed, "Player must fall back to floor contact")
	await _step_physics(10)
	_assert_true(player.is_on_floor(), "Player must remain stable on floor after landing")
	_assert_approx(player.position.y, start_y, 0.1, "Landing Y matches floor height")

	await _cleanup_node(arena["root"])


func test_r1_mouse_look_yaw_and_pitch() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	var camera_pivot := player.get_node("CameraPivot") as Node3D
	await _step_frames(6)

	# Ensure captured mouse mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _tree.process_frame

	var initial_yaw := player.rotation.y
	var initial_pitch := camera_pivot.rotation.x

	_send_mouse_motion(Vector2(60.0, 0.0))
	await _tree.process_frame
	_assert_lt(player.rotation.y, initial_yaw - 0.05, "Positive mouse X should yaw player negatively")

	_send_mouse_motion(Vector2(0.0, 50.0))
	await _tree.process_frame
	_assert_lt(camera_pivot.rotation.x, initial_pitch - 0.05, "Positive mouse Y should pitch CameraPivot down")

	# Verify pitch clamping bounds at extreme downward & upward motion
	_send_mouse_motion(Vector2(0.0, 10000.0))
	await _tree.process_frame
	_assert_gt(camera_pivot.rotation.x, -deg_to_rad(86.0), "Downward pitch must be clamped")
	_assert_lt(camera_pivot.rotation.x, -deg_to_rad(60.0), "Downward pitch must still reach steep angle")

	_send_mouse_motion(Vector2(0.0, -20000.0))
	await _tree.process_frame
	_assert_lt(camera_pivot.rotation.x, deg_to_rad(86.0), "Upward pitch must be clamped")
	_assert_gt(camera_pivot.rotation.x, deg_to_rad(60.0), "Upward pitch must reach steep angle")

	await _cleanup_node(arena["root"])


func test_r2_animation_loop_modes_and_blendspace() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	var char_model := player.get_node("VisualPivot/CharacterModel")
	await _step_frames(12)

	var anim_player := _find_by_class(char_model, "AnimationPlayer") as AnimationPlayer
	var anim_tree := _find_by_class(char_model, "AnimationTree") as AnimationTree
	_assert_true(anim_player != null, "AnimationPlayer not found under CharacterModel")
	_assert_true(anim_tree != null, "AnimationTree not found under CharacterModel")
	if not anim_player or not anim_tree:
		await _cleanup_node(arena["root"])
		return

	_assert_true(anim_tree.active, "AnimationTree must be active")

	var required_loop_clips := [
		"CharacterArmature|Idle",
		"CharacterArmature|Walk",
		"CharacterArmature|Run",
		"CharacterArmature|Run_Back",
		"CharacterArmature|Run_Left",
		"CharacterArmature|Run_Right",
	]
	for clip_name in required_loop_clips:
		_assert_true(anim_player.has_animation(clip_name), "Missing animation '%s'" % clip_name)
		if anim_player.has_animation(clip_name):
			var anim := anim_player.get_animation(clip_name)
			_assert_true(anim.loop_mode == Animation.LOOP_LINEAR, "Clip '%s' must have LOOP_LINEAR (got %d)" % [clip_name, anim.loop_mode])

	# Idle check
	var idle_bp: Vector2 = player.call("get_animation_blend_position")
	_assert_lt(idle_bp.length(), 0.1, "Idle blend_position should be near (0,0)")
	_assert_true(player.call("get_animation_state_name") == "idle", "Expected 'idle' state name")

	# Walk forward: verify gradual multi-frame interpolation (not 1-frame snap)
	_send_key(KEY_W, true, false)
	await _step_frames(1)
	var walk_bp_1: Vector2 = anim_tree.get("parameters/Locomotion/blend_position")
	_assert_lt(walk_bp_1.y, 0.35, "blend_position must interpolate gradually, not snap on frame 1")

	await _step_frames(30)
	var walk_bp_steady: Vector2 = anim_tree.get("parameters/Locomotion/blend_position")
	_assert_gt(walk_bp_steady.y, 0.40, "Walk forward blend_position.y should be > 0.4")
	_assert_lt(walk_bp_steady.y, 0.80, "Walk forward blend_position.y should stay below sprint range")
	_assert_true(player.call("get_animation_state_name") == "walk", "Expected 'walk' state name")

	# Sprint forward
	_send_key(KEY_SHIFT, true, false)
	await _step_frames(30)
	var run_bp: Vector2 = anim_tree.get("parameters/Locomotion/blend_position")
	_assert_gt(run_bp.y, 0.75, "Sprint forward blend_position.y should be > 0.75")
	_assert_true(player.call("get_animation_state_name") == "run", "Expected 'run' state name")
	_send_key(KEY_SHIFT, false, false)
	_send_key(KEY_W, false, false)
	await _step_frames(20)

	# Backpedal (S)
	_send_key(KEY_S, true, false)
	await _step_frames(30)
	var back_bp: Vector2 = anim_tree.get("parameters/Locomotion/blend_position")
	_assert_lt(back_bp.y, -0.40, "Backpedal blend_position.y should be < -0.4")
	_assert_true(player.call("get_animation_state_name") == "run_back", "Expected 'run_back' state name")
	_send_key(KEY_S, false, false)
	await _step_frames(20)

	# Left strafe (A)
	_send_key(KEY_A, true, false)
	await _step_frames(30)
	var left_bp: Vector2 = anim_tree.get("parameters/Locomotion/blend_position")
	_assert_lt(left_bp.x, -0.40, "Left strafe blend_position.x should be < -0.4")
	_assert_true(player.call("get_animation_state_name") == "run_left", "Expected 'run_left' state name")
	_send_key(KEY_A, false, false)
	await _step_frames(20)

	# Right strafe (D)
	_send_key(KEY_D, true, false)
	await _step_frames(30)
	var right_bp: Vector2 = anim_tree.get("parameters/Locomotion/blend_position")
	_assert_gt(right_bp.x, 0.40, "Right strafe blend_position.x should be > 0.4")
	_assert_true(player.call("get_animation_state_name") == "run_right", "Expected 'run_right' state name")
	_send_key(KEY_D, false, false)

	await _cleanup_node(arena["root"])


func test_r2_skeleton_motion_and_posture_modifiers() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	var char_model := player.get_node("VisualPivot/CharacterModel")
	await _step_frames(12)

	var skeleton := _find_by_class(char_model, "Skeleton3D") as Skeleton3D
	var modifier := _find_by_class(char_model, "SkeletonModifier3D") as SkeletonModifier3D
	_assert_true(skeleton != null, "Skeleton3D not found")
	_assert_true(modifier != null, "SkeletonModifier3D posture/arm modifier not found on Skeleton3D")
	if not skeleton:
		await _cleanup_node(arena["root"])
		return

	# Walk/run past 1x clip duration (> 1.4s = ~90 frames) and verify bones continue animating
	_send_key(KEY_W, true, false)
	await _step_frames(85)

	var foot_idx := skeleton.find_bone("Foot.L")
	var leg_idx := skeleton.find_bone("UpperLeg.L")
	_assert_true(foot_idx >= 0 and leg_idx >= 0, "Missing Foot.L or UpperLeg.L bone")

	var foot_rot_a := skeleton.get_bone_global_pose(foot_idx).basis.get_rotation_quaternion()
	var leg_rot_a := skeleton.get_bone_global_pose(leg_idx).basis.get_rotation_quaternion()
	var max_delta := 0.0
	for _i in range(15):
		await _step_frames(2)
		var foot_rot_b := skeleton.get_bone_global_pose(foot_idx).basis.get_rotation_quaternion()
		var leg_rot_b := skeleton.get_bone_global_pose(leg_idx).basis.get_rotation_quaternion()
		max_delta = maxf(max_delta, foot_rot_a.angle_to(foot_rot_b) + leg_rot_a.angle_to(leg_rot_b))
	_assert_gt(max_delta, 0.03, "Skeleton bones must keep animating past 1x clip duration (no LOOP_NONE freeze)")

	_send_key(KEY_W, false, false)
	await _step_frames(30)

	# Standing vs Crouch SkeletonModifier3D verification
	var stand_body_y := _get_bone_world_pos(skeleton, "Body").y
	var stand_upper_leg := _get_bone_local_rot(skeleton, "UpperLeg.L")
	var stand_lower_leg := _get_bone_local_rot(skeleton, "LowerLeg.L")

	_send_key(KEY_CTRL, true, false)
	await _step_frames(35)

	var crouch_body_y := _get_bone_world_pos(skeleton, "Body").y
	var crouch_upper_leg := _get_bone_local_rot(skeleton, "UpperLeg.L")
	var crouch_lower_leg := _get_bone_local_rot(skeleton, "LowerLeg.L")
	var body_drop := stand_body_y - crouch_body_y

	_assert_approx(body_drop, 0.45, 0.12, "SkeletonModifier3D crouch Body drop")
	_assert_gt(stand_upper_leg.angle_to(crouch_upper_leg), 0.15, "Crouch must bend UpperLeg.L")
	_assert_gt(stand_lower_leg.angle_to(crouch_lower_leg), 0.15, "Crouch must bend LowerLeg.L")
	_assert_true(String(player.call("get_animation_state_name")).begins_with("crouch"), "Expected crouch state name")

	_send_key(KEY_CTRL, false, false)
	await _step_frames(30)

	# Grounded vs Airborne SkeletonModifier3D verification
	var ground_upper_leg := _get_bone_local_rot(skeleton, "UpperLeg.L")
	var ground_lower_leg := _get_bone_local_rot(skeleton, "LowerLeg.L")
	_send_key(KEY_SPACE, true, false)
	await _step_frames(8)
	_send_key(KEY_SPACE, false, false)

	_assert_false(player.is_on_floor(), "Player should be airborne during jump")
	var air_state: String = player.call("get_animation_state_name")
	_assert_true(air_state == "jump" or air_state == "fall", "Expected 'jump' or 'fall' state while airborne, got '%s'" % air_state)
	var air_upper_leg := _get_bone_local_rot(skeleton, "UpperLeg.L")
	var air_lower_leg := _get_bone_local_rot(skeleton, "LowerLeg.L")
	_assert_gt(ground_upper_leg.angle_to(air_upper_leg) + ground_lower_leg.angle_to(air_lower_leg), 0.08, "Airborne modifier must adjust leg posture")

	await _cleanup_node(arena["root"])


func test_r3_perspective_toggle_head_shadow_and_spring_arm() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	var visual_pivot := player.get_node("VisualPivot") as Node3D
	var fp_cam := player.get_node("CameraPivot/FirstPersonCamera") as Camera3D
	var tp_arm := player.get_node("CameraPivot/ThirdPersonArm") as SpringArm3D
	var tp_cam := player.get_node("CameraPivot/ThirdPersonArm/ThirdPersonCamera") as Camera3D
	await _step_frames(20)

	var swat_head := _find_by_name(visual_pivot, "Swat_Head") as MeshInstance3D
	var skeleton := _find_by_class(visual_pivot, "Skeleton3D") as Skeleton3D
	_assert_true(swat_head != null, "Swat_Head mesh not found")
	_assert_true(skeleton != null, "Skeleton3D not found")
	if not swat_head or not skeleton:
		await _cleanup_node(arena["root"])
		return

	# Initial first-person checks
	_assert_false(player.call("is_third_person"), "Default perspective must be first-person")
	_assert_true(fp_cam.current, "FirstPersonCamera.current must be true initially")
	_assert_false(tp_cam.current, "ThirdPersonCamera.current must be false initially")
	_assert_true(visual_pivot.visible, "VisualPivot must stay visible in first-person")
	_assert_true(swat_head.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "Swat_Head must be SHADOWS_ONLY in FP")

	var fp_wrist_y := _get_bone_world_pos(skeleton, "Wrist.L").y - player.global_position.y

	# Echo=true KEY_V must NOT toggle perspective
	_send_key(KEY_V, true, true)
	await _step_frames(2)
	_send_key(KEY_V, false, false)
	_assert_false(player.call("is_third_person"), "echo=true KEY_V must not toggle perspective")

	# Real KEY_V press toggles to third-person
	_send_key(KEY_V, true, false)
	await _step_frames(2)
	_send_key(KEY_V, false, false)
	await _step_frames(30)

	_assert_true(player.call("is_third_person"), "KEY_V must toggle to third-person")
	_assert_true(tp_cam.current, "ThirdPersonCamera.current must be true in TP")
	_assert_false(fp_cam.current, "FirstPersonCamera.current must be false in TP")
	_assert_true(visual_pivot.visible, "VisualPivot must be visible in TP")
	_assert_true(swat_head.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "Swat_Head.cast_shadow must be ON in TP")

	# Verify SpringArm3D excludes self-collision (stays near spring_length = 2.8 in open space)
	var arm_dist := tp_cam.global_position.distance_to(tp_arm.global_position)
	_assert_gt(arm_dist, tp_arm.spring_length - 0.5, "ThirdPersonCamera must stay near full spring_length (self-collision excluded)")

	# Verify fp_arm_blend returns toward 0.0 (wrist lowers from FP tactical pose back to TP waist level)
	var tp_wrist_y := _get_bone_world_pos(skeleton, "Wrist.L").y - player.global_position.y
	_assert_lt(tp_wrist_y, fp_wrist_y - 0.12, "TP arm pose must return lower than FP ready-arm pose")

	# Toggle back to first-person
	_send_key(KEY_V, true, false)
	await _step_frames(2)
	_send_key(KEY_V, false, false)
	await _step_frames(4)

	_assert_false(player.call("is_third_person"), "Second KEY_V press must return to first-person")
	_assert_true(fp_cam.current, "FirstPersonCamera.current must be true after toggling back")
	_assert_true(swat_head.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "Swat_Head must return to SHADOWS_ONLY in FP")

	await _cleanup_node(arena["root"])


func test_r3_fp_hands_visible_neutral_pitch_and_body_clearance() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	var camera_pivot := player.get_node("CameraPivot") as Node3D
	var fp_cam := player.get_node("CameraPivot/FirstPersonCamera") as Camera3D
	var visual_pivot := player.get_node("VisualPivot") as Node3D
	await _step_frames(25)

	var skeleton := _find_by_class(visual_pivot, "Skeleton3D") as Skeleton3D
	var swat_head := _find_by_name(visual_pivot, "Swat_Head") as MeshInstance3D
	_assert_true(skeleton != null and swat_head != null, "Skeleton3D or Swat_Head missing")
	if not skeleton or not swat_head:
		await _cleanup_node(arena["root"])
		return

	# Ensure neutral pitch
	camera_pivot.rotation.x = 0.0
	await _step_frames(4)

	var wrist_l_idle := _get_bone_world_pos(skeleton, "Wrist.L")
	var wrist_r_idle := _get_bone_world_pos(skeleton, "Wrist.R")

	_assert_false(fp_cam.is_position_behind(wrist_l_idle), "Wrist.L must be in front of FP camera at neutral pitch")
	_assert_false(fp_cam.is_position_behind(wrist_r_idle), "Wrist.R must be in front of FP camera at neutral pitch")
	_assert_true(fp_cam.is_position_in_frustum(wrist_l_idle), "Wrist.L must be inside FP camera frustum at neutral pitch")
	_assert_true(fp_cam.is_position_in_frustum(wrist_r_idle), "Wrist.R must be inside FP camera frustum at neutral pitch")

	# Standing body clearance
	_assert_gt(fp_cam.global_position.y, player.global_position.y + 1.58 + 0.04, "Standing FP camera must stay cleanly above Swat_Body top (1.58)")
	_assert_true(swat_head.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "Swat_Head must be SHADOWS_ONLY")

	# Walk forward: verify hands animate in FP (local relative offset changes across frames)
	_send_key(KEY_W, true, false)
	await _step_frames(10)
	var rel_a := _get_bone_world_pos(skeleton, "Wrist.L") - player.global_position
	var hand_motion := 0.0
	for _i in range(12):
		await _step_frames(2)
		var rel_b := _get_bone_world_pos(skeleton, "Wrist.L") - player.global_position
		hand_motion = maxf(hand_motion, rel_a.distance_to(rel_b))
	_assert_gt(hand_motion, 0.01, "Hands must visibly animate during FP locomotion")
	_send_key(KEY_W, false, false)
	await _step_frames(20)

	# Crouched FP clearance check
	var stand_body_y := _get_bone_world_pos(skeleton, "Body").y
	_send_key(KEY_CTRL, true, false)
	await _step_frames(35)
	var crouch_body_y := _get_bone_world_pos(skeleton, "Body").y
	var body_drop := stand_body_y - crouch_body_y
	var expected_crouch_collar_y := player.global_position.y + 1.58 - body_drop
	_assert_gt(fp_cam.global_position.y, expected_crouch_collar_y + 0.04, "Crouched FP camera must stay cleanly above crouched Swat_Body top")

	_send_key(KEY_CTRL, false, false)
	await _cleanup_node(arena["root"])


func test_r3_fp_downward_pitch_lower_body_frustum() -> void:
	var arena := _create_arena()
	var player: CharacterBody3D = arena["player"]
	var camera_pivot := player.get_node("CameraPivot") as Node3D
	var fp_cam := player.get_node("CameraPivot/FirstPersonCamera") as Camera3D
	var visual_pivot := player.get_node("VisualPivot") as Node3D
	await _step_frames(20)

	var skeleton := _find_by_class(visual_pivot, "Skeleton3D") as Skeleton3D
	_assert_true(skeleton != null, "Skeleton3D not found")
	if not skeleton:
		await _cleanup_node(arena["root"])
		return

	camera_pivot.rotation.x = -deg_to_rad(75.0)
	await _step_frames(4)

	_assert_gt(fp_cam.global_position.y, player.global_position.y + 1.58 + 0.04, "FP camera at -75 deg pitch must remain above Swat_Body top")

	var lower_bones := ["UpperLeg.L", "UpperLeg.R", "LowerLeg.L", "LowerLeg.R", "Foot.L", "Foot.R"]
	for bone_name in lower_bones:
		var world_pos := _get_bone_world_pos(skeleton, bone_name)
		_assert_false(fp_cam.is_position_behind(world_pos), "Bone '%s' must not be behind camera at -75 deg pitch" % bone_name)
		_assert_true(fp_cam.is_position_in_frustum(world_pos), "Bone '%s' must be visible in FP camera frustum at -75 deg pitch" % bone_name)

	await _cleanup_node(arena["root"])
