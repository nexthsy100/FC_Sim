extends Node

const EXTENSION_PATH := "res://fc_sim_native.gdextension"


func _ready() -> void:
	call_deferred("_verify")


func _verify() -> void:
	await get_tree().process_frame
	var failures: Array[String] = []
	_check_autoload("TestDatabase", TestDatabase.loaded, failures)
	_check_autoload("PlayerCareerState", PlayerCareerState.loaded, failures)
	_check_autoload("PlayerCareerStats", PlayerCareerStats.loaded, failures)
	_check_autoload("SeasonSchedule", SeasonSchedule.loaded, failures)
	if not ClassDB.class_exists("OpenFootballRuntime"):
		var load_result := GDExtensionManager.load_extension(EXTENSION_PATH)
		print("[FixtureBridgeTest] extension_load_result=", load_result)
	if not ClassDB.class_exists("OpenFootballRuntime"):
		failures.append("OpenFootballRuntime class is not registered")
	else:
		var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
		if runtime == null:
			failures.append("OpenFootballRuntime instantiation failed")
		else:
			if not runtime.has_method("simulate_fixture_match_data"):
				failures.append("simulate_fixture_match_data method missing")
			if not runtime.has_method("integration_status"):
				failures.append("integration_status method missing")
			if not FixtureMatchRunner.configure(runtime):
				failures.append("FixtureMatchRunner.configure failed")
			else:
				if not FixtureMatchRunner.has_method("play_matchday"):
					failures.append("FixtureMatchRunner.play_matchday method missing")
				else:
					print("[FixtureBridgeTest] RUNNER_CONFIGURED_OK matchday_api=true")
	if not failures.is_empty():
		for failure in failures:
			push_error("[FixtureBridgeTest] " + failure)
		print("[FixtureBridgeTest] FIXTURE_MATCH_BRIDGE_FAILED count=", failures.size())
		get_tree().quit(1)
		return
	print("[FixtureBridgeTest] FIXTURE_MATCH_BRIDGE_OK autoloads=4 native_api=true runner_configured=true matchday_api=true match_executed=false")
	get_tree().quit(0)


func _check_autoload(label: String, is_loaded: bool, failures: Array[String]) -> void:
	print("[FixtureBridgeTest] ", label, "_LOADED=", is_loaded)
	if not is_loaded:
		failures.append(label + " is not loaded")
