extends Control

const VISUAL_THEME = preload("res://scripts/ui/fc_visual_theme.gd")

const TRAINING_CATALOG: Array[Dictionary] = [
	{"name":"골 결정력", "description":"3D 필드에서 위치·조준·임팩트·파워를 조절해 5회 슈팅합니다.", "scene":"res://scenes/training/finishing_training_3d.tscn"},
	{"name":"프리킥", "description":"3D 세트피스에서 수비벽·거리·각도·회전·파워를 조절합니다.", "scene":"res://scenes/training/free_kick_training_3d_v2.tscn"},
	{"name":"중거리 슈팅", "description":"더 먼 거리에서 타깃 패널과 골 성공 점수를 노립니다.", "scene":"res://scenes/training/long_shooting_training.tscn"},
	{"name":"드리블", "description":"자동으로 움직이는 공에 맞춰 액션 버튼을 타이밍에 맞게 입력합니다.", "scene":"res://scenes/training/dribbling_training_3d.tscn"},
	{"name":"크로스", "description":"3D 양궁 표적을 향해 공을 보내 착지 위치에 따라 점수를 얻습니다.", "scene":"res://scenes/training/crossing_training.tscn"},
	{"name":"스피드", "description":"3D 러닝머신에서 연속 입력으로 게이지를 채우고 최고 속도를 유지합니다.", "scene":"res://scenes/training3d/worlds/speed_training_3d.tscn"},
	{"name":"근력(스테미너)", "description":"3D 역기와 타이밍 게이지로 근력 훈련을 진행합니다.", "scene":"res://scenes/training3d/worlds/strength_training.tscn"}
]

func _ready() -> void:
	_build_screen()
	VISUAL_THEME.apply_screen_chrome(self, Callable(self, "_go_back"), true)
	print("[TrainingUI] FC_3D_TRAINING_MENU_READY playable=", TRAINING_CATALOG.size(),
		" weekly_limit=3 reset=MONDAY source_based=true")

func _build_screen() -> void:
	VISUAL_THEME.apply_background(self, VISUAL_THEME.CAREER_BACKGROUND)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 82)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var title := Label.new()
	title.text = "3D 개인 훈련"
	title.add_theme_font_size_override("font_size", 30)
	root.add_child(title)

	var player := GameState.get_player()
	var cycle: Dictionary = GameState.get_training_cycle_status()
	var summary := PanelContainer.new()
	VISUAL_THEME.apply_panel(summary)
	var summary_column := VBoxContainer.new()
	summary_column.add_theme_constant_override("separation", 7)
	summary.add_child(summary_column)

	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 14)
	summary_column.add_child(summary_row)
	var points := Label.new()
	points.text = "훈련 포인트  %d / 100P" % GameState.get_training_points()
	points.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	points.add_theme_font_size_override("font_size", 17)
	summary_row.add_child(points)

	var sessions := Label.new()
	sessions.text = "주간 훈련  %d / 3회" % int(cycle.get("sessions", 0))
	sessions.add_theme_font_size_override("font_size", 17)
	sessions.add_theme_color_override("font_color", Color("#8fcca9"))
	summary_row.add_child(sessions)

	var remaining := Label.new()
	remaining.text = "남은 횟수 %d회" % int(cycle.get("remaining", 0))
	remaining.add_theme_font_size_override("font_size", 15)
	summary_column.add_child(remaining)

	var window_start := str(cycle.get("window_start", ""))
	var window_end := str(cycle.get("window_end", ""))
	var next_reset := str(cycle.get("next_reset_date", ""))
	var window_label := Label.new()
	window_label.text = "이번 주기  %s ~ %s   ·   다음 갱신 %s(월)" % [
		window_start.replace("-", "."), window_end.replace("-", "."), next_reset.replace("-", ".")
	]
	window_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	window_label.add_theme_font_size_override("font_size", 14)
	window_label.add_theme_color_override("font_color", Color("#a9bdce"))
	summary_column.add_child(window_label)

	var used_names: Array = cycle.get("used_names", [])
	var used_label := Label.new()
	used_label.text = "이번 주 완료 종목  ·  " + (", ".join(PackedStringArray(used_names)) if not used_names.is_empty() else "없음")
	used_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	used_label.add_theme_font_size_override("font_size", 14)
	used_label.add_theme_color_override("font_color", Color("#a9bdce"))
	summary_column.add_child(used_label)
	root.add_child(summary)

	var player_label := Label.new()
	player_label.text = "%s 선수 · %s" % [str(player.get("name", "선수")), str(player.get("position", ""))]
	player_label.add_theme_font_size_override("font_size", 15)
	player_label.add_theme_color_override("font_color", Color("#a9bdce"))
	root.add_child(player_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	for item in TRAINING_CATALOG:
		list.add_child(_build_training_card(item, cycle))

func _build_training_card(item: Dictionary, cycle: Dictionary) -> Control:
	var panel := PanelContainer.new()
	VISUAL_THEME.apply_panel(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var row := HBoxContainer.new()
	column.add_child(row)
	var name_label := Label.new()
	name_label.text = str(item.get("name", "훈련"))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 20)
	row.add_child(name_label)

	var training_name := str(item.get("name", ""))
	var used_names: Array = cycle.get("used_names", [])
	var already_used := used_names.has(training_name)
	if already_used:
		var completed_label := Label.new()
		completed_label.text = "이번 주 완료"
		completed_label.add_theme_font_size_override("font_size", 13)
		completed_label.add_theme_color_override("font_color", Color("#8fcca9"))
		row.add_child(completed_label)

	var description := Label.new()
	description.text = str(item.get("description", ""))
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_size_override("font_size", 14)
	description.add_theme_color_override("font_color", Color("#a9bdce"))
	column.add_child(description)

	var availability: Dictionary = GameState.can_train(training_name)
	var action := Button.new()
	action.text = "3D 훈련 시작" if bool(availability.get("success", false)) else str(availability.get("reason", "훈련 불가"))
	action.custom_minimum_size = Vector2(0, 54)
	action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action.disabled = not bool(availability.get("success", false))
	VISUAL_THEME.style_career_button(action, bool(availability.get("success", false)))
	action.pressed.connect(_start_training.bind(training_name, str(item.get("scene", ""))))
	column.add_child(action)
	return panel

func _start_training(training_name: String, scene_path: String) -> void:
	var availability: Dictionary = GameState.can_train(training_name)
	if not bool(availability.get("success", false)):
		_build_screen_refresh_message(str(availability.get("reason", "훈련할 수 없습니다.")))
		return
	if not ResourceLoader.exists(scene_path):
		_build_screen_refresh_message("3D 훈련 씬을 찾을 수 없습니다: " + scene_path)
		return
	get_tree().change_scene_to_file(scene_path)

func _build_screen_refresh_message(message: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "훈련 안내"
	dialog.dialog_text = message
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.popup_centered()

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
