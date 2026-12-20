extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	await get_tree().process_frame
	if not TestDatabase.loaded or not SeasonSchedule.loaded:
		_fail("autoload_not_ready")
		return
	var fixtures := SeasonSchedule.generate_k2_provisional_calendar(2027, "2027-02-27", [10, 20, 30])
	if fixtures.size() != 273:
		_fail("fixture_count expected=273 actual=%d error=%s" % [fixtures.size(), SeasonSchedule.load_error])
		return
	var rounds: Dictionary = {}
	var round_clubs: Dictionary = {}
	var home_counts: Dictionary = {}
	var away_counts: Dictionary = {}
	var pair_counts: Dictionary = {}
	for club_id in TestDatabase.get_team_ids("K2"):
		home_counts[club_id] = 0
		away_counts[club_id] = 0
	for fixture in fixtures:
		var round_number := int(fixture.get("round_number", 0))
		var date := str(fixture.get("date", ""))
		var home_id := str(fixture.get("home_club_id", ""))
		var away_id := str(fixture.get("away_club_id", ""))
		if not SeasonSchedule._is_valid_calendar_date(date) or date.substr(0, 4) != "2027":
			_fail("invalid_or_wrong_year_date=%s" % date)
			return
		if str(fixture.get("date_status", "")) != "provisional" or str(fixture.get("date_basis", "")) != "2025_k2_calendar_reference":
			_fail("missing_provisional_provenance round=%d" % round_number)
			return
		if not rounds.has(round_number):
			rounds[round_number] = {}
			round_clubs[round_number] = {}
		var date_counts: Dictionary = rounds[round_number]
		date_counts[date] = int(date_counts.get(date, 0)) + 1
		var used: Dictionary = round_clubs[round_number]
		if used.has(home_id) or used.has(away_id):
			_fail("duplicate_club_in_round=%d" % round_number)
			return
		used[home_id] = true
		used[away_id] = true
		home_counts[home_id] += 1
		away_counts[away_id] += 1
		var pair := [home_id, away_id]
		pair.sort()
		var key := "%s|%s" % [pair[0], pair[1]]
		pair_counts[key] = int(pair_counts.get(key, 0)) + 1
	if rounds.size() != 39:
		_fail("round_count=%d" % rounds.size())
		return
	var round_saturdays: Array[String] = []
	for round_number in range(1, 40):
		if not rounds.has(round_number):
			_fail("missing_round=%d" % round_number)
			return
		var date_counts: Dictionary = rounds[round_number]
		if round_clubs[round_number].size() != 14 or date_counts.size() != 2:
			_fail("round_structure_failed=%d" % round_number)
			return
		var saturday_count := 0
		var sunday_count := 0
		var saturday_date := ""
		for date in date_counts:
			var unix_time := Time.get_unix_time_from_datetime_string(str(date) + "T00:00:00")
			var info := Time.get_datetime_dict_from_unix_time(unix_time)
			if int(info.weekday) == 6:
				saturday_count = int(date_counts[date])
				saturday_date = str(date)
			elif int(info.weekday) == 0:
				sunday_count = int(date_counts[date])
		if saturday_count != 3 or sunday_count != 4:
			_fail("weekend_distribution_failed round=%d saturday=%d sunday=%d" % [round_number, saturday_count, sunday_count])
			return
		round_saturdays.append(saturday_date)
	for round_index in range(1, 39):
		var previous_unix := Time.get_unix_time_from_datetime_string(round_saturdays[round_index - 1] + "T00:00:00")
		var current_unix := Time.get_unix_time_from_datetime_string(round_saturdays[round_index] + "T00:00:00")
		var gap_days := int((current_unix - previous_unix) / 86400)
		var expected_gap := 14 if round_index in [10, 20, 30] else 7
		if gap_days != expected_gap:
			_fail("round_gap_failed after_round=%d expected=%d actual=%d" % [round_index, expected_gap, gap_days])
			return
	for club_id in home_counts:
		var home_total := int(home_counts[club_id])
		var away_total := int(away_counts[club_id])
		if home_total not in [19, 20] or away_total not in [19, 20] or home_total + away_total != 39:
			_fail("home_away_balance_failed=%s" % club_id)
			return
	if pair_counts.size() != 91:
		_fail("unique_pairs_expected=91 actual=%d" % pair_counts.size())
		return
	for key in pair_counts:
		if int(pair_counts[key]) != 3:
			_fail("pair_meetings_failed=%s" % key)
			return
	print("[K2ScheduleCalendarTest] K2_PROVISIONAL_CALENDAR_OK season=2027 rounds=39 fixtures=273")
	print("[K2ScheduleCalendarTest] K2_WEEKEND_DISTRIBUTION_OK saturday=3 sunday=4 per_round=true")
	print("[K2ScheduleCalendarTest] K2_PLANNED_BREAKS_OK after_rounds=10,20,30 gap_weeks=14_days")
	print("[K2ScheduleCalendarTest] K2_CALENDAR_INTEGRITY_OK home_away=19_or_20 pair_meetings=3 date_status=provisional")
	get_tree().quit(0)

func _fail(reason: String) -> void:
	push_error("[K2ScheduleCalendarTest] FAILED: " + reason)
	get_tree().quit(1)
