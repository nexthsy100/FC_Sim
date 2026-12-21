class_name KickInput25D
extends Node

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback


signal charging_updated(power_0_100: float, foot_mode: String, spin_sign: float, height_mode: String, shot_preview: String)
signal foot_mode_changed(foot_mode: String, spin_sign: float)
signal height_mode_changed(height_mode: String, custom_height_m: float)
signal contact_x_changed(x_norm: float)
signal contact_y_changed(y_norm: float)
signal aim_locked_changed(locked: bool, aim_dir_xz: Vector3)
signal kick_triggered(aim_dir_xz: Vector3, power_0_100: float, foot_mode: String, spin_sign: float, height_mode: String, custom_height_m: float, contact_y_norm: float)

@export var min_power: float = 0.0
@export var max_power: float = 100.0
@export var charge_rate_per_sec: float = 85.0
@export var quick_kick_power: float = 0.0

var is_charging: bool = false
var current_power: float = 0.0
var foot_mode: String = "inside"
var spin_sign: float = 0.65
var contact_y_norm: float = -0.20

var ball_height_mode: String = "ground"
var custom_height_m: float = -1.0
var last_kick_press_time: float = -10.0

var aim_locked: bool = true
var locked_aim_dir_xz: Vector3 = Vector3(-0.18, 0.0, -1.0).normalized()
var kicker_attributes: Dictionary = {"long_shooting": 60, "shooting": 60, "curve": 60, "free_kick_accuracy": 60, "shot_power": 60}
var accuracy_error_sign: float = 1.0
var input_blocked: bool = false

func set_input_blocked(blocked: bool) -> void:
	input_blocked = blocked
	if blocked:
		is_charging = false
		current_power = 0.0
		charging_updated.emit(0.0, foot_mode, spin_sign, ball_height_mode, _preview_shot_type())

func set_kicker_attributes(attributes: Dictionary) -> void:
	kicker_attributes = attributes.duplicate(true)

func _ready() -> void:
	_ensure_actions()

func _ensure_actions() -> void:
	_add_key_action("move_up", KEY_W)
	_add_key_action("move_down", KEY_S)
	_add_key_action("move_left", KEY_A)
	_add_key_action("move_right", KEY_D)
	_add_key_action("kick", KEY_SPACE)
	_add_key_action("kick", KEY_J)
	_add_key_action("kick", KEY_ENTER)
	_add_key_action("foot_inside", KEY_1)
	_add_key_action("foot_outside", KEY_2)
	_add_key_action("foot_lob", KEY_3)
	_add_key_action("foot_low_driven", KEY_4)
	_add_key_action("foot_instep", KEY_5)
	_add_key_action("foot_dipping", KEY_6)
	_add_key_action("foot_backspin_float", KEY_7)
	_add_key_action("foot_toe_poke", KEY_8)
	_add_key_action("sprint", KEY_SHIFT)

func _add_key_action(action_name: String, keycode: Key) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	InputMap.action_add_event(action_name, ev)

## 공 단면의 접촉 위치(x: 좌우 -1..1, y: 상하 -1..1)로 발 종류를 정한다.
## 좌우가 크면 인사이드/아웃사이드, 위쪽은 로빙, 아래쪽은 깔아차기, 가운데는 인스텝.
static func mode_for_contact(x: float, y: float) -> String:
	var ax := absf(clampf(x, -1.0, 1.0))
	var ay := absf(clampf(y, -1.0, 1.0))
	# 대각선 접촉은 어느 축으로 더 치우쳤는지 비교해 구질을 결정한다.
	# 위/아래 접촉이 충분히 크고 좌우 편차보다 우세하면 로빙/드라이브로 본다.
	if ay >= 0.55 and ay >= ax * 0.85:
		return "lob" if y < 0.0 else "low_driven"
	# 중앙 세로 구역: 위쪽은 백스핀 플로팅, 아래쪽은 딥핑.
	if ax < 0.28 and y <= -0.28:
		return "backspin_float"
	if ax < 0.28 and y >= 0.28:
		return "dipping"
	# 중앙 오른쪽 안쪽의 작은 구역은 토 킥으로 사용한다.
	if x >= 0.20 and x < 0.35 and absf(y) < 0.28:
		return "toe_poke"
	if ax >= 0.35:
		return "inside" if x > 0.0 else "outside"
	return "instep"

static func mode_label_ko(mode_name: String, power_0_100: float = 0.0, x_norm: float = 0.0, y_norm: float = 0.0) -> String:
	if mode_name == "instep" and power_0_100 >= 85.0 and absf(x_norm) < 0.14 and absf(y_norm) < 0.20:
		return "무회전(너클) 슛"
	match mode_name:
		"inside": return "인사이드 감아차기"
		"outside": return "아웃사이드 감아차기"
		"lob": return "로빙"
		"low_driven": return "깔아차기"
		"dipping": return "뚝 떨어지는 슛"
		"backspin_float": return "백스핀 플로팅 슛"
		"toe_poke": return "토 킥"
		_: return "인스텝 파워 슛"

func set_foot_mode(new_mode: String, custom_spin: float = 999.0) -> void:
	if input_blocked:
		return
	foot_mode = new_mode
	if custom_spin <= 1.0 and custom_spin >= -1.0:
		spin_sign = custom_spin
	else:
		match foot_mode:
			"inside": spin_sign = 0.65
			"outside": spin_sign = -0.65
			_: spin_sign = 0.0
	foot_mode_changed.emit(foot_mode, spin_sign)
	contact_x_changed.emit(spin_sign)

func set_contact_x(x_val: float) -> void:
	if input_blocked:
		return
	# 좌우 임팩트 위치/사이드 스핀만 조정한다. 발 종류는 별도 선택으로 유지.
	spin_sign = clampf(x_val, -1.0, 1.0)
	contact_x_changed.emit(spin_sign)

func set_contact_y(y_val: float) -> void:
	if input_blocked:
		return
	# 상하 임팩트 위치만 조정한다. 로빙/깔아차기는 발 종류 버튼으로 선택한다.
	contact_y_norm = clampf(y_val, -1.0, 1.0)
	contact_y_changed.emit(contact_y_norm)

func set_ball_height_mode(new_mode: String, meters: float = -1.0) -> void:
	if input_blocked:
		return
	ball_height_mode = new_mode
	custom_height_m = meters
	height_mode_changed.emit(ball_height_mode, custom_height_m)

func set_aim_direction(direction: Vector3) -> void:
	if input_blocked:
		return
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return
	aim_locked = true
	locked_aim_dir_xz = flat.normalized()
	aim_locked_changed.emit(aim_locked, locked_aim_dir_xz)

func adjust_aim(radians: float) -> void:
	if input_blocked:
		return
	aim_locked = true
	locked_aim_dir_xz = locked_aim_dir_xz.rotated(Vector3.UP, radians).normalized()
	aim_locked_changed.emit(aim_locked, locked_aim_dir_xz)

func toggle_aim_lock() -> void:
	if input_blocked:
		return
	aim_locked = not aim_locked
	if aim_locked:
		locked_aim_dir_xz = _raycast_aim_dir()
	aim_locked_changed.emit(aim_locked, locked_aim_dir_xz)

## 공에서 골대 중앙까지의 거리를 킥 계산용 속성(distance_m)에 넣는다.
## 거리에 따라 속도/상승 속도를 함께 키우므로, 어느 거리에서든 "이상적인 세기 구간"이 같은 위치에 온다.
## 미리보기/HUD/실제 킥이 모두 kicker_attributes 를 쓰므로 같은 값을 공유한다.
func _update_goal_distance() -> void:
	var owner_3d := get_parent() as Node3D
	if owner_3d == null:
		return
	var owner_ball := owner_3d.get("ball") as SoccerBall25D
	if owner_ball == null:
		return
	var ball_pos := owner_ball.global_position
	kicker_attributes["distance_m"] = Vector2(ball_pos.x, ball_pos.z - BaseTraining25D.GOAL_FRONT_Z).length()

func _emit_kick(dir: Vector3, power: float) -> void:
	if input_blocked:
		return
	_update_goal_distance()
	var owner_3d := get_parent() as Node3D
	if owner_3d:
		var owner_ball := owner_3d.get("ball") as SoccerBall25D
		if owner_ball:
			var owner_kick_range := _as_float(owner_3d.get("kick_range"))
			if owner_ball.is_kicked_moving or owner_3d.global_position.distance_to(owner_ball.global_position) > owner_kick_range:
				return
	kicker_attributes["accuracy_error_sign"] = accuracy_error_sign
	kick_triggered.emit(dir, power, foot_mode, spin_sign, ball_height_mode, custom_height_m, contact_y_norm)
	accuracy_error_sign *= -1.0
	kicker_attributes["accuracy_error_sign"] = accuracy_error_sign

func fire_quick_kick(power_override: float = -1.0) -> void:
	if input_blocked:
		return
	var p := quick_kick_power if power_override < 0.0 else clampf(power_override, min_power, max_power)
	var dir := compute_aim_direction_xz()
	is_charging = false
	current_power = 0.0
	_emit_kick(dir, p)
	charging_updated.emit(0.0, foot_mode, spin_sign, ball_height_mode, _preview_shot_type())

func get_height_label() -> String:
	var h := BallSim25D.get_kick_launch_height(ball_height_mode, custom_height_m)
	return "시작높이 %.2fm · 임팩트 Y%+.2f" % [clampf(h, 0.0, 1.45), contact_y_norm]

func _unhandled_key_input(event: InputEvent) -> void:
	if input_blocked:
		return
	var kev := event as InputEventKey
	if kev == null or not kev.pressed or kev.echo:
		return
	match kev.keycode:
		KEY_TAB, KEY_G:
			toggle_aim_lock()

func _process(delta: float) -> void:
	_update_goal_distance()
	if input_blocked:
		return
	_handle_hotkeys(delta)

	if not aim_locked:
		locked_aim_dir_xz = _raycast_aim_dir()

	var now_sec: float = _as_float(Time.get_ticks_msec()) / 1000.0
	if Input.is_action_just_pressed("kick"):
		if is_charging and (now_sec - last_kick_press_time) <= 0.35:
			set_foot_mode("low_driven", spin_sign)
		else:
			is_charging = true
			current_power = min_power
			last_kick_press_time = now_sec
			charging_updated.emit(current_power, foot_mode, spin_sign, ball_height_mode, _preview_shot_type())

	if is_charging:
		current_power = clampf(current_power + charge_rate_per_sec * delta, min_power, max_power)
		charging_updated.emit(current_power, foot_mode, spin_sign, ball_height_mode, _preview_shot_type())

		if Input.is_action_just_released("kick"):
			var dir := compute_aim_direction_xz()
			# 짧게 눌렀더라도 quick_kick_power로 보정하지 않는다.
			# 버튼을 누른 실제 시간만큼 충전된 current_power를 그대로 발사 세기로 사용한다.
			var fired_power: float = clampf(current_power, min_power, max_power)
			var fired_mode: String = foot_mode
			var fired_spin: float = spin_sign
			var fired_h_mode: String = ball_height_mode
			var fired_h_m: float = custom_height_m
			var fired_y_norm: float = contact_y_norm
			is_charging = false
			foot_mode = fired_mode
			spin_sign = fired_spin
			ball_height_mode = fired_h_mode
			custom_height_m = fired_h_m
			contact_y_norm = fired_y_norm
			_emit_kick(dir, fired_power)
			current_power = 0.0
			charging_updated.emit(0.0, foot_mode, spin_sign, ball_height_mode, _preview_shot_type())

func _handle_hotkeys(delta: float) -> void:
	var aim_turn: float = 0.0
	if Input.is_key_pressed(KEY_LEFT):
		aim_turn += 1.05 * delta
	if Input.is_key_pressed(KEY_RIGHT):
		aim_turn -= 1.05 * delta
	if absf(aim_turn) > 0.0001:
		aim_locked = true
		locked_aim_dir_xz = locked_aim_dir_xz.rotated(Vector3.UP, aim_turn).normalized()
		aim_locked_changed.emit(aim_locked, locked_aim_dir_xz)

	var y_step: float = 0.0
	if Input.is_key_pressed(KEY_UP):
		y_step -= 1.3 * delta
	if Input.is_key_pressed(KEY_DOWN):
		y_step += 1.3 * delta
	if absf(y_step) > 0.0001:
		set_contact_y(contact_y_norm + y_step)

	var x_step: float = 0.0
	if Input.is_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_BRACKETLEFT):
		x_step -= 1.4 * delta
	if Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_BRACKETRIGHT):
		x_step += 1.4 * delta
	if absf(x_step) > 0.0001:
		set_contact_x(spin_sign + x_step)

	if Input.is_action_just_pressed("foot_inside"):
		set_foot_mode("inside", 0.65)
	elif Input.is_action_just_pressed("foot_outside"):
		set_foot_mode("outside", -0.65)
	elif Input.is_action_just_pressed("foot_lob"):
		set_foot_mode("lob", 0.0)
	elif Input.is_action_just_pressed("foot_low_driven"):
		set_foot_mode("low_driven", 0.0)
	elif Input.is_action_just_pressed("foot_instep"):
		set_foot_mode("instep", 0.0)
	elif Input.is_action_just_pressed("foot_dipping"):
		set_foot_mode("dipping", 0.0)
	elif Input.is_action_just_pressed("foot_backspin_float"):
		set_foot_mode("backspin_float", 0.0)
	elif Input.is_action_just_pressed("foot_toe_poke"):
		set_foot_mode("toe_poke", 0.0)

func _preview_shot_type() -> String:
	var y_eff := BallSim25D.compute_y_contact_effect(contact_y_norm, current_power)
	var band_str: String = y_eff["height_band_label"]
	match foot_mode:
		"inside": return "인사이드 감아차기 | %s" % band_str
		"outside": return "아웃사이드 감아차기 | %s" % band_str
		"lob": return "로빙 킥 | %s" % band_str
		"low_driven": return "깔아차기 | %s" % band_str
		"dipping": return "뚝 떨어지는 슛 | %s" % band_str
		"backspin_float": return "백스핀 플로팅 슛 | %s" % band_str
		"toe_poke": return "토 킥 | %s" % band_str
		_:
			if current_power >= 85.0 and absf(spin_sign) < 0.14 and absf(contact_y_norm) < 0.20:
				return "무회전(너클) 슛 | %s" % band_str
			return "인스텝 파워 슛 | %s" % band_str

func compute_aim_direction_xz() -> Vector3:
	if aim_locked:
		return locked_aim_dir_xz
	return _raycast_aim_dir()

func _raycast_aim_dir() -> Vector3:
	var parent_3d := get_parent() as Node3D
	var vp := get_viewport()
	if parent_3d and vp:
		var cam := vp.get_camera_3d()
		if cam:
			var mouse_pos := vp.get_mouse_position()
			var ray_origin := cam.project_ray_origin(mouse_pos)
			var ray_dir := cam.project_ray_normal(mouse_pos)
			if absf(ray_dir.y) > 0.001:
				var t := (parent_3d.global_position.y - ray_origin.y) / ray_dir.y
				if t > 0.0:
					var hit_pt := ray_origin + ray_dir * t
					var delta_xz := Vector3(hit_pt.x - parent_3d.global_position.x, 0.0, hit_pt.z - parent_3d.global_position.z)
					if delta_xz.length() > 0.25:
						return delta_xz.normalized()
	return locked_aim_dir_xz
