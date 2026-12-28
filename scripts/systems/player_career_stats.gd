extends Node
## FC_Sim-owned season/career statistics.
## Open Football remains the source of match events and player match records.

var save_path: String = "user://player_career_stats.json"
const SCHEMA_VERSION := 1

var matches: Dictionary = {}
var loaded := false
var load_error := ""


func _ready() -> void:
	var season1_run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if not season1_run_id.is_empty():
		save_path = "user://fc_sim_season1_" + season1_run_id + "_player_career_stats.json"
	elif OS.get_environment("FC_SIM_SAFE_VERIFY") == "1":
		save_path = "user://fc_sim_safe_verify_player_career_stats.json"
	load_stats()


func load_stats() -> bool:
	matches.clear()
	load_error = ""
	if FileAccess.file_exists(save_path):
		var file := FileAccess.open(save_path, FileAccess.READ)
		if file == null:
			load_error = "선수 경기 기록 파일을 열 수 없습니다."
			return false
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
			load_error = "선수 경기 기록 파일의 스키마가 올바르지 않습니다."
			return false
		var saved_matches: Variant = parsed.get("matches", null)
		if not saved_matches is Dictionary:
			load_error = "선수 경기 기록 파일에 matches 데이터가 없습니다."
			return false
		matches = saved_matches.duplicate(true)
	loaded = true
	print("[PlayerCareerStats] loaded matches=", matches.size(), " schema=", SCHEMA_VERSION)
	return true


## A new career starts with an empty season ledger. Existing match records belong
## to the previous career and must never leak into the new calendar or player stats.
func reset_for_new_career() -> bool:
	if not loaded:
		load_error = "새 커리어 경기 기록을 초기화할 수 없습니다: 시스템이 준비되지 않았습니다."
		return false
	var previous := matches.duplicate(true)
	matches.clear()
	if not save_stats():
		matches = previous
		return false
	print("[PlayerCareerStats] NEW_CAREER_RESET matches=0")
	return true


func record_match(match_id: String, season: int, home_club_id: String,
		away_club_id: String, match_data: Dictionary, persist: bool = true) -> bool:
	load_error = ""
	if not loaded:
		load_error = "선수 경기 기록 시스템이 준비되지 않았습니다."
		return false
	var normalized_id := match_id.strip_edges()
	if normalized_id.is_empty() or season <= 0 or home_club_id.is_empty() or away_club_id.is_empty():
		load_error = "경기 ID, 시즌, 양 팀 ID가 필요합니다."
		return false
	if matches.has(normalized_id):
		load_error = "DUPLICATE_MATCH_ID: " + normalized_id
		return false
	if str(match_data.get("status", "")) != "MATCH_DATA_OK":
		load_error = "완료된 MATCH_DATA_OK 경기 결과만 저장할 수 있습니다."
		return false
	var raw_players: Variant = match_data.get("player_match_stats", null)
	var raw_substitutions: Variant = match_data.get("substitutions", null)
	var raw_physical_states: Variant = match_data.get("player_physical_states", {})
	if not raw_players is Array or raw_players.is_empty() or not raw_substitutions is Array:
		load_error = "선수별 기록 또는 교체 기록이 누락되었습니다."
		return false
	if not raw_physical_states is Dictionary:
		load_error = "경기 후 선수 물리 상태 데이터 형식이 잘못되었습니다."
		return false

	var player_records: Array = []
	var seen_ids: Dictionary = {}
	for raw_record in raw_players:
		if not raw_record is Dictionary:
			load_error = "선수 경기 기록 형식이 잘못되었습니다."
			return false
		var native_id := int(raw_record.get("native_id", 0))
		if native_id <= 0 or seen_ids.has(str(native_id)):
			load_error = "선수 native_id가 없거나 중복되었습니다: " + str(native_id)
			return false
		seen_ids[str(native_id)] = true
		var record: Dictionary = raw_record.duplicate(true)
		record["native_id"] = native_id
		record["team_club_id"] = home_club_id if int(record.get("team_id", 0)) == 1 else away_club_id
		player_records.append(record)

	var stored_match := {
		"match_id": normalized_id,
		"fixture_id": normalized_id,
		"season": season,
		"home_club_id": home_club_id,
		"away_club_id": away_club_id,
		"home_score": int(match_data.get("home_score", 0)),
		"away_score": int(match_data.get("away_score", 0)),
		"duration_ms": int(match_data.get("duration_ms", 0)),
		"players": player_records,
		"substitutions": raw_substitutions.duplicate(true),
		"player_physical_states": raw_physical_states.duplicate(true)
	}
	matches[normalized_id] = stored_match
	if persist and not save_stats():
		matches.erase(normalized_id)
		return false
	if persist:
		print("[PlayerCareerStats] MATCH_RECORDED id=", normalized_id,
			" season=", season, " players=", player_records.size(),
			" substitutions=", raw_substitutions.size())
	return true



## Entry point for the authoritative season/fixture flow.
## The debug match-data button must not call this without a real fixture identity.
func record_completed_fixture(fixture_context: Dictionary, match_data: Dictionary,
		persist: bool = true) -> bool:
	var fixture_id := str(fixture_context.get("fixture_id", "")).strip_edges()
	var season := int(fixture_context.get("season", 0))
	var home_club_id := str(fixture_context.get("home_club_id", "")).strip_edges()
	var away_club_id := str(fixture_context.get("away_club_id", "")).strip_edges()
	if fixture_id.is_empty():
		load_error = "실제 일정에서 발급한 fixture_id가 필요합니다."
		return false
	if season <= 0 or home_club_id.is_empty() or away_club_id.is_empty():
		load_error = "일정의 시즌 및 홈/원정 구단 ID가 필요합니다."
		return false
	if home_club_id == away_club_id:
		load_error = "홈 구단과 원정 구단이 동일합니다."
		return false
	if not TestDatabase.loaded or not TestDatabase.teams_by_id.has(home_club_id) or not TestDatabase.teams_by_id.has(away_club_id):
		load_error = "일정에 등록되지 않은 구단 ID가 포함되어 있습니다."
		return false
	return record_match(fixture_id, season, home_club_id, away_club_id, match_data, persist)


func get_match_record(match_id: String) -> Dictionary:
	var value: Variant = matches.get(match_id, {})
	return value.duplicate(true) if value is Dictionary else {}


func get_player_season_stats(native_id: int, season: int) -> Dictionary:
	return _aggregate_player(native_id, season, false)


func get_player_career_stats(native_id: int) -> Dictionary:
	return _aggregate_player(native_id, 0, true)


func _aggregate_player(native_id: int, season: int, all_seasons: bool) -> Dictionary:
	var totals := {
		"native_id": native_id, "season": 0 if all_seasons else season,
		"matches_played": 0, "minutes_played": 0,
		"goals": 0, "assists": 0, "own_goals": 0,
		"yellow_cards": 0, "red_cards": 0,
		"shots_total": 0, "shots_on_target": 0,
		"passes_attempted": 0, "passes_completed": 0,
		"tackles": 0, "interceptions": 0, "saves": 0, "fouls": 0,
		"key_passes": 0, "progressive_passes": 0,
		"successful_dribbles": 0, "attempted_dribbles": 0,
		"xg": 0.0, "match_rating_total": 0.0, "match_rating_count": 0,
		"matches_started_or_appeared": 0
	}
	for match_value in matches.values():
		if not match_value is Dictionary:
			continue
		if not all_seasons and int(match_value.get("season", 0)) != season:
			continue
		var players: Variant = match_value.get("players", [])
		if not players is Array:
			continue
		for player_value in players:
			if not player_value is Dictionary or int(player_value.get("native_id", 0)) != native_id:
				continue
			var player: Dictionary = player_value
			if bool(player.get("appeared", false)):
				totals["matches_played"] += 1
				totals["matches_started_or_appeared"] += 1
			for field in ["minutes_played", "goals", "assists", "own_goals",
				"yellow_cards", "red_cards", "shots_total", "shots_on_target",
				"passes_attempted", "passes_completed", "tackles", "interceptions",
				"saves", "fouls", "key_passes", "progressive_passes",
				"successful_dribbles", "attempted_dribbles"]:
				totals[field] += int(player.get(field, 0))
			totals["xg"] += float(player.get("xg", 0.0))
			var rating := float(player.get("match_rating", 0.0))
			if rating > 0.0 and bool(player.get("appeared", false)):
				totals["match_rating_total"] += rating
				totals["match_rating_count"] += 1
	totals["average_match_rating"] = (
		float(totals["match_rating_total"]) / float(totals["match_rating_count"])
		if int(totals["match_rating_count"]) > 0 else 0.0
	)
	return totals


func save_stats() -> bool:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		load_error = "선수 경기 기록 저장 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({
		"schema_version": SCHEMA_VERSION,
		"matches": matches
	}, "\t"))
	file.close()
	return true
