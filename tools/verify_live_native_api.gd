extends SceneTree

const REQUIRED_METHODS := ["preview_fixture_lineup", "simulate_fixture_match_data", "simulate_fixture_batch_match_data", "begin_live_fixture", "advance_live_fixture", "advance_half_time_movement", "start_second_half", "get_live_fixture_snapshot", "queue_live_player_action", "cancel_live_fixture", "finish_live_fixture"]

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var extension_path := "res://dll/fc_sim_native.gdextension"
	var native_path := "res://dll/fc_sim_native.dll"
	if not FileAccess.file_exists(extension_path) or (OS.get_name() == "Windows" and not FileAccess.file_exists(native_path)):
		push_error("LIVE_NATIVE_API_FAIL extension_or_library_missing")
		quit(1)
		return
	if not ClassDB.class_exists("OpenFootballRuntime"):
		push_error("LIVE_NATIVE_API_FAIL class_not_registered=OpenFootballRuntime")
		quit(1)
		return
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		push_error("LIVE_NATIVE_API_FAIL class_instantiation_failed")
		quit(1)
		return
	var missing: Array[String] = []
	for method_name in REQUIRED_METHODS:
		if not runtime.has_method(method_name):
			missing.append(method_name)
	if not missing.is_empty():
		push_error("LIVE_NATIVE_API_FAIL missing_methods=" + ",".join(PackedStringArray(missing)))
		quit(1)
		return
	print("LIVE_NATIVE_API_OK methods=", ",".join(PackedStringArray(REQUIRED_METHODS)))

	var scene_root := get_root()
	var career_profile: Node = scene_root.get_node_or_null("CareerProfile")
	var season_schedule: Node = scene_root.get_node_or_null("SeasonSchedule")
	var player_career_state: Node = scene_root.get_node_or_null("PlayerCareerState")
	var test_database: Node = scene_root.get_node_or_null("TestDatabase")
	if career_profile == null or season_schedule == null or player_career_state == null or test_database == null:
		push_error("LIVE_NATIVE_LINEUP_FAIL required_autoload_missing")
		quit(1)
		return
	if not bool(season_schedule.get("loaded")) or not bool(player_career_state.get("loaded")) or not bool(test_database.get("loaded")):
		push_error("LIVE_NATIVE_LINEUP_FAIL required_autoload_not_ready")
		quit(1)
		return

	# Disposable in-memory career player; safe mode redirects autoload persistence.
	var sample_player: Dictionary = {}
	for candidate in test_database.get("players"):
		if str(candidate.get("club_id", "")) == "SUWON_BLUEWINGS" and str(candidate.get("position", "")) == "FW":
			if candidate.get("source_attributes", null) is Dictionary:
				sample_player = candidate
				break
	if sample_player.is_empty():
		push_error("LIVE_NATIVE_LINEUP_FAIL no_suitable_disposable_player_template")
		quit(1)
		return
	var disposable_native_id := int(test_database.call("get_next_native_id"))
	if disposable_native_id <= 0 or disposable_native_id > 4294967295:
		push_error("LIVE_NATIVE_LINEUP_FAIL disposable_native_id_unavailable")
		quit(1)
		return
	career_profile.set("profile", {
		"name": "SAFE_VERIFY_PLAYER",
		"native_id": disposable_native_id,
		"age": int(sample_player.get("age", 20)),
		"club_id": "SUWON_BLUEWINGS",
		"position": "FW",
		"role": "",
		"shirt_number": 99,
		"preferred_foot": "오른발",
		"photo_path": "",
		"created_season": 2027,
		"source_attributes": sample_player.get("source_attributes", {}).duplicate(true)
	})
	player_career_state.player_states[str(disposable_native_id)] = {
		"condition": 9000, "fitness": 9000, "is_injured": false, "is_banned": false
	}
	print("LIVE_NATIVE_SAFE_PROFILE_READY native_id=", disposable_native_id, " persistence=isolated")
	var career: Dictionary = career_profile.call("get_profile")
	var career_club_id := str(career.get("club_id", ""))
	var selected_fixture: Dictionary = {}
	for fixture in season_schedule.call("get_fixtures", 2027):
		if str(fixture.get("status", "")) == "completed":
			continue
		if career_club_id == str(fixture.get("home_club_id", "")) or career_club_id == str(fixture.get("away_club_id", "")):
			selected_fixture = fixture
			break
	if selected_fixture.is_empty():
		print("LIVE_NATIVE_LINEUP_SKIPPED reason=no_uncompleted_fixture_for_career_club")
		quit(0)
		return

	var fixture_id := str(selected_fixture.get("fixture_id", ""))
	var match_date := str(selected_fixture.get("date", ""))
	var home_id := str(selected_fixture.get("home_club_id", ""))
	var away_id := str(selected_fixture.get("away_club_id", ""))
	var career_team_id := 1 if career_club_id == home_id else 2
	var career_native_id := int(career.get("native_id", 0))
	var payload_json := str(player_career_state.call("get_native_state_payload", [home_id, away_id]))
	var payload: Variant = JSON.parse_string(payload_json)
	if not payload is Dictionary or payload.is_empty():
		push_error("LIVE_NATIVE_LINEUP_FAIL invalid_player_state_payload")
		quit(1)
		return

	var preview_raw := str(runtime.call("preview_fixture_lineup", match_date, home_id, away_id, payload_json))
	var preview: Variant = JSON.parse_string(preview_raw)
	if not preview is Dictionary or str(preview.get("status", "")) != "LINEUP_PREVIEW_OK":
		push_error("LIVE_NATIVE_LINEUP_PREVIEW_FAIL response=" + preview_raw.left(1200))
		quit(1)
		return
	var career_team: Variant = preview.get("home", {}) if career_team_id == 1 else preview.get("away", {})
	var starters: Variant = career_team.get("starters", []) if career_team is Dictionary else []
	var expected_ids: Dictionary = {}
	var career_slot := ""
	if starters is Array:
		for player in starters:
			if not player is Dictionary:
				continue
			var starter_id := int(player.get("native_id", 0))
			if starter_id <= 0 or expected_ids.has(starter_id):
				push_error("LIVE_NATIVE_LINEUP_PREVIEW_FAIL invalid_or_duplicate_starter_id")
				quit(1)
				return
			expected_ids[starter_id] = true
			if starter_id == career_native_id and bool(player.get("is_career_player", false)):
				career_slot = str(player.get("position_slot", ""))
	if not starters is Array or starters.size() != 11 or expected_ids.size() != 11 or career_slot.is_empty():
		push_error("LIVE_NATIVE_LINEUP_PREVIEW_FAIL career_player_not_in_valid_starting_xi native_id=" + str(career_native_id))
		quit(1)
		return
	print("LIVE_NATIVE_LINEUP_PREVIEW_OK fixture=", fixture_id, " native_id=", career_native_id,
		" team_id=", career_team_id, " starters=11 position_slot=", career_slot)

	# Construct the native live session but intentionally advance zero simulation ticks.
	var begin_raw := str(runtime.call("begin_live_fixture", fixture_id, match_date, home_id, away_id, payload_json))
	var begin_result: Variant = JSON.parse_string(begin_raw)
	if not begin_result is Dictionary or str(begin_result.get("status", "")) == "LIVE_MATCH_FAILED":
		push_error("LIVE_NATIVE_BEGIN_FAIL response=" + begin_raw.left(1200))
		quit(1)
		return
	var session_id := int(begin_result.get("session_id", 0))
	if session_id <= 0:
		push_error("LIVE_NATIVE_BEGIN_FAIL missing_session_id response=" + begin_raw.left(1200))
		quit(1)
		return

	var snapshot_raw := str(runtime.call("get_live_fixture_snapshot", session_id))
	var initial_snapshot: Variant = JSON.parse_string(snapshot_raw)
	if not initial_snapshot is Dictionary or str(initial_snapshot.get("status", "")) == "LIVE_MATCH_FAILED":
		var cleanup_raw := str(runtime.call("cancel_live_fixture", session_id))
		push_error("LIVE_NATIVE_INITIAL_SNAPSHOT_FAIL response=" + snapshot_raw.left(1200) + " cleanup=" + cleanup_raw.left(300))
		quit(1)
		return
	var live_players: Variant = initial_snapshot.get("players", [])
	var live_ids: Dictionary = {}
	if live_players is Array:
		for player in live_players:
			if player is Dictionary and int(player.get("team_id", 0)) == career_team_id and bool(player.get("on_pitch", false)):
				var live_id := int(player.get("player_id", 0))
				if live_id <= 0 or live_ids.has(live_id):
					live_ids.clear()
					break
				live_ids[live_id] = true
	var lineup_matches := live_ids.size() == 11 and live_ids.has(career_native_id)
	if lineup_matches:
		for expected_id in expected_ids.keys():
			if not live_ids.has(expected_id):
				lineup_matches = false
				break
	if lineup_matches:
		for live_id in live_ids.keys():
			if not expected_ids.has(live_id):
				lineup_matches = false
				break

	# Always dispose of the session, including on an XI mismatch.
	var cancel_raw := str(runtime.call("cancel_live_fixture", session_id))
	var cancel_result: Variant = JSON.parse_string(cancel_raw)
	if not cancel_result is Dictionary or str(cancel_result.get("status", "")) != "LIVE_MATCH_CANCELLED":
		push_error("LIVE_NATIVE_CANCEL_FAIL session_id=" + str(session_id) + " response=" + cancel_raw.left(1200))
		quit(1)
		return
	print("LIVE_NATIVE_SESSION_CANCELLED session_id=", session_id, " ticks_advanced=0")
	print("LIVE_NATIVE_INITIAL_SNAPSHOT_OK status=", str(initial_snapshot.get("status", "")), " players=", live_players.size() if live_players is Array else 0)
	if not lineup_matches:
		push_error("LIVE_NATIVE_STARTING_XI_FAIL fixture=" + fixture_id + " expected=11 actual=" + str(live_ids.size()) + " career_native_id=" + str(career_native_id))
		quit(1)
		return
	print("LIVE_NATIVE_STARTING_XI_CONFIRMED fixture=", fixture_id, " native_id=", career_native_id,
		" team_id=", career_team_id, " starters=11 preview_matches_initial_snapshot=true simulation_started=false")
	print("LIVE_NATIVE_RUNTIME_IDENTITY_OK fixture=", fixture_id, " session_cancelled=true")
	quit(0)
