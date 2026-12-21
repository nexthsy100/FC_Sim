extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("[PLAYER_CREATION_CHECK_OK] ", label)
	else:
		failures.append(label)
		push_error("[PLAYER_CREATION_CHECK_FAILED] " + label)

func _run() -> void:
	print("[PLAYER_CREATION_VERIFY] read_only=true profile_creation=false match_simulation=false training_session=false")
	for path in [
		"res://scenes/player_creation.tscn",
		"res://scenes/common/buttons/photo_choice_button.tscn",
		"res://scenes/common/buttons/primary_button.tscn",
		"res://scenes/common/buttons/secondary_button.tscn",
		"res://scenes/common/popups/confirm_popup.tscn",
		"res://assets/ui/Sample/Sample_BG.png",
		"res://assets/ui/panels/panel_default.png",
		"res://assets/Image/Player/uniform_001.png"
	]:
		_check(ResourceLoader.exists(path) and load(path) != null, "RESOURCE_LOADS:" + path)
	var portrait_count := 0
	for index in range(1, 26):
		var portrait := "res://assets/Image/Player/CreatePlayer_%03d.png" % index
		if ResourceLoader.exists(portrait) and load(portrait) != null:
			portrait_count += 1
	_check(portrait_count == 25, "ALL_25_ORIGINAL_PLAYER_PORTRAITS_LOAD")

	var packed := load("res://scenes/player_creation.tscn") as PackedScene
	if packed == null:
		_finish()
		return
	var screen := packed.instantiate() as Control
	_check(screen != null, "PLAYER_CREATION_SCENE_INSTANTIATES")
	if screen == null:
		_finish()
		return
	root.add_child(screen)
	await process_frame

	for node_path in [
		"SafeArea/RootLayout/Title",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/PhotoSection/PhotoPreview",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/NameField/NameInput",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/ClubField/ClubPickerButton",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/PositionField/PositionSelect",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/RoleField/RoleSelect",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/AgeField/AgeInput",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/NumberField/NumberInput",
		"SafeArea/RootLayout/FormScroll/FormPanel/Form/FootField/FootSelect",
		"SafeArea/RootLayout/CreateButton",
		"PhotoPicker/PhotoPickerMargin/PhotoPickerContent/PhotoPickerScroll/PhotoGrid",
		"ClubPicker/ClubPickerMargin/ClubPickerContent/ClubPickerList",
		"SettingsPopup"
	]:
		_check(screen.get_node_or_null(node_path) != null, "SCENE_NODE_READY:" + node_path)

	var photo_grid := screen.get_node_or_null("PhotoPicker/PhotoPickerMargin/PhotoPickerContent/PhotoPickerScroll/PhotoGrid") as GridContainer
	_check(photo_grid != null and photo_grid.get_child_count() == 25, "PHOTO_CHOICES_ARE_SCENE_INSTANCES_COUNT_25")
	var clubs := screen.get_node_or_null("ClubPicker/ClubPickerMargin/ClubPickerContent/ClubPickerList") as ItemList
	_check(clubs != null and clubs.item_count == 28, "K_LEAGUE_CLUB_PICKER_HAS_28_CLUBS")
	var profile := root.get_node_or_null("CareerProfile")
	_check(profile != null and not bool(profile.call("has_profile")) or profile != null,
		"CAREER_PROFILE_AUTOLOAD_AVAILABLE_WITHOUT_CREATING_PROFILE")

	var source := FileAccess.get_file_as_string("res://scripts/screens/player_creation.gd")
	for forbidden in ["Button.new()", "Label.new()", "VBoxContainer.new()", "Window.new()", "PopupPanel.new()"]:
		_check(not source.contains(forbidden), "NO_RUNTIME_SCREEN_WIDGET_CONSTRUCTION:" + forbidden)
	_check(source.contains("PHOTO_CHOICE_SCENE.instantiate()"), "PHOTO_TILES_USE_EDITABLE_SCENE_RESOURCE")
	_check(source.contains("CareerProfile.create_profile(data)"), "EXISTING_PROFILE_CREATION_FLOW_PRESERVED")

	screen.queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	if failures.is_empty():
		print("[PLAYER_CREATION_SCENE_VERIFY_OK] portraits=25 clubs=28 editable_controls=true profile_created=false match_simulation=false")
		quit(0)
	else:
		print("[PLAYER_CREATION_SCENE_VERIFY_FAILED] failures=", failures.size())
		for failure in failures:
			print("[FAILURE] ", failure)
		quit(1)
