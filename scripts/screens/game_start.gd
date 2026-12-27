extends Control

const GAME_SETTINGS_SCENE = preload("res://scenes/game_settings.tscn")

@onready var continue_button: Button = $SafeArea/RootLayout/MainLayout/ActionButtons/ContinueButton
@onready var delete_button: Button = $SafeArea/RootLayout/MainLayout/ActionButtons/DeleteButton
@onready var settings_button: Button = $SafeArea/RootLayout/Header/SettingsButton
@onready var confirm_popup: Control = $ConfirmPopup

var _pending_popup_action := ""

func _ready() -> void:
	continue_button.visible = CareerProfile.has_profile()
	delete_button.visible = CareerProfile.has_profile()
	continue_button.pressed.connect(_continue_career)
	delete_button.pressed.connect(_show_delete_confirmation)
	$SafeArea/RootLayout/MainLayout/ActionButtons/NewCareerButton.pressed.connect(_start_new_career)
	$SafeArea/RootLayout/MainLayout/ActionButtons/DebugButton.pressed.connect(_open_match_diagnostics)
	settings_button.pressed.connect(_show_settings)
	confirm_popup.connect("confirmed", _on_popup_confirmed)
	print("[CareerUI] GAME_START_READY has_profile=", CareerProfile.has_profile())

func _continue_career() -> void:
	if CareerProfile.has_profile():
		get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
	else:
		continue_button.visible = false
		delete_button.visible = false

func _start_new_career() -> void:
	get_tree().change_scene_to_file("res://scenes/player_creation.tscn")

func _open_match_diagnostics() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")

func _show_delete_confirmation() -> void:
	_pending_popup_action = "delete_career"
	confirm_popup.call(
		"show_popup",
		"커리어 삭제",
		"저장된 커리어 프로필을 삭제할까요?",
		"삭제",
		"취소",
		true,
		true
	)

func _show_settings() -> void:
	var popup := GAME_SETTINGS_SCENE.instantiate() as PopupPanel
	if popup == null:
		push_error("[CareerUI] GAME_SETTINGS_POPUP_INSTANTIATE_FAILED")
		return
	popup.set("balance_editable", true)
	add_child(popup)
	popup.popup_centered(Vector2i(920, 1600))
	print("[CareerUI] SHARED_SETTINGS_POPUP_OPEN balance_editable=true")

func _on_popup_confirmed() -> void:
	if _pending_popup_action != "delete_career":
		return
	_pending_popup_action = ""
	if CareerProfile.delete_profile():
		get_tree().reload_current_scene()
	else:
		push_error("[CareerUI] " + CareerProfile.load_error)
