class_name Player25D
extends CharacterBody3D

@export var base_speed: float = 7.5
@export var sprint_multiplier: float = 1.45
@export var kick_range: float = 2.6
@export var player_height_m: float = BallSim25D.REAL_PLAYER_HEIGHT
@export var jersey_number: int = 10
## false 이면 키보드(WASD/방향키/달리기)와 터치 이동 입력을 모두 무시한다.
## 선수가 제자리에서 슈팅하는 훈련(골 결정력/프리킥)은 이 값을 꺼 둔다.
@export var movement_enabled: bool = true

var ball: SoccerBall25D = null
var kick_handler: KickInput25D = null
var body_mesh: MeshInstance3D
var col_shape: CollisionShape3D
var touch_move_vector: Vector2 = Vector2.ZERO

func set_touch_move(direction: Vector2) -> void:
	touch_move_vector = direction.limit_length(1.0)

func _ready() -> void:
	kick_handler = KickInput25D.new()
	kick_handler.name = "KickInput25D"
	add_child(kick_handler)
	kick_handler.kick_triggered.connect(_on_kick_triggered)

	col_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	body_mesh = get_node_or_null("BodyMesh") as MeshInstance3D

func setup(target_ball: SoccerBall25D) -> void:
	ball = target_ball

func _physics_process(delta: float) -> void:
	var input_2d := Vector2.ZERO
	if movement_enabled:
		input_2d = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if touch_move_vector.length_squared() > 0.001:
			input_2d = touch_move_vector
	var move_dir := Vector3(input_2d.x, 0.0, input_2d.y)
	var speed := base_speed
	if movement_enabled and Input.is_action_pressed("sprint"):
		speed *= sprint_multiplier

	velocity.x = move_dir.x * speed
	velocity.z = move_dir.z * speed
	if not is_on_floor():
		velocity.y -= 18.0 * delta
	else:
		velocity.y = 0.0

	move_and_slide()

	if move_dir.length_squared() > 0.01:
		rotation.y = atan2(-move_dir.x, -move_dir.z)

func _on_kick_triggered(
	aim_dir_xz: Vector3,
	power_0_100: float,
	foot_mode: String,
	spin_sign: float,
	height_mode: String,
	custom_height_m: float,
	contact_y_norm: float
) -> void:
	if ball and not ball.is_kicked_moving and global_position.distance_to(ball.global_position) <= kick_range:
		ball.kick_with_style(
			aim_dir_xz, power_0_100, foot_mode, spin_sign, height_mode, custom_height_m, self, contact_y_norm, kick_handler.kicker_attributes
		)
