extends Node

func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	var stats: Node = get_node_or_null("/root/PlayerCareerStats")
	if stats == null or not bool(stats.get("loaded")):
		push_error("[PlayerCareerStatsTest] Career stats autoload failed to load")
		get_tree().quit(1)
		return

	const TEST_MATCH_ID := "__career_stats_verification__"
	const PLAYER_ID := 987654321
	var original_matches: Dictionary = stats.get("matches").duplicate(true)
	var working_matches: Dictionary = original_matches.duplicate(true)
	working_matches.erase(TEST_MATCH_ID)
	stats.set("matches", working_matches)

	var fixture := {
		"status": "MATCH_DATA_OK",
		"home_score": 2,
		"away_score": 1,
		"duration_ms": 5400000,
		"player_match_stats": [
			{
				"native_id": PLAYER_ID, "team_id": 1, "appeared": true,
				"minutes_played": 90, "goals": 2, "assists": 1, "own_goals": 0,
				"yellow_cards": 1, "red_cards": 0, "shots_total": 4,
				"shots_on_target": 3, "passes_attempted": 40, "passes_completed": 34,
				"tackles": 2, "interceptions": 1, "saves": 0, "fouls": 2,
				"key_passes": 3, "progressive_passes": 5,
				"successful_dribbles": 2, "attempted_dribbles": 3,
				"xg": 1.25, "match_rating": 8.7
			},
			{
				"native_id": 987654322, "team_id": 1, "appeared": false,
				"minutes_played": 0, "goals": 0, "assists": 0,
				"yellow_cards": 0, "red_cards": 0
			}
		],
		"substitutions": [
			{"team_id": 1, "player_out_native_id": PLAYER_ID,
				"player_in_native_id": 987654322, "match_time_ms": 4800000,
				"reason": "tactical"}
		]
	}
	var invalid_context_result: bool = stats.call("record_completed_fixture",
		{"season": 2027, "home_club_id": "SUWON_BLUEWINGS", "away_club_id": "FC_SEOUL"},
		fixture, false)
	if invalid_context_result or not str(stats.get("load_error")).contains("fixture_id"):
		push_error("[PlayerCareerStatsTest] Fixture without authoritative ID was accepted")
		stats.set("matches", original_matches)
		stats.call("save_stats")
		get_tree().quit(1)
		return

	var fixture_context := {
		"fixture_id": TEST_MATCH_ID,
		"season": 2027,
		"home_club_id": "SUWON_BLUEWINGS",
		"away_club_id": "FC_SEOUL"
	}
	var recorded: bool = stats.call("record_completed_fixture", fixture_context, fixture, true)
	if not recorded:
		push_error("[PlayerCareerStatsTest] Record failed: " + str(stats.get("load_error")))
		stats.set("matches", original_matches)
		stats.call("save_stats")
		get_tree().quit(1)
		return

	var duplicate_result: bool = stats.call("record_completed_fixture", fixture_context, fixture, true)
	if duplicate_result or not str(stats.get("load_error")).begins_with("DUPLICATE_MATCH_ID"):
		push_error("[PlayerCareerStatsTest] Duplicate match was not rejected")
		stats.set("matches", original_matches)
		stats.call("save_stats")
		get_tree().quit(1)
		return

	var season_stats: Dictionary = stats.call("get_player_season_stats", PLAYER_ID, 2027)
	if int(season_stats.get("matches_played", 0)) != 1 or int(season_stats.get("minutes_played", 0)) != 90 or int(season_stats.get("goals", 0)) != 2 or int(season_stats.get("assists", 0)) != 1 or absf(float(season_stats.get("average_match_rating", 0.0)) - 8.7) > 0.001:
		push_error("[PlayerCareerStatsTest] Season aggregation mismatch: " + str(season_stats))
		stats.set("matches", original_matches)
		stats.call("save_stats")
		get_tree().quit(1)
		return

	var reloaded: Node = Node.new()
	reloaded.set_script(load("res://scripts/systems/player_career_stats.gd"))
	var reload_ok: bool = reloaded.call("load_stats")
	var persisted_record: Dictionary = reloaded.call("get_match_record", TEST_MATCH_ID)
	if not reload_ok or persisted_record.is_empty():
		push_error("[PlayerCareerStatsTest] Persisted match could not be reloaded")
		reloaded.free()
		stats.set("matches", original_matches)
		stats.call("save_stats")
		get_tree().quit(1)
		return
	reloaded.free()

	stats.set("matches", original_matches)
	var restore_ok: bool = stats.call("save_stats")
	if not restore_ok:
		push_error("[PlayerCareerStatsTest] Could not restore original career stats file")
		get_tree().quit(1)
		return

	print("[PlayerCareerStatsTest] CAREER_STATS_OK match_idempotency=true season_appearances=1 goals=2 assists=1")
	print("[PlayerCareerStatsTest] FIXTURE_RESULT_BRIDGE_OK authoritative_fixture_id_required=true duplicate_rejected=true")
	print("[PlayerCareerStatsTest] CAREER_STATS_PERSISTENCE_OK save_reload=true original_data_restored=true")
	get_tree().quit(0)
