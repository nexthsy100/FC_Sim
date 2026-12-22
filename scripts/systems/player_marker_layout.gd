extends RefCounted
class_name PlayerMarkerLayout

const SEARCH_STEP: float = 8.0
const MAX_SEARCH_DISTANCE: float = 320.0
const COLLISION_GAP: Vector2 = Vector2(8.0, 6.0)
const ANCHOR_CLEARANCE: float = 14.0
const CENTER_TOLERANCE: float = 12.0

static func apply(markers: Array, fitted_rect: Rect2) -> void:
	var placed_rects: Array[Rect2] = []
	var pitch_center_x: float = fitted_rect.position.x + fitted_rect.size.x * 0.5
	var center_marker_index: int = 0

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
		if marker_size.x <= 0.0 or marker_size.y <= 0.0:
			continue

		var min_x: float = fitted_rect.position.x
		var max_x: float = fitted_rect.end.x - marker_size.x
		var below_y: float = anchor_position.y + ANCHOR_CLEARANCE
		var anchor_side: int = 0
		if anchor_position.x < pitch_center_x - CENTER_TOLERANCE:
			anchor_side = -1
		elif anchor_position.x > pitch_center_x + CENTER_TOLERANCE:
			anchor_side = 1
		else:
			# Players on the center lane alternate outward to avoid a shared pile.
			anchor_side = -1 if center_marker_index % 2 == 0 else 1
			center_marker_index += 1

		var preferred_x: float
		if anchor_side < 0:
			preferred_x = anchor_position.x - marker_size.x - ANCHOR_CLEARANCE
		else:
			preferred_x = anchor_position.x + ANCHOR_CLEARANCE
		preferred_x = clampf(preferred_x, min_x, max_x)

		var anchor_rect: Rect2 = Rect2(anchor_position - Vector2(6.0, 6.0), Vector2(12.0, 12.0))
		var best_position: Vector2 = Vector2(preferred_x, below_y)
		var found_clear_position: bool = false
		var search_steps: int = int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))

		# Keep every card below its own anchor. Resolve collisions horizontally only,
		# moving left-side cards farther left and right-side cards farther right.
		for step: int in range(0, search_steps + 1):
			var candidate_x: float = clampf(
				preferred_x + float(anchor_side * step) * SEARCH_STEP,
				min_x,
				max_x
			)
			var candidate: Vector2 = Vector2(candidate_x, below_y)
			var candidate_rect: Rect2 = Rect2(
				candidate - COLLISION_GAP * 0.5,
				marker_size + COLLISION_GAP
			)
			var overlaps: bool = candidate_rect.intersects(anchor_rect)
			for existing_rect: Rect2 in placed_rects:
				if candidate_rect.intersects(existing_rect):
					overlaps = true
					break
			if not overlaps:
				best_position = candidate
				found_clear_position = true
				break

			# Stop once the pitch boundary prevents any further movement.
			if is_equal_approx(candidate_x, min_x) or is_equal_approx(candidate_x, max_x):
				break

		# If no collision-free position exists, retain the preferred side position;
		# never move the card above the anchor or across to the opposite side.
		marker.set_display_position(best_position)
		placed_rects.append(Rect2(
			best_position - COLLISION_GAP * 0.5,
			marker_size + COLLISION_GAP
		))
