extends Node
## FC training adapter. Frozen source attributes stay immutable; live Open Football skills and development state are saved in PlayerCareerState.

const SAVE_PATH := "user://player_career_training.json"
var save_path: String = SAVE_PATH
const SCHEMA_VERSION := 1
const TRAINING_POINTS_MAX := 100
const TRAINING_POINTS_START := 100
const TRAINING_POINTS_COST := 5
const TRAINING_CYCLE_MAX_SESSIONS := 3
const PLAYABLE_TRAINING := ["골 결정력", "프리킥", "중거리 슈팅", "드리블", "크로스", "스피드", "근력(스테미너)"]

# Training growth pathways. Weights are relative relevance, not direct attribute points.
# Every outfield attribute is reachable through at least one of the seven existing drills.
const FIELD_TRAINING_GROWTH := {
	"골 결정력": {"primary": ["finishing", "penalty_taking", "heading"], "secondary": ["first_touch", "composure", "decisions", "anticipation"], "support": ["off_the_ball", "concentration", "positioning", "balance"]},
	"프리킥": {"primary": ["free_kick_taking", "technique", "corners"], "secondary": ["crossing", "passing", "vision", "composure"], "support": ["decisions", "concentration", "long_throws", "balance"]},
	"중거리 슈팅": {"primary": ["long_shots", "technique", "finishing"], "secondary": ["composure", "decisions", "concentration", "anticipation"], "support": ["heading", "first_touch", "balance", "positioning"]},
	"드리블": {"primary": ["dribbling", "first_touch", "technique"], "secondary": ["agility", "flair", "acceleration", "balance"], "support": ["vision", "decisions", "composure", "off_the_ball"]},
	"크로스": {"primary": ["crossing", "passing", "vision"], "secondary": ["corners", "first_touch", "technique", "off_the_ball"], "support": ["teamwork", "decisions", "positioning", "long_throws", "heading"]},
	"스피드": {"primary": ["pace", "acceleration", "agility"], "secondary": ["stamina", "natural_fitness", "work_rate", "balance"], "support": ["jumping_reach", "anticipation", "concentration", "marking", "tackling", "bravery"]},
	"근력(스테미너)": {"primary": ["strength", "stamina", "natural_fitness"], "secondary": ["jumping_reach", "balance", "heading", "aggression"], "support": ["bravery", "determination", "work_rate", "leadership", "teamwork", "marking", "tackling"]}
}
const GOALKEEPER_TRAINING_GROWTH := {
	"골 결정력": {"primary": ["reflexes", "handling", "one_on_ones"], "secondary": ["command_of_area", "aerial_reach"], "support": ["communication", "eccentricity"]},
	"프리킥": {"primary": ["kicking", "throwing"], "secondary": ["communication", "decisions"], "support": ["eccentricity", "composure"]},
	"중거리 슈팅": {"primary": ["reflexes", "handling"], "secondary": ["one_on_ones", "positioning"], "support": ["command_of_area", "concentration"]},
	"드리블": {"primary": ["rushing_out", "one_on_ones"], "secondary": ["kicking", "agility"], "support": ["reflexes", "decisions", "composure"]},
	"크로스": {"primary": ["aerial_reach", "command_of_area", "handling"], "secondary": ["communication", "punching"], "support": ["throwing", "positioning", "eccentricity"]},
	"스피드": {"primary": ["rushing_out", "one_on_ones", "reflexes"], "secondary": ["agility", "acceleration"], "support": ["handling", "concentration", "anticipation"]},
	"근력(스테미너)": {"primary": ["aerial_reach", "punching", "strength"], "secondary": ["command_of_area", "jumping_reach"], "support": ["communication", "bravery", "natural_fitness"]}
}

var _data: Dictionary = {}
var loaded := false
var load_error := ""

func _ready() -> void:
	var season1_run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if not season1_run_id.is_empty():
		save_path = "user://fc_sim_season1_" + season1_run_id + "_player_career_training.json"
	elif OS.get_environment("FC_SIM_SAFE_VERIFY") == "1":
		save_path = "user://fc_sim_safe_verify_player_career_training.json"
	load_training_state()


func load_training_state() -> bool:
	_data = {"schema_version": SCHEMA_VERSION, "native_id": 0, "training_points": TRAINING_POINTS_START, "current_date": "2027-01-01", "progressed_through_date": "2026-12-31", "history": []}
	load_error = ""
	if FileAccess.file_exists(save_path):
		var file := FileAccess.open(save_path, FileAccess.READ)
		if file == null:
			load_error = "훈련 데이터 파일을 열 수 없습니다."
			return false
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
			load_error = "훈련 데이터 스키마가 올바르지 않습니다."
			return false
		_data = parsed
	var profile := CareerProfile.get_profile()
	var native_id := int(profile.get("native_id", 0))
	if native_id <= 0:
		loaded = true
		return true
	if int(_data.get("native_id", 0)) != native_id:
		var profile_date := str(profile.get("current_date", "2027-01-01"))
		_data = {"schema_version": SCHEMA_VERSION, "native_id": native_id,
			"training_points": TRAINING_POINTS_START, "current_date": profile_date,
			"progressed_through_date": _previous_calendar_date(profile_date), "history": []}
	else:
		_data["training_points"] = clampi(int(_data.get("training_points", TRAINING_POINTS_START)), 0, TRAINING_POINTS_MAX)
		_data["current_date"] = str(_data.get("current_date", "2027-01-01"))
		var history: Variant = _data.get("history", [])
		_data["history"] = history if history is Array else []
		# Older saves have no daily progression cursor. Start at the day before
		# their current date so today's fixtures are not silently skipped.
		_data["progressed_through_date"] = str(_data.get("progressed_through_date",
			_previous_calendar_date(str(_data["current_date"]))))
	loaded = true
	return _save()

## Bind training/date state to the newly created player and restart the season clock.
func reset_for_new_career(native_id: int) -> bool:
	if not loaded or native_id <= 0:
		load_error = "새 커리어 훈련/날짜 데이터를 초기화할 수 없습니다."
		return false
	var previous := _data.duplicate(true)
	_data = {
		"schema_version": SCHEMA_VERSION,
		"native_id": native_id,
		"training_points": TRAINING_POINTS_START,
		"current_date": "2027-01-01",
		"progressed_through_date": "2026-12-31",
		"history": []
	}
	if not _save():
		_data = previous
		return false
	print("[GameState] NEW_CAREER_RESET native_id=", native_id,
		" current_date=2027-01-01 training_points=", TRAINING_POINTS_START,
		" training_history=0")
	return true


func _save() -> bool:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		load_error = "훈련 데이터 저장 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify(_data, "\t"))
	file.close()
	load_error = ""
	return true

func _ensure_profile_binding() -> void:
	var native_id := int(CareerProfile.get_profile().get("native_id", 0))
	if native_id <= 0 or int(_data.get("native_id", 0)) == native_id:
		return
	var bound_date := str(CareerProfile.get_profile().get("current_date", "2027-01-01"))
	_data = {"schema_version": SCHEMA_VERSION, "native_id": native_id,
		"training_points": TRAINING_POINTS_START,
		"current_date": bound_date,
		"progressed_through_date": _previous_calendar_date(bound_date),
		"history": []}
	_save()

func get_current_date() -> String:
	_ensure_profile_binding()
	return str(_data.get("current_date", "2027-01-01"))


func get_progressed_through_date() -> String:
	_ensure_profile_binding()
	return str(_data.get("progressed_through_date", get_current_date()))


## Commits the daily simulation cursor only after every fixture and save for that
## date has been verified. This is intentionally separate from current_date:
## training can advance the calendar while the previous day still awaits simulation.
func set_progressed_through_date(date_value: String) -> bool:
	if not loaded or date_value.length() != 10:
		load_error = "하루 진행 저장 날짜 형식이 올바르지 않습니다."
		return false
	var previous := get_progressed_through_date()
	if date_value < previous or date_value > get_current_date():
		load_error = "하루 진행 저장 날짜가 현재 커리어 날짜 범위를 벗어났습니다."
		return false
	var old_value := previous
	_data["progressed_through_date"] = date_value
	if not _save():
		_data["progressed_through_date"] = old_value
		return false
	print("[GameState] DAILY_PROGRESS_CURSOR_COMMITTED date=", date_value)
	return true


func set_current_date(date_value: String) -> bool:
	if not loaded or date_value.length() != 10:
		load_error = "커리어 날짜 형식이 올바르지 않습니다."
		return false
	var parts := date_value.split("-")
	if parts.size() != 3 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		load_error = "커리어 날짜 형식이 올바르지 않습니다."
		return false
	var year := int(parts[0])
	var month := int(parts[1])
	var day := int(parts[2])
	if year < 2027 or month < 1 or month > 12 or day < 1:
		load_error = "커리어 날짜 범위를 벗어났습니다."
		return false
	var unix_time := Time.get_unix_time_from_datetime_string(date_value + "T00:00:00")
	var parsed_date := Time.get_datetime_dict_from_unix_time(unix_time)
	if int(parsed_date.get("year", 0)) != year or int(parsed_date.get("month", 0)) != month or int(parsed_date.get("day", 0)) != day:
		load_error = "존재하지 않는 커리어 날짜입니다."
		return false
	var previous := str(_data.get("current_date", "2027-01-01"))
	if date_value < previous:
		load_error = "커리어 날짜를 과거로 되돌릴 수 없습니다."
		return false
	_data["current_date"] = date_value
	if not _save():
		_data["current_date"] = previous
		return false
	load_error = ""
	print("[GameState] CAREER_DATE_ADVANCED from=", previous, " to=", date_value)
	return true

func _training_skill_binding(attribute_key: String, group_name: String) -> String:
	if group_name == "technical" and attribute_key == "free_kick_taking":
		return "free_kicks"
	if group_name == "physical" and attribute_key == "jumping_reach":
		return "jumping"
	return attribute_key


func _open_football_skill_to_source(value: float) -> float:
	return clampf(1.0 + (value - 1.0) * (98.0 / 19.0), 1.0, 99.0)


func get_player() -> Dictionary:
	_ensure_profile_binding()
	var profile := CareerProfile.get_profile()
	var attributes: Dictionary = profile.get("source_attributes", {})
	var native_id := int(profile.get("native_id", 0))
	var career_state := PlayerCareerState.get_player_state_by_native_id(native_id) if native_id > 0 else {}
	var live_skills: Dictionary = career_state.get("of_player_skills", {})
	var stats: Dictionary = {}
	for group_name in ["technical", "mental", "physical", "goalkeeping"]:
		var group: Variant = attributes.get(group_name, {})
		var live_group: Variant = live_skills.get(group_name, {})
		if group is Dictionary:
			for key in group:
				var value := float(group[key])
				if live_group is Dictionary:
					var skill_key := _training_skill_binding(str(key), group_name)
					if live_group.has(skill_key):
						value = _open_football_skill_to_source(float(live_group[skill_key]))
				stats[str(key)] = value
	# Legacy training physics inputs are derived only for this training session.
	stats["shooting"] = int(stats.get("finishing", 60))
	stats["long_shooting"] = int(stats.get("long_shots", 60))
	stats["free_kick_accuracy"] = int(stats.get("free_kick_taking", 60))
	stats["curve"] = int(stats.get("technique", 60))
	stats["shot_power"] = int(stats.get("finishing", 60))
	stats["dribble"] = int(stats.get("dribbling", 60))
	stats["ball_control"] = int(stats.get("first_touch", 60))
	stats["sprint_speed"] = int(stats.get("pace", 60))
	stats["jumping"] = int(stats.get("jumping_reach", 60))
	var state := career_state
	return {
		"name": str(profile.get("name", "선수")),
		"native_id": native_id,
		"club_id": str(profile.get("club_id", "")),
		"position": str(profile.get("position", "FW")),
		"stats": stats,
		"fitness": roundi(float(state.get("fitness", 9000)) / 100.0),
		"training_points": get_training_points(),
		"skill_levels": {},
		"equipped_skills": []
	}

func get_training_points() -> int:
	_ensure_profile_binding()
	return clampi(int(_data.get("training_points", TRAINING_POINTS_START)), 0, TRAINING_POINTS_MAX)

func is_match_today() -> bool:
	if not SeasonSchedule.loaded or not CareerProfile.has_profile():
		return false
	var career_club_id := str(CareerProfile.get_profile().get("club_id", ""))
	if career_club_id.is_empty():
		return false
	var today := get_current_date()
	for fixture in SeasonSchedule.get_fixtures(2027):
		var fixture_date := str(fixture.get("date", fixture.get("fixture_date", ""))).substr(0, 10)
		if fixture_date != today:
			continue
		if str(fixture.get("home_club_id", "")) == career_club_id \
				or str(fixture.get("away_club_id", "")) == career_club_id:
			return true
	return false

func _canonical_training_name(training_name: String) -> String:
	var value := training_name.strip_edges().replace(" 3D", "")
	if value.contains("골 결정력"): return "골 결정력"
	if value.contains("중거리"): return "중거리 슈팅"
	if value.contains("프리킥"): return "프리킥"
	if value.contains("드리블"): return "드리블"
	if value.contains("크로스"): return "크로스"
	if value.contains("스피드"): return "스피드"
	if value.contains("근력") or value.contains("웨이트"): return "근력(스테미너)"
	return value

func _get_monday_of_week(date_value: String) -> String:
	if date_value.length() != 10:
		return date_value
	var date_unix := Time.get_unix_time_from_datetime_string(date_value + "T00:00:00")
	var date_info := Time.get_datetime_dict_from_unix_time(date_unix)
	# Godot weekday: Sunday=0 ... Saturday=6. Monday is the weekly reset anchor.
	var days_since_monday := (int(date_info.get("weekday", 1)) + 6) % 7
	var monday_info := Time.get_datetime_dict_from_unix_time(date_unix - days_since_monday * 86400)
	return "%04d-%02d-%02d" % [monday_info.year, monday_info.month, monday_info.day]

func get_training_cycle_status() -> Dictionary:
	var today := get_current_date()
	var window_start := _get_monday_of_week(today)
	var next_monday := _next_calendar_date(window_start)
	for _day in range(6):
		next_monday = _next_calendar_date(next_monday)
	var used_names: Array[String] = []
	var sessions := 0
	for entry in _data.get("history", []):
		if not entry is Dictionary:
			continue
		var entry_date := str(entry.get("date", "")).substr(0, 10)
		if entry_date < window_start or entry_date >= next_monday:
			continue
		sessions += 1
		var canonical := _canonical_training_name(str(entry.get("training", "")))
		if not canonical.is_empty() and not used_names.has(canonical):
			used_names.append(canonical)
	var sunday_info := Time.get_datetime_dict_from_unix_time(
		Time.get_unix_time_from_datetime_string(next_monday + "T00:00:00") - 86400)
	var window_end := "%04d-%02d-%02d" % [sunday_info.year, sunday_info.month, sunday_info.day]
	return {"window_start": window_start, "window_end": window_end,
		"next_reset_date": next_monday,
		"sessions": sessions, "remaining": maxi(0, TRAINING_CYCLE_MAX_SESSIONS - sessions),
		"used_names": used_names, "reset_day": "월요일"}

func can_train(training_name: String) -> Dictionary:
	if not loaded:
		return {"success": false, "reason": load_error if not load_error.is_empty() else "훈련 데이터가 준비되지 않았습니다."}
	if not CareerProfile.has_profile():
		return {"success": false, "reason": "커리어 데이터가 없습니다."}
	if not SeasonSchedule.loaded:
		return {"success": false, "reason": "시즌 일정 데이터가 준비되지 않았습니다."}
	if not PlayerCareerState.loaded:
		return {"success": false, "reason": "선수 컨디션 데이터가 준비되지 않았습니다."}
	if is_match_today():
		return {"success": false, "reason": "오늘은 경기일이라 훈련할 수 없습니다."}
	if int(get_player().get("fitness", 0)) < TRAINING_POINTS_COST:
		return {"success": false, "reason": "선수 체력이 부족합니다. 휴식 후 다시 훈련하세요."}
	if not PLAYABLE_TRAINING.has(_canonical_training_name(training_name)):
		return {"success": false, "reason": "선택할 수 없는 훈련입니다."}
	var cycle := get_training_cycle_status()
	if int(cycle.get("sessions", 0)) >= TRAINING_CYCLE_MAX_SESSIONS:
		return {"success": false, "reason": "이번 주 훈련 3회를 모두 사용했습니다. 다음 월요일에 훈련 횟수가 갱신됩니다."}
	if cycle.get("used_names", []).has(_canonical_training_name(training_name)):
		return {"success": false, "reason": "이번 주에 이미 진행한 훈련입니다. 다음 월요일에 다시 선택할 수 있습니다."}
	if get_training_points() < TRAINING_POINTS_COST:
		return {"success": false, "reason": "훈련 포인트가 부족합니다. 휴식이 필요합니다."}
	return {"success": true, "remaining": int(cycle.get("remaining", 0))}

func _map_attribute_key(key: String) -> String:
	# Preserve every canonical CareerProfile attribute, including mental attributes
	# such as composure/concentration that are valid growth targets but are not aliases.
	if key in CareerProfile.TECHNICAL_KEYS or key in CareerProfile.MENTAL_KEYS \
			or key in CareerProfile.PHYSICAL_KEYS or key in CareerProfile.GOALKEEPING_KEYS:
		return key
	match key:
		"finishing", "positioning", "heading", "passing", "vision", "acceleration", "stamina", "strength", "agility", "balance", "pace", "dribbling", "first_touch", "technique", "free_kick_taking", "long_shots", "jumping_reach", "off_the_ball":
			return key
		"free_kick_accuracy":
			return "free_kick_taking"
		"curve":
			return "technique"
		"shot_power":
			return "finishing"
		"long_shooting":
			return "long_shots"
		"dribble":
			return "dribbling"
		"ball_control":
			return "first_touch"
		"sprint_speed":
			return "pace"
		"jumping":
			return "jumping_reach"
		"short_passing", "long_passing":
			return "passing"
		"shooting":
			return "finishing"
		_:
			return ""


func _build_weighted_training_growth(training_name: String, total_xp: int, is_goalkeeper: bool) -> Array[Dictionary]:
	var profiles: Dictionary = GOALKEEPER_TRAINING_GROWTH if is_goalkeeper else FIELD_TRAINING_GROWTH
	var profile: Dictionary = profiles.get(_canonical_training_name(training_name), {})
	if profile.is_empty() or total_xp <= 0:
		return []
	var groups: Array = [
		{"keys": profile.get("primary", []), "share": 0.50},
		{"keys": profile.get("secondary", []), "share": 0.30},
		{"keys": profile.get("support", []), "share": 0.20}
	]
	var result: Array[Dictionary] = []
	var remaining := total_xp
	for group_index in range(groups.size()):
		var group: Dictionary = groups[group_index]
		var keys: Array = group.get("keys", [])
		if keys.is_empty():
			continue
		var group_xp := remaining if group_index == groups.size() - 1 else mini(remaining, roundi(float(total_xp) * float(group.get("share", 0.0))))
		if group_xp <= 0:
			continue
		var base_each := int(group_xp / keys.size())
		var remainder := group_xp % keys.size()
		for key_index in range(keys.size()):
			var amount := base_each + (1 if key_index < remainder else 0)
			if amount > 0:
				result.append({"key": str(keys[key_index]), "xp": amount})
		remaining -= group_xp
	if remaining > 0 and not result.is_empty():
		result[0]["xp"] = int(result[0]["xp"]) + remaining
	return result


func get_training_growth_preview(training_name: String, position: String = "FW") -> Dictionary:
	var normalized := _canonical_training_name(training_name)
	if not FIELD_TRAINING_GROWTH.has(normalized):
		return {}
	var is_goalkeeper := position.strip_edges().to_upper() == "GK"
	var profiles: Dictionary = GOALKEEPER_TRAINING_GROWTH if is_goalkeeper else FIELD_TRAINING_GROWTH
	return profiles.get(normalized, {}).duplicate(true)


func complete_training_reward(earned_exp: int, stat_key: String, earned_stat_xp: int,
		secondary_stat_key: String, secondary_stat_xp: int, fitness_cost: int,
		history_entry: Dictionary, additional_growths: Array = []) -> Dictionary:
	if not loaded:
		return {"success": false, "reason": load_error if not load_error.is_empty() else "훈련 데이터가 준비되지 않았습니다.", "growth": {}}
	if not CareerProfile.has_profile() or not PlayerCareerGrowth.loaded:
		return {"success": false, "reason": "커리어 성장 데이터가 준비되지 않았습니다.", "growth": {}}
	var training_name := str(history_entry.get("training", ""))
	var availability := can_train(training_name)
	if not bool(availability.get("success", false)):
		return {"success": false, "reason": str(availability.get("reason", "훈련할 수 없습니다.")), "growth": {}}
	if earned_exp < 0 or earned_stat_xp < 0 or secondary_stat_xp < 0 or fitness_cost < 0:
		return {"success": false, "reason": "훈련 보상 값이 올바르지 않습니다.", "growth": {}}
	if get_training_points() < fitness_cost:
		return {"success": false, "reason": "훈련 포인트가 부족합니다.", "growth": {}}
	var native_id := int(CareerProfile.get_profile().get("native_id", 0))
	var requested_growth_xp := earned_stat_xp + secondary_stat_xp
	for item in additional_growths:
		if item is Dictionary:
			requested_growth_xp += maxi(0, int(item.get("xp", 0)))
	if requested_growth_xp <= 0:
		return {"success": false, "reason": "훈련 성장 EXP가 0 이하입니다.", "growth": {}}
	var profile_position := str(CareerProfile.get_profile().get("position", "FW"))
	var growth_items := _build_weighted_training_growth(training_name, requested_growth_xp,
		profile_position.strip_edges().to_upper() == "GK")
	if growth_items.is_empty():
		return {"success": false, "reason": "훈련별 능력치 성장 경로를 찾을 수 없습니다: " + training_name, "growth": {}}
	var combined: Dictionary = {}
	for item in growth_items:
		var key := str(item.get("key", ""))
		combined[key] = int(combined.get(key, 0)) + int(item.get("xp", 0))
	growth_items.clear()
	var total_growth_xp := 0
	for key in combined:
		var amount := int(combined[key])
		if amount > 0:
			growth_items.append({"key": str(key), "xp": amount})
			total_growth_xp += amount
	var session_date := get_current_date()
	var native_training_name := _canonical_training_name(training_name)
	var old_data := _data.duplicate(true)
	var old_player_state := PlayerCareerState.get_player_state_by_native_id(native_id)
	var profile_payload: Dictionary = CareerProfile.get_profile().duplicate(true)
	profile_payload["is_career_player"] = true
	var state_payload := {str(native_id): old_player_state}
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null or not runtime.has_method("apply_career_training"):
		if is_instance_valid(runtime):
			runtime = null
		return {"success": false, "reason": "Open Football 공식 훈련 API를 사용할 수 없습니다.", "growth": {}}
	var native_json := str(runtime.call("apply_career_training",
		JSON.stringify(profile_payload), JSON.stringify(state_payload), native_training_name,
		session_date, JSON.stringify(growth_items)))
	print("[GameState] OPEN_FOOTBALL_TRAINING_RESULT native_id=", native_id, " payload=", native_json)
	runtime = null
	var native_result: Variant = JSON.parse_string(native_json)
	if not native_result is Dictionary or str(native_result.get("status", "")) != "CAREER_TRAINING_OK":
		var native_error := str(native_result.get("error", "공식 훈련 실행 결과를 해석할 수 없습니다.")) if native_result is Dictionary else "공식 훈련 결과 JSON이 올바르지 않습니다."
		push_error("[GameState] OPEN_FOOTBALL_TRAINING_FAILED native_id=%d training=%s reason=%s" % [native_id, native_training_name, native_error])
		return {"success": false, "reason": native_error, "growth": {}}
	var native_player_state: Variant = native_result.get("player_state", {})
	if not native_player_state is Dictionary or not native_player_state.has("of_player_skills"):
		return {"success": false, "reason": "Open Football 훈련 결과에 실제 능력치 데이터가 없습니다.", "growth": {}}
	var next_player_state := old_player_state.duplicate(true)
	for state_key in ["condition", "fitness", "is_injured", "is_banned",
			"of_player_attributes", "of_player_skills", "of_player_training",
			"of_player_load", "of_player_development"]:
		if native_player_state.has(state_key):
			next_player_state[state_key] = native_player_state[state_key].duplicate(true) if native_player_state[state_key] is Dictionary else native_player_state[state_key]
	next_player_state["fitness"] = maxi(0, int(next_player_state.get("fitness", 9000)) - 1200)
	if not PlayerCareerState.set_player_state_by_native_id(native_id, next_player_state):
		return {"success": false, "reason": "Open Football 훈련 능력치 저장에 실패했습니다.", "growth": {}}
	_data["training_points"] = maxi(0, get_training_points() - fitness_cost)
	var history := history_entry.duplicate(true)
	history["date"] = session_date
	history["stat_xp_earned"] = total_growth_xp
	history["training_points_cost"] = fitness_cost
	history["native_id"] = native_id
	var entries: Array = _data.get("history", [])
	entries.append(history)
	_data["history"] = entries
	# FC 원본과 동일하게 훈련을 마치면 다음 커리어 날짜로 이동한다.
	_data["current_date"] = _next_calendar_date(session_date)
	if not _save():
		_data = old_data
		PlayerCareerState.set_player_state_by_native_id(native_id, old_player_state)
		return {"success": false, "reason": load_error, "growth": {}}
	var session_id := "training_%d_%d" % [native_id, Time.get_ticks_usec()]
	var record := PlayerCareerGrowth.record_training_session(native_id, session_id, training_name,
		growth_items, {"date": session_date, "grade": str(history.get("grade", "")),
		"score": int(history.get("score", 0)), "xp": earned_exp, "result_data": history.get("result_data", {})})
	if not bool(record.get("success", false)):
		_data = old_data
		_save()
		PlayerCareerState.set_player_state_by_native_id(native_id, old_player_state)
		return {"success": false, "reason": str(record.get("error", "성장 기록 저장에 실패했습니다.")), "growth": {}}
	var growth_entries: Array = []
	for item in growth_items:
		growth_entries.append({"key": item.get("key", ""), "xp": item.get("xp", 0)})
	var gains := _build_actual_training_gains(
		native_result.get("skills_before", {}), native_result.get("skills_after", {}), growth_items)
	print("[GameState] OFFICIAL_TRAINING_APPLIED name=", native_training_name,
		" native_id=", native_id, " xp=", total_growth_xp,
		" gains=", gains.size(), " engine=OpenFootball2")
	return {"success": true, "growth": {"gains": gains, "growth_entries": growth_entries,
		"stat_xp_earned": total_growth_xp,
		"training_performance": native_result.get("training_performance", 0.0),
		"training_sessions_completed": native_result.get("training_sessions_completed", 0)},
		"current_date": get_current_date()}

func _build_actual_training_gains(skills_before: Variant, skills_after: Variant,
		growth_items: Array) -> Array[Dictionary]:
	var gains: Array[Dictionary] = []
	if not skills_before is Dictionary or not skills_after is Dictionary:
		return gains
	for item in growth_items:
		if not item is Dictionary:
			continue
		var attribute_key := str(item.get("key", ""))
		var group_name := "technical"
		if attribute_key in CareerProfile.MENTAL_KEYS:
			group_name = "mental"
		elif attribute_key in CareerProfile.PHYSICAL_KEYS:
			group_name = "physical"
		elif attribute_key in CareerProfile.GOALKEEPING_KEYS:
			group_name = "goalkeeping"
		var skill_key := _training_skill_binding(attribute_key, group_name)
		var before_group: Dictionary = skills_before.get(group_name, {})
		var after_group: Dictionary = skills_after.get(group_name, {})
		if not before_group.has(skill_key) or not after_group.has(skill_key):
			continue
		var before_value := _open_football_skill_to_source(float(before_group[skill_key]))
		var after_value := _open_football_skill_to_source(float(after_group[skill_key]))
		var delta := after_value - before_value
		if delta > 0.0001:
			gains.append({
				"key": attribute_key,
				"label": str(GameData.STAT_LABELS.get(attribute_key, attribute_key)),
				"before": before_value,
				"after": after_value,
				"amount": delta,
				"value": after_value
			})
	return gains


func consume_training_points(cost: int) -> Dictionary:
	if not loaded or not CareerProfile.has_profile():
		return {"success": false, "reason": "훈련 데이터 또는 커리어 데이터가 준비되지 않았습니다."}
	if cost < 0 or get_training_points() < cost:
		return {"success": false, "reason": "훈련 포인트가 부족합니다."}
	var old_data := _data.duplicate(true)
	_data["training_points"] = get_training_points() - cost
	if not _save():
		_data = old_data
		return {"success": false, "reason": load_error}
	return {"success": true, "training_points": get_training_points()}

func _previous_calendar_date(date_value: String) -> String:
	if date_value.length() != 10:
		return date_value
	var date_unix := Time.get_unix_time_from_datetime_string(date_value + "T00:00:00") - 86400
	var date_info := Time.get_datetime_dict_from_unix_time(date_unix)
	return "%04d-%02d-%02d" % [date_info.year, date_info.month, date_info.day]

func _next_calendar_date(date_value: String) -> String:
	if date_value.length() != 10:
		return date_value
	var date_unix := Time.get_unix_time_from_datetime_string(date_value + "T00:00:00") + 86400
	var next_date := Time.get_datetime_dict_from_unix_time(date_unix)
	return "%04d-%02d-%02d" % [next_date.year, next_date.month, next_date.day]

func rest_training_points() -> Dictionary:
	if not loaded or not CareerProfile.has_profile():
		return {"success": false, "reason": "훈련 데이터 또는 커리어 데이터가 준비되지 않았습니다."}
	if not SeasonSchedule.loaded:
		return {"success": false, "reason": "시즌 일정 데이터가 준비되지 않았습니다."}
	if is_match_today():
		return {"success": false, "reason": "오늘은 경기일입니다."}
	var native_id := int(CareerProfile.get_profile().get("native_id", 0))
	var old_state := PlayerCareerState.get_player_state_by_native_id(native_id)
	var new_state := old_state.duplicate(true)
	new_state["fitness"] = mini(10000, int(new_state.get("fitness", 9000)) + 1000)
	var old_data := _data.duplicate(true)
	_data["training_points"] = mini(TRAINING_POINTS_MAX, get_training_points() + 10)
	_data["current_date"] = _next_calendar_date(get_current_date())
	if not PlayerCareerState.set_player_state_by_native_id(native_id, new_state) or not _save():
		_data = old_data
		PlayerCareerState.set_player_state_by_native_id(native_id, old_state)
		return {"success": false, "reason": "휴식 데이터를 저장하지 못했습니다."}
	return {"success": true, "training_points": get_training_points(), "current_date": get_current_date()}
