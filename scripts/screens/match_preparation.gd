extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const TACTICS_STORE = preload("res://scripts/systems/match_preparation_tactics.gd")

var _fixture: Dictionary = {}
var _fixture_id := ""
var _start_button: Button
var _runtime: Object
var _lineup_preview: Dictionary = {}
var _preview_error := ""
var _tactics: Dictionary = {}
var _tactic_controls: Dictionary = {}


func _ready() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	_fixture_id = SeasonSchedule.get_selected_fixture_id()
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
	_tactics = TACTICS_STORE.load_settings()
	_build_screen()
	VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_career"), true)


func _go_back_to_career() -> void:
	print("[MatchPreparation] BACK_TO_CAREER_HOME")
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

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
	var result: Dictionary = FixtureMatchRunner.preview_fixture_lineup(_fixture_id)
	if not bool(result.get("success", false)):
		_preview_error = str(result.get("error", "선발 명단 조회 실패"))
		return
	_lineup_preview = result.get("preview", {})
	print("[MatchPreparation] OPEN_FOOTBALL_LINEUP_PREVIEW_OK fixture=", _fixture_id,
		" career_team_id=", result.get("career_team_id", 0), " simulation_started=false")


func _build_screen() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 78)
	margin.add_theme_constant_override("margin_bottom", 94)
	add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(scroll)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	scroll.add_child(root)

	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 42
	root.add_child(header)
	var title := Label.new()
	title.text = "경기 준비"
	title.add_theme_font_size_override("font_size", 28)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var fixture_card := PanelContainer.new()
	VISUAL_THEME.apply_panel(fixture_card)
	root.add_child(fixture_card)
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 3)
	fixture_card.add_child(details)

	var competition := Label.new()
	competition.text = "%s  ·  2027 시즌  ·  %d라운드" % [
		str(_fixture.get("competition_id", "")),
		int(_fixture.get("round_number", 0))
	]
	competition.add_theme_color_override("font_color", Color("#e6c47b"))
	competition.add_theme_font_size_override("font_size", 16)
	details.add_child(competition)

	var date := Label.new()
	date.text = str(_fixture.get("date", "날짜 미정"))
	date.add_theme_font_size_override("font_size", 17)
	details.add_child(date)

	var home_id := str(_fixture.get("home_club_id", ""))
	var away_id := str(_fixture.get("away_club_id", ""))
	var home := TestDatabase.get_team(home_id)
	var away := TestDatabase.get_team(away_id)
	var matchup := Label.new()
	matchup.text = "%s  vs  %s" % [str(home.get("name", home_id)), str(away.get("name", away_id))]
	matchup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	matchup.add_theme_font_size_override("font_size", 21)
	matchup.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(matchup)

	var date_status := Label.new()
	if str(_fixture.get("date_status", "")) == "provisional":
		date_status.text = "임시 편성 날짜 · 공식 경기 일정 발표 전"
		date_status.add_theme_color_override("font_color", Color("#e6c47b"))
	else:
		date_status.text = "경기 일정"
	date_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	date_status.add_theme_font_size_override("font_size", 15)
	details.add_child(date_status)

	var pitch_heading := Label.new()
	pitch_heading.text = "내 팀 선발 배치"
	pitch_heading.add_theme_font_size_override("font_size", 19)
	pitch_heading.add_theme_color_override("font_color", Color("#e6c47b"))
	root.add_child(pitch_heading)

	# The pitch is the main visual area. Tactical controls follow it, matching
	# the portrait reference layout; the start action remains fixed at the bottom.
	var pitch_area := Control.new()
	pitch_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pitch_area.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pitch_area.custom_minimum_size = Vector2(0, 900)
	pitch_area.resized.connect(_resize_pitch_area.bind(pitch_area))
	root.add_child(pitch_area)

	if not _preview_error.is_empty():
		var error_label := Label.new()
		error_label.text = "선발 명단을 확인할 수 없습니다.\\n" + _preview_error
		error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		error_label.add_theme_color_override("font_color", Color("#ff9b9b"))
		error_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		pitch_area.add_child(error_label)
	else:
		var career_club_id := str(CareerProfile.get_profile().get("club_id", ""))
		var career_team_preview: Variant = _lineup_preview.get("home", {}) if career_club_id == home_id else _lineup_preview.get("away", {})
		_add_career_team_pitch(pitch_area, career_team_preview)

	_add_tactics_panel(root)

	_start_button = _make_button("경기 시작 화면  →", true, Vector2(0, 58))
	_start_button.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_start_button.offset_left = 16
	_start_button.offset_right = -16
	_start_button.offset_top = -78
	_start_button.offset_bottom = -12
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.disabled = not _preview_error.is_empty()
	_start_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/match_start.tscn")
	)
	add_child(_start_button)


func _resize_pitch_area(pitch_area: Control) -> void:
	if not is_instance_valid(pitch_area):
		return
	var target_height := clampf(pitch_area.size.x * 1.42, 680.0, 1120.0)
	if not is_equal_approx(pitch_area.custom_minimum_size.y, target_height):
		pitch_area.custom_minimum_size.y = target_height


func _add_career_team_pitch(parent: Control, team_preview: Variant) -> void:
	if not team_preview is Dictionary:
		return
	var starters: Variant = team_preview.get("starters", [])
	if not starters is Array or starters.size() != 11:
		var warning := Label.new()
		warning.text = "Open Football 선발 11명을 확인할 수 없습니다."
		warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		warning.add_theme_color_override("font_color", Color("#ffb3a7"))
		parent.add_child(warning)
		return

	# Use the pitch area itself as the image canvas. AspectRatioContainer can
	# collapse to a zero-sized child in this dynamic VBox layout on mobile.
	parent.custom_minimum_size = Vector2(0, clampf(parent.size.x * 1.42, 680.0, 1120.0))
	parent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.clip_contents = true

	var pitch := Control.new()
	pitch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pitch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pitch.clip_contents = true
	parent.add_child(pitch)

	var board := TextureRect.new()
	board.texture = preload("res://assets/ui/GamePlay/Soccer_Tactics_Board.png")
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	board.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# Keep the source pitch image proportions; never stretch vertically.
	board.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pitch.add_child(board)

	var line_overlay := preload("res://scripts/ui/pitch_line_overlay.gd").new()
	line_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line_overlay.configure(board.texture)
	pitch.add_child(line_overlay)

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
		name_label.text = "%s%s\\n%s" % [
			"★ " if bool(starter.get("is_career_player", false)) else "",
			position_group,
			player_name
		]
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 13)
		name_label.add_theme_color_override("font_color", Color("#ffe08a") if bool(starter.get("is_career_player", false)) else Color("#ffffff"))
		name_label.clip_text = true
		marker.add_child(name_label)
		var normalized: Vector2 = slot_positions[slot]
		marker.set_meta("pitch_normalized_position", normalized)
		marker.tooltip_text = "%s · %s" % [player_name, slot]
		pitch.add_child(marker)

	pitch.resized.connect(_position_pitch_markers.bind(pitch, board))
	call_deferred("_position_pitch_markers", pitch, board)
	print("[MatchPreparation] CAREER_TEAM_PITCH_RENDERED formation=", str(team_preview.get("formation", "")),
		" starters=", starters.size(), " board_layout=direct_full_rect fullscreen_area=true simulation_started=false")


func _add_tactics_panel(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	panel.add_child(column)
	var heading := Label.new()
	heading.text = "팀 전술"
	heading.add_theme_font_size_override("font_size", 20)
	heading.add_theme_color_override("font_color", Color("#e6c47b"))
	column.add_child(heading)
	var descriptions := {
		"mentality": ["팀 성향", ["수비적", "균형", "공격적"], ["defensive", "balanced", "attacking"]],
		"build_up": ["공격 전개", ["빠른 역습", "균형", "점유 중심"], ["counter", "balanced", "possession"]],
		"pressing": ["압박 강도", ["낮은 압박", "보통", "강한 압박"], ["low", "normal", "high"]],
		"defensive_line": ["수비 라인", ["낮게", "보통", "높게"], ["low", "normal", "high"]],
		"width": ["공격 폭", ["좁게", "보통", "넓게"], ["narrow", "normal", "wide"]],
		"tempo": ["경기 템포", ["느리게", "보통", "빠르게"], ["slow", "normal", "fast"]]
	}
	for key in ["mentality", "build_up", "pressing", "defensive_line", "width", "tempo"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		column.add_child(row)
		var label := Label.new()
		label.text = descriptions[key][0]
		label.custom_minimum_size.x = 112
		label.add_theme_font_size_override("font_size", 16)
		row.add_child(label)
		var option := OptionButton.new()
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.add_theme_font_size_override("font_size", 16)
		var labels: Array = descriptions[key][1]
		var values: Array = descriptions[key][2]
		var default_value := "balanced" if key in ["mentality", "build_up"] else "normal"
		for i in range(labels.size()):
			option.add_item(str(labels[i]))
			option.set_item_metadata(i, str(values[i]))
			if str(values[i]) == str(_tactics.get(key, default_value)):
				option.select(i)
		option.item_selected.connect(func(index: int) -> void:
			_tactics[key] = str(option.get_item_metadata(index))
			if TACTICS_STORE.save_settings(_tactics):
				print("[MatchPreparation] TACTIC_SAVED key=", key, " value=", _tactics[key])
		)
		row.add_child(option)
		_tactic_controls[key] = option
	var note := Label.new()
	note.text = "저장한 전술은 다음 경기 시작 시 내 구단의 경기 계획에 반영됩니다."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 14)
	note.add_theme_color_override("font_color", Color("#b8c8d5"))
	column.add_child(note)


func _add_team_lineup(parent: VBoxContainer, team_preview: Variant, expected_club_id: String) -> void:
	if not team_preview is Dictionary:
		return
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	panel.add_child(column)
	var starter_list: Array = []
	var starter_data: Variant = team_preview.get("starters", [])
	if starter_data is Array:
		starter_list = starter_data
	var starter_count: int = starter_list.size()
	var heading := Label.new()
	heading.text = "%s  ·  %s  ·  선발 %d명" % [
		str(team_preview.get("club_name", expected_club_id)),
		str(team_preview.get("formation", "전술 미확인")),
		starter_count
	]
	heading.add_theme_font_size_override("font_size", 18)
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
		slot.add_theme_font_size_override("font_size", 15)
		slot.add_theme_color_override("font_color", Color("#a9bdce"))
		row.add_child(slot)
		var position := Label.new()
		position.text = _position_name(str(starter.get("position_group", "")))
		position.custom_minimum_size.x = 74
		position.add_theme_font_size_override("font_size", 15)
		row.add_child(position)
		var player_name := Label.new()
		player_name.text = str(starter.get("name", "이름 미확인"))
		player_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		player_name.add_theme_font_size_override("font_size", 16)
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
	button.add_theme_font_size_override("font_size", 20)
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


func _fitted_pitch_rect(container: Control, texture: Texture2D) -> Rect2:
	if texture == null:
		return Rect2(Vector2.ZERO, container.size)
	var source_size := texture.get_size()
	if source_size.x <= 0.0 or source_size.y <= 0.0:
		return Rect2(Vector2.ZERO, container.size)
	var scale_factor := minf(container.size.x / source_size.x, container.size.y / source_size.y)
	var fitted_size := source_size * scale_factor
	return Rect2((container.size - fitted_size) * 0.5, fitted_size)


func _position_pitch_markers(pitch: Control, board: TextureRect) -> void:
	if not is_instance_valid(pitch) or not is_instance_valid(board):
		return
	var fitted_rect := _fitted_pitch_rect(pitch, board.texture)
	if fitted_rect.size.x <= 0.0 or fitted_rect.size.y <= 0.0:
		return
	for child in pitch.get_children():
		if child is PanelContainer and child.has_meta("pitch_normalized_position"):
			var normalized: Vector2 = child.get_meta("pitch_normalized_position")
			child.position = fitted_rect.position + normalized * fitted_rect.size - child.custom_minimum_size * 0.5
