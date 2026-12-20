extends RefCounted

const MODEL_PATH := "res://assets/models/characters/Hoodie Character.glb"


static func create(clip_hint: String = "Idle") -> Node3D:
	var packed := load(MODEL_PATH) as PackedScene
	if packed == null:
		return null
	var root := Node3D.new()
	var model := packed.instantiate() as Node3D
	if model == null:
		root.free()
		return null
	var bounds := AABB()
	var first := true
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mesh.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var current: Node = mesh
		while current != null and current != model:
			if current is Node3D:
				xf = (current as Node3D).transform * xf
			current = current.get_parent()
		var box: AABB = xf * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	if not first and bounds.size.y > 0.01:
		var factor := 1.72 / bounds.size.y
		root.scale = Vector3.ONE * factor
		model.position.y -= bounds.position.y
	root.add_child(model)
	for node in model.find_children("*", "AnimationPlayer", true, false):
		var player := node as AnimationPlayer
		var chosen := ""
		for clip in player.get_animation_list():
			if String(clip).to_lower().ends_with("|" + clip_hint.to_lower()):
				chosen = String(clip)
				break
		if chosen == "":
			for clip in player.get_animation_list():
				if String(clip).to_lower().ends_with("|idle"):
					chosen = String(clip)
					break
		if chosen != "":
			var anim := player.get_animation(chosen)
			anim.loop_mode = Animation.LOOP_LINEAR
			player.play(chosen, 0.2)
			break
	return root
