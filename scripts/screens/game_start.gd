extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

var continue_button: Button
var delete_button: Button

func _ready() -> void:
	_build_screen()
	VISUAL_THEME.apply_screen_chrome(self, Callable(), false)

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.START_BACKGROUND)
	var outer := MarginContainer.new()
	outer.name = "OuterMargin"
	outer.anchor_left = 0.025
	outer.anchor_top = 0.015
	outer.anchor_right = 0.975
	outer.anchor_bottom = 0.985
	add_child(outer)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	outer.add_child(root)

	var start_layout := VBoxContainer.new()
	start_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	start_layout.add_theme_constant_override("separation", 16)
	start_layout.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(start_layout)

	var top_spacer := Control.new()
	top_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	start_layout.add_child(top_spacer)

	var logo_panel := VBoxContainer.new()
	logo_panel.add_theme_constant_override("separation", 10)
	start_layout.add_child(logo_panel)

	var logo := Label.new()
	logo.text = "WORLD\nSTRIKER"
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	logo.add_theme_font_size_override("font_size", 58)
	logo.add_theme_color_override("font_color", Color("#ffffff"))
	logo.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	logo.add_theme_constant_override("shadow_offset_x", 2)
	logo.add_theme_constant_override("shadow_offset_y", 3)
	logo_panel.add_child(logo)

	var tagline := Label.new()
	tagline.text = "DREAM · CHALLENGE · VICTORY"
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.add_theme_font_size_override("font_size", 17)
	tagline.add_theme_color_override("font_color", Color("#e4edf5"))
	logo_panel.add_child(tagline)

	var action_buttons := VBoxContainer.new()
	action_buttons.add_theme_constant_override("separation", 10)
	action_buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_layout.add_child(action_buttons)

	continue_button = _make_button("이어하기", 30, 64)
	continue_button.visible = CareerProfile.has_profile()
	continue_button.pressed.connect(_continue_career)
	action_buttons.add_child(continue_button)

	delete_button = _make_button("커리어 삭제", 30, 58)
	delete_button.visible = CareerProfile.has_profile()
	delete_button.pressed.connect(_delete_career)
	action_buttons.add_child(delete_button)

	var new_button := _make_button("새 커리어 시작", 30, 64)
	new_button.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/player_creation.tscn"))
	action_buttons.add_child(new_button)

	var debug_button := _make_button("경기 엔진 진단", 25, 58)
	debug_button.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main.tscn"))
	action_buttons.add_child(debug_button)

	var bottom_spacer := Control.new()
	bottom_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	start_layout.add_child(bottom_spacer)

	print("[CareerUI] GAME_START_READY has_profile=", CareerProfile.has_profile())

func _make_button(label: String, font_size: int, height: int) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(0, height)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", Color("#ffffff"))
	button.add_theme_color_override("font_hover_color", Color("#ffffff"))
	button.add_theme_color_override("font_pressed_color", Color("#e6eef7"))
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
