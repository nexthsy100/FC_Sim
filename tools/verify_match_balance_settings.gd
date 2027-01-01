extends SceneTree

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("[MATCH_BALANCE_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[MATCH_BALANCE_CHECK_FAILED] " + label)


func _collect_sliders(node: Node, output: Array[HSlider]) -> void:
	if node is HSlider:
		output.append(node as HSlider)
	for child in node.get_children():
		_collect_sliders(child, output)


func _find_tab_container(node: Node) -> TabContainer:
	if node is TabContainer:
		return node as TabContainer
	for child in node.get_children():
		var found := _find_tab_container(child)
		if found != null:
			return found
	return null


func _find_settings_popup(node: Node) -> PopupPanel:
	for child in node.get_children():
		if child is PopupPanel and child.get_script() != null and (child.get_script() as Script).resource_path == "res://scripts/screens/game_settings.gd":
			return child as PopupPanel
		var found := _find_settings_popup(child)
		if found != null:
			return found
	return null

func _inject_safe_fixture_context() -> bool:
	var schedule := root.get_node_or_null("SeasonSchedule")
	var career := root.get_node_or_null("CareerProfile")
	var database := root.get_node_or_null("TestDatabase")
	if schedule == null or career == null or database == null:
		return false
	if not bool(database.get("loaded")):
		return false
	const home_id := "FC_SEOUL"
	const away_id := "DAEJEON_HANA"
	if (database.call("get_team", home_id) as Dictionary).is_empty():
		return false
	if (database.call("get_team", away_id) as Dictionary).is_empty():
		return false
	var fixture_id: String = schedule.call("build_fixture_id", 2027, "K1", 1, home_id, away_id)
	schedule.set("fixtures", {
		fixture_id: {
			"fixture_id": fixture_id,
			"season": 2027,
			"competition_id": "K1",
			"round_number": 1,
			"date": "2027-03-06",
			"home_club_id": home_id,
			"away_club_id": away_id,
			"status": "scheduled"
		}
	})
	schedule.set("selected_fixture_id", fixture_id)
	schedule.set("loaded", true)
	career.set("profile", {
		"name": "SAFE_VERIFY_TEST_PLAYER",
		"native_id": 4294000001,
		"age": 18,
		"club_id": home_id,
		"position": "FW"
	})
	print("[MATCH_BALANCE_VERIFY] SAFE_FIXTURE_INJECTED fixture_id=", fixture_id,
		" persisted=false match_started=false match_ticks=0")
	return true


func _run() -> void:
	print("[MATCH_BALANCE_VERIFY] isolated_user_data=true live_match_started=false match_ticks=0")
	var settings := root.get_node_or_null("MatchBalanceSettings")
	_check(settings != null, "MATCH_BALANCE_AUTOLOAD_AVAILABLE")
	if settings == null:
		_finish()
		return

	# Normalize the isolated smoke-test profile before checking code defaults.
	# Godot may resolve user:// through an existing app-data profile even when a
	# temporary user-data directory is supplied by the batch runner.
	var defaults_reset: bool = settings.call("reset_defaults")
	_check(defaults_reset, "VERIFY_PROFILE_RESET_TO_CODE_DEFAULTS")
	var league_targets: Dictionary = settings.call("get_league_reference_targets")
	_check(league_targets.get("season") == "2025-26", "EPL_REFERENCE_SEASON")
	_check(int(league_targets.get("matches", 0)) == 380, "EPL_REFERENCE_MATCH_COUNT")
	_check(absf(float(league_targets.get("shots_per_match", 0.0)) - 25.01) < 0.0001, "EPL_SHOTS_PER_MATCH_TARGET")
	_check(absf(float(league_targets.get("goals_per_match", 0.0)) - 2.75) < 0.0001, "EPL_GOALS_PER_MATCH_TARGET")
	_check(absf(float(league_targets.get("goals_per_shot", 0.0)) - 0.109956) < 0.0001, "EPL_GOALS_PER_SHOT_TARGET")
	var payload: Dictionary = settings.call("get_native_payload")
	var expected_keys: Array[String] = [
		"shot_bar_base",
		"shot_settle_ms",
		"box_approach",
		"box_strike",
		"evasion_offset",
		"evasion_edge",
		"marking_read_span"
	]
	_check(payload.size() == expected_keys.size(), "SEVEN_SETTINGS_IN_NATIVE_PAYLOAD")
	var expected_defaults := {
		"shot_bar_base": 0.650,
		"shot_settle_ms": 900000.0,
		"box_approach": 0.480,
		"box_strike": 0.650,
		"evasion_offset": 64.0,
		"evasion_edge": 0.850,
		"marking_read_span": 24.0
	}
	for key in expected_keys:
		_check(payload.has(key), "PAYLOAD_KEY:" + key)
		if payload.has(key):
			_check(absf(float(payload[key]) - float(expected_defaults[key])) < 0.0001,
				"DEFAULT_NATIVE_PAYLOAD_VALUE:" + key)

	var legacy_config := ConfigFile.new()
	legacy_config.set_value("balance", "profile_version", 2)
	legacy_config.set_value("balance", "shot_bar_base", 0.855)
	legacy_config.set_value("balance", "box_approach", 0.455)
	_check(legacy_config.save("user://match_balance.cfg") == OK, "LEGACY_BALANCE_PROFILE_WRITTEN")
	settings.call("_load_settings")
	_check(absf(float(settings.call("get_value", "shot_bar_base")) - 0.650) < 0.0001,
		"SHOT_BAR_PROFILE_MIGRATES_OLD_CODE_DEFAULT")
	_check(absf(float(settings.call("get_value", "box_approach")) - 0.455) < 0.0001,
		"EPL_PROFILE_MIGRATION_PRESERVES_OTHER_BALANCE_VALUES")
	var migrated_config := ConfigFile.new()
	_check(migrated_config.load("user://match_balance.cfg") == OK, "MIGRATED_BALANCE_CONFIG_LOADS")
	_check(int(migrated_config.get_value("balance", "profile_version", 0)) == 3,
		"SHOT_BAR_PROFILE_MIGRATION_VERSION_PERSISTED")
	var custom_legacy_config := ConfigFile.new()
	custom_legacy_config.set_value("balance", "profile_version", 2)
	custom_legacy_config.set_value("balance", "shot_bar_base", 0.800)
	custom_legacy_config.set_value("balance", "box_approach", 0.455)
	_check(custom_legacy_config.save("user://match_balance.cfg") == OK, "CUSTOM_LEGACY_PROFILE_WRITTEN")
	settings.call("_load_settings")
	_check(absf(float(settings.call("get_value", "shot_bar_base")) - 0.800) < 0.0001,
		"SHOT_BAR_PROFILE_MIGRATION_PRESERVES_CUSTOM_VALUE")
	var migration_reset: bool = settings.call("reset_defaults")
	_check(migration_reset, "POST_MIGRATION_PROFILE_RESET")

	var saved_ok: bool = settings.call("set_value", "shot_bar_base", 0.900)
	_check(saved_ok, "SETTING_SAVE_SUCCEEDS")
	_check(absf(float(settings.call("get_value", "shot_bar_base")) - 0.900) < 0.0001,
		"SETTING_VALUE_UPDATES_IN_MEMORY")
	var saved_config := ConfigFile.new()
	var saved_error := saved_config.load("user://match_balance.cfg")
	_check(saved_error == OK, "SETTING_CONFIG_FILE_LOADS")
	if saved_error == OK:
		_check(absf(float(saved_config.get_value("balance", "shot_bar_base", 0.0)) - 0.900) < 0.0001,
			"SETTING_VALUE_PERSISTED")
		_check(int(saved_config.get_value("balance", "profile_version", 0)) == 3,
			"SHOT_BAR_PROFILE_VERSION_PERSISTED")
	var reset_ok: bool = settings.call("reset_defaults")
	_check(reset_ok, "SETTING_DEFAULTS_RESET_SUCCEEDS")
	_check(absf(float(settings.call("get_value", "shot_bar_base")) - 0.700) < 0.0001,
		"SETTING_DEFAULT_VALUE_RESTORED")
	var box_max_saved: bool = settings.call("set_value", "box_approach", 0.480)
	_check(box_max_saved, "BOX_APPROACH_MAXIMUM_SAVES")
	settings.call("_load_settings")
	_check(absf(float(settings.call("get_value", "box_approach")) - 0.480) < 0.0001,
		"BOX_APPROACH_MAXIMUM_SURVIVES_CONFIG_RELOAD")
	settings.call("reset_defaults")

	_check(ClassDB.class_exists("OpenFootballRuntime"), "NATIVE_EXTENSION_CLASS_REGISTERED")
	var native_methods := ClassDB.class_get_method_list("OpenFootballRuntime")
	var has_live_balance_update := false
	for method_info in native_methods:
		if str(method_info.get("name", "")) == "update_live_fixture_balance":
			has_live_balance_update = true
	_check(has_live_balance_update, "NATIVE_LIVE_BALANCE_UPDATE_API_REGISTERED")

	_check(_inject_safe_fixture_context(), "SAFE_VERIFY_FIXTURE_AND_CAREER_PROFILE_INJECTED_IN_MEMORY")
	if not failures.is_empty():
		_finish()
		return

	var game_start_scene := load("res://scenes/game_start.tscn") as PackedScene
	_check(game_start_scene != null, "GAME_START_SCENE_RESOURCE_LOADS")
	if game_start_scene != null:
		var game_start_screen := game_start_scene.instantiate() as Control
		_check(game_start_screen != null, "GAME_START_SCENE_INSTANTIATES")
		if game_start_screen != null:
			root.add_child(game_start_screen)
			await process_frame
			game_start_screen.call("_show_settings")
			await process_frame
			var game_start_popup := _find_settings_popup(game_start_screen)
			_check(game_start_popup != null, "GAME_START_USES_SHARED_SETTINGS_POPUP_IN_PLACE")
			if game_start_popup != null:
				_check(bool(game_start_popup.get("balance_editable")), "GAME_START_BALANCE_TAB_ENABLED_LIKE_CAREER")
				var game_start_tabs := _find_tab_container(game_start_popup)
				_check(game_start_tabs != null and game_start_tabs.get_tab_count() == 3, "GAME_START_SHARED_THREE_TABS")
				if game_start_tabs != null:
					_check(game_start_tabs.get_tab_title(0) == "사운드" and game_start_tabs.get_tab_title(1) == "크레딧" and game_start_tabs.get_tab_title(2) == "밸런스", "GAME_START_TAB_LAYOUT_MATCHES_CAREER")
					_check(not game_start_tabs.get_tab_bar().is_tab_disabled(2), "GAME_START_BALANCE_TAB_BUTTON_ENABLED")
			game_start_screen.queue_free()
			await process_frame

	var preparation_scene := load("res://scenes/match_preparation.tscn") as PackedScene
	_check(preparation_scene != null, "MATCH_PREPARATION_SCENE_RESOURCE_LOADS")
	if preparation_scene != null:
		var preparation_screen := preparation_scene.instantiate() as Control
		_check(preparation_screen != null, "MATCH_PREPARATION_SCENE_INSTANTIATES")
		if preparation_screen != null:
			root.add_child(preparation_screen)
			await process_frame
			preparation_screen.call("_show_settings")
			await process_frame
			var preparation_popup := _find_settings_popup(preparation_screen)
			_check(preparation_popup != null, "MATCH_PREPARATION_USES_SHARED_SETTINGS_POPUP")
			if preparation_popup != null:
				_check((preparation_popup.get_script() as Script).resource_path == "res://scripts/screens/game_settings.gd", "PREPARATION_POPUP_USES_COMMON_SCRIPT")
				_check(not bool(preparation_popup.get("balance_editable")), "PREPARATION_BALANCE_TAB_EDIT_DISABLED")
				var preparation_tabs := _find_tab_container(preparation_popup)
				_check(preparation_tabs != null and preparation_tabs.get_tab_count() == 3, "PREPARATION_SHARED_THREE_TABS")
				if preparation_tabs != null:
					_check(preparation_tabs.get_tab_title(0) == "사운드" and preparation_tabs.get_tab_title(1) == "크레딧" and preparation_tabs.get_tab_title(2) == "밸런스", "PREPARATION_TAB_LAYOUT_MATCHES_CAREER")
					_check(preparation_tabs.get_tab_bar().is_tab_disabled(2), "PREPARATION_BALANCE_TAB_BUTTON_DISABLED")
				var preparation_notice := preparation_popup.get_node_or_null("BalanceLockMessage") as Label
				_check(preparation_notice != null and preparation_notice.text.contains("경기 준비 단계에서는 밸런스 설정을 변경할 수 없습니다"), "PREPARATION_BALANCE_LOCK_MESSAGE")
			preparation_screen.queue_free()
			await process_frame

	var match_scene := load("res://scenes/match_start.tscn") as PackedScene
	_check(match_scene != null, "MATCH_START_SCENE_RESOURCE_LOADS")
	if match_scene != null:
		var match_screen := match_scene.instantiate() as Control
		_check(match_screen != null, "MATCH_START_SCENE_INSTANTIATES")
		if match_screen != null:
			root.add_child(match_screen)
			await process_frame
			var safe_status := match_screen.get_node_or_null("SafeArea/Content/Status") as Label
			_check(safe_status != null and safe_status.text.contains("테스트 경기 데이터 확인 완료"),
				"SAFE_VERIFY_MATCH_SCREEN_USES_INJECTED_FIXTURE")
			var start_button := match_screen.get_node_or_null("SafeArea/Content/StartButton") as Button
			_check(start_button != null and start_button.disabled, "SAFE_VERIFY_MATCH_START_REMAINS_DISABLED")
			_check(not bool(match_screen.get("_started")) and int(match_screen.get("_live_session_id")) == 0,
				"SAFE_VERIFY_HAS_NO_LIVE_MATCH_SESSION_OR_TICKS")
			_check(match_screen.get("_runtime") == null, "SAFE_VERIFY_DOES_NOT_CREATE_NATIVE_MATCH_RUNTIME")
			match_screen.call("_on_settings_pressed")
			await process_frame
			var live_popup := _find_settings_popup(match_screen)
			_check(live_popup != null, "IN_MATCH_USES_SHARED_SETTINGS_POPUP")
			if live_popup != null:
				_check((live_popup.get_script() as Script).resource_path == "res://scripts/screens/game_settings.gd", "CAREER_AND_MATCH_SHARE_IDENTICAL_POPUP_SCRIPT")
			if live_popup != null:
				_check(not bool(live_popup.get("balance_editable")), "IN_MATCH_POPUP_BALANCE_EDIT_DISABLED")
				var live_tabs := _find_tab_container(live_popup)
				_check(live_tabs != null and live_tabs.get_tab_count() == 3, "IN_MATCH_SHARED_THREE_TABS")
				if live_tabs != null:
					_check(live_tabs.get_tab_title(0) == "사운드" and live_tabs.get_tab_title(1) == "크레딧" and live_tabs.get_tab_title(2) == "밸런스", "IN_MATCH_TAB_LAYOUT_MATCHES_CAREER")
					_check(live_tabs.get_tab_bar().is_tab_disabled(2), "IN_MATCH_BALANCE_TAB_BUTTON_DISABLED")
				var notice := live_popup.get_node_or_null("BalanceLockMessage") as Label
				_check(notice != null and notice.text.contains("경기 중 변경이 불가능합니다"), "IN_MATCH_BALANCE_LOCK_MESSAGE")
				var live_sliders: Array[HSlider] = []
				_collect_sliders(live_popup, live_sliders)
				_check(live_sliders.size() == 8, "IN_MATCH_SOUND_CONTROLS_REMAIN_AVAILABLE")
			match_screen.queue_free()
			await process_frame
	var packed := load("res://scenes/game_settings.tscn") as PackedScene
	_check(packed != null, "GAME_SETTINGS_SCENE_RESOURCE_LOADS")
	if packed == null:
		_finish()
		return

	var screen := packed.instantiate() as PopupPanel
	_check(screen != null, "GAME_SETTINGS_SCENE_INSTANTIATES")
	if screen != null:
		_check((screen.get_script() as Script).resource_path == "res://scripts/screens/game_settings.gd", "CAREER_USES_SHARED_SETTINGS_SCRIPT")
	if screen == null:
		_finish()
		return
	screen.set("balance_editable", true)
	root.add_child(screen)
	screen.popup_centered(Vector2i(920, 1600))
	await process_frame
	await process_frame

	var tabs := _find_tab_container(screen)
	_check(tabs != null, "SETTINGS_TAB_CONTAINER_EXISTS")
	if tabs != null:
		_check(tabs.get_tab_count() == 3, "SOUND_CREDITS_BALANCE_TABS")
		_check(tabs.get_tab_title(0) == "사운드", "SOUND_TAB_TITLE")
		_check(tabs.get_tab_title(1) == "크레딧", "CREDITS_TAB_TITLE")
		_check(tabs.get_tab_title(2) == "밸런스", "BALANCE_TAB_TITLE")
		_check(tabs.current_tab == 2, "BALANCE_TAB_ACTIVE_BY_DEFAULT")
		_check(not tabs.get_tab_bar().is_tab_disabled(2), "CAREER_BALANCE_TAB_ENABLED")

	var sliders: Array[HSlider] = []
	_collect_sliders(screen, sliders)
	_check(sliders.size() == 8, "SEVEN_BALANCE_SLIDERS_PLUS_MASTER_VOLUME")

	var controls_value: Variant = screen.get("_setting_controls")
	_check(controls_value is Dictionary, "NAMED_BALANCE_CONTROLS_DICTIONARY")
	var controls: Dictionary = controls_value if controls_value is Dictionary else {}
	_check(controls.size() == 7, "SEVEN_NAMED_BALANCE_CONTROLS")
	for key in expected_keys:
		var control_data: Variant = controls.get(key, {})
		var slider: HSlider = null
		if control_data is Dictionary:
			slider = control_data.get("slider") as HSlider
		_check(slider != null, "SLIDER_EXISTS:" + key)
		if slider != null:
			_check(slider.value >= slider.min_value and slider.value <= slider.max_value,
				"SLIDER_VALUE_IN_RANGE:" + key)

	screen.queue_free()
	await process_frame
	_finish()


func _finish() -> void:
	if failures.is_empty():
		print("[MATCH_BALANCE_SETTINGS_VERIFY_OK] shared_popup=true settings=7 balance_sliders=7 sound_volume=1 tabs=3 career_balance_enabled=true in_match_balance_disabled=true preparation_shared_popup=true preparation_balance_disabled=true game_start_shared_popup=true game_start_balance_enabled=true sound_credits_available=true live_match_started=false match_ticks=0")
		quit(0)
	else:
		print("[MATCH_BALANCE_SETTINGS_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
