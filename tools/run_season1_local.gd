extends Node

const TARGET_DATE := "2027-12-31"
const EXPECTED_TOTAL_FIXTURES := 546
const EXPECTED_PER_LEAGUE := 273
const EXPECTED_MATCHES_PER_TEAM := 39
const EXPECTED_MIN_DURATION_MS := 5400000

var _run_id := ""
var _output_dir := ""
var _smoke_fixture_id := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	_run_id = OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	_smoke_fixture_id = OS.get_environment("FC_SIM_SEASON1_SMOKE_FIXTURE_ID").strip_edges()
	if _run_id.is_empty():
		_fail("SETUP", "FC_SIM_SEASON1_RUN_ID is empty")
		return
	_output_dir = ProjectSettings.globalize_path("res://Log/season1_local_" + _run_id)
	var mkdir_error := DirAccess.make_dir_recursive_absolute(_output_dir)
	if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
		_fail("SETUP", "cannot create output directory: " + error_string(mkdir_error))
		return

	print("[Season1] [0%] STAGE=PRECHECK run_id=", _run_id)
	if not TestDatabase.loaded or not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		_fail("PRECHECK", "autoload not ready: database/schedule/stats/player_state")
		return
	var fixtures := SeasonSchedule.get_fixtures(2027)
	var k1 := SeasonSchedule.get_fixtures(2027, "K1")
	var k2 := SeasonSchedule.get_fixtures(2027, "K2")
	if fixtures.size() != EXPECTED_TOTAL_FIXTURES or k1.size() != EXPECTED_PER_LEAGUE or k2.size() != EXPECTED_PER_LEAGUE:
		_fail("SCHEDULE_AUDIT", "expected total=546 K1=273 K2=273 actual total=%d K1=%d K2=%d" % [fixtures.size(), k1.size(), k2.size()])
		return
	var fixture_ids: Dictionary = {}
	for fixture in fixtures:
		var fixture_id := str(fixture.get("fixture_id", ""))
		if fixture_id.is_empty() or fixture_ids.has(fixture_id):
			_fail("SCHEDULE_AUDIT", "empty or duplicate fixture_id: " + fixture_id)
			return
		fixture_ids[fixture_id] = true
		if _smoke_fixture_id.is_empty() and str(fixture.get("status", "scheduled")) != "scheduled":
			_fail("SCHEDULE_AUDIT", "isolated season data is not fresh; fixture status is not scheduled: " + fixture_id)
			return
		if str(fixture.get("home_club_id", "")) == "GIMCHEON_SANGMU" or str(fixture.get("away_club_id", "")) == "GIMCHEON_SANGMU":
			_fail("SCHEDULE_AUDIT", "deleted club Gimcheon Sangmu found: " + fixture_id)
			return
	print("[Season1] [5%] SCHEDULE_AUDIT_OK total=", fixtures.size(), " K1=", k1.size(), " K2=", k2.size(),
		" first_date=", _min_fixture_date(fixtures), " last_date=", _max_fixture_date(fixtures))

	var release_extension_loaded := false
	for extension_path in GDExtensionManager.get_loaded_extensions():
		var extension_file := str(extension_path).get_file()
		if extension_file == "fc_sim_native.gdextension":
			var unload_status := GDExtensionManager.unload_extension(str(extension_path))
			print("[Season1] DEBUG_EXTENSION_UNLOAD path=", extension_path, " status=", unload_status)
		elif extension_file == "fc_sim_native_season1.gdextension":
			release_extension_loaded = true
	if ClassDB.class_exists("OpenFootballRuntime") and not release_extension_loaded:
		_fail("NATIVE_RUNTIME", "a non-season1 Open Football extension remains loaded; refusing to run with an unverified debug duration")
		return
	if not release_extension_loaded:
		const extension_resource_path := "res://fc_sim_native_season1.gdextension"
		const library_resource_path := "res://native/bin/windows/release/fc_sim_native_season1.dll"
		var extension_absolute_path := ProjectSettings.globalize_path(extension_resource_path)
		var library_absolute_path := ProjectSettings.globalize_path(library_resource_path)
		print("[Season1] NATIVE_EXTENSION_PREFLIGHT project_root=", ProjectSettings.globalize_path("res://"))
		print("[Season1] NATIVE_EXTENSION_PREFLIGHT extension_resource=", extension_resource_path,
			" extension_absolute=", extension_absolute_path,
			" extension_exists=", FileAccess.file_exists(extension_resource_path))
		print("[Season1] NATIVE_EXTENSION_PREFLIGHT library_resource=", library_resource_path,
			" library_absolute=", library_absolute_path,
			" library_exists=", FileAccess.file_exists(library_resource_path))
		if not FileAccess.file_exists(extension_resource_path):
			_fail("NATIVE_EXTENSION_PREFLIGHT", "Season 1 .gdextension descriptor is missing: " + extension_absolute_path)
			return
		if not FileAccess.file_exists(library_resource_path):
			_fail("NATIVE_EXTENSION_PREFLIGHT", "Season 1 release DLL is missing: " + library_absolute_path)
			return
		var extension_result := GDExtensionManager.load_extension(extension_absolute_path)
		print("[Season1] RELEASE_EXTENSION_LOAD_RESULT=", extension_result,
			" extension_absolute=", extension_absolute_path)
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_fail("NATIVE_RUNTIME", "release OpenFootballRuntime class is not registered")
		return
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		_fail("NATIVE_RUNTIME", "OpenFootballRuntime instantiation failed")
		return
	if not runtime.has_method("get_build_identity"):
		_fail("NATIVE_RUNTIME", "Season 1 native build identity API missing; wrong or stale DLL loaded")
		FixtureMatchRunner.clear_runtime()
		runtime = null
		return
	var native_build_identity := str(runtime.call("get_build_identity"))
	if native_build_identity != "FC_SIM_SEASON1_NATIVE_20261222_SESSION_TRACE_01":
		_fail("NATIVE_RUNTIME", "native build identity mismatch expected=FC_SIM_SEASON1_NATIVE_20261222_SESSION_TRACE_01 actual=" + native_build_identity)
		FixtureMatchRunner.clear_runtime()
		runtime = null
		return
	print("[Season1] NATIVE_BUILD_IDENTITY_CONFIRMED=", native_build_identity)
	if not runtime.has_method("simulate_fixture_batch_match_data"):
		_fail("NATIVE_RUNTIME", "simulate_fixture_batch_match_data missing; native DLL is stale")
		return
	if not FixtureMatchRunner.configure(runtime):
		_fail("NATIVE_RUNTIME", "FixtureMatchRunner.configure failed")
		return
	if _smoke_fixture_id.is_empty() and GameState.get_current_date() != "2027-01-01":
		_fail("ISOLATED_DATE", "test career date must start at 2027-01-01; actual=" + GameState.get_current_date())
		return
	print("[Season1] [10%] NATIVE_RUNTIME_READY batch_api=true current_date=", GameState.get_current_date())
	if not _smoke_fixture_id.is_empty():
		var smoke_fixture: Dictionary = {}
		for fixture in fixtures:
			if str(fixture.get("fixture_id", "")) == _smoke_fixture_id:
				smoke_fixture = fixture
				break
		if smoke_fixture.is_empty():
			_fail("SINGLE_FIXTURE_SMOKE", "fixture not found: " + _smoke_fixture_id)
			FixtureMatchRunner.clear_runtime()
			runtime = null
			return
		var smoke_success := _run_single_fixture_smoke(runtime, smoke_fixture)
		FixtureMatchRunner.clear_runtime()
		runtime = null
		if smoke_success:
			print("[Season1Smoke] [100%] SINGLE_FIXTURE_SMOKE_COMPLETE")
			get_tree().quit(0)
		return
	print("[Season1] [10%] FULL_SEASON_SIMULATION_START season=2027 target_date=", TARGET_DATE,
		" fixtures=", EXPECTED_TOTAL_FIXTURES, " engine=OpenFootball",
		" match_clock=45_simulated_minutes_per_half wall_clock_wait=false",
		" fixture_dates=provisional_2026_cadence player_state_progression=false")

	var simulation: Dictionary = await FixtureMatchRunner.simulate_until_date(TARGET_DATE, Callable(self, "_on_progress"))
	if not bool(simulation.get("success", false)):
		var partial_audit := _audit_season(fixtures)
		_export_reports(fixtures, partial_audit)
		_write_summary(partial_audit, simulation)
		_fail("FULL_SEASON_SIMULATION", str(simulation.get("error", "unknown simulation error")))
		return
	if int(simulation.get("processed", 0)) != EXPECTED_TOTAL_FIXTURES:
		var count_audit := _audit_season(fixtures)
		_export_reports(fixtures, count_audit)
		_write_summary(count_audit, simulation)
		_fail("FULL_SEASON_SIMULATION", "newly simulated count mismatch expected=546 actual=" + str(simulation.get("processed", 0)))
		return

	print("[Season1] [92%] POST_SEASON_AUDIT_START")
	var audit := _audit_season(fixtures)
	if not bool(audit.get("valid", false)):
		_export_reports(fixtures, audit)
		_write_summary(audit, simulation)
		_fail("POST_SEASON_AUDIT", str(audit.get("error", "season audit failed")))
		return
	if not _export_reports(fixtures, audit):
		_fail("REPORT_EXPORT", "one or more CSV/JSON reports could not be written")
		return
	_write_summary(audit, simulation)
	print("[Season1] [100%] SEASON1_LOCAL_SIMULATION_COMPLETE fixtures=", audit["completed_fixtures"],
		" goals=", audit["total_goals"], " avg_goals_per_match=", audit["average_goals_per_match"])
	print("[Season1] REPORT_DIR=", _output_dir)
	print("[Season1] SUMMARY_JSON=", _output_dir.path_join("summary.json"))
	FixtureMatchRunner.clear_runtime()
	runtime = null
	get_tree().quit(0)


func _on_progress(completed: int, total: int, label: String) -> void:
	var percent := 10.0 + (80.0 * float(completed) / float(maxi(1, total)))
	print("[Season1] [", snappedf(percent, 0.1), "%] MATCH_PROGRESS completed=", completed, "/", total,
		" latest=", label)


func _audit_season(fixtures: Array[Dictionary]) -> Dictionary:
	var errors: Array[String] = []
	var completed := 0
	var goals := 0
	var home_goals := 0
	var away_goals := 0
	var scoreless := 0
	var six_plus := 0
	var max_match_goals := 0
	var max_team_goals := 0
	var player_record_rows := 0
	var total_duration_ms: int = 0
	var total_shots := 0
	var total_shots_on_target := 0
	var total_xg := 0.0
	var match_rows: Array = []
	var match_ids: Dictionary = {}
	for fixture in fixtures:
		var fixture_id := str(fixture.get("fixture_id", ""))
		if match_ids.has(fixture_id):
			errors.append("duplicate fixture ID " + fixture_id)
			continue
		match_ids[fixture_id] = true
		var saved_fixture := SeasonSchedule.get_fixture(fixture_id)
		if str(saved_fixture.get("status", "")) != "completed":
			errors.append("fixture not completed " + fixture_id)
		var record := PlayerCareerStats.get_match_record(fixture_id)
		if record.is_empty():
			errors.append("missing match record " + fixture_id)
			continue
		completed += 1
		var hs := int(record.get("home_score", -1))
		var ascore := int(record.get("away_score", -1))
		var duration := int(record.get("duration_ms", 0))
		if hs < 0 or ascore < 0:
			errors.append("negative or missing score " + fixture_id)
		if duration < EXPECTED_MIN_DURATION_MS:
			errors.append("match duration shorter than 90 simulated minutes " + fixture_id + " duration_ms=" + str(duration))
		total_duration_ms += duration
		home_goals += maxi(0, hs)
		away_goals += maxi(0, ascore)
		goals += maxi(0, hs) + maxi(0, ascore)
		var match_goal_total := maxi(0, hs) + maxi(0, ascore)
		max_match_goals = maxi(max_match_goals, match_goal_total)
		max_team_goals = maxi(max_team_goals, maxi(hs, ascore))
		if match_goal_total == 0:
			scoreless += 1
		if match_goal_total >= 6:
			six_plus += 1
		var players: Variant = record.get("players", [])
		if not players is Array or players.size() < 22:
			errors.append("player match records fewer than 22 " + fixture_id)
			players = [] if not players is Array else players
		var seen_players: Dictionary = {}
		var home_player_goals := 0
		var away_player_goals := 0
		var home_own_goals := 0
		var away_own_goals := 0
		var home_shots := 0
		var away_shots := 0
		var home_on_target := 0
		var away_on_target := 0
		var home_xg := 0.0
		var away_xg := 0.0
		for player_value in players:
			if not player_value is Dictionary:
				errors.append("invalid player record " + fixture_id)
				continue
			var player: Dictionary = player_value
			var native_id := int(player.get("native_id", 0))
			if native_id <= 0 or seen_players.has(str(native_id)):
				errors.append("invalid/duplicate native_id in " + fixture_id + ": " + str(native_id))
			else:
				seen_players[str(native_id)] = true
			player_record_rows += 1
			var team_id := str(player.get("team_club_id", ""))
			if team_id == str(fixture.get("home_club_id", "")):
				home_player_goals += int(player.get("goals", 0))
				home_own_goals += int(player.get("own_goals", 0))
				home_shots += int(player.get("shots_total", 0))
				home_on_target += int(player.get("shots_on_target", 0))
				home_xg += float(player.get("xg", 0.0))
			elif team_id == str(fixture.get("away_club_id", "")):
				away_player_goals += int(player.get("goals", 0))
				away_own_goals += int(player.get("own_goals", 0))
				away_shots += int(player.get("shots_total", 0))
				away_on_target += int(player.get("shots_on_target", 0))
				away_xg += float(player.get("xg", 0.0))
			else:
				errors.append("player team does not match fixture " + fixture_id)
		if home_player_goals + away_own_goals != hs or away_player_goals + home_own_goals != ascore:
			errors.append("goal accounting mismatch " + fixture_id + " score=" + str(hs) + "-" + str(ascore)
				+ " player_goals=" + str(home_player_goals) + "-" + str(away_player_goals)
				+ " own_goals=" + str(home_own_goals) + "-" + str(away_own_goals))
		total_shots += home_shots + away_shots
		total_shots_on_target += home_on_target + away_on_target
		total_xg += home_xg + away_xg
		var substitutions: Variant = record.get("substitutions", [])
		if not substitutions is Array:
			errors.append("substitution payload invalid " + fixture_id)
		match_rows.append({
			"fixture_id": fixture_id,
			"date": str(fixture.get("date", "")),
			"competition_id": str(fixture.get("competition_id", "")),
			"round_number": int(fixture.get("round_number", 0)),
			"home_club_id": str(fixture.get("home_club_id", "")),
			"away_club_id": str(fixture.get("away_club_id", "")),
			"home_score": hs,
			"away_score": ascore,
			"duration_ms": duration,
			"home_shots": home_shots,
			"home_on_target": home_on_target,
			"home_xg": home_xg,
			"away_shots": away_shots,
			"away_on_target": away_on_target,
			"away_xg": away_xg,
			"player_record_count": players.size(),
			"substitution_count": substitutions.size() if substitutions is Array else 0
		})
	if PlayerCareerStats.matches.size() != EXPECTED_TOTAL_FIXTURES:
		errors.append("saved match record count expected=546 actual=" + str(PlayerCareerStats.matches.size()))
	var standings_by_league: Dictionary = {}
	for league in ["K1", "K2"]:
		var table := LeagueStandings.get_table(2027, league)
		standings_by_league[league] = table
		if table.size() != 14:
			errors.append(league + " standings team count expected=14 actual=" + str(table.size()))
		for row in table:
			if int(row.get("played", 0)) != EXPECTED_MATCHES_PER_TEAM:
				errors.append(league + " matches played mismatch club=" + str(row.get("club_id", "")) + " played=" + str(row.get("played", 0)))
			if int(row.get("won", 0)) + int(row.get("drawn", 0)) + int(row.get("lost", 0)) != int(row.get("played", 0)):
				errors.append(league + " W/D/L mismatch club=" + str(row.get("club_id", "")))
	return {
		"valid": errors.is_empty(),
		"error": " | ".join(errors.slice(0, 20)),
		"errors": errors,
		"completed_fixtures": completed,
		"total_goals": goals,
		"home_goals": home_goals,
		"away_goals": away_goals,
		"average_goals_per_match": float(goals) / float(maxi(1, completed)),
		"scoreless_matches": scoreless,
		"matches_with_six_or_more_goals": six_plus,
		"max_goals_in_match": max_match_goals,
		"max_goals_by_one_team": max_team_goals,
		"player_match_record_rows": player_record_rows,
		"total_shots": total_shots,
		"total_shots_on_target": total_shots_on_target,
		"total_xg": total_xg,
		"average_shots_per_match": float(total_shots) / float(maxi(1, completed)),
		"average_shots_on_target_per_match": float(total_shots_on_target) / float(maxi(1, completed)),
		"average_duration_ms": int(total_duration_ms / maxi(1, completed)),
		"match_rows": match_rows,
		"standings": standings_by_league
	}


func _export_reports(fixtures: Array[Dictionary], audit: Dictionary) -> bool:
	var match_headers := ["fixture_id", "date", "competition_id", "round_number", "home_club_id", "away_club_id",
		"home_score", "away_score", "duration_ms", "home_shots", "home_on_target", "home_xg",
		"away_shots", "away_on_target", "away_xg", "player_record_count", "substitution_count"]
	var match_rows: Array = []
	for row in audit["match_rows"]:
		match_rows.append([row["fixture_id"], row["date"], row["competition_id"], row["round_number"],
			row["home_club_id"], row["away_club_id"], row["home_score"], row["away_score"],
			row["duration_ms"], row["home_shots"], row["home_on_target"], row["home_xg"],
			row["away_shots"], row["away_on_target"], row["away_xg"],
			row["player_record_count"], row["substitution_count"]])
	if not _write_csv(_output_dir.path_join("match_results.csv"), match_headers, match_rows):
		return false

	var standings_headers := ["league", "position", "club_id", "club_name", "played", "won", "drawn", "lost",
		"goals_for", "goals_against", "goal_difference", "points"]
	var standings_rows: Array = []
	for league in ["K1", "K2"]:
		for row in audit["standings"][league]:
			standings_rows.append([league, row.get("position", 0), row.get("club_id", ""), row.get("club_name", ""),
				row.get("played", 0), row.get("won", 0), row.get("drawn", 0), row.get("lost", 0),
				row.get("goals_for", 0), row.get("goals_against", 0), row.get("goal_difference", 0), row.get("points", 0)])
	if not _write_csv(_output_dir.path_join("league_standings.csv"), standings_headers, standings_rows):
		return false

	var player_headers := ["native_id", "player_id", "name", "club_id", "position", "matches_played", "minutes_played",
		"goals", "assists", "own_goals", "shots_total", "shots_on_target", "xg", "average_match_rating",
		"passes_attempted", "passes_completed", "tackles", "interceptions", "saves", "yellow_cards", "red_cards"]
	var player_rows: Array = []
	var exported_ids: Dictionary = {}
	for player in TestDatabase.players:
		var native_id := int(player.get("native_id", 0))
		var stats := PlayerCareerStats.get_player_season_stats(native_id, 2027)
		if int(stats.get("matches_played", 0)) <= 0:
			continue
		exported_ids[str(native_id)] = true
		player_rows.append(_player_stats_row(native_id, str(player.get("player_id", "")),
			TestDatabase.get_player_display_name(player), str(player.get("club_id", "")),
			str(player.get("position", "")), stats))
	var career := CareerProfile.get_profile()
	var career_id := int(career.get("native_id", 0))
	if career_id > 0 and not exported_ids.has(str(career_id)):
		var career_stats := PlayerCareerStats.get_player_season_stats(career_id, 2027)
		if int(career_stats.get("matches_played", 0)) > 0:
			player_rows.append(_player_stats_row(career_id, "CAREER_" + str(career_id),
				str(career.get("name", "Career Player")), str(career.get("club_id", "")),
				str(career.get("position", "")), career_stats))
	if not _write_csv(_output_dir.path_join("player_season_stats.csv"), player_headers, player_rows):
		return false
	return true


func _player_stats_row(native_id: int, player_id: String, player_name: String, club_id: String,
		position: String, stats: Dictionary) -> Array:
	return [native_id, player_id, player_name, club_id, position, stats.get("matches_played", 0),
		stats.get("minutes_played", 0), stats.get("goals", 0), stats.get("assists", 0),
		stats.get("own_goals", 0), stats.get("shots_total", 0), stats.get("shots_on_target", 0),
		stats.get("xg", 0.0), stats.get("average_match_rating", 0.0), stats.get("passes_attempted", 0),
		stats.get("passes_completed", 0), stats.get("tackles", 0), stats.get("interceptions", 0),
		stats.get("saves", 0), stats.get("yellow_cards", 0), stats.get("red_cards", 0)]


func _write_csv(path: String, headers: Array, rows: Array) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[Season1] REPORT_WRITE_FAILED path=" + path + " error=" + error_string(FileAccess.get_open_error()))
		return false
	var lines: Array[String] = [_csv_row(headers)]
	for row in rows:
		lines.append(_csv_row(row))
	file.store_string("\n".join(lines) + "\n")
	file.close()
	print("[Season1] REPORT_WRITTEN path=", path, " rows=", rows.size())
	return true


func _csv_row(values: Array) -> String:
	var cells: Array[String] = []
	for value in values:
		var cell := str(value).replace("\"", "\"\"")
		cells.append("\"" + cell + "\"")
	return ",".join(cells)


func _write_summary(audit: Dictionary, simulation: Dictionary) -> void:
	var summary := {
		"schema_version": 1,
		"season": 2027,
		"simulation_engine": "Open Football",
		"match_clock_mode": "release build; 45 simulated minutes per half; no wall-clock wait",
		"fixture_calendar": "2027 provisional dates based on 2026 K League cadence",
		"player_condition_progression": false,
		"target_date": TARGET_DATE,
		"run_id": _run_id,
		"simulation": simulation,
		"completed_fixtures": audit.get("completed_fixtures", 0),
		"expected_fixtures": EXPECTED_TOTAL_FIXTURES,
		"total_goals": audit.get("total_goals", 0),
		"home_goals": audit.get("home_goals", 0),
		"away_goals": audit.get("away_goals", 0),
		"average_goals_per_match": audit.get("average_goals_per_match", 0.0),
		"scoreless_matches": audit.get("scoreless_matches", 0),
		"matches_with_six_or_more_goals": audit.get("matches_with_six_or_more_goals", 0),
		"max_goals_in_match": audit.get("max_goals_in_match", 0),
		"max_goals_by_one_team": audit.get("max_goals_by_one_team", 0),
		"player_match_record_rows": audit.get("player_match_record_rows", 0),
		"total_shots": audit.get("total_shots", 0),
		"total_shots_on_target": audit.get("total_shots_on_target", 0),
		"total_xg": audit.get("total_xg", 0.0),
		"average_shots_per_match": audit.get("average_shots_per_match", 0.0),
		"average_shots_on_target_per_match": audit.get("average_shots_on_target_per_match", 0.0),
		"average_duration_ms": audit.get("average_duration_ms", 0),
		"data_integrity_valid": audit.get("valid", false),
		"data_integrity_errors": audit.get("errors", [])
	}
	var path := _output_dir.path_join("summary.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[Season1] SUMMARY_WRITE_FAILED path=" + path)
		return
	file.store_string(JSON.stringify(summary, "\t"))
	file.close()


func _min_fixture_date(fixtures: Array[Dictionary]) -> String:
	var value := "9999-99-99"
	for fixture in fixtures:
		var date := str(fixture.get("date", ""))
		if not date.is_empty() and date < value:
			value = date
	return value


func _max_fixture_date(fixtures: Array[Dictionary]) -> String:
	var value := ""
	for fixture in fixtures:
		var date := str(fixture.get("date", ""))
		if date > value:
			value = date
	return value


func _run_single_fixture_smoke(runtime: Object, fixture: Dictionary) -> bool:
	var fixture_id := str(fixture.get("fixture_id", ""))
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	var state_payload_json := PlayerCareerState.get_native_state_payload([home_id, away_id])
	var state_payload: Variant = JSON.parse_string(state_payload_json)
	if not state_payload is Dictionary or state_payload.is_empty():
		_fail("SINGLE_FIXTURE_SMOKE", "invalid player state payload for " + fixture_id)
		return false
	var career: Variant = state_payload.get("__career_player", {})
	if not career is Dictionary or int(career.get("native_id", 0)) <= 0:
		_fail("SINGLE_FIXTURE_SMOKE", "career player metadata missing from payload for " + fixture_id)
		return false
	var batch_fixture := [{
		"fixture_id": fixture_id,
		"date": str(fixture.get("date", "")),
		"home_club_id": home_id,
		"away_club_id": away_id
	}]
	print("[Season1Smoke] [25%] STAGE=NATIVE_SINGLE_FIXTURE fixture=", fixture_id,
		" career_native_id=", career.get("native_id"))
	print("[Season1Smoke] [30%] NATIVE_BATCH_CALL_BEGIN fixture=", fixture_id,
		" payload_bytes=", state_payload_json.to_utf8_buffer().size())
	var native_call_started_ms := Time.get_ticks_msec()
	var raw := str(runtime.call("simulate_fixture_batch_match_data",
		JSON.stringify(batch_fixture), state_payload_json))
	print("[Season1Smoke] [35%] NATIVE_BATCH_CALL_RETURN fixture=", fixture_id,
		" elapsed_ms=", Time.get_ticks_msec() - native_call_started_ms,
		" response_bytes=", raw.to_utf8_buffer().size())
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "BATCH_MATCH_DATA_OK":
		_fail("SINGLE_FIXTURE_SMOKE", "native batch call failed: " + raw.left(1200))
		return false
	var rows: Variant = parsed.get("results", [])
	if not rows is Array or rows.size() != 1 or not rows[0] is Dictionary:
		_fail("SINGLE_FIXTURE_SMOKE", "native batch result count mismatch")
		return false
	var row: Dictionary = rows[0]
	if row.has("error"):
		_fail("SINGLE_FIXTURE_SMOKE", "fixture failed: " + str(row.get("error", "")))
		return false
	var match_data: Variant = row.get("match_data", {})
	if not match_data is Dictionary or str(match_data.get("status", "")) != "MATCH_DATA_OK":
		_fail("SINGLE_FIXTURE_SMOKE", "invalid match data payload")
		return false
	var duration := int(match_data.get("duration_ms", 0))
	if duration < EXPECTED_MIN_DURATION_MS:
		_fail("SINGLE_FIXTURE_SMOKE", "match duration below 90 simulated minutes: " + str(duration))
		return false
	var metadata: Variant = match_data.get("players", [])
	var player_stats: Variant = match_data.get("player_match_stats", [])
	if not metadata is Array or metadata.size() != 36:
		_fail("SINGLE_FIXTURE_SMOKE", "player metadata count expected=36 actual=" + str(metadata.size() if metadata is Array else -1))
		return false
	if not player_stats is Array or player_stats.size() != 36:
		_fail("SINGLE_FIXTURE_SMOKE", "player match stat count expected=36 actual=" + str(player_stats.size() if player_stats is Array else -1))
		return false
	var seen_native_ids: Dictionary = {}
	for player in metadata:
		if not player is Dictionary:
			_fail("SINGLE_FIXTURE_SMOKE", "player metadata row is not an object")
			return false
		var native_id := int(player.get("native_id", 0))
		if native_id <= 0 or seen_native_ids.has(native_id):
			_fail("SINGLE_FIXTURE_SMOKE", "invalid or duplicate player metadata native_id=" + str(native_id))
			return false
		seen_native_ids[native_id] = true
	var career_found := seen_native_ids.has(int(career.get("native_id", 0)))
	if not career_found:
		_fail("SINGLE_FIXTURE_SMOKE", "career player missing from native metadata result")
		return false
	var career_stats_found := false
	for player_record in player_stats:
		if player_record is Dictionary and int(player_record.get("native_id", 0)) == int(career.get("native_id", 0)):
			career_stats_found = true
			break
	if not career_stats_found:
		_fail("SINGLE_FIXTURE_SMOKE", "career player missing from native match stats result")
		return false
	print("[Season1Smoke] [100%] PASS fixture=", fixture_id,
		" duration_ms=", duration,
		" metadata_players=", metadata.size(),
		" stat_players=", player_stats.size(),
		" career_native_id=", career.get("native_id"),
		" career_metadata_found=true career_stats_found=true recording=false")
	return true


func _fail(stage: String, cause: String) -> void:
	push_error("[Season1] SEASON1_FAILED STAGE=" + stage + " EXIT_CODE=1 CAUSE=" + cause)
	print("[Season1] SEASON1_FAILED STAGE=", stage, " EXIT_CODE=1 CAUSE=", cause)
	get_tree().quit(1)
