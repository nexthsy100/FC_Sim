@tool
class_name TouchImpactPad
extends "res://scripts/training3d/ui/touch_pad_base.gd"
## 공 접촉점 패드. 시각 요소는 touch_impact_pad.tscn의 자식 노드로 편집한다.

signal contact_changed(x: float, y: float)

var contact: Vector2 = Vector2(0.65, -0.20)
## 공 화면 좌표에서 패드를 얼마나 이동할지 조정한다. 훈련별 UI 씬 인스펙터에서 편집 가능.
@export var ball_follow_offset: Vector2 = Vector2.ZERO

@onready var pad_background: TextureRect = get_node_or_null("PadBackground") as TextureRect
@onready var contact_marker: TextureRect = get_node_or_null("ContactMarker") as TextureRect

func _ready() -> void:
	_refresh_visuals()

func is_dragging() -> bool:
	return is_pressed()

func set_contact(value: Vector2) -> void:
	if is_pressed() or value.is_equal_approx(contact):
		return
	contact = value.limit_length(1.0)
	_refresh_visuals()

func _circle_center() -> Vector2:
	return size * 0.5

func _circle_radius() -> float:
	# PadBackground가 ImpactPad 전체 영역에 맞춰 표시되므로 터치 판정도 같은 원형 영역을 사용한다.
	return minf(size.x, size.y) * 0.5

func _pad_down(pos: Vector2) -> void:
	_update(pos)

func _pad_move(pos: Vector2, _relative: Vector2) -> void:
	_update(pos)

func _pad_up() -> void:
	_refresh_visuals()

func _update(pos: Vector2) -> void:
	var v := (pos - _circle_center()) / (_circle_radius() * 0.9)
	contact = v.limit_length(1.0)
	contact_changed.emit(contact.x, contact.y)
	_refresh_visuals()

func _refresh_visuals() -> void:
	if not is_node_ready():
		return
	var hit := _circle_center() + contact * _circle_radius() * 0.9
	if is_instance_valid(contact_marker):
		contact_marker.position = hit - contact_marker.size * 0.5
		contact_marker.modulate.a = 1.0 if is_pressed() else 0.82
	queue_redraw()
