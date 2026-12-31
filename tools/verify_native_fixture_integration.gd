extends Node

const TEST_FIXTURE_ID := "2027:K1:R01:SUWON_BLUEWINGS:DAEJEON_HANA"
const EXPECTED_NATIVE_BUILD := "FC_SIM_SEASON1_NATIVE_20261230_SHOT_OUTCOME_LOG_BRIDGE_01"
const EXPECTED_PLAYER_ROWS := 36

@onready var _season_schedule: Variant = get_node_or_null("/root/SeasonSchedule")
@onready var _fixture_match_runner: Variant = get_node_or_null("/root/FixtureMatchRunner")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	var run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if _season_schedule == null or _fixture_match_runner == null:
		_fail("required_autoload_missing: SeasonSchedule or FixtureMatchRunner")
		return
	if run_id.is_empty():
		_fail("isolated_run_id_missing")
		return
	if not TestDatabase.loaded or not _season_schedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		_fail("required_autoload_not_ready")
		return
	if not CareerProfile.has_profile():
		_fail("career_profile_required")
		return
	if not PlayerCareerStats.save_path.contains(run_id) or not _season_schedule.save_path.contains(run_id):
		_fail("persistence_paths_not_isolated")
		return

	var fixture: Dictionary = _season_schedule.get_fixture(TEST_FIXTURE_ID)
	if fixture.is_empty() or str(fixture.get("status", "")) != "scheduled":
		_fail("fixture_missing_or_not_fresh")
		return
	if not PlayerCareerStats.get_match_record(TEST_FIXTURE_ID).is_empty():
		_fail("fixture_already_has_saved_record")
		return
	var career := CareerProfile.get_profile()
	var career_native_id := int(career.get("native_id", 0))
	if career_native_id <= 0 or str(career.get("club_id", "")) != str(fixture.get("home_club_id", "")):
		_fail("career_player_does_not_match_home_club")
		return
	print("[NativeFixtureIntegration] [10%] ISOLATED_CONTEXT_OK fixture=", TEST_FIXTURE_ID,
		" run_id=", run_id, " career_native_id=", career_native_id)

	var extension_path := ProjectSettings.globalize_path("res://dll/fc_sim_native.gdextension")
	if not ClassDB.class_exists("OpenFootballRuntime"):
		if not FileAccess.file_exists("res://dll/fc_sim_native.gdextension") or not FileAccess.file_exists("res://dll/fc_sim_native.dll"):
			_fail("release_extension_or_dll_missing")
			return
		var load_result := GDExtensionManager.load_extension(extension_path)
		print("[NativeFixtureIntegration] EXTENSION_LOAD_RESULT=", load_result)
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_fail("open_football_runtime_class_not_registered")
		return
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null or not runtime.has_method("get_build_identity"):
		_fail("native_runtime_instantiation_or_identity_api_failed")
		return
	var build_identity := str(runtime.call("get_build_identity"))
	if build_identity != EXPECTED_NATIVE_BUILD:
		_fail("native_build_identity_mismatch actual=" + build_identity)
		return
	if not runtime.has_method("simulate_fixture_match_data"):
		_fail("production_single_fixture_api_missing")
		return
	print("[NativeFixtureIntegration] [20%] NATIVE_RUNTIME_READY build=", build_identity,
		" api=simulate_fixture_match_data recording_expected=true")

	if not _fixture_match_runner.configure(runtime):
		_fail("fixture_runner_configuration_failed")
		return
	print("[NativeFixtureIntegration] [25%] PRODUCTION_PLAY_BEGIN fixture=", TEST_FIXTURE_ID)
	var started_ms := Time.get_ticks_msec()
	var play_ok: bool = _fixture_match_runner.play_fixture(TEST_FIXTURE_ID)
	var elapsed_ms := Time.get_ticks_msec() - started_ms
	if not play_ok:
		_fail("production_play_fixture_failed elapsed_ms=" + str(elapsed_ms))
		_fixture_match_runner.clear_runtime()
		return
	print("[NativeFixtureIntegration] [70%] PRODUCTION_PLAY_RETURN elapsed_ms=", elapsed_ms)

	var diagnostics: Dictionary = _fixture_match_runner.get_last_match_diagnostics()
	if str(diagnostics.get("fixture_id", "")) != TEST_FIXTURE_ID:
		_fail("native_result_diagnostics_missing_or_wrong_fixture")
		_fixture_match_runner.clear_runtime()
		return
	if int(diagnostics.get("metadata_players", 0)) < 22 or int(diagnostics.get("stat_players", 0)) < 22:
		_fail("native_player_rows_below_minimum diagnostics=" + str(diagnostics))
		_fixture_match_runner.clear_runtime()
		return
	if int(diagnostics.get("frame_count", 0)) <= 0 or not bool(diagnostics.get("player_states_present", false)):
		_fail("open_football_recording_payload_missing diagnostics=" + str(diagnostics))
		_fixture_match_runner.clear_runtime()
		return
	if not bool(diagnostics.get("career_metadata_found", false)) or not bool(diagnostics.get("career_stats_found", false)):
		_fail("career_player_missing_from_native_result diagnostics=" + str(diagnostics))
		_fixture_match_runner.clear_runtime()
		return
	print("[NativeFixtureIntegration] [78%] OPEN_FOOTBALL_RESULT_OK metadata_players=",
		 diagnostics.get("metadata_players"), " stat_players=", diagnostics.get("stat_players"),
		 " frames=", diagnostics.get("frame_count"), " events=", diagnostics.get("event_count"),
		 " player_states_present=true career_player_found=true")

	var stored_record := PlayerCareerStats.get_match_record(TEST_FIXTURE_ID)
	var stored_fixture: Dictionary = _season_schedule.get_fixture(TEST_FIXTURE_ID)
	if stored_record.is_empty() or str(stored_fixture.get("status", "")) != "completed":
		_fail("actual_match_result_not_committed")
		_fixture_match_runner.clear_runtime()
		return
	var stored_players: Variant = stored_record.get("players", [])
	if not stored_players is Array or stored_players.size() < 22:
		_fail("persisted_player_stats_below_minimum")
		_fixture_match_runner.clear_runtime()
		return
	var career_row_found := false
	for row in stored_players:
		if row is Dictionary and int(row.get("native_id", 0)) == career_native_id:
			career_row_found = true
			break
	if not career_row_found:
		_fail("career_player_missing_from_persisted_stats")
		_fixture_match_runner.clear_runtime()
		return
	var career_stats := PlayerCareerStats.get_player_season_stats(career_native_id, 2027)
	if int(career_stats.get("matches_played", 0)) != 1:
		_fail("career_appearance_aggregation_failed")
		_fixture_match_runner.clear_runtime()
		return
	print("[NativeFixtureIntegration] [85%] ACTUAL_RESULT_COMMITTED players=",
		 stored_players.size(), " career_matches=", career_stats.get("matches_played"),
		 " score=", stored_record.get("home_score"), "-", stored_record.get("away_score"))

	var stats_reload := Node.new()
	stats_reload.set_script(load("res://scripts/systems/player_career_stats.gd"))
	stats_reload.set("save_path", PlayerCareerStats.save_path)
	var stats_ok: bool = stats_reload.call("load_stats")
	var reloaded_record: Dictionary = stats_reload.call("get_match_record", TEST_FIXTURE_ID)
	var reloaded_career: Dictionary = stats_reload.call("get_player_season_stats", career_native_id, 2027)
	if not stats_ok or reloaded_record.is_empty() or int(reloaded_career.get("matches_played", 0)) != 1:
		_fail("actual_player_stats_reload_failed")
		stats_reload.free()
		_fixture_match_runner.clear_runtime()
		return
	stats_reload.free()

	var schedule_reload := Node.new()
	schedule_reload.set_script(load("res://scripts/systems/season_schedule.gd"))
	schedule_reload.set("save_path", _season_schedule.save_path)
	var schedule_ok: bool = schedule_reload.call("load_schedule")
	var reloaded_fixture: Dictionary = schedule_reload.call("get_fixture", TEST_FIXTURE_ID)
	if not schedule_ok or str(reloaded_fixture.get("status", "")) != "completed":
		_fail("actual_schedule_reload_failed")
		schedule_reload.free()
		_fixture_match_runner.clear_runtime()
		return
	schedule_reload.free()
	print("[NativeFixtureIntegration] [95%] SAVE_RELOAD_OK player_stats=true schedule=true")

	if not _fixture_match_runner.play_fixture(TEST_FIXTURE_ID):
		_fail("duplicate_fixture_recovery_failed")
		_fixture_match_runner.clear_runtime()
		return
	if PlayerCareerStats.matches.size() != 1:
		_fail("duplicate_fixture_created_second_record")
		_fixture_match_runner.clear_runtime()
		return
	print("[NativeFixtureIntegration] [100%] REAL_NATIVE_FIXTURE_INTEGRATION_COMPLETE fixture=",
		 TEST_FIXTURE_ID, " native_engine=OpenFootball recording_payload=true")
	_fixture_match_runner.clear_runtime()
	get_tree().quit(0)


func _fail(reason: String) -> void:
	push_error("[NativeFixtureIntegration] FAILED reason=" + reason)
	print("[NativeFixtureIntegration] FAILED reason=" + reason)
	get_tree().quit(1)
