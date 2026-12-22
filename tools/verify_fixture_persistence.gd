extends Node

const TEST_FIXTURE_ID := "2027:K1:R01:SUWON_BLUEWINGS:DAEJEON_HANA"

func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	var run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if run_id.is_empty():
		_fail("isolated_run_id_missing")
		return
	if not TestDatabase.loaded or not SeasonSchedule.loaded or not PlayerCareerStats.loaded:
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
	if fixture.is_empty():
		_fail("fixture_not_found: " + TEST_FIXTURE_ID)
		return
	if str(fixture.get("status", "")) != "scheduled":
		_fail("fixture_not_fresh status=" + str(fixture.get("status", "")))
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

	var player_rows: Array = []
	for index in range(22):
		var native_id := career_native_id if index == 0 else 987654320 + index
		var team_id := 1 if index < 11 else 2
		player_rows.append({
			"native_id": native_id,
			"team_id": team_id,
			"appeared": true,
			"minutes_played": 90,
			"goals": 1 if index == 0 else 0,
			"assists": 0,
			"own_goals": 0,
			"yellow_cards": 0,
			"red_cards": 0,
			"shots_total": 2 if index == 0 else 0,
			"shots_on_target": 1 if index == 0 else 0,
			"passes_attempted": 20,
			"passes_completed": 17,
			"tackles": 1,
			"interceptions": 1,
			"saves": 0,
			"fouls": 0,
			"key_passes": 1 if index == 0 else 0,
			"progressive_passes": 2,
			"successful_dribbles": 1,
			"attempted_dribbles": 1,
			"xg": 0.35 if index == 0 else 0.0,
			"match_rating": 7.5 if index == 0 else 6.0
		})

	var synthetic_match_data := {
		"status": "MATCH_DATA_OK",
		"home_score": 1,
		"away_score": 0,
		"duration_ms": 5400000,
		"player_match_stats": player_rows,
		"substitutions": []
	}
	var commit_result: Dictionary = FixtureMatchRunner.commit_fixture_result(
		TEST_FIXTURE_ID, synthetic_match_data
	)
	if not bool(commit_result.get("success", false)):
		_fail("fixture_commit_failed: " + str(commit_result.get("error", "unknown")))
		return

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
	print("[FixturePersistence] [50%] IN_MEMORY_COMMIT_OK players=22 career_matches=1")

	var stats_reload := Node.new()
	stats_reload.set_script(load("res://scripts/systems/player_career_stats.gd"))
	stats_reload.set("save_path", PlayerCareerStats.save_path)
	var stats_reload_ok: bool = stats_reload.call("load_stats")
	var reloaded_record: Dictionary = stats_reload.call("get_match_record", TEST_FIXTURE_ID)
	var reloaded_career: Dictionary = stats_reload.call(
		"get_player_season_stats", career_native_id, 2027
	)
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

	var duplicate_commit: Dictionary = FixtureMatchRunner.commit_fixture_result(
		TEST_FIXTURE_ID, synthetic_match_data
	)
	if not bool(duplicate_commit.get("success", false)) or not bool(duplicate_commit.get("recovered", false)):
		_fail("duplicate_commit_recovery_failed")
		return
	if PlayerCareerStats.matches.size() != 1:
		_fail("duplicate_commit_created_extra_record")
		return
	print("[FixturePersistence] [90%] IDEMPOTENT_RECOVERY_OK duplicate_record_prevented=true")
	print("[FixturePersistence] [100%] FIXTURE_PERSISTENCE_VERIFY_COMPLETE fixture_id=", TEST_FIXTURE_ID)
	get_tree().quit(0)


func _fail(reason: String) -> void:
	push_error("[FixturePersistence] FAILED reason=" + reason)
	get_tree().quit(1)
