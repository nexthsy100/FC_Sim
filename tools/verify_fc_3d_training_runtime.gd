extends SceneTree
## Runtime smoke test for all seven FC-origin 3D training screens.
## Temporarily swaps GameState data in memory only. No reward/session is completed or saved.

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

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[TRAINING_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[TRAINING_CHECK_FAILED] " + label)

func _run() -> void:
	print("[FC_3D_TRAINING_RUNTIME_VERIFY] Godot=", Engine.get_version_info().string)
	print("[FC_3D_TRAINING_RUNTIME_VERIFY] No match simulation. No training reward/session save.")

	if not CareerProfile.has_profile():
		_check(false, "CAREER_PROFILE_NOT_AVAILABLE")
		_finish()
		return
	if not GameState.loaded:
		_check(false, "TRAINING_STATE_NOT_LOADED: " + str(GameState.load_error))
		_finish()
		return
	if not SeasonSchedule.loaded:
		_check(false, "SEASON_SCHEDULE_NOT_LOADED: " + str(SeasonSchedule.load_error))
		_finish()
		return
	if not PlayerCareerState.loaded or not PlayerCareerGrowth.loaded:
		_check(false, "CAREER_STATE_OR_GROWTH_NOT_LOADED")
		_finish()
		return

	var profile: Dictionary = CareerProfile.get_profile()
	var native_id := int(profile.get("native_id", 0))
	var original_training_data: Dictionary = GameState._data.duplicate(true)
	var original_profile_attributes: Dictionary = profile.get("source_attributes", {}).duplicate(true)
	var original_player_state: Dictionary = PlayerCareerState.get_player_state_by_native_id(native_id).duplicate(true)
	var original_growth_state: Dictionary = PlayerCareerGrowth.get_growth_state(native_id).duplicate(true)
	var original_load_error := GameState.load_error

	# Use an out-of-season date and an in-memory empty history so every screen can
	# initialize without changing the user's real training points or session history.
	GameState._data = {
		"schema_version": GameState.SCHEMA_VERSION,
		"native_id": native_id,
		"training_points": GameState.TRAINING_POINTS_MAX,
		"current_date": "2026-01-01",
		"history": []
	}
	var temporary_player_state := original_player_state.duplicate(true)
	temporary_player_state["fitness"] = PlayerCareerState.MAX_VALUE
	PlayerCareerState.player_states[str(native_id)] = temporary_player_state
	GameState.load_error = ""

	_check(GameState.get_training_points() == GameState.TRAINING_POINTS_MAX, "TEMP_TRAINING_POINTS_READY")
	var low_fitness_state := temporary_player_state.duplicate(true)
	low_fitness_state["fitness"] = 0
	PlayerCareerState.player_states[str(native_id)] = low_fitness_state
	_check(not bool(GameState.can_train("골 결정력").get("success", false)), "LOW_FITNESS_BLOCKED")
	PlayerCareerState.player_states[str(native_id)] = temporary_player_state
	for alias in GROWTH_ALIASES:
		var mapped := GameState._map_attribute_key(alias)
		_check(not mapped.is_empty() and PlayerCareerGrowth._is_supported_attribute(mapped),
			"GROWTH_ALIAS_%s=>%s" % [alias, mapped])

	for item in TRAINING_CASES:
		var training_name := str(item.get("name", ""))
		var eligibility := GameState.can_train(training_name)
		_check(bool(eligibility.get("success", false)),
			"ELIGIBILITY_%s: %s" % [training_name, str(eligibility.get("reason", ""))])
		if not bool(eligibility.get("success", false)):
			continue
		await _verify_training_scene(item)

	GameState._data = original_training_data
	GameState.load_error = original_load_error
	PlayerCareerState.player_states[str(native_id)] = original_player_state.duplicate(true)
	_check(CareerProfile.get_profile().get("source_attributes", {}) == original_profile_attributes,
		"FROZEN_SOURCE_ATTRIBUTES_UNCHANGED")
	_check(PlayerCareerState.get_player_state_by_native_id(native_id) == original_player_state,
		"PLAYER_CONDITION_UNCHANGED")
	_check(PlayerCareerGrowth.get_growth_state(native_id) == original_growth_state,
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
		_check(GameState._canonical_training_name(resolved_training_name) == str(item.get("training_name", "")),
			"SCREEN_TRAINING_NAME_%s=%s" % [name, resolved_training_name])
		_check(bool(GameState.can_train(resolved_training_name).get("success", false)),
			"SCREEN_TRAINING_ELIGIBILITY_%s" % name)
		var active := screen.get("active_training") as BaseTraining25D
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
