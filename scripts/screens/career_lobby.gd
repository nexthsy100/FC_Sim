extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[CareerUI] No career profile; returning to start screen.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_build_screen()
	print("[CareerUI] CAREER_LOBBY_READY name=", CareerProfile.profile.get("name", ""))

func _build_screen() -> void:
	var profile := CareerProfile.get_profile()
	var team := TestDatabase.get_team(str(profile.get("club_id", "")))
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 38)
	margin.add_theme_constant_override("margin_right", 38)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)
	var top := HBoxContainer.new()
	root.add_child(top)
	var title := Label.new()
	title.text = "커리어 홈"
	title.add_theme_font_size_override("font_size", 34)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var season := Label.new()
	season.text = "2027 시즌"
	season.add_theme_font_size_override("font_size", 18)
	top.add_child(season)
	var card := PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	VISUAL_THEME.apply_panel(card)
	root.add_child(card)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	card.add_child(content)
	var club_header := HBoxContainer.new()
	club_header.add_theme_constant_override("separation", 14)
	content.add_child(club_header)
	var club_emblem_texture := VISUAL_THEME.get_club_emblem(team)
	if club_emblem_texture != null:
		var club_emblem := TextureRect.new()
		club_emblem.texture = club_emblem_texture
		club_emblem.custom_minimum_size = Vector2(72, 72)
		club_emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		club_emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		club_header.add_child(club_emblem)
	var club := Label.new()
	club.text = "%s  ·  %s" % [team.get("name", "구단 미확인"), team.get("league", "")]
	club.add_theme_font_size_override("font_size", 26)
	club.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	club_header.add_child(club)
	var player_row := HBoxContainer.new()
	player_row.add_theme_constant_override("separation", 20)
	player_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(player_row)

	var portrait := TextureRect.new()
	portrait.name = "PortraitSlot"
	portrait.custom_minimum_size = Vector2(180, 266)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.texture = _load_profile_photo(str(profile.get("photo_path", "")))
	player_row.add_child(portrait)

	var player_info := VBoxContainer.new()
	player_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	player_info.add_theme_constant_override("separation", 12)
	player_row.add_child(player_info)

	var name := Label.new()
	name.text = str(profile.get("name", "선수"))
	name.add_theme_font_size_override("font_size", 38)
	player_info.add_child(name)
	var details := Label.new()
	details.text = "%s  |  %s  |  #%d  |  주발: %s" % [
		_position_name(str(profile.get("position", "FW"))),
		profile.get("role", ""),
		int(profile.get("shirt_number", 10)),
		profile.get("preferred_foot", "오른발")
	]
	details.add_theme_font_size_override("font_size", 19)
	player_info.add_child(details)
	var note := Label.new()
	note.text = "선수 프로필 및 사진 저장 완료 · 실제 2027 선수 DB 및 선수 능력치는 변경되지 않았습니다."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color("#a9bdce"))
	player_info.add_child(note)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(spacer)
	var buttons := GridContainer.new()
	buttons.columns = 2
	buttons.add_theme_constant_override("h_separation", 12)
	buttons.add_theme_constant_override("v_separation", 12)
	root.add_child(buttons)
	var schedule := _make_button("시즌 일정 준비 중")
	schedule.disabled = true
	buttons.add_child(schedule)
	var roster := _make_button("선수단 DB 보기")
	roster.pressed.connect(_show_roster)
	buttons.add_child(roster)
	var match_button := _make_button("경기 엔진 진단", true)
	match_button.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main.tscn"))
	buttons.add_child(match_button)
	var home := _make_button("시작 화면")
	home.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/game_start.tscn"))
	buttons.add_child(home)

func _make_button(label_text: String, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = Vector2(0, 54)
	button.add_theme_font_size_override("font_size", 18)
	VISUAL_THEME.style_career_button(button, primary)
	return button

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

func _show_roster() -> void:
	var profile := CareerProfile.get_profile()
	var players := TestDatabase.get_players_for_team(str(profile.get("club_id", "")))
	var dialog := AcceptDialog.new()
	dialog.title = "구단 선수단"
	var lines: Array[String] = []
	for player in players:
		if not bool(player.get("is_real_player", true)):
			continue
		lines.append("#%s  %s  (%s)" % [
			str(player.get("shirt_number", "-")),
			TestDatabase.get_player_display_name(player),
			str(player.get("position", ""))
		])
	var label := Label.new()
	label.text = "\n".join(lines)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialog.add_child(label)
	add_child(dialog)
	dialog.popup_centered(Vector2i(520, 600))
