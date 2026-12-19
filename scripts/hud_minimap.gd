class_name HudMinimap
extends CanvasLayer

## Sleek rounded bottom-left HUD Minimap (GTA V / Forza Horizon inspired)
## using a lightweight orthographic top-down SubViewport camera with color-coded
## 2D blip icons, North (N) compass indicator, and [M] expanded / north-up toggle.

const UITheme := preload("res://scripts/ui_theme.gd")

var _player: Node3D
var _car: Node3D
var _heli: Node3D
var _mission_mgr: Node
var _vp: SubViewport
var _cam: Camera3D
var _frame: PanelContainer
var _blip_layer: Control
var _north_lbl: Label
var _expanded: bool = false
var _north_up: bool = true
var _ortho_size: float = 135.0
var _map_px: float = 156.0
var _blips: Array[Dictionary] = []


func setup(player: Node3D, car: Node3D, heli: Node3D, mission_mgr: Node) -> void:
	layer = 11
	_player = player
	_car = car
	_heli = heli
	_mission_mgr = mission_mgr

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_frame = PanelContainer.new()
	_frame.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_frame.offset_left = 20.0
	_frame.offset_top = -246.0
	_frame.offset_right = 192.0
	_frame.offset_bottom = -78.0
	_frame.add_theme_stylebox_override("panel", UITheme.make_rounded_glass(Color(0.055, 0.075, 0.11, 0.90), Color(0.76, 0.56, 1.0, 0.55), 18, 6, 6))
	root.add_child(_frame)

	var container := Control.new()
	container.custom_minimum_size = Vector2(_map_px, _map_px)
	container.clip_contents = true
	_frame.add_child(container)

	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	container.add_child(svc)

	_vp = SubViewport.new()
	_vp.size = Vector2i(220, 220)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.transparent_bg = false
	_vp.world_3d = player.get_world_3d()
	svc.add_child(_vp)

	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = _ortho_size
	_cam.near = 1.0
	_cam.far = 900.0
	_cam.current = true
	_vp.add_child(_cam)

	# 2D Blip overlay drawn crisp on top of the minimap feed
	_blip_layer = Control.new()
	_blip_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blip_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blip_layer.draw.connect(_draw_blips)
	container.add_child(_blip_layer)

	_north_lbl = Label.new()
	_north_lbl.text = "N"
	_north_lbl.add_theme_font_size_override("font_size", 10)
	_north_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.34))
	_north_lbl.position = Vector2(_map_px * 0.5 - 4.0, 4.0)
	container.add_child(_north_lbl)

	var hint := Label.new()
	hint.text = "[M] MAP"
	hint.add_theme_font_size_override("font_size", 9)
	hint.add_theme_color_override("font_color", Color(0.84, 0.90, 1.0, 0.78))
	hint.position = Vector2(8.0, _map_px - 16.0)
	container.add_child(hint)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		toggle_expand()
		get_viewport().set_input_as_handled()


func toggle_expand() -> void:
	_expanded = not _expanded
	_ortho_size = 320.0 if _expanded else 135.0
	_map_px = 280.0 if _expanded else 156.0
	if _cam:
		_cam.size = _ortho_size
	if _frame:
		_frame.offset_left = 20.0
		_frame.offset_top = -370.0 if _expanded else -246.0
		_frame.offset_right = 20.0 + _map_px + 12.0
		_frame.offset_bottom = -78.0
	if _north_lbl:
		_north_lbl.position = Vector2(_map_px * 0.5 - 4.0, 4.0)


func _get_focus_node() -> Node3D:
	if is_instance_valid(_car) and _car.get("entity") and _car.get("entity").is_active:
		return _car
	if is_instance_valid(_heli) and _heli.get("entity") and _heli.get("entity").is_active:
		return _heli
	return _player


func _process(_d: float) -> void:
	var focus := _get_focus_node()
	if focus == null or _cam == null:
		return
	var p := focus.global_position
	var yaw := 0.0 if _north_up else focus.global_rotation.y
	_cam.position = Vector3(p.x, p.y + 240.0, p.z)
	_cam.rotation = Vector3(-PI * 0.5, yaw, 0.0)
	_blip_layer.queue_redraw()


func _world_to_map(wp: Vector3, center: Vector3, yaw: float) -> Vector2:
	var sz := _blip_layer.size
	var dx := wp.x - center.x
	var dz := wp.z - center.z
	var c := cos(-yaw)
	var s := sin(-yaw)
	var rx := dx * c - dz * s
	var rz := dx * s + dz * c
	var half := _ortho_size * 0.5
	var uv := Vector2(rx / (half * 2.0) + 0.5, rz / (half * 2.0) + 0.5)
	return Vector2(clampf(uv.x, 0.06, 0.94) * sz.x, clampf(uv.y, 0.06, 0.94) * sz.y)


func _draw_blips() -> void:
	var focus := _get_focus_node()
	if focus == null:
		return
	var center := focus.global_position
	var yaw := 0.0 if _north_up else focus.global_rotation.y
	var sz := _blip_layer.size

	# Static Rescue HQ marker
	_draw_dot(_world_to_map(Vector3(15.0, 29.0, -48.0), center, yaw), Color(0.78, 0.52, 1.0), 5.0)
	# Kia Pickup marker
	if is_instance_valid(_car):
		_draw_dot(_world_to_map(_car.global_position, center, yaw), Color(0.32, 0.90, 1.0), 4.6)
	# Rescue Helicopter marker
	if is_instance_valid(_heli):
		_draw_dot(_world_to_map(_heli.global_position, center, yaw), Color(0.98, 0.72, 0.24), 4.8)
	# Active SOS Mission marker (pulsing orange!)
	if _mission_mgr and _mission_mgr.get("mission_active"):
		var vpos: Vector3 = _mission_mgr.get("active_victim_pos")
		_draw_dot(_world_to_map(vpos, center, yaw), Color(1.0, 0.34, 0.20), 6.2)

	# Player heading arrow centered on minimap
	var mid := sz * 0.5
	var p_yaw := focus.global_rotation.y - yaw
	var fwd := Vector2(-sin(p_yaw), -cos(p_yaw))
	var rgt := Vector2(-fwd.y, fwd.x)
	var tri := PackedVector2Array([
		mid + fwd * 8.0,
		mid - fwd * 5.0 + rgt * 5.0,
		mid - fwd * 5.0 - rgt * 5.0,
	])
	_blip_layer.draw_colored_polygon(tri, Color(0.98, 0.98, 1.0))


func _draw_dot(pt: Vector2, col: Color, r: float) -> void:
	_blip_layer.draw_circle(pt, r + 1.5, Color(0.03, 0.04, 0.06, 0.85))
	_blip_layer.draw_circle(pt, r, col)
