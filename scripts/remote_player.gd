class_name RemotePlayer
extends Node3D

## Lightweight interpolated 3D remote player avatar locked strictly to role model
## (Business Man.glb for "receptionist", Swat.glb for "rescuer").
## Supports smooth position/yaw lerping, locomotion AnimationPlayer clips,
## BoneAttachment3D held item visuals via ItemCatalog, WorldNameTag, and
## direct anchoring to RescueHeli (seat or RappelHook) / RescueCar.

const MODEL_RECEPTIONIST := "res://assets/models/characters/Business Man.glb"
const MODEL_RESCUER := "res://assets/models/characters/Swat.glb"

const HELI_SEAT_OFFSETS: Array[Vector3] = [
	Vector3(-0.48, 0.95, -2.05),
	Vector3(-0.72, 0.95, -1.05),
	Vector3(0.72, 0.95, -1.05),
]
const CAR_SEAT_OFFSET: Vector3 = Vector3(-0.42, 0.68, -0.32)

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

var _player_id: String = ""
var _player_name: String = "Responder"
var _role: String = "rescuer"

var _model: Node3D = null
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _attach_r: BoneAttachment3D = null
var _attach_l: BoneAttachment3D = null
var _held_mesh: Node3D = null
var _name_tag: Node3D = null

var _target_pos: Vector3 = Vector3.ZERO
var _target_yaw: float = 0.0
var _has_state: bool = false

var _anim_state: String = "idle"
var _equipped_item: String = ""
var _in_vehicle: String = ""
var _seat_idx: int = 0
var _rappelling: bool = false
var _rope_length: float = 0.0
var _current_clip: String = ""
var _crouch_drop_y: float = 0.0


func setup(p_id: String, p_name: String, p_role: String) -> void:
	_player_id = p_id
	_player_name = p_name if p_name.strip_edges() != "" else "Responder"
	_role = "receptionist" if p_role.to_lower() == "receptionist" else "rescuer"
	name = "RemotePlayer_%s" % _player_id

	_rebuild_character_model()
	_setup_name_tag()


func get_world_position() -> Vector3:
	return global_position


func get_player_id() -> String:
	return _player_id


func get_role() -> String:
	return _role


func apply_network_state(state: Dictionary) -> void:
	if state.has("pos"):
		var raw_pos: Variant = state.get("pos")
		if raw_pos is Array and (raw_pos as Array).size() >= 3:
			var arr: Array = raw_pos as Array
			_target_pos = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		elif raw_pos is Vector3:
			_target_pos = raw_pos as Vector3

	if state.has("yaw"):
		_target_yaw = float(state.get("yaw", _target_yaw))

	_anim_state = String(state.get("anim_state", _anim_state))
	_in_vehicle = String(state.get("in_vehicle", ""))
	_seat_idx = int(state.get("seat_idx", 0))
	_rappelling = bool(state.get("rappelling", false))
	_rope_length = float(state.get("rope_length", 0.0))

	var new_item: String = String(state.get("equipped_item", ""))
	if new_item != _equipped_item:
		_equipped_item = new_item
		_update_held_item()
	elif is_instance_valid(_held_mesh):
		_held_mesh.visible = (_in_vehicle == "" or _rappelling)

	if not _has_state:
		_has_state = true
		if _in_vehicle == "":
			global_position = _target_pos
			rotation.y = _target_yaw


func _process(delta: float) -> void:
	if _in_vehicle != "":
		if not _update_vehicle_anchor():
			_interpolate_free_position(delta)
	elif _has_state:
		_interpolate_free_position(delta)

	_update_animation(delta)


func _interpolate_free_position(delta: float) -> void:
	var dt: float = minf(maxf(delta, 0.0), 0.05)
	var dist: float = global_position.distance_to(_target_pos)
	if dist > 25.0 or not _has_state:
		global_position = _target_pos
		rotation.y = _target_yaw
	else:
		var t: float = 1.0 - exp(-14.0 * dt)
		global_position = global_position.lerp(_target_pos, t)
		rotation.y = lerp_angle(rotation.y, _target_yaw, t)


func _update_vehicle_anchor() -> bool:
	var root_node: Node = get_parent()
	if root_node == null and is_inside_tree():
		root_node = get_tree().current_scene
	if root_node == null:
		return false

	if _in_vehicle == "RescueHeli":
		var heli: Node3D = _find_scene_node(root_node, "RescueHeli")
		if heli == null:
			return false
		if _rappelling:
			var hook: Node3D = heli.get_node_or_null("RappelHook") as Node3D
			if hook and hook.visible:
				global_position = hook.global_position + Vector3(0.0, -0.55, 0.0)
			else:
				var winch: Node3D = heli.get_node_or_null("WinchAnchor") as Node3D
				var anchor: Vector3 = winch.global_position if winch else heli.to_global(Vector3(1.25, 1.52, -1.05))
				global_position = anchor + Vector3.DOWN * maxf(_rope_length, 0.5) + Vector3(0.0, -0.55, 0.0)
			rotation.y = heli.global_rotation.y
			return true
		var idx: int = clampi(_seat_idx, 0, HELI_SEAT_OFFSETS.size() - 1)
		global_position = heli.to_global(HELI_SEAT_OFFSETS[idx])
		rotation.y = heli.global_rotation.y
		return true

	if _in_vehicle == "RescueCar":
		var car: Node3D = _find_scene_node(root_node, "RescueCar")
		if car == null:
			return false
		var seat_off: Vector3 = CAR_SEAT_OFFSET
		var ent: Node = car.get("entity") as Node
		if ent:
			var ent_off: Variant = ent.get("seat_local_offset")
			if ent_off is Vector3:
				seat_off = ent_off as Vector3
		global_position = car.to_global(seat_off)
		rotation.y = car.global_rotation.y
		return true

	return false


func _find_scene_node(root_node: Node, target_name: String) -> Node3D:
	var direct: Node = root_node.get_node_or_null(target_name)
	if direct is Node3D:
		return direct as Node3D
	if is_inside_tree() and get_tree().current_scene:
		var from_curr: Node = get_tree().current_scene.get_node_or_null(target_name)
		if from_curr is Node3D:
			return from_curr as Node3D
	return null


func _resolve_model_path() -> String:
	if is_inside_tree():
		var gs: Node = get_node_or_null("/root/GameState")
		if gs and gs.has_method("get_locked_model_path"):
			return String(gs.call("get_locked_model_path", _role))
	return MODEL_RECEPTIONIST if _role == "receptionist" else MODEL_RESCUER


func _rebuild_character_model() -> void:
	if is_instance_valid(_model):
		remove_child(_model)
		_model.queue_free()
		_model = null

	var model_path: String = _resolve_model_path()
	if not ResourceLoader.exists(model_path):
		push_warning("RemotePlayer: missing model " + model_path)
		return

	var packed: PackedScene = load(model_path) as PackedScene
	if packed == null:
		return

	_model = packed.instantiate() as Node3D
	if _model == null:
		return
	_model.name = "CharacterModel"
	_model.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	add_child(_model)

	# Apply shaded character look matching RescueAINpc when available
	if ResourceLoader.exists("res://scripts/rescue_ai_npc.gd"):
		var npc_script: GDScript = load("res://scripts/rescue_ai_npc.gd") as GDScript
		if npc_script and npc_script.has_method("apply_shaded_character_look"):
			npc_script.call("apply_shaded_character_look", _model, null)

	_anim_player = _find_animation_player(_model)
	_skeleton = _find_skeleton(_model)
	_configure_animations()
	_ensure_bone_attachments()
	_update_held_item()


func _configure_animations() -> void:
	if _anim_player == null:
		return
	if _anim_player.has_animation_library(""):
		var orig_lib: AnimationLibrary = _anim_player.get_animation_library("")
		var dup_lib: AnimationLibrary = orig_lib.duplicate(true) as AnimationLibrary
		_anim_player.remove_animation_library("")
		_anim_player.add_animation_library("", dup_lib)

	for clip_name in _anim_player.get_animation_list():
		var clip_s: String = String(clip_name)
		var anim: Animation = _anim_player.get_animation(clip_name)
		if anim == null:
			continue
		if clip_s in LOCOMOTION_LOOP_CLIPS or ("Idle" in clip_s or "Walk" in clip_s or "Run" in clip_s):
			anim.loop_mode = Animation.LOOP_LINEAR

	_play_clip_matching(["CharacterArmature|Idle", "Idle_Neutral", "Idle"])


func _setup_name_tag() -> void:
	var tag_script: Script = null
	if ResourceLoader.exists("res://scripts/world_name_tag.gd"):
		tag_script = preload("res://scripts/world_name_tag.gd")
	if tag_script == null:
		return

	if is_instance_valid(_name_tag):
		_name_tag.queue_free()

	_name_tag = tag_script.new() as Node3D
	if _name_tag == null:
		return
	_name_tag.name = "WorldNameTag"
	_name_tag.position = Vector3(0.0, 2.25, 0.0)
	add_child(_name_tag)

	if _name_tag.has_method("configure_multiplayer_player"):
		_name_tag.call("configure_multiplayer_player", _player_name, _role)
	elif _name_tag.has_method("configure"):
		var role_label: String = "Receptionist" if _role == "receptionist" else "Rescuer"
		var accent: Color = Color(0.98, 0.72, 0.24, 1.0) if _role == "receptionist" else Color(0.38, 0.88, 1.0, 1.0)
		_name_tag.call("configure", "%s [%s]" % [_player_name, role_label], "", accent, 99999.0, 99999.0, false, true, false, true)


func _ensure_bone_attachments() -> void:
	if _skeleton == null:
		return
	var right_bone: String = _pick_existing_bone(_skeleton, ["Wrist.R", "Hand.R", "RightHandBone", "LowerArm.R"])
	var left_bone: String = _pick_existing_bone(_skeleton, ["Wrist.L", "Hand.L", "LeftHandBone", "LowerArm.L"])

	if is_instance_valid(_attach_r):
		_attach_r.queue_free()
	if is_instance_valid(_attach_l):
		_attach_l.queue_free()

	_attach_r = BoneAttachment3D.new()
	_attach_r.name = "RemoteItemAttachR"
	if right_bone != "":
		_attach_r.bone_name = right_bone
	_skeleton.add_child(_attach_r)

	_attach_l = BoneAttachment3D.new()
	_attach_l.name = "RemoteItemAttachL"
	if left_bone != "":
		_attach_l.bone_name = left_bone
	_skeleton.add_child(_attach_l)


func _update_held_item() -> void:
	if is_instance_valid(_held_mesh):
		if _held_mesh.get_parent():
			_held_mesh.get_parent().remove_child(_held_mesh)
		_held_mesh.queue_free()
	_held_mesh = null

	if _equipped_item == "" or _skeleton == null:
		return

	var info: Dictionary = ItemCatalog.get_item(_equipped_item)
	if info.is_empty():
		return

	var is_left: bool = ItemCatalog.is_left_hand_item(_equipped_item)
	var target_attach: BoneAttachment3D = _attach_l if is_left else _attach_r
	if not is_instance_valid(target_attach):
		return

	var mesh_node: Node3D = ItemCatalog.load_mesh_instance(_equipped_item)
	if mesh_node == null:
		return

	ItemCatalog.normalize_item_scale(mesh_node, _equipped_item)
	var grip: Dictionary = ItemCatalog.get_grip_tp(_equipped_item)
	mesh_node.position = grip.get("grip_pos", Vector3.ZERO) as Vector3
	mesh_node.rotation_degrees = grip.get("grip_rot", Vector3.ZERO) as Vector3
	mesh_node.scale = mesh_node.scale * float(grip.get("grip_scale", 1.0))
	mesh_node.visible = (_in_vehicle == "" or _rappelling)
	target_attach.add_child(mesh_node)
	_held_mesh = mesh_node


func _update_animation(delta: float) -> void:
	if _model:
		var target_drop: float = -0.36 if (_anim_state == "crouch_idle" or _anim_state == "crouch_move") else 0.0
		_crouch_drop_y = lerpf(_crouch_drop_y, target_drop, 1.0 - exp(-12.0 * minf(maxf(delta, 0.0), 0.05)))
		_model.position.y = _crouch_drop_y

	if _anim_player == null:
		return

	if _in_vehicle != "" and not _rappelling:
		_play_clip_matching(["CharacterArmature|Idle_Neutral", "CharacterArmature|Idle", "Idle"])
		return

	match _anim_state:
		"walk":
			_play_clip_matching(["CharacterArmature|Walk", "Walk", "CharacterArmature|Run"])
		"run":
			_play_clip_matching(["CharacterArmature|Run", "Run", "CharacterArmature|Walk"])
		"run_back":
			_play_clip_matching(["CharacterArmature|Run_Back", "Run_Back", "CharacterArmature|Walk"])
		"run_left":
			_play_clip_matching(["CharacterArmature|Run_Left", "Run_Left", "CharacterArmature|Walk"])
		"run_right":
			_play_clip_matching(["CharacterArmature|Run_Right", "Run_Right", "CharacterArmature|Walk"])
		"crouch_move":
			_play_clip_matching(["CharacterArmature|Walk", "Walk"])
		"crouch_idle":
			_play_clip_matching(["CharacterArmature|Idle_Neutral", "CharacterArmature|Idle", "Idle"])
		"jump", "fall":
			_play_clip_matching(["CharacterArmature|Jump", "Jump", "CharacterArmature|Idle"])
		_:
			if _equipped_item != "":
				_play_clip_matching(["CharacterArmature|Idle_Gun", "CharacterArmature|Idle", "Idle_Neutral", "Idle"])
			else:
				_play_clip_matching(["CharacterArmature|Idle", "Idle_Neutral", "Idle"])


func _play_clip_matching(candidates: Array[String]) -> void:
	if _anim_player == null:
		return
	var all_clips: PackedStringArray = _anim_player.get_animation_list()
	for target in candidates:
		if _anim_player.has_animation(target):
			if _current_clip != target:
				_current_clip = target
				_anim_player.play(target, 0.18)
			return
	for target in candidates:
		for clip in all_clips:
			if target in String(clip):
				var clip_s: String = String(clip)
				if _current_clip != clip_s:
					_current_clip = clip_s
					_anim_player.play(clip_s, 0.18)
				return


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for ch in node.get_children():
		var found: AnimationPlayer = _find_animation_player(ch)
		if found:
			return found
	return null


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for ch in node.get_children():
		var found: Skeleton3D = _find_skeleton(ch)
		if found:
			return found
	return null


func _pick_existing_bone(skel: Skeleton3D, candidates: Array[String]) -> String:
	for opt in candidates:
		if skel.find_bone(opt) >= 0:
			return opt
	return ""
