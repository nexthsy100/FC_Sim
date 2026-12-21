extends Node

func hide_settings_button() -> void:
	pass

func install_settings_button() -> void:
	pass

func open_settings(_target: Control = null) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "설정"
	dialog.dialog_text = "훈련 화면 설정"
	dialog.ok_button_text = "확인"
	get_tree().root.add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.popup_centered()
