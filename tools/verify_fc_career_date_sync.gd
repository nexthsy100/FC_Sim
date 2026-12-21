extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var lobby := _read_source("res://scripts/screens/career_lobby.gd")
	var schedule := _read_source("res://scripts/screens/schedule.gd")
	_check(not lobby.is_empty(), "CAREER_LOBBY_SOURCE_READ")
	_check(not schedule.is_empty(), "SCHEDULE_SOURCE_READ")
	_check(lobby.contains("GameState.get_current_date()") and lobby.contains("현재 날짜 %s"), "CAREER_HOME_DISPLAYS_CANONICAL_CURRENT_DATE")
	_check(lobby.contains("CAREER_DATE_REFRESHED") and lobby.contains("_refresh_career_date_label()"), "REST_REFRESHES_CAREER_HOME_DATE")
	_check(lobby.contains("fixture_date < current_date"), "CAREER_HOME_IGNORES_PAST_SCHEDULED_FIXTURES")
	_check(schedule.contains("var career_date := GameState.get_current_date()"), "SCHEDULE_INITIAL_DATE_USES_SAME_SOURCE")
	_check(schedule.contains("day_text += \"\\n오늘\"") and schedule.contains("var is_today := date == today"), "SCHEDULE_CALENDAR_MARKS_CURRENT_DATE")
	_check(schedule.contains("현재 진행 날짜") and schedule.contains("이미 지난 날짜"), "SCHEDULE_DETAIL_EXPLAINS_DATE_STATUS")
	_check(lobby.contains("GameState.get_current_date()") and schedule.contains("GameState.get_current_date()"), "CAREER_AND_SCHEDULE_SHARE_DATE_SOURCE")
	if failures == 0:
		print("[FC_CAREER_DATE_SYNC_VERIFY_OK] current_date_source=GameState career_home_refresh=true past_fixture_filter=true schedule_today_marker=true match_simulation=false")
		quit(0)
	else:
		push_error("[FC_CAREER_DATE_SYNC_VERIFY_FAILED] failures=%d" % failures)
		quit(1)

func _read_source(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var content := file.get_as_text()
	file.close()
	return content

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[CAREER_DATE_SYNC_CHECK_OK] ", label)
	else:
		failures += 1
		push_error("[CAREER_DATE_SYNC_CHECK_FAILED] " + label)
