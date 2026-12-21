extends Node
## Executes only fixtures registered in SeasonSchedule and persists their authoritative results.

var _runtime: Object


func _ready() -> void:
	print("[FixtureMatchRunner] FIXTURE_MATCH_RUNNER_READY")


func configure(runtime: Object) -> bool:
	if runtime == null or not runtime.has_method("simulate_fixture_match_data"):
		push_error("[FixtureMatchRunner] Native fixture API is unavailable.")
		return false
	_runtime = runtime
	return true


func play_fixture(fixture_id: String) -> bool:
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

	# Recovery path: the player result may have been saved before a schedule write failed.
	var saved_record := PlayerCareerStats.get_match_record(fixture_id)
	if not saved_record.is_empty():
		if str(saved_record.get("fixture_id", "")) != fixture_id:
			return _fail("saved_match_record_fixture_mismatch")
		if str(fixture.get("status", "")) == "completed":
			return true
		if not SeasonSchedule.mark_completed(fixture_id, true):
			return _fail("schedule_reconcile_failed: " + SeasonSchedule.load_error)
		print("[FixtureMatchRunner] FIXTURE_RECOVERED id=", fixture_id)
		return true
	if str(fixture.get("status", "")) == "completed":
		return _fail("completed_fixture_has_no_saved_player_stats: " + fixture_id)

	# PlayerCareerState already returns a serialized JSON object. Validate it,
	# then pass that JSON text unchanged to Rust (do not stringify the String again).
	var state_payload_json := PlayerCareerState.get_native_state_payload([home_id, away_id])
	var state_payload: Variant = JSON.parse_string(state_payload_json)
	if not state_payload is Dictionary:
		return _fail("invalid_player_state_payload: expected JSON object")
	if state_payload.is_empty():
		return _fail("empty_player_state_payload: no eligible players for fixture")

	var payload := str(_runtime.call(
		"simulate_fixture_match_data",
		fixture_id, match_date, home_id, away_id, state_payload_json
	))
	var parsed: Variant = JSON.parse_string(payload)
	if not parsed is Dictionary or str(parsed.get("status", "")) != "MATCH_DATA_OK":
		return _fail("native_match_failed: " + payload.left(1200))

	if not PlayerCareerStats.record_completed_fixture(fixture, parsed, true):
		return _fail("player_stats_save_failed: " + PlayerCareerStats.load_error)
	if not SeasonSchedule.mark_completed(fixture_id, true):
		return _fail("stats_saved_schedule_pending: " + SeasonSchedule.load_error)

	print("[FixtureMatchRunner] FIXTURE_RESULT_COMMITTED id=", fixture_id,
		" score=", parsed.get("home_score", 0), "-", parsed.get("away_score", 0),
		" players=", parsed.get("player_match_stats", []).size())
	return true


func _fail(reason: String) -> bool:
	push_error("[FixtureMatchRunner] " + reason)
	return false
