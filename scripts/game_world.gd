extends Node3D

const AtmosphereFXScript := preload("res://scripts/atmosphere_fx.gd")
const HQGearRackScript := preload("res://scripts/hq_gear_rack.gd")
const ItemControllerScript := preload("res://scripts/item_controller.gd")
const HudMinimapScript := preload("res://scripts/hud_minimap.gd")
const WorldNameTagScript := preload("res://scripts/world_name_tag.gd")

enum ControllerState { ON_FOOT, IN_CAR, IN_HELI }

var day_night: DayNightSystem
var atmosphere_fx: Node
var gear_rack: Node3D
var item_controller: Node
var hud_minimap: CanvasLayer
var mission_manager: MissionManager

var _player: CharacterBody3D
var _hud: CanvasLayer
var _hud_root: Control
var _hud_hidden: bool = false
var _pause_menu: RescuePauseMenu
var _role_label: Label
var _role_accent_bar: ColorRect
var _weapon_badge_lbl: Label
var _zone_label: Label
var _clock_lbl: Label
var _phase_lbl: Label
var _phase_dot: ColorRect
var _cycle_bar: ProgressBar
var _speed_btn: Button
var _cursor_hint_panel: PanelContainer
var _veh_prompt_panel: PanelContainer
var _veh_prompt_label: Label
var _veh_panel: PanelContainer
var _veh_name_label: Label
var _veh_spd_bar: ProgressBar
var _veh_rpm_bar: ProgressBar
var _veh_fuel_bar: ProgressBar
var _veh_telemetry_label: Label
var _vehicles: Array[VehicleEntity] = []
var _active_vehicle: VehicleEntity = null
var _controller_state: ControllerState = ControllerState.ON_FOOT
var _ai_crew: Array[RescueAINpc] = []

# Character models from tutorial room
const CHARACTER_MODELS := {
	"swat": "res://assets/models/characters/Swat.glb",
	"businessman": "res://assets/models/characters/Business Man.glb",
}

const ROLE_COLORS := {
	"SWAT": Color(0.28, 0.62, 1.0),
	"Businessman": Color(0.98, 0.68, 0.20),
	"None": Color(0.55, 0.72, 0.90),
}

# Playtest teleport landmarks (Godot Y-up coords converted from Blender X,Y,Z -> X,Z,-Y)
const TELEPORTS := {
	KEY_F1: ["HQ Rescue Base", Vector3(15.0, 31.5, -24.0)],
	KEY_F2: ["Valley Neighbourhood", Vector3(160.0, 13.5, 421.0)],
	KEY_F3: ["Mountain Highway Pass", Vector3(795.0, 194.0, -790.0)],
	KEY_F4: ["Lower Waterfall View", Vector3(-445.0, 32.0, -155.0)],
	KEY_F5: ["Power Plant Factory", Vector3(395.0, 26.5, 10.0)],
	KEY_F6: ["North HQ Bridge", Vector3(-165.0, 24.5, 224.0)],
}


func _ready() -> void:
	_player = $Player

	if OS.has_feature("web"):
		RenderingServer.directional_shadow_atlas_set_size(2048, true)

	# 20-minute real-time cycle: 10 min Day + 10 min Night
	day_night = DayNightSystem.new()
	day_night.name = "DayNightSystem"
	add_child(day_night)
	day_night.sun_azimuth_deg = -132.0
	day_night.setup($WorldEnvironment, $SunLight, $SkySphere, 0.665, 1.0, 1.0)
	day_night.time_updated.connect(_on_time_updated)

	_build_hud()
	$World.scale = Vector3(1.0, 1.0, 1.0)
	_sanitize_imported_lights($World)
	_optimize_world_for_web($World)
	_register_vehicles()
	_spawn_hq_ai_crew()
	_add_hq_night_lights()
	_setup_pause_menu()
	print("Rescue Agency loaded (20m Day/Night cycle + Shaded AI + Upgraded UI + Pause Menu).")

	await get_tree().process_frame
	await get_tree().process_frame

	# Spawn map-wide pedestrians, HQ/house/diner ambient NPCs, and AI traffic cars after colliders settle
	var pop := WorldPopulation.new()
	pop.name = "WorldPopulation"
	add_child(pop)
	pop.populate(_player, day_night, $World)

	# Elevated helipad + stairs, rounded road intersections, world border sphere, armed tollgate & 3.6km outer mountain horizon
	var upg_script: GDScript = load("res://scripts/world_upgrades.gd") as GDScript
	var upg: Node = upg_script.new()
	upg.name = "WorldUpgrades"
	add_child(upg)
	upg.call("build", $World, _player, get_node_or_null("RescueCar") as Node3D, get_node_or_null("RescueHeli") as Node3D, get_node_or_null("SkySphere") as Node3D)

	# Comprehensive post-processing & 5-layer atmospheric dust/fog/snowfall/mist overhaul
	atmosphere_fx = AtmosphereFXScript.new()
	atmosphere_fx.name = "AtmosphereFX"
	add_child(atmosphere_fx)
	atmosphere_fx.setup(day_night, _player.get_node_or_null("FallingSnow") as GPUParticles3D)

	# Endless escalating 10-mission RNG system (real exported Blender M01..M10 scenarios + previews)
	mission_manager = MissionManager.new()
	mission_manager.name = "MissionManager"
	add_child(mission_manager)
	mission_manager.setup(
		_player,
		get_node_or_null("RescueCar") as Node3D,
		day_night,
		_player.get_node_or_null("FallingSnow") as GPUParticles3D,
		atmosphere_fx,
		null
	)

	# Organized Rescue HQ Gear Rack (all 30 tools/weapons/ammo right beside the Kia Pickup!)
	gear_rack = HQGearRackScript.new()
	gear_rack.name = "HQGearRack"
	gear_rack.position = Vector3(13.5, 28.92, -39.0)
	add_child(gear_rack)
	gear_rack.build(self)

	# Modular equipable ItemController (9-slot hotbar, smooth animations, drop/throw/bed load)
	item_controller = ItemControllerScript.new()
	item_controller.name = "ItemController"
	add_child(item_controller)
	item_controller.setup(_player, get_node_or_null("RescueCar"), self)
	if item_controller.has_signal("item_used") and mission_manager:
		item_controller.connect("item_used", _on_item_used)
	if mission_manager:
		if mission_manager.has_signal("mission_stage_changed"):
			mission_manager.mission_stage_changed.connect(_on_mission_stage_changed)
		if mission_manager.has_signal("mission_completed"):
			mission_manager.mission_completed.connect(_on_mission_completed)

	# Rounded bottom-left HUD Minimap ([M] expand toggle)
	hud_minimap = HudMinimapScript.new()
	hud_minimap.name = "HudMinimap"
	add_child(hud_minimap)
	hud_minimap.setup(_player, get_node_or_null("RescueCar") as Node3D, get_node_or_null("RescueHeli") as Node3D, mission_manager)

	# Nametags kept strictly on player/NPC characters (removed from landmarks, cars, tools & gear rack)

	if GameState.selected_role != "None":
		if _player and _player.has_method("set_character_model"):
			_player.set_character_model(GameState.selected_character_model)
	_apply_player_shading()
	_update_hud()
	_on_time_updated(
		day_night.time_of_day,
		day_night.get_phase_label(),
		day_night.get_clock_string(),
		day_night.get_night_factor()
	)

	if _player and _player.has_method("set_third_person"):
		_player.set_third_person(false)

	# Spawn safely on the HQ Compound Pad facing the rescue trucks, helicopters, and WINTER RESCUE HQ sign!
	_teleport_to("HQ Rescue Base", Vector3(15.0, 31.5, -24.0))


func _spawn_landmark_name_tags() -> void:
	var tags := [
		{"pos": Vector3(15.0, 39.0, -56.0), "title": "Winter Rescue HQ", "sub": "Command & Garage", "col": Color(0.78, 0.52, 1.0), "dist": true},
		{"pos": Vector3(-10.0, 33.8, -27.0), "title": "AW101 Rescue Heli", "sub": "Flight Care 2", "col": Color(0.98, 0.72, 0.24), "dist": true},
		{"pos": Vector3(395.0, 34.0, 10.0), "title": "Power Substation", "sub": "Utility Sector", "col": Color(0.38, 0.86, 1.0), "dist": true},
		{"pos": Vector3(195.0, 16.5, 390.0), "title": "Town Diner", "sub": "Valley District", "col": Color(0.98, 0.62, 0.34), "dist": false},
	]
	for t in tags:
		var nt := WorldNameTagScript.new()
		nt.position = t["pos"]
		add_child(nt)
		nt.configure(String(t["title"]), String(t["sub"]), t["col"], 22.0, 260.0, bool(t["dist"]), bool(t["dist"]), false)


func _spawn_hq_ai_crew() -> void:
	var specs := [
		{
			"role": "SWAT Lead",
			"model": CHARACTER_MODELS["swat"],
			"pos": Vector3(11.0, 29.2, -32.0),
			"yaw": -145.0,
			"waypoints": PackedVector3Array([
				Vector3(11.0, 29.2, -32.0),
				Vector3(18.5, 29.2, -36.0),
				Vector3(14.5, 29.2, -41.5),
			]),
		},
		{
			"role": "Agency Coordinator",
			"model": CHARACTER_MODELS["businessman"],
			"pos": Vector3(2.5, 29.2, -31.5),
			"yaw": 125.0,
			"waypoints": PackedVector3Array([]),
		},
		{
			"role": "SWAT Patrol",
			"model": CHARACTER_MODELS["swat"],
			"pos": Vector3(-5.0, 29.2, -31.0),
			"yaw": 150.0,
			"waypoints": PackedVector3Array([
				Vector3(-5.0, 29.2, -31.0),
				Vector3(-1.5, 29.2, -38.0),
			]),
		},
	]
	for spec in specs:
		var npc := RescueAINpc.new()
		npc.role_name = spec["role"]
		npc.model_path = spec["model"]
		npc.waypoints = spec["waypoints"]
		npc.position = spec["pos"]
		npc.rotation_degrees = Vector3(0.0, float(spec["yaw"]), 0.0)
		add_child(npc)
		npc.setup(day_night)
		_ai_crew.append(npc)


func _add_hq_night_lights() -> void:
	# Soft warm wash on the WINTER RESCUE HQ sign & apron at evening/night
	var sign_wash := OmniLight3D.new()
	sign_wash.position = Vector3(17.6, 36.2, -56.0)
	sign_wash.light_color = Color(1.0, 0.80, 0.52)
	sign_wash.omni_range = 32.0
	add_child(sign_wash)
	day_night.register_night_light(sign_wash, 0.1, 4.5)

	var pad_wash := OmniLight3D.new()
	pad_wash.position = Vector3(8.0, 35.5, -34.0)
	pad_wash.light_color = Color(1.0, 0.85, 0.62)
	pad_wash.omni_range = 38.0
	add_child(pad_wash)
	day_night.register_night_light(pad_wash, 0.0, 4.0)


func _setup_pause_menu() -> void:
	_pause_menu = RescuePauseMenu.new()
	_pause_menu.name = "PauseMenu"
	add_child(_pause_menu)
	_pause_menu.configure(day_night, func():
		_teleport_to("HQ Rescue Base", Vector3(15.0, 31.5, -24.0))
	, true)
	_pause_menu.pause_state_changed.connect(func(is_p: bool):
		if _hud_root:
			_hud_root.visible = (not _hud_hidden) and (not is_p)
		if _cursor_hint_panel:
			_cursor_hint_panel.visible = false
	)


func _apply_player_shading() -> void:
	if _player:
		var visual := _player.get_node_or_null("CharacterModel")
		if visual == null:
			visual = _player
		RescueAINpc.apply_shaded_character_look(visual, day_night)


func _sanitize_imported_lights(node: Node) -> void:
	if node is DirectionalLight3D:
		print("Disabled imported GLB DirectionalLight3D: ", node.name, " (was energy=", node.light_energy, ")")
		node.visible = false
		node.queue_free()
		return
	elif node is Light3D:
		var n := String(node.name)
		if n.begins_with("Omni_Light_") or "Lamp" in n:
			var target_e := minf(node.light_energy, 3.8)
			day_night.register_night_light(node as Light3D, 0.0, target_e)
		elif node.light_energy > 6.0:
			node.light_energy = 3.0
	for ch in node.get_children():
		_sanitize_imported_lights(ch)


func _optimize_world_for_web(world_root: Node) -> void:
	const CHUNK_SIZE := 320.0
	var groups: Dictionary = {}
	_gather_web_optimizations(world_root, groups, CHUNK_SIZE)

	var batch_container := Node3D.new()
	batch_container.name = "WebMultiMeshBatches"
	add_child(batch_container)

	var batch_count := 0
	var batched_instances := 0
	for key in groups.keys():
		var entry: Dictionary = groups[key]
		var list: Array = entry["list"]
		var sample := list[0] as MeshInstance3D
		if list.size() < 2:
			sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sample.visibility_range_end = float(entry["vis_end"])
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sample.mesh
		mm.instance_count = list.size()
		for i in range(list.size()):
			var src := list[i] as MeshInstance3D
			mm.set_instance_transform(i, src.global_transform)
			src.visible = false
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "ChunkMM_" + str(batch_count)
		mmi.multimesh = mm
		mmi.material_override = sample.material_override
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = float(entry["vis_end"])
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		batch_container.add_child(mmi)
		batch_count += 1
		batched_instances += list.size()

	print("[WebOpt] Spatially batched %d repeated meshes into %d frustum-culled MultiMesh chunks." % [batched_instances, batch_count])


func _gather_web_optimizations(node: Node, groups: Dictionary, chunk_size: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var n := String(mi.name)
		var vis_end := 0.0
		if n.begins_with("Pine_"):
			vis_end = 680.0
		elif n.begins_with("Boulder_"):
			vis_end = 420.0
		elif n.begins_with("WinterScatter_"):
			vis_end = 240.0

		if vis_end > 0.0 and mi.visible and mi.mesh != null:
			var p := mi.global_position
			var cx := int(floor(p.x / chunk_size))
			var cz := int(floor(p.z / chunk_size))
			var mat_key := str(mi.material_override.get_instance_id()) if mi.material_override else "0"
			var key := "%s_%s_%d_%d" % [str(mi.mesh.get_instance_id()), mat_key, cx, cz]
			if not groups.has(key):
				groups[key] = {"list": [], "vis_end": vis_end}
			groups[key]["list"].append(mi)
		elif n.begins_with("SupplyCache_") or n.begins_with("SignalBeacon_") or n.begins_with("RescueCone_") \
			or n.begins_with("OutpostProp_") or n.begins_with("HQ_Prop_") or n.begins_with("SnowPoles_") \
			or n.begins_with("FoundationDrift_") or n.begins_with("StreetLamp_"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 260.0
		elif n == "PowerLines" or n.begins_with("PowerPylon_"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 750.0
	for ch in node.get_children():
		_gather_web_optimizations(ch, groups, chunk_size)


func _teleport_to(label_name: String, pos: Vector3) -> void:
	if not _player:
		return
	_player.velocity = Vector3.ZERO
	_player.global_position = pos
	if _zone_label:
		_zone_label.text = "%s  ·  [F1]HQ [F2]Town [F3]Pass [F4]Falls [F5]Plant [F6]Bridge" % label_name.to_upper()
	print("Player spawned/teleported to %s: %s" % [label_name, str(pos)])


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_hud_root)

	# --- Top-Left: Rounded Frosted-Glass Rescue Agency Agent Card ---
	var agent_card := PanelContainer.new()
	agent_card.position = Vector2(20, 18)
	agent_card.custom_minimum_size = Vector2(308, 0)
	agent_card.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_glass(Color(0.065, 0.08, 0.115, 0.80), Color(0.84, 0.90, 1.0, 0.20), 16, 14, 10)
	)
	_hud_root.add_child(agent_card)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 10)
	agent_card.add_child(hrow)

	_role_accent_bar = ColorRect.new()
	_role_accent_bar.custom_minimum_size = Vector2(4, 44)
	_role_accent_bar.color = RescueUITheme.ACCENT_RESCUE
	hrow.add_child(_role_accent_bar)

	var emblem := RescueUITheme.RescueEmblem.new(36)
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hrow.add_child(emblem)

	var avbox := VBoxContainer.new()
	avbox.add_theme_constant_override("separation", 2)
	hrow.add_child(avbox)

	var micro := Label.new()
	micro.text = "RESCUE AGENCY"
	micro.add_theme_font_size_override("font_size", 10)
	micro.add_theme_color_override("font_color", RescueUITheme.ACCENT_AMBER)
	avbox.add_child(micro)

	_role_label = Label.new()
	_role_label.text = "Responder: None"
	_role_label.add_theme_font_size_override("font_size", 15)
	_role_label.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	avbox.add_child(_role_label)

	_weapon_badge_lbl = Label.new()
	_weapon_badge_lbl.text = "Standard Gear  ·  [1-4] Role  [E] Vehicle  [M] Menu"
	_weapon_badge_lbl.add_theme_font_size_override("font_size", 10)
	_weapon_badge_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	avbox.add_child(_weapon_badge_lbl)

	# --- Top-Right: Rounded Frosted-Glass Day/Night Clock Card ---
	var time_card := PanelContainer.new()
	time_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	time_card.offset_left = -262.0
	time_card.offset_right = -20.0
	time_card.offset_top = 18.0
	time_card.offset_bottom = 96.0
	time_card.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_glass(Color(0.065, 0.08, 0.115, 0.80), Color(0.84, 0.90, 1.0, 0.20), 16, 14, 10)
	)
	_hud_root.add_child(time_card)

	var tvb := VBoxContainer.new()
	tvb.add_theme_constant_override("separation", 5)
	time_card.add_child(tvb)

	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 7)
	tvb.add_child(trow)

	_phase_dot = ColorRect.new()
	_phase_dot.custom_minimum_size = Vector2(8, 8)
	_phase_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_phase_dot.color = RescueUITheme.ACCENT_AMBER
	trow.add_child(_phase_dot)

	_clock_lbl = Label.new()
	_clock_lbl.text = "16:00"
	_clock_lbl.add_theme_font_size_override("font_size", 17)
	_clock_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	trow.add_child(_clock_lbl)

	_phase_lbl = Label.new()
	_phase_lbl.text = "GOLDEN HOUR"
	_phase_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_phase_lbl.add_theme_font_size_override("font_size", 10)
	_phase_lbl.add_theme_color_override("font_color", RescueUITheme.ACCENT_AMBER)
	trow.add_child(_phase_lbl)

	_speed_btn = Button.new()
	_speed_btn.text = "1×"
	RescueUITheme.style_rounded_button(_speed_btn, false, RescueUITheme.ACCENT_AMBER, 11)
	_speed_btn.pressed.connect(func():
		if day_night:
			day_night.cycle_speed()
	)
	trow.add_child(_speed_btn)

	_cycle_bar = RescueUITheme.make_rounded_progress_bar(RescueUITheme.ACCENT_AMBER, 5)
	_cycle_bar.min_value = 0.0
	_cycle_bar.max_value = 1.0
	tvb.add_child(_cycle_bar)

	var thint := Label.new()
	thint.text = "[T] Speed · [N] Phase · [H] Hide · [Esc] Pause"
	thint.add_theme_font_size_override("font_size", 9)
	thint.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	tvb.add_child(thint)

	# --- Bottom-Center: Rounded Zone Pill ---
	var zone_pc := PanelContainer.new()
	zone_pc.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	zone_pc.offset_left = -290.0
	zone_pc.offset_right = 290.0
	zone_pc.offset_top = -52.0
	zone_pc.offset_bottom = -18.0
	zone_pc.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_pill(Color(0.055, 0.075, 0.11, 0.78), Color(0.84, 0.90, 1.0, 0.22), 18, 6, 1)
	)
	_hud_root.add_child(zone_pc)

	_zone_label = Label.new()
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_label.add_theme_font_size_override("font_size", 11)
	_zone_label.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	zone_pc.add_child(_zone_label)

	# --- Cursor unlocked hint (Top-Center Rounded Pill) ---
	_cursor_hint_panel = PanelContainer.new()
	_cursor_hint_panel.visible = false
	_cursor_hint_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_cursor_hint_panel.offset_left = -240.0
	_cursor_hint_panel.offset_right = 240.0
	_cursor_hint_panel.offset_top = 104.0
	_cursor_hint_panel.offset_bottom = 138.0
	_cursor_hint_panel.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_pill(Color(0.08, 0.11, 0.18, 0.88), RescueUITheme.ACCENT_AMBER, 18, 6, 1)
	)
	_hud_root.add_child(_cursor_hint_panel)

	var hint_lbl := Label.new()
	hint_lbl.text = "Cursor Unlocked — Click or [Esc] to Look  ·  [M] Menu"
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 12)
	hint_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	_cursor_hint_panel.add_child(hint_lbl)

	# --- Centered vehicle interaction prompt (Rounded Pill) ---
	_veh_prompt_panel = PanelContainer.new()
	_veh_prompt_panel.visible = false
	_veh_prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_veh_prompt_panel.offset_left = -230.0
	_veh_prompt_panel.offset_right = 230.0
	_veh_prompt_panel.offset_top = -104.0
	_veh_prompt_panel.offset_bottom = -64.0
	_veh_prompt_panel.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_pill(Color(0.06, 0.10, 0.16, 0.86), RescueUITheme.ACCENT_CYAN, 20, 8, 1)
	)
	_hud_root.add_child(_veh_prompt_panel)

	_veh_prompt_label = Label.new()
	_veh_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_veh_prompt_label.add_theme_font_size_override("font_size", 13)
	_veh_prompt_label.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	_veh_prompt_panel.add_child(_veh_prompt_label)

	# --- Bottom-Right: Sleek Rounded Vehicle Telemetry Card (wide enough, ZERO clipping!) ---
	_veh_panel = PanelContainer.new()
	_veh_panel.visible = false
	_veh_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_veh_panel.offset_left = -364.0
	_veh_panel.offset_right = -20.0
	_veh_panel.offset_top = -148.0
	_veh_panel.offset_bottom = -18.0
	_veh_panel.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_glass(Color(0.065, 0.08, 0.115, 0.84), Color(0.42, 0.82, 0.98, 0.36), 16, 16, 12)
	)
	_hud_root.add_child(_veh_panel)

	var vvb := VBoxContainer.new()
	vvb.add_theme_constant_override("separation", 6)
	vvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_veh_panel.add_child(vvb)

	_veh_name_label = Label.new()
	_veh_name_label.text = "VEHICLE"
	_veh_name_label.clip_text = true
	_veh_name_label.add_theme_font_size_override("font_size", 12)
	_veh_name_label.add_theme_color_override("font_color", RescueUITheme.ACCENT_CYAN)
	vvb.add_child(_veh_name_label)

	_veh_spd_bar = RescueUITheme.make_rounded_progress_bar(RescueUITheme.ACCENT_CYAN, 6)
	_veh_rpm_bar = RescueUITheme.make_rounded_progress_bar(RescueUITheme.ACCENT_AMBER, 6)
	_veh_fuel_bar = RescueUITheme.make_rounded_progress_bar(RescueUITheme.ACCENT_GREEN, 6)
	vvb.add_child(_veh_spd_bar)
	vvb.add_child(_veh_rpm_bar)
	vvb.add_child(_veh_fuel_bar)

	_veh_telemetry_label = Label.new()
	_veh_telemetry_label.add_theme_font_size_override("font_size", 10)
	_veh_telemetry_label.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	_veh_telemetry_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_veh_telemetry_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vvb.add_child(_veh_telemetry_label)


func _on_time_updated(t: float, phase_label: String, clock_text: String, _nf: float) -> void:
	if _clock_lbl:
		_clock_lbl.text = clock_text
	var accent := day_night.get_phase_accent() if day_night else RescueUITheme.ACCENT_AMBER
	if _phase_lbl:
		_phase_lbl.text = phase_label
		_phase_lbl.add_theme_color_override("font_color", accent)
	if _phase_dot:
		_phase_dot.color = accent
	if _cycle_bar:
		_cycle_bar.value = t
		var fill := _cycle_bar.get_theme_stylebox("fill") as StyleBoxFlat
		if fill:
			fill.bg_color = accent
	if _speed_btn and day_night:
		_speed_btn.text = "%.0f×" % day_night.speed_multiplier


func _register_vehicles() -> void:
	_vehicles.clear()
	for node_name in ["RescueCar", "RescueHeli"]:
		var v := get_node_or_null(node_name)
		if v == null:
			continue
		var ent := v.get_node_or_null("VehicleEntity") as VehicleEntity
		if ent:
			_vehicles.append(ent)
			ent.interaction_prompt_changed.connect(_on_veh_prompt_changed)
			ent.telemetry_updated.connect(_on_veh_telemetry.bind(ent))
			ent.active_state_changed.connect(_on_veh_active_changed.bind(ent))


func _on_veh_prompt_changed(vname: String, prompt: String, vis: bool) -> void:
	if _veh_prompt_panel == null:
		return
	_veh_prompt_panel.visible = vis
	if vis and _veh_prompt_label:
		_veh_prompt_label.text = "%s  —  %s" % [vname, prompt]


func _on_veh_active_changed(active: bool, ent: VehicleEntity) -> void:
	if active:
		_active_vehicle = ent
		var pname := String(ent.get_parent().name) if ent.get_parent() else ""
		_controller_state = ControllerState.IN_HELI if "Heli" in pname else ControllerState.IN_CAR
		_enforce_single_camera(ent.get_active_camera())
		if _veh_panel:
			_veh_panel.visible = true
	elif _active_vehicle == ent:
		_active_vehicle = null
		_controller_state = ControllerState.ON_FOOT
		var pcam: Camera3D = _player.get_active_camera() if _player and _player.has_method("get_active_camera") else null
		_enforce_single_camera(pcam)
		if _veh_panel:
			_veh_panel.visible = false
	if item_controller and item_controller.has_method("set_hidden_for_vehicle"):
		item_controller.call("set_hidden_for_vehicle", active)


func _process(_delta: float) -> void:
	# Continuously drive altitude-based fog, blowing snow & wind buffeting from active actor Y
	var alt_y := 28.0
	if _active_vehicle and is_instance_valid(_active_vehicle.get_parent()):
		alt_y = (_active_vehicle.get_parent() as Node3D).global_position.y
	elif is_instance_valid(_player):
		alt_y = _player.global_position.y
	if day_night and day_night.has_method("set_altitude"):
		day_night.call("set_altitude", alt_y)
	if atmosphere_fx and atmosphere_fx.has_method("set_altitude"):
		atmosphere_fx.call("set_altitude", alt_y)


func _on_item_used(item_id: String, action: String, hit_pos: Vector3, _hit_collider: Node) -> void:
	if mission_manager and mission_manager.has_method("apply_tool_hit"):
		mission_manager.call("apply_tool_hit", item_id, action, hit_pos)


func _on_mission_stage_changed(stage: int, _prog: float) -> void:
	if stage == 5: # EXTRACTING — attach victim to heli rope if nearby
		var heli := get_node_or_null("RescueHeli") as Node3D
		if heli and heli.has_method("attach_victim"):
			var vname := "Stranded Victim"
			if mission_manager and "active_mission" in mission_manager:
				vname = String(mission_manager.active_mission.get("fallback_caller", vname))
			heli.call("attach_victim", vname)


func _on_mission_completed(_m: Dictionary, _reward: int) -> void:
	var heli := get_node_or_null("RescueHeli") as Node3D
	if heli and heli.has_method("detach_victim"):
		heli.call("detach_victim")


func _enforce_single_camera(target_cam: Camera3D) -> void:
	if _player:
		var fp := _player.get_node_or_null("CameraPivot/FirstPersonCamera") as Camera3D
		var tp := _player.get_node_or_null("CameraPivot/ThirdPersonArm/ThirdPersonCamera") as Camera3D
		if fp: fp.current = (fp == target_cam)
		if tp: tp.current = (tp == target_cam)
	for ent in _vehicles:
		if ent.chase_camera: ent.chase_camera.current = (ent.chase_camera == target_cam)
		if ent.cockpit_camera: ent.cockpit_camera.current = (ent.cockpit_camera == target_cam)


func get_controller_state() -> ControllerState:
	return _controller_state


func _on_veh_telemetry(speed_kmh: float, rpm_pct: float, altitude_m: float, fuel_pct: float, active: bool, ent: VehicleEntity) -> void:
	if not active or ent != _active_vehicle or _veh_telemetry_label == null:
		return
	var controls := "[WASD] Drive · [Space] Brake · [L] Lights · [K] Siren · [E/F] Exit"
	if _controller_state == ControllerState.IN_HELI:
		var seat_txt := "Pilot"
		var heli_p := ent.get_parent()
		if heli_p and heli_p.has_method("get_seat_label"):
			seat_txt = String(heli_p.call("get_seat_label"))
		controls = "[%s] · [Tab] Seat · [T] Doors · [B] Luggage · [R] Rope · [L] Lights · [F] Exit" % seat_txt
	if _veh_name_label:
		_veh_name_label.text = ent.vehicle_display_name.to_upper()
	if _veh_spd_bar:
		_veh_spd_bar.value = clampf(speed_kmh / 120.0 * 100.0, 0.0, 100.0)
	if _veh_rpm_bar:
		_veh_rpm_bar.value = clampf(rpm_pct, 0.0, 100.0)
	if _veh_fuel_bar:
		_veh_fuel_bar.value = clampf(fuel_pct, 0.0, 100.0)
	_veh_telemetry_label.text = "SPD %.0f km/h  |  RPM %.0f%%  |  ALT %.1fm  |  FUEL %.0f%%\n%s" % [
		speed_kmh, rpm_pct, altitude_m, fuel_pct, controls
	]


func _set_mouse_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	if _cursor_hint_panel:
		_cursor_hint_panel.visible = not captured


func _update_hud() -> void:
	var role_name: String = GameState.selected_role
	var col: Color = ROLE_COLORS.get(role_name, RescueUITheme.ACCENT_RESCUE)
	if _role_accent_bar:
		_role_accent_bar.color = col
	if _role_label:
		_role_label.text = "Responder: %s" % role_name
	if _weapon_badge_lbl:
		var w := "ALL WEAPONS UNLOCKED" if GameState.can_handle_all_weaponry else "Standard Gear"
		_weapon_badge_lbl.text = "%s  ·  [1] SWAT  [2] Businessman  [C/V] Cam  [M] Menu" % w


func set_character_role(role_name: String, all_weapons: bool, model_path: String) -> void:
	GameState.set_character(role_name, all_weapons, model_path)
	if _player and _player.has_method("set_character_model"):
		_player.set_character_model(model_path)
	_apply_player_shading()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused or (_pause_menu and _pause_menu.is_open):
		return

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		_set_mouse_captured(true)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_H:
			_hud_hidden = not _hud_hidden
			if _hud_root:
				_hud_root.visible = not _hud_hidden
			return
		if event.keycode == KEY_T and day_night:
			day_night.cycle_speed()
			return
		if event.keycode == KEY_N and day_night:
			day_night.cycle_phase()
			return
		if event.keycode == KEY_F7:
			set_character_role("SWAT", true, CHARACTER_MODELS["swat"])
			return
		if event.keycode == KEY_F8:
			set_character_role("Businessman", false, CHARACTER_MODELS["businessman"])
			return
		if _controller_state == ControllerState.ON_FOOT:
			if event.keycode == KEY_F and mission_manager and mission_manager.has_method("is_near_dispatch_desk"):
				if bool(mission_manager.call("is_near_dispatch_desk", _player.global_position)):
					mission_manager.call("open_dispatch_computer")
					get_viewport().set_input_as_handled()
					return
			if event.keycode == KEY_B:
				var heli := get_node_or_null("RescueHeli") as Node3D
				if heli and heli.has_method("toggle_luggage_ui") and _player.global_position.distance_to(heli.global_position) < 7.5:
					heli.call("toggle_luggage_ui")
					get_viewport().set_input_as_handled()
					return
			if event.is_action_pressed("veh_enter_exit"):
				if mission_manager and mission_manager.has_method("try_interact_victim"):
					var vres: Dictionary = mission_manager.call("try_interact_victim", _player.global_position)
					if bool(vres.get("ok", false)):
						get_viewport().set_input_as_handled()
						return
				if gear_rack and gear_rack.has_method("find_nearest_rack_item") and item_controller and item_controller.has_method("add_item_to_hotbar"):
					var ritem: Node = gear_rack.call("find_nearest_rack_item", _player.global_position, 2.8)
					if ritem and ritem.get("item_id") != null:
						var iid := String(ritem.get("item_id"))
						if bool(item_controller.call("add_item_to_hotbar", iid)):
							ritem.queue_free()
							get_viewport().set_input_as_handled()
							return
				for ent in _vehicles:
					if ent.can_enter():
						ent.enter_vehicle(_player)
						get_viewport().set_input_as_handled()
						return
			if event.keycode == KEY_TAB:
				if _player and _player.has_method("toggle_perspective"):
					_player.toggle_perspective()
			elif TELEPORTS.has(event.keycode):
				var tp: Array = TELEPORTS[event.keycode]
				_teleport_to(tp[0], tp[1])
