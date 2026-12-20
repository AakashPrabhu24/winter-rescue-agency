extends RefCounted

## Poses the shared character rig in a chair. The imported characters have no sit clip.

static func apply(model: Node3D, forward_world: Vector3) -> void:
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return
	for player in model.find_children("*", "AnimationPlayer", true, false):
		(player as AnimationPlayer).stop(true)
	var skeleton := skeletons[0] as Skeleton3D
	skeleton.reset_bone_poses()
	var inv_basis := skeleton.global_basis.orthonormalized().inverse()
	var forward := (inv_basis * forward_world).normalized()
	var up := (inv_basis * Vector3.UP).normalized()
	for side in [".L", ".R"]:
		var thigh := skeleton.find_bone("UpperLeg" + side)
		var shin := skeleton.find_bone("LowerLeg" + side)
		var foot := skeleton.find_bone("Foot" + side)
		if thigh < 0 or shin < 0 or foot < 0:
			continue
		_align_bone(skeleton, thigh, shin, (forward - up * 0.06).normalized())
		_align_bone(skeleton, shin, foot, -up)
		# The imported feet are parented to the rig root. Move them to the ankles.
		var shin_rest := skeleton.get_bone_global_rest(shin).origin
		var foot_rest := skeleton.get_bone_global_rest(foot)
		var length := shin_rest.distance_to(foot_rest.origin)
		var ankle := skeleton.get_bone_global_pose(shin).origin - up * length
		var parent := skeleton.get_bone_parent(foot)
		var parent_pose := skeleton.get_bone_global_pose(parent) if parent >= 0 else Transform3D.IDENTITY
		skeleton.set_bone_pose_position(foot, parent_pose.affine_inverse() * ankle)
		var foot_rot := foot_rest.basis.orthonormalized().get_rotation_quaternion()
		var parent_rot := parent_pose.basis.orthonormalized().get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(foot, parent_rot.inverse() * foot_rot)
		var arm := skeleton.find_bone("UpperArm" + side)
		var elbow := skeleton.find_bone("LowerArm" + side)
		var wrist := skeleton.find_bone("Wrist" + side)
		if arm >= 0 and elbow >= 0 and wrist >= 0:
			var lateral := forward.cross(up).normalized() * (1.0 if side == ".L" else -1.0)
			_align_bone(skeleton, arm, elbow, (forward * 0.55 - up * 0.78 + lateral * 0.2).normalized())
			_align_bone(skeleton, elbow, wrist, (forward - up * 0.12).normalized())


static func _align_bone(skeleton: Skeleton3D, bone: int, tip: int, target: Vector3) -> void:
	var rest := skeleton.get_bone_global_rest(bone)
	var direction := (skeleton.get_bone_global_rest(tip).origin - rest.origin).normalized()
	if direction.length_squared() < 0.5:
		return
	var correction := Quaternion(direction, target)
	var desired := correction * rest.basis.orthonormalized().get_rotation_quaternion()
	var parent := skeleton.get_bone_parent(bone)
	var parent_rot := Quaternion.IDENTITY
	if parent >= 0:
		parent_rot = skeleton.get_bone_global_pose(parent).basis.orthonormalized().get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(bone, parent_rot.inverse() * desired)
