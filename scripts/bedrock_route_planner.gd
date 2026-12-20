class_name BedrockRoutePlanner
extends Node3D

## Amazon Bedrock LLM Emergency Route Planner client + lightweight WebGL-safe 3D path renderer.
## - When connected to AWS WebSocket multiplayer, sends `plan_route` to Lambda -> Amazon Bedrock
##   (default: amazon.nova-lite-v1:0 via Converse API) and receives optimal road (`car`) or
##   high-altitude aerial (`heli`) waypoints broadcast to all team members.
## - In solo/offline mode (or if Bedrock times out after 5.0s), computes an instant alpine
##   road-graph shortest path (Dijkstra) or terrain-clearing flight corridor so gameplay never stalls.
## - Zero custom shaders or shadows for guaranteed 60 FPS on single-threaded WebGL2.

signal route_updated(route_data: Dictionary)

const ALPINE_NODES: Array[Dictionary] = [
	# HQ Compound & HQ_DrivewayRamp (measured exact asphalt centerlines)
	{"id": "HQ_BASE", "name": "HQ Rescue Base", "pos": Vector3(15.0, 29.0, -24.0), "neighbors": ["HQ_GATE", "HQ_HELIPAD"]},
	{"id": "HQ_HELIPAD", "name": "HQ Helipad", "pos": Vector3(12.5, 36.5, -70.0), "neighbors": ["HQ_BASE"]},
	{"id": "HQ_GATE", "name": "HQ Gate", "pos": Vector3(10.0, 28.3, 9.6), "neighbors": ["HQ_BASE", "DRIVE_1"]},
	{"id": "DRIVE_1", "name": "HQ Driveway N", "pos": Vector3(10.0, 27.2, 46.1), "neighbors": ["HQ_GATE", "DRIVE_2"]},
	{"id": "DRIVE_2", "name": "HQ Driveway Mid", "pos": Vector3(10.0, 26.2, 77.8), "neighbors": ["DRIVE_1", "DRIVE_3"]},
	{"id": "DRIVE_3", "name": "HQ Driveway S", "pos": Vector3(9.9, 23.0, 110.1), "neighbors": ["DRIVE_2", "DRIVE_4"]},
	{"id": "DRIVE_4", "name": "HQ Access Ramp", "pos": Vector3(10.0, 18.6, 146.4), "neighbors": ["DRIVE_3", "RD_HQ_WEST", "RD_HQ_67"]},

	# Road_HQ_To_Highway (West branch -> North HQ Bridge)
	{"id": "RD_HQ_WEST", "name": "West Approach", "pos": Vector3(-21.4, 16.1, 166.4), "neighbors": ["DRIVE_4", "BR_E1", "RD_HQ_67"]},
	{"id": "BR_E1", "name": "Bridge East Approach", "pos": Vector3(-92.4, 16.4, 185.1), "neighbors": ["RD_HQ_WEST", "BR_E2"]},
	{"id": "BR_E2", "name": "Bridge East Span", "pos": Vector3(-159.5, 18.5, 195.2), "neighbors": ["BR_E1", "NORTH_HQ_BRIDGE"]},
	{"id": "NORTH_HQ_BRIDGE", "name": "North HQ Bridge", "pos": Vector3(-226.3, 22.6, 204.2), "neighbors": ["BR_E2", "BR_W1"]},
	{"id": "BR_W1", "name": "Bridge West Span", "pos": Vector3(-293.6, 21.5, 214.7), "neighbors": ["NORTH_HQ_BRIDGE", "BR_W2"]},
	{"id": "BR_W2", "name": "Bridge West Approach", "pos": Vector3(-361.1, 20.5, 226.9), "neighbors": ["BR_W1", "FROZEN_LAKE", "LOWER_WATERFALL"]},

	# Road_HQ_To_Highway (East branch -> Town & Highway_MainPass)
	{"id": "RD_HQ_67", "name": "HQ Road 67", "pos": Vector3(67.5, 13.1, 170.5), "neighbors": ["DRIVE_4", "RD_HQ_WEST", "RD_HQ_157"]},
	{"id": "RD_HQ_157", "name": "HQ Road 157", "pos": Vector3(157.0, 9.1, 184.8), "neighbors": ["RD_HQ_67", "TOWN_V2_TOP", "RD_HQ_242"]},
	{"id": "TOWN_V2_TOP", "name": "Town V2 North", "pos": Vector3(210.0, 9.8, 190.0), "neighbors": ["RD_HQ_157", "RD_HQ_242", "TOWN_H1_V2"]},
	{"id": "RD_HQ_242", "name": "HQ Road 242", "pos": Vector3(241.7, 8.5, 195.5), "neighbors": ["RD_HQ_157", "TOWN_V2_TOP", "RD_HQ_331"]},
	{"id": "RD_HQ_331", "name": "HQ Road 331", "pos": Vector3(330.8, 8.7, 202.5), "neighbors": ["RD_HQ_242", "RD_HQ_414", "TOWN_H1_V3"]},
	{"id": "RD_HQ_414", "name": "HQ Road 414", "pos": Vector3(414.0, 9.5, 207.8), "neighbors": ["RD_HQ_331", "RD_HQ_502"]},
	{"id": "RD_HQ_502", "name": "HQ Road 502", "pos": Vector3(502.5, 11.8, 214.8), "neighbors": ["RD_HQ_414", "RD_HQ_590"]},
	{"id": "RD_HQ_590", "name": "Highway Junction", "pos": Vector3(590.0, 19.8, 222.9), "neighbors": ["RD_HQ_502", "POWER_PLANT", "EAST_PASS", "HWY_MID"]},

	# Town Street Grid (H1..H4 & V1..V4)
	{"id": "TOWN_H1_V1", "name": "Town NW", "pos": Vector3(70.0, 9.8, 292.0), "neighbors": ["TOWN_H1_V2", "TOWN_H2_V1"]},
	{"id": "TOWN_H1_V2", "name": "Town N2", "pos": Vector3(210.0, 9.8, 292.0), "neighbors": ["TOWN_V2_TOP", "TOWN_H1_V1", "TOWN_H1_V3", "TOWN_H2_V2"]},
	{"id": "TOWN_H1_V3", "name": "Town N3", "pos": Vector3(350.0, 9.8, 292.0), "neighbors": ["RD_HQ_331", "TOWN_H1_V2", "TOWN_H1_V4", "TOWN_H2_V3"]},
	{"id": "TOWN_H1_V4", "name": "Town NE", "pos": Vector3(490.0, 9.8, 292.0), "neighbors": ["TOWN_H1_V3", "EAST_PASS"]},
	{"id": "TOWN_H2_V1", "name": "Town W", "pos": Vector3(70.0, 9.8, 421.2), "neighbors": ["TOWN_H1_V1", "TOWN_H2_V2"]},
	{"id": "TOWN_H2_V2", "name": "Valley Neighbourhood", "pos": Vector3(210.0, 9.8, 421.2), "neighbors": ["TOWN_H1_V2", "TOWN_H2_V1", "TOWN_H2_V3"]},
	{"id": "TOWN_H2_V3", "name": "Town E", "pos": Vector3(350.0, 9.8, 421.2), "neighbors": ["TOWN_H1_V3", "TOWN_H2_V2", "EAST_PASS"]},

	# Highway_MainPass & Alpine Mountain Hubs
	{"id": "POWER_PLANT", "name": "Power Plant Factory", "pos": Vector3(395.0, 26.5, 10.0), "neighbors": ["RD_HQ_590", "HWY_MID", "PINE_VALLEY"]},
	{"id": "HWY_MID", "name": "Highway Mid-Pass", "pos": Vector3(680.0, 62.0, -180.0), "neighbors": ["RD_HQ_590", "POWER_PLANT", "HIGHWAY_PASS"]},
	{"id": "HIGHWAY_PASS", "name": "Mountain Highway Pass", "pos": Vector3(795.0, 194.0, -790.0), "neighbors": ["HWY_MID", "PINE_VALLEY"]},
	{"id": "PINE_VALLEY", "name": "Pine Valley", "pos": Vector3(215.0, 16.0, -305.0), "neighbors": ["POWER_PLANT", "HIGHWAY_PASS", "NORTH_RIDGE"]},
	{"id": "NORTH_RIDGE", "name": "North Ridge", "pos": Vector3(-320.0, 68.0, -520.0), "neighbors": ["PINE_VALLEY", "LOWER_WATERFALL"]},
	{"id": "LOWER_WATERFALL", "name": "Lower Waterfall", "pos": Vector3(-445.0, 32.0, -155.0), "neighbors": ["BR_W2", "NORTH_RIDGE", "FROZEN_LAKE"]},
	{"id": "FROZEN_LAKE", "name": "Frozen Lake", "pos": Vector3(-520.0, 18.0, 340.0), "neighbors": ["BR_W2", "LOWER_WATERFALL"]},
	{"id": "EAST_PASS", "name": "East Pass", "pos": Vector3(520.0, 72.0, 380.0), "neighbors": ["RD_HQ_590", "TOWN_H1_V4", "TOWN_H2_V3"]},
]

var current_route: Dictionary = {}
var current_waypoints: Array[Vector3] = []
var current_mode: String = "car"
var show_world_route: bool = false

var _route_root: Node3D = null
var _awaiting_remote: bool = false
var _remote_timeout: float = 0.0
var _pending_request: Dictionary = {}
var _hud_layer: CanvasLayer = null
var _pill_panel: PanelContainer = null
var _pill_title: Label = null
var _pill_detail: Label = null
var _minimap: Node = null


func setup(minimap: Node = null) -> void:
	_minimap = minimap
	_route_root = Node3D.new()
	_route_root.name = "BedrockRouteVisuals"
	add_child(_route_root)
	_build_hud_pill()
	var nm: Node = get_node_or_null("/root/NetworkManager") if is_inside_tree() else null
	if nm and nm.has_signal("route_planned") and not nm.is_connected("route_planned", _on_remote_route_planned):
		nm.connect("route_planned", _on_remote_route_planned)


func _build_hud_pill() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 11
	add_child(_hud_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root)

	_pill_panel = PanelContainer.new()
	_pill_panel.visible = false
	_pill_panel.clip_contents = true
	_pill_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_pill_panel.offset_left = -388.0
	_pill_panel.offset_right = -18.0
	_pill_panel.offset_top = 148.0
	_pill_panel.offset_bottom = 240.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.08, 0.125, 0.88)
	sb.border_color = Color(0.28, 0.88, 1.0, 0.72)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_pill_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(_pill_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	_pill_panel.add_child(vb)

	_pill_title = Label.new()
	_pill_title.add_theme_font_size_override("font_size", 11)
	_pill_title.add_theme_color_override("font_color", Color(0.32, 0.92, 1.0))
	_pill_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_pill_title)

	_pill_detail = Label.new()
	_pill_detail.add_theme_font_size_override("font_size", 10)
	_pill_detail.add_theme_color_override("font_color", Color(0.92, 0.95, 0.99))
	_pill_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_pill_detail)


func set_world_route_visible(vis: bool) -> void:
	show_world_route = vis
	if _route_root:
		_route_root.visible = show_world_route and current_waypoints.size() >= 2
	if _pill_panel:
		_pill_panel.visible = show_world_route and (not current_route.is_empty() or _awaiting_remote)


func request_route(start_pos: Vector3, target_pos: Vector3, mode: String, event_type: String, sector: String, title: String, modifiers: Array = []) -> void:
	var clean_mode := "heli" if mode.to_lower() == "heli" else "car"
	current_mode = clean_mode
	_pending_request = {
		"mode": clean_mode,
		"event_type": event_type,
		"sector": sector,
		"title": title,
		"modifiers": modifiers,
		"start_pos": [start_pos.x, start_pos.y, start_pos.z],
		"target_pos": [target_pos.x, target_pos.y, target_pos.z],
	}

	var nm: Node = get_node_or_null("/root/NetworkManager") if is_inside_tree() else null
	if nm and nm.has_method("send_plan_route") and bool(nm.call("send_plan_route", _pending_request)):
		_awaiting_remote = true
		_remote_timeout = 5.0
		_show_pill_loading(clean_mode, sector)
		return

	# Solo / offline immediate optimal path calculation
	var local_route := _compute_local_route(start_pos, target_pos, clean_mode, event_type, sector)
	apply_route(local_route)


func clear_route() -> void:
	_awaiting_remote = false
	_remote_timeout = 0.0
	current_route = {}
	current_waypoints.clear()
	if _route_root:
		for ch in _route_root.get_children():
			ch.queue_free()
	if _pill_panel:
		_pill_panel.visible = false
	if _minimap and _minimap.has_method("set_ai_route"):
		_minimap.call("set_ai_route", [], "car")


func _process(delta: float) -> void:
	if _awaiting_remote:
		_remote_timeout -= delta
		if _remote_timeout <= 0.0:
			_awaiting_remote = false
			var sp: Array = _pending_request.get("start_pos", [15.0, 31.5, -24.0])
			var tp: Array = _pending_request.get("target_pos", [-165.0, 24.5, 224.0])
			var fallback := _compute_local_route(
				Vector3(float(sp[0]), float(sp[1]), float(sp[2])),
				Vector3(float(tp[0]), float(tp[1]), float(tp[2])),
				String(_pending_request.get("mode", "car")),
				String(_pending_request.get("event_type", "AVALANCHE_RESCUE")),
				String(_pending_request.get("sector", "Sector"))
			)
			apply_route(fallback)


func _on_remote_route_planned(route_data: Dictionary) -> void:
	_awaiting_remote = false
	_remote_timeout = 0.0
	apply_route(route_data)


func apply_route(route_data: Dictionary) -> void:
	current_route = route_data
	current_mode = String(route_data.get("mode", "car")).to_lower()
	current_waypoints.clear()
	var raw_wps: Array = route_data.get("waypoints", []) if route_data.get("waypoints") is Array else []
	for wp in raw_wps:
		if wp is Dictionary:
			var d := wp as Dictionary
			current_waypoints.append(Vector3(float(d.get("x", 0.0)), float(d.get("y", 25.0)), float(d.get("z", 0.0))))
	_rebuild_3d_route()
	_update_pill(route_data)
	if _route_root:
		_route_root.visible = show_world_route and current_waypoints.size() >= 2
	if _pill_panel:
		_pill_panel.visible = show_world_route and not current_route.is_empty()
	if _minimap and _minimap.has_method("set_ai_route"):
		_minimap.call("set_ai_route", current_waypoints, current_mode)
	route_updated.emit(route_data)


func _rebuild_3d_route() -> void:
	# Route visualization now lives cleanly on the MINIMAP only (no giant floating yellow/cyan bars in 3D world!).
	if _route_root == null:
		return
	for ch in _route_root.get_children():
		ch.queue_free()
	_route_root.visible = false


func _show_pill_loading(mode: String, sector: String) -> void:
	if _pill_panel == null:
		return
	var is_heli := (mode == "heli")
	_pill_title.text = "AMAZON BEDROCK AI · CALCULATING %s PATH..." % ("HELI AIR" if is_heli else "CAR ROAD")
	_pill_title.add_theme_color_override("font_color", Color(1.0, 0.78, 0.26) if is_heli else Color(0.32, 0.92, 1.0))
	_pill_detail.text = "Analyzing optimal route to %s" % sector
	_pill_panel.visible = show_world_route


func _update_pill(route_data: Dictionary) -> void:
	if _pill_panel == null:
		return
	var is_heli := (current_mode == "heli")
	var src := String(route_data.get("source", "fallback")).to_upper()
	var src_tag := "BEDROCK AI" if src == "BEDROCK" else "LOCAL A* ROUTE"
	var mode_tag := "HELI AIR" if is_heli else "CAR ROAD"
	var dist_m := float(route_data.get("distance_m", 0.0))
	var eta_s := int(route_data.get("eta_sec", 0))
	var reason := String(route_data.get("recommended_mode_reason", ""))
	_pill_title.text = "%s · %s · %.0fm · ETA %ds" % [src_tag, mode_tag, dist_m, eta_s]
	_pill_title.add_theme_color_override("font_color", Color(1.0, 0.80, 0.24) if is_heli else Color(0.28, 0.94, 0.88))
	_pill_detail.text = reason
	_pill_panel.visible = show_world_route


func _compute_local_route(start_pos: Vector3, target_pos: Vector3, mode: String, event_type: String, sector: String) -> Dictionary:
	var wps: Array[Dictionary] = [{"name": "Start", "x": start_pos.x, "y": start_pos.y, "z": start_pos.z}]
	var reason := ""
	var speed_mps := 22.0

	if mode == "heli":
		var cruise_y := maxf(start_pos.y, target_pos.y) + 42.0
		var p1 := start_pos.lerp(target_pos, 0.16)
		p1.y = cruise_y
		var p2 := start_pos.lerp(target_pos, 0.82)
		p2.y = cruise_y
		wps.append({"name": "Climb Corridor", "x": snappedf(p1.x, 0.1), "y": snappedf(p1.y, 0.1), "z": snappedf(p1.z, 0.1)})
		wps.append({"name": "High Ridge Approach", "x": snappedf(p2.x, 0.1), "y": snappedf(p2.y, 0.1), "z": snappedf(p2.z, 0.1)})
		reason = "Direct high-altitude aerial corridor clearing ridges to %s." % sector
		speed_mps = 38.0
	else:
		var path_nodes := _dijkstra_road_path(start_pos, target_pos)
		for pn in path_nodes:
			var np := pn["pos"] as Vector3
			if np.distance_to(start_pos) > 8.0 and np.distance_to(target_pos) > 8.0:
				wps.append({"name": String(pn["name"]), "x": np.x, "y": np.y, "z": np.z})
		reason = "Road-network path following paved highways & streets to %s." % sector
		speed_mps = 22.0

	wps.append({"name": sector, "x": target_pos.x, "y": target_pos.y, "z": target_pos.z})
	var dist_m := 0.0
	for i in range(1, wps.size()):
		var a := Vector3(float(wps[i - 1]["x"]), float(wps[i - 1]["y"]), float(wps[i - 1]["z"]))
		var b := Vector3(float(wps[i]["x"]), float(wps[i]["y"]), float(wps[i]["z"]))
		dist_m += a.distance_to(b)
	return {
		"mode": mode,
		"event_type": event_type,
		"source": "fallback",
		"model_id": "local-dijkstra",
		"distance_m": snappedf(dist_m, 0.1),
		"eta_sec": maxi(6, int(round(dist_m / speed_mps))),
		"risk_level": "HIGH" if event_type == "BRIDGE_RESCUE" else "MEDIUM",
		"recommended_mode_reason": reason,
		"waypoints": wps,
	}


func _nearest_node_id(pos: Vector3) -> String:
	var best_id := "HQ_BASE"
	var best_d := INF
	for n in ALPINE_NODES:
		var d := (n["pos"] as Vector3).distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best_id = String(n["id"])
	return best_id


func _get_node_by_id(nid: String) -> Dictionary:
	for n in ALPINE_NODES:
		if String(n["id"]) == nid:
			return n
	return ALPINE_NODES[0]


func _dijkstra_road_path(start_pos: Vector3, target_pos: Vector3) -> Array[Dictionary]:
	var src := _nearest_node_id(start_pos)
	var dst := _nearest_node_id(target_pos)
	var dist: Dictionary = {}
	var prev: Dictionary = {}
	var unvisited: Array[String] = []
	for n in ALPINE_NODES:
		var nid := String(n["id"])
		dist[nid] = INF
		unvisited.append(nid)
	dist[src] = 0.0

	while not unvisited.is_empty():
		var cur := ""
		var best := INF
		for nid in unvisited:
			if float(dist[nid]) < best:
				best = float(dist[nid])
				cur = nid
		if cur == "" or cur == dst:
			break
		unvisited.erase(cur)
		var cn := _get_node_by_id(cur)
		var cpos := cn["pos"] as Vector3
		for nb_v in (cn["neighbors"] as Array):
			var nb := String(nb_v)
			if not unvisited.has(nb):
				continue
			var nbn := _get_node_by_id(nb)
			var alt := float(dist[cur]) + cpos.distance_to(nbn["pos"] as Vector3)
			if alt < float(dist[nb]):
				dist[nb] = alt
				prev[nb] = cur

	var out: Array[Dictionary] = []
	var step := dst
	var guard := 0
	while step != "" and guard < 20:
		guard += 1
		out.push_front(_get_node_by_id(step))
		if step == src:
			break
		step = String(prev.get(step, ""))
	return out
