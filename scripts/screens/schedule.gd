extends Control
## Scene-editable 2027 fixture calendar. Read-only: never advances time or simulates matches.

const SEASON := 2027
const WEEKDAYS := ["일", "월", "화", "수", "목", "금", "토"]
const DAY_SCENE: PackedScene = preload("res://scenes/common/cards/calendar_day_button.tscn")
const FIXTURE_CARD_SCENE: PackedScene = preload("res://scenes/common/cards/schedule_fixture_card.tscn")

@onready var subtitle: Label = $SafeArea/RootLayout/Header/Subtitle
@onready var fixture_summary: Label = $SafeArea/RootLayout/FixtureSummary
@onready var month_title: Label = $SafeArea/RootLayout/ContentScroll/Content/CalendarPanel/CalendarBody/MonthNavigation/MonthTitle
@onready var calendar_grid: GridContainer = $SafeArea/RootLayout/ContentScroll/Content/CalendarPanel/CalendarBody/CalendarGrid
@onready var previous_button: Button = $SafeArea/RootLayout/ContentScroll/Content/CalendarPanel/CalendarBody/MonthNavigation/PreviousMonth
@onready var next_button: Button = $SafeArea/RootLayout/ContentScroll/Content/CalendarPanel/CalendarBody/MonthNavigation/NextMonth
@onready var selected_date_title: Label = $SafeArea/RootLayout/ContentScroll/Content/SelectedDatePanel/SelectedDateContent/SelectedDateTitle
@onready var selected_date_status: Label = $SafeArea/RootLayout/ContentScroll/Content/SelectedDatePanel/SelectedDateContent/SelectedDateStatus
@onready var fixture_cards: VBoxContainer = $SafeArea/RootLayout/ContentScroll/Content/SelectedDatePanel/SelectedDateContent/FixtureCards
@onready var empty_date: Label = $SafeArea/RootLayout/ContentScroll/Content/SelectedDatePanel/SelectedDateContent/EmptyDate
@onready var info_popup: Control = $InfoPopup
@onready var simulation_status: Label = $SafeArea/RootLayout/SimulationPanel/SimulationStatus
@onready var simulation_progress: ProgressBar = $SafeArea/RootLayout/SimulationPanel/SimulationProgress
@onready var simulate_button: Button = $SafeArea/RootLayout/SimulationPanel/SimulateButton

var _profile: Dictionary = {}
var _team: Dictionary = {}
var _club_id := ""
var _competition_id := "K1"
var _fixtures: Array[Dictionary] = []
var _fixtures_by_date: Dictionary = {}
var _selected_date := ""
var _displayed_year := SEASON
var _displayed_month := 1
var _runtime: Object
var _runner_configured := false
var _runtime_configuration_error := "native_runtime_not_configured"
var _simulation_busy := false
var _simulation_popup: CanvasLayer
var _simulation_popup_progress: ProgressBar
var _simulation_popup_count: Label
var _simulation_popup_fixture: Label
var _simulation_popup_status: Label


func _create_simulation_popup() -> void:
	if is_instance_valid(_simulation_popup):
		return
	_simulation_popup = CanvasLayer.new()
	_simulation_popup.layer = 100
	add_child(_simulation_popup)
	var overlay := ColorRect.new()
	overlay.color = Color(0.015, 0.025, 0.045, 0.78)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_simulation_popup.add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_simulation_popup.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 270)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	center.add_child(panel)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 16)
	panel.add_child(layout)
	var title := Label.new()
	title.text = "일정 경기 시뮬레이션"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	layout.add_child(title)
	_simulation_popup_count = Label.new()
	_simulation_popup_count.text = "경기 준비 중"
	_simulation_popup_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_simulation_popup_count)
	_simulation_popup_progress = ProgressBar.new()
	_simulation_popup_progress.custom_minimum_size = Vector2(0, 22)
	_simulation_popup_progress.max_value = 1
	_simulation_popup_progress.value = 0
	_simulation_popup_progress.show_percentage = true
	layout.add_child(_simulation_popup_progress)
	_simulation_popup_fixture = Label.new()
	_simulation_popup_fixture.text = "경기 목록 확인 중"
	_simulation_popup_fixture.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_simulation_popup_fixture.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_simulation_popup_fixture)
	_simulation_popup_status = Label.new()
	_simulation_popup_status.text = "시뮬레이션을 준비하고 있습니다."
	_simulation_popup_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_simulation_popup_status)


func _show_simulation_popup() -> void:
	_create_simulation_popup()
	_simulation_popup.visible = true
	_simulation_popup_count.text = "경기 준비 중"
	_simulation_popup_progress.max_value = 1
	_simulation_popup_progress.value = 0
	_simulation_popup_fixture.text = "선택 날짜의 K1/K2 전체 경기"
	_simulation_popup_status.text = "시뮬레이션을 준비하고 있습니다."


func _hide_simulation_popup() -> void:
	if is_instance_valid(_simulation_popup):
		_simulation_popup.visible = false

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[ScheduleUI] No career profile; returning to start screen.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_club_id = str(_profile.get("club_id", ""))
	_team = TestDatabase.get_team(_club_id)
	if _team.is_empty():
		push_error("[ScheduleUI] Career club missing from canonical DB: " + _club_id)
		subtitle.text = "커리어 구단 데이터를 찾을 수 없습니다."
		return
	_competition_id = str(_team.get("league", "K1")).to_upper()
	$SafeArea/RootLayout/Header/CareerHomeButton.pressed.connect(_go_back_to_career)
	$SettingsButton.pressed.connect(_show_settings)
	simulate_button.pressed.connect(_on_simulate_pressed)
	previous_button.pressed.connect(_change_month.bind(-1))
	next_button.pressed.connect(_change_month.bind(1))
	_load_fixtures()
	_set_initial_date()
	_configure_simulation_runtime()
	_render_calendar()
	_render_selected_date()
	_update_simulation_controls()
	subtitle.text = "%d 시즌 · K1/K2 전체 경기 · 임시 편성" % SEASON
	fixture_summary.text = "등록 경기 %d개 · K1/K2 전체 일정 · 공식 확정 일정 아님" % _fixtures.size()
	_update_simulation_controls()
	print("[ScheduleUI] SCHEDULE_CALENDAR_READY season=", SEASON,
		" competition=", _competition_id, " fixtures=", _fixtures.size(),
		" dates=", _fixtures_by_date.size(), " date_simulation=true simulation_started=false")

func _go_back_to_career() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

func _show_settings() -> void:
	info_popup.call("show_popup", "설정", "게임 설정은 공통 설정 화면에서 제공합니다.", "확인", "", false, false)


func _configure_simulation_runtime() -> void:
	_runner_configured = false
	_runtime_configuration_error = "native_runtime_not_configured"
	if not ClassDB.class_exists("OpenFootballRuntime"):
		var load_status := GDExtensionManager.load_extension("res://fc_sim_native.gdextension")
		print("[ScheduleUI] NATIVE_EXTENSION_LOAD status=", load_status)
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_runtime_configuration_error = "OpenFootballRuntime_class_not_registered"
		simulation_status.text = "네이티브 경기 엔진을 불러오지 못했습니다. Release DLL을 다시 빌드해 주세요."
		push_error("[ScheduleUI] " + _runtime_configuration_error)
		return
	_runtime = ClassDB.instantiate("OpenFootballRuntime")
	if _runtime == null:
		_runtime_configuration_error = "OpenFootballRuntime_instantiation_failed"
		simulation_status.text = "경기 엔진 객체 생성에 실패했습니다."
		push_error("[ScheduleUI] " + _runtime_configuration_error)
		return
	if not FixtureMatchRunner.configure(_runtime):
		_runtime_configuration_error = "FixtureMatchRunner_configure_failed_check_native_api_methods"
		_runtime = null
		simulation_status.text = "경기 엔진 API 연결에 실패했습니다. 네이티브 DLL 빌드와 검증을 확인해 주세요."
		push_error("[ScheduleUI] " + _runtime_configuration_error)
		return
	_runner_configured = true
	_runtime_configuration_error = ""
	simulation_status.text = "선택한 날짜의 K1/K2 전체 경기를 시뮬레이션합니다. 우리 구단 경기도 포함됩니다."
	print("[ScheduleUI] NATIVE_RUNTIME_CONFIGURED schedule_api=true")


func _is_selected_date_simulation_complete() -> bool:
	var rows: Array = _fixtures_by_date.get(_selected_date, [])
	if rows.is_empty():
		return false
	for fixture in rows:
		if str(fixture.get("status", "scheduled")) != "completed":
			return false
	return true


func _update_simulation_controls() -> void:
	if _simulation_busy:
		simulate_button.disabled = true
		return
	var current_date := GameState.get_current_date()
	var is_past := _selected_date < current_date
	var is_future := _selected_date > current_date
	var is_complete := _is_selected_date_simulation_complete()
	simulate_button.disabled = is_future or is_complete or not _runner_configured
	if is_future:
		simulation_status.text = "미래 날짜는 현재 날짜가 될 때까지 진행한 후 시뮬레이션할 수 있습니다. 현재 날짜: " + current_date
	elif is_complete:
		simulation_status.text = "선택 날짜의 모든 경기가 완료되었습니다."
	elif is_past:
		simulation_status.text = "지난 날짜의 미완료 경기를 시뮬레이션합니다. 커리어 날짜는 변경되지 않습니다."
	elif _runner_configured:
		simulation_status.text = "현재 날짜의 미완료 K1/K2 경기 전체를 진행합니다. 우리 구단 경기도 포함됩니다."
	else:
		simulation_status.text = "경기 엔진 연결 필요: " + _runtime_configuration_error


func _on_simulation_progress(completed: float, total: int, fixture_label: String) -> void:
	simulation_progress.max_value = maxi(1, total)
	simulation_progress.value = clampf(completed, 0.0, float(total))
	var safe_total := maxi(1, total)
	var current_label := fixture_label if not fixture_label.is_empty() else "경기 준비 중"
	simulation_status.text = "경기 진행률 %.1f / %d\\n%s" % [
		completed, total, current_label]
	if is_instance_valid(_simulation_popup):
		_simulation_popup_count.text = "전체 경기 %.1f / %d" % [completed, total]
		_simulation_popup_progress.max_value = safe_total
		_simulation_popup_progress.value = clampf(completed, 0.0, float(total))
		_simulation_popup_fixture.text = current_label
		_simulation_popup_status.text = "경기 계산 중" if completed < total else "모든 경기 완료"


func _on_simulate_pressed() -> void:
	if _simulation_busy:
		return
	if _runtime == null or not is_instance_valid(_runtime) or not FixtureMatchRunner.configure(_runtime):
		_runner_configured = false
		_runtime_configuration_error = "FixtureMatchRunner_runtime_rebind_failed_check_native_api_and_release_dll"
		_runtime = null
		simulation_status.text = "경기 엔진 연결이 끊겼습니다. 네이티브 DLL 빌드와 API 검증을 확인해 주세요."
		push_error("[ScheduleUI] SIMULATION_BLOCKED " + _runtime_configuration_error)
		_update_simulation_controls()
		return
	_runner_configured = true
	_runtime_configuration_error = ""
	if _selected_date > GameState.get_current_date():
		_update_simulation_controls()
		return
	if _is_selected_date_simulation_complete():
		_update_simulation_controls()
		return
	_simulation_busy = true
	simulate_button.disabled = true
	simulation_progress.value = 0
	simulation_status.text = "선택 날짜의 K1/K2 전체 경기를 준비하고 있습니다."
	_show_simulation_popup()
	# Render the popup before starting the frame-sliced native match session.
	await get_tree().process_frame
	var is_historical_date := _selected_date < GameState.get_current_date()
	print("[ScheduleUI] DATE_SIMULATION_REQUEST date=", _selected_date,
		" current_date=", GameState.get_current_date(),
		" historical=", is_historical_date, " allow_past_date=true")
	var result: Dictionary = await FixtureMatchRunner.simulate_until_date(
		_selected_date, Callable(self, "_on_simulation_progress"), "", 0, true)
	_simulation_busy = false
	if bool(result.get("success", false)):
		if not _commit_selected_date_to_career_clock():
			result["success"] = false
			result["error"] = "selected_date_career_clock_commit_failed"
		_load_fixtures()
		_render_calendar()
		_render_selected_date()
		simulation_status.text = "당일 경기 완료 · %d경기 진행 · %d경기 기존 완료 · %.1f초" % [
			int(result.get("processed", 0)), int(result.get("skipped", 0)),
			float(result.get("elapsed_ms", 0)) / 1000.0]
		simulation_progress.max_value = maxi(1, int(result.get("total", 0)))
		simulation_progress.value = int(result.get("total", 0))
		print("[ScheduleUI] DATE_SIMULATION_UI_COMPLETE ", result)
	else:
		simulation_status.text = "진행 실패: " + str(result.get("error", "원인을 확인할 수 없습니다."))
		push_error("[ScheduleUI] DATE_SIMULATION_UI_FAILED " + str(result))
	_update_simulation_controls()
	if bool(result.get("success", false)):
		if is_instance_valid(_simulation_popup):
			_simulation_popup_count.text = "전체 경기 %d / %d" % [
				int(result.get("total", 0)), int(result.get("total", 0))]
			_simulation_popup_progress.max_value = maxi(1, int(result.get("total", 0)))
			_simulation_popup_progress.value = int(result.get("total", 0))
			_simulation_popup_fixture.text = "선택 날짜의 시뮬레이션이 완료되었습니다."
			_simulation_popup_status.text = "결과 저장 및 일정 갱신 완료"
			await get_tree().create_timer(1.2).timeout
	_hide_simulation_popup()
	if bool(result.get("success", false)):
		simulation_status.text = "완료 · %d경기 진행 · %d경기 기존 완료 · %.1f초" % [
			int(result.get("processed", 0)), int(result.get("skipped", 0)),
			float(result.get("elapsed_ms", 0)) / 1000.0]
	else:
		simulation_status.text = "진행 실패: " + str(result.get("error", "원인을 확인할 수 없습니다."))


func _commit_selected_date_to_career_clock() -> bool:
	var current_date := GameState.get_current_date()
	if _selected_date < current_date:
		# Historical catch-up simulation must never rewind or otherwise alter the
		# active career calendar. Fixture results and player state are committed
		# by the match runner independently of the calendar cursor.
		print("[ScheduleUI] HISTORICAL_DATE_SIMULATION_COMMITTED date=", _selected_date,
			" current_date_unchanged=", current_date)
		return true
	if _selected_date > current_date:
		push_error("[ScheduleUI] DATE_SIMULATION_FUTURE_DATE_BLOCKED selected=" + _selected_date + " current=" + current_date)
		return false

	# A career day cannot advance while the user's own fixture is still waiting
	# to be played. Other K1/K2 fixtures for this date have already been committed.
	for fixture in SeasonSchedule.get_fixtures(SEASON):
		if str(fixture.get("date", "")) != _selected_date or not _is_user_fixture(fixture):
			continue
		var fixture_id := str(fixture.get("fixture_id", ""))
		var record := PlayerCareerStats.get_match_record(fixture_id)
		if str(fixture.get("status", "scheduled")) != "completed" or record.is_empty():
			print("[ScheduleUI] CAREER_DATE_HELD_FOR_USER_FIXTURE date=", _selected_date,
				" fixture_id=", fixture_id)
			return true

	if not GameState.set_progressed_through_date(_selected_date):
		push_error("[ScheduleUI] DATE_SIMULATION_CURSOR_SAVE_FAILED date=" + _selected_date
			+ " error=" + str(GameState.load_error))
		return false
	var selected_unix := Time.get_unix_time_from_datetime_string(_selected_date + "T00:00:00")
	var next_datetime := Time.get_datetime_string_from_unix_time(selected_unix + 86400, false)
	var next_date := next_datetime.substr(0, 10)
	if not GameState.set_current_date(next_date):
		push_error("[ScheduleUI] DATE_SIMULATION_NEXT_DATE_SAVE_FAILED date=" + next_date
			+ " error=" + str(GameState.load_error))
		return false
	print("[ScheduleUI] CAREER_DATE_ADVANCED_BY_SCHEDULE previous_date=", _selected_date,
		" current_date=", next_date, " progressed_through=", GameState.get_progressed_through_date())
	return true


func _load_fixtures() -> void:
	_fixtures.clear()
	_fixtures_by_date.clear()
	if not SeasonSchedule.loaded:
		return
	for fixture in SeasonSchedule.get_fixtures(SEASON):
		var match_date := str(fixture.get("date", ""))
		if match_date.length() != 10:
			continue
		_fixtures.append(fixture)
		var rows: Array = _fixtures_by_date.get(match_date, [])
		rows.append(fixture)
		_fixtures_by_date[match_date] = rows

func _set_initial_date() -> void:
	var career_date := GameState.get_current_date()
	if career_date.begins_with("%04d-" % SEASON):
		_selected_date = career_date
	elif not _fixtures_by_date.is_empty():
		var dates: Array = _fixtures_by_date.keys()
		dates.sort()
		_selected_date = str(dates[0])
	else:
		_selected_date = "%04d-01-01" % SEASON
	var parts := _selected_date.split("-")
	_displayed_year = int(parts[0])
	_displayed_month = int(parts[1])

func _render_calendar() -> void:
	month_title.text = "%d년 %d월" % [_displayed_year, _displayed_month]
	previous_button.disabled = _displayed_year <= SEASON and _displayed_month <= 1
	next_button.disabled = _displayed_year >= SEASON and _displayed_month >= 12
	for child in calendar_grid.get_children():
		calendar_grid.remove_child(child)
		child.queue_free()

	var first_date := "%04d-%02d-01" % [_displayed_year, _displayed_month]
	var first_unix := Time.get_unix_time_from_datetime_string(first_date + "T00:00:00")
	var weekday_offset := int(Time.get_datetime_dict_from_unix_time(first_unix).get("weekday", 0))
	var next_year := _displayed_year
	var next_month := _displayed_month + 1
	if next_month > 12:
		next_month = 1
		next_year += 1
	var next_date := "%04d-%02d-01" % [next_year, next_month]
	var next_unix := Time.get_unix_time_from_datetime_string(next_date + "T00:00:00")
	var days_in_month := int(Time.get_datetime_dict_from_unix_time(next_unix - 86400).get("day", 30))
	var today := GameState.get_current_date()

	for _blank in range(weekday_offset):
		var spacer := DAY_SCENE.instantiate() as Button
		spacer.text = ""
		spacer.disabled = true
		spacer.modulate.a = 0.0
		calendar_grid.add_child(spacer)

	for day in range(1, days_in_month + 1):
		var date := "%04d-%02d-%02d" % [_displayed_year, _displayed_month, day]
		var day_fixtures: Array = _fixtures_by_date.get(date, [])
		var our_match := false
		var completed_count := 0
		for fixture in day_fixtures:
			if _is_user_fixture(fixture):
				our_match = true
			if str(fixture.get("status", "")) == "completed":
				completed_count += 1
		var button := DAY_SCENE.instantiate() as Button
		var day_text := str(day)
		if date == today:
			day_text += "\n오늘"
		if not day_fixtures.is_empty():
			day_text += "\n%d경기" % day_fixtures.size()
			if our_match:
				day_text += "\n● 우리팀"
			elif completed_count > 0:
				day_text += "\n완료 %d" % completed_count
		button.text = day_text
		button.add_theme_color_override("font_color", Color("#f2cb7b") if our_match else Color("#e7edf2"))
		button.button_pressed = date == _selected_date
		button.pressed.connect(_on_day_selected.bind(date))
		calendar_grid.add_child(button)

func _on_day_selected(date: String) -> void:
	_selected_date = date
	_render_calendar()
	_render_selected_date()
	_update_simulation_controls()

func _render_selected_date() -> void:
	for child in fixture_cards.get_children():
		fixture_cards.remove_child(child)
		child.queue_free()
	var unix_time := Time.get_unix_time_from_datetime_string(_selected_date + "T00:00:00")
	var date_info := Time.get_datetime_dict_from_unix_time(unix_time)
	selected_date_title.text = "%04d년 %02d월 %02d일 (%s)" % [
		int(date_info.year), int(date_info.month), int(date_info.day), WEEKDAYS[int(date_info.weekday)]
	]
	var current_date := GameState.get_current_date()
	selected_date_status.text = "현재 진행 날짜" if _selected_date == current_date else ("이미 지난 날짜" if _selected_date < current_date else "예정 날짜")
	var rows: Array = _fixtures_by_date.get(_selected_date, [])
	empty_date.visible = rows.is_empty()
	for fixture in rows:
		_add_fixture_card(fixture)

func _add_fixture_card(fixture: Dictionary) -> void:
	var card := FIXTURE_CARD_SCENE.instantiate() as Control
	var meta := card.get_node("Content/Meta") as Label
	var teams := card.get_node("Content/Teams") as Label
	var result := card.get_node("Content/Result") as Label
	var prepare := card.get_node("Content/PrepareButton") as Button
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	var home := TestDatabase.get_team(home_id)
	var away := TestDatabase.get_team(away_id)
	var fixture_id := str(fixture.get("fixture_id", ""))
	var record := PlayerCareerStats.get_match_record(fixture_id) if PlayerCareerStats.loaded else {}
	meta.text = "%s · %d라운드%s%s" % [
		str(fixture.get("competition_id", "")), int(fixture.get("round_number", 0)),
		" · 우리 구단 경기" if _is_user_fixture(fixture) else "",
		" · 임시 편성" if str(fixture.get("date_status", "")) == "provisional" else ""
	]
	teams.text = "%s vs %s" % [str(home.get("name", home_id)), str(away.get("name", away_id))]
	if not record.is_empty():
		result.text = "경기 완료 · %d - %d" % [int(record.get("home_score", 0)), int(record.get("away_score", 0))]
	elif str(fixture.get("status", "")) == "completed":
		result.text = "완료 처리됨 · 경기 기록 확인 필요"
	else:
		result.text = "경기 예정"
	if _is_user_fixture(fixture) and str(fixture.get("status", "scheduled")) == "scheduled" and record.is_empty():
		prepare.visible = true
		var fixture_date := str(fixture.get("date", ""))
		var is_match_day := fixture_date == GameState.get_current_date()
		prepare.disabled = not is_match_day
		prepare.text = "경기 준비" if is_match_day else "경기일에 준비 가능"
		prepare.pressed.connect(_open_match_preparation.bind(fixture_id))
		if not is_match_day:
			prepare.tooltip_text = "현재 커리어 날짜 %s · 경기 날짜 %s" % [
				GameState.get_current_date(), fixture_date]
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fixture_cards.add_child(card)

func _open_match_preparation(fixture_id: String) -> void:
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	var fixture_date := str(fixture.get("date", ""))
	var current_date := GameState.get_current_date()
	if fixture.is_empty() or fixture_date != current_date:
		push_warning("[ScheduleUI] MATCH_PREPARATION_BLOCKED fixture_id=%s fixture_date=%s current_date=%s" % [
			fixture_id, fixture_date, current_date])
		return
	if not SeasonSchedule.set_selected_fixture_id(fixture_id):
		push_error("[ScheduleUI] MATCH_PREPARATION_SELECTION_SAVE_FAILED fixture_id=" + fixture_id)
		return
	print("[ScheduleUI] MATCH_PREPARATION_OPEN fixture_id=", fixture_id,
		" date=", fixture_date)
	get_tree().change_scene_to_file("res://scenes/match_preparation.tscn")

func _is_user_fixture(fixture: Dictionary) -> bool:
	return str(fixture.get("home_club_id", "")) == _club_id or str(fixture.get("away_club_id", "")) == _club_id

func _change_month(offset: int) -> void:
	_displayed_month += offset
	if _displayed_month < 1:
		_displayed_month = 12
		_displayed_year -= 1
	elif _displayed_month > 12:
		_displayed_month = 1
		_displayed_year += 1
	_render_calendar()
	_render_selected_date()
	_update_simulation_controls()
