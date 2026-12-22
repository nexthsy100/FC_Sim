extends RefCounted
class_name PlayerMarkerLayout

const SEARCH_STEP: float = 8.0
const MAX_SEARCH_DISTANCE: float = 192.0
const COLLISION_GAP: Vector2 = Vector2(8.0, 6.0)
const ANCHOR_CLEARANCE: float = 14.0

static func apply(markers: Array, fitted_rect: Rect2) -> void:
	var placed_rects: Array[Rect2] = []
	var pitch_center_x: float = fitted_rect.position.x + fitted_rect.size.x * 0.5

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
		var min_position: Vector2 = fitted_rect.position
		var max_position: Vector2 = fitted_rect.end - marker_size
		if max_position.x < min_position.x or max_position.y < min_position.y:
			marker.set_display_position(anchor_position - marker_size * 0.5)
			continue

		# Place outer-lane cards toward the pitch center: left-side anchors prefer
		# cards on their right, right-side anchors prefer cards on their left.
		# Central anchors alternate by their normalized vertical band to avoid a
		# global left/right bias while keeping the anchor's Y coordinate fixed.
		var prefer_right: bool
		if anchor_position.x < pitch_center_x - 12.0:
			prefer_right = true
		elif anchor_position.x > pitch_center_x + 12.0:
			prefer_right = false
		else:
			prefer_right = int(round(normalized.y * 100.0)) % 2 == 0

		var preferred_x: float = anchor_position.x + ANCHOR_CLEARANCE if prefer_right else anchor_position.x - marker_size.x - ANCHOR_CLEARANCE
		preferred_x = clampf(preferred_x, min_position.x, max_position.x)
		var preferred_y: float = clampf(anchor_position.y - marker_size.y * 0.5, min_position.y, max_position.y)

		var best_position: Vector2 = Vector2(preferred_x, preferred_y)
		var best_score: float = INF
		var search_steps: int = int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))
		var anchor_rect: Rect2 = Rect2(anchor_position - Vector2(6.0, 6.0), Vector2(12.0, 12.0))

		# Search symmetrically around the side-preferred position. Only X changes.
		for step: int in range(0, search_steps + 1):
			for direction: int in [-1, 1]:
				if step == 0 and direction == 1:
					continue
				var candidate_x: float = clampf(preferred_x + float(step * direction) * SEARCH_STEP, min_position.x, max_position.x)
				var candidate: Vector2 = Vector2(candidate_x, preferred_y)
				var candidate_rect: Rect2 = Rect2(candidate - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP)
				var overlaps: bool = candidate_rect.intersects(anchor_rect)
				for existing_rect: Rect2 in placed_rects:
					if candidate_rect.intersects(existing_rect):
						overlaps = true
						break
				if overlaps:
					continue

				var movement_cost: float = absf(candidate.x - preferred_x)
				var side_penalty: float = 0.0
				if prefer_right and candidate.x + marker_size.x * 0.5 < anchor_position.x:
					side_penalty = 24.0
				elif not prefer_right and candidate.x + marker_size.x * 0.5 > anchor_position.x:
					side_penalty = 24.0
				var score: float = movement_cost + side_penalty
				if score < best_score:
					best_score = score
					best_position = candidate

		marker.set_display_position(best_position)
		placed_rects.append(Rect2(best_position - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP))
