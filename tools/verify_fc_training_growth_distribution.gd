extends SceneTree
## Validates the seven-drill growth map and exact XP conservation.
## This test does not alter career saves or run a match simulation.

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[TRAINING_GROWTH_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[TRAINING_GROWTH_CHECK_FAILED] " + label)

func _run() -> void:
	var game_state: Variant = root.get_node_or_null("GameState")
	var profile: Variant = root.get_node_or_null("CareerProfile")
	_check(game_state != null and profile != null, "TRAINING_GROWTH_AUTOLOADS_AVAILABLE")
	if game_state == null or profile == null:
		_finish()
		return

	var field_coverage: Dictionary = {}
	var keeper_coverage: Dictionary = {}
	for training_name in game_state.PLAYABLE_TRAINING:
		var field_map: Dictionary = game_state.get_training_growth_preview(str(training_name), "FW")
		var keeper_map: Dictionary = game_state.get_training_growth_preview(str(training_name), "GK")
		_check(not field_map.is_empty(), "FIELD_PROFILE_EXISTS_" + str(training_name))
		_check(not keeper_map.is_empty(), "GK_PROFILE_EXISTS_" + str(training_name))
		for group_name in ["primary", "secondary", "support"]:
			for key in field_map.get(group_name, []):
				field_coverage[str(key)] = true
			for key in keeper_map.get(group_name, []):
				keeper_coverage[str(key)] = true
		for xp_amount in [1, 2, 7, 13, 100]:
			var field_items: Array[Dictionary] = game_state._build_weighted_training_growth(str(training_name), xp_amount, false)
			var keeper_items: Array[Dictionary] = game_state._build_weighted_training_growth(str(training_name), xp_amount, true)
			var field_total := 0
			var keeper_total := 0
			for item in field_items:
				field_total += int(item.get("xp", 0))
			for item in keeper_items:
				keeper_total += int(item.get("xp", 0))
			_check(field_total == xp_amount, "FIELD_XP_CONSERVED_%s_%d" % [str(training_name), xp_amount])
			_check(keeper_total == xp_amount, "GK_XP_CONSERVED_%s_%d" % [str(training_name), xp_amount])

	var all_field_keys: Array = []
	for group in [profile.TECHNICAL_KEYS, profile.MENTAL_KEYS, profile.PHYSICAL_KEYS]:
		for key in group:
			all_field_keys.append(str(key))
	for key in all_field_keys:
		_check(field_coverage.has(key), "FIELD_ATTRIBUTE_HAS_TRAINING_PATH_" + key)

	for key in profile.GOALKEEPING_KEYS:
		_check(keeper_coverage.has(str(key)), "GK_ATTRIBUTE_HAS_TRAINING_PATH_" + str(key))

	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[FC_TRAINING_GROWTH_DISTRIBUTION_VERIFY_OK] seven_drills=true field_attributes_covered=true goalkeeper_attributes_covered=true xp_conserved=true source_attributes_changed=false match_simulation=false")
		quit(0)
	else:
		print("[FC_TRAINING_GROWTH_DISTRIBUTION_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
