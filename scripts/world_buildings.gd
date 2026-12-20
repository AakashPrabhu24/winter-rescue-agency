extends Node3D

const MANIFEST_PATH := "res://data/building_replacements.json"

var _scene_cache: Dictionary = {}
var _replaced_node_count: int = 0
var _spawned_building_count: int = 0


func _ready() -> void:
	var world_root := get_parent().get_node_or_null("World")
	if world_root == null:
		push_warning("ReplacedBuildings: sibling 'World' node not found.")
		return
	apply_replacements(world_root)


func _norm_name(s: String) -> String:
	return s.replace(".", "_").replace("-", "_").replace(" ", "_").to_lower()


func _index_nodes(node: Node, lookup: Dictionary) -> void:
	var key := _norm_name(node.name)
	if not lookup.has(key):
		lookup[key] = []
	lookup[key].append(node)
	for ch in node.get_children():
		_index_nodes(ch, lookup)


func _disable_and_hide(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visible = false
	if node is Node3D:
		(node as Node3D).visible = false
	if node is CollisionObject3D:
		var co := node as CollisionObject3D
		co.collision_layer = 0
		co.collision_mask = 0
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	for ch in node.get_children():
		_disable_and_hide(ch)


func _load_building_scene(path: String) -> PackedScene:
	if _scene_cache.has(path):
		return _scene_cache[path] as PackedScene
	if not ResourceLoader.exists(path):
		push_warning("ReplacedBuildings: missing model " + path)
		return null
	var packed := load(path) as PackedScene
	_scene_cache[path] = packed
	return packed


func _add_trimesh_collision(root: Node3D) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	for mi in meshes:
		if mi.mesh == null:
			continue
		mi.create_trimesh_collision()


func _add_box_collision(root: Node3D) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	if meshes.is_empty():
		return
	var combined := AABB()
	var first := true
	var inv_root := root.global_transform.affine_inverse()
	for mi in meshes:
		if mi.mesh == null:
			continue
		var local_xform := inv_root * mi.global_transform
		var m_aabb := local_xform * mi.get_aabb()
		if first:
			combined = m_aabb
			first = false
		else:
			combined = combined.merge(m_aabb)
	if first or combined.size.length_squared() < 0.001:
		return
	var body := StaticBody3D.new()
	body.name = "BuildingCollider"
	var shape_node := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = combined.size
	shape_node.shape = box
	shape_node.position = combined.position + combined.size * 0.5
	body.add_child(shape_node)
	root.add_child(body)


func _collect_meshes(node: Node, out_list: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out_list.append(node as MeshInstance3D)
	for ch in node.get_children():
		_collect_meshes(ch, out_list)


func apply_replacements(world_root: Node) -> void:
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("ReplacedBuildings: manifest missing at " + MANIFEST_PATH)
		return
	var raw := FileAccess.get_file_as_string(MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ReplacedBuildings: invalid JSON manifest.")
		return
	var data: Dictionary = parsed

	# Index all nodes inside $World once for instant O(1) lookups
	var lookup: Dictionary = {}
	_index_nodes(world_root, lookup)

	# Hide legacy "WINTER RESCUE HQ" floating text so only the new illuminated "RESCUE AGENCY HQ" sign shows
	var sign_name := String(data.get("hq_sign_node", ""))
	if sign_name != "":
		var skey := _norm_name(sign_name)
		if lookup.has(skey):
			for n in lookup[skey]:
				_disable_and_hide(n)
				_replaced_node_count += 1

	# Hide extra removed buildings (e.g., flanking generic HQ side buildings)
	var extra_hide: Array = data.get("extra_hide_nodes", [])
	for en_v in extra_hide:
		var ekey := _norm_name(String(en_v))
		if lookup.has(ekey):
			for old_node in lookup[ekey]:
				_disable_and_hide(old_node)
				_replaced_node_count += 1
		var ecol_key := ekey + "_col"
		if lookup.has(ecol_key):
			for old_col in lookup[ecol_key]:
				_disable_and_hide(old_col)

	# Also disable any old StaticBody3D colliders whose names match replaced nodes
	var placements: Array = data.get("placements", [])
	for item_v in placements:
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_v
		var replace_list: Array = item.get("replace_nodes", [])
		for rn_v in replace_list:
			var rkey := _norm_name(String(rn_v))
			if lookup.has(rkey):
				for old_node in lookup[rkey]:
					_disable_and_hide(old_node)
					_replaced_node_count += 1
			# Also hide Godot auto-generated "-col" siblings if present
			var col_key := rkey + "_col"
			if lookup.has(col_key):
				for old_col in lookup[col_key]:
					_disable_and_hide(old_col)

		var model_path := String(item.get("model", ""))
		var packed := _load_building_scene(model_path)
		if packed == null:
			continue
		var inst := packed.instantiate() as Node3D
		if inst == null:
			continue
		inst.name = String(item.get("id", "Building"))
		var p: Array = item.get("pos", [0.0, 0.0, 0.0])
		inst.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		inst.rotation_degrees = Vector3(0.0, float(item.get("yaw_deg", 0.0)), 0.0)
		var sc := float(item.get("scale", 1.0))
		inst.scale = Vector3(sc, sc, sc)
		add_child(inst)

		var col_mode := String(item.get("collision", "box"))
		var is_hero := col_mode == "trimesh"
		var is_web: bool = OS.has_feature("web")
		var placed_meshes: Array[MeshInstance3D] = []
		_collect_meshes(inst, placed_meshes)
		for pmi in placed_meshes:
			var mn := String(pmi.name).to_lower()
			if not is_hero:
				pmi.visibility_range_end = 420.0 if is_web else 900.0
				if "door_wing" in mn or "window" in mn or "glass" in mn or "curb" in mn:
					pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				if "mullion" in mn or "glass" in mn or "rail_" in mn:
					pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if "lavender" in mn or "planter_grass" in mn or "grass" in mn or "bush" in mn:
					pmi.visible = false
					pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if is_web and ("rug" in mn or "art" in mn or "clock" in mn or "calendar" in mn or "magazine" in mn or "mug" in mn or "mouse" in mn or "keyboard" in mn or "tissue" in mn or "plant" in mn):
					pmi.visibility_range_end = 45.0
					pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		if is_hero:
			_open_hq_entrance_and_build_interior(inst)
			_add_trimesh_collision_excluding_doors(inst)
		else:
			_add_box_collision(inst)
		_spawned_building_count += 1

	print("ReplacedBuildings: hidden=%d old nodes, spawned=%d new buildings." % [_replaced_node_count, _spawned_building_count])


func _open_hq_entrance_and_build_interior(root: Node3D) -> void:
	# Upgraded jp_rescue_centre.glb now ships with its own real watertight Blender interior,
	# hinged open entry doors, transparent glass curtain walls, walkable staircase & Office Pack furniture!
	var dn := get_parent().get_node_or_null("DayNightSystem") as DayNightSystem
	var player := get_parent().get_node_or_null("Player") as Node3D
	var life_script: GDScript = load("res://scripts/hq_office_life.gd") as GDScript
	var life: Node = life_script.new()
	life.name = "HQOfficeLife"
	root.add_child(life)
	life.call("build", player, dn)


func _add_trimesh_collision_excluding_doors(root: Node3D) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	for mi in meshes:
		if mi.mesh == null:
			continue
		var mn := String(mi.name).to_lower()
		# Tone down emissive monitor screen materials so they glow crisp blue/teal instead of whiteout bloom
		for si in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(si)
			if mat is StandardMaterial3D:
				var mname := String(mat.resource_name).to_lower()
				if "hq_screen_map" in mname:
					var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					sm.albedo_color = Color(0.08, 0.32, 0.62, 1.0)
					sm.emission_enabled = true
					sm.emission = Color(0.14, 0.56, 0.92, 1.0)
					sm.emission_energy_multiplier = 0.65
					mi.set_surface_override_material(si, sm)
				elif "hq_screen_dash" in mname:
					var sd := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					sd.albedo_color = Color(0.06, 0.36, 0.44, 1.0)
					sd.emission_enabled = true
					sd.emission = Color(0.12, 0.72, 0.78, 1.0)
					sd.emission_energy_multiplier = 0.65
					mi.set_surface_override_material(si, sd)
				elif "hq_sign_glow" in mname:
					var sg := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					sg.emission_energy_multiplier = 1.4
					mi.set_surface_override_material(si, sg)
		# Make all glass panes non-colliding & clean architectural transparency;
		# skip tiny decorative furniture props for crisp FPS (walls, floors, stairs, desks collide!)
		if "glass" in mn or "door_entrance_open" in mn or "led_" in mn or "sign_" in mn or "rug" in mn or "art" in mn or "clock" in mn or "calendar" in mn or "magazine" in mn or "mug" in mn or "mouse" in mn or "keyboard" in mn or "tissue" in mn or "plant" in mn:
			if "glass" in mn:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				for si in range(mi.mesh.get_surface_count()):
					var bm := mi.get_active_material(si)
					if bm is StandardMaterial3D:
						var gm := (bm as StandardMaterial3D).duplicate() as StandardMaterial3D
						gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						gm.albedo_color.a = 0.20
						gm.roughness = 0.08
						mi.set_surface_override_material(si, gm)
			continue
		mi.create_trimesh_collision()
