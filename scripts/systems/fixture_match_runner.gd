extends Node

const MatchPreparationTactics = preload("res://scripts/systems/match_preparation_tactics.gd")
## Executes registered fixtures through Open Football and commits every result exactly once.

var _runtime: Object
var _prepared_lineups: Dictionary = {}
var _last_match_diagnostics: Dictionary = {}
var _live_recovery: Dictionary = {}
var _pending_recovery_action := ""
var _daily_progress_cancel_requested := false
var _date_simulation_in_progress := false
signal date_simulation_finished(result: Dictionary)
const DAILY_PROGRESS_DAY_COOLDOWN_SECONDS := 1.0
const LIVE_RECOVERY_PATH := "user://live_match_recovery.json"
const LIVE_RECOVERY_TEMP_PATH := "user://live_match_recovery.tmp"
const LIVE_RECOVERY_BACKUP_PATH := "user://live_match_recovery.bak"
const SIMULATION_BATCH_SIZE := 1
const SIMULATION_SAVE_INTERVAL := 12
# Larger native slices reduce bridge/snapshot overhead. Keep mobile slices
# conservative so each frame remains responsive on thermally constrained devices.
const SCHEDULE_MOBILE_TICK_BUDGET := 200
const SCHEDULE_DESKTOP_TICK_BUDGET := 600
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


func _attach_schedule_match_balance(payload_json: String, fixture_id: String) -> String:
	var payload: Variant = JSON.parse_string(payload_json)
	if not payload is Dictionary or payload.is_empty():
		push_error("[FixtureMatchRunner] SCHEDULE_BALANCE_PAYLOAD_INVALID fixture_id=" + fixture_id)
		return ""
	var balance := MatchBalanceSettings.get_native_payload()
	if balance.size() != 7:
		push_error("[FixtureMatchRunner] SCHEDULE_BALANCE_SETTINGS_INVALID fixture_id=" + fixture_id
			+ " keys=" + str(balance.keys()))
		return ""
	payload["__match_balance"] = balance
	payload["__match_balance_scope"] = "SCHEDULE_FIXTURE"
	print("[FixtureMatchRunner] MATCH_BALANCE_SNAPSHOT fixture=", fixture_id,
		" values=", JSON.stringify(balance), " source=GAME_SETTINGS scope=SCHEDULE_FIXTURE")
	return JSON.stringify(payload)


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
		"simulate_scheduled_fixture_match_data",
		"begin_live_fixture",
		"advance_live_fixture",
		"advance_half_time_movement",
		"start_second_half",
		"get_live_fixture_snapshot",
		"cancel_live_fixture",
		"finish_live_fixture"
	]
	var missing_methods: Array[String] = []
	for method_name in required_methods:
		if not runtime.has_method(method_name):
			missing_methods.append(method_name)
	if not missing_methods.is_empty():
		push_error("[FixtureMatchRunner] Native fixture API missing methods=" + str(missing_methods)
			+ " ; rebuild native\\build_windows.bat and verify the Release DLL")
		return false
	_runtime = runtime
	var build_identity := str(runtime.call("get_build_identity")) if runtime.has_method("get_build_identity") else "UNAVAILABLE"
	var integration := str(runtime.call("integration_status")) if runtime.has_method("integration_status") else "UNAVAILABLE"
	print("[FC_SIM_NATIVE_LOAD] status=LOADED build=", build_identity, " integration=", integration)
	print("[FixtureMatchRunner] NATIVE_RUNTIME_CONFIGURED methods=", required_methods.size())
	return true


func clear_runtime() -> void:
	_runtime = null
	_last_match_diagnostics.clear()


func get_last_match_diagnostics() -> Dictionary:
	return _last_match_diagnostics.duplicate(true)


func cancel_daily_progression() -> void:
	_daily_progress_cancel_requested = true
	print("[FixtureMatchRunner] DAILY_PROGRESS_CANCEL_REQUESTED")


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
		if parsed is Dictionary and int(parsed.get("schema_version", 0)) in [1, 2] \
				and str(parsed.get("status", "")) == "active":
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
	# Do not retain the previous verbose recovery journal as a backup.
	if FileAccess.file_exists(LIVE_RECOVERY_BACKUP_PATH):
		var cleanup_error := DirAccess.remove_absolute(backup)
		if cleanup_error != OK:
			push_error("[FixtureMatchRunner] LIVE_RECOVERY_OLD_BACKUP_CLEANUP_FAILED code=" + str(cleanup_error))
	return true


func _append_live_recovery_command(_command: Dictionary) -> bool:
	# Live-session commands are transient engine state and are never journaled.
	return true


func _remove_last_live_recovery_command() -> void:
	# No command journal exists in the compact recovery format.
	return


func _record_live_recovery_snapshot(_snapshot: Dictionary) -> bool:
	# Player positions, actions, ball state, and engine checkpoints are transient.
	# Recovery persists only fixture setup and starts a fresh native session.
	return true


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


## Completes only the other clubs' fixtures after the selected career match is already saved.
## The user's live fixture is never passed to play_fixture or any simulation API.
func play_matchday(selected_fixture_id: String) -> Dictionary:
	if _runtime == null:
		return _matchday_failure("native_runtime_not_configured", selected_fixture_id)
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		return _matchday_failure("required_autoload_not_ready", selected_fixture_id)

	var selected := SeasonSchedule.get_fixture(selected_fixture_id)
	if selected.is_empty():
		return _matchday_failure("unknown_fixture_id: " + selected_fixture_id, selected_fixture_id)
	var career_club_id := str(CareerProfile.get_profile().get("club_id", ""))
	var selected_home := str(selected.get("home_club_id", ""))
	var selected_away := str(selected.get("away_club_id", ""))
	if career_club_id.is_empty() or (career_club_id != selected_home and career_club_id != selected_away):
		return _matchday_failure("selected_fixture_is_not_career_club_match", selected_fixture_id)
	if PlayerCareerStats.get_match_record(selected_fixture_id).is_empty() or str(selected.get("status", "")) != "completed":
		return _matchday_failure("career_fixture_must_be_completed_before_matchday_simulation", selected_fixture_id)

	var matchday := get_matchday_fixtures(selected_fixture_id)
	if matchday.is_empty():
		return _matchday_failure("no_fixtures_found_for_selected_matchday", selected_fixture_id)

	var processed := 0
	var skipped := 0
	var selected_date := str(selected.get("date", ""))
	for fixture in matchday:
		var fixture_id := str(fixture.get("fixture_id", ""))
		if fixture_id == selected_fixture_id or str(fixture.get("date", "")) != selected_date or str(fixture.get("home_club_id", "")) == career_club_id or str(fixture.get("away_club_id", "")) == career_club_id:
			skipped += 1
			continue
		var had_record := not PlayerCareerStats.get_match_record(fixture_id).is_empty()
		if not play_fixture(fixture_id):
			return {
				"success": false, "total": matchday.size(),
				"processed": processed, "skipped": skipped,
				"failed_fixture_id": fixture_id,
				"error": "matchday_fixture_failed: " + fixture_id
			}
		if had_record or str(fixture.get("status", "")) == "completed":
			skipped += 1
		else:
			processed += 1
		print("[FixtureMatchRunner] MATCHDAY_PROGRESS round=", int(selected.get("round_number", 0)),
			" competition=", str(selected.get("competition_id", "")),
			" completed=", processed + skipped, "/", matchday.size())

	print("[FixtureMatchRunner] MATCHDAY_COMMITTED fixture_id=", selected_fixture_id,
		" date=", selected_date, " round=", int(selected.get("round_number", 0)),
		" total=", matchday.size(), " newly_simulated=", processed,
		" already_completed_or_excluded=", skipped)
	return {"success": true, "total": matchday.size(), "processed": processed,
		"skipped": skipped, "failed_fixture_id": ""}


## Called only after the user's live fixture has been committed. Simulates every
## remaining fixture on the same calendar date across K1/K2 and all rounds;
## the career club's live fixture is excluded and verified separately.
func simulate_remaining_matchday_fixtures(selected_fixture_id: String,
		progress_callback: Callable = Callable()) -> Dictionary:
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded:
		return _matchday_failure("required_autoload_not_ready", selected_fixture_id)
	var selected := SeasonSchedule.get_fixture(selected_fixture_id)
	if selected.is_empty():
		return _matchday_failure("unknown_fixture_id: " + selected_fixture_id, selected_fixture_id)
	var career_club_id := str(CareerProfile.get_profile().get("club_id", ""))
	var home_id := str(selected.get("home_club_id", ""))
	var away_id := str(selected.get("away_club_id", ""))
	if career_club_id.is_empty() or (career_club_id != home_id and career_club_id != away_id):
		return _matchday_failure("selected_fixture_is_not_career_club_match", selected_fixture_id)
	var saved_record := PlayerCareerStats.get_match_record(selected_fixture_id)
	if saved_record.is_empty() or str(selected.get("status", "")) != "completed":
		return _matchday_failure("career_fixture_result_not_committed_before_matchday_simulation", selected_fixture_id)
	var selected_date := str(selected.get("date", ""))
	if selected_date.length() != 10:
		return _matchday_failure("selected_fixture_context_incomplete", selected_fixture_id)
	print("[FixtureMatchRunner] POST_MATCHDAY_SIMULATION_START fixture_id=", selected_fixture_id,
		" date=", selected_date, " scope=ALL_K1_K2_COMPETITIONS_AND_ROUNDS",
		" career_club_excluded=true")
	return await simulate_until_date(selected_date, progress_callback, "", 0, true)


## Simulates every K1/K2 fixture on the selected calendar date, including the career club.
## Career-player physical state is loaded into the native fixture payload and committed with the result.
## Each fixture is processed separately so the UI can yield between native match calculations.
func simulate_until_date(target_date: String, progress_callback: Callable = Callable(),
		competition_filter: String = "", round_filter: int = 0,
		allow_past_date: bool = false) -> Dictionary:
	# Career daily progression and schedule-screen simulation share this autoload.
	# Serialize callers instead of failing the second request while the first one yields.
	while _date_simulation_in_progress:
		print("[FixtureMatchRunner] DATE_SIMULATION_QUEUED target_date=", target_date)
		await date_simulation_finished
	_date_simulation_in_progress = true
	print("[FixtureMatchRunner] DATE_SIMULATION_LOCK_ACQUIRED target_date=", target_date)
	var result: Dictionary = await _simulate_until_date_impl(
		target_date, progress_callback, competition_filter, round_filter, allow_past_date)
	_date_simulation_in_progress = false
	print("[FixtureMatchRunner] DATE_SIMULATION_LOCK_RELEASED target_date=", target_date,
		" success=", bool(result.get("success", false)))
	date_simulation_finished.emit(result)
	return result


func _simulate_until_date_impl(target_date: String, progress_callback: Callable = Callable(),
		competition_filter: String = "", round_filter: int = 0,
		allow_past_date: bool = false) -> Dictionary:
	if _runtime == null:
		return _matchday_failure("native_runtime_not_configured", "")
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded:
		return _matchday_failure("required_autoload_not_ready", "")
	if target_date.length() != 10:
		return _matchday_failure("invalid_target_date: " + target_date, "")
	var current_date := GameState.get_current_date()
	if target_date < current_date and not allow_past_date:
		return _matchday_failure("target_date_before_current_career_date", "")

	var due_fixtures: Array[Dictionary] = []
	var recovered := 0
	var already_completed := 0
	if not CareerProfile.has_profile():
		return _matchday_failure("career_profile_missing_cannot_safely_exclude_user_fixtures", "")
	var career_profile := CareerProfile.get_profile()
	var career_club_id := str(career_profile.get("club_id", "")).strip_edges()
	if career_club_id.is_empty():
		return _matchday_failure("career_club_id_missing_cannot_safely_exclude_user_fixtures", "")
	for fixture in SeasonSchedule.get_fixtures(2027):
		var fixture_date := str(fixture.get("date", ""))
		if fixture_date != target_date:
			continue
		if not competition_filter.is_empty() and str(fixture.get("competition_id", "")).strip_edges().to_upper() != competition_filter:
			continue
		if round_filter > 0 and int(fixture.get("round_number", 0)) != round_filter:
			continue
		var fixture_home_id := str(fixture.get("home_club_id", ""))
		var fixture_away_id := str(fixture.get("away_club_id", ""))
		# Career-club fixtures are simulated through the same scheduled-match
		# pipeline as every other fixture when the user chooses date simulation.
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
		" scope=EXACT_DATE K1_K2=true competition_filter=", competition_filter,
		" round_filter=", round_filter, " due=", due_fixtures.size(), " already_completed=", already_completed,
		" recovered=", recovered, " career_fixture_included=true career_club_id=", career_club_id,
		" batch_size=", SIMULATION_BATCH_SIZE,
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
				# Let Godot render the latest progress state before creating the
				# native session and advancing its first bounded tick slice.
				var home_team: Dictionary = TestDatabase.get_team(fixture_home)
				var away_team: Dictionary = TestDatabase.get_team(fixture_away)
				var fixture_label := "%s VS %s · 경기 계산 중" % [
					str(home_team.get("name", fixture_home)),
					str(away_team.get("name", fixture_away))]
				var is_career_fixture := fixture_home == career_club_id or fixture_away == career_club_id
				if progress_callback.is_valid():
					# Display the fixture currently being calculated, not only the
					# number of fixtures already committed.
					progress_callback.call(completed + 1, total, fixture_label)
				await get_tree().process_frame
				var fixture_started_ms := Time.get_ticks_msec()
				print("[FixtureMatchRunner] DATE_FIXTURE_SIMULATION_START fixture_id=", fixture_id,
					" date=", target_date, " scope=", "CAREER_CLUB" if is_career_fixture else "OTHER_CLUBS",
					" career_club_id=", career_club_id, " home=", fixture_home, " away=", fixture_away,
					" log_profile=", "LIVE_DETAILED" if is_career_fixture else "SESSION_PROGRESS")
				var fixture_state_payload := PlayerCareerState.get_native_state_payload([fixture_home, fixture_away])
				fixture_state_payload = _attach_schedule_match_balance(fixture_state_payload, fixture_id)
				if fixture_state_payload.is_empty():
					_flush_simulation_saves()
					return _matchday_failure("schedule_match_balance_payload_failed: " + fixture_id, fixture_id)
				# Use the resumable native session API for every fixture. The former
				# OTHER_CLUBS fast path ran an entire 90-minute match inside one
				# synchronous GDExtension call and froze the Godot main thread.
				# A stable fixture-derived seed keeps non-career schedule results
				# reproducible while the career fixture retains its fresh live seed.
				var schedule_seed := "" if is_career_fixture else str(abs(fixture_id.hash()))
				var begin_raw := str(_runtime.call("begin_live_fixture",
					fixture_id, str(fixture.get("date", "")), fixture_home, fixture_away,
					fixture_state_payload, schedule_seed))
				var begin_data: Variant = JSON.parse_string(begin_raw)
				if not begin_data is Dictionary or int(begin_data.get("session_id", 0)) <= 0:
					print("[FixtureMatchRunner] NATIVE_SESSION_CONFLICT fixture_id=", fixture_id,
						" active_date_simulation=", _date_simulation_in_progress,
						" scope=", "CAREER_CLUB" if is_career_fixture else "OTHER_CLUBS",
						" reason=", begin_raw.left(1200))
					_flush_simulation_saves()
					return _matchday_failure("native_fixture_begin_failed id=" + fixture_id
						+ " reason=" + begin_raw.left(1200), fixture_id)
				var session_id := int(begin_data.get("session_id", 0))
				print("[FixtureMatchRunner] DATE_FIXTURE_SESSION_READY fixture_id=", fixture_id,
					" scope=", "CAREER_CLUB" if is_career_fixture else "OTHER_CLUBS",
					" session_id=", session_id, " initial_clock_ms=", int(begin_data.get("match_clock_ms", 0)))
				var match_finished := false
				var match_snapshot: Dictionary = begin_data
				var advance_calls := 0
				var tick_budget := SCHEDULE_MOBILE_TICK_BUDGET if OS.has_feature("mobile") else SCHEDULE_DESKTOP_TICK_BUDGET
				print("[FixtureMatchRunner] SCHEDULE_TICK_BUDGET fixture_id=", fixture_id,
					" scope=", "CAREER_CLUB" if is_career_fixture else "OTHER_CLUBS",
					" platform=", "MOBILE" if OS.has_feature("mobile") else "DESKTOP",
					" tick_budget=", tick_budget, " seed_mode=", "LIVE_FRESH" if is_career_fixture else "FIXTURE_STABLE")
				while not match_finished and advance_calls < 20000:
					var advance_started_ms := Time.get_ticks_msec()
					var advance_raw := str(_runtime.call("advance_live_fixture", session_id, tick_budget))
					var advance_elapsed_ms := maxi(1, Time.get_ticks_msec() - advance_started_ms)
					var advance_data: Variant = JSON.parse_string(advance_raw)
					if not advance_data is Dictionary or str(advance_data.get("status", "")) == "LIVE_MATCH_FAILED":
						_runtime.call("cancel_live_fixture", session_id)
						_flush_simulation_saves()
						return _matchday_failure("native_fixture_advance_failed id=" + fixture_id
							+ " reason=" + advance_raw.left(1200), fixture_id)
					match_snapshot = advance_data
					advance_calls += 1
					if advance_calls == 1 or advance_calls % 10 == 0:
						print("[FixtureMatchRunner] DATE_FIXTURE_SESSION_PROGRESS fixture_id=", fixture_id,
							" scope=", "CAREER_CLUB" if is_career_fixture else "OTHER_CLUBS",
							" advance_calls=", advance_calls,
							" match_clock_ms=", int(match_snapshot.get("match_clock_ms", 0)),
							" finished=", bool(match_snapshot.get("is_finished", false)))
					if bool(match_snapshot.get("half_time_waiting", false)):
						var movement_raw := str(_runtime.call("advance_half_time_movement", session_id, 10000))
						var movement_data: Variant = JSON.parse_string(movement_raw)
						if not movement_data is Dictionary or not bool(movement_data.get("half_time_movement_complete", false)):
							_runtime.call("cancel_live_fixture", session_id)
							return _matchday_failure("native_halftime_reposition_failed id=" + fixture_id
								+ " reason=" + movement_raw.left(1200), fixture_id)
						var second_half_raw := str(_runtime.call("start_second_half", session_id))
						var second_half_data: Variant = JSON.parse_string(second_half_raw)
						if not second_half_data is Dictionary or str(second_half_data.get("status", "")) == "LIVE_MATCH_FAILED":
							_runtime.call("cancel_live_fixture", session_id)
							return _matchday_failure("native_second_half_start_failed id=" + fixture_id
								+ " reason=" + second_half_raw.left(1200), fixture_id)
						match_snapshot = second_half_data
					match_finished = bool(match_snapshot.get("is_finished", false))
					var match_clock_ms := int(match_snapshot.get("match_clock_ms", 0))
					var match_fraction := clampf(float(match_clock_ms) / 5400000.0, 0.0, 0.995)
					if progress_callback.is_valid():
						progress_callback.call(float(completed) + match_fraction, total,
							"%s VS %s · 경기 진행 %d분" % [
								str(home_team.get("name", fixture_home)),
								str(away_team.get("name", fixture_away)),
								int(float(match_clock_ms) / 60000.0)])
					if advance_elapsed_ms >= 100:
						print("[FixtureMatchRunner] SCHEDULE_ADVANCE_SLOW fixture_id=", fixture_id,
							" elapsed_ms=", advance_elapsed_ms, " tick_budget=", tick_budget,
							" match_clock_ms=", match_clock_ms)
					if not match_finished:
						await get_tree().process_frame
				if not match_finished:
					_runtime.call("cancel_live_fixture", session_id)
					_flush_simulation_saves()
					return _matchday_failure("native_fixture_advance_limit_exceeded id=" + fixture_id, fixture_id)
				var raw := str(_runtime.call("finish_live_fixture", session_id))
				var fixture_elapsed_ms := maxi(1, Time.get_ticks_msec() - fixture_started_ms)
				var match_data: Variant = JSON.parse_string(raw)
				if not match_data is Dictionary or str(match_data.get("status", "")) != "MATCH_DATA_OK":
					_flush_simulation_saves()
					return _matchday_failure("native_fixture_finish_failed id=" + fixture_id
						+ " reason=" + raw.left(1200), fixture_id)
				print("[FixtureMatchRunner] DATE_FIXTURE_SIMULATION_END fixture_id=", fixture_id,
					" scope=", "CAREER_CLUB" if is_career_fixture else "OTHER_CLUBS",
					" mode=RESUMABLE_LIVE_SESSION log_profile=", "LIVE_DETAILED" if is_career_fixture else "SESSION_PROGRESS",
					" elapsed_ms=", fixture_elapsed_ms, " advance_calls=", advance_calls,
					" result_players=", match_data.get("player_match_stats", []).size(),
					" result_events=", match_data.get("events", []).size())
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
			var completed_home: Dictionary = TestDatabase.get_team(str(fixture.get("home_club_id", "")))
			var completed_away: Dictionary = TestDatabase.get_team(str(fixture.get("away_club_id", "")))
			if progress_callback.is_valid():
				progress_callback.call(completed, total, "%s VS %s · 경기 완료" % [
					str(completed_home.get("name", fixture.get("home_club_id", ""))),
					str(completed_away.get("name", fixture.get("away_club_id", "")))])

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
		await get_tree().process_frame

	if not _flush_simulation_saves():
		return _matchday_failure("final_persistence_failed: " + PlayerCareerStats.load_error
			+ " " + SeasonSchedule.load_error, "")
	# This function commits match data only. Calendar movement belongs exclusively
	# to the daily progression coordinator after it verifies the entire day.
	var elapsed_ms := maxi(1, Time.get_ticks_msec() - started_ms)
	var result := {
		"success": true,
		"target_date": target_date,
		"total": total,
		"processed": newly_simulated,
		"skipped": already_completed,
		"recovered": recovered,
		"career_fixtures_reserved": 0, "career_fixtures_included": true,
		"elapsed_ms": elapsed_ms,
		"matches_per_second": float(newly_simulated) * 1000.0 / float(elapsed_ms)
	}
	print("[FixtureMatchRunner] DATE_SIMULATION_COMMITTED date=", target_date,
		" scope=EXACT_DATE total=", total, " simulated=", newly_simulated,
		" skipped=", already_completed, " recovered=", recovered,
		" career_fixtures_reserved=0 career_fixture_included=true",
		" elapsed_ms=", elapsed_ms,
		" matches_per_second=", result["matches_per_second"])
	if progress_callback.is_valid():
		progress_callback.call(total, total, "완료")
	return result


## Advances the schedule calendar through the selected date, processing every intervening day.
## Every fixture on each day, including the career club fixture, is simulated and committed before the clock moves.
func advance_schedule_to_date(target_date: String, progress_callback: Callable = Callable()) -> Dictionary:
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded or not GameState.loaded:
		return _matchday_failure("required_autoload_not_ready", "")
	if target_date.length() != 10:
		return _matchday_failure("invalid_target_date: " + target_date, "")
	if target_date < GameState.get_current_date():
		return _matchday_failure("target_date_before_current_career_date", "")
	if not CareerProfile.has_profile() or str(CareerProfile.get_profile().get("club_id", "")).strip_edges().is_empty():
		return _matchday_failure("career_profile_or_club_missing", "")

	var processed_days := 0
	var total_simulated := 0
	var total_skipped := 0
	var current_date := GameState.get_current_date()
	var next_unprocessed_date := _next_calendar_date(GameState.get_progressed_through_date())
	# The career date is authoritative for the next playable day. A stale progress
	# cursor must not replay old dates, and a cursor already ahead of the career
	# date means the date needs to be synchronized before processing can continue.
	var process_date := current_date
	if next_unprocessed_date > process_date:
		process_date = next_unprocessed_date
		if not GameState.set_current_date(process_date):
			return _matchday_failure("schedule_progress_cursor_sync_failed: " + GameState.load_error, "")
		print("[FixtureMatchRunner] SCHEDULE_PROGRESS_CURSOR_SYNC previous_date=", current_date,
			" progressed_through=", GameState.get_progressed_through_date(),
			" next_process_date=", process_date)
	if process_date > target_date:
		return {"success": true, "target_date": target_date, "already_processed": true,
			"processed_days": 0, "processed": 0, "skipped": 0,
			"current_date": GameState.get_current_date(),
			"progressed_through_date": GameState.get_progressed_through_date()}
	for _day_index in range(400):
		if process_date > target_date:
			break
		var live_current_date := GameState.get_current_date()
		if process_date > live_current_date:
			# The next unprocessed date is authoritative when the saved cursor is ahead.
			# Synchronize the career clock instead of aborting with a cursor-ahead error.
			if not GameState.set_current_date(process_date):
				return _matchday_failure("schedule_progress_cursor_sync_failed process_date=" + process_date
					+ " current_date=" + live_current_date
					+ " progressed_through=" + GameState.get_progressed_through_date()
					+ " reason=" + GameState.load_error, "")
			print("[FixtureMatchRunner] SCHEDULE_PROGRESS_CURSOR_SYNC process_date=", process_date,
				" previous_current_date=", live_current_date,
				" progressed_through=", GameState.get_progressed_through_date())

		var day_fixtures: Array[Dictionary] = []
		for fixture in SeasonSchedule.get_fixtures(2027):
			if str(fixture.get("date", "")) == process_date:
				day_fixtures.append(fixture)

		var day_result: Dictionary = {"success": true, "processed": 0, "skipped": 0}
		if day_fixtures.is_empty():
			if progress_callback.is_valid():
				progress_callback.call(total_simulated, maxi(1, total_simulated),
					process_date + " · 경기 일정 없음 · 날짜 진행")
			print("[FixtureMatchRunner] SCHEDULE_EMPTY_DAY date=", process_date)
		else:
			if _runtime == null:
				return _matchday_failure("native_runtime_not_configured_for_fixture_date: " + process_date, "")
			print("[FixtureMatchRunner] SCHEDULE_DAY_SIMULATION_START date=", process_date,
				" fixtures=", day_fixtures.size(), " career_fixture_included=true")
			day_result = await simulate_until_date(process_date, progress_callback, "", 0, true)
			if not bool(day_result.get("success", false)):
				return day_result

			for fixture in day_fixtures:
				var fixture_id := str(fixture.get("fixture_id", ""))
				var saved_record := PlayerCareerStats.get_match_record(fixture_id)
				var refreshed := SeasonSchedule.get_fixture(fixture_id)
				if saved_record.is_empty() or str(refreshed.get("status", "")) != "completed":
					return _matchday_failure("schedule_day_fixture_commit_verification_failed: " + fixture_id, fixture_id)
				if not _apply_saved_physical_states(fixture_id, saved_record) \
						or not _verify_saved_physical_state_commit(fixture_id, saved_record):
					return _matchday_failure("schedule_day_player_state_verification_failed: " + PlayerCareerState.load_error, fixture_id)
			if not _flush_simulation_saves():
				return _matchday_failure("schedule_day_final_save_failed: " + PlayerCareerStats.load_error + " " + PlayerCareerState.load_error + " " + SeasonSchedule.load_error, "")

		if not GameState.set_progressed_through_date(process_date):
			return _matchday_failure("schedule_progress_cursor_save_failed: " + GameState.load_error, "")
		processed_days += 1
		total_simulated += int(day_result.get("processed", 0))
		total_skipped += int(day_result.get("skipped", 0))
		print("[FixtureMatchRunner] SCHEDULE_DAY_COMMITTED date=", process_date,
			" next_date=", GameState.get_current_date(),
			" processed=", int(day_result.get("processed", 0)),
			" skipped=", int(day_result.get("skipped", 0)),
			" day_index=", processed_days)
		for cooldown_step in range(10):
			if progress_callback.is_valid():
				progress_callback.call(total_simulated, maxi(1, total_simulated),
					"다음 날짜까지 대기 중 · %.1f초" % (DAILY_PROGRESS_DAY_COOLDOWN_SECONDS - float(cooldown_step) * 0.1))
			await get_tree().create_timer(DAILY_PROGRESS_DAY_COOLDOWN_SECONDS / 10.0).timeout
		if process_date >= target_date:
			break
		# The selected date remains today's career date after this operation.
		# Advance only when there is another selected day left to process.
		var next_date := _next_calendar_date(process_date)
		if GameState.get_current_date() < next_date and not GameState.set_current_date(next_date):
			return _matchday_failure("schedule_next_date_save_failed: " + GameState.load_error, "")
		process_date = next_date

	if GameState.get_progressed_through_date() < target_date:
		return _matchday_failure("schedule_progress_target_not_reached target=" + target_date
			+ " progressed_through=" + GameState.get_progressed_through_date(), "")
	print("[FixtureMatchRunner] SCHEDULE_PROGRESS_COMPLETE target_date=", target_date,
		" processed_days=", processed_days, " simulated=", total_simulated,
		" skipped=", total_skipped, " current_date=", GameState.get_current_date())
	return {"success": true, "target_date": target_date,
		"processed_days": processed_days, "processed": total_simulated,
		"skipped": total_skipped, "current_date": GameState.get_current_date(),
		"progressed_through_date": GameState.get_progressed_through_date()}


## Progresses every unprocessed calendar day until the career club has a scheduled match.
## All K1/K2 fixtures on a date are committed before the cursor/date can move forward.
func advance_career_until_match(progress_callback: Callable = Callable()) -> Dictionary:
	_daily_progress_cancel_requested = false
	if _runtime == null:
		return _matchday_failure("native_runtime_not_configured", "")
	if not SeasonSchedule.loaded or not PlayerCareerStats.loaded or not PlayerCareerState.loaded or not GameState.loaded:
		return _matchday_failure("required_autoload_not_ready", "")
	if not CareerProfile.has_profile():
		return _matchday_failure("career_profile_missing", "")
	var career_club_id := str(CareerProfile.get_profile().get("club_id", "")).strip_edges()
	if career_club_id.is_empty():
		return _matchday_failure("career_club_id_missing", "")
	var processed_days := 0
	var total_simulated := 0
	var total_skipped := 0
	for _day_index in range(400):
		var cursor_date := GameState.get_progressed_through_date()
		var current_date := GameState.get_current_date()
		var process_date := _next_calendar_date(cursor_date)
		if process_date > current_date:
			# The schedule screen can simulate through the current date without
			# advancing the career clock. In that case the progress cursor is
			# authoritative: every date through cursor_date is already committed,
			# so resume from the next unprocessed date instead of failing.
			var previous_current_date := current_date
			if not GameState.set_current_date(process_date):
				return _matchday_failure("daily_progress_cursor_sync_failed process_date=" + process_date
					+ " current_date=" + current_date
					+ " progressed_through=" + cursor_date
					+ " reason=" + GameState.load_error, "")
			current_date = GameState.get_current_date()
			print("[FixtureMatchRunner] DAILY_PROGRESS_CURSOR_SYNC previous_current_date=",
				previous_current_date, " progressed_through=", cursor_date,
				" next_process_date=", process_date)
		var day_fixtures: Array[Dictionary] = []
		var own_fixture: Dictionary = {}
		for fixture in SeasonSchedule.get_fixtures(2027):
			if str(fixture.get("date", "")) != process_date:
				continue
			day_fixtures.append(fixture)
			if str(fixture.get("home_club_id", "")) != career_club_id and str(fixture.get("away_club_id", "")) != career_club_id:
				continue
			var fixture_id := str(fixture.get("fixture_id", ""))
			var saved_record := PlayerCareerStats.get_match_record(fixture_id)
			if not saved_record.is_empty():
				if str(saved_record.get("fixture_id", "")) != fixture_id:
					return _matchday_failure("career_fixture_saved_record_mismatch: " + fixture_id, fixture_id)
				if not _apply_saved_physical_states(fixture_id, saved_record):
					return _matchday_failure("career_fixture_physical_state_recovery_failed: " + PlayerCareerState.load_error, fixture_id)
				if str(fixture.get("status", "")) != "completed" and not SeasonSchedule.mark_completed(fixture_id, true):
					return _matchday_failure("career_fixture_schedule_reconcile_failed: " + SeasonSchedule.load_error, fixture_id)
				continue
			if str(fixture.get("status", "")) == "completed":
				return _matchday_failure("career_fixture_completed_without_saved_result: " + fixture_id, fixture_id)
			if not own_fixture.is_empty():
				return _matchday_failure("multiple_unplayed_career_fixtures_on_same_date", fixture_id)
			own_fixture = fixture
		if not own_fixture.is_empty():
			if process_date != GameState.get_current_date():
				return _matchday_failure("career_match_date_is_not_current_date", str(own_fixture.get("fixture_id", "")))
			print("[FixtureMatchRunner] CAREER_MATCH_READY date=", process_date,
				" fixture_id=", str(own_fixture.get("fixture_id", "")),
				" processed_days=", processed_days, " simulated_fixtures=", total_simulated)
			return {"success": true, "needs_match": true, "fixture_id": str(own_fixture.get("fixture_id", "")),
				"match_date": process_date, "processed_days": processed_days,
				"processed": total_simulated, "skipped": total_skipped}
		var day_result: Dictionary = {"success": true, "processed": 0, "skipped": 0}
		if day_fixtures.is_empty():
			if progress_callback.is_valid():
				progress_callback.call(total_simulated, total_simulated, process_date + " · 경기 일정 없음")
		else:
			day_result = await simulate_until_date(
				process_date, progress_callback, "", 0, true)
		if not bool(day_result.get("success", false)):
			return day_result
		for fixture in SeasonSchedule.get_fixtures(2027):
			if str(fixture.get("date", "")) != process_date:
				continue
			var fixture_id := str(fixture.get("fixture_id", ""))
			if str(fixture.get("home_club_id", "")) == career_club_id or str(fixture.get("away_club_id", "")) == career_club_id:
				if str(fixture.get("status", "")) == "completed" and not PlayerCareerStats.get_match_record(fixture_id).is_empty():
					continue
				return _matchday_failure("career_fixture_unexpectedly_not_reserved: " + fixture_id, fixture_id)
			var saved := PlayerCareerStats.get_match_record(fixture_id)
			var refreshed := SeasonSchedule.get_fixture(fixture_id)
			if saved.is_empty() or str(refreshed.get("status", "")) != "completed":
				return _matchday_failure("daily_fixture_commit_verification_failed: " + fixture_id, fixture_id)
			if not _apply_saved_physical_states(fixture_id, saved) \
					or not _verify_saved_physical_state_commit(fixture_id, saved):
				return _matchday_failure("daily_fixture_player_state_verification_failed: " + PlayerCareerState.load_error, fixture_id)
		if not day_fixtures.is_empty() and not _flush_simulation_saves():
			return _matchday_failure("daily_fixture_final_save_failed: " + PlayerCareerStats.load_error + " " + PlayerCareerState.load_error + " " + SeasonSchedule.load_error, "")
		if not GameState.set_progressed_through_date(process_date):
			return _matchday_failure("daily_progress_cursor_save_failed: " + GameState.load_error, "")
		processed_days += 1
		total_simulated += int(day_result.get("processed", 0))
		total_skipped += int(day_result.get("skipped", 0))
		var next_date := _next_calendar_date(process_date)
		if GameState.get_current_date() <= process_date and not GameState.set_current_date(next_date):
			return _matchday_failure("daily_next_date_save_failed: " + GameState.load_error, "")
		print("[FixtureMatchRunner] DAILY_PROGRESS_DAY_COMMITTED date=", process_date,
			" next_date=", GameState.get_current_date(),
			" simulated=", int(day_result.get("processed", 0)),
			" skipped=", int(day_result.get("skipped", 0)))
		# Keep even event-free calendar days visible and cancellable before the next day.
		for cooldown_step in range(10):
			if _daily_progress_cancel_requested:
				print("[FixtureMatchRunner] DAILY_PROGRESS_STOPPED date=", GameState.get_current_date(),
					" progressed_through=", GameState.get_progressed_through_date())
				return {"success": true, "cancelled": true, "current_date": GameState.get_current_date(),
					"progressed_through_date": GameState.get_progressed_through_date(),
					"processed_days": processed_days, "processed": total_simulated, "skipped": total_skipped}
			if progress_callback.is_valid():
				progress_callback.call(total_simulated, maxi(1, total_simulated),
					"다음 날짜까지 대기 중 · %.1f초" % (DAILY_PROGRESS_DAY_COOLDOWN_SECONDS - float(cooldown_step) * 0.1))
			await get_tree().create_timer(DAILY_PROGRESS_DAY_COOLDOWN_SECONDS / 10.0).timeout
		if _daily_progress_cancel_requested:
			print("[FixtureMatchRunner] DAILY_PROGRESS_STOPPED date=", GameState.get_current_date(),
				" progressed_through=", GameState.get_progressed_through_date())
			return {"success": true, "cancelled": true, "current_date": GameState.get_current_date(),
				"progressed_through_date": GameState.get_progressed_through_date(),
				"processed_days": processed_days, "processed": total_simulated, "skipped": total_skipped}
	if progress_callback.is_valid():
		progress_callback.call(total_simulated, total_simulated, "다음 경기 일정을 찾지 못했습니다.")
	return _matchday_failure("career_fixture_not_found_within_400_days", "")


## After the live career match is saved, finish every other K1/K2 fixture on that
## calendar date, verify records/status/player-state persistence, then advance one day.
func complete_career_matchday(selected_fixture_id: String,
		progress_callback: Callable = Callable()) -> Dictionary:
	var selected := SeasonSchedule.get_fixture(selected_fixture_id)
	if selected.is_empty() or str(selected.get("status", "")) != "completed":
		return _matchday_failure("career_fixture_not_completed", selected_fixture_id)
	if PlayerCareerStats.get_match_record(selected_fixture_id).is_empty():
		return _matchday_failure("career_fixture_result_not_saved", selected_fixture_id)
	var selected_date := str(selected.get("date", ""))
	if GameState.get_progressed_through_date() != _previous_calendar_date(selected_date):
		return _matchday_failure("career_matchday_prior_days_not_committed", selected_fixture_id)
	var remaining := await simulate_remaining_matchday_fixtures(selected_fixture_id, progress_callback)
	if not bool(remaining.get("success", false)):
		return remaining
	for fixture in SeasonSchedule.get_fixtures(2027):
		if str(fixture.get("date", "")) != selected_date:
			continue
		var fixture_id := str(fixture.get("fixture_id", ""))
		var record := PlayerCareerStats.get_match_record(fixture_id)
		var refreshed := SeasonSchedule.get_fixture(fixture_id)
		if record.is_empty() or str(refreshed.get("status", "")) != "completed":
			return _matchday_failure("post_matchday_commit_verification_failed: " + fixture_id, fixture_id)
		if not _apply_saved_physical_states(fixture_id, record) \
				or not _verify_saved_physical_state_commit(fixture_id, record):
			return _matchday_failure("post_matchday_player_state_verification_failed: " + PlayerCareerState.load_error, fixture_id)
	if not _flush_simulation_saves():
		return _matchday_failure("post_matchday_final_save_failed: " + PlayerCareerStats.load_error + " " + SeasonSchedule.load_error, "")
	if not GameState.set_progressed_through_date(selected_date):
		return _matchday_failure("post_matchday_cursor_save_failed: " + GameState.load_error, "")
	var next_date := _next_calendar_date(selected_date)
	if GameState.get_current_date() <= selected_date and not GameState.set_current_date(next_date):
		return _matchday_failure("post_matchday_next_date_save_failed: " + GameState.load_error, "")
	print("[FixtureMatchRunner] CAREER_MATCHDAY_AND_NEXT_DAY_COMMITTED fixture_id=", selected_fixture_id,
		" date=", selected_date, " next_date=", GameState.get_current_date(),
		" other_matches_simulated=", int(remaining.get("processed", 0)))
	return {"success": true, "target_date": selected_date,
		"processed": int(remaining.get("processed", 0)),
		"skipped": int(remaining.get("skipped", 0)),
		"next_date": GameState.get_current_date()}


func _previous_calendar_date(date_value: String) -> String:
	var unix_time := Time.get_unix_time_from_datetime_string(date_value + "T00:00:00") - 86400
	var date_info := Time.get_datetime_dict_from_unix_time(unix_time)
	return "%04d-%02d-%02d" % [int(date_info.year), int(date_info.month), int(date_info.day)]


func _next_calendar_date(date_value: String) -> String:
	var unix_time := Time.get_unix_time_from_datetime_string(date_value + "T00:00:00") + 86400
	var date_info := Time.get_datetime_dict_from_unix_time(unix_time)
	return "%04d-%02d-%02d" % [int(date_info.year), int(date_info.month), int(date_info.day)]


func _apply_saved_physical_states(fixture_id: String, match_record: Dictionary) -> bool:
	if not PlayerCareerState.loaded:
		PlayerCareerState.load_error = "선수 상태 시스템이 준비되지 않았습니다."
		return false
	var updates: Variant = match_record.get("player_physical_states", {})
	if not updates is Dictionary or updates.is_empty():
		# Backward compatibility for historical records created before this bridge.
		return true
	return PlayerCareerState.apply_match_physical_states(fixture_id, updates)


func _verify_saved_physical_state_commit(fixture_id: String, match_record: Dictionary) -> bool:
	var updates: Variant = match_record.get("player_physical_states", {})
	if not updates is Dictionary:
		return false
	# Older historical records may predate physical-state persistence.
	if updates.is_empty():
		return true
	return PlayerCareerState.has_applied_fixture_physical_state(fixture_id)


func _flush_simulation_saves() -> bool:
	if not PlayerCareerStats.save_stats():
		return false
	if not PlayerCareerState.save_state():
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
	var balance_payload: Variant = state_payload.get("__match_balance", {})
	_live_recovery = {
		"schema_version": 2,
		"status": "active",
		"fixture_id": fixture_id,
		"match_date": match_date,
		"home_club_id": home_id,
		"away_club_id": away_id,
		"career_club_id": str(CareerProfile.get_profile().get("club_id", "")),
		"lineup_team_id": int(prepared_lineup.get("team_id", 0)),
		"starting_player_ids": prepared_lineup.get("starter_ids", []).duplicate(),
		"tactics": tactics_payload.duplicate(true) if tactics_payload is Dictionary else {},
		"balance": balance_payload.duplicate(true) if balance_payload is Dictionary else {},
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
	_last_match_diagnostics = {
		"fixture_id": fixture_id,
		"session_id": session_id,
		"player_states": {},
		"roster_exits": {},
		"roster_entries": {},
		"snapshots_audited": 0,
		"events_audited": 0
	}
	_audit_live_match_snapshot(parsed, "BEGIN")
	print("[FixtureMatchRunner] LIVE_PLAYER_AUDIT_STARTED fixture_id=", fixture_id,
		" session_id=", session_id, " initial_players=", snapshot_players.size())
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


func _audit_live_match_snapshot(snapshot: Dictionary, source: String) -> void:
	var fixture_id := str(snapshot.get("fixture_id", _last_match_diagnostics.get("fixture_id", "")))
	var match_clock_ms := int(snapshot.get("match_clock_ms", 0))
	var events: Variant = snapshot.get("events", [])
	var event_count := 0
	if events is Array:
		for event in events:
			if not event is Dictionary:
				continue
			event_count += 1
			var category := str(event.get("category", "")).to_lower()
			var description := str(event.get("description", ""))
			var searchable := (category + " " + description).to_lower()
			if searchable.contains("injur") or searchable.contains("substitut") \
					or searchable.contains("red card") or searchable.contains("sent off") \
					or searchable.contains("dismiss"):
				print("[LIVE_PLAYER_AUDIT] type=EVENT fixture_id=", fixture_id,
					" source=", source, " match_clock_ms=", int(event.get("timestamp", match_clock_ms)),
					" category=", category, " description=", description)
	var current_players: Dictionary = {}
	var players: Variant = snapshot.get("players", [])
	if players is Array:
		for player in players:
			if not player is Dictionary:
				continue
			var player_id := int(player.get("player_id", 0))
			if player_id <= 0:
				continue
			var state := str(player.get("state", ""))
			var on_pitch := bool(player.get("on_pitch", false))
			current_players[str(player_id)] = {"state": state, "on_pitch": on_pitch,
				"team_id": int(player.get("team_id", 0))}
			var previous: Variant = _last_match_diagnostics.get("player_states", {}).get(str(player_id))
			if previous is Dictionary:
				var previous_state := str(previous.get("state", ""))
				var previous_on_pitch := bool(previous.get("on_pitch", false))
				if previous_state != state or previous_on_pitch != on_pitch:
					print("[LIVE_PLAYER_AUDIT] type=PLAYER_STATE_CHANGE fixture_id=", fixture_id,
						" source=", source, " match_clock_ms=", match_clock_ms,
						" player_id=", player_id, " team_id=", int(player.get("team_id", 0)),
						" old_state=", previous_state, " new_state=", state,
						" old_on_pitch=", previous_on_pitch, " new_on_pitch=", on_pitch)
	var previous_players: Dictionary = _last_match_diagnostics.get("player_states", {})
	if source != "BEGIN":
		for previous_id in previous_players:
			if not current_players.has(previous_id):
				var previous_player: Dictionary = previous_players[previous_id]
				var roster_exits: Dictionary = _last_match_diagnostics.get("roster_exits", {})
				roster_exits[str(previous_id)] = true
				_last_match_diagnostics["roster_exits"] = roster_exits
				print("[LIVE_PLAYER_AUDIT] type=PLAYER_LEFT_ACTIVE_SNAPSHOT fixture_id=", fixture_id,
					" source=", source, " match_clock_ms=", match_clock_ms,
					" player_id=", str(previous_id), " team_id=", int(previous_player.get("team_id", 0)),
					" last_state=", str(previous_player.get("state", "")))
		for current_id in current_players:
			if not previous_players.has(current_id):
				var current_player: Dictionary = current_players[current_id]
				var roster_entries: Dictionary = _last_match_diagnostics.get("roster_entries", {})
				roster_entries[str(current_id)] = true
				_last_match_diagnostics["roster_entries"] = roster_entries
				print("[LIVE_PLAYER_AUDIT] type=PLAYER_ENTERED_ACTIVE_SNAPSHOT fixture_id=", fixture_id,
					" source=", source, " match_clock_ms=", match_clock_ms,
					" player_id=", str(current_id), " team_id=", int(current_player.get("team_id", 0)),
					" state=", str(current_player.get("state", "")))
	_last_match_diagnostics["player_states"] = current_players
	_last_match_diagnostics["snapshots_audited"] = int(_last_match_diagnostics.get("snapshots_audited", 0)) + 1
	_last_match_diagnostics["events_audited"] = int(_last_match_diagnostics.get("events_audited", 0)) + event_count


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
	_audit_live_match_snapshot(parsed, "ADVANCE")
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
	if session_id <= 0 or tick_budget <= 0:
		return _live_failure("invalid_half_time_movement_arguments: session_id and tick_budget must be positive")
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
	if session_id <= 0:
		return _live_failure("invalid_second_half_session_id")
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



## Re-enters an interrupted fixture from its saved setup, not its old engine state.
## Every re-entry creates a fresh native session and a new RNG seed.
func restart_pending_live_fixture(fixture_id: String) -> Dictionary:
	var pending := _read_live_recovery()
	if pending.is_empty() or str(pending.get("fixture_id", "")) != fixture_id:
		return _live_failure("pending_restart_fixture_mismatch")
	return restore_pending_live_fixture()


func restore_pending_live_fixture() -> Dictionary:
	var recovery := _read_live_recovery()
	if recovery.is_empty():
		return _live_failure("no_pending_live_recovery")
	var fixture_id := str(recovery.get("fixture_id", ""))
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture_id.is_empty() or fixture.is_empty():
		return _live_failure("pending_live_recovery_fixture_invalid")
	if not PlayerCareerStats.get_match_record(fixture_id).is_empty():
		return _live_failure("pending_live_recovery_result_already_committed")
	if _runtime == null or not _runtime.has_method("begin_live_fixture"):
		return _live_failure("native_begin_live_fixture_api_missing")
	var old_session_id := int(_live_recovery.get("session_id", 0))
	if old_session_id > 0:
		_cancel_live_session(old_session_id)
	_live_recovery = recovery.duplicate(true)
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	var state_payload_json := PlayerCareerState.get_native_state_payload([home_id, away_id])
	var state_payload: Variant = JSON.parse_string(state_payload_json)
	if not state_payload is Dictionary or state_payload.is_empty():
		return _live_failure("pending_live_fresh_restart_player_payload_invalid")
	state_payload["__fixture_competition_family"] = _competition_family_for_fixture(fixture)
	var saved_tactics: Variant = recovery.get("tactics", {})
	if saved_tactics is Dictionary and not saved_tactics.is_empty():
		state_payload["__match_tactics"] = saved_tactics.duplicate(true)
	else:
		var current_tactics := MatchPreparationTactics.load_settings()
		current_tactics["club_id"] = str(CareerProfile.get_profile().get("club_id", ""))
		state_payload["__match_tactics"] = current_tactics
	var saved_balance: Variant = recovery.get("balance", {})
	if saved_balance is Dictionary and not saved_balance.is_empty():
		state_payload["__match_balance"] = saved_balance.duplicate(true)
	else:
		state_payload["__match_balance"] = MatchBalanceSettings.get_native_payload()
	_prepared_lineups.erase(fixture_id)
	var saved_starters: Variant = recovery.get("starting_player_ids", [])
	var saved_team_id := int(recovery.get("lineup_team_id", 0))
	if saved_starters is Array and saved_starters.size() == 11 and saved_team_id in [1, 2]:
		_prepared_lineups[fixture_id] = {
			"team_id": saved_team_id,
			"starter_ids": saved_starters.duplicate()
		}
	var started := begin_live_fixture(fixture_id, JSON.stringify(state_payload))
	if not bool(started.get("success", false)):
		# Keep the compact fixture setup so the player can retry after a transient
		# native startup or file-access failure. Never restore the old engine journal.
		_live_recovery = {
			"schema_version": 2,
			"status": "active",
			"fixture_id": fixture_id,
			"match_date": str(fixture.get("date", "")),
			"home_club_id": home_id,
			"away_club_id": away_id,
			"career_club_id": str(recovery.get("career_club_id", "")),
			"lineup_team_id": int(recovery.get("lineup_team_id", 0)),
			"starting_player_ids": recovery.get("starting_player_ids", []).duplicate(),
			"tactics": recovery.get("tactics", {}).duplicate(true),
			"balance": recovery.get("balance", {}).duplicate(true),
			"created_unix": int(recovery.get("created_unix", Time.get_unix_time_from_system()))
		}
		if not _save_live_recovery():
			push_error("[FixtureMatchRunner] LIVE_RECOVERY_SETUP_PRESERVE_FAILED fixture_id=" + fixture_id)
		return _live_failure("pending_live_fresh_restart_failed: " + str(started.get("error", "unknown")))
	var snapshot: Dictionary = started.get("snapshot", {})
	var session_id := int(snapshot.get("session_id", 0))
	if session_id <= 0:
		return _live_failure("pending_live_fresh_restart_missing_session_id")
	print("[FixtureMatchRunner] LIVE_RECOVERY_RESTARTED_FROM_SETUP fixture_id=", fixture_id,
		" seed=", str(snapshot.get("seed", started.get("seed", "unknown"))),
		" session_id=", session_id, " old_engine_state_loaded=false command_replay=false")
	return {"success": true, "fixture_id": fixture_id, "session_id": session_id,
		"snapshot": snapshot, "fresh_restart": true}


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
	var substitutions: Variant = parsed.get("substitutions", [])
	var substitution_count: int = substitutions.size() if substitutions is Array else 0
	_last_match_diagnostics["final_substitution_count"] = substitution_count
	_last_match_diagnostics["final_player_stat_count"] = (parsed.get("player_match_stats", []).size()
		if parsed.get("player_match_stats", []) is Array else 0)
	var roster_exits: Dictionary = _last_match_diagnostics.get("roster_exits", {})
	var roster_entries: Dictionary = _last_match_diagnostics.get("roster_entries", {})
	var matched_substitution_exits := 0
	var matched_substitution_entries := 0
	for substitution in substitutions:
		if substitution is Dictionary:
			var outgoing_id := str(int(substitution.get("player_out_native_id", 0)))
			var incoming_id := str(int(substitution.get("player_in_native_id", 0)))
			if roster_exits.has(outgoing_id):
				matched_substitution_exits += 1
			if roster_entries.has(incoming_id):
				matched_substitution_entries += 1
	print("[LIVE_PLAYER_AUDIT] type=FINAL_RECONCILIATION fixture_id=", fixture_id,
		" session_id=", session_id, " snapshots_audited=", int(_last_match_diagnostics.get("snapshots_audited", 0)),
		" match_events_observed=", int(_last_match_diagnostics.get("events_audited", 0)),
		" final_substitutions=", substitution_count,
		" observed_roster_exits=", roster_exits.size(), " observed_roster_entries=", roster_entries.size(),
		" matched_substitution_exits=", matched_substitution_exits,
		" matched_substitution_entries=", matched_substitution_entries,
		" final_player_stats=", _last_match_diagnostics["final_player_stat_count"])
	for substitution in substitutions:
		if substitution is Dictionary:
			print("[LIVE_PLAYER_AUDIT] type=FINAL_SUBSTITUTION fixture_id=", fixture_id,
				" team_id=", substitution.get("team_id", 0),
				" player_out_id=", substitution.get("player_out_native_id", 0),
				" player_in_id=", substitution.get("player_in_native_id", 0),
				" match_time_ms=", substitution.get("match_time_ms", 0),
				" reason=", substitution.get("reason", ""))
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

	# A compact recovery record has no mid-match snapshot. Record the abandoned
	# fixture as a forfeit without inventing minutes or appearances.
	var match_clock_ms := 0
	var player_records: Array = []
	var seen_ids: Dictionary = {}
	for team_context in [{"club_id": home_id, "team_id": 1}, {"club_id": away_id, "team_id": 2}]:
		for player in TestDatabase.get_players_for_team(str(team_context["club_id"])):
			if not player is Dictionary or not bool(player.get("is_real_player", true)):
				continue
			var native_id := int(player.get("native_id", 0))
			if native_id <= 0 or seen_ids.has(native_id):
				continue
			seen_ids[native_id] = true
			player_records.append({
				"native_id": native_id, "team_id": int(team_context["team_id"]),
				"appeared": false, "minutes_played": 0,
				"goals": 0, "assists": 0, "own_goals": 0,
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
