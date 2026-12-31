extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	await get_tree().process_frame
	if not TestDatabase.loaded or not SeasonSchedule.loaded:
		_fail("autoload_not_ready")
		return
	var club_ids := TestDatabase.get_team_ids("K2")
	var fixtures: Array = SeasonSchedule.generate_k2_triple_round_robin_pairings(2027)
	if fixtures.size() != 273:
		_fail("fixture_count expected=273 actual=%d error=%s" % [fixtures.size(), SeasonSchedule.load_error])
		return
	if club_ids.size() != 14:
		_fail("club_count expected=14 actual=%d" % club_ids.size())
		return
	var round_clubs: Dictionary = {}
	var appearances: Dictionary = {}
	var home_counts: Dictionary = {}
	var away_counts: Dictionary = {}
	var pair_counts: Dictionary = {}
	var fixture_ids: Dictionary = {}
	for club_id in club_ids:
		appearances[club_id] = 0
		home_counts[club_id] = 0
		away_counts[club_id] = 0
	for fixture in fixtures:
		var round_number := int(fixture.get("round_number", 0))
		var home_id := str(fixture.get("home_club_id", ""))
		var away_id := str(fixture.get("away_club_id", ""))
		var fixture_id := str(fixture.get("fixture_id", ""))
		if round_number < 1 or round_number > 39 or home_id == away_id or not appearances.has(home_id) or not appearances.has(away_id):
			_fail("invalid_fixture round=%d home=%s away=%s" % [round_number, home_id, away_id])
			return
		if str(fixture.get("competition_id", "")) != "K2" or int(fixture.get("season", 0)) != 2027:
			_fail("wrong_competition_or_season=%s" % fixture_id)
			return
		if fixture.has("date"):
			_fail("pairing_generator_must_not_invent_dates")
			return
		if fixture_ids.has(fixture_id):
			_fail("duplicate_fixture_id=%s" % fixture_id)
			return
		fixture_ids[fixture_id] = true
		if not round_clubs.has(round_number):
			round_clubs[round_number] = {}
		var used: Dictionary = round_clubs[round_number]
		if used.has(home_id) or used.has(away_id):
			_fail("club_appears_twice_in_round=%d" % round_number)
			return
		used[home_id] = true
		used[away_id] = true
		appearances[home_id] += 1
		appearances[away_id] += 1
		home_counts[home_id] += 1
		away_counts[away_id] += 1
		var pair_ids := [home_id, away_id]
		pair_ids.sort()
		var pair_key := "%s|%s" % [pair_ids[0], pair_ids[1]]
		pair_counts[pair_key] = int(pair_counts.get(pair_key, 0)) + 1
	if round_clubs.size() != 39:
		_fail("round_count expected=39 actual=%d" % round_clubs.size())
		return
	for round_number in range(1, 40):
		if not round_clubs.has(round_number) or round_clubs[round_number].size() != 14:
			_fail("round_incomplete=%d" % round_number)
			return
	for club_id in club_ids:
		var home_total := int(home_counts[club_id])
		var away_total := int(away_counts[club_id])
		if int(appearances[club_id]) != 39 or home_total not in [19, 20] or away_total not in [19, 20] or home_total + away_total != 39:
			_fail("club_balance_failed=%s appearances=%d home=%d away=%d" % [club_id, appearances[club_id], home_total, away_total])
			return
	if pair_counts.size() != 91:
		_fail("unique_pair_count expected=91 actual=%d" % pair_counts.size())
		return
	for pair_key in pair_counts:
		if int(pair_counts[pair_key]) != 3:
			_fail("pair_meetings_failed=%s count=%d" % [pair_key, pair_counts[pair_key]])
			return
	print("[K2ScheduleFormatTest] K2_TRIPLE_ROUND_ROBIN_OK season=2027 rounds=39 fixtures=273 clubs=14")
	print("[K2ScheduleFormatTest] K2_HOME_AWAY_BALANCE_OK each_club_games=39 home_away=19_or_20 unique_pairs=91 meetings_per_pair=3")
	print("[K2ScheduleFormatTest] K2_ROUND_INTEGRITY_OK seven_matches_per_round=true no_duplicate_club_per_round=true dates_assigned=false")
	get_tree().quit(0)

func _fail(reason: String) -> void:
	push_error("[K2ScheduleFormatTest] FAILED: " + reason)
	get_tree().quit(1)
