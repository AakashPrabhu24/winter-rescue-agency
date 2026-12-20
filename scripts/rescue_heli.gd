extends RigidBody3D

signal seat_changed(seat_idx: int, seat_label: String)
signal side_doors_changed(open: bool)
signal rope_state_changed(deployed: bool, length_m: float, victim_attached: bool)

const SurvivorVisual := preload("res://scripts/survivor_visual.gd")

const SEAT_LABELS: Array[String] = [
	"Pilot (Front Cockpit)",
	"Crew Left (Middle Cabin)",
	"Crew Right (Middle Cabin)",
]
const SEAT_OFFSETS: Array[Vector3] = [
	Vector3(-0.48, 0.95, -2.05),
	Vector3(-0.72, 0.95, -1.05),
	Vector3(0.72, 0.95, -1.05),
]
const MAX_ROPE_LENGTH: float = 65.0
const ROPE_SEGMENTS: int = 24
const ROPE_EXTEND_SPEED: float = 9.5
const ROPE_WHEEL_STEP: float = 2.6

@export var max_climb_accel: float = 10.5
@export var max_descend_accel: float = 8.5
@export var max_pitch_deg: float = 28.0
@export var max_roll_deg: float = 28.0
@export var yaw_rate_rad: float = 1.65
@export var spool_up_rate: float = 0.34
@export var spool_down_rate: float = 0.22
@export var tilt_stiffness: float = 110000.0
@export var tilt_damping: float = 28000.0
@export var yaw_damping: float = 22000.0
@export var horiz_drag: float = 0.55
@export var vert_drag: float = 1.45
@export var hover_alt_kp: float = 2.8
@export var hover_alt_kd: float = 4.2
@export var max_rpm_spin_rad: float = 28.0

var entity: VehicleEntity
var _main_rotor: Node3D
var _tail_rotor: Node3D
var _blur_disc: MeshInstance3D
var _blur_mat: StandardMaterial3D
var _ground_ray: RayCast3D
var _rotor_wash: GPUParticles3D
var _searchlight: SpotLight3D
var _strobe_light: OmniLight3D
var _nav_red: OmniLight3D
var _nav_green: OmniLight3D
var _cabin_light: OmniLight3D
var _winch_anchor: Marker3D
var _rappel_cam: Camera3D

var _side_door_nodes: Array[Dictionary] = []
var _hinged_door_pivots: Array[Dictionary] = []

var engine_on: bool = false
var engine_rpm: float = 0.0  # 0.0 to 1.0
var _gravity: float = 9.8
var _strobe_timer: float = 0.0
var _nav_blink_timer: float = 0.0
var _web_light_check_accum: float = 0.0
var _web_omni_allowed: bool = false

# Auto-hover state (holds altitude rock-steady when Space/Ctrl released)
var _hover_target_y: float = 0.0
var _hover_locked: bool = false

# 3-seat & cabin doors state
var current_seat: int = 0
var side_doors_open: bool = false
var seat_occupants: Dictionary = {"0": "", "1": "", "2": ""}
var local_player_id: String = ""
var _remote_target_pos: Vector3 = Vector3.ZERO
var _remote_target_rot: Vector3 = Vector3.ZERO
var _has_remote_pilot_xf: bool = false
var _last_crew_net_len: float = -1.0
var _crew_net_accum: float = 0.0

# Rappel / rescue rope state
var rope_deployed: bool = false
var rope_length: float = 0.0
var victim_attached: bool = false
var _attached_victim_name: String = ""
var _rope_mesh_inst: MeshInstance3D = null
var _rope_imm: ImmediateMesh = null
var _rope_hook: MeshInstance3D = null
var _rope_victim_badge: Node3D = null
var _rope_sway_phase: float = 0.0
var _rope_emit_accum: float = 0.0
var _rope_visual_accum: float = 0.0
var _last_emitted_rope_len: float = -1.0
var _rappel_cam_yaw: float = 0.0
var _rappel_cam_pitch: float = -0.35

# Smoothed residual-free flight inputs (strictly zeroed when inactive/exiting)
var _cmd_collective: float = 0.0
var _cmd_pitch: float = 0.0
var _cmd_roll: float = 0.0
var _cmd_yaw: float = 0.0


func _ready() -> void:
	mass = 2400.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	# Centered directly beneath the main rotor mast [-0.02, 3.427, -1.378]
	center_of_mass = Vector3(-0.02, 0.90, -1.378)
	linear_damp = 0.20
	angular_damp = 0.80
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	_hover_target_y = global_position.y

	_main_rotor = _find_named(self, "MainRotor")
	_tail_rotor = _find_named(self, "TailRotor")
	_blur_disc = get_node_or_null("RotorBlurDisc") as MeshInstance3D
	if _blur_disc:
		_blur_mat = StandardMaterial3D.new()
		_blur_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_blur_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_blur_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_blur_mat.albedo_color = Color(0.18, 0.20, 0.22, 0.0)
		_blur_disc.material_override = _blur_mat
		_blur_disc.visible = false

	_ground_ray = $GroundRay as RayCast3D
	_rotor_wash = get_node_or_null("RotorWash") as GPUParticles3D
	_searchlight = get_node_or_null("Searchlight") as SpotLight3D
	_strobe_light = get_node_or_null("StrobeLight") as OmniLight3D
	_nav_red = get_node_or_null("NavRed") as OmniLight3D
	_nav_green = get_node_or_null("NavGreen") as OmniLight3D
	_cabin_light = get_node_or_null("CabinLight") as OmniLight3D
	_winch_anchor = get_node_or_null("WinchAnchor") as Marker3D
	_rappel_cam = get_node_or_null("RappelCamera") as Camera3D
	if _rappel_cam:
		_rappel_cam.current = false
		_rappel_cam.far = 4000.0

	_collect_side_door_nodes(self)
	_split_baked_front_doors()
	side_doors_open = true

	entity = VehicleEntity.new()
	entity.name = "VehicleEntity"
	entity.vehicle_display_name = "Rescue Helicopter (Flight Care 2)"
	entity.enter_prompt = "[E] Board Rescue Helicopter"
	entity.exit_prompt = "[F] Exit · [Tab] Seat · [T] Doors · [L] Lights"
	entity.chase_spring_length = 16.0
	entity.fuel_burn_rate = 0.0
	entity.seat_local_offset = SEAT_OFFSETS[0]
	add_child(entity)
	entity.setup_shared_rig(self)
	entity.active_state_changed.connect(_on_active_changed)

	_sync_lights_immediate()
	_setup_volumetric_rotor_wash()
	if OS.has_feature("web") and _rotor_wash:
		_rotor_wash.amount = maxi(1, int(round(float(_rotor_wash.amount) * 0.5)))
	_setup_rappel_rope_visuals()


func _split_baked_front_doors() -> void:
	# rescue_heli.glb bakes both open front doors directly inside Fuselage at |x| > 0.90,
	# y in [0.90..2.35], z in [-3.85..-2.25]. Split them ONCE at startup into real hinged
	# pivots so boarding the helicopter smoothly swings both doors flush shut.
	var fuse_mi: MeshInstance3D = _find_named(self, "Fuselage") as MeshInstance3D
	if fuse_mi == null or not (fuse_mi.mesh is ArrayMesh):
		return
	var src_mesh: ArrayMesh = fuse_mi.mesh as ArrayMesh
	var surf_count: int = src_mesh.get_surface_count()
	if surf_count == 0:
		return

	var left_hinge := Vector3(-0.88, 1.55, -3.55)
	var right_hinge := Vector3(0.88, 1.55, -3.55)
	var body_mesh := ArrayMesh.new()
	var left_mesh := ArrayMesh.new()
	var right_mesh := ArrayMesh.new()
	var left_tris: int = 0
	var right_tris: int = 0

	for si in range(surf_count):
		var arrays: Array = src_mesh.surface_get_arrays(si)
		if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
			continue
		var mat: Material = fuse_mi.get_active_material(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var has_n: bool = norms.size() == verts.size()
		var has_uv: bool = uvs.size() == verts.size()
		var has_idx: bool = idxs.size() >= 3
		var tri_count: int = (idxs.size() / 3) if has_idx else (verts.size() / 3)

		var st_body := SurfaceTool.new()
		var st_left := SurfaceTool.new()
		var st_right := SurfaceTool.new()
		st_body.begin(Mesh.PRIMITIVE_TRIANGLES)
		st_left.begin(Mesh.PRIMITIVE_TRIANGLES)
		st_right.begin(Mesh.PRIMITIVE_TRIANGLES)
		var n_body := 0
		var n_left := 0
		var n_right := 0

		for ti in range(tri_count):
			var i0: int = idxs[ti * 3] if has_idx else ti * 3
			var i1: int = idxs[ti * 3 + 1] if has_idx else ti * 3 + 1
			var i2: int = idxs[ti * 3 + 2] if has_idx else ti * 3 + 2
			var v0: Vector3 = verts[i0]
			var v1: Vector3 = verts[i1]
			var v2: Vector3 = verts[i2]
			var c: Vector3 = (v0 + v1 + v2) / 3.0
			var target_st: SurfaceTool = st_body
			var offset := Vector3.ZERO
			if c.y > 0.90 and c.y < 2.35 and c.z > -3.85 and c.z < -2.25:
				if c.x < -0.90:
					target_st = st_left
					offset = left_hinge
					n_left += 1
				elif c.x > 0.90:
					target_st = st_right
					offset = right_hinge
					n_right += 1
				else:
					n_body += 1
			else:
				n_body += 1

			for vi in [i0, i1, i2]:
				if has_n:
					target_st.set_normal(norms[vi])
				if has_uv:
					target_st.set_uv(uvs[vi])
				target_st.add_vertex(verts[vi] - offset)

		if n_body > 0:
			if mat:
				st_body.set_material(mat)
			st_body.commit(body_mesh)
		if n_left > 0:
			if mat:
				st_left.set_material(mat)
			st_left.commit(left_mesh)
			left_tris += n_left
		if n_right > 0:
			if mat:
				st_right.set_material(mat)
			st_right.commit(right_mesh)
			right_tris += n_right

	if left_tris == 0 and right_tris == 0:
		return

	fuse_mi.mesh = body_mesh
	var door_parent: Node = fuse_mi.get_parent()
	if left_tris > 0:
		var lp := Node3D.new()
		lp.name = "LeftFrontDoorPivot"
		lp.position = left_hinge
		door_parent.add_child(lp)
		var lmi := MeshInstance3D.new()
		lmi.name = "LeftFrontDoorMesh"
		lmi.mesh = left_mesh
		lp.add_child(lmi)
		_hinged_door_pivots.append({"node": lp, "closed_yaw": deg_to_rad(43.0)})
	if right_tris > 0:
		var rp := Node3D.new()
		rp.name = "RightFrontDoorPivot"
		rp.position = right_hinge
		door_parent.add_child(rp)
		var rmi := MeshInstance3D.new()
		rmi.name = "RightFrontDoorMesh"
		rmi.mesh = right_mesh
		rp.add_child(rmi)
		_hinged_door_pivots.append({"node": rp, "closed_yaw": deg_to_rad(-43.0)})


func _collect_side_door_nodes(node: Node) -> void:
	var nm: String = String(node.name).to_lower()
	if node is Node3D and ("door" in nm) and ("side" in nm or "cabin" in nm or "left" in nm or "right" in nm or nm.ends_with("door")):
		var n3d: Node3D = node as Node3D
		_side_door_nodes.append({
			"node": n3d,
			"closed_pos": n3d.position,
			"side": -1.0 if n3d.position.x < 0.0 else 1.0,
		})
	for ch: Node in node.get_children():
		_collect_side_door_nodes(ch)


func _setup_volumetric_rotor_wash() -> void:
	# Replace flat whitePuff02.png sprite with pure procedural volumetric FBM dust/snow clouds
	if _rotor_wash == null:
		return
	var wash_mat: Material = null
	if OS.has_feature("web"):
		var std := StandardMaterial3D.new()
		std.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		std.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		std.billboard_keep_scale = true
		std.vertex_color_use_as_albedo = true
		std.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		std.albedo_texture = load("res://assets/vfx/whitePuff01.png") as Texture2D
		std.albedo_color = Color(0.90, 0.94, 0.98, 0.58)
		wash_mat = std
	else:
		var dust_sh: Shader = load("res://shaders/volumetric_dust.gdshader") as Shader
		if dust_sh == null:
			return
		var dmat: ShaderMaterial = ShaderMaterial.new()
		dmat.shader = dust_sh
		dmat.set_shader_parameter("dust_color", Color(0.90, 0.94, 0.98, 0.62))
		dmat.set_shader_parameter("noise_scale", 3.4)
		dmat.set_shader_parameter("softness", 1.8)
		dmat.set_shader_parameter("swirl_speed", 1.45)
		wash_mat = dmat

	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(3.6, 3.6)
	q.material = wash_mat
	_rotor_wash.draw_pass_1 = q
	_rotor_wash.amount = 72
	_rotor_wash.lifetime = 1.6

	var pm: ParticleProcessMaterial = _rotor_wash.process_material as ParticleProcessMaterial
	if pm:
		pm.emission_ring_radius = 4.6
		pm.emission_ring_inner_radius = 1.6
		pm.initial_velocity_min = 6.5
		pm.initial_velocity_max = 13.5
		pm.damping_min = 2.8
		pm.damping_max = 5.0
		pm.scale_min = 0.85
		pm.scale_max = 2.15
		pm.gravity = Vector3(0.0, 0.55, 0.0)
		var g: Gradient = Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.18, 0.68, 1.0])
		g.colors = PackedColorArray([
			Color(0.94, 0.96, 1.0, 0.0),
			Color(0.92, 0.95, 1.0, 0.68),
			Color(0.86, 0.91, 0.97, 0.34),
			Color(0.80, 0.86, 0.94, 0.0),
		])
		var gt: GradientTexture1D = GradientTexture1D.new()
		gt.gradient = g
		pm.color_ramp = gt


func _setup_rappel_rope_visuals() -> void:
	_rope_imm = ImmediateMesh.new()
	_rope_mesh_inst = MeshInstance3D.new()
	_rope_mesh_inst.name = "RappelRopeMesh"
	_rope_mesh_inst.top_level = true
	_rope_mesh_inst.mesh = _rope_imm
	_rope_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rope_mat: StandardMaterial3D = StandardMaterial3D.new()
	rope_mat.albedo_color = Color(0.92, 0.56, 0.12, 1.0)
	rope_mat.roughness = 0.72
	rope_mat.emission_enabled = true
	rope_mat.emission = Color(0.35, 0.18, 0.02, 1.0)
	rope_mat.emission_energy_multiplier = 0.35
	_rope_mesh_inst.material_override = rope_mat
	_rope_mesh_inst.visible = false
	add_child(_rope_mesh_inst)

	# Compact metallic winch carabiner tip (no giant red blob!)
	_rope_hook = MeshInstance3D.new()
	_rope_hook.name = "RappelHook"
	_rope_hook.top_level = true
	var sph: CylinderMesh = CylinderMesh.new()
	sph.top_radius = 0.045
	sph.bottom_radius = 0.06
	sph.height = 0.14
	sph.radial_segments = 8
	_rope_hook.mesh = sph
	var hook_mat: StandardMaterial3D = StandardMaterial3D.new()
	hook_mat.albedo_color = Color(0.28, 0.30, 0.34, 1.0)
	hook_mat.metallic = 0.80
	hook_mat.roughness = 0.35
	_rope_hook.material_override = hook_mat
	_rope_hook.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rope_hook.visible = false
	add_child(_rope_hook)

	# The same survivor appears on the bridge, in the river and below the hook.
	_rope_victim_badge = SurvivorVisual.create("Idle")
	if _rope_victim_badge:
		_rope_victim_badge.name = "WinchedSurvivor"
		_rope_victim_badge.position = Vector3(0.0, -1.78, 0.0)
		_rope_victim_badge.visible = false
		_rope_hook.add_child(_rope_victim_badge)


func set_local_player_id(pid: String) -> void:
	local_player_id = pid


func _get_effective_local_pid() -> String:
	if local_player_id != "":
		return local_player_id
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	if gs:
		var pid: String = String(gs.get("player_id"))
		if pid != "":
			return pid
	return "local"


func _is_multiplayer_active() -> bool:
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	return gs != null and bool(gs.get("multiplayer_active"))


func can_board_multiplayer() -> bool:
	var my_pid: String = _get_effective_local_pid()
	for i in range(SEAT_LABELS.size()):
		var occ: String = String(seat_occupants.get(str(i), ""))
		if occ == "" or occ == my_pid:
			return true
	return false


func prepare_local_boarding() -> bool:
	var my_pid: String = _get_effective_local_pid()
	var chosen: int = -1
	# Prefer current_seat if available, else first free seat 0..2
	var cur_occ: String = String(seat_occupants.get(str(current_seat), ""))
	if cur_occ == "" or cur_occ == my_pid:
		chosen = current_seat
	else:
		for i in range(SEAT_LABELS.size()):
			var occ: String = String(seat_occupants.get(str(i), ""))
			if occ == "" or occ == my_pid:
				chosen = i
				break
	if chosen < 0:
		return false
	for k in seat_occupants.keys():
		if String(seat_occupants[k]) == my_pid:
			seat_occupants[k] = ""
	current_seat = chosen
	seat_occupants[str(current_seat)] = my_pid
	if entity:
		entity.seat_local_offset = SEAT_OFFSETS[current_seat]
	_sync_freeze_state()
	_broadcast_heli_state("seats", true)
	return true


func release_player_seat(pid: String) -> void:
	if pid == "":
		return
	var changed: bool = false
	for k in ["0", "1", "2"]:
		if String(seat_occupants.get(k, "")) == pid:
			seat_occupants[k] = ""
			changed = true
	if changed:
		_sync_freeze_state()


func _sync_freeze_state() -> void:
	var my_pid: String = _get_effective_local_pid()
	var seat0_pid: String = String(seat_occupants.get("0", ""))
	var should_freeze: bool = _is_multiplayer_active() and seat0_pid != "" and seat0_pid != my_pid
	if should_freeze:
		if not freeze:
			freeze = true
			_remote_target_pos = global_position
			_remote_target_rot = global_rotation
	else:
		if freeze:
			freeze = false
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
			_hover_target_y = global_position.y
			_hover_locked = true


func _broadcast_heli_state(scope: String, force: bool = false) -> void:
	if not _is_multiplayer_active() or not is_inside_tree():
		return
	var nm: Node = get_node_or_null("/root/NetworkManager")
	if nm == null or not nm.has_method("send_heli_state"):
		return
	var payload: Dictionary = {"scope": scope}
	match scope:
		"pilot":
			payload["pos"] = [global_position.x, global_position.y, global_position.z]
			payload["rot"] = [global_rotation.x, global_rotation.y, global_rotation.z]
			payload["vel"] = [linear_velocity.x, linear_velocity.y, linear_velocity.z]
			payload["ang_vel"] = [angular_velocity.x, angular_velocity.y, angular_velocity.z]
			payload["engine_on"] = engine_on
			payload["engine_rpm"] = engine_rpm
			payload["lights_on"] = (entity != null and entity.lights_on)
		"crew":
			payload["rope_deployed"] = rope_deployed
			payload["rope_length"] = rope_length
			payload["victim_attached"] = victim_attached
			payload["victim_name"] = _attached_victim_name
		"doors":
			payload["doors_open"] = side_doors_open
		"seats":
			payload["seats"] = seat_occupants.duplicate()
		_:
			payload["pos"] = [global_position.x, global_position.y, global_position.z]
			payload["rot"] = [global_rotation.x, global_rotation.y, global_rotation.z]
			payload["vel"] = [linear_velocity.x, linear_velocity.y, linear_velocity.z]
			payload["ang_vel"] = [angular_velocity.x, angular_velocity.y, angular_velocity.z]
			payload["engine_on"] = engine_on
			payload["engine_rpm"] = engine_rpm
			payload["lights_on"] = (entity != null and entity.lights_on)
			payload["doors_open"] = side_doors_open
			payload["rope_deployed"] = rope_deployed
			payload["rope_length"] = rope_length
			payload["victim_attached"] = victim_attached
			payload["victim_name"] = _attached_victim_name
			payload["seats"] = seat_occupants.duplicate()
	nm.call("send_heli_state", payload, force)


func _vec3_from_variant(v: Variant, fallback: Vector3) -> Vector3:
	if v is Vector3:
		return v as Vector3
	if v is Array and (v as Array).size() >= 3:
		var arr: Array = v as Array
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


func apply_remote_heli_state(state: Dictionary) -> void:
	var sender_pid: String = String(state.get("player_id", ""))
	if sender_pid != "" and sender_pid == _get_effective_local_pid():
		return
	var scope: String = String(state.get("scope", "full"))

	if (scope == "seats" or scope == "full") and state.has("seats") and state["seats"] is Dictionary:
		var incoming_seats: Dictionary = state["seats"] as Dictionary
		for k in ["0", "1", "2"]:
			if incoming_seats.has(k):
				seat_occupants[k] = String(incoming_seats[k])
		_sync_freeze_state()

	if scope == "pilot" or scope == "full":
		if state.has("pos"):
			_remote_target_pos = _vec3_from_variant(state["pos"], _remote_target_pos)
			_has_remote_pilot_xf = true
		if state.has("rot"):
			_remote_target_rot = _vec3_from_variant(state["rot"], _remote_target_rot)
			_has_remote_pilot_xf = true
		if state.has("engine_on"):
			engine_on = bool(state["engine_on"])
		if state.has("engine_rpm"):
			engine_rpm = float(state["engine_rpm"])
		if state.has("lights_on") and entity:
			entity.lights_on = bool(state["lights_on"])
			_sync_lights_immediate()
		# If not locally piloted in Seat 0 and unoccupied or frozen, allow immediate initial snap if very far
		if _has_remote_pilot_xf and (freeze or (not (entity and entity.is_active) and String(seat_occupants.get("0", "")) != "")):
			if global_position.distance_to(_remote_target_pos) > 35.0:
				global_position = _remote_target_pos
				global_rotation = _remote_target_rot

	if scope == "crew" or scope == "full":
		if state.has("rope_deployed"):
			var r_dep: bool = bool(state["rope_deployed"])
			rope_deployed = r_dep
			if _rope_mesh_inst:
				_rope_mesh_inst.visible = r_dep
			if _rope_hook:
				_rope_hook.visible = r_dep
		if state.has("rope_length"):
			var min_rope_length: float = 0.5 if rope_deployed else 0.0
			rope_length = clampf(float(state["rope_length"]), min_rope_length, MAX_ROPE_LENGTH)
		if state.has("victim_attached"):
			victim_attached = bool(state["victim_attached"])
		_update_survivor_visual()
		if state.has("victim_name"):
			_attached_victim_name = String(state["victim_name"])

	if scope == "doors" or scope == "full":
		if state.has("doors_open"):
			var want_open: bool = bool(state["doors_open"])
			if want_open != side_doors_open:
				_set_side_doors_open(want_open, false)

# --- Public Seat / Door / Rope API ---

func get_seat_label() -> String:
	var idx: int = clampi(current_seat, 0, SEAT_LABELS.size() - 1)
	return SEAT_LABELS[idx]


func cycle_seat() -> int:
	var my_pid: String = _get_effective_local_pid()
	for offset in range(1, SEAT_LABELS.size() + 1):
		var cand: int = (current_seat + offset) % SEAT_LABELS.size()
		var occ: String = String(seat_occupants.get(str(cand), ""))
		if occ == "" or occ == my_pid:
			if cand != current_seat:
				_set_seat(cand)
			return current_seat
	return current_seat


func _set_seat(idx: int) -> void:
	var clamped: int = clampi(idx, 0, SEAT_LABELS.size() - 1)
	if clamped == current_seat:
		return
	var my_pid: String = _get_effective_local_pid()
	var occ: String = String(seat_occupants.get(str(clamped), ""))
	if occ != "" and occ != my_pid:
		return
	if String(seat_occupants.get(str(current_seat), "")) == my_pid:
		seat_occupants[str(current_seat)] = ""
	current_seat = clamped
	seat_occupants[str(current_seat)] = my_pid
	_apply_seat_state()
	_sync_freeze_state()
	_broadcast_heli_state("seats", true)


func _apply_seat_state() -> void:
	if entity:
		entity.seat_local_offset = SEAT_OFFSETS[current_seat]
		if current_seat == 0:
			entity.exit_prompt = "[F] Exit · [Tab] Seat · [T] Doors · [L] Lights"
		else:
			entity.exit_prompt = "[F] Exit · [Tab] Seat · [R] Rope · [W/S] Climb/Rappel · [T] Doors"
		if entity.is_active:
			entity.interaction_prompt_changed.emit(entity.vehicle_display_name, entity.exit_prompt, true)
		if entity.is_active and is_instance_valid(entity._player_ref) and not rope_deployed:
			entity._player_ref.position = SEAT_OFFSETS[current_seat]
	if current_seat == 0 and rope_deployed:
		_update_active_camera()
	elif current_seat >= 1 and rope_deployed:
		_update_active_camera()
	seat_changed.emit(current_seat, get_seat_label())


func toggle_side_doors() -> bool:
	return _set_side_doors_open(not side_doors_open, true)


func _set_side_doors_open(want_open: bool, broadcast: bool) -> bool:
	side_doors_open = want_open
	for entry: Dictionary in _side_door_nodes:
		var n3d: Node3D = entry["node"] as Node3D
		if not is_instance_valid(n3d):
			continue
		var closed_pos: Vector3 = entry["closed_pos"]
		var side_dir: float = float(entry["side"])
		var target_pos: Vector3 = closed_pos + (Vector3(0.22 * side_dir, 0.0, 1.15) if side_doors_open else Vector3.ZERO)
		var tw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(n3d, "position", target_pos, 0.42)
	for hentry: Dictionary in _hinged_door_pivots:
		var hp: Node3D = hentry["node"] as Node3D
		if not is_instance_valid(hp):
			continue
		var target_yaw: float = 0.0 if side_doors_open else float(hentry["closed_yaw"])
		var htw: Tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		htw.tween_property(hp, "rotation:y", target_yaw, 0.42)
	side_doors_changed.emit(side_doors_open)
	if broadcast:
		_broadcast_heli_state("doors", true)
	return side_doors_open


func toggle_rope() -> bool:
	if rope_deployed:
		rope_deployed = false
		rope_length = 0.0
		_set_local_player_rappelling(false, Vector3.ZERO, 0.0)
		if _rope_mesh_inst:
			_rope_mesh_inst.visible = false
		if _rope_hook:
			_rope_hook.visible = false
		if entity and entity.is_active and is_instance_valid(entity._player_ref):
			entity._player_ref.position = SEAT_OFFSETS[current_seat]
			entity._player_ref.rotation = Vector3.ZERO
		_update_active_camera()
		_emit_rope_state(true)
	else:
		rope_deployed = true
		rope_length = maxf(rope_length, 4.0)
		_rappel_cam_yaw = 0.0
		_rappel_cam_pitch = -0.35
		if _rope_mesh_inst:
			_rope_mesh_inst.visible = true
		if _rope_hook:
			_rope_hook.visible = true
		var anchor_pos: Vector3 = _winch_anchor.global_position if _winch_anchor else to_global(Vector3(1.25, 1.52, -1.05))
		_set_local_player_rappelling(true, anchor_pos, rope_length)
		_update_active_camera()
		_emit_rope_state(true)
	_update_survivor_visual()
	_broadcast_heli_state("crew", true)
	return rope_deployed


func toggle_pilot_winch() -> bool:
	# Unmanned rescue winch rope controlled directly from Seat 0 (Pilot) for solo / hover river rescues.
	if rope_deployed:
		rope_deployed = false
		rope_length = 0.0
		if _rope_mesh_inst:
			_rope_mesh_inst.visible = false
		if _rope_hook:
			_rope_hook.visible = false
		_emit_rope_state(true)
	else:
		rope_deployed = true
		rope_length = maxf(rope_length, 8.0)
		if _rope_mesh_inst:
			_rope_mesh_inst.visible = true
		if _rope_hook:
			_rope_hook.visible = true
		_emit_rope_state(true)
	_update_survivor_visual()
	_broadcast_heli_state("crew", true)
	return rope_deployed


func get_hook_world_position() -> Vector3:
	if _rope_hook and is_instance_valid(_rope_hook) and rope_deployed:
		return _rope_hook.global_position
	return _winch_anchor.global_position if _winch_anchor else global_position


func release_rappel_for_exit() -> void:
	if not rope_deployed:
		return
	rope_deployed = false
	if _rope_mesh_inst:
		_rope_mesh_inst.visible = false
	if _rope_hook:
		_rope_hook.visible = false
	if entity and is_instance_valid(entity._player_ref):
		entity._player_ref.set("_rappel_anchor_velocity", linear_velocity)


func _set_local_player_rappelling(enabled: bool, anchor: Vector3, length_m: float) -> void:
	if not entity or not entity.is_active or current_seat < 1 or not is_instance_valid(entity._player_ref):
		return
	var player: CharacterBody3D = entity._player_ref
	if player.has_method("set_rappel_mode"):
		var player_anchor: Vector3 = anchor
		if enabled:
			var world_parent: Node = entity._player_orig_parent if is_instance_valid(entity._player_orig_parent) else get_parent()
			if player.get_parent() != world_parent:
				var saved_xf: Transform3D = player.global_transform
				player.get_parent().remove_child(player)
				world_parent.add_child(player)
				player.global_transform = saved_xf
			var harness_height: float = 1.18
			var start_below: float = minf(maxf(0.8, length_m - 0.25), 2.2)
			player.global_position = anchor + Vector3.DOWN * start_below - Vector3.UP * harness_height
		player.call("set_rappel_mode", enabled, player_anchor, length_m, linear_velocity)
		if not enabled and player.get_parent() != self:
			var seat_xf: Transform3D = global_transform * Transform3D(Basis.IDENTITY, SEAT_OFFSETS[current_seat])
			player.get_parent().remove_child(player)
			add_child(player)
			player.global_transform = seat_xf
		if enabled:
			if _rappel_cam:
				_rappel_cam.current = true
			if entity.chase_camera:
				entity.chase_camera.current = false
			if entity.cockpit_camera:
				entity.cockpit_camera.current = false


func attach_victim(victim_name: String) -> void:
	victim_attached = true
	_attached_victim_name = victim_name
	_update_survivor_visual()
	_emit_rope_state(true)
	_broadcast_heli_state("crew", true)


func detach_victim() -> String:
	var prev: String = _attached_victim_name
	victim_attached = false
	_attached_victim_name = ""
	_update_survivor_visual()
	_emit_rope_state(true)
	_broadcast_heli_state("crew", true)
	return prev


func _update_survivor_visual() -> void:
	if not is_instance_valid(_rope_victim_badge) or not is_instance_valid(_rope_hook):
		return
	var parent: Node3D = _rope_hook if rope_deployed else self
	if _rope_victim_badge.get_parent() != parent:
		_rope_victim_badge.reparent(parent, false)
	_rope_victim_badge.position = Vector3(0.0, -1.78, 0.0) if rope_deployed else Vector3(0.45, 0.95, -1.05)
	_rope_victim_badge.rotation = Vector3.ZERO
	_rope_victim_badge.visible = victim_attached


func _emit_rope_state(force: bool = false) -> void:
	if force or absf(rope_length - _last_emitted_rope_len) >= 0.25:
		_last_emitted_rope_len = rope_length
		rope_state_changed.emit(rope_deployed, rope_length, victim_attached)


func _update_active_camera() -> void:
	if entity == null or not entity.is_active:
		if _rappel_cam:
			_rappel_cam.current = false
		return
	if rope_deployed and current_seat >= 1 and _rappel_cam:
		if entity.chase_camera:
			entity.chase_camera.current = false
		if entity.cockpit_camera:
			entity.cockpit_camera.current = false
		_rappel_cam.current = true
	else:
		if _rappel_cam:
			_rappel_cam.current = false
		entity._apply_vehicle_camera()


func _find_named(node: Node, target: String) -> Node3D:
	if node.name == target and node is Node3D:
		return node as Node3D
	for ch: Node in node.get_children():
		var found: Node3D = _find_named(ch, target)
		if found:
			return found
	return null


func reset_controls() -> void:
	_cmd_collective = 0.0
	_cmd_pitch = 0.0
	_cmd_roll = 0.0
	_cmd_yaw = 0.0


func _on_active_changed(active: bool) -> void:
	var my_pid: String = _get_effective_local_pid()
	if active:
		seat_occupants[str(current_seat)] = my_pid
		_sync_freeze_state()
		if not engine_on and current_seat == 0:
			engine_on = true
		_hover_target_y = global_position.y
		_hover_locked = true
		if side_doors_open:
			_set_side_doors_open(false, true)
		_update_active_camera()
		seat_changed.emit(current_seat, get_seat_label())
		_broadcast_heli_state("seats", true)
	else:
		if current_seat == 0:
			engine_on = false
			_hover_locked = false
		for k in ["0", "1", "2"]:
			if String(seat_occupants.get(k, "")) == my_pid:
				seat_occupants[k] = ""
		_sync_freeze_state()
		# Clear residual flight inputs when leaving the helicopter.
		if _rappel_cam:
			_rappel_cam.current = false
		reset_controls()
		if not freeze:
			angular_velocity = Vector3(0.0, angular_velocity.y * 0.1, 0.0)
		_broadcast_heli_state("seats", true)


func _is_web_omni_lights_allowed() -> bool:
	if not OS.has_feature("web"):
		return true
	if engine_on or engine_rpm > 0.1 or (entity != null and entity.is_active):
		return true
	if is_inside_tree():
		var ref_node: Node3D = null
		if entity != null and is_instance_valid(entity._player_ref):
			ref_node = entity._player_ref
		elif get_parent() != null:
			ref_node = get_parent().get_node_or_null("Player") as Node3D
		if ref_node == null and get_viewport() != null:
			ref_node = get_viewport().get_camera_3d()
		if ref_node != null and is_instance_valid(ref_node):
			return global_position.distance_squared_to(ref_node.global_position) <= 2025.0 # 45m
	return false


func _sync_lights_immediate() -> void:
	var on: bool = entity != null and entity.lights_on
	if _searchlight:
		_searchlight.visible = on
	_web_omni_allowed = _is_web_omni_lights_allowed()
	if _cabin_light:
		_cabin_light.visible = _web_omni_allowed and (on or (entity != null and entity.is_active))
	if _nav_red:
		_nav_red.visible = _web_omni_allowed
	if _nav_green:
		_nav_green.visible = _web_omni_allowed
	if _strobe_light:
		_strobe_light.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not entity or not entity.is_active:
		return
	if is_instance_valid(entity._player_ref) and entity._player_ref.has_method("is_input_blocked") and bool(entity._player_ref.call("is_input_blocked")):
		return

	# Mouse wheel adjusts rope length when rappelling or using pilot winch rope
	if rope_deployed and event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				rope_length = clampf(rope_length + ROPE_WHEEL_STEP, 0.5, MAX_ROPE_LENGTH)
				_emit_rope_state(true)
				_broadcast_heli_state("crew", true)
				get_viewport().set_input_as_handled()
				return
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				rope_length = clampf(rope_length - ROPE_WHEEL_STEP, 0.5, MAX_ROPE_LENGTH)
				_emit_rope_state(true)
				_broadcast_heli_state("crew", true)
				get_viewport().set_input_as_handled()
				return

	# Mouse look while tracking the rappel camera
	if rope_deployed and current_seat >= 1 and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		var sens: float = entity.mouse_sensitivity
		if has_node("/root/CursorGuard"):
			sens = float(get_node("/root/CursorGuard").mouse_sensitivity)
		_rappel_cam_yaw -= mm.relative.x * sens
		_rappel_cam_pitch = clampf(_rappel_cam_pitch - mm.relative.y * sens, deg_to_rad(-78.0), deg_to_rad(30.0))
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			# Strictly use F to exit helicopter (E is yaw right!)
			if ke.keycode == KEY_F:
				reset_controls()
				if rope_deployed:
					release_rappel_for_exit()
				entity.exit_vehicle()
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_TAB:
				cycle_seat()
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_1:
				_set_seat(0)
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_2:
				_set_seat(1)
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_3:
				_set_seat(2)
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_T:
				toggle_side_doors()
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_R:
				if current_seat >= 1:
					toggle_rope()
				else:
					toggle_pilot_winch()
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_L:
				entity.lights_on = not entity.lights_on
				_sync_lights_immediate()
				_broadcast_heli_state("pilot", true)
				get_viewport().set_input_as_handled()
				return

	if event.is_action_pressed("heli_engine_toggle"):
		if current_seat == 0 and not freeze:
			engine_on = not engine_on
			if engine_on:
				_hover_target_y = global_position.y
				_hover_locked = true
			_broadcast_heli_state("pilot", true)
		get_viewport().set_input_as_handled()
		return

	if entity.handle_shared_input(event):
		_sync_lights_immediate()
		_broadcast_heli_state("pilot", true)
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	# If frozen (remote peer is Seat 0 pilot), interpolate transform smoothly and skip flight physics forces
	if freeze:
		if _has_remote_pilot_xf:
			var t_interp: float = 1.0 - exp(-14.0 * minf(maxf(delta, 0.0), 0.05))
			global_position = global_position.lerp(_remote_target_pos, t_interp)
			global_rotation = Vector3(
				lerp_angle(global_rotation.x, _remote_target_rot.x, t_interp),
				lerp_angle(global_rotation.y, _remote_target_rot.y, t_interp),
				lerp_angle(global_rotation.z, _remote_target_rot.z, t_interp)
			)
	else:
		# Smooth engine RPM spool-up / spool-down
		var wants_power: bool = engine_on and entity != null
		if wants_power:
			engine_rpm = move_toward(engine_rpm, 1.0, spool_up_rate * delta)
		else:
			engine_rpm = move_toward(engine_rpm, 0.0, spool_down_rate * delta)

	# Spin main rotor proportionally to engine_rpm (tail rotor kept stationary per request)
	if _main_rotor:
		_main_rotor.rotate_y(engine_rpm * max_rpm_spin_rad * delta)

	# Fade in semi-transparent spinning rotor-blur disc above 50% RPM
	if _blur_disc and _blur_mat:
		if engine_rpm > 0.5:
			_blur_disc.visible = true
			var t: float = clampf((engine_rpm - 0.5) / 0.5, 0.0, 1.0)
			_blur_mat.albedo_color = Color(0.18, 0.20, 0.22, t * 0.42)
		else:
			_blur_disc.visible = false

	# Ground proximity altitude
	var altitude_m: float = 0.0
	if _ground_ray and _ground_ray.is_colliding():
		altitude_m = maxf(0.0, global_position.y - _ground_ray.get_collision_point().y)
	else:
		altitude_m = maxf(0.0, global_position.y)

	# Read pilot flight controls only in Seat 0 when not frozen.
	var input_blocked: bool = entity != null and is_instance_valid(entity._player_ref) and entity._player_ref.has_method("is_input_blocked") and bool(entity._player_ref.call("is_input_blocked"))
	var tgt_coll: float = 0.0
	var tgt_pitch: float = 0.0
	var tgt_roll: float = 0.0
	var tgt_yaw: float = 0.0
	var pilot_has_stick: bool = not freeze and entity != null and entity.is_active and not entity.is_transitioning and current_seat == 0 and not input_blocked
	if pilot_has_stick:
		tgt_coll = Input.get_action_strength("heli_collective_up") - Input.get_action_strength("heli_collective_down")
		tgt_pitch = Input.get_action_strength("heli_pitch_forward") - Input.get_action_strength("heli_pitch_back")
		tgt_roll = Input.get_action_strength("heli_roll_left") - Input.get_action_strength("heli_roll_right")
		tgt_yaw = Input.get_action_strength("heli_yaw_left") - Input.get_action_strength("heli_yaw_right")

	var smooth_in: float = 1.0 - exp(-9.0 * delta)
	_cmd_collective = lerpf(_cmd_collective, tgt_coll, smooth_in)
	_cmd_pitch = lerpf(_cmd_pitch, tgt_pitch, smooth_in)
	_cmd_roll = lerpf(_cmd_roll, tgt_roll, smooth_in)
	_cmd_yaw = lerpf(_cmd_yaw, tgt_yaw, smooth_in)

	if not freeze:
		var pilot_flying: bool = engine_on and entity != null and entity.is_active and not entity.is_transitioning and current_seat == 0
		if engine_rpm > 0.55 and pilot_flying:
			var lift_factor: float = clampf((engine_rpm - 0.55) / 0.45, 0.0, 1.0)
			var up_cur: Vector3 = global_transform.basis.y.normalized()

			# Tilt-compensated hover lift + rock-solid AUTO-HOVER altitude hold!
			var tilt_comp: float = 1.0 / maxf(0.75, up_cur.dot(Vector3.UP))
			var hover_force: float = mass * _gravity * tilt_comp
			var coll_accel: float = 0.0

			var active_climb_input: bool = absf(tgt_coll) > 0.02
			var settle_on_ground: bool = (not (entity and entity.is_active)) and altitude_m < 0.8 and (not rope_deployed)
			if settle_on_ground:
				hover_force = 0.0
				_hover_locked = false
			elif active_climb_input:
				_hover_locked = false
				_hover_target_y = global_position.y
				coll_accel = _cmd_collective * (max_climb_accel if _cmd_collective >= 0.0 else max_descend_accel)
			else:
				if not _hover_locked:
					_hover_target_y = global_position.y
					_hover_locked = true
				var alt_err: float = _hover_target_y - global_position.y
				coll_accel = clampf(alt_err * hover_alt_kp - linear_velocity.y * hover_alt_kd, -14.0, 14.0)

			var total_lift: float = (hover_force + mass * coll_accel) * lift_factor
			apply_central_force(up_cur * total_lift)

			# Smooth aerodynamic drag (damps vertical velocity cleanly to 0 in hover)
			var horiz_vel: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
			var vert_vel: Vector3 = Vector3(0.0, linear_velocity.y, 0.0)
			var extra_vert_damp: float = vert_drag * (2.4 if _hover_locked else 1.0)
			apply_central_force(-horiz_vel * mass * horiz_drag - vert_vel * mass * extra_vert_damp)

			# Arcade-realistic attitude target (strictly clamped to ±28° pitch & ±28° roll — NEVER flips!)
			var target_pitch_rad: float = -_cmd_pitch * deg_to_rad(max_pitch_deg)
			var target_roll_rad: float = _cmd_roll * deg_to_rad(max_roll_deg)

			var fwd_flat: Vector3 = Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
			if fwd_flat.length_squared() < 0.0001:
				fwd_flat = Vector3.FORWARD
			fwd_flat = fwd_flat.normalized()
			var yaw_angle: float = atan2(-fwd_flat.x, -fwd_flat.z)
			var yaw_basis: Basis = Basis(Vector3.UP, yaw_angle)
			var target_basis: Basis = yaw_basis * Basis(Vector3.RIGHT, target_pitch_rad) * Basis(Vector3.BACK, target_roll_rad)
			var target_up: Vector3 = target_basis.y.normalized()

			# Forward/strafe cyclic thrust when W/S/A/D pressed
			var right_flat: Vector3 = fwd_flat.cross(Vector3.UP).normalized()
			var cyclic_thrust: Vector3 = (fwd_flat * _cmd_pitch - right_flat * _cmd_roll) * mass * 11.5 * lift_factor
			apply_central_force(cyclic_thrust)

			# PD torque auto-levels pitch/roll smoothly toward 0° when W/A/S/D released
			var tilt_err: Vector3 = up_cur.cross(target_up)
			var horiz_ang_vel: Vector3 = angular_velocity - Vector3.UP * angular_velocity.dot(Vector3.UP)
			apply_torque(tilt_err * tilt_stiffness - horiz_ang_vel * tilt_damping)

			# Smooth damped yaw rate control (halts cleanly when Q/E released)
			var desired_yaw_vel: float = _cmd_yaw * yaw_rate_rad
			var yaw_err: float = desired_yaw_vel - angular_velocity.y
			apply_torque(Vector3.UP * yaw_err * yaw_damping)
		elif altitude_m < 1.2 and engine_rpm <= 0.55:
			# On ground with engine spooled down: stay solidly upright & calm
			angular_velocity *= 0.85
			_hover_target_y = global_position.y
			_hover_locked = false

		if entity and entity.is_active and current_seat == 0:
			_broadcast_heli_state("pilot", false)

	# Ground-proximity rotor wash swirling snow VFX
	if _rotor_wash and _ground_ray:
		var low_alt: bool = _ground_ray.is_colliding() and altitude_m < 18.0 and engine_rpm > 0.45
		_rotor_wash.emitting = low_alt
		if low_alt:
			_rotor_wash.global_position = _ground_ray.get_collision_point() + Vector3.UP * 0.25

	# Rappel / rescue rope physics & visuals
	_update_rappel_rope(delta)

	# Strobe & blinking red/green wingtip nav lights
	_strobe_timer += delta
	_nav_blink_timer += delta
	if OS.has_feature("web"):
		_web_light_check_accum += delta
		if engine_on or engine_rpm > 0.1 or (entity != null and entity.is_active):
			_web_omni_allowed = true
		elif _web_light_check_accum >= 0.25:
			_web_light_check_accum = 0.0
			_web_omni_allowed = _is_web_omni_lights_allowed()
	else:
		_web_omni_allowed = true

	if not _web_omni_allowed:
		if _strobe_light:
			_strobe_light.visible = false
		if _nav_red:
			_nav_red.visible = false
		if _nav_green:
			_nav_green.visible = false
		if _cabin_light:
			_cabin_light.visible = false
	else:
		var lights_enabled: bool = (entity != null and entity.lights_on) or (entity != null and entity.siren_on) or engine_rpm > 0.15
		if _strobe_light:
			var blink: bool = fmod(_strobe_timer, 1.1) < 0.12
			_strobe_light.visible = blink and lights_enabled
		if _nav_red and _nav_green:
			var nav_pulse: float = 1.0 if fmod(_nav_blink_timer, 1.6) < 0.95 else 0.28
			var base_e: float = 2.6 if (entity != null and entity.lights_on) else 1.8
			_nav_red.visible = lights_enabled
			_nav_green.visible = lights_enabled
			_nav_red.light_energy = base_e * nav_pulse
			_nav_green.light_energy = base_e * nav_pulse
		if _cabin_light:
			_cabin_light.visible = (entity != null and entity.lights_on) or (entity != null and entity.is_active)

	if entity:
		var forward_spd: float = -linear_velocity.dot(global_transform.basis.z)
		if not (rope_deployed and current_seat >= 1):
			entity.update_chase_camera(delta, forward_spd)
		entity.emit_telemetry(linear_velocity.length() * 3.6, engine_rpm * 100.0, altitude_m)
		var audio := get_node_or_null("/root/AudioManager")
		if audio:
			audio.update_heli_audio(entity.is_active, engine_rpm, delta)


func _update_rappel_rope(delta: float) -> void:
	if not rope_deployed:
		return

	# Allow W/S (crew rappel) or Z/X (pilot winch retract/extend)
	var input_blocked: bool = entity != null and is_instance_valid(entity._player_ref) and entity._player_ref.has_method("is_input_blocked") and bool(entity._player_ref.call("is_input_blocked"))
	if entity and entity.is_active and not input_blocked:
		var extend_input: float = 0.0
		if current_seat >= 1:
			if Input.is_key_pressed(KEY_S):
				extend_input += 1.0
			if Input.is_key_pressed(KEY_W):
				extend_input -= 1.0
		else:
			if Input.is_key_pressed(KEY_X):
				extend_input += 1.0
			if Input.is_key_pressed(KEY_Z):
				extend_input -= 1.0
		if absf(extend_input) > 0.01:
			rope_length = clampf(rope_length + extend_input * ROPE_EXTEND_SPEED * delta, 0.5, MAX_ROPE_LENGTH)
			_crew_net_accum += delta
			if _crew_net_accum >= 0.08 or absf(rope_length - _last_crew_net_len) >= 0.35:
				_crew_net_accum = 0.0
				_last_crew_net_len = rope_length
				_broadcast_heli_state("crew", false)

	var anchor_pos: Vector3 = _winch_anchor.global_position if _winch_anchor else to_global(Vector3(1.25, 1.52, -1.05))
	var max_len: float = rope_length

	# Clamp hook above ground/snow surface using raycast
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			anchor_pos,
			anchor_pos + Vector3.DOWN * (rope_length + 0.45)
		)
		query.collision_mask = 1
		query.exclude = [get_rid()]
		var hit: Dictionary = space.intersect_ray(query)
		if hit.has("position"):
			var hp: Vector3 = hit["position"]
			var ground_dist: float = maxf(0.4, anchor_pos.y - hp.y - 0.35)
			if ground_dist < max_len:
				max_len = ground_dist
				rope_length = minf(rope_length, max_len)

	# Build the visual rope at 30 Hz; player tether remains updated every physics tick.
	_rope_sway_phase += delta * 2.1
	var sway_amp: float = clampf(linear_velocity.length() * 0.025 + 0.06, 0.04, 0.65)
	var sway_dir: Vector3 = Vector3(sin(_rope_sway_phase) * sway_amp, 0.0, cos(_rope_sway_phase * 0.83) * sway_amp * 0.7)
	var end_pos: Vector3 = anchor_pos + Vector3.DOWN * max_len + sway_dir * minf(max_len * 0.14, 1.8)
	var player_hanging: bool = entity and entity.is_active and current_seat >= 1 and is_instance_valid(entity._player_ref) and bool(entity._player_ref.get("rappelling"))
	if player_hanging:
		var player: CharacterBody3D = entity._player_ref
		player.call("set_rappel_tether", anchor_pos, max_len, linear_velocity)
		end_pos = player.global_position + Vector3.UP * 1.18

	_rope_visual_accum += delta
	if _rope_visual_accum >= 1.0 / 30.0 and _rope_imm and _rope_mesh_inst:
		_rope_visual_accum = 0.0
		_rope_mesh_inst.global_transform = Transform3D.IDENTITY
		_rope_imm.clear_surfaces()
		_rope_imm.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		var rope_r: float = 0.045
		var sides: int = 6
		var prev_ring: Array[Vector3] = []
		var step_frac: float = 1.0 / float(ROPE_SEGMENTS)
		var visible_length: float = anchor_pos.distance_to(end_pos)
		for s: int in range(ROPE_SEGMENTS + 1):
			var frac: float = float(s) / float(ROPE_SEGMENTS)
			var bow: float = sin(frac * PI) * minf(visible_length * 0.12, 0.9)
			var center_p: Vector3 = anchor_pos.lerp(end_pos, frac) + sway_dir * bow
			var before_frac: float = maxf(0.0, frac - step_frac)
			var after_frac: float = minf(1.0, frac + step_frac)
			var before_center: Vector3 = anchor_pos.lerp(end_pos, before_frac) + sway_dir * (sin(before_frac * PI) * minf(visible_length * 0.12, 0.9))
			var after_center: Vector3 = anchor_pos.lerp(end_pos, after_frac) + sway_dir * (sin(after_frac * PI) * minf(visible_length * 0.12, 0.9))
			var tangent: Vector3 = (after_center - before_center).normalized()
			var reference_axis: Vector3 = Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
			var ring_right: Vector3 = tangent.cross(reference_axis).normalized()
			var ring_up: Vector3 = tangent.cross(ring_right).normalized()
			var ring: Array[Vector3] = []
			for k: int in range(sides):
				var ang: float = (float(k) / float(sides)) * TAU
				ring.append(center_p + ring_right * cos(ang) * rope_r + ring_up * sin(ang) * rope_r)
			if s > 0:
				for k: int in range(sides):
					var kn: int = (k + 1) % sides
					_rope_imm.surface_add_vertex(prev_ring[k])
					_rope_imm.surface_add_vertex(ring[k])
					_rope_imm.surface_add_vertex(ring[kn])
					_rope_imm.surface_add_vertex(prev_ring[k])
					_rope_imm.surface_add_vertex(ring[kn])
					_rope_imm.surface_add_vertex(prev_ring[kn])
			prev_ring = ring
		_rope_imm.surface_end()

	if _rope_hook:
		_rope_hook.global_position = end_pos
		_rope_hook.visible = (not player_hanging) or victim_attached

	# Keep rappel camera on the character while the CharacterBody handles swing and collisions.
	if player_hanging:
		# Keep rappel camera tracking cleanly around hook/player
		if _rappel_cam and _rappel_cam.current:
			var cam_dist: float = 5.4
			var yaw_basis: Basis = Basis(Vector3.UP, _rappel_cam_yaw)
			var pitch_basis: Basis = Basis(Vector3.RIGHT, _rappel_cam_pitch)
			var offset: Vector3 = yaw_basis * pitch_basis * Vector3(0.0, 0.0, cam_dist)
			var target_cam_pos: Vector3 = end_pos + offset + Vector3(0.0, 0.9, 0.0)
			_rappel_cam.global_position = _rappel_cam.global_position.lerp(target_cam_pos, 1.0 - exp(-10.0 * delta))
			_rappel_cam.look_at(end_pos + Vector3(0.0, -0.25, 0.0), Vector3.UP)

	_rope_emit_accum += delta
	if _rope_emit_accum >= 0.12:
		_rope_emit_accum = 0.0
		_emit_rope_state(false)
