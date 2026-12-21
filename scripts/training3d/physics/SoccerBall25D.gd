class_name SoccerBall25D
extends RigidBody3D

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback


signal kicked(shot_type: String, power_0_100: float, foot_style: String, height_mode: String, side_spin: float, up_vel: float)
signal collision_detected(body: Node)

@export var ball_radius: float = BallSim25D.REAL_BALL_RADIUS
@export var side_spin: float = 0.0
@export var topspin_factor: float = 0.0
@export var spin_angular_velocity: Vector3 = Vector3.ZERO
@export var is_knuckleball: bool = false
@export var shot_type_label: String = "일반"
@export var foot_style_label: String = "인스텝 (INSTEP)"
@export var kick_height_mode: String = "ground"

var flight_time: float = 0.0
var previous_vertical_velocity: float = 0.0
var is_kicked_moving: bool = false
var last_kicker: Node = null

var mesh_inst: MeshInstance3D
var col_shape: CollisionShape3D
var shadow_mesh: MeshInstance3D

func _ready() -> void:
	gravity_scale = 1.0
	mass = 0.43
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.bounce = BallSim25D.GROUND_BOUNCE
	# 바닥 마찰은 BallSim25D의 접촉점 계산으로 처리해 실제 공과 미리보기의 규칙을 맞춘다.
	physics_material_override.friction = 0.0
	linear_damp = 0.0
	angular_damp = 0.0
	mesh_inst = get_node_or_null("BallMesh") as MeshInstance3D
	col_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	shadow_mesh = get_node_or_null("ShadowMesh") as MeshInstance3D
	freeze = true

func _on_body_entered(body: Node) -> void:
	if is_kicked_moving and body:
		collision_detected.emit(body)

func set_ball_height_preview(pos_xz: Vector3, height_mode: String, custom_height_m: float = -1.0, _contact_y_norm: float = -0.20) -> void:
	kick_height_mode = height_mode
	if freeze and not is_kicked_moving:
		var h_off := BallSim25D.get_kick_launch_height(height_mode, custom_height_m)
		global_position = Vector3(pos_xz.x, ball_radius + clampf(h_off, 0.0, 1.45), pos_xz.z)
	_sync_shadow()

func reset_ball(pos: Vector3, height_mode: String = "ground", custom_height_m: float = -1.0, _contact_y_norm: float = -0.20) -> void:
	# 이전 슈팅에서 남은 sleep/freeze/보간 상태가 새 위치 적용을 방해하지 않도록
	# 물리 상태를 먼저 초기화한 뒤 스폰 위치를 확정한다.
	freeze = true
	sleeping = false
	kick_height_mode = height_mode
	var h_off := BallSim25D.get_kick_launch_height(height_mode, custom_height_m)
	global_position = Vector3(pos.x, ball_radius + clampf(h_off, 0.0, 1.45), pos.z)
	reset_physics_interpolation()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	previous_vertical_velocity = 0.0
	side_spin = 0.0
	topspin_factor = 0.0
	spin_angular_velocity = Vector3.ZERO
	is_knuckleball = false
	flight_time = 0.0
	is_kicked_moving = false
	shot_type_label = "일반"
	foot_style_label = "인스텝 (INSTEP)"
	_sync_shadow()

func kick_with_style(
	aim_dir_xz: Vector3,
	power_0_100: float,
	foot_mode: String,
	spin_sign: float,
	height_mode: String = "ground",
	custom_height_m: float = -1.0,
	kicker: Node = null,
	contact_y_norm: float = -0.20,
	kicker_attributes: Dictionary = {}
) -> void:
	if is_kicked_moving:
		return
	var sim_state := BallSim25D.build_kick_state(
		aim_dir_xz, power_0_100, foot_mode, spin_sign, height_mode, custom_height_m, contact_y_norm, kicker_attributes
	)
	var h_off := _as_float(sim_state["h_offset_m"])
	# 공의 시작 높이는 프리킥 셋업 값만 반영한다. 접촉점은 초기 속도/회전에 반영된다.
	global_position = Vector3(global_position.x, ball_radius + h_off, global_position.z)

	freeze = false
	sleeping = false
	last_kicker = kicker
	flight_time = 0.0
	is_kicked_moving = true
	kick_height_mode = height_mode

	side_spin = _as_float(sim_state["omega_y"])
	topspin_factor = _as_float(sim_state["topspin_factor"])
	spin_angular_velocity = sim_state["spin_angular_velocity"]
	is_knuckleball = bool(sim_state["is_knuckleball"])
	shot_type_label = String(sim_state["shot_type_label"])
	foot_style_label = String(sim_state["foot_style_label"])

	var init_vel: Vector3 = sim_state["init_vel"]
	linear_velocity = init_vel
	previous_vertical_velocity = init_vel.y
	# 각속도는 실제 공의 회전값(rad/s)이며, 화면의 공 회전과 마그누스 계산에 동일하게 사용한다.
	angular_velocity = spin_angular_velocity

	_sync_shadow()
	kicked.emit(shot_type_label, clampf(power_0_100, 0.0, 100.0), foot_style_label, kick_height_mode, side_spin, init_vel.y)

func _sync_shadow() -> void:
	if shadow_mesh:
		shadow_mesh.global_position = Vector3(global_position.x, 0.01, global_position.z)

func _physics_process(delta: float) -> void:
	if freeze or not is_kicked_moving:
		_sync_shadow()
		return
	flight_time += delta

	# RigidBody3D의 실제 각속도를 매 프레임 읽어 궤적 계산에 사용한다.
	spin_angular_velocity = angular_velocity
	var air_acc := BallSim25D.compute_air_acceleration(
		linear_velocity,
		spin_angular_velocity,
		is_knuckleball,
		flight_time
	)
	apply_central_force(air_acc * mass)

	if global_position.y <= ball_radius + 0.015 and linear_velocity.y <= 0.35:
		# 바닥 접촉점의 미끄러짐이 줄어들며 회전이 구르는 속도로 전달된다.
		var friction_velocity := linear_velocity
		# 직전 프레임의 하강 속도를 보존해 착지 순간의 마찰 충격량도 반영한다.
		if previous_vertical_velocity < 0.0:
			friction_velocity.y = minf(friction_velocity.y, previous_vertical_velocity)
		var ground_result := BallSim25D.compute_ground_friction(
			friction_velocity,
			angular_velocity,
			delta,
			ball_radius
		)
		linear_velocity = ground_result["linear_velocity"]
		angular_velocity = ground_result["angular_velocity"]
		spin_angular_velocity = angular_velocity
		side_spin = -angular_velocity.y
		topspin_factor = -angular_velocity.x / BallSim25D.TOPSPIN_RAD_PER_FACTOR

	if global_position.y <= ball_radius + 0.02 and linear_velocity.length() < 0.35:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		is_kicked_moving = false
		freeze = true

	previous_vertical_velocity = linear_velocity.y
	_sync_shadow()
