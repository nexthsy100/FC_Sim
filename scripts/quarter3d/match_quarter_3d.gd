extends Node3D
## 경기 JSON에 맞춰 씬의 노드를 움직인다. 그림과 배치는 편집기에서 수정.
## Space 재생/정지, 좌우 방향키 5초 이동, 1~4 배속

const DATA_PATH := "user://match_data_latest.json"
const BLUE := preload("res://assets/match/quarter/player_blue.tres")
const RED := preload("res://assets/match/quarter/player_red.tres")

@export var follow_ball := true ## 끄면 카메라가 편집기에서 놓은 자리에 고정
@export var follow_smoothness := 5.0

@onready var actors: Node3D = $Actors
@onready var rig: Node3D = $CameraRig
@onready var camera: Camera3D = $CameraRig/Camera
@onready var ball: Node3D = $Actors/Ball

@export_group("카메라 조작")
@export var fov := 40.0
@export var distance_min := 45.0 ## 가장 확대했을 때 카메라 거리(m)
@export var distance_max := 150.0 ## 가장 축소했을 때
@export var distance_start := 85.0
@export var zoom_step := 1.15
@export var rotate_step := 45.0
@export var camera_smoothness := 10.0
@export var tilt_min := 10.0 ## 내려다보는 각도 최솟값(낮은 시점)
@export var tilt_max := 85.0 ## 최댓값(거의 수직)
@export var tilt_step := 10.0

var _distance := 85.0

var _tilt := 30.0
var _start_tilt := 30.0
var _current_tilt := 30.0

var _yaw := 0.0
var _zoom := 85.0
var _start_yaw := 0.0
var _start_zoom := 85.0
var _touches: Dictionary = {}

var _frames: Array = []
var _nodes: Dictionary = {}
var _facing: Dictionary = {}
var _interval := 250.0
var _t := 0.0
var _speed := 1.0
var _playing := true

func _ready() -> void:
	_yaw = rig.rotation_degrees.y
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = fov
	_zoom = clampf(distance_start, distance_min, distance_max)
	_distance = _zoom
	_tilt = clampf(-camera.rotation_degrees.x, tilt_min, tilt_max)
	_start_tilt = _tilt
	_current_tilt = _tilt
	camera.far = maxf(camera.far, distance_max * 3.0)
	_apply_tilt()
	_start_yaw = _yaw
	_start_zoom = _zoom
	var ui := preload("res://scenes/quarter3d/quarter_camera_ui.tscn").instantiate()
	add_child(ui)
	ui.get_node("Buttons/RotateLeft").pressed.connect(func(): rotate_camera(-rotate_step))
	ui.get_node("Buttons/RotateRight").pressed.connect(func(): rotate_camera(rotate_step))
	ui.get_node("Buttons/ZoomIn").pressed.connect(func(): zoom_camera(1.0 / zoom_step))
	ui.get_node("Buttons/ZoomOut").pressed.connect(func(): zoom_camera(zoom_step))
	ui.get_node("TiltButtons/TiltUp").pressed.connect(func(): tilt_camera(tilt_step))
	ui.get_node("TiltButtons/TiltDown").pressed.connect(func(): tilt_camera(-tilt_step))
	ui.get_node("Buttons/Reset").pressed.connect(reset_camera)
	var parsed: Variant = null
	if FileAccess.file_exists(DATA_PATH):
		parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if not parsed is Dictionary or (parsed.get("frames", []) as Array).size() < 2:
		push_warning("경기 데이터가 없습니다. 메인 화면에서 먼저 추출하세요.")
		return
	_frames = parsed["frames"]
	_interval = maxf(float(parsed.get("sample_interval_ms", 250)), 1.0)
	var numbers := {}
	for p in parsed.get("players", []):
		numbers[int(p.get("native_id", -1))] = str(p.get("shirt_number", ""))
	var free := {1: range(1, 12), 2: range(12, 23)}
	for p in _frames[0].get("players", []):
		_assign(int(p.get("player_id", -1)), int(p.get("team_id", 1)), numbers, free)
	# 교체 선수는 처음 등장할 때 노드를 만든다
	for frame in _frames:
		for p in frame.get("players", []):
			if not _nodes.has(int(p.get("player_id", -1))):
				_assign(int(p.get("player_id", -1)), int(p.get("team_id", 1)), numbers, free)
	_update(0.0)
	rig.position = ball.position

func _assign(id: int, team: int, numbers: Dictionary, free: Dictionary) -> void:
	var key := 1 if team == 1 else 2
	var node: Node3D
	if not free[key].is_empty():
		node = actors.get_node("P%02d" % free[key].pop_front())
	else:
		node = preload("res://scenes/quarter3d/quarter_player_3d.tscn").instantiate()
		actors.add_child(node)
	(node.get_node("Sprite") as AnimatedSprite3D).sprite_frames = RED if key == 1 else BLUE
	(node.get_node("Number") as Label3D).text = numbers.get(id, "")
	_nodes[id] = node

## 경기 좌표(840 x 545) → 3D 월드 좌표(m), 경기장 중앙이 원점
func _world(d: Dictionary) -> Vector3:
	return Vector3(d.get("x", 0.0) / 8.0 - 52.5, 0.0, d.get("y", 0.0) / 8.0 - 34.0625)

func _update(delta: float) -> void:
	var i := int(_t)
	var w := _t - i
	var a: Dictionary = _frames[i]
	var b: Dictionary = _frames[mini(i + 1, _frames.size() - 1)]
	var next := {}
	for p in b.get("players", []):
		next[int(p.get("player_id", -1))] = p
	for node in _nodes.values():
		node.visible = false
	for p in a.get("players", []):
		var id := int(p.get("player_id", -1))
		var node: Node3D = _nodes[id]
		var from := _world(p)
		var to := _world(next.get(id, p))
		node.visible = true
		node.position = from.lerp(to, w)
		var moving := from.distance_to(to) / (_interval / 1000.0) > 0.5
		if moving:
			_facing[id] = to - from
		var heading: Vector3 = _facing.get(id, camera.global_basis.z * Vector3(1, 0, 1))
		var look := camera.unproject_position(node.position + heading.normalized()) - camera.unproject_position(node.position)
		var dir := posmod(roundi(look.angle() / (PI / 4.0)), 8)
		var sprite: AnimatedSprite3D = node.get_node("Sprite")
		var anim := "%s_%d" % ["run" if moving and _playing else "idle", dir]
		if sprite.animation != anim or (moving and not sprite.is_playing()):
			sprite.play(anim)
	if a.get("ball") is Dictionary and b.get("ball") is Dictionary:
		ball.position = _world(a.ball).lerp(_world(b.ball), w)
		var height := lerpf(a.ball.get("z", 0.0), b.ball.get("z", 0.0), w) / 8.0
		($Actors/Ball/Sprite as Sprite3D).position.y = 0.4 + maxf(height, 0.0)
	if follow_ball:
		rig.position = rig.position.lerp(ball.position, minf(delta * follow_smoothness, 1.0))

func rotate_camera(degrees: float) -> void:
	_yaw += degrees

func zoom_camera(factor: float) -> void:
	_zoom = clampf(_zoom * factor, distance_min, distance_max)

## 양수면 위에서 내려다보고, 음수면 눕는다
func tilt_camera(degrees: float) -> void:
	_tilt = clampf(_tilt + degrees, tilt_min, tilt_max)

## 화면 중심(CameraRig)을 유지한 채 카메라만 위아래로 돌린다
func _apply_tilt() -> void:
	var yaw := camera.rotation.y
	var e := deg_to_rad(_current_tilt)
	camera.position = Vector3(sin(yaw) * cos(e), sin(e), cos(yaw) * cos(e)) * _distance
	camera.rotation = Vector3(-e, yaw, 0.0)

func reset_camera() -> void:
	_tilt = _start_tilt
	_yaw = _start_yaw
	_zoom = _start_zoom

func _process(delta: float) -> void:
	var w := minf(delta * camera_smoothness, 1.0)
	rig.rotation_degrees.y = lerpf(rig.rotation_degrees.y, _yaw, w)
	_distance = lerpf(_distance, _zoom, w)
	_current_tilt = lerpf(_current_tilt, _tilt, w)
	_apply_tilt()
	if _frames.is_empty():
		return
	if _playing:
		_t = minf(_t + delta * 1000.0 * _speed / _interval, _frames.size() - 1.0)
	_update(delta)

## 마우스: 휠 확대·축소, 오른쪽 드래그 회전 / 터치: 두 손가락 벌리기·비틀기
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_camera(1.0 / zoom_step)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_camera(zoom_step)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		rotate_camera(-event.relative.x * 0.3)
		tilt_camera(event.relative.y * 0.2)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag and _touches.has(event.index):
		if _touches.size() == 2:
			var other: Vector2 = Vector2.ZERO
			for key in _touches:
				if key != event.index:
					other = _touches[key]
			var before: Vector2 = _touches[event.index] - other
			var after: Vector2 = event.position - other
			if before.length() > 10.0 and after.length() > 10.0:
				zoom_camera(before.length() / after.length())
				rotate_camera(rad_to_deg(before.angle_to(after)))
			# 두 손가락을 함께 위아래로 밀면 각도 변경
			tilt_camera(event.relative.y * 0.1)
		_touches[event.index] = event.position
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_Q: rotate_camera(-rotate_step)
			KEY_E: rotate_camera(rotate_step)
			KEY_EQUAL, KEY_KP_ADD: zoom_camera(1.0 / zoom_step)
			KEY_MINUS, KEY_KP_SUBTRACT: zoom_camera(zoom_step)
			KEY_W: tilt_camera(tilt_step)
			KEY_S: tilt_camera(-tilt_step)
			KEY_R: reset_camera()
			KEY_SPACE: _playing = not _playing
			KEY_LEFT: _t = maxf(_t - 5000.0 / _interval, 0.0)
			KEY_RIGHT: _t = minf(_t + 5000.0 / _interval, maxf(_frames.size() - 1.0, 0.0))
			KEY_1: _speed = 1.0
			KEY_2: _speed = 4.0
			KEY_3: _speed = 8.0
			KEY_4: _speed = 16.0
