class_name WorldPopulation
extends Node3D

## Populates the Rescue Agency world with:
##   - Replacements for ALL 18 legacy ground vehicle groups (firetrucks, ambulances,
##     tractors/snowplows, stranded & town vehicles) using generic_passenger_car_pack
##   - Dense physics-based AI traffic (28 VehicleBody3D cars) across 6 distinct
##     Path3D road loops covering TownStreet_* clockwise/counter-clockwise lanes & avenues
##   - Ambient sidewalk pedestrians, town residents, and HQ interior NPCs.

const CIVILIAN_MODELS := [
	"res://assets/models/characters/Casual Character.glb",
	"res://assets/models/characters/Hoodie Character.glb",
	"res://assets/models/characters/Worker.glb",
	"res://assets/models/characters/Beach Character.glb",
	"res://assets/models/characters/Farmer.glb",
	"res://assets/models/characters/Punk.glb",
]

const H_STREETS := [292.0, 421.2, 550.0, 664.2]
const V_STREETS := [70.0, 210.0, 350.0, 490.0]
const TOWN_Y := 9.8

var _pedestrians: Array[AmbientNPC] = []
var _traffic_cars: Array[AITrafficCar] = []
var _web_traffic_cars: Array[Dictionary] = []
var _replaced_vehicles: int = 0
var _player: Node3D
var _day_night: DayNightSystem
var _street_lights: Array[OmniLight3D] = []
var _street_light_update_timer: float = 0.0
var _traffic_lod_update_timer: float = 0.0
@export var web_perf_mode: bool = false


func _is_web_perf() -> bool:
	return OS.has_feature("web") or web_perf_mode


func get_npc_count() -> int:
	return _pedestrians.size()


func get_traffic_count() -> int:
	return _traffic_cars.size() + _web_traffic_cars.size()


func _process(delta: float) -> void:
	_update_web_kinematic_traffic(delta)
	_traffic_lod_update_timer += delta
	if _traffic_lod_update_timer >= 0.5:
		_traffic_lod_update_timer = 0.0
		_update_traffic_simulation_lod()

	if _street_lights.is_empty():
		return
	_street_light_update_timer += delta
	if _street_light_update_timer < 0.5:
		return
	_street_light_update_timer = 0.0
	var night: float = _day_night.get_night_factor() if is_instance_valid(_day_night) else 0.0
	var player_pos: Vector3 = _player.global_position if is_instance_valid(_player) else Vector3.ZERO
	var near: Array[Dictionary] = []
	for lamp in _street_lights:
		if not is_instance_valid(lamp):
			continue
		var d2: float = lamp.global_position.distance_squared_to(player_pos)
		if d2 <= 110.0 * 110.0:
			near.append({"light": lamp, "distance": d2})
	near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["distance"]) < float(b["distance"]))
	var active_ids: Dictionary = {}
	for i in range(mini(near.size(), 8)):
		active_ids[(near[i]["light"] as OmniLight3D).get_instance_id()] = true
	for lamp in _street_lights:
		if not is_instance_valid(lamp):
			continue
		var active: bool = night > 0.08 and active_ids.has(lamp.get_instance_id())
		if lamp.visible != active:
			lamp.visible = active
		if active:
			lamp.light_energy = 2.2 * night


func _update_traffic_simulation_lod() -> void:
	if not is_instance_valid(_player):
		return
	var player_pos: Vector3 = _player.global_position
	for car in _traffic_cars:
		if not is_instance_valid(car):
			continue
		var d2: float = car.global_position.distance_squared_to(player_pos)
		var was_active: bool = car.is_simulation_active()
		var radius: float = 340.0 if was_active else 260.0
		car.set_simulation_active(d2 < radius * radius)


func apply_web_perf_mode(enabled: bool = true, world_root: Node = null) -> void:
	web_perf_mode = enabled
	if not enabled:
		return
	while _pedestrians.size() > 4:
		var npc: AmbientNPC = _pedestrians.pop_back()
		if is_instance_valid(npc):
			npc.queue_free()
	while _traffic_cars.size() > 8:
		var car: AITrafficCar = _traffic_cars.pop_back()
		if is_instance_valid(car):
			car.queue_free()
	for car in _traffic_cars:
		if is_instance_valid(car):
			car.pedestrian_refs = _pedestrians
			car.traffic_refs = _traffic_cars
	if world_root:
		_apply_web_optimizations(world_root)


func populate(player: Node3D, day_night: DayNightSystem, world_root: Node = null) -> void:
	_player = player
	_day_night = day_night

	if world_root:
		# The HQ access road has its own open apron; the imported highway
		# snow-marker line crosses that frontage and reads as poles in front of HQ.
		var hq_front_poles: Node = world_root.find_child("SnowPoles_Road_HQ_To_Highway", true, false)
		if hq_front_poles:
			_disable_node_recursive(hq_front_poles)
		_fix_road_curb_barriers(world_root)
		_remove_legacy_static_helicopters(world_root)
		_remove_recon_drone(world_root)
		await get_tree().process_frame
		_replace_all_legacy_world_vehicles(world_root)
		_build_road_bordering(world_root)
		if _is_web_perf():
			_apply_web_optimizations(world_root)
		await get_tree().process_frame

	_build_road_paths()
	# HQ interior is now populated by HQOfficeLife in world_buildings.gd (avoid duplicate NPCs)
	_spawn_town_sidewalk_pedestrians()
	_spawn_building_and_diner_npcs()
	await get_tree().process_frame
	_spawn_dense_ai_traffic()

	print("[WorldPopulation] Replaced %d legacy vehicles | %d ambient NPCs | %d AI traffic cars (web_kinematic=%s)." % [
		_replaced_vehicles, _pedestrians.size(), get_traffic_count(), str(_is_web_perf())
	])


func _fix_road_curb_barriers(world_root: Node) -> void:
	# Strip raised curb barrier triangles from TownCurbs_All wherever they cross
	# any of the 16 TownStreet intersections or protrude into any drivable lane,
	# and rebuild TownCurbs_All_ColBody so cars & player pass through cleanly.
	var tc := world_root.find_child("TownCurbs_All", true, false) as MeshInstance3D
	if tc == null or tc.mesh == null or tc.mesh.get_surface_count() == 0:
		return

	var arrays := tc.mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if indices.is_empty():
		return

	var gxf := tc.global_transform
	var mat := tc.get_active_material(0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()
	var removed := 0
	var kept := 0
	var has_n := normals.size() == verts.size()
	var has_uv := uvs.size() == verts.size()

	for t in range(indices.size() / 3):
		var i0 := indices[t * 3]
		var i1 := indices[t * 3 + 1]
		var i2 := indices[t * 3 + 2]
		var p0 := gxf * verts[i0]
		var p1 := gxf * verts[i1]
		var p2 := gxf * verts[i2]
		var ctr := (p0 + p1 + p2) / 3.0

		var drop := _is_curb_blocking_road(p0) or _is_curb_blocking_road(p1) or _is_curb_blocking_road(p2) or _is_curb_in_lane(ctr)
		if drop:
			removed += 1
			continue

		kept += 1
		for vi in [i0, i1, i2]:
			if has_n:
				st.set_normal(normals[vi])
			if has_uv:
				st.set_uv(uvs[vi])
			st.add_vertex(verts[vi])
		col_faces.append(verts[i0])
		col_faces.append(verts[i1])
		col_faces.append(verts[i2])

	if kept > 0:
		var new_mesh := st.commit()
		if mat:
			new_mesh.surface_set_material(0, mat)
		tc.mesh = new_mesh

	var col_body := world_root.find_child("TownCurbs_All_ColBody", true, false) as StaticBody3D
	if col_body:
		for ch in col_body.get_children():
			if ch is CollisionShape3D:
				var csh := ch as CollisionShape3D
				if col_faces.size() >= 3:
					var poly := ConcavePolygonShape3D.new()
					poly.set_faces(col_faces)
					csh.shape = poly
				else:
					csh.disabled = true

	# Also clear any road-crossing curb ends on Highway/Bridge connectors if present
	for extra_name in ["RoadBerm_HQ_DrivewayRamp", "RoadBerm_Road_HQ_To_Highway"]:
		var eb := world_root.find_child(extra_name, true, false) as Node3D
		if eb:
			var ec := world_root.find_child(extra_name + "_ColBody", true, false) as StaticBody3D
			if ec:
				ec.collision_layer = 0
				ec.collision_mask = 0

	print("[WorldPopulation] Road curbs cleaned: removed %d blocking barrier tris (kept %d outer sidewalk tris)." % [removed, kept])

	# Fix Highway_MainPass <-> Highway_EastRamp guardrail crossings (seen at Y-junction merge!)
	var hwy_main := world_root.find_child("Highway_MainPass", true, false) as MeshInstance3D
	var hwy_east := world_root.find_child("Highway_EastRamp", true, false) as MeshInstance3D
	var hq_road := world_root.find_child("Road_HQ_To_Highway", true, false) as MeshInstance3D
	var gr_main := world_root.find_child("Guardrail_Highway_MainPass", true, false) as MeshInstance3D
	var gr_east := world_root.find_child("Guardrail_Highway_EastRamp", true, false) as MeshInstance3D

	var main_cells := _build_road_height_cells(hwy_main, 6.0)
	var east_cells := _build_road_height_cells(hwy_east, 6.0)
	var hq_cells := _build_road_height_cells(hq_road, 6.0)

	var rm_main := _clip_guardrail_against_roads(world_root, gr_main, [east_cells, hq_cells], 6.0)
	var rm_east := _clip_guardrail_against_roads(world_root, gr_east, [main_cells, hq_cells], 6.0)
	if rm_main > 0 or rm_east > 0:
		print("[WorldPopulation] Highway guardrails cleaned: removed %d MainPass + %d EastRamp junction-blocking tris." % [rm_main, rm_east])

	# Upgrade blocky single-rail HQ_PerimeterFence into a detailed multi-rail steel security fence
	var fence := world_root.find_child("HQ_PerimeterFence", true, false) as GeometryInstance3D
	if fence:
		_disable_node_recursive(fence)
		_build_detailed_hq_fence()


func _build_detailed_hq_fence() -> void:
	# Replaces plain HQ_PerimeterFence with a crisp MultiMesh security fence:
	# concrete base curb, charcoal H-posts with beveled caps, 3 horizontal steel rails,
	# vertical security pickets every 0.45m, corner bollards & south driveway gate pillars.
	if get_node_or_null("DetailedHQFence") != null:
		return
	var root := Node3D.new()
	root.name = "DetailedHQFence"
	add_child(root)

	var base_y := 28.82
	var x0 := -37.22
	var x1 := 67.22
	var z0 := -89.22
	var z1 := -6.78
	var gate_x0 := 4.0
	var gate_x1 := 16.0

	var segments: Array = [
		[Vector3(x0, base_y, z0), Vector3(x1, base_y, z0)],      # North
		[Vector3(x0, base_y, z0), Vector3(x0, base_y, z1)],      # West
		[Vector3(x1, base_y, z0), Vector3(x1, base_y, z1)],      # East
		[Vector3(x0, base_y, z1), Vector3(gate_x0, base_y, z1)], # South-West
		[Vector3(gate_x1, base_y, z1), Vector3(x1, base_y, z1)], # South-East
	]

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.16, 0.18, 0.21)
	steel_mat.metallic = 0.65
	steel_mat.roughness = 0.42

	var concrete_mat := StandardMaterial3D.new()
	concrete_mat.albedo_color = Color(0.56, 0.57, 0.59)
	concrete_mat.roughness = 0.88

	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color(0.88, 0.62, 0.14)
	cap_mat.roughness = 0.40
	cap_mat.metallic = 0.25

	var post_xf: Array[Transform3D] = []
	var cap_xf: Array[Transform3D] = []
	var picket_xf: Array[Transform3D] = []
	var rail_xf: Array[Transform3D] = []
	var curb_xf: Array[Transform3D] = []

	for seg in segments:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var diff := b - a
		var length := diff.length()
		var dir := diff.normalized()
		var yaw := atan2(dir.x, dir.z)
		var basis_r := Basis(Vector3.UP, yaw)

		# Continuous concrete curb plinth per segment
		var mid := (a + b) * 0.5
		curb_xf.append(Transform3D(basis_r.scaled_local(Vector3(0.32, 0.28, length)), mid + Vector3(0.0, 0.14, 0.0)))

		# 3 horizontal rails (bottom, mid, top)
		for ry in [0.42, 1.18, 1.98]:
			rail_xf.append(Transform3D(basis_r.scaled_local(Vector3(0.07, 0.06, length)), mid + Vector3(0.0, ry, 0.0)))

		# Heavy steel posts every ~3.8m + beveled yellow/steel caps
		var n_posts := maxi(2, int(ceil(length / 3.8)) + 1)
		for pi in range(n_posts):
			var p := a.lerp(b, float(pi) / float(n_posts - 1))
			post_xf.append(Transform3D(basis_r, p + Vector3(0.0, 1.12, 0.0)))
			cap_xf.append(Transform3D(basis_r, p + Vector3(0.0, 2.27, 0.0)))

		# Vertical security pickets every 0.48m
		var n_pickets := int(floor(length / 0.48))
		for ki in range(1, n_pickets):
			var kp := a + dir * (float(ki) * 0.48)
			picket_xf.append(Transform3D(basis_r, kp + Vector3(0.0, 1.22, 0.0)))

	# Add crisp solid collision boxes along fence segments (leaving south driveway gate wide open)
	var col_body := StaticBody3D.new()
	col_body.name = "DetailedHQFence_Col"
	col_body.collision_layer = 1
	col_body.collision_mask = 0
	root.add_child(col_body)
	for seg in segments:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var diff := b - a
		var length := diff.length()
		var dir := diff.normalized()
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(0.36, 2.35, length)
		cs.shape = bx
		cs.transform = Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.z)), (a + b) * 0.5 + Vector3(0.0, 1.18, 0.0))
		col_body.add_child(cs)

	# Build lightweight MultiMesh instances (only 5 draw calls for entire compound!)
	_add_fence_mm(root, "Curbs", _make_box_mesh(Vector3(1.0, 1.0, 1.0), concrete_mat), curb_xf)
	_add_fence_mm(root, "Rails", _make_box_mesh(Vector3(1.0, 1.0, 1.0), steel_mat), rail_xf)
	_add_fence_mm(root, "Posts", _make_box_mesh(Vector3(0.14, 2.24, 0.14), steel_mat), post_xf)
	_add_fence_mm(root, "PostCaps", _make_box_mesh(Vector3(0.19, 0.08, 0.19), cap_mat), cap_xf)
	_add_fence_mm(root, "Pickets", _make_box_mesh(Vector3(0.032, 1.82, 0.032), steel_mat), picket_xf)

	# Tall masonry & steel gate pillars flanking the 12m south driveway entrance
	for gx in [gate_x0, gate_x1]:
		var pil := MeshInstance3D.new()
		pil.mesh = _make_box_mesh(Vector3(0.72, 2.85, 0.72), concrete_mat)
		pil.position = Vector3(gx, base_y + 1.425, z1)
		root.add_child(pil)
		var gcap := MeshInstance3D.new()
		gcap.mesh = _make_box_mesh(Vector3(0.86, 0.14, 0.86), cap_mat)
		gcap.position = Vector3(gx, base_y + 2.92, z1)
		root.add_child(gcap)

	print("[WorldPopulation] Built detailed HQ security fence: %d posts, %d pickets, 3 rails, curb plinths & gate pillars." % [post_xf.size(), picket_xf.size()])


func _make_box_mesh(sz: Vector3, mat: Material) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	return bm


func _add_fence_mm(parent: Node, nm: String, mesh: Mesh, xforms: Array[Transform3D]) -> void:
	if xforms.is_empty():
		return
	var is_web: bool = _is_web_perf()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if is_web else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mmi.visibility_range_end = 140.0 if is_web else 280.0
	parent.add_child(mmi)


func _build_road_bordering(world_root: Node) -> void:
	# Lightweight MultiMeshInstance3D snow-dusted outer road curbs, orange/black alpine
	# snow poles, and steel cliff guardrails strictly along outer road edges —
	# NEVER blocking intersections, driveways, or AI traffic loops.
	if get_node_or_null("RoadBordering") != null:
		return
	var root := Node3D.new()
	root.name = "RoadBordering"
	add_child(root)

	var is_web: bool = _is_web_perf()

	var curb_mat := StandardMaterial3D.new()
	curb_mat.albedo_color = Color(0.76, 0.80, 0.85)
	curb_mat.roughness = 0.82

	var snow_cap_mat := StandardMaterial3D.new()
	snow_cap_mat.albedo_color = Color(0.92, 0.95, 0.99)
	snow_cap_mat.roughness = 0.72

	var pole_orange_mat := StandardMaterial3D.new()
	pole_orange_mat.albedo_color = Color(0.96, 0.42, 0.08)
	pole_orange_mat.roughness = 0.35

	var pole_black_mat := StandardMaterial3D.new()
	pole_black_mat.albedo_color = Color(0.11, 0.12, 0.14)
	pole_black_mat.roughness = 0.48

	var rail_steel_mat := StandardMaterial3D.new()
	rail_steel_mat.albedo_color = Color(0.46, 0.50, 0.56)
	rail_steel_mat.metallic = 0.72
	rail_steel_mat.roughness = 0.38

	var curb_xforms: Array[Transform3D] = []
	var snow_cap_xforms: Array[Transform3D] = []
	var pole_shaft_xforms: Array[Transform3D] = []
	var pole_band_xforms: Array[Transform3D] = []
	var rail_post_xforms: Array[Transform3D] = []
	var rail_beam_xforms: Array[Transform3D] = []

	# 1. Town outer perimeter snow-dusted curbs & snow poles along H1/H4 and V1/V4 outer edges
	var outer_half_w: float = 5.45
	var seg_len: float = 12.0
	var h_outer: Array[float] = [H_STREETS[0], H_STREETS[3]]
	for hi in range(h_outer.size()):
		var hz: float = h_outer[hi]
		var out_sign: float = -1.0 if hi == 0 else 1.0
		var x: float = 78.0
		while x < 482.0:
			var cx: float = x + seg_len * 0.5
			var cz: float = hz + out_sign * outer_half_w
			# Strictly keep clear of all V_STREETS intersections (+-8.5m)
			var clear: bool = true
			for vx in V_STREETS:
				if absf(cx - float(vx)) < 8.5 or absf(x - float(vx)) < 7.5 or absf((x + seg_len) - float(vx)) < 7.5:
					clear = false
					break
			if clear:
				var gy: float = _snap_y_short(Vector3(cx, TOWN_Y, cz))
				var bx := Basis.IDENTITY.scaled(Vector3(seg_len - 0.35, 0.24, 0.34))
				curb_xforms.append(Transform3D(bx, Vector3(cx, gy + 0.11, cz)))
				var sx := Basis.IDENTITY.scaled(Vector3(seg_len - 0.5, 0.08, 0.30))
				snow_cap_xforms.append(Transform3D(sx, Vector3(cx, gy + 0.25, cz)))
				if int(round(cx / seg_len)) % 2 == 0:
					pole_shaft_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx, gy + 0.72, cz + out_sign * 0.32)))
					pole_band_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx, gy + 1.06, cz + out_sign * 0.32)))
			x += seg_len

	var v_outer: Array[float] = [V_STREETS[0], V_STREETS[3]]
	for vi in range(v_outer.size()):
		var vx_c: float = v_outer[vi]
		var out_sign: float = -1.0 if vi == 0 else 1.0
		var z: float = 300.0
		while z < 656.0:
			var cz: float = z + seg_len * 0.5
			var cx: float = vx_c + out_sign * outer_half_w
			var clear: bool = true
			for hz in H_STREETS:
				if absf(cz - float(hz)) < 8.5 or absf(z - float(hz)) < 7.5 or absf((z + seg_len) - float(hz)) < 7.5:
					clear = false
					break
			if clear:
				var gy: float = _snap_y_short(Vector3(cx, TOWN_Y, cz))
				var basis_r := Basis(Vector3.UP, PI * 0.5)
				curb_xforms.append(Transform3D(basis_r.scaled_local(Vector3(seg_len - 0.35, 0.24, 0.34)), Vector3(cx, gy + 0.11, cz)))
				snow_cap_xforms.append(Transform3D(basis_r.scaled_local(Vector3(seg_len - 0.5, 0.08, 0.30)), Vector3(cx, gy + 0.25, cz)))
				if int(round(cz / seg_len)) % 2 == 0:
					pole_shaft_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx + out_sign * 0.32, gy + 0.72, cz)))
					pole_band_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx + out_sign * 0.32, gy + 1.06, cz)))
			z += seg_len

	# 2. Highway_MainPass & Highway_EastRamp alpine snow poles + steel cliff guardrails
	var hwy_main := world_root.find_child("Highway_MainPass", true, false) as MeshInstance3D
	var hwy_east := world_root.find_child("Highway_EastRamp", true, false) as MeshInstance3D
	var hq_road := world_root.find_child("Road_HQ_To_Highway", true, false) as MeshInstance3D

	var main_cells: Dictionary = _build_road_height_cells(hwy_main, 6.0)
	var east_cells: Dictionary = _build_road_height_cells(hwy_east, 6.0)
	var hq_cells: Dictionary = _build_road_height_cells(hq_road, 6.0)

	var hwy_polylines: Array[Array] = [
		[
			Vector2(-480.0, -295.0),
			Vector2(-310.0, -190.0),
			Vector2(-130.0, -65.0),
			Vector2(-25.0, 25.0),
			Vector2(35.0, 82.0),
			Vector2(66.0, 180.0),
		],
		[
			Vector2(56.0, 88.0),
			Vector2(145.0, 102.0),
			Vector2(275.0, 118.0),
			Vector2(415.0, 145.0),
			Vector2(540.0, 200.0),
			Vector2(616.0, 286.0),
		],
	]

	var step_hwy: float = 16.0 if is_web else 11.0
	for p_idx in range(hwy_polylines.size()):
		var poly: Array = hwy_polylines[p_idx]
		var other_cells: Array = [east_cells, hq_cells] if p_idx == 0 else [main_cells, hq_cells]
		for si in range(poly.size() - 1):
			var a2: Vector2 = poly[si]
			var b2: Vector2 = poly[si + 1]
			var diff2: Vector2 = b2 - a2
			var slen: float = diff2.length()
			if slen < 2.0:
				continue
			var dir2: Vector2 = diff2 / slen
			var nrm2: Vector2 = Vector2(-dir2.y, dir2.x)
			var yaw: float = atan2(dir2.x, dir2.y)
			var basis_r := Basis(Vector3.UP, yaw)
			var steps: int = maxi(1, int(floor(slen / step_hwy)))
			for k in range(steps):
				var u: float = (float(k) + 0.5) / float(steps)
				var mid2: Vector2 = a2.lerp(b2, u)
				var ctr_y: float = _snap_y(Vector3(mid2.x, 22.0, mid2.y))
				if _pt_on_any_road(Vector3(mid2.x, ctr_y, mid2.y), other_cells, 6.0):
					continue
				# Skip HQ compound, frontage, and access road so no poles sit in front of the Agency
				if mid2.distance_to(Vector2(15.0, -35.0)) < 125.0:
					continue
				for side in [-1.0, 1.0]:
					var e2: Vector2 = mid2 + nrm2 * (6.2 * float(side))
					var ey: float = _snap_y(Vector3(e2.x, ctr_y, e2.y))
					# Skip if this shoulder merges into another road or sits in front of HQ
					if _pt_on_any_road(Vector3(e2.x, ey, e2.y), other_cells, 6.0):
						continue
					if e2.distance_to(Vector2(15.0, -35.0)) < 125.0:
						continue
					# Alpine orange/black snow pole along every outer shoulder sample
					pole_shaft_xforms.append(Transform3D(Basis.IDENTITY, Vector3(e2.x, ey + 0.72, e2.y)))
					pole_band_xforms.append(Transform3D(Basis.IDENTITY, Vector3(e2.x, ey + 1.08, e2.y)))
					# Steel cliff guardrail on steep drop-off side (> 1.4m drop 3.5m outboard)
					var out2: Vector2 = e2 + nrm2 * (3.5 * float(side))
					var out_y: float = _snap_y(Vector3(out2.x, ey, out2.y))
					if ey - out_y > 1.4:
						rail_post_xforms.append(Transform3D(basis_r, Vector3(e2.x, ey + 0.42, e2.y)))
						var beam_len: float = minf(step_hwy * 0.96, slen / float(steps))
						rail_beam_xforms.append(Transform3D(basis_r.scaled_local(Vector3(0.08, 0.24, beam_len)), Vector3(e2.x, ey + 0.68, e2.y)))

	var curb_vis: float = 120.0 if is_web else 240.0
	var pole_vis: float = 110.0 if is_web else 220.0
	var rail_vis: float = 150.0 if is_web else 320.0

	_add_border_mm(root, "OuterSnowCurbs", _make_box_mesh(Vector3(1.0, 1.0, 1.0), curb_mat), curb_xforms, curb_vis)
	_add_border_mm(root, "OuterCurbSnowCaps", _make_box_mesh(Vector3(1.0, 1.0, 1.0), snow_cap_mat), snow_cap_xforms, curb_vis)
	_add_border_mm(root, "AlpineSnowPoles_Orange", _make_box_mesh(Vector3(0.085, 1.44, 0.085), pole_orange_mat), pole_shaft_xforms, pole_vis)
	_add_border_mm(root, "AlpineSnowPoles_BlackBand", _make_box_mesh(Vector3(0.095, 0.22, 0.095), pole_black_mat), pole_band_xforms, pole_vis)
	_add_border_mm(root, "CliffGuardrailPosts", _make_box_mesh(Vector3(0.11, 0.84, 0.11), rail_steel_mat), rail_post_xforms, rail_vis)
	_add_border_mm(root, "CliffGuardrailBeams", _make_box_mesh(Vector3(1.0, 1.0, 1.0), rail_steel_mat), rail_beam_xforms, rail_vis)

	_build_town_streetlights(root)

	print("[WorldPopulation] Built clean road bordering: %d curbs, %d snow poles, %d cliff rail segments and %d nearby streetlights." % [
		curb_xforms.size(), pole_shaft_xforms.size(), rail_beam_xforms.size(), _street_lights.size()
	])


func _build_town_streetlights(parent: Node3D) -> void:
	# Shared meshes keep street dressing cheap; only the eight lamps nearest the
	# player create real light at night. Lamps sit on the outer sidewalk edges.
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.12, 0.16, 0.20)
	pole_mat.metallic = 0.58
	pole_mat.roughness = 0.42
	var shade_mat := StandardMaterial3D.new()
	shade_mat.albedo_color = Color(0.16, 0.19, 0.22)
	shade_mat.metallic = 0.48
	shade_mat.roughness = 0.38
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(0.88, 0.72, 0.48)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.72, 0.38)
	glow_mat.emission_energy_multiplier = 0.0
	if is_instance_valid(_day_night):
		_day_night.register_emissive_material(glow_mat, 0.0, 1.35)

	var pole_xforms: Array[Transform3D] = []
	var arm_xforms: Array[Transform3D] = []
	var shade_xforms: Array[Transform3D] = []
	var glow_xforms: Array[Transform3D] = []
	var lamp_specs: Array[Dictionary] = []
	var pole_mesh := BoxMesh.new()
	pole_mesh.size = Vector3(0.16, 5.15, 0.16)
	pole_mesh.material = pole_mat
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(1.0, 1.0, 1.0)
	arm_mesh.material = pole_mat
	var shade_mesh := BoxMesh.new()
	shade_mesh.size = Vector3(1.0, 1.0, 1.0)
	shade_mesh.material = shade_mat
	var glow_mesh := BoxMesh.new()
	glow_mesh.size = Vector3(1.0, 1.0, 1.0)
	glow_mesh.material = glow_mat

	for hz_v in H_STREETS:
		var hz: float = float(hz_v)
		for x in [110.0, 260.0, 410.0]:
			var pos := Vector3(float(x), TOWN_Y, hz + 5.9)
			pos.y = _snap_y_short(pos)
			var toward := Vector3(0.0, 0.0, -1.0)
			_add_streetlight_xforms(pos, toward, pole_xforms, arm_xforms, shade_xforms, glow_xforms, lamp_specs)
	for vx_v in V_STREETS:
		var vx: float = float(vx_v)
		for z in [320.0, 450.0, 580.0]:
			var pos := Vector3(vx + 5.9, TOWN_Y, float(z))
			pos.y = _snap_y_short(pos)
			var toward := Vector3(-1.0, 0.0, 0.0)
			_add_streetlight_xforms(pos, toward, pole_xforms, arm_xforms, shade_xforms, glow_xforms, lamp_specs)

	_add_border_mm(parent, "TownStreetlightPoles", pole_mesh, pole_xforms, 330.0)
	_add_border_mm(parent, "TownStreetlightArms", arm_mesh, arm_xforms, 330.0)
	_add_border_mm(parent, "TownStreetlightShades", shade_mesh, shade_xforms, 330.0)
	_add_border_mm(parent, "TownStreetlightEmitters", glow_mesh, glow_xforms, 330.0)
	for spec in lamp_specs:
		var light := OmniLight3D.new()
		light.name = "TownStreetlight"
		light.position = spec["position"]
		light.light_color = Color(1.0, 0.73, 0.43)
		light.light_energy = 0.0
		light.omni_range = 10.0
		light.omni_attenuation = 1.5
		light.shadow_enabled = false
		light.visible = false
		parent.add_child(light)
		_street_lights.append(light)


func _add_streetlight_xforms(pos: Vector3, toward: Vector3, poles: Array[Transform3D], arms: Array[Transform3D], shades: Array[Transform3D], emitters: Array[Transform3D], specs: Array[Dictionary]) -> void:
	var yaw: float = atan2(-toward.x, toward.z)
	poles.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 1.0, 1.0)), pos + Vector3.UP * 2.575))
	var arm_basis := Basis(Vector3.UP, yaw)
	arm_basis = arm_basis.scaled_local(Vector3(1.35, 0.10, 0.10))
	var arm_center: Vector3 = pos + Vector3.UP * 4.78 + toward * 0.64
	arms.append(Transform3D(arm_basis, arm_center))
	var lamp_center: Vector3 = pos + Vector3.UP * 4.65 + toward * 1.28
	shades.append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(0.48, 0.16, 0.36)), lamp_center))
	emitters.append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(0.28, 0.05, 0.22)), lamp_center - Vector3.UP * 0.105))
	specs.append({"position": lamp_center})


func _add_border_mm(parent: Node, nm: String, mesh: Mesh, xforms: Array[Transform3D], vis_end: float) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = vis_end
	parent.add_child(mmi)


func _apply_web_optimizations(world_root: Node) -> void:
	# Disable real-time shadows on minor lights and cap visibility_range_end on small props for smooth WebGL FPS.
	var lights_fixed: int = 0
	for n in world_root.find_children("*", "Light3D", true, false):
		if n is DirectionalLight3D:
			continue
		var lt := n as Light3D
		if lt.shadow_enabled:
			lt.shadow_enabled = false
			lights_fixed += 1

	var props_culled: int = 0
	for n in world_root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var mn: String = String(mi.name).to_lower()
		if "prop" in mn or "pole" in mn or "lamp" in mn or "bench" in mn or "barrel" in mn or "crate" in mn or "sign" in mn or "bush" in mn or "rock" in mn:
			mi.visibility_range_end = 110.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			props_culled += 1
	print("[WorldPopulation] WebGL optimizations applied: disabled shadows on %d minor lights, culled %d small props." % [lights_fixed, props_culled])


func _build_road_height_cells(mi: MeshInstance3D, cell := 6.0) -> Dictionary:
	var out := {}
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return out
	var arr := mi.mesh.surface_get_arrays(0)
	if arr.size() <= Mesh.ARRAY_VERTEX:
		return out
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var xf := mi.global_transform
	for t in range(idx.size() / 3):
		var p := ((xf * v[idx[t * 3]]) + (xf * v[idx[t * 3 + 1]]) + (xf * v[idx[t * 3 + 2]])) / 3.0
		var k := Vector2i(int(floor(p.x / cell)), int(floor(p.z / cell)))
		if not out.has(k):
			out[k] = p.y
		else:
			out[k] = maxf(float(out[k]), p.y)
	return out


func _pt_on_any_road(p: Vector3, road_cells_list: Array, cell := 6.0) -> bool:
	var gx := int(floor(p.x / cell))
	var gz := int(floor(p.z / cell))
	for cells in road_cells_list:
		for ox in [-1, 0, 1]:
			for oz in [-1, 0, 1]:
				var k := Vector2i(gx + ox, gz + oz)
				if cells.has(k) and absf(p.y - float(cells[k])) < 4.5:
					return true
	return false


func _clip_guardrail_against_roads(world_root: Node, gr: MeshInstance3D, road_cells_list: Array, cell := 6.0) -> int:
	if gr == null or gr.mesh == null or gr.mesh.get_surface_count() == 0:
		return 0
	var arr := gr.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		return 0

	var xf := gr.global_transform
	var mat := gr.get_active_material(0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()
	var has_n := normals.size() == verts.size()
	var has_uv := uvs.size() == verts.size()
	var removed := 0
	var kept := 0

	for t in range(idx.size() / 3):
		var i0 := idx[t * 3]
		var i1 := idx[t * 3 + 1]
		var i2 := idx[t * 3 + 2]
		var ctr := ((xf * verts[i0]) + (xf * verts[i1]) + (xf * verts[i2])) / 3.0
		if _pt_on_any_road(ctr, road_cells_list, cell):
			removed += 1
			continue
		kept += 1
		for vi in [i0, i1, i2]:
			if has_n:
				st.set_normal(normals[vi])
			if has_uv:
				st.set_uv(uvs[vi])
			st.add_vertex(verts[vi])
		col_faces.append(verts[i0])
		col_faces.append(verts[i1])
		col_faces.append(verts[i2])

	if removed > 0 and kept > 0:
		var nm := st.commit()
		if mat:
			nm.surface_set_material(0, mat)
		gr.mesh = nm
		var col_body := world_root.find_child(String(gr.name) + "_ColBody", true, false) as StaticBody3D
		if col_body:
			for ch in col_body.get_children():
				if ch is CollisionShape3D:
					var poly := ConcavePolygonShape3D.new()
					poly.set_faces(col_faces)
					(ch as CollisionShape3D).shape = poly
	return removed


func _is_curb_blocking_road(p: Vector3) -> bool:
	# 1. Clear ALL 16 TownStreet intersections (generous 5.75m radius covers 0.35m curb bars at +-5.0m)
	for vx in V_STREETS:
		if absf(p.x - vx) < 5.75:
			for hz in H_STREETS:
				if absf(p.z - hz) < 5.75:
					return true
	# 2. Clear outer road ends where TownStreet connects to bridges/highways/approaches
	if absf(p.x - 42.0) < 4.5 or absf(p.x - 622.1) < 4.5 or absf(p.x - 520.0) < 4.5:
		for hz in H_STREETS:
			if absf(p.z - hz) < 5.8:
				return true
	if absf(p.z - 270.0) < 4.5 or absf(p.z - 695.0) < 4.5 or absf(p.z - 190.0) < 4.5:
		for vx in V_STREETS:
			if absf(p.x - vx) < 5.8:
				return true
	return false


func _is_curb_in_lane(ctr: Vector3) -> bool:
	# Any curb triangle whose centroid sits inside the 9.7m-wide asphalt roadway
	if ctr.x >= 40.0 and ctr.x <= 625.0:
		for hz in H_STREETS:
			if absf(ctr.z - hz) < 4.85:
				return true
	if ctr.z >= 188.0 and ctr.z <= 705.0:
		for vx in V_STREETS:
			if absf(ctr.x - vx) < 4.85:
				return true
	return false


func _remove_recon_drone(world_root: Node) -> void:
	# Hide & disable collision on the hovering ReconDrone body and all 4 rotors
	var removed := 0
	for n in world_root.find_children("*", "Node3D", true, false):
		var nl := String(n.name).to_lower()
		if "recondrone" in nl:
			_disable_node_recursive(n)
			removed += 1
	if removed > 0:
		print("[WorldPopulation] Removed %d ReconDrone nodes." % removed)


func _remove_legacy_static_helicopters(world_root: Node) -> void:
	# Hide & disable collision on all old baked AW101 static helicopter meshes
	# inside winter_rescue_world_large.glb so only the playable RescueHeli (Flight Care 2) remains.
	var removed := 0
	for n in world_root.find_children("*", "Node3D", true, false):
		var nl := String(n.name).to_lower()
		if "rescueheli" in nl or "aw101" in nl:
			_disable_node_recursive(n)
			removed += 1
	if removed > 0:
		print("[WorldPopulation] Removed %d legacy static AW101 helicopter mesh/collider nodes." % removed)


func _replace_all_legacy_world_vehicles(world_root: Node) -> void:
	# Group every non-helicopter ground vehicle mesh in winter_rescue_world_large.glb
	var groups: Dictionary = {}
	for n in world_root.find_children("*", "Node3D", true, false):
		var nm := String(n.name)
		var nl := nm.to_lower()
		if ("veh_" in nl or "tractor" in nl or "ambulance" in nl or "firetruck" in nl or "snowplow" in nl or "fieldtruck" in nl) and not ("heli" in nl):
			var prefix := nm.split("_Veh_")[0] if "_Veh_" in nm else nm
			if not groups.has(prefix):
				groups[prefix] = []
			groups[prefix].append(n)

	var variant_list := CarPackFactory.VARIANT_KEYS
	var idx := 0
	for k in groups.keys():
		var nodes: Array = groups[k]
		var full := AABB()
		var first := true
		for nd in nodes:
			if nd is MeshInstance3D:
				var mi := nd as MeshInstance3D
				var a := mi.global_transform * mi.get_aabb()
				full = a if first else full.merge(a)
				first = false
			# Hide legacy mesh & disable its collision completely
			_disable_node_recursive(nd)

		if first:
			continue
		var center := full.get_center()
		var ground_y := _snap_y_short(Vector3(center.x, full.position.y + 1.0, center.z))
		var vkey: String = variant_list[idx % variant_list.size()]
		var rig := CarPackFactory.build_car_rig(vkey, true)
		if rig.is_empty():
			continue

		var static_car := StaticBody3D.new()
		static_car.name = "ReplacedVeh_" + String(k)
		static_car.collision_layer = 2
		static_car.collision_mask = 0
		static_car.position = Vector3(center.x, ground_y, center.z)
		# Match approximate length orientation of the replaced vehicle
		static_car.rotation_degrees = Vector3(0.0, 90.0 if full.size.x > full.size.z else 0.0, 0.0)
		var vis: Node3D = rig["root"]
		static_car.add_child(vis)

		var sz: Vector3 = rig["size"]
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(sz.x * 0.94, sz.y * 0.80, sz.z * 0.96)
		cs.shape = sh
		cs.position = Vector3(0.0, sz.y * 0.48, 0.0)
		static_car.add_child(cs)

		add_child(static_car)
		_replaced_vehicles += 1
		idx += 1


func _disable_node_recursive(node: Node) -> void:
	if node is Node3D:
		(node as Node3D).visible = false
	if node is CollisionObject3D:
		var co := node as CollisionObject3D
		co.collision_layer = 0
		co.collision_mask = 0
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	for ch in node.get_children():
		_disable_node_recursive(ch)


func _snap_y_short(pos: Vector3) -> float:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space:
		var q := PhysicsRayQueryParameters3D.create(Vector3(pos.x, pos.y + 2.6, pos.z), Vector3(pos.x, pos.y - 6.0, pos.z))
		q.collision_mask = 1
		var hit: Dictionary = space.intersect_ray(q)
		if hit.has("position"):
			return (hit["position"] as Vector3).y + 0.03
	return pos.y


func _snap_y(pos: Vector3) -> float:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space:
		var q := PhysicsRayQueryParameters3D.create(Vector3(pos.x, pos.y + 18.0, pos.z), Vector3(pos.x, pos.y - 18.0, pos.z))
		q.collision_mask = 1
		var hit: Dictionary = space.intersect_ray(q)
		if hit.has("position"):
			return (hit["position"] as Vector3).y + 0.04
	return pos.y


func _densify_loop(corners: PackedVector3Array, step_m := 34.0) -> PackedVector3Array:
	# Catmull-Rom samples round the rectangular block corners instead of making
	# traffic snap through right-angle turns. Keep the curve inside each block.
	var out := PackedVector3Array()
	var n := corners.size()
	if n < 3:
		return corners.duplicate()
	for i in range(n):
		var p0: Vector3 = corners[(i - 1 + n) % n]
		var p1: Vector3 = corners[i]
		var p2: Vector3 = corners[(i + 1) % n]
		var p3: Vector3 = corners[(i + 2) % n]
		var steps := maxi(2, int(ceil(p1.distance_to(p2) / step_m)))
		for s in range(steps):
			var t: float = float(s) / float(steps)
			var t2: float = t * t
			var t3: float = t2 * t
			var p: Vector3 = 0.5 * (
				(2.0 * p1)
				+ (-p0 + p2) * t
				+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
			)
			p.y = _snap_y(Vector3(p.x, TOWN_Y, p.z))
			out.append(p)
	return out


func _get_traffic_loops() -> Array:
	# Strict right-hand-drive lane convention across ALL 6 loops so ZERO head-on
	# lane conflicts occur anywhere on the town grid:
	#   H_STREETS (horizontal): Eastbound (+X) -> hz + lane | Westbound (-X) -> hz - lane
	#   V_STREETS (vertical):   Southbound (+Z) -> vx - lane | Northbound (-Z) -> vx + lane
	var lane := 2.45
	var raw_loops := [
		# Loop 0: Outer perimeter CCW (H4 East -> V4 North -> H1 West -> V1 South)
		PackedVector3Array([
			Vector3(70 + lane, TOWN_Y, 664.2 + lane),
			Vector3(490 + lane, TOWN_Y, 664.2 + lane),
			Vector3(490 + lane, TOWN_Y, 292.0 - lane),
			Vector3(70 - lane, TOWN_Y, 292.0 - lane),
		]),
		# Loop 1: Outer perimeter CW (H1 East -> V4 South -> H4 West -> V1 North)
		PackedVector3Array([
			Vector3(70 + lane, TOWN_Y, 292.0 + lane),
			Vector3(490 - lane, TOWN_Y, 292.0 + lane),
			Vector3(490 - lane, TOWN_Y, 664.2 - lane),
			Vector3(70 + lane, TOWN_Y, 664.2 - lane),
		]),
		# Loop 2: NW residential block CW (H1 East -> V2 South -> H2 West -> V1 North)
		PackedVector3Array([
			Vector3(70 + lane, TOWN_Y, 292.0 + lane),
			Vector3(210 - lane, TOWN_Y, 292.0 + lane),
			Vector3(210 - lane, TOWN_Y, 421.2 - lane),
			Vector3(70 + lane, TOWN_Y, 421.2 - lane),
		]),
		# Loop 3: SW block CCW (H4 East -> V2 North -> H3 West -> V1 South)
		PackedVector3Array([
			Vector3(70 - lane, TOWN_Y, 664.2 + lane),
			Vector3(210 + lane, TOWN_Y, 664.2 + lane),
			Vector3(210 + lane, TOWN_Y, 550.0 - lane),
			Vector3(70 - lane, TOWN_Y, 550.0 - lane),
		]),
		# Loop 4: Center block CW (H2 East -> V3 South -> H3 West -> V2 North)
		PackedVector3Array([
			Vector3(210 + lane, TOWN_Y, 421.2 + lane),
			Vector3(350 - lane, TOWN_Y, 421.2 + lane),
			Vector3(350 - lane, TOWN_Y, 550.0 - lane),
			Vector3(210 + lane, TOWN_Y, 550.0 - lane),
		]),
		# Loop 5: East block CW (H2 East -> V4 South -> H3 West -> V3 North)
		PackedVector3Array([
			Vector3(350 + lane, TOWN_Y, 421.2 + lane),
			Vector3(490 - lane, TOWN_Y, 421.2 + lane),
			Vector3(490 - lane, TOWN_Y, 550.0 - lane),
			Vector3(350 + lane, TOWN_Y, 550.0 - lane),
		]),
	]
	var dense := []
	for rl in raw_loops:
		dense.append(_densify_loop(rl, 10.0))
	return dense


func _build_road_paths() -> void:
	var net := Node3D.new()
	net.name = "RoadNetworkPaths"
	add_child(net)
	var loops := _get_traffic_loops()
	for i in range(loops.size()):
		var p3d := Path3D.new()
		p3d.name = "TrafficLoop_%d" % i
		var curve := Curve3D.new()
		for pt in loops[i]:
			curve.add_point(pt)
		p3d.curve = curve
		net.add_child(p3d)


func _spawn_hq_interior_npcs() -> void:
	var hq_origin := Vector3(15.0, 28.85 + 0.52, -70.0)
	var specs := [
		{
			"role": "Dispatch Coordinator",
			"model": "res://assets/models/characters/Business Man.glb",
			"offset": Vector3(1.2, 0.0, 3.4),
			"yaw": 0.0,
			"mode": AmbientNPC.Mode.IDLE_SOCIAL,
			"wps": PackedVector3Array([]),
		},
		{
			"role": "HQ Briefing Officer",
			"model": "res://assets/models/characters/Swat.glb",
			"offset": Vector3(-0.2, 0.0, -3.6),
			"yaw": 180.0,
			"mode": AmbientNPC.Mode.IDLE_SOCIAL,
			"wps": PackedVector3Array([]),
		},
		{
			"role": "HQ Lobby Tech",
			"model": "res://assets/models/characters/Worker.glb",
			"offset": Vector3(-2.6, 0.0, 5.8),
			"yaw": -90.0,
			"mode": AmbientNPC.Mode.PATROL,
			"wps": PackedVector3Array([
				hq_origin + Vector3(-3.2, 0.0, 6.2),
				hq_origin + Vector3(3.8, 0.0, 6.2),
				hq_origin + Vector3(3.8, 0.0, 2.2),
			]),
		},
		{
			"role": "Garage Specialist",
			"model": "res://assets/models/characters/Worker.glb",
			"offset": Vector3(10.8, 0.0, -2.0),
			"yaw": 90.0,
			"mode": AmbientNPC.Mode.PATROL,
			"wps": PackedVector3Array([
				hq_origin + Vector3(10.5, 0.0, -4.5),
				hq_origin + Vector3(12.2, 0.0, 4.2),
			]),
		},
		{
			"role": "HQ Visitor",
			"model": "res://assets/models/characters/Casual Character.glb",
			"offset": Vector3(2.2, 0.0, -6.2),
			"yaw": -145.0,
			"mode": AmbientNPC.Mode.IDLE_SOCIAL,
			"wps": PackedVector3Array([]),
		},
	]
	for sp in specs:
		var npc := AmbientNPC.new()
		npc.role_label = sp["role"]
		npc.model_path = sp["model"]
		npc.position = hq_origin + sp["offset"]
		npc.rotation_degrees = Vector3(0.0, float(sp["yaw"]), 0.0)
		npc.mode = sp["mode"]
		npc.waypoints = sp["wps"]
		npc.walk_speed = 1.25
		npc.pause_seconds = 3.6
		add_child(npc)
		npc.setup(_player, true)
		_pedestrians.append(npc)


func _spawn_town_sidewalk_pedestrians() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 202612
	var npc_cap: int = 4 if _is_web_perf() else 999

	for i in range(H_STREETS.size()):
		var hz: float = H_STREETS[i]
		for side in [-1.0, 1.0]:
			if _pedestrians.size() >= npc_cap:
				return
			var z_walk: float = hz + float(side) * 6.4
			var x_start := 92.0 + rng.randf_range(0.0, 40.0)
			var x_end := 468.0 - rng.randf_range(0.0, 40.0)
			var p0 := Vector3(x_start, _snap_y(Vector3(x_start, TOWN_Y, z_walk)), z_walk)
			var p1 := Vector3(x_end, _snap_y(Vector3(x_end, TOWN_Y, z_walk)), z_walk)
			_make_walker(p0, PackedVector3Array([p0, p1]), rng.randf_range(1.25, 1.85), CIVILIAN_MODELS[rng.randi() % CIVILIAN_MODELS.size()])

	for i in range(V_STREETS.size()):
		var vx: float = V_STREETS[i]
		for side in [-1.0, 1.0]:
			if _pedestrians.size() >= npc_cap:
				return
			var x_walk: float = vx + float(side) * 6.4
			var z_start := 308.0 + rng.randf_range(0.0, 28.0)
			var z_end := 648.0 - rng.randf_range(0.0, 28.0)
			var p0 := Vector3(x_walk, _snap_y(Vector3(x_walk, TOWN_Y, z_start)), z_start)
			var p1 := Vector3(x_walk, _snap_y(Vector3(x_walk, TOWN_Y, z_end)), z_end)
			_make_walker(p0, PackedVector3Array([p0, p1]), rng.randf_range(1.25, 1.90), CIVILIAN_MODELS[rng.randi() % CIVILIAN_MODELS.size()])

	if _pedestrians.size() < npc_cap:
		var hq_p0 := Vector3(-12.0, _snap_y(Vector3(-12.0, 29.0, -44.0)), -44.0)
		var hq_p1 := Vector3(28.0, _snap_y(Vector3(28.0, 29.0, -44.0)), -44.0)
		_make_walker(hq_p0, PackedVector3Array([hq_p0, hq_p1]), 1.35, "res://assets/models/characters/Worker.glb")

	if _pedestrians.size() < npc_cap:
		var hq_p2 := Vector3(-18.0, _snap_y(Vector3(-18.0, 29.0, -56.0)), -56.0)
		var hq_p3 := Vector3(4.0, _snap_y(Vector3(4.0, 29.0, -56.0)), -56.0)
		_make_walker(hq_p2, PackedVector3Array([hq_p2, hq_p3]), 1.25, "res://assets/models/characters/Casual Character.glb")


func _spawn_building_and_diner_npcs() -> void:
	var npc_cap: int = 4 if _is_web_perf() else 999
	if _pedestrians.size() >= npc_cap:
		return
	if not FileAccess.file_exists("res://data/building_replacements.json"):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/building_replacements.json"))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var placements: Array = (parsed as Dictionary).get("placements", [])
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001

	var placed := 0
	for item_v in placements:
		if placed >= 18 or _pedestrians.size() >= npc_cap:
			break
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_v
		var id := String(item.get("id", ""))
		if id == "MainRescueCentre" or not (id.begins_with("TownHome_") or "Diner" in id or "Store" in id):
			continue
		var p_arr: Array = item.get("pos", [0, 0, 0])
		var bp := Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		var stand := Vector3(bp.x + rng.randf_range(-4.0, 4.0), bp.y, bp.z - 10.5)
		stand.y = _snap_y_short(stand)
		var npc := AmbientNPC.new()
		npc.role_label = "Town Resident"
		npc.model_path = CIVILIAN_MODELS[rng.randi() % CIVILIAN_MODELS.size()]
		npc.position = stand
		npc.rotation_degrees = Vector3(0.0, rng.randf_range(0.0, 360.0), 0.0)
		npc.mode = AmbientNPC.Mode.IDLE_SOCIAL
		add_child(npc)
		npc.setup(_player, false)
		_pedestrians.append(npc)
		placed += 1


func _make_walker(start_pos: Vector3, wps: PackedVector3Array, spd: float, model_path: String) -> AmbientNPC:
	var npc := AmbientNPC.new()
	npc.model_path = model_path
	npc.position = start_pos
	npc.waypoints = wps
	npc.walk_speed = spd
	npc.pause_seconds = randf_range(1.2, 3.2)
	npc.mode = AmbientNPC.Mode.PATROL
	add_child(npc)
	npc.setup(_player, true)
	_pedestrians.append(npc)
	return npc


func _spawn_dense_ai_traffic() -> void:
	# Desktop: 28 real physics-based VehicleBody3D cars across 6 distinct road loops.
	# WebGL: 8 lightweight kinematic Node3D cars (zero VehicleBody3D physics overhead!),
	#        moving smoothly along the road loop splines with visual wheel spin & 1 short
	#        forward raycast checked every 0.25s.
	var loops := _get_traffic_loops()
	var is_web: bool = _is_web_perf()
	var counts: Array = [2, 2, 1, 1, 1, 1] if is_web else [6, 6, 4, 4, 4, 4]
	var variants := CarPackFactory.VARIANT_KEYS
	var global_idx := 0

	var used_spawns: Array[Vector3] = []
	for l_idx in range(loops.size()):
		var wps: PackedVector3Array = loops[l_idx]
		var n_cars: int = counts[l_idx]
		for c in range(n_cars):
			var start_i := int(floor(float(c) * float(wps.size()) / float(n_cars))) % wps.size()
			# Ensure >= 18m spacing from all previously spawned cars across all loops
			var chosen_i := start_i
			var found_clear := false
			for attempt in range(wps.size()):
				var test_i := (start_i + attempt) % wps.size()
				var tp := wps[test_i]
				var clear := true
				for prev in used_spawns:
					if tp.distance_to(prev) < 18.0:
						clear = false
						break
				if clear:
					chosen_i = test_i
					found_clear = true
					break
			if not found_clear:
				continue
			used_spawns.append(wps[chosen_i])
			var vkey: String = variants[global_idx % variants.size()]
			var speed := 9.2 + float(global_idx % 4) * 1.4
			if is_web:
				var rig := CarPackFactory.build_car_rig(vkey, true)
				if rig.is_empty():
					continue
				var holder := Node3D.new()
				holder.name = "TrafficKinematicCar_%d" % global_idx
				var vis: Node3D = rig["root"]
				for mi in vis.find_children("*", "MeshInstance3D", true, false):
					(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				holder.add_child(vis)
				holder.position = wps[chosen_i]
				var next_p: Vector3 = wps[(chosen_i + 1) % wps.size()]
				var init_dir := next_p - wps[chosen_i]
				if init_dir.length_squared() > 0.01:
					holder.rotation.y = atan2(-init_dir.x, -init_dir.z)
				add_child(holder)
				var wheel_nodes: Array[Node3D] = []
				for wn in vis.find_children("*", "Node3D", true, false):
					var wnl := String(wn.name).to_lower()
					if "wheel" in wnl or "tire" in wnl or "tyre" in wnl:
						wheel_nodes.append(wn as Node3D)
				_web_traffic_cars.append({
					"node": holder,
					"wps": wps,
					"idx": (chosen_i + 1) % wps.size(),
					"speed": speed,
					"wheels": wheel_nodes,
					"ray_timer": randf_range(0.0, 0.25),
					"blocked": false,
				})
			else:
				var car := AITrafficCar.new()
				car.name = "TrafficPhysCar_%d" % global_idx
				add_child(car)
				car.setup(vkey, wps, chosen_i, speed, _day_night, _player)
				_traffic_cars.append(car)
			global_idx += 1

	for car in _traffic_cars:
		car.pedestrian_refs = _pedestrians
		car.traffic_refs = _traffic_cars


func _update_web_kinematic_traffic(delta: float) -> void:
	if _web_traffic_cars.is_empty():
		return
	var space := get_world_3d().direct_space_state if get_world_3d() else null
	for entry in _web_traffic_cars:
		var node := entry.get("node") as Node3D
		if not is_instance_valid(node):
			continue
		var wps: PackedVector3Array = entry["wps"]
		if wps.is_empty():
			continue
		# 1 short forward raycast checked every 0.25s
		entry["ray_timer"] = float(entry["ray_timer"]) - delta
		if float(entry["ray_timer"]) <= 0.0:
			entry["ray_timer"] = 0.25
			var is_blocked := false
			if space:
				var fwd := -node.global_transform.basis.z.normalized()
				var from_p := node.global_position + Vector3.UP * 0.9 + fwd * 2.2
				var to_p := from_p + fwd * 6.5
				var q := PhysicsRayQueryParameters3D.create(from_p, to_p)
				q.collision_mask = 3
				var hit := space.intersect_ray(q)
				if hit.has("position"):
					is_blocked = true
			entry["blocked"] = is_blocked
		if bool(entry["blocked"]):
			continue
		var idx: int = int(entry["idx"])
		var target: Vector3 = wps[idx]
		var diff := target - node.position
		var dist := diff.length()
		if dist < 2.2:
			idx = (idx + 1) % wps.size()
			entry["idx"] = idx
			target = wps[idx]
			diff = target - node.position
			dist = diff.length()
		if dist > 0.01:
			var dir := diff / dist
			var spd := float(entry["speed"])
			node.position += dir * minf(dist, spd * delta)
			var target_yaw := atan2(-dir.x, -dir.z)
			node.rotation.y = lerp_angle(node.rotation.y, target_yaw, clampf(delta * 5.0, 0.0, 1.0))
			var wheels: Array = entry["wheels"]
			var spin := spd * delta * 2.8
			for w in wheels:
				if is_instance_valid(w):
					(w as Node3D).rotate_x(-spin)
