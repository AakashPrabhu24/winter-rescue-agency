class_name PlayerAnimator
extends Node

const LOCOMOTION_LOOP_CLIPS := [
	"CharacterArmature|Idle",
	"CharacterArmature|Idle_Neutral",
	"CharacterArmature|Idle_Gun",
	"CharacterArmature|Walk",
	"CharacterArmature|Run",
	"CharacterArmature|Run_Back",
	"CharacterArmature|Run_Left",
	"CharacterArmature|Run_Right",
	"CharacterArmature|Roll",
]

var _fps_player: Node3D
var _character_model: Node3D
var _anim_player: AnimationPlayer
var _anim_tree: AnimationTree
var _skeleton: Skeleton3D
var _modifier: PlayerSkeletonModifier

var _blend_position: Vector2 = Vector2.ZERO
var _time_scale: float = 1.0
var _is_first_person: bool = true
var _weapon_pose_active: bool = false
var _weapon_clip: StringName = &""


func setup(fps_player: Node3D, character_model: Node3D) -> void:
	process_priority = 100
	_fps_player = fps_player
	_character_model = character_model
	_anim_player = _find_animation_player(character_model)
	_skeleton = _find_skeleton(character_model)

	if _anim_player:
		_configure_loop_modes()
		_setup_animation_tree()

	if _skeleton:
		_modifier = PlayerSkeletonModifier.new()
		_modifier.name = "PlayerSkeletonModifier"
		_modifier.setup(fps_player, _skeleton)
		_modifier.set_first_person(_is_first_person)
		_skeleton.add_child(_modifier)


func _process(delta: float) -> void:
	if _modifier and _modifier.active:
		_modifier.apply_modification(delta)
		if _skeleton:
			_skeleton.force_update_all_bone_transforms()


func set_first_person(enabled: bool) -> void:
	_is_first_person = enabled
	if _modifier:
		_modifier.set_first_person(enabled)


func set_held_item_state(
	category: int,
	item_id: String,
	is_blocking: bool,
	is_aiming: bool,
	swing_progress: float,
	recoil_amount: float,
	is_throwing: bool = false
) -> void:
	if _modifier == null:
		return
	_modifier.item_category = category
	_modifier.item_id = item_id
	_modifier.item_blocking = is_blocking
	_modifier.item_aiming = is_aiming
	_modifier.item_swing = clampf(swing_progress, 0.0, 1.0)
	_modifier.item_recoil = clampf(recoil_amount, 0.0, 1.0)
	_modifier.item_throwing = is_throwing


func get_blend_position() -> Vector2:
	return _blend_position


func get_animation_tree() -> AnimationTree:
	return _anim_tree


func get_animation_player() -> AnimationPlayer:
	return _anim_player


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_fp_arm_blend() -> float:
	if _modifier:
		return _modifier.fp_arm_blend
	return 0.0


func set_held_item_animation(enabled: bool, gun_pose: bool = false, aiming: bool = false, firing: bool = false, moving: bool = false) -> void:
	# Swat.glb includes the authored gun and sword/tool poses. Use those clips so
	# held items sit naturally in both camera modes and keep the stair view clear.
	if _anim_player == null:
		return
	if _weapon_pose_active != enabled:
		_weapon_pose_active = enabled
		if _anim_tree:
			_anim_tree.active = not enabled
		if _modifier:
			_modifier.set_first_person(false if enabled else _is_first_person)
		if not enabled:
			_weapon_clip = &""
			return
	if not enabled:
		return
	var clip_want := "Idle_Sword"
	if gun_pose and aiming:
		clip_want = "Idle_Gun_Pointing"
	elif gun_pose and firing and moving:
		clip_want = "Run_Shoot"
	elif gun_pose and firing:
		clip_want = "Idle_Gun_Shoot"
	elif gun_pose and moving:
		clip_want = "Run_Shoot"
	elif gun_pose:
		clip_want = "Idle_Gun"
	elif moving:
		clip_want = "Run"
	var clip := _find_clip(clip_want)
	if clip != &"" and clip != _weapon_clip:
		_weapon_clip = clip
		var animation := _anim_player.get_animation(clip)
		if animation and not firing:
			animation.loop_mode = Animation.LOOP_LINEAR
		_anim_player.play(clip, 0.16)


func _find_clip(want: String) -> StringName:
	for clip_name in _anim_player.get_animation_list():
		if want.to_lower() in String(clip_name).to_lower():
			return StringName(clip_name)
	return &""


func update_locomotion(
	delta: float,
	velocity: Vector3,
	is_on_floor: bool,
	is_crouching: bool,
	is_sprinting: bool,
	landing_dip: float,
	camera_pitch: float,
	walk_speed: float,
	sprint_speed: float
) -> void:
	var smooth_t := 1.0 - exp(-10.0 * minf(delta, 0.05))
	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	var horiz_speed := horiz_vel.length()

	var target_blend := Vector2.ZERO
	if horiz_speed >= 0.15 and _fps_player:
		var player_basis := _fps_player.global_transform.basis.orthonormalized()
		var local_right := horiz_vel.dot(player_basis.x)
		var local_fwd := -horiz_vel.dot(player_basis.z)
		var dir_2d := Vector2(local_right, local_fwd).normalized()

		if local_fwd > 0.2 and absf(local_fwd) >= absf(local_right) * 0.7:
			var fwd_mag: float
			if horiz_speed <= walk_speed:
				fwd_mag = clampf(horiz_speed / maxf(walk_speed, 0.01), 0.0, 1.0) * 0.55
			else:
				var sprint_t := clampf((horiz_speed - walk_speed) / maxf(sprint_speed - walk_speed, 0.01), 0.0, 1.0)
				fwd_mag = lerpf(0.55, 1.0, sprint_t)
			target_blend = dir_2d * fwd_mag
		else:
			var dir_mag := clampf(horiz_speed / maxf(walk_speed, 0.01), 0.45, 1.0) * 0.85
			target_blend = dir_2d * dir_mag

	_blend_position = _blend_position.lerp(target_blend, smooth_t)

	var target_scale := 1.0
	if not is_on_floor:
		target_scale = 0.45
	elif horiz_speed >= 0.15:
		if is_sprinting:
			target_scale = clampf(horiz_speed / maxf(sprint_speed, 0.01), 0.85, 1.15)
		else:
			target_scale = clampf(horiz_speed / maxf(walk_speed, 0.01), 0.65, 1.1)

	_time_scale = lerpf(_time_scale, target_scale, smooth_t)

	if _anim_tree:
		_anim_tree.set("parameters/Locomotion/blend_position", _blend_position)
		_anim_tree.set("parameters/TimeScale/scale", _time_scale)

	if _modifier:
		_modifier.target_crouch = 1.0 if is_crouching else 0.0
		_modifier.target_air = 0.0 if is_on_floor else 1.0
		_modifier.landing_dip = landing_dip
		_modifier.camera_pitch = camera_pitch


func _configure_loop_modes() -> void:
	if _anim_player.has_animation_library(""):
		var orig_lib := _anim_player.get_animation_library("")
		var dup_lib := orig_lib.duplicate(true) as AnimationLibrary
		_anim_player.remove_animation_library("")
		_anim_player.add_animation_library("", dup_lib)

	for anim_name in LOCOMOTION_LOOP_CLIPS:
		if _anim_player.has_animation(anim_name):
			_anim_player.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR


func _setup_animation_tree() -> void:
	var blend_space := AnimationNodeBlendSpace2D.new()
	blend_space.blend_mode = AnimationNodeBlendSpace2D.BLEND_MODE_INTERPOLATED
	blend_space.min_space = Vector2(-1.2, -1.2)
	blend_space.max_space = Vector2(1.2, 1.2)

	_add_blend_point(blend_space, "CharacterArmature|Idle", Vector2(0.0, 0.0), "idle")
	_add_blend_point(blend_space, "CharacterArmature|Walk", Vector2(0.0, 0.55), "walk")
	_add_blend_point(blend_space, "CharacterArmature|Run", Vector2(0.0, 1.0), "run")
	_add_blend_point(blend_space, "CharacterArmature|Run_Back", Vector2(0.0, -0.85), "run_back")
	_add_blend_point(blend_space, "CharacterArmature|Run_Left", Vector2(-0.85, 0.0), "run_left")
	_add_blend_point(blend_space, "CharacterArmature|Run_Right", Vector2(0.85, 0.0), "run_right")

	var time_scale := AnimationNodeTimeScale.new()

	var blend_tree := AnimationNodeBlendTree.new()
	blend_tree.add_node("Locomotion", blend_space, Vector2(-280, 0))
	blend_tree.add_node("TimeScale", time_scale, Vector2(0, 0))
	blend_tree.connect_node("TimeScale", 0, "Locomotion")
	blend_tree.connect_node("output", 0, "TimeScale")

	_anim_tree = AnimationTree.new()
	_anim_tree.name = "AnimationTree"
	_character_model.add_child(_anim_tree)
	_anim_tree.tree_root = blend_tree
	_anim_tree.anim_player = _anim_tree.get_path_to(_anim_player)
	_anim_tree.active = true
	_anim_tree.set("parameters/Locomotion/blend_position", Vector2.ZERO)
	_anim_tree.set("parameters/TimeScale/scale", 1.0)


func _add_blend_point(bs: AnimationNodeBlendSpace2D, anim_name: String, pos: Vector2, point_name: StringName) -> void:
	if not _anim_player.has_animation(anim_name):
		return
	var node := AnimationNodeAnimation.new()
	node.animation = anim_name
	bs.add_blend_point(node, pos, -1, point_name)


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found:
			return found
	return null


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null


class PlayerSkeletonModifier extends SkeletonModifier3D:
	var target_crouch: float = 0.0
	var target_air: float = 0.0
	var landing_dip: float = 0.0
	var camera_pitch: float = 0.0
	var fp_arm_blend: float = 1.0

	# Held item 3rd-person animation state (driven by ItemController)
	var item_category: int = -1
	var item_id: String = ""
	var item_blocking: bool = false
	var item_aiming: bool = false
	var item_swing: float = 0.0
	var item_recoil: float = 0.0
	var item_throwing: bool = false

	var _aim_blend: float = 0.0
	var _block_blend: float = 0.0
	var _throw_blend: float = 0.0

	var _fps_player: Node3D
	var _skeleton: Skeleton3D
	var _target_fp_arm: float = 1.0
	var _crouch_blend: float = 0.0
	var _air_blend: float = 0.0
	var _last_applied_frame: int = -1

	var _idx_root: int = -1
	var _idx_body: int = -1
	var _idx_upper_leg_l: int = -1
	var _idx_lower_leg_l: int = -1
	var _idx_lower_leg_end_l: int = -1
	var _idx_foot_l: int = -1
	var _idx_upper_leg_r: int = -1
	var _idx_lower_leg_r: int = -1
	var _idx_lower_leg_end_r: int = -1
	var _idx_foot_r: int = -1
	var _idx_upper_arm_l: int = -1
	var _idx_lower_arm_l: int = -1
	var _idx_upper_arm_r: int = -1
	var _idx_lower_arm_r: int = -1

	func setup(fps_player: Node3D, skeleton: Skeleton3D) -> void:
		_fps_player = fps_player
		_skeleton = skeleton
		_idx_root = skeleton.find_bone("Root")
		_idx_body = skeleton.find_bone("Body")
		_idx_upper_leg_l = skeleton.find_bone("UpperLeg.L")
		_idx_lower_leg_l = skeleton.find_bone("LowerLeg.L")
		_idx_lower_leg_end_l = skeleton.find_bone("LowerLeg.L_end")
		_idx_foot_l = skeleton.find_bone("Foot.L")
		_idx_upper_leg_r = skeleton.find_bone("UpperLeg.R")
		_idx_lower_leg_r = skeleton.find_bone("LowerLeg.R")
		_idx_lower_leg_end_r = skeleton.find_bone("LowerLeg.R_end")
		_idx_foot_r = skeleton.find_bone("Foot.R")
		_idx_upper_arm_l = skeleton.find_bone("UpperArm.L")
		_idx_lower_arm_l = skeleton.find_bone("LowerArm.L")
		_idx_upper_arm_r = skeleton.find_bone("UpperArm.R")
		_idx_lower_arm_r = skeleton.find_bone("LowerArm.R")

	func set_first_person(enabled: bool) -> void:
		_target_fp_arm = 1.0 if enabled else 0.0

	func _process_modification_with_delta(delta: float) -> void:
		apply_modification(delta)

	func apply_modification(delta: float) -> void:
		var frame := Engine.get_process_frames()
		if frame == _last_applied_frame:
			return
		_last_applied_frame = frame

		var skel := get_skeleton()
		if not skel or not _fps_player:
			return

		var clamped_dt := minf(maxf(delta, 0.0), 0.05)
		var crouch_t := 1.0 - exp(-14.0 * clamped_dt) if clamped_dt > 0.0 else 1.0
		var smooth_t := 1.0 - exp(-18.0 * clamped_dt) if clamped_dt > 0.0 else 1.0
		_crouch_blend = lerpf(_crouch_blend, target_crouch, crouch_t)
		_air_blend = lerpf(_air_blend, target_air, smooth_t)
		fp_arm_blend = lerpf(fp_arm_blend, _target_fp_arm, smooth_t)

		var player_world_basis := _fps_player.global_transform.basis.orthonormalized()
		var skel_world_basis := skel.global_transform.basis.orthonormalized()
		var skel_to_player := player_world_basis.inverse() * skel_world_basis
		var player_to_skel := skel_to_player.inverse()

		# Capture ankle positions BEFORE modifying Body/Legs so detached Foot bones can follow them
		var has_leg_mod := (_crouch_blend > 0.001 or _air_blend > 0.001 or landing_dip > 0.0001)
		var old_ankle_l := Vector3.ZERO
		var old_ankle_r := Vector3.ZERO
		if has_leg_mod:
			if _idx_lower_leg_end_l >= 0:
				old_ankle_l = skel.get_bone_global_pose(_idx_lower_leg_end_l).origin
			if _idx_lower_leg_end_r >= 0:
				old_ankle_r = skel.get_bone_global_pose(_idx_lower_leg_end_r).origin

		# 1. Body vertical drop (crouch 0.45 m + landing_dip in FPSPlayer space)
		var body_drop_m := _crouch_blend * 0.45 + landing_dip
		if _idx_body >= 0 and _idx_root >= 0 and body_drop_m > 0.0001:
			var world_delta := player_world_basis.y * (-body_drop_m)
			var skel_delta := skel.global_transform.basis.inverse() * world_delta
			var root_g := skel.get_bone_global_pose(_idx_root)
			var root_local_delta := root_g.basis.inverse() * skel_delta
			var cur_pos := skel.get_bone_pose_position(_idx_body)
			skel.set_bone_pose_position(_idx_body, cur_pos + root_local_delta)

		# 2. Crouch & Airborne leg posture (delta rotations in FPSPlayer space)
		var thigh_bend_l := deg_to_rad(58.0) * _crouch_blend + deg_to_rad(28.0) * _air_blend
		var shin_bend_l := deg_to_rad(-95.0) * _crouch_blend + deg_to_rad(-45.0) * _air_blend
		var thigh_bend_r := deg_to_rad(58.0) * _crouch_blend + deg_to_rad(14.0) * _air_blend
		var shin_bend_r := deg_to_rad(-95.0) * _crouch_blend + deg_to_rad(-25.0) * _air_blend
		var knee_splay := deg_to_rad(6.0) * _crouch_blend

		if thigh_bend_l > 0.001 or knee_splay > 0.001:
			_apply_player_delta_rotation(skel, _idx_upper_leg_l, Basis(Vector3.RIGHT, thigh_bend_l) * Basis(Vector3.BACK, knee_splay), player_to_skel, skel_to_player)
		if absf(shin_bend_l) > 0.001:
			_apply_player_delta_rotation(skel, _idx_lower_leg_l, Basis(Vector3.RIGHT, shin_bend_l), player_to_skel, skel_to_player)
		if thigh_bend_r > 0.001 or knee_splay > 0.001:
			_apply_player_delta_rotation(skel, _idx_upper_leg_r, Basis(Vector3.RIGHT, thigh_bend_r) * Basis(Vector3.BACK, -knee_splay), player_to_skel, skel_to_player)
		if absf(shin_bend_r) > 0.001:
			_apply_player_delta_rotation(skel, _idx_lower_leg_r, Basis(Vector3.RIGHT, shin_bend_r), player_to_skel, skel_to_player)

		# 2b. Sync detached Foot.L / Foot.R IK bones to the moved ankles to prevent mesh stretching
		if has_leg_mod and _idx_root >= 0:
			var root_inv_basis := skel.get_bone_global_pose(_idx_root).basis.inverse()
			if _idx_foot_l >= 0 and _idx_lower_leg_end_l >= 0:
				var new_ankle_l := skel.get_bone_global_pose(_idx_lower_leg_end_l).origin
				var foot_delta_l := root_inv_basis * (new_ankle_l - old_ankle_l)
				skel.set_bone_pose_position(_idx_foot_l, skel.get_bone_pose_position(_idx_foot_l) + foot_delta_l)
			if _idx_foot_r >= 0 and _idx_lower_leg_end_r >= 0:
				var new_ankle_r := skel.get_bone_global_pose(_idx_lower_leg_end_r).origin
				var foot_delta_r := root_inv_basis * (new_ankle_r - old_ankle_r)
				skel.set_bone_pose_position(_idx_foot_r, skel.get_bone_pose_position(_idx_foot_r) + foot_delta_r)

		# 3. First-person tactical ready arm pose (retains animation motion, returns to 0 in TP)
		if fp_arm_blend > 0.005:
			var pitch_follow := clampf(camera_pitch * 0.35, deg_to_rad(-18.0), deg_to_rad(18.0))
			var pitch_rot := Basis(Vector3.RIGHT, pitch_follow)

			# Target orientations in FPSPlayer space:
			# +Y axis runs down each arm bone from joint to child joint.
			# Left arm: UpperArm reaches forward/down/left; LowerArm angles up & inward like FPS fists
			var upper_l_y := (pitch_rot * Vector3(-0.32, -0.28, -0.90)).normalized()
			var upper_l_target := _basis_from_y_and_hint_x(upper_l_y, Vector3(0.0, 0.0, -1.0))
			_blend_bone_toward_player_basis(skel, _idx_upper_arm_l, upper_l_target, 0.88 * fp_arm_blend, player_to_skel, skel_to_player)

			var lower_l_y := (pitch_rot * Vector3(0.18, 0.65, -0.74)).normalized()
			var lower_l_target := _basis_from_y_and_hint_x(lower_l_y, Vector3(0.0, 1.0, 0.0))
			_blend_bone_toward_player_basis(skel, _idx_lower_arm_l, lower_l_target, 0.90 * fp_arm_blend, player_to_skel, skel_to_player)

			# Right arm: UpperArm reaches forward/down/right; LowerArm angles up & inward like FPS fists
			var upper_r_y := (pitch_rot * Vector3(0.32, -0.28, -0.90)).normalized()
			var upper_r_target := _basis_from_y_and_hint_x(upper_r_y, Vector3(0.0, 0.0, 1.0))
			_blend_bone_toward_player_basis(skel, _idx_upper_arm_r, upper_r_target, 0.88 * fp_arm_blend, player_to_skel, skel_to_player)

			var lower_r_y := (pitch_rot * Vector3(-0.18, 0.65, -0.74)).normalized()
			var lower_r_target := _basis_from_y_and_hint_x(lower_r_y, Vector3(0.0, -1.0, 0.0))
			_blend_bone_toward_player_basis(skel, _idx_lower_arm_r, lower_r_target, 0.90 * fp_arm_blend, player_to_skel, skel_to_player)

		# 4. Third-person held-item arm poses (shield guard, ADS aim, tool/melee swing, throw wind-up)
		var tp_weight: float = clampf(1.0 - fp_arm_blend, 0.0, 1.0)
		_aim_blend = lerpf(_aim_blend, 1.0 if item_aiming else 0.0, smooth_t)
		_block_blend = lerpf(_block_blend, 1.0 if item_blocking else 0.0, smooth_t)
		_throw_blend = lerpf(_throw_blend, 1.0 if item_throwing else 0.0, smooth_t)

		if tp_weight > 0.05 and item_category >= 0:
			var tp_pitch: float = clampf(camera_pitch * 0.45, deg_to_rad(-28.0), deg_to_rad(28.0))
			var tp_pitch_rot: Basis = Basis(Vector3.RIGHT, tp_pitch)
			var swing_arc: float = sin(item_swing * PI)

			# Right hand firearm ready/ADS aim + recoil kick
			if _aim_blend > 0.02 or item_recoil > 0.02:
				var aim_w: float = maxf(_aim_blend, item_recoil * 0.6) * tp_weight * 0.88
				var r_up_y: Vector3 = (tp_pitch_rot * Vector3(0.18, -0.10 + item_recoil * 0.16, -0.96)).normalized()
				var r_up_tgt: Basis = _basis_from_y_and_hint_x(r_up_y, Vector3(0.0, 0.0, 1.0))
				_blend_bone_toward_player_basis(skel, _idx_upper_arm_r, r_up_tgt, aim_w, player_to_skel, skel_to_player)
				var r_lo_y: Vector3 = (tp_pitch_rot * Vector3(-0.12, 0.08 + item_recoil * 0.24, -0.98)).normalized()
				var r_lo_tgt: Basis = _basis_from_y_and_hint_x(r_lo_y, Vector3(0.0, -1.0, 0.0))
				_blend_bone_toward_player_basis(skel, _idx_lower_arm_r, r_lo_tgt, aim_w, player_to_skel, skel_to_player)

			# Left hand shield guard raise
			if _block_blend > 0.02:
				var blk_w: float = _block_blend * tp_weight * 0.90
				var l_up_y: Vector3 = Vector3(0.12, -0.10, -0.98).normalized()
				var l_up_tgt: Basis = _basis_from_y_and_hint_x(l_up_y, Vector3(0.0, 0.0, -1.0))
				_blend_bone_toward_player_basis(skel, _idx_upper_arm_l, l_up_tgt, blk_w, player_to_skel, skel_to_player)
				var l_lo_y: Vector3 = Vector3(0.45, 0.35, -0.82).normalized()
				var l_lo_tgt: Basis = _basis_from_y_and_hint_x(l_lo_y, Vector3(0.0, 1.0, 0.0))
				_blend_bone_toward_player_basis(skel, _idx_lower_arm_l, l_lo_tgt, blk_w, player_to_skel, skel_to_player)

			# Tool / melee / shield-bash swing arc
			if swing_arc > 0.02:
				var sw_w: float = swing_arc * tp_weight * 0.92
				var sw_pitch: float = lerpf(-0.95, 0.85, clampf(item_swing, 0.0, 1.0))
				var sw_rot: Basis = Basis(Vector3.RIGHT, sw_pitch) * Basis(Vector3.UP, -0.25 * swing_arc)
				var sr_up_y: Vector3 = (sw_rot * Vector3(0.28, -0.15, -0.94)).normalized()
				_blend_bone_toward_player_basis(skel, _idx_upper_arm_r, _basis_from_y_and_hint_x(sr_up_y, Vector3(0.0, 0.0, 1.0)), sw_w, player_to_skel, skel_to_player)
				var sr_lo_y: Vector3 = (sw_rot * Vector3(-0.15, 0.42, -0.88)).normalized()
				_blend_bone_toward_player_basis(skel, _idx_lower_arm_r, _basis_from_y_and_hint_x(sr_lo_y, Vector3(0.0, -1.0, 0.0)), sw_w, player_to_skel, skel_to_player)

			# Throw wind-up (pull right arm up and back)
			if _throw_blend > 0.02:
				var tw_w: float = _throw_blend * tp_weight * 0.90
				var tr_up_y: Vector3 = Vector3(0.45, 0.72, 0.52).normalized()
				_blend_bone_toward_player_basis(skel, _idx_upper_arm_r, _basis_from_y_and_hint_x(tr_up_y, Vector3(0.0, 0.0, 1.0)), tw_w, player_to_skel, skel_to_player)


	func _apply_player_delta_rotation(
		skel: Skeleton3D,
		bone_idx: int,
		player_delta_basis: Basis,
		player_to_skel: Basis,
		skel_to_player: Basis
	) -> void:
		if bone_idx < 0:
			return
		var g_pose := skel.get_bone_global_pose(bone_idx)
		var cur_player_basis := (skel_to_player * g_pose.basis).orthonormalized()
		var new_player_basis := (player_delta_basis * cur_player_basis).orthonormalized()
		var new_skel_basis := (player_to_skel * new_player_basis).orthonormalized()
		_set_bone_global_basis(skel, bone_idx, new_skel_basis)


	func _blend_bone_toward_player_basis(
		skel: Skeleton3D,
		bone_idx: int,
		target_player_basis: Basis,
		weight: float,
		player_to_skel: Basis,
		skel_to_player: Basis
	) -> void:
		if bone_idx < 0 or weight <= 0.0001:
			return
		var g_pose := skel.get_bone_global_pose(bone_idx)
		var cur_player_basis := (skel_to_player * g_pose.basis).orthonormalized()
		var q_cur := cur_player_basis.get_rotation_quaternion()
		var q_tgt := target_player_basis.orthonormalized().get_rotation_quaternion()
		var q_blended := q_cur.slerp(q_tgt, clampf(weight, 0.0, 1.0))
		var new_skel_basis := (player_to_skel * Basis(q_blended)).orthonormalized()
		_set_bone_global_basis(skel, bone_idx, new_skel_basis)


	func _set_bone_global_basis(skel: Skeleton3D, bone_idx: int, new_skel_basis: Basis) -> void:
		var parent_idx := skel.get_bone_parent(bone_idx)
		var parent_basis := Basis.IDENTITY
		if parent_idx >= 0:
			parent_basis = skel.get_bone_global_pose(parent_idx).basis
		var local_basis := (parent_basis.inverse() * new_skel_basis).orthonormalized()
		skel.set_bone_pose_rotation(bone_idx, local_basis.get_rotation_quaternion())


	func _basis_from_y_and_hint_x(y_axis: Vector3, hint_x: Vector3) -> Basis:
		var y := y_axis.normalized()
		var z := hint_x.cross(y)
		if z.length_squared() < 0.0001:
			z = Vector3.FORWARD.cross(y)
		z = z.normalized()
		var x := y.cross(z).normalized()
		return Basis(x, y, z).orthonormalized()
