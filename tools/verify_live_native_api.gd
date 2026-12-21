extends SceneTree

const REQUIRED_METHODS := [
	"preview_fixture_lineup",
	"begin_live_fixture",
	"advance_live_fixture",
	"get_live_fixture_snapshot",
	"queue_live_player_action",
	"cancel_live_fixture",
	"finish_live_fixture"
]

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var extension_path := "res://fc_sim_native.gdextension"
	var native_path := "res://bin/windows/debug/fc_sim_native.dll"
	if not FileAccess.file_exists(extension_path):
		push_error("LIVE_NATIVE_API_FAIL extension_descriptor_missing=" + extension_path)
		quit(1)
		return
	if OS.get_name() == "Windows" and not FileAccess.file_exists(native_path):
		push_error("LIVE_NATIVE_API_FAIL native_library_missing=" + native_path)
		quit(1)
		return
	if not ClassDB.class_exists("OpenFootballRuntime"):
		push_error("LIVE_NATIVE_API_FAIL class_not_registered=OpenFootballRuntime")
		quit(1)
		return
	var runtime: Object = ClassDB.instantiate("OpenFootballRuntime")
	if runtime == null:
		push_error("LIVE_NATIVE_API_FAIL class_instantiation_failed=OpenFootballRuntime")
		quit(1)
		return
	var missing: Array[String] = []
	for method_name in REQUIRED_METHODS:
		if not runtime.has_method(method_name):
			missing.append(method_name)
	if not missing.is_empty():
		push_error("LIVE_NATIVE_API_FAIL missing_methods=" + ",".join(PackedStringArray(missing)))
		quit(1)
		return
	print("LIVE_NATIVE_API_OK class=OpenFootballRuntime methods=", ", ".join(PackedStringArray(REQUIRED_METHODS)), " simulation_started=false")

	# SceneTree --script verification does not guarantee compile-time autoload
	# symbol resolution. Resolve the project autoloads dynamically after startup.
	var scene_root := get_root()
	var career_profile: Node = scene_root.get_node_or_null("CareerProfile")
	var season_schedule: Node = scene_root.get_node_or_null("SeasonSchedule")
	var player_career_state: Node = scene_root.get_node_or_null("PlayerCareerState")

	# Exercise the read-only selector preview with the saved career profile.
	# This builds both squads and reads the selected XI; it never creates a live
	# session, advances a tick, or runs a match simulation.
	if career_profile != null and season_schedule != null and player_career_state != null \
	and bool(career_profile.call("has_profile")) \
	and bool(season_schedule.get("loaded")) and bool(player_career_state.get("loaded")):
		var career: Dictionary = career_profile.call("get_profile")
		var career_club_id := str(career.get("club_id", ""))
		var selected_fixture: Dictionary = {}
		for fixture in season_schedule.call("get_fixtures", 2027):
			if str(fixture.get("status", "")) == "completed":
				continue
			if career_club_id == str(fixture.get("home_club_id", "")) or career_club_id == str(fixture.get("away_club_id", "")):
				selected_fixture = fixture
				break
		if not selected_fixture.is_empty():
			var home_id := str(selected_fixture.get("home_club_id", ""))
			var away_id := str(selected_fixture.get("away_club_id", ""))
			var state_payload: String = str(player_career_state.call("get_native_state_payload", [home_id, away_id]))
			var raw := str(runtime.call("preview_fixture_lineup", str(selected_fixture.get("date", "")), home_id, away_id, state_payload))
			var preview: Variant = JSON.parse_string(raw)
			if not preview is Dictionary or str(preview.get("status", "")) != "LINEUP_PREVIEW_OK":
				push_error("LIVE_NATIVE_LINEUP_PREVIEW_FAIL response=" + raw.left(1200))
				quit(1)
				return
			var career_team_id := 1 if career_club_id == home_id else 2
			var career_team: Variant = preview.get("home", {}) if career_team_id == 1 else preview.get("away", {})
			var starters: Variant = career_team.get("starters", []) if career_team is Dictionary else []
			var career_native_id := int(career.get("native_id", 0))
			var career_slot := ""
			var selected := false
			if starters is Array:
				for player in starters:
					if player is Dictionary and int(player.get("native_id", 0)) == career_native_id:
						selected = bool(player.get("is_career_player", false))
						career_slot = str(player.get("position_slot", ""))
						break
			if not selected or starters.size() != 11 or career_slot.is_empty():
				push_error("LIVE_NATIVE_LINEUP_PREVIEW_FAIL career_player_not_in_valid_starting_xi native_id=" + str(career_native_id))
				quit(1)
				return
			print("LIVE_NATIVE_LINEUP_PREVIEW_OK fixture=", str(selected_fixture.get("fixture_id", "")),
				" native_id=", career_native_id, " team_id=", career_team_id,
				" starters=11 position_slot=", career_slot, " simulation_started=false")
		else:
			print("LIVE_NATIVE_LINEUP_PREVIEW_SKIPPED reason=no_uncompleted_fixture_for_career_club")
	else:
		print("LIVE_NATIVE_LINEUP_PREVIEW_SKIPPED reason=career_or_schedule_autoload_not_ready")
	quit(0)
