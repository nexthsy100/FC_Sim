extends Control

const TACTICS_STORE = preload("res://scripts/systems/match_preparation_tactics.gd")
const MARKER_LAYOUT = preload("res://scripts/systems/player_marker_layout.gd")
const GAME_SETTINGS_SCENE = preload("res://scenes/game_settings.tscn")

var _fixture: Dictionary = {}
var _fixture_id := ""
var _start_button: Button
var _runtime: Object
var _lineup_preview: Dictionary = {}
var _preview_error := ""
var _tactics: Dictionary = {}
var _tactic_controls: Dictionary = {}

@onready var error_panel: PanelContainer = $ErrorPanel
@onready var error_message: Label = $ErrorPanel/ErrorColumn/ErrorMessage
@onready var error_back_button: Button = $ErrorPanel/ErrorColumn/ErrorBackButton
@onready var back_button: Button = $FixedBackButton
@onready var settings_button: Button = $FixedSettingsButton


func _ready() -> void:
	back_button.pressed.connect(_go_back_to_career)
	settings_button.pressed.connect(_show_settings)
	error_back_button.pressed.connect(_go_back_to_career)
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


func _go_back_to_career() -> void:
	print("[MatchPreparation] BACK_TO_CAREER_HOME")
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

func _show_settings() -> void:
	var popup := GAME_SETTINGS_SCENE.instantiate() as PopupPanel
	if popup == null:
		push_error("[MatchPreparation] GAME_SETTINGS_POPUP_INSTANTIATE_FAILED")
		return
	popup.set("balance_editable", false)
	popup.set("balance_lock_message", "경기 준비 단계에서는 밸런스 설정을 변경할 수 없습니다. 커리어 홈에서 변경해 주세요.")
	add_child(popup)
	popup.popup_centered(Vector2i(920, 1600))
	print("[MatchPreparation] SHARED_SETTINGS_POPUP_OPEN balance_editable=false lock_message=true")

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
	var home_id := str(_fixture.get("home_club_id", ""))
	var away_id := str(_fixture.get("away_club_id", ""))
	var home := TestDatabase.get_team(home_id)
	var away := TestDatabase.get_team(away_id)
	$SafeArea/RootLayout/FixturePanel/FixtureColumn/Competition.text = "%s · 2027 시즌 · %d라운드" % [str(_fixture.get("competition_id", "")), int(_fixture.get("round_number", 0))]
	$SafeArea/RootLayout/FixturePanel/FixtureColumn/Date.text = str(_fixture.get("date", "날짜 미정"))
	$SafeArea/RootLayout/FixturePanel/FixtureColumn/Matchup.text = "%s vs %s" % [str(home.get("name", home_id)), str(away.get("name", away_id))]
	$SafeArea/RootLayout/FixturePanel/FixtureColumn/DateStatus.text = "임시 편성 날짜 · 공식 경기 일정 발표 전" if str(_fixture.get("date_status", "")) == "provisional" else "경기 일정"
	var career_club_id := str(CareerProfile.get_profile().get("club_id", ""))
	var career_team_preview: Variant = _lineup_preview.get("home", {}) if career_club_id == home_id else _lineup_preview.get("away", {})
	_add_career_team_pitch($SafeArea/RootLayout/PitchArea, career_team_preview)
	_configure_tactics()
	_start_button = $StartButton
	_start_button.disabled = not _preview_error.is_empty()
	_start_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/match_start.tscn")
	)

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
	var markers_root: Control = parent.get_node("PitchCanvas/PlayerMarkers")
	var marker_nodes := markers_root.get_children()
	if not starters is Array or starters.size() != 11:
		for marker_node in marker_nodes:
			(marker_node as Control).visible = false
		$SafeArea/RootLayout/PitchArea/PitchWarning.visible = true
		return

	# Pitch artwork, lines and all eleven marker controls are authored in the scene.
	parent.custom_minimum_size = Vector2(0, clampf(parent.size.x * 1.42, 680.0, 1120.0))
	parent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.clip_contents = true

	var pitch: Control = parent.get_node("PitchCanvas")
	var board: TextureRect = pitch.get_node("PitchBoard")
	var line_overlay: Control = pitch.get_node("PitchLines")
	line_overlay.configure(board.texture)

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
	for index in range(mini(starters.size(), marker_nodes.size())):
		var starter: Variant = starters[index]
		var marker := marker_nodes[index] as MatchPlayerMarker
		if not starter is Dictionary or marker == null:
			continue
		var slot := str(starter.get("position_slot", ""))
		if not slot_positions.has(slot):
			marker.visible = false
			continue
		marker.configure(starter, slot_positions[slot])
		marker.set_meta("pitch_normalized_position", slot_positions[slot])
	for index in range(starters.size(), marker_nodes.size()):
		(marker_nodes[index] as Control).visible = false

	pitch.resized.connect(_position_pitch_markers.bind(markers_root, board))
	call_deferred("_position_pitch_markers", markers_root, board)
	print("[MatchPreparation] CAREER_TEAM_PITCH_RENDERED formation=", str(team_preview.get("formation", "")),
		" starters=", starters.size(), " scene_authored_markers=true simulation_started=false")

func _configure_tactics() -> void:
	var descriptions := {
		"mentality": ["수비적", "균형", "공격적", "defensive", "balanced", "attacking"],
		"build_up": ["빠른 역습", "균형", "점유 중심", "counter", "balanced", "possession"],
		"pressing": ["낮은 압박", "보통", "강한 압박", "low", "normal", "high"],
		"defensive_line": ["낮게", "보통", "높게", "low", "normal", "high"],
		"width": ["좁게", "보통", "넓게", "narrow", "normal", "wide"],
		"tempo": ["느리게", "보통", "빠르게", "slow", "normal", "fast"]
	}
	for key in ["mentality", "build_up", "pressing", "defensive_line", "width", "tempo"]:
		var option := get_node("SafeArea/RootLayout/TacticsPanel/TacticsColumn/" + key + "Row/" + key) as OptionButton
		option.clear()
		var values: Array = [descriptions[key][3], descriptions[key][4], descriptions[key][5]]
		var labels: Array = [descriptions[key][0], descriptions[key][1], descriptions[key][2]]
		var default_value := "balanced" if key in ["mentality", "build_up"] else "normal"
		for i in range(values.size()):
			option.add_item(str(labels[i]))
			option.set_item_metadata(i, str(values[i]))
			if str(values[i]) == str(_tactics.get(key, default_value)):
				option.select(i)
		option.item_selected.connect(func(index: int) -> void:
			_tactics[key] = str(option.get_item_metadata(index))
			if TACTICS_STORE.save_settings(_tactics):
				print("[MatchPreparation] TACTIC_SAVED key=", key, " value=", _tactics[key])
		)
		_tactic_controls[key] = option

func _show_error(message: String) -> void:
	$SafeArea.visible = false
	$StartButton.visible = false
	error_message.text = message
	error_panel.visible = true
	push_warning("[MatchPreparation] " + message)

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


func _position_pitch_markers(markers: Control, board: TextureRect) -> void:
	if not is_instance_valid(markers) or not is_instance_valid(board):
		return
	var fitted_rect := _fitted_pitch_rect(markers, board.texture)
	if fitted_rect.size.x <= 0.0 or fitted_rect.size.y <= 0.0:
		return
	MARKER_LAYOUT.apply(markers.get_children(), fitted_rect)
