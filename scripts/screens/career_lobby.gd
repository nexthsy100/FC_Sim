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

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[CareerUI] No career profile; returning to start screen.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_club_id = str(_profile.get("club_id", ""))
	_team = TestDatabase.get_team(_club_id)
	_build_screen()
	print("[CareerUI] CAREER_LOBBY_READY name=", _profile.get("name", ""),
		" menus=", CAREER_MENUS.size(), " bottom_tabs=3")

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var safe_margin := MarginContainer.new()
	safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe_margin.add_theme_constant_override("margin_left", 28)
	safe_margin.add_theme_constant_override("margin_right", 28)
	safe_margin.add_theme_constant_override("margin_top", 22)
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
	subtitle.text = "2027 시즌  ·  %s" % str(_team.get("league", "리그 미확인"))
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", Color("#a9bdce"))
	heading.add_child(subtitle)
	var settings := _make_button("⚙ 설정", false, Vector2(112, 48))
	settings.pressed.connect(_show_settings)
	header.add_child(settings)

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

	var match_button := _make_button("경기 엔진 진단  →", true, Vector2(0, 64))
	match_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	)
	content.add_child(match_button)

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
	row.add_child(portrait)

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
	var note := Label.new()
	note.text = "커리어 생성 선수 · 원본 선수 DB와 분리 저장"
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", Color("#a9bdce"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(note)
	return panel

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
	for value in SeasonSchedule.fixtures.values():
		if not value is Dictionary:
			continue
		var fixture: Dictionary = value
		if str(fixture.get("home_club_id", "")) != _club_id and str(fixture.get("away_club_id", "")) != _club_id:
			continue
		if str(fixture.get("status", "scheduled")) != "scheduled":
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
			_show_feature_status("훈련", "훈련 화면은 아직 FC_Sim에 이식되지 않았습니다. 기존 선수 DB 능력치는 변경하지 않는 별도 커리어 성장 시스템으로 연결할 예정입니다.")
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
			_show_feature_status("휴식", "휴식과 컨디션 회복 시스템은 아직 이식되지 않았습니다.")
		_:
			_show_feature_status("커리어 메뉴", "선택한 메뉴를 준비 중입니다.")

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
	var fixtures: Array[Dictionary] = []
	if SeasonSchedule.loaded:
		for value in SeasonSchedule.fixtures.values():
			if value is Dictionary:
				var fixture: Dictionary = value
				if str(fixture.get("home_club_id", "")) == _club_id or str(fixture.get("away_club_id", "")) == _club_id:
					fixtures.append(fixture)
	fixtures.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("date", "")) < str(b.get("date", ""))
	)
	var lines: Array[String] = []
	for fixture in fixtures:
		var home := TestDatabase.get_team(str(fixture.get("home_club_id", "")))
		var away := TestDatabase.get_team(str(fixture.get("away_club_id", "")))
		lines.append("%s  R%s  %s vs %s" % [
			str(fixture.get("date", "날짜 미정")),
			str(fixture.get("round_number", "-")),
			str(home.get("name", fixture.get("home_club_id", ""))),
			str(away.get("name", fixture.get("away_club_id", "")))
		])
	_show_text_dialog("시즌 일정", "\n".join(lines) if not lines.is_empty() else "등록된 일정이 없습니다. 실제 일정 데이터가 등록되면 표시됩니다.")

func _show_standings() -> void:
	var league := str(_team.get("league", "K1")).to_upper()
	var rows := LeagueStandings.get_table(2027, league)
	var lines: Array[String] = []
	for row in rows:
		lines.append("%2d위  %-14s  %2d경기  %2d승 %2d무 %2d패  승점 %d" % [
			int(row.get("position", 0)), str(row.get("club_name", "")),
			int(row.get("played", 0)), int(row.get("won", 0)),
			int(row.get("drawn", 0)), int(row.get("lost", 0)),
			int(row.get("points", 0))
		])
	_show_text_dialog("%s 리그 순위" % league,
		"\n".join(lines) if not lines.is_empty() else "완료된 경기 기록이 없어 현재 순위를 계산할 수 없습니다.")

func _show_player_info() -> void:
	var lines := [
		"이름: %s" % str(_profile.get("name", "")),
		"소속: %s" % str(_team.get("name", _club_id)),
		"포지션: %s" % _position_name(str(_profile.get("position", "FW"))),
		"역할: %s" % str(_profile.get("role", "")),
		"등번호: #%s" % str(_profile.get("shirt_number", 10)),
		"주발: %s" % str(_profile.get("preferred_foot", "오른발")),
		"",
		"선수 생성 프로필은 선수 DB와 분리되어 저장됩니다."
	]
	_show_text_dialog("선수 정보", "\n".join(lines))

func _show_career_records() -> void:
	var total_matches := PlayerCareerStats.matches.size() if PlayerCareerStats.loaded else 0
	_show_text_dialog("커리어 기록",
		"2027 시즌\n저장된 완료 경기: %d\n\n선수별 득점·도움·평점 기록은 실제 완료 경기 데이터가 저장된 뒤 집계됩니다." % total_matches)

func _show_settings() -> void:
	_show_text_dialog("설정",
		"FC_Sim 모바일 화면 설정\n화면 방향: 세로\n기준 해상도: 1080 × 2340\n\n게임 설정 세부 항목은 추후 연결합니다.")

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
