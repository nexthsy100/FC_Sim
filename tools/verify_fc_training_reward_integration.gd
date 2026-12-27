extends SceneTree
## Isolated integration test for training reward persistence and rollback.
## All writes are redirected to a disposable user:// test directory.
## No real career save, profile, source attributes, or match simulation is modified.

const TEST_DIR := "user://fc_training_reward_integration_test"
const TRAINING_FILE := TEST_DIR + "/training.json"
const PLAYER_STATE_FILE := TEST_DIR + "/player_state.json"
const GROWTH_FILE := TEST_DIR + "/growth.json"
const BLOCKED_GROWTH_FILE := TEST_DIR + "/missing_parent/growth.json"

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[TRAINING_REWARD_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[TRAINING_REWARD_CHECK_FAILED] " + label)

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed

func _remove_test_files() -> void:
	for path in [TRAINING_FILE, PLAYER_STATE_FILE, GROWTH_FILE]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var test_dir_abs := ProjectSettings.globalize_path(TEST_DIR)
	if DirAccess.dir_exists_absolute(test_dir_abs):
		DirAccess.remove_absolute(test_dir_abs)

func _run() -> void:
	var game_state: Variant = root.get_node_or_null("GameState")
	var career_profile: Variant = root.get_node_or_null("CareerProfile")
	var career_state: Variant = root.get_node_or_null("PlayerCareerState")
	var growth: Variant = root.get_node_or_null("PlayerCareerGrowth")
	var season_schedule: Variant = root.get_node_or_null("SeasonSchedule")
	_check(game_state != null and career_profile != null and career_state != null
		and growth != null and season_schedule != null, "AUTOLOADS_AVAILABLE")
	if not failures.is_empty():
		_finish()
		return
	if not career_profile.has_profile() or not game_state.loaded or not career_state.loaded 			or not growth.loaded or not season_schedule.loaded:
		_check(false, "CAREER_SERVICES_READY")
		_finish()
		return

	var profile: Dictionary = career_profile.get_profile()
	var native_id := int(profile.get("native_id", 0))
	_check(native_id > 0, "CAREER_NATIVE_ID_VALID")
	if native_id <= 0:
		_finish()
		return

	var original_training_path: String = game_state.save_path
	var original_state_path: String = career_state.save_path
	var original_growth_path: String = growth.save_path
	var original_training_data: Dictionary = game_state._data.duplicate(true)
	var original_player_states: Dictionary = career_state.player_states.duplicate(true)
	var original_growth_players: Dictionary = growth.players.duplicate(true)
	var original_training_error: String = game_state.load_error
	var original_state_error: String = career_state.load_error
	var original_growth_error: String = growth.load_error
	var original_attributes: Dictionary = profile.get("source_attributes", {}).duplicate(true)

	_remove_test_files()
	var absolute_test_dir := ProjectSettings.globalize_path(TEST_DIR)
	var mkdir_error := DirAccess.make_dir_recursive_absolute(absolute_test_dir)
	_check(mkdir_error == OK or DirAccess.dir_exists_absolute(absolute_test_dir),
		"ISOLATED_TEST_DIRECTORY_CREATED")
	if mkdir_error != OK and not DirAccess.dir_exists_absolute(absolute_test_dir):
		_finish()
		return

	game_state.save_path = TRAINING_FILE
	career_state.save_path = PLAYER_STATE_FILE
	growth.save_path = GROWTH_FILE
	game_state.load_error = ""
	career_state.load_error = ""
	growth.load_error = ""

	# Weekly reset contract: Monday through Sunday, exactly three sessions;
	# the following Monday starts a fresh allowance without deleting history.
	game_state._data = {
		"schema_version": game_state.SCHEMA_VERSION,
		"native_id": native_id,
		"training_points": 100,
		"current_date": "2026-01-11",
		"history": [
			{"date": "2026-01-04", "training": "골 결정력"},
			{"date": "2026-01-05", "training": "프리킥"},
			{"date": "2026-01-07", "training": "드리블"},
			{"date": "2026-01-11", "training": "크로스"}
		]
	}
	var sunday_cycle: Dictionary = game_state.get_training_cycle_status()
	_check(str(sunday_cycle.get("window_start", "")) == "2026-01-05"
		and str(sunday_cycle.get("window_end", "")) == "2026-01-11"
		and str(sunday_cycle.get("next_reset_date", "")) == "2026-01-12",
		"WEEKLY_WINDOW_IS_MONDAY_THROUGH_SUNDAY_AND_NEXT_RESET_IS_MONDAY")
	_check(int(sunday_cycle.get("sessions", -1)) == 3
		and int(sunday_cycle.get("remaining", -1)) == 0,
		"WEEKLY_THREE_SESSION_LIMIT_COUNTS_CURRENT_WEEK_ONLY")
	game_state._data["current_date"] = "2026-01-12"
	var monday_cycle: Dictionary = game_state.get_training_cycle_status()
	_check(str(monday_cycle.get("window_start", "")) == "2026-01-12"
		and str(monday_cycle.get("window_end", "")) == "2026-01-18"
		and str(monday_cycle.get("next_reset_date", "")) == "2026-01-19",
		"WEEKLY_RESET_STARTS_ON_NEXT_MONDAY")
	_check(int(monday_cycle.get("sessions", -1)) == 0
		and int(monday_cycle.get("remaining", -1)) == 3,
		"WEEKLY_ALLOWANCE_RESETS_TO_THREE_ON_MONDAY")

	# Success path: all three services write only to the disposable test directory.
	game_state._data = {
		"schema_version": game_state.SCHEMA_VERSION,
		"native_id": native_id,
		"training_points": 20,
		"current_date": "2026-01-01",
		"history": []
	}
	career_state.player_states = original_player_states.duplicate(true)
	var success_state: Dictionary = career_state.get_player_state_by_native_id(native_id)
	success_state["fitness"] = 9000
	success_state["condition"] = 9000
	success_state["of_player_attributes"] = {}
	success_state["of_player_skills"] = {}
	success_state["of_player_training"] = {}
	success_state["of_player_load"] = {}
	success_state["of_player_development"] = {}
	career_state.player_states[str(native_id)] = success_state
	growth.players = original_growth_players.duplicate(true)
	var success_growth_before: Dictionary = growth.get_growth_state(native_id)
	_check(career_state.save_state(), "SUCCESS_BASELINE_PLAYER_STATE_SAVED")
	_check(growth.save_growth(), "SUCCESS_BASELINE_GROWTH_SAVED")

	var success_reward: Dictionary = game_state.complete_training_reward(
		40, "finishing", 12, "composure", 6, 5,
		{"training": "골 결정력", "category": "공격", "grade": "A", "score": 80}
	)
	_check(bool(success_reward.get("success", false)),
		"SUCCESS_REWARD_COMMITTED: " + str(success_reward.get("reason", "")))
	_check(game_state.get_training_points() == 15, "SUCCESS_TRAINING_POINTS_20_TO_15")
	var trained_player_state: Dictionary = career_state.get_player_state_by_native_id(native_id)
	var trained_fitness := int(trained_player_state.get("fitness", 0))
	_check(trained_fitness >= 0 and trained_fitness < 9000,
		"SUCCESS_OFFICIAL_SESSION_UPDATES_FITNESS_FROM_9000")
	_check(trained_player_state.get("of_player_skills", {}) is Dictionary
		and not trained_player_state.get("of_player_skills", {}).is_empty(),
		"SUCCESS_ACTUAL_OPEN_FOOTBALL_SKILLS_PERSISTED")
	_check(trained_player_state.get("of_player_development", {}) is Dictionary
		and not trained_player_state.get("of_player_development", {}).is_empty(),
		"SUCCESS_OFFICIAL_DEVELOPMENT_BLUEPRINT_PERSISTED")
	_check(int(trained_player_state.get("of_player_training", {}).get("sessions_completed", 0)) == 1,
		"SUCCESS_OFFICIAL_TRAINING_SESSION_COUNT_PERSISTED")
	_check(game_state.get_current_date() == "2026-01-02", "SUCCESS_CAREER_DATE_ADVANCED_ONE_DAY")
	var success_history: Array = game_state._data.get("history", [])
	_check(success_history.size() == 1
		and str(success_history[0].get("date", "")) == "2026-01-01",
		"SUCCESS_SESSION_HISTORY_STORES_ORIGINAL_SESSION_DATE")
	_check(growth.get_growth_state(native_id).get("training_sessions", 0)
		== int(success_growth_before.get("training_sessions", 0)) + 1,
		"SUCCESS_GROWTH_SESSION_COUNT_INCREMENTED")
	var growth_after_success: Dictionary = growth.get_growth_state(native_id).get("attribute_xp", {})
	var growth_before_success: Dictionary = success_growth_before.get("attribute_xp", {})
	var growth_xp_delta := 0
	for attribute_key in growth_after_success:
		growth_xp_delta += int(growth_after_success[attribute_key]) - int(growth_before_success.get(attribute_key, 0))
	_check(growth_xp_delta == 18, "SUCCESS_WEIGHTED_TRAINING_XP_TOTAL_PRESERVED")
	_check(growth.get_attribute_xp(native_id, "finishing")
		== int(growth_before_success.get("finishing", 0)) + 3,
		"SUCCESS_PRIMARY_ATTRIBUTE_RECEIVES_WEIGHTED_SHARE")
	_check(growth.get_attribute_xp(native_id, "composure")
		== int(growth_before_success.get("composure", 0)) + 1,
		"SUCCESS_SECONDARY_ATTRIBUTE_RECEIVES_WEIGHTED_SHARE")
	_check(growth.get_attribute_xp(native_id, "penalty_taking")
		== int(growth_before_success.get("penalty_taking", 0)) + 3,
		"SUCCESS_RELATED_ATTRIBUTE_ALSO_RECEIVES_GROWTH")

	var saved_training: Variant = _read_json(TRAINING_FILE)
	var saved_player_state: Variant = _read_json(PLAYER_STATE_FILE)
	var saved_growth: Variant = _read_json(GROWTH_FILE)
	_check(saved_training is Dictionary
		and int(saved_training.get("training_points", -1)) == 15
		and str(saved_training.get("current_date", "")) == "2026-01-02"
		and saved_training.get("history", []).size() == 1,
		"SUCCESS_TRAINING_FILE_PERSISTED")
	_check(saved_player_state is Dictionary
		and int(saved_player_state.get("players", {}).get(str(native_id), {}).get("fitness", -1)) == trained_fitness,
		"SUCCESS_PLAYER_STATE_FILE_PERSISTED_WITH_OFFICIAL_FITNESS")
	_check(saved_growth is Dictionary
		and int(saved_growth.get("players", {}).get(str(native_id), {}).get("training_sessions", -1))
			== int(success_growth_before.get("training_sessions", 0)) + 1,
		"SUCCESS_GROWTH_FILE_PERSISTED")

	# Failure path: make only the growth destination unwritable. Training and player
	# state writes still succeed, then the reward coordinator must roll both back.
	var rollback_data := {
		"schema_version": game_state.SCHEMA_VERSION,
		"native_id": native_id,
		"training_points": 30,
		"current_date": "2026-01-10",
		"history": []
	}
	game_state._data = rollback_data.duplicate(true)
	var rollback_state: Dictionary = career_state.get_player_state_by_native_id(native_id)
	rollback_state["fitness"] = 8500
	career_state.player_states[str(native_id)] = rollback_state
	growth.players = original_growth_players.duplicate(true)
	var rollback_growth_before: Dictionary = growth.get_growth_state(native_id)
	_check(game_state._save(), "ROLLBACK_BASELINE_TRAINING_FILE_SAVED")
	_check(career_state.save_state(), "ROLLBACK_BASELINE_PLAYER_STATE_SAVED")
	_check(growth.save_growth(), "ROLLBACK_BASELINE_GROWTH_SAVED")
	var expected_training_before: Dictionary = game_state._data.duplicate(true)
	var expected_state_before: Dictionary = career_state.get_player_state_by_native_id(native_id)
	var expected_growth_before: Dictionary = growth.get_growth_state(native_id)
	growth.save_path = BLOCKED_GROWTH_FILE

	var failed_reward: Dictionary = game_state.complete_training_reward(
		35, "free_kick_taking", 10, "technique", 5, 5,
		{"training": "프리킥", "category": "세트피스", "grade": "B", "score": 70}
	)
	_check(not bool(failed_reward.get("success", false)), "FORCED_GROWTH_SAVE_FAILURE_REPORTED")
	_check(game_state._data == expected_training_before,
		"ROLLBACK_TRAINING_POINTS_HISTORY_AND_DATE_RESTORED")
	_check(career_state.get_player_state_by_native_id(native_id) == expected_state_before,
		"ROLLBACK_PLAYER_FITNESS_RESTORED")
	_check(growth.get_growth_state(native_id) == expected_growth_before,
		"ROLLBACK_GROWTH_LEDGER_RESTORED_IN_MEMORY")
	var rollback_saved_training: Variant = _read_json(TRAINING_FILE)
	var rollback_saved_player: Variant = _read_json(PLAYER_STATE_FILE)
	_check(rollback_saved_training is Dictionary
		and int(rollback_saved_training.get("training_points", -1)) == 30
		and str(rollback_saved_training.get("current_date", "")) == "2026-01-10"
		and rollback_saved_training.get("history", []).is_empty(),
		"ROLLBACK_TRAINING_FILE_RESTORED")
	_check(rollback_saved_player is Dictionary
		and int(rollback_saved_player.get("players", {}).get(str(native_id), {}).get("fitness", -1)) == 8500,
		"ROLLBACK_PLAYER_STATE_FILE_RESTORED")
	var rollback_saved_growth: Variant = _read_json(GROWTH_FILE)
	_check(rollback_saved_growth is Dictionary
		and int(rollback_saved_growth.get("players", {}).get(str(native_id), {}).get("training_sessions", -1))
			== int(rollback_growth_before.get("training_sessions", 0)),
		"ROLLBACK_GROWTH_FILE_UNCHANGED")

	# Failure before training-state mutation: a player-state write error must not
	# leave the in-memory fitness value changed by set_player_state_by_native_id.
	growth.save_path = GROWTH_FILE
	var state_failure_data := {
		"schema_version": game_state.SCHEMA_VERSION,
		"native_id": native_id,
		"training_points": 40,
		"current_date": "2026-01-15",
		"history": []
	}
	game_state._data = state_failure_data.duplicate(true)
	var state_failure_player: Dictionary = career_state.get_player_state_by_native_id(native_id)
	state_failure_player["fitness"] = 8200
	career_state.player_states[str(native_id)] = state_failure_player
	growth.players = original_growth_players.duplicate(true)
	_check(career_state.save_state(), "STATE_FAILURE_BASELINE_SAVED")
	var expected_state_failure_data: Dictionary = game_state._data.duplicate(true)
	var expected_state_failure_player: Dictionary = career_state.get_player_state_by_native_id(native_id)
	var expected_state_failure_growth: Dictionary = growth.get_growth_state(native_id)
	career_state.save_path = BLOCKED_GROWTH_FILE
	var state_failed_reward: Dictionary = game_state.complete_training_reward(
		25, "dribbling", 8, "first_touch", 4, 5,
		{"training": "드리블", "category": "기술", "grade": "C", "score": 60}
	)
	_check(not bool(state_failed_reward.get("success", false)),
		"PLAYER_STATE_SAVE_FAILURE_REPORTED")
	_check(career_state.get_player_state_by_native_id(native_id) == expected_state_failure_player,
		"PLAYER_STATE_SAVE_FAILURE_ROLLS_BACK_MEMORY")
	_check(game_state._data == expected_state_failure_data,
		"PLAYER_STATE_SAVE_FAILURE_LEAVES_TRAINING_DATA_UNCHANGED")
	_check(growth.get_growth_state(native_id) == expected_state_failure_growth,
		"PLAYER_STATE_SAVE_FAILURE_LEAVES_GROWTH_UNCHANGED")
	career_state.save_path = PLAYER_STATE_FILE

	_check(career_profile.get_profile().get("source_attributes", {}) == original_attributes,
		"FROZEN_SOURCE_ATTRIBUTES_UNCHANGED")

	# Restore live autoload memory and default destinations before removing test data.
	game_state._data = original_training_data
	career_state.player_states = original_player_states
	growth.players = original_growth_players
	game_state.save_path = original_training_path
	career_state.save_path = original_state_path
	growth.save_path = original_growth_path
	game_state.load_error = original_training_error
	career_state.load_error = original_state_error
	growth.load_error = original_growth_error
	_remove_test_files()
	_check(not FileAccess.file_exists(TRAINING_FILE)
		and not FileAccess.file_exists(PLAYER_STATE_FILE)
		and not FileAccess.file_exists(GROWTH_FILE),
		"ISOLATED_TEST_FILES_REMOVED")
	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[FC_TRAINING_REWARD_INTEGRATION_VERIFY_OK] success_path=true rollback_path=true official_training=true actual_skills_persisted=true real_saves_touched=false source_attributes_changed=false match_simulation=false")
		quit(0)
	else:
		print("[FC_TRAINING_REWARD_INTEGRATION_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
