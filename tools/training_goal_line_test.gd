extends SceneTree

const TrainingScript = preload("res://scripts/training3d/BaseTraining25D.gd")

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

	training.free()
	await process_frame
	await process_frame
	if failures == 0:
		print("[TRAINING_GOAL_TEST] ALL PASS")
		quit(0)
	else:
		push_error("[TRAINING_GOAL_TEST] %d test(s) failed" % failures)
		quit(1)
