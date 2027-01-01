extends Node

const EXTENSION_PATH := "res://fc_sim_native.gdextension"


func _ready() -> void:
	call_deferred("_verify")


func _verify() -> void:
	await get_tree().process_frame
	var failures: Array[String] = []
	_verify_compact_live_recovery_source(failures)
	_verify_schedule_lightweight_source(failures)
	_verify_post_matchday_source(failures)
	_verify_new_career_reset_source(failures)
	_verify_daily_progression_source(failures)
	_verify_standings_career_player_name_source(failures)
	_verify_career_player_position_source(failures)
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
			if not runtime.has_method("simulate_fixture_batch_match_data"):
				failures.append("simulate_fixture_batch_match_data method missing; rebuild native extension")
			if not runtime.has_method("simulate_scheduled_fixture_match_data"):
				failures.append("simulate_scheduled_fixture_match_data method missing; rebuild native extension")
			if not runtime.has_method("integration_status"):
				failures.append("integration_status method missing")
			if not runtime.has_method("get_position_attribute_weights"):
				failures.append("Open Football position attribute weights method missing; rebuild native extension")
			else:
				var weight_json := str(runtime.call("get_position_attribute_weights", "DC"))
				var weights: Variant = JSON.parse_string(weight_json)
				if not weights is Array or weights.size() != 37:
					failures.append("Open Football DC position weights expected=37 actual=%d" % (weights.size() if weights is Array else 0))
				elif float(weights[36]) != 0.0:
					failures.append("Open Football match-readiness weight must remain zero")
			if not FixtureMatchRunner.configure(runtime):
				failures.append("FixtureMatchRunner.configure failed")
			else:
				if not FixtureMatchRunner.has_method("play_matchday"):
					failures.append("FixtureMatchRunner.play_matchday method missing")
				elif not FixtureMatchRunner.has_method("get_matchday_fixtures"):
					failures.append("FixtureMatchRunner.get_matchday_fixtures method missing")
				else:
					var k1_fixtures := SeasonSchedule.get_fixtures(2027, "K1")
					if k1_fixtures.size() != 273:
						failures.append("K1 fixture count expected=273 actual=%d" % k1_fixtures.size())
					else:
						var selected_id := str(k1_fixtures[0].get("fixture_id", ""))
						var round_fixtures := FixtureMatchRunner.get_matchday_fixtures(selected_id)
						var selected := SeasonSchedule.get_fixture(selected_id)
						if round_fixtures.size() != 7:
							failures.append("K1 round fixture count expected=7 actual=%d" % round_fixtures.size())
						elif str(round_fixtures[0].get("fixture_id", "")) != selected_id:
							failures.append("selected fixture is not ordered first")
						else:
							for fixture in round_fixtures:
								if str(fixture.get("competition_id", "")) != "K1" or int(fixture.get("round_number", 0)) != int(selected.get("round_number", -1)):
									failures.append("matchday contains a different competition or round")
									break
							print("[FixtureBridgeTest] MATCHDAY_PLAN_OK league=K1 fixtures=7 selected_first=true simulation_executed=false")
					print("[FixtureBridgeTest] RUNNER_CONFIGURED_OK matchday_api=true")
	_verify_career_player_position_generation(failures)
	if not failures.is_empty():
		for failure in failures:
			push_error("[FixtureBridgeTest] " + failure)
		print("[FixtureBridgeTest] FIXTURE_MATCH_BRIDGE_FAILED count=", failures.size())
		get_tree().quit(1)
		return
	print("[FixtureBridgeTest] FIXTURE_MATCH_BRIDGE_OK autoloads=4 native_api=true schedule_incremental_api=true daily_progression=true all_leagues=true saves_verified=true career_player_position_generation=true match_executed=false")
	get_tree().quit(0)


func _verify_career_player_position_generation(failures: Array[String]) -> void:
	if not TestDatabase.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded or not SeasonSchedule.loaded:
		failures.append("career player generation prerequisites are not loaded")
		return
	var test_data := {
		"name": "Open Football Position Test",
		"club_id": "SUWON_BLUEWINGS",
		"position_code": "AMC",
		"height_cm": 192,
		"weight_kg": 82,
		"age": 18,
		"shirt_number": 99,
		"preferred_foot": "오른발",
		"photo_path": ""
	}
	if not CareerProfile.create_profile(test_data):
		failures.append("career player generation failed: " + CareerProfile.load_error)
		return
	var generated := CareerProfile.get_profile()
	if str(generated.get("position_code", "")) != "AMC":
		failures.append("career player primary detailed position was not preserved")
	if int(generated.get("height_cm", 0)) != 192 or int(generated.get("weight_kg", 0)) != 82:
		failures.append("career player height/weight were not preserved")
	var fm_positions: Variant = generated.get("fm_positions", null)
	var fm_levels: Variant = generated.get("fm_position_levels", null)
	if not fm_positions is Array or not ("AMC" in fm_positions):
		failures.append("career player Open Football position list is missing AMC")
	if not fm_levels is Dictionary or int(fm_levels.get("AMC", 0)) != 20:
		failures.append("career player primary position familiarity must be 20")
	if not CareerProfile._has_valid_source_attributes(generated):
		failures.append("career player generated FM source attributes are incomplete or invalid")
	if failures.is_empty():
		print("[FixtureBridgeTest] CAREER_PLAYER_POSITION_GENERATION_OK primary=AMC height_cm=192 weight_kg=82 source_attributes=true native_familiarity=true")


func _verify_career_player_position_source(failures: Array[String]) -> void:
	var profile_source := FileAccess.get_file_as_string("res://scripts/systems/career_profile.gd")
	var creation_source := FileAccess.get_file_as_string("res://scripts/screens/player_creation.gd")
	var scene_source := FileAccess.get_file_as_string("res://scenes/player_creation.tscn")
	var native_source := FileAccess.get_file_as_string("res://native/src/lib.rs")
	if profile_source.is_empty() or creation_source.is_empty() or scene_source.is_empty() or native_source.is_empty():
		failures.append("career player detailed-position source files unavailable")
		return
	for token in [
		"const POSITION_CODES := [\"GK\",\"SW\",\"DL\",\"DCL\",\"DC\",\"DCR\",\"DR\",\"DM\",\"ML\",\"MCL\",\"MC\",\"MCR\",\"MR\",\"AML\",\"AMC\",\"AMR\",\"WL\",\"WR\",\"ST\",\"FL\",\"FC\",\"FR\"]",
		"get_position_attribute_weights",
		"position_adjustment := (position_weight - 1.0) * 7.0",
		"height_delta",
		"_apply_individual_attribute_variation",
		"_build_position_familiarity",
		"fm_position_levels",
		"SCHEMA_VERSION := 2"
	]:
		if not profile_source.contains(token):
			failures.append("career player profile generation missing: " + token)
	for token in ["position_code", "height_input", "weight_input", "func _populate_positions()"]:
		if not creation_source.contains(token):
			failures.append("career player creation UI missing: " + token)
	if creation_source.contains("ROLE_OPTIONS") or creation_source.contains("role_select"):
		failures.append("legacy FC_Sim broad role selector remains in player creation script")
	for token in ["HeightInput", "WeightInput"]:
		if not scene_source.contains(token):
			failures.append("career player creation scene missing: " + token)
	if scene_source.contains("RoleField") or scene_source.contains("RoleSelect"):
		failures.append("legacy FC_Sim role controls remain in player creation scene")
	for token in ['"DCL" => DefenderCenterLeft', '"MCL" => MidfielderCenterLeft', '"WL" | "WBL" => WingbackLeft', "fn get_position_attribute_weights"]:
		if not native_source.contains(token):
			failures.append("native Open Football detailed position bridge missing: " + token)
	if failures.is_empty():
		print("[FixtureBridgeTest] CAREER_PLAYER_POSITION_PROFILE_SOURCE_OK open_football_positions=22 height_weight=true position_weights=true legacy_roles_removed=true")


func _verify_standings_career_player_name_source(failures: Array[String]) -> void:
	var source := FileAccess.get_file_as_string("res://scripts/screens/standings.gd")
	if source.is_empty():
		failures.append("standings.gd source unavailable for career player name check")
		return
	for token in [
		"native_id == int(_profile.get(\"native_id\", 0))",
		"player_name = str(_profile.get(\"name\", \"\")).strip_edges()",
		"CAREER_PLAYER_NAME_RESOLVED",
		"PLAYER_NAME_UNRESOLVED"
	]:
		if not source.contains(token):
			failures.append("standings career player name resolution missing: " + token)
	if failures.is_empty():
		print("[FixtureBridgeTest] STANDINGS_CAREER_PLAYER_NAME_SOURCE_OK native_id_profile_lookup=true")


func _verify_compact_live_recovery_source(failures: Array[String]) -> void:
	var source := FileAccess.get_file_as_string("res://scripts/systems/fixture_match_runner.gd")
	if source.is_empty():
		failures.append("fixture_match_runner.gd source unavailable for compact recovery check")
		return
	var required_tokens := [
		"\"schema_version\": 2",
		"\"starting_player_ids\"",
		"\"tactics\"",
		"\"balance\"",
		"PlayerCareerState.get_native_state_payload([home_id, away_id])",
		"LIVE_RECOVERY_RESTARTED_FROM_SETUP"
	]
	for token in required_tokens:
		if not source.contains(token):
			failures.append("compact live recovery required token missing: " + token)
	var forbidden_tokens := [
		"commands.append(command.duplicate(true))",
		"func _recovery_snapshot_signature",
		"LIVE_RECOVERY_CHECKPOINT_DIFF",
		"\"player_states_json\": state_payload_json",
		"\"last_snapshot_signature\""
	]
	for token in forbidden_tokens:
		if source.contains(token):
			failures.append("legacy live recovery state still present: " + token)
	if failures.is_empty():
		print("[FixtureBridgeTest] COMPACT_LIVE_RECOVERY_SOURCE_OK setup_only=true player_action_state=false command_replay=false")


func _verify_schedule_lightweight_source(failures: Array[String]) -> void:
	var runner_source := FileAccess.get_file_as_string("res://scripts/systems/fixture_match_runner.gd")
	var native_source := FileAccess.get_file_as_string("res://native/src/lib.rs")
	if runner_source.is_empty() or native_source.is_empty():
		failures.append("schedule lightweight source files unavailable")
		return
	if not runner_source.contains('_runtime.call("begin_live_fixture"') \
			or not runner_source.contains('_runtime.call("advance_live_fixture", session_id, tick_budget)') \
			or not runner_source.contains('_runtime.call("finish_live_fixture", session_id)'):
		failures.append("schedule runner does not use frame-sliced native live-session simulation")
	if not runner_source.contains('payload["__match_balance"] = balance') \
			or not runner_source.contains('payload["__match_balance_scope"] = "SCHEDULE_FIXTURE"') \
			or not runner_source.contains('_attach_schedule_match_balance(fixture_state_payload, fixture_id)'):
		failures.append("schedule fixtures do not receive the seven game balance settings")
	if not runner_source.contains("SCHEDULE_MOBILE_TICK_BUDGET := 200") \
			or not runner_source.contains("SCHEDULE_DESKTOP_TICK_BUDGET := 600") \
			or not runner_source.contains('OS.has_feature("mobile")'):
		failures.append("mobile-safe adaptive platform tick budgets are missing")
	var schedule_ui_source := FileAccess.get_file_as_string("res://scripts/screens/schedule.gd")
	if schedule_ui_source.is_empty():
		failures.append("schedule.gd source unavailable for runtime readiness check")
	else:
		if not schedule_ui_source.contains("var _runner_configured := false"):
			failures.append("schedule UI does not track FixtureMatchRunner configuration state")
		if not schedule_ui_source.contains('simulate_button.text = "시뮬레이션/일정 진행"') \
				or not schedule_ui_source.contains("simulate_button.disabled = is_past") \
				or not schedule_ui_source.contains("advance_schedule_to_date("):
			failures.append("schedule UI must use the combined progression button and reject only historical dates")
		if schedule_ui_source.contains("func _commit_selected_date_to_career_clock()"):
			failures.append("schedule UI must delegate calendar progression to FixtureMatchRunner")
		# Schedule screen delegates sequential date progression to FixtureMatchRunner.
		if not schedule_ui_source.contains("FixtureMatchRunner.configure(_runtime)"):
			failures.append("schedule simulation does not rebind the native runtime before execution")
		if not schedule_ui_source.contains("func _on_simulation_progress(completed: float"):
			failures.append("schedule UI does not accept fractional match progress")
		if not runner_source.contains("경기 진행 %d분"):
			failures.append("schedule runner does not report in-match clock progress")
		if not runner_source.contains("VS %s · 경기 완료"):
			failures.append("schedule runner does not report each completed fixture")
		if not runner_source.contains("func advance_schedule_to_date("):
			failures.append("schedule runner does not advance through a selected calendar date")
		if not schedule_ui_source.contains('simulate_button.text = "시뮬레이션/일정 진행"'):
			failures.append("schedule UI button label is not the combined progression label")
	if not native_source.contains("fn advance_live_fixture") or not native_source.contains("fn advance_half_time_movement") \
			or not native_source.contains("fn start_second_half") or not native_source.contains("fn finish_live_fixture"):
		failures.append("native incremental live-session APIs are missing")
	if not native_source.contains("fn cached_kleague_players()") or not native_source.contains("fn cached_kleague_teams()"):
		failures.append("parsed K-League roster/team caches are missing")
	if failures.is_empty():
		print("[FixtureBridgeTest] SCHEDULE_INCREMENTAL_SOURCE_OK frame_sliced=true halftime_transition=true roster_cache=true team_cache=true")


func _verify_post_matchday_source(failures: Array[String]) -> void:
	var runner_source := FileAccess.get_file_as_string("res://scripts/systems/fixture_match_runner.gd")
	var screen_source := FileAccess.get_file_as_string("res://scripts/screens/match_start.gd")
	if runner_source.is_empty() or screen_source.is_empty():
		failures.append("post-matchday source files unavailable")
		return
	for token in [
		"func simulate_remaining_matchday_fixtures(",
		"func complete_career_matchday(",
		"career_fixture_result_not_committed_before_matchday_simulation",
		"career_club_id_missing_cannot_safely_exclude_user_fixtures",
		"return await simulate_until_date(selected_date, progress_callback, \"\", 0, true)",
		"func _flush_simulation_saves() -> bool",
		"GameState.set_progressed_through_date(selected_date)"
	]:
		if not runner_source.contains(token):
			failures.append("post-matchday runner rule missing: " + token)
	for token in [
		"await _simulate_remaining_matchday_results()",
		"FixtureMatchRunner.complete_career_matchday(",
		"POST_MATCHDAY_SIMULATION_COMPLETE",
		"career_lobby.tscn"
	]:
		if not screen_source.contains(token):
			failures.append("post-matchday UI integration missing: " + token)
	if failures.is_empty():
		print("[FixtureBridgeTest] POST_MATCHDAY_RULES_SOURCE_OK career_fixture_first=true all_same_day_K1_K2=true saves_verified=true next_day_after_commit=true")


func _verify_daily_progression_source(failures: Array[String]) -> void:
	var runner_source := FileAccess.get_file_as_string("res://scripts/systems/fixture_match_runner.gd")
	var state_source := FileAccess.get_file_as_string("res://scripts/systems/fc_training_game_state.gd")
	var lobby_source := FileAccess.get_file_as_string("res://scripts/screens/career_lobby.gd")
	var lobby_scene := FileAccess.get_file_as_string("res://scenes/career_lobby.tscn")
	var preparation_source := FileAccess.get_file_as_string("res://scripts/screens/match_preparation.gd")
	var schedule_source := FileAccess.get_file_as_string("res://scripts/screens/schedule.gd")
	for source in [runner_source, state_source, lobby_source, lobby_scene, preparation_source, schedule_source]:
		if source.is_empty():
			failures.append("daily progression source unavailable")
			return
	for token in [
		"func advance_career_until_match(",
		"func simulate_until_date(",
		"func _simulate_until_date_impl(",
		"_date_simulation_in_progress",
		"signal date_simulation_finished(result: Dictionary)",
		"DATE_SIMULATION_QUEUED",
		"await date_simulation_finished",
		"DATE_SIMULATION_LOCK_RELEASED",
		"NATIVE_SESSION_CONFLICT",
		"GameState.set_progressed_through_date(process_date)",
		"var next_unprocessed_date := _next_calendar_date(GameState.get_progressed_through_date())",
		"if next_unprocessed_date > process_date:",
		"SCHEDULE_PROGRESS_CURSOR_SYNC",
		"var live_current_date := GameState.get_current_date()",
		"if not GameState.set_current_date(process_date):",
		"schedule_progress_cursor_sync_failed process_date=",
		"daily_fixture_commit_verification_failed",
		"daily_fixture_player_state_verification_failed",
		"PlayerCareerState.save_state()",
		"has_applied_fixture_physical_state(fixture_id)",
		"DAILY_PROGRESS_DAY_COMMITTED",
		"func cancel_daily_progression() -> void:",
		"DAILY_PROGRESS_DAY_COOLDOWN_SECONDS := 1.0",
		"DAILY_PROGRESS_STOPPED",
		"create_timer(DAILY_PROGRESS_DAY_COOLDOWN_SECONDS / 10.0)"
	]:
		if not runner_source.contains(token):
			failures.append("daily progression runner rule missing: " + token)
	for token in ["func get_progressed_through_date()", "func set_progressed_through_date(date_value: String)", '"progressed_through_date": "2026-12-31"', "if str(fixture.get(\"home_club_id\", \"\")) == career_club_id", "or str(fixture.get(\"away_club_id\", \"\")) == career_club_id"]:
		if not state_source.contains(token):
			failures.append("daily progression cursor missing: " + token)
	for token in ["DailyProgressButton", "FixtureMatchRunner.advance_career_until_match(", "DAILY_PROGRESS_MATCH_READY", "FixtureMatchRunner.cancel_daily_progression()", "진행을 정지했습니다. 현재 날짜"]:
		if not lobby_source.contains(token):
			failures.append("career home daily progression action missing: " + token)
	if not lobby_scene.contains('[node name="DailyProgressButton"') or not lobby_scene.contains('[node name="DailyProgressStatus"'):
		failures.append("career home daily progression controls missing from scene")
	if not preparation_source.contains('str(_fixture.get("date", "")) != GameState.get_current_date()'):
		failures.append("match preparation can be entered before the current career date")
	if not schedule_source.contains('var is_match_day := fixture_date == GameState.get_current_date()') \
			or not schedule_source.contains('prepare.disabled = not is_match_day') \
			or not schedule_source.contains('MATCH_PREPARATION_OPEN fixture_id='):
		failures.append("schedule preparation button is not gated by the current career match day")
	if not schedule_source.contains('simulate_button.disabled = is_past') \
			or not schedule_source.contains('FixtureMatchRunner.advance_schedule_to_date(') \
			or schedule_source.contains('FixtureMatchRunner.simulate_until_date('):
		failures.append("schedule UI must advance sequentially through the selected date via the runner")
	for token in [
		"func advance_schedule_to_date(",
		"var process_date := current_date",
		"simulate_until_date(process_date, progress_callback, \"\", 0, true)",
		"GameState.set_progressed_through_date(process_date)",
		"if process_date >= target_date:",
		"GameState.set_current_date(next_date)",
		"SCHEDULE_EMPTY_DAY",
		"DAILY_PROGRESS_DAY_COOLDOWN_SECONDS / 10.0",
		"SCHEDULE_PROGRESS_COMPLETE"
	]:
		if not runner_source.contains(token):
			failures.append("selected-date schedule progression rule missing: " + token)
	if not runner_source.contains("career_fixture_included=true") \
			or not runner_source.contains("PlayerCareerState.get_native_state_payload([fixture_home, fixture_away])"):
		failures.append("date simulation does not include the career club fixture with its saved player state")
	if failures.is_empty():
		print("[FixtureBridgeTest] DAILY_PROGRESSION_SOURCE_OK all_leagues=true calendar_cursor=true selected_date_progression=true career_home_button=true match_day_guard=true")


func _verify_new_career_reset_source(failures: Array[String]) -> void:
	var profile_source := FileAccess.get_file_as_string("res://scripts/systems/career_profile.gd")
	var stats_source := FileAccess.get_file_as_string("res://scripts/systems/player_career_stats.gd")
	var state_source := FileAccess.get_file_as_string("res://scripts/systems/player_career_state.gd")
	var game_state_source := FileAccess.get_file_as_string("res://scripts/systems/fc_training_game_state.gd")
	var schedule_source := FileAccess.get_file_as_string("res://scripts/systems/season_schedule.gd")
	for source in [profile_source, stats_source, state_source, game_state_source, schedule_source]:
		if source.is_empty():
			failures.append("new-career reset source unavailable")
			return
	for token in [
		"PlayerCareerStats.reset_for_new_career()",
		"PlayerCareerState.reset_for_new_career()",
		"GameState.reset_for_new_career(career_native_id)",
		"SeasonSchedule.reset_progress_for_new_career()",
		"NEW_CAREER_RESET_COMPLETE",
		"_rollback_new_career_reset(previous_matches",
		"NEW_CAREER_RESET_ROLLED_BACK"
	]:
		if not profile_source.contains(token):
			failures.append("new-career orchestration missing: " + token)
	for token in ["func reset_for_new_career()", "matches.clear()", "NEW_CAREER_RESET matches=0"]:
		if not stats_source.contains(token):
			failures.append("career match ledger reset missing: " + token)
	for token in ["func reset_for_new_career()", "applied_fixture_ids.clear()", "NEW_CAREER_RESET players="]:
		if not state_source.contains(token):
			failures.append("career player-state reset missing: " + token)
	for token in ["func reset_for_new_career(native_id: int)", '"current_date": "2027-01-01"', '"history": []']:
		if not game_state_source.contains(token):
			failures.append("career date/training reset missing: " + token)
	for token in ['fixture["status"] = "scheduled"', '"home_score", "away_score", "score", "result"']:
		if not schedule_source.contains(token):
			failures.append("career fixture status/result reset missing: " + token)
	if failures.is_empty():
		print("[FixtureBridgeTest] NEW_CAREER_RESET_SOURCE_OK match_ledger=true player_state=true training=true date=2027-01-01 schedule=true")


func _check_autoload(label: String, is_loaded: bool, failures: Array[String]) -> void:
	print("[FixtureBridgeTest] ", label, "_LOADED=", is_loaded)
	if not is_loaded:
		failures.append(label + " is not loaded")
