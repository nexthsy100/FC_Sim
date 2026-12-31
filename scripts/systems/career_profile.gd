extends Node
## 사용자 생성 커리어 주인공을 선수 DB와 분리해 저장한다.

var save_path: String = "user://career_profile.json"
const SCHEMA_VERSION := 2
const TECHNICAL_KEYS := ["corners","crossing","dribbling","finishing","first_touch","free_kick_taking","heading","long_shots","long_throws","marking","passing","penalty_taking","tackling","technique"]
const MENTAL_KEYS := ["aggression","anticipation","bravery","composure","concentration","decisions","determination","flair","leadership","off_the_ball","positioning","teamwork","vision","work_rate"]
const PHYSICAL_KEYS := ["acceleration","agility","balance","jumping_reach","natural_fitness","pace","stamina","strength"]
const GOALKEEPING_KEYS := ["aerial_reach","command_of_area","communication","eccentricity","handling","kicking","one_on_ones","reflexes","rushing_out","punching","throwing"]
const POSITION_CODES := ["GK","SW","DL","DCL","DC","DCR","DR","DM","ML","MCL","MC","MCR","MR","AML","AMC","AMR","WL","WR","ST","FL","FC","FR"]

var profile: Dictionary = {}
var loaded := false
var load_error := ""

func _ready() -> void:
	var season1_run_id := OS.get_environment("FC_SIM_SEASON1_RUN_ID").strip_edges()
	if not season1_run_id.is_empty():
		save_path = "user://fc_sim_season1_" + season1_run_id + "_career_profile.json"
		_seed_isolated_season_profile()
	elif OS.get_environment("FC_SIM_SAFE_VERIFY") == "1":
		save_path = "user://fc_sim_safe_verify_career_profile.json"
	load_profile()


func _seed_isolated_season_profile() -> void:
	if FileAccess.file_exists(save_path) or not FileAccess.file_exists("user://career_profile.json"):
		return
	var source := FileAccess.open("user://career_profile.json", FileAccess.READ)
	if source == null:
		push_error("[CareerProfile] SEASON1_PROFILE_COPY_FAILED source_open")
		return
	var parsed: Variant = JSON.parse_string(source.get_as_text())
	source.close()
	if not parsed is Dictionary or not parsed.get("profile", null) is Dictionary:
		push_error("[CareerProfile] SEASON1_PROFILE_COPY_FAILED invalid_source")
		return
	var isolated_profile: Dictionary = parsed["profile"]
	isolated_profile["current_date"] = "2027-01-01"
	var destination := FileAccess.open(save_path, FileAccess.WRITE)
	if destination == null:
		push_error("[CareerProfile] SEASON1_PROFILE_COPY_FAILED destination_open")
		return
	destination.store_string(JSON.stringify(parsed, "\t"))
	destination.close()
	print("[CareerProfile] SEASON1_PROFILE_ISOLATED source=career_profile.json date=2027-01-01")

func has_profile() -> bool:
	return not profile.is_empty()

func load_profile() -> bool:
	loaded = true
	load_error = ""
	profile.clear()
	if not FileAccess.file_exists(save_path):
		return true
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		load_error = "커리어 프로필 파일을 열 수 없습니다."
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary or int(parsed.get("schema_version", 0)) not in [1, SCHEMA_VERSION]:
		load_error = "커리어 프로필 스키마가 올바르지 않습니다."
		return false
	var value: Variant = parsed.get("profile", null)
	if not value is Dictionary:
		load_error = "커리어 프로필 데이터가 없습니다."
		return false
	var club_id := str(value.get("club_id", ""))
	if TestDatabase.get_team(club_id).is_empty():
		load_error = "커리어 프로필의 구단 ID가 현재 DB에 없습니다."
		return false
	var player_name := str(value.get("name", "")).strip_edges()
	if player_name.is_empty():
		load_error = "커리어 선수 이름이 비어 있습니다."
		return false
	profile = value.duplicate(true)
	var stored_native_id := int(profile.get("native_id", 0))
	var profile_needs_save := int(parsed.get("schema_version", 0)) != SCHEMA_VERSION
	if not profile.has("position_code"):
		profile["position_code"] = _legacy_position_code(str(profile.get("position", "FW")), str(profile.get("role", "")))
		profile_needs_save = true
	if profile.has("role"):
		profile.erase("role")
		profile_needs_save = true
	var position_code := str(profile.get("position_code", "ST"))
	if position_code not in POSITION_CODES:
		position_code = _legacy_position_code(str(profile.get("position", "FW")), str(profile.get("role", "")))
		profile["position_code"] = position_code
		profile_needs_save = true
	profile["position"] = _position_group_for_code(position_code)
	var had_height := profile.has("height_cm")
	var had_weight := profile.has("weight_kg")
	profile["height_cm"] = clampi(int(profile.get("height_cm", 180)), 160, 200)
	profile["weight_kg"] = clampi(int(profile.get("weight_kg", 75)), 55, 110)
	if not had_height or not had_weight:
		profile_needs_save = true
	if not profile.has("fm_positions") or not profile.has("fm_position_levels"):
		var migrated_positions := _build_position_familiarity(position_code, int(profile.get("fm_pa", 65)))
		profile["fm_positions"] = migrated_positions.keys()
		profile["fm_position_levels"] = migrated_positions
		profile_needs_save = true
	if stored_native_id <= 0 or TestDatabase.is_native_id_registered(stored_native_id):
		stored_native_id = TestDatabase.get_next_native_id()
		if stored_native_id <= 0:
			load_error = "커리어 선수의 Open Football native_id를 할당할 수 없습니다."
			profile.clear()
			return false
		profile_needs_save = true
	# Godot JSON may parse large unsigned IDs as floating-point values.
	# Keep the canonical profile and every native payload integer-typed.
	profile["native_id"] = stored_native_id
	profile["age"] = clampi(int(profile.get("age", 18)), 16, 45)
	if not _has_valid_source_attributes(profile):
		profile["source_attributes"] = _build_initial_source_attributes(position_code, int(profile.get("age", 18)), int(profile.get("height_cm", 180)), int(profile.get("weight_kg", 75)))
		if profile["source_attributes"].is_empty():
			load_error = "커리어 선수의 초기 능력치를 생성할 수 없습니다."
			profile.clear()
			return false
		profile_needs_save = true
	if not profile.has("fm_ca") or not profile.has("fm_pa"):
		var ability_ratings := _build_initial_ability_ratings(position_code)
		profile["fm_ca"] = int(ability_ratings.get("fm_ca", 50))
		profile["fm_pa"] = int(ability_ratings.get("fm_pa", profile["fm_ca"]))
		profile_needs_save = true
	if int(profile.get("fm_pa", 1)) < int(profile.get("fm_ca", 1)):
		profile["fm_pa"] = int(profile.get("fm_ca", 50))
		profile_needs_save = true
	if profile_needs_save and not save_profile():
		return false
	print("[CareerProfile] PROFILE_LOADED name=", player_name, " club=", club_id,
		" native_id=", stored_native_id, " attributes_frozen=", _has_valid_source_attributes(profile))
	return true

func create_profile(data: Dictionary) -> bool:
	var player_name := str(data.get("name", "")).strip_edges()
	var club_id := str(data.get("club_id", "")).strip_edges()
	var position_code := str(data.get("position_code", "ST"))
	var position := _position_group_for_code(position_code)
	var height_cm := clampi(int(data.get("height_cm", 180)), 160, 200)
	var weight_kg := clampi(int(data.get("weight_kg", 75)), 55, 110)
	var number := int(data.get("shirt_number", 10))
	if player_name.is_empty() or TestDatabase.get_team(club_id).is_empty():
		load_error = "선수 이름 또는 소속 구단이 올바르지 않습니다."
		return false
	if position_code not in POSITION_CODES or number < 1 or number > 99:
		load_error = "세부 포지션 또는 등번호가 올바르지 않습니다."
		return false
	var native_id := TestDatabase.get_next_native_id()
	if native_id <= 0 or TestDatabase.is_native_id_registered(native_id):
		load_error = "커리어 선수의 고유 native_id를 할당할 수 없습니다."
		return false
	profile = {
		"name": player_name,
		"native_id": native_id,
		"age": clampi(int(data.get("age", 18)), 16, 45),
		"club_id": club_id,
		"position": position,
		"position_code": position_code,
		"fm_positions": [],
		"fm_position_levels": {},
		"height_cm": height_cm,
		"weight_kg": weight_kg,
		"shirt_number": number,
		"preferred_foot": str(data.get("preferred_foot", "오른발")),
		"photo_path": str(data.get("photo_path", "")),
		"created_season": 2027
	}
	profile["source_attributes"] = _build_initial_source_attributes(position_code, int(profile["age"]), height_cm, weight_kg)
	var ability_ratings := _build_initial_ability_ratings(position_code)
	profile["fm_position_levels"] = _build_position_familiarity(position_code, int(ability_ratings.get("fm_pa", 65)))
	profile["fm_positions"] = profile["fm_position_levels"].keys()
	profile["fm_ca"] = int(ability_ratings.get("fm_ca", 50))
	profile["fm_pa"] = int(ability_ratings.get("fm_pa", profile["fm_ca"]))
	if profile["source_attributes"].is_empty() or not _has_valid_source_attributes(profile):
		profile.clear()
		load_error = "Open Football 포지션 가중치 기반 초기 능력치 생성 또는 검증에 실패했습니다."
		return false
	print("[CareerProfile] PLAYER_PROFILE_ATTRIBUTES_GENERATED position_code=", position_code,
		" secondary_positions=", profile["fm_positions"].size() - 1,
		" height_cm=", height_cm, " weight_kg=", weight_kg,
		" position_weights=OpenFootball.PositionWeights individual_variation=true")
	if not save_profile():
		return false
	var career_native_id := int(profile.get("native_id", 0))
	# Snapshot all prior career data so a failure in any subsystem can roll back
	# the entire new-career transaction, not only the failing subsystem.
	var previous_matches: Dictionary = PlayerCareerStats.matches.duplicate(true)
	var previous_player_states: Dictionary = PlayerCareerState.player_states.duplicate(true)
	var previous_growth_players: Dictionary = PlayerCareerGrowth.players.duplicate(true)
	var previous_applied_fixture_ids: Dictionary = PlayerCareerState.applied_fixture_ids.duplicate(true)
	var previous_game_state: Dictionary = GameState._data.duplicate(true)
	var previous_fixtures: Dictionary = SeasonSchedule.fixtures.duplicate(true)
	var previous_selected_fixture_id := SeasonSchedule.get_selected_fixture_id()
	# Reset every persisted career subsystem before exposing the new career.
	if not PlayerCareerStats.reset_for_new_career():
		load_error = "새 커리어 경기 기록 초기화 실패: " + PlayerCareerStats.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_growth_players, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=PlayerCareerStats " + load_error)
		return false
	if not PlayerCareerState.reset_for_new_career():
		load_error = "새 커리어 선수 상태 초기화 실패: " + PlayerCareerState.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_growth_players, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=PlayerCareerState " + load_error)
		return false
	if not PlayerCareerGrowth.reset_for_new_career(career_native_id):
		load_error = "새 커리어 훈련 경험치 초기화 실패: " + PlayerCareerGrowth.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_growth_players, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=PlayerCareerGrowth " + load_error)
		return false
	if not GameState.reset_for_new_career(career_native_id):
		load_error = "새 커리어 날짜/훈련 초기화 실패: " + GameState.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_growth_players, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=GameState " + load_error)
		return false
	if not SeasonSchedule.reset_progress_for_new_career():
		load_error = "새 커리어 일정 초기화 실패: " + SeasonSchedule.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_growth_players, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=SeasonSchedule " + load_error)
		return false
	print("[CareerProfile] NEW_CAREER_RESET_COMPLETE club=", club_id,
		" native_id=", career_native_id, " fixtures=", SeasonSchedule.fixtures.size(),
		" matches=0 current_date=", GameState.get_current_date())
	return true


func _rollback_new_career_reset(previous_matches: Dictionary,
		previous_player_states: Dictionary, previous_applied_fixture_ids: Dictionary,
		previous_growth_players: Dictionary, previous_game_state: Dictionary, previous_fixtures: Dictionary,
		previous_selected_fixture_id: String) -> void:
	PlayerCareerStats.matches = previous_matches.duplicate(true)
	PlayerCareerStats.save_stats()
	PlayerCareerState.player_states = previous_player_states.duplicate(true)
	PlayerCareerState.applied_fixture_ids = previous_applied_fixture_ids.duplicate(true)
	PlayerCareerState.save_state()
	PlayerCareerGrowth.players = previous_growth_players.duplicate(true)
	PlayerCareerGrowth.save_growth()
	GameState._data = previous_game_state.duplicate(true)
	GameState._save()
	SeasonSchedule.fixtures = previous_fixtures.duplicate(true)
	SeasonSchedule.selected_fixture_id = previous_selected_fixture_id
	SeasonSchedule.save_schedule()
	SeasonSchedule.set_selected_fixture_id(previous_selected_fixture_id)
	print("[CareerProfile] NEW_CAREER_RESET_ROLLED_BACK")

func _has_valid_source_attributes(value: Dictionary) -> bool:
	var attributes: Variant = value.get("source_attributes", null)
	if not attributes is Dictionary:
		return false
	for group_spec in [{"name":"technical","keys":TECHNICAL_KEYS},{"name":"mental","keys":MENTAL_KEYS},{"name":"physical","keys":PHYSICAL_KEYS}]:
		var group: Variant = attributes.get(group_spec["name"], null)
		if not group is Dictionary:
			return false
		for key in group_spec["keys"]:
			if not group.has(key) or float(group[key]) < 1.0 or float(group[key]) > 99.0:
				return false
	var goalkeeper: Variant = attributes.get("goalkeeping", null)
	if not goalkeeper is Dictionary:
		return false
	if str(value.get("position", "FW")) == "GK":
		for key in GOALKEEPING_KEYS:
			if not goalkeeper.has(key) or float(goalkeeper[key]) < 1.0 or float(goalkeeper[key]) > 99.0:
				return false
	elif not goalkeeper.is_empty():
		return false
	return true

func _position_group_for_code(position_code: String) -> String:
	if position_code == "GK":
		return "GK"
	if position_code in ["SW", "DL", "DCL", "DC", "DCR", "DR"]:
		return "DF"
	if position_code in ["DM", "ML", "MCL", "MC", "MCR", "MR", "AML", "AMC", "AMR", "WL", "WR"]:
		return "MF"
	return "FW"


func _legacy_position_code(position: String, legacy_role: String) -> String:
	match position:
		"GK":
			return "GK"
		"DF":
			if legacy_role == "풀백":
				return "DL"
			if legacy_role == "윙백":
				return "WL"
			return "DC"
		"MF":
			match legacy_role:
				"수비형 미드필더":
					return "DM"
				"공격형 미드필더":
					return "AMC"
				"측면 미드필더":
					return "ML"
				_:
					return "MC"
		"FW":
			if legacy_role == "윙어":
				return "FL"
			if legacy_role == "세컨드 스트라이커":
				return "FC"
			return "ST"
	return "ST"


func _build_position_familiarity(primary_code: String, potential_ability: int) -> Dictionary:
	var levels: Dictionary = {}
	levels[primary_code] = 20
	match primary_code:
		"DC":
			levels["DCL"] = randi_range(17, 20)
			levels["DCR"] = randi_range(17, 20)
		"MC":
			levels["MCL"] = randi_range(17, 20)
			levels["MCR"] = randi_range(17, 20)
	var adjacent: Array = []
	match primary_code:
		"DC":
			adjacent = ["DM"]
		"DCL":
			adjacent = ["DC", "DL"]
		"DCR":
			adjacent = ["DC", "DR"]
		"DL":
			adjacent = ["WL"]
		"DR":
			adjacent = ["WR"]
		"DM":
			adjacent = ["MC"]
		"ML":
			adjacent = ["AML"]
		"MR":
			adjacent = ["AMR"]
		"MC":
			adjacent = ["DM"] if randi_range(0, 1) == 0 else ["AMC"]
		"MCL":
			adjacent = ["MC", "ML"]
		"MCR":
			adjacent = ["MC", "MR"]
		"AML":
			adjacent = ["ML"]
		"AMC":
			adjacent = ["MC"]
		"AMR":
			adjacent = ["MR"]
		"WL":
			adjacent = ["DL"]
		"WR":
			adjacent = ["DR"]
		"ST":
			adjacent = ["FC"]
		"FC":
			adjacent = ["ST"]
		"FL":
			adjacent = ["AML"]
		"FR":
			adjacent = ["AMR"]
	if not adjacent.is_empty() and randf() < 0.40:
		var picked := str(adjacent[randi_range(0, adjacent.size() - 1)])
		if not levels.has(picked):
			levels[picked] = randi_range(14, 18)
	var opposite := {"DL":"DR","DR":"DL","WL":"WR","WR":"WL","ML":"MR","MR":"ML","AML":"AMR","AMR":"AML","FL":"FR","FR":"FL"}
	if opposite.has(primary_code) and randf() < 0.15:
		levels[str(opposite[primary_code])] = randi_range(12, 16)
	var extra_code := ""
	match primary_code:
		"DC":
			extra_code = "SW"
		"DCL":
			extra_code = "DCR"
		"DCR":
			extra_code = "DCL"
		"DL":
			extra_code = "ML"
		"DR":
			extra_code = "MR"
		"DM":
			extra_code = "DC"
		"MC":
			extra_code = "DM" if randi_range(0, 1) == 0 else "AMC"
		"ML":
			extra_code = "WL"
		"MR":
			extra_code = "WR"
		"WL":
			extra_code = "ML"
		"WR":
			extra_code = "MR"
		"AML":
			extra_code = "FL"
		"AMC":
			extra_code = "ST"
		"AMR":
			extra_code = "FR"
		"ST":
			extra_code = "AMC"
		"FL":
			extra_code = "FC"
		"FC":
			extra_code = "AMC"
		"FR":
			extra_code = "FC"
	var versatility_chance := mini(floori(float(potential_ability) * float(potential_ability) / 800.0), 35)
	if not extra_code.is_empty() and randf() * 100.0 < float(versatility_chance) and not levels.has(extra_code):
		var min_level := 10 + mini(floori(float(potential_ability) / 30.0), 6)
		var max_level := 14 + mini(floori(float(potential_ability) / 50.0), 4)
		levels[extra_code] = randi_range(min_level, maxi(max_level, min_level + 1))
	return levels

func _position_sample_codes(position_code: String) -> Array[String]:
	var aliases := {
		"DCL": ["DCL", "DC"], "DCR": ["DCR", "DC"],
		"MCL": ["MCL", "MC"], "MCR": ["MCR", "MC"],
		"WL": ["WL", "WBL", "DL"], "WR": ["WR", "WBR", "DR"],
		"SW": ["SW", "DC"], "FC": ["FC", "ST"]
	}
	if aliases.has(position_code):
		var alias_values: Array[String] = []
		for value in aliases[position_code]:
			alias_values.append(str(value))
		return alias_values
	var fallback_values: Array[String] = []
	fallback_values.append(position_code)
	return fallback_values


func _position_player_rows(position_code: String) -> Array[Dictionary]:
	var exact_rows: Array[Dictionary] = []
	var sample_codes := _position_sample_codes(position_code)
	for player in TestDatabase.players:
		if not bool(player.get("is_real_player", true)):
			continue
		var listed: Variant = player.get("fm_positions", [])
		if listed is Array:
			for code in sample_codes:
				if code in listed:
					exact_rows.append(player)
					break
	if not exact_rows.is_empty():
		return exact_rows
	var group_rows: Array[Dictionary] = []
	var expected_group := _position_group_for_code(position_code)
	for player in TestDatabase.players:
		if bool(player.get("is_real_player", true)) and str(player.get("position", "")) == expected_group:
			group_rows.append(player)
	return group_rows


func _position_samples(position_code: String) -> Array[Dictionary]:
	var samples: Array[Dictionary] = []
	for player in _position_player_rows(position_code):
		var attributes: Variant = player.get("source_attributes", null)
		if attributes is Dictionary:
			samples.append(attributes)
	return samples


func _position_weights(position_code: String) -> Array:
	if not ClassDB.class_exists("OpenFootballRuntime"):
		GDExtensionManager.load_extension("res://fc_sim_native.gdextension")
	if not ClassDB.class_exists("OpenFootballRuntime"):
		return []
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		return []
	if not runtime.has_method("get_position_attribute_weights"):
		return []
	var raw := str(runtime.call("get_position_attribute_weights", position_code))
	var parsed: Variant = JSON.parse_string(raw)
	return parsed if parsed is Array and parsed.size() == 37 else []


func _attribute_with_position_profile(samples: Array[Dictionary], group_name: String, key: String,
		weight_index: int, weights: Array, age_adjustment: float, height_cm: int, weight_kg: int) -> int:
	var baseline := _average_attribute(samples, group_name, key, 0.0)
	if baseline <= 0:
		return 0
	var position_weight := float(weights[weight_index]) if weight_index < weights.size() else 1.0
	var position_adjustment := (position_weight - 1.0) * 7.0
	var noise := randf_range(-4.5, 4.5)
	var height_delta := (float(height_cm) - 180.0) / 10.0
	var expected_weight := pow(float(height_cm) / 100.0, 2.0) * 22.0
	var build_delta := (float(weight_kg) - expected_weight) / 5.0
	var body_adjustment := 0.0
	match key:
		"jumping_reach":
			body_adjustment += height_delta * 2.0
		"heading":
			body_adjustment += height_delta * 0.8
		"strength":
			body_adjustment += height_delta * 0.35 + build_delta * 0.8
		"acceleration":
			body_adjustment -= height_delta * 0.55 + build_delta * 0.35
		"agility":
			body_adjustment -= height_delta * 0.45 + build_delta * 0.35
		"balance":
			body_adjustment -= height_delta * 0.25 + build_delta * 0.25
	return clampi(roundi(float(baseline) + position_adjustment + noise + age_adjustment + body_adjustment), 1, 99)


func _build_initial_source_attributes(position_code: String, age: int, height_cm: int, weight_kg: int) -> Dictionary:
	if not TestDatabase.loaded:
		return {}
	var samples := _position_samples(position_code)
	if samples.is_empty():
		return {}
	var weights := _position_weights(position_code)
	if weights.is_empty():
		push_error("[CareerProfile] OPEN_FOOTBALL_POSITION_WEIGHTS_UNAVAILABLE code=" + position_code)
		return {}
	var result := {"technical": {}, "mental": {}, "physical": {}, "goalkeeping": {}}
	var physical_adjustment := clampf((24.0 - float(age)) * 0.45, -8.0, 3.6)
	var mental_adjustment := clampf((27.0 - float(age)) * 0.25, -4.5, 2.75)
	for i in range(TECHNICAL_KEYS.size()):
		var key := str(TECHNICAL_KEYS[i])
		result["technical"][key] = _attribute_with_position_profile(samples, "technical", key, i, weights, 0.0, height_cm, weight_kg)
	for i in range(MENTAL_KEYS.size()):
		var key := str(MENTAL_KEYS[i])
		result["mental"][key] = _attribute_with_position_profile(samples, "mental", key, 14 + i, weights, mental_adjustment, height_cm, weight_kg)
	for i in range(PHYSICAL_KEYS.size()):
		var key := str(PHYSICAL_KEYS[i])
		result["physical"][key] = _attribute_with_position_profile(samples, "physical", key, 28 + i, weights, physical_adjustment, height_cm, weight_kg)
	_apply_individual_attribute_variation(result, weights)
	if position_code == "GK":
		for key in GOALKEEPING_KEYS:
			var base := _average_attribute(samples, "goalkeeping", key, mental_adjustment)
			if key == "aerial_reach":
				base = clampi(base + roundi((float(height_cm) - 180.0) / 10.0 * 1.4), 1, 99)
			result["goalkeeping"][key] = clampi(base + randi_range(-3, 3), 1, 99)
	return result


func _apply_individual_attribute_variation(attributes: Dictionary, weights: Array) -> void:
	# Open Football gives each player a different technical / mental / physical
	# bias, then assigns a handful of personal strengths and weaknesses.
	var group_bias := {
		"technical": randf_range(0.85, 1.15),
		"mental": randf_range(0.85, 1.15),
		"physical": randf_range(0.80, 1.20)
	}
	for group_name in ["technical", "mental", "physical"]:
		for key in attributes[group_name]:
			var current := float(attributes[group_name][key])
			attributes[group_name][key] = clampi(roundi(50.0 + (current - 50.0) * float(group_bias[group_name])), 1, 99)
	var indices: Array[int] = []
	for i in range(36):
		indices.append(i)
	indices.shuffle()
	indices.sort_custom(func(a: int, b: int) -> bool: return float(weights[a]) > float(weights[b]))
	var strength_count := randi_range(2, 4)
	var weakness_count := randi_range(2, 4)
	for i in range(strength_count):
		var index := indices[i]
		var group_name := "technical" if index < 14 else ("mental" if index < 28 else "physical")
		var key_index := index if index < 14 else (index - 14 if index < 28 else index - 28)
		var keys: Array = TECHNICAL_KEYS if group_name == "technical" else (MENTAL_KEYS if group_name == "mental" else PHYSICAL_KEYS)
		var key := str(keys[key_index])
		attributes[group_name][key] = clampi(int(attributes[group_name][key]) + randi_range(2, 5), 1, 99)
	for i in range(weakness_count):
		var index := indices[35 - i]
		var group_name := "technical" if index < 14 else ("mental" if index < 28 else "physical")
		var key_index := index if index < 14 else (index - 14 if index < 28 else index - 28)
		var keys: Array = TECHNICAL_KEYS if group_name == "technical" else (MENTAL_KEYS if group_name == "mental" else PHYSICAL_KEYS)
		var key := str(keys[key_index])
		attributes[group_name][key] = clampi(int(attributes[group_name][key]) - randi_range(2, 4), 1, 99)


func _average_attribute(samples: Array[Dictionary], group_name: String, key: String, age_adjustment: float) -> int:
	var total := 0.0
	var count := 0
	for attributes in samples:
		var group: Variant = attributes.get(group_name, null)
		if group is Dictionary and group.has(key):
			total += float(group[key])
			count += 1
	if count == 0:
		return 0
	return clampi(roundi(total / float(count) + age_adjustment), 1, 99)


func _build_initial_ability_ratings(position_code: String) -> Dictionary:
	var current_total := 0.0
	var potential_total := 0.0
	var count := 0
	for player in _position_player_rows(position_code):
		var current_raw: Variant = player.get("fm_ca", null)
		if current_raw == null:
			continue
		var current_value := float(current_raw)
		var potential_raw: Variant = player.get("fm_pa", current_value)
		var potential_value := float(potential_raw)
		if not is_finite(current_value) or not is_finite(potential_value):
			continue
		current_total += clampf(current_value, 1.0, 99.0)
		potential_total += clampf(potential_value, 1.0, 99.0)
		count += 1
	if count <= 0:
		return {"fm_ca": 50, "fm_pa": 65}
	var current_ability := clampi(roundi(current_total / float(count)), 1, 99)
	var potential_ability := clampi(roundi(potential_total / float(count)), current_ability, 99)
	return {"fm_ca": current_ability, "fm_pa": potential_ability}


func preview_body_attributes(height_cm: int, weight_kg: int) -> Dictionary:
	var result: Dictionary = profile.get("source_attributes", {}).duplicate(true)
	if result.is_empty():
		return {}
	var old_height := clampi(int(profile.get("height_cm", 180)), 160, 200)
	var old_weight := clampi(int(profile.get("weight_kg", 75)), 55, 110)
	var old_height_delta := (float(old_height) - 180.0) / 10.0
	var new_height_delta := (float(height_cm) - 180.0) / 10.0
	var old_expected := pow(float(old_height) / 100.0, 2.0) * 22.0
	var new_expected := pow(float(height_cm) / 100.0, 2.0) * 22.0
	var old_build := (float(old_weight) - old_expected) / 5.0
	var new_build := (float(weight_kg) - new_expected) / 5.0
	var delta := {
		"jumping_reach": (new_height_delta - old_height_delta) * 2.0,
		"strength": (new_height_delta - old_height_delta) * 0.35 + (new_build - old_build) * 0.8,
		"acceleration": -((new_height_delta - old_height_delta) * 0.55 + (new_build - old_build) * 0.35),
		"agility": -((new_height_delta - old_height_delta) * 0.45 + (new_build - old_build) * 0.35),
		"balance": -((new_height_delta - old_height_delta) * 0.25 + (new_build - old_build) * 0.25)
	}
	for key in delta:
		var old_value := float(result.get("physical", {}).get(key, 0.0))
		result["physical"][key] = clampi(roundi(old_value + float(delta[key])), 1, 99)
	var heading_delta := (new_height_delta - old_height_delta) * 0.8
	result["technical"]["heading"] = clampi(roundi(float(result["technical"].get("heading", 0.0)) + heading_delta), 1, 99)
	var goalkeeping: Dictionary = result.get("goalkeeping", {})
	if not goalkeeping.is_empty() and goalkeeping.has("aerial_reach"):
		var aerial_reach_delta := (new_height_delta - old_height_delta) * 1.4
		goalkeeping["aerial_reach"] = clampi(roundi(float(goalkeeping["aerial_reach"]) + aerial_reach_delta), 1, 99)
		result["goalkeeping"] = goalkeeping
	return result


func update_body_measurements(height_cm: int, weight_kg: int, photo_path: String = "") -> bool:
	if profile.is_empty() or not PlayerCareerState.loaded:
		load_error = "선수 프로필 또는 선수 상태 시스템이 준비되지 않았습니다."
		return false
	var next_height := clampi(height_cm, 160, 200)
	var next_weight := clampi(weight_kg, 55, 110)
	var next_attributes := preview_body_attributes(next_height, next_weight)
	if next_attributes.is_empty():
		load_error = "신체 조건 변경 능력치를 계산할 수 없습니다."
		return false
	var native_id := int(profile.get("native_id", 0))
	if not PlayerCareerGrowth.loaded:
		load_error = "훈련 경험치 보존 검증 시스템이 준비되지 않았습니다."
		return false
	var previous_growth := PlayerCareerGrowth.get_growth_state(native_id)
	var previous_profile := profile.duplicate(true)
	var previous_state := PlayerCareerState.get_player_state_by_native_id(native_id)
	var next_state := previous_state.duplicate(true)
	var skills: Variant = next_state.get("of_player_skills", {})
	if skills is Dictionary:
		var old_source: Dictionary = profile.get("source_attributes", {})
		var old_physical: Dictionary = old_source.get("physical", {})
		var new_physical: Dictionary = next_attributes.get("physical", {})
		var mappings := {"acceleration":"acceleration","agility":"agility","balance":"balance","jumping_reach":"jumping","strength":"strength"}
		if skills.get("physical", {}) is Dictionary:
			var physical: Dictionary = skills.get("physical", {}).duplicate(true)
			for source_key in mappings:
				var engine_key := str(mappings[source_key])
				if physical.has(engine_key):
					var raw_delta := float(new_physical.get(source_key, old_physical.get(source_key, 0.0))) - float(old_physical.get(source_key, 0.0))
					physical[engine_key] = clampf(float(physical[engine_key]) + raw_delta * (19.0 / 98.0), 1.0, 20.0)
			skills["physical"] = physical
		var old_technical: Dictionary = old_source.get("technical", {})
		var new_technical: Dictionary = next_attributes.get("technical", {})
		if skills.get("technical", {}) is Dictionary:
			var technical: Dictionary = skills.get("technical", {}).duplicate(true)
			if technical.has("heading"):
				var heading_delta := float(new_technical.get("heading", old_technical.get("heading", 0.0))) - float(old_technical.get("heading", 0.0))
				technical["heading"] = clampf(float(technical["heading"]) + heading_delta * (19.0 / 98.0), 1.0, 20.0)
			skills["technical"] = technical
		var old_goalkeeping: Dictionary = old_source.get("goalkeeping", {})
		var new_goalkeeping: Dictionary = next_attributes.get("goalkeeping", {})
		if skills.get("goalkeeping", {}) is Dictionary and old_goalkeeping.has("aerial_reach") and new_goalkeeping.has("aerial_reach"):
			var goalkeeping: Dictionary = skills.get("goalkeeping", {}).duplicate(true)
			if goalkeeping.has("aerial_reach"):
				var aerial_delta := float(new_goalkeeping["aerial_reach"]) - float(old_goalkeeping["aerial_reach"])
				goalkeeping["aerial_reach"] = clampf(float(goalkeeping["aerial_reach"]) + aerial_delta * (19.0 / 98.0), 1.0, 20.0)
			skills["goalkeeping"] = goalkeeping
		next_state["of_player_skills"] = skills.duplicate(true)
	profile["height_cm"] = next_height
	profile["weight_kg"] = next_weight
	profile["source_attributes"] = next_attributes
	if not photo_path.is_empty():
		profile["photo_path"] = photo_path
	if not PlayerCareerState.set_player_state_by_native_id(native_id, next_state):
		profile = previous_profile
		load_error = "변경된 선수 능력치를 저장하지 못했습니다: " + PlayerCareerState.load_error
		return false
	if not save_profile():
		profile = previous_profile
		PlayerCareerState.set_player_state_by_native_id(native_id, previous_state)
		return false
	var current_growth := PlayerCareerGrowth.get_growth_state(native_id)
	if current_growth != previous_growth:
		profile = previous_profile
		PlayerCareerState.set_player_state_by_native_id(native_id, previous_state)
		save_profile()
		load_error = "신체 정보 변경 중 훈련 경험치/이력이 변경되어 작업을 롤백했습니다."
		push_error("[CareerProfile] BODY_EDIT_GROWTH_MUTATION_DETECTED native_id=" + str(native_id))
		return false
	var growth_xp: Dictionary = current_growth.get("attribute_xp", {})
	print("[CareerProfile] PLAYER_BODY_EDIT_SAVED native_id=", native_id,
		" height_cm=", next_height, " weight_kg=", next_weight,
		" training_growth_preserved=true training_sessions=", current_growth.get("training_sessions", 0),
		" attribute_xp_keys=", growth_xp.size(), " history_entries=", current_growth.get("history", []).size(),
		" photo_changed=", not photo_path.is_empty())
	return true

func save_profile() -> bool:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		load_error = "커리어 프로필 저장 실패: " + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"schema_version": SCHEMA_VERSION, "profile": profile}, "\t"))
	file.close()
	load_error = ""
	print("[CareerProfile] PROFILE_SAVED name=", profile.get("name", ""), " club=", profile.get("club_id", ""), " native_id=", profile.get("native_id", 0))
	return true

func delete_profile() -> bool:
	profile.clear()
	if FileAccess.file_exists(save_path):
		var error := DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		if error != OK:
			load_error = "커리어 프로필 삭제 실패: " + error_string(error)
			return false
	print("[CareerProfile] PROFILE_DELETED")
	return true

func get_profile() -> Dictionary:
	return profile.duplicate(true)
