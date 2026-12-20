extends Node

## Browser-compatible WebSocket multiplayer manager (ws:// & wss://).
## Uses Godot 4 WebSocketPeer with UTF-8 JSON frames (no ENetMultiplayerPeer).

signal room_created(room_code: String, player_id: String, lobby_players: Dictionary)
signal room_joined(room_code: String, player_id: String, lobby_players: Dictionary)
signal lobby_updated(lobby_players: Dictionary)
signal game_started(start_payload: Dictionary)
signal remote_player_updated(player_id: String, state: Dictionary)
signal remote_player_left(player_id: String)
signal dispatch_synced(event_data: Dictionary)
signal heli_synced(heli_state: Dictionary)
signal mission_synced(mission_state: Dictionary)
signal mission_completed_synced(completion_data: Dictionary)
signal route_planned(route_data: Dictionary)
signal server_error(code: String, message: String)
signal connection_failed(reason: String)
signal connection_state_changed(connected: bool, status_text: String)

enum ConnState { DISCONNECTED, CONNECTING, CONNECTED }

const CONNECT_TIMEOUT_SEC: float = 12.0
const ROOM_HANDSHAKE_TIMEOUT_SEC: float = 12.0
const KEEPALIVE_PING_INTERVAL_SEC: float = 240.0 # Keep AWS API Gateway 10-min idle socket alive
const PLAYER_STATE_INTERVAL_SEC: float = 0.07 # ~14.3 Hz
const HELI_STATE_INTERVAL_SEC: float = 0.068  # ~15 Hz
const FATAL_ENTRY_ERRORS: Array[String] = ["ROOM_NOT_FOUND", "ROOM_FULL"]

var _ws: WebSocketPeer = WebSocketPeer.new()
var _conn_state: ConnState = ConnState.DISCONNECTED
var _in_room: bool = false
var _intentional_close: bool = false

var _pending_action: Dictionary = {}
var _pending_sent: bool = false
var _handshake_timer: float = 0.0
var _keepalive_timer: float = 0.0

var _last_player_send_sec: float = -10.0
var _last_heli_send_sec: float = -10.0
var _remote_players: Dictionary = {} # player_id -> latest state Dictionary

var _room_code: String = ""
var _player_id: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _get_game_state() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/GameState")


func _process(delta: float) -> void:
	if _conn_state == ConnState.DISCONNECTED:
		return

	_ws.poll()
	var ws_state: int = _ws.get_ready_state()

	if _conn_state == ConnState.CONNECTING:
		_handshake_timer += delta
		if ws_state == WebSocketPeer.STATE_OPEN:
			_conn_state = ConnState.CONNECTED
			_handshake_timer = 0.0
			_keepalive_timer = 0.0
			connection_state_changed.emit(true, "CONNECTED")
			if not _pending_sent and not _pending_action.is_empty():
				_send_json(_pending_action)
				_pending_sent = true
		elif ws_state == WebSocketPeer.STATE_CLOSED:
			var code: int = _ws.get_close_code()
			var reason: String = _ws.get_close_reason()
			var msg: String = "Connection closed during handshake (%d%s)" % [code, (": " + reason) if reason != "" else ""]
			_handle_unexpected_disconnect(msg)
			return
		elif _handshake_timer >= CONNECT_TIMEOUT_SEC:
			_handle_unexpected_disconnect("Connection timed out after %.1fs (check wss:// URL & AWS deployment)" % CONNECT_TIMEOUT_SEC)
			return

	while _ws.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _ws.get_packet()
		if _ws.was_string_packet():
			var text: String = pkt.get_string_from_utf8()
			_handle_raw_message(text)
		else:
			var text_bin: String = pkt.get_string_from_utf8()
			if text_bin != "":
				_handle_raw_message(text_bin)

	# If we're still awaiting room_created / room_joined response after socket open, enforce room timeout
	if _conn_state == ConnState.CONNECTED and not _in_room:
		_handshake_timer += delta
		if _handshake_timer >= ROOM_HANDSHAKE_TIMEOUT_SEC:
			_handle_unexpected_disconnect("Room handshake timed out after %.1fs (AWS Lambda cold start or error)" % ROOM_HANDSHAKE_TIMEOUT_SEC)
			return

	# Periodic keepalive ping so AWS API Gateway does not drop idle lobby/receptionist sockets after 10 min
	if _conn_state == ConnState.CONNECTED and _in_room and ws_state == WebSocketPeer.STATE_OPEN:
		_keepalive_timer += delta
		if _keepalive_timer >= KEEPALIVE_PING_INTERVAL_SEC:
			_keepalive_timer = 0.0
			_send_json({"action": "ping"})

	ws_state = _ws.get_ready_state()
	if _conn_state == ConnState.CONNECTED and ws_state == WebSocketPeer.STATE_CLOSED:
		if _intentional_close:
			_reset_socket_state()
		else:
			var close_reason: String = _ws.get_close_reason()
			var msg_dc: String = "Disconnected from server" + ((": " + close_reason) if close_reason != "" else "")
			_handle_unexpected_disconnect(msg_dc)


# --- Public API ---

func connect_and_create_room(ws_url: String, player_name: String, preferred_code: String = "") -> void:
	var clean_name: String = _sanitize_name(player_name)
	var clean_url: String = _sanitize_ws_url(ws_url)
	var clean_code: String = preferred_code.strip_edges().to_upper().left(4)

	var gs: Node = _get_game_state()
	if gs:
		gs.set("display_name", clean_name)
		gs.set("ws_endpoint", clean_url)
		if gs.has_method("save_ws_endpoint"):
			gs.call("save_ws_endpoint", clean_url)

	var payload: Dictionary = {
		"action": "create_room",
		"player_name": clean_name,
	}
	if clean_code.length() == 4:
		payload["room_code"] = clean_code

	_begin_connect(clean_url, payload)


func connect_and_join_room(ws_url: String, room_code: String, player_name: String) -> void:
	var clean_name: String = _sanitize_name(player_name)
	var clean_url: String = _sanitize_ws_url(ws_url)
	var clean_code: String = room_code.strip_edges().to_upper().left(4)

	var gs: Node = _get_game_state()
	if gs:
		gs.set("display_name", clean_name)
		gs.set("ws_endpoint", clean_url)
		if gs.has_method("save_ws_endpoint"):
			gs.call("save_ws_endpoint", clean_url)

	if clean_code.length() != 4:
		connection_state_changed.emit(false, "INVALID CODE")
		connection_failed.emit("Room code must be 4 letters.")
		return

	var payload: Dictionary = {
		"action": "join_room",
		"room_code": clean_code,
		"player_name": clean_name,
	}
	_begin_connect(clean_url, payload)


func claim_role(role: String, slot_index: int = -1) -> void:
	if not is_ws_connected():
		return
	var norm_role: String = "receptionist" if role.to_lower() == "receptionist" else "rescuer"
	var slot: int = slot_index
	if slot < 0:
		slot = 0 if norm_role == "receptionist" else 1
	if norm_role == "receptionist":
		slot = 0
	elif slot < 1 or slot > 3:
		slot = 1

	_send_json({
		"action": "claim_role",
		"room_code": _get_room_code(),
		"player_id": _get_player_id(),
		"role": norm_role,
		"slot": slot,
	})


func start_game(settings: Dictionary = {}) -> void:
	if not is_ws_connected():
		return
	_send_json({
		"action": "start_game",
		"room_code": _get_room_code(),
		"player_id": _get_player_id(),
		"settings": settings,
	})


func send_player_state(state: Dictionary, force: bool = false) -> void:
	if not is_ws_connected():
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if not force and (now - _last_player_send_sec) < PLAYER_STATE_INTERVAL_SEC:
		return
	_last_player_send_sec = now

	var msg: Dictionary = state.duplicate()
	msg["action"] = "player_state"
	msg["room_code"] = _get_room_code()
	msg["player_id"] = _get_player_id()
	_send_json(_serialize_value(msg))


func send_dispatch_event(event_type: String, payload: Dictionary = {}) -> void:
	if not is_ws_connected():
		return
	var msg: Dictionary = {
		"action": "dispatch_event",
		"room_code": _get_room_code(),
		"player_id": _get_player_id(),
		"event_type": event_type,
		"mission": _serialize_value(payload),
	}
	_send_json(msg)


func send_heli_state(heli_state: Dictionary, force: bool = false) -> void:
	if not is_ws_connected():
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if not force and (now - _last_heli_send_sec) < HELI_STATE_INTERVAL_SEC:
		return
	_last_heli_send_sec = now

	var msg: Dictionary = _serialize_value(heli_state) as Dictionary
	msg["action"] = "heli_state"
	msg["room_code"] = _get_room_code()
	msg["player_id"] = _get_player_id()
	_send_json(msg)


func send_mission_state(mission_state: Dictionary) -> void:
	if not is_ws_connected():
		return
	var msg: Dictionary = _serialize_value(mission_state) as Dictionary
	msg["action"] = "mission_state"
	msg["room_code"] = _get_room_code()
	msg["player_id"] = _get_player_id()
	_send_json(msg)


func send_mission_complete(completion_data: Dictionary) -> void:
	if not is_ws_connected():
		return
	var msg: Dictionary = _serialize_value(completion_data) as Dictionary
	msg["action"] = "mission_complete"
	msg["room_code"] = _get_room_code()
	msg["player_id"] = _get_player_id()
	_send_json(msg)


func send_plan_route(request_data: Dictionary) -> bool:
	if not is_ws_connected():
		return false
	var msg: Dictionary = _serialize_value(request_data) as Dictionary
	msg["action"] = "plan_route"
	msg["room_code"] = _get_room_code()
	msg["player_id"] = _get_player_id()
	_send_json(msg)
	return true


func disconnect_from_server(fallback_to_solo: bool = false) -> void:
	_intentional_close = true
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN or _ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_ws.close(1000, "Client disconnect")
	_clear_remote_peers()
	_reset_socket_state()

	var gs: Node = _get_game_state()
	if gs:
		if fallback_to_solo:
			gs.set("multiplayer_active", false)
			gs.set("is_host", false)
			gs.set("room_code", "")
			gs.set("player_id", "")
			var lp = gs.get("lobby_players")
			if lp is Dictionary:
				lp.clear()
		elif gs.has_method("reset_multiplayer_session"):
			gs.call("reset_multiplayer_session")

	connection_state_changed.emit(false, "DISCONNECTED")


func is_ws_connected() -> bool:
	return _conn_state == ConnState.CONNECTED and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func get_remote_players() -> Dictionary:
	return _remote_players.duplicate(true)


# --- Internal Connection & Dispatch ---

func _begin_connect(ws_url: String, initial_payload: Dictionary) -> void:
	# Cleanly reset any previous session without triggering disconnect error signal
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN or _ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_ws.close(1000, "Reconnecting")
	_clear_remote_peers()
	_reset_socket_state()

	if not (ws_url.begins_with("ws://") or ws_url.begins_with("wss://")):
		connection_state_changed.emit(false, "INVALID URL")
		connection_failed.emit("WebSocket URL must start with ws:// or wss://")
		return

	# Browsers block insecure ws:// WebSockets from HTTPS origins (mixed content).
	if OS.has_feature("web") and ws_url.begins_with("ws://"):
		var proto: String = ""
		if Engine.has_singleton("JavaScriptBridge"):
			proto = String(JavaScriptBridge.eval("window.location ? window.location.protocol : ''", true)).to_lower()
		if proto == "https:":
			connection_state_changed.emit(false, "HTTPS NEEDS WSS")
			connection_failed.emit("HTTPS page cannot connect to insecure ws:// URL. Paste your AWS wss://.../prod endpoint.")
			return

	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 262144
	_ws.outbound_buffer_size = 262144
	_pending_action = initial_payload
	_pending_sent = false
	_handshake_timer = 0.0
	_intentional_close = false
	_in_room = false

	var err: Error = _ws.connect_to_url(ws_url)
	if err != OK:
		_reset_socket_state()
		connection_state_changed.emit(false, "FAILED")
		connection_failed.emit("Failed to open WebSocket (%s)" % error_string(err))
		return

	_conn_state = ConnState.CONNECTING
	connection_state_changed.emit(false, "CONNECTING...")


func _reset_socket_state() -> void:
	_conn_state = ConnState.DISCONNECTED
	_in_room = false
	_intentional_close = false
	_pending_action = {}
	_pending_sent = false
	_handshake_timer = 0.0
	_keepalive_timer = 0.0
	_room_code = ""
	_player_id = ""


func _clear_remote_peers() -> void:
	var pids: Array = _remote_players.keys()
	_remote_players.clear()
	for pid_v in pids:
		remote_player_left.emit(String(pid_v))


func _handle_unexpected_disconnect(reason: String) -> void:
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN or _ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
		_ws.close(1000, "Disconnect cleanup")
	_clear_remote_peers()
	_reset_socket_state()

	# Graceful Solo fallback
	var gs: Node = _get_game_state()
	if gs:
		gs.set("multiplayer_active", false)
		gs.set("is_host", false)
		gs.set("room_code", "")
		gs.set("player_id", "")
		var lp = gs.get("lobby_players")
		if lp is Dictionary:
			lp.clear()

	connection_state_changed.emit(false, "DISCONNECTED")
	connection_failed.emit(reason)


func _send_json(payload: Dictionary) -> void:
	if _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var json_str: String = JSON.stringify(payload)
	_ws.send_text(json_str)


func _handle_raw_message(raw_text: String) -> void:
	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		return
	var msg: Dictionary = parsed as Dictionary
	var msg_type: String = String(msg.get("type", ""))
	if msg_type == "":
		return

	match msg_type:
		"pong":
			return

		"room_created":
			_in_room = true
			_handshake_timer = 0.0
			_room_code = String(msg.get("room_code", ""))
			_player_id = String(msg.get("player_id", ""))
			var players_c: Dictionary = _normalize_players(msg.get("players", {}))
			_sync_game_state_from_lobby(_room_code, _player_id, players_c)
			room_created.emit(_room_code, _player_id, players_c)

		"room_joined":
			_in_room = true
			_handshake_timer = 0.0
			_room_code = String(msg.get("room_code", ""))
			_player_id = String(msg.get("player_id", ""))
			var players_j: Dictionary = _normalize_players(msg.get("players", {}))
			_sync_game_state_from_lobby(_room_code, _player_id, players_j)
			room_joined.emit(_room_code, _player_id, players_j)

		"lobby_updated":
			var players_u: Dictionary = _normalize_players(msg.get("players", {}))
			var rc_u: String = String(msg.get("room_code", _room_code))
			if rc_u != "":
				_room_code = rc_u
			_sync_game_state_from_lobby(_room_code, _player_id, players_u)
			lobby_updated.emit(players_u)

		"game_started":
			_in_room = true
			if msg.has("players"):
				var players_s: Dictionary = _normalize_players(msg.get("players", {}))
				_sync_game_state_from_lobby(_room_code, _player_id, players_s)
			var gs: Node = _get_game_state()
			if gs:
				gs.set("multiplayer_active", true)
			game_started.emit(msg)

		"player_state":
			var pid: String = String(msg.get("player_id", ""))
			if pid == "" or pid == _get_player_id():
				return
			_remote_players[pid] = msg
			remote_player_updated.emit(pid, msg)

		"player_left":
			var left_pid: String = String(msg.get("player_id", ""))
			if msg.has("players"):
				var players_l: Dictionary = _normalize_players(msg.get("players", {}))
				_sync_game_state_from_lobby(_room_code, _player_id, players_l)
				lobby_updated.emit(players_l)
			if left_pid != "":
				_remote_players.erase(left_pid)
				remote_player_left.emit(left_pid)

		"dispatch_event":
			dispatch_synced.emit(msg)

		"heli_state":
			heli_synced.emit(msg)

		"mission_state":
			mission_synced.emit(msg)

		"mission_complete":
			mission_completed_synced.emit(msg)

		"route_planned":
			var rd: Dictionary = msg.get("route", {}) as Dictionary if msg.get("route") is Dictionary else {}
			if not rd.is_empty():
				route_planned.emit(rd)

		"error":
			var err_code: String = String(msg.get("code", "UNKNOWN_ERROR"))
			var err_msg: String = String(msg.get("message", "Server error"))
			server_error.emit(err_code, err_msg)
			if (not _in_room) and (err_code in FATAL_ENTRY_ERRORS):
				_intentional_close = true
				if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN or _ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
					_ws.close(1000, err_code)
				_clear_remote_peers()
				_reset_socket_state()
				connection_state_changed.emit(false, "FAILED")
				connection_failed.emit(err_msg)


func _normalize_players(raw: Variant) -> Dictionary:
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}


func _sync_game_state_from_lobby(room_code: String, player_id: String, players: Dictionary) -> void:
	var gs: Node = _get_game_state()
	if gs == null:
		return
	if room_code != "":
		gs.set("room_code", room_code)
	if player_id != "":
		gs.set("player_id", player_id)
	gs.set("lobby_players", players)

	var my_pid: String = player_id if player_id != "" else String(gs.get("player_id"))
	var me: Dictionary = players.get(my_pid, {}) as Dictionary
	if not me.is_empty():
		gs.set("is_host", bool(me.get("is_host", false)))
		var role_s: String = String(me.get("role", "rescuer"))
		if gs.has_method("set_multiplayer_role"):
			gs.call("set_multiplayer_role", role_s)
		else:
			gs.set("player_role", role_s)
	else:
		gs.set("is_host", false)


func _get_room_code() -> String:
	if _room_code != "":
		return _room_code
	var gs: Node = _get_game_state()
	if gs:
		return String(gs.get("room_code"))
	return ""


func _get_player_id() -> String:
	if _player_id != "":
		return _player_id
	var gs: Node = _get_game_state()
	if gs:
		return String(gs.get("player_id"))
	return ""


func _sanitize_name(raw_name: String) -> String:
	var cleaned: String = raw_name.strip_edges().left(18)
	return cleaned if cleaned != "" else "Responder"


func _sanitize_ws_url(raw_url: String) -> String:
	var cleaned: String = raw_url.strip_edges()
	if cleaned == "":
		return "ws://127.0.0.1:8765"
	if cleaned.begins_with("https://"):
		cleaned = "wss://" + cleaned.substr(8)
	elif cleaned.begins_with("http://"):
		cleaned = "ws://" + cleaned.substr(7)
	while cleaned.ends_with("/"):
		cleaned = cleaned.left(cleaned.length() - 1)
	return cleaned


func _serialize_value(v: Variant) -> Variant:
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
			out_d[k] = _serialize_value(d[k])
		return out_d
	if v is Array:
		var out_a: Array = []
		var a: Array = v as Array
		for item in a:
			out_a.append(_serialize_value(item))
		return out_a
	return v
