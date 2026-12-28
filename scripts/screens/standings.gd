extends Control
## Read-only league table built only from persisted completed match records.

const SEASON := 2027
const ROW_SCENE: PackedScene = preload("res://scenes/common/cards/standings_team_row.tscn")
const PLAYER_ROW_SCENE: PackedScene = preload("res://scenes/common/cards/player_rank_row.tscn")
const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

@onready var subtitle: Label = $SafeArea/RootLayout/Header/Subtitle
@onready var summary: Label = $SafeArea/RootLayout/SummaryPanel/SummaryContent/SummaryText
@onready var rows_container: VBoxContainer = $SafeArea/RootLayout/ContentScroll/Content/StandingsPanel/StandingsContent/Rows
@onready var empty_label: Label = $SafeArea/RootLayout/ContentScroll/Content/StandingsPanel/StandingsContent/EmptyLabel
@onready var popup: Control = $InfoPopup
@onready var team_panel: Control = $SafeArea/RootLayout/ContentScroll/Content/StandingsPanel
@onready var team_scroll: ScrollContainer = $SafeArea/RootLayout/ContentScroll
@onready var table_heading: Control = $SafeArea/RootLayout/TableHeading
@onready var player_panel: Control = $SafeArea/RootLayout/PlayerRankingPanel
@onready var player_rows: VBoxContainer = $SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/PlayerRowsScroll/PlayerRows
@onready var player_empty: Label = $SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/PlayerEmptyLabel
@onready var player_description: Label = $SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/RankingDescription

var _profile: Dictionary = {}
var _team: Dictionary = {}
var _club_id := ""
var _league := "K1"
var _standings: Array[Dictionary] = []
var _player_rankings: Array[Dictionary] = []
var _active_rank_category := "goals"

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
	$SafeArea/RootLayout/TabBar/TeamTab.pressed.connect(_show_team_tab)
	$SafeArea/RootLayout/TabBar/PlayerTab.pressed.connect(_show_player_tab)
	var category_buttons := {"goals":"GoalsButton","assists":"AssistsButton","appearances":"AppearancesButton","rating":"RatingButton","saves":"SavesButton","minutes":"MinutesButton"}
	for key in category_buttons:
		$SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/CategoryScroll/CategoryBar.get_node(category_buttons[key]).pressed.connect(_select_rank_category.bind(key))
	_build_table()
	_build_player_rankings()
	_select_rank_category("goals")
	_show_team_tab()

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


func _show_team_tab() -> void:
	team_panel.visible = true
	team_scroll.visible = true
	table_heading.visible = true
	player_panel.visible = false
	$SafeArea/RootLayout/TabBar/TeamTab.button_pressed = true
	$SafeArea/RootLayout/TabBar/PlayerTab.button_pressed = false

func _show_player_tab() -> void:
	team_panel.visible = false
	team_scroll.visible = false
	table_heading.visible = false
	player_panel.visible = true
	$SafeArea/RootLayout/TabBar/TeamTab.button_pressed = false
	$SafeArea/RootLayout/TabBar/PlayerTab.button_pressed = true
	_render_player_rankings()

func _select_rank_category(category: String) -> void:
	_active_rank_category = category
	var button_names := {"goals":"GoalsButton","assists":"AssistsButton","appearances":"AppearancesButton","rating":"RatingButton","saves":"SavesButton","minutes":"MinutesButton"}
	for key in button_names:
		$SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/CategoryScroll/CategoryBar.get_node(button_names[key]).button_pressed = key == category
	_render_player_rankings()

func _build_player_rankings() -> void:
	_player_rankings.clear()
	if not PlayerCareerStats.loaded or not TestDatabase.loaded:
		player_empty.text = "선수 경기 기록 또는 구단 DB를 불러오지 못했습니다."
		player_empty.visible = true
		return
	var aggregate: Dictionary = {}
	for match_value in PlayerCareerStats.matches.values():
		if not match_value is Dictionary:
			continue
		var match_record: Dictionary = match_value
		if int(match_record.get("season", 0)) != SEASON:
			continue
		var players: Variant = match_record.get("players", [])
		if not players is Array:
			continue
		for player_value in players:
			if not player_value is Dictionary:
				continue
			var player: Dictionary = player_value
			var club_id := str(player.get("team_club_id", ""))
			var club := TestDatabase.get_team(club_id)
			if club.is_empty() or str(club.get("league", "")).to_upper() != _league:
				continue
			var native_id := int(player.get("native_id", 0))
			if native_id <= 0:
				continue
			var key := str(native_id)
			if not aggregate.has(key):
				aggregate[key] = {"native_id":native_id,"club_id":club_id,"matches":0,"goals":0,"assists":0,"minutes":0,"rating_total":0.0,"rating_count":0,"saves":0}
			var row: Dictionary = aggregate[key]
			if bool(player.get("appeared", false)):
				row["matches"] = int(row.get("matches", 0)) + 1
				row["minutes"] = int(row.get("minutes", 0)) + int(player.get("minutes_played", 0))
				var rating := float(player.get("match_rating", 0.0))
				if rating > 0.0:
					row["rating_total"] = float(row.get("rating_total", 0.0)) + rating
					row["rating_count"] = int(row.get("rating_count", 0)) + 1
			row["goals"] = int(row.get("goals", 0)) + int(player.get("goals", 0))
			row["assists"] = int(row.get("assists", 0)) + int(player.get("assists", 0))
			row["saves"] = int(row.get("saves", 0)) + int(player.get("saves", 0))
			aggregate[key] = row
	for value in aggregate.values():
		var row: Dictionary = value
		if int(row.get("matches", 0)) <= 0:
			continue
		row["average_rating"] = float(row.get("rating_total", 0.0)) / float(row.get("rating_count", 1)) if int(row.get("rating_count", 0)) > 0 else 0.0
		var native_id := int(row.get("native_id", 0))
		var player_data: Dictionary = {}
		for db_player in TestDatabase.players:
			if int(db_player.get("native_id", 0)) == native_id:
				player_data = db_player
				break
		# The career-created player is intentionally not inserted into the immutable
		# TestDatabase roster. Resolve that native ID from the canonical career profile.
		var player_name := ""
		var player_position := ""
		if native_id > 0 and native_id == int(_profile.get("native_id", 0)):
			player_name = str(_profile.get("name", "")).strip_edges()
			player_position = str(_profile.get("position", ""))
			if not player_name.is_empty():
				print("[StandingsUI] CAREER_PLAYER_NAME_RESOLVED native_id=", native_id,
					" name=", player_name, " club_id=", row.get("club_id", ""))
		if player_name.is_empty():
			player_name = str(player_data.get("display_name_ko",
				player_data.get("official_name_ko", player_data.get("name", "")))).strip_edges()
		if player_position.is_empty():
			player_position = str(player_data.get("position", ""))
		if player_name.is_empty():
			player_name = "선수"
			push_warning("[StandingsUI] PLAYER_NAME_UNRESOLVED native_id=" + str(native_id)
				+ " club_id=" + str(row.get("club_id", "")))
		var club_data := TestDatabase.get_team(str(row.get("club_id", "")))
		row["player_name"] = player_name
		row["club_name"] = str(club_data.get("name", row.get("club_id", "")))
		row["position"] = player_position
		_player_rankings.append(row)
	player_empty.visible = _player_rankings.is_empty()

func _render_player_rankings() -> void:
	for child in player_rows.get_children():
		child.queue_free()
	var category_labels := {"goals":"득점 순위","assists":"도움 순위","appearances":"출전 경기 순위","rating":"평균 평점 순위","saves":"골키퍼 선방 순위","minutes":"출전 시간 순위"}
	var field_map := {"goals":"goals","assists":"assists","appearances":"matches","rating":"average_rating","saves":"saves","minutes":"minutes"}
	var field := str(field_map.get(_active_rank_category, "goals"))
	var sorted: Array[Dictionary] = _player_rankings.duplicate(true)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var av := float(a.get(field, 0))
		var bv := float(b.get(field, 0))
		if not is_equal_approx(av, bv):
			return av > bv
		return str(a.get("player_name", "")) < str(b.get("player_name", ""))
	)
	player_description.text = "%d 시즌 · %s · 실제 완료 경기 기록 · %d명" % [SEASON, str(category_labels.get(_active_rank_category, "개인 순위")), sorted.size()]
	var shown := 0
	var current_native_id := int(_profile.get("native_id", 0))
	for row in sorted:
		var value := float(row.get(field, 0))
		if value <= 0.0:
			continue
		var item := PLAYER_ROW_SCENE.instantiate()
		player_rows.add_child(item)
		var club_data := TestDatabase.get_team(str(row.get("club_id", "")))
		var emblem := VISUAL_THEME.get_club_emblem(club_data)
		var value_text := "%.2f" % value if _active_rank_category == "rating" else str(int(value))
		item.call("set_row_data", row, shown + 1, value_text, emblem,
			shown % 2 == 1, int(row.get("native_id", 0)) == current_native_id,
			_active_rank_category)
		shown += 1
		if shown >= 50:
			break
	player_empty.visible = shown == 0
	if shown == 0:
		player_empty.text = "이 항목의 완료 경기 기록이 아직 없습니다."
	print("[StandingsUI] PLAYER_RANKINGS_READY season=", SEASON, " league=", _league, " category=", _active_rank_category, " players=", shown, " read_only=true")

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

func _show_settings() -> void:
	popup.call("show_popup", "설정", "게임 설정은 공통 설정 화면에서 제공합니다.", "확인", "", false, false)
