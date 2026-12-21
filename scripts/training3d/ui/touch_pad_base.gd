class_name TouchPadBase
extends Control
## 터치 패드 공통 입력 처리. 한 번에 한 손가락만 추적하고, 패드마다 독립적으로 동작하므로
## 여러 패드를 동시에(멀티터치) 쓸 수 있다. 데스크톱에서는 마우스 왼쪽 버튼으로 같은 동작을 한다.
## 서브클래스는 _pad_down / _pad_move / _pad_up 만 구현한다.

const NO_TOUCH := -2
const MOUSE_TOUCH := -1

var active_index: int = NO_TOUCH
var pad_enabled: bool = true

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

func is_pressed() -> bool:
	return active_index != NO_TOUCH

func _pad_down(_pos: Vector2) -> void:
	pass

func _pad_move(_pos: Vector2, _relative: Vector2) -> void:
	pass

func _pad_up() -> void:
	pass

## 눌린 상태를 강제로 해제한다(화면이 가려지거나 비활성화될 때).
func release_pad() -> void:
	if active_index != NO_TOUCH:
		active_index = NO_TOUCH
		_pad_up()

func _begin(index: int, pos: Vector2) -> bool:
	if not pad_enabled or active_index != NO_TOUCH:
		return false
	active_index = index
	_pad_down(pos)
	return true

func _end(index: int) -> bool:
	if index != active_index:
		return false
	active_index = NO_TOUCH
	_pad_up()
	return true

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _begin(touch.index, touch.position):
				accept_event()
		elif _end(touch.index):
			accept_event()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == active_index:
			_pad_move(drag.position, drag.relative)
			accept_event()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		# 터치에서 자동 생성된 마우스 이벤트는 ScreenTouch 와 중복이므로 무시한다.
		if button.device == InputEvent.DEVICE_ID_EMULATION or button.button_index != MOUSE_BUTTON_LEFT:
			return
		if button.pressed:
			if _begin(MOUSE_TOUCH, button.position):
				accept_event()
		elif _end(MOUSE_TOUCH):
			accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if motion.device != InputEvent.DEVICE_ID_EMULATION and active_index == MOUSE_TOUCH:
			_pad_move(motion.position, motion.relative)
			accept_event()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		release_pad()
	elif what == NOTIFICATION_PREDELETE:
		active_index = NO_TOUCH

func _exit_tree() -> void:
	release_pad()

## 원형 패드는 모서리 터치를 아래 컨트롤(조준 레이어 등)로 넘긴다.
func _circular_hit(point: Vector2) -> bool:
	var radius := minf(size.x, size.y) * 0.5
	return point.distance_to(size * 0.5) <= radius
