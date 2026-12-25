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


func _run() -> void:
	print("[MATCH_BALANCE_VERIFY] isolated_user_data=true live_match_started=false match_ticks=0")
	var settings := root.get_node_or_null("MatchBalanceSettings")
	_check(settings != null, "MATCH_BALANCE_AUTOLOAD_AVAILABLE")
	if settings == null:
		_finish()
		return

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
	for key in expected_keys:
		_check(payload.has(key), "PAYLOAD_KEY:" + key)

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
	var reset_ok: bool = settings.call("reset_defaults")
	_check(reset_ok, "SETTING_DEFAULTS_RESET_SUCCEEDS")
	_check(absf(float(settings.call("get_value", "shot_bar_base")) - 0.820) < 0.0001,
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

	var match_scene := load("res://scenes/match_start.tscn") as PackedScene
	_check(match_scene != null, "MATCH_START_SCENE_RESOURCE_LOADS")
	if match_scene != null:
		var match_screen := match_scene.instantiate() as Control
		_check(match_screen != null, "MATCH_START_SCENE_INSTANTIATES")
		if match_screen != null:
			root.add_child(match_screen)
			await process_frame
			var live_dialog := match_screen.get_node_or_null("SettingsDialog") as AcceptDialog
			_check(live_dialog != null, "IN_MATCH_SETTINGS_DIALOG_EXISTS")
			if live_dialog != null:
				if live_dialog.get_node_or_null("LiveBalanceControls") == null and match_screen.has_method("_build_live_balance_controls"):
					match_screen.call("_build_live_balance_controls")
				var live_sliders: Array[HSlider] = []
				_collect_sliders(live_dialog, live_sliders)
				_check(live_sliders.size() == 7, "SEVEN_IN_MATCH_LIVE_BALANCE_SLIDERS")
			match_screen.queue_free()
			await process_frame
	var packed := load("res://scenes/game_settings.tscn") as PackedScene
	_check(packed != null, "GAME_SETTINGS_SCENE_RESOURCE_LOADS")
	if packed == null:
		_finish()
		return

	var screen := packed.instantiate() as Control
	_check(screen != null, "GAME_SETTINGS_SCENE_INSTANTIATES")
	if screen == null:
		_finish()
		return
	root.add_child(screen)
	await process_frame
	await process_frame

	var tabs := _find_tab_container(screen)
	_check(tabs != null, "SETTINGS_TAB_CONTAINER_EXISTS")
	if tabs != null:
		_check(tabs.get_tab_count() == 2, "GENERAL_AND_MATCH_BALANCE_TABS")
		_check(tabs.get_tab_title(1) == "경기 밸런스", "MATCH_BALANCE_TAB_TITLE")

	var sliders: Array[HSlider] = []
	_collect_sliders(screen, sliders)
	_check(sliders.size() == 7, "SEVEN_BALANCE_SLIDERS")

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
		print("[MATCH_BALANCE_SETTINGS_VERIFY_OK] settings=7 sliders=7 tabs=2 live_sliders=7 live_update_api=true native_extension=true live_match_started=false match_ticks=0")
		quit(0)
	else:
		print("[MATCH_BALANCE_SETTINGS_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
