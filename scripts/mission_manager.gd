class_name MissionManager
extends Node3D

## Runtime controller for the endless, escalating 10-mission RNG system.
## Spawns real exported Blender 3D scenarios (res://assets/models/missions/M01..M10.glb),
## drives live weather (BLIZZARD, NIGHT_SQUALL, fogMultiplier, windStrength),
## truck traction (BLACK_ICE), avalanche ambushes, DOUBLE_SIGNAL 2-victim chain rescues,
## mission countdown timers, and a sleek matte-charcoal Dispatch HUD with rendered previews.

signal mission_changed(mission: Dictionary)

const MODIFIER_COLORS := {
	"BLIZZARD": Color(0.55, 0.80, 1.0),
	"AVALANCHE_AMBUSH": Color(1.0, 0.42, 0.28),
	"RADIO_BLACKOUT": Color(0.86, 0.56, 1.0),
	"THERMAL_GLITCH": Color(0.32, 0.96, 0.82),
	"NIGHT_SQUALL": Color(0.52, 0.58, 0.96),
	"BLACK_ICE": Color(0.62, 0.90, 1.0),
	"FREEZING_TIMER": Color(0.45, 0.72, 1.0),
	"DOUBLE_SIGNAL": Color(1.0, 0.76, 0.24),
}

var progress: Dictionary = {}
var active_mission: Dictionary = {}
var active_victim_pos: Vector3 = Vector3.ZERO
var active_truck_stop: Vector3 = Vector3.ZERO
var active_victim_id: String = ""
var active_victim_title: String = ""
var active_victim_sector: String = ""
var active_remaining: Array[Dictionary] = []
var active_stage: int = 1
var total_victims_this_mission: int = 1
var time_remaining: float = 0.0
var mission_active: bool = false
var avalanche_triggered: bool = false
var initial_route_dist: float = 300.0

var _player: Node3D
var _car: Node3D
var _day_night: DayNightSystem
var _snow_fx: GPUParticles3D
var _atmosphere_fx: Node
var _foliage: Node
var _base_snow_amount: int = 160
var _scenario_root: Node3D
var _beacon_root: Node3D
var _beacon_mat: StandardMaterial3D
var _beacon_light: OmniLight3D
var _avalanche_fx_root: Node3D

# HUD widgets
var _hud_layer: CanvasLayer
var _badge_panel: PanelContainer
var _badge_wave_lbl: Label
var _badge_title_lbl: Label
var _badge_mods_row: HBoxContainer
var _badge_timer_lbl: Label
var _badge_dist_lbl: Label
var _badge_reward_lbl: Label
var _sos_toast: PanelContainer
var _sos_img: TextureRect
var _sos_caller_lbl: Label
var _sos_msg_lbl: Label
var _sos_toast_timer: float = 0.0
var _glitch_timer: float = 0.0
var _alert_banner: PanelContainer
var _alert_lbl: Label
var _alert_timer: float = 0.0
var _board_panel: PanelContainer
var _board_img: TextureRect
var _board_meta_lbl: Label
var _board_title_lbl: Label
var _board_desc_lbl: Label
var _board_stats_lbl: Label
var _board_mods_row: HBoxContainer
var _board_dispatch_btn: Button
var _board_open: bool = false
var _elapsed: float = 0.0


func setup(player: Node3D, car: Node3D, day_night: DayNightSystem, snow_fx: GPUParticles3D, atmosphere_fx: Node = null, foliage: Node = null) -> void:
	_player = player
	_car = car
	_day_night = day_night
	_snow_fx = snow_fx
	_atmosphere_fx = atmosphere_fx
	_foliage = foliage
	if _snow_fx:
		_base_snow_amount = _snow_fx.amount
	progress = MissionGenerator.load_progress()

	_scenario_root = Node3D.new()
	_scenario_root.name = "ActiveMissionScenario"
	add_child(_scenario_root)

	_avalanche_fx_root = Node3D.new()
	_avalanche_fx_root.name = "AvalancheFX"
	add_child(_avalanche_fx_root)

	_build_hud()
	_refresh_board_preview()
	print("[MissionManager] Ready — Completed=%d | Earnings=%s | Next=LVL %d" % [
		int(progress.get("completed_missions", 0)),
		MissionGenerator.format_inr(int(progress.get("total_earnings", 0))),
		int(progress.get("completed_missions", 0)) + 1
	])


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F9:
			dispatch_next_mission()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_G:
			# Only dispatch if player has empty hands; otherwise [G] drops active item!
			var ic := get_parent().get_node_or_null("ItemController") if get_parent() else null
			var holding := false
			if ic:
				var hb: Array = ic.get("hotbar")
				var slot := int(ic.get("active_slot"))
				if slot >= 0 and slot < hb.size() and String(hb[slot]) != "":
					holding = true
			if not holding:
				dispatch_next_mission()
				get_viewport().set_input_as_handled()
		elif event.keycode == KEY_J and mission_active:
			warp_to_active_mission()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_U:
			toggle_dispatch_board()
			get_viewport().set_input_as_handled()


func toggle_dispatch_board(force_state = null) -> void:
	if _board_panel == null:
		return
	_board_open = (not _board_open) if force_state == null else bool(force_state)
	_board_panel.visible = _board_open
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_ui_click()
	if _board_open:
		_refresh_board_preview()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func dispatch_next_mission() -> Dictionary:
	var m := MissionGenerator.generate_next_mission(progress)
	active_mission = m
	mission_active = true
	avalanche_triggered = false
	active_stage = 1
	active_remaining.clear()
	var rv_list: Array = m.get("remaining_victims", [])
	for rv in rv_list:
		active_remaining.append(rv)
	total_victims_this_mission = 1 + active_remaining.size()
	time_remaining = float(m["time_limit_sec"])

	# Persist deck immediately so reloads never repeat until wave finishes
	progress["mission_deck"] = m["next_deck"]
	progress["last_mission_id"] = m["last_mission_id"]
	MissionGenerator.save_progress(progress)

	# Activate primary mission 3D scene + anchors + beacon
	_activate_site(
		String(m["primary_id"]),
		String(m["title"]),
		String(m["clue_area"]),
		m["world_pos"] as Vector3,
		m["victim_pos"] as Vector3,
		m["truck_stop_pos"] as Vector3,
		String(m["fallback_caller"]),
		String(m["fallback_message"])
	)

	# Apply live weather, snow wind, and BLACK_ICE traction
	_apply_mission_modifiers(m)

	var p_pos := _get_actor_pos()
	initial_route_dist = maxf(60.0, p_pos.distance_to(active_victim_pos))

	_update_badge_ui()
	_refresh_board_preview()
	if _board_open:
		toggle_dispatch_board(false)

	var mod_txt := ", ".join(m["modifiers"]) if (m["modifiers"] as Array).size() > 0 else "Clear warm-up"
	_show_alert("DISPATCHED  ·  W%d LVL %d  ·  %s  (%s)" % [
		int(m["wave"]), int(m["difficulty_level"]), String(m["title"]).to_upper(), mod_txt
	], Color(0.76, 0.56, 1.0), 5.0)
	if has_node("/root/AudioManager"):
		var am := get_node("/root/AudioManager")
		am.play_sfx("sos_dispatch", -3.0, 1.0)
		var m_mods: Array = m.get("modifiers", [])
		if m_mods.has("BLIZZARD") or m_mods.has("NIGHT_SQUALL") or m_mods.has("AVALANCHE_AMBUSH"):
			am.play_music("disaster", 1.1)
		else:
			am.play_music("ingame", 1.1)
		am.set_wind_intensity(float(m.get("wind_strength", 1.0)) * 0.65)
	mission_changed.emit(m)
	print("[MissionManager] Dispatched %s | %s | mods=%s | fog=%.2fx | wind=%.2f | av=%.2f | t=%.0fs | reward=%s" % [
		String(m["mission_key"]), String(m["title"]), str(m["modifiers"]),
		float(m["fog_multiplier"]), float(m["wind_strength"]),
		float(m["avalanche_trigger_progress"]), time_remaining,
		MissionGenerator.format_inr(int(m["reward_amount"]))
	])
	return m


func warp_to_active_mission() -> void:
	if not mission_active:
		return
	# Park just outside the 14m approach circle looking straight at the 3D victim & SOS beacon
	var back_dir := active_truck_stop - active_victim_pos
	back_dir.y = 0.0
	if back_dir.length_squared() < 0.1:
		back_dir = Vector3(-1.0, 0.0, 1.0)
	back_dir = back_dir.normalized()
	var target := _snap_to_terrain(active_victim_pos + back_dir * 16.0) + Vector3(0.0, 2.0, 0.0)
	var actor := _get_active_actor()
	if actor:
		if actor is CharacterBody3D:
			(actor as CharacterBody3D).velocity = Vector3.ZERO
		elif actor is RigidBody3D:
			(actor as RigidBody3D).linear_velocity = Vector3.ZERO
			(actor as RigidBody3D).angular_velocity = Vector3.ZERO
		actor.global_position = target
		var look_dir := active_victim_pos - target
		look_dir.y = 0.0
		if look_dir.length_squared() > 0.1:
			actor.rotation = Vector3(0.0, atan2(-look_dir.x, -look_dir.z), 0.0)
	_show_alert("WARPED TO %s — %s" % [active_victim_sector.to_upper(), active_victim_title.to_upper()], Color(0.32, 0.88, 1.0), 3.0)


func skip_to_wave_2_demo() -> void:
	progress["completed_missions"] = 10
	progress["mission_deck"] = []
	MissionGenerator.save_progress(progress)
	_refresh_board_preview()
	dispatch_next_mission()


func reset_progress() -> void:
	progress = {"completed_missions": 0, "total_earnings": 0, "mission_deck": [], "last_mission_id": ""}
	MissionGenerator.save_progress(progress)
	_clear_mission_site()
	_clear_mission_modifiers()
	mission_active = false
	_update_badge_ui()
	_refresh_board_preview()
	_show_alert("MISSION PROGRESS RESET TO WAVE 1 / LVL 1", Color(0.95, 0.72, 0.28), 3.5)


func _activate_site(
	mid: String,
	title: String,
	sector: String,
	world_pos: Vector3,
	victim_pos: Vector3,
	truck_stop_pos: Vector3,
	caller: String,
	message: String
) -> void:
	_clear_mission_site()
	active_victim_id = mid
	active_victim_title = title
	active_victim_sector = sector

	# Snap world placement cleanly to real Godot terrain surface if collider exists
	var snapped_world := _snap_to_terrain(world_pos)
	var dy := snapped_world.y - world_pos.y
	active_victim_pos = victim_pos + Vector3(0.0, dy, 0.0)
	active_truck_stop = _snap_to_terrain(truck_stop_pos)

	# Load the real exported Blender 3D scenario GLB
	var glb_path := "res://assets/models/missions/%s.glb" % mid
	if ResourceLoader.exists(glb_path):
		var packed := load(glb_path) as PackedScene
		if packed:
			var inst := packed.instantiate() as Node3D
			inst.name = "Scenario_" + mid
			inst.position = snapped_world
			_scenario_root.add_child(inst)

	# Tall pulsing SOS Beacon Pillar + ground flare OmniLight so site reads through dense fog
	_beacon_root = Node3D.new()
	_beacon_root.name = "SOSBeacon"
	_beacon_root.position = active_victim_pos
	_scenario_root.add_child(_beacon_root)

	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.albedo_color = Color(1.0, 0.42, 0.14, 0.42)
	_beacon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.28
	cyl.bottom_radius = 0.95
	cyl.height = 120.0
	cyl.material = _beacon_mat
	beam.mesh = cyl
	beam.position = Vector3(0.0, 60.0, 0.0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon_root.add_child(beam)

	_beacon_light = OmniLight3D.new()
	_beacon_light.light_color = Color(1.0, 0.48, 0.18)
	_beacon_light.light_energy = 8.0
	_beacon_light.omni_range = 34.0
	_beacon_light.position = Vector3(0.0, 2.2, 0.0)
	_beacon_root.add_child(_beacon_light)

	_show_sos_toast(mid, caller, sector, message)


func _clear_mission_site() -> void:
	if _scenario_root:
		for ch in _scenario_root.get_children():
			ch.queue_free()
	_beacon_root = null
	_beacon_mat = null
	_beacon_light = null


func _apply_mission_modifiers(m: Dictionary) -> void:
	var mods: Array = m.get("modifiers", [])
	var fog_mult := float(m.get("fog_multiplier", 1.0))
	var wind := float(m.get("wind_strength", 1.0))
	var has_blizzard := mods.has("BLIZZARD")
	var has_squall := mods.has("NIGHT_SQUALL")
	var has_ice := mods.has("BLACK_ICE")

	if _day_night and _day_night.has_method("set_weather_modifiers"):
		_day_night.set_weather_modifiers(fog_mult, has_squall, has_blizzard)

	if _snow_fx:
		_snow_fx.amount = clampi(int(round(_base_snow_amount * (0.75 + wind * 0.95))), 120, 640)
		var pm := _snow_fx.process_material as ParticleProcessMaterial
		if pm:
			pm.initial_velocity_min = 3.5 + wind * 3.2
			pm.initial_velocity_max = 6.5 + wind * 5.2
			pm.direction = Vector3(0.18 * wind, -0.85, 0.08 * wind).normalized()

	if _atmosphere_fx and _atmosphere_fx.has_method("set_weather"):
		var glitch := 0.0
		if mods.has("THERMAL_GLITCH"):
			glitch = 0.55
		elif mods.has("RADIO_BLACKOUT"):
			glitch = 0.25
		_atmosphere_fx.set_weather(wind, has_blizzard, has_squall, glitch)

	if _foliage and _foliage.has_method("set_wind_strength"):
		_foliage.set_wind_strength(wind)

	if _car and "black_ice_enabled" in _car:
		_car.set("black_ice_enabled", has_ice)


func _clear_mission_modifiers() -> void:
	if _day_night and _day_night.has_method("clear_weather_modifiers"):
		_day_night.clear_weather_modifiers()
	if _atmosphere_fx and _atmosphere_fx.has_method("clear_weather"):
		_atmosphere_fx.clear_weather()
	if _foliage and _foliage.has_method("set_wind_strength"):
		_foliage.set_wind_strength(0.7)
	if _snow_fx and _atmosphere_fx == null:
		_snow_fx.amount = _base_snow_amount
		var pm := _snow_fx.process_material as ParticleProcessMaterial
		if pm:
			pm.initial_velocity_min = 4.0
			pm.initial_velocity_max = 7.5
			pm.direction = Vector3(0.15, -1.0, 0.05)
	if _car and "black_ice_enabled" in _car:
		_car.set("black_ice_enabled", false)
	if has_node("/root/AudioManager"):
		var am := get_node("/root/AudioManager")
		am.play_music("ingame", 1.2)
		am.set_wind_intensity(0.32)


func _snap_to_terrain(p: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	if space:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, p.y + 120.0, p.z), Vector3(p.x, p.y - 120.0, p.z))
		q.collision_mask = 1
		var hit := space.intersect_ray(q)
		if hit.has("position"):
			return hit["position"] as Vector3
	return p


func _get_active_actor() -> Node3D:
	if is_instance_valid(_car) and _car.get("entity") and _car.get("entity").is_active:
		return _car
	return _player


func _get_actor_pos() -> Vector3:
	var a := _get_active_actor()
	return a.global_position if is_instance_valid(a) else Vector3.ZERO


func _trigger_avalanche_ambush() -> void:
	avalanche_triggered = true
	var p := _get_actor_pos()
	var av_pos: Vector3 = active_mission.get("avalanche_pos", Vector3.ZERO) if bool(active_mission.get("has_avalanche_anchor", false)) else (p + Vector3(12.0, 8.0, -14.0))
	av_pos = _snap_to_terrain(av_pos) + Vector3(0.0, 3.0, 0.0)

	# Spawn burst of rolling snow boulders for dramatic feedback
	var snow_mat := StandardMaterial3D.new()
	snow_mat.albedo_color = Color(0.92, 0.96, 1.0)
	snow_mat.roughness = 0.85
	for i in range(10):
		var rb := RigidBody3D.new()
		rb.mass = 180.0
		var sm := SphereMesh.new()
		var r := randf_range(0.65, 1.45)
		sm.radius = r
		sm.height = r * 1.8
		sm.material = snow_mat
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		rb.add_child(mi)
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = r * 0.85
		cs.shape = sh
		rb.add_child(cs)
		rb.position = p + Vector3(randf_range(-10.0, 10.0), randf_range(6.0, 13.0), randf_range(-18.0, -6.0))
		rb.linear_velocity = Vector3(randf_range(-2.0, 2.0), -2.5, randf_range(3.5, 6.5))
		_avalanche_fx_root.add_child(rb)
		get_tree().create_timer(9.0).timeout.connect(func():
			if is_instance_valid(rb):
				rb.queue_free()
		)

	if _atmosphere_fx:
		_atmosphere_fx.trigger_avalanche_dust(p)
	if has_node("/root/AudioManager"):
		var am := get_node("/root/AudioManager")
		am.play_sfx("avalanche_rumble", -1.5, randf_range(0.94, 1.04))
		am.play_music("disaster", 0.7)
	_show_alert("AVALANCHE AMBUSH! WATCH FOR FALLING SNOW!", Color(1.0, 0.34, 0.22), 5.5)


func _complete_current_victim() -> void:
	if active_remaining.size() > 0:
		# DOUBLE_SIGNAL 2-Victim Chain Rescue!
		var next_v: Dictionary = active_remaining.pop_front()
		active_stage += 1
		_activate_site(
			String(next_v["id"]),
			String(next_v["title"]),
			String(next_v["clue_area"]),
			next_v["world_pos"] as Vector3,
			next_v["victim_pos"] as Vector3,
			next_v["truck_stop_pos"] as Vector3,
			String(next_v["caller"]),
			String(next_v["message"])
		)
		initial_route_dist = maxf(60.0, _get_actor_pos().distance_to(active_victim_pos))
		_update_badge_ui()
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").play_sfx("sos_dispatch", -3.0, 1.08)
		_show_alert("VICTIM 1 EXTRACTED! SECOND SOS AT %s (%s)!" % [
			String(next_v["clue_area"]).to_upper(), String(next_v["title"]).to_upper()
		], Color(1.0, 0.78, 0.24), 6.0)
		return

	# All victims extracted -> award INR payout & advance endless difficulty curve!
	var reward := int(active_mission.get("reward_amount", 15000))
	var completed := int(progress.get("completed_missions", 0)) + 1
	progress["completed_missions"] = completed
	progress["total_earnings"] = int(progress.get("total_earnings", 0)) + reward
	MissionGenerator.save_progress(progress)

	mission_active = false
	_clear_mission_site()
	_clear_mission_modifiers()
	_update_badge_ui()
	_refresh_board_preview()
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx("mission_complete", -2.5, 1.0)
	_show_alert("RESCUE COMPLETE! +%s  ·  [G] DISPATCH LVL %d" % [
		MissionGenerator.format_inr(reward), completed + 1
	], Color(0.32, 0.94, 0.56), 6.5)


func _process(delta: float) -> void:
	_elapsed += delta
	if _sos_toast_timer > 0.0:
		_sos_toast_timer -= delta
		if _sos_toast_timer <= 0.0 and _sos_toast:
			_sos_toast.visible = false
	if _alert_timer > 0.0:
		_alert_timer -= delta
		if _alert_timer <= 0.0 and _alert_banner:
			_alert_banner.visible = false

	if _beacon_mat and _beacon_light:
		var pulse := 0.55 + 0.45 * sin(_elapsed * 4.2)
		_beacon_mat.albedo_color.a = 0.24 + pulse * 0.26
		_beacon_light.light_energy = 5.0 + pulse * 6.5

	if not mission_active:
		return

	time_remaining -= delta
	if time_remaining <= 0.0:
		mission_active = false
		_clear_mission_site()
		_clear_mission_modifiers()
		_update_badge_ui()
		_refresh_board_preview()
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").play_sfx("mission_fail", -2.5, 1.0)
		_show_alert("MISSION TIMED OUT  ·  [G] RE-DISPATCH", Color(1.0, 0.34, 0.26), 5.5)
		return

	var pos := _get_actor_pos()
	var dist := pos.distance_to(active_victim_pos)

	# Avalanche ambush trigger at 45-65% route progress
	var trig := float(active_mission.get("avalanche_trigger_progress", -1.0))
	if not avalanche_triggered and trig > 0.0 and initial_route_dist > 1.0:
		var prog := clampf(1.0 - dist / initial_route_dist, 0.0, 1.0)
		if prog >= trig:
			_trigger_avalanche_ambush()

	# Victim extraction proximity (walk/drive right up to the victim & flare circle!)
	if dist < 5.5:
		_complete_current_victim()
		return

	# Live HUD updates
	var mins := int(time_remaining) / 60
	var secs := int(time_remaining) % 60
	if _badge_timer_lbl:
		_badge_timer_lbl.text = "%02d:%02d" % [mins, secs]
		_badge_timer_lbl.add_theme_color_override("font_color", Color(1.0, 0.35, 0.30) if time_remaining < 35.0 else Color(0.95, 0.96, 0.98))
	if _badge_dist_lbl:
		var mods: Array = active_mission.get("modifiers", [])
		if mods.has("THERMAL_GLITCH") and sin(_elapsed * 7.5) > 0.82:
			_badge_dist_lbl.text = "SIGNAL GLITCH · %s" % active_victim_sector.to_upper()
		else:
			_badge_dist_lbl.text = "%.0fm · %s" % [dist, active_victim_sector.to_upper()]


# ------------------------------------------------------------------
# UI Construction (Sharp 0px Matte-Charcoal Rescue Agency Aesthetic)
# ------------------------------------------------------------------

func _make_box(bg: Color, border: Color, pad_x := 14, pad_y := 8, border_w := 1, radius := 16) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 12
	sb.anti_aliasing = true
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.34)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 12
	add_child(_hud_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root)

	# --- Top-Center Compact Endless Mission Badge ---
	_badge_panel = PanelContainer.new()
	_badge_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_badge_panel.offset_left = -255.0
	_badge_panel.offset_right = 255.0
	_badge_panel.offset_top = 14.0
	_badge_panel.offset_bottom = 94.0
	_badge_panel.add_theme_stylebox_override("panel", _make_box(Color(0.065, 0.08, 0.115, 0.84), Color(0.76, 0.56, 1.0, 0.42), 16, 10, 1, 16))
	root.add_child(_badge_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	_badge_panel.add_child(vb)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	vb.add_child(top_row)

	_badge_wave_lbl = Label.new()
	_badge_wave_lbl.add_theme_font_size_override("font_size", 10)
	_badge_wave_lbl.add_theme_color_override("font_color", Color(0.76, 0.56, 1.0))
	_badge_wave_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_badge_wave_lbl)

	_badge_reward_lbl = Label.new()
	_badge_reward_lbl.add_theme_font_size_override("font_size", 10)
	_badge_reward_lbl.add_theme_color_override("font_color", Color(0.42, 0.94, 0.58))
	top_row.add_child(_badge_reward_lbl)

	var mid_row := HBoxContainer.new()
	mid_row.add_theme_constant_override("separation", 10)
	vb.add_child(mid_row)

	_badge_title_lbl = Label.new()
	_badge_title_lbl.add_theme_font_size_override("font_size", 14)
	_badge_title_lbl.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99))
	_badge_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_row.add_child(_badge_title_lbl)

	_badge_dist_lbl = Label.new()
	_badge_dist_lbl.add_theme_font_size_override("font_size", 12)
	_badge_dist_lbl.add_theme_color_override("font_color", Color(0.38, 0.88, 1.0))
	mid_row.add_child(_badge_dist_lbl)

	_badge_timer_lbl = Label.new()
	_badge_timer_lbl.add_theme_font_size_override("font_size", 13)
	_badge_timer_lbl.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99))
	mid_row.add_child(_badge_timer_lbl)

	_badge_mods_row = HBoxContainer.new()
	_badge_mods_row.add_theme_constant_override("separation", 6)
	vb.add_child(_badge_mods_row)

	# --- Alert Banner ---
	_alert_banner = PanelContainer.new()
	_alert_banner.visible = false
	_alert_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_banner.offset_left = -280.0
	_alert_banner.offset_right = 280.0
	_alert_banner.offset_top = 104.0
	_alert_banner.offset_bottom = 140.0
	_alert_banner.add_theme_stylebox_override("panel", _make_box(Color(0.07, 0.085, 0.12, 0.90), Color(0.76, 0.56, 1.0), 18, 7, 1, 999))
	root.add_child(_alert_banner)
	_alert_lbl = Label.new()
	_alert_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_lbl.add_theme_font_size_override("font_size", 12)
	_alert_lbl.add_theme_color_override("font_color", Color(0.98, 0.98, 1.0))
	_alert_banner.add_child(_alert_lbl)

	# --- Bottom-Left SOS Preview Toast (with real Blender render!) ---
	_sos_toast = PanelContainer.new()
	_sos_toast.visible = false
	_sos_toast.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_sos_toast.offset_left = 196.0
	_sos_toast.offset_right = 560.0
	_sos_toast.offset_top = -184.0
	_sos_toast.offset_bottom = -78.0
	_sos_toast.add_theme_stylebox_override("panel", _make_box(Color(0.065, 0.08, 0.115, 0.90), Color(1.0, 0.54, 0.24, 0.72), 12, 10, 1, 16))
	root.add_child(_sos_toast)

	var shb := HBoxContainer.new()
	shb.add_theme_constant_override("separation", 10)
	_sos_toast.add_child(shb)

	_sos_img = TextureRect.new()
	_sos_img.custom_minimum_size = Vector2(138, 84)
	_sos_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sos_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	shb.add_child(_sos_img)

	var svb := VBoxContainer.new()
	svb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svb.add_theme_constant_override("separation", 3)
	shb.add_child(svb)

	_sos_caller_lbl = Label.new()
	_sos_caller_lbl.add_theme_font_size_override("font_size", 11)
	_sos_caller_lbl.add_theme_color_override("font_color", Color(1.0, 0.62, 0.28))
	svb.add_child(_sos_caller_lbl)

	_sos_msg_lbl = Label.new()
	_sos_msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sos_msg_lbl.add_theme_font_size_override("font_size", 11)
	_sos_msg_lbl.add_theme_color_override("font_color", Color(0.92, 0.94, 0.97))
	svb.add_child(_sos_msg_lbl)

	# --- Mission Dispatch Board Modal ([U]) ---
	_board_panel = PanelContainer.new()
	_board_panel.visible = false
	_board_panel.set_anchors_preset(Control.PRESET_CENTER)
	_board_panel.offset_left = -310.0
	_board_panel.offset_right = 310.0
	_board_panel.offset_top = -235.0
	_board_panel.offset_bottom = 235.0
	_board_panel.add_theme_stylebox_override("panel", _make_box(Color(0.07, 0.08, 0.11, 0.95), Color(0.76, 0.56, 1.0, 0.55), 20, 18, 1, 20))
	root.add_child(_board_panel)

	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 10)
	_board_panel.add_child(bvb)

	var bh := HBoxContainer.new()
	bvb.add_child(bh)
	var bhead := Label.new()
	bhead.text = "RESCUE AGENCY  ·  DISPATCH COMMAND"
	bhead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bhead.add_theme_font_size_override("font_size", 13)
	bhead.add_theme_color_override("font_color", Color(0.76, 0.56, 1.0))
	bh.add_child(bhead)
	var close_btn := Button.new()
	close_btn.text = "CLOSE [U]"
	RescueUITheme.style_rounded_button(close_btn, false, RescueUITheme.ACCENT_PRIMARY, 11)
	close_btn.pressed.connect(func(): toggle_dispatch_board(false))
	bh.add_child(close_btn)

	_board_img = TextureRect.new()
	_board_img.custom_minimum_size = Vector2(580, 210)
	_board_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_board_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bvb.add_child(_board_img)

	_board_meta_lbl = Label.new()
	_board_meta_lbl.add_theme_font_size_override("font_size", 11)
	_board_meta_lbl.add_theme_color_override("font_color", Color(0.76, 0.56, 1.0))
	bvb.add_child(_board_meta_lbl)

	_board_title_lbl = Label.new()
	_board_title_lbl.add_theme_font_size_override("font_size", 18)
	_board_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.98, 1.0))
	bvb.add_child(_board_title_lbl)

	_board_desc_lbl = Label.new()
	_board_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_board_desc_lbl.add_theme_font_size_override("font_size", 12)
	_board_desc_lbl.add_theme_color_override("font_color", Color(0.84, 0.86, 0.90))
	bvb.add_child(_board_desc_lbl)

	_board_mods_row = HBoxContainer.new()
	_board_mods_row.add_theme_constant_override("separation", 6)
	bvb.add_child(_board_mods_row)

	_board_stats_lbl = Label.new()
	_board_stats_lbl.add_theme_font_size_override("font_size", 11)
	_board_stats_lbl.add_theme_color_override("font_color", Color(0.62, 0.86, 0.96))
	bvb.add_child(_board_stats_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	bvb.add_child(btn_row)

	_board_dispatch_btn = Button.new()
	_board_dispatch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_dispatch_btn.custom_minimum_size = Vector2(0, 38)
	RescueUITheme.style_rounded_button(_board_dispatch_btn, true, RescueUITheme.ACCENT_PRIMARY, 12)
	_board_dispatch_btn.pressed.connect(func(): dispatch_next_mission())
	btn_row.add_child(_board_dispatch_btn)

	var warp_btn := Button.new()
	warp_btn.text = "Warp to SOS [J]"
	warp_btn.custom_minimum_size = Vector2(130, 38)
	RescueUITheme.style_rounded_button(warp_btn, false, RescueUITheme.ACCENT_CYAN, 11)
	warp_btn.pressed.connect(func():
		warp_to_active_mission()
		toggle_dispatch_board(false)
	)
	btn_row.add_child(warp_btn)

	var demo_btn := Button.new()
	demo_btn.text = "Wave 2 Demo (LVL 11)"
	demo_btn.custom_minimum_size = Vector2(160, 38)
	RescueUITheme.style_rounded_button(demo_btn, false, RescueUITheme.ACCENT_AMBER, 11)
	demo_btn.pressed.connect(func(): skip_to_wave_2_demo())
	btn_row.add_child(demo_btn)

	var rst_btn := Button.new()
	rst_btn.text = "Reset"
	rst_btn.custom_minimum_size = Vector2(72, 38)
	RescueUITheme.style_rounded_button(rst_btn, false, Color(1.0, 0.42, 0.36), 11)
	rst_btn.pressed.connect(func(): reset_progress())
	btn_row.add_child(rst_btn)

	_update_badge_ui()


func _add_chip(parent: HBoxContainer, text: String, col: Color) -> void:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _make_box(Color(col.r * 0.22, col.g * 0.22, col.b * 0.22, 0.90), col, 9, 3, 1, 999))
	var lbl := Label.new()
	lbl.text = text.replace("_", " ")
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", col)
	pc.add_child(lbl)
	parent.add_child(pc)


func _clear_row(row: HBoxContainer) -> void:
	if row == null:
		return
	for ch in row.get_children():
		ch.queue_free()


func _load_preview(mid: String, dusk := true) -> Texture2D:
	var suffix := "dusk" if dusk else "day"
	var path := "res://assets/missions/previews/%s_%s.png" % [mid, suffix]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _update_badge_ui() -> void:
	if _badge_wave_lbl == null:
		return
	_clear_row(_badge_mods_row)
	if not mission_active:
		var completed := int(progress.get("completed_missions", 0))
		var next_lvl := completed + 1
		var next_wave := int(floor(float(completed) / 10.0)) + 1
		_badge_wave_lbl.text = "WAVE %d  ·  READY  ·  LVL %d  ·  EARNED %s" % [
			next_wave, next_lvl, MissionGenerator.format_inr(int(progress.get("total_earnings", 0)))
		]
		_badge_reward_lbl.text = "[G] DISPATCH  ·  [U] BOARD"
		_badge_title_lbl.text = "No Active Distress Signal"
		_badge_dist_lbl.text = ""
		_badge_timer_lbl.text = ""
		return

	var w := int(active_mission["wave"])
	var s := int(active_mission["step_in_wave"])
	var lvl := int(active_mission["difficulty_level"])
	var stage_txt := " · VICTIM %d/%d" % [active_stage, total_victims_this_mission] if total_victims_this_mission > 1 else ""
	_badge_wave_lbl.text = "WAVE %d  ·  MISSION %d / 10  ·  LVL %d%s" % [w, s, lvl, stage_txt]
	_badge_reward_lbl.text = MissionGenerator.format_inr(int(active_mission["reward_amount"]))
	_badge_title_lbl.text = String(active_mission["title"])
	for code in (active_mission["modifiers"] as Array):
		var cs := String(code)
		_add_chip(_badge_mods_row, cs, MODIFIER_COLORS.get(cs, Color(0.85, 0.85, 0.9)))
	if (active_mission["modifiers"] as Array).is_empty():
		_add_chip(_badge_mods_row, "CLEAR WARM-UP", Color(0.55, 0.92, 0.68))


func _refresh_board_preview() -> void:
	if _board_title_lbl == null:
		return
	_clear_row(_board_mods_row)
	var completed := int(progress.get("completed_missions", 0))
	var next_lvl := completed + 1
	_board_dispatch_btn.text = "Dispatch Next Mission (LVL %d) [G]" % next_lvl

	if mission_active:
		var mid := active_victim_id
		_board_img.texture = _load_preview(mid, true)
		_board_meta_lbl.text = "ACTIVE  ·  WAVE %d  ·  MISSION %d / 10  ·  LVL %d  ·  %s" % [
			int(active_mission["wave"]), int(active_mission["step_in_wave"]), int(active_mission["difficulty_level"]), active_victim_sector.to_upper()
		]
		_board_title_lbl.text = String(active_mission["title"])
		_board_desc_lbl.text = String(active_mission["scenario"])
		_board_stats_lbl.text = "Fog %.2f×  |  Wind %.2f  |  Avalanche %d%%  |  Payout %s  |  Earned %s" % [
			float(active_mission["fog_multiplier"]), float(active_mission["wind_strength"]),
			int(round(float(active_mission["avalanche_chance"]) * 100.0)),
			MissionGenerator.format_inr(int(active_mission["reward_amount"])),
			MissionGenerator.format_inr(int(progress.get("total_earnings", 0)))
		]
		for code in (active_mission["modifiers"] as Array):
			var cs := String(code)
			_add_chip(_board_mods_row, cs, MODIFIER_COLORS.get(cs, Color(0.85, 0.85, 0.9)))
	else:
		_board_img.texture = _load_preview("M01", false)
		_board_meta_lbl.text = "STANDBY  ·  %d MISSIONS CLEARED  ·  NEXT: LVL %d" % [completed, next_lvl]
		_board_title_lbl.text = "Endless 10-Mission RNG Deck"
		_board_desc_lbl.text = "Press [G] to draw a random non-repeating rescue from the Fisher-Yates deck. Wave 2+ pairs Mission A × Mission B with stacking weather hazards, black ice, avalanches, and 2-victim chain rescues."
		_board_stats_lbl.text = "Total Earnings: %s  |  Keys: [G] Dispatch  [J] Warp to SOS  [U] Toggle Board" % MissionGenerator.format_inr(int(progress.get("total_earnings", 0)))


func _show_sos_toast(mid: String, caller: String, sector: String, msg: String) -> void:
	if _sos_toast == null:
		return
	_sos_img.texture = _load_preview(mid, true)
	_sos_caller_lbl.text = "SOS · %s (%s)" % [caller.to_upper(), sector.to_upper()]
	_sos_msg_lbl.text = msg
	_sos_toast.visible = true
	_sos_toast_timer = 11.0


func _show_alert(text: String, col: Color, dur := 4.5) -> void:
	if _alert_banner == null:
		return
	_alert_lbl.text = text
	_alert_banner.add_theme_stylebox_override("panel", _make_box(Color(0.065, 0.08, 0.115, 0.92), col, 18, 7, 1, 999))
	_alert_banner.visible = true
	_alert_timer = dur
