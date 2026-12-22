extends Control

# Open Football snapshots use the same 840 x 545 field-coordinate grid.
# These values are the dimensions supplied by the native match snapshot.
const FIELD_MARGIN := 44.0
const DEBUG_GRID_STEP_X := 105.0
const DEBUG_GRID_STEP_Y := 68.125

var _field_width := 840.0
var _field_height := 545.0
var _frames: Array = []
var _frame_a := 0
var _frame_b := 0
var _alpha := 0.0
var _player_metadata: Dictionary = {}


func set_frames(frames: Array, field_width: float, field_height: float, players_metadata: Array = []) -> void:
	_frames = frames
	_player_metadata.clear()
	for metadata_variant in players_metadata:
		if not metadata_variant is Dictionary:
			continue
		var metadata: Dictionary = metadata_variant
		var metadata_id := int(metadata.get("native_id", -1))
		if metadata_id >= 0:
			_player_metadata[metadata_id] = metadata
	_field_width = maxf(field_width, 1.0)
	_field_height = maxf(field_height, 1.0)
	_frame_a = 0
	_frame_b = 0
	_alpha = 0.0
	queue_redraw()


func set_playback_frame(index_a: int, index_b: int, alpha: float) -> void:
	_frame_a = clampi(index_a, 0, maxi(_frames.size() - 1, 0))
	_frame_b = clampi(index_b, 0, maxi(_frames.size() - 1, 0))
	_alpha = clampf(alpha, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	draw_rect(bounds, Color(0.055, 0.30, 0.16), true)

	var available_size := size - Vector2(FIELD_MARGIN, FIELD_MARGIN) * 2.0
	if available_size.x <= 0.0 or available_size.y <= 0.0:
		return

	var pitch_ratio := _field_width / _field_height
	var field_size := available_size
	if field_size.x / field_size.y > pitch_ratio:
		field_size.x = field_size.y * pitch_ratio
	else:
		field_size.y = field_size.x / pitch_ratio
	var field_origin := (size - field_size) * 0.5
	var field := Rect2(field_origin, field_size)
	draw_rect(field, Color(0.08, 0.42, 0.22), true)
	_draw_open_football_markings(field)
	_draw_open_football_debug_grid(field)

	if _frames.is_empty():
		return
	var frame_a: Dictionary = _frames[_frame_a]
	var frame_b: Dictionary = _frames[_frame_b]
	var players_a: Array = frame_a.get("players", [])
	var players_b: Array = frame_b.get("players", [])
	var players_b_by_id: Dictionary = {}
	for player in players_b:
		players_b_by_id[int(player.get("player_id", -1))] = player

	for player_a in players_a:
		var player_id := int(player_a.get("player_id", -1))
		var player_b: Dictionary = players_b_by_id.get(player_id, player_a)
		var world_pos := Vector2(
			lerpf(float(player_a.get("x", 0.0)), float(player_b.get("x", 0.0)), _alpha),
			lerpf(float(player_a.get("y", 0.0)), float(player_b.get("y", 0.0)), _alpha)
		)
		var marker_pos := _world_to_screen(world_pos, field)
		var team_id := int(player_a.get("team_id", 1))
		var marker_color := Color(0.90, 0.20, 0.16) if team_id == 1 else Color(0.16, 0.43, 0.95)
		draw_circle(marker_pos, 13.0, marker_color)
		draw_arc(marker_pos, 13.0, 0.0, TAU, 24, Color.WHITE, 1.5)
		var metadata: Dictionary = _player_metadata.get(player_id, {})
		var shirt_number := str(metadata.get("shirt_number", ""))
		if not shirt_number.is_empty():
			draw_string(ThemeDB.fallback_font, marker_pos + Vector2(-7.0, 4.0), shirt_number, HORIZONTAL_ALIGNMENT_CENTER, 14.0, 10, Color.WHITE)
		var player_name := str(metadata.get("display_name_ko", metadata.get("name", "ID:%d" % player_id)))
		draw_string(ThemeDB.fallback_font, marker_pos + Vector2(-42.0, -17.0), player_name, HORIZONTAL_ALIGNMENT_CENTER, 84.0, 11, Color.WHITE)

	var ball_a: Variant = frame_a.get("ball")
	var ball_b: Variant = frame_b.get("ball")
	if ball_a is Dictionary and ball_b is Dictionary:
		var ball_world := Vector2(
			lerpf(float(ball_a.get("x", 0.0)), float(ball_b.get("x", 0.0)), _alpha),
			lerpf(float(ball_a.get("y", 0.0)), float(ball_b.get("y", 0.0)), _alpha)
		)
		var ball_pos := _world_to_screen(ball_world, field)
		var height := lerpf(float(ball_a.get("z", 0.0)), float(ball_b.get("z", 0.0)), _alpha)
		var radius := 5.0 + clampf(height * 0.35, 0.0, 7.0)
		if height > 0.5:
			draw_line(ball_pos + Vector2(-5, radius + 5), ball_pos + Vector2(5, radius + 5), Color(0, 0, 0, 0.35), 3.0)
		draw_circle(ball_pos, radius, Color(0.98, 0.96, 0.82))
		draw_arc(ball_pos, radius, 0.0, TAU, 20, Color(0.08, 0.08, 0.08), 1.2)



const FIELD_LENGTH_M := 105.0
const FIELD_WIDTH_M := 68.125
const HALF_LENGTH_M := 52.5
const HALF_WIDTH_M := 34.0625
const PENALTY_DEPTH_M := 16.5
const PENALTY_WIDTH_M := 40.32
const GOAL_AREA_DEPTH_M := 5.5
const GOAL_AREA_WIDTH_M := 18.32
const CENTRE_RADIUS_M := 9.15
const PENALTY_SPOT_M := 11.0
const CORNER_RADIUS_M := 1.0
const GOAL_HALF_WIDTH_M := 3.625
const NET_DEPTH_M := 1.9


func _world_to_match_screen(field: Rect2, point: Vector2) -> Vector2:
	return Vector2(
		field.position.x + (point.x + HALF_LENGTH_M) / FIELD_LENGTH_M * field.size.x,
		field.position.y + (point.y + HALF_WIDTH_M) / FIELD_WIDTH_M * field.size.y
	)


func _mark_line(field: Rect2, a: Vector2, b: Vector2, color: Color = Color.WHITE, width: float = 2.0) -> void:
	draw_line(_world_to_match_screen(field, a), _world_to_match_screen(field, b), color, width, true)


func _mark_box(field: Rect2, centre_x: float, depth: float, width: float) -> void:
	var x0 := centre_x - depth * 0.5
	var x1 := centre_x + depth * 0.5
	var y0 := -width * 0.5
	var y1 := width * 0.5
	_mark_line(field, Vector2(x0, y0), Vector2(x1, y0))
	_mark_line(field, Vector2(x1, y0), Vector2(x1, y1))
	_mark_line(field, Vector2(x1, y1), Vector2(x0, y1))
	_mark_line(field, Vector2(x0, y1), Vector2(x0, y0))


func _mark_arc(field: Rect2, centre: Vector2, radius: float, from_angle: float, to_angle: float, color: Color = Color.WHITE) -> void:
	var steps := maxi(16, int(ceil(absf(to_angle - from_angle) * 32.0)))
	var previous := centre + Vector2(cos(from_angle), sin(from_angle)) * radius
	for index in range(1, steps + 1):
		var angle := lerpf(from_angle, to_angle, float(index) / float(steps))
		var point := centre + Vector2(cos(angle), sin(angle)) * radius
		_mark_line(field, previous, point, color, 2.0)
		previous = point


func _draw_open_football_markings(field: Rect2) -> void:
	var white := Color(0.98, 0.98, 0.95, 1.0)
	var goal_color := Color(1.0, 0.25, 0.18, 1.0)
	_mark_line(field, Vector2(-HALF_LENGTH_M, -HALF_WIDTH_M), Vector2(HALF_LENGTH_M, -HALF_WIDTH_M), white)
	_mark_line(field, Vector2(HALF_LENGTH_M, -HALF_WIDTH_M), Vector2(HALF_LENGTH_M, HALF_WIDTH_M), goal_color, 3.0)
	_mark_line(field, Vector2(HALF_LENGTH_M, HALF_WIDTH_M), Vector2(-HALF_LENGTH_M, HALF_WIDTH_M), white)
	_mark_line(field, Vector2(-HALF_LENGTH_M, HALF_WIDTH_M), Vector2(-HALF_LENGTH_M, -HALF_WIDTH_M), goal_color, 3.0)
	_mark_line(field, Vector2(0.0, -HALF_WIDTH_M), Vector2(0.0, HALF_WIDTH_M), white)
	_mark_arc(field, Vector2.ZERO, CENTRE_RADIUS_M, 0.0, TAU, white)
	draw_circle(_world_to_match_screen(field, Vector2.ZERO), 3.0, white)
	for side in [-1.0, 1.0]:
		var goal_line: float = side * HALF_LENGTH_M
		_mark_box(field, goal_line - side * PENALTY_DEPTH_M * 0.5, PENALTY_DEPTH_M, PENALTY_WIDTH_M)
		_mark_box(field, goal_line - side * GOAL_AREA_DEPTH_M * 0.5, GOAL_AREA_DEPTH_M, GOAL_AREA_WIDTH_M)
		var spot := Vector2(goal_line - side * PENALTY_SPOT_M, 0.0)
		draw_circle(_world_to_match_screen(field, spot), 2.2, white)
		var half_sweep := acos(clampf((PENALTY_DEPTH_M - PENALTY_SPOT_M) / CENTRE_RADIUS_M, -1.0, 1.0))
		var facing := PI if side > 0.0 else 0.0
		_mark_arc(field, spot, CENTRE_RADIUS_M, facing - half_sweep, facing + half_sweep, white)
		for touchline in [-1.0, 1.0]:
			var corner := Vector2(goal_line, touchline * HALF_WIDTH_M)
			var from_angle: float = -touchline * PI * 0.5
			var to_angle: float = -touchline * PI if side > 0.0 else 0.0
			_mark_arc(field, corner, CORNER_RADIUS_M, from_angle, to_angle, white)
		# Physics goal width and scene net depth, matching scene/field.rs.
		var back_x: float = goal_line + side * NET_DEPTH_M
		var post_low := Vector2(goal_line, -GOAL_HALF_WIDTH_M)
		var post_high := Vector2(goal_line, GOAL_HALF_WIDTH_M)
		_mark_line(field, post_low, post_high, goal_color, 4.0)
		_mark_line(field, post_low, Vector2(back_x, -GOAL_HALF_WIDTH_M), goal_color, 2.0)
		_mark_line(field, post_high, Vector2(back_x, GOAL_HALF_WIDTH_M), goal_color, 2.0)
		_mark_line(field, Vector2(back_x, -GOAL_HALF_WIDTH_M), Vector2(back_x, GOAL_HALF_WIDTH_M), goal_color, 2.0)

func _draw_open_football_debug_grid(field: Rect2) -> void:
	var x_step := DEBUG_GRID_STEP_X / _field_width
	var y_step := DEBUG_GRID_STEP_Y / _field_height
	var debug_color := Color(0.15, 0.95, 1.0, 0.58)
	var axis_color := Color(1.0, 0.78, 0.18, 0.95)
	var x_value := 0.0
	while x_value <= _field_width + 0.01:
		var x := field.position.x + x_value / _field_width * field.size.x
		var color := axis_color if is_zero_approx(x_value) or is_equal_approx(x_value, _field_width * 0.5) or is_equal_approx(x_value, _field_width) else debug_color
		draw_line(Vector2(x, field.position.y), Vector2(x, field.end.y), color, 1.0)
		draw_string(ThemeDB.fallback_font, Vector2(x + 3.0, field.position.y + 14.0), "X=%d" % int(round(x_value)), HORIZONTAL_ALIGNMENT_LEFT, 48.0, 10, color)
		x_value += DEBUG_GRID_STEP_X
	var y_value := 0.0
	while y_value <= _field_height + 0.01:
		var y := field.position.y + y_value / _field_height * field.size.y
		var color := axis_color if is_zero_approx(y_value) or is_equal_approx(y_value, _field_height * 0.5) or is_equal_approx(y_value, _field_height) else debug_color
		draw_line(Vector2(field.position.x, y), Vector2(field.end.x, y), color, 1.0)
		draw_string(ThemeDB.fallback_font, Vector2(field.position.x + 3.0, y - 3.0), "Y=%.1f" % y_value, HORIZONTAL_ALIGNMENT_LEFT, 58.0, 10, color)
		y_value += DEBUG_GRID_STEP_Y
	draw_string(ThemeDB.fallback_font, field.position + Vector2(4.0, field.size.y - 5.0),
		"OPEN FOOTBALL %.0f x %.0f units" % [_field_width, _field_height],
		HORIZONTAL_ALIGNMENT_LEFT, field.size.x - 8.0, 11, axis_color)


func _world_to_screen(world_pos: Vector2, field: Rect2) -> Vector2:
	# Do not clamp to 0..1: out-of-play positions remain visible in the run-off grass.
	var normalized := Vector2(
		world_pos.x / _field_width,
		world_pos.y / _field_height
	)
	return field.position + normalized * field.size
