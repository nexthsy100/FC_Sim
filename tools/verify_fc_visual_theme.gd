extends SceneTree

const REQUIRED_ASSETS := [
	"res://assets/ui/GameStart/Gamestart_BG_01.png",
	"res://assets/ui/Sample/Sample_BG.png",
	"res://assets/ui/buttons/button_001.png",
	"res://assets/ui/buttons/button_primary.png",
	"res://assets/ui/buttons/button_default.png",
	"res://assets/ui/panels/panel_default.png",
	"res://assets/Image/Player/uniform_001.png",
	"res://assets/Image/Player/CreatePlayer_001.png",
	"res://assets/Image/Emblem/kleague_K00.png",
	"res://assets/Mesh/Object/FreeKick_Mannequin_01/FreeKick_Mannequin_01.fbx",
	"res://assets/Mesh/Object/FreeKick_Mannequin_01/FreeKick_Mannequin_01_Mat.tres",
	"res://assets/Mesh/Object/FreeKick_Mannequin_01/mesh_Default_albedo.png",
	"res://assets/Mesh/Object/FreeKick_Mannequin_01/mesh_Default_normal.png",
	"res://assets/Mesh/Object/FreeKick_Mannequin_01/mesh_Default_orm.png",
	"res://assets/match/pitch/pitch_topdown_68x105.png",
	"res://assets/match/markers/selected_player_ring.png",
	"res://assets/ui/GamePlay/Soccer_Tactics_Board.png"
]
const REQUIRED_SCRIPTS := [
	"res://scripts/ui/fc_visual_theme.gd",
	"res://scripts/screens/game_start.gd",
	"res://scripts/screens/player_creation.gd",
	"res://scripts/screens/career_lobby.gd",
	"res://scripts/screens/player_info.gd",
	"res://scripts/screens/schedule.gd",
	"res://scripts/screens/match_preparation.gd",
	"res://scripts/screens/match_start.gd",
	"res://scripts/systems/fixture_match_runner.gd",
	"res://scripts/systems/player_career_stats.gd",
	"res://scripts/systems/test_database.gd",
	"res://scripts/systems/career_profile.gd",
	"res://scripts/systems/player_career_state.gd"
]
const REQUIRED_SCENES := [
	"res://scenes/game_start.tscn",
	"res://scenes/player_creation.tscn",
	"res://scenes/career_lobby.tscn",
	"res://scenes/player_info.tscn",
	"res://scenes/schedule.tscn",
	"res://scenes/match_preparation.tscn",
	"res://scenes/match_start.tscn"
]

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for path in REQUIRED_ASSETS:
		if not ResourceLoader.exists(path) or load(path) == null:
			push_error("FC_VISUAL_THEME_FAIL missing_or_unloadable_asset=" + path)
			quit(1)
			return
	for path in REQUIRED_SCRIPTS:
		var loaded_script: Variant = load(path)
		if loaded_script == null or (loaded_script is GDScript and not loaded_script.can_instantiate()):
			push_error("FC_VISUAL_THEME_FAIL script_load_or_parse=" + path)
			quit(1)
			return
	for path in REQUIRED_SCENES:
		if load(path) == null:
			push_error("FC_VISUAL_THEME_FAIL scene_load=" + path)
			quit(1)
			return
	var career_source := FileAccess.get_file_as_string("res://scripts/screens/career_lobby.gd")
	var required_menu_ids := ["training", "skills", "records", "transfer", "economy", "roster", "injury", "rebirth", "rest"]
	for menu_id in required_menu_ids:
		if not career_source.contains('"id": "' + menu_id + '"'):
			push_error("FC_VISUAL_THEME_FAIL career_menu_missing=" + menu_id)
			quit(1)
			return
	var required_tabs := [
		'_add_bottom_tab(bottom, "일정", "schedule")',
		'_add_bottom_tab(bottom, "선수", "player")',
		'_add_bottom_tab(bottom, "커리어", "career")'
	]
	for tab_source in required_tabs:
		if not career_source.contains(tab_source):
			push_error("FC_VISUAL_THEME_FAIL career_bottom_tab_missing=" + tab_source)
			quit(1)
			return
	var theme_source := FileAccess.get_file_as_string("res://scripts/ui/fc_visual_theme.gd")
	for feature in [
		"static func apply_screen_chrome(",
		"FixedScreenChrome",
		"FixedBackButton",
		"FixedSettingsButton",
		"Control.PRESET_TOP_LEFT",
		"Control.PRESET_TOP_RIGHT",
		"static func show_settings_dialog("
	]:
		if not theme_source.contains(feature):
			push_error("FC_VISUAL_THEME_FAIL fixed_screen_chrome_feature_missing=" + feature)
			quit(1)
			return
	var chrome_screens := [
		["res://scripts/screens/game_start.gd", "VISUAL_THEME.apply_screen_chrome(self, Callable(), false)"],
		["res://scripts/screens/player_creation.gd", 'VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_game_start"), true)'],
		["res://scripts/screens/career_lobby.gd", 'VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_game_start"), true)'],
		["res://scripts/screens/player_info.gd", 'VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_career"), true)'],
		["res://scripts/screens/schedule.gd", 'VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_career"), true)'],
		["res://scripts/screens/match_preparation.gd", 'VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_schedule"), true)'],
		["res://scripts/screens/match_start.gd", 'VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back_to_preparation"), true)']
	]
	for screen_spec in chrome_screens:
		var screen_source := FileAccess.get_file_as_string(str(screen_spec[0]))
		if not screen_source.contains(str(screen_spec[1])):
			push_error("FC_VISUAL_THEME_FAIL fixed_screen_chrome_not_attached=" + str(screen_spec[0]))
			quit(1)
			return
		if str(screen_spec[0]) != "res://scripts/screens/game_start.gd" and not screen_source.contains('margin_top", 78)'):
			push_error("FC_VISUAL_THEME_FAIL fixed_top_safe_margin_missing=" + str(screen_spec[0]))
			quit(1)
			return
	var schedule_source := FileAccess.get_file_as_string("res://scripts/screens/schedule.gd")
	var required_schedule_features := [
		"SeasonSchedule.get_fixtures(SEASON, _competition_id)",
		"_fixtures_by_date",
		"PlayerCareerStats.get_match_record(fixture_id)",
		"_on_day_selected.bind(date)"
	]
	for feature in required_schedule_features:
		if not schedule_source.contains(feature):
			push_error("FC_VISUAL_THEME_FAIL schedule_feature_missing=" + feature)
			quit(1)
			return
	if not career_source.contains('get_tree().change_scene_to_file("res://scenes/schedule.tscn")'):
		push_error("FC_VISUAL_THEME_FAIL career_schedule_navigation_missing")
		quit(1)
		return
	if not schedule_source.contains('_open_match_preparation.bind(fixture_id)'):
		push_error("FC_VISUAL_THEME_FAIL schedule_match_preparation_entry_missing")
		quit(1)
		return
	var preparation_source := FileAccess.get_file_as_string("res://scripts/screens/match_preparation.gd")
	if not preparation_source.contains('res://scenes/match_start.tscn') or not preparation_source.contains("SeasonSchedule.selected_fixture_id"):
		push_error("FC_VISUAL_THEME_FAIL match_preparation_to_start_navigation_missing")
		quit(1)
		return
	var preparation_pitch_features := [
		"func _add_career_team_pitch(",
		"Soccer_Tactics_Board.png",
		"TextureRect.STRETCH_KEEP_ASPECT_CENTERED",
		"board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)",
		"Control.SIZE_EXPAND_FILL",
		"position_slot",
		"ForwardRight",
		"AttackingMidfielderCenter",
		"CAREER_TEAM_PITCH_RENDERED",
		"board_layout=direct_full_rect fullscreen_area=true",
		"func _position_pitch_markers(",
		"starters.size() != 11"
	]
	for feature in preparation_pitch_features:
		if not preparation_source.contains(feature):
			push_error("FC_VISUAL_THEME_FAIL match_preparation_pitch_feature_missing=" + feature)
			quit(1)
			return
	var live_runner_source := FileAccess.get_file_as_string("res://scripts/systems/fixture_match_runner.gd")
	var required_live_runner_features := [
		"func begin_live_fixture(",
		"func advance_live_fixture(",
		"func get_live_fixture_snapshot(",
		"func finish_live_fixture(",
		"func _cancel_live_session(",
		"career_profile_required_for_live_fixture",
		"live_snapshot_players_missing",
		"_prepared_lineups",
		"prepared_starter_ids",
		"live_starting_xi_does_not_match_preparation_preview",
		"LIVE_STARTING_XI_CONFIRMED",
		"CAREER_PLAYER_LIVE_SNAPSHOT_CONFIRMED",
		"PlayerCareerStats.record_completed_fixture(fixture, parsed, true)",
		"SeasonSchedule.mark_completed(fixture_id, true)",
		"fixture_already_completed"
	]
	for feature in required_live_runner_features:
		if not live_runner_source.contains(feature):
			push_error("FC_VISUAL_THEME_FAIL live_runner_feature_missing=" + feature)
			quit(1)
			return
	var stats_source := FileAccess.get_file_as_string("res://scripts/systems/player_career_stats.gd")
	if not stats_source.contains("func record_completed_fixture(") or not stats_source.contains('str(match_data.get("status", "")) != "MATCH_DATA_OK"') or not stats_source.contains("return record_match(fixture_id, season, home_club_id, away_club_id, match_data, persist)"):
		push_error("FC_VISUAL_THEME_FAIL live_result_persistence_contract_missing")
		quit(1)
		return
	# Result persistence must happen before schedule completion, so a crash can
	# be recovered without simulating or committing the fixture twice.
	var record_pos := live_runner_source.find("PlayerCareerStats.record_completed_fixture(fixture, parsed, true)")
	var schedule_pos := live_runner_source.find("SeasonSchedule.mark_completed(fixture_id, true)", record_pos)
	if record_pos < 0 or schedule_pos < record_pos:
		push_error("FC_VISUAL_THEME_FAIL live_result_commit_order_invalid")
		quit(1)
		return
	var match_start_source := FileAccess.get_file_as_string("res://scripts/screens/match_start.gd")
	for feature in ["REQUIRED_LIVE_API", "begin_live_fixture", "advance_live_fixture", "get_live_fixture_snapshot", "finish_live_fixture", "PITCH_TEXTURE", "PLAYER_RING_TEXTURE", "경기 중 행동 선택 UI", "func _render_live_snapshot(snapshot: Dictionary)", "func _process(delta: float)", "FixtureMatchRunner.advance_live_fixture(_live_session_id, 30)", "LIVE_MATCH_STARTED", "cancel_live_fixture", "var owner_native_id: float = str(owner_id).to_float()", "owner_native_id == float(_user_native_id)"]:
		if not match_start_source.contains(feature):
			push_error("FC_VISUAL_THEME_FAIL match_start_feature_missing=" + feature)
			quit(1)
			return
	if match_start_source.contains("_add_user_player_marker(") or match_start_source.contains("포지션 기반 미리보기"):
		push_error("FC_VISUAL_THEME_FAIL static_position_preview_still_used")
		quit(1)
		return
	if match_start_source.contains("FixtureMatchRunner.play_matchday(_fixture_id)") or match_start_source.contains('"simulate_fixture_match_data"'):
		push_error("FC_VISUAL_THEME_FAIL legacy_full_match_execution_still_in_match_start")
		quit(1)
		return
	if not career_source.contains('res://scenes/match_preparation.tscn') or not career_source.contains("SeasonSchedule.selected_fixture_id"):
		push_error("FC_VISUAL_THEME_FAIL career_home_match_preparation_entry_missing")
		quit(1)
		return
	var player_photo_count := 0
	for index in range(1, 26):
		var photo_path := "res://assets/Image/Player/CreatePlayer_%03d.png" % index
		if not ResourceLoader.exists(photo_path) or load(photo_path) == null:
			push_error("FC_VISUAL_THEME_FAIL player_photo=" + photo_path)
			quit(1)
			return
		player_photo_count += 1
	var test_database: Node = root.get_node_or_null("TestDatabase")
	if test_database == null:
		push_error("FC_VISUAL_THEME_FAIL autoload_missing=TestDatabase")
		quit(1)
		return
	var database_source := FileAccess.get_file_as_string("res://scripts/systems/test_database.gd")
	var career_profile_source := FileAccess.get_file_as_string("res://scripts/systems/career_profile.gd")
	var player_creation_source := FileAccess.get_file_as_string("res://scripts/screens/player_creation.gd")
	if not player_creation_source.contains('age_input.min_value = 16') or not player_creation_source.contains('"age": int(age_input.value)') or not career_profile_source.contains('"age": clampi(int(data.get("age", 18)), 16, 45)'):
		push_error("FC_VISUAL_THEME_FAIL career_player_age_input_or_persistence_missing")
		quit(1)
		return
	var career_state_source := FileAccess.get_file_as_string("res://scripts/systems/player_career_state.gd")
	var native_source := FileAccess.get_file_as_string("res://native/src/lib.rs")
	for required_token in [
		"func _build_initial_source_attributes(position: String, age: int)",
		"func _average_attribute(",
		'"source_attributes"] = _build_initial_source_attributes',
		"attributes_frozen=",
		"profile[\"native_id\"] = stored_native_id"
	]:
		if not career_profile_source.contains(str(required_token)) and not career_state_source.contains(str(required_token)):
			push_error("FC_VISUAL_THEME_FAIL career_player_attribute_generation_missing=" + str(required_token))
			quit(1)
			return
	for required_token in [
		'player_states.get("__career_player")',
		"CareerPlayerCandidate",
		"is_career_player",
		"player.is_force_match_selection = true",
		"CareerPlayerForceSelection",
		"career_player_force_selection_flag_is_scoped_to_career_rows",
		"career_state_payload",
		"career_test_case",
		"injured_or_banned_career_player_is_not_forced_into_starting_eleven",
		"career_player_is_selected_in_a_compatible_slot_for_each_position_group",
		"CareerPlayerStartingXI",
		"CareerPlayerPositionSlot",
		"fn cancel_live_fixture(&self, session_id: i64)",
		"native_group_for_position(assigned_position)",
		"kickoff blocked"
	]:
		if not native_source.contains(str(required_token)):
			push_error("FC_VISUAL_THEME_FAIL native_career_player_selection_guard_missing=" + str(required_token))
			quit(1)
			return
	for required_source in [
		[database_source, "func get_next_native_id()", "func is_native_id_registered("],
		[career_profile_source, '"native_id": native_id', "TestDatabase.get_next_native_id()"],
		[career_state_source, 'career_profile.get("native_id", 0)', 'native_career_profile["native_id"] = career_native_id', "payload[career_key]"]
	]:
		for required_token in required_source.slice(1):
			if not str(required_source[0]).contains(str(required_token)):
				push_error("FC_VISUAL_THEME_FAIL career_native_identity_source_missing=" + str(required_token))
				quit(1)
				return
	var next_native_id := int(test_database.call("get_next_native_id"))
	if next_native_id <= 0 or bool(test_database.call("is_native_id_registered", next_native_id)):
		push_error("FC_VISUAL_THEME_FAIL career_native_id_allocator_invalid=" + str(next_native_id))
		quit(1)
		return
	var career_profile: Node = root.get_node_or_null("CareerProfile")
	var career_state: Node = root.get_node_or_null("PlayerCareerState")
	if career_profile != null and career_state != null:
		var profile: Dictionary = career_profile.call("get_profile")
		if not profile.is_empty():
			var career_native_id := int(profile.get("native_id", 0))
			var payload_json := str(career_state.call("get_native_state_payload", [str(profile.get("club_id", ""))]))
			var career_payload: Variant = JSON.parse_string(payload_json)
			var payload_career: Variant = career_payload.get("__career_player", {}) if career_payload is Dictionary else {}
			# Godot's JSON parser may expose 32-bit-exceeding JSON integers as float.
			# Validate the original serialized token, which is what Rust serde_json consumes.
			var native_id_token_regex := RegEx.new()
			native_id_token_regex.compile("\\\"native_id\\\"\\s*:\\s*%d([,}])" % career_native_id)
			var payload_native_id_is_integer_token := native_id_token_regex.search(payload_json) != null
			var profile_attributes_valid := bool(career_profile.call("_has_valid_source_attributes", profile))
			var profile_id_type := typeof(profile.get("native_id"))
			var payload_id_type := typeof(payload_career.get("native_id", null))
			var payload_has_player_state: bool = career_payload is Dictionary and career_payload.has(str(career_native_id))
			var payload_has_career_profile: bool = career_payload is Dictionary and career_payload.has("__career_player")
			var career_id_registered := bool(test_database.call("is_native_id_registered", career_native_id))
			print("[FCVisualVerify] CAREER_ID_DIAGNOSTIC id=", career_native_id,
				" profile_type=", type_string(profile_id_type),
				" payload_type=", type_string(payload_id_type),
				" integer_token=", payload_native_id_is_integer_token,
				" state_key=", payload_has_player_state,
				" career_profile=", payload_has_career_profile,
				" id_registered=", career_id_registered,
				" attributes_valid=", profile_attributes_valid)
			if career_native_id <= 0 or profile_id_type != TYPE_INT or not payload_native_id_is_integer_token or career_id_registered or not payload_has_player_state or not payload_has_career_profile or not profile_attributes_valid:
				push_error("FC_VISUAL_THEME_FAIL career_player_state_identity_or_attributes_missing")
				quit(1)
				return
	var teams: Array = test_database.call("get_teams")
	var emblem_count := 0
	for team in teams:
		var emblem: Texture2D = FCVisualTheme.get_club_emblem(team)
		if emblem == null:
			push_error("FC_VISUAL_THEME_FAIL club_emblem=" + str(team.get("club_id", "")))
			quit(1)
			return
		emblem_count += 1
	if emblem_count != 28:
		push_error("FC_VISUAL_THEME_FAIL club_emblem_count=" + str(emblem_count))
		quit(1)
		return
	print("FC_VISUAL_THEME_VERIFY_OK assets=", REQUIRED_ASSETS.size(),
		" scripts=", REQUIRED_SCRIPTS.size(), " scenes=", REQUIRED_SCENES.size(),
		" emblems=", emblem_count, " player_photos=", player_photo_count,
		" career_menus=", required_menu_ids.size(), " bottom_tabs=", required_tabs.size(),
		" schedule_calendar=true match_start_flow=true live_match_guard=true live_result_adapter=true career_native_identity=true career_attributes_frozen=true native_candidate_and_xi_guard=true fixed_screen_chrome=true settings_top_right=true back_top_left=true")
	quit(0)
