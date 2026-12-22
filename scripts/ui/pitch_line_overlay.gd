@tool
extends Control
## Open Football field markings and coordinate diagnostics.
## Geometry source: vendor/open-football/src/match/src/scene/pitch.rs + scene/field.rs

const LENGTH_M := 105.0
const WIDTH_M := 68.125
const HALF_LENGTH_M := 52.5
const HALF_WIDTH_M := 34.0625
const PENALTY_DEPTH_M := 16.5
const PENALTY_WIDTH_M := 40.32
const GOAL_AREA_DEPTH_M := 5.5
const GOAL_AREA_WIDTH_M := 18.32
const PENALTY_SPOT_M := 11.0
const CENTRE_RADIUS_M := 9.15
const CORNER_RADIUS_M := 1.0
const GOAL_HALF_WIDTH_M := 3.625
const NET_DEPTH_M := 1.9

@export var portrait_orientation: bool = true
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
	var r := _fitted_pitch_rect()
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var line_color := Color(1.0, 1.0, 1.0, 0.98)
	var goal_color := Color(1.0, 0.25, 0.18, 1.0)
	var debug_color := Color(0.15, 0.95, 1.0, 0.65)
	# Open Football markings() uses a 105 x 68.125 m field centred at origin.
	_draw_pitch_line(r, Vector2(-HALF_LENGTH_M, -HALF_WIDTH_M), Vector2(HALF_LENGTH_M, -HALF_WIDTH_M), line_color, 2.0)
	_draw_pitch_line(r, Vector2(-HALF_LENGTH_M, HALF_WIDTH_M), Vector2(HALF_LENGTH_M, HALF_WIDTH_M), line_color, 2.0)
	_draw_pitch_line(r, Vector2(0.0, -HALF_WIDTH_M), Vector2(0.0, HALF_WIDTH_M), line_color, 2.0)
	_draw_circle(r, Vector2.ZERO, CENTRE_RADIUS_M, line_color, 2.0)
	_draw_spot(r, Vector2.ZERO, line_color)
	for side in [-1.0, 1.0]:
		var goal_line: float = side * HALF_LENGTH_M
		# Goal line is the end segment of the outer rectangle in Open Football.
		_draw_pitch_line(r, Vector2(goal_line, -HALF_WIDTH_M), Vector2(goal_line, HALF_WIDTH_M), goal_color, 3.0)
		_draw_box(r, goal_line - side * PENALTY_DEPTH_M * 0.5, 0.0, PENALTY_DEPTH_M, PENALTY_WIDTH_M, line_color)
		_draw_box(r, goal_line - side * GOAL_AREA_DEPTH_M * 0.5, 0.0, GOAL_AREA_DEPTH_M, GOAL_AREA_WIDTH_M, line_color)
		_draw_spot(r, Vector2(goal_line - side * PENALTY_SPOT_M, 0.0), line_color)
		# Penalty arc: exact centre/radius and tangent intersection used by markings().
		var spot := Vector2(goal_line - side * PENALTY_SPOT_M, 0.0)
		var reach := PENALTY_DEPTH_M - PENALTY_SPOT_M
		var half_sweep := acos(clampf(reach / CENTRE_RADIUS_M, -1.0, 1.0))
		var facing := PI if side > 0.0 else 0.0
		_draw_arc_world(r, spot, CENTRE_RADIUS_M, facing - half_sweep, facing + half_sweep, line_color, 2.0)
		for touchline in [-1.0, 1.0]:
			var corner := Vector2(goal_line, touchline * HALF_WIDTH_M)
			var from_angle: float = -touchline * PI * 0.5
			var to_angle: float = -touchline * PI if side > 0.0 else 0.0
			_draw_arc_world(r, corner, CORNER_RADIUS_M, from_angle, to_angle, line_color, 2.0)
		# Top-down goal frame/net footprint, using physics goal width and scene net depth.
		var post_a := Vector2(goal_line, -GOAL_HALF_WIDTH_M)
		var post_b := Vector2(goal_line, GOAL_HALF_WIDTH_M)
		var back_x: float = goal_line + side * NET_DEPTH_M
		_draw_pitch_line(r, post_a, post_b, goal_color, 4.0)
		_draw_pitch_line(r, post_a, Vector2(back_x, -GOAL_HALF_WIDTH_M), goal_color, 2.0)
		_draw_pitch_line(r, post_b, Vector2(back_x, GOAL_HALF_WIDTH_M), goal_color, 2.0)
		_draw_pitch_line(r, Vector2(back_x, -GOAL_HALF_WIDTH_M), Vector2(back_x, GOAL_HALF_WIDTH_M), goal_color, 2.0)
	if show_coordinate_labels:
		if portrait_orientation:
			for x_unit in range(0, 841, 105):
				var y: float = r.position.y + float(x_unit) / 840.0 * r.size.y
				_draw_label("X=%d" % x_unit, Vector2(r.position.x + 3.0, clampf(y - 3.0, r.position.y + 11.0, r.end.y - 3.0)), debug_color)
			for y_unit in [0.0, 68.125, 136.25, 204.375, 272.5, 340.625, 408.75, 476.875, 545.0]:
				var x: float = r.position.x + float(y_unit) / 545.0 * r.size.x
				_draw_label("Y=%.1f" % y_unit, Vector2(clampf(x + 3.0, r.position.x + 2.0, r.end.x - 50.0), r.position.y + 14.0), debug_color)
		else:
			for x_unit in range(0, 841, 105):
				var x: float = r.position.x + float(x_unit) / 840.0 * r.size.x
				_draw_label("X=%d" % x_unit, Vector2(clampf(x + 3.0, r.position.x + 2.0, r.end.x - 48.0), r.position.y + 14.0), debug_color)
			for y_unit in [0.0, 68.125, 136.25, 204.375, 272.5, 340.625, 408.75, 476.875, 545.0]:
				var y: float = r.position.y + float(y_unit) / 545.0 * r.size.y
				_draw_label("Y=%.1f" % y_unit, Vector2(r.position.x + 3.0, clampf(y - 3.0, r.position.y + 11.0, r.end.y - 3.0)), debug_color)
		_draw_label("OPEN FOOTBALL | 840 x 545 units | 105 x 68.125 m", Vector2(r.position.x + 4.0, r.end.y - 5.0), Color(1.0, 0.78, 0.18, 1.0))

func _fitted_pitch_rect() -> Rect2:
	var target_ratio := WIDTH_M / LENGTH_M if portrait_orientation else LENGTH_M / WIDTH_M
	var fitted := size
	if size.x <= 0.0 or size.y <= 0.0:
		return Rect2()
	if size.x / size.y > target_ratio:
		fitted.x = size.y * target_ratio
	else:
		fitted.y = size.x / target_ratio
	return Rect2((size - fitted) * 0.5, fitted)

func _world_to_screen(r: Rect2, point: Vector2) -> Vector2:
	if portrait_orientation:
		# Portrait board: native X/length is screen Y; native Y/width is screen X.
		return Vector2(
			r.position.x + (point.y + HALF_WIDTH_M) / WIDTH_M * r.size.x,
			r.position.y + (point.x + HALF_LENGTH_M) / LENGTH_M * r.size.y
		)
	# Match playback: native X/length is horizontal and native Y/width is vertical.
	return Vector2(
		r.position.x + (point.x + HALF_LENGTH_M) / LENGTH_M * r.size.x,
		r.position.y + (point.y + HALF_WIDTH_M) / WIDTH_M * r.size.y
	)

func _draw_pitch_line(r: Rect2, a: Vector2, b: Vector2, color: Color, width: float) -> void:
	draw_line(_world_to_screen(r, a), _world_to_screen(r, b), color, width, true)

func _draw_box(r: Rect2, centre_x: float, centre_y: float, depth: float, width: float, color: Color) -> void:
	var x0 := centre_x - depth * 0.5
	var x1 := centre_x + depth * 0.5
	var y0 := centre_y - width * 0.5
	var y1 := centre_y + width * 0.5
	_draw_pitch_line(r, Vector2(x0, y0), Vector2(x1, y0), color, 2.0)
	_draw_pitch_line(r, Vector2(x1, y0), Vector2(x1, y1), color, 2.0)
	_draw_pitch_line(r, Vector2(x1, y1), Vector2(x0, y1), color, 2.0)
	_draw_pitch_line(r, Vector2(x0, y1), Vector2(x0, y0), color, 2.0)

func _draw_circle(r: Rect2, centre: Vector2, radius: float, color: Color, width: float) -> void:
	_draw_arc_world(r, centre, radius, 0.0, TAU, color, width)

func _draw_arc_world(r: Rect2, centre: Vector2, radius: float, from_angle: float, to_angle: float, color: Color, width: float) -> void:
	var steps := maxi(12, int(ceil(absf(to_angle - from_angle) * 24.0)))
	var previous := centre + Vector2(cos(from_angle), sin(from_angle)) * radius
	for i in range(1, steps + 1):
		var angle := lerpf(from_angle, to_angle, float(i) / float(steps))
		var point := centre + Vector2(cos(angle), sin(angle)) * radius
		_draw_pitch_line(r, previous, point, color, width)
		previous = point

func _draw_spot(r: Rect2, point: Vector2, color: Color) -> void:
	draw_circle(_world_to_screen(r, point), 2.2, color)

func _draw_label(value: String, position: Vector2, color: Color) -> void:
	draw_string(ThemeDB.fallback_font, position, value, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, color)
