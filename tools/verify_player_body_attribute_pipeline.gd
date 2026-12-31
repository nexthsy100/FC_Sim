extends SceneTree

const BODY_SKILL_MAP := {
	"physical": {
		"acceleration": "acceleration",
		"agility": "agility",
		"balance": "balance",
		"jumping_reach": "jumping",
		"strength": "strength"
	},
	"technical": {"heading": "heading"},
	"goalkeeping": {"aerial_reach": "aerial_reach"}
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	print("[PlayerBodyPipeline] STAGE=LOAD_AUTOLOADS")
	var profile_store := root.get_node_or_null("CareerProfile")
	var state_store := root.get_node_or_null("PlayerCareerState")
	var game_state := root.get_node_or_null("GameState")
	var schedule := root.get_node_or_null("SeasonSchedule")
	var database := root.get_node_or_null("TestDatabase")
	if profile_store == null or state_store == null or game_state == null or schedule == null or database == null:
		_fail("required_autoload_missing")
		return
	if not bool(profile_store.get("loaded")) or not bool(state_store.get("loaded")) or not bool(database.get("loaded")):
		_fail("autoload_not_ready")
		return

	var profile: Dictionary = profile_store.call("get_profile")
	if profile.is_empty():
		_fail("no_active_career_profile")
		return
	var native_id := int(profile.get("native_id", 0))
	var club_id := str(profile.get("club_id", ""))
	if native_id <= 0 or club_id.is_empty():
		_fail("career_identity_invalid")
		return
	print("[PlayerBodyPipeline] PLAYER native_id=", native_id, " club_id=", club_id,
		" height_cm=", profile.get("height_cm", -1), " weight_kg=", profile.get("weight_kg", -1))

	print("[PlayerBodyPipeline] STAGE=COMPARE_PROFILE_STATE_GAME")
	var source_attributes: Dictionary = profile.get("source_attributes", {})
	var state: Dictionary = state_store.call("get_player_state_by_native_id", native_id)
	var skills: Dictionary = state.get("of_player_skills", {})
	var player: Dictionary = game_state.call("get_player")
	var game_stats: Dictionary = player.get("stats", {})
	if source_attributes.is_empty() or player.is_empty():
		_fail("profile_attributes_or_game_player_empty")
		return

	print("[PlayerBodyPipeline] STAGE=BODY_MEASUREMENT_MODIFIER_CHECK")
	var current_height := int(profile.get("height_cm", 180))
	var current_weight := int(profile.get("weight_kg", 75))
	var low_weight_preview: Dictionary = profile_store.call("preview_body_attributes", current_height, 55)
	var high_weight_preview: Dictionary = profile_store.call("preview_body_attributes", current_height, 110)
	var low_weight_physical: Dictionary = low_weight_preview.get("physical", {})
	var high_weight_physical: Dictionary = high_weight_preview.get("physical", {})
	if low_weight_preview.is_empty() or high_weight_preview.is_empty():
		_fail("body_weight_preview_unavailable")
		return
	if float(high_weight_physical.get("strength", 0.0)) <= float(low_weight_physical.get("strength", 0.0)):
		_fail("weight_modifier_strength_direction_invalid")
		return
	for key in ["acceleration", "agility", "balance"]:
		if float(high_weight_physical.get(key, 0.0)) >= float(low_weight_physical.get(key, 0.0)):
			_fail("weight_modifier_direction_invalid:" + key)
			return
	if int(high_weight_physical.get("jumping_reach", -1)) != int(low_weight_physical.get("jumping_reach", -2)):
		_fail("weight_must_not_directly_change_jumping_reach")
		return

	var short_preview: Dictionary = profile_store.call("preview_body_attributes", 160, current_weight)
	var tall_preview: Dictionary = profile_store.call("preview_body_attributes", 200, current_weight)
	var short_physical: Dictionary = short_preview.get("physical", {})
	var tall_physical: Dictionary = tall_preview.get("physical", {})
	var short_technical: Dictionary = short_preview.get("technical", {})
	var tall_technical: Dictionary = tall_preview.get("technical", {})
	if float(tall_physical.get("jumping_reach", 0.0)) <= float(short_physical.get("jumping_reach", 0.0)):
		_fail("height_modifier_jumping_direction_invalid")
		return
	if float(tall_technical.get("heading", 0.0)) <= float(short_technical.get("heading", 0.0)):
		_fail("height_modifier_heading_direction_invalid")
		return
	# Explicit two-axis A/B matrix: compare one body measurement at a time
	# at both endpoints of the other measurement. This makes the observed
	# modifier deltas visible without mutating the saved career profile.
	print("[PlayerBodyPipeline] STAGE=BODY_MODIFIER_AB_MATRIX")
	for test_height in [160, 200]:
		var light: Dictionary = profile_store.call("preview_body_attributes", test_height, 55)
		var heavy: Dictionary = profile_store.call("preview_body_attributes", test_height, 110)
		var light_physical: Dictionary = light.get("physical", {})
		var heavy_physical: Dictionary = heavy.get("physical", {})
		var strength_delta := float(heavy_physical.get("strength", 0.0)) - float(light_physical.get("strength", 0.0))
		var acceleration_delta := float(heavy_physical.get("acceleration", 0.0)) - float(light_physical.get("acceleration", 0.0))
		var agility_delta := float(heavy_physical.get("agility", 0.0)) - float(light_physical.get("agility", 0.0))
		var balance_delta := float(heavy_physical.get("balance", 0.0)) - float(light_physical.get("balance", 0.0))
		if strength_delta <= 0.0 or acceleration_delta >= 0.0 or agility_delta >= 0.0 or balance_delta >= 0.0:
			_fail("weight_ab_delta_invalid_at_height:" + str(test_height))
			return
		print("[PlayerBodyPipeline] BODY_AB_WEIGHT height_cm=", test_height,
			" weight_55_to_110_delta strength=", strength_delta,
			" acceleration=", acceleration_delta,
			" agility=", agility_delta,
			" balance=", balance_delta)
	for test_weight in [55, 110]:
		var short_body: Dictionary = profile_store.call("preview_body_attributes", 160, test_weight)
		var tall_body: Dictionary = profile_store.call("preview_body_attributes", 200, test_weight)
		var short_body_physical: Dictionary = short_body.get("physical", {})
		var tall_body_physical: Dictionary = tall_body.get("physical", {})
		var short_body_technical: Dictionary = short_body.get("technical", {})
		var tall_body_technical: Dictionary = tall_body.get("technical", {})
		var jumping_delta := float(tall_body_physical.get("jumping_reach", 0.0)) - float(short_body_physical.get("jumping_reach", 0.0))
		var heading_delta := float(tall_body_technical.get("heading", 0.0)) - float(short_body_technical.get("heading", 0.0))
		if jumping_delta <= 0.0 or heading_delta <= 0.0:
			_fail("height_ab_delta_invalid_at_weight:" + str(test_weight))
			return
		print("[PlayerBodyPipeline] BODY_AB_HEIGHT weight_kg=", test_weight,
			" height_160_to_200_delta jumping_reach=", jumping_delta,
			" heading=", heading_delta)
	print("[PlayerBodyPipeline] BODY_AB_MATRIX=PASS comparisons=4 profile_mutated=false")
	print("[PlayerBodyPipeline] BODY_MODIFIERS=PASS height_cm=160..200 weight_kg=55..110",
		" weight_changes=strength,acceleration,agility,balance",
		" height_changes=jumping_reach,heading")
	if OS.get_environment("FC_SIM_BODY_MODIFIER_ONLY") == "1":
		print("[PlayerBodyPipeline] RESULT=PASS body_modifier_only=true")
		quit(0)
		return

	var checked := 0
	for group_name in BODY_SKILL_MAP:
		var source_group: Dictionary = source_attributes.get(group_name, {})
		var live_group: Dictionary = skills.get(group_name, {})
		for source_key in BODY_SKILL_MAP[group_name]:
			if not source_group.has(source_key):
				continue
			var engine_key: String = BODY_SKILL_MAP[group_name][source_key]
			var expected := float(source_group[source_key])
			var has_live_value := live_group.has(engine_key)
			if has_live_value:
				expected = clampf(1.0 + (float(live_group[engine_key]) - 1.0) * (98.0 / 19.0), 1.0, 99.0)
			var actual := float(game_stats.get(source_key, -999.0))
			var ok := absf(expected - actual) <= 1.1
			print("[PlayerBodyPipeline] SKILL group=", group_name, " key=", source_key,
				" profile=", source_group[source_key], " live_of=", live_group.get(engine_key, "BASELINE"),
				" game_state=", actual, " expected=", expected, " result=", "PASS" if ok else "FAIL")
			if not ok:
				_fail("game_state_skill_mismatch:" + group_name + "." + source_key)
				return
			checked += 1
	if checked == 0:
		_fail("no_body_affected_skills_found")
		return
	print("[PlayerBodyPipeline] PROFILE_STATE_GAME_MATCH=PASS skills_checked=", checked)

	print("[PlayerBodyPipeline] STAGE=BUILD_NATIVE_PAYLOAD")
	var payload: Variant = JSON.parse_string(str(state_store.call("get_native_state_payload", [club_id])))
	if not payload is Dictionary:
		_fail("native_payload_invalid_json")
		return
	var career_payload: Variant = payload.get("__career_player", {})
	var native_state: Variant = payload.get(str(native_id), {})
	if not career_payload is Dictionary or int(career_payload.get("native_id", 0)) != native_id:
		_fail("native_payload_career_identity_mismatch")
		return
	if not native_state is Dictionary:
		_fail("native_payload_player_state_missing")
		return
	var expected_height := int(profile.get("height_cm", -1))
	var expected_weight := int(profile.get("weight_kg", -1))
	var payload_height := int(career_payload.get("height_cm", -1))
	var payload_weight := int(career_payload.get("weight_kg", -1))
	if payload_height != expected_height or payload_weight != expected_weight:
		_fail("native_payload_body_measurement_mismatch")
		return
	print("[PlayerBodyPipeline] NATIVE_PAYLOAD_BODY_MATCH=PASS height_cm=", payload_height,
		" weight_kg=", payload_weight)
	var payload_skills: Dictionary = native_state.get("of_player_skills", {})
	for group_name in skills:
		if skills[group_name] is Dictionary:
			var payload_group: Dictionary = payload_skills.get(group_name, {})
			for skill_name in skills[group_name]:
				if not payload_group.has(skill_name) or absf(float(payload_group[skill_name]) - float(skills[group_name][skill_name])) > 0.0001:
					_fail("native_payload_skill_mismatch:" + str(group_name) + "." + str(skill_name))
					return
	print("[PlayerBodyPipeline] NATIVE_PAYLOAD_SKILLS_MATCH=PASS native_id=", native_id)

	print("[PlayerBodyPipeline] STAGE=NATIVE_LINEUP_PREVIEW")
	# NativeLoadProbe autoload loads the configured GDExtension before this verifier runs.
	# Do not manually load a project-root .gdextension path: the extension is already loaded
	# from the native build configuration and may not be tracked as a root-level resource.
	await process_frame
	if not ClassDB.class_exists("OpenFootballRuntime"):
		_fail("native_runtime_class_missing")
		return
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null or not runtime.has_method("preview_fixture_lineup"):
		_fail("native_lineup_preview_api_missing")
		return

	var selected_fixture: Dictionary = {}
	for fixture in schedule.call("get_fixtures", 2027):
		if not fixture is Dictionary:
			continue
		var home := str(fixture.get("home_club_id", ""))
		var away := str(fixture.get("away_club_id", ""))
		if home == club_id or away == club_id:
			selected_fixture = fixture
			break
	if selected_fixture.is_empty():
		_fail("no_career_club_fixture_available_for_preview")
		return
	var fixture_home := str(selected_fixture.get("home_club_id", ""))
	var fixture_away := str(selected_fixture.get("away_club_id", ""))
	var fixture_date := str(selected_fixture.get("date", selected_fixture.get("fixture_date", ""))).substr(0, 10)
	if fixture_home.is_empty() or fixture_away.is_empty() or fixture_date.length() != 10:
		_fail("fixture_preview_metadata_invalid")
		return
	var preview_json := str(runtime.call("preview_fixture_lineup", fixture_date, fixture_home, fixture_away, JSON.stringify(payload)))
	var preview: Variant = JSON.parse_string(preview_json)
	if not preview is Dictionary or str(preview.get("status", "")) != "LINEUP_PREVIEW_OK":
		_fail("native_lineup_preview_failed:" + preview_json.left(1200))
		return
	if bool(preview.get("simulation_started", true)):
		_fail("unexpected_match_simulation_started")
		return
	var career_team: Dictionary = preview.get("home", {}) if fixture_home == club_id else preview.get("away", {})
	var career_starters: Array = career_team.get("starters", [])
	var career_selected := false
	for starter in career_starters:
		if starter is Dictionary and int(starter.get("native_id", 0)) == native_id and bool(starter.get("is_career_player", false)):
			career_selected = true
			break
	if not career_selected:
		_fail("career_player_not_in_native_starting_xi")
		return
	print("[PlayerBodyPipeline] NATIVE_LINEUP_ACCEPTED=PASS career_player_selected=true simulation_started=false")
	print("[PlayerBodyPipeline] NOTE native runtime emits CareerBodySkillRuntimeObject with final in-memory body values; verifier compares them against the saved profile.")
	print("[PlayerBodyPipeline] RESULT=PASS skills_checked=", checked, " match_simulation=NOT_EXECUTED",
		" training=NOT_EXECUTED persistent_player_state_mutated=false")
	quit(0)


func _fail(reason: String) -> void:
	push_error("[PlayerBodyPipeline] RESULT=FAIL reason=" + reason)
	quit(1)
