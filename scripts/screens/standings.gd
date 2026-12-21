extends Control
## Read-only league table built only from persisted completed match records.

const SEASON := 2027
const ROW_SCENE: PackedScene = preload("res://scenes/common/cards/standings_team_row.tscn")
const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

@onready var subtitle: Label = $SafeArea/RootLayout/Header/Subtitle
@onready var summary: Label = $SafeArea/RootLayout/SummaryPanel/SummaryContent/SummaryText
@onready var rows_container: VBoxContainer = $SafeArea/RootLayout/ContentScroll/Content/StandingsPanel/StandingsContent/Rows
@onready var empty_label: Label = $SafeArea/RootLayout/ContentScroll/Content/StandingsPanel/StandingsContent/EmptyLabel
@onready var popup: Control = $InfoPopup

var _profile: Dictionary = {}
var _team: Dictionary = {}
var _club_id := ""
var _league := "K1"
var _standings: Array[Dictionary] = []

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[StandingsUI] No career profile; returning to start screen.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_club_id = str(_profile.get("club_id", ""))
	_team = TestDatabase.get_team(_club_id)
	if _team.is_empty():
		push_error("[StandingsUI] Career club missing from canonical DB: " + _club_id)
		subtitle.text = "소속 구단 데이터를 찾을 수 없습니다."
		return
	_league = str(_team.get("league", "K1")).to_upper()
	$BackButton.pressed.connect(_go_back)
	$SettingsButton.pressed.connect(_show_settings)
	_build_table()

func _build_table() -> void:
	_standings = LeagueStandings.get_table(SEASON, _league)
	if not LeagueStandings.load_error.is_empty():
		empty_label.text = LeagueStandings.load_error
		empty_label.visible = true
		summary.text = "순위 데이터를 불러오지 못했습니다."
		return

	var completed_matches := 0
	var user_position := 0
	for row in _standings:
		completed_matches += int(row.get("played", 0))
		if str(row.get("club_id", "")) == _club_id:
			user_position = int(row.get("position", 0))
	completed_matches = int(completed_matches / 2)
	if completed_matches == 0:
		user_position = 0
	subtitle.text = "%d 시즌 · %s 디비전 · 실제 완료 경기 기준" % [SEASON, _league]
	if completed_matches == 0:
		summary.text = "%s  ·  %d개 구단  ·  시즌 시작 전 (완료 경기 없음)" % [_league, _standings.size()]
	else:
		summary.text = "%s  ·  %d개 구단  ·  %d경기 완료  ·  우리 구단 %d위" % [
			_league, _standings.size(), completed_matches, user_position
		]
	empty_label.visible = _standings.is_empty()
	if _standings.is_empty():
		empty_label.text = "순위표를 계산할 구단 데이터가 없습니다."
	for index in range(_standings.size()):
		var row: Dictionary = _standings[index]
		var club_id := str(row.get("club_id", ""))
		var club := TestDatabase.get_team(club_id)
		var emblem := VISUAL_THEME.get_club_emblem(club)
		var item := ROW_SCENE.instantiate()
		rows_container.add_child(item)
		item.call("set_row_data", row, index + 1 if completed_matches > 0 else 0, club_id == _club_id, emblem, index % 2 == 1)
	print("[StandingsUI] LEAGUE_TABLE_READY season=", SEASON,
		" competition=", _league, " clubs=", _standings.size(),
		" completed_matches=", completed_matches, " user_position=", user_position,
		" read_only=true")

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

func _show_settings() -> void:
	popup.call("show_popup", "설정", "게임 설정은 공통 설정 화면에서 제공합니다.", "확인", "", false, false)
