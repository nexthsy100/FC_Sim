extends "res://scripts/training3d/finishing_training_3d_screen.gd"


func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## 바닥 양궁 표적에 공을 떨어뜨려 최초 착지 지점으로 점수를 얻는 크로스 훈련 화면.

const CROSSING_WORLD_SCENE = preload("res://scenes/training3d/worlds/crossing_training_3d_world.tscn")
const CROSSING_TOUCH_CONTROLS_SCENE = preload("res://scenes/training3d/ui/crossing_touch_controls.tscn")

func _touch_controls_scene() -> PackedScene:
	return CROSSING_TOUCH_CONTROLS_SCENE

func _world_scene() -> PackedScene:
	return CROSSING_WORLD_SCENE

func _title_text() -> String:
	return "크로스 3D 훈련"

func _subtitle_text() -> String:
	return "바닥 양궁 표적을 향해 슈팅하고 공의 최초 착지 위치로 점수를 획득합니다."

func _history_name() -> String:
	return "크로스 3D"

func _training_name() -> String:
	return "크로스"

func _history_category() -> String:
	return "훈련"

## 크로스는 패스를 주 능력치로, 볼 컨트롤·시야·패스 세부 능력치를 함께 성장시킨다.
func _secondary_growth_stat_key() -> String:
	return "ball_control"

func _kicker_attributes(stats: Dictionary) -> Dictionary:
	return {
		"shooting": int(stats.get("shooting", 60)),
		"long_shooting": int(stats.get("long_shooting", 60)),
		"passing": int(stats.get("passing", 60)),
		"free_kick_accuracy": int(stats.get("passing", 60)),
		"curve": int(stats.get("curve", stats.get("passing", 60))),
		"shot_power": int(stats.get("shooting", 60))
	}

func _after_stage_built() -> void:
	hud.show_ball_contact_marker = true
	hud.hide_while_ball_moving = true
	if is_instance_valid(status_label):
		status_label.text = "조준과 슈팅 강도를 조절해 바닥 양궁 표적을 맞히세요."

func _result_text(grade: String, final_score: int, xp: int, result_data: Dictionary) -> String:
	return "등급 %s · 점수 %d · 경험치 +%d\n시도 %d회 · 표적 명중 %d회 · 명중률 %.1f%%\n노랑 %d회 · 빨강 %d회 · 파랑 %d회\n검정 %d회 · 흰색 %d회 · 실패 %d회\n크로스 훈련 결과가 커리어에 반영되었습니다." % [
		grade,
		final_score,
		xp,
		int(result_data.get("attempts", 0)),
		int(result_data.get("hits", 0)),
		_as_float(result_data.get("accuracy_percent", 0.0)),
		int(result_data.get("yellow_hits", result_data.get("bullseyes", 0))),
		int(result_data.get("red_hits", 0)),
		int(result_data.get("blue_hits", 0)),
		int(result_data.get("black_hits", 0)),
		int(result_data.get("white_hits", 0)),
		int(result_data.get("misses", 0))
	]
