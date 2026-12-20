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
	if not SeasonSchedule.import_schedule(2027, rows, false):
		_fail("schedule_import: " + SeasonSchedule.load_error)
		return
	var fixture := SeasonSchedule.get_fixture(TEST_FIXTURE_ID)
	if fixture.is_empty() or str(fixture.get("status", "")) != "scheduled":
		_fail("fixture_lookup")
		return
	if SeasonSchedule.import_schedule(2027, rows, false):
		_fail("duplicate_schedule_accepted")
		return
	if not SeasonSchedule.mark_completed(TEST_FIXTURE_ID, false):
		_fail("mark_completed")
		return
	if SeasonSchedule.mark_completed(TEST_FIXTURE_ID, false):
		_fail("duplicate_completion_accepted")
		return
	print("[SeasonScheduleTest] SEASON_SCHEDULE_OK fixture_id=", TEST_FIXTURE_ID)
	print("[SeasonScheduleTest] SCHEDULE_VALIDATION_OK duplicate_import_rejected=true duplicate_completion_rejected=true")
	get_tree().quit(0)

func _fail(reason: String) -> void:
	push_error("[SeasonScheduleTest] FAILED: " + reason)
	get_tree().quit(1)
