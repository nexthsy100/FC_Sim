extends BaseTraining25D

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 골 결정력: 타깃 패널을 파괴한 뒤 실제 골라인 판정을 진행하고, 성공 시 기본 점수와 타깃 보너스를 함께 지급한다.

const TARGET_HIT_POINTS: int = 500
const TARGET_FRAGMENT_COUNT: int = 12
const TARGET_SHATTER_SOUND: AudioStream = preload("res://Sound/Target_Shatter.wav")
const ROUND_TRANSITION_DELAY: float = 1.5
const GOAL_BASE_POINTS: int = 250

var target_pos: Vector3 = Vector3(-2.4, 1.5, GOAL_FRONT_Z)
var last_target_pos: Vector3 = Vector3(-999.0, -999.0, -999.0)
var last_ball_spawn: Vector3 = Vector3(999.0, 0.0, 999.0)
var position_set_index: int = 0
var active_position_set_id: int = 1
var target_mesh: MeshInstance3D
var target_panels: Array[Dictionary] = []
var target_hits_this_shot: int = 0
var total_target_panels_broken: int = 0
var goal_base_points_total: int = 0
var target_bonus_points_total: int = 0
var target_panel_scale: float = 1.0
var target_panel_half_size: Vector2 = Vector2(0.325, 0.325)
var round_transitioning: bool = false

func _ready() -> void:
	training_id = "finishing"
	training_title = "골 결정력"
	stat_key = "finishing"
	time_limit = 45.0
	grade_thresholds = {"S": 2400, "A": 1600, "B": 900, "C": 400}
	super._ready()


func start_training() -> void:
	position_set_index = 0
	active_position_set_id = 1
	round_transitioning = false
	target_hits_this_shot = 0
	total_target_panels_broken = 0
	goal_base_points_total = 0
	target_bonus_points_total = 0
	# 재훈련 시 이전 세션에서 파괴된 패널도 복구하고 첫 라운드 크기로 초기화한다.
	last_target_pos = Vector3(-999.0, -999.0, -999.0)
	_move_target()
	camera_transform_locked = false
	super.start_training()


func _setup_custom_training() -> void:
	target_mesh = get_node_or_null("TargetMarker") as MeshInstance3D
	_build_target_panels()

	# Player25D는 외형이 아닌 KickInput25D를 보유한 입력 컨트롤러로만 사용한다.
	# 선수 모델/충돌은 제거해 훈련 화면과 공 물리에 영향을 주지 않게 한다.
	if player:
		player.movement_enabled = false
		# 선수 외형과 충돌체를 숨긴 상태에서 CharacterBody3D 물리만 계속 돌면
		# is_on_floor()가 항상 false가 되어 중력으로 플레이어가 바닥 아래로 떨어진다.
		# KickInput25D는 별도 Node의 _process()에서 동작하므로 물리 처리만 중지한다.
		player.set_physics_process(false)
		player.velocity = Vector3.ZERO
		if player.body_mesh:
			player.body_mesh.visible = false
		if player.col_shape:
			player.col_shape.disabled = true
		player.collision_layer = 0
		player.collision_mask = 0

	# 골 결정력 훈련에는 골키퍼가 필요 없다. 공유 씬 노드는 남겨두되
	# 외형/충돌/이동을 비활성화해 다른 훈련(프리킥)에는 영향을 주지 않는다.
	if goalkeeper:
		goalkeeper.set_physics_process(false)
		goalkeeper.velocity = Vector3.ZERO
		if goalkeeper.mesh_inst:
			goalkeeper.mesh_inst.visible = false
		if goalkeeper.col_shape:
			goalkeeper.col_shape.disabled = true
		goalkeeper.collision_layer = 0
		goalkeeper.collision_mask = 0

	# 조준 궤적 계산에서도 골키퍼를 제외한다.
	if reticle and player:
		reticle.bind(ball, player.kick_handler, null)
		# 골 결정력 훈련에서는 슈팅 후 조준용 3D UI가 공을 따라가지 않도록 숨긴다.
		reticle.hide_while_ball_moving = true


## 타깃 패널은 데이터 설정에 따라 생성하고, 매 라운드 골문 안에 서로 겹치지 않게 재배치한다.
func _build_target_panels() -> void:
	if not is_instance_valid(target_mesh):
		return
	var settings := get_position_section("target_spawn")
	var panel_size_data: Variant = settings.get("panel_size", [0.65, 0.65, 0.2])
	var panel_size := Vector3(0.65, 0.65, 0.2)
	if panel_size_data is Array and panel_size_data.size() >= 3:
		panel_size = Vector3(_as_float(panel_size_data[0]), _as_float(panel_size_data[1]), _as_float(panel_size_data[2]))
	target_panel_scale = 1.0
	var panel_count := clampi(int(settings.get("panel_count", 3)), 1, 6)
	var source_mesh := target_mesh.mesh as BoxMesh
	if source_mesh == null:
		push_warning("골 결정력 타깃은 BoxMesh여야 합니다.")
		return
	source_mesh = source_mesh.duplicate() as BoxMesh
	source_mesh.size = panel_size
	target_panel_half_size = Vector2(panel_size.x, panel_size.y) * 0.5
	target_mesh.mesh = source_mesh
	target_mesh.scale = Vector3.ONE
	target_mesh.scale = Vector3.ONE * target_panel_scale
	target_panels.clear()
	target_panels.append({"mesh": target_mesh, "position": Vector3.ZERO, "broken": false})
	for index in range(1, panel_count):
		var panel := MeshInstance3D.new()
		panel.name = "TargetPanel%02d" % (index + 1)
		panel.mesh = source_mesh.duplicate() as BoxMesh
		# 씬에 배치된 TargetMarker의 실제 표시 머티리얼(표면 오버라이드 포함)을 복사한다.
		panel.set_surface_override_material(0, target_mesh.get_active_material(0))
		panel.scale = Vector3.ONE
		add_child(panel)
		target_panels.append({"mesh": panel, "position": Vector3.ZERO, "broken": false})


func _get_target_panel_scales() -> Array[float]:
	var settings := get_position_section("target_spawn")
	var progression: Variant = settings.get("size_progression", [])
	var selected_scales: Array = [1.0, 1.0, 1.0]
	if progression is Array:
		for stage_value in progression:
			if not (stage_value is Dictionary):
				continue
			var stage: Dictionary = stage_value
			if int(stage.get("from_round", 1)) > training_round:
				continue
			var stage_scales: Variant = stage.get("scales", [])
			if stage_scales is Array and not stage_scales.is_empty():
				selected_scales = stage_scales
	var result: Array[float] = []
	for index in range(target_panels.size()):
		var raw_scale := 1.0
		if not selected_scales.is_empty():
			raw_scale = _as_float(selected_scales[mini(index, selected_scales.size() - 1)])
		result.append(clampf(raw_scale, 0.45, 1.5))
	return result


func _move_target() -> void:
	if target_panels.is_empty():
		return
	var panel_scales := _get_target_panel_scales()
	var max_scale := 0.45
	for panel_scale in panel_scales:
		max_scale = maxf(max_scale, panel_scale)
	target_panel_scale = max_scale
	var base_mesh := target_mesh.mesh as BoxMesh
	if base_mesh:
		target_panel_half_size = Vector2(base_mesh.size.x, base_mesh.size.y) * 0.5 * max_scale
	var target_settings := get_position_section("target_spawn")
	var x_margin := _as_float(target_settings.get("x_margin", 0.55))
	var y_min := _as_float(target_settings.get("y_min", 0.65))
	var y_max := _as_float(target_settings.get("y_max", 2.05))
	var min_spacing := _as_float(target_settings.get("minimum_panel_spacing", 0.9))
	var min_change := _as_float(target_settings.get("minimum_change_distance", 1.25))
	var target_z := _as_float(target_settings.get("z", GOAL_FRONT_Z))
	var panel_half_width := target_panel_half_size.x
	var panel_half_height := target_panel_half_size.y
	var min_x := GOAL_LEFT_X + panel_half_width + x_margin
	var max_x := GOAL_RIGHT_X - panel_half_width - x_margin
	var min_y := maxf(y_min, panel_half_height + 0.12)
	var max_y := minf(y_max, GOAL_HEIGHT_Y - panel_half_height - 0.15)
	var placed_positions: Array[Vector3] = []
	for index in range(target_panels.size()):
		var next_pos := Vector3.ZERO
		var found_spot := false
		for attempt in range(30):
			next_pos = Vector3(randf_range(min_x, max_x), randf_range(min_y, max_y), target_z)
			var separated := index != 0 or Vector2(next_pos.x, next_pos.y).distance_to(Vector2(last_target_pos.x, last_target_pos.y)) >= min_change
			for placed in placed_positions:
				if Vector2(next_pos.x, next_pos.y).distance_to(Vector2(placed.x, placed.y)) < min_spacing:
					separated = false
					break
			if separated:
				found_spot = true
				break
		if not found_spot and not placed_positions.is_empty():
			var slot := _as_float(index) / maxf(1.0, _as_float(target_panels.size() - 1))
			next_pos = Vector3(lerpf(min_x, max_x, slot), lerpf(min_y, max_y, 0.5), target_z)
		placed_positions.append(next_pos)
		var panel_data: Dictionary = target_panels[index]
		var panel_node := panel_data.get("mesh") as MeshInstance3D
		if is_instance_valid(panel_node):
			panel_node.scale = Vector3.ONE * panel_scales[index]
			panel_node.global_position = next_pos
			panel_node.visible = true
		panel_data["position"] = next_pos
		panel_data["broken"] = false
		target_panels[index] = panel_data
	target_pos = placed_positions[0]
	last_target_pos = target_pos
	shot_resolved = false
	shot_timer = 0.0


## 골 결정력은 매번 공의 시작 위치도 바꾼다. 선수 모델은 보이지 않지만
## Player25D의 KickInput25D가 슈팅 입력을 처리하므로 공 근처에 제어 노드를 둔다.
func _reset_round() -> void:
	print("[BALL_RESET][ENTER] script=%s training=%s round=%d ball_valid=%s player_valid=%s ball_path=%s player_path=%s" % [
		get_script().resource_path if get_script() else "<no script>",
		training_id,
		training_round,
		str(is_instance_valid(ball)),
		str(is_instance_valid(player)),
		str(ball.get_path()) if is_instance_valid(ball) else "<null>",
		str(player.get_path()) if is_instance_valid(player) else "<null>"
	])
	if not ball or not player:
		print("[BALL_RESET][ABORT] reset skipped because ball or player reference is missing")
		return
	var spawn_settings := get_position_section("ball_spawn")
	var position_sets := _get_position_sets()
	var selected_position_set: Dictionary = {}
	var spawn := Vector3(0.0, 0.0, 2.2)
	if not position_sets.is_empty():
		position_set_index = posmod(position_set_index, position_sets.size())
		var raw_position_set: Variant = position_sets[position_set_index]
		if raw_position_set is Dictionary:
			selected_position_set = raw_position_set
			active_position_set_id = int(selected_position_set.get("id", position_set_index + 1))
			spawn = _position_vector3(selected_position_set.get("ball_position", []), spawn)
	else:
		# 호환용: 위치 세트가 없으면 기존 범위 무작위 배치를 사용한다.
		var x_min := _as_float(spawn_settings.get("x_min", -2.25))
		var x_max := _as_float(spawn_settings.get("x_max", 2.25))
		var z_min := _as_float(spawn_settings.get("z_min", 1.7))
		var z_max := _as_float(spawn_settings.get("z_max", 3.6))
		var min_change := _as_float(spawn_settings.get("minimum_change_distance", 1.0))
		var previous_spawn := last_ball_spawn
		for attempt in range(20):
			spawn = Vector3(randf_range(x_min, x_max), 0.0, randf_range(z_min, z_max))
			if Vector2(spawn.x, spawn.z).distance_to(Vector2(previous_spawn.x, previous_spawn.z)) >= min_change:
				break

	var previous_spawn := last_ball_spawn
	last_ball_spawn = spawn

	# 공 위치 테이블 선택과 RigidBody3D 초기화 결과를 구분해서 추적한다.
	print("[BALL_RESET][REQUEST] training=%s round=%d set_index=%d set_id=%d table_count=%d selected_ball=%s requested_spawn=%s previous_spawn=%s ball_before=%s local_before=%s parent=%s" % [
		training_id,
		training_round,
		position_set_index,
		active_position_set_id,
		position_sets.size(),
		str(selected_position_set.get("ball_position", [])),
		str(spawn),
		str(previous_spawn),
		str(ball.global_position),
		str(ball.position),
		str(ball.get_parent().get_path()) if ball.get_parent() else "<no parent>"
	])

	# 이전 슈팅에서 남은 물리/판정 상태를 새 라운드 시작 전에 모두 초기화한다.
	_debug_finishing("NEXT_ROUND_RESET", "new_spawn=%s previous_spawn=%s score=%d" % [str(spawn), str(previous_spawn), score])
	ball.reset_ball(spawn, "ground")
	print("[BALL_RESET][IMMEDIATE] training=%s set_id=%d requested=%s actual_global=%s actual_local=%s freeze=%s sleeping=%s velocity=%s angular_velocity=%s" % [
		training_id,
		active_position_set_id,
		str(spawn),
		str(ball.global_position),
		str(ball.position),
		str(ball.freeze),
		str(ball.sleeping),
		str(ball.linear_velocity),
		str(ball.angular_velocity)
	])
	call_deferred("_debug_ball_reset_after_physics", spawn, active_position_set_id, position_set_index)
	_restore_world_camera_transform()
	# reset_ball()은 공을 freeze 상태로 유지한다. 여기서 다시 깨우면
	# 이전 슈팅의 RigidBody 물리 상태가 다음 프레임에 되살아나는 경우가 있어 깨우지 않는다.

	player.global_position = spawn + get_position_vector("ball_spawn", "player_offset", Vector3(0.65, 0.0, 1.15))
	player.velocity = Vector3.ZERO
	player.movement_enabled = false
	player.touch_move_vector = Vector2.ZERO
	# 라운드 재설정 때도 숨겨진 플레이어의 물리 처리가 다시 켜지지 않도록 보장한다.
	player.set_physics_process(false)

	# 공통 슈팅 판정 상태는 베이스에서 초기화하고, 표적 라운드 상태만 여기서 관리한다.
	target_hits_this_shot = 0
	reset_round_shot_state()
	round_transitioning = false
	status_message = "표적을 조준하고 슈팅하세요!"

	# 공통 초기화 단계에서 입력 잠금이 해제된 상태로 새 조준 방향을 설정한다.
	var aim_direction := Vector3(
		target_pos.x - ball.global_position.x,
		0.0,
		target_pos.z - ball.global_position.z
	).normalized()
	player.kick_handler.set_aim_direction(aim_direction)
	if not selected_position_set.is_empty():
		_apply_position_set_camera(selected_position_set)
		_debug_finishing("POSITION_SET_APPLIED", "set=%d ball=%s camera=%s rotation=%s" % [
			active_position_set_id,
			str(spawn),
			str(camera.global_position if camera else Vector3.ZERO),
			str(camera.global_rotation_degrees if camera else Vector3.ZERO)
		])
	else:
		# 중거리 훈련은 고정 카메라 세트 대신 새 공 위치를 기준으로 카메라를 재배치한다.
		# 공/선수의 global_transform 갱신이 끝난 다음 프레임에도 적용해
		# 팝업 확인 직후 이전 카메라 위치가 남는 문제를 방지한다.
		use_world_camera_transform = false
		camera_transform_locked = false
		camera_anchor = ball.global_position
		_update_setpiece_camera(1.0)
		call_deferred("_refresh_round_camera")


## RigidBody3D가 다음 물리 프레임에서 공을 이전 위치로 되돌리는지 확인한다.
func _debug_ball_reset_after_physics(expected_spawn: Vector3, expected_set_id: int, expected_index: int) -> void:
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(ball):
		return

	var expected := Vector3(expected_spawn.x, ball.ball_radius, expected_spawn.z)
	var actual := ball.global_position
	var difference := actual.distance_to(expected)
	print("[BALL_RESET][AFTER_PHYSICS] training=%s round=%d expected_set_id=%d expected_index=%d current_set_id=%d current_index=%d expected=%s actual_global=%s difference=%.4f freeze=%s sleeping=%s velocity=%s" % [
		training_id,
		training_round,
		expected_set_id,
		expected_index,
		active_position_set_id,
		position_set_index,
		str(expected),
		str(actual),
		difference,
		str(ball.freeze),
		str(ball.sleeping),
		str(ball.linear_velocity)
	])

	# RigidBody3D가 이전 슈팅의 물리 서버 transform으로 되돌아간 경우,
	# 첫 물리 프레임이 끝난 뒤 freeze 상태에서 새 위치를 다시 확정한다.
	if difference > 0.05:
		print("[BALL_RESET][REPAIR] stale physics transform detected; reapplying spawn=%s" % str(expected))
		ball.reset_ball(expected_spawn, "ground")
		ball.sleeping = true
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(ball):
			return
		actual = ball.global_position
		difference = actual.distance_to(expected)
		print("[BALL_RESET][REPAIR_RESULT] set_id=%d expected=%s actual=%s difference=%.4f freeze=%s sleeping=%s" % [
			expected_set_id,
			str(expected),
			str(actual),
			difference,
			str(ball.freeze),
			str(ball.sleeping)
		])



func _refresh_round_camera() -> void:
	if not is_inside_tree() or not is_running or round_phase == RoundPhase.FINISHED:
		return
	if not is_instance_valid(ball) or not is_instance_valid(camera):
		return

	use_world_camera_transform = false
	camera_transform_locked = false
	camera.current = true
	camera_anchor = ball.global_position
	_update_setpiece_camera(1.0)
	print("[TRAINING_CAMERA_RESET] training=%s round=%d ball=%s camera=%s anchor=%s align=%s world_camera=%s locked=%s" % [
		training_id,
		training_round,
		str(ball.global_position),
		str(camera.global_position),
		str(camera_anchor),
		str(camera_align_to_goal),
		str(use_world_camera_transform),
		str(camera_transform_locked)
	])


func _on_ball_kicked(
	shot_type: String,
	power_0_100: float,
	foot_style: String,
	height_mode: String,
	spin: float,
	up_vel: float
) -> void:
	super._on_ball_kicked(shot_type, power_0_100, foot_style, height_mode, spin, up_vel)
	begin_shot(3.5)
	debug_goal_depth_logged = false
	target_hits_this_shot = 0
	previous_ball_position = ball.global_position
	status_message = "표적을 조준하고 슈팅하세요!"


func _step_training(delta: float) -> void:
	if round_transitioning or shot_resolved:
		return
	if not ball:
		return
	if not ball.is_kicked_moving and ball.flight_time < 0.15:
		return

	# 타깃 충돌은 훈련 전용 규칙이며, 골라인/방향/타임아웃 판정은 베이스에서 공통 처리한다.
	if not debug_goal_depth_logged and ball.global_position.z <= GOAL_FRONT_Z + 0.75 and ball.global_position.z >= GOAL_BACK_Z - 0.75:
		debug_goal_depth_logged = true
		_debug_finishing("BALL_NEAR_GOAL", "ball_pos=%s velocity=%s front_z=%.3f back_z=%.3f inside_opening=%s area_entered=%s" % [str(ball.global_position), str(ball.linear_velocity), GOAL_FRONT_Z, GOAL_BACK_Z, str(_is_in_goal_25d(ball.global_position)), str(goal_area_entered_this_shot)])

	for index in range(target_panels.size()):
		var panel_data: Dictionary = target_panels[index]
		if bool(panel_data.get("broken", false)):
			continue
		var panel_node := panel_data.get("mesh") as MeshInstance3D
		var panel_position: Vector3 = panel_data.get("position", Vector3.ZERO)
		if is_instance_valid(panel_node) and _segment_hits_target(previous_ball_position, ball.global_position, panel_position, panel_node):
			_break_target(index)

	var progress := evaluate_shot_progress(delta, previous_ball_position, ball.global_position, 3.5)
	if not bool(progress.get("resolved", false)):
		return

	var result: String = String(progress.get("result", "pending"))
	if result == "goal":
		mark_shot_resolved()
		_lock_shot_input()
		goals_scored += 1
		_debug_finishing("GOAL_AWARDED", "goals_scored=%d target_pos=%s" % [goals_scored, str(target_pos)])
		var base_points := GOAL_BASE_POINTS
		var target_bonus := TARGET_HIT_POINTS * target_hits_this_shot
		var combined_points := base_points + target_bonus
		var combo_before := combo
		goal_base_points_total += base_points * combo_before
		target_bonus_points_total += target_bonus * combo_before
		add_points(combined_points, "골 성공 + 타깃 %d개 파괴" % target_hits_this_shot)
		status_message = "골 성공! +%d점 · 누적 %d점 (기본 %d + 타깃 %d)" % [combined_points * combo_before, score, base_points * combo_before, target_bonus * combo_before]
		# 팝업이 표시되기 전에 다음 라운드 예약을 먼저 확정한다.
		# 확인 버튼/자동 닫힘 어느 경로에서도 동일하게 새 공 배치가 실행된다.
		_queue_next_round()
		show_round_result("GOAL!", "%s\n+%d점 획득 · 누적 %d점" % [status_message, combined_points * combo_before, score], ROUND_TRANSITION_DELAY)
	elif result == "outside_goal":
		_resolve_miss("골문을 벗어났습니다.")
	elif result == "wrong_way":
		_resolve_miss("슈팅 방향이 빗나갔습니다.")
	elif result == "timeout":
		_debug_finishing("SHOT_TIMEOUT_OR_STOP", "moving=%s flight_time=%.3f shot_timer=%.3f ball_pos=%s velocity=%s" % [str(ball.is_kicked_moving), ball.flight_time, shot_timer, str(ball.global_position), str(ball.linear_velocity)])
		_resolve_miss("골문을 벗어났습니다.")



## 공의 이동 선분과 개별 타깃 패널 상자(공 반지름만큼 확장)의 교차 여부를 검사한다.
func _segment_hits_target(from_pos: Vector3, to_pos: Vector3, panel_position: Vector3, panel_node: MeshInstance3D) -> bool:
	if not is_instance_valid(panel_node) or not panel_node.visible:
		return false
	var box_mesh := panel_node.mesh as BoxMesh
	if box_mesh == null:
		return false
	var half := box_mesh.size * panel_node.scale * 0.5 + Vector3.ONE * ball.ball_radius
	var local_from := from_pos - panel_position
	var local_to := to_pos - panel_position
	var direction := local_to - local_from
	var t_min := 0.0
	var t_max := 1.0

	for axis in range(3):
		var origin_value: float = local_from[axis]
		var direction_value: float = direction[axis]
		var min_value: float = -half[axis]
		var max_value: float = half[axis]

		if absf(direction_value) < 0.000001:
			if origin_value < min_value or origin_value > max_value:
				return false
		else:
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


func _break_target(panel_index: int) -> void:
	if round_transitioning or panel_index < 0 or panel_index >= target_panels.size():
		return
	var panel_data: Dictionary = target_panels[panel_index]
	if bool(panel_data.get("broken", false)):
		return
	var panel_node := panel_data.get("mesh") as MeshInstance3D
	var panel_position: Vector3 = panel_data.get("position", Vector3.ZERO)
	panel_data["broken"] = true
	target_panels[panel_index] = panel_data
	if is_instance_valid(panel_node):
		panel_node.visible = false
	target_hits_this_shot += 1
	total_target_panels_broken += 1
	_spawn_target_fragments(panel_position)
	_play_target_shatter_sound(panel_position)
	# 타깃 파괴만으로 라운드를 끝내지 않는다. 공의 실제 골라인 통과까지 진행해
	# 골 성공 시 기본 점수와 타깃 보너스를 함께 확정한다.
	status_message = "타깃 패널 파괴 %d/%d · 골문 판정 진행 중" % [target_hits_this_shot, target_panels.size()]


func _spawn_target_fragments(origin: Vector3) -> void:
	var shard_material := StandardMaterial3D.new()
	shard_material.albedo_color = Color(1.0, 0.20, 0.16, 1.0)
	shard_material.roughness = 0.68

	for index in range(TARGET_FRAGMENT_COUNT):
		var shard_size := Vector3(
			randf_range(0.075, 0.16),
			randf_range(0.075, 0.16),
			randf_range(0.045, 0.075)
		)

		var fragment := RigidBody3D.new()
		fragment.name = "TargetShard"
		fragment.mass = 0.035
		fragment.gravity_scale = 1.35
		fragment.linear_damp = 0.12
		fragment.angular_damp = 0.18
		fragment.continuous_cd = true

		var shard_mesh := BoxMesh.new()
		shard_mesh.size = shard_size
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = shard_mesh
		mesh_instance.material_override = shard_material
		fragment.add_child(mesh_instance)

		var collision := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		box_shape.size = shard_size
		collision.shape = box_shape
		fragment.add_child(collision)

		add_child(fragment)
		fragment.global_position = origin + Vector3(
			randf_range(-0.12, 0.12),
			randf_range(-0.12, 0.12),
			randf_range(-0.06, 0.06)
		)
		fragment.rotation = Vector3(
			randf_range(-PI, PI),
			randf_range(-PI, PI),
			randf_range(-PI, PI)
		)
		fragment.apply_central_impulse(Vector3(
			randf_range(-2.8, 2.8),
			randf_range(1.3, 3.8),
			randf_range(-1.8, 1.8)
		))
		fragment.apply_torque_impulse(Vector3(
			randf_range(-0.9, 0.9),
			randf_range(-0.9, 0.9),
			randf_range(-0.9, 0.9)
		))
		_remove_fragment_later(fragment)


func _remove_fragment_later(fragment: RigidBody3D) -> void:
	await get_tree().create_timer(1.8).timeout
	if is_instance_valid(fragment):
		fragment.queue_free()


func _play_target_shatter_sound(origin: Vector3) -> void:
	var sound_player := AudioStreamPlayer3D.new()
	sound_player.name = "TargetShatterSound"
	sound_player.bus = "SFX"
	sound_player.stream = TARGET_SHATTER_SOUND
	sound_player.volume_db = -3.0
	sound_player.max_distance = 35.0
	add_child(sound_player)
	sound_player.global_position = origin
	sound_player.finished.connect(sound_player.queue_free)
	sound_player.play()


func _on_miss_area_detected(area_name: String) -> void:
	var message := "골대 왼쪽 바깥으로 벗어났습니다."
	if area_name == "MissAreaRight":
		message = "골대 오른쪽 바깥으로 벗어났습니다."
	elif area_name == "MissAreaTop":
		message = "공이 크로스바 위로 벗어났습니다."
	_resolve_miss(message)

func _resolve_miss(message: String) -> void:
	if shot_resolved or round_transitioning:
		return
	mark_shot_resolved()
	shots_missed += 1
	_debug_finishing("MISS_RESOLVED", "reason=%s missed=%d ball_pos=%s velocity=%s" % [message, shots_missed, str(ball.global_position), str(ball.linear_velocity)])
	reset_combo("표적 빗나감")
	status_message = message
	if target_hits_this_shot > 0:
		status_message += " · 타깃 보너스는 골 성공 시에만 지급됩니다."
	# 실패 판정은 결과 메시지와 입력 잠금만 처리한다.
	# 공의 속도/회전/물리 상태는 유지해 실패 후에도 기존 궤적으로 계속 이동하게 한다.
	_lock_shot_input()
	# 팝업 신호가 전달되기 전에 다음 라운드 예약을 먼저 확정한다.
	_queue_next_round()
	show_round_result("골 실패", status_message, ROUND_TRANSITION_DELAY)


## 골/실패/표적 명중 결과가 확정된 뒤 다음 라운드가 시작될 때까지 입력을 차단한다.
func _lock_shot_input() -> void:
	# 결과 안내 중에도 카메라는 공의 움직임을 계속 따라간다.
	camera_follow_paused = false
	if player and player.kick_handler:
		player.kick_handler.set_input_blocked(true)


func _queue_next_round() -> void:
	if round_transitioning:
		return
	# 다음 라운드는 결과 팝업이 닫힌 뒤 _on_training_event_continue()에서 진행한다.
	round_transitioning = true


func _advance_to_next_round() -> void:
	if not is_inside_tree() or not is_running or round_phase == RoundPhase.FINISHED:
		round_transitioning = false
		return
	var position_sets := _get_position_sets()
	if not position_sets.is_empty():
		position_set_index = posmod(position_set_index + 1, position_sets.size())
	advance_training_round()
	_move_target()
	_reset_round()
	round_transitioning = false


func _on_training_event_continue() -> void:
	# 공용 팝업 닫기 로직이 골키퍼 물리를 다시 켜므로 골 결정력에서는 다시 비활성화한다.
	if goalkeeper:
		goalkeeper.set_physics_process(false)
	if round_transitioning:
		_advance_to_next_round()


func _append_training_result_details(result_data: Dictionary) -> void:
	result_data["target_panels_broken"] = total_target_panels_broken
	result_data["target_hits"] = total_target_panels_broken
	result_data["goal_base_points"] = goal_base_points_total
	result_data["target_bonus_points"] = target_bonus_points_total
	result_data["bonus_points"] = target_bonus_points_total


func _finish_training() -> void:
	round_transitioning = false
	status_message = "골 결정력 훈련 종료 · 득점 %d회 · 타깃 파괴 %d개 · 실패 %d회" % [goals_scored, total_target_panels_broken, shots_missed]
	super._finish_training()
