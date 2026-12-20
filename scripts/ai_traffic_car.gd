class_name AITrafficCar
extends VehicleBody3D

## Physics-based AI traffic vehicle (VehicleBody3D) using real models from
## generic_passenger_car_pack via CarPackFactory, 4 critically-damped VehicleWheel3D
## nodes, seated driver silhouette, lookahead loop steering, forward RayCast3D +
## proximity obstacle braking, and automatic stuck/tip-over recovery.

@export var variant_key: String = "sedan"
@export var cruise_speed: float = 11.5
@export var max_engine_force: float = 3600.0
@export var max_brake_force: float = 75.0
@export var lookahead_dist: float = 8.5

var waypoints: PackedVector3Array = PackedVector3Array()
var start_wp_idx: int = 0
var player_ref: Node3D = null
var pedestrian_refs: Array = []
var traffic_refs: Array = []

var _wp_idx: int = 0
var _wheels: Array[VehicleWheel3D] = []
var _front_ray: RayCast3D
var _blocked: bool = false
var _blocked_by_player: bool = false
var _blocked_timer: float = 0.0
var _yield_timer: float = 0.0
var _stuck_timer: float = 0.0
var _ray_timer: float = 0.0
var _steer_angle: float = 0.0
var _far_mode: bool = false
var _simulation_active: bool = true


func setup(
	p_variant: String,
	p_wps: PackedVector3Array,
	p_start_idx: int,
	p_cruise: float,
	day_night: DayNightSystem = null,
	p_player: Node3D = null,
	p_paint := Color(-1, -1, -1)
) -> void:
	variant_key = p_variant
	waypoints = p_wps
	start_wp_idx = p_start_idx % max(1, waypoints.size())
	_wp_idx = (start_wp_idx + 1) % max(1, waypoints.size())
	cruise_speed = p_cruise
	player_ref = p_player

	collision_layer = 2
	collision_mask = 1 | 2 | 4
	mass = 1550.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.14, 0.0)
	linear_damp = 0.18
	angular_damp = 1.85
	can_sleep = false

	# Extract car body + 4 separated wheel meshes from generic_passenger_car_pack
	var rig := CarPackFactory.build_car_rig(variant_key, false, p_paint)
	if rig.is_empty():
		return
	var visual: Node3D = rig["root"]
	visual.name = "CarVisual"
	add_child(visual)
	for mesh_node in visual.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := mesh_node as MeshInstance3D
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh_instance.visibility_range_end = 420.0

	var sz: Vector3 = rig["size"]
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(sz.x * 0.94, sz.y * 0.72, sz.z * 0.95)
	cs.shape = sh
	cs.position = Vector3(0.0, sz.y * 0.56, 0.0)
	add_child(cs)

	# Build 4 real critically-damped VehicleWheel3D nodes matching extracted wheel hubs
	var wheels_data: Array = rig["wheels"]
	for wd in wheels_data:
		var vw := VehicleWheel3D.new()
		var wp: Vector3 = wd["pos"]
		vw.position = Vector3(wp.x, wp.y + 0.03, wp.z)
		vw.wheel_radius = float(wd["radius"])
		vw.wheel_rest_length = 0.18
		vw.suspension_travel = 0.22
		vw.suspension_stiffness = 40.0
		vw.suspension_max_force = 12000.0
		vw.damping_compression = 2.8
		vw.damping_relaxation = 3.6
		vw.wheel_friction_slip = 2.6
		vw.use_as_traction = true
		vw.use_as_steering = bool(wd["is_front"])
		var wnode: Node3D = wd["node"]
		wnode.position = Vector3.ZERO
		vw.add_child(wnode)
		add_child(vw)
		_wheels.append(vw)

	# Simple low-cost seated driver silhouette inside cabin (visible through glass)
	var drv_mat := StandardMaterial3D.new()
	drv_mat.albedo_color = Color(0.14, 0.16, 0.20)
	drv_mat.roughness = 0.85
	var drv_torso := MeshInstance3D.new()
	var dt := BoxMesh.new()
	dt.size = Vector3(0.36, 0.44, 0.24)
	dt.material = drv_mat
	drv_torso.mesh = dt
	drv_torso.position = Vector3(-0.36, sz.y * 0.56, -0.08)
	drv_torso.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(drv_torso)

	var drv_head := MeshInstance3D.new()
	var dh := SphereMesh.new()
	dh.radius = 0.13
	dh.height = 0.26
	dh.radial_segments = 8
	dh.rings = 6
	dh.material = drv_mat
	drv_head.mesh = dh
	drv_head.position = Vector3(-0.36, sz.y * 0.80, -0.08)
	drv_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(drv_head)

	# Forward obstacle RayCast3D (-Z forward direction)
	_front_ray = RayCast3D.new()
	_front_ray.position = Vector3(0.0, 0.78, -sz.z * 0.52)
	_front_ray.target_position = Vector3(0.0, 0.0, -10.5)
	_front_ray.collision_mask = 1 | 2 | 4
	_front_ray.exclude_parent = true
	add_child(_front_ray)

	# Initial placement & yaw facing next waypoint
	if waypoints.size() > 1:
		var p0 := waypoints[start_wp_idx]
		var p1 := waypoints[_wp_idx]
		global_position = p0 + Vector3.UP * 0.35
		var dir := p1 - p0
		dir.y = 0.0
		if dir.length_squared() > 0.01:
			rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)


func set_simulation_active(active: bool) -> void:
	if _simulation_active == active:
		return
	_simulation_active = active
	freeze = not active
	if active:
		sleeping = false
		_reset_to_nearest_waypoint()
	else:
		engine_force = 0.0
		brake = 0.0
		steering = 0.0


func is_simulation_active() -> bool:
	return _simulation_active


func _check_obstacle_ahead() -> bool:
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		return false
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var my_pos := global_position
	_blocked_by_player = false

	# 1. Check player directly ahead in our lane
	if is_instance_valid(player_ref):
		var to_p := player_ref.global_position - my_pos
		to_p.y = 0.0
		var fwd_d := to_p.dot(fwd)
		var lat_d := absf(to_p.dot(right))
		if fwd_d > 1.0 and fwd_d < 9.5 and lat_d < 2.1:
			_blocked_by_player = true
			return true

	# 2. Check pedestrians directly ahead in our lane (only when near player)
	if not _far_mode:
		for npc in pedestrian_refs:
			if not is_instance_valid(npc) or not npc.visible:
				continue
			var to_n: Vector3 = npc.global_position - my_pos
			to_n.y = 0.0
			var fwd_d := to_n.dot(fwd)
			var lat_d := absf(to_n.dot(right))
			if fwd_d > 1.0 and fwd_d < 8.0 and lat_d < 1.9:
				return true

	# 3. Check other AI traffic vehicles strictly in our forward corridor.
	# Ignore oncoming cars in opposite lanes so traffic never freezes nose-to-nose!
	for other in traffic_refs:
		if other == self or not is_instance_valid(other):
			continue
		var to_o: Vector3 = other.global_position - my_pos
		to_o.y = 0.0
		var fwd_d := to_o.dot(fwd)
		var lat_d := absf(to_o.dot(right))
		if fwd_d <= 1.2 or fwd_d > 11.0 or lat_d > 2.2:
			continue
		var other_fwd := -(other as Node3D).global_transform.basis.z
		other_fwd.y = 0.0
		if other_fwd.length_squared() > 0.001:
			other_fwd = other_fwd.normalized()
		# Same-direction follow braking OR close cross-traffic bumper yield
		if other_fwd.dot(fwd) > 0.25:
			return true
		if fwd_d < 6.8 and lat_d < 1.8:
			return true

	return false


func _reset_to_nearest_waypoint() -> void:
	if waypoints.is_empty():
		return
	var best_i := _wp_idx
	var best_d := 999999.0
	for i in range(waypoints.size()):
		var d := global_position.distance_squared_to(waypoints[i])
		if d < best_d:
			best_d = d
			best_i = i
	_wp_idx = (best_i + 1) % waypoints.size()
	var p0 := waypoints[best_i]
	var p1 := waypoints[_wp_idx]
	global_position = p0 + Vector3.UP * 0.45
	var dir := p1 - p0
	dir.y = 0.0
	if dir.length_squared() > 0.01:
		rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_stuck_timer = 0.0


func _physics_process(delta: float) -> void:
	if not _simulation_active or waypoints.size() < 2:
		return

	# Lightweight distance LOD (disable shadows far away & throttle obstacle checks)
	if is_instance_valid(player_ref):
		var dist_p := global_position.distance_to(player_ref.global_position)
		_far_mode = dist_p > 180.0
	else:
		_far_mode = false

	_ray_timer += delta
	var ray_interval := 0.25 if _far_mode else 0.08
	if _ray_timer >= ray_interval:
		_ray_timer = 0.0
		_blocked = _check_obstacle_ahead()

	var fwd := -global_transform.basis.z
	var forward_speed := -linear_velocity.dot(global_transform.basis.z)

	# Advance waypoint when reaching current lookahead point
	var target := waypoints[_wp_idx]
	var flat_to_wp := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	if flat_to_wp.length() < lookahead_dist:
		_wp_idx = (_wp_idx + 1) % waypoints.size()
		target = waypoints[_wp_idx]
		flat_to_wp = Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)

	# Lookahead steering toward target waypoint
	var desired_dir := flat_to_wp.normalized() if flat_to_wp.length_squared() > 0.01 else fwd
	var cross_y := fwd.cross(desired_dir).y
	var dot_f := fwd.dot(desired_dir)
	var steer_err := atan2(cross_y, dot_f) # positive = target is to LEFT (+Y CCW)
	var max_steer := lerpf(0.46, 0.22, clampf(absf(forward_speed) / 20.0, 0.0, 1.0))
	_steer_angle = move_toward(_steer_angle, clampf(steer_err * 0.95, -max_steer, max_steer), 3.4 * delta)
	steering = _steer_angle

	# Slow cleanly on sharp curves
	var corner_scale := clampf(1.0 - absf(steer_err) * 0.65, 0.42, 1.0)
	var tgt_speed := 0.0 if _blocked else cruise_speed * corner_scale

	# Anti-deadlock: if stopped by another vehicle for >3s (NOT the player),
	# briefly yield/creep past so intersections can never permanently freeze.
	if _yield_timer > 0.0:
		_yield_timer -= delta
		_blocked = false
	elif _blocked and not _blocked_by_player and absf(forward_speed) < 0.65:
		_blocked_timer += delta
		if _blocked_timer > 3.0:
			_blocked_timer = 0.0
			_yield_timer = 2.2
			_blocked = false
	else:
		_blocked_timer = 0.0

	# Godot 4 VehicleBody3D: negative engine_force drives local -Z (forward)!
	if _blocked:
		engine_force = 0.0
		brake = max_brake_force
	elif forward_speed < tgt_speed - 0.35:
		var gain := clampf((tgt_speed - forward_speed) * 0.42, 0.32, 1.0)
		engine_force = -max_engine_force * gain
		brake = 0.0
	elif forward_speed > tgt_speed + 1.2:
		engine_force = 0.0
		brake = max_brake_force * 0.45
	else:
		engine_force = -max_engine_force * 0.14
		brake = 0.0

	# Stuck or tip-over recovery (>5 seconds barely moving or flipped >52 deg)
	var tipped := global_transform.basis.y.dot(Vector3.UP) < 0.61
	if tipped or (not _blocked_by_player and absf(forward_speed) < 0.45):
		_stuck_timer += delta
		if _stuck_timer > 5.0:
			_reset_to_nearest_waypoint()
	else:
		_stuck_timer = 0.0
