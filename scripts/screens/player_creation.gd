extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const DEFAULT_PLAYER_PHOTO := "res://assets/Image/Player/CreatePlayer_001.png"

var name_input: LineEdit
var club_select: OptionButton
var position_select: OptionButton
var role_select: OptionButton
var number_input: SpinBox
var foot_select: OptionButton
var status_label: Label
var create_button: Button
var photo_preview: TextureRect
var photo_status: Label
var photo_dialog: FileDialog
var selected_photo_path := ""
var _clubs: Array[Dictionary] = []

const POSITION_OPTIONS := [
	{"id":"GK", "label":"골키퍼 (GK)"},
	{"id":"DF", "label":"수비수 (DF)"},
	{"id":"MF", "label":"미드필더 (MF)"},
	{"id":"FW", "label":"공격수 (FW)"}
]
const ROLE_OPTIONS := {
	"GK":["골키퍼"],
	"DF":["센터백","풀백","윙백"],
	"MF":["수비형 미드필더","중앙 미드필더","공격형 미드필더","측면 미드필더"],
	"FW":["윙어","세컨드 스트라이커","스트라이커"]
}

func _ready() -> void:
	_build_screen()
	_populate_clubs()
	_update_roles()
	print("[CareerUI] PLAYER_CREATION_READY clubs=", _clubs.size(), " photo_selection=true")

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 26)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)
	var header := Label.new()
	header.text = "새 선수 생성"
	header.add_theme_font_size_override("font_size", 34)
	root.add_child(header)
	var hint := Label.new()
	hint.text = "커리어 주인공의 사진과 정보를 설정합니다. 실제 선수 DB와 선수 능력치는 변경되지 않습니다."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color("#a9bdce"))
	root.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var form_panel := PanelContainer.new()
	form_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	VISUAL_THEME.apply_panel(form_panel)
	scroll.add_child(form_panel)
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = 620
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 12)
	form_panel.add_child(form)

	var photo_section := HBoxContainer.new()
	photo_section.add_theme_constant_override("separation", 18)
	form.add_child(photo_section)
	photo_preview = TextureRect.new()
	photo_preview.name = "PlayerPhotoPreview"
	photo_preview.custom_minimum_size = Vector2(160, 236)
	photo_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo_preview.texture = _load_photo_texture(DEFAULT_PLAYER_PHOTO)
	photo_section.add_child(photo_preview)
	var photo_controls := VBoxContainer.new()
	photo_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	photo_controls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	photo_controls.add_theme_constant_override("separation", 8)
	photo_section.add_child(photo_controls)
	var photo_title := Label.new()
	photo_title.text = "선수 사진"
	photo_title.add_theme_font_size_override("font_size", 22)
	photo_controls.add_child(photo_title)
	photo_status = Label.new()
	photo_status.text = "사진을 선택하지 않으면 기본 이미지를 사용합니다."
	photo_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	photo_controls.add_child(photo_status)
	var photo_button := Button.new()
	photo_button.text = "사진 선택"
	photo_button.custom_minimum_size.y = 46
	VISUAL_THEME.style_career_button(photo_button, false)
	photo_button.pressed.connect(_open_photo_dialog)
	photo_controls.add_child(photo_button)
	var reset_photo := Button.new()
	reset_photo.text = "기본 사진으로 초기화"
	reset_photo.custom_minimum_size.y = 42
	VISUAL_THEME.style_career_button(reset_photo, false)
	reset_photo.pressed.connect(_reset_photo)
	photo_controls.add_child(reset_photo)

	photo_dialog = FileDialog.new()
	photo_dialog.title = "선수 사진 선택"
	photo_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	photo_dialog.access = FileDialog.ACCESS_FILESYSTEM
	photo_dialog.add_filter("*.png, *.jpg, *.jpeg, *.webp", "이미지 파일")
	photo_dialog.file_selected.connect(_on_photo_selected)
	add_child(photo_dialog)

	name_input = LineEdit.new()
	_add_field(form, "선수 이름", name_input)
	name_input.placeholder_text = "이름 입력"
	club_select = OptionButton.new()
	_add_field(form, "소속 구단", club_select)
	position_select = OptionButton.new()
	_add_field(form, "포지션", position_select)
	for item in POSITION_OPTIONS:
		position_select.add_item(item.label)
	position_select.select(3)
	position_select.item_selected.connect(func(_i): _update_roles())
	role_select = OptionButton.new()
	_add_field(form, "선수 역할", role_select)
	number_input = SpinBox.new()
	number_input.min_value = 1
	number_input.max_value = 99
	number_input.value = 10
	number_input.step = 1
	_add_field(form, "등번호", number_input)
	foot_select = OptionButton.new()
	foot_select.add_item("오른발")
	foot_select.add_item("왼발")
	foot_select.add_item("양발")
	foot_select.select(0)
	_add_field(form, "주발", foot_select)
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_color_override("font_color", Color("#ffb17d"))
	form.add_child(status_label)
	var actions := HBoxContainer.new()
	root.add_child(actions)
	var back := Button.new()
	back.text = "뒤로"
	back.custom_minimum_size.y = 52
	VISUAL_THEME.style_career_button(back, false)
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/game_start.tscn"))
	actions.add_child(back)
	create_button = Button.new()
	create_button.text = "선수 생성 및 커리어 시작"
	create_button.custom_minimum_size = Vector2(280, 52)
	create_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	VISUAL_THEME.style_career_button(create_button, true)
	create_button.pressed.connect(_create_player)
	actions.add_child(create_button)

func _load_photo_texture(path: String) -> Texture2D:
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			return load(path) as Texture2D
		return null
	var image := Image.new()
	var error := image.load(path)
	if error != OK or image.is_empty():
		return null
	return ImageTexture.create_from_image(image)

func _open_photo_dialog() -> void:
	photo_dialog.popup_centered_ratio(0.78)

func _on_photo_selected(path: String) -> void:
	var texture := _load_photo_texture(path)
	if texture == null:
		status_label.text = "선택한 사진을 불러오지 못했습니다. PNG, JPG, JPEG, WEBP 파일을 선택하세요."
		return
	selected_photo_path = path
	photo_preview.texture = texture
	photo_status.text = path.get_file()
	status_label.text = ""

func _reset_photo() -> void:
	selected_photo_path = ""
	photo_preview.texture = _load_photo_texture(DEFAULT_PLAYER_PHOTO)
	photo_status.text = "기본 선수 이미지를 사용합니다."
	status_label.text = ""

func _add_field(parent: VBoxContainer, label_text: String, control: Control) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var label := Label.new()
	label.text = label_text
	box.add_child(label)
	control.custom_minimum_size.y = 44
	box.add_child(control)
	parent.add_child(box)

func _populate_clubs() -> void:
	_clubs = TestDatabase.get_teams()
	_clubs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	for team in _clubs:
		var league := str(team.get("league", ""))
		club_select.add_item("[%s] %s" % [league, team.get("name", "")])
		var item_index := club_select.item_count - 1
		club_select.set_item_metadata(item_index, str(team.get("club_id", "")))
		var emblem := VISUAL_THEME.get_club_emblem(team)
		if emblem != null:
			club_select.set_item_icon(item_index, emblem)
	var preferred := club_select.get_item_index(0)
	for i in range(club_select.item_count):
		if str(club_select.get_item_metadata(i)) == "SUWON_BLUEWINGS":
			preferred = i
			break
	if preferred >= 0:
		club_select.select(preferred)

func _update_roles() -> void:
	if not is_instance_valid(role_select):
		return
	role_select.clear()
	var index := position_select.selected
	var position := str(POSITION_OPTIONS[index].id) if index >= 0 else "FW"
	for role in ROLE_OPTIONS.get(position, ["선수"]):
		role_select.add_item(str(role))

func _selected_club_id() -> String:
	if club_select.selected < 0:
		return ""
	return str(club_select.get_item_metadata(club_select.selected))

func _number_conflict() -> Dictionary:
	var club_id := _selected_club_id()
	var number := int(number_input.value)
	for player in TestDatabase.get_players_for_team(club_id):
		if not bool(player.get("is_real_player", true)):
			continue
		if int(player.get("shirt_number", -1)) == number:
			return player
	return {}

func _create_player() -> void:
	if create_button.disabled:
		return
	var player_name := name_input.text.strip_edges()
	if player_name.is_empty():
		status_label.text = "선수 이름을 입력하세요."
		name_input.grab_focus()
		return
	var conflict := _number_conflict()
	if not conflict.is_empty():
		status_label.text = "%d번은 %s 선수가 사용 중입니다. 다른 등번호를 선택하세요." % [
			int(number_input.value), TestDatabase.get_player_display_name(conflict)
		]
		return
	if position_select.selected < 0 or role_select.selected < 0 or foot_select.selected < 0:
		status_label.text = "포지션, 역할, 주발을 선택하세요."
		return
	var position := str(POSITION_OPTIONS[position_select.selected].id)
	var data := {
		"name": player_name,
		"club_id": _selected_club_id(),
		"position": position,
		"role": role_select.get_item_text(role_select.selected),
		"shirt_number": int(number_input.value),
		"preferred_foot": foot_select.get_item_text(foot_select.selected),
		"photo_path": selected_photo_path
	}
	create_button.disabled = true
	if not CareerProfile.create_profile(data):
		status_label.text = CareerProfile.load_error
		create_button.disabled = false
		return
	print("[CareerUI] CAREER_PROFILE_CREATED name=", player_name, " club=", data.club_id, " position=", position, " photo_selected=", not selected_photo_path.is_empty())
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
