class_name HQGearRack
extends Node3D

## Organized Rescue HQ Gear Rack & Workbench spawned right next to the Kia pickup truck.
## Holds ALL 30 imported tools, shields, melee weapons, Gasoline Bomb, firearms & ammo boxes
## as real physical PickupableItem nodes ready to pick up, drop, or throw into the truck bed!

const ItemCatalogScript := preload("res://scripts/item_catalog.gd")
const PickupableItemScript := preload("res://scripts/pickupable_item.gd")
const WorldNameTagScript := preload("res://scripts/world_name_tag.gd")


func build(world_parent: Node) -> void:
	# Construct 2 sleek dark-metal workbench shelves side-by-side near Kia pickup at (6, 29.45, -36)
	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.18, 0.20, 0.24)
	steel_mat.metallic = 0.65
	steel_mat.roughness = 0.42

	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.42, 0.30, 0.20)
	wood_mat.roughness = 0.78

	_build_bench(Vector3(0.0, 0.0, 0.0), Vector3(7.6, 0.08, 1.35), steel_mat, wood_mat)
	_build_bench(Vector3(0.0, 0.0, -2.4), Vector3(7.6, 0.08, 1.35), steel_mat, wood_mat)

	# Warm overhead worklight so every tool gleams clearly at night
	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 3.2, -1.2)
	light.light_color = Color(1.0, 0.90, 0.72)
	light.light_energy = 4.2
	light.omni_range = 16.0
	add_child(light)

	var sign_tag := WorldNameTagScript.new()
	sign_tag.position = Vector3(0.0, 2.55, -1.2)
	add_child(sign_tag)
	sign_tag.configure("HQ GEAR RACK", "All 30 Tools · Weapons · Ammo", Color(0.98, 0.74, 0.28), 10.0, 32.0)

	# Place ALL 30 items neatly across the 2 benches (15 per bench)
	var ids: Array[String] = ItemCatalogScript.get_all_ids()
	for i in range(ids.size()):
		var bench_idx := 0 if i < 15 else 1
		var local_i := i if i < 15 else (i - 15)
		var row := 0 if local_i < 8 else 1
		var col := local_i if row == 0 else (local_i - 8)
		var cols_in_row := 8 if row == 0 else 7
		var spacing := 0.88
		var lx := (float(col) - float(cols_in_row - 1) * 0.5) * spacing
		var lz := (-2.4 if bench_idx == 1 else 0.0) + (-0.30 if row == 0 else 0.30)

		var item: RigidBody3D = PickupableItemScript.new()
		world_parent.add_child(item)
		item.setup(ids[i], true) # Start frozen neatly on tabletop; wakes on pick-up/drop/throw!
		item.global_position = to_global(Vector3(lx, 1.12, lz))
		item.rotation = Vector3(0.0, deg_to_rad(90.0), 0.0)

	print("[HQGearRack] Spawned all %d equipable tools/weapons/ammo beside the Kia pickup truck." % ids.size())


func _build_bench(offset: Vector3, top_size: Vector3, leg_mat: Material, top_mat: Material) -> void:
	var bench := StaticBody3D.new()
	bench.position = offset
	bench.collision_layer = 1
	add_child(bench)

	var top := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = top_size
	tm.material = top_mat
	top.mesh = tm
	top.position = Vector3(0.0, 0.90, 0.0)
	bench.add_child(top)

	var col := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	cs.size = Vector3(top_size.x, 0.94, top_size.z)
	col.shape = cs
	col.position = Vector3(0.0, 0.47, 0.0)
	bench.add_child(col)

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var leg := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.08, 0.90, 0.08)
			lm.material = leg_mat
			leg.mesh = lm
			leg.position = Vector3(sx * (top_size.x * 0.46), 0.45, sz * (top_size.z * 0.42))
			bench.add_child(leg)
