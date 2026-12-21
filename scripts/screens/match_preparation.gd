extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

var _fixture: Dictionary = {}
var _fixture_id := ""
var _runtime: Object
var _start_button: Button
var _status_label: Label


func _ready() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	_fixture_id = SeasonSchedule.selected_fixture_id
	_fixture = SeasonSchedule.get_fixture(_fixture_id)
	if _fixture.is_empty():
		_show_error("선택한 경기 일정을 찾을 수 없습니다.")
		return
	if not CareerProfile.has_profile():
		_show_error("커리어 프로필이 없습니다.")
		return
	var profile := CareerProfile.get_profile()
	var club_id := str(profile.get("club_id", ""))
	if club_id != str(_fixture.get("home_club_id", "")) and club_id != str(_fixture.get("away_club_id", "")):
		_show_error("현재 커리어 구단의 경기가 아닙니다.")
		return
	_build_screen()
	_configure_runtime()


func _build_screen() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var back := _make_button("‹", false, Vector2(48, 48))
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/schedule.tscn")
	)
	header.add_child(back)
	var title := Label.new()
	title.text = "경기 준비"
	title.add_theme_font_size_override("font_size", 28)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var fixture_card := PanelContainer.new()
	VISUAL_THEME.apply_panel(fixture_card)
	root.add_child(fixture_card)
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 10)
	fixture_card.add_child(details)

	var competition := Label.new()
	competition.text = "%s  ·  2027 시즌  ·  %d라운드" % [
		str(_fixture.get("competition_id", "")),
		int(_fixture.get("round_number", 0))
	]
	competition.add_theme_color_override("font_color", Color("#e6c47b"))
	details.add_child(competition)

	var date := Label.new()
	date.text = str(_fixture.get("date", "날짜 미정"))
	date.add_theme_font_size_override("font_size", 19)
	details.add_child(date)

	var home_id := str(_fixture.get("home_club_id", ""))
	var away_id := str(_fixture.get("away_club_id", ""))
	var home := TestDatabase.get_team(home_id)
	var away := TestDatabase.get_team(away_id)
	var matchup := Label.new()
	matchup.text = "%s\nvs\n%s" % [
		str(home.get("name", home_id)),
		str(away.get("name", away_id))
	]
	matchup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	matchup.add_theme_font_size_override("font_size", 25)
	matchup.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(matchup)

	var date_status := Label.new()
	if str(_fixture.get("date_status", "")) == "provisional":
		date_status.text = "임시 편성 날짜 · 공식 경기 일정 발표 전"
		date_status.add_theme_color_override("font_color", Color("#e6c47b"))
	else:
		date_status.text = "경기 일정"
	date_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details.add_child(date_status)

	var prep_note := Label.new()
	prep_note.text = "경기 시작 시 선택한 경기를 먼저 진행하고, 같은 리그·같은 라운드의 나머지 경기도 Open Football로 자동 시뮬레이션합니다.\n완료된 경기 결과는 일정과 순위표에 반영되며, 이미 완료된 경기는 중복 실행하지 않습니다."
	prep_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prep_note.add_theme_color_override("font_color", Color("#b8c8d4"))
	root.add_child(prep_note)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(spacer)

	_status_label = Label.new()
	_status_label.text = "경기 엔진 연결 확인 중..."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status_label)

	_start_button = _make_button("경기 시작", true, Vector2(0, 62))
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.disabled = true
	_start_button.pressed.connect(_on_start_pressed)
	root.add_child(_start_button)


func _configure_runtime() -> void:
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_status_label.text = "네이티브 경기 엔진을 찾을 수 없습니다."
		return
	_runtime = ClassDB.instantiate("OpenFootballRuntime")
	if _runtime == null:
		_status_label.text = "네이티브 경기 엔진 생성에 실패했습니다."
		return
	if not FixtureMatchRunner.configure(_runtime):
		_status_label.text = "경기 실행 시스템 연결에 실패했습니다."
		return
	_status_label.text = "경기 준비 완료 · 선택한 날짜의 리그 경기를 함께 처리합니다."
	_start_button.disabled = false


func _on_start_pressed() -> void:
	if _start_button.disabled or _fixture_id.is_empty():
		return
	_start_button.disabled = true
	_start_button.text = "당일 경기 진행 중..."
	_status_label.text = "선택한 경기와 같은 리그·라운드의 모든 미완료 경기를 진행하고 있습니다."
	await get_tree().process_frame
	var result: Dictionary = FixtureMatchRunner.play_matchday(_fixture_id)
	if not bool(result.get("success", false)):
		_status_label.text = "일부 경기 처리에 실패했습니다.\n완료 %d / 전체 %d · 실패 경기: %s\nLog를 확인한 뒤 다시 시도하세요." % [
			int(result.get("processed", 0)) + int(result.get("skipped", 0)),
			int(result.get("total", 0)),
			str(result.get("failed_fixture_id", "확인 불가"))
		]
		_start_button.text = "남은 경기 재시도"
		_start_button.disabled = false
		return

	var record := PlayerCareerStats.get_match_record(_fixture_id)
	_status_label.text = "경기일 처리 완료 · 내 경기 %d - %d\n해당 라운드 경기 %d개 · 신규 시뮬레이션 %d개 · 기존 완료 %d개\n일정·선수 기록 저장 완료. 순위표는 저장된 전체 결과에서 자동 갱신됩니다." % [
		int(record.get("home_score", 0)), int(record.get("away_score", 0)),
		int(result.get("total", 0)), int(result.get("processed", 0)),
		int(result.get("skipped", 0))
	]
	_start_button.text = "경기일 완료"
	_start_button.disabled = true


func _show_error(message: String) -> void:
	var label := Label.new()
	label.text = message
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)
	push_error("[MatchPreparation] " + message)


func _make_button(label_text: String, primary: bool, minimum_size: Vector2) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = minimum_size
	button.add_theme_font_size_override("font_size", 17)
	VISUAL_THEME.style_career_button(button, primary)
	return button
