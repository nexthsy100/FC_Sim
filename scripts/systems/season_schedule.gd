extends Node
## FC_Sim-owned authoritative fixture registry. Schedule dates/opponents are imported,
## never fabricated here. Fixture IDs are stable for a season/competition/round/pairing.

var save_path: String = "user://season_schedule.json"
const BUNDLED_SAVE_PATH := "res://data/k_league_2027/season_schedule_2027.json"
const SCHEMA_VERSION := 1
const IMPORT_DATA_TYPE := "FC_SIM_AUTHORITATIVE_FIXTURES"
const DEFAULT_IMPORT_PATH := "user://incoming/fixtures_2027.json"

var fixtures: Dictionary = {}
var selected_fixture_id := ""
const SELECTED_FIXTURE_PATH := "user://selected_career_fixture.json"

func set_selected_fixture_id(fixture_id: String) -> void:
	selected_fixture_id = fixture_id.strip_edges()
	var file := FileAccess.open(SELECTED_FIXTURE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"fixture_id": selected_fixture_id}))
		file.close()
	print("[SeasonSchedule] SELECTED_FIXTURE_SET id=", selected_fixture_id)

func get_selected_fixture_id() -> String:
	if not selected_fixture_id.is_empty():
		return selected_fixture_id
	if not FileAccess.file_exists(SELECTED_FIXTURE_PATH):
		return ""
	var file := FileAccess.open(SELECTED_FIXTURE_PATH, FileAccess.READ)
	if file == null:
		return ""
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		selected_fixture_id = str(parsed.get("fixture_id", ""))
	return selected_fixture_id
var loaded := false
var load_error := ""

func _ready() -> void:
	var season1_run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if not season1_run_id.is_empty():
		save_path = "user://fc_sim_season1_" + season1_run_id + "_season_schedule.json"
	elif OS.get_environment("FC_SIM_SAFE_VERIFY") == "1":
		save_path = "user://fc_sim_safe_verify_season_schedule.json"
	load_schedule()


func load_schedule() -> bool:
	fixtures.clear()
	load_error = ""
	var source_path := save_path if FileAccess.file_exists(save_path) else BUNDLED_SAVE_PATH
	if FileAccess.file_exists(source_path):
		var file := FileAccess.open(source_path, FileAccess.READ)
		if file == null:
			load_error = "시즌 일정 파일을 열 수 없습니다: " + source_path
			return false
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
			load_error = "시즌 일정 파일 스키마가 올바르지 않습니다: " + source_path
			return false
		var rows: Variant = parsed.get("fixtures", null)
		if not rows is Dictionary:
			load_error = "시즌 일정 파일에 fixtures가 없습니다: " + source_path
			return false
		if rows.is_empty() and source_path == save_path and FileAccess.file_exists(BUNDLED_SAVE_PATH):
			var bundled_file := FileAccess.open(BUNDLED_SAVE_PATH, FileAccess.READ)
			if bundled_file == null:
				load_error = "공유 시즌 일정 파일을 열 수 없습니다."
				return false
			var bundled_parsed: Variant = JSON.parse_string(bundled_file.get_as_text())
			bundled_file.close()
			if not bundled_parsed is Dictionary or int(bundled_parsed.get("schema_version", 0)) != SCHEMA_VERSION:
				load_error = "공유 시즌 일정 파일 스키마가 올바르지 않습니다."
				return false
			var bundled_rows: Variant = bundled_parsed.get("fixtures", null)
			if not bundled_rows is Dictionary:
				load_error = "공유 시즌 일정 파일에 fixtures가 없습니다."
				return false
			if not bundled_rows.is_empty():
				rows = bundled_rows
				source_path = BUNDLED_SAVE_PATH
		fixtures = rows.duplicate(true)
		print("[SeasonSchedule] SOURCE_LOADED path=", source_path)
	loaded = true
	print("[SeasonSchedule] loaded fixtures=", fixtures.size(), " schema=", SCHEMA_VERSION)
	return true

func _is_valid_calendar_date(value: String) -> bool:
	if value.length() != 10:
		return false
	var parts := value.split("-")
	if parts.size() != 3 or parts[0].length() != 4 or parts[1].length() != 2 or parts[2].length() != 2:
		return false
	if not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		return false
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2])
	if year <= 0 or month < 1 or month > 12 or day < 1:
		return false
	var days_in_month := [31, 29 if _is_leap_year(year) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return day <= int(days_in_month[month - 1])

func _is_leap_year(year: int) -> bool:
	return year % 400 == 0 or (year % 4 == 0 and year % 100 != 0)

func build_fixture_id(season: int, competition_id: String, round_number: int,
		home_club_id: String, away_club_id: String) -> String:
	return "%d:%s:R%02d:%s:%s" % [
		season, competition_id.strip_edges().to_upper(), round_number,
		home_club_id.strip_edges().to_upper(), away_club_id.strip_edges().to_upper()
	]

## Imports the normalized FC_Sim fixture document. The original official source
## should be retained separately; this adapter does not invent missing fixtures.
func import_schedule_document(document: Dictionary, persist: bool = true) -> bool:
	load_error = ""
	if str(document.get("data_type", "")) != IMPORT_DATA_TYPE:
		load_error = "일정 문서 data_type이 올바르지 않습니다."
		return false
	if int(document.get("schema_version", 0)) != SCHEMA_VERSION:
		load_error = "지원하지 않는 일정 문서 schema_version입니다."
		return false
	var season := int(document.get("season", 0))
	var rows: Variant = document.get("fixtures", null)
	if season <= 0 or not rows is Array or rows.is_empty():
		load_error = "일정 문서에 유효한 season과 비어 있지 않은 fixtures 배열이 필요합니다."
		return false
	return import_schedule(season, rows, persist)

## Imports an authoritative JSON file from res://, user://, or an absolute path.
func import_schedule_file(path: String = DEFAULT_IMPORT_PATH, persist: bool = true) -> bool:
	load_error = ""
	var normalized_path := path.strip_edges()
	if normalized_path.is_empty() or not FileAccess.file_exists(normalized_path):
		load_error = "일정 가져오기 파일을 찾을 수 없습니다: " + normalized_path
		return false
	var file := FileAccess.open(normalized_path, FileAccess.READ)
	if file == null:
		load_error = "일정 가져오기 파일을 열 수 없습니다: " + normalized_path
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		load_error = "일정 가져오기 파일의 JSON 최상위는 객체여야 합니다."
		return false
	if not import_schedule_document(parsed, persist):
		load_error = normalized_path + ": " + load_error
		return false
	print("[SeasonSchedule] SCHEDULE_FILE_IMPORTED path=", normalized_path,
		" season=", int(parsed.get("season", 0)))
	return true

## Each row: competition_id, round_number, date, home_club_id, away_club_id.
func import_schedule(season: int, rows: Array, persist: bool = true) -> bool:
	load_error = ""
	if not loaded:
		load_error = "시즌 일정 시스템이 준비되지 않았습니다."
		return false
	if season <= 0 or rows.is_empty():
		load_error = "시즌과 비어 있지 않은 일정 데이터가 필요합니다."
		return false
	var staged: Dictionary = {}
	var date_regex := RegEx.new()
	date_regex.compile("^\\d{4}-\\d{2}-\\d{2}$")
	for index in range(rows.size()):
		var row: Variant = rows[index]
		if not row is Dictionary:
			load_error = "일정 %d번 레코드 형식이 잘못되었습니다." % (index + 1)
			return false
		var competition_id := str(row.get("competition_id", "")).strip_edges().to_upper()
		var round_number := int(row.get("round_number", 0))
		var match_date := str(row.get("date", "")).strip_edges()
		var home_id := str(row.get("home_club_id", "")).strip_edges()
		var away_id := str(row.get("away_club_id", "")).strip_edges()
		if competition_id.is_empty() or round_number <= 0 or date_regex.search(match_date) == null or not _is_valid_calendar_date(match_date):
			load_error = "일정 %d번의 대회/라운드/실제 달력 날짜가 잘못되었습니다." % (index + 1)
			return false
		if home_id.is_empty() or away_id.is_empty() or home_id == away_id:
			load_error = "일정 %d번의 홈/원정 구단이 올바르지 않습니다." % (index + 1)
			return false
		if not TestDatabase.loaded or not TestDatabase.teams_by_id.has(home_id) or not TestDatabase.teams_by_id.has(away_id):
			load_error = "일정 %d번에 DB 미등록 구단이 있습니다." % (index + 1)
			return false
		var home_team: Dictionary = TestDatabase.teams_by_id[home_id]
		var away_team: Dictionary = TestDatabase.teams_by_id[away_id]
		var home_league := str(home_team.get("league", "")).to_upper()
		var away_league := str(away_team.get("league", "")).to_upper()
		if home_league != away_league:
			load_error = "동일 리그가 아닌 구단끼리의 일정입니다."
			return false
		if competition_id in ["K1", "K2"] and (home_league != competition_id or away_league != competition_id):
			load_error = "대회 구분과 구단의 확정 리그 편성이 일치하지 않습니다: competition=%s home=%s away=%s" % [competition_id, home_league, away_league]
			return false
		var fixture_id := build_fixture_id(season, competition_id, round_number, home_id, away_id)
		if staged.has(fixture_id):
			load_error = "중복 일정 ID: " + fixture_id
			return false
		staged[fixture_id] = {
			"fixture_id": fixture_id, "season": season,
			"competition_id": competition_id, "round_number": round_number,
			"date": match_date, "home_club_id": home_id, "away_club_id": away_id,
			"date_status": str(row.get("date_status", "confirmed")),
			"date_basis": str(row.get("date_basis", "")),
			"status": "scheduled"
		}
	var previous := fixtures.duplicate(true)
	for fixture_id in staged:
		if fixtures.has(fixture_id):
			load_error = "이미 등록된 일정입니다: " + fixture_id
			return false
	fixtures.merge(staged, true)
	if persist and not save_schedule():
		fixtures = previous
		return false
	print("[SeasonSchedule] SCHEDULE_IMPORTED season=", season, " fixtures=", staged.size())
	return true

## Creates a provisional 2027 calendar around the 39-round pairing plan.
## The Saturday/Sunday cadence and three planned pause weeks are a planning template,
## not an official K League fixture announcement.
func generate_k1_provisional_calendar(season: int = 2027,
		start_date: String = "2027-02-27",
		pause_after_rounds: Array = [10, 20, 30]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not _is_valid_calendar_date(start_date):
		load_error = "K1 일정 시작 날짜가 올바르지 않습니다: " + start_date
		return result
	var start_unix := Time.get_unix_time_from_datetime_string(start_date + "T00:00:00")
	var start_info := Time.get_datetime_dict_from_unix_time(start_unix)
	if int(start_info.get("weekday", -1)) != 6:
		load_error = "K1 일정 시작일은 토요일이어야 합니다."
		return result
	var pause_set: Dictionary = {}
	for pause_value in pause_after_rounds:
		var pause_round := int(pause_value)
		if pause_round < 1 or pause_round >= 39 or pause_set.has(pause_round):
			load_error = "휴식 주간은 1~38라운드 사이에 중복 없이 지정해야 합니다."
			return result
		pause_set[pause_round] = true
	var pairings := generate_k1_triple_round_robin_pairings(season)
	if pairings.size() != 273:
		return result
	for fixture_index in range(pairings.size()):
		var fixture: Dictionary = pairings[fixture_index].duplicate(true)
		var round_number := int(fixture.get("round_number", 0))
		var pauses_before := 0
		for pause_round in pause_set:
			if int(pause_round) < round_number:
				pauses_before += 1
		var round_week_offset := (round_number - 1 + pauses_before) * 7
		var pair_index := fixture_index % 7
		var day_offset := 0 if ((pair_index + round_number) % 7) < 3 else 1
		var match_unix := start_unix + (round_week_offset + day_offset) * 86400
		var date_time := Time.get_datetime_dict_from_unix_time(match_unix)
		fixture["date"] = "%04d-%02d-%02d" % [
			int(date_time.year), int(date_time.month), int(date_time.day)
		]
		fixture["date_status"] = "provisional"
		fixture["date_basis"] = "2026_kleague_calendar_cadence"
		result.append(fixture)
	load_error = ""
	print("[SeasonSchedule] K1_PROVISIONAL_CALENDAR_BUILT season=", season,
		" fixtures=", result.size(), " start=", start_date,
		" pause_weeks=", pause_set.size(), " status=provisional")
	return result


## Assigns provisional calendar dates to the K2 triple round-robin plan.
## This is a planning cadence only; dates are not official K League fixtures.
func generate_k2_provisional_calendar(season: int = 2027,
		start_date: String = "2027-02-27",
		pause_after_rounds: Array = [10, 20, 30]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not _is_valid_calendar_date(start_date):
		load_error = "K2 일정 시작 날짜가 올바르지 않습니다: " + start_date
		return result
	var start_unix := Time.get_unix_time_from_datetime_string(start_date + "T00:00:00")
	var start_info := Time.get_datetime_dict_from_unix_time(start_unix)
	if int(start_info.get("weekday", -1)) != 6:
		load_error = "K2 일정 시작일은 토요일이어야 합니다."
		return result
	var pause_set: Dictionary = {}
	for pause_value in pause_after_rounds:
		var pause_round := int(pause_value)
		if pause_round < 1 or pause_round >= 39 or pause_set.has(pause_round):
			load_error = "K2 휴식 주간은 1~38라운드 사이에 중복 없이 지정해야 합니다."
			return result
		pause_set[pause_round] = true
	var pairings := generate_k2_triple_round_robin_pairings(season)
	if pairings.size() != 273:
		return result
	for fixture_index in range(pairings.size()):
		var fixture: Dictionary = pairings[fixture_index].duplicate(true)
		var round_number := int(fixture.get("round_number", 0))
		var pauses_before := 0
		for pause_round in pause_set:
			if int(pause_round) < round_number:
				pauses_before += 1
		var round_week_offset := (round_number - 1 + pauses_before) * 7
		var pair_index := fixture_index % 7
		var day_offset := 0 if ((pair_index + round_number) % 7) < 3 else 1
		var match_unix := start_unix + (round_week_offset + day_offset) * 86400
		var date_time := Time.get_datetime_dict_from_unix_time(match_unix)
		fixture["date"] = "%04d-%02d-%02d" % [
			int(date_time.year), int(date_time.month), int(date_time.day)
		]
		fixture["date_status"] = "provisional"
		fixture["date_basis"] = "2025_k2_calendar_reference"
		result.append(fixture)
	load_error = ""
	print("[SeasonSchedule] K2_PROVISIONAL_CALENDAR_BUILT season=", season,
		" fixtures=", result.size(), " start=", start_date,
		" pause_weeks=", pause_set.size(), " status=provisional")
	return result

## K2 2027 regular-season pairing generator.
## 2025 K2 format reference: 14 clubs, triple round robin, 39 rounds / 273 fixtures.
## Dates and promotion-playoff fixtures are deliberately not invented here.
func generate_k2_triple_round_robin_pairings(season: int = 2027) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not loaded or not TestDatabase.loaded or season <= 0:
		load_error = "K2 대진표 생성에 필요한 DB/시즌 값이 준비되지 않았습니다."
		return result
	var club_ids := TestDatabase.get_team_ids("K2")
	club_ids.sort()
	if club_ids.size() != 14:
		load_error = "K2 풀 리그 대진표는 정확히 14개 구단이 필요합니다."
		return result
	var original_ids := club_ids.duplicate()
	for club_id in club_ids:
		var club := TestDatabase.get_team(club_id)
		if club.is_empty() or str(club.get("league", "")).to_upper() != "K2":
			load_error = "K2 대진표에 유효하지 않은 구단이 포함되었습니다: " + club_id
			return result
	for cycle_index in range(3):
		var rotation := original_ids.duplicate()
		for round_index in range(13):
			var round_number := cycle_index * 13 + round_index + 1
			for pair_index in range(7):
				var first_id: String = rotation[pair_index]
				var second_id: String = rotation[13 - pair_index]
				var first_original_index := original_ids.find(first_id)
				var second_original_index := original_ids.find(second_id)
				var index_delta := (second_original_index - first_original_index + 14) % 14
				var first_is_home := false
				if index_delta >= 1 and index_delta <= 6:
					first_is_home = true
				elif index_delta == 7:
					first_is_home = first_original_index % 2 == 0
				if cycle_index == 1:
					first_is_home = not first_is_home
				var home_id := first_id if first_is_home else second_id
				var away_id := second_id if first_is_home else first_id
				result.append({
					"fixture_id": build_fixture_id(season, "K2", round_number, home_id, away_id),
					"season": season,
					"competition_id": "K2",
					"round_number": round_number,
					"home_club_id": home_id,
					"away_club_id": away_id
				})
			var last_id: String = rotation.pop_back()
			rotation.insert(1, last_id)
	load_error = ""
	print("[SeasonSchedule] K2_TRIPLE_ROUND_ROBIN_BUILT season=", season,
		" rounds=39 fixtures=", result.size(), " dates_assigned=false")
	return result

func get_fixture(fixture_id: String) -> Dictionary:
	var value: Variant = fixtures.get(fixture_id, {})
	return value.duplicate(true) if value is Dictionary else {}

func get_fixtures(season: int, competition_id: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for value in fixtures.values():
		if not value is Dictionary or int(value.get("season", 0)) != season:
			continue
		if not competition_id.is_empty() and str(value.get("competition_id", "")) != competition_id:
			continue
		result.append(value.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if str(a.get("date", "")) == str(b.get("date", "")):
			return int(a.get("round_number", 0)) < int(b.get("round_number", 0))
		return str(a.get("date", "")) < str(b.get("date", ""))
	)
	return result

## A newly created career starts with a fresh season fixture progression.
## Preserve the imported fixture dates/pairings, but clear completion states left by
## a previous career stored in the shared user://season_schedule.json.
func reset_progress_for_new_career() -> bool:
	load_error = ""
	if not loaded:
		load_error = "새 커리어의 시즌 일정을 초기화할 수 없습니다: 일정 시스템이 준비되지 않았습니다."
		return false
	var previous := fixtures.duplicate(true)
	var previous_selected_fixture_id := selected_fixture_id
	var reset_count := 0
	for fixture_id in fixtures.keys():
		var value: Variant = fixtures[fixture_id]
		if not value is Dictionary:
			continue
		var fixture: Dictionary = value.duplicate(true)
		var changed := false
		if str(fixture.get("status", "scheduled")) != "scheduled":
			fixture["status"] = "scheduled"
			changed = true
		# Remove only match-result payload fields; keep authoritative pairing/date metadata.
		for result_key in ["home_score", "away_score", "score", "result",
			"match_result", "match_data", "winner_club_id", "completed_at"]:
			if fixture.has(result_key):
				fixture.erase(result_key)
				changed = true
		if changed:
			fixtures[fixture_id] = fixture
			reset_count += 1
	selected_fixture_id = ""
	if FileAccess.file_exists(SELECTED_FIXTURE_PATH):
		var remove_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(SELECTED_FIXTURE_PATH))
		if remove_error != OK:
			fixtures = previous
			selected_fixture_id = previous_selected_fixture_id
			load_error = "이전 커리어 선택 경기 정보를 초기화할 수 없습니다: " + error_string(remove_error)
			return false
	if not save_schedule():
		fixtures = previous
		selected_fixture_id = previous_selected_fixture_id
		return false
	print("[SeasonSchedule] NEW_CAREER_PROGRESS_RESET fixtures=", fixtures.size(),
		" statuses_reset=", reset_count, " selected_fixture_cleared=true fixture_dates_preserved=true")
	return true

func mark_completed(fixture_id: String, persist: bool = true) -> bool:
	load_error = ""
	if not fixtures.has(fixture_id):
		load_error = "등록되지 않은 fixture_id입니다."
		return false
	var fixture: Dictionary = fixtures[fixture_id]
	if str(fixture.get("status", "")) == "completed":
		load_error = "이미 완료 처리된 경기입니다."
		return false
	fixture["status"] = "completed"
	fixtures[fixture_id] = fixture
	if persist and not save_schedule():
		fixture["status"] = "scheduled"
		fixtures[fixture_id] = fixture
		return false
	if persist:
		print("[SeasonSchedule] FIXTURE_COMPLETED id=", fixture_id)
	return true

func save_schedule() -> bool:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		load_error = "시즌 일정 저장 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"schema_version": SCHEMA_VERSION, "fixtures": fixtures}, "\t"))
	file.close()
	return true

## Exports the validated local schedule into the project so it can be shared through Git.
## Existing bundled data is never overwritten automatically.
func export_bundled_schedule() -> bool:
	load_error = ""
	var k1 := get_fixtures(2027, "K1")
	var k2 := get_fixtures(2027, "K2")
	if k1.size() != 273 or k2.size() != 273:
		load_error = "공유 일정 내보내기에는 K1/K2 각 273경기가 필요합니다."
		return false
	if FileAccess.file_exists(BUNDLED_SAVE_PATH):
		load_error = "공유 일정 파일이 이미 존재하여 덮어쓰기를 거부합니다: " + BUNDLED_SAVE_PATH
		return false
	var file := FileAccess.open(BUNDLED_SAVE_PATH, FileAccess.WRITE)
	if file == null:
		load_error = "공유 일정 파일 생성 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"schema_version": SCHEMA_VERSION, "fixtures": fixtures}, "\t"))
	file.close()
	print("[SeasonSchedule] BUNDLED_SCHEDULE_EXPORTED path=", BUNDLED_SAVE_PATH,
		" total=", fixtures.size(), " K1=", k1.size(), " K2=", k2.size())
	return true

## Builds K1 triple round-robin pairings only. Dates are intentionally omitted:
## the 2027 calendar must be assigned separately using the 2026 season cadence.
## 14 clubs x 13 opponents x 3 meetings = 39 rounds / 273 fixtures.
func generate_k1_triple_round_robin_pairings(season: int = 2027) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not loaded or not TestDatabase.loaded or season <= 0:
		load_error = "K1 대진표 생성에 필요한 DB/시즌 값이 준비되지 않았습니다."
		return result
	var club_ids := TestDatabase.get_team_ids("K1")
	club_ids.sort()
	if club_ids.size() != 14:
		load_error = "K1 풀 리그 대진표는 정확히 14개 구단이 필요합니다."
		return result
	var original_ids := club_ids.duplicate()
	for club_id in club_ids:
		var club := TestDatabase.get_team(club_id)
		if club.is_empty() or str(club.get("league", "")).to_upper() != "K1":
			load_error = "K1 대진표에 유효하지 않은 구단이 포함되었습니다: " + club_id
			return result
	for cycle_index in range(3):
		var rotation := original_ids.duplicate()
		for round_index in range(13):
			var round_number := cycle_index * 13 + round_index + 1
			for pair_index in range(7):
				var first_id: String = rotation[pair_index]
				var second_id: String = rotation[13 - pair_index]
				var first_original_index := original_ids.find(first_id)
				var second_original_index := original_ids.find(second_id)
				var index_delta := (second_original_index - first_original_index + 14) % 14
				var first_is_home := false
				if index_delta >= 1 and index_delta <= 6:
					first_is_home = true
				elif index_delta == 7:
					first_is_home = first_original_index % 2 == 0
				if cycle_index == 1:
					first_is_home = not first_is_home
				var home_id := first_id if first_is_home else second_id
				var away_id := second_id if first_is_home else first_id
				result.append({
					"fixture_id": build_fixture_id(season, "K1", round_number, home_id, away_id),
					"season": season,
					"competition_id": "K1",
					"round_number": round_number,
					"home_club_id": home_id,
					"away_club_id": away_id
				})
			var last_id: String = rotation.pop_back()
			rotation.insert(1, last_id)
	load_error = ""
	print("[SeasonSchedule] K1_TRIPLE_ROUND_ROBIN_BUILT season=", season,
		" rounds=39 fixtures=", result.size(), " dates_assigned=false")
	return result
