extends Node
## FC_Sim-owned mutable match-day player state.
## Frozen FM source attributes remain in TestDatabase and are never modified here.

const SAVE_PATH := "user://player_career_state.json"
var save_path: String = SAVE_PATH
const SCHEMA_VERSION := 1
const DEFAULT_CONDITION := 9000
const DEFAULT_FITNESS := 9000
const MAX_VALUE := 10000

var player_states: Dictionary = {}
var loaded := false
var load_error := ""


func _ready() -> void:
	var season1_run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if not season1_run_id.is_empty():
		save_path = "user://fc_sim_season1_" + season1_run_id + "_player_career_state.json"
	elif OS.get_environment("FC_SIM_SAFE_VERIFY") == "1":
		save_path = "user://fc_sim_safe_verify_player_career_state.json"
	if not TestDatabase.loaded:
		load_error = "선수 DB가 먼저 로드되어야 합니다."
		push_error("[PlayerCareerState] " + load_error)
		return
	if not load_state():
		push_error("[PlayerCareerState] " + load_error)


func load_state() -> bool:
	player_states.clear()
	load_error = ""
	if FileAccess.file_exists(save_path):
		var file := FileAccess.open(save_path, FileAccess.READ)
		if file == null:
			load_error = "선수 상태 저장 파일을 열 수 없습니다."
			return false
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
			load_error = "선수 상태 저장 파일의 스키마가 올바르지 않습니다."
			return false
		var saved_players: Variant = parsed.get("players", null)
		if not saved_players is Dictionary:
			load_error = "선수 상태 저장 파일에 players 데이터가 없습니다."
			return false
		for key in saved_players:
			var state: Variant = saved_players[key]
			if not state is Dictionary:
				load_error = "선수 상태 형식이 잘못되었습니다: " + str(key)
				return false
			player_states[str(key)] = _sanitize_state(state)

	for player in TestDatabase.players:
		if not bool(player.get("is_real_player", true)):
			continue
		var native_id := str(int(player.get("native_id", 0)))
		if native_id == "0":
			continue
		if not player_states.has(native_id):
			player_states[native_id] = _default_state()

	var career_profile := CareerProfile.get_profile()
	var career_native_id := int(career_profile.get("native_id", 0))
	if career_native_id > 0 and not player_states.has(str(career_native_id)):
		player_states[str(career_native_id)] = _default_state()

	loaded = true
	if not save_state():
		return false
	print("[PlayerCareerState] loaded players=", player_states.size(),
		" condition_scale=0..", MAX_VALUE, " fitness_scale=0..", MAX_VALUE)
	return true


func _default_state() -> Dictionary:
	return {
		"condition": DEFAULT_CONDITION,
		"fitness": DEFAULT_FITNESS,
		"is_injured": false,
		"is_banned": false
	}


func _sanitize_state(value: Dictionary) -> Dictionary:
	return {
		"condition": clampi(int(value.get("condition", DEFAULT_CONDITION)), 0, MAX_VALUE),
		"fitness": clampi(int(value.get("fitness", DEFAULT_FITNESS)), 0, MAX_VALUE),
		"is_injured": bool(value.get("is_injured", false)),
		"is_banned": bool(value.get("is_banned", false))
	}


func get_player_state_by_native_id(native_id: int) -> Dictionary:
	return _sanitize_state(player_states.get(str(native_id), _default_state()))


func set_player_state_by_native_id(native_id: int, state: Dictionary) -> bool:
	if native_id <= 0 or not loaded:
		return false
	var key := str(native_id)
	var had_previous := player_states.has(key)
	var previous_state: Dictionary = player_states.get(key, {}).duplicate(true)
	player_states[key] = _sanitize_state(state)
	if not save_state():
		if had_previous:
			player_states[key] = previous_state
		else:
			player_states.erase(key)
		return false
	return true


func get_native_state_payload(club_ids: Array) -> String:
	var payload: Dictionary = {}
	for club_value in club_ids:
		var club_id := str(club_value)
		for player in TestDatabase.get_players_for_team(club_id):
			if not bool(player.get("is_real_player", true)):
				continue
			var native_id := int(player.get("native_id", 0))
			if native_id > 0:
				payload[str(native_id)] = get_player_state_by_native_id(native_id)

	var career_profile := CareerProfile.get_profile()
	var career_club_id := str(career_profile.get("club_id", ""))
	var career_native_id := int(career_profile.get("native_id", 0))
	if career_native_id > 0 and career_club_id in club_ids:
		var native_career_profile := career_profile.duplicate(true)
		# Explicitly serialize the canonical native ID as an integer, even when
		# an older save was parsed as a floating-point Variant by Godot.
		native_career_profile["native_id"] = career_native_id
		payload["__career_player"] = native_career_profile
		var career_key := str(career_native_id)
		if not player_states.has(career_key):
			player_states[career_key] = _default_state()
			if loaded:
				save_state()
		payload[career_key] = get_player_state_by_native_id(career_native_id)
	return JSON.stringify(payload)


func save_state() -> bool:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		load_error = "선수 상태 저장에 실패했습니다: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({
		"schema_version": SCHEMA_VERSION,
		"players": player_states
	}, "\t"))
	file.close()
	return true
