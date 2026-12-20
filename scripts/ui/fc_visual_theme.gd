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

static func _atlas_style(atlas: Texture2D, region: Rect2) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = atlas
	style.region_rect = region
	style.texture_margin_left = 30.0
	style.texture_margin_top = 30.0
	style.texture_margin_right = 30.0
	style.texture_margin_bottom = 30.0
	return style
