@tool
class_name DribblingActionPrompt
extends Control
## 드리블 훈련에서 사용하는 원형 리듬 액션 UI 컴포넌트.

signal action_pressed

@export var target_radius: float = 95.0
@export var start_radius: float = 215.0
@export var end_radius: float = 21.0

@onready var action_button: Button = $CircularRhythmButton
var progress: float = 0.0
var button_style_boxes: Array[StyleBoxFlat] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	action_button.pressed.connect(_on_button_pressed)
	_apply_button_style()

func set_action_label(_label_text: String) -> void:
	# 액션 종류 설명은 화면에 표시하지 않고 원형 탭 버튼만 노출한다.
	action_button.text = "TAP"

func set_progress(value: float) -> void:
	progress = clampf(value, 0.0, 1.0)
	_update_button_glow()
	queue_redraw()

func set_prompt_visible(value: bool) -> void:
	visible = value
	if not value:
		_update_button_glow()

func _update_button_glow() -> void:
	if not is_instance_valid(action_button):
		return
	var moving_radius := lerpf(start_radius, end_radius, progress)
	# 기준 원에 가까워질수록 버튼 테두리와 외곽 광원이 점점 강해진다.
	var distance_to_target := absf(moving_radius - target_radius)
	var glow_strength := 1.0 - clampf(distance_to_target / 85.0, 0.0, 1.0)
	for style in button_style_boxes:
		style.shadow_size = roundi(24.0 * glow_strength)
		style.shadow_color = Color(0.18, 0.78, 1.0, 0.88 * glow_strength)
		style.border_color = Color(0.35, 0.78, 1.0, 1.0).lerp(Color(0.45, 1.0, 0.82, 1.0), glow_strength)
		style.bg_color = Color(0.055, 0.12, 0.19, 0.96).lerp(Color(0.08, 0.28, 0.30, 1.0), glow_strength * 0.7)

func _draw() -> void:
	var center := size * 0.5
	var moving_radius := lerpf(start_radius, end_radius, progress)
	draw_arc(center, target_radius, 0.0, TAU, 128, Color(1.0, 1.0, 1.0, 0.95), 8.0, true)
	var ring_color := Color(1.0, 0.82, 0.22, 1.0)
	if absf(moving_radius - target_radius) < 20.0:
		ring_color = Color(0.35, 1.0, 0.62, 1.0)
	draw_arc(center, moving_radius, 0.0, TAU, 128, ring_color, 11.0, true)

func _apply_button_style() -> void:
	for style_name in ["normal", "hover", "pressed", "focus", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.055, 0.12, 0.19, 0.96)
		style.border_color = Color(0.35, 0.78, 1.0, 1.0)
		style.set_border_width_all(5)
		style.set_corner_radius_all(130)
		style.shadow_size = 0
		style.shadow_offset = Vector2.ZERO
		button_style_boxes.append(style)
		style.content_margin_left = 20.0
		style.content_margin_right = 20.0
		style.content_margin_top = 20.0
		style.content_margin_bottom = 20.0
		action_button.add_theme_stylebox_override(style_name, style)
	action_button.add_theme_font_size_override("font_size", 24)
	action_button.add_theme_color_override("font_color", Color.WHITE)

func _on_button_pressed() -> void:
	action_pressed.emit()
