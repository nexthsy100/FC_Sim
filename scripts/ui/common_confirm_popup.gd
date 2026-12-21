extends Control

signal confirmed
signal cancelled

@onready var _title: Label = $Center/Panel/Content/Title
@onready var _message: Label = $Center/Panel/Content/Message
@onready var _cancel_button: Button = $Center/Panel/Content/Actions/CancelButton
@onready var _confirm_button: Button = $Center/Panel/Content/Actions/ConfirmButton
@onready var _danger_confirm_button: Button = $Center/Panel/Content/Actions/DangerConfirmButton

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cancel_button.pressed.connect(_on_cancel_pressed)
	_confirm_button.pressed.connect(_on_confirm_pressed)
	_danger_confirm_button.pressed.connect(_on_confirm_pressed)

func show_popup(
	title_text: String,
	message_text: String,
	confirm_text: String = "확인",
	cancel_text: String = "취소",
	show_cancel: bool = true,
	danger_action: bool = false
) -> void:
	_title.text = title_text
	_message.text = message_text
	_cancel_button.text = cancel_text
	_cancel_button.visible = show_cancel
	_confirm_button.visible = not danger_action
	_danger_confirm_button.visible = danger_action
	if danger_action:
		_danger_confirm_button.text = confirm_text
	else:
		_confirm_button.text = confirm_text
	visible = true

func _on_confirm_pressed() -> void:
	visible = false
	confirmed.emit()

func _on_cancel_pressed() -> void:
	visible = false
	cancelled.emit()
