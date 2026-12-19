class_name WinterFoliage
extends Node3D

## Scatters stylized wind-swaying white alpine grass tufts, pale frosted shrubs,
## and tiny snow-blossom flowers across the snowfields using fast MultiMesh chunks.
## Strictly avoids asphalt roads, intersections, HQ pad, and helipads.

const H_STREETS := [292.0, 421.2, 550.0, 664.2]
const V_STREETS := [70.0, 210.0, 350.0, 490.0]

var _grass_mat: ShaderMaterial
var _flower_mat: ShaderMaterial
var _shrub_mat: ShaderMaterial
var _day_night: Node
var _elapsed: float = 0.0


func populate(day_night: Node = null) -> void:
	_day_night = day_night
	var grass_shader := load("res://shaders/white_grass.gdshader") as Shader
	if grass_shader == null:
		return

	_grass_mat = ShaderMaterial.new()
	_grass_mat.shader = grass_shader
	_grass_mat.set_shader_parameter("root_color", Color(0.56, 0.65, 0.76))
	_grass_mat.set_shader_parameter("tip_color", Color(0.95, 0.97, 1.0))
	_grass_mat.set_shader_parameter("wind_speed", 1.55)
	_grass_mat.set_shader_parameter("wind_strength", 0.24)
	_grass_mat.set_shader_parameter("is_flower", 0.0)

	_flower_mat = ShaderMaterial.new()
	_flower_mat.shader = grass_shader
	_flower_mat.set_shader_parameter("root_color", Color(0.62, 0.72, 0.84))
	_flower_mat.set_shader_parameter("tip_color", Color(0.96, 0.98, 1.0))
	_flower_mat.set_shader_parameter("flower_color", Color(0.82, 0.90, 1.0))
	_flower_mat.set_shader_parameter("wind_speed", 1.85)
	_flower_mat.set_shader_parameter("wind_strength", 0.28)
	_flower_mat.set_shader_parameter("is_flower", 1.0)

	_shrub_mat = ShaderMaterial.new()
	_shrub_mat.shader = grass_shader
	_shrub_mat.set_shader_parameter("root_color", Color(0.46, 0.56, 0.68))
	_shrub_mat.set_shader_parameter("tip_color", Color(0.92, 0.95, 0.99))
	_shrub_mat.set_shader_parameter("wind_speed", 1.15)
	_shrub_mat.set_shader_parameter("wind_strength", 0.14)
	_shrub_mat.set_shader_parameter("is_flower", 0.0)

	var grass_mesh := _build_grass_tuft_mesh(_grass_mat, 10, 0.82, 0.14, 0.42)
	var flower_mesh := _build_flower_tuft_mesh(_flower_mat)
	var shrub_mesh := _build_grass_tuft_mesh(_shrub_mat, 14, 1.15, 0.25, 0.68)

	var rng := RandomNumberGenerator.new()
	rng.seed = 42069

	var grass_xfs: Array[Transform3D] = []
	var flower_xfs: Array[Transform3D] = []
	var shrub_xfs: Array[Transform3D] = []

	# Focus lush density across playable scenic zones:
	var zones := [
		{"cx": 280.0, "cz": 475.0, "rx": 245.0, "rz": 225.0, "grass": 4600, "flowers": 680, "shrubs": 340},
		{"cx": 15.0, "cz": -48.0, "rx": 135.0, "rz": 115.0, "grass": 1800, "flowers": 280, "shrubs": 180},
		{"cx": 180.0, "cz": 175.0, "rx": 220.0, "rz": 140.0, "grass": 1600, "flowers": 220, "shrubs": 150},
		{"cx": -220.0, "cz": 220.0, "rx": 180.0, "rz": 180.0, "grass": 900, "flowers": 140, "shrubs": 100},
	]

	var space := get_world_3d().direct_space_state
	if space == null:
		return

	for z in zones:
		_scatter_zone(space, rng, z, "grass", grass_xfs)
		_scatter_zone(space, rng, z, "flowers", flower_xfs)
		_scatter_zone(space, rng, z, "shrubs", shrub_xfs)

	_make_multimesh("WhiteGrassTufts", grass_mesh, grass_xfs, 260.0)
	_make_multimesh("WhiteAlpineFlowers", flower_mesh, flower_xfs, 200.0)
	_make_multimesh("WhiteWinterShrubs", shrub_mesh, shrub_xfs, 320.0)

	print("[WinterFoliage] Spawned %d white grass tufts, %d frosted flower clusters, %d winter shrubs." % [
		grass_xfs.size(), flower_xfs.size(), shrub_xfs.size()
	])


func set_wind_strength(wind: float) -> void:
	var w := clampf(wind, 0.4, 2.5)
	if _grass_mat:
		_grass_mat.set_shader_parameter("wind_speed", 1.2 + w * 0.9)
		_grass_mat.set_shader_parameter("wind_strength", 0.14 + w * 0.16)
	if _flower_mat:
		_flower_mat.set_shader_parameter("wind_speed", 1.4 + w * 1.0)
		_flower_mat.set_shader_parameter("wind_strength", 0.18 + w * 0.18)
	if _shrub_mat:
		_shrub_mat.set_shader_parameter("wind_speed", 0.9 + w * 0.6)
		_shrub_mat.set_shader_parameter("wind_strength", 0.08 + w * 0.10)


func _scatter_zone(
	space: PhysicsDirectSpaceState3D,
	rng: RandomNumberGenerator,
	z: Dictionary,
	key: String,
	out_xfs: Array[Transform3D]
) -> void:
	var count := int(z[key])
	var cx := float(z["cx"])
	var cz := float(z["cz"])
	var rx := float(z["rx"])
	var rz := float(z["rz"])
	for _i in range(count):
		var px := cx + rng.randf_range(-rx, rx)
		var pz := cz + rng.randf_range(-rz, rz)
		if _is_excluded_area(px, pz):
			continue
		var q := PhysicsRayQueryParameters3D.create(Vector3(px, 240.0, pz), Vector3(px, -30.0, pz))
		q.collision_mask = 1
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var col := hit.get("collider") as Node
		if col == null:
			continue
		var cname := String(col.name).to_lower()
		# Only grow on natural terrain/snow — NEVER on asphalt roads, bridges, roofs, or HQ pad!
		if not ("terrain" in cname or "snow" in cname):
			continue
		var n: Vector3 = hit["normal"]
		if n.y < 0.72:
			continue
		var pos: Vector3 = hit["position"]
		if pos.y < 2.0 or pos.y > 260.0:
			continue
		var s := rng.randf_range(0.75, 1.48) if key == "grass" else rng.randf_range(0.85, 1.38)
		var yaw := rng.randf_range(0.0, TAU)
		var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s * rng.randf_range(0.85, 1.32), s))
		out_xfs.append(Transform3D(b, pos - Vector3(0.0, 0.04, 0.0)))


func _is_excluded_area(x: float, z: float) -> bool:
	# HQ Compound concrete pad & helipads
	if x > -52.0 and x < 82.0 and z > -100.0 and z < 4.0:
		return true
	# Town grid streets (keep asphalt + curbs clear)
	if x > 38.0 and x < 626.0:
		for hz in H_STREETS:
			if absf(z - hz) < 7.2:
				return true
	if z > 186.0 and z < 708.0:
		for vx in V_STREETS:
			if absf(x - vx) < 7.2:
				return true
	return false


func _build_grass_tuft_mesh(mat: Material, blades: int, height: float, width: float, spread: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = blades * 997

	for i in range(blades):
		var ang := float(i) / float(blades) * TAU + rng.randf_range(-0.32, 0.32)
		var rad := rng.randf_range(0.03, spread)
		var bx := cos(ang) * rad
		var bz := sin(ang) * rad
		var h := height * rng.randf_range(0.72, 1.24)
		var w := width * rng.randf_range(0.8, 1.2)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-dir.z, 0.0, dir.x) * (w * 0.5)
		var lean := dir * rng.randf_range(0.06, 0.24)

		var p0 := Vector3(bx, 0.0, bz) - side
		var p1 := Vector3(bx, 0.0, bz) + side
		var p2 := Vector3(bx, h * 0.52, bz) - side * 0.55 + lean * 0.42
		var p3 := Vector3(bx, h * 0.52, bz) + side * 0.55 + lean * 0.42
		var tip := Vector3(bx, h, bz) + lean

		var n := side.cross(Vector3.UP).normalized()
		# Lower quad
		_add_tri(st, p0, p1, p3, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0.48), n)
		_add_tri(st, p0, p3, p2, Vector2(0, 1), Vector2(1, 0.48), Vector2(0, 0.48), n)
		# Tapered tip triangle
		_add_tri(st, p2, p3, tip, Vector2(0, 0.48), Vector2(1, 0.48), Vector2(0.5, 0.0), n)

	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _build_flower_tuft_mesh(mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7711
	for i in range(5):
		var ang := float(i) / 5.0 * TAU + rng.randf_range(-0.25, 0.25)
		var rad := rng.randf_range(0.05, 0.22)
		var bx := cos(ang) * rad
		var bz := sin(ang) * rad
		var h := rng.randf_range(0.42, 0.68)
		var lean := Vector3(cos(ang), 0.0, sin(ang)) * 0.12
		# Thin stem
		var sw := 0.03
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * sw
		var s0 := Vector3(bx, 0.0, bz) - side
		var s1 := Vector3(bx, 0.0, bz) + side
		var top := Vector3(bx, h, bz) + lean
		var n := side.cross(Vector3.UP).normalized()
		_add_tri(st, s0, s1, top, Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0.2), n)
		# Small diamond blossom cap at tip
		var fsz := 0.095
		var c0 := top + Vector3(-fsz, 0.02, 0.0)
		var c1 := top + Vector3(0.0, 0.04, -fsz)
		var c2 := top + Vector3(fsz, 0.02, 0.0)
		var c3 := top + Vector3(0.0, 0.04, fsz)
		_add_tri(st, c0, c1, c2, Vector2(0.2, 0.05), Vector2(0.5, 0.0), Vector2(0.8, 0.05), Vector3.UP)
		_add_tri(st, c0, c2, c3, Vector2(0.2, 0.05), Vector2(0.8, 0.05), Vector2(0.5, 0.0), Vector3.UP)
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, n: Vector3) -> void:
	st.set_normal(n); st.set_uv(ua); st.add_vertex(a)
	st.set_normal(n); st.set_uv(ub); st.add_vertex(b)
	st.set_normal(n); st.set_uv(uc); st.add_vertex(c)


func _make_multimesh(node_name: String, mesh: Mesh, xfs: Array[Transform3D], vis_end: float) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = vis_end
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	add_child(mmi)
