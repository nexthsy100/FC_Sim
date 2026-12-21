@tool
class_name TouchChargeButton
extends "res://scripts/training3d/ui/touch_pad_base.gd"
## 슈팅 버튼. 시각 요소는 touch_charge_button.tscn의 자식 노드로 편집한다.
## 부모 ShootButton의 크기를 바꾸면 배경/게이지/문구가 함께 비례 조정된다.

signal pressed_down
signal released

const DESIGN_SIZE := 112.0

var power: float = 0.0
var caption: String = "슈팅"

@onready var button_background: TextureRect = get_node_or_null("ButtonBackground") as TextureRect
@onready var power_ring: TextureProgressBar = get_node_or_null("PowerRing") as TextureProgressBar
@onready var caption_label: Label = get_node_or_null("CaptionLabel") as Label
@onready var power_label: Label = get_node_or_null("PowerLabel") as Label

func _ready() -> void:
	_layout_visuals()
	_refresh_visuals()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_layout_visuals()

func _layout_visuals() -> void:
	if not is_node_ready():
		return

	var scale_x := size.x / DESIGN_SIZE
	var scale_y := size.y / DESIGN_SIZE
	var font_scale := minf(scale_x, scale_y)

	# 배경은 TextureRect의 stretch로 부모 크기에 맞춘다.
	if is_instance_valid(button_background):
		button_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		button_background.custom_minimum_size = Vector2.ZERO

	# TextureProgressBar는 텍스처의 원본 크기로 그려질 수 있으므로,
	# 노드 자체를 디자인 기준 크기(112px)로 유지하고 Control.scale로 확대/축소한다.
	# 원형 비율을 유지하며 버튼 정중앙에 배치한다.
	var ring_scale := minf(scale_x, scale_y)
	var ring_size := Vector2(DESIGN_SIZE, DESIGN_SIZE)
	if is_instance_valid(power_ring):
		power_ring.anchor_left = 0.0
		power_ring.anchor_top = 0.0
		power_ring.anchor_right = 0.0
		power_ring.anchor_bottom = 0.0
		power_ring.custom_minimum_size = Vector2.ZERO
		power_ring.size = ring_size
		power_ring.scale = Vector2.ONE * ring_scale
		power_ring.position = (size - ring_size * ring_scale) * 0.5
		power_ring.pivot_offset = Vector2.ZERO

	# 문구의 기존 112x112 기준 배치를 유지하면서 크기에 맞춰 비례 조정한다.
	if is_instance_valid(caption_label):
		caption_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		caption_label.offset_top = 28.0 * scale_y
		caption_label.offset_bottom = -48.0 * scale_y
		caption_label.add_theme_font_size_override("font_size", maxi(1, roundi(18.0 * font_scale)))

	if is_instance_valid(power_label):
		power_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		power_label.offset_top = 48.0 * scale_y
		power_label.offset_bottom = -20.0 * scale_y
		power_label.add_theme_font_size_override("font_size", maxi(1, roundi(10.0 * font_scale)))

func _has_point(point: Vector2) -> bool:
	return _circular_hit(point)

func set_power(value: float) -> void:
	value = clampf(value, 0.0, 100.0)
	if not is_equal_approx(power, value):
		power = value
		_refresh_visuals()

func _pad_down(_pos: Vector2) -> void:
	pressed_down.emit()
	_refresh_visuals()

func _pad_up() -> void:
	released.emit()
	_refresh_visuals()

func _refresh_visuals() -> void:
	if not is_node_ready():
		return
	var ratio := power / 100.0
	if is_instance_valid(power_ring):
		power_ring.value = power
		power_ring.tint_progress = Color(0.96, 0.92, 0.25, 0.98).lerp(Color(1.0, 0.45, 0.25, 0.98), clampf((ratio - 0.6) / 0.4, 0.0, 1.0))
	if is_instance_valid(button_background):
		button_background.modulate.a = 0.96 if is_pressed() else 0.76
	if is_instance_valid(caption_label):
		caption_label.text = caption
	if is_instance_valid(power_label):
		power_label.text = "%d" % int(round(power)) if is_pressed() else "꾹 눌러 충전"
