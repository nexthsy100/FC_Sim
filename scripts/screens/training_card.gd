extends PanelContainer
class_name TrainingCard

signal training_requested(training_name: String, scene_path: String)

@onready var name_label: Label = $Column/HeaderRow/NameLabel
@onready var completed_label: Label = $Column/HeaderRow/CompletedLabel
@onready var description_label: Label = $Column/DescriptionLabel
@onready var action_button: Button = $Column/ActionButton

var _training_name := ""
var _scene_path := ""

func configure(item: Dictionary, cycle: Dictionary) -> void:
	_training_name = str(item.get("name", ""))
	_scene_path = str(item.get("scene", ""))
	name_label.text = _training_name
	description_label.text = str(item.get("description", ""))
	var used_names: Array = cycle.get("used_names", [])
	completed_label.visible = used_names.has(_training_name)
	var availability: Dictionary = GameState.can_train(_training_name)
	var can_start := bool(availability.get("success", false))
	action_button.text = "3D 훈련 시작" if can_start else str(availability.get("reason", "훈련 불가"))
	action_button.disabled = not can_start
	if not action_button.pressed.is_connected(_on_action_pressed):
		action_button.pressed.connect(_on_action_pressed)

func _on_action_pressed() -> void:
	training_requested.emit(_training_name, _scene_path)
