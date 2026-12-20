class_name HQGearRack
extends Node3D

## Organized Rescue Agency Tool Room / Warehouse bay near HQ entrance.
## Tools are mounted neatly on wall pegboard racks and labeled storage shelves/chests
## with ZERO floating WorldNameTags. Provides find_nearest_rack_item() for clean [E] pickup.

const ItemCatalogScript := preload("res://scripts/item_catalog.gd")
const PickupableItemScript := preload("res://scripts/pickupable_item.gd")

var spawned_items: Array[Node] = []
var tool_room_origin: Vector3 = Vector3.ZERO

const ROOM_WIDTH: float = 10.6
const ROOM_DEPTH: float = 4.6
const ROOM_HEIGHT: float = 3.25


func build(world_parent: Node) -> void:
	tool_room_origin = global_position
	spawned_items.clear()

	# Palette — matte charcoal steel, dark pegboard, brushed timber shelves, agency amber trim
	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.14, 0.16, 0.20)
	steel_mat.metallic = 0.72
	steel_mat.roughness = 0.42

	var peg_mat := StandardMaterial3D.new()
	peg_mat.albedo_color = Color(0.18, 0.20, 0.24)
	peg_mat.metallic = 0.25
	peg_mat.roughness = 0.78

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.24, 0.26, 0.30)
	wall_mat.roughness = 0.85

	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.42, 0.30, 0.20)
	wood_mat.roughness = 0.78

	var chest_mat := StandardMaterial3D.new()
	chest_mat.albedo_color = Color(0.16, 0.22, 0.28)
	chest_mat.metallic = 0.45
	chest_mat.roughness = 0.50

	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = Color(0.95, 0.56, 0.16)
	accent_mat.roughness = 0.45

	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.20, 0.22, 0.25)
	floor_mat.roughness = 0.90

	var light_strip_mat := StandardMaterial3D.new()
	light_strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light_strip_mat.albedo_color = Color(1.0, 0.94, 0.80)

	# 1. Open-front Tool Room enclosure (slab, back wall, side walls, steel canopy roof)
	_build_tool_room_shell(floor_mat, wall_mat, steel_mat, accent_mat, light_strip_mat)

	# 2. Pegboard Wall Racks mounted along the back wall (z = -ROOM_DEPTH * 0.5 + 0.22)
	var back_z: float = -ROOM_DEPTH * 0.5 + 0.22
	# Left bay: Rescue & Clearing Tools (Spade, Pickaxe, Sledge, Crowbar, Axe, etc.)
	_build_pegboard_bay(Vector3(-2.6, 1.55, back_z), Vector3(4.6, 1.85, 0.06), peg_mat, steel_mat, accent_mat, "RESCUE & CLEARING TOOLS")
	# Right bay: Firearms & Tactical Melee
	_build_pegboard_bay(Vector3(2.6, 1.55, back_z), Vector3(4.6, 1.85, 0.06), peg_mat, steel_mat, accent_mat, "FIREARMS & TACTICAL GEAR")

	# 3. Left Wing Storage Rack for Shields
	_build_shield_rack(Vector3(-ROOM_WIDTH * 0.5 + 0.52, 0.0, 0.25), steel_mat, wood_mat, accent_mat)

	# 4. Right Wing Labeled Equipment Chest & Ammo Shelves
	_build_ammo_shelf_unit(Vector3(ROOM_WIDTH * 0.5 - 0.62, 0.0, 0.25), steel_mat, wood_mat, chest_mat, accent_mat)

	# 5. Low front-center loading bench for staging chosen gear (keeps open walkway around it)
	_build_staging_chest(Vector3(0.0, 0.0, 1.05), steel_mat, chest_mat, accent_mat)

	# 6. Warm overhead interior lighting so every tool reads crisply day and night
	for lx in [-2.8, 0.0, 2.8]:
		var light := OmniLight3D.new()
		light.position = Vector3(lx, ROOM_HEIGHT - 0.45, -0.3)
		light.light_color = Color(1.0, 0.92, 0.78)
		light.light_energy = 2.6
		light.omni_range = 10.5
		add_child(light)

	# 7. Categorize and mount ALL 30 items cleanly onto their racks/shelves
	var tool_ids: Array[String] = []
	var melee_ids: Array[String] = []
	var firearm_ids: Array[String] = []
	var shield_ids: Array[String] = []
	var ammo_ids: Array[String] = []
	var throwable_ids: Array[String] = []

	for id in ItemCatalogScript.get_all_ids():
		var d: Dictionary = ItemCatalogScript.get_item(id)
		var cat: int = int(d.get("cat", ItemCatalogScript.Category.TOOL))
		match cat:
			ItemCatalogScript.Category.TOOL:
				tool_ids.append(id)
			ItemCatalogScript.Category.MELEE:
				melee_ids.append(id)
			ItemCatalogScript.Category.FIREARM:
				firearm_ids.append(id)
			ItemCatalogScript.Category.SHIELD:
				shield_ids.append(id)
			ItemCatalogScript.Category.AMMO:
				ammo_ids.append(id)
			ItemCatalogScript.Category.THROWABLE:
				throwable_ids.append(id)

	# Put critical avalanche tools first on the front-most row of Pegboard Bay 1
	var priority_tools: Array[String] = ["spade", "pickaxe", "sledge_hammer", "crowbar", "axe"]
	var ordered_tools: Array[String] = []
	for pid in priority_tools:
		if tool_ids.has(pid):
			ordered_tools.append(pid)
	for tid in tool_ids:
		if not ordered_tools.has(tid):
			ordered_tools.append(tid)

	# Mount Tools on Left Pegboard (2 neat rows x 5 columns)
	for i in range(ordered_tools.size()):
		var row: int = 0 if i < 5 else 1
		var col: int = i % 5
		var px: float = -4.3 + float(col) * 0.85
		var py: float = 1.90 if row == 0 else 1.24
		var pz: float = back_z + 0.14
		_mount_rack_hook(Vector3(px, py + 0.08, back_z + 0.07), steel_mat)
		_spawn_item_at(world_parent, ordered_tools[i], Vector3(px, py, pz), Vector3(0.0, 0.0, 0.0))

	# Mount Firearms (top row) & Melee (bottom row) on Right Pegboard
	for i in range(firearm_ids.size()):
		var count: int = max(1, firearm_ids.size())
		var t: float = float(i) / float(max(1, count - 1))
		var px: float = lerpf(0.72, 4.48, t)
		var py: float = 1.92
		var pz: float = back_z + 0.14
		_mount_rack_hook(Vector3(px, py - 0.06, back_z + 0.07), steel_mat)
		_spawn_item_at(world_parent, firearm_ids[i], Vector3(px, py, pz), Vector3(0.0, deg_to_rad(90.0), 0.0))

	for i in range(melee_ids.size()):
		var count: int = max(1, melee_ids.size())
		var t: float = float(i) / float(max(1, count - 1))
		var px: float = lerpf(0.85, 4.35, t)
		var py: float = 1.24
		var pz: float = back_z + 0.14
		_mount_rack_hook(Vector3(px, py + 0.06, back_z + 0.07), steel_mat)
		_spawn_item_at(world_parent, melee_ids[i], Vector3(px, py, pz), Vector3(0.0, 0.0, deg_to_rad(-10.0)))

	# Mount Shields along Left Wing Rack
	for i in range(shield_ids.size()):
		var sz: float = -0.75 + float(i) * 1.0
		_spawn_item_at(world_parent, shield_ids[i], Vector3(-ROOM_WIDTH * 0.5 + 0.72, 1.02, sz), Vector3(deg_to_rad(-10.0), deg_to_rad(90.0), 0.0))

	# Stack Ammo Boxes & Throwables neatly on Right Wing Labeled Shelves
	for i in range(ammo_ids.size()):
		var sz: float = -0.60 + float(i) * 0.75
		_spawn_item_at(world_parent, ammo_ids[i], Vector3(ROOM_WIDTH * 0.5 - 0.62, 1.06, sz), Vector3(0.0, deg_to_rad(-90.0), 0.0))

	for i in range(throwable_ids.size()):
		var sz: float = -0.35 + float(i) * 0.55
		_spawn_item_at(world_parent, throwable_ids[i], Vector3(ROOM_WIDTH * 0.5 - 0.62, 1.54, sz), Vector3(0.0, deg_to_rad(-90.0), 0.0))

	print("[HQGearRack] Built organized Tool Room with %d mounted/shelved items (zero floating WorldNameTags)." % spawned_items.size())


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
