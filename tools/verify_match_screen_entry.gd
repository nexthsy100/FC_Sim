extends SceneTree

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var career_profile: Node = root.get_node_or_null("CareerProfile")
	var season_schedule: Node = root.get_node_or_null("SeasonSchedule")
	var test_database: Node = root.get_node_or_null("TestDatabase")
	var game_state: Node = root.get_node_or_null("GameState")
	if career_profile == null or season_schedule == null or test_database == null or game_state == null:
		_fail("AUTOLOADS", "필수 Autoload를 찾지 못했습니다.")
		return
	if not career_profile.has_profile():
		if not _create_isolated_smoke_profile(career_profile, test_database):
			_fail("CAREER_PROFILE_FIXTURE", "격리된 스모크 테스트용 커리어 프로필을 만들지 못했습니다.")
			return
	if not bool(season_schedule.get("loaded")) or (season_schedule.get("fixtures") as Dictionary).is_empty():
		_fail("SEASON_SCHEDULE", "2027 경기 일정이 로드되지 않았습니다.")
		return

	var profile: Dictionary = career_profile.get_profile()
	var club_id := str(profile.get("club_id", ""))
	var career_team: Dictionary = test_database.get_team(club_id)
	if career_team.is_empty():
		_fail("CAREER_TEAM", "커리어 구단 DB 항목이 없습니다: " + club_id)
		return
	var competition_id := str(career_team.get("league", "K1")).to_upper()
	var current_date: String = game_state.get_current_date()
	var candidates: Array[Dictionary] = []
	for value in (season_schedule.get("fixtures") as Dictionary).values():
		if not value is Dictionary:
			continue
		var fixture: Dictionary = value
		if str(fixture.get("status", "scheduled")) != "scheduled":
			continue
		if int(fixture.get("season", 0)) != 2027:
			continue
		if str(fixture.get("competition_id", "")).to_upper() != competition_id:
			continue
		if str(fixture.get("home_club_id", "")) != club_id and str(fixture.get("away_club_id", "")) != club_id:
			continue
		if str(fixture.get("date", "")) < current_date:
			continue
		candidates.append(fixture)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("date", "")) < str(b.get("date", ""))
	)
	if candidates.is_empty():
		_fail("CAREER_FIXTURE", "커리어 구단의 예정된 2027 경기를 찾지 못했습니다.")
		return

	var fixture: Dictionary = candidates[0]
	var fixture_id := str(fixture.get("fixture_id", ""))
	if fixture_id.is_empty():
		_fail("FIXTURE_ID", "fixture_id가 비어 있습니다.")
		return
	season_schedule.set("selected_fixture_id", fixture_id)

	var packed := load("res://scenes/match_start.tscn") as PackedScene
	if packed == null:
		_fail("MATCH_START_SCENE", "match_start.tscn을 불러오지 못했습니다.")
		return
	# Opt in to the screen's read-only native runtime setup while retaining
	# FC_SIM_SAFE_VERIFY=1. The screen has an explicit kickoff guard in this mode.
	OS.set_environment("FC_SIM_MATCH_SCREEN_ENTRY_VERIFY", "1")
	var screen := packed.instantiate()
	root.add_child(screen)
	await process_frame
	await process_frame
	await process_frame
	OS.set_environment("FC_SIM_MATCH_SCREEN_ENTRY_VERIFY", "")

	var error_label := screen.get_node_or_null("ErrorMessage") as Label
	if error_label == null:
		_fail("ERROR_LABEL", "경기 화면 오류 표시 노드를 찾지 못했습니다.")
		screen.queue_free()
		return
	if error_label.visible:
		_fail("MATCH_SCREEN_READY", str(error_label.text))
		screen.queue_free()
		return

	var runtime: Object = screen.get("_runtime")
	if runtime == null:
		_fail("NATIVE_RUNTIME", "경기 화면에서 네이티브 런타임이 생성되지 않았습니다.")
		screen.queue_free()
		return
	var required_api := [
		"preview_fixture_lineup", "begin_live_fixture", "advance_live_fixture",
		"get_live_fixture_snapshot", "queue_live_player_action", "cancel_live_fixture",
		"finish_live_fixture", "update_live_fixture_balance",
		"advance_half_time_movement", "start_second_half"
	]
	var missing: Array[String] = []
	for method_name in required_api:
		if not runtime.has_method(method_name):
			missing.append(method_name)
	if not missing.is_empty():
		_fail("LIVE_API", "실시간 경기 API 누락: " + ", ".join(PackedStringArray(missing)))
		screen.queue_free()
		return

	var markers: Variant = screen.get("_pre_match_markers")
	if not markers is Array or markers.size() != 11:
		_fail("STARTING_ELEVEN_RENDER", "경기 화면 선발 마커가 11개가 아닙니다.")
		screen.queue_free()
		return
	var valid_slots := 0
	for marker in markers:
		if marker is Control and marker.has_meta("pitch_normalized_position"):
			valid_slots += 1
	if valid_slots != 11:
		_fail("POSITION_MAPPING", "포지션 좌표가 연결된 선수가 11명이 아닙니다: %d" % valid_slots)
		screen.queue_free()
		return

	var start_button := screen.get_node_or_null("SafeArea/Content/StartButton") as Button
	var pitch_stage := screen.get_node_or_null("SafeArea/Content/PitchStage") as Control
	var ball_marker := screen.get_node_or_null("SafeArea/Content/PitchStage/BallMarker") as Control
	var clock_label := screen.get_node_or_null("SafeArea/Content/Clock") as Label
	var score_label := screen.get_node_or_null("SafeArea/Content/Score") as Label
	if start_button == null or start_button.disabled:
		_fail("START_BUTTON", "실시간 API와 선발 배치 확인 후 경기 시작 버튼이 활성화되지 않았습니다.")
		screen.queue_free()
		return
	if pitch_stage == null or ball_marker == null or clock_label == null or score_label == null:
		_fail("MATCH_UI_NODES", "경기장/공/시계/점수 표시 노드가 누락되었습니다.")
		screen.queue_free()
		return
	if bool(screen.get("_started")) or int(screen.get("_live_session_id")) != 0:
		_fail("NO_SIMULATION_GUARD", "검증 과정에서 실시간 세션이 생성되거나 경기가 시작됐습니다.")
		screen.queue_free()
		return
	if ball_marker.visible:
		_fail("INITIAL_BALL_STATE", "킥오프 전 공 마커가 표시되어 있습니다.")
		screen.queue_free()
		return
	if clock_label.text != "경기 시작 전" or score_label.text != "0  -  0":
		_fail("INITIAL_MATCH_STATE", "경기 시계 또는 점수 초기값이 예상과 다릅니다.")
		screen.queue_free()
		return

	print("MATCH_SCREEN_ENTRY_OK fixture_id=%s club=%s starters=11 positioned=11 live_api=%d start_button_enabled=true initial_clock=pre_kickoff score=0-0 session_created=false simulation_started=false" % [
		fixture_id, club_id, required_api.size()
	])
	screen.queue_free()
	quit(0)


func _create_isolated_smoke_profile(career_profile: Node, test_database: Node) -> bool:
	# The readiness wrapper sets FC_SIM_SAFE_VERIFY=1. Use a dedicated
	# temporary path regardless, so no real career_profile.json is read or changed.
	var original_save_path := str(career_profile.get("save_path"))
	var temporary_path := "user://fc_sim_match_screen_entry_smoke_profile.json"
	career_profile.set("save_path", temporary_path)
	if FileAccess.file_exists(temporary_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary_path))
	var teams: Array[String] = test_database.get_team_ids("K1")
	if teams.is_empty():
		career_profile.set("save_path", original_save_path)
		return false
	var created := bool(career_profile.create_profile({
		"name": "Runtime Smoke Test",
		"club_id": teams[0],
		"position": "MF",
		"shirt_number": 99,
		"age": 18
	}))
	# Keep the generated profile in memory for the screen test, but remove
	# its temporary file immediately. No career data is persisted.
	if FileAccess.file_exists(temporary_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary_path))
	career_profile.set("save_path", original_save_path)
	if created:
		print("[MATCH_SCREEN_ENTRY] ISOLATED_TEST_PROFILE_READY club=", teams[0], " persisted=false")
	return created


func _fail(stage: String, cause: String) -> void:
	push_error("[MATCH_SCREEN_ENTRY_FAIL] STAGE=%s CAUSE=%s" % [stage, cause])
	quit(1)
