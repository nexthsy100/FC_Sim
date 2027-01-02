extends SceneTree

const EXPECTED_BUILD := "FC_SIM_SEASON1_NATIVE_20270102_SHOT_VOLUME_EPL_CAL_01"
const DEFAULT_FIXTURE_COUNT := 30
var fixture_count: int = DEFAULT_FIXTURE_COUNT
const SCHEDULE_PATH := "res://data/k_league_2027/season_schedule_2027.json"
const OUTPUT_PATH := "res://Log/shot_outcome_simulation_30_results.json"
var output_path := OUTPUT_PATH
const RUN_LOG_PATH := "res://Log/shot_outcome_simulation_30_run.txt"
var run_log_path := RUN_LOG_PATH
var run_log: FileAccess
var fixture_offset := 0
var parse_only := false
var shot_bar_override := -1.0

func _initialize() -> void:
	var user_args := OS.get_cmdline_user_args()
	parse_only = user_args.has("--parse-only")
	for index in range(user_args.size() - 1):
		if user_args[index] == "--output":
			output_path = str(user_args[index + 1])
		elif user_args[index] == "--fixture-offset":
			fixture_offset = maxi(0, int(user_args[index + 1]))
		elif user_args[index] == "--fixture-count":
			fixture_count = clampi(int(user_args[index + 1]), 1, 90)
		elif user_args[index] == "--run-log":
			run_log_path = str(user_args[index + 1])
		elif user_args[index] == "--shot-bar-base":
			shot_bar_override = float(user_args[index + 1])
	call_deferred("_run")

func _log_line(message: String) -> void:
	print(message)
	if run_log != null:
		run_log.store_line(message)
		run_log.flush()

func _write_failure(reason: String, code: int) -> void:
	_log_line("[FC_SIM_30_MATCH_SIM] FAIL reason=" + reason)
	if run_log != null:
		run_log.close()
		run_log = null
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"status": "FAILED", "reason": reason}, "\t") + "\n")
		file.close()
	push_error("[FC_SIM_30_MATCH_SIM] FAIL reason=" + reason)
	quit(code)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://Log"))
	run_log = FileAccess.open(run_log_path, FileAccess.WRITE)
	if run_log == null:
		_write_failure("cannot_write_run_log path=" + run_log_path, 14)
		return
	_log_line("[FC_SIM_30_MATCH_SIM] RUN_BEGIN fixture_count=" + str(fixture_count) + " fixture_offset=" + str(fixture_offset))
	var load_status: int = GDExtensionManager.load_extension("res://dll/fc_sim_native.gdextension")
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_write_failure("native_extension_load_failed status=" + str(load_status), 2)
		return

	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		_write_failure("native_runtime_instantiation_failed", 3)
		return
	var identity := str(runtime.call("get_build_identity"))
	if identity != EXPECTED_BUILD:
		_write_failure("unexpected_native_build expected=" + EXPECTED_BUILD + " actual=" + identity, 4)
		return
	print("[FC_SIM_NATIVE_LOAD] status=LOADED build=", identity)

	var match_balance_settings: Node = root.get_node_or_null("MatchBalanceSettings")
	if match_balance_settings == null:
		_write_failure("match_balance_settings_autoload_missing", 12)
		return
	var match_balance: Dictionary = match_balance_settings.call("get_native_payload")
	if shot_bar_override >= 0.0:
		if not is_finite(shot_bar_override) or shot_bar_override < 0.500 or shot_bar_override > 1.200:
			_write_failure("shot_bar_override_out_of_range value=" + str(shot_bar_override), 16)
			return
		var snapped_shot_bar := snappedf(shot_bar_override, 0.005)
		if abs(snapped_shot_bar - shot_bar_override) > 0.0001:
			_write_failure("shot_bar_override_not_on_0.005_step value=" + str(shot_bar_override), 16)
			return
		match_balance["shot_bar_base"] = snapped_shot_bar
		_log_line("[FC_SIM_30_MATCH_SIM] SHOT_BAR_OVERRIDE value=%.3f source=ITERATION_ARGUMENT persistent_config=UNCHANGED" % snapped_shot_bar)
	if parse_only:
		var required_balance_keys := [
			"shot_bar_base", "shot_settle_ms", "box_approach", "box_strike",
			"evasion_offset", "evasion_edge", "marking_read_span"
		]
		for key in required_balance_keys:
			if not match_balance.has(key):
				_write_failure("game_settings_match_balance_missing_key=" + str(key), 12)
				return
		if match_balance.size() != required_balance_keys.size():
			_write_failure("game_settings_match_balance_unexpected_keys=" + str(match_balance.keys()), 12)
			return
		if not runtime.has_method("simulate_fixture_batch_match_data"):
			_write_failure("native_batch_api_missing", 13)
			return
		_log_line("[FC_SIM_30_MATCH_SIM] PARSE_ONLY_PASS build=" + identity + " balance_keys=" + str(match_balance.size()) + " batch_api=AVAILABLE simulation=NOT_RUN")
		run_log.close()
		run_log = null
		quit(0)
		return

	var schedule_text := FileAccess.get_file_as_string(SCHEDULE_PATH)
	var schedule_doc: Variant = JSON.parse_string(schedule_text)
	if not schedule_doc is Dictionary or not schedule_doc.get("fixtures", {}) is Dictionary:
		_write_failure("invalid_2027_fixture_schedule", 5)
		return
	var fixture_map: Dictionary = schedule_doc["fixtures"]
	var fixture_ids: Array = fixture_map.keys()
	fixture_ids.sort()
	var fixtures: Array[Dictionary] = []
	var eligible_fixture_index := 0
	for fixture_id_variant in fixture_ids:
		var fixture_id := str(fixture_id_variant)
		var fixture: Variant = fixture_map[fixture_id]
		if not fixture is Dictionary or str(fixture.get("status", "")) != "scheduled":
			continue
		var home_id := str(fixture.get("home_club_id", ""))
		var away_id := str(fixture.get("away_club_id", ""))
		var match_date := str(fixture.get("date", ""))
		if home_id.is_empty() or away_id.is_empty() or match_date.is_empty() or home_id == away_id:
			continue
		if eligible_fixture_index < fixture_offset:
			eligible_fixture_index += 1
			continue
		eligible_fixture_index += 1
		fixtures.append({
			"fixture_id": fixture_id,
			"date": match_date,
			"home_club_id": home_id,
			"away_club_id": away_id
		})
		if fixtures.size() == fixture_count:
			break
	if fixtures.size() != fixture_count:
		_write_failure("expected_scheduled_fixtures=" + str(fixture_count) + "_found=" + str(fixtures.size()), 6)
		return

	for fixture in fixtures:
		_log_line("[FC_SIM_30_MATCH_SIM] START fixture=" + str(fixture["fixture_id"]) + " home=" + str(fixture["home_club_id"]) + " away=" + str(fixture["away_club_id"]) + " date=" + str(fixture["date"]))
	_log_line("[FC_SIM_30_MATCH_SIM] INPUT roster=data/k_league_2027/runtime_players.json player_state_payload={} selection=OpenFootball_native_roster")
	# Empty state means use the committed, frozen runtime player attributes and native GK attributes.
	# Do not enable the match-stub Cargo feature: native/Cargo.toml enables match-logs only.
	if match_balance.size() != 7:
		_write_failure("game_settings_match_balance_invalid keys=" + str(match_balance.keys()), 12)
		return
	var batch_player_states := {
		"__match_balance": match_balance,
		"__match_balance_scope": "OUTCOME_BATCH"
	}
	_log_line("[FC_SIM_30_MATCH_SIM] MATCH_BALANCE_SNAPSHOT values=" + JSON.stringify(match_balance) + " source=GAME_SETTINGS scope=OUTCOME_BATCH")
	var raw_result := str(runtime.call(
		"simulate_fixture_batch_match_data",
		JSON.stringify(fixtures),
		JSON.stringify(batch_player_states)
	))
	var batch: Variant = JSON.parse_string(raw_result)
	if not batch is Dictionary or str(batch.get("status", "")) != "BATCH_MATCH_DATA_OK":
		_write_failure("native_batch_failed payload=" + raw_result.left(1800), 7)
		return
	var results: Variant = batch.get("results", [])
	if not results is Array or results.size() != fixture_count:
		_write_failure("batch_result_count_mismatch", 8)
		return

	var summaries: Array[Dictionary] = []
	var successful := 0
	var total_shots := 0
	var total_saves := 0
	var total_shots_faced := 0
	var total_blocks := 0
	var total_goals := 0
	for row in results:
		if not row is Dictionary:
			continue
		var match_data: Variant = row.get("match_data", {})
		if not match_data is Dictionary or str(match_data.get("status", "")) != "MATCH_DATA_OK":
			_write_failure("fixture_failed id=" + str(row.get("fixture_id", "")) +
				" error=" + str(row.get("error", match_data.get("error", "unknown"))), 9)
			return
		successful += 1
		var shot_diagnostics: Variant = match_data.get("shot_decision_diagnostics", {})
		if not shot_diagnostics is Dictionary or int(shot_diagnostics.get("schema_version", 0)) != 1:
			_write_failure("shot_decision_diagnostics_missing_or_invalid fixture=" + str(row.get("fixture_id", "")), 15)
			return
		if abs(float(shot_diagnostics.get("urge_response_exponent", -1.0)) - 0.70) > 0.0001:
			_write_failure("shot_urge_response_exponent_mismatch fixture=" + str(row.get("fixture_id", "")) + " value=" + str(shot_diagnostics.get("urge_response_exponent", "missing")), 15)
			return
		var opportunity_rows: Variant = shot_diagnostics.get("opportunities", [])
		var opportunity_summary: Variant = shot_diagnostics.get("summary", {})
		if not opportunity_rows is Array or not opportunity_summary is Dictionary:
			_write_failure("shot_opportunity_records_invalid fixture=" + str(row.get("fixture_id", "")), 15)
			return
		if int(opportunity_summary.get("dropped_opportunities", -1)) != 0:
			_write_failure("shot_opportunity_capture_dropped fixture=" + str(row.get("fixture_id", "")) + " dropped=" + str(opportunity_summary.get("dropped_opportunities", -1)), 15)
			return
		for opportunity in opportunity_rows:
			if not opportunity is Dictionary or int(opportunity.get("schema_version", 0)) != 2:
				_write_failure("shot_opportunity_record_schema_invalid fixture=" + str(row.get("fixture_id", "")), 15)
				return
			for required_key in ["appetite_at_components", "threshold_at_components", "spread", "distance", "xg", "pressure", "angle_quality", "angle_clarity", "lane", "corridor"]:
				if not opportunity.has(required_key):
					_write_failure("shot_opportunity_record_missing_key fixture=" + str(row.get("fixture_id", "")) + " key=" + required_key, 15)
					return
		var fixture_id := str(row.get("fixture_id", ""))
		var fixture: Dictionary = {}
		for candidate in fixtures:
			if str(candidate["fixture_id"]) == fixture_id:
				fixture = candidate
				break
		var player_stats: Variant = match_data.get("player_match_stats", [])
		var match_shots := 0
		var match_shots_on_target := 0
		var match_saves := 0
		var match_shots_faced := 0
		var match_blocks := 0
		var match_player_goals := 0
		var match_goals := int(match_data.get("home_score", 0)) + int(match_data.get("away_score", 0))
		var player_stat_rows: Array[Dictionary] = []
		if player_stats is Array:
			for player in player_stats:
				if player is Dictionary:
					# Native schema exports Open Football's authoritative key as
					# shots_total (not "shots"). Keep the legacy alias only for
					# compatibility with older snapshots.
					var player_shots := int(player.get("shots_total", player.get("shots", 0)))
					var player_sot := int(player.get("shots_on_target", 0))
					var player_saves := int(player.get("saves", 0))
					var player_shots_faced := int(player.get("shots_faced", 0))
					var player_blocks := int(player.get("blocks", 0))
					var player_clearances := int(player.get("clearances", 0))
					var player_goals := int(player.get("goals", 0))
					var player_own_goals := int(player.get("own_goals", 0))
					match_shots += player_shots
					match_shots_on_target += player_sot
					match_saves += player_saves
					match_shots_faced += player_shots_faced
					match_blocks += player_blocks
					match_player_goals += player_goals
					if player_shots > 0 or player_sot > 0 or player_saves > 0 or player_shots_faced > 0 or player_blocks > 0 or player_clearances > 0 or player_goals > 0 or player_own_goals > 0:
						player_stat_rows.append({
							"native_id": int(player.get("native_id", 0)),
							"team_id": int(player.get("team_id", 0)),
							"shots_total": player_shots,
							"shots_on_target": player_sot,
							"goals": player_goals,
							"own_goals": player_own_goals,
							"saves": player_saves,
							"shots_faced": player_shots_faced,
							"blocks": player_blocks,
							"clearances": player_clearances,
							"match_rating": float(player.get("match_rating", 0.0)),
							"xg": float(player.get("xg", 0.0))
						})
		total_shots += match_shots
		total_saves += match_saves
		total_shots_faced += match_shots_faced
		total_blocks += match_blocks
		total_goals += match_goals
		summaries.append({
			"fixture_id": fixture_id,
			"date": fixture.get("date", ""),
			"home_club_id": fixture.get("home_club_id", ""),
			"away_club_id": fixture.get("away_club_id", ""),
			"home_team_id": 1,
			"away_team_id": 2,
			"home_score": int(match_data.get("home_score", 0)),
			"away_score": int(match_data.get("away_score", 0)),
			"duration_ms": int(match_data.get("duration_ms", 0)),
			"player_count": player_stats.size() if player_stats is Array else 0,
			"home_shots_total": int(match_data.get("home_shots_total", 0)),
			"away_shots_total": int(match_data.get("away_shots_total", 0)),
			"home_shots_on_target": int(match_data.get("home_shots_on_target", 0)),
			"away_shots_on_target": int(match_data.get("away_shots_on_target", 0)),
			"home_xg": float(match_data.get("home_xg", 0.0)),
			"away_xg": float(match_data.get("away_xg", 0.0)),
			"home_passes_into_box": int(match_data.get("home_passes_into_box", 0)),
			"away_passes_into_box": int(match_data.get("away_passes_into_box", 0)),
			"shot_event_count": int(match_data.get("shot_event_count", 0)),
			"shot_decision_diagnostics": shot_diagnostics,
			"attack_census": match_data.get("attack_census", {}),
			"shots_from_player_stats": match_shots,
			"shots_on_target_from_player_stats": match_shots_on_target,
			"saves_from_player_stats": match_saves,
			"shots_faced_from_player_stats": match_shots_faced,
			"blocks_from_player_stats": match_blocks,
			"goals_from_player_stats": match_player_goals,
			"player_stat_rows_with_shot_or_goal_or_save": player_stat_rows,
			"goals": match_goals
		})
		_log_line("[FC_SIM_30_MATCH_SIM] COMPLETE fixture=" + fixture_id + " score=" + str(match_data.get("home_score", 0)) + "-" + str(match_data.get("away_score", 0)) + " players=" + str(player_stats.size() if player_stats is Array else 0) + " shots=" + str(match_shots) + " sot=" + str(match_shots_on_target) + " saves=" + str(match_saves) + " shots_faced=" + str(match_shots_faced) + " blocks=" + str(match_blocks) + " passes_into_box=" + str(int(match_data.get("home_passes_into_box", 0)) + int(match_data.get("away_passes_into_box", 0))) + " shot_opportunities=" + str(opportunity_summary.get("unique_opportunities", 0)) + " shot_holds=" + str(opportunity_summary.get("hold_outcomes", 0)) + " capture_dropped=" + str(opportunity_summary.get("dropped_opportunities", 0)))

	if successful != fixture_count:
		_write_failure("successful_matches=" + str(successful), 10)
		return
	var output := {
		"status": "PASS",
		"build_identity": identity,
		"simulation_mode": "REAL_OPEN_FOOTBALL_ENGINE_NO_MATCH_STUB",
		"player_source": "data/k_league_2027/runtime_players.json",
		"team_source": "data/k_league_2027/runtime_teams.json",
		"goalkeeper_skills_source": "runtime_players.source_attributes.goalkeeping",
		"player_state_policy": "empty_state_uses_frozen_runtime_attributes",
		"match_balance_scope": "OUTCOME_BATCH",
		"match_balance_values": match_balance,
		"fixture_count": fixture_count,
		"fixture_offset": fixture_offset,
		"successful_matches": successful,
		"total_goals": total_goals,
		"player_stat_shots": total_shots,
		"player_stat_saves": total_saves,
		"player_stat_shots_faced": total_shots_faced,
		"player_stat_blocks": total_blocks,
		"player_stat_schema": "OpenFootball.PlayerMatchEndStats.shots_total/shots_on_target/saves/shots_faced/blocks",
		"player_stat_note": "shots_total is authoritative; saves, shots_faced and blocks are exported from Open Football player match stats",
		"fixtures": summaries
	}
	var output_file := FileAccess.open(output_path, FileAccess.WRITE)
	if output_file == null:
		_write_failure("cannot_write_results_file", 11)
		return
	output_file.store_string(JSON.stringify(output, "\t") + "\n")
	output_file.close()
	_log_line("[FC_SIM_30_MATCH_SIM] PASS offset=" + str(fixture_offset) + " matches=" + str(successful) + " goals=" + str(total_goals) + " player_stat_shots=" + str(total_shots) + " player_stat_saves=" + str(total_saves) + " output=" + output_path)
	_log_line("[FC_SIM_30_MATCH_SIM] RUN_LOG=" + run_log_path)
	run_log.close()
	run_log = null
	quit(0)
