extends "res://scripts/training3d/touch_training_screen.gd"

## 공 자동 이동 + 원형 리듬 타이밍 액션을 사용하는 드리블 전용 3D 화면.

const WORLD_SCENE = preload("res://scenes/training3d/worlds/dribbling_training_3d_world.tscn")
const ACTION_PROMPT_SCENE = preload("res://scenes/training3d/ui/dribbling_action_prompt.tscn")
const PROMPT_SIZE := Vector2(460.0, 460.0)

var action_prompt: Control
var action_feedback_label: Label
var current_action_id := ""

func _world_scene() -> PackedScene:
	return WORLD_SCENE

func _title_text() -> String:
	return "드리블 3D 훈련"

func _subtitle_text() -> String:
	return "움직이는 원이 기준 원과 겹칠 때 버튼을 누르세요."

func _history_name() -> String:
	return "드리블 3D"

func _uses_combo() -> bool:
	return true

func _bind_hud() -> void:
	if is_instance_valid(hud):
		hud.visible = false
	if active_training is DribblingTraining25D:
		var dribbling := active_training as DribblingTraining25D
		dribbling.action_prompted.connect(_on_action_prompted)
		dribbling.action_prompt_cleared.connect(_on_action_prompt_cleared)
		dribbling.action_feedback.connect(_on_action_feedback)

func _connect_handler_signals() -> void:
	pass

func _build_pads(overlay: Control) -> void:
	pads_root = Control.new()
	pads_root.name = "DribblingActionLayer"
	pads_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pads_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(pads_root)

	action_feedback_label = Label.new()
	action_feedback_label.text = ""
	action_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_feedback_label.add_theme_font_size_override("font_size", 38)
	action_feedback_label.add_theme_color_override("font_color", Color("#D8B76A"))
	action_feedback_label.set_anchors_preset(Control.PRESET_CENTER)
	action_feedback_label.position = Vector2(-220, -118)
	action_feedback_label.size = Vector2(440, 70)
	action_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pads_root.add_child(action_feedback_label)

	var prompt_instance := ACTION_PROMPT_SCENE.instantiate()
	if prompt_instance == null:
		push_error("[DRIBBLING_UI] Action prompt scene could not be instantiated.")
		return
	action_prompt = prompt_instance as Control
	if action_prompt == null:
		push_error("[DRIBBLING_UI] Action prompt root is not a Control.")
		prompt_instance.queue_free()
		return
	action_prompt.name = "DribblingActionPrompt"
	action_prompt.visible = false
	pads_root.add_child(action_prompt)
	if not action_prompt.has_signal("action_pressed"):
		push_error("[DRIBBLING_UI] Action prompt is missing action_pressed signal.")
		return
	action_prompt.connect("action_pressed", Callable(self, "_on_action_button_pressed"))
	if not action_prompt.has_method("set_action_label") or not action_prompt.has_method("set_progress") or not action_prompt.has_method("set_prompt_visible"):
		push_error("[DRIBBLING_UI] Action prompt is missing required UI methods.")

func _process(_delta: float) -> void:
	if not is_instance_valid(action_prompt) or not action_prompt.visible:
		return
	if active_training is DribblingTraining25D:
		var dribbling := active_training as DribblingTraining25D
		action_prompt.call("set_progress", dribbling.prompt_elapsed / maxf(dribbling.active_prompt_lifetime, 0.01))

func _after_stage_built() -> void:
	if is_instance_valid(status_label):
		status_label.visible = false
	if is_instance_valid(aim_layer):
		aim_layer.visible = false

func _on_action_prompted(action_id: String, label_text: String) -> void:
	if not is_instance_valid(action_prompt):
		return
	current_action_id = action_id
	action_prompt.call("set_action_label", label_text)
	action_prompt.call("set_progress", 0.0)
	action_prompt.call("set_prompt_visible", true)
	var slots := [
		Vector2(0.18, 0.70),
		Vector2(0.50, 0.76),
		Vector2(0.82, 0.70),
		Vector2(0.32, 0.60),
		Vector2(0.68, 0.60)
	]
	var slot: Vector2 = slots[randi_range(0, slots.size() - 1)]
	var viewport_size := get_viewport_rect().size
	var center := Vector2(viewport_size.x * slot.x, viewport_size.y * slot.y)
	var half_size := PROMPT_SIZE * 0.5
	# 큰 원형 UI가 화면 밖으로 잘리지 않도록 배치 위치를 화면 안으로 제한한다.
	center.x = clampf(center.x, half_size.x + 12.0, maxf(half_size.x + 12.0, viewport_size.x - half_size.x - 12.0))
	center.y = clampf(center.y, half_size.y + 12.0, maxf(half_size.y + 12.0, viewport_size.y - half_size.y - 12.0))
	action_prompt.position = center - half_size

func _on_action_button_pressed() -> void:
	if active_training is DribblingTraining25D and not current_action_id.is_empty():
		var dribbling := active_training as DribblingTraining25D
		dribbling.submit_action(current_action_id)

func _on_action_prompt_cleared() -> void:
	current_action_id = ""
	if is_instance_valid(action_prompt):
		action_prompt.call("set_prompt_visible", false)

func _on_action_feedback(message: String, result_type: String) -> void:
	if not is_instance_valid(action_feedback_label):
		return
	action_feedback_label.text = message
	match result_type:
		"perfect":
			action_feedback_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.2))
		"good":
			action_feedback_label.add_theme_color_override("font_color", Color(0.35, 0.95, 0.65))
		_:
			action_feedback_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))

func _secondary_growth_stat_key() -> String:
	return "ball_control"

func _additional_growth_plan() -> Array:
	return [{"key": "agility", "ratio": 0.35}, {"key": "acceleration", "ratio": 0.20}, {"key": "positioning", "ratio": 0.15}]

func _result_text(grade: String, final_score: int, xp: int, result_data: Dictionary) -> String:
	return "등급 %s · 점수 %d · 경험치 +%d\n액션 %d회 · 성공 %d회 · 실패 %d회\nPERFECT %d회 · GOOD %d회\n최종 난이도 %d단계 · 드리블 능력치 성장 결과가 반영되었습니다." % [
		grade,
		final_score,
		xp,
		int(result_data.get("actions", 0)),
		int(result_data.get("successes", 0)),
		int(result_data.get("misses", 0)),
		int(result_data.get("perfects", 0)),
		int(result_data.get("goods", 0)),
		int(result_data.get("difficulty", 1))
	]
