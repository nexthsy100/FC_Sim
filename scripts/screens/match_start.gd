extends Control
## Match kickoff presentation. Live match start stays locked until the native incremental-session API exists.

const REQUIRED_LIVE_API := [
	"begin_live_fixture",
	"advance_live_fixture",
	"get_live_fixture_snapshot",
	"finish_live_fixture"
]

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const PITCH_TEXTURE := "res://assets/match/pitch/pitch_topdown_68x105.png"
const PLAYER_RING_TEXTURE := "res://assets/match/markers/selected_player_ring.png"

var _fixture: Dictionary = {}
var _fixture_id := ""
var _runtime: Object
var _start_button: Button
var _status_label: Label
var _started := false


func _ready() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	_fixture_id = SeasonSchedule.selected_fixture_id
	_fixture = SeasonSchedule.get_fixture(_fixture_id)
	if _fixture.is_empty() or not CareerProfile.has_profile():
		_show_error("경기 일정 또는 커리어 프로필을 찾을 수 없습니다.")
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
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 9)
	margin.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var back := _make_button("‹", false, Vector2(48, 44))
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/match_preparation.tscn")
	)
	header.add_child(back)
	var title := Label.new()
	title.text = "경기 시작"
	title.add_theme_font_size_override("font_size", 27)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var home_id := str(_fixture.get("home_club_id", ""))
	var away_id := str(_fixture.get("away_club_id", ""))
	var home := TestDatabase.get_team(home_id)
	var away := TestDatabase.get_team(away_id)
	var match_title := Label.new()
	match_title.text = "%s  vs  %s" % [str(home.get("name", home_id)), str(away.get("name", away_id))]
	match_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	match_title.add_theme_font_size_override("font_size", 21)
	root.add_child(match_title)

	var meta := Label.new()
	meta.text = "%s  ·  %d라운드  ·  %s" % [
		str(_fixture.get("competition_id", "")),
		int(_fixture.get("round_number", 0)),
		str(_fixture.get("date", "날짜 미정"))
	]
	meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	meta.add_theme_color_override("font_color", Color("#d7b66b"))
	root.add_child(meta)

	var preview_row := HBoxContainer.new()
	preview_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_row.add_theme_constant_override("separation", 10)
	root.add_child(preview_row)

	var pitch_panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(pitch_panel)
	pitch_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pitch_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_row.add_child(pitch_panel)

	var pitch_stage := Control.new()
	pitch_stage.custom_minimum_size = Vector2(220, 350)
	pitch_panel.add_child(pitch_stage)
	var pitch := TextureRect.new()
	pitch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pitch.texture = load(PITCH_TEXTURE) as Texture2D if ResourceLoader.exists(PITCH_TEXTURE) else null
	pitch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pitch.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pitch_stage.add_child(pitch)
	_add_user_player_marker(pitch_stage)

	var info_column := VBoxContainer.new()
	info_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_column.add_theme_constant_override("separation", 8)
	preview_row.add_child(info_column)
	_add_team_summary(info_column, home, home_id, "홈팀")
	_add_team_summary(info_column, away, away_id, "원정팀")

	var profile := CareerProfile.get_profile()
	var player_note := Label.new()
	player_note.text = "내 선수\n%s  ·  %s\n경기장 배치: 포지션 기반 미리보기" % [
		str(profile.get("name", "선수")),
		_position_name(str(profile.get("position", "FW")))
	]
	player_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	player_note.add_theme_color_override("font_color", Color("#9ed5ae"))
	root.add_child(player_note)

	var engine_note := Label.new()
	engine_note.text = "현재 경기 엔진은 Open Football이 전체 경기를 자동 처리합니다. 사용자 생성 선수의 엔진 선수 ID/출전 슬롯 연결과 경기 중 행동 선택 UI는 아직 연결 전이며, 이 미리보기 위치가 실제 출전을 의미하지는 않습니다."
	engine_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	engine_note.add_theme_font_size_override("font_size", 12)
	engine_note.add_theme_color_override("font_color", Color("#e6c47b"))
	root.add_child(engine_note)

	_status_label = Label.new()
	_status_label.text = "경기 엔진 연결 확인 중..."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status_label)

	_start_button = _make_button("경기 시작", true, Vector2(0, 58))
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.disabled = true
	_start_button.pressed.connect(_on_start_pressed)
	root.add_child(_start_button)


func _add_user_player_marker(stage: Control) -> void:
	var profile := CareerProfile.get_profile()
	var position := str(profile.get("position", "FW"))
	var normalized_y := 0.5
	match position:
		"GK":
			normalized_y = 0.88
		"DF":
			normalized_y = 0.72
		"MF":
			normalized_y = 0.50
		"FW":
			normalized_y = 0.27
	var marker := TextureRect.new()
	marker.texture = load(PLAYER_RING_TEXTURE) as Texture2D if ResourceLoader.exists(PLAYER_RING_TEXTURE) else null
	marker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	marker.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	marker.custom_minimum_size = Vector2(38, 38)
	marker.anchor_left = 0.5
	marker.anchor_right = 0.5
	marker.anchor_top = normalized_y
	marker.anchor_bottom = normalized_y
	marker.offset_left = -19
	marker.offset_right = 19
	marker.offset_top = -19
	marker.offset_bottom = 19
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(marker)
	var marker_label := Label.new()
	marker_label.text = "내 선수"
	marker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marker_label.add_theme_font_size_override("font_size", 12)
	marker_label.add_theme_color_override("font_color", Color("#ffffff"))
	marker_label.anchor_left = 0.5
	marker_label.anchor_right = 0.5
	marker_label.anchor_top = normalized_y
	marker_label.anchor_bottom = normalized_y
	marker_label.offset_left = -50
	marker_label.offset_right = 50
	marker_label.offset_top = 18
	marker_label.offset_bottom = 38
	marker_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(marker_label)


func _add_team_summary(parent: VBoxContainer, team: Dictionary, club_id: String, heading: String) -> void:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	var title := Label.new()
	title.text = heading
	title.add_theme_color_override("font_color", Color("#d7b66b"))
	title.add_theme_font_size_override("font_size", 14)
	column.add_child(title)
	var club := Label.new()
	club.text = str(team.get("name", club_id))
	club.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	club.add_theme_font_size_override("font_size", 16)
	column.add_child(club)
	var players := TestDatabase.get_players_for_team(club_id)
	var count := Label.new()
	count.text = "등록 선수 %d명" % players.size()
	count.add_theme_font_size_override("font_size", 12)
	count.add_theme_color_override("font_color", Color("#a9bdce"))
	column.add_child(count)
	var user_club := str(CareerProfile.get_profile().get("club_id", ""))
	if club_id == user_club:
		var user_hint := Label.new()
		user_hint.text = "커리어 선수 별도 프로필"
		user_hint.add_theme_font_size_override("font_size", 11)
		user_hint.add_theme_color_override("font_color", Color("#9ed5ae"))
		column.add_child(user_hint)


func _configure_runtime() -> void:
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_status_label.text = "네이티브 경기 엔진을 찾을 수 없습니다."
		return
	_runtime = ClassDB.instantiate("OpenFootballRuntime")
	if _runtime == null:
		_status_label.text = "네이티브 경기 엔진 생성에 실패했습니다."
		return
	if not FixtureMatchRunner.configure(_runtime):
		_status_label.text = "경기 엔진 연결에 실패했습니다."
		return
	var missing_api: Array[String] = []
	for method_name in REQUIRED_LIVE_API:
		if not _runtime.has_method(method_name):
			missing_api.append(method_name)
	if not missing_api.is_empty():
		_status_label.text = "실시간 경기 세션 API가 아직 준비되지 않았습니다.\n현재 엔진은 경기를 한 번에 끝까지 처리하므로, 리플레이 방식의 경기는 시작하지 않습니다.\n미구현 API: " + ", ".join(PackedStringArray(missing_api))
		_start_button.text = "실시간 경기 준비 중"
		_start_button.disabled = true
		print("[MatchStart] LIVE_MATCH_LOCKED missing_api=", ",".join(PackedStringArray(missing_api)))
		return
	_status_label.text = "네이티브 실시간 세션 API 확인 완료 · Godot 경기 화면 연결 작업이 남아 있습니다."
	_start_button.text = "실시간 경기 연결 작업 중"
	_start_button.disabled = true


func _on_start_pressed() -> void:
	if _started or _start_button.disabled or _fixture_id.is_empty():
		return
	# Never fall back to simulate_fixture_match_data/play_matchday here.
	# The live session API must be implemented and wired before kickoff.
	for method_name in REQUIRED_LIVE_API:
		if _runtime == null or not _runtime.has_method(method_name):
			_status_label.text = "실시간 경기 API가 준비되지 않아 경기를 시작할 수 없습니다."
			_start_button.disabled = true
			return
	_status_label.text = "실시간 경기 세션 어댑터가 아직 연결되지 않았습니다."
	_start_button.disabled = true
	push_warning("[MatchStart] LIVE_MATCH_ADAPTER_NOT_IMPLEMENTED fixture_id=" + _fixture_id)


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


func _show_error(message: String) -> void:
	var label := Label.new()
	label.text = message
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)
	push_error("[MatchStart] " + message)


func _make_button(label_text: String, primary: bool, minimum_size: Vector2) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = minimum_size
	button.add_theme_font_size_override("font_size", 17)
	VISUAL_THEME.style_career_button(button, primary)
	return button
