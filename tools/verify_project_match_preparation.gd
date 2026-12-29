extends SceneTree

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	# SceneTree scripts do not expose project autoloads as compile-time identifiers.
	# Resolve the registered singleton nodes from the SceneTree root at runtime.
	var career_profile: Node = root.get_node_or_null("CareerProfile")
	var season_schedule: Node = root.get_node_or_null("SeasonSchedule")
	var test_database: Node = root.get_node_or_null("TestDatabase")
	var game_state: Node = root.get_node_or_null("GameState")
	if career_profile == null or season_schedule == null or test_database == null or game_state == null:
		_fail("AUTOLOADS", "필수 Autoload를 SceneTree root에서 찾지 못했습니다.")
		return
	if not career_profile.has_profile():
		_fail("CAREER_PROFILE", "실제 커리어 프로필을 찾지 못했습니다.")
		return
	if not bool(season_schedule.get("loaded")) or (season_schedule.get("fixtures") as Dictionary).is_empty():
		_fail("SEASON_SCHEDULE", "시즌 일정이 로드되지 않았거나 비어 있습니다.")
		return

	var profile: Dictionary = career_profile.get_profile()
	var club_id := str(profile.get("club_id", ""))
	var team: Dictionary = test_database.get_team(club_id)
	if team.is_empty():
		_fail("CAREER_TEAM", "커리어 구단이 현재 팀 DB에 없습니다: " + club_id)
		return
	var competition_id := str(team.get("league", "K1")).to_upper()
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
		_fail("CAREER_FIXTURE", "현재 커리어 구단의 예정된 2027 경기 일정을 찾지 못했습니다.")
		return

	var fixture: Dictionary = candidates[0]
	var fixture_id := str(fixture.get("fixture_id", ""))
	if fixture_id.is_empty():
		_fail("FIXTURE_ID", "선택 가능한 일정에 fixture_id가 없습니다.")
		return
	# Set the in-memory selection only. Do not write user://selected_career_fixture.json.
	season_schedule.set("selected_fixture_id", fixture_id)
	# MatchPreparation correctly requires the selected fixture to be today.
	# For this read-only smoke test, advance only the in-memory GameState copy;
	# never call set_current_date() because that persists the user career save.
	var original_game_data: Dictionary = game_state.get("_data").duplicate(true)
	var smoke_game_data: Dictionary = original_game_data.duplicate(true)
	smoke_game_data["current_date"] = str(fixture.get("date", ""))
	game_state.set("_data", smoke_game_data)
	print("[PROJECT_SMOKE] IN_MEMORY_MATCH_DATE_OVERRIDE date=", smoke_game_data["current_date"], " persisted=false")
	var packed := load("res://scenes/match_preparation.tscn") as PackedScene
	if packed == null:
		_fail("MATCH_PREPARATION_SCENE", "match_preparation.tscn을 불러오지 못했습니다.")
		return
	var screen := packed.instantiate()
	root.add_child(screen)
	await process_frame
	await process_frame

	var error_panel := screen.get_node_or_null("ErrorPanel") as PanelContainer
	if error_panel == null:
		_fail("MATCH_PREPARATION_ERROR_PANEL", "경기 준비 화면의 오류 패널을 찾지 못했습니다.")
		screen.queue_free()
		return
	if error_panel.visible:
		var message := str(screen.get_node("ErrorPanel/ErrorColumn/ErrorMessage").text)
		_fail("MATCH_PREPARATION_READY", message)
		screen.queue_free()
		return

	var preview_error := str(screen.get("_preview_error"))
	if not preview_error.is_empty():
		_fail("OPEN_FOOTBALL_LINEUP_PREVIEW", preview_error)
		screen.queue_free()
		return
	var preview: Variant = screen.get("_lineup_preview")
	if not preview is Dictionary:
		_fail("LINEUP_PREVIEW", "선발 미리보기 데이터가 객체가 아닙니다.")
		screen.queue_free()
		return
	var career_team_preview: Variant = preview.get("home", {}) if str(fixture.get("home_club_id", "")) == club_id else preview.get("away", {})
	var starters: Variant = career_team_preview.get("starters", []) if career_team_preview is Dictionary else []
	if not starters is Array or starters.size() != 11:
		_fail("STARTING_ELEVEN", "커리어 구단 선발 명단이 11명이 아닙니다.")
		screen.queue_free()
		return

	var markers_root := screen.get_node_or_null("SafeArea/RootLayout/PitchArea/PitchCanvas/PlayerMarkers")
	if markers_root == null:
		_fail("PITCH_MARKERS", "경기 준비 화면의 선수 배치 영역을 찾지 못했습니다.")
		screen.queue_free()
		return
	var visible_markers := 0
	for marker in markers_root.get_children():
		if marker is Control and marker.visible:
			visible_markers += 1
	if visible_markers != 11:
		_fail("PITCH_MARKERS", "표시된 선발 선수 마커가 11개가 아닙니다: %d" % visible_markers)
		screen.queue_free()
		return

	var start_button := screen.get_node_or_null("StartButton") as Button
	if start_button == null or start_button.disabled:
		_fail("MATCH_START_GATE", "선발 미리보기 후 경기 시작 화면 진입 버튼이 활성화되지 않았습니다.")
		screen.queue_free()
		return

	print("PROJECT_MATCH_PREPARATION_OK fixture_id=%s club=%s starters=11 visible_markers=%d preview_only=true simulation_started=false" % [fixture_id, club_id, visible_markers])
	screen.queue_free()
	quit(0)


func _fail(stage: String, cause: String) -> void:
	push_error("[PROJECT_SMOKE_FAIL] STAGE=%s CAUSE=%s" % [stage, cause])
	quit(1)
