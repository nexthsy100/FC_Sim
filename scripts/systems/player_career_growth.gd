extends Node
## Career-only growth ledger.
## Frozen source_attributes in CareerProfile are never modified here. This ledger keeps
## the FC_Sim XP audit trail; actual skills are owned by Open Football and PlayerCareerState.

const SAVE_PATH := "user://player_career_growth.json"
var save_path: String = SAVE_PATH
const SCHEMA_VERSION := 1
const MAX_HISTORY := 100

var players: Dictionary = {}
var loaded := false
var load_error := ""

func _ready() -> void:
	var season1_run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if not season1_run_id.is_empty():
		save_path = "user://fc_sim_season1_" + season1_run_id + "_player_career_growth.json"
	elif OS.get_environment("FC_SIM_SAFE_VERIFY") == "1":
		save_path = "user://fc_sim_safe_verify_player_career_growth.json"
	load_growth()


func load_growth() -> bool:
	players.clear()
	loaded = false
	load_error = ""
	if FileAccess.file_exists(save_path):
		var file := FileAccess.open(save_path, FileAccess.READ)
		if file == null:
			load_error = "커리어 성장 데이터 파일을 열 수 없습니다."
			return false
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
			load_error = "커리어 성장 데이터 스키마가 올바르지 않습니다."
			return false
		var saved_players: Variant = parsed.get("players", null)
		if not saved_players is Dictionary:
			load_error = "커리어 성장 데이터에 players 항목이 없습니다."
			return false
		for native_id_value in saved_players:
			var record: Variant = saved_players[native_id_value]
			if not record is Dictionary:
				load_error = "커리어 성장 데이터 레코드가 잘못되었습니다."
				return false
			players[str(native_id_value)] = _sanitize_record(record)
	var profile := CareerProfile.get_profile()
	var native_id := int(profile.get("native_id", 0))
	if native_id > 0 and not players.has(str(native_id)):
		players[str(native_id)] = _empty_record()
	loaded = true
	if not save_growth():
		return false
	print("[PlayerCareerGrowth] loaded career_players=", players.size(),
		" frozen_source_attributes=true")
	return true

## A newly created career must never inherit XP/history from a prior player,
## even if the native player ID is reused after profile deletion.
func reset_for_new_career(native_id: int) -> bool:
	if not loaded or native_id <= 0:
		load_error = "새 커리어 훈련 경험치를 초기화할 수 없습니다."
		return false
	var previous := players.duplicate(true)
	players.clear()
	players[str(native_id)] = _empty_record()
	if not save_growth():
		players = previous
		return false
	print("[PlayerCareerGrowth] NEW_CAREER_RESET native_id=", native_id,
		" training_sessions=0 attribute_xp=0 history=0")
	return true


func _empty_record() -> Dictionary:
	return {"attribute_xp": {}, "training_sessions": 0, "history": []}

func _sanitize_record(value: Dictionary) -> Dictionary:
	var xp_result: Dictionary = {}
	var raw_xp: Variant = value.get("attribute_xp", {})
	if raw_xp is Dictionary:
		for key_value in raw_xp:
			var key := str(key_value)
			if _is_supported_attribute(key):
				xp_result[key] = maxi(0, int(raw_xp[key]))
	var history_result: Array = []
	var raw_history: Variant = value.get("history", [])
	if raw_history is Array:
		for entry in raw_history:
			if entry is Dictionary:
				history_result.append(entry.duplicate(true))
	while history_result.size() > MAX_HISTORY:
		history_result.pop_front()
	return {
		"attribute_xp": xp_result,
		"training_sessions": maxi(0, int(value.get("training_sessions", history_result.size()))),
		"history": history_result
	}

func _is_supported_attribute(key: String) -> bool:
	return key in CareerProfile.TECHNICAL_KEYS or key in CareerProfile.MENTAL_KEYS or key in CareerProfile.PHYSICAL_KEYS or key in CareerProfile.GOALKEEPING_KEYS

func record_training_session(native_id: int, session_id: String, training_name: String,
		growth_items: Array, result_summary: Dictionary = {}) -> Dictionary:
	if not loaded:
		return _failure("growth_service_not_ready")
	var profile := CareerProfile.get_profile()
	if native_id <= 0 or native_id != int(profile.get("native_id", 0)):
		return _failure("career_player_identity_mismatch")
	var normalized_session_id := session_id.strip_edges()
	if normalized_session_id.is_empty() or training_name.strip_edges().is_empty():
		return _failure("training_session_identity_missing")
	if growth_items.is_empty():
		return _failure("training_growth_items_empty")
	var key := str(native_id)
	var current: Dictionary = players.get(key, _empty_record()).duplicate(true)
	var history: Array = current.get("history", [])
	for entry in history:
		if str(entry.get("session_id", "")) == normalized_session_id:
			return _failure("duplicate_training_session")
	var normalized_items: Array[Dictionary] = []
	for item in growth_items:
		if not item is Dictionary:
			return _failure("invalid_growth_item")
		var attribute_key := str(item.get("key", ""))
		var amount := int(item.get("xp", 0))
		if not _is_supported_attribute(attribute_key) or amount <= 0:
			return _failure("unsupported_attribute_or_nonpositive_xp: " + attribute_key)
		normalized_items.append({"key": attribute_key, "xp": amount})
	var previous := players.duplicate(true)
	var xp: Dictionary = current.get("attribute_xp", {})
	for item in normalized_items:
		var attribute_key := str(item.get("key", ""))
		xp[attribute_key] = int(xp.get(attribute_key, 0)) + int(item.get("xp", 0))
	history.append({
		"session_id": normalized_session_id,
		"training_name": training_name.strip_edges(),
		"growth_items": normalized_items,
		"summary": result_summary.duplicate(true)
	})
	while history.size() > MAX_HISTORY:
		history.pop_front()
	current["attribute_xp"] = xp
	current["training_sessions"] = int(current.get("training_sessions", 0)) + 1
	current["history"] = history
	players[key] = current
	if not save_growth():
		players = previous
		return _failure("growth_save_failed: " + load_error)
	print("[PlayerCareerGrowth] TRAINING_PROGRESS_RECORDED native_id=", native_id,
		" session=", normalized_session_id, " attributes=", normalized_items.size())
	return {"success": true, "training_sessions": int(current["training_sessions"]),
		"attribute_xp": xp.duplicate(true)}

func get_growth_state(native_id: int) -> Dictionary:
	if native_id <= 0:
		return _empty_record()
	return _sanitize_record(players.get(str(native_id), _empty_record()))

func get_attribute_xp(native_id: int, attribute_key: String) -> int:
	if not _is_supported_attribute(attribute_key):
		return 0
	var record := get_growth_state(native_id)
	var xp: Dictionary = record.get("attribute_xp", {})
	return int(xp.get(attribute_key, 0))

func save_growth() -> bool:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		load_error = "커리어 성장 데이터 저장 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"schema_version": SCHEMA_VERSION, "players": players}, "\t"))
	file.close()
	load_error = ""
	return true

func _failure(reason: String) -> Dictionary:
	load_error = reason
	return {"success": false, "error": reason}
