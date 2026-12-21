extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const DEFAULT_PLAYER_PHOTO := "res://assets/Image/Player/CreatePlayer_001.png"
const PLAYER_PHOTO_COUNT := 25

var name_input: LineEdit
var club_select: OptionButton
var club_picker_popup: PopupPanel
var club_picker_list: ItemList
var club_picker_button: Button
var position_select: OptionButton
var role_select: OptionButton
var number_input: SpinBox
var age_input: SpinBox
var foot_select: OptionButton
var status_label: Label
var create_button: Button
var photo_preview: TextureRect
var uniform_preview: TextureRect
var _selected_uniform_color := Color("#164A9B")
var photo_status: Label
var photo_picker: Window
var photo_grid: GridContainer
var pending_photo_path := ""
var pending_photo_texture: Texture2D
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
	uniform_preview = TextureRect.new()
	uniform_preview.name = "UniformOverlay"
	uniform_preview.texture = preload("res://assets/Image/Player/uniform_001.png")
	uniform_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	uniform_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	uniform_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	uniform_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	uniform_preview.z_index = 1
	uniform_preview.modulate = _selected_uniform_color
	uniform_preview.visible = photo_preview.texture != null
	photo_preview.add_child(uniform_preview)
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
	photo_button.pressed.connect(_open_photo_picker)
	photo_controls.add_child(photo_button)
	var reset_photo := Button.new()
	reset_photo.text = "기본 사진으로 초기화"
	reset_photo.custom_minimum_size.y = 42
	VISUAL_THEME.style_career_button(reset_photo, false)
	reset_photo.pressed.connect(_reset_photo)
	photo_controls.add_child(reset_photo)
	_build_photo_picker()

	name_input = LineEdit.new()
	_add_field(form, "선수 이름", name_input)
	name_input.placeholder_text = "이름 입력"
	_build_club_picker(form)
	position_select = OptionButton.new()
	_add_field(form, "포지션", position_select)
	for item in POSITION_OPTIONS:
		position_select.add_item(item.label)
	position_select.select(3)
	position_select.item_selected.connect(func(_i): _update_roles())
	role_select = OptionButton.new()
	_add_field(form, "선수 역할", role_select)
	age_input = SpinBox.new()
	age_input.min_value = 16
	age_input.max_value = 45
	age_input.value = 18
	age_input.step = 1
	_add_field(form, "나이", age_input)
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

func _build_photo_picker() -> void:
	photo_picker = Window.new()
	photo_picker.title = "선수 이미지 선택"
	photo_picker.size = Vector2i(760, 820)
	photo_picker.min_size = Vector2i(420, 480)
	photo_picker.transient = true
	photo_picker.exclusive = true
	photo_picker.visible = false
	add_child(photo_picker)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	photo_picker.add_child(margin)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)
	var heading := Label.new()
	heading.text = "사용할 선수 사진을 선택하세요"
	heading.add_theme_font_size_override("font_size", 22)
	content.add_child(heading)
	var hint := Label.new()
	hint.text = "원본 FC에 포함된 25개 선수 이미지 중 하나를 선택할 수 있습니다."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	photo_grid = GridContainer.new()
	photo_grid.columns = 5
	photo_grid.add_theme_constant_override("h_separation", 8)
	photo_grid.add_theme_constant_override("v_separation", 8)
	photo_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(photo_grid)

	for i in range(1, PLAYER_PHOTO_COUNT + 1):
		var path := "res://assets/Image/Player/CreatePlayer_%03d.png" % i
		var texture := _load_photo_texture(path)
		if texture == null:
			push_warning("[CareerUI] Player portrait missing: " + path)
			continue
		var tile := TextureButton.new()
		tile.custom_minimum_size = Vector2(124, 178)
		tile.ignore_texture_size = true
		tile.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_COVERED
		tile.texture_normal = texture
		tile.tooltip_text = "선수 사진 %02d" % i
		tile.set_meta("photo_path", path)
		tile.pressed.connect(_stage_photo_selection.bind(path, texture, tile))
		photo_grid.add_child(tile)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	var cancel := Button.new()
	cancel.text = "취소"
	cancel.custom_minimum_size = Vector2(110, 48)
	cancel.pressed.connect(func(): photo_picker.hide())
	actions.add_child(cancel)
	var confirm := Button.new()
	confirm.text = "선택 완료"
	confirm.custom_minimum_size = Vector2(130, 48)
	confirm.pressed.connect(_confirm_photo_selection)
	actions.add_child(confirm)

func _open_photo_picker() -> void:
	pending_photo_path = selected_photo_path
	pending_photo_texture = _load_photo_texture(selected_photo_path) if not selected_photo_path.is_empty() else null
	for child in photo_grid.get_children():
		if child is CanvasItem:
			child.modulate = Color("#FFD166") if str(child.get_meta("photo_path", "")) == pending_photo_path else Color.WHITE
	photo_picker.popup_centered()

func _stage_photo_selection(path: String, texture: Texture2D, tile: TextureButton) -> void:
	pending_photo_path = path
	pending_photo_texture = texture
	for child in photo_grid.get_children():
		child.modulate = Color.WHITE
	tile.modulate = Color("#FFD166")

func _confirm_photo_selection() -> void:
	if pending_photo_path.is_empty() or pending_photo_texture == null:
		status_label.text = "선수 사진을 하나 선택하세요."
		return
	selected_photo_path = pending_photo_path
	photo_preview.texture = pending_photo_texture
	if is_instance_valid(uniform_preview):
		uniform_preview.visible = true
	photo_status.text = selected_photo_path.get_file()
	status_label.text = ""
	photo_picker.hide()

func _reset_photo() -> void:
	selected_photo_path = ""
	pending_photo_path = ""
	pending_photo_texture = null
	photo_preview.texture = _load_photo_texture(DEFAULT_PLAYER_PHOTO)
	if is_instance_valid(uniform_preview):
		uniform_preview.visible = photo_preview.texture != null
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


func _build_club_picker(parent: VBoxContainer) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var label := Label.new()
	label.text = "소속 구단"
	box.add_child(label)
	club_picker_button = Button.new()
	club_picker_button.text = "구단 목록 불러오는 중..."
	club_picker_button.custom_minimum_size = Vector2(0, 48)
	club_picker_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	club_picker_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	club_picker_button.focus_mode = Control.FOCUS_ALL
	VISUAL_THEME.style_career_button(club_picker_button, false)
	club_picker_button.pressed.connect(_open_club_picker)
	box.add_child(club_picker_button)
	parent.add_child(box)

	club_picker_popup = PopupPanel.new()
	club_picker_popup.size = Vector2i(560, 620)
	club_picker_popup.min_size = Vector2i(320, 360)
	add_child(club_picker_popup)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	club_picker_popup.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	margin.add_child(content)
	var heading := Label.new()
	heading.text = "소속 구단 선택"
	heading.add_theme_font_size_override("font_size", 20)
	content.add_child(heading)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	club_picker_list = ItemList.new()
	club_picker_list.select_mode = ItemList.SELECT_SINGLE
	club_picker_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	club_picker_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	club_picker_list.item_clicked.connect(_on_club_picker_item_clicked)
	scroll.add_child(club_picker_list)


func _open_club_picker() -> void:
	if club_picker_popup == null or _clubs.is_empty():
		status_label.text = "구단 목록을 불러오지 못했습니다."
		return
	club_picker_popup.popup_centered()


func _on_club_picker_item_clicked(index: int, _at_position: Vector2, _mouse_button_index: int) -> void:
	if index < 0 or index >= _clubs.size():
		return
	club_select.select(index)
	club_picker_button.text = "[%s] %s" % [
		str(_clubs[index].get("league", "")),
		str(_clubs[index].get("name", ""))
	]
	_apply_selected_club_visuals(_clubs[index])
	club_picker_popup.hide()
	status_label.text = ""



func _populate_clubs() -> void:
	_clubs = TestDatabase.get_teams()
	_clubs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	if club_select == null:
		club_select = OptionButton.new()
	club_select.clear()
	club_picker_list.clear()
	var preferred := 0
	for i in range(_clubs.size()):
		var team: Dictionary = _clubs[i]
		var club_id := str(team.get("club_id", ""))
		var display_name := "[%s] %s" % [str(team.get("league", "")), str(team.get("name", ""))]
		club_select.add_item(display_name)
		club_select.set_item_metadata(i, club_id)
		club_picker_list.add_item(display_name)
		var emblem := VISUAL_THEME.get_club_emblem(team)
		if emblem != null:
			club_select.set_item_icon(i, emblem)
			club_picker_list.set_item_icon(i, emblem)
		if club_id == "SUWON_BLUEWINGS":
			preferred = i
	if not _clubs.is_empty():
		club_select.select(preferred)
		club_picker_list.select(preferred)
		club_picker_button.text = "[%s] %s" % [
			str(_clubs[preferred].get("league", "")),
			str(_clubs[preferred].get("name", ""))
		]
		_apply_selected_club_visuals(_clubs[preferred])
	else:
		club_picker_button.text = "구단 목록 없음"
		club_picker_button.disabled = true
	print("[CareerUI] CLUB_PICKER_READY count=", _clubs.size(), " selected=", _selected_club_id())

func _apply_selected_club_visuals(team: Dictionary) -> void:
	var emblem := VISUAL_THEME.get_club_emblem(team)
	club_picker_button.icon = emblem
	club_picker_button.expand_icon = true
	club_picker_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var color_value := str(team.get("primary_color", "#164A9B"))
	_selected_uniform_color = Color.from_string(color_value, Color("#164A9B"))
	if is_instance_valid(uniform_preview):
		uniform_preview.modulate = _selected_uniform_color
		uniform_preview.visible = photo_preview.texture != null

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
		"age": int(age_input.value),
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
