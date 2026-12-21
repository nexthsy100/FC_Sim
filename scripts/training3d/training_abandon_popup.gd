class_name TrainingAbandonPopup
extends Control

signal confirmed
signal cancelled

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$CenterContainer/PanelContainer/VBoxContainer/Actions/CancelButton.pressed.connect(_on_cancel_pressed)
	$CenterContainer/PanelContainer/VBoxContainer/Actions/ConfirmButton.pressed.connect(_on_confirm_pressed)
	$Backdrop.gui_input.connect(_on_backdrop_input)

func _on_cancel_pressed() -> void:
	cancelled.emit()

func _on_confirm_pressed() -> void:
	confirmed.emit()

func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		cancelled.emit()
	elif event is InputEventScreenTouch and event.pressed:
		cancelled.emit()
