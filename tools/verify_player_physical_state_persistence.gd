extends SceneTree

const TEST_FIXTURE_ID := "__open_football_physical_state_idempotency__"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var state_store: Node = root.get_node_or_null("PlayerCareerState")
	if state_store == null or not bool(state_store.get("loaded")):
		_fail("player_career_state_not_ready")
		return

	var test_database: Node = root.get_node_or_null("TestDatabase")
	if test_database == null or not bool(test_database.get("loaded")):
		_fail("test_database_not_ready")
		return
	var players: Array = test_database.call("get_players_for_team", "SUWON_BLUEWINGS")
	var probe_native_id := 0
	for player in players:
		if player is Dictionary and bool(player.get("is_real_player", true)):
			probe_native_id = int(player.get("native_id", 0))
			if probe_native_id > 0:
				break
	if probe_native_id <= 0:
		_fail("no_real_player_native_id")
		return

	var original_states: Dictionary = state_store.get("player_states").duplicate(true)
	var original_ledger: Dictionary = state_store.get("applied_fixture_ids").duplicate(true)
	var updates: Dictionary = {}
	updates[str(probe_native_id)] = {
		"condition": 7654,
		"fitness": 8123,
		"is_injured": true,
		"is_banned": false,
		"of_player_attributes": {
			"condition": 7654,
			"fitness": 8123,
			"is_injured": true,
			"injury_days_remaining": 12,
			"recovery_days_remaining": 5
		},
		"of_player_load": {
			"minutes_last_7": 88.5,
			"physical_load_7": 93.25,
			"recovery_debt": 44.0,
			"last_decay_day_ordinal": 740000
		},
		"of_player_development": {
			"snapshot_version": 1,
			"test_marker": "open_football_development_round_trip"
		}
	}

	if not bool(state_store.call("apply_match_physical_states", TEST_FIXTURE_ID, updates)):
		state_store.set("player_states", original_states)
		state_store.set("applied_fixture_ids", original_ledger)
		state_store.call("save_state")
		_fail("first_physical_state_commit_failed: " + str(state_store.get("load_error")))
		return
	var after_first: Dictionary = state_store.call("get_player_state_by_native_id", probe_native_id)
	if int(after_first.get("condition", 0)) != 7654 or int(after_first.get("fitness", 0)) != 8123:
		_fail("first_physical_state_values_not_applied")
		return

	var conflicting_retry: Dictionary = {}
	conflicting_retry[str(probe_native_id)] = {
		"condition": 1000,
		"fitness": 1000,
		"is_injured": false,
		"is_banned": true,
		"of_player_attributes": {},
		"of_player_load": {}
	}
	if not bool(state_store.call("apply_match_physical_states", TEST_FIXTURE_ID, conflicting_retry)):
		_fail("idempotent_retry_rejected")
		return
	var after_retry: Dictionary = state_store.call("get_player_state_by_native_id", probe_native_id)
	if int(after_retry.get("condition", 0)) != 7654 or int(after_retry.get("fitness", 0)) != 8123:
		_fail("duplicate_fixture_changed_player_state")
		return
	if not bool(after_retry.get("is_injured", false)):
		_fail("injury_state_not_preserved")
		return
	if int(after_retry.get("of_player_attributes", {}).get("injury_days_remaining", 0)) != 12:
		_fail("injury_duration_not_preserved")
		return
	if float(after_retry.get("of_player_load", {}).get("physical_load_7", 0.0)) != 93.25:
		_fail("open_football_load_not_preserved")
		return
	if str(after_retry.get("of_player_development", {}).get("test_marker", "")) != "open_football_development_round_trip":
		_fail("open_football_development_state_not_preserved")
		return

	var payload: Variant = JSON.parse_string(str(state_store.call("get_native_state_payload", ["SUWON_BLUEWINGS"])))
	if not payload is Dictionary or not payload.has(str(probe_native_id)):
		_fail("native_state_payload_missing_probe_player")
		return
	var payload_player: Dictionary = payload[str(probe_native_id)]
	var payload_attributes: Variant = payload_player.get("of_player_attributes", {})
	var payload_load: Variant = payload_player.get("of_player_load", {})
	var payload_development: Variant = payload_player.get("of_player_development", {})
	if not payload_attributes is Dictionary or not payload_load is Dictionary or not payload_development is Dictionary:
		_fail("native_payload_missing_open_football_physical_or_development_fields")
		return

	var reload_store := Node.new()
	reload_store.set_script(load("res://scripts/systems/player_career_state.gd"))
	reload_store.set("save_path", state_store.get("save_path"))
	var reload_ok := bool(reload_store.call("load_state"))
	var reloaded_player: Dictionary = reload_store.call("get_player_state_by_native_id", probe_native_id)
	var reloaded_ledger: Dictionary = reload_store.get("applied_fixture_ids")
	if not reload_ok or not reloaded_ledger.has(TEST_FIXTURE_ID):
		reload_store.free()
		_fail("physical_state_ledger_save_reload_failed")
		return
	if int(reloaded_player.get("condition", 0)) != 7654 or float(reloaded_player.get("of_player_load", {}).get("physical_load_7", 0.0)) != 93.25:
		reload_store.free()
		_fail("physical_state_save_reload_value_mismatch")
		return
	if str(reloaded_player.get("of_player_development", {}).get("test_marker", "")) != "open_football_development_round_trip":
		reload_store.free()
		_fail("open_football_development_save_reload_mismatch")
		return
	reload_store.free()

	state_store.set("player_states", original_states)
	state_store.set("applied_fixture_ids", original_ledger)
	if not bool(state_store.call("save_state")):
		_fail("could_not_restore_original_safe_verify_state")
		return

	print("[PlayerPhysicalState] PHYSICAL_STATE_PERSISTENCE_OK fixture_idempotency=true open_football_physical_and_development_fields=true save_reload=true original_state_restored=true")
	quit(0)


func _fail(reason: String) -> void:
	push_error("[PlayerPhysicalState] FAILED reason=" + reason)
	quit(1)
