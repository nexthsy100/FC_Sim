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
		var marker: MatchPlayerMarker = item as MatchPlayerMarker
		if marker == null or not marker.visible:
			continue

		var normalized: Vector2 = marker.normalized_position
		if marker.has_meta("pitch_normalized_position"):
			var meta_position: Variant = marker.get_meta("pitch_normalized_position")
			if meta_position is Vector2:
				normalized = meta_position

		var anchor_position: Vector2 = fitted_rect.position + normalized * fitted_rect.size
		marker.position = anchor_position
		var marker_size: Vector2 = marker.get_display_size()
		var desired: Vector2 = anchor_position + Vector2(14.0, -marker_size.y * 0.5)
		var min_position: Vector2 = fitted_rect.position
		var max_position: Vector2 = fitted_rect.end - marker_size
		if max_position.x < min_position.x or max_position.y < min_position.y:
			marker.set_display_position(desired)
			continue

		desired.x = clampf(desired.x, min_position.x, max_position.x)
		desired.y = clampf(desired.y, min_position.y, max_position.y)
		var best_position: Vector2 = desired
		var best_score: float = INF
		var search_steps: int = int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))

		# Keep the anchor and card Y coordinate fixed; only move the card horizontally.
		for x_step: int in range(-search_steps, search_steps + 1):
			var offset_x: float = float(x_step) * SEARCH_STEP
			var candidate: Vector2 = Vector2(
				clampf(desired.x + offset_x, min_position.x, max_position.x),
				desired.y
			)
			var candidate_rect: Rect2 = Rect2(candidate - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP)
			var anchor_rect: Rect2 = Rect2(anchor_position - Vector2(6.0, 6.0), Vector2(12.0, 12.0))
			var overlaps: bool = candidate_rect.intersects(anchor_rect)
			for existing_rect: Rect2 in placed_rects:
				if candidate_rect.intersects(existing_rect):
					overlaps = true
					break
			if overlaps:
				continue
			var score: float = absf(candidate.x - desired.x)
			if score < best_score:
				best_score = score
				best_position = candidate

		marker.set_display_position(best_position)
		placed_rects.append(Rect2(best_position - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP))
