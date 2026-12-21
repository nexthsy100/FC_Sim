extends Control
## FC_Sim player information screen.
## Displays frozen career source attributes and persisted match-day / match-record data only.

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const ATTRIBUTE_GROUPS := [
	{"key":"technical","title":"기술 능력치","fields":[
		["corners","코너킥"],["crossing","크로스"],["dribbling","드리블"],["finishing","골 결정력"],
		["first_touch","퍼스트 터치"],["free_kick_taking","프리킥"],["heading","헤더"],["long_shots","중거리 슛"],
		["long_throws","장거리 스로인"],["marking","대인 방어"],["passing","패스"],["penalty_taking","페널티킥"],
		["tackling","태클"],["technique","개인기"]
	]},
	{"key":"mental","title":"정신 능력치","fields":[
		["aggression","적극성"],["anticipation","예측력"],["bravery","대담성"],["composure","침착성"],
		["concentration","집중력"],["decisions","판단력"],["determination","승부욕"],["flair","천재성"],
		["leadership","리더십"],["off_the_ball","오프 더 볼"],["positioning","위치 선정"],["teamwork","팀워크"],
		["vision","시야"],["work_rate","활동량"]
	]},
	{"key":"physical","title":"신체 능력치","fields":[
		["acceleration","순간 속도"],["agility","민첩성"],["balance","균형 감각"],["jumping_reach","점프력"],
		["natural_fitness","타고난 체력"],["pace","주력"],["stamina","지구력"],["strength","몸싸움"]
	]},
	{"key":"goalkeeping","title":"골키퍼 능력치","fields":[
		["aerial_reach","공중 장악"],["command_of_area","페널티 박스 장악"],["communication","수비 조율"],
		["eccentricity","기행"],["handling","볼 핸들링"],["kicking","킥"],["one_on_ones","일대일 방어"],
		["reflexes","반사 신경"],["rushing_out","돌진"],["punching","펀칭"],["throwing","던지기"]
	]}
]

var _profile: Dictionary = {}
var _team: Dictionary = {}

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[PlayerInfo] Career profile missing.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_team = TestDatabase.get_team(str(_profile.get("club_id", "")))
	_build_screen()

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)
	var header := HBoxContainer.new()
	root.add_child(header)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)
	var title := Label.new()
	title.text = "선수 정보"
	title.add_theme_font_size_override("font_size", 30)
	title_box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "나의 선수 프로필과 능력치"
	subtitle.add_theme_color_override("font_color", Color("#a9bdce"))
	title_box.add_child(subtitle)
	var back := Button.new()
	back.text = "뒤로"
	back.custom_minimum_size = Vector2(96, 46)
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
	)
	header.add_child(back)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)
	content.add_child(_build_profile_panel())
	content.add_child(_build_status_panel())
	content.add_child(_build_match_record_panel())
	_build_attribute_panels(content)
	print("[PlayerInfo] PLAYER_INFO_READY native_id=", int(_profile.get("native_id", 0)),
		" attribute_groups=", ATTRIBUTE_GROUPS.size())

func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	return panel

func _make_section_title(text_value: String) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color("#d7b66b"))
	return label

func _build_profile_panel() -> PanelContainer:
	var panel := _make_panel()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	column.add_child(_make_section_title("선수 프로필"))
	var name := Label.new()
	name.text = "%s  #%s" % [str(_profile.get("name", "선수")), str(_profile.get("shirt_number", 10))]
	name.add_theme_font_size_override("font_size", 25)
	column.add_child(name)
	var meta := Label.new()
	meta.text = "%s  ·  %s  ·  %s세" % [
		_position_name(str(_profile.get("position", "FW"))),
		str(_profile.get("role", "역할 미설정")),
		str(_profile.get("age", 18))
	]
	meta.add_theme_color_override("font_color", Color("#a9bdce"))
	column.add_child(meta)
	var club := Label.new()
	club.text = "%s  ·  주발 %s" % [
		str(_team.get("name", _profile.get("club_id", ""))),
		str(_profile.get("preferred_foot", "오른발"))
	]
	column.add_child(club)
	return panel

func _build_status_panel() -> PanelContainer:
	var panel := _make_panel()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	panel.add_child(column)
	column.add_child(_make_section_title("현재 선수 상태"))
	var state := _get_player_state()
	_add_status_meter(column, "컨디션", int(state.get("condition", 9000)))
	_add_status_meter(column, "경기 체력", int(state.get("fitness", 9000)))
	var flags: Array[String] = []
	if bool(state.get("is_injured", false)):
		flags.append("부상 상태")
	if bool(state.get("is_banned", false)):
		flags.append("출전 정지")
	var status := Label.new()
	status.text = " · ".join(flags) if not flags.is_empty() else "현재 부상 및 출전 정지 없음"
	status.add_theme_color_override("font_color", Color("#ff9b86") if not flags.is_empty() else Color("#8fcca9"))
	column.add_child(status)
	return panel

func _get_player_state() -> Dictionary:
	var native_id := int(_profile.get("native_id", 0))
	if native_id <= 0 or not PlayerCareerState.loaded:
		return {"condition":9000,"fitness":9000,"is_injured":false,"is_banned":false}
	return PlayerCareerState.get_player_state_by_native_id(native_id)

func _add_status_meter(parent: VBoxContainer, title_text: String, raw_value: int) -> void:
	var value := clampi(raw_value, 0, 10000)
	var row := HBoxContainer.new()
	parent.add_child(row)
	var title := Label.new()
	title.text = title_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var amount := Label.new()
	amount.text = "%d%%" % roundi(float(value) / 100.0)
	row.add_child(amount)
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 10000
	bar.value = value
	bar.show_percentage = false
	bar.custom_minimum_size.y = 10
	parent.add_child(bar)

func _build_match_record_panel() -> PanelContainer:
	var panel := _make_panel()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	column.add_child(_make_section_title("경기 기록"))
	var native_id := int(_profile.get("native_id", 0))
	var season := PlayerCareerStats.get_player_season_stats(native_id, 2027) if PlayerCareerStats.loaded else {}
	var career := PlayerCareerStats.get_player_career_stats(native_id) if PlayerCareerStats.loaded else {}
	var values := [
		["2027 시즌 출전", int(season.get("matches_played", 0))],
		["2027 시즌 득점", int(season.get("goals", 0))],
		["2027 시즌 도움", int(season.get("assists", 0))],
		["커리어 총 출전", int(career.get("matches_played", 0))],
		["커리어 총 득점", int(career.get("goals", 0))],
		["커리어 총 도움", int(career.get("assists", 0))]
	]
	for item in values:
		var line := Label.new()
		line.text = "%s  ·  %d" % [str(item[0]), int(item[1])]
		column.add_child(line)
	var rating := Label.new()
	rating.text = "평균 평점  ·  %.2f" % float(career.get("average_match_rating", 0.0))
	rating.add_theme_color_override("font_color", Color("#a9bdce"))
	column.add_child(rating)
	if int(career.get("matches_played", 0)) == 0:
		var note := Label.new()
		note.text = "완료된 경기 기록이 아직 없습니다. 실제 경기 결과가 저장되면 자동 집계됩니다."
		note.add_theme_color_override("font_color", Color("#a9bdce"))
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(note)
	return panel

func _build_attribute_panels(parent: VBoxContainer) -> void:
	var attributes: Variant = _profile.get("source_attributes", {})
	if not attributes is Dictionary:
		attributes = {}
	for group_spec in ATTRIBUTE_GROUPS:
		var group_key := str(group_spec.get("key", ""))
		if group_key == "goalkeeping" and str(_profile.get("position", "")) != "GK":
			continue
		var values: Variant = attributes.get(group_key, {})
		if not values is Dictionary or values.is_empty():
			continue
		var panel := _make_panel()
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 6)
		panel.add_child(column)
		column.add_child(_make_section_title(str(group_spec.get("title", group_key))))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 18)
		grid.add_theme_constant_override("v_separation", 5)
		column.add_child(grid)
		for field in group_spec.get("fields", []):
			var key := str(field[0])
			if not values.has(key):
				continue
			var row := HBoxContainer.new()
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(row)
			var label := Label.new()
			label.text = str(field[1])
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.add_theme_font_size_override("font_size", 14)
			row.add_child(label)
			var amount := Label.new()
			amount.text = str(int(values[key]))
			amount.add_theme_font_size_override("font_size", 15)
			amount.add_theme_color_override("font_color", Color("#f0d28b"))
			row.add_child(amount)
		parent.add_child(panel)

func _position_name(position: String) -> String:
	match position:
		"GK": return "골키퍼"
		"DF": return "수비수"
		"MF": return "미드필더"
		_: return "공격수"
