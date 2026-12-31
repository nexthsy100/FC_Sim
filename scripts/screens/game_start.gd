extends Control

const GAME_SETTINGS_SCENE = preload("res://scenes/game_settings.tscn")

@onready var continue_button: Button = $SafeArea/RootLayout/MainLayout/ActionButtons/ContinueButton
@onready var delete_button: Button = $SafeArea/RootLayout/MainLayout/ActionButtons/DeleteButton
@onready var settings_button: Button = $SafeArea/RootLayout/Header/SettingsButton
@onready var confirm_popup: Control = $ConfirmPopup

var _pending_popup_action := ""
var _pending_recovery_dialog: ConfirmationDialog

func _ready() -> void:
	continue_button.visible = CareerProfile.has_profile()
	delete_button.visible = CareerProfile.has_profile()
	continue_button.pressed.connect(_continue_career)
	delete_button.pressed.connect(_show_delete_confirmation)
	$SafeArea/RootLayout/MainLayout/ActionButtons/NewCareerButton.pressed.connect(_start_new_career)
	$SafeArea/RootLayout/MainLayout/ActionButtons/DebugButton.pressed.connect(_open_match_diagnostics)
	settings_button.pressed.connect(_show_settings)
	confirm_popup.connect("confirmed", _on_popup_confirmed)
	print("[CareerUI] GAME_START_READY has_profile=", CareerProfile.has_profile(),
		" pending_live_recovery=", FixtureMatchRunner.has_pending_live_recovery())
	if CareerProfile.has_profile() and FixtureMatchRunner.has_pending_live_recovery():
		call_deferred("_show_pending_live_recovery")

func _continue_career() -> void:
	if FixtureMatchRunner.has_pending_live_recovery():
		_show_pending_live_recovery()
		return
	if CareerProfile.has_profile():
		get_tree().call_deferred("change_scene_to_file", "res://scenes/career_lobby.tscn")
	else:
		continue_button.visible = false
		delete_button.visible = false


func _show_pending_live_recovery() -> void:
	if is_instance_valid(_pending_recovery_dialog) and _pending_recovery_dialog.visible:
		print("[CareerUI] PENDING_LIVE_RECOVERY_PROMPT_ALREADY_VISIBLE")
		return
	var pending := FixtureMatchRunner.get_pending_live_recovery()
	var fixture_id := str(pending.get("fixture_id", ""))
	var fixture := SeasonSchedule.get_fixture(fixture_id)
	if fixture_id.is_empty() or fixture.is_empty():
		push_error("[CareerUI] PENDING_LIVE_RECOVERY_FIXTURE_MISSING fixture_id=" + fixture_id)
		return
	SeasonSchedule.set_selected_fixture_id(fixture_id)
	delete_button.disabled = true
	$SafeArea/RootLayout/MainLayout/ActionButtons/NewCareerButton.disabled = true
	var dialog := ConfirmationDialog.new()
	_pending_recovery_dialog = dialog
	dialog.title = "미완료 경기 발견"
	dialog.dialog_text = "이전에 진행하던 경기가 완료되지 않았습니다.\n선수의 위치와 행동은 복원하지 않고, 저장된 경기 구성(대진·선수 명단·전술·설정)으로 새 시드를 발급해 처음부터 다시 시작합니다.\n경기를 포기하면 내 소속팀 기준 1:3 패배로 기록됩니다."
	dialog.get_ok_button().text = "경기 계속 진행"
	dialog.get_cancel_button().text = "나중에"
	dialog.add_button("경기 포기하기", true, "forfeit")
	dialog.confirmed.connect(_on_pending_recovery_continue.bind(dialog))
	dialog.custom_action.connect(_on_pending_recovery_custom_action.bind(dialog))
	dialog.canceled.connect(_on_pending_recovery_deferred.bind(dialog))
	add_child(dialog)
	dialog.popup_centered(Vector2i(680, 300))
	print("[CareerUI] PENDING_LIVE_RECOVERY_PROMPT fixture_id=", fixture_id,
		" lineup_players=", (pending.get("starting_player_ids", []) as Array).size(),
		" fresh_seed_on_continue=true")


func _on_pending_recovery_continue(dialog: ConfirmationDialog) -> void:
	if _pending_recovery_dialog == dialog:
		_pending_recovery_dialog = null
	if is_instance_valid(dialog):
		dialog.queue_free()
	FixtureMatchRunner.set_pending_recovery_action("continue")
	var pending := FixtureMatchRunner.get_pending_live_recovery()
	SeasonSchedule.set_selected_fixture_id(str(pending.get("fixture_id", "")))
	get_tree().call_deferred("change_scene_to_file", "res://scenes/match_start.tscn")


func _on_pending_recovery_custom_action(action: String, dialog: ConfirmationDialog) -> void:
	if action != "forfeit":
		return
	if _pending_recovery_dialog == dialog:
		_pending_recovery_dialog = null
	if is_instance_valid(dialog):
		dialog.queue_free()
	var pending := FixtureMatchRunner.get_pending_live_recovery()
	var fixture_id := str(pending.get("fixture_id", ""))
	var result := FixtureMatchRunner.forfeit_pending_live_fixture(fixture_id)
	if not bool(result.get("success", false)):
		push_error("[CareerUI] PENDING_LIVE_FORFEIT_FAILED " + str(result.get("error", "unknown")))
		call_deferred("_show_pending_live_recovery")
		return
	var saved_result: Dictionary = result.get("result", {})
	print("[CareerUI] PENDING_LIVE_FORFEIT_SAVED fixture_id=", fixture_id,
		" score=", int(saved_result.get("home_score", 0)), "-",
		int(saved_result.get("away_score", 0)))
	get_tree().call_deferred("change_scene_to_file", "res://scenes/career_lobby.tscn")


func _on_pending_recovery_deferred(dialog: ConfirmationDialog) -> void:
	if _pending_recovery_dialog == dialog:
		_pending_recovery_dialog = null
	if is_instance_valid(dialog):
		dialog.queue_free()
	print("[CareerUI] PENDING_LIVE_RECOVERY_DEFERRED")


func _start_new_career() -> void:
	get_tree().call_deferred("change_scene_to_file", "res://scenes/player_creation.tscn")

func _open_match_diagnostics() -> void:
	get_tree().call_deferred("change_scene_to_file", "res://scenes/main.tscn")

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
