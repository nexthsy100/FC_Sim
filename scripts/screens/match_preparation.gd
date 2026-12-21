extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

var _fixture: Dictionary = {}
var _fixture_id := ""
var _start_button: Button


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

	var player_preview := Label.new()
	player_preview.text = "내 선수  ·  %s  ·  %s\n경기장 배치 미리보기는 경기 시작 화면에서 확인합니다." % [str(CareerProfile.get_profile().get("name", "선수")), _position_name(str(CareerProfile.get_profile().get("position", "FW")))]
	player_preview.add_theme_color_override("font_color", Color("#8fcca9"))
	player_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(player_preview)

	var prep_note := Label.new()
	prep_note.text = "다음 화면에서 경기장 배치와 양 팀 선수단을 확인합니다. 경기 진행은 현재 Open Football의 경기 단위 자동 처리 방식이며, 경기 중 사용자 행동 선택 기능은 별도 연결 작업이 남아 있습니다."
	prep_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prep_note.add_theme_color_override("font_color", Color("#b8c8d4"))
	root.add_child(prep_note)

	var note := Label.new()
	note.text = "경기 준비 완료 · 경기장 배치와 선수단 확인으로 이동합니다."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(note)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(spacer)

	_start_button = _make_button("경기 시작 화면  →", true, Vector2(0, 62))
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/match_start.tscn")
	)
	root.add_child(_start_button)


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


func _position_name(position: String) -> String:
	match position:
		" GK":
			return "골키퍼"
		"GK":
			return "골키퍼"
		"DF":
			return "수비수"
		"MF":
			return "미드필더"
		"FW":
			return "공격수"
		_:
			return position
