extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")
const PHOTO_CHOICE_SCENE: PackedScene = preload("res://scenes/common/buttons/photo_choice_button.tscn")
const DEFAULT_PLAYER_PHOTO := "res://assets/Image/Player/CreatePlayer_001.png"
const PLAYER_PHOTO_COUNT := 25

@onready var name_input: LineEdit = $SafeArea/RootLayout/FormScroll/FormPanel/Form/NameField/NameInput
@onready var club_select: OptionButton = $SafeArea/RootLayout/FormScroll/FormPanel/Form/ClubField/ClubSelect
@onready var club_picker_popup: PopupPanel = $ClubPicker
@onready var club_picker_list: ItemList = $ClubPicker/ClubPickerMargin/ClubPickerContent/ClubPickerList
@onready var club_picker_button: Button = $SafeArea/RootLayout/FormScroll/FormPanel/Form/ClubField/ClubPickerButton
@onready var position_select: OptionButton = $SafeArea/RootLayout/FormScroll/FormPanel/Form/PositionField/PositionSelect
@onready var number_input: SpinBox = $SafeArea/RootLayout/FormScroll/FormPanel/Form/NumberField/NumberInput
@onready var age_input: SpinBox = $SafeArea/RootLayout/FormScroll/FormPanel/Form/AgeField/AgeInput
@onready var height_input: SpinBox = $SafeArea/RootLayout/FormScroll/FormPanel/Form/HeightField/HeightInput
@onready var weight_input: SpinBox = $SafeArea/RootLayout/FormScroll/FormPanel/Form/WeightField/WeightInput
@onready var foot_select: OptionButton = $SafeArea/RootLayout/FormScroll/FormPanel/Form/FootField/FootSelect
@onready var status_label: Label = $SafeArea/RootLayout/FormScroll/FormPanel/Form/StatusLabel
@onready var create_button: Button = $SafeArea/RootLayout/CreateButton
@onready var photo_preview: TextureRect = $SafeArea/RootLayout/FormScroll/FormPanel/Form/PhotoSection/PhotoPreview
@onready var uniform_preview: TextureRect = $SafeArea/RootLayout/FormScroll/FormPanel/Form/PhotoSection/PhotoPreview/UniformOverlay
@onready var photo_status: Label = $SafeArea/RootLayout/FormScroll/FormPanel/Form/PhotoSection/PhotoControls/PhotoStatus
@onready var photo_picker: PopupPanel = $PhotoPicker
@onready var photo_grid: GridContainer = $PhotoPicker/PhotoPickerMargin/PhotoPickerContent/PhotoPickerScroll/PhotoGrid
@onready var settings_popup: Control = $SettingsPopup

var _selected_uniform_color := Color("#164A9B")
var pending_photo_path := ""
var pending_photo_texture: Texture2D
var selected_photo_path := ""
var _clubs: Array[Dictionary] = []

const POSITION_OPTIONS := [
	{"code":"GK", "label":"골키퍼 (GK)", "group":"GK"},
	{"code":"SW", "label":"스위퍼 (SW)", "group":"DF"},
	{"code":"DL", "label":"왼쪽 수비수 (DL)", "group":"DF"},
	{"code":"DCL", "label":"왼쪽 중앙 수비수 (DCL)", "group":"DF"},
	{"code":"DC", "label":"중앙 수비수 (DC)", "group":"DF"},
	{"code":"DCR", "label":"오른쪽 중앙 수비수 (DCR)", "group":"DF"},
	{"code":"DR", "label":"오른쪽 수비수 (DR)", "group":"DF"},
	{"code":"DM", "label":"수비형 미드필더 (DM)", "group":"MF"},
	{"code":"ML", "label":"왼쪽 미드필더 (ML)", "group":"MF"},
	{"code":"MCL", "label":"왼쪽 중앙 미드필더 (MCL)", "group":"MF"},
	{"code":"MC", "label":"중앙 미드필더 (MC)", "group":"MF"},
	{"code":"MCR", "label":"오른쪽 중앙 미드필더 (MCR)", "group":"MF"},
	{"code":"MR", "label":"오른쪽 미드필더 (MR)", "group":"MF"},
	{"code":"AML", "label":"왼쪽 공격형 미드필더 (AML)", "group":"MF"},
	{"code":"AMC", "label":"중앙 공격형 미드필더 (AMC)", "group":"MF"},
	{"code":"AMR", "label":"오른쪽 공격형 미드필더 (AMR)", "group":"MF"},
	{"code":"WL", "label":"왼쪽 윙백 (WL)", "group":"MF"},
	{"code":"WR", "label":"오른쪽 윙백 (WR)", "group":"MF"},
	{"code":"ST", "label":"스트라이커 (ST)", "group":"FW"},
	{"code":"FL", "label":"왼쪽 포워드 (FL)", "group":"FW"},
	{"code":"FC", "label":"중앙 포워드 (FC)", "group":"FW"},
	{"code":"FR", "label":"오른쪽 포워드 (FR)", "group":"FW"}
]

func _ready() -> void:
	$BackButton.pressed.connect(_go_back_to_game_start)
	$SettingsButton.pressed.connect(_show_settings)
	$SafeArea/RootLayout/FormScroll/FormPanel/Form/PhotoSection/PhotoControls/SelectPhotoButton.pressed.connect(_open_photo_picker)
	$SafeArea/RootLayout/FormScroll/FormPanel/Form/PhotoSection/PhotoControls/ResetPhotoButton.pressed.connect(_reset_photo)
	$PhotoPicker/PhotoPickerMargin/PhotoPickerContent/PhotoPickerActions/PhotoPickerCancel.pressed.connect(photo_picker.hide)
	$PhotoPicker/PhotoPickerMargin/PhotoPickerContent/PhotoPickerActions/PhotoPickerConfirm.pressed.connect(_confirm_photo_selection)
	club_picker_button.pressed.connect(_open_club_picker)
	club_picker_list.item_clicked.connect(_on_club_picker_item_clicked)
	create_button.pressed.connect(_create_player)
	photo_preview.texture = _load_photo_texture(DEFAULT_PLAYER_PHOTO)
	uniform_preview.visible = photo_preview.texture != null
	_populate_positions()
	_populate_clubs()
	print("[CareerUI] PLAYER_CREATION_READY clubs=", _clubs.size(), " photo_selection=true scene_editable=true")

func _go_back_to_game_start() -> void:
	get_tree().change_scene_to_file("res://scenes/game_start.tscn")

func _show_settings() -> void:
	settings_popup.call(
		"show_popup",
		"설정",
		"FC_Sim 게임 설정\n화면 방향: 세로\n기준 해상도: 1080 × 2340\n\n세부 설정 항목은 순차적으로 연결합니다.",
		"확인",
		"",
		false,
		false
	)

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

func _populate_photo_picker() -> void:
	for child in photo_grid.get_children():
		child.queue_free()
	for i in range(1, PLAYER_PHOTO_COUNT + 1):
		var path := "res://assets/Image/Player/CreatePlayer_%03d.png" % i
		var texture := _load_photo_texture(path)
		if texture == null:
			push_warning("[CareerUI] Player portrait missing: " + path)
			continue
		var tile := PHOTO_CHOICE_SCENE.instantiate() as TextureButton
		tile.texture_normal = texture
		tile.tooltip_text = "선수 사진 %02d" % i
		tile.set_meta("photo_path", path)
		tile.pressed.connect(_stage_photo_selection.bind(path, texture, tile))
		photo_grid.add_child(tile)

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
	uniform_preview.visible = true
	photo_status.text = selected_photo_path.get_file()
	status_label.text = ""
	photo_picker.hide()

func _reset_photo() -> void:
	selected_photo_path = ""
	pending_photo_path = ""
	pending_photo_texture = null
	photo_preview.texture = _load_photo_texture(DEFAULT_PLAYER_PHOTO)
	uniform_preview.visible = photo_preview.texture != null
	photo_status.text = "기본 선수 이미지를 사용합니다."
	status_label.text = ""

func _open_club_picker() -> void:
	if _clubs.is_empty():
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
	_populate_photo_picker()
	print("[CareerUI] CLUB_PICKER_READY count=", _clubs.size(), " selected=", _selected_club_id())

func _apply_selected_club_visuals(team: Dictionary) -> void:
	var emblem := VISUAL_THEME.get_club_emblem(team)
	club_picker_button.icon = emblem
	club_picker_button.expand_icon = true
	club_picker_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var color_value := str(team.get("primary_color", "#164A9B"))
	_selected_uniform_color = Color.from_string(color_value, Color("#164A9B"))
	uniform_preview.modulate = _selected_uniform_color
	uniform_preview.visible = photo_preview.texture != null

func _populate_positions() -> void:
	position_select.clear()
	var default_index := 0
	for i in range(POSITION_OPTIONS.size()):
		var option: Dictionary = POSITION_OPTIONS[i]
		position_select.add_item(str(option.label))
		position_select.set_item_metadata(i, str(option.code))
		if str(option.code) == "ST":
			default_index = i
	position_select.select(default_index)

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
	if position_select.selected < 0 or foot_select.selected < 0:
		status_label.text = "세부 포지션과 주발을 선택하세요."
		return
	var position_code := str(POSITION_OPTIONS[position_select.selected].code)
	var position := str(POSITION_OPTIONS[position_select.selected].group)
	var data := {
		"name": player_name,
		"club_id": _selected_club_id(),
		"position": position,
		"position_code": position_code,
		"height_cm": int(height_input.value),
		"weight_kg": int(weight_input.value),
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
	print("[CareerUI] CAREER_PROFILE_CREATED name=", player_name, " club=", data.club_id, " position=", position_code, " height_cm=", data.height_cm, " weight_kg=", data.weight_kg, " photo_selected=", not selected_photo_path.is_empty())
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
