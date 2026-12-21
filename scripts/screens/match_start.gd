extends Control
## Match kickoff screen driven by incremental Open Football snapshots.

const REQUIRED_LIVE_API := [
	"preview_fixture_lineup",
	"begin_live_fixture",
	"advance_live_fixture",
	"get_live_fixture_snapshot",
	"queue_live_player_action",
	"cancel_live_fixture",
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
var _live_session_id := 0
var _live_accumulator := 0.0
var _pitch_stage: Control
var _live_markers: Dictionary = {}
var _ball_marker: ColorRect
var _score_label: Label
var _clock_label: Label
var _action_row: HBoxContainer
var _action_status_label: Label
var _action_buttons: Dictionary = {}
var _user_native_id := 0


func _ready() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	_fixture_id = SeasonSchedule.selected_fixture_id
	_fixture = SeasonSchedule.get_fixture(_fixture_id)
	if _fixture.is_empty() or not CareerProfile.has_profile():
		_show_error("경기 일정 또는 커리어 프로필을 찾을 수 없습니다.")
		return
	var profile := CareerProfile.get_profile()
	_user_native_id = int(profile.get("native_id", 0))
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
	_pitch_stage = pitch_stage
	_ball_marker = ColorRect.new()
	_ball_marker.color = Color("#f4d35e")
	_ball_marker.size = Vector2(9, 9)
	_ball_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ball_marker.visible = false
	_pitch_stage.add_child(_ball_marker)

	var info_column := VBoxContainer.new()
	info_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_column.add_theme_constant_override("separation", 8)
	preview_row.add_child(info_column)
	_add_team_summary(info_column, home, home_id, "홈팀")
	_add_team_summary(info_column, away, away_id, "원정팀")

	var profile := CareerProfile.get_profile()
	var player_note := Label.new()
	player_note.text = "내 선수\n%s  ·  %s\n경기장 배치: 경기 시작 후 실제 엔진 좌표로 표시" % [
		str(profile.get("name", "선수")),
		_position_name(str(profile.get("position", "FW")))
	]
	player_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	player_note.add_theme_color_override("font_color", Color("#9ed5ae"))
	root.add_child(player_note)

	var engine_note := Label.new()
	engine_note.text = "내 선수가 공을 소유하면 Open Football의 기존 패스·슛·드리블 판정으로 행동을 선택할 수 있습니다."
	engine_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	engine_note.add_theme_font_size_override("font_size", 12)
	engine_note.add_theme_color_override("font_color", Color("#e6c47b"))
	root.add_child(engine_note)

	_score_label = Label.new()
	_score_label.text = "0  -  0"
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_label.add_theme_font_size_override("font_size", 24)
	root.add_child(_score_label)
	_clock_label = Label.new()
	_clock_label.text = "경기 시작 전"
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_clock_label)

	# 경기 중 행동 선택 UI: 실제 공 소유 상태에 따라 아래 버튼을 활성화한다.
	var action_title := Label.new()
	action_title.text = "내 선수 행동"
	action_title.add_theme_color_override("font_color", Color("#d7b66b"))
	root.add_child(action_title)
	_action_row = HBoxContainer.new()
	_action_row.add_theme_constant_override("separation", 8)
	root.add_child(_action_row)
	var action_labels := {"pass": "패스", "shoot": "슛", "dribble": "드리블"}
	for action in ["pass", "shoot", "dribble"]:
		var action_label := str(action_labels.get(action, action))
		var action_button := _make_button(action_label, false, Vector2(0, 48))
		action_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_button.disabled = true
		action_button.pressed.connect(_on_user_action_pressed.bind(action))
		_action_row.add_child(action_button)
		_action_buttons[action] = action_button
	_action_status_label = Label.new()
	_action_status_label.text = "내 선수가 공을 소유하면 행동을 선택할 수 있습니다."
	_action_status_label.add_theme_font_size_override("font_size", 12)
	_action_status_label.add_theme_color_override("font_color", Color("#a9bdce"))
	root.add_child(_action_status_label)

	_status_label = Label.new()
	_status_label.text = "경기 엔진 연결 확인 중..."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status_label)

	_start_button = _make_button("경기 시작", true, Vector2(0, 58))
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.disabled = true
	_start_button.pressed.connect(_on_start_pressed)
	root.add_child(_start_button)


func _render_live_snapshot(snapshot: Dictionary) -> void:
	if _pitch_stage == null:
		return
	var field_width := maxf(float(snapshot.get("field_width", 840.0)), 1.0)
	var field_height := maxf(float(snapshot.get("field_height", 545.0)), 1.0)
	var stage_size := _pitch_stage.size
	if stage_size.x <= 0.0 or stage_size.y <= 0.0:
		return
	var career := CareerProfile.get_profile()
	var user_native_id := int(career.get("native_id", 0))
	var seen: Dictionary = {}
	var players: Variant = snapshot.get("players", [])
	if players is Array:
		for player in players:
			if not player is Dictionary:
				continue
			var player_id := int(player.get("player_id", 0))
			if player_id <= 0:
				continue
			seen[player_id] = true
			var marker: TextureRect = _live_markers.get(player_id) as TextureRect
			if marker == null:
				marker = TextureRect.new()
				marker.size = Vector2(26, 26)
				marker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				marker.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var glyph := Label.new()
				glyph.name = "Glyph"
				glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				glyph.add_theme_font_size_override("font_size", 16)
				glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
				marker.add_child(glyph)
				_pitch_stage.add_child(marker)
				_live_markers[player_id] = marker
			var team_id := int(player.get("team_id", 0))
			var is_user := player_id == user_native_id
			marker.texture = load(PLAYER_RING_TEXTURE) as Texture2D if is_user and ResourceLoader.exists(PLAYER_RING_TEXTURE) else null
			var glyph := marker.get_node("Glyph") as Label
			glyph.text = "◆" if is_user else "●"
			glyph.add_theme_color_override("font_color", Color("#ffd166") if is_user else (Color("#f5f5f5") if team_id == 1 else Color("#74c0fc")))
			marker.tooltip_text = "내 선수" if is_user else ("홈팀" if team_id == 1 else "원정팀")
			marker.visible = bool(player.get("on_pitch", false))
			# Native coordinates are 840 (pitch length) x 545 (pitch width);
			# the portrait pitch artwork displays length vertically.
			var px := clampf(float(player.get("y", 0.0)) / field_height, 0.0, 1.0) * stage_size.x
			var py := clampf(float(player.get("x", 0.0)) / field_width, 0.0, 1.0) * stage_size.y
			marker.position = Vector2(px - 13.0, py - 13.0)
	for marker_id in _live_markers.keys():
		if not seen.has(marker_id):
			(_live_markers[marker_id] as Control).visible = false
	var ball: Variant = snapshot.get("ball", {})
	if ball is Dictionary:
		var bx := clampf(float(ball.get("y", 0.0)) / field_height, 0.0, 1.0) * stage_size.x
		var by := clampf(float(ball.get("x", 0.0)) / field_width, 0.0, 1.0) * stage_size.y
		_ball_marker.position = Vector2(bx - 4.5, by - 4.5)
		_ball_marker.visible = true
	_score_label.text = "%d  -  %d" % [int(snapshot.get("home_score", 0)), int(snapshot.get("away_score", 0))]
	var elapsed_seconds := maxi(0, int(int(snapshot.get("match_clock_ms", 0)) / 1000))
	var minutes := int(elapsed_seconds / 60)
	var seconds := elapsed_seconds % 60
	_clock_label.text = "%s  ·  %02d:%02d" % [str(snapshot.get("period", "경기")), minutes, seconds]
	_update_action_controls(snapshot)


func _update_action_controls(snapshot: Dictionary) -> void:
	var ball: Variant = snapshot.get("ball", {})
	var owner_id: Variant = ball.get("owner_id", 0) if ball is Dictionary else 0
	# JSON may expose the native u32 player ID as an int or float. Compare
	# numeric values so a textual "4294... .0" representation cannot block input.
	var owner_native_id: int = int(owner_id)
	var has_possession: bool = _started and _user_native_id > 0 and owner_native_id == _user_native_id
	var profile := CareerProfile.get_profile()
	var position := str(profile.get("position", "FW"))
	var can_outfield := position == "DF" or position == "MF" or position == "FW"
	var can_dribble := position == "MF" or position == "FW"
	for action_key in _action_buttons.keys():
		var action_name: String = str(action_key)
		var allowed: bool = can_outfield and (action_name != "dribble" or can_dribble)
		var button: Button = _action_buttons[action_key] as Button
		button.disabled = not has_possession or not allowed
	if has_possession:
		_action_status_label.text = "공 소유 중 · 행동을 선택하세요."
	else:
		_action_status_label.text = "내 선수가 공을 소유하면 행동을 선택할 수 있습니다."


func _on_user_action_pressed(action: String) -> void:
	if not _started or _live_session_id <= 0 or _runtime == null or _user_native_id <= 0:
		return
	if not _runtime.has_method("queue_live_player_action"):
		_action_status_label.text = "사용자 행동 API가 준비되지 않았습니다."
		return
	var raw := str(_runtime.call("queue_live_player_action", _live_session_id, _user_native_id, action))
	var response: Variant = JSON.parse_string(raw)
	if response is Dictionary and str(response.get("status", "")) == "LIVE_ACTION_QUEUED":
		for button in _action_buttons.values():
			(button as Button).disabled = true
		var labels := {"pass": "패스", "shoot": "슛", "dribble": "드리블"}
		_action_status_label.text = "%s 명령 전달 · 엔진 판정 대기" % str(labels.get(action, action))
	else:
		var reason := str(response.get("error", raw)) if response is Dictionary else raw
		_action_status_label.text = "행동 요청 거부: " + reason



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
	_status_label.text = "실시간 경기 준비 완료 · 시작 버튼을 누르면 경기가 진행됩니다."
	_start_button.text = "경기 시작"
	_start_button.disabled = false


func _process(delta: float) -> void:
	if not _started or _live_session_id <= 0:
		return
	_live_accumulator += delta
	if _live_accumulator < 0.10:
		return
	_live_accumulator = 0.0
	var advanced := FixtureMatchRunner.advance_live_fixture(_live_session_id, 30)
	if not bool(advanced.get("success", false)):
		var failure_reason := str(advanced.get("error", "unknown"))
		_started = false
		_live_accumulator = 0.0
		_status_label.text = "경기 진행 중단: " + failure_reason
		_start_button.disabled = true
		push_error("[MatchStart] LIVE_ADVANCE_FAILED session=" + str(_live_session_id) + " reason=" + failure_reason)
		return
	var snapshot: Dictionary = advanced.get("snapshot", {})
	_render_live_snapshot(snapshot)
	if bool(snapshot.get("is_finished", false)):
		var finished := FixtureMatchRunner.finish_live_fixture(_fixture_id, _live_session_id)
		if bool(finished.get("success", false)):
			_live_session_id = 0
			_status_label.text = "경기 종료 · 결과와 선수 기록 저장 완료"
			_clock_label.text = "경기 종료"
			_start_button.text = "일정으로 돌아가기"
			_start_button.disabled = false
			_start_button.pressed.disconnect(_on_start_pressed)
			_start_button.pressed.connect(func() -> void:
				get_tree().change_scene_to_file("res://scenes/schedule.tscn")
			)
		else:
			_status_label.text = "경기 결과 저장 실패: " + str(finished.get("error", "unknown"))
			push_error("[MatchStart] LIVE_FINISH_FAILED " + str(finished.get("error", "unknown")))


func _on_start_pressed() -> void:
	if _started or _start_button.disabled or _fixture_id.is_empty():
		return
	for method_name in REQUIRED_LIVE_API:
		if _runtime == null or not _runtime.has_method(method_name):
			_status_label.text = "실시간 경기 API가 준비되지 않아 경기를 시작할 수 없습니다."
			_start_button.disabled = true
			return
	var started := FixtureMatchRunner.begin_live_fixture(_fixture_id)
	if not bool(started.get("success", false)):
		_status_label.text = "경기 시작 실패: " + str(started.get("error", "unknown"))
		push_error("[MatchStart] LIVE_BEGIN_FAILED " + str(started.get("error", "unknown")))
		return
	var snapshot: Dictionary = started.get("snapshot", {})
	_live_session_id = int(snapshot.get("session_id", 0))
	if _live_session_id <= 0:
		_status_label.text = "실시간 세션 ID를 받지 못했습니다."
		return
	_started = true
	_start_button.disabled = true
	_start_button.text = "경기 진행 중..."
	_status_label.text = "실시간 경기 진행 중 · 선수 위치가 갱신됩니다."
	_render_live_snapshot(snapshot)
	print("[MatchStart] LIVE_MATCH_STARTED fixture_id=", _fixture_id,
		" session=", _live_session_id,
		" native_thread=", str(snapshot.get("native_thread_id", "unreported")))


func _exit_tree() -> void:
	if _live_session_id > 0 and _runtime != null and _runtime.has_method("cancel_live_fixture"):
		var raw := str(_runtime.call("cancel_live_fixture", _live_session_id))
		print("[MatchStart] LIVE_MATCH_SCENE_EXIT_CANCEL session=", _live_session_id, " response=", raw)
		_live_session_id = 0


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
