class_name HQInterior
extends Node3D

## Lightweight, walkable structural interior blockout for the Rescue Agency HQ
## (MainRescueCentre / jp_rescue_centre.glb).
## Rooms:
##   1. Main Lobby / Dispatch Room  (front-center: x in [-6.5, 7.2], z in [-0.5, 8.8])
##   2. Briefing Area               (rear-center:  x in [-6.5, 7.2], z in [-9.0, -0.5])
##   3. Garage Bay Access           (right wing:   x in [7.2, 15.4], z in [-9.0, 8.8])
## Open entrance doorway at local x = -6.6, z in [4.5, 8.4], connected by a gentle ramp.

const FLOOR_Y := 0.52
const CEIL_Y := 3.92
const WALL_H := 3.40

var _interior_lights: Array[OmniLight3D] = []


func build(day_night: DayNightSystem = null) -> void:
	var floor_mat := _mat(Color(0.28, 0.31, 0.36), 0.78)
	var garage_mat := _mat(Color(0.24, 0.26, 0.29), 0.84)
	var wall_mat := _mat(Color(0.76, 0.75, 0.73), 0.88)
	var trim_mat := _mat(Color(0.18, 0.22, 0.28), 0.65)
	var accent_mat := _mat(Color(0.78, 0.22, 0.18), 0.50)
	var ceil_mat := _mat(Color(0.84, 0.84, 0.86), 0.90)
	var wood_mat := _mat(Color(0.42, 0.30, 0.21), 0.72)
	var safety_mat := _mat(Color(0.95, 0.72, 0.18), 0.62)

	# 1. Walkable floors (Lobby + Briefing + Garage) with solid StaticBody3D colliders
	_add_solid_box(Vector3(0.35, FLOOR_Y - 0.10, 0.0), Vector3(13.8, 0.20, 18.2), floor_mat, "InteriorFloor_Main")
	_add_solid_box(Vector3(11.3, FLOOR_Y - 0.10, 0.0), Vector3(8.2, 0.20, 18.2), garage_mat, "InteriorFloor_Garage")

	# Gentle entry ramp bridging exterior courtyard (y ~ 0.0) up to lobby floor (y = 0.52)
	var ramp_body := StaticBody3D.new()
	ramp_body.name = "EntranceRamp"
	ramp_body.position = Vector3(-8.05, 0.24, 6.45)
	ramp_body.rotation_degrees = Vector3(0.0, 0.0, 10.2)
	var ramp_mesh := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(3.15, 0.16, 4.15)
	rm.material = garage_mat
	ramp_mesh.mesh = rm
	ramp_body.add_child(ramp_mesh)
	var ramp_col := CollisionShape3D.new()
	var rsh := BoxShape3D.new()
	rsh.size = rm.size
	ramp_col.shape = rsh
	ramp_body.add_child(ramp_col)
	add_child(ramp_body)

	# Keep doorway marker sign cleanly visible from outside courtyard
	_add_room_sign("HQ ENTRANCE  →", Vector3(-7.0, FLOOR_Y + 3.05, 6.45), -90.0)

	# 2. Ceiling slab (keeps interior enclosed & readable)
	_add_solid_box(Vector3(4.45, CEIL_Y + 0.10, 0.0), Vector3(22.0, 0.20, 18.2), ceil_mat, "InteriorCeiling")

	# 3. Perimeter reinforcement walls (leaving the doorway at x = -6.55, z in [4.5, 8.4] COMPLETELY OPEN)
	_add_solid_box(Vector3(4.45, FLOOR_Y + WALL_H * 0.5, -9.15), Vector3(22.0, WALL_H, 0.26), wall_mat, "Wall_North")
	_add_solid_box(Vector3(15.45, FLOOR_Y + WALL_H * 0.5, 0.0), Vector3(0.26, WALL_H, 18.4), wall_mat, "Wall_East")
	# Also keep the courtyard bay opening wide so players entering from the front sees warm interior
	_add_solid_box(Vector3(0.35, FLOOR_Y + WALL_H * 0.5, 9.15), Vector3(13.6, WALL_H, 0.26), wall_mat, "Wall_South_Left")
	_add_solid_box(Vector3(11.3, FLOOR_Y + WALL_H * 0.5, 9.15), Vector3(8.2, WALL_H, 0.26), wall_mat, "Wall_South_East")
	# West wall stops cleanly south of doorway (z = 4.4)
	_add_solid_box(Vector3(-6.55, FLOOR_Y + WALL_H * 0.5, -2.35), Vector3(0.26, WALL_H, 13.6), wall_mat, "Wall_WestSolid")

	# Subtle rescue red accent stripe along north & south walls
	_add_visual_box(Vector3(0.35, FLOOR_Y + 1.25, -8.98), Vector3(13.4, 0.16, 0.05), accent_mat)
	_add_visual_box(Vector3(0.35, FLOOR_Y + 1.25, 8.98), Vector3(13.4, 0.16, 0.05), accent_mat)

	# 4. Partition: Main Lobby / Dispatch <-> Briefing Area (at z = -0.5, wide 3.2m center doorway)
	_add_solid_box(Vector3(-3.8, FLOOR_Y + WALL_H * 0.5, -0.5), Vector3(5.5, WALL_H, 0.22), wall_mat, "Part_Briefing_L")
	_add_solid_box(Vector3(4.4, FLOOR_Y + WALL_H * 0.5, -0.5), Vector3(5.6, WALL_H, 0.22), wall_mat, "Part_Briefing_R")
	_add_solid_box(Vector3(0.30, FLOOR_Y + WALL_H - 0.38, -0.5), Vector3(2.9, 0.76, 0.24), trim_mat, "Part_Briefing_Header")

	# 5. Partition: Main Lobby / Briefing <-> Garage Bay (at x = 7.2, wide 3.8m doorway to garage!)
	_add_solid_box(Vector3(7.2, FLOOR_Y + WALL_H * 0.5, -5.8), Vector3(0.24, WALL_H, 6.4), wall_mat, "Part_Garage_N")
	_add_solid_box(Vector3(7.2, FLOOR_Y + WALL_H * 0.5, 6.2), Vector3(0.24, WALL_H, 5.6), wall_mat, "Part_Garage_S")
	_add_solid_box(Vector3(7.2, FLOOR_Y + WALL_H - 0.35, 0.4), Vector3(0.26, 0.70, 6.2), trim_mat, "Part_Garage_Header")

	# Minimal clean structural blockout props (dispatch desk, briefing table, board, bay stripes)
	_add_solid_box(Vector3(1.2, FLOOR_Y + 0.52, 4.4), Vector3(3.8, 1.04, 1.05), wood_mat, "DispatchCounter")
	_add_visual_box(Vector3(1.2, FLOOR_Y + 1.06, 4.4), Vector3(3.9, 0.08, 1.15), trim_mat)

	_add_solid_box(Vector3(-0.2, FLOOR_Y + 0.40, -5.0), Vector3(4.2, 0.80, 1.6), wood_mat, "BriefingTable")
	_add_visual_box(Vector3(-0.2, FLOOR_Y + 2.15, -8.92), Vector3(4.8, 1.8, 0.12), trim_mat)
	# Painted guide lines in garage bay
	_add_visual_box(Vector3(11.3, FLOOR_Y + 0.015, -2.5), Vector3(6.2, 0.02, 0.22), safety_mat)
	_add_visual_box(Vector3(11.3, FLOOR_Y + 0.015, 2.5), Vector3(6.2, 0.02, 0.22), safety_mat)

	# Room header signage (clean Label3D, zero asset cost)
	_add_room_sign("DISPATCH LOBBY", Vector3(0.3, FLOOR_Y + 2.75, 0.0), 0.0)
	_add_room_sign("BRIEFING AREA", Vector3(0.3, FLOOR_Y + 2.75, -1.1), 180.0)
	_add_room_sign("GARAGE BAY", Vector3(7.0, FLOOR_Y + 2.75, 0.4), -90.0)

	# 6. Warm readable interior lighting synced with DayNightSystem
	var light_positions := [
		Vector3(-2.5, CEIL_Y - 0.35, 5.2),  # Lobby entry
		Vector3(3.2, CEIL_Y - 0.35, 4.0),   # Dispatch desk
		Vector3(0.0, CEIL_Y - 0.35, -4.8),  # Briefing table
		Vector3(11.2, CEIL_Y - 0.35, -3.8), # Garage bay north
		Vector3(11.2, CEIL_Y - 0.35, 3.8),  # Garage bay south
	]
	var fixture_mat := StandardMaterial3D.new()
	fixture_mat.albedo_color = Color(1.0, 0.94, 0.82)
	fixture_mat.emission_enabled = true
	fixture_mat.emission = Color(1.0, 0.86, 0.62)
	fixture_mat.emission_energy_multiplier = 2.0

	for lp in light_positions:
		_add_visual_box(lp + Vector3(0.0, 0.24, 0.0), Vector3(1.6, 0.08, 0.34), fixture_mat)
		var omni := OmniLight3D.new()
		omni.position = lp
		omni.light_color = Color(1.0, 0.84, 0.62)
		omni.light_energy = 2.4
		omni.omni_range = 16.0
		omni.omni_attenuation = 1.15
		omni.shadow_enabled = false
		add_child(omni)
		_interior_lights.append(omni)
		if day_night:
			day_night.register_night_light(omni, 1.8, 3.8)


func _mat(col: Color, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	return m


func _add_visual_box(pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _add_solid_box(pos: Vector3, sz: Vector3, mat: Material, node_name: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0

	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	body.add_child(mi)

	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	body.add_child(cs)

	add_child(body)
	return body


func _add_room_sign(txt: String, pos: Vector3, yaw_deg: float) -> void:
	var l := Label3D.new()
	l.text = txt
	l.position = pos
	l.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	l.font_size = 28
	l.pixel_size = 0.008
	l.modulate = Color(1.0, 0.92, 0.78)
	l.outline_size = 6
	add_child(l)
