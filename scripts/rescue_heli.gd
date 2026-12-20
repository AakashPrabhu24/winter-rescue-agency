extends RigidBody3D

@export var max_climb_accel: float = 10.5
@export var max_descend_accel: float = 8.5
@export var max_pitch_deg: float = 28.0
@export var max_roll_deg: float = 30.0
@export var yaw_rate_rad: float = 1.65
@export var spool_up_rate: float = 0.34
@export var spool_down_rate: float = 0.22
@export var tilt_stiffness: float = 110000.0
@export var tilt_damping: float = 28000.0
@export var yaw_damping: float = 22000.0
@export var horiz_drag: float = 0.55
@export var vert_drag: float = 1.25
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

var engine_on: bool = false
var engine_rpm: float = 0.0  # 0.0 to 1.0
var _gravity: float = 9.8
var _strobe_timer: float = 0.0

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

	entity = VehicleEntity.new()
	entity.name = "VehicleEntity"
	entity.vehicle_display_name = "Rescue Helicopter (Flight Care 2)"
	entity.enter_prompt = "[E] Board Rescue Helicopter"
	entity.exit_prompt = "[F] Exit Helicopter"
	entity.chase_spring_length = 16.0
	entity.fuel_burn_rate = 0.35
	entity.seat_local_offset = Vector3(-0.48, 0.95, -2.05)
	add_child(entity)
	entity.setup_shared_rig(self)
	entity.active_state_changed.connect(_on_active_changed)

	if _searchlight: _searchlight.visible = false
	if _strobe_light: _strobe_light.visible = false
	if _nav_red: _nav_red.visible = true
	if _nav_green: _nav_green.visible = true


func _find_named(node: Node, target: String) -> Node3D:
	if node.name == target and node is Node3D:
		return node as Node3D
	for ch in node.get_children():
		var found := _find_named(ch, target)
		if found:
			return found
	return null


func reset_controls() -> void:
	_cmd_collective = 0.0
	_cmd_pitch = 0.0
	_cmd_roll = 0.0
	_cmd_yaw = 0.0


func _on_active_changed(active: bool) -> void:
	if active:
		if not engine_on and entity.fuel > 0.0:
			engine_on = true
	else:
		# Clear all residual cyclic/collective/yaw inputs so parked heli never spins out or drifts
		reset_controls()
		angular_velocity = Vector3(0.0, angular_velocity.y * 0.1, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if not entity or not entity.is_active:
		return
	# Strictly use F to exit helicopter (E is yaw right!)
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F:
		reset_controls()
		entity.exit_vehicle()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("heli_engine_toggle"):
		engine_on = not engine_on
		get_viewport().set_input_as_handled()
		return
	if entity.handle_shared_input(event):
		if _searchlight:
			_searchlight.visible = entity.lights_on
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	# Smooth engine RPM spool-up / spool-down
	var wants_power := engine_on and entity != null and entity.fuel > 0.0
	if wants_power:
		engine_rpm = move_toward(engine_rpm, 1.0, spool_up_rate * delta)
		if entity and entity.is_active and not entity.is_transitioning:
			entity.fuel = maxf(0.0, entity.fuel - entity.fuel_burn_rate * engine_rpm * delta)
	else:
		engine_rpm = move_toward(engine_rpm, 0.0, spool_down_rate * delta)

	# Spin main & tail rotors proportionally to engine_rpm
	if _main_rotor:
		_main_rotor.rotate_y(engine_rpm * max_rpm_spin_rad * delta)
	if _tail_rotor:
		_tail_rotor.rotate_x(engine_rpm * max_rpm_spin_rad * 4.5 * delta)

	# Fade in semi-transparent spinning rotor-blur disc above 50% RPM
	if _blur_disc and _blur_mat:
		if engine_rpm > 0.5:
			_blur_disc.visible = true
			var t := clampf((engine_rpm - 0.5) / 0.5, 0.0, 1.0)
			_blur_mat.albedo_color = Color(0.18, 0.20, 0.22, t * 0.42)
		else:
			_blur_disc.visible = false

	# Ground proximity altitude
	var altitude_m := 0.0
	if _ground_ray and _ground_ray.is_colliding():
		altitude_m = maxf(0.0, global_position.y - _ground_ray.get_collision_point().y)
	else:
		altitude_m = maxf(0.0, global_position.y)

	# Read standardized intuitive inputs ONLY while active!
	var tgt_coll := 0.0
	var tgt_pitch := 0.0
	var tgt_roll := 0.0
	var tgt_yaw := 0.0
	if entity and entity.is_active and not entity.is_transitioning:
		tgt_coll = Input.get_action_strength("heli_collective_up") - Input.get_action_strength("heli_collective_down")
		# W -> forward (nose down, negative pitch around local X -> local +Y tilts toward -Z forward!)
		# S -> backward (nose up, positive pitch around local X)
		tgt_pitch = Input.get_action_strength("heli_pitch_forward") - Input.get_action_strength("heli_pitch_back")
		# A -> roll left (positive roll around local Z), D -> roll right (negative roll around local Z)
		tgt_roll = Input.get_action_strength("heli_roll_left") - Input.get_action_strength("heli_roll_right")
		# Q -> yaw left (+Y), E -> yaw right (-Y)
		tgt_yaw = Input.get_action_strength("heli_yaw_left") - Input.get_action_strength("heli_yaw_right")

	var smooth_in := 1.0 - exp(-9.0 * delta)
	_cmd_collective = lerpf(_cmd_collective, tgt_coll, smooth_in)
	_cmd_pitch = lerpf(_cmd_pitch, tgt_pitch, smooth_in)
	_cmd_roll = lerpf(_cmd_roll, tgt_roll, smooth_in)
	_cmd_yaw = lerpf(_cmd_yaw, tgt_yaw, smooth_in)

	if engine_rpm > 0.55:
		var lift_factor := clampf((engine_rpm - 0.55) / 0.45, 0.0, 1.0)
		var up_cur := global_transform.basis.y.normalized()

		# Tilt-compensated hover lift: neutral collective holds rock-steady hover!
		var tilt_comp := 1.0 / maxf(0.75, up_cur.dot(Vector3.UP))
		var hover_force := mass * _gravity * tilt_comp
		var coll_accel := _cmd_collective * (max_climb_accel if _cmd_collective >= 0.0 else max_descend_accel)
		# Gently settle when near ground and engine is idling without active climb input
		if not (entity and entity.is_active) and altitude_m < 0.8:
			hover_force = 0.0
		var total_lift := (hover_force + mass * coll_accel) * lift_factor
		apply_central_force(up_cur * total_lift)

		# Smooth aerodynamic drag (prevents infinite horizontal drift or vertical bobbing)
		var horiz_vel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		var vert_vel := Vector3(0.0, linear_velocity.y, 0.0)
		apply_central_force(-horiz_vel * mass * horiz_drag - vert_vel * mass * vert_drag)

		# Arcade-realistic attitude target (strictly clamped to ±28° pitch, ±30° roll — NEVER flips!)
		var target_pitch_rad := -_cmd_pitch * deg_to_rad(max_pitch_deg)
		var target_roll_rad := _cmd_roll * deg_to_rad(max_roll_deg)

		# Build world-space target UP vector relative to current yaw heading
		var fwd_flat := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
		if fwd_flat.length_squared() < 0.0001:
			fwd_flat = Vector3.FORWARD
		fwd_flat = fwd_flat.normalized()
		var yaw_angle := atan2(-fwd_flat.x, -fwd_flat.z)
		var yaw_basis := Basis(Vector3.UP, yaw_angle)
		var target_basis := yaw_basis * Basis(Vector3.RIGHT, target_pitch_rad) * Basis(Vector3.BACK, target_roll_rad)
		var target_up := target_basis.y.normalized()

		# Also add clean forward/strafe cyclic thrust so W/S/A/D responds crisply like a fun arcade-realistic heli!
		var right_flat := fwd_flat.cross(Vector3.UP).normalized()
		var cyclic_thrust := (fwd_flat * _cmd_pitch - right_flat * _cmd_roll) * mass * 11.5 * lift_factor
		apply_central_force(cyclic_thrust)

		# PD torque driving helicopter UP vector smoothly toward target_up (auto-levels when WASD released!)
		var tilt_err := up_cur.cross(target_up)
		var horiz_ang_vel := angular_velocity - Vector3.UP * angular_velocity.dot(Vector3.UP)
		apply_torque(tilt_err * tilt_stiffness - horiz_ang_vel * tilt_damping)

		# Smooth damped yaw rate control (halts cleanly when Q/E released)
		var desired_yaw_vel := _cmd_yaw * yaw_rate_rad
		var yaw_err := desired_yaw_vel - angular_velocity.y
		apply_torque(Vector3.UP * yaw_err * yaw_damping)
	elif altitude_m < 1.2:
		# On ground with engine spooled down: stay solidly upright & calm
		angular_velocity *= 0.85

	# Ground-proximity rotor wash swirling snow VFX
	if _rotor_wash and _ground_ray:
		var low_alt := _ground_ray.is_colliding() and altitude_m < 18.0 and engine_rpm > 0.45
		_rotor_wash.emitting = low_alt
		if low_alt:
			_rotor_wash.global_position = _ground_ray.get_collision_point() + Vector3.UP * 0.25

	# Anti-collision strobe blink
	_strobe_timer += delta
	if _strobe_light:
		var blink := fmod(_strobe_timer, 1.1) < 0.12
		_strobe_light.visible = blink and ((entity != null and entity.siren_on) or engine_rpm > 0.15)

	if entity:
		var forward_spd := -linear_velocity.dot(global_transform.basis.z)
		entity.update_chase_camera(delta, forward_spd)
		entity.emit_telemetry(linear_velocity.length() * 3.6, engine_rpm * 100.0, altitude_m)
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").update_heli_audio(entity.is_active, engine_rpm, delta)
