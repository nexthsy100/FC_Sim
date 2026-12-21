class_name TouchAimLayer
extends "res://scripts/training3d/ui/touch_pad_base.gd"
## 화면 전체를 덮는 투명 레이어. 빈 곳을 좌우로 끌면 조준 방향이 바뀐다.
## 패드/버튼은 이 레이어보다 위에 놓여 먼저 터치를 받는다.

signal dragged(delta_x: float)

func _init() -> void:
	super._init()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _pad_move(_pos: Vector2, relative: Vector2) -> void:
	dragged.emit(relative.x)
