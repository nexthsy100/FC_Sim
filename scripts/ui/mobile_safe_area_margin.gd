extends MarginContainer

func _as_float(value: Variant, fallback: float = 0.0) -> float:
	if value is int:
		return value * 1.0
	if value is float:
		return value
	if value is String:
		return value.to_float()
	return fallback

## Applies Android/iOS display cutout and system-bar safe bounds.
## Desktop windows use viewport-relative fallback margins instead of monitor coordinates.

const HORIZONTAL_INSET_RATIO := 0.025
const VERTICAL_INSET_RATIO := 0.015

func _ready() -> void:
	var viewport := get_viewport()
	if viewport and not viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.connect(_apply_safe_area)
	call_deferred("_apply_safe_area")

func _apply_safe_area() -> void:
	# A desktop game window can be smaller than, and offset within, the monitor.
	# Monitor safe-area coordinates therefore must not be converted into window anchors.
	var platform := OS.get_name()
	if platform != "Android" and platform != "iOS":
		_set_fallback_anchors()
		return

	var screen_size: Vector2i = DisplayServer.screen_get_size()
	if screen_size.x <= 0 or screen_size.y <= 0:
		_set_fallback_anchors()
		return

	var safe_rect: Rect2i = DisplayServer.get_display_safe_area()
	if safe_rect.size.x <= 0 or safe_rect.size.y <= 0:
		_set_fallback_anchors()
		return

	var safe_left := clampf(_as_float(safe_rect.position.x) / _as_float(screen_size.x), 0.0, 0.2)
	var safe_top := clampf(_as_float(safe_rect.position.y) / _as_float(screen_size.y), 0.0, 0.2)
	var safe_right := clampf(_as_float(safe_rect.end.x) / _as_float(screen_size.x), 0.8, 1.0)
	var safe_bottom := clampf(_as_float(safe_rect.end.y) / _as_float(screen_size.y), 0.8, 1.0)

	var safe_width := maxf(0.5, safe_right - safe_left)
	var safe_height := maxf(0.5, safe_bottom - safe_top)
	var horizontal_inset := minf(HORIZONTAL_INSET_RATIO, safe_width * 0.04)
	var vertical_inset := minf(VERTICAL_INSET_RATIO, safe_height * 0.03)

	anchor_left = safe_left + horizontal_inset
	anchor_top = safe_top + vertical_inset
	anchor_right = safe_right - horizontal_inset
	anchor_bottom = safe_bottom - vertical_inset
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0

func _set_fallback_anchors() -> void:
	anchor_left = HORIZONTAL_INSET_RATIO
	anchor_top = VERTICAL_INSET_RATIO
	anchor_right = 1.0 - HORIZONTAL_INSET_RATIO
	anchor_bottom = 1.0 - VERTICAL_INSET_RATIO
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
