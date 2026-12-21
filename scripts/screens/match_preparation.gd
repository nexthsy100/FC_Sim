extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

var _fixture: Dictionary = {}
var _fixture_id := ""
var _start_button: Button
var _runtime: Object
var _lineup_preview: Dictionary = {}
var _preview_error := ""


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
	_load_open_football_lineup_preview()
	_build_screen()


func _load_open_football_lineup_preview() -> void:
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_preview_error = "네이티브 경기 엔진을 찾을 수 없습니다."
		return
	_runtime = ClassDB.instantiate("OpenFootballRuntime")
	if _runtime == null:
		_preview_error = "네이티브 경기 엔진 생성에 실패했습니다."
		return
	if not FixtureMatchRunner.configure(_runtime):
		_preview_error = "Open Football 경기 API 연결에 실패했습니다."
		return
	var result := FixtureMatchRunner.preview_fixture_lineup(_fixture_id)
	if not bool(result.get("success", false)):
		_preview_error = str(result.get("error", "선발 명단 조회 실패"))
		return
	_lineup_preview = result.get("preview", {})
	print("[MatchPreparation] OPEN_FOOTBALL_LINEUP_PREVIEW_OK fixture=", _fixture_id,
		" career_team_id=", result.get("career_team_id", 0), " simulation_started=false")


func _build_screen() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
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
	details.add_theme_constant_override("separation", 8)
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
	matchup.text = "%s  vs  %s" % [str(home.get("name", home_id)), str(away.get("name", away_id))]
	matchup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	matchup.add_theme_font_size_override("font_size", 22)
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

	var lineup_heading := Label.new()
	lineup_heading.text = "Open Football 선발 명단 · 전술 포지션"
	lineup_heading.add_theme_font_size_override("font_size", 19)
	lineup_heading.add_theme_color_override("font_color", Color("#e6c47b"))
	root.add_child(lineup_heading)

	var lineup_scroll := ScrollContainer.new()
	lineup_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lineup_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(lineup_scroll)
	var lineup_content := VBoxContainer.new()
	lineup_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lineup_content.add_theme_constant_override("separation", 8)
	lineup_scroll.add_child(lineup_content)

	if not _preview_error.is_empty():
		var error_label := Label.new()
		error_label.text = "선발 명단을 확인할 수 없습니다.\\n" + _preview_error
		error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		error_label.add_theme_color_override("font_color", Color("#ff9b9b"))
		lineup_content.add_child(error_label)
	else:
		var career_club_id := str(CareerProfile.get_profile().get("club_id", ""))
		var career_team_preview: Variant = _lineup_preview.get("home", {}) if career_club_id == home_id else _lineup_preview.get("away", {})
		_add_career_team_pitch(lineup_content, career_team_preview)
		_add_team_lineup(lineup_content, _lineup_preview.get("home", {}), home_id)
		_add_team_lineup(lineup_content, _lineup_preview.get("away", {}), away_id)
		var preview_note := Label.new()
		preview_note.text = "표시된 포지션 슬롯은 Open Football 선발 결과입니다. 경기 시뮬레이션은 실행하지 않았습니다."
		preview_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		preview_note.add_theme_font_size_override("font_size", 12)
		preview_note.add_theme_color_override("font_color", Color("#a9bdce"))
		lineup_content.add_child(preview_note)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(spacer)

	_start_button = _make_button("경기 시작 화면  →", true, Vector2(0, 62))
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.disabled = not _preview_error.is_empty()
	_start_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/match_start.tscn")
	)
	root.add_child(_start_button)


func _add_career_team_pitch(parent: VBoxContainer, team_preview: Variant) -> void:
	if not team_preview is Dictionary:
		return
	var starters: Variant = team_preview.get("starters", [])
	if not starters is Array or starters.size() != 11:
		return
	var heading := Label.new()
	heading.text = "내 팀 선발 배치 · %s" % str(team_preview.get("formation", "전술 미확인"))
	heading.add_theme_font_size_override("font_size", 19)
	heading.add_theme_color_override("font_color", Color("#e6c47b"))
	parent.add_child(heading)

	var pitch := Control.new()
	pitch.custom_minimum_size = Vector2(300, 430)
	pitch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pitch.clip_contents = true
	parent.add_child(pitch)
	var field := ColorRect.new()
	field.color = Color("#174b39")
	field.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pitch.add_child(field)
	_add_pitch_marking(pitch, Vector2(8, 8), Vector2(284, 414), Color("#a8d5b8"), true)
	_add_pitch_marking(pitch, Vector2(8, 214), Vector2(284, 2), Color("#a8d5b8"))
	_add_pitch_marking(pitch, Vector2(92, 8), Vector2(116, 58), Color("#a8d5b8"), true)
	_add_pitch_marking(pitch, Vector2(92, 364), Vector2(116, 58), Color("#a8d5b8"), true)
	_add_pitch_marking(pitch, Vector2(132, 204), Vector2(36, 36), Color("#a8d5b8"), true)

	var slot_positions := {
		"Goalkeeper": Vector2(0.50, 0.91),
		"Sweeper": Vector2(0.50, 0.79),
		"DefenderLeft": Vector2(0.16, 0.78),
		"DefenderCenterLeft": Vector2(0.37, 0.79),
		"DefenderCenter": Vector2(0.50, 0.79),
		"DefenderCenterRight": Vector2(0.63, 0.79),
		"DefenderRight": Vector2(0.84, 0.78),
		"WingbackLeft": Vector2(0.12, 0.64),
		"WingbackRight": Vector2(0.88, 0.64),
		"DefensiveMidfielder": Vector2(0.50, 0.64),
		"MidfielderLeft": Vector2(0.15, 0.52),
		"MidfielderCenterLeft": Vector2(0.37, 0.53),
		"MidfielderCenter": Vector2(0.50, 0.53),
		"MidfielderCenterRight": Vector2(0.63, 0.53),
		"MidfielderRight": Vector2(0.85, 0.52),
		"AttackingMidfielderLeft": Vector2(0.20, 0.35),
		"AttackingMidfielderCenter": Vector2(0.50, 0.35),
		"AttackingMidfielderRight": Vector2(0.80, 0.35),
		"Striker": Vector2(0.50, 0.17),
		"ForwardLeft": Vector2(0.25, 0.18),
		"ForwardCenter": Vector2(0.50, 0.17),
		"ForwardRight": Vector2(0.75, 0.18)
	}
	for starter in starters:
		if not starter is Dictionary:
			continue
		var slot := str(starter.get("position_slot", ""))
		if not slot_positions.has(slot):
			continue
		var marker := PanelContainer.new()
		marker.custom_minimum_size = Vector2(78, 38)
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#17352d") if bool(starter.get("is_career_player", false)) else Color("#233b4b")
		style.border_color = Color("#f4d35e") if bool(starter.get("is_career_player", false)) else Color("#8aa3b5")
		style.set_border_width_all(2 if bool(starter.get("is_career_player", false)) else 1)
		style.set_corner_radius_all(6)
		marker.add_theme_stylebox_override("panel", style)
		var name_label := Label.new()
		var player_name := str(starter.get("name", "선수"))
		var position_group := _position_name(str(starter.get("position_group", "")))
		name_label.text = "%s%s\n%s" % [
			"★ " if bool(starter.get("is_career_player", false)) else "",
			position_group,
			player_name
		]
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 9)
		name_label.add_theme_color_override("font_color", Color("#ffe08a") if bool(starter.get("is_career_player", false)) else Color("#ffffff"))
		name_label.clip_text = true
		marker.add_child(name_label)
		var normalized: Vector2 = slot_positions[slot]
		marker.position = Vector2(normalized.x * 300.0 - 39.0, normalized.y * 430.0 - 19.0)
		marker.tooltip_text = "%s · %s" % [player_name, slot]
		pitch.add_child(marker)
	print("[MatchPreparation] CAREER_TEAM_PITCH_RENDERED formation=", str(team_preview.get("formation", "")),
		" starters=", starters.size(), " simulation_started=false")


func _add_pitch_marking(parent: Control, position: Vector2, size: Vector2, color: Color, outline: bool = false) -> void:
	var marking := ColorRect.new()
	marking.position = position
	marking.size = size
	marking.color = Color(0, 0, 0, 0) if outline else color
	marking.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if outline:
		var border := StyleBoxFlat.new()
		border.bg_color = Color(0, 0, 0, 0)
		border.border_color = color
		border.set_border_width_all(2)
		marking.add_theme_stylebox_override("panel", border)
		var panel := Panel.new()
		panel.position = position
		panel.size = size
		panel.add_theme_stylebox_override("panel", border)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(panel)
	else:
		parent.add_child(marking)


func _add_team_lineup(parent: VBoxContainer, team_preview: Variant, expected_club_id: String) -> void:
	if not team_preview is Dictionary:
		return
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	panel.add_child(column)
	var starter_list: Variant = team_preview.get("starters", [])
	var starter_count := starter_list.size() if starter_list is Array else 0
	var heading := Label.new()
	heading.text = "%s  ·  %s  ·  선발 %d명" % [
		str(team_preview.get("club_name", expected_club_id)),
		str(team_preview.get("formation", "전술 미확인")),
		starter_count
	]
	heading.add_theme_font_size_override("font_size", 15)
	column.add_child(heading)
	var starters: Variant = team_preview.get("starters", [])
	if not starters is Array:
		return
	for starter in starters:
		if not starter is Dictionary:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		column.add_child(row)
		var slot := Label.new()
		slot.text = str(starter.get("position_slot", "슬롯 미확인"))
		slot.custom_minimum_size.x = 150
		slot.add_theme_font_size_override("font_size", 12)
		slot.add_theme_color_override("font_color", Color("#a9bdce"))
		row.add_child(slot)
		var position := Label.new()
		position.text = _position_name(str(starter.get("position_group", "")))
		position.custom_minimum_size.x = 74
		position.add_theme_font_size_override("font_size", 12)
		row.add_child(position)
		var player_name := Label.new()
		player_name.text = str(starter.get("name", "이름 미확인"))
		player_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		player_name.add_theme_font_size_override("font_size", 13)
		if bool(starter.get("is_career_player", false)):
			player_name.text += "  · 내 선수"
			player_name.add_theme_color_override("font_color", Color("#9ed5ae"))
		row.add_child(player_name)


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
