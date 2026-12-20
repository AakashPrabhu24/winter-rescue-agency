class_name HudMinimap
extends CanvasLayer

## Sleek rounded frosted-glass bottom-left HUD Minimap powered by a static
## 1024x1024 stylized top-down 2D PNG map (zero SubViewport / Camera3D overhead).
## Supports smooth [M] expand toggle and crisp 2D icon markers for Player,
## Kia Tasman Pickup, RescueHeli, HQ compound, and pulsing Avalanche Objective pin.

signal map_expanded_changed(expanded: bool)

const UITheme := preload("res://scripts/ui_theme.gd")
const MAP_PATH := "res://assets/ui/world_minimap.png"

# Exact world-space bounds matching generate_minimap.py
const WORLD_MIN_X: float = -1024.0
const WORLD_MAX_X: float = 1024.0
const WORLD_MIN_Z: float = -1024.0
const WORLD_MAX_Z: float = 1024.0
const WORLD_SPAN_X: float = WORLD_MAX_X - WORLD_MIN_X
const WORLD_SPAN_Z: float = WORLD_MAX_Z - WORLD_MIN_Z
const HQ_WORLD_POS: Vector3 = Vector3(15.0, 29.0, -48.0)

const COMPACT_PX: float = 160.0
const EXPANDED_PX: float = 304.0
const COMPACT_VIEW_M: float = 520.0
const EXPANDED_VIEW_M: float = 2048.0

var _player: Node3D = null
var _car: Node3D = null
var _heli: Node3D = null
var _mission_mgr: Node = null

var _frame: PanelContainer = null
var _map_rect: TextureRect = null
var _atlas: AtlasTexture = null
var _base_tex: Texture2D = null
var _blip_layer: Control = null
var _north_lbl: Label = null
var _hint_lbl: Label = null

var _expanded: bool = false
var _map_px: float = COMPACT_PX
var _view_span_m: float = COMPACT_VIEW_M
var _view_center_xz: Vector2 = Vector2.ZERO
var _pulse_time: float = 0.0
var _tex_size: Vector2 = Vector2(1024.0, 1024.0)
var _remote_players: Dictionary = {}
var _ai_route_points: Array[Vector3] = []
var _ai_route_mode: String = "car"
const MINIMAP_REFRESH_INTERVAL: float = 0.066
var _redraw_accum: float = 0.0
var _last_focus_pos: Vector3 = Vector3(1e9, 1e9, 1e9)
var _last_focus_yaw: float = 1e9
var _last_mission_active: bool = false
var _last_objective_pos: Vector3 = Vector3.ZERO
var _minimap_dirty: bool = true


func set_ai_route(points: Array, mode: String = "car") -> void:
	_ai_route_points.clear()
	for p in points:
		if p is Vector3:
			_ai_route_points.append(p as Vector3)
	_ai_route_mode = mode.to_lower()
	_minimap_dirty = true
	if _blip_layer != null:
		_blip_layer.queue_redraw()


func set_remote_players(peers: Dictionary) -> void:
	_remote_players = peers.duplicate()
	_minimap_dirty = true
	if _blip_layer != null:
		_blip_layer.queue_redraw()


func get_remote_player_count() -> int:
	return _remote_players.size()


func setup(player: Node3D, car: Node3D, heli: Node3D, mission_mgr: Node) -> void:
	layer = 11
	_player = player
	_car = car
	_heli = heli
	_mission_mgr = mission_mgr

	_base_tex = _load_map_texture()
	if _base_tex != null:
		_tex_size = _base_tex.get_size()

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_frame = PanelContainer.new()
	_frame.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_frame.offset_left = 20.0
	_frame.offset_top = -78.0 - _map_px - 12.0
	_frame.offset_right = 20.0 + _map_px + 12.0
	_frame.offset_bottom = -78.0
	_frame.add_theme_stylebox_override(
		"panel",
		UITheme.make_rounded_glass(Color(0.055, 0.075, 0.11, 0.90), Color(0.76, 0.56, 1.0, 0.55), 18, 6, 6)
	)
	root.add_child(_frame)

	var container := Control.new()
	container.custom_minimum_size = Vector2(_map_px, _map_px)
	container.clip_contents = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(container)

	_map_rect = TextureRect.new()
	_map_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _base_tex != null:
		_atlas = AtlasTexture.new()
		_atlas.atlas = _base_tex
		_atlas.region = Rect2(Vector2.ZERO, _tex_size)
		_map_rect.texture = _atlas
	container.add_child(_map_rect)

	# 2D icon marker overlay drawn crisp on top of the PNG map
	_blip_layer = Control.new()
	_blip_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blip_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blip_layer.draw.connect(_draw_blips)
	container.add_child(_blip_layer)

	_north_lbl = Label.new()
	_north_lbl.text = "N"
	_north_lbl.add_theme_font_size_override("font_size", 11)
	_north_lbl.add_theme_color_override("font_color", Color(1.0, 0.80, 0.34))
	_north_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.90))
	_north_lbl.add_theme_constant_override("outline_size", 3)
	_north_lbl.position = Vector2(_map_px * 0.5 - 4.0, 4.0)
	container.add_child(_north_lbl)

	_hint_lbl = Label.new()
	_hint_lbl.text = "[M] MAP"
	_hint_lbl.add_theme_font_size_override("font_size", 9)
	_hint_lbl.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0, 0.86))
	_hint_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.88))
	_hint_lbl.add_theme_constant_override("outline_size", 2)
	_hint_lbl.position = Vector2(8.0, _map_px - 17.0)
	container.add_child(_hint_lbl)

	_update_layout()
	_update_atlas_region()


func _load_map_texture() -> Texture2D:
	if ResourceLoader.exists(MAP_PATH):
		var res: Resource = load(MAP_PATH)
		if res is Texture2D:
			return res as Texture2D
	if FileAccess.file_exists(MAP_PATH):
		var abs_path: String = ProjectSettings.globalize_path(MAP_PATH)
		var img: Image = Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_M:
			toggle_expand()
			get_viewport().set_input_as_handled()


func toggle_expand() -> void:
	_expanded = not _expanded
	_map_px = EXPANDED_PX if _expanded else COMPACT_PX
	_view_span_m = EXPANDED_VIEW_M if _expanded else COMPACT_VIEW_M
	_minimap_dirty = true
	_redraw_accum = 0.0
	_update_layout()
	_update_atlas_region()
	if _blip_layer != null:
		_blip_layer.queue_redraw()
	map_expanded_changed.emit(_expanded)


func _update_layout() -> void:
	if _frame != null:
		_frame.offset_left = 20.0
		_frame.offset_top = -78.0 - _map_px - 12.0
		_frame.offset_right = 20.0 + _map_px + 12.0
		_frame.offset_bottom = -78.0
		var container := _frame.get_child(0) as Control
		if container != null:
			container.custom_minimum_size = Vector2(_map_px, _map_px)
	if _north_lbl != null:
		_north_lbl.position = Vector2(_map_px * 0.5 - 4.0, 4.0)
	if _hint_lbl != null:
		_hint_lbl.text = "[M] CLOSE" if _expanded else "[M] MAP"
		_hint_lbl.position = Vector2(8.0, _map_px - 17.0)


func _get_focus_node() -> Node3D:
	if is_instance_valid(_car):
		var ce: Variant = _car.get("entity")
		if ce != null and bool(ce.get("is_active")):
			return _car
	if is_instance_valid(_heli):
		var he: Variant = _heli.get("entity")
		if he != null and bool(he.get("is_active")):
			return _heli
	return _player


func _process(delta: float) -> void:
	_pulse_time += delta
	_redraw_accum += delta
	if _redraw_accum < MINIMAP_REFRESH_INTERVAL and not _minimap_dirty:
		return

	var focus: Node3D = _get_focus_node()
	var obj_info: Dictionary = _get_active_objective_pos_safe()
	var m_active: bool = bool(obj_info["active"])
	var m_pos: Vector3 = obj_info["pos"] as Vector3

	var moved := false
	var rotated := false
	if focus != null:
		moved = focus.global_position.distance_squared_to(_last_focus_pos) > 0.25
		rotated = absf(angle_difference(focus.global_rotation.y, _last_focus_yaw)) > 0.03
	var mission_changed := (m_active != _last_mission_active) or (m_active and m_pos.distance_squared_to(_last_objective_pos) > 0.25)
	var needs_pulse_redraw := m_active or not _remote_players.is_empty()

	if not _minimap_dirty and not moved and not rotated and not mission_changed and not needs_pulse_redraw:
		return

	_redraw_accum = 0.0
	_minimap_dirty = false
	if focus != null:
		_last_focus_pos = focus.global_position
		_last_focus_yaw = focus.global_rotation.y
	_last_mission_active = m_active
	_last_objective_pos = m_pos

	_update_atlas_region()
	if _blip_layer != null:
		_blip_layer.queue_redraw()


func _update_atlas_region() -> void:
	var focus: Node3D = _get_focus_node()
	var half_span: float = _view_span_m * 0.5
	if _expanded:
		_view_center_xz = Vector2(
			(WORLD_MIN_X + WORLD_MAX_X) * 0.5,
			(WORLD_MIN_Z + WORLD_MAX_Z) * 0.5
		)
	elif focus != null:
		var fp: Vector3 = focus.global_position
		_view_center_xz = Vector2(
			clampf(fp.x, WORLD_MIN_X + half_span, WORLD_MAX_X - half_span),
			clampf(fp.z, WORLD_MIN_Z + half_span, WORLD_MAX_Z - half_span)
		)
	else:
		_view_center_xz = Vector2(HQ_WORLD_POS.x, HQ_WORLD_POS.z)

	if _atlas != null:
		var min_wx: float = _view_center_xz.x - half_span
		var min_wz: float = _view_center_xz.y - half_span
		var rx: float = ((min_wx - WORLD_MIN_X) / WORLD_SPAN_X) * _tex_size.x
		var ry: float = ((min_wz - WORLD_MIN_Z) / WORLD_SPAN_Z) * _tex_size.y
		var rw: float = (_view_span_m / WORLD_SPAN_X) * _tex_size.x
		var rh: float = (_view_span_m / WORLD_SPAN_Z) * _tex_size.y
		_atlas.region = Rect2(rx, ry, rw, rh)


func _world_to_map(wp: Vector3, clamp_to_edge: bool = true) -> Vector2:
	var sz: Vector2 = _blip_layer.size if _blip_layer != null else Vector2(_map_px, _map_px)
	var half_span: float = _view_span_m * 0.5
	var u: float = (wp.x - (_view_center_xz.x - half_span)) / _view_span_m
	var v: float = (wp.z - (_view_center_xz.y - half_span)) / _view_span_m
	if clamp_to_edge:
		u = clampf(u, 0.055, 0.945)
		v = clampf(v, 0.055, 0.945)
	return Vector2(u * sz.x, v * sz.y)


func _get_active_objective_pos_safe() -> Dictionary:
	if _mission_mgr == null:
		return {"active": false, "pos": Vector3.ZERO}
	if _mission_mgr.has_method("get_active_objective_pos"):
		var obj_v: Variant = _mission_mgr.call("get_active_objective_pos")
		if obj_v is Vector3:
			var obj_pos := obj_v as Vector3
			return {"active": obj_pos != Vector3.ZERO, "pos": obj_pos}
		return {"active": false, "pos": Vector3.ZERO}
	var m_active: Variant = _mission_mgr.get("mission_active")
	if bool(m_active):
		var vpos_v: Variant = _mission_mgr.get("active_victim_pos")
		if vpos_v is Vector3:
			return {"active": true, "pos": vpos_v as Vector3}
	return {"active": false, "pos": Vector3.ZERO}


func _draw_blips() -> void:
	var focus: Node3D = _get_focus_node()
	if focus == null or _blip_layer == null:
		return

	# AI-planned optimal emergency route polyline (Bedrock LLM / local graph)
	if _ai_route_points.size() >= 2:
		var rcol := Color(1.0, 0.80, 0.22, 0.92) if _ai_route_mode == "heli" else Color(0.24, 0.94, 0.98, 0.90)
		for i in range(_ai_route_points.size() - 1):
			var p0 := _world_to_map(_ai_route_points[i])
			var p1 := _world_to_map(_ai_route_points[i + 1])
			_blip_layer.draw_line(p0, p1, Color(0.03, 0.04, 0.08, 0.85), 4.6)
			_blip_layer.draw_line(p0, p1, rcol, 2.5)
		for i in range(1, _ai_route_points.size() - 1):
			var wp := _world_to_map(_ai_route_points[i])
			_blip_layer.draw_circle(wp, 3.0, rcol)

	# HQ icon (purple badge with crisp white H)
	_draw_hq_marker(_world_to_map(HQ_WORLD_POS))

	# Kia Tasman Pickup marker (cyan diamond)
	if is_instance_valid(_car):
		_draw_car_marker(_world_to_map(_car.global_position))

	# Rescue Helicopter marker (gold rotor-cross)
	if is_instance_valid(_heli):
		_draw_heli_marker(_world_to_map(_heli.global_position))

	# Pulsing Avalanche Objective pin
	var obj_info: Dictionary = _get_active_objective_pos_safe()
	if bool(obj_info["active"]):
		var vpos: Vector3 = obj_info["pos"] as Vector3
		_draw_objective_pin(_world_to_map(vpos))

	# Remote multiplayer teammates
	_draw_remote_player_markers()

	# Player directional heading arrow
	var pt: Vector2 = _world_to_map(focus.global_position)
	var p_yaw: float = focus.global_rotation.y
	var fwd := Vector2(-sin(p_yaw), -cos(p_yaw))
	var rgt := Vector2(-fwd.y, fwd.x)
	var outline_tri := PackedVector2Array([
		pt + fwd * 9.5,
		pt - fwd * 6.5 + rgt * 6.5,
		pt - fwd * 3.5,
		pt - fwd * 6.5 - rgt * 6.5,
	])
	var inner_tri := PackedVector2Array([
		pt + fwd * 7.6,
		pt - fwd * 4.8 + rgt * 4.8,
		pt - fwd * 2.2,
		pt - fwd * 4.8 - rgt * 4.8,
	])
	_blip_layer.draw_colored_polygon(outline_tri, Color(0.03, 0.04, 0.07, 0.92))
	_blip_layer.draw_colored_polygon(inner_tri, Color(0.98, 0.99, 1.0, 1.0))


func _draw_hq_marker(pt: Vector2) -> void:
	var r: float = 6.2
	_blip_layer.draw_rect(Rect2(pt - Vector2(r + 1.2, r + 1.2), Vector2((r + 1.2) * 2.0, (r + 1.2) * 2.0)), Color(0.03, 0.04, 0.08, 0.90))
	_blip_layer.draw_rect(Rect2(pt - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), Color(0.62, 0.38, 0.98, 1.0))
	var w := Color(0.98, 0.98, 1.0, 1.0)
	_blip_layer.draw_line(pt + Vector2(-2.6, -3.2), pt + Vector2(-2.6, 3.2), w, 1.6)
	_blip_layer.draw_line(pt + Vector2(2.6, -3.2), pt + Vector2(2.6, 3.2), w, 1.6)
	_blip_layer.draw_line(pt + Vector2(-2.6, 0.0), pt + Vector2(2.6, 0.0), w, 1.5)


func _draw_car_marker(pt: Vector2) -> void:
	var r: float = 5.4
	var outer := PackedVector2Array([
		pt + Vector2(0.0, -(r + 1.6)),
		pt + Vector2(r + 1.6, 0.0),
		pt + Vector2(0.0, r + 1.6),
		pt + Vector2(-(r + 1.6), 0.0),
	])
	var inner := PackedVector2Array([
		pt + Vector2(0.0, -r),
		pt + Vector2(r, 0.0),
		pt + Vector2(0.0, r),
		pt + Vector2(-r, 0.0),
	])
	_blip_layer.draw_colored_polygon(outer, Color(0.02, 0.04, 0.08, 0.92))
	_blip_layer.draw_colored_polygon(inner, Color(0.24, 0.88, 1.0, 1.0))


func _draw_heli_marker(pt: Vector2) -> void:
	_blip_layer.draw_circle(pt, 6.8, Color(0.02, 0.04, 0.08, 0.90))
	_blip_layer.draw_circle(pt, 5.2, Color(0.98, 0.72, 0.20, 1.0))
	var d: float = 3.2
	_blip_layer.draw_line(pt + Vector2(-d, -d), pt + Vector2(d, d), Color(0.08, 0.06, 0.02, 0.95), 1.6)
	_blip_layer.draw_line(pt + Vector2(d, -d), pt + Vector2(-d, d), Color(0.08, 0.06, 0.02, 0.95), 1.6)


func _draw_objective_pin(pt: Vector2) -> void:
	var pulse: float = 0.5 + 0.5 * sin(_pulse_time * 5.2)
	var ring_r: float = 7.5 + pulse * 7.5
	var ring_a: float = lerpf(0.85, 0.14, pulse)
	_blip_layer.draw_arc(pt, ring_r, 0.0, TAU, 24, Color(1.0, 0.36, 0.18, ring_a), 2.2)
	_blip_layer.draw_circle(pt, 6.8, Color(0.04, 0.02, 0.02, 0.92))
	_blip_layer.draw_circle(pt, 5.0, Color(1.0, 0.30, 0.16, 1.0))
	_blip_layer.draw_circle(pt, 2.0, Color(1.0, 0.92, 0.82, 0.95))


func _draw_remote_player_markers() -> void:
	if _remote_players.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	for pid in _remote_players.keys():
		var entry: Variant = _remote_players[pid]
		var wp: Vector3 = Vector3.ZERO
		var role_s: String = "rescuer"
		var name_s: String = ""
		var valid_entry: bool = false

		if entry is Object and is_instance_valid(entry):
			var obj: Object = entry as Object
			if obj.has_method("get_world_position"):
				wp = obj.call("get_world_position") as Vector3
			elif obj is Node3D:
				wp = (obj as Node3D).global_position
			if obj.has_method("get_role"):
				role_s = String(obj.call("get_role")).to_lower()
			elif obj.get("_role") != null:
				role_s = String(obj.get("_role")).to_lower()
			if obj.get("_player_name") != null:
				name_s = String(obj.get("_player_name"))
			valid_entry = true
		elif entry is Dictionary:
			var d: Dictionary = entry as Dictionary
			var raw_pos: Variant = d.get("pos", Vector3.ZERO)
			if raw_pos is Vector3:
				wp = raw_pos as Vector3
				valid_entry = true
			elif raw_pos is Array and (raw_pos as Array).size() >= 3:
				var arr: Array = raw_pos as Array
				wp = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
				valid_entry = true
			role_s = String(d.get("role", "rescuer")).to_lower()
			name_s = String(d.get("name", ""))

		if not valid_entry:
			continue

		var pt: Vector2 = _world_to_map(wp)
		var is_recep: bool = (role_s == "receptionist")
		var marker_col: Color = Color(0.98, 0.72, 0.24, 1.0) if is_recep else Color(0.32, 0.96, 0.62, 1.0)
		var border_col: Color = Color(0.03, 0.04, 0.08, 0.94)

		if is_recep:
			# Distinct Amber diamond/badge for Receptionist
			var r: float = 5.5
			var outer := PackedVector2Array([
				pt + Vector2(0.0, -(r + 1.6)),
				pt + Vector2(r + 1.6, 0.0),
				pt + Vector2(0.0, r + 1.6),
				pt + Vector2(-(r + 1.6), 0.0),
			])
			var inner := PackedVector2Array([
				pt + Vector2(0.0, -r),
				pt + Vector2(r, 0.0),
				pt + Vector2(0.0, r),
				pt + Vector2(-r, 0.0),
			])
			_blip_layer.draw_colored_polygon(outer, border_col)
			_blip_layer.draw_colored_polygon(inner, marker_col)
		else:
			# High-contrast Emerald circle + crisp white core for Rescuers
			_blip_layer.draw_circle(pt, 6.2, border_col)
			_blip_layer.draw_circle(pt, 4.6, marker_col)
			_blip_layer.draw_circle(pt, 1.8, Color(0.96, 1.0, 0.98, 0.95))

		if _expanded and font != null and name_s != "":
			var label_txt: String = name_s.left(10)
			_blip_layer.draw_string(font, pt + Vector2(8.0, 3.5), label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, marker_col)
