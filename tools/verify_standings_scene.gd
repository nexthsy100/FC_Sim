extends SceneTree

var _errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var root := get_root()
	var database := root.get_node_or_null("TestDatabase")
	var profile_service := root.get_node_or_null("CareerProfile")
	var match_stats := root.get_node_or_null("PlayerCareerStats")
	var schedule := root.get_node_or_null("SeasonSchedule")
	var standings_service := root.get_node_or_null("LeagueStandings")
	_check(database != null and bool(database.get("loaded")), "canonical K League database loaded")
	_check(profile_service != null and match_stats != null and schedule != null and standings_service != null, "career, match, schedule and standings services available")
	if database == null or profile_service == null or match_stats == null or schedule == null or standings_service == null:
		_finish()
		return

	var k1_ids: Array = database.call("get_team_ids", "K1")
	var k2_ids: Array = database.call("get_team_ids", "K2")
	_check(k1_ids.size() == 14 and k2_ids.size() == 14, "2027 league divisions contain 14 clubs each")
	var previous_profile: Dictionary = profile_service.get("profile").duplicate(true)
	var previous_match_count := (match_stats.get("matches") as Dictionary).size()
	var previous_fixture_count := (schedule.get("fixtures") as Dictionary).size()
	var previous_team: Dictionary = database.call("get_team", "FC_SEOUL")
	_check(not previous_team.is_empty(), "sample K1 club exists in canonical database")

	# Set a temporary in-memory career profile only; never call create_profile/save_profile.
	profile_service.set("profile", {"name":"순위 씬 검증 선수", "club_id":"FC_SEOUL", "position":"FW"})
	var rows: Array = standings_service.call("get_table", 2027, "K1")
	_check(rows.size() == 14, "standings adapter returns all 14 K1 clubs")
	var valid_positions := true
	var current_club_found := false
	for index in range(rows.size()):
		var row: Dictionary = rows[index]
		if int(row.get("position", 0)) != index + 1:
			valid_positions = false
		if str(row.get("club_id", "")) == "FC_SEOUL":
			current_club_found = true
	_check(valid_positions, "standings are ranked consecutively by the canonical tie-break order")
	_check(current_club_found, "user club is present in the K1 standings")

	var packed := load("res://scenes/standings.tscn") as PackedScene
	_check(packed != null, "scene-editable standings screen loads")
	if packed != null:
		var screen := packed.instantiate() as Control
		root.add_child(screen)
		await process_frame
		await process_frame
		var row_container := screen.get_node_or_null("SafeArea/RootLayout/ContentScroll/Content/StandingsPanel/StandingsContent/Rows") as VBoxContainer
		_check(row_container != null, "scene-editable standings row container exists")
		_check(row_container != null and row_container.get_child_count() == 14, "all 14 clubs populate reusable standings row scenes")
		if row_container != null and row_container.get_child_count() == 14:
			var first_row := row_container.get_child(0)
			var rank_label := first_row.get_node_or_null("Content/TopLine/Rank") as Label
			var club_label := first_row.get_node_or_null("Content/TopLine/ClubName") as Label
			var points_label := first_row.get_node_or_null("Content/TopLine/Points") as Label
			var stats_label := first_row.get_node_or_null("Content/StatsLine") as Label
			_check(rank_label != null and club_label != null and points_label != null and stats_label != null, "standings row labels are initialized")
			_check(rank_label != null and rank_label.text == "—" and club_label != null and not club_label.text.is_empty() and points_label != null and points_label.text == "0점", "unplayed-season row values render correctly")
		_check(screen.get_node_or_null("FixedBackButton") != null and screen.get_node_or_null("SettingsButton") != null, "fixed back/settings controls exist")
		_check(screen.get_node_or_null("SafeArea/RootLayout/TabBar/TeamTab") != null and screen.get_node_or_null("SafeArea/RootLayout/TabBar/PlayerTab") != null, "team and personal ranking tabs are scene controls")
		_check(screen.get_node_or_null("SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/CategoryScroll/CategoryBar/GoalsButton") != null, "personal ranking categories are scene-editable")
		_check(screen.get_node_or_null("SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/PlayerRowsScroll/PlayerRows") != null, "personal ranking list is scene-editable")
		_check(screen.get_node_or_null("SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/PlayerListHeader") != null, "personal ranking column header exists")
		_check(screen.get_node_or_null("SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/PlayerRowsScroll/PlayerRows") != null and screen.get_node_or_null("SafeArea/RootLayout/PlayerRankingPanel/PlayerRankingContent/PlayerEmptyLabel") != null, "player ranking list and empty state are available")
		screen.call("_show_player_tab")
		await process_frame
		_check(screen.get_node("SafeArea/RootLayout/PlayerRankingPanel").visible and not screen.get_node("SafeArea/RootLayout/ContentScroll").visible, "personal ranking tab switches to its own content")
		screen.call("_select_rank_category", "assists")
		await process_frame
		_check(screen.get_node_or_null("InfoPopup") != null, "shared popup scene is reused")
		var summary := screen.get_node_or_null("SafeArea/RootLayout/SummaryPanel/SummaryContent/SummaryText") as Label
		_check(summary != null and summary.text.contains("K1") and summary.text.contains("14개 구단"), "league and club summary are populated")
		screen.queue_free()

	var row_scene := load("res://scenes/common/cards/standings_team_row.tscn") as PackedScene
	var player_row_scene := load("res://scenes/common/cards/player_rank_row.tscn") as PackedScene
	_check(player_row_scene != null, "team-table styled personal ranking row scene loads")
	if player_row_scene != null:
		var player_row := player_row_scene.instantiate()
		_check(player_row.get_node_or_null("Content/TopLine/Rank") != null
			and player_row.get_node_or_null("Content/TopLine/Emblem") != null
			and player_row.get_node_or_null("Content/TopLine/PlayerName") != null
			and player_row.get_node_or_null("Content/TopLine/Value") != null
			and player_row.get_node_or_null("Content/StatsLine") != null,
			"personal ranking row matches the two-line team standings layout")
		player_row.free()
	_check(FileAccess.file_exists("res://scripts/ui/player_rank_row.gd"), "personal ranking row presentation is scene-script separated")
	_check(row_scene != null, "reusable standings team row scene loads")
	var screen_script := FileAccess.get_file_as_string("res://scripts/screens/standings.gd")
	_check(not screen_script.contains("Button.new()") and not screen_script.contains("Label.new()") and not screen_script.contains("PanelContainer.new()") and not screen_script.contains("Button.new()") and not screen_script.contains("Button.new()"), "standings controls are not constructed in code")
	_check(not screen_script.contains("simulate_league_matches") and not screen_script.contains("mark_completed") and not screen_script.contains("record_match") and not screen_script.contains("save_stats"), "standings screen never simulates matches or changes records")

	_check((match_stats.get("matches") as Dictionary).size() == previous_match_count, "match records remain unchanged")
	_check((schedule.get("fixtures") as Dictionary).size() == previous_fixture_count, "season fixtures remain unchanged")
	profile_service.set("profile", previous_profile)
	_check((profile_service.get("profile") as Dictionary) == previous_profile, "temporary in-memory profile restored without saving")
	_finish()

func _check(condition: bool, description: String) -> void:
	if condition:
		print("[STANDINGS_SCENE_CHECK_OK] ", description)
	else:
		_errors.append(description)
		push_error("[STANDINGS_SCENE_CHECK_FAIL] " + description)

func _finish() -> void:
	if _errors.is_empty():
		print("STANDINGS_SCENE_VERIFY_OK")
		quit(0)
	else:
		print("STANDINGS_SCENE_VERIFY_FAILED count=", _errors.size())
		quit(1)
