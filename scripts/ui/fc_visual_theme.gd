extends RefCounted
class_name FCVisualTheme

const START_BACKGROUND := "res://assets/ui/GameStart/Gamestart_BG_01.png"
const CAREER_BACKGROUND := "res://assets/ui/Sample/Sample_BG.png"
const PANEL_TEXTURE := "res://assets/ui/panels/panel_default.png"
const START_BUTTON_ATLAS := "res://assets/ui/buttons/button_001.png"
const PRIMARY_BUTTON_TEXTURE := "res://assets/ui/buttons/button_primary.png"
const DEFAULT_BUTTON_TEXTURE := "res://assets/ui/buttons/button_default.png"
const CLUB_EMBLEM_DIR := "res://assets/Image/Emblem/"

static func get_club_emblem(team: Dictionary) -> Texture2D:
	var emblem_key := str(team.get("emblem_key", "")).strip_edges()
	if emblem_key.is_empty():
		return null
	var texture_path := CLUB_EMBLEM_DIR + emblem_key + ".png"
	if not ResourceLoader.exists(texture_path):
		push_warning("[FCVisualTheme] Club emblem missing: " + texture_path)
		return null
	return load(texture_path) as Texture2D

static func apply_background(target: Control, texture_path: String) -> void:
	if not ResourceLoader.exists(texture_path):
		push_warning("[FCVisualTheme] Background texture missing: " + texture_path)
		return
	var background := TextureRect.new()
	background.name = "FCOriginalBackground"
	background.texture = load(texture_path) as Texture2D
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	target.add_child(background)
	target.move_child(background, 0)

static func apply_panel(panel: Control) -> void:
	if not ResourceLoader.exists(PANEL_TEXTURE):
		push_warning("[FCVisualTheme] Panel texture missing: " + PANEL_TEXTURE)
		return
	var style := StyleBoxTexture.new()
	style.texture = load(PANEL_TEXTURE) as Texture2D
	style.texture_margin_left = 30.0
	style.texture_margin_top = 30.0
	style.texture_margin_right = 30.0
	style.texture_margin_bottom = 30.0
	panel.add_theme_stylebox_override("panel", style)

static func style_start_button(button: Button) -> void:
	if not ResourceLoader.exists(START_BUTTON_ATLAS):
		push_warning("[FCVisualTheme] Start button atlas missing: " + START_BUTTON_ATLAS)
		return
	var atlas := load(START_BUTTON_ATLAS) as Texture2D
	var normal := _atlas_style(atlas, Rect2(10, 453, 560, 108))
	var pressed := _atlas_style(atlas, Rect2(10, 576, 560, 107))
	var hover := _atlas_style(atlas, Rect2(10, 705, 560, 108))
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", normal.duplicate())

static func style_career_button(button: Button, primary: bool = false) -> void:
	var texture_path := PRIMARY_BUTTON_TEXTURE if primary else DEFAULT_BUTTON_TEXTURE
	if not ResourceLoader.exists(texture_path):
		push_warning("[FCVisualTheme] Button texture missing: " + texture_path)
		return
	var style := StyleBoxTexture.new()
	style.texture = load(texture_path) as Texture2D
	style.texture_margin_left = 26.0
	style.texture_margin_top = 26.0
	style.texture_margin_right = 26.0
	style.texture_margin_bottom = 26.0
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", style.duplicate())
	button.add_theme_stylebox_override("pressed", style.duplicate())
	button.add_theme_stylebox_override("focus", style.duplicate())

static func apply_screen_chrome(target: Control, back_action: Callable = Callable(), show_back: bool = true) -> void:
	if target == null:
		return
	var chrome := Control.new()
	chrome.name = "FixedScreenChrome"
	chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chrome.z_index = 1000
	target.add_child(chrome)

	if show_back and back_action.is_valid():
		var back := Button.new()
		back.name = "FixedBackButton"
		back.text = "‹ 뒤로"
		back.custom_minimum_size = Vector2(112, 46)
		back.set_anchors_preset(Control.PRESET_TOP_LEFT)
		back.offset_left = 16.0
		back.offset_top = 16.0
		back.offset_right = 128.0
		back.offset_bottom = 62.0
		back.add_theme_font_size_override("font_size", 16)
		style_career_button(back, false)
		back.pressed.connect(back_action)
		chrome.add_child(back)

	var settings := Button.new()
	settings.name = "FixedSettingsButton"
	settings.text = "⚙ 설정"
	settings.custom_minimum_size = Vector2(116, 46)
	settings.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	settings.offset_left = -132.0
	settings.offset_top = 16.0
	settings.offset_right = -16.0
	settings.offset_bottom = 62.0
	settings.add_theme_font_size_override("font_size", 16)
	style_career_button(settings, false)
	settings.pressed.connect(func() -> void:
		show_settings_dialog(target)
	)
	chrome.add_child(settings)


static func show_settings_dialog(target: Control) -> void:
	if target == null or not is_instance_valid(target):
		return
	var dialog := AcceptDialog.new()
	dialog.title = "설정"
	dialog.dialog_text = "FC_Sim 게임 설정\n화면 방향: 세로\n기준 해상도: 1080 × 2340\n\n세부 설정 항목은 순차적으로 연결합니다."
	dialog.ok_button_text = "확인"
	target.add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(680, 820))


static func _atlas_style(atlas: Texture2D, region: Rect2) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = atlas
	style.region_rect = region
	style.texture_margin_left = 30.0
	style.texture_margin_top = 30.0
	style.texture_margin_right = 30.0
	style.texture_margin_bottom = 30.0
	return style
