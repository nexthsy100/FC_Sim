extends "res://scripts/training3d/touch_training_screen.gd"


func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 골 결정력 3D 훈련 화면. 터치 조작/레이아웃은 공용 화면(touch_training_screen.gd)이 처리한다.

const WORLD_SCENE = preload("res://scenes/training3d/worlds/finishing_training_3d_world.tscn")
const FINISHING_TOUCH_CONTROLS_SCENE = preload("res://scenes/training3d/ui/finishing_touch_controls.tscn")

func _touch_controls_scene() -> PackedScene:
	return FINISHING_TOUCH_CONTROLS_SCENE

func _world_scene() -> PackedScene:
	return WORLD_SCENE

## 골 결정력 훈련은 공을 중심으로 조작부를 배치한다.
## 조준은 화면 드래그로 처리하고, 공 주변에는 임팩트 패드와 슈팅 버튼만 둔다.
func _build_pads(overlay: Control) -> void:
	# 터치 UI 배치와 크기는 별도 씬에서 편집한다.
	pads_root = _touch_controls_scene().instantiate() as Control
	pads_root.name = "Pads"
	overlay.add_child(pads_root)

	impact_pad = pads_root.get_node("ImpactPad") as Control
	charge_button = pads_root.get_node("ShootButton") as Control
	impact_pad.contact_changed.connect(_on_impact_changed)
	charge_button.pressed_down.connect(_on_charge_down)
	charge_button.released.connect(_on_charge_up)


func _after_stage_built() -> void:
	# 슈팅 후에는 공을 따라가는 HUD를 숨기고, 다음 공이 초기화되면 다시 표시한다.
	hud.hide_while_ball_moving = true
	if is_instance_valid(status_label):
		status_label.text = "화면을 좌우로 드래그해 방향을 조절하고 공 주변 패드로 임팩트를 설정한 뒤 슈팅하세요."
	var back_button := stage.find_child("BackButton", true, false) as Button
	if back_button:
		back_button.custom_minimum_size = Vector2(48.0, 0.0)
	var top_box := stage.find_child("TopBox", true, false) as VBoxContainer
	if top_box:
		top_box.add_theme_constant_override("separation", 5)


func _title_text() -> String:
	return "골 결정력 3D 훈련"

func _subtitle_text() -> String:
	return "골키퍼 없이 타깃 패널 파괴와 실제 골 성공 점수를 획득하는 훈련"

func _history_name() -> String:
	return "골 결정력 3D"

func _training_name() -> String:
	return "골 결정력"

func _kicker_attributes(stats: Dictionary) -> Dictionary:
	return {
		"long_shooting": int(stats.get("long_shooting", 60)),
		"shooting": int(stats.get("shooting", 60)),
		"free_kick_accuracy": 99,
		"curve": int(stats.get("curve", stats.get("ball_control", 60))),
		"shot_power": int(stats.get("shooting", 60))
	}

func _result_text(grade: String, final_score: int, xp: int, result_data: Dictionary) -> String:
	var target_count := int(result_data.get("target_panels_broken", 0))
	var goal_points := int(result_data.get("goal_base_points", 0))
	var target_bonus := int(result_data.get("target_bonus_points", 0))
	return "등급 %s · 점수 %d · 경험치 +%d\n시도 %d회 · 득점 %d회 · 성공률 %.1f%%\n타깃 파괴 %d개 · 실패 %d회\n골 기본 점수 %d점 · 타깃 보너스 %d점\n골 결정력 훈련 결과가 커리어에 반영되었습니다." % [grade, final_score, xp, int(result_data.get("attempts", result_data.get("shots", 0))), int(result_data.get("goals", 0)), _as_float(result_data.get("accuracy_percent", 0.0)), target_count, int(result_data.get("misses", 0)), goal_points, target_bonus]
