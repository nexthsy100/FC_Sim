extends Node
## 2027 K리그 마스터 런타임 데이터 로더.
## 경기 엔진과 독립적으로 커리어/구단/선수 시스템이 동일한 원본 DB를 사용한다.

const TEAMS_PATH := "res://data/k_league_2027/runtime_teams.json"
const PLAYERS_PATH := "res://data/k_league_2027/runtime_players.json"
const EXPECTED_TEAM_COUNT := 28
const EXPECTED_PLAYER_COUNT := 679
const EXPECTED_REAL_PLAYER_COUNT := 661
const EXPECTED_PLACEHOLDER_PLAYER_COUNT := 18
const EXPECTED_REAL_PLAYERS_WITHOUT_BIRTH_DATE := 0
const CONFIRMED_K1_CLUB_IDS := [
	"FC_SEOUL", "DAEJEON_HANA", "ULSAN_HD", "GANGWON_FC",
	"JEONBUK_MOTORS", "INCHEON_UNITED", "JEJU_SK", "FC_ANYANG",
	"POHANG_STEELERS", "BUCHEON_FC", "GWANGJU_FC",
	"SUWON_BLUEWINGS", "SUWON_FC", "DAEGU_FC"
]

var teams: Array[Dictionary] = []
var players: Array[Dictionary] = []
var teams_by_id: Dictionary = {}
var players_by_id: Dictionary = {}
var loaded := false
var load_error := ""


func _ready() -> void:
	if not load_database():
		push_error("[TestDatabase] " + load_error)


func _validate_runtime_document(document: Dictionary, expected_type: String, collection_key: String, expected_count: int) -> bool:
	if str(document.get("schema_version", "")) not in ["1.0", "1.1"]:
		return false
	if str(document.get("data_type", "")) != expected_type:
		return false
	if int(document.get("season", 0)) != 2027:
		return false
	var rows: Variant = document.get(collection_key, null)
	return rows is Array and rows.size() == expected_count


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		load_error = "데이터 파일을 찾을 수 없습니다: " + path
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		load_error = "데이터 파일을 열 수 없습니다: " + path
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		load_error = "JSON 최상위 구조가 Dictionary가 아닙니다: " + path
		return {}
	return parsed


func load_database() -> bool:
	loaded = false
	load_error = ""
	teams.clear()
	players.clear()
	teams_by_id.clear()
	players_by_id.clear()

	var team_doc := _read_json(TEAMS_PATH)
	if team_doc.is_empty():
		return false
	var player_doc := _read_json(PLAYERS_PATH)
	if player_doc.is_empty():
		return false
	if not _validate_runtime_document(team_doc, "WORLD_STRIKER_FM27_RUNTIME_TEAMS", "teams", EXPECTED_TEAM_COUNT):
		load_error = "2027 구단 DB 스키마/시즌/구단 수 검증 실패"
		return false
	if not _validate_runtime_document(player_doc, "WORLD_STRIKER_FM27_RUNTIME_PLAYERS", "players", EXPECTED_PLAYER_COUNT):
		load_error = "2027 선수 DB 스키마/시즌/선수 수 검증 실패"
		return false

	var league_counts := {"K1": 0, "K2": 0}
	for value in team_doc["teams"]:
		if not value is Dictionary:
			load_error = "구단 레코드 형식이 잘못되었습니다."
			return false
		var team: Dictionary = value.duplicate(true)
		var club_id := str(team.get("club_id", "")).strip_edges()
		var league := str(team.get("league", "")).to_upper()
		if club_id == "GIMCHEON_SANGMU":
			load_error = "삭제 대상 김천 상무가 구단 DB에 남아 있습니다."
			return false
		if club_id.is_empty() or teams_by_id.has(club_id):
			load_error = "구단 ID가 비어 있거나 중복되었습니다: " + club_id
			return false
		var expected_league := "K1" if club_id in CONFIRMED_K1_CLUB_IDS else "K2"
		if league not in ["K1", "K2"] or league != expected_league or bool(team.get("is_test_data", false)):
			load_error = "확정된 2027 K1/K2 편성과 DB 리그 값이 다릅니다: %s (expected=%s actual=%s)" % [club_id, expected_league, league]
			return false
		team["club_id"] = club_id
		teams_by_id[club_id] = team
		teams.append(team)
		league_counts[league] += 1

	if int(league_counts["K1"]) != 14 or int(league_counts["K2"]) != 14:
		load_error = "K1 14개 / K2 14개 구단 편성이 아닙니다."
		return false

	var native_ids: Dictionary = {}
	var real_player_count := 0
	var placeholder_player_count := 0
	var real_missing_birth_date_count := 0
	for value in player_doc["players"]:
		if not value is Dictionary:
			load_error = "선수 레코드 형식이 잘못되었습니다."
			return false
		var player: Dictionary = value.duplicate(true)
		var player_id := str(player.get("player_id", "")).strip_edges()
		var club_id := str(player.get("club_id", "")).strip_edges()
		if player_id.is_empty() or players_by_id.has(player_id):
			load_error = "선수 ID가 비어 있거나 중복되었습니다: " + player_id
			return false
		if not teams_by_id.has(club_id):
			load_error = "등록되지 않은 구단 소속 선수입니다: %s / %s" % [player_id, club_id]
			return false
		if bool(player.get("is_real_player", true)):
			real_player_count += 1
			var birth_date: Variant = player.get("birth_date", null)
			if birth_date == null or str(birth_date).strip_edges().is_empty():
				real_missing_birth_date_count += 1
		else:
			placeholder_player_count += 1
			if club_id != "PAJU_FRONTIER":
				load_error = "허용되지 않은 임시 선수 구단입니다: " + player_id
				return false
		var native_id := int(player.get("native_id", 0))
		if native_id <= 0 or native_id > 4294967295 or native_ids.has(native_id):
			load_error = "Open Football native_id가 유효하지 않거나 중복되었습니다: %s / %d" % [player_id, native_id]
			return false
		native_ids[native_id] = true
		var source_attributes: Variant = player.get("source_attributes", null)
		if not source_attributes is Dictionary:
			load_error = "원본 능력치 그룹이 없습니다: " + player_id
			return false
		for group_spec in [{"name": "technical", "count": 14}, {"name": "mental", "count": 14}, {"name": "physical", "count": 8}]:
			var group_data: Variant = source_attributes.get(group_spec["name"], null)
			if not group_data is Dictionary or group_data.size() != group_spec["count"]:
				load_error = "원본 능력치 그룹/항목 수가 잘못되었습니다: %s / %s" % [player_id, group_spec["name"]]
				return false
		var goalkeeper_data: Variant = source_attributes.get("goalkeeping", null)
		if not goalkeeper_data is Dictionary:
			load_error = "골키퍼 능력치 그룹 형식이 잘못되었습니다: " + player_id
			return false
		if str(player.get("position", "")) == "GK" and goalkeeper_data.size() != 11:
			load_error = "골키퍼 원본 능력치 11개가 완전하지 않습니다: " + player_id
			return false
		if str(player.get("position", "")) != "GK" and not goalkeeper_data.is_empty():
			load_error = "필드 플레이어에 골키퍼 능력치가 들어 있습니다: " + player_id
			return false
		var korean_name := str(player.get("display_name_ko", player.get("name", ""))).strip_edges()
		if korean_name.is_empty():
			load_error = "선수 한글 표시명이 비어 있습니다: " + player_id
			return false
		player["display_name_ko"] = korean_name
		players_by_id[player_id] = player
		players.append(player)

	if players.size() != EXPECTED_PLAYER_COUNT:
		load_error = "선수 DB 최종 적재 수가 일치하지 않습니다."
		return false
	if real_player_count != EXPECTED_REAL_PLAYER_COUNT or placeholder_player_count != EXPECTED_PLACEHOLDER_PLAYER_COUNT:
		load_error = "실제 선수 661명 / 파주 임시 슬롯 18명 구성이 아닙니다."
		return false
	if real_missing_birth_date_count != EXPECTED_REAL_PLAYERS_WITHOUT_BIRTH_DATE:
		load_error = "생년월일 미확인 실제 선수 수가 기준값 0명과 일치하지 않습니다."
		return false

	loaded = true
	print("[TestDatabase] 2027 K리그 DB loaded: teams=%d (K1=%d, K2=%d), players=%d" % [
		teams.size(), league_counts["K1"], league_counts["K2"], players.size()
	])
	print("[TestDatabase] LEAGUE_ASSIGNMENT_OK confirmed_k1=14 complement_k2=14")
	return true


func get_teams(league: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for team in teams:
		if league.is_empty() or str(team.get("league", "")) == league:
			result.append(team.duplicate(true))
	return result


func get_team(club_id: String) -> Dictionary:
	return teams_by_id.get(club_id, {}).duplicate(true)


func get_player(player_id: String) -> Dictionary:
	return players_by_id.get(player_id, {}).duplicate(true)


func get_players_for_team(club_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for player in players:
		if str(player.get("club_id", "")) == club_id:
			result.append(player.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_number: Variant = a.get("shirt_number", 99)
		var b_number: Variant = b.get("shirt_number", 99)
		if a_number == null:
			a_number = 99
		if b_number == null:
			b_number = 99
		return float(a_number) < float(b_number)
	)
	return result


func get_player_display_name(player: Dictionary) -> String:
	return str(player.get("display_name_ko", player.get("official_name_ko", player.get("name", "이름 미확인"))))


func get_team_ids(league: String = "") -> Array[String]:
	var result: Array[String] = []
	for team in teams:
		if league.is_empty() or str(team.get("league", "")) == league:
			result.append(str(team.get("club_id", "")))
	result.sort()
	return result


## Returns a stable, unused Open Football u32 ID for the single career-controlled player.
func get_next_native_id() -> int:
	if not loaded:
		return 0
	var maximum_id := 0
	for player in players:
		maximum_id = maxi(maximum_id, int(player.get("native_id", 0)))
	if maximum_id >= 4294967295:
		return 0
	return maximum_id + 1


func is_native_id_registered(native_id: int) -> bool:
	if native_id <= 0:
		return false
	for player in players:
		if int(player.get("native_id", 0)) == native_id:
			return true
	return false
