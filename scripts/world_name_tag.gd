class_name WorldNameTag
extends Node3D

## Billboarded 3D world-space name tag.
## Defaults to hidden/no-op unless explicitly configured as a player-only tag
## (is_player_tag := true) so zero floating names appear over NPCs or clutter the world.

@export var is_player_tag: bool = false
@export var title_text: String = ""
@export var subtitle_text: String = ""
@export var accent_color: Color = Color(0.42, 0.84, 1.0)
@export var fade_start: float = 16.0
@export var fade_end: float = 42.0
@export var show_distance: bool = false
@export var always_through_walls: bool = false
@export var close_only: bool = false
@export var disable_distance_fade: bool = false

var _title_lbl: Label3D = null
var _sub_lbl: Label3D = null
var _bg_sprite: Sprite3D = null
var _cam_check_timer: float = 0.0
var _base_title: String = ""

static var _pill_tex_cache: ImageTexture = null


func _ready() -> void:
	if _base_title.is_empty():
		_base_title = title_text
	if not is_player_tag:
		visible = false
		set_process(false)
		return
	visible = true
	set_process(true)
	_build_visual()
	_apply_visual_style()
	_refresh_text(0.0)


func configure(
	p_title: String,
	p_sub: String = "",
	p_accent: Color = Color(0.42, 0.84, 1.0),
	p_fade_start: float = 16.0,
	p_fade_end: float = 42.0,
	p_show_dist: bool = false,
	p_through_walls: bool = false,
	p_close_only: bool = false,
	p_is_player_tag: bool = false
) -> void:
	title_text = p_title
	_base_title = p_title
	subtitle_text = p_sub
	accent_color = p_accent
	fade_start = p_fade_start
	fade_end = p_fade_end
	show_distance = p_show_dist
	always_through_walls = p_through_walls
	close_only = p_close_only
	is_player_tag = p_is_player_tag
	disable_distance_fade = false

	if not is_player_tag:
		visible = false
		set_process(false)
		return

	visible = true
	scale = Vector3.ONE
	set_process(true)
	if _title_lbl == null:
		_build_visual()
	_apply_visual_style()
	_refresh_text(0.0)


func configure_multiplayer_player(player_name: String, role: String) -> void:
	var role_label: String = "Receptionist" if role.strip_edges().to_lower() == "receptionist" else "Rescuer"
	var role_accent: Color = Color(0.98, 0.72, 0.24, 1.0) if role_label == "Receptionist" else Color(0.38, 0.88, 1.0, 1.0)
	var clean_name: String = player_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "Responder"
	var formatted: String = "%s [%s]" % [clean_name, role_label]

	title_text = formatted
	_base_title = formatted
	subtitle_text = ""
	accent_color = role_accent
	fade_start = 99999.0
	fade_end = 99999.0
	show_distance = false
	always_through_walls = true
	close_only = false
	is_player_tag = true
	disable_distance_fade = true

	visible = true
	set_process(true)
	if _title_lbl == null:
		_build_visual()
	_apply_visual_style()
	_refresh_text(0.0)


func set_subtitle(sub: String) -> void:
	subtitle_text = sub
	if _sub_lbl != null:
		_sub_lbl.text = sub
		_sub_lbl.visible = sub != ""


static func _get_pill_tex() -> ImageTexture:
	if _pill_tex_cache != null:
		return _pill_tex_cache
	var w: int = 128
	var h: int = 44
	var r: float = 18.0
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var dx: float = maxf(absf(float(x) - (w - 1) * 0.5) - ((w - 1) * 0.5 - r), 0.0)
			var dy: float = maxf(absf(float(y) - (h - 1) * 0.5) - ((h - 1) * 0.5 - r), 0.0)
			var dist: float = sqrt(dx * dx + dy * dy)
			if dist <= r:
				var edge_a: float = clampf((r - dist) * 1.4, 0.0, 1.0)
				img.set_pixel(x, y, Color(0.06, 0.075, 0.11, 0.80 * edge_a))
			else:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	_pill_tex_cache = ImageTexture.create_from_image(img)
	return _pill_tex_cache


func _build_visual() -> void:
	if _title_lbl != null:
		return

	_bg_sprite = Sprite3D.new()
	_bg_sprite.texture = _get_pill_tex()
	_bg_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bg_sprite.shaded = false
	add_child(_bg_sprite)

	_title_lbl = Label3D.new()
	_title_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_title_lbl.shaded = false
	_title_lbl.font_size = 34
	_title_lbl.outline_size = 6
	_title_lbl.outline_modulate = Color(0.02, 0.03, 0.05, 0.88)
	add_child(_title_lbl)

	_sub_lbl = Label3D.new()
	_sub_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sub_lbl.shaded = false
	_sub_lbl.font_size = 22
	_sub_lbl.outline_size = 4
	_sub_lbl.outline_modulate = Color(0.02, 0.03, 0.05, 0.85)
	_sub_lbl.position = Vector3(0.0, -0.14, 0.0)
	add_child(_sub_lbl)

	_apply_visual_style()
	_refresh_text(0.0)


func _apply_visual_style() -> void:
	var bg_prio: int = 18 if disable_distance_fade else 4
	var lbl_prio: int = 20 if disable_distance_fade else 6
	if _bg_sprite != null:
		_bg_sprite.no_depth_test = always_through_walls
		_bg_sprite.pixel_size = 0.0085
		_bg_sprite.render_priority = bg_prio
		_bg_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
	if _title_lbl != null:
		_title_lbl.no_depth_test = always_through_walls
		_title_lbl.pixel_size = 0.0062
		_title_lbl.position = Vector3(0.0, 0.10 if subtitle_text != "" else 0.0, 0.0)
		_title_lbl.render_priority = lbl_prio
		_title_lbl.modulate = accent_color if disable_distance_fade else Color(0.97, 0.98, 1.0, 1.0)
		_title_lbl.outline_modulate = Color(0.02, 0.03, 0.05, 0.92 if disable_distance_fade else 0.88)
	if _sub_lbl != null:
		_sub_lbl.no_depth_test = always_through_walls
		_sub_lbl.pixel_size = 0.0054
		_sub_lbl.position = Vector3(0.0, -0.14, 0.0)
		_sub_lbl.render_priority = lbl_prio
		_sub_lbl.modulate = accent_color
		_sub_lbl.outline_modulate = Color(0.02, 0.03, 0.05, 0.85)


func _refresh_text(dist: float) -> void:
	if _title_lbl == null:
		return
	var txt: String = _base_title
	if show_distance and dist > 6.0:
		txt = "%s · %.0fm" % [_base_title, dist]
	_title_lbl.text = txt
	if _sub_lbl != null:
		_sub_lbl.text = subtitle_text
		_sub_lbl.visible = subtitle_text != ""
	var char_w: float = maxf(float(txt.length()), float(subtitle_text.length()) * 0.78)
	if _bg_sprite != null:
		_bg_sprite.scale = Vector3(clampf(char_w * 0.165, 1.4, 6.5), 1.65 if subtitle_text != "" else 1.05, 1.0)


func _process(delta: float) -> void:
	if not is_player_tag:
		visible = false
		set_process(false)
		return
	_cam_check_timer += delta
	if _cam_check_timer < 0.08:
		return
	_cam_check_timer = 0.0
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var dist: float = global_position.distance_to(cam.global_position)
	var alpha: float = 1.0
	if not disable_distance_fade:
		if close_only:
			alpha = 1.0 if dist < fade_start else clampf(1.0 - (dist - fade_start) / maxf(0.1, fade_end - fade_start), 0.0, 1.0)
		else:
			if dist > fade_end:
				alpha = 0.0
			elif dist > fade_start:
				alpha = clampf(1.0 - (dist - fade_start) / maxf(0.1, fade_end - fade_start), 0.0, 1.0)

	visible = true if disable_distance_fade else (alpha > 0.03)
	if not visible:
		return

	if disable_distance_fade:
		var s: float = clampf(1.0 + dist * 0.012, 1.0, 6.5)
		scale = Vector3(s, s, s)
	else:
		scale = Vector3.ONE

	if show_distance:
		_refresh_text(dist)

	if _title_lbl != null:
		var base_title_col: Color = accent_color if disable_distance_fade else Color(0.97, 0.98, 1.0, 1.0)
		_title_lbl.modulate = Color(base_title_col.r, base_title_col.g, base_title_col.b, alpha)
		_title_lbl.outline_modulate.a = alpha * (0.92 if disable_distance_fade else 0.88)
	if _sub_lbl != null:
		_sub_lbl.modulate = Color(accent_color.r, accent_color.g, accent_color.b, alpha)
		_sub_lbl.outline_modulate.a = alpha * 0.85
	if _bg_sprite != null:
		_bg_sprite.modulate.a = alpha
