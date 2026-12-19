extends SceneTree

const TEST_SUITE_SCRIPT := preload("res://tests/test_fps_player.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# Let the SceneTree complete initial setup before stepping tests.
	await process_frame
	await physics_frame

	var suite = TEST_SUITE_SCRIPT.new()
	var results: Dictionary = await suite.run_all(self)
	suite = null

	# Allow queued frees and rendering/physics RIDs to flush cleanly before quit.
	for _i in range(4):
		await process_frame

	var passed: int = results.get("passed", 0)
	var failed: int = results.get("failed", 0)
	var total: int = passed + failed

	print("========================================")
	print("TEST SUMMARY: %d/%d passed, %d failed" % [passed, total, failed])
	print("========================================")

	quit(0 if failed == 0 else 1)
