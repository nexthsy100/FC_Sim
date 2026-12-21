extends Control

const TRAINING_CATALOG: Array[Dictionary] = [
	{"name":"골 결정력", "description":"3D 필드에서 위치·조준·임팩트·파워를 조절해 5회 슈팅합니다.", "scene":"res://scenes/training/finishing_training_3d.tscn"},
	{"name":"프리킥", "description":"3D 세트피스에서 수비벽·거리·각도·회전·파워를 조절합니다.", "scene":"res://scenes/training/free_kick_training_3d_v2.tscn"},
	{"name":"중거리 슈팅", "description":"더 먼 거리에서 타깃 패널과 골 성공 점수를 노립니다.", "scene":"res://scenes/training/long_shooting_training.tscn"},
	{"name":"드리블", "description":"자동으로 움직이는 공에 맞춰 액션 버튼을 타이밍에 맞게 입력합니다.", "scene":"res://scenes/training/dribbling_training_3d.tscn"},
	{"name":"크로스", "description":"3D 양궁 표적을 향해 공을 보내 착지 위치에 따라 점수를 얻습니다.", "scene":"res://scenes/training/crossing_training.tscn"},
	{"name":"스피드", "description":"3D 러닝머신에서 연속 입력으로 게이지를 채우고 최고 속도를 유지합니다.", "scene":"res://scenes/training3d/worlds/speed_training_3d.tscn"},
	{"name":"근력(스테미너)", "description":"3D 역기와 타이밍 게이지로 근력 훈련을 진행합니다.", "scene":"res://scenes/training3d/worlds/strength_training.tscn"}
]

@onready var points_label: Label = $SafeArea/RootLayout/SummaryPanel/SummaryColumn/SummaryRow/PointsLabel
@onready var sessions_label: Label = $SafeArea/RootLayout/SummaryPanel/SummaryColumn/SummaryRow/SessionsLabel
@onready var remaining_label: Label = $SafeArea/RootLayout/SummaryPanel/SummaryColumn/RemainingLabel
@onready var window_label: Label = $SafeArea/RootLayout/SummaryPanel/SummaryColumn/WindowLabel
@onready var used_label: Label = $SafeArea/RootLayout/SummaryPanel/SummaryColumn/UsedLabel
@onready var player_label: Label = $SafeArea/RootLayout/PlayerLabel
@onready var training_list: VBoxContainer = $SafeArea/RootLayout/TrainingScroll/TrainingList
@onready var back_button: Button = $SafeArea/RootLayout/Header/BackButton
@onready var settings_button: Button = $SafeArea/RootLayout/Header/SettingsButton

func _ready() -> void:
	back_button.pressed.connect(_go_back)
	settings_button.pressed.connect(_show_settings)
	_build_screen()
	print("[TrainingUI] SCENE_DRIVEN_LAYOUT_READY cards=", TRAINING_CATALOG.size(),
		" editor_runtime_shared=true")

func _build_screen() -> void:
	var player: Dictionary = GameState.get_player()
	var cycle: Dictionary = GameState.get_training_cycle_status()

	points_label.text = "훈련 포인트  %d / 100P" % GameState.get_training_points()
	sessions_label.text = "주간 훈련  %d / 3회" % int(cycle.get("sessions", 0))
	remaining_label.text = "남은 횟수 %d회" % int(cycle.get("remaining", 0))

	var window_start := str(cycle.get("window_start", ""))
	var window_end := str(cycle.get("window_end", ""))
	var next_reset := str(cycle.get("next_reset_date", ""))
	window_label.text = "이번 주기  %s ~ %s   ·   다음 갱신 %s(월)" % [
		window_start.replace("-", "."), window_end.replace("-", "."), next_reset.replace("-", ".")
	]
	var used_names: Array = cycle.get("used_names", [])
	used_label.text = "이번 주 완료 종목  ·  " + (", ".join(PackedStringArray(used_names)) if not used_names.is_empty() else "없음")
	player_label.text = "%s 선수 · %s" % [str(player.get("name", "선수")), str(player.get("position", ""))]

	var cards := training_list.get_children()
	if cards.size() != TRAINING_CATALOG.size():
		push_error("[TrainingUI] Scene card count mismatch: expected=%d actual=%d" % [
			TRAINING_CATALOG.size(), cards.size()
		])
		return
	for index in range(TRAINING_CATALOG.size()):
		var card := cards[index] as TrainingCard
		if card == null:
			push_error("[TrainingUI] Invalid training card node at index %d" % index)
			continue
		card.configure(TRAINING_CATALOG[index], cycle)
		if not card.training_requested.is_connected(_start_training):
			card.training_requested.connect(_start_training)

func _start_training(training_name: String, scene_path: String) -> void:
	var availability: Dictionary = GameState.can_train(training_name)
	if not bool(availability.get("success", false)):
		_show_message(str(availability.get("reason", "훈련할 수 없습니다.")))
		return
	if not ResourceLoader.exists(scene_path):
		_show_message("3D 훈련 씬을 찾을 수 없습니다: " + scene_path)
		return
	SceneRouter.go(scene_path)

func _show_message(message: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "훈련 안내"
	dialog.dialog_text = message
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.popup_centered()

func _show_settings() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "설정"
	dialog.dialog_text = "FC_Sim 게임 설정\n화면 방향: 세로\n기준 해상도: 1080 × 2340"
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(680, 820))

func _go_back() -> void:
	get_tree().change_scene_to_file("res://scenes/career_lobby.tscn")
