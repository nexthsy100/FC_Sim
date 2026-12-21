extends Node
## 사용자 생성 커리어 주인공을 선수 DB와 분리해 저장한다.

const SAVE_PATH := "user://career_profile.json"
const SCHEMA_VERSION := 1

var profile: Dictionary = {}
var loaded := false
var load_error := ""

func _ready() -> void:
	load_profile()

func has_profile() -> bool:
	return not profile.is_empty()

func load_profile() -> bool:
	loaded = true
	load_error = ""
	profile.clear()
	if not FileAccess.file_exists(SAVE_PATH):
		return true
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		load_error = "커리어 프로필 파일을 열 수 없습니다."
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
		load_error = "커리어 프로필 스키마가 올바르지 않습니다."
		return false
	var value: Variant = parsed.get("profile", null)
	if not value is Dictionary:
		load_error = "커리어 프로필 데이터가 없습니다."
		return false
	var club_id := str(value.get("club_id", ""))
	if TestDatabase.get_team(club_id).is_empty():
		load_error = "커리어 프로필의 구단 ID가 현재 DB에 없습니다."
		return false
	var player_name := str(value.get("name", "")).strip_edges()
	if player_name.is_empty():
		load_error = "커리어 선수 이름이 비어 있습니다."
		return false
	profile = value.duplicate(true)
	var stored_native_id := int(profile.get("native_id", 0))
	if stored_native_id <= 0 or TestDatabase.is_native_id_registered(stored_native_id):
		stored_native_id = TestDatabase.get_next_native_id()
		if stored_native_id <= 0:
			load_error = "커리어 선수의 Open Football native_id를 할당할 수 없습니다."
			profile.clear()
			return false
		profile["native_id"] = stored_native_id
		profile["age"] = clampi(int(profile.get("age", 18)), 16, 45)
		if not save_profile():
			return false
	elif not profile.has("age"):
		profile["age"] = 18
		if not save_profile():
			return false
	print("[CareerProfile] PROFILE_LOADED name=", player_name, " club=", club_id,
		" native_id=", stored_native_id)
	return true

func create_profile(data: Dictionary) -> bool:
	var player_name := str(data.get("name", "")).strip_edges()
	var club_id := str(data.get("club_id", "")).strip_edges()
	var position := str(data.get("position", "FW"))
	var number := int(data.get("shirt_number", 10))
	if player_name.is_empty() or TestDatabase.get_team(club_id).is_empty():
		load_error = "선수 이름 또는 소속 구단이 올바르지 않습니다."
		return false
	if position not in ["GK", "DF", "MF", "FW"] or number < 1 or number > 99:
		load_error = "포지션 또는 등번호가 올바르지 않습니다."
		return false
	var native_id := TestDatabase.get_next_native_id()
	if native_id <= 0 or TestDatabase.is_native_id_registered(native_id):
		load_error = "커리어 선수의 고유 native_id를 할당할 수 없습니다."
		return false
	profile = {
		"name": player_name,
		"native_id": native_id,
		"age": clampi(int(data.get("age", 18)), 16, 45),
		"club_id": club_id,
		"position": position,
		"role": str(data.get("role", "")),
		"shirt_number": number,
		"preferred_foot": str(data.get("preferred_foot", "오른발")),
		"photo_path": str(data.get("photo_path", "")),
		"created_season": 2027
	}
	return save_profile()

func save_profile() -> bool:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		load_error = "커리어 프로필 저장 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"schema_version": SCHEMA_VERSION, "profile": profile}, "\t"))
	file.close()
	load_error = ""
	print("[CareerProfile] PROFILE_SAVED name=", profile.get("name", ""), " club=", profile.get("club_id", ""), " native_id=", profile.get("native_id", 0))
	return true

func delete_profile() -> bool:
	profile.clear()
	if FileAccess.file_exists(SAVE_PATH):
		var error := DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
		if error != OK:
			load_error = "커리어 프로필 삭제 실패: " + error_string(error)
			return false
	print("[CareerProfile] PROFILE_DELETED")
	return true

func get_profile() -> Dictionary:
	return profile.duplicate(true)
