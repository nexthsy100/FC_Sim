extends SceneTree

var _errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var root := get_root()
	var profile_service := root.get_node_or_null("CareerProfile")
	var match_stats := root.get_node_or_null("PlayerCareerStats")
	var growth_service := root.get_node_or_null("PlayerCareerGrowth")
	var database := root.get_node_or_null("TestDatabase")
	_check(profile_service != null and match_stats != null and growth_service != null and database != null,
		"career profile, match stats, growth and canonical database services available")
	if profile_service == null or match_stats == null or growth_service == null or database == null:
		_finish()
		return
	_check(bool(match_stats.get("loaded")), "persisted match records service loaded")
	_check(bool(growth_service.get("loaded")), "career growth ledger loaded")
	_check(bool(database.get("loaded")), "canonical player and club database loaded")
	var previous_profile: Dictionary = profile_service.get("profile").duplicate(true)
	var previous_matches := (match_stats.get("matches") as Dictionary).duplicate(true)
	var previous_growth := (growth_service.get("players") as Dictionary).duplicate(true)
	var native_id := int(previous_profile.get("native_id", 0))
	if native_id <= 0:
		native_id = 1
	profile_service.set("profile", {
		"name": "개인 기록 검증 선수",
		"club_id": "FC_SEOUL",
		"position": "FW",
		"native_id": native_id
	})
	var season_stats: Dictionary = match_stats.call("get_player_season_stats", native_id, 2027)
	var career_stats: Dictionary = match_stats.call("get_player_career_stats", native_id)
	var growth: Dictionary = growth_service.call("get_growth_state", native_id)
	_check(season_stats.has("matches_played") and career_stats.has("goals"),
		"season and career aggregates expose supported match-stat fields")
	_check(growth.has("training_sessions") and growth.has("history"),
		"training history is read from the separate career growth ledger")

	var packed := load("res://scenes/personal_records.tscn") as PackedScene
	_check(packed != null, "scene-editable personal records screen loads")
	if packed != null:
		var screen := packed.instantiate() as Control
		root.add_child(screen)
		await process_frame
		await process_frame
		var season_label := screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/SeasonPanel/SeasonContent/SeasonStats") as Label
		var career_label := screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/CareerPanel/CareerContent/CareerStats") as Label
		var match_label := screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/MatchPanel/MatchContent/MatchHistory") as Label
		var training_label := screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/TrainingPanel/TrainingContent/TrainingHistory") as Label
		_check(season_label != null and career_label != null and match_label != null and training_label != null,
			"season, career, match and training UI labels are editable scene nodes")
		_check(season_label != null and season_label.text.contains("출전") and career_label != null and career_label.text.contains("득점"),
			"season and career summary values populate")
		_check(match_label != null and not match_label.text.is_empty() and training_label != null and not training_label.text.is_empty(),
			"recent match and training history states populate")
		_check(screen.get_node_or_null("FixedBackButton") != null and screen.get_node_or_null("SettingsButton") != null,
			"fixed back and settings controls exist")
		_check(screen.get_node_or_null("InfoPopup") != null, "shared popup scene is reused")
		screen.queue_free()

	var screen_script := FileAccess.get_file_as_string("res://scripts/screens/personal_records.gd")
	_check(not screen_script.contains("Button.new()") and not screen_script.contains("Label.new()")
		and not screen_script.contains("PanelContainer.new()"),
		"personal records controls are not constructed in code")
	_check(not screen_script.contains("simulate_league_matches") and not screen_script.contains("record_match")
		and not screen_script.contains("save_stats") and not screen_script.contains("record_training_session"),
		"personal records screen never simulates matches or writes career data")
	_check((match_stats.get("matches") as Dictionary) == previous_matches,
		"match records remain unchanged")
	_check((growth_service.get("players") as Dictionary) == previous_growth,
		"training growth ledger remains unchanged")
	profile_service.set("profile", previous_profile)
	_check((profile_service.get("profile") as Dictionary) == previous_profile,
		"temporary in-memory profile restored without saving")
	_finish()

func _check(condition: bool, description: String) -> void:
	if condition:
		print("[PERSONAL_RECORDS_CHECK_OK] ", description)
	else:
		_errors.append(description)
		push_error("[PERSONAL_RECORDS_CHECK_FAIL] " + description)

func _finish() -> void:
	if _errors.is_empty():
		print("PERSONAL_RECORDS_SCENE_VERIFY_OK")
		quit(0)
	else:
		print("PERSONAL_RECORDS_SCENE_VERIFY_FAILED count=", _errors.size())
		quit(1)
