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
var _replaced_vehicles: int = 0
var _player: Node3D
var _day_night: DayNightSystem


func populate(player: Node3D, day_night: DayNightSystem, world_root: Node = null) -> void:
	_player = player
	_day_night = day_night

	if world_root:
		_fix_road_curb_barriers(world_root)
		_remove_legacy_static_helicopters(world_root)
		_replace_all_legacy_world_vehicles(world_root)

	_build_road_paths()
	_spawn_hq_interior_npcs()
	_spawn_town_sidewalk_pedestrians()
	_spawn_building_and_diner_npcs()
	_spawn_dense_ai_traffic()

	print("[WorldPopulation] Replaced %d legacy vehicles | %d ambient NPCs | %d physics AI traffic cars." % [
		_replaced_vehicles, _pedestrians.size(), _traffic_cars.size()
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

	# Prevent faint low-res fence shadow diamonds near HQ helipad
	var fence := world_root.find_child("HQ_PerimeterFence", true, false) as GeometryInstance3D
	if fence:
		fence.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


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
	# Subdivide long straight road segments into smooth, terrain-snapped waypoints
	var out := PackedVector3Array()
	var n := corners.size()
	for i in range(n):
		var a := corners[i]
		var b := corners[(i + 1) % n]
		var dist := a.distance_to(b)
		var steps := maxi(1, int(ceil(dist / step_m)))
		for s in range(steps):
			var u := float(s) / float(steps)
			var p := a.lerp(b, u)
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
		dense.append(_densify_loop(rl, 34.0))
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

	for i in range(H_STREETS.size()):
		var hz: float = H_STREETS[i]
		for side in [-1.0, 1.0]:
			var z_walk: float = hz + float(side) * 6.4
			var x_start := 92.0 + rng.randf_range(0.0, 40.0)
			var x_end := 468.0 - rng.randf_range(0.0, 40.0)
			var p0 := Vector3(x_start, _snap_y(Vector3(x_start, TOWN_Y, z_walk)), z_walk)
			var p1 := Vector3(x_end, _snap_y(Vector3(x_end, TOWN_Y, z_walk)), z_walk)
			_make_walker(p0, PackedVector3Array([p0, p1]), rng.randf_range(1.25, 1.85), CIVILIAN_MODELS[rng.randi() % CIVILIAN_MODELS.size()])

	for i in range(V_STREETS.size()):
		var vx: float = V_STREETS[i]
		for side in [-1.0, 1.0]:
			var x_walk: float = vx + float(side) * 6.4
			var z_start := 308.0 + rng.randf_range(0.0, 28.0)
			var z_end := 648.0 - rng.randf_range(0.0, 28.0)
			var p0 := Vector3(x_walk, _snap_y(Vector3(x_walk, TOWN_Y, z_start)), z_start)
			var p1 := Vector3(x_walk, _snap_y(Vector3(x_walk, TOWN_Y, z_end)), z_end)
			_make_walker(p0, PackedVector3Array([p0, p1]), rng.randf_range(1.25, 1.90), CIVILIAN_MODELS[rng.randi() % CIVILIAN_MODELS.size()])

	var hq_p0 := Vector3(-12.0, _snap_y(Vector3(-12.0, 29.0, -44.0)), -44.0)
	var hq_p1 := Vector3(28.0, _snap_y(Vector3(28.0, 29.0, -44.0)), -44.0)
	_make_walker(hq_p0, PackedVector3Array([hq_p0, hq_p1]), 1.35, "res://assets/models/characters/Worker.glb")

	var hq_p2 := Vector3(-18.0, _snap_y(Vector3(-18.0, 29.0, -56.0)), -56.0)
	var hq_p3 := Vector3(4.0, _snap_y(Vector3(4.0, 29.0, -56.0)), -56.0)
	_make_walker(hq_p2, PackedVector3Array([hq_p2, hq_p3]), 1.25, "res://assets/models/characters/Casual Character.glb")


func _spawn_building_and_diner_npcs() -> void:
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
		if placed >= 18:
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
	# 28 real physics-based VehicleBody3D cars spread evenly across all 6 distinct road loops!
	var loops := _get_traffic_loops()
	var counts := [6, 6, 4, 4, 4, 4]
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
			var car := AITrafficCar.new()
			car.name = "TrafficPhysCar_%d" % global_idx
			var vkey: String = variants[global_idx % variants.size()]
			var speed := 9.2 + float(global_idx % 4) * 1.4
			add_child(car)
			car.setup(vkey, wps, chosen_i, speed, _day_night, _player)
			_traffic_cars.append(car)
			global_idx += 1

	for car in _traffic_cars:
		car.pedestrian_refs = _pedestrians
		car.traffic_refs = _traffic_cars
