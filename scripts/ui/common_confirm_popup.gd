extends Control

signal confirmed
signal cancelled

@onready var _title: Label = $Center/Panel/Content/Title
@onready var _message: Label = $Center/Panel/Content/Message
@onready var _cancel_button: Button = $Center/Panel/Content/Actions/CancelButton
@onready var _confirm_button: Button = $Center/Panel/Content/Actions/ConfirmButton

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cancel_button.pressed.connect(_on_cancel_pressed)
	_confirm_button.pressed.connect(_on_confirm_pressed)

func show_popup(
	title_text: String,
	message_text: String,
	confirm_text: String = "확인",
	cancel_text: String = "취소",
	show_cancel: bool = true,
	danger_action: bool = true
) -> void:
	_title.text = title_text
	_message.text = message_text
	_confirm_button.text = confirm_text
	_cancel_button.text = cancel_text
	_cancel_button.visible = show_cancel
	_confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	visible = true

func _on_confirm_pressed() -> void:
	visible = false
	confirmed.emit()

func _on_cancel_pressed() -> void:
	visible = false
	cancelled.emit()
