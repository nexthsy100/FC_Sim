extends "res://scripts/ui_base.gd"

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 러닝머신 위에서 연속 입력으로 게이지를 100%까지 올리고 유지하는 스피드 훈련.

const ROUND_DURATION := 45.0
const FITNESS_COST := 5
const GAUGE_GAIN_LOW := 13.2
const GAUGE_GAIN_MID := 5.5
const GAUGE_GAIN_HIGH := 2.2
const GAUGE_DECAY_LOW := 2.7
const GAUGE_DECAY_MID := 6.3
const GAUGE_DECAY_HIGH := 12.6
const FULL_GAUGE_SCORE_PER_SECOND := 100.0
const STAT_KEY := "sprint_speed"
const STAT_LABEL := "최고 속도"
const SECONDARY_STAT_KEY := "stamina"
const TERTIARY_STAT_KEY := "acceleration"
const SPEED_TRAINING_HUD_SCENE: PackedScene = preload("res://scenes/training/speed_training_hud.tscn")
const TRAINING_TOP_HUD_SCENE: PackedScene = preload("res://scenes/training3d/ui/training_top_hud.tscn")

var remaining := ROUND_DURATION
var gauge := 0.0
var score := 0.0
var presses := 0
var full_gauge_time := 0.0
var running := false
var result_shown := false

var score_label: Label
var time_label: Label
var gauge_control: Control
var gauge_value_label: Label
var hint_label: Label
var action_button: Button
var result_panel: PanelContainer
var result_label: Label
var retry_button: Button
var front_roller: Node3D
var rear_roller: Node3D
var training_camera: Camera3D
var camera_base_position := Vector3.ZERO
var camera_base_rotation := Vector3.ZERO
var camera_shake_phase := 0.0

func build_screen() -> void:
	# UIBase._ready()가 공통 설정 버튼과 모바일 테마를 처리한다.
	front_roller = get_node_or_null("WorldView/SubViewport/World/Treadmill/FrontRoller") as Node3D
	rear_roller = get_node_or_null("WorldView/SubViewport/World/Treadmill/RearRoller") as Node3D
	training_camera = get_node_or_null("WorldView/SubViewport/World/Camera3D") as Camera3D
	if is_instance_valid(training_camera):
		camera_base_position = training_camera.position
		camera_base_rotation = training_camera.rotation
	var availability := GameState.can_train("스피드 훈련")
	if not bool(availability.get("success", false)):
		_build_blocked_screen(str(availability.get("reason", "훈련할 수 없습니다.")))
		return
	if GameState.get_training_points() < FITNESS_COST:
		_build_no_fitness()
		return

	AudioSettings.hide_settings_button()
	var hud := SPEED_TRAINING_HUD_SCENE.instantiate() as Control
	hud.name = "SpeedTrainingHUD"
	add_child(hud)
	# 스피드 전용 게이지/버튼/결과 패널은 유지하고, 상단 정보만 공용 HUD로 통일한다.
	var legacy_top := hud.get_node("Top") as Control
	legacy_top.hide()
	var top := TRAINING_TOP_HUD_SCENE.instantiate() as VBoxContainer
	top.name = "TrainingTopHUD"
	add_child(top)
	var abandon_button := top.get_node("Bar/Row/BackButton") as Button
	abandon_button.pressed.connect(request_training_abandon)
	score_label = top.get_node("Bar/Row/ScoreLabel") as Label
	var combo_label := top.get_node("Bar/Row/ComboLabel") as Label
	combo_label.hide()
	time_label = top.get_node("Bar/Row/TimeLabel") as Label
	var settings_button := top.get_node("Bar/Row/SettingsButton") as Button
	settings_button.pressed.connect(func(): AudioSettings.open_settings())
	var setup := top.get_node("SetupControls") as VBoxContainer
	var title := _make_label("스피드 훈련", 26)
	setup.add_child(title)
	hint_label = top.get_node("StatusLabel") as Label
	hint_label.text = "버튼을 빠르게 연속으로 눌러 게이지를 100%까지 채우세요!"
	gauge_control = hud.get_node("GaugeControl") as Control
	gauge_value_label = hud.get_node("GaugeValueLabel") as Label
	action_button = hud.get_node("Bottom/ActionButton") as Button
	result_panel = hud.get_node("ResultPanel") as PanelContainer
	result_label = hud.get_node("ResultPanel/ResultBox/ResultLabel") as Label
	retry_button = hud.get_node("ResultPanel/ResultBox/RetryButton") as Button
	var back := hud.get_node("ResultPanel/ResultBox/BackButton") as Button

	gauge_control.draw.connect(_draw_gauge)
	action_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	action_button.pressed.connect(_on_run_pressed)
	retry_button.pressed.connect(_retry_training)
	back.pressed.connect(func(): SceneRouter.go("res://scenes/training.tscn"))

	_start_round()


func _exit_tree() -> void:
	AudioSettings.install_settings_button()

func _build_blocked_screen(message: String) -> void:
	var panel := VBoxContainer.new()
	panel.anchor_left = 0.08
	panel.anchor_right = 0.92
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_top = -90
	panel.offset_bottom = 90
	panel.add_child(_make_label(message, 20))
	var back := Button.new()
	back.text = "훈련 목록으로"
	back.pressed.connect(func(): SceneRouter.go("res://scenes/training.tscn"))
	panel.add_child(back)
	add_child(panel)

func _build_no_fitness() -> void:
	var panel := VBoxContainer.new()
	panel.anchor_left = 0.08
	panel.anchor_right = 0.92
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_top = -90
	panel.offset_bottom = 90
	panel.add_child(_make_label("훈련 포인트가 부족합니다. 훈련에는 5P가 필요합니다.", 20))
	var back := Button.new()
	back.text = "훈련 목록으로"
	back.pressed.connect(func(): SceneRouter.go("res://scenes/training.tscn"))
	panel.add_child(back)
	add_child(panel)

func _make_label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#F3F5F2"))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label

func _start_round() -> void:
	remaining = ROUND_DURATION
	gauge = 0.0
	score = 0.0
	presses = 0
	full_gauge_time = 0.0
	running = true
	result_shown = false
	_reset_training_camera()
	if is_instance_valid(result_panel):
		result_panel.visible = false
	if is_instance_valid(action_button):
		action_button.disabled = false
	_update_hud()
	if is_instance_valid(gauge_control):
		gauge_control.queue_redraw()

func _process(delta: float) -> void:
	if not running:
		return
	remaining = maxf(0.0, remaining - delta)
	if gauge >= 99.0:
		full_gauge_time += delta
		score += FULL_GAUGE_SCORE_PER_SECOND * delta
	gauge = maxf(0.0, gauge - _get_gauge_decay_rate() * delta)
	_update_hud()
	if is_instance_valid(gauge_control):
		gauge_control.queue_redraw()
	if is_instance_valid(front_roller):
		front_roller.rotation.x += delta * (1.0 + gauge / 100.0 * 8.0)
	if is_instance_valid(rear_roller):
		rear_roller.rotation.x += delta * (1.0 + gauge / 100.0 * 8.0)
	_update_running_camera(delta)
	if remaining <= 0.0:
		_finish_round()

func _update_running_camera(delta: float) -> void:
	if not is_instance_valid(training_camera):
		return
	var intensity := clampf(gauge / 100.0, 0.0, 1.0)
	if not running:
		intensity = 0.0
	camera_shake_phase += delta * lerpf(7.0, 15.0, intensity)
	var vertical_bob := absf(sin(camera_shake_phase)) * 0.045 * intensity
	var horizontal_sway := sin(camera_shake_phase * 0.5) * 0.018 * intensity
	var pitch_bob := sin(camera_shake_phase) * 0.006 * intensity
	var target_position := camera_base_position + Vector3(horizontal_sway, vertical_bob, 0.0)
	var target_rotation := camera_base_rotation + Vector3(pitch_bob, 0.0, -horizontal_sway * 0.12)
	training_camera.position = training_camera.position.lerp(target_position, minf(1.0, delta * 12.0))
	training_camera.rotation = training_camera.rotation.lerp(target_rotation, minf(1.0, delta * 12.0))

func _reset_training_camera() -> void:
	if is_instance_valid(training_camera):
		training_camera.position = camera_base_position
		training_camera.rotation = camera_base_rotation
	camera_shake_phase = 0.0

func _on_run_pressed() -> void:
	if not running or result_shown:
		return
	presses += 1
	var gain := _get_gauge_gain_per_press()
	gauge = minf(100.0, gauge + gain)
	if gauge >= 100.0:
		hint_label.text = "최고 속도 유지 중! 매우 빠르게 연속 입력하세요!"
		hint_label.add_theme_color_override("font_color", Color("#FFE36A"))
	elif gauge >= 90.0:
		hint_label.text = "90% 돌파! 게이지가 빠르게 떨어집니다. 쉬지 말고 연타하세요!"
		hint_label.add_theme_color_override("font_color", Color("#FF806B"))
	elif gauge >= 60.0:
		hint_label.text = "속도가 붙었습니다! 더 빠른 연속 입력이 필요합니다."
		hint_label.add_theme_color_override("font_color", Color("#FFD36A"))
	else:
		hint_label.text = "좋아요! 초반에는 게이지가 빠르게 올라갑니다."
		hint_label.add_theme_color_override("font_color", Color("#F3F5F2"))
	_update_hud()
	if is_instance_valid(gauge_control):
		gauge_control.queue_redraw()

func _get_gauge_gain_per_press() -> float:
	var base_gain := GAUGE_GAIN_HIGH if gauge >= 90.0 else (GAUGE_GAIN_MID if gauge >= 60.0 else GAUGE_GAIN_LOW)
	var player_data := GameState.get_player()
	var rapid := GameData.get_equipped_skill_level(player_data, "rapid")
	var quick_step := GameData.get_equipped_skill_level(player_data, "quick_step")
	return base_gain * (1.0 + _as_float(rapid) * 0.04 + _as_float(quick_step) * 0.03)

func _get_gauge_decay_rate() -> float:
	var base_decay := GAUGE_DECAY_HIGH if gauge >= 90.0 else (GAUGE_DECAY_MID if gauge >= 60.0 else GAUGE_DECAY_LOW)
	var player_data := GameState.get_player()
	var press_proven := GameData.get_equipped_skill_level(player_data, "press_proven")
	return base_decay * (1.0 - _as_float(press_proven) * 0.035)

func _draw_gauge() -> void:
	if not is_instance_valid(gauge_control):
		return
	var w := gauge_control.size.x
	var h := gauge_control.size.y
	if w <= 0.0 or h <= 0.0:
		return
	var bar_width := 42.0
	var center_x := w * 0.5
	var top := h * 0.04
	var bottom := h * 0.96
	var track_height := bottom - top
	var track_rect := Rect2(center_x - bar_width * 0.5, top, bar_width, track_height)
	gauge_control.draw_rect(track_rect, Color("#293441"))
	var fill_height := track_height * gauge / 100.0
	var fill_rect := Rect2(center_x - bar_width * 0.5, bottom - fill_height, bar_width, fill_height)
	var fill_color := Color("#F3D34A") if gauge >= 100.0 else Color("#35C78A")
	gauge_control.draw_rect(fill_rect, fill_color)
	gauge_control.draw_rect(track_rect, Color("#E5EDF5"), false, 2.5)
	gauge_control.draw_line(Vector2(center_x - 30.0, top), Vector2(center_x + 30.0, top), Color.WHITE, 2.0)
	gauge_control.draw_line(Vector2(center_x - 30.0, bottom), Vector2(center_x + 30.0, bottom), Color.WHITE, 2.0)

func _update_hud() -> void:
	if is_instance_valid(score_label):
		score_label.text = "점수 %d  ·  최고 속도 %.1f초" % [roundi(score), full_gauge_time]
	if is_instance_valid(time_label):
		time_label.text = "%02d초" % ceili(remaining)
	if is_instance_valid(gauge_value_label):
		gauge_value_label.text = "%d%%" % roundi(gauge)

func _finish_round() -> void:
	if result_shown:
		return
	running = false
	result_shown = true
	_reset_training_camera()
	if is_instance_valid(action_button):
		action_button.disabled = true
	var xp := maxi(10, roundi(score / 100.0) + 10)
	var growth_xp := maxi(1, roundi(_as_float(xp) * 0.25))
	var reward := GameState.complete_training_reward(
		xp, STAT_KEY, growth_xp, SECONDARY_STAT_KEY, roundi(_as_float(growth_xp) * 0.60), FITNESS_COST,
		{
			"category": "훈련",
			"training": "스피드 훈련",
			"stat_key": STAT_KEY,
			"score": roundi(score),
			"grade": _get_grade(),
			"xp": xp,
			"presses": presses,
			"full_gauge_time": full_gauge_time
		},
		[{"key": TERTIARY_STAT_KEY, "xp": roundi(_as_float(growth_xp) * 0.35)}]
	)
	if not bool(reward.get("success", false)):
		push_error("스피드 훈련 보상 처리 실패: " + str(reward.get("reason", "알 수 없는 오류")))
		result_label.text = "보상 저장에 실패했습니다.\n커리어 데이터가 변경되지 않았습니다."
		result_panel.visible = true
		hint_label.text = "저장 실패"
		return
	var growth: Dictionary = reward.get("growth", {})
	var progress_lines: Array[String] = []
	for entry in growth.get("growth_entries", []):
		var entry_key := str(entry.get("key", ""))
		progress_lines.append("%s EXP +%d" % [str(GameData.STAT_LABELS.get(entry_key, entry_key)), int(entry.get("xp", 0))])
	var growth_text := ""
	if not progress_lines.is_empty():
		growth_text = "\n성장 EXP: " + " / ".join(PackedStringArray(progress_lines))
	for gain in growth.get("gains", []):
		growth_text += "\n%s +%.2f (현재 %.2f)" % [str(gain.get("label", STAT_LABEL)), float(gain.get("amount", 0.0)), float(gain.get("value", 0.0))]
	if growth_text.is_empty():
		growth_text = "\n능력치 성장 EXP가 누적되었습니다."
	result_label.text = "스피드 훈련 결과\n등급 %s   총점 %d\n최고 속도 유지 %.1f초\n버튼 입력 %d회\nEXP +%d%s" % [_get_grade(), roundi(score), full_gauge_time, presses, xp, growth_text]
	result_panel.visible = true
	if is_instance_valid(retry_button):
		retry_button.disabled = true
		retry_button.text = "3일 내 동일 훈련 불가"
	hint_label.text = "훈련 종료"

func _get_grade() -> String:
	if full_gauge_time >= 15.0:
		return "S"
	if full_gauge_time >= 10.0:
		return "A"
	if full_gauge_time >= 5.0:
		return "B"
	return "C"

func _retry_training() -> void:
	var availability := GameState.can_train("스피드 훈련")
	if not bool(availability.get("success", false)):
		result_label.text = str(availability.get("reason", "훈련할 수 없습니다."))
		return
	if GameState.get_training_points() < FITNESS_COST:
		result_label.text = "훈련 포인트가 부족합니다. 커리어 보드에서 휴식하세요."
		return
	_start_round()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Z or event.keycode == KEY_SPACE:
			_on_run_pressed()
			get_viewport().set_input_as_handled()
