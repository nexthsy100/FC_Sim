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

	# Feed the same snapshot shape produced by the native engine when the
	# FirstHalf -> HalfTime transition has completed.
	screen.call("_handle_live_snapshot", {"half_time_waiting": true})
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

	# A repeated waiting snapshot must not create duplicate dialogs.
	screen.call("_handle_live_snapshot", {"half_time_waiting": true})
	await process_frame
	var dialog_count := 0
	for child in screen.get_children():
		if child is AcceptDialog and child.name == "HalfTimeDialog":
			dialog_count += 1
	if dialog_count != 1:
		push_error("[HALFTIME_UI_TEST] Expected exactly one halftime dialog, got %d" % dialog_count)
		quit(1)
		return

	print("HALFTIME_UI_TRANSITION_OK dialog_visible=true start_button_disabled=true duplicate_guard=true")
	screen.queue_free()
	quit(0)
