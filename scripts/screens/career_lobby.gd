extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

const CAREER_MENUS := [
	{"id": "training", "title": "훈련", "detail": "개인 훈련 및 훈련 일정"},
	{"id": "skills", "title": "스킬 상점", "detail": "스킬 습득 및 성장"},
	{"id": "records", "title": "리그 / 개인 순위", "detail": "리그 순위와 개인 기록"},
	{"id": "transfer", "title": "이적 / 계약", "detail": "이적시장과 계약 관리"},
	{"id": "economy", "title": "선수 자산 / 스폰서", "detail": "수입, 자산 및 후원"},
	{"id": "roster", "title": "구단 선수단", "detail": "소속 구단 실제 선수 DB"},
	{"id": "injury", "title": "부상 관리", "detail": "부상 및 회복 현황"},
	{"id": "rebirth", "title": "은퇴 / 환생", "detail": "커리어 기록과 다음 선수"},
	{"id": "rest", "title": "휴식", "detail": "컨디션 및 회복 관리"}
]

var _profile: Dictionary = {}
var _team: Dictionary = {}
var _club_id := ""
var _date_subtitle: Label

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[CareerUI] No career profile; returning to start screen.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_club_id = str(_profile.get("club_id", ""))
	_team = TestDatabase.get_team(_club_id)
	_build_screen()
	VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_game_start"), true)
	print("[CareerUI] CAREER_LOBBY_READY name=", _profile.get("name", ""),
		" menus=", CAREER_MENUS.size(), " bottom_tabs=3")

func _refresh_career_date_label() -> void:
	if not is_instance_valid(_date_subtitle):
		return
	var current_date := GameState.get_current_date()
	_date_subtitle.text = "2027 시즌  ·  %s  ·  현재 날짜 %s" % [
		str(_team.get("league", "리그 미확인")), current_date.replace("-", ".")
	]

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var safe_margin := MarginContainer.new()
	safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe_margin.add_theme_constant_override("margin_left", 28)
	safe_margin.add_theme_constant_override("margin_right", 28)
	safe_margin.add_theme_constant_override("margin_top", 78)
	safe_margin.add_theme_constant_override("margin_bottom", 22)
	add_child(safe_margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	safe_margin.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var title := Label.new()
	title.text = "커리어 홈"
	title.add_theme_font_size_override("font_size", 32)
	heading.add_child(title)
	var subtitle := Label.new()
	_date_subtitle = subtitle
	_refresh_career_date_label()
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", Color("#a9bdce"))
	heading.add_child(subtitle)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	content.add_child(_build_player_panel())
	content.add_child(_build_next_match_panel())

	var menu_title := Label.new()
	menu_title.text = "커리어 관리"
	menu_title.add_theme_font_size_override("font_size", 21)
	content.add_child(menu_title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	content.add_child(grid)
	for item in CAREER_MENUS:
		var menu_button := _make_button(str(item.title), false, Vector2(0, 72))
		menu_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		menu_button.pressed.connect(_on_menu_pressed.bind(str(item.id)))
		grid.add_child(menu_button)

	content.add_child(_build_news_panel())

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	root.add_child(bottom)
	_add_bottom_tab(bottom, "일정", "schedule")
	_add_bottom_tab(bottom, "선수", "player")
	_add_bottom_tab(bottom, "커리어", "career")

func _build_player_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)

	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(118, 174)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.texture = _load_profile_photo(str(_profile.get("photo_path", "")))
	portrait.clip_contents = true
	row.add_child(portrait)
	var uniform_overlay := TextureRect.new()
	uniform_overlay.name = "UniformOverlay"
	uniform_overlay.texture = preload("res://assets/Image/Player/uniform_001.png")
	uniform_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	uniform_overlay.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	uniform_overlay.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	uniform_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uniform_overlay.z_index = 1
	uniform_overlay.modulate = _get_player_uniform_color()
	uniform_overlay.visible = portrait.texture != null
	portrait.add_child(uniform_overlay)
	portrait.resized.connect(_fit_uniform_overlay_to_bottom.bind(portrait, uniform_overlay))
	_fit_uniform_overlay_to_bottom(portrait, uniform_overlay)

	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 7)
	row.add_child(details)

	var club_row := HBoxContainer.new()
	details.add_child(club_row)
	var emblem := VISUAL_THEME.get_club_emblem(_team)
	if emblem != null:
		var emblem_view := TextureRect.new()
		emblem_view.texture = emblem
		emblem_view.custom_minimum_size = Vector2(38, 38)
		emblem_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		emblem_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		club_row.add_child(emblem_view)
	var club_label := Label.new()
	club_label.text = str(_team.get("name", "구단 미확인"))
	club_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	club_label.add_theme_font_size_override("font_size", 17)
	club_label.add_theme_color_override("font_color", Color("#8fcca9"))
	club_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	club_row.add_child(club_label)

	var player_name := Label.new()
	player_name.text = str(_profile.get("name", "선수"))
	player_name.add_theme_font_size_override("font_size", 27)
	details.add_child(player_name)
	var player_details := Label.new()
	player_details.text = "%s  ·  %s" % [
		_position_name(str(_profile.get("position", "FW"))),
		str(_profile.get("role", ""))
	]
	player_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(player_details)
	var number := Label.new()
	number.text = "등번호 #%s  ·  주발 %s" % [
		str(_profile.get("shirt_number", 10)),
		str(_profile.get("preferred_foot", "오른발"))
	]
	number.add_theme_color_override("font_color", Color("#a9bdce"))
	details.add_child(number)
	var state := _get_career_player_state()
	var condition_value := int(state.get("condition", 9000))
	var fitness_value := int(state.get("fitness", 9000))
	var state_column := VBoxContainer.new()
	state_column.add_theme_constant_override("separation", 4)
	details.add_child(state_column)
	state_column.add_child(_build_status_meter("컨디션", condition_value))
	state_column.add_child(_build_status_meter("경기 체력", fitness_value))
	var status_flags: Array[String] = []
	if bool(state.get("is_injured", false)):
		status_flags.append("부상 상태")
	if bool(state.get("is_banned", false)):
		status_flags.append("출전 정지")
	if not status_flags.is_empty():
		var warning := Label.new()
		warning.text = " · ".join(status_flags)
		warning.add_theme_color_override("font_color", Color("#ff9b86"))
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		state_column.add_child(warning)
	var note := Label.new()
	note.text = "커리어 생성 선수 · 원본 선수 DB와 분리 저장"
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", Color("#a9bdce"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(note)
	return panel

func _fit_uniform_overlay_to_bottom(portrait: TextureRect, overlay: TextureRect) -> void:
	if not is_instance_valid(portrait) or not is_instance_valid(overlay) or overlay.texture == null:
		return
	var texture_size := overlay.texture.get_size()
	if texture_size.x <= 0.0 or texture_size.y <= 0.0 or portrait.size.x <= 0.0:
		return
	var fitted_height := portrait.size.x * texture_size.y / texture_size.x
	overlay.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	overlay.offset_left = 0.0
	overlay.offset_right = 0.0
	overlay.offset_top = -fitted_height
	overlay.offset_bottom = 0.0

func _get_career_player_state() -> Dictionary:
	var native_id := int(_profile.get("native_id", 0))
	if native_id <= 0 or not PlayerCareerState.loaded:
		return {"condition": 9000, "fitness": 9000, "is_injured": false, "is_banned": false}
	return PlayerCareerState.get_player_state_by_native_id(native_id)

func _get_player_uniform_color() -> Color:
	var color_value := str(_team.get("primary_color", "#164A9B")).strip_edges()
	return Color.from_string(color_value, Color("#164A9B"))

func _build_status_meter(label_text: String, raw_value: int) -> Control:
	var value := clampi(raw_value, 0, 10000)
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var heading := HBoxContainer.new()
	var label := Label.new()
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 12)
	heading.add_child(label)
	var value_label := Label.new()
	value_label.text = "%d%%" % roundi(float(value) / 100.0)
	value_label.add_theme_font_size_override("font_size", 12)
	value_label.add_theme_color_override("font_color", Color("#a9bdce"))
	heading.add_child(value_label)
	row.add_child(heading)
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 10000
	bar.value = value
	bar.show_percentage = false
	bar.custom_minimum_size.y = 9
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#55b98b") if value >= 6500 else (Color("#d7a441") if value >= 3500 else Color("#d65a5a"))
	fill.set_corner_radius_all(4)
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#263b55")
	track.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", track)
	row.add_child(bar)
	return row

func _build_next_match_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	var title := Label.new()
	title.text = "NEXT MATCH  ·  다음 경기"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color("#d7b66b"))
	column.add_child(title)
	var fixture := _get_next_fixture()
	var info := Label.new()
	var opponent := Label.new()
	opponent.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if fixture.is_empty():
		info.text = "등록된 시즌 일정이 없습니다."
		opponent.text = "공식 일정 데이터가 등록되면 이곳에 다음 경기를 표시합니다."
	else:
		info.text = "%s  ·  %s라운드  ·  %s" % [
			str(fixture.get("date", "날짜 미정")),
			str(fixture.get("round_number", "-")),
			"홈" if str(fixture.get("home_club_id", "")) == _club_id else "원정"
		]
		var opponent_id := str(fixture.get("away_club_id", "")) if str(fixture.get("home_club_id", "")) == _club_id else str(fixture.get("home_club_id", ""))
		var opponent_team := TestDatabase.get_team(opponent_id)
		opponent.text = "%s  vs  %s" % [
			str(_team.get("name", _club_id)),
			str(opponent_team.get("name", opponent_id))
		]
	column.add_child(info)
	column.add_child(opponent)
	if not fixture.is_empty() and str(fixture.get("status", "scheduled")) == "scheduled":
		var prepare_button := _make_button("경기 준비  →", true, Vector2(0, 48))
		prepare_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		prepare_button.pressed.connect(func() -> void:
			SeasonSchedule.selected_fixture_id = str(fixture.get("fixture_id", ""))
			get_tree().change_scene_to_file("res://scenes/match_preparation.tscn")
		)
		column.add_child(prepare_button)
	return panel

func _build_news_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	panel.add_child(column)
	var title := Label.new()
	title.text = "LEAGUE NEWS  ·  리그 소식"
	title.add_theme_font_size_override("font_size", 17)
	column.add_child(title)
	var note := Label.new()
	note.text = "리그 뉴스 데이터 연결 대기 중"
	note.add_theme_color_override("font_color", Color("#a9bdce"))
	column.add_child(note)
	return panel

func _get_next_fixture() -> Dictionary:
	if not SeasonSchedule.loaded:
		return {}
	var candidates: Array[Dictionary] = []
	var current_date := GameState.get_current_date()
	for value in SeasonSchedule.fixtures.values():
		if not value is Dictionary:
			continue
		var fixture: Dictionary = value
		if str(fixture.get("home_club_id", "")) != _club_id and str(fixture.get("away_club_id", "")) != _club_id:
			continue
		if int(fixture.get("season", 0)) != 2027 or str(fixture.get("competition_id", "")).to_upper() != str(_team.get("league", "K1")).to_upper():
			continue
		if str(fixture.get("status", "scheduled")) != "scheduled":
			continue
		var fixture_date := str(fixture.get("date", ""))
		if fixture_date.length() != 10 or fixture_date < current_date:
			continue
		candidates.append(fixture)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("date", "")) < str(b.get("date", ""))
	)
	return candidates[0] if not candidates.is_empty() else {}

func _make_button(label_text: String, primary: bool = false, minimum_size: Vector2 = Vector2(0, 54)) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = minimum_size
	button.add_theme_font_size_override("font_size", 16)
	VISUAL_THEME.style_career_button(button, primary)
	return button

func _add_bottom_tab(parent: HBoxContainer, label_text: String, menu_id: String) -> void:
	var button := _make_button(label_text, false, Vector2(0, 52))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_on_menu_pressed.bind(menu_id))
	parent.add_child(button)

func _on_menu_pressed(menu_id: String) -> void:
	match menu_id:
		"roster":
			_show_roster()
		"schedule":
			_show_schedule()
		"records":
			_show_standings()
		"player":
			_show_player_info()
		"career":
			_show_career_records()
		"training":
			get_tree().change_scene_to_file("res://scenes/training.tscn")
		"skills":
			_show_feature_status("스킬 상점", "스킬 상점 및 스킬 장착 기능은 아직 이식되지 않았습니다.")
		"transfer":
			_show_feature_status("이적 / 계약", "이적시장, 계약 및 임대 화면은 아직 이식되지 않았습니다. 선수 소속 DB를 임의로 변경하지 않습니다.")
		"economy":
			_show_feature_status("선수 자산 / 스폰서", "선수 수입, 자산 및 스폰서 기능은 아직 이식되지 않았습니다.")
		"injury":
			_show_feature_status("부상 관리", "선수 부상 관리 화면은 아직 이식되지 않았습니다.")
		"rebirth":
			_show_feature_status("은퇴 / 환생", "은퇴 및 환생 시스템은 아직 이식되지 않았습니다.")
		"rest":
			_rest_training_points()
		_:
			_show_feature_status("커리어 메뉴", "선택한 메뉴를 준비 중입니다.")

func _rest_training_points() -> void:
	var result: Dictionary = GameState.rest_training_points()
	if not bool(result.get("success", false)):
		_show_text_dialog("휴식", str(result.get("reason", "휴식을 진행할 수 없습니다.")))
		return
	_refresh_career_date_label()
	print("[CareerUI] CAREER_DATE_REFRESHED current_date=", GameState.get_current_date())
	_show_text_dialog("휴식 완료", "하루 휴식했습니다.\n훈련 포인트 +10P\n체력 +10\n현재 날짜 %s" % str(result.get("current_date", "")))

func _show_roster() -> void:
	var players := TestDatabase.get_players_for_team(_club_id)
	var lines: Array[String] = []
	for player in players:
		if not bool(player.get("is_real_player", true)):
			continue
		lines.append("#%s  %s  (%s)" % [
			str(player.get("shirt_number", "-")),
			TestDatabase.get_player_display_name(player),
			str(player.get("position", ""))
		])
	_show_text_dialog("구단 선수단  ·  %d명" % lines.size(),
		"\n".join(lines) if not lines.is_empty() else "등록된 선수 데이터가 없습니다.")

func _show_schedule() -> void:
	get_tree().change_scene_to_file("res://scenes/schedule.tscn")

func _show_standings() -> void:
	var league := str(_team.get("league", "K1")).to_upper()
	var rows := LeagueStandings.get_table(2027, league)
	var lines: Array[String] = []
	for row in rows:
		lines.append("%d위  %s  |  %d경기  %d승 %d무 %d패  |  승점 %d" % [
			int(row.get("position", 0)), str(row.get("club_name", "")),
			int(row.get("played", 0)), int(row.get("won", 0)),
			int(row.get("drawn", 0)), int(row.get("lost", 0)),
			int(row.get("points", 0))
		])
	_show_text_dialog("%s 리그 순위" % league,
		"\n".join(lines) if not lines.is_empty() else "완료된 경기 기록이 없어 현재 순위를 계산할 수 없습니다.")

func _show_player_info() -> void:
	get_tree().change_scene_to_file("res://scenes/player_info.tscn")

func _show_career_records() -> void:
	if not PlayerCareerStats.loaded:
		_show_text_dialog("커리어 기록", "선수 경기 기록 데이터를 불러오지 못했습니다.")
		return
	var native_id := int(_profile.get("native_id", 0))
	var season := PlayerCareerStats.get_player_season_stats(native_id, 2027)
	var career := PlayerCareerStats.get_player_career_stats(native_id)
	var lines: Array[String] = [
		"2027 시즌 기록",
		"출전  ·  %d경기" % int(season.get("matches_played", 0)),
		"출전 시간  ·  %d분" % int(season.get("minutes_played", 0)),
		"득점  ·  %d골" % int(season.get("goals", 0)),
		"도움  ·  %d개" % int(season.get("assists", 0)),
		"",
		"커리어 누적 기록",
		"출전  ·  %d경기" % int(career.get("matches_played", 0)),
		"출전 시간  ·  %d분" % int(career.get("minutes_played", 0)),
		"득점  ·  %d골" % int(career.get("goals", 0)),
		"도움  ·  %d개" % int(career.get("assists", 0)),
		"평균 평점  ·  %.2f" % float(career.get("average_match_rating", 0.0)),
		"슈팅  ·  %d회 (유효 %d회)" % [int(career.get("shots_total", 0)), int(career.get("shots_on_target", 0))],
		"패스  ·  %d회 성공 / %d회 시도" % [int(career.get("passes_completed", 0)), int(career.get("passes_attempted", 0))],
		"태클  ·  %d회" % int(career.get("tackles", 0)),
		"가로채기  ·  %d회" % int(career.get("interceptions", 0)),
		"경고 / 퇴장  ·  %d / %d" % [int(career.get("yellow_cards", 0)), int(career.get("red_cards", 0))]
	]
	if int(career.get("matches_played", 0)) == 0:
		lines.append("")
		lines.append("완료된 실제 경기 기록이 저장되면 이곳에 자동 집계됩니다.")
	_show_text_dialog("커리어 경기 기록", "\\n".join(lines))

func _go_back_to_game_start() -> void:
	get_tree().change_scene_to_file("res://scenes/game_start.tscn")

func _show_feature_status(dialog_title: String, message: String) -> void:
	_show_text_dialog(dialog_title, message)

func _show_text_dialog(dialog_title: String, message: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = dialog_title
	dialog.dialog_text = message
	dialog.ok_button_text = "확인"
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(680, 820))

func _load_profile_photo(photo_path: String) -> Texture2D:
	var path := photo_path
	if path.is_empty():
		path = "res://assets/Image/Player/CreatePlayer_001.png"
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			return load(path) as Texture2D
		return null
	var image := Image.new()
	var error := image.load(path)
	if error != OK or image.is_empty():
		push_warning("[CareerUI] Could not load saved player photo: " + path)
		if ResourceLoader.exists("res://assets/Image/Player/CreatePlayer_001.png"):
			return load("res://assets/Image/Player/CreatePlayer_001.png") as Texture2D
		return null
	return ImageTexture.create_from_image(image)

func _position_name(position: String) -> String:
	match position:
		"GK": return "골키퍼"
		"DF": return "수비수"
		"MF": return "미드필더"
		_: return "공격수"
