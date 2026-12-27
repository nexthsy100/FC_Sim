extends Control

const MATCH_DATA_PATH := "user://match_data_latest.json"

@onready var score_label: Label = $Margin/Content/Header/Score
@onready var time_label: Label = $Margin/Content/Controls/Time
@onready var play_button: Button = $Margin/Content/Controls/Play
@onready var timeline: HSlider = $Margin/Content/Timeline
@onready var speed_option: OptionButton = $Margin/Content/Controls/Speed
@onready var pitch_view: Control = $Margin/Content/PitchPanel/PitchView/Players

var _frames: Array = []
var _playhead := 0.0
var _playing := false
var _speed := 1.0
var _sample_interval_ms := 5000.0
var _duration_ms := 0
var _player_names: Dictionary = {}


func _player_label(player_id: int) -> String:
	return str(_player_names.get(player_id, "ID:%d" % player_id))


func _ready() -> void:
	play_button.pressed.connect(_on_play_pressed)
	timeline.value_changed.connect(_on_timeline_changed)
	speed_option.item_selected.connect(_on_speed_selected)
	speed_option.add_item("1x")
	speed_option.set_item_metadata(0, 1.0)
	speed_option.add_item("4x")
	speed_option.set_item_metadata(1, 4.0)
	speed_option.add_item("8x")
	speed_option.set_item_metadata(2, 8.0)
	speed_option.add_item("16x")
	speed_option.set_item_metadata(3, 16.0)
	speed_option.select(0)
	_load_match_data()


func _process(delta: float) -> void:
	if not _playing or _frames.size() < 2:
		return
	_playhead += delta * 1000.0 * _speed / _sample_interval_ms
	if _playhead >= float(_frames.size() - 1):
		_playhead = float(_frames.size() - 1)
		_playing = false
		play_button.text = "재생"
	_update_playback_view()


func _load_match_data() -> void:
	if not FileAccess.file_exists(MATCH_DATA_PATH):
		_show_error("경기 데이터 파일을 찾을 수 없습니다. 메인 화면에서 먼저 데이터를 추출하세요.")
		return

	var file := FileAccess.open(MATCH_DATA_PATH, FileAccess.READ)
	if file == null:
		_show_error("경기 데이터 파일을 열 수 없습니다: %s" % error_string(FileAccess.get_open_error()))
		return

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary or str(parsed.get("status", "")) != "MATCH_DATA_OK":
		_show_error("경기 데이터 JSON 형식이 올바르지 않습니다.")
		return

	_frames = parsed.get("frames", [])
	_player_names.clear()
	var metadata_variant: Variant = parsed.get("players", [])
	var player_metadata: Array = metadata_variant if metadata_variant is Array else []
	for metadata_variant_row in player_metadata:
		if not metadata_variant_row is Dictionary:
			continue
		var metadata_row: Dictionary = metadata_variant_row
		var metadata_id := int(metadata_row.get("native_id", -1))
		var metadata_name := str(metadata_row.get("display_name_ko", metadata_row.get("name", "")))
		if metadata_id >= 0 and not metadata_name.is_empty():
			_player_names[metadata_id] = metadata_name
	if _frames.size() < 2:
		_show_error("재생할 위치 프레임이 부족합니다.")
		return

	_sample_interval_ms = maxf(float(parsed.get("sample_interval_ms", 5000)), 1.0)
	_duration_ms = int(parsed.get("duration_ms", 0))
	score_label.text = "FC_Sim Demo    %d - %d" % [
		int(parsed.get("home_score", 0)),
		int(parsed.get("away_score", 0))
	]
	timeline.min_value = 0
	timeline.max_value = _frames.size() - 1
	timeline.step = 0.01
	timeline.value = 0
	pitch_view.set_frames(_frames, float(parsed.get("field_width", 840.0)), float(parsed.get("field_height", 545.0)), player_metadata)
	_update_playback_view()
	_log_position_diagnostics(parsed)
	_log_match_event_diagnostics(parsed)
	_log_scoring_diagnostics(parsed)
	_log_attack_census_diagnostics(parsed)
	_log_player_contact_diagnostics(parsed)
	_log_open_football_state_diagnostics(parsed)
	_log_targeted_motion_diagnostics(parsed)
	_log_goalkeeper_boundary_diagnostics(parsed)
	_log_goalkeeper_take_ball_diagnostics(parsed)
	_log_forward_attack_chain_diagnostics(parsed)
	_log_halftime_movement_diagnostics(parsed)
	print("[FC_Sim][Playback] MATCH_DATA_LOADED schema=", parsed.get("schema_version", 1),
		" frames=", _frames.size(),
		" duration_ms=", _duration_ms,
		" sample_interval_ms=", _sample_interval_ms,
		" field=", parsed.get("field_width", 840), "x", parsed.get("field_height", 545))


func _log_position_diagnostics(parsed: Dictionary) -> void:
	var field_width := float(parsed.get("field_width", 840.0))
	var field_height := float(parsed.get("field_height", 545.0))
	# Open Football allows the ball to run beyond the pitch and only the
	# restart taker into the run-off to fetch it.
	var runoff_end_margin := 36.8
	var runoff_side_margin := 27.2
	var player_inset := 8.0
	var ball_min_x := -runoff_end_margin
	var ball_max_x := field_width + runoff_end_margin
	var ball_min_y := -runoff_side_margin
	var ball_max_y := field_height + runoff_side_margin
	var taker_min_x := -(runoff_end_margin - player_inset)
	var taker_max_x := field_width + runoff_end_margin - player_inset
	var taker_min_y := -(runoff_side_margin - player_inset)
	var taker_max_y := field_height + runoff_side_margin - player_inset

	var player_stats: Dictionary = {}
	var player_pitch_oob_by_id: Dictionary = {}
	var player_runoff_candidate_samples := 0
	var player_beyond_runoff_samples := 0
	var player_beyond_runoff_examples: Array[String] = []
	var ball_samples := 0
	var ball_min := Vector2(INF, INF)
	var ball_max := Vector2(-INF, -INF)
	var ball_path := 0.0
	var previous_ball := Vector2.ZERO
	var has_previous_ball := false
	var min_frame_players := 2147483647
	var max_frame_players := 0
	var player_pitch_oob_samples := 0
	var ball_pitch_oob_samples := 0
	var ball_beyond_runoff_samples := 0
	var timestamp_errors := 0
	var previous_timestamp := -1

	var min_player_separation := INF
	var closest_player_pair := ""
	var pairs_under_3 := 0
	var pairs_under_8 := 0
	var pairs_under_15 := 0
	var near_pair_examples: Array[String] = []
	var min_ball_player_distance := INF
	var closest_ball_player := ""
	var ball_player_under_5 := 0
	var ball_player_under_10 := 0
	var ball_player_under_20 := 0
	var ball_near_examples: Array[String] = []
	var out_of_bounds_examples: Array[String] = []
	var ball_runoff_violation_examples: Array[String] = []
	var player_oob_ball_outside_samples := 0
	var player_oob_ball_inside_samples := 0
	var player_oob_same_boundary_samples := 0
	var player_oob_ball_near_samples := 0
	var player_oob_ball_examples: Array[String] = []

	for frame_variant in _frames:
		if not frame_variant is Dictionary:
			timestamp_errors += 1
			continue
		var frame: Dictionary = frame_variant
		var timestamp := int(frame.get("time_ms", -1))
		if timestamp < 0 or (previous_timestamp >= 0 and timestamp <= previous_timestamp):
			timestamp_errors += 1
		previous_timestamp = timestamp

		var frame_player_records: Array[Dictionary] = []
		var players_variant: Variant = frame.get("players", [])
		var frame_players := 0
		if players_variant is Array:
			frame_players = players_variant.size()
			for player_variant in players_variant:
				if not player_variant is Dictionary:
					continue
				var player: Dictionary = player_variant
				var player_id := int(player.get("player_id", -1))
				var position := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
				frame_player_records.append({"id": player_id, "team_id": int(player.get("team_id", 0)), "position": position})
				var outside_pitch := position.x < 0.0 or position.x > field_width or position.y < 0.0 or position.y > field_height
				if outside_pitch:
					player_pitch_oob_samples += 1
					player_pitch_oob_by_id[player_id] = int(player_pitch_oob_by_id.get(player_id, 0)) + 1
					if out_of_bounds_examples.size() < 8:
						out_of_bounds_examples.append("t=%dms player=%s pos=(%.2f,%.2f)" % [timestamp, _player_label(player_id), position.x, position.y])
					var inside_taker_runoff := (
						position.x >= taker_min_x and position.x <= taker_max_x
						and position.y >= taker_min_y and position.y <= taker_max_y
					)
					if inside_taker_runoff:
						# Candidate only: match-data does not export the current taker ID.
						player_runoff_candidate_samples += 1
					else:
						player_beyond_runoff_samples += 1
						if player_beyond_runoff_examples.size() < 8:
							player_beyond_runoff_examples.append("t=%dms player=%d pos=(%.2f,%.2f)" % [timestamp, player_id, position.x, position.y])
				if not player_stats.has(player_id):
					player_stats[player_id] = {"first": position, "last": position, "path": 0.0, "samples": 0}
				var stats: Dictionary = player_stats[player_id]
				if int(stats["samples"]) > 0:
					stats["path"] = float(stats["path"]) + (position - stats["last"]).length()
				stats["last"] = position
				stats["samples"] = int(stats["samples"]) + 1
				player_stats[player_id] = stats

		min_frame_players = mini(min_frame_players, frame_players)
		max_frame_players = maxi(max_frame_players, frame_players)

		for i in range(frame_player_records.size()):
			var record_a: Dictionary = frame_player_records[i]
			for j in range(i + 1, frame_player_records.size()):
				var record_b: Dictionary = frame_player_records[j]
				var position_a: Vector2 = record_a["position"]
				var position_b: Vector2 = record_b["position"]
				var distance := position_a.distance_to(position_b)
				var pair_name := "%s-%s" % [_player_label(int(record_a["id"])), _player_label(int(record_b["id"]))]
				if distance < min_player_separation:
					min_player_separation = distance
					closest_player_pair = pair_name + " at " + str(timestamp) + "ms"
				if distance < 3.0:
					pairs_under_3 += 1
				if distance < 8.0:
					pairs_under_8 += 1
					if near_pair_examples.size() < 8:
						near_pair_examples.append("t=%dms pair=%s distance=%.2f" % [timestamp, pair_name, distance])
				if distance < 15.0:
					pairs_under_15 += 1

		var ball_variant: Variant = frame.get("ball")
		if ball_variant is Dictionary:
			var ball: Dictionary = ball_variant
			var ball_position := Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))
			ball_samples += 1
			ball_min.x = minf(ball_min.x, ball_position.x)
			ball_min.y = minf(ball_min.y, ball_position.y)
			ball_max.x = maxf(ball_max.x, ball_position.x)
			ball_max.y = maxf(ball_max.y, ball_position.y)
			var ball_outside_pitch := ball_position.x < 0.0 or ball_position.x > field_width or ball_position.y < 0.0 or ball_position.y > field_height
			if ball_outside_pitch:
				ball_pitch_oob_samples += 1
				if out_of_bounds_examples.size() < 8:
					out_of_bounds_examples.append("t=%dms ball pos=(%.2f,%.2f)" % [timestamp, ball_position.x, ball_position.y])
			var ball_runoff_excess := _ball_runoff_excess(ball_position, field_width, field_height)
			if ball_runoff_excess > 0.001:
				ball_beyond_runoff_samples += 1
				if ball_runoff_violation_examples.size() < 24:
					ball_runoff_violation_examples.append(
						"t=%dms ball=(%.2f,%.2f) excess=%.3f" % [
							timestamp, ball_position.x, ball_position.y, ball_runoff_excess
						]
					)
			if has_previous_ball:
				ball_path += (ball_position - previous_ball).length()
			previous_ball = ball_position
			has_previous_ball = true

			var frame_nearest_distance := INF
			var frame_nearest_player := -1
			for player_record in frame_player_records:
				var player_position: Vector2 = player_record["position"]
				var distance := ball_position.distance_to(player_position)
				if distance < frame_nearest_distance:
					frame_nearest_distance = distance
					frame_nearest_player = int(player_record["id"])
			if frame_nearest_distance < min_ball_player_distance:
				min_ball_player_distance = frame_nearest_distance
				closest_ball_player = "player=%s at %dms" % [_player_label(frame_nearest_player), timestamp]
			if frame_nearest_distance < 5.0:
				ball_player_under_5 += 1
			if frame_nearest_distance < 10.0:
				ball_player_under_10 += 1
				if ball_near_examples.size() < 8:
					ball_near_examples.append("t=%dms nearest_player=%s distance=%.2f" % [timestamp, _player_label(frame_nearest_player), frame_nearest_distance])
			if frame_nearest_distance < 20.0:
				ball_player_under_20 += 1

			# Correlate every player outside the pitch with the ball position in the same frame.
			# This distinguishes a restart taker retrieving an out-of-play ball from unrelated runoff.
			for player_record in frame_player_records:
				var oob_player_position: Vector2 = player_record["position"]
				var player_outside := (
					oob_player_position.x < 0.0 or oob_player_position.x > field_width
					or oob_player_position.y < 0.0 or oob_player_position.y > field_height
				)
				if not player_outside:
					continue
				var same_boundary := (
					(oob_player_position.x < 0.0 and ball_position.x < 0.0)
					or (oob_player_position.x > field_width and ball_position.x > field_width)
					or (oob_player_position.y < 0.0 and ball_position.y < 0.0)
					or (oob_player_position.y > field_height and ball_position.y > field_height)
				)
				var ball_outside := (
					ball_position.x < 0.0 or ball_position.x > field_width
					or ball_position.y < 0.0 or ball_position.y > field_height
				)
				var ball_distance := oob_player_position.distance_to(ball_position)
				if ball_outside:
					player_oob_ball_outside_samples += 1
				else:
					player_oob_ball_inside_samples += 1
				if same_boundary:
					player_oob_same_boundary_samples += 1
				if ball_distance <= 80.0:
					player_oob_ball_near_samples += 1
				if player_oob_ball_examples.size() < 24:
					player_oob_ball_examples.append(
						"t=%dms player=%s player_pos=(%.2f,%.2f) ball_pos=(%.2f,%.2f) ball_outside=%s same_boundary=%s distance=%.2f" % [
							timestamp, _player_label(int(player_record["id"])),
							oob_player_position.x, oob_player_position.y,
							ball_position.x, ball_position.y,
							str(ball_outside), str(same_boundary), ball_distance
						]
					)

	var moving_players := 0
	var total_player_path := 0.0
	var min_player_samples := 2147483647
	var max_player_samples := 0
	for stats_variant in player_stats.values():
		var stats: Dictionary = stats_variant
		var path_length := float(stats["path"])
		if path_length > 1.0:
			moving_players += 1
		total_player_path += path_length
		min_player_samples = mini(min_player_samples, int(stats["samples"]))
		max_player_samples = maxi(max_player_samples, int(stats["samples"]))

	if min_frame_players == 2147483647:
		min_frame_players = 0
	if min_player_samples == 2147483647:
		min_player_samples = 0

	print("[FC_Sim][PositionDiag] unique_players=", player_stats.size(),
		" frame_player_range=", min_frame_players, "-", max_frame_players,
		" per_player_samples=", min_player_samples, "-", max_player_samples,
		" moving_players=", moving_players,
		" total_player_path=", snappedf(total_player_path, 0.1))
	print("[FC_Sim][BoundaryDiag] pitch_player_oob_samples=", player_pitch_oob_samples,
		" possible_restart_taker_runoff_samples=", player_runoff_candidate_samples,
		" player_beyond_restart_taker_bounds=", player_beyond_runoff_samples,
		" per_player_counts=", player_pitch_oob_by_id)
	if player_beyond_runoff_examples.size() > 0:
		print("[FC_Sim][BoundaryDiag] player_beyond_runoff_examples=", player_beyond_runoff_examples)
	print("[FC_Sim][PlayerBallBoundaryCorrelation] player_oob_ball_outside=", player_oob_ball_outside_samples,
		" player_oob_ball_inside=", player_oob_ball_inside_samples,
		" same_boundary=", player_oob_same_boundary_samples,
		" ball_within_80_units=", player_oob_ball_near_samples)
	if player_oob_ball_examples.size() > 0:
		print("[FC_Sim][PlayerBallBoundaryCorrelation] examples=", player_oob_ball_examples)
	print("[FC_Sim][BoundaryDiag] pitch_ball_oob_samples=", ball_pitch_oob_samples,
		" ball_beyond_runoff_bounds=", ball_beyond_runoff_samples,
		" ball_runoff_bounds=(", ball_min_x, "..", ball_max_x, ",", ball_min_y, "..", ball_max_y, ")")
	if ball_runoff_violation_examples.size() > 0:
		print("[FC_Sim][BoundaryDiag] ball_runoff_violation_examples=", ball_runoff_violation_examples)
	if out_of_bounds_examples.size() > 0:
		print("[FC_Sim][PositionDiag] outside_pitch_examples=", out_of_bounds_examples)
	if is_finite(min_player_separation):
		print("[FC_Sim][PlayerSpacingDiag] min_separation=", snappedf(min_player_separation, 0.01),
			" pair=", closest_player_pair,
			" pair_samples_under_3=", pairs_under_3,
			" under_8=", pairs_under_8,
			" under_15=", pairs_under_15)
		if near_pair_examples.size() > 0:
			print("[FC_Sim][PlayerSpacingDiag] near_pair_examples=", near_pair_examples)
	else:
		print("[FC_Sim][PlayerSpacingDiag] no_player_pairs=true")
	if ball_samples > 0:
		print("[FC_Sim][PositionDiag] ball_samples=", ball_samples,
			" bounds=(", snappedf(ball_min.x, 0.1), "..", snappedf(ball_max.x, 0.1),
			",", snappedf(ball_min.y, 0.1), "..", snappedf(ball_max.y, 0.1), ")",
			" path=", snappedf(ball_path, 0.1))
		print("[FC_Sim][BallPlayerDiag] min_distance=", snappedf(min_ball_player_distance, 0.01),
			" closest=", closest_ball_player,
			" frames_under_5=", ball_player_under_5,
			" under_10=", ball_player_under_10,
			" under_20=", ball_player_under_20)
		if ball_near_examples.size() > 0:
			print("[FC_Sim][BallPlayerDiag] near_examples=", ball_near_examples)
	else:
		print("[FC_Sim][PositionDiag] no_ball_samples=true")
	print("[FC_Sim][PositionDiag] timestamp_errors=", timestamp_errors,
		" expected_interval_ms=", _sample_interval_ms,
		" expected_duration_ms=", _duration_ms,
		" final_frame_ms=", previous_timestamp)

func _ball_runoff_excess(position: Vector2, field_width: float, field_height: float) -> float:
	const END_MARGIN := 36.8
	const SIDE_MARGIN := 27.2
	return maxf(
		maxf(maxf(-END_MARGIN - position.x, position.x - (field_width + END_MARGIN)), 0.0),
		maxf(maxf(-SIDE_MARGIN - position.y, position.y - (field_height + SIDE_MARGIN)), 0.0)
	)


func _log_match_event_diagnostics(parsed: Dictionary) -> void:
	var events_variant: Variant = parsed.get("events", [])
	if not events_variant is Array:
		print("[FC_Sim][MatchEventDiag] events_field_invalid=true")
		return

	var category_counts: Dictionary = {}
	var restart_events: Array[String] = []
	var boundary_events: Array[String] = []
	for event_variant in events_variant:
		if not event_variant is Dictionary:
			continue
		var event: Dictionary = event_variant
		var category := str(event.get("category", ""))
		var description := str(event.get("description", ""))
		var searchable := (category + " " + description).to_lower()
		category_counts[category] = int(category_counts.get(category, 0)) + 1
		var line := "t=%dms category=%s description=%s" % [
			int(event.get("timestamp", -1)), category, description
		]
		if restart_events.size() < 30 and (
			searchable.contains("restart") or searchable.contains("throw") or searchable.contains("corner")
			or searchable.contains("goal kick") or searchable.contains("goal_kick")
			or searchable.contains("kickoff") or searchable.contains("kick-off")
		):
			restart_events.append(line)
		if boundary_events.size() < 30 and (
			searchable.contains("out") or searchable.contains("touchline") or searchable.contains("sideline")
			or searchable.contains("corner") or searchable.contains("throw")
			or searchable.contains("goal kick") or searchable.contains("goal_kick")
		):
			boundary_events.append(line)

	print("[FC_Sim][MatchEventDiag] event_count=", events_variant.size(),
		" category_counts=", category_counts)
	print("[FC_Sim][MatchEventDiag] restart_event_examples=", restart_events)
	print("[FC_Sim][MatchEventDiag] boundary_event_examples=", boundary_events)

	# Correlate only balls that escape Open Football's run-off. Crossing the
	# painted pitch line is normal while a restart is pending.
	var runoff_end_margin := 36.8
	var runoff_side_margin := 27.2
	var field_width := float(parsed.get("field_width", 840.0))
	var field_height := float(parsed.get("field_height", 545.0))
	var boundary_times: Array[int] = []
	for frame_variant in _frames:
		if not frame_variant is Dictionary:
			continue
		var frame: Dictionary = frame_variant
		var ball_variant: Variant = frame.get("ball")
		if not ball_variant is Dictionary:
			continue
		var ball: Dictionary = ball_variant
		var x := float(ball.get("x", 0.0))
		var y := float(ball.get("y", 0.0))
		if x < -runoff_end_margin or x > field_width + runoff_end_margin or y < -runoff_side_margin or y > field_height + runoff_side_margin:
			boundary_times.append(int(frame.get("time_ms", -1)))

	var correlations: Array[String] = []
	for boundary_time in boundary_times:
		var nearest_event := ""
		var nearest_delta := 2147483647
		for event_variant in events_variant:
			if not event_variant is Dictionary:
				continue
			var event: Dictionary = event_variant
			var event_time := int(event.get("timestamp", -1))
			var delta := absi(event_time - boundary_time)
			if delta < nearest_delta:
				nearest_delta = delta
				nearest_event = "t=%dms category=%s description=%s" % [
					event_time, str(event.get("category", "")), str(event.get("description", ""))
				]
		if correlations.size() < 20:
			correlations.append("ball_oob_t=%dms nearest_event_delta=%dms event={%s}" % [
				boundary_time, nearest_delta, nearest_event
			])
	print("[FC_Sim][BoundaryEventCorrelation] out_of_bounds_samples=", boundary_times.size(),
		" nearest_events=", correlations)


func _log_scoring_diagnostics(parsed: Dictionary) -> void:
	var home_score := int(parsed.get("home_score", 0))
	var away_score := int(parsed.get("away_score", 0))
	var goal_count := int(parsed.get("goal_count", -1))
	var goal_timeline := str(parsed.get("goal_timeline_debug", "not_exported"))
	var shots_variant: Variant = parsed.get("shot_events", [])
	var shot_count := int(parsed.get("shot_event_count", -1))
	var home_shots := int(parsed.get("home_shots_total", -1))
	var home_on_target := int(parsed.get("home_shots_on_target", -1))
	var away_shots := int(parsed.get("away_shots_total", -1))
	var away_on_target := int(parsed.get("away_shots_on_target", -1))
	var home_stat_goals := int(parsed.get("home_goals_from_stats", -1))
	var away_stat_goals := int(parsed.get("away_goals_from_stats", -1))
	var home_xg := float(parsed.get("home_xg", -1.0))
	var away_xg := float(parsed.get("away_xg", -1.0))
	var home_box_passes := int(parsed.get("home_passes_into_box", -1))
	var away_box_passes := int(parsed.get("away_passes_into_box", -1))
	var shot_examples: Array[String] = []

	if shots_variant is Array:
		for shot_variant in shots_variant:
			if not shot_variant is Dictionary:
				continue
			var shot: Dictionary = shot_variant
			if shot_examples.size() >= 30:
				break
			shot_examples.append("t=%dms category=%s description=%s" % [
				int(shot.get("timestamp", -1)),
				str(shot.get("category", "")),
				str(shot.get("description", ""))
			])

	print("[FC_Sim][ScoringDiag] score=", home_score, "-", away_score,
		" goal_count=", goal_count,
		" shots=", home_shots, "-", away_shots,
		" shots_on_target=", home_on_target, "-", away_on_target,
		" exported_shot_event_count=", shot_count,
		" observed_shot_events=", shots_variant.size() if shots_variant is Array else -1)
	print("[FC_Sim][ScoringDiag] goal_timeline=", goal_timeline)
	print("[FC_Sim][ScoringDiag] player_stat_goals=", home_stat_goals, "-", away_stat_goals,
		" xG=", snappedf(home_xg, 0.001), "-", snappedf(away_xg, 0.001),
		" passes_into_box=", home_box_passes, "-", away_box_passes)
	print("[FC_Sim][ScoringDiag] shot_event_examples=", shot_examples)


func _log_attack_census_diagnostics(parsed: Dictionary) -> void:
	var census_variant: Variant = parsed.get("attack_census", {})
	if not census_variant is Dictionary:
		print("[FC_Sim][AttackCensus] missing_or_invalid=true schema=", parsed.get("schema_version", 1))
		return

	var census: Dictionary = census_variant
	print("[FC_Sim][AttackCensus] schema=", parsed.get("schema_version", 1),
		" forward_job_ticks=", census.get("forward_job_ticks", "missing"),
		" runs=", census.get("forward_runs", "missing"),
		" run_doors=", census.get("forward_run_doors", "missing"),
		" run_ends=", census.get("forward_run_ends", "missing"))
	print("[FC_Sim][AttackCensus] forward_requests=", census.get("forward_requests", "missing"),
		" approved=", census.get("forward_approved", "missing"),
		" taken=", census.get("forward_taken", "missing"),
		" refused=", census.get("forward_refused", "missing"))
	print("[FC_Sim][AttackCensus] midfielder_attack_jobs=", census.get("midfielder_attack_jobs", "missing"),
		" ahead=", census.get("midfielder_attack_ahead", "missing"),
		" strikes=", census.get("midfielder_strikes", "missing"),
		" strike_ahead=", census.get("midfielder_strikes_ahead", "missing"),
		" strike_in_area=", census.get("midfielder_strikes_in_area", "missing"))



func _log_open_football_state_diagnostics(parsed: Dictionary) -> void:
	var states_variant: Variant = parsed.get("player_states", {})
	if not states_variant is Dictionary:
		print("[FC_Sim][OpenFootballStateDiag] state_timeline_missing=true")
		return

	var states_by_player: Dictionary = states_variant
	var state_counts: Dictionary = {}
	var transition_examples: Array[String] = []
	var players_with_states := 0
	var total_transitions := 0
	var first_timestamp := 9223372036854775807
	var last_timestamp := 0
	for player_id_variant in states_by_player.keys():
		var player_id := int(str(player_id_variant))
		var timeline_variant: Variant = states_by_player[player_id_variant]
		if not timeline_variant is Array:
			continue
		var timeline: Array = timeline_variant
		if timeline.is_empty():
			continue
		players_with_states += 1
		for entry_variant in timeline:
			if not entry_variant is Array or entry_variant.size() < 2:
				continue
			var entry: Array = entry_variant
			var timestamp := int(entry[0])
			var state_name := str(entry[1])
			first_timestamp = mini(first_timestamp, timestamp)
			last_timestamp = maxi(last_timestamp, timestamp)
			total_transitions += 1
			state_counts[state_name] = int(state_counts.get(state_name, 0)) + 1
			if transition_examples.size() < 36:
				transition_examples.append("t=%dms player=%s state=%s" % [timestamp, _player_label(player_id), state_name])

	print("[FC_Sim][OpenFootballStateDiag] players_with_states=", players_with_states,
		" total_state_entries=", total_transitions,
		" timestamp_range=", first_timestamp, "..", last_timestamp,
		" state_counts=", state_counts)
	print("[FC_Sim][OpenFootballStateDiag] transition_examples=", transition_examples)

	# Attribute each recorded movement segment to the Open Football state active at that time.
	# This does not invent movement orders; it correlates the engine's own state timeline with its position track.
	var state_cursors: Dictionary = {}
	var active_states: Dictionary = {}
	var previous_positions: Dictionary = {}
	var previous_times: Dictionary = {}
	var movement_by_state: Dictionary = {}
	var movement_by_player: Dictionary = {}
	var frames_variant: Variant = parsed.get("frames", [])
	if frames_variant is Array:
		for frame_variant in frames_variant:
			if not frame_variant is Dictionary:
				continue
			var movement_frame: Dictionary = frame_variant
			var frame_timestamp := int(movement_frame.get("time_ms", -1))
			if frame_timestamp < 0:
				continue
			var players_variant: Variant = movement_frame.get("players", [])
			if not players_variant is Array:
				continue
			for player_variant in players_variant:
				if not player_variant is Dictionary:
					continue
				var movement_player: Dictionary = player_variant
				var movement_player_id := int(movement_player.get("player_id", -1))
				var movement_key := str(movement_player_id)
				var player_state_timeline: Array = states_by_player.get(movement_key, [])
				var state_cursor := int(state_cursors.get(movement_key, 0))
				while state_cursor < player_state_timeline.size():
					var state_entry: Array = player_state_timeline[state_cursor]
					if int(state_entry[0]) > frame_timestamp:
						break
					active_states[movement_key] = str(state_entry[1])
					state_cursor += 1
				state_cursors[movement_key] = state_cursor
				var movement_position := Vector2(float(movement_player.get("x", 0.0)), float(movement_player.get("y", 0.0)))
				if previous_positions.has(movement_key) and previous_times.has(movement_key) and frame_timestamp > int(previous_times[movement_key]):
					var distance: float = movement_position.distance_to(previous_positions[movement_key])
					var elapsed_ms := float(frame_timestamp - int(previous_times[movement_key]))
					var speed := distance * 1000.0 / elapsed_ms
					var state_name := str(active_states.get(movement_key, "UNKNOWN"))
					var bucket: Dictionary = movement_by_state.get(state_name, {"distance": 0.0, "duration_ms": 0.0, "segments": 0, "max_speed": 0.0})
					bucket["distance"] = float(bucket["distance"]) + distance
					bucket["duration_ms"] = float(bucket["duration_ms"]) + elapsed_ms
					bucket["segments"] = int(bucket["segments"]) + 1
					bucket["max_speed"] = maxf(float(bucket["max_speed"]), speed)
					movement_by_state[state_name] = bucket
					var player_bucket: Dictionary = movement_by_player.get(movement_key, {"distance": 0.0, "duration_ms": 0.0, "segments": 0, "max_speed": 0.0, "states": {}})
					player_bucket["distance"] = float(player_bucket["distance"]) + distance
					player_bucket["duration_ms"] = float(player_bucket["duration_ms"]) + elapsed_ms
					player_bucket["segments"] = int(player_bucket["segments"]) + 1
					player_bucket["max_speed"] = maxf(float(player_bucket["max_speed"]), speed)
					var player_state_counts: Dictionary = player_bucket["states"]
					player_state_counts[state_name] = int(player_state_counts.get(state_name, 0)) + 1
					player_bucket["states"] = player_state_counts
					movement_by_player[movement_key] = player_bucket
				previous_positions[movement_key] = movement_position
				previous_times[movement_key] = frame_timestamp
	print("[FC_Sim][OpenFootballMovementByStateRawIncludingHalftime] ", movement_by_state)
	for player_key in movement_by_player.keys():
		print("[FC_Sim][OpenFootballPlayerMovementRawIncludingHalftime] player=", _player_label(int(player_key)), " metrics=", movement_by_player[player_key])


func _diagnostic_state_at(states_by_player: Dictionary, player_id: int, timestamp: int) -> String:
	var timeline_variant: Variant = states_by_player.get(str(player_id), [])
	if not timeline_variant is Array:
		return "UNKNOWN"
	var active_state := "UNKNOWN"
	for entry_variant in timeline_variant:
		if not entry_variant is Array or entry_variant.size() < 2:
			continue
		var entry: Array = entry_variant
		if int(entry[0]) > timestamp:
			break
		active_state = str(entry[1])
	return active_state


func _log_goalkeeper_boundary_diagnostics(parsed: Dictionary) -> void:
	var states_variant: Variant = parsed.get("player_states", {})
	var states_by_player: Dictionary = states_variant if states_variant is Dictionary else {}
	var field_width := float(parsed.get("field_width", 840.0))
	var field_height := float(parsed.get("field_height", 545.0))
	var previous_positions: Dictionary = {}
	var previous_times: Dictionary = {}
	var counts_by_player: Dictionary = {}
	var samples: Array[String] = []
	var total_keeper_oob := 0
	var expected_goal_kick_runout := 0
	var unexplained_keeper_oob := 0
	var total_player_oob := 0

	for frame_variant in _frames:
		if not frame_variant is Dictionary:
			continue
		var frame: Dictionary = frame_variant
		var timestamp := int(frame.get("time_ms", -1))
		var ball_variant: Variant = frame.get("ball")
		var ball_position := Vector2.ZERO
		var has_ball := ball_variant is Dictionary
		if has_ball:
			var ball: Dictionary = ball_variant
			ball_position = Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))
		var players_variant: Variant = frame.get("players", [])
		if not players_variant is Array:
			continue
		for player_variant in players_variant:
			if not player_variant is Dictionary:
				continue
			var player: Dictionary = player_variant
			var player_id := int(player.get("player_id", -1))
			var key := str(player_id)
			var position := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
			var outside := position.x < 0.0 or position.x > field_width or position.y < 0.0 or position.y > field_height
			var state_name := _diagnostic_state_at(states_by_player, player_id, timestamp)
			var player_name := _player_label(player_id)
			var is_keeper := state_name.contains("Goalkeeper") or player_name == "구성윤" or player_name == "김준홍"
			var speed := 0.0
			var delta_position := Vector2.ZERO
			if previous_positions.has(key) and previous_times.has(key):
				var elapsed_ms := float(timestamp - int(previous_times[key]))
				if elapsed_ms > 0.0:
					var previous_position: Vector2 = previous_positions[key]
					delta_position = position - previous_position
					speed = delta_position.length() * 1000.0 / elapsed_ms
			if outside:
				total_player_oob += 1
				counts_by_player[player_name] = int(counts_by_player.get(player_name, 0)) + 1
				if is_keeper:
					total_keeper_oob += 1
					var same_boundary := has_ball and (
						(position.x < 0.0 and ball_position.x < 0.0)
						or (position.x > field_width and ball_position.x > field_width)
						or (position.y < 0.0 and ball_position.y < 0.0)
						or (position.y > field_height and ball_position.y > field_height)
					)
					var runoff_bounds := position.x >= -28.8 and position.x <= field_width + 28.8 and position.y >= -19.2 and position.y <= field_height + 19.2
					var expected_runout := state_name.contains("Goalkeeper: Take Ball") and same_boundary and runoff_bounds
					if expected_runout:
						expected_goal_kick_runout += 1
					else:
						unexplained_keeper_oob += 1
					if samples.size() < 80:
						var ball_distance := position.distance_to(ball_position) if has_ball else -1.0
						samples.append(
							"t=%dms keeper=%s state=%s pos=(%.2f,%.2f) delta=(%.2f,%.2f) speed=%.2f ball=(%.2f,%.2f) ball_distance=%.2f same_boundary=%s within_taker_runoff=%s expected_goal_kick_runout=%s" % [
								timestamp, player_name, state_name, position.x, position.y,
								delta_position.x, delta_position.y, speed,
								ball_position.x, ball_position.y, ball_distance,
								str(same_boundary), str(runoff_bounds), str(expected_runout)
							]
						)
			previous_positions[key] = position
			previous_times[key] = timestamp

	print("[FC_Sim][GoalkeeperBoundaryTrace] total_player_oob=", total_player_oob,
		" goalkeeper_oob=", total_keeper_oob,
		" expected_goal_kick_runout_samples=", expected_goal_kick_runout,
		" unexplained_goalkeeper_oob_samples=", unexplained_keeper_oob,
		" per_player=", counts_by_player)
	if samples.size() > 0:
		print("[FC_Sim][GoalkeeperBoundaryTrace] samples=", samples)
	else:
		print("[FC_Sim][GoalkeeperBoundaryTrace] no_goalkeeper_oob_samples=true")


func _log_targeted_motion_diagnostics(parsed: Dictionary) -> void:
	var states_variant: Variant = parsed.get("player_states", {})
	var states_by_player: Dictionary = states_variant if states_variant is Dictionary else {}
	var target_player_id := -1
	for player_id_variant in _player_names.keys():
		if str(_player_names[player_id_variant]) == "이건희":
			target_player_id = int(player_id_variant)
			break

	var previous_positions: Dictionary = {}
	var previous_times: Dictionary = {}
	var previous_states: Dictionary = {}
	var global_reposition_frames := _find_global_reposition_frames(_frames)
	var speed_examples: Array[String] = []
	var target_trace_count := 0
	var ball_outside_runoff_count := 0
	var ball_runoff_inside_count := 0
	var ball_runoff_x_excess_samples := 0
	var ball_runoff_y_excess_samples := 0
	var ball_runoff_examples: Array[String] = []
	var runoff_end_margin := 36.8
	var runoff_side_margin := 27.2
	var field_width := float(parsed.get("field_width", 840.0))
	var field_height := float(parsed.get("field_height", 545.0))
	var ball_min_x := -runoff_end_margin
	var ball_max_x := field_width + runoff_end_margin
	var ball_min_y := -runoff_side_margin
	var ball_max_y := field_height + runoff_side_margin

	for frame_variant in _frames:
		if not frame_variant is Dictionary:
			continue
		var frame: Dictionary = frame_variant
		var timestamp := int(frame.get("time_ms", -1))
		var ball_position := Vector2.ZERO
		var ball_z := 0.0
		var ball_variant: Variant = frame.get("ball")
		if ball_variant is Dictionary:
			var ball: Dictionary = ball_variant
			ball_position = Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))
			ball_z = float(ball.get("z", 0.0))
			var runoff_excess := _ball_runoff_excess(ball_position, field_width, field_height)
			if runoff_excess > 0.001:
				ball_outside_runoff_count += 1
				if ball_position.x < ball_min_x or ball_position.x > ball_max_x:
					ball_runoff_x_excess_samples += 1
				if ball_position.y < ball_min_y or ball_position.y > ball_max_y:
					ball_runoff_y_excess_samples += 1
				if ball_runoff_examples.size() < 24:
					ball_runoff_examples.append(
						"t=%dms ball=(%.2f,%.2f,%.2f) excess=%.2f" % [
							timestamp, ball_position.x, ball_position.y, ball_z, runoff_excess
						]
					)
			else:
				ball_runoff_inside_count += 1

		var players_variant: Variant = frame.get("players", [])
		if players_variant is Array:
			for player_variant in players_variant:
				if not player_variant is Dictionary:
					continue
				var player: Dictionary = player_variant
				var player_id := int(player.get("player_id", -1))
				var key := str(player_id)
				var position := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
				var speed := 0.0
				var delta_position := Vector2.ZERO
				if previous_positions.has(key) and previous_times.has(key):
					var elapsed_ms := float(timestamp - int(previous_times[key]))
					if elapsed_ms > 0.0:
						var previous_position: Vector2 = previous_positions[key]
						delta_position = position - previous_position
						speed = delta_position.length() * 1000.0 / elapsed_ms
				var state_name := _diagnostic_state_at(states_by_player, player_id, timestamp)
				if speed > 150.0 and speed_examples.size() < 40 and not global_reposition_frames.has(timestamp):
					speed_examples.append(
						"t=%dms player=%s from_state=%s to_state=%s from=(%.2f,%.2f) to=(%.2f,%.2f) delta=(%.2f,%.2f) speed=%.2f ball=(%.2f,%.2f)" % [
							timestamp, _player_label(player_id), str(previous_states.get(key, "UNKNOWN")), state_name,
							position.x - delta_position.x, position.y - delta_position.y,
							position.x, position.y, delta_position.x, delta_position.y,
							speed, ball_position.x, ball_position.y
						]
					)

				if player_id == target_player_id and timestamp >= 416000 and timestamp <= 425000:
					var ball_distance := position.distance_to(ball_position) if ball_variant is Dictionary else -1.0
					print("[FC_Sim][TargetMotionTrace] t=", timestamp,
						" player=", _player_label(player_id),
						" state=", state_name,
						" pos=", position,
						" delta=", delta_position,
						" speed=", snappedf(speed, 0.01),
						" ball=", ball_position,
						" ball_z=", snappedf(ball_z, 0.01),
						" ball_distance=", snappedf(ball_distance, 0.01))
					target_trace_count += 1

				previous_positions[key] = position
				previous_times[key] = timestamp
				previous_states[key] = state_name

	print("[FC_Sim][TargetMotionTrace] target_player_id=", target_player_id,
		" samples_in_window=", target_trace_count,
		" window_ms=416000..425000")
	if target_player_id >= 0:
		var target_timeline_variant: Variant = states_by_player.get(str(target_player_id), [])
		if target_timeline_variant is Array:
			var target_transitions: Array[String] = []
			for entry_variant in target_timeline_variant:
				if not entry_variant is Array or entry_variant.size() < 2:
					continue
				var entry: Array = entry_variant
				var state_time := int(entry[0])
				if state_time >= 411000 and state_time <= 430000:
					target_transitions.append("t=%dms state=%s" % [state_time, str(entry[1])])
			print("[FC_Sim][TargetMotionTrace] state_transitions=", target_transitions)

	var events_variant: Variant = parsed.get("events", [])
	if events_variant is Array:
		var nearby_events: Array[String] = []
		for event_variant in events_variant:
			if not event_variant is Dictionary:
				continue
			var event: Dictionary = event_variant
			var event_time := int(event.get("timestamp", -1))
			if event_time >= 411000 and event_time <= 430000:
				nearby_events.append("t=%dms category=%s description=%s" % [
					event_time, str(event.get("category", "")), str(event.get("description", ""))
				])
		print("[FC_Sim][TargetMotionTrace] nearby_events=", nearby_events)

	print("[FC_Sim][BallRunoffTrace] samples_beyond_runoff=", ball_outside_runoff_count,
		" inside_runoff=", ball_runoff_inside_count,
		" x_excess_samples=", ball_runoff_x_excess_samples,
		" y_excess_samples=", ball_runoff_y_excess_samples,
		" bounds=(", ball_min_x, "..", ball_max_x, ",", ball_min_y, "..", ball_max_y, ")")
	if ball_runoff_examples.size() > 0:
		print("[FC_Sim][BallRunoffTrace] examples=", ball_runoff_examples)
	if speed_examples.size() > 0:
		print("[FC_Sim][HighSpeedTrace] threshold=150_units_per_second excludes_global_reposition_frames=true examples=", speed_examples)


func _log_player_contact_diagnostics(parsed: Dictionary) -> void:
	var events_variant: Variant = parsed.get("events", [])
	if not events_variant is Array:
		return

	var closest_distance := INF
	var closest_detail := ""
	var contact_examples: Array[String] = []
	var close_pair_frames := 0
	var same_team_close_frames := 0
	var opponent_close_frames := 0
	# Open Football's ShapeDiscipline exempts players within 80 units (10 m)
	# of the ball. Close samples in that zone can be legitimate play/contact;
	# off-ball crowding is the more useful signal for shape problems.
	var close_pair_near_ball_frames := 0
	var close_pair_off_ball_frames := 0
	var close_pair_unknown_ball_frames := 0
	var same_team_off_ball_frames := 0
	var opponent_off_ball_frames := 0

	for frame_variant in _frames:
		if not frame_variant is Dictionary:
			continue
		var frame: Dictionary = frame_variant
		var timestamp := int(frame.get("time_ms", -1))
		var players_variant: Variant = frame.get("players", [])
		if not players_variant is Array:
			continue
		var ball_position := Vector2(INF, INF)
		var ball_variant: Variant = frame.get("ball")
		if ball_variant is Dictionary:
			var ball: Dictionary = ball_variant
			ball_position = Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))

		for i in range(players_variant.size()):
			if not players_variant[i] is Dictionary:
				continue
			var player_a: Dictionary = players_variant[i]
			var id_a := int(player_a.get("player_id", -1))
			var pos_a := Vector2(float(player_a.get("x", 0.0)), float(player_a.get("y", 0.0)))
			for j in range(i + 1, players_variant.size()):
				if not players_variant[j] is Dictionary:
					continue
				var player_b: Dictionary = players_variant[j]
				var id_b := int(player_b.get("player_id", -1))
				var pos_b := Vector2(float(player_b.get("x", 0.0)), float(player_b.get("y", 0.0)))
				var distance := pos_a.distance_to(pos_b)
				if distance < closest_distance:
					closest_distance = distance
					var ball_gap := -1.0
					if ball_position.is_finite():
						ball_gap = minf(ball_position.distance_to(pos_a), ball_position.distance_to(pos_b))
					closest_detail = "t=%dms pair=%s-%s distance=%.2f nearest_ball_gap=%.2f" % [
						timestamp, _player_label(id_a), _player_label(id_b), distance, ball_gap
					]
				if distance >= 1.0:
					continue

				close_pair_frames += 1
				var same_team := int(player_a.get("team_id", 0)) == int(player_b.get("team_id", 0))
				if same_team:
					same_team_close_frames += 1
				else:
					opponent_close_frames += 1

				var close_pair_ball_gap := -1.0
				if ball_position.is_finite():
					close_pair_ball_gap = minf(ball_position.distance_to(pos_a), ball_position.distance_to(pos_b))
					if close_pair_ball_gap < 80.0:
						close_pair_near_ball_frames += 1
					else:
						close_pair_off_ball_frames += 1
						if same_team:
							same_team_off_ball_frames += 1
						else:
							opponent_off_ball_frames += 1
				else:
					close_pair_unknown_ball_frames += 1

				if contact_examples.size() >= 12:
					continue
				var ball_gap := -1.0
				if ball_position.is_finite():
					ball_gap = minf(ball_position.distance_to(pos_a), ball_position.distance_to(pos_b))
				var nearby_events: Array[String] = []
				for event_variant in events_variant:
					if not event_variant is Dictionary:
						continue
					var event: Dictionary = event_variant
					var event_time := int(event.get("timestamp", -1))
					if absi(event_time - timestamp) > 1500:
						continue
					var description := str(event.get("description", ""))
					if description.contains(str(id_a)) or description.contains(str(id_b)):
						nearby_events.append("t=%d %s" % [event_time, description])
						if nearby_events.size() >= 3:
							break
				contact_examples.append("t=%dms pair=%s-%s team=%s distance=%.2f nearest_ball_gap=%.2f nearby_events=%s" % [
					timestamp, _player_label(id_a), _player_label(id_b), "same" if same_team else "opponents", distance, ball_gap, nearby_events
				])

	print("[FC_Sim][PlayerContactDiag] closest_pair=", closest_detail,
		" pairs_under_1_frames=", close_pair_frames,
		" same_team_under_1_frames=", same_team_close_frames,
		" opponent_under_1_frames=", opponent_close_frames)
	print("[FC_Sim][PlayerContactDiag] under_1_near_ball_lt80=", close_pair_near_ball_frames,
		" under_1_off_ball_gte80=", close_pair_off_ball_frames,
		" under_1_unknown_ball=", close_pair_unknown_ball_frames,
		" same_team_off_ball=", same_team_off_ball_frames,
		" opponent_off_ball=", opponent_off_ball_frames,
		" note=80_units_is_open_football_shape_engagement_exemption")
	print("[FC_Sim][PlayerContactDiag] close_contact_examples=", contact_examples)




func _update_playback_view() -> void:
	if _frames.is_empty():
		return
	var index_a := clampi(int(floor(_playhead)), 0, _frames.size() - 1)
	var index_b := mini(index_a + 1, _frames.size() - 1)
	var alpha := _playhead - float(index_a)
	pitch_view.set_playback_frame(index_a, index_b, alpha)
	var elapsed_ms := int(round(_playhead * _sample_interval_ms))
	time_label.text = "%02d:%02d / %02d:%02d" % [
		elapsed_ms / 60000,
		(elapsed_ms / 1000) % 60,
		_duration_ms / 60000,
		(_duration_ms / 1000) % 60
	]
	timeline.set_value_no_signal(_playhead)


func _on_play_pressed() -> void:
	if _frames.size() < 2:
		return
	if _playhead >= float(_frames.size() - 1):
		_playhead = 0.0
	_playing = not _playing
	play_button.text = "일시정지" if _playing else "재생"
	_update_playback_view()


func _on_timeline_changed(value: float) -> void:
	_playhead = clampf(value, 0.0, float(maxi(_frames.size() - 1, 0)))
	_update_playback_view()


func _on_speed_selected(index: int) -> void:
	_speed = float(speed_option.get_item_metadata(index))


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _show_error(message: String) -> void:
	score_label.text = "경기 데이터 로드 실패"
	time_label.text = message
	play_button.disabled = true
	timeline.editable = false
	push_error("[FC_Sim][Playback] " + message)



func _find_global_reposition_frames(frames_variant: Variant) -> Dictionary:
	var result: Dictionary = {}
	var previous_positions: Dictionary = {}
	if not frames_variant is Array:
		return result
	for frame_variant in frames_variant:
		if not frame_variant is Dictionary:
			continue
		var frame: Dictionary = frame_variant
		var timestamp := int(frame.get("time_ms", -1))
		var players_variant: Variant = frame.get("players", [])
		if not players_variant is Array:
			continue
		var large_jumps := 0
		for player_variant in players_variant:
			if not player_variant is Dictionary:
				continue
			var player: Dictionary = player_variant
			var key := str(int(player.get("player_id", -1)))
			var position := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
			if previous_positions.has(key):
				var previous_position: Vector2 = previous_positions[key]
				if position.distance_to(previous_position) >= 120.0:
					large_jumps += 1
			previous_positions[key] = position
		if large_jumps >= 8:
			result[timestamp] = large_jumps
	return result


func _log_halftime_movement_diagnostics(parsed: Dictionary) -> void:
	var frames_variant: Variant = parsed.get("frames", [])
	var states_variant: Variant = parsed.get("player_states", {})
	var states_by_player: Dictionary = states_variant if states_variant is Dictionary else {}
	if not frames_variant is Array:
		print("[FC_Sim][HalftimeMovementDiag] frames_missing=true")
		return
	var reposition_frames := _find_global_reposition_frames(frames_variant)
	var state_cursors: Dictionary = {}
	var active_states: Dictionary = {}
	var previous_positions: Dictionary = {}
	var previous_times: Dictionary = {}
	var movement_by_state: Dictionary = {}
	var movement_by_player: Dictionary = {}
	var reposition_distance := 0.0
	var reposition_segments := 0
	var reposition_players: Dictionary = {}
	for frame_variant in frames_variant:
		if not frame_variant is Dictionary:
			continue
		var frame: Dictionary = frame_variant
		var timestamp := int(frame.get("time_ms", -1))
		var is_reposition := reposition_frames.has(timestamp)
		var players_variant: Variant = frame.get("players", [])
		if not players_variant is Array:
			continue
		for player_variant in players_variant:
			if not player_variant is Dictionary:
				continue
			var player: Dictionary = player_variant
			var player_id := int(player.get("player_id", -1))
			var key := str(player_id)
			var timeline_variant: Variant = states_by_player.get(key, [])
			var timeline: Array = timeline_variant if timeline_variant is Array else []
			var cursor := int(state_cursors.get(key, 0))
			while cursor < timeline.size():
				var state_entry: Array = timeline[cursor]
				if int(state_entry[0]) > timestamp:
					break
				active_states[key] = str(state_entry[1])
				cursor += 1
			state_cursors[key] = cursor
			var position := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
			if previous_positions.has(key) and previous_times.has(key):
				var elapsed_ms := float(timestamp - int(previous_times[key]))
				if elapsed_ms > 0.0:
					var previous_position: Vector2 = previous_positions[key]
					var distance := position.distance_to(previous_position)
					if is_reposition:
						reposition_distance += distance
						reposition_segments += 1
						reposition_players[key] = true
					else:
						var state_name := str(active_states.get(key, "UNKNOWN"))
						var bucket: Dictionary = movement_by_state.get(state_name, {"distance": 0.0, "duration_ms": 0.0, "segments": 0, "max_speed": 0.0})
						bucket["distance"] = float(bucket["distance"]) + distance
						bucket["duration_ms"] = float(bucket["duration_ms"]) + elapsed_ms
						bucket["segments"] = int(bucket["segments"]) + 1
						bucket["max_speed"] = maxf(float(bucket["max_speed"]), distance * 1000.0 / elapsed_ms)
						movement_by_state[state_name] = bucket
						var player_bucket: Dictionary = movement_by_player.get(key, {
							"distance": 0.0, "duration_ms": 0.0, "segments": 0,
							"max_speed": 0.0, "states": {}
						})
						player_bucket["distance"] = float(player_bucket["distance"]) + distance
						player_bucket["duration_ms"] = float(player_bucket["duration_ms"]) + elapsed_ms
						player_bucket["segments"] = int(player_bucket["segments"]) + 1
						player_bucket["max_speed"] = maxf(
							float(player_bucket["max_speed"]), distance * 1000.0 / elapsed_ms
						)
						var player_states: Dictionary = player_bucket["states"]
						var player_state_bucket: Dictionary = player_states.get(state_name, {
							"distance": 0.0, "segments": 0
						})
						player_state_bucket["distance"] = float(player_state_bucket["distance"]) + distance
						player_state_bucket["segments"] = int(player_state_bucket["segments"]) + 1
						player_states[state_name] = player_state_bucket
						player_bucket["states"] = player_states
						movement_by_player[key] = player_bucket
			previous_positions[key] = position
			previous_times[key] = timestamp
	var reposition_summary: Array[String] = []
	for timestamp_variant in reposition_frames.keys():
		reposition_summary.append("t=%dms players_with_large_jumps=%d" % [int(timestamp_variant), int(reposition_frames[timestamp_variant])])
	print("[FC_Sim][HalftimeRepositionTrace] detected_frames=", reposition_summary,
		" excluded_segments=", reposition_segments,
		" excluded_players=", reposition_players.size(),
		" excluded_path=%.2f" % reposition_distance)
	print("[FC_Sim][OpenFootballMovementByStateExcludingReposition] ", movement_by_state)
	var player_rows: Array[Dictionary] = []
	for player_key in movement_by_player.keys():
		var row: Dictionary = movement_by_player[player_key]
		row["player_id"] = int(player_key)
		row["player_name"] = _player_label(int(player_key))
		player_rows.append(row)
	player_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("distance", 0.0)) > float(b.get("distance", 0.0))
	)
	for row in player_rows:
		print("[FC_Sim][OpenFootballPlayerMovementExcludingReposition] player=",
			row["player_name"], " metrics=", row)


func _log_goalkeeper_take_ball_diagnostics(parsed: Dictionary) -> void:
	var states_variant: Variant = parsed.get("player_states", {})
	if not states_variant is Dictionary:
		print("[FC_Sim][GoalkeeperTakeBallTrace] state_timeline_missing=true")
		return
	var states_by_player: Dictionary = states_variant
	var duration_ms := int(parsed.get("duration_ms", _duration_ms))
	var trace_count := 0
	for player_id_variant in states_by_player.keys():
		var player_id := int(str(player_id_variant))
		var timeline_variant: Variant = states_by_player[player_id_variant]
		if not timeline_variant is Array:
			continue
		var timeline: Array = timeline_variant
		for index in range(timeline.size()):
			var entry_variant: Variant = timeline[index]
			if not entry_variant is Array or entry_variant.size() < 2:
				continue
			var entry: Array = entry_variant
			if str(entry[1]) != "Goalkeeper: Take Ball":
				continue
			var start_ms := int(entry[0])
			var end_ms := duration_ms
			if index + 1 < timeline.size():
				var next_entry: Array = timeline[index + 1]
				end_ms = int(next_entry[0])
			print("[FC_Sim][GoalkeeperTakeBallTrace] player=", _player_label(player_id),
				" id=", player_id,
				" start_ms=", start_ms, " end_ms=", end_ms,
				" duration_ms=", maxi(0, end_ms - start_ms))
			var transition_examples: Array[String] = []
			for transition_variant in timeline:
				if not transition_variant is Array or transition_variant.size() < 2:
					continue
				var transition: Array = transition_variant
				var transition_time := int(transition[0])
				if transition_time >= start_ms - 1000 and transition_time <= end_ms + 1000:
					transition_examples.append("t=%dms state=%s" % [transition_time, str(transition[1])])
			print("[FC_Sim][GoalkeeperTakeBallTrace] state_transitions=", transition_examples)
			var related_events: Array[String] = []
			var events_variant: Variant = parsed.get("events", [])
			if events_variant is Array:
				for event_variant in events_variant:
					if not event_variant is Dictionary:
						continue
					var event: Dictionary = event_variant
					var event_time := int(event.get("timestamp", -1))
					if event_time < start_ms - 1000 or event_time > end_ms + 1000:
						continue
					var description := str(event.get("description", ""))
					if related_events.size() < 24 and (
						description.contains(str(player_id))
						or description.contains("Restart")
						or description.contains("restart")
					):
						related_events.append("t=%dms category=%s %s" % [
							event_time, str(event.get("category", "")), description
						])
			print("[FC_Sim][GoalkeeperTakeBallTrace] nearby_events=", related_events)
			var last_printed_ms := -10000
			for frame_variant in _frames:
				if not frame_variant is Dictionary:
					continue
				var frame: Dictionary = frame_variant
				var timestamp := int(frame.get("time_ms", -1))
				if timestamp < start_ms or timestamp > end_ms:
					continue
				if timestamp != start_ms and timestamp != end_ms and timestamp - last_printed_ms < 1000:
					continue
				var players_variant: Variant = frame.get("players", [])
				if not players_variant is Array:
					continue
				var keeper_position := Vector2.ZERO
				var keeper_team_id := 0
				var found_keeper := false
				for player_variant in players_variant:
					if not player_variant is Dictionary:
						continue
					var player: Dictionary = player_variant
					if int(player.get("player_id", -1)) == player_id:
						keeper_position = Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
						keeper_team_id = int(player.get("team_id", 0))
						found_keeper = true
						break
				var ball_variant: Variant = frame.get("ball")
				if found_keeper and ball_variant is Dictionary:
					var ball: Dictionary = ball_variant
					var ball_position := Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))
					print("[FC_Sim][GoalkeeperTakeBallTrace] t=", timestamp,
						" state_age_ms=", timestamp - start_ms,
						" team_id=", keeper_team_id,
						" keeper_pos=", keeper_position,
						" ball_pos=", ball_position,
						" distance=", snappedf(keeper_position.distance_to(ball_position), 0.01))
					last_printed_ms = timestamp
			trace_count += 1
	if trace_count == 0:
		print("[FC_Sim][GoalkeeperTakeBallTrace] no_take_ball_state=true")


func _event_mentions_player(description: String, player_id: int) -> bool:
	var id_text := str(player_id)
	return (
		description.contains("from_player_id: " + id_text + ",")
		or description.contains("to_player_id: " + id_text + ",")
		or description.begins_with("CarryEnded(" + id_text + ",")
		or description.begins_with("Dribble(" + id_text + ",")
	)


func _log_forward_attack_chain_diagnostics(parsed: Dictionary) -> void:
	var states_variant: Variant = parsed.get("player_states", {})
	var events_variant: Variant = parsed.get("events", [])
	if not states_variant is Dictionary:
		print("[FC_Sim][ForwardAttackChain] state_timeline_missing=true")
		return
	var states_by_player: Dictionary = states_variant
	var events: Array = events_variant if events_variant is Array else []
	var duration_ms := int(parsed.get("duration_ms", _duration_ms))
	var field_width := float(parsed.get("field_width", 840.0))
	var field_height := float(parsed.get("field_height", 545.0))
	var episodes := 0
	var runs_with_pass_received := 0
	var runs_with_pass_released := 0
	var runs_with_box_entry := 0
	var runs_with_shot := 0
	var runs_with_goal := 0

	for player_id_variant in states_by_player.keys():
		var player_id := int(str(player_id_variant))
		var timeline_variant: Variant = states_by_player[player_id_variant]
		if not timeline_variant is Array:
			continue
		var timeline: Array = timeline_variant
		for index in range(timeline.size()):
			var entry_variant: Variant = timeline[index]
			if not entry_variant is Array or entry_variant.size() < 2:
				continue
			var entry: Array = entry_variant
			if str(entry[1]) != "Forward: Running In Behind":
				continue
			if index > 0 and str(timeline[index - 1][1]) == "Forward: Running In Behind":
				continue

			episodes += 1
			var start_ms := int(entry[0])
			var run_end_ms := duration_ms
			if index + 1 < timeline.size():
				run_end_ms = int(timeline[index + 1][0])
			var event_window_end := mini(maxi(start_ms + 7000, run_end_ms + 3000), duration_ms)
			var related_events: Array[String] = []
			var pass_received := false
			var pass_released := false
			var shot_after_run := false
			var goal_after_run := false
			for event_variant in events:
				if not event_variant is Dictionary:
					continue
				var event: Dictionary = event_variant
				var event_time := int(event.get("timestamp", -1))
				if event_time < start_ms - 1000 or event_time > event_window_end:
					continue
				var description := str(event.get("description", ""))
				if not _event_mentions_player(description, player_id):
					continue
				if description.contains("PassTo"):
					if description.contains("to_player_id: " + str(player_id) + ","):
						pass_received = true
					if description.contains("from_player_id: " + str(player_id) + ","):
						pass_released = true
				if event_time >= start_ms and (description.contains("Shoot") or description.contains("Shot")):
					shot_after_run = true
				if event_time >= start_ms and description.contains("Goal"):
					goal_after_run = true
				if episodes <= 12 and related_events.size() < 16:
					related_events.append("t=%dms %s" % [event_time, description])

			if pass_received:
				runs_with_pass_received += 1
			if pass_released:
				runs_with_pass_released += 1
			if shot_after_run:
				runs_with_shot += 1
			if goal_after_run:
				runs_with_goal += 1

			var box_entry_ms := -1
			for frame_variant in _frames:
				if not frame_variant is Dictionary:
					continue
				var frame: Dictionary = frame_variant
				var frame_time := int(frame.get("time_ms", -1))
				if frame_time < start_ms or frame_time > event_window_end:
					continue
				var players_variant: Variant = frame.get("players", [])
				if not players_variant is Array:
					continue
				for player_variant in players_variant:
					if not player_variant is Dictionary:
						continue
					var player: Dictionary = player_variant
					if int(player.get("player_id", -1)) != player_id:
						continue
					var player_position := Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
					var team_id := int(player.get("team_id", 0))
					var second_half := frame_time >= int(float(duration_ms) * 0.5)
					var attacks_right := (team_id == 1 and not second_half) or (team_id == 2 and second_half)
					var goal_distance_x := field_width - player_position.x if attacks_right else player_position.x
					if goal_distance_x <= 180.0 and player_position.y >= 105.0 and player_position.y <= field_height - 105.0:
						box_entry_ms = frame_time
						break
				if box_entry_ms >= 0:
					break
			if box_entry_ms >= 0:
				runs_with_box_entry += 1

			if episodes > 12:
				continue
			var samples: Array[String] = []
			for offset_ms in [0, 1000, 3000, 5000]:
				var wanted_time := mini(start_ms + offset_ms, duration_ms)
				var nearest_frame: Dictionary = {}
				var nearest_delta := 9223372036854775807
				for frame_variant in _frames:
					if not frame_variant is Dictionary:
						continue
					var frame: Dictionary = frame_variant
					var delta := absi(int(frame.get("time_ms", -1)) - wanted_time)
					if delta < nearest_delta:
						nearest_delta = delta
						nearest_frame = frame
				if nearest_frame.is_empty():
					continue
				var players_variant: Variant = nearest_frame.get("players", [])
				if not players_variant is Array:
					continue
				var player_position := Vector2.ZERO
				var team_id := 0
				var found_player := false
				for player_variant in players_variant:
					if not player_variant is Dictionary:
						continue
					var player: Dictionary = player_variant
					if int(player.get("player_id", -1)) == player_id:
						player_position = Vector2(float(player.get("x", 0.0)), float(player.get("y", 0.0)))
						team_id = int(player.get("team_id", 0))
						found_player = true
						break
				var ball_variant: Variant = nearest_frame.get("ball")
				if not found_player or not ball_variant is Dictionary:
					continue
				var ball: Dictionary = ball_variant
				var ball_position := Vector2(float(ball.get("x", 0.0)), float(ball.get("y", 0.0)))
				var second_half := int(nearest_frame.get("time_ms", 0)) >= int(float(duration_ms) * 0.5)
				var attacks_right := (team_id == 1 and not second_half) or (team_id == 2 and second_half)
				var goal_distance_x := field_width - player_position.x if attacks_right else player_position.x
				var box_candidate := goal_distance_x <= 180.0 and player_position.y >= 105.0 and player_position.y <= field_height - 105.0
				samples.append("t=%dms player=(%.1f,%.1f) ball=(%.1f,%.1f) goal_dx=%.1f attack_box_candidate=%s" % [
					int(nearest_frame.get("time_ms", -1)), player_position.x, player_position.y,
					ball_position.x, ball_position.y, goal_distance_x, str(box_candidate)])
			print("[FC_Sim][ForwardAttackChain] player=", _player_label(player_id),
				" id=", player_id,
				" run_start_ms=", start_ms, " next_state_ms=", run_end_ms,
				" run_state_duration_ms=", maxi(0, run_end_ms - start_ms),
				" pass_received=", pass_received,
				" pass_released=", pass_released,
				" box_entry_ms=", box_entry_ms,
				" shot_after_run=", shot_after_run,
				" goal_after_run=", goal_after_run)
			print("[FC_Sim][ForwardAttackChain] position_samples=", samples)
			print("[FC_Sim][ForwardAttackChain] player_linked_events=", related_events)

	print("[FC_Sim][ForwardAttackChainSummary] runs=", episodes,
		" runs_with_pass_received=", runs_with_pass_received,
		" runs_with_pass_released=", runs_with_pass_released,
		" runs_with_box_entry=", runs_with_box_entry,
		" runs_with_shot=", runs_with_shot,
		" runs_with_goal=", runs_with_goal)
	if episodes == 0:
		print("[FC_Sim][ForwardAttackChain] no_running_in_behind_entries=true")