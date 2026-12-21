class_name FreeKickTraining25D
extends BaseTraining25D

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback


const ROUND_TRANSITION_DELAY: float = 1.5
const WALL_PLAYER_HEIGHT := 1.86
const WALL_PLAYER_RADIUS := 0.27

## 프리킥 위치 목록은 data/training_positions.json에서 읽는다(공~골대 거리 m, 각도 °, 수비벽 인원). 한 번 찰 때마다 다음 위치로 순서대로 바뀌고,
## 끝에 이르면 처음으로 돌아간다. 훈련을 시작/재시도하면 1번부터 다시 시작한다.
## 좌우 위치를 번갈아 배치했고(+가 오른쪽), 가깝고 정면일수록 벽이 많고 각도가 클수록 벽이 적다.
var set_piece_spots: Array[Dictionary] = []
signal spot_changed(index: int, count: int)
var spot_index: int = 0

@export_range(16.0, 32.0, 0.5) var kick_distance_m: float = 22.0
@export_range(-35.0, 35.0, 1.0) var kick_angle_deg: float = 0.0
@export_range(0, 5, 1) var wall_player_count: int = 4
var wall_z: float = -6.0
var wall_half_width: float = 1.55
var wall_center_x: float = 0.0
var wall_nodes: Array[Node3D] = []
var wall_bodies: Array[StaticBody3D] = []
var target_mesh: MeshInstance3D
var advance_after_event: bool = false
var previous_shot_position: Vector3 = Vector3.ZERO
var shots_taken: int = 0
var near_misses: int = 0

func _ready() -> void:
	training_id = "free_kick"
	training_title = "프리킥 훈련"
	stat_key = "free_kick_accuracy"
	time_limit = 60.0
	grade_thresholds = {"S": 2600, "A": 1900, "B": 1200, "C": 500}
	super._ready()

func start_training() -> void:
	advance_after_event = false
	if is_instance_valid(goalkeeper):
		goalkeeper.reset_for_next_shot()
	select_spot(0)
	shots_taken = 0
	goals_scored = 0
	near_misses = 0
	shots_saved = 0
	shots_missed = 0

	# BaseTraining25D.start_training()은 내부에서 가상 함수 _reset_round()를 호출한다.
	# 먼저 공통 세션 상태를 초기화한 다음, 프리킥의 첫 위치/벽/공/선수 배치를
	# 한 번 더 확정해 이전 슈팅 위치가 남지 않도록 한다.
	super.start_training()
	if ball and player:
		_apply_setup()
		_reset_round()

func _setup_custom_training() -> void:
	_load_set_piece_spots()
	# 선수는 제자리에서 슈팅한다(키보드 이동 차단).
	if player:
		player.movement_enabled = false
	target_mesh = get_node_or_null("TargetMarker") as MeshInstance3D
	for i in range(1, 6):
		var wall_body := get_node_or_null("Wall/Wall%02d" % i) as StaticBody3D
		if wall_body:
			wall_bodies.append(wall_body)
			wall_nodes.append(wall_body)
	_apply_setup()

func _load_set_piece_spots() -> void:
	set_piece_spots.clear()
	var spot_settings := get_position_section("set_piece")
	var configured_spots: Variant = spot_settings.get("spots", [])
	if configured_spots is Array:
		for item in configured_spots:
			if item is Dictionary:
				set_piece_spots.append(item.duplicate(true))
	if set_piece_spots.is_empty():
		push_warning("프리킥 위치 데이터가 비어 있습니다: data/training_positions.json")

func get_spot_count() -> int:
	return set_piece_spots.size()

## 위치 목록의 index 번째(끝에 이르면 처음으로)를 현재 세트피스로 정한다. 공/수비벽 배치는 _apply_setup() 이 한다.
func select_spot(index: int) -> void:
	if set_piece_spots.is_empty():
		return
	spot_index = posmod(index, set_piece_spots.size())
	var spot: Dictionary = set_piece_spots[spot_index]
	kick_distance_m = clampf(_as_float(spot["distance"]), 16.0, 32.0)
	kick_angle_deg = clampf(_as_float(spot["angle"]), -35.0, 35.0)
	wall_player_count = clampi(int(spot["wall"]), 0, 5)

## 슈팅 결과 처리 뒤 다음 위치로 옮기고 라운드를 새로 시작한다.
func _advance_spot() -> void:
	if not is_running or round_phase == RoundPhase.FINISHED:
		advance_after_event = false
		return
	if not is_inside_tree() or not is_instance_valid(ball) or not is_instance_valid(player):
		push_warning("[FREE_KICK_TRANSITION] 다음 위치 이동 중단: 월드/공/선수 노드가 유효하지 않습니다.")
		return

	# 이전 슈팅의 카메라 추적을 먼저 멈추고 다음 위치를 적용한다.
	camera_follow_paused = true
	if is_instance_valid(goalkeeper):
		goalkeeper.reset_for_next_shot()

	var previous_index := spot_index
	advance_training_round()
	select_spot(spot_index + 1)
	_apply_setup()
	_reset_round()

	# 공 위치를 새 기준점으로 확정한 뒤 카메라를 다음 슈팅 구도로 즉시 맞춘다.
	camera_anchor = ball.global_position
	_restore_world_camera_transform()
	if not use_world_camera_transform:
		_update_setpiece_camera(1.0)
	camera_follow_paused = false

	status_message = "다음 프리킥 위치 · %d / %d" % [spot_index + 1, set_piece_spots.size()]
	print("[FREE_KICK_TRANSITION] %d -> %d | ball=%s | camera=%s" % [
		previous_index + 1, spot_index + 1, str(ball.global_position),
		str(camera.global_position) if is_instance_valid(camera) else "없음"
	])
	hud_updated.emit(score, combo, time_left, status_message)

func configure_set_piece(distance_m: float, angle_degrees: float, wall_count: int) -> void:
	kick_distance_m = clampf(distance_m, 16.0, 32.0)
	kick_angle_deg = clampf(angle_degrees, -35.0, 35.0)
	wall_player_count = clampi(wall_count, 0, 5)
	if is_inside_tree():
		_apply_setup()
		_reset_round()

func _calculate_ball_position() -> Vector3:
	var setup_settings := get_position_section("set_piece")
	var lateral_factor := _as_float(setup_settings.get("lateral_distance_factor", 0.45))
	var radians := deg_to_rad(kick_angle_deg)
	var lateral_offset := sin(radians) * kick_distance_m * lateral_factor
	var forward_offset := cos(radians) * kick_distance_m
	return Vector3(lateral_offset, 0.0, GOAL_FRONT_Z + forward_offset)

func _apply_setup() -> void:
	var ball_pos := _calculate_ball_position()
	var setup_settings := get_position_section("set_piece")
	wall_z = ball_pos.z - _as_float(setup_settings.get("wall_distance_offset", 9.15))
	wall_center_x = lerpf(ball_pos.x, 0.0, _as_float(setup_settings.get("wall_center_lerp_factor", 0.55)))
	wall_half_width = maxf(0.0, _as_float(wall_player_count - 1) * _as_float(setup_settings.get("wall_player_spacing", 0.52)) * 0.5 + WALL_PLAYER_RADIUS)
	_rebuild_wall()
	if target_mesh:
		target_mesh.global_position = get_position_vector("set_piece", "target_position", Vector3(0.0, 1.55, GOAL_FRONT_Z - 0.03))
	if reticle:
		reticle.set_wall_preview(wall_z + WALL_PLAYER_RADIUS + BallSim25D.REAL_BALL_RADIUS, wall_half_width, _get_wall_preview_height(), wall_center_x)
	if ball:
		ball.reset_ball(ball_pos)
	if player:
		player.global_position = ball_pos + get_position_vector("set_piece", "player_offset", Vector3(0.65, 0.0, 2.25))
		var shot_direction := Vector3(-ball_pos.x, 0.0, GOAL_FRONT_Z - ball_pos.z).normalized()
		player.rotation.y = atan2(-shot_direction.x, -shot_direction.z)
		player.kick_handler.set_aim_direction(shot_direction)
	previous_ball_position = ball.global_position if ball else Vector3.ZERO
	status_message = "거리 %.1fm · 각도 %+.0f° · 수비벽 %d명" % [kick_distance_m, kick_angle_deg, wall_player_count]
	spot_changed.emit(spot_index, set_piece_spots.size())

func _build_wall() -> void:
	# 수비벽은 씬에 미리 배치된 5개 리소스를 켜고 끈다.
	# 그래픽 작업자는 각 선수 메시/재질/위치를 에디터에서 직접 교체할 수 있다.
	for i in range(wall_nodes.size()):
		var node := wall_nodes[i]
		var enabled := i < wall_player_count
		node.visible = enabled
		if node is CollisionObject3D:
			(node as CollisionObject3D).collision_layer = 1 if enabled else 0
			(node as CollisionObject3D).collision_mask = 1 if enabled else 0
		for child in node.get_children():
			if child is CollisionShape3D:
				(child as CollisionShape3D).disabled = not enabled

func _rebuild_wall() -> void:
	_build_wall()
	if wall_player_count <= 0:
		return
	for i in range(mini(wall_player_count, wall_nodes.size())):
		var setup_settings := get_position_section("set_piece")
		var spacing := _as_float(setup_settings.get("wall_player_spacing", 0.52))
		var offset := (_as_float(i) - _as_float(wall_player_count - 1) * 0.5) * spacing
		wall_nodes[i].position = Vector3(wall_center_x + offset, 0.0, wall_z)
		_apply_wall_player_height(wall_nodes[i], i)


## 선수별 신장을 외형 메시와 충돌 캡슐에 동일하게 적용한다.
func _apply_wall_player_height(node: Node3D, index: int) -> void:
	var heights := [1.74, 1.88, 1.81, 1.95, 1.77]
	var height := _as_float(heights[index % heights.size()])
	var height_ratio := height / WALL_PLAYER_HEIGHT
	var mesh := node.get_node_or_null("BodyMesh") as MeshInstance3D
	var collision := node.get_node_or_null("CollisionShape3D") as CollisionShape3D

	if mesh:
		mesh.scale.y = height_ratio
		mesh.position.y = height * 0.5
	if collision:
		collision.scale.y = height_ratio
		collision.position.y = height * 0.5


## 수비벽 미리보기는 현재 배치된 선수 중 가장 큰 신장을 기준으로 한다.
func _get_wall_preview_height() -> float:
	var heights := [1.74, 1.88, 1.81, 1.95, 1.77]
	var preview_height := 0.0
	for i in range(mini(wall_player_count, heights.size())):
		preview_height = maxf(preview_height, _as_float(heights[i]))
	return preview_height

func _reset_round() -> void:
	if not ball or not player:
		return
	var ball_pos := _calculate_ball_position()
	ball.reset_ball(ball_pos)
	ball.reset_physics_interpolation()
	_restore_world_camera_transform()
	player.global_position = ball_pos + get_position_vector("set_piece", "player_offset", Vector3(0.65, 0.0, 2.25))
	player.reset_physics_interpolation()
	var shot_direction := Vector3(-ball_pos.x, 0.0, GOAL_FRONT_Z - ball_pos.z).normalized()
	player.rotation.y = atan2(-shot_direction.x, -shot_direction.z)
	player.kick_handler.set_aim_direction(shot_direction)
	reset_round_shot_state()
	previous_shot_position = ball.global_position
	_update_setpiece_camera(1.0)

func _on_ball_kicked(shot_type: String, power_0_100: float, foot_style: String, height_mode: String, spin: float, up_vel: float) -> void:
	if not is_running or round_phase == RoundPhase.FINISHED:
		return
	super._on_ball_kicked(shot_type, power_0_100, foot_style, height_mode, spin, up_vel)
	begin_shot(4.5)
	wrong_way_time = 0.0
	keeper_contact_this_shot = false
	shots_taken += 1
	previous_shot_position = ball.global_position
	status_message = "프리킥 %s · 파워 %.0f · 회전 %.1f · 수비벽 통과를 노리세요" % [shot_type, power_0_100, spin]


func _on_miss_area_detected(area_name: String) -> void:
	if shot_resolved or event_popup_active:
		return
	mark_shot_resolved()
	# 골키퍼가 먼저 공을 건드린 뒤 바깥 영역으로 튕겨 나갔다면 노골이 아니라 선방이다.
	if keeper_contact_this_shot:
		shots_saved += 1
		reset_combo("골키퍼 선방")
		_show_result_event("골키퍼 선방", "골키퍼가 공을 막아 골대 바깥으로 튕겨냈습니다.")
		return
	shots_missed += 1
	var message := "프리킥이 골대 왼쪽 바깥으로 벗어났습니다."
	if area_name == "MissAreaRight":
		message = "프리킥이 골대 오른쪽 바깥으로 벗어났습니다."
	elif area_name == "MissAreaTop":
		message = "프리킥이 크로스바 위로 벗어났습니다."
	reset_combo("골문 바깥으로 벗어남")
	_show_result_event("골 실패", message)


func _step_training(delta: float) -> void:
	if shot_resolved or not ball:
		return
	if not ball.is_kicked_moving and ball.flight_time < 0.15:
		return

	# 공통 판정기가 골라인 통과/방향 오류/타임아웃을 동일한 순서로 검사한다.
	# 프리킥은 골키퍼 접촉 여부와 근접 슈팅 보상만 별도로 처리한다.
	var progress := evaluate_shot_progress(delta, previous_shot_position, ball.global_position, 4.5, keeper_contact_this_shot)
	if bool(progress.get("resolved", false)):
		mark_shot_resolved()
		var result: String = String(progress.get("result", "pending"))
		if keeper_contact_this_shot and (result == "outside_goal" or result == "wrong_way" or result == "timeout"):
			shots_saved += 1
			reset_combo("골키퍼 선방")
			_show_result_event("골키퍼 선방", "골키퍼가 프리킥을 막아냈습니다.")
		elif result == "goal":
			goals_scored += 1
			var crossing: Dictionary = progress.get("crossing", {})
			var point: Vector3 = crossing.get("position", ball.global_position)
			var target_distance := Vector2(point.x, point.y).distance_to(Vector2(0.0, 1.55))
			var points := 350
			var message := "골 성공! 프리킥 득점입니다."
			if target_distance <= 0.65:
				points = 650
				message = "환상적인 프리킥! 상단/중앙 정밀 득점입니다."
			elif target_distance <= 1.45:
				points = 500
			var gained_points := points * combo
			add_points(points, "프리킥 득점")
			_show_result_event("GOAL!", "%s\n+%d점 · 누적 %d점" % [message, gained_points, score])
		elif result == "outside_goal":
			shots_missed += 1
			reset_combo("골문 밖 또는 골대 프레임")
			_show_result_event("골 실패", "공이 골문 개구부를 통과하지 못했습니다.")
		elif result == "wrong_way":
			shots_missed += 1
			reset_combo("엉뚱한 방향")
			_show_result_event("골 실패", "프리킥이 골문 반대 방향으로 날아갔습니다.")
		elif result == "timeout":
			if ball.global_position.distance_to(Vector3(0.0, 1.55, GOAL_FRONT_Z)) < 2.2:
				near_misses += 1
				add_points(100, "골문 근접")
				_show_result_event("아쉬운 슈팅", "골문을 살짝 벗어났습니다. 근접 슈팅 +100점")
			else:
				shots_missed += 1
				reset_combo("프리킥 실패")
				_show_result_event("골 실패", "프리킥이 골문에 도달하지 못했습니다.")


	previous_shot_position = ball.global_position

func _show_result_event(title: String, message: String) -> void:
	if advance_after_event:
		return
	advance_after_event = true
	# 결과 팝업/입력 잠금/카메라 잠금은 베이스의 공통 흐름을 사용한다.
	show_round_result(title, message, ROUND_TRANSITION_DELAY, true)


func _on_training_event_continue() -> void:
	if not advance_after_event:
		return
	advance_after_event = false
	# 팝업 닫기 신호가 발생한 프레임의 UI/물리 처리가 끝난 뒤 다음 물리 프레임에서
	# 위치·공·골키퍼·카메라를 한 번에 초기화한다.
	camera_follow_paused = true
	await get_tree().process_frame
	if not is_inside_tree() or not is_running or round_phase == RoundPhase.FINISHED:
		advance_after_event = false
		return
	await get_tree().physics_frame
	if not is_inside_tree() or not is_running or round_phase == RoundPhase.FINISHED:
		advance_after_event = false
		return
	_advance_spot()

func _append_training_result_details(result_data: Dictionary) -> void:
	# 프리킥은 전용 shots_taken 카운터를 사용하므로 공통 시도 횟수에도 반영한다.
	result_data["shots"] = shots_taken
	result_data["shots_taken"] = shots_taken
	result_data["near_misses"] = near_misses


func _finish_training() -> void:
	advance_after_event = false
	status_message = "프리킥 종료 · 성공 %d / 시도 %d · 선방 %d · 근접 %d" % [goals_scored, shots_taken, shots_saved, near_misses]
	super._finish_training()
