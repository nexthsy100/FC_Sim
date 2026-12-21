extends "res://scripts/training3d/FinishingTraining25D.gd"
## 중거리 슛: 골결정력 훈련의 타깃/골 판정/점수 흐름을 재사용하고 시작 거리만 늘린다.

func _ready() -> void:
	# 중거리 슛은 시작 위치가 멀기 때문에 공-골대 정렬 카메라를 사용한다.
	use_world_camera_transform = false
	super._ready()


func _load_training_position_config() -> void:
	# FinishingTraining25D._ready()가 공통 초기화를 호출할 때
	# 중거리 전용 위치 설정과 커리어 능력치 키를 먼저 선택한다.
	training_id = "mid_range"
	training_title = "중거리 슛"
	stat_key = "long_shooting"
	super._load_training_position_config()
