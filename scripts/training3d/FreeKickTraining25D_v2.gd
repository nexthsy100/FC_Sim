extends "res://scripts/training3d/FreeKickTraining25D.gd"

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback


## 프리킥 v2는 전용 위치 테이블을 사용한다.
## 물리/골 판정/수비벽 생성은 공통 프리킥 구현을 재사용한다.
const V2_POSITION_TABLE_PATH := "res://data/free_kick_positions_v2.json"

var active_spot_data: Dictionary = {}


func _setup_custom_training() -> void:
	super._setup_custom_training()
	# 공용 월드에서는 골키퍼가 기본적으로 숨겨져 있으므로,
	# 프리킥 v2에서는 골문 앞에 골키퍼를 표시한다.
	if is_instance_valid(goalkeeper):
		goalkeeper.visible = true
	else:
		push_warning("프리킥 v2: Goalkeeper25D 노드를 찾을 수 없어 골키퍼를 표시하지 못했습니다.")


func _load_set_piece_spots() -> void:
	set_piece_spots.clear()
	active_spot_data.clear()

	if not FileAccess.file_exists(V2_POSITION_TABLE_PATH):
		push_error("프리킥 v2 위치 테이블을 찾을 수 없습니다: " + V2_POSITION_TABLE_PATH)
		return

	var file := FileAccess.open(V2_POSITION_TABLE_PATH, FileAccess.READ)
	if file == null:
		push_error("프리킥 v2 위치 테이블을 열 수 없습니다: " + V2_POSITION_TABLE_PATH)
		return

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("프리킥 v2 위치 테이블의 최상위 형식이 Dictionary가 아닙니다.")
		return

	var table: Dictionary = parsed
	var spots: Variant = table.get("spots", [])
	if not (spots is Array):
		push_error("프리킥 v2 위치 테이블에 spots 배열이 없습니다.")
		return

	for index in range(spots.size()):
		var item: Variant = spots[index]
		if not (item is Dictionary):
			push_warning("프리킥 v2 위치 데이터 %d번은 Dictionary가 아니므로 건너뜁니다." % index)
			continue
		var spot: Dictionary = item
		if not spot.has("distance") or not spot.has("angle") or not spot.has("wall"):
			push_warning("프리킥 v2 위치 데이터 %d번에 필수 값(distance/angle/wall)이 없습니다.")
			continue
		set_piece_spots.append(spot.duplicate(true))

	if set_piece_spots.is_empty():
		push_error("프리킥 v2 위치 테이블에 사용할 수 있는 위치가 없습니다.")


func select_spot(index: int) -> void:
	super.select_spot(index)
	if set_piece_spots.is_empty():
		active_spot_data.clear()
		return
	active_spot_data = set_piece_spots[spot_index].duplicate(true)


func _apply_setup() -> void:
	super._apply_setup()
	_apply_v2_camera()
	if not active_spot_data.is_empty():
		var spot_id := String(active_spot_data.get("id", "FK_%03d" % (spot_index + 1)))
		var spot_name := String(active_spot_data.get("name", "프리킥 위치"))
		var difficulty := int(active_spot_data.get("difficulty", 1))
		status_message = "%s · 난이도 %d · 거리 %.1fm · 각도 %+.0f° · 수비벽 %d명" % [
			spot_name,
			difficulty,
			kick_distance_m,
			kick_angle_deg,
			wall_player_count
		]
		print("[FREE_KICK_V2] spot=%s index=%d/%d ball=%s camera=%s wall_z=%.2f wall_center_x=%.2f" % [
			spot_id,
			spot_index + 1,
			set_piece_spots.size(),
			str(_calculate_ball_position()),
			str(camera.global_position) if is_instance_valid(camera) else "no_camera",
			wall_z,
			wall_center_x
		])


func _reset_round() -> void:
	super._reset_round()
	# 공통 리셋은 씬 기본 카메라로 되돌리므로, 라운드마다 v2 테이블 구도를 다시 적용한다.
	_apply_v2_camera()


func _apply_v2_camera() -> void:
	if not is_instance_valid(camera) or active_spot_data.is_empty():
		return

	var camera_position_data: Variant = active_spot_data.get("camera_position", null)
	var camera_rotation_data: Variant = active_spot_data.get("camera_rotation_degrees", null)
	if not _is_valid_camera_vector(camera_position_data) or not _is_valid_camera_vector(camera_rotation_data):
		push_warning("프리킥 v2 카메라 위치/회전 값이 누락되었거나 올바르지 않습니다: %s" % String(active_spot_data.get("id", "unknown")))
		return

	camera.global_position = Vector3(
		_as_float(camera_position_data[0]),
		_as_float(camera_position_data[1]),
		_as_float(camera_position_data[2])
	)
	camera.global_rotation_degrees = Vector3(
		_as_float(camera_rotation_data[0]),
		_as_float(camera_rotation_data[1]),
		_as_float(camera_rotation_data[2])
	)

	# 프리킥 v2는 공을 차기 전부터 다음 위치로 이동할 때까지
	# 위치 테이블의 카메라 구도를 유지한다. 슈팅 중 공을 따라 움직이지 않는다.
	camera_transform_locked = true


func _is_valid_camera_vector(value: Variant) -> bool:
	if not (value is Array) or value.size() < 3:
		return false
	for component in value:
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT:
			return false
		if not is_finite(_as_float(component)):
			return false
	return true
