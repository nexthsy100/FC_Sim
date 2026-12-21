class_name TouchJoystick
extends "res://scripts/training3d/ui/touch_pad_base.gd"
## 이동용 가상 조이스틱. 손가락을 떼면 0 벡터로 돌아간다.

signal moved(vector: Vector2)

const DEAD_ZONE := 0.12

var vector: Vector2 = Vector2.ZERO

func _has_point(point: Vector2) -> bool:
	return _circular_hit(point)

func _pad_down(pos: Vector2) -> void:
	_update(pos)

func _pad_move(pos: Vector2, _relative: Vector2) -> void:
	_update(pos)

func _pad_up() -> void:
	vector = Vector2.ZERO
	moved.emit(vector)
	queue_redraw()

func _update(pos: Vector2) -> void:
	var radius := minf(size.x, size.y) * 0.5
	var raw := (pos - size * 0.5) / (radius * 0.72)
	raw = raw.limit_length(1.0)
	if raw.length() < DEAD_ZONE:
		raw = Vector2.ZERO
	vector = raw
	moved.emit(vector)
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5
	draw_circle(center, radius - 3.0, Color(0.03, 0.07, 0.09, 0.38))
	draw_arc(center, radius - 3.0, 0.0, TAU, 64, Color(1, 1, 1, 0.45), 4.0, true)
	var guide := Color(1, 1, 1, 0.22)
	draw_line(center + Vector2(-radius * 0.62, 0), center + Vector2(radius * 0.62, 0), guide, 3.0)
	draw_line(center + Vector2(0, -radius * 0.62), center + Vector2(0, radius * 0.62), guide, 3.0)
	var knob := center + vector * radius * 0.52
	var active := is_pressed()
	draw_circle(knob, radius * 0.34, Color(0.55, 0.75, 0.65, 0.95 if active else 0.62))
	draw_arc(knob, radius * 0.34, 0.0, TAU, 40, Color(0.95, 1.0, 0.97, 0.9), 4.0, true)
