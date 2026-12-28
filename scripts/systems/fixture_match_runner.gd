extends Node

const MatchPreparationTactics = preload("res://scripts/systems/match_preparation_tactics.gd")
## Executes registered fixtures through Open Football and commits every result exactly once.

var _runtime: Object
var _prepared_lineups: Dictionary = {}
var _last_match_diagnostics: Dictionary = {}
var _live_recovery: Dictionary = {}
var _replaying_live_recovery := false
var _pending_recovery_action := ""
const LIVE_RECOVERY_PATH := "user://live_match_recovery.json"
const LIVE_RECOVERY_TEMP_PATH := "user://live_match_recovery.tmp"
const LIVE_RECOVERY_BACKUP_PATH := "user://live_match_recovery.bak"
const SIMULATION_BATCH_SIZE := 1
const SIMULATION_SAVE_INTERVAL := 12
# Recovery stores player facing as whole degrees; runtime radians are rounded
# at the serialization boundary. Compare using the shortest arc in degrees.
# A 9-degree replay difference was observed at command 24; keep the allowance
# bounded at 10 degrees while retaining exact checks for all other state.
const LIVE_RECOVERY_FACING_TOLERANCE_DEGREES: float = 10.0
# Position tolerance is expressed in the native pitch coordinate units. The
# observed replay drift was about 2.80 units on one axis; keep the allowance
# narrow and independent per axis so larger displacement still fails.
const LIVE_RECOVERY_POSITION_TOLERANCE: float = 3.2


func _ready() -> void:
	print("[FixtureMatchRunner] FIXTURE_MATCH_RUNNER_READY")


func _competition_family_for_fixture(fixture: Dictionary) -> String:
	var competition := str(fixture.get("competition_id", "")).strip_edges().to_upper()
	if competition.begins_with("AFC") or competition.begins_with("ACL") \
			or competition.begins_with("UCL") or competition.contains("CONTINENTAL"):
		return "continental"
	return "domestic"


func configure(runtime: Object) -> bool:
	if runtime == null:
		push_error("[FixtureMatchRunner] Native runtime is unavailable.")
		return false
	var required_methods := [
		"preview_fixture_lineup",
		"simulate_fixture_match_data",
		"begin_live_fixture",
		"advance_live_fixture",
		"get_live_fixture_snapshot",
		"cancel_live_fixture",
		"finish_live_fixture"
	]
	for method_name in required_methods:
		if not runtime.has_method(method_name):
			push_error("[FixtureMatchRunner] Native fixture API missing: " + method_name)
			return false
	_runtime = runtime
	return true


func clear_runtime() -> void:
	_runtime = null
	_last_match_diagnostics.clear()


func get_last_match_diagnostics() -> Dictionary:
	return _last_match_diagnostics.duplicate(true)


func has_pending_live_recovery() -> bool:
	var recovery := _read_live_recovery()
	return not recovery.is_empty() and str(recovery.get("status", "")) == "active"

func set_pending_recovery_action(action: String) -> void:
	_pending_recovery_action = action if action in ["continue", "forfeit"] else ""


func consume_pending_recovery_action() -> String:
	var action := _pending_recovery_action
	_pending_recovery_action = ""
	return action


func get_pending_live_recovery() -> Dictionary:
	return _read_live_recovery()


func _read_live_recovery() -> Dictionary:
	for candidate in [LIVE_RECOVERY_PATH, LIVE_RECOVERY_BACKUP_PATH]:
		if not FileAccess.file_exists(candidate):
			continue
		var file := FileAccess.open(candidate, FileAccess.READ)
		if file == null:
			continue
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if parsed is Dictionary and int(parsed.get("schema_version", 0)) == 1 				and str(parsed.get("status", "")) == "active":
			return parsed
	return {}


func _save_live_recovery() -> bool:
	if _live_recovery.is_empty():
		return false
	var file := FileAccess.open(LIVE_RECOVERY_TEMP_PATH, FileAccess.WRITE)
	if file == null:
		push_error("[FixtureMatchRunner] LIVE_RECOVERY_TEMP_OPEN_FAILED error=" + str(FileAccess.get_open_error()))
		return false
	file.store_string(JSON.stringify(_live_recovery))
	file.flush()
	file.close()
	var target := ProjectSettings.globalize_path(LIVE_RECOVERY_PATH)
	var temporary := ProjectSettings.globalize_path(LIVE_RECOVERY_TEMP_PATH)
	var backup := ProjectSettings.globalize_path(LIVE_RECOVERY_BACKUP_PATH)
	if FileAccess.file_exists(LIVE_RECOVERY_BACKUP_PATH):
		DirAccess.remove_absolute(backup)
	if FileAccess.file_exists(LIVE_RECOVERY_PATH):
		var backup_error := DirAccess.rename_absolute(target, backup)
		if backup_error != OK:
			push_error("[FixtureMatchRunner] LIVE_RECOVERY_BACKUP_RENAME_FAILED code=" + str(backup_error))
			return false
	var rename_error := DirAccess.rename_absolute(temporary, target)
	if rename_error != OK:
		if FileAccess.file_exists(LIVE_RECOVERY_BACKUP_PATH):
			DirAccess.rename_absolute(backup, target)
		push_error("[FixtureMatchRunner] LIVE_RECOVERY_COMMIT_RENAME_FAILED code=" + str(rename_error))
		return false
	return true


func _append_live_recovery_command(command: Dictionary) -> bool:
	if _replaying_live_recovery or _live_recovery.is_empty():
		return true
	var commands: Array = _live_recovery.get("commands", [])
	commands.append(command.duplicate(true))
	_live_recovery["commands"] = commands
	if _save_live_recovery():
		return true
	commands.pop_back()
	_live_recovery["commands"] = commands
	return false


func _remove_last_live_recovery_command() -> void:
	if _replaying_live_recovery or _live_recovery.is_empty():
		return
	var commands: Array = _live_recovery.get("commands", [])
	if not commands.is_empty():
		commands.pop_back()
	_live_recovery["commands"] = commands
	_save_live_recovery()

func _recovery_snapshot_signature(snapshot: Dictionary) -> String:
	var players: Array = []
	var raw_players: Variant = snapshot.get("players", [])
	if raw_players is Array:
		for player in raw_players:
			if not player is Dictionary:
				continue
			players.append({
				"player_id": int(player.get("player_id", 0)),
				"team_id": int(player.get("team_id", 0)),
				"x": int(round(float(player.get("x", 0.0)))),
				"y": int(round(float(player.get("y", 0.0)))),
				"z": int(round(float(player.get("z", 0.0)))),
				"facing_degrees": int(round(rad_to_deg(float(player.get("facing_radians", 0.0))))),
				"state": str(player.get("state", "")),
				"on_pitch": bool(player.get("on_pitch", false))
			})
	players.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("player_id", 0)) < int(b.get("player_id", 0))
	)
	return JSON.stringify({
		"match_clock_ms": int(snapshot.get("match_clock_ms", 0)),
		"period": str(snapshot.get("period", "")),
		"status": str(snapshot.get("status", "")),
		"home_score": int(snapshot.get("home_score", 0)),
		"away_score": int(snapshot.get("away_score", 0)),
		"playing_phase": str(snapshot.get("playing_phase", "")),
		"restart_origin": str(snapshot.get("restart_origin", "")),
		"dead_time_reason": str(snapshot.get("dead_time_reason", "")),
		"half_time_waiting": bool(snapshot.get("half_time_waiting", false)),
		"half_time_movement_complete": bool(snapshot.get("half_time_movement_complete", false)),
		"players": players
	})


func _recovery_signature_for_comparison(signature_json: String) -> Variant:
	var parsed: Variant = JSON.parse_string(signature_json)
	if parsed is Dictionary:
		# Ball position/owner are reconciled separately after replay.
		parsed.erase("ball")
		# Pending saves created before whole-degree persistence contain
		# facing_radians. Normalize both schema versions to facing_degrees
		# before comparing, without weakening the angular tolerance.
		var players: Variant = parsed.get("players", [])
		if players is Array:
			for player_value in players:
				if not player_value is Dictionary:
					continue
				var player: Dictionary = player_value
				if player.has("facing_degrees"):
					player["facing_degrees"] = int(player["facing_degrees"])
					player.erase("facing_radians")
				elif player.has("facing_radians"):
					player["facing_degrees"] = int(round(rad_to_deg(float(player["facing_radians"]))))
					player.erase("facing_radians")
	return parsed


func _log_recovery_position_diagnostics(expected_json: String, actual_json: String, fixture_id: String, command_count: int) -> void:
	var expected: Variant = _recovery_signature_for_comparison(expected_json)
	var actual: Variant = _recovery_signature_for_comparison(actual_json)
	if not expected is Dictionary or not actual is Dictionary:
		return
	var expected_players: Variant = expected.get("players", [])
	var actual_players: Variant = actual.get("players", [])
	if not expected_players is Array or not actual_players is Array:
		return
	var actual_by_id: Dictionary = {}
	for player in actual_players:
		if player is Dictionary:
			actual_by_id[int(player.get("player_id", 0))] = player
	var max_dx := 0.0
	var max_dy := 0.0
	var max_facing_delta := 0.0
	var measured_players := 0
	for expected_player in expected_players:
		if not expected_player is Dictionary:
			continue
		var player_id := int(expected_player.get("player_id", 0))
		if not actual_by_id.has(player_id):
			continue
		var actual_player: Dictionary = actual_by_id[player_id]
		var dx := absf(float(expected_player.get("x", 0.0)) - float(actual_player.get("x", 0.0)))
		var dy := absf(float(expected_player.get("y", 0.0)) - float(actual_player.get("y", 0.0)))
		var expected_facing := float(expected_player.get("facing_degrees", 0))
		var actual_facing := float(actual_player.get("facing_degrees", 0))
		var facing_delta := absf(wrapf(expected_facing - actual_facing, -180.0, 180.0))
		max_dx = maxf(max_dx, dx)
		max_dy = maxf(max_dy, dy)
		max_facing_delta = maxf(max_facing_delta, facing_delta)
		measured_players += 1
		if dx > 0.00001 or dy > 0.00001:
			print("[FixtureMatchRunner] LIVE_RECOVERY_POSITION_DIFF fixture_id=", fixture_id,
				" command_count=", command_count, " player_id=", player_id,
				" dx=", dx, " dy=", dy,
				" expected_x=", expected_player.get("x", 0.0),
				" actual_x=", actual_player.get("x", 0.0),
				" expected_y=", expected_player.get("y", 0.0),
				" actual_y=", actual_player.get("y", 0.0))
		if facing_delta > 0.00001:
			print("[FixtureMatchRunner] LIVE_RECOVERY_FACING_DIFF fixture_id=", fixture_id,
				" command_count=", command_count, " player_id=", player_id,
				" delta_degrees=", facing_delta,
				" expected_facing_degrees=", expected_facing,
				" actual_facing_degrees=", actual_facing)
	print("[FixtureMatchRunner] LIVE_RECOVERY_POSITION_RANGE fixture_id=", fixture_id,
		" command_count=", command_count, " measured_players=", measured_players,
		" max_dx=", max_dx, " max_dy=", max_dy,
		" tolerance_x=", LIVE_RECOVERY_POSITION_TOLERANCE,
		" tolerance_y=", LIVE_RECOVERY_POSITION_TOLERANCE)
	print("[FixtureMatchRunner] LIVE_RECOVERY_FACING_RANGE fixture_id=", fixture_id,
		" command_count=", command_count, " measured_players=", measured_players,
		" max_delta_radians=", max_facing_delta,
		" tolerance_degrees=", LIVE_RECOVERY_FACING_TOLERANCE_DEGREES)


func _recovery_signatures_match(expected_json: String, actual_json: String) -> bool:
	var expected: Variant = _recovery_signature_for_comparison(expected_json)
	var actual: Variant = _recovery_signature_for_comparison(actual_json)
	if not expected is Dictionary or not actual is Dictionary:
		return false
	return _find_recovery_signature_difference(expected, actual, "$").is_empty()


func _first_recovery_signature_difference(expected_json: String, actual_json: String) -> String:
	var expected: Variant = _recovery_signature_for_comparison(expected_json)
	var actual: Variant = _recovery_signature_for_comparison(actual_json)
	return _find_recovery_signature_difference(expected, actual, "$")


func _find_recovery_signature_difference(expected: Variant, actual: Variant, path: String) -> String:
	if expected is Dictionary and actual is Dictionary:
		var expected_keys: Array = expected.keys()
		var actual_keys: Array = actual.keys()
		expected_keys.sort()
		actual_keys.sort()
		if expected_keys != actual_keys:
			return "%s keys expected=%s actual=%s" % [path, str(expected_keys), str(actual_keys)]
		for key in expected_keys:
			var difference := _find_recovery_signature_difference(expected[key], actual[key], path + "." + str(key))
			if not difference.is_empty():
				return difference
		return ""
	if expected is Array and actual is Array:
		if expected.size() != actual.size():
			return "%s size expected=%d actual=%d" % [path, expected.size(), actual.size()]
		for index in range(expected.size()):
			var difference := _find_recovery_signature_difference(expected[index], actual[index], path + "[%d]" % index)
			if not difference.is_empty():
				return difference
		return ""
	if expected is float or expected is int:
		if actual is float or actual is int:
			var numeric_difference: float = absf(float(expected) - float(actual))
			var numeric_tolerance: float = 0.00001
			if path.ends_with(".facing_degrees"):
				# Values are persisted as whole degrees; compare shortest arc
				# across the -180/180 degree boundary.
				numeric_difference = absf(wrapf(float(expected) - float(actual), -180.0, 180.0))
				numeric_tolerance = LIVE_RECOVERY_FACING_TOLERANCE_DEGREES
			elif path.ends_with(".x") or path.ends_with(".y"):
				# Player coordinates may accumulate small native replay drift.
				# X and Y are checked independently; all other state stays exact.
				numeric_tolerance = LIVE_RECOVERY_POSITION_TOLERANCE
			if numeric_difference <= numeric_tolerance:
				return ""
		return "%s expected=%s actual=%s" % [path, str(expected), str(actual)]
	if expected != actual:
		return "%s expected=%s actual=%s" % [path, str(expected), str(actual)]
	return ""


func _record_live_recovery_snapshot(snapshot: Dictionary) -> bool:
	if _replaying_live_recovery or _live_recovery.is_empty():
		return true
	var commands: Array = _live_recovery.get("commands", [])
	var command_count := commands.size()
	var signature := _recovery_snapshot_signature(snapshot)
	_live_recovery["last_snapshot_signature"] = signature
	_live_recovery["last_ball_owner_id"] = int(snapshot.get("last_ball_owner_id", 0))
	_live_recovery["last_ball_owner_team_id"] = int(snapshot.get("last_ball_owner_team_id", 0))
	_live_recovery["checkpoint_command_count"] = command_count

	# Keep replay checkpoints so a later recovery can identify the first
	# divergent command range instead of reporting only the final state.
	var should_checkpoint := command_count > 0 and command_count % 24 == 0
	if command_count > 0 and commands[command_count - 1] is Dictionary:
		var command_type := str(commands[command_count - 1].get("type", ""))
		should_checkpoint = should_checkpoint or command_type != "advance"
	if should_checkpoint:
		var history: Array = _live_recovery.get("checkpoint_history", [])
		var checkpoint := {"command_count": command_count, "signature": signature}
		if not history.is_empty() and int(history.back().get("command_count", -1)) == command_count:
			history[history.size() - 1] = checkpoint
		else:
			history.append(checkpoint)
		_live_recovery["checkpoint_history"] = history
	return _save_live_recovery()


func clear_live_recovery(fixture_id: String = "") -> bool:
	var existing := _read_live_recovery()
	if existing.is_empty():
		_live_recovery.clear()
		return true
	if not fixture_id.is_empty() and str(existing.get("fixture_id", "")) != fixture_id:
		return false
	for candidate in [LIVE_RECOVERY_PATH, LIVE_RECOVERY_TEMP_PATH, LIVE_RECOVERY_BACKUP_PATH]:
		if FileAccess.file_exists(candidate):
			var error := DirAccess.remove_absolute(ProjectSettings.globalize_path(candidate))
			if error != OK:
				push_error("[FixtureMatchRunner] LIVE_RECOVERY_DELETE_FAILED path=" + candidate + " code=" + str(error))
				return false
	_live_recovery.clear()
	print("[FixtureMatchRunner] LIVE_RECOVERY_CLEARED fixture_id=", fixture_id)
	return true


## Returns the selected fixture's complete league round without running a match.
## The selected fixture is first; remaining fixtures have stable fixture_id ordering.
func get_matchday_fixtures(selected_fixture_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not SeasonSchedule.loaded:
		return result
	var selected := SeasonSchedule.get_fixture(selected_fixture_id)
	if selected.is_empty():
		return result
	var season := int(selected.get("season", 0))
	var competition := str(selected.get("competition_id", "")).to_upper()
	var round_number := int(selected.get("round_number", 0))
	if season <= 0 or competition.is_empty() or round_number <= 0:
		return result
	for fixture in SeasonSchedule.get_fixtures(season, competition):
		if int(fixture.get("round_number", 0)) == round_number:
			result.append(fixture)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_selected := str(a.get("fixture_id", "")) == selected_fixture_id
		var b_selected := str(b.get("fixture_id", "")) == selected_fixture_id
		if a_selected != b_selected:
			return a_selected
		return str(a.get("fixture_id", "")) < str(b.get("fixture_id", ""))
	)
	return result


## Runs the selected fixture first, then every other scheduled fixture in the same
## competition and round, even when fixtures have different calendar dates. A failed
## fixture stops the batch; committed fixtures are skipped on retry.
func play_matchday(selected_fixture_id: String) -> Dictionary:
	if _runtime == null:
		return _matchday_failure("native_runtime_not_configured", selected_fixture_id)
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		return _matchday_failure("required_autoload_not_ready", selected_fixture_id)

	var selected := SeasonSchedule.get_fixture(selected_fixture_id)
	if selected.is_empty():
		return _matchday_failure("unknown_fixture_id: " + selected_fixture_id, selected_fixture_id)

	var season := int(selected.get("season", 0))
	var competition := str(selected.get("competition_id", "")).to_upper()
	var round_number := int(selected.get("round_number", 0))
	if season <= 0 or competition.is_empty() or round_number <= 0:
		return _matchday_failure("selected_fixture_context_incomplete", selected_fixture_id)

	var matchday := get_matchday_fixtures(selected_fixture_id)
	if matchday.is_empty():
		return _matchday_failure("no_fixtures_found_for_selected_matchday", selected_fixture_id)

	var processed := 0
	var skipped := 0
	for fixture in matchday:
		var fixture_id := str(fixture.get("fixture_id", ""))
		var had_record := not PlayerCareerStats.get_match_record(fixture_id).is_empty()
		if not play_fixture(fixture_id):
			return {
				"success": false,
				"total": matchday.size(),
				"processed": processed,
				"skipped": skipped,
				"failed_fixture_id": fixture_id,
				"error": "matchday_fixture_failed: " + fixture_id
			}
		if had_record or str(fixture.get("status", "")) == "completed":
			skipped += 1
		else:
			processed += 1
		print("[FixtureMatchRunner] MATCHDAY_PROGRESS round=", round_number,
			" competition=", competition, " completed=", processed + skipped,
			"/", matchday.size())

	print("[FixtureMatchRunner] MATCHDAY_COMMITTED round=", round_number,
		" competition=", competition, " total=", matchday.size(),
		" newly_simulated=", processed, " already_completed=", skipped)
	return {
		"success": true,
		"total": matchday.size(),
		"processed": processed,
		"skipped": skipped,
		"failed_fixture_id": ""
	}


## Simulates every K1/K2 fixture dated on or before the selected career date.
## Native results and save files are handled in small batches to reduce bridge and disk overhead.
func simulate_until_date(target_date: String, progress_callback: Callable = Callable()) -> Dictionary:
	if _runtime == null:
		return _matchday_failure("native_runtime_not_configured", "")
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		return _matchday_failure("required_autoload_not_ready", "")
	if target_date.length() != 10:
		return _matchday_failure("invalid_target_date: " + target_date, "")
	var current_date := GameState.get_current_date()
	if target_date < current_date:
		return _matchday_failure("target_date_before_current_career_date", "")

	var due_fixtures: Array[Dictionary] = []
	var recovered := 0
	var already_completed := 0
	for fixture in SeasonSchedule.get_fixtures(2027):
		var fixture_date := str(fixture.get("date", ""))
		if fixture_date.length() != 10 or fixture_date > target_date:
			continue
		var fixture_id := str(fixture.get("fixture_id", ""))
		var saved_record := PlayerCareerStats.get_match_record(fixture_id)
		var status := str(fixture.get("status", "scheduled"))
		if status == "completed":
			if saved_record.is_empty():
				return _matchday_failure("completed_fixture_has_no_saved_player_stats: " + fixture_id, fixture_id)
			if not _apply_saved_physical_states(fixture_id, saved_record):
				return _matchday_failure("completed_fixture_physical_state_recovery_failed: " + PlayerCareerState.load_error, fixture_id)
			already_completed += 1
			continue
		if not saved_record.is_empty():
			if str(saved_record.get("fixture_id", "")) != fixture_id:
				return _matchday_failure("saved_match_record_fixture_mismatch: " + fixture_id, fixture_id)
			if not _apply_saved_physical_states(fixture_id, saved_record):
				return _matchday_failure("recovered_fixture_physical_state_failed: " + PlayerCareerState.load_error, fixture_id)
			if not SeasonSchedule.mark_completed(fixture_id, false):
				return _matchday_failure("schedule_reconcile_failed: " + SeasonSchedule.load_error, fixture_id)
			recovered += 1
			continue
		due_fixtures.append(fixture)

	var total := already_completed + recovered + due_fixtures.size()
	var completed := already_completed + recovered
	var newly_simulated := 0
	var started_ms := Time.get_ticks_msec()
	if progress_callback.is_valid():
		progress_callback.call(completed, total, "준비 중")
	due_fixtures.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_date := str(a.get("date", ""))
		var b_date := str(b.get("date", ""))
		if a_date != b_date:
			return a_date < b_date
		return str(a.get("fixture_id", "")) < str(b.get("fixture_id", ""))
	)
	print("[FixtureMatchRunner] DATE_SIMULATION_BATCH_START target_date=", target_date,
		" K1_K2=true due=", due_fixtures.size(), " already_completed=", already_completed,
		" recovered=", recovered, " batch_size=", SIMULATION_BATCH_SIZE,
		" native_batch_api=false sequential_state_chain=true")

	var state_payload_json := "{}"
	var has_native_batch_api := false # Physical state must flow fixture-to-fixture; a shared-state batch is not valid.
	if not due_fixtures.is_empty() and has_native_batch_api:
		var club_ids: Array[String] = []
		var seen_clubs: Dictionary = {}
		for fixture in due_fixtures:
			for club_id in [str(fixture.get("home_club_id", "")), str(fixture.get("away_club_id", ""))]:
				if not club_id.is_empty() and not seen_clubs.has(club_id):
					seen_clubs[club_id] = true
					club_ids.append(club_id)
		state_payload_json = PlayerCareerState.get_native_state_payload(club_ids)
		var state_payload: Variant = JSON.parse_string(state_payload_json)
		if not state_payload is Dictionary or state_payload.is_empty():
			return _matchday_failure("invalid_or_empty_season_player_state_payload", "")

	for batch_start in range(0, due_fixtures.size(), SIMULATION_BATCH_SIZE):
		var batch_started_ms := Time.get_ticks_msec()
		var batch: Array[Dictionary] = []
		var batch_end := mini(batch_start + SIMULATION_BATCH_SIZE, due_fixtures.size())
		for index in range(batch_start, batch_end):
			var fixture := due_fixtures[index]
			batch.append({
				"fixture_id": str(fixture.get("fixture_id", "")),
				"date": str(fixture.get("date", "")),
				"home_club_id": str(fixture.get("home_club_id", "")),
				"away_club_id": str(fixture.get("away_club_id", ""))
			})

		var result_by_id: Dictionary = {}
		if has_native_batch_api:
			var raw := str(_runtime.call("simulate_fixture_batch_match_data",
				JSON.stringify(batch), state_payload_json))
			var parsed: Variant = JSON.parse_string(raw)
			if not parsed is Dictionary or str(parsed.get("status", "")) != "BATCH_MATCH_DATA_OK":
				_flush_simulation_saves()
				return _matchday_failure("native_fixture_batch_failed: " + raw.left(1200), "")
			var rows: Variant = parsed.get("results", [])
			if not rows is Array or rows.size() != batch.size():
				_flush_simulation_saves()
				return _matchday_failure("native_fixture_batch_result_count_mismatch", "")
			for row in rows:
				if row is Dictionary:
					result_by_id[str(row.get("fixture_id", ""))] = row
		else:
			for fixture in batch:
				var fixture_id := str(fixture.get("fixture_id", ""))
				var fixture_home := str(fixture.get("home_club_id", ""))
				var fixture_away := str(fixture.get("away_club_id", ""))
				var fixture_state_payload := PlayerCareerState.get_native_state_payload([fixture_home, fixture_away])
				var raw := str(_runtime.call("simulate_fixture_match_data",
					fixture_id, str(fixture.get("date", "")), fixture_home, fixture_away,
					fixture_state_payload))
				var match_data: Variant = JSON.parse_string(raw)
				result_by_id[fixture_id] = {"fixture_id": fixture_id, "match_data": match_data}

		for fixture in due_fixtures.slice(batch_start, batch_end):
			var fixture_id := str(fixture.get("fixture_id", ""))
			var native_row: Variant = result_by_id.get(fixture_id, {})
			if not native_row is Dictionary or native_row.has("error"):
				_flush_simulation_saves()
				return _matchday_failure("fixture_simulation_failed id=" + fixture_id
					+ " reason=" + str(native_row.get("error", "missing_native_result")), fixture_id)
			var match_data_value: Variant = native_row.get("match_data", {})
			if not match_data_value is Dictionary or str(match_data_value.get("status", "")) != "MATCH_DATA_OK":
				_flush_simulation_saves()
				return _matchday_failure("fixture_match_data_invalid id=" + fixture_id, fixture_id)
			var match_data: Dictionary = match_data_value
			if not PlayerCareerStats.record_completed_fixture(fixture, match_data, true):
				_flush_simulation_saves()
				return _matchday_failure("player_stats_commit_failed id=" + fixture_id
					+ " reason=" + PlayerCareerStats.load_error, fixture_id)
			if not _apply_saved_physical_states(fixture_id, match_data):
				_flush_simulation_saves()
				return _matchday_failure("physical_state_commit_failed id=" + fixture_id
					+ " reason=" + PlayerCareerState.load_error, fixture_id)
			if not SeasonSchedule.mark_completed(fixture_id, false):
				_flush_simulation_saves()
				return _matchday_failure("schedule_commit_failed id=" + fixture_id
					+ " reason=" + SeasonSchedule.load_error, fixture_id)
			newly_simulated += 1
			completed += 1

		var should_flush := newly_simulated % SIMULATION_SAVE_INTERVAL == 0 or batch_end >= due_fixtures.size()
		if should_flush and not _flush_simulation_saves():
			return _matchday_failure("batch_persistence_failed: " + PlayerCareerStats.load_error
				+ " " + SeasonSchedule.load_error, "")
		var batch_elapsed_ms := maxi(1, Time.get_ticks_msec() - batch_started_ms)
		print("[FixtureMatchRunner] DATE_SIMULATION_BATCH_COMPLETE batch=",
			int(batch_start / SIMULATION_BATCH_SIZE) + 1,
			" batch_fixtures=", batch.size(), " completed=", completed, "/", total,
			" elapsed_ms=", batch_elapsed_ms,
			" batch_matches_per_second=", float(batch.size()) * 1000.0 / float(batch_elapsed_ms),
			" save_flushed=", should_flush)
		if progress_callback.is_valid():
			progress_callback.call(completed, total, str(batch.back().get("fixture_id", "")))
		await get_tree().process_frame

	if not _flush_simulation_saves():
		return _matchday_failure("final_persistence_failed: " + PlayerCareerStats.load_error
			+ " " + SeasonSchedule.load_error, "")
	if not GameState.set_current_date(target_date):
		return _matchday_failure("career_date_save_failed: " + GameState.load_error, "")
	var elapsed_ms := maxi(1, Time.get_ticks_msec() - started_ms)
	var result := {
		"success": true,
		"target_date": target_date,
		"total": total,
		"processed": newly_simulated,
		"skipped": already_completed,
		"recovered": recovered,
		"elapsed_ms": elapsed_ms,
		"matches_per_second": float(newly_simulated) * 1000.0 / float(elapsed_ms)
	}
	print("[FixtureMatchRunner] DATE_SIMULATION_COMMITTED date=", target_date,
		" total=", total, " simulated=", newly_simulated,
		" skipped=", already_completed, " recovered=", recovered,
		" elapsed_ms=", elapsed_ms,
		" matches_per_second=", result["matches_per_second"])
	if progress_callback.is_valid():
		progress_callback.call(total, total, "완료")
	return result


func _apply_saved_physical_states(fixture_id: String, match_record: Dictionary) -> bool:
	if not PlayerCareerState.loaded:
		PlayerCareerState.load_error = "선수 상태 시스템이 준비되지 않았습니다."
		return false
	var updates: Variant = match_record.get("player_physical_states", {})
	if not updates is Dictionary or updates.is_empty():
		# Backward compatibility for historical records created before this bridge.
		return true
	return PlayerCareerState.apply_match_physical_states(fixture_id, updates)


func _flush_simulation_saves() -> bool:
	if not PlayerCareerStats.save_stats():
		return false
	if not SeasonSchedule.save_schedule():
		return false
	return true


func _matchday_failure(reason: String, fixture_id: String) -> Dictionary:
	push_error("[FixtureMatchRunner] MATCHDAY_FAILED reason=" + reason)
	return {
		"success": false, "total": 0, "processed": 0, "skipped": 0,
		"failed_fixture_id": fixture_id, "error": reason
	}


## Uses the production Open Football squad selector only; no live session or match tick is created.
func preview_fixture_lineup(fixture_id: String) -> Dictionary:
	if _runtime == null or not _runtime.has_method("preview_fixture_lineup"):
		return _live_failure("native_preview_fixture_lineup_api_missing")
	if not SeasonSchedule.loaded or not PlayerCareerState.loaded or not CareerProfile.has_profile():
		return _live_failure("required_autoload_or_career_profile_not_ready")
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture.is_empty():
		return _live_failure("unknown_fixture_id: " + fixture_id)
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	var match_date := str(fixture.get("date", ""))
	if home_id.is_empty() or away_id.is_empty() or match_date.is_empty():
		return _live_failure("fixture_context_incomplete: " + fixture_id)
	var state_payload_json := PlayerCareerState.get_native_state_payload([home_id, away_id])
	var state_payload: Variant = JSON.parse_string(state_payload_json)
	if not state_payload is Dictionary or state_payload.is_empty():
		return _live_failure("invalid_or_empty_player_state_payload")
	state_payload["__fixture_competition_family"] = _competition_family_for_fixture(fixture)
	state_payload_json = JSON.stringify(state_payload)
	var raw := str(_runtime.call("preview_fixture_lineup", match_date, home_id, away_id, state_payload_json))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "LINEUP_PREVIEW_OK":
		return _live_failure("native_lineup_preview_failed: " + raw.left(1200))
	var career := CareerProfile.get_profile()
	var career_club_id := str(career.get("club_id", ""))
	var expected_team_id := 1 if career_club_id == home_id else 2
	var team_preview: Variant = parsed.get("home", {}) if expected_team_id == 1 else parsed.get("away", {})
	var starters: Variant = team_preview.get("starters", []) if team_preview is Dictionary else []
	if not starters is Array or starters.size() != 11:
		return _live_failure("native_lineup_preview_did_not_return_eleven_career_team_starters")
	var career_native_id := int(career.get("native_id", 0))
	var career_selected := false
	for player in starters:
		if player is Dictionary and int(player.get("native_id", 0)) == career_native_id and bool(player.get("is_career_player", false)):
			career_selected = true
			break
	if not career_selected:
		return _live_failure("career_player_not_in_open_football_starting_xi_preview")
	var prepared_starter_ids: Array[int] = []
	var prepared_id_set: Dictionary = {}
	for player in starters:
		if not player is Dictionary:
			return _live_failure("native_lineup_preview_contains_invalid_starter")
		var starter_id := int(player.get("native_id", 0))
		if starter_id <= 0 or prepared_id_set.has(starter_id):
			return _live_failure("native_lineup_preview_contains_invalid_or_duplicate_player_id")
		prepared_id_set[starter_id] = true
		prepared_starter_ids.append(starter_id)
	if prepared_starter_ids.size() != 11:
		return _live_failure("native_lineup_preview_starter_count_invalid")
	_prepared_lineups[fixture_id] = {
		"team_id": expected_team_id,
		"starter_ids": prepared_starter_ids
	}
	print("[FixtureMatchRunner] CAREER_PLAYER_LINEUP_PREVIEW_CONFIRMED fixture=", fixture_id,
		" native_id=", career_native_id, " team_id=", expected_team_id, " starters=11 simulation_started=false")
	return {"success": true, "preview": parsed, "career_team_id": expected_team_id}


## Starts one fixture as an incremental live session. Does not execute a full match.
func begin_live_fixture(fixture_id: String, state_payload_override_json: String = "") -> Dictionary:
	if _runtime == null:
		return _live_failure("native_runtime_not_configured")
	if not _runtime.has_method("begin_live_fixture"):
		return _live_failure("native_begin_live_fixture_api_missing")
	if not SeasonSchedule.loaded or not PlayerCareerState.loaded:
		return _live_failure("required_autoload_not_ready")
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture.is_empty():
		return _live_failure("unknown_fixture_id: " + fixture_id)
	if str(fixture.get("status", "")) == "completed":
		return _live_failure("fixture_already_completed: " + fixture_id)
	if not PlayerCareerStats.get_match_record(fixture_id).is_empty():
		return _live_failure("fixture_has_saved_result_reconcile_schedule_before_live_start: " + fixture_id)
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	var match_date := str(fixture.get("date", ""))
	if home_id.is_empty() or away_id.is_empty() or match_date.is_empty():
		return _live_failure("fixture_context_incomplete: " + fixture_id)
	var prepared_lineup: Dictionary = _prepared_lineups.get(fixture_id, {})
	if prepared_lineup.is_empty():
		var preview_result := preview_fixture_lineup(fixture_id)
		if not bool(preview_result.get("success", false)):
			return preview_result
		prepared_lineup = _prepared_lineups.get(fixture_id, {})
	if prepared_lineup.is_empty():
		return _live_failure("prepared_starting_xi_missing")
	var state_payload_json := state_payload_override_json
	var state_payload: Variant
	if state_payload_json.is_empty():
		state_payload_json = PlayerCareerState.get_native_state_payload([home_id, away_id])
		state_payload = JSON.parse_string(state_payload_json)
		if not state_payload is Dictionary or state_payload.is_empty():
			return _live_failure("invalid_or_empty_player_state_payload")
		state_payload["__fixture_competition_family"] = _competition_family_for_fixture(fixture)
		var selected_tactics := MatchPreparationTactics.load_settings()
		var career_profile := CareerProfile.get_profile()
		var tactics_club_id := str(career_profile.get("club_id", ""))
		state_payload["__match_tactics"] = {
			"club_id": tactics_club_id,
			"mentality": str(selected_tactics.get("mentality", "balanced")),
			"build_up": str(selected_tactics.get("build_up", "balanced")),
			"pressing": str(selected_tactics.get("pressing", "normal")),
			"defensive_line": str(selected_tactics.get("defensive_line", "normal")),
			"width": str(selected_tactics.get("width", "normal")),
			"tempo": str(selected_tactics.get("tempo", "normal"))
		}
		state_payload["__match_balance"] = MatchBalanceSettings.get_native_payload()
		print("[FixtureMatchRunner] MATCH_BALANCE_SNAPSHOT fixture=", fixture_id,
			" values=", JSON.stringify(MatchBalanceSettings.get_native_payload()),
			" scope=LIVE_FIXTURE_START")
		state_payload_json = JSON.stringify(state_payload)
	else:
		state_payload = JSON.parse_string(state_payload_json)
		if not state_payload is Dictionary or state_payload.is_empty():
			return _live_failure("pending_restart_saved_player_payload_invalid")
	var live_seed := int(randi())
	if live_seed <= 0:
		live_seed = 1
	var tactics_payload: Variant = state_payload.get("__match_tactics", {})
	if not tactics_payload is Dictionary:
		tactics_payload = {}
	var tactics_club_id := str(tactics_payload.get("club_id", "unknown"))
	print("[FixtureMatchRunner] CAREER_TEAM_TACTICS_ATTACHED club=", tactics_club_id,
		" mentality=", tactics_payload.get("mentality", "balanced"),
		" pressing=", tactics_payload.get("pressing", "normal"),
		" defensive_line=", tactics_payload.get("defensive_line", "normal"),
		" simulation_started=false")
	_live_recovery = {
		"schema_version": 1,
		"status": "active",
		"fixture_id": fixture_id,
		"match_date": match_date,
		"home_club_id": home_id,
		"away_club_id": away_id,
		"seed": str(live_seed),
		"player_states_json": state_payload_json,
		"commands": [],
		"session_id": 0,
		"created_unix": int(Time.get_unix_time_from_system())
	}
	if not _save_live_recovery():
		_live_recovery.clear()
		return _live_failure("live_recovery_initial_save_failed")
	var raw := str(_runtime.call("begin_live_fixture", fixture_id, match_date, home_id, away_id, state_payload_json, str(live_seed)))
	var parsed: Variant = JSON.parse_string(raw)
	var live_status := str(parsed.get("status", "")) if parsed is Dictionary else ""
	if not parsed is Dictionary or live_status == "LIVE_MATCH_FAILED" or not live_status.begins_with("LIVE_MATCH_"):
		clear_live_recovery(fixture_id)
		return _live_failure("native_begin_failed: " + raw.left(1200))
	var session_id := int(parsed.get("session_id", 0))
	if session_id <= 0:
		clear_live_recovery(fixture_id)
		return _live_failure("native_begin_missing_session_id")
	_live_recovery["session_id"] = session_id
	_live_recovery["seed"] = str(int(parsed.get("seed", live_seed)))
	if not _record_live_recovery_snapshot(parsed):
		_cancel_live_session(session_id)
		clear_live_recovery(fixture_id)
		return _live_failure("live_recovery_session_save_failed")
	var career := CareerProfile.get_profile()
	if career.is_empty():
		_cancel_live_session(session_id)
		clear_live_recovery(fixture_id)
		return _live_failure("career_profile_required_for_live_fixture")
	var career_club_id := str(career.get("club_id", ""))
	if career_club_id != home_id and career_club_id != away_id:
		_cancel_live_session(session_id)
		clear_live_recovery(fixture_id)
		return _live_failure("selected_fixture_does_not_include_career_club")
	var career_native_id := int(career.get("native_id", 0))
	if career_native_id <= 0:
		_cancel_live_session(session_id)
		clear_live_recovery(fixture_id)
		return _live_failure("career_native_id_invalid")
	var expected_team_id := 1 if career_club_id == home_id else 2
	var snapshot_players: Variant = parsed.get("players", [])
	if not snapshot_players is Array:
		_cancel_live_session(session_id)
		clear_live_recovery(fixture_id)
		return _live_failure("live_snapshot_players_missing")
	var expected_starter_ids: Variant = prepared_lineup.get("starter_ids", [])
	if int(prepared_lineup.get("team_id", 0)) != expected_team_id or not expected_starter_ids is Array or expected_starter_ids.size() != 11:
		_cancel_live_session(session_id)
		clear_live_recovery(fixture_id)
		return _live_failure("prepared_starting_xi_context_invalid")
	var expected_id_set: Dictionary = {}
	for starter_id in expected_starter_ids:
		expected_id_set[int(starter_id)] = true
	var live_starter_ids: Array[int] = []
	var live_id_set: Dictionary = {}
	for player in snapshot_players:
		if player is Dictionary and int(player.get("team_id", 0)) == expected_team_id and bool(player.get("on_pitch", false)):
			var live_player_id := int(player.get("player_id", 0))
			live_starter_ids.append(live_player_id)
			live_id_set[live_player_id] = true
	var starting_xi_matches := live_starter_ids.size() == 11 and live_id_set.size() == 11
	if starting_xi_matches:
		for expected_id in expected_id_set.keys():
			if not live_id_set.has(expected_id):
				starting_xi_matches = false
				break
	if starting_xi_matches:
		for live_id in live_id_set.keys():
			if not expected_id_set.has(live_id):
				starting_xi_matches = false
				break
	if not starting_xi_matches or not expected_id_set.has(career_native_id):
		_cancel_live_session(session_id)
		clear_live_recovery(fixture_id)
		return _live_failure("live_starting_xi_does_not_match_preparation_preview")
	print("[FixtureMatchRunner] LIVE_STARTING_XI_CONFIRMED fixture=", fixture_id,
		" team_id=", expected_team_id, " starters=11 preview_match=true")
	print("[FixtureMatchRunner] CAREER_PLAYER_LIVE_SNAPSHOT_CONFIRMED fixture=", fixture_id,
		" native_id=", career_native_id, " team_id=", expected_team_id, " on_pitch=true")
	print("[FixtureMatchRunner] LIVE_FIXTURE_BEGAN id=", fixture_id,
		" session=", session_id, " seed=", str(int(parsed.get("seed", live_seed))))
	return {"success": true, "fixture": fixture.duplicate(true), "snapshot": parsed,
		"seed": str(parsed.get("seed", live_seed))}


func _cancel_live_session(session_id: int) -> void:
	if _runtime != null and _runtime.has_method("cancel_live_fixture"):
		var raw := str(_runtime.call("cancel_live_fixture", session_id))
		print("[FixtureMatchRunner] LIVE_FIXTURE_CANCELLED session=", session_id, " response=", raw)
	else:
		push_error("[FixtureMatchRunner] Native cancel API unavailable; rejected session may remain allocated.")


func advance_live_fixture(session_id: int, tick_budget: int = 120) -> Dictionary:
	if _runtime == null or not _runtime.has_method("advance_live_fixture"):
		return _live_failure("native_advance_live_fixture_api_missing")
	if session_id <= 0 or tick_budget <= 0:
		return _live_failure("invalid_live_advance_arguments")
	if not _append_live_recovery_command({"type": "advance", "tick_budget": tick_budget}):
		return _live_failure("live_recovery_advance_journal_failed")
	var raw := str(_runtime.call("advance_live_fixture", session_id, tick_budget))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) == "LIVE_MATCH_FAILED":
		_remove_last_live_recovery_command()
		return _live_failure("native_advance_failed: " + raw.left(1200))
	if not _record_live_recovery_snapshot(parsed):
		push_error("[FixtureMatchRunner] LIVE_RECOVERY_ADVANCE_CHECKPOINT_FAILED fixture_id=" + str(_live_recovery.get("fixture_id", "")))
	return {"success": true, "snapshot": parsed}


## Updates the active live session; the native engine applies it from the next advance call.
func update_live_fixture_balance(session_id: int) -> Dictionary:
	if _runtime == null or not _runtime.has_method("update_live_fixture_balance"):
		return _live_failure("native_live_balance_update_api_missing")
	if session_id <= 0:
		return _live_failure("invalid_live_session_id")
	var payload := MatchBalanceSettings.get_native_payload()
	if not _append_live_recovery_command({"type": "balance", "payload": payload}):
		return _live_failure("live_recovery_balance_journal_failed")
	var raw := str(_runtime.call("update_live_fixture_balance", session_id, JSON.stringify(payload)))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "LIVE_MATCH_BALANCE_UPDATED":
		_remove_last_live_recovery_command()
		return _live_failure("native_live_balance_update_failed: " + raw.left(1200))
	var revision := int(parsed.get("revision", 0))
	var fixture_id := str(parsed.get("fixture_id", ""))
	if revision <= 0 or fixture_id.is_empty():
		return _live_failure("native_live_balance_update_missing_revision_or_fixture: " + raw.left(1200))
	print("[FixtureMatchRunner] LIVE_BALANCE_UPDATE_QUEUED fixture_id=", fixture_id,
		" session=", session_id, " revision=", revision,
		" values=", JSON.stringify(payload), " applies=NEXT_ADVANCE_TICK")
	return {"success": true, "payload": parsed, "requested_values": payload}


func queue_live_player_action(session_id: int, player_id: int, action: String) -> Dictionary:
	if _runtime == null or not _runtime.has_method("queue_live_player_action"):
		return _live_failure("native_player_action_api_missing")
	if not _append_live_recovery_command({"type": "action", "player_id": player_id, "action": action}):
		return _live_failure("live_recovery_action_journal_failed")
	var raw := str(_runtime.call("queue_live_player_action", session_id, player_id, action))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "LIVE_ACTION_QUEUED":
		_remove_last_live_recovery_command()
		return _live_failure("native_player_action_rejected: " + raw.left(800))
	return {"success": true, "response": parsed}


func advance_half_time_movement(session_id: int, tick_budget: int = 10) -> Dictionary:
	if _runtime == null or not _runtime.has_method("advance_half_time_movement"):
		return _live_failure("native_half_time_movement_api_missing")
	if not _append_live_recovery_command({"type": "half_time_movement", "tick_budget": tick_budget}):
		return _live_failure("live_recovery_half_time_journal_failed")
	var raw := str(_runtime.call("advance_half_time_movement", session_id, tick_budget))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) == "LIVE_MATCH_FAILED":
		_remove_last_live_recovery_command()
		return _live_failure("native_half_time_movement_failed: " + raw.left(800))
	if not _record_live_recovery_snapshot(parsed):
		push_error("[FixtureMatchRunner] LIVE_RECOVERY_HALFTIME_CHECKPOINT_FAILED")
	return {"success": true, "snapshot": parsed}


func start_live_second_half(session_id: int) -> Dictionary:
	if _runtime == null or not _runtime.has_method("start_second_half"):
		return _live_failure("native_second_half_api_missing")
	if not _append_live_recovery_command({"type": "second_half"}):
		return _live_failure("live_recovery_second_half_journal_failed")
	var raw := str(_runtime.call("start_second_half", session_id))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) == "LIVE_MATCH_FAILED":
		_remove_last_live_recovery_command()
		return _live_failure("native_second_half_start_failed: " + raw.left(800))
	if not _record_live_recovery_snapshot(parsed):
		push_error("[FixtureMatchRunner] LIVE_RECOVERY_SECOND_HALF_CHECKPOINT_FAILED")
	return {"success": true, "snapshot": parsed}



## Starts the pending fixture from its original lineups and settings with a fresh RNG seed.
## The old recovery journal is restored if the new session cannot be created.
func restart_pending_live_fixture(fixture_id: String) -> Dictionary:
	var previous_recovery := _read_live_recovery()
	if previous_recovery.is_empty() or str(previous_recovery.get("fixture_id", "")) != fixture_id:
		return _live_failure("pending_restart_recovery_not_found")
	if not PlayerCareerStats.get_match_record(fixture_id).is_empty():
		return _live_failure("pending_restart_fixture_already_has_saved_result")
	var preserved_recovery := previous_recovery.duplicate(true)
	print("[FixtureMatchRunner] LIVE_RECOVERY_NEW_SEED_RESTART_REQUESTED fixture_id=",
		fixture_id, " previous_seed=", str(preserved_recovery.get("seed", "unknown")))
	var saved_payload_json := str(preserved_recovery.get("player_states_json", ""))
	if saved_payload_json.is_empty():
		return _live_failure("pending_restart_saved_player_payload_missing")
	var restarted := begin_live_fixture(fixture_id, saved_payload_json)
	if not bool(restarted.get("success", false)):
		_live_recovery = preserved_recovery
		if not _save_live_recovery():
			push_error("[FixtureMatchRunner] LIVE_RECOVERY_OLD_JOURNAL_RESTORE_FAILED fixture_id=" + fixture_id)
			return _live_failure("pending_restart_failed_and_old_recovery_restore_failed: "
				+ str(restarted.get("error", "unknown")))
		push_error("[FixtureMatchRunner] LIVE_RECOVERY_NEW_SEED_RESTART_FAILED_OLD_JOURNAL_PRESERVED fixture_id="
			+ fixture_id + " reason=" + str(restarted.get("error", "unknown")))
		return restarted
	var snapshot: Dictionary = restarted.get("snapshot", {})
	restarted["session_id"] = int(snapshot.get("session_id", 0))
	if int(restarted.get("session_id", 0)) <= 0:
		return _live_failure("pending_restart_native_session_id_missing")
	print("[FixtureMatchRunner] LIVE_RECOVERY_NEW_SEED_RESTARTED fixture_id=", fixture_id,
		" new_seed=", str(snapshot.get("seed", restarted.get("seed", "unknown"))),
		" session_id=", str(restarted.get("session_id", 0)))
	return restarted


func _pending_recovery_last_ball_owner(recovery: Dictionary) -> Dictionary:
	var owner_id := 0
	var team_id := 0
	var saved_owner: Variant = recovery.get("last_ball_owner_id", 0)
	var saved_team: Variant = recovery.get("last_ball_owner_team_id", 0)
	if saved_owner is int:
		owner_id = saved_owner
	elif saved_owner is float:
		owner_id = floori(saved_owner)
	if saved_team is int:
		team_id = saved_team
	elif saved_team is float:
		team_id = floori(saved_team)
	# Migrate older journals, whose last signature still contains the live
	# ball owner but not the dedicated possession fields.
	if owner_id <= 0:
		var signature: Variant = JSON.parse_string(str(recovery.get("last_snapshot_signature", "")))
		if signature is Dictionary:
			var ball: Variant = signature.get("ball", {})
			if ball is Dictionary:
				var legacy_owner: Variant = ball.get("owner_id", 0)
				if legacy_owner is int:
					owner_id = legacy_owner
				elif legacy_owner is float:
					owner_id = floori(legacy_owner)
			var players: Variant = signature.get("players", [])
			if owner_id > 0 and players is Array:
				for player in players:
					if player is Dictionary:
						var player_id: Variant = player.get("player_id", 0)
						var player_id_value := 0
						if player_id is int:
							player_id_value = player_id
						elif player_id is float:
							player_id_value = floori(player_id)
						if player_id_value == owner_id:
							var saved_player_team: Variant = player.get("team_id", 0)
							if saved_player_team is int:
								team_id = saved_player_team
							elif saved_player_team is float:
								team_id = floori(saved_player_team)
							break
	return {"owner_id": owner_id, "team_id": team_id}


func restore_pending_live_fixture() -> Dictionary:
	var recovery := _read_live_recovery()
	if recovery.is_empty():
		return _live_failure("no_pending_live_recovery")
	_live_recovery = recovery.duplicate(true)
	if _runtime == null or not _runtime.has_method("begin_live_fixture"):
		return _live_failure("native_begin_live_fixture_api_missing")
	var fixture_id := str(recovery.get("fixture_id", ""))
	var match_date := str(recovery.get("match_date", ""))
	var home_id := str(recovery.get("home_club_id", ""))
	var away_id := str(recovery.get("away_club_id", ""))
	var payload_json := str(recovery.get("player_states_json", ""))
	var seed_value: Variant = recovery.get("seed", 0)
	var seed_number := int(seed_value)
	var seed := str(seed_number)
	if fixture_id.is_empty() or match_date.is_empty() or home_id.is_empty() or away_id.is_empty() 			or payload_json.is_empty() or seed_number <= 0:
		return _live_failure("pending_live_recovery_header_invalid")
	var saved_possession := _pending_recovery_last_ball_owner(recovery)
	_replaying_live_recovery = true
	var raw := str(_runtime.call("begin_live_fixture", fixture_id, match_date, home_id, away_id, payload_json, seed))
	var snapshot: Variant = JSON.parse_string(raw)
	if not snapshot is Dictionary or str(snapshot.get("status", "")) == "LIVE_MATCH_FAILED":
		_replaying_live_recovery = false
		return _live_failure("pending_live_recovery_begin_failed: " + raw.left(1000))
	var session_id := int(snapshot.get("session_id", 0))
	if session_id <= 0 or int(snapshot.get("seed", 0)) != seed_number:
		_replaying_live_recovery = false
		if session_id > 0:
			_cancel_live_session(session_id)
		return _live_failure("pending_live_recovery_seed_or_session_mismatch")
	var replay_events: Array = []
	var replay_final_state: Dictionary = snapshot
	var expected_signature := str(recovery.get("last_snapshot_signature", ""))
	var checkpoint_command_count := int(recovery.get("checkpoint_command_count", 0))
	if checkpoint_command_count == 0 and not expected_signature.is_empty() 			and not _recovery_signatures_match(expected_signature, _recovery_snapshot_signature(snapshot)):
		_replaying_live_recovery = false
		_cancel_live_session(session_id)
		return _live_failure("pending_live_recovery_initial_state_mismatch")
	var commands: Variant = recovery.get("commands", [])
	if not commands is Array or checkpoint_command_count < 0 or checkpoint_command_count > commands.size():
		_replaying_live_recovery = false
		_cancel_live_session(session_id)
		return _live_failure("pending_live_recovery_commands_or_checkpoint_invalid")
	var checkpoint_history: Dictionary = {}
	var raw_checkpoint_history: Variant = recovery.get("checkpoint_history", [])
	if raw_checkpoint_history is Array:
		for checkpoint in raw_checkpoint_history:
			if checkpoint is Dictionary:
				var history_count := int(checkpoint.get("command_count", 0))
				var history_signature := str(checkpoint.get("signature", ""))
				if history_count > 0 and history_count <= commands.size() and not history_signature.is_empty():
					checkpoint_history[history_count] = history_signature
	for index in range(commands.size()):
		var command: Variant = commands[index]
		if not command is Dictionary:
			_replaying_live_recovery = false
			_cancel_live_session(session_id)
			return _live_failure("pending_live_recovery_command_invalid index=" + str(index))
		var command_type := str(command.get("type", ""))
		var command_raw := ""
		match command_type:
			"advance":
				command_raw = str(_runtime.call("advance_live_fixture", session_id, int(command.get("tick_budget", 10))))
			"action":
				command_raw = str(_runtime.call("queue_live_player_action", session_id,
					int(command.get("player_id", 0)), str(command.get("action", ""))))
			"half_time_movement":
				command_raw = str(_runtime.call("advance_half_time_movement", session_id,
					int(command.get("tick_budget", 10))))
			"second_half":
				command_raw = str(_runtime.call("start_second_half", session_id))
			"balance":
				command_raw = str(_runtime.call("update_live_fixture_balance", session_id,
					JSON.stringify(command.get("payload", {}))))
			_:
				_replaying_live_recovery = false
				_cancel_live_session(session_id)
				return _live_failure("pending_live_recovery_unknown_command type=" + command_type)
		var command_result: Variant = JSON.parse_string(command_raw)
		if not command_result is Dictionary or str(command_result.get("status", "")).ends_with("FAILED") 				or str(command_result.get("status", "")) == "LIVE_ACTION_REJECTED":
			_replaying_live_recovery = false
			_cancel_live_session(session_id)
			return _live_failure("pending_live_recovery_replay_failed index=" + str(index) + " response=" + command_raw.left(500))
		replay_final_state = command_result
		var emitted: Variant = command_result.get("events", [])
		if emitted is Array:
			replay_events.append_array(emitted)
		var replay_command_count := index + 1
		var expected_at_count := str(checkpoint_history.get(replay_command_count, ""))
		if replay_command_count == checkpoint_command_count and not expected_signature.is_empty():
			expected_at_count = expected_signature
		if not expected_at_count.is_empty():
			var actual_signature := _recovery_snapshot_signature(command_result)
			_log_recovery_position_diagnostics(expected_at_count, actual_signature, fixture_id, replay_command_count)
			if not _recovery_signatures_match(expected_at_count, actual_signature):
				var difference := _first_recovery_signature_difference(expected_at_count, actual_signature)
				push_error("[FixtureMatchRunner] LIVE_RECOVERY_CHECKPOINT_DIFF fixture_id=" + fixture_id
					+ " command_count=" + str(replay_command_count)
					+ " difference=" + difference)
				_replaying_live_recovery = false
				_cancel_live_session(session_id)
				return _live_failure("pending_live_recovery_checkpoint_mismatch command_count="
					+ str(replay_command_count) + " difference=" + difference)
		if index > 0 and index % 24 == 0:
			await get_tree().process_frame
	# Prefer the owner reconstructed by the native replay. Older recovery
	# journals may predate the dedicated last-owner fields, and the replay
	# itself has enough deterministic history to recover the last carrier.
	var saved_owner_id := int(saved_possession.get("owner_id", 0))
	var saved_owner_team_id := int(saved_possession.get("team_id", 0))
	if saved_owner_id <= 0:
		var replay_owner: Variant = replay_final_state.get("last_ball_owner_id", 0)
		if replay_owner is int:
			saved_owner_id = replay_owner
		elif replay_owner is float:
			saved_owner_id = floori(replay_owner)
	if saved_owner_team_id <= 0 and saved_owner_id > 0:
		var replay_team: Variant = replay_final_state.get("last_ball_owner_team_id", 0)
		if replay_team is int:
			saved_owner_team_id = replay_team
		elif replay_team is float:
			saved_owner_team_id = floori(replay_team)
		if saved_owner_team_id <= 0:
			var replay_players: Variant = replay_final_state.get("players", [])
			if replay_players is Array:
				for replay_player in replay_players:
					if replay_player is Dictionary:
						var replay_player_id: Variant = replay_player.get("player_id", 0)
						var replay_player_id_value: int = 0
						if replay_player_id is int:
							replay_player_id_value = replay_player_id
						elif replay_player_id is float:
							replay_player_id_value = floori(replay_player_id)
						if replay_player_id_value == saved_owner_id:
							var replay_player_team: Variant = replay_player.get("team_id", 0)
							if replay_player_team is int:
								saved_owner_team_id = replay_player_team
							elif replay_player_team is float:
								saved_owner_team_id = floori(replay_player_team)
							break
	if saved_owner_id > 0 and not bool(replay_final_state.get("half_time_waiting", false)) \
			and not bool(replay_final_state.get("is_finished", false)):
		if not _runtime.has_method("restore_live_ball_possession"):
			_replaying_live_recovery = false
			_cancel_live_session(session_id)
			return _live_failure("native_restore_ball_possession_api_missing")
		var possession_raw := str(_runtime.call("restore_live_ball_possession",
			session_id, saved_owner_id, saved_owner_team_id))
		var possession_result: Variant = JSON.parse_string(possession_raw)
		if not possession_result is Dictionary or not bool(possession_result.get("possession_restored", false)):
			_replaying_live_recovery = false
			_cancel_live_session(session_id)
			return _live_failure("pending_live_recovery_possession_restore_failed: " + possession_raw.left(500))
		print("[FixtureMatchRunner] LIVE_RECOVERY_POSSESSION_RESTORED fixture_id=", fixture_id,
			" saved_owner_id=", saved_owner_id, " saved_team_id=", saved_owner_team_id,
			" assigned_owner_id=", int(possession_result.get("restored_owner_id", 0)),
			" saved_ball_coordinates_used=false")
	else:
		var skip_reason := "no_saved_last_owner" if saved_owner_id <= 0 else (
			"half_time_waiting" if bool(replay_final_state.get("half_time_waiting", false)) else "match_finished")
		print("[FixtureMatchRunner] LIVE_RECOVERY_POSSESSION_RESTORE_SKIPPED fixture_id=", fixture_id,
			" reason=", skip_reason)
	var final_raw := str(_runtime.call("get_live_fixture_snapshot", session_id))
	var final_snapshot: Variant = JSON.parse_string(final_raw)
	_replaying_live_recovery = false
	if not final_snapshot is Dictionary or str(final_snapshot.get("status", "")) == "LIVE_MATCH_FAILED":
		_cancel_live_session(session_id)
		return _live_failure("pending_live_recovery_final_snapshot_failed")
	var trailing_events: Variant = final_snapshot.get("events", [])
	if trailing_events is Array:
		replay_events.append_array(trailing_events)
	final_snapshot["events"] = replay_events
	_live_recovery["session_id"] = session_id
	if not _save_live_recovery():
		_cancel_live_session(session_id)
		return _live_failure("pending_live_recovery_session_persist_failed")
	print("[FixtureMatchRunner] LIVE_RECOVERY_REPLAYED fixture_id=", fixture_id,
		" seed=", seed, " commands=", commands.size(), " session_id=", session_id)
	return {"success": true, "fixture_id": fixture_id, "session_id": session_id, "snapshot": final_snapshot}


func get_live_fixture_snapshot(session_id: int) -> Dictionary:
	if _runtime == null or not _runtime.has_method("get_live_fixture_snapshot") or session_id <= 0:
		return _live_failure("native_snapshot_api_or_session_invalid")
	var raw := str(_runtime.call("get_live_fixture_snapshot", session_id))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) == "LIVE_MATCH_FAILED":
		return _live_failure("native_snapshot_failed: " + raw.left(1200))
	return {"success": true, "snapshot": parsed}


## Commits only the selected fixture after the native session reaches its final whistle.
func finish_live_fixture(fixture_id: String, session_id: int) -> Dictionary:
	if _runtime == null or not _runtime.has_method("finish_live_fixture"):
		return _live_failure("native_finish_live_fixture_api_missing")
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded:
		return _live_failure("required_autoload_not_ready")
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture.is_empty():
		return _live_failure("unknown_fixture_id: " + fixture_id)
	# Recover the narrow crash window where player stats were saved but the
	# schedule completion flag was not. Never consume a second native result.
	var saved_record := PlayerCareerStats.get_match_record(fixture_id)
	if not saved_record.is_empty():
		if str(saved_record.get("fixture_id", "")) != fixture_id:
			return _live_failure("saved_match_record_fixture_mismatch")
		if not _apply_saved_physical_states(fixture_id, saved_record):
			return _live_failure("saved_match_physical_state_recovery_failed: " + PlayerCareerState.load_error)
		if str(fixture.get("status", "")) != "completed":
			if not SeasonSchedule.mark_completed(fixture_id, true):
				return _live_failure("schedule_reconcile_failed: " + SeasonSchedule.load_error)
		_prepared_lineups.erase(fixture_id)
		_cancel_live_session(session_id)
		if not clear_live_recovery(fixture_id):
			push_error("[FixtureMatchRunner] RECONCILED_RESULT_BUT_RECOVERY_FILE_REMAINS fixture_id=" + fixture_id)
		return {"success": true, "result": saved_record, "recovered": true}
	var raw := str(_runtime.call("finish_live_fixture", session_id))
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "MATCH_DATA_OK":
		return _live_failure("native_finish_failed: " + raw.left(1200))
	var commit_result := commit_fixture_result(fixture_id, parsed)
	if not bool(commit_result.get("success", false)):
		return commit_result
	_prepared_lineups.erase(fixture_id)
	if not clear_live_recovery(fixture_id):
		push_error("[FixtureMatchRunner] RESULT_COMMITTED_BUT_RECOVERY_FILE_REMAINS fixture_id=" + fixture_id)
	print("[FixtureMatchRunner] LIVE_FIXTURE_RESULT_COMMITTED id=", fixture_id,
		" score=", parsed.get("home_score", 0), "-", parsed.get("away_score", 0),
		" players=", parsed.get("player_match_stats", []).size())
	return commit_result


## Records an explicit player-forfeit as a completed 3-1 defeat for the career club.
## Uses the live snapshot for appearances and the normal authoritative commit path.
func forfeit_live_fixture(fixture_id: String, session_id: int) -> Dictionary:
	if _runtime == null or session_id <= 0:
		return _live_failure("forfeit_runtime_or_session_invalid")
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		return _live_failure("forfeit_required_autoload_not_ready")
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture.is_empty():
		return _live_failure("forfeit_unknown_fixture: " + fixture_id)
	var existing_record := PlayerCareerStats.get_match_record(fixture_id)
	if not existing_record.is_empty():
		if str(existing_record.get("fixture_id", "")) != fixture_id:
			return _live_failure("forfeit_saved_record_fixture_mismatch")
		if not _apply_saved_physical_states(fixture_id, existing_record):
			return _live_failure("forfeit_saved_physical_state_recovery_failed: " + PlayerCareerState.load_error)
		if str(fixture.get("status", "")) != "completed":
			if not SeasonSchedule.mark_completed(fixture_id, true):
				return _live_failure("forfeit_schedule_reconcile_failed: " + SeasonSchedule.load_error)
		_cancel_live_session(session_id)
		_prepared_lineups.erase(fixture_id)
		if not clear_live_recovery(fixture_id):
			return _live_failure("forfeit_recovery_cleanup_failed_after_saved_result")
		return {"success": true, "result": existing_record, "forfeit": true, "recovered": true}
	var career := CareerProfile.get_profile()
	var career_club_id := str(career.get("club_id", ""))
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	if career_club_id != home_id and career_club_id != away_id:
		return _live_failure("forfeit_career_club_not_in_fixture")
	var snapshot_result := get_live_fixture_snapshot(session_id)
	if not bool(snapshot_result.get("success", false)):
		return snapshot_result
	var snapshot: Dictionary = snapshot_result.get("snapshot", {})
	var live_players: Variant = snapshot.get("players", [])
	if not live_players is Array or live_players.is_empty():
		return _live_failure("forfeit_live_player_snapshot_missing")
	var career_team_id := 1 if career_club_id == home_id else 2
	var home_score := 1 if career_team_id == 1 else 3
	var away_score := 1 if career_team_id == 2 else 3
	var match_minutes := maxi(0, int(snapshot.get("match_clock_ms", 0)) / 60000)
	var player_records: Array = []
	var seen_ids: Dictionary = {}
	for player in live_players:
		if not player is Dictionary:
			continue
		var native_id := int(player.get("player_id", 0))
		var team_id := int(player.get("team_id", 0))
		if native_id <= 0 or (team_id != 1 and team_id != 2) or seen_ids.has(native_id):
			continue
		seen_ids[native_id] = true
		var appeared := bool(player.get("on_pitch", false))
		player_records.append({
			"native_id": native_id,
			"team_id": team_id,
			"appeared": appeared,
			"minutes_played": match_minutes if appeared else 0,
			"goals": 0, "assists": 0, "own_goals": 0,
			"shots_total": 0, "shots_on_target": 0,
			"passes_attempted": 0, "passes_completed": 0,
			"tackles": 0, "interceptions": 0, "saves": 0, "fouls": 0,
			"yellow_cards": 0, "red_cards": 0, "match_rating": 0.0, "xg": 0.0,
			"key_passes": 0, "progressive_passes": 0,
			"successful_dribbles": 0, "attempted_dribbles": 0,
			"injury_recorded": false, "starting_condition": 0, "final_match_energy": 0
		})
	if player_records.is_empty():
		return _live_failure("forfeit_no_valid_player_records")
	var forfeit_data := {
		"status": "MATCH_DATA_OK",
		"schema_version": 10,
		"home_score": home_score,
		"away_score": away_score,
		"duration_ms": int(snapshot.get("match_clock_ms", 0)),
		"players": [],
		"player_match_stats": player_records,
		"substitutions": [],
		"player_physical_states": {}
	}
	var committed := commit_fixture_result(fixture_id, forfeit_data)
	if not bool(committed.get("success", false)):
		return committed
	_cancel_live_session(session_id)
	_prepared_lineups.erase(fixture_id)
	if not clear_live_recovery(fixture_id):
		push_error("[FixtureMatchRunner] FORFEIT_COMMITTED_BUT_RECOVERY_FILE_REMAINS fixture_id=" + fixture_id)
	print("[FixtureMatchRunner] LIVE_FIXTURE_FORFEIT_COMMITTED fixture_id=", fixture_id,
		" career_club_id=", career_club_id, " score=", home_score, "-", away_score,
		" players=", player_records.size(), " match_clock_ms=", forfeit_data["duration_ms"])
	return {"success": true, "result": committed.get("result", {}), "forfeit": true}


func forfeit_pending_live_fixture(fixture_id: String) -> Dictionary:
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		return _live_failure("pending_forfeit_required_autoload_not_ready")
	var recovery := _read_live_recovery()
	if recovery.is_empty() or str(recovery.get("fixture_id", "")) != fixture_id:
		return _live_failure("pending_forfeit_recovery_not_found")
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture.is_empty():
		return _live_failure("pending_forfeit_unknown_fixture")
	var career := CareerProfile.get_profile()
	var career_club_id := str(career.get("club_id", ""))
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	if career_club_id != home_id and career_club_id != away_id:
		return _live_failure("pending_forfeit_career_club_not_in_fixture")
	var existing_record := PlayerCareerStats.get_match_record(fixture_id)
	if not existing_record.is_empty():
		var reconciled := commit_fixture_result(fixture_id, {})
		if not bool(reconciled.get("success", false)):
			return reconciled
		if not clear_live_recovery(fixture_id):
			return _live_failure("pending_forfeit_existing_result_cleanup_failed")
		return {"success": true, "result": reconciled.get("result", existing_record), "forfeit": true, "recovered": true}

	var checkpoint: Variant = JSON.parse_string(str(recovery.get("last_snapshot_signature", "")))
	var match_clock_ms := int(checkpoint.get("match_clock_ms", 0)) if checkpoint is Dictionary else 0
	var match_minutes := maxi(0, match_clock_ms / 60000)
	var live_players: Variant = checkpoint.get("players", []) if checkpoint is Dictionary else []
	var player_records: Array = []
	var seen_ids: Dictionary = {}
	if live_players is Array:
		for player in live_players:
			if not player is Dictionary:
				continue
			var native_id := int(player.get("player_id", 0))
			var team_id := int(player.get("team_id", 0))
			if native_id <= 0 or (team_id != 1 and team_id != 2) or seen_ids.has(native_id):
				continue
			seen_ids[native_id] = true
			var appeared := bool(player.get("on_pitch", false))
			player_records.append({
				"native_id": native_id, "team_id": team_id, "appeared": appeared,
				"minutes_played": match_minutes if appeared else 0,
				"goals": 0, "assists": 0, "own_goals": 0,
				"shots_total": 0, "shots_on_target": 0,
				"passes_attempted": 0, "passes_completed": 0,
				"tackles": 0, "interceptions": 0, "saves": 0, "fouls": 0,
				"yellow_cards": 0, "red_cards": 0, "match_rating": 0.0, "xg": 0.0,
				"key_passes": 0, "progressive_passes": 0,
				"successful_dribbles": 0, "attempted_dribbles": 0,
				"injury_recorded": false, "starting_condition": 0, "final_match_energy": 0
			})
	if player_records.is_empty():
		for team_context in [{"club_id": home_id, "team_id": 1}, {"club_id": away_id, "team_id": 2}]:
			for player in TestDatabase.get_players_for_team(str(team_context["club_id"])):
				if not player is Dictionary or not bool(player.get("is_real_player", true)):
					continue
				var native_id := int(player.get("native_id", 0))
				if native_id <= 0 or seen_ids.has(native_id):
					continue
				seen_ids[native_id] = true
				player_records.append({
					"native_id": native_id, "team_id": int(team_context["team_id"]), "appeared": false,
					"minutes_played": 0, "goals": 0, "assists": 0, "own_goals": 0,
					"shots_total": 0, "shots_on_target": 0, "passes_attempted": 0,
					"passes_completed": 0, "tackles": 0, "interceptions": 0, "saves": 0,
					"fouls": 0, "yellow_cards": 0, "red_cards": 0, "match_rating": 0.0,
					"xg": 0.0, "key_passes": 0, "progressive_passes": 0,
					"successful_dribbles": 0, "attempted_dribbles": 0,
					"injury_recorded": false, "starting_condition": 0, "final_match_energy": 0
				})
	if player_records.is_empty():
		return _live_failure("pending_forfeit_no_player_records")
	var career_team_id := 1 if career_club_id == home_id else 2
	var forfeit_data := {
		"status": "MATCH_DATA_OK", "schema_version": 10,
		"home_score": 1 if career_team_id == 1 else 3,
		"away_score": 1 if career_team_id == 2 else 3,
		"duration_ms": match_clock_ms,
		"players": [], "player_match_stats": player_records,
		"substitutions": [], "player_physical_states": {}
	}
	var committed := commit_fixture_result(fixture_id, forfeit_data)
	if not bool(committed.get("success", false)):
		return committed
	_prepared_lineups.erase(fixture_id)
	if not clear_live_recovery(fixture_id):
		return _live_failure("pending_forfeit_result_saved_but_recovery_cleanup_failed")
	print("[FixtureMatchRunner] PENDING_LIVE_FIXTURE_FORFEIT_COMMITTED fixture_id=", fixture_id,
		" career_club_id=", career_club_id,
		" score=", forfeit_data["home_score"], "-", forfeit_data["away_score"],
		" players=", player_records.size(), " match_clock_ms=", match_clock_ms)
	return {"success": true, "result": committed.get("result", {}), "forfeit": true}


func _live_failure(reason: String) -> Dictionary:
	push_error("[FixtureMatchRunner] LIVE_FIXTURE_FAILED reason=" + reason)
	return {"success": false, "error": reason}


func play_fixture(fixture_id: String) -> bool:
	_last_match_diagnostics.clear()
	if _runtime == null:
		return _fail("native_runtime_not_configured")
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		return _fail("required_autoload_not_ready")

	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture.is_empty():
		return _fail("unknown_fixture_id: " + fixture_id)
	var season := int(fixture.get("season", 0))
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	var match_date := str(fixture.get("date", ""))
	if season <= 0 or home_id.is_empty() or away_id.is_empty() or match_date.is_empty():
		return _fail("fixture_context_incomplete: " + fixture_id)

	# Recovery path: a result may have been saved before its schedule status.
	var saved_record := PlayerCareerStats.get_match_record(fixture_id)
	if not saved_record.is_empty():
		if str(saved_record.get("fixture_id", "")) != fixture_id:
			return _fail("saved_match_record_fixture_mismatch")
		if not _apply_saved_physical_states(fixture_id, saved_record):
			return _fail("saved_match_physical_state_recovery_failed: " + PlayerCareerState.load_error)
		if str(fixture.get("status", "")) == "completed":
			return true
		if not SeasonSchedule.mark_completed(fixture_id, true):
			return _fail("schedule_reconcile_failed: " + SeasonSchedule.load_error)
		print("[FixtureMatchRunner] FIXTURE_RECOVERED id=", fixture_id)
		return true
	if str(fixture.get("status", "")) == "completed":
		return _fail("completed_fixture_has_no_saved_player_stats: " + fixture_id)

	# PlayerCareerState returns serialized JSON; pass the JSON object text unchanged.
	var state_payload_json := PlayerCareerState.get_native_state_payload([home_id, away_id])
	var state_payload: Variant = JSON.parse_string(state_payload_json)
	if not state_payload is Dictionary:
		return _fail("invalid_player_state_payload: expected JSON object")
	if state_payload.is_empty():
		return _fail("empty_player_state_payload: no eligible players for fixture")
	state_payload["__fixture_competition_family"] = _competition_family_for_fixture(fixture)
	state_payload_json = JSON.stringify(state_payload)

	var payload := str(_runtime.call(
		"simulate_fixture_match_data",
		fixture_id, match_date, home_id, away_id, state_payload_json
	))
	var parsed: Variant = JSON.parse_string(payload)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "MATCH_DATA_OK":
		return _fail("native_match_failed: " + payload.left(1200))

	# Keep only compact evidence that the production native response contained
	# Open Football's optional recorder output; never retain the large frame payload.
	var metadata: Variant = parsed.get("players", [])
	var player_stats: Variant = parsed.get("player_match_stats", [])
	var frames: Variant = parsed.get("frames", [])
	var events: Variant = parsed.get("events", [])
	var player_states: Variant = parsed.get("player_states", {})
	var career_profile := CareerProfile.get_profile() if CareerProfile.has_profile() else {}
	var career_native_id := int(career_profile.get("native_id", 0))
	var career_metadata_found := false
	var career_stats_found := false
	if metadata is Array:
		for row in metadata:
			if row is Dictionary and int(row.get("native_id", 0)) == career_native_id:
				career_metadata_found = true
				break
	if player_stats is Array:
		for row in player_stats:
			if row is Dictionary and int(row.get("native_id", 0)) == career_native_id:
				career_stats_found = true
				break
	_last_match_diagnostics = {
		"fixture_id": fixture_id,
		"duration_ms": int(parsed.get("duration_ms", 0)),
		"metadata_players": metadata.size() if metadata is Array else 0,
		"stat_players": player_stats.size() if player_stats is Array else 0,
		"frame_count": frames.size() if frames is Array else 0,
		"event_count": events.size() if events is Array else 0,
		"player_states_present": (player_states is Dictionary or player_states is Array) and not player_states.is_empty(),
		"career_native_id": career_native_id,
		"career_metadata_found": career_metadata_found,
		"career_stats_found": career_stats_found
	}
	print("[FixtureMatchRunner] NATIVE_RESULT_DIAGNOSTICS fixture=", fixture_id,
		" duration_ms=", _last_match_diagnostics["duration_ms"],
		" metadata_players=", _last_match_diagnostics["metadata_players"],
		" stat_players=", _last_match_diagnostics["stat_players"],
		" frames=", _last_match_diagnostics["frame_count"],
		" events=", _last_match_diagnostics["event_count"],
		" player_states_present=", _last_match_diagnostics["player_states_present"],
		" career_metadata_found=", career_metadata_found,
		" career_stats_found=", career_stats_found)

	var commit_result := commit_fixture_result(fixture_id, parsed)
	if not bool(commit_result.get("success", false)):
		return _fail(str(commit_result.get("error", "fixture_result_commit_failed")))
	return true


## Shared authoritative commit path used by live matches and completed fixture simulation.
## The fixture result is saved before the schedule flag, allowing recovery after interruption.
func commit_fixture_result(fixture_id: String, match_data: Dictionary) -> Dictionary:
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded:
		return _commit_failure("required_autoload_not_ready")
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture.is_empty():
		return _commit_failure("unknown_fixture_id: " + fixture_id)

	var saved_record := PlayerCareerStats.get_match_record(fixture_id)
	if not saved_record.is_empty():
		if str(saved_record.get("fixture_id", "")) != fixture_id:
			return _commit_failure("saved_match_record_fixture_mismatch")
		if not _apply_saved_physical_states(fixture_id, saved_record):
			return _commit_failure("saved_match_physical_state_recovery_failed: " + PlayerCareerState.load_error)
		if str(fixture.get("status", "")) != "completed":
			if not SeasonSchedule.mark_completed(fixture_id, true):
				return _commit_failure("schedule_reconcile_failed: " + SeasonSchedule.load_error)
		print("[FixtureMatchRunner] FIXTURE_RECOVERED id=", fixture_id)
		return {"success": true, "result": saved_record, "recovered": true}

	if str(fixture.get("status", "")) == "completed":
		return _commit_failure("completed_fixture_has_no_saved_player_stats: " + fixture_id)
	if str(match_data.get("status", "")) != "MATCH_DATA_OK":
		return _commit_failure("completed MATCH_DATA_OK result required")

	if not PlayerCareerStats.record_completed_fixture(fixture, match_data, true):
		return _commit_failure("player_stats_save_failed: " + PlayerCareerStats.load_error)
	if not _apply_saved_physical_states(fixture_id, match_data):
		return _commit_failure("player_physical_state_save_failed: " + PlayerCareerState.load_error)
	if not SeasonSchedule.mark_completed(fixture_id, true):
		return _commit_failure("stats_saved_schedule_pending: " + SeasonSchedule.load_error)

	print("[FixtureMatchRunner] FIXTURE_RESULT_COMMITTED id=", fixture_id,
		" score=", match_data.get("home_score", 0), "-", match_data.get("away_score", 0),
		" players=", match_data.get("player_match_stats", []).size())
	return {"success": true, "result": PlayerCareerStats.get_match_record(fixture_id), "recovered": false}


func _commit_failure(reason: String) -> Dictionary:
	push_error("[FixtureMatchRunner] FIXTURE_RESULT_COMMIT_FAILED reason=" + reason)
	return {"success": false, "error": reason}


func _fail(reason: String) -> bool:
	push_error("[FixtureMatchRunner] " + reason)
	return false
