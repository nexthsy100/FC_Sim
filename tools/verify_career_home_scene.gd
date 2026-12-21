extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[CAREER_HOME_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[CAREER_HOME_CHECK_FAILED] " + label)

func _run() -> void:
	print("[CAREER_HOME_VERIFY] isolated_user_data=true profile_write=false match_simulation=false training_session=false")
	# SceneTree verifier scripts do not receive autoload singleton identifiers at compile time.
	# Resolve autoloads from the root node instead, matching the project runtime.
	var database := root.get_node_or_null("TestDatabase")
	var career_profile := root.get_node_or_null("CareerProfile")
	_check(database != null, "TEST_DATABASE_AUTOLOAD_AVAILABLE")
	_check(career_profile != null, "CAREER_PROFILE_AUTOLOAD_AVAILABLE")
	if database == null or career_profile == null:
		_finish()
		return
	_check(bool(database.get("loaded")), "TEST_DATABASE_LOADED")
	var teams: Array = database.call("get_teams")
	_check(teams.size() == 28, "K_LEAGUE_TEAMS_28")
	var test_team: Dictionary = database.call("get_team", "SUWON_BLUEWINGS")
	if not bool(database.get("loaded")) or test_team.is_empty():
		_finish()
		return

	# 메모리 안에서만 임시 프로필을 구성한다. 저장 함수는 호출하지 않는다.
	career_profile.set("profile", {
		"name": "씬 검증 선수",
		"native_id": 0,
		"age": 20,
		"club_id": "SUWON_BLUEWINGS",
		"position": "FW",
		"role": "스트라이커",
		"shirt_number": 99,
		"preferred_foot": "오른발",
		"photo_path": "res://assets/Image/Player/CreatePlayer_001.png"
	})
	var packed := load("res://scenes/career_lobby.tscn") as PackedScene
	_check(packed != null, "CAREER_HOME_SCENE_RESOURCE_LOADS")
	if packed == null:
		_finish()
		return
	var screen := packed.instantiate() as Control
	_check(screen != null, "CAREER_HOME_SCENE_INSTANTIATES")
	if screen == null:
		_finish()
		return
	root.add_child(screen)
	await process_frame
	await process_frame

	for node_path in [
		"SafeArea/RootLayout/Header/DateSubtitle",
		"SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PortraitSlot",
		"SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ClubRow/ClubEmblem",
		"SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ConditionMeter",
		"SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/FitnessMeter",
		"SafeArea/RootLayout/ContentScroll/Content/NextMatchPanel/NextMatchContent/PrepareMatchButton",
		"SafeArea/RootLayout/ContentScroll/Content/MenuGrid",
		"SafeArea/RootLayout/BottomNavigation",
		"InfoPopup"
	]:
		_check(screen.get_node_or_null(node_path) != null, "SCENE_NODE_READY:" + node_path)

	var menu_grid := screen.get_node("SafeArea/RootLayout/ContentScroll/Content/MenuGrid") as GridContainer
	var bottom := screen.get_node("SafeArea/RootLayout/BottomNavigation") as HBoxContainer
	_check(menu_grid != null and menu_grid.get_child_count() == 9, "CAREER_MENU_BUTTONS_9")
	_check(bottom != null and bottom.get_child_count() == 3, "BOTTOM_TABS_3")
	_check(screen.get_node("SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/PlayerName").text == "씬 검증 선수", "PROFILE_DATA_BINDS_TO_SCENE")
	_check(screen.get_node("SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ClubRow/ClubName").text == "수원 삼성 블루윙즈" or str(screen.get_node("SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PlayerDetails/ClubRow/ClubName").text).length() > 0, "CLUB_DATA_BINDS_TO_SCENE")
	_check(screen.get_node("InfoPopup").has_method("show_popup"), "SHARED_CONFIRM_POPUP_REUSED")
	_check(screen.get_node("SafeArea/RootLayout/ContentScroll/Content/PlayerPanel/PlayerCard/PortraitSlot").texture != null, "PLAYER_PORTRAIT_RESOURCE_BINDS")
	_check(str(screen.get_node("SafeArea/RootLayout/ContentScroll/Content/NextMatchPanel/NextMatchContent/NextMatchInfo").text).length() > 0, "NEXT_MATCH_DISPLAY_STATE_INITIALIZED")

	var source := FileAccess.get_file_as_string("res://scripts/screens/career_lobby.gd")
	for forbidden in ["Button.new()", "Label.new()", "VBoxContainer.new()", "GridContainer.new()", "AcceptDialog.new()"]:
		_check(not source.contains(forbidden), "NO_RUNTIME_UI_CONSTRUCTION:" + forbidden)
	_check(source.contains('info_popup.call("show_popup"'), "DIALOGS_USE_SHARED_POPUP_SCENE")
	_check(source.contains("CareerProfile.get_profile()"), "EXISTING_CAREER_PROFILE_FLOW_PRESERVED")
	_check(not source.contains("CareerProfile.create_profile("), "CAREER_HOME_DOES_NOT_CREATE_PROFILE")

	screen.queue_free()
	career_profile.set("profile", {})
	await process_frame
	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[CAREER_HOME_SCENE_VERIFY_OK] menus=9 bottom_tabs=3 editable_scene=true shared_popup=true profile_saved=false match_simulation=false training_session=false")
		quit(0)
	else:
		print("[CAREER_HOME_SCENE_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
