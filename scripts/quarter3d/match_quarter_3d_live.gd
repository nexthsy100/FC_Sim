extends "res://scripts/screens/match_start.gd"
## 기존 match_start.gd의 경기 진행·버튼 로직을 그대로 물려받고, 화면 표시만 3D로 바꾼다.

@onready var _world: Node3D = $World
var _targets: Dictionary = {} # player_id -> Node3D
var _goal_pos: Dictionary = {} # Node3D -> 목표 위치
var _heading: Dictionary = {}
var _moving: Dictionary = {}
var _ball_goal := Vector3.ZERO
var _ball_height := 0.0

func _ready() -> void:
	# 3D 씬의 리플레이 재생은 끄고 실시간 좌표만 사용한다
	_world._frames.clear()
	super()
	_pitch_stage.resized.connect(_layout_overlay)
	_layout_overlay.call_deferred()

## 2D 선발 마커는 만들지 않는다
func _render_pre_match_lineup(preview: Dictionary, career_team_id: int) -> void:
	var team: Variant = preview.get("home" if career_team_id == 1 else "away", {})
	var starters: Variant = team.get("starters", []) if team is Dictionary else []
	if not starters is Array or starters.size() != 11:
		_status_label.text = "Open Football 선발 11명을 표시할 수 없습니다."
		_start_button.disabled = true

func _to_world(d: Dictionary) -> Vector3:
	return Vector3(float(d.get("x", 0.0)) / 8.0 - 52.5, 0.0, float(d.get("y", 0.0)) / 8.0 - 34.0625)

func _render_live_snapshot(snapshot: Dictionary) -> void:
	var seen := {}
	for p in snapshot.get("players", []):
		var id := int(p.get("player_id", 0))
		if id <= 0 or not bool(p.get("on_pitch", false)):
			continue
		var team := 1 if int(p.get("team_id", 1)) == 1 else 2
		if not _targets.has(id):
			var node := _free_node(team)
			_targets[id] = node
			node.position = _to_world(p)
			_goal_pos[node] = node.position
			(node.get_node("Number") as Label3D).text = "▼" if id == _user_native_id else ""
		var target: Node3D = _targets[id]
		var next := _to_world(p)
		var step: Vector3 = next - _goal_pos[target]
		_moving[target] = step.length() > 0.05
		if _moving[target]:
			_heading[target] = step.normalized()
		_goal_pos[target] = next
		seen[target] = true
	for node in _world.get_node("Actors").get_children():
		if node.name != "Ball":
			node.visible = seen.has(node)
	var ball: Variant = snapshot.get("ball", {})
	if ball is Dictionary:
		_ball_goal = _to_world(ball)
		_ball_height = maxf(float(ball.get("z", 0.0)) / 8.0, 0.0)
	_score_label.text = "%d  -  %d" % [int(snapshot.get("home_score", 0)), int(snapshot.get("away_score", 0))]
	var sec := maxi(0, int(snapshot.get("match_clock_ms", 0)) / 1000)
	_clock_label.text = "%s  ·  %02d:%02d" % [str(snapshot.get("period", "경기")), sec / 60, sec % 60]
	_update_action_controls(snapshot)

## 팀별로 씬에 배치해 둔 P01~P11, P12~P22를 차례로 쓰고, 모자라면 새로 만든다
func _free_node(team: int) -> Node3D:
	var actors := _world.get_node("Actors")
	var first := 1 if team == 1 else 12
	for i in range(first, first + 11):
		var node: Node3D = actors.get_node("P%02d" % i)
		if not _targets.values().has(node):
			return node
	var extra: Node3D = preload("res://scenes/quarter3d/quarter_player_3d.tscn").instantiate()
	actors.add_child(extra)
	(extra.get_node("Sprite") as AnimatedSprite3D).sprite_frames = _world.RED if team == 1 else _world.BLUE
	return extra

func _process(delta: float) -> void:
	super(delta)
	if _targets.is_empty():
		return
	var w := minf(delta * 12.0, 1.0)
	var camera: Camera3D = _world.camera
	for node: Node3D in _targets.values():
		node.position = node.position.lerp(_goal_pos[node], w)
		var heading: Vector3 = _heading.get(node, Vector3(1, 0, 1).normalized())
		var look := camera.unproject_position(node.position + heading) - camera.unproject_position(node.position)
		var anim := "%s_%d" % ["run" if _moving.get(node, false) and _started else "idle", posmod(roundi(look.angle() / (PI / 4.0)), 8)]
		var sprite: AnimatedSprite3D = node.get_node("Sprite")
		if sprite.animation != anim or (anim.begins_with("run") and not sprite.is_playing()):
			sprite.play(anim)
	var ball: Node3D = _world.ball
	ball.position = ball.position.lerp(_ball_goal, w)
	(ball.get_node("Sprite") as Sprite3D).position.y = 0.4 + _ball_height
	if _world.follow_ball:
		_world.rig.position = _world.rig.position.lerp(ball.position, minf(delta * _world.follow_smoothness, 1.0))

## 위아래 UI 뒤에 어두운 배경을 깔고, 카메라 버튼은 경기장 영역 안 아래쪽에 둔다
func _layout_overlay() -> void:
	var r := _pitch_stage.get_global_rect()
	$TopShade.size = Vector2(size.x, r.position.y)
	$BottomShade.position = Vector2(0, r.end.y)
	$BottomShade.size = Vector2(size.x, size.y - r.end.y)
	var y := r.end.y - 8.0
	for path in ["CameraUI/Buttons", "CameraUI/TiltButtons"]:
		var row := _world.get_node_or_null(path) as Control
		if row:
			y -= 72.0
			row.set_anchors_preset(Control.PRESET_TOP_LEFT)
			row.position = Vector2(r.position.x, y)
			row.size = Vector2(r.size.x, 64.0)
