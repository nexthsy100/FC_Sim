extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[TRAINING_WEEKLY_UI_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[TRAINING_WEEKLY_UI_CHECK_FAILED] " + label)

func _read_source(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var content := file.get_as_text()
	file.close()
	return content

func _run() -> void:
	var ui := _read_source("res://scripts/screens/training.gd")
	var state := _read_source("res://scripts/systems/fc_training_game_state.gd")
	_check(not ui.is_empty(), "TRAINING_MENU_SOURCE_READ")
	_check(not state.is_empty(), "TRAINING_STATE_SOURCE_READ")
	if ui.is_empty() or state.is_empty():
		_finish()
		return

	_check(ui.contains("주간 훈련  %d / 3회"), "WEEKLY_SESSION_COUNT_VISIBLE")
	_check(ui.contains("남은 횟수 %d회"), "WEEKLY_REMAINING_COUNT_VISIBLE")
	_check(ui.contains("이번 주기") and ui.contains("window_start") and ui.contains("window_end"),
		"WEEKLY_MONDAY_TO_SUNDAY_RANGE_VISIBLE")
	_check(ui.contains("다음 갱신") and ui.contains("next_reset_date"),
		"NEXT_MONDAY_RESET_DATE_VISIBLE")
	_check(ui.contains("이번 주 완료 종목") and ui.contains("used_names"),
		"USED_TRAINING_NAMES_VISIBLE")
	_check(ui.contains("이번 주 완료"), "USED_TRAINING_CARD_BADGE_VISIBLE")
	_check(ui.contains("GameState.can_train(training_name)"),
		"START_BUTTON_USES_CANONICAL_TRAINING_AVAILABILITY")
	_check(state.contains('"next_reset_date": next_monday'),
		"GAME_STATE_EXPOSES_NEXT_MONDAY_DATE")
	_check(not ui.contains("최근 3일"), "OLD_ROLLING_THREE_DAY_LABEL_REMOVED")

	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[FC_TRAINING_WEEKLY_UI_VERIFY_OK] weekly_limit=3 reset=MONDAY used_names=true availability_bound=true match_simulation=false")
		quit(0)
	else:
		print("[FC_TRAINING_WEEKLY_UI_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
