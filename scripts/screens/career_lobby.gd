extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const CAREER_MENUS := [
	{"id":"training","title":"훈련"},{"id":"skills","title":"스킬 상점"},
	{"id":"records","title":"리그 / 개인 순위"},{"id":"transfer","title":"이적 / 계약"},
	{"id":"economy","title":"선수 자산 / 스폰서"},{"id":"roster","title":"구단 선수단"},
	{"id":"injury","title":"부상 관리"},{"id":"rebirth","title":"은퇴 / 환생"},{"id":"rest","title":"휴식"}
]

@onready var date_subtitle: Label = $SafeArea/RootLayout/Header/DateSubtitle
@onready var portrait: TextureRect = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PortraitSlot
@onready var uniform_overlay: TextureRect = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PortraitSlot/UniformOverlay
@onready var club_emblem: TextureRect = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ClubRow/ClubEmblem
@onready var club_name: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ClubRow/ClubName
@onready var player_name: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/PlayerName
@onready var position_role: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/PositionRole
@onready var number_foot: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/NumberFoot
@onready var condition_meter: ProgressBar = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ConditionMeter
@onready var condition_label: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ConditionLabel
@onready var fitness_meter: ProgressBar = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/FitnessMeter
@onready var fitness_label: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/FitnessLabel
@onready var status_flags: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/StatusFlags
@onready var next_match_info: Label = $SafeArea/RootLayout/ContentScroll/Content/NextMatchPanel/NextMatchContent/NextMatchInfo
@onready var next_match_opponent: Label = $SafeArea/RootLayout/ContentScroll/Content/NextMatchPanel/NextMatchContent/NextMatchOpponent
@onready var prepare_match_button: Button = $SafeArea/RootLayout/ContentScroll/Content/NextMatchPanel/NextMatchContent/PrepareMatchButton
@onready var info_popup: Control = $InfoPopup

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
	_populate_screen()
	$BackButton.pressed.connect(_go_back_to_game_start)
	$SettingsButton.pressed.connect(_show_settings)
	var menu_root := $SafeArea/RootLayout/ContentScroll/Content/MenuGrid
	menu_root.get_node("TrainingButton").pressed.connect(_on_menu_pressed.bind("training"))
	menu_root.get_node("SkillsButton").pressed.connect(_on_menu_pressed.bind("skills"))
	menu_root.get_node("RecordsButton").pressed.connect(_on_menu_pressed.bind("records"))
	menu_root.get_node("TransferButton").pressed.connect(_on_menu_pressed.bind("transfer"))
	menu_root.get_node("EconomyButton").pressed.connect(_on_menu_pressed.bind("economy"))
	menu_root.get_node("RosterButton").pressed.connect(_on_menu_pressed.bind("roster"))
	menu_root.get_node("InjuryButton").pressed.connect(_on_menu_pressed.bind("injury"))
	menu_root.get_node("RebirthButton").pressed.connect(_on_menu_pressed.bind("rebirth"))
	menu_root.get_node("RestButton").pressed.connect(_on_menu_pressed.bind("rest"))
	$SafeArea/RootLayout/BottomNavigation/ScheduleTab.pressed.connect(_on_menu_pressed.bind("schedule"))
	$SafeArea/RootLayout/BottomNavigation/PlayerTab.pressed.connect(_on_menu_pressed.bind("player"))
	$SafeArea/RootLayout/BottomNavigation/CareerTab.pressed.connect(_on_menu_pressed.bind("career"))
	var viewport := get_viewport()
	if viewport and not viewport.size_changed.is_connected(_update_portrait_size):
		viewport.size_changed.connect(_update_portrait_size)
	_update_portrait_size()
	if not portrait.resized.is_connected(_fit_uniform_overlay_to_bottom):
		portrait.resized.connect(_fit_uniform_overlay_to_bottom)
	print("[CareerUI] CAREER_LOBBY_READY name=", _profile.get("name", ""), " menus=", CAREER_MENUS.size(), " bottom_tabs=3 scene_editable=true")

func _populate_screen() -> void:
	_refresh_career_date_label()
	club_name.text = str(_team.get("name", "구단 미확인"))
	club_emblem.texture = VISUAL_THEME.get_club_emblem(_team)
	club_emblem.visible = club_emblem.texture != null
	player_name.text = str(_profile.get("name", "선수"))
	position_role.text = "%s  ·  %s" % [_position_name(str(_profile.get("position", "FW"))), str(_profile.get("role", ""))]
	number_foot.text = "등번호 #%s  ·  주발 %s" % [str(_profile.get("shirt_number", 10)), str(_profile.get("preferred_foot", "오른발"))]
	portrait.texture = _load_profile_photo(str(_profile.get("photo_path", "")))
	uniform_overlay.modulate = _get_player_uniform_color()
	uniform_overlay.visible = portrait.texture != null
	_fit_uniform_overlay_to_bottom()
	var state := _get_career_player_state()
	var condition_value := clampi(int(state.get("condition", 9000)), 0, 10000)
	var fitness_value := clampi(int(state.get("fitness", 9000)), 0, 10000)
	condition_meter.value = condition_value
	condition_label.text = "컨디션 %d%%" % roundi(float(condition_value) / 100.0)
	fitness_meter.value = fitness_value
	fitness_label.text = "경기 체력 %d%%" % roundi(float(fitness_value) / 100.0)
	var flags: Array[String] = []
	if bool(state.get("is_injured", false)): flags.append("부상 상태")
	if bool(state.get("is_banned", false)): flags.append("출전 정지")
	status_flags.text = " · ".join(flags)
	status_flags.visible = not flags.is_empty()
	var fixture := _get_next_fixture()
	prepare_match_button.visible = not fixture.is_empty()
	if fixture.is_empty():
		next_match_info.text = "등록된 다음 경기가 없습니다."
		next_match_opponent.text = "시즌 일정이 등록되면 다음 경기를 이곳에 표시합니다."
	else:
		next_match_info.text = "%s  ·  %s라운드  ·  %s" % [str(fixture.get("date", "날짜 미정")), str(fixture.get("round_number", "-")), "홈" if str(fixture.get("home_club_id", "")) == _club_id else "원정"]
		var opponent_id := str(fixture.get("away_club_id", "")) if str(fixture.get("home_club_id", "")) == _club_id else str(fixture.get("home_club_id", ""))
		var opponent_team := TestDatabase.get_team(opponent_id)
		next_match_opponent.text = "%s  vs  %s" % [str(_team.get("name", _club_id)), str(opponent_team.get("name", opponent_id))]
		if str(fixture.get("status", "scheduled")) == "scheduled":
			prepare_match_button.pressed.connect(func() -> void:
				SeasonSchedule.selected_fixture_id = str(fixture.get("fixture_id", ""))
				get_tree().change_scene_to_file("res://scenes/match_preparation.tscn")
			)
		else:
			prepare_match_button.visible = false

func _show_settings() -> void:
	_show_text_dialog("설정", "FC_Sim 게임 설정\n화면 방향: 세로\n기준 해상도: 1080 × 2340\n\n세부 설정 항목은 순차적으로 연결합니다.")

func _refresh_career_date_label() -> void:
	var current_date := GameState.get_current_date()
	date_subtitle.text = "2027 시즌  ·  %s  ·  현재 날짜 %s" % [str(_team.get("league", "리그 미확인")), current_date.replace("-", ".")]

func _update_portrait_size() -> void:
	if not is_instance_valid(portrait): return
	var width := clampf(get_viewport_rect().size.x * 0.32, 200.0, 340.0)
	portrait.custom_minimum_size = Vector2(width, width * 1.48)
	call_deferred("_fit_uniform_overlay_to_bottom")

func _fit_uniform_overlay_to_bottom() -> void:
	if not is_instance_valid(portrait) or not is_instance_valid(uniform_overlay) or uniform_overlay.texture == null: return
	var texture_size := uniform_overlay.texture.get_size()
	if texture_size.x <= 0.0 or texture_size.y <= 0.0 or portrait.size.x <= 0.0: return
	var fitted_height := portrait.size.x * texture_size.y / texture_size.x
	uniform_overlay.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	uniform_overlay.offset_left = 0.0
	uniform_overlay.offset_right = 0.0
	uniform_overlay.offset_top = -fitted_height
	uniform_overlay.offset_bottom = 0.0

func _get_career_player_state() -> Dictionary:
	var native_id := int(_profile.get("native_id", 0))
	if native_id <= 0 or not PlayerCareerState.loaded:
		return {"condition":9000,"fitness":9000,"is_injured":false,"is_banned":false}
	return PlayerCareerState.get_player_state_by_native_id(native_id)

func _get_player_uniform_color() -> Color:
	return Color.from_string(str(_team.get("primary_color", "#164A9B")).strip_edges(), Color("#164A9B"))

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
	InfoPopup.call("show_popup", dialog_title, message, "확인", "", false, false)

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
