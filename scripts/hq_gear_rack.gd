class_name HQGearRack
extends Node3D

## Organized Rescue Agency Tool Room / Warehouse bay near HQ entrance.
## Tools are mounted neatly on wall pegboard racks and labeled storage shelves/chests
## with ZERO floating WorldNameTags. Provides find_nearest_rack_item() for clean [E] pickup.

const ItemCatalogScript := preload("res://scripts/item_catalog.gd")
const PickupableItemScript := preload("res://scripts/pickupable_item.gd")

var spawned_items: Array[Node] = []
var wall_slots: Array[Dictionary] = []
var tool_room_origin: Vector3 = Vector3.ZERO

const ROOM_WIDTH: float = 5.6
const ROOM_DEPTH: float = 1.6
const ROOM_HEIGHT: float = 2.6


func build(world_parent: Node, hq_root: Node3D = null) -> void:
	tool_room_origin = global_position
	spawned_items.clear()
	wall_slots.clear()

	var hook_mat := StandardMaterial3D.new()
	hook_mat.albedo_color = Color(0.68, 0.72, 0.78)
	hook_mat.metallic = 0.85
	hook_mat.roughness = 0.30

	# Mount ONLY our curated 11 tools + 1 Rifle Ammo directly onto exported Blender pegboard anchors,
	# rotated FLAT parallel to the pegboard face and pushed cleanly off the wall so ZERO clipping occurs!
	var ids: Array[String] = ItemCatalogScript.get_all_ids()
	for i in range(ids.size()):
		var item_id: String = ids[i]
		var slot_idx: int = i + 1
		var slot_name: String = "Anchor_ToolSlot_%02d" % slot_idx
		var slot_node: Node3D = hq_root.find_child(slot_name, true, false) as Node3D if hq_root else null
		if slot_node:
			# Slots 1..8 sit on West pegboard (facing +X into room); Slots 9..16 on North pegboard (facing +Z in Godot)
			var is_west: bool = (slot_idx <= 8)
			var mount_yaw: float = 90.0 if is_west else 0.0
			var normal: Vector3 = Vector3(1.0, 0.0, 0.0) if is_west else Vector3(0.0, 0.0, 1.0)
			var mount_pos: Vector3 = slot_node.global_position + normal * 0.11

			# Small metallic peg hook protruding from pegboard behind the tool
			var hook := MeshInstance3D.new()
			var bm := BoxMesh.new()
			if item_id == "rifle_ammo":
				bm.size = Vector3(0.32, 0.03, 0.24)
			else:
				bm.size = Vector3(0.04, 0.03, 0.16)
			bm.material = hook_mat
			hook.mesh = bm
			world_parent.add_child(hook)
			hook.global_position = slot_node.global_position + normal * (0.10 if item_id == "rifle_ammo" else 0.05) + Vector3(0.0, -0.09 if item_id == "rifle_ammo" else 0.0, 0.0)
			hook.global_rotation_degrees = Vector3(0.0, mount_yaw, 0.0)

			var item: RigidBody3D = PickupableItemScript.new()
			world_parent.add_child(item)
			item.setup(item_id, true)
			# Offset ammo box up slightly onto ledge; push flat tools cleanly off the pegboard front face
			var item_offset: Vector3 = Vector3(0.0, 0.04, 0.0) if item_id == "rifle_ammo" else normal * 0.03
			item.global_position = mount_pos + item_offset
			# Most Weapons Pack 002 GLBs lie flat in XZ (thin Y): rotate X=90 so broad silhouette faces room!
			var mount_rot_local := Vector3(90.0, 0.0, 0.0)
			if item_id == "rifle":
				mount_rot_local = Vector3(90.0, 90.0, 0.0)
			elif item_id == "rifle_ammo":
				mount_rot_local = Vector3.ZERO
			var b := Basis.from_euler(Vector3(0.0, deg_to_rad(mount_yaw), 0.0)) * Basis.from_euler(Vector3(deg_to_rad(mount_rot_local.x), deg_to_rad(mount_rot_local.y), deg_to_rad(mount_rot_local.z)))
			item.global_basis = b
			spawned_items.append(item)
			wall_slots.append({
				"slot_idx": slot_idx,
				"pos": mount_pos,
				"normal": normal,
				"mount_yaw": mount_yaw,
				"item_ref": item,
				"preferred_id": item_id,
			})
		else:
			_spawn_item_at(world_parent, item_id, Vector3(-2.2 + float(i % 6) * 0.85, 1.85 if i < 6 else 1.15, 0.0), Vector3.ZERO)

	_build_rifle_ammo_table(world_parent)

	print("[HQGearRack] Mounted %d curated items flat against Blender HQ Tool Room pegboards (zero clipping)." % spawned_items.size())


func _build_rifle_ammo_table(world_parent: Node) -> void:
	# Use the user's Office Pack table beside the weapon bay as a clear ammo
	# resupply point, with two frozen, individually collectible rifle ammo cases.
	var table_scene := load("res://assets/models/office_pack/Table.glb") as PackedScene
	if table_scene:
		var table := table_scene.instantiate() as Node3D
		if table:
			table.name = "RifleAmmoTable"
			table.scale = Vector3.ONE * 0.9
			world_parent.add_child(table)
			table.global_position = tool_room_origin + Vector3(-1.9, 0.61, -4.1)

	for i in range(2):
		var ammo: RigidBody3D = PickupableItemScript.new()
		world_parent.add_child(ammo)
		ammo.setup("rifle_ammo", true)
		ammo.global_position = tool_room_origin + Vector3(-2.25 + float(i) * 0.7, 1.12, -4.1)
		spawned_items.append(ammo)


func find_nearest_empty_wall_slot(pos: Vector3, max_dist: float = 2.6) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = max_dist
	for i in range(wall_slots.size()):
		var slot: Dictionary = wall_slots[i]
		var ref_v: Variant = slot.get("item_ref", null)
		var slot_pos: Vector3 = slot["pos"] as Vector3
		var occupied: bool = false
		if ref_v != null and is_instance_valid(ref_v):
			var rn := ref_v as Node3D
			if rn != null and rn.global_position.distance_to(slot_pos) <= 0.65:
				occupied = true
		elif ref_v != null:
			slot["item_ref"] = null
			wall_slots[i] = slot
		if occupied:
			continue
		var d: float = slot_pos.distance_to(pos)
		if d < best_d:
			best_d = d
			best = slot
	return best


func place_item_on_slot(slot_idx: int, item_id: String, world_parent: Node) -> Node:
	for i in range(wall_slots.size()):
		var slot: Dictionary = wall_slots[i]
		if int(slot["slot_idx"]) != slot_idx:
			continue
		var normal: Vector3 = slot["normal"] as Vector3
		var mount_yaw: float = float(slot["mount_yaw"])
		var mount_pos: Vector3 = slot["pos"] as Vector3
		var item: RigidBody3D = PickupableItemScript.new()
		world_parent.add_child(item)
		item.setup(item_id, true)
		var item_offset: Vector3 = Vector3(0.0, 0.04, 0.0) if item_id == "rifle_ammo" else normal * 0.03
		item.global_position = mount_pos + item_offset
		var mount_rot_local := Vector3(90.0, 0.0, 0.0)
		if item_id == "rifle":
			mount_rot_local = Vector3(90.0, 90.0, 0.0)
		elif item_id == "rifle_ammo":
			mount_rot_local = Vector3.ZERO
		var b := Basis.from_euler(Vector3(0.0, deg_to_rad(mount_yaw), 0.0)) * Basis.from_euler(Vector3(deg_to_rad(mount_rot_local.x), deg_to_rad(mount_rot_local.y), deg_to_rad(mount_rot_local.z)))
		item.global_basis = b
		slot["item_ref"] = item
		wall_slots[i] = slot
		spawned_items.append(item)
		return item
	return null


func find_nearest_rack_item(pos: Vector3, max_dist: float = 2.6) -> Node:
	var best: Node = null
	var best_d: float = max_dist
	var valid_items: Array[Node] = []
	for item in spawned_items:
		if not is_instance_valid(item):
			continue
		if not (item is Node3D):
			continue
		var n3 := item as Node3D
		valid_items.append(item)
		# Only consider items still resting near the tool room footprint
		if n3.global_position.distance_to(global_position) > 10.5:
			continue
		var d: float = n3.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = item
	spawned_items = valid_items
	return best


func get_tool_room_center() -> Vector3:
	return global_position + Vector3(0.0, 1.2, 0.0)


func _spawn_item_at(world_parent: Node, item_id: String, local_pos: Vector3, local_rot: Vector3) -> void:
	var item: RigidBody3D = PickupableItemScript.new()
	world_parent.add_child(item)
	item.setup(item_id, true)
	item.global_position = to_global(local_pos)
	item.global_rotation = global_rotation + local_rot
	spawned_items.append(item)


func _mount_rack_hook(local_pos: Vector3, mat: Material) -> void:
	var hook := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 0.04, 0.14)
	bm.material = mat
	hook.mesh = bm
	hook.position = local_pos
	add_child(hook)


func _build_tool_room_shell(floor_mat: Material, wall_mat: Material, steel_mat: Material, accent_mat: Material, strip_mat: Material) -> void:
	var shell := StaticBody3D.new()
	shell.collision_layer = 1
	add_child(shell)

	# Concrete floor pad
	_add_solid_box(shell, Vector3(0.0, 0.06, 0.0), Vector3(ROOM_WIDTH, 0.12, ROOM_DEPTH), floor_mat)
	# Back wall
	_add_solid_box(shell, Vector3(0.0, ROOM_HEIGHT * 0.5, -ROOM_DEPTH * 0.5 + 0.10), Vector3(ROOM_WIDTH, ROOM_HEIGHT, 0.20), wall_mat)
	# Left & Right side walls (open front so player walks straight in)
	_add_solid_box(shell, Vector3(-ROOM_WIDTH * 0.5 + 0.10, ROOM_HEIGHT * 0.5, 0.0), Vector3(0.20, ROOM_HEIGHT, ROOM_DEPTH), wall_mat)
	_add_solid_box(shell, Vector3(ROOM_WIDTH * 0.5 - 0.10, ROOM_HEIGHT * 0.5, 0.0), Vector3(0.20, ROOM_HEIGHT, ROOM_DEPTH), wall_mat)
	# Canopy roof overhang
	_add_solid_box(shell, Vector3(0.0, ROOM_HEIGHT + 0.08, 0.25), Vector3(ROOM_WIDTH + 0.5, 0.16, ROOM_DEPTH + 0.9), steel_mat)
	# Amber agency fascia stripe along front roof edge
	_add_decor_box(Vector3(0.0, ROOM_HEIGHT - 0.02, ROOM_DEPTH * 0.5 + 0.68), Vector3(ROOM_WIDTH + 0.52, 0.12, 0.06), accent_mat)

	# Flush interior fascia sign (physical wall plaque, NOT a floating billboard)
	var sign_lbl := Label3D.new()
	sign_lbl.text = "TOOL ROOM · EQUIPMENT BAY"
	sign_lbl.font_size = 44
	sign_lbl.pixel_size = 0.0045
	sign_lbl.modulate = Color(1.0, 0.94, 0.82)
	sign_lbl.outline_modulate = Color(0.08, 0.09, 0.12)
	sign_lbl.outline_size = 6
	sign_lbl.position = Vector3(0.0, ROOM_HEIGHT - 0.24, ROOM_DEPTH * 0.5 + 0.72)
	add_child(sign_lbl)

	# Ceiling light fixture strips
	for lx in [-2.8, 0.0, 2.8]:
		_add_decor_box(Vector3(lx, ROOM_HEIGHT - 0.05, -0.3), Vector3(1.8, 0.05, 0.14), strip_mat)

	# Front corner steel support posts
	for sx in [-1.0, 1.0]:
		_add_solid_box(shell, Vector3(sx * (ROOM_WIDTH * 0.5 - 0.12), ROOM_HEIGHT * 0.5, ROOM_DEPTH * 0.5 - 0.12), Vector3(0.18, ROOM_HEIGHT, 0.18), steel_mat)


func _build_pegboard_bay(pos: Vector3, size: Vector3, peg_mat: Material, frame_mat: Material, accent_mat: Material, label_text: String) -> void:
	_add_decor_box(pos, size, peg_mat)
	# Frame rails
	_add_decor_box(pos + Vector3(0.0, size.y * 0.5 + 0.04, 0.02), Vector3(size.x + 0.12, 0.08, 0.10), frame_mat)
	_add_decor_box(pos + Vector3(0.0, -size.y * 0.5 - 0.04, 0.02), Vector3(size.x + 0.12, 0.08, 0.10), frame_mat)
	_add_decor_box(pos + Vector3(-size.x * 0.5 - 0.04, 0.0, 0.02), Vector3(0.08, size.y + 0.12, 0.10), frame_mat)
	_add_decor_box(pos + Vector3(size.x * 0.5 + 0.04, 0.0, 0.02), Vector3(0.08, size.y + 0.12, 0.10), frame_mat)
	# Accent header bar + flush plaque text
	_add_decor_box(pos + Vector3(0.0, size.y * 0.5 + 0.17, 0.03), Vector3(size.x * 0.92, 0.18, 0.04), accent_mat)

	var lbl := Label3D.new()
	lbl.text = label_text
	lbl.font_size = 34
	lbl.pixel_size = 0.0036
	lbl.modulate = Color(0.08, 0.09, 0.11)
	lbl.position = pos + Vector3(0.0, size.y * 0.5 + 0.17, 0.06)
	add_child(lbl)


func _build_shield_rack(pos: Vector3, steel_mat: Material, wood_mat: Material, accent_mat: Material) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	add_child(body)
	_add_solid_box(body, Vector3(0.0, 0.22, 0.0), Vector3(0.66, 0.44, 3.0), wood_mat)
	_add_decor_box(pos + Vector3(-0.24, 1.35, 0.0), Vector3(0.08, 1.9, 3.0), steel_mat)
	_add_decor_box(pos + Vector3(-0.20, 2.38, 0.0), Vector3(0.06, 0.18, 2.2), accent_mat)

	var lbl := Label3D.new()
	lbl.text = "SHIELDS"
	lbl.font_size = 32
	lbl.pixel_size = 0.0036
	lbl.modulate = Color(0.08, 0.09, 0.11)
	lbl.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	lbl.position = pos + Vector3(-0.16, 2.38, 0.0)
	add_child(lbl)


func _build_ammo_shelf_unit(pos: Vector3, steel_mat: Material, wood_mat: Material, chest_mat: Material, accent_mat: Material) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	add_child(body)

	# Bottom closed storage chest
	_add_solid_box(body, Vector3(0.0, 0.40, 0.0), Vector3(0.78, 0.80, 2.8), chest_mat)
	# Mid & top wood shelves
	_add_solid_box(body, Vector3(0.0, 0.90, 0.0), Vector3(0.76, 0.06, 2.8), wood_mat)
	_add_solid_box(body, Vector3(0.0, 1.38, 0.0), Vector3(0.76, 0.06, 2.8), wood_mat)
	_add_solid_box(body, Vector3(0.0, 1.88, 0.0), Vector3(0.76, 0.06, 2.8), steel_mat)
	# Corner posts
	for sz in [-1.32, 1.32]:
		for sx in [-0.34, 0.34]:
			_add_decor_box(pos + Vector3(sx, 1.0, sz), Vector3(0.06, 2.0, 0.06), steel_mat)

	_add_decor_box(pos + Vector3(-0.36, 2.04, 0.0), Vector3(0.05, 0.18, 2.4), accent_mat)
	var lbl := Label3D.new()
	lbl.text = "AMMO & FLARES"
	lbl.font_size = 32
	lbl.pixel_size = 0.0036
	lbl.modulate = Color(0.08, 0.09, 0.11)
	lbl.rotation_degrees = Vector3(0.0, -90.0, 0.0)
	lbl.position = pos + Vector3(-0.40, 2.04, 0.0)
	add_child(lbl)


func _build_staging_chest(pos: Vector3, steel_mat: Material, chest_mat: Material, accent_mat: Material) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	add_child(body)
	_add_solid_box(body, Vector3(0.0, 0.34, 0.0), Vector3(2.4, 0.68, 0.72), chest_mat)
	_add_decor_box(pos + Vector3(0.0, 0.69, 0.0), Vector3(2.46, 0.05, 0.78), steel_mat)
	_add_decor_box(pos + Vector3(0.0, 0.56, 0.37), Vector3(1.6, 0.10, 0.03), accent_mat)

	var lbl := Label3D.new()
	lbl.text = "FIELD LOADOUT CHEST"
	lbl.font_size = 26
	lbl.pixel_size = 0.0032
	lbl.modulate = Color(0.08, 0.09, 0.11)
	lbl.position = pos + Vector3(0.0, 0.56, 0.39)
	add_child(lbl)


func _add_solid_box(parent: StaticBody3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)

	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = pos
	parent.add_child(cs)


func _add_decor_box(pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)
