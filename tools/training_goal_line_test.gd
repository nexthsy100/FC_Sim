extends SceneTree

const TrainingScript = preload("res://scripts/training3d/BaseTraining25D.gd")
const BallScript = preload("res://scripts/training3d/physics/SoccerBall25D.gd")

# Prevent BaseTraining25D._ready() from binding a full playable world or starting training.
class GoalRegressionFixture extends "res://scripts/training3d/BaseTraining25D.gd":
	func _ready() -> void:
		pass

var failures: int = 0

func _initialize() -> void:
	call_deferred("_run_tests")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[TRAINING_GOAL_TEST] PASS: %s" % label)
	else:
		failures += 1
		push_error("[TRAINING_GOAL_TEST] FAIL: %s" % label)

func _run_tests() -> void:
	var training = TrainingScript.new()
	var front := float(training.GOAL_FRONT_Z)

	var normal := training._did_cross_goal_plane(
		Vector3(0.0, 1.40, front + 0.10),
		Vector3(0.0, 1.40, front - 0.10)
	)
	_check(bool(normal.get("crossed", false)) and bool(normal.get("goal", false)), "정상적인 골문 중앙 슛은 득점")

	var high_then_drop := training._did_cross_goal_plane(
		Vector3(0.0, 2.50, front + 0.10),
		Vector3(0.0, 2.00, front - 0.10)
	)
	_check(bool(high_then_drop.get("crossed", false)) and bool(high_then_drop.get("goal", false)), "상단 센서 높이에서 하강해 골라인 유효 높이로 통과하면 득점")

	var over_bar := training._did_cross_goal_plane(
		Vector3(0.0, 2.50, front + 0.10),
		Vector3(0.0, 2.50, front - 0.10)
	)
	_check(bool(over_bar.get("crossed", false)) and not bool(over_bar.get("goal", true)), "골라인에서 크로스바 위면 노골")

	var wide := training._did_cross_goal_plane(
		Vector3(3.60, 1.40, front + 0.10),
		Vector3(3.60, 1.40, front - 0.10)
	)
	_check(bool(wide.get("crossed", false)) and not bool(wide.get("goal", true)), "골라인에서 포스트 바깥이면 노골")

	training.goal_frame_contact_this_shot = true
	var rebound := training._did_cross_goal_plane(
		Vector3(0.0, 2.50, front + 0.10),
		Vector3(0.0, 2.50, front - 0.10)
	)
	_check(not bool(rebound.get("crossed", false)) and bool(rebound.get("pending_frame_rebound", false)), "골대 프레임 접촉 후에는 튕김 궤적 재검사")

	training.goal_frame_contact_this_shot = false
	var late_descent_without_contact := training._did_cross_goal_plane(
		Vector3(0.0, 2.40, front - 0.05),
		Vector3(0.0, 2.00, front - 0.20)
	)
	_check(not bool(late_descent_without_contact.get("crossed", false)), "골라인 뒤쪽에서 하강만 한 공은 득점으로 오판하지 않음")

	training.goal_frame_contact_this_shot = true
	var late_reentry_after_contact := training._did_cross_goal_plane(
		Vector3(0.0, 2.40, front - 0.05),
		Vector3(0.0, 2.00, front - 0.20)
	)
	_check(bool(late_reentry_after_contact.get("crossed", false)) and bool(late_reentry_after_contact.get("goal", false)), "골대 프레임 충돌 후 골문 안쪽 재진입은 득점")

	training.goal_frame_contact_this_shot = false
	var upper_edge := training._did_cross_goal_plane(
		Vector3(0.0, 2.29, front + 0.10),
		Vector3(0.0, 2.29, front - 0.10)
	)
	_check(bool(upper_edge.get("crossed", false)) and bool(upper_edge.get("goal", false)), "크로스바 아래 유효 높이 경계는 득점")

	var lower_edge := training._did_cross_goal_plane(
		Vector3(0.0, 0.09, front + 0.10),
		Vector3(0.0, 0.09, front - 0.10)
	)
	_check(bool(lower_edge.get("crossed", false)) and bool(lower_edge.get("goal", false)), "골문 하단 유효 높이 경계는 득점")

	var ground_miss := training._did_cross_goal_plane(
		Vector3(0.0, 0.05, front + 0.10),
		Vector3(0.0, 0.05, front - 0.10)
	)
	_check(bool(ground_miss.get("crossed", false)) and not bool(ground_miss.get("goal", true)), "골문 하단 아래 통과는 노골")

	# 골키퍼/골대 충돌 신호와 MissArea 우선순위도 별도 회귀 검사한다.
	var collision_training = GoalRegressionFixture.new()
	root.add_child(collision_training)
	var test_ball = BallScript.new()
	collision_training.add_child(test_ball)
	collision_training.ball = test_ball
	collision_training.is_running = true
	test_ball.is_kicked_moving = true

	var keeper_body := Node3D.new()
	keeper_body.name = "GoalkeeperCollision"
	collision_training.add_child(keeper_body)
	# Defer global_transform reads until Godot has completed tree entry for all fixtures.
	await process_frame
	collision_training._on_ball_collision_detected(keeper_body)
	_check(collision_training.keeper_contact_this_shot, "골키퍼 충돌 신호는 선방 접촉으로 기록")

	var frame_body := Node3D.new()
	frame_body.name = "GoalCollisionCrossbar"
	collision_training.add_child(frame_body)
	collision_training._on_ball_collision_detected(frame_body)
	_check(collision_training.goal_frame_contact_this_shot, "골대 프레임 충돌 신호는 리바운드 상태로 기록")

	collision_training.reset_round_shot_state()
	_check(not collision_training.keeper_contact_this_shot and not collision_training.goal_frame_contact_this_shot, "새 슈팅 라운드에서 골키퍼·골대 접촉 상태 초기화")

	# 같은 프레임에 골라인을 통과하면서 수평 방향 정렬도는 낮더라도 골 판정이 우선한다.
	test_ball.flight_time = 0.30
	test_ball.linear_velocity = Vector3(5.0, 0.0, 0.0)
	var goal_before_wrong_way := collision_training.evaluate_shot_progress(
		0.016,
		Vector3(0.0, 1.40, float(collision_training.GOAL_FRONT_Z) + 0.10),
		Vector3(0.0, 1.40, float(collision_training.GOAL_FRONT_Z) - 0.10),
		2.0
	)
	_check(bool(goal_before_wrong_way.get("resolved", false)) and String(goal_before_wrong_way.get("result", "")) == "goal", "동일 프레임 골라인 통과는 방향 오류 및 타임아웃보다 우선")

	# 골 방향 반대 이동은 짧은 누적 시간 기준을 충족할 때만 실패 처리한다.
	collision_training.shot_resolved = false
	collision_training.shot_timer = 5.0
	test_ball.flight_time = 0.30
	test_ball.is_kicked_moving = true
	test_ball.global_position = Vector3(0.0, 1.0, 0.0)
	test_ball.linear_velocity = Vector3(0.0, 0.0, 2.0)
	var wrong_way_result := collision_training.evaluate_shot_progress(
		0.31,
		Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, 1.0, 0.01),
		5.0
	)
	_check(bool(wrong_way_result.get("resolved", false)) and String(wrong_way_result.get("result", "")) == "wrong_way", "골 반대 방향 이동이 누적 기준을 넘으면 wrong_way 판정")

	collision_training._trigger_miss_area("MissAreaTop")
	_check(not collision_training.miss_area_triggered_this_shot, "상단 실패 센서는 골라인 판정보다 먼저 노골을 확정하지 않음")

	collision_training.goal_area_entered_this_shot = true
	collision_training._trigger_miss_area("MissAreaBack")
	_check(not collision_training.miss_area_triggered_this_shot, "골문 진입 후 뒤쪽 실패 센서는 노골로 덮어쓰지 않음")

	collision_training.goal_area_entered_this_shot = false
	collision_training.goal_frame_contact_this_shot = true
	collision_training._trigger_miss_area("MissAreaLeft")
	_check(not collision_training.miss_area_triggered_this_shot, "골대 프레임 리바운드 중 실패 센서는 판정을 보류")

	collision_training.goal_frame_contact_this_shot = false
	collision_training._trigger_miss_area("MissAreaLeft")
	_check(collision_training.miss_area_triggered_this_shot, "일반적인 골문 바깥 진입은 실패 후보로 한 번만 기록")
	collision_training._trigger_miss_area("MissAreaRight")
	_check(collision_training.miss_area_triggered_this_shot, "중복 실패 센서 신호는 같은 슈팅에서 재처리하지 않음")

	keeper_body.free()
	frame_body.free()
	test_ball.free()
	collision_training.free()
	await process_frame

	training.free()
	await process_frame
	await process_frame
	if failures == 0:
		print("[TRAINING_GOAL_TEST] ALL PASS")
		quit(0)
	else:
		push_error("[TRAINING_GOAL_TEST] %d test(s) failed" % failures)
		quit(1)
