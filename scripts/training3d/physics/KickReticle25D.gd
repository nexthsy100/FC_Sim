class_name KickReticle25D
extends Node3D

@export var preview_time: float = 2.6
@export var preview_step: float = 1.0 / 60.0
@export var hide_while_ball_moving: bool = true

var ball: SoccerBall25D
var input_handler: KickInput25D

var foot_mode: String = "inside"
var spin_sign: float = 0.65
var contact_y_norm: float = -0.20
var height_mode: String = "ground"
var custom_height_m: float = -1.0
var aim_dir_xz: Vector3 = Vector3(-0.18, 0.0, -1.0).normalized()
var power_0_100: float = 0.0
var is_charging_now: bool = false

var traj_mesh_inst: MeshInstance3D
var goalkeeper: Goalkeeper25D
var wall_preview_z: float = 99999.0
var wall_preview_half_width: float = 0.0
var wall_preview_height: float = 0.0
var wall_preview_center_x: float = 0.0

func set_wall_preview(wall_z: float, half_width: float, wall_height: float, center_x: float = 0.0) -> void:
	wall_preview_z = wall_z
	wall_preview_half_width = half_width
	wall_preview_height = wall_height
	wall_preview_center_x = center_x

func _ready() -> void:
	traj_mesh_inst = get_node_or_null("Trajectory") as MeshInstance3D

func bind(target_ball: SoccerBall25D, handler: KickInput25D, target_keeper: Goalkeeper25D = null) -> void:
	ball = target_ball
	input_handler = handler
	goalkeeper = target_keeper

func _process(_delta: float) -> void:
	if not is_instance_valid(ball):
		return

	# 예상 궤적만 슈팅 전에 표시한다. 실제 비행 궤적은 별도로 추적하지 않는다.
	if hide_while_ball_moving and ball.is_kicked_moving:
		visible = false
		return

	visible = true
	if input_handler:
		foot_mode = input_handler.foot_mode
		spin_sign = input_handler.spin_sign
		contact_y_norm = input_handler.contact_y_norm
		height_mode = input_handler.ball_height_mode
		custom_height_m = input_handler.custom_height_m
		aim_dir_xz = input_handler.compute_aim_direction_xz()
		power_0_100 = input_handler.current_power
		is_charging_now = input_handler.is_charging
		if ball.freeze:
			ball.set_ball_height_preview(
				Vector3(ball.global_position.x, 0.0, ball.global_position.z),
				height_mode,
				custom_height_m,
				contact_y_norm
			)

	_update_trajectory_mesh()

func _update_trajectory_mesh() -> void:
	if not is_instance_valid(traj_mesh_inst) or not is_instance_valid(ball):
		return
	var imm := traj_mesh_inst.mesh as ImmediateMesh
	if not imm:
		return
	imm.clear_surfaces()

	var effective_power: float = power_0_100 if (is_charging_now or power_0_100 > 0.0) else (input_handler.quick_kick_power if input_handler else 0.0)
	var sim_state := BallSim25D.build_kick_state(
		aim_dir_xz, effective_power, foot_mode, spin_sign, height_mode, custom_height_m, contact_y_norm, input_handler.kicker_attributes if input_handler else {}
	)
	var world_pts := BallSim25D.predict_trajectory_points(
		ball.global_position,
		sim_state["init_vel"],
		sim_state["spin_angular_velocity"],
		bool(sim_state["is_knuckleball"]),
		ball.ball_radius,
		preview_time,
		preview_step,
		wall_preview_z,
		wall_preview_half_width,
		wall_preview_height,
		wall_preview_center_x,
		goalkeeper.global_position.z if is_instance_valid(goalkeeper) else 99999.0,
		goalkeeper.global_position.x if is_instance_valid(goalkeeper) else 0.0,
		0.30,
		BallSim25D.REAL_KEEPER_HEIGHT
	)

	if world_pts.size() < 2:
		return

	imm.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for world_point in world_pts:
		imm.surface_add_vertex(to_local(world_point))
	imm.surface_end()
