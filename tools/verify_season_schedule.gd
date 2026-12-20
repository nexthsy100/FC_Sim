extends Node

const TEST_FIXTURE_ID := "2027:K1:R01:SUWON_BLUEWINGS:FC_SEOUL"

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	await get_tree().process_frame
	if not TestDatabase.loaded or not SeasonSchedule.loaded:
		_fail("autoload_not_ready")
		return
	var rows: Array = [{
		"competition_id": "K1", "round_number": 1, "date": "2027-03-01",
		"home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL"
	}]
	var document := {
		"schema_version": 1,
		"data_type": "FC_SIM_AUTHORITATIVE_FIXTURES",
		"season": 2027,
		"fixtures": rows
	}
	var invalid_document := document.duplicate(true)
	invalid_document["data_type"] = "UNVERIFIED_FIXTURES"
	if SeasonSchedule.import_schedule_document(invalid_document, false):
		_fail("invalid_data_type_accepted")
		return
	if SeasonSchedule.import_schedule_document(document, false) == false:
		_fail("document_import: " + SeasonSchedule.load_error)
		return
	var fixture := SeasonSchedule.get_fixture(TEST_FIXTURE_ID)
	if fixture.is_empty() or str(fixture.get("status", "")) != "scheduled":
		_fail("fixture_lookup")
		return
	if SeasonSchedule.import_schedule_document(document, false):
		_fail("duplicate_schedule_accepted")
		return
	var invalid_date_rows: Array = [{
		"competition_id": "K1", "round_number": 2, "date": "2027/03/08",
		"home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL"
	}]
	if SeasonSchedule.import_schedule(2027, invalid_date_rows, false):
		_fail("invalid_date_format_accepted")
		return
	var impossible_date_rows: Array = [{
		"competition_id": "K1", "round_number": 2, "date": "2027-02-29",
		"home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL"
	}]
	if SeasonSchedule.import_schedule(2027, impossible_date_rows, false):
		_fail("impossible_calendar_date_accepted")
		return
	var wrong_competition_rows: Array = [{
		"competition_id": "K2", "round_number": 2, "date": "2027-03-08",
		"home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL"
	}]
	if SeasonSchedule.import_schedule(2027, wrong_competition_rows, false):
		_fail("k1_clubs_accepted_in_k2_fixture")
		return
	var valid_leap_day_rows: Array = [{
		"competition_id": "K1", "round_number": 2, "date": "2028-02-29",
		"home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL"
	}]
	if not SeasonSchedule.import_schedule(2028, valid_leap_day_rows, false):
		_fail("valid_leap_day_rejected: " + SeasonSchedule.load_error)
		return
	if not SeasonSchedule.mark_completed(TEST_FIXTURE_ID, false):
		_fail("mark_completed")
		return
	if SeasonSchedule.mark_completed(TEST_FIXTURE_ID, false):
		_fail("duplicate_completion_accepted")
		return
	print("[SeasonScheduleTest] SCHEDULE_DOCUMENT_IMPORT_OK schema=1 invalid_type_rejected=true")
	print("[SeasonScheduleTest] SEASON_SCHEDULE_OK fixture_id=", TEST_FIXTURE_ID)
	print("[SeasonScheduleTest] SCHEDULE_VALIDATION_OK duplicate_import_rejected=true invalid_date_rejected=true impossible_date_rejected=true wrong_division_rejected=true leap_day_accepted=true duplicate_completion_rejected=true")
	get_tree().quit(0)

func _fail(reason: String) -> void:
	push_error("[SeasonScheduleTest] FAILED: " + reason)
	get_tree().quit(1)
