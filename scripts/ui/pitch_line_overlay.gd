@tool
extends Control
## Open Football field-coordinate diagnostics.
## Source: vendor/open-football/src/match/src/scene/field.rs
## UNITS_X=840, UNITS_Y=545. Portrait artwork rotates engine X vertically.

const FIELD_UNITS_X: float = 840.0
const FIELD_UNITS_Y: float = 545.0
const GRID_STEP_X: float = 105.0
const GRID_STEP_Y: float = 68.125

@export var pitch_texture: Texture2D:
	set(value):
		pitch_texture = value
		queue_redraw()

@export var debug_visible: bool = true:
	set(value):
		debug_visible = value
		queue_redraw()

@export var show_coordinate_labels: bool = true:
	set(value):
		show_coordinate_labels = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func configure(texture: Texture2D) -> void:
	pitch_texture = texture
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _draw() -> void:
	if not debug_visible or size.x <= 0.0 or size.y <= 0.0:
		return
	var pitch_rect := _fitted_pitch_rect()
	if pitch_rect.size.x <= 0.0 or pitch_rect.size.y <= 0.0:
		return

	# Coordinates follow the portrait board: engine X (length) is screen Y,
	# engine Y (width) is screen X. This is a diagnostic grid, not pitch artwork.
	var grid_color := Color(0.15, 0.95, 1.0, 0.58)
	var axis_color := Color(1.0, 0.78, 0.18, 0.95)
	var boundary_color := Color(1.0, 0.25, 0.22, 0.95)
	draw_rect(pitch_rect, boundary_color, false, 2.0)

	var x_unit := 0.0
	while x_unit <= FIELD_UNITS_X + 0.001:
		var screen_y := pitch_rect.position.y + x_unit / FIELD_UNITS_X * pitch_rect.size.y
		var is_axis := is_zero_approx(x_unit) or is_equal_approx(x_unit, FIELD_UNITS_X * 0.5) or is_equal_approx(x_unit, FIELD_UNITS_X)
		var color := axis_color if is_axis else grid_color
		draw_line(Vector2(pitch_rect.position.x, screen_y), Vector2(pitch_rect.end.x, screen_y), color, 1.5 if is_axis else 1.0)
		if show_coordinate_labels:
			_draw_label("X=%.3g" % x_unit, Vector2(pitch_rect.position.x + 4.0, clampf(screen_y - 4.0, pitch_rect.position.y + 12.0, pitch_rect.end.y - 4.0)), color)
		x_unit += GRID_STEP_X

	var y_unit := 0.0
	while y_unit <= FIELD_UNITS_Y + 0.001:
		var screen_x := pitch_rect.position.x + y_unit / FIELD_UNITS_Y * pitch_rect.size.x
		var is_axis := is_zero_approx(y_unit) or is_equal_approx(y_unit, FIELD_UNITS_Y * 0.5) or is_equal_approx(y_unit, FIELD_UNITS_Y)
		var color := axis_color if is_axis else grid_color
		draw_line(Vector2(screen_x, pitch_rect.position.y), Vector2(screen_x, pitch_rect.end.y), color, 1.5 if is_axis else 1.0)
		if show_coordinate_labels:
			_draw_label("Y=%.3g" % y_unit, Vector2(clampf(screen_x + 3.0, pitch_rect.position.x + 3.0, pitch_rect.end.x - 55.0), pitch_rect.position.y + 16.0), color)
		y_unit += GRID_STEP_Y

	if show_coordinate_labels:
		_draw_label("OPEN FOOTBALL FIELD 840 x 545 units | 105 x 68.125 m",
			Vector2(pitch_rect.position.x + 4.0, pitch_rect.end.y - 7.0), axis_color)


func _fitted_pitch_rect() -> Rect2:
	if pitch_texture == null:
		return Rect2(Vector2.ZERO, size)
	var source_size := pitch_texture.get_size()
	if source_size.x <= 0.0 or source_size.y <= 0.0:
		return Rect2(Vector2.ZERO, size)
	var scale_factor := minf(size.x / source_size.x, size.y / source_size.y)
	var fitted_size := source_size * scale_factor
	return Rect2((size - fitted_size) * 0.5, fitted_size)


func _draw_label(value: String, position: Vector2, color: Color) -> void:
	draw_string(ThemeDB.fallback_font, position, value,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, color)
