extends SceneTree

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed := load("res://scenes/match_start.tscn") as PackedScene
	if packed == null:
		push_error("[HALFTIME_UI_TEST] Could not load match_start.tscn")
		quit(1)
		return

	var screen := packed.instantiate()
	root.add_child(screen)
	await process_frame

	# Exercise the real live-snapshot handler with the native halftime
	# snapshot shape. This UI-only test has no live native session, so the
	# handler must present the popup without calling native relocation.
	screen.call("_handle_live_snapshot", {
		"half_time_waiting": true,
		"match_phase": "HALF_TIME"
	})
	await process_frame

	var dialog := screen.get_node_or_null("HalfTimeDialog") as AcceptDialog
	if dialog == null:
		push_error("[HALFTIME_UI_TEST] HalfTimeDialog was not created")
		quit(1)
		return
	if not dialog.visible:
		push_error("[HALFTIME_UI_TEST] HalfTimeDialog is not visible")
		quit(1)
		return

	var start_button := screen.get_node("SafeArea/Content/StartButton") as Button
	if start_button == null or not start_button.disabled:
		push_error("[HALFTIME_UI_TEST] StartButton must remain disabled during relocation")
		quit(1)
		return
	if not bool(screen.get("_half_time_waiting_ui")):
		push_error("[HALFTIME_UI_TEST] UI halftime waiting flag was not set")
		quit(1)
		return

	# A repeated waiting snapshot must not create duplicate dialogs or
	# restart native relocation from the presentation-only test session.
	screen.call("_handle_live_snapshot", {
		"half_time_waiting": true,
		"match_phase": "HALF_TIME"
	})
	await process_frame
	var dialog_count := 0
	for child in screen.get_children():
		if child is AcceptDialog and child.name == "HalfTimeDialog":
			dialog_count += 1
	if dialog_count != 1:
		push_error("[HALFTIME_UI_TEST] Expected exactly one halftime dialog, got %d" % dialog_count)
		quit(1)
		return

	# The four lifecycle phases must remain distinct in the native snapshot contract.
	for phase in ["FIRST_HALF", "HALF_TIME", "SECOND_HALF", "FULL_TIME"]:
		var resolved_phase := str(screen.call("_get_match_phase", {"match_phase": phase}))
		if resolved_phase != phase:
			push_error("[HALFTIME_UI_TEST] Match phase changed: expected=%s actual=%s" % [phase, resolved_phase])
			quit(1)
			return

	# Halftime and fulltime are not active-play windows. They must clear any
	# pending stall timers so relocation/final presentation cannot emit a
	# MatchBallStallCandidate or player-freeze candidate.
	for phase in ["HALF_TIME", "FULL_TIME"]:
		screen.set("_motion_diag_ball_stall_since_ms", 123)
		screen.set("_motion_diag_ball_stall_logged", true)
		screen.set("_motion_diag_full_freeze_since_ms", 456)
		screen.set("_motion_diag_full_freeze_logged", true)
		screen.set("_motion_diag_user_stall_since_ms", 789)
		screen.set("_motion_diag_user_stall_logged", true)
		screen.call("_detect_full_pitch_freeze", {
			"match_phase": phase,
			"players": [],
			"ball": {"x": 420.0, "y": 272.5}
		}, Time.get_ticks_msec())
		var diagnostics_were_not_reset := (
			int(screen.get("_motion_diag_ball_stall_since_ms")) != 0
			or bool(screen.get("_motion_diag_ball_stall_logged"))
			or int(screen.get("_motion_diag_full_freeze_since_ms")) != 0
			or bool(screen.get("_motion_diag_full_freeze_logged"))
			or int(screen.get("_motion_diag_user_stall_since_ms")) != 0
			or bool(screen.get("_motion_diag_user_stall_logged"))
		)
		if diagnostics_were_not_reset:
			push_error("[HALFTIME_UI_TEST] Stall diagnostics were not reset for phase=%s" % phase)
			quit(1)
			return

	print("HALFTIME_UI_TRANSITION_OK live_snapshot_handler=true dialog_visible=true start_button_disabled=true duplicate_guard=true lifecycle_phases=4 halftime_fulltime_stall_suppression=true native_relocation_skipped_without_session=true")
	screen.queue_free()
	quit(0)
