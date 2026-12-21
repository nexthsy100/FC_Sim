extends RefCounted
## Small shared helpers for portrait-first mobile layouts.

static func responsive_height(viewport_height: float, ratio: float, min_height: float, max_height: float) -> float:
	return clampf(viewport_height * ratio, min_height, max_height)

static func sync_subviewport(frame: Control, viewport: SubViewport) -> void:
	if not is_instance_valid(frame) or not is_instance_valid(viewport):
		return
	var container := viewport.get_parent() as SubViewportContainer
	# stretch=true 상태에서는 컨테이너가 크기/스케일을 관리하므로
	# SubViewport.size를 직접 바꾸면 엔진 경고가 발생한다.
	if container and container.stretch:
		return
	var target_size := frame.size
	if target_size.x < 2.0 or target_size.y < 2.0:
		return
	viewport.size = Vector2i(maxi(1, roundi(target_size.x)), maxi(1, roundi(target_size.y)))
