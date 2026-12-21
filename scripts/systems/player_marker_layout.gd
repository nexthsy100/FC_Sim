extends RefCounted
class_name PlayerMarkerLayout

const SEARCH_STEP: float = 8.0
const MAX_SEARCH_DISTANCE: float = 192.0
const COLLISION_GAP: Vector2 = Vector2(8.0, 6.0)

static func apply(markers: Array, fitted_rect: Rect2) -> void:
	var placed_rects: Array[Rect2] = []
	for item: Variant in markers:
		if not is_instance_valid(item):
			continue
		var marker: Control = item as Control
		if marker == null or not marker.visible:
			continue

		var normalized: Vector2 = Vector2(0.5, 0.5)
		if marker.has_meta("pitch_normalized_position"):
			var meta_position: Variant = marker.get_meta("pitch_normalized_position")
			if meta_position is Vector2:
				normalized = meta_position

		var marker_size: Vector2 = marker.size
		var desired: Vector2 = fitted_rect.position + normalized * fitted_rect.size - marker_size * 0.5
		var min_position: Vector2 = fitted_rect.position
		var max_position: Vector2 = fitted_rect.end - marker_size
		if max_position.x < min_position.x or max_position.y < min_position.y:
			marker.position = desired
			continue

		desired.x = clampf(desired.x, min_position.x, max_position.x)
		desired.y = clampf(desired.y, min_position.y, max_position.y)
		var best_position: Vector2 = desired
		var best_score: float = INF
		var search_steps: int = int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))

		for y_step: int in range(-search_steps, search_steps + 1):
			for x_step: int in range(-search_steps, search_steps + 1):
				var offset: Vector2 = Vector2(float(x_step), float(y_step)) * SEARCH_STEP
				var candidate: Vector2 = desired + offset
				if candidate.x < min_position.x or candidate.y < min_position.y:
					continue
				if candidate.x > max_position.x or candidate.y > max_position.y:
					continue
				var candidate_rect: Rect2 = Rect2(candidate - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP)
				var overlaps: bool = false
				for existing_rect: Rect2 in placed_rects:
					if candidate_rect.intersects(existing_rect):
						overlaps = true
						break
				if overlaps:
					continue
				var score: float = offset.length_squared()
				if score < best_score:
					best_score = score
					best_position = candidate

		marker.position = best_position
		placed_rects.append(Rect2(best_position - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP))
