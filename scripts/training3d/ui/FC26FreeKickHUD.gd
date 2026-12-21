class_name FC26FreeKickHUD
extends Control

signal contact_point_changed(spin_x_norm: float, height_y_norm: float, mode_name: String, label_text: String)

var ball: SoccerBall25D
var input_handler: KickInput25D
var camera: Camera3D
var goalkeeper: Goalkeeper25D
var wall_z: float = 99999.0
var wall_half_width: float = 0.0
var wall_height: float = 0.0
var wall_center_x: float = 0.0

var contact_x: float = 0.65
var contact_y: float = -0.20
var is_dragging_contact: bool = false
## true 이면 공 옆 접촉 위젯과 문구를 그리지 않고 궤적 예측 마커만 그린다(터치 패드 화면용).
var compact_mode: bool = false
## true이면 공이 비행하는 동안 공 위치를 따라가는 HUD를 숨긴다.
var hide_while_ball_moving: bool = false
## 공 주변 접촉점 프레임/마커 표시 여부. false이면 접촉점 오버레이를 그리지 않는다.
@export var show_ball_contact_marker: bool = true

var current_style_badge: String = "INSIDE FOOT CURLED"
var current_coord_text: String = "X: +0.65  Y: -0.20"
var current_height_band: String = "약간 띄움 / 커브 (Y -0.20)"

const BOX_HALF_SIZE: float = 150.0
## 줌인 시 공에 붙은 접촉 UI가 공보다 작아지는 현상을 보정한다.
const UI_SCALE_MIN: float = 1.0
const UI_SCALE_MAX: float = 2.0
var reference_camera_depth: float = 0.0
var reference_camera_fov: float = 0.0
var current_ui_scale: float = 1.0

func _camera_depth_to_ball() -> float:
	if not ball or not camera:
		return 0.0
	var to_ball: Vector3 = ball.global_position - camera.global_position
	return (-camera.global_basis.z).dot(to_ball)

func _get_box_half_size() -> float:
	return BOX_HALF_SIZE * current_ui_scale

func _update_camera_ui_scale() -> void:
	if not ball or not camera:
		current_ui_scale = 1.0
		return
	var depth := _camera_depth_to_ball()
	if depth <= 0.01 or reference_camera_depth <= 0.01:
		current_ui_scale = 1.0
		return
	# 카메라 FOV와 공까지의 깊이를 함께 반영해 화면상 공 크기 변화에 맞춘다.
	var current_fov := maxf(camera.fov, 1.0)
	var reference_fov := maxf(reference_camera_fov, 1.0)
	var depth_scale := reference_camera_depth / depth
	var fov_scale := tan(deg_to_rad(reference_fov) * 0.5) / tan(deg_to_rad(current_fov) * 0.5)
	current_ui_scale = clampf(depth_scale * fov_scale, UI_SCALE_MIN, UI_SCALE_MAX)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS

func bind(
	target_ball: SoccerBall25D,
	handler: KickInput25D,
	cam: Camera3D,
	target_keeper: Goalkeeper25D = null,
	preview_wall_z: float = 99999.0,
	preview_wall_half_width: float = 0.0,
	preview_wall_height: float = 0.0,
	preview_wall_center_x: float = 0.0
) -> void:
	ball = target_ball
	input_handler = handler
	camera = cam
	goalkeeper = target_keeper
	wall_z = preview_wall_z
	wall_half_width = preview_wall_half_width
	wall_height = preview_wall_height
	wall_center_x = preview_wall_center_x
	# bind 시점의 카메라 구도를 기준 크기로 저장한다. 이후 줌인에만 UI를 확대한다.
	reference_camera_depth = _camera_depth_to_ball()
	reference_camera_fov = camera.fov if camera else 0.0
	current_ui_scale = 1.0
	if input_handler:
		contact_x = input_handler.spin_sign
		contact_y = input_handler.contact_y_norm
		_sync_from_input_mode(input_handler.foot_mode, input_handler.spin_sign)
		if not input_handler.foot_mode_changed.is_connected(_on_foot_mode_changed):
			input_handler.foot_mode_changed.connect(_on_foot_mode_changed)
		if not input_handler.contact_x_changed.is_connected(_on_contact_x_changed):
			input_handler.contact_x_changed.connect(_on_contact_x_changed)
		if not input_handler.contact_y_changed.is_connected(_on_contact_y_changed):
			input_handler.contact_y_changed.connect(_on_contact_y_changed)

func set_wall_preview(preview_wall_z: float, preview_wall_half_width: float, preview_wall_height: float, preview_wall_center_x: float = 0.0) -> void:
	wall_z = preview_wall_z
	wall_half_width = preview_wall_half_width
	wall_height = preview_wall_height
	wall_center_x = preview_wall_center_x
	queue_redraw()

func _on_contact_x_changed(x_val: float) -> void:
	contact_x = x_val
	_refresh_labels()

func _on_contact_y_changed(y_val: float) -> void:
	contact_y = y_val
	_refresh_labels()

func _on_foot_mode_changed(mode_name: String, spin_sign: float) -> void:
	_sync_from_input_mode(mode_name, spin_sign)

func _sync_from_input_mode(mode_name: String, spin_sign: float) -> void:
	match mode_name:
		"inside":
			contact_x = spin_sign if absf(spin_sign) > 0.1 else 0.65
			current_style_badge = "INSIDE FOOT CURLED"
		"outside":
			contact_x = spin_sign if absf(spin_sign) > 0.1 else -0.65
			current_style_badge = "OUTSIDE FOOT TRIVELA"
		"lob":
			contact_x = spin_sign * 0.25
			contact_y = -0.80
			current_style_badge = "CHIPPED / LOB KICK"
		"low_driven":
			contact_x = spin_sign * 0.35
			contact_y = 0.75
			current_style_badge = "LOW DRIVEN SHOT"
		"dipping":
			contact_x = 0.0
			contact_y = 0.42
			current_style_badge = "DIPPING SHOT"
		"backspin_float":
			contact_x = 0.0
			contact_y = -0.42
			current_style_badge = "BACKSPIN FLOAT"
		"toe_poke":
			contact_x = 0.26
			contact_y = 0.0
			current_style_badge = "TOE POKE"
		_:
			contact_x = spin_sign * 0.20
			contact_y = 0.0
			current_style_badge = "KNUCKLE / POWER"
	if input_handler:
		input_handler.contact_y_norm = contact_y
	_refresh_labels()

func _refresh_labels() -> void:
	current_coord_text = "X: %+.2f  Y: %+.2f" % [contact_x, contact_y]
	var y_eff := BallSim25D.compute_y_contact_effect(contact_y, 65.0)
	current_height_band = String(y_eff["height_band_label"])

func _get_ball_screen_center() -> Vector2:
	if ball and camera and not camera.is_position_behind(ball.global_position):
		return camera.unproject_position(ball.global_position)
	return Vector2(size.x * 0.42, size.y * 0.76)

func _gui_input(event: InputEvent) -> void:
	var center := _get_ball_screen_center()
	var box_half_size := _get_box_half_size()
	var box_rect := Rect2(center - Vector2(box_half_size, box_half_size), Vector2(box_half_size * 2.0, box_half_size * 2.0))

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and box_rect.grow(14.0 * current_ui_scale).has_point(mb.position):
				is_dragging_contact = true
				_update_contact_from_mouse(mb.position, center)
				accept_event()
			elif not mb.pressed and is_dragging_contact:
				is_dragging_contact = false
				accept_event()
	elif event is InputEventMouseMotion and is_dragging_contact:
		_update_contact_from_mouse((event as InputEventMouseMotion).position, center)
		accept_event()
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and box_rect.grow(14.0 * current_ui_scale).has_point(touch.position):
			is_dragging_contact = true
			_update_contact_from_mouse(touch.position, center)
			accept_event()
		elif not touch.pressed and is_dragging_contact:
			is_dragging_contact = false
			accept_event()
	elif event is InputEventScreenDrag and is_dragging_contact:
		_update_contact_from_mouse((event as InputEventScreenDrag).position, center)
		accept_event()

func _update_contact_from_mouse(mouse_pos: Vector2, center: Vector2) -> void:
	var box_half_size := _get_box_half_size()
	set_contact_point((mouse_pos.x - center.x) / box_half_size, (mouse_pos.y - center.y) / box_half_size)

## 접촉 위치를 정하고 발 종류/스핀/높이를 입력 처리기에 반영한다. (터치 패드와 위젯 드래그가 함께 쓴다)
func set_contact_point(x: float, y: float) -> void:
	contact_x = clampf(x, -1.0, 1.0)
	contact_y = clampf(y, -1.0, 1.0)
	var mapped_mode: String = KickInput25D.mode_for_contact(contact_x, contact_y)
	match mapped_mode:
		"inside": current_style_badge = "INSIDE FOOT CURLED"
		"outside": current_style_badge = "OUTSIDE FOOT TRIVELA"
		"lob": current_style_badge = "LOFTED / CHIP SHOT"
		"low_driven": current_style_badge = "LOW DRIVEN SHOT"
		"dipping": current_style_badge = "DIPPING SHOT"
		"backspin_float": current_style_badge = "BACKSPIN FLOAT"
		"toe_poke": current_style_badge = "TOE POKE"
		_: current_style_badge = "INSTEP / POWER SHOT"
	if input_handler:
		input_handler.foot_mode = mapped_mode
		input_handler.spin_sign = contact_x
		input_handler.contact_y_norm = contact_y
	_refresh_labels()
	contact_point_changed.emit(contact_x, contact_y, mapped_mode, current_style_badge)

func _process(_delta: float) -> void:
	if hide_while_ball_moving and is_instance_valid(ball):
		visible = not ball.is_kicked_moving
	else:
		visible = true
	_update_camera_ui_scale()
	if input_handler:
		var changed := false
		if absf(contact_x - input_handler.spin_sign) > 0.0001:
			contact_x = input_handler.spin_sign
			changed = true
		if absf(contact_y - input_handler.contact_y_norm) > 0.0001:
			contact_y = input_handler.contact_y_norm
			changed = true
		if changed:
			_refresh_labels()
	queue_redraw()

func _draw() -> void:
	if not ball or not camera:
		return

	var center := _get_ball_screen_center()
	var ui_scale := current_ui_scale
	var b := _get_box_half_size()
	var arm: float = 16.0 * ui_scale
	var frame_col := Color(0.92, 0.96, 0.98, 0.88)
	var accent_col := Color(0.96, 0.92, 0.25, 0.95)
	var cyan_col := Color(0.22, 0.92, 1.0, 0.92)
	if not compact_mode and show_ball_contact_marker:

		draw_line(center + Vector2(-b, -b), center + Vector2(-b + arm, -b), frame_col, 2.5 * ui_scale)
		draw_line(center + Vector2(-b, -b), center + Vector2(-b, -b + arm), frame_col, 2.5 * ui_scale)
		draw_line(center + Vector2(b, -b), center + Vector2(b - arm, -b), frame_col, 2.5 * ui_scale)
		draw_line(center + Vector2(b, -b), center + Vector2(b, -b + arm), frame_col, 2.5 * ui_scale)
		draw_line(center + Vector2(-b, b), center + Vector2(-b + arm, b), frame_col, 2.5 * ui_scale)
		draw_line(center + Vector2(-b, b), center + Vector2(-b, b - arm), frame_col, 2.5 * ui_scale)
		draw_line(center + Vector2(b, b), center + Vector2(b - arm, b), frame_col, 2.5 * ui_scale)
		draw_line(center + Vector2(b, b), center + Vector2(b, b - arm), frame_col, 2.5 * ui_scale)

		var right_tri := PackedVector2Array([
			center + Vector2(b + 12 * ui_scale, -7 * ui_scale),
			center + Vector2(b + 12 * ui_scale, 7 * ui_scale),
			center + Vector2(b + 22 * ui_scale, 0)
		])
		draw_colored_polygon(right_tri, accent_col)

		var bot_tri := PackedVector2Array([
			center + Vector2(-7 * ui_scale, b + 12 * ui_scale),
			center + Vector2(7 * ui_scale, b + 12 * ui_scale),
			center + Vector2(0, b + 22 * ui_scale)
		])
		draw_colored_polygon(bot_tri, accent_col)

		var hit_pt := center + Vector2(contact_x * b, contact_y * b)
		draw_line(center + Vector2(-8 * ui_scale, 0), center + Vector2(8 * ui_scale, 0), Color(1, 1, 1, 0.35), 1.2 * ui_scale)
		draw_line(center + Vector2(0, -8 * ui_scale), center + Vector2(0, 8 * ui_scale), Color(1, 1, 1, 0.35), 1.2 * ui_scale)

		draw_rect(Rect2(hit_pt - Vector2(6, 6) * ui_scale, Vector2(12, 12) * ui_scale), cyan_col, false, 2.2 * ui_scale)
		draw_circle(hit_pt, 3.0 * ui_scale, accent_col)

		var font := ThemeDB.fallback_font
		draw_string(font, center + Vector2(-b - 330 * ui_scale, -44 * ui_scale), current_style_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(28 * ui_scale), Color(0.95, 0.98, 1.0, 0.92))
		draw_string(font, center + Vector2(-b - 330 * ui_scale, -10 * ui_scale), current_coord_text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(26 * ui_scale), cyan_col)
		draw_string(font, center + Vector2(-b - 330 * ui_scale, 22 * ui_scale), current_height_band, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(24 * ui_scale), accent_col)

		var banner_pos := Vector2(size.x * 0.5 - 250, size.y - 92)
		draw_string(font, banner_pos, current_style_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 38, Color(1.0, 1.0, 1.0, 0.95))
		var spin_rate: float = 0.0
		if ball.is_kicked_moving:
			spin_rate = ball.angular_velocity.length()
		else:
			var power_val: float = input_handler.current_power if (input_handler and (input_handler.is_charging or input_handler.current_power > 0.0)) else (input_handler.quick_kick_power if input_handler else 0.0)
			var aim_dir := input_handler.compute_aim_direction_xz() if input_handler else Vector3.FORWARD
			var spin_state := BallSim25D.build_kick_state(aim_dir, power_val, input_handler.foot_mode if input_handler else "inside", contact_x, "ground", -1.0, contact_y, input_handler.kicker_attributes if input_handler else {})
			var spin_vector: Vector3 = spin_state["spin_angular_velocity"]
			spin_rate = spin_vector.length()
		var spin_rps: float = spin_rate / TAU
		draw_string(font, Vector2(22, size.y - 26), "공 회전: %.1f rad/s  |  %.2f rps  |  %.0f rpm" % [spin_rate, spin_rps, spin_rps * 60.0], HORIZONTAL_ALIGNMENT_LEFT, -1, 28, cyan_col)


	if input_handler and ball and not ball.is_kicked_moving:
		var power_val: float = input_handler.current_power if (input_handler.is_charging or input_handler.current_power > 0.0) else input_handler.quick_kick_power
		var aim_dir := input_handler.compute_aim_direction_xz()
		var sim_state := BallSim25D.build_kick_state(
			aim_dir,
			power_val,
			input_handler.foot_mode,
			contact_x,
			input_handler.ball_height_mode,
			input_handler.custom_height_m,
			contact_y,
			input_handler.kicker_attributes
		)
		var pts := BallSim25D.predict_trajectory_points(
			ball.global_position,
			sim_state["init_vel"],
			sim_state["spin_angular_velocity"],
			bool(sim_state["is_knuckleball"]),
			ball.ball_radius,
			2.6,
			1.0 / 60.0,
			wall_z,
			wall_half_width,
			wall_height,
			wall_center_x,
			goalkeeper.global_position.z if goalkeeper else 99999.0,
			goalkeeper.global_position.x if goalkeeper else 0.0,
			0.30,
			BallSim25D.REAL_KEEPER_HEIGHT
		)
		if pts.size() >= 2:
			var end_pt: Vector3 = pts[pts.size() - 1]
			if not camera.is_position_behind(end_pt):
				var sp := camera.unproject_position(end_pt)
				draw_arc(sp, 14.0, 0.0, TAU, 28, cyan_col, 2.2)
				draw_circle(sp, 3.5, accent_col)
