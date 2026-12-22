extends Node

class FakeNativeRuntime:
	extends RefCounted

	var calls := 0
	var received_fixture_id := ""
	var received_date := ""
	var received_home_id := ""
	var received_away_id := ""
	var received_state_payload: Variant = null

	func preview_fixture_lineup(_date: String, _home: String, _away: String, _states: String) -> String:
		return "{}"

	func simulate_fixture_match_data(fixture_id: String, match_date: String, home_id: String, away_id: String, states_json: String) -> String:
		calls += 1
		received_fixture_id = fixture_id
		received_date = match_date
		received_home_id = home_id
		received_away_id = away_id
		received_state_payload = JSON.parse_string(states_json)
		var player_rows: Array = []
		var career_data: Variant = received_state_payload.get("__career_player", {}) if received_state_payload is Dictionary else {}
		var career_id := int(career_data.get("native_id", 0)) if career_data is Dictionary else 0
		for index in range(22):
			var native_id := career_id if index == 0 else 987654320 + index
			player_rows.append({
				"native_id": native_id,
				"team_id": 1 if index < 11 else 2,
				"appeared": true, "minutes_played": 90,
				"goals": 1 if index == 0 else 0, "assists": 0,
				"own_goals": 0, "yellow_cards": 0, "red_cards": 0,
				"shots_total": 2 if index == 0 else 0,
				"shots_on_target": 1 if index == 0 else 0,
				"passes_attempted": 20, "passes_completed": 17,
				"tackles": 1, "interceptions": 1, "saves": 0, "fouls": 0,
				"key_passes": 1 if index == 0 else 0,
				"progressive_passes": 2, "successful_dribbles": 1,
				"attempted_dribbles": 1, "xg": 0.35 if index == 0 else 0.0,
				"match_rating": 7.5 if index == 0 else 6.0
			})
		return JSON.stringify({
			"status": "MATCH_DATA_OK", "home_score": 1, "away_score": 0,
			"duration_ms": 5400000, "player_match_stats": player_rows,
			"substitutions": []
		})

	func begin_live_fixture(_date: String, _home: String, _away: String, _states: String) -> String:
		return "{}"
	func advance_live_fixture(_session_id: int, _tick_budget: int) -> String:
		return "{}"
	func get_live_fixture_snapshot(_session_id: int) -> String:
		return "{}"
	func cancel_live_fixture(_session_id: int) -> String:
		return "{}"
	func finish_live_fixture(_session_id: int) -> String:
		return "{}"


const TEST_FIXTURE_ID := "2027:K1:R01:SUWON_BLUEWINGS:DAEJEON_HANA"


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	var run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if run_id.is_empty():
		_fail("isolated_run_id_missing")
		return
	if not TestDatabase.loaded or not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		_fail("required_autoload_not_ready")
		return
	if not CareerProfile.has_profile():
		_fail("career_profile_required")
		return
	if not PlayerCareerStats.save_path.contains(run_id) or not SeasonSchedule.save_path.contains(run_id):
		_fail("persistence_paths_not_isolated stats=%s schedule=%s" % [
			PlayerCareerStats.save_path, SeasonSchedule.save_path
		])
		return

	var fixture := SeasonSchedule.get_fixture(TEST_FIXTURE_ID)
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
	print("[FixturePersistence] [10%] ISOLATED_PATHS_OK run_id=", run_id)
	print("[FixturePersistence] [20%] FIXTURE_CONTEXT_OK fixture_id=", TEST_FIXTURE_ID,
		" career_native_id=", career_native_id)

	var fake_runtime := FakeNativeRuntime.new()
	if not FixtureMatchRunner.configure(fake_runtime):
		_fail("fixture_runner_configuration_failed")
		return
	if not FixtureMatchRunner.play_fixture(TEST_FIXTURE_ID):
		_fail("production_play_fixture_path_failed")
		return
	if fake_runtime.calls != 1:
		_fail("native_single_fixture_api_call_count_mismatch: " + str(fake_runtime.calls))
		return
	if fake_runtime.received_fixture_id != TEST_FIXTURE_ID:
		_fail("native_fixture_id_mismatch")
		return
	if fake_runtime.received_home_id != str(fixture.get("home_club_id", "")) or fake_runtime.received_away_id != str(fixture.get("away_club_id", "")):
		_fail("native_fixture_club_arguments_mismatch")
		return
	if not fake_runtime.received_state_payload is Dictionary or not fake_runtime.received_state_payload.has("__career_player"):
		_fail("native_player_state_payload_missing_career_player")
		return
	print("[FixturePersistence] [35%] PRODUCTION_RUNNER_PATH_OK api=simulate_fixture_match_data calls=1 career_player_payload=true")

	var stored_record := PlayerCareerStats.get_match_record(TEST_FIXTURE_ID)
	var stored_fixture := SeasonSchedule.get_fixture(TEST_FIXTURE_ID)
	if stored_record.is_empty() or str(stored_fixture.get("status", "")) != "completed":
		_fail("in_memory_commit_incomplete")
		return
	if stored_record.get("players", []).size() != 22:
		_fail("stored_player_rows_mismatch")
		return
	var career_stats := PlayerCareerStats.get_player_season_stats(career_native_id, 2027)
	if int(career_stats.get("matches_played", 0)) != 1 or int(career_stats.get("goals", 0)) != 1:
		_fail("career_aggregation_mismatch: " + str(career_stats))
		return
	print("[FixturePersistence] [50%] IN_MEMORY_COMMIT_OK players=22 career_matches=1 source=FixtureMatchRunner.play_fixture")

	var stats_reload := Node.new()
	stats_reload.set_script(load("res://scripts/systems/player_career_stats.gd"))
	stats_reload.set("save_path", PlayerCareerStats.save_path)
	var stats_reload_ok: bool = stats_reload.call("load_stats")
	var reloaded_record: Dictionary = stats_reload.call("get_match_record", TEST_FIXTURE_ID)
	var reloaded_career: Dictionary = stats_reload.call("get_player_season_stats", career_native_id, 2027)
	if not stats_reload_ok or reloaded_record.is_empty():
		_fail("player_stats_save_reload_failed")
		stats_reload.free()
		return
	if int(reloaded_career.get("matches_played", 0)) != 1 or int(reloaded_career.get("goals", 0)) != 1:
		_fail("reloaded_career_aggregation_mismatch")
		stats_reload.free()
		return
	stats_reload.free()

	var schedule_reload := Node.new()
	schedule_reload.set_script(load("res://scripts/systems/season_schedule.gd"))
	schedule_reload.set("save_path", SeasonSchedule.save_path)
	var schedule_reload_ok: bool = schedule_reload.call("load_schedule")
	var reloaded_fixture: Dictionary = schedule_reload.call("get_fixture", TEST_FIXTURE_ID)
	if not schedule_reload_ok or str(reloaded_fixture.get("status", "")) != "completed":
		_fail("schedule_save_reload_failed")
		schedule_reload.free()
		return
	schedule_reload.free()
	print("[FixturePersistence] [75%] SAVE_RELOAD_OK player_stats=true schedule=true")

	if not FixtureMatchRunner.play_fixture(TEST_FIXTURE_ID):
		_fail("duplicate_play_fixture_recovery_failed")
		return
	if fake_runtime.calls != 1:
		_fail("duplicate_play_fixture_reinvoked_native: " + str(fake_runtime.calls))
		return
	if PlayerCareerStats.matches.size() != 1:
		_fail("duplicate_commit_created_extra_record")
		return
	print("[FixturePersistence] [90%] IDEMPOTENT_RECOVERY_OK duplicate_record_prevented=true native_calls=1")
	print("[FixturePersistence] [100%] FIXTURE_PERSISTENCE_VERIFY_COMPLETE fixture_id=", TEST_FIXTURE_ID)
	get_tree().quit(0)


func _fail(reason: String) -> void:
	push_error("[FixturePersistence] FAILED reason=" + reason)
	get_tree().quit(1)
