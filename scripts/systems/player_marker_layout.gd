extends RefCounted
class_name PlayerMarkerLayout

const SEARCH_STEP: float = 8.0
const MAX_SEARCH_DISTANCE: float = 320.0
const COLLISION_GAP: Vector2 = Vector2(8.0, 6.0)
const ANCHOR_CLEARANCE: float = 28.0
const CENTER_TOLERANCE: float = 12.0

static func apply(markers: Array, fitted_rect: Rect2) -> void:
	var placed_rects: Array[Rect2] = []
	var central_defenders: Array[MatchPlayerMarker] = []
	var pitch_center_x: float = fitted_rect.position.x + fitted_rect.size.x * 0.5

	# In a 4-4-2 back four, identify the two central defenders nearest the pitch center.
	for candidate_item: Variant in markers:
		if not is_instance_valid(candidate_item):
			continue
		var candidate_marker: MatchPlayerMarker = candidate_item as MatchPlayerMarker
		if candidate_marker == null or not candidate_marker.visible or candidate_marker.position_group != "DF":
			continue
		var candidate_pos: Vector2 = candidate_marker.normalized_position
		if candidate_marker.has_meta("pitch_normalized_position"):
			var candidate_meta: Variant = candidate_marker.get_meta("pitch_normalized_position")
			if candidate_meta is Vector2:
				candidate_pos = candidate_meta
		var candidate_x: float = fitted_rect.position.x + candidate_pos.x * fitted_rect.size.x
		if absf(candidate_x - pitch_center_x) <= fitted_rect.size.x * 0.22:
			central_defenders.append(candidate_marker)
	central_defenders.sort_custom(func(a: MatchPlayerMarker, b: MatchPlayerMarker) -> bool:
		return a.normalized_position.x < b.normalized_position.x
	)
	if central_defenders.size() > 2:
		central_defenders.sort_custom(func(a: MatchPlayerMarker, b: MatchPlayerMarker) -> bool:
			return absf(a.normalized_position.x - 0.5) < absf(b.normalized_position.x - 0.5)
		)
		central_defenders.resize(2)
	central_defenders.sort_custom(func(a: MatchPlayerMarker, b: MatchPlayerMarker) -> bool:
		return a.normalized_position.x < b.normalized_position.x
	)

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
		var min_y: float = fitted_rect.position.y
		var max_y: float = fitted_rect.end.y - marker_size.y
		var below_y: float = clampf(anchor_position.y + ANCHOR_CLEARANCE, min_y, max_y)

		var anchor_side: int = 0
		if anchor_position.x < pitch_center_x - CENTER_TOLERANCE:
			anchor_side = -1
		elif anchor_position.x > pitch_center_x + CENTER_TOLERANCE:
			anchor_side = 1

		var anchor_rect: Rect2 = Rect2(anchor_position - Vector2(18.0, 18.0), Vector2(36.0, 36.0))
		var best_position: Vector2

		if marker.position_group == "GK":
			# Keep the goalkeeper card centered on its original formation coordinate.
			best_position = anchor_position - marker_size * 0.5
		elif central_defenders.has(marker):
			# Central CB cards sit below their anchors and move OUTWARD as a pair.
			var defender_index: int = central_defenders.find(marker)
			var outward_direction: float = -1.0 if defender_index == 0 else 1.0
			var center_x: float = anchor_position.x - marker_size.x * 0.5
			best_position = Vector2(clampf(center_x, min_x, max_x), below_y)
			var horizontal_steps: int = int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))
			for step: int in range(horizontal_steps + 1):
				var candidate_x: float = clampf(
					center_x + outward_direction * float(step) * SEARCH_STEP,
					min_x,
					max_x
				)
				var candidate: Vector2 = Vector2(candidate_x, below_y)
				var candidate_rect: Rect2 = Rect2(candidate - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP)
				var overlaps: bool = candidate_rect.intersects(anchor_rect)
				for existing_rect: Rect2 in placed_rects:
					if candidate_rect.intersects(existing_rect):
						overlaps = true
						break
				if not overlaps:
					best_position = candidate
					break
				if is_equal_approx(candidate_x, min_x) or is_equal_approx(candidate_x, max_x):
					break
		elif anchor_side == 0:
			# Other central players remain directly below their anchor.
			var center_x: float = clampf(anchor_position.x - marker_size.x * 0.5, min_x, max_x)
			best_position = Vector2(center_x, below_y)
			var vertical_steps: int = int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))
			for step: int in range(vertical_steps + 1):
				var candidate_y: float = clampf(below_y + float(step) * SEARCH_STEP, min_y, max_y)
				var candidate: Vector2 = Vector2(center_x, candidate_y)
				var candidate_rect: Rect2 = Rect2(candidate - COLLISION_GAP * 0.5, marker_size + COLLISION_GAP)
				var overlaps: bool = candidate_rect.intersects(anchor_rect)
				for existing_rect: Rect2 in placed_rects:
					if candidate_rect.intersects(existing_rect):
						overlaps = true
						break
				if not overlaps:
					best_position = candidate
					break
		else:
			# Left and right lane players remain below the anchor and move outward
			# only, preserving their assigned side when avoiding other cards.
			var preferred_x: float
			if anchor_side < 0:
				preferred_x = anchor_position.x - marker_size.x - ANCHOR_CLEARANCE
			else:
				preferred_x = anchor_position.x + ANCHOR_CLEARANCE
			preferred_x = clampf(preferred_x, min_x, max_x)
			best_position = Vector2(preferred_x, below_y)

			var horizontal_steps: int = int(ceil(MAX_SEARCH_DISTANCE / SEARCH_STEP))
			for step: int in range(horizontal_steps + 1):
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
					break
				if is_equal_approx(candidate_x, min_x) or is_equal_approx(candidate_x, max_x):
					break

		marker.set_display_position(best_position)
		placed_rects.append(Rect2(
			best_position - COLLISION_GAP * 0.5,
			marker_size + COLLISION_GAP
		))
