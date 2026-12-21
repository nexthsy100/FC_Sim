extends SceneTree
## Runtime smoke test for all seven FC-origin 3D training screens.
## Temporarily swaps game_state data in memory only. No reward/session is completed or saved.

const TRAINING_CASES: Array[Dictionary] = [
	{"name":"골 결정력", "training_name":"골 결정력", "path":"res://scenes/training/finishing_training_3d.tscn", "kind":"field", "training_id":"finishing"},
	{"name":"프리킥", "training_name":"프리킥", "path":"res://scenes/training/free_kick_training_3d_v2.tscn", "kind":"field", "training_id":"free_kick"},
	{"name":"중거리 슈팅", "training_name":"중거리 슈팅", "path":"res://scenes/training/long_shooting_training.tscn", "kind":"field", "training_id":"mid_range"},
	{"name":"드리블", "training_name":"드리블", "path":"res://scenes/training/dribbling_training_3d.tscn", "kind":"dribble", "training_id":"dribbling"},
	{"name":"크로스", "training_name":"크로스", "path":"res://scenes/training/crossing_training.tscn", "kind":"field", "training_id":"crossing"},
	{"name":"스피드", "path":"res://scenes/training3d/worlds/speed_training_3d.tscn", "kind":"speed"},
	{"name":"근력(스테미너)", "path":"res://scenes/training3d/worlds/strength_training.tscn", "kind":"strength"}
]

const GROWTH_ALIASES: Array[String] = [
	"free_kick_accuracy", "curve", "shot_power", "long_shooting",
	"shooting", "dribble", "ball_control", "sprint_speed", "jumping",
	"short_passing", "long_passing"
]

var failures: Array[String] = []
var career_profile: Variant
var game_state: Variant
var season_schedule: Variant
var player_career_state: Variant
var player_career_growth: Variant


func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[TRAINING_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[TRAINING_CHECK_FAILED] " + label)

func _run() -> void:
	career_profile = root.get_node_or_null("CareerProfile")
	game_state = root.get_node_or_null("GameState")
	season_schedule = root.get_node_or_null("SeasonSchedule")
	player_career_state = root.get_node_or_null("PlayerCareerState")
	player_career_growth = root.get_node_or_null("PlayerCareerGrowth")
	_check(career_profile != null and game_state != null and season_schedule != null
		and player_career_state != null and player_career_growth != null,
		"AUTOLOAD_NODES_AVAILABLE")
	if failures.size() > 0:
		_finish()
		return

	print("[FC_3D_TRAINING_RUNTIME_VERIFY] Godot=", Engine.get_version_info().string)
	print("[FC_3D_TRAINING_RUNTIME_VERIFY] No match simulation. No training reward/session save.")

	if not career_profile.has_profile():
		_check(false, "CAREER_PROFILE_NOT_AVAILABLE")
		_finish()
		return
	if not game_state.loaded:
		_check(false, "TRAINING_STATE_NOT_LOADED: " + str(game_state.load_error))
		_finish()
		return
	if not season_schedule.loaded:
		_check(false, "SEASON_SCHEDULE_NOT_LOADED: " + str(season_schedule.load_error))
		_finish()
		return
	if not player_career_state.loaded or not player_career_growth.loaded:
		_check(false, "CAREER_STATE_OR_GROWTH_NOT_LOADED")
		_finish()
		return

	var profile: Dictionary = career_profile.get_profile()
	var native_id := int(profile.get("native_id", 0))
	var original_training_data: Dictionary = game_state._data.duplicate(true)
	var original_profile_attributes: Dictionary = profile.get("source_attributes", {}).duplicate(true)
	var original_player_state: Dictionary = player_career_state.get_player_state_by_native_id(native_id).duplicate(true)
	var original_growth_state: Dictionary = player_career_growth.get_growth_state(native_id).duplicate(true)
	var original_load_error: String = str(game_state.load_error)

	# Use an out-of-season date and an in-memory empty history so every screen can
	# initialize without changing the user's real training points or session history.
	game_state._data = {
		"schema_version": game_state.SCHEMA_VERSION,
		"native_id": native_id,
		"training_points": game_state.TRAINING_POINTS_MAX,
		"current_date": "2026-01-01",
		"history": []
	}
	var temporary_player_state := original_player_state.duplicate(true)
	temporary_player_state["fitness"] = player_career_state.MAX_VALUE
	player_career_state.player_states[str(native_id)] = temporary_player_state
	game_state.load_error = ""

	_check(game_state.get_training_points() == game_state.TRAINING_POINTS_MAX, "TEMP_TRAINING_POINTS_READY")
	var low_fitness_state := temporary_player_state.duplicate(true)
	low_fitness_state["fitness"] = 0
	player_career_state.player_states[str(native_id)] = low_fitness_state
	_check(not bool(game_state.can_train("골 결정력").get("success", false)), "LOW_FITNESS_BLOCKED")
	player_career_state.player_states[str(native_id)] = temporary_player_state
	for alias in GROWTH_ALIASES:
		var mapped: String = str(game_state._map_attribute_key(alias))
		_check(not mapped.is_empty() and player_career_growth._is_supported_attribute(mapped),
			"GROWTH_ALIAS_%s=>%s" % [alias, mapped])

	_check(game_state._next_calendar_date("2027-01-31") == "2027-02-01",
		"TRAINING_DATE_ADVANCE_MONTH_BOUNDARY")
	_check(game_state._next_calendar_date("2028-02-28") == "2028-02-29",
		"TRAINING_DATE_ADVANCE_LEAP_YEAR")
	_check(game_state._next_calendar_date("2027-12-31") == "2028-01-01",
		"TRAINING_DATE_ADVANCE_YEAR_BOUNDARY")

	for item in TRAINING_CASES:
		var training_name := str(item.get("name", ""))
		var eligibility: Dictionary = game_state.can_train(training_name)
		_check(bool(eligibility.get("success", false)),
			"ELIGIBILITY_%s: %s" % [training_name, str(eligibility.get("reason", ""))])
		if not bool(eligibility.get("success", false)):
			continue
		await _verify_training_scene(item)

	game_state._data = original_training_data
	game_state.load_error = original_load_error
	player_career_state.player_states[str(native_id)] = original_player_state.duplicate(true)
	_check(career_profile.get_profile().get("source_attributes", {}) == original_profile_attributes,
		"FROZEN_SOURCE_ATTRIBUTES_UNCHANGED")
	_check(player_career_state.get_player_state_by_native_id(native_id) == original_player_state,
		"PLAYER_CONDITION_UNCHANGED")
	_check(player_career_growth.get_growth_state(native_id) == original_growth_state,
		"GROWTH_LEDGER_UNCHANGED")
	_finish()

func _verify_training_scene(item: Dictionary) -> void:
	var name := str(item.get("name", ""))
	var path := str(item.get("path", ""))
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null:
		_check(false, "SCENE_LOAD_%s: %s" % [name, path])
		return
	var screen := packed.instantiate()
	if screen == null:
		_check(false, "SCENE_INSTANTIATE_%s" % name)
		return
	root.add_child(screen)
	await process_frame
	await physics_frame
	await process_frame

	var kind := str(item.get("kind", ""))
	if kind == "field" or kind == "dribble":
		var resolved_training_name := str(screen.call("_training_name"))
		_check(game_state._canonical_training_name(resolved_training_name) == str(item.get("training_name", "")),
			"SCREEN_TRAINING_NAME_%s=%s" % [name, resolved_training_name])
		_check(bool(game_state.can_train(resolved_training_name).get("success", false)),
			"SCREEN_TRAINING_ELIGIBILITY_%s" % name)
		var active_value: Variant = screen.get("active_training")
		var active := active_value as BaseTraining25D
		if name == "드리블":
			var screen_script: Script = screen.get_script()
			var training_points: int = int(game_state.get_training_points())
			var screen_eligibility: Dictionary = game_state.can_train(resolved_training_name)
			var stage_value: Variant = screen.get("stage")
			var result_panel_value: Variant = screen.get("result_panel")
			var prompt_value: Variant = screen.get("action_prompt")
			var child_names: Array[String] = []
			for child in screen.get_children():
				child_names.append(str(child.name))
			print("[DRIBBLE_RUNTIME_DIAGNOSTIC] script=", screen_script,
				" script_valid=", screen_script != null,
				" training_name=", resolved_training_name,
				" eligibility=", screen_eligibility,
				" training_points=", training_points,
				" active_type=", type_string(typeof(active_value)),
				" active_valid=", is_instance_valid(active_value),
				" stage_type=", type_string(typeof(stage_value)),
				" result_panel_type=", type_string(typeof(result_panel_value)),
				" prompt_type=", type_string(typeof(prompt_value)),
				" sfx_bus_index=", AudioServer.get_bus_index("SFX"),
				" children=", child_names)
		_check(active != null, "WORLD_INSTANCE_%s" % name)
		if active != null:
			_check(active.is_running, "WORLD_RUNNING_%s" % name)
			_check(active.ball != null, "BALL_BOUND_%s" % name)
			_check(active.player != null and active.player.kick_handler != null, "PLAYER_KICK_INPUT_BOUND_%s" % name)
			_check(active.camera != null, "CAMERA_BOUND_%s" % name)
			_check(active.training_id == str(item.get("training_id", "")),
				"TRAINING_ID_%s=%s" % [name, active.training_id])
			_check(active.training_ended.is_connected(Callable(screen, "_on_training_ended")),
				"CAREER_REWARD_SIGNAL_%s" % name)
		_check(screen.get("result_panel") is Control, "RESULT_PANEL_%s" % name)
		if kind == "dribble":
			_check(screen.get("action_prompt") is Control, "DRIBBLE_ACTION_PROMPT")
			_check(AudioServer.get_bus_index("SFX") >= 0, "DRIBBLE_SFX_BUS")
			if active != null and active is DribblingTraining25D:
				_check(active.action_prompted.is_connected(Callable(screen, "_on_action_prompted")),
					"DRIBBLE_ACTION_SIGNAL")
		else:
			_check(screen.get("impact_pad") is Control, "IMPACT_PAD_%s" % name)
			_check(screen.get("charge_button") is Control, "CHARGE_BUTTON_%s" % name)
			_check(screen.get("hud") is Control, "TRAINING_HUD_%s" % name)
			_check(InputMap.has_action("kick"), "KICK_INPUT_ACTION_%s" % name)
			if name == "프리킥":
				_check(screen.get("spot_label") is Label, "FREE_KICK_SPOT_LABEL")
	elif kind == "speed":
		_check(bool(screen.get("running")), "SPEED_ROUND_RUNNING")
		_check(screen.get("action_button") is Button, "SPEED_ACTION_BUTTON")
		_check(screen.get("gauge_control") is Control, "SPEED_GAUGE")
		_check(screen.get("result_panel") is PanelContainer, "SPEED_RESULT_PANEL")
		_check(screen.get_node_or_null("WorldView/SubViewport/World/Treadmill/FrontRoller") is Node3D,
			"SPEED_TREADMILL_FRONT_ROLLER")
		_check(screen.get_node_or_null("WorldView/SubViewport/World/Treadmill/RearRoller") is Node3D,
			"SPEED_TREADMILL_REAR_ROLLER")
		_check(screen.get_node_or_null("WorldView/SubViewport/World/Camera3D") is Camera3D,
			"SPEED_WORLD_CAMERA")
	elif kind == "strength":
		_check(bool(screen.get("running")), "STRENGTH_ROUND_RUNNING")
		_check(screen.get("timing_button") is Button, "STRENGTH_TIMING_BUTTON")
		_check(screen.get("gauge_control") is Control, "STRENGTH_GAUGE")
		_check(screen.get("result_panel") is PanelContainer, "STRENGTH_RESULT_PANEL")
		_check(screen.get_node_or_null("WorldView/SubViewport/World/Barbell") is Node3D,
			"STRENGTH_BARBELL")
		_check(screen.get_node_or_null("WorldView/SubViewport/World/Camera3D") is Camera3D,
			"STRENGTH_WORLD_CAMERA")

	print("[TRAINING_RUNTIME_CASE_DONE] ", name, " kind=", kind)
	screen.queue_free()
	await process_frame

func _finish() -> void:
	if failures.is_empty():
		print("[FC_3D_TRAINING_RUNTIME_VERIFY_OK] checked=7 growth_aliases=", GROWTH_ALIASES.size(),
			" reward_saved=false source_attributes_changed=false match_simulation=false")
		quit(0)
	else:
		print("[FC_3D_TRAINING_RUNTIME_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
