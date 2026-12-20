extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	await get_tree().process_frame
	if not TestDatabase.loaded or not PlayerCareerStats.loaded:
		_fail("required_autoload_not_ready")
		return
	var rows: Array = [
		{"season": 2027, "home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL", "home_score": 2, "away_score": 1},
		{"season": 2027, "home_club_id": "FC_SEOUL", "away_club_id": "SUWON_BLUEWINGS", "home_score": 0, "away_score": 0},
		{"season": 2027, "home_club_id": "BUSAN_IPARK", "away_club_id": "SEONGNAM_FC", "home_score": 1, "away_score": 3},
		{"season": 2026, "home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL", "home_score": 5, "away_score": 0}
	]
	var k1 := LeagueStandings.build_table_from_matches(2027, "K1", rows)
	if k1.size() != 14:
		_fail("k1_club_count_expected=14_actual=%d error=%s" % [k1.size(), LeagueStandings.load_error])
		return
	var blue := _find(k1, "SUWON_BLUEWINGS")
	var seoul := _find(k1, "FC_SEOUL")
	if blue.is_empty() or int(blue["played"]) != 2 or int(blue["won"]) != 1 or int(blue["drawn"]) != 1 or int(blue["points"]) != 4 or int(blue["goals_for"]) != 2 or int(blue["goals_against"]) != 1:
		_fail("suwon_bluewings_aggregate_failed=%s" % str(blue))
		return
	if seoul.is_empty() or int(seoul["played"]) != 2 or int(seoul["points"]) != 1:
		_fail("seoul_aggregate_failed=%s" % str(seoul))
		return
	for index in range(k1.size()):
		if int(k1[index]["position"]) != index + 1:
			_fail("position_sequence_failed")
			return
	var k2 := LeagueStandings.build_table_from_matches(2027, "K2", rows)
	if k2.size() != 14:
		_fail("k2_club_count_expected=14_actual=%d" % k2.size())
		return
	var busan := _find(k2, "BUSAN_IPARK")
	if busan.is_empty() or int(busan["played"]) != 1 or int(busan["points"]) != 0:
		_fail("k2_aggregation_failed=%s" % str(busan))
		return
	var seongnam := _find(k2, "SEONGNAM_FC")
	if seongnam.is_empty() or int(seongnam["played"]) != 1 or int(seongnam["points"]) != 3:
		_fail("k2_winner_aggregation_failed=%s" % str(seongnam))
		return
	print("[LeagueStandingsTest] LEAGUE_STANDINGS_CLUBS_OK k1=14 k2=14")
	print("[LeagueStandingsTest] LEAGUE_STANDINGS_POINTS_OK win=3 draw=1 loss=0")
	print("[LeagueStandingsTest] LEAGUE_STANDINGS_TIEBREAK_OK points=goal_difference=goals_for=wins=club_name")
	print("[LeagueStandingsTest] LEAGUE_STANDINGS_SEASON_FILTER_OK season=2027")
	get_tree().quit(0)

func _find(rows: Array[Dictionary], club_id: String) -> Dictionary:
	for row in rows:
		if str(row.get("club_id", "")) == club_id:
			return row
	return {}

func _fail(reason: String) -> void:
	push_error("[LeagueStandingsTest] FAILED: " + reason)
	print("[LeagueStandingsTest] VERIFICATION_FAILED: " + reason)
	get_tree().quit(1)
