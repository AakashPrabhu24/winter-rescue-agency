class_name WorldUpgrades
extends Node3D

## Builds 4 major world upgrades cleanly on top of winter_rescue_world_large.glb:
##   1. Smooth rounded town intersections & outer corner fillets
##   2. Soft depth-tested world boundary rim + containment + border checkpoint
##   3. Low-profile distant alpine horizon blended into the winter sky

const BORDER_CENTER := Vector3(120.0, 10.0, -180.0)
const BORDER_RADIUS := 1480.0
const CONTAIN_RADIUS := 1450.0

const H_STREETS := [292.0, 421.2, 550.0, 664.2]
const V_STREETS := [70.0, 210.0, 350.0, 490.0]
const TOWN_Y := 9.83

const HELIPAD_POS := Vector3(-10.0, 36.8, -27.0)
const HELIPAD_GROUND_Y := 28.90
const HELIPAD_RADIUS := 9.4

var _player: Node3D
var _car: Node3D
var _heli: Node3D
var _beacon_lights: Array[OmniLight3D] = []
var _elapsed: float = 0.0


func build(world_root: Node, player: Node3D, car: Node3D, heli: Node3D, sky_sphere: Node3D = null) -> void:
	_player = player
	_car = car
	_heli = heli

	# Keep the sky panorama centered and large enough to cover the softened horizon.
	if sky_sphere:
		sky_sphere.scale = Vector3(3.2, 3.2, 3.2)

	# Rooftop helipad is now built directly on top of Rescue Agency HQ v3 (Anchor_RoofHelipad) —
	# hide old flat ground helipad disc/markings and skip standalone outdoor steel tower!
	if world_root:
		for nm in [
			"HQ_Helipad_0", "Helipad_H_C_0", "Helipad_H_L_0", "Helipad_H_R_0", "Light_Helipad_1", "VFX_HeliRotorWash_1",
			"HQ_Helipad_1", "Helipad_H_C_1", "Helipad_H_L_1", "Helipad_H_R_1", "Light_Helipad_2", "VFX_HeliRotorWash_2",
		]:
			var old_n := world_root.find_child(nm, true, false) as Node3D
			if old_n:
				old_n.visible = false
	_upgrade_town_intersections()
	_build_world_border_and_tollgate()
	_build_outer_world_horizon()
	print("[WorldUpgrades] Built rounded town intersections, depth-tested boundary, checkpoint and soft alpine horizon.")


func _physics_process(_delta: float) -> void:
	# Soft world border containment for player, Kia Tasman, and Rescue Helicopter
	for actor in [_player, _car, _heli]:
		if not is_instance_valid(actor):
			continue
		var p: Vector3 = actor.global_position
		var offset := Vector2(p.x - BORDER_CENTER.x, p.z - BORDER_CENTER.z)
		var dist := offset.length()
		if dist > CONTAIN_RADIUS:
			var n := offset / dist
			actor.global_position.x = BORDER_CENTER.x + n.x * CONTAIN_RADIUS
			actor.global_position.z = BORDER_CENTER.z + n.y * CONTAIN_RADIUS
			if actor is RigidBody3D:
				var rb := actor as RigidBody3D
				var v := rb.linear_velocity
				var vn := v.x * n.x + v.z * n.y
				if vn > 0.0:
					rb.linear_velocity.x -= n.x * vn * 1.15
					rb.linear_velocity.z -= n.y * vn * 1.15


func _process(delta: float) -> void:
	_elapsed += delta
	# Subtle sequential amber/green pulse around elevated helipad perimeter lights
	for i in range(_beacon_lights.size()):
		var l := _beacon_lights[i]
		if is_instance_valid(l):
			var p := 0.55 + 0.45 * sin(_elapsed * 3.8 + float(i) * 0.78)
			l.light_energy = 1.6 + p * 2.2


# ------------------------------------------------------------------
# 1. ELEVATED DETAILED HELIPAD + WALKABLE STAIRCASE
# ------------------------------------------------------------------
func _build_elevated_helipad(world_root: Node) -> void:
	var root := Node3D.new()
	root.name = "ElevatedHelipad"
	add_child(root)

	# Hide old flat ground helipad disc & painted H on ground pad 0
	if world_root:
		for nm in [
			"HQ_Helipad_0", "Helipad_H_C_0", "Helipad_H_L_0", "Helipad_H_R_0", "Light_Helipad_1", "VFX_HeliRotorWash_1",
			"HQ_Helipad_1", "Helipad_H_C_1", "Helipad_H_L_1", "Helipad_H_R_1", "Light_Helipad_2", "VFX_HeliRotorWash_2",
		]:
			var old_n := world_root.find_child(nm, true, false) as Node3D
			if old_n:
				old_n.visible = false

	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.20, 0.22, 0.25)
	pad_mat.roughness = 0.82

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.16, 0.18, 0.21)
	steel_mat.metallic = 0.72
	steel_mat.roughness = 0.38

	var hazard_mat := StandardMaterial3D.new()
	hazard_mat.albedo_color = Color(0.95, 0.70, 0.12)
	hazard_mat.roughness = 0.42

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.94, 0.96, 0.98)
	white_mat.roughness = 0.65

	var green_glow := StandardMaterial3D.new()
	green_glow.albedo_color = Color(0.18, 0.96, 0.46)
	green_glow.emission_enabled = true
	green_glow.emission = Color(0.18, 0.96, 0.46)
	green_glow.emission_energy_multiplier = 2.6

	var deck_h := 0.65
	var deck_y := HELIPAD_POS.y - deck_h * 0.5
	var deck_body := StaticBody3D.new()
	deck_body.position = Vector3(HELIPAD_POS.x, deck_y, HELIPAD_POS.z)
	deck_body.collision_layer = 1
	root.add_child(deck_body)

	# Heavy octagonal concrete/steel helipad deck
	var deck_mesh := CylinderMesh.new()
	deck_mesh.top_radius = HELIPAD_RADIUS
	deck_mesh.bottom_radius = HELIPAD_RADIUS + 0.25
	deck_mesh.height = deck_h
	deck_mesh.radial_segments = 16
	deck_mesh.material = pad_mat
	var deck_mi := MeshInstance3D.new()
	deck_mi.mesh = deck_mesh
	deck_body.add_child(deck_mi)

	var deck_col := CollisionShape3D.new()
	var dc_sh := CylinderShape3D.new()
	dc_sh.radius = HELIPAD_RADIUS + 0.1
	dc_sh.height = deck_h
	deck_col.shape = dc_sh
	deck_body.add_child(deck_col)

	# Outer yellow hazard rim ring
	var rim_mesh := TorusMesh.new()
	rim_mesh.inner_radius = HELIPAD_RADIUS - 0.55
	rim_mesh.outer_radius = HELIPAD_RADIUS + 0.08
	rim_mesh.rings = 24
	rim_mesh.ring_segments = 8
	rim_mesh.material = hazard_mat
	var rim_mi := MeshInstance3D.new()
	rim_mi.mesh = rim_mesh
	rim_mi.position = Vector3(0.0, deck_h * 0.5 + 0.02, 0.0)
	rim_mi.scale = Vector3(1.0, 0.22, 1.0)
	deck_body.add_child(rim_mi)

	# Painted white landing circle & crisp giant "H"
	var circle_mesh := TorusMesh.new()
	circle_mesh.inner_radius = 5.6
	circle_mesh.outer_radius = 6.2
	circle_mesh.rings = 32
	circle_mesh.ring_segments = 6
	circle_mesh.material = white_mat
	var c_mi := MeshInstance3D.new()
	c_mi.mesh = circle_mesh
	c_mi.position = Vector3(0.0, deck_h * 0.5 + 0.03, 0.0)
	c_mi.scale = Vector3(1.0, 0.12, 1.0)
	deck_body.add_child(c_mi)

	for bar in [
		[Vector3(-1.85, deck_h * 0.5 + 0.03, 0.0), Vector3(0.68, 0.04, 5.2)],
		[Vector3(1.85, deck_h * 0.5 + 0.03, 0.0), Vector3(0.68, 0.04, 5.2)],
		[Vector3(0.0, deck_h * 0.5 + 0.03, 0.0), Vector3(3.7, 0.04, 0.72)],
	]:
		_add_box(deck_body, bar[0], bar[1], white_mat)

	# 4 heavy steel support columns + concrete footings + diagonal cross-braces
	var col_h := HELIPAD_POS.y - deck_h - HELIPAD_GROUND_Y
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var cx: float = HELIPAD_POS.x + float(sx) * 5.2
			var cz: float = HELIPAD_POS.z + float(sz) * 5.2
			_add_box(root, Vector3(cx, HELIPAD_GROUND_Y + col_h * 0.5, cz), Vector3(0.62, col_h, 0.62), steel_mat, true)
			_add_box(root, Vector3(cx, HELIPAD_GROUND_Y + 0.35, cz), Vector3(1.45, 0.70, 1.45), hazard_mat, true)

	# Safety perimeter railing + 8 glowing corner beacon lights (leaving east stair entry open!)
	for i in range(16):
		var ang := float(i) * TAU / 16.0
		var next_ang := float(i + 1) * TAU / 16.0
		# Leave opening on +X side (ang near 0) for staircase access!
		if absf(wrapf(ang + TAU * 0.5, -PI, PI) - PI) < 0.35:
			continue
		if ang < 0.30 or ang > TAU - 0.30:
			continue
		var p := Vector3(cos(ang) * (HELIPAD_RADIUS - 0.15), HELIPAD_POS.y, sin(ang) * (HELIPAD_RADIUS - 0.15))
		var np := Vector3(cos(next_ang) * (HELIPAD_RADIUS - 0.15), HELIPAD_POS.y, sin(next_ang) * (HELIPAD_RADIUS - 0.15))
		var mid := (p + np) * 0.5
		var d := np - p
		_add_box(root, Vector3(HELIPAD_POS.x + p.x, HELIPAD_POS.y + 0.55, HELIPAD_POS.z + p.z), Vector3(0.08, 1.1, 0.08), steel_mat)
		var rail := _add_box(root, Vector3(HELIPAD_POS.x + mid.x, HELIPAD_POS.y + 1.05, HELIPAD_POS.z + mid.z), Vector3(0.07, 0.07, d.length()), hazard_mat)
		rail.rotation.y = atan2(d.x, d.z)

		if i % 2 == 0:
			var bl := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.22
			sm.height = 0.44
			sm.material = green_glow
			bl.mesh = sm
			bl.position = Vector3(HELIPAD_POS.x + p.x, HELIPAD_POS.y + 0.18, HELIPAD_POS.z + p.z)
			root.add_child(bl)
			var omni := OmniLight3D.new()
			omni.light_color = Color(0.22, 0.96, 0.48)
			omni.light_energy = 2.0
			omni.omni_range = 8.0
			omni.position = bl.position + Vector3(0.0, 0.35, 0.0)
			root.add_child(omni)
			_beacon_lights.append(omni)

	# Windsock mast on NW corner
	var wx := HELIPAD_POS.x - 6.8
	var wz := HELIPAD_POS.z - 6.8
	_add_box(root, Vector3(wx, HELIPAD_POS.y + 2.2, wz), Vector3(0.12, 4.4, 0.12), steel_mat)
	var sock := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.16
	cm.bottom_radius = 0.34
	cm.height = 1.6
	cm.material = hazard_mat
	sock.mesh = cm
	sock.position = Vector3(wx + 0.8, HELIPAD_POS.y + 4.2, wz)
	sock.rotation_degrees = Vector3(0.0, 0.0, -82.0)
	root.add_child(sock)

	# Walkable Wide Steel Staircase from ground apron up to the East side of the elevated helipad
	var s_top := Vector3(HELIPAD_POS.x + HELIPAD_RADIUS - 0.1, HELIPAD_POS.y, HELIPAD_POS.z)
	var s_bot := Vector3(s_top.x + 12.8, HELIPAD_GROUND_Y, HELIPAD_POS.z)
	var s_diff := s_top - s_bot
	var s_len := s_diff.length()
	var n_steps := 26
	for si in range(n_steps):
		var u := (float(si) + 0.5) / float(n_steps)
		var sp := s_bot.lerp(s_top, u)
		_add_box(root, Vector3(sp.x, sp.y - 0.08, sp.z), Vector3(0.56, 0.14, 2.55), steel_mat)
	# Smooth invisible collision ramp so player glides up/down cleanly without step-snagging!
	var ramp_body := StaticBody3D.new()
	ramp_body.collision_layer = 1
	var rcs := CollisionShape3D.new()
	var rbx := BoxShape3D.new()
	rbx.size = Vector3(s_len + 0.4, 0.25, 2.6)
	rcs.shape = rbx
	var slope := atan2(s_top.y - s_bot.y, s_bot.x - s_top.x)
	rcs.position = (s_bot + s_top) * 0.5 + Vector3(0.0, -0.14, 0.0)
	rcs.rotation = Vector3(0.0, 0.0, -slope)
	ramp_body.add_child(rcs)
	root.add_child(ramp_body)
	# Dual diagonal handrails + stringer beams + mid support legs
	for side_z in [-1.25, 1.25]:
		var mid := (s_bot + s_top) * 0.5
		var stringer := _add_box(root, mid + Vector3(0.0, -0.14, side_z), Vector3(s_len, 0.28, 0.10), steel_mat)
		stringer.rotation = Vector3(0.0, 0.0, -slope)
		var hrail := _add_box(root, mid + Vector3(0.0, 0.96, side_z), Vector3(s_len, 0.08, 0.08), hazard_mat)
		hrail.rotation = Vector3(0.0, 0.0, -slope)
		for f in [0.25, 0.5, 0.75]:
			var lp := s_bot.lerp(s_top, f)
			var lh := lp.y - HELIPAD_GROUND_Y
			_add_box(root, Vector3(lp.x, HELIPAD_GROUND_Y + lh * 0.5, lp.z + side_z), Vector3(0.14, lh, 0.14), steel_mat)
			_add_box(root, Vector3(lp.x, lp.y + 0.50, lp.z + side_z), Vector3(0.08, 1.0, 0.08), steel_mat)

	# Move RescueHeli cleanly onto the elevated rooftop helipad deck!
	if is_instance_valid(_heli):
		if _heli is RigidBody3D:
			var hrb := _heli as RigidBody3D
			hrb.linear_velocity = Vector3.ZERO
			hrb.angular_velocity = Vector3.ZERO
		_heli.global_position = Vector3(HELIPAD_POS.x, HELIPAD_POS.y + 0.25, HELIPAD_POS.z)


# ------------------------------------------------------------------
# 2. CLEAN ROUNDED TOWN INTERSECTIONS & OUTER CORNER FILLETS
# ------------------------------------------------------------------
func _upgrade_town_intersections() -> void:
	var root := Node3D.new()
	root.name = "RoadIntersections"
	add_child(root)

	var asphalt_mat := StandardMaterial3D.new()
	asphalt_mat.albedo_texture = preload("res://assets/textures/intersection_asphalt.jpg")
	asphalt_mat.roughness = 0.88
	asphalt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	asphalt_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.90, 0.90, 0.86)
	line_mat.roughness = 0.72

	var stripe_xforms: Array[Transform3D] = []
	var cross_mesh := _make_intersection_mesh(true, asphalt_mat)
	var tee_mesh := _make_intersection_mesh(false, asphalt_mat)

	for vx in V_STREETS:
		for hz in H_STREETS:
			# The west end of H1 and H3 terminates at V1.
			var is_tee: bool = vx == V_STREETS[0] and (hz == H_STREETS[0] or hz == H_STREETS[2])
			var intersection := MeshInstance3D.new()
			intersection.name = "ThreeWay" if is_tee else "FourWay"
			intersection.mesh = tee_mesh if is_tee else cross_mesh
			intersection.position = Vector3(vx, TOWN_Y + 0.015, hz)
			intersection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(intersection)

			# Crisp white zebra crosswalk stripes on all 4 sides
			for s in [-1.0, 1.0]:
				for st in [-2.7, -1.35, 0.0, 1.35, 2.7]:
					stripe_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.55, 0.02, 2.0)), Vector3(vx + st, TOWN_Y + 0.055, hz + s * 6.4)))
					if s > 0.0 or not is_tee:
						stripe_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(2.0, 0.02, 0.55)), Vector3(vx + s * 6.4, TOWN_Y + 0.055, hz + st)))

	var st_mesh := BoxMesh.new()
	st_mesh.size = Vector3(1.0, 1.0, 1.0)
	st_mesh.material = line_mat
	_add_mm(root, "Crosswalks", st_mesh, stripe_xforms)


func _make_intersection_mesh(has_west: bool, material: Material) -> ArrayMesh:
	# Follow the 10 m street width and round the inside corners of each branch.
	var w := 5.05
	var r := 3.2
	var e := 9.0
	var points := PackedVector2Array([Vector2(-w, -e), Vector2(w, -e), Vector2(w, -w-r)])
	_append_arc(points, Vector2(w+r, -w-r), r, PI, PI/2.0)
	points.append(Vector2(e, -w))
	points.append(Vector2(e, w))
	points.append(Vector2(w+r, w))
	_append_arc(points, Vector2(w+r, w+r), r, -PI/2.0, -PI)
	points.append(Vector2(w, e))
	points.append(Vector2(-w, e))
	if has_west:
		points.append(Vector2(-w, w+r))
		_append_arc(points, Vector2(-w-r, w+r), r, 0.0, -PI/2.0)
		points.append(Vector2(-e, w))
		points.append(Vector2(-e, -w))
		points.append(Vector2(-w-r, -w))
		_append_arc(points, Vector2(-w-r, -w-r), r, PI/2.0, 0.0)
	else:
		points.append(Vector2(-w, w))
		points.append(Vector2(-w, -w))
	var indices := Geometry2D.triangulate_polygon(points)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	for idx in indices:
		var p := points[idx]
		st.set_normal(Vector3.UP)
		st.set_uv(p / 3.0)
		st.add_vertex(Vector3(p.x, 0.0, p.y))
	return st.commit()


func _append_arc(points: PackedVector2Array, center: Vector2, radius: float, start: float, end: float) -> void:
	for i in range(1, 9):
		var a := lerpf(start, end, float(i) / 8.0)
		points.append(center + Vector2(cos(a), sin(a)) * radius)


# ------------------------------------------------------------------
# 3. WORLD BORDER SPHERE + ARMED BORDER TOLLGATE CHECKPOINT
# ------------------------------------------------------------------
func _build_world_border_and_tollgate() -> void:
	# Subtle horizon rim. Depth-tested so its glow cannot wash over the terrain,
	# houses, or mountain silhouettes like the old through-wall grid did.
	var dome := MeshInstance3D.new()
	dome.name = "WorldBorderSphere"
	var sm := SphereMesh.new()
	sm.radius = BORDER_RADIUS
	sm.height = BORDER_RADIUS * 2.0
	sm.radial_segments = 48
	sm.rings = 24
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_prepass_alpha;
uniform vec4 rim_color : source_color = vec4(0.30, 0.62, 0.82, 1.0);
void fragment() {
	float fres = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 3.2);
	ALBEDO = rim_color.rgb;
	ALPHA = clamp(fres * 0.18, 0.0, 0.16);
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = sh
	sm.material = smat
	dome.mesh = sm
	dome.position = BORDER_CENTER
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dome)

	# Main Detailed Border Tollgate Checkpoint across TownStreet_V2 south exit (x=210, z=698)
	_build_tollgate(Vector3(210.0, 9.8, 698.0), 0.0)

	# Secondary closed concrete Jersey barriers sealing all other outer road stubs
	var hazard_mat := StandardMaterial3D.new()
	hazard_mat.albedo_color = Color(0.95, 0.42, 0.10)
	hazard_mat.roughness = 0.65
	var conc_mat := StandardMaterial3D.new()
	conc_mat.albedo_color = Color(0.68, 0.69, 0.71)
	conc_mat.roughness = 0.86
	for blk in [
		[Vector3(70.0, 9.8, 698.0), 0.0],
		[Vector3(350.0, 9.8, 698.0), 0.0],
		[Vector3(490.0, 9.8, 698.0), 0.0],
		[Vector3(44.0, 9.8, 421.2), 90.0],
	]:
		var bpos: Vector3 = blk[0]
		var byaw: float = float(blk[1])
		var grp := Node3D.new()
		grp.position = bpos
		grp.rotation_degrees = Vector3(0.0, byaw, 0.0)
		add_child(grp)
		for ox in [-3.4, -1.7, 0.0, 1.7, 3.4]:
			_add_box(grp, Vector3(ox, 0.55, 0.0), Vector3(1.5, 1.1, 0.65), conc_mat, true)
			_add_box(grp, Vector3(ox, 0.92, 0.0), Vector3(1.52, 0.18, 0.68), hazard_mat)


func _build_tollgate(pos: Vector3, yaw_deg: float) -> void:
	var root := Node3D.new()
	root.name = "BorderTollgate"
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	add_child(root)

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.18, 0.20, 0.24)
	steel_mat.metallic = 0.65
	steel_mat.roughness = 0.42

	var booth_mat := StandardMaterial3D.new()
	booth_mat.albedo_color = Color(0.86, 0.88, 0.90)
	booth_mat.roughness = 0.55

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.12, 0.24, 0.34, 0.62)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color(0.92, 0.16, 0.14)
	red_mat.emission_enabled = true
	red_mat.emission = Color(0.92, 0.16, 0.14)
	red_mat.emission_energy_multiplier = 1.6

	var white_mat := StandardMaterial3D.new()
	white_mat.albedo_color = Color(0.95, 0.96, 0.98)

	# Heavy overhead steel canopy + illuminated sign gantry
	_add_box(root, Vector3(0.0, 5.4, 0.0), Vector3(16.8, 0.55, 5.2), steel_mat)
	_add_box(root, Vector3(0.0, 5.85, -2.55), Vector3(14.5, 0.95, 0.18), red_mat)
	for px in [-7.6, 0.0, 7.6]:
		_add_box(root, Vector3(px, 2.7, 0.0), Vector3(0.75, 5.4, 1.4), booth_mat, true)

	var sign_lbl := Label3D.new()
	sign_lbl.text = "BORDER CHECKPOINT  ·  ACCESS CLOSED"
	sign_lbl.font_size = 64
	sign_lbl.pixel_size = 0.011
	sign_lbl.modulate = Color(1.0, 0.98, 0.92)
	sign_lbl.position = Vector3(0.0, 5.85, -2.68)
	sign_lbl.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	root.add_child(sign_lbl)

	# Center & side glass toll booths
	for bx in [-4.0, 4.0]:
		_add_box(root, Vector3(bx, 1.25, 0.0), Vector3(1.8, 2.5, 2.6), booth_mat, true)
		_add_box(root, Vector3(bx, 1.65, 0.0), Vector3(1.88, 0.85, 2.1), glass_mat)

	# Closed red/white drop-barrier arms blocking both lanes + concrete Jersey barriers behind!
	for lx in [-3.8, 3.8]:
		for seg in range(5):
			var sm := red_mat if (seg % 2 == 0) else white_mat
			_add_box(root, Vector3(lx - 1.6 + float(seg) * 0.8, 1.15, -1.6), Vector3(0.78, 0.16, 0.12), sm)
	for ox in [-5.8, -3.8, -1.9, 0.0, 1.9, 3.8, 5.8]:
		_add_box(root, Vector3(ox, 0.58, 3.4), Vector3(1.65, 1.16, 0.72), booth_mat, true)
		_add_box(root, Vector3(ox, 0.95, 3.4), Vector3(1.68, 0.18, 0.75), red_mat)

	# Warm overhead checkpoint floodlight
	var fl := OmniLight3D.new()
	fl.position = Vector3(0.0, 4.9, -1.8)
	fl.light_color = Color(1.0, 0.86, 0.62)
	fl.light_energy = 5.5
	fl.omni_range = 24.0
	root.add_child(fl)

	# 4 Armed Security/SWAT Guards holding Rifles flanking the closed border gate
	var rifle_packed: PackedScene = load("res://assets/tools_weapons/Rifle.glb") as PackedScene if ResourceLoader.exists("res://assets/tools_weapons/Rifle.glb") else null
	var swat_packed: PackedScene = load("res://assets/models/characters/Swat.glb") as PackedScene if ResourceLoader.exists("res://assets/models/characters/Swat.glb") else null
	if swat_packed:
		for gp in [Vector3(-6.4, 0.0, -2.5), Vector3(-1.4, 0.0, -2.5), Vector3(1.4, 0.0, -2.5), Vector3(6.4, 0.0, -2.5)]:
			var g := swat_packed.instantiate() as Node3D
			g.position = gp
			g.rotation_degrees = Vector3(0.0, 180.0, 0.0)
			root.add_child(g)
			if rifle_packed:
				var rf := rifle_packed.instantiate() as Node3D
				rf.position = Vector3(0.22, 1.18, 0.42)
				rf.rotation_degrees = Vector3(0.0, 90.0, 0.0)
				rf.scale = Vector3(0.65, 0.65, 0.65)
				g.add_child(rf)

	# 2 Checkpoint Inspectors checking stopped vehicles
	var worker_packed: PackedScene = load("res://assets/models/characters/Worker.glb") as PackedScene if ResourceLoader.exists("res://assets/models/characters/Worker.glb") else null
	if worker_packed:
		for wp in [Vector3(-2.6, 0.0, -5.8), Vector3(2.8, 0.0, -6.4)]:
			var w := worker_packed.instantiate() as Node3D
			w.position = wp
			w.rotation_degrees = Vector3(0.0, 155.0 if wp.x < 0.0 else -145.0, 0.0)
			root.add_child(w)

	# 2 Civilian cars stopped at the tollgate waiting for inspection
	for cspec in [["sedan", Vector3(-2.6, 0.0, -8.5)], ["suv", Vector3(2.6, 0.0, -9.2)]]:
		var rig := CarPackFactory.build_car_rig(String(cspec[0]), true)
		if not rig.is_empty():
			var cv: Node3D = rig["root"]
			cv.position = cspec[1]
			cv.rotation_degrees = Vector3(0.0, 180.0, 0.0)
			root.add_child(cv)


# ------------------------------------------------------------------
# 3. LOW-PROFILE DISTANT ALPINE HORIZON
# ------------------------------------------------------------------
func _build_outer_world_horizon() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.76, 0.82, 0.90)
	mat.roughness = 0.94

	var segs := 96
	var rings := 9
	# Start beyond the playable mountain terrain and keep the backdrop low and
	# hazy. The previous 3.6 km, 600 m ring stacked oversized peaks behind HQ.
	var r_inner := 1380.0
	var r_outer := 3150.0
	var grid: Array = []
	for ri in range(rings + 1):
		var u := float(ri) / float(rings)
		var r := lerpf(r_inner, r_outer, u)
		var row: Array[Vector3] = []
		for si in range(segs):
			var a := float(si) * TAU / float(segs)
			# Seamless multi-frequency snow-capped ridge heights rising away from playable valley
			var ridge := (sin(a * 3.0 + u * 1.6) * 0.5 + 0.5) * 105.0 + (cos(a * 7.0 - u * 2.4) * 0.5 + 0.5) * 62.0 + (sin(a * 11.0) * 0.5 + 0.5) * 28.0
			var h := -18.0 + pow(u, 1.35) * (115.0 + ridge)
			if ri == 0:
				h = -18.0
			row.append(Vector3(BORDER_CENTER.x + cos(a) * r, h, BORDER_CENTER.z + sin(a) * r))
		grid.append(row)

	for ri in range(rings):
		for si in range(segs):
			var sn := (si + 1) % segs
			var p00: Vector3 = grid[ri][si]
			var p10: Vector3 = grid[ri + 1][si]
			var p11: Vector3 = grid[ri + 1][sn]
			var p01: Vector3 = grid[ri][sn]
			# The camera is inside this ring, so the visible mountain face must point
			# toward the valley. The old outward winding let back-face culling punch
			# purple sky-shaped gaps through the ridge when viewed from inside.
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p10)
			st.add_vertex(p00); st.add_vertex(p01); st.add_vertex(p11)

	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "OuterMountainHorizon"
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------
func _add_box(parent: Node, pos: Vector3, sz: Vector3, mat: Material, collide := false) -> Node3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		sb.add_child(cs)
		mi.add_child(sb)
	parent.add_child(mi)
	return mi


func _add_mm(parent: Node, nm: String, mesh: Mesh, xforms: Array[Transform3D]) -> void:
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
	parent.add_child(mmi)
