extends RefCounted
class_name PlayerMarkerLayout

const SEARCH_STEP := 8.0
const MAX_SEARCH_DISTANCE := 192.0
const COLLISION_GAP := Vector2(8.0, 6.0)

static func apply(markers: Array, fitted_rect: Rect2) -> void:
	var placed_rects: Array[Rect2] = []
	for marker in markers:
		if not is_instance_valid(marker) or not marker is Control or not marker.visible:
			continue
		var normalized := Vector2(0.5, 0.5)
		if marker.has_meta("pitch_normalized_position"):
			normalized = marker.get_meta("pitch_normalized_position")
		elif "normalized_position" in marker:
			normalized = marker.normalized_position
		var marker_size := marker.size
		var desired := fitted_rect.position + normalized * fitted_rect.size - marker_size * 0.5
		var min_position := fitted_rect.position
		var max_position := fitted_rect.end - marker_size
		if max_position.x < min_position.x or max_position.y < min_position.y:
			marker.position = desired
			continue
		desired.x = clampf(desired.x, min_position.x, max_position.x)
		desired.y = clampf(desired.y, min_position.y, max_position.y)

		var best_position := desired
		var best_score := INF
		var search_steps := int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))
		for y_step in range(-search_steps, search_steps + 1):
			for x_step in range(-search_steps, search_steps + 1):
				var offset := Vector2(x_step, y_step) * SEARCH_STEP
				var candidate := desired + offset
				if candidate.x < min_position.x or candidate.y < min_position.y:
					continue
				if candidate.x > max_position.x or candidate.y > max_position.y:
					continue
				var candidate_rect := Rect2(candidate - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP)
				var overlaps := false
				for existing_rect in placed_rects:
					if candidate_rect.intersects(existing_rect):
						overlaps = true
						break
				if overlaps:
					continue
				var score := offset.length_squared()
				if score < best_score:
					best_score = score
					best_position = candidate
		marker.position = best_position
		placed_rects.append(Rect2(best_position - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP))
