extends Node


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load("user://game_audio.cfg") != OK:
		return
	var volume := clampf(float(config.get_value("audio", "master_volume", 1.0)), 0.0, 1.0)
	var muted := bool(config.get_value("audio", "master_muted", false))
	AudioServer.set_bus_volume_linear(0, volume)
	AudioServer.set_bus_mute(0, muted)
	print("[AudioSettings] AUDIO_PREFERENCES_APPLIED volume=%.2f muted=%s" % [volume, str(muted)])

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
