@tool
extends Control
## High-contrast football pitch markings with an editor-only geometry diagnostic overlay.

@export var show_editor_debug := true:
	set(value):
		show_editor_debug = value
		queue_redraw()

var pitch_texture: Texture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sync_editor_texture()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func configure(texture: Texture2D) -> void:
	pitch_texture = texture
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _sync_editor_texture() -> void:
	if not Engine.is_editor_hint():
		return
	var board := get_parent().get_node_or_null("PitchBoard") as TextureRect
	if board != null:
		pitch_texture = board.texture


func _draw() -> void:
	if Engine.is_editor_hint():
		_sync_editor_texture()
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var fitted := Rect2(Vector2.ZERO, size)
	if pitch_texture != null:
		var source := pitch_texture.get_size()
		if source.x > 0.0 and source.y > 0.0:
			var scale_factor := minf(size.x / source.x, size.y / source.y)
			var fitted_size := source * scale_factor
			fitted = Rect2((size - fitted_size) * 0.5, fitted_size)
	if fitted.size.x <= 0.0 or fitted.size.y <= 0.0:
		return

	# Current white pitch-line geometry. The editor diagnostic is drawn separately.
	var line_color := Color(1.0, 1.0, 1.0, 0.96)
	var shadow_color := Color(0.02, 0.08, 0.05, 0.72)
	var line_width := maxf(1.5, minf(fitted.size.x, fitted.size.y) * 0.003)
	var field := Rect2(
		fitted.position + Vector2(fitted.size.x * 0.045, fitted.size.y * 0.035),
		Vector2(fitted.size.x * 0.91, fitted.size.y * 0.93)
	)
	_draw_rect_line(field, shadow_color, line_width + 2.0)
	_draw_rect_line(field, line_color, line_width)

	var center_y := field.position.y + field.size.y * 0.5
	_draw_line(Vector2(field.position.x, center_y), Vector2(field.end.x, center_y), shadow_color, line_width + 2.0)
	_draw_line(Vector2(field.position.x, center_y), Vector2(field.end.x, center_y), line_color, line_width)

	var center := Vector2(field.get_center().x, center_y)
	var center_radius := field.size.y * 0.087
	_draw_circle_line(center, center_radius, shadow_color, line_width + 2.0)
	_draw_circle_line(center, center_radius, line_color, line_width)
	draw_circle(center, line_width * 0.9, line_color)

	var box_width := field.size.x * 0.58
	var goal_width := field.size.x * 0.30
	var penalty_depth := field.size.y * 0.16
	var goal_depth := field.size.y * 0.055
	var top_box := Rect2(Vector2(center.x - box_width * 0.5, field.position.y), Vector2(box_width, penalty_depth))
	var bottom_box := Rect2(Vector2(center.x - box_width * 0.5, field.end.y - penalty_depth), Vector2(box_width, penalty_depth))
	var top_goal := Rect2(Vector2(center.x - goal_width * 0.5, field.position.y), Vector2(goal_width, goal_depth))
	var bottom_goal := Rect2(Vector2(center.x - goal_width * 0.5, field.end.y - goal_depth), Vector2(goal_width, goal_depth))
	for box in [top_box, bottom_box, top_goal, bottom_goal]:
		_draw_rect_line(box, shadow_color, line_width + 2.0)
		_draw_rect_line(box, line_color, line_width)

	var spot_offset := field.size.y * 0.105
	for spot_y in [field.position.y + spot_offset, field.end.y - spot_offset]:
		draw_circle(Vector2(center.x, spot_y), line_width * 1.15, line_color)

	if Engine.is_editor_hint() and show_editor_debug:
		_draw_editor_debug(fitted, field, center, center_radius, top_box, bottom_box, top_goal, bottom_goal)


func _draw_editor_debug(fitted: Rect2, field: Rect2, center: Vector2, center_radius: float, top_box: Rect2, bottom_box: Rect2, top_goal: Rect2, bottom_goal: Rect2) -> void:
	var font := ThemeDB.fallback_font
	var font_size := 14
	# Red = fitted image bounds; cyan = pitch axes; orange = box geometry; magenta = center circle.
	_draw_rect_line(fitted, Color(1.0, 0.2, 0.2, 0.95), 2.0)
	_draw_rect_line(field, Color(1.0, 0.65, 0.1, 0.95), 2.0)
	draw_line(Vector2(center.x, fitted.position.y), Vector2(center.x, fitted.end.y), Color(0.1, 0.9, 1.0, 0.8), 1.5, true)
	draw_line(Vector2(fitted.position.x, center.y), Vector2(fitted.end.x, center.y), Color(0.1, 0.9, 1.0, 0.8), 1.5, true)
	_draw_circle_line(center, center_radius, Color(1.0, 0.2, 1.0, 0.95), 2.0)
	for box in [top_box, bottom_box, top_goal, bottom_goal]:
		_draw_rect_line(box, Color(1.0, 0.65, 0.1, 0.9), 2.0)
	var label_color := Color(1.0, 1.0, 0.2, 1.0)
	draw_string(font, fitted.position + Vector2(8.0, 20.0), "IMAGE %.0f x %.0f" % [fitted.size.x, fitted.size.y], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, label_color)
	draw_string(font, field.position + Vector2(8.0, 40.0), "FIELD %.1f x %.1f" % [field.size.x, field.size.y], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, label_color)
	draw_string(font, center + Vector2(10.0, -8.0), "CENTER (%.1f, %.1f)" % [center.x, center.y], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.1, 0.9, 1.0, 1.0))


func _draw_rect_line(rect: Rect2, color: Color, width: float) -> void:
	draw_line(rect.position, Vector2(rect.end.x, rect.position.y), color, width, true)
	draw_line(Vector2(rect.end.x, rect.position.y), rect.end, color, width, true)
	draw_line(rect.end, Vector2(rect.position.x, rect.end.y), color, width, true)
	draw_line(Vector2(rect.position.x, rect.end.y), rect.position, color, width, true)


func _draw_line(from: Vector2, to: Vector2, color: Color, width: float) -> void:
	draw_line(from, to, color, width, true)


func _draw_circle_line(center: Vector2, radius: float, color: Color, width: float) -> void:
	draw_arc(center, radius, 0.0, TAU, 64, color, width, true)
