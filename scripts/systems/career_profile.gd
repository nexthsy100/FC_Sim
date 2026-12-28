extends Node
## 사용자 생성 커리어 주인공을 선수 DB와 분리해 저장한다.

var save_path: String = "user://career_profile.json"
const SCHEMA_VERSION := 1
const TECHNICAL_KEYS := ["corners","crossing","dribbling","finishing","first_touch","free_kick_taking","heading","long_shots","long_throws","marking","passing","penalty_taking","tackling","technique"]
const MENTAL_KEYS := ["aggression","anticipation","bravery","composure","concentration","decisions","determination","flair","leadership","off_the_ball","positioning","teamwork","vision","work_rate"]
const PHYSICAL_KEYS := ["acceleration","agility","balance","jumping_reach","natural_fitness","pace","stamina","strength"]
const GOALKEEPING_KEYS := ["aerial_reach","command_of_area","communication","eccentricity","handling","kicking","one_on_ones","reflexes","rushing_out","punching","throwing"]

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
	if not parsed is Dictionary or int(parsed.get("schema_version", 0)) != SCHEMA_VERSION:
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
	var profile_needs_save := false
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
		profile["source_attributes"] = _build_initial_source_attributes(str(profile.get("position", "FW")), int(profile.get("age", 18)))
		if profile["source_attributes"].is_empty():
			load_error = "커리어 선수의 초기 능력치를 생성할 수 없습니다."
			profile.clear()
			return false
		profile_needs_save = true
	if not profile.has("fm_ca") or not profile.has("fm_pa"):
		var ability_ratings := _build_initial_ability_ratings(str(profile.get("position", "FW")))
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
	var position := str(data.get("position", "FW"))
	var number := int(data.get("shirt_number", 10))
	if player_name.is_empty() or TestDatabase.get_team(club_id).is_empty():
		load_error = "선수 이름 또는 소속 구단이 올바르지 않습니다."
		return false
	if position not in ["GK", "DF", "MF", "FW"] or number < 1 or number > 99:
		load_error = "포지션 또는 등번호가 올바르지 않습니다."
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
		"role": str(data.get("role", "")),
		"shirt_number": number,
		"preferred_foot": str(data.get("preferred_foot", "오른발")),
		"photo_path": str(data.get("photo_path", "")),
		"created_season": 2027
	}
	profile["source_attributes"] = _build_initial_source_attributes(position, int(profile["age"]))
	var ability_ratings := _build_initial_ability_ratings(position)
	profile["fm_ca"] = int(ability_ratings.get("fm_ca", 50))
	profile["fm_pa"] = int(ability_ratings.get("fm_pa", profile["fm_ca"]))
	if profile["source_attributes"].is_empty():
		profile.clear()
		load_error = "포지션 평균 기반 초기 능력치 생성에 실패했습니다."
		return false
	if not save_profile():
		return false
	var career_native_id := int(profile.get("native_id", 0))
	# Snapshot all prior career data so a failure in any subsystem can roll back
	# the entire new-career transaction, not only the failing subsystem.
	var previous_matches: Dictionary = PlayerCareerStats.matches.duplicate(true)
	var previous_player_states: Dictionary = PlayerCareerState.player_states.duplicate(true)
	var previous_applied_fixture_ids: Dictionary = PlayerCareerState.applied_fixture_ids.duplicate(true)
	var previous_game_state: Dictionary = GameState._data.duplicate(true)
	var previous_fixtures: Dictionary = SeasonSchedule.fixtures.duplicate(true)
	var previous_selected_fixture_id := SeasonSchedule.get_selected_fixture_id()
	# Reset every persisted career subsystem before exposing the new career.
	if not PlayerCareerStats.reset_for_new_career():
		load_error = "새 커리어 경기 기록 초기화 실패: " + PlayerCareerStats.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=PlayerCareerStats " + load_error)
		return false
	if not PlayerCareerState.reset_for_new_career():
		load_error = "새 커리어 선수 상태 초기화 실패: " + PlayerCareerState.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=PlayerCareerState " + load_error)
		return false
	if not GameState.reset_for_new_career(career_native_id):
		load_error = "새 커리어 날짜/훈련 초기화 실패: " + GameState.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_game_state, previous_fixtures,
			previous_selected_fixture_id)
		delete_profile()
		push_error("[CareerProfile] NEW_CAREER_RESET_FAILED subsystem=GameState " + load_error)
		return false
	if not SeasonSchedule.reset_progress_for_new_career():
		load_error = "새 커리어 일정 초기화 실패: " + SeasonSchedule.load_error
		_rollback_new_career_reset(previous_matches, previous_player_states,
			previous_applied_fixture_ids, previous_game_state, previous_fixtures,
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
		previous_game_state: Dictionary, previous_fixtures: Dictionary,
		previous_selected_fixture_id: String) -> void:
	PlayerCareerStats.matches = previous_matches.duplicate(true)
	PlayerCareerStats.save_stats()
	PlayerCareerState.player_states = previous_player_states.duplicate(true)
	PlayerCareerState.applied_fixture_ids = previous_applied_fixture_ids.duplicate(true)
	PlayerCareerState.save_state()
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

func _build_initial_source_attributes(position: String, age: int) -> Dictionary:
	if not TestDatabase.loaded:
		return {}
	var samples: Array[Dictionary] = []
	for player in TestDatabase.players:
		if not bool(player.get("is_real_player", true)) or str(player.get("position", "")) != position:
			continue
		var attributes: Variant = player.get("source_attributes", null)
		if attributes is Dictionary:
			samples.append(attributes)
	if samples.is_empty():
		return {}
	var result := {"technical": {}, "mental": {}, "physical": {}, "goalkeeping": {}}
	var physical_adjustment := clampf((24.0 - float(age)) * 0.45, -8.0, 3.6)
	var mental_adjustment := clampf((27.0 - float(age)) * 0.25, -4.5, 2.75)
	for key in TECHNICAL_KEYS:
		result["technical"][key] = _average_attribute(samples, "technical", key, 0.0)
	for key in MENTAL_KEYS:
		result["mental"][key] = _average_attribute(samples, "mental", key, mental_adjustment)
	for key in PHYSICAL_KEYS:
		result["physical"][key] = _average_attribute(samples, "physical", key, physical_adjustment)
	if position == "GK":
		for key in GOALKEEPING_KEYS:
			result["goalkeeping"][key] = _average_attribute(samples, "goalkeeping", key, mental_adjustment)
	return result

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

func _build_initial_ability_ratings(position: String) -> Dictionary:
	var current_total := 0.0
	var potential_total := 0.0
	var count := 0
	for player in TestDatabase.players:
		if not bool(player.get("is_real_player", true)) or str(player.get("position", "")) != position:
			continue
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
