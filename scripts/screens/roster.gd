extends Control
## Read-only career squad browser. Canonical runtime player records are never edited here.

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const PLAYER_ROW_SCENE: PackedScene = preload("res://scenes/common/cards/roster_player_row.tscn")

const FILTERS := [
	{"id":"ALL","node":"AllFilter","label":"전체"},
	{"id":"GK","node":"GKFilter","label":"GK"},
	{"id":"DF","node":"DFFilter","label":"DF"},
	{"id":"MF","node":"MFFilter","label":"MF"},
	{"id":"FW","node":"FWFilter","label":"FW"}
]

@onready var club_emblem: TextureRect = $SafeArea/RootLayout/Header/ClubRow/ClubEmblem
@onready var club_name: Label = $SafeArea/RootLayout/Header/ClubRow/ClubName
@onready var squad_summary: Label = $SafeArea/RootLayout/SquadSummary
@onready var search_input: LineEdit = $SafeArea/RootLayout/SearchInput
@onready var roster_rows: VBoxContainer = $SafeArea/RootLayout/RosterScroll/RosterRows
@onready var empty_state: Label = $SafeArea/RootLayout/EmptyState
@onready var info_popup: Control = $InfoPopup

var _club_id := ""
var _team: Dictionary = {}
var _all_players: Array[Dictionary] = []
var _active_position := "ALL"

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[Roster] Career profile missing; returning to start.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return

	var profile: Dictionary = CareerProfile.get_profile()
	_club_id = str(profile.get("club_id", ""))
	_team = TestDatabase.get_team(_club_id)
	if _team.is_empty():
		push_error("[Roster] Career club not found in canonical team database: " + _club_id)
		_show_empty_club_state()
		return

	$BackButton.pressed.connect(_go_back)
	$SettingsButton.pressed.connect(_show_settings)
	search_input.text_changed.connect(_refresh_roster)
	_connect_position_filters()

	_all_players.clear()
	for player in TestDatabase.get_players_for_team(_club_id):
		if bool(player.get("is_real_player", true)):
			_all_players.append(player)

	club_name.text = str(_team.get("name", _club_id))
	club_emblem.texture = VISUAL_THEME.get_club_emblem(_team)
	club_emblem.visible = club_emblem.texture != null
	_refresh_roster()
	print("[Roster] ROSTER_SCREEN_READY club_id=", _club_id,
		" real_players=", _all_players.size(), " read_only=true")

func _connect_position_filters() -> void:
	for filter_spec in FILTERS:
		var button := $SafeArea/RootLayout/PositionFilters.get_node(str(filter_spec["node"])) as Button
		button.pressed.connect(_set_position_filter.bind(str(filter_spec["id"])))

func _set_position_filter(position_id: String) -> void:
	_active_position = position_id
	_refresh_roster()

func _refresh_roster(_unused_text: String = "") -> void:
	for child in roster_rows.get_children():
		child.queue_free()

	var query := search_input.text.strip_edges().to_lower()
	var visible_count := 0
	var position_counts := {"GK":0, "DF":0, "MF":0, "FW":0}
	for player in _all_players:
		var position := str(player.get("position", ""))
		if position_counts.has(position):
			position_counts[position] += 1
		if _active_position != "ALL" and position != _active_position:
			continue
		var korean_name := TestDatabase.get_player_display_name(player)
		var english_name := str(player.get("english_name", ""))
		if not query.is_empty() and not korean_name.to_lower().contains(query) and not english_name.to_lower().contains(query):
			continue

		var row := PLAYER_ROW_SCENE.instantiate() as Control
		var jersey_label := row.get_node("Row/JerseyNumber") as Label
		var name_label := row.get_node("Row/PlayerName") as Label
		var position_label := row.get_node("Row/Position") as Label
		jersey_label.text = "#%02d" % int(player.get("shirt_number", 0))
		name_label.text = korean_name
		position_label.text = position
		roster_rows.add_child(row)
		visible_count += 1

	var filter_text := "전체" if _active_position == "ALL" else _active_position
	squad_summary.text = "%s · %d명 표시 / 실제 선수 %d명   |   GK %d · DF %d · MF %d · FW %d" % [
		filter_text, visible_count, _all_players.size(),
		position_counts["GK"], position_counts["DF"], position_counts["MF"], position_counts["FW"]
	]
	empty_state.visible = visible_count == 0

func _show_empty_club_state() -> void:
	club_name.text = "구단 데이터를 찾을 수 없습니다."
	squad_summary.text = "커리어에 저장된 구단 ID: " + _club_id
	empty_state.visible = true

func _show_settings() -> void:
	info_popup.call("show_popup", "설정", "게임 설정은 공통 설정 화면 연결 단계에서 제공됩니다.", "확인", "", false, false)

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
