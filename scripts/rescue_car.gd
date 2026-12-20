extends VehicleBody3D

const WorldNameTagScript := preload("res://scripts/world_name_tag.gd")

@export var max_engine_force: float = 4400.0
@export var max_reverse_force: float = 2800.0
@export var max_brake_force: float = 95.0
@export var max_steer_low_speed: float = 0.48
@export var max_steer_high_speed: float = 0.17
@export var steer_speed: float = 2.8
@export var base_asphalt_grip: float = 2.85
@export var base_snow_grip: float = 1.72
@export var handbrake_rear_grip: float = 0.62
var black_ice_enabled: bool = false
var vehicle_health: float = 100.0
var tailgate_open: bool = false

# Truck bed cargo storage (anti-jitter stabilized slots inside the Kia pickup bed)
var bed_cargo_zone: Area3D
var bed_cargo_anchor: Node3D
var tailgate_node: Node3D
var tailgate_collider: CollisionShape3D
var stored_items: Array[Node] = []
var _name_tag: Node3D
var _bed_size: Vector3 = Vector3(1.66, 0.56, 1.85)
var _bed_center: Vector3 = Vector3(0.0, 1.06, 1.48)
var _bed_slots: Array[Vector3] = []

var entity: VehicleEntity
var _w_fl: VehicleWheel3D
var _w_fr: VehicleWheel3D
var _w_rl: VehicleWheel3D
var _w_rr: VehicleWheel3D
var _headlights: Array[SpotLight3D] = []
var _siren_red: OmniLight3D
var _siren_blue: OmniLight3D
var _siren_red_mat: StandardMaterial3D
var _siren_blue_mat: StandardMaterial3D
var _brake_mat: StandardMaterial3D
var _reverse_mat: StandardMaterial3D
var _spray_rl: GPUParticles3D
var _spray_rr: GPUParticles3D
var _exhaust: GPUParticles3D
var _surface_ray: RayCast3D

var _steer_angle: float = 0.0
var _reversing: bool = false
var _on_snow: bool = true
var _rpm_pct: float = 0.0
var _kia_wheel_rigs: Array[Dictionary] = []
var _kia_wheel_spin_rad: float = 0.0
var _kia_wheel_radius: float = 0.40


func _ready() -> void:
	mass = 2100.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.16, -0.15)
	linear_damp = 0.15
	angular_damp = 1.65

	_w_fl = $WheelFL as VehicleWheel3D
	_w_fr = $WheelFR as VehicleWheel3D
	_w_rl = $WheelRL as VehicleWheel3D
	_w_rr = $WheelRR as VehicleWheel3D
	_surface_ray = $SurfaceRay as RayCast3D
	_spray_rl = get_node_or_null("SprayRL") as GPUParticles3D
	_spray_rr = get_node_or_null("SprayRR") as GPUParticles3D
	_exhaust = get_node_or_null("ExhaustSmoke") as GPUParticles3D

	var hl_l := get_node_or_null("HeadlightL") as SpotLight3D
	var hl_r := get_node_or_null("HeadlightR") as SpotLight3D
	if hl_l: _headlights.append(hl_l)
	if hl_r: _headlights.append(hl_r)

	_siren_red = get_node_or_null("SirenRed") as OmniLight3D
	_siren_blue = get_node_or_null("SirenBlue") as OmniLight3D
	_setup_light_meshes()

	entity = VehicleEntity.new()
	entity.name = "VehicleEntity"
	entity.vehicle_display_name = "Kia Rescue Pickup"
	entity.enter_prompt = "[E] Drive Kia Pickup"
	entity.exit_prompt = "[E / F] Exit Kia Pickup"
	entity.chase_spring_length = 7.8
	entity.seat_local_offset = Vector3(-0.42, 0.68, -0.32)
	add_child(entity)
	entity.setup_shared_rig(self)
	entity.active_state_changed.connect(_on_active_changed)

	_apply_lights(false)
	_apply_siren(false)
	_replace_with_car_pack_rig()
	_setup_truck_bed_cargo()
	_setup_volumetric_dust_fx()
	_setup_name_tag()


func _on_active_changed(active: bool) -> void:
	if not active:
		reset_controls()


func reset_controls() -> void:
	engine_force = 0.0
	brake = 24.0
	_steer_angle = 0.0
	steering = 0.0
	_reversing = false


func _replace_with_car_pack_rig() -> void:
	var old_root := get_node_or_null("ModelRoot")
	if old_root:
		old_root.visible = false
		old_root.queue_free()

	# Primary player vehicle: 2025 Kia Tasman Pickup (res://assets/models/vehicles/kia_tasman_2025/scene.gltf)
	const TASMAN_PATH := "res://assets/models/vehicles/kia_tasman_2025/scene.gltf"
	if ResourceLoader.exists(TASMAN_PATH):
		var packed := load(TASMAN_PATH) as PackedScene
		if packed:
			var raw := packed.instantiate() as Node3D
			var holder := Node3D.new()
			holder.name = "KiaTasmanVisual"
			holder.add_child(raw)
			add_child(holder)

			# Measure raw AABB across all meshes so scaling & grounding are 100% exact
			var full := AABB()
			var first := true
			var meshes: Array[MeshInstance3D] = []
			_collect_meshes(raw, meshes)
			var inv_holder := holder.global_transform.affine_inverse()
			for mi in meshes:
				if mi.mesh == null:
					continue
				var ma := (inv_holder * mi.global_transform) * mi.get_aabb()
				full = ma if first else full.merge(ma)
				first = false
				# Clear automotive tint on windows so 1st-person CockpitCamera sees cleanly
				var mn := String(mi.name).to_lower()
				if "glass" in mn or "wind" in mn:
					for si in range(mi.mesh.get_surface_count()):
						var bm := mi.get_active_material(si)
						if bm is StandardMaterial3D:
							var gm := (bm as StandardMaterial3D).duplicate() as StandardMaterial3D
							gm.albedo_color = Color(0.08, 0.14, 0.20, 0.22)
							gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
							gm.cull_mode = BaseMaterial3D.CULL_BACK
							mi.set_surface_override_material(si, gm)

			# Orient longest axis along Z (front facing -Z in Godot) & scale to real Kia Tasman 5.41m length
			var is_x_long := full.size.x > full.size.z
			var raw_len := full.size.x if is_x_long else full.size.z
			var sc := 5.41 / maxf(0.001, raw_len)
			raw.scale = Vector3(sc, sc, sc)
			if is_x_long:
				raw.rotation_degrees = Vector3(0.0, -90.0, 0.0)
			else:
				raw.rotation_degrees = Vector3(0.0, 180.0, 0.0)
			# Center X/Z and ground lowest tire vertex cleanly at y = 0
			var ctr := full.get_center()
			if is_x_long:
				raw.position = Vector3(ctr.z * sc, -full.position.y * sc, -ctr.x * sc)
			else:
				raw.position = Vector3(ctr.x * sc, -full.position.y * sc, ctr.z * sc)

			var sz_t := Vector3(
				(full.size.z if is_x_long else full.size.x) * sc,
				full.size.y * sc,
				raw_len * sc
			)
			print("[RescueCar] Loaded Kia Tasman 2025: scale=%.4f size=%s" % [sc, str(sz_t)])

			# Lower chassis + solid front cab collider (keeps rear cargo bed open!)
			var bcol := get_node_or_null("BodyCollider") as CollisionShape3D
			if bcol:
				var sh := BoxShape3D.new()
				sh.size = Vector3(sz_t.x * 0.92, sz_t.y * 0.38, sz_t.z * 0.96)
				bcol.shape = sh
				bcol.position = Vector3(0.0, sz_t.y * 0.34, 0.0)
				var cab_col := CollisionShape3D.new()
				var cab_sh := BoxShape3D.new()
				cab_sh.size = Vector3(sz_t.x * 0.86, sz_t.y * 0.44, sz_t.z * 0.48)
				cab_col.shape = cab_sh
				cab_col.position = Vector3(0.0, sz_t.y * 0.72, -sz_t.z * 0.14)
				add_child(cab_col)

			# Cockpit camera at driver eye level inside Kia Tasman cabin
			var cockpit := get_node_or_null("CockpitCamera") as Camera3D
			if cockpit:
				cockpit.position = Vector3(-0.38, sz_t.y * 0.78, -sz_t.z * 0.12)
				cockpit.near = 0.08
				cockpit.fov = 74.0

			# Position physics VehicleWheel3D nodes accurately under Tasman wheelbase
			var wx := sz_t.x * 0.43
			var wz_f := -sz_t.z * 0.31
			var wz_r := sz_t.z * 0.31
			var wr := clampf(sz_t.y * 0.21, 0.36, 0.46)
			for pair in [[_w_fl, Vector3(-wx, wr + 0.05, wz_f)], [_w_fr, Vector3(wx, wr + 0.05, wz_f)], [_w_rl, Vector3(-wx, wr + 0.05, wz_r)], [_w_rr, Vector3(wx, wr + 0.05, wz_r)]]:
				var w: VehicleWheel3D = pair[0]
				if w:
					w.position = pair[1]
					w.wheel_radius = wr
			_kia_wheel_radius = wr
			_setup_kia_wheel_rigs(raw)
			_merge_kia_static_meshes(holder)

			# Position emergency lightbar & brake/reverse lights flush on Tasman body
			var bar_r := get_node_or_null("LightBarRed") as Node3D
			var bar_b := get_node_or_null("LightBarBlue") as Node3D
			if bar_r: bar_r.position.y = sz_t.y + 0.04
			if bar_b: bar_b.position.y = sz_t.y + 0.04
			var br_l := get_node_or_null("BrakeLights") as Node3D
			var rv_l := get_node_or_null("ReverseLights") as Node3D
			if br_l:
				br_l.position = Vector3(0.0, sz_t.y * 0.48, sz_t.z * 0.502)
				br_l.scale = Vector3(0.82, 1.0, 1.0)
			if rv_l:
				rv_l.position = Vector3(0.0, sz_t.y * 0.42, sz_t.z * 0.502)
			return

	var rig := CarPackFactory.build_car_rig("pickup", false)
	if rig.is_empty():
		return
	var car_visual: Node3D = rig["root"]
	car_visual.name = "CarPackVisual"
	add_child(car_visual)

	# Update BodyCollider to match exact Kia Pickup dimensions from generic_passenger_car_pack
	var bcol := get_node_or_null("BodyCollider") as CollisionShape3D
	var sz: Vector3 = rig["size"]
	if bcol:
		# Lower chassis + cab collider so the open rear bed stays physically recessed!
		var sh := BoxShape3D.new()
		sh.size = Vector3(sz.x * 0.94, sz.y * 0.40, sz.z * 0.96)
		bcol.shape = sh
		bcol.position = Vector3(0.0, sz.y * 0.34, 0.0)

		# Solid cab upper hull (front half only so rear bed is completely open!)
		var cab_col := CollisionShape3D.new()
		var cab_sh := BoxShape3D.new()
		cab_sh.size = Vector3(sz.x * 0.88, sz.y * 0.46, sz.z * 0.48)
		cab_col.shape = cab_sh
		cab_col.position = Vector3(0.0, sz.y * 0.72, -sz.z * 0.16)
		add_child(cab_col)

	# Make Kia pickup glass clear automotive tint (not opaque black!) so CockpitCam sees cleanly!
	for n in car_visual.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if "glass" in String(mi.name).to_lower():
			for si in range(mi.mesh.get_surface_count()):
				var bm := mi.get_active_material(si)
				if bm is StandardMaterial3D:
					var gm := (bm as StandardMaterial3D).duplicate() as StandardMaterial3D
					gm.albedo_color = Color(0.08, 0.14, 0.20, 0.20)
					gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					gm.cull_mode = BaseMaterial3D.CULL_BACK
					mi.set_surface_override_material(si, gm)

	# Position 1st-person CockpitCamera cleanly inside the Kia pickup cabin with clear hood & windshield sightline
	var cockpit := get_node_or_null("CockpitCamera") as Camera3D
	if cockpit:
		cockpit.position = Vector3(-0.36, sz.y * 0.78, -sz.z * 0.18)
		cockpit.near = 0.08
		cockpit.fov = 74.0

	# Mount the 4 separated wheels onto WheelFL, WheelFR, WheelRL, WheelRR cleanly
	var wheels_data: Array = rig["wheels"]
	for wd in wheels_data:
		var is_front: bool = wd["is_front"]
		var is_left: bool = wd["is_left"]
		var target_w: VehicleWheel3D = null
		if is_front and is_left: target_w = _w_fl
		elif is_front and not is_left: target_w = _w_fr
		elif not is_front and is_left: target_w = _w_rl
		else: target_w = _w_rr
		if target_w:
			var wp: Vector3 = wd["pos"]
			target_w.position = Vector3(wp.x, wp.y + 0.04, wp.z)
			target_w.wheel_radius = float(wd["radius"])
			var wnode: Node3D = wd["node"]
			wnode.position = Vector3.ZERO
			target_w.add_child(wnode)

	# Seat emergency lightbar & rear brake/reverse strips flush on the SUV body
	var bar_r := get_node_or_null("LightBarRed") as Node3D
	var bar_b := get_node_or_null("LightBarBlue") as Node3D
	var sz_r: Vector3 = rig["size"]
	if bar_r: bar_r.position.y = sz_r.y + 0.04
	if bar_b: bar_b.position.y = sz_r.y + 0.04
	var br_l := get_node_or_null("BrakeLights") as Node3D
	var rv_l := get_node_or_null("ReverseLights") as Node3D
	if br_l:
		br_l.position = Vector3(0.0, sz_r.y * 0.48, sz_r.z * 0.505)
		br_l.scale = Vector3(0.76, 1.0, 1.0)
	if rv_l:
		rv_l.position = Vector3(0.0, sz_r.y * 0.42, sz_r.z * 0.505)


func _setup_truck_bed_cargo() -> void:
	# Bed dimensions matching Kia Pickup (2.07 x 1.70 x 5.18m)
	_bed_center = Vector3(0.0, 0.94, 1.56)
	_bed_size = Vector3(1.66, 0.62, 1.92)

	# Precompute neat anti-jitter cargo slots inside the open pickup bed
	_bed_slots.clear()
	for r in range(3):
		for c in range(3):
			var lx := (float(c) - 1.0) * 0.46
			var lz := (float(r) - 1.0) * 0.52
			_bed_slots.append(Vector3(lx, 0.14, lz))

	bed_cargo_anchor = Node3D.new()
	bed_cargo_anchor.name = "BedCargoAnchor"
	bed_cargo_anchor.position = _bed_center
	add_child(bed_cargo_anchor)

	# Open pickup bed floor & side rail walls (physical colliders so items stay inside!)
	_add_bed_wall(Vector3(0.0, _bed_center.y - 0.12, _bed_center.z), Vector3(_bed_size.x + 0.12, 0.12, _bed_size.z + 0.12))
	_add_bed_wall(Vector3(-_bed_size.x * 0.5 - 0.05, _bed_center.y + 0.24, _bed_center.z), Vector3(0.10, 0.58, _bed_size.z))
	_add_bed_wall(Vector3(_bed_size.x * 0.5 + 0.05, _bed_center.y + 0.24, _bed_center.z), Vector3(0.10, 0.58, _bed_size.z))
	_add_bed_wall(Vector3(0.0, _bed_center.y + 0.26, _bed_center.z - _bed_size.z * 0.5 - 0.05), Vector3(_bed_size.x + 0.10, 0.64, 0.10))

	# Hinged toggleable tailgate at rear of bed ([T] when behind truck!)
	tailgate_node = Node3D.new()
	tailgate_node.name = "PickupTailgatePivot"
	tailgate_node.position = Vector3(0.0, _bed_center.y - 0.08, _bed_center.z + _bed_size.z * 0.5 + 0.04)
	add_child(tailgate_node)

	# Tailgate collider only (Kia Tasman 2025 ships with its own detailed sculpted tailgate!)
	tailgate_collider = CollisionShape3D.new()
	var tg_sh := BoxShape3D.new()
	tg_sh.size = Vector3(_bed_size.x + 0.06, 0.54, 0.10)
	tailgate_collider.shape = tg_sh
	tailgate_collider.position = Vector3(0.0, _bed_center.y + 0.18, _bed_center.z + _bed_size.z * 0.5 + 0.04)
	add_child(tailgate_collider)

	# Anti-jitter Cargo Zone Area3D inside the bed
	bed_cargo_zone = Area3D.new()
	bed_cargo_zone.name = "BedCargoZone"
	bed_cargo_zone.collision_layer = 0
	bed_cargo_zone.collision_mask = 8 # PickupableItem layer
	bed_cargo_zone.position = _bed_center + Vector3(0.0, 0.32, 0.0)
	var zcs := CollisionShape3D.new()
	var zsh := BoxShape3D.new()
	zsh.size = Vector3(_bed_size.x, 0.90, _bed_size.z)
	zcs.shape = zsh
	bed_cargo_zone.add_child(zcs)
	add_child(bed_cargo_zone)
	bed_cargo_zone.body_entered.connect(_on_item_entered_bed)


func _add_bed_wall(pos: Vector3, size_v: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size_v
	cs.shape = sh
	cs.position = pos
	add_child(cs)


func _on_item_entered_bed(body: Node) -> void:
	if body == null or not body.has_method("stabilize_in_bed"):
		return
	if body.get("is_in_bed"):
		return
	place_item_in_bed(body)


func place_item_in_bed(item: Node) -> bool:
	if item == null or bed_cargo_anchor == null or not item.has_method("stabilize_in_bed"):
		return false
	# Clean freed entries
	stored_items = stored_items.filter(func(x): return is_instance_valid(x) and x.get("is_in_bed"))
	var slot_idx := stored_items.size() % maxi(1, _bed_slots.size())
	var stack_layer := int(stored_items.size() / maxi(1, _bed_slots.size()))
	var slot_pos := _bed_slots[slot_idx] + Vector3(0.0, float(stack_layer) * 0.24, 0.0)
	item.stabilize_in_bed(bed_cargo_anchor, slot_pos, self)
	if not stored_items.has(item):
		stored_items.append(item)
	return true


func remove_item_from_bed(item: Node, world_parent: Node) -> void:
	stored_items.erase(item)
	if item and item.has_method("release_from_bed"):
		item.release_from_bed(world_parent)


func toggle_tailgate() -> bool:
	tailgate_open = not tailgate_open
	if tailgate_node:
		var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(tailgate_node, "rotation_degrees:x", 92.0 if tailgate_open else 0.0, 0.34)
	if tailgate_collider:
		tailgate_collider.disabled = tailgate_open
	return tailgate_open


func is_player_near_bed(player_pos: Vector3) -> bool:
	var bed_world := to_global(_bed_center + Vector3(0.0, 0.0, 1.3))
	return player_pos.distance_to(bed_world) < 3.6


func repair(amount: float) -> float:
	vehicle_health = minf(100.0, vehicle_health + amount)
	if entity:
		entity.fuel = minf(entity.max_fuel, entity.fuel + amount * 0.45)
	return vehicle_health


func _setup_volumetric_dust_fx() -> void:
	var is_web := OS.has_feature("web")
	var tire_mat: Material = null
	var exh_mat: Material = null
	if is_web:
		var puff_tex := load("res://assets/vfx/whitePuff01.png") as Texture2D
		var std_tire := StandardMaterial3D.new()
		std_tire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		std_tire.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		std_tire.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		std_tire.billboard_keep_scale = true
		std_tire.vertex_color_use_as_albedo = true
		std_tire.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		std_tire.albedo_texture = puff_tex
		std_tire.albedo_color = Color(0.88, 0.92, 0.96, 0.64)
		tire_mat = std_tire

		var std_exh := StandardMaterial3D.new()
		std_exh.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		std_exh.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		std_exh.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		std_exh.billboard_keep_scale = true
		std_exh.vertex_color_use_as_albedo = true
		std_exh.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		std_exh.albedo_texture = puff_tex
		std_exh.albedo_color = Color(0.78, 0.81, 0.86, 0.36)
		exh_mat = std_exh
	else:
		# Replace flat smoke_01.png sprites with pure procedural volumetric FBM dust/snow clouds
		var dust_sh := load("res://shaders/volumetric_dust.gdshader") as Shader
		if dust_sh == null:
			return
		var sm_tire := ShaderMaterial.new()
		sm_tire.shader = dust_sh
		sm_tire.set_shader_parameter("dust_color", Color(0.88, 0.92, 0.96, 0.64))
		sm_tire.set_shader_parameter("noise_scale", 3.8)
		sm_tire.set_shader_parameter("softness", 1.9)
		sm_tire.set_shader_parameter("swirl_speed", 1.2)
		tire_mat = sm_tire

		var sm_exh := ShaderMaterial.new()
		sm_exh.shader = dust_sh
		sm_exh.set_shader_parameter("dust_color", Color(0.78, 0.81, 0.86, 0.36))
		sm_exh.set_shader_parameter("noise_scale", 3.2)
		sm_exh.set_shader_parameter("softness", 2.1)
		sm_exh.set_shader_parameter("swirl_speed", 0.75)
		exh_mat = sm_exh

	var tire_q := QuadMesh.new()
	tire_q.size = Vector2(1.45, 1.45)
	tire_q.material = tire_mat

	var tire_grad := Gradient.new()
	tire_grad.offsets = PackedFloat32Array([0.0, 0.16, 0.65, 1.0])
	tire_grad.colors = PackedColorArray([
		Color(0.92, 0.95, 1.0, 0.0),
		Color(0.90, 0.93, 0.97, 0.72),
		Color(0.82, 0.86, 0.92, 0.36),
		Color(0.76, 0.80, 0.86, 0.0),
	])
	var tire_gt := GradientTexture1D.new()
	tire_gt.gradient = tire_grad

	for p in [_spray_rl, _spray_rr]:
		if p == null:
			continue
		p.draw_pass_1 = tire_q
		p.amount = 8 if is_web else 42
		p.lifetime = 0.85
		var pm := p.process_material as ParticleProcessMaterial
		if pm:
			pm.initial_velocity_min = 3.2
			pm.initial_velocity_max = 6.8
			pm.gravity = Vector3(0.0, -1.8, 0.0)
			pm.damping_min = 1.6
			pm.damping_max = 3.0
			pm.scale_min = 0.65
			pm.scale_max = 1.55
			pm.color_ramp = tire_gt

	if _exhaust:
		var exh_q := QuadMesh.new()
		exh_q.size = Vector2(0.85, 0.85)
		exh_q.material = exh_mat
		_exhaust.draw_pass_1 = exh_q
		_exhaust.amount = 8 if is_web else 22
		_exhaust.lifetime = 1.35
		var epm := _exhaust.process_material as ParticleProcessMaterial
		if epm:
			epm.color_ramp = tire_gt


func _setup_name_tag() -> void:
	# Car world nametag removed (nametags kept strictly on player/NPCs)
	_name_tag = null


func _setup_kia_wheel_rigs(raw: Node3D) -> void:
	_kia_wheel_rigs.clear()
	var targets: Array[Dictionary] = [
		{"matches": ["Ttire_FL_18", "tire_FL"], "steerable": true},
		{"matches": ["Ttire_FR_31", "tire_FR"], "steerable": true},
		{"matches": ["wheel rear_48", "wheel_rear_48"], "steerable": false},
	]
	for tspec in targets:
		var match_list: Array = tspec["matches"] as Array
		var found: Node3D = null
		for ch in raw.find_children("*", "Node3D", true, false):
			var cnm: String = String(ch.name)
			for ms in match_list:
				if String(ms).to_lower() in cnm.to_lower():
					found = ch as Node3D
					break
			if found != null:
				break
		if found == null:
			continue
		# Compute exact wheel-hub center in VehicleBody3D local space from its child mesh AABBs
		var w_aabb := AABB()
		var first := true
		var inv_car := global_transform.affine_inverse()
		for mch in found.find_children("*", "MeshInstance3D", true, false):
			var mi := mch as MeshInstance3D
			if mi.mesh == null:
				continue
			var ma: AABB = (inv_car * mi.global_transform) * mi.get_aabb()
			w_aabb = ma if first else w_aabb.merge(ma)
			first = false
		if first:
			continue
		var hub_local: Vector3 = w_aabb.get_center()
		var steer_pivot := Node3D.new()
		steer_pivot.name = "SteerPivot_" + String(match_list[0]).replace(" ", "_")
		steer_pivot.position = hub_local
		add_child(steer_pivot)

		var spin_pivot := Node3D.new()
		spin_pivot.name = "SpinPivot_" + String(match_list[0]).replace(" ", "_")
		steer_pivot.add_child(spin_pivot)

		var saved_gxf: Transform3D = found.global_transform
		found.get_parent().remove_child(found)
		spin_pivot.add_child(found)
		found.global_transform = saved_gxf

		_kia_wheel_rigs.append({
			"steer_pivot": steer_pivot,
			"spin_pivot": spin_pivot,
			"steerable": bool(tspec["steerable"]),
		})
	print("[RescueCar] Rigged %d Kia Tasman moving wheel assemblies (spin + front steer)." % _kia_wheel_rigs.size())


func _collect_meshes(node: Node, out_list: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out_list.append(node as MeshInstance3D)
	for ch in node.get_children():
		_collect_meshes(ch, out_list)


func _get_relative_transform(node: Node3D, root: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _is_kia_mesh_excluded(mi: MeshInstance3D, holder: Node) -> bool:
	if not mi.visible or mi.mesh == null:
		return true
	if mi.skin != null or mi.skeleton != NodePath(""):
		return true
	var cur: Node = mi
	while cur != null and cur != holder:
		var nm := String(cur.name).to_lower()
		if nm.begins_with("steerpivot_") or nm.begins_with("spinpivot_"):
			return true
		if "glass" in nm or "wind" in nm:
			return true
		cur = cur.get_parent()
	return false


func _merge_kia_static_meshes(holder: Node3D) -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(holder, meshes)
	if meshes.is_empty():
		return

	var buckets: Dictionary = {}
	var merged_nodes: Array[MeshInstance3D] = []
	var is_web := OS.has_feature("web")

	for mi in meshes:
		if _is_kia_mesh_excluded(mi, holder):
			continue
		var xf := _get_relative_transform(mi, holder)
		var scount := mi.mesh.get_surface_count()
		var kept_indices: Array[int] = []
		var merged_any := false
		for si in range(scount):
			if mi.mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				kept_indices.append(si)
				continue
			var mat := mi.get_active_material(si)
			if mat != null:
				var mat_name := String(mat.resource_name).to_lower()
				if "glass" in mat_name or "wind" in mat_name:
					kept_indices.append(si)
					continue
			var arrays := mi.mesh.surface_get_arrays(si)
			if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
				continue
			var mat_id := mat.get_instance_id() if mat != null else 0
			var c_shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if is_web else mi.cast_shadow
			var bkey := "%d|%d" % [mat_id, int(c_shadow)]
			if not buckets.has(bkey):
				buckets[bkey] = {"mat": mat, "shadow": c_shadow, "pieces": []}
			(buckets[bkey]["pieces"] as Array).append({"arrays": arrays, "xf": xf})
			merged_any = true
		if merged_any:
			if kept_indices.is_empty():
				merged_nodes.append(mi)
			else:
				var rem_mesh := ArrayMesh.new()
				for ksi in kept_indices:
					var karr := mi.mesh.surface_get_arrays(ksi)
					var kmat := mi.get_active_material(ksi)
					rem_mesh.add_surface_from_arrays(mi.mesh.surface_get_primitive_type(ksi), karr)
					if kmat != null:
						rem_mesh.surface_set_material(rem_mesh.get_surface_count() - 1, kmat)
				mi.mesh = rem_mesh

	if buckets.is_empty():
		return

	var merged_idx := 0
	for bkey in buckets.keys():
		var b: Dictionary = buckets[bkey] as Dictionary
		var arr_mesh := _build_merged_array_mesh(b["pieces"] as Array, b["mat"] as Material)
		if arr_mesh == null:
			continue
		var out_mi := MeshInstance3D.new()
		out_mi.name = "KiaMerged_%d" % merged_idx
		out_mi.mesh = arr_mesh
		out_mi.cast_shadow = int(b["shadow"]) as GeometryInstance3D.ShadowCastingSetting
		if is_web:
			out_mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		holder.add_child(out_mi)
		merged_idx += 1

	for old_mi in merged_nodes:
		if is_instance_valid(old_mi):
			if old_mi.get_child_count() == 0:
				old_mi.queue_free()
			else:
				old_mi.mesh = null
				old_mi.visible = false

	print("[RescueCar] Merged Kia Tasman static meshes: %d source -> %d material batches." % [merged_nodes.size(), merged_idx])


func _build_merged_array_mesh(pieces: Array, mat: Material) -> ArrayMesh:
	var any_norm := false
	var any_uv := false
	var any_uv2 := false
	var any_col := false
	var any_tan := false
	for p_v in pieces:
		var arrays: Array = (p_v as Dictionary)["arrays"] as Array
		if arrays[Mesh.ARRAY_NORMAL] != null:
			any_norm = true
		if arrays[Mesh.ARRAY_TEX_UV] != null:
			any_uv = true
		if arrays[Mesh.ARRAY_TEX_UV2] != null:
			any_uv2 = true
		if arrays[Mesh.ARRAY_COLOR] != null:
			any_col = true
		if arrays[Mesh.ARRAY_TANGENT] != null:
			any_tan = true

	var out_verts := PackedVector3Array()
	var out_norms := PackedVector3Array()
	var out_uvs := PackedVector2Array()
	var out_uv2s := PackedVector2Array()
	var out_cols := PackedColorArray()
	var out_tans := PackedFloat32Array()
	var out_idxs := PackedInt32Array()

	for p_v in pieces:
		var p: Dictionary = p_v as Dictionary
		var arrays: Array = p["arrays"] as Array
		var xf: Transform3D = p["xf"] as Transform3D
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var vcount := verts.size()
		if vcount == 0:
			continue
		var det := xf.basis.determinant()
		var flip_winding := det < 0.0
		var n_basis := xf.basis.inverse().transposed() if absf(det) > 1e-8 else xf.basis

		var base_v := out_verts.size()
		out_verts.resize(base_v + vcount)
		for vi in range(vcount):
			out_verts[base_v + vi] = xf * verts[vi]

		if any_norm:
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var has_n := norms.size() == vcount
			out_norms.resize(base_v + vcount)
			for vi in range(vcount):
				out_norms[base_v + vi] = (n_basis * norms[vi]).normalized() if has_n else Vector3.UP

		if any_uv:
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var has_u := uvs.size() == vcount
			out_uvs.resize(base_v + vcount)
			for vi in range(vcount):
				out_uvs[base_v + vi] = uvs[vi] if has_u else Vector2.ZERO

		if any_uv2:
			var uv2s: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2] if arrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
			var has_u2 := uv2s.size() == vcount
			out_uv2s.resize(base_v + vcount)
			for vi in range(vcount):
				out_uv2s[base_v + vi] = uv2s[vi] if has_u2 else Vector2.ZERO

		if any_col:
			var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
			var has_c := cols.size() == vcount
			out_cols.resize(base_v + vcount)
			for vi in range(vcount):
				out_cols[base_v + vi] = cols[vi] if has_c else Color.WHITE

		if any_tan:
			var tans: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
			var has_t := tans.size() == vcount * 4
			out_tans.resize((base_v + vcount) * 4)
			for vi in range(vcount):
				var dst := (base_v + vi) * 4
				if has_t:
					var src := vi * 4
					var tv := (xf.basis * Vector3(tans[src], tans[src + 1], tans[src + 2])).normalized()
					out_tans[dst] = tv.x
					out_tans[dst + 1] = tv.y
					out_tans[dst + 2] = tv.z
					out_tans[dst + 3] = -tans[src + 3] if flip_winding else tans[src + 3]
				else:
					out_tans[dst] = 1.0
					out_tans[dst + 1] = 0.0
					out_tans[dst + 2] = 0.0
					out_tans[dst + 3] = 1.0

		var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var base_i := out_idxs.size()
		if idxs.size() >= 3:
			var icount := idxs.size()
			out_idxs.resize(base_i + icount)
			if flip_winding:
				for ti in range(0, icount - 2, 3):
					out_idxs[base_i + ti] = base_v + idxs[ti]
					out_idxs[base_i + ti + 1] = base_v + idxs[ti + 2]
					out_idxs[base_i + ti + 2] = base_v + idxs[ti + 1]
			else:
				for ii in range(icount):
					out_idxs[base_i + ii] = base_v + idxs[ii]
		else:
			out_idxs.resize(base_i + vcount)
			if flip_winding:
				for ti in range(0, vcount - 2, 3):
					out_idxs[base_i + ti] = base_v + ti
					out_idxs[base_i + ti + 1] = base_v + ti + 2
					out_idxs[base_i + ti + 2] = base_v + ti + 1
			else:
				for vi in range(vcount):
					out_idxs[base_i + vi] = base_v + vi

	if out_verts.is_empty():
		return null
	var out_arrays: Array = []
	out_arrays.resize(Mesh.ARRAY_MAX)
	out_arrays[Mesh.ARRAY_VERTEX] = out_verts
	if any_norm:
		out_arrays[Mesh.ARRAY_NORMAL] = out_norms
	if any_uv:
		out_arrays[Mesh.ARRAY_TEX_UV] = out_uvs
	if any_uv2:
		out_arrays[Mesh.ARRAY_TEX_UV2] = out_uv2s
	if any_col:
		out_arrays[Mesh.ARRAY_COLOR] = out_cols
	if any_tan:
		out_arrays[Mesh.ARRAY_TANGENT] = out_tans
	out_arrays[Mesh.ARRAY_INDEX] = out_idxs

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)
	if mat != null:
		mesh.surface_set_material(0, mat)
	return mesh


func _setup_light_meshes() -> void:
	var br := get_node_or_null("BrakeLights") as MeshInstance3D
	if br:
		_brake_mat = StandardMaterial3D.new()
		_brake_mat.albedo_color = Color(0.55, 0.05, 0.04)
		_brake_mat.emission_enabled = false
		_brake_mat.emission = Color(1.0, 0.08, 0.05)
		_brake_mat.emission_energy_multiplier = 4.0
		br.material_override = _brake_mat

	var rv := get_node_or_null("ReverseLights") as MeshInstance3D
	if rv:
		_reverse_mat = StandardMaterial3D.new()
		_reverse_mat.albedo_color = Color(0.85, 0.85, 0.88)
		_reverse_mat.emission_enabled = false
		_reverse_mat.emission = Color(1.0, 0.98, 0.92)
		_reverse_mat.emission_energy_multiplier = 3.0
		rv.material_override = _reverse_mat

	var bar_r := get_node_or_null("LightBarRed") as MeshInstance3D
	if bar_r:
		_siren_red_mat = StandardMaterial3D.new()
		_siren_red_mat.albedo_color = Color(0.8, 0.05, 0.05)
		_siren_red_mat.emission = Color(1.0, 0.08, 0.08)
		_siren_red_mat.emission_energy_multiplier = 5.0
		bar_r.material_override = _siren_red_mat

	var bar_b := get_node_or_null("LightBarBlue") as MeshInstance3D
	if bar_b:
		_siren_blue_mat = StandardMaterial3D.new()
		_siren_blue_mat.albedo_color = Color(0.05, 0.15, 0.85)
		_siren_blue_mat.emission = Color(0.1, 0.4, 1.0)
		_siren_blue_mat.emission_energy_multiplier = 5.0
		bar_b.material_override = _siren_blue_mat


func _unhandled_input(event: InputEvent) -> void:
	if not entity or not entity.is_active:
		return
	if event.is_action_pressed("veh_enter_exit"):
		reset_controls()
		entity.exit_vehicle()
		get_viewport().set_input_as_handled()
		return
	if entity.handle_shared_input(event):
		_apply_lights(entity.lights_on)
		_apply_siren(entity.siren_on)
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	var forward_speed := -linear_velocity.dot(global_transform.basis.z)
	var speed_abs := absf(forward_speed)
	var speed_kmh := speed_abs * 3.6

	# Detect asphalt vs snow for dynamic grip tuning
	_on_snow = true
	if _surface_ray and _surface_ray.is_colliding():
		var col := _surface_ray.get_collider()
		if col:
			var nm := String(col.name).to_lower()
			if "road" in nm or "highway" in nm or "street" in nm or "pad" in nm or "helipad" in nm or "bridge" in nm or "driveway" in nm:
				_on_snow = false

	var base_grip := base_snow_grip if _on_snow else base_asphalt_grip
	if black_ice_enabled:
		base_grip *= 0.46 if _on_snow else 0.52
	var handbrake := false
	var is_braking := false

	if entity and entity.is_active and not entity.is_transitioning:
		var throttle_in := Input.get_action_strength("veh_throttle")
		var brake_in := Input.get_action_strength("veh_brake")
		var steer_in := Input.get_action_strength("veh_steer_left") - Input.get_action_strength("veh_steer_right")
		handbrake = Input.is_action_pressed("veh_handbrake")

		# Speed-sensitive steering (reduces max steer angle at high speeds)
		var speed_t := clampf(speed_abs / 28.0, 0.0, 1.0)
		var max_steer := lerpf(max_steer_low_speed, max_steer_high_speed, speed_t)
		_steer_angle = move_toward(_steer_angle, steer_in * max_steer, steer_speed * delta)
		steering = _steer_angle

		# Reverse gear logic (only reverses after coming to a near-stop)
		if brake_in > 0.1 and forward_speed < 1.2:
			_reversing = true
		elif throttle_in > 0.1 or forward_speed > 1.8:
			_reversing = false

		# Godot 4 VehicleBody3D note: negative engine_force pushes along local -Z (forward),
		# positive engine_force pushes along local +Z (reverse).
		var desired_force := 0.0
		var desired_brake := 0.0
		if _reversing:
			desired_force = brake_in * max_reverse_force
			if throttle_in > 0.1:
				desired_brake = throttle_in * max_brake_force
				is_braking = true
		else:
			desired_force = -throttle_in * max_engine_force
			if brake_in > 0.1:
				desired_brake = brake_in * max_brake_force
				is_braking = true

		if handbrake:
			desired_brake = maxf(desired_brake, max_brake_force * 1.15)
			is_braking = true

		engine_force = desired_force
		brake = desired_brake

		_rpm_pct = lerpf(_rpm_pct, clampf(14.0 + maxf(throttle_in, brake_in if _reversing else 0.0) * 62.0 + (speed_abs / 30.0) * 24.0, 12.0, 100.0), 6.0 * delta)
		entity.update_chase_camera(delta, forward_speed)
	else:
		engine_force = 0.0
		brake = 24.0
		_reversing = false
		_steer_angle = 0.0
		steering = 0.0
		_rpm_pct = lerpf(_rpm_pct, 0.0, 3.0 * delta)

	# Spin & steer the real Kia Tasman 2025 tires accurately with vehicle velocity and steering angle
	if not _kia_wheel_rigs.is_empty():
		_kia_wheel_spin_rad -= (forward_speed / maxf(0.25, _kia_wheel_radius)) * delta
		for wrig in _kia_wheel_rigs:
			var sp: Node3D = wrig.get("steer_pivot") as Node3D
			var rp: Node3D = wrig.get("spin_pivot") as Node3D
			if is_instance_valid(sp) and bool(wrig.get("steerable", false)):
				sp.rotation.y = _steer_angle
			if is_instance_valid(rp):
				rp.rotation.x = _kia_wheel_spin_rad

	# Tune wheel friction slip (handbrake temporarily drops rear slip for drifting/sliding)
	for w in [_w_fl, _w_fr]:
		if w: w.wheel_friction_slip = base_grip
	for w in [_w_rl, _w_rr]:
		if w: w.wheel_friction_slip = handbrake_rear_grip if handbrake else base_grip * 0.96

	# Brake & reverse emissive light toggles
	if _brake_mat:
		_brake_mat.emission_enabled = is_braking
	if _reverse_mat:
		_reverse_mat.emission_enabled = _reversing

	# Emergency flashing lightbar
	if entity and entity.siren_on:
		var ph := entity.update_siren_phase(delta)
		var red_on := sin(ph) > 0.0
		if _siren_red: _siren_red.visible = red_on
		if _siren_blue: _siren_blue.visible = not red_on
		if _siren_red_mat: _siren_red_mat.emission_enabled = red_on
		if _siren_blue_mat: _siren_blue_mat.emission_enabled = not red_on

	# Tire snow/slush spray driven by wheel speed & skidinfo
	_update_spray(_spray_rl, _w_rl, speed_abs)
	_update_spray(_spray_rr, _w_rr, speed_abs)
	if _exhaust:
		_exhaust.emitting = entity != null and entity.is_active

	if entity:
		var audio := get_node_or_null("/root/AudioManager")
		if audio:
			audio.update_vehicle_audio(entity.is_active, speed_abs / 30.0, entity.is_active and Input.get_action_strength("veh_throttle") > 0.1, entity.is_active and Input.get_action_strength("veh_brake") > 0.1, delta)
		entity.emit_telemetry(speed_kmh, _rpm_pct, global_position.y)


func _update_spray(p: GPUParticles3D, w: VehicleWheel3D, speed_abs: float) -> void:
	if p == null or w == null:
		return
	var skid := 1.0 - w.get_skidinfo()
	p.emitting = w.is_in_contact() and (speed_abs > 3.5 or skid > 0.15)


func _apply_lights(on: bool) -> void:
	for hl in _headlights:
		hl.visible = on


func _apply_siren(on: bool) -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio: audio.set_siren(on)
	if not on:
		if _siren_red: _siren_red.visible = false
		if _siren_blue: _siren_blue.visible = false
		if _siren_red_mat: _siren_red_mat.emission_enabled = false
		if _siren_blue_mat: _siren_blue_mat.emission_enabled = false
