extends Control

# Match playback uses the native Open Football 840 x 545 coordinate space.
const FIELD_LENGTH_UNITS := 840.0
const FIELD_WIDTH_UNITS := 545.0

var _field_width := FIELD_LENGTH_UNITS
var _field_height := FIELD_WIDTH_UNITS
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
	if _frames.is_empty():
		return
	var field := _fitted_field_rect()
	if field.size.x <= 0.0 or field.size.y <= 0.0:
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
		var ground_pos := _world_to_screen(ball_world, field)
		var height := maxf(lerpf(float(ball_a.get("z", 0.0)), float(ball_b.get("z", 0.0)), _alpha), 0.0)
		var height_ratio := clampf(height / 20.0, 0.0, 1.0)
		var radius := lerpf(6.75, 19.75, height_ratio)
		var lift_pixels := clampf(height * 0.35, 0.0, 42.0)
		# Ground shadow remains at the projected ground position while the
		# visible ball rises above it. This changes rendering only.
		draw_set_transform(ground_pos + Vector2(0.0, 5.0), 0.0, Vector2(1.0 + height_ratio * 0.35, 0.65))
		draw_circle(Vector2.ZERO, 7.0, Color(0.0, 0.0, 0.0, lerpf(0.30, 0.12, height_ratio)))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var ball_pos := ground_pos + Vector2(0.0, -lift_pixels)
		draw_circle(ball_pos, radius, Color(0.98, 0.96, 0.82))
		draw_arc(ball_pos, radius, 0.0, TAU, 20, Color(0.08, 0.08, 0.08), 1.2)

func _fitted_field_rect() -> Rect2:
	if size.x <= 0.0 or size.y <= 0.0:
		return Rect2()
	var field_ratio := _field_width / _field_height
	var fitted := size
	if size.x / size.y > field_ratio:
		fitted.x = size.y * field_ratio
	else:
		fitted.y = size.x / field_ratio
	return Rect2((size - fitted) * 0.5, fitted)

func _world_to_screen(world_pos: Vector2, field: Rect2) -> Vector2:
	# Keep the native coordinate mapping; positions outside the pitch remain visible.
	return field.position + Vector2(
		world_pos.x / _field_width * field.size.x,
		world_pos.y / _field_height * field.size.y
	)
