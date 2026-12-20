class_name PickupableItem
extends RigidBody3D

## Physical world RigidBody3D wrapper for any of the 30 Weapons Pack 002 items.
## Supports smooth throwing, gentle dropping, highlight glow, close-range
## WorldNameTag, and anti-jitter stabilization inside the Kia pickup truck bed.

const ItemCatalogScript := preload("res://scripts/item_catalog.gd")
const WorldNameTagScript := preload("res://scripts/world_name_tag.gd")

@export var item_id: String = "axe"

var is_in_bed: bool = false
var is_gas_bomb_primed: bool = false
var _bed_owner: Node = null
var _orig_parent: Node = null
var _bed_settle_timer: float = 0.0
var _visual_root: Node3D
var _tag: Node3D
var _highlighted: bool = false
var _mesh_list: Array[MeshInstance3D] = []
var _outline_mat: StandardMaterial3D


func setup(p_item_id: String, start_frozen := false) -> void:
	item_id = p_item_id
	var spec: Dictionary = ItemCatalogScript.get_item(item_id)
	if spec.is_empty():
		return

	name = "Item_" + item_id
	collision_layer = 8 # Dedicated pickupable items layer (player/raycasts can detect easily)
	collision_mask = 1 | 2 | 8
	mass = float(spec.get("mass", 1.5))
	linear_damp = 0.35
	angular_damp = 0.55
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_hit)

	_visual_root = ItemCatalogScript.load_mesh_instance(item_id)
	if _visual_root:
		var aabb: AABB = ItemCatalogScript.normalize_item_scale(_visual_root, item_id)
		var ctr := aabb.get_center()
		_visual_root.position = -ctr
		add_child(_visual_root)

		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(
			maxf(0.14, aabb.size.x * 0.92),
			maxf(0.14, aabb.size.y * 0.92),
			maxf(0.14, aabb.size.z * 0.92)
		)
		cs.shape = box
		add_child(cs)

		for n in _visual_root.find_children("*", "MeshInstance3D", true, false):
			_mesh_list.append(n as MeshInstance3D)
		if _visual_root is MeshInstance3D:
			_mesh_list.append(_visual_root as MeshInstance3D)

	_outline_mat = StandardMaterial3D.new()
	_outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outline_mat.albedo_color = Color(0.45, 0.88, 1.0, 0.25)
	_outline_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_tag = WorldNameTagScript.new()
	_tag.position = Vector3(0.0, 0.42, 0.0)
	add_child(_tag)
	var cat := int(spec.get("cat", 0))
	var prompt := "[E] Take Ammo" if cat == ItemCatalogScript.Category.AMMO else "[E] Pick Up"
	_tag.configure(String(spec["name"]), prompt, Color(0.48, 0.90, 1.0), 3.6, 5.2, false, false, true)

	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = start_frozen


func set_highlighted(on: bool) -> void:
	if _highlighted == on:
		return
	_highlighted = on
	for mi in _mesh_list:
		if is_instance_valid(mi):
			mi.material_overlay = _outline_mat if on else null
	if _tag:
		var spec: Dictionary = ItemCatalogScript.get_item(item_id)
		var cat := int(spec.get("cat", 0))
		var base_p := "[E] Take Ammo" if cat == ItemCatalogScript.Category.AMMO else "[E] Pick Up"
		_tag.set_subtitle(base_p + " (In Bed)" if is_in_bed else base_p)


func stabilize_in_bed(bed_anchor: Node3D, slot_local_pos: Vector3, bed_owner: Node) -> void:
	if is_in_bed and _bed_owner == bed_owner:
		return
	_bed_owner = bed_owner
	_orig_parent = get_parent()
	is_in_bed = true
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	# Re-parent cleanly to truck bed cargo anchor so ZERO physics jitter/explosion over bumps!
	var keep_rot := global_rotation
	if get_parent():
		get_parent().remove_child(self)
	bed_anchor.add_child(self)
	position = slot_local_pos
	global_rotation = Vector3(0.0, keep_rot.y, 0.0)
	collision_layer = 8
	collision_mask = 0 # Bed-locked items won't collide explosively against moving walls


func release_from_bed(world_parent: Node) -> void:
	if not is_in_bed:
		return
	var gpos := global_position
	var grot := global_rotation
	if get_parent():
		get_parent().remove_child(self)
	var dst := world_parent if is_instance_valid(world_parent) else _orig_parent
	if dst:
		dst.add_child(self)
	global_position = gpos
	global_rotation = grot
	is_in_bed = false
	_bed_owner = null
	collision_layer = 8
	collision_mask = 1 | 2 | 8
	freeze = false


func _on_body_hit(body: Node) -> void:
	if is_gas_bomb_primed:
		is_gas_bomb_primed = false
		_detonate_fire_zone(global_position)
		queue_free()
	elif body and not is_in_bed and freeze and linear_velocity.length() > 0.5:
		freeze = false


func _detonate_fire_zone(hit_pos: Vector3) -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx("explosion_fire", -1.5, randf_range(0.92, 1.06))
	var zone := Node3D.new()
	zone.name = "FireMeltZone"
	zone.position = hit_pos + Vector3(0.0, 0.15, 0.0)
	root.add_child(zone)

	# Roaring stylized flame particles + warm flickering light
	var flames := GPUParticles3D.new()
	flames.amount = 64
	flames.lifetime = 0.95
	flames.visibility_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, 8, 12))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 1.6
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 22.0
	pm.initial_velocity_min = 1.8
	pm.initial_velocity_max = 4.2
	pm.gravity = Vector3(0.0, 2.2, 0.0)
	pm.scale_min = 0.35
	pm.scale_max = 0.85
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 0.78, 1.0])
	g.colors = PackedColorArray([
		Color(1.0, 0.92, 0.42, 0.95),
		Color(1.0, 0.46, 0.10, 0.88),
		Color(0.85, 0.14, 0.04, 0.55),
		Color(0.18, 0.12, 0.10, 0.0),
	])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	flames.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	var q := QuadMesh.new()
	q.size = Vector2(0.75, 0.75)
	q.material = mat
	flames.draw_pass_1 = q
	zone.add_child(flames)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.52, 0.18)
	light.light_energy = 7.5
	light.omni_range = 16.0
	light.position = Vector3(0.0, 1.2, 0.0)
	zone.add_child(light)

	var tag := WorldNameTagScript.new()
	tag.position = Vector3(0.0, 2.2, 0.0)
	zone.add_child(tag)
	tag.configure("ACTIVE HEAT ZONE", "Melting Ice · Fire Hazard!", Color(1.0, 0.46, 0.16), 8.0, 28.0)

	get_tree().create_timer(16.0).timeout.connect(func():
		if is_instance_valid(zone):
			zone.queue_free()
	)
