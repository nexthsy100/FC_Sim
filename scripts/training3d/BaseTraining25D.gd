class_name BaseTraining25D
extends Node3D

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback


enum RoundPhase { READY, SHOOTING, RESULT, RESETTING, FINISHED }

## 훈련 결과 딕셔너리의 공통 규격 버전. 필드 변경 시 버전을 올린다.
const RESULT_SCHEMA_VERSION: int = 1

signal hud_updated(score: int, combo: int, time_left: float, info_text: String)
signal training_ended(grade: String, final_score: int, xp: int, stat_key: String, result_data: Dictionary)
signal event_popup_requested(title: String, message: String, duration: float)
signal event_popup_closed

@export var training_id: String = "finishing"
@export var training_title: String = "골 결정력 2.5D"
@export var stat_key: String = "finishing"
@export var time_limit: float = 545.0
@export var grade_thresholds: Dictionary = {"S": 2400, "A": 1600, "B": 900, "C": 400}

@export_group("카메라 연출")
## true이면 월드 씬에 배치된 Camera3D의 월드 변환을 공통 기본 카메라로 사용한다.
@export var use_world_camera_transform: bool = true
@export var camera_follow_offset: Vector3 = Vector3(0.65, 2.55, 6.4)
@export var camera_focus_height: float = 1.25
@export var camera_focus_x_factor: float = 0.35
## 공이 좌우로 벗어났을 때 카메라가 따라가는 비율(1 = 공과 같은 x)과 카메라 x 의 최대 절댓값.
@export var camera_follow_x_ratio: float = 0.45
@export var camera_max_abs_x: float = 4.5
## true 이면 카메라를 "공→골대" 직선 위(공 뒤 camera_follow_offset.z)에 두고 골대 쪽을 바라보게 한다.
## 공 위치(세트피스 위치)가 바뀌어도 공은 화면 아래 중앙, 골대는 위 중앙에 온다. 슈팅 중에는 공이 멈춰 있던 위치 기준을 유지한다.
@export var camera_align_to_goal: bool = false
## 정렬 카메라가 바라보는 지점: 공에서 골대까지 거리의 이 비율만큼 앞(0.5 = 중간).
@export var camera_focus_distance_ratio: float = 0.5
var camera_anchor: Vector3 = Vector3(0.25, 0.0, 2.2)
## 실패 판정 이후 공을 따라가며 카메라 구도가 바뀌지 않도록 잠근다.
var camera_follow_paused: bool = false
## 위치 세트에 지정된 카메라 좌표/회전을 유지한다.
var camera_transform_locked: bool = false
@export var camera_min_z: float = 2.5
@export var camera_max_z: float = 13.5
@export var camera_shot_height_bonus: float = 0.4

const GOAL_HALF_WIDTH: float = BallSim25D.REAL_GOAL_WIDTH * 0.5
const GOAL_LEFT_X: float = -GOAL_HALF_WIDTH
const GOAL_RIGHT_X: float = GOAL_HALF_WIDTH
const GOAL_FRONT_Z: float = -13.5
const GOAL_BACK_Z: float = GOAL_FRONT_Z - BallSim25D.REAL_GOAL_DEPTH
const GOAL_HEIGHT_Y: float = BallSim25D.REAL_GOAL_HEIGHT
const POST_RADIUS: float = BallSim25D.REAL_POST_RADIUS
## 바닥 접촉 중 물리 엔진의 미세한 충돌 침투를 허용하는 골 판정 높이 여유(미터).
const GOAL_GROUND_CLEARANCE_TOLERANCE: float = 0.02

var score: int = 0
var combo: int = 1
## 현재 진행 중인 공통 훈련 라운드 번호(1부터 시작).
var training_round: int = 1
var round_phase: RoundPhase = RoundPhase.READY
var shot_timer: float = 0.0
var shot_resolved: bool = false
var time_left: float = 0.0
var is_running: bool = false
var status_message: String = "[골 결정력 전용] WASD 이동 | ←/→ 조준 | ↑/↓ Y높이 | Z/C X스핀 | Space/J 차징 | K 퀵슛"

var ball: SoccerBall25D
var player: Player25D
var goalkeeper: Goalkeeper25D
var reticle: KickReticle25D
var camera: Camera3D
var world_camera_transform: Transform3D = Transform3D.IDENTITY
var world_camera_transform_captured: bool = false
var goal_area: Area3D
var goal_area_entered_this_shot: bool = false
var miss_areas: Array[Area3D] = []
var miss_area_triggered_this_shot: bool = false
var goal_frame_contact_this_shot: bool = false
var goal_collision: StaticBody3D
var previous_ball_position: Vector3 = Vector3.ZERO
var event_popup_active: bool = false
var event_popup_time_left: float = 0.0
var keeper_contact_this_shot: bool = false
var total_shots: int = 0
var goals_scored: int = 0
var shots_saved: int = 0
var shots_missed: int = 0
## 종료 시점의 공통/훈련별 기록을 복사해 UI와 커리어 저장에 전달한다.
var last_training_result: Dictionary = {}
var debug_goal_depth_logged: bool = false

## 훈련별 카메라/공/선수 위치 설정. 실제 값은 data/training_positions.json에서 읽는다.
var training_position_config: Dictionary = {}

func _load_training_position_config() -> void:
	var file := FileAccess.open("res://data/training_positions.json", FileAccess.READ)
	if file == null:
		push_warning("훈련 위치 테이블을 열 수 없습니다: res://data/training_positions.json")
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_warning("훈련 위치 테이블 JSON 형식이 올바르지 않습니다.")
		return
	var root: Dictionary = parsed
	var config: Variant = root.get(training_id, {})
	if not (config is Dictionary):
		push_warning("훈련 위치 설정을 찾을 수 없습니다: " + training_id)
		return
	training_position_config = config.duplicate(true)
	var camera_data: Variant = training_position_config.get("camera", {})
	if camera_data is Dictionary:
		var camera_settings: Dictionary = camera_data
		if camera_settings.has("follow_offset"):
			camera_follow_offset = _position_vector3(camera_settings["follow_offset"], camera_follow_offset)
		if camera_settings.has("focus_height"):
			camera_focus_height = _as_float(camera_settings["focus_height"])
		if camera_settings.has("align_to_goal"):
			camera_align_to_goal = bool(camera_settings["align_to_goal"])
		if camera_settings.has("focus_distance_ratio"):
			camera_focus_distance_ratio = _as_float(camera_settings["focus_distance_ratio"])
		if camera_settings.has("follow_x_ratio"):
			camera_follow_x_ratio = _as_float(camera_settings["follow_x_ratio"])
		if camera_settings.has("max_abs_x"):
			camera_max_abs_x = _as_float(camera_settings["max_abs_x"])
	_debug_position_table_loaded()

func _debug_position_table_loaded() -> void:
	print("[TRAINING_POSITION_TABLE] training=%s camera_offset=%s focus_height=%.2f align_to_goal=%s" % [
		training_id, str(camera_follow_offset), camera_focus_height, str(camera_align_to_goal)
	])

func _get_position_sets() -> Array:
	var value: Variant = training_position_config.get("position_sets", [])
	return value if value is Array else []

func _restore_world_camera_transform() -> void:
	if not camera or not world_camera_transform_captured:
		return
	camera.global_transform = world_camera_transform
	camera_transform_locked = false

func _has_valid_camera_vector(value: Variant) -> bool:
	if not (value is Array) or value.size() < 3:
		return false
	for index in range(3):
		var component: Variant = value[index]
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT:
			return false
		if not is_finite(_as_float(component)):
			return false
	return true

func _apply_position_set_camera(position_set: Dictionary) -> void:
	if not camera:
		camera_transform_locked = false
		return

	# 매 라운드마다 먼저 씬에 배치된 카메라 변환으로 초기화한다.
	# 테이블 값이 불완전하면 이전 라운드의 카메라 값이 남지 않고 맵 배치값을 사용한다.
	_restore_world_camera_transform()

	var camera_position_data: Variant = position_set.get("camera_position", null)
	var camera_rotation_data: Variant = position_set.get("camera_rotation_degrees", null)
	if not _has_valid_camera_vector(camera_position_data) or not _has_valid_camera_vector(camera_rotation_data):
		return

	var camera_pos := _position_vector3(camera_position_data, camera.global_position)
	var camera_rot_deg := _position_vector3(camera_rotation_data, camera.global_rotation_degrees)
	camera.global_position = camera_pos
	camera.global_rotation_degrees = camera_rot_deg
	camera_transform_locked = true

func get_position_section(section_name: String) -> Dictionary:
	var value: Variant = training_position_config.get(section_name, {})
	return value.duplicate(true) if value is Dictionary else {}

func get_position_vector(section_name: String, key: String, fallback: Vector3) -> Vector3:
	var section := get_position_section(section_name)
	if not section.has(key):
		return fallback
	return _position_vector3(section[key], fallback)

func _position_vector3(value: Variant, fallback: Vector3) -> Vector3:
	if value is Array and value.size() >= 3:
		return Vector3(_as_float(value[0]), _as_float(value[1]), _as_float(value[2]))
	return fallback

func _debug_finishing(event_name: String, details: String) -> void:
	if training_id == "finishing":
		print("[FINISHING_DEBUG] %s | %s" % [event_name, details])

func _ready() -> void:
	_bind_scene_nodes()
	var kick_audio_script := preload("res://scripts/systems/ball_kick_audio.gd")
	var kick_audio := kick_audio_script.new() as Node
	kick_audio.name = "BallKickAudio"
	add_child(kick_audio)
	_load_training_position_config()
	_setup_custom_training()
	start_training()

func _bind_scene_nodes() -> void:
	# 3D 환경은 PackedScene에 실제 노드/메시/충돌체로 배치한다.
	# 이 스크립트는 씬에 배치된 리소스를 찾아 게임 로직만 연결한다.
	ball = get_node("SoccerBall25D") as SoccerBall25D
	player = get_node("Player25D") as Player25D
	goalkeeper = get_node("Goalkeeper25D") as Goalkeeper25D
	reticle = get_node("KickReticle25D") as KickReticle25D
	camera = get_node("Camera3D") as Camera3D
	goal_area = get_node_or_null("Goal/GoalArea") as Area3D
	if goal_area and not goal_area.body_entered.is_connected(_on_goal_area_body_entered):
		goal_area.body_entered.connect(_on_goal_area_body_entered)
	goal_collision = get_node_or_null("Goal/GoalCollision") as StaticBody3D
	miss_areas.clear()
	var miss_area_root := get_node_or_null("Goal/MissAreas")
	if miss_area_root:
		for child in miss_area_root.get_children():
			if child is Area3D:
				var miss_area := child as Area3D
				miss_areas.append(miss_area)
				if not miss_area.body_entered.is_connected(_on_miss_area_body_entered.bind(String(miss_area.name))):
					miss_area.body_entered.connect(_on_miss_area_body_entered.bind(String(miss_area.name)))

	if ball and not ball.kicked.is_connected(_on_ball_kicked):
		ball.kicked.connect(_on_ball_kicked)
	if ball and not ball.collision_detected.is_connected(_on_ball_collision_detected):
		ball.collision_detected.connect(_on_ball_collision_detected)
	if goalkeeper:
		goalkeeper.setup(ball)
	if player:
		player.setup(ball)
	if reticle and player:
		reticle.bind(ball, player.kick_handler, goalkeeper)
	if camera:
		camera.current = true
		world_camera_transform = camera.global_transform
		world_camera_transform_captured = true

## 위치 from_pos 에서 골대 중앙을 보는 방향(라디안). 0 = 정면(-z), 양수 = 오른쪽.
func goal_bearing_radians(from_pos: Vector3) -> float:
	return atan2(0.0 - from_pos.x, -(GOAL_FRONT_Z - from_pos.z))

func _update_aligned_camera(lerp_weight: float) -> void:
	if ball and not ball.is_kicked_moving:
		camera_anchor = ball.global_position
	var yaw := goal_bearing_radians(camera_anchor)
	var forward := Vector3(sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, sin(yaw))
	var base_pos := Vector3(camera_anchor.x, 0.0, camera_anchor.z) - forward * camera_follow_offset.z + right * camera_follow_offset.x
	base_pos.y = camera_follow_offset.y + (camera_shot_height_bonus if ball and ball.is_kicked_moving else 0.0)
	camera.global_position = camera.global_position.lerp(base_pos, clampf(lerp_weight, 0.0, 1.0))
	var distance_to_goal := Vector2(camera_anchor.x, camera_anchor.z - GOAL_FRONT_Z).length()
	var look_target := Vector3(camera_anchor.x, camera_focus_height, camera_anchor.z) + forward * (distance_to_goal * camera_focus_distance_ratio)
	camera.look_at(look_target, Vector3.UP)

func _update_setpiece_camera(lerp_weight: float) -> void:
	if not camera:
		return
	if use_world_camera_transform:
		return
	if camera_transform_locked:
		return
	if camera_align_to_goal:
		_update_aligned_camera(lerp_weight)
		return
	var focus_x := 0.0
	var focus_z := 2.2
	if ball:
		focus_x = ball.global_position.x * camera_follow_x_ratio
		focus_z = ball.global_position.z

	var desired_pos := Vector3(
		clampf(focus_x + camera_follow_offset.x, -camera_max_abs_x, camera_max_abs_x),
		camera_follow_offset.y + (camera_shot_height_bonus if ball and ball.is_kicked_moving else 0.0),
		clampf(focus_z + camera_follow_offset.z, camera_min_z, camera_max_z)
	)
	camera.global_position = camera.global_position.lerp(desired_pos, clampf(lerp_weight, 0.0, 1.0))

	var look_target := Vector3(focus_x * camera_focus_x_factor, camera_focus_height, (GOAL_FRONT_Z + focus_z) * 0.5)
	camera.look_at(look_target, Vector3.UP)

func _setup_custom_training() -> void:
	pass

func start_training() -> void:
	last_training_result.clear()
	score = 0
	combo = 1
	training_round = 1
	round_phase = RoundPhase.READY
	shot_timer = 0.0
	shot_resolved = false
	wrong_way_time = 0.0
	camera_follow_paused = false
	status_message = "훈련 준비 완료"
	event_popup_active = false
	event_popup_time_left = 0.0	
	keeper_contact_this_shot = false
	goal_area_entered_this_shot = false
	miss_area_triggered_this_shot = false
	debug_goal_depth_logged = false
	goal_frame_contact_this_shot = false
	total_shots = 0
	goals_scored = 0
	shots_saved = 0
	shots_missed = 0
	time_left = time_limit
	is_running = true
	_reset_round()
	hud_updated.emit(score, combo, time_left, status_message)

func _reset_round() -> void:
	if not ball or not player:
		return
	var h_mode := player.kick_handler.ball_height_mode if player.kick_handler else "ground"
	var h_m := player.kick_handler.custom_height_m if player.kick_handler else -1.0
	var y_n := player.kick_handler.contact_y_norm if player.kick_handler else -0.20
	var ball_spawn := get_position_vector("ball_spawn", "position", Vector3(0.25, 0.0, 2.2))
	var player_offset := get_position_vector("ball_spawn", "player_offset", Vector3(0.47, 0.0, 2.15))
	ball.reset_ball(ball_spawn, h_mode, h_m, y_n)
	_restore_world_camera_transform()
	player.global_position = ball_spawn + player_offset
	reset_round_shot_state()
	_update_setpiece_camera(1.0)


## 라운드가 바뀔 때 모든 훈련이 공유하는 슈팅 판정 상태를 한곳에서 초기화한다.
## 공/선수의 배치와 훈련별 장치는 각 훈련 스크립트가 담당한다.
func reset_round_shot_state() -> void:
	shot_timer = 0.0
	shot_resolved = false
	wrong_way_time = 0.0
	goal_area_entered_this_shot = false
	miss_area_triggered_this_shot = false
	goal_frame_contact_this_shot = false
	keeper_contact_this_shot = false
	debug_goal_depth_logged = false
	previous_ball_position = ball.global_position if is_instance_valid(ball) else Vector3.ZERO
	camera_follow_paused = false
	if player and player.kick_handler:
		player.kick_handler.set_input_blocked(false)
	round_phase = RoundPhase.READY

func _process(delta: float) -> void:
	if not is_running or round_phase == RoundPhase.FINISHED:
		return

	# 세션 제한 시간을 먼저 판정한다. 제한 시간이 끝난 프레임에는
	# 결과 팝업의 다음 라운드 콜백이 실행되지 않도록 즉시 종료한다.
	time_left = maxf(0.0, time_left - delta)
	if time_left <= 0.0:
		_finish_training()
		return

	# 결과 팝업은 월드/물리/카메라를 정지시키지 않으며, 제한 시간도 계속 흐른다.
	if event_popup_active:
		event_popup_time_left -= delta
		if event_popup_time_left <= 0.0:
			close_training_event()
			if not is_running or round_phase == RoundPhase.FINISHED:
				return

	# 골라인/득점 판정을 MissArea보다 먼저 실행한다.
	# 같은 프레임에 골문과 실패 영역을 함께 통과해도 정상 골이 우선 확정된다.
	if not miss_area_triggered_this_shot and not event_popup_active:
		_step_training(delta)
	# 훈련별 판정에서 골/실패 결과가 확정되지 않은 경우에만 MissArea를 검사한다.
	if ball and ball.is_kicked_moving and not miss_area_triggered_this_shot and not event_popup_active:
		var crossed_miss_area := _find_crossed_miss_area(previous_ball_position, ball.global_position)
		if not crossed_miss_area.is_empty():
			_trigger_miss_area(crossed_miss_area)
	previous_ball_position = ball.global_position if ball else Vector3.ZERO
	if not camera_follow_paused:
		_update_setpiece_camera(delta * 5.5)
	hud_updated.emit(score, combo, time_left, status_message)

## 결과가 확정되고 다음 시도로 넘어갈 때 훈련별 스크립트가 호출한다.
## 라운드 번호 증가는 이 공통 함수 한 곳에서만 수행한다.
func advance_training_round() -> int:
	training_round += 1
	return training_round


func _step_training(_delta: float) -> void:
	pass

func _on_ball_collision_detected(body: Node) -> void:
	if not is_running or event_popup_active or not ball or not ball.is_kicked_moving:
		return
	if body == goal_collision or (body and body.name.to_lower().contains("goalcollision")):
		# 골대 프레임에 맞은 공은 즉시 노골로 처리하지 않고 튕긴 뒤 계속 진행시킨다.
		goal_frame_contact_this_shot = true
	if body == goalkeeper or (body and body.name.to_lower().contains("keeper")):
		keeper_contact_this_shot = true

func show_training_event(title: String, message: String, duration: float = 5.0) -> void:
	if event_popup_active or not is_running:
		return
	round_phase = RoundPhase.RESULT
	event_popup_active = true
	event_popup_time_left = maxf(0.1, duration)

	# 공/플레이어/골키퍼의 물리 및 애니메이션은 계속 실행한다.
	# 결과 팝업 동안에는 새 슈팅 입력만 차단한다.
	if player:
		player.touch_move_vector = Vector2.ZERO
		if player.kick_handler:
			player.kick_handler.set_input_blocked(true)
	event_popup_requested.emit(title, message, duration)

func close_training_event() -> void:
	if not event_popup_active:
		return
	round_phase = RoundPhase.RESETTING
	event_popup_active = false
	event_popup_time_left = 0.0
	# 전환 대기 중에는 입력을 계속 잠근다.
	# 다음 라운드의 reset_round_shot_state()가 새 공/선수 배치를 마친 뒤 잠금을 해제한다.
	_on_training_event_continue()
	event_popup_closed.emit()

func _on_training_event_continue() -> void:
	pass


## 슈팅 제한시간과 결과 확정 상태를 모든 훈련이 같은 방식으로 초기화한다.
func begin_shot(duration: float) -> void:
	round_phase = RoundPhase.SHOOTING
	shot_timer = maxf(0.1, duration)
	shot_resolved = false


func tick_shot_timer(delta: float) -> float:
	shot_timer = maxf(0.0, shot_timer - delta)
	return shot_timer


## 모든 슈팅 훈련이 동일한 골라인/실패/타임아웃 순서로 판정한다.
## 반환 result: pending, wrong_way, goal, outside_goal, timeout.
const MAX_ADAPTIVE_GOAL_FLIGHT_TIME: float = 12.0
const GOAL_ARRIVAL_GRACE_TIME: float = 1.0

## 공의 현재 전진 속도와 골라인까지 남은 거리를 기준으로 남은 판정 시간을 보정한다.
## 느린 슈팅은 충분히 기다리되, 비정상적으로 오래 움직이는 공은 최대 12초에서 종료한다.
func _extend_goal_shot_timer(max_flight_time: float) -> void:
	if not is_instance_valid(ball) or not ball.is_kicked_moving:
		return
	var hard_flight_limit := maxf(max_flight_time, MAX_ADAPTIVE_GOAL_FLIGHT_TIME)
	var remaining_distance := maxf(0.0, ball.global_position.z - GOAL_FRONT_Z)
	var forward_speed := maxf(0.0, -ball.linear_velocity.z)
	var remaining_budget := maxf(0.0, hard_flight_limit - ball.flight_time)
	var estimated_remaining := remaining_distance / maxf(forward_speed, 0.15) + GOAL_ARRIVAL_GRACE_TIME
	var adaptive_remaining := minf(estimated_remaining, remaining_budget)
	shot_timer = maxf(shot_timer, adaptive_remaining)


func evaluate_shot_progress(delta: float, previous: Vector3, current: Vector3, max_flight_time: float, ignore_wrong_way: bool = false) -> Dictionary:
	if shot_resolved or not ball:
		return {"resolved": shot_resolved, "result": "pending"}

	if not ball.is_kicked_moving and ball.flight_time < 0.15:
		return {"resolved": false, "result": "pending"}

	# 공이 골 방향으로 느리게 이동하면 남은 거리/속도로 예상 도달 시간을 계산해 제한시간을 연장한다.
	_extend_goal_shot_timer(max_flight_time)
	tick_shot_timer(delta)

	# 골라인 통과는 방향 오류/타임아웃보다 우선한다.
	# 골문 안으로 들어간 공을 같은 프레임의 잘못된 방향 누적값으로 실패 처리하지 않는다.
	var crossing := _did_cross_goal_plane(previous, current)
	if bool(crossing.get("crossed", false)):
		return {
			"resolved": true,
			"result": "goal" if bool(crossing.get("goal", false)) else "outside_goal",
			"crossing": crossing
		}

	if not ignore_wrong_way and ball.flight_time >= 0.25 and is_shot_going_wrong(delta):
		return {"resolved": true, "result": "wrong_way"}

	if not ball.is_kicked_moving or shot_timer <= 0.0 or ball.flight_time >= maxf(max_flight_time, MAX_ADAPTIVE_GOAL_FLIGHT_TIME):
		return {"resolved": true, "result": "timeout"}

	return {"resolved": false, "result": "pending"}


func mark_shot_resolved() -> void:
	if round_phase == RoundPhase.FINISHED:
		return
	shot_resolved = true
	round_phase = RoundPhase.RESULT


## 결과 팝업과 입력 잠금은 공통 처리하고, 카메라 잠금 여부만 훈련별로 선택한다.
func show_round_result(title: String, message: String, duration: float = 1.5, pause_camera: bool = false) -> void:
	if not is_running or round_phase == RoundPhase.FINISHED:
		return
	if pause_camera:
		camera_follow_paused = true
	show_training_event(title, message, duration)

func _on_miss_area_body_entered(body: Node3D, area_name: String) -> void:
	if body == ball:
		# 물리 쿼리 처리 중 씬/공 위치를 변경하지 않도록 실패 처리는 deferred로 실행한다.
		call_deferred("_trigger_miss_area", area_name)

func _trigger_miss_area(area_name: String) -> void:
	if not is_running or event_popup_active or miss_area_triggered_this_shot:
		return
	if not ball or not ball.is_kicked_moving:
		return
	# 상단 센서는 골라인보다 앞쪽에 있거나 물리 프레임의 순서 때문에
	# 골라인 통과 직후 호출될 수 있다. 따라서 센서 이벤트만으로는 절대 실패를
	# 확정하지 않는다. 골라인 통과 높이는 evaluate_shot_progress()가 선분 보간해
	# 판정하므로, 여기서는 상단 센서를 진단 정보로만 취급한다.
	if area_name == "MissAreaTop":
		return

	# GoalArea에 실제 진입한 공은 골문 안으로 들어온 것이므로
	# 뒤쪽/위쪽 실패 센서가 늦게 호출되어도 실패 처리하지 않는다.
	if goal_area_entered_this_shot or _is_in_goal_25d(ball.global_position):
		_debug_finishing("MISS_AREA_IGNORED_GOAL", "area=%s ball_pos=%s goal_area_entered=%s" % [
			area_name, str(ball.global_position), str(goal_area_entered_this_shot)
		])
		return
	# 골대 기둥/크로스바에 맞아 튕긴 공은 MissArea 진입만으로 실패시키지 않는다.
	if goal_frame_contact_this_shot:
		return
	miss_area_triggered_this_shot = true
	_on_miss_area_detected(area_name)

func _on_miss_area_detected(_area_name: String) -> void:
	# 각 훈련 스크립트가 실패 카운트/팝업/다음 라운드를 처리한다.
	pass

func _find_crossed_miss_area(from_pos: Vector3, to_pos: Vector3) -> String:
	for area in miss_areas:
		if not is_instance_valid(area) or not area.monitoring:
			continue
		var collision_shape := area.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if collision_shape == null or collision_shape.disabled or not (collision_shape.shape is BoxShape3D):
			continue
		var inverse := area.global_transform.affine_inverse()
		var local_from := inverse * from_pos
		var local_to := inverse * to_pos
		var half := (collision_shape.shape as BoxShape3D).size * 0.5 + Vector3.ONE * BallSim25D.REAL_BALL_RADIUS
		if _segment_intersects_box(local_from, local_to, half):
			return area.name
	return ""

func _segment_intersects_box(from_pos: Vector3, to_pos: Vector3, half: Vector3) -> bool:
	var direction := to_pos - from_pos
	var t_min := 0.0
	var t_max := 1.0
	for axis in range(3):
		var origin_value: float = from_pos[axis]
		var direction_value: float = direction[axis]
		var min_value: float = -half[axis]
		var max_value: float = half[axis]
		if absf(direction_value) < 0.000001:
			if origin_value < min_value or origin_value > max_value:
				return false
			continue
		var t1 := (min_value - origin_value) / direction_value
		var t2 := (max_value - origin_value) / direction_value
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		t_min = maxf(t_min, t1)
		t_max = minf(t_max, t2)
		if t_min > t_max:
			return false
	return true

func _is_in_goal_25d(pos: Vector3) -> bool:
	var side_clearance := POST_RADIUS + BallSim25D.REAL_BALL_RADIUS
	var bar_clearance := POST_RADIUS + BallSim25D.REAL_BALL_RADIUS
	return pos.x >= GOAL_LEFT_X + side_clearance and pos.x <= GOAL_RIGHT_X - side_clearance and pos.z <= GOAL_FRONT_Z and pos.z >= GOAL_BACK_Z and pos.y >= maxf(0.0, BallSim25D.REAL_BALL_RADIUS - GOAL_GROUND_CLEARANCE_TOLERANCE) and pos.y <= GOAL_HEIGHT_Y - bar_clearance + GOAL_GROUND_CLEARANCE_TOLERANCE

func _on_goal_area_body_entered(body: Node3D) -> void:
	# Area3D는 골문 안쪽 진입을 감지하는 보조 센서다. Area 진입만으로 득점을 확정하지 않는다.
	if body == ball and ball and ball.is_kicked_moving:
		goal_area_entered_this_shot = true
		_debug_finishing("GOAL_AREA_ENTERED", "ball_pos=%s velocity=%s" % [str(ball.global_position), str(ball.linear_velocity)])

func _segment_intersects_goal_volume(from_pos: Vector3, to_pos: Vector3) -> bool:
	# Area3D 신호가 한 물리 프레임에서 누락되더라도 빠른 공의 이동 선분이
	# 골문 내부 볼륨을 통과했는지 검사해 센서와 동일한 보조 확인을 제공한다.
	var side_clearance := POST_RADIUS + BallSim25D.REAL_BALL_RADIUS
	var bar_clearance := POST_RADIUS + BallSim25D.REAL_BALL_RADIUS
	var min_bound := Vector3(
		GOAL_LEFT_X + side_clearance,
		maxf(0.0, BallSim25D.REAL_BALL_RADIUS - GOAL_GROUND_CLEARANCE_TOLERANCE),
		GOAL_BACK_Z
	)
	var max_bound := Vector3(
		GOAL_RIGHT_X - side_clearance,
		GOAL_HEIGHT_Y - bar_clearance + GOAL_GROUND_CLEARANCE_TOLERANCE,
		GOAL_FRONT_Z + 0.15
	)
	var direction := to_pos - from_pos
	var t_min := 0.0
	var t_max := 1.0
	for axis in range(3):
		var origin_value: float = from_pos[axis]
		var direction_value: float = direction[axis]
		if absf(direction_value) < 0.000001:
			if origin_value < min_bound[axis] or origin_value > max_bound[axis]:
				return false
			continue
		var t1 := (min_bound[axis] - origin_value) / direction_value
		var t2 := (max_bound[axis] - origin_value) / direction_value
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		t_min = maxf(t_min, t1)
		t_max = minf(t_max, t2)
		if t_min > t_max:
			return false
	return true

func _did_cross_goal_plane(previous: Vector3, current: Vector3) -> Dictionary:
	# 기본 판정: 공 중심이 골대 전면 골라인을 앞에서 뒤로 통과했는지 선분 보간한다.
	var crossed_front_plane := previous.z > GOAL_FRONT_Z and current.z <= GOAL_FRONT_Z
	# 보조 판정: 프레임 단위 위치 갱신을 놓쳤더라도 공이 골문 안쪽 볼륨에
	# 실제로 들어와 있고 GoalArea/이동 선분 검사가 확인하면 득점 판정을 진행한다.
	var inside_goal_depth := current.z <= GOAL_FRONT_Z and current.z >= GOAL_BACK_Z
	var area_confirmed := goal_area_entered_this_shot or _segment_intersects_goal_volume(previous, current)
	# 골라인 통과 프레임을 놓친 경우의 보조 판정은 골대 프레임 충돌 후 재진입에만 허용한다.
	# 프레임 충돌 없이 공이 이미 골라인 뒤쪽에서 하강하는 것만으로는 득점 처리하지 않는다.
	var entered_goal_volume := inside_goal_depth and area_confirmed and goal_frame_contact_this_shot
	if not crossed_front_plane and not entered_goal_volume:
		return {"crossed": false}

	var crossing := current
	if crossed_front_plane:
		var alpha := (previous.z - GOAL_FRONT_Z) / maxf(previous.z - current.z, 0.000001)
		crossing = previous.lerp(current, alpha)

	# 공 반지름과 골대 프레임 반지름을 제외한 실제 통과 가능 영역.
	var side_clearance := POST_RADIUS + BallSim25D.REAL_BALL_RADIUS
	var bar_clearance := POST_RADIUS + BallSim25D.REAL_BALL_RADIUS
	var opening_valid := crossing.x >= GOAL_LEFT_X + side_clearance and crossing.x <= GOAL_RIGHT_X - side_clearance and crossing.y >= maxf(0.0, BallSim25D.REAL_BALL_RADIUS - GOAL_GROUND_CLEARANCE_TOLERANCE) and crossing.y <= GOAL_HEIGHT_Y - bar_clearance + GOAL_GROUND_CLEARANCE_TOLERANCE
	# 최종 득점 기준은 실제 골라인 통과 지점이 골문 개구부 안쪽인지 여부다.
	# 포스트/크로스바 충돌 후 낮게 굴러 들어오는 경우 Area3D 신호가 누락될 수 있으므로
	# GoalArea는 보조 진단 정보로만 사용하고 득점 필수 조건으로 삼지 않는다.
	# 크로스바/골대 프레임에 맞은 공은 충돌 직후 골라인을 통과한 높이만으로
	# 노골을 확정하지 않는다. 아래로 떨어져 골문 안쪽 유효 볼륨에 들어오는지
	# 다음 물리 프레임들에서 다시 확인한다.
	if crossed_front_plane and not opening_valid and goal_frame_contact_this_shot:
		_debug_finishing("GOAL_FRAME_REBOUND_PENDING", "crossing=%s current=%s area_confirmed=%s" % [
			str(crossing), str(current), str(area_confirmed)
		])
		return {
			"crossed": false,
			"pending_frame_rebound": true,
			"opening_valid": false,
			"area_confirmed": area_confirmed,
			"position": crossing
		}

	var goal_confirmed := opening_valid
	_debug_finishing("GOAL_LINE_CHECK", "previous=%s current=%s crossing=%s opening_valid=%s area_confirmed=%s frame_contact=%s goal=%s" % [str(previous), str(current), str(crossing), str(opening_valid), str(area_confirmed), str(goal_frame_contact_this_shot), str(goal_confirmed)])
	return {
		"crossed": true,
		"goal": goal_confirmed,
		"opening_valid": opening_valid,
		"area_confirmed": area_confirmed,
		"position": crossing
	}

## 골 반대 방향으로 움직이거나 골 방향 전진 성분이 사실상 없는 슛만 실패 후보로 누적한다.
## 골 방향(-z)으로 느리게 움직이는 약한 슛은 속도가 낮다는 이유만으로 실패 처리하지 않는다.
const WRONG_WAY_ALIGNMENT_THRESHOLD: float = 0.15
const WRONG_WAY_TIME: float = 0.3
var wrong_way_time: float = 0.0

func is_shot_going_wrong(delta: float) -> bool:
	if ball == null or not ball.is_kicked_moving:
		wrong_way_time = 0.0
		return false

	# 현재 공 위치에서 골문 중앙으로 향하는 방향과 실제 수평 속도의 정렬도를 비교한다.
	# Z축 속도만 보면 옆으로 향하는 슛도 약한 전진 슛으로 오인할 수 있다.
	var goal_direction := Vector3(0.0, 0.0, GOAL_FRONT_Z) - ball.global_position
	goal_direction.y = 0.0
	var shot_direction := Vector3(ball.linear_velocity.x, 0.0, ball.linear_velocity.z)
	if goal_direction.length_squared() < 0.0001 or shot_direction.length_squared() < 0.0001:
		wrong_way_time += delta
	elif shot_direction.normalized().dot(goal_direction.normalized()) < WRONG_WAY_ALIGNMENT_THRESHOLD:
		wrong_way_time += delta
	else:
		wrong_way_time = 0.0

	return wrong_way_time >= WRONG_WAY_TIME

func _on_ball_kicked(shot_type: String, power_0_100: float, foot_style: String, height_mode: String, _spin: float, up_vel: float) -> void:
	if not is_running or round_phase == RoundPhase.FINISHED:
		return
	var kick_audio := get_node_or_null("BallKickAudio")
	if is_instance_valid(kick_audio):
		kick_audio.call("play_kick")
	round_phase = RoundPhase.SHOOTING
	wrong_way_time = 0.0
	camera_follow_paused = false
	goal_area_entered_this_shot = false
	miss_area_triggered_this_shot = false
	goal_frame_contact_this_shot = false
	keeper_contact_this_shot = false
	debug_goal_depth_logged = false
	total_shots += 1
	_debug_finishing("SHOT_STARTED", "shot=%d type=%s power=%.1f ball_pos=%s velocity=%s" % [total_shots, shot_type, power_0_100, str(ball.global_position), str(ball.linear_velocity)])
	status_message = "%s [%s | %s | 상승속도:%.1fm/s] | 세기:%d/100" % [
		shot_type, foot_style, height_mode, up_vel, int(round(power_0_100))
	]

func add_points(base_pts: int, reason: String = "") -> void:
	if not is_running or round_phase == RoundPhase.FINISHED or base_pts <= 0:
		return
	var gained: int = base_pts * combo
	score += gained
	_debug_finishing("POINTS_ADDED", "base=%d gained=%d total_score=%d reason=%s" % [base_pts, gained, score, reason])
	combo = mini(combo + 1, 5)
	status_message = "+%d점 (%s) [x%d 콤보]" % [gained, reason, combo]

func reset_combo(reason: String = "미스") -> void:
	if not is_running or round_phase == RoundPhase.FINISHED:
		return
	combo = 1
	status_message = "%s - 콤보 초기화" % reason

## 점수 기준 등급 산정은 모든 훈련이 동일한 순서와 규칙을 사용한다.
func calculate_training_grade(final_score: int) -> String:
	for grade in ["S", "A", "B", "C"]:
		if final_score >= int(grade_thresholds.get(grade, 0)):
			return grade
	return "F"


## 훈련 등급에 따른 기본 EXP 보상도 공통 테이블에서 관리한다.
func calculate_training_xp(grade: String) -> int:
	var xp_table: Dictionary = {"S": 250, "A": 180, "B": 120, "C": 70, "F": 30}
	return int(xp_table.get(grade, xp_table["F"]))


## 결과 통계 비율은 모든 훈련에서 동일한 기준(성공/전체 시도)으로 계산한다.
func calculate_result_percentage(value: int, attempts: int) -> float:
	if attempts <= 0:
		return 0.0
	return snappedf((_as_float(value) / _as_float(attempts)) * 100.0, 0.1)


## 훈련별 스크립트는 이 훅에 고유 통계를 추가하고, 공통 결과 구조는 베이스가 구성한다.
func _append_training_result_details(_result_data: Dictionary) -> void:
	pass


## 모든 훈련의 종료 결과를 같은 데이터 구조로 확정한다.
func _finish_training() -> void:
	if round_phase == RoundPhase.FINISHED or not is_running:
		return
	is_running = false
	round_phase = RoundPhase.FINISHED
	shot_resolved = true
	shot_timer = 0.0
	camera_follow_paused = true
	# 종료 시 열려 있던 라운드 팝업만 닫고, 다음 라운드 콜백은 호출하지 않는다.
	var had_event_popup := event_popup_active
	event_popup_active = false
	event_popup_time_left = 0.0
	if had_event_popup:
		event_popup_closed.emit()
	if player and player.kick_handler:
		player.kick_handler.set_input_blocked(true)
	var final_score := maxi(0, score)
	var grade := calculate_training_grade(final_score)
	var xp := calculate_training_xp(grade)
	var result_data: Dictionary = {
		"schema_version": RESULT_SCHEMA_VERSION,
		"training_id": training_id,
		"training_title": training_title,
		"stat_key": stat_key,
		"grade": grade,
		"score": final_score,
		"xp": xp,
		"shots": total_shots,
		"attempts": total_shots,
		"goals": goals_scored,
		"saves": shots_saved,
		"misses": shots_missed,
		"accuracy_percent": 0.0,
		"save_rate_percent": 0.0,
		"miss_rate_percent": 0.0,
		"combo": combo
	}
	_append_training_result_details(result_data)
	# 훈련별 시도 카운터를 반영한 최종 공통 비율을 계산한다.
	var attempts := maxi(0, int(result_data.get("shots", total_shots)))
	result_data["attempts"] = attempts
	result_data["accuracy_percent"] = calculate_result_percentage(int(result_data.get("goals", goals_scored)), attempts)
	result_data["save_rate_percent"] = calculate_result_percentage(int(result_data.get("saves", shots_saved)), attempts)
	result_data["miss_rate_percent"] = calculate_result_percentage(int(result_data.get("misses", shots_missed)), attempts)
	last_training_result = result_data.duplicate(true)
	training_ended.emit(grade, final_score, xp, stat_key, last_training_result)
