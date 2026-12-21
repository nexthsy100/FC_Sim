extends Control
## Portrait calendar for the authoritative FC_Sim season fixture registry.
## Only imported fixture dates are displayed; no dates or opponents are fabricated.

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const SEASON := 2027
const WEEKDAYS := ["일", "월", "화", "수", "목", "금", "토"]

var _profile: Dictionary = {}
var _team: Dictionary = {}
var _club_id := ""
var _competition_id := "K1"
var _fixtures: Array[Dictionary] = []
var _fixtures_by_date: Dictionary = {}
var _selected_date := ""
var _displayed_year := SEASON
var _displayed_month := 1
var _month_title: Label
var _calendar_grid: GridContainer
var _detail_box: VBoxContainer
var _previous_button: Button
var _next_button: Button


func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[ScheduleUI] No career profile; returning to start screen.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_club_id = str(_profile.get("club_id", ""))
	_team = TestDatabase.get_team(_club_id)
	_competition_id = str(_team.get("league", "K1")).to_upper()
	_load_fixtures()
	_set_initial_date()
	_build_screen()
	VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_career"), true)
	_render_calendar()
	_render_selected_date()
	print("[ScheduleUI] SCHEDULE_CALENDAR_READY season=", SEASON,
		" competition=", _competition_id, " fixtures=", _fixtures.size(),
		" dates=", _fixtures_by_date.size())


func _go_back_to_career() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

func _load_fixtures() -> void:
	_fixtures.clear()
	_fixtures_by_date.clear()
	if not SeasonSchedule.loaded:
		return
	var registered_fixtures := SeasonSchedule.get_fixtures(SEASON, _competition_id)
	for fixture in registered_fixtures:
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


func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 78)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var title := Label.new()
	title.text = "경기 일정"
	title.add_theme_font_size_override("font_size", 27)
	heading.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "%d 시즌  ·  %s 전체 경기  ·  임시 편성" % [SEASON, _competition_id]
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color("#a9bdce"))
	heading.add_child(subtitle)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)

	var calendar_panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(calendar_panel)
	content.add_child(calendar_panel)
	var calendar_body := VBoxContainer.new()
	calendar_body.add_theme_constant_override("separation", 7)
	calendar_panel.add_child(calendar_body)

	var month_navigation := HBoxContainer.new()
	calendar_body.add_child(month_navigation)
	_previous_button = _make_button("◀", false, Vector2(48, 44))
	_previous_button.pressed.connect(_change_month.bind(-1))
	month_navigation.add_child(_previous_button)
	_month_title = Label.new()
	_month_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_month_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_month_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_month_title.add_theme_font_size_override("font_size", 21)
	month_navigation.add_child(_month_title)
	_next_button = _make_button("▶", false, Vector2(48, 44))
	_next_button.pressed.connect(_change_month.bind(1))
	month_navigation.add_child(_next_button)

	var weekdays := GridContainer.new()
	weekdays.columns = 7
	weekdays.add_theme_constant_override("h_separation", 2)
	calendar_body.add_child(weekdays)
	for index in range(WEEKDAYS.size()):
		var weekday := Label.new()
		weekday.text = WEEKDAYS[index]
		weekday.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		weekday.custom_minimum_size = Vector2(0, 26)
		weekday.add_theme_font_size_override("font_size", 13)
		if index == 0:
			weekday.add_theme_color_override("font_color", Color("#e78c8c"))
		elif index == 6:
			weekday.add_theme_color_override("font_color", Color("#8ebce8"))
		weekdays.add_child(weekday)

	_calendar_grid = GridContainer.new()
	_calendar_grid.columns = 7
	_calendar_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_calendar_grid.add_theme_constant_override("h_separation", 2)
	_calendar_grid.add_theme_constant_override("v_separation", 3)
	calendar_body.add_child(_calendar_grid)

	var legend := Label.new()
	legend.text = "● 우리 구단 경기     경기 수는 해당 날짜의 리그 전체 경기 기준"
	legend.add_theme_font_size_override("font_size", 11)
	legend.add_theme_color_override("font_color", Color("#d7b66b"))
	content.add_child(legend)

	var detail_panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(detail_panel)
	content.add_child(detail_panel)
	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", 7)
	detail_panel.add_child(_detail_box)

	if _fixtures_by_date.is_empty():
		var notice := Label.new()
		notice.text = "등록된 %s 시즌 일정이 없습니다.\n공식 경기 날짜가 포함된 일정 데이터가 등록되면 달력에 자동 표시됩니다.\n현재는 임의의 경기 날짜를 생성하지 않습니다." % _competition_id
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		notice.add_theme_color_override("font_color", Color("#e5c98b"))
		content.add_child(notice)


func _render_calendar() -> void:
	_month_title.text = "%d년 %d월" % [_displayed_year, _displayed_month]
	_previous_button.disabled = _displayed_year <= SEASON and _displayed_month <= 1
	_next_button.disabled = _displayed_year >= SEASON and _displayed_month >= 12
	for child in _calendar_grid.get_children():
		_calendar_grid.remove_child(child)
		child.queue_free()

	var today := GameState.get_current_date()
	var first_date := "%04d-%02d-01" % [_displayed_year, _displayed_month]
	var first_unix := Time.get_unix_time_from_datetime_string(first_date + "T00:00:00")
	var first_info := Time.get_datetime_dict_from_unix_time(first_unix)
	var weekday_offset := int(first_info.get("weekday", 0))
	var next_year := _displayed_year
	var next_month := _displayed_month + 1
	if next_month > 12:
		next_month = 1
		next_year += 1
	var next_unix := Time.get_unix_time_from_datetime_string(
		"%04d-%02d-01T00:00:00" % [next_year, next_month]
	)
	var days_in_month := int(Time.get_datetime_dict_from_unix_time(next_unix - 86400).get("day", 30))

	for _blank in range(weekday_offset):
		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(0, 70)
		_calendar_grid.add_child(spacer)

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
		var button := Button.new()
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 70)
		button.add_theme_font_size_override("font_size", 11)
		var day_text := str(day)
		var is_today := date == today
		if is_today:
			day_text += "\n오늘"
		if not day_fixtures.is_empty():
			day_text += "\n%d경기" % day_fixtures.size()
			if our_match:
				day_text += "\n● 우리팀"
			elif completed_count > 0:
				day_text += "\n완료 %d" % completed_count
		button.text = day_text
		button.add_theme_color_override("font_color",
			Color("#f2cb7b") if our_match else Color("#e7edf2"))
		var selected := date == _selected_date
		button.add_theme_stylebox_override("normal", _day_style(
			Color("#285c78") if selected else (Color("#31543f") if is_today else (Color("#263f4b") if our_match else Color("#172d38")))
		))
		button.add_theme_stylebox_override("hover", _day_style(Color("#376d88")))
		button.add_theme_stylebox_override("pressed", _day_style(Color("#397b96")))
		button.pressed.connect(_on_day_selected.bind(date))
		_calendar_grid.add_child(button)


func _day_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = 5
	style.corner_radius_top_right = 5
	style.corner_radius_bottom_left = 5
	style.corner_radius_bottom_right = 5
	style.content_margin_left = 1
	style.content_margin_right = 1
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	return style


func _on_day_selected(date: String) -> void:
	_selected_date = date
	_render_calendar()
	_render_selected_date()


func _render_selected_date() -> void:
	for child in _detail_box.get_children():
		_detail_box.remove_child(child)
		child.queue_free()
	var date_unix := Time.get_unix_time_from_datetime_string(_selected_date + "T00:00:00")
	var date_info := Time.get_datetime_dict_from_unix_time(date_unix)
	var heading := Label.new()
	heading.text = "%04d년 %02d월 %02d일 (%s)" % [
		int(date_info.get("year", SEASON)), int(date_info.get("month", 1)),
		int(date_info.get("day", 1)), WEEKDAYS[int(date_info.get("weekday", 0))]
	]
	heading.add_theme_font_size_override("font_size", 18)
	_detail_box.add_child(heading)
	var current_date := GameState.get_current_date()
	var date_status := Label.new()
	if _selected_date == current_date:
		date_status.text = "현재 진행 날짜"
	elif _selected_date < current_date:
		date_status.text = "이미 지난 날짜"
	else:
		date_status.text = "예정 날짜"
	date_status.add_theme_color_override("font_color", Color("#8fcca9") if _selected_date == current_date else Color("#a9bdce"))
	_detail_box.add_child(date_status)

	var rows: Array = _fixtures_by_date.get(_selected_date, [])
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "이 날짜에 등록된 경기 일정이 없습니다."
		empty.add_theme_color_override("font_color", Color("#a9bdce"))
		_detail_box.add_child(empty)
		return

	for fixture in rows:
		_add_fixture_detail(fixture)


func _add_fixture_detail(fixture: Dictionary) -> void:
	var home_id := str(fixture.get("home_club_id", ""))
	var away_id := str(fixture.get("away_club_id", ""))
	var home := TestDatabase.get_team(home_id)
	var away := TestDatabase.get_team(away_id)
	var fixture_id := str(fixture.get("fixture_id", ""))
	var record := PlayerCareerStats.get_match_record(fixture_id) if PlayerCareerStats.loaded else {}

	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#203d49") if _is_user_fixture(fixture) else Color("#172d38")
	style.set_corner_radius_all(5)
	card.add_theme_stylebox_override("panel", style)
	_detail_box.add_child(card)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 3)
	card.add_child(body)
	var meta := Label.new()
	meta.text = "%s  ·  %d라운드%s%s" % [
		str(fixture.get("competition_id", _competition_id)),
		int(fixture.get("round_number", 0)),
		"  ·  우리 구단 경기" if _is_user_fixture(fixture) else "",
		"  ·  임시 편성" if str(fixture.get("date_status", "")) == "provisional" else ""
	]
	meta.add_theme_font_size_override("font_size", 12)
	meta.add_theme_color_override("font_color", Color("#e6c47b") if _is_user_fixture(fixture) else Color("#a9bdce"))
	body.add_child(meta)

	var teams := Label.new()
	teams.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	teams.text = "%s  vs  %s" % [
		str(home.get("name", home_id)), str(away.get("name", away_id))
	]
	teams.add_theme_font_size_override("font_size", 16)
	body.add_child(teams)

	var result := Label.new()
	if not record.is_empty():
		result.text = "경기 완료  ·  %d - %d" % [
			int(record.get("home_score", 0)), int(record.get("away_score", 0))
		]
	elif str(fixture.get("status", "")) == "completed":
		result.text = "완료 처리됨  ·  경기 기록 확인 필요"
	else:
		result.text = "경기 예정"
	result.add_theme_font_size_override("font_size", 12)
	result.add_theme_color_override("font_color", Color("#9ed5ae") if not record.is_empty() else Color("#a9bdce"))
	body.add_child(result)

	if _is_user_fixture(fixture) and str(fixture.get("status", "scheduled")) == "scheduled":
		var prepare := _make_button("경기 준비  →", true, Vector2(0, 46))
		prepare.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		prepare.pressed.connect(_open_match_preparation.bind(fixture_id))
		body.add_child(prepare)


func _open_match_preparation(fixture_id: String) -> void:
	SeasonSchedule.selected_fixture_id = fixture_id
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


func _make_button(label_text: String, primary: bool, minimum_size: Vector2) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = minimum_size
	button.add_theme_font_size_override("font_size", 16)
	VISUAL_THEME.style_career_button(button, primary)
	return button
