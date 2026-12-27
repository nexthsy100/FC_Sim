extends "res://scripts/ui_base.gd"

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 3D 역기와 세로 왕복 타이밍 게이지를 사용하는 근력 훈련.

const ROUND_DURATION := 45.0
const FITNESS_COST := 5
const GAUGE_MIN_X := 0.12
const GAUGE_MAX_X := 0.88
const YELLOW_HALF_WIDTH := 0.055
const RED_OUTER_WIDTH := 0.12
const YELLOW_SHRINK_PER_COMBO := 0.002
const RED_GROW_PER_COMBO := 0.006
const MIN_YELLOW_HALF_WIDTH := 0.035
const MAX_RED_OUTER_WIDTH := 0.18
const YELLOW_SCORE := 1000
const RED_SCORE := 300
const COMBO_BONUS_STEP := 100
const LIFT_DURATION := 0.72
const YELLOW_LIFT_HEIGHT := 0.82
const RED_LIFT_HEIGHT := 0.28
const LIFT_TILT_RADIANS := 0.035
const JUDGMENT_FLASH_DURATION := 0.26

var training_title := "근력 웨이트 트레이닝"
var stat_key := "strength"
var stat_label := "근력"
const SECONDARY_STAT_KEY := "stamina"
const TRAINING_TOP_HUD_SCENE: PackedScene = preload("res://scenes/training3d/ui/training_top_hud.tscn")

var elapsed := 0.0
var remaining := ROUND_DURATION
var gauge_x := 0.5
var target_center := 0.5
var previous_target_center := -1.0
var target_flash := 0.0
var pending_target_randomize := false
var judgment_flash_color := Color("#FFFFFF")
var lift_height := 0.0
var barbell_base_y := 1.05
var barbell_base_rotation := Vector3.ZERO
var score := 0
var attempts := 0
var yellow_hits := 0
var red_hits := 0
var misses := 0
var combo := 0
var best_combo := 0
var running := false
var result_shown := false
var lift_remaining := 0.0
var barbell: Node3D

var score_label: Label
var time_label: Label
var hint_label: Label
var timing_button: Button
var result_panel: PanelContainer
var result_label: Label
var retry_button: Button
var combo_feedback_label: Label
var combo_feedback_tween: Tween
var gauge_control: Control

func build_screen() -> void:
	# UIBase._ready()가 공통 설정 버튼과 모바일 테마를 처리한다.
	barbell = get_node_or_null("WorldView/SubViewport/World/Barbell") as Node3D
	if is_instance_valid(barbell):
		barbell_base_y = barbell.position.y
		barbell_base_rotation = barbell.rotation
	var availability := GameState.can_train(training_title)
	if not bool(availability.get("success", false)):
		_build_blocked_screen(str(availability.get("reason", "훈련할 수 없습니다.")))
		return
	var player: Dictionary = GameState.get_player()
	if int(player.get("fitness", 100)) < FITNESS_COST:
		_build_no_fitness()
		return

	# 근력 전용 게이지/타이밍 조작은 유지하고 상단 정보·설정·포기 버튼은 공용 HUD를 사용한다.
	AudioSettings.hide_settings_button()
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
	setup.add_child(_make_label(training_title, 26))
	hint_label = top.get_node("StatusLabel") as Label
	hint_label.text = "노란색 중앙을 맞추면 콤보가 이어집니다."
	combo_feedback_label = _make_label("", 22)
	combo_feedback_label.custom_minimum_size = Vector2(0, 34)
	combo_feedback_label.visible = false
	setup.add_child(combo_feedback_label)

	gauge_control = Control.new()
	gauge_control.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	gauge_control.offset_left = 22
	gauge_control.offset_right = 142
	gauge_control.offset_top = 148
	gauge_control.offset_bottom = -148
	gauge_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge_control.draw.connect(_draw_gauge)
	add_child(gauge_control)

	var legend := _make_label("노란색: 고득점 + 콤보     붉은색: 저득점     회색: 0점", 16)
	legend.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	legend.offset_left = 12
	legend.offset_right = -12
	legend.offset_top = -116
	legend.offset_bottom = -84
	add_child(legend)

	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 24
	bottom.offset_right = -24
	bottom.offset_top = -78
	bottom.offset_bottom = -16
	bottom.alignment = BoxContainer.ALIGNMENT_END
	add_child(bottom)
	timing_button = Button.new()
	timing_button.text = "들어 올리기!"
	timing_button.custom_minimum_size = Vector2(280, 68)
	timing_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	timing_button.add_theme_font_size_override("font_size", 26)
	# 기본 Button은 버튼을 뗄 때 pressed가 발생하므로, 누르는 순간 판정하도록 변경.
	timing_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	timing_button.pressed.connect(_on_timing_pressed)
	bottom.add_child(timing_button)

	result_panel = PanelContainer.new()
	result_panel.visible = false
	result_panel.custom_minimum_size = Vector2(0, 360)
	result_panel.anchor_left = 0.06
	result_panel.anchor_right = 0.94
	result_panel.anchor_top = 0.5
	result_panel.anchor_bottom = 0.5
	result_panel.offset_left = 0.0
	result_panel.offset_right = 0.0
	result_panel.offset_top = -180.0
	result_panel.offset_bottom = 180.0
	add_child(result_panel)
	var result_box := VBoxContainer.new()
	result_box.add_theme_constant_override("separation", 12)
	result_panel.add_child(result_box)
	result_label = _make_label("훈련 결과", 21)
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_box.add_child(result_label)
	retry_button = Button.new()
	retry_button.text = "다시 훈련"
	retry_button.pressed.connect(_retry_training)
	result_box.add_child(retry_button)
	var back := Button.new()
	back.text = "훈련 목록으로"
	back.pressed.connect(func(): SceneRouter.go("res://scenes/training.tscn"))
	result_box.add_child(back)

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
	panel.custom_minimum_size = Vector2(0, 180)
	panel.anchor_left = 0.08
	panel.anchor_right = 0.92
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = 0.0
	panel.offset_right = 0.0
	panel.offset_top = -90.0
	panel.offset_bottom = 90.0
	panel.add_child(_make_label("체력이 부족합니다. 훈련에는 체력 5가 필요합니다.", 20))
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
	elapsed = 0.0
	remaining = ROUND_DURATION
	gauge_x = 0.5
	target_center = 0.5
	previous_target_center = -1.0
	_randomize_target_zone()
	target_flash = 0.0
	pending_target_randomize = false
	judgment_flash_color = Color("#FFFFFF")
	lift_height = 0.0
	score = 0
	attempts = 0
	yellow_hits = 0
	red_hits = 0
	misses = 0
	combo = 0
	best_combo = 0
	lift_remaining = 0.0
	if is_instance_valid(barbell):
		barbell.position.y = barbell_base_y
		barbell.rotation = barbell_base_rotation
	result_shown = false
	running = true
	if is_instance_valid(result_panel):
		result_panel.visible = false
	if is_instance_valid(combo_feedback_label):
		combo_feedback_label.visible = false
	if is_instance_valid(timing_button):
		timing_button.disabled = false
	_update_hud()
	if is_instance_valid(gauge_control):
		gauge_control.queue_redraw()

func _process(delta: float) -> void:
	if not running:
		return
	elapsed += delta
	remaining = maxf(0.0, ROUND_DURATION - elapsed)
	gauge_x = 0.5 + sin(elapsed * 2.35) * 0.38
	if lift_remaining > 0.0:
		lift_remaining = maxf(0.0, lift_remaining - delta)
		if is_instance_valid(barbell):
			var lift_progress: float = 1.0 - lift_remaining / LIFT_DURATION
			var lift_curve: float = sin(lift_progress * PI)
			var tilt_curve: float = sin(lift_progress * TAU)
			barbell.position.y = barbell_base_y + lift_curve * lift_height
			barbell.rotation = barbell_base_rotation + Vector3(0.0, 0.0, tilt_curve * LIFT_TILT_RADIANS)
			if lift_remaining <= 0.0:
				barbell.position.y = barbell_base_y
				barbell.rotation = barbell_base_rotation
	elif is_instance_valid(barbell):
		barbell.position.y = barbell_base_y
		barbell.rotation = barbell_base_rotation
	if target_flash > 0.0:
		target_flash = maxf(0.0, target_flash - delta)
		if target_flash <= 0.0 and pending_target_randomize:
			pending_target_randomize = false
			_randomize_target_zone()
	_update_hud()
	if is_instance_valid(gauge_control):
		gauge_control.queue_redraw()
	if remaining <= 0.0:
		_finish_round()

func _draw_gauge() -> void:
	if not is_instance_valid(gauge_control):
		return
	var w := gauge_control.size.x
	var h := gauge_control.size.y
	if w <= 0.0 or h <= 0.0:
		return

	var center_x := w * 0.5
	var top := h * 0.08
	var bottom := h * 0.92
	var track_height := bottom - top
	var target_y: float = lerpf(bottom, top, (target_center - GAUGE_MIN_X) / (GAUGE_MAX_X - GAUGE_MIN_X))
	var bar_width := 42.0
	var scale := track_height / (GAUGE_MAX_X - GAUGE_MIN_X)
	var yellow_half_width := _get_yellow_half_width()
	var red_outer_width := _get_red_outer_width()
	var yellow_height := yellow_half_width * scale
	var red_height := (red_outer_width - yellow_half_width) * scale
	var bar_rect := Rect2(center_x - bar_width * 0.5, top, bar_width, track_height)
	gauge_control.draw_rect(bar_rect, Color("#343B46"))
	gauge_control.draw_rect(Rect2(center_x - bar_width * 0.5, target_y - yellow_height - red_height, bar_width, red_height), Color("#B93632"))
	gauge_control.draw_rect(Rect2(center_x - bar_width * 0.5, target_y - yellow_height, bar_width, yellow_height * 2.0), Color("#F4D23F"))
	gauge_control.draw_rect(Rect2(center_x - bar_width * 0.5, target_y + yellow_height, bar_width, red_height), Color("#B93632"))
	gauge_control.draw_rect(bar_rect, Color("#D7DEE8"), false, 2.5)

	if target_flash > 0.0:
		var flash_alpha: float = clampf(target_flash / JUDGMENT_FLASH_DURATION, 0.0, 1.0)
		var flash_color := Color(judgment_flash_color.r, judgment_flash_color.g, judgment_flash_color.b, flash_alpha * 0.88)
		gauge_control.draw_rect(Rect2(center_x - bar_width * 0.78, target_y - yellow_height - red_height, bar_width * 1.56, (yellow_height + red_height) * 2.0), flash_color, false, 3.0)

	gauge_control.draw_line(Vector2(center_x - 30.0, top), Vector2(center_x + 30.0, top), Color.WHITE, 2.0)
	gauge_control.draw_line(Vector2(center_x - 30.0, bottom), Vector2(center_x + 30.0, bottom), Color.WHITE, 2.0)

	var marker_y: float = lerpf(bottom, top, (gauge_x - GAUGE_MIN_X) / (GAUGE_MAX_X - GAUGE_MIN_X))
	var marker_feedback := judgment_flash_color if target_flash > 0.0 else Color(0.35, 0.85, 1.0)
	var marker_alpha := clampf(target_flash / JUDGMENT_FLASH_DURATION, 0.0, 1.0)
	gauge_control.draw_line(Vector2(center_x - 48.0, marker_y), Vector2(center_x + 48.0, marker_y), Color(marker_feedback.r, marker_feedback.g, marker_feedback.b, 0.22 + marker_alpha * 0.48), 14.0)
	gauge_control.draw_line(Vector2(center_x - 46.0, marker_y), Vector2(center_x + 46.0, marker_y), Color("#FFFFFF"), 4.0)
	gauge_control.draw_circle(Vector2(center_x, marker_y), 10.0, Color(marker_feedback.r, marker_feedback.g, marker_feedback.b, 0.35 + marker_alpha * 0.55))
	gauge_control.draw_circle(Vector2(center_x, marker_y), 5.5, Color("#FFFFFF"))

func _update_hud() -> void:
	if is_instance_valid(score_label):
		score_label.text = "점수 %d  ·  콤보 x%d  ·  최고 x%d" % [score, combo, best_combo]
	if is_instance_valid(time_label):
		time_label.text = "%02d초" % ceili(remaining)

func _on_timing_pressed() -> void:
	if not running or result_shown:
		return
	attempts += 1
	var previous_combo: int = combo
	var distance := absf(gauge_x - target_center)
	var points := 0
	var judgment := "실패"
	if distance <= _get_yellow_half_width():
		yellow_hits += 1
		combo += 1
		best_combo = maxi(best_combo, combo)
		points = YELLOW_SCORE + maxi(0, combo - 1) * COMBO_BONUS_STEP
		judgment = "PERFECT"
		_start_barbell_lift(YELLOW_LIFT_HEIGHT)
	elif distance <= _get_red_outer_width():
		red_hits += 1
		combo = 0
		points = RED_SCORE
		judgment = "GOOD"
		_start_barbell_lift(RED_LIFT_HEIGHT)
	else:
		misses += 1
		combo = 0
	score += points
	hint_label.text = "%s   +%d점%s" % [judgment, points, ("   콤보 x%d" % combo) if combo > 0 else ""]
	if judgment == "PERFECT":
		judgment_flash_color = Color("#FFE36A")
		hint_label.add_theme_color_override("font_color", Color("#FFE36A"))
		if combo >= 2:
			_show_combo_feedback("COMBO x%d   +%d BONUS" % [combo, (combo - 1) * COMBO_BONUS_STEP], Color("#FFE36A"))
		else:
			_show_combo_feedback("PERFECT!", Color("#FFE36A"))
	elif judgment == "GOOD":
		judgment_flash_color = Color("#FF8178")
		hint_label.add_theme_color_override("font_color", Color("#FF8178"))
		if previous_combo > 0:
			_show_combo_feedback("COMBO BREAK", Color("#FF8178"))
	else:
		judgment_flash_color = Color("#AAB3C0")
		hint_label.add_theme_color_override("font_color", Color("#D4D9E0"))
		if previous_combo > 0:
			_show_combo_feedback("COMBO BREAK", Color("#D4D9E0"))
	pending_target_randomize = true
	target_flash = JUDGMENT_FLASH_DURATION
	_update_hud()
	if is_instance_valid(gauge_control):
		gauge_control.queue_redraw()

func _show_combo_feedback(message: String, color: Color) -> void:
	if not is_instance_valid(combo_feedback_label):
		return
	if is_instance_valid(combo_feedback_tween) and combo_feedback_tween.is_running():
		combo_feedback_tween.kill()
	combo_feedback_label.text = message
	combo_feedback_label.add_theme_color_override("font_color", color)
	combo_feedback_label.modulate = Color.WHITE
	combo_feedback_label.scale = Vector2(1.16, 1.16)
	combo_feedback_label.visible = true
	combo_feedback_tween = create_tween()
	combo_feedback_tween.tween_property(combo_feedback_label, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	combo_feedback_tween.tween_interval(0.42)
	combo_feedback_tween.tween_property(combo_feedback_label, "modulate:a", 0.0, 0.22)
	combo_feedback_tween.tween_callback(func():
		if is_instance_valid(combo_feedback_label):
			combo_feedback_label.visible = false
	)

func _get_yellow_half_width() -> float:
	return maxf(MIN_YELLOW_HALF_WIDTH, YELLOW_HALF_WIDTH - _as_float(combo) * YELLOW_SHRINK_PER_COMBO)

func _get_red_outer_width() -> float:
	return minf(MAX_RED_OUTER_WIDTH, RED_OUTER_WIDTH + _as_float(combo) * RED_GROW_PER_COMBO)

func _randomize_target_zone() -> void:
	var old_center: float = target_center
	var next_center: float = randf_range(0.25, 0.75)
	if previous_target_center >= 0.0:
		var reroll_count := 0
		while absf(next_center - old_center) < 0.18 and reroll_count < 8:
			next_center = randf_range(0.25, 0.75)
			reroll_count += 1
	previous_target_center = old_center
	target_center = next_center

func _start_barbell_lift(height: float) -> void:
	lift_remaining = LIFT_DURATION
	lift_height = height
	if is_instance_valid(barbell):
		barbell.position.y = barbell_base_y
		barbell.rotation = barbell_base_rotation

func _finish_round() -> void:
	if result_shown:
		return
	running = false
	result_shown = true
	lift_remaining = 0.0
	if is_instance_valid(barbell):
		barbell.position.y = barbell_base_y
		barbell.rotation = barbell_base_rotation
	if is_instance_valid(timing_button):
		timing_button.disabled = true
	var ratio := _as_float(yellow_hits + red_hits) / _as_float(attempts) if attempts > 0 else 0.0
	var perfect_ratio := _as_float(yellow_hits) / _as_float(attempts) if attempts > 0 else 0.0
	var grade := "C"
	if ratio >= 0.8:
		grade = "S"
	elif ratio >= 0.6:
		grade = "A"
	elif ratio >= 0.35:
		grade = "B"
	var xp := maxi(10, roundi(_as_float(score) / 100.0) + 10)
	var growth_xp := roundi(_as_float(xp) * 0.25)
	var reward := GameState.complete_training_reward(
		xp, stat_key, growth_xp, SECONDARY_STAT_KEY, roundi(_as_float(growth_xp) * 0.60), FITNESS_COST,
		{
			"category": "훈련",
			"training": training_title,
			"stat_key": stat_key,
			"score": score,
			"grade": grade,
			"xp": xp,
			"attempts": attempts,
			"successes": yellow_hits + red_hits,
			"misses": misses,
			"yellow_hits": yellow_hits,
			"red_hits": red_hits,
			"best_combo": best_combo,
			"accuracy_percent": ratio * 100.0,
			"perfect_accuracy_percent": perfect_ratio * 100.0
		},
		[
			{"key": "jumping", "xp": roundi(_as_float(growth_xp) * 0.35)},
			{"key": "heading", "xp": roundi(_as_float(growth_xp) * 0.20)}
		]
	)
	if not bool(reward.get("success", false)):
		push_error("근력 훈련 보상 처리 실패: " + str(reward.get("reason", "알 수 없는 오류")))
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
		growth_text += "\n%s +%.3f (현재 %.2f)" % [str(gain.get("label", stat_label)), float(gain.get("amount", 0.0)), float(gain.get("value", 0.0))]
	if growth_text.is_empty():
		growth_text = "\n능력치 성장 EXP가 누적되었습니다."
	result_label.text = "%s 훈련 결과\n등급 %s   총점 %d\n노란색 적중 %d회   붉은색 적중 %d회   실패 %d회\n전체 성공률 %.1f%%   노란색 적중률 %.1f%%\n최고 콤보 x%d   총 입력 %d회\nEXP +%d%s" % [training_title, grade, score, yellow_hits, red_hits, misses, ratio * 100.0, perfect_ratio * 100.0, best_combo, attempts, xp, growth_text]
	result_panel.visible = true
	if is_instance_valid(retry_button):
		retry_button.disabled = true
		retry_button.text = "3일 내 동일 훈련 불가"
	hint_label.text = "훈련 종료"
	if is_instance_valid(combo_feedback_label):
		combo_feedback_label.visible = false

func _retry_training() -> void:
	var availability := GameState.can_train(training_title)
	if not bool(availability.get("success", false)):
		result_label.text = str(availability.get("reason", "훈련할 수 없습니다."))
		return
	var player: Dictionary = GameState.get_player()
	if int(player.get("fitness", 100)) < FITNESS_COST:
		result_label.text = "체력이 부족합니다. 훈련 목록으로 돌아가세요."
		return
	_start_round()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Z or event.keycode == KEY_SPACE:
			_on_timing_pressed()
			get_viewport().set_input_as_handled()
