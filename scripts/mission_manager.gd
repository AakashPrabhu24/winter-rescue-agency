class_name MissionManager
extends Node3D

## Auto-escalating Avalanche Rescue & Agency Dispatch Desk controller.
## - NO manual [G] dispatch picker ([G] stays strictly for dropping items).
## - Starts an automatic event timer (16.0s after spawn) that tightens as difficulty escalates.
## - Physical HQ Dispatch Desk Computer rings (procedural AudioStreamGenerator tone + blinking HUD).
## - Opening Dispatch Desk shows call transcript, Accept Call (reveals coordinates + minimap pin +
##   recommended tools), Forward to Field Team, and solo-friendly Stand Up & Deploy button.
## - Multi-stage mountainside Avalanche Site (NO vertical sky beam, NO instant pickup):
##     Stage 1 (Spade):          Clearing Snow 0% -> 100%
##     Stage 2 (Pick/Sledge/Crowbar): Breaking Ice/Debris 0% -> 100%
##     Stage 3 (Victim [E]/[F]): Stabilize & Extract -> Return to HQ Helipad (-10, 36.8, -27)
##     Complete: Rich Mission Complete Debrief Card + INR payout + difficulty escalation.

signal mission_changed(mission: Dictionary)
signal mission_stage_changed(stage: int, progress: float)
signal mission_completed(mission: Dictionary, reward: int)

enum RescueStage {
	IDLE = 0,
	RINGING = 1,
	DIG_SNOW = 2,
	BREAK_ICE = 3,
	STABILIZE_VICTIM = 4,
	EXTRACTING = 5,
	BRIDGE_DEPLOY_IN_CAR = 6,
	BRIDGE_JUMPING = 7,
	BRIDGE_HELI_WINCH = 8,
}

const HQ_HELIPAD_POS: Vector3 = Vector3(12.5, 36.45, -70.0)
const FIRST_EVENT_DELAY_SEC: float = 16.0
const DUST_SHADER_PATH: String = "res://shaders/volumetric_dust.gdshader"

const MODIFIER_COLORS: Dictionary = {
	"BLIZZARD": Color(0.55, 0.80, 1.0),
	"AVALANCHE_AMBUSH": Color(1.0, 0.42, 0.28),
	"RADIO_BLACKOUT": Color(0.86, 0.56, 1.0),
	"THERMAL_GLITCH": Color(0.32, 0.96, 0.82),
	"NIGHT_SQUALL": Color(0.52, 0.58, 0.96),
	"BLACK_ICE": Color(0.62, 0.90, 1.0),
	"FREEZING_TIMER": Color(0.45, 0.72, 1.0),
	"DOUBLE_SIGNAL": Color(1.0, 0.76, 0.24),
}

# Public state
var progress: Dictionary = {}
var active_mission: Dictionary = {}
var active_victim_pos: Vector3 = Vector3.ZERO
var active_truck_stop: Vector3 = Vector3.ZERO
var active_victim_id: String = ""
var active_victim_title: String = ""
var active_victim_sector: String = ""
var active_victim_caller: String = ""
var active_remaining: Array[Dictionary] = []
var active_stage_idx: int = 1
var total_victims_this_mission: int = 1
var rescue_stage: int = RescueStage.IDLE
var time_remaining: float = 0.0
var mission_elapsed: float = 0.0
var mission_active: bool = false
var call_accepted: bool = false
var call_forwarded: bool = false
var victim_secured: bool = false
var carrying_victim: bool = false
var avalanche_triggered: bool = false
var active_event_type: String = "AVALANCHE_RESCUE"
var active_river_pos: Vector3 = Vector3(-226.0, 1.75, 218.5)
var bridge_jump_triggered: bool = false
var _bridge_jump_timer: float = 0.0
var _bridge_jump_duration: float = 2.1
var _bridge_npc_root: Node3D = null
var _bridge_npc_left_arm: MeshInstance3D = null
var _bridge_npc_right_arm: MeshInstance3D = null
var _bridge_ripple_ring: MeshInstance3D = null
var _bridge_life_ring: MeshInstance3D = null
var _bridge_jump_start: Vector3 = Vector3.ZERO
var _bridge_jump_end: Vector3 = Vector3.ZERO
var _bridge_splash_done: bool = false
var _bridge_car_warn_cooldown: float = 0.0
var _bridge_hud_timer: float = 0.0
var _carry_rig: Node3D = null
var _live_avalanche_root: Node3D = null
var _live_avalanche_timer: float = 0.0
var _live_avalanche_duration: float = 7.5
var _live_avalanche_blocks: Array[Dictionary] = []
var _live_avalanche_shake_cam: Camera3D = null
var _live_avalanche_shake_offset: Vector2 = Vector2.ZERO
var _live_avalanche_prev_fog: float = -1.0
var _live_avalanche_base_env: Environment = null
var _live_avalanche_flare_revealed: bool = false
var _avalanche_whiteout_rect: ColorRect = null
var initial_route_dist: float = 300.0

# Multi-stage digging/breaking progress (0.0 -> 1.0)
var snow_progress: float = 0.0
var ice_progress: float = 0.0
var snow_hits_required: int = 6
var ice_hits_required: int = 5

# Auto-escalating event timer
var next_event_timer: float = FIRST_EVENT_DELAY_SEC

# Physical HQ Dispatch Desk station
var dispatch_desk_pos: Vector3 = Vector3(17.0, 33.07, -73.55)
var _desk_root: Node3D = null
var _desk_screen_mat: StandardMaterial3D = null
var _desk_screen_label: Label3D = null
var _desk_beacon_mat: StandardMaterial3D = null
var _desk_beacon_light: OmniLight3D = null
var _desk_prompt_panel: PanelContainer = null
var _desk_prompt_lbl: Label = null
var _is_seated: bool = false
var _pre_seat_pos: Vector3 = Vector3.ZERO
var _pre_seat_rot: Vector3 = Vector3.ZERO
var _seat_pos: Vector3 = Vector3.ZERO
var _notified_slots: Array[int] = []
var _board_notify_btns: Array[Button] = []
var _board_notify_all_btn: Button = null
var _board_notify_status_lbl: Label = null

# Scene / environment references
var _player: Node3D = null
var _car: Node3D = null
var _day_night: DayNightSystem = null
var _snow_fx: GPUParticles3D = null
var _atmosphere_fx: Node = null
var _foliage: Node = null
var _base_snow_amount: int = 160
var _scenario_root: Node3D = null
var _avalanche_site_root: Node3D = null
var _avalanche_fx_root: Node3D = null
var _flare_light: OmniLight3D = null

# Debris mound visual nodes (shrink/hide progressively)
var _snow_mound_parts: Array[MeshInstance3D] = []
var _snow_base_scales: Array[Vector3] = []
var _snow_base_positions: Array[Vector3] = []
var _ice_block_parts: Array[MeshInstance3D] = []
var _ice_base_scales: Array[Vector3] = []
var _victim_figure: Node3D = null

# Procedural Dispatch Desk ringtone audio
var _ring_player: AudioStreamPlayer = null
var _ring_playback: AudioStreamGeneratorPlayback = null
var _ring_cooldown: float = 0.0
var _ring_phase: float = 0.0
var _ring_tone_timer: float = 0.0

# HUD & Modals
var _hud_layer: CanvasLayer = null
var _badge_panel: PanelContainer = null
var _badge_wave_lbl: Label = null
var _badge_title_lbl: Label = null
var _badge_mods_row: HBoxContainer = null
var _badge_timer_lbl: Label = null
var _badge_dist_lbl: Label = null
var _badge_reward_lbl: Label = null

var _stage_panel: PanelContainer = null
var _stage_title_lbl: Label = null
var _stage_bar: ProgressBar = null
var _stage_hint_lbl: Label = null

var _alert_banner: PanelContainer = null
var _alert_lbl: Label = null
var _alert_timer: float = 0.0
var _alert_blink_active: bool = false

var _sos_toast: PanelContainer = null
var _sos_img: TextureRect = null
var _sos_caller_lbl: Label = null
var _sos_msg_lbl: Label = null
var _sos_toast_timer: float = 0.0

# Dispatch Desk Computer modal
var _board_panel: PanelContainer = null
var _board_img: TextureRect = null
var _board_meta_lbl: Label = null
var _board_title_lbl: Label = null
var _board_desc_lbl: Label = null
var _board_coords_lbl: Label = null
var _board_tools_lbl: Label = null
var _board_accept_btn: Button = null
var _board_forward_btn: Button = null
var _board_standup_btn: Button = null
var _board_open: bool = false

# Mission Complete Debrief Card modal
var _debrief_panel: PanelContainer = null
var _debrief_title_lbl: Label = null
var _debrief_body_lbl: Label = null
var _debrief_stats_lbl: Label = null
var _debrief_open: bool = false

var _elapsed: float = 0.0
@export var web_perf_mode: bool = false


func _is_web_perf() -> bool:
	return OS.has_feature("web") or web_perf_mode


func apply_web_perf_mode(enabled: bool = true) -> void:
	web_perf_mode = enabled
	if _snow_fx and _base_snow_amount > 0:
		var mult: float = 0.5 if _is_web_perf() else 1.0
		_snow_fx.amount = maxi(1, int(round(float(_base_snow_amount) * mult)))


func _is_multiplayer_active() -> bool:
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	return gs != null and bool(gs.get("multiplayer_active"))


func _is_multiplayer_host() -> bool:
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	return gs != null and bool(gs.get("is_host"))


func _get_local_player_id() -> String:
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	return String(gs.get("player_id")) if gs != null else ""


func _get_network_manager() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/NetworkManager")


func _serialize_variant(v: Variant) -> Variant:
	if v is Vector3:
		var v3: Vector3 = v as Vector3
		return [v3.x, v3.y, v3.z]
	if v is Vector2:
		var v2: Vector2 = v as Vector2
		return [v2.x, v2.y]
	if v is Dictionary:
		var out_d: Dictionary = {}
		var d: Dictionary = v as Dictionary
		for k in d.keys():
			out_d[k] = _serialize_variant(d[k])
		return out_d
	if v is Array:
		var out_a: Array = []
		var a: Array = v as Array
		for item in a:
			out_a.append(_serialize_variant(item))
		return out_a
	return v


func _serialize_mission_dict(d: Dictionary) -> Dictionary:
	return _serialize_variant(d) as Dictionary


func _deserialize_vec3(v: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if v is Vector3:
		return v as Vector3
	if v is Array and (v as Array).size() >= 3:
		var arr: Array = v as Array
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


func _deserialize_vec2(v: Variant, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if v is Vector2:
		return v as Vector2
	if v is Array and (v as Array).size() >= 2:
		var arr: Array = v as Array
		return Vector2(float(arr[0]), float(arr[1]))
	return fallback


func _deserialize_mission_dict(raw: Dictionary) -> Dictionary:
	var out: Dictionary = raw.duplicate(true)
	for k in ["world_pos", "victim_pos", "truck_stop_pos", "drone_pos", "avalanche_pos", "river_pos"]:
		if out.has(k):
			out[k] = _deserialize_vec3(out[k])
	if out.has("victim_coords"):
		out["victim_coords"] = _deserialize_vec2(out["victim_coords"])
	if out.has("remaining_victims") and out["remaining_victims"] is Array:
		var rv_out: Array[Dictionary] = []
		for item in (out["remaining_victims"] as Array):
			if item is Dictionary:
				rv_out.append(_deserialize_mission_dict(item as Dictionary))
		out["remaining_victims"] = rv_out
	return out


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

	_spawn_dispatch_desk()
	_setup_ring_audio()
	_build_hud()
	_refresh_board_preview()

	next_event_timer = FIRST_EVENT_DELAY_SEC
	print("[MissionManager] Ready — Auto-escalating Avalanche Loop (first call in %.1fs) | Desk=%s | Completed=%d | Earnings=%s" % [
		next_event_timer,
		str(dispatch_desk_pos),
		int(progress.get("completed_missions", 0)),
		MissionGenerator.format_inr(int(progress.get("total_earnings", 0))),
	])


func _is_receptionist() -> bool:
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	if gs == null:
		return false
	# Solo players are the entire response team, so let them answer dispatch calls
	# even though their field character uses the Rescuer role and spawn point.
	if not bool(gs.get("multiplayer_active")):
		return true
	return String(gs.get("player_role")).strip_edges().to_lower() == "receptionist"


func is_seated_at_desk() -> bool:
	return _is_seated and _board_open


func _can_see_incoming_call() -> bool:
	return _is_receptionist() and _board_open


func _is_mission_visible_on_hud() -> bool:
	if not mission_active:
		return false
	if rescue_stage == RescueStage.RINGING and not call_accepted:
		return _can_see_incoming_call()
	if call_accepted:
		return _is_receptionist() or call_forwarded
	return false


func can_open_dispatch_desk(p: Vector3) -> bool:
	return _is_receptionist() and is_near_dispatch_desk(p)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode
		if kc == KEY_F9:
			trigger_avalanche_event()
			get_viewport().set_input_as_handled()
		elif kc == KEY_F8:
			trigger_bridge_rescue_event()
			get_viewport().set_input_as_handled()
		elif kc == KEY_F and _board_open and _is_receptionist():
			if mission_active and not call_accepted:
				accept_incoming_call()
				get_viewport().set_input_as_handled()
			elif mission_active and call_accepted and not call_forwarded:
				forward_call_to_members([1, 2, 3], true)
				get_viewport().set_input_as_handled()
		elif kc == KEY_F and can_open_dispatch_desk(_get_actor_pos()) and not _board_open and not _debrief_open:
			open_dispatch_computer()
			get_viewport().set_input_as_handled()
		elif kc == KEY_U and (_board_open or can_open_dispatch_desk(_get_actor_pos())):
			toggle_dispatch_board()
			get_viewport().set_input_as_handled()
		elif kc == KEY_J and mission_active and call_accepted and (_is_receptionist() or call_forwarded):
			warp_to_active_mission()
			get_viewport().set_input_as_handled()
		elif kc == KEY_ESCAPE and (_board_open or _debrief_open):
			if _board_open:
				toggle_dispatch_board(false)
			if _debrief_open:
				_close_debrief()
			get_viewport().set_input_as_handled()


# ------------------------------------------------------------------
# Public API (Track 1 / Track 2 / Track 4 Integration)
# ------------------------------------------------------------------

func is_near_dispatch_desk(p: Vector3) -> bool:
	return p.distance_to(dispatch_desk_pos) <= 3.6


func open_dispatch_computer() -> void:
	toggle_dispatch_board(true)


func toggle_dispatch_board(force_state: Variant = null) -> void:
	if _board_panel == null:
		return
	var prev_open: bool = _board_open
	var next_open: bool = (not _board_open) if force_state == null else bool(force_state)
	# Only the Receptionist seated at the Dispatch Desk may open the computer.
	if next_open and not can_open_dispatch_desk(_get_actor_pos()):
		return
	_board_open = next_open
	_board_panel.visible = _board_open
	if _board_open:
		if _debrief_open:
			_debrief_open = false
			if _debrief_panel:
				_debrief_panel.visible = false
		_sit_at_desk_chair()
		_refresh_board_preview()
		_update_badge_ui()
		if mission_active and rescue_stage == RescueStage.RINGING and not call_accepted and _can_see_incoming_call():
			_alert_blink_active = true
			_show_sos_toast(
				active_victim_id,
				active_victim_caller,
				active_victim_sector,
				"INCOMING CALL — Press [F] or click 'Accept Call' to triangulate."
			)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		_stand_up_from_desk_chair()
		_alert_blink_active = false
		if _sos_toast:
			_sos_toast.visible = false
			_sos_toast_timer = 0.0
		if _alert_banner and rescue_stage == RescueStage.RINGING and not call_accepted:
			_alert_banner.visible = false
		_update_badge_ui()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if prev_open and _is_multiplayer_active():
			var nm: Node = _get_network_manager()
			if nm and nm.has_method("send_dispatch_event"):
				nm.call("send_dispatch_event", "stand_up", {"mission_key": String(active_mission.get("mission_key", ""))})


func _sit_at_desk_chair() -> void:
	if _is_seated or not is_instance_valid(_player):
		return
	_pre_seat_pos = _player.global_position
	_pre_seat_rot = _player.rotation
	_is_seated = true
	if _player is CharacterBody3D:
		(_player as CharacterBody3D).velocity = Vector3.ZERO
	_player.global_position = _seat_pos
	# Face the computer monitor on the dispatch desk
	var to_desk := dispatch_desk_pos - _seat_pos
	to_desk.y = 0.0
	if to_desk.length_squared() > 0.001:
		var yaw := atan2(-to_desk.x, -to_desk.z)
		_player.rotation = Vector3(0.0, yaw, 0.0)
	if _player.has_method("set_input_blocked"):
		_player.call("set_input_blocked", true)


func _stand_up_from_desk_chair() -> void:
	if not _is_seated:
		return
	_is_seated = false
	if is_instance_valid(_player):
		if _player.has_method("set_input_blocked"):
			_player.call("set_input_blocked", false)
		_player.global_position = _pre_seat_pos
		_player.rotation = _pre_seat_rot


func _accept_incoming_call_local() -> bool:
	if not mission_active:
		return false
	if call_accepted:
		return false
	call_accepted = true
	_alert_blink_active = false
	_ring_tone_timer = 0.0
	var audio_ev := get_node_or_null("/root/AudioManager")
	if audio_ev and audio_ev.has_method("play_music"):
		audio_ev.play_music("disaster", 1.1)
	active_event_type = String(active_mission.get("event_type", "AVALANCHE_RESCUE"))
	var is_bridge: bool = (active_event_type == "BRIDGE_RESCUE")
	if rescue_stage == RescueStage.RINGING:
		rescue_stage = RescueStage.BRIDGE_DEPLOY_IN_CAR if is_bridge else RescueStage.DIG_SNOW
	_activate_site(
		String(active_mission["primary_id"]),
		String(active_mission["title"]),
		String(active_mission["clue_area"]),
		_deserialize_vec3(active_mission.get("world_pos", Vector3.ZERO)),
		_deserialize_vec3(active_mission.get("victim_pos", Vector3.ZERO)),
		_deserialize_vec3(active_mission.get("truck_stop_pos", Vector3.ZERO)),
		String(active_mission["fallback_caller"]),
		String(active_mission.get("call_transcript", active_mission.get("fallback_message", "")))
	)
	_apply_mission_modifiers(active_mission)
	initial_route_dist = maxf(60.0, _get_actor_pos().distance_to(active_victim_pos))
	_update_badge_ui()
	_update_stage_hud()
	_refresh_board_preview()
	if _is_receptionist():
		if is_bridge:
			_show_alert("BRIDGE CALL ACCEPTED · ALL RESCUERS BOARD CAR -> NORTH HQ BRIDGE!", Color(1.0, 0.56, 0.18), 6.5)
		else:
			_show_alert("CALL ACCEPTED · %s (%.0f, %.0f) · LOAD SPADE & PICKAXE/SLEDGE/CROWBAR" % [
				active_victim_sector.to_upper(), active_victim_pos.x, active_victim_pos.z
			], Color(0.32, 0.94, 0.62), 6.0)
	mission_changed.emit(active_mission)
	mission_stage_changed.emit(rescue_stage, 0.0)
	return true


func accept_incoming_call() -> void:
	if not _is_receptionist():
		return
	if not _accept_incoming_call_local():
		return
	if _is_multiplayer_active():
		var nm: Node = _get_network_manager()
		if nm and nm.has_method("send_dispatch_event"):
			nm.call("send_dispatch_event", "accept_call", _serialize_mission_dict(active_mission))


func forward_call_to_field_team() -> void:
	forward_call_to_members([1, 2, 3], true)


func forward_call_to_members(slots: Array, notify_all: bool = false) -> void:
	if not _is_receptionist():
		return
	if not mission_active:
		return
	if not call_accepted:
		_accept_incoming_call_local()
	var sent_slots: Array[int] = []
	var target_pids: Array[String] = []
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	var lobby: Dictionary = (gs.get("lobby_players") as Dictionary) if (gs and gs.get("lobby_players") is Dictionary) else {}
	for sv in slots:
		var s_idx: int = int(sv)
		if s_idx < 1 or s_idx > 3:
			continue
		if not _notified_slots.has(s_idx):
			_notified_slots.append(s_idx)
		if not sent_slots.has(s_idx):
			sent_slots.append(s_idx)
		for pid_v in lobby.keys():
			var info: Dictionary = lobby[pid_v] as Dictionary
			if int(info.get("slot", -1)) == s_idx:
				target_pids.append(String(pid_v))
	if notify_all or _notified_slots.size() >= 3:
		call_forwarded = true
	else:
		call_forwarded = true
	_refresh_board_preview()
	var tools_str: String = _format_recommended_tools()
	var who_lbl: String = "ALL RESCUERS" if notify_all else ("RESCUER " + ", ".join(sent_slots.map(func(x): return str(x))))
	_show_alert("ALERT SENT TO %s · %s · TOOLS: %s" % [
		who_lbl, active_victim_sector.to_upper(), tools_str
	], Color(0.38, 0.86, 1.0), 5.5)
	if _is_multiplayer_active():
		var nm: Node = _get_network_manager()
		if nm and nm.has_method("send_dispatch_event"):
			var payload: Dictionary = _serialize_mission_dict(active_mission)
			payload["target_slots"] = sent_slots
			payload["target_player_ids"] = target_pids
			payload["notify_all"] = notify_all
			nm.call("send_dispatch_event", "forward_call", payload)


func dispatch_next_mission() -> Dictionary:
	var done_count: int = int(progress.get("completed_missions", 0))
	if done_count == 0:
		return trigger_avalanche_event()
	if done_count == 1:
		return trigger_bridge_rescue_event()
	# After the first 2 scripted events (Avalanche -> Bridge), pick randomly.
	if randf() < 0.5:
		return trigger_avalanche_event()
	return trigger_bridge_rescue_event()


func trigger_bridge_rescue_event() -> Dictionary:
	var m: Dictionary = MissionGenerator.generate_bridge_rescue_mission(progress)
	return _start_mission_dict(m)


func trigger_avalanche_event() -> Dictionary:
	var m: Dictionary = MissionGenerator.generate_avalanche_mission(progress)
	return _start_mission_dict(m)


func _start_mission_dict(m: Dictionary) -> Dictionary:
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_sfx("sos_dispatch", -2.0, randf_range(0.96, 1.04))
		if audio.has_method("play_music"):
			audio.play_music("disaster", 1.2)
	active_mission = m
	active_event_type = String(m.get("event_type", "AVALANCHE_RESCUE"))
	mission_active = true
	call_accepted = false
	call_forwarded = false
	_notified_slots.clear()
	victim_secured = false
	avalanche_triggered = false
	bridge_jump_triggered = false
	_bridge_jump_timer = 0.0
	_bridge_splash_done = false
	rescue_stage = RescueStage.RINGING
	active_stage_idx = 1
	snow_progress = 0.0
	ice_progress = 0.0
	snow_hits_required = maxi(1, int(m.get("snow_hits_required", 6)))
	ice_hits_required = maxi(1, int(m.get("ice_hits_required", 5)))
	mission_elapsed = 0.0

	active_remaining.clear()
	var rv_list: Array = m.get("remaining_victims", [])
	for rv in rv_list:
		active_remaining.append(rv)
	total_victims_this_mission = 1 + active_remaining.size()
	time_remaining = float(m.get("time_limit_sec", 220.0))

	active_victim_id = String(m["primary_id"])
	active_victim_title = String(m["title"])
	active_victim_sector = String(m["clue_area"])
	active_victim_caller = String(m["fallback_caller"])
	active_victim_pos = _deserialize_vec3(m.get("victim_pos", Vector3.ZERO))
	active_river_pos = _deserialize_vec3(m.get("river_pos", Vector3(-226.0, 1.75, 218.5)))
	if active_event_type != "BRIDGE_RESCUE":
		active_victim_pos = _snap_to_terrain(active_victim_pos)
	active_truck_stop = _snap_to_terrain(_deserialize_vec3(m.get("truck_stop_pos", Vector3.ZERO)))

	# Persist Fisher-Yates deck immediately
	progress["mission_deck"] = m["next_deck"]
	progress["last_mission_id"] = m["last_mission_id"]
	MissionGenerator.save_progress(progress)

	# Ring Dispatch Desk computer — only Receptionist seated at desk sees incoming call UI.
	_alert_blink_active = _can_see_incoming_call()
	_ring_cooldown = 0.05 if _is_receptionist() else 0.0
	if _can_see_incoming_call():
		var ev_lbl := "BRIDGE EMERGENCY" if active_event_type == "BRIDGE_RESCUE" else "AVALANCHE"
		_show_sos_toast(
			active_victim_id,
			active_victim_caller,
			active_victim_sector,
			"INCOMING %s CALL — Press [F] or click 'Accept Call'." % ev_lbl
		)
		_show_alert("INCOMING %s CALL · ANSWER AT DISPATCH DESK" % ev_lbl, Color(1.0, 0.38, 0.24), 10.0)
	_update_badge_ui()
	_refresh_board_preview()
	mission_changed.emit(m)
	mission_stage_changed.emit(rescue_stage, 0.0)
	print("[MissionManager] %s Event RINGING: %s | %s (%s) | payout=%s" % [
		active_event_type, String(m["mission_key"]), active_victim_title, active_victim_sector,
		MissionGenerator.format_inr(int(m["reward_amount"]))
	])
	if _is_multiplayer_active():
		var nm: Node = _get_network_manager()
		if nm and nm.has_method("send_dispatch_event"):
			nm.call("send_dispatch_event", "incoming_call", _serialize_mission_dict(m))
	return m


func apply_tool_hit(item_id: String, action: String, hit_pos: Vector3) -> Dictionary:
	var result: Dictionary = {
		"hit": false,
		"stage": rescue_stage,
		"progress": 0.0,
		"message": "",
		"completed_stage": false,
	}
	if not mission_active or not call_accepted:
		return result

	var actor_pos: Vector3 = _get_actor_pos()
	var dist_hit: float = hit_pos.distance_to(active_victim_pos)
	var dist_actor: float = actor_pos.distance_to(active_victim_pos)
	if dist_hit > 9.5 and dist_actor > 8.5:
		return result

	var id_l: String = item_id.to_lower()
	var act_l: String = action.to_lower()

	# Stage 1: Clearing Snow with Spade
	if rescue_stage == RescueStage.DIG_SNOW:
		if id_l == "spade" or act_l == "dig":
			var step: float = 1.0 / float(snow_hits_required)
			snow_progress = clampf(snow_progress + step, 0.0, 1.0)
			_update_debris_visuals()
			_spawn_impact_particles(hit_pos, Color(0.92, 0.96, 1.0, 0.85), 22, 1.8)
			result["hit"] = true
			result["progress"] = snow_progress
			if snow_progress >= 0.999:
				snow_progress = 1.0
				rescue_stage = RescueStage.BREAK_ICE
				result["completed_stage"] = true
				result["stage"] = rescue_stage
				result["message"] = "Snow cleared! Break pinned ice with Pickaxe, Sledge Hammer, or Crowbar!"
				_show_alert("SNOW CLEARED! USE PICKAXE / SLEDGE / CROWBAR ON ICE!", Color(0.42, 0.88, 1.0), 5.0)
			else:
				result["message"] = "Clearing Snow: %d%%" % int(round(snow_progress * 100.0))
			_update_stage_hud()
			mission_stage_changed.emit(rescue_stage, snow_progress)
			_broadcast_mission_state()
		else:
			result["message"] = "Equip Snow Spade to clear heavy avalanche snow!"
			_show_alert("USE SNOW SPADE [LMB] TO CLEAR SNOW FIRST", Color(1.0, 0.72, 0.28), 2.5)
		return result

	# Stage 2: Breaking Ice/Debris with Pickaxe, Sledge Hammer, or Crowbar
	if rescue_stage == RescueStage.BREAK_ICE:
		if id_l in ["pickaxe", "sledge_hammer", "crowbar"] or act_l in ["break", "smash", "pry"]:
			var mult: float = 1.25 if id_l == "sledge_hammer" else (1.1 if id_l == "pickaxe" else 1.0)
			var step: float = (1.0 / float(ice_hits_required)) * mult
			ice_progress = clampf(ice_progress + step, 0.0, 1.0)
			_update_debris_visuals()
			_spawn_impact_particles(hit_pos, Color(0.68, 0.88, 1.0, 0.92), 26, 2.4)
			result["hit"] = true
			result["progress"] = ice_progress
			if ice_progress >= 0.999:
				ice_progress = 1.0
				rescue_stage = RescueStage.STABILIZE_VICTIM
				result["completed_stage"] = true
				result["stage"] = rescue_stage
				result["message"] = "Ice broken! Approach victim and stabilize [E]/[F] for extraction!"
				_show_alert("ICE SHATTERED! STABILIZE %s [E]/[F]!" % active_victim_caller.to_upper(), Color(0.32, 0.96, 0.60), 5.5)
			else:
				result["message"] = "Breaking Ice/Debris: %d%%" % int(round(ice_progress * 100.0))
			_update_stage_hud()
			mission_stage_changed.emit(rescue_stage, ice_progress)
			_broadcast_mission_state()
		else:
			result["message"] = "Use Pickaxe, Sledge Hammer, or Crowbar to break ice debris!"
			_show_alert("USE PICKAXE / SLEDGE / CROWBAR ON ICE DEBRIS", Color(0.45, 0.86, 1.0), 2.5)
		return result

	return result


func try_interact_victim(player_pos: Vector3) -> Dictionary:
	if not mission_active or not call_accepted:
		return {"ok": false, "status": "no_mission", "message": ""}
	var dist: float = player_pos.distance_to(active_victim_pos)
	if dist > 4.8:
		return {"ok": false, "status": "too_far", "message": ""}

	if rescue_stage == RescueStage.DIG_SNOW:
		return {"ok": false, "status": "need_spade", "message": "Clear snow first with Snow Spade!"}
	if rescue_stage == RescueStage.BREAK_ICE:
		return {"ok": false, "status": "need_ice_tool", "message": "Break ice debris with Pickaxe, Sledge, or Crowbar!"}
	if rescue_stage == RescueStage.STABILIZE_VICTIM:
		victim_secured = true
		carrying_victim = true
		rescue_stage = RescueStage.EXTRACTING
		if _victim_figure:
			_victim_figure.visible = false
		_attach_princess_carry_rig()
		_update_stage_hud()
		_update_badge_ui()
		_show_alert("PICKED UP %s (PRINCESS CARRY)! BOARD HELICOPTER [E]/[F] -> FLY TO AGENCY HQ" % active_victim_caller.to_upper(), Color(0.32, 0.96, 0.58), 6.5)
		mission_stage_changed.emit(rescue_stage, 1.0)
		_broadcast_mission_state()
		return {
			"ok": true,
			"status": "secured",
			"message": "Carrying %s (princess carry) — board the Rescue Helicopter and fly to HQ Agency!" % active_victim_caller,
		}
	return {"ok": false, "status": "already_secured", "message": ""}


const SurvivorVisual := preload("res://scripts/survivor_visual.gd")

const SURVIVOR_MODELS: Array[String] = [
	"res://assets/models/characters/Casual Character.glb",
	"res://assets/models/characters/Hoodie Character.glb",
	"res://assets/models/characters/Worker.glb",
	"res://assets/models/characters/Farmer.glb",
	"res://assets/models/characters/Beach Character.glb",
	"res://assets/models/characters/Punk.glb",
]


func _get_survivor_model_path(id_hint: String = "") -> String:
	var key := id_hint if id_hint != "" else active_victim_id
	if active_event_type == "BRIDGE_RESCUE":
		return "res://assets/models/characters/Hoodie Character.glb"
	var idx := absi(key.hash()) % SURVIVOR_MODELS.size()
	return SURVIVOR_MODELS[idx]


func _spawn_uploaded_character_npc(model_path: String, want_height: float = 1.75, clip_hint: String = "Idle") -> Node3D:
	var path := model_path if ResourceLoader.exists(model_path) else "res://assets/models/characters/Casual Character.glb"
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return null
	# Measure combined AABB across meshes so every uploaded character stands exact 1.75m tall with feet at y=0
	var aabb := AABB()
	var first := true
	for mi_n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := mi_n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != inst:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var ma := xf * mi.get_aabb()
		aabb = ma if first else aabb.merge(ma)
		first = false
	if not first and aabb.size.y > 0.01:
		var sc := want_height / aabb.size.y
		inst.scale = Vector3(sc, sc, sc)
		inst.position.y -= aabb.position.y * sc
	# Play requested looping animation clip if available
	for ap_n in inst.find_children("*", "AnimationPlayer", true, false):
		var ap := ap_n as AnimationPlayer
		var chosen := ""
		for cname in ap.get_animation_list():
			if clip_hint.to_lower() in String(cname).to_lower():
				chosen = String(cname)
				break
		if chosen == "" and ap.get_animation_list().size() > 0:
			chosen = String(ap.get_animation_list()[0])
		if chosen != "":
			var anim := ap.get_animation(chosen)
			if anim:
				anim.loop_mode = Animation.LOOP_LINEAR
			ap.play(chosen, 0.2)
			break
	return inst


func _make_soft_smoke_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.38, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.92),
		Color(1.0, 1.0, 1.0, 0.56),
		Color(1.0, 1.0, 1.0, 0.18),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 64
	tex.height = 64
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	return tex


func _attach_princess_carry_rig() -> void:
	_clear_princess_carry_rig()
	if not is_instance_valid(_player):
		return
	var rig := Node3D.new()
	rig.name = "PrincessCarryVictim"
	rig.position = Vector3(0.0, 1.02, -0.58)
	rig.rotation_degrees = Vector3(0.0, 0.0, 86.0)

	var model := _spawn_uploaded_character_npc(_get_survivor_model_path(), 1.68, "Idle")
	if model:
		model.position.y -= 0.84
		rig.add_child(model)
	else:
		var torso := MeshInstance3D.new()
		var tm := CapsuleMesh.new()
		tm.radius = 0.22
		tm.height = 1.2
		torso.mesh = tm
		torso.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rig.add_child(torso)

	var parent_target: Node = _player
	var vp := _player.get_node_or_null("VisualPivot")
	if vp:
		parent_target = vp
	parent_target.add_child(rig)
	_carry_rig = rig


func _clear_princess_carry_rig() -> void:
	if is_instance_valid(_carry_rig):
		_carry_rig.queue_free()
	_carry_rig = null


func set_carrying_victim(enabled: bool) -> void:
	carrying_victim = enabled
	if enabled:
		_attach_princess_carry_rig()
	else:
		_clear_princess_carry_rig()
	_update_stage_hud()


func get_mission_state() -> Dictionary:
	return {
		"active": mission_active,
		"ringing": rescue_stage == RescueStage.RINGING,
		"call_accepted": call_accepted,
		"call_forwarded": call_forwarded,
		"victim_secured": victim_secured,
		"stage": rescue_stage,
		"stage_name": _get_stage_name(),
		"snow_progress": snow_progress,
		"ice_progress": ice_progress,
		"time_remaining": time_remaining,
		"title": active_victim_title,
		"sector": active_victim_sector,
		"caller": active_victim_caller,
		"objective_pos": get_active_objective_pos(),
		"helipad_pos": HQ_HELIPAD_POS,
		"completed_missions": int(progress.get("completed_missions", 0)),
		"total_earnings": int(progress.get("total_earnings", 0)),
		"next_event_timer": next_event_timer,
	}


func get_active_objective_pos() -> Vector3:
	if not mission_active:
		return Vector3.ZERO
	if victim_secured or rescue_stage == RescueStage.EXTRACTING:
		return HQ_HELIPAD_POS if (_is_receptionist() or call_forwarded) else Vector3.ZERO
	if call_accepted and (_is_receptionist() or call_forwarded):
		if rescue_stage == RescueStage.BRIDGE_HELI_WINCH or rescue_stage == RescueStage.BRIDGE_JUMPING:
			return active_river_pos
		return active_victim_pos
	if rescue_stage == RescueStage.RINGING and _can_see_incoming_call():
		return dispatch_desk_pos
	return Vector3.ZERO


func get_minimap_objective() -> Dictionary:
	if not mission_active:
		return {"active": false, "pos": Vector3.ZERO, "label": "", "color": Color.WHITE, "stage": "IDLE"}
	if rescue_stage == RescueStage.RINGING and not call_accepted:
		if not _can_see_incoming_call():
			return {"active": false, "pos": Vector3.ZERO, "label": "", "color": Color.WHITE, "stage": "IDLE"}
		return {
			"active": true,
			"pos": dispatch_desk_pos,
			"label": "HQ DESK [F]",
			"color": Color(1.0, 0.42, 0.24),
			"stage": "RINGING",
		}
	if not (_is_receptionist() or call_forwarded):
		return {"active": false, "pos": Vector3.ZERO, "label": "", "color": Color.WHITE, "stage": "IDLE"}
	if victim_secured or rescue_stage == RescueStage.EXTRACTING:
		return {
			"active": true,
			"pos": HQ_HELIPAD_POS,
			"label": "HQ HELIPAD",
			"color": Color(0.32, 0.96, 0.62),
			"stage": "EXTRACTING",
		}
	if rescue_stage == RescueStage.BRIDGE_DEPLOY_IN_CAR:
		return {
			"active": true,
			"pos": active_victim_pos,
			"label": "NORTH HQ BRIDGE (CAR)",
			"color": Color(1.0, 0.42, 0.16),
			"stage": "BRIDGE_DEPLOY_IN_CAR",
		}
	if rescue_stage == RescueStage.BRIDGE_JUMPING or rescue_stage == RescueStage.BRIDGE_HELI_WINCH:
		return {
			"active": true,
			"pos": active_river_pos,
			"label": "RIVER SURVIVOR (HELI ROPE)",
			"color": Color(0.24, 0.86, 1.0),
			"stage": _get_stage_name(),
		}
	return {
		"active": true,
		"pos": active_victim_pos,
		"label": active_victim_sector.to_upper(),
		"color": Color(1.0, 0.62, 0.18),
		"stage": _get_stage_name(),
	}


func get_active_stage_hud() -> Dictionary:
	if not mission_active or not call_accepted or not (_is_receptionist() or call_forwarded):
		return {"visible": false, "title": "", "progress": 0.0, "hint": ""}
	match rescue_stage:
		RescueStage.DIG_SNOW:
			return {"visible": true, "title": "Dig Out Survivor (Snow)", "progress": snow_progress, "hint": "Equip Snow Spade [1-2] · [LMB] to dig"}
		RescueStage.BREAK_ICE:
			return {"visible": true, "title": "Break Ice/Debris", "progress": ice_progress, "hint": "Equip Pickaxe / Sledge / Crowbar [1-2] · [LMB]"}
		RescueStage.STABILIZE_VICTIM:
			return {"visible": true, "title": "Survivor Uncovered", "progress": 1.0, "hint": "Pick up %s (Princess Carry) [E]/[F]" % active_victim_caller}
		RescueStage.BRIDGE_DEPLOY_IN_CAR:
			var cc: Dictionary = _count_rescuers_in_car()
			var in_car: int = int(cc["in_car"])
			var req: int = int(cc["required"])
			var dist_b: float = _get_actor_pos().distance_to(active_victim_pos)
			return {
				"visible": true,
				"title": "Drive to North HQ Bridge (%d/%d in Car)" % [in_car, req],
				"progress": clampf(float(in_car) / float(maxi(1, req)), 0.0, 1.0),
				"hint": ("ALL RESCUERS IN CAR · Drive to bridge (%.0fm)!" % dist_b) if in_car >= req else "All rescuers (except Receptionist) must board Rescue Car [E]!",
			}
		RescueStage.BRIDGE_JUMPING:
			return {"visible": true, "title": "%s Jumped Into River!" % active_victim_caller, "progress": 0.5, "hint": "Get the Rescue Helicopter and deploy winch rope [R]!"}
		RescueStage.BRIDGE_HELI_WINCH:
			return _get_bridge_winch_hud()
		RescueStage.EXTRACTING:
			return {"visible": true, "title": "Fly %s to Agency HQ" % active_victim_caller, "progress": 1.0, "hint": ("Carrying (Princess Carry) · Board Helicopter [E]/[F]" if carrying_victim else "Fly Helicopter to HQ Agency Helipad (12.5, 36.5, -70)")}
	return {"visible": false, "title": "", "progress": 0.0, "hint": ""}


func warp_to_active_mission() -> void:
	if not mission_active or not call_accepted:
		return
	var back_dir: Vector3 = active_truck_stop - active_victim_pos
	back_dir.y = 0.0
	if back_dir.length_squared() < 0.1:
		back_dir = Vector3(-1.0, 0.0, 1.0)
	back_dir = back_dir.normalized()
	var target: Vector3 = _snap_to_terrain(active_victim_pos + back_dir * 8.0) + Vector3(0.0, 2.0, 0.0)
	var actor: Node3D = _get_active_actor()
	if actor:
		if actor is CharacterBody3D:
			(actor as CharacterBody3D).velocity = Vector3.ZERO
		elif actor is RigidBody3D:
			(actor as RigidBody3D).linear_velocity = Vector3.ZERO
			(actor as RigidBody3D).angular_velocity = Vector3.ZERO
		actor.global_position = target
		var look_dir: Vector3 = active_victim_pos - target
		look_dir.y = 0.0
		if look_dir.length_squared() > 0.1:
			actor.rotation = Vector3(0.0, atan2(-look_dir.x, -look_dir.z), 0.0)
	_show_alert("WARPED TO %s — %s" % [active_victim_sector.to_upper(), active_victim_title.to_upper()], Color(0.32, 0.88, 1.0), 3.0)


func reset_progress() -> void:
	progress = {"completed_missions": 0, "total_earnings": 0, "mission_deck": [], "last_mission_id": ""}
	MissionGenerator.save_progress(progress)
	_clear_mission_site()
	_clear_mission_modifiers()
	mission_active = false
	call_accepted = false
	call_forwarded = false
	victim_secured = false
	rescue_stage = RescueStage.IDLE
	_alert_blink_active = false
	next_event_timer = FIRST_EVENT_DELAY_SEC
	_update_badge_ui()
	_update_stage_hud()
	_refresh_board_preview()
	_show_alert("MISSION PROGRESS RESET · NEXT CALL IN %.0fs" % next_event_timer, Color(0.95, 0.72, 0.28), 3.5)


# ------------------------------------------------------------------
# Physical HQ Dispatch Desk Computer
# ------------------------------------------------------------------

func _spawn_dispatch_desk() -> void:
	# Attach interactive dispatch trigger & flashing beacon directly to HQ v3's 2nd-floor Office Pack desk!
	# ZERO standalone primitive brown outdoor desk!
	var rb := get_parent().get_node_or_null("ReplacedBuildings")
	var anchor_pos := Vector3(24.6, 32.65, -65.0)
	if rb and rb.has_method("get_hq_anchor"):
		anchor_pos = rb.call("get_hq_anchor", "Anchor_DispatchDesk", anchor_pos)
	dispatch_desk_pos = anchor_pos
	_seat_pos = anchor_pos + Vector3(0.0, 0.1, 1.35)
	if rb and rb.has_method("get_hq_anchor"):
		var chair_a: Vector3 = rb.call("get_hq_anchor", "Anchor_DispatchSeat", Vector3.ZERO)
		if chair_a != Vector3.ZERO:
			_seat_pos = chair_a
		else:
			var rec_a: Vector3 = rb.call("get_hq_anchor", "Anchor_ReceptionistSpawn", Vector3.ZERO)
			if rec_a != Vector3.ZERO and rec_a.distance_to(anchor_pos) < 4.5:
				_seat_pos = rec_a

	_desk_root = Node3D.new()
	_desk_root.name = "HQDispatchDesk"
	_desk_root.position = dispatch_desk_pos
	add_child(_desk_root)

	_desk_screen_mat = StandardMaterial3D.new()
	_desk_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_desk_screen_mat.albedo_color = Color(0.12, 0.42, 0.62)

	# Apply live status glow ONLY to the two actual Dual Monitor screen panels
	# (group860618825 = right screen, group1691283673 = left screen — never hinges/mounts!)
	# and align the diegetic Label3D flush on the front glass of the right monitor facing the chair.
	var hq_root_n: Node3D = rb.call("get_hq_root") as Node3D if (rb and rb.has_method("get_hq_root")) else null
	var desk_node: Node3D = null
	if hq_root_n:
		desk_node = hq_root_n.find_child("OP_74_Standing Desk", true, false) as Node3D
		if desk_node == null:
			desk_node = hq_root_n.find_child("OP_74_Standing_Desk", true, false) as Node3D

	var desk_to_seat: Vector3 = _seat_pos - dispatch_desk_pos
	desk_to_seat.y = 0.0
	if desk_to_seat.length_squared() < 0.01:
		desk_to_seat = Vector3(1.0, 0.0, 0.0)
	desk_to_seat = desk_to_seat.normalized()

	var right_mi: MeshInstance3D = null
	var left_mi: MeshInstance3D = null
	if desk_node:
		for ch in desk_node.find_children("*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if mi.mesh == null:
				continue
			var mnm: String = String(mi.name).to_lower()
			var is_right_scr: bool = "group860618825" in mnm
			var is_left_scr: bool = "group1691283673" in mnm
			if not is_right_scr and not is_left_scr:
				continue
			for si in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(si)
				if mat is StandardMaterial3D and "mat22" in String(mat.resource_name).to_lower():
					mi.set_surface_override_material(si, _desk_screen_mat)
					if is_right_scr:
						right_mi = mi
					elif is_left_scr:
						left_mi = mi

	var target_mi: MeshInstance3D = right_mi if right_mi != null else left_mi
	var screen_pos: Vector3 = dispatch_desk_pos + Vector3(0.0, 1.61, 0.0) + desk_to_seat * 0.14
	var screen_normal: Vector3 = desk_to_seat
	if target_mi != null:
		# Compute exact world-space AABB of the monitor mesh to derive its true glass plane
		var ab: AABB = target_mi.get_aabb()
		var corners: Array[Vector3] = []
		for ix in [0.0, 1.0]:
			for iy in [0.0, 1.0]:
				for iz in [0.0, 1.0]:
					corners.append(target_mi.global_transform * (ab.position + ab.size * Vector3(ix, iy, iz)))
		var w_center := Vector3.ZERO
		for cp in corners:
			w_center += cp
		w_center /= float(corners.size())

		# Approximate exact angled monitor normal (width runs from inner hinge -> outer bezel)
		var local_right: Vector3 = (target_mi.global_transform.basis.x).normalized()
		var flat_right := Vector3(local_right.x, 0.0, local_right.z)
		if flat_right.length_squared() > 0.01:
			var cand_n: Vector3 = flat_right.normalized().cross(Vector3.UP).normalized()
			if cand_n.dot(desk_to_seat) < 0.0:
				cand_n = -cand_n
			screen_normal = cand_n
		# Slight inward yaw matching the curved right-monitor bezel angle toward the chair
		var bezel_bias := Vector3(screen_normal.x * 0.96 - screen_normal.z * 0.28, 0.0, screen_normal.x * 0.28 + screen_normal.z * 0.96).normalized()
		if bezel_bias.dot(desk_to_seat) > screen_normal.dot(desk_to_seat):
			screen_normal = bezel_bias

		# Find exact front-most depth along screen_normal so text never clips into curved glass
		var max_proj: float = -INF
		for cp in corners:
			max_proj = maxf(max_proj, (cp - w_center).dot(screen_normal))
		screen_pos = w_center + screen_normal * (max_proj + 0.016)

	# Dark high-contrast backing glass panel directly behind text (zero clipping, crisp readability)
	var plate := MeshInstance3D.new()
	var plate_m := QuadMesh.new()
	plate_m.size = Vector2(0.46, 0.26)
	var plate_mat := StandardMaterial3D.new()
	plate_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plate_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plate_mat.albedo_color = Color(0.04, 0.07, 0.12, 0.88)
	plate_m.material = plate_mat
	plate.mesh = plate_m
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plate.top_level = true
	_desk_root.add_child(plate)
	plate.global_position = screen_pos
	plate.look_at(screen_pos - screen_normal, Vector3.UP)

	_desk_screen_label = Label3D.new()
	_desk_screen_label.pixel_size = 0.00125
	_desk_screen_label.font_size = 36
	_desk_screen_label.outline_size = 4
	_desk_screen_label.line_spacing = 4.0
	_desk_screen_label.double_sided = false
	_desk_screen_label.shaded = false
	_desk_screen_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_desk_screen_label.text = "DISPATCH STANDBY\n[F] Sit at Desk"
	_desk_screen_label.modulate = Color(0.96, 0.99, 1.0)
	_desk_screen_label.top_level = true
	_desk_root.add_child(_desk_screen_label)
	_desk_screen_label.global_position = screen_pos + screen_normal * 0.008
	# Label3D renders readable on its +Z face -> look opposite screen_normal so +Z faces the chair!
	_desk_screen_label.look_at(_desk_screen_label.global_position - screen_normal, Vector3.UP)

	_desk_beacon_mat = StandardMaterial3D.new()
	_desk_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_desk_beacon_mat.albedo_color = Color(0.35, 0.12, 0.10)

	# Compact tabletop emergency call ring dome on the desk corner (clear of keyboard & monitors)
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.065
	sm.height = 0.11
	sm.material = _desk_beacon_mat
	dome.mesh = sm
	dome.top_level = true
	dome.position = dispatch_desk_pos + desk_to_seat * 0.22 + Vector3(0.0, 0.80, 0.0) + desk_to_seat.cross(Vector3.UP).normalized() * -0.52
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_desk_root.add_child(dome)

	_desk_beacon_light = OmniLight3D.new()
	_desk_beacon_light.position = Vector3(0.0, 1.25, 0.55)
	_desk_beacon_light.light_color = Color(1.0, 0.28, 0.16)
	_desk_beacon_light.light_energy = 0.0
	_desk_beacon_light.omni_range = 7.5
	_desk_beacon_light.shadow_enabled = false
	_desk_root.add_child(_desk_beacon_light)


func _add_desk_box(parent: StaticBody3D, pos: Vector3, size: Vector3, mat: Material, with_col: bool) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	if with_col:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.position = pos
		parent.add_child(cs)


func _setup_ring_audio() -> void:
	_ring_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.35
	_ring_player.stream = gen
	_ring_player.volume_db = -10.0
	add_child(_ring_player)


func _update_ring_audio(delta: float) -> void:
	if rescue_stage != RescueStage.RINGING or not mission_active or not _is_receptionist():
		if _ring_player and _ring_player.playing:
			_ring_player.stop()
		_ring_playback = null
		return

	if not _ring_player.playing:
		_ring_player.play()
		_ring_playback = _ring_player.get_stream_playback() as AudioStreamGeneratorPlayback

	_ring_cooldown -= delta
	if _ring_cooldown <= 0.0:
		_ring_tone_timer = 0.65
		_ring_cooldown = 2.6

	if _ring_playback == null:
		return

	var sample_rate: float = 22050.0
	var frames_avail: int = _ring_playback.get_frames_available()
	if _ring_tone_timer > 0.0:
		_ring_tone_timer -= delta
		for _i in range(frames_avail):
			_ring_phase += 1.0 / sample_rate
			# Crisp dual-tone agency dispatch chime (660 Hz + 880 Hz pulsed)
			var env: float = 0.5 + 0.5 * sin(_ring_phase * TAU * 6.0)
			var s: float = (sin(_ring_phase * TAU * 660.0) + 0.6 * sin(_ring_phase * TAU * 880.0)) * 0.16 * env
			_ring_playback.push_frame(Vector2(s, s))
	else:
		for _i in range(frames_avail):
			_ring_playback.push_frame(Vector2.ZERO)


# ------------------------------------------------------------------
# Multi-Stage Mountainside Avalanche Site (NO Sky Beam!)
# ------------------------------------------------------------------

func _activate_site(
	mid: String,
	title: String,
	sector: String,
	world_pos: Vector3,
	victim_pos: Vector3,
	truck_stop_pos: Vector3,
	caller: String,
	_message: String
) -> void:
	_clear_mission_site()
	active_victim_id = mid
	active_victim_title = title
	active_victim_sector = sector
	active_victim_caller = caller

	if active_event_type == "BRIDGE_RESCUE":
		active_victim_pos = victim_pos
		active_truck_stop = _snap_to_terrain(truck_stop_pos)
		active_river_pos = _deserialize_vec3(active_mission.get("river_pos", Vector3(-226.0, 1.75, 218.5)))
		_spawn_bridge_rescue_site()
		return

	var snapped_world: Vector3 = _snap_to_terrain(world_pos)
	var dy: float = snapped_world.y - world_pos.y
	active_victim_pos = victim_pos + Vector3(0.0, dy, 0.0)
	active_truck_stop = _snap_to_terrain(truck_stop_pos)

	# Optional Blender scenario props
	var glb_path: String = "res://assets/models/missions/%s.glb" % mid
	if ResourceLoader.exists(glb_path):
		var packed: PackedScene = load(glb_path) as PackedScene
		if packed:
			var inst: Node3D = packed.instantiate() as Node3D
			inst.name = "Scenario_" + mid
			inst.position = snapped_world
			_scenario_root.add_child(inst)

	# Local low-lying ground flare light (NO tall vertical sky cylinder beam!)
	_flare_light = OmniLight3D.new()
	_flare_light.name = "GroundFlareLight"
	_flare_light.light_color = Color(1.0, 0.44, 0.18)
	_flare_light.light_energy = 5.5
	_flare_light.omni_range = 18.0
	_flare_light.position = active_victim_pos + Vector3(0.0, 1.4, 0.0)
	_scenario_root.add_child(_flare_light)

	_build_avalanche_debris_mound(active_victim_pos)
	_spawn_avalanche_plume(active_victim_pos + Vector3(0.0, 1.5, 0.0))


func _build_avalanche_debris_mound(site_pos: Vector3) -> void:
	_avalanche_site_root = Node3D.new()
	_avalanche_site_root.name = "AvalancheDebrisSite"
	_avalanche_site_root.position = site_pos
	_scenario_root.add_child(_avalanche_site_root)

	_snow_mound_parts.clear()
	_snow_base_scales.clear()
	_snow_base_positions.clear()
	_ice_block_parts.clear()
	_ice_base_scales.clear()

	# Trapped survivor using the real uploaded character model lying pinned beneath the avalanche snowdrift
	_victim_figure = Node3D.new()
	_victim_figure.name = "TrappedVictim"
	_victim_figure.position = Vector3(0.0, 0.12, 0.0)
	_avalanche_site_root.add_child(_victim_figure)

	var victim_model := _spawn_uploaded_character_npc(_get_survivor_model_path(), 1.72, "Idle")
	if victim_model:
		victim_model.rotation_degrees = Vector3(74.0, 22.0, 8.0)
		victim_model.position = Vector3(0.0, 0.24, -0.55)
		_victim_figure.add_child(victim_model)

	# Huge, grounded, multi-layered organic avalanche snowdrift bank (NO floating oval spheres!)
	var snow_mat := StandardMaterial3D.new()
	snow_mat.albedo_color = Color(0.91, 0.94, 0.99)
	snow_mat.roughness = 0.94
	var snow_shadow_mat := StandardMaterial3D.new()
	snow_shadow_mat.albedo_color = Color(0.80, 0.86, 0.94)
	snow_shadow_mat.roughness = 0.96

	var mound_specs: Array[Dictionary] = [
		# Wide deeply-grounded outer apron so zero gap ever shows beneath the snowdrift on sloped terrain
		{"pos": Vector3(0.0, -0.25, 0.0), "size": Vector3(11.4, 2.4, 10.2), "rot": Vector3(0, 12, 0), "segs": 10, "alt": true},
		{"pos": Vector3(-3.2, -0.20, 1.8), "size": Vector3(6.8, 2.1, 5.8), "rot": Vector3(4, -22, 3), "segs": 9, "alt": true},
		{"pos": Vector3(3.4, -0.18, -1.6), "size": Vector3(7.0, 2.2, 6.2), "rot": Vector3(-3, 35, -4), "segs": 9, "alt": false},
		{"pos": Vector3(-2.6, -0.16, -2.9), "size": Vector3(6.2, 2.4, 5.6), "rot": Vector3(2, 54, 2), "segs": 9, "alt": false},
		{"pos": Vector3(2.8, -0.22, 2.7), "size": Vector3(6.4, 2.0, 5.8), "rot": Vector3(-2, -41, 3), "segs": 9, "alt": true},
		# Mid-height sculpted snow shelves
		{"pos": Vector3(-1.4, 0.35, 0.9), "size": Vector3(5.6, 2.6, 5.0), "rot": Vector3(6, 18, -5), "segs": 9, "alt": false},
		{"pos": Vector3(1.6, 0.42, -0.8), "size": Vector3(5.8, 2.8, 5.1), "rot": Vector3(-5, -28, 4), "segs": 9, "alt": false},
		{"pos": Vector3(0.2, 0.55, -1.9), "size": Vector3(5.2, 2.9, 4.4), "rot": Vector3(4, 62, -3), "segs": 8, "alt": true},
		{"pos": Vector3(-0.3, 0.28, 2.1), "size": Vector3(5.0, 2.2, 4.6), "rot": Vector3(-4, -14, 2), "segs": 8, "alt": false},
		# High central buried avalanche ridge directly covering the survivor
		{"pos": Vector3(0.0, 0.82, 0.0), "size": Vector3(4.8, 3.2, 4.4), "rot": Vector3(3, 10, -2), "segs": 9, "alt": false},
		{"pos": Vector3(-0.95, 0.98, -0.55), "size": Vector3(3.6, 2.7, 3.4), "rot": Vector3(-6, 38, 5), "segs": 8, "alt": false},
		{"pos": Vector3(0.95, 0.92, 0.45), "size": Vector3(3.7, 2.6, 3.3), "rot": Vector3(5, -31, -4), "segs": 8, "alt": true},
		# Chunky snow boulders along perimeter edge for realistic avalanche debris silhouette
		{"pos": Vector3(-4.4, 0.05, -0.3), "size": Vector3(2.4, 1.5, 2.2), "rot": Vector3(12, 24, -8), "segs": 7, "alt": false},
		{"pos": Vector3(4.6, 0.02, 0.9), "size": Vector3(2.6, 1.6, 2.3), "rot": Vector3(-10, -18, 9), "segs": 7, "alt": true},
		{"pos": Vector3(0.8, 0.08, 4.1), "size": Vector3(2.5, 1.4, 2.1), "rot": Vector3(8, 44, -6), "segs": 7, "alt": false},
		{"pos": Vector3(-1.3, 0.12, -4.2), "size": Vector3(2.8, 1.7, 2.4), "rot": Vector3(-8, -52, 7), "segs": 7, "alt": false},
	]
	for ms in mound_specs:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var sz: Vector3 = ms["size"] as Vector3
		var segs: int = int(ms["segs"])
		sm.radius = 0.5
		sm.height = 1.0
		sm.radial_segments = segs
		sm.rings = 4
		sm.material = snow_shadow_mat if bool(ms["alt"]) else snow_mat
		mi.mesh = sm
		mi.scale = sz
		mi.position = ms["pos"] as Vector3
		mi.rotation_degrees = ms["rot"] as Vector3
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_avalanche_site_root.add_child(mi)
		_snow_mound_parts.append(mi)
		_snow_base_scales.append(sz)
		_snow_base_positions.append(ms["pos"] as Vector3)

	# Solid ice slabs / debris blocks pinning victim (Stage 2: Pickaxe / Sledge / Crowbar)
	var ice_mat := StandardMaterial3D.new()
	ice_mat.albedo_color = Color(0.62, 0.84, 0.98, 0.92)
	ice_mat.roughness = 0.18
	ice_mat.metallic = 0.12
	ice_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var ice_specs: Array[Dictionary] = [
		{"pos": Vector3(-0.32, 0.58, -0.18), "size": Vector3(1.15, 0.78, 0.92), "rot": Vector3(12, 24, -8)},
		{"pos": Vector3(0.42, 0.52, 0.15), "size": Vector3(0.95, 0.72, 1.05), "rot": Vector3(-16, -18, 10)},
		{"pos": Vector3(0.05, 0.76, -0.48), "size": Vector3(1.25, 0.65, 0.80), "rot": Vector3(8, 42, -14)},
		{"pos": Vector3(-0.18, 0.44, 0.52), "size": Vector3(0.82, 0.55, 0.72), "rot": Vector3(18, -32, 6)},
	]
	for ispec in ice_specs:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = ispec["size"] as Vector3
		bm.material = ice_mat
		mi.mesh = bm
		mi.position = ispec["pos"] as Vector3
		mi.rotation_degrees = ispec["rot"] as Vector3
		_avalanche_site_root.add_child(mi)
		_ice_block_parts.append(mi)
		_ice_base_scales.append(Vector3.ONE)

	_update_debris_visuals()


func _update_debris_visuals() -> void:
	# Snow mound visibly shrinks and sinks as snow_progress goes 0 -> 1
	var snow_keep: float = clampf(1.0 - snow_progress, 0.0, 1.0)
	for i in range(_snow_mound_parts.size()):
		var mi: MeshInstance3D = _snow_mound_parts[i]
		if not is_instance_valid(mi):
			continue
		if snow_keep <= 0.02:
			mi.visible = false
		else:
			mi.visible = true
			var bsz: Vector3 = _snow_base_scales[i]
			var bpos: Vector3 = _snow_base_positions[i]
			mi.scale = Vector3(bsz.x * lerpf(0.45, 1.0, snow_keep), bsz.y * snow_keep, bsz.z * lerpf(0.45, 1.0, snow_keep))
			mi.position = Vector3(bpos.x, bpos.y * snow_keep, bpos.z)

	# Ice blocks shrink/disappear sequentially as ice_progress goes 0 -> 1
	var ice_count: int = _ice_block_parts.size()
	for i in range(ice_count):
		var mi: MeshInstance3D = _ice_block_parts[i]
		if not is_instance_valid(mi):
			continue
		var slice_start: float = float(i) / float(max(1, ice_count))
		var local_keep: float = clampf(1.0 - (ice_progress - slice_start) * float(ice_count), 0.0, 1.0)
		if local_keep <= 0.04:
			mi.visible = false
		else:
			mi.visible = true
			mi.scale = Vector3.ONE * local_keep


func _spawn_avalanche_plume(pos: Vector3) -> void:
	_spawn_impact_particles(pos, Color(0.92, 0.96, 1.0, 0.65), 48, 5.5)


func _build_avalanche_flare(site_pos: Vector3) -> void:
	if _scenario_root == null:
		return
	var flare_root := Node3D.new()
	flare_root.name = "VictimEmergencyFlare"
	flare_root.position = site_pos + Vector3(1.15, 0.0, 0.85)
	_scenario_root.add_child(flare_root)

	var stick := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.04
	sm.bottom_radius = 0.045
	sm.height = 0.48
	sm.radial_segments = 8
	var stick_mat := StandardMaterial3D.new()
	stick_mat.albedo_color = Color(0.78, 0.12, 0.08)
	stick_mat.roughness = 0.65
	sm.material = stick_mat
	stick.mesh = sm
	stick.position = Vector3(0.0, 0.24, 0.0)
	stick.rotation_degrees = Vector3(12.0, 0.0, -8.0)
	stick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare_root.add_child(stick)

	var tip := MeshInstance3D.new()
	var tm := SphereMesh.new()
	tm.radius = 0.10
	tm.height = 0.20
	tm.radial_segments = 8
	tm.rings = 4
	var tip_mat := StandardMaterial3D.new()
	tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tip_mat.albedo_color = Color(1.0, 0.34, 0.12)
	tm.material = tip_mat
	tip.mesh = tm
	tip.position = Vector3(0.03, 0.50, 0.05)
	tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare_root.add_child(tip)

	# Continuous rising red-orange distress smoke plume so the buried site is unmistakable once fog clears
	var smoke := GPUParticles3D.new()
	smoke.amount = 18 if _is_web_perf() else 42
	smoke.lifetime = 2.6
	smoke.position = Vector3(0.03, 0.54, 0.05)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.18, 1.0, 0.08).normalized()
	pm.spread = 22.0
	pm.initial_velocity_min = 1.8
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0.12, 0.45, 0.06)
	pm.scale_min = 0.55
	pm.scale_max = 1.85
	pm.color = Color(1.0, 0.30, 0.18, 0.62)
	smoke.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.95, 0.95)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.albedo_texture = _make_soft_smoke_texture()
	qm.albedo_color = Color(1.0, 0.34, 0.20, 0.52)
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	q.material = qm
	smoke.draw_pass_1 = q
	flare_root.add_child(smoke)


func _spawn_snowstorm_cloud(pos: Vector3, amount: int, wind_dir: Vector3, speed: float, size_m: float, lifetime_s: float) -> void:
	if _live_avalanche_root == null:
		return
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.32
	p.amount = maxi(12, amount)
	p.lifetime = lifetime_s
	p.position = pos
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(24.0, 12.0, 24.0)
	pm.direction = (wind_dir + Vector3(0.0, -0.32, 0.0)).normalized()
	pm.spread = 38.0
	pm.initial_velocity_min = speed * 0.6
	pm.initial_velocity_max = speed * 1.25
	pm.gravity = Vector3(0.0, -2.2, 0.0)
	pm.scale_min = 0.9
	pm.scale_max = 2.6
	pm.color = Color(0.94, 0.97, 1.0, 0.72)
	p.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(size_m, size_m)
	if ResourceLoader.exists(DUST_SHADER_PATH) and not _is_web_perf():
		var sm := ShaderMaterial.new()
		sm.shader = load(DUST_SHADER_PATH) as Shader
		sm.set_shader_parameter("dust_color", Color(0.92, 0.96, 1.0, 0.62))
		quad.material = sm
	else:
		var fb := StandardMaterial3D.new()
		fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb.albedo_texture = _make_soft_smoke_texture()
		fb.albedo_color = Color(0.94, 0.97, 1.0, 0.48)
		fb.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		fb.vertex_color_use_as_albedo = true
		quad.material = fb
	p.draw_pass_1 = quad
	_live_avalanche_root.add_child(p)
	p.emitting = true


func _trigger_live_avalanche_event() -> void:
	avalanche_triggered = true
	_clear_live_avalanche()
	_live_avalanche_timer = _live_avalanche_duration
	_live_avalanche_flare_revealed = false
	_live_avalanche_root = Node3D.new()
	_live_avalanche_root.name = "LiveAvalancheSnowstorm"
	add_child(_live_avalanche_root)

	# Hide buried site mound until the blinding avalanche snow/fog begins to clear
	if is_instance_valid(_avalanche_site_root):
		_avalanche_site_root.visible = false

	# Full-screen lightweight snow whiteout post-effect overlay (works smoothly on WebGL & Desktop!)
	if _hud_layer and _avalanche_whiteout_rect == null:
		_avalanche_whiteout_rect = ColorRect.new()
		_avalanche_whiteout_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_avalanche_whiteout_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_avalanche_whiteout_rect.color = Color(0.88, 0.93, 0.98, 0.0)
		_hud_layer.add_child(_avalanche_whiteout_rect)
		_hud_layer.move_child(_avalanche_whiteout_rect, 0)

	# Compute wind-sweep direction sweeping down from the surrounding mountains past the player
	var actor_p: Vector3 = _get_actor_pos()
	var wind_dir := (actor_p - active_victim_pos)
	wind_dir.y = 0.0
	if wind_dir.length_squared() < 0.1:
		wind_dir = Vector3(0.0, 0.0, 1.0)
	wind_dir = wind_dir.normalized()
	var right_vec := wind_dir.cross(Vector3.UP).normalized()

	# Multi-zone billowing snow & dust clouds across the main ridge, flanks, and sweeping past the player
	var is_w := _is_web_perf()
	_spawn_snowstorm_cloud(active_victim_pos - wind_dir * 28.0 + Vector3(0.0, 18.0, 0.0), 36 if is_w else 140, wind_dir, 22.0, 6.0, 4.2)
	_spawn_snowstorm_cloud(active_victim_pos + right_vec * 52.0 - wind_dir * 18.0 + Vector3(0.0, 26.0, 0.0), 28 if is_w else 100, wind_dir, 20.0, 7.2, 4.6)
	_spawn_snowstorm_cloud(active_victim_pos - right_vec * 52.0 - wind_dir * 18.0 + Vector3(0.0, 26.0, 0.0), 28 if is_w else 100, wind_dir, 20.0, 7.2, 4.6)
	_spawn_snowstorm_cloud(actor_p - wind_dir * 18.0 + Vector3(0.0, 8.0, 0.0), 32 if is_w else 120, wind_dir, 26.0, 3.8, 3.4)

	if _atmosphere_fx and _atmosphere_fx.has_method("trigger_avalanche_dust"):
		_atmosphere_fx.call("trigger_avalanche_dust", active_victim_pos + Vector3(0.0, 16.0, 0.0))
	var we := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we and we.environment:
		_live_avalanche_base_env = we.environment
		_live_avalanche_prev_fog = we.environment.fog_density
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_sfx("avalanche_rumble", -1.0, 0.92)
	_show_alert("AVALANCHE WHITEOUT! HOLD POSITION UNTIL THE SNOW & FOG SETTLE...", Color(0.76, 0.90, 1.0), 6.0)


func _update_live_avalanche(delta: float) -> void:
	if _live_avalanche_shake_cam and is_instance_valid(_live_avalanche_shake_cam):
		_live_avalanche_shake_cam.h_offset -= _live_avalanche_shake_offset.x
		_live_avalanche_shake_cam.v_offset -= _live_avalanche_shake_offset.y
	_live_avalanche_shake_offset = Vector2.ZERO
	_live_avalanche_shake_cam = null

	if _live_avalanche_timer <= 0.0:
		return
	_live_avalanche_timer = maxf(0.0, _live_avalanche_timer - delta)
	var t_norm: float = 1.0 - (_live_avalanche_timer / _live_avalanche_duration)

	# Smooth asymmetric surge curve: fast blinding whiteout rise, long gentle settle
	var env_pulse: float = pow(clampf(t_norm / 0.30, 0.0, 1.0), 1.4) if t_norm < 0.30 else pow(clampf((1.0 - t_norm) / 0.70, 0.0, 1.0), 1.6)
	if _live_avalanche_base_env and _live_avalanche_prev_fog >= 0.0:
		_live_avalanche_base_env.fog_density = _live_avalanche_prev_fog + env_pulse * 0.022
	if _avalanche_whiteout_rect:
		_avalanche_whiteout_rect.color = Color(0.88, 0.93, 0.98, env_pulse * 0.72)

	var cam := get_viewport().get_camera_3d()
	if cam and env_pulse > 0.06:
		var amp := env_pulse * 0.065
		var ox := sin(_elapsed * 31.0) * amp
		var oy := cos(_elapsed * 39.0) * amp * 0.75
		cam.h_offset += ox
		cam.v_offset += oy
		_live_avalanche_shake_offset = Vector2(ox, oy)
		_live_avalanche_shake_cam = cam

	# Reveal the snow-filled burial site + glowing activated flare once the snow fog begins clearing
	if not _live_avalanche_flare_revealed and t_norm >= 0.62:
		_live_avalanche_flare_revealed = true
		if is_instance_valid(_avalanche_site_root):
			_avalanche_site_root.visible = true
		_build_avalanche_flare(active_victim_pos)
		_show_alert("FOG CLEARING — FLARE SPOTTED! DIG OUT %s WITH SNOW SPADE -> PRINCESS CARRY -> HELI!" % active_victim_caller.to_upper(), Color(1.0, 0.48, 0.22), 7.0)

	if _live_avalanche_timer <= 0.0:
		_clear_live_avalanche()


func _clear_live_avalanche() -> void:
	if _live_avalanche_shake_cam and is_instance_valid(_live_avalanche_shake_cam):
		_live_avalanche_shake_cam.h_offset -= _live_avalanche_shake_offset.x
		_live_avalanche_shake_cam.v_offset -= _live_avalanche_shake_offset.y
	_live_avalanche_shake_offset = Vector2.ZERO
	_live_avalanche_shake_cam = null
	if _avalanche_whiteout_rect:
		_avalanche_whiteout_rect.color = Color(0.88, 0.93, 0.98, 0.0)
	if _live_avalanche_base_env and _live_avalanche_prev_fog >= 0.0:
		_live_avalanche_base_env.fog_density = _live_avalanche_prev_fog
	_live_avalanche_prev_fog = -1.0
	_live_avalanche_base_env = null
	_live_avalanche_blocks.clear()
	if is_instance_valid(_avalanche_site_root):
		_avalanche_site_root.visible = true
	if is_instance_valid(_live_avalanche_root):
		_live_avalanche_root.queue_free()
	_live_avalanche_root = null


func _spawn_impact_particles(pos: Vector3, tint: Color, amount: int, speed: float) -> void:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.88
	p.amount = maxi(1, int(round(float(amount) * (0.5 if _is_web_perf() else 1.0))))
	p.lifetime = 1.4
	p.position = pos

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 65.0
	pm.initial_velocity_min = speed * 0.45
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0.0, -4.5, 0.0)
	pm.scale_min = 0.55
	pm.scale_max = 1.65
	pm.color = tint
	p.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(1.2, 1.2)
	if ResourceLoader.exists(DUST_SHADER_PATH) and not _is_web_perf():
		var sm := ShaderMaterial.new()
		sm.shader = load(DUST_SHADER_PATH) as Shader
		sm.set_shader_parameter("dust_color", tint)
		quad.material = sm
	else:
		var fb := StandardMaterial3D.new()
		fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb.albedo_color = tint
		fb.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		quad.material = fb
	p.draw_pass_1 = quad

	_avalanche_fx_root.add_child(p)
	p.emitting = true
	get_tree().create_timer(2.4).timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.queue_free()
	)


func _clear_mission_site() -> void:
	_clear_princess_carry_rig()
	carrying_victim = false
	_clear_live_avalanche()
	_clear_bridge_rescue_site()
	if _scenario_root:
		for ch in _scenario_root.get_children():
			ch.queue_free()
	_avalanche_site_root = null
	_flare_light = null
	_victim_figure = null
	_snow_mound_parts.clear()
	_ice_block_parts.clear()


# ------------------------------------------------------------------
# Event 2: North HQ Bridge Jumper -> River Helicopter Winch Rescue
# ------------------------------------------------------------------

func _get_rescue_heli() -> Node3D:
	var p := get_parent()
	return p.get_node_or_null("RescueHeli") as Node3D if p else null


func _is_local_player_in_car() -> bool:
	return is_instance_valid(_car) and _car.get("entity") != null and bool(_car.get("entity").is_active)


func _count_rescuers_in_car() -> Dictionary:
	var local_in_car: bool = _is_local_player_in_car()
	if not _is_multiplayer_active():
		return {"in_car": 1 if local_in_car else 0, "required": 1, "local_in_car": local_in_car}
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	var lobby: Dictionary = (gs.get("lobby_players") as Dictionary) if (gs and gs.get("lobby_players") is Dictionary) else {}
	var my_pid: String = _get_local_player_id()
	var remote_map: Dictionary = {}
	var parent_world := get_parent()
	if parent_world and "_remote_players" in parent_world and parent_world.get("_remote_players") is Dictionary:
		remote_map = parent_world.get("_remote_players") as Dictionary
	var required: int = 0
	var in_car: int = 0
	for pid_v in lobby.keys():
		var pid: String = String(pid_v)
		var info: Dictionary = lobby[pid_v] as Dictionary
		var role_l: String = String(info.get("role", "rescuer")).strip_edges().to_lower()
		if role_l == "receptionist":
			continue
		required += 1
		if pid == my_pid:
			if local_in_car:
				in_car += 1
		elif remote_map.has(pid):
			var rp: Node = remote_map[pid] as Node
			if is_instance_valid(rp):
				var in_veh_name: String = ""
				if "_in_vehicle" in rp:
					in_veh_name = String(rp.get("_in_vehicle")).to_lower()
				elif "in_vehicle" in rp:
					var raw_v: Variant = rp.get("in_vehicle")
					if raw_v is String:
						in_veh_name = String(raw_v).to_lower()
					elif bool(raw_v) and "vehicle_type" in rp:
						in_veh_name = String(rp.get("vehicle_type")).to_lower()
				if in_veh_name != "" and "heli" not in in_veh_name:
					in_car += 1
	if required <= 0:
		required = 1
		in_car = 1 if local_in_car else 0
	return {"in_car": in_car, "required": required, "local_in_car": local_in_car}


func _get_bridge_winch_hud() -> Dictionary:
	var heli := _get_rescue_heli()
	var heli_active: bool = heli != null and heli.get("entity") != null and bool(heli.get("entity").is_active)
	if not heli_active:
		return {
			"visible": true,
			"title": "Rescue %s From River (Heli Needed)" % active_victim_caller,
			"progress": 0.25,
			"hint": "Board Rescue Helicopter [E] -> Fly to North HQ Bridge -> Deploy Winch Rope [R]!",
		}
	var rope_on: bool = bool(heli.get("rope_deployed"))
	var r_len: float = float(heli.get("rope_length"))
	var hook_p: Vector3 = heli.call("get_hook_world_position") as Vector3 if heli.has_method("get_hook_world_position") else heli.global_position
	var h_dist: float = Vector2(hook_p.x - active_river_pos.x, hook_p.z - active_river_pos.z).length()
	var v_dist: float = absf(hook_p.y - active_river_pos.y)
	var prox: float = clampf(1.0 - (maxf(h_dist, v_dist) / 28.0), 0.15, 0.99)
	if not rope_on:
		return {
			"visible": true,
			"title": "Hover Over River Survivor (%.0fm away)" % h_dist,
			"progress": prox * 0.65,
			"hint": "Press [R] to deploy Rescue Winch Rope! (Wheel or [X]/[Z] adjusts depth)",
		}
	return {
		"visible": true,
		"title": "Lower Hook to %s · Off: %.1fm · Depth: %.1fm" % [active_victim_caller, h_dist, v_dist],
		"progress": prox,
		"hint": "Rope %.1fm · Lower with [X]/Wheel ([S] crew) · Bring hook within 6m to snare!" % r_len,
	}


func _spawn_bridge_rescue_site() -> void:
	_clear_bridge_rescue_site()
	# Snap the NPC's feet directly onto the real BridgeDetail_Bridge_NorthHQ deck/railing surface!
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space:
		var q_deck := PhysicsRayQueryParameters3D.create(
			Vector3(active_victim_pos.x, active_victim_pos.y + 8.0, active_victim_pos.z - 2.0),
			Vector3(active_victim_pos.x, active_victim_pos.y - 8.0, active_victim_pos.z - 2.0)
		)
		q_deck.collision_mask = 1
		var hit_d: Dictionary = space.intersect_ray(q_deck)
		if hit_d.has("position"):
			active_victim_pos.y = (hit_d["position"] as Vector3).y

		# Anchor to the ACTUAL Water_LowerRiver surface height (water mesh has no collider, so
		# never raycast down to the riverbed — otherwise Sonia sinks beneath the river!).
		var world_n := get_parent().get_node_or_null("World")
		var river_mesh := world_n.find_child("Water_LowerRiver", true, false) as Node3D if world_n else null
		if river_mesh:
			active_river_pos.y = river_mesh.global_position.y
		else:
			active_river_pos.y = 1.75

	var root := Node3D.new()
	root.name = "BridgeJumperNPC"
	root.position = active_victim_pos
	_scenario_root.add_child(root)
	_bridge_npc_root = root
	_bridge_npc_left_arm = null
	_bridge_npc_right_arm = null

	var sonia_model := SurvivorVisual.create("Wave")
	if sonia_model:
		root.add_child(sonia_model)

	# Bridge warning ground flare
	_flare_light = OmniLight3D.new()
	_flare_light.name = "BridgeFlareLight"
	_flare_light.light_color = Color(1.0, 0.32, 0.12)
	_flare_light.light_energy = 5.0
	_flare_light.omni_range = 18.0
	_flare_light.shadow_enabled = false
	_flare_light.position = active_victim_pos + Vector3(0.0, 1.6, 5.2)
	_scenario_root.add_child(_flare_light)

	# Water ripple ring & orange rescue life ring (hidden until splashdown)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.05
	ring_mesh.outer_radius = 1.35
	ring_mesh.rings = 16
	ring_mesh.ring_segments = 8
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(0.88, 0.96, 1.0, 0.72)
	ring_mesh.material = ring_mat
	_bridge_ripple_ring = MeshInstance3D.new()
	_bridge_ripple_ring.mesh = ring_mesh
	_bridge_ripple_ring.position = active_river_pos + Vector3(0.0, 0.08, 0.0)
	_bridge_ripple_ring.visible = false
	_bridge_ripple_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scenario_root.add_child(_bridge_ripple_ring)

	var buoy_mesh := TorusMesh.new()
	buoy_mesh.inner_radius = 0.55
	buoy_mesh.outer_radius = 0.85
	buoy_mesh.rings = 14
	buoy_mesh.ring_segments = 8
	var buoy_mat := StandardMaterial3D.new()
	buoy_mat.albedo_color = Color(1.0, 0.32, 0.08)
	buoy_mat.emission_enabled = true
	buoy_mat.emission = Color(1.0, 0.25, 0.05)
	buoy_mat.emission_energy_multiplier = 0.55
	buoy_mesh.material = buoy_mat
	_bridge_life_ring = MeshInstance3D.new()
	_bridge_life_ring.mesh = buoy_mesh
	_bridge_life_ring.position = active_river_pos + Vector3(0.0, 0.14, 0.0)
	_bridge_life_ring.visible = false
	_bridge_life_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scenario_root.add_child(_bridge_life_ring)

	if bridge_jump_triggered or rescue_stage == RescueStage.BRIDGE_HELI_WINCH:
		_bridge_npc_root.position = active_river_pos
		if _bridge_ripple_ring:
			_bridge_ripple_ring.visible = true
		if _bridge_life_ring:
			_bridge_life_ring.visible = true


func _trigger_bridge_jump() -> void:
	bridge_jump_triggered = true
	_bridge_jump_timer = 0.0
	_bridge_splash_done = false
	_bridge_jump_start = _bridge_npc_root.position if is_instance_valid(_bridge_npc_root) else active_victim_pos
	_bridge_jump_end = Vector3(active_river_pos.x, active_river_pos.y - 0.55, active_river_pos.z)
	rescue_stage = RescueStage.BRIDGE_JUMPING
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_sfx("sos_dispatch", -2.0, 0.78)
	_show_alert("%s IS JUMPING OFF THE BRIDGE INTO THE RIVER! GET THE HELICOPTER + ROPE!" % active_victim_caller.to_upper(), Color(1.0, 0.28, 0.18), 7.5)
	_update_badge_ui()
	_update_stage_hud()
	mission_stage_changed.emit(rescue_stage, 0.0)
	_broadcast_mission_state()


func _update_bridge_rescue(delta: float, actor_pos: Vector3) -> void:
	if _bridge_car_warn_cooldown > 0.0:
		_bridge_car_warn_cooldown -= delta

	# Animate waving arms continuously while visible
	if is_instance_valid(_bridge_npc_left_arm) and is_instance_valid(_bridge_npc_right_arm):
		var wave_spd: float = 11.0 if rescue_stage == RescueStage.BRIDGE_HELI_WINCH else 6.5
		_bridge_npc_left_arm.rotation.z = deg_to_rad(130.0 + sin(_elapsed * wave_spd) * 32.0)
		_bridge_npc_right_arm.rotation.z = deg_to_rad(-130.0 - sin(_elapsed * wave_spd + 0.6) * 32.0)

	if rescue_stage == RescueStage.BRIDGE_DEPLOY_IN_CAR:
		var dist_bridge: float = actor_pos.distance_to(active_victim_pos)
		if is_instance_valid(_bridge_npc_root):
			_bridge_npc_root.position.y = active_victim_pos.y + sin(_elapsed * 3.2) * 0.02
		_bridge_hud_timer += delta
		if dist_bridge <= 58.0:
			var cc: Dictionary = _count_rescuers_in_car()
			if int(cc["in_car"]) >= int(cc["required"]):
				_trigger_bridge_jump()
				return
			elif _bridge_car_warn_cooldown <= 0.0:
				_bridge_car_warn_cooldown = 4.0
				_show_alert("ALL RESCUERS (%d/%d) MUST BE IN THE CAR TO TRIGGER BRIDGE RESPONSE!" % [int(cc["in_car"]), int(cc["required"])], Color(1.0, 0.68, 0.22), 3.8)
		if _bridge_hud_timer >= 0.12:
			_bridge_hud_timer = 0.0
			_update_stage_hud()
		return

	if rescue_stage == RescueStage.BRIDGE_JUMPING:
		_bridge_jump_timer += delta
		var u: float = clampf(_bridge_jump_timer / _bridge_jump_duration, 0.0, 1.0)
		if is_instance_valid(_bridge_npc_root):
			var p_now: Vector3 = _bridge_jump_start.lerp(_bridge_jump_end, u)
			p_now.y = lerpf(_bridge_jump_start.y, _bridge_jump_end.y, u * u) + maxf(0.0, (1.0 - u) * 2.2 * sin(u * PI))
			_bridge_npc_root.position = p_now
			_bridge_npc_root.rotation = Vector3(u * TAU * 0.85, sin(u * PI) * 0.35, sin(u * 9.0) * 0.25)
		if u >= 0.98 and not _bridge_splash_done:
			_bridge_splash_done = true
			if is_instance_valid(_bridge_npc_root):
				_bridge_npc_root.position = active_river_pos
				_bridge_npc_root.rotation = Vector3(deg_to_rad(-18.0), 0.0, 0.0)
			if _bridge_ripple_ring:
				_bridge_ripple_ring.visible = true
			if _bridge_life_ring:
				_bridge_life_ring.visible = true
			if _flare_light:
				_flare_light.position = active_river_pos + Vector3(0.0, 1.5, 0.0)
			_spawn_impact_particles(active_river_pos + Vector3(0.0, 0.4, 0.0), Color(0.84, 0.95, 1.0, 0.88), 38, 6.2)
			rescue_stage = RescueStage.BRIDGE_HELI_WINCH
			_show_alert("SPLASHDOWN! BOARD HELICOPTER -> DEPLOY WINCH ROPE [R] OVER THE RIVER!", Color(0.28, 0.88, 1.0), 7.5)
			_update_badge_ui()
			_update_stage_hud()
			mission_stage_changed.emit(rescue_stage, 0.0)
			_broadcast_mission_state()
		return

	if rescue_stage == RescueStage.BRIDGE_HELI_WINCH:
		# Keep Sonia floating chest-up on the river surface (legs submerged, torso/head/arms clearly above water!)
		var wave_bob: float = sin(_elapsed * 2.6) * 0.12
		var float_y: float = active_river_pos.y - 0.55 + wave_bob
		if is_instance_valid(_bridge_npc_root):
			_bridge_npc_root.position = Vector3(active_river_pos.x, float_y, active_river_pos.z)
			_bridge_npc_root.rotation = Vector3(sin(_elapsed * 2.0) * 0.08, _elapsed * 0.20, cos(_elapsed * 1.8) * 0.10)
		if is_instance_valid(_bridge_life_ring):
			_bridge_life_ring.position = Vector3(active_river_pos.x, active_river_pos.y + 0.08 + wave_bob * 0.5, active_river_pos.z)
		if is_instance_valid(_bridge_ripple_ring):
			var rp: float = fmod(_elapsed * 0.65, 1.0)
			_bridge_ripple_ring.position = Vector3(active_river_pos.x, active_river_pos.y + 0.04, active_river_pos.z)
			_bridge_ripple_ring.scale = Vector3.ONE * lerpf(0.7, 3.6, rp)

		# Accurate helicopter winch rope extraction check
		var heli := _get_rescue_heli()
		if heli and bool(heli.get("rope_deployed")) and not bool(heli.get("victim_attached")):
			var hook_pos: Vector3 = heli.call("get_hook_world_position") as Vector3 if heli.has_method("get_hook_world_position") else heli.global_position
			var h_dist: float = Vector2(hook_pos.x - active_river_pos.x, hook_pos.z - active_river_pos.z).length()
			var v_dist: float = absf(hook_pos.y - active_river_pos.y)
			if h_dist <= 6.2 and v_dist <= 7.5:
				if heli.has_method("attach_victim"):
					heli.call("attach_victim", active_victim_caller)
				if is_instance_valid(_bridge_npc_root):
					_bridge_npc_root.visible = false
				if is_instance_valid(_bridge_life_ring):
					_bridge_life_ring.visible = false
				if is_instance_valid(_bridge_ripple_ring):
					_bridge_ripple_ring.visible = false
				victim_secured = true
				rescue_stage = RescueStage.EXTRACTING
				_show_alert("%s HOOKED ON HELICOPTER ROPE! FLY TO AGENCY HQ HELIPAD!" % active_victim_caller.to_upper(), Color(0.32, 0.96, 0.58), 7.0)
				_update_badge_ui()
				_update_stage_hud()
				mission_stage_changed.emit(rescue_stage, 1.0)
				_broadcast_mission_state()
				return
		_bridge_hud_timer += delta
		if _bridge_hud_timer >= 0.12:
			_bridge_hud_timer = 0.0
			_update_stage_hud()


func _clear_bridge_rescue_site() -> void:
	if is_instance_valid(_bridge_npc_root):
		_bridge_npc_root.queue_free()
	if is_instance_valid(_bridge_ripple_ring):
		_bridge_ripple_ring.queue_free()
	if is_instance_valid(_bridge_life_ring):
		_bridge_life_ring.queue_free()
	_bridge_npc_root = null
	_bridge_npc_left_arm = null
	_bridge_npc_right_arm = null
	_bridge_ripple_ring = null
	_bridge_life_ring = null
	_bridge_jump_timer = 0.0
	_bridge_splash_done = false


func _apply_mission_modifiers(m: Dictionary) -> void:
	var mods: Array = m.get("modifiers", [])
	var fog_mult: float = float(m.get("fog_multiplier", 1.0))
	var wind: float = float(m.get("wind_strength", 1.0))
	var has_blizzard: bool = mods.has("BLIZZARD")
	var has_squall: bool = mods.has("NIGHT_SQUALL")
	var has_ice: bool = mods.has("BLACK_ICE")

	if _day_night and _day_night.has_method("set_weather_modifiers"):
		_day_night.set_weather_modifiers(fog_mult, has_squall, has_blizzard)

	if _snow_fx:
		var base_amt: int = clampi(int(round(_base_snow_amount * (0.75 + wind * 0.95))), 120, 640)
		_snow_fx.amount = maxi(1, int(round(float(base_amt) * (0.5 if _is_web_perf() else 1.0))))
		var pm: ParticleProcessMaterial = _snow_fx.process_material as ParticleProcessMaterial
		if pm:
			pm.initial_velocity_min = 3.5 + wind * 3.2
			pm.initial_velocity_max = 6.5 + wind * 5.2
			pm.direction = Vector3(0.18 * wind, -0.85, 0.08 * wind).normalized()

	if _atmosphere_fx and _atmosphere_fx.has_method("set_weather"):
		var glitch: float = 0.0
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
		var pm: ParticleProcessMaterial = _snow_fx.process_material as ParticleProcessMaterial
		if pm:
			pm.initial_velocity_min = 4.0
			pm.initial_velocity_max = 7.5
			pm.direction = Vector3(0.15, -1.0, 0.05)
	if _car and "black_ice_enabled" in _car:
		_car.set("black_ice_enabled", false)


func _snap_to_terrain(p: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, p.y + 120.0, p.z), Vector3(p.x, p.y - 120.0, p.z))
		q.collision_mask = 1
		var hit: Dictionary = space.intersect_ray(q)
		if hit.has("position"):
			return hit["position"] as Vector3
	return p


func _get_active_actor() -> Node3D:
	if is_instance_valid(_car) and _car.get("entity") and _car.get("entity").is_active:
		return _car
	return _player


func _get_actor_pos() -> Vector3:
	var a: Node3D = _get_active_actor()
	return a.global_position if is_instance_valid(a) else Vector3.ZERO


func _complete_current_victim() -> void:
	if not mission_active:
		return
	if active_remaining.size() > 0:
		var next_v: Dictionary = active_remaining.pop_front()
		active_stage_idx += 1
		victim_secured = false
		snow_progress = 0.0
		ice_progress = 0.0
		rescue_stage = RescueStage.DIG_SNOW
		_activate_site(
			String(next_v["id"]),
			String(next_v["title"]),
			String(next_v["clue_area"]),
			_deserialize_vec3(next_v.get("world_pos", Vector3.ZERO)),
			_deserialize_vec3(next_v.get("victim_pos", Vector3.ZERO)),
			_deserialize_vec3(next_v.get("truck_stop_pos", Vector3.ZERO)),
			String(next_v["caller"]),
			String(next_v["message"])
		)
		initial_route_dist = maxf(60.0, _get_actor_pos().distance_to(active_victim_pos))
		_update_badge_ui()
		_update_stage_hud()
		_show_alert("VICTIM 1 DELIVERED! SECOND AVALANCHE AT %s (%s)!" % [
			String(next_v["clue_area"]).to_upper(), String(next_v["title"]).to_upper()
		], Color(1.0, 0.78, 0.24), 6.0)
		mission_stage_changed.emit(rescue_stage, 0.0)
		_broadcast_mission_state({"next_victim": _serialize_mission_dict(next_v)})
		return

	var reward: int = int(active_mission.get("reward_amount", 15000))
	var completed: int = int(progress.get("completed_missions", 0)) + 1
	progress["completed_missions"] = completed
	progress["total_earnings"] = int(progress.get("total_earnings", 0)) + reward
	MissionGenerator.save_progress(progress)

	var finished_mission: Dictionary = active_mission.duplicate()
	var elapsed_final: float = mission_elapsed
	mission_active = false
	call_accepted = false
	call_forwarded = false
	victim_secured = false
	rescue_stage = RescueStage.IDLE
	_alert_blink_active = false
	next_event_timer = MissionGenerator.get_next_event_interval(completed)

	_clear_mission_site()
	_clear_mission_modifiers()
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_sfx("mission_complete", -1.0, 1.0)
		audio.play_music("ingame", 1.0)
	_update_badge_ui()
	_update_stage_hud()
	_refresh_board_preview()
	_open_debrief(finished_mission, reward, completed)
	mission_completed.emit(finished_mission, reward)

	if _is_multiplayer_active():
		var nm: Node = _get_network_manager()
		if nm and nm.has_method("send_mission_complete"):
			var team_players: Array = []
			var gs: Node = get_node_or_null("/root/GameState")
			if gs and gs.get("lobby_players") is Dictionary:
				for p_entry in (gs.get("lobby_players") as Dictionary).values():
					if p_entry is Dictionary:
						team_players.append({
							"player_id": String(p_entry.get("player_id", "")),
							"name": String(p_entry.get("name", "Responder")),
							"role": String(p_entry.get("role", "rescuer")),
						})
			nm.call("send_mission_complete", {
				"wave": int(finished_mission.get("wave", 1)),
				"mission_key": String(finished_mission.get("mission_key", "")),
				"title": String(finished_mission.get("title", "Avalanche Rescue")),
				"sector": String(finished_mission.get("clue_area", "Mountain Sector")),
				"elapsed_sec": elapsed_final,
				"reward": reward,
				"completed_missions": completed,
				"total_earnings": int(progress.get("total_earnings", 0)),
				"team_players": team_players,
			})


func _open_debrief(m: Dictionary, reward: int, completed_count: int) -> void:
	if _debrief_panel == null:
		return
	_debrief_open = true
	_debrief_title_lbl.text = "MISSION COMPLETE · %s" % String(m.get("title", "Avalanche Rescue")).to_upper()
	_debrief_body_lbl.text = "%s was safely extracted from %s and delivered to Rescue Agency HQ Helipad." % [
		String(m.get("fallback_caller", "Survivor")),
		String(m.get("clue_area", "Mountain Sector")),
	]
	var mins: int = int(mission_elapsed) / 60
	var secs: int = int(mission_elapsed) % 60
	_debrief_stats_lbl.text = "Time Taken: %02d:%02d  |  Payout: %s  |  Total Earnings: %s\nCompleted Rescues: %d  |  Next Auto-Call In: %.0fs (LVL %d)" % [
		mins, secs,
		MissionGenerator.format_inr(reward),
		MissionGenerator.format_inr(int(progress.get("total_earnings", 0))),
		completed_count,
		next_event_timer,
		completed_count + 1,
	]
	_debrief_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_debrief() -> void:
	_debrief_open = false
	if _debrief_panel:
		_debrief_panel.visible = false
	if not _board_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	_elapsed += delta
	if _sos_toast_timer > 0.0:
		_sos_toast_timer -= delta
		if _sos_toast_timer <= 0.0 and _sos_toast:
			_sos_toast.visible = false
	if _alert_timer > 0.0 and not _alert_blink_active:
		_alert_timer -= delta
		if _alert_timer <= 0.0 and _alert_banner:
			_alert_banner.visible = false

	# Animate HQ Dispatch Desk screen & beacon (only Receptionist sees ringing cue)
	_update_ring_audio(delta)
	if _desk_screen_mat and _desk_beacon_mat and _desk_beacon_light:
		if rescue_stage == RescueStage.RINGING and mission_active and _is_receptionist():
			var blink: bool = sin(_elapsed * 9.0) > 0.0
			_desk_screen_mat.albedo_color = Color(1.0, 0.28, 0.16) if blink else Color(0.95, 0.72, 0.18)
			_desk_beacon_mat.albedo_color = Color(1.0, 0.22, 0.12) if blink else Color(0.35, 0.08, 0.05)
			_desk_beacon_light.light_energy = 6.5 if blink else 0.8
			if _desk_screen_label:
				_desk_screen_label.text = "INCOMING CALL\n%s\n[F] SIT & ANSWER" % active_victim_sector.to_upper()
			if _alert_banner and _alert_blink_active and _can_see_incoming_call():
				_alert_banner.visible = true
				_alert_lbl.text = "INCOMING AVALANCHE CALL · ANSWER AT DISPATCH DESK"
				var bcol: Color = Color(1.0, 0.30, 0.18) if blink else Color(1.0, 0.72, 0.18)
				_alert_banner.add_theme_stylebox_override("panel", _make_box(Color(0.08, 0.06, 0.08, 0.94), bcol, 18, 7, 2, 999))
			elif _alert_banner and _alert_blink_active:
				_alert_banner.visible = false
		elif mission_active and call_accepted and (_is_receptionist() or call_forwarded):
			_desk_screen_mat.albedo_color = Color(0.24, 0.92, 0.56)
			_desk_beacon_mat.albedo_color = Color(0.20, 0.65, 0.40)
			_desk_beacon_light.light_energy = 1.2
			if _desk_screen_label:
				if _notified_slots.is_empty():
					_desk_screen_label.text = "CALL ACCEPTED\nSelect Rescuer 1/2/3\nor NOTIFY ALL"
				else:
					_desk_screen_label.text = "ALERT SENT\nRescuers: %s" % ", ".join(_notified_slots.map(func(x): return str(x)))
		else:
			_desk_screen_mat.albedo_color = Color(0.20, 0.72, 0.92)
			_desk_beacon_mat.albedo_color = Color(0.25, 0.10, 0.10)
			_desk_beacon_light.light_energy = 0.0
			if _desk_screen_label:
				_desk_screen_label.text = "DISPATCH STANDBY\n[F] Sit at Desk" if _is_receptionist() else "RECEPTIONIST ONLY\nDispatch Desk"
			if _alert_banner and rescue_stage == RescueStage.RINGING and not _can_see_incoming_call():
				_alert_banner.visible = false

	# Update floating nearby-desk interaction prompt
	if _desk_prompt_panel and _desk_prompt_lbl:
		var near_desk := is_near_dispatch_desk(_get_actor_pos()) and not _board_open and not _debrief_open
		_desk_prompt_panel.visible = near_desk
		if near_desk:
			if _is_receptionist():
				if mission_active and rescue_stage == RescueStage.RINGING and not call_accepted:
					_desk_prompt_lbl.text = "[F] Sit on Chair & Answer Incoming Call"
				else:
					_desk_prompt_lbl.text = "[F] Sit at Receptionist Dispatch Desk"
			else:
				_desk_prompt_lbl.text = "Receptionist Only — Dispatch Desk"

	if _flare_light:
		var pulse: float = 0.65 + 0.35 * sin(_elapsed * 4.5)
		_flare_light.light_energy = 4.2 + pulse * 3.0

	# Auto-escalating event timer when idle (host-authoritative in multiplayer)
	if not mission_active:
		if not _is_multiplayer_active() or _is_multiplayer_host():
			next_event_timer -= delta
			if next_event_timer <= 0.0:
				dispatch_next_mission()
		return

	mission_elapsed += delta
	time_remaining -= delta
	if time_remaining <= 0.0:
		if _is_multiplayer_active() and not _is_multiplayer_host():
			time_remaining = 0.0
		else:
			var audio := get_node_or_null("/root/AudioManager")
			if audio:
				audio.play_sfx("mission_fail", -1.0, 1.0)
				audio.play_music("ingame", 1.0)
			mission_active = false
			call_accepted = false
			call_forwarded = false
			victim_secured = false
			rescue_stage = RescueStage.IDLE
			_alert_blink_active = false
			next_event_timer = MissionGenerator.get_next_event_interval(int(progress.get("completed_missions", 0)))
			_clear_mission_site()
			_clear_mission_modifiers()
			_update_badge_ui()
			_update_stage_hud()
			_refresh_board_preview()
			_show_alert("MISSION TIMED OUT · NEXT CALL IN %.0fs" % next_event_timer, Color(1.0, 0.34, 0.26), 5.5)
			if _is_multiplayer_active():
				var nm: Node = _get_network_manager()
				if nm and nm.has_method("send_mission_state"):
					nm.call("send_mission_state", {
						"active": false,
						"timeout": true,
						"stage": RescueStage.IDLE,
						"next_event_timer": next_event_timer,
					})
			return

	var show_mission_hud: bool = _is_mission_visible_on_hud()
	var pos: Vector3 = _get_actor_pos()
	if active_event_type == "BRIDGE_RESCUE":
		if call_accepted and not victim_secured:
			_update_bridge_rescue(delta, pos)
	else:
		_update_live_avalanche(delta)
		if call_accepted and not avalanche_triggered and pos.distance_to(active_victim_pos) <= 140.0:
			_trigger_live_avalanche_event()
	if victim_secured or rescue_stage == RescueStage.EXTRACTING:
		# Complete mission when returning victim to HQ Helipad (-10, 36.8, -27)
		var horiz_dist: float = Vector2(pos.x - HQ_HELIPAD_POS.x, pos.z - HQ_HELIPAD_POS.z).length()
		var full_dist: float = pos.distance_to(HQ_HELIPAD_POS)
		if horiz_dist <= 18.0 or full_dist <= 22.0:
			_complete_current_victim()
			return
		if _badge_dist_lbl:
			_badge_dist_lbl.text = ("%.0fm · HQ HELIPAD" % full_dist) if show_mission_hud else ""
	elif not show_mission_hud:
		if _badge_dist_lbl:
			_badge_dist_lbl.text = ""
	elif call_accepted:
		var dist: float = pos.distance_to(active_victim_pos)
		if _badge_dist_lbl:
			var mods: Array = active_mission.get("modifiers", [])
			if mods.has("THERMAL_GLITCH") and sin(_elapsed * 7.5) > 0.82:
				_badge_dist_lbl.text = "SIGNAL GLITCH · %s" % active_victim_sector.to_upper()
			else:
				_badge_dist_lbl.text = "%.0fm · %s" % [dist, active_victim_sector.to_upper()]
	else:
		if _badge_dist_lbl:
			_badge_dist_lbl.text = "DESK"

	if _badge_timer_lbl:
		if show_mission_hud:
			var mins: int = int(time_remaining) / 60
			var secs: int = int(time_remaining) % 60
			_badge_timer_lbl.text = "%02d:%02d" % [mins, secs]
			_badge_timer_lbl.add_theme_color_override(
				"font_color",
				Color(1.0, 0.35, 0.30) if time_remaining < 35.0 else Color(0.95, 0.96, 0.98)
			)
		else:
			_badge_timer_lbl.text = ""


func _get_stage_name() -> String:
	match rescue_stage:
		RescueStage.RINGING:
			return "RINGING"
		RescueStage.DIG_SNOW:
			return "DIG_SNOW"
		RescueStage.BREAK_ICE:
			return "BREAK_ICE"
		RescueStage.STABILIZE_VICTIM:
			return "STABILIZE"
		RescueStage.EXTRACTING:
			return "EXTRACTING"
		RescueStage.BRIDGE_DEPLOY_IN_CAR:
			return "BRIDGE_CAR_DEPLOY"
		RescueStage.BRIDGE_JUMPING:
			return "BRIDGE_JUMP"
		RescueStage.BRIDGE_HELI_WINCH:
			return "HELI_ROPE_RESCUE"
	return "IDLE"


func _format_recommended_tools() -> String:
	var raw: Variant = active_mission.get("recommended_tools", ["spade", "pickaxe", "sledge_hammer", "crowbar"])
	var names: Array[String] = []
	if raw is Array:
		for r in (raw as Array):
			names.append(String(r).replace("_", " ").capitalize())
	return ", ".join(names)


# ------------------------------------------------------------------
# UI Construction
# ------------------------------------------------------------------

func _make_box(bg: Color, border: Color, pad_x: int = 14, pad_y: int = 8, border_w: int = 1, radius: int = 16) -> StyleBoxFlat:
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

	# Top-Center Compact Mission Badge
	_badge_panel = PanelContainer.new()
	_badge_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_badge_panel.offset_left = -260.0
	_badge_panel.offset_right = 260.0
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

	# Alert Banner
	_alert_banner = PanelContainer.new()
	_alert_banner.visible = false
	_alert_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_banner.offset_left = -300.0
	_alert_banner.offset_right = 300.0
	_alert_banner.offset_top = 104.0
	_alert_banner.offset_bottom = 140.0
	_alert_banner.add_theme_stylebox_override("panel", _make_box(Color(0.07, 0.085, 0.12, 0.90), Color(0.76, 0.56, 1.0), 18, 7, 1, 999))
	root.add_child(_alert_banner)
	_alert_lbl = Label.new()
	_alert_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_lbl.add_theme_font_size_override("font_size", 12)
	_alert_lbl.add_theme_color_override("font_color", Color(0.98, 0.98, 1.0))
	_alert_banner.add_child(_alert_lbl)

	# Multi-stage Digging / Ice Breaking Progress HUD
	_stage_panel = PanelContainer.new()
	_stage_panel.visible = false
	_stage_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_stage_panel.offset_left = -190.0
	_stage_panel.offset_right = 190.0
	_stage_panel.offset_top = -170.0
	_stage_panel.offset_bottom = -96.0
	_stage_panel.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.08, 0.12, 0.90), Color(0.38, 0.88, 1.0, 0.72), 14, 10, 1, 14))
	root.add_child(_stage_panel)

	var stvb := VBoxContainer.new()
	stvb.add_theme_constant_override("separation", 4)
	_stage_panel.add_child(stvb)

	_stage_title_lbl = Label.new()
	_stage_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage_title_lbl.add_theme_font_size_override("font_size", 12)
	_stage_title_lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	stvb.add_child(_stage_title_lbl)

	_stage_bar = ProgressBar.new()
	_stage_bar.min_value = 0.0
	_stage_bar.max_value = 100.0
	_stage_bar.custom_minimum_size = Vector2(0, 14)
	stvb.add_child(_stage_bar)

	_stage_hint_lbl = Label.new()
	_stage_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage_hint_lbl.add_theme_font_size_override("font_size", 10)
	_stage_hint_lbl.add_theme_color_override("font_color", Color(0.68, 0.88, 1.0))
	stvb.add_child(_stage_hint_lbl)

	# Bottom-Left Incoming Call Toast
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

	# HQ Dispatch Desk Computer Modal
	_board_panel = PanelContainer.new()
	_board_panel.visible = false
	_board_panel.set_anchors_preset(Control.PRESET_CENTER)
	_board_panel.offset_left = -330.0
	_board_panel.offset_right = 330.0
	_board_panel.offset_top = -255.0
	_board_panel.offset_bottom = 255.0
	_board_panel.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.08, 0.11, 0.96), Color(0.38, 0.86, 1.0, 0.60), 22, 18, 2, 18))
	root.add_child(_board_panel)

	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 9)
	_board_panel.add_child(bvb)

	var bh := HBoxContainer.new()
	bvb.add_child(bh)
	var bhead := Label.new()
	bhead.text = "RESCUE AGENCY HQ  ·  DISPATCH DESK COMPUTER"
	bhead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bhead.add_theme_font_size_override("font_size", 13)
	bhead.add_theme_color_override("font_color", Color(0.38, 0.88, 1.0))
	bh.add_child(bhead)

	var close_btn := Button.new()
	close_btn.text = "STAND UP [U]"
	RescueUITheme.style_rounded_button(close_btn, false, RescueUITheme.ACCENT_PRIMARY, 11)
	close_btn.pressed.connect(func() -> void: toggle_dispatch_board(false))
	bh.add_child(close_btn)

	_board_img = TextureRect.new()
	_board_img.custom_minimum_size = Vector2(616, 195)
	_board_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_board_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bvb.add_child(_board_img)

	_board_meta_lbl = Label.new()
	_board_meta_lbl.add_theme_font_size_override("font_size", 11)
	_board_meta_lbl.add_theme_color_override("font_color", Color(1.0, 0.68, 0.24))
	bvb.add_child(_board_meta_lbl)

	_board_title_lbl = Label.new()
	_board_title_lbl.add_theme_font_size_override("font_size", 18)
	_board_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.98, 1.0))
	bvb.add_child(_board_title_lbl)

	_board_desc_lbl = Label.new()
	_board_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_board_desc_lbl.add_theme_font_size_override("font_size", 12)
	_board_desc_lbl.add_theme_color_override("font_color", Color(0.88, 0.91, 0.95))
	bvb.add_child(_board_desc_lbl)

	_board_coords_lbl = Label.new()
	_board_coords_lbl.add_theme_font_size_override("font_size", 11)
	_board_coords_lbl.add_theme_color_override("font_color", Color(0.38, 0.94, 0.68))
	bvb.add_child(_board_coords_lbl)

	_board_tools_lbl = Label.new()
	_board_tools_lbl.add_theme_font_size_override("font_size", 11)
	_board_tools_lbl.add_theme_color_override("font_color", Color(0.68, 0.86, 1.0))
	bvb.add_child(_board_tools_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	bvb.add_child(btn_row)

	_board_accept_btn = Button.new()
	_board_accept_btn.text = "Accept Call [F]"
	_board_accept_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_accept_btn.custom_minimum_size = Vector2(0, 38)
	RescueUITheme.style_rounded_button(_board_accept_btn, true, RescueUITheme.ACCENT_PRIMARY, 12)
	_board_accept_btn.pressed.connect(func() -> void: accept_incoming_call())
	btn_row.add_child(_board_accept_btn)

	_board_standup_btn = Button.new()
	_board_standup_btn.text = "Stand Up [U]"
	_board_standup_btn.custom_minimum_size = Vector2(150, 38)
	RescueUITheme.style_rounded_button(_board_standup_btn, false, RescueUITheme.ACCENT_AMBER, 11)
	_board_standup_btn.pressed.connect(func() -> void: toggle_dispatch_board(false))
	btn_row.add_child(_board_standup_btn)

	# Individual Rescuer 1 / 2 / 3 notification buttons + Notify All
	_board_notify_status_lbl = Label.new()
	_board_notify_status_lbl.text = "DISPATCH ROUTING — Choose which rescue members to notify:"
	_board_notify_status_lbl.add_theme_font_size_override("font_size", 10)
	_board_notify_status_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.98))
	bvb.add_child(_board_notify_status_lbl)

	var notify_row := HBoxContainer.new()
	notify_row.add_theme_constant_override("separation", 6)
	bvb.add_child(notify_row)
	_board_notify_btns.clear()
	for s_idx in [1, 2, 3]:
		var nb := Button.new()
		nb.text = "Rescuer %d" % s_idx
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.custom_minimum_size = Vector2(0, 34)
		RescueUITheme.style_rounded_button(nb, false, RescueUITheme.ACCENT_CYAN, 11)
		var captured_slot: int = s_idx
		nb.pressed.connect(func() -> void: forward_call_to_members([captured_slot], false))
		notify_row.add_child(nb)
		_board_notify_btns.append(nb)

	_board_notify_all_btn = Button.new()
	_board_notify_all_btn.text = "NOTIFY ALL"
	_board_notify_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_notify_all_btn.custom_minimum_size = Vector2(0, 34)
	RescueUITheme.style_rounded_button(_board_notify_all_btn, true, RescueUITheme.ACCENT_CYAN, 11)
	_board_notify_all_btn.pressed.connect(func() -> void: forward_call_to_members([1, 2, 3], true))
	notify_row.add_child(_board_notify_all_btn)
	_board_forward_btn = _board_notify_all_btn

	# Floating nearby desk prompt pill
	_desk_prompt_panel = PanelContainer.new()
	_desk_prompt_panel.visible = false
	_desk_prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_desk_prompt_panel.offset_left = -220.0
	_desk_prompt_panel.offset_right = 220.0
	_desk_prompt_panel.offset_top = -222.0
	_desk_prompt_panel.offset_bottom = -186.0
	_desk_prompt_panel.add_theme_stylebox_override("panel", _make_box(Color(0.06, 0.10, 0.16, 0.88), Color(0.38, 0.88, 1.0, 0.72), 16, 7, 1, 999))
	root.add_child(_desk_prompt_panel)
	_desk_prompt_lbl = Label.new()
	_desk_prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desk_prompt_lbl.add_theme_font_size_override("font_size", 12)
	_desk_prompt_lbl.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	_desk_prompt_panel.add_child(_desk_prompt_lbl)

	# Mission Complete Debrief Card Modal
	_debrief_panel = PanelContainer.new()
	_debrief_panel.visible = false
	_debrief_panel.set_anchors_preset(Control.PRESET_CENTER)
	_debrief_panel.offset_left = -260.0
	_debrief_panel.offset_right = 260.0
	_debrief_panel.offset_top = -135.0
	_debrief_panel.offset_bottom = 135.0
	_debrief_panel.add_theme_stylebox_override("panel", _make_box(Color(0.055, 0.085, 0.095, 0.96), Color(0.32, 0.94, 0.62, 0.85), 24, 20, 2, 18))
	root.add_child(_debrief_panel)

	var dvb := VBoxContainer.new()
	dvb.add_theme_constant_override("separation", 12)
	_debrief_panel.add_child(dvb)

	_debrief_title_lbl = Label.new()
	_debrief_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_debrief_title_lbl.add_theme_font_size_override("font_size", 18)
	_debrief_title_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.62))
	dvb.add_child(_debrief_title_lbl)

	_debrief_body_lbl = Label.new()
	_debrief_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_debrief_body_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_debrief_body_lbl.add_theme_font_size_override("font_size", 13)
	_debrief_body_lbl.add_theme_color_override("font_color", Color(0.94, 0.97, 0.99))
	dvb.add_child(_debrief_body_lbl)

	_debrief_stats_lbl = Label.new()
	_debrief_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_debrief_stats_lbl.add_theme_font_size_override("font_size", 12)
	_debrief_stats_lbl.add_theme_color_override("font_color", Color(0.76, 0.88, 1.0))
	dvb.add_child(_debrief_stats_lbl)

	var ok_btn := Button.new()
	ok_btn.text = "Return to Duty"
	ok_btn.custom_minimum_size = Vector2(180, 40)
	ok_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	RescueUITheme.style_rounded_button(ok_btn, true, RescueUITheme.ACCENT_PRIMARY, 12)
	ok_btn.pressed.connect(func() -> void: _close_debrief())
	dvb.add_child(ok_btn)

	_update_badge_ui()
	_update_stage_hud()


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


func _load_preview(mid: String, dusk: bool = true) -> Texture2D:
	var suffix: String = "dusk" if dusk else "day"
	var path: String
	if OS.has_feature("web"):
		path = "res://assets/missions/previews/web/%s_%s.webp" % [mid, suffix]
	else:
		path = "res://assets/missions/previews/%s_%s.png" % [mid, suffix]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _update_badge_ui() -> void:
	if _badge_wave_lbl == null:
		return
	_clear_row(_badge_mods_row)
	if not _is_mission_visible_on_hud():
		var completed: int = int(progress.get("completed_missions", 0))
		var next_lvl: int = completed + 1
		var next_wave: int = int(floor(float(completed) / 10.0)) + 1
		_badge_wave_lbl.text = "WAVE %d  ·  MONITORING  ·  LVL %d  ·  EARNED %s" % [
			next_wave, next_lvl, MissionGenerator.format_inr(int(progress.get("total_earnings", 0)))
		]
		_badge_reward_lbl.text = "[F] SIT AT DESK" if _is_receptionist() else ""
		_badge_title_lbl.text = "Standing By for Avalanche Alerts"
		_badge_dist_lbl.text = ""
		_badge_timer_lbl.text = ""
		return

	var w: int = int(active_mission.get("wave", 1))
	var s: int = int(active_mission.get("step_in_wave", 1))
	var lvl: int = int(active_mission.get("difficulty_level", 1))
	var stage_txt: String = " · %s" % _get_stage_name().replace("_", " ")
	_badge_wave_lbl.text = "WAVE %d · M%d/10 · LVL %d%s" % [w, s, lvl, stage_txt]
	_badge_reward_lbl.text = MissionGenerator.format_inr(int(active_mission.get("reward_amount", 15000)))
	_badge_title_lbl.text = String(active_mission.get("title", "Avalanche Rescue"))
	for code in (active_mission.get("modifiers", []) as Array):
		var cs: String = String(code)
		_add_chip(_badge_mods_row, cs, MODIFIER_COLORS.get(cs, Color(0.85, 0.85, 0.9)))
	if (active_mission.get("modifiers", []) as Array).is_empty():
		var chip_lbl := "BRIDGE RIVER RESCUE" if active_event_type == "BRIDGE_RESCUE" else "AVALANCHE RESCUE"
		var chip_col := Color(0.28, 0.88, 1.0) if active_event_type == "BRIDGE_RESCUE" else Color(1.0, 0.62, 0.24)
		_add_chip(_badge_mods_row, chip_lbl, chip_col)


func _update_stage_hud() -> void:
	if _stage_panel == null:
		return
	var info: Dictionary = get_active_stage_hud()
	_stage_panel.visible = bool(info.get("visible", false))
	if not _stage_panel.visible:
		return
	var pct: float = clampf(float(info.get("progress", 0.0)) * 100.0, 0.0, 100.0)
	_stage_title_lbl.text = "%s: %d%%" % [String(info.get("title", "")), int(round(pct))]
	_stage_bar.value = pct
	_stage_hint_lbl.text = String(info.get("hint", ""))


func _refresh_board_preview() -> void:
	if _board_title_lbl == null:
		return
	if mission_active:
		_board_img.texture = _load_preview(active_victim_id, true)
		var state_tag: String = "RINGING — AWAITING ANSWER" if not call_accepted else ("FORWARDED TO FIELD TEAM" if call_forwarded else "ACCEPTED — ACTIVE RESCUE")
		_board_meta_lbl.text = "%s  ·  %s  ·  PAYOUT %s" % [
			state_tag,
			active_victim_sector.to_upper(),
			MissionGenerator.format_inr(int(active_mission.get("reward_amount", 15000))),
		]
		_board_title_lbl.text = "%s — Caller: %s" % [active_victim_title, active_victim_caller]
		_board_desc_lbl.text = "\"%s\"" % String(active_mission.get("call_transcript", active_mission.get("fallback_message", "")))
		if call_accepted:
			_board_coords_lbl.text = "EXACT COORDINATES: (%.1f, %.1f, %.1f)  ·  MINIMAP PIN ACTIVE" % [
				active_victim_pos.x, active_victim_pos.y, active_victim_pos.z
			]
			_board_tools_lbl.text = "RECOMMENDED TOOLS: %s (Grab from HQ Tool Room)" % _format_recommended_tools()
		else:
			_board_coords_lbl.text = "COORDINATES LOCKED — Click 'Accept Call' to triangulate & pin minimap"
			_board_tools_lbl.text = "RECOMMENDED TOOLS: Snow Spade + Pickaxe / Sledge Hammer / Crowbar"
		_board_accept_btn.disabled = call_accepted
		_board_accept_btn.text = "Call Accepted" if call_accepted else "Accept Call [F]"
		_refresh_notify_buttons(true)
	else:
		_board_img.texture = _load_preview("M01", true)
		_board_meta_lbl.text = "DISPATCH STANDBY  ·  %d RESCUES COMPLETED  ·  TOTAL %s" % [
			int(progress.get("completed_missions", 0)),
			MissionGenerator.format_inr(int(progress.get("total_earnings", 0))),
		]
		_board_title_lbl.text = "No Incoming Emergency Call"
		_board_desc_lbl.text = "Monitoring alpine seismic and avalanche sensors. Next automated emergency dispatch check in approximately %.0fs." % maxf(0.0, next_event_timer)
		_board_coords_lbl.text = "HQ HELIPAD RETURN POINT: (-10.0, 36.8, -27.0)"
		_board_tools_lbl.text = "PREP TIP: Stock Snow Spade + Pickaxe/Sledge/Crowbar from the HQ Tool Room."
		_board_accept_btn.disabled = true
		_board_accept_btn.text = "No Call Ringing"
		_refresh_notify_buttons(false)


func _refresh_notify_buttons(active: bool) -> void:
	var gs: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
	var lobby: Dictionary = (gs.get("lobby_players") as Dictionary) if (gs and gs.get("lobby_players") is Dictionary) else {}
	var slot_names: Dictionary = {}
	for pid_v in lobby.keys():
		var info: Dictionary = lobby[pid_v] as Dictionary
		var s_idx: int = int(info.get("slot", -1))
		if s_idx >= 1 and s_idx <= 3:
			slot_names[s_idx] = String(info.get("name", "Rescuer %d" % s_idx))
	for i in range(_board_notify_btns.size()):
		var s_idx: int = i + 1
		var btn: Button = _board_notify_btns[i]
		var already: bool = _notified_slots.has(s_idx)
		var pname: String = String(slot_names.get(s_idx, "Rescuer %d" % s_idx))
		btn.text = ("✓ %s" % pname) if already else ("Notify %s" % pname)
		btn.disabled = (not active) or already
	if _board_notify_all_btn:
		var all_sent: bool = _notified_slots.size() >= 3
		_board_notify_all_btn.text = "✓ ALL NOTIFIED" if all_sent else "NOTIFY ALL"
		_board_notify_all_btn.disabled = (not active) or all_sent
	if _board_notify_status_lbl:
		if not active:
			_board_notify_status_lbl.text = "DISPATCH ROUTING — Waiting for emergency call..."
		elif _notified_slots.is_empty():
			_board_notify_status_lbl.text = "DISPATCH ROUTING — Choose Rescuer 1, 2, 3 or NOTIFY ALL:"
		else:
			_board_notify_status_lbl.text = "NOTIFIED: %s" % ", ".join(_notified_slots.map(func(x): return "Rescuer %d" % x))


func _show_sos_toast(mid: String, caller: String, sector: String, msg: String) -> void:
	if _sos_toast == null or not _can_see_incoming_call():
		return
	_sos_img.texture = _load_preview(mid, true)
	_sos_caller_lbl.text = "INCOMING · %s (%s)" % [caller.to_upper(), sector.to_upper()]
	_sos_msg_lbl.text = msg
	_sos_toast.visible = true
	_sos_toast_timer = 12.0


func _show_alert(text: String, col: Color, dur: float = 4.5) -> void:
	if _alert_banner == null:
		return
	_alert_lbl.text = text
	_alert_banner.add_theme_stylebox_override("panel", _make_box(Color(0.065, 0.08, 0.115, 0.92), col, 18, 7, 1, 999))
	_alert_banner.visible = true
	_alert_timer = dur


# ------------------------------------------------------------------
# Multiplayer Remote Sync Receivers & Broadcast Helpers
# ------------------------------------------------------------------

func _broadcast_mission_state(extra: Dictionary = {}) -> void:
	if not _is_multiplayer_active():
		return
	var nm: Node = _get_network_manager()
	if nm == null or not nm.has_method("send_mission_state"):
		return
	var payload: Dictionary = {
		"active": mission_active,
		"event_type": active_event_type,
		"stage": rescue_stage,
		"call_accepted": call_accepted,
		"call_forwarded": call_forwarded,
		"victim_secured": victim_secured,
		"bridge_jump_triggered": bridge_jump_triggered,
		"snow_progress": snow_progress,
		"ice_progress": ice_progress,
		"time_remaining": time_remaining,
		"active_stage_idx": active_stage_idx,
		"mission_key": String(active_mission.get("mission_key", "")),
		"victim_pos": [active_victim_pos.x, active_victim_pos.y, active_victim_pos.z],
		"river_pos": [active_river_pos.x, active_river_pos.y, active_river_pos.z],
		"victim_id": active_victim_id,
		"title": active_victim_title,
		"sector": active_victim_sector,
		"caller": active_victim_caller,
	}
	for k in extra.keys():
		payload[k] = extra[k]
	nm.call("send_mission_state", payload)


func _apply_incoming_mission_local(m_raw: Dictionary) -> void:
	var m: Dictionary = _deserialize_mission_dict(m_raw)
	active_mission = m
	active_event_type = String(m.get("event_type", "AVALANCHE_RESCUE"))
	mission_active = true
	call_accepted = false
	call_forwarded = false
	_notified_slots.clear()
	victim_secured = false
	avalanche_triggered = false
	bridge_jump_triggered = false
	_bridge_jump_timer = 0.0
	_bridge_splash_done = false
	rescue_stage = RescueStage.RINGING
	active_stage_idx = 1
	snow_progress = 0.0
	ice_progress = 0.0
	snow_hits_required = maxi(1, int(m.get("snow_hits_required", 6)))
	ice_hits_required = maxi(1, int(m.get("ice_hits_required", 5)))
	mission_elapsed = 0.0

	active_remaining.clear()
	var rv_list: Array = m.get("remaining_victims", [])
	for rv in rv_list:
		if rv is Dictionary:
			active_remaining.append(rv as Dictionary)
	total_victims_this_mission = 1 + active_remaining.size()
	time_remaining = float(m.get("time_limit_sec", 220.0))

	active_victim_id = String(m.get("primary_id", "M01"))
	active_victim_title = String(m.get("title", "Avalanche Rescue"))
	active_victim_sector = String(m.get("clue_area", "Mountain Sector"))
	active_victim_caller = String(m.get("fallback_caller", "Survivor"))
	active_victim_pos = _deserialize_vec3(m.get("victim_pos", Vector3.ZERO))
	active_river_pos = _deserialize_vec3(m.get("river_pos", Vector3(-226.0, 1.75, 218.5)))
	if active_event_type != "BRIDGE_RESCUE":
		active_victim_pos = _snap_to_terrain(active_victim_pos)
	active_truck_stop = _snap_to_terrain(_deserialize_vec3(m.get("truck_stop_pos", Vector3.ZERO)))

	_alert_blink_active = _can_see_incoming_call()
	_ring_cooldown = 0.05 if _is_receptionist() else 0.0
	if _can_see_incoming_call():
		_show_sos_toast(
			active_victim_id,
			active_victim_caller,
			active_victim_sector,
			"INCOMING CALL — Click 'Accept Call' to triangulate coordinates."
		)
		_show_alert("INCOMING AVALANCHE CALL · ANSWER AT DISPATCH DESK", Color(1.0, 0.38, 0.24), 10.0)
	_update_badge_ui()
	_refresh_board_preview()
	mission_changed.emit(m)
	mission_stage_changed.emit(rescue_stage, 0.0)


func apply_remote_dispatch_event(event_data: Dictionary) -> void:
	var sender_pid: String = String(event_data.get("player_id", ""))
	var my_pid: String = _get_local_player_id()
	if sender_pid != "" and my_pid != "" and sender_pid == my_pid:
		return

	var ev_type: String = String(event_data.get("event_type", ""))
	var raw_m: Variant = event_data.get("mission", {})
	var m_dict: Dictionary = raw_m as Dictionary if raw_m is Dictionary else {}

	match ev_type:
		"incoming_call":
			if not m_dict.is_empty():
				_apply_incoming_mission_local(m_dict)
		"accept_call":
			if (not mission_active) and not m_dict.is_empty():
				_apply_incoming_mission_local(m_dict)
			_accept_incoming_call_local()
		"forward_call":
			var gs_f: Node = get_node_or_null("/root/GameState") if is_inside_tree() else null
			var my_slot: int = -1
			if gs_f and gs_f.get("lobby_players") is Dictionary:
				var my_info: Dictionary = (gs_f.get("lobby_players") as Dictionary).get(my_pid, {}) as Dictionary
				my_slot = int(my_info.get("slot", -1))
			var notify_all_flag: bool = bool(event_data.get("notify_all", false))
			var t_slots: Array = event_data.get("target_slots", []) if event_data.get("target_slots") is Array else []
			var t_pids: Array = event_data.get("target_player_ids", []) if event_data.get("target_player_ids") is Array else []
			if not notify_all_flag and m_dict.has("notify_all"):
				notify_all_flag = bool(m_dict.get("notify_all", false))
			if t_slots.is_empty() and m_dict.has("target_slots") and m_dict.get("target_slots") is Array:
				t_slots = m_dict.get("target_slots") as Array
			if t_pids.is_empty() and m_dict.has("target_player_ids") and m_dict.get("target_player_ids") is Array:
				t_pids = m_dict.get("target_player_ids") as Array
			var targeted_me: bool = notify_all_flag or (t_slots.is_empty() and t_pids.is_empty())
			if not targeted_me and my_pid != "" and t_pids.has(my_pid):
				targeted_me = true
			if not targeted_me and my_slot >= 1 and t_slots.has(my_slot):
				targeted_me = true
			for sv in t_slots:
				var si := int(sv)
				if si >= 1 and si <= 3 and not _notified_slots.has(si):
					_notified_slots.append(si)
			if not targeted_me:
				_refresh_board_preview()
				return
			if (not mission_active) and not m_dict.is_empty():
				_apply_incoming_mission_local(m_dict)
			if not call_accepted:
				_accept_incoming_call_local()
			call_forwarded = true
			_update_badge_ui()
			_update_stage_hud()
			_refresh_board_preview()
			var tools_str: String = _format_recommended_tools()
			_show_alert("DISPATCH ALERT FROM RECEPTION · %s · TOOLS: %s" % [
				active_victim_sector.to_upper(), tools_str
			], Color(0.38, 0.86, 1.0), 6.0)
		"stand_up":
			pass


func apply_remote_mission_state(state: Dictionary) -> void:
	var sender_pid: String = String(state.get("player_id", ""))
	var my_pid: String = _get_local_player_id()
	if sender_pid != "" and my_pid != "" and sender_pid == my_pid:
		return

	var is_timeout: bool = bool(state.get("timeout", false))
	var rem_active: bool = bool(state.get("active", true))
	var rem_stage: int = int(state.get("stage", rescue_stage))

	if is_timeout or (not rem_active and rem_stage == RescueStage.IDLE):
		mission_active = false
		call_accepted = false
		call_forwarded = false
		victim_secured = false
		rescue_stage = RescueStage.IDLE
		_alert_blink_active = false
		if state.has("next_event_timer"):
			next_event_timer = float(state.get("next_event_timer", 20.0))
		_clear_mission_site()
		_clear_mission_modifiers()
		_update_badge_ui()
		_update_stage_hud()
		_refresh_board_preview()
		_show_alert("MISSION TIMED OUT · STANDING BY FOR NEXT CALL", Color(1.0, 0.34, 0.26), 5.5)
		return

	# Handle DOUBLE_SIGNAL site transition if active_stage_idx incremented remotely
	var rem_stage_idx: int = int(state.get("active_stage_idx", active_stage_idx))
	if rem_stage_idx > active_stage_idx:
		active_stage_idx = rem_stage_idx
		var next_v: Dictionary = {}
		if state.has("next_victim") and state["next_victim"] is Dictionary:
			next_v = _deserialize_mission_dict(state["next_victim"] as Dictionary)
			if not active_remaining.is_empty():
				active_remaining.pop_front()
		elif not active_remaining.is_empty():
			next_v = active_remaining.pop_front()
		if not next_v.is_empty():
			_activate_site(
				String(next_v.get("id", state.get("victim_id", active_victim_id))),
				String(next_v.get("title", state.get("title", active_victim_title))),
				String(next_v.get("clue_area", state.get("sector", active_victim_sector))),
				_deserialize_vec3(next_v.get("world_pos", state.get("victim_pos", active_victim_pos))),
				_deserialize_vec3(next_v.get("victim_pos", state.get("victim_pos", active_victim_pos))),
				_deserialize_vec3(next_v.get("truck_stop_pos", active_truck_stop)),
				String(next_v.get("caller", state.get("caller", active_victim_caller))),
				String(next_v.get("message", ""))
			)
		elif state.has("victim_pos"):
			var vp_new: Vector3 = _deserialize_vec3(state.get("victim_pos"), active_victim_pos)
			_activate_site(
				String(state.get("victim_id", active_victim_id)),
				String(state.get("title", active_victim_title)),
				String(state.get("sector", active_victim_sector)),
				vp_new, vp_new, active_truck_stop,
				String(state.get("caller", active_victim_caller)),
				""
			)

	if state.has("event_type"):
		active_event_type = String(state.get("event_type", active_event_type))
	if state.has("river_pos"):
		active_river_pos = _deserialize_vec3(state.get("river_pos"), active_river_pos)
	if state.has("bridge_jump_triggered"):
		var rem_jumped: bool = bool(state.get("bridge_jump_triggered", bridge_jump_triggered))
		if rem_jumped and not bridge_jump_triggered and active_event_type == "BRIDGE_RESCUE":
			_trigger_bridge_jump()
		bridge_jump_triggered = rem_jumped
	mission_active = rem_active
	call_accepted = bool(state.get("call_accepted", call_accepted))
	call_forwarded = bool(state.get("call_forwarded", call_forwarded))
	victim_secured = bool(state.get("victim_secured", victim_secured))
	snow_progress = float(state.get("snow_progress", snow_progress))
	ice_progress = float(state.get("ice_progress", ice_progress))
	rescue_stage = rem_stage
	if state.has("time_remaining"):
		time_remaining = float(state.get("time_remaining", time_remaining))

	_update_debris_visuals()
	if is_instance_valid(_victim_figure):
		_victim_figure.visible = not victim_secured
	if is_instance_valid(_bridge_npc_root):
		_bridge_npc_root.visible = not victim_secured
	_update_badge_ui()
	_update_stage_hud()
	_refresh_board_preview()

	var prog: float = 1.0
	if rescue_stage == RescueStage.DIG_SNOW:
		prog = snow_progress
	elif rescue_stage == RescueStage.BREAK_ICE:
		prog = ice_progress
	mission_stage_changed.emit(rescue_stage, prog)


func apply_remote_mission_complete(completion_data: Dictionary) -> void:
	var sender_pid: String = String(completion_data.get("player_id", ""))
	var my_pid: String = _get_local_player_id()
	if sender_pid != "" and my_pid != "" and sender_pid == my_pid:
		return
	if not mission_active:
		return

	var reward: int = int(completion_data.get("reward", active_mission.get("reward_amount", 15000)))
	var completed: int = int(completion_data.get("completed_missions", int(progress.get("completed_missions", 0)) + 1))
	progress["completed_missions"] = completed
	progress["total_earnings"] = int(completion_data.get("total_earnings", int(progress.get("total_earnings", 0)) + reward))
	MissionGenerator.save_progress(progress)

	var finished_mission: Dictionary = active_mission.duplicate()
	if completion_data.has("title"):
		finished_mission["title"] = String(completion_data.get("title"))
	if completion_data.has("sector"):
		finished_mission["clue_area"] = String(completion_data.get("sector"))
	if completion_data.has("elapsed_sec"):
		mission_elapsed = float(completion_data.get("elapsed_sec", mission_elapsed))

	mission_active = false
	call_accepted = false
	call_forwarded = false
	victim_secured = false
	rescue_stage = RescueStage.IDLE
	_alert_blink_active = false
	next_event_timer = MissionGenerator.get_next_event_interval(completed)

	_clear_mission_site()
	_clear_mission_modifiers()
	_update_badge_ui()
	_update_stage_hud()
	_refresh_board_preview()
	_open_debrief(finished_mission, reward, completed)
	mission_completed.emit(finished_mission, reward)
