extends SceneTree

var _errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var root := get_root()
	var database := root.get_node_or_null("TestDatabase")
	var schedule_data := root.get_node_or_null("SeasonSchedule")
	var stats := root.get_node_or_null("PlayerCareerStats")
	var player_state := root.get_node_or_null("PlayerCareerState")
	var game_state := root.get_node_or_null("GameState")
	_check(database != null and bool(database.get("loaded")), "canonical player/team DB loaded")
	_check(schedule_data != null and bool(schedule_data.get("loaded")), "season schedule loaded")
	_check(stats != null and bool(stats.get("loaded")), "career match stats loaded")
	_check(player_state != null and bool(player_state.get("loaded")), "player career state loaded")
	_check(game_state != null and bool(game_state.get("loaded")), "career date service loaded")
	if schedule_data == null or database == null:
		_finish()
		return
	var fixtures: Array = schedule_data.call("get_fixtures", 2027)
	_check(fixtures.size() == 546, "K1/K2 season has 546 fixtures")

	if not ClassDB.class_exists("OpenFootballRuntime"):
		GDExtensionManager.load_extension("res://fc_sim_native.gdextension")
	_check(ClassDB.class_exists("OpenFootballRuntime"), "native runtime class registered")
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_finish()
		return
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	_check(runtime != null, "native runtime instance created")
	if runtime == null:
		_finish()
		return
	for method_name in ["simulate_fixture_match_data", "simulate_fixture_batch_match_data"]:
		_check(runtime.has_method(method_name), "native method available: " + method_name)
	_check(FixtureMatchRunner.has_method("simulate_until_date"), "date simulation runner available")
	_check(FixtureMatchRunner.configure(runtime), "fixture runner configured")

	# Scene smoke check uses an in-memory profile only; no profile is saved and no match is run.
	CareerProfile.set("profile", {"name":"일정 API 검증 선수", "club_id":"FC_SEOUL", "position":"FW"})
	var packed := load("res://scenes/schedule.tscn") as PackedScene
	_check(packed != null, "schedule scene loads")
	if packed != null:
		var screen := packed.instantiate() as Control
		root.add_child(screen)
		await process_frame
		var shown: Array = screen.get("_fixtures")
		_check(shown.size() == 546, "schedule UI includes all K1/K2 fixtures")
		_check(screen.get_node_or_null("SafeArea/RootLayout/SimulationPanel/SimulateButton") != null, "bottom simulation button exists")
		_check(screen.get_node_or_null("SafeArea/RootLayout/SimulationPanel/SimulationProgress") != null, "progress bar exists")
		screen.queue_free()
	CareerProfile.set("profile", {})
	print("[DateSimulationVerify] simulation_started=false date_advanced=false fixtures_changed=false")

	_finish()

func _check(condition: bool, description: String) -> void:
	if condition:
		print("[DATE_SIMULATION_CHECK_OK] ", description)
	else:
		_errors.append(description)
		push_error("[DATE_SIMULATION_CHECK_FAIL] " + description)

func _finish() -> void:
	if _errors.is_empty():
		print("DATE_SIMULATION_API_VERIFY_OK")
		quit(0)
	else:
		print("DATE_SIMULATION_API_VERIFY_FAILED count=", _errors.size())
		quit(1)
