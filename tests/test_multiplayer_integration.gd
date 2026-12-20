extends SceneTree

## Black-box Gate 1 Multiplayer, Role-Locking, Name-Tag & WebGL Integration Test Suite.
## Designed to run headless via:
##   godot --headless --path <repo> --script res://tests/test_multiplayer_integration.gd
## Expects aws/local_ws_test.py running on ws://127.0.0.1:8765 (or starts/stops nothing itself).

const WS_URL := "ws://127.0.0.1:8765"

const GAME_STATE_SCRIPT := preload("res://scripts/game_state.gd")
const CURSOR_GUARD_SCRIPT := preload("res://scripts/cursor_guard.gd")
const NETWORK_MANAGER_SCRIPT := preload("res://scripts/network_manager.gd")
const REMOTE_PLAYER_SCRIPT := preload("res://scripts/remote_player.gd")
const WORLD_NAME_TAG_SCRIPT := preload("res://scripts/world_name_tag.gd")
const HUD_MINIMAP_SCRIPT := preload("res://scripts/hud_minimap.gd")
const RESCUE_AI_NPC_SCRIPT := preload("res://scripts/rescue_ai_npc.gd")
const ATMOSPHERE_FX_SCRIPT := preload("res://scripts/atmosphere_fx.gd")
const WORLD_POPULATION_SCRIPT := preload("res://scripts/world_population.gd")
const HQ_OFFICE_LIFE_SCRIPT := preload("res://scripts/hq_office_life.gd")
const DAY_NIGHT_SCRIPT := preload("res://scripts/day_night_system.gd")
const MISSION_MANAGER_SCRIPT := preload("res://scripts/mission_manager.gd")

const MAIN_SCENE := preload("res://scenes/main.tscn")
const FPS_PLAYER_SCENE := preload("res://scenes/fps_player.tscn")
const RESCUE_HELI_SCENE := preload("res://scenes/RescueHeli.tscn")


class IsolatedNetworkClient extends "res://scripts/network_manager.gd":
	var custom_game_state: Node = null

	func _get_game_state() -> Node:
		return custom_game_state


var _passed: int = 0
var _failed: int = 0
var _current_test: String = ""
var _current_failed: bool = false

var _gs: Node = null
var _cg: Node = null
var _nm: Node = null
var _orig_ws_endpoint: String = "ws://127.0.0.1:8765"


func _initialize() -> void:
	call_deferred("_run")


func _ensure_autoloads() -> void:
	_gs = root.get_node_or_null("GameState")
	if _gs == null:
		_gs = GAME_STATE_SCRIPT.new()
		_gs.name = "GameState"
		root.add_child(_gs)
	_orig_ws_endpoint = String(_gs.get("ws_endpoint"))

	_cg = root.get_node_or_null("CursorGuard")
	if _cg == null:
		_cg = CURSOR_GUARD_SCRIPT.new()
		_cg.name = "CursorGuard"
		root.add_child(_cg)

	_nm = root.get_node_or_null("NetworkManager")
	if _nm == null:
		_nm = NETWORK_MANAGER_SCRIPT.new()
		_nm.name = "NetworkManager"
		root.add_child(_nm)


func _run() -> void:
	_ensure_autoloads()
	await process_frame
	await physics_frame

	var tests: Array[String] = [
		"test_01_gamestate_role_model_locks",
		"test_02_main_menu_and_lobby_ui_contract",
		"test_03_in_game_keys_1_2_never_swap_character_model",
		"test_04_name_tags_zero_npcs_and_multiplayer_only_player",
		"test_05_live_2_client_ws_lobby_sync_and_solo_fallback",
		"test_06_webgl_runtime_caps_and_particle_halving",
		"test_07_game_world_scene_runtime_if_autoload_available",
	]

	for tname in tests:
		_current_test = tname
		_current_failed = false
		print("[RUN ] %s" % tname)
		await call(tname)
		await _release_test_keys()
		if _current_failed:
			_failed += 1
			print("[FAIL] %s" % tname)
		else:
			_passed += 1
			print("[PASS] %s" % tname)

	# Restore persisted ws_endpoint setting
	if is_instance_valid(_gs) and _gs.has_method("save_ws_endpoint"):
		_gs.call("save_ws_endpoint", _orig_ws_endpoint)

	for _i in range(4):
		await process_frame

	var total := _passed + _failed
	print("========================================")
	print("MULTIPLAYER INTEGRATION SUMMARY: %d/%d passed, %d failed" % [_passed, total, _failed])
	print("========================================")
	quit(0 if _failed == 0 else 1)


# ---------------------------------------------------------------------------
# Assertions & Helpers
# ---------------------------------------------------------------------------

func _fail(msg: String) -> void:
	_current_failed = true
	printerr("  ASSERTION FAILED (%s): %s" % [_current_test, msg])


func _assert_true(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
		return false
	return true


func _assert_false(cond: bool, msg: String) -> bool:
	if cond:
		_fail(msg)
		return false
	return true


func _assert_eq(actual: Variant, expected: Variant, label: String) -> bool:
	if actual != expected:
		_fail("%s: expected '%s', got '%s'" % [label, str(expected), str(actual)])
		return false
	return true


func _step_frames(count: int) -> void:
	for _i in range(count):
		await process_frame
		await physics_frame


func _send_key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	ev.echo = false
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _release_test_keys() -> void:
	for k in [KEY_1, KEY_2, KEY_3, KEY_F7, KEY_F8, KEY_W, KEY_A, KEY_S, KEY_D, KEY_ESCAPE]:
		if Input.is_key_pressed(k):
			_send_key(k, false)
	Input.flush_buffered_events()
	await process_frame


func _cleanup_node(node: Node) -> void:
	if is_instance_valid(node):
		if node.get_parent():
			node.get_parent().remove_child(node)
		node.queue_free()
	await process_frame
	await process_frame


func _wait_until(pred: Callable, timeout_sec: float = 4.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await process_frame
	return bool(pred.call())


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

func test_01_gamestate_role_model_locks() -> void:
	_gs.call("reset_multiplayer_session")
	var rec_path := String(_gs.call("get_locked_model_path", "receptionist"))
	var res_path := String(_gs.call("get_locked_model_path", "rescuer"))
	_assert_true(rec_path.ends_with("Business Man.glb"), "Receptionist model must end with Business Man.glb (got %s)" % rec_path)
	_assert_true(res_path.ends_with("Swat.glb"), "Rescuer model must end with Swat.glb (got %s)" % res_path)

	_gs.call("set_multiplayer_role", "receptionist")
	_assert_eq(_gs.get("player_role"), "receptionist", "player_role")
	_assert_eq(_gs.get("selected_role"), "Receptionist", "selected_role")
	_assert_true(String(_gs.get("selected_character_model")).ends_with("Business Man.glb"), "selected_character_model receptionist")
	_assert_false(bool(_gs.get("can_handle_all_weaponry")), "receptionist weaponry flag")

	_gs.call("set_multiplayer_role", "rescuer")
	_assert_eq(_gs.get("player_role"), "rescuer", "player_role")
	_assert_eq(_gs.get("selected_role"), "Rescuer", "selected_role")
	_assert_true(String(_gs.get("selected_character_model")).ends_with("Swat.glb"), "selected_character_model rescuer")
	_assert_true(bool(_gs.get("can_handle_all_weaponry")), "rescuer weaponry flag")

	_gs.call("save_ws_endpoint", "ws://127.0.0.1:8765")
	_assert_eq(String(_gs.call("load_ws_endpoint")), "ws://127.0.0.1:8765", "load_ws_endpoint")


func test_02_main_menu_and_lobby_ui_contract() -> void:
	_gs.call("reset_multiplayer_session")
	var main_inst := MAIN_SCENE.instantiate()
	_assert_true(main_inst != null, "main.tscn must instantiate")
	root.add_child(main_inst)
	await _step_frames(4)

	var mm := main_inst.get_node_or_null("MenuUI/MenuManager")
	_assert_true(mm != null, "main.tscn must contain MenuUI/MenuManager")

	# Verify How To Play does not advertise [1] SWAT / [2] Businessman character swapping
	var panels: Dictionary = mm.get("_panels") as Dictionary
	var htp_panel: Control = panels.get(3) as Control # Screen.HOW_TO_PLAY = 3
	_assert_true(htp_panel != null, "HOW_TO_PLAY panel exists")
	if htp_panel:
		var lbls := htp_panel.find_children("*", "Label", true, false)
		var full_txt := ""
		for l in lbls:
			full_txt += (l as Label).text + "\n"
		_assert_false("[1] SWAT" in full_txt, "HOW_TO_PLAY must not reference [1] SWAT model swap")
		_assert_true("Receptionist" in full_txt and "Rescuer" in full_txt, "HOW_TO_PLAY must describe Receptionist & Rescuer roles")

	# Verify 4 lobby slot buttons: 1 Receptionist + 3 Rescuers
	var slot_defs: Array = mm.get("SLOT_DEFS") as Array
	_assert_eq(slot_defs.size(), 4, "Lobby must define 4 role slots")
	var rec_slots := 0
	var res_slots := 0
	for sd in slot_defs:
		if String(sd.get("role", "")) == "receptionist":
			rec_slots += 1
		elif String(sd.get("role", "")) == "rescuer":
			res_slots += 1
	_assert_eq(rec_slots, 1, "Max 1 Receptionist slot")
	_assert_eq(res_slots, 3, "Max 3 Rescuer slots")

	# Non-host Start Mission disabled; Host Start Mission enabled
	_gs.set("player_id", "p2")
	_gs.set("is_host", false)
	_gs.set("room_code", "ABCD")
	_gs.set("lobby_players", {
		"p1": {"player_id": "p1", "name": "Alice", "role": "receptionist", "slot": 0, "is_host": true},
		"p2": {"player_id": "p2", "name": "Bob", "role": "rescuer", "slot": 1, "is_host": false},
	})
	mm.call("_refresh_lobby_ui")
	var start_btn := mm.get("_lobby_start_btn") as Button
	_assert_true(start_btn != null and start_btn.disabled, "Non-host START MISSION must be disabled")
	_gs.set("is_host", true)
	mm.call("_refresh_lobby_ui")
	_assert_false(start_btn.disabled, "Host START MISSION must be enabled")

	_gs.call("reset_multiplayer_session")
	await _cleanup_node(main_inst)


func test_03_in_game_keys_1_2_never_swap_character_model() -> void:
	for role_pair in [["receptionist", "Business Man.glb"], ["rescuer", "Swat.glb"]]:
		var role_name: String = role_pair[0]
		var expected_glb: String = role_pair[1]
		_gs.call("reset_multiplayer_session")
		_gs.set("multiplayer_active", true)
		_gs.set("display_name", "Tester")
		_gs.call("set_multiplayer_role", role_name)

		var root3d := Node3D.new()
		root3d.name = "ModelLockArena_" + role_name
		var floor_body := StaticBody3D.new()
		var col := CollisionShape3D.new()
		col.shape = WorldBoundaryShape3D.new()
		floor_body.add_child(col)
		root3d.add_child(floor_body)

		var player := FPS_PLAYER_SCENE.instantiate() as CharacterBody3D
		player.position = Vector3(0.0, 0.05, 0.0)
		root3d.add_child(player)
		root.add_child(root3d)
		await _step_frames(6)

		var cm := player.get_node_or_null("VisualPivot/CharacterModel") as Node3D
		_assert_true(cm != null, "CharacterModel must exist for %s" % role_name)
		if cm:
			_assert_true(String(cm.scene_file_path).ends_with(expected_glb), "Initial model for %s must be %s (got %s)" % [role_name, expected_glb, cm.scene_file_path])

		# Press 1, 2, F7, F8 — character model MUST remain locked
		for key in [KEY_1, KEY_2, KEY_F7, KEY_F8]:
			_send_key(key, true)
			await _step_frames(2)
			_send_key(key, false)
			await _step_frames(2)

		var cm_after := player.get_node_or_null("VisualPivot/CharacterModel") as Node3D
		_assert_true(cm_after != null and String(cm_after.scene_file_path).ends_with(expected_glb), "Keys 1/2/F7/F8 must NOT swap %s model (got %s)" % [role_name, cm_after.scene_file_path if cm_after else "null"])
		_assert_false(player.has_method("set_character_model"), "fps_player must not expose in-game character swapping")

		await _cleanup_node(root3d)

	_gs.call("reset_multiplayer_session")


func test_04_name_tags_zero_npcs_and_multiplayer_only_player() -> void:
	# 1. Default WorldNameTag / NPC-style configure() stays hidden
	var npc_tag := WORLD_NAME_TAG_SCRIPT.new() as Node3D
	root.add_child(npc_tag)
	npc_tag.call("configure", "SWAT Lead", "Patrol", Color.WHITE)
	await _step_frames(2)
	_assert_false(npc_tag.visible, "Default WorldNameTag.configure() must stay hidden")
	_assert_false(bool(npc_tag.get("is_player_tag")), "Default WorldNameTag.is_player_tag must be false")
	await _cleanup_node(npc_tag)

	# 2. RescueAINpc spawns zero name tags / Label3Ds
	var npc := RESCUE_AI_NPC_SCRIPT.new() as Node3D
	npc.set("model_path", "res://assets/models/characters/Swat.glb")
	root.add_child(npc)
	npc.call("setup", null)
	await _step_frames(3)
	var npc_labels := npc.find_children("*", "Label3D", true, false)
	_assert_eq(npc_labels.size(), 0, "NPC must have zero Label3D name tags")
	await _cleanup_node(npc)

	# 3. Solo player has hidden WorldNameTag
	_gs.call("reset_multiplayer_session")
	_gs.set("multiplayer_active", false)
	var arena := Node3D.new()
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 2.0, 4.0)
	arena.add_child(cam)
	var player := FPS_PLAYER_SCENE.instantiate() as CharacterBody3D
	arena.add_child(player)
	root.add_child(arena)
	await _step_frames(4)

	var ptag := player.get_node_or_null("WorldNameTag") as Node3D
	_assert_true(ptag != null, "Player has WorldNameTag node")
	_assert_false(ptag.visible, "Solo player WorldNameTag must be hidden")
	_assert_false(bool(ptag.get("is_player_tag")), "Solo player is_player_tag must be false")

	# 4. Multiplayer player tag: always visible, no_depth_test=true, distance fade disabled
	_gs.set("multiplayer_active", true)
	_gs.set("display_name", "Alice")
	_gs.call("set_multiplayer_role", "receptionist")
	player.call("refresh_name_tag")
	await _step_frames(4)

	_assert_true(ptag.visible, "Multiplayer player WorldNameTag must be visible")
	_assert_true(bool(ptag.get("is_player_tag")), "Multiplayer is_player_tag must be true")
	_assert_true(bool(ptag.get("always_through_walls")), "Multiplayer always_through_walls must be true")
	_assert_true(bool(ptag.get("disable_distance_fade")), "Multiplayer disable_distance_fade must be true")

	var bg_sprite := ptag.get("_bg_sprite") as Sprite3D
	var title_lbl := ptag.get("_title_lbl") as Label3D
	_assert_true(bg_sprite != null and bg_sprite.no_depth_test, "WorldNameTag _bg_sprite must have no_depth_test=true")
	_assert_true(title_lbl != null and title_lbl.no_depth_test, "WorldNameTag _title_lbl must have no_depth_test=true")
	if title_lbl:
		_assert_eq(title_lbl.text, "Alice [Receptionist]", "Multiplayer tag text")
		_assert_true(title_lbl.render_priority >= 20, "WorldNameTag _title_lbl high render_priority")

	# Simulate 250m camera distance -> tag must remain visible with full alpha
	cam.current = true
	cam.global_position = Vector3(0.0, 2.0, 250.0)
	await _step_frames(8)
	_assert_true(ptag.visible, "WorldNameTag must stay visible at 250m")
	if title_lbl:
		_assert_true(title_lbl.modulate.a > 0.98, "WorldNameTag alpha must not fade at 250m (got %.2f)" % title_lbl.modulate.a)

	_gs.call("reset_multiplayer_session")
	await _cleanup_node(arena)


func test_05_live_2_client_ws_lobby_sync_and_solo_fallback() -> void:
	_gs.call("reset_multiplayer_session")

	# Isolated GameState for Client B so Client A's /root/GameState stays authoritative for A
	var gs_b: Node = GAME_STATE_SCRIPT.new()
	gs_b.name = "GameState_B"
	root.add_child(gs_b)

	var nm_b := IsolatedNetworkClient.new()
	nm_b.name = "NetworkManager_B"
	nm_b.custom_game_state = gs_b
	root.add_child(nm_b)

	# Event trackers
	var ev := {
		"a_created": false,
		"a_room": "",
		"a_pid": "",
		"b_joined": false,
		"b_pid": "",
		"a_lobby_count": 0,
		"b_role_err": "",
		"a_started": false,
		"b_started": false,
		"a_remote_state": {},
		"b_dispatch_events": [],
		"a_heli_states": [],
		"a_mission_states": [],
		"a_mission_complete": {},
		"a_conn_failed": "",
		"a_remote_left": [],
	}

	_nm.room_created.connect(func(rc: String, pid: String, players: Dictionary):
		ev["a_created"] = true
		ev["a_room"] = rc
		ev["a_pid"] = pid
		ev["a_lobby_count"] = players.size()
	)
	_nm.lobby_updated.connect(func(players: Dictionary):
		ev["a_lobby_count"] = players.size()
	)
	_nm.game_started.connect(func(_p: Dictionary):
		ev["a_started"] = true
	)
	_nm.remote_player_updated.connect(func(_pid: String, st: Dictionary):
		ev["a_remote_state"] = st
	)
	_nm.heli_synced.connect(func(hs: Dictionary):
		(ev["a_heli_states"] as Array).append(hs)
	)
	_nm.mission_synced.connect(func(ms: Dictionary):
		(ev["a_mission_states"] as Array).append(ms)
	)
	_nm.mission_completed_synced.connect(func(mc: Dictionary):
		ev["a_mission_complete"] = mc
	)
	_nm.connection_failed.connect(func(reason: String):
		ev["a_conn_failed"] = reason
	)
	_nm.remote_player_left.connect(func(pid: String):
		(ev["a_remote_left"] as Array).append(pid)
	)

	nm_b.room_joined.connect(func(_rc: String, pid: String, _players: Dictionary):
		ev["b_joined"] = true
		ev["b_pid"] = pid
	)
	nm_b.server_error.connect(func(code: String, _msg: String):
		ev["b_role_err"] = code
	)
	nm_b.game_started.connect(func(_p: Dictionary):
		ev["b_started"] = true
	)
	nm_b.dispatch_synced.connect(func(d: Dictionary):
		(ev["b_dispatch_events"] as Array).append(d)
	)

	# 1. Client A creates room
	_nm.call("connect_and_create_room", WS_URL, "Alice", "GATE")
	var ok_create := await _wait_until(func(): return bool(ev["a_created"]), 4.0)
	_assert_true(ok_create, "Client A must receive room_created from %s" % WS_URL)
	if not ok_create:
		_nm.call("disconnect_from_server", false)
		nm_b.call("disconnect_from_server", false)
		await _cleanup_node(nm_b)
		await _cleanup_node(gs_b)
		return

	_assert_eq(_gs.get("player_role"), "receptionist", "Host starts in slot 0 receptionist")
	_assert_true(bool(_gs.get("is_host")), "Client A is_host")

	# 2. Client B joins room
	var room_code: String = String(ev["a_room"])
	nm_b.call("connect_and_join_room", WS_URL, room_code, "Bob")
	var ok_join := await _wait_until(func(): return bool(ev["b_joined"]) and int(ev["a_lobby_count"]) == 2, 4.0)
	_assert_true(ok_join, "Client B must join room %s and trigger lobby_updated" % room_code)
	_assert_eq(gs_b.get("player_role"), "rescuer", "Joiner assigned rescuer")

	# 3. Max 1 Receptionist enforcement: Client B attempts to claim Slot 0 -> ROLE_TAKEN
	nm_b.call("claim_role", "receptionist", 0)
	var ok_err := await _wait_until(func(): return String(ev["b_role_err"]) == "ROLE_TAKEN", 3.0)
	_assert_true(ok_err, "Claiming occupied Receptionist slot 0 must return ROLE_TAKEN")
	_assert_true(bool(nm_b.call("is_ws_connected")), "Socket must stay connected after non-fatal ROLE_TAKEN")

	# Client B claims valid Rescuer slot 2
	nm_b.call("claim_role", "rescuer", 2)
	var ok_slot2 := await _wait_until(func():
		var lp: Dictionary = _gs.get("lobby_players") as Dictionary
		return lp.has(ev["b_pid"]) and int((lp[ev["b_pid"]] as Dictionary).get("slot", -1)) == 2
	, 3.0)
	_assert_true(ok_slot2, "Client B valid claim_role to slot 2 must sync to lobby_players")

	# 4. Host Client A starts game
	_nm.call("start_game", {"wave": 1})
	var ok_start := await _wait_until(func(): return bool(ev["a_started"]) and bool(ev["b_started"]), 3.0)
	_assert_true(ok_start, "Both clients must receive game_started")
	_assert_true(bool(_gs.get("multiplayer_active")), "GameState.multiplayer_active must be true after game_started")

	# 5. RemotePlayer spawning & interpolation + HudMinimap teammate pins
	var sync_arena := Node3D.new()
	sync_arena.name = "SyncArena"
	root.add_child(sync_arena)

	var rp := REMOTE_PLAYER_SCRIPT.new() as Node3D
	sync_arena.add_child(rp)
	rp.call("setup", String(ev["b_pid"]), "Bob", "rescuer")
	rp.global_position = Vector3(14.5, 30.0, -34.5)
	var rp_model := rp.get_node_or_null("CharacterModel") as Node3D
	_assert_true(rp_model != null and String(rp_model.scene_file_path).ends_with("Swat.glb"), "RemotePlayer rescuer model must be Swat.glb")
	var rp_tag := rp.get_node_or_null("WorldNameTag") as Node3D
	_assert_true(rp_tag != null and rp_tag.visible and bool(rp_tag.get("disable_distance_fade")), "RemotePlayer WorldNameTag must be visible without distance fade")

	nm_b.call("send_player_state", {
		"pos": Vector3(22.0, 30.0, -35.0),
		"yaw": 1.25,
		"pitch": 0.0,
		"anim_state": "run",
		"blend": Vector2(0.0, 1.0),
		"equipped_item": "spade",
		"in_vehicle": "",
		"seat_idx": 0,
		"rappelling": false,
		"rope_length": 0.0,
	}, true)
	var ok_ps := await _wait_until(func(): return not (ev["a_remote_state"] as Dictionary).is_empty(), 3.0)
	_assert_true(ok_ps, "Client A must receive remote_player_updated from Client B")
	rp.call("apply_network_state", ev["a_remote_state"])
	await _step_frames(15)
	var rp_pos: Vector3 = rp.call("get_world_position")
	_assert_true(rp_pos.distance_to(Vector3(22.0, 30.0, -35.0)) < 1.5, "RemotePlayer must smoothly interpolate toward target pos (dist=%.2f)" % rp_pos.distance_to(Vector3(22.0, 30.0, -35.0)))

	# HudMinimap teammate tracking
	var focus_node := Node3D.new()
	focus_node.position = Vector3(15.0, 30.0, -34.0)
	sync_arena.add_child(focus_node)
	var minimap := HUD_MINIMAP_SCRIPT.new() as CanvasLayer
	sync_arena.add_child(minimap)
	minimap.call("setup", focus_node, null, null, null)
	minimap.call("set_remote_players", {String(ev["b_pid"]): rp})
	_assert_eq(int(minimap.call("get_remote_player_count")), 1, "HudMinimap must track 1 remote teammate")
	await _step_frames(2)
	minimap.call("toggle_expand")
	await _step_frames(2)

	# 6. dispatch_event -> MissionManager sync
	var dn := DAY_NIGHT_SCRIPT.new()
	sync_arena.add_child(dn)
	var mmgr := MISSION_MANAGER_SCRIPT.new()
	sync_arena.add_child(mmgr)
	mmgr.call("setup", focus_node, null, dn, null, null, null)

	var test_mission := {
		"mission_key": "M01",
		"primary_id": "M01",
		"title": "Avalanche Ridge",
		"clue_area": "North Peak",
		"fallback_caller": "Hiker Maya",
		"call_transcript": "Trapped by avalanche!",
		"world_pos": Vector3(120.5, 45.0, -310.0),
		"victim_pos": Vector3(120.5, 45.0, -310.0),
		"truck_stop_pos": Vector3(105.0, 42.0, -295.0),
		"time_limit_sec": 220.0,
		"snow_hits_required": 5,
		"ice_hits_required": 4,
		"reward_amount": 15000,
	}
	_nm.call("send_dispatch_event", "incoming_call", test_mission)
	_nm.call("send_dispatch_event", "accept_call", test_mission)
	_nm.call("send_dispatch_event", "forward_call", test_mission)
	var ok_disp := await _wait_until(func(): return (ev["b_dispatch_events"] as Array).size() >= 3, 3.0)
	_assert_true(ok_disp, "Client B must receive all 3 dispatch_event packets")
	for dev in (ev["b_dispatch_events"] as Array):
		mmgr.call("apply_remote_dispatch_event", dev)
	_assert_true(bool(mmgr.get("mission_active")), "MissionManager active after remote dispatch")
	_assert_true(bool(mmgr.get("call_accepted")), "MissionManager call_accepted synced")
	_assert_true(bool(mmgr.get("call_forwarded")), "MissionManager call_forwarded synced")
	var vpos: Vector3 = mmgr.get("active_victim_pos") as Vector3
	_assert_true(absf(vpos.x - 120.5) < 0.1 and absf(vpos.z + 310.0) < 0.1, "MissionManager deserialized victim_pos Vector3 (got %s)" % str(vpos))

	# 7. heli_state (seats, crew rope, luggage) -> RescueHeli sync
	var heli := RESCUE_HELI_SCENE.instantiate() as RigidBody3D
	sync_arena.add_child(heli)
	await _step_frames(2)
	heli.call("set_local_player_id", String(ev["a_pid"]))

	nm_b.call("send_heli_state", {"scope": "seats", "seats": {"0": String(ev["b_pid"]), "1": "", "2": ""}}, true)
	nm_b.call("send_heli_state", {"scope": "crew", "rope_deployed": true, "rope_length": 16.5, "victim_attached": true, "victim_name": "Hiker Maya"}, true)
	nm_b.call("send_heli_state", {"scope": "luggage", "luggage": ["spade", "medkit", "", "", "", "", "", ""]}, true)
	var ok_heli := await _wait_until(func(): return (ev["a_heli_states"] as Array).size() >= 3, 3.0)
	_assert_true(ok_heli, "Client A must receive all 3 scoped heli_state packets")
	for hst in (ev["a_heli_states"] as Array):
		heli.call("apply_remote_heli_state", hst)
	_assert_true(heli.freeze, "RescueHeli freezes locally when remote peer holds Seat 0")
	_assert_true(bool(heli.get("rope_deployed")), "RescueHeli rope_deployed synced")
	_assert_true(absf(float(heli.get("rope_length")) - 16.5) < 0.05, "RescueHeli rope_length synced")
	_assert_true(bool(heli.get("victim_attached")), "RescueHeli victim_attached synced")
	var lug: Array = heli.get("luggage_slots") as Array
	_assert_eq(String(lug[0]), "spade", "RescueHeli luggage slot 0 synced")
	_assert_eq(String(lug[1]), "medkit", "RescueHeli luggage slot 1 synced")
	_assert_true(bool(heli.call("can_board_multiplayer")), "Open crew seats allow boarding")
	_assert_true(bool(heli.call("prepare_local_boarding")), "Local player boards open Seat 1 without stealing Seat 0")
	_assert_eq(int(heli.get("current_seat")), 1, "Local player assigned Seat 1 when Seat 0 occupied")

	# 8. mission_state & mission_complete sync
	nm_b.call("send_mission_state", {
		"active": true,
		"stage": 3,
		"call_accepted": true,
		"call_forwarded": true,
		"victim_secured": false,
		"snow_progress": 1.0,
		"ice_progress": 0.6,
		"time_remaining": 175.0,
		"mission_key": "M01",
		"victim_pos": [120.5, 45.0, -310.0],
	})
	var ok_ms := await _wait_until(func(): return (ev["a_mission_states"] as Array).size() >= 1, 3.0)
	_assert_true(ok_ms, "Client A must receive mission_state")
	mmgr.call("apply_remote_mission_state", (ev["a_mission_states"] as Array)[0])
	_assert_eq(int(mmgr.get("rescue_stage")), 3, "MissionManager rescue_stage synced to BREAK_ICE (3)")
	_assert_true(absf(float(mmgr.get("ice_progress")) - 0.6) < 0.01, "MissionManager ice_progress synced")

	nm_b.call("send_mission_complete", {
		"wave": 1,
		"mission_key": "M01",
		"title": "Avalanche Ridge",
		"sector": "North Peak",
		"elapsed_sec": 62.0,
		"reward": 15000,
		"completed_missions": 1,
		"total_earnings": 15000,
		"team_players": [],
	})
	var ok_mc := await _wait_until(func(): return not (ev["a_mission_complete"] as Dictionary).is_empty(), 3.0)
	_assert_true(ok_mc, "Client A must receive mission_completed_synced")
	mmgr.call("apply_remote_mission_complete", ev["a_mission_complete"])
	_assert_false(bool(mmgr.get("mission_active")), "MissionManager resets mission_active after mission_complete")

	# 9. Client B disconnects -> remote_player_left + RescueHeli seat released
	nm_b.call("disconnect_from_server", false)
	var ok_left := await _wait_until(func(): return String(ev["b_pid"]) in (ev["a_remote_left"] as Array), 3.0)
	_assert_true(ok_left, "Client A must emit remote_player_left when Client B disconnects")
	heli.call("release_player_seat", String(ev["b_pid"]))
	_assert_false(heli.freeze, "RescueHeli unfreezes once remote Seat 0 pilot leaves")

	# 10. Unexpected disconnect on Client A triggers graceful fallback to Solo mode
	_nm.call("_handle_unexpected_disconnect", "Simulated unexpected socket drop")
	_assert_false(bool(_gs.get("multiplayer_active")), "Unexpected disconnect must fall back to Solo (multiplayer_active=false)")
	_assert_true((_gs.get("lobby_players") as Dictionary).is_empty(), "Unexpected disconnect must clear lobby_players")
	_assert_true(String(ev["a_conn_failed"]) != "", "Unexpected disconnect must emit connection_failed")

	await _cleanup_node(sync_arena)
	await _cleanup_node(nm_b)
	await _cleanup_node(gs_b)
	_gs.call("reset_multiplayer_session")


func test_06_webgl_runtime_caps_and_particle_halving() -> void:
	var arena := Node3D.new()
	arena.name = "WebGLPerfArena"
	root.add_child(arena)

	var dn := DAY_NIGHT_SCRIPT.new()
	arena.add_child(dn)

	# 1. AtmosphereFX WebGL particle halving (50%) + post-process disable
	var afx := ATMOSPHERE_FX_SCRIPT.new()
	afx.set("web_perf_mode", true)
	arena.add_child(afx)
	afx.call("setup", dn, null)
	await _step_frames(2)

	var snow_mid := afx.get("_snow_mid") as GPUParticles3D
	var snow_powder := afx.get("_snow_powder") as GPUParticles3D
	var spindrift := afx.get("_spindrift") as GPUParticles3D
	var dust_motes := afx.get("_dust_motes") as GPUParticles3D
	var pp_layer := afx.get("_pp_layer") as CanvasLayer
	_assert_true(snow_mid != null and snow_mid.amount == 130, "WebGL _snow_mid halved to 130 (got %s)" % [snow_mid.amount if snow_mid else -1])
	_assert_true(snow_powder != null and snow_powder.amount == 160, "WebGL _snow_powder halved to 160 (got %s)" % [snow_powder.amount if snow_powder else -1])
	_assert_true(spindrift != null and spindrift.amount == 24, "WebGL _spindrift halved to 24 (got %s)" % [spindrift.amount if spindrift else -1])
	_assert_true(dust_motes != null and dust_motes.amount == 40, "WebGL _dust_motes halved to 40 (got %s)" % [dust_motes.amount if dust_motes else -1])
	_assert_true(pp_layer != null and not pp_layer.visible, "WebGL post-process layer hidden")

	# Confirm 4Hz weather refresh preserves halved counts
	afx.call("set_weather", 1.8, true, true, 0.2)
	_assert_true(snow_mid.amount <= 130 and snow_powder.amount <= 160, "Weather update preserves halved WebGL particle counts")

	# 2. WorldPopulation WebGL caps: <= 8 AI traffic cars, <= 4 town pedestrians
	var pop := WORLD_POPULATION_SCRIPT.new()
	pop.set("web_perf_mode", true)
	arena.add_child(pop)
	var dummy_player := Node3D.new()
	arena.add_child(dummy_player)
	pop.call("populate", dummy_player, dn, null)
	var pop_cars := int(pop.call("get_traffic_count"))
	var pop_npcs := int(pop.call("get_npc_count"))
	_assert_true(pop_cars <= 8, "WebGL AI traffic cars must be <= 8 (got %d)" % pop_cars)
	_assert_true(pop_npcs <= 4, "WebGL WorldPopulation NPCs must be <= 4 (got %d)" % pop_npcs)

	# 3. HQOfficeLife WebGL cap: <= 4 indoor NPCs -> total (2 HQ AI crew + 4 HQOfficeLife + 4 WorldPopulation) <= 10
	var hq_life := HQ_OFFICE_LIFE_SCRIPT.new()
	hq_life.set("web_perf_mode", true)
	arena.add_child(hq_life)
	hq_life.call("build", dummy_player, dn)
	var hq_npcs := int(hq_life.call("get_npc_count"))
	_assert_true(hq_npcs <= 4, "WebGL HQOfficeLife NPCs must be <= 4 (got %d)" % hq_npcs)
	_assert_true((2 + pop_npcs + hq_npcs) <= 10, "Total WebGL NPCs (HQ crew + HQ office + world) must be <= 10 (got %d)" % (2 + pop_npcs + hq_npcs))

	await _cleanup_node(arena)


func test_07_game_world_scene_runtime_if_autoload_available() -> void:
	# Note: When launched with `--script`, Godot does not register `[autoload]` global
	# compile-time identifiers (`GameState`), which causes scripts referencing bare
	# `GameState` (game_world.gd) to require a real SceneTree boot. Check cleanly!
	var gw_script := load("res://scripts/game_world.gd")
	if gw_script == null:
		print("  [INFO] Skipping direct game_world.tscn instantiation under --script (bare GameState autoload global is verified via real SceneTree boot).")
		return

	var gw_scene := load("res://scenes/game_world.tscn") as PackedScene
	_assert_true(gw_scene != null, "game_world.tscn loaded")
	if gw_scene == null:
		return

	_gs.call("reset_multiplayer_session")
	_gs.set("multiplayer_active", true)
	_gs.set("player_id", "p1")
	_gs.call("set_multiplayer_role", "receptionist")
	_gs.set("lobby_players", {"p1": {"player_id": "p1", "name": "Alice", "role": "receptionist", "slot": 0, "is_host": true}})

	var gw := gw_scene.instantiate()
	root.add_child(gw)
	await _step_frames(6)

	var p := gw.get_node_or_null("Player") as Node3D
	var desk_pos := Vector3(10.0, 29.0, -44.0)
	_assert_true(p != null and p.global_position.distance_to(desk_pos) < 4.0, "Receptionist spawns next to HQDispatchDesk")

	gw.call("apply_webgl_runtime_optimizations", true)
	var vp := root.get_viewport()
	_assert_eq(vp.msaa_3d, Viewport.MSAA_DISABLED, "WebGL msaa_3d == 0")
	_assert_true(vp.scaling_3d_scale >= 0.75 and vp.scaling_3d_scale <= 0.8, "WebGL scaling_3d_scale in 0.75..0.8")
	var sun := gw.get_node_or_null("SunLight") as DirectionalLight3D
	_assert_true(sun != null and sun.directional_shadow_max_distance <= 80.0, "WebGL shadow distance <= 80")

	_gs.call("reset_multiplayer_session")
	await _cleanup_node(gw)
