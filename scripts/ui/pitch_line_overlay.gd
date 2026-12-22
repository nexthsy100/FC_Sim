@tool
extends Control
## Open Football field-coordinate diagnostics.
## Source: vendor/open-football/src/match/src/scene/field.rs
## UNITS_X=840, UNITS_Y=545. The portrait tactics artwork rotates engine X vertically.

const FIELD_UNITS_X: float = 840.0
const FIELD_UNITS_Y: float = 545.0
const GRID_STEP_X: float = 105.0
const GRID_STEP_Y: float = 68.125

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


func configure(_texture: Texture2D) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _draw() -> void:
	if not debug_visible or size.x <= 0.0 or size.y <= 0.0:
		return

	# The tactics board is portrait: engine X (pitch length) is screen Y,
	# engine Y (pitch width) is screen X. Draw only diagnostics, not new pitch art.
	var grid_color := Color(0.15, 0.95, 1.0, 0.58)
	var axis_color := Color(1.0, 0.78, 0.18, 0.95)
	var boundary_color := Color(1.0, 0.25, 0.22, 0.95)
	draw_rect(Rect2(Vector2.ZERO, size), boundary_color, false, 2.0)

	for x_unit in range(0, int(FIELD_UNITS_X) + 1, int(GRID_STEP_X)):
		var y := float(x_unit) / FIELD_UNITS_X * size.y
		var color := axis_color if x_unit == 0 or x_unit == int(FIELD_UNITS_X) / 2 or x_unit == int(FIELD_UNITS_X) else grid_color
		draw_line(Vector2(0.0, y), Vector2(size.x, y), color, 1.5 if color == axis_color else 1.0)
		if show_coordinate_labels:
			_draw_label("X=%d" % x_unit, Vector2(5.0, clampf(y - 4.0, 12.0, size.y - 4.0)), color)

	for y_unit in range(0, int(FIELD_UNITS_Y) + 1, int(GRID_STEP_Y)):
		var x := float(y_unit) / FIELD_UNITS_Y * size.x
		var color := axis_color if y_unit == 0 or y_unit == int(FIELD_UNITS_Y) / 2 or y_unit == int(FIELD_UNITS_Y) else grid_color
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), color, 1.5 if color == axis_color else 1.0)
		if show_coordinate_labels:
			_draw_label("Y=%d" % y_unit, Vector2(clampf(x + 3.0, 3.0, size.x - 55.0), 16.0), color)

	if show_coordinate_labels:
		_draw_label("OPEN FOOTBALL FIELD 840 x 545 units | 105 x 68.125 m",
			Vector2(5.0, size.y - 7.0), axis_color)


func _draw_label(value: String, position: Vector2, color: Color) -> void:
	draw_string(ThemeDB.fallback_font, position, value,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, color)
