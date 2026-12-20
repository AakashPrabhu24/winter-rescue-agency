extends Node3D

const MANIFEST_PATH := "res://data/building_replacements.json"

var _scene_cache: Dictionary = {}
var _replaced_node_count: int = 0
var _spawned_building_count: int = 0
var _hq_root: Node3D = null


func get_hq_root() -> Node3D:
	return _hq_root


func get_hq_anchor(anchor_name: String, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if is_instance_valid(_hq_root):
		var a := _hq_root.find_child(anchor_name, true, false) as Node3D
		if a:
			return a.global_position
	return fallback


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
				pmi.set_meta("opt_kind", "hq_ext")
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
					pmi.set_meta("opt_kind", "clutter")
					pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		if is_hero:
			_hq_root = inst
			_open_hq_entrance_and_build_interior(inst)
			_add_trimesh_collision_excluding_doors(inst)
		else:
			_add_box_collision(inst)
			if String(inst.name).begins_with("TownHome_"):
				_build_town_home_path(inst)
		_spawned_building_count += 1

	print("ReplacedBuildings: hidden=%d old nodes, spawned=%d new buildings." % [_replaced_node_count, _spawned_building_count])


func _build_town_home_path(home: Node3D) -> void:
	var home_pos: Vector3 = home.global_position
	var closest_road := Vector3.ZERO
	var closest_distance := INF
	for hz_v in [292.0, 421.2, 550.0, 664.2]:
		var candidate := Vector3(clampf(home_pos.x, 42.0, 622.0), home_pos.y, float(hz_v))
		var d := Vector2(candidate.x - home_pos.x, candidate.z - home_pos.z).length_squared()
		if d < closest_distance:
			closest_distance = d
			closest_road = candidate
	for vx_v in [70.0, 210.0, 350.0, 490.0]:
		var candidate := Vector3(float(vx_v), home_pos.y, clampf(home_pos.z, 188.0, 705.0))
		var d := Vector2(candidate.x - home_pos.x, candidate.z - home_pos.z).length_squared()
		if d < closest_distance:
			closest_distance = d
			closest_road = candidate
	if closest_distance < 4.0 or closest_distance > 10500.0:
		return

	var toward_road := Vector3(closest_road.x - home_pos.x, 0.0, closest_road.z - home_pos.z).normalized()
	var support_distance := 8.0
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(home, meshes)
	var root_inverse := home.global_transform.affine_inverse()
	var combined := AABB()
	var has_bounds := false
	for mesh_node in meshes:
		if mesh_node.mesh == null:
			continue
		var local_box: AABB = root_inverse * mesh_node.global_transform * mesh_node.get_aabb()
		if not has_bounds:
			combined = local_box
			has_bounds = true
		else:
			combined = combined.merge(local_box)
	if has_bounds:
		var local_dir: Vector3 = home.global_basis.inverse() * toward_road
		support_distance = absf(local_dir.x) * combined.size.x * 0.5 + absf(local_dir.z) * combined.size.z * 0.5

	var start := home_pos + toward_road * (support_distance + 0.8)
	var road_edge := closest_road - toward_road * 5.4
	var finish := Vector3(road_edge.x, _path_ground_y(road_edge), road_edge.z)
	start.y = _path_ground_y(start)
	if start.distance_to(finish) < 2.5:
		return
	var side := Vector3(-toward_road.z, 0.0, toward_road.x)
	var bend := start.lerp(finish, 0.52) + side * (2.0 if int(home.name.right(2)) % 2 == 0 else -2.0)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.34, 0.39, 0.44)
	mat.roughness = 0.96
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_width := 0.95
	var previous_left := Vector3.ZERO
	var previous_right := Vector3.ZERO
	for i in range(13):
		var t := float(i) / 12.0
		var one_minus := 1.0 - t
		var p := start * (one_minus * one_minus) + bend * (2.0 * one_minus * t) + finish * (t * t)
		p.y = lerpf(start.y, finish.y, t) + 0.075
		var tangent := (bend * (2.0 * one_minus) + (finish - start) * t) - (start * one_minus + bend * t)
		tangent.y = 0.0
		var across := Vector3(-tangent.z, 0.0, tangent.x).normalized() * half_width
		var left := p - across
		var right := p + across
		if i > 0:
			surface.add_vertex(to_local(previous_left))
			surface.add_vertex(to_local(previous_right))
			surface.add_vertex(to_local(left))
			surface.add_vertex(to_local(previous_right))
			surface.add_vertex(to_local(right))
			surface.add_vertex(to_local(left))
		previous_left = left
		previous_right = right
	surface.generate_normals()
	var path_mesh := MeshInstance3D.new()
	path_mesh.name = String(home.name) + "_Footpath"
	path_mesh.mesh = surface.commit()
	path_mesh.material_override = mat
	path_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	path_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(path_mesh)


func _path_ground_y(pos: Vector3) -> float:
	if not is_inside_tree():
		return pos.y
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 14.0, pos - Vector3.UP * 18.0, 1)
	query.collide_with_areas = false
	var hit := space.intersect_ray(query)
	if hit.has("position"):
		return (hit["position"] as Vector3).y
	return pos.y


func _open_hq_entrance_and_build_interior(root: Node3D) -> void:
	# Upgraded HQ v3 ships with its own watertight Blender 2-story + Rooftop Helipad interior,
	# real slab cutouts, smooth sloped stair ramp colliders, 91 real Office Pack instances & 35 anchors!
	var dn := get_parent().get_node_or_null("DayNightSystem") as DayNightSystem
	var player := get_parent().get_node_or_null("Player") as Node3D
	var life_script: GDScript = load("res://scripts/hq_office_life.gd") as GDScript
	var life: Node = life_script.new()
	life.name = "HQOfficeLife"
	root.add_child(life)
	life.call("build", player, dn, root)


func _add_trimesh_collision_excluding_doors(root: Node3D) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(root, meshes)
	for mi in meshes:
		if mi.mesh == null:
			continue
		var mn := String(mi.name).to_lower()
		# Widen the entry landing in front of Stair2 (helipad staircase) by trimming the east
		# portion of Int_F2_Dispatch_N (x=10.0..13.75), opening a 3.75m walkthrough straight
		# from Floor 2 / Dispatch Room onto the bottom step of the rooftop helipad stairs!
		if mn == "int_f2_dispatch_n":
			mi.scale.x *= 0.595
			mi.position.x -= 1.875
			mi.create_trimesh_collision()
			continue
		# Hide emissive ceiling LED strips that clip right across Stair1 / stairwell view.
		if mn in ["led_f2_-0.5_-4.5", "led_f2_-0_5_-4_5", "led_f1_-0.5_4.0", "led_f1_-0_5_4_0"]:
			mi.visible = false
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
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
		# Make invisible smooth sloped stair ramp colliders (-colonly) collide cleanly without rendering
		if mn.ends_with("_colonly") or "colonly" in mn:
			mi.visible = false
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.create_trimesh_collision()
			continue
		# Skip visible stair steps so player glides smoothly on the invisible sloped ramp colliders
		if "_step_" in mn:
			continue
		# Strip trimesh collisions, shadows, and add tight distance culling on heavy HQ furniture & clutter
		# (e.g. 13.7k-vert Office Phone, 12x 4.1k-vert OfficeChairs, 4.2k-vert Calendar, tiny desk props).
		var is_small_clutter := ("phone" in mn or "calendar" in mn or "mug" in mn or "cup" in mn or "soda" in mn or "mouse" in mn or "keyboard" in mn or "tissue" in mn or "pen" in mn or "pencil" in mn or "scissor" in mn or "paper" in mn or "folder" in mn or "binder" in mn or "book" in mn or "magazine" in mn or "clock" in mn or "art" in mn or "eraser" in mn or "plant" in mn or "laptop" in mn or "speaker" in mn or "lamp" in mn or "trash" in mn or "bin" in mn or "note" in mn)
		var is_furniture := ("chair" in mn or "desk" in mn or "sofa" in mn or "couch" in mn or "table" in mn or "cabinet" in mn or "whiteboard" in mn or "monitor" in mn or "rug" in mn or "sign_" in mn)
		var is_web := OS.has_feature("web")
		if is_small_clutter or is_furniture:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = (16.0 if is_web else 22.0) if is_small_clutter else (26.0 if is_web else 40.0)
			mi.set_meta("opt_kind", "clutter" if is_small_clutter else "furniture")
			# Only skip trimesh collider on non-structural props & chairs; keep floor/walls/stairs solid!
			continue
		if "glass" in mn or "door_entrance_open" in mn or "led_" in mn or "helipad_h_" in mn or "helipad_circle" in mn or "helipad_beacon" in mn:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if "glass" in mn:
				mi.visibility_range_end = 75.0 if is_web else 140.0
				mi.set_meta("opt_kind", "glass")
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
