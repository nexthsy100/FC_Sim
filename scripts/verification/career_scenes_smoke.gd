extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	if not TestDatabase.loaded:
		push_error("CAREER_SCENES_SMOKE_FAIL database_not_loaded: " + TestDatabase.load_error)
		quit(1)
		return
	var teams := TestDatabase.get_teams()
	if teams.is_empty():
		push_error("CAREER_SCENES_SMOKE_FAIL no_teams")
		quit(1)
		return
	var original_profile: Dictionary = CareerProfile.profile.duplicate(true)
	CareerProfile.profile = {
		"name": "화면검증 선수",
		"club_id": str(teams[0].get("club_id", "")),
		"position": "FW",
		"role": "스트라이커",
		"shirt_number": 99,
		"preferred_foot": "오른발",
		"created_season": 2027
	}
	var scene_paths := [
		"res://scenes/game_start.tscn",
		"res://scenes/player_creation.tscn",
		"res://scenes/career_lobby.tscn"
	]
	for scene_path in scene_paths:
		var packed := load(scene_path) as PackedScene
		if packed == null:
			push_error("CAREER_SCENES_SMOKE_FAIL load=" + scene_path)
			CareerProfile.profile = original_profile
			quit(1)
			return
		var instance := packed.instantiate()
		if instance == null:
			push_error("CAREER_SCENES_SMOKE_FAIL instantiate=" + scene_path)
			CareerProfile.profile = original_profile
			quit(1)
			return
		root.add_child(instance)
		await process_frame
		instance.queue_free()
		await process_frame
		print("[CareerSceneSmoke] SCENE_OK ", scene_path)
	CareerProfile.profile = original_profile
	print("[CareerSceneSmoke] CAREER_SCENES_SMOKE_OK scenes=3 teams=", teams.size())
	quit(0)
