extends SceneTree
## Exercises the official Open Football training API with isolated state.
## No live match, master DB mutation, or persistent career-save write is performed.

const TEST_DIR := "user://fc_training_official_growth_test"
const TEST_STATE_FILE := TEST_DIR + "/player_state.json"

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[OFFICIAL_TRAINING_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[OFFICIAL_TRAINING_CHECK_FAILED] " + label)

func _blank_state() -> Dictionary:
	return {
		"condition": 9000,
		"fitness": 9000,
		"is_injured": false,
		"is_banned": false,
		"of_player_attributes": {},
		"of_player_skills": {},
		"of_player_training": {},
		"of_player_load": {},
		"of_player_development": {}
	}

func _call_native(runtime: Object, profile: Dictionary, native_id: int,
		training_name: String, items: Array) -> Dictionary:
	var payload := {str(native_id): _blank_state()}
	var raw := str(runtime.call("apply_career_training",
		JSON.stringify(profile), JSON.stringify(payload), training_name,
		"2027-01-01", JSON.stringify(items)))
	var parsed: Variant = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}

func _deep_save_equal(expected: Variant, actual: Variant) -> bool:
	if expected is Dictionary and actual is Dictionary:
		if expected.size() != actual.size():
			return false
		for key in expected:
			if not actual.has(key) or not _deep_save_equal(expected[key], actual[key]):
				return false
		return true
	if expected is Array and actual is Array:
		if expected.size() != actual.size():
			return false
		for index in range(expected.size()):
			if not _deep_save_equal(expected[index], actual[index]):
				return false
		return true
	if (expected is int or expected is float) and (actual is int or actual is float):
		return is_equal_approx(float(expected), float(actual))
	return expected == actual


func _sum_positive_delta(result: Dictionary, group_name: String, keys: Array) -> float:
	var before: Dictionary = result.get("skills_before", {}).get(group_name, {})
	var after: Dictionary = result.get("skills_after", {}).get(group_name, {})
	var total := 0.0
	for key in keys:
		if before.has(key) and after.has(key):
			total += maxf(0.0, float(after[key]) - float(before[key]))
	return total

func _make_cap_attributes(source: Dictionary) -> Dictionary:
	var result := source.duplicate(true)
	for group_name in ["technical", "mental", "physical"]:
		var group: Dictionary = result.get(group_name, {})
		for key in group:
			group[key] = 99
	result["technical"] = result.get("technical", {})
	result["mental"] = result.get("mental", {})
	result["physical"] = result.get("physical", {})
	var goalkeeper: Dictionary = result.get("goalkeeping", {})
	for key in goalkeeper:
		goalkeeper[key] = 99
	result["goalkeeping"] = goalkeeper
	return result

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
	if FileAccess.file_exists(TEST_STATE_FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_STATE_FILE))
	var absolute_dir := ProjectSettings.globalize_path(TEST_DIR)
	if DirAccess.dir_exists_absolute(absolute_dir):
		DirAccess.remove_absolute(absolute_dir)

func _run() -> void:
	var profile_service: Variant = root.get_node_or_null("CareerProfile")
	var career_state: Variant = root.get_node_or_null("PlayerCareerState")
	var game_state: Variant = root.get_node_or_null("GameState")
	_check(profile_service != null and career_state != null and game_state != null,
		"AUTOLOADS_AVAILABLE")
	if not failures.is_empty():
		_finish()
		return
	if not profile_service.has_profile() or not career_state.loaded:
		_check(false, "CAREER_PROFILE_AND_STATE_READY")
		_finish()
		return
	var profile: Dictionary = profile_service.get_profile()
	var native_id := int(profile.get("native_id", 0))
	_check(native_id > 0 and profile.get("source_attributes", {}) is Dictionary,
		"CAREER_ID_AND_FROZEN_SOURCE_ATTRIBUTES_VALID")
	if native_id <= 0:
		_finish()
		return

	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	_check(runtime != null and runtime.has_method("apply_career_training"),
		"OFFICIAL_OPEN_FOOTBALL_TRAINING_API_AVAILABLE")
	if runtime == null or not runtime.has_method("apply_career_training"):
		if is_instance_valid(runtime):
			runtime = null
		_finish()
		return

	var young_profile := profile.duplicate(true)
	young_profile["age"] = 18
	young_profile["position"] = "FW"
	young_profile["fm_ca"] = 30
	young_profile["fm_pa"] = 99
	young_profile["is_career_player"] = true
	var old_profile := young_profile.duplicate(true)
	old_profile["age"] = 34
	var training_items: Array = [
		{"key": "pace", "xp": 300},
		{"key": "acceleration", "xp": 300},
		{"key": "agility", "xp": 300}
	]
	var training_name := "스피드"
	var young_result := _call_native(runtime, young_profile, native_id, training_name, training_items)
	var old_result := _call_native(runtime, old_profile, native_id, training_name, training_items)
	_check(str(young_result.get("status", "")) == "CAREER_TRAINING_OK",
		"YOUNG_PLAYER_OFFICIAL_TRAINING_APPLIED: " + str(young_result.get("error", "")))
	_check(str(old_result.get("status", "")) == "CAREER_TRAINING_OK",
		"OLDER_PLAYER_OFFICIAL_TRAINING_APPLIED: " + str(old_result.get("error", "")))
	if str(young_result.get("status", "")) != "CAREER_TRAINING_OK" or str(old_result.get("status", "")) != "CAREER_TRAINING_OK":
		runtime = null
		_finish()
		return

	var all_drills_passed := true
	var is_keeper := str(profile.get("position", "FW")).to_upper() == "GK"
	var drill_profile := young_profile.duplicate(true)
	drill_profile["position"] = "GK" if is_keeper else "FW"
	for drill_name in game_state.PLAYABLE_TRAINING:
		var drill_items: Array[Dictionary] = game_state._build_weighted_training_growth(
			str(drill_name), 100, is_keeper)
		var drill_result := _call_native(runtime, drill_profile, native_id, str(drill_name), drill_items)
		var drill_ok := str(drill_result.get("status", "")) == "CAREER_TRAINING_OK"
		all_drills_passed = all_drills_passed and drill_ok
		_check(drill_ok, "OFFICIAL_TRAINING_DRILL_" + str(drill_name))
	_check(all_drills_passed, "ALL_SEVEN_FC_SIM_DRILLS_CALL_OFFICIAL_TRAINING")

	var expected_young_age := 18
	var expected_old_age := 34
	_check(int(young_result.get("age_at_training", -1)) == expected_young_age,
		"OPEN_FOOTBALL_RECEIVES_YOUNG_AGE")
	_check(int(old_result.get("age_at_training", -1)) == expected_old_age,
		"OPEN_FOOTBALL_RECEIVES_OLDER_AGE")
	_check(int(young_result.get("potential_ability", 0)) > int(young_result.get("current_ability", 0)),
		"CURRENT_AND_POTENTIAL_ABILITY_PASSED_TO_ENGINE")
	var young_delta := _sum_positive_delta(young_result, "physical", ["pace", "acceleration", "agility"])
	var old_delta := _sum_positive_delta(old_result, "physical", ["pace", "acceleration", "agility"])
	_check(young_delta > 0.0, "ACTUAL_OPEN_FOOTBALL_SKILL_VALUES_INCREASE")
	_check(absf(float(young_result.get("maturation_age", 0.0))
		- float(old_result.get("maturation_age", 0.0))) > 0.1,
		"AGE_CHANGES_OPEN_FOOTBALL_MATURATION_CURVE young_delta=%.6f old_delta=%.6f" % [young_delta, old_delta])
	var actual_gains: Array[Dictionary] = game_state._build_actual_training_gains(
		young_result.get("skills_before", {}), young_result.get("skills_after", {}), training_items)
	_check(not actual_gains.is_empty(), "TRAINING_RESULT_EXPOSES_REAL_ATTRIBUTE_GAINS")

	var cap_profile := young_profile.duplicate(true)
	cap_profile["fm_ca"] = 1
	cap_profile["fm_pa"] = 1
	cap_profile["source_attributes"] = _make_cap_attributes(cap_profile.get("source_attributes", {}))
	var cap_result := _call_native(runtime, cap_profile, native_id, training_name, [
		{"key": "pace", "xp": 3000},
		{"key": "acceleration", "xp": 3000},
		{"key": "agility", "xp": 3000}
	])
	_check(str(cap_result.get("status", "")) == "CAREER_TRAINING_OK",
		"POTENTIAL_CAP_TRAINING_EXECUTED")
	if str(cap_result.get("status", "")) == "CAREER_TRAINING_OK":
		var cap_delta := _sum_positive_delta(cap_result, "physical", ["pace", "acceleration", "agility"])
		_check(int(cap_result.get("potential_ability", 0)) == 1 and cap_delta <= 0.000001,
			"OPEN_FOOTBALL_POTENTIAL_ABILITY_CAP_PREVENTS_GROWTH")

	var result_state: Dictionary = young_result.get("player_state", {})
	_check(result_state.get("of_player_skills", {}) is Dictionary
		and not result_state.get("of_player_skills", {}).is_empty(),
		"ACTUAL_SKILL_VALUES_EXPORTED_FOR_CAREER_SAVE")
	_check(result_state.get("of_player_development", {}) is Dictionary
		and not result_state.get("of_player_development", {}).is_empty(),
		"OFFICIAL_DEVELOPMENT_BLUEPRINT_AND_LEDGER_EXPORTED")
	_check(int(result_state.get("of_player_training", {}).get("sessions_completed", 0)) == 1,
		"OFFICIAL_TRAINING_SESSION_COUNT_EXPORTED")

	var original_path: String = career_state.save_path
	var original_states: Dictionary = career_state.player_states.duplicate(true)
	var original_applied: Dictionary = career_state.applied_fixture_ids.duplicate(true)
	_remove_test_files()
	var mkdir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	_check(mkdir_error == OK or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(TEST_DIR)),
		"ISOLATED_TRAINING_SAVE_DIRECTORY_CREATED")
	career_state.save_path = TEST_STATE_FILE
	career_state.player_states = original_states.duplicate(true)
	career_state.applied_fixture_ids = original_applied.duplicate(true)
	var saved_state: Dictionary = career_state.get_player_state_by_native_id(native_id)
	for key in ["condition", "fitness", "is_injured", "is_banned",
			"of_player_attributes", "of_player_skills", "of_player_training",
			"of_player_load", "of_player_development"]:
		if result_state.has(key):
			saved_state[key] = result_state[key].duplicate(true) if result_state[key] is Dictionary else result_state[key]
	career_state.player_states[str(native_id)] = saved_state
	_check(career_state.save_state(), "OFFICIAL_TRAINING_STATE_SAVED")
	var expected_skills: Dictionary = saved_state.get("of_player_skills", {}).duplicate(true)
	var expected_development: Dictionary = saved_state.get("of_player_development", {}).duplicate(true)
	career_state.player_states.clear()
	_check(career_state.load_state(), "OFFICIAL_TRAINING_STATE_RELOADED")
	var reloaded: Dictionary = career_state.get_player_state_by_native_id(native_id)
	_check(_deep_save_equal(expected_skills, reloaded.get("of_player_skills", {})),
		"ACTUAL_SKILLS_SURVIVE_SAVE_RELOAD")
	_check(_deep_save_equal(expected_development, reloaded.get("of_player_development", {})),
		"DEVELOPMENT_LIMITS_AND_LEDGER_SURVIVE_SAVE_RELOAD")
	var live_player: Dictionary = game_state.get_player()
	var live_stats: Dictionary = live_player.get("stats", {})
	var live_pace := float(live_stats.get("pace", 0.0))
	var expected_pace := 1.0 + (float(reloaded.get("of_player_skills", {}).get("physical", {}).get("pace", 1.0)) - 1.0) * (98.0 / 19.0)
	_check(absf(live_pace - expected_pace) < 0.02,
		"PLAYER_UI_READS_PERSISTED_OPEN_FOOTBALL_SKILLS")

	career_state.save_path = original_path
	career_state.player_states = original_states
	career_state.applied_fixture_ids = original_applied
	_remove_test_files()
	runtime = null
	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[FC_TRAINING_OFFICIAL_GROWTH_VERIFY_OK] official_api=true actual_skills=true age_maturation=true potential_cap=true save_reload=true match_simulation=false")
		quit(0)
	else:
		print("[FC_TRAINING_OFFICIAL_GROWTH_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
