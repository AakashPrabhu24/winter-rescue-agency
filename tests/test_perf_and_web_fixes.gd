extends SceneTree

## Black-box Acceptance & Regression Test Suite for WebGL Performance,
## White-Barrier Fix, Clean Runtime, and Asset/Multiplayer Preservation.
##
## Run headless (structural + scene + snapshot contract):
##   godot --headless --path <repo> --script res://tests/test_perf_and_web_fixes.gd
## Run windowed GL Compatibility (also enforces real GPU draw-call & frame-time budgets):
##   godot --disable-vsync --max-fps 0 --path <repo> --script res://tests/test_perf_and_web_fixes.gd

var _passed: int = 0
var _failed: int = 0
var _current_test: String = ""
var _current_failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _ensure_autoloads() -> void:
	var autoloads := [
		["GameState", "res://scripts/game_state.gd"],
		["CursorGuard", "res://scripts/cursor_guard.gd"],
		["AudioManager", "res://scripts/audio_manager.gd"],
		["NetworkManager", "res://scripts/network_manager.gd"],
	]
	for item in autoloads:
		var nname: String = item[0]
		var spath: String = item[1]
		if root.get_node_or_null(nname) == null:
			var scr := ResourceLoader.load(spath) as Script
			if scr:
				var inst := scr.new() as Node
				inst.name = nname
				root.add_child(inst)


func _run() -> void:
	_ensure_autoloads()
	await process_frame
	await physics_frame

	var tests: Array[String] = [
		"test_01_project_settings_and_export_config",
		"test_02_preservation_contracts_scripts_and_assets",
		"test_03_main_menu_background_3d_clean_and_budget",
		"test_04_game_world_web_fixes_white_barrier_lights_and_perf",
	]

	for tname in tests:
		_current_test = tname
		_current_failed = false
		print("[RUN ] %s" % tname)
		await call(tname)
		if _current_failed:
			_failed += 1
			print("[FAIL] %s" % tname)
		else:
			_passed += 1
			print("[PASS] %s" % tname)

	for _i in range(4):
		await process_frame

	var total := _passed + _failed
	print("========================================")
	print("PERF & WEB FIXES SUMMARY: %d/%d passed, %d failed" % [_passed, total, _failed])
	print("========================================")
	quit(0 if _failed == 0 else 1)


# ---------------------------------------------------------------------------
# Assertions & Helpers
# ---------------------------------------------------------------------------

func _fail(msg: String) -> void:
	_current_failed = true
	printerr("  ASSERTION FAILED (%s): %s" % [_current_test, message_safe(msg)])


func message_safe(msg: String) -> String:
	return msg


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


func _assert_lt(actual: float, threshold: float, label: String) -> bool:
	if not (actual < threshold):
		_fail("%s: expected < %.3f, got %.3f" % [label, threshold, actual])
		return false
	return true


func _assert_le(actual: float, threshold: float, label: String) -> bool:
	if not (actual <= threshold):
		_fail("%s: expected <= %.3f, got %.3f" % [label, threshold, actual])
		return false
	return true


func _step_frames(count: int) -> void:
	for _i in range(count):
		await process_frame
		await physics_frame


func _cleanup_node(node: Node) -> void:
	if is_instance_valid(node):
		if node.get_parent():
			node.get_parent().remove_child(node)
		node.queue_free()
	await process_frame
	await process_frame
	await process_frame


func _count_unbatched_pines(world: Node) -> int:
	var count := 0
	for mi in world.find_children("*", "MeshInstance3D", true, false):
		var inst := mi as MeshInstance3D
		if inst.visible and String(inst.name).begins_with("Pine_"):
			count += 1
	return count


func _find_name_contains(root_n: Node, substr: String) -> Node:
	if substr in String(root_n.name):
		return root_n
	for ch in root_n.get_children():
		var found := _find_name_contains(ch, substr)
		if found:
			return found
	return null


func _sample_avg_metrics(perf_diag: Script, world: Node, frames_n: int = 30) -> Dictionary:
	var sum_proc := 0.0
	var sum_frame := 0.0
	var sum_draws := 0.0
	var max_draws := 0
	var last_snap: Dictionary = {}
	for _i in range(frames_n):
		await process_frame
		var snap: Dictionary = perf_diag.call("capture_snapshot", world)
		last_snap = snap
		sum_proc += float(snap.get("process_ms", 0.0))
		sum_frame += float(snap.get("frame_ms", 0.0))
		var dc := int(snap.get("draw_calls", 0))
		sum_draws += float(dc)
		max_draws = maxi(max_draws, dc)
	var denom := float(maxi(1, frames_n))
	last_snap["avg_process_ms"] = sum_proc / denom
	last_snap["avg_frame_ms"] = sum_frame / denom
	last_snap["avg_draw_calls"] = sum_draws / denom
	last_snap["max_draw_calls"] = max_draws
	return last_snap


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

func test_01_project_settings_and_export_config() -> void:
	# Verify depth prepass disabled, Web HiDPI disabled, and Web MSAA disabled
	var depth_prepass := bool(ProjectSettings.get_setting("rendering/driver/depth_prepass/enable", true))
	_assert_false(depth_prepass, "rendering/driver/depth_prepass/enable must be false")

	var hidpi_web := bool(ProjectSettings.get_setting("display/window/dpi/allow_hidpi", false) if OS.has_feature("web") else ProjectSettings.get_setting("display/window/dpi/allow_hidpi.web", true))
	_assert_false(hidpi_web, "display/window/dpi/allow_hidpi.web must be false")

	var msaa_web := int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 2) if OS.has_feature("web") else ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d.web", 2))
	_assert_eq(msaa_web, 0, "rendering/anti_aliasing/quality/msaa_3d.web must be 0")

	_assert_eq(String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")), "gl_compatibility", "renderer must remain gl_compatibility")
	_assert_eq(int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second.web", 0)), 30, "physics_ticks_per_second.web must remain 30")
	_assert_true(bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false)), "physics_interpolation must remain true")

	# Verify export_presets.cfg preserves single-threaded Web export contract
	var cfg := ConfigFile.new()
	var err := cfg.load("res://export_presets.cfg")
	_assert_eq(err, OK, "export_presets.cfg loads cleanly")
	if err == OK:
		_assert_false(bool(cfg.get_value("preset.0.options", "variant/thread_support", true)), "Web preset thread_support must remain false")
		_assert_true(String(cfg.get_value("preset.0", "export_path", "")).ends_with("index.html"), "Web export_path must point to index.html")


func test_02_preservation_contracts_scripts_and_assets() -> void:
	var required_scripts := [
		"res://scripts/perf_diagnostics.gd",
		"res://scripts/network_manager.gd",
		"res://scripts/remote_player.gd",
		"res://scripts/mission_manager.gd",
		"res://scripts/rescue_car.gd",
		"res://scripts/rescue_heli.gd",
		"res://scripts/vehicle_entity.gd",
	]
	for sp in required_scripts:
		_assert_true(ResourceLoader.exists(sp), "Missing required script: %s" % sp)
		var loaded := ResourceLoader.load(sp)
		_assert_true(loaded != null, "Failed to load script: %s" % sp)

	var required_aws := [
		"res://aws/local_ws_test.py",
		"res://aws/test_ws_relay.py",
		"res://aws/lambda/handler.py",
	]
	for ap in required_aws:
		_assert_true(FileAccess.file_exists(ap), "Missing multiplayer AWS file: %s" % ap)

	var preserved_assets := [
		"res://assets/worlds/winter_rescue_world_large.glb",
		"res://assets/models/buildings/jp_rescue_centre.glb",
		"res://assets/models/buildings/house_10.glb",
		"res://assets/models/vehicles/passenger_car_pack/scene.gltf",
		"res://assets/models/vehicles/rescue_heli.glb",
		"res://assets/models/characters/Swat.glb",
		"res://assets/models/characters/Business Man.glb",
	]
	for asset_path in preserved_assets:
		_assert_true(FileAccess.file_exists(asset_path), "Missing original asset: %s" % asset_path)
		var fa := FileAccess.open(asset_path, FileAccess.READ)
		_assert_true(fa != null and fa.get_length() > 1024, "Original asset must remain intact & non-empty: %s" % asset_path)


func test_03_main_menu_background_3d_clean_and_budget() -> void:
	var perf_diag := ResourceLoader.load("res://scripts/perf_diagnostics.gd") as Script
	_assert_true(perf_diag != null, "scripts/perf_diagnostics.gd must load")
	var main_scene := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	_assert_true(main_scene != null, "scenes/main.tscn must load")
	if perf_diag == null or main_scene == null:
		return

	var main_inst := main_scene.instantiate()
	root.add_child(main_inst)
	await _step_frames(15)

	_assert_true(main_inst.get_node_or_null("MenuUI/MenuManager") != null, "main.tscn must contain MenuUI/MenuManager")
	var bg3d := main_inst.get_node_or_null("Background3D")
	_assert_true(bg3d != null, "main.tscn must contain Background3D")

	var snap: Dictionary = await _sample_avg_metrics(perf_diag, main_inst, 20)
	print("  [MainMenu] avg_draws=%.1f avg_proc=%.2fms avg_frame=%.2fms lights=%d" % [
		float(snap.get("avg_draw_calls", 0.0)),
		float(snap.get("avg_process_ms", 0.0)),
		float(snap.get("avg_frame_ms", 0.0)),
		int(snap.get("active_lights_omni_spot", -1)),
	])

	if DisplayServer.get_name() != "headless":
		# Baseline menu was ~2,290 draws with depth_prepass=true; disabling prepass alone halves this
		_assert_lt(float(snap.get("avg_draw_calls", 9999.0)), 1200.0, "Main Menu GL draw calls")

	await _cleanup_node(main_inst)


func test_04_game_world_web_fixes_white_barrier_lights_and_perf() -> void:
	var perf_diag := ResourceLoader.load("res://scripts/perf_diagnostics.gd") as Script
	_assert_true(perf_diag != null, "scripts/perf_diagnostics.gd must load")
	var gw_scene := ResourceLoader.load("res://scenes/game_world.tscn") as PackedScene
	_assert_true(gw_scene != null, "scenes/game_world.tscn must load")
	if perf_diag == null or gw_scene == null:
		return

	var gs := root.get_node_or_null("GameState")
	if gs:
		gs.call("reset_multiplayer_session")

	var gw := gw_scene.instantiate()
	root.add_child(gw)
	# Allow async _ready() population, upgrades, gear rack & atmosphere setup to finish
	await _step_frames(20)

	# Force Web runtime optimizations + low graphics preset (mirrors Chrome WebGL runtime)
	if gw.has_method("apply_webgl_runtime_optimizations"):
		gw.call("apply_webgl_runtime_optimizations", true)
	if gw.has_method("apply_graphics_preset"):
		gw.call("apply_graphics_preset", "low")
	await _step_frames(20)

	# 1. Verify PerfDiagnostics contract keys exist
	var snap0: Dictionary = perf_diag.call("capture_snapshot", gw)
	var required_keys := [
		"fps", "frame_ms", "process_ms", "physics_ms", "draw_calls", "primitives",
		"objects_in_frame", "visible_mesh_nodes", "visible_multimesh_nodes",
		"active_lights_omni_spot", "active_gpu_particles", "next_pass_materials",
		"mist_bank_has_untextured_quad", "waterfall_has_untextured_slab",
	]
	for k in required_keys:
		_assert_true(snap0.has(k), "PerfDiagnostics snapshot missing key '%s'" % k)

	# 2. White-barrier fix assertions
	_assert_false(bool(snap0.get("mist_bank_has_untextured_quad", true)), "No visible MistBank_* may have untextured QuadMesh material (white barrier block)")
	_assert_false(bool(snap0.get("waterfall_has_untextured_slab", true)), "No visible Waterfall_* may use untextured flat StandardMaterial3D slab")

	# 3. Structural batching, lighting & WebGL cap assertions
	var unbatched_pines := _count_unbatched_pines(gw)
	_assert_lt(float(unbatched_pines), 150.0, "unbatched Pine_* nodes (baseline was 1409)")
	_assert_le(int(snap0.get("active_lights_omni_spot", 999)), 10, "active_lights_omni_spot (baseline was 41)")
	if OS.has_feature("web"):
		_assert_eq(int(snap0.get("next_pass_materials", -1)), 0, "next_pass_materials must be 0 on Web")

	# 4. Gameplay & asset node preservation inside instantiated world
	var rb := gw.get_node_or_null("ReplacedBuildings")
	_assert_true(rb != null, "ReplacedBuildings must exist")
	if rb:
		_assert_true(_find_name_contains(rb, "OP_74_Standing") != null, "OP_74_Standing Desk dispatch subtree must be preserved")

	var car := gw.get_node_or_null("RescueCar")
	_assert_true(car != null, "RescueCar must exist")
	if car:
		for wn in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
			_assert_true(car.get_node_or_null(wn) is VehicleWheel3D, "RescueCar missing VehicleWheel3D %s" % wn)
		_assert_true(_find_name_contains(car, "SteerPivot_") != null, "RescueCar must preserve SteerPivot_* wheel assemblies")
		_assert_true(_find_name_contains(car, "SpinPivot_") != null, "RescueCar must preserve SpinPivot_* wheel assemblies")

	var heli := gw.get_node_or_null("RescueHeli")
	_assert_true(heli != null, "RescueHeli must exist")
	if heli:
		_assert_true(_find_name_contains(heli, "Searchlight") is SpotLight3D, "RescueHeli must preserve Searchlight SpotLight3D")
		_assert_true(heli.get_node_or_null("VehicleEntity") != null, "RescueHeli must preserve VehicleEntity")

	_assert_true(gw.get_node_or_null("MissionManager") != null, "MissionManager must exist")
	_assert_true(gw.get_node_or_null("HudMinimap") != null, "HudMinimap must exist")
	_assert_true(gw.get_node_or_null("ItemController") != null, "ItemController must exist")

	var hq_aud := _find_name_contains(gw, "HQAmbientAudio") as AudioStreamPlayer3D
	if hq_aud:
		_assert_false(hq_aud.stream is AudioStreamGenerator, "HQAmbientAudio must use pre-baked AudioStreamWAV instead of AudioStreamGenerator")

	# 5. Multi-zone gameplay sampling: HQ_INSIDE (spawn), HQ_OUTSIDE (F1), TOWN_GRID (F2), WATERFALL (F4)
	var player := gw.get_node_or_null("Player") as CharacterBody3D
	_assert_true(player != null, "Player must exist in game_world")

	var zones := [
		{"name": "HQ_INSIDE", "pos": Vector3(15.0, 29.0, -64.2), "draw_budget": 220.0},
		{"name": "HQ_OUTSIDE", "pos": Vector3(15.0, 31.5, -24.0), "draw_budget": 500.0},
		{"name": "TOWN_GRID", "pos": Vector3(160.0, 13.5, 421.0), "draw_budget": 400.0},
		{"name": "WATERFALL_F4", "pos": Vector3(-445.0, 32.0, -155.0), "draw_budget": 450.0},
	]
	var is_windowed := (DisplayServer.get_name() != "headless")
	for z in zones:
		if player:
			player.velocity = Vector3.ZERO
			player.global_position = z["pos"]
		await _step_frames(15)
		var zsnap: Dictionary = await _sample_avg_metrics(perf_diag, gw, 25)
		_assert_false(bool(zsnap.get("mist_bank_has_untextured_quad", true)), "%s mist_bank_has_untextured_quad" % z["name"])
		_assert_false(bool(zsnap.get("waterfall_has_untextured_slab", true)), "%s waterfall_has_untextured_slab" % z["name"])
		_assert_le(int(zsnap.get("active_lights_omni_spot", 999)), 10, "%s active_lights_omni_spot" % z["name"])
		print("  [%s] avg_draws=%.1f max_draws=%d prims=%d avg_proc=%.2fms avg_frame=%.2fms lights=%d pines_unbatched=%d" % [
			z["name"],
			float(zsnap.get("avg_draw_calls", 0.0)),
			int(zsnap.get("max_draw_calls", 0)),
			int(zsnap.get("primitives", 0)),
			float(zsnap.get("avg_process_ms", 0.0)),
			float(zsnap.get("avg_frame_ms", 0.0)),
			int(zsnap.get("active_lights_omni_spot", -1)),
			unbatched_pines,
		])
		if is_windowed:
			_assert_lt(float(zsnap.get("avg_draw_calls", 9999.0)), float(z["draw_budget"]), "%s avg draw calls" % z["name"])
			_assert_le(float(zsnap.get("avg_process_ms", 999.0)), 9.0, "%s avg TIME_PROCESS ms (baseline was 10.3-17.7ms)" % z["name"])

	await _cleanup_node(gw)
