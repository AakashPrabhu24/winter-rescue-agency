extends Control

enum Screen {
	MAIN_MENU,
	HOW_TO_PLAY,
	OPTIONS,
	HOST,
	JOIN,
	PUBLIC_LOBBIES,
	LIVE_LOBBY,
}

var _rail: PanelContainer
var _panels: Dictionary = {}
var _public_lobbies: Array[Dictionary] = [
	{"code": "RES-1042", "theme": "Alpine Night", "difficulty": "Normal", "players": 2, "max_players": 4},
	{"code": "RES-8831", "theme": "Storm Pass", "difficulty": "Hard", "players": 3, "max_players": 4},
]
var _current_lobby: Dictionary = {}

# Live day/night widget refs
var _day_night: DayNightSystem
var _time_widget: Control
var _clock_lbl: Label
var _phase_lbl: Label
var _cycle_bar: ProgressBar
var _phase_btns: Dictionary = {}
var _speed_text_btn: Button
var _ui_hidden: bool = false

# Host controls
var _host_privacy_btn: OptionButton
var _host_theme_btn: OptionButton
var _host_diff_btn: OptionButton
var _host_players_spin: SpinBox
var _host_code_label: Label

# Join controls
var _join_code_input: LineEdit
var _join_status_label: Label
var _public_list_box: VBoxContainer

# Live lobby controls
var _lobby_title_label: Label
var _lobby_info_label: Label
var _lobby_players_box: VBoxContainer


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	if has_node("/root/CursorGuard"):
		get_node("/root/CursorGuard").unlock_cursor()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_find_day_night()
	_build_sidebar_rail()
	_build_all_screens()
	_build_time_widget()
	_show_screen(Screen.MAIN_MENU)

	if _day_night:
		_day_night.time_updated.connect(_on_time_updated)
		_on_time_updated(
			_day_night.time_of_day,
			_day_night.get_phase_label(),
			_day_night.get_clock_string(),
			_day_night.get_night_factor()
		)
	if has_node("/root/AudioManager"):
		var am := get_node("/root/AudioManager")
		am.stop_gameplay_loops()
		am.set_music_ducked(false)
		am.play_music("menu", 0.8)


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
	if _time_widget:
		_time_widget.visible = not _ui_hidden


func _build_sidebar_rail() -> void:
	# Full-height matte charcoal sidebar offset slightly from the far left edge,
	# exactly matching the reference layout so a sliver of the 3D scene peeks through on the left.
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
	bg_tex.content_margin_top = 34
	bg_tex.content_margin_bottom = 26
	_rail.add_theme_stylebox_override("panel", bg_tex)
	add_child(_rail)


func _build_all_screens() -> void:
	_panels[Screen.MAIN_MENU] = _build_main_menu()
	_panels[Screen.HOW_TO_PLAY] = _build_how_to_play()
	_panels[Screen.OPTIONS] = _build_options()
	_panels[Screen.HOST] = _build_host()
	_panels[Screen.JOIN] = _build_join()
	_panels[Screen.PUBLIC_LOBBIES] = _build_public_lobbies()
	_panels[Screen.LIVE_LOBBY] = _build_live_lobby()

	for panel in _panels.values():
		_rail.add_child(panel)


func _show_screen(screen: Screen) -> void:
	for key in _panels:
		_panels[key].visible = (key == screen)
	if has_node("/root/AudioManager"):
		var am := get_node("/root/AudioManager")
		if screen in [Screen.HOST, Screen.JOIN, Screen.PUBLIC_LOBBIES, Screen.LIVE_LOBBY]:
			am.play_music("lobby", 0.9)
		else:
			am.play_music("menu", 0.9)


func _make_screen_root() -> VBoxContainer:
	var root_vb := VBoxContainer.new()
	root_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vb.add_theme_constant_override("separation", 12)
	return root_vb


func _build_hero_title(top_word: String, bottom_word: String, compact := false) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", -6 if not compact else -2)

	var sf := RescueUITheme.get_serif_font()

	# Top row with sharp tapered wings flanking the top word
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
	top_lbl.add_theme_font_size_override("font_size", 46 if not compact else 28)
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
	bot_lbl.add_theme_font_size_override("font_size", 56 if not compact else 32)
	bot_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	bot_lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.09, 0.96))
	bot_lbl.add_theme_constant_override("outline_size", 6)
	bot_lbl.add_theme_color_override("font_shadow_color", Color(0.04, 0.02, 0.08, 0.85))
	bot_lbl.add_theme_constant_override("shadow_offset_y", 5)
	vb.add_child(bot_lbl)

	var crest_wrap := CenterContainer.new()
	var crest := RescueUITheme.TitleCrestDivider.new(Vector2(150 if not compact else 110, 30 if not compact else 20))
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
	btn.custom_minimum_size = Vector2(316 if primary else int(330.0 * width_ratio), 54 if primary else 42)
	RescueUITheme.style_button(btn, primary, RescueUITheme.ACCENT_PRIMARY, 19 if primary else 15)
	btn.pressed.connect(callback)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14 if primary else 12)
	btn.add_child(row)

	var g_size := Vector2(54, 18) if primary else Vector2(30, 18)
	row.add_child(RescueUITheme.MenuGlyph.new(glyph_kind, false, g_size))

	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var uf := RescueUITheme.get_ui_font()
	if uf:
		lbl.add_theme_font_override("font", uf)
	lbl.add_theme_font_size_override("font_size", 19 if primary else 15)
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


func _build_bottom_utility_bar() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)

	# Left square icon button: jump Day -> Evening -> Night
	var phase_btn := Button.new()
	phase_btn.custom_minimum_size = Vector2(36, 32)
	phase_btn.tooltip_text = "Cycle Time of Day [N]"
	RescueUITheme.style_button(phase_btn, false, RescueUITheme.ACCENT_PRIMARY, 12)
	var ph_cc := CenterContainer.new()
	ph_cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	ph_cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ph_cc.add_child(RescueUITheme.GlyphIcon.new("phase", Color(0.68, 0.72, 0.96), Vector2(18, 18)))
	phase_btn.add_child(ph_cc)
	phase_btn.pressed.connect(func():
		if _day_night:
			_day_night.cycle_phase()
	)
	row.add_child(phase_btn)

	# Center wide matte button with lime accent (matches reference bottom bar)
	var rec_btn := Button.new()
	rec_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rec_btn.custom_minimum_size = Vector2(0, 32)
	RescueUITheme.style_button(rec_btn, false, RescueUITheme.ACCENT_LIME, 11)
	var rec_row := HBoxContainer.new()
	rec_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	rec_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rec_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rec_row.add_theme_constant_override("separation", 6)
	rec_row.add_child(RescueUITheme.GlyphIcon.new("record", RescueUITheme.ACCENT_LIME, Vector2(14, 14)))
	var rec_lbl := Label.new()
	rec_lbl.text = "HIDE UI · RECORD [H]"
	rec_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var uf := RescueUITheme.get_ui_font()
	if uf:
		rec_lbl.add_theme_font_override("font", uf)
	rec_lbl.add_theme_font_size_override("font_size", 11)
	rec_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_LIME)
	rec_row.add_child(rec_lbl)
	rec_btn.add_child(rec_row)
	rec_btn.pressed.connect(_toggle_ui_visibility)
	row.add_child(rec_btn)

	# Right square speed button
	_speed_text_btn = Button.new()
	_speed_text_btn.text = "12×"
	_speed_text_btn.custom_minimum_size = Vector2(44, 32)
	_speed_text_btn.tooltip_text = "Cycle Timelapse Speed [T]"
	RescueUITheme.style_button(_speed_text_btn, false, RescueUITheme.ACCENT_CYAN, 11)
	_speed_text_btn.add_theme_color_override("font_color", RescueUITheme.ACCENT_CYAN)
	_speed_text_btn.pressed.connect(func():
		if _day_night:
			_day_night.cycle_speed()
	)
	row.add_child(_speed_text_btn)

	return row


# --- Compact Sharp Top-Right Day/Night Strip ---
func _build_time_widget() -> void:
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	card.offset_left = -286.0
	card.offset_right = -24.0
	card.offset_top = 20.0
	card.offset_bottom = 96.0
	card.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_sharp_box(Color(0.11, 0.11, 0.125, 0.86), Color(0.78, 0.45, 0.96, 0.35), 12, 9, 1)
	)
	add_child(card)
	_time_widget = card

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	vb.add_child(top)

	var uf := RescueUITheme.get_ui_font()
	_clock_lbl = Label.new()
	_clock_lbl.text = "16:55"
	if uf:
		_clock_lbl.add_theme_font_override("font", uf)
	_clock_lbl.add_theme_font_size_override("font_size", 16)
	_clock_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	top.add_child(_clock_lbl)

	_phase_lbl = Label.new()
	_phase_lbl.text = "EVENING"
	_phase_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if uf:
		_phase_lbl.add_theme_font_override("font", uf)
	_phase_lbl.add_theme_font_size_override("font_size", 11)
	_phase_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_PRIMARY)
	top.add_child(_phase_lbl)

	_cycle_bar = RescueUITheme.make_progress_bar(RescueUITheme.ACCENT_PRIMARY, 3)
	_cycle_bar.min_value = 0.0
	_cycle_bar.max_value = 1.0
	vb.add_child(_cycle_bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	vb.add_child(row)
	for entry in [["DAWN", "dawn"], ["DAY", "noon"], ["EVENING", "evening"], ["NIGHT", "night"]]:
		var btn := Button.new()
		btn.text = entry[0]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var phase_key: String = entry[1]
		RescueUITheme.style_pill_button(btn, false, RescueUITheme.ACCENT_PRIMARY)
		btn.pressed.connect(func():
			if _day_night:
				_day_night.jump_to_phase(phase_key)
		)
		row.add_child(btn)
		_phase_btns[phase_key] = btn


func _on_time_updated(t: float, phase_label: String, clock_text: String, _nf: float) -> void:
	if _clock_lbl:
		_clock_lbl.text = clock_text
	if _phase_lbl:
		_phase_lbl.text = phase_label
		_phase_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	if _cycle_bar:
		_cycle_bar.value = t
	if _speed_text_btn and _day_night:
		_speed_text_btn.text = "%.0f×" % _day_night.speed_multiplier
	for key in _phase_btns.keys():
		var pkey: String = str(key)
		var is_active: bool = (
			(pkey == "dawn" and phase_label == "DAWN")
			or (pkey == "noon" and (phase_label == "DAY" or phase_label == "MORNING"))
			or (pkey == "evening" and (phase_label == "EVENING" or phase_label == "GOLDEN HOUR" or phase_label == "DUSK"))
			or (pkey == "night" and phase_label == "NIGHT")
		)
		RescueUITheme.style_pill_button(_phase_btns[pkey], is_active, RescueUITheme.ACCENT_PRIMARY)


# --- 1. Main Menu (exact Arcane Blast layout & proportions) ---
func _build_main_menu() -> Control:
	var vb := _make_screen_root()
	_add_spacer(vb, false, 18)
	vb.add_child(_build_hero_title("RESCUE", "AGENCY", false))
	_add_spacer(vb, false, 24)

	_add_glyph_button(vb, "NEW GAME", func(): get_tree().change_scene_to_file("res://scenes/game_world.tscn"), true, "primary", 0.96)
	_add_spacer(vb, false, 2)
	_add_glyph_button(vb, "HOST", func():
		_regenerate_room_code()
		_show_screen(Screen.HOST)
	, false, "host", 0.72)
	_add_glyph_button(vb, "JOIN", func():
		_join_status_label.text = ""
		_show_screen(Screen.JOIN)
	, false, "join", 0.72)
	_add_glyph_button(vb, "TRAINING", func(): get_tree().change_scene_to_file("res://scenes/tutorial_room.tscn"), false, "training", 0.72)
	_add_glyph_button(vb, "OPTIONS", func(): _show_screen(Screen.OPTIONS), false, "options", 0.72)
	if not OS.has_feature("web"):
		_add_glyph_button(vb, "EXIT", func(): get_tree().quit(), false, "exit", 0.72)

	_add_spacer(vb, true, 12)
	vb.add_child(_build_bottom_utility_bar())
	return vb


# --- 2. How to Play ---
func _build_how_to_play() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("FIELD", "GUIDE", true))
	var info := Label.new()
	info.text = "• Playable Roles: [1] SWAT  [2] Businessman\n• Move: WASD · Mouse Look · [C/V] 1P/3P Cam\n• Vehicles: [E/F] Enter/Exit · [W/S] Fwd/Rev · [L] Lights · [K] Siren\n• Cycle: 10m Day + 10m Night w/ Evening Sunset\n• Record: [H] Hide UI · [T] Speed · [N] Next Phase"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	info.add_theme_font_size_override("font_size", 13)
	vb.add_child(info)
	_add_spacer(vb, true, 12)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


# --- 3. Options / Settings ---
func _build_options() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("SYSTEM", "OPTIONS", true))

	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(0, 240)
	tabs.add_theme_stylebox_override("panel", RescueUITheme.make_sharp_box(Color(0.15, 0.15, 0.17, 0.95), Color(0.78, 0.45, 0.96, 0.35), 14, 14, 1))
	vb.add_child(tabs)

	var audio := VBoxContainer.new()
	audio.name = "AUDIO"
	audio.add_theme_constant_override("separation", 6)
	var vol_label := Label.new()
	vol_label.text = "Master Volume"
	audio.add_child(vol_label)
	var vol_slider := HSlider.new()
	vol_slider.min_value = 0
	vol_slider.max_value = 100
	vol_slider.value = clampf(db_to_linear(AudioServer.get_bus_volume_db(0)) * 100.0, 0.0, 100.0)
	vol_slider.value_changed.connect(func(v: float):
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").set_master_volume(v / 100.0)
		else:
			AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.001, v / 100.0)))
	)
	audio.add_child(vol_slider)

	var mus_label := Label.new()
	mus_label.text = "Music Volume"
	audio.add_child(mus_label)
	var mus_slider := HSlider.new()
	mus_slider.min_value = 0
	mus_slider.max_value = 100
	mus_slider.value = get_node("/root/AudioManager").music_volume * 100.0 if has_node("/root/AudioManager") else 50.0
	mus_slider.value_changed.connect(func(v: float):
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").set_music_volume(v / 100.0)
	)
	audio.add_child(mus_slider)

	var sfx_label := Label.new()
	sfx_label.text = "SFX Volume"
	audio.add_child(sfx_label)
	var sfx_slider := HSlider.new()
	sfx_slider.min_value = 0
	sfx_slider.max_value = 100
	sfx_slider.value = get_node("/root/AudioManager").sfx_volume * 100.0 if has_node("/root/AudioManager") else 85.0
	sfx_slider.value_changed.connect(func(v: float):
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").set_sfx_volume(v / 100.0)
	)
	audio.add_child(sfx_slider)

	var mute_check := CheckBox.new()
	mute_check.text = "Mute All Audio"
	mute_check.button_pressed = get_node("/root/AudioManager").muted if has_node("/root/AudioManager") else false
	mute_check.toggled.connect(func(on: bool):
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").set_muted(on)
	)
	audio.add_child(mute_check)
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
	ctrl_label.text = "WASD — Move / Drive\nMouse — Look\nE / F — Enter / Exit Vehicle\nT — Cycle Time Speed\nN — Next Day/Night Phase\nH — Hide / Show UI\nEsc — Cursor / Pause"
	controls.add_child(ctrl_label)
	tabs.add_child(controls)

	_add_spacer(vb, true, 12)
	_add_glyph_button(vb, "HOW TO PLAY", func(): _show_screen(Screen.HOW_TO_PLAY), false, "training", 0.72)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


# --- 4. Host / Server Options ---
func _build_host() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("HOST", "SQUAD", true))

	_host_privacy_btn = _add_option_row(vb, "Privacy", ["Private", "Public"])
	_host_theme_btn = _add_option_row(vb, "Atmosphere", ["Winter Evening", "Alpine Day", "Night Ops"])
	_host_diff_btn = _add_option_row(vb, "Difficulty", ["Easy", "Normal", "Hard"])

	var players_row := HBoxContainer.new()
	var players_lbl := Label.new()
	players_lbl.text = "Max Players"
	players_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	players_row.add_child(players_lbl)
	_host_players_spin = SpinBox.new()
	_host_players_spin.min_value = 1
	_host_players_spin.max_value = 4
	_host_players_spin.value = 4
	players_row.add_child(_host_players_spin)
	vb.add_child(players_row)

	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 8)
	_host_code_label = Label.new()
	_host_code_label.text = "Code: ----"
	_host_code_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host_code_label.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	code_row.add_child(_host_code_label)
	var new_btn := Button.new()
	new_btn.text = "NEW"
	RescueUITheme.style_button(new_btn, false, RescueUITheme.ACCENT_PRIMARY, 12)
	new_btn.pressed.connect(_regenerate_room_code)
	code_row.add_child(new_btn)
	vb.add_child(code_row)

	_add_spacer(vb, true, 12)
	_add_glyph_button(vb, "CREATE", _on_create_lobby_pressed, true, "primary", 0.96)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


func _add_option_row(parent: Control, label_text: String, items: Array[String]) -> OptionButton:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var opt := OptionButton.new()
	for item in items:
		opt.add_item(item)
	RescueUITheme.style_input(opt)
	row.add_child(opt)
	parent.add_child(row)
	return opt


func _regenerate_room_code() -> void:
	var code := "RES-%04d" % randi_range(1000, 9999)
	_host_code_label.text = "Code: %s" % code
	_host_code_label.set_meta("code", code)


func _on_create_lobby_pressed() -> void:
	var is_public := (_host_privacy_btn.selected == 1)
	var lobby := {
		"code": _host_code_label.get_meta("code", "RES-0000"),
		"public": is_public,
		"theme": _host_theme_btn.get_item_text(_host_theme_btn.selected),
		"difficulty": _host_diff_btn.get_item_text(_host_diff_btn.selected),
		"players": 1,
		"max_players": int(_host_players_spin.value),
	}
	if is_public:
		_public_lobbies.append(lobby)
		_refresh_public_lobbies()
		_show_screen(Screen.PUBLIC_LOBBIES)
	else:
		_enter_live_lobby(lobby)


# --- 5. Join ---
func _build_join() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("JOIN", "SQUAD", true))

	_join_code_input = LineEdit.new()
	_join_code_input.placeholder_text = "Room Code (e.g. RES-1234)"
	RescueUITheme.style_input(_join_code_input)
	vb.add_child(_join_code_input)

	_join_status_label = Label.new()
	_join_status_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.56))
	vb.add_child(_join_status_label)

	_add_spacer(vb, true, 12)
	_add_glyph_button(vb, "CONNECT", _on_join_by_code, true, "primary", 0.96)
	_add_glyph_button(vb, "PUBLIC", func():
		_refresh_public_lobbies()
		_show_screen(Screen.PUBLIC_LOBBIES)
	, false, "host", 0.72)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


func _on_join_by_code() -> void:
	var code := _join_code_input.text.strip_edges()
	if code.is_empty():
		_join_status_label.text = "Please enter a room code."
		return
	_enter_live_lobby({
		"code": code,
		"public": false,
		"theme": "Winter Evening",
		"difficulty": "Normal",
		"players": 2,
		"max_players": 4,
	})


# --- 6. Public Lobbies ---
func _build_public_lobbies() -> Control:
	var vb := _make_screen_root()
	vb.add_child(_build_hero_title("PUBLIC", "LOBBIES", true))

	_public_list_box = VBoxContainer.new()
	_public_list_box.add_theme_constant_override("separation", 8)
	vb.add_child(_public_list_box)

	_add_spacer(vb, true, 12)
	_add_glyph_button(vb, "REFRESH", _refresh_public_lobbies, false, "join", 0.72)
	_add_glyph_button(vb, "BACK", func(): _show_screen(Screen.JOIN), false, "back", 0.72)
	return vb


func _refresh_public_lobbies() -> void:
	for child in _public_list_box.get_children():
		child.queue_free()
	for lobby in _public_lobbies:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var lbl := Label.new()
		lbl.text = "%s · %s (%d/%d)" % [lobby["code"], lobby["theme"], lobby["players"], lobby["max_players"]]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(lbl)
		var jb := Button.new()
		jb.text = "JOIN"
		RescueUITheme.style_button(jb, false, RescueUITheme.ACCENT_PRIMARY, 11)
		jb.pressed.connect(func(): _enter_live_lobby(lobby))
		row.add_child(jb)
		_public_list_box.add_child(row)


# --- 7. Live Lobby ---
func _build_live_lobby() -> Control:
	var vb := _make_screen_root()
	var title_box := _build_hero_title("SQUAD", "BRIEFING", true)
	vb.add_child(title_box)
	_lobby_title_label = title_box.get_child(1) as Label

	_lobby_info_label = Label.new()
	_lobby_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_info_label.add_theme_color_override("font_color", RescueUITheme.ACCENT_TITLE)
	_lobby_info_label.add_theme_font_size_override("font_size", 12)
	vb.add_child(_lobby_info_label)

	_lobby_players_box = VBoxContainer.new()
	_lobby_players_box.add_theme_constant_override("separation", 6)
	vb.add_child(_lobby_players_box)

	_add_spacer(vb, true, 12)
	_add_glyph_button(vb, "DEPLOY", _on_start_game_pressed, true, "primary", 0.96)
	_add_glyph_button(vb, "LEAVE", func(): _show_screen(Screen.MAIN_MENU), false, "back", 0.72)
	return vb


func _on_start_game_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/game_world.tscn")


func _enter_live_lobby(lobby: Dictionary) -> void:
	_current_lobby = lobby
	if _lobby_title_label:
		_lobby_title_label.text = "PUBLIC" if lobby.get("public", false) else "PRIVATE"
	_lobby_info_label.text = "%s · %s · %s" % [lobby["code"], lobby["theme"], lobby["difficulty"]]

	for child in _lobby_players_box.get_children():
		child.queue_free()
	for i in range(lobby["max_players"]):
		var slot := Label.new()
		var occupied: bool = i < lobby["players"]
		slot.text = "RESPONDER %d: %s" % [i + 1, "CONNECTED" if occupied else "OPEN"]
		slot.add_theme_color_override("font_color", RescueUITheme.ACCENT_LIME if occupied else RescueUITheme.TEXT_MUTED)
		_lobby_players_box.add_child(slot)

	_show_screen(Screen.LIVE_LOBBY)
