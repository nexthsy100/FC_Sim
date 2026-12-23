extends Control

const TEXT_COLOR := Color("#F3F5F2")
const MUTED_COLOR := Color("#AAB8B5")
const GOLD_COLOR := Color("#D8B76A")
# Compatibility alias used by imported FC training screens.
const GOLD := GOLD_COLOR

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	build_screen()

func build_screen() -> void:
	pass

func make_root() -> VBoxContainer:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 14)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 92)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	margin.add_child(root)
	return root

func add_title(parent: Node, title: String, subtitle: String = "") -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 30)
	heading.add_theme_color_override("font_color", TEXT_COLOR)
	box.add_child(heading)
	if not subtitle.is_empty():
		var sub := Label.new()
		sub.text = subtitle
		sub.add_theme_font_size_override("font_size", 16)
		sub.add_theme_color_override("font_color", MUTED_COLOR)
		box.add_child(sub)

func add_label(parent: Node, value: String, size: int = 20, color: Color = TEXT_COLOR) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func add_button(parent: Node, caption: String, callback: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(0, 64)
	button.add_theme_font_size_override("font_size", 18)
	button.add_theme_color_override("font_color", TEXT_COLOR if not primary else Color("#102027"))
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func request_training_abandon() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "훈련 포기"
	dialog.dialog_text = "훈련을 포기하면 훈련 포인트 5P를 사용합니다. 커리어 홈으로 돌아갈까요?"
	dialog.ok_button_text = "포기하기"
	dialog.cancel_button_text = "계속 훈련"
	add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		var result: Dictionary = GameState.consume_training_points(5)
		dialog.queue_free()
		if bool(result.get("success", false)):
			SceneRouter.go("res://scenes/career_lobby.tscn")
	)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()
