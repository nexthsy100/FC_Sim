extends SceneTree

var _errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var root := get_root()
	var database := root.get_node_or_null("TestDatabase")
	var career_profile := root.get_node_or_null("CareerProfile")
	_check(database != null and bool(database.get("loaded")), "2027 canonical player database loaded")
	_check(career_profile != null, "CareerProfile autoload available")
	if database == null or career_profile == null or not bool(database.get("loaded")):
		_finish()
		return

	var squad: Array = database.call("get_players_for_team", "FC_SEOUL")
	var real_count := 0
	for player in squad:
		if bool(player.get("is_real_player", true)):
			real_count += 1
	_check(real_count > 0, "sample club has real players")

	# In-memory fixture only; never call CareerProfile.create_profile/save_profile.
	career_profile.set("profile", {"name":"씬 검증 선수", "club_id":"FC_SEOUL", "position":"FW"})
	var packed := load("res://scenes/roster.tscn") as PackedScene
	_check(packed != null, "roster scene resource loads")
	if packed == null:
		_finish()
		return
	var screen := packed.instantiate() as Control
	root.add_child(screen)
	await process_frame

	_check(screen.get_node_or_null("SafeArea/RootLayout/Header/ClubRow/ClubName") != null, "club header exists")
	_check(screen.get_node_or_null("SafeArea/RootLayout/SearchInput") != null, "search input is scene-editable")
	_check(screen.get_node_or_null("SafeArea/RootLayout/PositionFilters") != null, "position filters are scene-editable")
	_check(screen.get_node_or_null("SafeArea/RootLayout/RosterScroll/RosterRows") != null, "roster list container exists")
	var rows := screen.get_node_or_null("SafeArea/RootLayout/RosterScroll/RosterRows")
	_check(rows != null and rows.get_child_count() == real_count, "real player rows populated from canonical DB")
	var summary := screen.get_node_or_null("SafeArea/RootLayout/SquadSummary") as Label
	_check(summary != null and summary.text.contains(str(real_count)), "squad count matches real player rows")

	var row_scene := load("res://scenes/common/cards/roster_player_row.tscn") as PackedScene
	_check(row_scene != null, "reusable roster row scene loads")
	var script_text := FileAccess.get_file_as_string("res://scripts/screens/roster.gd")
	_check(not script_text.contains("Button.new()") and not script_text.contains("Label.new()"), "roster UI controls are not built in code")
	_check(not script_text.contains("update_player_roster_data") and not script_text.contains("save_profile") and not script_text.contains("create_profile"), "roster screen does not mutate player or career records")

	screen.queue_free()
	career_profile.set("profile", {})
	_finish()

func _check(condition: bool, description: String) -> void:
	if condition:
		print("[ROSTER_SCENE_CHECK_OK] ", description)
	else:
		_errors.append(description)
		push_error("[ROSTER_SCENE_CHECK_FAIL] " + description)

func _finish() -> void:
	if _errors.is_empty():
		print("ROSTER_SCENE_VERIFY_OK")
		quit(0)
	else:
		print("ROSTER_SCENE_VERIFY_FAILED count=", _errors.size())
		quit(1)
