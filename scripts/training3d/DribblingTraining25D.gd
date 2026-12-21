class_name DribblingTraining25D
extends BaseTraining25D

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 캐릭터 없이 공만 자동으로 움직이는 3D 리듬 액션 드리블 훈련.

signal action_prompted(action_id: String, label: String)
signal action_prompt_cleared
signal action_feedback(message: String, result_type: String)

const ACTIONS := [
	{"id": "left", "label": "LEFT  ·  방향 전환"},
	{"id": "right", "label": "RIGHT  ·  방향 전환"},
	{"id": "touch", "label": "TOUCH  ·  빠른 터치"},
	{"id": "feint", "label": "FEINT  ·  페인트"}
]

const PERFECT_POINTS := 180
const GOOD_POINTS := 100
const PERFECT_WINDOW := 0.16
const GOOD_WINDOW := 0.38
const PROMPT_LIFETIME := 1.15
const MIN_PROMPT_LIFETIME := 0.55
const PROMPT_TARGET_RATIO := 0.55
const MIN_PROMPT_COOLDOWN := 0.10

# 슬로우-슬로우-퀵-퀵-가속-회복으로 이어지는 드리블 템포.
# 각 구간의 길이에 작은 편차를 줘서 기계적인 반복을 피한다.
const DRIBBLE_TEMPO_MULTIPLIERS := [0.58, 0.52, 1.55, 1.75, 0.72, 1.9, 0.65]
const DRIBBLE_TEMPO_DURATIONS := [1.05, 0.85, 0.28, 0.30, 0.65, 0.42, 0.90]

var rng := RandomNumberGenerator.new()
var run_elapsed := 0.0
var route_angle := 0.0
var route_speed := 4.0
var lane_offset := 0.0
var lane_target := 0.0
var prompt_cooldown := 0.8
var prompt_elapsed := 0.0
var active_prompt_target_time := PROMPT_LIFETIME * PROMPT_TARGET_RATIO
var active_prompt_lifetime := PROMPT_LIFETIME
var active_action_id := ""
var active_action_label := ""
var action_active := false
var total_actions := 0
var successful_actions := 0
var perfect_actions := 0
var good_actions := 0
var missed_actions := 0
var current_difficulty := 1
var speed_boost_time := 0.0
var tempo_step := 0
var tempo_step_elapsed := 0.0
var tempo_multiplier := 0.58
var tempo_target_multiplier := 0.58
var air_dribble_cooldown := 4.0
var air_dribble_elapsed := -1.0
var air_dribble_duration := 0.75
var air_dribble_height := 1.0

# 드리블 효과음: Inspector에서 외부 음원(AudioStream)을 지정하면 해당 음원을 우선 사용한다.
# 비워 두면 아래 런타임 생성 기본 효과음이 사용된다.
@export_group("드리블 효과음")
@export var prompt_sfx: AudioStream
@export var perfect_sfx: AudioStream
@export var good_sfx: AudioStream
@export var miss_sfx: AudioStream
@export var ball_touch_sfx: AudioStream
@export var air_dribble_sfx: AudioStream
@export var landing_sfx: AudioStream

# 드리블 훈련 카메라 구도: 참고 이미지처럼 공 뒤에서 골대를 바라본다.
# FOV가 작을수록 확대되며, 높이/거리/주시 거리는 인스펙터에서 조절할 수 있다.
@export_range(15.0, 90.0, 0.5) var dribbling_camera_fov: float = 45.0
@export_range(2.0, 6.0, 0.1) var dribbling_camera_height: float = 1.6
@export_range(3.0, 12.0, 0.1) var dribbling_camera_distance: float = 3.8
@export_range(8.0, 24.0, 0.5) var dribbling_camera_look_ahead: float = 13.5
@export_range(0.5, 1.5, 0.05) var dribbling_camera_horizontal_follow: float = 1.0
@export_range(0.4, 2.0, 0.05) var dribbling_path_width: float = 1.3
@export_range(1.0, 3.5, 0.1) var dribbling_forward_depth: float = 2.0

func _ready() -> void:
	training_id = "dribbling"
	training_title = "드리블"
	stat_key = "dribble"
	time_limit = 45.0
	grade_thresholds = {"S": 2200, "A": 1450, "B": 850, "C": 350}
	_setup_dribbling_audio()
	super._ready()


# 드리블 전용 효과음은 짧은 PCM 사운드로 런타임 생성한다.
# 별도 외부 음원 파일 없이 SFX 버스로 출력되며, 나중에 실제 음원으로 교체할 수 있다.
const SFX_SAMPLE_RATE := 22050
const SFX_VOICES := 4
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_streams: Dictionary = {}
var _sfx_voice_index := 0


func _setup_dribbling_audio() -> void:
	# FC_Sim does not ship a separate default_bus_layout.tres yet.
	# Create the expected SFX bus before assigning the generated audio players.
	if AudioServer.get_bus_index("SFX") < 0:
		AudioServer.add_bus()
		var sfx_bus_index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(sfx_bus_index, "SFX")
		AudioServer.set_bus_send(sfx_bus_index, "Master")
		print("[DRIBBLING_AUDIO] SFX bus created")

	_sfx_streams = {
		"prompt": _make_sfx([660.0, 880.0], 0.13, 0.22),
		"perfect": _make_sfx([880.0, 1174.7, 1568.0], 0.24, 0.24),
		"good": _make_sfx([620.0, 830.0], 0.16, 0.18),
		"miss": _make_sfx([190.0, 125.0], 0.22, 0.30),
		"touch": _make_sfx([145.0, 95.0], 0.095, 0.32),
		"air": _make_sfx([520.0, 1040.0], 0.28, 0.16),
		"land": _make_sfx([120.0, 82.0], 0.13, 0.30)
	}

	# Inspector에 연결된 음원이 있으면 기본 생성음을 해당 음원으로 교체한다.
	var inspector_streams: Dictionary = {
		"prompt": prompt_sfx,
		"perfect": perfect_sfx,
		"good": good_sfx,
		"miss": miss_sfx,
		"touch": ball_touch_sfx,
		"air": air_dribble_sfx,
		"land": landing_sfx
	}
	for sfx_name in inspector_streams:
		var assigned_stream: AudioStream = inspector_streams[sfx_name]
		if assigned_stream != null:
			_sfx_streams[sfx_name] = assigned_stream
	for i in range(SFX_VOICES):
		var audio_player := AudioStreamPlayer.new()
		audio_player.name = "DribblingSFX_%d" % i
		audio_player.bus = "SFX"
		add_child(audio_player)
		_sfx_players.append(audio_player)


func _make_sfx(frequencies: Array, duration: float, amplitude: float) -> AudioStreamWAV:
	var sample_count := maxi(1, roundi(SFX_SAMPLE_RATE * duration))
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	for i in range(sample_count):
		var t := _as_float(i) / _as_float(SFX_SAMPLE_RATE)
		var progress := _as_float(i) / _as_float(sample_count)
		var segment_count := frequencies.size()
		var segment := mini(int(progress * segment_count), segment_count - 1)
		var local_progress := fmod(progress * segment_count, 1.0)
		var frequency := _as_float(frequencies[segment])
		if segment + 1 < segment_count:
			frequency = lerpf(frequency, _as_float(frequencies[segment + 1]), local_progress)
		var envelope := pow(1.0 - progress, 2.2)
		var sample := sin(TAU * frequency * t) * envelope * amplitude
		# 클릭음의 어택을 선명하게 하고 저음 효과음은 짧게 감쇠시킨다.
		var pcm_value := clampi(roundi(sample * 32767.0), -32768, 32767)
		pcm.encode_s16(i * 2, pcm_value)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SFX_SAMPLE_RATE
	stream.stereo = false
	stream.data = pcm
	return stream


func _play_dribbling_sfx(sfx_name: String) -> void:
	if not _sfx_streams.has(sfx_name) or _sfx_players.is_empty():
		return
	var audio_player := _sfx_players[_sfx_voice_index]
	_sfx_voice_index = (_sfx_voice_index + 1) % _sfx_players.size()
	audio_player.stream = _sfx_streams[sfx_name]
	audio_player.play()

func _setup_custom_training() -> void:
	rng.randomize()
	use_world_camera_transform = true
	# 참고 화면처럼 공 뒤에서 골대를 바라보는 고정된 진행 방향 카메라 구도.
	camera_follow_offset = Vector3(0.0, 3.6, 6.8)
	if is_instance_valid(get_node_or_null("Goal")):
		$Goal.visible = true
	if is_instance_valid(player):
		player.visible = false
		player.set_physics_process(false)
		player.movement_enabled = false
		if player.col_shape:
			player.col_shape.disabled = true
		player.collision_layer = 0
		player.collision_mask = 0
	if is_instance_valid(goalkeeper):
		goalkeeper.visible = false
		goalkeeper.set_physics_process(false)
		if goalkeeper.col_shape:
			goalkeeper.col_shape.disabled = true
		goalkeeper.collision_layer = 0
		goalkeeper.collision_mask = 0
	if is_instance_valid(reticle):
		# 드리블 훈련에서는 공을 따라다니는 조준점/예상 궤적/실제 궤적 UI를 사용하지 않는다.
		# KickReticle25D._process()가 매 프레임 visible=true로 되돌리므로 처리도 중지한다.
		reticle.set_process(false)
		reticle.set_physics_process(false)
		reticle.visible = false
	if is_instance_valid(ball):
		ball.freeze = true
		ball.is_kicked_moving = false
		ball.collision_layer = 0
		ball.collision_mask = 0
		ball.global_position = Vector3(0.0, ball.ball_radius, 0.0)
	if camera:
		camera.fov = dribbling_camera_fov
		camera.current = true

func start_training() -> void:
	run_elapsed = 0.0
	route_angle = 0.0
	route_speed = 4.0
	lane_offset = 0.0
	lane_target = 0.0
	prompt_cooldown = 0.8
	prompt_elapsed = 0.0
	active_prompt_target_time = PROMPT_LIFETIME * PROMPT_TARGET_RATIO
	active_prompt_lifetime = PROMPT_LIFETIME
	active_action_id = ""
	active_action_label = ""
	action_active = false
	total_actions = 0
	successful_actions = 0
	perfect_actions = 0
	good_actions = 0
	missed_actions = 0
	current_difficulty = 1
	speed_boost_time = 0.0
	tempo_step = 0
	tempo_step_elapsed = DRIBBLE_TEMPO_DURATIONS[0] * rng.randf_range(0.88, 1.14)
	tempo_multiplier = DRIBBLE_TEMPO_MULTIPLIERS[0]
	tempo_target_multiplier = tempo_multiplier
	air_dribble_cooldown = rng.randf_range(3.5, 5.5)
	air_dribble_elapsed = -1.0
	air_dribble_duration = 0.75
	air_dribble_height = 1.0
	super.start_training()
	if player and player.kick_handler:
		player.kick_handler.set_input_blocked(true)
	action_prompt_cleared.emit()
	_update_ball_pose(0.0)

func _step_training(delta: float) -> void:
	run_elapsed += delta
	_update_air_dribble(delta)
	var speed_boost := 1.18 if speed_boost_time > 0.0 else 1.0
	speed_boost_time = maxf(0.0, speed_boost_time - delta)

	# 템포 구간을 순환시키고, 목표 속도까지 부드럽게 가속/감속한다.
	tempo_step_elapsed -= delta
	if tempo_step_elapsed <= 0.0:
		_advance_dribble_tempo()
	tempo_multiplier = move_toward(tempo_multiplier, tempo_target_multiplier, delta * 5.5)
	var effective_speed := route_speed * tempo_multiplier * speed_boost
	route_angle += (effective_speed / 9.0) * delta
	lane_offset = move_toward(lane_offset, lane_target, delta * 2.8)
	_update_ball_pose(delta)

	if action_active:
		prompt_elapsed += delta
		if prompt_elapsed >= active_prompt_lifetime:
			_resolve_action(false)
	else:
		prompt_cooldown -= delta
		if prompt_cooldown <= 0.0:
			_spawn_action()


func _advance_dribble_tempo() -> void:
	tempo_step = (tempo_step + 1) % DRIBBLE_TEMPO_MULTIPLIERS.size()
	tempo_target_multiplier = DRIBBLE_TEMPO_MULTIPLIERS[tempo_step]
	var base_duration: float = DRIBBLE_TEMPO_DURATIONS[tempo_step]
	tempo_step_elapsed = base_duration * rng.randf_range(0.88, 1.14)

func _update_air_dribble(delta: float) -> void:
	if air_dribble_elapsed < 0.0:
		air_dribble_cooldown -= delta
		if air_dribble_cooldown <= 0.0:
			air_dribble_elapsed = 0.0
			air_dribble_duration = rng.randf_range(0.62, 0.95)
			air_dribble_height = rng.randf_range(0.75, 1.25)
			_play_dribbling_sfx("air")
	else:
		air_dribble_elapsed += delta
		if air_dribble_elapsed >= air_dribble_duration:
			air_dribble_elapsed = -1.0
			air_dribble_cooldown = rng.randf_range(4.0, 7.0)
			_play_dribbling_sfx("land")

func _update_ball_pose(delta: float) -> void:
	if not is_instance_valid(ball):
		return

	# 좌우 왕복만 하는 움직임이 아니라 전진/후퇴, 대각선 터치, 짧은 방향 전환이
	# 섞인 드리블 경로를 만든다. 전체 폭은 세로 모바일 화면에 맞게 제한한다.
	var path_x := sin(route_angle * 0.9) * dribbling_path_width
	var lane_x := lane_offset * 0.55
	var path_z := -1.6 - cos(route_angle * 0.55) * dribbling_forward_depth
	var quick_touch_z := sin(route_angle * 1.7) * 0.28
	var air_lift := 0.0
	if air_dribble_elapsed >= 0.0:
		var air_progress := clampf(air_dribble_elapsed / air_dribble_duration, 0.0, 1.0)
		# 포물선처럼 부드럽게 떠올랐다가 착지하는 짧은 리프팅 터치.
		air_lift = sin(air_progress * PI) * air_dribble_height
	var position := Vector3(
		path_x + lane_x,
		ball.ball_radius + air_lift,
		path_z + quick_touch_z
	)

	var previous_position := ball.global_position
	var movement := position - previous_position
	var tangent := Vector3(0.0, 0.0, -1.0)
	if delta > 0.0 and movement.length_squared() > 0.000001:
		tangent = movement.normalized()
	ball.global_position = position

	# 공의 실제 이동 거리와 방향을 이용해 회전시켜 진행 방향에 맞게 굴러가게 한다.
	if delta > 0.0:
		var travel_distance := movement.length()
		var roll_axis := Vector3.UP.cross(tangent).normalized()
		if roll_axis.length_squared() > 0.001 and travel_distance > 0.0001:
			ball.rotate(roll_axis, travel_distance / maxf(ball.ball_radius, 0.05))

	if camera:
		# 세로 화면에서 공이 좌우 프레임 밖으로 나가지 않도록 카메라 X를 공 X에 맞춘다.
		# 골대 방향(-Z)은 유지하고, 카메라의 전후 움직임만 부드럽게 따라간다.
		var camera_x := position.x * dribbling_camera_horizontal_follow
		var desired_camera := Vector3(
			camera_x,
			ball.ball_radius + dribbling_camera_height,
			position.z + dribbling_camera_distance
		)
		# 공을 화면 위에서 약 2/3 지점에 배치하도록 시선 중심을 공보다 낮춘다.
		var look_target := Vector3(
			position.x,
			ball.ball_radius - 0.9,
			position.z - dribbling_camera_look_ahead
		)
		if delta <= 0.0:
			camera.global_position = desired_camera
		else:
			camera.global_position.x = desired_camera.x
			camera.global_position.y = lerpf(camera.global_position.y, desired_camera.y, 0.22)
			camera.global_position.z = lerpf(camera.global_position.z, desired_camera.z, 0.22)
		camera.look_at(look_target, Vector3.UP)

func _spawn_action() -> void:
	_play_dribbling_sfx("prompt")
	var action: Dictionary = ACTIONS[rng.randi_range(0, ACTIONS.size() - 1)]
	active_action_id = str(action["id"])
	active_action_label = str(action["label"])
	action_active = true
	prompt_elapsed = 0.0
	# 성공 횟수가 늘수록 액션 노출과 다음 액션 대기 시간이 짧아진다.	
	active_prompt_lifetime = maxf(MIN_PROMPT_LIFETIME, PROMPT_LIFETIME - _as_float(successful_actions) * 0.025)
	active_prompt_target_time = active_prompt_lifetime * PROMPT_TARGET_RATIO
	action_prompted.emit(active_action_id, active_action_label)
	status_message = "타이밍에 맞춰 액션 버튼을 누르세요."
	hud_updated.emit(score, combo, time_left, status_message)

func submit_action(action_id: String) -> void:
	if not is_running or not action_active:
		return
	if action_id != active_action_id:
		_resolve_action(false)
		return
	var timing_error := absf(prompt_elapsed - active_prompt_target_time)
	var game_state: Node = get_node("/root/GameState")
	var game_data: Node = get_node("/root/GameData")
	var player_data: Dictionary = game_state.call("get_player")
	var technical := int(game_data.call("get_equipped_skill_level", player_data, "technical"))
	var first_touch := int(game_data.call("get_equipped_skill_level", player_data, "first_touch"))
	var trickster := int(game_data.call("get_equipped_skill_level", player_data, "trickster")) if active_action_id == "feint" else 0
	var press_proven := int(game_data.call("get_equipped_skill_level", player_data, "press_proven"))
	var perfect_limit := clampf(PERFECT_WINDOW - _as_float(current_difficulty - 1) * 0.010 + _as_float(technical) * 0.012 + _as_float(first_touch) * 0.008 + _as_float(trickster) * 0.015, 0.075, 0.24)
	var good_limit := clampf(GOOD_WINDOW - _as_float(current_difficulty - 1) * 0.018 + _as_float(technical) * 0.012 + _as_float(first_touch) * 0.010 + _as_float(press_proven) * 0.020, 0.16, 0.48)
	if timing_error <= perfect_limit:
		_resolve_action(true, "PERFECT")
	elif timing_error <= good_limit:
		_resolve_action(true, "GOOD")
	else:
		_resolve_action(false)

func _get_dribble_skill_score_multiplier() -> float:
	var game_state: Node = get_node("/root/GameState")
	var game_data: Node = get_node("/root/GameData")
	var player_data: Dictionary = game_state.call("get_player")
	var rapid := int(game_data.call("get_equipped_skill_level", player_data, "rapid"))
	var quick_step := int(game_data.call("get_equipped_skill_level", player_data, "quick_step"))
	return 1.0 + _as_float(rapid) * 0.025 + _as_float(quick_step) * 0.020

func _resolve_action(success: bool, judgement: String = "MISS") -> void:
	if not action_active:
		return
	action_active = false
	action_prompt_cleared.emit()
	total_actions += 1
	total_shots = total_actions
	if success:
		_play_dribbling_sfx("touch")
		successful_actions += 1
		goals_scored = successful_actions
		if judgement == "PERFECT":
			_play_dribbling_sfx("perfect")
			perfect_actions += 1
			var perfect_points := roundi(_as_float(PERFECT_POINTS) * _get_dribble_skill_score_multiplier())
			add_points(perfect_points, "PERFECT")
			action_feedback.emit("PERFECT  +%d" % (perfect_points * maxi(1, combo - 1)), "perfect")
		else:
			_play_dribbling_sfx("good")
			good_actions += 1
			var good_points := roundi(_as_float(GOOD_POINTS) * _get_dribble_skill_score_multiplier())
			add_points(good_points, "GOOD")
			action_feedback.emit("GOOD  +%d" % (good_points * maxi(1, combo - 1)), "good")
		current_difficulty = 1 + int(successful_actions / 4)
		# 성공 콤보가 이어질수록 공의 기본 주행 속도를 더 크게 올린다.
		route_speed = minf(4.0 + _as_float(combo) * 0.42, 11.5)
		speed_boost_time = 0.55 if active_action_id == "touch" else 0.0
		match active_action_id:
			"left":
				lane_target = -1.0
			"right":
				lane_target = 1.0
			"feint":
				lane_target = -lane_target if absf(lane_target) > 0.1 else (1.0 if rng.randf() > 0.5 else -1.0)
			"touch":
				lane_target = 0.0
	else:
		_play_dribbling_sfx("miss")
		missed_actions += 1
		shots_missed = missed_actions
		reset_combo("타이밍 실패")
		action_feedback.emit("MISS", "miss")
		route_speed = maxf(4.0, route_speed * 0.82)
	route_speed = clampf(route_speed, 4.0, 11.5)
	# 콤보가 길어질수록 다음 액션 버튼이 더 빨리 등장한다.
	var combo_reduction := _as_float(combo) * 0.055
	# 성공 횟수 자체로도 기본 대기 시간을 줄여 초반부터 가속이 체감되게 한다.
	var progress_reduction := _as_float(successful_actions) * 0.012
	prompt_cooldown = maxf(MIN_PROMPT_COOLDOWN, rng.randf_range(0.55, 0.85) - combo_reduction - progress_reduction)
	status_message = "성공 %d  ·  실패 %d" % [successful_actions, missed_actions]
	hud_updated.emit(score, combo, time_left, status_message)

func _append_training_result_details(result_data: Dictionary) -> void:
	result_data["actions"] = total_actions
	result_data["successes"] = successful_actions
	result_data["perfects"] = perfect_actions
	result_data["goods"] = good_actions
	result_data["misses"] = missed_actions
	result_data["difficulty"] = current_difficulty
	result_data["final_ball_speed"] = snappedf(route_speed, 0.1)
	result_data["accuracy_percent"] = calculate_result_percentage(successful_actions, total_actions)
