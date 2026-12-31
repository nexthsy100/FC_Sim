extends SceneTree

var _errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var root := get_root()
	var database := root.get_node_or_null("TestDatabase")
	var schedule_data := root.get_node_or_null("SeasonSchedule")
	var career_profile := root.get_node_or_null("CareerProfile")
	var game_state := root.get_node_or_null("GameState")
	_check(database != null and bool(database.get("loaded")), "2027 K League database loaded")
	_check(schedule_data != null and bool(schedule_data.get("loaded")), "authoritative SeasonSchedule loaded")
	_check(career_profile != null and game_state != null, "career and date services available")
	if database == null or schedule_data == null or career_profile == null or game_state == null:
		_finish()
		return

	var expected: Array = schedule_data.call("get_fixtures", 2027, "K1")
	_check(expected.size() == 273, "K1 schedule contains 273 imported fixtures")
	var total_fixtures: Dictionary = schedule_data.get("fixtures")
	_check(total_fixtures.size() == 546, "canonical K1/K2 fixture registry remains 546 records")

	# Temporary in-memory profile only; no create_profile/save_profile calls.
	career_profile.set("profile", {"name":"일정 씬 검증 선수", "club_id":"FC_SEOUL", "position":"FW"})
	var packed := load("res://scenes/schedule.tscn") as PackedScene
	_check(packed != null, "scene-editable schedule scene loads")
	if packed == null:
		_finish()
		return

	var screen := packed.instantiate() as Control
	root.add_child(screen)
	await process_frame
	await process_frame

	_check(screen.get_node_or_null("SafeArea/RootLayout/Header/Subtitle") != null, "schedule header is scene-editable")
	_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/CalendarPanel/CalendarBody/CalendarGrid") != null, "calendar grid is scene-editable")
	_check(screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/SelectedDatePanel/SelectedDateContent/FixtureCards") != null, "selected-date fixture area is scene-editable")
	_check(screen.get_node_or_null("FixedBackButton") != null and screen.get_node_or_null("SettingsButton") != null, "fixed back/settings controls exist")
	_check(screen.get_node_or_null("InfoPopup") != null, "shared popup scene is reused")
	_check(screen.get_node_or_null("SafeArea/RootLayout/SimulationPanel/SimulateButton") != null, "bottom simulation action is scene-editable")
	_check(screen.get_node_or_null("SafeArea/RootLayout/SimulationPanel/SimulationProgress") != null, "simulation progress is scene-editable")

	var displayed: Array = screen.get("_fixtures")
	_check(displayed.size() == 546, "screen displays K1 and K2 fixtures together")
	var summary := screen.get_node_or_null("SafeArea/RootLayout/FixtureSummary") as Label
	_check(summary != null and summary.text.contains("546"), "fixture summary matches authoritative schedule count")
	var month_grid := screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/CalendarPanel/CalendarBody/CalendarGrid") as GridContainer
	_check(month_grid != null and month_grid.get_child_count() >= 28, "calendar month cells are populated")

	var day_scene := load("res://scenes/common/cards/calendar_day_button.tscn") as PackedScene
	var fixture_scene := load("res://scenes/common/cards/schedule_fixture_card.tscn") as PackedScene
	_check(day_scene != null and fixture_scene != null, "reusable calendar day and fixture card scenes load")

	var script_text := FileAccess.get_file_as_string("res://scripts/screens/schedule.gd")
	_check(not script_text.contains("Button.new()"), "primary schedule actions are not constructed in code")
	_check(script_text.contains("func _create_simulation_popup()") and script_text.contains("CanvasLayer.new()"), "runtime-created controls are limited to the simulation progress popup")
	_check(script_text.contains("FixtureMatchRunner.advance_schedule_to_date("), "schedule delegates date progression to the current fixture runner API")
	_check(not script_text.contains("simulate_fixture_match_data"), "schedule screen does not call the native match engine directly")
	_check(script_text.contains("simulate_button.pressed.connect(_on_simulate_pressed)"), "simulation starts only from the visible user action")

	screen.queue_free()
	career_profile.set("profile", {})
	_finish()

func _check(condition: bool, description: String) -> void:
	if condition:
		print("[SCHEDULE_SCENE_CHECK_OK] ", description)
	else:
		_errors.append(description)
		push_error("[SCHEDULE_SCENE_CHECK_FAIL] " + description)

func _finish() -> void:
	if _errors.is_empty():
		print("SCHEDULE_SCENE_VERIFY_OK")
		quit(0)
	else:
		print("SCHEDULE_SCENE_VERIFY_FAILED count=", _errors.size())
		quit(1)
