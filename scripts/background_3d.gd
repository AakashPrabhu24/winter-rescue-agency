extends Node3D

## Living cinematic Rescue Agency HQ menu diorama with 20-minute Day/Night cycle
## (10m day / 10m night), evening golden-to-violet transitions, sculpted alpine
## mountain range, glowing HQ windows & lamps, hero rescue vehicles, shaded AI
## patrol crew, and slow orbiting camera.

var day_night: DayNightSystem

var _camera: Camera3D
var _orbit_time: float = 0.0
var _siren_red: OmniLight3D
var _siren_blue: OmniLight3D
var _siren_red_mat: StandardMaterial3D
var _siren_blue_mat: StandardMaterial3D
var _heli_beacon: OmniLight3D
var _heli_rotor_nodes: Array[Node3D] = []
var _ai_crew: Array[RescueAINpc] = []


func _ready() -> void:
	_camera = $Camera3D
	day_night = DayNightSystem.new()
	day_night.name = "DayNightSystem"
	add_child(day_night)

	# Start in late Golden Hour sweeping smoothly into fiery Evening/Sunset (12x timelapse for menu)
	day_night.sun_azimuth_deg = -148.0
	day_night.setup($WorldEnvironment, $SunLight, $SkySphere, 0.705, 12.0, 2.0)

	_build_ground_and_pad()
	_build_sculpted_mountain_range()
	_build_rescue_hq()
	_build_hero_vehicles()
	_build_lamp_posts()
	_build_shaded_ai_crew()
	_build_pines()
	_update_camera(0.0)


func _build_ground_and_pad() -> void:
	# Textured snow terrain plane
	var snow_mat := StandardMaterial3D.new()
	var snow_diff := load("res://assets/worlds/winter_rescue_world_large_snow_05_Diffuse.jpg") as Texture2D
	var snow_nor := load("res://assets/worlds/winter_rescue_world_large_snow_05_nor_gl.jpg") as Texture2D
	var snow_rough := load("res://assets/worlds/winter_rescue_world_large_snow_05_Rough.jpg") as Texture2D
	if snow_diff:
		snow_mat.albedo_texture = snow_diff
	if snow_nor:
		snow_mat.normal_enabled = true
		snow_mat.normal_texture = snow_nor
		snow_mat.normal_scale = 0.55
	if snow_rough:
		snow_mat.roughness_texture = snow_rough
	snow_mat.albedo_color = Color(0.92, 0.96, 1.0)
	snow_mat.uv1_scale = Vector3(32.0, 32.0, 1.0)
	snow_mat.roughness = 0.84
	snow_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY

	var ground := MeshInstance3D.new()
	var gmesh := PlaneMesh.new()
	gmesh.size = Vector2(420, 420)
	gmesh.material = snow_mat
	ground.mesh = gmesh
	add_child(ground)

	# Concrete Rescue HQ apron (light enough to catch evening orange & moonlit blue cleanly)
	var pad_mat := StandardMaterial3D.new()
	var conc_diff := load("res://assets/worlds/winter_rescue_world_large_gravel_concrete_03_Diffuse.jpg") as Texture2D
	var conc_nor := load("res://assets/worlds/winter_rescue_world_large_gravel_concrete_03_nor_gl.jpg") as Texture2D
	if conc_diff:
		pad_mat.albedo_texture = conc_diff
	if conc_nor:
		pad_mat.normal_enabled = true
		pad_mat.normal_texture = conc_nor
		pad_mat.normal_scale = 0.45
	pad_mat.albedo_color = Color(0.62, 0.66, 0.72)
	pad_mat.uv1_scale = Vector3(12.0, 7.0, 1.0)
	pad_mat.roughness = 0.80
	pad_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY

	var pad := MeshInstance3D.new()
	var pmesh := BoxMesh.new()
	pmesh.size = Vector3(46.0, 0.16, 28.0)
	pmesh.material = pad_mat
	pad.mesh = pmesh
	pad.position = Vector3(7.0, 0.04, 1.5)
	add_child(pad)

	# Helipad ring + "H" stripes on right side of compound
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.98, 0.72, 0.20)
	ring_mat.roughness = 0.55
	ring_mat.emission = Color(1.0, 0.68, 0.20)
	day_night.register_emissive_material(ring_mat, 0.04, 0.90)

	var h_center := Vector3(18.0, 0.135, 3.0)
	var disc := MeshInstance3D.new()
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = 6.2
	ring_mesh.bottom_radius = 6.2
	ring_mesh.height = 0.02
	ring_mesh.radial_segments = 40
	var pad_dark := StandardMaterial3D.new()
	pad_dark.albedo_color = Color(0.32, 0.36, 0.42)
	pad_dark.roughness = 0.82
	ring_mesh.material = pad_dark
	disc.mesh = ring_mesh
	disc.position = h_center
	add_child(disc)

	# Perimeter helipad guide lights
	var guide_mat := StandardMaterial3D.new()
	guide_mat.albedo_color = Color(1.0, 0.82, 0.36)
	guide_mat.emission = Color(1.0, 0.72, 0.26)
	day_night.register_emissive_material(guide_mat, 0.10, 3.6)
	for i in range(8):
		var a := float(i) / 8.0 * TAU
		var bulb := MeshInstance3D.new()
		var bm := SphereMesh.new()
		bm.radius = 0.14
		bm.height = 0.14
		bm.material = guide_mat
		bulb.mesh = bm
		bulb.position = h_center + Vector3(cos(a) * 6.0, 0.09, sin(a) * 6.0)
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bulb)

	for part in [
		[Vector3(-1.3, 0.02, 0.0), Vector3(0.48, 0.025, 3.6)],
		[Vector3(1.3, 0.02, 0.0), Vector3(0.48, 0.025, 3.6)],
		[Vector3(0.0, 0.02, 0.0), Vector3(2.8, 0.025, 0.48)],
	]:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[1]
		bm.material = ring_mat
		bar.mesh = bm
		bar.position = h_center + part[0]
		add_child(bar)


func _ridge_height(angle: float, r_norm: float) -> float:
	# Multi-octave ridged alpine noise forming a continuous mountain range around the valley
	var ridge1 := 1.0 - absf(sin(angle * 3.5 + 0.55))
	var ridge2 := 1.0 - absf(sin(angle * 7.5 - 1.2))
	var ridge3 := 1.0 - absf(cos(angle * 15.0 + 2.1))
	var detail := sin(angle * 27.0 + r_norm * 5.0) * 0.5 + 0.5
	var crest := 11.0 + pow(ridge1, 1.25) * 20.0 + pow(ridge2, 1.55) * 11.0 + ridge3 * 5.5 + detail * 3.5
	var env_shape := sin(clampf(r_norm, 0.0, 1.0) * PI)
	return crest * pow(env_shape, 0.65) + r_norm * 4.5


func _build_sculpted_mountain_range() -> void:
	# High-resolution procedural alpine ring mesh with slope-blended snow & granite vertex colors
	var seg_a := 144
	var seg_r := 14
	var inner_r := 62.0
	var outer_r := 182.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var grid_pos: Array = []
	for ir in range(seg_r + 1):
		var rn := float(ir) / float(seg_r)
		var base_r := lerpf(inner_r, outer_r, rn)
		var row: Array[Vector3] = []
		for ia in range(seg_a + 1):
			var a := (float(ia) / float(seg_a)) * TAU
			var warp := sin(a * 6.0 + rn * 2.5) * 6.0
			var r := base_r + warp
			var y := _ridge_height(a, rn) - 2.0
			# Keep foreground south side slightly lower so camera never clips
			if sin(a) > 0.45:
				y *= 0.42
			row.append(Vector3(cos(a) * r, y, sin(a) * r - 12.0))
		grid_pos.append(row)

	for ir in range(seg_r):
		for ia in range(seg_a):
			var p00: Vector3 = grid_pos[ir][ia]
			var p10: Vector3 = grid_pos[ir + 1][ia]
			var p11: Vector3 = grid_pos[ir + 1][ia + 1]
			var p01: Vector3 = grid_pos[ir][ia + 1]

			var tri := [p00, p01, p11, p00, p11, p10]
			for t_idx in range(0, 6, 3):
				var v0: Vector3 = tri[t_idx]
				var v1: Vector3 = tri[t_idx + 1]
				var v2: Vector3 = tri[t_idx + 2]
				var n := (v2 - v0).cross(v1 - v0).normalized()
				if n.y < 0.0:
					n = -n
				for v in [v0, v1, v2]:
					var snow_mask := clampf((n.y - 0.56) * 3.8 + clampf((v.y - 10.0) * 0.055, 0.0, 0.65), 0.0, 1.0)
					var rock_col := Color(0.26, 0.30, 0.38)
					var snow_col := Color(0.92, 0.95, 1.0)
					st.set_color(rock_col.lerp(snow_col, snow_mask))
					st.set_uv(Vector2(v.x * 0.03, v.z * 0.03))
					st.add_vertex(v)

	st.generate_normals()
	var m := st.commit()

	var mmat := StandardMaterial3D.new()
	mmat.vertex_color_use_as_albedo = true
	mmat.roughness = 0.86
	mmat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	var rock_nor := load("res://assets/worlds/winter_rescue_world_large_rock_face_03_nor_gl.jpg") as Texture2D
	if rock_nor:
		mmat.normal_enabled = true
		mmat.normal_texture = rock_nor
		mmat.normal_scale = 0.45

	var range_mi := MeshInstance3D.new()
	range_mi.name = "AlpineMountainRange"
	range_mi.mesh = m
	range_mi.material_override = mmat
	range_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(range_mi)


func _build_rescue_hq() -> void:
	var packed := load("res://assets/models/buildings/jp_rescue_centre.glb") as PackedScene
	if packed == null:
		return
	var hq := packed.instantiate() as Node3D
	hq.name = "RescueHQ"
	hq.position = Vector3(4.0, 0.0, -14.0)
	hq.rotation_degrees = Vector3(0.0, 12.0, 0.0)
	add_child(hq)

	# Warm glowing bay interior + upper floor wash that turn on smoothly at evening/night
	var warm_win := OmniLight3D.new()
	warm_win.position = Vector3(4.0, 5.2, -3.5)
	warm_win.light_color = Color(1.0, 0.78, 0.48)
	warm_win.omni_range = 32.0
	warm_win.omni_attenuation = 1.15
	add_child(warm_win)
	day_night.register_night_light(warm_win, 0.3, 6.0)

	var bay_glow := OmniLight3D.new()
	bay_glow.position = Vector3(-1.8, 4.0, -4.2)
	bay_glow.light_color = Color(1.0, 0.84, 0.60)
	bay_glow.omni_range = 24.0
	add_child(bay_glow)
	day_night.register_night_light(bay_glow, 0.2, 4.4)

	# Subtle emissive red rescue accent strip along HQ fascia
	var sign_strip := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(7.6, 0.34, 0.18)
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.95, 0.25, 0.18)
	smat.emission = Color(1.0, 0.30, 0.20)
	sm.material = smat
	sign_strip.mesh = sm
	sign_strip.position = Vector3(4.5, 6.2, -5.6)
	sign_strip.rotation_degrees = Vector3(0.0, 12.0, 0.0)
	add_child(sign_strip)
	day_night.register_emissive_material(smat, 0.20, 2.5)

	# Roof aircraft warning beacon
	var beacon := OmniLight3D.new()
	beacon.position = Vector3(4.0, 11.4, -13.0)
	beacon.light_color = Color(1.0, 0.24, 0.18)
	beacon.omni_range = 20.0
	add_child(beacon)
	day_night.register_night_light(beacon, 0.15, 3.4)


func _build_hero_vehicles() -> void:
	# Rescue SUV from generic_passenger_car_pack angled toward camera so headlights & lightbar shine!
	var rig := CarPackFactory.build_car_rig("suv", true)
	if not rig.is_empty():
		var car: Node3D = rig["root"]
		car.name = "HeroTruck"
		car.position = Vector3(3.8, 0.12, 3.8)
		car.rotation_degrees = Vector3(0.0, 152.0, 0.0)
		add_child(car)

		# Headlights sweeping across the foreground apron at dusk/night
		for side_x in [-0.72, 0.72]:
			var hl := SpotLight3D.new()
			hl.position = Vector3(side_x, 1.05, -2.55)
			hl.light_color = Color(1.0, 0.94, 0.80)
			hl.spot_range = 34.0
			hl.spot_angle = 34.0
			hl.spot_attenuation = 1.15
			car.add_child(hl)
			day_night.register_night_light(hl, 0.0, 6.5)

		# Pulsing red/blue lightbar
		_siren_red = OmniLight3D.new()
		_siren_red.position = Vector3(-0.4, 2.15, -0.3)
		_siren_red.light_color = Color(1.0, 0.14, 0.12)
		_siren_red.omni_range = 14.0
		car.add_child(_siren_red)

		_siren_blue = OmniLight3D.new()
		_siren_blue.position = Vector3(0.4, 2.15, -0.3)
		_siren_blue.light_color = Color(0.16, 0.52, 1.0)
		_siren_blue.omni_range = 14.0
		car.add_child(_siren_blue)

		_siren_red_mat = StandardMaterial3D.new()
		_siren_red_mat.albedo_color = Color(1.0, 0.18, 0.15)
		_siren_red_mat.emission_enabled = true
		_siren_red_mat.emission = Color(1.0, 0.18, 0.15)
		var bar_r := MeshInstance3D.new()
		var bm_r := BoxMesh.new()
		bm_r.size = Vector3(0.45, 0.09, 0.18)
		bm_r.material = _siren_red_mat
		bar_r.mesh = bm_r
		bar_r.position = Vector3(-0.36, 2.02, -0.32)
		car.add_child(bar_r)

		_siren_blue_mat = StandardMaterial3D.new()
		_siren_blue_mat.albedo_color = Color(0.18, 0.55, 1.0)
		_siren_blue_mat.emission_enabled = true
		_siren_blue_mat.emission = Color(0.18, 0.55, 1.0)
		var bar_b := MeshInstance3D.new()
		var bm_b := BoxMesh.new()
		bm_b.size = Vector3(0.45, 0.09, 0.18)
		bm_b.material = _siren_blue_mat
		bar_b.mesh = bm_b
		bar_b.position = Vector3(0.36, 2.02, -0.32)
		car.add_child(bar_b)

	# Rescue Helicopter resting on the painted helipad
	var heli_packed := load("res://assets/models/vehicles/rescue_heli.glb") as PackedScene
	if heli_packed:
		var heli := heli_packed.instantiate() as Node3D
		heli.name = "HeroHeli"
		heli.position = Vector3(18.0, 0.14, 3.0)
		heli.rotation_degrees = Vector3(0.0, 142.0, 0.0)
		add_child(heli)
		_find_rotor_nodes(heli)

		_heli_beacon = OmniLight3D.new()
		_heli_beacon.position = Vector3(0.0, 3.6, -1.2)
		_heli_beacon.light_color = Color(1.0, 0.30, 0.20)
		_heli_beacon.omni_range = 16.0
		heli.add_child(_heli_beacon)


func _find_rotor_nodes(node: Node) -> void:
	var n := String(node.name).to_lower()
	if node is Node3D and ("mainrotor" in n or "rotor_main" in n or n == "rotor"):
		_heli_rotor_nodes.append(node as Node3D)
	for ch in node.get_children():
		_find_rotor_nodes(ch)


func _build_lamp_posts() -> void:
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.20, 0.24, 0.30)
	pole_mat.metallic = 0.65
	pole_mat.roughness = 0.40

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.88, 0.68)
	bulb_mat.emission = Color(1.0, 0.78, 0.42)
	day_night.register_emissive_material(bulb_mat, 0.06, 4.4)

	var positions := [
		Vector3(-9.0, 0.0, 8.5),
		Vector3(10.5, 0.0, 11.2),
		Vector3(25.0, 0.0, 7.5),
		Vector3(23.5, 0.0, -7.2),
		Vector3(-11.0, 0.0, -6.5),
	]
	for p in positions:
		var post := Node3D.new()
		post.position = p
		add_child(post)

		var pole := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.08
		pm.bottom_radius = 0.12
		pm.height = 6.2
		pm.material = pole_mat
		pole.mesh = pm
		pole.position = Vector3(0.0, 3.1, 0.0)
		post.add_child(pole)

		var lamp := MeshInstance3D.new()
		var lm := SphereMesh.new()
		lm.radius = 0.24
		lm.height = 0.36
		lm.material = bulb_mat
		lamp.mesh = lm
		lamp.position = Vector3(0.0, 6.25, 0.0)
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		post.add_child(lamp)

		var omni := OmniLight3D.new()
		omni.position = Vector3(0.0, 5.9, 0.0)
		omni.light_color = Color(1.0, 0.82, 0.54)
		omni.omni_range = 24.0
		omni.omni_attenuation = 1.25
		post.add_child(omni)
		day_night.register_night_light(omni, 0.0, 5.4)


func _build_shaded_ai_crew() -> void:
	var specs := [
		{
			"role": "SWAT Lead",
			"model": "res://assets/models/characters/Swat.glb",
			"pos": Vector3(0.4, 0.12, 4.9),
			"yaw": -16.0,
			"waypoints": PackedVector3Array([]),
		},
		{
			"role": "Agency Coordinator",
			"model": "res://assets/models/characters/Business Man.glb",
			"pos": Vector3(9.4, 0.12, 5.6),
			"yaw": 160.0,
			"waypoints": PackedVector3Array([
				Vector3(9.4, 0.12, 5.6),
				Vector3(12.2, 0.12, 1.5),
				Vector3(8.2, 0.12, -2.5),
			]),
		},
		{
			"role": "Tactical Responder",
			"model": "res://assets/models/characters/Swat.glb",
			"pos": Vector3(13.8, 0.12, 6.8),
			"yaw": -125.0,
			"waypoints": PackedVector3Array([]),
		},
	]
	for spec in specs:
		var npc := RescueAINpc.new()
		npc.role_name = spec["role"]
		npc.model_path = spec["model"]
		npc.waypoints = spec["waypoints"]
		npc.position = spec["pos"]
		npc.rotation_degrees = Vector3(0.0, float(spec["yaw"]), 0.0)
		add_child(npc)
		npc.setup(day_night)
		_ai_crew.append(npc)


func _build_pines() -> void:
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.22, 0.14, 0.10)
	trunk_mat.roughness = 0.94
	var needle_mat := StandardMaterial3D.new()
	needle_mat.albedo_color = Color(0.09, 0.21, 0.16)
	needle_mat.roughness = 0.86
	needle_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	var snow_tip_mat := StandardMaterial3D.new()
	snow_tip_mat.albedo_color = Color(0.90, 0.94, 1.0)
	snow_tip_mat.roughness = 0.82

	var coords := [
		Vector3(-19, 0, -10), Vector3(-23, 0, -2), Vector3(-16, 0, -21),
		Vector3(-9, 0, -26), Vector3(18, 0, -22), Vector3(26, 0, -17),
		Vector3(31, 0, -8), Vector3(33, 0, 5), Vector3(29, 0, 14),
		Vector3(-24, 0, 12), Vector3(2, 0, -29), Vector3(11, 0, -27),
		Vector3(-32, 0, -16), Vector3(38, 0, -14), Vector3(15, 0, -34),
	]
	for i in range(coords.size()):
		var p: Vector3 = coords[i]
		var sc := 0.95 + fmod(float(i) * 0.41, 0.72)
		var tree := Node3D.new()
		tree.position = p
		tree.scale = Vector3.ONE * sc
		add_child(tree)

		var trunk := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.18
		tm.bottom_radius = 0.30
		tm.height = 2.6
		tm.material = trunk_mat
		trunk.mesh = tm
		trunk.position.y = 1.3
		tree.add_child(trunk)

		for tier in range(5):
			var foliage := MeshInstance3D.new()
			var fm := CylinderMesh.new()
			fm.top_radius = 0.08
			fm.bottom_radius = 2.25 - tier * 0.36
			fm.height = 2.2 - tier * 0.22
			fm.radial_segments = 9
			fm.material = needle_mat
			foliage.mesh = fm
			foliage.position.y = 2.4 + tier * 1.15
			tree.add_child(foliage)

			if tier >= 1:
				var cap := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.09
				cm.bottom_radius = (2.25 - tier * 0.36) * 0.50
				cm.height = (2.2 - tier * 0.22) * 0.32
				cm.radial_segments = 9
				cm.material = snow_tip_mat
				cap.mesh = cm
				cap.position.y = foliage.position.y + 0.72
				cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				tree.add_child(cap)


func _process(delta: float) -> void:
	_orbit_time += delta
	_update_camera(_orbit_time)

	for r in _heli_rotor_nodes:
		if is_instance_valid(r):
			r.rotate_y(delta * 1.55)

	var nf := day_night.get_night_factor() if day_night else 0.5
	var pulse := sin(_orbit_time * 5.8)
	var r_on := 1.0 if pulse > 0.0 else 0.12
	var b_on := 1.0 if pulse <= 0.0 else 0.12
	var gain := lerpf(0.28, 1.0, nf)
	if _siren_red:
		_siren_red.light_energy = r_on * 3.2 * gain
	if _siren_blue:
		_siren_blue.light_energy = b_on * 3.2 * gain
	if _siren_red_mat:
		_siren_red_mat.emission_energy_multiplier = 0.7 + r_on * 4.2 * gain
	if _siren_blue_mat:
		_siren_blue_mat.emission_energy_multiplier = 0.7 + b_on * 4.2 * gain
	if _heli_beacon:
		var hb := pow(maxf(0.0, sin(_orbit_time * 3.2)), 4.0)
		_heli_beacon.light_energy = hb * 3.6 * maxf(0.4, gain)


func _update_camera(t: float) -> void:
	if _camera == null:
		return
	var sway_x := sin(t * 0.11) * 4.4
	var sway_y := sin(t * 0.08) * 0.70
	var sway_z := cos(t * 0.09) * 1.6
	# Frame HQ, truck, FULL helicopter, and shaded AI cleanly inside the right 66% canvas beside the charcoal rail
	var cam_pos := Vector3(1.8 + sway_x, 4.6 + sway_y, 23.0 + sway_z)
	var look_target := Vector3(4.6, 3.2, -2.5)
	_camera.global_position = cam_pos
	_camera.look_at(look_target, Vector3.UP)
