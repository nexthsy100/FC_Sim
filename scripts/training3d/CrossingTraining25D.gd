extends BaseTraining25D

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 크로스 훈련: 바닥 양궁 표적에 공이 처음 닿은 위치로 점수를 계산한다.

const TARGET_CENTER := Vector3(0.0, 0.0, -13.5)
const ROUND_RESULT_DELAY := 1.25
const INITIAL_FLIGHT_TIME := 5.5
const MAX_FLIGHT_TIME := 12.0
# 킥 위치 + 해당 위치에 맞는 카메라 보정값을 한 세트로 관리한다.
# z가 커질수록 과녁에서 멀어지며, 좌우 위치도 함께 바뀐다.
const KICK_POSITION_PRESETS: Array[Dictionary] = [
	{"name": "가까운 중앙", "ball_position": Vector3(0.0, 0.0, 1.5), "camera_offset": Vector3(0.0, 3.0, 7.0), "focus_height": 1.0, "focus_ratio": 0.48},
	{"name": "가까운 좌측", "ball_position": Vector3(-4.5, 0.0, 3.0), "camera_offset": Vector3(-0.3, 3.1, 7.2), "focus_height": 1.0, "focus_ratio": 0.48},
	{"name": "가까운 우측", "ball_position": Vector3(4.5, 0.0, 4.0), "camera_offset": Vector3(0.3, 3.1, 7.2), "focus_height": 1.0, "focus_ratio": 0.48},
	{"name": "중거리 좌측", "ball_position": Vector3(-6.0, 0.0, 7.0), "camera_offset": Vector3(-0.4, 3.4, 8.0), "focus_height": 1.15, "focus_ratio": 0.50},
	{"name": "중거리 우측", "ball_position": Vector3(6.0, 0.0, 9.0), "camera_offset": Vector3(0.4, 3.5, 8.2), "focus_height": 1.15, "focus_ratio": 0.50},
	{"name": "중앙 장거리", "ball_position": Vector3(0.0, 0.0, 12.0), "camera_offset": Vector3(0.0, 3.8, 9.0), "focus_height": 1.25, "focus_ratio": 0.52},
	{"name": "장거리 좌측", "ball_position": Vector3(-5.5, 0.0, 15.0), "camera_offset": Vector3(-0.4, 4.0, 9.5), "focus_height": 1.3, "focus_ratio": 0.52},
	{"name": "장거리 우측", "ball_position": Vector3(5.5, 0.0, 17.0), "camera_offset": Vector3(0.4, 4.1, 9.8), "focus_height": 1.3, "focus_ratio": 0.53},
	{"name": "최장거리 좌측", "ball_position": Vector3(-3.0, 0.0, 21.0), "camera_offset": Vector3(-0.2, 4.4, 10.5), "focus_height": 1.4, "focus_ratio": 0.54},
	{"name": "최장거리 우측", "ball_position": Vector3(3.0, 0.0, 24.0), "camera_offset": Vector3(0.2, 4.6, 11.0), "focus_height": 1.45, "focus_ratio": 0.55},
	{"name": "최장거리 중앙", "ball_position": Vector3(0.0, 0.0, 27.0), "camera_offset": Vector3(0.0, 4.8, 11.5), "focus_height": 1.5, "focus_ratio": 0.56}
]

const SCORE_ZONES := [
	{"radius": 0.80, "points": 1000, "label": "노란색 중앙"},
	{"radius": 1.80, "points": 800, "label": "빨간색 영역"},
	{"radius": 3.10, "points": 600, "label": "파란색 영역"},
	{"radius": 4.50, "points": 400, "label": "검은색 영역"},
	{"radius": 6.00, "points": 200, "label": "흰색 영역"}
]

var target_collision: StaticBody3D
var pitch_body: StaticBody3D
var spawn_index := 0
var spawn_order: Array[int] = []
var last_spawn_preset_index := -1
var current_spawn_preset: Dictionary = {}
var hits := 0
var bullseyes := 0
var misses := 0
var yellow_hits := 0
var red_hits := 0
var blue_hits := 0
var black_hits := 0
var white_hits := 0
var round_advancing := false
var first_landing_position := Vector3.ZERO
var last_ring_label := ""

func _ready() -> void:
	training_id = "crossing"
	training_title = "크로스 훈련"
	stat_key = "passing"
	time_limit = 60.0
	grade_thresholds = {"S": 5000, "A": 3500, "B": 2200, "C": 1000}
	super._ready()

func start_training() -> void:
	spawn_index = 0
	last_spawn_preset_index = -1
	_build_spawn_order()
	hits = 0
	bullseyes = 0
	misses = 0
	yellow_hits = 0
	red_hits = 0
	blue_hits = 0
	black_hits = 0
	white_hits = 0
	round_advancing = false
	first_landing_position = Vector3.ZERO
	super.start_training()

func _load_training_position_config() -> void:
	# 킥 위치는 이 훈련의 전용 배열로 관리하므로 공용 위치 JSON은 사용하지 않는다.
	training_position_config.clear()

func _setup_custom_training() -> void:
	target_collision = get_node_or_null("TargetCollision") as StaticBody3D
	pitch_body = get_node_or_null("Pitch") as StaticBody3D

	# 골대와 골키퍼는 이 훈련에 사용하지 않는다. 공유 월드 노드는 유지한다.
	var goal_root := get_node_or_null("Goal")
	if goal_root:
		goal_root.visible = false
		for child in goal_root.find_children("*", "CollisionShape3D", true, false):
			(child as CollisionShape3D).disabled = true
	if goalkeeper:
		goalkeeper.set_physics_process(false)
		goalkeeper.visible = false
		goalkeeper.collision_layer = 0
		goalkeeper.collision_mask = 0
		if goalkeeper.col_shape:
			goalkeeper.col_shape.disabled = true

	# 플레이어 모델은 감추고 킥 입력 컨트롤러만 사용한다.
	if player:
		player.movement_enabled = false
		player.set_physics_process(false)
		player.velocity = Vector3.ZERO
		player.visible = false
		player.collision_layer = 0
		player.collision_mask = 0
		if player.col_shape:
			player.col_shape.disabled = true
	if reticle and player:
		reticle.bind(ball, player.kick_handler, null)
		reticle.hide_while_ball_moving = true

func _build_spawn_order() -> void:
	spawn_order.clear()
	for index in range(KICK_POSITION_PRESETS.size()):
		spawn_order.append(index)
	spawn_order.shuffle()
	if spawn_order.size() > 1 and spawn_order[0] == last_spawn_preset_index:
		var swap_index := randi_range(1, spawn_order.size() - 1)
		var first := spawn_order[0]
		spawn_order[0] = spawn_order[swap_index]
		spawn_order[swap_index] = first
	spawn_index = 0

func _next_spawn_preset() -> Dictionary:
	if spawn_order.is_empty() or spawn_index >= spawn_order.size():
		_build_spawn_order()
	var preset_index := spawn_order[spawn_index]
	spawn_index += 1
	last_spawn_preset_index = preset_index
	return KICK_POSITION_PRESETS[preset_index].duplicate(true)

func _reset_round() -> void:
	if not is_instance_valid(ball) or not is_instance_valid(player):
		return
	current_spawn_preset = _next_spawn_preset()
	var spawn: Vector3 = current_spawn_preset.get("ball_position", Vector3(0.0, 0.0, 2.2))
	camera_follow_offset = current_spawn_preset.get("camera_offset", Vector3(0.0, 3.0, 7.0))
	camera_focus_height = _as_float(current_spawn_preset.get("focus_height", 1.0))
	camera_focus_distance_ratio = _as_float(current_spawn_preset.get("focus_ratio", 0.5))
	camera_align_to_goal = true
	ball.reset_ball(spawn, "ground")
	player.global_position = spawn + Vector3(0.55, 0.0, 1.25)
	player.velocity = Vector3.ZERO
	player.movement_enabled = false
	player.touch_move_vector = Vector2.ZERO
	player.set_physics_process(false)

	reset_round_shot_state()
	round_advancing = false
	first_landing_position = Vector3.ZERO
	last_ring_label = ""
	status_message = "바닥 표적을 조준해 슈팅하세요."
	camera_follow_paused = false
	use_world_camera_transform = false
	camera_transform_locked = false
	camera_align_to_goal = true
	camera_anchor = ball.global_position
	if camera:
		camera.current = true
		_update_setpiece_camera(1.0)

	var aim := Vector3(TARGET_CENTER.x - spawn.x, 0.0, TARGET_CENTER.z - spawn.z).normalized()
	if player.kick_handler:
		player.kick_handler.set_aim_direction(aim)
		player.kick_handler.set_input_blocked(false)
	previous_ball_position = ball.global_position

func _on_ball_kicked(shot_type: String, power_0_100: float, foot_style: String, height_mode: String, spin: float, up_vel: float) -> void:
	super._on_ball_kicked(shot_type, power_0_100, foot_style, height_mode, spin, up_vel)
	begin_shot(INITIAL_FLIGHT_TIME)
	previous_ball_position = ball.global_position
	first_landing_position = Vector3.ZERO

func _on_ball_collision_detected(body: Node) -> void:
	super._on_ball_collision_detected(body)
	if not is_running or round_phase != RoundPhase.SHOOTING or shot_resolved or round_advancing:
		return
	if body == target_collision:
		_resolve_target_landing()
	elif body == pitch_body:
		_resolve_miss("표적을 벗어났습니다.")

func _resolve_target_landing() -> void:
	if shot_resolved or not is_instance_valid(ball):
		return
	first_landing_position = ball.global_position
	var radial_distance := Vector2(
		first_landing_position.x - TARGET_CENTER.x,
		first_landing_position.z - TARGET_CENTER.z
	).length()
	var points := 0
	last_ring_label = "과녁 바깥"
	for zone in SCORE_ZONES:
		if radial_distance <= _as_float(zone["radius"]):
			points = int(zone["points"])
			last_ring_label = str(zone["label"])
			break
	if points <= 0:
		_resolve_miss("과녁 바깥에 착지했습니다.")
		return

	mark_shot_resolved()
	_lock_shot_input()
	hits += 1
	goals_scored += 1
	if points == 1000:
		bullseyes += 1
	match points:
		1000:
			yellow_hits += 1
		800:
			red_hits += 1
		600:
			blue_hits += 1
		400:
			black_hits += 1
		200:
			white_hits += 1
	var combo_before := combo
	add_points(points, "양궁 표적 %s" % last_ring_label)
	var gained := points * combo_before

	_show_round_result("표적 명중!", "%s · 최초 착지 위치 기준\n+%d점 · 누적 %d점" % [last_ring_label, gained, score])

func _resolve_miss(message: String) -> void:
	if shot_resolved or round_advancing:
		return
	if is_instance_valid(ball):
		first_landing_position = ball.global_position
	mark_shot_resolved()
	_lock_shot_input()
	misses += 1
	shots_missed += 1
	reset_combo("표적 빗나감")
	_show_round_result("실패", message)

func _step_training(delta: float) -> void:
	if round_phase != RoundPhase.SHOOTING or shot_resolved or round_advancing or not ball:
		return

	# 크로스는 골라인이 아니라 바닥 표적의 최초 착지를 기다린다.
	# 현재 공-표적 거리와 수평 이동 속도로 예상 도달 시간을 보정한다.
	if ball.is_kicked_moving:
		var remaining_distance := Vector2(
			ball.global_position.x - TARGET_CENTER.x,
			ball.global_position.z - TARGET_CENTER.z
		).length()
		var horizontal_speed := Vector2(ball.linear_velocity.x, ball.linear_velocity.z).length()
		var remaining_budget := maxf(0.0, MAX_FLIGHT_TIME - ball.flight_time)
		var estimated_remaining := remaining_distance / maxf(horizontal_speed, 0.25) + 1.0
		shot_timer = maxf(shot_timer, minf(estimated_remaining, remaining_budget))

	tick_shot_timer(delta)
	if shot_timer <= 0.0 or (not ball.is_kicked_moving and ball.flight_time >= 0.15) or ball.flight_time >= MAX_FLIGHT_TIME:
		_resolve_miss("표적에 도달하지 못했습니다.")
	previous_ball_position = ball.global_position

func _lock_shot_input() -> void:
	if player and player.kick_handler:
		player.kick_handler.set_input_blocked(true)

func _show_round_result(title: String, message: String) -> void:
	if round_advancing:
		return
	round_advancing = true
	show_round_result(title, message, ROUND_RESULT_DELAY, true)

func _on_training_event_continue() -> void:
	if not round_advancing:
		return
	await get_tree().process_frame
	if not is_inside_tree() or not is_running or round_phase == RoundPhase.FINISHED:
		round_advancing = false
		return
	await get_tree().physics_frame
	if not is_inside_tree() or not is_running or round_phase == RoundPhase.FINISHED:
		round_advancing = false
		return
	advance_training_round()
	_reset_round()
	hud_updated.emit(score, combo, time_left, status_message)

func _append_training_result_details(result_data: Dictionary) -> void:
	result_data["hits"] = hits
	result_data["bullseyes"] = bullseyes
	result_data["misses"] = misses
	result_data["shots"] = total_shots
	result_data["attempts"] = total_shots
	result_data["target_center"] = [TARGET_CENTER.x, TARGET_CENTER.y, TARGET_CENTER.z]
	result_data["last_landing_position"] = [first_landing_position.x, first_landing_position.y, first_landing_position.z]
	result_data["last_ring"] = last_ring_label
	result_data["accuracy_percent"] = calculate_result_percentage(hits, total_shots)
	result_data["yellow_hits"] = yellow_hits
	result_data["red_hits"] = red_hits
	result_data["blue_hits"] = blue_hits
	result_data["black_hits"] = black_hits
	result_data["white_hits"] = white_hits
