@tool
extends EditorScenePostImport
## Godot 4.8 post-import script for res://assets/world/winter_rescue_world.glb
## Handles BOTH ImporterMeshInstance3D (during GLB import) AND MeshInstance3D.
## Attaches:
##  1. Animated alpine_water.gdshader & waterfall.gdshader
##  2. Soft wind-drifting GPUParticles3D on all 42 VFX_* anchors
##  3. OmniLight3D lamps / helipad floods / distress flares on all 28 Light_* anchors
##  4. Accurate StaticBody3D trimesh collision shapes on terrain, roads, bridges, viaducts,
##     dam, pads, snowsheds, buildings, factory, and rocks.

const SMOKE_TEX := preload("res://assets/vfx/smoke_01.png")
const PUFF_TEX := preload("res://assets/vfx/whitePuff02.png")
const WATER_SHADER := preload("res://shaders/alpine_water.gdshader")
const WATERFALL_SHADER := preload("res://shaders/waterfall.gdshader")
const WATER_NOR_A := preload("res://assets/textures/water_normal_A.png")
const WATER_NOR_B := preload("res://assets/textures/water_normal_B.png")
const WATERFALL_FOAM := preload("res://assets/textures/waterfall_foam.png")

var _col_count := 0
var _vfx_count := 0
var _light_count := 0
var _water_count := 0

func _post_import(scene: Node) -> Object:
	_process_node(scene, scene)
	print("[WorldPostImport] Done: %d colliders, %d water/waterfall shaders, %d VFX emitters, %d lights" % [_col_count, _water_count, _vfx_count, _light_count])
	return scene

func _needs_collision(n: String) -> bool:
	# Skip colliders for replaced/removed generic buildings (handled by world_buildings.gd)
	if n.begins_with("HQ_Model_HQ_MainOffice") or n.begins_with("HQ_BaseStonePlinth") \
		or n.begins_with("HQ_Model_HQ_CommandAnnex") or n.begins_with("HQ_Model_HQ_QuonsetHangar") \
		or n.begins_with("HQ_Model_HQ_GarageBay") or n.begins_with("Town_Home_") \
		or n.begins_with("Town_CivicCenter") or n.begins_with("HillHome_") or n.begins_with("Outpost_"):
		return false
	for p in [
		"AlpineValleyTerrain", "Highway_", "Road_", "HQ_DrivewayRamp",
		"TownStreet_", "BridgeDetail_", "SnowShed_", "UpperDamWall",
		"HQ_CompoundPad", "HQ_Helipad_", "RemoteHelipad_", "Substation_Pad",
		"HQ_Model_", "Factory_", "PowerPlant_", "RiverDock_", "TownCurbs_", "Guardrail_",
		"Boulder_", "WaterfallRock_"
	]:
		if n.begins_with(p):
			return true
	return false

func _process_node(node: Node, root: Node) -> void:
	var n := String(node.name)

	if node is DirectionalLight3D:
		node.visible = false
		return
	if n.begins_with("VFX_"):
		_attach_vfx(node, root)
	elif n.begins_with("Light_"):
		_attach_light(node, root)
	elif node is ImporterMeshInstance3D or node is MeshInstance3D:
		if n.begins_with("Water_"):
			var sm := ShaderMaterial.new()
			sm.shader = WATER_SHADER
			sm.set_shader_parameter("normal_map_a", WATER_NOR_A)
			sm.set_shader_parameter("normal_map_b", WATER_NOR_B)
			_apply_shader_mat(node, sm)
			_water_count += 1
		elif n.begins_with("Waterfall_"):
			var fm := ShaderMaterial.new()
			fm.shader = WATERFALL_SHADER
			fm.set_shader_parameter("foam_texture", WATERFALL_FOAM)
			fm.set_shader_parameter("distort_normal", WATER_NOR_A)
			_apply_shader_mat(node, fm)
			_water_count += 1
		elif _needs_collision(n):
			_add_trimesh_collision(node, root)

	for ch in node.get_children():
		if ch is StaticBody3D:
			continue
		_process_node(ch, root)

func _apply_shader_mat(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = mat
	elif node is ImporterMeshInstance3D and node.mesh != null:
		var im: ImporterMesh = node.mesh
		for si in range(im.get_surface_count()):
			im.set_surface_material(si, mat)

func _add_trimesh_collision(node: Node, root: Node) -> void:
	var shape: ConcavePolygonShape3D = null
	if node is MeshInstance3D and node.mesh != null:
		shape = node.mesh.create_trimesh_shape()
	elif node is ImporterMeshInstance3D and node.mesh != null:
		var am: ArrayMesh = node.mesh.get_mesh()
		if am != null:
			shape = am.create_trimesh_shape()
	if shape == null:
		return
	var body := StaticBody3D.new()
	body.name = String(node.name) + "_ColBody"
	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = shape
	body.add_child(col)
	node.add_child(body)
	body.owner = root
	col.owner = root
	_col_count += 1

func _make_particle_base(tex: Texture2D, color: Color, amount: int, lifetime: float, scale_min: float, scale_max: float, vel: Vector3, spread: float, gravity: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.randomness = 0.45

	var pm := ParticleProcessMaterial.new()
	pm.direction = vel.normalized()
	pm.spread = spread
	pm.initial_velocity_min = vel.length() * 0.7
	pm.initial_velocity_max = vel.length() * 1.3
	pm.gravity = gravity
	pm.scale_min = scale_min
	pm.scale_max = scale_max
	var grad := Gradient.new()
	grad.set_color(0, Color(color.r, color.g, color.b, 0.0))
	grad.add_point(0.18, color)
	grad.set_color(grad.get_point_count() - 1, Color(color.r, color.g, color.b, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_texture = tex
	mat.vertex_color_use_as_albedo = true
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.material = mat
	p.draw_pass_1 = q
	return p

func _attach_vfx(anchor: Node, root: Node) -> void:
	var n := String(anchor.name)
	var p: GPUParticles3D = null
	if n.begins_with("VFX_ChimneySmoke_"):
		p = _make_particle_base(PUFF_TEX, Color(0.84, 0.87, 0.90, 0.42), 10, 4.5, 1.4, 4.2, Vector3(1.2, 2.8, 0.4), 18.0, Vector3(0.4, 0.5, 0.1))
	elif n.begins_with("VFX_PowerSteam_"):
		p = _make_particle_base(PUFF_TEX, Color(0.92, 0.95, 0.98, 0.58), 16, 5.2, 4.5, 11.0, Vector3(1.8, 5.2, 0.6), 24.0, Vector3(0.5, 0.9, 0.2))
	elif n.begins_with("VFX_StrandedSmoke_"):
		p = _make_particle_base(SMOKE_TEX, Color(0.22, 0.22, 0.24, 0.72), 12, 3.6, 1.1, 3.8, Vector3(0.8, 3.2, 0.3), 22.0, Vector3(0.4, 0.8, 0.1))
	elif n.begins_with("VFX_FlareSmoke_"):
		p = _make_particle_base(SMOKE_TEX, Color(1.0, 0.18, 0.12, 0.82), 14, 4.0, 1.2, 4.6, Vector3(0.9, 4.0, 0.4), 16.0, Vector3(0.5, 0.9, 0.1))
	elif n.begins_with("VFX_WaterfallMist_"):
		p = _make_particle_base(PUFF_TEX, Color(0.90, 0.96, 1.0, 0.44), 24, 4.5, 22.0, 42.0, Vector3(0.0, 6.5, 0.0), 65.0, Vector3(0.0, 0.5, 0.0))
	elif n.begins_with("VFX_HeliRotorWash_"):
		p = _make_particle_base(PUFF_TEX, Color(0.92, 0.96, 1.0, 0.26), 14, 1.5, 2.5, 6.5, Vector3(0.0, 0.5, 0.0), 88.0, Vector3(0.0, 0.2, 0.0))
	if p:
		p.name = "Emitter_" + n
		p.visibility_range_end = 280.0
		anchor.add_child(p)
		p.owner = root
		_vfx_count += 1

func _attach_light(anchor: Node, root: Node) -> void:
	var n := String(anchor.name)
	var l := OmniLight3D.new()
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 85.0
	l.distance_fade_length = 35.0
	if n.begins_with("Light_StreetLamp_"):
		l.light_color = Color(1.0, 0.76, 0.42)
		l.light_energy = 2.8
		l.omni_range = 24.0
	elif n.begins_with("Light_Helipad_"):
		l.light_color = Color(1.0, 0.88, 0.65)
		l.light_energy = 4.2
		l.omni_range = 36.0
	elif n.begins_with("Light_Flare_"):
		l.light_color = Color(1.0, 0.18, 0.12)
		l.light_energy = 3.8
		l.omni_range = 20.0
	else:
		l.light_color = Color(1.0, 0.72, 0.38)
		l.light_energy = 2.2
		l.omni_range = 16.0
	l.name = "Omni_" + n
	anchor.add_child(l)
	l.owner = root
	_light_count += 1
