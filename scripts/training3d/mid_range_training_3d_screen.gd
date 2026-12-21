extends "res://scripts/training3d/finishing_training_3d_screen.gd"


func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 중거리 슛 화면: 골결정력과 동일한 터치 UI/훈련 흐름을 사용한다.

const MID_RANGE_WORLD_SCENE = preload("res://scenes/training3d/worlds/mid_range_training_3d_world.tscn")
const MID_RANGE_TOUCH_CONTROLS_SCENE = preload("res://scenes/training3d/ui/mid_range_touch_controls.tscn")

func _touch_controls_scene() -> PackedScene:
	return MID_RANGE_TOUCH_CONTROLS_SCENE

func _world_scene() -> PackedScene:
	return MID_RANGE_WORLD_SCENE

func _title_text() -> String:
	return "중거리 슛 3D 훈련"

func _subtitle_text() -> String:
	return "더 먼 거리에서 타깃 패널 파괴와 실제 골 성공 점수를 획득하는 훈련"

func _history_name() -> String:
	return "중거리 슛 3D"

func _training_name() -> String:
	return "중거리 슈팅"

func _kicker_attributes(stats: Dictionary) -> Dictionary:
	return {
		"long_shooting": int(stats.get("long_shooting", 60)),
		"shooting": int(stats.get("shooting", 60)),
		"free_kick_accuracy": 99,
		"curve": int(stats.get("curve", stats.get("ball_control", 60))),
		"shot_power": int(stats.get("long_shooting", stats.get("shooting", 60)))
	}

func _result_text(grade: String, final_score: int, xp: int, result_data: Dictionary) -> String:
	var target_count := int(result_data.get("target_panels_broken", 0))
	var goal_points := int(result_data.get("goal_base_points", 0))
	var target_bonus := int(result_data.get("target_bonus_points", 0))
	return "등급 %s · 점수 %d · 경험치 +%d\n시도 %d회 · 득점 %d회 · 성공률 %.1f%%\n타깃 파괴 %d개 · 실패 %d회\n골 기본 점수 %d점 · 타깃 보너스 %d점\n중거리 슛 훈련 결과가 커리어에 반영되었습니다." % [grade, final_score, xp, int(result_data.get("attempts", result_data.get("shots", 0))), int(result_data.get("goals", 0)), _as_float(result_data.get("accuracy_percent", 0.0)), target_count, int(result_data.get("misses", 0)), goal_points, target_bonus]
