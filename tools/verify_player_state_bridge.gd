extends Node

func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

	var test_database: Node = get_node_or_null("/root/TestDatabase")
	var player_career_state: Node = get_node_or_null("/root/PlayerCareerState")
	if test_database == null or not bool(test_database.get("loaded")):
		push_error("[PlayerStateBridgeTest] K League database did not load")
		get_tree().quit(1)
		return
	if player_career_state == null or not bool(player_career_state.get("loaded")):
		push_error("[PlayerStateBridgeTest] Player state store did not load: " + (str(player_career_state.get("load_error")) if player_career_state != null else "autoload missing"))
		get_tree().quit(1)
		return
	print("[PlayerStateBridgeTest] STAGE=load_gdextension")
	var extension_resource: Resource = ResourceLoader.load("res://fc_sim_native.gdextension")
	if extension_resource == null:
		push_error("[PlayerStateBridgeTest] Could not load fc_sim_native.gdextension")
		get_tree().quit(1)
		return
	await get_tree().process_frame
	print("[PlayerStateBridgeTest] STAGE=check_native_class")
	if not ClassDB.class_exists("OpenFootballRuntime"):
		push_error("[PlayerStateBridgeTest] OpenFootballRuntime GDExtension is not registered")
		get_tree().quit(1)
		return

	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null or not runtime.has_method("simulate_kleague_match_data"):
		push_error("[PlayerStateBridgeTest] State-aware match API is unavailable")
		get_tree().quit(1)
		return

	var native_method_args := -1
	for method_info in runtime.get_method_list():
		if str(method_info.get("name", "")) == "simulate_kleague_match_data":
			native_method_args = (method_info.get("args", []) as Array).size()
			break
	if native_method_args != 3:
		push_error("[PlayerStateBridgeTest] Native API signature mismatch: expected 3 arguments, found " + str(native_method_args) + ". Check that the latest DLL was copied to the active Godot configuration.")
		get_tree().quit(1)
		return

	var payload: Variant = JSON.parse_string(player_career_state.call("get_native_state_payload", ["SUWON_BLUEWINGS", "FC_SEOUL"]))
	if not payload is Dictionary:
		push_error("[PlayerStateBridgeTest] Could not build player-state JSON payload")
		get_tree().quit(1)
		return

	var home_players: Array = test_database.call("get_players_for_team", "SUWON_BLUEWINGS")
	if home_players.is_empty():
		push_error("[PlayerStateBridgeTest] Suwon Bluewings roster is empty")
		get_tree().quit(1)
		return
	var probe_player: Dictionary = home_players[0]
	var probe_native_id := int(probe_player.get("native_id", 0))
	if probe_native_id <= 0:
		push_error("[PlayerStateBridgeTest] Probe player has no native_id")
		get_tree().quit(1)
		return

	# Inject a temporary, non-persistent probe value to prove the native bridge.
	# The real PlayerCareerState save is not modified by this test.
	payload[str(probe_native_id)] = {
		"condition": 4321,
		"fitness": 8765,
		"is_injured": false,
		"is_banned": false
	}
	print("[FC_Sim][PlayerStateBridgeTest] injected native_id=", probe_native_id,
		" condition=4321 fitness=8765 persistent_state_unchanged=true")

	var result_json: String = str(runtime.call(
		"simulate_kleague_match_data",
		"SUWON_BLUEWINGS",
		"FC_SEOUL",
		JSON.stringify(payload)
	))
	var result: Variant = JSON.parse_string(result_json)
	if not result is Dictionary or str(result.get("status", "")) != "MATCH_DATA_OK":
		push_error("[PlayerStateBridgeTest] Match failed: " + result_json.left(1600))
		get_tree().quit(1)
		return

	var match_records: Variant = result.get("player_match_stats", null)
	var substitutions: Variant = result.get("substitutions", null)
	var metadata_players: Variant = result.get("players", null)
	if int(result.get("schema_version", 0)) != 10 or not result.get("player_physical_states", {}) is Dictionary or not match_records is Array or not metadata_players is Array or match_records.size() != metadata_players.size() or not substitutions is Array:
		push_error("[PlayerStateBridgeTest] Per-player career data export is incomplete: schema=%s players=%s" % [str(result.get("schema_version", 0)), str(match_records.size() if match_records is Array else -1)])
		get_tree().quit(1)
		return
	var probe_record_found := false
	for record in match_records:
		if record is Dictionary and int(record.get("native_id", 0)) == probe_native_id:
			probe_record_found = true
			for required_field in ["minutes_played", "goals", "assists", "yellow_cards", "red_cards"]:
				if not record.has(required_field):
					push_error("[PlayerStateBridgeTest] Probe player's career stat fields are incomplete: " + required_field)
					get_tree().quit(1)
					return
			break
	if not probe_record_found:
		push_error("[PlayerStateBridgeTest] Probe player missing from per-player match stats")
		get_tree().quit(1)
		return
	var physical_states: Dictionary = result.get("player_physical_states", {})
	if not physical_states.has(str(probe_native_id)):
		push_error("[PlayerStateBridgeTest] Probe player missing from post-match physical state export")
		get_tree().quit(1)
		return
	var physical_probe: Dictionary = physical_states[str(probe_native_id)]
	if not physical_probe.get("of_player_attributes", {}) is Dictionary or not physical_probe.get("of_player_load", {}) is Dictionary:
		push_error("[PlayerStateBridgeTest] Open Football attributes/load missing from physical state export")
		get_tree().quit(1)
		return
	print("[PlayerStateBridgeTest] CAREER_EXPORT_OK players=", match_records.size(), " substitutions=", substitutions.size(), " schema=10 physical_state=true")
	print("[FC_Sim][PlayerStateBridgeTest] PLAYER_STATE_BRIDGE_MATCH_OK",
		" home_score=", result.get("home_score", -1),
		" away_score=", result.get("away_score", -1),
		" probe_native_id=", probe_native_id,
		" frames=", result.get("frame_count", 0))
	get_tree().quit(0)
