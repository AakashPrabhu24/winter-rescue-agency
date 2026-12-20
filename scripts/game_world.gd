extends Node3D

const AtmosphereFXScript := preload("res://scripts/atmosphere_fx.gd")
const HQGearRackScript := preload("res://scripts/hq_gear_rack.gd")
const ItemControllerScript := preload("res://scripts/item_controller.gd")
const HudMinimapScript := preload("res://scripts/hud_minimap.gd")
const WorldNameTagScript := preload("res://scripts/world_name_tag.gd")
const RemotePlayerScript := preload("res://scripts/remote_player.gd")
const BedrockRoutePlannerScript := preload("res://scripts/bedrock_route_planner.gd")

enum ControllerState { ON_FOOT, IN_CAR, IN_HELI }

var day_night: DayNightSystem
var atmosphere_fx: Node
var gear_rack: Node3D
var item_controller: Node
var hud_minimap: CanvasLayer
var mission_manager: MissionManager
var route_planner: Node3D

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
var _remote_players: Dictionary = {} # player_id -> RemotePlayer
var _webgl_opts_applied: bool = false
var _altitude_update_timer: float = 0.0
var _network_state_timer: float = 0.0
var _remote_hud_timer: float = 0.0
var _perf_overlay_layer: CanvasLayer
var _perf_overlay_label: Label
var _perf_overlay_timer: float = 0.0
var _stripped_trimesh_count: int = 0
var _active_graphics_preset: String = "medium"
var _opt_nodes: Array[GeometryInstance3D] = []

const GRAPHICS_PRESET_CONFIG := {
	"low": {
		"label": "LOW (320m · Fast WebGL)",
		"cam_far": 320.0,
		"scaling_3d_scale": 0.65,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"shadow_atlas": 1024,
		"shadow_dist": 65.0,
		"shadow_mode": DirectionalLight3D.SHADOW_ORTHOGONAL,
		"fog_scale": 1.28,
		"tree_lod0": 110.0,
		"tree_far": 300.0,
		"boulder_far": 190.0,
		"scatter_far": 120.0,
		"prop_far": 160.0,
		"power_far": 340.0,
		"hq_ext_far": 320.0,
		"clutter_far": 14.0,
		"furniture_far": 22.0,
		"glass_far": 60.0,
		"npc_cull": 35.0,
		"npc_vis": 75.0,
	},
	"medium": {
		"label": "MEDIUM (560m · Balanced)",
		"cam_far": 560.0,
		"scaling_3d_scale": 0.90,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"shadow_atlas": 2048,
		"shadow_dist": 110.0,
		"shadow_mode": DirectionalLight3D.SHADOW_ORTHOGONAL,
		"fog_scale": 1.0,
		"tree_lod0": 190.0,
		"tree_far": 500.0,
		"boulder_far": 320.0,
		"scatter_far": 190.0,
		"prop_far": 240.0,
		"power_far": 560.0,
		"hq_ext_far": 560.0,
		"clutter_far": 20.0,
		"furniture_far": 34.0,
		"glass_far": 100.0,
		"npc_cull": 60.0,
		"npc_vis": 115.0,
	},
	"high": {
		"label": "HIGH (1200m · Full Alpine)",
		"cam_far": 1200.0,
		"scaling_3d_scale": 1.0,
		"msaa_3d": Viewport.MSAA_2X,
		"shadow_atlas": 2048,
		"shadow_dist": 160.0,
		"shadow_mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
		"fog_scale": 0.80,
		"tree_lod0": 260.0,
		"tree_far": 750.0,
		"boulder_far": 480.0,
		"scatter_far": 260.0,
		"prop_far": 360.0,
		"power_far": 900.0,
		"hq_ext_far": 1050.0,
		"clutter_far": 28.0,
		"furniture_far": 48.0,
		"glass_far": 160.0,
		"npc_cull": 120.0,
		"npc_vis": 180.0,
	},
}

# Character models from tutorial room
const CHARACTER_MODELS := {
	"swat": "res://assets/models/characters/Swat.glb",
	"businessman": "res://assets/models/characters/Business Man.glb",
}

const ROLE_COLORS := {
	"Receptionist": Color(0.98, 0.72, 0.24),
	"Rescuer": Color(0.38, 0.88, 1.0),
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
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.set_music_ducked(false)
		audio.play_music("ingame", 1.2)
		audio.set_wind_intensity(0.28)

	if OS.has_feature("web"):
		RenderingServer.directional_shadow_atlas_set_size(1024, true)

	# 20-minute real-time cycle: 10 min Day + 10 min Night
	day_night = DayNightSystem.new()
	day_night.name = "DayNightSystem"
	add_child(day_night)
	day_night.sun_azimuth_deg = -132.0
	day_night.setup($WorldEnvironment, $SunLight, $SkySphere, 0.665, 1.0, 1.0)
	day_night.time_updated.connect(_on_time_updated)

	_build_hud()
	_build_perf_overlay()
	$World.scale = Vector3(1.0, 1.0, 1.0)
	_sanitize_imported_lights($World)
	_strip_decorative_trimesh_colliders($World)
	_optimize_world_for_runtime($World)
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
	await pop.populate(_player, day_night, $World)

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

	# Snap RescueHeli onto HQ v3's massive unobstructed Rooftop Helipad (Anchor_RoofHelipad)!
	var rb := get_node_or_null("ReplacedBuildings")
	var hq_root: Node3D = rb.call("get_hq_root") as Node3D if (rb and rb.has_method("get_hq_root")) else null
	var roof_hp: Vector3 = rb.call("get_hq_anchor", "Anchor_RoofHelipad", Vector3(12.5, 36.45, -70.0)) if (rb and rb.has_method("get_hq_anchor")) else Vector3(12.5, 36.45, -70.0)
	var heli_n := get_node_or_null("RescueHeli") as Node3D
	if heli_n:
		if heli_n is RigidBody3D:
			(heli_n as RigidBody3D).linear_velocity = Vector3.ZERO
			(heli_n as RigidBody3D).angular_velocity = Vector3.ZERO
		heli_n.global_position = roof_hp + Vector3(0.0, 0.30, 0.0)

	# Indoor HQ Tool Room (curated 12 items mounted straight onto Blender Anchor_ToolSlot_*!)
	gear_rack = HQGearRackScript.new()
	gear_rack.name = "HQGearRack"
	gear_rack.position = rb.call("get_hq_anchor", "Anchor_ToolRoomOrigin", Vector3(5.5, 28.85, -71.0)) if (rb and rb.has_method("get_hq_anchor")) else Vector3(5.5, 28.85, -71.0)
	add_child(gear_rack)
	gear_rack.build(self, hq_root)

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

	# Amazon Bedrock LLM optimal emergency route planner (car road vs heli air corridor)
	route_planner = BedrockRoutePlannerScript.new()
	route_planner.name = "BedrockRoutePlanner"
	add_child(route_planner)
	route_planner.setup(hud_minimap)
	route_planner.call("set_world_route_visible", false)

	_setup_multiplayer_integration()
	if OS.has_feature("web"):
		apply_webgl_runtime_optimizations(false)
	_collect_opt_nodes()
	apply_graphics_preset(GameState.graphics_preset)

	# Nametags kept strictly on player/NPC characters (removed from landmarks, cars, tools & gear rack)
	if _player and _player.has_method("refresh_name_tag"):
		_player.call("refresh_name_tag")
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

	# Role-locked spawning (Receptionist inside HQ by Dispatch Desk; Rescuers/Solo outside by Tool Room/Helipad)
	_spawn_player_for_role()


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
	var max_crew: int = 2 if OS.has_feature("web") else specs.size()
	for i in range(mini(specs.size(), max_crew)):
		var spec: Dictionary = specs[i]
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
		_spawn_player_for_role()
	, true)
	_pause_menu.pause_state_changed.connect(func(is_p: bool):
		if _hud_root:
			_hud_root.visible = (not _hud_hidden) and (not is_p)
		if _cursor_hint_panel:
			_cursor_hint_panel.visible = false
		if _player and _player.has_method("set_input_blocked"):
			_player.call("set_input_blocked", is_p)
		if _controller_state == ControllerState.ON_FOOT and item_controller and item_controller.has_method("set_hidden_for_vehicle"):
			item_controller.call("set_hidden_for_vehicle", is_p)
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
		if OS.has_feature("web") and (node is OmniLight3D or node is SpotLight3D):
			(node as Light3D).shadow_enabled = false
		var n := String(node.name)
		if n.begins_with("Omni_Light_") or "Lamp" in n:
			var target_e := minf(node.light_energy, 3.8)
			day_night.register_night_light(node as Light3D, 0.0, target_e)
		elif node.light_energy > 6.0:
			node.light_energy = 3.0
	for ch in node.get_children():
		_sanitize_imported_lights(ch)


func _strip_decorative_trimesh_colliders(world_root: Node) -> void:
	# Remove ConcavePolygonShape3D colliders on decorative non-playable meshes so
	# single-threaded physics stays light. Strictly keep roads, valley terrain,
	# avalanche slopes, and enterable buildings intact.
	var removed := 0
	var keep_keywords := ["road", "street", "highway", "bridge", "ramp", "terrain", "valley", "ground", "snowground", "floor", "avalanche", "slope", "hq", "rescuecentre", "building", "house", "home", "diner", "store", "station", "factory", "plant", "substation", "helipad", "apron", "driveway", "wall", "roof", "stair", "door", "deck", "platform", "slab"]
	var strip_keywords := ["distant", "horizon", "bg_", "background", "outer_mtn", "mountain_ring", "cliff_bg", "curb", "snowpole", "snow_pole", "pole", "pine", "tree", "foliage", "bush", "leaf", "branch", "boulder", "rock", "scatter", "prop", "bench", "barrel", "crate", "cone", "beacon", "lamp", "light", "sign", "fence", "drift", "furniture", "chair", "table", "desk", "monitor", "plant", "pot", "wire", "powerline", "cable", "flag", "banner", "guardrail", "berm"]

	for node in world_root.find_children("*", "CollisionShape3D", true, false):
		var cs := node as CollisionShape3D
		if not (cs.shape is ConcavePolygonShape3D):
			continue
		var full_name := String(cs.name).to_lower()
		var p := cs.get_parent()
		if p:
			full_name += " " + String(p.name).to_lower()
			var gp := p.get_parent()
			if gp and gp != world_root:
				full_name += " " + String(gp.name).to_lower()

		var should_strip := false
		for sk in strip_keywords:
			if sk in full_name:
				should_strip = true
				break
		if should_strip:
			for kk in keep_keywords:
				if kk in full_name and not ("curb" in full_name or "snowpole" in full_name or "snow_pole" in full_name or "prop" in full_name or "distant" in full_name or "background" in full_name or "horizon" in full_name or "berm" in full_name):
					should_strip = false
					break
		if should_strip:
			cs.disabled = true
			cs.shape = null
			if p is StaticBody3D:
				(p as StaticBody3D).collision_layer = 0
				(p as StaticBody3D).collision_mask = 0
			removed += 1

	_stripped_trimesh_count = removed
	print("[WorldOpt] Stripped %d decorative ConcavePolygonShape3D colliders." % removed)


func _build_tree_lod0_mesh() -> ArrayMesh:
	# Detailed, crisp, 100%-grounded snow-dusted alpine pine for near LOD0.
	# Completely replaces the corrupted/floating Detailed_Tree_* meshes from winter_rescue_world_large.glb.
	var mesh := ArrayMesh.new()
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.28, 0.18, 0.11)
	trunk_mat.roughness = 0.94
	var pine_dark := StandardMaterial3D.new()
	pine_dark.albedo_color = Color(0.09, 0.24, 0.14)
	pine_dark.roughness = 0.88
	var pine_mid := StandardMaterial3D.new()
	pine_mid.albedo_color = Color(0.13, 0.30, 0.18)
	pine_mid.roughness = 0.88
	var snow_mat := StandardMaterial3D.new()
	snow_mat.albedo_color = Color(0.88, 0.92, 0.97)
	snow_mat.roughness = 0.90

	var add_cyl := func(top_r: float, bot_r: float, h: float, y_ctr: float, segs: int, mat: Material) -> void:
		var cm := CylinderMesh.new()
		cm.top_radius = top_r
		cm.bottom_radius = bot_r
		cm.height = h
		cm.radial_segments = segs
		cm.rings = 1
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.create_from(cm, 0)
		var arr: Array = st.commit_to_arrays()
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for vi in range(verts.size()):
			verts[vi].y += y_ctr
		arr[Mesh.ARRAY_VERTEX] = verts
		var surf_idx := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(surf_idx, mat)

	# Sturdy grounded bark trunk + 4 rich tiered pine boughs + snow caps on upper ledges
	add_cyl.call(0.18, 0.38, 2.8, 1.35, 7, trunk_mat)
	add_cyl.call(0.95, 2.65, 2.6, 2.9, 8, pine_dark)
	add_cyl.call(0.65, 2.15, 0.45, 4.05, 8, snow_mat)
	add_cyl.call(0.68, 2.15, 2.4, 4.8, 8, pine_mid)
	add_cyl.call(0.45, 1.70, 0.42, 5.85, 8, snow_mat)
	add_cyl.call(0.38, 1.62, 2.2, 6.5, 8, pine_dark)
	add_cyl.call(0.22, 1.18, 0.38, 7.45, 8, snow_mat)
	add_cyl.call(0.05, 1.05, 2.0, 8.1, 8, pine_mid)
	add_cyl.call(0.04, 0.68, 0.85, 8.75, 8, snow_mat)
	return mesh


func _build_tree_lod1_mesh() -> ArrayMesh:
	# One vertex-colored surface means one draw call per spatial chunk instead
	# of four material passes for every far-tree batch.
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.93
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_tree_lod1_frustum(st, 0.27, 0.13, 0.0, 2.8, Color(0.25, 0.17, 0.12), 6)
	_append_tree_lod1_frustum(st, 2.45, 0.12, 2.0, 5.35, Color(0.09, 0.23, 0.15), 7)
	_append_tree_lod1_frustum(st, 1.95, 0.08, 3.35, 6.55, Color(0.12, 0.29, 0.18), 7)
	_append_tree_lod1_frustum(st, 1.40, 0.04, 4.75, 7.45, Color(0.08, 0.22, 0.14), 7)
	_append_tree_lod1_frustum(st, 0.82, 0.0, 6.25, 8.25, Color(0.13, 0.30, 0.18), 6)
	_append_tree_lod1_frustum(st, 2.28, 2.02, 2.04, 2.34, Color(0.86, 0.91, 0.96), 7)
	_append_tree_lod1_frustum(st, 1.78, 1.50, 3.39, 3.69, Color(0.86, 0.91, 0.96), 7)
	_append_tree_lod1_frustum(st, 1.25, 1.00, 4.79, 5.09, Color(0.86, 0.91, 0.96), 7)
	st.generate_normals()
	st.index()
	var mesh := st.commit() as ArrayMesh
	mesh.surface_set_material(0, material)
	return mesh


func _append_tree_lod1_frustum(st: SurfaceTool, bottom_radius: float, top_radius: float, bottom_y: float, top_y: float, color: Color, sides: int) -> void:
	for i in range(sides):
		var a0: float = TAU * float(i) / float(sides)
		var a1: float = TAU * float(i + 1) / float(sides)
		var bottom_a := Vector3(cos(a0) * bottom_radius, bottom_y, sin(a0) * bottom_radius)
		var bottom_b := Vector3(cos(a1) * bottom_radius, bottom_y, sin(a1) * bottom_radius)
		var top_a := Vector3(cos(a0) * top_radius, top_y, sin(a0) * top_radius)
		var top_b := Vector3(cos(a1) * top_radius, top_y, sin(a1) * top_radius)
		st.set_color(color)
		st.add_vertex(bottom_a)
		st.add_vertex(top_b)
		st.add_vertex(bottom_b)
		st.add_vertex(bottom_a)
		st.add_vertex(top_a)
		st.add_vertex(top_b)


func _optimize_world_for_runtime(world_root: Node) -> void:
	# Disable Godot's automatic mesh LOD switching which mangles thin trunks & multi-surface trees.
	if get_viewport():
		get_viewport().mesh_lod_threshold = 0.0

	# Instance repeated scenery in ~120m spatial chunks with explicit clean 3-tier tree LODs:
	#   LOD0 (0..lod0_end): full uncompressed imported tree/boulder mesh
	#   LOD1 (lod0_end..vis_end): crisp low-poly pine silhouette proxy (trees only)
	#   LOD2 (> vis_end): culled behind winter fog
	var is_web := OS.has_feature("web")
	var chunk_size: float = 120.0
	var tree_lod0_end: float = 150.0 if is_web else 240.0
	var groups: Dictionary = {}
	_gather_runtime_optimizations(world_root, groups, chunk_size)

	var batch_container := Node3D.new()
	batch_container.name = "SpatialMeshBatches"
	add_child(batch_container)

	var tree_lod1_mesh := _build_tree_lod1_mesh()
	var batch_count := 0
	var batched_instances := 0
	var tree_lod1_chunks := 0
	var released_source_meshes := 0
	var tree_lod1_vis_end: float = 420.0 if is_web else 680.0
	var tree_lod1_transforms: Dictionary = {}
	for key in groups.keys():
		var entry: Dictionary = groups[key]
		var list: Array = entry["list"]
		var is_tree: bool = bool(entry.get("is_tree", false))
		var opt_kind: String = String(entry.get("opt_kind", "prop"))
		var vis_end: float = float(entry["vis_end"])
		var lod0_end: float = minf(vis_end, tree_lod0_end) if is_tree else vis_end
		var sample := list[0] as MeshInstance3D
		if is_tree and vis_end > lod0_end:
			for tree_v in list:
				var tree_inst := tree_v as MeshInstance3D
				var xf: Transform3D = tree_inst.global_transform
				var sy: float = clampf(xf.basis.y.length(), 0.75, 1.85)
				var sxz: float = clampf(xf.basis.x.length(), 0.70, 1.65)
				var proxy_basis := Basis.from_euler(Vector3(0.0, tree_inst.global_rotation.y, 0.0)).scaled(Vector3(sxz, sy, sxz))
				var chunk_key: String = "%d_%d" % [int(floor(xf.origin.x / chunk_size)), int(floor(xf.origin.z / chunk_size))]
				var transforms: Array = tree_lod1_transforms.get(chunk_key, [])
				transforms.append(Transform3D(proxy_basis, xf.origin))
				tree_lod1_transforms[chunk_key] = transforms
		if list.size() < 2:
			sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sample.visibility_range_end = lod0_end
			sample.set_meta("opt_kind", "tree_lod0" if is_tree else opt_kind)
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
		mmi.visibility_range_begin = 0.0
		mmi.visibility_range_end = lod0_end
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		mmi.set_meta("opt_kind", "tree_lod0" if is_tree else opt_kind)
		batch_container.add_child(mmi)
		batch_count += 1
		batched_instances += list.size()

		# The instanced batches now own the visible geometry. These static imported
		# source nodes have no children or gameplay scripts; freeing them removes
		# thousands of idle nodes from the Web scene tree after their transforms
		# have been copied into the MultiMeshes.
		for src_v in list:
			var source_mesh := src_v as MeshInstance3D
			if is_instance_valid(source_mesh) and source_mesh.get_child_count() == 0:
				source_mesh.queue_free()
				released_source_meshes += 1

	# All tree types share the same low-poly LOD mesh. Aggregate their far
	# transforms by spatial chunk so hundreds of imported mesh variants don't
	# each become a separate distant draw call.
	for chunk_key in tree_lod1_transforms.keys():
		var transforms: Array = tree_lod1_transforms[chunk_key]
		if transforms.is_empty():
			continue
		var lod_mm := MultiMesh.new()
		lod_mm.transform_format = MultiMesh.TRANSFORM_3D
		lod_mm.mesh = tree_lod1_mesh
		lod_mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			var tree_xf: Transform3D = transforms[i]
			lod_mm.set_instance_transform(i, tree_xf)
		var lod_mmi := MultiMeshInstance3D.new()
		lod_mmi.name = "TreeLOD1Chunk_" + String(chunk_key)
		lod_mmi.multimesh = lod_mm
		lod_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lod_mmi.visibility_range_begin = tree_lod0_end - 8.0
		lod_mmi.visibility_range_end = tree_lod1_vis_end
		lod_mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		lod_mmi.set_meta("opt_kind", "tree_lod1")
		batch_container.add_child(lod_mmi)
		tree_lod1_chunks += 1

	print("[WorldOpt] Batched %d meshes into %d LOD0 + %d tree LOD1 chunks; released %d source mesh nodes (%.0fm)." % [batched_instances, batch_count, tree_lod1_chunks, released_source_meshes, chunk_size])


func _gather_runtime_optimizations(node: Node, groups: Dictionary, chunk_size: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var n := String(mi.name)
		var is_web := OS.has_feature("web")
		var vis_end := 0.0
		var is_tree := false
		var opt_kind := ""
		if n.begins_with("Pine_"):
			vis_end = 420.0 if is_web else 680.0
			is_tree = true
			opt_kind = "tree_lod0"
		elif n.begins_with("Boulder_"):
			vis_end = 260.0 if is_web else 420.0
			opt_kind = "boulder"
		elif n.begins_with("WinterScatter_"):
			vis_end = 180.0 if is_web else 240.0
			opt_kind = "scatter"

		if vis_end > 0.0 and mi.visible and mi.mesh != null:
			var p := mi.global_position
			var cx := int(floor(p.x / chunk_size))
			var cz := int(floor(p.z / chunk_size))
			var mat_key := str(mi.material_override.get_instance_id()) if mi.material_override else "0"
			var key := "%s_%s_%d_%d" % [str(mi.mesh.get_instance_id()), mat_key, cx, cz]
			if not groups.has(key):
				groups[key] = {"list": [], "vis_end": vis_end, "is_tree": is_tree, "opt_kind": opt_kind}
			groups[key]["list"].append(mi)
		elif n.begins_with("SupplyCache_") or n.begins_with("SignalBeacon_") or n.begins_with("RescueCone_") \
			or n.begins_with("OutpostProp_") or n.begins_with("HQ_Prop_") or n.begins_with("SnowPoles_") \
			or n.begins_with("FoundationDrift_") or n.begins_with("StreetLamp_"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 260.0
			mi.set_meta("opt_kind", "prop")
		elif n == "PowerLines" or n.begins_with("PowerPylon_"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 750.0
			mi.set_meta("opt_kind", "power")
	for ch in node.get_children():
		_gather_runtime_optimizations(ch, groups, chunk_size)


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
	_role_label.text = "Rescuer"
	_role_label.add_theme_font_size_override("font_size", 14)
	_role_label.add_theme_color_override("font_color", RescueUITheme.TEXT_PRIMARY)
	avbox.add_child(_role_label)

	_weapon_badge_lbl = Label.new()
	_weapon_badge_lbl.text = ""
	_weapon_badge_lbl.add_theme_font_size_override("font_size", 10)
	_weapon_badge_lbl.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	_weapon_badge_lbl.visible = false
	avbox.add_child(_weapon_badge_lbl)

	# Compact top-right clock card (no noisy hotkey wall)
	var time_card := PanelContainer.new()
	time_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	time_card.offset_left = -210.0
	time_card.offset_right = -20.0
	time_card.offset_top = 18.0
	time_card.offset_bottom = 68.0
	time_card.add_theme_stylebox_override(
		"panel",
		RescueUITheme.make_rounded_glass(Color(0.065, 0.08, 0.115, 0.80), Color(0.84, 0.90, 1.0, 0.20), 16, 14, 8)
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

	# --- Bottom-Center: Hidden by default for clean minimal HUD ---
	var zone_pc := PanelContainer.new()
	zone_pc.visible = false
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
	_veh_fuel_bar.visible = false
	vvb.add_child(_veh_spd_bar)
	vvb.add_child(_veh_rpm_bar)

	_veh_telemetry_label = Label.new()
	_veh_telemetry_label.add_theme_font_size_override("font_size", 10)
	_veh_telemetry_label.add_theme_color_override("font_color", RescueUITheme.TEXT_MUTED)
	_veh_telemetry_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_veh_telemetry_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vvb.add_child(_veh_telemetry_label)


func _build_perf_overlay() -> void:
	_perf_overlay_layer = CanvasLayer.new()
	_perf_overlay_layer.name = "PerfOverlayLayer"
	_perf_overlay_layer.layer = 50
	_perf_overlay_layer.visible = false
	add_child(_perf_overlay_layer)

	var pc := PanelContainer.new()
	pc.position = Vector2(12, 12)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.08, 0.78)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	pc.add_theme_stylebox_override("panel", sb)
	_perf_overlay_layer.add_child(pc)

	_perf_overlay_label = Label.new()
	_perf_overlay_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perf_overlay_label.add_theme_font_size_override("font_size", 11)
	_perf_overlay_label.add_theme_color_override("font_color", Color(0.76, 1.0, 0.80))
	_perf_overlay_label.text = "FPS: --"
	pc.add_child(_perf_overlay_label)


func _update_perf_overlay() -> void:
	if _perf_overlay_label == null:
		return
	var fps := Performance.get_monitor(Performance.TIME_FPS)
	var proc_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var phys_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_perf_overlay_label.text = "FPS: %.0f  |  Proc: %.2f ms  |  Phys: %.2f ms\nDraws: %d  |  Prims: %d" % [
		fps, proc_ms, phys_ms, draws, prims
	]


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
		# If boarding the helicopter while princess-carrying the rescued NPC, load them aboard!
		if _controller_state == ControllerState.IN_HELI and mission_manager and bool(mission_manager.get("carrying_victim")):
			var heli_n := ent.get_parent() as Node3D
			var vname := "Stranded Victim"
			if "active_mission" in mission_manager:
				vname = String(mission_manager.active_mission.get("fallback_caller", vname))
			if mission_manager.has_method("set_carrying_victim"):
				mission_manager.call("set_carrying_victim", false)
			if heli_n and heli_n.has_method("attach_victim"):
				heli_n.call("attach_victim", vname)
			if mission_manager.has_method("_show_alert"):
				mission_manager.call("_show_alert", "%s LOADED IN HELICOPTER · FLY TO HQ AGENCY HELIPAD!" % vname.to_upper(), Color(0.32, 0.96, 0.58), 6.0)
	elif _active_vehicle == ent:
		var was_heli := (_controller_state == ControllerState.IN_HELI)
		var heli_exit := ent.get_parent() as Node3D if was_heli else null
		_active_vehicle = null
		_controller_state = ControllerState.ON_FOOT
		var pcam: Camera3D = _player.get_active_camera() if _player and _player.has_method("get_active_camera") else null
		_enforce_single_camera(pcam)
		if _veh_panel:
			_veh_panel.visible = false
		# If exiting the helicopter before reaching the agency while victim is aboard, hand back to princess carry
		if was_heli and heli_exit and bool(heli_exit.get("victim_attached")) and mission_manager and bool(mission_manager.get("victim_secured")):
			if heli_exit.has_method("detach_victim"):
				heli_exit.call("detach_victim")
			if mission_manager.has_method("set_carrying_victim"):
				mission_manager.call("set_carrying_victim", true)
	if item_controller and item_controller.has_method("set_hidden_for_vehicle"):
		item_controller.call("set_hidden_for_vehicle", active)
	if route_planner and route_planner.has_method("set_world_route_visible"):
		route_planner.call("set_world_route_visible", _controller_state != ControllerState.ON_FOOT)
	if mission_manager and bool(mission_manager.get("mission_active")) and bool(mission_manager.get("call_accepted")):
		_request_ai_route_for_current_mission()
	if GameState.multiplayer_active and is_instance_valid(_player):
		_sync_local_player_vehicle_meta()
		var nm: Node = get_node_or_null("/root/NetworkManager")
		if nm and nm.has_method("send_player_state") and _player.has_method("get_anim_network_state"):
			nm.call("send_player_state", _player.call("get_anim_network_state"), true)


func _process(delta: float) -> void:
	if _perf_overlay_layer and _perf_overlay_layer.visible:
		_perf_overlay_timer += delta
		if _perf_overlay_timer >= 0.25:
			_perf_overlay_timer = 0.0
			_update_perf_overlay()

	# Atmosphere altitude changes are smooth; update their input at 10 Hz instead
	# of rebuilding the same altitude factors on every rendered frame.
	_altitude_update_timer += delta
	if _altitude_update_timer >= 0.1:
		_altitude_update_timer = 0.0
		var alt_y := 28.0
		if _active_vehicle and is_instance_valid(_active_vehicle.get_parent()):
			alt_y = (_active_vehicle.get_parent() as Node3D).global_position.y
		elif is_instance_valid(_player):
			alt_y = _player.global_position.y
		if day_night and day_night.has_method("set_altitude"):
			day_night.call("set_altitude", alt_y)
		if atmosphere_fx and atmosphere_fx.has_method("set_altitude"):
			atmosphere_fx.call("set_altitude", alt_y)

	if not GameState.multiplayer_active or not is_instance_valid(_player):
		return
	_network_state_timer += delta
	if _network_state_timer >= 0.07:
		_network_state_timer = 0.0
		_sync_local_player_vehicle_meta()
		var nm: Node = get_node_or_null("/root/NetworkManager")
		if nm and nm.has_method("send_player_state") and _player.has_method("get_anim_network_state"):
			nm.call("send_player_state", _player.call("get_anim_network_state"), false)
	_remote_hud_timer += delta
	if _remote_hud_timer >= 0.1:
		_remote_hud_timer = 0.0
		if hud_minimap and hud_minimap.has_method("set_remote_players"):
			hud_minimap.call("set_remote_players", _remote_players)


func _exit_tree() -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.stop_gameplay_loops()


func _on_item_used(item_id: String, action: String, hit_pos: Vector3, _hit_collider: Node) -> void:
	if mission_manager and mission_manager.has_method("apply_tool_hit"):
		mission_manager.call("apply_tool_hit", item_id, action, hit_pos)


func _request_ai_route_for_current_mission() -> void:
	if route_planner == null or mission_manager == null:
		return
	if not bool(mission_manager.get("mission_active")) or not bool(mission_manager.get("call_accepted")):
		route_planner.call("clear_route")
		return
	var target_pos: Vector3 = mission_manager.call("get_active_objective_pos") as Vector3 if mission_manager.has_method("get_active_objective_pos") else Vector3.ZERO
	if target_pos == Vector3.ZERO:
		route_planner.call("clear_route")
		return
	var start_pos := _player.global_position if is_instance_valid(_player) else Vector3(15.0, 31.5, -24.0)
	if _active_vehicle and is_instance_valid(_active_vehicle.get_parent()):
		start_pos = (_active_vehicle.get_parent() as Node3D).global_position
	var stage_i: int = int(mission_manager.get("rescue_stage"))
	var mode := "heli" if (_controller_state == ControllerState.IN_HELI or stage_i == 8 or stage_i == 5) else "car"
	var m_dict: Dictionary = mission_manager.get("active_mission") as Dictionary if mission_manager.get("active_mission") is Dictionary else {}
	var mods: Array = m_dict.get("modifiers", []) if m_dict.get("modifiers") is Array else []
	route_planner.call(
		"request_route",
		start_pos,
		target_pos,
		mode,
		String(m_dict.get("event_type", "AVALANCHE_RESCUE")),
		String(m_dict.get("clue_area", "Mountain Sector")),
		String(m_dict.get("title", "Emergency Rescue")),
		mods
	)


func _on_mission_stage_changed(stage: int, _prog: float) -> void:
	if stage in [2, 5, 6, 8]:
		_request_ai_route_for_current_mission()


func _on_mission_completed(_m: Dictionary, _reward: int) -> void:
	if route_planner and route_planner.has_method("clear_route"):
		route_planner.call("clear_route")
	if mission_manager and mission_manager.has_method("set_carrying_victim"):
		mission_manager.call("set_carrying_victim", false)
	var heli := get_node_or_null("RescueHeli") as Node3D
	if heli and heli.has_method("detach_victim") and bool(heli.get("victim_attached")):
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
	if target_cam:
		target_cam.far = get_active_cam_far()


func get_controller_state() -> ControllerState:
	return _controller_state


func _on_veh_telemetry(speed_kmh: float, rpm_pct: float, altitude_m: float, _fuel_pct: float, active: bool, ent: VehicleEntity) -> void:
	if not active or ent != _active_vehicle or _veh_telemetry_label == null:
		return
	var controls := "[WASD] Drive · [Space] Brake · [L] Lights · [K] Siren · [E/F] Exit"
	if _controller_state == ControllerState.IN_HELI:
		var seat_txt := "Pilot"
		var heli_p := ent.get_parent()
		if heli_p and heli_p.has_method("get_seat_label"):
			seat_txt = String(heli_p.call("get_seat_label"))
		controls = "[%s] · [Tab] Seat · [T] Doors · [R] Rope · [L] Lights · [F] Exit" % seat_txt
	if _veh_name_label:
		_veh_name_label.text = ent.vehicle_display_name.to_upper()
	if _veh_spd_bar:
		_veh_spd_bar.value = clampf(speed_kmh / 120.0 * 100.0, 0.0, 100.0)
	if _veh_rpm_bar:
		_veh_rpm_bar.value = clampf(rpm_pct, 0.0, 100.0)
	_veh_telemetry_label.text = "SPD %.0f km/h  |  RPM %.0f%%  |  ALT %.1fm\n%s" % [
		speed_kmh, rpm_pct, altitude_m, controls
	]


func _set_mouse_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	if _cursor_hint_panel:
		_cursor_hint_panel.visible = not captured


func _update_hud() -> void:
	var role_name: String = "Receptionist" if GameState.player_role == "receptionist" else "Rescuer"
	if not GameState.multiplayer_active and GameState.selected_role in ROLE_COLORS and GameState.selected_role != "None":
		role_name = GameState.selected_role
	var col: Color = ROLE_COLORS.get(role_name, RescueUITheme.ACCENT_RESCUE)
	if _role_accent_bar:
		_role_accent_bar.color = col
	if _role_label:
		if GameState.multiplayer_active:
			_role_label.text = "%s [%s]" % [GameState.display_name, role_name]
		else:
			_role_label.text = "Responder: %s" % role_name
	if _weapon_badge_lbl:
		_weapon_badge_lbl.text = "Role: %s  ·  [1-9] Tools  ·  [C/V] Cam  ·  [M] Map" % role_name


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused or (_pause_menu and _pause_menu.is_open):
		return

	if event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		_set_mouse_captured(true)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		# Shift+F8 avoids Firefox's reserved F3 shortcut and preserves F8 for
		# the bridge-rescue mission trigger.
		if event.keycode == KEY_F8 and event.shift_pressed and _perf_overlay_layer:
			_perf_overlay_layer.visible = not _perf_overlay_layer.visible
			if _perf_overlay_layer.visible:
				_perf_overlay_timer = 0.0
				_update_perf_overlay()
			get_viewport().set_input_as_handled()
			return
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
		if _controller_state == ControllerState.ON_FOOT:
			if event.keycode == KEY_F and mission_manager and mission_manager.has_method("can_open_dispatch_desk"):
				if bool(mission_manager.call("can_open_dispatch_desk", _player.global_position)):
					mission_manager.call("open_dispatch_computer")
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


# ------------------------------------------------------------------
# Role-Locked Spawning, Multiplayer Wiring & WebGL FPS Caps
# ------------------------------------------------------------------

func _get_role_spawn_transform(role: String, slot_idx: int) -> Dictionary:
	var rb := get_node_or_null("ReplacedBuildings")
	if role.to_lower() == "receptionist":
		var rpos: Vector3 = rb.call("get_hq_anchor", "Anchor_ReceptionistSpawn", Vector3(26.4, 32.75, -65.0)) if (rb and rb.has_method("get_hq_anchor")) else Vector3(26.4, 32.75, -65.0)
		return {
			"pos": rpos + Vector3(0.0, 0.15, 0.0),
			"yaw": 90.0,
			"label": "HQ DISPATCH ROOM (2F)",
		}
	var lpos: Vector3 = rb.call("get_hq_anchor", "Anchor_LobbySpawn", Vector3(15.0, 29.1, -64.2)) if (rb and rb.has_method("get_hq_anchor")) else Vector3(15.0, 29.1, -64.2)
	var clamped_slot: int = clampi(slot_idx, 1, 3)
	var slot_x_offset: float = float(clamped_slot - 2) * 1.4
	return {
		"pos": lpos + Vector3(slot_x_offset, 0.15, 0.0),
		"yaw": 0.0,
		"label": "HQ LOBBY (1F)",
	}


func _spawn_player_for_role() -> void:
	if not is_instance_valid(_player):
		return
	var my_info: Dictionary = GameState.lobby_players.get(GameState.player_id, {}) as Dictionary
	var slot_idx: int = int(my_info.get("slot", 2))
	var sp: Dictionary = _get_role_spawn_transform(GameState.player_role, slot_idx)
	_player.velocity = Vector3.ZERO
	_player.global_position = sp["pos"] as Vector3
	_player.rotation = Vector3(0.0, float(sp["yaw"]), 0.0)
	if _zone_label:
		_zone_label.text = "%s  ·  [F1]HQ [F2]Town [F3]Pass [F4]Falls [F5]Plant [F6]Bridge" % String(sp["label"])
	print("Player spawned (%s): %s" % [GameState.player_role, str(_player.global_position)])


func _sync_local_player_vehicle_meta() -> void:
	if not is_instance_valid(_player) or not _player.has_method("set_network_vehicle_state"):
		return
	if _controller_state == ControllerState.IN_HELI:
		var heli: Node = get_node_or_null("RescueHeli")
		var s_idx: int = int(heli.get("current_seat")) if heli else 0
		var rap: bool = bool(heli.get("rope_deployed")) if heli else false
		var rlen: float = float(heli.get("rope_length")) if heli else 0.0
		_player.call("set_network_vehicle_state", "RescueHeli", s_idx, rap, rlen)
	elif _controller_state == ControllerState.IN_CAR:
		_player.call("set_network_vehicle_state", "RescueCar", 0, false, 0.0)
	else:
		_player.call("set_network_vehicle_state", "", 0, false, 0.0)


func _setup_multiplayer_integration() -> void:
	var heli_n: Node = get_node_or_null("RescueHeli")
	if heli_n and heli_n.has_method("set_local_player_id"):
		heli_n.call("set_local_player_id", GameState.player_id)
	var car_n: Node = get_node_or_null("RescueCar")
	if car_n:
		var car_ent: Node = car_n.get_node_or_null("VehicleEntity")
		if car_ent and car_ent.has_method("set_local_player_id"):
			car_ent.call("set_local_player_id", GameState.player_id)

	var nm: Node = get_node_or_null("/root/NetworkManager")
	if nm:
		if not nm.is_connected("remote_player_updated", _on_remote_player_updated):
			nm.connect("remote_player_updated", _on_remote_player_updated)
		if not nm.is_connected("remote_player_left", _on_remote_player_left):
			nm.connect("remote_player_left", _on_remote_player_left)
		if not nm.is_connected("dispatch_synced", _on_dispatch_synced):
			nm.connect("dispatch_synced", _on_dispatch_synced)
		if not nm.is_connected("heli_synced", _on_heli_synced):
			nm.connect("heli_synced", _on_heli_synced)
		if not nm.is_connected("mission_synced", _on_mission_synced):
			nm.connect("mission_synced", _on_mission_synced)
		if not nm.is_connected("mission_completed_synced", _on_mission_completed_synced):
			nm.connect("mission_completed_synced", _on_mission_completed_synced)
		if not nm.is_connected("connection_failed", _on_network_connection_failed):
			nm.connect("connection_failed", _on_network_connection_failed)

	if GameState.multiplayer_active:
		for pid_v in GameState.lobby_players.keys():
			var pid: String = String(pid_v)
			if pid == "" or pid == GameState.player_id:
				continue
			var p_info: Dictionary = GameState.lobby_players[pid_v] as Dictionary
			_ensure_remote_player(pid, p_info)
		if hud_minimap and hud_minimap.has_method("set_remote_players"):
			hud_minimap.call("set_remote_players", _remote_players)


func _ensure_remote_player(pid: String, info: Dictionary = {}) -> Node3D:
	if _remote_players.has(pid) and is_instance_valid(_remote_players[pid]):
		return _remote_players[pid] as Node3D
	var p_info: Dictionary = info
	if p_info.is_empty() and GameState.lobby_players.has(pid):
		p_info = GameState.lobby_players[pid] as Dictionary
	var p_name: String = String(p_info.get("name", "Responder"))
	var p_role: String = String(p_info.get("role", "rescuer"))
	var p_slot: int = int(p_info.get("slot", 1))
	var rp := RemotePlayerScript.new() as Node3D
	add_child(rp)
	rp.call("setup", pid, p_name, p_role)
	var sp: Dictionary = _get_role_spawn_transform(p_role, p_slot)
	rp.global_position = sp["pos"] as Vector3
	rp.rotation = Vector3(0.0, float(sp["yaw"]), 0.0)
	_remote_players[pid] = rp
	return rp


func _on_remote_player_updated(pid: String, state: Dictionary) -> void:
	if pid == "" or pid == GameState.player_id:
		return
	var rp: Node3D = _ensure_remote_player(pid)
	if is_instance_valid(rp) and rp.has_method("apply_network_state"):
		rp.call("apply_network_state", state)
	var car_n: Node = get_node_or_null("RescueCar")
	if car_n:
		var car_ent: Node = car_n.get_node_or_null("VehicleEntity")
		if car_ent:
			if String(state.get("in_vehicle", "")) == "RescueCar":
				if car_ent.has_method("set_remote_driver"):
					car_ent.call("set_remote_driver", pid)
			elif String(car_ent.get("driver_player_id")) == pid:
				if car_ent.has_method("release_player_seat"):
					car_ent.call("release_player_seat", pid)
	if hud_minimap and hud_minimap.has_method("set_remote_players"):
		hud_minimap.call("set_remote_players", _remote_players)


func _on_remote_player_left(pid: String) -> void:
	if _remote_players.has(pid):
		var rp: Node = _remote_players[pid] as Node
		_remote_players.erase(pid)
		if is_instance_valid(rp):
			rp.queue_free()
	var heli_n: Node = get_node_or_null("RescueHeli")
	if heli_n and heli_n.has_method("release_player_seat"):
		heli_n.call("release_player_seat", pid)
	var car_n: Node = get_node_or_null("RescueCar")
	if car_n:
		var car_ent: Node = car_n.get_node_or_null("VehicleEntity")
		if car_ent and car_ent.has_method("release_player_seat"):
			car_ent.call("release_player_seat", pid)
	if hud_minimap and hud_minimap.has_method("set_remote_players"):
		hud_minimap.call("set_remote_players", _remote_players)


func _on_dispatch_synced(event_data: Dictionary) -> void:
	if mission_manager and mission_manager.has_method("apply_remote_dispatch_event"):
		mission_manager.call("apply_remote_dispatch_event", event_data)


func _on_heli_synced(heli_state: Dictionary) -> void:
	var heli_n: Node = get_node_or_null("RescueHeli")
	if heli_n and heli_n.has_method("apply_remote_heli_state"):
		heli_n.call("apply_remote_heli_state", heli_state)


func _on_mission_synced(mission_state: Dictionary) -> void:
	if mission_manager and mission_manager.has_method("apply_remote_mission_state"):
		mission_manager.call("apply_remote_mission_state", mission_state)


func _on_mission_completed_synced(completion_data: Dictionary) -> void:
	if mission_manager and mission_manager.has_method("apply_remote_mission_complete"):
		mission_manager.call("apply_remote_mission_complete", completion_data)


func _on_network_connection_failed(_reason: String) -> void:
	var pids: Array = _remote_players.keys()
	for pid_v in pids:
		_on_remote_player_left(String(pid_v))
	_remote_players.clear()
	if hud_minimap and hud_minimap.has_method("set_remote_players"):
		hud_minimap.call("set_remote_players", {})
	if _player and _player.has_method("refresh_name_tag"):
		_player.call("refresh_name_tag")
	_update_hud()
	if mission_manager and mission_manager.has_method("_show_alert"):
		mission_manager.call("_show_alert", "DISCONNECTED — SWITCHED TO SOLO MODE", Color(1.0, 0.48, 0.24), 6.5)


func _halve_particle_amount_once(p: GPUParticles3D) -> void:
	if p == null:
		return
	if p.has_meta("_web_halved"):
		return
	p.set_meta("_web_halved", true)
	p.amount = maxi(1, int(round(float(p.amount) * 0.5)))


func apply_webgl_runtime_optimizations(force_web: bool = false) -> void:
	if not (OS.has_feature("web") or force_web):
		return
	_webgl_opts_applied = true
	var vp: Viewport = get_viewport()
	if vp:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.scaling_3d_scale = 0.65
		vp.mesh_lod_threshold = 0.0
		var active_cam := vp.get_camera_3d()
		if active_cam:
			active_cam.far = get_active_cam_far()
	RenderingServer.directional_shadow_atlas_set_size(1024, true)

	var sun := get_node_or_null("SunLight") as DirectionalLight3D
	if sun:
		# A single large directional shadow map is costly on Firefox's WebGL path.
		sun.shadow_enabled = false
		sun.directional_shadow_max_distance = 70.0
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL

	# Ensure ALL OmniLight3D & SpotLight3D have shadows disabled on Web
	for lt in find_children("*", "Light3D", true, false):
		if lt is OmniLight3D or lt is SpotLight3D:
			(lt as Light3D).shadow_enabled = false

	var env_node := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env_node and env_node.environment:
		env_node.environment.glow_enabled = false
		env_node.environment.ssao_enabled = false
		env_node.environment.ssr_enabled = false
		env_node.environment.volumetric_fog_enabled = false

	# Swap heavy custom water/waterfall/mist shaders to lightweight unshaded/translucent StandardMaterial3D on Web
	var world_n := get_node_or_null("World")
	if world_n:
		_swap_heavy_shaders_and_shadows_for_web(world_n)

	if _player:
		var fs := _player.get_node_or_null("FallingSnow") as GPUParticles3D
		if fs:
			fs.emitting = false
			fs.visible = false
			fs.amount = 1
	var heli_n := get_node_or_null("RescueHeli")
	if heli_n:
		var rw := heli_n.get_node_or_null("RotorWash") as GPUParticles3D
		if rw:
			rw.amount = mini(rw.amount, 8)
	var car_n := get_node_or_null("RescueCar")
	if car_n:
		for pn in ["SprayRL", "SprayRR", "ExhaustSmoke"]:
			var cp := car_n.get_node_or_null(pn) as GPUParticles3D
			if cp:
				cp.amount = mini(cp.amount, 8)

	if atmosphere_fx and atmosphere_fx.has_method("apply_web_perf_mode"):
		atmosphere_fx.call("apply_web_perf_mode", true)
	if mission_manager and mission_manager.has_method("apply_web_perf_mode"):
		mission_manager.call("apply_web_perf_mode", true)

	var pop := get_node_or_null("WorldPopulation")
	if pop and pop.has_method("apply_web_perf_mode"):
		pop.call("apply_web_perf_mode", true, world_n)

	var hq_life: Node = find_child("HQOfficeLife", true, false)
	if hq_life and hq_life.has_method("apply_web_perf_mode"):
		hq_life.call("apply_web_perf_mode", true)

	while _ai_crew.size() > 2:
		var npc: RescueAINpc = _ai_crew.pop_back()
		if is_instance_valid(npc):
			if day_night and day_night.get("_night_lights") is Array:
				var lights_arr: Array = day_night.get("_night_lights") as Array
				for li in range(lights_arr.size() - 1, -1, -1):
					var entry: Dictionary = lights_arr[li] as Dictionary
					var l_node: Variant = entry.get("light")
					if l_node is Node and is_instance_valid(l_node as Node) and npc.is_ancestor_of(l_node as Node):
						lights_arr.remove_at(li)
			npc.queue_free()


func get_active_cam_far() -> float:
	var cfg: Dictionary = GRAPHICS_PRESET_CONFIG.get(_active_graphics_preset, GRAPHICS_PRESET_CONFIG["medium"]) as Dictionary
	return float(cfg.get("cam_far", 560.0))


func get_graphics_preset() -> String:
	return _active_graphics_preset


func _collect_opt_nodes() -> void:
	_opt_nodes.clear()
	var roots: Array[Node] = []
	for rn in ["SpatialMeshBatches", "World", "ReplacedBuildings", "WorldPopulation"]:
		var r := get_node_or_null(rn)
		if r:
			roots.append(r)
	for r in roots:
		for ch in r.find_children("*", "GeometryInstance3D", true, false):
			if ch.has_meta("opt_kind"):
				_opt_nodes.append(ch as GeometryInstance3D)


func apply_graphics_preset(preset: String = "") -> void:
	var is_web := OS.has_feature("web")
	var p := preset.strip_edges().to_lower()
	if not GRAPHICS_PRESET_CONFIG.has(p):
		p = GameState.graphics_preset if GRAPHICS_PRESET_CONFIG.has(GameState.graphics_preset) else ("low" if OS.has_feature("web") else "medium")
	if is_web:
		p = "low"
	_active_graphics_preset = p
	var cfg: Dictionary = GRAPHICS_PRESET_CONFIG[p] as Dictionary

	var vp := get_viewport()
	if vp:
		vp.mesh_lod_threshold = 0.0 # Keep original GLB tree silhouettes intact (zero broken auto-LODs)
		vp.scaling_3d_scale = float(cfg["scaling_3d_scale"])
		vp.msaa_3d = Viewport.MSAA_DISABLED if is_web else int(cfg["msaa_3d"])
		var active_cam := vp.get_camera_3d()
		if active_cam:
			active_cam.far = float(cfg["cam_far"])
	if _player:
		var fp := _player.get_node_or_null("CameraPivot/FirstPersonCamera") as Camera3D
		var tp := _player.get_node_or_null("CameraPivot/ThirdPersonArm/ThirdPersonCamera") as Camera3D
		if fp: fp.far = float(cfg["cam_far"])
		if tp: tp.far = float(cfg["cam_far"])
	for ent in _vehicles:
		if ent.chase_camera: ent.chase_camera.far = float(cfg["cam_far"])
		if ent.cockpit_camera: ent.cockpit_camera.far = float(cfg["cam_far"])

	var atlas_sz := 1024 if is_web else int(cfg["shadow_atlas"])
	RenderingServer.directional_shadow_atlas_set_size(atlas_sz, true)
	var sun := get_node_or_null("SunLight") as DirectionalLight3D
	if sun:
		sun.directional_shadow_max_distance = float(cfg["shadow_dist"])
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if is_web else int(cfg["shadow_mode"])

	if day_night:
		day_night.max_fog_density_scale = float(cfg["fog_scale"])

	if _opt_nodes.is_empty():
		_collect_opt_nodes()

	var tree_lod0 := float(cfg["tree_lod0"])
	var tree_far := float(cfg["tree_far"])
	var boulder_far := float(cfg["boulder_far"])
	var scatter_far := float(cfg["scatter_far"])
	var prop_far := float(cfg["prop_far"])
	var power_far := float(cfg["power_far"])
	var hq_ext_far := float(cfg["hq_ext_far"])
	var clutter_far := float(cfg["clutter_far"])
	var furniture_far := float(cfg["furniture_far"])
	var glass_far := float(cfg["glass_far"])
	var npc_cull := float(cfg["npc_cull"])
	var npc_vis := float(cfg["npc_vis"])

	var updated := 0
	for i in range(_opt_nodes.size() - 1, -1, -1):
		var gi := _opt_nodes[i]
		if not is_instance_valid(gi):
			_opt_nodes.remove_at(i)
			continue
		var kind := String(gi.get_meta("opt_kind", ""))
		match kind:
			"tree_lod0":
				gi.visibility_range_begin = 0.0
				gi.visibility_range_end = minf(tree_lod0, tree_far)
			"tree_lod1":
				gi.visibility_range_begin = maxf(0.0, tree_lod0 - 8.0)
				gi.visibility_range_end = tree_far
			"boulder":
				gi.visibility_range_end = boulder_far
			"scatter":
				gi.visibility_range_end = scatter_far
			"prop":
				gi.visibility_range_end = prop_far
			"power":
				gi.visibility_range_end = power_far
			"hq_ext":
				gi.visibility_range_end = hq_ext_far
			"clutter":
				gi.visibility_range_end = clutter_far
			"furniture":
				gi.visibility_range_end = furniture_far
			"glass":
				gi.visibility_range_end = glass_far
		updated += 1

	# Sync ambient NPC & HQ office staff culling distances dynamically
	var pop := get_node_or_null("WorldPopulation")
	if pop:
		for ch in pop.find_children("*", "Node3D", true, false):
			if ch.get_script() and String(ch.get_script().resource_path).ends_with("ambient_npc.gd"):
				ch.set_meta("cull_dist_override", npc_cull)
				for mi in ch.find_children("*", "MeshInstance3D", true, false):
					(mi as GeometryInstance3D).visibility_range_end = npc_vis
	var hq_life := find_child("HQOfficeLife", true, false)
	if hq_life:
		hq_life.set_meta("cull_dist_override", minf(npc_cull, 55.0))

	print("[Graphics] Applied preset=%s (cam_far=%.0fm, scale=%.2f, shadow=%.0fm, fog=%.2fx, updated=%d nodes)" % [
		p, float(cfg["cam_far"]), float(cfg["scaling_3d_scale"]), float(cfg["shadow_dist"]), float(cfg["fog_scale"]), updated
	])


func _swap_heavy_shaders_and_shadows_for_web(root: Node) -> void:
	var no_shadow_tokens := ["curb", "snowpole", "snow_pole", "pole", "pine", "tree", "foliage", "bush", "leaf", "prop", "chair", "table", "desk", "bench", "barrel", "crate", "lamp", "furniture", "monitor", "cabinet", "shelf", "scatter", "drift", "cone", "sign"]
	var water_mat := StandardMaterial3D.new()
	water_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.albedo_color = Color(0.16, 0.44, 0.58, 0.86)

	var fall_mat := StandardMaterial3D.new()
	fall_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fall_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fall_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	fall_mat.albedo_color = Color(0.76, 0.90, 1.0, 0.72)

	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nl := String(mi.name).to_lower()
		for tok in no_shadow_tokens:
			if tok in nl:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				break
		if mi.material_override is ShaderMaterial:
			var sp := String((mi.material_override as ShaderMaterial).shader.resource_path).to_lower()
			if "alpine_water" in sp:
				mi.material_override = water_mat
			elif "waterfall" in sp or "valley_mist" in sp:
				mi.material_override = fall_mat
		elif mi.mesh:
			for si in range(mi.mesh.get_surface_count()):
				var smat := mi.get_active_material(si)
				if smat is ShaderMaterial and (smat as ShaderMaterial).shader:
					var sp2 := String((smat as ShaderMaterial).shader.resource_path).to_lower()
					if "alpine_water" in sp2:
						mi.set_surface_override_material(si, water_mat)
					elif "waterfall" in sp2 or "valley_mist" in sp2:
						mi.set_surface_override_material(si, fall_mat)
