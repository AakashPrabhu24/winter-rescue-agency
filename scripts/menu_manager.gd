extends Control

const GAME_WORLD_SCENE_PATH: String = "res://scenes/game_world.tscn"

enum Screen {
	MAIN_MENU,
	SOLO_CHARACTER_SELECT,
	MULTIPLAYER,
	LIVE_LOBBY,
	HOW_TO_PLAY,
	OPTIONS,
}

const SLOT_DEFS := [
	{"slot": 0, "role": "receptionist", "title": "RECEPTIONIST · Agency Desk Operator", "model": "Business Man.glb"},
	{"slot": 1, "role": "rescuer", "title": "RESCUER 1 · Field & Heli Crew", "model": "Swat.glb"},
	{"slot": 2, "role": "rescuer", "title": "RESCUER 2 · Field & Heli Crew", "model": "Swat.glb"},
	{"slot": 3, "role": "rescuer", "title": "RESCUER 3 · Field & Heli Crew", "model": "Swat.glb"},
]

var _rail: PanelContainer
var _loading_label: Label
var _panels: Dictionary = {}
var _active_screen: Screen = Screen.MAIN_MENU
var _nm_bound: bool = false
var _world_scene_load_requested: bool = false
var _waiting_for_world_scene: bool = false

# Live day/night widget refs
var _day_night: DayNightSystem
var _ui_hidden: bool = false
var _solo_character_select: OptionButton

# Multiplayer Setup controls
var _mp_name_input: LineEdit
var _mp_ws_input: LineEdit
var _mp_join_code_input: LineEdit
var _mp_status_label: Label

# Live Lobby controls
var _lobby_room_label: Label
var _lobby_conn_badge: Label
var _lobby_slots_box: VBoxContainer
var _lobby_slot_buttons: Array[Button] = []
var _lobby_slot_title_labels: Array[Label] = []
var _lobby_slot_status_labels: Array[Label] = []
var _lobby_status_label: Label
var _lobby_start_btn: Button
var _lobby_start_label: Label


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_music("menu", 0.8)
	var cg := get_node_or_null("/root/CursorGuard")
	if cg and cg.has_method("unlock_cursor"):
		cg.call("unlock_cursor")
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	_find_day_night()
	if OS.has_feature("web"):
		_optimize_menu_backdrop_for_web()
	_build_sidebar_rail()
	_build_all_screens()
	_bind_network_manager()
	_show_screen(Screen.MAIN_MENU)
	_build_loading_overlay()


func _process(_delta: float) -> void:
	if not _waiting_for_world_scene:
		return
	var progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(GAME_WORLD_SCENE_PATH, progress)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		var ratio: float = float(progress[0]) if not progress.is_empty() else 0.0
		_loading_label.text = "PREPARING THE FIELD  ·  %d%%" % int(round(ratio * 100.0))
		return
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		var world_scene := ResourceLoader.load_threaded_get(GAME_WORLD_SCENE_PATH) as PackedScene
		if world_scene:
			_finish_game_world_transition(world_scene)
			return
	# A platform may not support threaded scene loading. Fall back only at the
	# transition, after the player has requested to enter the world.
	var fallback_scene := load(GAME_WORLD_SCENE_PATH) as PackedScene
	if fallback_scene:
		_finish_game_world_transition(fallback_scene)
	else:
		_waiting_for_world_scene = false
		_loading_label.text = "WORLD LOAD FAILED  ·  PLEASE RELOAD"
		_rail.visible = true


func _build_loading_overlay() -> void:
	_loading_label = Label.new()
	_loading_label.visible = false
	_loading_label.z_index = 100
	_loading_label.set_anchors_preset(Control.PRESET_CENTER)
	_loading_label.offset_left = -190.0
	_loading_label.offset_top = 150.0
	_loading_label.offset_right = 190.0
	_loading_label.offset_bottom = 190.0
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_loading_label.add_theme_font_size_override("font_size", 16)
	_loading_label.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	add_child(_loading_label)


func _request_game_world_preload() -> void:
	var status := ResourceLoader.load_threaded_get_status(GAME_WORLD_SCENE_PATH)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
		_world_scene_load_requested = true
		return
	_world_scene_load_requested = ResourceLoader.load_threaded_request(GAME_WORLD_SCENE_PATH, "PackedScene") == OK


func _start_game_world_transition() -> void:
	var progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(GAME_WORLD_SCENE_PATH, progress)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		var world_scene := ResourceLoader.load_threaded_get(GAME_WORLD_SCENE_PATH) as PackedScene
		if world_scene:
			_finish_game_world_transition(world_scene)
			return
	if not _world_scene_load_requested:
		_request_game_world_preload()
		status = ResourceLoader.load_threaded_get_status(GAME_WORLD_SCENE_PATH, progress)
		if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			var direct_scene := load(GAME_WORLD_SCENE_PATH) as PackedScene
			if direct_scene:
				_finish_game_world_transition(direct_scene)
			return
	_waiting_for_world_scene = true
	_rail.visible = false
	_loading_label.visible = true
	_loading_label.text = "PREPARING THE FIELD  ·  %d%%" % int(round((float(progress[0]) if not progress.is_empty() else 0.0) * 100.0))


func _finish_game_world_transition(world_scene: PackedScene) -> void:
	_waiting_for_world_scene = false
	_loading_label.visible = false
	get_tree().change_scene_to_packed(world_scene)


func _optimize_menu_backdrop_for_web() -> void:
	var vp := get_viewport()
	if vp:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.scaling_3d_scale = 0.75
	var root_node := get_tree().current_scene
	if root_node == null and get_parent() and get_parent().get_parent():
		root_node = get_parent().get_parent()
	if root_node == null:
		return
	var bg := root_node.get_node_or_null("Background3D")
	if bg == null:
		return
	var snow := bg.get_node_or_null("FallingSnow") as GPUParticles3D
	if snow:
		snow.emitting = false
		snow.visible = false
	var sun := bg.get_node_or_null("SunLight") as DirectionalLight3D
	if sun:
		sun.shadow_enabled = false
	var cam := bg.get_node_or_null("Camera3D") as Camera3D
	if cam:
		cam.far = 260.0
	var env_node := bg.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env_node and env_node.environment:
		env_node.environment.glow_enabled = false
	for lt in bg.find_children("*", "Light3D", true, false):
		if lt is OmniLight3D or lt is SpotLight3D:
			(lt as Light3D).shadow_enabled = false
	for mi in bg.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _gs() -> Node:
	return get_node_or_null("/root/GameState")


func _nm() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _bind_network_manager() -> void:
	if _nm_bound:
		return
	var nm := _nm()
	if nm == null:
		return
	_nm_bound = true
	if nm.has_signal("room_created") and not nm.is_connected("room_created", _on_nm_room_created):
		nm.connect("room_created", _on_nm_room_created)
	if nm.has_signal("room_joined") and not nm.is_connected("room_joined", _on_nm_room_joined):
		nm.connect("room_joined", _on_nm_room_joined)
	if nm.has_signal("lobby_updated") and not nm.is_connected("lobby_updated", _on_nm_lobby_updated):
		nm.connect("lobby_updated", _on_nm_lobby_updated)
	if nm.has_signal("game_started") and not nm.is_connected("game_started", _on_nm_game_started):
		nm.connect("game_started", _on_nm_game_started)
	if nm.has_signal("server_error") and not nm.is_connected("server_error", _on_nm_server_error):
		nm.connect("server_error", _on_nm_server_error)
	if nm.has_signal("connection_failed") and not nm.is_connected("connection_failed", _on_nm_connection_failed):
		nm.connect("connection_failed", _on_nm_connection_failed)
	if nm.has_signal("connection_state_changed") and not nm.is_connected("connection_state_changed", _on_nm_connection_state_changed):
		nm.connect("connection_state_changed", _on_nm_connection_state_changed)


func _find_day_night() -> void:
	var root_node := get_tree().current_scene
	if root_node == null and get_parent() and get_parent().get_parent():
		root_node = get_parent().get_parent()
	if root_node:
		var bg := root_node.get_node_or_null("Background3D")
		if bg:
			_day_night = bg.get_node_or_null("DayNightSystem") as DayNightSystem


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_H:
			_toggle_ui_visibility()
		elif event.keycode == KEY_T and _day_night:
			_day_night.cycle_speed()
		elif event.keycode == KEY_N and _day_night:
			_day_night.cycle_phase()


func _toggle_ui_visibility() -> void:
	_ui_hidden = not _ui_hidden
	if _rail:
		_rail.visible = not _ui_hidden


func _build_sidebar_rail() -> void:
	_rail = PanelContainer.new()
	_rail.anchor_left = 0.042
	_rail.anchor_right = 0.338
	_rail.anchor_top = 0.0
	_rail.anchor_bottom = 1.0
	_rail.offset_left = 0.0
	_rail.offset_right = 0.0
	_rail.offset_top = 0.0
	_rail.offset_bottom = 0.0

	var bg_tex := StyleBoxTexture.new()
	bg_tex.texture = RescueUITheme.get_dark_grain()
	bg_tex.content_margin_left = 26
	bg_tex.content_margin_right = 26
	bg_tex.content_margin_top = 28
	bg_tex.content_margin_bottom = 24
	_rail.add_theme_stylebox_override("panel", bg_tex)
	add_child(_rail)


func _build_all_screens() -> void:
	_panels[Screen.MAIN_MENU] = _build_main_menu()
	_panels[Screen.SOLO_CHARACTER_SELECT] = _build_solo_character_select()
	_panels[Screen.MULTIPLAYER] = _build_multiplayer()
	_panels[Screen.LIVE_LOBBY] = _build_live_lobby()
	_panels[Screen.HOW_TO_PLAY] = _build_how_to_play()
	_panels[Screen.OPTIONS] = _build_options()

	for panel in _panels.values():
		_rail.add_child(panel)


func _show_screen(screen: Screen) -> void:
	_active_screen = screen
	for key in _panels:
		_panels[key].visible = (key == screen)
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_music("menu", 0.65)


func _make_screen_root() -> VBoxContainer:
	var root_vb := VBoxContainer.new()
	root_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vb.add_theme_constant_override("separation", 10)
	return root_vb


func _build_hero_title(top_word: String, bottom_word: String, compact := false) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", -6 if not compact else -2)

	var sf := RescueUITheme.get_serif_font()

	var top_row := HBoxContainer.new()
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_row.add_theme_constant_override("separation", 6)
	if not compact:
		top_row.add_child(RescueUITheme.TitleWing.new(false, Vector2(46, 18)))

	var top_lbl := Label.new()
	top_lbl.text = top_word
	top_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if sf:
		top_lbl.add_theme_font_override("font", sf)
	top_lbl.add_theme_font_size_override("font_size", 46 if not compact else 26)
	top_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	top_lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.09, 0.96))
	top_lbl.add_theme_constant_override("outline_size", 5)
	top_lbl.add_theme_color_override("font_shadow_color", Color(0.04, 0.02, 0.08, 0.85))
	top_lbl.add_theme_constant_override("shadow_offset_y", 4)
	top_row.add_child(top_lbl)

	if not compact:
		top_row.add_child(RescueUITheme.TitleWing.new(true, Vector2(46, 18)))
	vb.add_child(top_row)

	var bot_lbl := Label.new()
	bot_lbl.text = bottom_word
	bot_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if sf:
		bot_lbl.add_theme_font_override("font", sf)
	bot_lbl.add_theme_font_size_override("font_size", 56 if not compact else 30)
	bot_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	bot_lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.09, 0.96))
	bot_lbl.add_theme_constant_override("outline_size", 6)
	bot_lbl.add_theme_color_override("font_shadow_color", Color(0.04, 0.02, 0.08, 0.85))
	bot_lbl.add_theme_constant_override("shadow_offset_y", 5)
	vb.add_child(bot_lbl)

	var crest_wrap := CenterContainer.new()
	var crest := RescueUITheme.TitleCrestDivider.new(Vector2(150 if not compact else 104, 30 if not compact else 18))
	crest_wrap.add_child(crest)
	vb.add_child(crest_wrap)

	return vb


func _add_glyph_button(
	parent: Control,
	text: String,
	callback: Callable,
	primary := false,
	glyph_kind := "options",
	width_ratio := 0.72
) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.custom_minimum_size = Vector2(316 if primary else int(330.0 * width_ratio), 52 if primary else 40)
	RescueUITheme.style_button(btn, primary, RescueUITheme.ACCENT_PRIMARY, 19 if primary else 15)
	btn.pressed.connect(callback)
	btn.pressed.connect(func() -> void:
		var audio := get_node_or_null("/root/AudioManager")
		if audio: audio.play_ui_click()
	)
	btn.mouse_entered.connect(func() -> void:
		var audio := get_node_or_null("/root/AudioManager")
		if audio: audio.play_ui_hover()
	)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14 if primary else 12)
	btn.add_child(row)

	var g_size := Vector2(54, 18) if primary else Vector2(30, 18)
	row.add_child(RescueUITheme.MenuGlyph.new(glyph_kind, false, g_size))

	var lbl := Label.new()
	lbl.name = "BtnText"
	lbl.text = text.to_upper()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var uf := RescueUITheme.get_ui_font()
	if uf:
		lbl.add_theme_font_override("font", uf)
	lbl.add_theme_font_size_override("font_size", 18 if primary else 15)
	lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	row.add_child(lbl)

	row.add_child(RescueUITheme.MenuGlyph.new(glyph_kind, true, g_size))

	parent.add_child(btn)
	return btn


func _add_spacer(parent: Control, expand := false, min_h := 8) -> void:
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, min_h)
	if expand:
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(sp)


func _make_field_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	var uf := RescueUITheme.get_ui_font()
	if uf:
		lbl.add_theme_font_override("font", uf)
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	return lbl


# --- 1. Main Menu ---
func _build_main_menu() -> Control:
	var vb := _make_screen_root()
	_add_spacer(vb, false, 14)
	vb.add_child(_build_hero_title("RESCUE", "AGENCY", false))
	_add_spacer(vb, false, 18)

	_add_glyph_button(vb, "SOLO PLAY", _on_solo_play_pressed, true, "primary", 0.96)
	_add_spacer(vb, false, 2)
	_add_glyph_button(vb, "MULTIPLAYER", _on_open_multiplayer_pressed, false, "host", 0.72)
	_add_glyph_button(vb, "HOW TO PLAY", func(): _show_screen(Screen.HOW_TO_PLAY), false, "join", 0.72)
	_add_glyph_button(vb, "CREDITS", _show_credits, false, "join", 0.72)
	_add_glyph_button(vb, "OPTIONS", func(): _show_screen(Screen.OPTIONS), false, "options", 0.72)
	if not OS.has_feature("web"):
		_add_glyph_button(vb, "EXIT", func(): get_tree().quit(), false, "exit", 0.72)

	_add_spacer(vb, true, 10)
	return vb



func _show_credits() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Credits and licenses"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	dialog.get_label().hide()
	var text_view := RichTextLabel.new()
	text_view.text = FileAccess.get_file_as_string("res://CREDITS.txt")
	text_view.scroll_active = true
	text_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text_view.offset_left = 14
	text_view.offset_top = 12
	text_view.offset_right = -14
	text_view.offset_bottom = -52
	dialog.add_child(text_view)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.close_requested.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(680, 480))


func _on_solo_play_pressed() -> void:
	var gs := _gs()
	if gs:
		if gs.has_method("reset_multiplayer_session"):
			gs.call("reset_multiplayer_session")
		if gs.has_method("set_multiplayer_role"):
			gs.call("set_multiplayer_role", "rescuer")
	_show_screen(Screen.SOLO_CHARACTER_SELECT)
	_request_game_world_preload()


func _build_solo_character_select() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("SOLO", "CHARACTER", true))
	var hint := _make_field_label("Solo: play as BOTH Receptionist & Rescuer")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)
	_solo_character_select = OptionButton.new()
	_solo_character_select.custom_minimum_size = Vector2(280, 42)
	_solo_character_select.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	RescueUITheme.style_button(_solo_character_select, false, RescueUITheme.ACCENT_CYAN, 13)
	var gs := _gs()
	var options: Array[Dictionary] = gs.call("get_solo_character_options") if gs and gs.has_method("get_solo_character_options") else []
	var selected_idx: int = 0
	for i in range(options.size()):
		var option: Dictionary = options[i]
		_solo_character_select.add_item(String(option.get("name", "Character")))
		if gs and String(option.get("path", "")) == String(gs.get("solo_character_model")):
			selected_idx = i
	_solo_character_select.select(selected_idx)
	_solo_character_select.item_selected.connect(_on_solo_character_selected)
	vb.add_child(_solo_character_select)
	_add_spacer(vb, false, 4)
	_add_glyph_button(vb, "START SOLO", _on_start_solo_pressed, true, "primary", 0.96)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


func _on_solo_character_selected(index: int) -> void:
	var gs := _gs()
	if gs == null or not gs.has_method("get_solo_character_options"):
		return
	var options: Array[Dictionary] = gs.call("get_solo_character_options")
	if index >= 0 and index < options.size() and gs.has_method("set_solo_character"):
		gs.call("set_solo_character", String(options[index].get("path", "")))


func _on_start_solo_pressed() -> void:
	var gs := _gs()
	if gs:
		if gs.has_method("reset_multiplayer_session"):
			gs.call("reset_multiplayer_session")
		if _solo_character_select:
			_on_solo_character_selected(_solo_character_select.selected)
	_start_game_world_transition()


func _on_open_multiplayer_pressed() -> void:
	var gs := _gs()
	if gs:
		if _mp_name_input:
			var dn: String = str(gs.get("display_name"))
			_mp_name_input.text = dn if not dn.is_empty() else "Responder"
		if _mp_ws_input:
			var ep: String = str(gs.get("ws_endpoint"))
			_mp_ws_input.text = ep if not ep.is_empty() else "ws://127.0.0.1:8765"
	if _mp_status_label:
		_mp_status_label.text = ""
	_show_screen(Screen.MULTIPLAYER)
	_request_game_world_preload()


# --- 2. Multiplayer Setup Screen ---
func _build_multiplayer() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("CO-OP", "MULTIPLAYER", true))

	var gs := _gs()
	var init_name: String = "Responder"
	var init_ws: String = "ws://127.0.0.1:8765"
	if gs:
		var dn: String = str(gs.get("display_name"))
		if not dn.is_empty():
			init_name = dn
		var ep: String = str(gs.get("ws_endpoint"))
		if not ep.is_empty():
			init_ws = ep

	vb.add_child(_make_field_label("Player Name"))
	_mp_name_input = LineEdit.new()
	_mp_name_input.text = init_name
	_mp_name_input.max_length = 18
	_mp_name_input.placeholder_text = "Responder"
	RescueUITheme.style_input(_mp_name_input)
	vb.add_child(_mp_name_input)

	vb.add_child(_make_field_label("WebSocket Server URL"))
	_mp_ws_input = LineEdit.new()
	_mp_ws_input.text = init_ws
	_mp_ws_input.placeholder_text = "ws://127.0.0.1:8765"
	RescueUITheme.style_input(_mp_ws_input)
	_mp_ws_input.focus_exited.connect(func(): _persist_ws_endpoint())
	_mp_ws_input.text_submitted.connect(func(_t: String): _persist_ws_endpoint())
	vb.add_child(_mp_ws_input)

	_add_spacer(vb, false, 4)
	_add_glyph_button(vb, "CREATE ROOM", _on_create_room_pressed, true, "primary", 0.96)

	vb.add_child(_make_field_label("Join Existing Room"))
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	_mp_join_code_input = LineEdit.new()
	_mp_join_code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mp_join_code_input.max_length = 4
	_mp_join_code_input.placeholder_text = "4-Letter Code (e.g. RESQ)"
	RescueUITheme.style_input(_mp_join_code_input)
	_mp_join_code_input.text_changed.connect(_on_join_code_text_changed)
	join_row.add_child(_mp_join_code_input)

	var join_btn := Button.new()
	join_btn.text = "JOIN ROOM"
	join_btn.custom_minimum_size = Vector2(118, 38)
	RescueUITheme.style_button(join_btn, false, RescueUITheme.ACCENT_CYAN, 13)
	join_btn.pressed.connect(_on_join_room_pressed)
	join_row.add_child(join_btn)
	vb.add_child(join_row)

	_mp_status_label = Label.new()
	_mp_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mp_status_label.custom_minimum_size = Vector2(0, 32)
	_mp_status_label.add_theme_font_size_override("font_size", 12)
	_mp_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.56))
	vb.add_child(_mp_status_label)

	_add_spacer(vb, true, 6)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


func _on_join_code_text_changed(new_text: String) -> void:
	if _mp_join_code_input == null:
		return
	var filtered := ""
	for i in range(new_text.length()):
		var ch := new_text[i].to_upper()
		if ch >= "A" and ch <= "Z":
			filtered += ch
	if filtered.length() > 4:
		filtered = filtered.substr(0, 4)
	if filtered != new_text:
		var caret: int = _mp_join_code_input.caret_column
		_mp_join_code_input.text = filtered
		_mp_join_code_input.caret_column = mini(caret, filtered.length())


func _sanitize_player_name() -> String:
	var raw := _mp_name_input.text.strip_edges() if _mp_name_input else ""
	if raw.is_empty():
		raw = "Responder"
	if raw.length() > 18:
		raw = raw.substr(0, 18)
	if _mp_name_input:
		_mp_name_input.text = raw
	var gs := _gs()
	if gs:
		gs.set("display_name", raw)
	return raw


func _persist_ws_endpoint() -> String:
	var url := _mp_ws_input.text.strip_edges() if _mp_ws_input else "ws://127.0.0.1:8765"
	if url.is_empty():
		url = "ws://127.0.0.1:8765"
	if _mp_ws_input:
		_mp_ws_input.text = url
	var gs := _gs()
	if gs and gs.has_method("save_ws_endpoint"):
		gs.call("save_ws_endpoint", url)
	return url


func _random_4_letter_code() -> String:
	const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	var code := ""
	for _i in range(4):
		code += LETTERS[randi() % LETTERS.length()]
	return code


func _set_mp_status(msg: String, color: Color = Color(1.0, 0.48, 0.56)) -> void:
	if _mp_status_label:
		_mp_status_label.add_theme_color_override("font_color", color)
		_mp_status_label.text = msg


func _on_create_room_pressed() -> void:
	_bind_network_manager()
	var pname := _sanitize_player_name()
	var ws_url := _persist_ws_endpoint()
	var code := _random_4_letter_code()
	var nm := _nm()
	if nm == null:
		_set_mp_status("NetworkManager is unavailable offline. Use SOLO PLAY or start multiplayer host.", Color(1.0, 0.56, 0.44))
		return
	_set_mp_status("Connecting to %s..." % ws_url, RescueUITheme.ACCENT_CYAN)
	nm.call("connect_and_create_room", ws_url, pname, code)


func _on_join_room_pressed() -> void:
	_bind_network_manager()
	var pname := _sanitize_player_name()
	var ws_url := _persist_ws_endpoint()
	var code := _mp_join_code_input.text.strip_edges().to_upper() if _mp_join_code_input else ""
	if code.length() != 4:
		_set_mp_status("Enter a 4-letter A-Z room code (e.g. RESQ).", Color(1.0, 0.48, 0.56))
		return
	var nm := _nm()
	if nm == null:
		_set_mp_status("NetworkManager is unavailable offline. Use SOLO PLAY or start multiplayer host.", Color(1.0, 0.56, 0.44))
		return
	_set_mp_status("Joining room %s..." % code, RescueUITheme.ACCENT_CYAN)
	nm.call("connect_and_join_room", ws_url, code, pname)


# --- 3. Live Lobby Screen ---
func _build_live_lobby() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("MISSION", "LOBBY", true))

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	_lobby_room_label = Label.new()
	_lobby_room_label.text = "ROOM: ----"
	_lobby_room_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var uf := RescueUITheme.get_ui_font()
	if uf:
		_lobby_room_label.add_theme_font_override("font", uf)
	_lobby_room_label.add_theme_font_size_override("font_size", 16)
	_lobby_room_label.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	hdr.add_child(_lobby_room_label)

	_lobby_conn_badge = Label.new()
	_lobby_conn_badge.text = "CONNECTING..."
	if uf:
		_lobby_conn_badge.add_theme_font_override("font", uf)
	_lobby_conn_badge.add_theme_font_size_override("font_size", 11)
	_lobby_conn_badge.add_theme_color_override("font_color", RescueUITheme.ACCENT_AMBER)
	hdr.add_child(_lobby_conn_badge)
	vb.add_child(hdr)
	var role_hint := _make_field_label("4 seats · exactly 1 Receptionist · 3 Rescuers")
	role_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(role_hint)

	_lobby_slots_box = VBoxContainer.new()
	_lobby_slots_box.add_theme_constant_override("separation", 7)
	vb.add_child(_lobby_slots_box)

	_lobby_slot_buttons.clear()
	_lobby_slot_title_labels.clear()
	_lobby_slot_status_labels.clear()

	for slot_def in SLOT_DEFS:
		var idx: int = int(slot_def["slot"])
		var is_rec: bool = (slot_def["role"] == "receptionist")
		var accent := RescueUITheme.ACCENT_AMBER if is_rec else RescueUITheme.ACCENT_CYAN

		var btn := Button.new()
		btn.text = ""
		btn.custom_minimum_size = Vector2(0, 52)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		RescueUITheme.style_button(btn, false, accent, 12)
		var captured_idx := idx
		btn.pressed.connect(func(): _on_slot_clicked(captured_idx))

		var slot_vb := VBoxContainer.new()
		slot_vb.set_anchors_preset(Control.PRESET_FULL_RECT)
		slot_vb.alignment = BoxContainer.ALIGNMENT_CENTER
		slot_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot_vb.add_theme_constant_override("separation", 2)
		btn.add_child(slot_vb)

		var title_lbl := Label.new()
		title_lbl.text = "%s [%s]" % [slot_def["title"], slot_def["model"]]
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if uf:
			title_lbl.add_theme_font_override("font", uf)
		title_lbl.add_theme_font_size_override("font_size", 11)
		title_lbl.add_theme_color_override("font_color", accent)
		slot_vb.add_child(title_lbl)

		var occ_lbl := Label.new()
		occ_lbl.text = "OPEN · CLICK TO CLAIM"
		occ_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if uf:
			occ_lbl.add_theme_font_override("font", uf)
		occ_lbl.add_theme_font_size_override("font_size", 13)
		occ_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
		slot_vb.add_child(occ_lbl)

		_lobby_slots_box.add_child(btn)
		_lobby_slot_buttons.append(btn)
		_lobby_slot_title_labels.append(title_lbl)
		_lobby_slot_status_labels.append(occ_lbl)

	_lobby_status_label = Label.new()
	_lobby_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_status_label.custom_minimum_size = Vector2(0, 22)
	_lobby_status_label.add_theme_font_size_override("font_size", 12)
	_lobby_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.56))
	vb.add_child(_lobby_status_label)

	_add_spacer(vb, true, 4)
	_lobby_start_btn = _add_glyph_button(vb, "START MISSION", _on_start_mission_pressed, true, "primary", 0.96)
	_lobby_start_btn.add_theme_stylebox_override(
		"disabled",
		RescueUITheme.make_sharp_box(Color(0.19, 0.19, 0.22, 0.92), Color(1.0, 1.0, 1.0, 0.12), 18, 12, 1)
	)
	_lobby_start_label = _lobby_start_btn.find_child("BtnText", true, false) as Label

	_add_glyph_button(vb, "LEAVE", _on_leave_lobby_pressed, false, "back", 0.72)
	_refresh_lobby_ui()
	return vb


func _on_slot_clicked(slot_idx: int) -> void:
	var gs := _gs()
	var nm := _nm()
	if gs == null or nm == null:
		return

	var players_raw = gs.get("lobby_players")
	var players: Dictionary = players_raw if players_raw is Dictionary else {}
	var my_id: String = str(gs.get("player_id"))

	for pid in players.keys():
		var entry = players[pid]
		if entry is Dictionary and int(entry.get("slot", -1)) == slot_idx:
			var occ_id := str(entry.get("player_id", pid))
			if occ_id == my_id:
				return
			if _lobby_status_label:
				_lobby_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.56))
				if slot_idx == 0:
					_lobby_status_label.text = "The single Receptionist seat is already claimed by %s." % str(entry.get("name", "Player"))
				else:
					_lobby_status_label.text = "Slot %d is already claimed by %s." % [slot_idx + 1, str(entry.get("name", "Player"))]
			return

	if _lobby_status_label:
		_lobby_status_label.text = ""
	var role := "receptionist" if slot_idx == 0 else "rescuer"
	nm.call("claim_role", role, slot_idx)


func _on_start_mission_pressed() -> void:
	var gs := _gs()
	var nm := _nm()
	if gs == null or nm == null:
		return
	if not bool(gs.get("is_host")):
		return
	nm.call("start_game", {})


func _on_leave_lobby_pressed() -> void:
	var nm := _nm()
	if nm and nm.has_method("disconnect_from_server"):
		nm.call("disconnect_from_server", false)
	var gs := _gs()
	if gs and gs.has_method("reset_multiplayer_session"):
		gs.call("reset_multiplayer_session")
	if _lobby_status_label:
		_lobby_status_label.text = ""
	_show_screen(Screen.MAIN_MENU)


func _refresh_lobby_ui() -> void:
	var gs := _gs()
	var code := "----"
	var my_id := ""
	var host_flag := false
	var players: Dictionary = {}
	if gs:
		var rc := str(gs.get("room_code"))
		if not rc.is_empty():
			code = rc
		my_id = str(gs.get("player_id"))
		host_flag = bool(gs.get("is_host"))
		var lp = gs.get("lobby_players")
		if lp is Dictionary:
			players = lp

	if _lobby_room_label:
		_lobby_room_label.text = "ROOM: %s" % code

	var slot_occupants: Dictionary = {}
	for pid in players.keys():
		var entry = players[pid]
		if entry is Dictionary:
			var s_idx: int = int(entry.get("slot", -1))
			if s_idx >= 0 and s_idx < SLOT_DEFS.size() and not slot_occupants.has(s_idx):
				slot_occupants[s_idx] = entry

	for idx in range(SLOT_DEFS.size()):
		if idx >= _lobby_slot_buttons.size():
			continue
		var btn := _lobby_slot_buttons[idx]
		var occ_lbl := _lobby_slot_status_labels[idx]
		var slot_def: Dictionary = SLOT_DEFS[idx]
		var is_rec: bool = (slot_def["role"] == "receptionist")
		var accent := RescueUITheme.ACCENT_AMBER if is_rec else RescueUITheme.ACCENT_CYAN

		if slot_occupants.has(idx):
			var occ: Dictionary = slot_occupants[idx]
			var occ_id: String = str(occ.get("player_id", ""))
			var occ_name: String = str(occ.get("name", "Responder"))
			var badges := ""
			if bool(occ.get("is_host", false)):
				badges += " (HOST)"
			if occ_id == my_id and not my_id.is_empty():
				badges += " (YOU)"
			occ_lbl.text = "%s%s" % [occ_name, badges]
			var is_me := (occ_id == my_id and not my_id.is_empty())
			btn.disabled = not is_me
			if is_me:
				occ_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_LIME)
				btn.add_theme_stylebox_override(
					"normal",
					RescueUITheme.make_sharp_box(Color(0.18, 0.23, 0.19, 0.96), RescueUITheme.ACCENT_LIME, 12, 6, 1)
				)
				btn.add_theme_stylebox_override(
					"hover",
					RescueUITheme.make_sharp_box(Color(0.20, 0.26, 0.21, 0.98), RescueUITheme.ACCENT_LIME, 12, 6, 1)
				)
			else:
				occ_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
				var locked_box := RescueUITheme.make_sharp_box(Color(0.17, 0.17, 0.20, 0.94), Color(accent.r, accent.g, accent.b, 0.35), 12, 6, 1)
				btn.add_theme_stylebox_override("normal", locked_box)
				btn.add_theme_stylebox_override("disabled", locked_box)
		else:
			btn.disabled = false
			occ_lbl.text = "OPEN · CLICK TO CLAIM"
			occ_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
			btn.add_theme_stylebox_override(
				"normal",
				RescueUITheme.make_sharp_box(RescueUITheme.BG_BTN, Color(accent.r, accent.g, accent.b, 0.25), 12, 6, 1)
			)
			btn.add_theme_stylebox_override(
				"hover",
				RescueUITheme.make_sharp_box(RescueUITheme.BG_BTN_HOVER, accent, 12, 6, 1)
			)

	if _lobby_start_btn:
		_lobby_start_btn.disabled = not host_flag
	if _lobby_start_label:
		_lobby_start_label.text = "START MISSION" if host_flag else "WAITING FOR HOST..."
		_lobby_start_label.add_theme_color_override(
			"font_color",
			RescueUITheme.TEXT_PRIMARY if host_flag else RescueUITheme.TEXT_MUTED
		)


func _sync_local_player_from_lobby(players: Dictionary) -> void:
	var gs := _gs()
	if gs == null:
		return
	gs.set("lobby_players", players)
	var my_id := str(gs.get("player_id"))
	if not my_id.is_empty() and players.has(my_id) and players[my_id] is Dictionary:
		var entry: Dictionary = players[my_id]
		gs.set("is_host", bool(entry.get("is_host", false)))
		if gs.has_method("set_multiplayer_role"):
			gs.call("set_multiplayer_role", str(entry.get("role", "rescuer")))


# --- NetworkManager Signal Handlers ---
func _on_nm_room_created(p_room_code: String, p_player_id: String, p_lobby_players: Dictionary) -> void:
	var gs := _gs()
	if gs:
		gs.set("room_code", p_room_code)
		gs.set("player_id", p_player_id)
		gs.set("multiplayer_active", true)
		gs.set("is_host", bool(p_lobby_players.get(p_player_id, {}).get("is_host", true)))
		_sync_local_player_from_lobby(p_lobby_players)
	if _mp_status_label:
		_mp_status_label.text = ""
	if _lobby_status_label:
		_lobby_status_label.text = ""
	if _lobby_conn_badge:
		_lobby_conn_badge.text = "CONNECTED"
		_lobby_conn_badge.add_theme_color_override("font_color", RescueUITheme.ACCENT_LIME)
	_refresh_lobby_ui()
	_show_screen(Screen.LIVE_LOBBY)


func _on_nm_room_joined(p_room_code: String, p_player_id: String, p_lobby_players: Dictionary) -> void:
	var gs := _gs()
	if gs:
		gs.set("room_code", p_room_code)
		gs.set("player_id", p_player_id)
		gs.set("multiplayer_active", true)
		gs.set("is_host", bool(p_lobby_players.get(p_player_id, {}).get("is_host", false)))
		_sync_local_player_from_lobby(p_lobby_players)
	if _mp_status_label:
		_mp_status_label.text = ""
	if _lobby_status_label:
		_lobby_status_label.text = ""
	if _lobby_conn_badge:
		_lobby_conn_badge.text = "CONNECTED"
		_lobby_conn_badge.add_theme_color_override("font_color", RescueUITheme.ACCENT_LIME)
	_refresh_lobby_ui()
	_show_screen(Screen.LIVE_LOBBY)


func _on_nm_lobby_updated(p_lobby_players: Dictionary) -> void:
	_sync_local_player_from_lobby(p_lobby_players)
	_refresh_lobby_ui()


func _on_nm_game_started(start_payload: Dictionary) -> void:
	var gs := _gs()
	if gs:
		gs.set("multiplayer_active", true)
		if start_payload.has("players") and start_payload["players"] is Dictionary:
			_sync_local_player_from_lobby(start_payload["players"])
		else:
			var lp = gs.get("lobby_players")
			if lp is Dictionary:
				_sync_local_player_from_lobby(lp)
	_start_game_world_transition()


func _on_nm_server_error(code: String, message: String) -> void:
	var formatted := ("[%s] %s" % [code, message]) if not code.is_empty() else message
	if _active_screen == Screen.LIVE_LOBBY:
		if _lobby_status_label:
			_lobby_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.56))
			_lobby_status_label.text = formatted
	else:
		_set_mp_status(formatted, Color(1.0, 0.48, 0.56))


func _on_nm_connection_failed(reason: String) -> void:
	if _active_screen == Screen.LIVE_LOBBY:
		if _lobby_conn_badge:
			_lobby_conn_badge.text = "DISCONNECTED"
			_lobby_conn_badge.add_theme_color_override("font_color", Color(1.0, 0.48, 0.56))
		if _lobby_status_label:
			_lobby_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.56))
			_lobby_status_label.text = reason
	else:
		_set_mp_status(reason, Color(1.0, 0.48, 0.56))


func _on_nm_connection_state_changed(connected: bool, status_text: String) -> void:
	var label_txt := status_text.to_upper() if not status_text.is_empty() else ("CONNECTED" if connected else "DISCONNECTED")
	var col := RescueUITheme.ACCENT_LIME if connected else (RescueUITheme.ACCENT_AMBER if "CONNECT" in label_txt else Color(1.0, 0.48, 0.56))
	if _lobby_conn_badge:
		_lobby_conn_badge.text = label_txt
		_lobby_conn_badge.add_theme_color_override("font_color", col)
	if _active_screen == Screen.MULTIPLAYER and _mp_status_label and not status_text.is_empty():
		_set_mp_status(status_text, col)


# --- 4. How to Play ---
func _build_how_to_play() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("FIELD", "GUIDE", true))
	var info := Label.new()
	info.text = "ROLES & START\nSolo: choose a character, use HQ dispatch, and respond in the field. Multiplayer supports four players: one Receptionist and up to three Rescuers. The host starts the shift.\n\nDISPATCH\nAt the HQ receptionist desk, press [F] to open dispatch. Review a call, accept it with [F], then notify a Rescuer or the whole team. Follow the route and mission markers.\n\nMISSIONS\nThe first calls introduce an avalanche rescue and a bridge rescue; later shifts add random emergencies. Read the brief and follow its prompts. Bring survivors to safety and return to HQ when asked.\n\nGEAR & MOVEMENT\n[WASD] Move · Mouse Look · [Shift] Sprint · [Ctrl] Crouch · [Space] Jump · [V] Change camera\n[1/2] Select gear · [LMB] Use · [RMB] Aim/Block · [G] Drop · Hold/Release [Q] Throw · [R] Reload\nPress [E] near a gear rack to take tools. On-screen prompts show when interactions are available.\n\nVEHICLES & HELICOPTER\nUse the prompt to enter a vehicle. Helicopter: [W/S] Pitch · [A/D] Roll · [Q/E] Yaw · [Space/Shift] Lift · [Tab] Change seat · [F] Exit · [T] Doors · [L] Lights. Pilot winch: [R] Deploy · [X/Z] Extend/Retract. Crew rope: [R] Deploy · [W/S] Lower/Raise.\n\nHUD & PAUSE\n[M] Map · [H] Hide/Show HUD · [Esc/P] Pause · [Shift+F8] Performance overlay. [F9] and [F8] start the avalanche and bridge calls for quick checks."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(0, 330)
	info.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	info.add_theme_font_size_override("font_size", 10)
	vb.add_child(info)
	_add_spacer(vb, true, 8)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


# --- 5. Options / Settings ---
func _build_options() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("SYSTEM", "OPTIONS", true))

	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(0, 240)
	tabs.add_theme_stylebox_override("panel", RescueUITheme.make_sharp_box(Color(0.15, 0.15, 0.17, 0.95), Color(0.78, 0.45, 0.96, 0.35), 14, 14, 1))
	vb.add_child(tabs)

	var audio := VBoxContainer.new()
	audio.name = "AUDIO"
	var vol_label := Label.new()
	vol_label.text = "Master Volume"
	audio.add_child(vol_label)
	var vol_slider := HSlider.new()
	vol_slider.value = 80
	vol_slider.value_changed.connect(func(v: float):
		var audio_mgr := get_node_or_null("/root/AudioManager")
		if audio_mgr: audio_mgr.set_master_volume(v / 100.0)
		else: AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.001, v / 100.0)))
	)
	audio.add_child(vol_slider)
	var audio_mgr := get_node_or_null("/root/AudioManager")
	if audio_mgr:
		vol_slider.value = clampf(db_to_linear(AudioServer.get_bus_volume_db(0)) * 100.0, 0.0, 100.0)
		var music_lbl := Label.new()
		music_lbl.text = "Music Volume"
		audio.add_child(music_lbl)
		var music_slider := HSlider.new()
		music_slider.min_value = 0.0
		music_slider.max_value = 100.0
		music_slider.value = float(audio_mgr.music_volume) * 100.0
		music_slider.value_changed.connect(func(v: float) -> void: audio_mgr.set_music_volume(v / 100.0))
		audio.add_child(music_slider)
		var sfx_lbl := Label.new()
		sfx_lbl.text = "Effects Volume"
		audio.add_child(sfx_lbl)
		var sfx_slider := HSlider.new()
		sfx_slider.min_value = 0.0
		sfx_slider.max_value = 100.0
		sfx_slider.value = float(audio_mgr.sfx_volume) * 100.0
		sfx_slider.value_changed.connect(func(v: float) -> void: audio_mgr.set_sfx_volume(v / 100.0))
		audio.add_child(sfx_slider)
		var mute := CheckBox.new()
		mute.text = "Mute All Audio"
		mute.button_pressed = bool(audio_mgr.muted)
		mute.toggled.connect(func(on: bool) -> void: audio_mgr.set_muted(on))
		audio.add_child(mute)
	tabs.add_child(audio)

	var graphics := VBoxContainer.new()
	graphics.name = "VIDEO"
	graphics.add_theme_constant_override("separation", 10)
	var fs_check := CheckBox.new()
	fs_check.text = "Fullscreen Display"
	fs_check.toggled.connect(func(on: bool):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	)
	graphics.add_child(fs_check)

	var gfx_lbl := Label.new()
	gfx_lbl.text = "Render Distance & Graphics"
	gfx_lbl.add_theme_font_size_override("font_size", 12)
	gfx_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	graphics.add_child(gfx_lbl)

	var gfx_row := HBoxContainer.new()
	gfx_row.add_theme_constant_override("separation", 6)
	var gfx_btns: Dictionary = {}
	var gfx_desc := Label.new()
	gfx_desc.add_theme_font_size_override("font_size", 11)
	gfx_desc.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	var refresh_gfx := func() -> void:
		var gs := get_node_or_null("/root/GameState")
		var is_web := OS.has_feature("web")
		var cur := "low" if is_web else (String(gs.get("graphics_preset")) if gs else "medium")
		var descs := {
			"low": "LOW · 320m view · 65% scale · WebGL locked for 60 FPS" if is_web else "LOW · 320m view · 65% scale · Fast culling",
			"medium": "MEDIUM · 560m view · 90% scale · Balanced alpine",
			"high": "HIGH · 1200m view · 100% scale · Max render distance",
		}
		for k in gfx_btns.keys():
			var b := gfx_btns[k] as Button
			b.disabled = is_web and String(k) != "low"
			RescueUITheme.style_pill_button(b, String(k) == cur, RescueUITheme.ACCENT_PRIMARY)
		gfx_desc.text = String(descs.get(cur, descs["medium"]))
	for g_entry in [["LOW", "low"], ["MEDIUM", "medium"], ["HIGH", "high"]]:
		var gb := Button.new()
		gb.text = g_entry[0]
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var gkey: String = g_entry[1]
		gb.pressed.connect(func():
			var gs := get_node_or_null("/root/GameState")
			if gs and gs.has_method("save_graphics_preset"):
				gs.call("save_graphics_preset", gkey)
			refresh_gfx.call()
		)
		gfx_row.add_child(gb)
		gfx_btns[gkey] = gb
	graphics.add_child(gfx_row)
	graphics.add_child(gfx_desc)
	refresh_gfx.call()

	var speed_lbl := Label.new()
	speed_lbl.text = "Day/Night Speed (20m full cycle at 1×)"
	speed_lbl.add_theme_font_size_override("font_size", 12)
	speed_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	graphics.add_child(speed_lbl)
	var speed_opt := OptionButton.new()
	for s in ["1× (Real 20 min)", "10× (2 min)", "30× (40 sec)", "60× (20 sec)", "120× (10 sec)"]:
		speed_opt.add_item(s)
	speed_opt.selected = 1
	speed_opt.item_selected.connect(func(idx: int):
		var mults := [1.0, 10.0, 30.0, 60.0, 120.0]
		if _day_night:
			_day_night.set_speed_multiplier(mults[idx])
	)
	graphics.add_child(speed_opt)
	tabs.add_child(graphics)

	var controls := VBoxContainer.new()
	controls.name = "KEYS"
	var ctrl_label := Label.new()
	ctrl_label.text = "WASD — Move / Drive / Pitch Heli\nShift / Ctrl — Sprint / Crouch\n1-2 — Inventory Slots (2 max)\nLMB / RMB — Use Tool / Aim & Scope\nG / Q / R — Drop / Throw / Reload (on foot)\nE — Pick Up / Enter Vehicle\nF — Dispatch / Accept Call / Exit Vehicle\nHeli: A/D Roll · Q/E Yaw · Space/Shift Lift\nR Winch · X/Z Pilot Rope · W/S Crew Rope\nT Doors · L Lights · Tab / 1-3 Seat\nV — Camera · M — Map · Shift+F8 — FPS Overlay · Esc/P — Pause\nF9 — Avalanche · F8 — Bridge · J — Warp to Mission"
	ctrl_label.add_theme_font_size_override("font_size", 11)
	ctrl_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.add_child(ctrl_label)
	tabs.add_child(controls)

	_add_spacer(vb, true, 12)
	_add_glyph_button(vb, "HOW TO PLAY", func(): _show_screen(Screen.HOW_TO_PLAY), false, "training", 0.72)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb
