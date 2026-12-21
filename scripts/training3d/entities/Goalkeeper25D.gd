class_name Goalkeeper25D
extends CharacterBody3D

@export_range(1.0, 12.0, 0.1) var move_speed: float = 5.0
@export_range(1.0, 6.0, 0.1) var recovery_speed: float = 2.5
@export var min_x: float = -3.35
@export var max_x: float = 3.35
@export var keeper_height_m: float = BallSim25D.REAL_KEEPER_HEIGHT
@export_range(2.0, 14.0, 0.5) var reaction_distance: float = 9.0
@export_range(0.1, 1.5, 0.01) var move_duration: float = 0.25
@export_range(0.4, 2.0, 0.05) var recovery_duration: float = 0.95
@export_range(0.1, 1.0, 0.05) var jump_height: float = 0.48
@export_range(0.15, 0.8, 0.05) var jump_duration: float = 0.32
@export_range(0.03, 0.3, 0.01) var jump_timing_tolerance: float = 0.12
@export_range(0.0, 0.35, 0.01) var jump_timing_variance: float = 0.18
@export_range(0.2, 1.5, 0.05) var hold_duration: float = 0.65
@export_range(0.5, 2.0, 0.05) var max_hold_duration: float = 1.35

const STATE_READY := 0
const STATE_MOVING := 1
const STATE_HOLDING := 2
const STATE_RECOVERING := 3
const STATE_JUMPING := 4
const STATE_WAITING_TO_JUMP := 5
const SAVE_HEIGHT_HIGH := 1.42

var ball: SoccerBall25D = null
# 골 결정력 훈련에서 외형/충돌을 비활성화할 때 사용하는 공개 참조
var mesh_inst: MeshInstance3D = null
var col_shape: CollisionShape3D = null
var keeper_collision_shape: CollisionShape3D = null

var home_position: Vector3 = Vector3.ZERO
var move_start_position: Vector3 = Vector3.ZERO
var move_target_position: Vector3 = Vector3.ZERO
var recovery_start_position: Vector3 = Vector3.ZERO
var current_move_duration: float = 0.55
var current_recovery_duration: float = 0.95

var state: int = STATE_READY
var state_elapsed: float = 0.0
var should_jump: bool = false
var hold_elapsed: float = 0.0
var predicted_arrival_time: float = 0.0
var save_elapsed: float = 0.0
var jump_wait_duration: float = 0.0
var jump_timing_offset: float = 0.0
var planned_jump_apex_time: float = 0.0
var save_contact_this_shot: bool = false
var deflection_applied_this_shot: bool = false


func _ready() -> void:
	home_position = global_position
	mesh_inst = get_node_or_null("BodyMesh") as MeshInstance3D
	col_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	keeper_collision_shape = col_shape
	_set_keeper_collision_enabled(true)


func setup(target_ball: SoccerBall25D) -> void:
	ball = target_ball
	if not is_instance_valid(ball):
		return

	if not ball.collision_detected.is_connected(_on_ball_collision_detected):
		ball.collision_detected.connect(_on_ball_collision_detected)
	if not ball.kicked.is_connected(_on_ball_kicked):
		ball.kicked.connect(_on_ball_kicked)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(ball):
		return

	if state == STATE_READY:
		if ball.is_kicked_moving:
			_try_start_save()
		return

	save_elapsed += delta
	if not ball.is_kicked_moving and (state == STATE_MOVING or state == STATE_WAITING_TO_JUMP):
		_start_holding()

	if state == STATE_MOVING:
		_update_movement(delta)
	elif state == STATE_WAITING_TO_JUMP:
		_update_waiting_to_jump(delta)
	elif state == STATE_JUMPING:
		_update_jump(delta)
	elif state == STATE_HOLDING:
		_update_holding(delta)
	elif state == STATE_RECOVERING:
		_update_recovery(delta)

	_update_jump_collision_window()


func _try_start_save() -> void:
	var incoming_velocity := ball.linear_velocity
	if incoming_velocity.z >= -0.1:
		return

	# 공이 골키퍼 선을 이미 통과한 뒤에는 반응하지 않는다.
	if ball.global_position.z < global_position.z - 0.15:
		return

	var time_to_keeper := (global_position.z - ball.global_position.z) / incoming_velocity.z
	if time_to_keeper < 0.0 or time_to_keeper > 0.9:
		return

	if absf(global_position.z - ball.global_position.z) > reaction_distance:
		return

	var predicted_x := ball.global_position.x + incoming_velocity.x * time_to_keeper
	var predicted_y := ball.global_position.y + incoming_velocity.y * time_to_keeper - 4.9 * time_to_keeper * time_to_keeper

	# 슈팅이 향하는 좌우 위치로 이동한다. 몸을 기울이거나 눕히지 않는다.
	var target_x := clampf(predicted_x, min_x, max_x)
	should_jump = predicted_y >= SAVE_HEIGHT_HIGH

	predicted_arrival_time = time_to_keeper
	save_elapsed = 0.0
	jump_wait_duration = 0.0
	jump_timing_offset = randf_range(-jump_timing_variance, jump_timing_variance)
	planned_jump_apex_time = 0.0
	hold_elapsed = 0.0
	save_contact_this_shot = false
	move_start_position = global_position
	move_target_position = Vector3(
		target_x,
		home_position.y,
		home_position.z
	)
	# 빠른 반응을 위해 이동 시간을 줄인다. 짧은 이동도 즉시 출발하도록 최소 시간은 0.18초로 둔다.
	var move_distance := move_start_position.distance_to(move_target_position)
	current_move_duration = maxf(move_duration, (0.75 * move_distance) / maxf(move_speed, 0.1))
	state = STATE_MOVING
	state_elapsed = 0.0


func _update_movement(delta: float) -> void:
	state_elapsed += delta
	var progress := clampf(state_elapsed / maxf(current_move_duration, 0.01), 0.0, 1.0)
	# Ease-out: 출발 직후 빠르게 반응하고 목표 위치에 가까워질수록 부드럽게 감속한다.
	var eased := 1.0 - pow(1.0 - progress, 2.0)

	global_position = move_start_position.lerp(move_target_position, eased)

	if progress >= 1.0:
		if should_jump:
			_schedule_jump_for_arrival()
		else:
			_start_holding()


func _schedule_jump_for_arrival() -> void:
	# 점프 최고점이 공의 예상 도착 시각과 일치하도록 시작 시점을 역산한다.
	var desired_jump_start := maxf(0.0, predicted_arrival_time - jump_duration * 0.5 + jump_timing_offset)
	var actual_jump_start := maxf(current_move_duration, desired_jump_start)
	planned_jump_apex_time = actual_jump_start + jump_duration * 0.5
	jump_wait_duration = maxf(0.0, actual_jump_start - current_move_duration)
	if jump_wait_duration > 0.001:
		state = STATE_WAITING_TO_JUMP
		state_elapsed = 0.0
	else:
		_start_jump()


func _update_waiting_to_jump(delta: float) -> void:
	state_elapsed += delta
	if state_elapsed >= jump_wait_duration:
		_start_jump()


func _start_jump() -> void:
	# 점프의 최고점이 공 도착 예정 시각에 오도록 대기 후 점프한다.
	state = STATE_JUMPING
	state_elapsed = 0.0


func _update_jump(delta: float) -> void:
	state_elapsed += delta
	var progress := clampf(state_elapsed / maxf(jump_duration, 0.01), 0.0, 1.0)
	# 포물선 형태로 상승한 뒤 같은 시간 안에 다시 바닥으로 착지한다.
	var jump_arc := 4.0 * progress * (1.0 - progress)
	global_position.x = move_target_position.x
	global_position.y = home_position.y + jump_height * jump_arc
	global_position.z = home_position.z

	if progress >= 1.0:
		global_position.y = home_position.y
		_start_holding()


func _start_holding() -> void:
	state = STATE_HOLDING
	state_elapsed = 0.0
	hold_elapsed = 0.0


func _update_holding(delta: float) -> void:
	hold_elapsed += delta
	# 공이 골키퍼 선을 통과했거나 멈춘 뒤에도 최소 대기시간 동안 위치를 지킨다.
	var ball_passed_keeper := false
	if is_instance_valid(ball):
		ball_passed_keeper = ball.global_position.z < home_position.z - 0.35
	var ball_stopped := not ball.is_kicked_moving or ball.linear_velocity.length() < 0.35
	var minimum_hold := maxf(hold_duration, maxf(0.0, predicted_arrival_time - current_move_duration) + 0.18)
	if (hold_elapsed >= minimum_hold and (ball_passed_keeper or ball_stopped)) or hold_elapsed >= max_hold_duration:
		_start_recovery()


func _start_recovery() -> void:
	state = STATE_RECOVERING
	state_elapsed = 0.0
	recovery_start_position = global_position
	var recovery_distance := recovery_start_position.distance_to(home_position)
	current_recovery_duration = maxf(recovery_duration, recovery_distance / maxf(recovery_speed, 0.1))


func _update_recovery(delta: float) -> void:
	state_elapsed += delta
	var progress := clampf(state_elapsed / maxf(current_recovery_duration, 0.01), 0.0, 1.0)
	var eased := progress * progress * (3.0 - 2.0 * progress)

	global_position = recovery_start_position.lerp(home_position, eased)

	if progress >= 1.0:
		_reset_ready_position()


func _reset_ready_position() -> void:
	if not is_inside_tree():
		return
	global_position = home_position
	state = STATE_READY
	state_elapsed = 0.0
	save_elapsed = 0.0
	should_jump = false
	hold_elapsed = 0.0
	predicted_arrival_time = 0.0
	jump_wait_duration = 0.0
	jump_timing_offset = 0.0
	planned_jump_apex_time = 0.0
	_set_keeper_collision_enabled(true)


func _set_keeper_collision_enabled(enabled: bool) -> void:
	if is_instance_valid(keeper_collision_shape):
		keeper_collision_shape.disabled = not enabled


func _update_jump_collision_window() -> void:
	if not is_instance_valid(keeper_collision_shape):
		return
	# 낮은 슛은 기존 몸 충돌을 유지한다. 높은 슛은 점프 최고점 근처의
	# 짧은 시간에만 충돌체를 켜서 타이밍이 빗나가면 공이 통과하게 한다.
	if not should_jump:
		_set_keeper_collision_enabled(true)
		return
	var arrival_window_open := absf(save_elapsed - predicted_arrival_time) <= jump_timing_tolerance
	var apex_is_aligned := absf(planned_jump_apex_time - predicted_arrival_time) <= jump_timing_tolerance
	_set_keeper_collision_enabled(arrival_window_open and apex_is_aligned)


func reset_for_next_shot() -> void:
	deflection_applied_this_shot = false
	save_contact_this_shot = false
	_reset_ready_position()


func _on_ball_kicked(
	_shot_type: String,
	_power_0_100: float,
	_foot_style: String,
	_height_mode: String,
	_spin: float,
	_up_vel: float
) -> void:
	if not is_inside_tree():
		return
	deflection_applied_this_shot = false
	save_contact_this_shot = false
	_reset_ready_position()


func _on_ball_collision_detected(body: Node) -> void:
	if body != self or not is_instance_valid(ball):
		return
	if not ball.is_kicked_moving or deflection_applied_this_shot:
		return

	deflection_applied_this_shot = true
	save_contact_this_shot = true
	if state != STATE_HOLDING:
		_start_holding()

	# 기본 물리 충돌은 유지하고, 공이 골대 방향으로 다시 진행하지 않도록
	# 충돌 지점에 따라 측면/위쪽으로 약한 보조 충격량을 적용한다.
	var keeper_center := global_position + Vector3(0.0, keeper_height_m * 0.5, 0.0)
	var contact_offset := ball.global_position - keeper_center
	var deflection_direction := Vector3(
		contact_offset.x * 0.35,
		maxf(contact_offset.y, 0.0) * 0.2 + 0.12,
		1.0
	).normalized()
	var impulse_strength := clampf(ball.linear_velocity.length() * 0.22, 1.2, 3.8)
	ball.apply_central_impulse(deflection_direction * impulse_strength * ball.mass)
	# 프리킥은 -Z 방향으로 골문을 향한다. 선방 접촉이 감지되면 공의 진행을 확실히 반전시켜
	# 충돌 후에도 공이 골라인 안으로 계속 진행하는 상황을 막는다.
	ball.linear_velocity.z = maxf(absf(ball.linear_velocity.z) * 0.45, 2.5)
