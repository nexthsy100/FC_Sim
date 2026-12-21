@tool
class_name TouchAimPad
extends "res://scripts/training3d/ui/touch_pad_base.gd"
## 조준 패드. 시각 요소는 touch_aim_pad.tscn의 TextureRect/Label 노드로 편집한다.

signal aim_changed(angle: float)

const DESIGN_SIZE := 124.0
const DESIGN_CIRCLE_SIZE := 70.0
const DESIGN_LABEL_STRIP := 54.0
const DEAD_RADIUS := 0.16

var angle: float = 0.0
var label_text: String = "조준 정면"

@onready var pad_background: TextureRect = get_node_or_null("PadBackground") as TextureRect
@onready var direction_needle: TextureRect = get_node_or_null("DirectionNeedle") as TextureRect
@onready var direction_label: Label = get_node_or_null("DirectionLabel") as Label

func _ready() -> void:
	_layout_visuals()
	_refresh_visuals()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_layout_visuals()
		_refresh_visuals()

func _layout_visuals() -> void:
	if not is_node_ready():
		return
	var scale_factor := minf(size.x / DESIGN_SIZE, size.y / DESIGN_SIZE)
	var circle_size := DESIGN_CIRCLE_SIZE * scale_factor
	var circle_top := (size.y - DESIGN_LABEL_STRIP * scale_factor - circle_size) * 0.5
	for visual in [pad_background, direction_needle]:
		if not is_instance_valid(visual):
			continue
		visual.anchor_left = 0.0
		visual.anchor_top = 0.0
		visual.anchor_right = 0.0
		visual.anchor_bottom = 0.0
		visual.position = Vector2((size.x - circle_size) * 0.5, circle_top)
		visual.size = Vector2.ONE * circle_size
	if is_instance_valid(direction_needle):
		direction_needle.pivot_offset = direction_needle.size * 0.5
	if is_instance_valid(direction_label):
		direction_label.anchor_left = 0.0
		direction_label.anchor_top = 0.0
		direction_label.anchor_right = 0.0
		direction_label.anchor_bottom = 0.0
		direction_label.position = Vector2(0.0, size.y - 49.0 * scale_factor)
		direction_label.size = Vector2(size.x, 44.0 * scale_factor)
		direction_label.add_theme_font_size_override("font_size", maxi(1, roundi(13.0 * scale_factor)))

func is_dragging() -> bool:
	return is_pressed()

func set_angle(value: float) -> void:
	value = wrapf(value, -PI, PI)
	if is_pressed() or is_equal_approx(value, angle):
		return
	angle = value
	label_text = describe(angle)
	_refresh_visuals()

static func describe(radians: float) -> String:
	var degrees := roundi(rad_to_deg(radians))
	if absi(degrees) < 2:
		return "조준 정면"
	if absi(degrees) >= 178:
		return "조준 정반대"
	return "조준 %s %d°" % ["왼쪽" if degrees < 0 else "오른쪽", absi(degrees)]

func _pad_down(pos: Vector2) -> void:
	_update(pos)

func _pad_move(pos: Vector2, _relative: Vector2) -> void:
	_update(pos)

func _pad_up() -> void:
	_refresh_visuals()

func _circle_center() -> Vector2:
	var label_strip := DESIGN_LABEL_STRIP * minf(size.x / DESIGN_SIZE, size.y / DESIGN_SIZE)
	return Vector2(size.x * 0.5, (size.y - label_strip) * 0.5)

func _circle_radius() -> float:
	var label_strip := DESIGN_LABEL_STRIP * minf(size.x / DESIGN_SIZE, size.y / DESIGN_SIZE)
	return minf(size.x, size.y - label_strip) * 0.5

func _update(pos: Vector2) -> void:
	var offset := pos - _circle_center()
	if offset.length() < _circle_radius() * DEAD_RADIUS:
		return
	angle = atan2(offset.x, -offset.y)
	label_text = describe(angle)
	aim_changed.emit(angle)
	_refresh_visuals()

func _refresh_visuals() -> void:
	if not is_node_ready():
		return
	if is_instance_valid(direction_needle):
		direction_needle.rotation = angle
	if is_instance_valid(direction_label):
		direction_label.text = label_text
