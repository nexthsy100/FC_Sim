extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

var continue_button: Button
var delete_button: Button

func _ready() -> void:
	_build_screen()

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.START_BACKGROUND)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	var layout := VBoxContainer.new()
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_theme_constant_override("separation", 16)
	margin.add_child(layout)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(spacer)
	var title := Label.new()
	title.text = "FC_SIM"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 58)
	layout.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "DREAM · CHALLENGE · VICTORY  |  K LEAGUE 2027"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color("#9fb4c8"))
	layout.add_child(subtitle)
	var gap := Control.new()
	gap.custom_minimum_size.y = 38
	layout.add_child(gap)
	continue_button = _make_button("이어하기")
	continue_button.visible = CareerProfile.has_profile()
	continue_button.pressed.connect(_continue_career)
	layout.add_child(continue_button)
	var new_button := _make_button("새 커리어 시작")
	new_button.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/player_creation.tscn"))
	layout.add_child(new_button)
	delete_button = _make_button("커리어 삭제")
	delete_button.visible = CareerProfile.has_profile()
	delete_button.pressed.connect(_delete_career)
	layout.add_child(delete_button)
	var debug_button := _make_button("경기 엔진 진단")
	debug_button.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main.tscn"))
	layout.add_child(debug_button)
	var footer := Label.new()
	footer.text = "2027 K리그 · 28개 구단 · 선수 DB 679명"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_color_override("font_color", Color("#71869a"))
	layout.add_child(footer)
	var bottom := Control.new()
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(bottom)
	print("[CareerUI] GAME_START_READY has_profile=", CareerProfile.has_profile())

func _make_button(label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(360, 58)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 22)
	VISUAL_THEME.style_start_button(button)
	return button

func _continue_career() -> void:
	if CareerProfile.has_profile():
		get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
	else:
		continue_button.visible = false
		delete_button.visible = false

func _delete_career() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "커리어 삭제"
	dialog.dialog_text = "저장된 커리어 프로필을 삭제할까요?"
	add_child(dialog)
	dialog.confirmed.connect(func():
		if CareerProfile.delete_profile():
			get_tree().reload_current_scene()
		else:
			push_error("[CareerUI] " + CareerProfile.load_error)
		dialog.queue_free()
	)
	dialog.canceled.connect(func(): dialog.queue_free())
	dialog.popup_centered()
