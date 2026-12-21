extends Node

func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	print("[ScheduleImport] START season=2027")

	if not TestDatabase.loaded or not SeasonSchedule.loaded:
		_fail("autoload_not_ready")
		return
	if SeasonSchedule.fixtures.size() == 546:
		var existing_k1 := SeasonSchedule.get_fixtures(2027, "K1")
		var existing_k2 := SeasonSchedule.get_fixtures(2027, "K2")
		if existing_k1.size() == 273 and existing_k2.size() == 273:
			for fixture in existing_k1 + existing_k2:
				var competition := str(fixture.get("competition_id", ""))
				var date_status := str(fixture.get("date_status", ""))
				var round_number := int(fixture.get("round_number", 0))
				if competition not in ["K1", "K2"] or round_number < 1 or round_number > 39:
					_fail("existing_fixture_competition_or_round_invalid=%s" % str(fixture.get("fixture_id", "")))
					return
				if date_status != "provisional":
					_fail("existing_fixture_date_status_invalid=%s status=%s" % [str(fixture.get("fixture_id", "")), date_status])
					return
			print("[ScheduleImport] SCHEDULE_2027_ALREADY_IMPORTED_OK total=546")
			print("[ScheduleImport] K1_PROVISIONAL_SCHEDULE_IMPORTED fixtures=273 rounds=39 verified_existing=true")
			print("[ScheduleImport] K2_PROVISIONAL_SCHEDULE_IMPORTED fixtures=273 rounds=39 verified_existing=true")
			if not FileAccess.file_exists(SeasonSchedule.BUNDLED_SAVE_PATH):
				print("[ScheduleImport] [90%] Exporting existing local schedule into project data...")
				if not SeasonSchedule.export_bundled_schedule():
					_fail("bundled_schedule_export_failed reason=%s" % SeasonSchedule.load_error)
					return
			print("[ScheduleImport] SCHEDULE_2027_IMPORT_OK total=546 date_status=provisional save=local_and_project")
			get_tree().quit(0)
			return
		_fail("existing_546_fixture_schedule_does_not_match_expected_leagues")
		return
	if SeasonSchedule.fixtures.size() != 0:
		_fail("schedule_not_empty existing=%d; refusing to overwrite" % SeasonSchedule.fixtures.size())
		return

	print("[ScheduleImport] [20%] Building K1 provisional calendar...")
	var k1 := SeasonSchedule.generate_k1_provisional_calendar(2027, "2027-02-27", [10, 20, 30])
	if k1.size() != 273:
		_fail("K1_generation_failed count=%d reason=%s" % [k1.size(), SeasonSchedule.load_error])
		return

	print("[ScheduleImport] [40%] Building K2 provisional calendar...")
	var k2 := SeasonSchedule.generate_k2_provisional_calendar(2027, "2027-02-27", [10, 20, 30])
	if k2.size() != 273:
		_fail("K2_generation_failed count=%d reason=%s" % [k2.size(), SeasonSchedule.load_error])
		return

	print("[ScheduleImport] [60%] Combining and validating 546 fixtures...")
	var combined: Array = []
	for fixture in k1:
		combined.append(fixture)
	for fixture in k2:
		combined.append(fixture)
	if combined.size() != 546:
		_fail("combined_count_expected=546 actual=%d" % combined.size())
		return

	var seen: Dictionary = {}
	var round_counts: Dictionary = {}
	for fixture in combined:
		var fixture_id := str(fixture.get("fixture_id", ""))
		var competition := str(fixture.get("competition_id", ""))
		var round_number := int(fixture.get("round_number", 0))
		var date := str(fixture.get("date", ""))
		if fixture_id.is_empty() or seen.has(fixture_id):
			_fail("fixture_id_missing_or_duplicate=%s" % fixture_id)
			return
		seen[fixture_id] = true
		if competition not in ["K1", "K2"] or round_number < 1 or round_number > 39:
			_fail("fixture_competition_or_round_invalid=%s" % fixture_id)
			return
		if not SeasonSchedule._is_valid_calendar_date(date) or date.substr(0, 4) != "2027":
			_fail("fixture_date_invalid=%s" % date)
			return
		if str(fixture.get("date_status", "")) != "provisional":
			_fail("fixture_date_not_marked_provisional=%s" % fixture_id)
			return
		var key := "%s:%02d" % [competition, round_number]
		round_counts[key] = int(round_counts.get(key, 0)) + 1

	if round_counts.size() != 78:
		_fail("round_count_expected=78 actual=%d" % round_counts.size())
		return
	for competition in ["K1", "K2"]:
		for round_number in range(1, 40):
			var key := "%s:%02d" % [competition, round_number]
			if int(round_counts.get(key, 0)) != 7:
				_fail("round_fixture_count_invalid=%s actual=%d" % [key, int(round_counts.get(key, 0))])
				return

	print("[ScheduleImport] [80%] Importing schedule into SeasonSchedule...")
	if not SeasonSchedule.import_schedule(2027, combined, true):
		_fail("schedule_import_failed reason=%s" % SeasonSchedule.load_error)
		return

	var saved_k1 := SeasonSchedule.get_fixtures(2027, "K1")
	var saved_k2 := SeasonSchedule.get_fixtures(2027, "K2")
	if saved_k1.size() != 273 or saved_k2.size() != 273:
		_fail("saved_fixture_count_invalid K1=%d K2=%d" % [saved_k1.size(), saved_k2.size()])
		return
	for fixture in saved_k1 + saved_k2:
		if str(fixture.get("date_status", "")) != "provisional":
			_fail("saved_date_provenance_missing=%s" % str(fixture.get("fixture_id", "")))
			return

	print("[ScheduleImport] K1_PROVISIONAL_SCHEDULE_IMPORTED fixtures=273 rounds=39")
	print("[ScheduleImport] K2_PROVISIONAL_SCHEDULE_IMPORTED fixtures=273 rounds=39")
	print("[ScheduleImport] [90%] Exporting validated schedule into project data...")
	if not SeasonSchedule.export_bundled_schedule():
		_fail("bundled_schedule_export_failed reason=%s" % SeasonSchedule.load_error)
		return
	print("[ScheduleImport] SCHEDULE_2027_IMPORT_OK total=546 date_status=provisional save=local_and_project")
	print("[ScheduleImport] NOTICE: These are planning dates, not official K League fixture dates.")
	get_tree().quit(0)


func _fail(reason: String) -> void:
	push_error("[ScheduleImport] FAILED: " + reason)
	get_tree().quit(1)
