extends Node
## FC_Sim-owned authoritative fixture registry. Schedule dates/opponents are imported,
## never fabricated here. Fixture IDs are stable for a season/competition/round/pairing.

const SAVE_PATH := "user://season_schedule.json"
const SCHEMA_VERSION := 1

var fixtures: Dictionary = {}
var loaded := false
var load_error := ""

func _ready() -> void:
	load_schedule()

func load_schedule() -> bool:
	fixtures.clear()
	load_error = ""
	if FileAccess.file_exists(SAVE_PATH):
		var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if file == null:
			load_error = "시즌 일정 파일을 열 수 없습니다."
			return false
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
			load_error = "시즌 일정 파일 스키마가 올바르지 않습니다."
			return false
		var rows: Variant = parsed.get("fixtures", null)
		if not rows is Dictionary:
			load_error = "시즌 일정 파일에 fixtures가 없습니다."
			return false
		fixtures = rows.duplicate(true)
	loaded = true
	print("[SeasonSchedule] loaded fixtures=", fixtures.size(), " schema=", SCHEMA_VERSION)
	return true

func build_fixture_id(season: int, competition_id: String, round_number: int,
		home_club_id: String, away_club_id: String) -> String:
	return "%d:%s:R%02d:%s:%s" % [
		season, competition_id.strip_edges().to_upper(), round_number,
		home_club_id.strip_edges().to_upper(), away_club_id.strip_edges().to_upper()
	]

## Imports an authoritative schedule supplied by the season/competition data source.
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
		if competition_id.is_empty() or round_number <= 0 or match_date.is_empty():
			load_error = "일정 %d번의 대회/라운드/날짜가 누락되었습니다." % (index + 1)
			return false
		if home_id.is_empty() or away_id.is_empty() or home_id == away_id:
			load_error = "일정 %d번의 홈/원정 구단이 올바르지 않습니다." % (index + 1)
			return false
		if not TestDatabase.loaded or not TestDatabase.teams_by_id.has(home_id) or not TestDatabase.teams_by_id.has(away_id):
			load_error = "일정 %d번에 DB 미등록 구단이 있습니다." % (index + 1)
			return false
		var home_team: Dictionary = TestDatabase.teams_by_id[home_id]
		var away_team: Dictionary = TestDatabase.teams_by_id[away_id]
		if str(home_team.get("league", "")) != str(away_team.get("league", "")):
			load_error = "동일 리그가 아닌 구단끼리의 일정입니다."
			return false
		var fixture_id := build_fixture_id(season, competition_id, round_number, home_id, away_id)
		if staged.has(fixture_id):
			load_error = "중복 일정 ID: " + fixture_id
			return false
		staged[fixture_id] = {
			"fixture_id": fixture_id, "season": season,
			"competition_id": competition_id, "round_number": round_number,
			"date": match_date, "home_club_id": home_id, "away_club_id": away_id,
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
	print("[SeasonSchedule] FIXTURE_COMPLETED id=", fixture_id)
	return true

func save_schedule() -> bool:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		load_error = "시즌 일정 저장 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"schema_version": SCHEMA_VERSION, "fixtures": fixtures}, "\t"))
	file.close()
	return true
