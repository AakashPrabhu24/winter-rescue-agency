class_name CarPackFactory
extends RefCounted

## Extracts clean, grounded, -Z-forward vehicle rigs (body + glass + optics +
## 4 separated wheel meshes) from assets/models/vehicles/passenger_car_pack/scene.gltf.
## Source pack: "Generic passenger car pack" by Comrade1280 (CC-BY-4.0).

const PACK_PATH := "res://assets/models/vehicles/passenger_car_pack/scene.gltf"

# Each entry maps variant key -> body node, 4 wheel nodes, and the yaw offset (deg)
# needed so the car's nose faces Godot's local -Z axis cleanly.
const VARIANTS := {
	"sedan": {
		"body": "Sedan Body",
		"wheels": ["Wheel_A", "Wheel_A001", "Wheel_A002", "Wheel_A003"],
		"base_yaw_deg": 0.0,
	},
	"pickup": {
		"body": "Pickup Body",
		"wheels": ["Wheel_E", "Wheel_E001", "Wheel_E002", "Wheel_E003"],
		"base_yaw_deg": 0.0,
	},
	"suv": {
		"body": "SUV Body",
		"wheels": ["Wheel_E2", "Wheel_E0012", "Wheel_E0022", "Wheel_E0032"],
		"base_yaw_deg": 0.0,
	},
	"hatchback": {
		"body": "Hatchback Body",
		"wheels": ["Wheel_B", "Wheel_B001", "Wheel_B002", "Wheel_B003"],
		"base_yaw_deg": 0.0,
	},
	"minivan": {
		"body": "minivan body",
		"wheels": ["Wheel_D", "Wheel_D001", "Wheel_D002", "Wheel_D003"],
		"base_yaw_deg": 0.0,
	},
	"offroad": {
		"body": "Offroad Body",
		"wheels": ["Wheel_G", "Wheel_G001", "Wheel_G0012", "Wheel_G002"],
		"base_yaw_deg": 0.0,
	},
	"compact": {
		"body": "Compact Body",
		"wheels": ["Wheel_C", "Wheel_C001", "Wheel_C002", "Wheel_C003"],
		"base_yaw_deg": 0.0,
	},
	"coupe": {
		"body": "Coupe Body",
		"wheels": ["Wheel_F", "Wheel_F001", "Wheel_F002", "Wheel_F003"],
		"base_yaw_deg": 107.68,
	},
	"sport": {
		"body": "Sport body",
		"wheels": ["Wheel_H", "Wheel_H001", "Wheel_H002", "Wheel_H003"],
		"base_yaw_deg": 0.0,
	},
	"wagon": {
		"body": "Wagon Body",
		"wheels": ["Wheel_A2", "Wheel_A0012", "Wheel_A0022", "Wheel_A0032"],
		"base_yaw_deg": 0.0,
	},
}

const VARIANT_KEYS: Array[String] = [
	"sedan", "suv", "pickup", "hatchback", "minivan",
	"offroad", "compact", "coupe", "sport", "wagon",
]

static var _cached_pack: PackedScene = null
static var _cache_root: Node3D = null

static func release_cache() -> void:
	# Free the unattached source node before the rendering server shuts down.
	if is_instance_valid(_cache_root):
		_cache_root.free()
	_cache_root = null
	_cached_pack = null


static func _ensure_source() -> Node3D:
	if _cache_root != null and is_instance_valid(_cache_root):
		return _cache_root
	if _cached_pack == null:
		_cached_pack = load(PACK_PATH) as PackedScene
	if _cached_pack == null:
		push_error("CarPackFactory: failed to load " + PACK_PATH)
		return null
	_cache_root = _cached_pack.instantiate() as Node3D
	return _cache_root


static func _compute_global_xform(node: Node3D, stop_at: Node) -> Transform3D:
	var chain: Array[Node3D] = []
	var cur: Node = node
	while cur != null and cur != stop_at:
		if cur is Node3D:
			chain.push_front(cur as Node3D)
		cur = cur.get_parent()
	var xf := Transform3D.IDENTITY
	for n in chain:
		xf = xf * n.transform
	return xf


static func _find_mesh_instances(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for ch in node.get_children():
		_find_mesh_instances(ch, out)


static func _transformed_mesh_aabb(mesh: Mesh, xf: Transform3D) -> AABB:
	if mesh == null:
		return AABB()
	var out := AABB()
	var first := true
	for si in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(si)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for v in verts:
			var p := xf * v
			if first:
				out = AABB(p, Vector3.ZERO)
				first = false
			else:
				out = out.expand(p)
	return xf * mesh.get_aabb() if first else out


static func build_car_rig(variant_key: String, include_wheels := true, paint_tint := Color(-1, -1, -1)) -> Dictionary:
	## Returns Dictionary:
	##   "root": Node3D (visual root aligned to -Z forward, grounded at y=0)
	##   "body_root": Node3D (body/glass/optics meshes only)
	##   "wheels": Array[Dictionary] (each: {"node": Node3D, "pos": Vector3, "radius": float, "is_front": bool, "is_left": bool})
	##   "size": Vector3 (width, height, length in meters)
	##   "wheel_radius": float
	var src := _ensure_source()
	if src == null:
		return {}
	if not VARIANTS.has(variant_key):
		variant_key = "sedan"
	var spec: Dictionary = VARIANTS[variant_key]
	var rn := src.find_child("RootNode", true, false) as Node3D
	if rn == null:
		return {}

	var body_src := rn.get_node_or_null(String(spec["body"])) as Node3D
	if body_src == null:
		push_error("CarPackFactory: missing body node " + String(spec["body"]))
		return {}

	# Compute body's transform relative to pack root (includes RootNode's 0.000889 scale)
	var body_pack_xf := _compute_global_xform(body_src, src)
	# Use body_src.rotation.y directly (exact turntable yaw around world Y in glTF FBX export!)
	# so there is zero Euler gimbal ambiguity when cancelling the turntable circle rotation.
	var body_local_x := (body_pack_xf.basis.x).normalized()
	body_local_x.y = 0.0
	body_local_x = body_local_x.normalized()
	var turntable_yaw: float = atan2(-body_local_x.z, body_local_x.x) + deg_to_rad(float(spec["base_yaw_deg"]))

	# Measure body center in pack world space (y = 0 stays ground!)
	var body_meshes: Array[MeshInstance3D] = []
	_find_mesh_instances(body_src, body_meshes)
	var raw_aabb := AABB()
	var first := true
	for mi in body_meshes:
		var mxf := _compute_global_xform(mi, src)
		var ma := mxf * mi.get_aabb()
		raw_aabb = ma if first else raw_aabb.merge(ma)
		first = false

	var c := raw_aabb.get_center()
	var origin_shift := Vector3(-c.x, 0.0, -c.z)
	var align_basis := Basis(Vector3.UP, PI - turntable_yaw)

	var rig_root := Node3D.new()
	rig_root.name = "CarRig_" + variant_key
	var body_root := Node3D.new()
	body_root.name = "BodyRoot"
	rig_root.add_child(body_root)

	# Clone body/glass/optics meshes with aligned transforms
	var full_aabb := AABB()
	var f_init := true
	for mi in body_meshes:
		if mi.mesh == null:
			continue
		var dup := MeshInstance3D.new()
		dup.name = mi.name
		dup.mesh = mi.mesh
		var mxf := _compute_global_xform(mi, src)
		var aligned_xf := Transform3D(align_basis * mxf.basis, align_basis * (mxf.origin + origin_shift))
		dup.transform = aligned_xf
		dup.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

		# Optionally apply subtle custom paint tint to the Body surface only
		if paint_tint.r >= 0.0 and "body" in String(mi.name).to_lower():
			for si in range(dup.mesh.get_surface_count()):
				var base_m := mi.get_active_material(si)
				if base_m is StandardMaterial3D:
					var pm := (base_m as StandardMaterial3D).duplicate() as StandardMaterial3D
					pm.albedo_texture = null
					pm.albedo_color = paint_tint
					pm.roughness = 0.34
					pm.metallic = 0.38
					dup.set_surface_override_material(si, pm)
		body_root.add_child(dup)
		var da := _transformed_mesh_aabb(dup.mesh, dup.transform)
		full_aabb = da if f_init else full_aabb.merge(da)
		f_init = false

	# Clone the 4 separated wheels and compute their local hub centers & radii
	var wheels_out: Array[Dictionary] = []
	var avg_rad := 0.34
	var rad_sum := 0.0
	var rad_cnt := 0
	var wheel_names: Array = spec["wheels"]
	for wn in wheel_names:
		var wsrc := rn.get_node_or_null(String(wn)) as Node3D
		if wsrc == null:
			continue
		var wmeshes: Array[MeshInstance3D] = []
		_find_mesh_instances(wsrc, wmeshes)
		if wmeshes.is_empty():
			continue

		var w_aabb := AABB()
		var wf := true
		for wm in wmeshes:
			var wmxf := _compute_global_xform(wm, src)
			var waligned := Transform3D(align_basis * wmxf.basis, align_basis * (wmxf.origin + origin_shift))
			var wa := waligned * wm.get_aabb()
			w_aabb = wa if wf else w_aabb.merge(wa)
			wf = false

		var hub := w_aabb.get_center()
		var wrad := maxf(0.24, w_aabb.size.y * 0.5)
		rad_sum += wrad
		rad_cnt += 1

		var pivot := Node3D.new()
		pivot.name = String(wn) + "_Hub"
		pivot.position = hub
		if include_wheels:
			rig_root.add_child(pivot)

		for wm in wmeshes:
			var dup_w := MeshInstance3D.new()
			dup_w.name = wm.name
			dup_w.mesh = wm.mesh
			var wmxf := _compute_global_xform(wm, src)
			var waligned := Transform3D(align_basis * wmxf.basis, align_basis * (wmxf.origin + origin_shift))
			dup_w.transform = Transform3D(waligned.basis, waligned.origin - hub)
			dup_w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			pivot.add_child(dup_w)

		full_aabb = full_aabb.merge(w_aabb)
		wheels_out.append({
			"node": pivot,
			"pos": hub,
			"radius": wrad,
			"is_front": hub.z < 0.0,
			"is_left": hub.x < 0.0,
		})

	if rad_cnt > 0:
		avg_rad = rad_sum / float(rad_cnt)

	# Ground the whole car so tire bottoms sit cleanly at y = 0.0
	var ground_lift := -full_aabb.position.y
	if absf(ground_lift) > 0.001:
		body_root.position.y += ground_lift
		for wi in wheels_out:
			var np: Vector3 = wi["pos"]
			np.y += ground_lift
			wi["pos"] = np
			if include_wheels:
				(wi["node"] as Node3D).position = np
		full_aabb.position.y += ground_lift

	return {
		"root": rig_root,
		"body_root": body_root,
		"wheels": wheels_out,
		"size": full_aabb.size,
		"center": full_aabb.get_center(),
		"wheel_radius": avg_rad,
	}
