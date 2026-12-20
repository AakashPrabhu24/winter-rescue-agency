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
}

const HQ_HELIPAD_POS: Vector3 = Vector3(-10.0, 36.8, -27.0)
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
var avalanche_triggered: bool = false
var initial_route_dist: float = 300.0

# Multi-stage digging/breaking progress (0.0 -> 1.0)
var snow_progress: float = 0.0
var ice_progress: float = 0.0
var snow_hits_required: int = 6
var ice_hits_required: int = 5

# Auto-escalating event timer
var next_event_timer: float = FIRST_EVENT_DELAY_SEC

# Physical HQ Dispatch Desk station
var dispatch_desk_pos: Vector3 = Vector3(10.0, 29.0, -44.0)
var _desk_root: Node3D = null
var _desk_screen_mat: StandardMaterial3D = null
var _desk_beacon_mat: StandardMaterial3D = null
var _desk_beacon_light: OmniLight3D = null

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
	for k in ["world_pos", "victim_pos", "truck_stop_pos", "drone_pos", "avalanche_pos"]:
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


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode
		if kc == KEY_F9:
			trigger_avalanche_event()
			get_viewport().set_input_as_handled()
		elif kc == KEY_F and is_near_dispatch_desk(_get_actor_pos()) and not _board_open and not _debrief_open:
			open_dispatch_computer()
			get_viewport().set_input_as_handled()
		elif kc == KEY_U:
			toggle_dispatch_board()
			get_viewport().set_input_as_handled()
		elif kc == KEY_J and mission_active and call_accepted:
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
	_board_open = (not _board_open) if force_state == null else bool(force_state)
	_board_panel.visible = _board_open
	if _board_open:
		if _debrief_open:
			_debrief_open = false
			if _debrief_panel:
				_debrief_panel.visible = false
		_refresh_board_preview()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if prev_open and _is_multiplayer_active():
			var nm: Node = _get_network_manager()
			if nm and nm.has_method("send_dispatch_event"):
				nm.call("send_dispatch_event", "stand_up", {"mission_key": String(active_mission.get("mission_key", ""))})


func _accept_incoming_call_local() -> bool:
	if not mission_active:
		return false
	if call_accepted:
		return false
	call_accepted = true
	_alert_blink_active = false
	_ring_tone_timer = 0.0
	if rescue_stage == RescueStage.RINGING:
		rescue_stage = RescueStage.DIG_SNOW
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
	_refresh_board_preview()
	_show_alert("CALL ACCEPTED · %s (%.0f, %.0f) · LOAD SPADE & PICKAXE/SLEDGE/CROWBAR" % [
		active_victim_sector.to_upper(), active_victim_pos.x, active_victim_pos.z
	], Color(0.32, 0.94, 0.62), 6.0)
	mission_changed.emit(active_mission)
	mission_stage_changed.emit(rescue_stage, 0.0)
	return true


func accept_incoming_call() -> void:
	if not _accept_incoming_call_local():
		return
	if _is_multiplayer_active():
		var nm: Node = _get_network_manager()
		if nm and nm.has_method("send_dispatch_event"):
			nm.call("send_dispatch_event", "accept_call", _serialize_mission_dict(active_mission))


func forward_call_to_field_team() -> void:
	if not mission_active:
		return
	if not call_accepted:
		_accept_incoming_call_local()
	call_forwarded = true
	_refresh_board_preview()
	var tools_str: String = _format_recommended_tools()
	_show_alert("BRIEF FORWARDED TO FIELD TEAM · %s · TOOLS: %s" % [
		active_victim_sector.to_upper(), tools_str
	], Color(0.38, 0.86, 1.0), 5.5)
	if _is_multiplayer_active():
		var nm: Node = _get_network_manager()
		if nm and nm.has_method("send_dispatch_event"):
			nm.call("send_dispatch_event", "forward_call", _serialize_mission_dict(active_mission))


func dispatch_next_mission() -> Dictionary:
	return trigger_avalanche_event()


func trigger_avalanche_event() -> Dictionary:
	var m: Dictionary = MissionGenerator.generate_avalanche_mission(progress)
	active_mission = m
	mission_active = true
	call_accepted = false
	call_forwarded = false
	victim_secured = false
	avalanche_triggered = false
	rescue_stage = RescueStage.RINGING
	active_stage_idx = 1
	snow_progress = 0.0
	ice_progress = 0.0
	snow_hits_required = maxi(3, int(m.get("snow_hits_required", 6)))
	ice_hits_required = maxi(3, int(m.get("ice_hits_required", 5)))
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
	active_victim_pos = _snap_to_terrain(m["victim_pos"] as Vector3)
	active_truck_stop = _snap_to_terrain(m["truck_stop_pos"] as Vector3)

	# Persist Fisher-Yates deck immediately
	progress["mission_deck"] = m["next_deck"]
	progress["last_mission_id"] = m["last_mission_id"]
	MissionGenerator.save_progress(progress)

	# Ring Dispatch Desk computer (alert banner + procedural ringtone + desk beacon)
	_alert_blink_active = true
	_ring_cooldown = 0.05
	_show_sos_toast(
		active_victim_id,
		active_victim_caller,
		active_victim_sector,
		"INCOMING CALL — Sit at Dispatch Desk [F] or press [U] to answer!"
	)
	_show_alert("INCOMING AVALANCHE CALL · [F] DISPATCH DESK COMPUTER", Color(1.0, 0.38, 0.24), 10.0)
	_update_badge_ui()
	_refresh_board_preview()
	mission_changed.emit(m)
	mission_stage_changed.emit(rescue_stage, 0.0)
	print("[MissionManager] Avalanche Event RINGING: %s | %s (%s) | req snow=%d ice=%d | payout=%s" % [
		String(m["mission_key"]), active_victim_title, active_victim_sector,
		snow_hits_required, ice_hits_required, MissionGenerator.format_inr(int(m["reward_amount"]))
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
		rescue_stage = RescueStage.EXTRACTING
		if _victim_figure:
			_victim_figure.visible = false
		_update_stage_hud()
		_update_badge_ui()
		_show_alert("%s STABILIZED! RETURN TO HQ HELIPAD (-10, 36.8, -27)!" % active_victim_caller.to_upper(), Color(0.32, 0.96, 0.58), 6.5)
		mission_stage_changed.emit(rescue_stage, 1.0)
		_broadcast_mission_state()
		return {
			"ok": true,
			"status": "secured",
			"message": "%s stabilized and ready for helicopter extraction to HQ Helipad!" % active_victim_caller,
		}
	return {"ok": false, "status": "already_secured", "message": ""}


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
		return HQ_HELIPAD_POS
	if call_accepted:
		return active_victim_pos
	return dispatch_desk_pos


func get_minimap_objective() -> Dictionary:
	if not mission_active:
		return {"active": false, "pos": Vector3.ZERO, "label": "", "color": Color.WHITE, "stage": "IDLE"}
	if rescue_stage == RescueStage.RINGING and not call_accepted:
		return {
			"active": true,
			"pos": dispatch_desk_pos,
			"label": "HQ DESK [F]",
			"color": Color(1.0, 0.42, 0.24),
			"stage": "RINGING",
		}
	if victim_secured or rescue_stage == RescueStage.EXTRACTING:
		return {
			"active": true,
			"pos": HQ_HELIPAD_POS,
			"label": "HQ HELIPAD",
			"color": Color(0.32, 0.96, 0.62),
			"stage": "EXTRACTING",
		}
	return {
		"active": true,
		"pos": active_victim_pos,
		"label": active_victim_sector.to_upper(),
		"color": Color(1.0, 0.62, 0.18),
		"stage": _get_stage_name(),
	}


func get_active_stage_hud() -> Dictionary:
	if not mission_active or not call_accepted:
		return {"visible": false, "title": "", "progress": 0.0, "hint": ""}
	match rescue_stage:
		RescueStage.DIG_SNOW:
			return {"visible": true, "title": "Clearing Snow", "progress": snow_progress, "hint": "Use Snow Spade [LMB]"}
		RescueStage.BREAK_ICE:
			return {"visible": true, "title": "Breaking Ice/Debris", "progress": ice_progress, "hint": "Use Pickaxe / Sledge / Crowbar [LMB]"}
		RescueStage.STABILIZE_VICTIM:
			return {"visible": true, "title": "Victim Uncovered", "progress": 1.0, "hint": "Stabilize %s [E]/[F]" % active_victim_caller}
		RescueStage.EXTRACTING:
			return {"visible": true, "title": "Extract to HQ Helipad", "progress": 1.0, "hint": "Fly/return to (-10, 36.8, -27)"}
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
	dispatch_desk_pos = _snap_to_terrain(Vector3(10.0, 29.0, -44.0))
	_desk_root = Node3D.new()
	_desk_root.name = "HQDispatchDesk"
	_desk_root.position = dispatch_desk_pos
	add_child(_desk_root)

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.14, 0.16, 0.20)
	steel_mat.metallic = 0.70
	steel_mat.roughness = 0.42

	var top_mat := StandardMaterial3D.new()
	top_mat.albedo_color = Color(0.24, 0.22, 0.20)
	top_mat.roughness = 0.65

	_desk_screen_mat = StandardMaterial3D.new()
	_desk_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_desk_screen_mat.albedo_color = Color(0.20, 0.72, 0.92)

	_desk_beacon_mat = StandardMaterial3D.new()
	_desk_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_desk_beacon_mat.albedo_color = Color(0.35, 0.12, 0.10)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	_desk_root.add_child(body)

	# Desk tabletop + legs
	_add_desk_box(body, Vector3(0.0, 0.78, 0.0), Vector3(1.85, 0.08, 0.85), top_mat, true)
	for sx in [-0.82, 0.82]:
		_add_desk_box(body, Vector3(sx, 0.39, 0.0), Vector3(0.09, 0.78, 0.75), steel_mat, true)
	# Dual angled monitors
	for mx in [-0.36, 0.36]:
		_add_desk_box(body, Vector3(mx, 1.02, -0.22), Vector3(0.06, 0.24, 0.06), steel_mat, false)
		var mon := MeshInstance3D.new()
		var mb := BoxMesh.new()
		mb.size = Vector3(0.56, 0.34, 0.04)
		mb.material = _desk_screen_mat
		mon.mesh = mb
		mon.position = Vector3(mx, 1.18, -0.20)
		mon.rotation_degrees = Vector3(-8.0, -mx * 18.0, 0.0)
		_desk_root.add_child(mon)
	# Keyboard + radio handset
	_add_desk_box(body, Vector3(0.0, 0.84, 0.14), Vector3(0.46, 0.03, 0.16), steel_mat, false)
	# Desk chair
	_add_desk_box(body, Vector3(0.0, 0.45, 0.68), Vector3(0.52, 0.08, 0.50), steel_mat, true)
	_add_desk_box(body, Vector3(0.0, 0.76, 0.90), Vector3(0.48, 0.56, 0.08), steel_mat, false)

	# Emergency ring dome beacon
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.16
	sm.material = _desk_beacon_mat
	dome.mesh = sm
	dome.position = Vector3(0.76, 0.88, -0.20)
	_desk_root.add_child(dome)

	_desk_beacon_light = OmniLight3D.new()
	_desk_beacon_light.position = Vector3(0.76, 1.15, -0.15)
	_desk_beacon_light.light_color = Color(1.0, 0.28, 0.16)
	_desk_beacon_light.light_energy = 0.0
	_desk_beacon_light.omni_range = 7.5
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
	if rescue_stage != RescueStage.RINGING or not mission_active:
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

	# Trapped NPC figure wearing high-visibility orange rescue jacket
	_victim_figure = Node3D.new()
	_victim_figure.name = "TrappedVictim"
	_victim_figure.position = Vector3(0.0, 0.05, 0.0)
	_avalanche_site_root.add_child(_victim_figure)

	var jacket_mat := StandardMaterial3D.new()
	jacket_mat.albedo_color = Color(0.98, 0.34, 0.10)
	jacket_mat.roughness = 0.65
	var pants_mat := StandardMaterial3D.new()
	pants_mat.albedo_color = Color(0.14, 0.18, 0.24)
	pants_mat.roughness = 0.85
	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.86, 0.70, 0.58)

	var torso := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.26
	tm.height = 0.92
	tm.material = jacket_mat
	torso.mesh = tm
	torso.position = Vector3(0.0, 0.62, 0.0)
	torso.rotation_degrees = Vector3(68.0, 18.0, 0.0)
	_victim_figure.add_child(torso)

	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.19
	hm.height = 0.38
	hm.material = skin_mat
	head.mesh = hm
	head.position = Vector3(0.08, 0.86, 0.42)
	_victim_figure.add_child(head)

	var legs := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.42, 0.26, 0.65)
	lm.material = pants_mat
	legs.mesh = lm
	legs.position = Vector3(-0.04, 0.34, -0.35)
	_victim_figure.add_child(legs)

	# Layered snow mound (Stage 1: cleared with Spade)
	var snow_mat := StandardMaterial3D.new()
	snow_mat.albedo_color = Color(0.90, 0.94, 0.99)
	snow_mat.roughness = 0.90

	var mound_specs: Array[Dictionary] = [
		{"pos": Vector3(0.0, 0.65, 0.0), "size": Vector3(4.2, 1.85, 3.8)},
		{"pos": Vector3(-1.1, 0.42, 0.7), "size": Vector3(2.8, 1.25, 2.5)},
		{"pos": Vector3(1.15, 0.46, -0.6), "size": Vector3(2.9, 1.35, 2.6)},
		{"pos": Vector3(0.2, 0.95, -0.45), "size": Vector3(2.4, 1.45, 2.2)},
	]
	for ms in mound_specs:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var sz: Vector3 = ms["size"] as Vector3
		sm.radius = 0.5
		sm.height = 1.0
		sm.material = snow_mat
		mi.mesh = sm
		mi.scale = sz
		mi.position = ms["pos"] as Vector3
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
	if ResourceLoader.exists(DUST_SHADER_PATH):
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
	if _scenario_root:
		for ch in _scenario_root.get_children():
			ch.queue_free()
	_avalanche_site_root = null
	_flare_light = null
	_victim_figure = null
	_snow_mound_parts.clear()
	_ice_block_parts.clear()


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

	# Animate HQ Dispatch Desk screen & beacon
	_update_ring_audio(delta)
	if _desk_screen_mat and _desk_beacon_mat and _desk_beacon_light:
		if rescue_stage == RescueStage.RINGING and mission_active:
			var blink: bool = sin(_elapsed * 9.0) > 0.0
			_desk_screen_mat.albedo_color = Color(1.0, 0.28, 0.16) if blink else Color(0.95, 0.72, 0.18)
			_desk_beacon_mat.albedo_color = Color(1.0, 0.22, 0.12) if blink else Color(0.35, 0.08, 0.05)
			_desk_beacon_light.light_energy = 6.5 if blink else 0.8
			if _alert_banner and _alert_blink_active:
				_alert_banner.visible = true
				_alert_lbl.text = "INCOMING AVALANCHE CALL · [F] DISPATCH DESK COMPUTER"
				var bcol: Color = Color(1.0, 0.30, 0.18) if blink else Color(1.0, 0.72, 0.18)
				_alert_banner.add_theme_stylebox_override("panel", _make_box(Color(0.08, 0.06, 0.08, 0.94), bcol, 18, 7, 2, 999))
		elif mission_active and call_accepted:
			_desk_screen_mat.albedo_color = Color(0.24, 0.92, 0.56)
			_desk_beacon_mat.albedo_color = Color(0.20, 0.65, 0.40)
			_desk_beacon_light.light_energy = 1.2
		else:
			_desk_screen_mat.albedo_color = Color(0.20, 0.72, 0.92)
			_desk_beacon_mat.albedo_color = Color(0.25, 0.10, 0.10)
			_desk_beacon_light.light_energy = 0.0

	if _flare_light:
		var pulse: float = 0.65 + 0.35 * sin(_elapsed * 4.5)
		_flare_light.light_energy = 4.2 + pulse * 3.0

	# Auto-escalating event timer when idle (host-authoritative in multiplayer)
	if not mission_active:
		if not _is_multiplayer_active() or _is_multiplayer_host():
			next_event_timer -= delta
			if next_event_timer <= 0.0:
				trigger_avalanche_event()
		return

	mission_elapsed += delta
	time_remaining -= delta
	if time_remaining <= 0.0:
		if _is_multiplayer_active() and not _is_multiplayer_host():
			time_remaining = 0.0
		else:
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

	var pos: Vector3 = _get_actor_pos()
	if victim_secured or rescue_stage == RescueStage.EXTRACTING:
		# Complete mission when returning victim to HQ Helipad (-10, 36.8, -27)
		var horiz_dist: float = Vector2(pos.x - HQ_HELIPAD_POS.x, pos.z - HQ_HELIPAD_POS.z).length()
		var full_dist: float = pos.distance_to(HQ_HELIPAD_POS)
		if horiz_dist <= 18.0 or full_dist <= 22.0:
			_complete_current_victim()
			return
		if _badge_dist_lbl:
			_badge_dist_lbl.text = "%.0fm · HQ HELIPAD" % full_dist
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
			_badge_dist_lbl.text = "%.0fm · DESK [F]" % pos.distance_to(dispatch_desk_pos)

	if _badge_timer_lbl:
		var mins: int = int(time_remaining) / 60
		var secs: int = int(time_remaining) % 60
		_badge_timer_lbl.text = "%02d:%02d" % [mins, secs]
		_badge_timer_lbl.add_theme_color_override(
			"font_color",
			Color(1.0, 0.35, 0.30) if time_remaining < 35.0 else Color(0.95, 0.96, 0.98)
		)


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
	_board_accept_btn.text = "Accept Call"
	_board_accept_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_accept_btn.custom_minimum_size = Vector2(0, 38)
	RescueUITheme.style_rounded_button(_board_accept_btn, true, RescueUITheme.ACCENT_PRIMARY, 12)
	_board_accept_btn.pressed.connect(func() -> void: accept_incoming_call())
	btn_row.add_child(_board_accept_btn)

	_board_forward_btn = Button.new()
	_board_forward_btn.text = "Forward to Field Team"
	_board_forward_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_forward_btn.custom_minimum_size = Vector2(0, 38)
	RescueUITheme.style_rounded_button(_board_forward_btn, false, RescueUITheme.ACCENT_CYAN, 11)
	_board_forward_btn.pressed.connect(func() -> void: forward_call_to_field_team())
	btn_row.add_child(_board_forward_btn)

	_board_standup_btn = Button.new()
	_board_standup_btn.text = "Stand Up & Deploy"
	_board_standup_btn.custom_minimum_size = Vector2(150, 38)
	RescueUITheme.style_rounded_button(_board_standup_btn, false, RescueUITheme.ACCENT_AMBER, 11)
	_board_standup_btn.pressed.connect(func() -> void: toggle_dispatch_board(false))
	btn_row.add_child(_board_standup_btn)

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
	var path: String = "res://assets/missions/previews/%s_%s.png" % [mid, suffix]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _update_badge_ui() -> void:
	if _badge_wave_lbl == null:
		return
	_clear_row(_badge_mods_row)
	if not mission_active:
		var completed: int = int(progress.get("completed_missions", 0))
		var next_lvl: int = completed + 1
		var next_wave: int = int(floor(float(completed) / 10.0)) + 1
		_badge_wave_lbl.text = "WAVE %d  ·  MONITORING  ·  LVL %d  ·  EARNED %s" % [
			next_wave, next_lvl, MissionGenerator.format_inr(int(progress.get("total_earnings", 0)))
		]
		_badge_reward_lbl.text = "[F] DESK  ·  [U] COMPUTER"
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
		_add_chip(_badge_mods_row, "AVALANCHE RESCUE", Color(1.0, 0.62, 0.24))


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
		_board_accept_btn.text = "Call Accepted" if call_accepted else "Accept Call"
		_board_forward_btn.disabled = call_forwarded
		_board_forward_btn.text = "Brief Forwarded" if call_forwarded else "Forward to Field Team"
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
		_board_forward_btn.disabled = true
		_board_forward_btn.text = "Forward to Field Team"


func _show_sos_toast(mid: String, caller: String, sector: String, msg: String) -> void:
	if _sos_toast == null:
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
		"stage": rescue_stage,
		"call_accepted": call_accepted,
		"call_forwarded": call_forwarded,
		"victim_secured": victim_secured,
		"snow_progress": snow_progress,
		"ice_progress": ice_progress,
		"time_remaining": time_remaining,
		"active_stage_idx": active_stage_idx,
		"mission_key": String(active_mission.get("mission_key", "")),
		"victim_pos": [active_victim_pos.x, active_victim_pos.y, active_victim_pos.z],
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
	mission_active = true
	call_accepted = false
	call_forwarded = false
	victim_secured = false
	avalanche_triggered = false
	rescue_stage = RescueStage.RINGING
	active_stage_idx = 1
	snow_progress = 0.0
	ice_progress = 0.0
	snow_hits_required = maxi(3, int(m.get("snow_hits_required", 6)))
	ice_hits_required = maxi(3, int(m.get("ice_hits_required", 5)))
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
	active_victim_pos = _snap_to_terrain(_deserialize_vec3(m.get("victim_pos", Vector3.ZERO)))
	active_truck_stop = _snap_to_terrain(_deserialize_vec3(m.get("truck_stop_pos", Vector3.ZERO)))

	_alert_blink_active = true
	_ring_cooldown = 0.05
	_show_sos_toast(
		active_victim_id,
		active_victim_caller,
		active_victim_sector,
		"INCOMING CALL — Receptionist [F] Dispatch Desk to answer!"
	)
	_show_alert("INCOMING AVALANCHE CALL · [F] DISPATCH DESK COMPUTER", Color(1.0, 0.38, 0.24), 10.0)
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
			if (not mission_active) and not m_dict.is_empty():
				_apply_incoming_mission_local(m_dict)
			if not call_accepted:
				_accept_incoming_call_local()
			call_forwarded = true
			_refresh_board_preview()
			var tools_str: String = _format_recommended_tools()
			_show_alert("DISPATCH BRIEF FORWARDED · %s · TOOLS: %s" % [
				active_victim_sector.to_upper(), tools_str
			], Color(0.38, 0.86, 1.0), 5.5)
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
