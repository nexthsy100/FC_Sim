extends Control
## Read-only personal season/career records adapted from the original FC records screen.
## Match records come from Open Football results persisted by PlayerCareerStats.
## Training history comes from the separate FC_Sim growth ledger.

const CURRENT_SEASON := 2027
const MAX_MATCH_HISTORY := 10
const MAX_TRAINING_HISTORY := 10

@onready var subtitle: Label = $SafeArea/RootLayout/Header/Subtitle
@onready var player_summary: Label = $SafeArea/RootLayout/ContentScroll/Content/PlayerSummary/PlayerSummaryText
@onready var season_stats: Label = $SafeArea/RootLayout/ContentScroll/Content/SeasonPanel/SeasonContent/SeasonStats
@onready var career_stats: Label = $SafeArea/RootLayout/ContentScroll/Content/CareerPanel/CareerContent/CareerStats
@onready var match_history: Label = $SafeArea/RootLayout/ContentScroll/Content/MatchPanel/MatchContent/MatchHistory
@onready var training_summary: Label = $SafeArea/RootLayout/ContentScroll/Content/TrainingPanel/TrainingContent/TrainingSummary
@onready var training_history: Label = $SafeArea/RootLayout/ContentScroll/Content/TrainingPanel/TrainingContent/TrainingHistory
@onready var popup: Control = $InfoPopup

var _profile: Dictionary = {}
var _native_id := 0
var _club_id := ""

func _ready() -> void:
	if not CareerProfile.has_profile():
		push_warning("[PersonalRecordsUI] No career profile; returning to start screen.")
		get_tree().call_deferred("change_scene_to_file", "res://scenes/game_start.tscn")
		return
	_profile = CareerProfile.get_profile()
	_native_id = int(_profile.get("native_id", 0))
	_club_id = str(_profile.get("club_id", ""))
	$BackButton.pressed.connect(_go_back)
	$SettingsButton.pressed.connect(_show_settings)
	_populate_records()

func _populate_records() -> void:
	var team := TestDatabase.get_team(_club_id)
	var team_name := str(team.get("name", _club_id))
	var player_name := str(_profile.get("name", "선수"))
	subtitle.text = "%d 시즌 · 개인 경기 및 훈련 기록" % CURRENT_SEASON
	player_summary.text = "%s  ·  %s  ·  %s" % [
		player_name, team_name, str(_profile.get("position", ""))
	]
	if _native_id <= 0:
		season_stats.text = "선수 식별 정보가 없어 경기 기록을 조회할 수 없습니다."
		career_stats.text = season_stats.text
		match_history.text = "선수 식별 정보가 없습니다."
		training_summary.text = "훈련 성장 기록을 조회할 수 없습니다."
		training_history.text = "기록 없음"
		return
	if not PlayerCareerStats.loaded:
		season_stats.text = "경기 기록 데이터를 불러오지 못했습니다."
		career_stats.text = season_stats.text
		match_history.text = "경기 기록 서비스가 준비되지 않았습니다."
	else:
		var season := PlayerCareerStats.get_player_season_stats(_native_id, CURRENT_SEASON)
		var career := PlayerCareerStats.get_player_career_stats(_native_id)
		season_stats.text = _format_stats(season)
		career_stats.text = _format_stats(career)
		match_history.text = _build_match_history()
	_populate_training_history()

func _format_stats(stats: Dictionary) -> String:
	return "출전 경기  %d회     출전 시간  %d분\n득점  %d골     도움  %d개\n평균 평점  %.2f     슈팅  %d회 (유효 %d회)\n패스 성공  %d / %d회     키패스  %d회\n태클  %d회     가로채기  %d회\n경고  %d회     퇴장  %d회" % [
		int(stats.get("matches_played", 0)),
		int(stats.get("minutes_played", 0)),
		int(stats.get("goals", 0)),
		int(stats.get("assists", 0)),
		float(stats.get("average_match_rating", 0.0)),
		int(stats.get("shots_total", 0)),
		int(stats.get("shots_on_target", 0)),
		int(stats.get("passes_completed", 0)),
		int(stats.get("passes_attempted", 0)),
		int(stats.get("key_passes", 0)),
		int(stats.get("tackles", 0)),
		int(stats.get("interceptions", 0)),
		int(stats.get("yellow_cards", 0)),
		int(stats.get("red_cards", 0))
	]

func _build_match_history() -> String:
	var entries: Array[Dictionary] = []
	for match_value in PlayerCareerStats.matches.values():
		if not match_value is Dictionary:
			continue
		var match_record: Dictionary = match_value
		var players: Variant = match_record.get("players", [])
		if not players is Array:
			continue
		for player_value in players:
			if not player_value is Dictionary or int(player_value.get("native_id", 0)) != _native_id:
				continue
			var player: Dictionary = player_value
			if not bool(player.get("appeared", false)):
				continue
			var own_club := str(player.get("team_club_id", ""))
			var opponent_id := str(match_record.get("away_club_id", "")) if own_club == str(match_record.get("home_club_id", "")) else str(match_record.get("home_club_id", ""))
			var opponent := TestDatabase.get_team(opponent_id)
			entries.append({
				"season": int(match_record.get("season", 0)),
				"match_id": str(match_record.get("match_id", "")),
				"opponent": str(opponent.get("name", opponent_id)),
				"home_score": int(match_record.get("home_score", 0)),
				"away_score": int(match_record.get("away_score", 0)),
				"minutes": int(player.get("minutes_played", 0)),
				"goals": int(player.get("goals", 0)),
				"assists": int(player.get("assists", 0)),
				"rating": float(player.get("match_rating", 0.0))
			})
			break
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("match_id", "")) > str(b.get("match_id", ""))
	)
	if entries.is_empty():
		return "완료된 실제 경기 기록이 없습니다.\n경기 결과가 정상 저장되면 자동으로 누적됩니다."
	var lines: Array[String] = []
	for index in range(mini(MAX_MATCH_HISTORY, entries.size())):
		var entry: Dictionary = entries[index]
		lines.append("%s 시즌  ·  vs %s  ·  %d-%d\n출전 %d분  ·  평점 %.1f  ·  득점 %d  ·  도움 %d" % [
			str(entry.get("season", CURRENT_SEASON)),
			str(entry.get("opponent", "상대")),
			int(entry.get("home_score", 0)),
			int(entry.get("away_score", 0)),
			int(entry.get("minutes", 0)),
			float(entry.get("rating", 0.0)),
			int(entry.get("goals", 0)),
			int(entry.get("assists", 0))
		])
	return "\n\n".join(lines)

func _populate_training_history() -> void:
	if not PlayerCareerGrowth.loaded:
		training_summary.text = "훈련 성장 데이터를 불러오지 못했습니다."
		training_history.text = "기록을 확인할 수 없습니다."
		return
	var growth := PlayerCareerGrowth.get_growth_state(_native_id)
	var history: Array = growth.get("history", [])
	var total_xp := 0
	var xp: Dictionary = growth.get("attribute_xp", {})
	for value in xp.values():
		total_xp += int(value)
	training_summary.text = "총 훈련 %d회  ·  누적 성장 XP %d" % [
		int(growth.get("training_sessions", history.size())), total_xp
	]
	if history.is_empty():
		training_history.text = "아직 저장된 훈련 기록이 없습니다."
		return
	var lines: Array[String] = []
	var start_index := maxi(0, history.size() - MAX_TRAINING_HISTORY)
	for index in range(history.size() - 1, start_index - 1, -1):
		var entry: Variant = history[index]
		if not entry is Dictionary:
			continue
		var items: Array = entry.get("growth_items", [])
		var gained_xp := 0
		for item in items:
			if item is Dictionary:
				gained_xp += int(item.get("xp", 0))
		var summary: Dictionary = entry.get("summary", {})
		lines.append("%s  ·  성장 XP +%d\n성장 능력치 %d종" % [
			str(entry.get("training_name", "훈련")),
			gained_xp,
			items.size()
		])
	training_history.text = "\n\n".join(lines) if not lines.is_empty() else "훈련 기록이 없습니다."

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")

func _show_settings() -> void:
	popup.call("show_popup", "설정", "게임 설정은 공통 설정 화면에서 제공합니다.", "확인", "", false, false)
